"""CEM optimization and paired holdout evaluation for V4 + Danger Penalty (Akochan MVP)."""

import argparse
import json
import subprocess
import time
from pathlib import Path

import numpy as np

from collect import HERE

ARENA = HERE.parent / "engine/target/release/danger_arena"


def run_cem_eval(danger_bin: Path, v4_csv: str, opp: str, seed: int, deals: int, workers: int, models: np.ndarray):
    args = [",".join(f"{x:.5f}" for x in w) for w in models]
    raw = subprocess.check_output(
        [
            str(ARENA),
            "cem",
            str(danger_bin),
            v4_csv,
            opp,
            str(seed),
            str(deals),
            str(workers),
            *args,
        ]
    ).decode()
    rows = np.loadtxt(raw.splitlines())
    # rows[c]: [col, wins, draws, deal_ins, signed_hu, zs2, zs1, win_hu, di_hu]
    n_games = deals * 3.0
    return {
        "win_rate": rows[:, 1] / n_games,
        "draw_rate": rows[:, 2] / n_games,
        "deal_in_rate": rows[:, 3] / n_games,
        "signed_hu": rows[:, 4] / n_games,
        "zero_sum_2x": rows[:, 5] / n_games,
        "zero_sum_1x": rows[:, 6] / n_games,
    }


def run_bench_eval(danger_bin: Path, v4_csv: str, opp: str, seed: int, deals: int, workers: int, named_thetas: dict):
    names = ["V2", "V4"] + list(named_thetas.keys())
    args = [",".join(f"{x:.6f}" for x in w) for w in named_thetas.values()]
    t0 = time.monotonic()
    raw = subprocess.check_output(
        [
            str(ARENA),
            "bench",
            str(danger_bin),
            v4_csv,
            opp,
            str(seed),
            str(deals),
            str(workers),
            *args,
        ]
    ).decode()
    elapsed = time.monotonic() - t0
    mat = np.loadtxt(raw.splitlines()).reshape(deals, len(names), 8)
    # Per-deal averages across the 3 seats:
    # 0:wins, 1:draws, 2:deal_ins, 3:signed_hu, 4:zs2, 5:zs1, 6:win_hu, 7:di_hu
    per_seat = mat / 3.0

    def ci95(arr):
        m = float(arr.mean())
        se = float(arr.std(ddof=1)) / (len(arr) ** 0.5)
        return {"mean": round(m, 6), "ci95": [round(m - 1.96 * se, 6), round(m + 1.96 * se, 6)]}

    summary = {"opponent": opp, "seed": seed, "deals": deals, "games_per_model": deals * 3, "seconds": round(elapsed, 2), "models": {}}
    for idx, name in enumerate(names):
        d = per_seat[:, idx, :]
        total_wins = int(mat[:, idx, 0].sum())
        total_draws = int(mat[:, idx, 1].sum())
        total_deal_ins = int(mat[:, idx, 2].sum())
        avg_win_hu = float(mat[:, idx, 6].sum() / max(1, total_wins))
        avg_di_hu = float(mat[:, idx, 7].sum() / max(1, total_deal_ins))
        entry = {
            "wins": total_wins,
            "draws": total_draws,
            "deal_ins": total_deal_ins,
            "win_rate": ci95(d[:, 0]),
            "draw_rate": ci95(d[:, 1]),
            "deal_in_rate": ci95(d[:, 2]),
            "signed_hu": ci95(d[:, 3]),
            "zero_sum_2x_hu": ci95(d[:, 4]),
            "zero_sum_1x_hu": ci95(d[:, 5]),
            "zero_sum_2x_roots": ci95(d[:, 4] / 4.0),
            "avg_hu_when_winning": round(avg_win_hu, 3),
            "avg_hu_when_dealing_in": round(avg_di_hu, 3),
        }
        if idx >= 1:
            entry["vs_V2"] = {
                "win_rate_delta": ci95(d[:, 0] - per_seat[:, 0, 0]),
                "deal_in_rate_delta": ci95(d[:, 2] - per_seat[:, 0, 2]),
                "signed_hu_delta": ci95(d[:, 3] - per_seat[:, 0, 3]),
                "zero_sum_2x_hu_delta": ci95(d[:, 4] - per_seat[:, 0, 4]),
                "zero_sum_1x_hu_delta": ci95(d[:, 5] - per_seat[:, 0, 5]),
            }
        if idx >= 2:
            entry["vs_V4"] = {
                "win_rate_delta": ci95(d[:, 0] - per_seat[:, 1, 0]),
                "deal_in_rate_delta": ci95(d[:, 2] - per_seat[:, 1, 2]),
                "signed_hu_delta": ci95(d[:, 3] - per_seat[:, 1, 3]),
                "zero_sum_2x_hu_delta": ci95(d[:, 4] - per_seat[:, 1, 4]),
                "zero_sum_1x_hu_delta": ci95(d[:, 5] - per_seat[:, 1, 5]),
            }
        summary["models"][name] = entry
    return summary, mat


