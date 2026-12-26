extends Node3D

signal state_changed(new_state)

const BuildingLoader = preload("../building_loader.gd")
const NavGrid = preload("../rl/nav_grid.gd")
const ReNav = preload("re_nav.gd")
const RePlayer = preload("re_player.gd")
const ReEnemy = preload("re_enemy.gd")
const RePickup = preload("re_pickup.gd")
const ReHud = preload("re_hud.gd")
const ReAudio = preload("re_audio.gd")

const RES = "res:/" + "/"
const DEFAULT_BUILDING = RES + "buildings/1098.json"
const BUILDINGS = [
	["BUILDING 1098", RES + "buildings/1098.json"],
	["BUILDING 2143", RES + "buildings/2143.json"],
	["BUILDING 6602", RES + "buildings/6602.json"],
	["BG  NAG 26-1113", RES + "buildings_bg/nag_26-1113.json"],
]
const BUILDING_ARG = "--building="
const SEED_ARG = "--seed="

enum {LOADING, PLAYING, WON, LOST}
const STATE_NAMES = ["LOADING", "PLAYING", "WON", "LOST"]

const WALL_BOTTOM = 0.05
const WALL_TOP = 2.2
const EXIT_RANGE = 1.9
const EXIT_AUTO = 0.8
const LIGHTS_PER_FLOOR = 7
const LIGHT_SPACING = 3.6
const FIELD_STEPS = 320
const FIELD_SPAN = 1
const OBJECTIVE_FIND = "FIND THE EXIT KEYCARD (UPPER FLOOR)"
const OBJECTIVE_FIND_SINGLE = "FIND THE EXIT KEYCARD"
const OBJECTIVE_ESCAPE = "KEYCARD ACQUIRED - ESCAPE TO GROUND FLOOR EXIT"

const THEME = {
	"walls": {"color": Color(0.5, 0.48, 0.44), "rough": 0.95, "metal": 0.0, "grime": true},
	"railings": {"color": Color(0.17, 0.16, 0.15), "rough": 0.5, "metal": 0.6, "grime": false},
	"stairs": {"color": Color(0.36, 0.35, 0.34), "rough": 0.9, "metal": 0.0, "grime": true},
	"elevators": {"color": Color(0.22, 0.23, 0.25), "rough": 0.45, "metal": 0.55, "grime": false},
	"floors": {"color": Color(0.27, 0.23, 0.2), "rough": 0.62, "metal": 0.05, "grime": true},
	"ceilings": {"color": Color(0.32, 0.32, 0.3), "rough": 0.95, "metal": 0.0, "grime": true},
	"windows": {"color": Color(0.05, 0.08, 0.12, 0.5), "rough": 0.08, "metal": 0.8, "grime": false},
}

var autostart := true
var auto_step := true
var headless := false
var seed_override := -1
var state := LOADING
var loader
var nav
var rn
var world_root: Node3D
var dyn_root: Node3D
var level_nodes := []
var stair_report := {}
var plan_steps := 0
var synthetic_steps := 0
var collider_count := 0
var building_path := ""
var building_name := ""
var player
var hud
var env: Environment
var enemies := []
var pickups := []
var lights := []
var fx := []
var exit_point := Vector2.ZERO
var exit_inside := Vector2.ZERO
var exit_floor := 0
var exit_inward := Vector2.RIGHT
var exit_root: Node3D
var exit_lamp_mat: StandardMaterial3D
var exit_status: Label3D
var keycard_floor := 0
var has_keycard := false
var kills := 0
var elapsed := 0.0
var field_t := 0.0
var field_pos := Vector2.INF
var field_floor := -1
var field_age := 0.0
var end_delay := -1.0
var heartbeat_t := 0.0
var light_t := 0.0
var spawn_point := Vector2.ZERO
var spawn_yaw := 0.0
var rng := RandomNumberGenerator.new()
var grime_tex: NoiseTexture2D
var themed := {}
var paused := false
var sfx: AudioStreamPlayer
var interact_target := {}
var last_strike := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	headless = DisplayServer.get_name() == "headless"
	ensure_actions()
	setup_environment()
	dyn_root = Node3D.new()
	dyn_root.name = "Dynamic"
	add_child(dyn_root)
	player = RePlayer.new()
	add_child(player)
	sfx = AudioStreamPlayer.new()
	sfx.volume_db = -2.0
	add_child(sfx)
	hud = ReHud.new()
	add_child(hud)
	hud.build(BUILDINGS)
	hud.resume_requested.connect(resume)
	hud.restart_requested.connect(restart)
	hud.quit_requested.connect(func(): get_tree().quit())
	hud.building_requested.connect(switch_building)
	var seed_arg = cmd_value(SEED_ARG)
	if seed_arg != "" and seed_arg.is_valid_int():
		seed_override = int(seed_arg)
	if autostart:
		start_building.call_deferred(building_from_args())


static func cmd_value(prefix: String) -> String:
	for arg in OS.get_cmdline_user_args() + OS.get_cmdline_args():
		if str(arg).begins_with(prefix):
			return str(arg).trim_prefix(prefix)
	return ""


static func resolve_path(raw: String) -> String:
	if raw == "":
		return DEFAULT_BUILDING
	if raw.begins_with(RES) or raw.begins_with("user:") or raw.is_absolute_path():
		return raw
	return RES + raw


func building_from_args() -> String:
	var raw = cmd_value(BUILDING_ARG)
	var path = resolve_path(raw)
	if not FileAccess.file_exists(path):
		if raw != "":
			push_warning("Building %s not found, using %s" % [path, DEFAULT_BUILDING])
		return DEFAULT_BUILDING
	return path


static func name_for(path: String) -> String:
	for entry in BUILDINGS:
		if entry[1] == path:
			return entry[0]
	return "BUILDING " + path.get_file().get_basename().to_upper()


