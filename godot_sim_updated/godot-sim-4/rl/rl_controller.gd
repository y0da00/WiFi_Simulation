extends AIController3D

const Rewards = preload("res://rl/evac_rewards.gd")

const RAY_COUNT = 24
const RAY_CHANNELS = 5
const RAY_LENGTH = 8.0
const RAY_LIFT = 0.2
const RAY_MARCH_STEP = 0.25
const ENTITY_SLOTS = 12
const ENTITY_FEATURES = 11
const ENTITY_RADIUS = 10.0
const REL_VEL_SCALE = 3.0
const MAX_AGENT_TOKENS = 5
const MAX_DOOR_TOKENS = 3
const MAX_STAIR_TOKENS = 2
const MAX_EXIT_TOKENS = 1
const SIGN_DISTANCE = 3.0
const SIGN_MOUNT_HEIGHT = 2.25
const PARTIAL_SIGN_PROB = 0.70
const RUN_SPEED_REF = 4.0
const PROPRIO_SIZE = 22
const OBS_SIZE = RAY_COUNT * RAY_CHANNELS + ENTITY_SLOTS * ENTITY_FEATURES + PROPRIO_SIZE
const CRITIC_SIZE = 16
const WAYPOINT_CELLS = 8
const DISTANCE_SCALE = 25.0
const IDLE_WINDOW = 12
const IDLE_DISTANCE = 0.5
const VISIT_CELL = 0.5
const DEAD_END_MARGIN = 0.05
const SIGHT_CHECKS = 12
const CROWD_RADIUS = 2.0
const CROWD_SCALE = 8.0
const CONTACT_REACH = 0.04
const STUMBLE_CAP = 0.06
const CROWD_CONTACT_RATE = 0.0035
const CROWD_SPEED_BASE = 0.4
const CROWD_PUSH_SCALE = 2.5
const CROWD_PUSH_BASE = 0.35
const HAZARD_RATE = 0.008
const HAZARD_SPEED_START = 0.62
const HAZARD_RADIUS = 1.2
const DOOR_HAZARD = 0.55
const STAIR_HAZARD = 1.0
const SPRINT_STUMBLE_MULT = 1.6
const EXHAUSTED_STUMBLE_MULT = 1.3
const EXIT_SIGHT_RADIUS = 10.0
const FAMILIAR_CHANCE = 0.14
const PARTIAL_CHANCE = 0.85
const UNFAMILIAR_CHANCE = 0.01
const CYCLE_WINDOW = 20
const CYCLE_PATH_MIN = 2.4
const CYCLE_NET_MAX = 0.75
const MAX_NOVEL_CELLS = 120
const MAX_REVISIT_MULT = 6.0
const ZONE_CELL = 2.0
const MAX_ROOM_NOVELTY = 20
const DEAD_END_LINGER_GRACE = 10
const DEAD_END_LINGER_MAX_MULT = 3.0
const FIRE_PROXIMITY_RADIUS = 2.5
const BLOCKED_DISCOVER_RADIUS = 6.0
const SIGN_SIGHT_RADIUS = 10.0
const PARTIAL_ANGLE_NOISE = PI * 40.0 / 180.0
const STAIR_ENTRY_DEPTH = 0.8
const STAIR_ENTRY_PAD = 0.14
const STAIR_EXIT_MARGIN = 0.05
const STAIR_ESCAPE = 0.35
const STEPS_PER_METER = 12.0
const STEP_MARGIN = 100

enum Knowledge {FAMILIAR, PARTIAL, UNFAMILIAR}
const KNOWLEDGE_NAMES = ["familiar", "partial", "unfamiliar"]
const EMPTY_TOKEN = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]

var world
var agent: CharacterBody3D
var nav
var nav_floor
var floor_index := 0
var max_steps := 400
var base_steps := 400
var slot := -1
var stair = null
var start_floor := 0
var lowest_floor := 0
var floors_descended := 0
var finished_descended := 0
var finished_start_floor := 0
var finished_floor := 0
var total_descended := 0
var rewards := Rewards.new()
var entity_targets: Array = []
var last_attention_links: Array = []

var episode := 0
var decision_steps := 0
var previous_distance := 0.0
var current_room := -1
var current_door := -1
var door_since_room := -1
var last_door := -1
var room_visits := {}
var door_passes := {}
var visited_cells := {}
var visit_key := Vector3i(1 << 30, 0, 0)
var recent_positions := []
var cycle_positions := []
var novel_cells_awarded := 0
var visited_zones := {}
var current_zone := Vector3i(1 << 30, 0, 0)
var zone_linger_steps := 0
var room_novelty_awarded := 0
var prev_move_dir := Vector2.ZERO
var cycle_events := 0
var discovered_blocked := {}
var window_contacts := 0
var window_push := 0.0
var window_hazard := 0.0
var ray_hits := []
var ray_doors := []
var ray_agents := []
var object_ray_distance := -1.0
var visible_neighbors := []
var knowledge := Knowledge.FAMILIAR
var finished_knowledge := Knowledge.FAMILIAR
var partial_angle_offset := 0.0
var partial_sign_available := false
var exit_targets := []
var awaiting_decision := false

var episodes_done := 0
var successes := 0
var stumbles := 0
var finished_stumbles := 0
var adrenaline_peak := 0.0
var adrenaline_sum := 0.0
var adrenaline_ticks := 0
var finished_active := true
var last_result := ""
var last_episode_reward := 0.0
var last_episode_steps := 0
var history := []
var retired := false
var dormant := false
var drill_exit_time := -1.0
var policy_state := PackedFloat32Array()
var prev_action := [0.0, 0.0, 0.0]

static var ray_dirs := PackedVector2Array()


static func ensure_ray_dirs() -> void:
	if ray_dirs.size() == RAY_COUNT:
		return
	var dirs := PackedVector2Array()
	for k in RAY_COUNT:
		var angle := TAU * float(k) / float(RAY_COUNT)
		dirs.append(Vector2(-sin(angle), cos(angle)))
	ray_dirs = dirs


func _ready() -> void:
	super._ready()
	reset_after = 1 << 30
	agent = get_parent()


func setup(w, steps_limit: int) -> void:
	world = w
	nav = w.nav
	base_steps = steps_limit
	max_steps = steps_limit
	start_episode()


func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	if world == null:
		return
	if needs_reset:
		reward = 0.0
		start_episode()
		reset()
		return
	if retired or dormant:
		return
	track()


func world_to_local(v: Vector2) -> Vector2:
	var y: float = agent.heading_yaw()
	var f := Vector2(-sin(y), -cos(y))
	var r := Vector2(cos(y), -sin(y))
	return Vector2(v.dot(r), v.dot(f))


func to_local_2d(v: Vector2) -> Vector2:
	return world_to_local(v)


func to_world(l: Vector2) -> Vector2:
	var y: float = agent.heading_yaw()
	var f := Vector2(-sin(y), -cos(y))
	var r := Vector2(cos(y), -sin(y))
	return r * l.x + f * l.y


func local_to_world(l: Vector2) -> Vector2:
	return to_world(l)


func gain(term: String, amount := 1.0) -> void:
	if dormant or retired:
		return
	reward += rewards.add(term, amount)


func open_exits_on_floor() -> Array:
	if world != null and world.has_method("open_exits"):
		return world.open_exits(floor_index)
	if nav_floor != null:
		return nav_floor.exits
	return []


func start_episode() -> void:
	nav = world.nav
	if world.drill:
		retired = false
		drill_exit_time = -1.0
		world.ensure_drill_live()
	var active := true
	if world.has_method("roll_active"):
		active = world.roll_active(self)
	if not active:
		enter_dormant()
		return
	var spawn: Dictionary = world.pick_spawn(self)
	init_active_episode(int(spawn.floor), spawn.position)


func start_episode_at(target_floor: int, position: Vector2) -> void:
	nav = world.nav
	init_active_episode(target_floor, position)


