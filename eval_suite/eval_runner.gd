extends SceneTree

const SLASH = "/"
const RES_ROOT = "res:" + SLASH + SLASH
const WORLD_SCENE = RES_ROOT + "rl/rl_building.tscn"
const POLICY_SCRIPT = RES_ROOT + "rl/mlp_policy.gd"
const MODEL_PATH = "/home/anton/Projects/WiFi_Simulation_exp/trained_exp_r3_2h.json"
const SCENARIOS = ["baseline", "blocked_exit", "blocked_exit_signs", "office_fire"]
const BUILDINGS = ["1098", "2143", "6602"]
const TIME_LIMIT_S = 90.0
const KNOWLEDGE_SPLIT = [0.14, 0.85, 0.01]
const SIM_SPEED = 100.0
const SIGN_SPACING = 4.5
const SIGN_MAX = 8
const SIGN_BIN = 1.0
const SIGN_FLOW_MIN = 3
const SIGN_MIN_FROM_BLOCKED = 2.0
const SIGN_TRACE_HOPS = 120
const SIGN_GROUND_SAMPLES = 24
const PRIMARY_SAMPLES = 48
const FIRE_MIN_AGENT_GAP = 3.0
const SAMPLE_EVERY = 15


class TimedPolicy extends RefCounted:
	var inner
	var obs_size := 0
	var hidden_size := 0
	var source := ""
	var layers := []
	var native_calls := 0
	var native_usec := 0
	var fallback_calls := 0
	var min_usec := 1 << 40
	var max_usec := 0

	func _init(p) -> void:
		inner = p
		obs_size = p.obs_size
		hidden_size = p.hidden_size
		source = p.source

	func is_recurrent() -> bool:
		return inner.is_recurrent()

	func has_plasticity() -> bool:
		return inner.has_plasticity()

	func has_attention() -> bool:
		return inner.has_attention()

	func uses_native() -> bool:
		return inner.uses_native()

	func initial_state() -> PackedFloat32Array:
		return inner.initial_state()

	func get_last_attention_weights() -> PackedFloat32Array:
		return inner.get_last_attention_weights()

	func step(obs: Array, state: PackedFloat32Array) -> Dictionary:
		if inner.uses_native() and inner.is_recurrent():
			var t0 := Time.get_ticks_usec()
			var res: Dictionary = inner.step_native(obs, state)
			var dt := Time.get_ticks_usec() - t0
			if not res.is_empty():
				native_calls += 1
				native_usec += dt
				min_usec = mini(min_usec, dt)
				max_usec = maxi(max_usec, dt)
				return res
		fallback_calls += 1
		return inner.step(obs, state)

	func act(obs: Array) -> Array:
		return step(obs, initial_state())["action"]


var opts := {}
var world
var timed: TimedPolicy
var sign_seen := {}
var smoke_hit := {}
var fire_peak := 0
var smoke_peak := 0
var pinned_peak := 0
var crowd_pressure_events := 0
var crowd_pairs := {}


func _init() -> void:
	call_deferred("run")


func fail(msg: String) -> void:
	push_error("EVAL FAIL: " + msg)
	printerr("EVAL FAIL: " + msg)
	quit(2)


func parse_opts() -> Dictionary:
	var out := {"building": "1098", "scenario": "baseline", "seed": "101", "agents": "16", "out": "", "time_limit": str(TIME_LIMIT_S), "model": MODEL_PATH}
	var raw: PackedStringArray = OS.get_cmdline_user_args()
	var i := 0
	while i < raw.size():
		var a: String = raw[i]
		if a.begins_with("--"):
			var body := a.trim_prefix("--")
			if body.contains("="):
				var kv := body.split("=", true, 1)
				out[kv[0]] = kv[1]
			elif i + 1 < raw.size() and not raw[i + 1].begins_with("--"):
				out[body] = raw[i + 1]
				i += 1
			else:
				out[body] = ""
		i += 1
	return out


