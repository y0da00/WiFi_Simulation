extends Node3D

const BuildingLoader = preload("res://building_loader.gd")
const NavGrid = preload("res://rl/nav_grid.gd")
const Curriculum = preload("res://rl/curriculum.gd")
const MlpPolicy = preload("res://rl/mlp_policy.gd")
const AgentScript = preload("res://rl/rl_agent.gd")
const ControllerScript = preload("res://rl/rl_controller.gd")
const ViewerScript = preload("res://rl/rl_viewer.gd")

const MAIN_SCENE = "res://node_3d.tscn"
const DEFAULT_POLICY_NAMES = ["Desktop/trained_agent_v4.json", "Desktop/trained_agent_v3.json"]
const WALL_BOTTOM = 0.05
const WALL_TOP = 2.2
const DOOR_TOP = 2.0
const FLOOR_SLOTS = 10
const DOOR_LAYER_OFFSET = 10
const AGENT_LAYER_OFFSET = 20
const STAIR_LAYER = 30
const STAIR_VERTICAL_REACH = 1.6
const REPORT_FRAMES = 600
const DEFAULT_AGENTS = 4
const MAX_AGENTS = 64
const SPAWN_SEPARATION = 0.8
const SPAWN_ATTEMPTS = 24
const DEFAULT_EPISODE_STEPS = 400
const AGENT_COLORS = [Color(0.2, 0.75, 0.25), Color(0.25, 0.55, 0.95), Color(0.95, 0.55, 0.15), Color(0.8, 0.3, 0.85),
	Color(0.15, 0.8, 0.8), Color(0.9, 0.25, 0.3), Color(0.6, 0.6, 0.2), Color(0.5, 0.35, 0.9)]

enum Driver {POLICY, GUIDE, MANUAL}
const DRIVER_NAMES = ["trained policy", "guide (shortest path)", "manual (arrow keys)"]

var args := {}
var loader
var nav
var curriculum
var policy
var rng := RandomNumberGenerator.new()
var controllers := []
var floor_members := {}
var stair_agents := []
var multifloor_mode := -1
var training := false
var headless := false
var fixed_floor := -1
var action_repeat := 8
var episode_steps := DEFAULT_EPISODE_STEPS
var driver := Driver.GUIDE
var frame := 0
var error := ""
var viewer
var drill := false
var drill_live := false
var drill_complete := false
var drill_force_new := false
var drill_time := 0.0
var drill_collisions := 0
var drill_pairs := {}
var drill_serial := 0
var drill_report_cache := {}

@onready var sync = $Sync


func _ready() -> void:
	args = parse_args()
	drill = flag_enabled("drill")
	headless = DisplayServer.get_name() == "headless"
	training = args.has("port") and not args.has("standalone")
	action_repeat = max(int(args.get("action_repeat", str(sync.action_repeat))), 1)
	episode_steps = max(int(args.get("episode_steps", str(DEFAULT_EPISODE_STEPS))), 10)
	multifloor_mode = parse_mode(str(args.get("multifloor", "auto")).to_lower())
	if not training:
		sync.control_mode = Sync.ControlModes.HUMAN
	rng.seed = hash("%s-%d-%d" % [args.get("port", "0"), Time.get_ticks_usec(), OS.get_process_id()])
	loader = BuildingLoader.new()
	error = loader.load_file()
	if error == "":
		nav = NavGrid.new()
		nav.build(loader, multifloor_mode)
		print("Building %s, nav grid built in %d ms\n%s" % [loader.source, nav.build_msec, nav.describe()])
		if nav.usable_floors().is_empty():
			error = "No floor of %s has a reachable exit" % loader.source
	if error != "":
		push_error(error)
		if not headless:
			viewer = ViewerScript.new()
			add_child(viewer)
			viewer.show_error(self, error)
		return
	choose_floor()
	curriculum = Curriculum.new()
	curriculum.setup(nav.max_distance(), args.get("curriculum", "1" if training else "0") != "0")
	print("Curriculum %s, %d levels, multifloor %s" % [curriculum.describe(), curriculum.max_level, "on" if nav.multifloor else "off"])
	build_colliders()
	load_policy()
	var count = clamp(int(args.get("agents", str(DEFAULT_AGENTS))), 1, MAX_AGENTS)
	for i in count:
		spawn_agent(i)
	if not headless:
		viewer = ViewerScript.new()
		viewer.name = "Viewer"
		add_child(viewer)
		viewer.setup(self)