func enter_dormant() -> void:
	dormant = true
	retired = false
	clear_stair()
	if world.floor_members.has(floor_index):
		world.floor_members[floor_index].erase(self)
	floor_index = 0
	start_floor = 0
	lowest_floor = 0
	floors_descended = 0
	nav_floor = nav.floors[0] if nav != null and not nav.floors.is_empty() else null
	agent.requested_movement = Vector2.ZERO
	agent.sprint_intent = false
	agent.sprinting = false
	agent.exhausted = false
	agent.stamina = 1.0
	agent.adrenaline = agent.ADRENALINE_BASE
	agent.velocity = Vector3.ZERO
	agent.collision_layer = 0
	agent.collision_mask = 0
	agent.visible = false
	agent.set_physics_process(false)
	policy_state = PackedFloat32Array()
	prev_action = [0.0, 0.0, 0.0]
	rewards.reset()
	reward = 0.0
	decision_steps = 0
	max_steps = base_steps
	stumbles = 0
	adrenaline_peak = agent.ADRENALINE_BASE
	adrenaline_sum = 0.0
	adrenaline_ticks = 0
	window_contacts = 0
	window_push = 0.0
	window_hazard = 0.0
	visible_neighbors.clear()
	ray_hits.clear()
	ray_doors.clear()
	ray_agents.clear()


func init_active_episode(target_floor: int, spawn_pos: Vector2) -> void:
	dormant = false
	retired = false
	agent.set_physics_process(true)
	agent.visible = true
	clear_stair()
	var clamped_floor := clampi(target_floor, 0, nav.floors.size() - 1)
	world.move_agent_floor(self, floor_index, clamped_floor)
	floor_index = clamped_floor
	start_floor = floor_index
	lowest_floor = floor_index
	floors_descended = 0
	nav_floor = nav.floors[floor_index]
	update_exit_targets()
	sample_knowledge()
	agent.sample_max_speed(world.rng)
	agent.set_knowledge_marker(knowledge)
	agent.place(spawn_pos, nav_floor.y, world.agent_mask(floor_index), world.body_mask(floor_index))
	var init_angle: float = world.rng.randf_range(0.0, TAU)
	agent.set_heading_from(Vector2(cos(init_angle), sin(init_angle)))
	policy_state = PackedFloat32Array()
	prev_action = [0.0, 0.0, 0.0]
	rewards.reset()
	episode += 1
	decision_steps = 0
	stumbles = 0
	adrenaline_peak = agent.ADRENALINE_BASE
	adrenaline_sum = 0.0
	adrenaline_ticks = 0
	window_contacts = 0
	window_push = 0.0
	window_hazard = 0.0
	partial_sign_available = world.rng.randf() < PARTIAL_SIGN_PROB
	previous_distance = nav.building_distance(floor_index, spawn_pos)
	max_steps = base_steps
	var step_distance: float = nav.max_distance() if world.drill else previous_distance
	if step_distance < INF and step_distance > 0.0:
		max_steps = maxi(base_steps, int(ceil(step_distance * STEPS_PER_METER)) + STEP_MARGIN)
	var idx: int = nav.cell_at(spawn_pos)
	current_room = room_key(nav_floor.room_of[idx]) if idx >= 0 and nav_floor.room_of[idx] >= 0 else -1
	current_door = -1
	door_since_room = -1
	last_door = -1
	room_visits = {}
	if current_room >= 0:
		room_visits[current_room] = 1
	door_passes = {}
	visit_key = visit_cell(spawn_pos)
	visited_cells = {visit_key: 1}
	recent_positions = []
	cycle_positions = []
	novel_cells_awarded = 0
	current_zone = zone_key_for(spawn_pos, idx)
	visited_zones = {current_zone: 1}
	zone_linger_steps = 0
	room_novelty_awarded = 0
	prev_move_dir = Vector2.ZERO
	cycle_events = 0
	discovered_blocked = {}


func visit_cell(p: Vector2) -> Vector3i:
	return Vector3i(floori(p.x / VISIT_CELL), floori(p.y / VISIT_CELL), floor_index if stair == null else 100 + stair.index)


func zone_key_for(p: Vector2, idx: int) -> Vector3i:
	if stair == null and nav_floor != null and idx >= 0 and idx < nav_floor.room_of.size() and nav_floor.room_of[idx] >= 0:
		return Vector3i(0, int(nav_floor.room_of[idx]), floor_index)
	return Vector3i(1, floori(p.x / ZONE_CELL), floori(p.y / ZONE_CELL) + floor_index * 10000)


func zone_has_exit_or_stair(pos: Vector2) -> bool:
	if stair != null or nav_floor == null:
		return true
	for point in open_exits_on_floor():
		if pos.distance_to(point) <= 3.0:
			return true
	if nav != null and nav.multifloor:
		for s in nav_floor.stairs_out:
			if s.d_foot < INF and pos.distance_to(s.src_point()) <= 3.0:
				return true
	return false


func room_key(room: int) -> int:
	return floor_index * 100000 + room


func door_key(door: int) -> int:
	return floor_index * 100000 + door


func update_stair(pos: Vector2) -> void:
	if not nav.multifloor:
		return
	if stair != null:
		var x: float = stair.along(pos)
		if x < -STAIR_EXIT_MARGIN:
			leave_stair(stair.lo)
		elif x > stair.run + STAIR_EXIT_MARGIN:
			leave_stair(stair.hi)
		elif absf(stair.lateral(pos)) > stair.width * 0.5 + STAIR_ESCAPE:
			leave_stair(stair.lo if x < stair.run * 0.5 else stair.hi)
		return
	for s in nav.stairs_touching(floor_index):
		if not s.inside(pos, STAIR_ENTRY_PAD):
			continue
		if absf(s.lateral(pos)) > s.width * 0.5 + 0.05:
			continue
		var x: float = s.along(pos)
		if (floor_index == s.lo and x >= -STAIR_ENTRY_PAD and x <= STAIR_ENTRY_DEPTH) or (floor_index == s.hi and x >= s.run - STAIR_ENTRY_DEPTH and x <= s.run + STAIR_ENTRY_PAD):
			enter_stair(s)
			return


func enter_stair(s) -> void:
	stair = s
	agent.ramp = s
	agent.follow_ground()
	agent.collision_layer = world.stair_agent_layer(s)
	agent.collision_mask = world.stair_body_mask(s)
	if not self in world.stair_agents:
		world.stair_agents.append(self)
	current_door = -1


func clear_stair() -> void:
	if stair == null:
		return
	world.stair_agents.erase(self)
	stair = null
	agent.ramp = null


func leave_stair(next_floor: int) -> void:
	var leaving = stair
	clear_stair()
	if next_floor != floor_index:
		change_floor(next_floor)
	var pos: Vector2 = agent.plane_position()
	var idx: int = nav.cell_at(pos)
	if idx < 0 or nav_floor.in_floor[idx] == 0 or nav_floor.raw[idx] == 1:
		var fallback: Vector2 = leaving.foot_point if leaving != null and floor_index == leaving.lo else (leaving.top_point if leaving != null else pos)
		var near: int = nav.nearest_walkable(nav_floor, fallback)
		var safe_p: Vector2 = nav.center(near) if near >= 0 else fallback
		agent.global_position = Vector3(safe_p.x, nav_floor.y + agent.HALF_HEIGHT, safe_p.y)
	agent.floor_y = nav_floor.y
	agent.follow_ground()
	agent.collision_layer = world.agent_mask(floor_index)
	agent.collision_mask = world.body_mask(floor_index)


