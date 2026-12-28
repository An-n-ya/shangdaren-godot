"""Wheel-aware opponent danger & belief predictor, matching engine/src/danger.rs."""

import numpy as np
import torch
from torch import nn
from torch.nn import functional as F

TILE_FEAT = 28
GLOBAL_FEAT = 32
OBS_DIM = 24 * TILE_FEAT + GLOBAL_FEAT  # 704
LABEL_DIM = 24 * 8 + 4  # 196
DANGER_WEIGHT_COUNT = 128684


class DangerNet(nn.Module):
    def __init__(self):
        super().__init__()
        self.tile_fc = nn.Linear(TILE_FEAT, 64)
        self.wheel_fc1 = nn.Linear(192, 128)
        self.wheel_fc2 = nn.Linear(128, 128)
        self.global_fc1 = nn.Linear(288, 128)
        self.global_fc2 = nn.Linear(128, 128)
        self.global_head = nn.Linear(128, 4)
        self.out_fc1 = nn.Linear(320, 96)
        self.out_fc2 = nn.Linear(96, 8)

    def forward_raw(self, obs: torch.Tensor):
        tiles = obs[:, : 24 * TILE_FEAT].view(-1, 24, TILE_FEAT)
        glob = obs[:, 24 * TILE_FEAT :]

        tile_h = F.relu(self.tile_fc(tiles))  # [B, 24, 64]
        wheels_in = tile_h.view(-1, 8, 192)
        w1 = F.relu(self.wheel_fc1(wheels_in))
        wheel_h = F.relu(w1 + self.wheel_fc2(w1))  # [B, 8, 128]

        g_in = torch.cat([wheel_h.mean(dim=1), wheel_h.amax(dim=1), glob], dim=1)
        g1 = F.relu(self.global_fc1(g_in))
        g_h = F.relu(g1 + self.global_fc2(g1))  # [B, 128]
        gh = self.global_head(g_h)  # [B, 4]

        wheel_exp = wheel_h[:, :, None, :].expand(-1, 8, 3, 128).reshape(-1, 24, 128)
        glob_exp = g_h[:, None, :].expand(-1, 24, 128)
        o_in = torch.cat([tile_h, wheel_exp, glob_exp], dim=2)  # [B, 24, 320]
        raw = self.out_fc2(F.relu(self.out_fc1(o_in)))  # [B, 24, 8]
        return raw, gh

    def predict_flat(self, obs: torch.Tensor) -> torch.Tensor:
        raw, gh = self.forward_raw(obs)
        tiles = obs[:, : 24 * TILE_FEAT].view(-1, 24, TILE_FEAT)
        u_zero = tiles[:, :, 2] > 0.5  # [B, 24]
        row_zero = (
            u_zero.view(-1, 8, 3).all(dim=2, keepdim=True).expand(-1, 8, 3).reshape(-1, 24)
        )
        u_cnt = (tiles[:, :, 1] * 4.0).round()

        p_deal_1 = torch.where(row_zero, 0.0, torch.sigmoid(raw[:, :, 0]))
        p_deal_2 = torch.where(row_zero, 0.0, torch.sigmoid(raw[:, :, 1]))
        p_deal_any = torch.where(row_zero, 0.0, torch.sigmoid(raw[:, :, 2]))
        hu_1 = 12.0 + F.softplus(raw[:, :, 3])
        hu_2 = 12.0 + F.softplus(raw[:, :, 4])
        p_pair_1 = torch.where(u_cnt < 2, 0.0, torch.sigmoid(raw[:, :, 5]))
        p_pair_2 = torch.where(u_cnt < 2, 0.0, torch.sigmoid(raw[:, :, 6]))
        p_hold_any = torch.where(u_cnt < 1, 0.0, torch.sigmoid(raw[:, :, 7]))

        p_tenpai = torch.sigmoid(gh[:, :2])
        pred_cost = (gh[:, 2:4] * 8.0).clamp(1.0, 8.0)

        return torch.cat(
            [
                p_deal_1,
                p_deal_2,
                p_deal_any,
                hu_1,
                hu_2,
                p_pair_1,
                p_pair_2,
                p_hold_any,
                p_tenpai,
                pred_cost,
            ],
            dim=1,
        )

    def export_bytes(self) -> bytes:
        layers = [
            self.tile_fc,
            self.wheel_fc1,
            self.wheel_fc2,
            self.global_fc1,
            self.global_fc2,
            self.global_head,
            self.out_fc1,
            self.out_fc2,
        ]
        parts = []
        for layer in layers:
            parts.append(layer.weight.detach().cpu().float().numpy().ravel())
            parts.append(layer.bias.detach().cpu().float().numpy().ravel())
        arr = np.concatenate(parts).astype("<f4")
        assert len(arr) == DANGER_WEIGHT_COUNT, (len(arr), DANGER_WEIGHT_COUNT)
        return arr.tobytes()


