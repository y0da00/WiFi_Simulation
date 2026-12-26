import json
import os

import torch
import torch.nn as nn
from torch.distributions import Normal

OBS_SIZE = 274
ACTION_SIZE = 3
RAYS = 24
RAY_CHANNELS = 5
ENTITIES = 12
ENTITY_FEATURES = 11
PROPRIO = 22
ADRENALINE_INDEX = 269
HIDDEN = 96
GEO_DIM = 64
ENT_DIM = 64
PHI_DIM = 32
ATTN_HEADS = 4
ATTN_HEAD_DIM = PHI_DIM // ATTN_HEADS
ATTN_SCALE = float(ATTN_HEAD_DIM) ** -0.5
CONV_CHANNELS = 16
CORE_IN = GEO_DIM + ENT_DIM + PROPRIO
CRITIC_SIZE = 16
CRITIC_IN = CORE_IN + CRITIC_SIZE
CLIP_OBS = 10.0
RAY_END = RAYS * RAY_CHANNELS
ENT_END = RAY_END + ENTITIES * ENTITY_FEATURES
LOG_STD_MIN = -5.0
LOG_STD_MAX = 2.0
RMS_COUNT_CAP = 100000.0

PLASTIC_DIM = 32
PLASTIC_H_SIZE = PLASTIC_DIM * PLASTIC_DIM
PLASTIC_H_MAX = 1.0
PLASTIC_MOD_SCALE = 0.25
ACTOR_STATE_SIZE = HIDDEN + PLASTIC_H_SIZE

if RAY_END != 120 or ENT_END != 252 or OBS_SIZE - ENT_END != PROPRIO:
    raise RuntimeError("actor observation layout is not 120 + 132 + 22")
if CORE_IN != 150 or CRITIC_IN != 166 or CONV_CHANNELS * RAYS != 384:
    raise RuntimeError("encoder widths do not match the export contract")
if 3 * HIDDEN != 288:
    raise RuntimeError("gru gate width is not 288")
if ATTN_HEADS * ATTN_HEAD_DIM != PHI_DIM:
    raise RuntimeError("attention head width does not divide phi dim")


def _ortho(module, gain):
    if isinstance(module, nn.Linear):
        nn.init.orthogonal_(module.weight, gain)
        nn.init.zeros_(module.bias)
    elif isinstance(module, nn.Conv1d):
        nn.init.orthogonal_(module.weight, gain)
        nn.init.zeros_(module.bias)


class RunningMeanStd(nn.Module):
    def __init__(self, size):
        super().__init__()
        self.clip = CLIP_OBS
        self.register_buffer("mean", torch.zeros(size))
        self.register_buffer("var", torch.ones(size))
        self.register_buffer("std", torch.ones(size))
        self.register_buffer("count", torch.tensor(1e-4))

    def deviation(self):
        return self.std

    def normalize(self, x):
        return torch.clamp((x - self.mean) / self.std, -self.clip, self.clip)

    @torch.no_grad()
    def update(self, x, mask=None):
        flat = x.detach().reshape(-1, x.shape[-1]).to(dtype=self.mean.dtype)
        if mask is not None:
            keep = mask.reshape(-1) > 0.5
            if int(keep.sum().item()) == 0:
                return
            flat = flat[keep]
        if flat.shape[0] == 0:
            return
        batch_mean = flat.mean(dim=0)
        batch_var = flat.var(dim=0, unbiased=False)
        self._update_moments(batch_mean, batch_var, int(flat.shape[0]))

    def _update_moments(self, batch_mean, batch_var, batch_count):
        count = self.count
        delta = batch_mean - self.mean
        total = count + batch_count
        new_mean = self.mean + delta * batch_count / total
        m_a = self.var * count
        m_b = batch_var * batch_count
        m2 = m_a + m_b + delta.pow(2) * count * batch_count / total
        self.mean.copy_(new_mean)
        self.var.copy_((m2 / total).clamp(min=1e-8))
        self.std.copy_(torch.sqrt(self.var))
        capped = float(total) if float(total) < RMS_COUNT_CAP else RMS_COUNT_CAP
        self.count.fill_(capped)