func change_floor(next_floor: int) -> void:
	var previous := floor_index
	world.move_agent_floor(self, floor_index, next_floor)
	floor_index = next_floor
	nav_floor = nav.floors[floor_index]
	update_exit_targets()
	current_room = -1
	door_since_room = -1
	last_door = -1
	var ground: int = nav.ground
	var progress := absi(previous - ground) - absi(next_floor - ground)
	if progress > 0:
		floors_descended += progress
		total_descended += progress
		if absi(next_floor - ground) < absi(lowest_floor - ground):
			var newly_lower := absi(lowest_floor - ground) - absi(next_floor - ground)
			lowest_floor = next_floor
			gain("floor_down", newly_lower)


func near_stair_entry(pos: Vector2) -> bool:
	if not nav.multifloor:
		return false
	for s in nav.stairs_touching(floor_index):
		if s.inside(pos, STAIR_ENTRY_PAD + 0.1):
			return true
	return false


func track() -> void:
	if awaiting_decision or dormant or retired:
		return
	var pos: Vector2 = agent.plane_position()
	update_stair(pos)
	var idx: int = nav.cell_at(pos)
	var on_floor: bool = idx >= 0 and nav_floor.in_floor[idx] == 1
	if stair == null and not on_floor and nav.stair_band(floor_index, pos) == null and not near_stair_entry(pos):
		finish("off_floor")
		return
	var at_exit: bool = stair == null and on_floor and nav_floor.exit[idx] == 1
	if agent.fallen:
		update_pinning(pos)
		if at_exit:
			finish("exit")
		return
	agent.pinned = false
	remember_crowd(pos)
	var dt := get_physics_process_delta_time()
	var f_lvl: float = world.fire_grid.fire_at(floor_index, pos) if world != null and world.fire_grid != null else 0.0
	var s_lvl: float = world.fire_grid.smoke_at(floor_index, pos) if world != null and world.fire_grid != null else 0.0
	var h_lvl := clampf(maxf(hazard_level(pos, idx), maxf(f_lvl, s_lvl * 0.75)), 0.0, 1.0)
	window_hazard = maxf(window_hazard, h_lvl)
	update_physiology(pos, h_lvl, dt)
	if s_lvl > 0.15:
		gain("smoke_exposure", s_lvl / float(world.action_repeat))
	if f_lvl > 0.35:
		gain("fire_damage", f_lvl / float(world.action_repeat))
		agent.fire_exposure += f_lvl * dt * 0.45
		if agent.fire_exposure >= 1.0:
			finish("fire")
			return
	elif world != null and world.fire_grid != null:
		var f_near: float = world.fire_grid.fire_near(floor_index, pos, FIRE_PROXIMITY_RADIUS)
		if f_near > 0.1:
			gain("fire_proximity", f_near / float(world.action_repeat))
	if agent.wall_contact:
		gain("wall", 1.0 / world.action_repeat)
	if agent.agent_contact:
		gain("agent_contact", 1.0 / world.action_repeat)
	var d: float = nav.building_distance(floor_index, pos, stair)
	if d < INF:
		if previous_distance < INF:
			gain("progress", previous_distance - d)
		previous_distance = d
	if at_exit:
		finish("exit")
		return
	if stair != null or not on_floor:
		current_door = -1
	else:
		var door: int = nav_floor.door_of[idx]
		if door >= 0:
			current_door = door_key(door)
			door_since_room = current_door
		else:
			current_door = -1
			var room: int = nav_floor.room_of[idx]
			if room >= 0 and room_key(room) != current_room:
				enter_room(room)
	check_blocked_discovery(pos)
	var key := visit_cell(pos)
	if key != visit_key:
		visit_key = key
		if visited_cells.has(key):
			var mult := minf(float(visited_cells[key]), MAX_REVISIT_MULT)
			gain("cell_revisit", mult)
		elif novel_cells_awarded < MAX_NOVEL_CELLS:
			novel_cells_awarded += 1
			gain("novel_cell")
		visited_cells[key] = visited_cells.get(key, 0) + 1
	if stair == null and on_floor:
		var zkey := zone_key_for(pos, idx)
		if zkey != current_zone:
			current_zone = zkey
			zone_linger_steps = 0
			if knowledge == Knowledge.UNFAMILIAR and not visited_zones.has(zkey):
				if room_novelty_awarded < MAX_ROOM_NOVELTY:
					room_novelty_awarded += 1
					gain("room_novelty_bonus")
			visited_zones[zkey] = visited_zones.get(zkey, 0) + 1


func enter_room(room_index: int) -> void:
	var room := room_key(room_index)
	if door_since_room >= 0:
		door_passes[door_since_room] = door_passes.get(door_since_room, 0) + 1
		if door_passes[door_since_room] >= 2:
			gain("door_repeat")
		last_door = door_since_room
	if room_visits.has(room):
		gain("room_revisit")
	elif current_room >= 0 and current_room / 100000 == floor_index and nav_floor.rooms[room_index].best > nav_floor.rooms[current_room % 100000].best + DEAD_END_MARGIN:
		gain("dead_end_room")
	room_visits[room] = room_visits.get(room, 0) + 1
	current_room = room
	door_since_room = -1


func finish_dormant() -> void:
	last_result = "dormant"
	last_episode_reward = 0.0
	last_episode_steps = decision_steps
	finished_stumbles = 0
	finished_descended = 0
	finished_start_floor = 0
	finished_floor = 0
	finished_knowledge = knowledge
	finished_active = false
	done = true
	start_episode()
	awaiting_decision = true


func finish(result: String) -> void:
	if retired:
		return
	if result == "reshuffle":
		last_result = "reshuffle"
		last_episode_reward = rewards.total()
		last_episode_steps = decision_steps
		finished_stumbles = stumbles
		finished_descended = floors_descended
		finished_start_floor = start_floor
		finished_floor = floor_index
		finished_knowledge = knowledge
		finished_active = not dormant
		done = true
		start_episode()
		awaiting_decision = true
		return
	if dormant:
		finish_dormant()
		return
	gain(result)
	episodes_done += 1
	if result == "exit":
		successes += 1
	last_result = result
	last_episode_reward = rewards.total()
	last_episode_steps = decision_steps
	finished_stumbles = stumbles
	finished_descended = floors_descended
	finished_start_floor = start_floor
	finished_floor = floor_index
	finished_knowledge = knowledge
	finished_active = true
	history.push_front(result == "exit")
	if history.size() > 50:
		history.pop_back()
	world.episode_finished(self, result == "exit")
	done = true
	if world.drill:
		if result == "exit":
			drill_exit_time = world.drill_time
		retire_agent()
		world.note_drill_finish(self)
		awaiting_decision = true
		return
	start_episode()
	awaiting_decision = true


func retire_agent() -> void:
	retired = true
	agent.requested_movement = Vector2.ZERO
	agent.sprint_intent = false
	agent.sprinting = false
	agent.velocity = Vector3.ZERO
	agent.collision_layer = 0
	agent.collision_mask = 0
	agent.visible = false
	agent.set_physics_process(false)
	clear_stair()
	if world.floor_members.has(floor_index):
		world.floor_members[floor_index].erase(self)