func ensure_actions() -> void:
	var keys = {"re_forward": [KEY_W, KEY_UP], "re_back": [KEY_S, KEY_DOWN], "re_left": [KEY_A, KEY_LEFT],
		"re_right": [KEY_D, KEY_RIGHT], "re_sprint": [KEY_SHIFT], "re_jump": [KEY_SPACE], "re_reload": [KEY_R],
		"re_flashlight": [KEY_F], "re_interact": [KEY_E], "re_weapon1": [KEY_1], "re_weapon2": [KEY_2],
		"re_pause": [KEY_ESCAPE]}
	for action in keys:
		if InputMap.has_action(action):
			continue
		InputMap.add_action(action)
		for k in keys[action]:
			var ev = InputEventKey.new()
			ev.physical_keycode = k
			InputMap.action_add_event(action, ev)
	if not InputMap.has_action("re_fire"):
		InputMap.add_action("re_fire")
		var mb = InputEventMouseButton.new()
		mb.button_index = MOUSE_BUTTON_LEFT
		InputMap.action_add_event("re_fire", mb)


func setup_environment() -> void:
	var we = WorldEnvironment.new()
	we.name = "Atmosphere"
	env = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.006, 0.008, 0.016)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.3, 0.34, 0.46)
	env.ambient_light_energy = 0.12
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.05
	env.tonemap_white = 6.0
	env.glow_enabled = true
	env.glow_intensity = 0.95
	env.glow_strength = 1.05
	env.glow_bloom = 0.06
	env.glow_hdr_threshold = 0.85
	env.fog_enabled = true
	env.fog_light_color = Color(0.035, 0.04, 0.055)
	env.fog_light_energy = 1.0
	env.fog_density = 0.042
	env.fog_sky_affect = 1.0
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.12
	env.adjustment_saturation = 0.8
	we.environment = env
	add_child(we)
	var moon = DirectionalLight3D.new()
	moon.name = "Moon"
	moon.light_color = Color(0.55, 0.62, 0.88)
	moon.light_energy = 0.16
	moon.rotation = Vector3(-0.8, 0.65, 0.0)
	moon.shadow_enabled = true
	add_child(moon)


func start_building(path: String) -> void:
	state = LOADING
	paused = false
	get_tree().paused = false
	hud.show_pause(false)
	hud.hide_end()
	hud.show_loading(true, "LOADING  " + name_for(path) + " ...")
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	await get_tree().process_frame
	await get_tree().process_frame
	var problem = load_building(path)
	if problem != "" and path != DEFAULT_BUILDING:
		push_warning(problem)
		problem = load_building(DEFAULT_BUILDING)
	if problem != "":
		hud.show_loading(true, "FAILED TO LOAD: " + problem)
		push_warning(problem)
		return
	hud.show_loading(false)
	start_round()


func switch_building(path: String) -> void:
	start_building(path)


func load_building(path: String) -> String:
	var started = Time.get_ticks_msec()
	var fresh = BuildingLoader.new()
	var problem = fresh.load_file(path)
	if problem != "":
		return problem
	var grid = NavGrid.new()
	grid.build(fresh)
	if grid.floors.is_empty():
		return "No walkable floors in %s" % path
	clear_dynamic()
	clear_world()
	loader = fresh
	nav = grid
	building_path = path
	building_name = name_for(path)
	rn = ReNav.new()
	rn.setup(nav)
	world_root = Node3D.new()
	world_root.name = "World"
	add_child(world_root)
	themed = {}
	var visuals = loader.build_visuals(world_root, false)
	level_nodes = visuals.levels
	retheme(world_root)
	stair_report = loader.apply_stair_openings(stair_rows())
	plan_steps = loader.show_plan_stairs(level_nodes)
	synthetic_steps = build_virtual_stairs()
	retheme(world_root)
	build_colliders()
	build_ground()
	find_exit()
	build_exit()
	build_emergency_lights()
	player.setup(self, rn)
	print("[re_mode] %s loaded in %d ms: floors %d, stairs %d (%s), openings %d, carved slabs %d, plan steps %d, synthetic steps %d" % [
		building_name, Time.get_ticks_msec() - started, nav.floors.size(), nav.stairs.size(), nav.mode_note,
		int(stair_report.get("openings", 0)), int(stair_report.get("carved", 0)), plan_steps, synthetic_steps])
	return ""


func clear_world() -> void:
	if world_root != null and is_instance_valid(world_root):
		remove_child(world_root)
		world_root.queue_free()
	world_root = null
	lights = []
	exit_root = null


func clear_dynamic() -> void:
	for e in enemies:
		if is_instance_valid(e):
			e.queue_free()
	for p in pickups:
		if is_instance_valid(p):
			p.queue_free()
	for f in fx:
		if is_instance_valid(f.node):
			f.node.queue_free()
	enemies = []
	pickups = []
	fx = []
	if dyn_root != null:
		for c in dyn_root.get_children():
			dyn_root.remove_child(c)
			c.queue_free()


func stair_rows() -> Array:
	var rows = []
	for s in nav.stairs:
		rows.append({"kind": s.kind, "lo": s.lo, "hi": s.hi, "start": s.point(0.0, 0.0), "u": s.u, "across": s.across,
			"run": s.run, "width": s.width, "z0": s.z0, "z1": s.z1, "slope": s.slope})
	return rows


func make_grime() -> NoiseTexture2D:
	if grime_tex != null:
		return grime_tex
	var noise = FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = 0.035
	noise.fractal_octaves = 5
	var ramp = Gradient.new()
	ramp.set_color(0, Color(0.55, 0.5, 0.45))
	ramp.set_color(1, Color(1.0, 1.0, 1.0))
	grime_tex = NoiseTexture2D.new()
	grime_tex.width = 256
	grime_tex.height = 256
	grime_tex.seamless = true
	grime_tex.noise = noise
	grime_tex.color_ramp = ramp
	return grime_tex


static func close_color(a: Color, b: Color) -> bool:
	return absf(a.r - b.r) < 0.02 and absf(a.g - b.g) < 0.02 and absf(a.b - b.b) < 0.02