func run() -> void:
	opts = parse_opts()
	var building: String = str(opts["building"])
	var scenario: String = str(opts["scenario"])
	var seed_v := int(opts["seed"])
	var n_agents := clampi(int(opts["agents"]), 1, 64)
	var out_path: String = str(opts["out"])
	var limit_s := maxf(float(opts["time_limit"]), 5.0)
	var building_res := resolve_building_path(building)
	if building_res == "":
		fail("unknown building %s" % building)
		return
	if not scenario in SCENARIOS:
		fail("unknown scenario %s" % scenario)
		return
	if out_path == "":
		fail("missing --out path")
		return

	var policy_script: GDScript = load(POLICY_SCRIPT)
	if policy_script == null:
		fail("cannot load %s" % POLICY_SCRIPT)
		return
	var base_policy = policy_script.new()
	if not base_policy.load_file(MODEL_PATH):
		fail("model failed to load: %s" % base_policy.error)
		return
	if not base_policy.uses_native():
		fail("uses_native is false: native C++ GDExtension EvacPolicyNative not active")
		return
	if base_policy.obs_size != 274:
		fail("model obs_size %d != 274" % base_policy.obs_size)
		return
	timed = TimedPolicy.new(base_policy)

	var scene: PackedScene = load(WORLD_SCENE)
	world = scene.instantiate()
	root.add_child(world)
	await process_frame
	paused = false
	world.sim_link = RefCounted.new()
	for c in world.controllers.duplicate():
		world.remove_agent(c)
	world.floor_members = {}
	world.stair_agents = []
	world.rng.seed = seed_v
	world.building_pool = [building_res]
	world.rotate_mode = "0"
	world.mirror_mode = "0"
	world.block_exits = false
	world.random_agents = false
	world.spawn_floor_list = []
	var problem: String = world.build_world(false)
	if problem != "":
		fail("build_world failed: %s" % problem)
		return
	world.error = ""
	world.set_speed(SIM_SPEED)
	world.policy = timed
	world.driver = 0
	world.produced_obs_size = -1
	world.set_memory_loss(false, 0.35)
	world.set_knowledge_split(KNOWLEDGE_SPLIT[0], KNOWLEDGE_SPLIT[1], KNOWLEDGE_SPLIT[2])
	world.set_blocked_exits([])
	world.apply_user_objects([])
	world.clear_fire()
	world.rng.seed = seed_v

	var nav = world.nav
	var usable: Array = nav.usable_floors()
	if usable.is_empty():
		fail("no usable floors")
		return
	var counts := {}
	for k in usable.size():
		var fi: int = usable[k]
		counts[fi] = n_agents / usable.size() + (1 if k < n_agents % usable.size() else 0)

	world.drill = true
	world.set_time_limit(limit_s)
	var spawn_res: Dictionary = world.spawn_per_floor(counts, true)
	if not spawn_res.get("ok", false) or int(spawn_res.get("spawned", 0)) <= 0:
		fail("spawn failed: %s" % str(spawn_res))
		return

	var scen_rng := RandomNumberGenerator.new()
	scen_rng.seed = hash("%d-%s-scenario" % [seed_v, building])
	var g = nav.floors[nav.ground]
	var scen_info := {"blocked_exit_applied": false, "blocked_exit_indices": [], "primary_exit_index": -1,
		"primary_exit_scores": [], "ground_exit_count": g.all_exits.size(), "exit_signs_placed": 0,
		"exit_sign_positions": [], "fire_ignitions": []}
	if scenario == "blocked_exit" or scenario == "blocked_exit_signs":
		var prim: Dictionary = choose_primary_exit(counts)
		scen_info["primary_exit_index"] = prim["index"]
		scen_info["primary_exit_scores"] = prim["scores"]
		scen_info["exit_components"] = prim["components"]
		scen_info["blockable_exits"] = prim["blockable"]
		scen_info["not_applicable_reason"] = prim["reason"]
		if int(prim["index"]) >= 0:
			var bres: Dictionary = world.set_blocked_exits([int(prim["index"])])
			scen_info["blocked_exit_indices"] = bres.get("blocked", [])
			scen_info["blocked_exit_applied"] = not (bres.get("blocked", []) as Array).is_empty()
		if scenario == "blocked_exit_signs":
			var signs: Array = plan_signs(int(prim["index"]), scen_rng, counts)
			world.apply_user_objects(signs)
			scen_info["exit_signs_placed"] = world.exit_signs.size()
			var sp := []
			for sg in world.exit_signs:
				sp.append([r3(sg.pos.x), r3(sg.pos.y), r3(sg.dir.x), r3(sg.dir.y), int(sg.floor)])
			scen_info["exit_sign_positions"] = sp
	elif scenario == "office_fire":
		var ign := []
		var f_ign: int = usable[0]
		var p0 = pick_fire_spot(f_ign, scen_rng)
		if p0 != null and world.fire_grid.ignite(f_ign, p0, 1.4):
			ign.append([f_ign, r3(p0.x), r3(p0.y), 1.4])
		if usable.size() >= 2:
			var f_top: int = usable[-1]
			var p1 = pick_fire_spot(f_top, scen_rng)
			if p1 != null and world.fire_grid.ignite(f_top, p1, 1.2):
				ign.append([f_top, r3(p1.x), r3(p1.y), 1.2])
		scen_info["fire_ignitions"] = ign
		if ign.is_empty():
			fail("fire ignition failed")
			return

	world.crush_incidents = 0
	world.escape_timer = 0.0
	world.escape_time_expired = false
	world.drill_force_new = true
	world.ensure_drill_live()

	var spawned_by_floor := {}
	var knowledge_counts := {"familiar": 0, "partial": 0, "unfamiliar": 0}
	for c in world.controllers:
		var key := str(c.start_floor)
		spawned_by_floor[key] = int(spawned_by_floor.get(key, 0)) + 1
		knowledge_counts[c.knowledge_name()] = int(knowledge_counts.get(c.knowledge_name(), 0)) + 1

	var frames := 0
	var max_frames := int((limit_s + 20.0) * 60.0)
	var wall0 := Time.get_ticks_msec()
	while not world.drill_complete and frames < max_frames:
		await physics_frame
		frames += 1
		if frames % SAMPLE_EVERY == 0:
			sample_state()
	var wall_ms := Time.get_ticks_msec() - wall0
	if not world.drill_complete:
		fail("episode did not complete within %d frames" % max_frames)
		return

	var record := build_record(building, scenario, seed_v, counts, spawned_by_floor, knowledge_counts, scen_info, frames, wall_ms, limit_s)
	if timed.fallback_calls > 0 or timed.native_calls == 0:
		record["uses_native"] = false
	DirAccess.make_dir_recursive_absolute(out_path.get_base_dir())
	var fh := FileAccess.open(out_path, FileAccess.WRITE)
	if fh == null:
		fail("cannot write %s" % out_path)
		return
	fh.store_string(JSON.stringify(record, "  ") + "\n")
	fh.close()
	print("EVAL_RESULT building=%s scenario=%s seed=%d native=%s escaped=%d/%d p50=%s p90=%s stumbles=%d crush=%d infer_ms=%.4f steps=%d wall_ms=%d" % [
		building, scenario, seed_v, str(record["uses_native"]), record["escaped_count"], record["num_agents"],
		str(record["evac_time_p50_s"]), str(record["evac_time_p90_s"]), record["stumble_count"], record["crush_incidents"],
		record["inference_ms_per_step"], record["total_steps"], wall_ms])
	if not record["uses_native"]:
		fail("native inference path was not used for every policy step (fallbacks=%d)" % timed.fallback_calls)
		return
	quit(0)


