//! Three-seat simulator. Tiles are numbered 0..24, scores in half-hu.
mod rules;
mod strategy;
pub use rules::Rules;
pub use strategy::{RankWeights, Strategy};
pub type Counts = [u8; 24];
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Phase {
    Deal,
    Turn,
    Claim,
    DiscardOnly,
    Draw,
    Finished,
}
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Kind {
    Pass,
    Chi,
    Peng,
    Open,
    Hu,
    SelfDraw,
    Concealed,
    Added,
    Discard,
}
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Action {
    pub seat: usize,
    pub kind: Kind,
    pub tile: usize,
}
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Meld {
    pub kind: Kind,
    pub tile: usize,
}
#[derive(Default, Clone, Debug)]
pub struct Hand {
    pub counts: Counts,
    pub melds: Vec<Meld>,
}
impl Hand {
    fn meld(&mut self, a: Action) {
        let t = a.tile;
        let m = Meld {
            kind: a.kind,
            tile: t,
        };
        match a.kind {
            Kind::Chi => {
                for i in t / 3 * 3..t / 3 * 3 + 3 {
                    if i != t {
                        self.counts[i] -= 1
                    }
                }
            }
            Kind::Added => {
                self.counts[t] -= 1;
                *self
                    .melds
                    .iter_mut()
                    .find(|m| m.kind == Kind::Peng && m.tile == t)
                    .unwrap() = m;
                return;
            }
            Kind::Peng => self.counts[t] -= 2,
            Kind::Open => self.counts[t] -= 3,
            Kind::Concealed => self.counts[t] -= 4,
            _ => unreachable!(),
        }
        self.melds.push(m);
    }
}
pub struct View<'a> {
    pub jing_tile: Option<usize>,
    pub hand: &'a Hand,
    pub unseen: Counts,
    pub min: u16,
    pub actions: Vec<Action>,
}
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub struct ResultInfo {
    pub winner: Option<usize>,
    pub hu: u16,
    pub self_draw: bool,
}
#[derive(Clone)]
pub struct Game<'a> {
    rules: &'a Rules,
    hands: [Hand; 3],
    wall: Vec<usize>,
    jing_tile: Option<usize>,
    river: Vec<(usize, usize)>,
    hidden: Counts,
    phase: Phase,
    seat: usize,
    result: Option<ResultInfo>,
}
impl<'a> Game<'a> {
    /// Same order as RoundEngine.start: draw from the end.
    pub fn new(rules: &'a Rules, wall: Vec<usize>) -> Option<Self> {
        let mut count = [0; 24];
        if wall.len() != 96 {
            return None;
        }
        for &t in &wall {
            *count.get_mut(t)? += 1;
        }
        if count != [4; 24] {
            return None;
        }
        Some(Self {
            rules,
            hands: Default::default(),
            jing_tile: rules.flip_jing.then_some(wall[0]),
            wall,
            river: Vec::with_capacity(64),
            hidden: [4; 24],
            phase: Phase::Deal,
            seat: 0,
            result: None,
        })
    }
    pub fn phase(&self) -> Phase {
        self.phase
    }
    pub fn seat(&self) -> usize {
        self.seat
    }
    pub fn result(&self) -> Option<ResultInfo> {
        self.result
    }
    pub fn river(&self) -> &[(usize, usize)] {
        &self.river
    }
    pub fn jing_tile(&self) -> Option<usize> {
        self.jing_tile
    }
    pub fn wall(&self) -> &[usize] {
        &self.wall
    }
    pub fn hands(&self) -> &[Hand; 3] {
        &self.hands
    }
    pub(crate) fn hidden(&self) -> &Counts {
        &self.hidden
    }
    pub fn actors(&self) -> &'static [usize] {
        match self.phase {
            Phase::Claim => &[[1, 2], [0, 2], [0, 1]][self.seat],
            Phase::Turn | Phase::DiscardOnly => &[[0], [1], [2]][self.seat],
            _ => &[],
        }
    }
    fn win(&self, s: usize) -> Option<u16> {
        let h = &self.hands[s];
        if self.phase != Phase::Claim {
            return self.rules.win(h, self.rules.min[s], self.jing_tile, None);
        }
        let mut hand = h.clone();
        let tile = self.river.last()?.1;
        hand.counts[tile] += 1;
        self.rules
            .win(&hand, self.rules.min[s], self.jing_tile, Some(tile))
    }
    pub fn view(&self, s: usize) -> Option<View<'_>> {
        if !self.actors().contains(&s) {
            return None;
        }
        let hand = &self.hands[s];
        let unseen = std::array::from_fn(|t| self.hidden[t] - hand.counts[t]);
        let mut actions = Vec::with_capacity(20);
        let mut push = |kind, tile| {
            actions.push(Action {
                seat: s,
                kind,
                tile,
            })
        };
        let can_gang = self.rules.gang && !self.wall.is_empty();
        let room = hand.melds.len() < 6;
        let c = &hand.counts;
        use Kind::*;
        if self.phase == Phase::Claim {
            let t = self.river.last()?.1;
            if self.win(s).is_some() {
                push(Hu, t)
            }
            if room {
                if can_gang && c[t] >= 3 {
                    push(Open, t)
                }
                if c[t] >= 2 {
                    push(Peng, t)
                }
                let b = t / 3 * 3;
                if !self.rules.flip_jing
                    && s == (self.seat + 1) % 3
                    && (b..b + 3).all(|i| i == t || c[i] > 0)
                {
                    push(Chi, t)
                }
            }
            push(Pass, t);
        } else {
            let turn = self.phase == Phase::Turn;
            let win = turn && self.win(s).is_some();
            if win {
                push(SelfDraw, 0)
            }
            if turn && can_gang {
                if room {
                    for (t, &n) in c.iter().enumerate() {
                        if n == 4 {
                            push(Concealed, t)
                        }
                    }
                }
                for m in &hand.melds {
                    if !self.rules.flip_jing && m.kind == Peng && c[m.tile] > 0 {
                        push(Added, m.tile)
                    }
                }
            }
            if win {
                push(Pass, 0)
            } else {
                for (t, &n) in c.iter().enumerate() {
                    if n > 0 {
                        push(Discard, t)
                    }
                }
            }
        }
        Some(View {
            jing_tile: self.jing_tile,
            hand,
            unseen,
            min: self.rules.min[s],
            actions,
        })
    }
    /// Validate the entire simultaneous response before changing any state.
    pub fn step(&mut self, actions: &[Action]) -> bool {
        if self.result.is_some()
            || actions.len() != self.actors().len()
            || !self.actors().iter().all(|&s| {
                let view = self.view(s).unwrap();
                actions.iter().any(|a| view.actions.contains(a))
            })
        {
            return false;
        }
        self.apply(actions);
        true
    }
    /// Select indices from isolated seat views. No duplicate move generation.
    pub fn play(&mut self, mut choose: impl FnMut(&View) -> usize) {
        let mut buf = [Action {
            seat: 0,
            kind: Kind::Pass,
            tile: 0,
        }; 2];
        let actors = self.actors();
        for (i, &s) in actors.iter().enumerate() {
            let view = self.view(s).unwrap();
            buf[i] = view.actions[choose(&view)];
        }
        if self.result.is_none() {
            self.apply(&buf[..actors.len()]);
        }
    }
    fn finish(&mut self, winner: Option<usize>) {
        self.result = Some(ResultInfo {
            winner,
            hu: winner.map_or(0, |s| self.win(s).unwrap()),
            self_draw: self.phase == Phase::Turn,
        });
        self.phase = Phase::Finished;
    }
    fn apply(&mut self, actions: &[Action]) {
        use Kind::*;
        if actions.is_empty() {
            let Some(t) = self.wall.pop() else {
                return self.finish(None);
            };
            if self.phase == Phase::Deal {
                let i = 95 - self.wall.len();
                self.hands[i % 3].counts[t] += 1;
                if i == 3 * (17 + 2 * self.rules.pairs as usize) {
                    self.phase = Phase::Turn
                }
            } else {
                self.hands[self.seat].counts[t] += 1;
                self.phase = Phase::Turn
            }
            return;
        }
        // Only claim actions compete. Enum order is pass < chi < peng < open < hu.
        let a = actions[winning_index(actions).unwrap()];
        let s = a.seat;
        let t = a.tile;
        match a.kind {
            SelfDraw | Hu => self.finish(Some(s)),
            Pass if self.phase == Phase::Claim => {
                self.seat = (self.seat + 1) % 3;
                self.phase = Phase::Draw
            }
            Pass => self.phase = Phase::DiscardOnly,
            Discard => {
                self.hands[s].counts[t] -= 1;
                self.hidden[t] -= 1;
                self.river.push((s, t));
                self.phase = Phase::Claim
            }
            _ => {
                if self.phase == Phase::Claim {
                    self.river.pop();
                }
                self.seat = s;
                let old = self.hands[s].counts;
                self.hands[s].meld(a);
                for (i, n) in old.iter().enumerate() {
                    self.hidden[i] -= n - self.hands[s].counts[i];
                }
                self.phase = if matches!(a.kind, Chi | Peng) {
                    Phase::DiscardOnly
                } else {
                    Phase::Draw
                };
            }
        }
    }
}

impl Action {
    /// Compact representation for Godot and reference traces (seat implicit).
    pub fn code(self) -> usize {
        self.kind as usize * 24 + self.tile
    }
}

pub fn winning_index(actions: &[Action]) -> Option<usize> {
    actions
        .iter()
        .enumerate()
        .max_by_key(|(_, a)| (a.kind as u8, std::cmp::Reverse(a.seat)))
        .map(|(i, _)| i)
}
pub mod danger;
pub mod bots;
pub mod policy;
pub mod training;