func begin_decision() -> bool:
	awaiting_decision = false
	partial_sign_available = world.rng.randf() < PARTIAL_SIGN_PROB
	gain("time")
	if agent.sprinting:
		gain("sprint", 1.0 - agent.stamina)
		if agent.wall_contact or agent.agent_contacts > 0 or agent.current_speed() < 0.5 * agent.walk_speed:
			gain("sprint_waste")
		elif agent.stamina > 0.25 and not agent.exhausted:
			gain("sprint_smart")
	if not agent.fallen:
		var pos: Vector2 = agent.plane_position()
		recent_positions.append(pos)
		if recent_positions.size() > IDLE_WINDOW:
			recent_positions.pop_front()
		if recent_positions.size() == IDLE_WINDOW and recent_positions[0].distance_to(pos) < IDLE_DISTANCE:
			gain("idle")
		cycle_positions.append(pos)
		if cycle_positions.size() > CYCLE_WINDOW:
			cycle_positions.pop_front()
		if cycle_positions.size() == CYCLE_WINDOW:
			var path_len := 0.0
			for ci in range(1, cycle_positions.size()):
				path_len += cycle_positions[ci - 1].distance_to(cycle_positions[ci])
			var net_disp: float = cycle_positions[0].distance_to(pos)
			if path_len >= CYCLE_PATH_MIN and net_disp <= CYCLE_NET_MAX:
				cycle_events += 1
				gain("cycle")
		if knowledge == Knowledge.UNFAMILIAR and stair == null:
			zone_linger_steps += 1
			if zone_linger_steps > DEAD_END_LINGER_GRACE and not zone_has_exit_or_stair(pos):
				var linger_mult := minf(1.0 + float(zone_linger_steps - DEAD_END_LINGER_GRACE) * 0.15, DEAD_END_LINGER_MAX_MULT)
				gain("dead_end_linger_pen", linger_mult)
		consider_stumble()
	decision_steps += 1
	if not world.drill and decision_steps >= max_steps:
		finish("timeout")
		return false
	return not agent.fallen


func consider_stumble() -> void:
	var chance := stumble_chance()
	window_contacts = 0
	window_push = 0.0
	window_hazard = 0.0
	if chance <= 0.0 or world.rng.randf() >= chance:
		return
	stumbles += 1
	gain("stumble")
	recent_positions.clear()
	agent.fall(agent.recovery_duration(world.rng))


func stumble_chance() -> float:
	var speed_ratio := clampf(agent.current_speed() / maxf(agent.nominal_limit(), 0.1), 0.0, 2.0)
	var crowd := 0.0
	if window_contacts > 0:
		var push_ratio := clampf(window_push / CROWD_PUSH_SCALE, 0.0, 3.0)
		var pressure := float(window_contacts) * (CROWD_SPEED_BASE + speed_ratio) * (CROWD_PUSH_BASE + push_ratio)
		crowd = CROWD_CONTACT_RATE * pressure
	var excess := 0.0
	if speed_ratio > HAZARD_SPEED_START:
		excess = clampf((speed_ratio - HAZARD_SPEED_START) / (1.0 - HAZARD_SPEED_START), 0.0, 1.5)
	var chance := crowd + HAZARD_RATE * window_hazard * excess
	if agent.sprinting:
		chance *= SPRINT_STUMBLE_MULT
	elif agent.exhausted:
		chance *= EXHAUSTED_STUMBLE_MULT
	return clampf(chance, 0.0, STUMBLE_CAP)


func remember_crowd(pos: Vector2) -> void:
	var contacts := 0
	var push := 0.0
	var reach: float = agent.RADIUS * 2.0 + CONTACT_REACH
	var y: float = agent.global_position.y
	for other in world.perceivable(self):
		if other == self or other.dormant or other.retired or absf(other.agent.global_position.y - y) > agent.HALF_HEIGHT:
			continue
		var offset: Vector2 = other.agent.plane_position() - pos
		var dist := offset.length()
		if dist > reach or dist < 0.01:
			continue
		contacts += 1
		var away := offset / dist
		var rel := Vector2(other.agent.velocity.x - agent.velocity.x, other.agent.velocity.z - agent.velocity.z)
		push += maxf(0.0, -rel.dot(away))
	contacts = maxi(contacts, agent.agent_contacts)
	push = maxf(push, agent.contact_push)
	window_contacts = maxi(window_contacts, contacts)
	window_push = maxf(window_push, push)


func update_physiology(pos: Vector2, h_lvl: float, delta: float) -> void:
	var close_agents := 0
	var contagion := 0.0
	var y: float = agent.global_position.y
	var r2 := CROWD_RADIUS * CROWD_RADIUS
	for other in world.perceivable(self):
		if other == self or other.dormant or other.retired:
			continue
		if absf(other.agent.global_position.y - y) > agent.HALF_HEIGHT * 1.5:
			continue
		if other.agent.plane_position().distance_squared_to(pos) <= r2:
			close_agents += 1
			var excess: float = maxf(0.0, other.agent.adrenaline - agent.ADRENALINE_BASE)
			contagion = maxf(contagion, excess)
	var density := clampf(float(close_agents) / CROWD_SCALE, 0.0, 1.0)
	var push_p := clampf(float(agent.agent_contacts) * 0.25 + agent.contact_push * 0.2, 0.0, 1.0)
	var crowd_pressure := clampf(density + push_p, 0.0, 1.0)
	var stalled := 0.0
	if agent.requested_movement.length() > 0.25 and (agent.current_speed() < 0.35 * agent.walk_speed or agent.wall_contact):
		stalled = 1.0
	var time_u: float = world.escape_time_urgency() if world != null and world.has_method("escape_time_urgency") else 0.0
	agent.update_adrenaline(delta, h_lvl, crowd_pressure, stalled, contagion, time_u)
	adrenaline_peak = maxf(adrenaline_peak, agent.adrenaline)
	adrenaline_sum += agent.adrenaline
	adrenaline_ticks += 1


func hazard_level(pos: Vector2, idx: int) -> float:
	if nav.multifloor:
		return multifloor_hazard(pos, idx)
	var level := 0.0
	var zone := STAIR_HAZARD if nav_floor.exit_rule == "stair access" else DOOR_HAZARD
	if idx >= 0 and nav_floor.door_of[idx] >= 0:
		level = DOOR_HAZARD
	if idx >= 0 and nav_floor.exit[idx] == 1:
		level = maxf(level, zone)
	var nearest := INF
	for point in open_exits_on_floor():
		nearest = minf(nearest, pos.distance_to(point))
	if nearest < HAZARD_RADIUS:
		level = maxf(level, (1.0 - nearest / HAZARD_RADIUS) * zone)
	return level


func multifloor_hazard(pos: Vector2, idx: int) -> float:
	if stair != null:
		return STAIR_HAZARD
	var level := 0.0
	if idx >= 0 and nav_floor.door_of[idx] >= 0:
		level = DOOR_HAZARD
	if idx >= 0 and nav_floor.exit[idx] == 1:
		level = maxf(level, DOOR_HAZARD)
	for point in open_exits_on_floor():
		var dist := pos.distance_to(point)
		if dist < HAZARD_RADIUS:
			level = maxf(level, (1.0 - dist / HAZARD_RADIUS) * DOOR_HAZARD)
	for s in nav.stairs_touching(floor_index):
		var end: Vector2 = s.mid_high if floor_index == s.hi else s.mid_low
		var dist := pos.distance_to(end)
		if dist < HAZARD_RADIUS:
			level = maxf(level, (1.0 - dist / HAZARD_RADIUS) * STAIR_HAZARD)
	return level


func zero_array(n: int) -> Array:
	var arr := []
	arr.resize(n)
	arr.fill(0.0)
	return arr


func get_obs_space() -> Dictionary:
	return {
		"obs": {"size": [OBS_SIZE], "space": "box"},
		"critic": {"size": [CRITIC_SIZE], "space": "box"},
	}


func get_obs() -> Dictionary:
	if world == null or nav == null or nav_floor == null or dormant or retired:
		return {"obs": zero_array(OBS_SIZE), "critic": zero_array(CRITIC_SIZE)}
	var obs := []
	obs.append_array(ray_observation())
	obs.append_array(entity_observation())
	obs.append_array(proprio_observation())
	return {"obs": obs, "critic": critic_observation()}


func get_actor_obs() -> Array:
	if world == null or nav == null or nav_floor == null or dormant or retired:
		return zero_array(OBS_SIZE)
	var obs := []
	obs.append_array(ray_observation())
	obs.append_array(entity_observation())
	obs.append_array(proprio_observation())
	return obs