func r3(x: float) -> float:
	return snappedf(x, 0.001)


func population_points(counts: Dictionary) -> Dictionary:
	var nav = world.nav
	var g = nav.floors[nav.ground]
	var lrng := RandomNumberGenerator.new()
	lrng.seed = 9173
	var ground_pts := []
	for i in PRIMARY_SAMPLES:
		var idx: int = nav.pick_spawn(g, INF, 0.0, lrng)
		if idx >= 0:
			ground_pts.append(nav.center(idx))
	var feet := []
	for s in nav.stairs:
		if s.dst() == nav.ground and s.lo == nav.ground:
			feet.append(s.dst_point())
	var total := 0
	for k in counts:
		total += int(counts[k])
	var w_ground := float(counts.get(nav.ground, 0)) / float(maxi(total, 1))
	return {"ground": ground_pts, "feet": feet, "w_ground": w_ground}


func mean_distance(points: Array) -> float:
	var nav = world.nav
	var g = nav.floors[nav.ground]
	var s := 0.0
	var n := 0
	for p in points:
		var d: float = nav.distance_at(g, p)
		if d < INF:
			s += d
			n += 1
	return s / float(n) if n > 0 else INF


func exit_components() -> Array:
	var nav = world.nav
	var g = nav.floors[nav.ground]
	var comps := []
	for i in g.all_exits.size():
		comps.append(nav.exit_component(g, PackedInt32Array(g.all_exit_cells[i])))
	return comps


