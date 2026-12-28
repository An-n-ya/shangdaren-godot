"""Paired by initial deck. Keep all three candidate seats in one cluster."""

import argparse
import json
import subprocess
from pathlib import Path

import numpy as np
import sdr_env
import torch

from collect import HERE
from residual import ActorCritic, rollout


def paired(rate, baseline):
    diff = (rate - baseline) / 3.0
    mean = float(diff.mean())
    err = 1.96 * float(diff.std(ddof=1)) / len(diff) ** 0.5
    return {"delta": mean, "ci95": [mean - err, mean + err]}


def main():
    p = argparse.ArgumentParser()
    p.add_argument("paths", nargs="+", type=Path)
    p.add_argument("--deals", type=int, default=1500)
    p.add_argument("--seed", type=int, default=350000000)
    p.add_argument("--workers", type=int, default=8)
    p.add_argument("--device", default="cuda")
    p.add_argument(
        "--raw", type=Path, help="save per-deal win counts for one checkpoint"
    )
    args = p.parse_args()
    if args.raw and len(args.paths) != 1:
        p.error("--raw requires one checkpoint")
    model = ActorCritic().to(args.device).eval()
    if args.deals < 2 or not 1 <= args.workers <= 16:
        p.error("invalid deals or workers")
    for i, path in enumerate(args.paths):
        state = torch.load(path, weights_only=True, map_location=args.device)
        if state["schema"] != "SDR5":
            raise ValueError("model mismatch")
        if max(state["seed"], args.seed) < min(
            state["seed"] + state["steps"] * state["deals"], args.seed + args.deals
        ):
            raise ValueError("evaluation seed overlap")
        rule = state["rules"]["current"]
        w = state["weights"]
        if rule["signature"] != sdr_env.signature(rule["scores"]):
            raise ValueError("signature mismatch")
        if i == 0:
            current = json.loads(
                subprocess.check_output(
                    [HERE.parent / "engine/target/release/collect", "signature"]
                )
            )
            if rule["signature"] != current:
                raise ValueError(
                    "arena binary does not match the deployed scoring profile"
                )
            reference = (w, rule)
            arena = HERE.parent / "engine/target/release/arena"
            raw = subprocess.check_output(
                [
                    arena,
                    str(args.seed),
                    str(args.deals),
                    str(args.workers),
                    ",".join(map(str, w)),
                ]
            )
            base, v4 = (
                np.fromstring(raw.decode(), dtype=int, sep=" ").reshape(args.deals, 2).T
            )
            print(
                json.dumps(
                    {
                        "seed": args.seed,
                        "deals": args.deals,
                        "v2": base.mean() / 3,
                        "v4": v4.mean() / 3,
                    }
                ),
                flush=True,
            )
        if (w, rule) != reference:
            raise ValueError("baseline mismatch")
        model.variant = state.get("variant", "pilot")
        model.load_state_dict(state["model"])
        wins = []
        draws = 0
        for j in range(0, args.deals, 512):
            result, d = rollout(
                model,
                rule,
                w,
                args.seed + j,
                min(512, args.deals - j),
                args.workers,
                False,
            )
            wins.append(result)
            draws += d
        wins = np.concatenate(wins)
        if args.raw:
            np.savez_compressed(args.raw, seed=args.seed, base=base, v4=v4, ppo=wins)
        ci = paired(wins, np.zeros_like(wins))["ci95"]
        print(
            json.dumps(
                {
                    "path": str(path),
                    "wins": int(wins.sum()),
                    "draws": draws,
                    "rate": wins.mean() / 3,
                    "rate_ci95": ci,
                    "improved_vs_v4": int((wins > v4).sum()),
                    "worse_vs_v4": int((wins < v4).sum()),
                    "vs_v2": paired(wins, base),
                    "vs_v4": paired(wins, v4),
                }
            ),
            flush=True,
        )


if __name__ == "__main__":
    main()