func ray_observation() -> Array:
	var values := []
	ray_hits.clear()
	ray_doors.clear()
	ray_agents.clear()
	object_ray_distance = -1.0
	if world == null or nav == null or nav_floor == null or dormant or retired:
		return zero_array(RAY_COUNT * RAY_CHANNELS)
	var space := agent.get_world_3d().direct_space_state
	var pos: Vector2 = agent.plane_position()
	var from := agent.global_position + Vector3(0.0, RAY_LIFT, 0.0)
	var query := PhysicsRayQueryParameters3D.new()
	if stair == null:
		query.collision_mask = world.wall_mask(floor_index) | world.door_mask(floor_index)
	else:
		query.collision_mask = world.stair_bit() | world.wall_mask(stair.lo) | world.door_mask(stair.lo) | world.wall_mask(stair.hi) | world.door_mask(stair.hi)
	query.exclude = [agent.get_rid()]
	query.from = from
	var has_floor_exits: bool = stair == null and not open_exits_on_floor().is_empty()
	var check_stairs_down: bool = stair == null and nav.multifloor and not nav_floor.stairs_out.is_empty()
	var cur_along: float = stair.toward(stair.along(pos)) if stair != null else 0.0
	var on_stair: bool = stair != null
	var band_reach: float = nav.STAIR_BAND_REACH
	var stair_list := []
	var stair_src := PackedVector2Array()
	if check_stairs_down:
		var reach := RAY_LENGTH + RAY_MARCH_STEP + 1.0
		for s in nav_floor.stairs_out:
			if s.d_foot == INF:
				continue
			var sp: Vector2 = s.src_point()
			var half_run: float = s.run * 0.5
			var mid: Vector2 = s.mid_low + s.u * half_run
			var half_len: float = half_run + band_reach
			var half_wide: float = s.width * 0.5 + 0.15
			var bound := sqrt(half_len * half_len + half_wide * half_wide)
			if pos.distance_to(mid) <= reach + bound or pos.distance_to(sp) <= reach + 0.55:
				stair_list.append(s)
				stair_src.append(sp)
	var stair_count := stair_list.size()
	var exit_arr: PackedByteArray = nav_floor.exit
	var door_arr: PackedInt32Array = nav_floor.door_of
	var ox: float = nav.origin.x
	var oy: float = nav.origin.y
	var gw: int = nav.width
	var gh: int = nav.height
	var cell: float = nav.CELL
	ensure_ray_dirs()
	var yaw: float = agent.heading_yaw()
	var smoke_here: float = world.fire_grid.smoke_at(floor_index, pos) if world != null and world.fire_grid != null else 0.0
	var eff_ray_len := lerpf(RAY_LENGTH, 2.2, clampf(smoke_here, 0.0, 1.0))
	var axis_f := Vector2(-sin(yaw), -cos(yaw))
	var axis_r := Vector2(cos(yaw), -sin(yaw))

	for k in RAY_COUNT:
		var l: Vector2 = ray_dirs[k]
		var dir2: Vector2 = axis_r * l.x + axis_f * l.y
		query.to = from + Vector3(dir2.x, 0.0, dir2.y) * eff_ray_len
		var hit := space.intersect_ray(query)
		var phys_dist := eff_ray_len
		var phys_is_wall := false
		var phys_is_door := false
		var hit_point := query.to
		if not hit.is_empty():
			phys_dist = from.distance_to(hit.position)
			hit_point = hit.position
			if hit.collider.has_meta("door"):
				phys_is_door = true
			else:
				phys_is_wall = true
			if hit.collider.has_meta("user_object") and (object_ray_distance < 0.0 or phys_dist < object_ray_distance):
				object_ray_distance = phys_dist
			if hit.collider.has_meta("blocked_exit"):
				discovered_blocked[int(hit.collider.get_meta("blocked_exit"))] = true

		var exit_dist := INF
		var stair_dist := INF
		var door_cell_dist := INF
		var exit_open := has_floor_exits
		var door_open := not on_stair
		var stair_open := stair_count > 0
		var t := RAY_MARCH_STEP
		while t <= phys_dist + 0.001:
			var sample_t := minf(t, phys_dist)
			var p := pos + dir2 * sample_t
			if on_stair:
				if stair.inside(p, 0.15) and stair.toward(stair.along(p)) < cur_along - 0.05:
					stair_dist = sample_t
					break
			else:
				if exit_open or door_open:
					var cx := int(floorf((p.x - ox) / cell))
					var cy := int(floorf((p.y - oy) / cell))
					if cx >= 0 and cy >= 0 and cx < gw and cy < gh:
						var idx := cy * gw + cx
						if exit_open and exit_arr[idx] == 1:
							exit_dist = sample_t
							exit_open = false
						if door_open and door_arr[idx] >= 0:
							door_cell_dist = sample_t
							door_open = false
				if stair_open:
					for j in stair_count:
						var s = stair_list[j]
						if s.in_band(p, floor_index, band_reach, 0.15) or s.inside(p, 0.15) or p.distance_to(stair_src[j]) <= 0.55:
							stair_dist = sample_t
							stair_open = false
							break
				if not exit_open and not door_open and not stair_open:
					break
			if t >= phys_dist:
				break
			t += RAY_MARCH_STEP

		var first_dist := phys_dist
		if exit_dist < first_dist:
			first_dist = exit_dist
		if stair_dist < first_dist:
			first_dist = stair_dist
		if door_cell_dist < first_dist and not phys_is_door:
			first_dist = door_cell_dist

		var c0 := clampf(first_dist / RAY_LENGTH, 0.0, 1.0)
		var c4 := 1.0 if exit_dist < INF else 0.0
		var c3 := 1.0 if stair_dist < INF else 0.0
		var c2 := 1.0 if (phys_is_door and phys_dist <= first_dist + 0.35) or (door_cell_dist < phys_dist and door_cell_dist <= first_dist + 0.1) else 0.0
		var c1 := 1.0 if phys_is_wall and c2 == 0.0 and c3 == 0.0 and c4 == 0.0 else 0.0

		values.append(c0)
		values.append(c1)
		values.append(c2)
		values.append(c3)
		values.append(c4)
		ray_hits.append(from + Vector3(dir2.x, 0.0, dir2.y) * first_dist if first_dist < phys_dist else hit_point)
		ray_doors.append(c2 > 0.5 or c4 > 0.5)
		ray_agents.append(c3 > 0.5)
	return values


func make_token(rel_local: Vector2, dist: float, rel_vel_local: Vector2, kind: int) -> Array:
	var tok := [
		1.0,
		clampf(rel_local.x / ENTITY_RADIUS, -1.0, 1.0),
		clampf(rel_local.y / ENTITY_RADIUS, -1.0, 1.0),
		clampf(dist / ENTITY_RADIUS, 0.0, 1.0),
		clampf(rel_vel_local.x / REL_VEL_SCALE, -1.0, 1.0),
		clampf(rel_vel_local.y / REL_VEL_SCALE, -1.0, 1.0),
		0.0,
		0.0,
		0.0,
		0.0,
		0.0,
	]
	tok[6 + kind] = 1.0
	return tok


func exit_sign_heading(pos: Vector2, sign_dir: Vector2) -> Vector2:
	var to_wp := route_waypoint_for_sign(pos) - pos
	if to_wp.length() > 0.05:
		return to_wp.normalized()
	return sign_dir.normalized() if sign_dir.length_squared() > 0.0001 else Vector2.ZERO


func exit_sign_token(pos: Vector2, sign_pos: Vector2, heading: Vector2) -> Array:
	var rel := world_to_local(sign_pos - pos)
	var dist := clampf(pos.distance_to(sign_pos), 0.0, ENTITY_RADIUS)
	var local_heading := world_to_local(heading).limit_length(1.0)
	return make_token(rel, dist, local_heading * REL_VEL_SCALE, 4)


