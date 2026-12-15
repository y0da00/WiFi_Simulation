extends Node3D

signal world_rebuilt

const BuildingLoader = preload("res://building_loader.gd")
const NavGrid = preload("res://rl/nav_grid.gd")
const Curriculum = preload("res://rl/curriculum.gd")
const MlpPolicy = preload("res://rl/mlp_policy.gd")
const AgentScript = preload("res://rl/rl_agent.gd")
const ControllerScript = preload("res://rl/rl_controller.gd")
const ViewerScript = preload("res://rl/rl_viewer.gd")
const BuildingTransform = preload("res://rl/building_transform.gd")
const SimLinkScript = preload("res://rl/sim_link.gd")
const SimWire = preload("res://rl/sim_wire.gd")

const MAIN_SCENE = "res://node_3d.tscn"
const DEFAULT_POLICY_NAMES = ["Desktop/trained_agent_v5.json", "Desktop/trained_agent_v4.json"]
const POOL_ALL = ["res://buildings/1098.json", "res://buildings/2143.json", "res://buildings/6602.json", "res://server_data/draw/draw.json"]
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
const AGENT_COLORS = [Color(0.2, 0.75, 0.25), Color(0.25, 0.55, 0.95), Color(0.95, 0.55, 0.15), Color(0.8, 0.3, 0.85),
	Color(0.15, 0.8, 0.8), Color(0.9, 0.25, 0.3), Color(0.6, 0.6, 0.2), Color(0.5, 0.35, 0.9)]

enum Driver {POLICY, GUIDE, MANUAL}
const DRIVER_NAMES = ["trained policy", "guide (shortest path)", "manual (arrow keys, Shift sprints)"]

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
var perceive_buffer := []
var stagger := true

@onready var sync = $Sync


func _ready() -> void:
	args = parse_args()
	drill = flag_enabled("drill")
	headless = DisplayServer.get_name() == "headless"
	training = args.has("port") and not args.has("standalone")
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
		if not headless:
			viewer = ViewerScript.new()
			add_child(viewer)
			viewer.show_error(self, error)
		return
	load_policy()
	var count = clamp(int(args.get("agents", str(DEFAULT_AGENTS))), 1, MAX_AGENTS)
	roll_active_target(count)
	for i in count:
		spawn_agent(i)
	start_sim_link()
	if not headless:
		viewer = ViewerScript.new()
		viewer.name = "Viewer"
		add_child(viewer)
		viewer.setup(self)


func seed_rng() -> void:
	if args.has("env_seed"):
		rng.seed = hash("%s-%s" % [args.get("env_seed", "0"), args.get("port", "0")])
	else:
		rng.seed = hash("%s-%d-%d" % [args.get("port", "0"), Time.get_ticks_usec(), OS.get_process_id()])


