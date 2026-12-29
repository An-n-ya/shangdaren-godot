//! Family rules only. IDs match the client roster and the room protocol.
use crate::{
    Game, RankWeights, Strategy, View,
    danger::{DangerNet, DangerWeights, Tracker, decide_with_danger},
};
use std::sync::LazyLock;
// Frozen from training/models/v4/report.json and v6/v6_report.json (4306842).

const RANK: RankWeights = [
    0.980584145,
    1.25155902,
    0.234900296,
    -0.98582232,
    0.0922352597,
    -2.82843804,
    -4.55845594,
    -3.10691237,
    2.39508414,
    6.18236589,
];
const RACE: DangerWeights = [
    48.1785594,
    19.6875203,
    5.85206581,
    -0.354056225,
    2.28002419,
    1.85526408,
    1.77995488,
    2.16548991,
    9.84115257,
    2.7255898,
    0.627367481,
    2.65375899,
    1.30655668,
    0.349981938,
    0.908796038,
    0.704721942,
];
const BALANCE: DangerWeights = [
    7.5, 10.0, 3.5, -3.5, 12.0, 14.0, 5.0, 8.0, 10.0, 5.0, 1.0, 2.2, 1.8, -1.0, 2.0, 1.5,
];
pub const SIGNATURE: [i32; 18] = [6, 1, 4, 24, 24, 255, 0, 0, 2, 1, 1, 0, 8, 0, 4, 16, 8, 12];
static NET: LazyLock<DangerNet> = LazyLock::new(|| {
    DangerNet::from_bytes(include_bytes!("../../training/models/v6/danger_net.bin")).unwrap()
});

pub fn choose(id: u8, g: &Game, v: &View, tr: &Tracker, ai: &mut Strategy) -> usize {
    match id {
        0 => ai.decide(v, false),
        3 => ai.ranked(v, &RANK),
        4 | 5 => decide_with_danger(
            g.rules,
            g.jing_tile(),
            g.wall().len(),
            v,
            std::array::from_fn(|i| g.hands()[i].melds.as_slice()),
            tr,
            ai,
            &RANK,
            &NET,
            if id == 4 { &RACE } else { &BALANCE },
        ),
        _ => ai.decide(v, true),
    }
}
