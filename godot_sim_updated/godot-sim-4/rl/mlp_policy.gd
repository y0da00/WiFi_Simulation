extends RefCounted

const ACT_NONE: int = 0
const ACT_RELU: int = 1
const ACT_TANH: int = 2


class PackedLinear:
	var blocks: Array[Projection] = []
	var bias: Array[Vector4] = []
	var out_v4: Array[Vector4] = []
	var out_dim: int = 0
	var in_dim: int = 0
	var out_blocks: int = 0
	var in_blocks: int = 0
	var act_code: int = 0


class PackedConv:
	var blocks: Array[Projection] = []
	var bias: Array[Vector4] = []
	var gather_idx: PackedInt32Array = PackedInt32Array()
	var im2col_v4: Array[Vector4] = []
	var out_v4: Array[Vector4] = []
	var out_ch: int = 0
	var in_ch: int = 0
	var kernel: int = 0
	var length: int = 0
	var out_blocks: int = 0
	var in_ch_blocks: int = 0
	var im2col_blocks: int = 0
	var act_code: int = 0


var layers: Array = []
var obs_size: int = 0
var action_size: int = 0
var source: String = ""
var error: String = ""

var recurrent: bool = false
var rays: int = 24
var ray_channels: int = 5
var entities: int = 12
var entity_features: int = 11
var proprio: int = 17
var hidden_size: int = 96
var core_input_size: int = 145

var obs_mean: PackedFloat32Array = PackedFloat32Array()
var obs_std: PackedFloat32Array = PackedFloat32Array()
var obs_clip: float = 10.0

var geo_convs: Array = []
var geo_linear: Dictionary = {}
var ent_phi: Array = []
var ent_rho: Dictionary = {}
var gru_w_ih: PackedFloat32Array = PackedFloat32Array()
var gru_w_hh: PackedFloat32Array = PackedFloat32Array()
var gru_b_ih: PackedFloat32Array = PackedFloat32Array()
var gru_b_hh: PackedFloat32Array = PackedFloat32Array()
var actor_layers: Array = []

var allow_native: bool = true
var native: Object = null

var _obs_buf: PackedFloat32Array = PackedFloat32Array()
var _obs_safe_std: PackedFloat32Array = PackedFloat32Array()
var _ray_ch_blocks: int = 0
var _conv_in_v4: Array[Vector4] = []
var _geo_convs: Array[PackedConv] = []
var _geo_linear: PackedLinear = null
var _ent_offset: int = 0
var _ent_tok_blocks: int = 0
var _ent_tok_v4: Array[Vector4] = []
var _ent_phi: Array[PackedLinear] = []
var _phi_dim: int = 0
var _phi_blocks: int = 0
var _sum_pool_v4: Array[Vector4] = []
var _max_pool_v4: Array[Vector4] = []
var _pooled_v4: Array[Vector4] = []
var _ent_rho: PackedLinear = null
var _proprio_offset: int = 0
var _geo_out_blocks: int = 0
var _ent_out_blocks: int = 0
var _proprio_blocks: int = 0
var _core_in_blocks: int = 0
var _core_in_v4: Array[Vector4] = []
var _h_blocks: int = 0
var _h_v4: Array[Vector4] = []
var _h_next_v4: Array[Vector4] = []
var _gru_w_ih_r: Array[Projection] = []
var _gru_w_ih_z: Array[Projection] = []
var _gru_w_ih_n: Array[Projection] = []
var _gru_w_hh_r: Array[Projection] = []
var _gru_w_hh_z: Array[Projection] = []
var _gru_w_hh_n: Array[Projection] = []
var _gru_b_r: Array[Vector4] = []
var _gru_b_z: Array[Vector4] = []
var _gru_b_ih_n: Array[Vector4] = []
var _gru_b_hh_n: Array[Vector4] = []
var _gru_r_v4: Array[Vector4] = []
var _gru_z_v4: Array[Vector4] = []
var _gru_ni_v4: Array[Vector4] = []
var _gru_nh_v4: Array[Vector4] = []
var _actor_layers: Array[PackedLinear] = []
var _legacy_layers: Array[PackedLinear] = []
var _legacy_in_v4: Array[Vector4] = []

var plastic_enabled: bool = false
var plastic_dim: int = 0
var plastic_h_size: int = 0
var plastic_h_max: float = 1.0
var plastic_mod_scale: float = 0.25
var plastic_adr_index: int = -1
var plastic_eta: float = 0.0
var _plastic_in_proj: PackedLinear = null
var _plastic_out_proj: PackedLinear = null
var _plastic_base_w: PackedFloat32Array = PackedFloat32Array()
var _plastic_base_b: PackedFloat32Array = PackedFloat32Array()
var _plastic_alpha: PackedFloat32Array = PackedFloat32Array()
var _plastic_mod_w: PackedFloat32Array = PackedFloat32Array()
var _plastic_mod_b: float = 0.0
var _plastic_x: PackedFloat32Array = PackedFloat32Array()
var _plastic_y: PackedFloat32Array = PackedFloat32Array()
var _plastic_y_v4: Array[Vector4] = []
var _plastic_h_out_v4: Array[Vector4] = []

var attn_enabled: bool = false
var attn_heads: int = 0
var attn_head_dim: int = 0
var attn_scale: float = 1.0
var _attn_q: PackedFloat32Array = PackedFloat32Array()
var _attn_k: PackedLinear = null
var _attn_v: PackedLinear = null
var last_attention_weights: PackedFloat32Array = PackedFloat32Array()


func clear_state() -> void:
	native = null
	layers.clear()
	obs_size = 0
	action_size = 0
	error = ""
	recurrent = false
	obs_clip = 10.0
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
	_obs_buf = PackedFloat32Array()
	_obs_safe_std = PackedFloat32Array()
	_ray_ch_blocks = 0
	_conv_in_v4.clear()
	_geo_convs.clear()
	_geo_linear = null
	_ent_offset = 0
	_ent_tok_blocks = 0
	_ent_tok_v4.clear()
	_ent_phi.clear()
	_phi_dim = 0
	_phi_blocks = 0
	_sum_pool_v4.clear()
	_max_pool_v4.clear()
	_pooled_v4.clear()
	_ent_rho = null
	_proprio_offset = 0
	_geo_out_blocks = 0
	_ent_out_blocks = 0
	_proprio_blocks = 0
	_core_in_blocks = 0
	_core_in_v4.clear()
	_h_blocks = 0
	_h_v4.clear()
	_h_next_v4.clear()
	_gru_w_ih_r.clear()
	_gru_w_ih_z.clear()
	_gru_w_ih_n.clear()
	_gru_w_hh_r.clear()
	_gru_w_hh_z.clear()
	_gru_w_hh_n.clear()
	_gru_b_r.clear()
	_gru_b_z.clear()
	_gru_b_ih_n.clear()
	_gru_b_hh_n.clear()
	_gru_r_v4.clear()
	_gru_z_v4.clear()
	_gru_ni_v4.clear()
	_gru_nh_v4.clear()
	_actor_layers.clear()
	_legacy_layers.clear()
	_legacy_in_v4.clear()
	plastic_enabled = false
	attn_enabled = false
	attn_heads = 0
	attn_head_dim = 0
	attn_scale = 1.0
	_attn_q = PackedFloat32Array()
	_attn_k = null
	_attn_v = null
	last_attention_weights = PackedFloat32Array()
	plastic_dim = 0
	plastic_h_size = 0
	plastic_h_max = 1.0
	plastic_mod_scale = 0.25
	plastic_adr_index = -1
	plastic_eta = 0.0
	_plastic_in_proj = null
	_plastic_out_proj = null
	_plastic_base_w = PackedFloat32Array()
	_plastic_base_b = PackedFloat32Array()
	_plastic_alpha = PackedFloat32Array()
	_plastic_mod_w = PackedFloat32Array()
	_plastic_mod_b = 0.0
	_plastic_x = PackedFloat32Array()
	_plastic_y = PackedFloat32Array()
	_plastic_y_v4.clear()
	_plastic_h_out_v4.clear()