class GeometryEncoder(nn.Module):
    def __init__(self):
        super().__init__()
        self.conv1 = nn.Conv1d(RAY_CHANNELS, CONV_CHANNELS, kernel_size=5, padding=2, padding_mode="circular")
        self.conv2 = nn.Conv1d(CONV_CHANNELS, CONV_CHANNELS, kernel_size=5, padding=2, padding_mode="circular")
        self.fc = nn.Linear(CONV_CHANNELS * RAYS, GEO_DIM)
        _ortho(self.conv1, 2.0 ** 0.5)
        _ortho(self.conv2, 2.0 ** 0.5)
        _ortho(self.fc, 2.0 ** 0.5)

    def forward(self, rays):
        x = torch.relu(self.conv1(rays))
        x = torch.relu(self.conv2(x))
        x = x.contiguous().reshape(x.shape[0], CONV_CHANNELS * RAYS)
        return torch.relu(self.fc(x))


class EntityEncoder(nn.Module):
    def __init__(self):
        super().__init__()
        self.phi1 = nn.Linear(ENTITY_FEATURES, PHI_DIM)
        self.phi2 = nn.Linear(PHI_DIM, PHI_DIM)
        self.attn_q = nn.Parameter(torch.empty(ATTN_HEADS, ATTN_HEAD_DIM))
        self.attn_k = nn.Linear(PHI_DIM, PHI_DIM)
        self.attn_v = nn.Linear(PHI_DIM, PHI_DIM)
        self.rho = nn.Linear(PHI_DIM * 2, ENT_DIM)
        _ortho(self.phi1, 2.0 ** 0.5)
        _ortho(self.phi2, 2.0 ** 0.5)
        nn.init.orthogonal_(self.attn_q, 0.5)
        _ortho(self.attn_k, 1.0)
        _ortho(self.attn_v, 1.0)
        _ortho(self.rho, 2.0 ** 0.5)
        self.last_attention_weights = None

    def forward_with_weights(self, tokens, mask):
        batch = tokens.shape[0]
        count_e = tokens.shape[1]
        h = torch.relu(self.phi1(tokens))
        h = torch.relu(self.phi2(h))
        k = self.attn_k(h).reshape(batch, count_e, ATTN_HEADS, ATTN_HEAD_DIM)
        v = self.attn_v(h).reshape(batch, count_e, ATTN_HEADS, ATTN_HEAD_DIM)
        scores = (k * self.attn_q.unsqueeze(0).unsqueeze(0)).sum(dim=-1) * ATTN_SCALE
        scores = scores.masked_fill(~mask.unsqueeze(-1), -1.0e9)
        mask_f = mask.to(dtype=h.dtype).unsqueeze(-1)
        weights = torch.softmax(scores, dim=1) * mask_f
        none = ~mask.any(dim=1, keepdim=True)
        weights = torch.where(none.unsqueeze(-1), torch.zeros_like(weights), weights)
        attn_pool = (weights.unsqueeze(-1) * v).sum(dim=1).reshape(batch, PHI_DIM)
        filled = h.masked_fill(~mask.unsqueeze(-1), -1.0e9)
        maxv = filled.max(dim=1).values
        maxv = torch.where(none, torch.zeros_like(maxv), maxv)
        pooled = torch.cat([attn_pool, maxv], dim=-1)
        out = torch.relu(self.rho(pooled))
        mean_weights = weights.mean(dim=-1)
        self.last_attention_weights = mean_weights.detach()
        return out, mean_weights

    def forward(self, tokens, mask):
        out, _weights = self.forward_with_weights(tokens, mask)
        return out


class NeuromodulatedPlasticLayer(nn.Module):
    def __init__(self, hidden_dim=HIDDEN, plastic_dim=PLASTIC_DIM, h_max=PLASTIC_H_MAX, mod_scale=PLASTIC_MOD_SCALE):
        super().__init__()
        self.hidden_dim = hidden_dim
        self.plastic_dim = plastic_dim
        self.h_max = float(h_max)
        self.mod_scale = float(mod_scale)
        self.in_proj = nn.Linear(hidden_dim, plastic_dim)
        self.base_weight = nn.Parameter(torch.empty(plastic_dim, plastic_dim))
        self.base_bias = nn.Parameter(torch.zeros(plastic_dim))
        self.alpha = nn.Parameter(torch.full((plastic_dim, plastic_dim), 0.05))
        self.eta_raw = nn.Parameter(torch.tensor(1.5))
        self.mod_fc = nn.Linear(hidden_dim + 1, 1)
        self.out_proj = nn.Linear(plastic_dim, hidden_dim)
        _ortho(self.in_proj, 1.0)
        nn.init.orthogonal_(self.base_weight, 1.0)
        _ortho(self.mod_fc, 0.5)
        _ortho(self.out_proj, 0.1)

    def eta(self):
        return torch.sigmoid(self.eta_raw)

    def step(self, h, hebb_state, adrenaline):
        x = torch.tanh(self.in_proj(h))
        w_eff = self.base_weight.unsqueeze(0) + self.alpha.unsqueeze(0) * hebb_state
        y = torch.tanh(torch.bmm(w_eff, x.unsqueeze(-1)).squeeze(-1) + self.base_bias)
        adr = adrenaline.clamp(0.0, 1.0).unsqueeze(-1)
        mod_in = torch.cat([h, adr], dim=-1)
        m = self.mod_scale * torch.tanh(self.mod_fc(mod_in))
        eta = self.eta()
        outer = torch.bmm(y.unsqueeze(2), x.unsqueeze(1))
        next_hebb = (eta * hebb_state + m.unsqueeze(-1) * outer).clamp(-self.h_max, self.h_max)
        h_out = h + self.out_proj(y)
        return h_out, next_hebb


