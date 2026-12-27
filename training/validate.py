"""Independent same-deal V2 baseline and offline policy/value checks."""

import argparse
import json
import subprocess
import tempfile
from pathlib import Path

import numpy as np
import torch

from collect import BIN
from net import SDRNet, mask, targets


def expert(rule, seed, games):
    with tempfile.TemporaryDirectory() as tmp:
        sig = rule["signature"]
        base = json.loads(subprocess.check_output([BIN, "signature"]))
        if base[:3] + base[5:11] != sig[:3] + sig[5:11]:
            raise ValueError("rebuild the matching environment")
        subprocess.run(
            [
                BIN,
                tmp,
                str(seed),
                str(games),
                str(min(4, games)),
                "1:" + ",".join(map(str, rule["scores"])),
            ],
            check=True,
        )
        rows = np.concatenate(
            [np.fromfile(f, np.uint8).reshape(-1, 128) for f in Path(tmp).glob("*.bin")]
        )
        if not (rows[:, 96:114] == sig).all():
            raise ValueError("profile mismatch")
        ids = rows[:, 124:].copy().view("<u4").ravel()
        unique, first = np.unique(ids, return_index=True)
        if not np.array_equal(unique, np.arange(seed, seed + games)):
            raise ValueError("missing games")
        wins = int((rows[first, 121] != 3).sum())
        hu = rows[first, 122].astype(float) + 256 * rows[first, 123].astype(float)
        print(
            json.dumps(
                {
                    "stage": "V2",
                    "signature": sig,
                    "games": games * 3,
                    "wins": wins,
                    "win_rate": wins / (games * 3),
                    "mean_signed_hu": -hu.mean() / 6,
                }
            ),
            flush=True,
        )
        return torch.from_numpy(rows)


@torch.no_grad()
def main():
    p = argparse.ArgumentParser()
    p.add_argument("checkpoints", type=Path, nargs="+")
    p.add_argument("--device", default="cuda")
    p.add_argument("--seed", type=int, default=50000000)
    p.add_argument("--deals", type=int, default=1500)
    a = p.parse_args()
    states = [
        torch.load(path, weights_only=True, map_location=a.device)
        for path in a.checkpoints
    ]
    meta = states[0]["dataset"]
    for state in states:
        if state["dataset"] != meta:
            raise ValueError("compare models from one dataset")
    if max(meta["seed"], a.seed) < min(meta["seed"] + meta["games"], a.seed + a.deals):
        raise ValueError("evaluation overlaps training seeds")
    for key in ("current", "holdout"):
        data = expert(meta["profiles"][key], a.seed, a.deals).to(a.device)
        legal = mask(data)
        if not legal.gather(1, data[:, 120:121].long()).all():
            raise ValueError("bad label")
        reward = targets(data)
        for state in states:
            model = SDRNet().to(a.device)
            model.load_state_dict(state["model"])
            model.eval()
            outs = [model(x[:, :120]) for x in data.split(4096)]
            pi, v, q = (torch.cat(ts) for ts in zip(*outs))
            q = q.gather(1, data[:, 120:121].long()).flatten()
            acc = (pi.argmax(1) == data[:, 120]).float().mean().item()
            print(
                json.dumps(
                    {
                        "stage": state["stage"],
                        "profile": key,
                        "rows": len(data),
                        "policy_accuracy": acc,
                        "value_mse": (v - reward).square().mean().item(),
                        "q_taken_mse": (q - reward).square().mean().item(),
                        "constant_mse": reward.var().item(),
                    }
                ),
                flush=True,
            )


if __name__ == "__main__":
    main()
