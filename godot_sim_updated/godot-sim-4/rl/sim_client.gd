extends Node3D

const SimWire = preload("res://rl/sim_wire.gd")
const AgentScript = preload("res://rl/rl_agent.gd")
const WorldScript = preload("res://rl/rl_world.gd")
const COLOR_MOVING = Color(0.20, 0.82, 0.34)
const COLOR_SPRINTING = Color(0.98, 0.86, 0.12)
const COLOR_EXHAUSTED = Color(0.85, 0.2, 0.55)
const COLOR_SLOW = Color(0.62, 0.36, 0.95)
const COLOR_STUMBLED = Color(0.95, 0.42, 0.12)
const COLOR_EVACUATED = Color(0.25, 0.72, 1.0)
const HudScript = preload("res://rl/rl_hud.gd")
const ControlsScript = preload("res://rl/viewer_controls.gd")
const PRIVATE_COLOR = Color(1.0, 0.55, 0.1, 0.55)
const EXIT_COLOR = Color(0.1, 0.95, 0.35)
const MAX_EVENTS = 64
const SPEEDS = [0.25, 0.5, 1.0, 2.0, 4.0, 8.0]
const HELP_TEXT = """CONTROLS (K / F1 hide)
Mouse
  LMB drag       pan (grab world)
  LMB click      select box / agent / place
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
  Delete         remove selected agent / box
  1-9            show floor
  PgUp / PgDn    floor up / down (or HUD)
  0 / Follow     floor follows agent
  Enter          reset simulation
Sim & Boxes
  + / -  speed   Space  pause   M  driver
  W/S box floor  Shift+W/S 1 cm  R turn box
  C ceilings     L legend       H HUD
  Esc            cancel placement"""

signal changed

var main
var state := "idle"
var sim_id := 0
var message := ""
var layout := {}
var stats := {}
var agents := PackedFloat32Array()
var frames := 0
var events := []
var puppets := {}
var private := {}
var next_private := 1
var marker_root := Node3D.new()
var private_root := Node3D.new()
var puppet_root := Node3D.new()
var last_frame_ms := 0
var hud
var controls
var selected_slot := -1
var speed_index := 2
var driver_mode := "policy"
var view_active := false
var applying_floor := false


func setup(m) -> void:
	main = m
	name = "SimClient"
	for node in [marker_root, private_root, puppet_root]:
		add_child(node)
	hud = HudScript.new()
	hud.name = "HUD"
	add_child(hud)
	hud.stats_panel.visible = false
	hud.set_legend([
		{"label": "walking", "color": COLOR_MOVING},
		{"label": "sprinting", "color": COLOR_SPRINTING},
		{"label": "exhausted", "color": COLOR_EXHAUSTED},
		{"label": "slow", "color": COLOR_SLOW},
		{"label": "stumbled", "color": COLOR_STUMBLED},
		{"label": "evacuated", "color": COLOR_EVACUATED},
		{"label": "exit marker", "color": EXIT_COLOR},
	])
	hud.legend_panel.visible = false
	if main != null and main.cam != null:
		main.cam.can_left_pan = can_left_pan
		main.cam.left_pan_blocked = is_left_pan_blocked
	controls = ControlsScript.new()
	controls.name = "ViewerControls"
	add_child(controls)
	controls.setup(self, main.cam if main != null else null, hud, false)
	set_view_active(false)


func can_left_pan(screen: Vector2) -> bool:
	if main == null or not view_active or main.menu.visible or main.placing or main.drag_mode != "":
		return false
	if is_placing_agent():
		return true
	return main.box_under_mouse(screen) == 0


func is_left_pan_blocked() -> bool:
	return main == null or not view_active or main.menu.visible or main.placing or main.drag_mode != ""


func set_view_active(active: bool) -> void:
	view_active = active
	if controls != null:
		controls.enabled = active
		if not active:
			controls.placing = false
	if main != null and main.cam != null:
		main.cam.input_enabled = active
	if hud != null:
		hud.visible = active


func on_building_loaded() -> void:
	selected_slot = -1
	if controls != null:
		controls.placing = false
		controls.sync_floor(get_floor_count() - 1, false)


func on_main_floor_changed(floor_index: int) -> void:
	if controls != null:
		controls.sync_floor(floor_index, controls.auto_floor if applying_floor else false)


func is_placing_agent() -> bool:
	return controls != null and controls.placing


