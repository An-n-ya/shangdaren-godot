use sdr::*;

fn deck() -> Vec<usize> {
    (0..96).map(|i| (i * 37 % 96) / 4).collect()
}

#[test]
fn deck_validation_and_isolated_branch() {
    let r = Rules::enshi();
    let mut bad = deck();
    bad[0] = 24;
    assert!(Game::new(&r, bad.clone()).is_none());
    bad[0] = 1;
    assert!(Game::new(&r, bad).is_none());
    let mut g = Game::new(&r, deck()).unwrap();
    for _ in 0..58 {
        assert!(g.step(&[]));
    }
    assert_eq!(g.phase(), Phase::Turn);
    let mut copy = g.clone();
    let a = g
        .view(0)
        .unwrap()
        .actions
        .into_iter()
        .find(|a| a.kind == Kind::Discard)
        .unwrap();
    assert!(copy.step(&[a]));
    assert!(g.river().is_empty());
    let pass = |s| Action {
        seat: s,
        kind: Kind::Pass,
        tile: a.tile,
    };
    assert!(!copy.step(&[pass(1), pass(1)]));
    assert!(!copy.step(&[pass(1)]));
    assert_eq!(copy.river(), &[(0, a.tile)]);
    assert!(copy.step(&[pass(2), pass(1)]));
    assert_eq!(copy.phase(), Phase::Draw);
    assert_eq!(copy.seat(), 1);
}

#[test]
fn priority_and_ties() {
    let a = |seat, kind| Action {
        seat,
        kind,
        tile: 0,
    };
    for pair in [
        [a(0, Kind::Chi), a(1, Kind::Peng)],
        [a(0, Kind::Peng), a(1, Kind::Open)],
        [a(0, Kind::Open), a(1, Kind::Hu)],
        [a(2, Kind::Hu), a(0, Kind::Hu)],
    ] {
        assert_eq!(winning_index(&pair), Some(1));
        assert_eq!(winning_index(&[pair[1], pair[0]]), Some(0));
    }
}

#[test]
fn self_play_conserves_cards_and_views() {
    for r in [Rules::enshi(), Rules::classic(), Rules::legacy()] {
        let mut ai = Strategy::new(&r);
        for v2 in [true, false] {
            let mut g = Game::new(&r, deck()).unwrap();
            for _ in 0..500 {
                let mut hidden = [0; 24];
                for &t in g.wall() {
                    hidden[t] += 1;
                }
                for h in g.hands() {
                    for (i, &n) in h.counts.iter().enumerate() {
                        hidden[i] += n;
                    }
                }
                for &s in g.actors() {
                    let view = g.view(s).unwrap();
                    assert_eq!(view.jing_tile, g.jing_tile());
                    if let Some(jing) = view.jing_tile {
                        assert_eq!(jing, deck()[0]);
                        assert!(
                            !view
                                .actions
                                .iter()
                                .any(|a| matches!(a.kind, Kind::Chi | Kind::Added))
                        );
                    }
                    assert_eq!(
                        view.unseen,
                        std::array::from_fn(|i| hidden[i] - view.hand.counts[i])
                    );
                }
                let mut all = hidden;
                for &(_, t) in g.river() {
                    all[t] += 1;
                }
                for m in g.hands().iter().flat_map(|h| &h.melds) {
                    match m.kind {
                        Kind::Chi => {
                            let b = m.tile / 3 * 3;
                            for n in &mut all[b..b + 3] {
                                *n += 1;
                            }
                        }
                        Kind::Peng => all[m.tile] += 3,
                        _ => all[m.tile] += 4,
                    }
                }
                assert_eq!(all, [4; 24]);
                if g.result().is_some() {
                    break;
                }
                g.play(|v| ai.decide(v, v2));
            }
            assert!(g.result().is_some());
            assert!(!g.step(&[]));
        }
    }
}

#[test]
fn flipped_tile_and_claim_restriction() {
    let rules = Rules::enshi();
    // Dealer discards the missing 乙. The next player can complete 孔乙己
    // only by drawing it, even though this tile is jing and the hand scores 16.
    let waiting = [
        0, 0, 0, 3, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 23, 23,
    ];
    let mut wall = deck();
    let mut take = |t| {
        let index = wall.iter().position(|&x| x == t).unwrap();
        wall.remove(index)
    };
    let flipped = take(4);
    let discard = take(4);
    let next = take(4);
    let hand = waiting.map(&mut take);
    wall.insert(0, flipped);
    wall.push(next);
    wall.push(discard);
    for tile in hand.into_iter().rev() {
        let other = wall.remove(1);
        wall.push(other);
        wall.push(tile);
        let dealer = wall.remove(1);
        wall.push(dealer);
    }
    let mut game = Game::new(&rules, wall).unwrap();
    for _ in 0..58 {
        assert!(game.step(&[]));
    }
    assert_eq!(game.jing_tile(), Some(4));
    assert!(game.step(&[Action {
        seat: 0,
        tile: 4,
        kind: Kind::Discard
    }]));
    assert_eq!(game.view(1).unwrap().actions.len(), 1);
    assert!(game.step(&[1, 2].map(|seat| Action {
        seat,
        tile: 4,
        kind: Kind::Pass
    })));
    assert!(game.step(&[]));
    assert!(game.step(&[Action {
        seat: 1,
        tile: 0,
        kind: Kind::SelfDraw
    }]));
    assert_eq!(game.result().unwrap().hu, 32);
}
