extends Node3D

const NavGrid = preload("res://rl/nav_grid.gd")

const WALL_BOTTOM = 0.05
const OBSTACLE_TOP = 1.25
const NAV_FLUSH_SECONDS = 0.75
const QUAKE_RAMP = 0.6
const QUAKE_WAVE_HZ = 1.7
const QUAKE_STUMBLE_START = 0.42
const QUAKE_STUMBLE_RATE = 0.5
const QUAKE_DEBRIS_RATE = 2.6
const QUAKE_DEBRIS_BASE = 6
const QUAKE_DEBRIS_PER_INTENSITY = 12
const DEBRIS_FALL_FROM = 2.55
const DEBRIS_GRAVITY = 9.8
const DEBRIS_PANIC_RADIUS = 2.4
const DEBRIS_HIT_RADIUS = 0.9
const DEBRIS_SPACING = 0.9
const STAIR_KEEP_CLEAR = 1.9
const WINDOW_KEEP_CLEAR = 1.0
const FLOOD_SHALLOW = 0.05
const FLOOD_DEEP = 0.55
const FLOOD_MIN_SPEED = 0.45
const FLOOD_DEEP_SPEED = 0.36
const FLOOD_DRAIN_MULT = 1.6
const SHELTER_SECONDS = 1.5
const BLAST_LIFE = 7.0
const BLAST_KNOCK = 6.0
const BLAST_HEAR_SPIKE = 0.35
const BLAST_DOOR_REACH = 0.8
const THREAT_PATROL_SPEED = 1.15
const THREAT_CHASE_SPEED = 2.3
const THREAT_DETECT_RADIUS = 12.0
const THREAT_SIGHT_RADIUS = 14.0
const THREAT_CATCH_RADIUS = 0.85
const THREAT_DANGER_RADIUS = 3.5
const THREAT_REPATH = 0.6
const THREAT_COOLDOWN = 4.0
const THREAT_PAUSE = 1.0
const SIGHT_RECHECK = 0.15
const FLEE_STRENGTH = 1.7
const WINDOW_REACH = 0.85
const WINDOW_CLIMB_SECONDS = 1.2
const WINDOW_PANIC = 0.7
const WINDOW_NEAR = 1.4
const WINDOW_EVENT_LIFE = 4.0
const WINDOW_MAX_FLOOR = 1
const MAX_EVENTS = 12
const WAYPOINT_CELLS = 8
const KIND_CODES = {"quake": 0, "blast": 1, "door": 2}
const DEBRIS_COLOR = Color(0.47, 0.43, 0.39)
const DOOR_BLOCK_COLOR = Color(0.32, 0.27, 0.24)
const THREAT_COLOR = Color(0.85, 0.06, 0.06)
const WINDOW_COLOR = Color(0.2, 0.9, 0.85)
const WATER_SHADER = """shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, specular_schlick_ggx;
uniform vec4 deep_color : source_color = vec4(0.06, 0.32, 0.62, 0.58);
uniform vec4 crest_color : source_color = vec4(0.55, 0.80, 0.98, 1.0);
void vertex() {
	VERTEX.y += sin(VERTEX.x * 1.7 + TIME * 1.9) * 0.025 + cos(VERTEX.z * 1.3 + TIME * 1.4) * 0.02;
}
void fragment() {
	float w = 0.5 + 0.5 * sin(UV.x * 70.0 + TIME * 2.0) * cos(UV.y * 55.0 - TIME * 1.6);
	ALBEDO = mix(deep_color.rgb, crest_color.rgb, w * 0.22);
	ALPHA = deep_color.a;
	ROUGHNESS = 0.06;
	METALLIC = 0.1;
}
"""

var world
var nav
var simulate := true
var visuals_enabled := true
var window_escapes_enabled := true
var rng := RandomNumberGenerator.new()
var sim_time := 0.0
var quake := {}
var quake_mag := 0.0
var flood := {}
var debris := []
var blasts := []
var threat := {}
var windows := {}
var window_events := []
var agent_state := {}
var stats := {}
var exits_before = null
var exits_blocked := []
var nav_dirty := false
var nav_flush_left := 0.0
var next_id := 1
var bounds := Rect2()
var effects_live := false
var collider_root: Node3D
var view_root: Node3D
var water: MeshInstance3D
var debris_nodes := {}
var blast_nodes := {}
var event_nodes := {}
var window_nodes := []
var threat_node: Node3D
var threat_light: OmniLight3D
var snap := {}
var blast_ages := {}
var seen_blasts := {}
var floor_limit := 999
var view_threat := Vector3.INF
var view_time := 0.0
var materials := {}
var floor_heights := []


func _init() -> void:
	reset_state(true)


func _ready() -> void:
	ensure_roots()


func ensure_roots() -> void:
	if collider_root == null:
		collider_root = Node3D.new()
		collider_root.name = "HazardColliders"
		add_child(collider_root)
	if view_root == null:
		view_root = Node3D.new()
		view_root.name = "HazardVisuals"
		add_child(view_root)


func reset_state(reset_stats: bool) -> void:
	quake = {"active": false, "intensity": 0.0, "duration": 0.0, "t": 0.0, "spawned": 0, "limit": 0, "acc": 0.0, "id": 0}
	quake_mag = 0.0
	var base := lowest_floor_y()
	flood = {"active": false, "rising": false, "draining": false, "rate": 0.12, "max_height": 3.0, "base": base, "level": base, "deep": []}
	debris = []
	blasts = []
	threat = {"active": false, "floor": 0, "pos": Vector2.ZERO, "yaw": 0.0, "mode": "idle", "target": -1, "path": PackedVector2Array(),
		"path_i": 0, "repath": 0.0, "goal": Vector2.INF, "pause": 0.0, "incident_age": 99.0, "travelled": 0.0, "id": 0}
	window_events = []
	agent_state = {}
	exits_blocked = []
	nav_dirty = false
	nav_flush_left = 0.0
	if reset_stats or stats.is_empty():
		stats = {"window_escapes": 0, "threat_incidents": 0, "quake_stumbles": 0, "blast_knockdowns": 0, "flood_sheltered": 0,
			"debris_landed": 0, "doors_blocked": 0, "exits_blocked": 0, "blasts": 0, "quakes": 0, "threat_aware": 0, "flood_slowed": 0}


func setup(w) -> void:
	world = w
	nav = w.nav
	ensure_roots()
	rng.seed = hash("hazards-r4-%d" % int(w.rng.seed))
	exits_before = null
	clear_bodies()
	reset_state(true)
	windows = {}
	bounds = Rect2()
	if nav == null:
		return
	bounds = Rect2(nav.origin, Vector2(float(nav.width), float(nav.height)) * NavGrid.CELL)
	windows = nav.window_points(w.loader, WINDOW_MAX_FLOOR)
	flood.base = lowest_floor_y()
	flood.level = flood.base
	visuals_enabled = not bool(w.training)
	clear_view()


func lowest_floor_y() -> float:
	if nav == null or nav.floors.is_empty():
		return 0.0
	var low := INF
	for f in nav.floors:
		low = minf(low, f.y)
	return low


func floor_y(fi: int) -> float:
	if nav == null or nav.floors.is_empty():
		return 0.0
	return float(nav.floors[clampi(fi, 0, nav.floors.size() - 1)].y)


func floor_at(y: float) -> int:
	if nav == null or nav.floors.is_empty():
		return 0
	var best := 0
	var best_d := INF
	for f in nav.floors:
		var d := absf(y - f.y)
		if f.y <= y + 0.6 and d < best_d:
			best_d = d
			best = f.index
	return best


func active_controllers() -> Array:
	var out := []
	if world == null:
		return out
	for c in world.controllers:
		if not c.retired and not c.dormant and is_instance_valid(c.agent):
			out.append(c)
	return out


func state_for(c) -> Dictionary:
	var key: int = c.get_instance_id()
	var st: Dictionary = agent_state.get(key, {})
	if st.is_empty() or int(st.episode) != int(c.episode):
		st = {"episode": c.episode, "climb": 0.0, "win": -1, "shelter": 0.0, "cool": 0.0, "aware": false, "sight_left": 0.0,
			"flee": Vector2.ZERO, "mode": "", "proximity": 0.0}
		agent_state[key] = st
	return st