func handle_input(event: InputEvent) -> bool:
	if controls == null:
		return false
	return controls.handle_input(event)


func get_floor_count() -> int:
	return main.levels.size() if main != null else 0


func floor_height(index: int) -> float:
	if main == null or main.levels.is_empty():
		return 0.0
	return float(main.levels[clampi(index, 0, main.levels.size() - 1)])


func apply_floor(index: int) -> void:
	if main == null or main.levels.is_empty():
		return
	var val = clampi(index, 0, main.levels.size() - 1) + 1
	applying_floor = true
	main.floor_box.set_value_no_signal(val)
	main.show_floors(val)
	applying_floor = false


func is_slot_active(slot: int) -> bool:
	if not puppets.has(slot):
		return false
	var flags = int(puppets[slot].record[SimWire.I_FLAGS])
	return flags & (SimWire.FLAG_RETIRED | SimWire.FLAG_DORMANT) == 0


func active_slots() -> Array:
	var slots = []
	for slot in puppets:
		if is_slot_active(slot):
			slots.append(slot)
	slots.sort()
	return slots


func on_auto_floor_enabled() -> void:
	if not is_slot_active(selected_slot):
		var slots = active_slots()
		if not slots.is_empty():
			selected_slot = slots[0]
	if is_slot_active(selected_slot):
		select_slot(selected_slot)


func select_slot(slot: int) -> void:
	if not puppets.has(slot):
		return
	selected_slot = slot
	if main != null and main.cam != null:
		main.cam.follow(puppets[slot].body)
	if controls != null and controls.auto_floor:
		var fi = int(puppets[slot].record[SimWire.I_FLOOR])
		if fi != controls.shown_floor:
			apply_floor(fi)


func pickable_entries(shown_only: bool) -> Array:
	var entries = []
	var shown = controls.shown_floor if controls != null else 0
	for slot in puppets:
		var p = puppets[slot]
		if not p.body.visible:
			continue
		if shown_only:
			var fi = int(p.record[SimWire.I_FLOOR])
			var on_stair = int(p.record[SimWire.I_FLAGS]) & SimWire.FLAG_ON_STAIR != 0
			if fi != shown and not (on_stair and abs(fi - shown) <= 1):
				continue
		entries.append({"id": slot, "body": p.body})
	return entries


func pick_puppet_at(screen: Vector2, radius: float) -> int:
	if main == null or main.cam == null:
		return -1
	var picked = ControlsScript.pick_body_from_ray(main.cam, screen, pickable_entries(true), radius)
	if picked == null and (main.ceilings.is_empty() or not main.ceilings[0].visible):
		picked = ControlsScript.pick_body_from_ray(main.cam, screen, pickable_entries(false), radius)
	return int(picked) if picked != null else -1


func select_agent_at(screen: Vector2) -> bool:
	if not running():
		return false
	var slot = pick_puppet_at(screen, ControlsScript.SELECT_PICK_RADIUS)
	if slot < 0:
		return false
	select_slot(slot)
	if hud != null:
		hud.show_toast("Agent %d" % (slot + 1))
	return true


func remove_agent_at(screen: Vector2) -> bool:
	if not running():
		return false
	var slot = pick_puppet_at(screen, ControlsScript.REMOVE_PICK_RADIUS)
	if slot < 0:
		return false
	remove_agent_slot(slot)
	return true


func remove_agent_slot(slot: int) -> void:
	if not running() or slot < 0:
		return
	if slot == selected_slot:
		var was_following = main != null and main.cam != null and main.cam.following
		selected_slot = -1
		if main != null and main.cam != null:
			main.cam.target = null
			main.cam.following = false
		if was_following:
			for other in active_slots():
				if other != slot:
					select_slot(other)
					break
	command(SimWire.MSG_REMOVE_AGENT, {"slot": slot})
	if hud != null:
		hud.show_toast("Removing agent %d" % (slot + 1))


func remove_selected_agent() -> void:
	if selected_slot >= 0 and puppets.has(selected_slot):
		remove_agent_slot(selected_slot)


func cycle_agent(step: int) -> void:
	var slots = active_slots()
	if slots.is_empty():
		return
	var idx = slots.find(selected_slot)
	var next_idx = 0 if idx < 0 else posmod(idx + step, slots.size())
	select_slot(slots[next_idx])
	if hud != null:
		hud.show_toast("Agent %d" % (selected_slot + 1))


func can_place_agent() -> bool:
	if not running():
		if hud != null:
			hud.show_toast("Start the simulation first")
		return false
	return true


