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
const EvacMetrics = preload("res://rl/evac_metrics.gd")
const EvacOverlays = preload("res://rl/evac_overlays.gd")
const EvacReplay = preload("res://rl/evac_replay.gd")
const OptimizerScript = preload("res://rl/evac_optimizer.gd")
const StudioChromeScript = preload("res://rl/studio_chrome.gd")
const NavGridScript = preload("res://rl/nav_grid.gd")
const BuildingTransform = preload("res://rl/building_transform.gd")
const DoorAnimatorScript = preload("res://rl/door_animator.gd")
const Kit = preload("res://rl/visual_kit.gd")
const STUDIO_SECONDS = 0.5
const BREACH_PICK_RADIUS = 0.7
const BREACH_PICK_HEIGHTS = [1.2, 2.2, 0.4]
const BREACH_HOVER_COLOR = Color(0.13, 0.93, 1.0, 0.42)
const MINIMAP_SECONDS = 0.15
const STUDIO_DARK = Color(0.106, 0.129, 0.165)
const STUDIO_LIGHT = Color(0.925, 0.937, 0.953)
const STUDIO_DARK_AMBIENT = Color(0.75, 0.78, 0.85)
const STUDIO_LIGHT_AMBIENT = Color(1.0, 1.0, 1.0)
const SCENARIO_VERSION = 1
const DEFAULT_SCENARIO = "demo_scenario"
const MAX_FIRE_SOURCES = 4
const FIRE_SOURCE_GAP = 2.5
const JUMP_PITCH = -55.0
const JUMP_MIN_DISTANCE = 8.0
const JUMP_MAX_DISTANCE = 18.0
const UI_SECONDS = 0.12
const TRAIL_SECONDS = 0.1
const DENSITY_SECONDS = 0.2
const CRUSH_ALERT_SECONDS = 4.0
const STALL_WARN = 15.0
const STALL_CRIT = 40.0
const ELAPSED_WARN = 120.0
const ELAPSED_CRIT = 300.0
const ATTENTION_KINDS = ["Agent", "Door", "Stair", "Exit", "Sign"]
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
const THEME_HOLD_MS = 2500
const BACKROOMS_AMBIENT = Color(1.0, 0.9, 0.58)
const BACKROOMS_AMBIENT_ENERGY = 0.95
const BACKROOMS_BACKGROUND = Color(0.16, 0.148, 0.08)
const BACKROOMS_FOG = Color(0.6, 0.57, 0.33)
const BACKROOMS_FOG_DENSITY = 0.014
const BACKROOMS_FOG_SKY = 0.6
const BACKROOMS_LIGHT = Color(1.0, 0.92, 0.66)
const BACKROOMS_LIGHT_SCALE = 0.55
const BACKROOMS_FILL_ENERGY = 0.4
const ENV_THEME_PROPS = ["background_mode", "background_color", "ambient_light_source", "ambient_light_color", "ambient_light_energy",
	"fog_enabled", "fog_mode", "fog_light_color", "fog_light_energy", "fog_density", "fog_sky_affect", "fog_sun_scatter"]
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
var door_animator = DoorAnimatorScript.new()
var building_theme := "default"
var theme_saved := {}
var theme_hold_until := 0
var floor_polys := {}
var fp_last_move := Vector2.INF
var fp_last_sprint := false
var fp_send_left := 0.0
var fp_saved_view := {}
var command_hook: Callable
var metrics = EvacMetrics.new()
var overlays
var baseline := {}
var report_auto_shown := false
var heatmap_enabled := false
var trails_enabled := false
var ui_left := 0.0
var trail_left := 0.0
var density_left := 0.0
var crush_seen := 0
var crush_alert_left := 0.0
var last_cam_mode := ""
var last_ceilings := true
var replay = EvacReplay.new()
var live_stats := {}
var live_agents := PackedFloat32Array()
var scrub_paused_sim := false
var breach_mode := false
var breach_hover := -1
var breach_highlight: MeshInstance3D
var minimap_enabled := false
var minimap_left := 0.0
var minimap_wall_key := ""
var minimap_walls := []
var studio_light := false
var time_limit_s := 0.0
var fire_sources := []
var pending_scenario := {}
var scenario_dir_override := ""
var export_dir_override := ""
var last_scenario_path := ""
var last_export := {}
var optimizer
var studio_left := 0.0


func setup(m) -> void:
	main = m
	name = "SimClient"
	process_priority = -1
	for node in [marker_root, private_root, puppet_root, fire_root, attention_root]:
		add_child(node)
	overlays = EvacOverlays.new()
	add_child(overlays)
	ghost_ok_mat = ghost_material(GHOST_OK_COLOR)
	ghost_bad_mat = ghost_material(GHOST_BAD_COLOR)
	select_highlight = make_select_highlight()
	select_highlight.visible = false
	add_child(select_highlight)
	lights = LightsScript.new()
	add_child(lights)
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
	hud.set_legend_visible(false)
	hud.spawn_popup_confirmed.connect(on_spawn_popup_confirmed)
	hud.exit_toggle_requested.connect(on_exit_toggle_requested)
	hud.time_limit_requested.connect(on_time_limit_requested)
	hud.place_prop_requested.connect(on_place_prop_requested)
	hud.prop_color_changed.connect(on_prop_color_changed)
	hud.clear_props_requested.connect(clear_private)
	hud.preset_requested.connect(on_preset_requested)
	hud.ignite_fire_requested.connect(on_ignite_fire_requested)
	hud.clear_fire_requested.connect(on_clear_fire_requested)
	hud.memory_loss_toggled.connect(on_memory_loss_toggled)
	hud.first_person_toggled.connect(toggle_first_person)
	hud.lighting_toggled.connect(on_lighting_toggled)
	hud.attention_toggled.connect(on_attention_toggled)
	hud.glb_import_requested.connect(on_glb_import_requested)
	hud.play_pause_requested.connect(play_pause)
	hud.reset_requested.connect(restart_sim)
	hud.speed_requested.connect(set_speed_value)
	hud.camera_mode_requested.connect(set_camera_mode)
	hud.floor_view_requested.connect(view_floor)
	hud.home_requested.connect(frame_building)
	hud.report_toggle_requested.connect(toggle_report)
	hud.baseline_save_requested.connect(save_baseline)
	hud.baseline_clear_requested.connect(clear_baseline)
	hud.heatmap_toggled.connect(set_heatmap)
	hud.trails_toggled.connect(set_trails)
	hud.ceilings_toggle_requested.connect(toggle_ceilings)
	hud.spawn_count_requested.connect(spawn_total)
	hud.agent_place_toggle_requested.connect(toggle_agent_placement)
	hud.agents_per_floor_requested.connect(add_agents_all_floors)
	hud.breach_mode_toggled.connect(set_breach_mode)
	hud.restore_walls_requested.connect(restore_walls)
	hud.scenario_save_requested.connect(save_scenario)
	hud.scenario_load_requested.connect(load_scenario)
	hud.report_export_requested.connect(export_report)
	hud.timeline_scrubbed.connect(scrub_to)
	hud.timeline_step_requested.connect(step_timeline)
	hud.timeline_live_requested.connect(go_live)
	hud.minimap_toggled.connect(set_minimap)
	hud.studio_background_toggled.connect(set_studio_background)
	hud.minimap.jump_requested.connect(jump_camera_to)
	hud.studio_action_requested.connect(on_studio_action)
	breach_highlight = make_breach_highlight()
	add_child(breach_highlight)
	var reserve: Control = null
	if main != null and "main_ui" in main:
		reserve = main.main_ui
	hud.set_layout_mode(main != null, reserve)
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
	if fp_slot >= 0 or prop_kind != "" or obj_dragging or breach_mode:
		return false
	if is_placing_agent():
		return true
	if object_at(screen) != "":
		return false
	return main.box_under_mouse(screen) == 0


func is_left_pan_blocked() -> bool:
	if main == null or not view_active or main.menu.visible or main.placing or main.drag_mode != "":
		return true
	return fp_slot >= 0 or prop_kind != "" or obj_dragging or breach_mode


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
	if main != null and main.placing:
		return false
	if prop_kind != "":
		return handle_placement_input(event)
	if breach_mode:
		return handle_breach_input(event)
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
	drop_optimizer()
	setup_slab_loader()
	apply_stair_openings()
	configure_overlays()
	metrics.reset()
	report_auto_shown = false
	set_breach_mode(false)
	reset_replay()
	minimap_wall_key = ""
	if hud != null:
		hud.hide_summary()
		if main != null and not main.levels.is_empty():
			hud.minimap.set_area(main.building_area())
	refresh_wall_ui()


func configure_overlays() -> void:
	if overlays == null or main == null or main.levels.is_empty():
		return
	overlays.configure(main.building_area(), main.levels, inside_floor)


func setup_slab_loader() -> void:
	slab_loader = null
	door_animator.clear()
	if main == null or not main.data is Dictionary or main.data.is_empty() or main.floors.is_empty():
		return
	slab_loader = BuildingLoader.new()
	slab_loader.data = main.data
	slab_loader.levels = main.levels.duplicate()
	slab_loader.building_theme = building_theme
	slab_loader.attach_slab_holders(main.floors, main.ceilings)
	slab_loader.show_plan_stairs(main.level_nodes)
	slab_loader.tag_wall_nodes(main.level_nodes)
	door_animator.setup(slab_loader.upgrade_main_visuals(main.level_nodes))
	door_animator.set_hidden(building_theme == "backrooms")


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
	if view_active and event is InputEventKey and event.pressed and not event.echo and (controls == null or not controls.typing()):
		if event.keycode == KEY_B and fp_slot < 0:
			set_breach_mode(not breach_mode)
			return true
		if event.keycode == KEY_ESCAPE and breach_mode:
			set_breach_mode(false)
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
	if running():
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
	main.cam.smooth_reset_view()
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
	request_local_theme("default")
	if not running():
		return
	go_live(false)
	if slab_loader != null:
		slab_loader.restore_all_walls()
	refresh_wall_ui()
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
	var d := {"id": id, "kind": o.get("kind", "box"), "size": o.size, "pos": o.pos, "rot": o.rot, "dir": o.get("dir", Vector2.ZERO)}
	var c = object_color(o)
	if c is Color:
		d["color"] = color_list(c)
	return d



var prop_color_custom := false
var prop_color := Color(0.62, 0.42, 0.24)


static func color_list(c: Color) -> Array:
	return [snappedf(c.r, 0.0001), snappedf(c.g, 0.0001), snappedf(c.b, 0.0001)]


static func list_color(raw):
	if raw is Color:
		return Color(raw.r, raw.g, raw.b)
	if raw is Array and raw.size() >= 3:
		return Color(clampf(float(raw[0]), 0.0, 1.0), clampf(float(raw[1]), 0.0, 1.0), clampf(float(raw[2]), 0.0, 1.0))
	return null


func object_color(o: Dictionary):
	return o.get("color", null) if bool(o.get("custom_color", false)) else null


func tint_material(src, color: Color) -> StandardMaterial3D:
	var mat: StandardMaterial3D
	if src is StandardMaterial3D:
		mat = (src as StandardMaterial3D).duplicate()
	else:
		mat = StandardMaterial3D.new()
	mat.albedo_color = Color(color.r, color.g, color.b, mat.albedo_color.a if src is StandardMaterial3D else 1.0)
	return mat


