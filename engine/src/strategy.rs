use super::*;

// A sparse list of reachable (groups, pairs, half-hu) states. A dense
// scratch index avoids hashing in the inner loop. Keep every equally short wait.
#[derive(Clone, Copy, Default)]
struct Entry {
    g: u8,
    p: u8,
    hu: u16,
    cost: u8,
    mask: u32,
}
type Table = Vec<Entry>;
struct Scratch {
    slots: Vec<usize>,
    stride: usize,
}
impl Scratch {
    fn key(&self, x: Entry) -> usize {
        (x.g as usize * 3 + x.p as usize) * self.stride + x.hu as usize
    }
    fn record(&mut self, out: &mut Table, x: Entry) {
        let k = self.key(x);
        let i = self.slots[k];
        if i == usize::MAX {
            self.slots[k] = out.len();
            out.push(x);
        } else if x.cost < out[i].cost {
            out[i] = x
        } else if x.cost == out[i].cost {
            out[i].mask |= x.mask
        }
    }
    fn clear(&mut self, out: &Table) {
        for &x in out {
            let k = self.key(x);
            self.slots[k] = usize::MAX;
        }
    }
    fn local(
        &mut self,
        r: usize,
        patterns: &[rules::Pattern],
        hand: &Counts,
        unseen: &Counts,
        out: &mut Table,
    ) {
        out.clear();
        'pattern: for p in patterns {
            let mut x = Entry {
                g: p.groups,
                p: p.pairs,
                hu: p.hu,
                ..Default::default()
            };
            for i in 0..3 {
                let t = 3 * r + i;
                let n = p.target[i].saturating_sub(hand[t]);
                if n > unseen[t] {
                    continue 'pattern;
                }
                if n > 0 {
                    x.mask |= 1 << t;
                    x.cost += n;
                }
            }
            self.record(out, x)
        }
        self.clear(out);
    }
    fn merge(&mut self, a: &Table, b: &Table, g: u8, p: u8, out: &mut Table) {
        out.clear();
        for x in a {
            for y in b {
                if x.g + y.g <= g && x.p + y.p <= p {
                    self.record(
                        out,
                        Entry {
                            g: x.g + y.g,
                            p: x.p + y.p,
                            hu: x.hu + y.hu,
                            cost: x.cost + y.cost,
                            mask: x.mask | y.mask,
                        },
                    )
                }
            }
        }
        self.clear(out);
    }
}
#[derive(PartialOrd, Ord, PartialEq, Eq, Default, Copy, Clone)]
struct Score {
    quality: u8,
    weighted: u32,
    outs: u8,
}
struct Goal<'a> {
    groups: u8,
    pairs: u8,
    fixed: u16,
    min: u16,
    unseen: &'a Counts,
}
impl Goal<'_> {
    // Combine the changed round with all other rounds, indexed by shape.
    fn evaluate(
        &self,
        local: &Table,
        others: &Table,
        ranges: &[(usize, usize); 21],
        v2: bool,
    ) -> Score {
        let mut cost = u8::MAX;
        let mut scores = [0u16; 24];
        for x in local {
            if x.g > self.groups {
                continue;
            }
            let k = ((self.groups - x.g) * 3 + self.pairs - x.p) as usize;
            let (start, end) = ranges[k];
            for y in &others[start..end] {
                let hu = self.fixed + x.hu + y.hu;
                let n = x.cost + y.cost;
                if hu < self.min || n > cost {
                    continue;
                }
                if n < cost {
                    cost = n;
                    scores.fill(0);
                }
                let mut mask = x.mask | y.mask;
                while mask != 0 {
                    let t = mask.trailing_zeros() as usize;
                    scores[t] = scores[t].max(hu + 1);
                    mask &= mask - 1;
                }
            }
        }
        let mut s = Score {
            quality: u8::MAX - cost,
            ..Default::default()
        };
        for (i, h) in scores.into_iter().enumerate() {
            if h > 0 {
                s.outs += self.unseen[i];
                // Total unseen count is constant over all candidate actions.
                if v2 {
                    s.weighted += u32::from(h - 1) * u32::from(self.unseen[i]);
                }
            }
        }
        s
    }
}
pub struct Strategy<'a> {
    rules: &'a Rules,
    scratch: Scratch,
    rounds: [Table; 8],
    prefix: [Table; 9],
    suffix: [Table; 9],
    other: Table,
    changed: Table,
}
impl<'a> Strategy<'a> {
    pub fn new(rules: &'a Rules) -> Self {
        let stride = 1 + rules
            .patterns
            .iter()
            .map(|ps| ps.iter().map(|p| p.hu as usize).max().unwrap())
            .max()
            .unwrap()
            * 8;
        let tables = || std::array::from_fn(|_| vec![]);
        let mut s = Self {
            rules,
            scratch: Scratch {
                slots: vec![usize::MAX; 21 * stride],
                stride,
            },
            rounds: Default::default(),
            prefix: tables(),
            suffix: tables(),
            other: vec![],
            changed: vec![],
        };
        s.prefix[0].push(Entry::default());
        s.suffix[8].push(Entry::default());
        s
    }
    fn search(&mut self, h: &Hand, v: &View, discard: bool, v2: bool) -> (Score, usize) {
        let mut c = h.counts;
        let g = 6 - h.melds.len() as u8;
        let p = self.rules.pairs;
        let goal = Goal {
            groups: g,
            pairs: p,
            fixed: self.rules.fixed(&h.melds, v.jing_tile),
            min: v.min,
            unseen: &v.unseen,
        };
        for r in 0..8 {
            self.scratch.local(
                r,
                &self.rules.patterns[Rules::slot(r, v.jing_tile)],
                &c,
                &v.unseen,
                &mut self.rounds[r],
            );
        }
        // Reuse both sides for every candidate discard in the same round.
        if discard {
            for r in 0..7 {
                let (a, b) = self.prefix.split_at_mut(r + 1);
                self.scratch.merge(&a[r], &self.rounds[r], g, p, &mut b[0]);
            }
        }
        for r in (1..8).rev() {
            let (a, b) = self.suffix.split_at_mut(r + 1);
            self.scratch.merge(&b[0], &self.rounds[r], g, p, &mut a[r]);
        }
        let mut best = None;
        for r in 0..8 {
            if discard && c[3 * r..3 * r + 3] == [0; 3] {
                continue;
            }
            self.scratch
                .merge(&self.prefix[r], &self.suffix[r + 1], g, p, &mut self.other);
            self.other.sort_unstable_by_key(|x| x.g * 3 + x.p);
            let mut ranges = [(0, 0); 21];
            for (i, x) in self.other.iter().enumerate() {
                let range = &mut ranges[(x.g * 3 + x.p) as usize];
                if range.1 == 0 {
                    range.0 = i
                }
                range.1 = i + 1;
            }
            if !discard {
                return (goal.evaluate(&self.rounds[0], &self.other, &ranges, v2), 0);
            }
            for t in 3 * r..3 * r + 3 {
                if c[t] == 0 {
                    continue;
                }
                c[t] -= 1;
                self.scratch.local(
                    r,
                    &self.rules.patterns[Rules::slot(r, v.jing_tile)],
                    &c,
                    &v.unseen,
                    &mut self.changed,
                );
                c[t] += 1;
                let score = goal.evaluate(&self.changed, &self.other, &ranges, v2);
                if best.is_none_or(|(old, _)| score > old) {
                    best = Some((score, t))
                }
            }
        }
        best.unwrap()
    }
    pub fn decide(&mut self, v: &View, v2: bool) -> usize {
        use Kind::*;
        if v.actions.len() == 1 || matches!(v.actions[0].kind, Hu | SelfDraw) {
            return 0;
        }
        let discard = v.actions.iter().any(|a| a.kind == Discard);
        let (mut best, t) = self.search(v.hand, v, discard, v2);
        let mut choice = v
            .actions
            .iter()
            .position(|a| {
                if discard {
                    a.kind == Discard && a.tile == t
                } else {
                    a.kind == Pass
                }
            })
            .unwrap();
        for (i, &a) in v.actions.iter().enumerate() {
            if matches!(a.kind, Pass | Discard) {
                continue;
            }
            let mut h = v.hand.clone();
            h.meld(a);
            let (score, _) = self.search(&h, v, matches!(a.kind, Chi | Peng), v2);
            if score > best {
                best = score;
                choice = i;
            }
        }
        choice
    }
}
