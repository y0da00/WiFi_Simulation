extends Node

const CameraScript = preload("res://rl/rl_camera.gd")
const HudScript = preload("res://rl/rl_hud.gd")
const OverlayScript = preload("res://rl/nav_overlay.gd")
const Rewards = preload("res://rl/evac_rewards.gd")
const MeshBuilder = preload("res://rl/mesh_builder.gd")
const ControlsScript = preload("res://rl/viewer_controls.gd")

const SPEEDS = [0.25, 0.5, 1.0, 2.0, 4.0, 8.0, 16.0]
const REFRESH_SECONDS = 0.1
const PICK_RADIUS = 1.0
const STAMINA_BAR = 12
const COLOR_MOVING = Color(0.20, 0.82, 0.34)
const COLOR_SPRINTING = Color(0.98, 0.86, 0.12)
const COLOR_EXHAUSTED = Color(0.85, 0.2, 0.55)
const COLOR_SLOW = Color(0.62, 0.36, 0.95)
const COLOR_STUMBLED = Color(0.95, 0.42, 0.12)
const COLOR_EVACUATED = Color(0.25, 0.72, 1.0)
const COLOR_MANUAL = Color(1.0, 1.0, 1.0)
const HELP_TEXT = """CONTROLS (K / F1 hide)
Mouse
  LMB drag       pan (grab world)
  LMB click      select / place agent
  RMB / Shift+RMB orbit / pan
  Wheel          zoom
  MMB click      remove agent
Camera
  WASD           fly (Shift faster)
  E / Q          up / down
  F follow   R reset   T top-down
Agents & Floors
  Tab / N        next agent (Shift back)
  X + LMB        place agent (Shift+X all)
  Delete         remove selected agent
  1-9            show floor
  PgUp / PgDn    floor up / down (or HUD)
  0 / Follow     floor follows agent
  Enter          restart episode / drill
Sim & Overlays
  + / -  speed   Space  pause   M  driver
  Arrows walk (manual, Shift sprint)
  P route  V rays  G map  L legend  H HUD
  Esc            cancel / back to editor"""

