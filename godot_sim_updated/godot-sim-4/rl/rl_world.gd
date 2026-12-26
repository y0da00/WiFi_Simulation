extends Node3D

signal world_rebuilt

const BuildingLoader = preload("res://building_loader.gd")
const NavGrid = preload("res://rl/nav_grid.gd")
const Curriculum = preload("res://rl/curriculum.gd")
const MlpPolicy = preload("res://rl/mlp_policy.gd")
const AgentScript = preload("res://rl/rl_agent.gd")
const ControllerScript = preload("res://rl/rl_controller.gd")
const BuildingTransform = preload("res://rl/building_transform.gd")
const SimLinkScript = preload("res://rl/sim_link.gd")
const SimWire = preload("res://rl/sim_wire.gd")
const FireGrid = preload("res://rl/fire_grid.gd")
const OptimizerScript = preload("res://rl/evac_optimizer.gd")

const MAIN_SCENE = "res://node_3d.tscn"
const DEFAULT_POLICY_NAMES = ["Projects/WiFi_Simulation_exp/trained_exp_r3_2h.json", "Desktop/trained_agent_v5.json", "Desktop/trained_agent_v4.json"]
const POOL_ALL = [
	"res://buildings/1098.json",
	"res://buildings/17964.json",
	"res://buildings/18339.json",
	"res://buildings/18584.json",
	"res://buildings/2143.json",
	"res://buildings/2240.json",
	"res://buildings/2935.json",
	"res://buildings/6602.json",
	"res://buildings_bg/nag_26-1113.json",
	"res://server_data/draw/draw.json",
]
const TRAIN_SIGNS_MIN_LEVEL = 4
const TRAIN_BREACH_MIN_LEVEL = 5
const TRAIN_FIRE_MIN_LEVEL = 6
const TRAIN_FIRE_MIN_SPAWN_GAP = 4.0
const WALL_BOTTOM = 0.05
const WALL_TOP = 2.2
const DOOR_TOP = 2.0
const FLOOR_SLOTS = 10
const DOOR_LAYER_OFFSET = 10
const AGENT_LAYER_OFFSET = 20
const STAIR_LAYER = 30
const STAIR_VERTICAL_REACH = 1.6
const RAMP_WALL_EXTEND = 0.4
const REPORT_FRAMES = 600
const DEFAULT_AGENTS = 4
const MAX_AGENTS = 64
const SPAWN_SEPARATION = 0.8
const SPAWN_ATTEMPTS = 24
const DEFAULT_EPISODE_STEPS = 400
const BUILD_ATTEMPTS = 6
const STEP_HEIGHT = 0.18
const EXIT_FRAME_WIDTH = 1.0
const EXIT_FRAME_HEIGHT = 2.1
const EXIT_GREEN = Color(0.1, 0.95, 0.35)
const BLOCKED_RED = Color(0.95, 0.12, 0.1)
const SYNTH_STAIR_COLOR = Color(0.72, 0.66, 0.55)
const CHAIN_STAIR_COLOR = Color(1.0, 0.75, 0.2, 0.35)
const EXIT_SIGN_SIZE = Vector3(0.48, 0.24, 0.06)
const EXIT_SIGN_FACE_SIZE = Vector3(0.44, 0.20, 0.064)
const EXIT_SIGN_MOUNT = 2.25
const EXIT_SIGN_FACE_ALBEDO = Color(0.06, 0.58, 0.18)
const EXIT_SIGN_FACE_GLOW = Color(0.08, 0.72, 0.24)
const EXIT_SIGN_LIGHT = Color(0.15, 0.95, 0.35)
const EXIT_SIGN_TEXT_Z = 0.033
const AGENT_COLORS = [Color(0.2, 0.75, 0.25), Color(0.25, 0.55, 0.95), Color(0.95, 0.55, 0.15), Color(0.8, 0.3, 0.85),
	Color(0.15, 0.8, 0.8), Color(0.9, 0.25, 0.3), Color(0.6, 0.6, 0.2), Color(0.5, 0.35, 0.9)]

enum Driver {POLICY, GUIDE}
const SCENARIO_PRESETS = ["office_fire", "blocked_exit", "stair_crush", "timed_evac", "furnished_signs", "backrooms"]
const BACKROOMS_KNOWLEDGE = [0.0, 0.05, 0.95]
const BACKROOMS_PER_FLOOR = 5
const BACKROOMS_TIME_LIMIT = 120.0
const DRIVER_NAMES = ["trained policy", "guide (shortest path)"]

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
var drill := false
var drill_live := false
var drill_complete := false
var drill_force_new := false
var drill_time := 0.0
var drill_collisions := 0
var drill_pairs := {}
var drill_serial := 0
var drill_report_cache := {}

var building_pool := []
var building_path := ""
var building_rotation := 0.0
var building_mirror := false
var rotate_mode := "0"
var mirror_mode := "0"
var block_exits := false
var random_agents := false
var spawn_floor_list := []
var spread_floors := true
var reshuffle_episodes := 0
var episodes_since_build := 0
var reshuffle_pending := false
var builds := 0
var manual_controllers := {}
var active_target := 0
var active_order := []
var active_rolls := 0
var collider_root: Node3D
var decor_root: Node3D
var decor_floors := []
var produced_obs_size := -1
var sim_link
var sim_time := 0.0
var user_objects := []
var object_root: Node3D
var object_decor_root: Node3D
var blocked_root: Node3D
var exit_signs := []
var knowledge_weights := [0.14, 0.85, 0.01]
var building_theme := "default"
var theme_saved_weights := []
var escape_time_limit := 0.0
var escape_timer := 0.0
var escape_time_expired := false
var fire_grid := FireGrid.new()
var memory_loss_enabled := false
var memory_loss_strength := 0.35
var crush_incidents := 0
var player_slot := -1
var attention_slot := -1
var player_move := Vector2.ZERO
var player_sprint := false
var perceive_buffer := []
var stagger := true
var optimizer
var step_ms := 0.0
var exclude_buildings := []
var train_signs_prob := 0.0
var train_fire_prob := 0.0
var train_breach_prob := 0.0
var train_sign_ids := []
var train_breach_ids := []
var train_fire_active := false

@onready var sync = $Sync


func _ready() -> void:
	args = parse_args()
	drill = flag_enabled("drill")
	headless = DisplayServer.get_name() == "headless"
	training = args.has("port") and not args.has("standalone")
	if not headless and not training and not args.has("sim_link"):
		back_to_editor()
		return
	action_repeat = max(int(args.get("action_repeat", str(sync.action_repeat))), 1)
	episode_steps = max(int(args.get("episode_steps", str(DEFAULT_EPISODE_STEPS))), 10)
	stagger = not args.has("stagger") or flag_enabled("stagger")
	multifloor_mode = parse_mode(str(args.get("multifloor", "auto")).to_lower())
	if not training:
		sync.control_mode = Sync.ControlModes.HUMAN
	seed_rng()
	read_world_args()
	error = build_world(true)
	if error != "":
		push_error(error)
		start_sim_link()
		return
	load_policy()
	var count = clamp(int(args.get("agents", str(DEFAULT_AGENTS))), 1, MAX_AGENTS)
	roll_active_target(count)
	for i in count:
		spawn_agent(i)
	start_sim_link()


func seed_rng() -> void:
	if args.has("env_seed"):
		rng.seed = hash("%s-%s" % [args.get("env_seed", "0"), args.get("port", "0")])
	else:
		rng.seed = hash("%s-%d-%d" % [args.get("port", "0"), Time.get_ticks_usec(), OS.get_process_id()])


func arg_str(primary: String, alt := "", fallback := "") -> String:
	if args.has(primary):
		return str(args[primary]).strip_edges()
	if alt != "" and args.has(alt):
		return str(args[alt]).strip_edges()
	return fallback


func parse_exclude_buildings() -> Array:
	var raw := arg_str("exclude_buildings", "exclude-buildings", "")
	var out := []
	if raw == "" or raw.to_lower() == "none":
		return out
	for part in raw.split(",", false):
		var item := part.strip_edges()
		if item != "" and not item in out:
			out.append(item)
	return out


func is_building_excluded(path: String) -> bool:
	if exclude_buildings.is_empty():
		return false
	var fname := path.get_file()
	var stem := fname.get_basename()
	for ex in exclude_buildings:
		var ex_str := str(ex)
		var ex_file := ex_str.get_file()
		var ex_stem := ex_file.get_basename()
		if path == ex_str or fname == ex_file or stem == ex_stem:
			return true
	return false


func read_world_args() -> void:
	exclude_buildings = parse_exclude_buildings()
	train_signs_prob = clampf(float(arg_str("train_signs", "train-signs", "0")), 0.0, 1.0)
	train_fire_prob = clampf(float(arg_str("train_fire", "train-fire", "0")), 0.0, 1.0)
	train_breach_prob = clampf(float(arg_str("train_breach", "train-breach", "0")), 0.0, 1.0)
	building_pool = parse_pool()
	rotate_mode = str(args.get("rotate", "0")).to_lower()
	mirror_mode = str(args.get("mirror", "0")).to_lower()
	block_exits = flag_enabled("block_exits")
	escape_time_limit = maxf(float(args.get("time_limit", "0")), 0.0)
	memory_loss_enabled = flag_enabled("memory_loss")
	var ksplit = str(args.get("knowledge_split", "")).strip_edges()
	if ksplit != "":
		var parts = ksplit.split(",", false)
		if parts.size() == 3:
			set_knowledge_split(float(parts[0]), float(parts[1]), float(parts[2]))
	random_agents = flag_enabled("random_agents") and not drill
	spread_floors = not args.has("spread_floors") or flag_enabled("spread_floors")
	reshuffle_episodes = max(int(args.get("reshuffle_episodes", "0")), 0)
	if drill:
		reshuffle_episodes = 0
	spawn_floor_list = []
	var floors_arg = str(args.get("spawn_floors", "all")).to_lower()
	if floors_arg != "" and floors_arg != "all":
		for part in floors_arg.split(",", false):
			var n = int(part.strip_edges())
			if n >= 1 and not (n - 1) in spawn_floor_list:
				spawn_floor_list.append(n - 1)


