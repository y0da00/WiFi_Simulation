extends Node

const CameraScript = preload("res://rl/rl_camera.gd")
const HudScript = preload("res://rl/rl_hud.gd")
const OverlayScript = preload("res://rl/nav_overlay.gd")
const Rewards = preload("res://rl/evac_rewards.gd")

const SPEEDS = [0.25, 0.5, 1.0, 2.0, 4.0, 8.0, 16.0]
const REFRESH_SECONDS = 0.1
const COLOR_MOVING = Color(0.20, 0.82, 0.34)
const COLOR_SLOW = Color(0.62, 0.36, 0.95)
const COLOR_STUMBLED = Color(0.95, 0.42, 0.12)
const COLOR_EVACUATED = Color(0.25, 0.72, 1.0)
const HELP_TEXT = """CONTROLS
Camera
  W A S D        fly (Shift = faster)
  E / Q          up / down
  Right drag     orbit
  Middle drag    pan
  Wheel          zoom
  F              follow selected agent
  R              reset view
  T              top-down view on/off
Agents and floors
  Tab / N        next agent (Shift+Tab back)
  1-9            show that floor
  0              floor follows the agent
  PgUp / PgDn    floor up / down
  Enter          restart episode (whole drill)
Simulation (viewer only)
  + / -          simulation speed
  Space          pause
  M              driver: policy / guide / manual
  Arrow keys     walk (manual driver)
Overlays
  P route   V rays   G distance map
  L              agent color legend
  H hide HUD    F1 / ? this help
  Esc            back to the building editor"""

var world
var camera
var hud
var overlay
var visuals := {}
var selected := 0
var shown_floor := 0
var auto_floor := true
var speed_index := 2
var refresh_left := 0.0
var seen_drill := 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func setup(w) -> void:
	world = w
	add_lights()
	var building = Node3D.new()
	building.name = "Building"
	world.add_child(building)
	visuals = world.loader.build_visuals(building, true)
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
	hud.set_help(HELP_TEXT)
	hud.set_legend([
		{"label": "moving", "color": COLOR_MOVING},
		{"label": "slow", "color": COLOR_SLOW},
		{"label": "stumbled", "color": COLOR_STUMBLED},
		{"label": "evacuated", "color": COLOR_EVACUATED},
	])
	if world.drill:
		seen_drill = world.drill_serial
	select(0)
	camera.distance = 14.0
	camera.pitch = -60.0
	if not world.training:
		speed_index = SPEEDS.find(snapped(Engine.time_scale, 0.25)) if SPEEDS.has(snapped(Engine.time_scale, 0.25)) else 2
	if world.drill:
		hud.show_toast("Drill    %s    F1 for help" % world.driver_name())
	else:
		hud.show_toast("Driver: %s    F1 for help" % world.driver_name())


func show_error(w, message: String) -> void:
	world = w
	hud = HudScript.new()
	add_child(hud)
	hud.set_stats("Agent viewer could not start:\n%s\n\nEsc: back to the building editor" % message)
	hud.set_help(HELP_TEXT)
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
	return world.controllers[selected]


func select(index: int) -> void:
	if world.controllers.is_empty():
		return
	selected = posmod(index, world.controllers.size())
	camera.follow(controller().agent)
	if auto_floor:
		show_floor(view_floor(controller()))


func show_floor(index: int) -> void:
	var count = world.loader.levels.size()
	shown_floor = clamp(index, 0, count - 1)
	for i in count:
		visuals.levels[i].visible = i <= shown_floor
		visuals.ceilings[i].visible = i < shown_floor
	overlay.set_shown_floor(shown_floor)
	for c in world.controllers:
		c.agent.visible = agent_shown(c)


func view_floor(c) -> int:
	return c.stair.lo if c.stair != null else c.floor_index


func agent_shown(c) -> bool:
	if c.retired:
		return false
	if c.stair != null:
		return c.stair.lo == shown_floor or c.stair.hi == shown_floor
	return c.floor_index == shown_floor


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
	if v == Vector2.ZERO:
		return [0.0, 0.0]
	var right = camera.flat_right()
	var forward = camera.flat_forward()
	var world_dir = (right * v.x - forward * v.y).normalized()
	return [world_dir.x, world_dir.z]


