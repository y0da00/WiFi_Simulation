extends AIController3D

const Rewards = preload("res://rl/evac_rewards.gd")

const RAY_COUNT = 16
const RAY_LENGTH = 6.0
const RAY_LIFT = 0.2
const WAYPOINT_CELLS = 8
const DISTANCE_SCALE = 25.0
const IDLE_WINDOW = 12
const IDLE_DISTANCE = 0.5
const VISIT_CELL = 0.5
const MAX_ROOM_VISITS = 4.0
const MAX_DOOR_PASSES = 3.0
const DEAD_END_MARGIN = 0.05
const NEIGHBOR_COUNT = 3
const NEIGHBOR_RADIUS = 6.0
const SIGHT_CHECKS = 8
const RELATIVE_SPEED_SCALE = 2.0
const CROWD_SCALE = 8.0
const CONTACT_REACH = 0.04
const STUMBLE_CAP = 0.045
const CROWD_CONTACT_RATE = 0.0035
const CROWD_SPEED_BASE = 0.4
const CROWD_PUSH_SCALE = 2.5
const CROWD_PUSH_BASE = 0.35
const HAZARD_RATE = 0.008
const HAZARD_SPEED_START = 0.62
const HAZARD_RADIUS = 1.2
const DOOR_HAZARD = 0.55
const STAIR_HAZARD = 1.0
const NORMAL_SPEED_OBS_MAX = 1.2
const EXIT_SIGHT_RADIUS = 8.0
const FAMILIAR_CHANCE = 0.30
const PARTIAL_CHANCE = 0.40
const UNFAMILIAR_CHANCE = 0.30
const PARTIAL_ANGLE_NOISE = PI * 40.0 / 180.0
const STAIR_ENTRY_DEPTH = 0.6
const STAIR_ESCAPE = 0.35
const STEPS_PER_METER = 12.0
const STEP_MARGIN = 100
const STAIR_VERTICAL_SCALE = 1.0

enum Knowledge {FAMILIAR, PARTIAL, UNFAMILIAR}
const KNOWLEDGE_NAMES = ["familiar", "partial", "unfamiliar"]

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
var window_contacts := 0
var window_push := 0.0
var window_hazard := 0.0
var ray_hits := []
var ray_doors := []
var ray_agents := []
var visible_neighbors := []
var knowledge := Knowledge.FAMILIAR
var finished_knowledge := Knowledge.FAMILIAR
var partial_angle_offset := 0.0
var exit_targets := []
var awaiting_decision := false

var episodes_done := 0
var successes := 0
var stumbles := 0
var finished_stumbles := 0
var last_result := ""
var last_episode_reward := 0.0
var last_episode_steps := 0
var history := []
var retired := false
var drill_exit_time := -1.0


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
	if retired:
		return
	track()


func gain(term: String, amount := 1.0) -> void:
	reward += rewards.add(term, amount)


func start_episode() -> void:
	if world.drill:
		retired = false
		drill_exit_time = -1.0
		agent.set_physics_process(true)
		agent.visible = true
		world.ensure_drill_live()
	clear_stair()
	var spawn = world.pick_spawn(self)
	world.move_agent_floor(self, floor_index, spawn.floor)
	floor_index = spawn.floor
	start_floor = floor_index
	lowest_floor = floor_index
	floors_descended = 0
	nav_floor = nav.floors[floor_index]
	update_exit_targets()
	sample_knowledge()
	agent.sample_max_speed(world.rng)
	agent.set_knowledge_marker(knowledge)
	agent.place(spawn.position, nav_floor.y, world.agent_mask(floor_index), world.body_mask(floor_index))
	rewards.reset()
	episode += 1
	decision_steps = 0
	stumbles = 0
	window_contacts = 0
	window_push = 0.0
	window_hazard = 0.0
	previous_distance = nav.building_distance(floor_index, spawn.position)
	max_steps = base_steps
	var step_distance = nav.max_distance() if world.drill else previous_distance
	if step_distance < INF and step_distance > 0.0:
		max_steps = max(base_steps, int(ceil(step_distance * STEPS_PER_METER)) + STEP_MARGIN)
	var idx = nav.cell_at(spawn.position)
	current_room = room_key(nav_floor.room_of[idx]) if idx >= 0 and nav_floor.room_of[idx] >= 0 else -1
	current_door = -1
	door_since_room = -1
	last_door = -1
	room_visits = {}
	if current_room >= 0:
		room_visits[current_room] = 1
	door_passes = {}
	visit_key = visit_cell(spawn.position)
	visited_cells = {visit_key: 1}
	recent_positions = []