func parse_mode(value: String) -> int:
	if value == "" or value == "1" or value == "true" or value == "yes" or value == "on":
		return 1
	if value == "0" or value == "false" or value == "no" or value == "off":
		return 0
	return -1


func flag_enabled(key: String) -> bool:
	if not args.has(key):
		return false
	var value = str(args[key]).to_lower()
	return value == "" or value == "1" or value == "true" or value == "yes" or value == "on"


func parse_args() -> Dictionary:
	var result = {}
	for a in OS.get_cmdline_args() + OS.get_cmdline_user_args():
		if not a.begins_with("--"):
			continue
		var kv = a.trim_prefix("--").split("=", true, 1)
		result[kv[0]] = kv[1] if kv.size() > 1 else ""
	return result


func choose_floor() -> void:
	var wanted = int(args.get("floor", "0")) - 1
	if wanted < 0:
		return
	if wanted in nav.usable_floors():
		fixed_floor = wanted
	else:
		push_warning("Floor %d has no reachable exit, using random floors" % (wanted + 1))


func default_policy_path() -> String:
	var home = OS.get_environment("HOME")
	for name in DEFAULT_POLICY_NAMES:
		if FileAccess.file_exists(home.path_join(name)):
			return home.path_join(name)
	return home.path_join(DEFAULT_POLICY_NAMES[-1])


func load_policy() -> void:
	var path = args.get("policy", default_policy_path())
	policy = MlpPolicy.new()
	if policy.load_file(path):
		driver = Driver.POLICY
		print("Loaded viewer policy %s" % path)
	else:
		policy = null
		driver = Driver.GUIDE


func floor_slot(floor_index: int) -> int:
	return floor_index % FLOOR_SLOTS


func wall_mask(floor_index: int) -> int:
	return 1 << floor_slot(floor_index)


func door_mask(floor_index: int) -> int:
	return 1 << (DOOR_LAYER_OFFSET + floor_slot(floor_index))


func agent_mask(floor_index: int) -> int:
	return 1 << (AGENT_LAYER_OFFSET + floor_slot(floor_index))


func body_mask(floor_index: int) -> int:
	return wall_mask(floor_index) | agent_mask(floor_index)


func ray_mask(floor_index: int) -> int:
	return wall_mask(floor_index) | door_mask(floor_index) | agent_mask(floor_index)


func stair_bit() -> int:
	return 1 << STAIR_LAYER


func stair_agent_layer(stair) -> int:
	return agent_mask(stair.lo) | agent_mask(stair.hi)


func stair_body_mask(stair) -> int:
	return stair_bit() | stair_agent_layer(stair)


func stair_ray_mask(stair) -> int:
	return stair_bit() | stair_agent_layer(stair) | wall_mask(stair.lo) | door_mask(stair.lo) | wall_mask(stair.hi) | door_mask(stair.hi)


func perceivable(c) -> Array:
	var members = agents_on_floor(c.floor_index)
	if not nav.multifloor:
		return members
	var extra = []
	var far_floor = -1
	if c.stair != null:
		far_floor = c.stair.hi if c.floor_index == c.stair.lo else c.stair.lo
		extra.append_array(agents_on_floor(far_floor))
	for rider in stair_agents:
		var touches_here = rider.stair.lo == c.floor_index or rider.stair.hi == c.floor_index
		var touches_far = far_floor >= 0 and (rider.stair.lo == far_floor or rider.stair.hi == far_floor)
		if rider.floor_index != c.floor_index and (touches_here or touches_far) and not rider in extra:
			extra.append(rider)
	if extra.is_empty():
		return members
	var y = c.agent.global_position.y
	var result = members.duplicate()
	for other in extra:
		if abs(other.agent.global_position.y - y) <= STAIR_VERTICAL_REACH:
			result.append(other)
	return result


func move_agent_floor(controller, from_floor: int, to_floor: int) -> void:
	if floor_members.has(from_floor):
		floor_members[from_floor].erase(controller)
	if not floor_members.has(to_floor):
		floor_members[to_floor] = []
	floor_members[to_floor].append(controller)


func agents_on_floor(floor_index: int) -> Array:
	return floor_members.get(floor_index, [])