func choose_primary_exit(counts: Dictionary) -> Dictionary:
	var nav = world.nav
	var g = nav.floors[nav.ground]
	var n: int = g.all_exits.size()
	var comps := exit_components()
	if n <= 1:
		return {"index": -1, "scores": [], "components": comps, "blockable": [], "reason": "single ground exit: sim keeps at least one exit open"}
	var group_size := {}
	for c in comps:
		group_size[c] = int(group_size.get(c, 0)) + 1
	var blockable := []
	for i in n:
		if int(comps[i]) >= 0 and int(group_size[comps[i]]) >= 2:
			blockable.append(i)
	var pts := population_points(counts)
	var scores := []
	var best := -1
	var best_score := INF
	for i in n:
		var others := []
		for j in n:
			if j != i:
				others.append(j)
		nav.apply_blocked_indices(others)
		var dg := mean_distance(pts["ground"])
		var df := mean_distance(pts["feet"]) if not (pts["feet"] as Array).is_empty() else dg
		var wg: float = pts["w_ground"]
		var score := wg * dg + (1.0 - wg) * df
		scores.append(r3(score) if score < INF else -1.0)
		if i in blockable and score < best_score:
			best_score = score
			best = i
	nav.apply_blocked_indices([])
	var reason := ""
	if best < 0:
		reason = "no blockable exit: no other exit shares a connected component with any exit, blocking would seal the building"
	return {"index": best, "scores": scores, "components": comps, "blockable": blockable, "reason": reason}


func plan_signs(blocked_idx: int, lrng: RandomNumberGenerator, counts: Dictionary) -> Array:
	var nav = world.nav
	var gi: int = nav.ground
	var g = nav.floors[gi]
	var bp: Vector2 = g.all_exits[blocked_idx] if blocked_idx >= 0 else Vector2.INF
	var feet := []
	for s in nav.stairs:
		if s.dst() == gi and s.lo == gi:
			feet.append(s.dst_point())
	var total := 0
	for k in counts:
		total += int(counts[k])
	var wg := maxf(float(counts.get(gi, 0)) / float(maxi(total, 1)), 0.05)
	var foot_weight := 1
	if not feet.is_empty():
		foot_weight = maxi(1, roundi(float(SIGN_GROUND_SAMPLES) * (1.0 - wg) / (wg * float(feet.size()))))
	var starts := []
	for fp in feet:
		starts.append([fp, foot_weight])
	for i in SIGN_GROUND_SAMPLES:
		var idx: int = nav.pick_spawn(g, INF, 0.0, lrng)
		if idx >= 0:
			starts.append([nav.center(idx), 1])
	var flow := {}
	var rep := {}
	for st in starts:
		var p: Vector2 = st[0]
		var w: int = st[1]
		var seen := {}
		for hop in SIGN_TRACE_HOPS:
			if bp.is_finite() and p.distance_to(bp) < SIGN_MIN_FROM_BLOCKED:
				break
			var key := Vector2i(floori(p.x / SIGN_BIN), floori(p.y / SIGN_BIN))
			if not seen.has(key):
				seen[key] = true
				flow[key] = int(flow.get(key, 0)) + w
				if not rep.has(key):
					rep[key] = p
			var nxt: Vector2 = nav.nominal_waypoint(gi, p, null, 8)
			if nxt.distance_to(p) < 0.05:
				break
			p = nxt
	var bins := []
	for key in flow:
		if int(flow[key]) >= SIGN_FLOW_MIN:
			bins.append([int(flow[key]), key])
	bins.sort_custom(func(a, b): return a[0] > b[0] or (a[0] == b[0] and (a[1].x < b[1].x or (a[1].x == b[1].x and a[1].y < b[1].y))))
	var chosen := []
	for entry in bins:
		if chosen.size() >= SIGN_MAX:
			break
		var c: Vector2 = rep[entry[1]]
		var cell: int = nav.cell_at(c)
		if cell < 0 or not g.walkable(cell):
			var near: int = nav.nearest_walkable(g, c)
			if near < 0:
				continue
			c = nav.center(near)
		if bp.is_finite() and c.distance_to(bp) < SIGN_MIN_FROM_BLOCKED:
			continue
		var ok := true
		for q in chosen:
			if q.distance_to(c) < SIGN_SPACING:
				ok = false
				break
		if ok:
			chosen.append(c)
	var objs := []
	var k := 1
	for c in chosen:
		objs.append({"id": "eval_sign_%d" % k, "kind": "exit_sign", "size": world.EXIT_SIGN_SIZE,
			"pos": Vector3(c.x, g.y + world.EXIT_SIGN_MOUNT, c.y), "rot": 0.0, "dir": Vector2.ZERO})
		k += 1
	return objs