def _init_gru(gru):
    for name, param in gru.named_parameters():
        if "weight" in name:
            nn.init.orthogonal_(param)
        elif "bias" in name:
            nn.init.zeros_(param)


class EvacActorCritic(nn.Module):
    def __init__(self):
        super().__init__()
        self.obs_rms = RunningMeanStd(OBS_SIZE)
        self.actor_geo = GeometryEncoder()
        self.actor_ent = EntityEncoder()
        self.actor_gru = nn.GRU(CORE_IN, HIDDEN, batch_first=True)
        self.actor_plastic = NeuromodulatedPlasticLayer(HIDDEN, PLASTIC_DIM)
        self.actor_fc1 = nn.Linear(HIDDEN, GEO_DIM)
        self.actor_fc2 = nn.Linear(GEO_DIM, ACTION_SIZE)
        self.log_std = nn.Parameter(torch.full((ACTION_SIZE,), -0.5))
        self.critic_obs_rms = RunningMeanStd(OBS_SIZE)
        self.critic_priv_rms = RunningMeanStd(CRITIC_SIZE)
        self.critic_geo = GeometryEncoder()
        self.critic_ent = EntityEncoder()
        self.critic_gru = nn.GRU(CRITIC_IN, HIDDEN, batch_first=True)
        self.value_fc1 = nn.Linear(HIDDEN, GEO_DIM)
        self.value_fc2 = nn.Linear(GEO_DIM, 1)
        _init_gru(self.actor_gru)
        _init_gru(self.critic_gru)
        _ortho(self.actor_fc1, 5.0 / 3.0)
        _ortho(self.actor_fc2, 0.01)
        _ortho(self.value_fc1, 5.0 / 3.0)
        _ortho(self.value_fc2, 1.0)

    def std(self):
        return self.log_std.clamp(LOG_STD_MIN, LOG_STD_MAX).exp()

    def action_dist(self, mean):
        return Normal(mean, self.std())

    def _encode(self, obs, rms, geo_enc, ent_enc):
        lead = obs.shape[:-1]
        flat = obs.reshape(-1, OBS_SIZE)
        norm = rms.normalize(flat)
        rays = norm[:, :RAY_END].reshape(-1, RAYS, RAY_CHANNELS).transpose(1, 2).contiguous()
        raw_ent = flat[:, RAY_END:ENT_END].reshape(-1, ENTITIES, ENTITY_FEATURES)
        mask = raw_ent[:, :, 0] > 0.5
        norm_ent = norm[:, RAY_END:ENT_END].reshape(-1, ENTITIES, ENTITY_FEATURES)
        proprio = norm[:, ENT_END:]
        geo = geo_enc(rays)
        ent = ent_enc(norm_ent, mask)
        feat = torch.cat([geo, ent, proprio], dim=-1)
        return feat.reshape(*lead, CORE_IN)

    def actor_features(self, obs):
        return self._encode(obs, self.obs_rms, self.actor_geo, self.actor_ent)

    def critic_features(self, obs, critic):
        base = self._encode(obs, self.critic_obs_rms, self.critic_geo, self.critic_ent)
        priv = self.critic_priv_rms.normalize(critic.reshape(-1, CRITIC_SIZE)).reshape(*critic.shape[:-1], CRITIC_SIZE)
        return torch.cat([base, priv], dim=-1)

    def actor_head(self, h):
        return self.actor_fc2(torch.tanh(self.actor_fc1(h)))

    def value_head(self, h):
        return self.value_fc2(torch.tanh(self.value_fc1(h))).squeeze(-1)

    def _gru_loop(self, gru, feat, hidden, head, dones):
        batch = feat.shape[0]
        if hidden.shape[0] != batch or hidden.shape[-1] != HIDDEN:
            raise ValueError(f"hidden shape {tuple(hidden.shape)} does not match ({batch}, {HIDDEN})")
        self_flat = getattr(gru, "flatten_parameters", None)
        if self_flat is not None:
            gru.flatten_parameters()
        h = hidden
        outputs = []
        for t in range(feat.shape[1]):
            _y, hn = gru(feat[:, t:t + 1, :].contiguous(), h.unsqueeze(0).contiguous())
            h = hn.squeeze(0)
            outputs.append(head(h))
            if dones is not None:
                h = h * (1.0 - dones[:, t]).unsqueeze(-1)
        stacked = torch.stack(outputs, dim=1)
        return stacked, h

    def actor_sequence(self, obs, hidden, dones=None):
        feat = self.actor_features(obs)
        if dones is not None:
            dones = dones.to(dtype=feat.dtype)
        batch = feat.shape[0]
        if hidden.shape[0] != batch or hidden.shape[-1] != ACTOR_STATE_SIZE:
            raise ValueError(f"actor state shape {tuple(hidden.shape)} does not match ({batch}, {ACTOR_STATE_SIZE})")
        self_flat = getattr(self.actor_gru, "flatten_parameters", None)
        if self_flat is not None:
            self.actor_gru.flatten_parameters()
        h = hidden[:, :HIDDEN]
        hebb = hidden[:, HIDDEN:].reshape(batch, PLASTIC_DIM, PLASTIC_DIM)
        outputs = []
        for t in range(feat.shape[1]):
            _y, hn = self.actor_gru(feat[:, t:t + 1, :].contiguous(), h.unsqueeze(0).contiguous())
            h = hn.squeeze(0)
            adrenaline = obs[:, t, ADRENALINE_INDEX]
            h_out, hebb = self.actor_plastic.step(h, hebb, adrenaline)
            outputs.append(self.actor_head(h_out))
            if dones is not None:
                keep = (1.0 - dones[:, t]).unsqueeze(-1)
                h = h * keep
                hebb = hebb * keep.unsqueeze(-1)
        stacked = torch.stack(outputs, dim=1)
        next_state = torch.cat([h, hebb.reshape(batch, PLASTIC_H_SIZE)], dim=-1)
        return stacked, next_state

    def critic_sequence(self, obs, critic, hidden, dones=None):
        feat = self.critic_features(obs, critic)
        if dones is not None:
            dones = dones.to(dtype=feat.dtype)
        return self._gru_loop(self.critic_gru, feat, hidden, self.value_head, dones)

    def actor_step(self, obs, hidden):
        mean, h_new = self.actor_sequence(obs.unsqueeze(1), hidden, None)
        return mean.squeeze(1), h_new

    def critic_step(self, obs, critic, hidden):
        value, h_new = self.critic_sequence(obs.unsqueeze(1), critic.unsqueeze(1), hidden, None)
        return value.squeeze(1), h_new

    def act(self, obs, hidden, deterministic=True):
        mean, h_new = self.actor_step(obs, hidden)
        if deterministic:
            raw = mean
        else:
            raw = self.action_dist(mean).sample()
        return raw.clamp(-1.0, 1.0), h_new

    def initial_hidden(self, batch, device=None, dtype=None):
        device = self.log_std.device if device is None else device
        dtype = self.log_std.dtype if dtype is None else dtype
        actor = torch.zeros(batch, ACTOR_STATE_SIZE, device=device, dtype=dtype)
        critic = torch.zeros(batch, HIDDEN, device=device, dtype=dtype)
        return actor, critic