func convex_parts(poly: PackedVector2Array) -> Array:
	var parts = Geometry2D.decompose_polygon_in_convex(poly)
	if parts.is_empty():
		parts = [Geometry2D.convex_hull(poly)]
	return parts


func prism_shape(part: PackedVector2Array, y0: float, y1: float) -> CollisionShape3D:
	var points = PackedVector3Array()
	for p in part:
		points.append(Vector3(p.x, y0, p.y))
		points.append(Vector3(p.x, y1, p.y))
	var shape = ConvexPolygonShape3D.new()
	shape.points = points
	var holder = CollisionShape3D.new()
	holder.shape = shape
	return holder


func build_colliders() -> void:
	for f in nav.floors:
		var walls = StaticBody3D.new()
		walls.name = "Walls%d" % (f.index + 1)
		walls.collision_layer = wall_mask(f.index)
		walls.collision_mask = 0
		for poly in f.physics_blockers:
			for part in convex_parts(poly):
				if part.size() >= 3:
					walls.add_child(prism_shape(part, f.y + WALL_BOTTOM, f.y + WALL_TOP))
		add_child(walls)
		var doors = StaticBody3D.new()
		doors.name = "Doors%d" % (f.index + 1)
		doors.collision_layer = door_mask(f.index)
		doors.collision_mask = 0
		doors.set_meta("door", true)
		for d in f.doors:
			for part in convex_parts(d.poly):
				if part.size() >= 3:
					doors.add_child(prism_shape(part, f.y + WALL_BOTTOM, f.y + DOOR_TOP))
		add_child(doors)
	for s in nav.stairs:
		var body = StaticBody3D.new()
		body.name = "Stair%d" % (s.index + 1)
		body.collision_layer = stair_bit()
		body.collision_mask = 0
		var half = s.width * 0.5
		var out = half + NavGrid.STAIR_GUARD
		body.add_child(ramp_wall(s, half, out))
		body.add_child(ramp_wall(s, -out, -half))
		add_child(body)


func ramp_wall(s, l0: float, l1: float) -> CollisionShape3D:
	var points = PackedVector3Array()
	for x in [0.0, s.run]:
		var y = s.height_at(x)
		for l in [l0, l1]:
			var p = s.point(x, l)
			points.append(Vector3(p.x, y + WALL_BOTTOM, p.y))
			points.append(Vector3(p.x, y + WALL_TOP, p.y))
	var shape = ConvexPolygonShape3D.new()
	shape.points = points
	var holder = CollisionShape3D.new()
	holder.shape = shape
	return holder


func spawn_agent(i: int) -> void:
	var agent = CharacterBody3D.new()
	agent.set_script(AgentScript)
	agent.name = "Agent%d" % (i + 1)
	add_child(agent)
	if not headless:
		agent.add_visuals(AGENT_COLORS[i % AGENT_COLORS.size()])
	var controller = Node3D.new()
	controller.set_script(ControllerScript)
	controller.name = "AIController3D"
	controller.slot = i
	agent.add_child(controller)
	controller.setup(self, episode_steps)
	controllers.append(controller)


func pick_spawn(exclude = null) -> Dictionary:
	var best = {}
	var best_gap = -1.0
	var slot = exclude.slot if exclude != null else -1
	for attempt in SPAWN_ATTEMPTS:
		var candidate = pick_spawn_candidate(slot)
		var gap = spawn_gap(candidate, exclude)
		if gap >= SPAWN_SEPARATION:
			return candidate
		if gap > best_gap:
			best = candidate
			best_gap = gap
	return best


func spawn_gap(candidate: Dictionary, exclude) -> float:
	var gap = INF
	for c in agents_on_floor(candidate.floor):
		if c == exclude:
			continue
		gap = min(gap, c.agent.plane_position().distance_to(candidate.position))
	return gap