func remember_materials(node: Node) -> void:
	if node is MeshInstance3D and not node.has_meta("pc_saved"):
		var mi := node as MeshInstance3D
		var surfaces := []
		if mi.mesh != null:
			for i in mi.mesh.get_surface_count():
				surfaces.append(mi.get_surface_override_material(i))
		mi.set_meta("pc_saved", true)
		mi.set_meta("pc_override", mi.material_override)
		mi.set_meta("pc_surfaces", surfaces)
	for child in node.get_children():
		remember_materials(child)


func restore_materials(node: Node) -> void:
	if node is MeshInstance3D and node.has_meta("pc_saved"):
		var mi := node as MeshInstance3D
		mi.material_override = mi.get_meta("pc_override")
		var surfaces: Array = mi.get_meta("pc_surfaces", [])
		for i in surfaces.size():
			mi.set_surface_override_material(i, surfaces[i])
	for child in node.get_children():
		restore_materials(child)


func tint_meshes(node: Node, color: Color) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.material_override != null or mi.mesh == null or mi.mesh.get_surface_count() == 0:
			mi.material_override = tint_material(mi.material_override, color)
		else:
			for i in mi.mesh.get_surface_count():
				var src = mi.get_surface_override_material(i)
				if src == null:
					src = mi.mesh.surface_get_material(i)
				mi.set_surface_override_material(i, tint_material(src, color))
	for child in node.get_children():
		tint_meshes(child, color)


func apply_prop_color(node: Node3D, kind: String, color) -> void:
	if node == null or not is_instance_valid(node):
		return
	if kind == "custom_glb":
		remember_materials(node)
		restore_materials(node)
		if color is Color:
			tint_meshes(node, color)
		return
	if kind == "exit_sign":
		var face := node.get_node_or_null("Face") as MeshInstance3D
		if face != null and face.material_override is StandardMaterial3D:
			var fm := face.material_override as StandardMaterial3D
			var fc: Color = color if color is Color else WorldScript.EXIT_SIGN_FACE_ALBEDO
			fm.albedo_color = fc
			fm.emission = fc.lightened(0.12) if color is Color else WorldScript.EXIT_SIGN_FACE_GLOW
		var glow := node.get_node_or_null("Glow") as OmniLight3D
		if glow != null:
			glow.light_color = (color as Color).lightened(0.2) if color is Color else WorldScript.EXIT_SIGN_LIGHT
		var lum := 0.0
		if color is Color:
			lum = 0.2126 * color.r + 0.7152 * color.g + 0.0722 * color.b
		for child in node.get_children():
			if child is Label3D:
				child.outline_size = 14 if lum > 0.6 else 0
				child.outline_modulate = Color(0.05, 0.05, 0.05)
		return
	if color is Color:
		if kind == "lamp":
			for child in node.get_children():
				if child is MeshInstance3D and child.mesh is CylinderMesh and is_equal_approx(child.mesh.height, 0.32):
					var sm := tint_material(child.material_override, color)
					sm.emission_enabled = true
					sm.emission = color
					child.material_override = sm
			return
		tint_meshes(node, color)
		return
	var fresh := build_prop_node(kind, Vector3.ONE)
	if kind == "lamp":
		var olds := node.get_children()
		var news := fresh.get_children()
		for i in mini(olds.size(), news.size()):
			if olds[i] is MeshInstance3D and news[i] is MeshInstance3D:
				olds[i].material_override = news[i].material_override
	else:
		for child in node.get_children():
			if child is MeshInstance3D:
				for src in fresh.get_children():
					if src is MeshInstance3D:
						child.material_override = src.material_override
						break
	fresh.free()


func ghost_tint_material() -> StandardMaterial3D:
	if not prop_color_custom:
		return ghost_ok_mat
	return ghost_material(Color(prop_color.r, prop_color.g, prop_color.b, 0.55))


func refresh_prop_ghost_paint() -> void:
	if prop_kind != "" and prop_ghost != null and is_instance_valid(prop_ghost):
		paint_ghost(prop_ghost, ghost_tint_material() if prop_ghost_ok else ghost_bad_mat)


func on_prop_color_changed(color: Color, custom: bool) -> void:
	prop_color_custom = custom
	if custom:
		prop_color = Color(color.r, color.g, color.b)
	refresh_prop_ghost_paint()
	if obj_selected != "" and private.has(obj_selected):
		set_object_color(obj_selected, prop_color if custom else null)
	if hud != null:
		if obj_selected != "" and private.has(obj_selected):
			hud.show_toast("%s recolored" % prop_name(str(private[obj_selected].kind)) if custom else "%s back to default color" % prop_name(str(private[obj_selected].kind)))


func set_object_color(id: String, color) -> void:
	if not private.has(id):
		return
	var o: Dictionary = private[id]
	o["custom_color"] = color is Color
	o["color"] = color if color is Color else null
	apply_prop_color(o.node, str(o.get("kind", "box")), object_color(o))
	if running():
		command("object_update", wire_object(id))
	changed.emit()


func prop_primary_color(id: String) -> Color:
	if not private.has(id):
		return Color.BLACK
	var o: Dictionary = private[id]
	var node: Node3D = o.node
	var kind := str(o.get("kind", "box"))
	if kind == "exit_sign":
		var face := node.get_node_or_null("Face") as MeshInstance3D
		if face != null and face.material_override is StandardMaterial3D:
			return face.material_override.albedo_color
	if kind == "custom_glb":
		var stack := [node]
		while not stack.is_empty():
			var n = stack.pop_back()
			if n is MeshInstance3D:
				var mi := n as MeshInstance3D
				if mi.material_override is StandardMaterial3D:
					return mi.material_override.albedo_color
				if mi.mesh != null and mi.mesh.get_surface_count() > 0:
					var sm = mi.get_surface_override_material(0)
					if sm == null:
						sm = mi.mesh.surface_get_material(0)
					if sm is StandardMaterial3D:
						return sm.albedo_color
			for c in n.get_children():
				stack.append(c)
		return Color.BLACK
	for child in node.get_children():
		if child is MeshInstance3D and child.material_override is StandardMaterial3D:
			if kind != "lamp" or (child.mesh is CylinderMesh and is_equal_approx(child.mesh.height, 0.32)):
				return child.material_override.albedo_color
	return Color.BLACK


func prop_mesh_key(kind: String, size: Vector3) -> String:
	return "prop_%s_%d_%d_%d" % [kind, roundi(size.x * 1000.0), roundi(size.y * 1000.0), roundi(size.z * 1000.0)]


func table_mesh(size: Vector3) -> Mesh:
	var key := prop_mesh_key("table", size)
	var cached := Kit.cached_mesh(key)
	if cached != null:
		return cached
	var st := Kit.begin()
	var hy := size.y * 0.5
	var hx := size.x * 0.5
	var hz := size.z * 0.5
	Kit.add_box(st, Vector3(0.0, hy - 0.0255, 0.0), Vector3(size.x, 0.039, size.z), Transform3D.IDENTITY, Vector3.RIGHT)
	Kit.add_hexa(st, [Vector3(-hx, hy - 0.006, -hz), Vector3(hx, hy - 0.006, -hz), Vector3(hx, hy - 0.006, hz), Vector3(-hx, hy - 0.006, hz),
		Vector3(-hx + 0.006, hy, -hz + 0.006), Vector3(hx - 0.006, hy, -hz + 0.006), Vector3(hx - 0.006, hy, hz - 0.006), Vector3(-hx + 0.006, hy, hz - 0.006)], Transform3D.IDENTITY, Vector3.RIGHT)
	Kit.add_hexa(st, [Vector3(-hx + 0.022, hy - 0.058, -hz + 0.022), Vector3(hx - 0.022, hy - 0.058, -hz + 0.022), Vector3(hx - 0.022, hy - 0.058, hz - 0.022), Vector3(-hx + 0.022, hy - 0.058, hz - 0.022),
		Vector3(-hx, hy - 0.045, -hz), Vector3(hx, hy - 0.045, -hz), Vector3(hx, hy - 0.045, hz), Vector3(-hx, hy - 0.045, hz)], Transform3D.IDENTITY, Vector3.RIGHT)
	var inset := 0.055
	var leg := 0.031
	var lx := hx - inset - leg
	var lz := hz - inset - leg
	var leg_top := hy - 0.058
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			Kit.add_tapered(st, Vector3(sx * lx, -hy, sz * lz), leg_top + hy, Vector2(0.021, 0.021), Vector2(leg, leg))
	var apron_h := 0.095
	var apron_t := 0.022
	var ay := leg_top - apron_h * 0.5
	var ax := lx + leg - apron_t * 0.5 - 0.006
	var az := lz + leg - apron_t * 0.5 - 0.006
	for s in [-1.0, 1.0]:
		Kit.add_box(st, Vector3(0.0, ay, s * az), Vector3(lx * 2.0, apron_h, apron_t), Transform3D.IDENTITY, Vector3.RIGHT)
		Kit.add_box(st, Vector3(s * ax, ay, 0.0), Vector3(apron_t, apron_h, lz * 2.0), Transform3D.IDENTITY, Vector3.BACK)
	return Kit.store_mesh(key, Kit.commit(st))


func chair_mesh(size: Vector3) -> Mesh:
	var key := prop_mesh_key("chair", size)
	var cached := Kit.cached_mesh(key)
	if cached != null:
		return cached
	var st := Kit.begin()
	var hy := size.y * 0.5
	var hx := size.x * 0.5
	var hz := size.z * 0.5
	var floor_y := -hy
	var seat_top := floor_y + minf(0.46, size.y * 0.54)
	var seat_t := 0.04
	var seat_bottom := seat_top - seat_t
	var rake := minf(0.07, size.z * 0.13)
	var lx := hx - 0.045
	var zf := hz - 0.05
	var zr := -hz + 0.024 + rake
	var zs := zr + 0.012
	Kit.add_bevel_slab(st, Vector3(0.0, seat_top - seat_t * 0.5, (zf + 0.03 + zr - 0.02) * 0.5), Vector3(size.x - 0.01, seat_t, zf + 0.03 - zr + 0.02), 0.012, Vector3.RIGHT)
	for sx in [-1.0, 1.0]:
		Kit.add_tapered(st, Vector3(sx * lx, floor_y, zf), seat_bottom - floor_y, Vector2(0.016, 0.016), Vector2(0.021, 0.021))
		Kit.add_tapered(st, Vector3(sx * lx, floor_y, zr), seat_bottom - floor_y, Vector2(0.017, 0.018), Vector2(0.021, 0.022), Vector3(0.0, 0.0, 0.012))
		Kit.add_tapered(st, Vector3(sx * lx, seat_bottom, zs), hy - seat_bottom, Vector2(0.021, 0.022), Vector2(0.017, 0.018), Vector3(0.0, 0.0, -rake))
	var post_h := hy - seat_bottom
	var tilt := -atan2(rake, post_h)
	for slat in [[post_h - 0.055, 0.085], [post_h * 0.52, 0.06]]:
		var t: float = slat[0] / post_h
		var c := Vector3(0.0, seat_bottom + slat[0], zs - rake * t)
		Kit.add_box(st, Vector3.ZERO, Vector3(lx * 2.0, slat[1], 0.02), Transform3D(Basis(Vector3.RIGHT, tilt), c), Vector3.RIGHT)
	var apron_h := 0.05
	var ay := seat_bottom - apron_h * 0.5
	var zmid := (zf + zs) * 0.5
	var zlen := zf - zs
	Kit.add_box(st, Vector3(0.0, ay, zf + 0.004), Vector3(lx * 2.0, apron_h, 0.018), Transform3D.IDENTITY, Vector3.RIGHT)
	Kit.add_box(st, Vector3(0.0, ay, zs - 0.004), Vector3(lx * 2.0, apron_h, 0.018), Transform3D.IDENTITY, Vector3.RIGHT)
	for s in [-1.0, 1.0]:
		Kit.add_box(st, Vector3(s * (lx + 0.004), ay, zmid), Vector3(0.018, apron_h, zlen), Transform3D.IDENTITY, Vector3.BACK)
	var side_y := floor_y + 0.15
	var cross_y := floor_y + 0.21
	for s in [-1.0, 1.0]:
		Kit.add_box(st, Vector3(s * lx, side_y, (zf + zr + 0.006) * 0.5), Vector3(0.018, 0.024, zf - zr - 0.006), Transform3D.IDENTITY, Vector3.BACK)
	Kit.add_box(st, Vector3(0.0, cross_y, zf), Vector3(lx * 2.0, 0.022, 0.016), Transform3D.IDENTITY, Vector3.RIGHT)
	Kit.add_box(st, Vector3(0.0, cross_y, zr + 0.006), Vector3(lx * 2.0, 0.022, 0.016), Transform3D.IDENTITY, Vector3.RIGHT)
	return Kit.store_mesh(key, Kit.commit(st))


