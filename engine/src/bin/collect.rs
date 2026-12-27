use sdr::{training::*, *};
use std::{
    env,
    fs::OpenOptions,
    io::{BufWriter, Write},
    thread,
};
fn main() {
    let a: Vec<_> = env::args().collect();
    if a.len() == 2 && a[1] == "signature" {
        println!("{:?}", Rules::enshi().signature());
        return;
    }
    let dir = &a[1];
    let start = a[2].parse::<u32>().unwrap();
    let count = a[3].parse::<u32>().unwrap();
    let workers = a[4].parse::<u32>().unwrap();
    let profiles: Vec<_> = a[5..]
        .iter()
        .map(|s| {
            let (weight, params) = s.split_once(':').unwrap();
            let scores: Vec<u8> = params.split(',').map(|x| x.parse().unwrap()).collect();
            let r = Rules::enshi().with_scores(scores.try_into().unwrap());
            (weight.parse::<usize>().unwrap(), r.signature(), r)
        })
        .collect();
    let weight: usize = profiles.iter().map(|p| p.0).sum();
    assert!(weight > 0 && workers > 0 && count > 0);
    let profiles = &profiles;
    thread::scope(|scope| {
        for w in 0..workers {
            scope.spawn(move || {
                let file = OpenOptions::new()
                    .write(true)
                    .create_new(true)
                    .open(format!("{dir}/{w:03}.bin"))
                    .unwrap();
                let mut buf = BufWriter::with_capacity(1 << 20, file);
                let mut ais: Vec<_> = profiles.iter().map(|p| Strategy::new(&p.2)).collect();
                let mut rows = Vec::with_capacity(128);
                for id in (start + w..start.checked_add(count).unwrap()).step_by(workers as usize) {
                    let mut rng = Rng(id as u64);
                    let mut slot = Rng(id as u64 ^ 0xbeef0123).pick(weight);
                    let j = profiles
                        .iter()
                        .position(|p| {
                            if slot < p.0 {
                                true
                            } else {
                                slot -= p.0;
                                false
                            }
                        })
                        .unwrap();
                    let (_, sig, rules) = &profiles[j];
                    let mut g = Game::new(rules, deck(&mut rng)).unwrap();
                    while g.result().is_none() {
                        let mut pending = vec![];
                        for &s in g.actors() {
                            let v = g.view(s).unwrap();
                            let a = v.actions[ais[j].decide(&v, true)];
                            if v.actions.len() > 1 {
                                let mut row = encode(&g, &v, sig);
                                row[120] = action_id(a);
                                row[124..].copy_from_slice(&id.to_le_bytes());
                                rows.push(row);
                            }
                            pending.push(a);
                        }
                        assert!(g.step(&pending));
                    }
                    let r = g.result().unwrap();
                    for mut row in rows.drain(..) {
                        row[121] = r.winner.map_or(3, |s| s as u8);
                        row[122..124].copy_from_slice(&r.hu.to_le_bytes());
                        buf.write_all(&row).unwrap();
                    }
                }
                buf.flush().unwrap();
            });
        }
    });
}
