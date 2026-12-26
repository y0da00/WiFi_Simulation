import argparse
import json
import os
import subprocess
import time
from collections import deque

import numpy as np
import torch
import torch.nn as nn
from godot_rl.core.godot_env import GodotEnv
from godot_rl.wrappers.stable_baselines_wrapper import StableBaselinesGodotEnv
from torch.utils.tensorboard import SummaryWriter

from rl_arch import (
    ACTION_SIZE,
    CRITIC_SIZE,
    HIDDEN,
    OBS_SIZE,
    EvacActorCritic,
    export_actor_json,
)

HERE = os.path.dirname(os.path.abspath(__file__))
ENV_PATH = os.path.join(HERE, "godot_env.x86_64")
HOLDOUT_PATH = os.path.join(HERE, "holdout_buildings.json")
DESKTOP = os.path.expanduser("~/Desktop")
DEFAULT_SAVE = os.path.join(DESKTOP, "trained_agent_v5.pt")
DEFAULT_CHECKPOINTS = os.path.join(DESKTOP, "rl_checkpoints_v5")
LOG_DIR = os.path.join(DESKTOP, "logs", "evac_v5")
LEGACY_MODELS = {os.path.realpath(os.path.join(DESKTOP, name)) for name in (
    "trained_agent_building.zip", "trained_agent.zip", "trained_agent_v2.zip",
    "trained_agent_v2_backup_20261206.zip", "trained_agent_v3.zip", "trained_agent_v4.zip")}
MAX_AGENTS = 64
UNLIMITED_STEPS = 1_000_000_000
KNOWLEDGE_LEVELS = ("familiar", "partial", "unfamiliar")
GAMMA = 0.99
GAE_LAMBDA = 0.95
CLIP = 0.2
ENT_COEF = 0.003
VALUE_COEF = 0.5
GRAD_CLIP = 0.5
EPOCHS = 4
CHECKPOINT_EVERY = 200_000
REPORT_EVERY = 20_000


def godot_building(path):
    if path is None or str(path).startswith("res://"):
        return path
    return os.path.abspath(os.path.expanduser(path))


def godot_text(value):
    if isinstance(value, float) and value.is_integer():
        return str(int(value))
    return str(value)


class KwargsGodotEnv(GodotEnv):
    def __init__(self, env_path=None, port=GodotEnv.DEFAULT_PORT, show_window=False, seed=0,
                 framerate=None, action_repeat=None, speedup=None, convert_action_space=False,
                 extra_args=None):
        self._extra_args = {}
        for key, value in dict(extra_args or {}).items():
            text = godot_text(value)
            if " " in text:
                raise ValueError(f"Godot arg {key} contains a space")
            self._extra_args[key] = text
        self._closed = False
        try:
            super().__init__(
                env_path=env_path,
                port=port,
                show_window=show_window,
                seed=seed,
                framerate=framerate,
                action_repeat=action_repeat,
                speedup=speedup,
                convert_action_space=convert_action_space,
            )
        except Exception:
            self._kill_proc()
            raise

    def _launch_env(self, env_path, port, show_window, framerate, seed, action_repeat, speedup):
        launch_cmd = [env_path, f"--port={port}", f"--env_seed={seed}"]
        if show_window is False:
            launch_cmd.append("--disable-render-loop")
            launch_cmd.append("--headless")
        if framerate is not None:
            launch_cmd.append("--fixed-fps")
            launch_cmd.append(godot_text(framerate))
        if action_repeat is not None:
            launch_cmd.append(f"--action_repeat={action_repeat}")
        if speedup is not None:
            launch_cmd.append(f"--speedup={godot_text(speedup)}")
        for key, value in self._extra_args.items():
            launch_cmd.append(f"--{key}={value}")
        self.proc = subprocess.Popen(launch_cmd, start_new_session=True)

    def step_recv(self):
        response = self._get_json_dict()
        response["obs"] = self._process_obs(response["obs"])
        n = len(response["done"])
        info = response.get("info")
        if not isinstance(info, list) or len(info) != n:
            info = [{} for _ in range(n)]
        done = np.array(response["done"]).tolist()
        return response["obs"], response["reward"], done, list(done), info

    def _kill_proc(self):
        proc = getattr(self, "proc", None)
        if proc is None or proc.poll() is not None:
            return
        proc.terminate()
        try:
            proc.wait(timeout=2)
        except Exception:
            proc.kill()

    def close(self):
        if self._closed:
            return
        self._closed = True
        try:
            super().close()
        except Exception as exc:
            print(f"close message failed: {exc}")
        proc = getattr(self, "proc", None)
        if proc is not None and proc.poll() is None:
            try:
                proc.wait(timeout=5)
            except Exception:
                self._kill_proc()