func engaged() -> bool:
	return quake.active or flood.active or not blasts.is_empty() or threat.active or not debris.is_empty() or not window_events.is_empty()


func hazards_present() -> bool:
	return quake.active or flood.active or not blasts.is_empty() or threat.active or not debris.is_empty() or not exits_blocked.is_empty()


func trigger_earthquake(intensity := 0.8, duration := 12.0) -> Dictionary:
	if nav == null:
		return {"ok": false, "message": "No building loaded"}
	var level := clampf(intensity, 0.05, 1.5)
	var span := clampf(duration, 1.0, 120.0)
	quake = {"active": true, "intensity": level, "duration": span, "t": 0.0, "spawned": 0,
		"limit": QUAKE_DEBRIS_BASE + int(round(QUAKE_DEBRIS_PER_INTENSITY * minf(level, 1.0))), "acc": 0.0, "id": next_id}
	next_id += 1
	stats.quakes += 1
	return {"ok": true, "message": "Earthquake M%.2f for %.0fs" % [level, span]}


func quake_magnitude(t: float) -> float:
	if not quake.active:
		return 0.0
	var span: float = quake.duration
	var rise := clampf(t / QUAKE_RAMP, 0.0, 1.0)
	var tail := 1.0 - smoothstep(0.8, 1.0, t / span)
	var envelope := rise * exp(-1.6 * t / span) * tail
	var waves := 0.62 + 0.38 * absf(sin(TAU * QUAKE_WAVE_HZ * t)) * (0.75 + 0.25 * sin(TAU * 0.31 * t + 0.7))
	return clampf(float(quake.intensity) * envelope * waves, 0.0, 1.5)


func step_quake(delta: float) -> void:
	if not quake.active:
		quake_mag = 0.0
		return
	quake.t += delta
	if quake.t >= quake.duration:
		quake.active = false
		quake_mag = 0.0
		return
	quake_mag = quake_magnitude(quake.t)
	quake.acc += QUAKE_DEBRIS_RATE * quake_mag * delta
	while quake.acc >= 1.0 and int(quake.spawned) < int(quake.limit):
		quake.acc -= 1.0
		spawn_quake_debris()


func spot_ok(fi: int, p: Vector2, spacing: float) -> bool:
	if nav == null or fi < 0 or fi >= nav.floors.size():
		return false
	var f = nav.floors[fi]
	var idx: int = nav.cell_at(p)
	if idx < 0 or f.free[idx] == 0 or f.exit[idx] == 1 or f.door_of[idx] >= 0 or f.distance[idx] == INF:
		return false
	if nav.hazard_blocked(f, idx):
		return false
	for s in nav.stairs_touching(fi):
		if p.distance_to(s.foot_point) < STAIR_KEEP_CLEAR or p.distance_to(s.top_point) < STAIR_KEEP_CLEAR or s.inside(p, 0.8):
			return false
	for w in windows.get(fi, []):
		if p.distance_to(w.pos) < WINDOW_KEEP_CLEAR:
			return false
	for d in debris:
		if int(d.floor) == fi and Vector2(d.pos).distance_to(p) < spacing:
			return false
	return true


func spawn_quake_debris() -> bool:
	var people := active_controllers()
	for attempt in 12:
		var fi := 0
		var p := Vector2.ZERO
		if not people.is_empty() and rng.randf() < 0.65:
			var c = people[rng.randi() % people.size()]
			if c.stair != null:
				continue
			fi = c.floor_index
			var near: Vector2 = c.agent.plane_position()
			var ang := rng.randf_range(0.0, TAU)
			p = near + Vector2(cos(ang), sin(ang)) * rng.randf_range(0.9, 3.4)
		else:
			fi = rng.randi() % nav.floors.size()
			var idx: int = nav.random_free_cell(nav.floors[fi], rng)
			if idx < 0:
				continue
			p = nav.center(idx)
		if not spot_ok(fi, p, DEBRIS_SPACING):
			continue
		var size := Vector3(rng.randf_range(0.42, 0.85), rng.randf_range(0.22, 0.46), rng.randf_range(0.42, 0.85))
		add_debris(fi, p, size, rng.randf_range(-PI, PI), "quake", floor_y(fi) + DEBRIS_FALL_FROM, 0.0)
		quake.spawned += 1
		return true
	return false


func add_debris(fi: int, p: Vector2, size: Vector3, rot: float, kind: String, start_y: float, start_vy: float) -> Dictionary:
	var d := {"id": next_id, "floor": fi, "pos": p, "y": start_y, "vy": start_vy, "size": size, "rot": rot, "kind": kind, "landed": false,
		"poly": NavGrid.object_polygon(Vector3(p.x, 0.0, p.y), size, rot)}
	next_id += 1
	debris.append(d)
	return d


func step_debris(delta: float) -> void:
	for d in debris:
		if d.landed:
			continue
		d.vy -= DEBRIS_GRAVITY * delta
		d.y += d.vy * delta
		var rest: float = floor_y(int(d.floor)) + float(d.size.y) * 0.5
		if d.y <= rest and d.vy <= 0.0:
			d.y = rest
			land_debris(d)


func land_debris(d: Dictionary) -> void:
	d.landed = true
	d.vy = 0.0
	make_collider(d)
	nav_dirty = true
	stats.debris_landed += 1
	var fi: int = d.floor
	var p: Vector2 = d.pos
	for c in active_controllers():
		if c.floor_index != fi or c.stair != null:
			continue
		var pc: Vector2 = c.agent.plane_position()
		var dist := pc.distance_to(p)
		if dist > DEBRIS_PANIC_RADIUS:
			continue
		c.agent.hazard_spike(0.55 + 0.4 * (1.0 - dist / DEBRIS_PANIC_RADIUS))
		var reach: float = DEBRIS_HIT_RADIUS + maxf(float(d.size.x), float(d.size.z)) * 0.5
		if dist < reach and not c.agent.fallen:
			var away := (pc - p).normalized() if dist > 0.05 else Vector2.RIGHT.rotated(rng.randf_range(0.0, TAU))
			knock_down(c, away * 2.4, 1.6)
			if d.kind == "quake":
				stats.quake_stumbles += 1


func make_collider(d: Dictionary) -> void:
	if world == null or collider_root == null:
		return
	var fi: int = d.floor
	var body := StaticBody3D.new()
	body.name = "HazardObstacle%d" % int(d.id)
	body.collision_layer = world.wall_mask(fi)
	body.collision_mask = 0
	body.set_meta("hazard_obstacle", int(d.id))
	var fy := floor_y(fi)
	body.add_child(world.prism_shape(d.poly, fy + WALL_BOTTOM, fy + OBSTACLE_TOP))
	collider_root.add_child(body)
	d["body"] = body


func knock_down(c, impulse: Vector2, duration: float) -> void:
	var a = c.agent
	a.knock(impulse)
	if a.fallen:
		return
	a.fall(duration * a.standup_mult)
	c.stumbles += 1
	c.gain("stumble")
	c.recent_positions.clear()


func obstacle_blocks() -> Array:
	var out := []
	for d in debris:
		if d.landed:
			out.append({"floor": int(d.floor), "poly": d.poly})
	return out


func flush_nav(force := false) -> void:
	if not nav_dirty or world == null:
		return
	if not force and nav_flush_left > 0.0:
		return
	nav_dirty = false
	nav_flush_left = NAV_FLUSH_SECONDS
	world.apply_hazard_obstacles(obstacle_blocks())


func start_flood(rise_rate := 0.12, max_height := 3.0) -> Dictionary:
	if nav == null:
		return {"ok": false, "message": "No building loaded"}
	if not flood.active:
		flood.level = flood.base
	flood.active = true
	flood.rising = true
	flood.draining = false
	flood.rate = clampf(rise_rate, 0.01, 1.0)
	flood.max_height = clampf(max_height, 0.2, 40.0)
	return {"ok": true, "message": "Rising flood %.2f m/s up to %.1f m" % [flood.rate, flood.max_height]}