func change_speed(step: int) -> void:
	if world.training:
		hud.show_toast("Speed is set by the Python side (--speedup)")
		return
	speed_index = clamp(speed_index + step, 0, SPEEDS.size() - 1)
	world.set_speed(SPEEDS[speed_index])
	hud.show_toast("Simulation speed x%s" % str(SPEEDS[speed_index]))


func _unhandled_input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	if world == null or world.nav == null:
		if event.keycode == KEY_ESCAPE:
			world.back_to_editor()
		return
	var key = event.keycode
	if key >= KEY_1 and key <= KEY_9:
		if key - KEY_1 < world.loader.levels.size():
			auto_floor = false
			show_floor(key - KEY_1)
			hud.show_toast("Showing floor %d" % (shown_floor + 1))
		return
	match key:
		KEY_0:
			auto_floor = true
			select(selected)
			hud.show_toast("Floor follows the agent")
		KEY_PAGEUP:
			auto_floor = false
			show_floor(shown_floor + 1)
		KEY_PAGEDOWN:
			auto_floor = false
			show_floor(shown_floor - 1)
		KEY_TAB, KEY_N:
			select(selected + (-1 if event.shift_pressed else 1))
			hud.show_toast("Agent %d" % (selected + 1))
		KEY_H:
			hud.toggle_all()
		KEY_F1, KEY_SLASH, KEY_QUESTION:
			hud.toggle_help()
		KEY_EQUAL, KEY_PLUS, KEY_KP_ADD:
			change_speed(1)
		KEY_MINUS, KEY_KP_SUBTRACT:
			change_speed(-1)
		KEY_SPACE:
			if not world.training:
				get_tree().paused = not get_tree().paused
				hud.show_toast("Paused" if get_tree().paused else "Running")
		KEY_M:
			if not world.training:
				hud.show_toast("Driver: %s" % world.cycle_driver())
		KEY_ENTER, KEY_KP_ENTER:
			if not world.training:
				if world.drill:
					world.restart_drill()
					hud.hide_summary()
					hud.show_toast("Drill restarted")
				elif controller():
					controller().needs_reset = true
		KEY_P:
			overlay.show_route = not overlay.show_route
		KEY_L:
			hud.toggle_legend()
			hud.show_toast("Legend %s" % ("on" if hud.legend_panel.visible else "off"))
		KEY_V:
			overlay.show_rays = not overlay.show_rays
		KEY_G:
			hud.show_toast("Distance map %s" % ("on" if overlay.toggle_heatmap(shown_floor) else "off"))
		KEY_T:
			hud.show_toast("Top-down view" if camera.toggle_top_down() else "Perspective view")
		KEY_F:
			camera.follow(controller().agent)
			hud.show_toast("Following agent %d" % (selected + 1))
		KEY_R:
			camera.set_home(world.loader.area(), world.loader.levels[shown_floor])
			camera.reset_view()
			hud.show_toast("View reset")
		KEY_ESCAPE:
			if not world.training:
				world.back_to_editor()


func _process(delta: float) -> void:
	if world == null or world.nav == null or world.controllers.is_empty():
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
	if overlay.show_rays and not world.training:
		c.ray_observation()
	overlay.refresh(c if agent_shown(c) else null)
	hud.set_stats(stats_text(c))


func on_drill_closed(report: Dictionary) -> void:
	if hud == null:
		return
	hud.show_summary(summary_text(report))
	hud.show_toast("Drill complete")


func paint_agent(c) -> void:
	var body = c.agent
	body.visible = agent_shown(c)
	if body.body_material == null:
		return
	body.body_material.albedo_color = state_color(c)


func state_color(c) -> Color:
	if c.retired and c.last_result == "exit":
		return COLOR_EVACUATED
	if c.agent.fallen:
		return COLOR_STUMBLED
	if c.agent.slow:
		return COLOR_SLOW
	return COLOR_MOVING