func parse_pool() -> Array:
	var pool = []
	var expanded_all := false
	if args.has("buildings") and str(args["buildings"]).strip_edges() != "":
		var value = str(args["buildings"]).strip_edges()
		if value.to_lower() == "all":
			expanded_all = true
			for q in POOL_ALL:
				if FileAccess.file_exists(q):
					pool.append(q)
		else:
			for part in value.split(",", false):
				var p = part.strip_edges()
				if p.to_lower() == "all":
					expanded_all = true
					for q in POOL_ALL:
						if FileAccess.file_exists(q) and not q in pool:
							pool.append(q)
				elif p != "" and not p in pool:
					pool.append(p)
	if pool.is_empty():
		var fallback = BuildingLoader.building_path()
		if FileAccess.file_exists(fallback):
			pool = [fallback]
		else:
			expanded_all = true
			for q in POOL_ALL:
				if FileAccess.file_exists(q):
					pool.append(q)
	if not exclude_buildings.is_empty():
		var kept = []
		var excluded = []
		for p in pool:
			if is_building_excluded(str(p)):
				excluded.append(p)
			else:
				kept.append(p)
		if not kept.is_empty():
			pool = kept
		if expanded_all or not excluded.is_empty():
			print("Building pool: %d train (%d excluded): %s" % [pool.size(), excluded.size(), str(pool)])
	return pool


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


func roll_rotation() -> float:
	if rotate_mode == "random":
		return rng.randf_range(0.0, 360.0)
	if rotate_mode.is_valid_float():
		return fposmod(float(rotate_mode), 360.0)
	return 0.0


func roll_mirror() -> bool:
	if mirror_mode == "random":
		return rng.randf() < 0.5
	return mirror_mode == "1" or mirror_mode == "true" or mirror_mode == "yes" or mirror_mode == "on"


func load_transformed(path: String, rotation_deg: float, mirrored: bool):
	var text = FileAccess.get_file_as_string(path)
	if text == "":
		return "Cannot open %s" % path
	var parsed = JSON.parse_string(text)
	if not parsed is Dictionary or not parsed.has("apartments"):
		return "The building file %s is broken" % path
	var transformed = BuildingTransform.apply(parsed, rotation_deg, mirrored)
	var fresh = BuildingLoader.new()
	var problem = fresh.parse(JSON.stringify(transformed))
	if problem != "":
		return "%s: %s" % [path, problem]
	fresh.source = path
	return fresh


func build_world(first: bool) -> String:
	var problem = ""
	var order = building_pool.duplicate()
	for attempt in BUILD_ATTEMPTS:
		var path = order[rng.randi() % order.size()] if attempt == 0 or order.size() > 1 else order[0]
		var rotation_deg = roll_rotation()
		var mirrored = roll_mirror()
		var started = Time.get_ticks_msec()
		var fresh = load_transformed(path, rotation_deg, mirrored)
		if not fresh is RefCounted:
			problem = str(fresh)
			push_warning(problem)
			order.erase(path)
			if order.is_empty():
				break
			continue
		var grid = NavGrid.new()
		grid.build(fresh, multifloor_mode)
		grid.roll_blocked_exits(rng, block_exits)
		if grid.usable_floors().is_empty():
			problem = "No floor of %s has a reachable exit" % path
			push_warning(problem)
			if order.size() > 1:
				order.erase(path)
			continue
		loader = fresh
		nav = grid
		reset_optimizer()
		building_path = path
		building_rotation = rotation_deg
		building_mirror = mirrored
		builds += 1
		print("Building %s rotation %.1f mirror %s, nav grid built in %d ms (total %d ms)\n%s" % [path, rotation_deg,
			"yes" if mirrored else "no", grid.build_msec, Time.get_ticks_msec() - started, grid.describe()])
		choose_floor()
		var longest = nav.max_distance()
		if first or curriculum == null:
			curriculum = Curriculum.new()
			curriculum.setup(longest, args.get("curriculum", "1" if training else "0") != "0")
			print("Curriculum %s, %d levels, multifloor %s" % [curriculum.describe(), curriculum.max_level, "on" if nav.multifloor else "off"])
		else:
			curriculum.rescale(longest)
		clear_training_randomization(false)
		fire_grid.setup(nav)
		loader.apply_stair_openings(stair_rows())
		build_colliders()
		rebuild_exit_signs()
		build_decor()
		apply_training_randomization()
		return ""
	return problem if problem != "" else "No usable building in %s" % str(building_pool)


func choose_floor() -> void:
	fixed_floor = -1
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
	return home.path_join(DEFAULT_POLICY_NAMES[0])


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
	var members = perceive_buffer
	members.clear()
	for other in agents_on_floor(c.floor_index):
		if is_instance_valid(other.agent) and not other.agent.fallen:
			members.append(other)
	if not nav.multifloor:
		return members
	var extra = []
	var far_floor = -1
	if c.stair != null:
		far_floor = c.stair.hi if c.floor_index == c.stair.lo else c.stair.lo
		extra.append_array(agents_on_floor(far_floor))
	for rider in stair_agents:
		if rider.stair == null:
			continue
		var touches_here = rider.stair.lo == c.floor_index or rider.stair.hi == c.floor_index
		var touches_far = far_floor >= 0 and (rider.stair.lo == far_floor or rider.stair.hi == far_floor)
		if rider.floor_index != c.floor_index and (touches_here or touches_far) and not rider in extra:
			extra.append(rider)
	if extra.is_empty():
		return members
	var y = c.agent.global_position.y
	for other in extra:
		if is_instance_valid(other.agent) and not other.agent.fallen and abs(other.agent.global_position.y - y) <= STAIR_VERTICAL_REACH:
			members.append(other)
	return members


func move_agent_floor(controller, from_floor: int, to_floor: int) -> void:
	if floor_members.has(from_floor):
		floor_members[from_floor].erase(controller)
	if not floor_members.has(to_floor):
		floor_members[to_floor] = []
	if not controller in floor_members[to_floor]:
		floor_members[to_floor].append(controller)


func agents_on_floor(floor_index: int) -> Array:
	return floor_members.get(floor_index, [])


func agents_per_floor() -> Dictionary:
	var counts = {}
	for c in controllers:
		if c.retired or c.dormant:
			continue
		var fi = c.floor_index
		counts[fi] = counts.get(fi, 0) + 1
	return counts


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


func clear_root(node: Node3D) -> void:
	if node == null or not is_instance_valid(node):
		return
	if node.get_parent() == self:
		remove_child(node)
	node.queue_free()


func build_colliders() -> void:
	clear_root(collider_root)
	collider_root = Node3D.new()
	collider_root.name = "Colliders%d" % builds
	add_child(collider_root)
	for f in nav.floors:
		var walls = StaticBody3D.new()
		walls.name = "Walls%d" % (f.index + 1)
		walls.collision_layer = wall_mask(f.index)
		walls.collision_mask = 0
		for bi in f.physics_blockers.size():
			var wall_id: int = f.physics_wall_ids[bi] if bi < f.physics_wall_ids.size() else -1
			for part in convex_parts(f.physics_blockers[bi]):
				if part.size() >= 3:
					var shape := prism_shape(part, f.y + WALL_BOTTOM, f.y + WALL_TOP)
					walls.add_child(shape)
					if wall_id >= 0 and loader != null:
						loader.register_wall_collider(wall_id, shape)
		collider_root.add_child(walls)
		var doors = StaticBody3D.new()
		doors.name = "Doors%d" % (f.index + 1)
		doors.collision_layer = door_mask(f.index)
		doors.collision_mask = 0
		doors.set_meta("door", true)
		for d in f.doors:
			for part in convex_parts(d.poly):
				if part.size() >= 3:
					doors.add_child(prism_shape(part, f.y + WALL_BOTTOM, f.y + DOOR_TOP))
		collider_root.add_child(doors)
	for s in nav.stairs:
		var body = StaticBody3D.new()
		body.name = "Stair%d" % (s.index + 1)
		body.collision_layer = stair_bit()
		body.collision_mask = 0
		body.set_meta("stair", s.index)
		var half = s.width * 0.5
		var out = half + NavGrid.STAIR_GUARD
		body.add_child(ramp_wall(s, half, out))
		body.add_child(ramp_wall(s, -out, -half))
		collider_root.add_child(body)
	build_blocked_exit_colliders()


func build_blocked_exit_colliders() -> void:
	clear_root(blocked_root)
	blocked_root = null
	if nav == null or nav.floors.is_empty():
		return
	var g = nav.floors[nav.ground]
	if g.blocked_indices.is_empty():
		return
	blocked_root = Node3D.new()
	blocked_root.name = "BlockedExits%d" % builds
	add_child(blocked_root)
	for b_idx in g.blocked_indices:
		if b_idx < 0 or b_idx >= g.all_exits.size():
			continue
		var spot: Vector2 = g.all_exits[b_idx]
		var poly := PackedVector2Array([
			spot + Vector2(-0.55, -0.55),
			spot + Vector2(0.55, -0.55),
			spot + Vector2(0.55, 0.55),
			spot + Vector2(-0.55, 0.55),
		])
		var body := StaticBody3D.new()
		body.name = "BlockedExit%d" % (b_idx + 1)
		body.collision_layer = wall_mask(nav.ground)
		body.collision_mask = 0
		body.set_meta("blocked_exit", b_idx)
		body.add_child(prism_shape(poly, g.y + WALL_BOTTOM, g.y + WALL_TOP))
		blocked_root.add_child(body)