func kind_of(color: Color) -> String:
	for kind in BuildingLoader.COLORS:
		if close_color(color, BuildingLoader.COLORS[kind]):
			if kind in ["stairs_elevators", "landings"]:
				return "stairs"
			return kind
	return ""


func theme_material(mat: StandardMaterial3D, kind: String) -> void:
	var spec = THEME.get(kind)
	if spec == null:
		return
	mat.albedo_color = spec.color
	mat.roughness = spec.rough
	mat.metallic = spec.metal
	if spec.grime:
		mat.albedo_texture = make_grime()
		mat.uv1_triplanar = true
		mat.uv1_scale = Vector3(0.45, 0.45, 0.45)
	if kind == "windows":
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.emission_enabled = true
		mat.emission = Color(0.03, 0.05, 0.09)


func retheme(node: Node) -> void:
	for child in node.get_children():
		if child is GeometryInstance3D:
			var mat = child.material_override
			if mat is StandardMaterial3D:
				var kind = themed.get(mat, "")
				if kind == "":
					kind = kind_of(mat.albedo_color)
					if kind != "" and kind != "doors":
						theme_material(mat, kind)
					themed[mat] = kind if kind != "" else "other"
				if kind == "doors":
					child.visible = false
				elif kind == "windows":
					child.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		retheme(child)


func box_mesh(parent: Node3D, size: Vector3, pos: Vector3, yaw: float, mat: Material) -> MeshInstance3D:
	var m = MeshInstance3D.new()
	var b = BoxMesh.new()
	b.size = size
	m.mesh = b
	m.material_override = mat
	m.position = pos
	m.rotation.y = yaw
	parent.add_child(m)
	return m


func glow_mat(color: Color, energy: float) -> StandardMaterial3D:
	var m = StandardMaterial3D.new()
	m.albedo_color = color
	m.emission_enabled = true
	m.emission = color
	m.emission_energy_multiplier = energy
	return m


func build_virtual_stairs() -> int:
	var count = 0
	var mat = StandardMaterial3D.new()
	mat.albedo_color = BuildingLoader.COLORS["stairs"]
	var rail = StandardMaterial3D.new()
	rail.albedo_color = Color(0.17, 0.16, 0.15)
	rail.metallic = 0.6
	rail.roughness = 0.45
	var rim = glow_mat(Color(0.9, 0.55, 0.12), 0.8)
	for s in nav.stairs:
		if s.kind == "plan":
			continue
		if s.lo >= level_nodes.size() or s.hi >= level_nodes.size():
			continue
		var row = {"start": s.point(0.0, 0.0), "u": s.u, "run": s.run, "width": s.width, "z0": s.z0, "z1": s.z1}
		var steps = BuildingLoader.make_steps(row, mat)
		steps.name = "SyntheticStair%d" % s.index
		level_nodes[s.lo].add_child(steps)
		var yaw = atan2(-s.u.y, s.u.x)
		var rise = s.z1 - s.z0
		var mid = s.point(s.run * 0.5, 0.0)
		var tilt = atan2(rise, s.run)
		for side in [-1.0, 1.0]:
			var at = mid + s.across * (s.width * 0.5 + 0.04) * side
			var bar = box_mesh(steps, Vector3(s.slope, 0.05, 0.05), Vector3(at.x, (s.z0 + s.z1) * 0.5 + 0.95, at.y), yaw, rail)
			bar.rotate_object_local(Vector3.BACK, tilt)
			var edge = s.point(s.run * 0.5, (s.width * 0.5 + 0.06) * side)
			box_mesh(level_nodes[s.hi], Vector3(s.run, 0.05, 0.05), Vector3(edge.x, s.z1 + 0.03, edge.y), yaw, rim)
		count += steps.get_child_count()
	return count


static func convex_parts(poly: PackedVector2Array) -> Array:
	var parts = Geometry2D.decompose_polygon_in_convex(poly)
	if parts.is_empty():
		parts = [Geometry2D.convex_hull(poly)]
	return parts


static func prism_shape(part: PackedVector2Array, y0: float, y1: float) -> CollisionShape3D:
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
	collider_count = 0
	var root = Node3D.new()
	root.name = "Colliders"
	world_root.add_child(root)
	for f in nav.floors:
		var walls = StaticBody3D.new()
		walls.name = "Walls%d" % (f.index + 1)
		walls.collision_layer = 1
		walls.collision_mask = 0
		for poly in f.physics_blockers:
			for part in convex_parts(poly):
				if part.size() >= 3:
					walls.add_child(prism_shape(part, f.y + WALL_BOTTOM, f.y + WALL_TOP))
					collider_count += 1
		root.add_child(walls)
	var slabs = StaticBody3D.new()
	slabs.name = "Slabs"
	slabs.collision_layer = 1
	slabs.collision_mask = 0
	for kind in BuildingLoader.SLAB_KINDS:
		for holder in loader.slab_holders.get(kind, []):
			if not is_instance_valid(holder):
				continue
			for node in holder.get_children():
				if node is MeshInstance3D and node.mesh != null:
					var cs = CollisionShape3D.new()
					cs.shape = node.mesh.create_trimesh_shape()
					cs.transform = node.global_transform
					slabs.add_child(cs)
					collider_count += 1
	root.add_child(slabs)


func build_ground() -> void:
	var gy = nav.floors[nav.ground].y
	var ground = MeshInstance3D.new()
	ground.name = "Street"
	var plane = PlaneMesh.new()
	plane.size = Vector2(420, 420)
	ground.mesh = plane
	var mat = StandardMaterial3D.new()
	mat.albedo_color = Color(0.05, 0.05, 0.055)
	mat.roughness = 0.32
	mat.metallic = 0.15
	mat.albedo_texture = make_grime()
	mat.uv1_triplanar = true
	mat.uv1_scale = Vector3(0.12, 0.12, 0.12)
	ground.material_override = mat
	var c = loader.area().get_center()
	ground.position = Vector3(c.x, gy - 0.03, c.y)
	world_root.add_child(ground)
	var body = StaticBody3D.new()
	body.name = "StreetBody"
	body.collision_layer = 1
	var cs = CollisionShape3D.new()
	var shape = BoxShape3D.new()
	shape.size = Vector3(420, 0.2, 420)
	cs.shape = shape
	cs.position = Vector3(c.x, gy - 0.13, c.y)
	body.add_child(cs)
	world_root.add_child(body)


