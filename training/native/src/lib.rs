//! Batched, simultaneous game steps. The Python callback never gets hidden cards.
mod residual;
use pyo3::{exceptions::PyValueError, prelude::*, types::PyBytes};
use sdr::{
    danger::{
        DANGER_WEIGHT_COUNT, DangerNet, LABEL_DIM, OBS_DIM, Tracker, extract_obs,
        extract_oracle_labels,
    },
    training::*,
    *,
};
use std::thread;

#[pyfunction]
fn simulate(
    py: Python<'_>,
    scores: [u8; 9],
    seed: u64,
    games: usize,
    versus: bool,
    choose: Py<PyAny>,
) -> PyResult<Vec<(i32, u16)>> {
    if games == 0 || games > 65536 || scores.iter().any(|&x| x > 198) {
        return Err(PyValueError::new_err("invalid count or score"));
    }
    let rules = Rules::enshi().with_scores(scores);
    let sig = rules.signature();
    let mut ai = Strategy::new(&rules);
    // In evaluation each deal is played once per candidate seat.
    let mut tables: Vec<_> = (0..games)
        .map(|i| {
            let id = if versus { i / 3 } else { i };
            Game::new(&rules, deck(&mut Rng(seed.wrapping_add(id as u64)))).unwrap()
        })
        .collect();
    let mut active: Vec<_> = (0..games).collect();
    let mut pending: Vec<Vec<Action>> = (0..games).map(|_| Vec::with_capacity(2)).collect();
    while !active.is_empty() {
        let mut rows = vec![];
        let mut indices = vec![];
        for &i in &active {
            let g = &mut tables[i];
            loop {
                if g.result().is_some() {
                    break;
                }
                let mut needs_choice = false;
                for &s in g.actors() {
                    let v = g.view(s).unwrap();
                    if v.actions.len() == 1 {
                        pending[i].push(v.actions[0]);
                    } else if versus && i % 3 != s {
                        pending[i].push(v.actions[ai.decide(&v, true)]);
                    } else {
                        rows.extend_from_slice(&encode(g, &v, &sig));
                        indices.push((i, s));
                        needs_choice = true;
                    }
                }
                if needs_choice {
                    break;
                }
                assert!(g.step(&pending[i]));
                pending[i].clear();
            }
        }
        if indices.is_empty() {
            break;
        }
        let ids: Vec<usize> = indices.iter().map(|x| x.0).collect();
        let actions: Vec<u8> = choose
            .call1(py, (PyBytes::new(py, &rows), ids))?
            .extract(py)?;
        if actions.len() != indices.len() {
            return Err(PyValueError::new_err("wrong action count"));
        }
        for ((i, s), id) in indices.into_iter().zip(actions) {
            let v = tables[i].view(s).unwrap();
            let a = v
                .actions
                .into_iter()
                .find(|&a| action_id(a) == id)
                .ok_or_else(|| PyValueError::new_err("illegal action"))?;
            pending[i].push(a);
        }
        for &i in &active {
            if tables[i].result().is_none() {
                assert!(tables[i].step(&pending[i]));
                pending[i].clear();
            }
        }
        active.retain(|&i| tables[i].result().is_none());
    }
    Ok(tables
        .iter()
        .map(|g| {
            let r = g.result().unwrap();
            (r.winner.map_or(-1, |s| s as i32), r.hu)
        })
        .collect())
}

#[pyfunction]
fn signature(scores: [u8; 9]) -> Vec<i32> {
    Rules::enshi().with_scores(scores).signature()
}

