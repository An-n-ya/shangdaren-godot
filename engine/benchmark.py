"""Time the original Godot V2 and the Rust CLI on identical deals."""
import argparse
import concurrent.futures
import json
from pathlib import Path
import re
import subprocess
import tempfile
import time

ROOT = Path(__file__).resolve().parent
parser = argparse.ArgumentParser()
parser.add_argument("workers", type=int)
parser.add_argument("per_worker", type=int, default=36, nargs="?")
args = parser.parse_args()
n = args.workers
if not 1 <= n <= 256 or args.per_worker < 1:
    parser.error("expected 1..256 workers and a positive game count")
games = n * args.per_worker
cmd = [str(ROOT / "target/release/sdr"), "v2", str(games), str(n), "enshi", "42"]


def reference(deck):
    output = subprocess.check_output([
        "godot", "--headless", "--path", str(ROOT.parent / "godot"),
        "--log-file", str(deck.with_suffix(".log")), "--script",
        str(ROOT / "benchmark.gd"), "--", str(deck)
    ], text=True, stderr=subprocess.STDOUT)
    if "ERROR" in output or "STATS " not in output:
        raise RuntimeError(output[:1000])
    return json.loads(output.split("STATS ")[1].splitlines()[0])


with tempfile.TemporaryDirectory() as tmp:
    decks = [Path(tmp) / f"{i}.deck" for i in range(n)]
    # Exclude trace generation from both measurements.
    with subprocess.Popen(cmd[:3] + ["1", "enshi", "42", "trace"],
                          stdout=subprocess.PIPE, text=True) as process:
        i = 0
        for line in process.stdout:
            if line.count("[") == 1 and line.count(",") == 95:
                with decks[i % n].open("a") as file:
                    file.write(line)
                i += 1
        if process.wait() or i != games:
            raise RuntimeError("missing reference deals")
    start = time.monotonic()
    with concurrent.futures.ThreadPoolExecutor(n) as pool:
        totals = list(map(sum, zip(*pool.map(reference, decks))))
    elapsed = time.monotonic() - start
    print(f"GDScript {games} games {elapsed:.3f}s {games/elapsed:.2f} games/s {totals}")
    report = subprocess.run(cmd, capture_output=True, text=True, check=True).stderr
    print(report.strip())
    match = re.search(r"decisions=(\d+) wins/draws=(\[.*\])", report)
    if not match or [int(match[1]), *json.loads(match[2])] != totals:
        raise RuntimeError("decision counts or results differ")
