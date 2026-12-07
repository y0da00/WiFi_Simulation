import argparse
import json
import os
import time
from collections import deque

import torch
from godot_rl.core.godot_env import GodotEnv
from godot_rl.wrappers.stable_baselines_wrapper import StableBaselinesGodotEnv
from stable_baselines3 import PPO
from stable_baselines3.common.callbacks import BaseCallback, CallbackList, CheckpointCallback
from stable_baselines3.common.vec_env import VecMonitor

HERE = os.path.dirname(os.path.abspath(__file__))
ENV_PATH = os.path.join(HERE, "godot_env.x86_64")
DESKTOP = os.path.expanduser("~/Desktop")
DEFAULT_SAVE = os.path.join(DESKTOP, "trained_agent_v4.zip")
DEFAULT_CHECKPOINTS = os.path.join(DESKTOP, "rl_checkpoints_v4")
LOG_DIR = os.path.join(DESKTOP, "logs")
LEGACY_MODELS = {os.path.realpath(os.path.join(DESKTOP, name)) for name in (
    "trained_agent_building.zip", "trained_agent.zip", "trained_agent_v2.zip", "trained_agent_v2_backup_20261206.zip",
    "trained_agent_v3.zip")}
MAX_AGENTS = 64
UNLIMITED_STEPS = 1_000_000_000
KNOWLEDGE_LEVELS = ("familiar", "partial", "unfamiliar")

parser = argparse.ArgumentParser()
parser.add_argument("--save", default=DEFAULT_SAVE)
parser.add_argument("--building", default=None)
parser.add_argument("--multifloor", choices=("auto", "0", "1"), default="auto")
parser.add_argument("--overwrite", action="store_true")
parser.add_argument("--resume", default=None)
parser.add_argument("--fresh", action="store_true")
parser.add_argument("--steps", type=int, default=5_000_000)
parser.add_argument("--minutes", type=float, default=None)
parser.add_argument("--envs", type=int, default=16)
parser.add_argument("--agents", type=int, default=24)
parser.add_argument("--watch", type=int, default=1)
parser.add_argument("--floor", type=int, default=0)
parser.add_argument("--speedup", type=float, default=40)
parser.add_argument("--port", type=int, default=GodotEnv.DEFAULT_PORT)
parser.add_argument("--checkpoint-dir", default=DEFAULT_CHECKPOINTS)
parser.add_argument("--episode-steps", type=int, default=400)
parser.add_argument("--no-curriculum", action="store_true")
parser.add_argument("--n-steps", type=int, default=128)
parser.add_argument("--batch-size", type=int, default=4096)
parser.add_argument("--learning-rate", type=float, default=3e-4)
parser.add_argument("--device", default="auto")
args = parser.parse_args()
if not 1 <= args.agents <= MAX_AGENTS:
    parser.error(f"--agents must be between 1 and {MAX_AGENTS}")
args.save = os.path.abspath(os.path.expanduser(args.save))
args.checkpoint_dir = os.path.abspath(os.path.expanduser(args.checkpoint_dir))
if args.resume:
    args.resume = os.path.abspath(os.path.expanduser(args.resume))


def godot_building(path):
    if path is None or path.startswith("res://"):
        return path
    return os.path.abspath(os.path.expanduser(path))


def checkpoint_prefix():
    if args.save == os.path.abspath(DEFAULT_SAVE):
        return "evac_v4"
    return "evac_" + os.path.splitext(os.path.basename(args.save))[0]


def is_legacy(path):
    return path is not None and os.path.realpath(os.path.expanduser(path)) in LEGACY_MODELS


def policy_json_path(zip_path):
    root, _ = os.path.splitext(zip_path)
    return root + ".json"


def export_policy(model, path):
    layers = []
    for module in list(model.policy.mlp_extractor.policy_net) + [model.policy.action_net]:
        if isinstance(module, torch.nn.Linear):
            layers.append({
                "weight": module.weight.detach().cpu().tolist(),
                "bias": module.bias.detach().cpu().tolist(),
                "activation": "",
            })
        elif isinstance(module, torch.nn.Tanh):
            layers[-1]["activation"] = "tanh"
        elif isinstance(module, torch.nn.ReLU):
            layers[-1]["activation"] = "relu"
    obs_size = int(model.observation_space["obs"].shape[0])
    with open(path, "w") as f:
        json.dump({"obs_size": obs_size, "action_size": int(model.action_space.shape[0]), "layers": layers}, f)