func visit_cell(p: Vector2) -> Vector3i:
	return Vector3i(floori(p.x / VISIT_CELL), floori(p.y / VISIT_CELL), floor_index if stair == null else 100 + stair.index)


func room_key(room: int) -> int:
	return floor_index * 100000 + room


func door_key(door: int) -> int:
	return floor_index * 100000 + door


func update_stair(pos: Vector2) -> void:
	if not nav.multifloor:
		return
	if stair != null:
		var x = stair.along(pos)
		if x < 0.0:
			leave_stair(stair.lo)
		elif x > stair.run:
			leave_stair(stair.hi)
		elif abs(stair.lateral(pos)) > stair.width * 0.5 + STAIR_ESCAPE:
			leave_stair(stair.lo if x < stair.run * 0.5 else stair.hi)
		return
	for s in nav.stairs_touching(floor_index):
		if not s.inside(pos):
			continue
		var x = s.along(pos)
		if (floor_index == s.lo and x <= STAIR_ENTRY_DEPTH) or (floor_index == s.hi and x >= s.run - STAIR_ENTRY_DEPTH):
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
	clear_stair()
	if next_floor != floor_index:
		change_floor(next_floor)
	agent.floor_y = nav_floor.y
	agent.follow_ground()
	agent.collision_layer = world.agent_mask(floor_index)
	agent.collision_mask = world.body_mask(floor_index)


func change_floor(next_floor: int) -> void:
	var previous = floor_index
	world.move_agent_floor(self, floor_index, next_floor)
	floor_index = next_floor
	nav_floor = nav.floors[floor_index]
	update_exit_targets()
	current_room = -1
	door_since_room = -1
	last_door = -1
	if next_floor < previous:
		floors_descended += previous - next_floor
		total_descended += previous - next_floor
		if next_floor < lowest_floor:
			var newly_lower = lowest_floor - next_floor
			lowest_floor = next_floor
			gain("floor_down", newly_lower)


func track() -> void:
	if awaiting_decision:
		return
	var pos = agent.plane_position()
	update_stair(pos)
	var idx = nav.cell_at(pos)
	var on_floor = idx >= 0 and nav_floor.in_floor[idx] == 1
	if stair == null and not on_floor and nav.stair_band(floor_index, pos) == null:
		finish("off_floor")
		return
	var at_exit = stair == null and on_floor and nav_floor.exit[idx] == 1
	if agent.fallen:
		if at_exit:
			finish("exit")
		return
	remember_crowd(pos)
	window_hazard = max(window_hazard, hazard_level(pos, idx))
	if agent.wall_contact:
		gain("wall", 1.0 / world.action_repeat)
	if agent.agent_contact:
		gain("agent_contact", 1.0 / world.action_repeat)
	var d = nav.building_distance(floor_index, pos, stair)
	if d < INF:
		gain("progress", previous_distance - d)
		previous_distance = d
	if at_exit:
		finish("exit")
		return
	if stair != null or not on_floor:
		current_door = -1
	else:
		var door = nav_floor.door_of[idx]
		if door >= 0:
			current_door = door_key(door)
			door_since_room = current_door
		else:
			current_door = -1
			var room = nav_floor.room_of[idx]
			if room >= 0 and room_key(room) != current_room:
				enter_room(room)
	var key = visit_cell(pos)
	if key != visit_key:
		visit_key = key
		if visited_cells.has(key):
			gain("cell_revisit")
		visited_cells[key] = visited_cells.get(key, 0) + 1


func enter_room(room_index: int) -> void:
	var room = room_key(room_index)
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


