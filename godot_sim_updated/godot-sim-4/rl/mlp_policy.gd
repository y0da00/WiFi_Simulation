extends RefCounted

var layers := []
var obs_size := 0
var action_size := 0
var source := ""
var error := ""

var recurrent := false
var rays := 24
var ray_channels := 5
var entities := 12
var entity_features := 11
var proprio := 17
var hidden_size := 96
var core_input_size := 145

var obs_mean := PackedFloat32Array()
var obs_std := PackedFloat32Array()
var obs_clip := 10.0

var geo_convs := []
var geo_linear := {}
var ent_phi := []
var ent_rho := {}
var gru_w_ih := PackedFloat32Array()
var gru_w_hh := PackedFloat32Array()
var gru_b_ih := PackedFloat32Array()
var gru_b_hh := PackedFloat32Array()
var actor_layers := []


func clear_state() -> void:
	layers.clear()
	obs_size = 0
	action_size = 0
	error = ""
	recurrent = false
	geo_convs.clear()
	geo_linear = {}
	ent_phi.clear()
	ent_rho = {}
	actor_layers.clear()
	obs_mean = PackedFloat32Array()
	obs_std = PackedFloat32Array()
	gru_w_ih = PackedFloat32Array()
	gru_w_hh = PackedFloat32Array()
	gru_b_ih = PackedFloat32Array()
	gru_b_hh = PackedFloat32Array()


func parse_matrix(rows: Array) -> Dictionary:
	var out_dim := rows.size()
	var in_dim: int = rows[0].size() if out_dim > 0 else 0
	var flat := PackedFloat32Array()
	flat.resize(out_dim * in_dim)
	var pos := 0
	for r in out_dim:
		var row: Array = rows[r]
		for c in in_dim:
			flat[pos] = float(row[c])
			pos += 1
	return {"weight": flat, "out_dim": out_dim, "in_dim": in_dim}


func parse_linear(d: Dictionary) -> Dictionary:
	var m := parse_matrix(d["weight"])
	var bias := PackedFloat32Array(d["bias"])
	return {
		"weight": m["weight"],
		"bias": bias,
		"out_dim": m["out_dim"],
		"in_dim": m["in_dim"],
		"activation": str(d.get("activation", "")),
	}


func parse_conv(d: Dictionary) -> Dictionary:
	var w3: Array = d["weight"]
	var out_ch := w3.size()
	var in_ch: int = w3[0].size() if out_ch > 0 else 0
	var kernel: int = int(d.get("kernel", w3[0][0].size() if in_ch > 0 else 0))
	var flat := PackedFloat32Array()
	flat.resize(out_ch * in_ch * kernel)
	var pos := 0
	for o in out_ch:
		var w2: Array = w3[o]
		for ic in in_ch:
			var w1: Array = w2[ic]
			for tap in kernel:
				flat[pos] = float(w1[tap])
				pos += 1
	return {
		"weight": flat,
		"bias": PackedFloat32Array(d["bias"]),
		"out_ch": out_ch,
		"in_ch": in_ch,
		"kernel": kernel,
		"activation": str(d.get("activation", "")),
	}


func load_file(path: String) -> bool:
	clear_state()
	source = path
	if not FileAccess.file_exists(path):
		error = "no policy file at %s" % path
		return false
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not parsed is Dictionary:
		error = "policy file %s is not a valid JSON object" % path
		return false
	if str(parsed.get("format", "")) == "evac_recurrent_v1":
		return load_recurrent(parsed)
	if parsed.has("layers"):
		return load_legacy(parsed)
	error = "policy file %s is not a recognized policy export" % path
	return false


func load_legacy(parsed: Dictionary) -> bool:
	recurrent = false
	for layer in parsed["layers"]:
		var weights := []
		for row in layer["weight"]:
			weights.append(PackedFloat32Array(row))
		layers.append({
			"weight": weights,
			"bias": PackedFloat32Array(layer["bias"]),
			"activation": str(layer.get("activation", "")),
		})
	obs_size = int(parsed.get("obs_size", 0))
	if obs_size <= 0 and not layers.is_empty() and not layers[0]["weight"].is_empty():
		obs_size = layers[0]["weight"][0].size()
	action_size = layers[-1]["bias"].size() if not layers.is_empty() else 0
	return true


