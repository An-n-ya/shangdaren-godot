//! Public history tracker, opponent danger network, and Akochan-style V4+Danger evaluator.
//! Inference strictly observes public events and the acting player's own hand.

use crate::strategy::{Score, rank};
use crate::{Action, Counts, Game, Hand, Kind, Meld, Phase, RankWeights, Rules, Strategy, View, winning_index};

pub const TILE_FEAT: usize = 28;
pub const GLOBAL_FEAT: usize = 32;
pub const OBS_DIM: usize = 24 * TILE_FEAT + GLOBAL_FEAT; // 704
pub const LABEL_DIM: usize = 24 * 8 + 4; // 196
pub const DANGER_WEIGHT_COUNT: usize =
    (64 * 28 + 64)
    + (128 * 192 + 128)
    + (128 * 128 + 128)
    + (128 * 288 + 128)
    + (128 * 128 + 128)
    + (4 * 128 + 4)
    + (96 * 320 + 96)
    + (8 * 96 + 8); // 128,684

pub type DangerWeights = [f32; 16];

/// Exact V4 reproduction weights inside the continuous DangerWeights space.
pub const V4_EXACT_DANGER_WEIGHTS: DangerWeights = [
    500.0, 0.0, 0.0, 0.0,
    0.0, 0.0, 0.0, 0.0,
    0.0, 0.0, 0.0, 0.0,
    0.0, 0.0, 0.0, 0.0,
];

#[derive(Clone)]
pub struct Tracker {
    pub turn: u8,
    pub draws: [u8; 3],
    pub total_discards: [u8; 3],
    pub discard_count: [[u8; 24]; 3],
    pub last_discard_turn: [[u8; 24]; 3],
    pub last_discard_draw: [[u8; 24]; 3], // u8::MAX = never
    pub after_peng_discard: [[bool; 24]; 3],
    pub passed_peng: [[bool; 24]; 3],
    pub last_pass_draw: [[u8; 24]; 3], // u8::MAX = never
    pub passed_hu_since_change: [[bool; 24]; 3],
    pub self_discard_since_change: [[bool; 24]; 3],
}

impl Default for Tracker {
    fn default() -> Self {
        Self::new()
    }
}

impl Tracker {
    pub fn new() -> Self {
        Self {
            turn: 0,
            draws: [0; 3],
            total_discards: [0; 3],
            discard_count: [[0; 24]; 3],
            last_discard_turn: [[0; 24]; 3],
            last_discard_draw: [[u8::MAX; 24]; 3],
            after_peng_discard: [[false; 24]; 3],
            passed_peng: [[false; 24]; 3],
            last_pass_draw: [[u8::MAX; 24]; 3],
            passed_hu_since_change: [[false; 24]; 3],
            self_discard_since_change: [[false; 24]; 3],
        }
    }

    fn clear_since_change(&mut self, seat: usize) {
        self.passed_hu_since_change[seat] = [false; 24];
        self.self_discard_since_change[seat] = [false; 24];
    }

    pub fn on_draw(&mut self, seat: usize) {
        self.draws[seat] = self.draws[seat].saturating_add(1);
        self.clear_since_change(seat);
    }

    /// Observe ONLY the public resolved table outcome of a step.
    pub fn on_public_outcome(
        &mut self,
        phase_before: Phase,
        active_seat: usize,
        claim_tile: Option<usize>,
        meld_lens: [usize; 3],
        resolved: Action,
    ) {
        match phase_before {
            Phase::Turn | Phase::DiscardOnly => match resolved.kind {
                Kind::Discard => {
                    let s = resolved.seat;
                    let t = resolved.tile;
                    self.turn = self.turn.saturating_add(1);
                    self.total_discards[s] = self.total_discards[s].saturating_add(1);
                    self.discard_count[s][t] = self.discard_count[s][t].saturating_add(1);
                    self.last_discard_turn[s][t] = self.turn;
                    self.last_discard_draw[s][t] = self.draws[s];
                    if phase_before == Phase::DiscardOnly {
                        self.after_peng_discard[s][t] = true;
                    } else {
                        self.self_discard_since_change[s][t] = true;
                    }
                }
                Kind::Concealed | Kind::Added => {
                    self.clear_since_change(resolved.seat);
                }
                _ => {}
            },
            Phase::Claim => {
                let t = claim_tile.unwrap();
                match resolved.kind {
                    Kind::Pass => {
                        for offset in 1..=2 {
                            let r = (active_seat + offset) % 3;
                            self.passed_hu_since_change[r][t] = true;
                            if meld_lens[r] < 6 {
                                self.passed_peng[r][t] = true;
                                self.last_pass_draw[r][t] = self.draws[r];
                            }
                        }
                    }
                    Kind::Peng | Kind::Open | Kind::Chi => {
                        let claimer = resolved.seat;
                        let other = 3 - active_seat - claimer;
                        self.passed_hu_since_change[other][t] = true;
                        if resolved.kind == Kind::Peng && other < claimer && meld_lens[other] < 6 {
                            self.passed_peng[other][t] = true;
                            self.last_pass_draw[other][t] = self.draws[other];
                        }
                        self.clear_since_change(claimer);
                    }
                    _ => {}
                }
            }
            _ => {}
        }
    }