func _parse_activation(act_name: String) -> int:
	if act_name == "relu":
		return ACT_RELU
	if act_name == "tanh":
		return ACT_TANH
	return ACT_NONE


func _identity_col_map(in_dim: int) -> PackedInt32Array:
	var in_blocks: int = (in_dim + 3) >> 2
	var col_map := PackedInt32Array()
	col_map.resize(in_blocks << 2)
	col_map.fill(-1)
	for i in in_dim:
		col_map[i] = i
	return col_map


func _pack_matrix_mapped(
	flat_w: PackedFloat32Array,
	out_dim: int,
	src_in_dim: int,
	row_offset: int,
	col_map: PackedInt32Array
) -> Array[Projection]:
	var out_blocks: int = (out_dim + 3) >> 2
	var in_blocks: int = col_map.size() >> 2
	var blocks: Array[Projection] = []
	blocks.resize(out_blocks * in_blocks)
	for ob in out_blocks:
		var r0: int = ob << 2
		var r1: int = r0 + 1
		var r2: int = r0 + 2
		var r3: int = r0 + 3
		var b0: int = (row_offset + r0) * src_in_dim if r0 < out_dim else -1
		var b1: int = (row_offset + r1) * src_in_dim if r1 < out_dim else -1
		var b2: int = (row_offset + r2) * src_in_dim if r2 < out_dim else -1
		var b3: int = (row_offset + r3) * src_in_dim if r3 < out_dim else -1
		var dst_row: int = ob * in_blocks
		for ib in in_blocks:
			var cm_base: int = ib << 2
			var c0: int = col_map[cm_base]
			var c1: int = col_map[cm_base + 1]
			var c2: int = col_map[cm_base + 2]
			var c3: int = col_map[cm_base + 3]
			var col0: Vector4 = Vector4(
				flat_w[b0 + c0] if (b0 >= 0 and c0 >= 0) else 0.0,
				flat_w[b1 + c0] if (b1 >= 0 and c0 >= 0) else 0.0,
				flat_w[b2 + c0] if (b2 >= 0 and c0 >= 0) else 0.0,
				flat_w[b3 + c0] if (b3 >= 0 and c0 >= 0) else 0.0
			)
			var col1: Vector4 = Vector4(
				flat_w[b0 + c1] if (b0 >= 0 and c1 >= 0) else 0.0,
				flat_w[b1 + c1] if (b1 >= 0 and c1 >= 0) else 0.0,
				flat_w[b2 + c1] if (b2 >= 0 and c1 >= 0) else 0.0,
				flat_w[b3 + c1] if (b3 >= 0 and c1 >= 0) else 0.0
			)
			var col2: Vector4 = Vector4(
				flat_w[b0 + c2] if (b0 >= 0 and c2 >= 0) else 0.0,
				flat_w[b1 + c2] if (b1 >= 0 and c2 >= 0) else 0.0,
				flat_w[b2 + c2] if (b2 >= 0 and c2 >= 0) else 0.0,
				flat_w[b3 + c2] if (b3 >= 0 and c2 >= 0) else 0.0
			)
			var col3: Vector4 = Vector4(
				flat_w[b0 + c3] if (b0 >= 0 and c3 >= 0) else 0.0,
				flat_w[b1 + c3] if (b1 >= 0 and c3 >= 0) else 0.0,
				flat_w[b2 + c3] if (b2 >= 0 and c3 >= 0) else 0.0,
				flat_w[b3 + c3] if (b3 >= 0 and c3 >= 0) else 0.0
			)
			blocks[dst_row + ib] = Projection(col0, col1, col2, col3)
	return blocks


func _pack_bias(bias: PackedFloat32Array, dim: int, offset: int = 0) -> Array[Vector4]:
	var blocks: int = (dim + 3) >> 2
	var out: Array[Vector4] = []
	out.resize(blocks)
	for b in blocks:
		var i: int = b << 2
		out[b] = Vector4(
			bias[offset + i] if i < dim else 0.0,
			bias[offset + i + 1] if i + 1 < dim else 0.0,
			bias[offset + i + 2] if i + 2 < dim else 0.0,
			bias[offset + i + 3] if i + 3 < dim else 0.0
		)
	return out


func _pack_bias_sum(
	b_a: PackedFloat32Array,
	b_b: PackedFloat32Array,
	dim: int,
	offset: int
) -> Array[Vector4]:
	var blocks: int = (dim + 3) >> 2
	var out: Array[Vector4] = []
	out.resize(blocks)
	for b in blocks:
		var i: int = b << 2
		out[b] = Vector4(
			(b_a[offset + i] + b_b[offset + i]) if i < dim else 0.0,
			(b_a[offset + i + 1] + b_b[offset + i + 1]) if i + 1 < dim else 0.0,
			(b_a[offset + i + 2] + b_b[offset + i + 2]) if i + 2 < dim else 0.0,
			(b_a[offset + i + 3] + b_b[offset + i + 3]) if i + 3 < dim else 0.0
		)
	return out


func _build_packed_linear_mapped(layer: Dictionary, col_map: PackedInt32Array) -> PackedLinear:
	var pl := PackedLinear.new()
	var out_dim: int = int(layer["out_dim"])
	var in_dim: int = int(layer["in_dim"])
	var flat_w: PackedFloat32Array = layer["weight"]
	var bias: PackedFloat32Array = layer["bias"]
	pl.out_dim = out_dim
	pl.in_dim = in_dim
	pl.out_blocks = (out_dim + 3) >> 2
	pl.in_blocks = col_map.size() >> 2
	pl.act_code = _parse_activation(str(layer["activation"]))
	pl.blocks = _pack_matrix_mapped(flat_w, out_dim, in_dim, 0, col_map)
	pl.bias = _pack_bias(bias, out_dim, 0)
	pl.out_v4.resize(pl.out_blocks)
	return pl


func _build_packed_linear(layer: Dictionary) -> PackedLinear:
	var in_dim: int = int(layer["in_dim"])
	return _build_packed_linear_mapped(layer, _identity_col_map(in_dim))


func _build_packed_conv(conv: Dictionary, length: int) -> PackedConv:
	var pc := PackedConv.new()
	var out_ch: int = int(conv["out_ch"])
	var in_ch: int = int(conv["in_ch"])
	var kernel: int = int(conv["kernel"])
	var pad: int = kernel >> 1
	var flat_w: PackedFloat32Array = conv["weight"]
	var bias: PackedFloat32Array = conv["bias"]
	var out_blocks: int = (out_ch + 3) >> 2
	var in_ch_blocks: int = (in_ch + 3) >> 2
	var im2col_blocks: int = kernel * in_ch_blocks
	pc.out_ch = out_ch
	pc.in_ch = in_ch
	pc.kernel = kernel
	pc.length = length
	pc.out_blocks = out_blocks
	pc.in_ch_blocks = in_ch_blocks
	pc.im2col_blocks = im2col_blocks
	pc.act_code = _parse_activation(str(conv["activation"]))
	var col_map := PackedInt32Array()
	col_map.resize(im2col_blocks << 2)
	col_map.fill(-1)
	var t: int = 0
	for tap in kernel:
		for ib in in_ch_blocks:
			var cm_base: int = t << 2
			var ic_base: int = ib << 2
			for m in 4:
				var ic: int = ic_base + m
				if ic < in_ch:
					col_map[cm_base + m] = ic * kernel + tap
			t += 1
	pc.blocks = _pack_matrix_mapped(flat_w, out_ch, in_ch * kernel, 0, col_map)
	pc.bias = _pack_bias(bias, out_ch, 0)
	pc.gather_idx.resize(length * im2col_blocks)
	if length > 0:
		var pos: int = 0
		for k in length:
			for tap in kernel:
				var src_k: int = posmod(k + tap - pad, length)
				var src_base: int = src_k * in_ch_blocks
				for ib in in_ch_blocks:
					pc.gather_idx[pos] = src_base + ib
					pos += 1
	pc.im2col_v4.resize(im2col_blocks)
	pc.out_v4.resize(length * out_blocks)
	return pc


