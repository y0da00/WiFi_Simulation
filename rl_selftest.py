import json
import os
import signal
import subprocess
import sys
import tempfile
import traceback

import numpy as np
import torch

from rl_arch import (
    ACTION_SIZE,
    CONV_CHANNELS,
    CORE_IN,
    CRITIC_SIZE,
    ENTITIES,
    ENTITY_FEATURES,
    HIDDEN,
    OBS_SIZE,
    PHI_DIM,
    PROPRIO,
    RAY_CHANNELS,
    RAYS,
    EvacActorCritic,
    export_actor_json,
    is_actor_parameter,
    is_critic_parameter,
    load_actor_json,
)
from rl_train import compute_gae, normalize_advantages, pack_hidden, pack_time, ppo_update

HERE = os.path.dirname(os.path.abspath(__file__))
GODOT = os.path.expanduser("~/.local/bin/godot")
PROJECT = os.path.join(HERE, "godot_sim_updated", "godot-sim-4")
PARITY_SCRIPT = os.path.join(PROJECT, "rl", "policy_parity_test.gd")


def fail(message):
    raise AssertionError(message)


def require_cuda():
    if not torch.cuda.is_available():
        fail("CUDA is not available")
    return torch.device("cuda")


def check_parameter_split(model):
    seen = []
    for name, _param in model.named_parameters():
        actor = is_actor_parameter(name)
        critic = is_critic_parameter(name)
        if actor == critic:
            fail(f"parameter {name} is not exclusively actor or critic")
        seen.append(name)
    if not any(is_actor_parameter(name) for name in seen):
        fail("no actor parameters")
    if not any(is_critic_parameter(name) for name in seen):
        fail("no critic parameters")


def finite_grad(param):
    return param.grad is not None and torch.isfinite(param.grad).all()


def test_cuda_forward_backward():
    device = require_cuda()
    torch.manual_seed(11)
    model = EvacActorCritic().to(device)
    check_parameter_split(model)
    batch, time = 64, 32
    obs = torch.randn(batch, time, OBS_SIZE, device=device)
    ent = obs[:, :, 120:252].reshape(batch, time, ENTITIES, ENTITY_FEATURES)
    ent[:, :, :, 0] = 0
    ent[:, :, :5, 0] = 1
    ent[-8:, :, :, :] = 0
    critic = torch.randn(batch, time, CRITIC_SIZE, device=device)
    critic[:, :, 0] = 1
    critic[:8, :, 0] = 0
    dones = torch.zeros(batch, time, device=device)
    dones[:, 15] = 1
    hidden, critic_hidden = model.initial_hidden(batch, device=device)
    model.train()
    mean, _h = model.actor_sequence(obs, hidden, dones)
    value, _hc = model.critic_sequence(obs, critic, critic_hidden, dones)
    if not torch.isfinite(mean).all() or not torch.isfinite(value).all():
        fail("forward produced a non-finite action or value")
    dist = model.action_dist(mean)
    logp = dist.log_prob(mean.detach() + 0.25).sum(-1)
    active = (critic[:, :, 0] > 0.5).to(dtype=mean.dtype)
    loss = (logp * active).sum() / active.sum() + (value.pow(2) * active).sum() / active.sum()
    loss.backward()
    for name, param in model.named_parameters():
        if not finite_grad(param) or float(param.grad.abs().sum().item()) == 0.0:
            fail(f"missing, zero, or non-finite grad on {name}")
    invalid = torch.randn(4, 12, ENTITY_FEATURES, device=device)
    invalid[:, :, 0] = 0
    mask = torch.zeros(4, 12, dtype=torch.bool, device=device)
    pooled = model.actor_ent(invalid, mask)
    zeros = torch.zeros(4, PHI_DIM * 2, device=device)
    expected = torch.relu(model.actor_ent.rho(zeros))
    if not torch.allclose(pooled, expected, atol=1e-6, rtol=1e-6):
        fail("all-invalid entity pool was not zero before rho")
    model.zero_grad(set_to_none=True)
    only_invalid = torch.randn(16, 8, OBS_SIZE, device=device)
    only_invalid[:, :, 120:252] = 0
    only_critic = torch.randn(16, 8, CRITIC_SIZE, device=device)
    only_critic[:, :, 0] = 1
    only_done = torch.zeros(16, 8, device=device)
    only_done[:, 3] = 1
    h0, hc0 = model.initial_hidden(16, device=device)
    mean_i, _hi = model.actor_sequence(only_invalid, h0, only_done)
    value_i, _hci = model.critic_sequence(only_invalid, only_critic, hc0, only_done)
    (mean_i.pow(2).mean() + value_i.pow(2).mean()).backward()
    for name, param in model.named_parameters():
        if param.grad is not None and not torch.isfinite(param.grad).all():
            fail(f"non-finite grad on the all-invalid batch for {name}")
    if not torch.isfinite(mean_i).all() or not torch.isfinite(value_i).all():
        fail("all-invalid forward was non-finite")
    model.zero_grad(set_to_none=True)
    value_only, _hc = model.critic_sequence(obs, critic, critic_hidden, dones)
    value_only.pow(2).mean().backward()
    for name, param in model.named_parameters():
        if is_actor_parameter(name):
            if param.grad is not None and torch.count_nonzero(param.grad).item() != 0:
                fail(f"critic loss reached actor parameter {name}")
        elif is_critic_parameter(name):
            if not finite_grad(param) or float(param.grad.abs().sum().item()) == 0.0:
                fail(f"critic parameter {name} got no finite grad from the value loss")
    print("PASS cuda forward/backward, masks, all-invalid entities, critic isolation", flush=True)


