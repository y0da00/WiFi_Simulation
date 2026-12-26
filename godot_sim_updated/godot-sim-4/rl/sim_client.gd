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
const LightsScript = preload("res://rl/building_lights.gd")
const GlbImporter = preload("res://rl/glb_importer.gd")
const BuildingLoader = preload("res://building_loader.gd")
const HazardsR4 = preload("res://rl/hazards_r4.gd")
const PRIVATE_COLOR = Color(1.0, 0.55, 0.1, 0.55)
const EXIT_COLOR = Color(0.1, 0.95, 0.35)
const BLOCKED_EXIT_COLOR = Color(0.95, 0.15, 0.12)
const PROP_SPECS = {"table": Vector3(1.4, 0.78, 0.8), "chair": Vector3(0.55, 0.85, 0.55), "lamp": Vector3(0.42, 1.75, 0.42), "exit_sign": Vector3(0.48, 0.24, 0.06)}
const PROP_NAMES = {"table": "Table", "chair": "Chair", "lamp": "Lamp", "exit_sign": "Exit Sign", "custom_glb": "Imported Model", "box": "Box"}
const EXIT_SIGN_MOUNT = 2.25
const ROTATE_STEP_DEG = 15.0
const OBJECT_SYNC_SECONDS = 0.12
const FP_SEND_SECONDS = 0.5
const GHOST_OK_COLOR = Color(0.30, 0.95, 0.45, 0.42)
const GHOST_BAD_COLOR = Color(0.95, 0.30, 0.25, 0.42)
const SELECT_COLOR = Color(1.0, 0.85, 0.15)
const SELECT_PAD = 0.08
const PICK_MIN_SIZE = 0.14
const PLACE_SNAP = 0.05
const GHOST_SMOOTHING = 22.0
const INTERIOR_INSET = 0.35
const FP_SWALLOWED_KEYS = [KEY_TAB, KEY_N, KEY_F, KEY_R, KEY_T, KEY_X, KEY_DELETE, KEY_BACKSPACE]
const FP_MOVE_KEYS = [KEY_W, KEY_A, KEY_S, KEY_D, KEY_E, KEY_Q]
const MAX_EVENTS = 64
const SPEEDS = [0.25, 0.5, 1.0, 2.0, 4.0, 8.0]
const HELP_TEXT = """CONTROLS (K / F1 hide)
Mouse
  LMB drag       pan (grab world)
  LMB click      select object / agent / place
  LMB on object  select + drag object
  RMB / Shift+RMB orbit / pan
  Wheel          zoom
  MMB click      remove agent
Camera
  WASD           fly (Shift faster)
  E / Q          up / down
  F follow   R reset   T top-down
  V              1st person (mouse look, WASD, Shift sprint, Esc exit)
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
  W/S object floor  R/Shift+R turn 15 deg  Del remove
  C ceilings     L legend       H HUD
  Esc            cancel placement / deselect"""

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
var fire_root := Node3D.new()
var attention_root := Node3D.new()
var lights
var fire_visuals := []
var attention_visuals := []
var attention_enabled := false
var fp_slot := -1
var last_frame_ms := 0
var hud
var controls
var selected_slot := -1
var speed_index := 2
var driver_mode := "policy"
var view_active := false
var applying_floor := false
var prop_kind := ""
var prop_ghost: Node3D
var prop_ghost_rot := 0.0
var prop_ghost_ok := true
var prop_spot := Vector2.ZERO
var prop_floor := -1
var prop_pending_glb := {}
var ghost_ok_mat: StandardMaterial3D
var ghost_bad_mat: StandardMaterial3D
var obj_selected := ""
var obj_dragging := false
var obj_grab := Vector2.ZERO
var obj_dirty := false
var obj_sync_left := 0.0
var select_highlight: Node3D
var slab_loader
var floor_polys := {}
var fp_last_move := Vector2.INF
var fp_last_sprint := false
var fp_send_left := 0.0
var fp_saved_view := {}
var command_hook: Callable
var hazard_view
var bomb_targeting := false
var hazard_snapshot := {}


func setup(m) -> void:
	main = m
	name = "SimClient"
	process_priority = -1
	for node in [marker_root, private_root, puppet_root, fire_root, attention_root]:
		add_child(node)
	ghost_ok_mat = ghost_material(GHOST_OK_COLOR)
	ghost_bad_mat = ghost_material(GHOST_BAD_COLOR)
	select_highlight = make_select_highlight()
	select_highlight.visible = false
	add_child(select_highlight)
	lights = LightsScript.new()
	add_child(lights)
	hazard_view = HazardsR4.new()
	hazard_view.name = "HazardView"
	hazard_view.simulate = false
	add_child(hazard_view)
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
	hud.spawn_popup_confirmed.connect(on_spawn_popup_confirmed)
	hud.exit_toggle_requested.connect(on_exit_toggle_requested)
	hud.time_limit_requested.connect(on_time_limit_requested)
	hud.place_prop_requested.connect(on_place_prop_requested)
	hud.clear_props_requested.connect(clear_private)
	hud.preset_requested.connect(on_preset_requested)
	hud.ignite_fire_requested.connect(on_ignite_fire_requested)
	hud.clear_fire_requested.connect(on_clear_fire_requested)
	hud.memory_loss_toggled.connect(on_memory_loss_toggled)
	hud.first_person_toggled.connect(toggle_first_person)
	hud.lighting_toggled.connect(on_lighting_toggled)
	hud.attention_toggled.connect(on_attention_toggled)
	hud.glb_import_requested.connect(on_glb_import_requested)
	hud.hazard_requested.connect(on_hazard_requested)
	if main != null and main.cam != null:
		main.cam.can_left_pan = can_left_pan
		main.cam.left_pan_blocked = is_left_pan_blocked
		main.cam.ws_blocked = is_ws_blocked
	controls = ControlsScript.new()
	controls.name = "ViewerControls"
	add_child(controls)
	controls.setup(self, main.cam if main != null else null, hud, false)
	set_view_active(false)


func can_left_pan(screen: Vector2) -> bool:
	if main == null or not view_active or main.menu.visible or main.placing or main.drag_mode != "":
		return false
	if fp_slot >= 0 or prop_kind != "" or obj_dragging:
		return false
	if is_placing_agent():
		return true
	if object_at(screen) != "":
		return false
	return main.box_under_mouse(screen) == 0


func is_left_pan_blocked() -> bool:
	if main == null or not view_active or main.menu.visible or main.placing or main.drag_mode != "":
		return true
	return fp_slot >= 0 or prop_kind != "" or obj_dragging


func is_ws_blocked() -> bool:
	return fp_slot < 0 and obj_selected != "" and private.has(obj_selected)


func typing() -> bool:
	return controls != null and controls.typing()


func _input(event: InputEvent) -> void:
	if not view_active or fp_slot < 0:
		return
	if handle_fp_input(event):
		get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	if not view_active:
		return
	if handle_world_input(event):
		get_viewport().set_input_as_handled()


func handle_fp_input(event: InputEvent) -> bool:
	if fp_slot < 0:
		return false
	if event is InputEventMouseMotion:
		if main != null and main.cam != null:
			main.cam.fp_look(event.relative)
		return true
	if event is InputEventKey and event.pressed and not event.echo and not typing():
		if event.keycode == KEY_ESCAPE or event.keycode == KEY_V:
			exit_first_person()
			return true
	return false


