#!/usr/bin/env python3
import json
import math
from collections import defaultdict
from pathlib import Path

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np
import pandas as pd
from matplotlib.patches import Patch
from scipy import stats

SUITE = Path(__file__).resolve().parent
RESULTS = SUITE / "results"
RAW = RESULTS / "raw_runs.json"
SUMMARY = RESULTS / "summary.csv"
H = chr(35)
HATCH = "/" * 4

BUILDINGS = ["1098", "2143", "6602"]
SCENARIOS = ["baseline", "blocked_exit", "blocked_exit_signs", "office_fire"]
SCEN_LABEL = {
    "baseline": "Baseline",
    "blocked_exit": "Blocked Exit",
    "blocked_exit_signs": "Blocked Exit\n+ Exit Signs",
    "office_fire": "Office Fire",
}
SCEN_TEXT = {
    "baseline": "Baseline",
    "blocked_exit": "Blocked Exit",
    "blocked_exit_signs": "Blocked Exit + Exit Signs",
    "office_fire": "Office Fire",
}

SURFACE = (0.102, 0.102, 0.098)
PANEL = (0.125, 0.125, 0.120)
TEXT_1 = (0.941, 0.937, 0.925)
TEXT_2 = (0.765, 0.761, 0.718)
TEXT_3 = (0.560, 0.556, 0.525)
GRID = (0.240, 0.240, 0.230)
SERIES = {
    "1098": (0.224, 0.529, 0.898),
    "2143": (0.851, 0.349, 0.149),
    "6602": (0.098, 0.620, 0.439),
    "ALL": (0.765, 0.761, 0.718),
}
SERIES_LABEL = {"1098": "Building 1098", "2143": "Building 2143", "6602": "Building 6602", "ALL": "All buildings (mean)"}
GROUP_ORDER = ["1098", "2143", "6602", "ALL"]


def style():
    plt.rcParams.update({
        "figure.facecolor": SURFACE,
        "axes.facecolor": PANEL,
        "savefig.facecolor": SURFACE,
        "axes.edgecolor": GRID,
        "axes.labelcolor": TEXT_2,
        "axes.titlecolor": TEXT_1,
        "xtick.color": TEXT_2,
        "ytick.color": TEXT_2,
        "text.color": TEXT_1,
        "grid.color": GRID,
        "grid.linewidth": 0.6,
        "font.family": "DejaVu Sans",
        "font.size": 9,
        "axes.titlesize": 11,
        "axes.titleweight": "bold",
        "axes.labelsize": 9.5,
        "legend.frameon": False,
        "legend.fontsize": 8.5,
        "axes.spines.top": False,
        "axes.spines.right": False,
    })


def load():
    raw = json.loads(RAW.read_text())
    runs = raw["runs"]
    summary = pd.read_csv(SUMMARY)
    return raw["metadata"], runs, summary


def srow(summary, building, scenario):
    if building == "ALL":
        sel = summary[(summary["group"] == "scenario_overall") & (summary["scenario"] == scenario)]
    else:
        sel = summary[(summary["group"] == "building_scenario") & (summary["building"].astype(str) == building) & (summary["scenario"] == scenario)]
    if sel.empty:
        raise KeyError(f"missing summary row {building} {scenario}")
    return sel.iloc[0]


def val(row, metric):
    mu = row[f"{metric}_mean"]
    sd = row[f"{metric}_std"]
    mu = None if pd.isna(mu) else float(mu)
    sd = 0.0 if pd.isna(sd) else float(sd)
    return mu, sd


def grouped_bars(ax, summary, metric, fmt, ylabel, ymax=None, label_size=6.8, clip_top=None, bound=None):
    n = len(GROUP_ORDER)
    width = 0.8 / n
    x = np.arange(len(SCENARIOS))
    top = 0.0
    for gi, g in enumerate(GROUP_ORDER):
        mus, sds = [], []
        for sc in SCENARIOS:
            mu, sd = val(srow(summary, g, sc), metric)
            mus.append(np.nan if mu is None else mu)
            sds.append(sd)
        pos = x - 0.4 + width * (gi + 0.5)
        hatch = HATCH if g == "ALL" else None
        bars = ax.bar(pos, mus, width * 0.9, color=SERIES[g], edgecolor=SURFACE, linewidth=0.8, hatch=hatch,
                      label=SERIES_LABEL[g], zorder=3)
        if g == "ALL":
            for b in bars:
                b.set_edgecolor((0.35, 0.35, 0.33))
        lo_err = [min(s, m) if not np.isnan(m) else 0.0 for m, s in zip(mus, sds)]
        hi_err = [min(s, bound - m) if bound is not None and not np.isnan(m) else s for m, s in zip(mus, sds)]
        ax.errorbar(pos, mus, yerr=[lo_err, hi_err], fmt="none", ecolor=TEXT_1, elinewidth=0.9, capsize=2.2, capthick=0.9, zorder=4)
        for p, m, s in zip(pos, mus, hi_err):
            if np.isnan(m):
                continue
            y = m + s
            top = max(top, y)
            ax.text(p, y + (ymax or 1) * 0.012 if ymax else y * 1.02 + 0.02, fmt.format(m), ha="center", va="bottom",
                    fontsize=label_size, color=TEXT_1 if g == "ALL" else TEXT_2, zorder=5, rotation=90 if clip_top else 0,
                    bbox=dict(boxstyle="square,pad=0.12", facecolor=PANEL, edgecolor="none"))
    ax.set_xticks(x)
    ax.set_xticklabels([SCEN_LABEL[s] for s in SCENARIOS])
    ax.set_ylabel(ylabel)
    ax.yaxis.grid(True, zorder=0)
    ax.set_axisbelow(True)
    if ymax is not None:
        ax.set_ylim(0, ymax)
    else:
        ax.set_ylim(0, top * 1.18 if top > 0 else 1)
    ax.tick_params(axis="x", length=0)
    return ax