func place_agent_at(screen: Vector2) -> void:
	if not running() or main == null or main.cam == null:
		return
	var fi = controls.shown_floor if controls != null else 0
	var p = ControlsScript.plane_point(main.cam, screen, floor_height(fi))
	if p != null:
		command("add_agent", {"floor": fi, "at": p})


func add_agents_all_floors() -> void:
	if not can_place_agent():
		return
	var count = get_floor_count()
	for fi in count:
		command("add_agent", {"floor": fi})
	if hud != null:
		hud.show_toast("Adding an agent on each floor")


func follow_selected_agent() -> void:
	if not running() or main == null or main.cam == null:
		return
	if not is_slot_active(selected_slot):
		var slots = active_slots()
		if slots.is_empty():
			return
		selected_slot = slots[0]
	main.cam.follow(puppets[selected_slot].body)
	if hud != null:
		hud.show_toast("Following agent %d" % (selected_slot + 1))


func reset_camera_view() -> void:
	if main == null or main.cam == null:
		return
	var fi = controls.shown_floor if controls != null else max(get_floor_count() - 1, 0)
	main.cam.set_home(main.building_area(), floor_height(fi))
	main.cam.reset_view()
	if hud != null:
		hud.show_toast("View reset")


func change_speed(step: int) -> void:
	if not running():
		return
	speed_index = clampi(speed_index + step, 0, SPEEDS.size() - 1)
	var s = SPEEDS[speed_index]
	command("speed", {"value": s})
	if hud != null:
		hud.show_toast("Simulation speed x%s" % str(s))


func toggle_pause() -> void:
	if not running():
		return
	var paused = bool(stats.get("paused", false))
	command("resume" if paused else "pause")
	if hud != null:
		hud.show_toast("Running" if paused else "Paused")


func cycle_driver() -> void:
	if not running():
		return
	driver_mode = "policy" if driver_mode == "guide" else "guide"
	command("driver", {"value": driver_mode})


func restart_sim() -> void:
	if not running():
		return
	command("reset")
	if hud != null:
		hud.show_toast("Simulation reset")


func running() -> bool:
	return state == "starting" or state == "running"


func start(options := {}) -> void:
	var list = []
	for id in private:
		list.append(wire_object(id))
	options["objects"] = list
	state = "starting"
	message = "Asking the server for a simulation"
	main.sim_start.rpc_id(1, options)
	changed.emit()


func command(name: String, payload := {}) -> void:
	main.sim_command.rpc_id(1, name, payload)


func wire_object(id: String) -> Dictionary:
	var o = private[id]
	return {"id": id, "size": o.size, "pos": o.pos, "rot": o.rot}


func add_private_box(size: Vector3, pos: Vector3, rot: float) -> String:
	var id = "p%d" % next_private
	next_private += 1
	var node = MeshInstance3D.new()
	node.mesh = BoxMesh.new()
	node.mesh.size = size
	var mat = StandardMaterial3D.new()
	mat.albedo_color = PRIVATE_COLOR
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	node.material_override = mat
	node.position = pos
	node.rotation.y = rot
	private_root.add_child(node)
	private[id] = {"size": size, "pos": pos, "rot": rot, "node": node}
	if running():
		command("object_add", wire_object(id))
	changed.emit()
	return id


func move_private_box(id: String, pos: Vector3, rot: float) -> void:
	if not private.has(id):
		return
	var o = private[id]
	o.pos = pos
	o.rot = rot
	o.node.position = pos
	o.node.rotation.y = rot
	if running():
		command("object_update", wire_object(id))


func remove_private_box(id: String) -> void:
	if not private.has(id):
		return
	private[id].node.queue_free()
	private.erase(id)
	if running():
		command("object_remove", {"id": id})
	changed.emit()


func clear_private() -> void:
	for id in private:
		private[id].node.queue_free()
	private.clear()
	if running():
		command("objects_clear")
	changed.emit()