func handle_world_input(event: InputEvent) -> bool:
	if fp_slot >= 0:
		return fp_swallows(event)
	if bomb_targeting and event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		set_bomb_targeting(false)
		if hud != null:
			hud.show_toast("Bomb targeting cancelled")
		return true
	if main != null and main.placing:
		return false
	if prop_kind != "":
		return handle_placement_input(event)
	return handle_object_input(event)


func fp_swallows(event: InputEvent) -> bool:
	if event is InputEventMouseButton:
		return true
	if event is InputEventKey:
		return event.physical_keycode in FP_MOVE_KEYS or event.keycode in FP_SWALLOWED_KEYS
	return false


func handle_placement_input(event: InputEvent) -> bool:
	if event is InputEventMouseMotion:
		update_prop_ghost(event.position)
		return false
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				place_prop_at(event.position, event.shift_pressed)
			return true
		if event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
			cancel_prop_placement()
			return true
		return false
	if event is InputEventKey and event.pressed and not typing():
		if event.keycode == KEY_ESCAPE and not event.echo:
			cancel_prop_placement()
			return true
		if event.keycode == KEY_R:
			prop_ghost_rot = wrapf(prop_ghost_rot + deg_to_rad(ROTATE_STEP_DEG) * (-1.0 if event.shift_pressed else 1.0), -PI, PI)
			if prop_ghost != null:
				prop_ghost.rotation.y = prop_ghost_rot
			return true
	return false


func handle_object_input(event: InputEvent) -> bool:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			if is_placing_agent():
				return false
			var id := object_at(event.position)
			if id == "":
				if obj_selected != "":
					select_object("")
				return false
			select_object(id)
			begin_object_drag(event.position)
			return true
		if obj_dragging:
			end_object_drag()
			return true
		return false
	if event is InputEventMouseMotion and obj_dragging:
		drag_object_to(event.position)
		return true
	if event is InputEventKey and event.pressed and obj_selected != "" and private.has(obj_selected) and not typing():
		if event.keycode == KEY_R:
			rotate_selected_object(-1.0 if event.shift_pressed else 1.0)
			return true
		if event.physical_keycode == KEY_W or event.physical_keycode == KEY_S:
			if not event.echo:
				change_object_floor(1 if event.physical_keycode == KEY_W else -1)
			return true
		if event.keycode == KEY_DELETE or event.keycode == KEY_BACKSPACE:
			if not event.echo:
				delete_selected_object()
			return true
		if event.keycode == KEY_ESCAPE and not event.echo:
			select_object("")
			if hud != null:
				hud.show_toast("Deselected")
			return true
	return false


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
	exit_first_person()
	cancel_prop_placement(false)
	select_object("")
	floor_polys = {}
	if controls != null:
		controls.placing = false
		controls.sync_floor(get_floor_count() - 1, false)
	setup_slab_loader()
	apply_stair_openings()


func setup_slab_loader() -> void:
	slab_loader = null
	if main == null or not main.data is Dictionary or main.data.is_empty() or main.floors.is_empty():
		return
	slab_loader = BuildingLoader.new()
	slab_loader.data = main.data
	slab_loader.levels = main.levels.duplicate()
	slab_loader.attach_slab_holders(main.floors, main.ceilings)
	slab_loader.show_plan_stairs(main.level_nodes)


func stair_list() -> Array:
	var list := []
	if slab_loader != null:
		list.append_array(slab_loader.plan_stairs())
	for row in layout.get("stairs", []):
		if row is Dictionary:
			list.append(row)
	return list


func apply_stair_openings() -> Dictionary:
	if slab_loader == null:
		return {}
	return slab_loader.apply_stair_openings(stair_list())


func on_main_floor_changed(floor_index: int) -> void:
	if controls != null:
		controls.sync_floor(floor_index, controls.auto_floor if applying_floor else false)


func is_placing_agent() -> bool:
	return controls != null and controls.placing


func handle_input(event: InputEvent) -> bool:
	if view_active and event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_V:
		if controls == null or not controls.typing():
			toggle_first_person()
			return true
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
	if fp_slot >= 0 and slot != fp_slot:
		return
	selected_slot = slot
	if attention_enabled and running():
		command("select_attention", {"slot": selected_slot})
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
	if bomb_targeting:
		return detonate_at(screen)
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
	if command_hook.is_valid():
		command_hook.call(name, payload)
		return
	if main == null:
		return
	main.sim_command.rpc_id(1, name, payload)


func wire_object(id: String) -> Dictionary:
	var o = private[id]
	return {"id": id, "kind": o.get("kind", "box"), "size": o.size, "pos": o.pos, "rot": o.rot, "dir": o.get("dir", Vector2.ZERO)}


func build_prop_node(kind: String, size: Vector3) -> Node3D:
	var root_n := Node3D.new()
	if kind == "table":
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.58, 0.38, 0.20)
		var top := MeshInstance3D.new()
		top.mesh = BoxMesh.new()
		top.mesh.size = Vector3(size.x, 0.08, size.z)
		top.material_override = mat
		top.position = Vector3(0.0, size.y * 0.5 - 0.04, 0.0)
		root_n.add_child(top)
		for sx in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				var leg := MeshInstance3D.new()
				leg.mesh = BoxMesh.new()
				leg.mesh.size = Vector3(0.07, size.y - 0.08, 0.07)
				leg.material_override = mat
				leg.position = Vector3(sx * (size.x * 0.5 - 0.06), -0.04, sz * (size.z * 0.5 - 0.06))
				root_n.add_child(leg)
		return root_n
	if kind == "chair":
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.32, 0.45, 0.62)
		var seat := MeshInstance3D.new()
		seat.mesh = BoxMesh.new()
		seat.mesh.size = Vector3(size.x, 0.07, size.z)
		seat.material_override = mat
		seat.position = Vector3(0.0, 0.0, 0.0)
		root_n.add_child(seat)
		var back := MeshInstance3D.new()
		back.mesh = BoxMesh.new()
		back.mesh.size = Vector3(size.x, size.y * 0.5, 0.06)
		back.material_override = mat
		back.position = Vector3(0.0, size.y * 0.25, -size.z * 0.5 + 0.03)
		root_n.add_child(back)
		for sx in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				var leg := MeshInstance3D.new()
				leg.mesh = BoxMesh.new()
				leg.mesh.size = Vector3(0.05, size.y * 0.5, 0.05)
				leg.material_override = mat
				leg.position = Vector3(sx * (size.x * 0.5 - 0.04), -size.y * 0.25, sz * (size.z * 0.5 - 0.04))
				root_n.add_child(leg)
		return root_n
	if kind == "lamp":
		var pole_mat := StandardMaterial3D.new()
		pole_mat.albedo_color = Color(0.25, 0.25, 0.28)
		var pole := MeshInstance3D.new()
		pole.mesh = CylinderMesh.new()
		pole.mesh.top_radius = 0.03
		pole.mesh.bottom_radius = 0.14
		pole.mesh.height = size.y * 0.8
		pole.material_override = pole_mat
		pole.position = Vector3(0.0, -size.y * 0.1, 0.0)
		root_n.add_child(pole)
		var shade_mat := StandardMaterial3D.new()
		shade_mat.albedo_color = Color(1.0, 0.92, 0.65)
		shade_mat.emission_enabled = true
		shade_mat.emission = Color(1.0, 0.88, 0.55)
		shade_mat.emission_energy_multiplier = 1.4
		var shade := MeshInstance3D.new()
		shade.mesh = CylinderMesh.new()
		shade.mesh.top_radius = 0.12
		shade.mesh.bottom_radius = 0.21
		shade.mesh.height = 0.32
		shade.material_override = shade_mat
		shade.position = Vector3(0.0, size.y * 0.36, 0.0)
		root_n.add_child(shade)
		return root_n
	if kind == "exit_sign":
		return WorldScript.make_exit_sign()
	var box_n := MeshInstance3D.new()
	box_n.mesh = BoxMesh.new()
	box_n.mesh.size = size
	var bmat := StandardMaterial3D.new()
	bmat.albedo_color = PRIVATE_COLOR
	bmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	box_n.material_override = bmat
	root_n.add_child(box_n)
	return root_n