func finish(result: String) -> void:
	if retired:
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
	gain("time")
	if not agent.fallen:
		var pos = agent.plane_position()
		recent_positions.append(pos)
		if recent_positions.size() > IDLE_WINDOW:
			recent_positions.pop_front()
		if recent_positions.size() == IDLE_WINDOW and recent_positions[0].distance_to(pos) < IDLE_DISTANCE:
			gain("idle")
		consider_stumble()
	decision_steps += 1
	if not world.drill and decision_steps >= max_steps:
		finish("timeout")
		return false
	return not agent.fallen


func consider_stumble() -> void:
	var chance = stumble_chance()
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
	var speed_ratio = clamp(Vector2(agent.velocity.x, agent.velocity.z).length() / agent.nominal_limit(), 0.0, 1.5)
	var crowd = 0.0
	if window_contacts > 0:
		var push_ratio = clamp(window_push / CROWD_PUSH_SCALE, 0.0, 3.0)
		var pressure = float(window_contacts) * (CROWD_SPEED_BASE + speed_ratio) * (CROWD_PUSH_BASE + push_ratio)
		crowd = CROWD_CONTACT_RATE * pressure
	var excess = 0.0
	if speed_ratio > HAZARD_SPEED_START:
		excess = clamp((speed_ratio - HAZARD_SPEED_START) / (1.0 - HAZARD_SPEED_START), 0.0, 1.0)
	return clamp(crowd + HAZARD_RATE * window_hazard * excess, 0.0, STUMBLE_CAP)


func remember_crowd(pos: Vector2) -> void:
	var contacts = 0
	var push = 0.0
	var reach = agent.RADIUS * 2.0 + CONTACT_REACH
	var y = agent.global_position.y
	for other in world.perceivable(self):
		if other == self or abs(other.agent.global_position.y - y) > agent.HALF_HEIGHT:
			continue
		var offset = other.agent.plane_position() - pos
		var dist = offset.length()
		if dist > reach or dist < 0.01:
			continue
		contacts += 1
		var away = offset / dist
		var rel = Vector2(other.agent.velocity.x - agent.velocity.x, other.agent.velocity.z - agent.velocity.z)
		push += max(0.0, -rel.dot(away))
	contacts = max(contacts, agent.agent_contacts)
	push = max(push, agent.contact_push)
	window_contacts = max(window_contacts, contacts)
	window_push = max(window_push, push)


func hazard_level(pos: Vector2, idx: int) -> float:
	if nav.multifloor:
		return multifloor_hazard(pos, idx)
	var level = 0.0
	var zone = STAIR_HAZARD if nav_floor.exit_rule == "stair access" else DOOR_HAZARD
	if idx >= 0 and nav_floor.door_of[idx] >= 0:
		level = DOOR_HAZARD
	if idx >= 0 and nav_floor.exit[idx] == 1:
		level = max(level, zone)
	var nearest = INF
	for point in nav_floor.exits:
		nearest = min(nearest, pos.distance_to(point))
	if nearest < HAZARD_RADIUS:
		level = max(level, (1.0 - nearest / HAZARD_RADIUS) * zone)
	return level


func multifloor_hazard(pos: Vector2, idx: int) -> float:
	if stair != null:
		return STAIR_HAZARD
	var level = 0.0
	if idx >= 0 and nav_floor.door_of[idx] >= 0:
		level = DOOR_HAZARD
	if idx >= 0 and nav_floor.exit[idx] == 1:
		level = max(level, DOOR_HAZARD)
	for point in nav_floor.exits:
		var dist = pos.distance_to(point)
		if dist < HAZARD_RADIUS:
			level = max(level, (1.0 - dist / HAZARD_RADIUS) * DOOR_HAZARD)
	for s in nav.stairs_touching(floor_index):
		var end = s.mid_high if floor_index == s.hi else s.mid_low
		var dist = pos.distance_to(end)
		if dist < HAZARD_RADIUS:
			level = max(level, (1.0 - dist / HAZARD_RADIUS) * STAIR_HAZARD)
	return level


func get_obs() -> Dictionary:
	var obs := []
	obs.append_array(ray_observation())
	obs.append_array(neighbor_observation())
	obs.append_array(route_observation())
	obs.append_array(self_observation())
	obs.append_array(floor_observation())
	return {"obs": obs}


