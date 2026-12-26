# Quantitative A/B Safety Benchmark — 3D RL Multi-Floor Evacuation Simulator

NOIT 2026 · Round 3 policy `trained_exp_r3_2h.json` · generated 2026-12-24T21:38:11 UTC · 60 headless Godot 4.7.2-stable (official) episodes · every number below is computed from `results/raw_runs.json` / `results/summary.csv`.

## 1. Executive summary

- **Scale:** 60/60 episodes valid (3 buildings × 4 scenarios × 5 seeds, 16 agents each, 90 s limit). Every run exited with code 0, produced valid JSON and reported `uses_native == true` (100%).
- **Baseline:** 100.0% ± 0.0% escaped; median evacuation time 29.3 ± 5.2 s, p90 51.5 ± 7.3 s.
- **Blocked Exit vs Baseline:** the sim's blockage rule allows blocking only in building(s) 1098. There, escape-rate change = +0.0 (± 0.0, n = 5 pairs, Wilcoxon p = n/a (all differences zero)), p50 change = +0.99 s (± 2.79, n = 5 pairs, Wilcoxon p = 0.8125), p90 change = -1.95 s (± 3.36, n = 5 pairs, Wilcoxon p = 0.3125). Across all 15 pairs: +0.0 (± 0.0, n = 15 pairs, Wilcoxon p = n/a (all differences zero)). The hidden blockage was discovered in 5/5 blocked runs (mean 16.0/16 agents per run), and 0 escapes went through the blocked exit.
- **Blocked Exit + Exit Signs vs Blocked Exit:** escape rate -46.2 (± 28.8, n = 15 pairs, Wilcoxon p = 0.0010); crush/pinned incidents +39.7 (± 33.7, n = 15 pairs, Wilcoxon p = 0.0024); stumbles +8.0 (± 7.8, n = 15 pairs, Wilcoxon p = 0.0045). **With the sim's current sign model, adding overhead signs made outcomes worse for the r3 policy.** Section 6 explains the mechanism.
- **Office Fire vs Baseline:** escape rate -23.8 (± 25.9, n = 15 pairs, Wilcoxon p = 0.0076); 57/240 agents (23.8%) were lost to fire exposure. p90 time of escaped agents changed by -13.1 s (± 14.1, n = 15 pairs, Wilcoxon p = 0.0043), because slow or distant agents did not get out (survivor bias, not faster evacuation).
- **Native C++ inference:** 100% of runs used the GDExtension (`EvacPolicyNative`), 261,408 timed native calls with 0 GDScript fallbacks. Mean 0.0749 ± 0.0018 ms per policy step (per-run means range 0.0689–0.0790 ms).

## 2. Overall scenario comparison (mean ± std, 3 buildings × 5 seeds = 15 runs per row)

| Scenario | Runs | Escaped | Escape rate | p50 evac | p90 evac | Stumbles | Crush/pinned | Fire casualties | Inference ms/step | Native verified |
|---|---|---|---|---|---|---|---|---|---|---|
| Baseline | 15 | 240/240 | 100.0 ± 0.0% | 29.3 ± 5.2 s | 51.5 ± 7.3 s | 8.0 ± 2.8 | 9.1 ± 3.9 | 0.0 ± 0.0 | 0.0757 ± 0.0014 | 100% |
| Blocked Exit | 15 | 240/240 | 100.0 ± 0.0% | 29.6 ± 5.2 s | 50.9 ± 6.4 s | 7.4 ± 2.8 | 8.5 ± 4.6 | 0.0 ± 0.0 | 0.0745 ± 0.0006 | 100% |
| Blocked Exit + Exit Signs | 15 | 129/240 | 53.8 ± 28.8% | 28.4 ± 13.1 s | 57.4 ± 12.2 s | 15.4 ± 7.0 | 48.3 ± 34.5 | 0.0 ± 0.0 | 0.0753 ± 0.0011 | 100% |
| Office Fire | 15 | 183/240 | 76.2 ± 25.9% | 20.7 ± 8.4 s | 38.5 ± 14.7 s | 7.6 ± 3.4 | 8.0 ± 4.1 | 3.8 ± 4.1 | 0.0742 ± 0.0028 | 100% |

