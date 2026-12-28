use pyo3::{exceptions::PyValueError, prelude::*, types::PyBytes};
use sdr::{training::*, *};

const WIDTH: usize = 320 + 20 * 32;
struct Table<'a> {
    g: Game<'a>,
    seat: usize,
    pending: Vec<Action>,
    choices: Vec<Action>,
    obs: Box<[f32; WIDTH]>,
}

impl Table<'_> {
    fn advance(&mut self, ai: &mut Strategy, w: &RankWeights, sig: &[i32]) {
        self.choices.clear();
        while self.g.result().is_none() {
            for &s in self.g.actors() {
                let v = self.g.view(s).unwrap();
                if v.actions.len() == 1 || matches!(v.actions[0].kind, Kind::Hu | Kind::SelfDraw) {
                    self.pending.push(v.actions[0]);
                } else if s != self.seat {
                    self.pending.push(v.actions[ai.decide(&v, true)]);
                } else {
                    features(&self.g, &v, ai, w, sig, &mut self.obs);
                    self.choices = v.actions;
                }
            }
            if !self.choices.is_empty() {
                return;
            }
            assert!(self.g.step(&self.pending));
            self.pending.clear();
        }
    }
}

// Never inspect other hands or the order of the wall. Only melds and unclaimed
// discards are public. The rival's simultaneous response is deliberately absent.
fn features(
    g: &Game,
    v: &View,
    ai: &mut Strategy,
    w: &RankWeights,
    sig: &[i32],
    out: &mut [f32; WIDTH],
) {
    out.fill(0.);
    let seat = v.actions[0].seat;
    for t in 0..24 {
        let h = v.hand.counts[t];
        let x = &mut out[t * 12..][..12];
        x[0] = h as f32 / 4.;
        x[1] = v.unseen[t] as f32 / 4.;
        x[2] = f32::from(t == 0 || v.jing_tile == Some(t));
        x[3] = f32::from(h >= 2);
        x[4] = f32::from(h >= 3);
        x[5] = f32::from(v.unseen[t] == 0);
    }
    for &(s, t) in g.river() {
        out[12 * t + 6 + (s + 3 - seat) % 3] += 0.25;
    }
    for i in 0..3 {
        let melds = &g.hands()[(seat + i) % 3].melds;
        out[288 + i] = melds.len() as f32 / 6.;
        for m in melds {
            out[m.tile * 12 + 9 + i] = if m.kind == Kind::Peng { 0.75 } else { 1. };
        }
    }
    out[291 + seat] = 1.;
    out[294] = g.wall().len() as f32 / 38.;
    out[295] = f32::from(g.phase() == Phase::Claim);
    for (i, &n) in sig.iter().enumerate() {
        out[296 + i] = n as f32 / if i == 5 { 255. } else { 24. };
    }
    let candidates = ai.candidates(v, w);
    let best = candidates
        .iter()
        .enumerate()
        .reduce(|a, b| {
            if b.1[0] < a.1[0] || (b.1[0] == a.1[0] && b.1[1] > a.1[1]) {
                b
            } else {
                a
            }
        })
        .unwrap();
    let d = best.1[0];
    out[314] = d.min(10.) / 10.;
    out[315] = best.1[2] / 32.;
    out[316] = best.1[3] / 32.;
    out[317] = f32::from(d == 1.);
    out[318] = f32::from(d == 2.);
    out[319] = f32::from(g.phase() == Phase::DiscardOnly);
    let (state, moves) = out.split_at_mut(320);
    for (i, (a, z)) in v.actions.iter().zip(&candidates).enumerate() {
        let x = &mut moves[32 * i..][..32];
        let gap = (z[0] - d).min(4.);
        x[0] = 1.;
        x[1] = (-6. * gap + ((z[1] - best.1[1]) / 2.).clamp(-12., 4.)).min(0.);
        x[2] = f32::from(i == best.0);
        x[3] = gap;
        x[4] = z[2] / 32.;
        x[5] = z[3] / 32.;
        x[6] = z[4] / 32.;
        x[7] = z[4] / z[2].max(1.);
        x[8 + a.kind as usize] = 1.;
        let t = a.tile;
        x[17..29].copy_from_slice(&state[12 * t..12 * t + 12]);
        for j in 0..3 {
            x[29 + j] = state[12 * (3 * (t / 3) + j)];
        }
    }
}