func stop_flood() -> Dictionary:
	if not flood.active:
		return {"ok": false, "message": "No flood to stop"}
	flood.rising = false
	flood.draining = true
	return {"ok": true, "message": "Flood stopped, water draining"}


func toggle_flood(rise_rate := 0.12, max_height := 3.0) -> Dictionary:
	if flood.active and flood.rising:
		return stop_flood()
	return start_flood(rise_rate, max_height)


func set_flood_depth(depth: float) -> void:
	flood.active = true
	flood.level = flood.base + maxf(depth, 0.0)
	update_flooded_floors()


func flood_depth(fi: int) -> float:
	if not flood.active:
		return 0.0
	return maxf(float(flood.level) - floor_y(fi), 0.0)


func depth_at_y(y: float) -> float:
	if not flood.active:
		return 0.0
	return maxf(float(flood.level) - y, 0.0)


func floor_deep(fi: int) -> bool:
	return flood_depth(fi) >= FLOOD_DEEP


func flood_blocks_escape() -> bool:
	return flood.active and nav != null and floor_deep(nav.ground)


func step_flood(delta: float) -> void:
	if not flood.active:
		return
	if flood.rising:
		flood.level = minf(float(flood.level) + float(flood.rate) * delta, float(flood.base) + float(flood.max_height))
	elif flood.draining:
		flood.level = float(flood.level) - float(flood.rate) * FLOOD_DRAIN_MULT * delta
		if flood.level <= flood.base:
			flood.level = flood.base
			flood.active = false
			flood.draining = false
	update_flooded_floors()


func update_flooded_floors() -> void:
	if nav == null:
		return
	var deep := []
	if flood.active:
		for f in nav.floors:
			if floor_deep(f.index):
				deep.append(f.index)
	flood.deep = deep
	if nav.set_flooded(deep) and world != null:
		for c in world.controllers:
			if not c.retired:
				c.update_exit_targets()


func trigger_bomb_blast(pos: Vector3, radius := 4.0, block_doors := true) -> Dictionary:
	if nav == null or not pos.is_finite():
		return {"ok": false, "message": "No building loaded"}
	var fi := floor_at(pos.y)
	var f = nav.floors[fi]
	var p2 := Vector2(pos.x, pos.z)
	var idx: int = nav.cell_at(p2)
	if idx < 0 or not f.walkable(idx):
		var near: int = nav.nearest_walkable(f, p2)
		if near >= 0:
			p2 = nav.center(near)
	var r := clampf(radius, 1.0, 12.0)
	var fy := floor_y(fi)
	var blast := {"id": next_id, "floor": fi, "pos": Vector3(p2.x, fy, p2.y), "radius": r, "age": 0.0}
	next_id += 1
	blasts.append(blast)
	stats.blasts += 1
	var knocked := 0
	for c in active_controllers():
		var a = c.agent
		var pc: Vector2 = a.plane_position()
		var dist := pc.distance_to(p2)
		var same: bool = c.floor_index == fi
		if same and dist < r:
			var k := 1.0 - dist / r
			var away := (pc - p2).normalized() if dist > 0.05 else Vector2.RIGHT.rotated(rng.randf_range(0.0, TAU))
			a.hazard_spike(0.6 + 0.4 * k)
			if k > 0.25 and not a.fallen:
				knock_down(c, away * (BLAST_KNOCK * k + 1.0), 1.2 + 2.4 * k)
				stats.blast_knockdowns += 1
				knocked += 1
			else:
				a.knock(away * BLAST_KNOCK * k)
		elif same and dist < r * 2.5:
			a.hazard_spike(0.55)
		else:
			a.hazard_spike(BLAST_HEAR_SPIKE)
	var rubble := clampi(3 + int(r), 4, 9)
	var placed := 0
	for k in rubble * 4:
		if placed >= rubble:
			break
		var ang := rng.randf_range(0.0, TAU)
		var spot := p2 + Vector2(cos(ang), sin(ang)) * rng.randf_range(0.3, r * 0.45)
		if not blast_spot_ok(fi, spot):
			continue
		var size := Vector3(rng.randf_range(0.45, 0.95), rng.randf_range(0.25, 0.55), rng.randf_range(0.45, 0.95))
		add_debris(fi, spot, size, rng.randf_range(-PI, PI), "blast", fy + 1.1, rng.randf_range(2.0, 3.6))
		placed += 1
	var doors := 0
	var blocked_exits := []
	if block_doors:
		var door_ids := []
		for d in f.doors:
			if d.exterior or Vector2(d.center).distance_to(p2) > r * BLAST_DOOR_REACH:
				continue
			door_ids.append(add_door_block(fi, d))
		if not door_ids.is_empty():
			nav_dirty = true
			flush_nav(true)
			if nav.usable_floors().is_empty():
				remove_debris_ids(door_ids)
				nav_dirty = true
				flush_nav(true)
			else:
				doors = door_ids.size()
				stats.doors_blocked += doors
		if fi == nav.ground:
			blocked_exits = block_exits_near(p2, r)
	return {"ok": true, "floor": fi, "pos": Vector3(p2.x, fy, p2.y), "radius": r, "knocked": knocked, "rubble": placed,
		"doors_blocked": doors, "exits_blocked": blocked_exits, "message": "Bomb blast on floor %d (r=%.1fm, %d knocked down)" % [fi + 1, r, knocked]}


func blast_spot_ok(fi: int, p: Vector2) -> bool:
	var f = nav.floors[fi]
	var idx: int = nav.cell_at(p)
	if idx < 0 or not f.walkable(idx) or nav.hazard_blocked(f, idx):
		return false
	for s in nav.stairs_touching(fi):
		if s.inside(p, 0.8) or p.distance_to(s.foot_point) < 1.2 or p.distance_to(s.top_point) < 1.2:
			return false
	for d in debris:
		if int(d.floor) == fi and Vector2(d.pos).distance_to(p) < 0.6:
			return false
	return true


func add_door_block(fi: int, door: Dictionary) -> int:
	var poly: PackedVector2Array = door.poly
	var longest := Vector2.RIGHT
	for i in poly.size():
		var edge: Vector2 = poly[(i + 1) % poly.size()] - poly[i]
		if edge.length() > longest.length():
			longest = edge
	var span := clampf(longest.length() + 0.3, 0.6, 3.0)
	var size := Vector3(span, 1.6, 0.55)
	var rot := -longest.angle()
	var c: Vector2 = door.center
	var d := add_debris(fi, c, size, rot, "door", floor_y(fi) + size.y * 0.5, 0.0)
	d.landed = true
	make_collider(d)
	return int(d.id)


func remove_debris_ids(ids: Array) -> void:
	var keep := []
	for d in debris:
		if int(d.id) in ids:
			if d.has("body") and is_instance_valid(d.body):
				d.body.queue_free()
		else:
			keep.append(d)
	debris = keep


func block_exits_near(p: Vector2, r: float) -> Array:
	var g = nav.floors[nav.ground]
	var fresh := []
	for i in g.all_exits.size():
		if Vector2(g.all_exits[i]).distance_to(p) <= r and not i in g.blocked_indices:
			fresh.append(i)
	if fresh.is_empty() or world == null:
		return []
	if exits_before == null:
		exits_before = g.blocked_indices.duplicate()
	var want: Array = g.blocked_indices.duplicate()
	want.append_array(fresh)
	var res: Dictionary = world.set_blocked_exits(want)
	var now_blocked: Array = res.get("blocked", [])
	var applied := []
	for i in fresh:
		if i in now_blocked:
			applied.append(i)
			if not i in exits_blocked:
				exits_blocked.append(i)
	stats.exits_blocked = exits_blocked.size()
	return applied


func step_blasts(delta: float) -> void:
	var keep := []
	for b in blasts:
		b.age += delta
		if b.age < BLAST_LIFE:
			keep.append(b)
	blasts = keep