class EvacVecEnv(StableBaselinesGodotEnv):
    def __init__(self, env_path, n_parallel=1, seed=0, port=None, show_window=False,
                 speedup=None, action_repeat=None, framerate=None, watch=0, extra_args=None):
        if env_path is None and n_parallel > 1:
            raise ValueError("n_parallel > 1 needs a game executable")
        if port is None:
            port = GodotEnv.DEFAULT_PORT
        self.envs = []
        self.n_parallel = n_parallel
        self.results = None
        try:
            for index in range(n_parallel):
                self.envs.append(KwargsGodotEnv(
                    env_path=env_path,
                    port=port + index,
                    show_window=show_window or index < watch,
                    seed=seed + index,
                    framerate=framerate,
                    action_repeat=action_repeat,
                    speedup=speedup,
                    convert_action_space=True,
                    extra_args=extra_args,
                ))
            self._check_valid_action_space()
        except Exception:
            self.close()
            raise

    def close(self):
        for env in list(getattr(self, "envs", [])):
            try:
                env.close()
            except KeyboardInterrupt:
                env._kill_proc()
            except Exception as exc:
                print(f"error closing env: {exc}")
                env._kill_proc()


def obs_to_tensors(obs_dict, device):
    if "obs" not in obs_dict or "critic" not in obs_dict:
        raise RuntimeError("Godot observation dict must contain obs and critic")
    obs = torch.as_tensor(np.asarray(obs_dict["obs"], dtype=np.float32), device=device)
    critic = torch.as_tensor(np.asarray(obs_dict["critic"], dtype=np.float32), device=device)
    if obs.ndim == 1:
        obs = obs.unsqueeze(0)
        critic = critic.unsqueeze(0)
    return obs, critic


def masked_mean(values, mask):
    denom = mask.sum().clamp(min=1.0)
    return (values * mask).sum() / denom


def pack_time(tensor, seq_len):
    time, envs = tensor.shape[:2]
    chunks = int(time / seq_len)
    tail = tensor.shape[2:]
    trimmed = tensor[:chunks * seq_len]
    viewed = trimmed.reshape(chunks, seq_len, envs, *tail)
    perm_dims = (0, 2, 1, *range(3, viewed.ndim))
    packed = viewed.permute(*perm_dims).contiguous()
    return packed.reshape(chunks * envs, seq_len, *tail)


def pack_hidden(hidden_list):
    stacked = torch.stack(hidden_list, dim=0)
    return stacked.reshape(-1, stacked.shape[-1])


def normalize_advantages(advantages, active):
    out = advantages.clone()
    if int(active.sum().item()) > 1:
        chosen = advantages[active]
        centered = (chosen - chosen.mean()) / (chosen.std(unbiased=False) + 1e-8)
        out = out.clone()
        out[active] = centered
    return torch.where(active, out, torch.zeros_like(out))


def compute_gae(rewards, values, dones, last_value):
    steps, envs = rewards.shape
    advantages = torch.zeros_like(rewards)
    running = torch.zeros(envs, device=rewards.device, dtype=rewards.dtype)
    for t in range(steps - 1, -1, -1):
        next_value = last_value if t == steps - 1 else values[t + 1]
        alive = 1.0 - dones[t]
        delta = rewards[t] + GAMMA * next_value * alive - values[t]
        running = delta + GAMMA * GAE_LAMBDA * alive * running
        advantages[t] = running
    return advantages, advantages + values