def optimize_mode(
    mode_name: str,
    init_mean: np.ndarray,
    init_std: np.ndarray,
    obj_fn,
    danger_bin: Path,
    v4_csv: str,
    seed: int,
    rounds: int,
    pop: int,
    deals: int,
    val_deals: int,
    workers: int,
):
    rng = np.random.default_rng(seed)
    mean = init_mean.copy()
    spread = init_std.copy()
    v4_exact = np.array([500.0] + [0.0] * 15, dtype=np.float64)
    history = [v4_exact, mean.copy()]
    cur_seed = seed

    print(f"\n=== CEM Optimizing [{mode_name}] ===", flush=True)
    for r in range(rounds):
        cands = rng.normal(mean, spread, size=(pop, len(mean)))
        cands[:, 0] = cands[:, 0].clip(1.0, 500.0)
        cands[0] = mean
        # Mix 75% vs V2 deals and 25% vs V4 deals so policy generalizes cleanly across opponents!
        d_v2 = int(deals * 0.75)
        d_v4 = deals - d_v2
        res_v2 = run_cem_eval(danger_bin, v4_csv, "v2", cur_seed, d_v2, workers, cands)
        res_v4 = run_cem_eval(danger_bin, v4_csv, "v4", cur_seed + d_v2, d_v4, workers, cands)
        cur_seed += deals

        # Indices 2.. in res correspond to cands[0..pop]
        merged = {
            k: 0.75 * res_v2[k][2:] + 0.25 * res_v4[k][2:]
            for k in res_v2
        }
        v4_base = {k: 0.75 * res_v2[k][1] + 0.25 * res_v4[k][1] for k in res_v2}
        scores = obj_fn(merged)
        base_score = float(obj_fn({k: np.array([v4_base[k]]) for k in v4_base})[0])

        elite_k = max(3, pop // 4)
        elite_idx = np.argsort(-scores)[:elite_k]
        elite = cands[elite_idx]
        mean = 0.25 * mean + 0.75 * elite.mean(axis=0)
        spread = 0.45 * spread + 0.55 * elite.std(axis=0) + 0.05
        history.append(mean.copy())

        best_i = int(elite_idx[0])
        print(
            json.dumps(
                {
                    "mode": mode_name,
                    "round": r + 1,
                    "v4_obj": round(base_score, 4),
                    "best_obj": round(float(scores[best_i]), 4),
                    "win_v2": round(float(res_v2["win_rate"][2 + best_i]), 4),
                    "dealin_v2": round(float(res_v2["deal_in_rate"][2 + best_i]), 4),
                    "zs2_v2": round(float(res_v2["zero_sum_2x"][2 + best_i]), 4),
                    "signed_v2": round(float(res_v2["signed_hu"][2 + best_i]), 4),
                }
            ),
            flush=True,
        )

    # Validation selection on unseen validation deals (against V2, matching target benchmark)
    hist_arr = np.array(history)
    val_res = run_cem_eval(danger_bin, v4_csv, "v2", cur_seed, val_deals, workers, hist_arr)
    val_scores = obj_fn({k: val_res[k][2:] for k in val_res})
    best_idx = int(np.argmax(val_scores))
    chosen = hist_arr[best_idx]
    print(
        f"[{mode_name}] Selected candidate #{best_idx}/{len(hist_arr)-1} on validation: "
        f"win={val_res['win_rate'][2+best_idx]:.4f}, deal_in={val_res['deal_in_rate'][2+best_idx]:.4f}, "
        f"signed_hu={val_res['signed_hu'][2+best_idx]:.4f}, zs2={val_res['zero_sum_2x'][2+best_idx]:.4f}",
        flush=True,
    )
    return chosen


def main():
    p = argparse.ArgumentParser()
    p.add_argument("danger_dir", type=Path)
    p.add_argument("--rounds", type=int, default=8)
    p.add_argument("--population", type=int, default=20)
    p.add_argument("--deals", type=int, default=1200)
    p.add_argument("--val-deals", type=int, default=3000)
    p.add_argument("--test-deals", type=int, default=10000)
    p.add_argument("--test-seed", type=int, default=390000000)
    p.add_argument("--cem-seed", type=int, default=520000000)
    p.add_argument("--workers", type=int, default=12)
    args = p.parse_args()

    danger_bin = args.danger_dir / "danger_net.bin"
    v4 = json.loads((HERE / "models/v4/report.json").read_text())
    v4_csv = ",".join(map(str, v4["weights"]))

    # Ensure strictly disjoint seeds from test_seed (390000000) and V4 test_seed (160003000)
    assert args.cem_seed >= 500000000

    # 1. Pure Win-Rate + tactical tie-breaker (tests whether DangerNet + Feed Denial beats V4 & V5 on Win Rate!)
    init_win = np.array(
        [35.0, 15.0, 8.0, 0.0,  2.5, 1.5, 1.5, 2.0,  4.5, 2.5,  0.5, 1.2, 0.8,  0.0, 0.4, 0.2]
    )
    std_win = np.array(
        [12.0, 6.0, 4.0, 2.0,  2.5, 2.5, 2.0, 2.0,  3.5, 2.0,  0.5, 1.0, 0.8,  1.5, 0.8, 0.6]
    )
    w_win = optimize_mode(
        "V4_Danger_WinFocus",
        init_win,
        std_win,
        lambda m: m["win_rate"] * 100.0 + m["signed_hu"] * 0.03,
        danger_bin,
        v4_csv,
        args.cem_seed,
        args.rounds,
        args.population,
        args.deals,
        args.val_deals,
        args.workers,
    )

    # 2. Engine Signed-Hu mode (+Hu on own win, -Hu on opponent win, 0 on draw)
    init_signed = np.array(
        [10.0, 10.0, 4.0, -3.0,  9.0, 10.0, 4.0, 6.0,  9.0, 4.5,  1.0, 2.2, 1.5,  -0.5, 1.5, 1.0]
    )
    std_signed = np.array(
        [3.5, 4.0, 2.5, 2.0,  4.5, 5.0, 3.0, 3.5,  4.0, 2.5,  0.7, 1.4, 1.2,  2.0, 1.4, 1.0]
    )
    w_signed = optimize_mode(
        "V4_Danger_SignedHu",
        init_signed,
        std_signed,
        lambda m: m["signed_hu"],
        danger_bin,
        v4_csv,
        args.cem_seed + 1000000,
        args.rounds,
        args.population,
        args.deals,
        args.val_deals,
        args.workers,
    )

    # 3. Akochan Push/Fold Zero-Sum EV mode (3-player Deal-in Liability `点炮包赔` Net Hu)
    init_akochan = np.array(
        [7.5, 10.0, 3.5, -3.5,  12.0, 14.0, 5.0, 8.0,  10.0, 5.0,  1.0, 2.2, 1.8,  -1.0, 2.0, 1.5]
    )
    std_akochan = np.array(
        [3.0, 4.0, 2.5, 2.0,  5.0, 6.0, 3.0, 4.0,  4.0, 3.0,  0.8, 1.5, 1.2,  2.5, 1.5, 1.2]
    )
    w_akochan = optimize_mode(
        "V4_Danger_ZeroSum2x",
        init_akochan,
        std_akochan,
        lambda m: m["zero_sum_2x"],
        danger_bin,
        v4_csv,
        args.cem_seed + 2000000,
        args.rounds,
        args.population,
        args.deals,
        args.val_deals,
        args.workers,
    )

    thetas = {
        "V4_Danger_WinFocus": w_win.tolist(),
        "V4_Danger_SignedHu": w_signed.tolist(),
        "V4_Danger_ZeroSum2x": w_akochan.tolist(),
    }

    print(f"\nRunning locked 10,000-deal holdout benchmark vs 2xV2 (seed={args.test_seed})...", flush=True)
    bench_v2, mat_v2 = run_bench_eval(
        danger_bin, v4_csv, "v2", args.test_seed, args.test_deals, args.workers, thetas
    )

    # Compare directly against SDR5 holdout.npz if available and matching seed/deals!
    holdout_npz = HERE / "models/v5/holdout.npz"
    if holdout_npz.exists():
        h5 = np.load(holdout_npz)
        if int(h5["seed"]) == args.test_seed and len(h5["ppo"]) == args.test_deals:
            v5_wins = h5["ppo"].astype(np.float64) / 3.0
            for idx, name in enumerate(list(thetas.keys()), start=2):
                diff = (mat_v2[:, idx, 0] / 3.0) - v5_wins
                m = float(diff.mean())
                se = float(diff.std(ddof=1)) / (len(diff) ** 0.5)
                bench_v2["models"][name]["vs_V5_PPO"] = {
                    "v5_win_rate": round(float(v5_wins.mean()), 6),
                    "win_rate_delta": {
                        "mean": round(m, 6),
                        "ci95": [round(m - 1.96 * se, 6), round(m + 1.96 * se, 6)],
                    },
                }

    print("\nRunning 5,000-deal head-to-head benchmark vs 2xV4 (seed=395000000)...", flush=True)
    bench_v4, _ = run_bench_eval(
        danger_bin, v4_csv, "v4", 395000000, 5000, args.workers, thetas
    )

    report = {
        "thetas": thetas,
        "vs_2xV2_holdout_10k": bench_v2,
        "vs_2xV4_holdout_5k": bench_v4,
    }
    out_path = args.danger_dir / "v6_report.json"
    out_path.write_text(json.dumps(report, indent=2) + "\n")
    print("\n=== FINAL REPORT SAVED TO", out_path, "===")
    print(json.dumps(report, indent=2), flush=True)


if __name__ == "__main__":
    main()
