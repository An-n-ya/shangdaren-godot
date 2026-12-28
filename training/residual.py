"""SDR5: win-rate PPO on top of family V4, with a shared action scorer."""

import argparse
import json
import random
import time
from pathlib import Path

import numpy as np
import sdr_env
import torch
from torch import nn
from torch.nn import functional as F

from collect import HERE, profiles


class Block(nn.Module):
    def __init__(self, n):
        super().__init__()
        self.net = nn.Sequential(
            nn.LayerNorm(n), nn.Linear(n, n * 2), nn.SiLU(), nn.Linear(n * 2, n)
        )

    def forward(self, x):
        return x + self.net(x)


class ActorCritic(nn.Module):
    def __init__(self, variant="context"):
        super().__init__()
        self.variant = variant
        self.row = nn.Sequential(nn.Linear(36, 128), nn.SiLU(), Block(128))
        self.state = nn.Sequential(
            nn.Linear(288, 320), nn.SiLU(), Block(320), Block(320), nn.LayerNorm(320)
        )
        self.context = nn.Linear(320, 128)
        self.action = nn.Linear(32, 128)
        self.actor = nn.Sequential(
            nn.SiLU(), nn.Linear(128, 128), nn.SiLU(), nn.Linear(128, 1)
        )
        self.critic = nn.Sequential(nn.Linear(320, 128), nn.SiLU(), nn.Linear(128, 1))
        nn.init.zeros_(self.actor[-1].weight)
        nn.init.zeros_(self.actor[-1].bias)

    def forward(self, x):
        rows = self.row(x[:, :288].reshape(-1, 8, 36))
        z = self.state(torch.cat([rows.mean(1), rows.amax(1), x[:, 288:320]], 1))
        a = x[:, 320:].reshape(-1, 20, 32)
        if self.variant != "pilot":
            # Hide the winner flag to prevent simply amplifying the expert argmax.
            # Encourage exploration among close candidates without frequently losing a turn.
            features = torch.cat(
                [
                    a[:, :, 3:],
                    a[:, :, 4:6] - x[:, None, 315:317],
                    a[:, :, 18:19] * x[:, None, 294:295],
                ],
                2,
            )
        else:
            features = a
        delta = self.actor(self.action(features) + self.context(z)[:, None, :]).squeeze(
            -1
        )
        # Start with V4 ordering. The small tie bonus preserves deterministic V4 tie breaks.
        prior = a[:, :, 1] + 0.05 * a[:, :, 2]
        if self.variant != "pilot":
            prior = prior * 1.65 - 4 * a[:, :, 3]
        if self.variant == "paired":
            prior = a[:, :, 1] * 0.85 - 6 * a[:, :, 3] + 0.01 * a[:, :, 2]
        logits = (prior + delta).masked_fill(a[:, :, 0] == 0, -1e9)
        return logits, self.critic(z).flatten()


@torch.no_grad()
def rollout(model, rule, w, seed, deals, workers, train):
    history = []
    device = next(model.parameters()).device

    def pick(buf, ids):
        x = (
            torch.frombuffer(bytearray(buf), dtype=torch.float32)
            .view(-1, 960)
            .to(device)
        )
        logits, val = model(x)
        if not train:
            return logits.argmax(1).tolist()
        logp = logits.log_softmax(1)
        a = torch.multinomial(logp.exp(), 1)
        history.append((x, ids, a, logp, val.sigmoid()))
        return a.flatten().tolist()

    result = np.array(sdr_env.arena(rule["scores"], w, seed, deals, workers, pick))
    won = result == np.arange(len(result)) % 3
    if not train:
        return won.reshape(-1, 3).sum(1), int((result < 0).sum())
    x, ids, a, logp, val = zip(*history)
    outcome = torch.tensor(won[np.concatenate(ids)], device=device, dtype=torch.float32)
    baseline = torch.cat(val)
    if model.variant == "paired":
        same = np.frombuffer(
            sdr_env.controls(rule["scores"], w, seed, deals, workers), dtype=np.uint8
        )
        control = torch.tensor(
            same[np.concatenate(ids)], device=device, dtype=torch.float32
        )
        baseline = 0.35 * baseline + 0.65 * control
    return (torch.cat(x), torch.cat(a), torch.cat(logp), baseline, outcome), won.mean()