def ppo_update(model, optimizer, obs, critic, actions, old_logp, old_values, returns, advantages, dones,
               h_actor, h_critic, clip=CLIP, ent_coef=ENT_COEF, value_coef=VALUE_COEF, epochs=EPOCHS,
               minibatch_size=32, grad_clip=GRAD_CLIP):
    active = (critic[..., 0] > 0.5).to(dtype=obs.dtype)
    n_seq = obs.shape[0]
    mb = max(1, min(int(minibatch_size), n_seq))
    totals = {"policy_loss": 0.0, "value_loss": 0.0, "entropy": 0.0, "approx_kl": 0.0, "clip_fraction": 0.0}
    ev = explained_variance(returns, old_values, active)
    updates = 0
    for _epoch in range(epochs):
        order = torch.randperm(n_seq, device=obs.device)
        for start in range(0, n_seq, mb):
            idx = order[start:start + mb]
            mb_active = active[idx]
            if float(mb_active.sum().item()) == 0.0:
                continue
            mean, _h = model.actor_sequence(obs[idx], h_actor[idx], dones[idx])
            value, _hc = model.critic_sequence(obs[idx], critic[idx], h_critic[idx], dones[idx])
            dist = model.action_dist(mean)
            logp = dist.log_prob(actions[idx]).sum(-1)
            entropy = dist.entropy().sum(-1)
            log_ratio = (logp - old_logp[idx]).clamp(-20.0, 20.0)
            ratio = log_ratio.exp()
            adv = advantages[idx]
            surr1 = ratio * adv
            surr2 = ratio.clamp(1.0 - clip, 1.0 + clip) * adv
            policy_loss = masked_mean(-torch.min(surr1, surr2), mb_active)
            v_old = old_values[idx]
            v_clip = v_old + (value - v_old).clamp(-clip, clip)
            v_unclipped = (value - returns[idx]).pow(2)
            v_clipped = (v_clip - returns[idx]).pow(2)
            value_loss = value_coef * masked_mean(torch.max(v_unclipped, v_clipped), mb_active)
            entropy_mean = masked_mean(entropy, mb_active)
            loss = policy_loss + value_loss - ent_coef * entropy_mean
            optimizer.zero_grad(set_to_none=True)
            loss.backward()
            finite = True
            for param in model.parameters():
                if param.grad is not None and not torch.isfinite(param.grad).all():
                    finite = False
                    break
            if not finite:
                optimizer.zero_grad(set_to_none=True)
                print("skipped a minibatch with a non-finite gradient", flush=True)
                continue
            torch.nn.utils.clip_grad_norm_(model.parameters(), grad_clip)
            optimizer.step()
            totals["policy_loss"] += float(policy_loss.detach().item())
            totals["value_loss"] += float(value_loss.detach().item())
            totals["entropy"] += float(entropy_mean.detach().item())
            totals["approx_kl"] += float(masked_mean(old_logp[idx] - logp.detach(), mb_active).item())
            clip_hit = (ratio.detach() - 1.0).abs() > clip
            totals["clip_fraction"] += float(masked_mean(clip_hit.to(dtype=obs.dtype), mb_active).item())
            updates += 1
    if updates == 0:
        totals["explained_variance"] = ev
        return totals
    averaged = {key: value / updates for key, value in totals.items()}
    averaged["explained_variance"] = ev
    return averaged


def explained_variance(returns, values, active):
    keep = active > 0.5
    if int(keep.sum().item()) < 2:
        return 0.0
    y = returns[keep]
    err = (returns - values)[keep]
    var_y = torch.var(y, unbiased=False)
    if float(var_y) <= 1e-8:
        return 0.0
    return float((1.0 - torch.var(err, unbiased=False) / (var_y + 1e-8)).item())


class RNDCuriosity(nn.Module):
    def __init__(self, obs_size, embed_dim=32, lr=1e-3):
        super().__init__()
        self.target = nn.Sequential(
            nn.Linear(obs_size, 64),
            nn.ReLU(),
            nn.Linear(64, embed_dim),
        )
        self.predictor = nn.Sequential(
            nn.Linear(obs_size, 64),
            nn.ReLU(),
            nn.Linear(64, 64),
            nn.ReLU(),
            nn.Linear(64, embed_dim),
        )
        for p in self.target.parameters():
            p.requires_grad_(False)
        self.optimizer = torch.optim.Adam(self.predictor.parameters(), lr=lr)
        self.register_buffer("err_mean", torch.tensor(0.0))
        self.register_buffer("err_var", torch.tensor(1.0))
        self.register_buffer("err_count", torch.tensor(1e-4))

    @torch.no_grad()
    def bonus(self, norm_obs):
        t = self.target(norm_obs)
        p = self.predictor(norm_obs)
        err = (p - t).pow(2).mean(dim=-1)
        std = torch.sqrt(self.err_var.clamp(min=1e-6))
        return (err / std).clamp(0.0, 2.0)

    def update(self, norm_obs, active_mask=None):
        flat = norm_obs.detach().reshape(-1, norm_obs.shape[-1])
        if active_mask is not None:
            keep = active_mask.reshape(-1) > 0.5
            if int(keep.sum().item()) == 0:
                return 0.0
            flat = flat[keep]
        if flat.shape[0] == 0:
            return 0.0
        with torch.no_grad():
            t = self.target(flat)
        p = self.predictor(flat)
        per_sample = (p - t).pow(2).mean(dim=-1)
        loss = per_sample.mean()
        self.optimizer.zero_grad()
        loss.backward()
        nn.utils.clip_grad_norm_(self.predictor.parameters(), 1.0)
        self.optimizer.step()
        with torch.no_grad():
            vals = per_sample.detach()
            b_mean = vals.mean()
            b_var = vals.var(unbiased=False)
            b_cnt = float(vals.numel())
            total = self.err_count + b_cnt
            delta = b_mean - self.err_mean
            self.err_mean.copy_(self.err_mean + delta * b_cnt / total)
            m2 = self.err_var * self.err_count + b_var * b_cnt + delta.pow(2) * self.err_count * b_cnt / total
            self.err_var.copy_((m2 / total).clamp(min=1e-6))
            self.err_count.fill_(min(float(total), 100000.0))
        return float(loss.item())