func spawn_active_threat(pos: Vector3, floor_idx := -1) -> Dictionary:
	if nav == null:
		return {"ok": false, "message": "No building loaded"}
	var fi := floor_idx if floor_idx >= 0 and floor_idx < nav.floors.size() else floor_at(pos.y)
	var f = nav.floors[fi]
	var p := Vector2(pos.x, pos.z)
	var idx: int = nav.open_cell_near(f, p) if pos.is_finite() else -1
	if idx < 0:
		idx = nav.random_free_cell(f, rng)
	if idx < 0:
		return {"ok": false, "message": "No room for the threat on floor %d" % (fi + 1)}
	threat = {"active": true, "floor": fi, "pos": nav.center(idx), "yaw": 0.0, "mode": "patrol", "target": -1, "path": PackedVector2Array(),
		"path_i": 0, "repath": 0.0, "goal": Vector2.INF, "pause": 0.0, "incident_age": 99.0, "travelled": 0.0, "id": next_id}
	next_id += 1
	return {"ok": true, "floor": fi, "pos": threat.pos, "message": "Active threat on floor %d" % (fi + 1)}


func clear_active_threat() -> Dictionary:
	var was: bool = threat.active
	threat.active = false
	threat.mode = "idle"
	threat.target = -1
	threat.path = PackedVector2Array()
	for c in active_controllers():
		var st := state_for(c)
		st.aware = false
		st.flee = Vector2.ZERO
	return {"ok": was, "message": "Active threat cleared" if was else "No active threat"}


func step_threat(delta: float) -> void:
	if not threat.active or nav == null:
		return
	var fi: int = threat.floor
	var f = nav.floors[fi]
	var tp: Vector2 = threat.pos
	threat.repath -= delta
	threat.incident_age += delta
	if threat.pause > 0.0:
		threat.pause = maxf(float(threat.pause) - delta, 0.0)
		return
	var target_c = null
	var best := THREAT_SIGHT_RADIUS
	for c in active_controllers():
		if c.floor_index != fi or c.stair != null or c.agent.fallen:
			continue
		if float(state_for(c).cool) > 0.0:
			continue
		var pc: Vector2 = c.agent.plane_position()
		var dist := pc.distance_to(tp)
		if dist < best and (dist < 2.0 or nav.sight_clear(f, tp, pc)):
			best = dist
			target_c = c
	var chase := target_c != null
	if chase:
		var goal: Vector2 = target_c.agent.plane_position()
		threat.mode = "chase"
		threat.target = target_c.slot
		if threat.repath <= 0.0 or threat.path_i >= threat.path.size() or Vector2(threat.goal).distance_to(goal) > 1.2:
			threat.path = nav.grid_path(fi, tp, goal) if best > 1.5 else PackedVector2Array([goal])
			threat.path_i = 0
			threat.goal = goal
			threat.repath = THREAT_REPATH
	else:
		threat.mode = "patrol"
		threat.target = -1
		if threat.path_i >= threat.path.size() and threat.repath <= 0.0:
			var idx: int = nav.random_free_cell(f, rng, tp, 9.0)
			if idx < 0:
				idx = nav.random_free_cell(f, rng)
			if idx >= 0:
				threat.path = nav.grid_path(fi, tp, nav.center(idx))
				threat.path_i = 0
				threat.goal = nav.center(idx)
			threat.repath = 0.5
	var remaining := (THREAT_CHASE_SPEED if chase else THREAT_PATROL_SPEED) * delta
	var path: PackedVector2Array = threat.path
	var heading := Vector2.ZERO
	while remaining > 0.0001 and int(threat.path_i) < path.size():
		var wp: Vector2 = path[threat.path_i]
		var to := wp - tp
		var gap := to.length()
		if gap > 0.0001:
			heading = to / gap
		if gap <= remaining:
			tp = wp
			remaining -= gap
			threat.travelled += gap
			threat.path_i += 1
		else:
			tp += heading * remaining
			threat.travelled += remaining
			remaining = 0.0
	if heading != Vector2.ZERO:
		threat.yaw = atan2(-heading.x, -heading.y)
	threat.pos = tp


func flee_direction(c, p: Vector2, tp: Vector2) -> Vector2:
	var f = c.nav_floor
	var away := (p - tp).normalized() if p.distance_to(tp) > 0.05 else Vector2.RIGHT
	var route := Vector2.ZERO
	var wp: Vector2 = nav.route_waypoint(c.floor_index, p, null, WAYPOINT_CELLS)
	if wp.distance_to(p) > 0.05:
		route = (wp - p).normalized()
	var best := away
	var best_score := -INF
	for k in 16:
		var dir := Vector2.RIGHT.rotated(TAU * float(k) / 16.0)
		var score := dir.dot(away) * 1.0 + dir.dot(route) * 0.35
		var near_idx: int = nav.cell_at(p + dir * 0.45)
		var far_idx: int = nav.cell_at(p + dir * 1.0)
		if near_idx < 0 or not f.walkable(near_idx) or nav.hazard_blocked(f, near_idx):
			score -= 3.0
		elif far_idx < 0 or f.free[far_idx] == 0:
			score -= 1.2
		if score > best_score:
			best_score = score
			best = dir
	return best


func window_list(fi: int) -> Array:
	return windows.get(fi, [])


func window_field(fi: int) -> Dictionary:
	var pts := []
	for w in window_list(fi):
		pts.append(w.pos)
	return nav.points_field(fi, "window", pts, 0.35)


func nearest_window(fi: int, p: Vector2) -> int:
	var best := -1
	var best_d := INF
	var list := window_list(fi)
	for i in list.size():
		var d: float = Vector2(list[i].pos).distance_to(p)
		if d < best_d:
			best_d = d
			best = i
	return best


func has_door_blocks(fi: int) -> bool:
	for d in debris:
		if d.kind == "door" and int(d.floor) == fi:
			return true
	return false


func exits_compromised(fi: int) -> bool:
	if nav == null:
		return false
	if not nav.floors[nav.ground].blocked_indices.is_empty() or flood_blocks_escape() or has_door_blocks(fi):
		return true
	return threat.active and int(threat.floor) == fi


func window_reason(c) -> String:
	if not window_escapes_enabled or nav == null or c.stair != null:
		return ""
	var fi: int = c.floor_index
	if fi > WINDOW_MAX_FLOOR or window_list(fi).is_empty() or not hazards_present():
		return ""
	var p: Vector2 = c.agent.plane_position()
	var fld := window_field(fi)
	var wd: float = nav.field_distance(fld, p)
	if wd == INF:
		return ""
	if nav.distance_at(nav.floors[fi], p) == INF and nav.stair_band(fi, p) == null:
		return "trapped"
	if flood_blocks_escape() and floor_deep(fi):
		var rd: float = nav.refuge_distance(fi, p)
		if rd == INF or wd < rd:
			return "flood"
	if c.agent.adrenaline >= WINDOW_PANIC and wd <= WINDOW_NEAR and exits_compromised(fi):
		return "panic"
	return ""


func steer_to(c, target: Vector2, sprint: bool) -> Array:
	var p: Vector2 = c.agent.plane_position()
	var to := target - p
	if to.length() < 0.05:
		return [0.0, 0.0, -1.0]
	var local: Vector2 = c.world_to_local(to.normalized())
	var run: bool = sprint and c.agent.stamina > 0.3 and not c.agent.exhausted
	return [clampf(local.x, -1.0, 1.0), clampf(local.y, -1.0, 1.0), 1.0 if run else -1.0]


func override_move(c):
	if not simulate or nav == null or c.retired or c.dormant or c.agent.fallen:
		return null
	if not engaged() and exits_blocked.is_empty():
		return null
	var st := state_for(c)
	if float(st.climb) > 0.0:
		return [0.0, 0.0, -1.0]
	var p: Vector2 = c.agent.plane_position()
	var reason := window_reason(c)
	if reason != "":
		st.mode = "window:" + reason
		var fld := window_field(c.floor_index)
		var wi := nearest_window(c.floor_index, p)
		if wi >= 0 and Vector2(window_list(c.floor_index)[wi].pos).distance_to(p) <= WINDOW_REACH:
			return [0.0, 0.0, -1.0]
		return steer_to(c, nav.field_waypoint(c.floor_index, fld, p, WAYPOINT_CELLS), true)
	if flood_blocks_escape():
		if c.stair != null:
			st.mode = "refuge"
			return steer_to(c, c.stair.point(c.stair.run + 0.7, 0.0), true)
		if floor_deep(c.floor_index):
			st.mode = "refuge"
			var wp: Vector2 = nav.refuge_waypoint(c.floor_index, p, WAYPOINT_CELLS)
			if wp.distance_to(p) < 0.05:
				return [0.0, 0.0, -1.0]
			return steer_to(c, wp, true)
		st.mode = "shelter"
		return [0.0, 0.0, -1.0]
	st.mode = ""
	return null


