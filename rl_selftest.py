import json
import os
import shutil
import signal
import subprocess
import sys
import tempfile
import traceback

import numpy as np
import torch

from rl_arch import (
    ACTION_SIZE,
    ACTOR_STATE_SIZE,
    ADRENALINE_INDEX,
    CONV_CHANNELS,
    CORE_IN,
    CRITIC_SIZE,
    ENTITIES,
    ENTITY_FEATURES,
    HIDDEN,
    OBS_SIZE,
    ATTN_HEADS,
    ATTN_HEAD_DIM,
    ATTN_SCALE,
    PHI_DIM,
    PLASTIC_DIM,
    PLASTIC_H_MAX,
    PLASTIC_H_SIZE,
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
_LOCAL_GODOT = os.path.expanduser("~/.local/bin/godot")
GODOT = _LOCAL_GODOT if os.path.isfile(_LOCAL_GODOT) else (shutil.which("godot") or _LOCAL_GODOT)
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
    obs[:, :, ADRENALINE_INDEX] = torch.rand(batch, time, device=device)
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
    only_invalid[:, :, ADRENALINE_INDEX] = torch.rand(16, 8, device=device)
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


def test_plasticity_dynamics():
    device = require_cuda()
    torch.manual_seed(37)
    model = EvacActorCritic().to(device).eval()
    obs_low = torch.randn(2, 6, OBS_SIZE, device=device)
    obs_low[:, :, ADRENALINE_INDEX] = 0.05
    obs_high = obs_low.clone()
    obs_high[:, :, ADRENALINE_INDEX] = 0.95
    h0, _ = model.initial_hidden(2, device=device)
    with torch.no_grad():
        mean_low, state_low = model.actor_sequence(obs_low, h0)
        mean_high, state_high = model.actor_sequence(obs_high, h0)
    hebb_low = state_low[:, HIDDEN:]
    hebb_high = state_high[:, HIDDEN:]
    if float(hebb_low.abs().max().item()) <= 1e-6:
        fail("fast weights did not evolve during sequence")
    if float(hebb_low.abs().max().item()) > PLASTIC_H_MAX + 1e-6 or float(hebb_high.abs().max().item()) > PLASTIC_H_MAX + 1e-6:
        fail("fast weights exceeded PLASTIC_H_MAX bound")
    if float((hebb_high - hebb_low).abs().max().item()) <= 1e-5:
        fail("adrenaline did not modulate fast-weight evolution")
    if float((mean_high - mean_low).abs().max().item()) <= 1e-5:
        fail("adrenaline did not affect actor outputs")
    dones = torch.zeros(2, 6, device=device)
    dones[0, 5] = 1.0
    with torch.no_grad():
        _m, state_done = model.actor_sequence(obs_high, h0, dones)
    if float(state_done[0].abs().max().item()) != 0.0:
        fail("done did not reset both GRU hidden state and Hebbian fast weights to zero")
    if float(state_done[1, HIDDEN:].abs().max().item()) <= 1e-6:
        fail("non-done element had its fast weights zeroed")
    obs_elderly = obs_low[:, :1, :].clone()
    obs_elderly[:, :, 270] = 0.65
    obs_elderly[:, :, 271] = 0.65
    obs_elderly[:, :, 272] = 0.60
    obs_elderly[:, :, 273] = 1.25
    obs_athletic = obs_elderly.clone()
    obs_athletic[:, :, 270] = 1.15
    obs_athletic[:, :, 271] = 1.45
    obs_athletic[:, :, 272] = 1.45
    obs_athletic[:, :, 273] = 0.70
    with torch.no_grad():
        m_eld, _ = model.actor_sequence(obs_elderly, h0)
        m_ath, _ = model.actor_sequence(obs_athletic, h0)
    trait_diff = float((m_ath - m_eld).abs().max().item())
    if trait_diff <= 1e-5:
        fail(f"trait conditioning did not change policy output: diff={trait_diff}")
    print(f"PASS plasticity dynamics, adrenaline modulation, bounds, done reset, and trait conditioning (diff={trait_diff:.4f})", flush=True)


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
    attn_spec = payload["entity"].get("attention")
    none = ~np.any(mask, axis=1)
    if attn_spec is not None:
        b = ent.shape[0]
        heads = int(attn_spec["heads"])
        hdim = ent.shape[-1] // heads
        q = np.asarray(attn_spec["query"], dtype=np.float64)
        k = linear(ent, attn_spec["key"]).reshape(b, ENTITIES, heads, hdim)
        v = linear(ent, attn_spec["value"]).reshape(b, ENTITIES, heads, hdim)
        scores = (k * q[None, None, :, :]).sum(axis=-1) * (hdim ** -0.5)
        scores = np.where(mask[:, :, None], scores, -1.0e9)
        scores = scores - scores.max(axis=1, keepdims=True)
        exps = np.where(mask[:, :, None], np.exp(scores), 0.0)
        denom = np.maximum(exps.sum(axis=1, keepdims=True), 1e-30)
        w = np.where(none[:, None, None], 0.0, exps / denom)
        first_pool = (w[:, :, :, None] * v).sum(axis=1).reshape(b, ent.shape[-1])
    else:
        mask_f = mask.astype(np.float64)[..., None]
        count = np.maximum(mask_f.sum(axis=1), 1.0)
        first_pool = (ent * mask_f).sum(axis=1) / count
        first_pool[none] = 0.0
    filled = np.where(mask[..., None], ent, -1.0e9)
    maxv = filled.max(axis=1)
    maxv[none] = 0.0
    pooled = np.concatenate([first_pool, maxv], axis=-1)
    ent = linear(pooled, payload["entity"]["rho"])
    proprio = normed[:, 252:252 + PROPRIO]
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


def numpy_plastic(pl, h, hebb, adrenaline):
    x = linear(h, pl["in_proj"])
    w = np.asarray(pl["base_weight"], dtype=np.float64)
    b = np.asarray(pl["base_bias"], dtype=np.float64)
    alpha = np.asarray(pl["alpha"], dtype=np.float64)
    w_eff = w[None, :, :] + alpha[None, :, :] * hebb
    y = np.tanh(np.einsum("bij,bj->bi", w_eff, x) + b)
    adr = np.clip(adrenaline, 0.0, 1.0)[:, None]
    mod_in = np.concatenate([h, adr], axis=-1)
    mod_w = np.asarray(pl["mod"]["weight"], dtype=np.float64)
    mod_b = np.asarray(pl["mod"]["bias"], dtype=np.float64)
    mod_scale = float(pl["mod_scale"])
    m = mod_scale * np.tanh(mod_in @ mod_w.T + mod_b)
    eta = float(1.0 / (1.0 + np.exp(-float(pl["eta_raw"]))))
    outer = np.einsum("bi,bj->bij", y, x)
    h_max = float(pl["h_max"])
    next_hebb = np.clip(eta * hebb + m[:, :, None] * outer, -h_max, h_max)
    h_out = h + linear(y, pl["out_proj"])
    return h_out, next_hebb


def numpy_actor(payload, obs, dones):
    mean = np.asarray(payload["obs_norm"]["mean"], dtype=np.float64)
    std = np.asarray(payload["obs_norm"]["std"], dtype=np.float64)
    clip = float(payload["obs_norm"]["clip"])
    normed = np.clip((obs - mean) / std, -clip, clip)
    batch, time, _size = obs.shape
    hidden = np.zeros((batch, HIDDEN), dtype=np.float64)
    hebb = np.zeros((batch, PLASTIC_DIM, PLASTIC_DIM), dtype=np.float64)
    means = np.zeros((batch, time, ACTION_SIZE), dtype=np.float64)
    pl = payload["plastic"]
    adr_idx = int(pl["adrenaline_index"])
    for t in range(time):
        feat = numpy_features(payload, normed[:, t], obs[:, t])
        hidden = numpy_gru(payload["core"], feat, hidden)
        h_out, hebb = numpy_plastic(pl, hidden, hebb, obs[:, t, adr_idx])
        acted = h_out
        for layer in payload["actor"]:
            acted = linear(acted, layer)
        means[:, t] = acted
        keep = 1.0 - dones[:, t:t + 1]
        hidden = hidden * keep
        hebb = hebb * keep[:, :, None]
    state = np.concatenate([hidden, hebb.reshape(batch, PLASTIC_H_SIZE)], axis=-1)
    return means, np.clip(means, -1.0, 1.0), state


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
        "adrenaline_index": ADRENALINE_INDEX,
    }
    for key, value in expected_ints.items():
        if int(payload[key]) != value:
            fail(f"export {key} is {payload[key]}")
    if len(payload["obs_norm"]["mean"]) != OBS_SIZE or len(payload["obs_norm"]["std"]) != OBS_SIZE:
        fail(f"obs_norm length is not {OBS_SIZE}")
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
    attn = payload["entity"].get("attention")
    if not isinstance(attn, dict) or int(attn.get("heads", -1)) != ATTN_HEADS:
        fail("entity attention metadata")
    if np.asarray(attn["query"]).shape != (ATTN_HEADS, ATTN_HEAD_DIM):
        fail("entity attention query shape")
    if np.asarray(attn["key"]["weight"]).shape != (PHI_DIM, PHI_DIM):
        fail("entity attention key shape")
    if np.asarray(attn["value"]["weight"]).shape != (PHI_DIM, PHI_DIM):
        fail("entity attention value shape")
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
    pl = payload.get("plastic")
    if not isinstance(pl, dict):
        fail("missing plastic block in export")
    if int(pl["dim"]) != PLASTIC_DIM:
        fail("plastic dim mismatch")
    if np.asarray(pl["in_proj"]["weight"]).shape != (PLASTIC_DIM, HIDDEN):
        fail("plastic in_proj weight shape")
    if np.asarray(pl["base_weight"]).shape != (PLASTIC_DIM, PLASTIC_DIM):
        fail("plastic base_weight shape")
    if np.asarray(pl["alpha"]).shape != (PLASTIC_DIM, PLASTIC_DIM):
        fail("plastic alpha shape")
    if np.asarray(pl["mod"]["weight"]).shape != (1, HIDDEN + 1):
        fail("plastic mod weight shape")
    if np.asarray(pl["out_proj"]["weight"]).shape != (HIDDEN, PLASTIC_DIM):
        fail("plastic out_proj weight shape")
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
    torch.manual_seed(17)
    model = EvacActorCritic().eval()
    with torch.no_grad():
        sample = torch.randn(128, OBS_SIZE)
        sample[:, ADRENALINE_INDEX] = torch.rand(128)
        model.obs_rms.update(sample)
        model.actor_fc2.bias.copy_(torch.tensor([0.2, -0.3, 0.1]))
    with tempfile.TemporaryDirectory() as tmp:
        path = os.path.join(tmp, "actor.json")
        payload = export_actor_json(model, path)
        assert_json_contract(payload)
        reloaded = load_actor_json(path, device="cpu")
    rng = np.random.default_rng(19)
    obs = rng.normal(size=(4, 6, OBS_SIZE)).astype(np.float64)
    obs[:, :, ADRENALINE_INDEX] = rng.uniform(0.0, 1.0, size=(4, 6))
    ent = obs[:, :, 120:252].reshape(4, 6, ENTITIES, ENTITY_FEATURES)
    ent[:, :, :, 0] = 0
    ent[:, :, :3, 0] = 1
    ent[2, :, :, :] = 0
    dones = np.zeros((4, 6), dtype=np.float64)
    dones[0, 2] = 1.0
    dones[3, 4] = 1.0
    np_means, _np_clamped, np_state = numpy_actor(payload, obs, dones)
    heavy = as_double(reloaded)
    h0 = torch.zeros(4, ACTOR_STATE_SIZE, dtype=torch.float64)
    with torch.no_grad():
        t_means, t_state = heavy.actor_sequence(
            torch.from_numpy(obs), h0, torch.from_numpy(dones),
        )
    err_mean = float(np.max(np.abs(np_means - t_means.numpy())))
    err_state = float(np.max(np.abs(np_state - t_state.numpy())))
    print(f"numpy parity max abs mean {err_mean:.3e} state {err_state:.3e}", flush=True)
    if err_mean >= 1e-12 or err_state >= 1e-12:
        fail(f"numpy parity error too large: mean {err_mean} state {err_state}")
    obs32 = torch.from_numpy(obs.astype(np.float32))
    dones32 = torch.from_numpy(dones.astype(np.float32))
    h32 = torch.zeros(4, ACTOR_STATE_SIZE, dtype=torch.float32)
    with torch.no_grad():
        orig_m, orig_s = model.actor_sequence(obs32, h32, dones32)
        load_m, load_s = reloaded.actor_sequence(obs32, h32, dones32)
    rt_mean = float((orig_m - load_m).abs().max().item())
    rt_state = float((orig_s - load_s).abs().max().item())
    print(f"json round-trip max abs mean {rt_mean:.3e} state {rt_state:.3e}", flush=True)
    if rt_mean >= 1e-6 or rt_state >= 1e-6:
        fail(f"json round-trip error too large: mean {rt_mean} state {rt_state}")
    print("PASS numpy reference and json round-trip", flush=True)


