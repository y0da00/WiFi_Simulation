extends SceneTree

const MlpPolicy = preload("res://rl/mlp_policy.gd")
const SimClient = preload("res://rl/sim_client.gd")

var _ran := false


func _make_obs(valid_count: int, traits: Array) -> Array:
	var obs := []
	obs.resize(274)
	for i in 274:
		obs[i] = sin(float(i) * 0.13) * 0.35
	for e in 12:
		var base: int = 120 + e * 11
		for f in 11:
			obs[base + f] = 0.0
		if e < valid_count:
			obs[base] = 1.0
			obs[base + 1] = 0.2 * float(e + 1)
			obs[base + 2] = -0.15 * float(e)
			obs[base + 3] = 0.3
			obs[base + 6 + (e % 5)] = 1.0
	obs[269] = 0.65
	for ti in 4:
		obs[270 + ti] = float(traits[ti])
	return obs


func _process(_delta: float) -> bool:
	if _ran:
		return true
	_ran = true
	var policy_path := ""
	for a in OS.get_cmdline_args() + OS.get_cmdline_user_args():
		if a.begins_with("--policy="):
			policy_path = a.trim_prefix("--policy=")
	if policy_path == "":
		push_error("missing --policy=PATH")
		quit(1)
		return true
	var policy := MlpPolicy.new()
	if not policy.load_file(policy_path):
		push_error("load failed: %s" % policy.error)
		quit(1)
		return true
	if not policy.uses_native():
		push_error("FAIL: plastic+attention model did not use C++ native GDExtension")
		quit(1)
		return true
	if not policy.has_plasticity() or not policy.has_attention():
		push_error("FAIL: missing plasticity or attention flags")
		quit(1)
		return true
	print("PASS native C++ active: uses_native=%s has_plasticity=%s has_attention=%s obs_size=%d state_size=%d" % [
		str(policy.uses_native()), str(policy.has_plasticity()), str(policy.has_attention()), policy.obs_size, policy.initial_state().size()
	])

	var obs_valid := _make_obs(5, [1.0, 1.0, 1.0, 1.0])
	var st := policy.initial_state()
	policy.step(obs_valid, st)
	var aw: PackedFloat32Array = policy.get_last_attention_weights()
	var sum_v := 0.0
	var max_inv := 0.0
	for i in aw.size():
		if is_nan(aw[i]) or is_inf(aw[i]):
			push_error("FAIL: NaN/Inf in attention weights")
			quit(1)
			return true
		if i < 5:
			sum_v += aw[i]
		else:
			max_inv = maxf(max_inv, absf(aw[i]))
	if absf(sum_v - 1.0) > 1e-4 or max_inv > 1e-6:
		push_error("FAIL: attention weights invalid sum=%.6f max_inv=%.6f" % [sum_v, max_inv])
		quit(1)
		return true
	var obs_none := _make_obs(0, [1.0, 1.0, 1.0, 1.0])
	policy.step(obs_none, st)
	var aw_none: PackedFloat32Array = policy.get_last_attention_weights()
	var sum_none := 0.0
	for v in aw_none:
		if is_nan(v) or is_inf(v):
			push_error("FAIL: NaN/Inf on all-invalid attention")
			quit(1)
			return true
		sum_none += absf(v)
	if sum_none > 1e-6:
		push_error("FAIL: all-invalid attention sum=%.6f" % sum_none)
		quit(1)
		return true
	print("PASS attention weights valid_sum=%.6f invalid_max=%.6f all_invalid_sum=%.6f" % [sum_v, max_inv, sum_none])

	var obs_elderly := _make_obs(4, [0.65, 0.65, 0.60, 1.25])
	var obs_athletic := _make_obs(4, [1.15, 1.45, 1.45, 0.70])
	var act_eld: Array = policy.step(obs_elderly, policy.initial_state())["action"]
	var act_ath: Array = policy.step(obs_athletic, policy.initial_state())["action"]
	var trait_diff := 0.0
	for i in 3:
		trait_diff = maxf(trait_diff, absf(float(act_eld[i]) - float(act_ath[i])))
	if trait_diff <= 1e-5:
		push_error("FAIL: trait-conditioned outputs identical diff=%.6f" % trait_diff)
		quit(1)
		return true
	print("PASS trait-conditioned 274-dim outputs distinct: elderly=%s athletic=%s max_diff=%.5f" % [str(act_eld), str(act_ath), trait_diff])

	var steps := 200
	var st_nat := policy.initial_state()
	var t0 := Time.get_ticks_usec()
	for i in steps:
		st_nat = policy.step(obs_valid, st_nat)["state"]
	var nat_ms := float(Time.get_ticks_usec() - t0) / 1000.0 / float(steps)

	var st_gd := policy.initial_state()
	var t1 := Time.get_ticks_usec()
	for i in steps:
		st_gd = policy.step_gdscript(obs_valid, st_gd)["state"]
	var gd_ms := float(Time.get_ticks_usec() - t1) / 1000.0 / float(steps)
	var speedup := gd_ms / maxf(nat_ms, 1e-6)
	print("BENCHMARK 200 steps plastic+attention: C++=%.4f ms/step | GDScript=%.4f ms/step | speedup=%.2fx" % [nat_ms, gd_ms, speedup])

	var client := SimClient.new()
	root.add_child(client)
	client.setup(null)
	if client.hud == null or client.hud.btn_attention == null:
		push_error("FAIL: HUD btn_attention missing")
		quit(1)
		return true
	if client.hud.btn_attention.text != "Attention: OFF" or client.attention_enabled:
		push_error("FAIL: initial attention state unexpected: text=%s enabled=%s" % [client.hud.btn_attention.text, str(client.attention_enabled)])
		quit(1)
		return true
	client.hud.btn_attention.pressed.emit()
	if client.hud.btn_attention.text != "Attention: ON" or not client.attention_enabled:
		push_error("FAIL: HUD attention toggle did not enable attention")
		quit(1)
		return true
	client.sync_attention_visuals({
		"slot": 0,
		"origin": [1.0, 1.0, 1.0],
		"links": [
			[4.0, 1.2, 2.0, 0.55, 3],
			[0.0, 1.0, 4.5, 0.30, 1],
			[2.5, 1.0, 0.0, 0.15, 0],
		],
	})
	var visible_beams := 0
	for entry in client.attention_visuals:
		if entry.beam.visible:
			visible_beams += 1
	if visible_beams != 3:
		push_error("FAIL: expected 3 visible attention beams, got %d" % visible_beams)
		quit(1)
		return true
	print("PASS HUD Attention toggle + 3D focus beams wired (visible_beams=%d)" % visible_beams)

	var v5_path := "/home/anton/Desktop/trained_agent_v5.json"
	if FileAccess.file_exists(v5_path):
		var leg := MlpPolicy.new()
		if not leg.load_file(v5_path) or not leg.uses_native() or (leg.obs_size != 269 and leg.obs_size != 270):
			push_error("FAIL: legacy v5 policy load failed: err=%s native=%s obs=%d" % [leg.error, str(leg.uses_native()), leg.obs_size])
			quit(1)
			return true
		print("PASS legacy v5 backward compat: uses_native=%s obs_size=%d" % [str(leg.uses_native()), leg.obs_size])

	print("ALL ROUND 3 SMOKE TESTS PASSED")
	quit(0)
	return true