def update(model, opt, batch):
    x, a, old_logp, v, y = batch
    adv = y - v
    adv = (adv - adv.mean()) / (adv.std() + 1e-6)
    old = old_logp.gather(1, a).flatten()
    for _ in range(3):
        for ix in torch.randperm(len(y), device=y.device).split(3072):
            logits, value = model(x[ix])
            lp = logits.log_softmax(1)
            ratio = (lp.gather(1, a[ix]).flatten() - old[ix]).exp()
            pg = torch.minimum(ratio * adv[ix], ratio.clamp(0.85, 1.15) * adv[ix])
            entropy = -(lp.exp() * lp).sum(1)
            loss = (
                -pg.mean()
                + 0.35 * F.binary_cross_entropy_with_logits(value, y[ix])
                - 0.001 * entropy.mean()
            )
            opt.zero_grad(set_to_none=True)
            loss.backward()
            nn.utils.clip_grad_norm_(model.parameters(), 0.5, error_if_nonfinite=True)
            opt.step()
        with torch.no_grad():
            new = torch.cat([model(b)[0] for b in x.split(4096)]).log_softmax(1)
            kl = (old_logp.exp() * (old_logp - new)).sum(1).mean().item()
            if kl > 0.015:
                break
    return kl


def main():
    p = argparse.ArgumentParser()
    p.add_argument("out", type=Path)
    p.add_argument(
        "--variant", choices=["pilot", "context", "paired"], default="context"
    )
    p.add_argument("--steps", type=int, default=120)
    p.add_argument("--deals", type=int, default=256)
    p.add_argument("--workers", type=int, default=10)
    p.add_argument("--seed", type=int, default=320000000)
    p.add_argument("--device", default="cuda")
    args = p.parse_args()
    if (
        args.steps < 1
        or not 2 <= args.deals <= 4096
        or not 1 <= args.workers <= 16
        or args.seed < 0
    ):
        p.error("invalid steps, deals, workers or seed")
    args.out.mkdir(parents=True, exist_ok=False)
    torch.manual_seed(args.seed)
    rng = random.Random(args.seed)
    rules = profiles(HERE / "profiles.json")
    v4 = json.loads((HERE / "models/v4/report.json").read_text())
    if rules["current"]["signature"] != v4["signature"]:
        raise ValueError("V4 profile mismatch")
    for rule in rules.values():
        if sdr_env.signature(rule["scores"]) != rule["signature"]:
            raise ValueError("native rules need rebuilding")
    model = ActorCritic(args.variant).to(args.device)
    if args.variant == "paired":
        opt = torch.optim.AdamW(
            [
                {
                    "params": m.parameters(),
                    "lr": 0.0012 if m in (model.action, model.actor) else 0.00022,
                }
                for m in model.children()
            ]
        )
    else:
        opt = torch.optim.AdamW(model.parameters(), lr=0.00022)
    print("parameters", sum(p.numel() for p in model.parameters()), flush=True)
    start = time.monotonic()
    for i in range(args.steps):
        # Focus on the deployed scoring profile, retain some score variation.
        key = (
            "current"
            if i % 5 != 4
            else rng.choice(
                [k for k, v in rules.items() if v["weight"] and k != "current"]
            )
        )
        batch, rate = rollout(
            model,
            rules[key],
            v4["weights"],
            args.seed + i * args.deals,
            args.deals,
            args.workers,
            True,
        )
        kl = update(model, opt, batch)
        print(
            i + 1,
            key,
            round(rate, 4),
            round(kl, 6),
            round(time.monotonic() - start, 2),
            flush=True,
        )
        if (i + 1) % 30 == 0 or i + 1 == args.steps:
            torch.save(
                {
                    "schema": "SDR5",
                    "variant": args.variant,
                    "weights": v4["weights"],
                    "rules": rules,
                    "model": model.state_dict(),
                    "seed": args.seed,
                    "steps": i + 1,
                    "deals": args.deals,
                },
                args.out / f"step{i + 1}.pt",
            )


if __name__ == "__main__":
    main()