#[pyfunction]
fn sample_danger<'py>(
    py: Python<'py>,
    scores: [u8; 9],
    v4_weights: RankWeights,
    seed: u64,
    games: usize,
    workers: usize,
) -> PyResult<(Bound<'py, PyBytes>, Bound<'py, PyBytes>)> {
    if games == 0 || games > 65536 || !(1..=32).contains(&workers) || scores.iter().any(|&x| x > 198)
    {
        return Err(PyValueError::new_err("invalid sample_danger arguments"));
    }
    let rules = &Rules::enshi().with_scores(scores);
    let v4_w = &v4_weights;
    let (obs_chunks, lbl_chunks) = py.detach(|| {
        let mut obs_out = vec![Vec::<u8>::new(); workers];
        let mut lbl_out = vec![Vec::<u8>::new(); workers];
        thread::scope(|scope| {
            for (w_id, (ob, lb)) in obs_out.iter_mut().zip(lbl_out.iter_mut()).enumerate() {
                scope.spawn(move || {
                    let mut ai = Strategy::new(rules);
                    let mut obs_buf = [0.0f32; OBS_DIM];
                    let mut lbl_buf = [0.0f32; LABEL_DIM];
                    for g_idx in (w_id..games).step_by(workers) {
                        let gid = seed.wrapping_add(g_idx as u64);
                        let mut rng = Rng(gid);
                        let mut g = Game::new(rules, deck(&mut rng)).unwrap();
                        let mut tr = Tracker::new();
                        // Mix opponent styles per seat: 0=V2, 1=V4, 2=eps-exploratory V4
                        let mut style_rng = Rng(gid ^ 0x517cc1b727220a95);
                        let styles: [usize; 3] = std::array::from_fn(|_| {
                            let r = style_rng.pick(10);
                            if r < 5 { 0 } else if r < 9 { 1 } else { 2 }
                        });
                        let mut act_buf = [
                            Action {
                                seat: 0,
                                kind: Kind::Pass,
                                tile: 0,
                            };
                            2
                        ];
                        while g.result().is_none() {
                            let actors = g.actors();
                            if actors.is_empty() {
                                assert!(tr.step_game(&mut g, &[]));
                                continue;
                            }
                            let melds = [
                                g.hands()[0].melds.as_slice(),
                                g.hands()[1].melds.as_slice(),
                                g.hands()[2].melds.as_slice(),
                            ];
                            let jing = g.jing_tile();
                            let wall_len = g.wall().len();
                            for (i, &s) in actors.iter().enumerate() {
                                let v = g.view(s).unwrap();
                                let forced = v.actions.len() == 1
                                    || matches!(v.actions[0].kind, Kind::Hu | Kind::SelfDraw);
                                if !forced {
                                    extract_obs(
                                        rules, jing, wall_len, s, &v, melds, &tr, &mut obs_buf,
                                    );
                                    extract_oracle_labels(&g, rules, s, &mut ai, &mut lbl_buf);
                                    for f in &obs_buf {
                                        ob.extend_from_slice(&f.to_le_bytes());
                                    }
                                    for f in &lbl_buf {
                                        lb.extend_from_slice(&f.to_le_bytes());
                                    }
                                }
                                let choice = if forced {
                                    0
                                } else {
                                    match styles[s] {
                                        0 => ai.decide(&v, true),
                                        1 => ai.ranked(&v, v4_w),
                                        _ => {
                                            if style_rng.pick(8) == 0 {
                                                style_rng.pick(v.actions.len())
                                            } else {
                                                ai.ranked(&v, v4_w)
                                            }
                                        }
                                    }
                                };
                                act_buf[i] = v.actions[choice];
                            }
                            assert!(tr.step_game(&mut g, &act_buf[..actors.len()]));
                        }
                    }
                });
            }
        });
        (obs_out, lbl_out)
    });
    let total_obs: usize = obs_chunks.iter().map(|c| c.len()).sum();
    let total_lbl: usize = lbl_chunks.iter().map(|c| c.len()).sum();
    let mut flat_obs = Vec::with_capacity(total_obs);
    let mut flat_lbl = Vec::with_capacity(total_lbl);
    for c in obs_chunks {
        flat_obs.extend_from_slice(&c);
    }
    for c in lbl_chunks {
        flat_lbl.extend_from_slice(&c);
    }
    Ok((PyBytes::new(py, &flat_obs), PyBytes::new(py, &flat_lbl)))
}

#[pyfunction]
fn danger_predict<'py>(
    py: Python<'py>,
    weights_bytes: &[u8],
    obs_bytes: &[u8],
) -> PyResult<Bound<'py, PyBytes>> {
    if weights_bytes.len() != DANGER_WEIGHT_COUNT * 4 || obs_bytes.len() % (OBS_DIM * 4) != 0 {
        return Err(PyValueError::new_err("invalid danger_predict buffer length"));
    }
    let net = DangerNet::from_bytes(weights_bytes)
        .ok_or_else(|| PyValueError::new_err("non-finite danger weights"))?;
    let n = obs_bytes.len() / (OBS_DIM * 4);
    let mut out = Vec::with_capacity(n * LABEL_DIM * 4);
    let mut obs = [0.0f32; OBS_DIM];
    let mut pred = [0.0f32; LABEL_DIM];
    for row in obs_bytes.chunks_exact(OBS_DIM * 4) {
        for (dst, b) in obs.iter_mut().zip(row.chunks_exact(4)) {
            *dst = f32::from_le_bytes(b.try_into().unwrap());
        }
        net.predict_flat(&obs, &mut pred);
        for f in &pred {
            out.extend_from_slice(&f.to_le_bytes());
        }
    }
    Ok(PyBytes::new(py, &out))
}

#[pymodule]
fn sdr_env(m: &Bound<'_, PyModule>) -> PyResult<()> {
    m.add_function(wrap_pyfunction!(residual::controls, m)?)?;
    m.add_function(wrap_pyfunction!(residual::arena, m)?)?;
    m.add_function(wrap_pyfunction!(sample_danger, m)?)?;
    m.add_function(wrap_pyfunction!(danger_predict, m)?)?;
    m.add_function(wrap_pyfunction!(signature, m)?)?;
    m.add_function(wrap_pyfunction!(simulate, m)?)?;
    Ok(())
}