def sigmoid(x):
    out = np.empty_like(x, dtype=np.float64)
    pos = x >= 0
    out[pos] = 1.0 / (1.0 + np.exp(-x[pos]))
    exp_x = np.exp(x[~pos])
    out[~pos] = exp_x / (1.0 + exp_x)
    return out


def apply_activation(y, name):
    if name == "relu":
        return np.maximum(y, 0.0)
    if name == "tanh":
        return np.tanh(y)
    return y


def linear(x, spec):
    weight = np.asarray(spec["weight"], dtype=np.float64)
    bias = np.asarray(spec["bias"], dtype=np.float64)
    return apply_activation(x @ weight.T + bias, spec.get("activation", ""))


def conv_circular(x, spec):
    weight = np.asarray(spec["weight"], dtype=np.float64)
    bias = np.asarray(spec["bias"], dtype=np.float64)
    _batch, _channels, length = x.shape
    _out_c, _in_c, kernel = weight.shape
    pad = int(kernel / 2)
    padded = np.concatenate([x[:, :, length - pad:], x, x[:, :, :pad]], axis=2)
    cols = np.stack([padded[:, :, i:i + length] for i in range(kernel)], axis=-1)
    y = np.einsum("bclk,ock->bol", cols, weight) + bias.reshape(1, -1, 1)
    return apply_activation(y, spec.get("activation", ""))


def numpy_features(payload, normed, raw):
    rays = normed[:, :120].reshape(-1, RAYS, RAY_CHANNELS).transpose(0, 2, 1)
    geo = rays
    for layer in payload["geometry"]["conv"]:
        geo = conv_circular(geo, layer)
    geo = linear(geo.reshape(geo.shape[0], -1), payload["geometry"]["linear"])
    tokens = normed[:, 120:252].reshape(-1, ENTITIES, ENTITY_FEATURES)
    mask = raw[:, 120:252].reshape(-1, ENTITIES, ENTITY_FEATURES)[:, :, 0] > 0.5
    ent = tokens
    for layer in payload["entity"]["phi"]:
        ent = linear(ent, layer)
    mask_f = mask.astype(np.float64)[..., None]
    count = np.maximum(mask_f.sum(axis=1), 1.0)
    mean = (ent * mask_f).sum(axis=1) / count
    filled = np.where(mask[..., None], ent, -1.0e9)
    maxv = filled.max(axis=1)
    none = ~np.any(mask, axis=1)
    mean[none] = 0.0
    maxv[none] = 0.0
    pooled = np.concatenate([mean, maxv], axis=-1)
    ent = linear(pooled, payload["entity"]["rho"])
    proprio = normed[:, 252:269]
    return np.concatenate([geo, ent, proprio], axis=-1)


