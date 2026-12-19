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
		var state: PackedFloat32Array = policy.initial_state()
		var actions := []
		for step_obs in c["steps"]:
			var res: Dictionary = policy.step(step_obs, state)
			state = res["state"]
			actions.append(res["action"])
		var final_state := []
		final_state.resize(state.size())
		for si in state.size():
			final_state[si] = float(state[si])
		out_cases.append({"actions": actions, "final_state": final_state})
	var file := FileAccess.open(out_path, FileAccess.WRITE)
	if file == null:
		push_error("Could not write output file %s" % out_path)
		quit(1)
		return
	file.store_string(JSON.stringify({"cases": out_cases}))
	file.close()
	quit(0)