func ray_observation() -> Array:
	var values = []
	ray_hits.clear()
	ray_doors.clear()
	ray_agents.clear()
	var space = agent.get_world_3d().direct_space_state
	var from = agent.global_position + Vector3(0, RAY_LIFT, 0)
	var query = PhysicsRayQueryParameters3D.new()
	query.collision_mask = world.ray_mask(floor_index) if stair == null else world.stair_ray_mask(stair)
	query.exclude = [agent.get_rid()]
	query.from = from
	for k in RAY_COUNT:
		var angle = TAU * k / RAY_COUNT
		query.to = from + Vector3(cos(angle), 0, sin(angle)) * RAY_LENGTH
		var hit = space.intersect_ray(query)
		if hit.is_empty():
			values.append_array([0.0, 0.0, 0.0])
			ray_hits.append(query.to)
			ray_doors.append(false)
			ray_agents.append(false)
		else:
			var is_door = hit.collider.has_meta("door")
			var is_agent = hit.collider is CharacterBody3D
			values.append(1.0 - from.distance_to(hit.position) / RAY_LENGTH)
			values.append(1.0 if is_door else 0.0)
			values.append(1.0 if is_agent else 0.0)
			ray_hits.append(hit.position)
			ray_doors.append(is_door)
			ray_agents.append(is_agent)
	return values


func neighbor_observation() -> Array:
	var pos = agent.plane_position()
	var nearby = []
	var y = agent.global_position.y
	for other in world.perceivable(self):
		if other == self or abs(other.agent.global_position.y - y) > world.STAIR_VERTICAL_REACH:
			continue
		var d2 = other.agent.plane_position().distance_squared_to(pos)
		if d2 < NEIGHBOR_RADIUS * NEIGHBOR_RADIUS:
			nearby.append([d2, other])
	nearby.sort_custom(func(a, b): return a[0] < b[0])
	visible_neighbors.clear()
	var seen = 0
	for entry in nearby.slice(0, SIGHT_CHECKS):
		if not in_sight(entry[1].agent):
			continue
		seen += 1
		if visible_neighbors.size() < NEIGHBOR_COUNT:
			visible_neighbors.append(entry[1])
	var values = []
	for k in NEIGHBOR_COUNT:
		if k < visible_neighbors.size():
			values.append_array(neighbor_features(visible_neighbors[k].agent, pos))
		else:
			values.append_array([0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0])
	values.append(clamp(seen / CROWD_SCALE, 0.0, 1.0))
	return values


func neighbor_features(other: CharacterBody3D, pos: Vector2) -> Array:
	var offset = (other.plane_position() - pos) / NEIGHBOR_RADIUS
	var relative = (other.velocity - agent.velocity) / (agent.SPEED * RELATIVE_SPEED_SCALE)
	var vx = clamp(other.velocity.x / agent.SPEED, -NORMAL_SPEED_OBS_MAX, NORMAL_SPEED_OBS_MAX)
	var vz = clamp(other.velocity.z / agent.SPEED, -NORMAL_SPEED_OBS_MAX, NORMAL_SPEED_OBS_MAX)
	return [1.0, offset.x, offset.y, clamp(relative.x, -1.0, 1.0), clamp(relative.z, -1.0, 1.0), vx, vz, 1.0 if other.fallen else 0.0]


func in_sight(other: CharacterBody3D) -> bool:
	var lift = Vector3(0, RAY_LIFT, 0)
	var mask = world.wall_mask(floor_index) | (world.stair_bit() if nav.multifloor else 0)
	if stair != null:
		mask = world.stair_bit() | world.wall_mask(stair.lo) | world.wall_mask(stair.hi)
	var query = PhysicsRayQueryParameters3D.create(agent.global_position + lift, other.global_position + lift, mask)
	return agent.get_world_3d().direct_space_state.intersect_ray(query).is_empty()