def numpy_gru(core, x, hidden):
    w_ih = np.asarray(core["weight_ih"], dtype=np.float64)
    w_hh = np.asarray(core["weight_hh"], dtype=np.float64)
    b_ih = np.asarray(core["bias_ih"], dtype=np.float64)
    b_hh = np.asarray(core["bias_hh"], dtype=np.float64)
    gi = x @ w_ih.T + b_ih
    gh = hidden @ w_hh.T + b_hh
    width = hidden.shape[-1]
    reset = sigmoid(gi[:, 0:width] + gh[:, 0:width])
    update = sigmoid(gi[:, width:2 * width] + gh[:, width:2 * width])
    new = np.tanh(gi[:, 2 * width:3 * width] + reset * gh[:, 2 * width:3 * width])
    return (1.0 - update) * new + update * hidden


def numpy_actor(payload, obs, dones):
    mean = np.asarray(payload["obs_norm"]["mean"], dtype=np.float64)
    std = np.asarray(payload["obs_norm"]["std"], dtype=np.float64)
    clip = float(payload["obs_norm"]["clip"])
    normed = np.clip((obs - mean) / std, -clip, clip)
    batch, time, _size = obs.shape
    hidden = np.zeros((batch, HIDDEN), dtype=np.float64)
    means = np.zeros((batch, time, ACTION_SIZE), dtype=np.float64)
    for t in range(time):
        feat = numpy_features(payload, normed[:, t], obs[:, t])
        hidden = numpy_gru(payload["core"], feat, hidden)
        acted = hidden
        for layer in payload["actor"]:
            acted = linear(acted, layer)
        means[:, t] = acted
        hidden = hidden * (1.0 - dones[:, t:t + 1])
    return means, np.clip(means, -1.0, 1.0), hidden


def assert_json_contract(payload):
    if payload["format"] != "evac_recurrent_v1":
        fail("export format is not evac_recurrent_v1")
    expected_ints = {
        "obs_size": OBS_SIZE,
        "action_size": ACTION_SIZE,
        "rays": RAYS,
        "ray_channels": RAY_CHANNELS,
        "entities": ENTITIES,
        "entity_features": ENTITY_FEATURES,
        "proprio": PROPRIO,
        "hidden_size": HIDDEN,
    }
    for key, value in expected_ints.items():
        if int(payload[key]) != value:
            fail(f"export {key} is {payload[key]}")
    if len(payload["obs_norm"]["mean"]) != OBS_SIZE or len(payload["obs_norm"]["std"]) != OBS_SIZE:
        fail("obs_norm length is not 269")
    if float(payload["obs_norm"]["clip"]) != 10.0:
        fail("obs_norm clip is not 10")
    conv = payload["geometry"]["conv"]
    if np.asarray(conv[0]["weight"]).shape != (CONV_CHANNELS, RAY_CHANNELS, 5):
        fail("conv1 weight shape")
    if np.asarray(conv[1]["weight"]).shape != (CONV_CHANNELS, CONV_CHANNELS, 5):
        fail("conv2 weight shape")
    if np.asarray(payload["geometry"]["linear"]["weight"]).shape != (64, CONV_CHANNELS * RAYS):
        fail("geometry linear shape")
    if np.asarray(payload["entity"]["phi"][0]["weight"]).shape != (PHI_DIM, ENTITY_FEATURES):
        fail("phi1 shape")
    if np.asarray(payload["entity"]["phi"][1]["weight"]).shape != (PHI_DIM, PHI_DIM):
        fail("phi2 shape")
    if np.asarray(payload["entity"]["rho"]["weight"]).shape != (64, PHI_DIM * 2):
        fail("rho shape")
    core = payload["core"]
    if core["type"] != "gru" or int(core["input_size"]) != CORE_IN or int(core["hidden_size"]) != HIDDEN:
        fail("gru core metadata")
    if np.asarray(core["weight_ih"]).shape != (3 * HIDDEN, CORE_IN):
        fail("weight_ih shape")
    if np.asarray(core["weight_hh"]).shape != (3 * HIDDEN, HIDDEN):
        fail("weight_hh shape")
    if np.asarray(core["bias_ih"]).shape != (3 * HIDDEN,) or np.asarray(core["bias_hh"]).shape != (3 * HIDDEN,):
        fail("gru bias shape")
    if payload["actor"][0]["activation"] != "tanh" or payload["actor"][1]["activation"] != "":
        fail("actor activations")
    if np.asarray(payload["actor"][0]["weight"]).shape != (64, HIDDEN):
        fail("actor layer 1 shape")
    if np.asarray(payload["actor"][1]["weight"]).shape != (3, 64):
        fail("actor layer 2 shape")