![Escape rate by scenario](escape_rate_by_scenario.png)

![Evacuation time p50 vs p90](evacuation_time_p50_p90.png)

## 3. Did each scenario actually turn on its mechanic?

| Building | Scenario | Blockage applied | Blocked idx | Agents discovered blockage | Signs placed | Agents saw a sign | Peak fire cells | Peak smoke cells | Agents in smoke |
|---|---|---|---|---|---|---|---|---|---|
| 1098 | Baseline | 0/5 | — | 0.0 | 0.0 | 0.0 | 0 | 0 | 0.0 |
| 1098 | Blocked Exit | 5/5 | [1] | 16.0 | 0.0 | 0.0 | 0 | 0 | 0.0 |
| 1098 | Blocked Exit + Exit Signs | 5/5 | [1] | 15.4 | 4.2 | 16.0 | 0 | 0 | 0.0 |
| 1098 | Office Fire | 0/5 | — | 0.0 | 0.0 | 0.0 | 572 | 584 | 5.8 |
| 2143 | Baseline | 0/5 | — | 0.0 | 0.0 | 0.0 | 0 | 0 | 0.0 |
| 2143 | Blocked Exit | 0/5 | — | 0.0 | 0.0 | 0.0 | 0 | 0 | 0.0 |
| 2143 | Blocked Exit + Exit Signs | 0/5 | — | 0.0 | 5.0 | 16.0 | 0 | 0 | 0.0 |
| 2143 | Office Fire | 0/5 | — | 0.0 | 0.0 | 0.0 | 294 | 301 | 9.2 |
| 6602 | Baseline | 0/5 | — | 0.0 | 0.0 | 0.0 | 0 | 0 | 0.0 |
| 6602 | Blocked Exit | 0/5 | — | 0.0 | 0.0 | 0.0 | 0 | 0 | 0.0 |
| 6602 | Blocked Exit + Exit Signs | 0/5 | — | 0.0 | 4.4 | 15.8 | 0 | 0 | 0.0 |
| 6602 | Office Fire | 0/5 | — | 0.0 | 0.0 | 0.0 | 330 | 340 | 4.0 |

Columns other than 'Blockage applied' are per-run means. Fire and smoke cells are 0.6 m FireGrid cells above the sim's own thresholds (fire > 0.15, smoke > 0.12).

**Where blocking does not apply.** The runner uses the sim's training-time blockage rule (`NavGrid.roll_blocked_exits`): an exit can be blocked only if another exit shares its connected walkable component. Otherwise blocking seals the building and the scenario becomes an entrapment test, not a rerouting test.

- Building 2143: 1 ground exit(s), exit components [0]: single ground exit: sim keeps at least one exit open. Its Blocked Exit runs are therefore identical to Baseline (same seeds, deterministic), and its Signs runs measure the effect of signs alone.
- Building 6602: 2 ground exit(s), exit components [0, 1]: no blockable exit: no other exit shares a connected component with any exit, blocking would seal the building. Its Blocked Exit runs are therefore identical to Baseline (same seeds, deterministic), and its Signs runs measure the effect of signs alone.

## 4. Building-by-building breakdown

### Building 1098  (4 floors, usable [0, 1, 2, 3], multifloor = True)

| Scenario | Escaped | Escape rate | p50 evac | p90 evac | Stumbles | Crush/pinned | Fire casualties |
|---|---|---|---|---|---|---|---|
| Baseline | 80/80 | 100.0 ± 0.0% | 32.3 ± 3.3 s | 56.4 ± 5.9 s | 10.4 ± 1.7 | 10.4 ± 3.6 | 0.0 ± 0.0 |
| Blocked Exit | 80/80 | 100.0 ± 0.0% | 33.3 ± 1.2 s | 54.4 ± 3.8 s | 8.6 ± 3.3 | 8.8 ± 6.1 | 0.0 ± 0.0 |
| Blocked Exit + Exit Signs | 72/80 | 90.0 ± 7.1% | 34.6 ± 3.8 s | 57.6 ± 7.1 s | 8.0 ± 2.4 | 9.2 ± 4.9 | 0.0 ± 0.0 |
| Office Fire | 68/80 | 85.0 ± 18.0% | 28.7 ± 2.9 s | 46.7 ± 10.0 s | 9.8 ± 4.1 | 8.6 ± 5.2 | 2.4 ± 2.9 |