func pick_spawn_candidate(slot := -1) -> Dictionary:
	var choices = [fixed_floor] if fixed_floor >= 0 else nav.usable_floors()
	var open = []
	for fi in choices:
		if nav.floors[fi].min_distance <= curriculum.spawn_limit():
			open.append(fi)
	if open.is_empty():
		open = choices
	if drill and slot >= 0:
		open = [choices[slot % choices.size()]]
	for attempt in 8:
		var fi = open[rng.randi() % open.size()]
		var idx = nav.pick_spawn(nav.floors[fi], curriculum.spawn_limit(), curriculum.spawn_minimum(), rng)
		if idx >= 0:
			var jitter = Vector2(rng.randf_range(-0.5, 0.5), rng.randf_range(-0.5, 0.5)) * NavGrid.CELL
			return {"floor": fi, "position": nav.center(idx) + jitter}
	var fallback = open[0]
	var idx = nav.pick_spawn(nav.floors[fallback], INF, 0.0, rng)
	return {"floor": fallback, "position": nav.center(idx)}


func episode_finished(_controller, success: bool) -> void:
	curriculum.record(success)


func _physics_process(delta: float) -> void:
	if drill and drill_live and not drill_complete:
		drill_tick(delta)
	if training or controllers.is_empty():
		return
	frame += 1
	if headless and not drill and frame % REPORT_FRAMES == 0:
		print_progress()
	if frame % action_repeat != 0:
		return
	for i in controllers.size():
		var c = controllers[i]
		if c.retired:
			continue
		var move
		if driver == Driver.MANUAL and viewer and i == viewer.selected:
			move = viewer.manual_move()
		elif driver == Driver.POLICY and policy:
			var obs = c.get_obs().obs
			if not policy_fits(obs.size()):
				return
			move = policy.act(obs)
		else:
			move = c.guide_action()
		c.set_action({"move": move})


func print_progress() -> void:
	var episodes = 0
	var exits = 0
	var descended = 0
	var riders = 0
	var floors_now = {}
	for c in controllers:
		episodes += c.episodes_done
		exits += c.successes
		descended += c.total_descended
		floors_now[c.floor_index + 1] = floors_now.get(c.floor_index + 1, 0) + 1
	riders = stair_agents.size()
	print("[standalone] frame %d driver %s episodes %d exits %d floors_descended %d on_stairs %d agents_per_floor %s curriculum %s" % [
		frame, driver_name(), episodes, exits, descended, riders, str(floors_now), curriculum.describe()])


func policy_fits(obs_size: int) -> bool:
	var expected = policy.obs_size
	if expected <= 0 and not policy.layers.is_empty() and not policy.layers[0].weight.is_empty():
		expected = policy.layers[0].weight[0].size()
	if expected == obs_size:
		return true
	push_warning("Policy %s expects %d observations but agents produce %d; retrain with rl_train.py. Using the guide instead." % [policy.source, expected, obs_size])
	policy = null
	driver = Driver.GUIDE
	return false


func cycle_driver() -> String:
	var next = (driver + 1) % DRIVER_NAMES.size()
	if next == Driver.POLICY and policy == null:
		next = (next + 1) % DRIVER_NAMES.size()
	driver = next
	return DRIVER_NAMES[driver]


func driver_name() -> String:
	if training:
		return "Python (connected)"
	return DRIVER_NAMES[driver]


func ensure_drill_live() -> void:
	if drill_live and not drill_complete and not drill_force_new:
		return
	drill_force_new = false
	drill_live = true
	drill_complete = false
	drill_time = 0.0
	drill_collisions = 0
	drill_pairs = {}
	drill_report_cache = {}
	drill_serial += 1
	if viewer and viewer.overlay:
		viewer.overlay.clear_evac_markers()


func restart_drill() -> void:
	if not drill or controllers.is_empty():
		return
	drill_force_new = true
	for c in controllers:
		c.needs_reset = true


func drill_limit_seconds() -> float:
	var steps = episode_steps
	for c in controllers:
		steps = max(steps, c.max_steps)
	return float(steps * action_repeat) / 60.0


func drill_tick(delta: float) -> void:
	drill_time += delta
	count_drill_collisions()
	if drill_time >= drill_limit_seconds():
		for c in controllers:
			if not c.retired:
				c.finish("timeout")
		return
	if drill_all_retired():
		close_drill()


func drill_all_retired() -> bool:
	if controllers.is_empty():
		return false
	for c in controllers:
		if not c.retired:
			return false
	return true


