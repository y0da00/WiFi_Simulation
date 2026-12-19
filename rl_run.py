import argparse
import json
import os

import numpy as np
import torch
from godot_rl.core.godot_env import GodotEnv

from rl_arch import HIDDEN, EvacActorCritic, load_actor_json
from rl_train import EvacVecEnv, godot_building, godot_text, is_legacy, load_checkpoint, obs_to_tensors

HERE = os.path.dirname(os.path.abspath(__file__))
ENV_PATH = os.path.join(HERE, "godot_env.x86_64")
DESKTOP = os.path.expanduser("~/Desktop")
DEFAULT_MODEL = os.path.join(DESKTOP, "trained_agent_v5.pt")
RESULTS_PATH = os.path.join(DESKTOP, "evac_drill_results.json")
MAX_AGENTS = 64
KNOWLEDGE = ("familiar", "partial", "unfamiliar")
SPEEDS = ("normal", "slow")
GROUP_FIELDS = ("count", "evacuated", "evacuated_pct", "stumbles", "mean_time_s", "median_time_s", "max_time_s")
FLOOR_FIELDS = (
    "spawned", "evacuated", "remaining", "evacuated_pct", "stumbles", "mean_time_s",
    "median_time_s", "max_time_s", "last_out_s", "floors_descended",
)

args = None


def num(value, default=0.0):
    try:
        return float(value)
    except (TypeError, ValueError):
        return default


def empty_group():
    return {field: 0.0 for field in GROUP_FIELDS}


def normalize(report):
    report = dict(report or {})
    ind = dict(report.get("individual_s") or {})
    knowledge = {}
    for name in KNOWLEDGE:
        group = dict((report.get("by_knowledge") or {}).get(name) or {})
        knowledge[name] = {field: num(group.get(field)) for field in GROUP_FIELDS}
    speeds = {}
    for name in SPEEDS:
        group = dict((report.get("by_speed") or {}).get(name) or {})
        speeds[name] = {field: num(group.get(field)) for field in GROUP_FIELDS}
    floors = []
    for item in report.get("per_floor") or []:
        row = {"floor": int(num(item.get("floor")))}
        for field in FLOOR_FIELDS:
            row[field] = num(item.get(field))
        floors.append(row)
    return {
        "drill": True,
        "ended": str(report.get("ended") or ""),
        "agents": int(num(report.get("agents", args.agents))),
        "evacuated": num(report.get("evacuated")),
        "evacuated_pct": num(report.get("evacuated_pct")),
        "evacuation_time_s": num(report.get("evacuation_time_s")),
        "sim_time_s": num(report.get("sim_time_s")),
        "time_limit_s": num(report.get("time_limit_s")),
        "stumbles": num(report.get("stumbles")),
        "collisions": num(report.get("collisions")),
        "steps": int(num(report.get("steps"))),
        "multifloor": bool(report.get("multifloor", False)),
        "building": str(report.get("building") or args.building or args.buildings or ""),
        "floors_descended": num(report.get("floors_descended")),
        "last_out_s": num(report.get("last_out_s")),
        "individual": list(report.get("individual") or []),
        "individual_s": {
            "count": num(ind.get("count")),
            "mean": num(ind.get("mean")),
            "median": num(ind.get("median")),
            "max": num(ind.get("max")),
        },
        "per_floor": floors,
        "by_knowledge": knowledge,
        "by_speed": speeds,
    }


def mean(values):
    return sum(values) / len(values) if values else 0.0


def round3(value):
    return round(float(value), 3)


def pooled_ratio(part, whole):
    return 100.0 * part / whole if whole else 0.0


