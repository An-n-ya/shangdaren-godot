use super::*;
#[derive(Clone, Copy, Default)]
pub(crate) struct Pattern {
    pub target: [u8; 3],
    pub groups: u8,
    pub pairs: u8,
    pub hu: u16,
    pub(crate) claim_mask: u8,
}
pub struct Rules {
    pub(crate) pairs: u8,
    pub(crate) mixed_pairs: bool,
    pub(crate) min: [u16; 3],
    pub(crate) gang: bool,
    pub(crate) flip_jing: bool,
    pub(crate) patterns: Vec<Vec<Pattern>>,
    exact: Vec<Vec<Vec<Pattern>>>,
    score: [bool; 8],
    jing: [bool; 8],
    values: [u16; 7],
}

impl Rules {
    pub fn enshi() -> Self {
        Self::preset(include_str!("../../godot/rulesets/enshi.tres"))
    }
    pub fn classic() -> Self {
        Self::preset(include_str!("../../godot/rulesets/classic.tres"))
    }
    pub fn legacy() -> Self {
        Self::preset(include_str!("../../godot/rulesets/legacy.tres"))
    }
    // Only the repository presets are supported. Fail loudly on incompatible changes.
    fn preset(src: &str) -> Self {
        let get = |key: &str| {
            src.lines()
                .filter_map(|s| s.split_once(" = "))
                .find(|a| a.0 == key)
                .map(|a| a.1)
        };
        let num = |k| get(k).unwrap().parse::<u16>().unwrap();
        assert_eq!((num("copies_per_tile"), num("win_groups")), (4, 6));
        let flip_jing = get("flip_jing") == Some("true");
        assert_eq!(get("allow_peng"), Some("true"));
        for k in ["allow_chi", "chi_only_previous", "allow_added_gang"] {
            assert_eq!(get(k).unwrap_or("true") == "true", !flip_jing);
        }
        let list = |k| {
            let mut a = [false; 8];
            for i in get(k)
                .unwrap()
                .strip_prefix("Array[int]([")
                .unwrap()
                .strip_suffix("])")
                .unwrap()
                .split(',')
                .filter(|s| !s.is_empty())
            {
                a[i.trim().parse::<usize>().unwrap()] = true;
            }
            a
        };
        let units = |k, default| {
            let h = get(k).map_or(default, |s| s.parse::<f32>().unwrap()) * 2.;
            assert!(h.fract() == 0. && (0.0..=198.).contains(&h));
            h as u16
        };
        let dealer = num("dealer_min_hu") * 2;
        let player = num("player_min_hu") * 2;
        assert!(matches!(num("win_pairs"), 1 | 2));
        let mut r = Self {
            flip_jing,
            pairs: num("win_pairs") as u8,
            mixed_pairs: get("allow_mixed_pairs") == Some("true"),
            min: [dealer, player, player],
            gang: get("allow_gang") == Some("true"),
            score: list("scoring_rounds"),
            jing: list("jing_rounds"),
            values: [
                units("sequence_hu", 3.),
                units("concealed_triplet_hu", 3.),
                units("exposed_sequence_hu", 0.),
                units("exposed_triplet_hu", 2.),
                units("gang_hu", 4.),
                units("concealed_jing_hu", 2.),
                if flip_jing {
                    units("exposed_gang_hu", 6.)
                } else {
                    units("exposed_jing_hu", 1.)
                },
            ],
            patterns: vec![],
            exact: vec![],
        };
        r.compile();
        r
    }

    /// Build an independent score profile. All score parameters are half-hu.
    pub fn with_scores(mut self, scores: [u8; 9]) -> Self {
        self.min = [scores[0] as u16, scores[1] as u16, scores[1] as u16];
        self.values = std::array::from_fn(|i| scores[2 + i] as u16);
        self.compile();
        self
    }