class TimeLimitCallback(BaseCallback):
    def __init__(self, minutes):
        super().__init__()
        self.limit = minutes * 60.0
        self.start = None

    def _on_training_start(self):
        self.start = time.monotonic()

    def _on_step(self):
        if time.monotonic() - self.start >= self.limit:
            print(f"Time limit of {self.limit / 60.0:.1f} minutes reached, stopping.")
            return False
        return True


class EvacuationStatsCallback(BaseCallback):
    def __init__(self, report_every=20_000):
        super().__init__()
        self.results = deque(maxlen=500)
        self.stumbles = deque(maxlen=500)
        self.knowledge_results = {level: deque(maxlen=500) for level in KNOWLEDGE_LEVELS}
        self.report_every = report_every
        self.next_report = report_every
        self.episodes = 0
        self.exits = 0
        self.started = None
        self.start_steps = 0
        self.descents = deque(maxlen=500)
        self.upper_results = deque(maxlen=500)
        self.multifloor = False

    def _on_training_start(self):
        self.started = time.monotonic()
        self.start_steps = self.num_timesteps

    def _on_step(self):
        infos = self.locals.get("infos", [])
        dones = self.locals.get("dones", [])
        if not self.multifloor and infos:
            self.multifloor = any(i.get("multifloor") for i in infos)
        for done, info in zip(dones, infos):
            if not done:
                continue
            result = info.get("last_result", "")
            self.episodes += 1
            self.exits += result == "exit"
            self.results.append(result)
            self.stumbles.append(float(info.get("stumbles", 0)))
            knowledge = info.get("knowledge", "")
            if knowledge in self.knowledge_results:
                self.knowledge_results[knowledge].append(result == "exit")
            self.multifloor = self.multifloor or bool(info.get("multifloor", False))
            self.descents.append(float(info.get("floors_descended", 0)))
            if int(info.get("start_floor", 1)) > 1:
                self.upper_results.append(result == "exit")
        if self.results:
            for outcome in ("exit", "timeout", "off_floor"):
                self.logger.record(f"evac/{outcome}_rate", sum(r == outcome for r in self.results) / len(self.results))
        for level in KNOWLEDGE_LEVELS:
            recent = self.knowledge_results[level]
            if recent:
                self.logger.record(f"evac/exit_rate_{level}", sum(recent) / len(recent))
        if self.stumbles:
            self.logger.record("evac/stumbles_per_episode", sum(self.stumbles) / len(self.stumbles))
        if self.descents:
            self.logger.record("evac/floors_descended_per_episode", sum(self.descents) / len(self.descents))
        if self.upper_results:
            self.logger.record("evac/exit_rate_upper_start", sum(self.upper_results) / len(self.upper_results))
        if infos:
            self.logger.record("evac/curriculum_level", sum(i.get("curriculum_level", 0) for i in infos) / len(infos))
        if self.num_timesteps >= self.next_report:
            self.next_report += self.report_every
            rate = sum(r == "exit" for r in self.results) / max(len(self.results), 1)
            stumble_avg = sum(self.stumbles) / max(len(self.stumbles), 1)
            by_knowledge = " ".join(
                f"{level[:3]} {sum(self.knowledge_results[level]) / len(self.knowledge_results[level]):.0%}"
                if self.knowledge_results[level] else f"{level[:3]} -"
                for level in KNOWLEDGE_LEVELS
            )
            levels = [i.get("curriculum_level", 0) for i in infos]
            top = infos[0].get("curriculum_max", 0) if infos else 0
            elapsed = max(time.monotonic() - self.started, 1e-6)
            sps = (self.num_timesteps - self.start_steps) / elapsed
            floors = ""
            if self.multifloor:
                descent_avg = sum(self.descents) / max(len(self.descents), 1)
                upper = (f"{sum(self.upper_results) / len(self.upper_results):.0%} of {len(self.upper_results)}"
                         if self.upper_results else "-")
                riders = sum(1 for i in infos if i.get("on_stair"))
                total = sum(int(i.get("total_descended", 0)) for i in infos)
                floors = (f"  floors_descended/ep {descent_avg:.2f}  floors_descended_total {total}  "
                          f"upper-floor-start exits {upper}  on stairs now {riders}")
            print(f"[evac] steps {self.num_timesteps}  episodes {self.episodes}  exits {self.exits}  "
                  f"recent success {rate:.0%} ({by_knowledge})  stumbles/ep {stumble_avg:.2f}  "
                  f"curriculum {min(levels, default=0)}-{max(levels, default=0)}/{top}  {sps:.0f} steps/s{floors}", flush=True)
        return True