func prop_offset(kind: String, size: Vector3) -> float:
	return EXIT_SIGN_MOUNT if kind == "exit_sign" else size.y * 0.5


func prop_name(kind: String) -> String:
	return str(PROP_NAMES.get(kind, kind.capitalize()))


func floor_of_height(y: float) -> int:
	if main == null or main.levels.is_empty():
		return 0
	return int(main.level_of(y))


func shown_floor_index() -> int:
	var count := get_floor_count()
	if controls != null:
		return clampi(controls.shown_floor, 0, maxi(count - 1, 0))
	return clampi(shown_floors() - 1, 0, maxi(count - 1, 0))


func add_private_prop(kind: String, pos: Vector3, rot := 0.0, dir := Vector2.ZERO, floor_index := -1) -> String:
	var size: Vector3 = PROP_SPECS.get(kind, Vector3.ONE)
	var node := build_prop_node(kind, size)
	return register_private(kind, size, pos, rot, dir, node, floor_index)


func register_private(kind: String, size: Vector3, pos: Vector3, rot: float, dir: Vector2, node: Node3D, floor_index := -1) -> String:
	var id := "p%d" % next_private
	next_private += 1
	node.position = pos
	node.rotation.y = rot
	private_root.add_child(node)
	var fi := floor_index if floor_index >= 0 else floor_of_height(pos.y - prop_offset(kind, size) + 0.05)
	private[id] = {"kind": kind, "size": size, "pos": pos, "rot": rot, "dir": dir, "node": node, "floor": fi}
	if running():
		command("object_add", wire_object(id))
	changed.emit()
	return id


func on_spawn_popup_confirmed(counts: Dictionary, weights: Array, replace_existing: bool) -> void:
	if not running():
		return
	if weights.size() == 3:
		command("set_knowledge_split", {"familiar": weights[0], "partial": weights[1], "unfamiliar": weights[2]})
	command("spawn_per_floor", {"counts": counts, "replace": replace_existing})


func on_exit_toggle_requested(exit_index: int) -> void:
	if running():
		command("toggle_exit", {"index": exit_index})


func on_time_limit_requested(seconds: float) -> void:
	if running():
		command("set_time_limit", {"value": seconds})


func on_place_prop_requested(kind: String) -> void:
	if not begin_prop_placement(kind) and hud != null:
		hud.show_toast("Load a building first")