func find_exit() -> void:
	exit_floor = nav.ground
	var f = nav.floors[exit_floor]
	var candidates = []
	for p in f.exits:
		candidates.append(p)
	for p in f.synthetic_exits:
		candidates.append(p)
	if candidates.is_empty():
		var idx = rn.free_near(exit_floor, loader.area().get_center(), -1, 30.0)
		candidates.append(nav.center(idx) if idx >= 0 else loader.area().get_center())
	exit_point = candidates[0]
	exit_inward = Vector2.ZERO
	for d in f.doors:
		if d.center.distance_to(exit_point) < 0.05:
			var n: Vector2 = d.normal
			var a = nav.in_floor_at(f, exit_point + n * 0.7)
			var b = nav.in_floor_at(f, exit_point - n * 0.7)
			exit_inward = n if a and not b else (-n if b and not a else n)
			break
	if exit_inward == Vector2.ZERO:
		var best = Vector2.RIGHT
		var best_score = -1
		for k in 16:
			var dir = Vector2.RIGHT.rotated(TAU * k / 16.0)
			var score = 0
			for step in [0.5, 0.9, 1.3]:
				var idx = nav.cell_at(exit_point + dir * step)
				if idx >= 0 and f.walkable(idx):
					score += 1
			if score > best_score:
				best_score = score
				best = dir
		exit_inward = best
	var inside_idx = rn.free_near(exit_floor, exit_point + exit_inward * 0.9, nav.cell_at(exit_point), 1.5)
	exit_inside = nav.center(inside_idx) if inside_idx >= 0 else exit_point


func build_exit() -> void:
	exit_root = Node3D.new()
	exit_root.name = "ExtractionExit"
	world_root.add_child(exit_root)
	var y = nav.floors[exit_floor].y
	var face = atan2(exit_inward.x, exit_inward.y)
	var at = exit_point + exit_inward * 0.12
	var sign_node = Node3D.new()
	sign_node.position = Vector3(at.x, y + 2.18, at.y)
	sign_node.rotation.y = face
	exit_root.add_child(sign_node)
	var housing = MeshInstance3D.new()
	var hb = BoxMesh.new()
	hb.size = Vector3(0.95, 0.32, 0.1)
	housing.mesh = hb
	housing.material_override = glow_mat(Color(0.1, 1.0, 0.35), 3.2)
	sign_node.add_child(housing)
	var text = Label3D.new()
	text.text = "EXIT"
	text.font_size = 96
	text.pixel_size = 0.0026
	text.modulate = Color(0.85, 1.0, 0.88)
	text.outline_size = 8
	text.outline_modulate = Color(0.0, 0.25, 0.05)
	text.position = Vector3(0, 0, 0.056)
	text.shaded = false
	sign_node.add_child(text)
	var glow = OmniLight3D.new()
	glow.light_color = Color(0.2, 1.0, 0.4)
	glow.light_energy = 1.6
	glow.omni_range = 6.5
	glow.position = Vector3(0, -0.35, 0.4)
	sign_node.add_child(glow)
	var strip = MeshInstance3D.new()
	var sb = BoxMesh.new()
	sb.size = Vector3(1.1, 0.012, 0.5)
	strip.mesh = sb
	strip.material_override = glow_mat(Color(0.1, 0.8, 0.3), 1.2)
	strip.position = Vector3(0, -2.16, 0.3)
	sign_node.add_child(strip)
	exit_lamp_mat = glow_mat(Color(1.0, 0.1, 0.05), 4.0)
	var lamp = MeshInstance3D.new()
	var sphere = SphereMesh.new()
	sphere.radius = 0.06
	sphere.height = 0.12
	lamp.mesh = sphere
	lamp.material_override = exit_lamp_mat
	lamp.position = Vector3(0.62, -0.95, 0.08)
	sign_node.add_child(lamp)
	exit_status = Label3D.new()
	exit_status.text = "LOCKED"
	exit_status.font_size = 48
	exit_status.pixel_size = 0.0025
	exit_status.modulate = Color(1.0, 0.2, 0.1)
	exit_status.outline_size = 6
	exit_status.shaded = false
	exit_status.position = Vector3(0, -0.36, 0.06)
	sign_node.add_child(exit_status)
	set_exit_unlocked(false)


func set_exit_unlocked(on: bool) -> void:
	if exit_lamp_mat == null:
		return
	var col = Color(0.15, 1.0, 0.35) if on else Color(1.0, 0.1, 0.05)
	exit_lamp_mat.albedo_color = col
	exit_lamp_mat.emission = col
	exit_status.text = "UNLOCKED" if on else "LOCKED"
	exit_status.modulate = col


func ceiling_height(fi: int) -> float:
	var y = nav.floors[fi].y + 2.45
	if fi + 1 < nav.floors.size():
		y = minf(y, nav.floors[fi + 1].y - 0.4)
	return y


func light_spots() -> Dictionary:
	var spots = {}
	for f in nav.floors:
		spots[f.index] = []
	for piece in loader.pieces("rooms"):
		if not piece is Array or piece.size() < 5:
			continue
		var zone = str(piece[4])
		if zone != "CORRIDOR" and zone != "STAIRCASE":
			continue
		var fi = nav.zone_level(loader, float(piece[1]))
		if fi < 0:
			continue
		var poly = BuildingLoader.plan(piece[0])
		if poly.size() < 3:
			continue
		var rect = BuildingLoader.bounds(poly)
		var c = BuildingLoader.polygon_center(poly)
		var long_axis = Vector2(rect.size.x, 0) if rect.size.x > rect.size.y else Vector2(0, rect.size.y)
		var points = [c]
		if long_axis.length() > 7.0:
			points = [c - long_axis * 0.28, c + long_axis * 0.28]
		for p in points:
			add_spot(spots, fi, p)
	for s in nav.stairs:
		add_spot(spots, s.lo, s.foot_point)
		add_spot(spots, s.hi, s.top_point)
	for f in nav.floors:
		if spots[f.index].size() >= 3:
			continue
		var rooms = f.rooms.duplicate()
		rooms.sort_custom(func(a, b): return a.cells.size() > b.cells.size())
		for i in mini(rooms.size(), 5):
			if rooms[i].cells.size() >= NavGrid.MIN_ROOM_CELLS:
				add_spot(spots, f.index, rooms[i].center)
	return spots