func step_agents(delta: float) -> void:
	var live := engaged() or not exits_blocked.is_empty()
	if not live:
		if effects_live:
			for c in active_controllers():
				c.agent.hazard_speed_mult = 1.0
				c.agent.steer_bias = Vector2.ZERO
				c.agent.force_sprint = false
			effects_live = false
		return
	effects_live = true
	var aware_n := 0
	var slowed_n := 0
	var blocks := flood_blocks_escape()
	for c in active_controllers():
		var a = c.agent
		var st := state_for(c)
		a.hazard_speed_mult = 1.0
		a.steer_bias = Vector2.ZERO
		a.force_sprint = false
		st.cool = maxf(float(st.cool) - delta, 0.0)
		var p: Vector2 = a.plane_position()
		if quake_mag > 0.05:
			a.hazard_spike(0.25 + 0.75 * minf(quake_mag, 1.0))
			if quake_mag > QUAKE_STUMBLE_START and not a.fallen and c.stair == null:
				var chance := QUAKE_STUMBLE_RATE * (quake_mag - QUAKE_STUMBLE_START) / (1.0 - QUAKE_STUMBLE_START) * delta
				if rng.randf() < chance:
					knock_down(c, Vector2.RIGHT.rotated(rng.randf_range(0.0, TAU)) * (1.4 * quake_mag), 0.9 + quake_mag)
					stats.quake_stumbles += 1
		if flood.active:
			var depth := depth_at_y(a.floor_y)
			if depth > FLOOD_SHALLOW:
				var frac := clampf((depth - FLOOD_SHALLOW) / (FLOOD_DEEP - FLOOD_SHALLOW), 0.0, 1.0)
				a.hazard_speed_mult = lerpf(1.0, FLOOD_MIN_SPEED, frac) if depth < FLOOD_DEEP else FLOOD_DEEP_SPEED
				a.hazard_spike(0.3 + 0.5 * frac)
				slowed_n += 1
		if threat.active and c.floor_index == int(threat.floor) and c.stair == null:
			var tp: Vector2 = threat.pos
			var dist := p.distance_to(tp)
			st.sight_left = float(st.sight_left) - delta
			if st.sight_left <= 0.0:
				st.sight_left = SIGHT_RECHECK
				st.aware = dist < THREAT_DETECT_RADIUS and (dist < 2.5 or nav.sight_clear(c.nav_floor, p, tp))
				if st.aware:
					st.flee = flee_direction(c, p, tp)
			if st.aware and dist < THREAT_DETECT_RADIUS:
				var prox := 1.0 - dist / THREAT_DETECT_RADIUS
				st.proximity = prox
				a.hazard_spike(0.75 + 0.25 * prox)
				a.steer_bias = Vector2(st.flee) * FLEE_STRENGTH * (0.6 + 0.4 * prox)
				a.force_sprint = true
				aware_n += 1
				if dist < THREAT_CATCH_RADIUS and float(st.cool) <= 0.0:
					st.cool = THREAT_COOLDOWN
					stats.threat_incidents += 1
					threat.incident_age = 0.0
					threat.pause = THREAT_PAUSE
					a.hazard_spike(1.0)
					knock_down(c, (p - tp).normalized() * 2.0 if dist > 0.05 else Vector2.RIGHT * 2.0, 2.5)
		elif st.aware:
			st.aware = false
			st.flee = Vector2.ZERO
		step_window(c, st, p, delta)
		if blocks and st.mode == "shelter" and c.stair == null and not floor_deep(c.floor_index) and not a.fallen:
			st.shelter = float(st.shelter) + delta
			if st.shelter >= SHELTER_SECONDS:
				st.shelter = 0.0
				stats.flood_sheltered += 1
				c.finish("shelter")
		elif st.mode != "shelter":
			st.shelter = 0.0
	stats.threat_aware = aware_n
	stats.flood_slowed = slowed_n


func step_window(c, st: Dictionary, p: Vector2, delta: float) -> void:
	var mode: String = st.mode
	if not mode.begins_with("window") or c.retired:
		st.climb = 0.0
		return
	var fi: int = c.floor_index
	var wi := nearest_window(fi, p)
	if wi < 0:
		st.climb = 0.0
		return
	var w: Dictionary = window_list(fi)[wi]
	if Vector2(w.pos).distance_to(p) > WINDOW_REACH + 0.25:
		st.climb = 0.0
		return
	if c.agent.fallen:
		return
	st.climb = float(st.climb) + delta
	st.win = wi
	c.agent.velocity = Vector3.ZERO
	if st.climb >= WINDOW_CLIMB_SECONDS:
		complete_window_escape(c, w)


func complete_window_escape(c, w: Dictionary) -> void:
	stats.window_escapes += 1
	var sill: Vector3 = w.sill
	var out_dir: Vector2 = w.out
	window_events.append({"id": next_id, "floor": c.floor_index, "pos": sill, "out": out_dir, "age": 0.0, "source": w.source})
	next_id += 1
	if window_events.size() > MAX_EVENTS:
		window_events.pop_front()
	agent_state.erase(c.get_instance_id())
	c.finish("window")


func step_events(delta: float) -> void:
	var keep := []
	for e in window_events:
		e.age += delta
		if e.age < WINDOW_EVENT_LIFE:
			keep.append(e)
	window_events = keep


func step(delta: float) -> void:
	if not simulate or nav == null:
		return
	sim_time += delta
	nav_flush_left = maxf(nav_flush_left - delta, 0.0)
	step_quake(delta)
	step_debris(delta)
	step_flood(delta)
	step_blasts(delta)
	step_threat(delta)
	step_agents(delta)
	step_events(delta)
	flush_nav()


func clear_bodies() -> void:
	if collider_root == null:
		return
	for child in collider_root.get_children():
		collider_root.remove_child(child)
		child.queue_free()


func clear_all(reset_stats := false) -> void:
	var had_blocks := not obstacle_blocks().is_empty() or nav_dirty
	clear_bodies()
	if world != null and exits_before != null and nav != null:
		world.set_blocked_exits(exits_before)
	exits_before = null
	reset_state(reset_stats)
	flood.base = lowest_floor_y()
	flood.level = flood.base
	if nav != null:
		if had_blocks and world != null:
			world.apply_hazard_obstacles([])
		update_flooded_floors()
	if world != null:
		for c in world.controllers:
			if is_instance_valid(c.agent):
				c.agent.clear_hazard_effects()
	effects_live = false
	clear_view()


func round_v3(v: Vector3) -> Array:
	return [snappedf(v.x, 0.01), snappedf(v.y, 0.01), snappedf(v.z, 0.01)]