func load_recurrent(parsed: Dictionary) -> bool:
	for req in ["geometry", "entity", "core", "actor"]:
		if not parsed.has(req):
			error = "policy file %s missing key %s" % [source, req]
			return false
	recurrent = true
	obs_size = int(parsed.get("obs_size", 269))
	action_size = int(parsed.get("action_size", 3))
	rays = int(parsed.get("rays", 24))
	ray_channels = int(parsed.get("ray_channels", 5))
	entities = int(parsed.get("entities", 12))
	entity_features = int(parsed.get("entity_features", 11))
	proprio = int(parsed.get("proprio", 17))
	hidden_size = int(parsed.get("hidden_size", 96))

	if parsed.has("obs_norm"):
		var norm: Dictionary = parsed["obs_norm"]
		obs_mean = PackedFloat32Array(norm.get("mean", []))
		obs_std = PackedFloat32Array(norm.get("std", []))
		obs_clip = float(norm.get("clip", 10.0))
	if obs_mean.size() != obs_size:
		obs_mean.resize(obs_size)
		obs_mean.fill(0.0)
	if obs_std.size() != obs_size:
		obs_std.resize(obs_size)
		obs_std.fill(1.0)

	var geo: Dictionary = parsed["geometry"]
	for c in geo["conv"]:
		geo_convs.append(parse_conv(c))
	geo_linear = parse_linear(geo["linear"])

	var ent: Dictionary = parsed["entity"]
	for p in ent["phi"]:
		ent_phi.append(parse_linear(p))
	ent_rho = parse_linear(ent["rho"])

	var core: Dictionary = parsed["core"]
	core_input_size = int(core.get("input_size", 145))
	hidden_size = int(core.get("hidden_size", hidden_size))
	gru_w_ih = parse_matrix(core["weight_ih"])["weight"]
	gru_w_hh = parse_matrix(core["weight_hh"])["weight"]
	gru_b_ih = PackedFloat32Array(core["bias_ih"])
	gru_b_hh = PackedFloat32Array(core["bias_hh"])

	for a in parsed["actor"]:
		actor_layers.append(parse_linear(a))
	return true


func is_recurrent() -> bool:
	return recurrent


func initial_state() -> PackedFloat32Array:
	var h := PackedFloat32Array()
	if recurrent:
		h.resize(hidden_size)
		h.fill(0.0)
	return h


func apply_act(v: float, activation: String) -> float:
	if activation == "relu":
		return v if v > 0.0 else 0.0
	if activation == "tanh":
		return tanh(v)
	return v


func run_linear(x: PackedFloat32Array, layer: Dictionary) -> PackedFloat32Array:
	var out_dim: int = layer["out_dim"]
	var in_dim: int = layer["in_dim"]
	var w: PackedFloat32Array = layer["weight"]
	var b: PackedFloat32Array = layer["bias"]
	var act_name: String = layer["activation"]
	var out := PackedFloat32Array()
	out.resize(out_dim)
	for o in out_dim:
		var sum := b[o]
		var base := o * in_dim
		for i in in_dim:
			sum += w[base + i] * x[i]
		out[o] = apply_act(sum, act_name)
	return out


func run_conv_circular(c_in: PackedFloat32Array, conv: Dictionary, length: int) -> PackedFloat32Array:
	var out_ch: int = conv["out_ch"]
	var in_ch: int = conv["in_ch"]
	var kernel: int = conv["kernel"]
	var pad: int = kernel / 2
	var w: PackedFloat32Array = conv["weight"]
	var b: PackedFloat32Array = conv["bias"]
	var act_name: String = conv["activation"]
	var c_out := PackedFloat32Array()
	c_out.resize(out_ch * length)
	for o in out_ch:
		var bias_o := b[o]
		var out_base := o * length
		var w_o_base := o * in_ch * kernel
		for k in length:
			var sum := bias_o
			for ic in in_ch:
				var in_base := ic * length
				var w_base := w_o_base + ic * kernel
				for tap in kernel:
					var idx := k + tap - pad
					if idx < 0:
						idx += length
					elif idx >= length:
						idx -= length
					sum += w[w_base + tap] * c_in[in_base + idx]
			c_out[out_base + k] = apply_act(sum, act_name)
	return c_out


func step_legacy(obs: Array) -> Dictionary:
	var x := PackedFloat32Array(obs)
	for layer in layers:
		var b: PackedFloat32Array = layer["bias"]
		var act_name: String = layer["activation"]
		var weights: Array = layer["weight"]
		var out := PackedFloat32Array()
		out.resize(b.size())
		for i in b.size():
			var row: PackedFloat32Array = weights[i]
			var sum := b[i]
			for j in row.size():
				sum += row[j] * x[j]
			out[i] = apply_act(sum, act_name)
		x = out
	var result := []
	for v in x:
		result.append(clampf(v, -1.0, 1.0))
	return {"action": result, "state": PackedFloat32Array()}