    /// Advance a game by one step while updating only public history.
    pub fn step_game(&mut self, g: &mut Game, actions: &[Action]) -> bool {
        let phase_before = g.phase();
        let active_seat = g.seat();
        if actions.is_empty() {
            let ok = g.step(&[]);
            if ok && phase_before == Phase::Draw && g.phase() == Phase::Turn {
                self.on_draw(active_seat);
            }
            return ok;
        }
        let claim_tile = (phase_before == Phase::Claim)
            .then(|| g.river().last().map(|x| x.1))
            .flatten();
        let meld_lens = [
            g.hands()[0].melds.len(),
            g.hands()[1].melds.len(),
            g.hands()[2].melds.len(),
        ];
        let resolved = actions[winning_index(actions).unwrap()];
        let ok = g.step(actions);
        if ok {
            self.on_public_outcome(phase_before, active_seat, claim_tile, meld_lens, resolved);
        }
        ok
    }
}

/// Extract 704-dim strictly observable feature vector (no opponent hidden cards or wall order).
#[allow(clippy::too_many_arguments)]
pub fn extract_obs(
    rules: &Rules,
    jing_tile: Option<usize>,
    wall_len: usize,
    seat: usize,
    v: &View,
    public_melds: [&[Meld]; 3],
    tr: &Tracker,
    out: &mut [f32; OBS_DIM],
) {
    out.fill(0.0);
    let opp1 = (seat + 1) % 3;
    let opp2 = (seat + 2) % 3;

    let mut row_unseen = [0u8; 8];
    let mut opp1_row_disc = [0u8; 8];
    let mut opp2_row_disc = [0u8; 8];
    for r in 0..8 {
        for k in 0..3 {
            let t = 3 * r + k;
            row_unseen[r] += v.unseen[t];
            opp1_row_disc[r] += tr.discard_count[opp1][t];
            opp2_row_disc[r] += tr.discard_count[opp2][t];
        }
    }

    let opp1_meld_map = meld_type_by_tile(public_melds[opp1]);
    let opp2_meld_map = meld_type_by_tile(public_melds[opp2]);

    for t in 0..24 {
        let r = t / 3;
        let u = v.unseen[t];
        let sib_unseen = row_unseen[r] - u;
        let impossible = if rules.mixed_pairs {
            row_unseen[r] == 0
        } else {
            u == 0
        };
        let x = &mut out[t * TILE_FEAT..(t + 1) * TILE_FEAT];
        x[0] = v.hand.counts[t] as f32 / 4.0;
        x[1] = u as f32 / 4.0;
        x[2] = f32::from(u == 0);
        x[3] = f32::from(u >= 2);
        x[4] = f32::from(t == 0);
        x[5] = f32::from(jing_tile == Some(t));
        x[6] = f32::from(matches!(t, 1 | 2));
        x[7] = tr.discard_count[seat][t] as f32 / 4.0;

        fill_opp_tile(
            &mut x[8..18],
            opp1,
            t,
            sib_unseen,
            opp1_row_disc[r],
            opp1_meld_map[t],
            impossible,
            tr,
        );
        fill_opp_tile(
            &mut x[18..28],
            opp2,
            t,
            sib_unseen,
            opp2_row_disc[r],
            opp2_meld_map[t],
            impossible,
            tr,
        );
        x[26] = f32::from(u == 1);
    }

    let g = &mut out[24 * TILE_FEAT..];
    g[0] = wall_len as f32 / 38.0;
    g[1] = tr.turn as f32 / 38.0;
    g[2 + seat] = 1.0;
    g[5] = f32::from(jing_tile == Some(0));
    g[6] = f32::from(jing_tile.is_some_and(|j| j == 1 || j == 2));
    g[7] = public_melds[seat].len() as f32 / 6.0;
    g[8] = rules.fixed(public_melds[seat], jing_tile) as f32 / 32.0;
    g[9] = v.unseen.iter().map(|&n| n as f32).sum::<f32>() / 76.0;

    fill_opp_global(&mut g[10..21], rules, jing_tile, opp1, public_melds[opp1], tr);
    fill_opp_global(&mut g[21..32], rules, jing_tile, opp2, public_melds[opp2], tr);
}