func snapshot() -> Dictionary:
	var deb := []
	for d in debris:
		deb.append([int(d.id), int(d.floor), snappedf(d.pos.x, 0.01), snappedf(float(d.y), 0.01), snappedf(d.pos.y, 0.01),
			snappedf(d.size.x, 0.01), snappedf(d.size.y, 0.01), snappedf(d.size.z, 0.01), snappedf(float(d.rot), 0.001),
			1 if d.landed else 0, int(KIND_CODES.get(d.kind, 0))])
	var bl := []
	for b in blasts:
		bl.append([int(b.id), snappedf(b.pos.x, 0.01), snappedf(b.pos.y, 0.01), snappedf(b.pos.z, 0.01), snappedf(float(b.radius), 0.01),
			snappedf(float(b.age), 0.01), int(b.floor)])
	var ev := []
	for e in window_events:
		ev.append([int(e.id), snappedf(e.pos.x, 0.01), snappedf(e.pos.y, 0.01), snappedf(e.pos.z, 0.01), snappedf(e.out.x, 0.01),
			snappedf(e.out.y, 0.01), snappedf(float(e.age), 0.01), int(e.floor)])
	var wins := []
	if hazards_present() and window_escapes_enabled:
		for fi in windows:
			for w in windows[fi]:
				if wins.size() < 48:
					wins.append([snappedf(w.sill.x, 0.01), snappedf(w.sill.y, 0.01), snappedf(w.sill.z, 0.01), snappedf(w.out.x, 0.01), snappedf(w.out.y, 0.01), int(fi)])
	var tp: Vector2 = threat.pos
	return {
		"v": 1,
		"active": engaged(),
		"quake": {"active": quake.active, "mag": snappedf(quake_mag, 0.001), "intensity": snappedf(float(quake.intensity), 0.01),
			"t": snappedf(float(quake.t), 0.01), "duration": snappedf(float(quake.duration), 0.01), "id": int(quake.id)},
		"flood": {"active": flood.active, "rising": flood.rising, "draining": flood.draining, "level": snappedf(float(flood.level), 0.001),
			"base": snappedf(float(flood.base), 0.001), "depth": snappedf(flood_depth(nav.ground) if nav != null else 0.0, 0.001),
			"deep": flood.deep.duplicate(), "bounds": [snappedf(bounds.position.x, 0.01), snappedf(bounds.position.y, 0.01), snappedf(bounds.size.x, 0.01), snappedf(bounds.size.y, 0.01)],
			"blocks_exits": flood_blocks_escape()},
		"debris": deb,
		"blasts": bl,
		"threat": {"active": threat.active, "pos": [snappedf(tp.x, 0.01), snappedf(floor_y(int(threat.floor)), 0.01), snappedf(tp.y, 0.01)],
			"floor": int(threat.floor), "yaw": snappedf(float(threat.yaw), 0.001), "mode": str(threat.mode), "target": int(threat.target),
			"incident_age": snappedf(minf(float(threat.incident_age), 99.0), 0.01)},
		"events": ev,
		"windows": wins,
		"exits_blocked": exits_blocked.duplicate(),
		"floors_y": floor_list(),
		"stats": stats.duplicate(),
		"status": status_text(),
	}


func floor_list() -> Array:
	var out := []
	if nav != null:
		for f in nav.floors:
			out.append(snappedf(f.y, 0.001))
	return out


func status_text() -> String:
	var parts := []
	if quake.active:
		parts.append("QUAKE M%.2f %.0fs" % [quake_mag, maxf(float(quake.duration) - float(quake.t), 0.0)])
	if flood.active:
		var tag := "rising" if flood.rising else ("draining" if flood.draining else "steady")
		parts.append("FLOOD %.2fm %s%s" % [flood_depth(nav.ground) if nav != null else 0.0, tag, " EXITS SUBMERGED" if flood_blocks_escape() else ""])
	if not blasts.is_empty():
		parts.append("BLAST x%d" % blasts.size())
	if threat.active:
		parts.append("THREAT %s F%d" % [str(threat.mode), int(threat.floor) + 1])
	var landed := 0
	for d in debris:
		if d.landed:
			landed += 1
	if landed > 0:
		parts.append("rubble %d" % landed)
	if not exits_blocked.is_empty():
		parts.append("exits blocked %d" % exits_blocked.size())
	if parts.is_empty():
		return "Hazards: none"
	return "Hazards: " + " | ".join(parts)


func _process(delta: float) -> void:
	if not visuals_enabled:
		return
	if simulate:
		if nav != null and (engaged() or not debris_nodes.is_empty() or not blast_nodes.is_empty() or not event_nodes.is_empty() or (water != null and water.visible) or (threat_node != null and threat_node.visible)):
			render(snapshot(), delta)
	elif not snap.is_empty():
		render(snap, delta)


func apply_snapshot(s: Dictionary) -> void:
	if s.is_empty():
		return
	snap = s
	var b = s.get("flood", {}).get("bounds", [])
	if b is Array and b.size() == 4:
		bounds = Rect2(float(b[0]), float(b[1]), float(b[2]), float(b[3]))
	for row in s.get("blasts", []):
		blast_ages[int(row[0])] = float(row[5])
	var fy = s.get("floors_y", [])
	if fy is Array and not fy.is_empty():
		floor_heights = fy.duplicate()


func clear_view() -> void:
	for key in debris_nodes:
		if is_instance_valid(debris_nodes[key]):
			debris_nodes[key].queue_free()
	debris_nodes = {}
	for key in blast_nodes:
		if is_instance_valid(blast_nodes[key].root):
			blast_nodes[key].root.queue_free()
	blast_nodes = {}
	for key in event_nodes:
		if is_instance_valid(event_nodes[key].root):
			event_nodes[key].root.queue_free()
	event_nodes = {}
	for n in window_nodes:
		if is_instance_valid(n):
			n.queue_free()
	window_nodes = []
	if threat_node != null and is_instance_valid(threat_node):
		threat_node.queue_free()
	threat_node = null
	threat_light = null
	if water != null and is_instance_valid(water):
		water.visible = false
	blast_ages = {}
	view_threat = Vector3.INF
	snap = {}