func add_spot(spots: Dictionary, fi: int, p: Vector2) -> void:
	if not spots.has(fi) or spots[fi].size() >= LIGHTS_PER_FLOOR:
		return
	var idx = nav.nearest_walkable(nav.floors[fi], p)
	if idx < 0:
		return
	var q = nav.center(idx)
	for other in spots[fi]:
		if other.distance_to(q) < LIGHT_SPACING:
			return
	spots[fi].append(q)


func build_emergency_lights() -> void:
	lights = []
	var root = Node3D.new()
	root.name = "EmergencyLights"
	world_root.add_child(root)
	var spots = light_spots()
	var k = 0
	for fi in spots:
		for p in spots[fi]:
			var red = k % 3 != 1
			var color = Color(1.0, 0.1, 0.06) if red else Color(1.0, 0.48, 0.1)
			var y = ceiling_height(fi)
			var holder = Node3D.new()
			holder.position = Vector3(p.x, y, p.y)
			root.add_child(holder)
			var fixture = MeshInstance3D.new()
			var b = BoxMesh.new()
			b.size = Vector3(0.34, 0.08, 0.16)
			fixture.mesh = b
			var mat = glow_mat(color, 3.0)
			fixture.material_override = mat
			fixture.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			holder.add_child(fixture)
			var light = OmniLight3D.new()
			light.light_color = color
			light.light_energy = 1.5
			light.omni_range = 6.5
			light.omni_attenuation = 1.3
			light.shadow_enabled = false
			light.position = Vector3(0, -0.2, 0)
			holder.add_child(light)
			lights.append({"node": holder, "light": light, "mat": mat, "base": 1.5, "phase": 0.0, "mode": 0,
				"floor": fi, "color": color})
			k += 1
	reset_lights()


func reset_lights() -> void:
	light_t = 0.0
	for l in lights:
		l.phase = rng.randf_range(0.0, TAU)
		var roll = rng.randf()
		l.mode = 0 if roll < 0.45 else (1 if roll < 0.85 else 2)
		l.light.light_energy = l.base
		l.mat.emission_energy_multiplier = 3.0
		l.node.visible = true


func update_lights(delta: float) -> void:
	light_t += delta
	var pf = player.floor_index() if player != null and player.body != null else 0
	for l in lights:
		var near = absi(int(l.floor) - pf) <= 1
		l.node.visible = near
		if not near:
			continue
		var t = light_t + l.phase
		var k = 1.0
		match l.mode:
			0:
				k = 0.72 + 0.28 * (0.5 + 0.5 * sin(t * 2.4))
			1:
				var n = sin(t * 13.0) * sin(t * 7.31 + l.phase * 2.0) * sin(t * 3.7)
				k = 0.12 if n > 0.32 else (0.75 + 0.25 * sin(t * 31.0))
			2:
				var spark = sin(t * 0.9) * sin(t * 17.0 + l.phase)
				k = 0.85 if spark > 0.82 else 0.04
		l.light.light_energy = l.base * k
		l.mat.emission_energy_multiplier = 0.3 + 3.2 * k


func start_round() -> void:
	clear_dynamic()
	rng.seed = seed_override if seed_override >= 0 else int(Time.get_ticks_usec() % 2147483647)
	has_keycard = false
	kills = 0
	elapsed = 0.0
	field_t = 0.0
	field_pos = Vector2.INF
	field_floor = -1
	field_age = 0.0
	end_delay = -1.0
	heartbeat_t = 0.0
	paused = false
	last_strike = 0.0
	interact_target = {}
	get_tree().paused = false
	choose_spawn()
	player.spawn(nav.ground, spawn_point, spawn_yaw)
	player.camera.current = true
	spawn_content()
	reset_lights()
	set_exit_unlocked(false)
	hud.reset_view()
	hud.set_objective(OBJECTIVE_FIND if keycard_floor != nav.ground else OBJECTIVE_FIND_SINGLE)
	hud.set_keycard(false)
	hud.set_kills(0)
	hud.set_building(building_name)
	set_state(PLAYING)
	update_hud()
	capture_mouse()
	hud.show_message("FIND THE KEYCARD.  GET OUT ALIVE.", Color(0.9, 0.2, 0.15), 4.0)


func set_state(s: int) -> void:
	state = s
	state_changed.emit(s)


func capture_mouse() -> void:
	if not headless:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func release_mouse() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func choose_spawn() -> void:
	var g = nav.ground
	var f = nav.floors[g]
	var best = -1
	var best_score = INF
	var n = nav.width * nav.height
	for idx in n:
		if f.free[idx] != 1 or f.room_of[idx] < 0 or f.no_spawn[idx] == 1 or f.exit[idx] == 1:
			continue
		var d = f.distance[idx]
		var score = absf(center_gap(idx) - 4.5) if d == INF else absf(d - 4.5)
		if d == INF:
			score += 50.0
		if not f.main_cell(idx):
			score += 20.0
		if score < best_score:
			best_score = score
			best = idx
	if best < 0:
		best = rn.free_near(g, exit_inside, nav.cell_at(exit_inside), 30.0)
	spawn_point = nav.center(best) if best >= 0 else exit_inside
	var to_center = loader.area().get_center() - spawn_point
	var away = spawn_point - exit_point
	var look = to_center.normalized() + away.normalized() * 0.6
	if look.length() < 0.01:
		look = Vector2(0, -1)
	spawn_yaw = atan2(-look.x, -look.y)