#[allow(clippy::too_many_arguments)]
fn fill_opp_tile(
    dst: &mut [f32],
    opp: usize,
    t: usize,
    sib_unseen: u8,
    row_disc: u8,
    meld_val: f32,
    impossible: bool,
    tr: &Tracker,
) {
    dst[0] = tr.discard_count[opp][t] as f32 / 4.0;
    dst[1] = tr.last_discard_turn[opp][t] as f32 / 38.0;
    dst[2] = f32::from(tr.after_peng_discard[opp][t]);
    dst[3] = meld_val;
    dst[4] = f32::from(tr.passed_peng[opp][t]);
    dst[5] = if tr.last_pass_draw[opp][t] == u8::MAX {
        0.0
    } else {
        1.0 / (1.0 + tr.draws[opp].saturating_sub(tr.last_pass_draw[opp][t]) as f32)
    };
    dst[6] = if tr.last_discard_draw[opp][t] == u8::MAX {
        0.0
    } else {
        1.0 / (1.0 + tr.draws[opp].saturating_sub(tr.last_discard_draw[opp][t]) as f32)
    };
    let safe_recent =
        impossible || tr.passed_hu_since_change[opp][t] || tr.self_discard_since_change[opp][t];
    dst[7] = f32::from(safe_recent);
    dst[8] = sib_unseen as f32 / 8.0;
    dst[9] = row_disc as f32 / 8.0;
}

fn fill_opp_global(
    dst: &mut [f32],
    rules: &Rules,
    jing_tile: Option<usize>,
    opp: usize,
    melds: &[Meld],
    tr: &Tracker,
) {
    let m_len = melds.len();
    let fixed = rules.fixed(melds, jing_tile);
    let min_hu = rules.min[opp];
    let gangs = melds
        .iter()
        .filter(|m| !matches!(m.kind, Kind::Chi | Kind::Peng))
        .count();
    let concealed_est = 19usize.saturating_sub(3 * m_len);
    dst[0] = m_len as f32 / 6.0;
    dst[1] = f32::from(m_len >= 3);
    dst[2] = f32::from(m_len >= 4);
    dst[3] = f32::from(m_len >= 5);
    dst[4] = concealed_est as f32 / 20.0;
    dst[5] = fixed as f32 / 32.0;
    dst[6] = f32::from(fixed >= min_hu);
    dst[7] = min_hu.saturating_sub(fixed) as f32 / 24.0;
    dst[8] = tr.draws[opp] as f32 / 16.0;
    dst[9] = tr.total_discards[opp] as f32 / 16.0;
    dst[10] = gangs as f32 / 3.0;
}

fn meld_type_by_tile(melds: &[Meld]) -> [f32; 24] {
    let mut out = [0.0; 24];
    for m in melds {
        out[m.tile] = match m.kind {
            Kind::Chi => 0.25,
            Kind::Peng => 0.5,
            Kind::Open | Kind::Added => 0.75,
            Kind::Concealed => 1.0,
            _ => 0.0,
        };
    }
    out
}