func parse_matrix(rows: Array) -> Dictionary:
	var out_dim: int = rows.size()
	var in_dim: int = (rows[0] as Array).size() if out_dim > 0 else 0
	var flat := PackedFloat32Array()
	flat.resize(out_dim * in_dim)
	var pos: int = 0
	for r in out_dim:
		var row: Array = rows[r]
		for c in in_dim:
			flat[pos] = float(row[c])
			pos += 1
	return {"weight": flat, "out_dim": out_dim, "in_dim": in_dim}


func parse_linear(d: Dictionary) -> Dictionary:
	var m: Dictionary = parse_matrix(d["weight"])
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
	var out_ch: int = w3.size()
	var in_ch: int = (w3[0] as Array).size() if out_ch > 0 else 0
	var kernel: int = int(d.get("kernel", (w3[0][0] as Array).size() if in_ch > 0 else 0))
	var flat := PackedFloat32Array()
	flat.resize(out_ch * in_ch * kernel)
	var pos: int = 0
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
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not parsed is Dictionary:
		error = "policy file %s is not a valid JSON object" % path
		return false
	var data: Dictionary = parsed
	if str(data.get("format", "")) == "evac_recurrent_v1":
		return load_recurrent(data)
	if data.has("layers"):
		return load_legacy(data)
	error = "policy file %s is not a recognized policy export" % path
	return false


func load_legacy(parsed: Dictionary) -> bool:
	recurrent = false
	var raw_layers: Array = parsed["layers"]
	for layer_var: Variant in raw_layers:
		var layer: Dictionary = layer_var
		var raw_weights: Array = layer["weight"]
		var weights: Array = []
		for row_var: Variant in raw_weights:
			var row: Array = row_var
			weights.append(PackedFloat32Array(row))
		layers.append({
			"weight": weights,
			"bias": PackedFloat32Array(layer["bias"]),
			"activation": str(layer.get("activation", "")),
		})
		_legacy_layers.append(_build_packed_linear(parse_linear(layer)))
	obs_size = int(parsed.get("obs_size", 0))
	if obs_size <= 0 and not layers.is_empty():
		var first_w: Array = layers[0]["weight"]
		if not first_w.is_empty():
			var first_row: PackedFloat32Array = first_w[0]
			obs_size = first_row.size()
	action_size = (layers[-1]["bias"] as PackedFloat32Array).size() if not layers.is_empty() else 0
	if not _legacy_layers.is_empty():
		_legacy_in_v4.resize(_legacy_layers[0].in_blocks)
	return true


