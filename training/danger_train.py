"""Train DangerNet via streaming multi-threaded self-play states and evaluate calibration."""

import argparse
import json
import time
from pathlib import Path

import numpy as np
import sdr_env
import torch

from collect import HERE, profiles
from danger_model import LABEL_DIM, OBS_DIM, DangerNet, binary_auroc, danger_loss


def sample_tensors(scores, v4_w, seed, games, workers):
    obs_b, lbl_b = sdr_env.sample_danger(scores, v4_w, seed, games, workers)
    obs = torch.from_numpy(
        np.frombuffer(obs_b, dtype="<f4").reshape(-1, OBS_DIM).copy()
    )
    lbl = torch.from_numpy(
        np.frombuffer(lbl_b, dtype="<f4").reshape(-1, LABEL_DIM).copy()
    )
    return obs, lbl


@torch.no_grad()
def evaluate_danger(model: DangerNet, val_obs: torch.Tensor, val_lbl: torch.Tensor, device: str):
    model.eval()
    preds = []
    for chunk in val_obs.split(8192):
        preds.append(model.predict_flat(chunk.to(device)).cpu())
    pred = torch.cat(preds, dim=0).numpy()
    obs_np = val_obs.numpy()
    lbl_np = val_lbl.numpy()

    tiles = obs_np[:, : 24 * 28].reshape(-1, 24, 28)
    in_hand = tiles[:, :, 0] > 0.0  # focus evaluation on discardable tiles in player's hand!

    y_deal_any = lbl_np[:, 48:72][in_hand]
    p_deal_any = pred[:, 48:72][in_hand]

    y_pair = np.concatenate([lbl_np[:, 120:144][in_hand], lbl_np[:, 144:168][in_hand]])
    p_pair = np.concatenate([pred[:, 120:144][in_hand], pred[:, 144:168][in_hand]])

    y_tenpai = lbl_np[:, 192:194].ravel()
    p_tenpai = pred[:, 192:194].ravel()

    y_cost = lbl_np[:, 194:196].ravel() * 8.0
    p_cost = pred[:, 194:196].ravel()

    # Hu MAE on positive deal-in instances
    pos1 = lbl_np[:, 0:24] > 0.5
    pos2 = lbl_np[:, 24:48] > 0.5
    hu_err = np.concatenate(
        [
            np.abs(pred[:, 72:96][pos1] - lbl_np[:, 72:96][pos1]),
            np.abs(pred[:, 96:120][pos2] - lbl_np[:, 96:120][pos2]),
        ]
    )

    # Calibration bins for p_deal_any on held tiles
    bins = [0.0, 0.01, 0.03, 0.06, 0.12, 0.25, 1.01]
    calib = []
    for lo, hi in zip(bins[:-1], bins[1:]):
        m = (p_deal_any >= lo) & (p_deal_any < hi)
        if m.sum() > 0:
            calib.append(
                {
                    "range": f"[{lo:.2f}, {hi:.2f})",
                    "count": int(m.sum()),
                    "pred_mean": round(float(p_deal_any[m].mean()), 5),
                    "true_rate": round(float(y_deal_any[m].mean()), 5),
                }
            )

    return {
        "val_states": int(len(val_obs)),
        "held_tile_base_deal_rate": round(float(y_deal_any.mean()), 5),
        "deal_in_auroc": round(binary_auroc(y_deal_any, p_deal_any), 5),
        "deal_in_brier": round(float(np.mean((p_deal_any - y_deal_any) ** 2)), 6),
        "tenpai_base_rate": round(float(y_tenpai.mean()), 5),
        "tenpai_auroc": round(binary_auroc(y_tenpai, p_tenpai), 5),
        "pair_hold_auroc": round(binary_auroc(y_pair, p_pair), 5),
        "cost_mae": round(float(np.mean(np.abs(p_cost - y_cost))), 4),
        "deal_hu_mae": round(float(hu_err.mean()) if len(hu_err) else 0.0, 4),
        "calibration": calib,
    }


