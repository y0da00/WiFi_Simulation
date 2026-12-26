extends SceneTree

const SimClientScript = preload("res://rl/sim_client.gd")
const HudScript = preload("res://rl/rl_hud.gd")
const ChromeScript = preload("res://rl/studio_chrome.gd")
const HostScript = preload("res://rl/sim_host.gd")
const WorldScript = preload("res://rl/rl_world.gd")
const BUILDING = "res://buildings/1098.json"
const SIZES = [Vector2(1280, 720), Vector2(1600, 900), Vector2(1920, 1080), Vector2(2560, 1440)]
const CRIMSON = Color(0.78, 0.12, 0.16)
const COBALT = Color(0.12, 0.32, 0.80)
const WATCHDOG_SECONDS = 300.0

var failures := []
var passes := 0
var started_ms := 0
var finished := false
var commands := []
var hud_events := []


func _init() -> void:
	started_ms = Time.get_ticks_msec()
	call_deferred("run_tests")


func _process(_delta: float) -> bool:
	if not finished and Time.get_ticks_msec() - started_ms > WATCHDOG_SECONDS * 1000.0:
		print("FAIL watchdog")
		finished = true
		quit(1)
	return false


func check(cond: bool, label: String) -> void:
	if cond:
		passes += 1
	else:
		failures.append(label)
		print("FAIL  ", label)


func record_command(name: String, payload: Dictionary) -> void:
	commands.append([name, payload])


func last_command(name: String) -> Dictionary:
	for i in range(commands.size() - 1, -1, -1):
		if commands[i][0] == name:
			return commands[i][1]
	return {}


func make_main():
	var gs := GDScript.new()
	gs.source_code = "extends \"res://main.gd\"\n\n\nfunc _ready():\n\tpass\n\n\nfunc _unhandled_input(_event):\n\tpass\n"
	gs.reload()
	var m = gs.new()
	root.add_child(m)
	m.add_child(m.building)
	m.add_child(m.boxes)
	m.add_child(m.cam)
	m.menu.visible = false
	var err = m.load_building(FileAccess.get_file_as_string(BUILDING))
	check(err == "", "main loads %s" % BUILDING)
	m.build_building()
	m.floor_box.max_value = m.levels.size()
	m.floor_box.set_value_no_signal(m.levels.size())
	m.sim_client = SimClientScript.new()
	m.add_child(m.sim_client)
	m.sim_client.setup(m)
	m.show_floors(m.levels.size())
	m.place_camera()
	m.sim_client.on_building_loaded()
	m.sim_client.set_view_active(true)
	m.sim_client.command_hook = record_command
	return m


func near(a: Color, b: Color) -> bool:
	return absf(a.r - b.r) < 0.004 and absf(a.g - b.g) < 0.004 and absf(a.b - b.b) < 0.004


func ghost_color(sc) -> Color:
	var stack := [sc.prop_ghost]
	while not stack.is_empty():
		var n = stack.pop_back()
		if n is MeshInstance3D and n.material_override is StandardMaterial3D:
			return n.material_override.albedo_color
		for c in n.get_children():
			stack.append(c)
	return Color.BLACK


func place(sc, kind: String) -> String:
	sc.select_object("")
	check(sc.begin_prop_placement(kind), "begin placing %s" % kind)
	sc.prop_ghost_ok = true
	sc.refresh_prop_ghost_paint()
	return sc.place_prop_at(null)