def _lists(tensor):
    return tensor.detach().float().cpu().tolist()


def _load_into(param, values):
    loaded = torch.tensor(values, dtype=param.dtype, device=param.device)
    if tuple(loaded.shape) != tuple(param.shape):
        raise ValueError(f"json tensor shape {tuple(loaded.shape)} != parameter {tuple(param.shape)}")
    param.data.copy_(loaded)


def export_actor_json(model, path):
    geo = model.actor_geo
    ent = model.actor_ent
    gru = model.actor_gru
    pl = model.actor_plastic
    payload = {
        "format": "evac_recurrent_v1",
        "obs_size": OBS_SIZE,
        "action_size": ACTION_SIZE,
        "rays": RAYS,
        "ray_channels": RAY_CHANNELS,
        "entities": ENTITIES,
        "entity_features": ENTITY_FEATURES,
        "proprio": PROPRIO,
        "hidden_size": HIDDEN,
        "adrenaline_index": ADRENALINE_INDEX,
        "obs_norm": {
            "mean": _lists(model.obs_rms.mean),
            "std": _lists(model.obs_rms.deviation()),
            "clip": float(model.obs_rms.clip),
        },
        "geometry": {
            "conv": [
                {
                    "weight": _lists(geo.conv1.weight),
                    "bias": _lists(geo.conv1.bias),
                    "kernel": 5,
                    "activation": "relu",
                },
                {
                    "weight": _lists(geo.conv2.weight),
                    "bias": _lists(geo.conv2.bias),
                    "kernel": 5,
                    "activation": "relu",
                },
            ],
            "linear": {
                "weight": _lists(geo.fc.weight),
                "bias": _lists(geo.fc.bias),
                "activation": "relu",
            },
        },
        "entity": {
            "phi": [
                {
                    "weight": _lists(ent.phi1.weight),
                    "bias": _lists(ent.phi1.bias),
                    "activation": "relu",
                },
                {
                    "weight": _lists(ent.phi2.weight),
                    "bias": _lists(ent.phi2.bias),
                    "activation": "relu",
                },
            ],
            "attention": {
                "heads": ATTN_HEADS,
                "query": _lists(ent.attn_q),
                "key": {
                    "weight": _lists(ent.attn_k.weight),
                    "bias": _lists(ent.attn_k.bias),
                    "activation": "",
                },
                "value": {
                    "weight": _lists(ent.attn_v.weight),
                    "bias": _lists(ent.attn_v.bias),
                    "activation": "",
                },
            },
            "rho": {
                "weight": _lists(ent.rho.weight),
                "bias": _lists(ent.rho.bias),
                "activation": "relu",
            },
        },
        "core": {
            "type": "gru",
            "input_size": CORE_IN,
            "hidden_size": HIDDEN,
            "weight_ih": _lists(gru.weight_ih_l0),
            "weight_hh": _lists(gru.weight_hh_l0),
            "bias_ih": _lists(gru.bias_ih_l0),
            "bias_hh": _lists(gru.bias_hh_l0),
        },
        "plastic": {
            "dim": pl.plastic_dim,
            "h_max": float(pl.h_max),
            "mod_scale": float(pl.mod_scale),
            "adrenaline_index": ADRENALINE_INDEX,
            "in_proj": {
                "weight": _lists(pl.in_proj.weight),
                "bias": _lists(pl.in_proj.bias),
                "activation": "tanh",
            },
            "base_weight": _lists(pl.base_weight),
            "base_bias": _lists(pl.base_bias),
            "alpha": _lists(pl.alpha),
            "eta_raw": float(pl.eta_raw.detach().float().cpu().item()),
            "mod": {
                "weight": _lists(pl.mod_fc.weight),
                "bias": _lists(pl.mod_fc.bias),
            },
            "out_proj": {
                "weight": _lists(pl.out_proj.weight),
                "bias": _lists(pl.out_proj.bias),
                "activation": "",
            },
        },
        "actor": [
            {
                "weight": _lists(model.actor_fc1.weight),
                "bias": _lists(model.actor_fc1.bias),
                "activation": "tanh",
            },
            {
                "weight": _lists(model.actor_fc2.weight),
                "bias": _lists(model.actor_fc2.bias),
                "activation": "",
            },
        ],
    }
    directory = os.path.dirname(os.path.abspath(path))
    if directory:
        os.makedirs(directory, exist_ok=True)
    with open(path, "w") as handle:
        json.dump(payload, handle)
        handle.write("\n")
    return payload