def main():
    p = argparse.ArgumentParser()
    p.add_argument("out", type=Path)
    p.add_argument("--chunks", type=int, default=140, help="streaming game chunks")
    p.add_argument("--games-per-chunk", type=int, default=2048)
    p.add_argument("--val-games", type=int, default=6000)
    p.add_argument("--batch", type=int, default=4096)
    p.add_argument("--epochs-per-chunk", type=int, default=2)
    p.add_argument("--workers", type=int, default=12)
    p.add_argument("--seed", type=int, default=500000000)
    p.add_argument("--val-seed", type=int, default=510000000)
    p.add_argument("--lr", type=float, default=2.5e-3)
    p.add_argument("--device", default="cuda")
    args = p.parse_args()

    args.out.mkdir(parents=True, exist_ok=True)
    torch.manual_seed(args.seed)
    rule = profiles(HERE / "profiles.json")["current"]
    v4 = json.loads((HERE / "models/v4/report.json").read_text())
    scores = rule["scores"]
    v4_w = v4["weights"]

    print(f"Generating validation set ({args.val_games} games)...", flush=True)
    t0 = time.monotonic()
    val_obs, val_lbl = sample_tensors(
        scores, v4_w, args.val_seed, args.val_games, args.workers
    )
    print(
        f"Validation states: {len(val_obs)} in {time.monotonic() - t0:.2f}s",
        flush=True,
    )

    model = DangerNet().to(args.device)
    print("DangerNet parameters:", sum(p.numel() for p in model.parameters()), flush=True)
    opt = torch.optim.AdamW(model.parameters(), lr=args.lr, weight_decay=1e-4)
    total_steps = args.chunks * args.epochs_per_chunk * 22
    sched = torch.optim.lr_scheduler.CosineAnnealingLR(
        opt, T_max=max(1, total_steps), eta_min=args.lr * 0.05
    )

    best_brier = 1e9
    total_states = 0
    start = time.monotonic()

    for c in range(args.chunks):
        c_seed = args.seed + c * args.games_per_chunk
        obs, lbl = sample_tensors(
            scores, v4_w, c_seed, args.games_per_chunk, args.workers
        )
        total_states += len(obs)
        obs_gpu = obs.to(args.device, non_blocking=True)
        lbl_gpu = lbl.to(args.device, non_blocking=True)

        model.train()
        last_stats = None
        for _ in range(args.epochs_per_chunk):
            perm = torch.randperm(len(obs_gpu), device=args.device)
            for idx in perm.split(args.batch):
                opt.zero_grad(set_to_none=True)
                loss, last_stats = danger_loss(model, obs_gpu[idx], lbl_gpu[idx])
                loss.backward()
                torch.nn.utils.clip_grad_norm_(model.parameters(), 1.0)
                opt.step()
                sched.step()

        if (c + 1) % 20 == 0 or c + 1 == args.chunks:
            metrics = evaluate_danger(model, val_obs, val_lbl, args.device)
            elapsed = round(time.monotonic() - start, 1)
            print(
                json.dumps(
                    {
                        "chunk": c + 1,
                        "games": (c + 1) * args.games_per_chunk,
                        "states": total_states,
                        "sec": elapsed,
                        "train_loss": round(last_stats["total"], 5),
                        "deal_auroc": metrics["deal_in_auroc"],
                        "deal_brier": metrics["deal_in_brier"],
                        "tenpai_auroc": metrics["tenpai_auroc"],
                        "pair_auroc": metrics["pair_hold_auroc"],
                        "hu_mae": metrics["deal_hu_mae"],
                    }
                ),
                flush=True,
            )
            if metrics["deal_in_brier"] <= best_brier:
                best_brier = metrics["deal_in_brier"]
                (args.out / "danger_net.bin").write_bytes(model.export_bytes())
                torch.save(
                    {
                        "model": model.state_dict(),
                        "metrics": metrics,
                        "games": (c + 1) * args.games_per_chunk,
                        "states": total_states,
                    },
                    args.out / "danger_net.pt",
                )
                (args.out / "danger_metrics.json").write_text(
                    json.dumps(metrics, indent=2) + "\n"
                )

    print("Saved best DangerNet with Brier:", best_brier, flush=True)


if __name__ == "__main__":
    main()