func ghost_material(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = color
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	return mat


func paint_ghost(node: Node, mat: Material) -> void:
	if node is GeometryInstance3D:
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if node is Label3D:
		node.modulate = Color(1.0, 1.0, 1.0, 0.6)
	elif node is MeshInstance3D or node is CSGShape3D:
		node.material_override = mat
	if node is Light3D:
		node.visible = false
	for child in node.get_children():
		paint_ghost(child, mat)


func prop_size(kind: String) -> Vector3:
	if kind == "custom_glb" and prop_pending_glb.has("size"):
		return prop_pending_glb.size
	return PROP_SPECS.get(kind, Vector3.ONE)


func begin_prop_placement(kind: String, glb := {}) -> bool:
	if main == null or main.cam == null or get_floor_count() <= 0:
		return false
	exit_first_person()
	cancel_prop_placement(false)
	select_object("")
	if controls != null:
		controls.placing = false
	if main.placing:
		main.stop_placing()
	if int(main.selected) != 0:
		main.select(0)
	prop_kind = kind
	prop_pending_glb = glb
	prop_ghost_rot = 0.0
	var size := prop_size(kind)
	prop_ghost = glb.node.duplicate() if kind == "custom_glb" and glb.has("node") else build_prop_node(kind, size)
	prop_ghost.name = "PlacementGhost"
	paint_ghost(prop_ghost, ghost_ok_mat)
	prop_ghost_ok = true
	add_child(prop_ghost)
	var fi := shown_floor_index()
	prop_spot = fallback_point(fi)
	prop_ghost.position = Vector3(prop_spot.x, floor_height(fi) + prop_offset(kind, size), prop_spot.y)
	prop_ghost.set_meta("target", prop_ghost.position)
	prop_floor = -1
	if is_inside_tree() and get_viewport() != null:
		update_prop_ghost(get_viewport().get_mouse_position(), true)
	show_prop_hint(fi)
	return true


func show_prop_hint(fi: int) -> void:
	prop_floor = fi
	if hud != null and prop_kind != "":
		hud.set_hint("Placing %s on floor %d:  LMB place  |  Shift+LMB place more  |  R/Shift+R rotate  |  RMB/Esc cancel" % [prop_name(prop_kind), fi + 1])


func cancel_prop_placement(notify := true) -> void:
	if prop_kind == "":
		return
	var was := prop_kind
	prop_kind = ""
	if prop_ghost != null and is_instance_valid(prop_ghost):
		prop_ghost.queue_free()
	prop_ghost = null
	if prop_pending_glb.has("node") and is_instance_valid(prop_pending_glb.node) and prop_pending_glb.node.get_parent() == null:
		prop_pending_glb.node.queue_free()
	prop_pending_glb = {}
	if hud != null:
		hud.set_hint("")
		if notify:
			hud.show_toast("%s placement cancelled" % prop_name(was))


func update_prop_ghost(screen, snap_now := false) -> void:
	if prop_kind == "" or prop_ghost == null:
		return
	var fi := shown_floor_index()
	if fi != prop_floor:
		show_prop_hint(fi)
	var fy := floor_height(fi)
	var hit = ControlsScript.plane_point(main.cam, screen, fy) if screen is Vector2 and main != null and main.cam != null and main.cam.is_inside_tree() else null
	var ok := true
	if hit == null:
		prop_spot = fallback_point(fi)
	else:
		prop_spot = snap_point(hit)
		ok = inside_floor(fi, prop_spot)
	if ok != prop_ghost_ok:
		prop_ghost_ok = ok
		paint_ghost(prop_ghost, ghost_ok_mat if ok else ghost_bad_mat)
	prop_ghost.rotation.y = prop_ghost_rot
	var target := Vector3(prop_spot.x, fy + prop_offset(prop_kind, prop_size(prop_kind)), prop_spot.y)
	if snap_now or prop_ghost.position.distance_to(target) > 25.0:
		prop_ghost.position = target
	prop_ghost.set_meta("target", target)


func place_prop_at(screen, keep := false) -> String:
	if prop_kind == "":
		return ""
	update_prop_ghost(screen, true)
	var kind := prop_kind
	var fi := shown_floor_index()
	var spot := prop_spot if prop_ghost_ok else interior_point(fi, prop_spot)
	var size := prop_size(kind)
	var pos := Vector3(spot.x, floor_height(fi) + prop_offset(kind, size), spot.y)
	var id := ""
	if kind == "custom_glb":
		var glb := prop_pending_glb
		prop_pending_glb = {}
		id = register_private("custom_glb", size, pos, prop_ghost_rot, Vector2.ZERO, glb.node, fi)
		keep = false
	else:
		id = add_private_prop(kind, pos, prop_ghost_rot, Vector2.ZERO, fi)
	if hud != null:
		hud.show_toast("Placed %s on floor %d%s" % [prop_name(kind), fi + 1, "" if prop_ghost_ok else " (moved inside the building)"])
	if not keep:
		cancel_prop_placement(false)
		select_object(id)
	return id


func snap_point(p: Vector2) -> Vector2:
	return Vector2(snappedf(p.x, PLACE_SNAP), snappedf(p.y, PLACE_SNAP))


func floor_polygons(fi: int) -> Array:
	if floor_polys.has(fi):
		return floor_polys[fi]
	var polys := []
	if main != null and main.data is Dictionary:
		for apt in main.data.get("apartments", []):
			for piece in apt.get("floors", []):
				if int(main.level_of(float(piece[1]) + float(piece[2]))) == fi:
					var poly := BuildingLoader.plan(piece[0])
					if poly.size() >= 3:
						polys.append(poly)
	floor_polys[fi] = polys
	return polys


func inside_floor(fi: int, p: Vector2) -> bool:
	var polys := floor_polygons(fi)
	if polys.is_empty():
		return main == null or main.building_area().has_point(p)
	for poly in polys:
		if Geometry2D.is_point_in_polygon(p, poly):
			return true
	return false


func floor_anchor(fi: int) -> Vector2:
	var polys := floor_polygons(fi)
	if polys.is_empty():
		return main.building_area().get_center() if main != null else Vector2.ZERO
	var best: PackedVector2Array = polys[0]
	for poly in polys:
		if absf(BuildingLoader.signed_area(poly)) > absf(BuildingLoader.signed_area(best)):
			best = poly
	var c := BuildingLoader.polygon_center(best)
	if Geometry2D.is_point_in_polygon(c, best):
		return c
	var tri := BuildingLoader.triangulated(best)
	if tri.is_empty():
		return best[0]
	var pts: PackedVector2Array = tri.points
	var idx: PackedInt32Array = tri.indices
	var best_c := pts[idx[0]]
	var best_a := -1.0
	for i in range(0, idx.size() - 2, 3):
		var a := pts[idx[i]]
		var b := pts[idx[i + 1]]
		var cc := pts[idx[i + 2]]
		var area := absf((b - a).cross(cc - a))
		if area > best_a:
			best_a = area
			best_c = (a + b + cc) / 3.0
	return best_c


func interior_point(fi: int, p: Vector2) -> Vector2:
	if inside_floor(fi, p):
		return p
	var polys := floor_polygons(fi)
	if polys.is_empty():
		if main == null:
			return p
		var area: Rect2 = main.building_area().grow(-INTERIOR_INSET)
		return Vector2(clampf(p.x, area.position.x, area.end.x), clampf(p.y, area.position.y, area.end.y))
	var best := p
	var best_d := INF
	var best_poly: PackedVector2Array = polys[0]
	for poly in polys:
		for i in poly.size():
			var c := Geometry2D.get_closest_point_to_segment(p, poly[i], poly[(i + 1) % poly.size()])
			var d := c.distance_squared_to(p)
			if d < best_d:
				best_d = d
				best = c
				best_poly = poly
	var inward := best - p
	var toward := BuildingLoader.polygon_center(best_poly) - best
	for step in [INTERIOR_INSET, INTERIOR_INSET * 2.0, 1.0]:
		if inward.length() > 0.0001:
			var q: Vector2 = best + inward.normalized() * float(step)
			if inside_floor(fi, q):
				return q
		if toward.length() > 0.0001:
			var r: Vector2 = best + toward.normalized() * float(step)
			if inside_floor(fi, r):
				return r
	var anchor := floor_anchor(fi)
	for i in range(1, 21):
		var w := float(i) / 20.0
		var probe := best.lerp(anchor, w)
		if inside_floor(fi, probe):
			var deeper := best.lerp(anchor, minf(w + INTERIOR_INSET / maxf(best.distance_to(anchor), 0.01), 1.0))
			return deeper if inside_floor(fi, deeper) else probe
	return anchor


func fallback_point(fi: int) -> Vector2:
	if main != null and main.cam != null:
		var look := Vector2(main.cam.pivot.x, main.cam.pivot.z)
		if main.cam.following and is_instance_valid(main.cam.target):
			look = Vector2(main.cam.target.global_position.x, main.cam.target.global_position.z)
		var inner := interior_point(fi, look)
		var snapped := snap_point(inner)
		return snapped if inside_floor(fi, snapped) else inner
	return floor_anchor(fi)


func make_select_highlight() -> Node3D:
	var holder := Node3D.new()
	holder.name = "SelectionHighlight"
	var line_mat := StandardMaterial3D.new()
	line_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	line_mat.albedo_color = SELECT_COLOR
	line_mat.no_depth_test = true
	line_mat.render_priority = 10
	var verts := PackedVector3Array()
	var corners := []
	for y in [-0.5, 0.5]:
		corners.append([Vector3(-0.5, y, -0.5), Vector3(0.5, y, -0.5), Vector3(0.5, y, 0.5), Vector3(-0.5, y, 0.5)])
	for ring in corners:
		for i in 4:
			verts.append(ring[i])
			verts.append(ring[(i + 1) % 4])
	for i in 4:
		verts.append(corners[0][i])
		verts.append(corners[1][i])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	var lines := ArrayMesh.new()
	lines.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, arrays)
	var outline := MeshInstance3D.new()
	outline.name = "Outline"
	outline.mesh = lines
	outline.material_override = line_mat
	outline.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	holder.add_child(outline)
	var fill_mat := StandardMaterial3D.new()
	fill_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fill_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fill_mat.albedo_color = Color(SELECT_COLOR, 0.10)
	fill_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var fill := MeshInstance3D.new()
	fill.name = "Fill"
	var fill_box := BoxMesh.new()
	fill_box.size = Vector3.ONE
	fill.mesh = fill_box
	fill.material_override = fill_mat
	fill.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	holder.add_child(fill)
	return holder


func update_select_highlight() -> void:
	if select_highlight == null:
		return
	if obj_selected == "" or not private.has(obj_selected):
		select_highlight.visible = false
		return
	var o: Dictionary = private[obj_selected]
	var node: Node3D = o.node
	select_highlight.visible = is_instance_valid(node) and node.visible
	select_highlight.transform = Transform3D(Basis(Vector3.UP, float(o.rot)).scaled(o.size + Vector3.ONE * SELECT_PAD), o.pos)


func object_center(o: Dictionary) -> Vector3:
	return o.pos


func ray_box_distance(origin: Vector3, dir: Vector3, o: Dictionary) -> float:
	var size: Vector3 = o.size
	size = Vector3(maxf(size.x, PICK_MIN_SIZE), maxf(size.y, PICK_MIN_SIZE), maxf(size.z, PICK_MIN_SIZE))
	var rot := float(o.rot)
	var local_from := (origin - object_center(o)).rotated(Vector3.UP, -rot)
	var local_dir := dir.rotated(Vector3.UP, -rot)
	var hit = AABB(-size * 0.5, size).intersects_ray(local_from, local_dir)
	if hit == null:
		return -1.0
	return local_from.distance_to(hit)


func object_at(screen: Vector2) -> String:
	if main == null or main.cam == null or not main.cam.is_inside_tree() or private.is_empty():
		return ""
	var origin: Vector3 = main.cam.project_ray_origin(screen)
	var dir: Vector3 = main.cam.project_ray_normal(screen)
	var shown := shown_floor_index()
	var best := ""
	var best_rank := INF
	for id in private:
		var o: Dictionary = private[id]
		if not is_instance_valid(o.node) or not o.node.visible:
			continue
		var t := ray_box_distance(origin, dir, o)
		if t < 0.0:
			continue
		var rank := t + (0.0 if int(o.get("floor", 0)) == shown else 10000.0)
		if rank < best_rank:
			best_rank = rank
			best = id
	return best