func lamp_brass_mesh(size: Vector3) -> Mesh:
	var key := prop_mesh_key("lamp_brass", size)
	var cached := Kit.cached_mesh(key)
	if cached != null:
		return cached
	var st := Kit.begin()
	var hy := size.y * 0.5
	var floor_y := -hy
	var base_r := minf(size.x, size.z) * 0.4
	Kit.add_cylinder(st, Vector3(0.0, floor_y, 0.0), 0.016, base_r, base_r, 40)
	Kit.add_cylinder(st, Vector3(0.0, floor_y + 0.016, 0.0), 0.008, base_r - 0.004, base_r * 0.88, 40)
	Kit.add_cylinder(st, Vector3(0.0, floor_y + 0.024, 0.0), 0.03, 0.03, 0.018, 20)
	var shade_center := hy - 0.165
	var shade_bottom := shade_center - 0.16
	var split := floor_y + size.y * 0.55
	Kit.add_cylinder(st, Vector3(0.0, floor_y + 0.05, 0.0), split - floor_y - 0.05, 0.016, 0.015, 18)
	Kit.add_cylinder(st, Vector3(0.0, split, 0.0), 0.035, 0.02, 0.02, 18)
	Kit.add_cylinder(st, Vector3(0.0, split + 0.035, 0.0), shade_center + 0.03 - split - 0.035, 0.0085, 0.0085, 14)
	Kit.add_cylinder(st, Vector3(0.0, shade_center - 0.02, 0.0), 0.06, 0.022, 0.022, 16)
	Kit.add_cylinder(st, Vector3(0.0, shade_center + 0.04, 0.0), 0.012, 0.013, 0.006, 12)
	var chain_top := shade_center - 0.02
	var chain_end := shade_bottom - 0.09
	Kit.add_cylinder(st, Vector3(0.028, chain_end, 0.0), chain_top - chain_end, 0.0024, 0.0024, 6, false)
	Kit.add_box(st, Vector3(0.014, chain_top - 0.004, 0.0), Vector3(0.03, 0.005, 0.005))
	Kit.add_cylinder(st, Vector3(0.028, chain_end - 0.022, 0.0), 0.022, 0.0055, 0.0045, 10)
	return Kit.store_mesh(key, Kit.commit(st))


func lamp_shade_mesh() -> Mesh:
	var cached := Kit.cached_mesh("prop_lamp_shade")
	if cached != null:
		return cached
	var shade := CylinderMesh.new()
	shade.top_radius = 0.155
	shade.bottom_radius = 0.2
	shade.height = 0.32
	shade.radial_segments = 40
	shade.rings = 1
	shade.cap_top = false
	shade.cap_bottom = false
	return Kit.store_mesh("prop_lamp_shade", shade)