func read_world_args() -> void:
	building_pool = parse_pool()
	rotate_mode = str(args.get("rotate", "0")).to_lower()
	mirror_mode = str(args.get("mirror", "0")).to_lower()
	block_exits = flag_enabled("block_exits")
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
	if args.has("buildings") and str(args["buildings"]).strip_edges() != "":
		var value = str(args["buildings"]).strip_edges()
		if value.to_lower() == "all":
			pool = POOL_ALL.duplicate()
		else:
			for part in value.split(",", false):
				var p = part.strip_edges()
				if p.to_lower() == "all":
					for q in POOL_ALL:
						if not q in pool:
							pool.append(q)
				elif p != "" and not p in pool:
					pool.append(p)
	if pool.is_empty():
		var fallback = BuildingLoader.building_path()
		if FileAccess.file_exists(fallback):
			pool = [fallback]
		else:
			pool = POOL_ALL.duplicate()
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
		build_colliders()
		build_decor()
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
		for poly in f.physics_blockers:
			for part in convex_parts(poly):
				if part.size() >= 3:
					walls.add_child(prism_shape(part, f.y + WALL_BOTTOM, f.y + WALL_TOP))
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
	var plate = box_mesh(parent, Vector3(0.7, 0.25, 0.04), Vector3(spot.x, y + EXIT_FRAME_HEIGHT + 0.25, spot.y), yaw, unshaded(color))
	plate.name = "ExitSign"
	sign_label(parent, text, Vector3(spot.x, y + EXIT_FRAME_HEIGHT + 0.6, spot.y), color)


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
	for attempt in 8:
		var fi = open[rng.randi() % open.size()]
		var idx = nav.pick_spawn(nav.floors[fi], curriculum.spawn_limit(), curriculum.spawn_minimum(), rng)
		if idx >= 0:
			var jitter = Vector2(rng.randf_range(-0.5, 0.5), rng.randf_range(-0.5, 0.5)) * NavGrid.CELL
			return {"floor": fi, "position": nav.center(idx) + jitter}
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
	for c in controllers.duplicate():
		if c.retired:
			continue
		if stagger and (frame + maxi(c.slot, 0)) % action_repeat != 0:
			continue
		var move
		if driver == Driver.MANUAL and viewer and c == viewer.controller():
			move = viewer.manual_move()
		elif driver == Driver.POLICY and policy:
			if not policy_fits(c):
				move = c.guide_action()
			else:
				move = c.policy_action(policy)
		else:
			move = c.guide_action()
		c.set_action({"move": move})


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
	if sim_link == null:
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
	get_tree().change_scene_to_file(MAIN_SCENE)


func start_sim_link() -> void:
	if not args.has("sim_link") or sim_link != null:
		return
	sim_link = SimLinkScript.new()
	sim_link.name = "SimLink"
	add_child(sim_link)
	sim_link.setup(self, args)


func reset_simulation() -> void:
	if drill:
		restart_drill()
		return
	for c in controllers:
		c.needs_reset = true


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
		clean.append({"id": str(o.get("id", clean.size())), "size": size.clamp(Vector3.ONE * 0.05, Vector3.ONE * 40.0), "pos": pos, "rot": rot})
	return clean


func apply_user_objects(list: Array) -> Dictionary:
	user_objects = clean_objects(list)
	if nav == null:
		return {"count": user_objects.size(), "changed": [], "cells": {}, "msec": 0, "evicted": 0}
	build_object_colliders()
	var result = nav.set_objects(user_objects)
	result["count"] = user_objects.size()
	result["evicted"] = evict_agents()
	return result


func build_object_colliders() -> void:
	clear_root(object_root)
	object_root = Node3D.new()
	object_root.name = "UserObjects"
	add_child(object_root)
	for o in user_objects:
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
		if not floor_index in nav.object_floors(o.pos, o.size):
			continue
		var local = (p - Vector2(o.pos.x, o.pos.z)).rotated(o.rot)
		if abs(local.x) < o.size.x * 0.5 + radius and abs(local.y) < o.size.z * 0.5 + radius:
			return true
	return false


func sim_layout() -> Dictionary:
	var floor_rows = []
	if nav != null:
		for f in nav.floors:
			var exits = []
			for e in f.exits:
				exits.append(Vector3(e.x, f.y, e.y))
			floor_rows.append({"index": f.index, "y": f.y, "exits": exits})
	return {"building": building_path.get_file(), "floors": floor_rows, "multifloor": nav != null and nav.multifloor,
		"agents": controllers.size(), "driver": driver_name(), "drill": drill, "policy": policy != null}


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
	var stats = {"t": drill_time if drill else sim_time, "sim_time": sim_time, "agents": controllers.size(), "active": active,
		"evacuated": evacuated, "out": out, "exits_total": exits_total, "per_floor": agents_per_floor(),
		"objects": user_objects.size(), "object_sight": sighted, "drill": drill, "drill_complete": drill_complete,
		"paused": get_tree().paused, "speed": Engine.time_scale, "driver": driver_name()}
	return {"stats": stats, "agents": data}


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
