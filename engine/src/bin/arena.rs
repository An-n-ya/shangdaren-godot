// One line per deal: V2 baseline win count followed by each candidate's
// win count across all three seats, on exactly the same shuffled deck.
use sdr::{
    Game, RankWeights, Rules, Strategy,
    training::{Rng, deck},
};
use std::{env, thread};

fn main() {
    let mut args = env::args().skip(1);
    let seed: u64 = args.next().unwrap().parse().unwrap();
    let deals: usize = args.next().unwrap().parse().unwrap();
    let workers: usize = args.next().unwrap().parse().unwrap();
    let models: Vec<RankWeights> = args
        .map(|s| {
            s.split(',')
                .map(|x| x.parse().unwrap())
                .collect::<Vec<_>>()
                .try_into()
                .unwrap()
        })
        .collect();
    assert!(workers > 0 && deals > 0 && !models.is_empty());
    let rules = &Rules::enshi();
    let models = &models;
    let mut results = vec![vec![0u8; models.len() + 1]; deals];
    let chunk = deals.div_ceil(workers);
    thread::scope(|scope| {
        for (k, rows) in results.chunks_mut(chunk).enumerate() {
            scope.spawn(move || {
                let mut ai = Strategy::new(rules);
                for (i, row) in rows.iter_mut().enumerate() {
                    let start =
                        Game::new(rules, deck(&mut Rng(seed + (k * chunk + i) as u64))).unwrap();
                    for (j, n) in row.iter_mut().enumerate() {
                        for seat in 0..if j == 0 { 1 } else { 3 } {
                            let mut game = start.clone();
                            while game.result().is_none() {
                                game.play(|v| {
                                    if j > 0 && v.actions[0].seat == seat {
                                        ai.ranked(v, &models[j - 1])
                                    } else {
                                        ai.decide(v, true)
                                    }
                                });
                            }
                            let winner = game.result().unwrap().winner;
                            *n += u8::from(if j == 0 {
                                winner.is_some()
                            } else {
                                winner == Some(seat)
                            });
                        }
                    }
                }
            });
        }
    });
    for row in results {
        println!(
            "{}",
            row.iter().map(u8::to_string).collect::<Vec<_>>().join(" ")
        );
    }
}