def pooled_group(reports, key, name, count_field="count"):
    n = len(reports)
    total_count = 0.0
    total_out = 0.0
    total_stumbles = 0.0
    time_weight = 0.0
    time_sum = 0.0
    medians = []
    maxes = []
    for report in reports:
        group = report.get(key, {}).get(name, empty_group())
        count = num(group.get(count_field))
        evacuated = num(group.get("evacuated"))
        total_count += count
        total_out += evacuated
        total_stumbles += num(group.get("stumbles"))
        if evacuated > 0:
            time_weight += evacuated
            time_sum += num(group.get("mean_time_s")) * evacuated
            medians.append(num(group.get("median_time_s")))
            maxes.append(num(group.get("max_time_s")))
    return {
        "count": round3(total_count / n) if n else 0.0,
        "evacuated": round3(total_out / n) if n else 0.0,
        "evacuated_pct": round3(pooled_ratio(total_out, total_count)),
        "stumbles": round3(total_stumbles / n) if n else 0.0,
        "mean_time_s": round3(time_sum / time_weight) if time_weight else 0.0,
        "median_time_s": round3(mean(medians)) if medians else 0.0,
        "max_time_s": round3(max(maxes)) if maxes else 0.0,
    }


def average_groups(reports, key, names):
    return {name: pooled_group(reports, key, name) for name in names}


def average_floors(reports):
    n = len(reports)
    floors = sorted({int(item["floor"]) for report in reports for item in report.get("per_floor", [])})
    rows = []
    for floor in floors:
        total_spawned = 0.0
        total_out = 0.0
        total_stumbles = 0.0
        time_weight = 0.0
        time_sum = 0.0
        medians = []
        maxes = []
        for report in reports:
            found = None
            for item in report.get("per_floor", []):
                if int(item.get("floor", -1)) == floor:
                    found = item
                    break
            if found is None:
                continue
            spawned = num(found.get("spawned"))
            evacuated = num(found.get("evacuated"))
            total_spawned += spawned
            total_out += evacuated
            total_stumbles += num(found.get("stumbles"))
            if evacuated > 0:
                time_weight += evacuated
                time_sum += num(found.get("mean_time_s")) * evacuated
                medians.append(num(found.get("median_time_s")))
                maxes.append(num(found.get("max_time_s")))
        rows.append({
            "floor": floor,
            "spawned": round3(total_spawned / n) if n else 0.0,
            "evacuated": round3(total_out / n) if n else 0.0,
            "remaining": round3((total_spawned - total_out) / n) if n else 0.0,
            "evacuated_pct": round3(pooled_ratio(total_out, total_spawned)),
            "stumbles": round3(total_stumbles / n) if n else 0.0,
            "mean_time_s": round3(time_sum / time_weight) if time_weight else 0.0,
            "median_time_s": round3(mean(medians)) if medians else 0.0,
            "max_time_s": round3(max(maxes)) if maxes else 0.0,
            "last_out_s": round3(max(maxes)) if maxes else 0.0,
            "floors_descended": round3(sum(
                num(item.get("floors_descended"))
                for report in reports
                for item in report.get("per_floor", [])
                if int(item.get("floor", -1)) == floor
            ) / n) if n else 0.0,
        })
    return rows


def individual_mean(reports):
    counts = []
    weighted = []
    medians = []
    maxes = []
    for report in reports:
        item = report["individual_s"]
        count = num(item.get("count"))
        counts.append(count)
        if count > 0:
            weighted.append((num(item.get("mean")), count))
            medians.append(num(item.get("median")))
            maxes.append(num(item.get("max")))
    weight = sum(item[1] for item in weighted)
    return {
        "count": round3(mean(counts)),
        "mean": round3(sum(value * count for value, count in weighted) / weight) if weight else 0.0,
        "median": round3(mean(medians)) if medians else 0.0,
        "max": round3(mean(maxes)) if maxes else 0.0,
    }