Per-floor clearance (escaped/spawned summed over 5 seeds; floor 0 = ground):

| Scenario | Floor 0 | Floor 1 | Floor 2 | Floor 3 |
|---|---|---|---|---|
| Baseline | 20/20 (100%) | 20/20 (100%) | 20/20 (100%) | 20/20 (100%) |
| Blocked Exit | 20/20 (100%) | 20/20 (100%) | 20/20 (100%) | 20/20 (100%) |
| Blocked Exit + Exit Signs | 18/20 (90%) | 17/20 (85%) | 19/20 (95%) | 18/20 (90%) |
| Office Fire | 20/20 (100%) | 19/20 (95%) | 18/20 (90%) | 11/20 (55%) |

Highlight: the lowest floor clearance in building 1098 is floor 3 under Office Fire, 11/20 (55%).

### Building 2143  (3 floors, usable [0, 1, 2], multifloor = True)

| Scenario | Escaped | Escape rate | p50 evac | p90 evac | Stumbles | Crush/pinned | Fire casualties |
|---|---|---|---|---|---|---|---|
| Baseline | 80/80 | 100.0 ± 0.0% | 32.7 ± 1.8 s | 53.5 ± 5.9 s | 7.0 ± 2.9 | 9.8 ± 5.2 | 0.0 ± 0.0 |
| Blocked Exit | 80/80 | 100.0 ± 0.0% | 32.7 ± 1.8 s | 53.5 ± 5.9 s | 7.0 ± 2.9 | 9.8 ± 5.2 | 0.0 ± 0.0 |
| Blocked Exit + Exit Signs | 29/80 | 36.2 ± 9.3% | 17.4 ± 10.5 s | 52.7 ± 16.5 s | 19.0 ± 1.9 | 79.6 ± 18.7 | 0.0 ± 0.0 |
| Office Fire | 45/80 | 56.2 ± 25.8% | 15.9 ± 8.5 s | 30.2 ± 13.6 s | 6.8 ± 2.6 | 9.4 ± 4.4 | 7.0 ± 4.1 |

Per-floor clearance (escaped/spawned summed over 5 seeds; floor 0 = ground):

| Scenario | Floor 0 | Floor 1 | Floor 2 |
|---|---|---|---|
| Baseline | 30/30 (100%) | 25/25 (100%) | 25/25 (100%) |
| Blocked Exit | 30/30 (100%) | 25/25 (100%) | 25/25 (100%) |
| Blocked Exit + Exit Signs | 22/30 (73%) | 4/25 (16%) | 3/25 (12%) |
| Office Fire | 30/30 (100%) | 10/25 (40%) | 5/25 (20%) |

Highlight: the lowest floor clearance in building 2143 is floor 2 under Blocked Exit + Exit Signs, 3/25 (12%).

### Building 6602  (3 floors, usable [0, 1, 2], multifloor = True)

| Scenario | Escaped | Escape rate | p50 evac | p90 evac | Stumbles | Crush/pinned | Fire casualties |
|---|---|---|---|---|---|---|---|
| Baseline | 80/80 | 100.0 ± 0.0% | 23.0 ± 2.6 s | 44.7 ± 4.8 s | 6.6 ± 2.3 | 7.0 ± 2.4 | 0.0 ± 0.0 |
| Blocked Exit | 80/80 | 100.0 ± 0.0% | 23.0 ± 2.6 s | 44.7 ± 4.8 s | 6.6 ± 2.3 | 7.0 ± 2.4 | 0.0 ± 0.0 |
| Blocked Exit + Exit Signs | 28/80 | 35.0 ± 17.5% | 33.2 ± 15.7 s | 61.9 ± 12.0 s | 19.2 ± 7.6 | 56.0 ± 24.1 | 0.0 ± 0.0 |
| Office Fire | 70/80 | 87.5 ± 24.6% | 17.5 ± 6.7 s | 38.6 ± 17.3 s | 6.2 ± 2.9 | 6.0 ± 2.1 | 2.0 ± 3.9 |