func count_drill_collisions() -> void:
	var overlapping := {}
	var reach_extra = ControllerScript.CONTACT_REACH
	for a in controllers:
		if a.retired:
			continue
		var ia = a.get_instance_id()
		var pa = a.agent.plane_position()
		var ya = a.agent.global_position.y
		var reach = a.agent.RADIUS * 2.0 + reach_extra
		var y_limit = a.agent.HALF_HEIGHT * 1.5
		for b in perceivable(a):
			if b == a or b.retired or b.get_instance_id() <= ia:
				continue
			if abs(b.agent.global_position.y - ya) > y_limit:
				continue
			if pa.distance_to(b.agent.plane_position()) > reach:
				continue
			var key = pair_key(a, b)
			overlapping[key] = true
			if not drill_pairs.has(key):
				drill_collisions += 1
	drill_pairs = overlapping


func pair_key(a, b) -> String:
	var ia = a.get_instance_id()
	var ib = b.get_instance_id()
	if ia < ib:
		return "%d-%d" % [ia, ib]
	return "%d-%d" % [ib, ia]


func note_drill_finish(c) -> void:
	if c.last_result == "exit" and viewer and viewer.overlay:
		viewer.overlay.add_evac_marker(c.floor_index, c.agent.plane_position())
	if drill_all_retired():
		close_drill()


func close_drill() -> void:
	if drill_complete:
		return
	drill_complete = true
	var report = drill_snapshot()
	drill_report_cache = report
	write_drill_file(report)
	print("[drill] %s  evacuated %d/%d (%.1f%%)  time %.2fs  last out %.2fs  stumbles %d  collisions %d  floors descended %d" % [
		report["ended"], report["evacuated"], report["agents"], report["evacuated_pct"],
		report["evacuation_time_s"], report["last_out_s"], report["stumbles"], report["collisions"], report["floors_descended"]])
	for row in report["per_floor"]:
		print("[drill]   start floor %d: %d/%d out (%.1f%%), last out %.2fs, floors descended %d" % [row["floor"], row["evacuated"],
			row["spawned"], row["evacuated_pct"], row["max_time_s"], row["floors_descended"]])
	if viewer:
		viewer.on_drill_closed(report)


func write_drill_file(report: Dictionary) -> void:
	var home = OS.get_environment("HOME")
	if home == "":
		push_warning("HOME is unset, drill results were not written")
		return
	var path = home.path_join("Desktop/evac_drill_results.json")
	var file = FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_warning("Could not write %s" % path)
		return
	file.store_string(JSON.stringify(report, "\t") + "\n")
	file.close()


func drill_snapshot() -> Dictionary:
	var total = controllers.size()
	var exited = 0
	var stumble_sum = 0
	var times: Array = []
	var floors := {}
	var knowledge := {
		"familiar": new_bucket(),
		"partial": new_bucket(),
		"unfamiliar": new_bucket(),
	}
	var speeds := {"normal": new_bucket(), "slow": new_bucket()}
	var individual := []
	var descended_sum = 0
	for c in controllers:
		var floor_no = c.start_floor + 1
		if not floors.has(floor_no):
			floors[floor_no] = new_bucket()
		var evacuated = c.retired and c.last_result == "exit"
		var exit_time = c.drill_exit_time if evacuated else -1.0
		add_bucket(floors[floor_no], evacuated, c.stumbles, exit_time)
		floors[floor_no]["descended"] += c.floors_descended
		descended_sum += c.floors_descended
		individual.append({
			"agent": c.slot + 1,
			"start_floor": floor_no,
			"end_floor": c.floor_index + 1,
			"result": c.last_result if c.retired else "running",
			"time_s": round3(exit_time),
			"floors_descended": c.floors_descended,
			"knowledge": c.knowledge_name(),
			"slow": c.agent.slow,
			"stumbles": c.stumbles,
		})
		var know = c.knowledge_name()
		if not knowledge.has(know):
			knowledge[know] = new_bucket()
		add_bucket(knowledge[know], evacuated, c.stumbles, exit_time)
		var speed_key = "slow" if c.agent.slow else "normal"
		add_bucket(speeds[speed_key], evacuated, c.stumbles, exit_time)
		stumble_sum += c.stumbles
		if evacuated:
			exited += 1
			times.append(exit_time)
	var ended = ""
	if drill_complete:
		ended = "all_out" if total > 0 and exited == total else "time_limit"
	var evac_time = drill_time
	if total > 0 and exited == total and not times.is_empty():
		evac_time = max_of(times)
	var floor_ids = floors.keys()
	floor_ids.sort()
	var per_floor := []
	for floor_no in floor_ids:
		var row = finalize_floor(floor_no, floors[floor_no])
		per_floor.append(row)
	var by_knowledge := {}
	for know in ["familiar", "partial", "unfamiliar"]:
		by_knowledge[know] = finalize_group(knowledge[know])
	for know in knowledge.keys():
		if not by_knowledge.has(know):
			by_knowledge[know] = finalize_group(knowledge[know])
	return {
		"drill": true,
		"runs": 1,
		"ended": ended,
		"agents": total,
		"evacuated": exited,
		"evacuated_pct": round3(100.0 * exited / total) if total else 0.0,
		"evacuation_time_s": round3(evac_time),
		"sim_time_s": round3(drill_time),
		"time_limit_s": round3(drill_limit_seconds()),
		"stumbles": stumble_sum,
		"collisions": drill_collisions,
		"multifloor": nav.multifloor,
		"building": loader.source,
		"floors_descended": descended_sum,
		"last_out_s": round3(max_of(times)),
		"individual_s": {
			"count": times.size(),
			"mean": round3(mean_of(times)),
			"median": round3(median_of(times)),
			"max": round3(max_of(times)),
		},
		"per_floor": per_floor,
		"by_knowledge": by_knowledge,
		"by_speed": {
			"normal": finalize_group(speeds["normal"]),
			"slow": finalize_group(speeds["slow"]),
		},
		"individual": individual,
	}