def combine(reports):
    n = len(reports)
    ends = {report.get("ended", "") for report in reports}
    ended = ends.pop() if len(ends) == 1 else "mixed"
    return {
        "drill": True,
        "runs": n,
        "ended": ended,
        "agents": round3(mean([report["agents"] for report in reports])),
        "evacuated": round3(mean([report["evacuated"] for report in reports])),
        "evacuated_pct": round3(pooled_ratio(
            sum(report["evacuated"] for report in reports),
            sum(report["agents"] for report in reports),
        )),
        "evacuation_time_s": round3(mean([report["evacuation_time_s"] for report in reports])),
        "sim_time_s": round3(mean([report["sim_time_s"] for report in reports])),
        "time_limit_s": reports[0].get("time_limit_s", 0.0) if reports else 0.0,
        "stumbles": round3(mean([report["stumbles"] for report in reports])),
        "collisions": round3(mean([report["collisions"] for report in reports])),
        "multifloor": any(report.get("multifloor") for report in reports),
        "building": reports[0].get("building", "") if reports else "",
        "floors_descended": round3(mean([report.get("floors_descended", 0.0) for report in reports])),
        "last_out_s": round3(mean([report.get("last_out_s", 0.0) for report in reports])),
        "individual_s": individual_mean(reports),
        "per_floor": average_floors(reports),
        "by_knowledge": average_groups(reports, "by_knowledge", KNOWLEDGE),
        "by_speed": average_groups(reports, "by_speed", SPEEDS),
        "per_run": reports,
    }


def write_results(summary):
    os.makedirs(os.path.dirname(RESULTS_PATH), exist_ok=True)
    with open(RESULTS_PATH, "w") as handle:
        json.dump(summary, handle, indent=2)
        handle.write("\n")


def print_run(run, report):
    ind = report["individual_s"]
    print(
        f"[drill] run {run}/{args.runs} {report['ended']}  "
        f"evacuated {report['evacuated']:.0f}/{report['agents']:.0f} ({report['evacuated_pct']:.1f}%)  "
        f"time {report['evacuation_time_s']:.2f}s  "
        f"avg {ind['mean']:.2f}s  med {ind['median']:.2f}s  max {ind['max']:.2f}s  "
        f"stumbles {report['stumbles']:.0f}  collisions {report['collisions']:.0f}  "
        f"last out {report['last_out_s']:.2f}s  floors descended {report['floors_descended']:.0f}",
        flush=True,
    )
    for row in report["per_floor"]:
        print(
            f"[drill]   start floor {row['floor']}: {row['evacuated']:.0f}/{row['spawned']:.0f} out "
            f"({row['evacuated_pct']:.1f}%)  mean {row['mean_time_s']:.2f}s  last out {row['max_time_s']:.2f}s  "
            f"floors descended {row['floors_descended']:.0f}",
            flush=True,
        )


def print_summary(summary):
    print(json.dumps(summary, indent=2), flush=True)
    ind = summary["individual_s"]
    print(
        f"[drill] mean over {summary['runs']} runs: evacuated {summary['evacuated_pct']:.1f}%  "
        f"time {summary['evacuation_time_s']:.2f}s  avg {ind['mean']:.2f}s  med {ind['median']:.2f}s  "
        f"max {ind['max']:.2f}s  last out {summary['last_out_s']:.2f}s  stumbles {summary['stumbles']:.2f}  "
        f"collisions {summary['collisions']:.2f}  floors descended {summary['floors_descended']:.2f}",
        flush=True,
    )
    for row in summary["per_floor"]:
        print(
            f"[drill] start floor {row['floor']}: evacuated {row['evacuated_pct']:.1f}%  last out {row['max_time_s']:.2f}s",
            flush=True,
        )
    print(f"[drill] wrote {RESULTS_PATH}", flush=True)


def run_extra(parsed):
    extra = {
        "agents": int(parsed.agents),
        "floor": int(parsed.floor),
        "episode_steps": int(parsed.episode_steps),
        "curriculum": 1 if parsed.curriculum else 0,
    }
    if parsed.drill:
        extra["drill"] = 1
    if parsed.building:
        extra["building"] = godot_building(parsed.building)
    if parsed.buildings:
        extra["buildings"] = parsed.buildings
    if parsed.multifloor != "auto":
        extra["multifloor"] = parsed.multifloor
    for key in ("rotate", "mirror", "block_exits", "random_agents", "spawn_floors", "spread_floors", "reshuffle_episodes"):
        value = getattr(parsed, key)
        if value is not None:
            extra[key] = value
    for key, value in extra.items():
        if " " in godot_text(value):
            raise SystemExit(f"{key} must not contain spaces")
    return extra


