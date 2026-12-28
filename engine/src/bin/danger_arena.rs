//! Multi-threaded paired evaluation & CEM runner for V4 + Danger Penalty.
//! Usage:
//!   danger_arena <danger_net.bin> <v4_weights_csv> <opponent:v2|v4> <seed> <deals> <workers> [theta_csv ...]
//! Outputs one JSON line per deal or summary JSON depending on `--summary` / `--per-deal`.

use sdr::{
    Action, Game, Kind, RankWeights, Rules, Strategy,
    danger::{DangerNet, DangerWeights, DealMetrics, Tracker, decide_with_danger},
    training::{Rng, deck},
};
use std::{env, fs, thread};

fn parse_v4(s: &str) -> RankWeights {
    s.split(',')
        .map(|x| x.parse::<f32>().unwrap())
        .collect::<Vec<_>>()
        .try_into()
        .unwrap()
}

fn parse_theta(s: &str) -> DangerWeights {
    s.split(',')
        .map(|x| x.parse::<f32>().unwrap())
        .collect::<Vec<_>>()
        .try_into()
        .unwrap()
}

fn play_seat<'a>(
    rules: &'a Rules,
    start: &Game<'a>,
    cand_seat: Option<usize>,
    cand_kind: CandKind<'_>,
    opp_v4: Option<&RankWeights>,
    ai: &mut Strategy<'a>,
) -> Game<'a> {
    let mut g = start.clone();
    let mut tr = Tracker::new();
    let mut buf = [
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
            let idx = if cand_seat == Some(s) {
                match cand_kind {
                    CandKind::V2 => ai.decide(&v, true),
                    CandKind::V4(w) => ai.ranked(&v, w),
                    CandKind::V6(w, net, theta) => decide_with_danger(
                        rules, jing, wall_len, &v, melds, &tr, ai, w, net, theta,
                    ),
                }
            } else if let Some(w) = opp_v4 {
                ai.ranked(&v, w)
            } else {
                ai.decide(&v, true)
            };
            buf[i] = v.actions[idx];
        }
        assert!(tr.step_game(&mut g, &buf[..actors.len()]));
    }
    g
}

#[derive(Clone, Copy)]
enum CandKind<'a> {
    V2,
    V4(&'a RankWeights),
    V6(&'a RankWeights, &'a DangerNet, &'a DangerWeights),
}

fn main() {
    let args: Vec<String> = env::args().skip(1).collect();
    assert!(
        args.len() >= 7,
        "usage: danger_arena <mode:cem|bench> <danger.bin> <v4_csv> <opp:v2|v4> <seed> <deals> <workers> [theta_csv ...]"
    );
    let mode = args[0].as_str();
    let net_bytes = fs::read(&args[1]).expect("read danger.bin");
    let net = DangerNet::from_bytes(&net_bytes).expect("valid danger.bin");
    let v4_w = parse_v4(&args[2]);
    let opp_is_v4 = match args[3].as_str() {
        "v2" => false,
        "v4" => true,
        other => panic!("unknown opponent {other}"),
    };
    let seed: u64 = args[4].parse().unwrap();
    let deals: usize = args[5].parse().unwrap();
    let workers: usize = args[6].parse().unwrap();
    let thetas: Vec<DangerWeights> = args[7..].iter().map(|s| parse_theta(s)).collect();

    let rules = &Rules::enshi();
    let net = &net;
    let v4_w = &v4_w;
    let opp_w = opp_is_v4.then_some(v4_w);
    let thetas = &thetas;

    // Columns: 0 = V2 candidate, 1 = V4 candidate, 2..2+thetas.len() = V6 candidates
    let cols = 2 + thetas.len();
    let mut table = vec![vec![DealMetrics::default(); cols]; deals];
    let chunk = deals.div_ceil(workers);

    thread::scope(|scope| {
        for (k, rows) in table.chunks_mut(chunk).enumerate() {
            scope.spawn(move || {
                let mut ai = Strategy::new(rules);
                for (i, row) in rows.iter_mut().enumerate() {
                    let deal_id = seed + (k * chunk + i) as u64;
                    let start = Game::new(rules, deck(&mut Rng(deal_id))).unwrap();

                    // Col 0: V2 across 3 seats (if opp is V2, 1 homogeneous game covers all 3 seats!)
                    if !opp_is_v4 {
                        let g = play_seat(rules, &start, None, CandKind::V2, None, &mut ai);
                        for s in 0..3 {
                            row[0].record(&g, s);
                        }
                    } else {
                        for s in 0..3 {
                            let g = play_seat(rules, &start, Some(s), CandKind::V2, opp_w, &mut ai);
                            row[0].record(&g, s);
                        }
                    }

                    // Col 1: V4 across 3 seats
                    if opp_is_v4 {
                        let g = play_seat(rules, &start, None, CandKind::V4(v4_w), opp_w, &mut ai);
                        for s in 0..3 {
                            row[1].record(&g, s);
                        }
                    } else {
                        for s in 0..3 {
                            let g =
                                play_seat(rules, &start, Some(s), CandKind::V4(v4_w), None, &mut ai);
                            row[1].record(&g, s);
                        }
                    }

                    // Cols 2..: V6 candidates across 3 seats
                    for (t_idx, theta) in thetas.iter().enumerate() {
                        for s in 0..3 {
                            let g = play_seat(
                                rules,
                                &start,
                                Some(s),
                                CandKind::V6(v4_w, net, theta),
                                opp_w,
                                &mut ai,
                            );
                            row[2 + t_idx].record(&g, s);
                        }
                    }
                }
            });
        }
    });

    if mode == "cem" {
        // Compact fast numeric output per candidate:
        // col wins draws deal_ins signed_hu_sum zero_sum_2x_sum zero_sum_1x_sum win_hu_sum deal_in_hu_sum
        for c in 0..cols {
            let mut wins = 0u64;
            let mut draws = 0u64;
            let mut deal_ins = 0u64;
            let mut signed = 0.0f64;
            let mut zs2 = 0.0f64;
            let mut zs1 = 0.0f64;
            let mut win_hu = 0.0f64;
            let mut di_hu = 0.0f64;
            for r in &table {
                let m = &r[c];
                wins += m.wins as u64;
                draws += m.draws as u64;
                deal_ins += m.deal_ins as u64;
                signed += m.signed_hu as f64;
                zs2 += m.zero_sum_2x as f64;
                zs1 += m.zero_sum_1x as f64;
                win_hu += m.win_hu as f64;
                di_hu += m.deal_in_hu as f64;
            }
            println!(
                "{c} {wins} {draws} {deal_ins} {signed:.4} {zs2:.4} {zs1:.4} {win_hu:.4} {di_hu:.4}"
            );
        }
    } else if mode == "bench" {
        // Emit per-deal binary or space-separated rows so Python computes exact paired CIs for every metric!
        // Format per line (deal): for each col, `wins draws deal_ins signed_hu zs2 zs1 win_hu di_hu`
        for r in &table {
            let mut parts = Vec::with_capacity(cols * 8);
            for m in r {
                parts.push(format!(
                    "{} {} {} {:.4} {:.4} {:.4} {:.4} {:.4}",
                    m.wins,
                    m.draws,
                    m.deal_ins,
                    m.signed_hu,
                    m.zero_sum_2x,
                    m.zero_sum_1x,
                    m.win_hu,
                    m.deal_in_hu
                ));
            }
            println!("{}", parts.join(" "));
        }
    } else {
        panic!("unknown mode {mode}");
    }
}