/// Supervised training targets ONLY (never called during evaluation or inference).
/// Layout (196 floats):
/// [0..24]: deal_1, [24..48]: deal_2, [48..72]: deal_any,
/// [72..96]: hu_1 (full hu), [96..120]: hu_2 (full hu),
/// [120..144]: pair_1, [144..168]: pair_2, [168..192]: hold_any,
/// [192..196]: [tenpai_1, tenpai_2, cost_1 / 8.0, cost_2 / 8.0]
pub fn extract_oracle_labels(
    g: &Game,
    rules: &Rules,
    seat: usize,
    ai: &mut Strategy,
    out: &mut [f32; LABEL_DIM],
) {
    out.fill(0.0);
    let opp1 = (seat + 1) % 3;
    let opp2 = (seat + 2) % 3;
    let jing = g.jing_tile();
    let hands = g.hands();
    let hidden = g.hidden();

    for (idx, opp) in [opp1, opp2].into_iter().enumerate() {
        let h = &hands[opp];
        let opp_unseen: Counts = std::array::from_fn(|t| hidden[t] - h.counts[t]);
        let dummy_view = View {
            jing_tile: jing,
            hand: h,
            unseen: opp_unseen,
            min: rules.min[opp],
            actions: Vec::new(),
        };
        // If opp is currently the active 20-tile turn holder (impossible when seat != opp in Turn,
        // possible only if opp discarded in Claim where opp now has 19-3m tiles), opp always has
        // resting tile count 19 - 3*melds here.
        let total_cards = h.counts.iter().sum::<u8>() as usize + 3 * h.melds.len();
        let opp_must_discard = total_cards == 18 + 2 * rules.pairs as usize;
        let (s, _, _) = ai.search(h, &dummy_view, opp_must_discard, true, None, None);
        let cost = 255 - s.quality;

        let mut any_claim_win = false;
        for t in 0..24 {
            if !opp_must_discard && h.counts[t] < 4 && opp_unseen[t] > 0 {
                let mut h_claim = h.clone();
                h_claim.counts[t] += 1;
                if let Some(half_hu) = rules.win(&h_claim, rules.min[opp], jing, Some(t)) {
                    out[idx * 24 + t] = 1.0;
                    out[48 + t] = 1.0;
                    out[(3 + idx) * 24 + t] = half_hu as f32 / 2.0;
                    any_claim_win = true;
                }
            }
            if h.counts[t] >= 2 {
                out[(5 + idx) * 24 + t] = 1.0;
            }
            if h.counts[t] >= 1 {
                out[7 * 24 + t] = 1.0;
            }
        }
        let is_tenpai = cost <= 1 || any_claim_win;
        out[192 + idx] = f32::from(is_tenpai);
        out[194 + idx] = (cost.clamp(1, 8) as f32) / 8.0;
    }
}

#[derive(Clone, Copy)]
pub struct DangerPred {
    pub p_deal_1: [f32; 24],
    pub p_deal_2: [f32; 24],
    pub p_deal_any: [f32; 24],
    pub hu_1: [f32; 24],
    pub hu_2: [f32; 24],
    pub p_pair_1: [f32; 24],
    pub p_pair_2: [f32; 24],
    pub p_hold_any: [f32; 24],
    pub p_tenpai: [f32; 2],
    pub pred_cost: [f32; 2],
}

pub struct DangerNet {
    weights: Vec<f32>,
}

fn dense<const N: usize>(w: &mut &[f32], input: &[f32], relu: bool) -> [f32; N] {
    let (matrix, tail) = w.split_at(N * input.len());
    let (bias, tail) = tail.split_at(N);
    *w = tail;
    std::array::from_fn(|i| {
        let row = &matrix[i * input.len()..(i + 1) * input.len()];
        let y = row.iter().zip(input).fold(bias[i], |v, (a, b)| v + a * b);
        if relu { y.max(0.0) } else { y }
    })
}

#[inline]
fn sigmoid(x: f32) -> f32 {
    1.0 / (1.0 + (-x.clamp(-40.0, 40.0)).exp())
}

#[inline]
fn softplus(x: f32) -> f32 {
    if x > 20.0 {
        x
    } else if x < -20.0 {
        x.exp()
    } else {
        (1.0 + x.exp()).ln()
    }
}

impl DangerNet {
    pub fn from_bytes(bytes: &[u8]) -> Option<Self> {
        if bytes.len() != DANGER_WEIGHT_COUNT * 4 {
            return None;
        }
        let weights: Vec<f32> = bytes
            .chunks_exact(4)
            .map(|b| f32::from_le_bytes(b.try_into().unwrap()))
            .collect();
        if weights.iter().any(|x| !x.is_finite()) {
            return None;
        }
        Some(Self { weights })
    }