class EvacStats:
    def __init__(self):
        self.results = deque(maxlen=500)
        self.stumbles = deque(maxlen=500)
        self.knowledge_results = {level: deque(maxlen=500) for level in KNOWLEDGE_LEVELS}
        self.descents = deque(maxlen=500)
        self.upper_results = deque(maxlen=500)
        self.episodes = 0
        self.exits = 0
        self.reshuffles = 0
        self.multifloor = False
        self.active_fraction = 0.0
        self.active_count = 0
        self.last_extrinsic_mean = 0.0
        self.last_curiosity_mean = 0.0
        self.last_curiosity_loss = 0.0
        self.slot_count = 0
        self.last_infos = []

    def note_step(self, infos, dones, active):
        self.last_infos = infos
        self.slot_count = len(active)
        self.active_count = int(np.sum(active))
        self.active_fraction = float(np.mean(active)) if len(active) else 0.0
        if infos and any(info.get("multifloor") for info in infos):
            self.multifloor = True
        for index, done in enumerate(dones):
            if not done or not active[index]:
                continue
            info = infos[index] if index < len(infos) and infos[index] else {}
            result = str(info.get("last_result", ""))
            if result == "reshuffle":
                self.reshuffles += 1
                continue
            self.episodes += 1
            self.exits += result == "exit"
            self.results.append(result)
            self.stumbles.append(float(info.get("stumbles", 0)))
            knowledge = info.get("knowledge", "")
            if knowledge in self.knowledge_results:
                self.knowledge_results[knowledge].append(result == "exit")
            self.multifloor = self.multifloor or bool(info.get("multifloor", False))
            self.descents.append(float(info.get("floors_descended", 0)))
            if int(info.get("start_floor", 1) or 1) > 1:
                self.upper_results.append(result == "exit")

    def log(self, writer, timesteps):
        if self.results:
            for outcome in ("exit", "timeout", "off_floor"):
                writer.add_scalar(
                    f"evac/{outcome}_rate",
                    sum(item == outcome for item in self.results) / len(self.results),
                    timesteps,
                )
        for level in KNOWLEDGE_LEVELS:
            recent = self.knowledge_results[level]
            if recent:
                writer.add_scalar(f"evac/exit_rate_{level}", sum(recent) / len(recent), timesteps)
        if self.stumbles:
            writer.add_scalar("evac/stumbles_per_episode", sum(self.stumbles) / len(self.stumbles), timesteps)
        if self.descents:
            writer.add_scalar("evac/floors_descended_per_episode", sum(self.descents) / len(self.descents), timesteps)
        if self.upper_results:
            writer.add_scalar(
                "evac/exit_rate_upper_start",
                sum(self.upper_results) / len(self.upper_results),
                timesteps,
            )
        writer.add_scalar("evac/active_fraction", self.active_fraction, timesteps)
        infos = self.last_infos
        if infos:
            writer.add_scalar(
                "evac/curriculum_level",
                sum(info.get("curriculum_level", 0) for info in infos) / len(infos),
                timesteps,
            )

    def line(self, timesteps, started, start_steps):
        rate = sum(item == "exit" for item in self.results) / max(len(self.results), 1)
        stumble_avg = sum(self.stumbles) / max(len(self.stumbles), 1)
        by_knowledge = " ".join(
            f"{level[:3]} {sum(self.knowledge_results[level]) / len(self.knowledge_results[level]):.0%}"
            if self.knowledge_results[level] else f"{level[:3]} -"
            for level in KNOWLEDGE_LEVELS
        )
        infos = self.last_infos
        levels = [info.get("curriculum_level", 0) for info in infos]
        top = infos[0].get("curriculum_max", 0) if infos else 0
        elapsed = max(time.monotonic() - started, 1e-6)
        sps = (timesteps - start_steps) / elapsed
        floors = ""
        if self.multifloor:
            descent_avg = sum(self.descents) / max(len(self.descents), 1)
            upper = (
                f"{sum(self.upper_results) / len(self.upper_results):.0%} of {len(self.upper_results)}"
                if self.upper_results else "-"
            )
            riders = sum(1 for info in infos if info.get("on_stair"))
            total = sum(int(info.get("total_descended", 0)) for info in infos)
            floors = (
                f"  floors_descended/ep {descent_avg:.2f}  floors_descended_total {total}  "
                f"upper-floor-start exits {upper}  on stairs now {riders}"
            )
        reshuffle = f"  reshuffles {self.reshuffles}" if self.reshuffles else ""
        curiosity_txt = f"  ext_rew {self.last_extrinsic_mean:.4f}  int_curiosity {self.last_curiosity_mean:.4f}  rnd_loss {self.last_curiosity_loss:.4f}"
        return (
            f"[evac] steps {timesteps}  episodes {self.episodes}  exits {self.exits}  "
            f"recent success {rate:.0%} ({by_knowledge})  stumbles/ep {stumble_avg:.2f}  "
            f"active {self.active_count}/{self.slot_count}  "
            f"curriculum {min(levels, default=0)}-{max(levels, default=0)}/{top}  {sps:.0f} steps/s"
            f"{curiosity_txt}{reshuffle}{floors}"
        )


