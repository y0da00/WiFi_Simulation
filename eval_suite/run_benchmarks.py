#!/usr/bin/env python3
import argparse
import hashlib
import json
import math
import os
import subprocess
import sys
import time
from concurrent.futures import ThreadPoolExecutor, as_completed
from datetime import datetime, timezone
from pathlib import Path

import pandas as pd

SUITE = Path(__file__).resolve().parent
RESULTS = SUITE / "results"
RUNS_DIR = RESULTS / "runs"
LOGS_DIR = RESULTS / "logs"
GODOT = "/home/anton/.local/bin/godot"
PROJECT = "/home/anton/Projects/WiFi_Simulation_exp/godot_sim_updated/godot-sim-4"
RUNNER = str(SUITE / "eval_runner.gd")
MODEL = "/home/anton/Projects/WiFi_Simulation_exp/trained_exp_r3_2h.json"
HOLDOUT_FILE = SUITE.parent / "holdout_buildings.json"
BUILDINGS = ["1098", "2143", "6602"]
SEEN_BUILDINGS = ["1098", "17964", "18584"]
SCENARIOS = ["baseline", "blocked_exit", "blocked_exit_signs", "office_fire"]
SEEDS = [101, 202, 303, 404, 505]
AGENTS = 16
METRICS = [
    "escape_rate_pct",
    "evac_time_p50_s",
    "evac_time_p90_s",
    "evac_time_mean_s",
    "stumble_count",
    "crush_incidents",
    "fire_casualties",
    "inference_ms_per_step",
    "episode_duration_s",
]
REQUIRED_KEYS = [
    "building", "scenario", "seed", "uses_native", "num_agents", "escaped_count", "escape_rate_pct",
    "evac_time_p50_s", "evac_time_p90_s", "evac_time_mean_s", "episode_duration_s", "stumble_count",
    "crush_incidents", "per_floor_clearance", "inference_ms_per_step", "total_steps",
]


def sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as fh:
        for chunk in iter(lambda: fh.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def build_cmd(building, scenario, seed, out_path, model_path=MODEL):
    return [
        GODOT, "--headless", "--path", PROJECT, "-s", RUNNER, "--",
        "--building", building, "--scenario", scenario, "--seed", str(seed),
        "--agents", str(AGENTS), "--model", str(model_path), "--out", str(out_path),
    ]


def load_unseen_buildings():
    if HOLDOUT_FILE.exists():
        data = json.loads(HOLDOUT_FILE.read_text(encoding="utf-8"))
        items = data.get("holdout_buildings", []) if isinstance(data, dict) else data
        out = [Path(str(x)).stem for x in items if str(x).strip()]
        if out:
            return out
    return ["18339", "2143", "6602"]


def run_one(building, scenario, seed, timeout_s, runs_dir=RUNS_DIR, logs_dir=LOGS_DIR, model_path=MODEL):
    tag = f"{building}_{scenario}_s{seed}"
    out_path = runs_dir / f"{tag}.json"
    log_path = logs_dir / f"{tag}.log"
    if out_path.exists():
        out_path.unlink()
    cmd = build_cmd(building, scenario, seed, out_path, model_path)
    t0 = time.monotonic()
    try:
        proc = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout_s)
        rc = proc.returncode
        log_text = proc.stdout + "\n" + proc.stderr
    except subprocess.TimeoutExpired as exc:
        rc = -999
        log_text = f"TIMEOUT after {timeout_s}s\n{exc.stdout or ''}\n{exc.stderr or ''}"
    wall = time.monotonic() - t0
    log_path.write_text(log_text if isinstance(log_text, str) else str(log_text))
    problems = []
    record = None
    if rc != 0:
        problems.append(f"exit code {rc}")
    if out_path.exists():
        try:
            record = json.loads(out_path.read_text())
        except json.JSONDecodeError as exc:
            problems.append(f"invalid JSON: {exc}")
    else:
        problems.append("missing output JSON")
    if record is not None:
        missing = [k for k in REQUIRED_KEYS if k not in record]
        if missing:
            problems.append(f"missing keys {missing}")
        if record.get("uses_native") is not True:
            problems.append("uses_native is not True")
        if record.get("building") != building or record.get("scenario") != scenario or record.get("seed") != seed:
            problems.append("record identity mismatch")
        if int(record.get("num_agents", 0)) != AGENTS:
            problems.append(f"num_agents {record.get('num_agents')} != {AGENTS}")
        record["run_meta"] = {"returncode": rc, "wall_time_s": round(wall, 3), "command": " ".join(cmd), "log": str(log_path.relative_to(SUITE))}
    return {"tag": tag, "building": building, "scenario": scenario, "seed": seed, "rc": rc, "wall": wall, "problems": problems, "record": record}


def mean_std(values):
    vals = [float(v) for v in values if v is not None and not (isinstance(v, float) and math.isnan(v))]
    if not vals:
        return None, None, 0
    s = pd.Series(vals)
    std = float(s.std(ddof=1)) if len(vals) > 1 else 0.0
    return float(s.mean()), std, len(vals)