func ramp_wall(s, l0: float, l1: float) -> CollisionShape3D:
	var points = PackedVector3Array()
	for x in [-RAMP_WALL_EXTEND, 0.0, s.run, s.run + RAMP_WALL_EXTEND]:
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


func build_decor() -> void:
	clear_root(decor_root)
	decor_root = null
	decor_floors = []
	if headless:
		return
	decor_root = Node3D.new()
	decor_root.name = "WorldDecor%d" % builds
	add_child(decor_root)
	for f in nav.floors:
		var node = Node3D.new()
		node.name = "DecorFloor%d" % (f.index + 1)
		decor_root.add_child(node)
		decor_floors.append(node)
		for i in f.synthetic_exits.size():
			var normal = f.synthetic_normals[i] if i < f.synthetic_normals.size() else Vector2.ZERO
			add_exit_frame(node, f.synthetic_exits[i], f.y, normal, EXIT_GREEN, "EXIT")
		for p in f.blocked_exits:
			add_blocked_marker(node, p, f.y)
	for s in nav.stairs:
		if s.kind == "plan":
			continue
		add_virtual_stair(decor_floors[s.lo], s)
		add_stair_opening_rim(decor_floors[s.hi], s)


func unshaded(color: Color) -> StandardMaterial3D:
	var mat = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = color
	if color.a < 1.0:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return mat


func box_mesh(parent: Node3D, size: Vector3, at: Vector3, yaw: float, mat: Material) -> MeshInstance3D:
	var mesh = BoxMesh.new()
	mesh.size = size
	var inst = MeshInstance3D.new()
	inst.mesh = mesh
	inst.material_override = mat
	inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	inst.position = at
	inst.rotation.y = yaw
	parent.add_child(inst)
	return inst


func sign_label(parent: Node3D, text: String, at: Vector3, color: Color) -> void:
	var label = Label3D.new()
	label.text = text
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.modulate = color
	label.outline_size = 10
	label.font_size = 56
	label.pixel_size = 0.006
	label.position = at
	parent.add_child(label)


func add_exit_frame(parent: Node3D, spot: Vector2, y: float, normal: Vector2, color: Color, text: String) -> void:
	var facing = normal if normal.length() > 0.01 else Vector2.RIGHT
	var along = facing.orthogonal().normalized()
	var yaw = atan2(-along.y, along.x)
	var mat = unshaded(color)
	var half = EXIT_FRAME_WIDTH * 0.5
	for side in [-1.0, 1.0]:
		var post = spot + along * half * side
		box_mesh(parent, Vector3(0.1, EXIT_FRAME_HEIGHT, 0.1), Vector3(post.x, y + EXIT_FRAME_HEIGHT * 0.5, post.y), yaw, mat)
	box_mesh(parent, Vector3(EXIT_FRAME_WIDTH + 0.1, 0.1, 0.1), Vector3(spot.x, y + EXIT_FRAME_HEIGHT, spot.y), yaw, mat)
	box_mesh(parent, Vector3(EXIT_FRAME_WIDTH, 0.02, 0.6), Vector3(spot.x, y + 0.02, spot.y), yaw, unshaded(Color(color, 0.55)))
	if text == "EXIT":
		var plate := make_exit_sign()
		plate.name = "ExitSign"
		plate.position = Vector3(spot.x, y + EXIT_SIGN_MOUNT + 0.1, spot.y)
		plate.rotation.y = yaw
		parent.add_child(plate)
	else:
		var tag = box_mesh(parent, Vector3(0.7, 0.25, 0.04), Vector3(spot.x, y + EXIT_FRAME_HEIGHT + 0.25, spot.y), yaw, unshaded(color))
		tag.name = "ExitSign"
		sign_label(parent, text, Vector3(spot.x, y + EXIT_FRAME_HEIGHT + 0.6, spot.y), color)


static func tint_exit_sign(sign_node: Node3D, color: Color) -> void:
	var face := sign_node.get_node_or_null("Face") as MeshInstance3D
	if face != null and face.material_override is StandardMaterial3D:
		face.material_override.albedo_color = color
		face.material_override.emission = color.lightened(0.12)
	var glow := sign_node.get_node_or_null("Glow") as OmniLight3D
	if glow != null:
		glow.light_color = color.lightened(0.2)
	var lum := 0.2126 * color.r + 0.7152 * color.g + 0.0722 * color.b
	for child in sign_node.get_children():
		if child is Label3D:
			child.outline_size = 14 if lum > 0.6 else 0
			child.outline_modulate = Color(0.05, 0.05, 0.05)


static func make_exit_sign() -> Node3D:
	var root_n := Node3D.new()
	root_n.name = "ExitSign"
	var housing_mat := StandardMaterial3D.new()
	housing_mat.albedo_color = Color(0.97, 0.97, 0.96)
	housing_mat.roughness = 0.35
	housing_mat.emission_enabled = true
	housing_mat.emission = Color(1.0, 1.0, 1.0)
	housing_mat.emission_energy_multiplier = 0.18
	var housing := MeshInstance3D.new()
	housing.name = "Housing"
	var housing_box := BoxMesh.new()
	housing_box.size = EXIT_SIGN_SIZE
	housing.mesh = housing_box
	housing.material_override = housing_mat
	housing.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root_n.add_child(housing)
	var face_mat := StandardMaterial3D.new()
	face_mat.albedo_color = EXIT_SIGN_FACE_ALBEDO
	face_mat.roughness = 0.5
	face_mat.emission_enabled = true
	face_mat.emission = EXIT_SIGN_FACE_GLOW
	face_mat.emission_energy_multiplier = 0.9
	var face := MeshInstance3D.new()
	face.name = "Face"
	var face_box := BoxMesh.new()
	face_box.size = EXIT_SIGN_FACE_SIZE
	face.mesh = face_box
	face.material_override = face_mat
	face.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root_n.add_child(face)
	var font := FontVariation.new()
	font.base_font = ThemeDB.fallback_font
	font.variation_embolden = 0.9
	for side in [1.0, -1.0]:
		var lbl := Label3D.new()
		lbl.name = "TextFront" if side > 0.0 else "TextBack"
		lbl.text = "EXIT"
		lbl.font = font
		lbl.billboard = BaseMaterial3D.BILLBOARD_DISABLED
		lbl.double_sided = false
		lbl.shaded = false
		lbl.modulate = Color.WHITE
		lbl.outline_size = 0
		lbl.font_size = 64
		lbl.pixel_size = 0.0022
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		lbl.uppercase = true
		lbl.position = Vector3(0.0, 0.0, EXIT_SIGN_TEXT_Z * side)
		lbl.rotation.y = 0.0 if side > 0.0 else PI
		lbl.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root_n.add_child(lbl)
	var glow := OmniLight3D.new()
	glow.name = "Glow"
	glow.light_color = EXIT_SIGN_LIGHT
	glow.light_energy = 0.45
	glow.omni_range = 2.8
	glow.shadow_enabled = false
	glow.position = Vector3(0.0, -0.2, 0.0)
	root_n.add_child(glow)
	return root_n


func add_blocked_marker(parent: Node3D, spot: Vector2, y: float) -> void:
	var mat = unshaded(BLOCKED_RED)
	for angle in [PI * 0.25, -PI * 0.25]:
		box_mesh(parent, Vector3(1.2, 0.08, 0.12), Vector3(spot.x, y + 1.0, spot.y), angle, mat).rotation.z = angle
	box_mesh(parent, Vector3(1.0, 0.03, 1.0), Vector3(spot.x, y + 0.03, spot.y), 0.0, unshaded(Color(BLOCKED_RED, 0.45)))
	sign_label(parent, "BLOCKED", Vector3(spot.x, y + 1.9, spot.y), BLOCKED_RED)


func add_virtual_stair(parent: Node3D, s) -> void:
	var color = SYNTH_STAIR_COLOR if s.kind == "synthetic" else CHAIN_STAIR_COLOR
	var mat = StandardMaterial3D.new()
	mat.albedo_color = color
	if color.a < 1.0:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var rise = s.z1 - s.z0
	var count = max(int(ceil(rise / STEP_HEIGHT)), 1)
	var depth = s.run / count
	var yaw = atan2(-s.u.y, s.u.x)
	for i in count:
		var x = depth * (i + 0.5)
		var top = s.z0 + rise * (i + 1) / count
		var p = s.point(x, 0.0)
		var thick = min(top - s.z0, 0.35) if s.kind == "chain" else top - s.z0
		box_mesh(parent, Vector3(depth, max(thick, 0.05), s.width), Vector3(p.x, top - max(thick, 0.05) * 0.5, p.y), yaw, mat)
	var rail = unshaded(Color(0.35, 0.35, 0.38))
	var mid = s.point(s.run * 0.5, 0.0)
	var tilt = atan2(rise, s.run)
	for side in [-1.0, 1.0]:
		var at = mid + s.across * (s.width * 0.5 + 0.04) * side
		var rail_node = box_mesh(parent, Vector3(s.slope, 0.05, 0.05), Vector3(at.x, (s.z0 + s.z1) * 0.5 + 0.95, at.y), yaw, rail)
		rail_node.rotate_object_local(Vector3.BACK, tilt)