func entity_observation() -> Array:
	var tokens := []
	entity_targets.clear()
	var pos: Vector2 = agent.plane_position()
	var y: float = agent.global_position.y
	var r2 := ENTITY_RADIUS * ENTITY_RADIUS

	var nearby_agents := []
	for other in world.perceivable(self):
		if other == self or other.dormant or other.retired:
			continue
		if absf(other.agent.global_position.y - y) > world.STAIR_VERTICAL_REACH:
			continue
		var d2: float = other.agent.plane_position().distance_squared_to(pos)
		if d2 <= r2:
			nearby_agents.append([d2, other])
	nearby_agents.sort_custom(func(a, b): return a[0] < b[0])
	visible_neighbors.clear()
	for i in mini(nearby_agents.size(), SIGHT_CHECKS):
		var entry: Array = nearby_agents[i]
		if visible_neighbors.size() >= MAX_AGENT_TOKENS:
			break
		if not in_sight(entry[1].agent):
			continue
		visible_neighbors.append(entry[1])
		var other_body: CharacterBody3D = entry[1].agent
		var rel_local := world_to_local(other_body.plane_position() - pos)
		var rel_vel := Vector2(other_body.velocity.x - agent.velocity.x, other_body.velocity.z - agent.velocity.z)
		tokens.append(make_token(rel_local, sqrt(entry[0]), world_to_local(rel_vel), 0))
		entity_targets.append([other_body.global_position.x, other_body.global_position.y, other_body.global_position.z, 0])

	if stair == null:
		var nearby_doors := []
		for d in nav_floor.doors:
			var d2: float = d.center.distance_squared_to(pos)
			if d2 <= r2:
				nearby_doors.append([d2, d.center])
		nearby_doors.sort_custom(func(a, b): return a[0] < b[0])
		var door_added := 0
		for entry in nearby_doors:
			if door_added >= MAX_DOOR_TOKENS:
				break
			var pt: Vector2 = entry[1]
			if not point_in_sight(pt, nav_floor.y):
				continue
			tokens.append(make_token(world_to_local(pt - pos), sqrt(entry[0]), Vector2.ZERO, 1))
			entity_targets.append([pt.x, nav_floor.y + 1.0, pt.y, 1])
			door_added += 1

	if nav.multifloor:
		if stair != null:
			var foot_pt: Vector2 = stair.dst_point()
			var dist := pos.distance_to(foot_pt)
			if dist <= ENTITY_RADIUS:
				tokens.append(make_token(world_to_local(foot_pt - pos), dist, Vector2.ZERO, 2))
				entity_targets.append([foot_pt.x, nav.floors[stair.lo].y + 1.0, foot_pt.y, 2])
		else:
			var nearby_stairs := []
			for s in nav_floor.stairs_out:
				if s.d_foot == INF:
					continue
				var in_b: bool = s.in_band(pos, floor_index, nav.STAIR_BAND_REACH, 0.2)
				var src_pt: Vector2 = s.src_point()
				var pt: Vector2 = s.src_entry() if in_b else src_pt
				var d2 := pos.distance_squared_to(pt)
				if d2 <= r2:
					nearby_stairs.append([d2, pt, in_b, src_pt])
			nearby_stairs.sort_custom(func(a, b): return a[0] < b[0])
			var stair_added := 0
			for entry in nearby_stairs:
				if stair_added >= MAX_STAIR_TOKENS:
					break
				var pt: Vector2 = entry[1]
				var in_b: bool = entry[2]
				var check_pt: Vector2 = entry[3]
				if not in_b and not point_in_sight(check_pt, nav_floor.y) and not nav.line_clear(nav_floor, pos, check_pt):
					continue
				tokens.append(make_token(world_to_local(pt - pos), sqrt(entry[0]), Vector2.ZERO, 2))
				entity_targets.append([pt.x, nav_floor.y + 1.0, pt.y, 2])
				stair_added += 1

	if stair == null:
		var seen := visible_exit(pos)
		if seen.visible:
			var ex_pos: Vector2 = seen.position
			tokens.append(make_token(world_to_local(ex_pos - pos), seen.distance, Vector2.ZERO, 3))
			entity_targets.append([ex_pos.x, nav_floor.y + 1.0, ex_pos.y, 3])

	var seen_sign := visible_exit_sign(pos)
	if seen_sign.visible:
		var sign_pt: Vector2 = seen_sign.pos
		tokens.append(exit_sign_token(pos, sign_pt, exit_sign_heading(pos, seen_sign.dir)))
		entity_targets.append([sign_pt.x, nav_floor.y + SIGN_MOUNT_HEIGHT, sign_pt.y, 4])
	else:
		var emit_sign := knowledge == Knowledge.FAMILIAR or (knowledge == Knowledge.PARTIAL and partial_sign_available)
		if emit_sign:
			var to_wp := route_waypoint_for_sign(pos) - pos
			if to_wp.length() > 0.05:
				var dir := to_wp.normalized()
				if knowledge == Knowledge.PARTIAL:
					dir = dir.rotated(partial_angle_offset)
				var local_dir := world_to_local(dir)
				tokens.append(make_token(local_dir * SIGN_DISTANCE, SIGN_DISTANCE, Vector2.ZERO, 4))
				var wp_pt := pos + dir * SIGN_DISTANCE
				entity_targets.append([wp_pt.x, nav_floor.y + 1.4, wp_pt.y, 4])

	var values := []
	for j in ENTITY_SLOTS:
		if j < tokens.size():
			values.append_array(tokens[j])
		else:
			values.append_array(EMPTY_TOKEN)
	return values


func proprio_observation() -> Array:
	var vel_local := world_to_local(Vector2(agent.velocity.x, agent.velocity.z))
	var spd: float = agent.current_speed()
	var stair_prog := 0.0
	if stair != null:
		stair_prog = clampf(1.0 - stair.toward(stair.along(agent.plane_position())) / maxf(stair.run, 0.01), 0.0, 1.0)
	var has_exits := not open_exits_on_floor().is_empty()
	var on_ground := 1.0 if stair == null and has_exits else 0.0
	var needs_stairs := 1.0 if stair == null and not has_exits else 0.0
	return [
		vel_local.x / RUN_SPEED_REF,
		vel_local.y / RUN_SPEED_REF,
		spd / RUN_SPEED_REF,
		clampf(agent.stamina, 0.0, 1.0),
		1.0 if agent.sprinting else 0.0,
		1.0 if agent.exhausted else 0.0,
		1.0 if agent.fallen else 0.0,
		agent.recovery_fraction(),
		1.0 if stair != null else 0.0,
		stair_prog,
		on_ground,
		needs_stairs,
		1.0 if agent.wall_contact else 0.0,
		clampf(float(agent.agent_contacts) / 4.0, 0.0, 1.0),
		float(prev_action[0]),
		float(prev_action[1]),
		float(prev_action[2]),
		clampf(agent.adrenaline, 0.0, 1.0),
		clampf(agent.walk_speed / 1.5, 0.0, 2.0),
		clampf(agent.stamina_regen_mult, 0.0, 2.5),
		clampf(agent.standup_mult, 0.0, 2.5),
		clampf(agent.panic_sens, 0.0, 2.5),
	]