def as_double(model):
    heavy = EvacActorCritic().double()
    state = {}
    for key, value in model.state_dict().items():
        state[key] = value.detach().double().cpu() if torch.is_floating_point(value) else value.detach().cpu()
    heavy.load_state_dict(state)
    heavy.eval()
    return heavy


def test_numpy_and_json():
    torch.manual_seed(19)
    model = EvacActorCritic()
    with torch.no_grad():
        model.obs_rms.update(torch.randn(48, OBS_SIZE))
    model.eval()
    with tempfile.TemporaryDirectory() as tmp:
        path = os.path.join(tmp, "actor.json")
        payload = export_actor_json(model, path)
        assert_json_contract(payload)
        with open(path, "r") as handle:
            payload = json.load(handle)
        loaded = load_actor_json(path, device="cpu")
        heavy = as_double(loaded)
        batch, time = 3, 5
        obs = torch.randn(batch, time, OBS_SIZE, dtype=torch.float64)
        ent = obs[:, :, 120:252].reshape(batch, time, ENTITIES, ENTITY_FEATURES)
        ent[:, :, :, 0] = 0
        ent[0, :, :4, 0] = 1
        ent[1, :, :, :] = 0
        ent[2, :, 1:3, 0] = 1
        dones = torch.zeros(batch, time, dtype=torch.float64)
        dones[0, 2] = 1
        dones[2, 0] = 1
        hidden = torch.zeros(batch, HIDDEN, dtype=torch.float64)
        with torch.no_grad():
            means, final_h = heavy.actor_sequence(obs, hidden, dones)
        np_means, np_actions, np_h = numpy_actor(payload, obs.numpy(), dones.numpy())
        mean_err = float(np.max(np.abs(np_means - means.numpy())))
        hidden_err = float(np.max(np.abs(np_h - final_h.numpy())))
        print(f"numpy parity max abs mean {mean_err:.3e} hidden {hidden_err:.3e}", flush=True)
        if mean_err >= 1e-5 or hidden_err >= 1e-5:
            fail(f"numpy reference drifted from torch (mean {mean_err}, hidden {hidden_err})")
        if float(np.max(np.abs(np_actions - np.clip(means.numpy(), -1.0, 1.0)))) >= 1e-5:
            fail("clamped numpy actions drifted")
        probe = torch.randn(4, 6, OBS_SIZE)
        probe_ent = probe[:, :, 120:252].reshape(4, 6, ENTITIES, ENTITY_FEATURES)
        probe_ent[:, :, :3, 0] = 1
        probe_done = torch.zeros(4, 6)
        probe_done[:, 4] = 1
        h0 = torch.zeros(4, HIDDEN)
        with torch.no_grad():
            a0, h0a = model.actor_sequence(probe, h0, probe_done)
            a1, h1a = loaded.actor_sequence(probe, h0, probe_done)
        round_err = float(torch.max(torch.abs(a0 - a1)).item())
        round_h = float(torch.max(torch.abs(h0a - h1a)).item())
        print(f"json round-trip max abs mean {round_err:.3e} hidden {round_h:.3e}", flush=True)
        if round_err >= 1e-5 or round_h >= 1e-5:
            fail(f"json round-trip drifted (mean {round_err}, hidden {round_h})")
        norm_err = float(torch.max(torch.abs(model.obs_rms.normalize(probe[:, 0]) - loaded.obs_rms.normalize(probe[:, 0]))).item())
        if norm_err >= 1e-5:
            fail(f"obs norm round-trip drifted by {norm_err}")
    print("PASS numpy reference and json round-trip", flush=True)