def collect_rollout(env, model, obs, critic, h_actor, h_critic, n_steps, seq_len, stats, curiosity=None, curiosity_coef=0.0):
    device = obs.device
    n_env = obs.shape[0]
    obs_buf = []
    critic_buf = []
    action_buf = []
    logp_buf = []
    value_buf = []
    reward_buf = []
    ext_rew_sum = 0.0
    int_rew_sum = 0.0
    rew_steps = 0
    done_buf = []
    h_actor_buf = []
    h_critic_buf = []
    for t in range(n_steps):
        if t % seq_len == 0:
            h_actor_buf.append(h_actor.detach().clone())
            h_critic_buf.append(h_critic.detach().clone())
        with torch.no_grad():
            mean, h_actor_new = model.actor_step(obs, h_actor)
            value, h_critic_new = model.critic_step(obs, critic, h_critic)
            dist = model.action_dist(mean)
            raw = dist.sample()
            logp = dist.log_prob(raw).sum(-1)
        env_action = raw.detach().clamp(-1.0, 1.0).cpu().numpy().astype(np.float32)
        next_dict, rewards, dones, infos = env.step(env_action)
        next_obs, next_critic = obs_to_tensors(next_dict, device)
        if next_obs.shape[0] != n_env or next_critic.shape[-1] != CRITIC_SIZE:
            raise RuntimeError("Godot step returned an unexpected observation shape")
        done_np = np.asarray(dones, dtype=np.bool_).reshape(n_env)
        reward_np = np.asarray(rewards, dtype=np.float32).reshape(n_env)
        active_np = (critic[:, 0] > 0.5).detach().cpu().numpy()
        stats.note_step(infos, done_np, active_np)
        done_t = torch.as_tensor(done_np, device=device, dtype=obs.dtype)
        obs_buf.append(obs)
        critic_buf.append(critic)
        action_buf.append(raw.detach())
        logp_buf.append(logp.detach())
        value_buf.append(value.detach())
        ext_t = torch.as_tensor(reward_np, device=device)
        if curiosity is not None and curiosity_coef > 0.0:
            active_f = (critic[:, 0] > 0.5).to(dtype=obs.dtype)
            int_t = curiosity.bonus(model.obs_rms.normalize(next_obs)) * active_f
            total_rew = ext_t + float(curiosity_coef) * int_t
            int_rew_sum += float(int_t.mean().item())
        else:
            total_rew = ext_t
        ext_rew_sum += float(ext_t.mean().item())
        rew_steps += 1
        reward_buf.append(total_rew)
        done_buf.append(done_t)
        h_actor = h_actor_new.detach() * (1.0 - done_t).unsqueeze(-1)
        h_critic = h_critic_new.detach() * (1.0 - done_t).unsqueeze(-1)
        obs = next_obs
        critic = next_critic
    with torch.no_grad():
        last_value, _unused = model.critic_step(obs, critic, h_critic)
    rewards_t = torch.stack(reward_buf, dim=0)
    values_t = torch.stack(value_buf, dim=0)
    dones_t = torch.stack(done_buf, dim=0)
    advantages, returns = compute_gae(rewards_t, values_t, dones_t, last_value.detach())
    obs_t = torch.stack(obs_buf, dim=0)
    critic_t = torch.stack(critic_buf, dim=0)
    active = critic_t[..., 0] > 0.5
    advantages = normalize_advantages(advantages, active)
    batch = {
        "obs": pack_time(obs_t, seq_len),
        "critic": pack_time(critic_t, seq_len),
        "actions": pack_time(torch.stack(action_buf, dim=0), seq_len),
        "old_logp": pack_time(torch.stack(logp_buf, dim=0), seq_len),
        "old_values": pack_time(values_t, seq_len),
        "returns": pack_time(returns, seq_len),
        "advantages": pack_time(advantages, seq_len),
        "dones": pack_time(dones_t, seq_len),
        "h_actor": pack_hidden(h_actor_buf),
        "h_critic": pack_hidden(h_critic_buf),
        "raw_obs": obs_t,
        "raw_critic": critic_t,
        "raw_active": active,
        "extrinsic_mean": ext_rew_sum / max(rew_steps, 1),
        "curiosity_mean": int_rew_sum / max(rew_steps, 1),
    }
    return batch, obs, critic, h_actor, h_critic