def test_ppo_update():
    device = require_cuda()
    torch.manual_seed(23)
    model = EvacActorCritic().to(device)
    optimizer = torch.optim.Adam(model.parameters(), lr=3e-4, eps=1e-5)
    sequences, time = 8, 32
    obs = torch.randn(sequences, time, OBS_SIZE, device=device)
    obs[:, :, ADRENALINE_INDEX] = torch.rand(sequences, time, device=device)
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
    before_alpha = model.actor_plastic.alpha.detach().clone()
    metrics2 = ppo_update(
        model, optimizer, obs, critic, actions, old_logp, values.detach(), returns2, advantages2, dones,
        h_actor, h_critic, epochs=1, minibatch_size=4,
    )
    if not all(np.isfinite(value) for value in metrics2.values()):
        fail("second ppo update was non-finite")
    moved = float((model.actor_fc2.weight - before2).abs().max().item())
    moved_alpha = float((model.actor_plastic.alpha - before_alpha).abs().max().item())
    if moved < 1e-8:
        fail("ppo update did not change actor weights")
    if moved_alpha < 1e-8:
        fail("ppo update did not change plastic alpha weights")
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


def torch_case_rollout(model, steps):
    obs = torch.tensor(steps, dtype=torch.float32)
    hidden = torch.zeros(1, ACTOR_STATE_SIZE)
    actions = []
    attns = []
    with torch.no_grad():
        for row in obs:
            mean, hidden = model.actor_step(row.unsqueeze(0), hidden)
            actions.append(mean.clamp(-1.0, 1.0).squeeze(0).tolist())
            attns.append(model.actor_ent.last_attention_weights.squeeze(0).tolist())
    return actions, hidden.squeeze(0).tolist(), attns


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
        sample = torch.randn(32, OBS_SIZE)
        sample[:, ADRENALINE_INDEX] = torch.rand(32)
        model.obs_rms.update(sample)
    with tempfile.TemporaryDirectory() as tmp:
        policy_path = os.path.join(tmp, "policy.json")
        cases_path = os.path.join(tmp, "cases.json")
        out_path = os.path.join(tmp, "out.json")
        export_actor_json(model, policy_path)
        loaded = load_actor_json(policy_path, device="cpu")
        rng = np.random.default_rng(3)
        cases = []
        expected_actions = []
        expected_states = []
        expected_attns = []
        for index in range(3):
            steps = rng.normal(scale=0.5, size=(6, OBS_SIZE)).astype(np.float64)
            steps[:, 120:252] = 0
            if index == 1:
                steps[:, 120:252:11] = 1
                steps[:, 121:252:11] = rng.normal(scale=0.2, size=(6, ENTITIES))
            steps[:, ADRENALINE_INDEX] = np.linspace(0.05, 0.95, 6) if index != 2 else np.array([0.9, 0.8, 0.2, 0.1, 0.95, 0.5])
            cases.append({"steps": steps.tolist()})
            acts, final_state, attns = torch_case_rollout(loaded, steps.tolist())
            expected_actions.append(acts)
            expected_states.append(final_state)
            expected_attns.append(attns)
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
            fail("godot parity timed out")
        text = (stdout or "") + "\n" + (stderr or "")
        if proc.returncode != 0 or not os.path.isfile(out_path):
            fail(f"godot parity failed (rc={proc.returncode}):\n{text[-4000:]}")
        with open(out_path, "r") as handle:
            produced = json.load(handle)
        if not produced.get("using_native", False):
            fail("godot did NOT use C++ GDExtension native path for plastic+attention model!")
        if not produced.get("has_plasticity", False) or not produced.get("has_attention", False):
            fail("godot did not detect plasticity and attention on exported model")
        worst_act = 0.0
        worst_state = 0.0
        worst_attn = 0.0
        worst_gd_act = 0.0
        worst_gd_state = 0.0
        worst_gd_attn = 0.0
        got_cases = produced.get("cases", [])
        if len(got_cases) != len(expected_actions):
            fail(f"godot returned {len(got_cases)} cases, expected {len(expected_actions)}")
        for case_index, (case, want_acts, want_state, want_attns) in enumerate(zip(got_cases, expected_actions, expected_states, expected_attns)):
            got = case.get("actions", [])
            got_gd = case.get("gd_actions", [])
            got_att = case.get("attentions", [])
            got_gd_att = case.get("gd_attentions", [])
            if len(got) != len(want_acts):
                fail(f"godot case {case_index} has {len(got)} actions, expected {len(want_acts)}")
            for step_index, (got_action, want_action) in enumerate(zip(got, want_acts)):
                err = float(np.max(np.abs(np.asarray(got_action, dtype=np.float64) - np.asarray(want_action))))
                worst_act = max(worst_act, err)
                if err >= 1e-5:
                    fail(f"C++ parity case {case_index} step {step_index} action abs err {err}")
                err_g = float(np.max(np.abs(np.asarray(got_gd[step_index], dtype=np.float64) - np.asarray(want_action))))
                worst_gd_act = max(worst_gd_act, err_g)
                if err_g >= 1e-5:
                    fail(f"GDScript parity case {case_index} step {step_index} action abs err {err_g}")
                err_a = float(np.max(np.abs(np.asarray(got_att[step_index], dtype=np.float64) - np.asarray(want_attns[step_index]))))
                worst_attn = max(worst_attn, err_a)
                if err_a >= 1e-5:
                    fail(f"C++ attention parity case {case_index} step {step_index} abs err {err_a}")
                err_ga = float(np.max(np.abs(np.asarray(got_gd_att[step_index], dtype=np.float64) - np.asarray(want_attns[step_index]))))
                worst_gd_attn = max(worst_gd_attn, err_ga)
                if err_ga >= 1e-5:
                    fail(f"GDScript attention parity case {case_index} step {step_index} abs err {err_ga}")
            if "final_state" in case:
                got_state = np.asarray(case["final_state"], dtype=np.float64)
                want_s = np.asarray(want_state, dtype=np.float64)
                got_gd_s = np.asarray(case["gd_final_state"], dtype=np.float64)
                err_gs = float(np.max(np.abs(got_gd_s - want_s)))
                worst_gd_state = max(worst_gd_state, err_gs)
                if err_gs >= 1e-5:
                    fail(f"GDScript state parity case {case_index} abs err {err_gs}")
                if got_state.shape != want_s.shape:
                    fail(f"godot case {case_index} state shape {got_state.shape} != {want_s.shape}")
                s_err = float(np.max(np.abs(got_state - want_s)))
                worst_state = max(worst_state, s_err)
                if s_err >= 1e-4:
                    fail(f"godot parity case {case_index} final_state abs err {s_err}")
        print(f"PASS 3-way parity (C++ native=True): C++ act={worst_act:.3e} state={worst_state:.3e} attn={worst_attn:.3e} | GDScript act={worst_gd_act:.3e} state={worst_gd_state:.3e} attn={worst_gd_attn:.3e}", flush=True)
        legacy_v5 = "/home/anton/Desktop/trained_agent_v5.json"
        if os.path.isfile(legacy_v5):
            leg_cases = os.path.join(tmp, "leg_cases.json")
            leg_out = os.path.join(tmp, "leg_out.json")
            with open(leg_cases, "w") as h:
                json.dump({"cases": [{"steps": [rng.normal(scale=0.3, size=270).tolist()]}]}, h)
            rc = subprocess.run(
                [GODOT, "--headless", "--path", PROJECT, "--script", "res://rl/policy_parity_test.gd", "--", f"--policy={legacy_v5}", f"--cases={leg_cases}", f"--out={leg_out}"],
                capture_output=True, text=True, timeout=60,
            )
            if rc.returncode != 0 or not os.path.isfile(leg_out):
                fail(f"legacy v5 load failed: {rc.stderr[-1000:]}")
            with open(leg_out, "r") as h:
                lp = json.load(h)
            if not lp.get("using_native", False):
                fail("legacy v5 did not use native C++")
            print("PASS backward compatibility loading /home/anton/Desktop/trained_agent_v5.json (270-dim, native=True)", flush=True)