func pick_fire_spot(fi: int, lrng: RandomNumberGenerator):
	var nav = world.nav
	var f = nav.floors[fi]
	var best = null
	var best_gap := -1.0
	for attempt in 32:
		var idx: int = nav.pick_spawn(f, INF, 0.0, lrng)
		if idx < 0:
			continue
		var p: Vector2 = nav.center(idx)
		var gap := INF
		for c in world.agents_on_floor(fi):
			gap = minf(gap, c.agent.plane_position().distance_to(p))
		if gap >= FIRE_MIN_AGENT_GAP:
			return p
		if gap > best_gap:
			best_gap = gap
			best = p
	return best


func sample_state() -> void:
	var fc: Dictionary = world.fire_grid.counts()
	fire_peak = maxi(fire_peak, int(fc.get("fire", 0)))
	smoke_peak = maxi(smoke_peak, int(fc.get("smoke", 0)))
	var pinned_now := 0
	var reach := 0.0
	var pairs := {}
	for c in world.controllers:
		if c.retired or c.dormant:
			continue
		var pos: Vector2 = c.agent.plane_position()
		if c.agent.fallen and c.agent.pinned:
			pinned_now += 1
		if not sign_seen.has(c.slot) and not world.exit_signs.is_empty():
			if c.visible_exit_sign(pos).visible:
				sign_seen[c.slot] = true
		if world.fire_grid.smoke_at(c.floor_index, pos) > 0.15:
			smoke_hit[c.slot] = true
		if c.agent.agent_contacts >= 3:
			if not crowd_pairs.has(c.slot):
				crowd_pressure_events += 1
			pairs[c.slot] = true
	crowd_pairs = pairs
	pinned_peak = maxi(pinned_peak, pinned_now)


func percentile(sorted_vals: Array, q: float):
	if sorted_vals.is_empty():
		return null
	var pos := (sorted_vals.size() - 1) * q
	var lo := int(floor(pos))
	var hi := int(ceil(pos))
	var frac := pos - float(lo)
	return r3(float(sorted_vals[lo]) + (float(sorted_vals[hi]) - float(sorted_vals[lo])) * frac)