func load_recurrent(parsed: Dictionary) -> bool:
	var req_keys: Array[String] = ["geometry", "entity", "core", "actor"]
	for req: String in req_keys:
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
	_obs_buf.resize(obs_size)
	_obs_safe_std.resize(obs_size)
	for i in obs_size:
		var s: float = obs_std[i]
		_obs_safe_std[i] = s if s != 0.0 else 1.0

	_ray_ch_blocks = (ray_channels + 3) >> 2
	_conv_in_v4.resize(rays * _ray_ch_blocks)

	var geo: Dictionary = parsed["geometry"]
	var raw_convs: Array = geo["conv"]
	var last_ch: int = ray_channels
	for c_var: Variant in raw_convs:
		var c_dict: Dictionary = parse_conv(c_var as Dictionary)
		geo_convs.append(c_dict)
		var pc: PackedConv = _build_packed_conv(c_dict, rays)
		_geo_convs.append(pc)
		last_ch = pc.out_ch

	geo_linear = parse_linear(geo["linear"])
	var geo_in_dim: int = int(geo_linear["in_dim"])
	var last_ch_blocks: int = (last_ch + 3) >> 2
	var geo_col_map := PackedInt32Array()
	geo_col_map.resize((rays * last_ch_blocks) << 2)
	geo_col_map.fill(-1)
	for k in rays:
		for ob in last_ch_blocks:
			var cm_base: int = (k * last_ch_blocks + ob) << 2
			var o_base: int = ob << 2
			for m in 4:
				var o: int = o_base + m
				if o < last_ch:
					var col: int = o * rays + k
					if col < geo_in_dim:
						geo_col_map[cm_base + m] = col
	_geo_linear = _build_packed_linear_mapped(geo_linear, geo_col_map)

	_ent_offset = rays * ray_channels
	_ent_tok_blocks = (entity_features + 3) >> 2
	_ent_tok_v4.resize(_ent_tok_blocks)

	var ent: Dictionary = parsed["entity"]
	var raw_phi: Array = ent["phi"]
	for p_var: Variant in raw_phi:
		var p_dict: Dictionary = parse_linear(p_var as Dictionary)
		ent_phi.append(p_dict)
		_ent_phi.append(_build_packed_linear(p_dict))
	_phi_dim = _ent_phi[-1].out_dim if not _ent_phi.is_empty() else entity_features
	_phi_blocks = (_phi_dim + 3) >> 2
	_sum_pool_v4.resize(_phi_blocks)
	_max_pool_v4.resize(_phi_blocks)
	_pooled_v4.resize(_phi_blocks << 1)
	last_attention_weights = PackedFloat32Array()
	last_attention_weights.resize(entities)
	last_attention_weights.fill(0.0)
	if ent.has("attention") and ent["attention"] is Dictionary:
		var attn: Dictionary = ent["attention"]
		attn_heads = int(attn.get("heads", 0))
		if attn_heads > 0 and (_phi_dim % attn_heads) == 0:
			attn_head_dim = _phi_dim / attn_heads
			attn_scale = 1.0 / sqrt(float(attn_head_dim))
			_attn_q = parse_matrix(attn["query"])["weight"]
			_attn_k = _build_packed_linear(parse_linear(attn["key"] as Dictionary))
			_attn_v = _build_packed_linear(parse_linear(attn["value"] as Dictionary))
			attn_enabled = true

	ent_rho = parse_linear(ent["rho"])
	var rho_in_dim: int = int(ent_rho["in_dim"])
	var rho_col_map := PackedInt32Array()
	rho_col_map.resize((_phi_blocks << 1) << 2)
	rho_col_map.fill(-1)
	var second_base: int = _phi_blocks << 2
	for i in _phi_dim:
		if i < rho_in_dim:
			rho_col_map[i] = i
		var sec_col: int = _phi_dim + i
		if sec_col < rho_in_dim:
			rho_col_map[second_base + i] = sec_col
	_ent_rho = _build_packed_linear_mapped(ent_rho, rho_col_map)

	_proprio_offset = _ent_offset + entities * entity_features
	_geo_out_blocks = _geo_linear.out_blocks
	_ent_out_blocks = _ent_rho.out_blocks
	_proprio_blocks = (proprio + 3) >> 2
	_core_in_blocks = _geo_out_blocks + _ent_out_blocks + _proprio_blocks
	_core_in_v4.resize(_core_in_blocks)

	var core: Dictionary = parsed["core"]
	core_input_size = int(core.get("input_size", 145))
	hidden_size = int(core.get("hidden_size", hidden_size))
	gru_w_ih = parse_matrix(core["weight_ih"])["weight"]
	gru_w_hh = parse_matrix(core["weight_hh"])["weight"]
	gru_b_ih = PackedFloat32Array(core["bias_ih"])
	gru_b_hh = PackedFloat32Array(core["bias_hh"])

	var ih_col_map := PackedInt32Array()
	ih_col_map.resize(_core_in_blocks << 2)
	ih_col_map.fill(-1)
	var geo_dim: int = _geo_linear.out_dim
	var ent_dim: int = _ent_rho.out_dim
	for i in geo_dim:
		if i < core_input_size:
			ih_col_map[i] = i
	var ent_v4_off: int = _geo_out_blocks << 2
	for i in ent_dim:
		var c: int = geo_dim + i
		if c < core_input_size:
			ih_col_map[ent_v4_off + i] = c
	var prop_v4_off: int = (_geo_out_blocks + _ent_out_blocks) << 2
	for i in proprio:
		var c: int = geo_dim + ent_dim + i
		if c < core_input_size:
			ih_col_map[prop_v4_off + i] = c

	var hh_col_map: PackedInt32Array = _identity_col_map(hidden_size)
	_h_blocks = (hidden_size + 3) >> 2
	_h_v4.resize(_h_blocks)
	_h_next_v4.resize(_h_blocks)
	_gru_r_v4.resize(_h_blocks)
	_gru_z_v4.resize(_h_blocks)
	_gru_ni_v4.resize(_h_blocks)
	_gru_nh_v4.resize(_h_blocks)

	var h2: int = hidden_size * 2
	_gru_w_ih_r = _pack_matrix_mapped(gru_w_ih, hidden_size, core_input_size, 0, ih_col_map)
	_gru_w_ih_z = _pack_matrix_mapped(gru_w_ih, hidden_size, core_input_size, hidden_size, ih_col_map)
	_gru_w_ih_n = _pack_matrix_mapped(gru_w_ih, hidden_size, core_input_size, h2, ih_col_map)
	_gru_w_hh_r = _pack_matrix_mapped(gru_w_hh, hidden_size, hidden_size, 0, hh_col_map)
	_gru_w_hh_z = _pack_matrix_mapped(gru_w_hh, hidden_size, hidden_size, hidden_size, hh_col_map)
	_gru_w_hh_n = _pack_matrix_mapped(gru_w_hh, hidden_size, hidden_size, h2, hh_col_map)
	_gru_b_r = _pack_bias_sum(gru_b_ih, gru_b_hh, hidden_size, 0)
	_gru_b_z = _pack_bias_sum(gru_b_ih, gru_b_hh, hidden_size, hidden_size)
	_gru_b_ih_n = _pack_bias(gru_b_ih, hidden_size, h2)
	_gru_b_hh_n = _pack_bias(gru_b_hh, hidden_size, h2)

	if parsed.has("plastic") and parsed["plastic"] is Dictionary:
		var pl: Dictionary = parsed["plastic"]
		plastic_dim = int(pl.get("dim", 32))
		plastic_h_size = plastic_dim * plastic_dim
		plastic_h_max = float(pl.get("h_max", 1.0))
		plastic_mod_scale = float(pl.get("mod_scale", 0.25))
		plastic_adr_index = int(pl.get("adrenaline_index", obs_size - 1))
		var eta_raw: float = float(pl.get("eta_raw", 1.5))
		plastic_eta = 1.0 / (1.0 + exp(-eta_raw))
		_plastic_in_proj = _build_packed_linear(parse_linear(pl["in_proj"] as Dictionary))
		_plastic_out_proj = _build_packed_linear(parse_linear(pl["out_proj"] as Dictionary))
		_plastic_base_w = parse_matrix(pl["base_weight"])["weight"]
		_plastic_base_b = PackedFloat32Array(pl["base_bias"])
		_plastic_alpha = parse_matrix(pl["alpha"])["weight"]
		var mod_d: Dictionary = pl["mod"]
		_plastic_mod_w = parse_matrix(mod_d["weight"])["weight"]
		var mod_b_arr: Array = mod_d["bias"]
		_plastic_mod_b = float(mod_b_arr[0]) if not mod_b_arr.is_empty() else 0.0
		_plastic_x.resize(plastic_dim)
		_plastic_y.resize(plastic_dim)
		_plastic_y_v4.resize((plastic_dim + 3) >> 2)
		_plastic_h_out_v4.resize(_h_blocks)
		plastic_enabled = true

	var raw_actor: Array = parsed["actor"]
	for a_var: Variant in raw_actor:
		var a_dict: Dictionary = parse_linear(a_var as Dictionary)
		actor_layers.append(a_dict)
		_actor_layers.append(_build_packed_linear(a_dict))
	setup_native(parsed)
	return true


func setup_native(parsed: Dictionary) -> void:
	native = null
	if not allow_native or not ClassDB.class_exists(&"EvacPolicyNative"):
		return
	var n: Object = ClassDB.instantiate(&"EvacPolicyNative")
	if n == null:
		return
	if not n.setup(parsed):
		push_warning("Native policy unavailable for %s" % source)
		return
	var expected_state: int = hidden_size + (plastic_h_size if plastic_enabled else 0)
	if n.get_hidden_size() == hidden_size and n.get_action_size() == action_size and n.get_obs_size() == obs_size and n.get_state_size() == expected_state:
		native = n


func has_attention() -> bool:
	return attn_enabled


func get_last_attention_weights() -> PackedFloat32Array:
	return last_attention_weights


func uses_native() -> bool:
	return native != null


func is_recurrent() -> bool:
	return recurrent


func has_plasticity() -> bool:
	return plastic_enabled


func initial_state() -> PackedFloat32Array:
	var h := PackedFloat32Array()
	if recurrent:
		h.resize(hidden_size + (plastic_h_size if plastic_enabled else 0))
		h.fill(0.0)
	return h


func apply_act(v: float, activation: String) -> float:
	if activation == "relu":
		return v if v > 0.0 else 0.0
	if activation == "tanh":
		return tanh(v)
	return v


func run_linear(x: PackedFloat32Array, layer: Dictionary) -> PackedFloat32Array:
	var out_dim: int = int(layer["out_dim"])
	var in_dim: int = int(layer["in_dim"])
	var w: PackedFloat32Array = layer["weight"]
	var b: PackedFloat32Array = layer["bias"]
	var act_name: String = str(layer["activation"])
	var out := PackedFloat32Array()
	out.resize(out_dim)
	for o in out_dim:
		var sum: float = b[o]
		var base: int = o * in_dim
		for i in in_dim:
			sum += w[base + i] * x[i]
		out[o] = apply_act(sum, act_name)
	return out


func run_conv_circular(c_in: PackedFloat32Array, conv: Dictionary, length: int) -> PackedFloat32Array:
	var out_ch: int = int(conv["out_ch"])
	var in_ch: int = int(conv["in_ch"])
	var kernel: int = int(conv["kernel"])
	var pad: int = kernel >> 1
	var w: PackedFloat32Array = conv["weight"]
	var b: PackedFloat32Array = conv["bias"]
	var act_name: String = str(conv["activation"])
	var c_out := PackedFloat32Array()
	c_out.resize(out_ch * length)
	for o in out_ch:
		var bias_o: float = b[o]
		var out_base: int = o * length
		var w_o_base: int = o * in_ch * kernel
		for k in length:
			var sum: float = bias_o
			for ic in in_ch:
				var in_base: int = ic * length
				var w_base: int = w_o_base + ic * kernel
				for tap in kernel:
					var idx: int = posmod(k + tap - pad, length)
					sum += w[w_base + tap] * c_in[in_base + idx]
			c_out[out_base + k] = apply_act(sum, act_name)
	return c_out