func center_gap(idx: int) -> float:
	return nav.center(idx).distance_to(exit_point)


func spawn_content() -> void:
	rn.compute_field(nav.ground, spawn_point, null, ReNav.UNREACHED - 1, 1000)
	var candidates = []
	var counts = []
	var n = nav.width * nav.height
	for f in nav.floors:
		var list = PackedInt32Array()
		var d: PackedInt32Array = rn.field[f.index]
		for idx in n:
			if d[idx] < ReNav.UNREACHED and f.free[idx] == 1 and f.room_of[idx] >= 0 and f.no_spawn[idx] == 0:
				list.append(idx)
		candidates.append(list)
		counts.append(list.size())
	keycard_floor = nav.ground
	for f in nav.floors:
		if counts[f.index] >= 60 and f.y > nav.floors[keycard_floor].y:
			keycard_floor = f.index
	var field_copy = []
	for f in nav.floors:
		field_copy.append(rn.field[f.index].duplicate())
	var taken = []
	var key_cell = pick_far(keycard_floor, candidates[keycard_floor], field_copy[keycard_floor], taken)
	if key_cell >= 0:
		spawn_pickup("keycard", keycard_floor, nav.center(key_cell))
		taken.append([keycard_floor, nav.center(key_cell)])
	var near = pick_near_spawn(candidates[nav.ground], field_copy[nav.ground], taken, 7, 26)
	if near >= 0:
		spawn_pickup("ammo", nav.ground, nav.center(near))
		taken.append([nav.ground, nav.center(near)])
	near = pick_near_spawn(candidates[nav.ground], field_copy[nav.ground], taken, 7, 30)
	if near >= 0:
		spawn_pickup("medkit", nav.ground, nav.center(near))
		taken.append([nav.ground, nav.center(near)])
	var many = nav.floors.size() > 4
	for f in nav.floors:
		if counts[f.index] < 40:
			continue
		var ammo_count = 2
		var herb_count = 1 if f.index == nav.ground else (1 + (rng.randi() % 2))
		for i in ammo_count:
			var c = pick_spread(f.index, candidates[f.index], taken, 3.0)
			if c >= 0:
				spawn_pickup("ammo", f.index, nav.center(c))
				taken.append([f.index, nav.center(c)])
		for i in herb_count:
			var c = pick_spread(f.index, candidates[f.index], taken, 3.0)
			if c >= 0:
				spawn_pickup("medkit", f.index, nav.center(c))
				taken.append([f.index, nav.center(c)])
	var occupied = []
	for f in nav.floors:
		if counts[f.index] < 40:
			continue
		var count = 3 if f.index == nav.ground or many else 4
		for i in count:
			var c = pick_enemy_cell(f.index, candidates[f.index], field_copy[f.index], occupied)
			if c < 0:
				continue
			var roll = rng.randf()
			var kind = "brute" if roll < 0.14 else ("runner" if roll < 0.44 else "walker")
			if f.index == nav.ground and kind == "brute":
				kind = "walker"
			spawn_enemy(kind, f.index, nav.center(c), rng.randf_range(-PI, PI))
			occupied.append([f.index, nav.center(c)])
	if key_cell >= 0 and keycard_floor != nav.ground:
		var kp = nav.center(key_cell)
		for attempt in 40:
			var c = candidates[keycard_floor][rng.randi() % candidates[keycard_floor].size()]
			var p = nav.center(c)
			if p.distance_to(kp) > 2.0 and p.distance_to(kp) < 6.0:
				spawn_enemy("brute", keycard_floor, p, rng.randf_range(-PI, PI))
				break


func pick_far(fi: int, list: PackedInt32Array, d: PackedInt32Array, taken: Array) -> int:
	if list.is_empty():
		return -1
	var values = []
	for idx in list:
		values.append(d[idx])
	values.sort()
	var cut = values[int(values.size() * 0.7)]
	for attempt in 200:
		var idx = list[rng.randi() % list.size()]
		if d[idx] >= cut and not near_taken(fi, nav.center(idx), taken, 2.0):
			return idx
	return list[list.size() - 1]


func pick_near_spawn(list: PackedInt32Array, d: PackedInt32Array, taken: Array, lo: int, hi: int) -> int:
	var options = []
	for idx in list:
		if d[idx] >= lo and d[idx] <= hi and not near_taken(nav.ground, nav.center(idx), taken, 1.2):
			options.append(idx)
	if options.is_empty():
		return -1
	return options[rng.randi() % options.size()]


func pick_spread(fi: int, list: PackedInt32Array, taken: Array, gap: float) -> int:
	if list.is_empty():
		return -1
	for attempt in 80:
		var idx = list[rng.randi() % list.size()]
		var p = nav.center(idx)
		if fi == nav.ground and p.distance_to(spawn_point) < 4.0:
			continue
		if not near_taken(fi, p, taken, gap):
			return idx
	return -1


func pick_enemy_cell(fi: int, list: PackedInt32Array, d: PackedInt32Array, occupied: Array) -> int:
	if list.is_empty():
		return -1
	for attempt in 120:
		var idx = list[rng.randi() % list.size()]
		var p = nav.center(idx)
		if fi == nav.ground and (d[idx] < 95 or p.distance_to(spawn_point) < 9.0):
			continue
		var near_stair = false
		for s in nav.stairs_touching(fi):
			if p.distance_to(s.top_point if fi == s.hi else s.foot_point) < 2.5:
				near_stair = true
				break
		if near_stair or near_taken(fi, p, occupied, 2.6):
			continue
		return idx
	return -1


func near_taken(fi: int, p: Vector2, taken: Array, gap: float) -> bool:
	for t in taken:
		if t[0] == fi and t[1].distance_to(p) < gap:
			return true
	return false


func spawn_pickup(kind: String, fi: int, p: Vector2) -> Node3D:
	var node = RePickup.new()
	node.setup(kind, fi, p, nav.floors[fi].y)
	dyn_root.add_child(node)
	pickups.append(node)
	return node


