"""Cross-entropy method for a mobile action ranker. Run from any directory."""

import argparse
import hashlib
import json
import struct
import subprocess
import time
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[1]
BIN = ROOT / "engine/target/release"


def evaluate(seed, deals, workers, models):
    args = [",".join(map(str, w)) for w in models]
    start = time.monotonic()
    raw = subprocess.check_output(
        [BIN / "arena", str(seed), str(deals), str(workers), *args]
    )
    rows = np.fromstring(raw.decode(), sep=" ").reshape(deals, len(models) + 1)
    print(
        f"{deals * (1 + 3 * len(models))} games in {time.monotonic() - start:.2f}s",
        flush=True,
    )
    return rows


def export(signature, weights):
    body = struct.pack("<4sI18B10f", b"SDR4", 4, *signature, *weights)
    return body + hashlib.sha256(body).digest()


def main():
    p = argparse.ArgumentParser()
    p.add_argument("out", type=Path)
    p.add_argument("--seed", type=int, default=160000000)
    p.add_argument("--workers", type=int, default=6)
    p.add_argument("--rounds", type=int, default=8)
    p.add_argument("--population", type=int, default=16)
    p.add_argument("--deals", type=int, default=1000)
    p.add_argument("--validation", type=int, default=3000)
    p.add_argument("--test", type=int, default=20000)
    a = p.parse_args()
    if (
        min(a.workers, a.rounds, a.deals, a.validation, a.test - 1) < 1
        or a.population < 4
    ):
        p.error("positive counts, population >= 4, test >= 2 required")
    subprocess.run(
        [
            "cargo",
            "build",
            "--release",
            "--locked",
            "--manifest-path",
            ROOT / "engine/Cargo.toml",
            "--bin",
            "arena",
            "--bin",
            "collect",
        ],
        check=True,
    )
    signature = json.loads(subprocess.check_output([BIN / "collect", "signature"]))
    a.out.mkdir(parents=True, exist_ok=True)
    rng = np.random.default_rng(a.seed)
    seed = a.seed
    mean = np.array([1.0, 1.0, 0, 0, 0, -2, -3, -5, 3, 5])
    spread = np.array([1.0, 0.6, 1, 2, 2, 1.5, 3, 4, 4, 4])
    candidates = [mean]
    for i in range(a.rounds):
        models = rng.normal(mean, spread, (a.population, len(mean)))
        models[:, :2] = models[:, :2].clip(0, 10)
        models[0] = mean
        rows = evaluate(seed, a.deals, a.workers, models)
        seed += a.deals
        rates = rows.mean(0) / 3
        elite = models[np.argsort(-rates[1:])[: max(2, a.population // 4)]]
        mean = 0.25 * mean + 0.75 * elite.mean(0)
        spread = 0.5 * spread + 0.5 * elite.std(0)
        candidates.append(mean)
        print(
            "round",
            i + 1,
            "V2/parent/best",
            rates[0],
            rates[1],
            rates[1:].max(),
            flush=True,
        )
    rows = evaluate(seed, a.validation, a.workers, candidates)
    weights = candidates[rows[:, 1:].sum(0).argmax()].astype(np.float32)
    seed += a.validation
    (a.out / "rank.sdr").write_bytes(export(signature, weights))
    rows = evaluate(seed, a.test, a.workers, [weights])
    delta = (rows[:, 1] - rows[:, 0]) / 3
    width = 1.96 * delta.std(ddof=1) / np.sqrt(a.test)
    report = {
        "config": vars(a),
        "signature": signature,
        "weights": weights.tolist(),
        "test_seed": seed,
        "wins": rows.sum(0).astype(int).tolist(),
        "rates": (rows.mean(0) / 3).tolist(),
        "delta": delta.mean(),
        "ci95": [delta.mean() - width, delta.mean() + width],
    }
    result = json.dumps(report, indent=2, default=str)
    (a.out / "report.json").write_text(result + "\n")
    print(result)


if __name__ == "__main__":
    main()