def make_env(parsed):
    return EvacVecEnv(
        env_path=ENV_PATH,
        n_parallel=1,
        seed=parsed.seed,
        port=parsed.port,
        show_window=not parsed.headless,
        speedup=parsed.speedup,
        watch=0,
        extra_args=run_extra(parsed),
    )


def load_policy(path, device):
    if path.endswith(".json"):
        return load_actor_json(path, device)
    model = EvacActorCritic().to(device)
    load_checkpoint(path, model, None, device)
    model.eval()
    return model


def zeros_hidden(model, batch, device):
    return model.initial_hidden(batch, device=device, dtype=next(model.parameters()).dtype)[0]


def policy_action(model, obs_dict, hidden, device, deterministic):
    obs, _critic = obs_to_tensors(obs_dict, device)
    with torch.inference_mode():
        action, hidden = model.act(obs, hidden, deterministic=deterministic)
    return action.detach().cpu().numpy().astype(np.float32), hidden


def apply_done(hidden, dones, device):
    done_t = torch.as_tensor(np.asarray(dones, dtype=np.float32).reshape(hidden.shape[0]), device=device)
    return hidden * (1.0 - done_t).unsqueeze(-1)


def obs_size(env):
    space = env.observation_space
    spaces_map = getattr(space, "spaces", None)
    if isinstance(spaces_map, dict) and "obs" in spaces_map:
        return int(spaces_map["obs"].shape[0])
    return None


def take_report(info):
    for entry in info:
        if entry.get("drill_done") and entry.get("drill_report"):
            return entry["drill_report"]
    return None


def run_drills(env, model, device):
    size = obs_size(env)
    print(f"[drill] observation size {size}", flush=True)
    reports = []
    cap = args.steps if args.steps > 0 else args.episode_steps * 8 + 40
    try:
        for run in range(args.runs):
            obs = env.reset()
            hidden = zeros_hidden(model, env.num_envs, device)
            step = 0
            report = None
            while step < cap:
                action, hidden = policy_action(model, obs, hidden, device, deterministic=not args.stochastic)
                obs, reward, done, info = env.step(action)
                hidden = apply_done(hidden, done, device)
                step += 1
                for i, finished in enumerate(done):
                    if not finished:
                        continue
                    print(
                        f"[drill] run {run + 1} step {step}: agent {i + 1} {info[i].get('last_result', '?')} "
                        f"start floor {info[i].get('start_floor', '?')} floor {info[i].get('floor', '?')} "
                        f"descended {info[i].get('floors_descended', 0)} knowledge {info[i].get('knowledge', '?')} "
                        f"slow {info[i].get('slow', False)} time {info[i].get('evac_time_s', -1)} "
                        f"stumbles {info[i].get('stumbles', 0)}",
                        flush=True,
                    )
                found = take_report(info)
                if found is not None:
                    report = found
                    break
            if report is None:
                print(f"[drill] run {run + 1} ended without a report after {step} steps", flush=True)
                report = normalize({"ended": "no_report", "agents": args.agents, "steps": step})
            else:
                report = normalize(report)
                report["steps"] = step
                print_run(run + 1, report)
            reports.append(report)
    finally:
        if reports:
            summary = combine(reports)
            write_results(summary)
            print_summary(summary)