def launch_some_visible(original):
    def launch(self, env_path, port, show_window, *rest, **kwargs):
        return original(self, env_path, port, port < args.port + args.watch, *rest, **kwargs)
    return launch


def build_model(env, device):
    resume = None if args.fresh else (args.resume or (args.save if os.path.exists(args.save) else None))
    if is_legacy(resume):
        raise SystemExit(f"Refusing to load {resume}: it was trained with an older observation space. Use --fresh or a new --save path.")
    if resume and os.path.exists(resume):
        try:
            model = PPO.load(resume, env=env, device=device, tensorboard_log=LOG_DIR)
        except ValueError as error:
            raise SystemExit(f"Cannot continue from {resume}: its observation or action space does not match the current agents ({error}). Use --fresh or a new --save path.")
        print(f"Continuing from {resume}")
        return model
    print("Starting a fresh model")
    return PPO(
        "MultiInputPolicy",
        env,
        verbose=1,
        learning_rate=args.learning_rate,
        n_steps=args.n_steps,
        batch_size=args.batch_size,
        n_epochs=5,
        gamma=0.99,
        gae_lambda=0.95,
        clip_range=0.2,
        ent_coef=0.001,
        policy_kwargs={"net_arch": {"pi": [128, 128], "vf": [128, 128]}},
        tensorboard_log=LOG_DIR,
        device=device,
    )


def main():
    if is_legacy(args.save):
        raise SystemExit(f"Refusing to overwrite {args.save}: it belongs to an older agent.")
    torch.set_num_threads(4)
    device = args.device if args.device != "auto" else ("cuda" if torch.cuda.is_available() else "cpu")
    GodotEnv._launch_env = launch_some_visible(GodotEnv._launch_env)
    extra = {}
    if args.building:
        extra["building"] = godot_building(args.building)
    if args.multifloor != "auto":
        extra["multifloor"] = args.multifloor
    env = StableBaselinesGodotEnv(
        env_path=ENV_PATH,
        show_window=False,
        speedup=args.speedup,
        n_parallel=args.envs,
        port=args.port,
        floor=args.floor,
        agents=args.agents,
        episode_steps=args.episode_steps,
        curriculum=0 if args.no_curriculum else 1,
        **extra,
    )
    env = VecMonitor(env)
    model = build_model(env, device)
    os.makedirs(args.checkpoint_dir, exist_ok=True)
    os.makedirs(os.path.dirname(os.path.abspath(args.save)), exist_ok=True)
    callbacks = [
        CheckpointCallback(save_freq=max(200_000 // env.num_envs, 1), save_path=args.checkpoint_dir, name_prefix=checkpoint_prefix()),
        EvacuationStatsCallback(),
    ]
    steps = args.steps
    if args.minutes is not None and args.minutes > 0:
        callbacks.append(TimeLimitCallback(args.minutes))
        steps = UNLIMITED_STEPS
    print(f"Training the evacuation agent: {args.envs} Godot processes x {args.agents} agents = {env.num_envs} environments on {device}")
    print(f"Building {args.building or 'default (server_data/draw.json)'}, multifloor {args.multifloor}, saving to {args.save}, checkpoints in {args.checkpoint_dir}")
    try:
        model.learn(total_timesteps=steps, reset_num_timesteps=False, tb_log_name="PPO_" + checkpoint_prefix(), callback=CallbackList(callbacks))
    except KeyboardInterrupt:
        print("Interrupted, saving...")
    finally:
        model.save(args.save)
        export_policy(model, policy_json_path(args.save))
        print(f"Saved to {args.save} and viewer policy {policy_json_path(args.save)}")
        env.close()


if __name__ == "__main__":
    main()