func select_object(id: String) -> void:
	if id != "" and not private.has(id):
		id = ""
	if id == obj_selected:
		update_select_highlight()
		return
	if obj_dragging:
		end_object_drag()
	flush_object_sync()
	obj_selected = id
	if id != "" and main != null and int(main.selected) != 0:
		main.select(0)
	update_select_highlight()
	if hud != null:
		if id == "":
			hud.set_hint("")
		else:
			var hint_text := "Selected %s: LMB drag move | R/Shift+R rotate | W/S floor | Del remove | Esc deselect" % prop_name(str(private[id].kind))
			hud.set_hint(hint_text)
			hud.show_toast(hint_text)
	changed.emit()


func begin_object_drag(screen: Vector2) -> void:
	if obj_selected == "" or main == null or main.cam == null:
		return
	var o: Dictionary = private[obj_selected]
	var p = ControlsScript.plane_point(main.cam, screen, o.pos.y)
	obj_grab = Vector2(o.pos.x, o.pos.z) - p if p != null else Vector2.ZERO
	obj_dragging = true


func drag_object_to(screen: Vector2) -> void:
	if not obj_dragging or obj_selected == "" or not private.has(obj_selected) or main == null or main.cam == null:
		return
	var o: Dictionary = private[obj_selected]
	var p = ControlsScript.plane_point(main.cam, screen, o.pos.y)
	if p == null:
		return
	var want := interior_point(int(o.floor), snap_point(p + obj_grab))
	set_object_transform(obj_selected, Vector3(want.x, o.pos.y, want.y), float(o.rot), false)


func end_object_drag() -> void:
	if not obj_dragging:
		return
	obj_dragging = false
	flush_object_sync()


func set_object_transform(id: String, pos: Vector3, rot: float, sync_now: bool) -> void:
	if not private.has(id):
		return
	var o: Dictionary = private[id]
	o.pos = pos
	o.rot = rot
	if is_instance_valid(o.node):
		o.node.position = pos
		o.node.rotation.y = rot
	if id == obj_selected:
		obj_dirty = true
		update_select_highlight()
		if sync_now:
			flush_object_sync()
	elif running():
		command("object_update", wire_object(id))


func flush_object_sync() -> void:
	if not obj_dirty:
		return
	obj_dirty = false
	obj_sync_left = OBJECT_SYNC_SECONDS
	if running() and obj_selected != "" and private.has(obj_selected):
		command("object_update", wire_object(obj_selected))


func rotate_selected_object(direction: float) -> void:
	if obj_selected == "" or not private.has(obj_selected):
		return
	var o: Dictionary = private[obj_selected]
	var steps := roundf(rad_to_deg(float(o.rot)) / ROTATE_STEP_DEG) + direction
	var rot := wrapf(deg_to_rad(steps * ROTATE_STEP_DEG), -PI, PI)
	if str(o.kind) == "exit_sign":
		o.dir = Vector2(cos(rot), -sin(rot))
	set_object_transform(obj_selected, o.pos, rot, true)
	if hud != null:
		hud.show_toast("%s turned to %d deg" % [prop_name(str(o.kind)), posmod(roundi(rad_to_deg(rot)), 360)])


func change_object_floor(step: int) -> void:
	if obj_selected == "" or not private.has(obj_selected):
		return
	var o: Dictionary = private[obj_selected]
	var count := get_floor_count()
	var cur := int(o.get("floor", 0))
	var nf := clampi(cur + step, 0, maxi(count - 1, 0))
	if nf == cur:
		if hud != null:
			hud.show_toast("%s is already on the %s floor" % [prop_name(str(o.kind)), "top" if step > 0 else "bottom"])
		return
	var p2 := interior_point(nf, Vector2(o.pos.x, o.pos.z))
	o.floor = nf
	set_object_transform(obj_selected, Vector3(p2.x, floor_height(nf) + prop_offset(str(o.kind), o.size), p2.y), float(o.rot), true)
	if controls != null and nf != controls.shown_floor and main != null:
		controls.goto_floor(nf)
	update_select_highlight()
	if hud != null:
		hud.show_toast("%s moved to floor %d / %d" % [prop_name(str(o.kind)), nf + 1, count])


func delete_selected_object() -> void:
	if obj_selected == "" or not private.has(obj_selected):
		return
	var id := obj_selected
	var kind := str(private[id].kind)
	obj_dirty = false
	select_object("")
	remove_private_box(id)
	if hud != null:
		hud.show_toast("Removed %s" % prop_name(kind))


func on_preset_requested(preset_name: String) -> void:
	if running():
		command("apply_preset", {"name": preset_name})


func add_private_box(size: Vector3, pos: Vector3, rot: float) -> String:
	return register_private("box", size, pos, rot, Vector2.ZERO, build_prop_node("box", size))


func move_private_box(id: String, pos: Vector3, rot: float) -> void:
	if not private.has(id):
		return
	var o: Dictionary = private[id]
	o.floor = floor_of_height(pos.y - prop_offset(str(o.kind), o.size) + 0.05)
	set_object_transform(id, pos, rot, id == obj_selected)


func remove_private_box(id: String) -> void:
	if not private.has(id):
		return
	if id == obj_selected:
		obj_dirty = false
		select_object("")
	if is_instance_valid(private[id].node):
		private[id].node.queue_free()
	private.erase(id)
	if running():
		command("object_remove", {"id": id})
	changed.emit()


func clear_private() -> void:
	obj_dirty = false
	select_object("")
	for id in private:
		if is_instance_valid(private[id].node):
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
				apply_stair_openings()
				if hud != null:
					hud.configure_spawn_floors(layout.get("floors", []).size())
					hud.set_exits(layout.get("all_exits", []).size(), layout.get("blocked_exits", []))
			if not running():
				exit_first_person()
				clear_agents()
		"notice", "error":
			message = str(info.get("message", ""))
			if hud != null and message != "":
				hud.show_toast(message)
		"objects_applied":
			message = "Agents now see %d object(s), nav grid updated in %d ms" % [int(info.get("count", 0)), int(info.get("msec", 0))]
		"exits_updated":
			var blocked_arr = info.get("blocked", [])
			layout["blocked_exits"] = blocked_arr
			build_markers()
			if hud != null:
				hud.set_exits(layout.get("all_exits", []).size(), blocked_arr)
				if not info.get("ok", true) and str(info.get("reason", "")) != "":
					hud.show_toast(str(info.get("reason", "")))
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
	if hud != null:
		hud.set_timer(float(stats.get("time_limit_s", 0.0)), float(stats.get("time_remaining_s", 0.0)), int(stats.get("evacuated", 0)), int(stats.get("agents", 0)), bool(stats.get("time_expired", false)))
		var b_exits = stats.get("blocked_exits", [])
		if b_exits is Array:
			hud.set_exits(layout.get("all_exits", []).size(), b_exits)
	var attn_snap = stats.get("attention", {})
	if attn_snap is Dictionary:
		sync_attention_visuals(attn_snap)
	var hz_snap = stats.get("hazards_r4", {})
	if hz_snap is Dictionary and not hz_snap.is_empty():
		sync_hazards(hz_snap)
	var fcells = stats.get("fire_cells", [])
	if fcells is Array:
		sync_fire_visuals(fcells)
		if lights != null:
			lights.sync_fire_lights(fcells)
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
	process_first_person(delta)
	var limit = shown_floors()
	for slot in puppets:
		var p = puppets[slot]
		var body = p.body
		p.t = minf(p.t + delta / SimWire.FRAME_SECONDS, 1.0)
		body.position = p.from.lerp(p.to, p.t)
		body.yaw = lerp_angle(p.yaw_from, p.yaw_to, p.t)
		var flags = int(p.record[SimWire.I_FLAGS])
		body.visible = slot != fp_slot and flags & (SimWire.FLAG_RETIRED | SimWire.FLAG_DORMANT) == 0 and int(p.record[SimWire.I_FLOOR]) < limit
		if body.visible:
			body.update_visual(delta)
	for i in marker_root.get_child_count():
		var marker = marker_root.get_child(i)
		marker.visible = int(marker.get_meta("floor", 0)) < limit
	if hazard_view != null:
		hazard_view.floor_limit = limit
	process_objects(delta, limit)
	if fp_slot < 0 and controls != null and controls.auto_floor and is_slot_active(selected_slot):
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


