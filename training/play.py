"""Seat-balanced evaluation and on-policy self-play with terminal returns."""

import argparse
import json
import random
from pathlib import Path

import sdr_env
import torch
import torch.nn.functional as F

from collect import profiles as read_profiles
from net import SDRNet


def rollout(model, scores, seed, n, versus):
    device = next(model.parameters()).device
    history = []

    @torch.no_grad()
    def choose(data, ids):
        x = (
            torch.frombuffer(bytearray(data), dtype=torch.uint8)
            .view(-1, 128)
            .to(device)
        )
        logits, _, _ = model(x[:, :120])
        if versus:
            action = logits.argmax(1)
        else:
            logp = logits.log_softmax(1)
            action = torch.multinomial(logp.exp(), 1).flatten()
            history.append((x, ids, action, logp.gather(1, action[:, None]).flatten()))
        return action.tolist()

    result = sdr_env.simulate(scores, seed, n, versus, choose)
    if versus:
        wins = sum(i % 3 == w for i, (w, h) in enumerate(result))
        draws = sum(w < 0 for w, h in result)
        score = sum(h if i % 3 == w else -h for i, (w, h) in enumerate(result)) / (
            2 * n
        )
        return {
            "games": n,
            "wins": wins,
            "draws": draws,
            "win_rate": wins / n,
            "mean_signed_hu": score,
        }
    x = torch.cat([z[0] for z in history])
    ids = torch.tensor([i for z in history for i in z[1]], device=device)
    w, h = torch.tensor(result, device=device)[ids].unbind(1)
    reward = torch.where(w == x[:, 114].long(), h, -h).float() / 32
    return (
        x,
        torch.cat([z[2] for z in history]),
        torch.cat([z[3] for z in history]),
        reward,
    )


def ppo(model, opt, roll):
    x, action, old, ret = roll
    # Complete episodes, gamma=1. Compute advantages once before updating the policy.
    with torch.no_grad():
        values = torch.cat([model(b[:, :120])[1] for b in x.split(4096)])
        adv = ret - values
        adv = (adv - adv.mean()) / (adv.std() + 1e-6)
    for _ in range(2):
        for ix in torch.randperm(len(x), device=x.device).split(2048):
            logits, v, q = model(x[ix, :120])
            logp = logits.log_softmax(1)
            ratio = (logp.gather(1, action[ix, None]).flatten() - old[ix]).exp()
            pg = torch.minimum(ratio * adv[ix], ratio.clamp(0.8, 1.2) * adv[ix])
            q_taken = q.gather(1, action[ix, None]).flatten()
            entropy = -(logp.exp() * logp).sum(1)
            loss = (
                -pg.mean()
                + 0.25 * (F.mse_loss(v, ret[ix]) + F.mse_loss(q_taken, ret[ix]))
                - 0.002 * entropy.mean()
            )
            opt.zero_grad(set_to_none=True)
            loss.backward()
            torch.nn.utils.clip_grad_norm_(
                model.parameters(), 0.5, error_if_nonfinite=True
            )
            opt.step()


def main():
    p = argparse.ArgumentParser()
    p.add_argument("checkpoint", type=Path)
    p.add_argument("--device", default="cuda")
    p.add_argument("--deals", type=int, default=300)
    p.add_argument("--seed", type=int, default=30000000)
    p.add_argument("--updates", type=int, default=0)
    p.add_argument("--batch", type=int, default=512)
    p.add_argument("--output", type=Path)
    p.add_argument(
        "--profiles", type=Path, help="evaluate alternate scores without retraining"
    )
    a = p.parse_args()
    if a.updates < 0 or not 0 < a.deals <= 21845 or not 0 < a.batch <= 65536:
        p.error("invalid batch, deals or updates")
    if a.profiles and a.updates:
        p.error("use a new dataset with --init before PPO on changed rules")
    torch.manual_seed(a.seed)
    state = torch.load(a.checkpoint, weights_only=True, map_location=a.device)
    if state["schema"] != "SDR1":
        raise ValueError("schema mismatch")
    meta = state["dataset"]
    if max(meta["seed"], a.seed) < min(meta["seed"] + meta["games"], a.seed + a.deals):
        p.error("evaluation overlaps training seeds")
    profiles = read_profiles(a.profiles) if a.profiles else meta["profiles"]
    for rule in profiles.values():
        if sdr_env.signature(rule["scores"]) != rule["signature"]:
            raise ValueError(
                "environment signature mismatch, rebuild or use matching rules"
            )
    model = SDRNet().to(a.device)
    model.load_state_dict(state["model"])
    model.eval()
    if a.updates:
        if not a.output or a.output.exists():
            raise ValueError("use a new --output file")
        opt = torch.optim.AdamW(model.parameters(), lr=3e-5)
        rng = random.Random(a.seed)
        names = list(profiles)
        for i in range(a.updates):
            key = rng.choices(names, weights=[profiles[k]["weight"] for k in names])[0]
            seed = a.seed + 10000000 + i * a.batch
            roll = rollout(model, profiles[key]["scores"], seed, a.batch, False)
            ppo(model, opt, roll)
            print("PPO", i + 1, key, len(roll[0]), flush=True)
        state.update(
            stage="ppo",
            model=model.state_dict(),
            parent=str(a.checkpoint),
            games=a.batch * a.updates,
            updates=a.updates,
            seed=a.seed + 10000000,
        )
        torch.save(state, a.output)
    for name in ("current", "holdout"):
        report = rollout(model, profiles[name]["scores"], a.seed, a.deals * 3, True)
        print(
            json.dumps(dict(profile=name, seed=a.seed, stage=state["stage"], **report)),
            flush=True,
        )


if __name__ == "__main__":
    main()