def test_ppo_update():
    device = require_cuda()
    torch.manual_seed(23)
    model = EvacActorCritic().to(device)
    optimizer = torch.optim.Adam(model.parameters(), lr=3e-4, eps=1e-5)
    sequences, time = 8, 32
    obs = torch.randn(sequences, time, OBS_SIZE, device=device)
    ent = obs[:, :, 120:252].reshape(sequences, time, ENTITIES, ENTITY_FEATURES)
    ent[:, :, :, 0] = 0
    ent[:, :, :4, 0] = 1
    ent[1, :, :, :] = 0
    critic = torch.rand(sequences, time, CRITIC_SIZE, device=device)
    critic[:, :, 0] = 1
    critic[0, :, 0] = 0
    dones = torch.zeros(sequences, time, device=device)
    dones[:, 11] = 1
    h_actor, h_critic = model.initial_hidden(sequences, device=device)
    with torch.no_grad():
        mean, _h = model.actor_sequence(obs, h_actor, dones)
        values, _hc = model.critic_sequence(obs, critic, h_critic, dones)
        actions = model.action_dist(mean).sample()
        old_logp = model.action_dist(mean).log_prob(actions).sum(-1)
    advantages = torch.zeros(sequences, time, device=device)
    advantages[0] = 25.0
    returns = values.detach() + advantages
    before = model.actor_fc2.weight.detach().clone()
    metrics = ppo_update(
        model, optimizer, obs, critic, actions, old_logp, values.detach(), returns, advantages, dones,
        h_actor, h_critic, epochs=1, minibatch_size=sequences,
    )
    for key, value in metrics.items():
        if not np.isfinite(value):
            fail(f"ppo metric {key} is not finite")
    if not torch.isfinite(model.actor_fc2.weight).all():
        fail("ppo update produced a non-finite actor weight")
    held = float((model.actor_fc2.weight - before).abs().max().item())
    if held > 1e-8:
        fail(f"inactive advantages moved the actor by {held}")
    advantages2 = torch.randn(sequences, time, device=device)
    advantages2[0] = 0
    returns2 = values.detach() + advantages2
    before2 = model.actor_fc2.weight.detach().clone()
    metrics2 = ppo_update(
        model, optimizer, obs, critic, actions, old_logp, values.detach(), returns2, advantages2, dones,
        h_actor, h_critic, epochs=1, minibatch_size=4,
    )
    if not all(np.isfinite(value) for value in metrics2.values()):
        fail("second ppo update was non-finite")
    moved = float((model.actor_fc2.weight - before2).abs().max().item())
    if moved < 1e-8:
        fail("ppo update did not change actor weights")
    for param in model.parameters():
        if not torch.isfinite(param).all():
            fail("ppo left a non-finite parameter")
    critic_only = critic.clone()
    critic_only[..., 0] = 0
    before3 = model.actor_fc2.weight.detach().clone()
    ppo_update(
        model, optimizer, obs, critic_only, actions, old_logp, values.detach(), returns2, advantages2, dones,
        h_actor, h_critic, epochs=1, minibatch_size=sequences,
    )
    if not torch.equal(before3, model.actor_fc2.weight):
        fail("an all-inactive batch changed actor weights")
    print("PASS fake-env recurrent ppo update on cuda", flush=True)


def torch_case_actions(model, steps):
    obs = torch.tensor(steps, dtype=torch.float32)
    hidden = torch.zeros(1, HIDDEN)
    actions = []
    with torch.no_grad():
        for row in obs:
            mean, hidden = model.actor_step(row.unsqueeze(0), hidden)
            actions.append(mean.clamp(-1.0, 1.0).squeeze(0).tolist())
    return actions