func sample_knowledge() -> void:
	var total = FAMILIAR_CHANCE + PARTIAL_CHANCE + UNFAMILIAR_CHANCE
	var roll = world.rng.randf() * total
	if roll < FAMILIAR_CHANCE:
		knowledge = Knowledge.FAMILIAR
	elif roll < FAMILIAR_CHANCE + PARTIAL_CHANCE:
		knowledge = Knowledge.PARTIAL
	else:
		knowledge = Knowledge.UNFAMILIAR
	partial_angle_offset = world.rng.randf_range(-PARTIAL_ANGLE_NOISE, PARTIAL_ANGLE_NOISE)


func knowledge_name() -> String:
	return KNOWLEDGE_NAMES[knowledge]


func update_exit_targets() -> void:
	exit_targets.clear()
	for e in nav_floor.exits:
		var idx = nav.cell_at(e)
		if idx >= 0 and nav_floor.free[idx] == 1:
			exit_targets.append(e)
		else:
			var near = nav.nearest_walkable(nav_floor, e)
			exit_targets.append(nav.center(near) if near >= 0 else e)


func visible_exit(pos: Vector2) -> Dictionary:
	var best_pos := Vector2.ZERO
	var best_dist := INF
	if stair != null:
		return {"visible": false, "position": best_pos, "distance": best_dist}
	for target in exit_targets:
		var dist = pos.distance_to(target)
		if dist <= EXIT_SIGHT_RADIUS and dist < best_dist and nav.line_clear(nav_floor, pos, target):
			best_dist = dist
			best_pos = target
	return {"visible": best_dist < INF, "position": best_pos, "distance": best_dist}


func sees_exit() -> bool:
	if nav_floor == null:
		return false
	return visible_exit(agent.plane_position()).visible


func route_observation() -> Array:
	var pos = agent.plane_position()
	var seen = visible_exit(pos)
	var is_familiar = 1.0 if knowledge == Knowledge.FAMILIAR else 0.0
	var is_partial = 1.0 if knowledge == Knowledge.PARTIAL else 0.0
	var is_unfamiliar = 1.0 if knowledge == Knowledge.UNFAMILIAR else 0.0
	var has_exit_dir = 0.0
	var exit_dir = Vector2.ZERO
	var has_exit_dist = 0.0
	var exit_dist = 0.0
	var has_waypoint = 0.0
	var waypoint_dir = Vector2.ZERO
	if knowledge == Knowledge.FAMILIAR:
		var to_exit = route_target(pos) - pos
		exit_dir = to_exit.normalized() if to_exit.length() > 0.05 else Vector2.ZERO
		var d = nav.building_distance(floor_index, pos, stair)
		var fallback = previous_distance if previous_distance < INF else 0.0
		exit_dist = clamp((d if d < INF else fallback) / DISTANCE_SCALE, 0.0, 2.0)
		var to_waypoint = route_waypoint(pos) - pos
		waypoint_dir = to_waypoint.normalized() if to_waypoint.length() > 0.05 else exit_dir
		has_exit_dir = 1.0
		has_exit_dist = 1.0
		has_waypoint = 1.0
	elif seen.visible:
		var to_seen = seen.position - pos
		var seen_dir = to_seen.normalized() if to_seen.length() > 0.05 else Vector2.ZERO
		has_exit_dir = 1.0
		exit_dir = seen_dir
		has_exit_dist = 1.0
		exit_dist = clamp(seen.distance / DISTANCE_SCALE, 0.0, 2.0)
		has_waypoint = 1.0
		waypoint_dir = seen_dir
	elif knowledge == Knowledge.PARTIAL:
		var to_exit = route_target(pos) - pos
		var raw_dir = to_exit.normalized() if to_exit.length() > 0.05 else Vector2.ZERO
		has_exit_dir = 1.0
		exit_dir = raw_dir.rotated(partial_angle_offset)
	return [
		is_familiar, is_partial, is_unfamiliar,
		has_exit_dir, exit_dir.x, exit_dir.y,
		has_exit_dist, exit_dist,
		has_waypoint, waypoint_dir.x, waypoint_dir.y,
		1.0 if seen.visible else 0.0,
	]


func route_target(pos: Vector2) -> Vector2:
	if stair != null:
		return stair.foot_point
	return nav.nearest_target(nav_floor, pos)


func route_waypoint(pos: Vector2) -> Vector2:
	return nav.route_waypoint(floor_index, pos, stair, WAYPOINT_CELLS)