var world
var camera
var hud
var overlay
var controls
var building_node: Node3D
var visuals := {}
var selected := 0
var shown_floor := 0
var auto_floor := true
var speed_index := 2
var refresh_left := 0.0
var seen_drill := 0
var placing := false
var tints := {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func setup(w) -> void:
	world = w
	add_lights()
	build_building()
	overlay = OverlayScript.new()
	overlay.name = "NavOverlay"
	world.add_child(overlay)
	overlay.setup(world)
	camera = CameraScript.new()
	camera.name = "ViewerCamera"
	world.add_child(camera)
	camera.set_home(world.loader.area(), world.loader.levels[-1])
	hud = HudScript.new()
	hud.name = "HUD"
	add_child(hud)
	hud.set_legend([
		{"label": "walking", "color": COLOR_MOVING},
		{"label": "sprinting", "color": COLOR_SPRINTING},
		{"label": "exhausted", "color": COLOR_EXHAUSTED},
		{"label": "slow", "color": COLOR_SLOW},
		{"label": "stumbled", "color": COLOR_STUMBLED},
		{"label": "evacuated", "color": COLOR_EVACUATED},
		{"label": "exit frame", "color": world.EXIT_GREEN},
		{"label": "blocked exit", "color": world.BLOCKED_RED},
	])
	controls = ControlsScript.new()
	controls.name = "ViewerControls"
	add_child(controls)
	controls.setup(self, camera, hud, true)
	world.world_rebuilt.connect(on_world_rebuilt)
	if world.drill:
		seen_drill = world.drill_serial
	if world.controllers.is_empty():
		show_floor(0)
	else:
		select(0)
	camera.distance = 14.0
	camera.pitch = -60.0
	if not world.training:
		speed_index = SPEEDS.find(snapped(Engine.time_scale, 0.25)) if SPEEDS.has(snapped(Engine.time_scale, 0.25)) else 2
	if world.drill:
		hud.show_toast("Drill    %s    K / F1 for controls" % world.driver_name())
	else:
		hud.show_toast("Driver: %s    K / F1 for controls" % world.driver_name())


func build_building() -> void:
	if building_node != null and is_instance_valid(building_node):
		building_node.get_parent().remove_child(building_node)
		building_node.queue_free()
	building_node = Node3D.new()
	building_node.name = "Building"
	world.add_child(building_node)
	visuals = MeshBuilder.build(world.loader, building_node, true, world.nav)


func on_world_rebuilt() -> void:
	build_building()
	if overlay != null and is_instance_valid(overlay):
		world.remove_child(overlay)
		overlay.queue_free()
	overlay = OverlayScript.new()
	overlay.name = "NavOverlay"
	world.add_child(overlay)
	overlay.setup(world)
	camera.set_home(world.loader.area(), world.loader.levels[-1])
	tints.clear()
	show_floor(clamp(shown_floor, 0, world.loader.levels.size() - 1))
	hud.show_toast("New building: %s  rot %d  %s" % [world.building_path.get_file(), roundi(world.building_rotation),
		"mirrored" if world.building_mirror else ""])


func show_error(w, message: String) -> void:
	world = w
	hud = HudScript.new()
	add_child(hud)
	hud.set_stats("Agent viewer could not start:\n%s\n\nEsc: back to the building editor" % message)
	var cam = Camera3D.new()
	world.add_child(cam)


func add_lights() -> void:
	for rot in [Vector3(-50, 210, 0), Vector3(-30, 120, 0), Vector3(-30, -60, 0)]:
		var fill = DirectionalLight3D.new()
		fill.rotation_degrees = rot
		fill.light_energy = 0.45
		world.add_child(fill)


func controller():
	if world == null or world.controllers.is_empty():
		return null
	selected = clamp(selected, 0, world.controllers.size() - 1)
	return world.controllers[selected]


func select(index: int) -> void:
	if world.controllers.is_empty():
		return
	selected = posmod(index, world.controllers.size())
	camera.follow(controller().agent)
	if auto_floor:
		show_floor(view_floor(controller()))


func select_controller(c) -> void:
	var index = world.controllers.find(c)
	if index >= 0:
		select(index)


func show_floor(index: int) -> void:
	var count = world.loader.levels.size()
	if count <= 0:
		return
	shown_floor = clamp(index, 0, count - 1)
	for i in count:
		visuals.levels[i].visible = i <= shown_floor
		visuals.ceilings[i].visible = i < shown_floor
	overlay.set_shown_floor(shown_floor)
	world.set_decor_floor(shown_floor)
	for c in world.controllers:
		c.agent.visible = agent_shown(c)
	if controls != null:
		controls.sync_floor(shown_floor, auto_floor)
	elif hud != null:
		hud.set_floor_info(shown_floor, count, auto_floor)


func get_floor_count() -> int:
	if world == null or world.loader == null:
		return 0
	return world.loader.levels.size()


func floor_height(index: int) -> float:
	if world == null or world.loader == null or world.loader.levels.is_empty():
		return 0.0
	return world.loader.levels[clampi(index, 0, world.loader.levels.size() - 1)]


func apply_floor(index: int) -> void:
	auto_floor = false
	show_floor(index)
	refresh_left = 0.0


func on_auto_floor_enabled() -> void:
	auto_floor = true
	if not world.controllers.is_empty():
		select(selected)
	else:
		show_floor(shown_floor)
	refresh_left = 0.0


func goto_floor(index: int) -> void:
	if controls != null:
		controls.goto_floor(index)


func step_floor(delta: int) -> void:
	if controls != null:
		controls.step_floor(delta)


func enable_auto_floor() -> void:
	if controls != null:
		controls.enable_auto_floor()


func view_floor(c) -> int:
	return c.stair.lo if c.stair != null else c.floor_index


func agent_shown(c) -> bool:
	if c.retired or c.dormant:
		return false
	if c.stair != null:
		return c.stair.lo <= shown_floor
	return c.floor_index <= shown_floor


func local_of(c, v: Vector2) -> Vector2:
	if c.has_method("world_to_local"):
		return c.world_to_local(v)
	if c.has_method("to_local_2d"):
		return c.to_local_2d(v)
	var yaw = c.agent.heading_yaw()
	var f = Vector2(-sin(yaw), -cos(yaw))
	var r = Vector2(cos(yaw), -sin(yaw))
	return Vector2(v.dot(r), v.dot(f))


func manual_move() -> Array:
	var v = Vector2.ZERO
	if Input.is_key_pressed(KEY_RIGHT):
		v.x += 1
	if Input.is_key_pressed(KEY_LEFT):
		v.x -= 1
	if Input.is_key_pressed(KEY_DOWN):
		v.y += 1
	if Input.is_key_pressed(KEY_UP):
		v.y -= 1
	var sprint = 1.0 if Input.is_key_pressed(KEY_SHIFT) else -1.0
	var c = controller()
	if v == Vector2.ZERO or c == null:
		return [0.0, 0.0, -1.0]
	var right = camera.flat_right()
	var forward = camera.flat_forward()
	var world_dir3 = (right * v.x - forward * v.y).normalized()
	var local = local_of(c, Vector2(world_dir3.x, world_dir3.z))
	return [clamp(local.x, -1.0, 1.0), clamp(local.y, -1.0, 1.0), sprint]


func change_speed(step: int) -> void:
	if world.training:
		hud.show_toast("Speed is set by the Python side (--speedup)")
		return
	speed_index = clamp(speed_index + step, 0, SPEEDS.size() - 1)
	world.set_speed(SPEEDS[speed_index])
	hud.show_toast("Simulation speed x%s" % str(SPEEDS[speed_index]))


func click_point(screen: Vector2):
	return ControlsScript.plane_point(camera, screen, world.loader.levels[shown_floor])


func place_agent(p: Vector2) -> void:
	if world.training:
		hud.show_toast("Agents cannot be added while Python is training")
		return
	if not world.spawn_point_ok(shown_floor, p):
		hud.show_toast("Not a walkable spot with a way out on floor %d" % (shown_floor + 1))
		return
	var c = world.add_agent(shown_floor, p)
	if c == null:
		hud.show_toast("Cannot add more agents (max %d)" % world.MAX_AGENTS)
		return
	auto_floor = false
	select_controller(c)
	show_floor(shown_floor)
	hud.show_toast("Agent %d added on floor %d" % [selected + 1, shown_floor + 1])


func add_on_every_floor() -> void:
	if world.training:
		hud.show_toast("Agents cannot be added while Python is training")
		return
	var added = 0
	for fi in world.nav.usable_floors():
		var spot = world.random_spawn_on(fi)
		if spot.is_empty():
			continue
		var c = world.add_agent(fi, spot.position)
		if c == null:
			break
		added += 1
	show_floor(shown_floor)
	hud.show_toast("Added %d agents, one per floor" % added)


func remove_controller(c) -> bool:
	if world.training:
		hud.show_toast("Agents cannot be removed while Python is training")
		return false
	if c == null:
		return false
	var index = world.controllers.find(c)
	if index < 0:
		return false
	var prev = controller()
	var number = index + 1
	if not world.remove_agent(c):
		return false
	tints.erase(c)
	refresh_left = 0.0
	if world.controllers.is_empty():
		selected = 0
		if camera != null:
			camera.target = null
			camera.following = false
		hud.show_toast("Agent %d removed, no agents left (X + click to add)" % number)
		return true
	if prev != null and prev != c:
		selected = world.controllers.find(prev)
	else:
		select(min(selected, world.controllers.size() - 1))
	hud.show_toast("Agent %d removed" % number)
	return true


func remove_selected() -> void:
	remove_controller(controller())


func shown_agent_entries(current_only := false) -> Array:
	var entries = []
	for c in world.controllers:
		if not agent_shown(c):
			continue
		if current_only:
			if c.stair != null:
				if c.stair.lo != shown_floor and c.stair.hi != shown_floor:
					continue
			elif c.floor_index != shown_floor:
				continue
		entries.append({"id": c, "body": c.agent})
	return entries


func pick_agent_under(screen: Vector2, radius: float):
	if world == null or camera == null:
		return null
	var w3d = world.get_world_3d()
	if w3d != null:
		var origin = camera.project_ray_origin(screen)
		var dir = camera.project_ray_normal(screen)
		var query = PhysicsRayQueryParameters3D.create(origin, origin + dir * camera.far, world.agent_mask(shown_floor))
		var hit = w3d.direct_space_state.intersect_ray(query)
		if not hit.is_empty() and hit.collider is CharacterBody3D:
			for c in world.controllers:
				if c.agent == hit.collider and agent_shown(c):
					return c
	var picked = ControlsScript.pick_body_from_ray(camera, screen, shown_agent_entries(true), radius)
	if picked != null:
		return picked
	return ControlsScript.pick_body_from_ray(camera, screen, shown_agent_entries(false), radius)


func select_agent_at(screen: Vector2) -> bool:
	var picked = pick_agent_under(screen, ControlsScript.SELECT_PICK_RADIUS)
	if picked == null:
		return false
	select_controller(picked)
	hud.show_toast("Agent %d" % (selected + 1))
	return true


func remove_agent_at(screen: Vector2) -> bool:
	var picked = pick_agent_under(screen, ControlsScript.REMOVE_PICK_RADIUS)
	if picked == null:
		return false
	return remove_controller(picked)


func place_agent_at(screen: Vector2) -> void:
	var p = click_point(screen)
	if p != null:
		place_agent(p)


func cycle_agent(step: int) -> void:
	if world.controllers.is_empty():
		return
	select(selected + step)
	hud.show_toast("Agent %d" % (selected + 1))


func add_agents_all_floors() -> void:
	add_on_every_floor()


func remove_selected_agent() -> void:
	remove_selected()


func toggle_pause() -> void:
	if not world.training:
		get_tree().paused = not get_tree().paused
		hud.show_toast("Paused" if get_tree().paused else "Running")


func cycle_driver() -> void:
	if not world.training:
		hud.show_toast("Driver: %s" % world.cycle_driver())


func restart_sim() -> void:
	if not world.training:
		if world.drill:
			world.restart_drill()
			hud.hide_summary()
			hud.show_toast("Drill restarted")
		elif controller():
			controller().needs_reset = true


func toggle_route() -> void:
	overlay.show_route = not overlay.show_route


func toggle_rays() -> void:
	overlay.show_rays = not overlay.show_rays


func toggle_heatmap() -> void:
	hud.show_toast("Distance map %s" % ("on" if overlay.toggle_heatmap(shown_floor) else "off"))


func follow_selected_agent() -> void:
	if controller():
		camera.follow(controller().agent)
		hud.show_toast("Following agent %d" % (selected + 1))


func reset_camera_view() -> void:
	camera.set_home(world.loader.area(), world.loader.levels[shown_floor])
	camera.reset_view()
	hud.show_toast("View reset")


func on_escape() -> void:
	if not world.training:
		world.back_to_editor()


func _unhandled_input(event: InputEvent) -> void:
	if world == null or world.nav == null:
		if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
			world.back_to_editor()
		return
	if controls != null:
		controls.handle_input(event)
		placing = controls.placing


func _process(delta: float) -> void:
	if world == null or world.nav == null:
		return
	if world.controllers.is_empty():
		refresh_left -= delta / max(Engine.time_scale, 0.01)
		if refresh_left <= 0.0:
			refresh_left = REFRESH_SECONDS
			overlay.refresh(null)
			hud.set_stats(empty_text())
			hud.set_stamina(0.0, "", Color.WHITE, false)
		return
	if world.drill and world.drill_serial != seen_drill:
		seen_drill = world.drill_serial
		overlay.clear_evac_markers()
		hud.hide_summary()
	refresh_left -= delta / max(Engine.time_scale, 0.01)
	if refresh_left > 0.0:
		return
	refresh_left = REFRESH_SECONDS
	var c = controller()
	if c == null:
		return
	if auto_floor and view_floor(c) != shown_floor:
		show_floor(view_floor(c))
	for other in world.controllers:
		paint_agent(other)
	if overlay.show_rays and not world.training and not c.dormant:
		c.ray_observation()
	overlay.refresh(c if agent_shown(c) else null)
	hud.set_stats(stats_text(c))
	hud.set_stamina(c.agent.stamina, "Agent %d  %s  %.2f m/s" % [selected + 1, gait_text(c), c.agent.current_speed()],
		stamina_color(c), not c.dormant and not c.retired)


func on_drill_closed(report: Dictionary) -> void:
	if hud == null:
		return
	hud.show_summary(summary_text(report))
	hud.show_toast("Drill complete")


func paint_agent(c) -> void:
	var body = c.agent
	body.visible = agent_shown(c)
	var color = state_color(c)
	if tints.get(c, Color(-1, -1, -1)) == color:
		return
	tints[c] = color
	body.set_tint(color)


func state_color(c) -> Color:
	if c.retired and c.last_result == "exit":
		return COLOR_EVACUATED
	if c.agent.fallen:
		return COLOR_STUMBLED
	if c.agent.exhausted:
		return COLOR_EXHAUSTED
	if c.agent.sprinting:
		return COLOR_SPRINTING
	if c.agent.slow:
		return COLOR_SLOW
	return COLOR_MOVING


func stamina_color(c) -> Color:
	if c.agent.exhausted:
		return COLOR_EXHAUSTED
	if c.agent.sprinting:
		return COLOR_SPRINTING
	return COLOR_MOVING


func stamina_bar(value: float) -> String:
	var filled = clampi(roundi(value * STAMINA_BAR), 0, STAMINA_BAR)
	return "[" + "=".repeat(filled) + ".".repeat(STAMINA_BAR - filled) + "]"


func gait_text(c) -> String:
	var body = c.agent
	if c.dormant:
		return "dormant"
	if body.fallen:
		return "FALLEN, up in %.1f s" % body.recovery_left
	if body.exhausted:
		return "exhausted"
	if body.sprinting:
		return "running"
	if body.current_speed() > 0.25:
		return "walking"
	return "standing"


func floors_text() -> String:
	var counts = world.agents_per_floor()
	var parts = []
	for i in world.nav.floors.size():
		var n = int(counts.get(i, 0))
		if n > 0:
			parts.append("F%d:%d" % [i + 1, n])
	var header = "Floors (stairs %d):" % world.stair_agents.size()
	if parts.is_empty():
		return header + " none"
	if parts.size() <= 6:
		return header + " " + " ".join(parts)
	var lines = [header]
	var row = []
	for p in parts:
		row.append(p)
		if row.size() >= 6:
			lines.append("  " + " ".join(row))
			row = []
	if not row.is_empty():
		lines.append("  " + " ".join(row))
	return "\n".join(lines)


func placement_text() -> String:
	return "Place %s  F%d  agents %d/%d" % ["ON (click)" if placing else "off (X)", shown_floor + 1,
		world.controllers.size(), world.MAX_AGENTS]


func building_text() -> String:
	return "Bldg %s  rot %d%s  b%d" % [world.building_path.get_file(), roundi(world.building_rotation),
		" mir" if world.building_mirror else "", world.builds]


func view_floor_text() -> String:
	return "View floor %d/%d (%s)" % [shown_floor + 1, world.loader.levels.size(), "auto" if auto_floor else "manual"]


func empty_text() -> String:
	var lines = ["EVAC AGENT  driver: %s" % world.driver_name(), building_text(), view_floor_text(),
		"No agents. X+click add, Shift+X all floors.", placement_text()]
	return "\n".join(lines)


func body_text(c) -> Array:
	var body = c.agent
	var lines = []
	lines.append("Stam %s %s" % [stamina_bar(body.stamina), c.stamina_text()])
	lines.append("Gait %s  %.2f m/s (w %.2f%s)" % [gait_text(c), body.current_speed(), body.walk_speed,
		" slow" if body.slow else ""])
	return lines


func stats_text(c) -> String:
	if world.drill:
		return drill_stats_text(c)
	var lines = []
	var f = c.nav_floor
	lines.append("EVAC AGENT  driver: %s" % world.driver_name())
	lines.append(building_text())
	lines.append("Agent %d/%d  %s%s" % [selected + 1, world.controllers.size(), floor_text(c),
		"  DORMANT" if c.dormant else ""])
	lines.append(view_floor_text())
	lines.append(floors_text())
	lines.append(placement_text())
	if world.nav.multifloor:
		lines.append("Start F%d  descended %d" % [c.start_floor + 1, c.floors_descended])
	lines.append("Know: %s%s" % [c.knowledge_name(), "  EXIT IN SIGHT" if not c.dormant and c.sees_exit() else ""])
	lines.append_array(body_text(c))
	lines.append("Stumbles %d  neighbors %d" % [c.stumbles, c.visible_neighbors.size()])
	lines.append("Ep %d  step %d/%d  left %d%%" % [c.episode, c.decision_steps, c.max_steps,
		roundi(100.0 * (1.0 - float(c.decision_steps) / max(c.max_steps, 1)))])
	var room = c.current_room
	if f != null:
		lines.append("Exit(%s) %.1fm  rm %s%s" % [f.exit_rule, c.previous_distance,
			str(room % 100000) if room >= 0 else "-", " DOOR" if c.current_door >= 0 else ""])
		if not f.blocked_exits.is_empty():
			lines.append("Blocked exits: %d" % f.blocked_exits.size())
	lines.append("Reward %+.2f" % c.rewards.total())
	for term in Rewards.WEIGHTS:
		var value = c.rewards.episode_terms.get(term, 0.0)
		var count = c.rewards.episode_counts.get(term, 0)
		if count == 0 and abs(value) < 0.0001:
			continue
		var marker = "*" if count > 0 and term in Rewards.EVENT_TERMS else " "
		lines.append("%s%-12s %+6.2f x%d" % [marker, term, value, count])
	if not c.rewards.recent_events.is_empty():
		lines.append("Events: " + ", ".join(c.rewards.recent_events.slice(0, 3)))
	if c.last_result != "":
		lines.append("Last: %s %+.2f (%d steps)" % [c.last_result, c.last_episode_reward, c.last_episode_steps])
	lines.append("Success %d%%/%d  exits %d/%d" % [roundi(100 * c.success_rate()), c.history.size(),
		c.successes, c.episodes_done])
	lines.append("Curr: %s (%d%%)" % [world.curriculum.describe(), roundi(100 * world.curriculum.success_rate())])
	var speed = "x%s" % str(snapped(Engine.time_scale, 0.01))
	lines.append("Sim %s %s%s" % [speed, "(Python)" if world.training else "(+/-)",
		"  PAUSED" if get_tree().paused and not world.training else ""])
	return "\n".join(lines)


func drill_stats_text(c) -> String:
	var report = world.drill_snapshot()
	var lines = []
	var ended = str(report["ended"])
	if ended == "all_out":
		lines.append("DRILL COMPLETE  everyone out")
	elif ended == "time_limit":
		lines.append("DRILL COMPLETE  time limit")
	else:
		lines.append("DRILL  %s" % world.driver_name())
	lines.append(building_text())
	lines.append("Time %5.1f/%5.1fs  out %d/%d (%.1f%%)" % [report["sim_time_s"], report["time_limit_s"],
		report["evacuated"], report["agents"], report["evacuated_pct"]])
	lines.append("Stumbles %d  collisions %d" % [report["stumbles"], report["collisions"]])
	var ind = report["individual_s"]
	if int(ind["count"]) > 0:
		lines.append("Exits avg %.1f med %.1f max %.1fs" % [ind["mean"], ind["median"], ind["max"]])
	else:
		lines.append("Exits none yet")
	lines.append(view_floor_text())
	lines.append(floors_text())
	lines.append(placement_text())
	lines.append("Start floor (out/tot):")
	var frow = []
	for row in report["per_floor"]:
		frow.append("F%-2d %d/%d" % [int(row["floor"]), int(row["evacuated"]), int(row["spawned"])])
		if frow.size() >= 3:
			lines.append("  " + "  ".join(frow))
			frow = []
	if not frow.is_empty():
		lines.append("  " + "  ".join(frow))
	lines.append("Knowledge      out")
	for name in ["familiar", "partial", "unfamiliar"]:
		lines.append(group_line(name, report["by_knowledge"][name]))
	lines.append("Speed          out")
	for name in ["normal", "slow"]:
		lines.append(group_line(name, report["by_speed"][name]))
	lines.append("Agent %d/%d %s %s %s" % [selected + 1, world.controllers.size(),
		floor_text(c), c.knowledge_name(), agent_state_name(c)])
	lines.append_array(body_text(c))
	var speed = "x%s" % str(snapped(Engine.time_scale, 0.01))
	lines.append("Sim %s %s%s" % [speed, "(Python)" if world.training else "(+/-)",
		"  PAUSED" if get_tree().paused and not world.training else ""])
	return "\n".join(lines)


func summary_text(report: Dictionary) -> String:
	var lines = []
	var ended = str(report["ended"])
	lines.append("DRILL COMPLETE")
	if ended == "all_out":
		lines.append("Everyone is out")
	else:
		lines.append("Time limit reached")
	lines.append("")
	lines.append("Evacuation time    %6.2f s" % float(report["evacuation_time_s"]))
	lines.append("Evacuated          %d/%d (%.1f%%)" % [int(report["evacuated"]), int(report["agents"]), float(report["evacuated_pct"])])
	var ind = report["individual_s"]
	if int(ind["count"]) > 0:
		lines.append("Average exit       %6.2f s" % float(ind["mean"]))
		lines.append("Median exit        %6.2f s" % float(ind["median"]))
		lines.append("Slowest exit       %6.2f s" % float(ind["max"]))
	else:
		lines.append("Average exit          n/a")
		lines.append("Median exit           n/a")
		lines.append("Slowest exit          n/a")
	lines.append("Stumbles           %d" % int(report["stumbles"]))
	lines.append("Collisions         %d" % int(report["collisions"]))
	lines.append("")
	lines.append("Last out           %6.2f s" % float(report.get("last_out_s", 0.0)))
	lines.append("")
	lines.append("By starting floor")
	for row in report["per_floor"]:
		lines.append("  Floor %-2d    %d/%d  %5.1f%%  last %.1f s" % [int(row["floor"]), int(row["evacuated"]), int(row["spawned"]),
			float(row["evacuated_pct"]), float(row["max_time_s"])])
	lines.append("")
	lines.append("By knowledge")
	for name in ["familiar", "partial", "unfamiliar"]:
		lines.append(summary_group(name, report["by_knowledge"][name]))
	lines.append("")
	lines.append("By speed")
	for name in ["normal", "slow"]:
		lines.append(summary_group(name, report["by_speed"][name]))
	lines.append("")
	lines.append("Saved to Desktop/evac_drill_results.json")
	return "\n".join(lines)


func floor_text(c) -> String:
	var text = "floor %d/%d" % [c.floor_index + 1, world.loader.levels.size()]
	if c.stair != null:
		text += ", " + c.on_stairs_text()
	return text


func group_line(label: String, g: Dictionary) -> String:
	var avg = "   n/a"
	if int(g["evacuated"]) > 0:
		avg = "%5.1f s" % float(g["mean_time_s"])
	return "  %-12s %2d/%-2d %5.1f%%  %s" % [label, int(g["evacuated"]), int(g["count"]), float(g["evacuated_pct"]), avg]


func summary_group(label: String, g: Dictionary) -> String:
	var avg = "   n/a"
	if int(g["evacuated"]) > 0:
		avg = "%5.1f s" % float(g["mean_time_s"])
	return "  %-12s %2d/%-2d   %s" % [label, int(g["evacuated"]), int(g["count"]), avg]


func agent_state_name(c) -> String:
	if c.retired and c.last_result == "exit":
		return "evacuated"
	if c.retired:
		return c.last_result if c.last_result != "" else "out"
	if c.agent.fallen:
		return "stumbled"
	if c.agent.exhausted:
		return "exhausted"
	if c.agent.sprinting:
		return "running"
	if c.agent.slow:
		return "slow"
	return "moving"