func new_bucket() -> Dictionary:
	return {"count": 0, "evacuated": 0, "stumbles": 0, "times": [], "descended": 0}


func add_bucket(bucket: Dictionary, evacuated: bool, stumble_count: int, time_s: float) -> void:
	bucket["count"] += 1
	bucket["stumbles"] += stumble_count
	if evacuated:
		bucket["evacuated"] += 1
		bucket["times"].append(time_s)


func finalize_group(bucket: Dictionary) -> Dictionary:
	var count = int(bucket["count"])
	var evacuated = int(bucket["evacuated"])
	var times: Array = bucket["times"]
	return {
		"count": count,
		"evacuated": evacuated,
		"evacuated_pct": round3(100.0 * evacuated / count) if count else 0.0,
		"stumbles": int(bucket["stumbles"]),
		"mean_time_s": round3(mean_of(times)),
		"median_time_s": round3(median_of(times)),
		"max_time_s": round3(max_of(times)),
	}


func finalize_floor(floor_no: int, bucket: Dictionary) -> Dictionary:
	var group = finalize_group(bucket)
	var spawned = int(group["count"])
	var evacuated = int(group["evacuated"])
	return {
		"floor": floor_no,
		"start_floor": floor_no,
		"spawned": spawned,
		"evacuated": evacuated,
		"remaining": spawned - evacuated,
		"evacuated_pct": group["evacuated_pct"],
		"stumbles": group["stumbles"],
		"mean_time_s": group["mean_time_s"],
		"median_time_s": group["median_time_s"],
		"max_time_s": group["max_time_s"],
		"last_out_s": group["max_time_s"],
		"floors_descended": int(bucket["descended"]),
	}


func mean_of(xs: Array) -> float:
	if xs.is_empty():
		return 0.0
	var total = 0.0
	for value in xs:
		total += float(value)
	return total / xs.size()


func median_of(xs: Array) -> float:
	if xs.is_empty():
		return 0.0
	var ordered = xs.duplicate()
	ordered.sort()
	var n = ordered.size()
	if n % 2 == 1:
		return float(ordered[n / 2])
	return (float(ordered[n / 2 - 1]) + float(ordered[n / 2])) * 0.5


func max_of(xs: Array) -> float:
	if xs.is_empty():
		return 0.0
	var best = float(xs[0])
	for value in xs:
		best = max(best, float(value))
	return best


func round3(x: float) -> float:
	return snapped(x, 0.001)


func set_speed(scale: float) -> void:
	Engine.max_physics_steps_per_frame = max(8, int(ceil(scale)) * 4)
	Engine.physics_ticks_per_second = int(60 * scale)
	Engine.time_scale = scale


func back_to_editor() -> void:
	set_speed(1.0)
	get_tree().paused = false
	get_tree().change_scene_to_file(MAIN_SCENE)