func visible_stairs(pos: Vector2) -> Dictionary:
	var best = {"visible": false, "direction": Vector2.ZERO, "distance": 0.0}
	if stair != null:
		best.visible = true
		best.direction = -stair.u
		best.distance = stair.along(pos) + stair.foot
		return best
	var best_dist = INF
	for s in nav_floor.stairs_down:
		if s.d_foot == INF:
			continue
		var target = s.top_point
		var dist = pos.distance_to(target)
		if dist > EXIT_SIGHT_RADIUS or dist >= best_dist:
			continue
		if s.in_band(pos, floor_index, nav.STAIR_BAND_REACH, 0.0):
			target = s.top_entry()
		elif not nav.line_clear(nav_floor, pos, target):
			continue
		best_dist = dist
		var offset = target - pos
		best.visible = true
		best.direction = offset.normalized() if offset.length() > 0.05 else -s.u
		best.distance = offset.length() if target != s.top_point else dist
	return best


func floor_observation() -> Array:
	var levels = max(nav.floors.size() - 1, 1)
	var values = [1.0 if nav.multifloor else 0.0, float(floor_index) / levels]
	if stair != null:
		var climb = Vector2(agent.velocity.x, agent.velocity.z).dot(stair.u) / (agent.SPEED * agent.STAIR_SPEED * STAIR_VERTICAL_SCALE)
		values.append_array([1.0, clamp(climb, -1.0, 1.0), clamp(stair.along(agent.plane_position()) / stair.run, 0.0, 1.0)])
	else:
		values.append_array([0.0, 0.0, 0.0])
	if not nav.multifloor:
		values.append_array([0.0, 0.0, 0.0, 0.0])
		return values
	var seen = visible_stairs(agent.plane_position())
	values.append_array([1.0 if seen.visible else 0.0, seen.direction.x, seen.direction.y, clamp(seen.distance / DISTANCE_SCALE, 0.0, 2.0)])
	return values


func on_stairs_text() -> String:
	if stair == null:
		return ""
	var climb = Vector2(agent.velocity.x, agent.velocity.z).dot(stair.u)
	var heading = "down" if climb < -0.05 else "up" if climb > 0.05 else "standing"
	return "on stairs %d-%d (%s)" % [stair.lo + 1, stair.hi + 1, heading]


func self_observation() -> Array:
	var door = current_door if current_door >= 0 else last_door
	return [
		agent.velocity.x / agent.SPEED,
		agent.velocity.z / agent.SPEED,
		1.0 if current_door >= 0 else 0.0,
		clamp((room_visits.get(current_room, 1) - 1) / MAX_ROOM_VISITS, 0.0, 1.0),
		clamp(door_passes.get(door, 0) / MAX_DOOR_PASSES, 0.0, 1.0),
		clamp(1.0 - float(decision_steps) / max_steps, 0.0, 1.0),
		1.0 if visited_cells.get(visit_key, 0) > 1 else 0.0,
		clamp(agent.max_speed / agent.SPEED, 0.0, NORMAL_SPEED_OBS_MAX),
		1.0 if agent.fallen else 0.0,
		agent.recovery_fraction(),
	]


func get_reward() -> float:
	return reward


func get_action_space() -> Dictionary:
	return {"move": {"size": 2, "action_type": "continuous"}}


func set_action(action) -> void:
	if retired:
		agent.requested_movement = Vector2.ZERO
		return
	if not begin_decision():
		agent.requested_movement = Vector2.ZERO
		return
	var move = action["move"]
	agent.requested_movement = Vector2(clamp(move[0], -1.0, 1.0), clamp(move[1], -1.0, 1.0))


func guide_action() -> Array:
	var pos = agent.plane_position()
	var to_waypoint = route_waypoint(pos) - pos
	var dir = to_waypoint.normalized() if to_waypoint.length() > 0.05 else Vector2.ZERO
	return [dir.x, dir.y]


func success_rate() -> float:
	if history.is_empty():
		return 0.0
	var sum = 0.0
	for h in history:
		sum += 1.0 if h else 0.0
	return sum / history.size()


func get_info() -> Dictionary:
	if world == null:
		return {}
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