func process_objects(delta: float, limit: int) -> void:
	for id in private:
		var o: Dictionary = private[id]
		if is_instance_valid(o.node):
			o.node.visible = int(o.get("floor", 0)) < limit
	if obj_selected != "" and not private.has(obj_selected):
		select_object("")
	obj_sync_left -= delta
	if obj_dirty and obj_sync_left <= 0.0:
		flush_object_sync()
	update_select_highlight()
	if prop_kind != "" and prop_ghost != null and is_inside_tree() and get_viewport() != null:
		update_prop_ghost(get_viewport().get_mouse_position())
	if prop_kind != "" and prop_ghost != null and prop_ghost.has_meta("target"):
		var target: Vector3 = prop_ghost.get_meta("target")
		prop_ghost.position = prop_ghost.position.lerp(target, 1.0 - exp(-GHOST_SMOOTHING * delta))


func stamina_color(flags: int) -> Color:
	if flags & SimWire.FLAG_EXHAUSTED:
		return COLOR_EXHAUSTED
	if flags & SimWire.FLAG_SPRINTING:
		return COLOR_SPRINTING
	return COLOR_MOVING


func build_markers() -> void:
	for child in marker_root.get_children():
		child.queue_free()
	var open_mat := StandardMaterial3D.new()
	open_mat.albedo_color = EXIT_COLOR
	open_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var block_mat := StandardMaterial3D.new()
	block_mat.albedo_color = BLOCKED_EXIT_COLOR
	block_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var all_exits: Array = layout.get("all_exits", [])
	var blocked: Array = layout.get("blocked_exits", [])
	var ground_idx := int(layout.get("ground", 0))
	if not all_exits.is_empty():
		for i in all_exits.size():
			var e: Vector3 = all_exits[i]
			var is_b := i in blocked
			var marker := MeshInstance3D.new()
			marker.mesh = CylinderMesh.new()
			marker.mesh.top_radius = 0.38
			marker.mesh.bottom_radius = 0.38
			marker.mesh.height = 0.08
			marker.material_override = block_mat if is_b else open_mat
			marker.position = e + Vector3(0.0, 0.05, 0.0)
			marker.set_meta("floor", ground_idx)
			marker_root.add_child(marker)
			if is_b:
				for ang in [PI * 0.25, -PI * 0.25]:
					var bar := MeshInstance3D.new()
					bar.mesh = BoxMesh.new()
					bar.mesh.size = Vector3(1.0, 0.1, 0.1)
					bar.material_override = block_mat
					bar.position = e + Vector3(0.0, 0.9, 0.0)
					bar.rotation = Vector3(0.0, ang, ang)
					bar.set_meta("floor", ground_idx)
					marker_root.add_child(bar)
		if lights != null:
			lights.rebuild_exit_lights(all_exits, blocked)
	else:
		for f in layout.get("floors", []):
			for e in f.get("exits", []):
				var marker = MeshInstance3D.new()
				marker.mesh = CylinderMesh.new()
				marker.mesh.top_radius = 0.35
				marker.mesh.bottom_radius = 0.35
				marker.mesh.height = 0.06
				marker.material_override = open_mat
				marker.position = e + Vector3(0.0, 0.04, 0.0)
				marker.set_meta("floor", int(f.get("index", 0)))
				marker_root.add_child(marker)
	for s in layout.get("stairs", []):
		var s_kind: String = str(s.get("kind", "synthetic"))
		if s_kind == "plan":
			continue
		var s_lo: int = int(s.get("lo", 0))
		var s_hi: int = int(s.get("hi", s_lo + 1))
		var s_start: Vector2 = s.get("start", Vector2.ZERO)
		var s_u: Vector2 = s.get("u", Vector2.RIGHT)
		var s_across: Vector2 = s.get("across", Vector2.DOWN)
		var s_run: float = float(s.get("run", 3.0))
		var s_width: float = float(s.get("width", 1.1))
		var s_z0: float = float(s.get("z0", 0.0))
		var s_z1: float = float(s.get("z1", 2.9))
		var s_slope: float = float(s.get("slope", 4.0))
		var smat := StandardMaterial3D.new()
		smat.albedo_color = Color(0.88, 0.72, 0.42, 0.92) if s_kind == "synthetic" else Color(0.55, 0.78, 0.95, 0.92)
		smat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		var rise: float = s_z1 - s_z0
		var steps: int = maxi(int(ceil(rise / 0.18)), 1)
		var depth: float = s_run / float(steps)
		var yaw: float = atan2(-s_u.y, s_u.x)
		for si in steps:
			var sx: float = depth * (float(si) + 0.5)
			var top_y: float = s_z0 + rise * float(si + 1) / float(steps)
			var sp: Vector2 = s_start + s_u * sx
			var thick: float = minf(top_y - s_z0, 0.35) if s_kind == "chain" else top_y - s_z0
			var step_m := MeshInstance3D.new()
			step_m.mesh = BoxMesh.new()
			step_m.mesh.size = Vector3(depth, maxf(thick, 0.05), s_width)
			step_m.material_override = smat
			step_m.position = Vector3(sp.x, top_y - maxf(thick, 0.05) * 0.5, sp.y)
			step_m.rotation = Vector3(0.0, yaw, 0.0)
			step_m.set_meta("floor", s_lo)
			marker_root.add_child(step_m)
		var rail_mat := StandardMaterial3D.new()
		rail_mat.albedo_color = Color(0.35, 0.35, 0.38)
		rail_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		var mid_pt: Vector2 = s_start + s_u * (s_run * 0.5)
		var tilt: float = atan2(rise, s_run)
		for side in [-1.0, 1.0]:
			var at_pt: Vector2 = mid_pt + s_across * (s_width * 0.5 + 0.04) * side
			var rail_m := MeshInstance3D.new()
			rail_m.mesh = BoxMesh.new()
			rail_m.mesh.size = Vector3(s_slope, 0.05, 0.05)
			rail_m.material_override = rail_mat
			rail_m.position = Vector3(at_pt.x, (s_z0 + s_z1) * 0.5 + 0.95, at_pt.y)
			rail_m.rotation = Vector3(0.0, yaw, 0.0)
			rail_m.rotate_object_local(Vector3.BACK, tilt)
			rail_m.set_meta("floor", s_lo)
			marker_root.add_child(rail_m)
		var rim_mat := StandardMaterial3D.new()
		rim_mat.albedo_color = Color(0.85, 0.65, 0.25)
		rim_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		var half_w: float = s_width * 0.5 + 0.06
		for side in [-1.0, 1.0]:
			var rp: Vector2 = mid_pt + s_across * half_w * side
			var rim_m := MeshInstance3D.new()
			rim_m.mesh = BoxMesh.new()
			rim_m.mesh.size = Vector3(s_run, 0.06, 0.06)
			rim_m.material_override = rim_mat
			rim_m.position = Vector3(rp.x, s_z1 + 0.03, rp.y)
			rim_m.rotation = Vector3(0.0, yaw, 0.0)
			rim_m.set_meta("floor", s_hi)
			marker_root.add_child(rim_m)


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
	exit_first_person()
	cancel_prop_placement(false)
	obj_dirty = false
	select_object("")
	clear_agents()
	for child in marker_root.get_children():
		child.queue_free()
	for id in private:
		if is_instance_valid(private[id].node):
			private[id].node.queue_free()
	private.clear()
	slab_loader = null
	floor_polys = {}
	layout = {}
	stats = {}
	state = "idle"
	message = ""
	hazard_snapshot = {}
	set_bomb_targeting(false)
	if hazard_view != null:
		hazard_view.clear_view()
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
	return "Server sim %d %s  t=%.1fs x%.2f  active %d  evacuated %d/%d  window escapes %d  %s  objects %d (seen by %d)%s\n%s%s" % [
		sim_id, "PAUSED" if stats.get("paused", false) else "running", float(stats.get("t", 0.0)), float(stats.get("speed", 1.0)),
		int(stats.get("active", 0)), int(stats.get("evacuated", 0)), int(stats.get("agents", 0)), int(stats.get("window_escapes", 0)), " ".join(floor_parts),
		int(stats.get("objects", 0)), int(stats.get("object_sight", 0)), "  (no frames for %.1fs)" % age if age > 1.0 else "", hazard_line(), message]


