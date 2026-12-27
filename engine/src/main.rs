use sdr::*;
use std::{env, thread, time::Instant};

use sdr::training::{Rng, deck};
fn main() {
    let args: Vec<_> = env::args().collect();
    let [_, mode, games, threads, preset, seed, tail @ ..] = args.as_slice() else {
        eprintln!("sdr v1|v2|random GAMES THREADS enshi|classic|legacy SEED [trace]");
        std::process::exit(2)
    };
    let trace = tail == ["trace"];
    let games = games.parse::<usize>().unwrap();
    let threads = threads.parse::<usize>().unwrap();
    let seed = seed.parse::<u64>().unwrap();
    assert!(games > 0 && (1..=256).contains(&threads) && (!trace || threads == 1));
    assert!(matches!(mode.as_str(), "v1" | "v2" | "random"));
    let rules = &match preset.as_str() {
        "enshi" => Rules::enshi(),
        "classic" => Rules::classic(),
        "legacy" => Rules::legacy(),
        _ => panic!("unknown preset"),
    };
    let start = Instant::now();
    let mut total = [0u64; 5];
    thread::scope(|scope| {
        let workers: Vec<_> = (0..threads)
            .map(|i| {
                scope.spawn(move || {
                    let mut ai = Strategy::new(rules);
                    let mut stats = [0u64; 5];
                    for id in (i..games).step_by(threads) {
                        let mut rng = Rng(seed.wrapping_add(id as u64));
                        let deck = deck(&mut rng);
                        if trace {
                            println!("{deck:?}");
                        }
                        let mut game = Game::new(rules, deck).unwrap();
                        while game.result().is_none() {
                            game.play(|v| {
                                let k = if mode == "random" {
                                    rng.pick(v.actions.len())
                                } else {
                                    ai.decide(v, mode == "v2")
                                };
                                if trace {
                                    let a: Vec<_> = v.actions.iter().map(|a| a.code()).collect();
                                    println!("[{k},{a:?},{:?},{:?}]", v.hand.counts, v.unseen);
                                }
                                stats[0] += u64::from(v.actions.len() > 1);
                                k
                            });
                        }
                        let r = game.result().unwrap();
                        stats[1 + r.winner.unwrap_or(3)] += 1;
                        if trace {
                            println!(
                                "[{},{},{}]",
                                r.winner.map_or(-1, |s| s as i32),
                                r.hu,
                                r.self_draw
                            );
                        }
                    }
                    stats
                })
            })
            .collect();
        for w in workers {
            for (x, y) in total.iter_mut().zip(w.join().unwrap()) {
                *x += y;
            }
        }
    });
    let dt = start.elapsed().as_secs_f64();
    eprintln!(
        "{mode} {preset} threads={threads} games={games} seconds={dt:.3} games/s={:.2} decisions/s={:.2} decisions={} wins/draws={:?}",
        games as f64 / dt,
        total[0] as f64 / dt,
        total[0],
        &total[1..]
    );
}