func stats_text(c) -> String:
	if world.drill:
		return drill_stats_text(c)
	var lines = []
	var f = c.nav_floor
	lines.append("EVACUATION AGENT    driver: %s" % world.driver_name())
	lines.append("Agent %d/%d    %s (showing %d%s)" % [selected + 1, world.controllers.size(), floor_text(c),
		shown_floor + 1, ", auto" if auto_floor else ""])
	if world.nav.multifloor:
		lines.append("Multi floor: started on floor %d, floors descended %d" % [c.start_floor + 1, c.floors_descended])
	lines.append("Knowledge: %s%s" % [c.knowledge_name(), "    EXIT IN SIGHT" if c.sees_exit() else ""])
	var body = c.agent
	var mps = body.max_speed * body.NOMINAL_MPS / body.SPEED
	var state = "FALLEN, up in %.1f s" % body.recovery_left if body.fallen else "walking"
	lines.append("Speed %.2f m/s%s    %s    stumbles %d    neighbours seen %d" % [mps, " (slow)" if body.slow else "", state,
		c.stumbles, c.visible_neighbors.size()])
	lines.append("Episode %d    step %d/%d    time left %d%%" % [c.episode, c.decision_steps, c.max_steps,
		roundi(100.0 * (1.0 - float(c.decision_steps) / c.max_steps))])
	var room = c.current_room
	lines.append("Exit (%s): %.1f m along the route    room %s    %s" % [f.exit_rule, c.previous_distance,
		str(room % 100000) if room >= 0 else "-", "IN DOORWAY" if c.current_door >= 0 else ""])
	lines.append("Episode reward %+.2f" % c.rewards.total())
	lines.append("  term            value   fired")
	for term in Rewards.WEIGHTS:
		var value = c.rewards.episode_terms[term]
		var count = c.rewards.episode_counts[term]
		var marker = "*" if count > 0 and term in Rewards.EVENT_TERMS else " "
		lines.append(" %s%-14s %+7.2f   %5d   (w %+.2f)" % [marker, term, value, count, Rewards.WEIGHTS[term]])
	if not c.rewards.recent_events.is_empty():
		lines.append("Recent events: " + ", ".join(c.rewards.recent_events.slice(0, 3)))
	if c.last_result != "":
		lines.append("Last episode: %s  %+.2f in %d steps" % [c.last_result, c.last_episode_reward, c.last_episode_steps])
	lines.append("Agent success: %d%% of last %d    total %d/%d exits" % [roundi(100 * c.success_rate()), c.history.size(),
		c.successes, c.episodes_done])
	lines.append("Curriculum: %s    success %d%% (window)" % [world.curriculum.describe(), roundi(100 * world.curriculum.success_rate())])
	var speed = "x%s" % str(snapped(Engine.time_scale, 0.01))
	lines.append("Sim speed %s %s    %s" % [speed, "(set by Python)" if world.training else "(+/-)",
		"PAUSED" if get_tree().paused and not world.training else ""])
	return "\n".join(lines)


func drill_stats_text(c) -> String:
	var report = world.drill_snapshot()
	var lines = []
	var ended = str(report["ended"])
	if ended == "all_out":
		lines.append("DRILL COMPLETE    everyone out")
	elif ended == "time_limit":
		lines.append("DRILL COMPLETE    time limit")
	else:
		lines.append("DRILL    running    %s" % world.driver_name())
	lines.append("Time %6.2f / %6.2f s    out %d/%d (%.1f%%)" % [report["sim_time_s"], report["time_limit_s"],
		report["evacuated"], report["agents"], report["evacuated_pct"]])
	lines.append("Stumbles %d    collisions %d" % [report["stumbles"], report["collisions"]])
	var ind = report["individual_s"]
	if int(ind["count"]) > 0:
		lines.append("Exit times  avg %.2f  med %.2f  max %.2f s" % [ind["mean"], ind["median"], ind["max"]])
	else:
		lines.append("Exit times  none yet")
	lines.append("")
	lines.append("Start floor  out")
	for row in report["per_floor"]:
		lines.append("  %-10d %d/%d" % [int(row["floor"]), int(row["evacuated"]), int(row["spawned"])])
	lines.append("")
	lines.append("Knowledge      out")
	for name in ["familiar", "partial", "unfamiliar"]:
		lines.append(group_line(name, report["by_knowledge"][name]))
	lines.append("")
	lines.append("Speed          out")
	for name in ["normal", "slow"]:
		lines.append(group_line(name, report["by_speed"][name]))
	lines.append("")
	var body = c.agent
	var mps = body.max_speed * body.NOMINAL_MPS / body.SPEED
	var state = agent_state_name(c)
	lines.append("Agent %d/%d  %s  %s  %.2f m/s  %s  stumbles %d" % [selected + 1, world.controllers.size(),
		floor_text(c), c.knowledge_name(), mps, state, c.stumbles])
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
	if c.agent.slow:
		return "slow"
	return "moving"