func run_tests() -> void:
	var m = make_main()
	var sc = m.sim_client
	var hud = sc.hud
	sc.state = "running"
	sc.apply_floor(0)
	await process_frame
	await process_frame

	check(hud.prop_color_picker is ColorPickerButton and not hud.prop_color_picker.edit_alpha, "classic HUD has an RGB ColorPickerButton (alpha off)")
	check(hud.prop_swatch_buttons.size() >= 5, "classic HUD has %d quick swatches" % hud.prop_swatch_buttons.size())
	check(hud.prop_color_default_btn.text == "Default", "classic HUD has a Default button")
	check(not hud.prop_color_custom and not sc.prop_color_custom, "starts on Default")

	var defaults := {}
	for kind in ["table", "chair", "lamp", "exit_sign"]:
		var id: String = place(sc, kind)
		defaults[kind] = sc.prop_primary_color(id)
		check(not last_command("object_add").has("color"), "default %s sync carries no color" % kind)
	sc.clear_private()

	hud.prop_swatch_buttons[2].pressed.emit()
	check(hud.prop_color_custom and near(hud.prop_color_value, CRIMSON), "Crimson swatch sets HUD state")
	check(sc.prop_color_custom and near(sc.prop_color, CRIMSON), "Crimson swatch reaches the client")
	var ids := {}
	for kind in ["table", "chair", "lamp", "exit_sign"]:
		sc.select_object("")
		sc.begin_prop_placement(kind)
		sc.prop_ghost_ok = true
		sc.refresh_prop_ghost_paint()
		check(near(ghost_color(sc), CRIMSON), "%s ghost preview is tinted with the chosen color" % kind)
		var id: String = sc.place_prop_at(null)
		ids[kind] = id
		check(near(sc.prop_primary_color(id), CRIMSON), "newly placed %s is tinted crimson (%s)" % [kind, str(sc.prop_primary_color(id))])
		var w: Dictionary = sc.wire_object(id)
		check(w.has("color") and near(Color(w.color[0], w.color[1], w.color[2]), CRIMSON), "%s wire payload carries color" % kind)
	var sign_node: Node3D = sc.private[ids.exit_sign].node
	var lbl_ok := true
	for c in sign_node.get_children():
		if c is Label3D and c.text != "EXIT":
			lbl_ok = false
	check(lbl_ok, "exit sign keeps its EXIT text after tinting")
	var housing := sign_node.get_node("Housing") as MeshInstance3D
	check(housing.material_override.albedo_color.r > 0.9, "exit sign white housing stays white")

	sc.select_object(ids.table)
	commands.clear()
	hud.prop_color_picker.color_changed.emit(COBALT)
	check(near(sc.prop_primary_color(ids.table), COBALT), "picker recolors the selected table live")
	var upd := last_command("object_update")
	check(upd.get("id", "") == ids.table and upd.has("color") and near(Color(upd.color[0], upd.color[1], upd.color[2]), COBALT), "recolor emits object_update with the new color")
	check(near(sc.prop_primary_color(ids.chair), CRIMSON), "unselected chair keeps its own color")

	hud.ensure_chrome()
	var ch = hud.chrome
	check(ch.prop_color_picker is ColorPickerButton and not ch.prop_color_picker.edit_alpha, "studio inspector has an RGB ColorPickerButton")
	check(near(ch.prop_color_value, COBALT) and ch.prop_color_custom, "studio picker mirrors the HUD color")
	ch.prop_color_default_btn.pressed.emit()
	check(not sc.prop_color_custom and not hud.prop_color_custom, "studio Default resets the shared state")
	check(near(sc.prop_primary_color(ids.table), defaults.table), "studio Default restores the selected table default (%s)" % str(sc.prop_primary_color(ids.table)))
	check(not last_command("object_update").has("color"), "default reset sync drops the color")
	ch.request_prop_color(CRIMSON, true)
	check(near(sc.prop_primary_color(ids.table), CRIMSON) and hud.prop_color_custom, "studio color request recolors selection and mirrors to HUD")
	for kind in ["chair", "lamp", "exit_sign"]:
		sc.select_object(ids[kind])
		hud.prop_color_default_btn.pressed.emit()
		check(near(sc.prop_primary_color(ids[kind]), defaults[kind]), "Default restores %s default color" % kind)

	var glb_holder := Node3D.new()
	var gm := MeshInstance3D.new()
	gm.mesh = BoxMesh.new()
	var gmat := StandardMaterial3D.new()
	gmat.albedo_color = Color(0.5, 0.5, 0.5)
	gm.material_override = gmat
	glb_holder.add_child(gm)
	var gid: String = sc.register_private("custom_glb", Vector3.ONE, Vector3(sc.private[ids.table].pos), 0.0, Vector2.ZERO, glb_holder, 0)
	sc.select_object(gid)
	hud.choose_prop_color(COBALT, true)
	check(near(gm.material_override.albedo_color, COBALT), "glb mesh override tinted cobalt")
	hud.choose_prop_color(COBALT, false)
	check(near(gm.material_override.albedo_color, Color(0.5, 0.5, 0.5)), "glb Default restores its original material")

	sc.select_object(ids.chair)
	hud.choose_prop_color(COBALT, true)
	sc.select_object(ids.lamp)
	hud.choose_prop_color(CRIMSON, true)
	sc.select_object("")
	sc.scenario_dir_override = "/tmp/prop_color_scn"
	var path: String = sc.save_scenario("prop_color_test")
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	var saved_colors := {}
	for p in parsed.get("props", []):
		saved_colors[str(p.kind)] = p.get("color", null)
	check(saved_colors.get("chair") is Array and near(Color(saved_colors.chair[0], saved_colors.chair[1], saved_colors.chair[2]), COBALT), "scenario JSON stores chair color")
	check(saved_colors.get("lamp") is Array and near(Color(saved_colors.lamp[0], saved_colors.lamp[1], saved_colors.lamp[2]), CRIMSON), "scenario JSON stores lamp color")
	check(saved_colors.get("exit_sign", null) == null, "default-colored exit sign stores no color")
	check(sc.load_scenario("prop_color_test"), "scenario loads")
	var loaded := {}
	for id in sc.private:
		loaded[str(sc.private[id].kind)] = sc.prop_primary_color(id)
	check(near(loaded.get("chair", Color.BLACK), COBALT), "loaded chair keeps cobalt")
	check(near(loaded.get("lamp", Color.BLACK), CRIMSON), "loaded lamp keeps crimson")
	check(near(loaded.get("exit_sign", Color.BLACK), defaults.exit_sign), "loaded exit sign keeps default")

	var host = HostScript.new()
	var cleaned: Dictionary = host.clean_object({"id": "p1", "kind": "table", "size": Vector3.ONE, "pos": Vector3.ZERO, "rot": 0.0, "color": [0.1, 0.2, 0.3]})
	check(cleaned.has("color") and near(Color(cleaned.color[0], cleaned.color[1], cleaned.color[2]), Color(0.1, 0.2, 0.3)), "server host keeps object color")
	check(not host.clean_object({"id": "p1", "kind": "table", "size": Vector3.ONE, "pos": Vector3.ZERO, "rot": 0.0}).has("color"), "server host stays compatible without color")
	var wc: Array = WorldScript.new().clean_objects([{"id": "a", "kind": "chair", "size": Vector3.ONE, "pos": Vector3.ZERO, "color": [0.2, 0.3, 0.4]}, {"id": "b", "kind": "chair", "size": Vector3.ONE, "pos": Vector3.ZERO}])
	check(wc.size() == 2 and wc[0].has("color") and near(Color(wc[0].color[0], wc[0].color[1], wc[0].color[2]), Color(0.2, 0.3, 0.4)) and not wc[1].has("color"), "sim worker keeps object color, optional")
	host.free()

	var lay := HudScript.new()
	root.add_child(lay)
	lay.set_layout_mode(true)
	for studio in [false, true]:
		lay.set_studio_mode(studio)
		for size in SIZES:
			for tab in lay.TAB_NAMES.size():
				lay.force_hud_size(size)
				lay.select_tab(tab)
				if studio:
					lay.set_workspace(1)
					lay.select_tab(tab)
				await process_frame
				lay.force_hud_size(size)
				lay.layout_panels()
				await process_frame
				var bad: Array = lay.validate_layout_no_overlap() if studio else lay.overlapping_pairs()
				check(bad.is_empty(), "%s tab %s at %s: zero overlaps %s" % ["studio" if studio else "classic", lay.TAB_NAMES[tab], str(size), str(bad)])
	print("RESULT %d passed, %d failed" % [passes, failures.size()])
	finished = true
	quit(0 if failures.is_empty() else 1)