func hazard_line() -> String:
	var text := str(hazard_snapshot.get("status", ""))
	if text == "" or text == "Hazards: none":
		return ""
	return text + "\n"


func sync_hazards(snap: Dictionary) -> void:
	hazard_snapshot = snap
	if hazard_view != null:
		hazard_view.apply_snapshot(snap)
	if hud != null:
		hud.set_hazard_status(snap)


func hazard_floor() -> int:
	return clampi(shown_floor_index(), 0, maxi(get_floor_count() - 1, 0))


func set_bomb_targeting(enabled: bool) -> void:
	bomb_targeting = enabled
	if hud != null:
		hud.set_bomb_targeting(enabled)
		hud.set_hint("Bomb armed: left click on floor %d to detonate (Esc cancels)" % (hazard_floor() + 1) if enabled else "")


func detonate_at(screen: Vector2) -> bool:
	if main == null or main.cam == null:
		return false
	var fi := hazard_floor()
	var y := floor_height(fi)
	var p = ControlsScript.plane_point(main.cam, screen, y)
	if p == null:
		return false
	set_bomb_targeting(false)
	command(SimWire.MSG_HAZARD_BOMB, {"floor": fi, "at": Vector3(p.x, y, p.y), "radius": 4.0, "block_doors": true})
	if hud != null:
		hud.show_toast("Bomb detonated on floor %d" % (fi + 1))
	return true


func on_hazard_requested(kind: String, options: Dictionary) -> void:
	if not running():
		if hud != null:
			hud.show_toast("Start the simulation first")
		return
	var fi := hazard_floor()
	match kind:
		"quake":
			command(SimWire.MSG_HAZARD_QUAKE, {"intensity": float(options.get("intensity", 0.8)), "duration": float(options.get("duration", 12.0))})
		"flood":
			command(SimWire.MSG_HAZARD_FLOOD, {"action": str(options.get("action", "toggle")), "rate": float(options.get("rate", 0.14)), "max_height": float(options.get("max_height", 3.0))})
		"bomb":
			var c := floor_anchor(fi) if main != null else Vector2.ZERO
			command(SimWire.MSG_HAZARD_BOMB, {"floor": fi, "at": Vector3(c.x, floor_height(fi), c.y), "radius": float(options.get("radius", 4.0)), "block_doors": bool(options.get("block_doors", true))})
		"bomb_target":
			set_bomb_targeting(bool(options.get("enabled", not bomb_targeting)))
			if hud != null and bomb_targeting:
				hud.show_toast("Bomb armed: click on floor %d" % (fi + 1))
		"threat":
			command(SimWire.MSG_HAZARD_THREAT, {"action": str(options.get("action", "toggle")), "floor": fi, "at": null})
		"clear":
			set_bomb_targeting(false)
			command(SimWire.MSG_HAZARD_CLEAR, {})


func on_ignite_fire_requested() -> void:
	if running():
		var fi := clampi(shown_floors(), 0, maxi(get_floor_count() - 1, 0))
		command("ignite_fire", {"floor": fi})


func on_clear_fire_requested() -> void:
	if running():
		command("clear_fire")


func on_memory_loss_toggled(enabled: bool) -> void:
	if running():
		command("set_memory_loss", {"enabled": enabled, "strength": 0.35})


func on_attention_toggled(enabled: bool) -> void:
	attention_enabled = enabled
	attention_root.visible = enabled
	if enabled and running():
		command("select_attention", {"slot": selected_slot})


func sync_attention_visuals(attn: Dictionary) -> void:
	attention_root.visible = attention_enabled
	if not attention_enabled:
		return
	var origin_arr = attn.get("origin", [])
	var links = attn.get("links", [])
	var valid_origin: bool = origin_arr is Array and origin_arr.size() >= 3
	var needed: int = links.size() if (valid_origin and links is Array) else 0
	while attention_visuals.size() < needed:
		var beam := MeshInstance3D.new()
		beam.mesh = BoxMesh.new()
		beam.mesh.size = Vector3(0.05, 0.05, 1.0)
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		beam.material_override = mat
		attention_root.add_child(beam)
		attention_visuals.append({"beam": beam, "mat": mat})
	var o_vec := Vector3(float(origin_arr[0]), float(origin_arr[1]), float(origin_arr[2])) if valid_origin else Vector3.ZERO
	for i in attention_visuals.size():
		var entry: Dictionary = attention_visuals[i]
		var beam: MeshInstance3D = entry.beam
		if i < needed:
			var lnk: Array = links[i]
			var t_vec := Vector3(float(lnk[0]), float(lnk[1]), float(lnk[2]))
			var w := clampf(float(lnk[3]), 0.05, 1.0)
			var kind := int(lnk[4])
			var delta := t_vec - o_vec
			var dist := delta.length()
			if dist > 0.08:
				beam.visible = true
				beam.look_at_from_position((o_vec + t_vec) * 0.5, t_vec, Vector3.UP if absf(delta.normalized().y) < 0.95 else Vector3.RIGHT)
				var thick := 0.025 + 0.075 * w
				beam.scale = Vector3(thick, thick, dist)
				var col := Color(0.2, 0.95, 0.35, 0.4 + 0.55 * w)
				if kind == 0:
					col = Color(0.2, 0.85, 1.0, 0.35 + 0.55 * w)
				elif kind == 1 or kind == 2:
					col = Color(1.0, 0.85, 0.2, 0.4 + 0.55 * w)
				entry.mat.albedo_color = col
			else:
				beam.visible = false
		else:
			beam.visible = false


func on_lighting_toggled(enabled: bool) -> void:
	if lights != null:
		lights.set_enabled(enabled)


func toggle_first_person() -> void:
	if fp_slot >= 0:
		exit_first_person()
	else:
		enter_first_person()