def summarize(records, buildings=None):
    b_list = buildings if buildings is not None else BUILDINGS
    rows = []
    groups = []
    for b in b_list:
        for sc in SCENARIOS:
            groups.append(("building_scenario", b, sc, [r for r in records if r["building"] == b and r["scenario"] == sc]))
    for sc in SCENARIOS:
        groups.append(("scenario_overall", "ALL", sc, [r for r in records if r["scenario"] == sc]))
    for gtype, b, sc, recs in groups:
        if not recs:
            continue
        row = {"group": gtype, "building": b, "scenario": sc, "n_runs": len(recs)}
        row["seeds"] = " ".join(str(r["seed"]) for r in sorted(recs, key=lambda x: x["seed"]))
        row["agents_total"] = sum(int(r["num_agents"]) for r in recs)
        row["escaped_total"] = sum(int(r["escaped_count"]) for r in recs)
        for m in METRICS:
            mu, sd, n = mean_std([r.get(m) for r in recs])
            row[f"{m}_mean"] = None if mu is None else round(mu, 4)
            row[f"{m}_std"] = None if sd is None else round(sd, 4)
            row[f"{m}_n"] = n
        row["native_verified_pct"] = round(100.0 * sum(1 for r in recs if r.get("uses_native") is True) / len(recs), 2)
        row["blocked_exit_applied_pct"] = round(100.0 * sum(1 for r in recs if r["scenario_details"].get("blocked_exit_applied")) / len(recs), 2)
        row["exit_signs_mean"] = round(sum(int(r["scenario_details"].get("exit_signs_placed", 0)) for r in recs) / len(recs), 3)
        row["inference_calls_total"] = sum(int(r.get("inference_calls", 0)) for r in recs)
        row["inference_fallback_total"] = sum(int(r.get("inference_fallback_calls", 0)) for r in recs)
        rows.append(row)
    return pd.DataFrame(rows)


def main():
    ap = argparse.ArgumentParser(description="Run the A/B evacuation safety benchmark headlessly.")
    ap.add_argument("--workers", type=int, default=4)
    ap.add_argument("--timeout", type=int, default=900)
    ap.add_argument("--split", choices=("default", "unseen", "seen"), default="default")
    ap.add_argument("--buildings", default=None)
    ap.add_argument("--scenarios", default=",".join(SCENARIOS))
    ap.add_argument("--seeds", default=",".join(str(s) for s in SEEDS))
    ap.add_argument("--model", default=MODEL)
    args = ap.parse_args()
    if args.split == "unseen":
        results_dir = RESULTS / "unseen"
        default_buildings = load_unseen_buildings()
    elif args.split == "seen":
        results_dir = RESULTS / "seen"
        default_buildings = list(SEEN_BUILDINGS)
    else:
        results_dir = RESULTS
        default_buildings = list(BUILDINGS)
    runs_dir = results_dir / "runs"
    logs_dir = results_dir / "logs"
    buildings = [b for b in args.buildings.split(",") if b] if args.buildings else default_buildings
    scenarios = [s for s in args.scenarios.split(",") if s]
    seeds = [int(s) for s in args.seeds.split(",") if s]
    for p in (results_dir, runs_dir, logs_dir):
        p.mkdir(parents=True, exist_ok=True)
    jobs = [(b, sc, sd) for b in buildings for sc in scenarios for sd in seeds]
    print(f"Launching {len(jobs)} headless episodes with {args.workers} workers", flush=True)
    started = datetime.now(timezone.utc)
    t0 = time.monotonic()
    outcomes = []
    with ThreadPoolExecutor(max_workers=args.workers) as pool:
        futs = {pool.submit(run_one, b, sc, sd, args.timeout, runs_dir, logs_dir, args.model): (b, sc, sd) for b, sc, sd in jobs}
        for i, fut in enumerate(as_completed(futs), 1):
            res = fut.result()
            outcomes.append(res)
            rec = res["record"] or {}
            status = "OK" if not res["problems"] else "FAIL " + "; ".join(res["problems"])
            print(f"[{i:2d}/{len(jobs)}] {res['tag']:<34} rc={res['rc']} wall={res['wall']:.1f}s "
                  f"escaped={rec.get('escaped_count')}/{rec.get('num_agents')} native={rec.get('uses_native')} {status}", flush=True)
    total_wall = time.monotonic() - t0
    failures = [o for o in outcomes if o["problems"]]
    records = sorted([o["record"] for o in outcomes if o["record"] is not None and not o["problems"]],
                     key=lambda r: (buildings.index(r["building"]) if r["building"] in buildings else 999, SCENARIOS.index(r["scenario"]), r["seed"]))
    meta = {
        "generated_utc": started.isoformat(),
        "total_wall_time_s": round(total_wall, 2),
        "workers": args.workers,
        "runs_requested": len(jobs),
        "runs_valid": len(records),
        "runs_failed": len(failures),
        "failures": [{"tag": f["tag"], "problems": f["problems"]} for f in failures],
        "split": args.split,
        "buildings": buildings,
        "scenarios": scenarios,
        "seeds": seeds,
        "agents_per_run": AGENTS,
        "godot_binary": GODOT,
        "godot_project": PROJECT,
        "runner": RUNNER,
        "model_path": args.model,
        "model_sha256": sha256(args.model),
        "command_template": " ".join(build_cmd("<building>", "<scenario>", "<seed>", "<out.json>", args.model)),
        "python": sys.executable,
        "host": os.uname().nodename,
    }
    (results_dir / "raw_runs.json").write_text(json.dumps({"metadata": meta, "runs": records}, indent=2) + "\n")
    df = summarize(records, buildings)
    df.to_csv(results_dir / "summary.csv", index=False)
    print(f"Wrote {results_dir / 'raw_runs.json'} ({len(records)} runs) and {results_dir / 'summary.csv'} ({len(df)} rows) in {total_wall:.1f}s")
    if failures:
        print(f"VALIDATION FAILED for {len(failures)} run(s):", file=sys.stderr)
        for f in failures:
            print(f"  {f['tag']}: {'; '.join(f['problems'])}", file=sys.stderr)
        return 1
    print(f"VALIDATION PASSED: {len(records)}/{len(jobs)} runs exit 0, valid JSON, uses_native == True")
    return 0


if __name__ == "__main__":
    sys.exit(main())