def load_actor_json(path, device="cpu"):
    with open(path, "r") as handle:
        data = json.load(handle)
    if data.get("format") != "evac_recurrent_v1":
        raise ValueError(f"{path} is not an evac_recurrent_v1 actor export")
    if int(data.get("obs_size", -1)) != OBS_SIZE:
        raise ValueError(f"{path} obs_size is {data.get('obs_size')}, expected {OBS_SIZE}")
    if "plastic" not in data:
        raise ValueError(f"{path} is missing plastic layer weights")
    if "attention" not in data.get("entity", {}):
        raise ValueError(f"{path} is missing entity attention weights")
    model = EvacActorCritic()
    _load_into(model.actor_geo.conv1.weight, data["geometry"]["conv"][0]["weight"])
    _load_into(model.actor_geo.conv1.bias, data["geometry"]["conv"][0]["bias"])
    _load_into(model.actor_geo.conv2.weight, data["geometry"]["conv"][1]["weight"])
    _load_into(model.actor_geo.conv2.bias, data["geometry"]["conv"][1]["bias"])
    _load_into(model.actor_geo.fc.weight, data["geometry"]["linear"]["weight"])
    _load_into(model.actor_geo.fc.bias, data["geometry"]["linear"]["bias"])
    _load_into(model.actor_ent.phi1.weight, data["entity"]["phi"][0]["weight"])
    _load_into(model.actor_ent.phi1.bias, data["entity"]["phi"][0]["bias"])
    _load_into(model.actor_ent.phi2.weight, data["entity"]["phi"][1]["weight"])
    _load_into(model.actor_ent.phi2.bias, data["entity"]["phi"][1]["bias"])
    attn = data["entity"]["attention"]
    if int(attn.get("heads", -1)) != ATTN_HEADS:
        raise ValueError(f"{path} attention heads is {attn.get('heads')}, expected {ATTN_HEADS}")
    _load_into(model.actor_ent.attn_q, attn["query"])
    _load_into(model.actor_ent.attn_k.weight, attn["key"]["weight"])
    _load_into(model.actor_ent.attn_k.bias, attn["key"]["bias"])
    _load_into(model.actor_ent.attn_v.weight, attn["value"]["weight"])
    _load_into(model.actor_ent.attn_v.bias, attn["value"]["bias"])
    _load_into(model.actor_ent.rho.weight, data["entity"]["rho"]["weight"])
    _load_into(model.actor_ent.rho.bias, data["entity"]["rho"]["bias"])
    _load_into(model.actor_gru.weight_ih_l0, data["core"]["weight_ih"])
    _load_into(model.actor_gru.weight_hh_l0, data["core"]["weight_hh"])
    _load_into(model.actor_gru.bias_ih_l0, data["core"]["bias_ih"])
    _load_into(model.actor_gru.bias_hh_l0, data["core"]["bias_hh"])
    pl_data = data["plastic"]
    pl = model.actor_plastic
    if int(pl_data.get("dim", -1)) != PLASTIC_DIM:
        raise ValueError(f"{path} plastic dim is {pl_data.get('dim')}, expected {PLASTIC_DIM}")
    pl.h_max = float(pl_data.get("h_max", PLASTIC_H_MAX))
    pl.mod_scale = float(pl_data.get("mod_scale", PLASTIC_MOD_SCALE))
    _load_into(pl.in_proj.weight, pl_data["in_proj"]["weight"])
    _load_into(pl.in_proj.bias, pl_data["in_proj"]["bias"])
    _load_into(pl.base_weight, pl_data["base_weight"])
    _load_into(pl.base_bias, pl_data["base_bias"])
    _load_into(pl.alpha, pl_data["alpha"])
    pl.eta_raw.data.fill_(float(pl_data["eta_raw"]))
    _load_into(pl.mod_fc.weight, pl_data["mod"]["weight"])
    _load_into(pl.mod_fc.bias, pl_data["mod"]["bias"])
    _load_into(pl.out_proj.weight, pl_data["out_proj"]["weight"])
    _load_into(pl.out_proj.bias, pl_data["out_proj"]["bias"])
    _load_into(model.actor_fc1.weight, data["actor"][0]["weight"])
    _load_into(model.actor_fc1.bias, data["actor"][0]["bias"])
    _load_into(model.actor_fc2.weight, data["actor"][1]["weight"])
    _load_into(model.actor_fc2.bias, data["actor"][1]["bias"])
    norm = data["obs_norm"]
    mean = torch.tensor(norm["mean"], dtype=torch.float32)
    std = torch.tensor(norm["std"], dtype=torch.float32)
    if mean.numel() != OBS_SIZE or std.numel() != OBS_SIZE:
        raise ValueError(f"{path} obs_norm size does not match {OBS_SIZE}")
    model.obs_rms.mean.copy_(mean)
    model.obs_rms.std.copy_(std)
    model.obs_rms.var.copy_(std * std)
    model.obs_rms.clip = float(norm.get("clip", CLIP_OBS))
    model.to(device)
    model.eval()
    return model


def is_actor_parameter(name):
    return name == "log_std" or name.startswith("actor_")


def is_critic_parameter(name):
    return name.startswith("critic_") or name.startswith("value_")