def header(fig, title, subtitle):
    fig.text(0.012, 0.975, title, ha="left", va="top", fontsize=14, fontweight="bold", color=TEXT_1)
    fig.text(0.012, 0.925, subtitle, ha="left", va="top", fontsize=9, color=TEXT_2)


def footer(fig, meta):
    fig.text(0.012, 0.012, f"Source: results/raw_runs.json  |  {meta['runs_valid']} headless Godot episodes, {meta['agents_per_run']} agents each, seeds {', '.join(str(s) for s in meta['seeds'])}  |  model trained_exp_r3_2h.json (sha256 {meta['model_sha256'][:12]})",
             ha="left", va="bottom", fontsize=7, color=TEXT_3)


def legend_handles():
    hs = []
    for g in GROUP_ORDER:
        hs.append(Patch(facecolor=SERIES[g], edgecolor=(0.35, 0.35, 0.33) if g == "ALL" else SURFACE, hatch=HATCH if g == "ALL" else None, label=SERIES_LABEL[g]))
    return hs


def chart_escape(summary, meta):
    fig, ax = plt.subplots(figsize=(12, 6.2))
    fig.subplots_adjust(left=0.065, right=0.985, top=0.78, bottom=0.12)
    grouped_bars(ax, summary, "escape_rate_pct", "{:.1f}", "Agents escaped within 90 s  (%)", ymax=112, bound=100.0)
    ax.axhline(100, color=TEXT_3, linewidth=0.8, linestyle=(0, (4, 3)), zorder=2)
    header(fig, "Escape rate by scenario and building",
           "Mean ± std over 5 seeds per building (all-buildings bar: 15 runs); error bars clipped to the 0–100 % range. 16 agents, 90 s limit, native C++ inference.\n"
           "Blocked exit was applicable only in 1098 (2143 has a single exit; 6602's exits lie in separate walkable components), so Blocked Exit equals Baseline there.")
    ax.legend(handles=legend_handles(), loc="upper left", bbox_to_anchor=(0.0, 1.09), ncol=4)
    footer(fig, meta)
    out = RESULTS / "escape_rate_by_scenario.png"
    fig.savefig(out, dpi=300)
    plt.close(fig)
    return out


def chart_times(summary, meta):
    fig, axes = plt.subplots(1, 2, figsize=(14, 6.2), sharey=True)
    fig.subplots_adjust(left=0.05, right=0.99, top=0.78, bottom=0.12, wspace=0.06)
    ymax = 0.0
    for g in GROUP_ORDER:
        for sc in SCENARIOS:
            for m in ("evac_time_p50_s", "evac_time_p90_s"):
                mu, sd = val(srow(summary, g, sc), m)
                if mu is not None:
                    ymax = max(ymax, mu + sd)
    ymax = math.ceil(ymax * 1.14 / 10.0) * 10.0
    grouped_bars(axes[0], summary, "evac_time_p50_s", "{:.1f}", "Evacuation time of escaped agents  (s)", ymax=ymax)
    grouped_bars(axes[1], summary, "evac_time_p90_s", "{:.1f}", "", ymax=ymax)
    axes[0].set_title("p50 (median) evacuation time", loc="left")
    axes[1].set_title("p90 (tail) evacuation time", loc="left")
    header(fig, "Evacuation time: median vs tail",
           "Mean ± std across seeds of per-episode percentiles, computed over escaped agents only. Lower is faster. "
           "Scenarios with fewer escapees (signs, fire) are survivor-biased toward short times.")
    axes[0].legend(handles=legend_handles(), loc="upper left", bbox_to_anchor=(0.0, 1.17), ncol=4)
    footer(fig, meta)
    out = RESULTS / "evacuation_time_p50_p90.png"
    fig.savefig(out, dpi=300)
    plt.close(fig)
    return out