func critic_observation() -> Array:
	var pos: Vector2 = agent.plane_position()
	var floor_dist: float
	if stair != null:
		floor_dist = pos.distance_to(stair.dst_point())
	elif not open_exits_on_floor().is_empty():
		floor_dist = nav.distance_at(nav_floor, pos)
	else:
		floor_dist = pos.distance_to(nav.nearest_target(nav_floor, pos))
	var floor_dist_norm := clampf(floor_dist / DISTANCE_SCALE, 0.0, 4.0) if floor_dist < INF else 4.0
	var full_dist: float = nav.building_distance(floor_index, pos, stair)
	var full_dist_norm := clampf(full_dist / DISTANCE_SCALE, 0.0, 4.0) if full_dist < INF else 4.0
	var to_wp := route_waypoint(pos) - pos
	var wp_local := world_to_local(to_wp.normalized()) if to_wp.length() > 0.05 else Vector2.ZERO
	var num_floors: int = nav.floors.size()
	var floor_frac := float(floor_index) / float(num_floors - 1) if num_floors > 1 else 0.0
	var floors_rem := float(floor_index) / float(maxi(num_floors - 1, 1)) if nav.multifloor else 0.0
	var close_agents := 0
	var y: float = agent.global_position.y
	var r2 := CROWD_RADIUS * CROWD_RADIUS
	for other in world.perceivable(self):
		if other == self or other.dormant or other.retired:
			continue
		if absf(other.agent.global_position.y - y) > world.STAIR_VERTICAL_REACH:
			continue
		if other.agent.plane_position().distance_squared_to(pos) <= r2:
			close_agents += 1
	var time_left := clampf(1.0 - float(decision_steps) / float(maxi(max_steps, 1)), 0.0, 1.0)
	var curr_frac := float(world.curriculum.level) / float(maxi(world.curriculum.max_level, 1))
	return [
		1.0,
		floor_dist_norm,
		full_dist_norm,
		wp_local.x,
		wp_local.y,
		floor_frac,
		floors_rem,
		1.0 if stair != null else 0.0,
		clampf(float(close_agents) / CROWD_SCALE, 0.0, 1.0),
		time_left,
		clampf(agent.stamina, 0.0, 1.0),
		curr_frac,
		1.0 if sees_exit() else 0.0,
		1.0 if knowledge == Knowledge.FAMILIAR else 0.0,
		1.0 if knowledge == Knowledge.PARTIAL else 0.0,
		1.0 if knowledge == Knowledge.UNFAMILIAR else 0.0,
	]


func in_sight(other: CharacterBody3D) -> bool:
	var lift := Vector3(0.0, RAY_LIFT, 0.0)
	var mask: int = world.wall_mask(floor_index) | (world.stair_bit() if nav.multifloor else 0)
	if stair != null:
		mask = world.stair_bit() | world.wall_mask(stair.lo) | world.wall_mask(stair.hi)
	var query := PhysicsRayQueryParameters3D.create(agent.global_position + lift, other.global_position + lift, mask)
	return agent.get_world_3d().direct_space_state.intersect_ray(query).is_empty()


func point_in_sight(target: Vector2, target_y: float) -> bool:
	var from := agent.global_position + Vector3(0.0, RAY_LIFT, 0.0)
	var to_full := Vector3(target.x, target_y + agent.HALF_HEIGHT + RAY_LIFT, target.y)
	var diff := to_full - from
	var length := diff.length()
	if length < 0.25:
		return true
	var to := from + diff * ((length - 0.15) / length)
	var mask: int = world.wall_mask(floor_index)
	if stair != null:
		mask = world.stair_bit() | world.wall_mask(stair.lo) | world.wall_mask(stair.hi)
	var query := PhysicsRayQueryParameters3D.create(from, to, mask)
	return agent.get_world_3d().direct_space_state.intersect_ray(query).is_empty()


func sample_knowledge() -> void:
	var w_fam := FAMILIAR_CHANCE
	var w_par := PARTIAL_CHANCE
	var w_unf := UNFAMILIAR_CHANCE
	if world != null and "knowledge_weights" in world and world.knowledge_weights.size() == 3:
		w_fam = maxf(0.0, float(world.knowledge_weights[0]))
		w_par = maxf(0.0, float(world.knowledge_weights[1]))
		w_unf = maxf(0.0, float(world.knowledge_weights[2]))
	var total := w_fam + w_par + w_unf
	if total <= 0.0:
		w_fam = FAMILIAR_CHANCE
		w_par = PARTIAL_CHANCE
		w_unf = UNFAMILIAR_CHANCE
		total = w_fam + w_par + w_unf
	var roll: float = world.rng.randf() * total
	if roll < w_fam:
		knowledge = Knowledge.FAMILIAR
	elif roll < w_fam + w_par:
		knowledge = Knowledge.PARTIAL
	else:
		knowledge = Knowledge.UNFAMILIAR
	partial_angle_offset = world.rng.randf_range(-PARTIAL_ANGLE_NOISE, PARTIAL_ANGLE_NOISE)


func check_blocked_discovery(pos: Vector2) -> void:
	if stair != null or nav_floor == null or floor_index != nav.ground:
		return
	for b_idx in nav_floor.blocked_indices:
		if discovered_blocked.has(b_idx):
			continue
		var bp: Vector2 = nav_floor.all_exits[b_idx]
		if pos.distance_to(bp) <= BLOCKED_DISCOVER_RADIUS:
			if point_in_sight(bp, nav_floor.y) or nav.line_clear(nav_floor, pos, bp):
				discovered_blocked[b_idx] = true


func route_waypoint_for_sign(pos: Vector2) -> Vector2:
	if stair == null and nav_floor != null and floor_index == nav.ground and not nav_floor.blocked_indices.is_empty() and discovered_blocked.is_empty():
		return nav.nominal_waypoint(floor_index, pos, stair, WAYPOINT_CELLS)
	return route_waypoint(pos)


func visible_exit_sign(pos: Vector2) -> Dictionary:
	if stair != null or nav_floor == null or world == null or not ("exit_signs" in world):
		return {"visible": false, "pos": Vector2.ZERO, "dir": Vector2.ZERO, "dist": INF}
	var best_dist := INF
	var best_pos := Vector2.ZERO
	var best_dir := Vector2.ZERO
	for sg in world.exit_signs:
		if int(sg.get("floor", -1)) != floor_index:
			continue
		var sp: Vector2 = sg.pos
		var dist := pos.distance_to(sp)
		if dist <= SIGN_SIGHT_RADIUS and dist < best_dist:
			if point_in_sight(sp, nav_floor.y) or nav.line_clear(nav_floor, pos, sp):
				best_dist = dist
				best_pos = sp
				best_dir = sg.dir
	return {"visible": best_dist < INF, "pos": best_pos, "dir": best_dir, "dist": best_dist}


func knowledge_name() -> String:
	return KNOWLEDGE_NAMES[knowledge]


func update_exit_targets() -> void:
	exit_targets.clear()
	for e in open_exits_on_floor():
		var idx: int = nav.cell_at(e)
		if idx >= 0 and nav_floor.free[idx] == 1:
			exit_targets.append(e)
		else:
			var near: int = nav.nearest_walkable(nav_floor, e)
			exit_targets.append(nav.center(near) if near >= 0 else e)


func visible_exit(pos: Vector2) -> Dictionary:
	var best_pos := Vector2.ZERO
	var best_dist := INF
	if stair != null or nav_floor == null:
		return {"visible": false, "position": best_pos, "distance": best_dist}
	var list := exit_targets if not exit_targets.is_empty() else open_exits_on_floor()
	for target in list:
		var dist := pos.distance_to(target)
		if dist <= EXIT_SIGHT_RADIUS and dist < best_dist:
			if point_in_sight(target, nav_floor.y) or nav.line_clear(nav_floor, pos, target):
				best_dist = dist
				best_pos = target
	return {"visible": best_dist < INF, "position": best_pos, "distance": best_dist}


func sees_exit() -> bool:
	if nav_floor == null or dormant or retired:
		return false
	return visible_exit(agent.plane_position()).visible


func route_target(pos: Vector2) -> Vector2:
	if stair != null:
		return stair.dst_point()
	return nav.nearest_target(nav_floor, pos)


func route_waypoint(pos: Vector2) -> Vector2:
	return nav.route_waypoint(floor_index, pos, stair, WAYPOINT_CELLS)


func on_stairs_text() -> String:
	if stair == null:
		return ""
	var climb: float = Vector2(agent.velocity.x, agent.velocity.z).dot(stair.u)
	var heading := "down" if climb < -0.05 else "up" if climb > 0.05 else "standing"
	return "on stairs %d-%d (%s)" % [stair.lo + 1, stair.hi + 1, heading]