    // Eight ordinary rows plus one alternate row for each possible flipped tile.
    fn compile(&mut self) {
        let size = if self.flip_jing { 32 } else { 8 };
        self.patterns = vec![vec![]; size];
        self.exact = vec![vec![vec![]; 125]; size];
        for slot in 0..size {
            let jing = slot.checked_sub(8);
            let row = jing.map_or(slot, |t| t / 3);
            self.extend(slot, row, jing, 0, Pattern::default());
        }
    }
    pub(crate) fn slot(row: usize, jing: Option<usize>) -> usize {
        jing.filter(|t| t / 3 == row).map_or(row, |t| t + 8)
    }
    fn extend(&mut self, r: usize, row: usize, jing: Option<usize>, start: usize, p: Pattern) {
        self.patterns[r].push(p);
        self.exact[r][index(&p.target)].push(p);
        let atom_count = if self.mixed_pairs { 10 } else { 7 };
        for i in start..atom_count {
            let mut q = p;
            let pair = i >= 7 || (i != 0 && i % 2 == 0);
            if pair {
                q.pairs += 1;
            } else {
                q.groups += 1;
            }
            if q.pairs > self.pairs || q.groups > 6 {
                continue;
            }
            // The last three atoms take two distinct tiles from the same row.
            if i >= 7 {
                for offset in 0..3 {
                    if offset != i - 7 {
                        q.target[offset] += 1;
                        q.claim_mask |= 1 << offset;
                        q.hu += self.group(row * 3 + offset, false, 1, false, jing);
                    }
                }
                if q.target.iter().all(|&x| x <= 4) {
                    self.extend(r, row, jing, i, q);
                }
                continue;
            }
            let n = if pair { 2 } else { 3 };
            if i == 0 {
                for x in &mut q.target {
                    *x += 1;
                }
            } else {
                q.target[(i - 1) / 2] += n;
                q.claim_mask |= 1 << ((i - 1) / 2);
            }
            if q.target.iter().any(|&x| x > 4) {
                continue;
            }
            let tile = row * 3 + i.saturating_sub(1) / 2;
            q.hu += self.group(tile, i == 0, n.into(), false, jing);
            self.extend(r, row, jing, i, q);
        }
    }
    fn group(&self, tile: usize, seq: bool, n: u16, exposed: bool, jing: Option<usize>) -> u16 {
        let row = tile / 3;
        if self.flip_jing {
            let per_tile =
                8 * u16::from(tile == 0) + self.values[5] * u16::from(jing == Some(tile));
            if seq {
                let cards = 8 * u16::from(row == 0)
                    + self.values[5] * u16::from(jing.is_some_and(|t| t / 3 == row));
                return cards + self.values[if exposed { 2 } else { 0 }];
            }
            if tile == 0 || jing == Some(tile) {
                return n * per_tile;
            }
            if n == 3 && matches!(tile, 1 | 2) {
                return 8;
            }
            if n == 4 && exposed {
                return self.values[6];
            }
        }
        let base = if n <= 2 || !self.score[row] {
            0
        } else if n == 4 {
            self.values[4]
        } else {
            self.values[usize::from(!seq) + 2 * usize::from(exposed)]
        };
        base + u16::from(self.jing[row]) * n * self.values[if exposed { 6 } else { 5 }]
    }
    pub(crate) fn fixed(&self, melds: &[Meld], jing: Option<usize>) -> u16 {
        melds
            .iter()
            .map(|m| {
                let n = if matches!(m.kind, Kind::Chi | Kind::Peng) {
                    3
                } else {
                    4
                };
                self.group(
                    m.tile,
                    m.kind == Kind::Chi,
                    n,
                    m.kind != Kind::Concealed,
                    jing,
                )
            })
            .sum()
    }
    // With the correct tile total, fixing the number of pairs also fixes the group count.
    pub(crate) fn win(
        &self,
        h: &Hand,
        min: u16,
        jing: Option<usize>,
        claimed: Option<usize>,
    ) -> Option<u16> {
        if h.counts.iter().sum::<u8>() as usize + 3 * h.melds.len() != 18 + 2 * self.pairs as usize
        {
            return None;
        }
        let mut dp = [None; 3];
        dp[0] = Some(0u16);
        for (r, row) in h.counts.chunks_exact(3).enumerate() {
            let k = index(row);
            if k == 0 {
                continue;
            }
            let options = &self.exact[Self::slot(r, jing)][k];
            if options.is_empty() {
                return None;
            }
            let mut next = [None; 3];
            for p in options {
                if self.flip_jing
                    && claimed.is_some_and(|t| t / 3 == r && p.claim_mask & (1 << (t % 3)) == 0)
                {
                    continue;
                }
                for i in p.pairs..=self.pairs {
                    let score = dp[(i - p.pairs) as usize].map(|v| v + p.hu);
                    next[i as usize] = next[i as usize].max(score);
                }
            }
            dp = next;
        }
        dp[self.pairs as usize]
            .map(|x| x + self.fixed(&h.melds, jing))
            .filter(|&x| x >= min)
    }
}
fn index(row: &[u8]) -> usize {
    (row[0] * 25 + row[1] * 5 + row[2]) as usize
}

impl Rules {
    /// Match the runtime Godot resource, including overrides and edits after compilation.
    pub fn signature(&self) -> Vec<i32> {
        let mask = |flags: [bool; 8]| {
            flags
                .iter()
                .enumerate()
                .fold(0, |n, (i, &on)| n | ((on as i32) << i))
        };
        let mut a = vec![
            6,
            self.pairs as i32,
            4,
            self.min[0] as i32,
            self.min[1] as i32,
            mask(self.score),
            mask(self.jing),
            i32::from(!self.flip_jing),
            if self.flip_jing { 2 } else { 1 },
            1,
            self.gang as i32,
        ];
        a.extend(self.values.map(i32::from));
        a
    }
}