def apply_normalizer_update(model, batch):
    model.obs_rms.update(batch["raw_obs"], batch["raw_active"])
    model.critic_obs_rms.update(batch["raw_obs"], batch["raw_active"])
    model.critic_priv_rms.update(batch["raw_critic"], batch["raw_active"])


def checkpoint_prefix(save_path):
    if os.path.abspath(save_path) == os.path.abspath(DEFAULT_SAVE):
        return "evac_v5"
    return "evac_" + os.path.splitext(os.path.basename(save_path))[0]


def policy_json_path(path):
    root, _ext = os.path.splitext(path)
    return root + ".json"


def save_checkpoint(model, optimizer, timesteps, path, checkpoint_dir=None, label=None):
    directory = os.path.dirname(os.path.abspath(path))
    if directory:
        os.makedirs(directory, exist_ok=True)
    payload = {
        "format": "evac_recurrent_v1_train",
        "model": model.state_dict(),
        "optimizer": optimizer.state_dict(),
        "timesteps": int(timesteps),
    }
    torch.save(payload, path)
    export_actor_json(model, policy_json_path(path))
    if checkpoint_dir is not None and label is not None:
        os.makedirs(checkpoint_dir, exist_ok=True)
        copy_path = os.path.join(checkpoint_dir, f"{checkpoint_prefix(path)}_{label}.pt")
        torch.save(payload, copy_path)
        export_actor_json(model, policy_json_path(copy_path))
    return policy_json_path(path)


def load_checkpoint(path, model, optimizer, device):
    try:
        ckpt = torch.load(path, map_location=device, weights_only=False)
    except TypeError:
        ckpt = torch.load(path, map_location=device)
    if isinstance(ckpt, dict) and "model" in ckpt:
        model.load_state_dict(ckpt["model"])
        if optimizer is not None and "optimizer" in ckpt:
            optimizer.load_state_dict(ckpt["optimizer"])
        return int(ckpt.get("timesteps", 0))
    model.load_state_dict(ckpt)
    return 0


def is_legacy(path):
    if path is None:
        return False
    real = os.path.realpath(os.path.expanduser(path))
    return real in LEGACY_MODELS or real.endswith(".zip")


def build_parser():
    parser = argparse.ArgumentParser()
    parser.add_argument("--save", default=DEFAULT_SAVE)
    parser.add_argument("--building", default=None)
    parser.add_argument("--buildings", default=None)
    parser.add_argument("--multifloor", choices=("auto", "0", "1"), default="auto")
    parser.add_argument("--rotate", default="random")
    parser.add_argument("--mirror", default="random")
    parser.add_argument("--block-exits", type=int, default=1)
    parser.add_argument("--random-agents", type=int, default=1)
    parser.add_argument("--spawn-floors", default="all")
    parser.add_argument("--spread-floors", type=int, default=1)
    parser.add_argument("--reshuffle-episodes", type=int, default=400)
    parser.add_argument("--curriculum", type=int, default=1)
    parser.add_argument("--no-curriculum", action="store_true")
    parser.add_argument("--resume", default=None)
    parser.add_argument("--fresh", action="store_true")
    parser.add_argument("--steps", type=int, default=5_000_000)
    parser.add_argument("--minutes", type=float, default=None)
    parser.add_argument("--envs", type=int, default=16)
    parser.add_argument("--agents", type=int, default=24)
    parser.add_argument("--watch", type=int, default=0)
    parser.add_argument("--floor", type=int, default=0)
    parser.add_argument("--speedup", type=float, default=40)
    parser.add_argument("--port", type=int, default=GodotEnv.DEFAULT_PORT)
    parser.add_argument("--checkpoint-dir", default=DEFAULT_CHECKPOINTS)
    parser.add_argument("--episode-steps", type=int, default=400)
    parser.add_argument("--n-steps", type=int, default=128)
    parser.add_argument("--seq-len", type=int, default=32)
    parser.add_argument("--batch-size", type=int, default=4096)
    parser.add_argument("--lr", "--learning-rate", dest="lr", type=float, default=3e-4)
    parser.add_argument("--device", default="cuda")
    parser.add_argument("--curiosity-coef", type=float, default=0.02)
    parser.add_argument("--train-signs", type=float, default=0.5)
    parser.add_argument("--train-fire", type=float, default=0.35)
    parser.add_argument("--train-breach", type=float, default=0.25)
    parser.add_argument("--holdout-buildings", default="auto")
    parser.add_argument("--seed", type=int, default=0)
    return parser