func stamina_text() -> String:
	var pct := roundi(agent.stamina * 100.0)
	var state := "fallen" if agent.fallen else "exhausted" if agent.exhausted else "sprinting" if agent.sprinting else "walking" if agent.current_speed() > 0.25 else "idle"
	return "%d%% (%s)" % [pct, state]


func get_reward() -> float:
	if dormant or retired:
		return 0.0
	return reward


func get_action_space() -> Dictionary:
	return {"move": {"size": 3, "action_type": "continuous"}}


func set_action(action) -> void:
	if retired:
		agent.requested_movement = Vector2.ZERO
		agent.sprint_intent = false
		return
	if dormant:
		awaiting_decision = false
		agent.requested_movement = Vector2.ZERO
		agent.sprint_intent = false
		prev_action = [0.0, 0.0, 0.0]
		decision_steps += 1
		if not world.drill and decision_steps >= max_steps:
			finish_dormant()
		return
	if not begin_decision():
		agent.requested_movement = Vector2.ZERO
		agent.sprint_intent = false
		return
	var move = action["move"]
	var a0 := clampf(float(move[0]), -1.0, 1.0)
	var a1 := clampf(float(move[1]), -1.0, 1.0)
	var a2 := clampf(float(move[2]), -1.0, 1.0) if move.size() >= 3 else 0.0
	prev_action = [a0, a1, a2]
	var local_dir := Vector2(a0, a1).limit_length(1.0)
	if local_dir.length() > 0.2 and prev_move_dir.length() > 0.2:
		var jerk := (local_dir - prev_move_dir).length()
		if jerk > 0.6:
			gain("turn_jerk", jerk - 0.6)
	prev_move_dir = local_dir
	agent.requested_movement = to_world(local_dir)
	agent.sprint_intent = a2 > 0.0


func update_pinning(pos: Vector2) -> void:
	var y: float = agent.global_position.y
	var is_pinned := false
	for other in world.perceivable(self):
		if other == self or other.dormant or other.retired:
			continue
		if absf(other.agent.global_position.y - y) > agent.HALF_HEIGHT * 1.5:
			continue
		if other.agent.plane_position().distance_to(pos) <= agent.PIN_RADIUS:
			is_pinned = true
			break
	if is_pinned and not agent.pinned:
		agent.crush_incidents += 1
		world.crush_incidents += 1
		gain("pinned")
	agent.pinned = is_pinned


func apply_memory_loss(state: PackedFloat32Array, adr: float, hidden_size: int) -> PackedFloat32Array:
	if world == null or not world.memory_loss_enabled or adr <= 0.55 or state.is_empty():
		return state
	var panic := clampf((adr - 0.55) / 0.45, 0.0, 1.0) * clampf(world.memory_loss_strength, 0.0, 1.0)
	if panic <= 0.001:
		return state
	var out := state.duplicate()
	var hebb_keep := clampf(1.0 - 0.5 * panic, 0.25, 1.0)
	var noise_amp := 0.08 * panic
	var h_end := mini(hidden_size, out.size())
	for i in h_end:
		out[i] = clampf(out[i] + world.rng.randf_range(-noise_amp, noise_amp), -1.0, 1.0)
	for i in range(h_end, out.size()):
		out[i] = clampf(out[i] * hebb_keep + world.rng.randf_range(-noise_amp, noise_amp), -1.0, 1.0)
	if panic > 0.25 and not discovered_blocked.is_empty() and world.rng.randf() < 0.04 * panic:
		var keys := discovered_blocked.keys()
		discovered_blocked.erase(keys[0])
	return out


func set_player_action(world_move: Vector2, want_sprint: bool) -> void:
	if retired or dormant:
		agent.requested_movement = Vector2.ZERO
		agent.sprint_intent = false
		return
	if not begin_decision():
		agent.requested_movement = Vector2.ZERO
		agent.sprint_intent = false
		return
	var clamped := world_move.limit_length(1.0)
	var loc := world_to_local(clamped)
	prev_action = [loc.x, loc.y, 1.0 if want_sprint else -1.0]
	agent.requested_movement = clamped
	agent.sprint_intent = want_sprint


func policy_action(policy) -> Array:
	if policy == null or dormant or retired:
		return [0.0, 0.0, 0.0]
	var obs: Array = get_actor_obs()
	if policy.obs_size > 0 and obs.size() > policy.obs_size:
		obs = obs.slice(0, policy.obs_size)
	if policy.is_recurrent():
		if policy_state.is_empty():
			policy_state = policy.initial_state()
		var res: Dictionary = policy.step(obs, policy_state)
		var next_st: PackedFloat32Array = res["state"]
		policy_state = apply_memory_loss(next_st, agent.adrenaline, policy.hidden_size)
		last_attention_links.clear()
		var attn_w: PackedFloat32Array = policy.get_last_attention_weights()
		var lim: int = mini(attn_w.size(), mini(entity_targets.size(), ENTITY_SLOTS))
		for ai in lim:
			var w := float(attn_w[ai])
			if w > 0.01:
				var tgt: Array = entity_targets[ai]
				last_attention_links.append([float(tgt[0]), float(tgt[1]), float(tgt[2]), w, int(tgt[3])])
		last_attention_links.sort_custom(func(a, b): return a[3] > b[3])
		if last_attention_links.size() > 5:
			last_attention_links.resize(5)
		return res["action"]
	return policy.act(obs)


func guide_action() -> Array:
	if dormant or retired or agent.fallen:
		return [0.0, 0.0, 0.0]
	var pos: Vector2 = agent.plane_position()
	var to_waypoint := route_waypoint(pos) - pos
	var world_dir := to_waypoint.normalized() if to_waypoint.length() > 0.05 else Vector2.ZERO
	var local_dir := world_to_local(world_dir)
	var dist: float = nav.building_distance(floor_index, pos, stair)
	var want_sprint: bool = stair == null and dist > 4.0 and dist < INF and agent.stamina > 0.5 and not agent.exhausted and world_dir != Vector2.ZERO
	return [clampf(local_dir.x, -1.0, 1.0), clampf(local_dir.y, -1.0, 1.0), 1.0 if want_sprint else -1.0]


func success_rate() -> float:
	if history.is_empty():
		return 0.0
	var sum := 0.0
	for h in history:
		sum += 1.0 if h else 0.0
	return sum / history.size()


func get_info() -> Dictionary:
	if world == null:
		return {}
	var bpath = world.get("building_path")
	if bpath == null or str(bpath) == "":
		bpath = world.loader.source if world.loader != null else ""
	var is_active := finished_active if done else (not dormant and not retired)
	var info := {
		"floor": (finished_floor if done else floor_index) + 1,
		"start_floor": (finished_start_floor if done else start_floor) + 1,
		"floors_descended": finished_descended if done else floors_descended,
		"total_descended": total_descended,
		"on_stair": stair != null,
		"multifloor": nav.multifloor,
		"episode_index": episode,
		"step": decision_steps,
		"geodesic": previous_distance,
		"episodes_done": episodes_done,
		"successes": successes,
		"last_result": last_result,
		"last_episode_reward": last_episode_reward,
		"stumbles": finished_stumbles if done else stumbles,
		"knowledge": KNOWLEDGE_NAMES[finished_knowledge if done else knowledge],
		"curriculum_level": world.curriculum.level,
		"curriculum_max": world.curriculum.max_level,
		"process_success_rate": world.curriculum.success_rate(),
		"active": is_active,
		"stamina": agent.stamina,
		"building": str(bpath),
	}
	if world.drill:
		info["drill"] = true
		info["drill_done"] = world.drill_complete
		info["drill_time_s"] = world.drill_time
		info["slow"] = agent.slow
		info["evac_time_s"] = drill_exit_time
		info["retired"] = retired
		if world.drill_complete and not world.drill_report_cache.is_empty():
			info["drill_report"] = world.drill_report_cache
	return info