Per-floor clearance (escaped/spawned summed over 5 seeds; floor 0 = ground):

| Scenario | Floor 0 | Floor 1 | Floor 2 |
|---|---|---|---|
| Baseline | 30/30 (100%) | 25/25 (100%) | 25/25 (100%) |
| Blocked Exit | 30/30 (100%) | 25/25 (100%) | 25/25 (100%) |
| Blocked Exit + Exit Signs | 12/30 (40%) | 10/25 (40%) | 6/25 (24%) |
| Office Fire | 30/30 (100%) | 21/25 (84%) | 19/25 (76%) |

Highlight: the lowest floor clearance in building 6602 is floor 2 under Blocked Exit + Exit Signs, 6/25 (24%).

![Safety incidents and inference speed](safety_incidents_and_speed.png)

## 5. Native C++ GDExtension inference performance

- `uses_native == true` in **60/60 runs (100%)**. The runner aborts with a non-zero exit code if `MlpPolicy.uses_native()` is false, if the model fails to load, or if any single policy step falls back to GDScript.
- Timed native calls: **261,408**. GDScript fallbacks: **0**.
- Mean per-step latency (mean of per-run means): **0.0749 ± 0.0018 ms**. Median of per-run means is 0.0749 ms. The fastest single call was 0.0620 ms and the slowest 1.1940 ms.
- Timing wraps `MlpPolicy.step_native(obs, state)` (`EvacPolicyNative.step` plus the PackedFloat64Array conversion) with `Time.get_ticks_usec()`. It covers the 274-dim observation → action/state inference of the plastic + attention recurrent policy (obs_size 274, plasticity True, attention True). Observation construction (raycasts) is not included.
- Runs were executed 4 at a time on SIGMABEAST987, so latencies include real CPU contention. At 16 agents and action_repeat 8 (staggered), inference costs about 0.1499 ms per 60 Hz physics tick.

## 6. Findings, caveats and threats to validity

**Exit signs hurt the r3 policy in this simulator (reproducible failure mode).** In the sim, a visible sign gives the agent an entity token (kind 4) that carries the sign's *direction*. That direction is computed once by `rebuild_exit_signs` at the sign's own position via `route_waypoint`. The token does not carry the sign's location. An agent that sees the nearest sign from a different spot (up to 10 m away, with line of sight) receives a heading that is valid at the sign but can point into a wall from where it stands. Evidence from the Signs runs:

| Building | Escaped | Not escaped | …of which saw a sign | …ended on ground floor | …started upstairs | …timed out | Median distance of stuck agents to their run centroid |
|---|---|---|---|---|---|---|---|
| 1098 | 72/80 | 8 | 8/8 | 8/8 | 6/8 | 8/8 | 3.28 m |
| 2143 | 29/80 | 51 | 51/51 | 51/51 | 43/51 | 51/51 | 0.34 m |
| 6602 | 28/80 | 52 | 52/52 | 52/52 | 34/52 | 52/52 | 1.87 m |