func build_record(building: String, scenario: String, seed_v: int, counts: Dictionary, spawned_by_floor: Dictionary,
		knowledge_counts: Dictionary, scen_info: Dictionary, frames: int, wall_ms: int, limit_s: float) -> Dictionary:
	var nav = world.nav
	var g = nav.floors[nav.ground]
	var times := []
	var stumbles := 0
	var escaped := 0
	var results := {}
	var escaped_by_floor := {}
	var exit_usage := {}
	var discovered := 0
	var agent_crush := 0
	var stuck := []
	for c in world.controllers:
		stumbles += int(c.stumbles)
		agent_crush += int(c.agent.crush_incidents)
		var res: String = c.last_result if c.retired else "running"
		results[res] = int(results.get(res, 0)) + 1
		if not c.discovered_blocked.is_empty():
			discovered += 1
		if c.retired and c.last_result == "exit":
			escaped += 1
			times.append(float(c.drill_exit_time))
			var key := str(c.start_floor)
			escaped_by_floor[key] = int(escaped_by_floor.get(key, 0)) + 1
			var pos: Vector2 = c.agent.plane_position()
			var cell_idx: int = nav.cell_at(pos)
			var best := -1
			for i in g.all_exits.size():
				if cell_idx in g.all_exit_cells[i]:
					best = i
					break
			if best < 0:
				var best_d := INF
				for i in g.all_exits.size():
					var d: float = pos.distance_to(g.all_exits[i])
					if d < best_d:
						best_d = d
						best = i
			exit_usage[str(best)] = int(exit_usage.get(str(best), 0)) + 1
		else:
			var gp: Vector3 = c.agent.global_position
			stuck.append({"slot": c.slot, "result": res, "start_floor": c.start_floor, "end_floor": c.floor_index,
				"x": r3(gp.x), "z": r3(gp.z), "knowledge": c.knowledge_name(), "saw_sign": sign_seen.has(c.slot),
				"discovered_blockage": not c.discovered_blocked.is_empty(), "stumbles": int(c.stumbles)})
	times.sort()
	var total: int = world.controllers.size()
	var mean_t = null
	if not times.is_empty():
		var s := 0.0
		for t in times:
			s += t
		mean_t = r3(s / float(times.size()))
	var per_floor := {}
	var keys := spawned_by_floor.keys()
	keys.sort()
	for key in keys:
		var sp := int(spawned_by_floor[key])
		var es := int(escaped_by_floor.get(key, 0))
		per_floor[key] = {"spawned": sp, "escaped": es, "escape_rate_pct": r3(100.0 * es / sp) if sp > 0 else 0.0}
	var calls := timed.native_calls
	var infer_ms := (float(timed.native_usec) / 1000.0 / float(calls)) if calls > 0 else 0.0
	return {
		"building": building,
		"scenario": scenario,
		"seed": seed_v,
		"uses_native": timed.uses_native() and timed.fallback_calls == 0 and calls > 0,
		"num_agents": total,
		"escaped_count": escaped,
		"escape_rate_pct": r3(100.0 * escaped / total) if total > 0 else 0.0,
		"evac_time_p50_s": percentile(times, 0.5),
		"evac_time_p90_s": percentile(times, 0.9),
		"evac_time_mean_s": mean_t,
		"episode_duration_s": r3(world.drill_time),
		"stumble_count": stumbles,
		"crush_incidents": int(world.crush_incidents),
		"per_floor_clearance": per_floor,
		"inference_ms_per_step": snappedf(infer_ms, 0.0001),
		"total_steps": frames,
		"inference_calls": calls,
		"inference_fallback_calls": timed.fallback_calls,
		"inference_min_ms": snappedf(float(timed.min_usec) / 1000.0, 0.0001) if calls > 0 else null,
		"inference_max_ms": snappedf(float(timed.max_usec) / 1000.0, 0.0001) if calls > 0 else null,
		"outcomes": results,
		"fire_casualties": int(results.get("fire", 0)),
		"agent_crush_incidents_sum": agent_crush,
		"pinned_agents_peak": pinned_peak,
		"crowd_pressure_events": crowd_pressure_events,
		"agents_discovered_blockage": discovered,
		"agents_saw_exit_sign": sign_seen.size(),
		"agents_exposed_to_smoke": smoke_hit.size(),
		"fire_cells_peak": fire_peak,
		"smoke_cells_peak": smoke_peak,
		"exit_usage": exit_usage,
		"non_escaped_agents": stuck,
		"knowledge_counts": knowledge_counts,
		"spawn_counts_by_floor": spawned_by_floor,
		"scenario_details": scen_info,
		"config": {
			"model_path": MODEL_PATH,
			"policy_obs_size": timed.obs_size,
			"policy_has_plasticity": timed.has_plasticity(),
			"policy_has_attention": timed.has_attention(),
			"building_path": world.building_path,
			"floors": nav.floors.size(),
			"usable_floors": nav.usable_floors(),
			"multifloor": nav.multifloor,
			"time_limit_s": limit_s,
			"physics_hz": 60,
			"physics_dt_s": r3(Engine.time_scale / float(Engine.physics_ticks_per_second)),
			"action_repeat": world.action_repeat,
			"knowledge_weights_familiar_partial_unfamiliar": world.knowledge_weights,
			"drill_mode": world.drill,
			"memory_loss": world.memory_loss_enabled,
			"wall_time_ms": wall_ms,
			"godot_version": Engine.get_version_info()["string"],
		},
	}


func resolve_building_path(building: String) -> String:
	var b := building.strip_edges()
	if b == "":
		return ""
	var cands := []
	if b.begins_with(RES_ROOT):
		cands.append(b)
	elif b.ends_with(".json"):
		cands.append(RES_ROOT + "buildings/" + b)
		cands.append(RES_ROOT + "buildings_bg/" + b)
	else:
		cands.append(RES_ROOT + "buildings/%s.json" % b)
		cands.append(RES_ROOT + "buildings_bg/%s.json" % b)
	for c in cands:
		if FileAccess.file_exists(c):
			return c
	return ""