func add_stair_opening_rim(parent: Node3D, s) -> void:
	var rim := unshaded(Color(0.85, 0.65, 0.25))
	var yaw := atan2(-s.u.y, s.u.x)
	var half: float = s.width * 0.5 + 0.06
	var mid: Vector2 = s.point(s.run * 0.5, 0.0)
	for side in [-1.0, 1.0]:
		var p: Vector2 = mid + s.across * half * side
		box_mesh(parent, Vector3(s.run, 0.06, 0.06), Vector3(p.x, s.z1 + 0.03, p.y), yaw, rim)
	var back: Vector2 = s.point(0.0, 0.0)
	box_mesh(parent, Vector3(0.06, 0.06, s.width + 0.12), Vector3(back.x, s.z1 + 0.03, back.y), yaw, rim)


func set_decor_floor(shown_floor: int) -> void:
	for i in decor_floors.size():
		if is_instance_valid(decor_floors[i]):
			decor_floors[i].visible = i <= shown_floor


func spawn_agent(i: int, manual := false):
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
	if manual:
		manual_controllers[controller] = true
	agent.add_child(controller)
	controllers.append(controller)
	controller.setup(self, episode_steps)
	return controller


func next_free_slot() -> int:
	var used = {}
	for c in controllers:
		used[c.slot] = true
	var slot = 0
	while used.has(slot):
		slot += 1
	return slot


func add_agent(floor_index: int, position: Vector2):
	if training or nav == null:
		return null
	if controllers.size() >= MAX_AGENTS:
		return null
	if floor_index < 0 or floor_index >= nav.floors.size():
		return null
	var c = spawn_agent(next_free_slot(), true)
	c.start_episode_at(floor_index, position)
	register_with_sync(c)
	return c


func register_with_sync(c) -> void:
	if sync == null:
		return
	if "all_agents" in sync and not c in sync.all_agents:
		sync.all_agents.append(c)
	if "agents_heuristic" in sync and not c in sync.agents_heuristic and not training:
		sync.agents_heuristic.append(c)
	if "control_mode" in c and not training:
		c.control_mode = c.ControlModes.HUMAN


func resolve_controller(target):
	if target is int:
		if target >= 0 and target < controllers.size():
			return controllers[target]
		return null
	return target


func controller_by_slot(slot: int):
	for c in controllers:
		if c.slot == slot:
			return c
	return null


func remove_agent_by_slot(slot: int) -> bool:
	var c = controller_by_slot(slot)
	if c == null:
		return false
	return remove_agent(c)


func remove_agent(target) -> bool:
	var controller = resolve_controller(target)
	if training or controller == null or not controller in controllers:
		return false
	controller.retired = true
	controller.set_physics_process(false)
	controller.clear_stair()
	for key in floor_members:
		floor_members[key].erase(controller)
	stair_agents.erase(controller)
	controllers.erase(controller)
	manual_controllers.erase(controller)
	if sync != null:
		if "all_agents" in sync:
			sync.all_agents.erase(controller)
		if "agents_heuristic" in sync:
			sync.agents_heuristic.erase(controller)
		if "agents_training" in sync:
			sync.agents_training.erase(controller)
	var body = controller.agent
	if body != null and is_instance_valid(body):
		body.collision_layer = 0
		body.collision_mask = 0
		body.set_physics_process(false)
		if body.get_parent() == self:
			remove_child(body)
		body.queue_free()
	if drill and drill_live and not drill_complete and drill_all_retired():
		close_drill()
	return true


func roll_active_target(count: int) -> void:
	active_order = range(count)
	for i in range(count - 1, 0, -1):
		var j = rng.randi_range(0, i)
		var t = active_order[i]
		active_order[i] = active_order[j]
		active_order[j] = t
	active_target = rng.randi_range(1, max(count, 1))
	active_rolls = 0


func roll_active(controller) -> bool:
	if not random_agents or drill or manual_controllers.has(controller):
		return true
	var count = max(int(args.get("agents", str(DEFAULT_AGENTS))), 1)
	if active_order.size() != count:
		roll_active_target(count)
	active_rolls += 1
	if active_rolls > count:
		roll_active_target(count)
		active_rolls = 1
	var rank = active_order.find(controller.slot)
	if rank < 0:
		return true
	return rank < active_target


func open_exits(floor_index: int) -> Array:
	if nav == null or floor_index < 0 or floor_index >= nav.floors.size():
		return []
	return nav.floors[floor_index].exits


func spawn_floor_choices() -> Array:
	var usable = nav.usable_floors()
	if fixed_floor >= 0:
		return [fixed_floor]
	if spawn_floor_list.is_empty():
		return usable
	var chosen = []
	for fi in spawn_floor_list:
		if fi in usable:
			chosen.append(fi)
	return chosen if not chosen.is_empty() else usable


func pick_spawn(exclude = null) -> Dictionary:
	var best = {}
	var best_gap = -1.0
	for attempt in SPAWN_ATTEMPTS:
		var candidate = pick_spawn_candidate(exclude)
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
		if c == exclude or c.retired or c.dormant:
			continue
		gap = min(gap, c.agent.plane_position().distance_to(candidate.position))
	return gap


func pick_spawn_candidate(exclude = null) -> Dictionary:
	var choices = spawn_floor_choices()
	var slot = exclude.slot if exclude != null else -1
	var open = []
	for fi in choices:
		if nav.floors[fi].min_distance <= curriculum.spawn_limit():
			open.append(fi)
	if open.is_empty():
		open = choices
	if drill and slot >= 0:
		open = [choices[slot % choices.size()]]
	elif spread_floors and slot >= 0 and open.size() > 1:
		open = [open[(slot + int(exclude.episode)) % open.size()]]
	var fallback_cand := {}
	for attempt in 8:
		var fi = open[rng.randi() % open.size()]
		var idx = nav.pick_spawn(nav.floors[fi], curriculum.spawn_limit(), curriculum.spawn_minimum(), rng)
		if idx >= 0:
			var jitter = Vector2(rng.randf_range(-0.5, 0.5), rng.randf_range(-0.5, 0.5)) * NavGrid.CELL
			var cand := {"floor": fi, "position": nav.center(idx) + jitter}
			if not train_fire_active or fire_grid == null or (fire_grid.fire_at(fi, cand.position) < 0.05 and fire_grid.fire_near(fi, cand.position, TRAIN_FIRE_MIN_SPAWN_GAP) < 0.01):
				return cand
			if fallback_cand.is_empty():
				fallback_cand = cand
	if not fallback_cand.is_empty():
		return fallback_cand
	for fi in open + choices:
		var idx = nav.pick_spawn(nav.floors[fi], INF, 0.0, rng)
		if idx >= 0:
			return {"floor": fi, "position": nav.center(idx)}
	var fallback = choices[0]
	return {"floor": fallback, "position": nav.center(nav.nearest_walkable(nav.floors[fallback], nav.floors[fallback].targets[0])) if not nav.floors[fallback].targets.is_empty() else Vector2.ZERO}


func random_spawn_on(floor_index: int) -> Dictionary:
	if nav == null or floor_index < 0 or floor_index >= nav.floors.size():
		return {}
	var f = nav.floors[floor_index]
	for attempt in SPAWN_ATTEMPTS:
		var idx = nav.pick_spawn(f, INF, 0.0, rng)
		if idx < 0:
			return {}
		var candidate = {"floor": floor_index, "position": nav.center(idx)}
		if spawn_gap(candidate, null) >= SPAWN_SEPARATION or attempt == SPAWN_ATTEMPTS - 1:
			return candidate
	return {}


func spawn_point_ok(floor_index: int, p: Vector2) -> bool:
	if nav == null or floor_index < 0 or floor_index >= nav.floors.size():
		return false
	return nav.spawn_cell_ok(nav.floors[floor_index], p)


func episode_finished(_controller, success: bool) -> void:
	curriculum.record(success)
	if reshuffle_episodes > 0:
		episodes_since_build += 1
		if episodes_since_build >= reshuffle_episodes:
			reshuffle_pending = true


func reshuffle() -> void:
	reshuffle_pending = false
	episodes_since_build = 0
	var old_loader = loader
	var old_nav = nav
	var old_path = building_path
	var old_rotation = building_rotation
	var old_mirror = building_mirror
	var old_colliders = collider_root
	var old_decor = decor_root
	var old_decor_floors = decor_floors
	collider_root = null
	decor_root = null
	var problem = build_world(false)
	if problem != "":
		push_warning("Reshuffle failed (%s), keeping %s" % [problem, old_path])
		clear_root(collider_root)
		clear_root(decor_root)
		loader = old_loader
		nav = old_nav
		building_path = old_path
		building_rotation = old_rotation
		building_mirror = old_mirror
		collider_root = old_colliders
		decor_root = old_decor
		decor_floors = old_decor_floors
		return
	clear_root(old_colliders)
	clear_root(old_decor)
	floor_members = {}
	stair_agents = []
	for c in controllers:
		c.clear_stair()
	for c in controllers:
		if c.retired:
			continue
		c.finish("reshuffle")
		c.needs_reset = true
	world_rebuilt.emit()


func _physics_process(delta: float) -> void:
	sim_time += delta
	fire_grid.step(delta)
	if not training and escape_time_limit > 0.0 and not escape_time_expired:
		escape_timer += delta
		if not drill and escape_timer >= escape_time_limit:
			escape_time_expired = true
			for c in controllers:
				if not c.retired:
					c.finish("timeout")
	if reshuffle_pending and not drill:
		reshuffle()
	if drill and drill_live and not drill_complete:
		drill_tick(delta)
	if training or controllers.is_empty():
		return
	frame += 1
	if headless and not drill and frame % REPORT_FRAMES == 0:
		print_progress()
	if not stagger and frame % action_repeat != 0:
		return
	var step_started := Time.get_ticks_usec()
	for c in controllers.duplicate():
		if c.retired:
			continue
		if stagger and (frame + maxi(c.slot, 0)) % action_repeat != 0:
			continue
		if c.slot == player_slot:
			c.set_player_action(player_move, player_sprint)
			continue
		var move
		if driver == Driver.POLICY and policy:
			if not policy_fits(c):
				move = c.guide_action()
			else:
				move = c.policy_action(policy)
		else:
			move = c.guide_action()
		c.set_action({"move": move})
	step_ms = lerpf(step_ms, float(Time.get_ticks_usec() - step_started) / 1000.0, 0.1)