func mat(key: String, color: Color, unshaded := false, glow := 0.0) -> StandardMaterial3D:
	if materials.has(key):
		return materials[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 0.85
	if unshaded:
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	if color.a < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if glow > 0.0:
		m.emission_enabled = true
		m.emission = Color(color.r, color.g, color.b)
		m.emission_energy_multiplier = glow
	materials[key] = m
	return m


func fresh_mat(color: Color, glow := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	if glow > 0.0:
		m.emission_enabled = true
		m.emission = Color(color.r, color.g, color.b)
		m.emission_energy_multiplier = glow
	return m


func set_alpha(node: MeshInstance3D, alpha: float) -> void:
	var m: StandardMaterial3D = node.material_override
	if m != null:
		var c := m.albedo_color
		c.a = clampf(alpha, 0.0, 1.0)
		m.albedo_color = c


func mesh_node(mesh: Mesh, material: Material, at := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = material
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = at
	return mi


func render(s: Dictionary, delta: float) -> void:
	ensure_roots()
	view_time += delta
	render_water(s.get("flood", {}))
	render_debris(s.get("debris", []))
	render_blasts(s.get("blasts", []), delta)
	render_threat(s.get("threat", {}), delta)
	render_events(s.get("events", []))
	render_windows(s.get("windows", []))
	feed_camera(s)


func render_water(fl: Dictionary) -> void:
	var on := bool(fl.get("active", false)) and float(fl.get("level", 0.0)) > float(fl.get("base", 0.0)) + 0.005
	if not on:
		if water != null:
			water.visible = false
		return
	if water == null or not is_instance_valid(water):
		var plane := PlaneMesh.new()
		plane.subdivide_width = 24
		plane.subdivide_depth = 24
		var sm := ShaderMaterial.new()
		var sh := Shader.new()
		sh.code = WATER_SHADER
		sm.shader = sh
		water = mesh_node(plane, sm)
		water.name = "FloodWater"
		view_root.add_child(water)
	var area := bounds
	if area.size.x <= 0.0:
		area = Rect2(-20.0, -20.0, 40.0, 40.0)
	var plane_mesh: PlaneMesh = water.mesh
	if not plane_mesh.size.is_equal_approx(area.size):
		plane_mesh.size = area.size
	water.visible = true
	water.position = Vector3(area.get_center().x, float(fl.get("level", 0.0)), area.get_center().y)


func render_debris(rows: Array) -> void:
	var seen := {}
	for row in rows:
		var id := int(row[0])
		seen[id] = true
		var node: Node3D = debris_nodes.get(id)
		var size := Vector3(float(row[5]), float(row[6]), float(row[7]))
		var kind := int(row[10])
		if node == null or not is_instance_valid(node):
			node = build_debris_node(id, size, kind)
			debris_nodes[id] = node
			view_root.add_child(node)
			node.position = Vector3(float(row[2]), float(row[3]), float(row[4]))
		var target := Vector3(float(row[2]), float(row[3]), float(row[4]))
		var landed := int(row[9]) == 1
		node.position = target if simulate or landed else node.position.lerp(target, 0.6)
		var drop := maxf(target.y - (floor_y_of(int(row[1])) + size.y * 0.5), 0.0)
		node.rotation = Vector3(drop * 1.3 * (0.0 if kind == 2 else 1.0), float(row[8]), drop * 0.9 * (0.0 if kind == 2 else 1.0))
		node.visible = int(row[1]) < floor_limit
	for id in debris_nodes.keys():
		if not seen.has(id):
			if is_instance_valid(debris_nodes[id]):
				debris_nodes[id].queue_free()
			debris_nodes.erase(id)


func floor_y_of(fi: int) -> float:
	if nav != null:
		return floor_y(fi)
	if not floor_heights.is_empty():
		return float(floor_heights[clampi(fi, 0, floor_heights.size() - 1)])
	return 0.0


func build_debris_node(id: int, size: Vector3, kind: int) -> Node3D:
	var root_n := Node3D.new()
	root_n.name = "Rubble%d" % id
	var color := DOOR_BLOCK_COLOR if kind == 2 else DEBRIS_COLOR
	var main_box := BoxMesh.new()
	main_box.size = size
	root_n.add_child(mesh_node(main_box, mat("rubble%d" % kind, color)))
	if kind != 2:
		var r := RandomNumberGenerator.new()
		r.seed = id * 7919
		for k in 2:
			var chip := BoxMesh.new()
			chip.size = size * Vector3(r.randf_range(0.3, 0.5), r.randf_range(0.5, 0.8), r.randf_range(0.3, 0.5))
			var chip_node := mesh_node(chip, mat("rubble_chip", color.darkened(0.18)), Vector3(r.randf_range(-0.5, 0.5) * size.x, size.y * 0.2, r.randf_range(-0.5, 0.5) * size.z))
			chip_node.rotation = Vector3(r.randf_range(-0.6, 0.6), r.randf_range(-PI, PI), r.randf_range(-0.6, 0.6))
			root_n.add_child(chip_node)
	else:
		var beam := BoxMesh.new()
		beam.size = Vector3(size.x * 1.05, 0.14, 0.18)
		var beam_node := mesh_node(beam, mat("door_beam", Color(0.25, 0.2, 0.17)), Vector3(0.0, size.y * 0.35, 0.0))
		beam_node.rotation.z = 0.35
		root_n.add_child(beam_node)
	return root_n


func render_blasts(rows: Array, delta: float) -> void:
	var seen := {}
	for row in rows:
		var id := int(row[0])
		seen[id] = true
		var entry: Dictionary = blast_nodes.get(id, {})
		if entry.is_empty():
			entry = build_blast_node(id, float(row[4]))
			entry.root.position = Vector3(float(row[1]), float(row[2]), float(row[3]))
			blast_nodes[id] = entry
			view_root.add_child(entry.root)
		var age := float(row[5])
		if not simulate:
			blast_ages[id] = float(blast_ages.get(id, age)) + delta
			age = maxf(age, float(blast_ages[id]))
		animate_blast(entry, age, float(row[4]))
		entry.root.visible = int(row[6]) < floor_limit
	for id in blast_nodes.keys():
		if not seen.has(id):
			if is_instance_valid(blast_nodes[id].root):
				blast_nodes[id].root.queue_free()
			blast_nodes.erase(id)
			blast_ages.erase(id)


func build_blast_node(id: int, radius: float) -> Dictionary:
	var root_n := Node3D.new()
	root_n.name = "Blast%d" % id
	var sphere := SphereMesh.new()
	sphere.radius = 1.0
	sphere.height = 2.0
	var flash := mesh_node(sphere, fresh_mat(Color(1.0, 0.78, 0.35, 0.9), 4.0), Vector3(0.0, 1.0, 0.0))
	flash.name = "Flash"
	root_n.add_child(flash)
	var torus := TorusMesh.new()
	torus.inner_radius = 0.9
	torus.outer_radius = 1.0
	var ring := mesh_node(torus, fresh_mat(Color(1.0, 0.85, 0.6, 0.7), 2.0), Vector3(0.0, 0.15, 0.0))
	ring.name = "Shockwave"
	root_n.add_child(ring)
	var disc := CylinderMesh.new()
	disc.top_radius = radius * 0.45
	disc.bottom_radius = radius * 0.45
	disc.height = 0.02
	var scorch := mesh_node(disc, fresh_mat(Color(0.05, 0.04, 0.035, 0.7)), Vector3(0.0, 0.03, 0.0))
	scorch.name = "Scorch"
	root_n.add_child(scorch)
	var puffs := []
	var r := RandomNumberGenerator.new()
	r.seed = id * 104729
	for k in 7:
		var puff_mesh := SphereMesh.new()
		puff_mesh.radius = 0.5
		puff_mesh.height = 1.0
		var puff := mesh_node(puff_mesh, fresh_mat(Color(0.12, 0.11, 0.11, 0.6)), Vector3.ZERO)
		puff.name = "Smoke%d" % k
		root_n.add_child(puff)
		puffs.append({"node": puff, "dx": r.randf_range(-0.5, 0.5), "dz": r.randf_range(-0.5, 0.5), "lag": float(k) * 0.18, "rise": r.randf_range(0.45, 0.8)})
	var light := OmniLight3D.new()
	light.name = "FlashLight"
	light.light_color = Color(1.0, 0.65, 0.3)
	light.omni_range = radius * 2.5
	light.shadow_enabled = false
	light.position = Vector3(0.0, 1.2, 0.0)
	root_n.add_child(light)
	return {"root": root_n, "flash": flash, "ring": ring, "scorch": scorch, "puffs": puffs, "light": light}


func animate_blast(entry: Dictionary, age: float, radius: float) -> void:
	var flash: MeshInstance3D = entry.flash
	var f_t := clampf(age / 0.35, 0.0, 1.0)
	var size := lerpf(0.3, radius * 0.9, 1.0 - pow(1.0 - f_t, 3.0))
	flash.scale = Vector3.ONE * maxf(size, 0.01)
	var f_alpha := clampf(1.0 - age / 0.9, 0.0, 1.0)
	flash.visible = f_alpha > 0.0
	set_alpha(flash, 0.9 * f_alpha)
	var ring: MeshInstance3D = entry.ring
	var ring_r := minf(age * 14.0, radius * 1.4)
	ring.scale = Vector3(maxf(ring_r, 0.05), 1.0, maxf(ring_r, 0.05))
	var r_alpha := clampf(1.0 - age / 0.8, 0.0, 1.0)
	ring.visible = r_alpha > 0.0
	set_alpha(ring, 0.7 * r_alpha)
	var fade := clampf(1.0 - age / BLAST_LIFE, 0.0, 1.0)
	set_alpha(entry.scorch, 0.7 * clampf(fade * 2.0, 0.0, 1.0))
	for puff in entry.puffs:
		var t := maxf(age - float(puff.lag), 0.0)
		var node: MeshInstance3D = puff.node
		node.visible = age >= float(puff.lag)
		node.position = Vector3(float(puff.dx) * (0.4 + t * 0.3), 0.6 + t * float(puff.rise) * 1.6, float(puff.dz) * (0.4 + t * 0.3))
		node.scale = Vector3.ONE * (0.6 + t * 0.45)
		set_alpha(node, 0.6 * fade * clampf(t * 3.0, 0.0, 1.0))
	var light: OmniLight3D = entry.light
	light.light_energy = 9.0 * clampf(1.0 - age / 0.5, 0.0, 1.0)
	light.visible = light.light_energy > 0.0


func render_threat(t: Dictionary, delta: float) -> void:
	if not bool(t.get("active", false)):
		if threat_node != null and is_instance_valid(threat_node):
			threat_node.visible = false
		view_threat = Vector3.INF
		return
	if threat_node == null or not is_instance_valid(threat_node):
		build_threat_node()
	var pos_row: Array = t.get("pos", [0.0, 0.0, 0.0])
	var target := Vector3(float(pos_row[0]), float(pos_row[1]), float(pos_row[2]))
	if simulate or not view_threat.is_finite() or view_threat.distance_to(target) > 4.0:
		view_threat = target
	else:
		view_threat = view_threat.lerp(target, 1.0 - exp(-12.0 * delta))
	threat_node.position = view_threat
	threat_node.rotation.y = float(t.get("yaw", 0.0))
	threat_node.visible = int(t.get("floor", 0)) < floor_limit
	var chase := str(t.get("mode", "")) == "chase"
	var pulse := 0.5 + 0.5 * sin(view_time * (11.0 if chase else 5.0))
	if threat_light != null:
		threat_light.light_energy = (2.6 if chase else 1.4) + 1.8 * pulse
	var ring: MeshInstance3D = threat_node.get_node("DangerRing")
	set_alpha(ring, 0.18 + 0.22 * pulse)
	var hit: MeshInstance3D = threat_node.get_node("IncidentFlash")
	var since := float(t.get("incident_age", 99.0))
	hit.visible = since < 0.6
	hit.scale = Vector3.ONE * (0.5 + since * 3.0)


func build_threat_node() -> void:
	threat_node = Node3D.new()
	threat_node.name = "ActiveThreat"
	var body := CapsuleMesh.new()
	body.radius = 0.28
	body.height = 1.7
	var body_node := mesh_node(body, mat("threat_body", Color(0.35, 0.02, 0.02), false, 1.2), Vector3(0.0, 0.85, 0.0))
	body_node.name = "Body"
	threat_node.add_child(body_node)
	var head := SphereMesh.new()
	head.radius = 0.17
	head.height = 0.34
	threat_node.add_child(mesh_node(head, mat("threat_head", Color(0.12, 0.0, 0.0), false, 0.6), Vector3(0.0, 1.82, 0.0)))
	var visor := BoxMesh.new()
	visor.size = Vector3(0.24, 0.06, 0.05)
	threat_node.add_child(mesh_node(visor, mat("threat_visor", THREAT_COLOR, true, 3.0), Vector3(0.0, 1.85, -0.15)))
	var beacon := CylinderMesh.new()
	beacon.top_radius = 0.07
	beacon.bottom_radius = 0.1
	beacon.height = 0.22
	threat_node.add_child(mesh_node(beacon, mat("threat_beacon", Color(1.0, 0.1, 0.08), true, 4.0), Vector3(0.0, 2.2, 0.0)))
	var torus := TorusMesh.new()
	torus.inner_radius = THREAT_DANGER_RADIUS - 0.08
	torus.outer_radius = THREAT_DANGER_RADIUS
	var ring := mesh_node(torus, fresh_mat(Color(1.0, 0.08, 0.05, 0.35), 1.5), Vector3(0.0, 0.05, 0.0))
	ring.name = "DangerRing"
	threat_node.add_child(ring)
	var hit_mesh := SphereMesh.new()
	hit_mesh.radius = 0.5
	hit_mesh.height = 1.0
	var hit := mesh_node(hit_mesh, fresh_mat(Color(1.0, 0.15, 0.1, 0.45), 3.0), Vector3(0.0, 1.0, 0.0))
	hit.name = "IncidentFlash"
	hit.visible = false
	threat_node.add_child(hit)
	threat_light = OmniLight3D.new()
	threat_light.name = "Beacon"
	threat_light.light_color = Color(1.0, 0.12, 0.08)
	threat_light.omni_range = 5.0
	threat_light.shadow_enabled = false
	threat_light.position = Vector3(0.0, 2.3, 0.0)
	threat_node.add_child(threat_light)
	var label := Label3D.new()
	label.name = "Tag"
	label.text = "ARMED THREAT"
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.modulate = Color(1.0, 0.25, 0.2)
	label.outline_size = 8
	label.font_size = 48
	label.pixel_size = 0.006
	label.position = Vector3(0.0, 2.6, 0.0)
	threat_node.add_child(label)
	view_root.add_child(threat_node)


func render_events(rows: Array) -> void:
	var seen := {}
	for row in rows:
		var id := int(row[0])
		seen[id] = true
		var entry: Dictionary = event_nodes.get(id, {})
		if entry.is_empty():
			entry = build_event_node(id, Vector3(float(row[1]), float(row[2]), float(row[3])), Vector2(float(row[4]), float(row[5])), int(row[7]))
			event_nodes[id] = entry
			view_root.add_child(entry.root)
		var fade := clampf(1.0 - float(row[6]) / WINDOW_EVENT_LIFE, 0.0, 1.0)
		set_alpha(entry.ring, 0.75 * fade)
		set_alpha(entry.rope, 0.85 * fade)
		entry.ring.scale = Vector3.ONE * (1.0 + (1.0 - fade) * 1.5)
		entry.label.modulate.a = fade
		entry.root.visible = int(row[7]) < floor_limit
	for id in event_nodes.keys():
		if not seen.has(id):
			if is_instance_valid(event_nodes[id].root):
				event_nodes[id].root.queue_free()
			event_nodes.erase(id)


func build_event_node(id: int, sill: Vector3, out_dir: Vector2, fi: int) -> Dictionary:
	var root_n := Node3D.new()
	root_n.name = "WindowEscape%d" % id
	root_n.position = sill
	var torus := TorusMesh.new()
	torus.inner_radius = 0.32
	torus.outer_radius = 0.4
	var ring := mesh_node(torus, fresh_mat(Color(WINDOW_COLOR, 0.75), 2.5))
	ring.rotation = Vector3(PI * 0.5, atan2(out_dir.x, out_dir.y), 0.0)
	root_n.add_child(ring)
	var drop := maxf(sill.y - floor_y_of(0) + 0.2, 1.0) if fi > 0 else maxf(sill.y - floor_y_of(0), 0.8)
	var rope_mesh := CylinderMesh.new()
	rope_mesh.top_radius = 0.025
	rope_mesh.bottom_radius = 0.025
	rope_mesh.height = drop
	var rope := mesh_node(rope_mesh, fresh_mat(Color(WINDOW_COLOR, 0.85), 1.5), Vector3(out_dir.x * 0.45, -drop * 0.5, out_dir.y * 0.45))
	root_n.add_child(rope)
	var label := Label3D.new()
	label.text = "WINDOW ESCAPE"
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.modulate = WINDOW_COLOR
	label.outline_size = 6
	label.font_size = 40
	label.pixel_size = 0.005
	label.position = Vector3(0.0, 0.7, 0.0)
	root_n.add_child(label)
	return {"root": root_n, "ring": ring, "rope": rope, "label": label}


func render_windows(rows: Array) -> void:
	while window_nodes.size() < rows.size():
		var sill := BoxMesh.new()
		sill.size = Vector3(0.5, 0.04, 0.12)
		var n := mesh_node(sill, mat("window_marker", Color(WINDOW_COLOR, 0.45), true, 0.8))
		n.name = "WindowMarker%d" % window_nodes.size()
		view_root.add_child(n)
		window_nodes.append(n)
	for i in window_nodes.size():
		var n: MeshInstance3D = window_nodes[i]
		if i < rows.size():
			var row: Array = rows[i]
			n.visible = int(row[5]) < floor_limit
			n.position = Vector3(float(row[0]), float(row[1]) - 0.02, float(row[2]))
			n.rotation.y = atan2(float(row[3]), float(row[4]))
		else:
			n.visible = false


func feed_camera(s: Dictionary) -> void:
	if not is_inside_tree():
		return
	var vp := get_viewport()
	if vp == null:
		return
	var cam := vp.get_camera_3d()
	if cam == null or not cam.has_method("hold_trauma"):
		return
	var q: Dictionary = s.get("quake", {})
	cam.hold_trauma(clampf(float(q.get("mag", 0.0)) * 0.95, 0.0, 1.0) if bool(q.get("active", false)) else 0.0)
	for row in s.get("blasts", []):
		var id := int(row[0])
		if not seen_blasts.has(id):
			seen_blasts[id] = true
			if float(row[5]) < 1.5:
				var pos := Vector3(float(row[1]), float(row[2]), float(row[3]))
				var dist := cam.global_position.distance_to(pos)
				cam.add_trauma(clampf(0.85 - dist * 0.015, 0.35, 0.85))