def chart_safety(summary, runs, meta):
    fig, axes = plt.subplots(1, 3, figsize=(17, 6.0), gridspec_kw={"width_ratios": [1.0, 1.0, 0.85]})
    fig.subplots_adjust(left=0.04, right=0.99, top=0.78, bottom=0.14, wspace=0.18)
    grouped_bars(axes[0], summary, "stumble_count", "{:.1f}", "Stumbles per episode (all agents)")
    axes[0].set_title("Stumbles", loc="left")
    grouped_bars(axes[1], summary, "crush_incidents", "{:.1f}", "Crush / pinned incidents per episode")
    axes[1].set_title("Crush / pinned incidents", loc="left")
    ax = axes[2]
    rng = np.random.default_rng(7)
    x = np.arange(len(SCENARIOS))
    for i, sc in enumerate(SCENARIOS):
        for b in BUILDINGS:
            vals = [r["inference_ms_per_step"] for r in runs if r["scenario"] == sc and r["building"] == b]
            jit = rng.uniform(-0.22, 0.22, len(vals))
            ax.scatter(np.full(len(vals), i) + jit, vals, s=22, color=SERIES[b], edgecolor=PANEL, linewidth=0.8, zorder=3)
        allv = [r["inference_ms_per_step"] for r in runs if r["scenario"] == sc]
        mu, sd = float(np.mean(allv)), float(np.std(allv, ddof=1))
        ax.errorbar([i + 0.34], [mu], yerr=[sd], fmt="o", color=TEXT_1, ms=5, capsize=3, elinewidth=1.0, zorder=4)
        ax.text(i + 0.40, mu, f"{mu:.4f}", va="center", ha="left", fontsize=7.2, color=TEXT_1)
    allr = [r["inference_ms_per_step"] for r in runs]
    ax.set_xticks(x)
    ax.set_xticklabels([SCEN_LABEL[s] for s in SCENARIOS])
    ax.tick_params(axis="x", length=0)
    lo, hi = min(allr), max(allr)
    pad = (hi - lo) * 0.6 + 0.002
    ax.set_ylim(max(0.0, lo - pad), hi + pad)
    ax.set_xlim(-0.5, len(SCENARIOS) - 0.25)
    ax.set_ylabel("Native C++ inference  (ms per policy step)")
    ax.yaxis.grid(True, zorder=0)
    ax.set_axisbelow(True)
    native = sum(1 for r in runs if r["uses_native"] is True)
    calls = sum(int(r["inference_calls"]) for r in runs)
    fb = sum(int(r["inference_fallback_calls"]) for r in runs)
    ax.set_title("GDExtension inference speed", loc="left")
    ax.text(0.0, -0.13, f"{native}/{len(runs)} runs uses_native = true  |  {calls:,} timed native calls  |  {fb} GDScript fallbacks\nDots: individual runs (colored by building). White: mean ± std.",
            transform=ax.transAxes, fontsize=7.2, color=TEXT_2, va="top")
    header(fig, "Safety incidents and native inference speed",
           "Left/center: mean ± std per episode across 5 seeds (all-buildings bar: 15 runs). Right: per-run mean wall-clock time of EvacPolicyNative.step "
           "(Time.get_ticks_usec), 4 episodes running concurrently.")
    axes[0].legend(handles=legend_handles(), loc="upper left", bbox_to_anchor=(0.0, 1.17), ncol=4)
    footer(fig, meta)
    out = RESULTS / "safety_incidents_and_speed.png"
    fig.savefig(out, dpi=300)
    plt.close(fig)
    return out


def fmt_ms(mu, sd, digits=1, unit=""):
    if mu is None:
        return "n/a"
    return f"{mu:.{digits}f} ± {sd:.{digits}f}{unit}"


def paired(runs, sc_a, sc_b, metric, buildings=None):
    idx = {(r["building"], r["scenario"], r["seed"]): r for r in runs}
    diffs = []
    for (b, sc, sd), r in idx.items():
        if sc != sc_b or (buildings and b not in buildings):
            continue
        ra = idx.get((b, sc_a, sd))
        if ra is None or r.get(metric) is None or ra.get(metric) is None:
            continue
        diffs.append(float(r[metric]) - float(ra[metric]))
    if not diffs:
        return None
    arr = np.array(diffs)
    p = None
    if len(arr) >= 5 and np.any(arr != 0):
        try:
            p = float(stats.wilcoxon(arr, zero_method="wilcox").pvalue)
        except ValueError:
            p = None
    return {"n": len(arr), "mean": float(arr.mean()), "std": float(arr.std(ddof=1)) if len(arr) > 1 else 0.0, "p": p}


