import argparse
import hashlib
import json
import subprocess
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
BIN = HERE.parent / "engine/target/release/collect"
FIELDS = [
    "dealer_min_hu",
    "player_min_hu",
    "sequence_hu",
    "concealed_triplet_hu",
    "exposed_sequence_hu",
    "exposed_triplet_hu",
    "gang_hu",
    "concealed_jing_hu",
    "exposed_gang_hu",
]


def profiles(path):
    base = json.loads(subprocess.check_output([BIN, "signature"]))
    result = {}
    for name, overrides in json.loads(path.read_text()).items():
        weight = overrides.pop("weight")
        if not isinstance(weight, int) or weight < 0:
            raise ValueError(name)
        scores = base[3:5] + base[11:]
        for key, value in overrides.items():
            if not 0 <= value <= 99 or value * 2 != int(value * 2):
                raise ValueError(key)
            scores[FIELDS.index(key)] = int(value * 2)
        sig = base[:3] + scores[:2] + base[5:11] + scores[2:]
        result[name] = {
            "weight": weight,
            "signature": sig,
            "scores": scores,
            "hu": dict(zip(FIELDS, [x / 2 for x in scores])),
        }
    if result["holdout"]["weight"] or not result["current"]["weight"]:
        raise ValueError("current must train and holdout must have zero weight")
    if any(
        p["weight"] and p["signature"] == result["holdout"]["signature"]
        for p in result.values()
    ):
        raise ValueError("holdout overlaps training")
    return result


def main():
    p = argparse.ArgumentParser()
    p.add_argument("output", type=Path)
    p.add_argument("--profiles", type=Path, default=HERE / "profiles.json")
    p.add_argument("--games", type=int, default=1_000_000)
    p.add_argument("--workers", type=int, default=12)
    p.add_argument("--seed", type=int, default=100000)
    a = p.parse_args()
    rules = profiles(a.profiles)
    if not (0 < a.workers <= min(256, a.games) and 0 <= a.seed < 2**32 - a.games):
        raise ValueError("invalid range")
    a.output.mkdir(parents=True, exist_ok=False)
    t = time.monotonic()
    args = [
        f"{r['weight']}:" + ",".join(map(str, r["scores"]))
        for r in rules.values()
        if r["weight"]
    ]
    subprocess.run(
        [BIN, a.output, str(a.seed), str(a.games), str(a.workers), *args], check=True
    )
    sizes = {f.name: f.stat().st_size for f in sorted(a.output.glob("*.bin"))}
    if len(sizes) != a.workers or any(n % 128 for n in sizes.values()):
        raise RuntimeError("invalid shard")
    manifest = {
        "schema": "SDR1",
        "teacher": "V2",
        "profiles": rules,
        "games": a.games,
        "seed": a.seed,
        "shards": sizes,
        "rows": sum(sizes.values()) // 128,
        "seconds": time.monotonic() - t,
        "binary_sha256": hashlib.sha256(BIN.read_bytes()).hexdigest(),
    }
    (a.output / "manifest.json").write_text(json.dumps(manifest, indent=2))
    print(manifest["rows"], "rows in", manifest["seconds"], "seconds")


if __name__ == "__main__":
    main()