func print_progress() -> void:
	var episodes = 0
	var exits = 0
	var descended = 0
	var active = 0
	for c in controllers:
		episodes += c.episodes_done
		exits += c.successes
		descended += c.total_descended
		if not c.dormant and not c.retired:
			active += 1
	var per_floor = {}
	var counts = agents_per_floor()
	for fi in counts:
		per_floor[fi + 1] = counts[fi]
	print("[standalone] frame %d driver %s building %s episodes %d exits %d floors_descended %d on_stairs %d active %d agents_per_floor %s curriculum %s" % [
		frame, driver_name(), building_path.get_file(), episodes, exits, descended, stair_agents.size(), active, str(per_floor), curriculum.describe()])


func policy_fits(c) -> bool:
	if policy == null:
		return false
	var expected = policy.obs_size
	if expected <= 0 and "layers" in policy and not policy.layers.is_empty() and not policy.layers[0].weight.is_empty():
		expected = policy.layers[0].weight[0].size()
	if produced_obs_size <= 0:
		produced_obs_size = int(c.get_script().get_script_constant_map().get("OBS_SIZE", -1))
		if produced_obs_size <= 0:
			produced_obs_size = c.get_obs().obs.size()
	var produced = produced_obs_size
	if expected == produced:
		return true
	if expected == 269 and produced == 270 and policy.is_recurrent() and not policy.has_plasticity():
		return true
	push_warning("Policy %s expects %d observations but agents produce %d; retrain with rl_train.py. Using the guide instead." % [policy.source, expected, produced])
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


func restart_drill() -> void:
	if not drill or controllers.is_empty():
		return
	drill_force_new = true
	for c in controllers:
		c.needs_reset = true


func drill_limit_seconds() -> float:
	if escape_time_limit > 0.0:
		return escape_time_limit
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
		if a.retired or a.dormant or a.agent.fallen:
			continue
		var ia = a.get_instance_id()
		var pa = a.agent.plane_position()
		var ya = a.agent.global_position.y
		var reach = a.agent.RADIUS * 2.0 + reach_extra
		var y_limit = a.agent.HALF_HEIGHT * 1.5
		for b in perceivable(a):
			if b == a or b.retired or b.dormant or b.agent.fallen or b.get_instance_id() <= ia:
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
	if drill_all_retired():
		close_drill()