func enter_first_person(slot := -1) -> bool:
	if main == null or main.cam == null:
		return false
	if not running():
		if hud != null:
			hud.show_toast("Start the simulation first")
		return false
	var target_slot := slot if is_slot_active(slot) else selected_slot
	if not is_slot_active(target_slot):
		var slots := active_slots()
		if slots.is_empty():
			if hud != null:
				hud.show_toast("No active agent to control")
			return false
		target_slot = int(slots[0])
	cancel_prop_placement(false)
	select_object("")
	if controls != null:
		controls.placing = false
	select_slot(target_slot)
	fp_slot = target_slot
	var body: Node3D = puppets[fp_slot].body
	fp_saved_view = {"floors": shown_floors(), "auto": controls.auto_floor if controls != null else false, "ceilings": []}
	for c in main.ceilings:
		fp_saved_view.ceilings.append(c.visible)
	if get_floor_count() > 0 and shown_floors() < get_floor_count():
		apply_floor(get_floor_count() - 1)
	for c in main.ceilings:
		c.visible = true
	main.cam.enter_first_person(body, rad_to_deg(float(body.yaw)))
	body.visible = false
	fp_last_move = Vector2.INF
	fp_last_sprint = false
	fp_send_left = 0.0
	Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
	if hud != null:
		hud.btn_fp.text = "Exit 1stP (V)"
		hud.set_hint("1st person - Agent %d:  Mouse look  |  WASD move  |  Shift sprint  |  Esc / V exit" % (fp_slot + 1))
		hud.show_toast("First-person control on Agent %d" % (fp_slot + 1))
	return true


func exit_first_person() -> void:
	if fp_slot < 0:
		return
	var slot := fp_slot
	fp_slot = -1
	if puppets.has(slot) and is_instance_valid(puppets[slot].body):
		puppets[slot].body.visible = true
	if main != null and main.cam != null:
		main.cam.leave_first_person()
	if running():
		command("player_control", {"slot": -1, "move": Vector2.ZERO, "sprint": false})
	if Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED:
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	if not fp_saved_view.is_empty() and main != null:
		var floors_val := int(fp_saved_view.get("floors", 0))
		if floors_val >= 1 and floors_val != shown_floors() and get_floor_count() > 0:
			apply_floor(floors_val - 1)
		var saved: Array = fp_saved_view.get("ceilings", [])
		for i in mini(saved.size(), main.ceilings.size()):
			if is_instance_valid(main.ceilings[i]):
				main.ceilings[i].visible = bool(saved[i])
		if controls != null:
			controls.sync_floor(controls.shown_floor, bool(fp_saved_view.get("auto", false)))
	fp_saved_view = {}
	fp_last_move = Vector2.INF
	if hud != null:
		hud.btn_fp.text = "1st Person (V)"
		hud.set_hint("")
		hud.show_toast("Exited first-person control")


func fp_move_for_keys(forward: bool, left: bool, back: bool, right: bool) -> Vector2:
	var fwd := Vector2(0.0, -1.0)
	var side := Vector2(1.0, 0.0)
	if main != null and main.cam != null:
		fwd = main.cam.fp_forward()
		side = main.cam.fp_right()
	var move := Vector2.ZERO
	if forward:
		move += fwd
	if back:
		move -= fwd
	if right:
		move += side
	if left:
		move -= side
	return move.normalized() if move.length_squared() > 0.01 else Vector2.ZERO


func process_first_person(delta := 0.0) -> void:
	if fp_slot < 0:
		return
	if not running() or main == null or main.cam == null:
		exit_first_person()
		return
	if not is_slot_active(fp_slot):
		var gone := fp_slot
		exit_first_person()
		if hud != null:
			hud.show_toast("Agent %d left the building: first person ended" % (gone + 1))
		return
	var move := Vector2.ZERO
	var sprint := false
	if not typing():
		move = fp_move_for_keys(Input.is_physical_key_pressed(KEY_W), Input.is_physical_key_pressed(KEY_A),
			Input.is_physical_key_pressed(KEY_S), Input.is_physical_key_pressed(KEY_D))
		sprint = Input.is_key_pressed(KEY_SHIFT)
	fp_send_left -= delta
	if move != fp_last_move or sprint != fp_last_sprint or fp_send_left <= 0.0:
		fp_last_move = move
		fp_last_sprint = sprint
		fp_send_left = FP_SEND_SECONDS
		command("player_control", {"slot": fp_slot, "move": move, "sprint": sprint})


func sync_fire_visuals(fire_cells: Array) -> void:
	var needed := fire_cells.size()
	while fire_visuals.size() < needed:
		var holder := Node3D.new()
		var flame := MeshInstance3D.new()
		flame.mesh = CylinderMesh.new()
		flame.mesh.top_radius = 0.05
		flame.mesh.bottom_radius = 0.28
		flame.mesh.height = 0.9
		var fmat := StandardMaterial3D.new()
		fmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		fmat.albedo_color = Color(1.0, 0.38, 0.08, 0.85)
		fmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		flame.material_override = fmat
		flame.position = Vector3(0.0, 0.45, 0.0)
		holder.add_child(flame)
		var puff := MeshInstance3D.new()
		puff.mesh = SphereMesh.new()
		puff.mesh.radius = 0.38
		puff.mesh.height = 0.76
		var smat := StandardMaterial3D.new()
		smat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		smat.albedo_color = Color(0.22, 0.22, 0.25, 0.45)
		smat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		puff.material_override = smat
		puff.position = Vector3(0.0, 1.55, 0.0)
		holder.add_child(puff)
		fire_root.add_child(holder)
		fire_visuals.append({"root": holder, "flame": flame, "puff": puff})
	for i in fire_visuals.size():
		var entry: Dictionary = fire_visuals[i]
		var holder: Node3D = entry.root
		if i < needed:
			var c: Array = fire_cells[i]
			var fv := float(c[4])
			var sv := float(c[5])
			holder.visible = true
			holder.position = Vector3(float(c[1]), float(c[2]), float(c[3]))
			entry.flame.visible = fv > 0.15
			entry.flame.scale = Vector3.ONE * clampf(0.5 + fv, 0.5, 1.5)
			entry.puff.visible = sv > 0.18
			entry.puff.scale = Vector3.ONE * clampf(0.6 + sv * 1.1, 0.6, 1.8)
		else:
			holder.visible = false


func on_glb_import_requested(path: String) -> void:
	var loaded: Dictionary = GlbImporter.load_glb(path)
	if not loaded.get("ok", false):
		if hud != null:
			hud.show_toast(str(loaded.get("error", "GLB import failed")))
		return
	if not begin_prop_placement("custom_glb", loaded):
		loaded.node.queue_free()
		if hud != null:
			hud.show_toast("Load a building first")
		return
	if hud != null:
		var size: Vector3 = loaded.size
		hud.show_toast("Imported %s (%.1fx%.1fx%.1fm): click to place it" % [str(loaded.name), size.x, size.y, size.z])


func add_custom_glb(path: String) -> String:
	var loaded: Dictionary = GlbImporter.load_glb(path)
	if not loaded.get("ok", false):
		if hud != null:
			hud.show_toast(str(loaded.get("error", "GLB import failed")))
		return ""
	var fi := shown_floor_index()
	var size: Vector3 = loaded.size
	var spot := fallback_point(fi)
	var pos := Vector3(spot.x, floor_height(fi) + size.y * 0.5, spot.y)
	var id := register_private("custom_glb", size, pos, 0.0, Vector2.ZERO, loaded.node, fi)
	if hud != null:
		hud.show_toast("Imported %s (%.1fx%.1fx%.1fm)" % [str(loaded.name), size.x, size.y, size.z])
	return id