func on_event(info: Dictionary) -> void:
	events.append(info)
	if events.size() > MAX_EVENTS:
		events.pop_front()
	match str(info.get("kind", "")):
		"status":
			state = str(info.get("state", state))
			sim_id = int(info.get("sim_id", sim_id))
			message = str(info.get("message", ""))
			var new_layout = info.get("layout", {})
			if new_layout is Dictionary and not new_layout.is_empty() and new_layout != layout:
				layout = new_layout
				build_markers()
			if not running():
				clear_agents()
		"notice", "error":
			message = str(info.get("message", ""))
			if hud != null and message != "":
				hud.show_toast(message)
		"objects_applied":
			message = "Agents now see %d object(s), nav grid updated in %d ms" % [int(info.get("count", 0)), int(info.get("msec", 0))]
		"drill":
			message = "Drill done: %d/%d evacuated, last out %.1f s" % [int(info.get("evacuated", 0)), int(info.get("agents", 0)), float(info.get("last_out_s", 0.0))]
			if hud != null:
				hud.show_toast(message)
	changed.emit()


func on_frame(frame_stats: Dictionary, data: PackedFloat32Array) -> void:
	if not running() or int(frame_stats.get("sim_id", -1)) != sim_id:
		return
	stats = frame_stats
	agents = data
	frames += 1
	last_frame_ms = Time.get_ticks_msec()
	var spd = snapped(float(stats.get("speed", 1.0)), 0.25)
	if SPEEDS.has(spd):
		speed_index = SPEEDS.find(spd)
	var drv = str(stats.get("driver", ""))
	if drv != "":
		driver_mode = "guide" if drv.begins_with("guide") else "policy"
	var seen = {}
	var stride = SimWire.AGENT_STRIDE
	for i in range(0, data.size() - stride + 1, stride):
		var slot = int(data[i + SimWire.I_SLOT])
		seen[slot] = true
		update_puppet(slot, data.slice(i, i + stride))
	for slot in puppets.keys():
		if not seen.has(slot):
			var dead_body = puppets[slot].body
			if main != null and main.cam != null and main.cam.target == dead_body:
				main.cam.target = null
				main.cam.following = false
			if slot == selected_slot:
				selected_slot = -1
			dead_body.queue_free()
			puppets.erase(slot)


func update_puppet(slot: int, r: PackedFloat32Array) -> void:
	var p = puppets.get(slot)
	var target = Vector3(r[SimWire.I_X], r[SimWire.I_Y], r[SimWire.I_Z])
	if p == null:
		var body = CharacterBody3D.new()
		body.set_script(AgentScript)
		puppet_root.add_child(body)
		body.collision_layer = 0
		body.collision_mask = 0
		body.set_physics_process(false)
		body.add_visuals(WorldScript.AGENT_COLORS[slot % WorldScript.AGENT_COLORS.size()])
		body.position = target
		p = {"body": body, "from": target, "to": target, "yaw_from": r[SimWire.I_YAW], "yaw_to": r[SimWire.I_YAW], "t": 1.0, "record": r, "color": Color.BLACK}
		puppets[slot] = p
	var body = p.body
	p.from = body.position
	p.to = target
	p.yaw_from = body.yaw
	p.yaw_to = r[SimWire.I_YAW]
	p.t = 0.0
	p.record = r
	var flags = int(r[SimWire.I_FLAGS])
	var speed = r[SimWire.I_SPEED]
	var heading = Vector2(-sin(p.yaw_to), -cos(p.yaw_to)) * speed
	body.velocity = Vector3(heading.x, 0.0, heading.y)
	body.walk_speed = r[SimWire.I_WALK]
	body.stamina = r[SimWire.I_STAMINA]
	body.sprinting = flags & SimWire.FLAG_SPRINTING != 0
	body.exhausted = flags & SimWire.FLAG_EXHAUSTED != 0
	body.fallen = flags & SimWire.FLAG_FALLEN != 0
	if body.slow != (flags & SimWire.FLAG_SLOW != 0):
		body.slow = flags & SimWire.FLAG_SLOW != 0
		body.apply_body_look()
	body.set_knowledge_marker(int(r[SimWire.I_KNOWLEDGE]))
	var color = state_color(flags)
	if color != p.color:
		p.color = color
		body.set_tint(color)


func state_color(flags: int) -> Color:
	if flags & SimWire.FLAG_EVACUATED:
		return COLOR_EVACUATED
	if flags & SimWire.FLAG_FALLEN:
		return COLOR_STUMBLED
	if flags & SimWire.FLAG_EXHAUSTED:
		return COLOR_EXHAUSTED
	if flags & SimWire.FLAG_SPRINTING:
		return COLOR_SPRINTING
	if flags & SimWire.FLAG_SLOW:
		return COLOR_SLOW
	return COLOR_MOVING


func shown_floors() -> int:
	return int(main.floor_box.value) if main != null else 999