    pub fn predict(&self, obs: &[f32; OBS_DIM]) -> DangerPred {
        let mut w = self.weights.as_slice();
        let (tile_w, rest) = w.split_at(64 * 28 + 64);
        w = rest;
        let (wheel_w1, rest) = w.split_at(128 * 192 + 128);
        w = rest;
        let (wheel_w2, rest) = w.split_at(128 * 128 + 128);
        w = rest;
        let (global_w1, rest) = w.split_at(128 * 288 + 128);
        w = rest;
        let (global_w2, rest) = w.split_at(128 * 128 + 128);
        w = rest;
        let (ghead_w, rest) = w.split_at(4 * 128 + 4);
        w = rest;
        let (out_w1, out_w2) = w.split_at(96 * 320 + 96);
        debug_assert_eq!(out_w2.len(), 8 * 96 + 8);

        let mut tile_h = [[0.0f32; 64]; 24];
        for t in 0..24 {
            let mut tw = tile_w;
            tile_h[t] = dense::<64>(&mut tw, &obs[t * TILE_FEAT..(t + 1) * TILE_FEAT], true);
        }

        let mut wheel_h = [[0.0f32; 128]; 8];
        let mut g_in = [0.0f32; 288];
        g_in[128..256].fill(f32::NEG_INFINITY);
        for r in 0..8 {
            let mut winp = [0.0f32; 192];
            winp[..64].copy_from_slice(&tile_h[3 * r]);
            winp[64..128].copy_from_slice(&tile_h[3 * r + 1]);
            winp[128..192].copy_from_slice(&tile_h[3 * r + 2]);
            let mut ww1 = wheel_w1;
            let w1 = dense::<128>(&mut ww1, &winp, true);
            let mut ww2 = wheel_w2;
            let w2 = dense::<128>(&mut ww2, &w1, false);
            for i in 0..128 {
                let val = (w1[i] + w2[i]).max(0.0);
                wheel_h[r][i] = val;
                g_in[i] += val / 8.0;
                if val > g_in[128 + i] {
                    g_in[128 + i] = val;
                }
            }
        }
        g_in[256..288].copy_from_slice(&obs[24 * TILE_FEAT..]);

        let mut gw1 = global_w1;
        let g1 = dense::<128>(&mut gw1, &g_in, true);
        let mut gw2 = global_w2;
        let g2 = dense::<128>(&mut gw2, &g1, false);
        let g_h: [f32; 128] = std::array::from_fn(|i| (g1[i] + g2[i]).max(0.0));

        let mut ghw = ghead_w;
        let gh = dense::<4>(&mut ghw, &g_h, false);
        let p_tenpai = [sigmoid(gh[0]), sigmoid(gh[1])];
        let pred_cost = [(gh[2] * 8.0).clamp(1.0, 8.0), (gh[3] * 8.0).clamp(1.0, 8.0)];

        let mut pred = DangerPred {
            p_deal_1: [0.0; 24],
            p_deal_2: [0.0; 24],
            p_deal_any: [0.0; 24],
            hu_1: [0.0; 24],
            hu_2: [0.0; 24],
            p_pair_1: [0.0; 24],
            p_pair_2: [0.0; 24],
            p_hold_any: [0.0; 24],
            p_tenpai,
            pred_cost,
        };

        let mut o_in = [0.0f32; 320];
        o_in[192..320].copy_from_slice(&g_h);
        for r in 0..8 {
            let row_unseen_zero = (0..3).all(|k| obs[(3 * r + k) * TILE_FEAT + 2] > 0.5);
            o_in[64..192].copy_from_slice(&wheel_h[r]);
            for k in 0..3 {
                let t = 3 * r + k;
                o_in[..64].copy_from_slice(&tile_h[t]);
                let mut ow1 = out_w1;
                let h1 = dense::<96>(&mut ow1, &o_in, true);
                let mut ow2 = out_w2;
                let raw = dense::<8>(&mut ow2, &h1, false);
                let u = (obs[t * TILE_FEAT + 1] * 4.0).round() as i32;

                pred.p_deal_1[t] = if row_unseen_zero { 0.0 } else { sigmoid(raw[0]) };
                pred.p_deal_2[t] = if row_unseen_zero { 0.0 } else { sigmoid(raw[1]) };
                pred.p_deal_any[t] = if row_unseen_zero { 0.0 } else { sigmoid(raw[2]) };
                pred.hu_1[t] = 12.0 + softplus(raw[3]);
                pred.hu_2[t] = 12.0 + softplus(raw[4]);
                pred.p_pair_1[t] = if u < 2 { 0.0 } else { sigmoid(raw[5]) };
                pred.p_pair_2[t] = if u < 2 { 0.0 } else { sigmoid(raw[6]) };
                pred.p_hold_any[t] = if u < 1 { 0.0 } else { sigmoid(raw[7]) };
            }
        }
        pred
    }