def danger_loss(model: DangerNet, obs: torch.Tensor, lbl: torch.Tensor):
    raw, gh = model.forward_raw(obs)
    tiles = obs[:, : 24 * TILE_FEAT].view(-1, 24, TILE_FEAT)
    in_hand = tiles[:, :, 0] > 0.0
    # Focus weight on tiles the acting player actually holds (candidate discards now or after peng),
    # while keeping auxiliary supervision across all 24 tiles.
    tile_w = torch.where(in_hand, 1.0, 0.35)

    u_zero = tiles[:, :, 2] > 0.5
    row_zero = (
        u_zero.view(-1, 8, 3).all(dim=2, keepdim=True).expand(-1, 8, 3).reshape(-1, 24)
    )
    u_cnt = (tiles[:, :, 1] * 4.0).round()

    y_deal_1 = lbl[:, 0:24]
    y_deal_2 = lbl[:, 24:48]
    y_deal_any = lbl[:, 48:72]
    y_hu_1 = lbl[:, 72:96]
    y_hu_2 = lbl[:, 96:120]
    y_pair_1 = lbl[:, 120:144]
    y_pair_2 = lbl[:, 144:168]
    y_hold_any = lbl[:, 168:192]
    y_tenpai = lbl[:, 192:194]
    y_cost = lbl[:, 194:196]

    valid_deal = (~row_zero).float() * tile_w
    denom_deal = valid_deal.sum().clamp_min(1.0)

    l_d1 = (
        F.binary_cross_entropy_with_logits(raw[:, :, 0], y_deal_1, reduction="none")
        * valid_deal
    ).sum() / denom_deal
    l_d2 = (
        F.binary_cross_entropy_with_logits(raw[:, :, 1], y_deal_2, reduction="none")
        * valid_deal
    ).sum() / denom_deal
    l_da = (
        F.binary_cross_entropy_with_logits(raw[:, :, 2], y_deal_any, reduction="none")
        * valid_deal
    ).sum() / denom_deal

    pred_hu_1 = 12.0 + F.softplus(raw[:, :, 3])
    pred_hu_2 = 12.0 + F.softplus(raw[:, :, 4])
    pos_1 = y_deal_1 > 0.5
    pos_2 = y_deal_2 > 0.5
    l_hu1 = (
        F.smooth_l1_loss(pred_hu_1[pos_1] / 8.0, y_hu_1[pos_1] / 8.0)
        if pos_1.any()
        else raw.new_tensor(0.0)
    )
    l_hu2 = (
        F.smooth_l1_loss(pred_hu_2[pos_2] / 8.0, y_hu_2[pos_2] / 8.0)
        if pos_2.any()
        else raw.new_tensor(0.0)
    )

    valid_pair = (u_cnt >= 2).float() * tile_w
    denom_pair = valid_pair.sum().clamp_min(1.0)
    l_p1 = (
        F.binary_cross_entropy_with_logits(raw[:, :, 5], y_pair_1, reduction="none")
        * valid_pair
    ).sum() / denom_pair
    l_p2 = (
        F.binary_cross_entropy_with_logits(raw[:, :, 6], y_pair_2, reduction="none")
        * valid_pair
    ).sum() / denom_pair

    valid_hold = (u_cnt >= 1).float() * tile_w
    denom_hold = valid_hold.sum().clamp_min(1.0)
    l_ha = (
        F.binary_cross_entropy_with_logits(raw[:, :, 7], y_hold_any, reduction="none")
        * valid_hold
    ).sum() / denom_hold

    l_tp = F.binary_cross_entropy_with_logits(gh[:, :2], y_tenpai)
    l_cost = F.smooth_l1_loss(gh[:, 2:4], y_cost)

    total = (
        1.5 * l_da
        + 1.0 * (l_d1 + l_d2)
        + 0.4 * (l_hu1 + l_hu2)
        + 0.35 * (l_p1 + l_p2)
        + 0.2 * l_ha
        + 0.4 * l_tp
        + 0.25 * l_cost
    )
    return total, {
        "total": float(total.detach()),
        "deal_any_bce": float(l_da.detach()),
        "tenpai_bce": float(l_tp.detach()),
        "pair_bce": float((0.5 * (l_p1 + l_p2)).detach()),
        "hu_loss": float((0.5 * (l_hu1 + l_hu2)).detach()),
    }


def binary_auroc(y_true: np.ndarray, y_prob: np.ndarray) -> float:
    y_true = y_true.astype(np.float64).ravel()
    y_prob = y_prob.astype(np.float64).ravel()
    n_pos = y_true.sum()
    n_neg = len(y_true) - n_pos
    if n_pos == 0 or n_neg == 0:
        return 0.5
    order = np.argsort(y_prob, kind="mergesort")
    ranks = np.empty_like(order, dtype=np.float64)
    ranks[order] = np.arange(1, len(y_prob) + 1, dtype=np.float64)
    auc = (ranks[y_true > 0.5].sum() - n_pos * (n_pos + 1) / 2.0) / (n_pos * n_neg)
    return float(auc)