def resolve_holdout_buildings(spec):
    text = str(spec or "").strip()
    if not text or text.lower() == "none":
        return []
    if text.lower() == "auto":
        if not os.path.exists(HOLDOUT_PATH):
            return []
        with open(HOLDOUT_PATH, "r", encoding="utf-8") as fh:
            data = json.load(fh)
        items = data.get("holdout_buildings", []) if isinstance(data, dict) else data
        return [str(x).strip() for x in items if str(x).strip()]
    return [p.strip() for p in text.split(",") if p.strip()]


def extra_args_from(args):
    curriculum = 0 if args.no_curriculum else int(args.curriculum)
    extra = {
        "rotate": args.rotate,
        "mirror": args.mirror,
        "block_exits": int(args.block_exits),
        "random_agents": int(args.random_agents),
        "spawn_floors": args.spawn_floors,
        "spread_floors": int(args.spread_floors),
        "reshuffle_episodes": int(args.reshuffle_episodes),
        "curriculum": curriculum,
        "floor": int(args.floor),
        "episode_steps": int(args.episode_steps),
        "agents": int(args.agents),
        "train_signs": max(0.0, min(1.0, float(args.train_signs))),
        "train_fire": max(0.0, min(1.0, float(args.train_fire))),
        "train_breach": max(0.0, min(1.0, float(args.train_breach))),
    }
    holdout = resolve_holdout_buildings(args.holdout_buildings)
    if holdout:
        extra["exclude_buildings"] = ",".join(holdout)
    if args.building:
        extra["building"] = godot_building(args.building)
    if args.buildings:
        extra["buildings"] = args.buildings
    elif not args.building:
        extra["buildings"] = "all"
    if args.multifloor != "auto":
        extra["multifloor"] = args.multifloor
    for key, value in extra.items():
        if " " in godot_text(value):
            raise SystemExit(f"--{key} must not contain spaces")
    return extra


def make_env(args):
    return EvacVecEnv(
        env_path=ENV_PATH,
        n_parallel=args.envs,
        seed=args.seed,
        port=args.port,
        show_window=False,
        speedup=args.speedup,
        watch=args.watch,
        extra_args=extra_args_from(args),
    )


def check_spaces(env, obs, critic):
    action_shape = tuple(env.action_space.shape)
    if action_shape != (ACTION_SIZE,):
        raise SystemExit(f"expected a Box({ACTION_SIZE}) action, Godot reported {env.action_space}")
    if obs.shape[-1] != OBS_SIZE or critic.shape[-1] != CRITIC_SIZE:
        raise SystemExit(
            f"expected obs {OBS_SIZE} and critic {CRITIC_SIZE}, got {tuple(obs.shape)} and {tuple(critic.shape)}"
        )
    if obs.shape[0] != env.num_envs:
        raise SystemExit(f"observation batch {obs.shape[0]} does not match num_envs {env.num_envs}")


def train_loop(env, model, optimizer, args, writer, timesteps, on_ready=None):
    device = next(model.parameters()).device
    obs, critic = obs_to_tensors(env.reset(), device)
    check_spaces(env, obs, critic)
    if on_ready is not None:
        on_ready()
    h_actor, h_critic = model.initial_hidden(env.num_envs, device=device)
    stats = EvacStats()
    curiosity = RNDCuriosity(OBS_SIZE).to(device) if args.curiosity_coef > 0.0 else None
    started = time.monotonic()
    start_steps = timesteps
    limit = args.minutes * 60.0 if args.minutes is not None and args.minutes > 0 else None
    target = UNLIMITED_STEPS if limit is not None else args.steps
    next_report = timesteps + REPORT_EVERY
    next_ckpt = timesteps + CHECKPOINT_EVERY
    minibatch = max(1, int(args.batch_size / args.seq_len))
    while timesteps < target:
        if limit is not None and time.monotonic() - started >= limit:
            print(f"Time limit of {limit / 60.0:.1f} minutes reached, stopping.", flush=True)
            break
        batch, obs, critic, h_actor, h_critic = collect_rollout(
            env, model, obs, critic, h_actor, h_critic, args.n_steps, args.seq_len, stats,
            curiosity=curiosity, curiosity_coef=args.curiosity_coef,
        )
        metrics = ppo_update(
            model, optimizer,
            batch["obs"], batch["critic"], batch["actions"], batch["old_logp"], batch["old_values"],
            batch["returns"], batch["advantages"], batch["dones"], batch["h_actor"], batch["h_critic"],
            epochs=EPOCHS, minibatch_size=minibatch,
        )
        rnd_loss = curiosity.update(model.obs_rms.normalize(batch["raw_obs"]), batch["raw_active"]) if curiosity is not None else 0.0
        stats.last_extrinsic_mean = batch["extrinsic_mean"]
        stats.last_curiosity_mean = batch["curiosity_mean"]
        stats.last_curiosity_loss = rnd_loss
        apply_normalizer_update(model, batch)
        timesteps += env.num_envs * args.n_steps
        if writer is not None:
            for key, value in metrics.items():
                writer.add_scalar(f"train/{key}", value, timesteps)
            writer.add_scalar("train/learning_rate", optimizer.param_groups[0]["lr"], timesteps)
            writer.add_scalar("train/extrinsic_reward", stats.last_extrinsic_mean, timesteps)
            writer.add_scalar("train/curiosity_reward", stats.last_curiosity_mean, timesteps)
            writer.add_scalar("train/curiosity_loss", stats.last_curiosity_loss, timesteps)
            stats.log(writer, timesteps)
            writer.flush()
        if timesteps >= next_report:
            next_report += REPORT_EVERY
            print(stats.line(timesteps, started, start_steps), flush=True)
        if timesteps >= next_ckpt:
            next_ckpt += CHECKPOINT_EVERY
            json_path = save_checkpoint(
                model, optimizer, timesteps, args.save, args.checkpoint_dir, timesteps,
            )
            print(f"checkpoint at {timesteps} steps -> {args.save} and {json_path}", flush=True)
    print(stats.line(timesteps, started, start_steps), flush=True)
    return timesteps