func step(obs: Array, state: PackedFloat32Array) -> Dictionary:
	if not recurrent:
		return step_legacy(obs)

	var x := PackedFloat32Array()
	x.resize(obs_size)
	for i in obs_size:
		var s := obs_std[i]
		var val := (float(obs[i]) - obs_mean[i]) / (s if s != 0.0 else 1.0)
		x[i] = clampf(val, -obs_clip, obs_clip)

	var conv_buf := PackedFloat32Array()
	conv_buf.resize(ray_channels * rays)
	for c in ray_channels:
		var c_base := c * rays
		for k in rays:
			conv_buf[c_base + k] = x[k * ray_channels + c]
	for conv in geo_convs:
		conv_buf = run_conv_circular(conv_buf, conv, rays)
	var geo_feat := run_linear(conv_buf, geo_linear)

	var ent_offset := rays * ray_channels
	var phi_dim: int = ent_phi[-1]["out_dim"]
	var sum_pool := PackedFloat32Array()
	sum_pool.resize(phi_dim)
	sum_pool.fill(0.0)
	var max_pool := PackedFloat32Array()
	max_pool.resize(phi_dim)
	max_pool.fill(-INF)
	var valid_count := 0
	var tok := PackedFloat32Array()
	tok.resize(entity_features)
	for j in entities:
		var base := ent_offset + j * entity_features
		if float(obs[base]) <= 0.5:
			continue
		for f in entity_features:
			tok[f] = x[base + f]
		var h_tok := tok
		for layer in ent_phi:
			h_tok = run_linear(h_tok, layer)
		if valid_count == 0:
			for i in phi_dim:
				sum_pool[i] = h_tok[i]
				max_pool[i] = h_tok[i]
		else:
			for i in phi_dim:
				sum_pool[i] += h_tok[i]
				if h_tok[i] > max_pool[i]:
					max_pool[i] = h_tok[i]
		valid_count += 1

	var pooled := PackedFloat32Array()
	pooled.resize(phi_dim * 2)
	if valid_count == 0:
		pooled.fill(0.0)
	else:
		var inv := 1.0 / float(valid_count)
		for i in phi_dim:
			pooled[i] = sum_pool[i] * inv
			pooled[phi_dim + i] = max_pool[i]
	var ent_feat := run_linear(pooled, ent_rho)

	var proprio_offset := ent_offset + entities * entity_features
	var core_in := PackedFloat32Array()
	core_in.resize(core_input_size)
	var cursor := 0
	for i in geo_feat.size():
		core_in[cursor] = geo_feat[i]
		cursor += 1
	for i in ent_feat.size():
		core_in[cursor] = ent_feat[i]
		cursor += 1
	for i in proprio:
		core_in[cursor] = x[proprio_offset + i]
		cursor += 1

	var h := state
	if h.size() != hidden_size:
		h = initial_state()

	var gates := hidden_size * 3
	var gi := PackedFloat32Array()
	gi.resize(gates)
	var gh := PackedFloat32Array()
	gh.resize(gates)
	for g in gates:
		var sum_i := gru_b_ih[g]
		var ih_base := g * core_input_size
		for i in core_input_size:
			sum_i += gru_w_ih[ih_base + i] * core_in[i]
		gi[g] = sum_i
		var sum_h := gru_b_hh[g]
		var hh_base := g * hidden_size
		for i in hidden_size:
			sum_h += gru_w_hh[hh_base + i] * h[i]
		gh[g] = sum_h

	var h_next := PackedFloat32Array()
	h_next.resize(hidden_size)
	var h2 := hidden_size * 2
	for i in hidden_size:
		var r := 1.0 / (1.0 + exp(-(gi[i] + gh[i])))
		var z := 1.0 / (1.0 + exp(-(gi[hidden_size + i] + gh[hidden_size + i])))
		var n := tanh(gi[h2 + i] + r * gh[h2 + i])
		h_next[i] = (1.0 - z) * n + z * h[i]

	var act_vec := h_next
	for layer in actor_layers:
		act_vec = run_linear(act_vec, layer)

	var action := []
	for i in act_vec.size():
		action.append(clampf(act_vec[i], -1.0, 1.0))
	return {"action": action, "state": h_next}


func act(obs: Array) -> Array:
	return step(obs, initial_state())["action"]