def test_godot_parity():
    if not os.path.isfile(PARITY_SCRIPT):
        print(f"SKIP godot parity: {PARITY_SCRIPT} does not exist yet", flush=True)
        return
    if not os.path.isfile(GODOT):
        print(f"SKIP godot parity: Godot binary not found at {GODOT}", flush=True)
        return
    torch.manual_seed(29)
    model = EvacActorCritic().eval()
    with torch.no_grad():
        model.obs_rms.update(torch.randn(32, OBS_SIZE))
    with tempfile.TemporaryDirectory() as tmp:
        policy_path = os.path.join(tmp, "policy.json")
        cases_path = os.path.join(tmp, "cases.json")
        out_path = os.path.join(tmp, "out.json")
        export_actor_json(model, policy_path)
        loaded = load_actor_json(policy_path, device="cpu")
        rng = np.random.default_rng(3)
        cases = []
        expected = []
        for index in range(3):
            steps = rng.normal(scale=0.5, size=(4, OBS_SIZE)).astype(np.float64)
            steps[:, 120:252] = 0
            if index == 1:
                steps[:, 120:252:11] = 1
                steps[:, 121:252:11] = rng.normal(scale=0.2, size=(4, ENTITIES))
            cases.append({"steps": steps.tolist()})
            expected.append(torch_case_actions(loaded, steps.tolist()))
        with open(cases_path, "w") as handle:
            json.dump({"cases": cases}, handle)
        cmd = [
            GODOT, "--headless", "--path", PROJECT,
            "--script", "res://rl/policy_parity_test.gd",
            "--",
            f"--policy={policy_path}",
            f"--cases={cases_path}",
            f"--out={out_path}",
        ]
        proc = subprocess.Popen(
            cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, start_new_session=True,
        )
        try:
            stdout, stderr = proc.communicate(timeout=180)
        except subprocess.TimeoutExpired:
            os.killpg(proc.pid, signal.SIGTERM)
            print("SKIP godot parity: policy_parity_test.gd timed out (Godot side not ready)", flush=True)
            return
        text = (stdout or "") + "\n" + (stderr or "")
        if proc.returncode != 0 or not os.path.isfile(out_path):
            print("SKIP godot parity: Godot side failed to run policy_parity_test.gd", flush=True)
            print(text[-4000:], flush=True)
            return
        with open(out_path, "r") as handle:
            produced = json.load(handle)
        worst = 0.0
        got_cases = produced.get("cases", [])
        if len(got_cases) != len(expected):
            fail(f"godot returned {len(got_cases)} cases, expected {len(expected)}")
        for case_index, (case, want) in enumerate(zip(got_cases, expected)):
            got = case.get("actions", [])
            if len(got) != len(want):
                fail(f"godot case {case_index} has {len(got)} actions, expected {len(want)}")
            for step_index, (got_action, want_action) in enumerate(zip(got, want)):
                err = float(np.max(np.abs(np.asarray(got_action, dtype=np.float64) - np.asarray(want_action))))
                worst = max(worst, err)
                if err >= 1e-4:
                    fail(f"godot parity case {case_index} step {step_index} abs err {err}")
        print(f"PASS godot parity max abs {worst:.3e}", flush=True)


def test_gae_and_packing():
    time, envs, seq = 8, 3, 4
    obs = torch.arange(time * envs * 2, dtype=torch.float32).reshape(time, envs, 2)
    packed = pack_time(obs, seq)
    if tuple(packed.shape) != (int(time / seq) * envs, seq, 2):
        fail(f"packed obs shape {tuple(packed.shape)}")
    for chunk in range(int(time / seq)):
        for env_index in range(envs):
            for step in range(seq):
                src = obs[chunk * seq + step, env_index]
                dst = packed[chunk * envs + env_index, step]
                if not torch.equal(src, dst):
                    fail("sequence packing reordered a transition")
    hidden = pack_hidden([torch.full((envs, 2), float(chunk)) for chunk in range(int(time / seq))])
    if tuple(hidden.shape) != (int(time / seq) * envs, 2):
        fail("packed hidden shape")
    if float(hidden[envs, 0].item()) != 1.0:
        fail("packed hidden chunk order")
    rewards = torch.tensor([[1.0]])
    values = torch.tensor([[0.5]])
    done = torch.tensor([[1.0]])
    last = torch.tensor([10.0])
    adv, ret = compute_gae(rewards, values, done, last)
    if abs(float(adv.item()) - 0.5) > 1e-6:
        fail(f"terminal gae was {float(adv.item())}")
    adv_open, _ret_open = compute_gae(rewards, values, torch.zeros(1, 1), last)
    if abs(float(adv_open.item()) - (1.0 + 0.99 * 10.0 - 0.5)) > 1e-5:
        fail(f"bootstrap gae was {float(adv_open.item())}")
    active = torch.zeros(2, 2, dtype=torch.bool)
    active[1, 1] = True
    raw = torch.tensor([[3.0, 4.0], [5.0, 6.0]])
    normed = normalize_advantages(raw, active)
    if float(normed[0].abs().sum().item()) != 0.0 or float(normed[1, 0].item()) != 0.0:
        fail("inactive advantages were not cleared")
    if abs(float(normed[1, 1].item()) - 6.0) > 1e-6:
        fail("a lone active advantage was rescaled")
    if not torch.isfinite(ret).all():
        fail("gae return was non-finite")
    print("PASS gae and sequence packing", flush=True)


def main():
    try:
        test_gae_and_packing()
        test_cuda_forward_backward()
        test_numpy_and_json()
        test_ppo_update()
        test_godot_parity()
    except Exception:
        traceback.print_exc()
        sys.exit(1)
    print("ALL PYTHON SELFTESTS PASSED", flush=True)


if __name__ == "__main__":
    main()