func _process(delta: float) -> void:
	var limit = shown_floors()
	for slot in puppets:
		var p = puppets[slot]
		var body = p.body
		p.t = minf(p.t + delta / SimWire.FRAME_SECONDS, 1.0)
		body.position = p.from.lerp(p.to, p.t)
		body.yaw = lerp_angle(p.yaw_from, p.yaw_to, p.t)
		var flags = int(p.record[SimWire.I_FLAGS])
		body.visible = flags & (SimWire.FLAG_RETIRED | SimWire.FLAG_DORMANT) == 0 and int(p.record[SimWire.I_FLOOR]) < limit
		if body.visible:
			body.update_visual(delta)
	for i in marker_root.get_child_count():
		var marker = marker_root.get_child(i)
		marker.visible = int(marker.get_meta("floor", 0)) < limit
	if controls != null and controls.auto_floor and is_slot_active(selected_slot):
		var fi = int(puppets[selected_slot].record[SimWire.I_FLOOR])
		if fi != controls.shown_floor:
			apply_floor(fi)
	if hud != null:
		if running() and is_slot_active(selected_slot):
			var rec = puppets[selected_slot].record
			var flags = int(rec[SimWire.I_FLAGS])
			var state_idx = clampi(int(rec[SimWire.I_STATE]), 0, SimWire.STATE_NAMES.size() - 1)
			hud.set_stamina(rec[SimWire.I_STAMINA], "Agent %d  %s  %.2f m/s" % [selected_slot + 1, SimWire.STATE_NAMES[state_idx], rec[SimWire.I_SPEED]],
				stamina_color(flags), true)
		else:
			hud.set_stamina(0.0, "", Color.WHITE, false)


func stamina_color(flags: int) -> Color:
	if flags & SimWire.FLAG_EXHAUSTED:
		return COLOR_EXHAUSTED
	if flags & SimWire.FLAG_SPRINTING:
		return COLOR_SPRINTING
	return COLOR_MOVING


func build_markers() -> void:
	for child in marker_root.get_children():
		child.queue_free()
	var mat = StandardMaterial3D.new()
	mat.albedo_color = EXIT_COLOR
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	for f in layout.get("floors", []):
		for e in f.get("exits", []):
			var marker = MeshInstance3D.new()
			marker.mesh = CylinderMesh.new()
			marker.mesh.top_radius = 0.35
			marker.mesh.bottom_radius = 0.35
			marker.mesh.height = 0.06
			marker.material_override = mat
			marker.position = e + Vector3(0.0, 0.04, 0.0)
			marker.set_meta("floor", int(f.get("index", 0)))
			marker_root.add_child(marker)


func clear_agents() -> void:
	selected_slot = -1
	if main != null and main.cam != null:
		main.cam.target = null
		main.cam.following = false
	for slot in puppets:
		puppets[slot].body.queue_free()
	puppets.clear()
	agents = PackedFloat32Array()
	if hud != null:
		hud.set_stamina(0.0, "", Color.WHITE, false)


func clear() -> void:
	clear_agents()
	for child in marker_root.get_children():
		child.queue_free()
	for id in private:
		private[id].node.queue_free()
	private.clear()
	layout = {}
	stats = {}
	state = "idle"
	message = ""
	changed.emit()


func status_text() -> String:
	if state == "idle":
		return "Agents: not running    %d sim-only box(es)" % private.size()
	if state != "running" or stats.is_empty():
		return "Server sim %d: %s  %s" % [sim_id, state, message]
	var floor_parts = []
	var per_floor = stats.get("per_floor", {})
	var keys = per_floor.keys()
	keys.sort()
	for k in keys:
		floor_parts.append("F%d:%d" % [int(k) + 1, per_floor[k]])
	var age = (Time.get_ticks_msec() - last_frame_ms) / 1000.0
	return "Server sim %d %s  t=%.1fs x%.2f  active %d  evacuated %d/%d  %s  objects %d (seen by %d)%s\n%s" % [
		sim_id, "PAUSED" if stats.get("paused", false) else "running", float(stats.get("t", 0.0)), float(stats.get("speed", 1.0)),
		int(stats.get("active", 0)), int(stats.get("evacuated", 0)), int(stats.get("agents", 0)), " ".join(floor_parts),
		int(stats.get("objects", 0)), int(stats.get("object_sight", 0)), "  (no frames for %.1fs)" % age if age > 1.0 else "", message]