def build_parser():
    parser = argparse.ArgumentParser()
    parser.add_argument("--model", default=DEFAULT_MODEL)
    parser.add_argument("--floor", type=int, default=0)
    parser.add_argument("--agents", type=int, default=1)
    parser.add_argument("--steps", type=int, default=0)
    parser.add_argument("--speedup", type=float, default=1)
    parser.add_argument("--episode-steps", type=int, default=400)
    parser.add_argument("--curriculum", action="store_true")
    parser.add_argument("--stochastic", action="store_true")
    parser.add_argument("--headless", action="store_true")
    parser.add_argument("--port", type=int, default=11208)
    parser.add_argument("--drill", action="store_true")
    parser.add_argument("--runs", type=int, default=1)
    parser.add_argument("--building", default=None)
    parser.add_argument("--buildings", default=None)
    parser.add_argument("--multifloor", choices=("auto", "0", "1"), default="auto")
    parser.add_argument("--rotate", default=None)
    parser.add_argument("--mirror", default=None)
    parser.add_argument("--block-exits", dest="block_exits", default=None)
    parser.add_argument("--random-agents", dest="random_agents", default=None)
    parser.add_argument("--spawn-floors", dest="spawn_floors", default=None)
    parser.add_argument("--spread-floors", dest="spread_floors", default=None)
    parser.add_argument("--reshuffle-episodes", dest="reshuffle_episodes", default=None)
    parser.add_argument("--device", default="cpu")
    parser.add_argument("--seed", type=int, default=0)
    return parser


def main():
    global args
    parser = build_parser()
    args = parser.parse_args()
    if not 1 <= args.agents <= MAX_AGENTS:
        parser.error(f"--agents must be between 1 and {MAX_AGENTS}")
    if args.runs < 1:
        parser.error("--runs must be at least 1")
    model_path = os.path.abspath(os.path.expanduser(args.model))
    if is_legacy(model_path):
        raise SystemExit(f"{model_path} was trained with an older observation space; train a v5 model with rl_train.py first.")
    if not os.path.exists(model_path):
        raise SystemExit(f"No model at {model_path}; train one with rl_train.py first.")
    if args.device == "cuda" and not torch.cuda.is_available():
        raise SystemExit("CUDA was requested but is not available.")
    device = torch.device(args.device)
    model = load_policy(model_path, device)
    model.eval()
    env = None
    episodes = 0
    successes = 0
    stumble_total = 0
    outcomes = {}
    step = 0
    try:
        env = make_env(args)
        if len(env.envs) != 1:
            raise SystemExit(f"rl_run launched {len(env.envs)} Godot processes")
        size = obs_size(env)
        if size not in (None, 269):
            raise SystemExit(f"this recurrent actor expects 269 observations, Godot reported {size}")
        if args.drill:
            run_drills(env, model, device)
            return
        obs = env.reset()
        hidden = zeros_hidden(model, env.num_envs, device)
        while args.steps == 0 or step < args.steps:
            action, hidden = policy_action(model, obs, hidden, device, deterministic=not args.stochastic)
            obs, reward, done, info = env.step(action)
            hidden = apply_done(hidden, done, device)
            step += 1
            for i, finished in enumerate(done):
                if not finished:
                    continue
                result = info[i].get("last_result", "?")
                stumbles = info[i].get("stumbles", 0)
                episodes += 1
                successes += result == "exit"
                stumble_total += stumbles
                outcomes[result] = outcomes.get(result, 0) + 1
                print(
                    f"step {step}: agent {i + 1} episode {episodes} ended by {result} on floor {info[i].get('floor', '?')} "
                    f"(started on {info[i].get('start_floor', '?')}, descended {info[i].get('floors_descended', 0)}), "
                    f"reward {info[i].get('last_episode_reward', 0.0):+.2f}, stumbles {stumbles}, successes {successes}/{episodes}",
                    flush=True,
                )
    except KeyboardInterrupt:
        pass
    finally:
        if env is not None:
            env.close()
        if not args.drill:
            rate = successes / episodes if episodes else 0.0
            print(
                f"Finished after {step} steps: {episodes} episodes, {successes} reached the exit ({rate:.0%}), "
                f"outcomes {outcomes}, stumbles {stumble_total}",
                flush=True,
            )


if __name__ == "__main__":
    main()