def test_gae_and_packing():
    time, envs, seq = 8, 3, 4
    rewards = torch.arange(time * envs, dtype=torch.float32).reshape(time, envs) * 0.1
    values = torch.linspace(-0.5, 0.5, time * envs).reshape(time, envs)
    dones = torch.zeros(time, envs)
    dones[3, 1] = 1.0
    last_value = torch.tensor([0.2, -0.1, 0.4])
    adv, ret = compute_gae(rewards, values, dones, last_value)
    if not torch.allclose(ret, adv + values):
        fail("returns != advantages + values")
    manual = rewards[3, 1] - values[3, 1]
    if abs(float(adv[3, 1].item()) - float(manual.item())) > 1e-6:
        fail("done did not cut bootstrap in GAE")
    packed = pack_time(rewards, seq)
    if tuple(packed.shape) != (6, 4):
        fail(f"pack_time shape was {tuple(packed.shape)}")
    if not torch.equal(packed[1], rewards[0:4, 1]) or not torch.equal(packed[4], rewards[4:8, 1]):
        fail("pack_time mixed env lanes")
    h_packed = pack_hidden([torch.ones(envs, 5) * 2.0, torch.ones(envs, 5) * 7.0])
    if tuple(h_packed.shape) != (6, 5) or float(h_packed[2, 0]) != 2.0 or float(h_packed[3, 0]) != 7.0:
        fail("pack_hidden order mismatch")
    active = torch.tensor([[True, False], [True, True]])
    normed = normalize_advantages(torch.tensor([[1.0, 999.0], [3.0, 5.0]]), active)
    if float(normed[0, 1]) != 0.0:
        fail("inactive advantage was not zeroed")
    if abs(float(normed[active].mean().item())) > 1e-5:
        fail("active advantages were not centered")
    print("PASS gae and sequence packing", flush=True)


def main():
    tests = [
        test_gae_and_packing,
        test_cuda_forward_backward,
        test_plasticity_dynamics,
        test_numpy_and_json,
        test_ppo_update,
        test_godot_parity,
    ]
    for fn in tests:
        try:
            fn()
        except Exception:
            traceback.print_exc()
            sys.exit(1)
    print("ALL PYTHON SELFTESTS PASSED", flush=True)


if __name__ == "__main__":
    main()
