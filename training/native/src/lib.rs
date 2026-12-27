//! Batched, simultaneous game steps. The Python callback never gets hidden cards.
use pyo3::{exceptions::PyValueError, prelude::*, types::PyBytes};
use sdr::{training::*, *};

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

#[pymodule]
fn sdr_env(m: &Bound<'_, PyModule>) -> PyResult<()> {
    m.add_function(wrap_pyfunction!(signature, m)?)?;
    m.add_function(wrap_pyfunction!(simulate, m)?)?;
    Ok(())
}