func prop_part(root_n: Node3D, part_name: String, mesh: Mesh, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = part_name
	mi.mesh = mesh
	mi.material_override = mat
	root_n.add_child(mi)
	return mi


func build_prop_node(kind: String, size: Vector3) -> Node3D:
	var root_n := Node3D.new()
	if kind == "table":
		prop_part(root_n, "TableWood", table_mesh(size), Kit.table_wood())
		root_n.set_meta("prop_parts", ["top", "top_bevel", "underside_bevel", "legs", "apron"])
		return root_n
	if kind == "chair":
		prop_part(root_n, "ChairWood", chair_mesh(size), Kit.chair_wood())
		root_n.set_meta("prop_parts", ["seat", "legs", "rear_posts", "back_slats", "apron", "stretchers"])
		return root_n
	if kind == "lamp":
		prop_part(root_n, "LampBrass", lamp_brass_mesh(size), Kit.brass_material())
		var shade := prop_part(root_n, "LampShade", lamp_shade_mesh(), Kit.linen_material())
		shade.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		shade.position = Vector3(0.0, size.y * 0.5 - 0.165, 0.0)
		root_n.set_meta("prop_parts", ["base", "lower_pole", "collar", "stem", "socket", "pull_chain", "shade"])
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
	private[id] = {"kind": kind, "size": size, "pos": pos, "rot": rot, "dir": dir, "node": node, "floor": fi, "custom_color": false, "color": null}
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
	time_limit_s = maxf(seconds, 0.0)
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
	paint_ghost(prop_ghost, ghost_tint_material())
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
		paint_ghost(prop_ghost, ghost_tint_material() if ok else ghost_bad_mat)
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
	if prop_color_custom and id != "":
		set_object_color(id, prop_color)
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
	if preset_name in WorldScript.SCENARIO_PRESETS:
		request_local_theme("backrooms" if preset_name == "backrooms" else "default")
	if running():
		command("apply_preset", {"name": preset_name})


func request_local_theme(theme_name: String) -> Dictionary:
	theme_hold_until = Time.get_ticks_msec() + THEME_HOLD_MS
	return set_building_theme(theme_name)


func set_building_theme(theme_name: String) -> Dictionary:
	var t: String = BuildingLoader.clean_theme(theme_name)
	var switched := t != building_theme
	building_theme = t
	var report := {}
	if slab_loader != null:
		report = slab_loader.set_building_theme(t)
	door_animator.set_hidden(t == "backrooms")
	apply_theme_ambience(t == "backrooms")
	report["theme"] = t
	if hud != null:
		hud.set_building_theme(t)
	if switched and hud != null:
		hud.show_toast("Welcome to the Backrooms (Level 0)" if t == "backrooms" else "Building theme restored", "warn" if t == "backrooms" else "good")
	return report


func is_backrooms() -> bool:
	return building_theme == "backrooms"


func theme_lights() -> Array:
	var out := []
	if main != null:
		for n in main.find_children("*", "DirectionalLight3D", true, false):
			if not n in out:
				out.append(n)
	if lights != null and lights.fill_light != null and not lights.fill_light in out:
		out.append(lights.fill_light)
	return out


func capture_ambience() -> Dictionary:
	var envs := []
	for env in studio_environments():
		var props := {}
		for p in ENV_THEME_PROPS:
			props[p] = env.get(p)
		envs.append([env, props])
	var lamp_rows := []
	for l in theme_lights():
		lamp_rows.append([l, l.light_color, l.light_energy])
	var base := [lights.base_ambient_energy, lights.base_fill_energy] if lights != null else []
	return {"envs": envs, "lights": lamp_rows, "base": base, "clear": RenderingServer.get_default_clear_color()}


func apply_theme_ambience(on: bool) -> void:
	if not on:
		restore_ambience()
		return
	if theme_saved.is_empty():
		theme_saved = capture_ambience()
	for env in studio_environments():
		env.background_mode = Environment.BG_COLOR
		env.background_color = BACKROOMS_BACKGROUND
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = BACKROOMS_AMBIENT
		env.ambient_light_energy = BACKROOMS_AMBIENT_ENERGY
		env.fog_enabled = true
		env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
		env.fog_light_color = BACKROOMS_FOG
		env.fog_light_energy = 1.0
		env.fog_density = BACKROOMS_FOG_DENSITY
		env.fog_sky_affect = BACKROOMS_FOG_SKY
		env.fog_sun_scatter = 0.0
	for row in theme_saved.get("lights", []):
		if is_instance_valid(row[0]):
			row[0].light_color = BACKROOMS_LIGHT
			row[0].light_energy = float(row[2]) * BACKROOMS_LIGHT_SCALE
	if lights != null:
		lights.set_base_energies(BACKROOMS_AMBIENT_ENERGY, BACKROOMS_FILL_ENERGY)
	RenderingServer.set_default_clear_color(BACKROOMS_BACKGROUND)


func restore_ambience() -> void:
	if theme_saved.is_empty():
		return
	for row in theme_saved.get("envs", []):
		if row[0] == null:
			continue
		for p in row[1]:
			row[0].set(p, row[1][p])
	for row in theme_saved.get("lights", []):
		if is_instance_valid(row[0]):
			row[0].light_color = row[1]
			row[0].light_energy = row[2]
	var base: Array = theme_saved.get("base", [])
	if lights != null and base.size() == 2:
		lights.set_base_energies(float(base[0]), float(base[1]))
	RenderingServer.set_default_clear_color(theme_saved.get("clear", RenderingServer.get_default_clear_color()))
	theme_saved = {}


func sync_server_theme(theme_name, force := false) -> void:
	var raw := str(theme_name)
	if raw == "":
		return
	var t: String = BuildingLoader.clean_theme(raw)
	if t == building_theme:
		theme_hold_until = 0
		return
	if force or Time.get_ticks_msec() >= theme_hold_until:
		theme_hold_until = 0
		set_building_theme(t)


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
			var was_running := running()
			var prev_state := state
			state = str(info.get("state", state))
			if running() and not was_running:
				begin_run()
			sim_id = int(info.get("sim_id", sim_id))
			if state == "running" and prev_state != "running":
				push_run_state()
			message = str(info.get("message", ""))
			var new_layout = info.get("layout", {})
			if new_layout is Dictionary and not new_layout.is_empty() and new_layout != layout:
				layout = new_layout
				sync_server_theme(layout.get("theme", ""))
				build_markers()
				apply_stair_openings()
				if hud != null:
					hud.configure_spawn_floors(layout.get("floors", []).size())
					hud.set_exits(layout.get("all_exits", []).size(), layout.get("blocked_exits", []))
			if not running():
				exit_first_person()
				clear_agents()
		"theme":
			sync_server_theme(info.get("name", "default"), true)
		"notice", "error":
			message = str(info.get("message", ""))
			if hud != null and message != "":
				hud.show_toast(message)
		"objects_applied":
			message = "Agents now see %d object(s), nav grid updated in %d ms" % [int(info.get("count", 0)), int(info.get("msec", 0))]
		"exits_updated":
			var blocked_arr = info.get("blocked", [])
			layout["blocked_exits"] = blocked_arr
			var new_exits = info.get("all_exits")
			if new_exits is Array:
				layout["all_exits"] = new_exits
			build_markers()
			if hud != null:
				hud.set_exits(layout.get("all_exits", []).size(), blocked_arr)
				if not info.get("ok", true) and str(info.get("reason", "")) != "":
					hud.show_toast(str(info.get("reason", "")))
		"walls_updated":
			var ids = info.get("breached", [])
			if slab_loader != null and ids is Array:
				slab_loader.set_breached_walls(ids)
			refresh_wall_ui()
			if hud != null and not bool(info.get("ok", true)) and str(info.get("reason", "")) != "":
				hud.show_toast(str(info.get("reason", "")), "warn")
		"drill":
			message = "Drill done: %d/%d evacuated, last out %.1f s" % [int(info.get("evacuated", 0)), int(info.get("agents", 0)), float(info.get("last_out_s", 0.0))]
			if hud != null:
				hud.show_toast(message)
	changed.emit()


func on_frame(frame_stats: Dictionary, data: PackedFloat32Array) -> void:
	if not running() or int(frame_stats.get("sim_id", -1)) != sim_id:
		return
	live_stats = frame_stats
	live_agents = data
	frames += 1
	last_frame_ms = Time.get_ticks_msec()
	if frame_stats.has("time_limit_s"):
		time_limit_s = float(frame_stats.get("time_limit_s", time_limit_s))
	if frame_stats.has("theme"):
		sync_server_theme(frame_stats.get("theme", ""))
	ingest_metrics(frame_stats, data)
	if replay.should_record(float(frame_stats.get("t", 0.0))):
		replay.record_frame(EvacReplay.make_snapshot(frame_stats, data))
	if not replay.is_scrubbing():
		present_frame(frame_stats, data)
	sync_timeline()


func present_frame(frame_stats: Dictionary, data: PackedFloat32Array) -> void:
	stats = frame_stats
	agents = data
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
	process_objects(delta, limit)
	process_doors(delta)
	if fp_slot < 0 and controls != null and controls.auto_floor and is_slot_active(selected_slot):
		var fi = int(puppets[selected_slot].record[SimWire.I_FLOOR])
		if fi != controls.shown_floor:
			apply_floor(fi)
	process_overlays(delta, limit)
	process_ui(delta)
	process_minimap(delta)
	process_studio(delta)


func door_people() -> Array:
	var people := []
	for slot in puppets:
		if not is_slot_active(slot):
			continue
		var body = puppets[slot].body
		if is_instance_valid(body):
			people.append(body.global_position if body.is_inside_tree() else body.position)
	if is_inside_tree() and get_viewport() != null:
		var cam3d := get_viewport().get_camera_3d()
		if cam3d != null:
			var eye := cam3d.global_position
			people.append(eye - Vector3(0.0, 1.5, 0.0) if fp_slot >= 0 else eye)
	return people


func door_blocked_points() -> Array:
	var out := []
	var all_exits: Array = layout.get("all_exits", [])
	for i in layout.get("blocked_exits", []):
		var k := int(i)
		if k >= 0 and k < all_exits.size() and all_exits[k] is Vector3:
			out.append(all_exits[k])
	return out


func process_doors(delta: float) -> void:
	if door_animator.door_count() == 0:
		return
	door_animator.set_blocked_points(door_blocked_points())
	door_animator.update(delta, door_people())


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
	if overlays != null:
		overlays.clear_agents()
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
	set_building_theme("default")
	door_animator.clear()
	drop_optimizer()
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
	set_breach_mode(false)
	if slab_loader != null:
		slab_loader.restore_all_walls()
	slab_loader = null
	floor_polys = {}
	layout = {}
	stats = {}
	live_stats = {}
	live_agents = PackedFloat32Array()
	reset_replay()
	pending_scenario = {}
	state = "idle"
	message = ""
	metrics.reset()
	report_auto_shown = false
	if overlays != null:
		overlays.clear_heat()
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


func on_ignite_fire_requested() -> void:
	if running():
		var fi := shown_floor_index()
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


func begin_run() -> void:
	metrics.reset()
	reset_replay()
	report_auto_shown = false
	crush_seen = 0
	crush_alert_left = 0.0
	if overlays != null:
		overlays.clear_agents()


func ingest_metrics(frame_stats: Dictionary, data: PackedFloat32Array) -> void:
	if metrics.ingest(frame_stats, data):
		report_auto_shown = false
		crush_seen = 0
		if overlays != null:
			overlays.clear_agents()
		if hud != null and hud.report_visible():
			hud.hide_summary()
	var crush := int(frame_stats.get("crush_incidents", 0))
	if crush > crush_seen:
		crush_alert_left = CRUSH_ALERT_SECONDS
		if hud != null:
			hud.show_toast("Crush incident detected (%d total)" % crush, "bad")
	crush_seen = crush
	if metrics.complete and not report_auto_shown:
		report_auto_shown = true
		show_report()
		if hud != null:
			var s: Dictionary = metrics.summary()
			hud.show_toast("Evacuation complete: %d / %d escaped in %s" % [int(s.escaped), int(s.agents), EvacMetrics.clock(float(s.elapsed_s))], "good")


func online() -> bool:
	if main == null or not main.is_inside_tree():
		return false
	var peer = main.multiplayer.multiplayer_peer
	return peer != null and not peer is OfflineMultiplayerPeer and peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED


func play_pause() -> void:
	if running() and replay.is_scrubbing():
		go_live()
		return
	if running():
		toggle_pause()
		return
	if online() and main.has_method("run_sim_pressed"):
		main.run_sim_pressed()
		if hud != null:
			hud.show_toast("Starting the simulation on the server", "good")
		return
	if hud != null:
		hud.show_toast("Connect to a simulation server to run", "warn")


func set_speed_value(value: float) -> void:
	if not running():
		if hud != null:
			hud.show_toast("Start the simulation first", "warn")
		return
	var idx := SPEEDS.find(value)
	if idx < 0:
		var best := 0
		for i in SPEEDS.size():
			if absf(float(SPEEDS[i]) - value) < absf(float(SPEEDS[best]) - value):
				best = i
		idx = best
	speed_index = idx
	var s: float = SPEEDS[speed_index]
	command("speed", {"value": s})
	if hud != null:
		hud.set_sim_state(true, bool(stats.get("paused", false)), s)
		hud.show_toast("Simulation speed x%s" % str(s))


func current_speed() -> float:
	return float(SPEEDS[clampi(speed_index, 0, SPEEDS.size() - 1)])


func camera_mode() -> String:
	if main == null or main.cam == null:
		return "orbit"
	var cam = main.cam
	if cam.first_person:
		return "fp"
	if cam.top_down:
		return "top"
	if (cam.following and is_instance_valid(cam.target)) or (cam.is_flying() and cam.fly_node != null):
		return "follow"
	return "orbit"


func set_camera_mode(mode: String) -> void:
	if main == null or main.cam == null:
		return
	var cam = main.cam
	match mode:
		"fp":
			if fp_slot < 0:
				enter_first_person()
		"top":
			exit_first_person()
			cam.cancel_fly()
			cam.following = false
			cam.top_down = true
			if hud != null:
				hud.show_toast("Top-down plan view")
		"follow":
			exit_first_person()
			cam.top_down = false
			if not running():
				if hud != null:
					hud.show_toast("Start the simulation first", "warn")
			elif not is_slot_active(selected_slot) and active_slots().is_empty():
				if hud != null:
					hud.show_toast("No active agent to follow", "warn")
			else:
				if not is_slot_active(selected_slot):
					selected_slot = int(active_slots()[0])
				select_slot(selected_slot)
				cam.fly_to_follow(puppets[selected_slot].body)
				if hud != null:
					hud.show_toast("Following agent %d" % (selected_slot + 1))
		_:
			exit_first_person()
			cam.cancel_fly()
			cam.top_down = false
			cam.following = false
			if hud != null:
				hud.show_toast("Orbit camera")
	sync_camera_mode()


func sync_camera_mode() -> void:
	var mode := camera_mode()
	if mode != last_cam_mode:
		last_cam_mode = mode
		if hud != null:
			hud.set_camera_mode(mode)


func view_floor(index: int) -> void:
	if controls == null or get_floor_count() <= 0:
		return
	controls.goto_floor(clampi(index, 0, get_floor_count() - 1))


func frame_building() -> void:
	if main == null or main.cam == null or main.levels.is_empty():
		return
	exit_first_person()
	main.cam.frame_area(main.building_area(), float(main.levels[0]), float(main.levels[-1]) + 3.0)
	if hud != null:
		hud.show_toast("Framing the whole building")
	sync_camera_mode()


func fly_to_agent_at(screen: Vector2) -> bool:
	if not running() or main == null or main.cam == null or fp_slot >= 0:
		return false
	var slot := pick_puppet_at(screen, ControlsScript.SELECT_PICK_RADIUS)
	if slot < 0:
		return false
	select_slot(slot)
	main.cam.fly_to_follow(puppets[slot].body)
	if hud != null:
		hud.show_toast("Flying to agent %d" % (slot + 1))
	sync_camera_mode()
	return true


func toggle_heatmap() -> void:
	set_heatmap(not heatmap_enabled)
	if hud != null:
		hud.show_toast("Density heatmap %s" % ("on" if heatmap_enabled else "off"))


func set_heatmap(on: bool) -> void:
	heatmap_enabled = on
	if overlays != null:
		if on and overlays.levels.is_empty():
			configure_overlays()
		overlays.set_heat_enabled(on)
	if hud != null:
		hud.set_toggle_state("heatmap", on)


func toggle_trails() -> void:
	set_trails(not trails_enabled)
	if hud != null:
		hud.show_toast("Path trails %s" % ("on" if trails_enabled else "off"))


func toggle_route() -> void:
	toggle_trails()


func set_trails(on: bool) -> void:
	trails_enabled = on
	if overlays != null:
		overlays.set_trails_enabled(on)
		overlays.rebuild_trails(shown_floors(), selected_slot)
	if hud != null:
		hud.set_toggle_state("trails", on)


func toggle_ceilings() -> void:
	if main == null or main.ceilings.is_empty():
		return
	var on: bool = not main.ceilings[0].visible
	for c in main.ceilings:
		c.visible = on
	last_ceilings = on
	if hud != null:
		hud.set_toggle_state("ceilings", on)
		hud.show_toast("Ceilings %s" % ("shown" if on else "hidden"))


func toggle_agent_placement() -> void:
	if controls == null:
		return
	if not controls.placing and not can_place_agent():
		return
	controls.set_placing(not controls.placing)


func on_escape() -> void:
	if hud == null:
		return
	if hud.report_visible():
		hud.hide_summary()
	elif hud.help_panel.visible:
		hud.toggle_help()
	elif hud.spawn_popup.visible:
		hud.spawn_popup.visible = false
		hud.layout_panels()


func report_summary() -> Dictionary:
	return metrics.summary()


func show_report() -> void:
	if hud == null:
		return
	var s := report_summary()
	hud.show_report(s, baseline, EvacMetrics.delta(s, baseline) if not baseline.is_empty() else {})


func toggle_report() -> void:
	if hud == null:
		return
	if hud.report_visible():
		hud.hide_summary()
	else:
		show_report()


func save_baseline() -> void:
	baseline = report_summary().duplicate(true)
	if hud != null:
		hud.show_toast("Baseline saved: %.1f%% escaped in %s" % [float(baseline.escape_rate_pct), EvacMetrics.clock(float(baseline.elapsed_s))], "good")
	show_report()


func clear_baseline() -> void:
	baseline = {}
	if hud != null:
		hud.show_toast("Baseline cleared")
		if hud.report_visible():
			show_report()


func spawn_floor_indices() -> Array:
	var out := []
	for f in layout.get("floors", []):
		if f is Dictionary:
			out.append(int(f.get("index", out.size())))
	if out.is_empty():
		for i in get_floor_count():
			out.append(i)
	return out


func split_evenly(total: int, floors: Array) -> Dictionary:
	var counts := {}
	if floors.is_empty():
		return counts
	var base := total / floors.size()
	var extra := total % floors.size()
	for i in floors.size():
		counts[floors[i]] = base + (1 if i < extra else 0)
	return counts


func spawn_total(total: int) -> void:
	var n := clampi(total, 1, 64)
	if running():
		command("spawn_per_floor", {"counts": split_evenly(n, spawn_floor_indices()), "replace": true})
		if hud != null:
			hud.show_toast("Spawning %d agents across %d floors" % [n, spawn_floor_indices().size()])
		return
	if online() and main.has_method("run_sim_pressed"):
		if "sim_agents" in main:
			main.sim_agents.value = n
		main.run_sim_pressed()
		return
	if hud != null:
		hud.show_toast("Start the simulation first", "warn")


func process_overlays(delta: float, limit: int) -> void:
	if overlays == null:
		return
	overlays.set_floor_limit(limit)
	crush_alert_left = maxf(crush_alert_left - delta, 0.0)
	if not running():
		return
	var alive := {}
	var scrubbing: bool = replay.is_scrubbing()
	for slot in puppets:
		var p = puppets[slot]
		var flags := int(p.record[SimWire.I_FLAGS])
		if flags & (SimWire.FLAG_RETIRED | SimWire.FLAG_DORMANT) != 0:
			continue
		alive[slot] = true
		if scrubbing:
			continue
		var feet: Vector3 = p.body.position - Vector3(0.0, AgentScript.HALF_HEIGHT, 0.0)
		overlays.record_trail(slot, feet, int(p.record[SimWire.I_FLOOR]), WorldScript.AGENT_COLORS[slot % WorldScript.AGENT_COLORS.size()])
	density_left -= delta
	if density_left <= 0.0:
		density_left = DENSITY_SECONDS
		overlays.forget_missing(alive)
		var samples := density_samples()
		overlays.update_density(samples, DENSITY_SECONDS)
		if optimizer != null and is_instance_valid(optimizer):
			optimizer.ingest_density(samples, DENSITY_SECONDS)
	trail_left -= delta
	if trails_enabled and trail_left <= 0.0:
		trail_left = TRAIL_SECONDS
		overlays.rebuild_trails(limit, selected_slot)


func density_samples() -> Array:
	var out := []
	for slot in puppets:
		var r: PackedFloat32Array = puppets[slot].record
		if int(r[SimWire.I_FLAGS]) & (SimWire.FLAG_RETIRED | SimWire.FLAG_DORMANT) != 0:
			continue
		out.append([Vector2(r[SimWire.I_X], r[SimWire.I_Z]), int(r[SimWire.I_FLOOR])])
	return out


func process_ui(delta: float) -> void:
	if hud == null:
		return
	ui_left -= delta
	if ui_left > 0.0:
		return
	ui_left = UI_SECONDS
	sync_camera_mode()
	if main != null and not main.ceilings.is_empty() and main.ceilings[0].visible != last_ceilings:
		last_ceilings = main.ceilings[0].visible
		hud.set_toggle_state("ceilings", last_ceilings)
	hud.set_kpis(kpi_snapshot())
	hud.set_agent_card(agent_card_data())


func process_minimap(delta: float) -> void:
	if not minimap_enabled or hud == null:
		return
	minimap_left -= delta
	if minimap_left > 0.0:
		return
	minimap_left = MINIMAP_SECONDS
	update_minimap()


func kpi_snapshot() -> Dictionary:
	var s: Dictionary = metrics.summary()
	var active := 0
	var fallen := 0
	var per_floor := {}
	for slot in puppets:
		var r: PackedFloat32Array = puppets[slot].record
		var flags := int(r[SimWire.I_FLAGS])
		if flags & (SimWire.FLAG_RETIRED | SimWire.FLAG_DORMANT) != 0:
			continue
		active += 1
		var fi := int(r[SimWire.I_FLOOR])
		per_floor[fi] = int(per_floor.get(fi, 0)) + 1
		if flags & SimWire.FLAG_FALLEN:
			fallen += 1
	var live := running()
	var paused := bool(stats.get("paused", false))
	var complete := bool(s.complete)
	var pinned := int(stats.get("pinned_agents", 0)) if live else 0
	var dens: float = overlays.max_density if overlays != null else 0.0
	var hot: int = overlays.max_density_floor if overlays != null else -1
	var alert := "normal"
	var alert_text := "Flow normal · peak %.1f p/m²" % dens
	if live and (pinned > 0 or crush_alert_left > 0.0 or dens >= EvacOverlays.DENSITY_CRIT):
		alert = "crush"
		if pinned > 0:
			alert_text = "Crush alert · %d pinned" % pinned
		elif crush_alert_left > 0.0:
			alert_text = "Crush incident · %d total" % crush_seen
		else:
			alert_text = "Critical density %.1f p/m² · F%d" % [dens, hot + 1]
	elif live and dens >= EvacOverlays.DENSITY_WARN:
		alert = "congested"
		alert_text = "Bottleneck · %.1f p/m² on F%d" % [dens, hot + 1]
	var scrubbing: bool = replay.is_scrubbing()
	var elapsed := float(s.elapsed_s) if (live or complete) else 0.0
	if scrubbing:
		elapsed = float(stats.get("t", elapsed))
		paused = true
	var limit := float(stats.get("time_limit_s", 0.0))
	var remaining := float(stats.get("time_remaining_s", 0.0))
	var expired := bool(stats.get("time_expired", false))
	var frac := remaining / maxf(limit, 0.1)
	var stalled := float(s.stalled_s) if live and active > 0 else 0.0
	var level := "normal"
	if live and not complete:
		if expired or (limit > 0.0 and frac < 0.15) or stalled >= STALL_CRIT or elapsed >= ELAPSED_CRIT:
			level = "critical"
		elif (limit > 0.0 and frac < 0.35) or stalled >= STALL_WARN or elapsed >= ELAPSED_WARN:
			level = "warning"
	var run_state := "idle"
	if complete:
		run_state = "complete"
	elif live:
		run_state = "paused" if paused else "running"
	var escaped_now := maxi(int(s.escaped), int(stats.get("evacuated", 0)) if live else 0)
	var total_now := maxi(int(s.agents), puppets.size())
	if scrubbing:
		escaped_now = int(stats.get("evacuated", 0))
		total_now = maxi(int(stats.get("agents", 0)), puppets.size())
		run_state = "paused"
	return {
		"state": run_state, "running": live, "paused": paused, "speed": current_speed(), "replay": scrubbing,
		"elapsed": elapsed, "escaped": escaped_now,
		"total": total_now, "active": active, "fallen": fallen, "pinned": pinned,
		"casualties": int(stats.get("casualties", 0)) if live else 0, "per_floor": per_floor, "floor_count": get_floor_count(),
		"alert": alert, "alert_text": alert_text, "density": dens, "hot_floor": hot, "timer_level": level, "stalled": stalled,
	}


func agent_state_name(flags: int, pinned: bool, state_idx: int) -> String:
	if flags & SimWire.FLAG_EVACUATED:
		return "escaped"
	if flags & SimWire.FLAG_FALLEN:
		return "pinned" if pinned else "stumbled"
	if flags & SimWire.FLAG_EXHAUSTED:
		return "exhausted"
	if flags & SimWire.FLAG_SPRINTING:
		return "sprinting"
	if state_idx == SimWire.STATE_IDLE:
		return "idle"
	return "walking"


func attention_breakdown(slot: int) -> Array:
	var a = stats.get("attention", {})
	if not a is Dictionary or int(a.get("slot", -1)) != slot:
		return []
	var sums := {}
	var total := 0.0
	for l in a.get("links", []):
		if not l is Array or l.size() < 5:
			continue
		var k := clampi(int(l[4]), 0, ATTENTION_KINDS.size() - 1)
		var w := maxf(float(l[3]), 0.0)
		sums[k] = float(sums.get(k, 0.0)) + w
		total += w
	if total <= 0.0:
		return []
	var rows := []
	for k in sums:
		rows.append([ATTENTION_KINDS[k], 100.0 * float(sums[k]) / total])
	rows.sort_custom(func(x, y): return x[1] > y[1])
	return rows.slice(0, 4)


func agent_card_data() -> Dictionary:
	if not running() or not puppets.has(selected_slot):
		return {}
	var r: PackedFloat32Array = puppets[selected_slot].record
	var flags := int(r[SimWire.I_FLAGS])
	if flags & SimWire.FLAG_DORMANT:
		return {}
	var insp = stats.get("inspect", {})
	var mine: bool = insp is Dictionary and int(insp.get("slot", -1)) == selected_slot
	var pinned: bool = mine and bool(insp.get("pinned", false))
	return {
		"slot": selected_slot,
		"profile": str(insp.get("profile", "")) if mine else "",
		"stamina": float(r[SimWire.I_STAMINA]),
		"adrenaline": float(insp.get("adrenaline", -1.0)) if mine else -1.0,
		"state": agent_state_name(flags, pinned, int(r[SimWire.I_STATE])),
		"speed": float(r[SimWire.I_SPEED]),
		"floor": int(r[SimWire.I_FLOOR]),
		"attention": attention_breakdown(selected_slot),
	}


func make_breach_highlight() -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = "BreachHover"
	var box := BoxMesh.new()
	box.size = Vector3.ONE
	mi.mesh = box
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = BREACH_HOVER_COLOR
	mat.no_depth_test = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visible = false
	return mi


func set_breach_mode(on: bool) -> void:
	var want := on and slab_loader != null and main != null and main.cam != null
	if on and not want and hud != null:
		hud.show_toast("Load a building first", "warn")
	if want == breach_mode:
		if hud != null:
			hud.set_toggle_state("breach", breach_mode)
		return
	breach_mode = want
	if breach_mode:
		exit_first_person()
		cancel_prop_placement(false)
		select_object("")
		if controls != null and controls.placing:
			controls.set_placing(false)
	set_breach_hover(-1)
	if hud != null:
		hud.set_toggle_state("breach", breach_mode)
		if breach_mode:
			hud.set_hint("Breach Wall on floor %d:  hover a wall  |  LMB breach  |  RMB / Esc / B exit" % (shown_floor_index() + 1))
			hud.show_toast("Breach mode: click a wall segment on floor %d" % (shown_floor_index() + 1), "warn")
		else:
			hud.set_hint("")


func handle_breach_input(event: InputEvent) -> bool:
	if event is InputEventMouseMotion:
		update_breach_hover(event.position)
		return false
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT:
			breach_wall_at(event.position)
			return true
		if event.button_index == MOUSE_BUTTON_RIGHT:
			set_breach_mode(false)
			return true
		return false
	if event is InputEventKey and event.pressed and not event.echo and not typing():
		if event.keycode == KEY_ESCAPE or event.keycode == KEY_B:
			set_breach_mode(false)
			return true
	return false


func pick_wall_at(screen: Vector2) -> int:
	if slab_loader == null or main == null or main.cam == null or not main.cam.is_inside_tree():
		return -1
	var fi := shown_floor_index()
	var fy := floor_height(fi)
	for h in BREACH_PICK_HEIGHTS:
		var p = ControlsScript.plane_point(main.cam, screen, fy + float(h))
		if p == null:
			continue
		var id: int = slab_loader.find_wall_segment_near(p, fi, BREACH_PICK_RADIUS)
		if id >= 0:
			return id
	return -1


func update_breach_hover(screen: Vector2) -> int:
	var id := pick_wall_at(screen) if breach_mode else -1
	set_breach_hover(id)
	return id


func set_breach_hover(id: int) -> void:
	breach_hover = id
	if breach_highlight == null:
		return
	if id < 0 or slab_loader == null:
		breach_highlight.visible = false
		return
	var seg: Dictionary = slab_loader.get_wall_segment(id)
	if seg.is_empty():
		breach_highlight.visible = false
		return
	var p0: Vector2 = seg.p0
	var p1: Vector2 = seg.p1
	var mid := (p0 + p1) * 0.5
	var u := (p1 - p0).normalized()
	var h := float(seg.height)
	breach_highlight.scale = Vector3(p0.distance_to(p1) + 0.04, h + 0.04, float(seg.thickness) + 0.08)
	breach_highlight.position = Vector3(mid.x, float(seg.y0) + h * 0.5, mid.y)
	breach_highlight.rotation = Vector3(0.0, atan2(-u.y, u.x), 0.0)
	var mat: StandardMaterial3D = breach_highlight.material_override
	mat.albedo_color = Color(0.6, 0.6, 0.6, 0.3) if slab_loader.is_wall_breached(id) else BREACH_HOVER_COLOR
	breach_highlight.visible = true
	if hud != null and breach_mode:
		hud.set_hint("Wall segment %d · floor %d · %s · %.1f m  |  LMB breach  |  RMB / Esc exit" % [id, int(seg.floor) + 1,
			"interior" if bool(seg.is_interior) else "exterior", p0.distance_to(p1)])


func breach_wall_at(screen: Vector2) -> int:
	var id := pick_wall_at(screen)
	if id < 0:
		if hud != null:
			hud.show_toast("No wall segment under the cursor on floor %d" % (shown_floor_index() + 1), "warn")
		return -1
	return id if breach_wall(id) else -1


func breach_wall(id: int) -> bool:
	if slab_loader == null:
		return false
	if slab_loader.is_wall_breached(id):
		if hud != null:
			hud.show_toast("Wall segment %d is already breached" % id, "warn")
		return false
	if not slab_loader.breach_wall_segment(id):
		return false
	var seg: Dictionary = slab_loader.get_wall_segment(id)
	refresh_wall_ui()
	if breach_hover == id:
		set_breach_hover(id)
	if running():
		command("breach_wall", {"id": id})
	if hud != null:
		hud.show_toast("Breached wall %d on floor %d: agents can route through the gap" % [id, int(seg.get("floor", 0)) + 1], "bad")
	return true


func restore_walls() -> int:
	var n := 0
	if slab_loader != null:
		n = slab_loader.breach_primaries().size()
		slab_loader.restore_all_walls()
	set_breach_hover(-1)
	refresh_wall_ui()
	if running():
		command("restore_walls")
	if hud != null:
		hud.show_toast("Restored %d breached wall segment%s" % [n, "" if n == 1 else "s"] if n > 0 else "No breached walls to restore", "good" if n > 0 else "info")
	return n


func breached_walls() -> Array:
	return slab_loader.breached_wall_ids() if slab_loader != null else []


func refresh_wall_ui() -> void:
	minimap_wall_key = ""
	if hud != null:
		hud.set_breach_count(slab_loader.breach_primaries().size() if slab_loader != null else 0)


func push_run_state() -> void:
	if slab_loader != null and not slab_loader.breached_wall_ids().is_empty():
		command("set_breached_walls", {"ids": slab_loader.breached_wall_ids()})
	if not pending_scenario.is_empty():
		var pend := pending_scenario
		pending_scenario = {}
		send_scenario_state(pend)


func reset_replay() -> void:
	replay.clear()
	scrub_paused_sim = false
	if hud != null:
		hud.set_timeline(0, -1, 0.0, 0.0, true)


func sync_timeline() -> void:
	if hud == null:
		return
	var n: int = replay.get_frame_count()
	var live: bool = not replay.is_scrubbing()
	var idx: int = n - 1 if live else replay.get_scrub_index()
	var cur: float = replay.last_time() if live else replay.frame_time(idx)
	hud.set_timeline(n, idx, cur, replay.last_time(), live)


func enter_scrub() -> void:
	if replay.is_scrubbing():
		return
	replay.set_scrub_mode(true)
	if running() and not bool(live_stats.get("paused", false)):
		command("pause")
		scrub_paused_sim = true
	if hud != null:
		hud.show_toast("Replay: live playback paused, drag or step the timeline")


func present_recorded(frame: Dictionary) -> void:
	if frame.is_empty():
		return
	var st: Dictionary = frame.get("stats", {}).duplicate(true)
	st["attention"] = frame.get("attention", {})
	st["fire_cells"] = frame.get("fire_cells", [])
	present_frame(st, frame.get("agents", PackedFloat32Array()))
	if hud != null:
		hud.set_kpis(kpi_snapshot())
		hud.set_agent_card(agent_card_data())
	minimap_left = 0.0


func scrub_to(index: int) -> Dictionary:
	if replay.get_frame_count() == 0:
		return {}
	enter_scrub()
	var frame: Dictionary = replay.scrub_to(index)
	present_recorded(frame)
	sync_timeline()
	return frame


func step_timeline(delta: int) -> Dictionary:
	if replay.get_frame_count() == 0:
		return {}
	if not replay.is_scrubbing() and delta > 0:
		sync_timeline()
		return {}
	enter_scrub()
	var frame: Dictionary = replay.step(delta)
	present_recorded(frame)
	sync_timeline()
	return frame


func go_live(notify := true) -> void:
	if not replay.is_scrubbing():
		sync_timeline()
		return
	replay.set_scrub_mode(false)
	if not live_stats.is_empty():
		present_frame(live_stats, live_agents)
	if scrub_paused_sim and running():
		command("resume")
	scrub_paused_sim = false
	sync_timeline()
	if hud != null:
		hud.set_kpis(kpi_snapshot())
		hud.set_agent_card(agent_card_data())
		if notify:
			hud.show_toast("Back to live simulation", "good")


func set_minimap(on: bool) -> void:
	minimap_enabled = on
	minimap_left = 0.0
	minimap_wall_key = ""
	if hud != null:
		hud.set_toggle_state("minimap", on)
		if on:
			if main != null and not main.levels.is_empty():
				hud.minimap.set_area(main.building_area())
			update_minimap()


func minimap_exits(fi: int) -> Array:
	var out := []
	var all_exits: Array = layout.get("all_exits", [])
	var blocked: Array = layout.get("blocked_exits", [])
	if not all_exits.is_empty():
		if fi == int(layout.get("ground", 0)):
			for i in all_exits.size():
				var e: Vector3 = all_exits[i]
				out.append({"pos": Vector2(e.x, e.z), "blocked": i in blocked})
		return out
	for f in layout.get("floors", []):
		if f is Dictionary and int(f.get("index", -1)) == fi:
			for e in f.get("exits", []):
				out.append({"pos": Vector2(e.x, e.z), "blocked": false})
	return out


func minimap_data(fi: int) -> Dictionary:
	var key := "%d|%s" % [fi, str(breached_walls())]
	if key != minimap_wall_key:
		minimap_wall_key = key
		minimap_walls = slab_loader.get_wall_segments(fi) if slab_loader != null else []
	var fire := []
	var cells = stats.get("fire_cells", [])
	if cells is Array:
		for c in cells:
			if c is Array and c.size() >= 6 and int(c[0]) == fi:
				fire.append({"pos": Vector2(float(c[1]), float(c[3])), "fire": float(c[4]), "smoke": float(c[5])})
	var dots := []
	for slot in puppets:
		var r: PackedFloat32Array = puppets[slot].record
		var flags := int(r[SimWire.I_FLAGS])
		if flags & (SimWire.FLAG_RETIRED | SimWire.FLAG_DORMANT) != 0 or int(r[SimWire.I_FLOOR]) != fi:
			continue
		dots.append({"slot": slot, "pos": Vector2(r[SimWire.I_X], r[SimWire.I_Z]), "color": state_color(flags), "selected": slot == selected_slot})
	return {"floor": fi, "walls": minimap_walls, "exits": minimap_exits(fi), "fire": fire, "agents": dots}


func update_minimap() -> Dictionary:
	if hud == null:
		return {}
	var fi := shown_floor_index()
	var d := minimap_data(fi)
	hud.minimap.set_floor_data(fi, "F%d" % (fi + 1), d.walls, d.exits, d.fire, d.agents, selected_slot)
	hud.set_minimap_title("BLUEPRINT · F%d%s" % [fi + 1, "  ·  REPLAY" if replay.is_scrubbing() else ""])
	return d


func jump_camera_to(world: Vector2) -> void:
	if main == null or main.cam == null:
		return
	exit_first_person()
	var cam = main.cam
	var fi := shown_floor_index()
	cam.fly_to_view(Vector3(world.x, floor_height(fi), world.y), cam.yaw, JUMP_PITCH, clampf(cam.distance, JUMP_MIN_DISTANCE, JUMP_MAX_DISTANCE))
	sync_camera_mode()
	if hud != null:
		hud.show_toast("Camera to (%.1f, %.1f) on floor %d" % [world.x, world.y, fi + 1])


func studio_environments() -> Array:
	var out := []
	if lights != null and lights.env_node != null and lights.env_node.environment != null:
		out.append(lights.env_node.environment)
	if main != null:
		for n in main.find_children("*", "WorldEnvironment", true, false):
			if n.environment != null and not n.environment in out:
				out.append(n.environment)
	return out


func set_studio_background(light: bool) -> void:
	studio_light = light
	var bg := STUDIO_LIGHT if light else STUDIO_DARK
	if not theme_saved.is_empty():
		for row in theme_saved.get("envs", []):
			row[1]["background_mode"] = Environment.BG_COLOR
			row[1]["background_color"] = bg
			row[1]["ambient_light_color"] = STUDIO_LIGHT_AMBIENT if light else STUDIO_DARK_AMBIENT
		theme_saved["clear"] = bg
		if hud != null:
			hud.set_toggle_state("studio", light)
			hud.show_toast("Studio backdrop saved for after the Backrooms: %s" % ("Clean Light" if light else "Dark Slate"))
		return
	for env in studio_environments():
		env.background_mode = Environment.BG_COLOR
		env.background_color = bg
		env.ambient_light_color = STUDIO_LIGHT_AMBIENT if light else STUDIO_DARK_AMBIENT
	RenderingServer.set_default_clear_color(bg)
	if hud != null:
		hud.set_toggle_state("studio", light)
		hud.show_toast("Studio backdrop: %s" % ("Clean Light" if light else "Dark Slate"))


static func experiment_root() -> String:
	return ProjectSettings.globalize_path("res://").path_join("../..").simplify_path()


func scenario_dir() -> String:
	return scenario_dir_override if scenario_dir_override != "" else experiment_root().path_join("scenarios")


func export_dir() -> String:
	return export_dir_override if export_dir_override != "" else experiment_root().path_join("exports")


static func clean_scenario_name(raw: String) -> String:
	var out := ""
	for ch in raw.strip_edges():
		var code := ch.unicode_at(0)
		var ok := (code >= 48 and code <= 57) or (code >= 65 and code <= 90) or (code >= 97 and code <= 122) or ch == "_" or ch == "-"
		out += ch if ok else "_"
	out = out.left(64)
	return out if out.replace("_", "") != "" else DEFAULT_SCENARIO


func scenario_path(scenario: String) -> String:
	return scenario_dir().path_join(clean_scenario_name(scenario) + ".json")


static func vec3_list(v: Vector3) -> Array:
	return [snappedf(v.x, 0.0001), snappedf(v.y, 0.0001), snappedf(v.z, 0.0001)]


static func list_vec3(a, fallback := Vector3.ZERO) -> Vector3:
	if a is Array and a.size() >= 3:
		return Vector3(float(a[0]), float(a[1]), float(a[2]))
	return fallback


static func list_vec2(a, fallback := Vector2.ZERO) -> Vector2:
	if a is Array and a.size() >= 2:
		return Vector2(float(a[0]), float(a[1]))
	return fallback


func current_time_limit() -> float:
	if running() and live_stats.has("time_limit_s"):
		return float(live_stats.get("time_limit_s", time_limit_s))
	return time_limit_s


func fire_source_list() -> Array:
	var out := []
	var cells = live_stats.get("fire_cells", stats.get("fire_cells", []))
	var hot := []
	if cells is Array:
		for c in cells:
			if c is Array and c.size() >= 5 and float(c[4]) > 0.3:
				hot.append(c)
	hot.sort_custom(func(a, b): return float(a[4]) > float(b[4]))
	for c in hot:
		var p := Vector2(float(c[1]), float(c[3]))
		var fi := int(c[0])
		var far := true
		for src in out:
			if int(src.floor) == fi and list_vec2(src.pos).distance_to(p) < FIRE_SOURCE_GAP:
				far = false
				break
		if far:
			out.append({"floor": fi, "pos": [snappedf(p.x, 0.01), snappedf(p.y, 0.01)]})
		if out.size() >= MAX_FIRE_SOURCES:
			break
	if out.is_empty():
		for src in fire_sources:
			out.append(src.duplicate(true))
	return out


func scenario_snapshot(scenario: String) -> Dictionary:
	var props := []
	var ids := private.keys()
	ids.sort_custom(func(a, b): return int(str(a).trim_prefix("p")) < int(str(b).trim_prefix("p")))
	for id in ids:
		var o: Dictionary = private[id]
		var dir: Vector2 = o.get("dir", Vector2.ZERO)
		props.append({"kind": str(o.get("kind", "box")), "size": vec3_list(o.size), "pos": vec3_list(o.pos),
			"rot": snappedf(float(o.rot), 0.0001), "dir": [snappedf(dir.x, 0.0001), snappedf(dir.y, 0.0001)], "floor": int(o.get("floor", 0))})
		var pc = object_color(o)
		if pc is Color:
			props[-1]["color"] = color_list(pc)
	return {
		"version": SCENARIO_VERSION,
		"name": clean_scenario_name(scenario),
		"building": str(layout.get("building", "")),
		"saved_at": Time.get_datetime_string_from_system(false, true),
		"props": props,
		"blocked_exits": layout.get("blocked_exits", []).duplicate(),
		"time_limit_s": current_time_limit(),
		"fire_sources": fire_source_list(),
		"breached_walls": slab_loader.breach_primaries() if slab_loader != null else [],
		"theme": building_theme,
	}


func save_scenario(scenario: String) -> String:
	var path := scenario_path(scenario)
	var dir := path.get_base_dir()
	if DirAccess.make_dir_recursive_absolute(dir) != OK and not DirAccess.dir_exists_absolute(dir):
		if hud != null:
			hud.show_toast("Cannot create %s" % dir, "bad")
		return ""
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		if hud != null:
			hud.show_toast("Cannot write %s" % path, "bad")
		return ""
	var snap := scenario_snapshot(scenario)
	file.store_string(JSON.stringify(snap, "\t") + "\n")
	file.close()
	last_scenario_path = path
	if hud != null:
		hud.show_toast("Scenario saved: %s (%d props, %d walls)" % [path, snap.props.size(), snap.breached_walls.size()], "good")
	return path


func load_scenario(scenario: String) -> bool:
	var path := scenario_path(scenario)
	if not FileAccess.file_exists(path):
		if hud != null:
			hud.show_toast("No scenario at %s" % path, "warn")
		return false
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not parsed is Dictionary:
		if hud != null:
			hud.show_toast("Scenario file is broken: %s" % path, "bad")
		return false
	apply_scenario(parsed)
	last_scenario_path = path
	if hud != null:
		hud.show_toast("Scenario loaded: %s" % path, "good")
	return true


func apply_scenario(d: Dictionary) -> void:
	set_breach_mode(false)
	var scenario_theme: String = BuildingLoader.clean_theme(d.get("theme", "default"))
	request_local_theme(scenario_theme)
	if running():
		command("set_theme", {"name": scenario_theme})
	clear_private()
	for raw in d.get("props", []):
		if not raw is Dictionary:
			continue
		var kind := str(raw.get("kind", "box"))
		var size := list_vec3(raw.get("size"), PROP_SPECS.get(kind, Vector3.ONE))
		var pos := list_vec3(raw.get("pos"))
		var rot := float(raw.get("rot", 0.0))
		var dir := list_vec2(raw.get("dir"))
		var fi := int(raw.get("floor", -1))
		var pid := ""
		if PROP_SPECS.has(kind):
			pid = add_private_prop(kind, pos, rot, dir, fi)
		else:
			pid = register_private(kind if kind in ["custom_glb", "box"] else "box", size, pos, rot, dir, build_prop_node("box", size), fi)
		var lc = list_color(raw.get("color", null))
		if lc is Color and pid != "":
			set_object_color(pid, lc)
	if slab_loader != null:
		slab_loader.restore_all_walls()
		for v in d.get("breached_walls", []):
			slab_loader.breach_wall_segment(int(v))
	refresh_wall_ui()
	time_limit_s = maxf(float(d.get("time_limit_s", 0.0)), 0.0)
	fire_sources = []
	for src in d.get("fire_sources", []):
		if src is Dictionary:
			var fp := list_vec2(src.get("pos"))
			fire_sources.append({"floor": int(src.get("floor", 0)), "pos": [snappedf(fp.x, 0.01), snappedf(fp.y, 0.01)]})
	var blocked := []
	for v in d.get("blocked_exits", []):
		blocked.append(int(v))
	var st := {"blocked_exits": blocked, "time_limit_s": time_limit_s, "fire_sources": fire_sources.duplicate(true)}
	if running():
		send_scenario_state(st)
		if slab_loader != null:
			command("set_breached_walls", {"ids": slab_loader.breached_wall_ids()})
	else:
		pending_scenario = st
		layout["blocked_exits"] = blocked


func send_scenario_state(st: Dictionary) -> void:
	command("set_blocked_exits", {"indices": st.get("blocked_exits", [])})
	command("set_time_limit", {"value": float(st.get("time_limit_s", 0.0))})
	command("clear_fire")
	for src in st.get("fire_sources", []):
		command("ignite_fire", {"floor": int(src.get("floor", 0)), "at": list_vec2(src.get("pos"))})


func export_report() -> Dictionary:
	var s := report_summary()
	var d := EvacMetrics.delta(s, baseline) if not baseline.is_empty() else {}
	var meta := {"building": str(layout.get("building", "")), "sim_id": sim_id, "breached_walls": breached_walls().size(),
		"props": private.size(), "time_limit_s": current_time_limit()}
	var res: Dictionary = EvacMetrics.export_report(export_dir(), s, baseline, d, meta)
	last_export = res
	if hud != null:
		if bool(res.get("ok", false)):
			hud.show_toast("Report exported: %s (+ .md)" % str(res.csv), "good")
		else:
			hud.show_toast("Export failed: %s" % str(res.get("error", "unknown error")), "bad")
	return res


func on_studio_action(id: StringName, args: Dictionary) -> void:
	match id:
		&"opt_exits", &"opt_bottlenecks", &"opt_safety":
			run_optimizer(id)
		&"opt_apply_candidate":
			if ensure_optimizer():
				report_edit(optimizer.apply_candidate(int(args.get("rank", 1))))
		&"opt_test_fix":
			if ensure_optimizer():
				report_edit(optimizer.apply_fix(int(args.get("id", 0))))
		&"remove_prop":
			if ensure_optimizer():
				optimizer.sync_props()
				report_edit(optimizer.remove_prop(str(args.get("id", ""))))
		&"edit_undo":
			if optimizer != null and optimizer.undo():
				toast_opt("Undid optimizer edit · %d left" % optimizer.edit_count(), "info")
			else:
				toast_opt("Nothing to undo", "warn")
		&"opt_revert":
			var n: int = optimizer.revert_all() if optimizer != null else 0
			toast_opt("Reverted %d optimizer edit(s): back to baseline" % n, "good")
		&"opt_clear":
			if optimizer != null:
				optimizer.clear_results()
			push_insights()
			toast_opt("Optimization pins cleared", "info")
		&"opt_report":
			if hud != null:
				hud.open_report_card(report_card_bbcode())
		&"opt_export":
			if ensure_optimizer():
				var fmt := str(args.get("format", "md"))
				var path: String = optimizer.export_report(export_dir().path_join("optimizer_report.%s" % ("csv" if fmt == "csv" else "md")), fmt)
				toast_opt("Optimizer report: %s" % path if path != "" else "Optimizer report export failed", "good" if path != "" else "bad")
		&"edit_reset_exits":
			if running():
				command("set_blocked_exits", {"indices": []})
			layout["blocked_exits"] = []
			build_markers()
			if hud != null:
				hud.set_exits(layout.get("all_exits", []).size(), [])
			toast_opt("All exits reopened", "good")
		&"focus_prop":
			var oid := str(args.get("id", ""))
			if private.has(oid):
				select_object(oid)
				var p: Vector3 = private[oid].pos
				jump_camera_to(Vector2(p.x, p.z))
		&"select_prop":
			select_object(str(args.get("id", "")))
		&"focus_point":
			var fp = args.get("pos", Vector3.ZERO)
			if fp is Vector3:
				jump_camera_to(Vector2(fp.x, fp.z))
		&"follow_agent":
			select_slot(int(args.get("slot", -1)))
			follow_selected_agent()
		&"select_agent":
			select_slot(int(args.get("slot", -1)))
		&"outliner_refresh":
			push_outliner()


func toast_opt(text: String, kind := "info") -> void:
	if hud != null:
		hud.show_toast(text, kind)
		hud.set_studio_status({"text": text})


func analysis_building() -> Dictionary:
	if main == null or not main.data is Dictionary or main.data.is_empty():
		return {}
	return main.data


func ensure_optimizer() -> bool:
	if optimizer != null and is_instance_valid(optimizer) and optimizer.ready_for_analysis():
		return true
	var data := analysis_building()
	if data.is_empty():
		toast_opt("Load a building first", "warn")
		return false
	var fresh = BuildingLoader.new()
	if fresh.parse(JSON.stringify(BuildingTransform.apply(data, 0.0, false))) != "":
		toast_opt("Optimizer could not parse the building", "bad")
		return false
	var grid = NavGridScript.new()
	grid.build(fresh, -1)
	if grid.floors.is_empty():
		toast_opt("Optimizer could not build a nav grid", "bad")
		return false
	if slab_loader != null:
		var ids: Array = slab_loader.breached_wall_ids()
		if not ids.is_empty():
			fresh.set_breached_walls(ids)
			grid.set_breached_walls(fresh.breached_wall_ids())
	var blocked: Array = layout.get("blocked_exits", [])
	if not blocked.is_empty():
		grid.apply_blocked_indices(blocked)
	if optimizer == null or not is_instance_valid(optimizer):
		optimizer = OptimizerScript.new()
		add_child(optimizer)
	optimizer.setup(grid, fresh, self, self, slab_loader)
	optimizer.occupants = maxf(float(puppets.size()), OptimizerScript.DEFAULT_OCCUPANTS)
	return true


func drop_optimizer() -> void:
	if optimizer != null and is_instance_valid(optimizer):
		optimizer.host = null
		optimizer.revert_all()
		optimizer.clear_pins()
		optimizer.queue_free()
	optimizer = null


func run_optimizer(kind: StringName) -> void:
	if not ensure_optimizer():
		return
	var items: Array = []
	match kind:
		&"opt_exits":
			items = optimizer.run_exit_optimizer(3)
		&"opt_bottlenecks":
			items = optimizer.run_bottleneck_audit()
		&"opt_safety":
			items = optimizer.run_safety_audit()
	push_insights()
	toast_opt(optimizer.last_status, "good" if not items.is_empty() else "info")
	if hud != null and hud.studio_active() and hud.chrome.workspace == StudioChromeScript.WS.CLEAN:
		hud.set_workspace(StudioChromeScript.WS.ANALYZE)


func report_edit(res: Dictionary) -> void:
	if bool(res.get("ok", false)):
		toast_opt(str(res.get("message", "Applied %s" % str(res.get("label", "edit")))), "good")
	else:
		toast_opt(str(res.get("reason", "Could not apply")), "warn")
	push_insights()


func push_insights() -> void:
	if hud != null and optimizer != null and is_instance_valid(optimizer):
		hud.set_insights(optimizer.insights())


func report_card_bbcode() -> String:
	if not ensure_optimizer():
		return "No building loaded."
	var ab: Dictionary = optimizer.get_ab_report()
	var lines := ["[b]A/B Report Card[/b]  (Baseline A vs current layout, %d optimizer edit(s))" % optimizer.edit_count(), ""]
	var names := {"mean_s": "Mean egress time (s)", "p95_s": "P95 egress time (s)", "worst_room_m": "Worst room distance (m)",
		"max_m": "Farthest occupant (m)", "t_clear_s": "Building clearance T-clear (s)", "unreach_w": "Unreachable occupants"}
	for key in names:
		var row: Array = ab.get(key, [0.0, 0.0, 0.0])
		var good: bool = float(row[2]) >= 0.0
		lines.append("%s:  %.1f → %.1f   [color=%s]%s%.1f%%[/color]" % [names[key], float(row[0]), float(row[1]), "#22c55e" if good else "#ef4444", "−" if good else "+", absf(float(row[2]))])
	if not baseline.is_empty():
		var s := report_summary()
		lines.append("")
		lines.append("Live run: %d / %d escaped, p90 %.1f s (baseline p90 %.1f s)" % [int(s.get("escaped", 0)), int(s.get("agents", 0)), float(s.get("p90_s", 0.0)), float(baseline.get("p90_s", 0.0))])
	return "\n".join(lines)


func optimizer_shares_nav() -> bool:
	return false


func optimizer_props() -> Array:
	var out := []
	for id in private:
		var o: Dictionary = private[id]
		out.append({"id": id, "kind": str(o.get("kind", "box")), "size": o.size, "pos": o.pos, "rot": float(o.rot)})
	return out


func optimizer_remove_prop(id: String) -> Dictionary:
	if not private.has(id):
		return {}
	var o: Dictionary = private[id]
	var saved := {"id": id, "kind": str(o.get("kind", "box")), "size": o.size, "pos": o.pos, "rot": float(o.rot), "dir": o.get("dir", Vector2.ZERO), "floor": int(o.get("floor", -1)), "color": object_color(o)}
	remove_private_box(id)
	return saved


func optimizer_restore_prop(saved: Dictionary) -> String:
	var kind := str(saved.get("kind", "box"))
	var node := build_prop_node(kind, saved.size)
	var rid := register_private(kind, saved.size, saved.pos, float(saved.rot), saved.get("dir", Vector2.ZERO), node, int(saved.get("floor", -1)))
	if saved.get("color", null) is Color:
		set_object_color(rid, saved.color)
	return rid


func optimizer_add_sign(pos: Vector3, rot: float) -> String:
	return add_private_prop("exit_sign", pos, rot)


func optimizer_focus(pos: Vector3) -> void:
	jump_camera_to(Vector2(pos.x, pos.z))


func optimizer_after_edit(edit, undone: bool) -> void:
	match String(edit.kind):
		"open_exit", "widen":
			if running():
				command("optimizer_edit", {"op": "undo" if undone else "apply", "spec": edit.spec})
			if String(edit.kind) == "open_exit":
				var g = optimizer.ground_floor()
				var exits := []
				for e in g.all_exits:
					exits.append(Vector3(e.x, g.y, e.y))
				layout["all_exits"] = exits
				layout["blocked_exits"] = g.blocked_indices.duplicate()
				build_markers()
				if hud != null:
					hud.set_exits(exits.size(), g.blocked_indices.duplicate())
		"breach":
			var wid := int(edit.saved.get("wall_id", -1))
			if running() and wid >= 0:
				command("restore_wall" if undone else "breach_wall", {"id": wid})
			refresh_wall_ui()
	push_insights()
	push_outliner()


func push_outliner() -> void:
	if hud == null or not hud.studio_active():
		return
	var floors := []
	if main != null:
		for i in main.levels.size():
			floors.append({"index": i, "label": "Floor %d  (y %.1f m)" % [i + 1, float(main.levels[i])]})
	var exits := []
	var all_exits: Array = layout.get("all_exits", [])
	var blocked: Array = layout.get("blocked_exits", [])
	for i in all_exits.size():
		var e: Vector3 = all_exits[i]
		var is_b: bool = i in blocked
		exits.append({"index": i, "label": "Exit %d%s" % [i + 1, "  · BLOCKED" if is_b else ""], "pos": e, "color": BLOCKED_EXIT_COLOR if is_b else EXIT_COLOR})
	var stairs := []
	var srows: Array = layout.get("stairs", [])
	for i in srows.size():
		var row = srows[i]
		var at := Vector3.ZERO
		var lbl := "Stair %d" % (i + 1)
		if row is Dictionary and row.get("start") is Vector2:
			var st: Vector2 = row.start
			at = Vector3(st.x, float(row.get("z0", 0.0)), st.y)
			lbl = "Stair %d  F%d → F%d" % [i + 1, int(row.get("lo", 0)) + 1, int(row.get("hi", 0)) + 1]
		stairs.append({"index": i, "label": lbl, "pos": at})
	var props := []
	for id in private:
		var o: Dictionary = private[id]
		props.append({"id": id, "label": "%s  %s · F%d" % [prop_name(str(o.kind)), id, int(o.get("floor", 0)) + 1], "pos": o.pos})
	var hazards := []
	var srcs := fire_source_list()
	for i in srcs.size():
		var src = srcs[i]
		var hp := Vector3.ZERO
		var fi := 0
		if src is Dictionary:
			fi = int(src.get("floor", 0))
			var p2 := list_vec2(src.get("pos", []))
			hp = Vector3(p2.x, floor_height(fi), p2.y)
		hazards.append({"id": i, "label": "Fire source %d · F%d" % [i + 1, fi + 1], "pos": hp, "color": Color(1.0, 0.45, 0.2)})
	var agents := []
	var slots := puppets.keys()
	slots.sort()
	for slot in slots:
		var r: PackedFloat32Array = puppets[slot].record
		var flags := int(r[SimWire.I_FLAGS])
		if flags & SimWire.FLAG_DORMANT:
			continue
		var gone := flags & SimWire.FLAG_RETIRED != 0
		agents.append({"slot": slot, "label": "Agent %d · F%d%s" % [slot, int(r[SimWire.I_FLOOR]) + 1, "  · out" if gone else ""],
			"color": COLOR_EVACUATED if gone else COLOR_MOVING})
	hud.set_outliner_model({"floors": floors, "exits": exits, "stairs": stairs, "props": props, "hazards": hazards, "agents": agents})


func inspector_info() -> Dictionary:
	if obj_selected != "" and private.has(obj_selected):
		var o: Dictionary = private[obj_selected]
		return {"title": "%s  %s" % [prop_name(str(o.kind)), obj_selected],
			"body": "Floor %d · %.2f × %.2f m footprint · at (%.1f, %.1f)" % [int(o.get("floor", 0)) + 1, o.size.x, o.size.z, o.pos.x, o.pos.z],
			"actions": [["Focus", StudioChromeScript.Act.FOCUS_PROP, {"id": obj_selected}], ["Remove", StudioChromeScript.Act.REMOVE_PROP, {"id": obj_selected}]]}
	var card := agent_card_data()
	if not card.is_empty():
		return {"title": "Agent %d" % int(card.slot),
			"body": "%s · floor %d · %.2f m/s · stamina %.0f%%%s" % [str(card.state), int(card.floor) + 1, float(card.speed), float(card.stamina) * 100.0,
				(" · " + str(card.profile)) if str(card.profile) != "" else ""],
			"actions": [["Follow", StudioChromeScript.Act.FOLLOW_AGENT, {"slot": int(card.slot)}]]}
	return {}


func process_studio(delta: float) -> void:
	if hud == null or not hud.studio_active():
		return
	studio_left -= delta
	if studio_left > 0.0:
		return
	studio_left = STUDIO_SECONDS
	hud.set_studio_status({"step_ms": float(live_stats.get("step_ms", stats.get("step_ms", 0.0))), "text": status_text()})
	hud.set_inspector_target(inspector_info())
	push_outliner()