func spawn_enemy(kind: String, fi: int, p: Vector2, facing := 0.0) -> Node3D:
	var e = ReEnemy.new()
	dyn_root.add_child(e)
	e.setup(self, kind, fi, p, facing)
	e.died.connect(on_enemy_died)
	enemies.append(e)
	return e


func on_enemy_died(e) -> void:
	kills += 1
	hud.set_kills(kills)


func spawn_tracer(from: Vector3, to: Vector3, hit_enemy: bool) -> void:
	var length = from.distance_to(to)
	if length < 0.05 or dyn_root == null:
		return
	var mat = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.albedo_color = Color(1.0, 0.82, 0.45, 0.9)
	var tracer = MeshInstance3D.new()
	var b = BoxMesh.new()
	b.size = Vector3(0.012, 0.012, length)
	tracer.mesh = b
	tracer.material_override = mat
	tracer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	dyn_root.add_child(tracer)
	var dir = (to - from).normalized()
	var up = Vector3.UP if absf(dir.y) < 0.98 else Vector3.RIGHT
	tracer.global_transform = Transform3D(Basis.looking_at(dir, up), (from + to) * 0.5)
	fx.append({"node": tracer, "mat": mat, "life": 0.07, "max": 0.07, "alpha": 0.9})
	var imat = StandardMaterial3D.new()
	imat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	imat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	imat.albedo_color = Color(0.75, 0.02, 0.02, 0.95) if hit_enemy else Color(1.0, 0.7, 0.3, 0.9)
	var puff = MeshInstance3D.new()
	var s = SphereMesh.new()
	s.radius = 0.08 if hit_enemy else 0.035
	s.height = s.radius * 2.0
	s.radial_segments = 8
	s.rings = 4
	puff.mesh = s
	puff.material_override = imat
	puff.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	dyn_root.add_child(puff)
	puff.global_position = to
	fx.append({"node": puff, "mat": imat, "life": 0.22 if hit_enemy else 0.14, "max": 0.22 if hit_enemy else 0.14,
		"alpha": 0.95, "grow": 2.2 if hit_enemy else 1.4})


func update_fx(delta: float) -> void:
	var keep = []
	for f in fx:
		if not is_instance_valid(f.node):
			continue
		f.life -= delta
		if f.life <= 0.0:
			f.node.queue_free()
			continue
		var k = f.life / f.max
		var c: Color = f.mat.albedo_color
		c.a = f.alpha * k
		f.mat.albedo_color = c
		if f.has("grow"):
			f.node.scale = Vector3.ONE * lerpf(f.grow, 1.0, k)
		keep.append(f)
	fx = keep


func player_recoil(kick: float) -> void:
	player.add_recoil(kick)


func enemy_strike(enemy, damage: float) -> bool:
	if state != PLAYING:
		return false
	var applied = player.take_damage(damage, enemy.feet())
	if applied:
		hud.flash_damage(damage)
		last_strike = damage
		if not player.alive:
			lose()
	return applied


func make_noise(origin: Vector3, radius: float) -> void:
	for e in enemies:
		if is_instance_valid(e):
			e.hear_noise(origin, radius)


func on_weapon_hit(enemy, headshot: bool, damage: float, killed: bool) -> void:
	hud.show_hitmarker(headshot, killed)


func wire_weapon() -> void:
	var w = player.weapon
	if not w.hit_landed.is_connected(on_weapon_hit):
		w.hit_landed.connect(on_weapon_hit)
	if not w.noise_made.is_connected(make_noise):
		w.noise_made.connect(make_noise)


func _physics_process(delta: float) -> void:
	if auto_step:
		step(delta)


func step(delta: float) -> void:
	if state == LOADING or nav == null:
		return
	update_fx(delta)
	if paused:
		return
	update_lights(delta)
	for p in pickups:
		if is_instance_valid(p):
			p.tick(delta)
	if state == LOST or state == WON:
		player.tick(delta)
		for e in enemies:
			if is_instance_valid(e) and (not e.alive() or e.awake):
				e.tick(delta)
		if end_delay > 0.0:
			end_delay -= delta
			if end_delay <= 0.0:
				hud.show_end(state == WON, stats_text())
		return
	wire_weapon()
	elapsed += delta
	if not player.override_active and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		player.weapon.set_trigger(Input.is_action_pressed("re_fire"))
	player.tick(delta)
	update_field(delta)
	var pf = player.floor_index()
	for e in enemies:
		if not is_instance_valid(e):
			continue
		var chasing = e.state == ReEnemy.CHASE or e.state == ReEnemy.ATTACK or e.state == ReEnemy.ALERT
		var near = absi(e.body.floor_index - pf) <= 1
		e.set_awake(near or chasing)
		if near or chasing or not e.alive():
			e.tick(delta)
		if state != PLAYING:
			return
	interact_target = current_interactable()
	if has_keycard and player.body.floor_index == exit_floor and player.body.stair == null:
		if player.body.pos.distance_to(exit_point) < EXIT_AUTO:
			win()
			return
	heartbeat_t -= delta
	if player.hp < 30.0 and heartbeat_t <= 0.0:
		heartbeat_t = 0.85
		play_sfx("heart", -4.0)
	update_hud()


func update_field(delta: float) -> void:
	field_age += delta
	var any = false
	for e in enemies:
		if is_instance_valid(e) and e.alive() and (e.state == ReEnemy.CHASE or e.state == ReEnemy.ATTACK):
			any = true
			break
	if not any:
		return
	var moved = field_pos == Vector2.INF or player.body.pos.distance_to(field_pos) > 0.75 or field_floor != player.floor_index()
	if (moved and field_age >= 0.35) or field_age >= 1.5:
		rn.compute_field(player.floor_index(), player.body.pos, player.body.stair, FIELD_STEPS, FIELD_SPAN)
		field_pos = player.body.pos
		field_floor = player.floor_index()
		field_age = 0.0