#[pyfunction]
pub fn arena(
    py: Python<'_>,
    scores: [u8; 9],
    weights: RankWeights,
    seed: u64,
    deals: usize,
    workers: usize,
    choose: Py<PyAny>,
) -> PyResult<Vec<i32>> {
    if !(1..=4096).contains(&deals)
        || !(1..=16).contains(&workers)
        || scores.iter().any(|&x| x > 198)
    {
        return Err(PyValueError::new_err("invalid arena arguments"));
    }
    let rules = Rules::enshi().with_scores(scores);
    let sig = rules.signature();
    let mut tables: Vec<_> = (0..deals * 3)
        .map(|i| Table {
            g: Game::new(&rules, deck(&mut Rng(seed.wrapping_add((i / 3) as u64)))).unwrap(),
            seat: i % 3,
            pending: Vec::with_capacity(2),
            choices: vec![],
            obs: Box::new([0.; WIDTH]),
        })
        .collect();
    let mut ais: Vec<_> = (0..workers).map(|_| Strategy::new(&rules)).collect();
    let size = tables.len().div_ceil(workers);
    loop {
        std::thread::scope(|scope| {
            for (ai, chunk) in ais.iter_mut().zip(tables.chunks_mut(size)) {
                let sig = &sig;
                scope.spawn(move || {
                    for t in chunk {
                        t.advance(ai, &weights, sig);
                    }
                });
            }
        });
        let mut ids = vec![];
        let mut data = vec![];
        for (i, t) in tables.iter().enumerate() {
            if !t.choices.is_empty() {
                ids.push(i);
                for f in t.obs.iter() {
                    data.extend_from_slice(&f.to_le_bytes());
                }
            }
        }
        if ids.is_empty() {
            break;
        }
        let idx: Vec<usize> = choose
            .call1(py, (PyBytes::new(py, &data), &ids))?
            .extract(py)?;
        if ids.len() != idx.len() {
            return Err(PyValueError::new_err("choice count"));
        }
        for (i, k) in ids.into_iter().zip(idx) {
            let t = &mut tables[i];
            let a = *t
                .choices
                .get(k)
                .ok_or_else(|| PyValueError::new_err("illegal choice"))?;
            t.pending.push(a);
            assert!(t.g.step(&t.pending));
            t.pending.clear();
        }
    }
    Ok(tables
        .iter()
        .map(|t| t.g.result().unwrap().winner.map_or(-1, |s| s as i32))
        .collect())
}

/// Counterfactual control variate. Called only after every trajectory has ended.
/// Results never enter the observations, logits, or deployed policy.
#[pyfunction]
pub fn controls(
    scores: [u8; 9],
    weights: RankWeights,
    seed: u64,
    deals: usize,
    workers: usize,
) -> PyResult<Vec<u8>> {
    if !(1..=4096).contains(&deals)
        || !(1..=16).contains(&workers)
        || scores.iter().any(|&n| n > 198)
    {
        return Err(PyValueError::new_err("invalid baseline arguments"));
    }
    let r = &Rules::enshi().with_scores(scores);
    let mut wins = vec![0; 3 * deals];
    let size = wins.len().div_ceil(workers);
    std::thread::scope(|scope| {
        for (k, chunk) in wins.chunks_mut(size).enumerate() {
            scope.spawn(move || {
                let mut ai = Strategy::new(r);
                for (j, y) in chunk.iter_mut().enumerate() {
                    let i = k * size + j;
                    let mut g =
                        Game::new(r, deck(&mut Rng(seed.wrapping_add((i / 3) as u64)))).unwrap();
                    while g.result().is_none() {
                        g.play(|v| {
                            if v.actions[0].seat == i % 3 {
                                ai.ranked(v, &weights)
                            } else {
                                ai.decide(v, true)
                            }
                        });
                    }
                    *y = u8::from(g.result().unwrap().winner == Some(i % 3));
                }
            });
        }
    });
    Ok(wins)
}