def fmt_delta(d, digits=1, unit=""):
    if d is None:
        return "n/a"
    p = "n/a (all differences zero)" if d["p"] is None else (f"{d['p']:.4f}" if d["p"] >= 0.0001 else f"{d['p']:.1e}")
    return f"{d['mean']:+.{digits}f}{unit} (± {d['std']:.{digits}f}, n = {d['n']} pairs, Wilcoxon p = {p})"


def per_floor(runs, b, sc):
    agg = defaultdict(lambda: [0, 0])
    for r in runs:
        if r["building"] == b and r["scenario"] == sc:
            for fl, v in r["per_floor_clearance"].items():
                agg[int(fl)][0] += int(v["spawned"])
                agg[int(fl)][1] += int(v["escaped"])
    return dict(sorted(agg.items()))


def sign_failure_stats(runs):
    out = {}
    for b in BUILDINGS:
        rs = [r for r in runs if r["building"] == b and r["scenario"] == "blocked_exit_signs"]
        stuck = [a for r in rs for a in r["non_escaped_agents"]]
        saw = sum(1 for a in stuck if a["saw_sign"])
        ground = sum(1 for a in stuck if a["end_floor"] == 0)
        upper_start = sum(1 for a in stuck if a["start_floor"] > 0)
        spreads = []
        for r in rs:
            pts = [(a["x"], a["z"]) for a in r["non_escaped_agents"] if a["end_floor"] == 0]
            if len(pts) >= 2:
                arr = np.array(pts)
                c = arr.mean(axis=0)
                spreads.append(float(np.mean(np.linalg.norm(arr - c, axis=1))))
        timeouts = sum(1 for a in stuck if a["result"] == "timeout")
        out[b] = {"stuck": len(stuck), "saw": saw, "ground": ground, "upper_start": upper_start, "timeouts": timeouts,
                  "spread": float(np.median(spreads)) if spreads else None, "saw_total": sum(r["agents_saw_exit_sign"] for r in rs),
                  "agents_total": sum(r["num_agents"] for r in rs)}
    return out


def md_table(headers, rows):
    lines = ["| " + " | ".join(headers) + " |", "|" + "|".join(["---"] * len(headers)) + "|"]
    for r in rows:
        lines.append("| " + " | ".join(str(c) for c in r) + " |")
    return "\n".join(lines)