func current_interactable() -> Dictionary:
	if state != PLAYING or not player.alive:
		return {}
	var best = {}
	var best_d = RePickup.RANGE
	var probe = player.feet() + Vector3(0, 0.9, 0)
	for p in pickups:
		if not is_instance_valid(p) or p.taken or p.floor_index != player.floor_index():
			continue
		var d = probe.distance_to(p.center())
		if d <= best_d:
			best_d = d
			best = {"type": "pickup", "node": p, "text": p.prompt()}
	if best.is_empty() and player.body.floor_index == exit_floor and player.body.stair == null:
		var d = minf(player.body.pos.distance_to(exit_point), player.body.pos.distance_to(exit_inside))
		if d <= EXIT_RANGE:
			best = {"type": "exit", "text": "[E] Extract & Escape" if has_keycard else "EXIT LOCKED - KEYCARD REQUIRED"}
	return best


func interact() -> String:
	if state != PLAYING:
		return ""
	interact_target = current_interactable()
	if interact_target.is_empty():
		return ""
	if interact_target.type == "pickup":
		return collect_pickup(interact_target.node)
	if has_keycard:
		win()
		return "exit"
	play_sfx("locked", -4.0)
	hud.show_message("THE EXIT IS SEALED - FIND THE KEYCARD", Color(1.0, 0.3, 0.2))
	return "locked"


func collect_pickup(p) -> String:
	if p.taken:
		return ""
	match p.kind:
		"ammo":
			player.weapon.add_reserve(RePickup.AMMO_PISTOL, RePickup.AMMO_RIFLE)
			hud.show_message("AMMO  +%d 9MM   +%d RIFLE" % [RePickup.AMMO_PISTOL, RePickup.AMMO_RIFLE], Color(1.0, 0.72, 0.25))
			play_sfx("pickup", -4.0)
		"medkit":
			if player.hp >= RePlayer.MAX_HP:
				hud.show_message("CONDITION FINE - SAVE THE HERB FOR LATER", Color(0.4, 1.0, 0.5))
				return "full"
			var healed = player.heal(RePickup.HEAL)
			hud.show_message("GREEN HERB  +%d HP" % int(round(healed)), Color(0.4, 1.0, 0.5))
			play_sfx("heal", -3.0)
		"keycard":
			has_keycard = true
			set_exit_unlocked(true)
			hud.set_keycard(true)
			hud.set_objective(OBJECTIVE_ESCAPE)
			hud.show_message("EXIT KEYCARD ACQUIRED - GET TO THE GROUND FLOOR", Color(0.35, 0.9, 1.0), 4.0)
			play_sfx("key", -2.0)
			make_noise(player.feet(), 9.0)
	p.collect()
	return p.kind


func play_sfx(kind: String, volume := 0.0) -> void:
	sfx.stream = ReAudio.stream(kind)
	sfx.volume_db = volume
	sfx.play()


func win() -> void:
	if state != PLAYING:
		return
	set_state(WON)
	player.weapon.set_trigger(false)
	end_delay = 0.4
	release_mouse()
	play_sfx("key", 0.0)


func lose() -> void:
	if state != PLAYING:
		return
	set_state(LOST)
	player.weapon.set_trigger(false)
	end_delay = 1.3
	release_mouse()


func accuracy() -> float:
	var w = player.weapon
	return 100.0 * float(w.shots_hit) / float(w.shots_fired) if w.shots_fired > 0 else 0.0


func stats_text() -> String:
	var w = player.weapon
	var secs = int(elapsed)
	return "TIME  %02d:%02d        KILLS  %d\nACCURACY  %d%%  (%d / %d)        HEADSHOTS  %d\n%s" % [
		secs / 60, secs % 60, kills, int(round(accuracy())), w.shots_hit, w.shots_fired, w.headshots, building_name]


func update_hud() -> void:
	var w = player.weapon
	hud.set_health(player.hp, RePlayer.MAX_HP)
	hud.set_stamina(player.stamina, player.exhausted)
	hud.set_weapon(w.info().short, w.mags[w.current], w.reserves[w.current], w.reloading, w.reload_progress())
	hud.set_flashlight(player.flashlight_on)
	hud.set_floor(player.floor_index(), nav.floors.size(), player.on_stair())
	hud.set_prompt(interact_target.get("text", ""))
	var spread = clampf(player.velocity.length() / RePlayer.SPRINT_SPEED + w.recoil * 0.8 + (0.6 if not player.grounded else 0.0), 0.0, 1.6)
	hud.set_crosshair(spread, not player.sprinting)


func toggle_pause() -> void:
	if state != PLAYING:
		return
	if paused:
		resume()
	else:
		paused = true
		get_tree().paused = true
		player.weapon.set_trigger(false)
		hud.show_pause(true)
		release_mouse()


func resume() -> void:
	paused = false
	get_tree().paused = false
	hud.show_pause(false)
	if state == PLAYING:
		capture_mouse()


func restart() -> void:
	paused = false
	get_tree().paused = false
	hud.show_pause(false)
	if nav == null:
		start_building(building_from_args())
		return
	start_round()


func _input(event: InputEvent) -> void:
	if state == LOADING:
		return
	if event.is_action_pressed("re_pause") and not event.is_echo():
		toggle_pause()
		get_viewport().set_input_as_handled()
		return
	if paused or state != PLAYING:
		return
	if event is InputEventMouseMotion:
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			player.apply_look(event.relative)
		return
	if event is InputEventMouseButton and event.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		capture_mouse()
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("re_fire"):
		player.weapon.set_trigger(true)
	elif event.is_action_released("re_fire"):
		player.weapon.set_trigger(false)
	if event.is_echo():
		return
	if event.is_action_pressed("re_reload"):
		player.weapon.start_reload()
	elif event.is_action_pressed("re_flashlight"):
		player.toggle_flashlight()
	elif event.is_action_pressed("re_interact"):
		interact()
	elif event.is_action_pressed("re_weapon1"):
		player.weapon.switch_to(0)
	elif event.is_action_pressed("re_weapon2"):
		player.weapon.switch_to(1)
	elif event.is_action_pressed("re_jump"):
		player.request_jump()