def main():
    parser = build_parser()
    args = parser.parse_args()
    if not 1 <= args.agents <= MAX_AGENTS:
        parser.error(f"--agents must be between 1 and {MAX_AGENTS}")
    if args.envs < 1:
        parser.error("--envs must be at least 1")
    if args.n_steps < 1 or args.seq_len < 1:
        parser.error("--n-steps and --seq-len must be positive")
    if args.n_steps % args.seq_len != 0:
        parser.error("--n-steps must be divisible by --seq-len")
    if args.watch < 0:
        parser.error("--watch must be >= 0")
    args.watch = min(args.watch, args.envs)
    args.save = os.path.abspath(os.path.expanduser(args.save))
    args.checkpoint_dir = os.path.abspath(os.path.expanduser(args.checkpoint_dir))
    if args.resume:
        args.resume = os.path.abspath(os.path.expanduser(args.resume))
    if is_legacy(args.save):
        raise SystemExit(f"Refusing to overwrite {args.save}: it belongs to an older agent.")
    resume_path = None
    if not args.fresh:
        resume_path = args.resume or (args.save if os.path.exists(args.save) else None)
    if is_legacy(resume_path):
        raise SystemExit(f"Refusing to load {resume_path}: it was trained with an older observation space.")
    if args.device == "cuda" and not torch.cuda.is_available():
        raise SystemExit("CUDA was requested but is not available. Pass --device cpu to train without it.")
    device = torch.device(args.device)
    torch.manual_seed(args.seed)
    np.random.seed(args.seed)
    torch.set_num_threads(4)
    env = None
    writer = None
    model = None
    optimizer = None
    timesteps = 0
    ready = False
    try:
        env = make_env(args)
        if len(env.envs) != args.envs:
            raise SystemExit(f"launched {len(env.envs)} Godot processes, expected {args.envs}")
        model = EvacActorCritic().to(device)
        optimizer = torch.optim.Adam(model.parameters(), lr=args.lr, eps=1e-5)
        if resume_path:
            timesteps = load_checkpoint(resume_path, model, optimizer, device)
            for group in optimizer.param_groups:
                group["lr"] = args.lr
            print(f"Continuing from {resume_path} at {timesteps} steps")
        else:
            print("Starting a fresh model")
        os.makedirs(LOG_DIR, exist_ok=True)
        writer = SummaryWriter(LOG_DIR)
        launched = ", ".join(f"{key}={godot_text(value)}" for key, value in extra_args_from(args).items())
        print(
            f"Training the evacuation agent: {args.envs} Godot processes x {args.agents} agents "
            f"= {env.num_envs} slots on {device}",
            flush=True,
        )
        print(f"Godot args: {launched}", flush=True)
        print(f"Saving to {args.save}, checkpoints in {args.checkpoint_dir}, tensorboard {LOG_DIR}", flush=True)

        def mark_ready():
            nonlocal ready
            ready = True

        timesteps = train_loop(env, model, optimizer, args, writer, timesteps, mark_ready)
    except KeyboardInterrupt:
        print("Interrupted, saving...", flush=True)
    finally:
        if ready and model is not None and optimizer is not None:
            json_path = save_checkpoint(model, optimizer, timesteps, args.save, args.checkpoint_dir, f"final_{timesteps}")
            print(f"Saved to {args.save} and viewer policy {json_path}", flush=True)
        if writer is not None:
            writer.close()
        if env is not None:
            env.close()


if __name__ == "__main__":
    main()