func _pack_floats_to_v4(
	src: PackedFloat32Array,
	src_offset: int,
	count: int,
	dst: Array[Vector4],
	dst_offset: int = 0
) -> void:
	var full: int = count >> 2
	var rem: int = count & 3
	for b in full:
		var s: int = src_offset + (b << 2)
		dst[dst_offset + b] = Vector4(src[s], src[s + 1], src[s + 2], src[s + 3])
	if rem > 0:
		var s: int = src_offset + (full << 2)
		dst[dst_offset + full] = Vector4(
			src[s],
			src[s + 1] if rem > 1 else 0.0,
			src[s + 2] if rem > 2 else 0.0,
			0.0
		)


func _run_linear_v4(in_v4: Array[Vector4], layer: PackedLinear) -> Array[Vector4]:
	var blocks: Array[Projection] = layer.blocks
	var bias: Array[Vector4] = layer.bias
	var out_v4: Array[Vector4] = layer.out_v4
	var out_blocks: int = layer.out_blocks
	var in_blocks: int = layer.in_blocks
	var act_code: int = layer.act_code
	var ob: int = 0
	var out_blocks_4: int = out_blocks - (out_blocks & 3)
	while ob < out_blocks_4:
		var b0: int = ob * in_blocks
		var b1: int = b0 + in_blocks
		var b2: int = b1 + in_blocks
		var b3: int = b2 + in_blocks
		var a0: Vector4 = bias[ob]
		var a1: Vector4 = bias[ob + 1]
		var a2: Vector4 = bias[ob + 2]
		var a3: Vector4 = bias[ob + 3]
		for ib in in_blocks:
			var v: Vector4 = in_v4[ib]
			a0 += blocks[b0 + ib] * v
			a1 += blocks[b1 + ib] * v
			a2 += blocks[b2 + ib] * v
			a3 += blocks[b3 + ib] * v
		if act_code == ACT_RELU:
			out_v4[ob] = a0.max(Vector4.ZERO)
			out_v4[ob + 1] = a1.max(Vector4.ZERO)
			out_v4[ob + 2] = a2.max(Vector4.ZERO)
			out_v4[ob + 3] = a3.max(Vector4.ZERO)
		elif act_code == ACT_TANH:
			out_v4[ob] = Vector4(tanh(a0.x), tanh(a0.y), tanh(a0.z), tanh(a0.w))
			out_v4[ob + 1] = Vector4(tanh(a1.x), tanh(a1.y), tanh(a1.z), tanh(a1.w))
			out_v4[ob + 2] = Vector4(tanh(a2.x), tanh(a2.y), tanh(a2.z), tanh(a2.w))
			out_v4[ob + 3] = Vector4(tanh(a3.x), tanh(a3.y), tanh(a3.z), tanh(a3.w))
		else:
			out_v4[ob] = a0
			out_v4[ob + 1] = a1
			out_v4[ob + 2] = a2
			out_v4[ob + 3] = a3
		ob += 4
	while ob < out_blocks:
		var b0: int = ob * in_blocks
		var a0: Vector4 = bias[ob]
		for ib in in_blocks:
			a0 += blocks[b0 + ib] * in_v4[ib]
		if act_code == ACT_RELU:
			out_v4[ob] = a0.max(Vector4.ZERO)
		elif act_code == ACT_TANH:
			out_v4[ob] = Vector4(tanh(a0.x), tanh(a0.y), tanh(a0.z), tanh(a0.w))
		else:
			out_v4[ob] = a0
		ob += 1
	return out_v4


func _run_conv_v4(in_v4: Array[Vector4], conv: PackedConv) -> Array[Vector4]:
	var blocks: Array[Projection] = conv.blocks
	var bias: Array[Vector4] = conv.bias
	var gather_idx: PackedInt32Array = conv.gather_idx
	var out_v4: Array[Vector4] = conv.out_v4
	var length: int = conv.length
	var out_blocks: int = conv.out_blocks
	var im2col_blocks: int = conv.im2col_blocks
	var act_code: int = conv.act_code
	if out_blocks == 4:
		var bias0: Vector4 = bias[0]
		var bias1: Vector4 = bias[1]
		var bias2: Vector4 = bias[2]
		var bias3: Vector4 = bias[3]
		var b1: int = im2col_blocks
		var b2: int = im2col_blocks * 2
		var b3: int = im2col_blocks * 3
		for k in length:
			var g_base: int = k * im2col_blocks
			var a0: Vector4 = bias0
			var a1: Vector4 = bias1
			var a2: Vector4 = bias2
			var a3: Vector4 = bias3
			for t in im2col_blocks:
				var v: Vector4 = in_v4[gather_idx[g_base + t]]
				a0 += blocks[t] * v
				a1 += blocks[b1 + t] * v
				a2 += blocks[b2 + t] * v
				a3 += blocks[b3 + t] * v
			var o_base: int = k << 2
			if act_code == ACT_RELU:
				out_v4[o_base] = a0.max(Vector4.ZERO)
				out_v4[o_base + 1] = a1.max(Vector4.ZERO)
				out_v4[o_base + 2] = a2.max(Vector4.ZERO)
				out_v4[o_base + 3] = a3.max(Vector4.ZERO)
			elif act_code == ACT_TANH:
				out_v4[o_base] = Vector4(tanh(a0.x), tanh(a0.y), tanh(a0.z), tanh(a0.w))
				out_v4[o_base + 1] = Vector4(tanh(a1.x), tanh(a1.y), tanh(a1.z), tanh(a1.w))
				out_v4[o_base + 2] = Vector4(tanh(a2.x), tanh(a2.y), tanh(a2.z), tanh(a2.w))
				out_v4[o_base + 3] = Vector4(tanh(a3.x), tanh(a3.y), tanh(a3.z), tanh(a3.w))
			else:
				out_v4[o_base] = a0
				out_v4[o_base + 1] = a1
				out_v4[o_base + 2] = a2
				out_v4[o_base + 3] = a3
		return out_v4
	var im2col_v4: Array[Vector4] = conv.im2col_v4
	var out_blocks_4: int = out_blocks - (out_blocks & 3)
	for k in length:
		var g_base: int = k * im2col_blocks
		for t in im2col_blocks:
			im2col_v4[t] = in_v4[gather_idx[g_base + t]]
		var o_base: int = k * out_blocks
		var ob: int = 0
		while ob < out_blocks_4:
			var b0: int = ob * im2col_blocks
			var b1: int = b0 + im2col_blocks
			var b2: int = b1 + im2col_blocks
			var b3: int = b2 + im2col_blocks
			var a0: Vector4 = bias[ob]
			var a1: Vector4 = bias[ob + 1]
			var a2: Vector4 = bias[ob + 2]
			var a3: Vector4 = bias[ob + 3]
			for t in im2col_blocks:
				var v: Vector4 = im2col_v4[t]
				a0 += blocks[b0 + t] * v
				a1 += blocks[b1 + t] * v
				a2 += blocks[b2 + t] * v
				a3 += blocks[b3 + t] * v
			if act_code == ACT_RELU:
				out_v4[o_base + ob] = a0.max(Vector4.ZERO)
				out_v4[o_base + ob + 1] = a1.max(Vector4.ZERO)
				out_v4[o_base + ob + 2] = a2.max(Vector4.ZERO)
				out_v4[o_base + ob + 3] = a3.max(Vector4.ZERO)
			elif act_code == ACT_TANH:
				out_v4[o_base + ob] = Vector4(tanh(a0.x), tanh(a0.y), tanh(a0.z), tanh(a0.w))
				out_v4[o_base + ob + 1] = Vector4(tanh(a1.x), tanh(a1.y), tanh(a1.z), tanh(a1.w))
				out_v4[o_base + ob + 2] = Vector4(tanh(a2.x), tanh(a2.y), tanh(a2.z), tanh(a2.w))
				out_v4[o_base + ob + 3] = Vector4(tanh(a3.x), tanh(a3.y), tanh(a3.z), tanh(a3.w))
			else:
				out_v4[o_base + ob] = a0
				out_v4[o_base + ob + 1] = a1
				out_v4[o_base + ob + 2] = a2
				out_v4[o_base + ob + 3] = a3
			ob += 4
		while ob < out_blocks:
			var b0: int = ob * im2col_blocks
			var a0: Vector4 = bias[ob]
			for t in im2col_blocks:
				a0 += blocks[b0 + t] * im2col_v4[t]
			if act_code == ACT_RELU:
				out_v4[o_base + ob] = a0.max(Vector4.ZERO)
			elif act_code == ACT_TANH:
				out_v4[o_base + ob] = Vector4(tanh(a0.x), tanh(a0.y), tanh(a0.z), tanh(a0.w))
			else:
				out_v4[o_base + ob] = a0
			ob += 1
	return out_v4