    pub fn predict_flat(&self, obs: &[f32; OBS_DIM], out: &mut [f32; LABEL_DIM]) {
        let p = self.predict(obs);
        out[0..24].copy_from_slice(&p.p_deal_1);
        out[24..48].copy_from_slice(&p.p_deal_2);
        out[48..72].copy_from_slice(&p.p_deal_any);
        out[72..96].copy_from_slice(&p.hu_1);
        out[96..120].copy_from_slice(&p.hu_2);
        out[120..144].copy_from_slice(&p.p_pair_1);
        out[144..168].copy_from_slice(&p.p_pair_2);
        out[168..192].copy_from_slice(&p.p_hold_any);
        out[192] = p.p_tenpai[0];
        out[193] = p.p_tenpai[1];
        out[194] = p.pred_cost[0];
        out[195] = p.pred_cost[1];
    }
}

/// Akochan-style action evaluator combining V4 DP attack value with DangerNet risk penalties.
#[allow(clippy::too_many_arguments)]
pub fn decide_with_danger(
    rules: &Rules,
    jing_tile: Option<usize>,
    wall_len: usize,
    v: &View,
    public_melds: [&[Meld]; 3],
    tr: &Tracker,
    ai: &mut Strategy,
    v4_w: &RankWeights,
    danger_net: &DangerNet,
    theta: &DangerWeights,
) -> usize {
    if v.actions.len() == 1 || matches!(v.actions[0].kind, Kind::Hu | Kind::SelfDraw) {
        return 0;
    }

    let seat = v.actions[0].seat;
    let mut obs = [0.0f32; OBS_DIM];
    extract_obs(rules, jing_tile, wall_len, seat, v, public_melds, tr, &mut obs);
    let pred = danger_net.predict(&obs);

    let is_discard_turn = v.actions.iter().any(|a| a.kind == Kind::Discard);
    let late = 1.0 - v.unseen.iter().sum::<u8>() as f32 / 76.0;
    let threat = pred.p_tenpai[0] + pred.p_tenpai[1];
    let opp1_melds = public_melds[(seat + 1) % 3].len();
    let opp2_melds = public_melds[(seat + 2) % 3].len();

    let mut base_discards = [Score::default(); 24];
    let (base_score, _, _) = ai.search(
        v.hand,
        v,
        is_discard_turn,
        true,
        Some(v4_w),
        is_discard_turn.then_some(&mut base_discards),
    );

    // Pre-compute raw V4 score, post-action cost, and immediate penalty for every legal action,
    // recording the maximum raw V4 score within each cost tier `c` (`tier_max[c]`).
    // Subtracting `tier_max[c]` removes combinatorial union-mask inflation at larger `cost`
    // while keeping 100% exact V4 margins within every cost tier (including gap == 0).
    struct CandEval {
        cost: u8,
        quality: u8,
        v4_raw: f32,
        pen: f32,
        is_pass: bool,
    }
    let pass_cost = 255 - base_score.quality;
    let mut evals = Vec::with_capacity(v.actions.len());
    let mut min_cost = 255u8;

    // First pass: find min_cost so gap_cost and w_hu know `min_cost` and `far`.
    let mut gang_scores = [Score::default(); 20];
    let mut peng_discards = [[Score::default(); 24]; 20];
    let mut peng_hands: Vec<Option<Hand>> = vec![None; v.actions.len()];

    for (idx, &a) in v.actions.iter().enumerate() {
        match a.kind {
            Kind::Discard => {
                min_cost = min_cost.min(255 - base_discards[a.tile].quality);
            }
            Kind::Pass => {
                min_cost = min_cost.min(pass_cost);
            }
            Kind::Concealed | Kind::Added | Kind::Open => {
                let mut h = v.hand.clone();
                meld_hand(&mut h, a);
                let (s, _, _) = ai.search(&h, v, false, true, Some(v4_w), None);
                gang_scores[idx] = s;
                min_cost = min_cost.min(255 - s.quality);
            }
            Kind::Peng | Kind::Chi => {
                let mut h = v.hand.clone();
                meld_hand(&mut h, a);
                let v_post = View {
                    jing_tile: v.jing_tile,
                    hand: &h,
                    unseen: v.unseen,
                    min: v.min,
                    actions: Vec::new(),
                };
                let (s, _, _) = ai.search(
                    &h,
                    &v_post,
                    true,
                    true,
                    Some(v4_w),
                    Some(&mut peng_discards[idx]),
                );
                min_cost = min_cost.min(255 - s.quality);
                peng_hands[idx] = Some(h);
            }
            Kind::Hu | Kind::SelfDraw => unreachable!(),
        }
    }

    let far = min_cost.saturating_sub(2).min(3) as f32;
    let gap_cost = (theta[0]
        + theta[1] * f32::from(min_cost <= 1)
        + theta[2] * f32::from(min_cost == 2)
        + theta[3] * late * (1.0 + 0.5 * far))
        .max(0.5);

    let tile_penalty = |t: usize| -> f32 {
        let p1 = pred.p_deal_1[t];
        let p2 = pred.p_deal_2[t];
        let p_any = pred.p_deal_any[t];
        let cond_hu = (p1 * pred.hu_1[t] + p2 * pred.hu_2[t] + 1e-6 * 14.0) / (p1 + p2 + 1e-6);
        let exp_loss_norm = p_any * (cond_hu / 16.0);

        let w_hu = (theta[4]
            + theta[5] * far
            + theta[6] * f32::from(min_cost == 2)
            + theta[7] * late)
            .max(0.0);
        let w_prob = (theta[8] * f32::from(min_cost <= 1) + theta[9]).max(0.0);
        let deal_pen = w_hu * exp_loss_norm + w_prob * p_any;

        let special_bonus = if t == 0 || jing_tile == Some(t) {
            1.0
        } else if t == 1 || t == 2 {
            0.4
        } else {
            0.0
        };
        let pair_threat_1 = pred.p_pair_1[t] * (f32::from(opp1_melds >= 3) + pred.p_tenpai[0]);
        let pair_threat_2 = pred.p_pair_2[t] * (f32::from(opp2_melds >= 3) + pred.p_tenpai[1]);
        let feed_pen = theta[10].max(0.0) * (pred.p_pair_1[t] + pred.p_pair_2[t])
            + theta[11].max(0.0) * special_bonus * (pred.p_pair_1[t] + pred.p_pair_2[t])
            + theta[12].max(0.0) * (pair_threat_1 + pair_threat_2);

        deal_pen + feed_pen
    };

    // Track best offensive V4 score per cost tier (0..=255).
    let mut tier_max = [f32::NEG_INFINITY; 256];
    let record_tier = |tier_max: &mut [f32; 256], c: u8, v4_raw: f32| {
        let slot = &mut tier_max[c as usize];
        if v4_raw > *slot {
            *slot = v4_raw;
        }
    };

    // Populate tier_max across all reachable options (including follow-up discards after Peng).
    for (idx, &a) in v.actions.iter().enumerate() {
        match a.kind {
            Kind::Discard => {
                let s = base_discards[a.tile];
                record_tier(&mut tier_max, 255 - s.quality, rank(s, v, Some(a.tile), v4_w));
            }
            Kind::Pass => {
                record_tier(&mut tier_max, pass_cost, rank(base_score, v, None, v4_w));
            }
            Kind::Concealed | Kind::Added | Kind::Open => {
                let s = gang_scores[idx];
                record_tier(&mut tier_max, 255 - s.quality, rank(s, v, None, v4_w) + v4_w[9]);
            }
            Kind::Peng | Kind::Chi => {
                let h = peng_hands[idx].as_ref().unwrap();
                for t_out in 0..24 {
                    if h.counts[t_out] > 0 {
                        let s = peng_discards[idx][t_out];
                        record_tier(
                            &mut tier_max,
                            255 - s.quality,
                            rank(s, v, Some(t_out), v4_w) + v4_w[8],
                        );
                    }
                }
            }
            Kind::Hu | Kind::SelfDraw => unreachable!(),
        }
    }

    let d0 = min_cost.max(1) as f32;
    let score_option = |cost: u8, quality: u8, v4_raw: f32, extra_pen: f32| -> f32 {
        let within = (v4_raw - tier_max[cost as usize]) * (d0 / (cost.max(1) as f32));
        let gap = (cost - min_cost).min(8) as f32;
        let dead_pen = if quality == 0 && min_cost < 255 { 25.0 } else { 0.0 };
        within - gap_cost * gap - dead_pen - extra_pen
    };

    for (idx, &a) in v.actions.iter().enumerate() {
        match a.kind {
            Kind::Discard => {
                let s = base_discards[a.tile];
                let c = 255 - s.quality;
                let raw = rank(s, v, Some(a.tile), v4_w);
                let pen = tile_penalty(a.tile);
                evals.push(CandEval {
                    cost: c,
                    quality: s.quality,
                    v4_raw: raw,
                    pen,
                    is_pass: false,
                });
            }
            Kind::Pass => {
                let raw = rank(base_score, v, None, v4_w);
                evals.push(CandEval {
                    cost: pass_cost,
                    quality: base_score.quality,
                    v4_raw: raw,
                    pen: 0.0,
                    is_pass: true,
                });
            }
            Kind::Concealed | Kind::Added | Kind::Open => {
                let s = gang_scores[idx];
                let raw = rank(s, v, None, v4_w) + v4_w[9];
                evals.push(CandEval {
                    cost: 255 - s.quality,
                    quality: s.quality,
                    v4_raw: raw,
                    pen: 0.0,
                    is_pass: false,
                });
            }
            Kind::Peng | Kind::Chi => {
                let h = peng_hands[idx].as_ref().unwrap();
                let mut best_sc = f32::NEG_INFINITY;
                let mut best_c = 255u8;
                let mut best_q = 0u8;
                let mut best_raw = f32::NEG_INFINITY;
                let mut best_pen = 0.0f32;
                for t_out in 0..24 {
                    if h.counts[t_out] == 0 {
                        continue;
                    }
                    let s = peng_discards[idx][t_out];
                    let c = 255 - s.quality;
                    let raw = rank(s, v, Some(t_out), v4_w) + v4_w[8];
                    let step_pen = if c < pass_cost { -theta[13] } else { 0.0 };
                    let pen = tile_penalty(t_out) + step_pen + theta[14] * threat + theta[15] * late;
                    let sc = score_option(c, s.quality, raw, pen);
                    if (sc, s.quality) > (best_sc, best_q) {
                        best_sc = sc;
                        best_c = c;
                        best_q = s.quality;
                        best_raw = raw;
                        best_pen = pen;
                    }
                }
                evals.push(CandEval {
                    cost: best_c,
                    quality: best_q,
                    v4_raw: best_raw,
                    pen: best_pen,
                    is_pass: false,
                });
            }
            Kind::Hu | Kind::SelfDraw => unreachable!(),
        }
    }

    let mut best_idx = 0usize;
    let mut best_key = (f32::NEG_INFINITY, 0u8, false);
    for (idx, e) in evals.iter().enumerate() {
        let total = score_option(e.cost, e.quality, e.v4_raw, e.pen);
        let key = (total, e.quality, e.is_pass);
        if idx == 0 || key > best_key {
            best_key = key;
            best_idx = idx;
        }
    }
    best_idx
}