func close_drill() -> void:
	if drill_complete:
		return
	drill_complete = true
	var report = drill_snapshot()
	drill_report_cache = report
	if sim_link == null:
		write_drill_file(report)
	print("[drill] %s  evacuated %d/%d (%.1f%%)  time %.2fs  last out %.2fs  stumbles %d  collisions %d  floors descended %d" % [
		report["ended"], report["evacuated"], report["agents"], report["evacuated_pct"],
		report["evacuation_time_s"], report["last_out_s"], report["stumbles"], report["collisions"], report["floors_descended"]])
	for row in report["per_floor"]:
		print("[drill]   start floor %d: %d/%d out (%.1f%%), last out %.2fs, floors descended %d" % [row["floor"], row["evacuated"],
			row["spawned"], row["evacuated_pct"], row["max_time_s"], row["floors_descended"]])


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
	var adr_peaks := []
	var adr_means := []
	for c in controllers:
		if c.adrenaline_ticks > 0:
			adr_peaks.append(c.adrenaline_peak)
			adr_means.append(c.adrenaline_sum / float(c.adrenaline_ticks))
	return {
		"drill": true,
		"runs": 1,
		"adrenaline_mean": round3(mean_of(adr_means)) if not adr_means.is_empty() else 0.0,
		"adrenaline_peak_max": round3(max_of(adr_peaks)) if not adr_peaks.is_empty() else 0.0,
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
		"building": building_path,
		"rotation": round3(building_rotation),
		"mirror": building_mirror,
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
	get_tree().change_scene_to_file.call_deferred(MAIN_SCENE)


func start_sim_link() -> void:
	if not args.has("sim_link") or sim_link != null:
		return
	sim_link = SimLinkScript.new()
	sim_link.name = "SimLink"
	add_child(sim_link)
	sim_link.setup(self, args)


func reset_simulation() -> void:
	escape_timer = 0.0
	escape_time_expired = false
	crush_incidents = 0
	clear_training_randomization(true)
	fire_grid.clear()
	restore_walls()
	set_building_theme("default")
	apply_training_randomization()
	if drill:
		restart_drill()
		return
	for c in controllers:
		c.needs_reset = true


static func clean_color(raw):
	if raw is Array and raw.size() >= 3:
		var c := Color(float(raw[0]), float(raw[1]), float(raw[2]))
		if c.r >= 0.0 and c.r <= 1.0 and c.g >= 0.0 and c.g <= 1.0 and c.b >= 0.0 and c.b <= 1.0:
			return [c.r, c.g, c.b]
	return null


func clean_objects(list: Array) -> Array:
	var clean = []
	for o in list:
		if not o is Dictionary:
			continue
		var size = o.get("size")
		var pos = o.get("pos")
		var rot = float(o.get("rot", 0.0))
		if not size is Vector3 or not pos is Vector3 or not size.is_finite() or not pos.is_finite() or not is_finite(rot):
			continue
		var kind := str(o.get("kind", "box"))
		var dir = o.get("dir", Vector2.ZERO)
		var clean_dir: Vector2 = dir if dir is Vector2 and dir.is_finite() else Vector2.ZERO
		var entry := {"id": str(o.get("id", clean.size())), "kind": kind, "size": size.clamp(Vector3.ONE * 0.05, Vector3.ONE * 40.0), "pos": pos, "rot": rot, "dir": clean_dir}
		var col = clean_color(o.get("color", null))
		if col is Array:
			entry["color"] = col
		clean.append(entry)
	return clean


func apply_user_objects(list: Array) -> Dictionary:
	user_objects = clean_objects(list)
	if nav == null:
		return {"count": user_objects.size(), "changed": [], "cells": {}, "msec": 0, "evicted": 0}
	build_object_colliders()
	build_object_decor()
	rebuild_exit_signs()
	var result = nav.set_objects(user_objects)
	result["count"] = user_objects.size()
	result["signs"] = exit_signs.size()
	result["evicted"] = evict_agents()
	return result


func merge_user_object(list: Array, raw) -> Array:
	var cleaned := clean_objects([raw])
	if cleaned.is_empty():
		return list
	var o: Dictionary = cleaned[0]
	var out := []
	var replaced := false
	for e in list:
		if e is Dictionary and str(e.get("id", "")) == o.id:
			out.append(o)
			replaced = true
		else:
			out.append(e)
	if not replaced:
		out.append(o)
	return out


func update_user_object(raw) -> Dictionary:
	return apply_user_objects(merge_user_object(user_objects, raw))


func build_object_decor() -> void:
	clear_root(object_decor_root)
	object_decor_root = null
	if headless:
		return
	object_decor_root = Node3D.new()
	object_decor_root.name = "UserObjectDecor"
	add_child(object_decor_root)
	for o in user_objects:
		if str(o.get("kind", "box")) != "exit_sign":
			continue
		var sign_node := make_exit_sign()
		if o.has("color"):
			tint_exit_sign(sign_node, Color(float(o.color[0]), float(o.color[1]), float(o.color[2])))
		sign_node.position = o.pos
		sign_node.rotation.y = float(o.rot)
		object_decor_root.add_child(sign_node)


func build_object_colliders() -> void:
	clear_root(object_root)
	object_root = Node3D.new()
	object_root.name = "UserObjects"
	add_child(object_root)
	for o in user_objects:
		if str(o.get("kind", "box")) == "exit_sign":
			continue
		var poly = NavGrid.object_polygon(o.pos, o.size, o.rot)
		for fi in nav.object_floors(o.pos, o.size):
			var f = nav.floors[fi]
			var body = StaticBody3D.new()
			body.collision_layer = wall_mask(fi)
			body.collision_mask = 0
			body.set_meta("user_object", o.id)
			body.add_child(prism_shape(poly, f.y + WALL_BOTTOM, f.y + WALL_TOP))
			object_root.add_child(body)


func evict_agents() -> int:
	var moved = 0
	for c in controllers:
		if c.retired or c.dormant or c.stair != null or c.nav_floor == null:
			continue
		var f = c.nav_floor
		var p: Vector2 = c.agent.plane_position()
		if not nav.object_blocked(f, nav.cell_at(p)) and not inside_object(c.floor_index, p, AgentScript.RADIUS):
			continue
		var idx = nav.nearest_walkable(f, p)
		if idx < 0:
			continue
		var to = nav.center(idx)
		c.agent.global_position = Vector3(to.x, c.agent.global_position.y, to.y)
		c.agent.velocity = Vector3.ZERO
		moved += 1
	return moved


func inside_object(floor_index: int, p: Vector2, radius: float) -> bool:
	for o in user_objects:
		if str(o.get("kind", "box")) == "exit_sign":
			continue
		if not floor_index in nav.object_floors(o.pos, o.size):
			continue
		var local = (p - Vector2(o.pos.x, o.pos.z)).rotated(o.rot)
		if abs(local.x) < o.size.x * 0.5 + radius and abs(local.y) < o.size.z * 0.5 + radius:
			return true
	return false


func sim_layout() -> Dictionary:
	var floor_rows = []
	var all_exits = []
	var blocked_indices = []
	var stairs_rows = []
	var ground_idx = 0
	if nav != null:
		ground_idx = nav.ground
		for f in nav.floors:
			var exits = []
			for e in f.exits:
				exits.append(Vector3(e.x, f.y, e.y))
			floor_rows.append({"index": f.index, "y": f.y, "exits": exits})
		if not nav.floors.is_empty():
			var g = nav.floors[nav.ground]
			for e in g.all_exits:
				all_exits.append(Vector3(e.x, g.y, e.y))
			blocked_indices = g.blocked_indices.duplicate()
		stairs_rows = stair_rows()
	return {"building": building_path.get_file(), "floors": floor_rows, "multifloor": nav != null and nav.multifloor,
		"agents": controllers.size(), "driver": driver_name(), "drill": drill, "policy": policy != null,
		"ground": ground_idx, "all_exits": all_exits, "blocked_exits": blocked_indices, "stairs": stairs_rows,
		"time_limit_s": escape_time_limit, "knowledge_weights": knowledge_weights.duplicate(),
		"walls": loader.wall_segment_count() if loader != null else 0, "breached_walls": breached_wall_ids(), "theme": building_theme}


func stair_rows() -> Array:
	var rows := []
	if nav == null:
		return rows
	for s in nav.stairs:
		rows.append({
			"kind": s.kind, "lo": s.lo, "hi": s.hi,
			"start": s.point(0.0, 0.0), "u": s.u, "across": s.across,
			"run": s.run, "width": s.width, "z0": s.z0, "z1": s.z1, "slope": s.slope,
		})
	return rows


func agent_record(c) -> Array:
	var a = c.agent
	var gp: Vector3 = a.global_position
	var evacuated: bool = c.retired and c.last_result == "exit"
	var flags = 0
	if a.sprinting:
		flags |= SimWire.FLAG_SPRINTING
	if a.exhausted:
		flags |= SimWire.FLAG_EXHAUSTED
	if a.fallen:
		flags |= SimWire.FLAG_FALLEN
	if a.slow:
		flags |= SimWire.FLAG_SLOW
	if c.stair != null:
		flags |= SimWire.FLAG_ON_STAIR
	if evacuated:
		flags |= SimWire.FLAG_EVACUATED
	if c.retired:
		flags |= SimWire.FLAG_RETIRED
	if c.dormant:
		flags |= SimWire.FLAG_DORMANT
	var state = SimWire.STATE_MOVING
	if c.dormant:
		state = SimWire.STATE_DORMANT
	elif evacuated:
		state = SimWire.STATE_EVACUATED
	elif c.retired:
		state = SimWire.STATE_OUT
	elif a.fallen:
		state = SimWire.STATE_STUMBLED
	elif a.exhausted:
		state = SimWire.STATE_EXHAUSTED
	elif a.sprinting:
		state = SimWire.STATE_RUNNING
	elif a.current_speed() <= 0.25:
		state = SimWire.STATE_IDLE
	return [c.slot, gp.x, gp.y, gp.z, a.yaw, c.floor_index, a.current_speed(), a.stamina, state, flags, c.knowledge,
		a.walk_speed, c.object_ray_distance]


func sim_snapshot() -> Dictionary:
	var data = PackedFloat32Array()
	var active = 0
	var evacuated = 0
	var out = 0
	var sighted = 0
	var exits_total = 0
	for c in controllers:
		data.append_array(agent_record(c))
		exits_total += c.successes
		if c.object_ray_distance >= 0.0 and not c.retired and not c.dormant:
			sighted += 1
		if c.retired and c.last_result == "exit":
			evacuated += 1
		elif c.retired:
			out += 1
		elif not c.dormant:
			active += 1
	var pinned_n := 0
	var fallen_n := 0
	var casualties_n := 0
	var stumble_n := 0
	var escapes := []
	for c in controllers:
		if not c.retired and not c.dormant and c.agent.fallen and c.agent.pinned:
			pinned_n += 1
		if not c.retired and not c.dormant and c.agent.fallen:
			fallen_n += 1
		if c.retired and c.last_result == "fire":
			casualties_n += 1
		if not c.dormant:
			stumble_n += c.stumbles
		if c.retired and c.last_result == "exit":
			escapes.append([c.slot, round3(c.drill_exit_time if c.drill_exit_time >= 0.0 else drill_time), c.start_floor])
	var fcounts: Dictionary = fire_grid.counts()
	var total_n := controllers.size()
	var escaped_pct := round3(100.0 * float(evacuated) / float(total_n)) if total_n > 0 else 0.0
	var blocked_list: Array = nav.floors[nav.ground].blocked_indices.duplicate() if nav != null and not nav.floors.is_empty() else []
	var stats = {"t": drill_time if drill else sim_time, "sim_time": sim_time, "agents": total_n, "active": active,
		"evacuated": evacuated, "out": out, "exits_total": exits_total, "per_floor": agents_per_floor(),
		"objects": user_objects.size(), "exit_signs": exit_signs.size(), "object_sight": sighted, "drill": drill, "drill_complete": drill_complete,
		"paused": get_tree().paused, "speed": Engine.time_scale, "driver": driver_name(),
		"blocked_exits": blocked_list, "time_limit_s": escape_time_limit, "time_remaining_s": round3(escape_time_remaining()),
		"time_expired": escape_time_expired, "escaped_pct": escaped_pct, "knowledge_weights": knowledge_weights.duplicate(),
		"crush_incidents": crush_incidents, "pinned_agents": pinned_n, "fallen": fallen_n, "casualties": casualties_n,
		"stumbles": stumble_n, "escapes": escapes, "inspect": inspect_snapshot(),
		"fire_count": int(fcounts.get("fire", 0)), "smoke_count": int(fcounts.get("smoke", 0)),
		"fire_cells": fire_grid.active_cells(64), "memory_loss": memory_loss_enabled, "player_slot": player_slot, "attention": attention_snapshot(),
		"breached_walls": breached_wall_ids(), "step_ms": round3(step_ms), "theme": building_theme}
	return {"stats": stats, "agents": data}


func set_attention_slot(slot_idx: int) -> void:
	attention_slot = slot_idx


func focus_controller():
	if attention_slot >= 0 and attention_slot < controllers.size():
		var c = controllers[attention_slot]
		if not c.dormant and not c.retired:
			return c
	for c in controllers:
		if not c.dormant and not c.retired:
			return c
	return null


func inspect_snapshot() -> Dictionary:
	var c = focus_controller()
	if c == null:
		return {"slot": -1}
	var a = c.agent
	return {"slot": c.slot, "profile": a.profile_name, "adrenaline": round3(a.adrenaline), "stamina": round3(a.stamina),
		"pinned": a.pinned, "fallen": a.fallen, "stumbles": c.stumbles, "knowledge": c.knowledge_name()}


func attention_snapshot() -> Dictionary:
	var target_ctrl = focus_controller()
	if target_ctrl == null:
		return {"slot": -1, "origin": [], "links": []}
	var gp: Vector3 = target_ctrl.agent.global_position
	return {"slot": target_ctrl.slot, "origin": [round3(gp.x), round3(gp.y + 0.9), round3(gp.z)], "links": target_ctrl.last_attention_links.duplicate()}


func probe(floor_index: int, p: Vector2, to = null) -> Dictionary:
	if nav == null or floor_index < 0 or floor_index >= nav.floors.size():
		return {"ok": false}
	var f = nav.floors[floor_index]
	var idx = nav.cell_at(p)
	var d = nav.distance_at(f, p)
	var result = {"ok": true, "floor": floor_index, "walkable": idx >= 0 and f.walkable(idx),
		"object_blocked": nav.object_blocked(f, idx), "distance": d if d < INF else -1.0}
	if to is Vector2:
		var from3 = Vector3(p.x, f.y + AgentScript.HALF_HEIGHT + 0.2, p.y)
		var query = PhysicsRayQueryParameters3D.create(from3, Vector3(to.x, from3.y, to.y), wall_mask(floor_index) | door_mask(floor_index))
		var hit = get_world_3d().direct_space_state.intersect_ray(query)
		result["ray_hit"] = not hit.is_empty()
		result["ray_distance"] = from3.distance_to(hit.position) if not hit.is_empty() else -1.0
		result["ray_object"] = str(hit.collider.get_meta("user_object")) if not hit.is_empty() and hit.collider.has_meta("user_object") else ""
	return result


func use_guide(guide: bool) -> void:
	driver = Driver.GUIDE if guide or policy == null else Driver.POLICY


func set_knowledge_split(familiar: float, partial: float, unfamiliar: float) -> void:
	var a := maxf(familiar, 0.0)
	var b := maxf(partial, 0.0)
	var c := maxf(unfamiliar, 0.0)
	var total := a + b + c
	if total <= 0.0:
		knowledge_weights = [0.14, 0.85, 0.01]
		return
	knowledge_weights = [a / total, b / total, c / total]


func set_time_limit(seconds: float) -> void:
	escape_time_limit = maxf(seconds, 0.0)
	escape_timer = 0.0
	escape_time_expired = false


func escape_time_remaining() -> float:
	if escape_time_limit <= 0.0:
		return -1.0
	var elapsed := drill_time if drill else escape_timer
	return maxf(escape_time_limit - elapsed, 0.0)


func escape_time_urgency() -> float:
	if escape_time_limit <= 0.0:
		return 0.0
	var rem := escape_time_remaining()
	var frac := rem / maxf(escape_time_limit, 0.1)
	if frac >= 0.5:
		return 0.0
	var linear := clampf((0.5 - frac) / 0.5, 0.0, 1.0)
	if rem <= 10.0:
		linear = maxf(linear, clampf(1.0 - rem / 10.0, 0.0, 1.0))
	return linear


func toggle_exit(exit_index: int) -> Dictionary:
	if nav == null:
		return {"ok": false, "blocked": []}
	var res: Dictionary = nav.toggle_exit_blocked(exit_index)
	if res.get("ok", false):
		build_blocked_exit_colliders()
		rebuild_exit_signs()
		build_decor()
		for c in controllers:
			c.update_exit_targets()
	return res


func set_blocked_exits(indices: Array) -> Dictionary:
	if nav == null:
		return {"ok": false, "blocked": []}
	var res: Dictionary = nav.apply_blocked_indices(indices)
	if res.get("ok", false):
		build_blocked_exit_colliders()
		rebuild_exit_signs()
		build_decor()
		for c in controllers:
			c.update_exit_targets()
	return res


func spawn_per_floor(counts: Dictionary, replace_existing := true) -> Dictionary:
	if training or nav == null:
		return {"ok": false, "spawned": 0}
	if replace_existing:
		for c in controllers.duplicate():
			remove_agent(c)
	var spawned := 0
	var per_floor := {}
	for key in counts:
		var fi := int(key)
		var want := maxi(int(counts[key]), 0)
		if fi < 0 or fi >= nav.floors.size() or want <= 0:
			continue
		var placed := 0
		for _k in want:
			if controllers.size() >= MAX_AGENTS:
				break
			var spot := random_spawn_on(fi)
			if spot.is_empty():
				break
			var c = add_agent(fi, spot.position)
			if c != null:
				placed += 1
				spawned += 1
		per_floor[fi] = placed
	escape_timer = 0.0
	escape_time_expired = false
	if drill:
		drill_force_new = true
		ensure_drill_live()
	return {"ok": true, "spawned": spawned, "per_floor": per_floor}


func rebuild_exit_signs() -> void:
	exit_signs = []
	if nav == null:
		return
	for o in user_objects:
		if str(o.get("kind", "box")) != "exit_sign":
			continue
		var p2 := Vector2(o.pos.x, o.pos.z)
		var best_f := sign_floor(o.pos.y)
		var d: Vector2 = o.get("dir", Vector2.ZERO)
		var explicit := d.length_squared() >= 0.01
		if explicit:
			d = d.normalized()
		else:
			d = sign_route_heading(best_f, p2, Vector2(cos(-o.rot), sin(-o.rot)))
		exit_signs.append({"id": o.id, "floor": best_f, "pos": p2, "dir": d, "explicit": explicit, "mount_y": o.pos.y})


func sign_floor(mount_y: float) -> int:
	var best_f := 0
	var best_dy := INF
	for f in nav.floors:
		var dy := absf((mount_y - EXIT_SIGN_MOUNT) - f.y)
		if dy < best_dy:
			best_dy = dy
			best_f = f.index
	return best_f


func sign_route_heading(floor_index: int, from: Vector2, fallback: Vector2) -> Vector2:
	if nav == null or floor_index < 0 or floor_index >= nav.floors.size():
		return fallback.normalized() if fallback.length_squared() > 0.0001 else Vector2.ZERO
	var idx: int = nav.cell_at(from)
	var probe := from
	if idx < 0 or not nav.floors[floor_index].walkable(idx):
		var near: int = nav.nearest_walkable(nav.floors[floor_index], from)
		if near >= 0:
			probe = nav.center(near)
	var wp: Vector2 = nav.route_waypoint(floor_index, probe, null, 8)
	var delta := wp - from
	if delta.length() > 0.05:
		return delta.normalized()
	return fallback.normalized() if fallback.length_squared() > 0.0001 else Vector2.ZERO


func apply_scenario_preset(preset_name: String) -> Dictionary:
	if nav == null:
		return {"ok": false, "message": "No building loaded"}
	var usable: Array = nav.usable_floors()
	if usable.is_empty():
		return {"ok": false, "message": "No usable floors"}
	var counts := {}
	if preset_name in SCENARIO_PRESETS:
		set_building_theme("backrooms" if preset_name == "backrooms" else "default")
	match preset_name:
		"backrooms":
			set_blocked_exits([])
			fire_grid.clear()
			apply_user_objects([])
			set_knowledge_split(BACKROOMS_KNOWLEDGE[0], BACKROOMS_KNOWLEDGE[1], BACKROOMS_KNOWLEDGE[2])
			set_time_limit(BACKROOMS_TIME_LIMIT)
			for fi in usable:
				counts[fi] = BACKROOMS_PER_FLOOR
			spawn_per_floor(counts, true)
			return {"ok": true, "message": "Preset: The Backrooms (Level 0, lost unfamiliar wanderers, 120s)", "blocked": [], "theme": building_theme}
		"office_fire":
			set_blocked_exits([])
			fire_grid.clear()
			var f_ign: int = usable[0]
			var ign_spot: Dictionary = random_spawn_on(f_ign)
			if not ign_spot.is_empty():
				fire_grid.ignite(f_ign, ign_spot.position, 1.4)
			if usable.size() >= 2:
				var f_top: int = usable[-1]
				var top_spot: Dictionary = random_spawn_on(f_top)
				if not top_spot.is_empty():
					fire_grid.ignite(f_top, top_spot.position, 1.2)
			set_time_limit(90.0)
			for fi in usable:
				counts[fi] = 4
			spawn_per_floor(counts, true)
			return {"ok": true, "message": "Preset: Office Fire (spreading fire & smoke, 90s)", "blocked": []}
		"blocked_exit":
			var g = nav.floors[nav.ground]
			if g.all_exits.size() > 1:
				set_blocked_exits([0])
			else:
				set_blocked_exits([])
			set_time_limit(90.0)
			for fi in usable:
				counts[fi] = 4
			spawn_per_floor(counts, true)
			return {"ok": true, "message": "Preset: Blocked Exit (hidden blockage, 90s)", "blocked": nav.floors[nav.ground].blocked_indices.duplicate()}
		"stair_crush":
			set_blocked_exits([])
			set_time_limit(90.0)
			var top_f: int = usable[-1]
			counts[top_f] = min(14, MAX_AGENTS)
			if usable.size() >= 2:
				counts[usable[usable.size() - 2]] = 8
			spawn_per_floor(counts, true)
			return {"ok": true, "message": "Preset: Stair Crush (upper-floor crowd, 90s)", "blocked": []}
		"timed_evac":
			set_blocked_exits([])
			set_time_limit(60.0)
			for fi in usable:
				counts[fi] = 5
			spawn_per_floor(counts, true)
			return {"ok": true, "message": "Preset: Timed Evacuation (60s limit)", "blocked": []}
		"furnished_signs":
			set_blocked_exits([])
			set_time_limit(90.0)
			var objs := []
			var oid := 1
			for fi in usable:
				var f = nav.floors[fi]
				var sign_spot := random_spawn_on(fi)
				if not sign_spot.is_empty():
					var sp: Vector2 = sign_spot.position
					objs.append({"id": "preset_sign_%d" % oid, "kind": "exit_sign", "size": EXIT_SIGN_SIZE, "pos": Vector3(sp.x, f.y + EXIT_SIGN_MOUNT, sp.y), "rot": 0.0, "dir": Vector2.ZERO})
					oid += 1
				for kind_spec in [["table", Vector3(1.4, 0.78, 0.8)], ["chair", Vector3(0.55, 0.85, 0.55)], ["lamp", Vector3(0.42, 1.75, 0.42)]]:
					var fspot := random_spawn_on(fi)
					if not fspot.is_empty():
						var fp: Vector2 = fspot.position
						var sz: Vector3 = kind_spec[1]
						objs.append({"id": "preset_%s_%d" % [kind_spec[0], oid], "kind": kind_spec[0], "size": sz, "pos": Vector3(fp.x, f.y + sz.y * 0.5, fp.y), "rot": 0.0, "dir": Vector2.ZERO})
						oid += 1
				counts[fi] = 4
			apply_user_objects(objs)
			spawn_per_floor(counts, true)
			return {"ok": true, "message": "Preset: Furnished + Exit Signs (%d objects)" % objs.size(), "blocked": []}
	return {"ok": false, "message": "Unknown preset: %s" % preset_name}


func set_building_theme(theme_name: String) -> String:
	var t: String = BuildingLoader.clean_theme(theme_name)
	if t == building_theme:
		return t
	if t == "backrooms":
		theme_saved_weights = knowledge_weights.duplicate()
	elif theme_saved_weights.size() == 3:
		knowledge_weights = theme_saved_weights.duplicate()
		theme_saved_weights = []
	building_theme = t
	if loader != null:
		loader.building_theme = t
	return t


func ignite_fire(floor_index: int, pos := Vector2.INF) -> Dictionary:
	if nav == null or floor_index < 0 or floor_index >= nav.floors.size():
		return {"ok": false}
	var target := pos
	if not target.is_finite():
		var spot := random_spawn_on(floor_index)
		if spot.is_empty():
			return {"ok": false}
		target = spot.position
	var ok: bool = fire_grid.ignite(floor_index, target, 1.3)
	return {"ok": ok, "floor": floor_index, "pos": target}


func clear_fire() -> void:
	fire_grid.clear()


func set_memory_loss(enabled: bool, strength := 0.35) -> void:
	memory_loss_enabled = enabled
	memory_loss_strength = clampf(strength, 0.0, 1.0)


func set_player_control(slot: int, move: Vector2, sprint: bool) -> void:
	player_slot = slot
	player_move = move.limit_length(1.0) if move.is_finite() else Vector2.ZERO
	player_sprint = sprint


func breached_wall_ids() -> Array:
	return loader.breached_wall_ids() if loader != null else []


func wall_result(ok: bool, reason := "") -> Dictionary:
	if not ok:
		return {"ok": false, "breached": breached_wall_ids(), "reason": reason, "changed": [], "msec": 0}
	var res: Dictionary = nav.set_breached_walls(breached_wall_ids())
	for c in controllers:
		if not c.retired and c.nav_floor != null:
			c.update_exit_targets()
	rebuild_exit_signs()
	res["ok"] = true
	res["reason"] = reason
	return res


func breach_wall(wall_seg_id: int) -> Dictionary:
	if nav == null or loader == null:
		return wall_result(false, "No building loaded")
	if loader.is_wall_breached(wall_seg_id):
		return wall_result(false, "Wall %d is already breached" % wall_seg_id)
	if not loader.breach_wall_segment(wall_seg_id):
		return wall_result(false, "Wall %d cannot be breached" % wall_seg_id)
	return wall_result(true)


func restore_wall(wall_seg_id: int) -> Dictionary:
	if nav == null or loader == null:
		return wall_result(false, "No building loaded")
	if not loader.restore_wall_segment(wall_seg_id):
		return wall_result(false, "Wall %d is not breached" % wall_seg_id)
	return wall_result(true)


func restore_walls() -> Dictionary:
	if nav == null or loader == null:
		return wall_result(false, "No building loaded")
	var had: bool = not loader.breached_wall_ids().is_empty() or not nav.breached_walls.is_empty()
	loader.restore_all_walls()
	if not had:
		return {"ok": true, "breached": [], "reason": "", "changed": [], "msec": 0}
	return wall_result(true)


func set_breached_walls(ids: Array) -> Dictionary:
	if nav == null or loader == null:
		return wall_result(false, "No building loaded")
	loader.set_breached_walls(ids)
	return wall_result(true)


func ensure_optimizer():
	if nav == null:
		return null
	if optimizer == null or not is_instance_valid(optimizer) or optimizer.nav != nav:
		reset_optimizer()
		optimizer = OptimizerScript.new()
		add_child(optimizer)
		optimizer.setup(nav, loader, self, self, loader)
		optimizer.occupants = maxf(float(controllers.size()), OptimizerScript.DEFAULT_OCCUPANTS)
	return optimizer


func reset_optimizer() -> void:
	if optimizer != null and is_instance_valid(optimizer):
		optimizer.host = null
		optimizer.clear_pins()
		optimizer.queue_free()
	optimizer = null


func optimizer_edit(op: String, spec: Dictionary) -> Dictionary:
	var opt = ensure_optimizer()
	if opt == null:
		return {"ok": false, "reason": "No building loaded"}
	match op:
		"apply":
			var res: Dictionary = opt.apply_spec(spec)
			res.erase("edit")
			return res
		"undo":
			return {"ok": opt.undo()}
		"revert":
			return {"ok": true, "count": opt.revert_all()}
	return {"ok": false, "reason": "Unknown optimizer op %s" % op}


func optimizer_shares_nav() -> bool:
	return true


func optimizer_props() -> Array:
	return user_objects.duplicate(true)


func optimizer_remove_prop(id: String) -> Dictionary:
	var keep := []
	var saved := {}
	for o in user_objects:
		if str(o.get("id", "")) == id and saved.is_empty():
			saved = o.duplicate(true)
		else:
			keep.append(o)
	if saved.is_empty():
		return {}
	apply_user_objects(keep)
	return saved


func optimizer_restore_prop(saved: Dictionary) -> String:
	var list := user_objects.duplicate(true)
	list.append(saved)
	apply_user_objects(list)
	return str(saved.get("id", ""))


func optimizer_add_sign(pos: Vector3, rot: float) -> String:
	var id := "opt_sign_%d" % Time.get_ticks_usec()
	var list := user_objects.duplicate(true)
	list.append({"id": id, "kind": "exit_sign", "size": Vector3(0.48, 0.24, 0.06), "pos": pos, "rot": rot, "dir": Vector2.ZERO})
	apply_user_objects(list)
	return id


func optimizer_after_edit(_edit, _undone: bool) -> void:
	for c in controllers:
		c.update_exit_targets()
	build_blocked_exit_colliders()
	rebuild_exit_signs()
	build_decor()


func curriculum_allows(min_level: int) -> bool:
	if curriculum == null or not curriculum.enabled:
		return true
	return curriculum.level >= min_level


func clear_training_randomization(restore_grid := true) -> void:
	if not train_sign_ids.is_empty():
		var keep := []
		for o in user_objects:
			if not (str(o.get("id", "")) in train_sign_ids):
				keep.append(o)
		user_objects = keep
		train_sign_ids = []
		if restore_grid and nav != null:
			rebuild_exit_signs()
			if not headless:
				build_object_decor()
	if train_fire_active:
		train_fire_active = false
		if restore_grid and fire_grid != null:
			fire_grid.clear()
	if not train_breach_ids.is_empty():
		train_breach_ids = []
		if restore_grid and loader != null and nav != null:
			restore_walls()


func apply_training_randomization() -> Dictionary:
	var summary := {"breaches": 0, "signs": 0, "fires": 0}
	if nav == null or loader == null:
		return summary
	var usable: Array = nav.usable_floors()
	if usable.is_empty():
		return summary
	if train_breach_prob > 0.0 and curriculum_allows(TRAIN_BREACH_MIN_LEVEL) and rng.randf() < train_breach_prob:
		summary["breaches"] = apply_train_breaches(usable)
	if train_signs_prob > 0.0 and curriculum_allows(TRAIN_SIGNS_MIN_LEVEL) and rng.randf() < train_signs_prob:
		summary["signs"] = apply_train_signs(usable)
	if train_fire_prob > 0.0 and curriculum_allows(TRAIN_FIRE_MIN_LEVEL) and rng.randf() < train_fire_prob:
		summary["fires"] = apply_train_fires(usable)
	return summary


func apply_train_breaches(usable: Array) -> int:
	loader.ensure_wall_registry()
	var usable_set := {}
	for fi in usable:
		usable_set[int(fi)] = true
	var cands := []
	for seg in loader.wall_segments:
		if not seg.valid or not seg.is_interior:
			continue
		if not usable_set.has(int(seg.floor)):
			continue
		if loader.is_wall_breached(int(seg.id)):
			continue
		if seg.p0.distance_to(seg.p1) < 0.8:
			continue
		cands.append(int(seg.id))
	if cands.is_empty():
		return 0
	var want := mini(rng.randi_range(1, 2), cands.size())
	var done_cnt := 0
	for _k in want:
		if cands.is_empty():
			break
		var pick_i := rng.randi() % cands.size()
		var seg_id: int = cands[pick_i]
		cands.remove_at(pick_i)
		var res := breach_wall(seg_id)
		if res.get("ok", false):
			train_breach_ids.append(seg_id)
			done_cnt += 1
	return done_cnt


func apply_train_signs(usable: Array) -> int:
	var want := rng.randi_range(2, 4)
	var placed := []
	for _attempt in want * 12:
		if placed.size() >= want:
			break
		var fi: int = usable[rng.randi() % usable.size()]
		var f = nav.floors[fi]
		var idx: int = nav.pick_spawn(f, INF, 0.0, rng)
		if idx < 0:
			continue
		var p2: Vector2 = nav.center(idx)
		if nav.building_distance(fi, p2) == INF:
			continue
		var too_close := false
		for prev in placed:
			if int(prev.floor) == fi and prev.pos.distance_to(p2) < 3.5:
				too_close = true
				break
		if too_close:
			continue
		var d := sign_route_heading(fi, p2, Vector2.RIGHT)
		if d.length_squared() < 0.01:
			continue
		var sid := "train_sign_%d_%d" % [builds, placed.size()]
		var obj := {
			"id": sid,
			"kind": "exit_sign",
			"size": Vector3(0.48, 0.24, 0.06),
			"pos": Vector3(p2.x, f.y + EXIT_SIGN_MOUNT, p2.y),
			"rot": atan2(-d.y, d.x),
			"dir": d,
		}
		user_objects.append(obj)
		train_sign_ids.append(sid)
		placed.append({"floor": fi, "pos": p2})
	if not placed.is_empty():
		rebuild_exit_signs()
		if not headless:
			build_object_decor()
	return placed.size()


func apply_train_fires(usable: Array) -> int:
	var want := rng.randi_range(1, 2)
	var ignited := 0
	var spots := []
	for _attempt in want * 16:
		if ignited >= want:
			break
		var fi: int = usable[rng.randi() % usable.size()]
		var f = nav.floors[fi]
		var idx: int = nav.pick_spawn(f, INF, 0.0, rng)
		if idx < 0:
			continue
		var p2: Vector2 = nav.center(idx)
		var far_agents := true
		for c in agents_on_floor(fi):
			if c.retired or c.dormant:
				continue
			if c.agent.plane_position().distance_to(p2) < TRAIN_FIRE_MIN_SPAWN_GAP:
				far_agents = false
				break
		if not far_agents:
			continue
		var near_exit := false
		for ex in open_exits(fi):
			if ex.distance_to(p2) < 2.5:
				near_exit = true
				break
		if near_exit and _attempt < want * 10:
			continue
		var near_prev := false
		for sp in spots:
			if int(sp.floor) == fi and sp.pos.distance_to(p2) < 3.5:
				near_prev = true
				break
		if near_prev:
			continue
		var res := ignite_fire(fi, p2)
		if res.get("ok", false):
			ignited += 1
			train_fire_active = true
			spots.append({"floor": fi, "pos": p2})
	return ignited