func _unpack_clamped_action(vec_v4: Array[Vector4], dim: int) -> Array:
	var action: Array = []
	action.resize(dim)
	var full: int = dim >> 2
	var rem: int = dim & 3
	for b in full:
		var v: Vector4 = vec_v4[b]
		var idx: int = b << 2
		action[idx] = clampf(v.x, -1.0, 1.0)
		action[idx + 1] = clampf(v.y, -1.0, 1.0)
		action[idx + 2] = clampf(v.z, -1.0, 1.0)
		action[idx + 3] = clampf(v.w, -1.0, 1.0)
	if rem > 0:
		var v: Vector4 = vec_v4[full]
		var idx: int = full << 2
		action[idx] = clampf(v.x, -1.0, 1.0)
		if rem > 1:
			action[idx + 1] = clampf(v.y, -1.0, 1.0)
		if rem > 2:
			action[idx + 2] = clampf(v.z, -1.0, 1.0)
	return action


func step_legacy(obs: Array) -> Dictionary:
	if _legacy_layers.is_empty():
		var empty_res: Array = []
		empty_res.resize(obs.size())
		for i in obs.size():
			empty_res[i] = clampf(float(obs[i]), -1.0, 1.0)
		return {"action": empty_res, "state": PackedFloat32Array()}
	var in_dim: int = _legacy_layers[0].in_dim
	var in_v4: Array[Vector4] = _legacy_in_v4
	var full: int = in_dim >> 2
	var rem: int = in_dim & 3
	for b in full:
		var s: int = b << 2
		in_v4[b] = Vector4(float(obs[s]), float(obs[s + 1]), float(obs[s + 2]), float(obs[s + 3]))
	if rem > 0:
		var s: int = full << 2
		in_v4[full] = Vector4(
			float(obs[s]),
			float(obs[s + 1]) if rem > 1 else 0.0,
			float(obs[s + 2]) if rem > 2 else 0.0,
			0.0
		)
	var cur: Array[Vector4] = in_v4
	var out_dim: int = in_dim
	for layer: PackedLinear in _legacy_layers:
		cur = _run_linear_v4(cur, layer)
		out_dim = layer.out_dim
	return {"action": _unpack_clamped_action(cur, out_dim), "state": PackedFloat32Array()}


func step(obs: Array, state: PackedFloat32Array) -> Dictionary:
	if not recurrent:
		return step_legacy(obs)
	if native != null:
		var native_res: Dictionary = step_native(obs, state)
		if not native_res.is_empty():
			return native_res
	return step_gdscript(obs, state)


