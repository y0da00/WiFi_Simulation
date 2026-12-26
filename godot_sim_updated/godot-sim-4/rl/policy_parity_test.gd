extends SceneTree

const MlpPolicy = preload("res://rl/mlp_policy.gd")


func parse_args() -> Dictionary:
	var result := {}
	for a in OS.get_cmdline_args() + OS.get_cmdline_user_args():
		if not a.begins_with("--"):
			continue
		var kv := a.trim_prefix("--").split("=", true, 1)
		result[kv[0]] = kv[1] if kv.size() > 1 else ""
	return result


func _pack_state(st: PackedFloat32Array) -> Array:
	var arr := []
	arr.resize(st.size())
	for i in st.size():
		arr[i] = float(st[i])
	return arr


func _initialize() -> void:
	var args := parse_args()
	var policy_path := str(args.get("policy", ""))
	var cases_path := str(args.get("cases", ""))
	var out_path := str(args.get("out", ""))
	if policy_path == "" or cases_path == "" or out_path == "":
		push_error("policy_parity_test requires --policy=PATH --cases=PATH --out=PATH")
		quit(1)
		return
	var policy := MlpPolicy.new()
	if not policy.load_file(policy_path):
		push_error("Failed to load policy: %s" % policy.error)
		quit(1)
		return
	if not FileAccess.file_exists(cases_path):
		push_error("Cases file not found: %s" % cases_path)
		quit(1)
		return
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(cases_path))
	if not parsed is Dictionary or not parsed.has("cases"):
		push_error("Invalid cases JSON in %s" % cases_path)
		quit(1)
		return
	var out_cases := []
	for c in parsed["cases"]:
		var st_nat: PackedFloat32Array = policy.initial_state()
		var st_gd: PackedFloat32Array = policy.initial_state()
		var nat_actions := []
		var nat_attns := []
		var gd_actions := []
		var gd_attns := []
		for step_obs in c["steps"]:
			var res_n: Dictionary = policy.step(step_obs, st_nat)
			st_nat = res_n["state"]
			nat_actions.append(res_n["action"])
			nat_attns.append(_pack_state(policy.get_last_attention_weights()))
			var res_g: Dictionary = policy.step_gdscript(step_obs, st_gd)
			st_gd = res_g["state"]
			gd_actions.append(res_g["action"])
			gd_attns.append(_pack_state(policy.get_last_attention_weights()))
		out_cases.append({
			"actions": nat_actions,
			"final_state": _pack_state(st_nat),
			"attentions": nat_attns,
			"gd_actions": gd_actions,
			"gd_final_state": _pack_state(st_gd),
			"gd_attentions": gd_attns,
		})
	var file := FileAccess.open(out_path, FileAccess.WRITE)
	if file == null:
		push_error("Could not write output file %s" % out_path)
		quit(1)
		return
	file.store_string(JSON.stringify({
		"using_native": policy.uses_native(),
		"has_plasticity": policy.has_plasticity(),
		"has_attention": policy.has_attention(),
		"cases": out_cases,
	}))
	file.close()
	quit(0)
