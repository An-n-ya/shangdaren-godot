//! Fixed SDRNet and SDR4 ranker inference. Keep encoding in sync with training/net.py.
use crate::View;
use crate::training::{Row, action_id};

pub const RANK_LEN: usize = 26 + 10 * 4 + 32;
pub const LEN: usize = 26 + 54742 * 4 + 32;
pub struct Policy {
    pub version: u32,
    signature: [u8; 18],
    weights: Vec<f32>,
}

fn dense<const N: usize>(w: &mut &[f32], input: &[f32], relu: bool) -> [f32; N] {
    let (matrix, tail) = w.split_at(N * input.len());
    let (bias, tail) = tail.split_at(N);
    *w = tail;
    std::array::from_fn(|i| {
        let row = &matrix[i * input.len()..(i + 1) * input.len()];
        let y = row.iter().zip(input).fold(bias[i], |v, (a, b)| v + a * b);
        if relu { y.max(0.) } else { y }
    })
}
impl Policy {
    // The Godot loader checks the trailing SHA-256 before calling this parser.
    pub fn parse(data: &[u8]) -> Option<Self> {
        let rank = data.len() == RANK_LEN && &data[..4] == b"SDR4";
        if !rank && (data.len() != LEN || &data[..4] != b"SDR1") {
            return None;
        }
        let version = u32::from_le_bytes(data[4..8].try_into().ok()?);
        let signature: [u8; 18] = data[8..26].try_into().ok()?;
        let weights: Vec<_> = data[26..data.len() - 32]
            .chunks_exact(4)
            .map(|x| f32::from_le_bytes(x.try_into().unwrap()))
            .collect();
        if (rank && (version != 4 || signature[8] != 2))
            || version == 0
            || version > 999999
            || weights.iter().any(|x| !x.is_finite() || x.abs() > 1000.)
        {
            return None;
        }
        Some(Self {
            version,
            signature,
            weights,
        })
    }
    pub fn rank_weights(&self, x: &Row) -> Option<&crate::RankWeights> {
        if x[96..114] != self.signature {
            return None;
        }
        self.weights.as_slice().try_into().ok()
    }
    pub fn logits(&self, x: &Row) -> Option<[f32; 53]> {
        if self.weights.len() == 10 || x[96..114] != self.signature {
            return None;
        }
        let f = |i: usize| x[i] as f32;
        let mut local = [[0.; 64]; 8];
        let mut global = [0.; 160];
        for (i, value) in global.iter_mut().take(5).enumerate() {
            *value = f(96 + i) / 16.;
        }
        for i in 0..11 {
            global[5 + i] = f(103 + i) / 8.;
        }
        global[16..21].copy_from_slice(&[
            f(114) / 8.,
            f(115) / 8.,
            f(118) / 4.,
            f(119) / 4.,
            u8::from(x[116] > 0) as f32,
        ]);
        global[29..32].copy_from_slice(&[
            u8::from(x[114] == 0) as f32,
            ((x[117] >> 1) & 1) as f32,
            ((x[117] >> 2) & 1) as f32,
        ]);
        let (local_weights, mut w) = self.weights.split_at(96 * 57 + 64 * 97);
        for (r, features) in local.iter_mut().enumerate() {
            let mut input = [0.; 56];
            for i in 0..3 {
                let t = r * 3 + i;
                let (c, u, m, a) = (x[t], x[t + 24], x[t + 48], x[t + 72]);
                let flags = [
                    c,
                    (c == 0) as u8,
                    (c == 1) as u8,
                    (c == 2) as u8,
                    (c >= 3) as u8,
                    u,
                    (u == 0) as u8,
                    (u == 1) as u8,
                    (u >= 3) as u8,
                    m % 8,
                    (m >= 8) as u8,
                    (m >= 16) as u8,
                    a % 2,
                    (a & 2 != 0) as u8,
                    (x[116] as usize == t + 1) as u8,
                    if x[104] == 2 { (a >> 2) & 1 } else { c + u },
                ];
                input[i * 16..i * 16 + 16].copy_from_slice(&flags.map(f32::from));
            }
            let score = ((x[101] >> r) & 1) as f32;
            let jing = if x[104] == 2 {
                u8::from(x[72 + 3 * r..75 + 3 * r].iter().any(|a| a & 4 != 0)) as f32
            } else {
                ((x[102] >> r) & 1) as f32
            };
            global[21 + r] = score;
            for i in 0..7 {
                input[48 + i] = f(107 + i) / 8.
                    * if i < 5 || (x[104] == 2 && i == 6) {
                        score
                    } else {
                        jing
                    };
            }
            input[55] = jing;
            let mut l = local_weights;
            let hidden = dense::<96>(&mut l, &input, true);
            *features = dense(&mut l, &hidden, true);
            for (i, &v) in features.iter().enumerate() {
                global[32 + i] += v / 8.;
                global[96 + i] = global[96 + i].max(v);
            }
        }
        let hidden = dense::<128>(&mut w, &global, true);
        let z = dense::<64>(&mut w, &hidden, true);
        let (moves, mut special) = w.split_at(96 * 129 + 12 * 97);
        let mut out = [0.; 53];
        let mut pair = [0.; 128];
        pair[64..].copy_from_slice(&z);
        for (r, features) in local.iter().enumerate() {
            pair[..64].copy_from_slice(features);
            let mut layer = moves;
            let hidden = dense::<96>(&mut layer, &pair, true);
            let scores = dense::<12>(&mut layer, &hidden, false);
            out[r * 3..r * 3 + 3].copy_from_slice(&scores[..3]);
            out[24 + r * 3..27 + r * 3].copy_from_slice(&scores[3..6]);
        }
        out[48..].copy_from_slice(&dense::<10>(&mut special, &z, false)[..5]);
        out.iter().all(|x| x.is_finite()).then_some(out)
    }
    pub fn select(&self, x: &Row, v: &View, allowed: &[i32]) -> Option<usize> {
        let logits = self.logits(x)?;
        v.actions
            .iter()
            .enumerate()
            .filter(|(i, _)| allowed.contains(&(*i as i32)))
            .map(|(i, &a)| (i, action_id(a) as usize))
            .max_by(|(_, a), (_, b)| logits[*a].total_cmp(&logits[*b]).then(b.cmp(a)))
            .map(|(i, _)| i)
    }
}