func step_gdscript(obs: Array, state: PackedFloat32Array) -> Dictionary:
	if not recurrent:
		return step_legacy(obs)
	var x: PackedFloat32Array = _obs_buf
	var mean: PackedFloat32Array = obs_mean
	var std: PackedFloat32Array = _obs_safe_std
	var clip: float = obs_clip
	var neg_clip: float = -clip
	for i in obs_size:
		x[i] = clampf((float(obs[i]) - mean[i]) / std[i], neg_clip, clip)

	var conv_v4: Array[Vector4] = _conv_in_v4
	var ray_ch: int = ray_channels
	var ray_cb: int = _ray_ch_blocks
	var full_cb: int = ray_ch >> 2
	var rem_c: int = ray_ch & 3
	for k in rays:
		var src: int = k * ray_ch
		var dst: int = k * ray_cb
		for cb in full_cb:
			var s: int = src + (cb << 2)
			conv_v4[dst + cb] = Vector4(x[s], x[s + 1], x[s + 2], x[s + 3])
		if rem_c > 0:
			var s: int = src + (full_cb << 2)
			conv_v4[dst + full_cb] = Vector4(
				x[s],
				x[s + 1] if rem_c > 1 else 0.0,
				x[s + 2] if rem_c > 2 else 0.0,
				0.0
			)
	for conv: PackedConv in _geo_convs:
		conv_v4 = _run_conv_v4(conv_v4, conv)
	var geo_feat_v4: Array[Vector4] = _run_linear_v4(conv_v4, _geo_linear)

	var ent_offset: int = _ent_offset
	var ent_feat_cnt: int = entity_features
	var ent_tok_v4: Array[Vector4] = _ent_tok_v4
	var phi_blocks: int = _phi_blocks
	var sum_pool: Array[Vector4] = _sum_pool_v4
	var max_pool: Array[Vector4] = _max_pool_v4
	var valid_count: int = 0
	if last_attention_weights.size() != entities:
		last_attention_weights.resize(entities)
	last_attention_weights.fill(0.0)
	var ent_valid: Array[bool] = []
	ent_valid.resize(entities)
	var k_all := PackedFloat32Array()
	var v_all := PackedFloat32Array()
	if attn_enabled:
		k_all.resize(entities * _phi_dim)
		v_all.resize(entities * _phi_dim)
	for j in entities:
		var base: int = ent_offset + j * ent_feat_cnt
		if float(obs[base]) <= 0.5:
			ent_valid[j] = false
			continue
		ent_valid[j] = true
		_pack_floats_to_v4(x, base, ent_feat_cnt, ent_tok_v4, 0)
		var h_tok: Array[Vector4] = ent_tok_v4
		for phi_layer: PackedLinear in _ent_phi:
			h_tok = _run_linear_v4(h_tok, phi_layer)
		if valid_count == 0:
			for i in phi_blocks:
				var v: Vector4 = h_tok[i]
				sum_pool[i] = v
				max_pool[i] = v
		else:
			for i in phi_blocks:
				var v: Vector4 = h_tok[i]
				sum_pool[i] = sum_pool[i] + v
				max_pool[i] = max_pool[i].max(v)
		if attn_enabled:
			var k_v4: Array[Vector4] = _run_linear_v4(h_tok, _attn_k)
			var v_v4: Array[Vector4] = _run_linear_v4(h_tok, _attn_v)
			var e_base: int = j * _phi_dim
			for pb in phi_blocks:
				var kv: Vector4 = k_v4[pb]
				var vv: Vector4 = v_v4[pb]
				var bi: int = e_base + (pb << 2)
				if (pb << 2) < _phi_dim:
					k_all[bi] = kv.x
					v_all[bi] = vv.x
				if (pb << 2) + 1 < _phi_dim:
					k_all[bi + 1] = kv.y
					v_all[bi + 1] = vv.y
				if (pb << 2) + 2 < _phi_dim:
					k_all[bi + 2] = kv.z
					v_all[bi + 2] = vv.z
				if (pb << 2) + 3 < _phi_dim:
					k_all[bi + 3] = kv.w
					v_all[bi + 3] = vv.w
		valid_count += 1

	var pooled_v4: Array[Vector4] = _pooled_v4
	if valid_count == 0:
		var total_pooled: int = phi_blocks << 1
		for i in total_pooled:
			pooled_v4[i] = Vector4.ZERO
	elif attn_enabled:
		var attn_pool := PackedFloat32Array()
		attn_pool.resize(_phi_dim)
		attn_pool.fill(0.0)
		var scores := PackedFloat32Array()
		scores.resize(entities)
		var exps := PackedFloat32Array()
		exps.resize(entities)
		for hi in attn_heads:
			var q_base: int = hi * attn_head_dim
			var max_s: float = -1.0e30
			for j in entities:
				if not ent_valid[j]:
					scores[j] = -1.0e9
					continue
				var k_base: int = j * _phi_dim + q_base
				var dot: float = 0.0
				for d in attn_head_dim:
					dot += k_all[k_base + d] * _attn_q[q_base + d]
				var s: float = dot * attn_scale
				scores[j] = s
				if s > max_s:
					max_s = s
			var sum_exp: float = 0.0
			for j in entities:
				if not ent_valid[j]:
					exps[j] = 0.0
					continue
				var ex: float = exp(scores[j] - max_s)
				exps[j] = ex
				sum_exp += ex
			var inv_sum: float = 1.0 / sum_exp if sum_exp > 0.0 else 0.0
			for j in entities:
				if not ent_valid[j]:
					continue
				var w: float = exps[j] * inv_sum
				last_attention_weights[j] += w / float(attn_heads)
				var v_base: int = j * _phi_dim + q_base
				for d in attn_head_dim:
					attn_pool[q_base + d] += w * v_all[v_base + d]
		_pack_floats_to_v4(attn_pool, 0, _phi_dim, pooled_v4, 0)
		for i in phi_blocks:
			pooled_v4[phi_blocks + i] = max_pool[i]
	else:
		var inv: float = 1.0 / float(valid_count)
		for j in entities:
			if ent_valid[j]:
				last_attention_weights[j] = inv
		for i in phi_blocks:
			pooled_v4[i] = sum_pool[i] * inv
			pooled_v4[phi_blocks + i] = max_pool[i]
	var ent_feat_v4: Array[Vector4] = _run_linear_v4(pooled_v4, _ent_rho)

	var core_in_v4: Array[Vector4] = _core_in_v4
	var geo_ob: int = _geo_out_blocks
	for i in geo_ob:
		core_in_v4[i] = geo_feat_v4[i]
	var ent_ob: int = _ent_out_blocks
	for i in ent_ob:
		core_in_v4[geo_ob + i] = ent_feat_v4[i]
	_pack_floats_to_v4(x, _proprio_offset, proprio, core_in_v4, geo_ob + ent_ob)

	var h_blocks: int = _h_blocks
	var h_v4: Array[Vector4] = _h_v4
	if state.size() >= hidden_size:
		_pack_floats_to_v4(state, 0, hidden_size, h_v4, 0)
	else:
		for hb_zero in h_blocks:
			h_v4[hb_zero] = Vector4.ZERO

	var core_in_blocks: int = _core_in_blocks
	var w_ih_r: Array[Projection] = _gru_w_ih_r
	var w_ih_z: Array[Projection] = _gru_w_ih_z
	var w_ih_n: Array[Projection] = _gru_w_ih_n
	var w_hh_r: Array[Projection] = _gru_w_hh_r
	var w_hh_z: Array[Projection] = _gru_w_hh_z
	var w_hh_n: Array[Projection] = _gru_w_hh_n
	var b_r: Array[Vector4] = _gru_b_r
	var b_z: Array[Vector4] = _gru_b_z
	var b_ih_n: Array[Vector4] = _gru_b_ih_n
	var b_hh_n: Array[Vector4] = _gru_b_hh_n
	var gru_r: Array[Vector4] = _gru_r_v4
	var gru_z: Array[Vector4] = _gru_z_v4
	var gru_ni: Array[Vector4] = _gru_ni_v4
	var gru_nh: Array[Vector4] = _gru_nh_v4

	var b: int = 0
	var h_blocks_2: int = h_blocks - (h_blocks & 1)
	while b < h_blocks_2:
		var ih0: int = b * core_in_blocks
		var ih1: int = ih0 + core_in_blocks
		var r0: Vector4 = b_r[b]
		var z0: Vector4 = b_z[b]
		var ni0: Vector4 = b_ih_n[b]
		var r1: Vector4 = b_r[b + 1]
		var z1: Vector4 = b_z[b + 1]
		var ni1: Vector4 = b_ih_n[b + 1]
		for ib in core_in_blocks:
			var v: Vector4 = core_in_v4[ib]
			var k0: int = ih0 + ib
			var k1: int = ih1 + ib
			r0 += w_ih_r[k0] * v
			z0 += w_ih_z[k0] * v
			ni0 += w_ih_n[k0] * v
			r1 += w_ih_r[k1] * v
			z1 += w_ih_z[k1] * v
			ni1 += w_ih_n[k1] * v
		var hh0: int = b * h_blocks
		var hh1: int = hh0 + h_blocks
		var nh0: Vector4 = b_hh_n[b]
		var nh1: Vector4 = b_hh_n[b + 1]
		for hb in h_blocks:
			var hv: Vector4 = h_v4[hb]
			var k0: int = hh0 + hb
			var k1: int = hh1 + hb
			r0 += w_hh_r[k0] * hv
			z0 += w_hh_z[k0] * hv
			nh0 += w_hh_n[k0] * hv
			r1 += w_hh_r[k1] * hv
			z1 += w_hh_z[k1] * hv
			nh1 += w_hh_n[k1] * hv
		gru_r[b] = r0
		gru_z[b] = z0
		gru_ni[b] = ni0
		gru_nh[b] = nh0
		gru_r[b + 1] = r1
		gru_z[b + 1] = z1
		gru_ni[b + 1] = ni1
		gru_nh[b + 1] = nh1
		b += 2
	if b < h_blocks:
		var ih0: int = b * core_in_blocks
		var r0: Vector4 = b_r[b]
		var z0: Vector4 = b_z[b]
		var ni0: Vector4 = b_ih_n[b]
		for ib in core_in_blocks:
			var v: Vector4 = core_in_v4[ib]
			var k0: int = ih0 + ib
			r0 += w_ih_r[k0] * v
			z0 += w_ih_z[k0] * v
			ni0 += w_ih_n[k0] * v
		var hh0: int = b * h_blocks
		var nh0: Vector4 = b_hh_n[b]
		for hb in h_blocks:
			var hv: Vector4 = h_v4[hb]
			var k0: int = hh0 + hb
			r0 += w_hh_r[k0] * hv
			z0 += w_hh_z[k0] * hv
			nh0 += w_hh_n[k0] * hv
		gru_r[b] = r0
		gru_z[b] = z0
		gru_ni[b] = ni0
		gru_nh[b] = nh0

	var h_next := PackedFloat32Array()
	h_next.resize(hidden_size)
	var h_next_v4: Array[Vector4] = _h_next_v4
	var full_h: int = hidden_size >> 2
	for i_b in full_h:
		var ar: Vector4 = gru_r[i_b]
		var az: Vector4 = gru_z[i_b]
		var ani: Vector4 = gru_ni[i_b]
		var anh: Vector4 = gru_nh[i_b]
		var hv: Vector4 = h_v4[i_b]
		var gr0: float = 1.0 / (1.0 + exp(-ar.x))
		var gr1: float = 1.0 / (1.0 + exp(-ar.y))
		var gr2: float = 1.0 / (1.0 + exp(-ar.z))
		var gr3: float = 1.0 / (1.0 + exp(-ar.w))
		var gz0: float = 1.0 / (1.0 + exp(-az.x))
		var gz1: float = 1.0 / (1.0 + exp(-az.y))
		var gz2: float = 1.0 / (1.0 + exp(-az.z))
		var gz3: float = 1.0 / (1.0 + exp(-az.w))
		var gn0: float = tanh(ani.x + gr0 * anh.x)
		var gn1: float = tanh(ani.y + gr1 * anh.y)
		var gn2: float = tanh(ani.z + gr2 * anh.z)
		var gn3: float = tanh(ani.w + gr3 * anh.w)
		var hn0: float = (1.0 - gz0) * gn0 + gz0 * hv.x
		var hn1: float = (1.0 - gz1) * gn1 + gz1 * hv.y
		var hn2: float = (1.0 - gz2) * gn2 + gz2 * hv.z
		var hn3: float = (1.0 - gz3) * gn3 + gz3 * hv.w
		var base_i: int = i_b << 2
		h_next[base_i] = hn0
		h_next[base_i + 1] = hn1
		h_next[base_i + 2] = hn2
		h_next[base_i + 3] = hn3
		h_next_v4[i_b] = Vector4(hn0, hn1, hn2, hn3)
	if full_h < h_blocks:
		var ar: Vector4 = gru_r[full_h]
		var az: Vector4 = gru_z[full_h]
		var ani: Vector4 = gru_ni[full_h]
		var anh: Vector4 = gru_nh[full_h]
		var hv: Vector4 = h_v4[full_h]
		var rem_h: int = hidden_size & 3
		var base_i: int = full_h << 2
		var gr0: float = 1.0 / (1.0 + exp(-ar.x))
		var gz0: float = 1.0 / (1.0 + exp(-az.x))
		var hn0: float = (1.0 - gz0) * tanh(ani.x + gr0 * anh.x) + gz0 * hv.x
		h_next[base_i] = hn0
		var hn1: float = 0.0
		var hn2: float = 0.0
		if rem_h > 1:
			var gr1: float = 1.0 / (1.0 + exp(-ar.y))
			var gz1: float = 1.0 / (1.0 + exp(-az.y))
			hn1 = (1.0 - gz1) * tanh(ani.y + gr1 * anh.y) + gz1 * hv.y
			h_next[base_i + 1] = hn1
		if rem_h > 2:
			var gr2: float = 1.0 / (1.0 + exp(-ar.z))
			var gz2: float = 1.0 / (1.0 + exp(-az.z))
			hn2 = (1.0 - gz2) * tanh(ani.z + gr2 * anh.z) + gz2 * hv.z
			h_next[base_i + 2] = hn2
		h_next_v4[full_h] = Vector4(hn0, hn1, hn2, 0.0)

	var next_state: PackedFloat32Array = h_next
	var act_v4: Array[Vector4] = h_next_v4
	if plastic_enabled:
		var d: int = plastic_dim
		var x_v4: Array[Vector4] = _run_linear_v4(h_next_v4, _plastic_in_proj)
		var px: PackedFloat32Array = _plastic_x
		var full_d: int = d >> 2
		for db in full_d:
			var xv: Vector4 = x_v4[db]
			var bi: int = db << 2
			px[bi] = xv.x
			px[bi + 1] = xv.y
			px[bi + 2] = xv.z
			px[bi + 3] = xv.w
		var rem_d: int = d & 3
		if rem_d > 0:
			var xv: Vector4 = x_v4[full_d]
			var bi: int = full_d << 2
			px[bi] = xv.x
			if rem_d > 1:
				px[bi + 1] = xv.y
			if rem_d > 2:
				px[bi + 2] = xv.z

		var has_hebb: bool = state.size() >= hidden_size + plastic_h_size
		var bw: PackedFloat32Array = _plastic_base_w
		var bb: PackedFloat32Array = _plastic_base_b
		var al: PackedFloat32Array = _plastic_alpha
		var py: PackedFloat32Array = _plastic_y
		for i in d:
			var row_base: int = i * d
			var st_base: int = hidden_size + row_base
			var acc: float = bb[i]
			if has_hebb:
				for j in d:
					var idx: int = row_base + j
					acc += (bw[idx] + al[idx] * state[st_base + j]) * px[j]
			else:
				for j in d:
					acc += bw[row_base + j] * px[j]
			py[i] = tanh(acc)

		var py_v4: Array[Vector4] = _plastic_y_v4
		for db in full_d:
			var bi: int = db << 2
			py_v4[db] = Vector4(py[bi], py[bi + 1], py[bi + 2], py[bi + 3])
		if rem_d > 0:
			var bi: int = full_d << 2
			py_v4[full_d] = Vector4(
				py[bi],
				py[bi + 1] if rem_d > 1 else 0.0,
				py[bi + 2] if rem_d > 2 else 0.0,
				0.0
			)

		var mod_w: PackedFloat32Array = _plastic_mod_w
		var mod_dot: float = _plastic_mod_b
		for i in hidden_size:
			mod_dot += mod_w[i] * h_next[i]
		var adr: float = clampf(float(obs[plastic_adr_index]), 0.0, 1.0) if plastic_adr_index >= 0 and plastic_adr_index < obs.size() else 0.0
		mod_dot += mod_w[hidden_size] * adr
		var m: float = plastic_mod_scale * tanh(mod_dot)

		var eta: float = plastic_eta
		var h_max: float = plastic_h_max
		var neg_h_max: float = -h_max
		next_state = PackedFloat32Array()
		next_state.resize(hidden_size + plastic_h_size)
		for i in hidden_size:
			next_state[i] = h_next[i]
		for i in d:
			var yi_m: float = m * py[i]
			var st_base: int = hidden_size + i * d
			if has_hebb:
				for j in d:
					next_state[st_base + j] = clampf(eta * state[st_base + j] + yi_m * px[j], neg_h_max, h_max)
			else:
				for j in d:
					next_state[st_base + j] = clampf(yi_m * px[j], neg_h_max, h_max)

		var delta_v4: Array[Vector4] = _run_linear_v4(py_v4, _plastic_out_proj)
		var h_out_v4: Array[Vector4] = _plastic_h_out_v4
		for hb in h_blocks:
			h_out_v4[hb] = h_next_v4[hb] + delta_v4[hb]
		act_v4 = h_out_v4

	var act_dim: int = hidden_size
	for a_layer: PackedLinear in _actor_layers:
		act_v4 = _run_linear_v4(act_v4, a_layer)
		act_dim = a_layer.out_dim

	return {"action": _unpack_clamped_action(act_v4, act_dim), "state": next_state}


func step_native(obs: Array, state: PackedFloat32Array) -> Dictionary:
	var expected_state: int = hidden_size + (plastic_h_size if plastic_enabled else 0)
	var out: PackedFloat32Array = native.step(PackedFloat64Array(obs), state)
	if out.size() < action_size + expected_state:
		return {}
	last_attention_weights = native.get_last_attention()
	var action: Array = []
	action.resize(action_size)
	for i: int in action_size:
		action[i] = float(out[i])
	return {"action": action, "state": out.slice(action_size)}


func act(obs: Array) -> Array:
	return step(obs, initial_state())["action"]