fn meld_hand(h: &mut Hand, a: Action) {
    let t = a.tile;
    let m = Meld {
        kind: a.kind,
        tile: t,
    };
    match a.kind {
        Kind::Chi => {
            for i in t / 3 * 3..t / 3 * 3 + 3 {
                if i != t {
                    h.counts[i] -= 1;
                }
            }
        }
        Kind::Added => {
            h.counts[t] -= 1;
            *h.melds
                .iter_mut()
                .find(|m| m.kind == Kind::Peng && m.tile == t)
                .unwrap() = m;
            return;
        }
        Kind::Peng => h.counts[t] -= 2,
        Kind::Open => h.counts[t] -= 3,
        Kind::Concealed => h.counts[t] -= 4,
        _ => unreachable!(),
    }
    h.melds.push(m);
}

#[derive(Default, Clone, Copy, Debug)]
pub struct DealMetrics {
    pub wins: u8,
    pub draws: u8,
    pub deal_ins: u8,
    pub self_draws_won: u8,
    pub claim_wins: u8,
    pub win_hu: f32,
    pub deal_in_hu: f32,
    pub signed_hu: f32,
    pub zero_sum_2x: f32,
    pub zero_sum_1x: f32,
}

impl DealMetrics {
    pub fn record(&mut self, g: &Game, seat: usize) {
        let r = g.result().unwrap();
        let hu = r.hu as f32 / 2.0; // convert half-hu to full hu
        let Some(w) = r.winner else {
            self.draws += 1;
            return;
        };
        let discarder = (!r.self_draw).then(|| g.seat());
        if w == seat {
            self.wins += 1;
            if r.self_draw {
                self.self_draws_won += 1;
                self.zero_sum_2x += 2.0 * hu;
                self.zero_sum_1x += 2.0 * hu;
            } else {
                self.claim_wins += 1;
                self.zero_sum_2x += 2.0 * hu;
                self.zero_sum_1x += hu;
            }
            self.win_hu += hu;
            self.signed_hu += hu;
        } else {
            self.signed_hu -= hu;
            if r.self_draw {
                self.zero_sum_2x -= hu;
                self.zero_sum_1x -= hu;
            } else if discarder == Some(seat) {
                self.deal_ins += 1;
                self.deal_in_hu += hu;
                self.zero_sum_2x -= 2.0 * hu;
                self.zero_sum_1x -= hu;
            }
        }
    }
}