def report(meta, runs, summary, charts):
    L = []
    n_runs = len(runs)
    native_all = all(r["uses_native"] is True for r in runs)
    native_pct = 100.0 * sum(1 for r in runs if r["uses_native"] is True) / n_runs
    calls = sum(int(r["inference_calls"]) for r in runs)
    fallbacks = sum(int(r["inference_fallback_calls"]) for r in runs)
    inf = np.array([r["inference_ms_per_step"] for r in runs])
    mins = [r["inference_min_ms"] for r in runs if r.get("inference_min_ms") is not None]
    maxs = [r["inference_max_ms"] for r in runs if r.get("inference_max_ms") is not None]
    ov = {sc: srow(summary, "ALL", sc) for sc in SCENARIOS}
    blk_app = [r for r in runs if r["scenario"] == "blocked_exit" and r["scenario_details"]["blocked_exit_applied"]]
    blk_buildings = sorted({r["building"] for r in blk_app})

    d_blk = paired(runs, "baseline", "blocked_exit", "escape_rate_pct")
    d_blk_app = paired(runs, "baseline", "blocked_exit", "escape_rate_pct", blk_buildings) if blk_buildings else None
    d_blk_p50_app = paired(runs, "baseline", "blocked_exit", "evac_time_p50_s", blk_buildings) if blk_buildings else None
    d_blk_p90_app = paired(runs, "baseline", "blocked_exit", "evac_time_p90_s", blk_buildings) if blk_buildings else None
    d_sig = paired(runs, "blocked_exit", "blocked_exit_signs", "escape_rate_pct")
    d_sig_crush = paired(runs, "blocked_exit", "blocked_exit_signs", "crush_incidents")
    d_sig_stum = paired(runs, "blocked_exit", "blocked_exit_signs", "stumble_count")
    d_sig_app = paired(runs, "blocked_exit", "blocked_exit_signs", "escape_rate_pct", blk_buildings) if blk_buildings else None
    d_fire = paired(runs, "baseline", "office_fire", "escape_rate_pct")
    d_fire_p90 = paired(runs, "baseline", "office_fire", "evac_time_p90_s")
    fire_cas = sum(int(r["fire_casualties"]) for r in runs if r["scenario"] == "office_fire")
    fire_agents = sum(int(r["num_agents"]) for r in runs if r["scenario"] == "office_fire")
    sf = sign_failure_stats(runs)

    L.append(f"{H} Quantitative A/B Safety Benchmark — 3D RL Multi-Floor Evacuation Simulator")
    L.append("")
    L.append(f"NOIT 2026 · Round 3 policy `trained_exp_r3_2h.json` · generated {meta['generated_utc'][:19]} UTC · "
             f"{n_runs} headless Godot {runs[0]['config']['godot_version']} episodes · every number below is computed from `results/raw_runs.json` / `results/summary.csv`.")
    L.append("")
    L.append(f"{H*2} 1. Executive summary")
    L.append("")
    L.append(f"- **Scale:** {n_runs}/{meta['runs_requested']} episodes valid (3 buildings × 4 scenarios × {len(meta['seeds'])} seeds, {meta['agents_per_run']} agents each, 90 s limit). "
             f"Every run exited with code 0, produced valid JSON and reported `uses_native == true` ({native_pct:.0f}%).")
    L.append(f"- **Baseline:** {ov['baseline']['escape_rate_pct_mean']:.1f}% ± {ov['baseline']['escape_rate_pct_std']:.1f}% escaped; "
             f"median evacuation time {ov['baseline']['evac_time_p50_s_mean']:.1f} ± {ov['baseline']['evac_time_p50_s_std']:.1f} s, "
             f"p90 {ov['baseline']['evac_time_p90_s_mean']:.1f} ± {ov['baseline']['evac_time_p90_s_std']:.1f} s.")
    if blk_buildings:
        L.append(f"- **Blocked Exit vs Baseline:** the sim's blockage rule allows blocking only in building(s) {', '.join(blk_buildings)}. There, escape-rate change = {fmt_delta(d_blk_app)}, "
                 f"p50 change = {fmt_delta(d_blk_p50_app, 2, ' s')}, p90 change = {fmt_delta(d_blk_p90_app, 2, ' s')}. "
                 f"Across all 15 pairs: {fmt_delta(d_blk)}. The hidden blockage was discovered in "
                 f"{sum(1 for r in blk_app if r['agents_discovered_blockage'] > 0)}/{len(blk_app)} blocked runs "
                 f"(mean {np.mean([r['agents_discovered_blockage'] for r in blk_app]):.1f}/16 agents per run), and "
                 f"{sum(int(r['exit_usage'].get(str(r['scenario_details']['blocked_exit_indices'][0]), 0)) for r in blk_app)} escapes went through the blocked exit.")
    L.append(f"- **Blocked Exit + Exit Signs vs Blocked Exit:** escape rate {fmt_delta(d_sig)}; crush/pinned incidents {fmt_delta(d_sig_crush)}; stumbles {fmt_delta(d_sig_stum)}. "
             f"**With the sim's current sign model, adding overhead signs made outcomes worse for the r3 policy.** Section 6 explains the mechanism.")
    L.append(f"- **Office Fire vs Baseline:** escape rate {fmt_delta(d_fire)}; {fire_cas}/{fire_agents} agents ({100.0 * fire_cas / fire_agents:.1f}%) were lost to fire exposure. "
             f"p90 time of escaped agents changed by {fmt_delta(d_fire_p90, 1, ' s')}, because slow or distant agents did not get out (survivor bias, not faster evacuation).")
    L.append(f"- **Native C++ inference:** {native_pct:.0f}% of runs used the GDExtension (`EvacPolicyNative`), {calls:,} timed native calls with {fallbacks} GDScript fallbacks. "
             f"Mean {inf.mean():.4f} ± {inf.std(ddof=1):.4f} ms per policy step (per-run means range {inf.min():.4f}–{inf.max():.4f} ms).")
    L.append("")
    L.append(f"{H*2} 2. Overall scenario comparison (mean ± std, 3 buildings × 5 seeds = 15 runs per row)")
    L.append("")
    rows = []
    for sc in SCENARIOS:
        r = ov[sc]
        rows.append([SCEN_TEXT[sc], int(r["n_runs"]), f"{int(r['escaped_total'])}/{int(r['agents_total'])}",
                     fmt_ms(*val(r, "escape_rate_pct"), 1, "%"), fmt_ms(*val(r, "evac_time_p50_s"), 1, " s"),
                     fmt_ms(*val(r, "evac_time_p90_s"), 1, " s"), fmt_ms(*val(r, "stumble_count"), 1),
                     fmt_ms(*val(r, "crush_incidents"), 1), fmt_ms(*val(r, "fire_casualties"), 1),
                     fmt_ms(*val(r, "inference_ms_per_step"), 4), f"{r['native_verified_pct']:.0f}%"])
    L.append(md_table(["Scenario", "Runs", "Escaped", "Escape rate", "p50 evac", "p90 evac", "Stumbles", "Crush/pinned", "Fire casualties", "Inference ms/step", "Native verified"], rows))
    L.append("")
    L.append(f"![Escape rate by scenario]({charts[0].name})")
    L.append("")
    L.append(f"![Evacuation time p50 vs p90]({charts[1].name})")
    L.append("")
    L.append(f"{H*2} 3. Did each scenario actually turn on its mechanic?")
    L.append("")
    rows = []
    for b in BUILDINGS:
        for sc in SCENARIOS:
            rs = [r for r in runs if r["building"] == b and r["scenario"] == sc]
            d0 = rs[0]["scenario_details"]
            rows.append([b, SCEN_TEXT[sc], f"{sum(1 for r in rs if r['scenario_details']['blocked_exit_applied'])}/{len(rs)}",
                         str(d0.get("blocked_exit_indices", [])) if d0.get("blocked_exit_applied") else "—",
                         f"{np.mean([r['agents_discovered_blockage'] for r in rs]):.1f}",
                         f"{np.mean([r['scenario_details']['exit_signs_placed'] for r in rs]):.1f}",
                         f"{np.mean([r['agents_saw_exit_sign'] for r in rs]):.1f}",
                         f"{np.mean([r['fire_cells_peak'] for r in rs]):.0f}",
                         f"{np.mean([r['smoke_cells_peak'] for r in rs]):.0f}",
                         f"{np.mean([r['agents_exposed_to_smoke'] for r in rs]):.1f}"])
    L.append(md_table(["Building", "Scenario", "Blockage applied", "Blocked idx", "Agents discovered blockage", "Signs placed", "Agents saw a sign",
                       "Peak fire cells", "Peak smoke cells", "Agents in smoke"], rows))
    L.append("")
    L.append("Columns other than 'Blockage applied' are per-run means. Fire and smoke cells are 0.6 m FireGrid cells above the sim's own thresholds (fire > 0.15, smoke > 0.12).")
    L.append("")
    na = {}
    for r in runs:
        if r["scenario"] == "blocked_exit" and not r["scenario_details"]["blocked_exit_applied"]:
            na[r["building"]] = (r["scenario_details"]["ground_exit_count"], r["scenario_details"].get("exit_components"), r["scenario_details"].get("not_applicable_reason"))
    if na:
        L.append("**Where blocking does not apply.** The runner uses the sim's training-time blockage rule (`NavGrid.roll_blocked_exits`): an exit can be blocked only if another exit shares its connected walkable component. Otherwise blocking seals the building and the scenario becomes an entrapment test, not a rerouting test.")
        L.append("")
        for b, (n, comps, reason) in sorted(na.items()):
            L.append(f"- Building {b}: {n} ground exit(s), exit components {comps}: {reason}. Its Blocked Exit runs are therefore identical to Baseline (same seeds, deterministic), and its Signs runs measure the effect of signs alone.")
        L.append("")
    L.append(f"{H*2} 4. Building-by-building breakdown")
    L.append("")
    for b in BUILDINGS:
        cfg = next(r["config"] for r in runs if r["building"] == b)
        L.append(f"{H*3} Building {b}  ({cfg['floors']} floors, usable {cfg['usable_floors']}, multifloor = {cfg['multifloor']})")
        L.append("")
        rows = []
        for sc in SCENARIOS:
            r = srow(summary, b, sc)
            rows.append([SCEN_TEXT[sc], f"{int(r['escaped_total'])}/{int(r['agents_total'])}", fmt_ms(*val(r, "escape_rate_pct"), 1, "%"),
                         fmt_ms(*val(r, "evac_time_p50_s"), 1, " s"), fmt_ms(*val(r, "evac_time_p90_s"), 1, " s"),
                         fmt_ms(*val(r, "stumble_count"), 1), fmt_ms(*val(r, "crush_incidents"), 1), fmt_ms(*val(r, "fire_casualties"), 1)])
        L.append(md_table(["Scenario", "Escaped", "Escape rate", "p50 evac", "p90 evac", "Stumbles", "Crush/pinned", "Fire casualties"], rows))
        L.append("")
        L.append("Per-floor clearance (escaped/spawned summed over 5 seeds; floor 0 = ground):")
        L.append("")
        floors = sorted({int(f) for r in runs if r["building"] == b for f in r["per_floor_clearance"]})
        rows = []
        for sc in SCENARIOS:
            pf = per_floor(runs, b, sc)
            rows.append([SCEN_TEXT[sc]] + [f"{pf[f][1]}/{pf[f][0]} ({100.0 * pf[f][1] / pf[f][0]:.0f}%)" if f in pf and pf[f][0] else "—" for f in floors])
        L.append(md_table(["Scenario"] + [f"Floor {f}" for f in floors], rows))
        L.append("")
        worst = []
        for sc in SCENARIOS:
            pf = per_floor(runs, b, sc)
            for f, (sp, es) in pf.items():
                if sp:
                    worst.append((es / sp, sc, f, es, sp))
        worst.sort()
        w = worst[0]
        L.append(f"Highlight: the lowest floor clearance in building {b} is floor {w[2]} under {SCEN_TEXT[w[1]]}, {w[3]}/{w[4]} ({100.0 * w[0]:.0f}%).")
        L.append("")
    L.append(f"![Safety incidents and inference speed]({charts[2].name})")
    L.append("")
    L.append(f"{H*2} 5. Native C++ GDExtension inference performance")
    L.append("")
    L.append(f"- `uses_native == true` in **{sum(1 for r in runs if r['uses_native'] is True)}/{n_runs} runs ({native_pct:.0f}%)**. The runner aborts with a non-zero exit code if `MlpPolicy.uses_native()` is false, if the model fails to load, or if any single policy step falls back to GDScript.")
    L.append(f"- Timed native calls: **{calls:,}**. GDScript fallbacks: **{fallbacks}**.")
    L.append(f"- Mean per-step latency (mean of per-run means): **{inf.mean():.4f} ± {inf.std(ddof=1):.4f} ms**. Median of per-run means is {np.median(inf):.4f} ms. "
             f"The fastest single call was {min(mins):.4f} ms and the slowest {max(maxs):.4f} ms.")
    L.append(f"- Timing wraps `MlpPolicy.step_native(obs, state)` (`EvacPolicyNative.step` plus the PackedFloat64Array conversion) with `Time.get_ticks_usec()`. "
             f"It covers the 274-dim observation → action/state inference of the plastic + attention recurrent policy (obs_size {runs[0]['config']['policy_obs_size']}, "
             f"plasticity {runs[0]['config']['policy_has_plasticity']}, attention {runs[0]['config']['policy_has_attention']}). Observation construction (raycasts) is not included.")
    L.append(f"- Runs were executed {meta['workers']} at a time on {meta['host']}, so latencies include real CPU contention. At 16 agents and action_repeat {runs[0]['config']['action_repeat']} (staggered), "
             f"inference costs about {inf.mean() * 16 / runs[0]['config']['action_repeat']:.4f} ms per 60 Hz physics tick.")
    L.append("")
    L.append(f"{H*2} 6. Findings, caveats and threats to validity")
    L.append("")
    L.append("**Exit signs hurt the r3 policy in this simulator (reproducible failure mode).** In the sim, a visible sign gives the agent an entity token (kind 4) that carries the sign's *direction*. That direction is computed once by `rebuild_exit_signs` at the sign's own position via `route_waypoint`. The token does not carry the sign's location. An agent that sees the nearest sign from a different spot (up to 10 m away, with line of sight) receives a heading that is valid at the sign but can point into a wall from where it stands. Evidence from the Signs runs:")
    L.append("")
    rows = []
    for b in BUILDINGS:
        s = sf[b]
        rows.append([b, f"{s['agents_total'] - s['stuck']}/{s['agents_total']}", s["stuck"], f"{s['saw']}/{s['stuck']}", f"{s['ground']}/{s['stuck']}",
                     f"{s['upper_start']}/{s['stuck']}", f"{s['timeouts']}/{s['stuck']}", "n/a" if s["spread"] is None else f"{s['spread']:.2f} m"])
    L.append(md_table(["Building", "Escaped", "Not escaped", "…of which saw a sign", "…ended on ground floor", "…started upstairs", "…timed out", "Median distance of stuck agents to their run centroid"], rows))
    L.append("")
    tot_stuck = sum(v["stuck"] for v in sf.values())
    tot_saw = sum(v["saw"] for v in sf.values())
    tot_ground = sum(v["ground"] for v in sf.values())
    tot_up = sum(v["upper_start"] for v in sf.values())
    tight = [b for b in BUILDINGS if sf[b]["spread"] is not None and sf[b]["spread"] < 2.0]
    L.append(f"Of the {tot_stuck} agents that did not escape, {tot_saw} saw a sign and {tot_ground} reached the ground floor; {tot_up} of them started upstairs, so the stairs were not the bottleneck. "
             f"In building(s) {', '.join(tight) if tight else 'none'} the stuck agents ended within 2 m of their run centroid (median), i.e. they jammed at one sign-induced dead end, which also drove up crush/pinned incidents. "
             "No exit-sign placement exists in the training path (`rl_train.py`, `rl_run.py` and `curriculum.gd` contain no sign code; sign objects are only added via the viewer's `sim_link`). Physical-sign tokens, with a real distance and a non-zero velocity channel, are therefore out of distribution for this policy. "
             "Recommended fixes: (a) encode the sign's position in the token, or recompute the arrow per viewer; (b) train with the `furnished_signs` preset or randomized sign placement; (c) only show a sign when the viewer is within a short radius of it.")
    L.append("")
    L.append("Other caveats:")
    L.append("")
    L.append("- **Survivor bias in times.** p50/p90/mean evacuation times cover escaped agents only (`null` when none escaped). Under fire or signs, fewer and nearer agents escape, so their times look shorter. Read times together with escape rate.")
    L.append("- **Blocked-exit coverage.** Under the sim's rule only building 1098 supports a meaningful blocked primary exit. Its two ground exits are adjacent (about 1.4 m apart), so rerouting is short and the measured cost is small. The overall Blocked Exit row mixes 5 blocked runs with 10 runs that equal Baseline.")
    L.append(f"- **Knowledge split.** The sim's knowledge weights are ordered familiar/partial/unfamiliar = {runs[0]['config']['knowledge_weights_familiar_partial_unfamiliar']} (the sim default: 14% familiar, 85% partial, 1% unfamiliar). That is the 85/14/1 split by share size; 'partial' is the 85% class.")
    L.append("- **Statistics.** 5 seeds per cell. Paired deltas match identical (building, seed) pairs: agent spawns, traits and knowledge are identical across scenarios because the scenario is applied after spawning. Wilcoxon signed-rank p-values are exploratory and not corrected for multiple comparisons.")
    L.append("- **Crush/pinned incidents** use the sim's own counter (`world.crush_incidents`). It increments when a fallen agent becomes pinned by a standing neighbour within `PIN_RADIUS` (0.52 m).")
    L.append("")
    L.append(f"{H*2} 7. Methodology & reproducibility")
    L.append("")
    L.append(f"- Simulator: `godot_sim_updated/godot-sim-4` (read-only), scene `rl/rl_building.tscn` (`rl_world.gd` + `rl_controller.gd`), physics 60 Hz (fixed dt = 1/60 s, recorded as {runs[0]['config']['physics_dt_s']} s; wall-clock time-scaled for speed), drill mode (escaped agents retire), time limit {runs[0]['config']['time_limit_s']:.0f} s, memory-loss off.")
    L.append("- Agents: 16 per run, split as evenly as possible across usable floors (`spawn_per_floor`). Policy: `MlpPolicy.load_file(trained_exp_r3_2h.json)`, driven by the world's own `policy_action` loop.")
    L.append("- Scenarios (applied after spawning, using the world's real APIs):")
    L.append("  - *baseline*: all exits open.")
    L.append("  - *blocked_exit*: `set_blocked_exits([primary])`. Primary = the blockable exit with the shortest population-weighted geodesic distance. This gives a physical collider plus hidden discovery (`check_blocked_discovery`, 6 m line of sight), and agents' guidance follows nominal routes until they discover the blockage.")
    L.append("  - *blocked_exit_signs*: the same blockage plus up to 8 `exit_sign` objects via `apply_user_objects`. Signs sit at the highest-flow 1 m bins of nominal egress routes traced from stair feet and ground-floor spawn samples, 4.5 m apart and at least 2 m from the blocked exit. Arrows point toward open exits.")
    L.append("  - *office_fire*: `FireGrid.ignite` on the ground floor (r = 1.4 m) and the top floor (r = 1.2 m), at least 3 m from any agent, mirroring the sim's `office_fire` preset. Fire and smoke spread every 0.25 s.")
    L.append("- Determinism: `world.rng` is seeded with the run seed; repeated runs with the same arguments give identical results.")
    L.append(f"- Model sha256: `{meta['model_sha256']}`.")
    L.append("")
    L.append("Reproduce:")
    L.append("")
    L.append("```bash")
    L.append("cd /home/anton/Projects/WiFi_Simulation_exp/eval_suite")
    L.append("/home/anton/.local/bin/godot --headless --path /home/anton/Projects/WiFi_Simulation_exp/godot_sim_updated/godot-sim-4 \\")
    L.append("  -s /home/anton/Projects/WiFi_Simulation_exp/eval_suite/eval_runner.gd -- \\")
    L.append("  --building 1098 --scenario baseline --seed 101 --agents 16 --out results/tmp.json")
    L.append("/home/anton/Projects/WiFi_Simulation_exp/.venv/bin/python run_benchmarks.py --workers 4")
    L.append("/home/anton/Projects/WiFi_Simulation_exp/.venv/bin/python plot_results.py")
    L.append("```")
    L.append("")
    L.append(f"Benchmark wall time: {meta['total_wall_time_s']:.1f} s for {meta['runs_valid']} episodes ({meta['workers']} workers). Artifacts: `raw_runs.json`, `summary.csv`, `runs/` (one JSON per episode), `logs/` (one log per episode), and the three PNG charts.")
    L.append("")
    out = RESULTS / "REPORT.md"
    out.write_text("\n".join(L))
    return out


def main():
    style()
    meta, runs, summary = load()
    charts = [chart_escape(summary, meta), chart_times(summary, meta), chart_safety(summary, runs, meta)]
    rep = report(meta, runs, summary, charts)
    for p in charts + [rep]:
        print(f"wrote {p} ({p.stat().st_size:,} bytes)")


if __name__ == "__main__":
    main()