Of the 111 agents that did not escape, 111 saw a sign and 111 reached the ground floor; 83 of them started upstairs, so the stairs were not the bottleneck. In building(s) 2143, 6602 the stuck agents ended within 2 m of their run centroid (median), i.e. they jammed at one sign-induced dead end, which also drove up crush/pinned incidents. No exit-sign placement exists in the training path (`rl_train.py`, `rl_run.py` and `curriculum.gd` contain no sign code; sign objects are only added via the viewer's `sim_link`). Physical-sign tokens, with a real distance and a non-zero velocity channel, are therefore out of distribution for this policy. Recommended fixes: (a) encode the sign's position in the token, or recompute the arrow per viewer; (b) train with the `furnished_signs` preset or randomized sign placement; (c) only show a sign when the viewer is within a short radius of it.

Other caveats:

- **Survivor bias in times.** p50/p90/mean evacuation times cover escaped agents only (`null` when none escaped). Under fire or signs, fewer and nearer agents escape, so their times look shorter. Read times together with escape rate.
- **Blocked-exit coverage.** Under the sim's rule only building 1098 supports a meaningful blocked primary exit. Its two ground exits are adjacent (about 1.4 m apart), so rerouting is short and the measured cost is small. The overall Blocked Exit row mixes 5 blocked runs with 10 runs that equal Baseline.
- **Knowledge split.** The sim's knowledge weights are ordered familiar/partial/unfamiliar = [0.14, 0.85, 0.01] (the sim default: 14% familiar, 85% partial, 1% unfamiliar). That is the 85/14/1 split by share size; 'partial' is the 85% class.
- **Statistics.** 5 seeds per cell. Paired deltas match identical (building, seed) pairs: agent spawns, traits and knowledge are identical across scenarios because the scenario is applied after spawning. Wilcoxon signed-rank p-values are exploratory and not corrected for multiple comparisons.
- **Crush/pinned incidents** use the sim's own counter (`world.crush_incidents`). It increments when a fallen agent becomes pinned by a standing neighbour within `PIN_RADIUS` (0.52 m).

## 7. Methodology & reproducibility

- Simulator: `godot_sim_updated/godot-sim-4` (read-only), scene `rl/rl_building.tscn` (`rl_world.gd` + `rl_controller.gd`), physics 60 Hz (fixed dt = 1/60 s, recorded as 0.017 s; wall-clock time-scaled for speed), drill mode (escaped agents retire), time limit 90 s, memory-loss off.
- Agents: 16 per run, split as evenly as possible across usable floors (`spawn_per_floor`). Policy: `MlpPolicy.load_file(trained_exp_r3_2h.json)`, driven by the world's own `policy_action` loop.
- Scenarios (applied after spawning, using the world's real APIs):
  - *baseline*: all exits open.
  - *blocked_exit*: `set_blocked_exits([primary])`. Primary = the blockable exit with the shortest population-weighted geodesic distance. This gives a physical collider plus hidden discovery (`check_blocked_discovery`, 6 m line of sight), and agents' guidance follows nominal routes until they discover the blockage.
  - *blocked_exit_signs*: the same blockage plus up to 8 `exit_sign` objects via `apply_user_objects`. Signs sit at the highest-flow 1 m bins of nominal egress routes traced from stair feet and ground-floor spawn samples, 4.5 m apart and at least 2 m from the blocked exit. Arrows point toward open exits.
  - *office_fire*: `FireGrid.ignite` on the ground floor (r = 1.4 m) and the top floor (r = 1.2 m), at least 3 m from any agent, mirroring the sim's `office_fire` preset. Fire and smoke spread every 0.25 s.
- Determinism: `world.rng` is seeded with the run seed; repeated runs with the same arguments give identical results.
- Model sha256: `7303be43a70b3a487dd283bf440a93e8805718f727955201522e68722de2f3b5`.

Reproduce:

```bash
cd /home/anton/Projects/WiFi_Simulation_exp/eval_suite
/home/anton/.local/bin/godot --headless --path /home/anton/Projects/WiFi_Simulation_exp/godot_sim_updated/godot-sim-4 \
  -s /home/anton/Projects/WiFi_Simulation_exp/eval_suite/eval_runner.gd -- \
  --building 1098 --scenario baseline --seed 101 --agents 16 --out results/tmp.json
/home/anton/Projects/WiFi_Simulation_exp/.venv/bin/python run_benchmarks.py --workers 4
/home/anton/Projects/WiFi_Simulation_exp/.venv/bin/python plot_results.py
```

Benchmark wall time: 108.8 s for 60 episodes (4 workers). Artifacts: `raw_runs.json`, `summary.csv`, `runs/` (one JSON per episode), `logs/` (one log per episode), and the three PNG charts.
