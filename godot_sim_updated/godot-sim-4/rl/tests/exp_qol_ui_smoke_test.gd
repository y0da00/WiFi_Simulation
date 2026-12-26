extends SceneTree

const SimClientScript = preload("res://rl/sim_client.gd")
const HudScript = preload("res://rl/rl_hud.gd")
const EvacMetrics = preload("res://rl/evac_metrics.gd")
const EvacOverlays = preload("res://rl/evac_overlays.gd")
const SimWire = preload("res://rl/sim_wire.gd")
const BUILDING = "res://buildings/1098.json"
const WATCHDOG_SECONDS = 240.0
const SIZES = [Vector2(1280, 720), Vector2(1600, 900), Vector2(1920, 1080), Vector2(2560, 1440)]
const LONG_HINT = "Placing Table on floor 1:  LMB place  |  Shift+LMB place more  |  R/Shift+R rotate  |  RMB/Esc cancel"

var failures := []
var passes := 0
var started_ms := 0
var finished := false
var commands := []
var sim_id := 11


func _init() -> void:
	started_ms = Time.get_ticks_msec()
	call_deferred("run_tests")


func _process(_delta: float) -> bool:
	if not finished and Time.get_ticks_msec() - started_ms > WATCHDOG_SECONDS * 1000.0:
		print("FAIL watchdog: tests did not finish in %d s" % int(WATCHDOG_SECONDS))
		finished = true
		quit(1)
	return false


func check(cond: bool, label: String) -> void:
	if cond:
		passes += 1
	else:
		failures.append(label)
		print("  FAIL: %s" % label)


func near(a: float, b: float, eps := 0.0001) -> bool:
	return absf(a - b) <= eps


func record_command(name: String, payload: Dictionary) -> void:
	commands.append({"name": name, "payload": payload.duplicate(true)})


func last_command(name: String) -> Dictionary:
	for i in range(commands.size() - 1, -1, -1):
		if commands[i].name == name:
			return commands[i].payload
	return {}


func count_commands(name: String) -> int:
	var n := 0
	for c in commands:
		if c.name == name:
			n += 1
	return n


func frames(n: int) -> void:
	for _i in n:
		await process_frame


func wait_until(cond: Callable, ms := 4000) -> bool:
	var t0 := Time.get_ticks_msec()
	while not bool(cond.call()):
		if Time.get_ticks_msec() - t0 > ms:
			return false
		await process_frame
	return true


func settle_puppets(sc) -> void:
	await wait_until(func():
		for slot in sc.puppets:
			if sc.puppets[slot].t < 1.0:
				return false
		return true
	, 2000)
	await process_frame


func key_event(keycode: Key, shift := false) -> InputEventKey:
	var ev := InputEventKey.new()
	ev.keycode = keycode
	ev.physical_keycode = keycode
	ev.pressed = true
	ev.shift_pressed = shift
	return ev


func mouse_button(pos: Vector2, pressed: bool, double := false) -> InputEventMouseButton:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = pressed
	ev.double_click = double
	ev.position = pos
	return ev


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


func agent_row(slot: int, p: Vector2, fi: int, flags := 0, state := SimWire.STATE_MOVING, stamina := 1.0, speed := 1.2) -> Dictionary:
	return {"slot": slot, "p": p, "floor": fi, "flags": flags, "state": state, "stamina": stamina, "speed": speed}


func pack_rows(m, rows: Array) -> PackedFloat32Array:
	var data := PackedFloat32Array()
	for row in rows:
		var r := PackedFloat32Array()
		r.resize(SimWire.AGENT_STRIDE)
		var p: Vector2 = row.p
		r[SimWire.I_SLOT] = row.slot
		r[SimWire.I_X] = p.x
		r[SimWire.I_Y] = float(m.levels[row.floor]) + 0.9 if m != null else 0.9
		r[SimWire.I_Z] = p.y
		r[SimWire.I_YAW] = 0.0
		r[SimWire.I_FLOOR] = row.floor
		r[SimWire.I_SPEED] = row.speed
		r[SimWire.I_STAMINA] = row.stamina
		r[SimWire.I_STATE] = row.state
		r[SimWire.I_FLAGS] = row.flags
		r[SimWire.I_KNOWLEDGE] = 1
		r[SimWire.I_WALK] = 1.4
		r[SimWire.I_OBJECT_RAY] = -1.0
		data.append_array(r)
	return data


func send_frame(m, t: float, rows: Array, extra := {}) -> void:
	var st := {"sim_id": sim_id, "t": t, "agents": rows.size(), "paused": false, "speed": m.sim_client.current_speed()}
	var active := 0
	var evac := 0
	for row in rows:
		if int(row.flags) & (SimWire.FLAG_RETIRED | SimWire.FLAG_DORMANT) == 0:
			active += 1
		if int(row.flags) & SimWire.FLAG_EVACUATED:
			evac += 1
	st["active"] = active
	st["evacuated"] = evac
	for k in extra:
		st[k] = extra[k]
	m.sim_client.on_frame(st, pack_rows(m, rows))


func ui_tick(m) -> void:
	m.sim_client.ui_left = 0.0
	m.sim_client.process_ui(0.0)


func rects_inside(hud, size: Vector2) -> bool:
	var screen := Rect2(Vector2.ZERO, size).grow(0.5)
	var rects: Dictionary = hud.docked_rects()
	for k in rects:
		if k == "main_controls":
			continue
		if not screen.encloses(rects[k]):
			print("    out of screen: %s %s in %s" % [k, str(rects[k]), str(size)])
			return false
	return true


func set_layout_state(hud, tools: bool, inspector: bool, extras: int) -> void:
	if hud.tools_expanded != tools:
		hud.toggle_tools()
	if hud.inspector_expanded != inspector:
		hud.toggle_inspector()
	hud.set_legend_visible(extras == 1 or extras == 3)
	if extras >= 1:
		hud.show_toast("Placed Exit Sign on floor 2 (moved inside the building)")
		hud.set_hint(LONG_HINT)
	else:
		hud.toast_panel.visible = false
		hud.toast_left = 0.0
		hud.set_hint("")
	if extras == 1:
		hud.show_report(sample_summary(), sample_summary(), EvacMetrics.delta(sample_summary(), sample_summary()))
	elif extras == 2:
		if not hud.help_panel.visible:
			hud.toggle_help()
	elif extras == 3:
		hud.open_spawn_popup(5, [0.14, 0.85, 0.01])
	else:
		hud.hide_summary()
		if hud.help_panel.visible:
			hud.toggle_help()
		hud.spawn_popup.visible = false


func sample_summary() -> Dictionary:
	return {"agents": 40, "escaped": 37, "escape_rate_pct": 92.5, "elapsed_s": 94.2, "p50_s": 41.0, "p90_s": 77.5,
		"max_pinned": 2, "crush_incidents": 3, "stumbles": 9, "floor_clearance": {0: 70.2, 1: 61.4, 2: -1.0, 3: 50.0, 4: 33.3}, "complete": true}


func sweep_layouts(hud, label: String, min_left_top: float) -> void:
	var bad_total := 0
	var checks := 0
	for size in SIZES:
		for combo in [[false, true, 0], [true, true, 1], [true, false, 2], [false, false, 3], [true, true, 2], [true, true, 3]]:
			hud.force_hud_size(size)
			set_layout_state(hud, combo[0], combo[1], combo[2])
			await process_frame
			hud.force_hud_size(size)
			var bad: Array = hud.overlapping_pairs()
			checks += 1
			if not bad.is_empty():
				bad_total += 1
				print("    overlap %s %s combo %s: %s" % [label, str(size), str(combo), str(bad)])
			check(bad.is_empty(), "%s: zero overlapping panels at %s combo %s" % [label, str(size), str(combo)])
			check(rects_inside(hud, size), "%s: every panel stays on screen at %s combo %s" % [label, str(size), str(combo)])
			check(hud.btn_tools.position.y >= min_left_top - 0.01, "%s: left palette starts below y=%d (got %.1f)" % [label, int(min_left_top), hud.btn_tools.position.y])
			check(hud.btn_inspector.position.y >= 60.0 - 0.01, "%s: right inspector starts below y=60 (got %.1f)" % [label, hud.btn_inspector.position.y])
			check(near(hud.top_bar.position.y, 10.0), "%s: top bar sits at y=10" % label)
			check(not Rect2(hud.top_bar.position, hud.top_bar.size).intersects(Rect2(hud.btn_controls.position, hud.btn_controls.size)), "%s: top bar clears the Controls button" % label)
			if combo[0]:
				check(hud.tools_panel.size.x <= HudScript.PALETTE_WIDTH + 0.5, "%s: palette is ~260 px wide (%.1f)" % [label, hud.tools_panel.size.x])
			if combo[1]:
				check(hud.inspector_panel.size.x <= HudScript.INSPECTOR_WIDTH + 0.5, "%s: inspector is ~265 px wide (%.1f)" % [label, hud.inspector_panel.size.x])
	print("    %s: %d layout states checked, %d with overlaps" % [label, checks, bad_total])


func run_tests() -> void:
	await process_frame
	await test_layout_standalone()
	var m = make_main()
	await frames(2)
	await test_layout_client(m)
	await test_top_bar(m)
	await test_palette_wiring(m)
	await test_kpis(m)
	test_metrics_exact()
	await test_report_baseline(m)
	await test_overlays(m)
	await test_camera_and_toast(m)
	m.sim_client.clear()
	m.queue_free()
	await frames(2)
	finished = true
	if failures.is_empty():
		print("ALL QOL UI SMOKE TESTS PASSED (%d checks)" % passes)
		quit(0)
	else:
		print("QOL UI SMOKE TESTS FAILED: %d of %d checks failed" % [failures.size(), failures.size() + passes])
		for f in failures:
			print("  - %s" % f)
		quit(1)


func test_layout_standalone() -> void:
	var hud = HudScript.new()
	root.add_child(hud)
	await frames(2)
	check(not hud.client_server, "standalone HUD is not in client-server mode")
	check(not hud.tools_expanded, "tool palette starts collapsed (toggle_tools compatible)")
	hud.set_floor_info(4, 5, false)
	check(hud.floor_pills.size() == 5 and hud.g_floor.visible, "floor pills match a 5-floor building")
	check(hud.tab_buttons.size() == 5 and hud.tab_pages.size() == 5, "palette has 5 tabs")
	var names := []
	for b in hud.tab_buttons:
		names.append(b.text)
	check(names == ["Scenario", "Crowd", "Props", "Hazards", "Overlays"], "tab names %s" % str(names))
	for i in 5:
		hud.select_tab(i)
		var only := true
		for j in 5:
			if hud.tab_pages[j].visible != (j == i):
				only = false
		check(only and hud.tab_buttons[i].theme_type_variation == "TabActive", "tab %d shows exactly one page" % i)
	check(hud.tab_pages[4].is_ancestor_of(hud.btn_attention) and hud.tab_pages[4].is_ancestor_of(hud.btn_heatmap) and hud.tab_pages[4].is_ancestor_of(hud.btn_trails) and hud.tab_pages[4].is_ancestor_of(hud.btn_ceilings) and hud.tab_pages[4].is_ancestor_of(hud.btn_labels), "overlay toggles live in the Overlays tab")
	check(hud.tab_pages[1].is_ancestor_of(hud.btn_mem_loss) and hud.tab_pages[1].is_ancestor_of(hud.spawn_count), "mem loss & agent count live in the Crowd tab")
	check(hud.tab_pages[0].is_ancestor_of(hud.exits_box) and hud.tab_pages[0].is_ancestor_of(hud.btn_report) and hud.tab_pages[0].is_ancestor_of(hud.btn_baseline), "presets, report, baseline & exit blocking live in the Scenario tab")
	check(hud.tab_pages[2].is_ancestor_of(hud.glb_path_input), "glb import lives in the Props tab")
	check(hud.top_bar.is_ancestor_of(hud.btn_fp) and hud.btn_fp.text == "1st Person (V)", "1st Person pill sits in the top bar")
	hud.toggle_tools()
	check(hud.tools_expanded and hud.tools_panel.visible, "toggle_tools expands the palette")
	await sweep_layouts(hud, "standalone", HudScript.LEFT_TOP_STANDALONE)
	hud.queue_free()
	await frames(2)
	print("PASS 1a/6 standalone tabbed HUD: 5 tabs, zero overlaps across %d screen sizes" % SIZES.size())


func test_layout_client(m) -> void:
	var hud = m.sim_client.hud
	check(hud.client_server, "HUD in main.gd is in client-server mode")
	check(hud.floor_pills.size() == m.levels.size(), "floor pills match the building (%d)" % m.levels.size())
	await sweep_layouts(hud, "client-server default", HudScript.LEFT_TOP_CLIENT)
	var ui := CanvasLayer.new()
	root.add_child(ui)
	m.main_ui.position = Vector2(10, 10)
	m.main_ui.custom_minimum_size = Vector2(1180, 230)
	ui.add_child(m.main_ui)
	await frames(2)
	hud.layout_panels()
	var r: Rect2 = hud.reserve_rect()
	check(r.size.x > 100.0 and near(r.size.x * hud.scale.x, m.main_ui.size.x, 1.0), "HUD measures main.gd's live top-left controls (%s)" % str(r))
	await sweep_layouts(hud, "client-server measured", maxf(HudScript.LEFT_TOP_CLIENT, r.end.y + HudScript.GAP))
	hud.force_hud_size(Vector2(1280, 720))
	check(hud.top_bar.position.x >= r.end.x, "top bar is pushed right of main.gd controls (%.1f >= %.1f)" % [hud.top_bar.position.x, r.end.x])
	ui.remove_child(m.main_ui)
	ui.queue_free()
	set_layout_state(hud, false, true, 0)
	hud.force_hud_size(Vector2(1920, 1080))
	await frames(1)
	print("PASS 1b/6 client-server tabbed HUD: palette below y=205, inspector below y=60, zero overlaps incl. main.gd controls")


func test_top_bar(m) -> void:
	var sc = m.sim_client
	var hud = sc.hud
	sc.state = "running"
	sc.sim_id = sim_id
	sc.begin_run()
	commands.clear()
	var a0: Vector2 = sc.floor_anchor(0)
	var rows := [agent_row(0, a0, 0), agent_row(1, a0 + Vector2(1.2, 0.0), 0)]
	send_frame(m, 1.0, rows)
	await frames(3)
	ui_tick(m)
	check(hud.btn_play.text.contains("Pause"), "play/pause pill shows Pause while running")
	hud.btn_play.pressed.emit()
	check(count_commands("pause") == 1, "play/pause pill pauses the simulation")
	send_frame(m, 1.1, rows, {"paused": true})
	ui_tick(m)
	check(hud.btn_play.text.contains("Play") and chip_text(hud, hud.run_chip) == "PAUSED", "pill & status chip show the paused state")
	hud.btn_play.pressed.emit()
	check(count_commands("resume") == 1, "play pill resumes")
	for v in [0.5, 2.0, 4.0, 1.0]:
		hud.speed_buttons[v].pressed.emit()
		check(near(float(last_command("speed").get("value", -1.0)), v) and near(sc.current_speed(), v), "speed pill %sx sends speed %s" % [str(v), str(v)])
		check(hud.speed_buttons[v].theme_type_variation == "PillActive", "speed pill %sx is highlighted" % str(v))
	hud.btn_reset.pressed.emit()
	check(count_commands("reset") == 1, "reset pill restarts the run")
	hud.preset_select.select(2)
	hud.preset_select.item_selected.emit(2)
	check(last_command("apply_preset").get("name", "") == "blocked_exit", "scenario dropdown applies the preset")
	hud.btn_cam_top.pressed.emit()
	ui_tick(m)
	check(m.cam.top_down and sc.camera_mode() == "top" and hud.btn_cam_top.theme_type_variation == "PillActive", "Top-Down pill switches to plan view")
	hud.btn_cam_orbit.pressed.emit()
	ui_tick(m)
	check(not m.cam.top_down and not m.cam.following and sc.camera_mode() == "orbit" and hud.btn_cam_orbit.theme_type_variation == "PillActive", "Orbit pill frees the camera")
	sc.selected_slot = 1
	hud.btn_cam_follow.pressed.emit()
	check(m.cam.is_flying() and sc.camera_mode() == "follow", "Follow pill flies to the selected agent")
	await wait_until(func(): return not m.cam.is_flying())
	await frames(2)
	check(m.cam.following and m.cam.target == sc.puppets[1].body and not m.cam.is_flying(), "camera ends following agent 2")
	ui_tick(m)
	check(hud.btn_cam_follow.theme_type_variation == "PillActive", "Follow pill highlighted")
	hud.btn_fp.pressed.emit()
	check(sc.fp_slot == 1 and hud.btn_fp.text == "Exit 1stP (V)", "1st-Person pill enters first person")
	ui_tick(m)
	check(hud.btn_fp.theme_type_variation == "PillActive", "1st-Person pill highlighted")
	hud.btn_fp.pressed.emit()
	check(sc.fp_slot == -1 and hud.btn_fp.text == "1st Person (V)", "1st-Person pill exits first person")
	var top: int = m.levels.size() - 1
	hud.floor_pills[1].pressed.emit()
	await frames(1)
	check(sc.shown_floor_index() == 1 and m.level_nodes[1].visible and not m.level_nodes[2].visible, "F2 pill cuts away above floor 2")
	check(hud.floor_pills[1].theme_type_variation == "PillActive" and hud.btn_floor_all.theme_type_variation == "Pill", "F2 pill highlighted")
	hud.btn_floor_all.pressed.emit()
	await frames(1)
	check(sc.shown_floor_index() == top and m.level_nodes[top].visible, "All pill shows every floor")
	check(hud.btn_floor_all.theme_type_variation == "PillActive", "All pill highlighted")
	hud.btn_floor_auto.pressed.emit()
	check(sc.controls.auto_floor and hud.btn_floor_auto.theme_type_variation == "PillActive", "Auto pill makes the cutaway follow the agent")
	sc.controls.sync_floor(top, false)
	sc.apply_floor(top)
	await frames(2)
	print("PASS 2/6 top bar: play/pause, reset, speed pills, presets, Orbit/Top/Follow/1st cameras, floor pills")


func chip_text(hud, chip) -> String:
	return hud.chip_text(chip)


func test_palette_wiring(m) -> void:
	var sc = m.sim_client
	var hud = sc.hud
	commands.clear()
	hud.open_tab("Props")
	var table_btn: Button = null
	var import_btn: Button = null
	for b in find_buttons(hud.tab_pages[2]):
		if b.text == "Table":
			table_btn = b
		if b.text == "Import .glb":
			import_btn = b
	check(table_btn != null and import_btn != null, "Props tab has Table and Import .glb buttons")
	table_btn.pressed.emit()
	check(sc.prop_kind == "table" and sc.prop_ghost != null, "Props ▸ Table enters ghost placement")
	sc.cancel_prop_placement(false)
	hud.glb_path_input.text = "/tmp/test_prop_round2.glb"
	if FileAccess.file_exists("/tmp/test_prop_round2.glb"):
		import_btn.pressed.emit()
		check(sc.prop_kind == "custom_glb" and sc.prop_ghost != null, "Props ▸ Import .glb enters ghost placement")
		sc.cancel_prop_placement(false)
	hud.open_tab("Hazards")
	for b in find_buttons(hud.tab_pages[3]):
		if b.text == "Ignite Fire":
			b.pressed.emit()
	check(not last_command("ignite_fire").is_empty(), "Hazards ▸ Ignite Fire sends ignite_fire")
	hud.spawn_count.value = 10
	for b in find_buttons(hud.tab_pages[1]):
		if b.text == "Spawn":
			b.pressed.emit()
	var sp: Dictionary = last_command("spawn_per_floor")
	var total := 0
	for k in sp.get("counts", {}):
		total += int(sp.counts[k])
	check(total == 10 and bool(sp.get("replace", false)), "Crowd ▸ Spawn spreads 10 agents over floors (%s)" % str(sp.get("counts", {})))
	hud.btn_mem_loss.pressed.emit()
	check(bool(last_command("set_memory_loss").get("enabled", false)) and hud.btn_mem_loss.text == "Mem Loss: ON", "Crowd ▸ Mem Loss toggles")
	hud.btn_mem_loss.pressed.emit()
	hud.btn_attention.pressed.emit()
	check(sc.attention_enabled and hud.btn_attention.text == "Attention: ON", "Overlays ▸ Attention toggles beams")
	hud.btn_attention.pressed.emit()
	check(not sc.attention_enabled and hud.btn_attention.text == "Attention: OFF", "Overlays ▸ Attention toggles off")
	hud.btn_ceilings.pressed.emit()
	check(not m.ceilings[0].visible and hud.btn_ceilings.text == "Ceilings: OFF (C)", "Overlays ▸ Ceilings hides ceilings")
	hud.btn_ceilings.pressed.emit()
	check(m.ceilings[0].visible and hud.btn_ceilings.text == "Ceilings: ON (C)", "Overlays ▸ Ceilings shows ceilings")
	hud.btn_labels.pressed.emit()
	check(hud.legend_panel.visible and hud.btn_labels.text == "Labels: ON (L)", "Overlays ▸ Labels shows the legend")
	hud.btn_labels.pressed.emit()
	check(not hud.legend_panel.visible, "Overlays ▸ Labels hides the legend")
	hud.btn_place_agent.pressed.emit()
	check(sc.controls.placing and hud.btn_place_agent.theme_type_variation == "ToolActive", "Crowd ▸ Place Agent toggles placement mode")
	hud.btn_place_agent.pressed.emit()
	check(not sc.controls.placing, "Place Agent toggles off")
	if hud.tools_expanded:
		hud.toggle_tools()
	print("PASS 2b/6 palette tabs wired: Props ghost placement & glb import, Hazards fire, Crowd spawn/mem loss/placement, Overlays toggles")


func find_buttons(node: Node) -> Array:
	var out := []
	for c in node.get_children():
		if c is Button:
			out.append(c)
		out.append_array(find_buttons(c))
	return out


func test_kpis(m) -> void:
	var sc = m.sim_client
	var hud = sc.hud
	sc.begin_run()
	commands.clear()
	var a0: Vector2 = sc.floor_anchor(0)
	var a1: Vector2 = sc.floor_anchor(1)
	var a2: Vector2 = sc.floor_anchor(2)
	var rows := [
		agent_row(0, a0, 0),
		agent_row(1, a1, 1, SimWire.FLAG_SPRINTING, SimWire.STATE_RUNNING, 0.4, 2.1),
		agent_row(2, a1 + Vector2(4.0, 0.0), 1, SimWire.FLAG_FALLEN, SimWire.STATE_STUMBLED, 0.8, 0.0),
		agent_row(3, a0 + Vector2(3.0, 0.0), 0, SimWire.FLAG_EVACUATED | SimWire.FLAG_RETIRED, SimWire.STATE_EVACUATED),
		agent_row(4, a2, 2, SimWire.FLAG_EXHAUSTED, SimWire.STATE_EXHAUSTED, 0.05, 0.4),
	]
	var extra := {"pinned_agents": 1, "crush_incidents": 0, "casualties": 0, "escapes": [[3, 11.0, 0]],
		"inspect": {"slot": 1, "profile": "elderly", "adrenaline": 0.62, "stamina": 0.4, "pinned": false},
		"attention": {"slot": 1, "origin": [0.0, 1.0, 0.0], "links": [[1.0, 1.0, 1.0, 0.5, 3], [2.0, 1.0, 1.0, 0.3, 0], [3.0, 1.0, 1.0, 0.2, 1]]}}
	send_frame(m, 12.5, rows, extra)
	await frames(2)
	sc.select_slot(1)
	check(int(last_command("select_attention").get("slot", -1)) == 1, "selecting an agent focuses the server inspector on it")
	ui_tick(m)
	check(hud.elapsed_label.text == "00:12.5", "live timer shows MM:SS.s (%s)" % hud.elapsed_label.text)
	check(hud.escaped_label.text == "1 / 5  ·  20.0%" and near(hud.escaped_bar.value, 0.2, 0.002), "escaped progress 1/5 20%% (%s)" % hud.escaped_label.text)
	check(hud.chip_text(hud.badge_active) == "Active  4", "Active badge (%s)" % hud.chip_text(hud.badge_active))
	check(hud.chip_text(hud.badge_fallen) == "Fallen  1" and hud.chip_color(hud.badge_fallen) == HudScript.C_AMBER, "Fallen badge amber")
	check(hud.chip_text(hud.badge_pinned) == "Pinned  1" and hud.chip_color(hud.badge_pinned) == HudScript.C_CRIMSON, "Pinned badge crimson")
	check(hud.chip_text(hud.badge_casualties) == "Casualties  0" and hud.chip_color(hud.badge_casualties) == HudScript.C_DIM, "Casualties badge idle")
	check(hud.alert_level == "crush" and hud.chip_text(hud.alert_chip).contains("Crush alert · 1 pinned") and hud.chip_color(hud.alert_chip) == HudScript.C_CRIMSON, "crush alert chip lights crimson (%s)" % hud.chip_text(hud.alert_chip))
	var counts := {}
	for row in hud.floor_rows:
		counts[row.floor] = row["count"].text
	check(hud.floor_rows.size() == m.levels.size(), "one occupancy bar per floor")
	check(counts.get(0, "") == "1" and counts.get(1, "") == "2" and counts.get(2, "") == "1", "per-floor occupancy counts %s" % str(counts))
	check(hud.agent_card.visible and not hud.agent_empty.visible, "selected agent card visible")
	check(hud.agent_title.text == "Agent 2", "card title (%s)" % hud.agent_title.text)
	check(hud.chip_text(hud.profile_chip) == "elderly", "profile badge elderly")
	check(hud.chip_text(hud.state_chip) == "sprinting", "state pill sprinting")
	check(near(hud.stamina_bar.value, 0.4, 0.002) and hud.stamina_label.text == "40%", "stamina bar 40%")
	check(near(hud.adrenaline_bar.value, 0.62, 0.002) and hud.adrenaline_label.text == "62%", "adrenaline bar 62%")
	var att: Array = hud.attention_row_texts()
	check(att == [["Exit", "50%"], ["Agent", "30%"], ["Door", "20%"]], "top attended targets %s" % str(att))
	sc.select_slot(2)
	extra.inspect = {"slot": 2, "profile": "child", "adrenaline": 0.9, "stamina": 0.8, "pinned": true}
	send_frame(m, 12.6, rows, extra)
	ui_tick(m)
	check(hud.chip_text(hud.state_chip) == "pinned" and hud.chip_color(hud.state_chip) == HudScript.C_CRIMSON, "fallen + pinned agent shows the pinned pill")
	check(hud.attention_box.get_child_count() == 0 and hud.attention_hint.visible, "attention hint shown when no attention data for the agent")
	var calm := [agent_row(0, a1, 1), agent_row(1, a1 + Vector2(0.1, 0.0), 1), agent_row(2, a1 + Vector2(0.0, 0.1), 1), agent_row(5, a1 + Vector2(-0.07, 0.05), 1)]
	send_frame(m, 13.0, calm, {"pinned_agents": 0, "crush_incidents": 0})
	sc.crush_alert_left = 0.0
	sc.overlays.update_density(sc.density_samples(), 30.0)
	ui_tick(m)
	check(hud.alert_level == "congested" and hud.chip_color(hud.alert_chip) == HudScript.C_AMBER and hud.chip_text(hud.alert_chip).contains("Bottleneck"), "density spike lights the amber bottleneck chip (%s, %.2f p/m2)" % [hud.chip_text(hud.alert_chip), sc.overlays.max_density])
	send_frame(m, 14.0, calm, {"time_limit_s": 60.0, "time_remaining_s": 5.0})
	ui_tick(m)
	check(hud.timer_panel.visible and hud.timer_label.text == "5.0s / 60s", "countdown shown (%s)" % hud.timer_label.text)
	check(hud.timer_level == "critical" and hud.elapsed_label.get_theme_color("font_color") == HudScript.C_CRIMSON, "timer tints crimson near the deadline")
	send_frame(m, 14.1, calm, {"time_limit_s": 60.0, "time_remaining_s": 18.0})
	ui_tick(m)
	check(hud.timer_level == "warning" and hud.elapsed_label.get_theme_color("font_color") == HudScript.C_AMBER, "timer tints amber when time runs low")
	sc.selected_slot = -1
	send_frame(m, 14.2, calm, {"time_limit_s": 0.0})
	ui_tick(m)
	check(not hud.agent_card.visible and hud.agent_empty.visible and not hud.timer_panel.visible, "card hides without a selection, countdown hides without a limit")
	print("PASS 3/6 KPI dashboard & agent inspector: progress, MM:SS.s timer tints, badges, crush/bottleneck chip, floor bars, agent card & attention")


func metrics_frame(t: float, rows: Array, extra := {}) -> Array:
	var st := {"t": t, "agents": rows.size()}
	var active := 0
	for row in rows:
		if int(row.flags) & (SimWire.FLAG_RETIRED | SimWire.FLAG_DORMANT) == 0:
			active += 1
	st["active"] = active
	for k in extra:
		st[k] = extra[k]
	return [st, pack_rows(null, rows)]


func good_run_frames() -> Array:
	var start := [0, 0, 1, 1, 2, 2]
	var escape_at := {0: 10.0, 1: 20.0, 2: 30.0, 3: 40.0, 4: 50.0}
	var out := []
	for t in [0.0, 5.0, 6.0, 7.0, 8.0, 10.0, 20.0, 25.0, 30.0, 40.0, 50.0, 60.0]:
		var rows := []
		for slot in 6:
			var flags := 0
			if escape_at.has(slot) and t >= float(escape_at[slot]):
				flags = SimWire.FLAG_EVACUATED | SimWire.FLAG_RETIRED
			elif slot == 5 and t >= 60.0:
				flags = SimWire.FLAG_RETIRED
			elif slot == 2 and (t == 5.0 or t == 7.0):
				flags = SimWire.FLAG_FALLEN
			elif slot == 3 and t == 8.0:
				flags = SimWire.FLAG_FALLEN
			rows.append(agent_row(slot, Vector2(float(slot), 0.0), start[slot], flags))
		var pinned := 2 if t == 7.0 else (1 if t == 8.0 else 0)
		var crush := 3 if t >= 8.0 else (1 if t >= 7.0 else 0)
		out.append(metrics_frame(t, rows, {"pinned_agents": pinned, "crush_incidents": crush}))
	return out


func bad_run_frames() -> Array:
	var escape_at := {0: 15.0, 1: 25.0, 2: 35.0, 3: 45.0}
	var out := []
	for t in [0.0, 15.0, 25.0, 30.0, 35.0, 45.0, 80.0]:
		var rows := []
		for slot in 6:
			var flags := 0
			if escape_at.has(slot) and t >= float(escape_at[slot]):
				flags = SimWire.FLAG_EVACUATED | SimWire.FLAG_RETIRED
			rows.append(agent_row(slot, Vector2(float(slot), 0.0), slot % 3, flags))
		out.append(metrics_frame(t, rows, {"pinned_agents": 3 if t == 30.0 else 0, "crush_incidents": 4 if t >= 30.0 else 0,
			"stumbles": 5 if t >= 30.0 else 2, "drill_complete": t >= 80.0}))
	return out


func test_metrics_exact() -> void:
	check(near(EvacMetrics.percentile([1.0, 2.0, 3.0, 4.0], 50.0), 2.5), "p50 of [1,2,3,4] = 2.5")
	check(near(EvacMetrics.percentile([10.0, 20.0, 30.0, 40.0, 50.0], 90.0), 46.0), "p90 linear interpolation = 46")
	check(near(EvacMetrics.percentile([7.0], 90.0), 7.0) and near(EvacMetrics.percentile([], 50.0), 0.0), "percentile edge cases")
	check(EvacMetrics.clock(83.44) == "01:23.4" and EvacMetrics.clock(0.0) == "00:00.0", "clock formats MM:SS.s")
	var mt = EvacMetrics.new()
	for f in good_run_frames():
		mt.ingest(f[0], f[1])
	var s: Dictionary = mt.summary()
	check(int(s.agents) == 6 and int(s.escaped) == 5, "6 agents, 5 escaped")
	check(near(float(s.escape_rate_pct), 500.0 / 6.0), "escape rate 83.333%% (%f)" % float(s.escape_rate_pct))
	check(near(float(s.p50_s), 30.0) and near(float(s.p90_s), 46.0) and near(float(s.mean_s), 30.0), "p50=30 p90=46 mean=30 (%s, %s)" % [str(s.p50_s), str(s.p90_s)])
	check(near(float(s.elapsed_s), 60.0) and bool(s.complete), "run completes at 60 s when the last agent resolves")
	check(int(s.max_pinned) == 2, "max simultaneous pinned = 2")
	check(int(s.crush_incidents) == 3, "crush incidents = 3")
	check(int(s.stumbles) == 3, "stumble count from fall edges = 3 (%d)" % int(s.stumbles))
	var cl: Dictionary = s.floor_clearance
	check(cl.size() == 3 and near(float(cl[0]), 20.0) and near(float(cl[1]), 40.0) and near(float(cl[2]), 60.0), "per-floor clearance F1 20s F2 40s F3 60s (%s)" % str(cl))
	check(mt.ingest({"t": 1.0, "agents": 6}, PackedFloat32Array()) and mt.escape_times.is_empty(), "time going backwards starts a fresh run")
	var mt2 = EvacMetrics.new()
	var only := [agent_row(0, Vector2.ZERO, 0, SimWire.FLAG_EVACUATED | SimWire.FLAG_RETIRED)]
	var fr: Array = metrics_frame(10.0, only, {"escapes": [[0, 9.75, 0]]})
	mt2.ingest(fr[0], fr[1])
	check(near(float(mt2.escape_times[0]), 9.75) and near(float(mt2.summary().elapsed_s), 9.75), "exact server escape times override frame timing")
	var base := {"elapsed_s": 74.2, "crush_incidents": 6, "escape_rate_pct": 75.0, "stumbles": 8, "p50_s": 35.0, "p90_s": 52.0, "max_pinned": 3}
	var d: Dictionary = EvacMetrics.delta(s, base)
	check(near(float(d.time_s), -14.2) and int(d.crush) == -3 and near(float(d.escaped_pct), 500.0 / 6.0 - 75.0) and int(d.stumbles) == -5, "delta values exact %s" % str(d))
	check(near(float(d.p90_s), -6.0) and int(d.max_pinned) == -1, "p90 & pinned deltas exact")
	check(EvacMetrics.delta_text(d) == "vs Baseline: -14.2s faster, -3 crush incidents, +8.3% escaped, -5 stumbles", "delta sentence: %s" % EvacMetrics.delta_text(d))
	var all_good := true
	for item in EvacMetrics.delta_items(d):
		if int(item.trend) != 1:
			all_good = false
	check(all_good, "every improvement is flagged emerald")
	var r: Dictionary = EvacMetrics.delta(base, s)
	check(EvacMetrics.delta_text(r) == "vs Baseline: +14.2s slower, +3 crush incidents, -8.3% escaped, +5 stumbles", "regression sentence: %s" % EvacMetrics.delta_text(r))
	var all_bad := true
	for item in EvacMetrics.delta_items(r):
		if int(item.trend) != -1:
			all_bad = false
	check(all_bad, "every regression is flagged crimson")
	print("PASS 4a/6 evacuation metrics exact: rate 83.3%, p50 30.0 s, p90 46.0 s, clearance 20/40/60 s, max pinned 2, stumbles 3, A/B deltas")


func test_report_baseline(m) -> void:
	var sc = m.sim_client
	var hud = sc.hud
	sc.baseline = {}
	sc.begin_run()
	hud.hide_summary()
	for f in good_run_frames():
		f[0]["sim_id"] = sim_id
		sc.on_frame(f[0], f[1])
	await frames(2)
	check(hud.report_visible(), "Evacuation Summary Card opens automatically when the run completes")
	check(hud.chip_text(hud.report_status_chip) == "COMPLETE", "report marked COMPLETE")
	check(hud.report_tiles.escape_rate.text == "83.3%" and hud.report_tiles.elapsed.text == "01:00.0", "report rate & time (%s, %s)" % [hud.report_tiles.escape_rate.text, hud.report_tiles.elapsed.text])
	check(hud.report_tiles.p50.text == "30.0s" and hud.report_tiles.p90.text == "46.0s", "report p50 / p90")
	check(hud.report_tiles.max_pinned.text == "2" and hud.report_tiles.crush.text == "3" and hud.report_tiles.stumbles.text == "3" and hud.report_tiles.escaped.text == "5 / 6", "report incidents")
	check(hud.report_floors.get_child_count() == 6, "per-floor clearance rows for 3 floors")
	check(not hud.report_delta_box.visible, "no A/B section before a baseline exists")
	check(hud.overlapping_pairs().is_empty(), "report card does not overlap any panel %s" % str(hud.overlapping_pairs()))
	hud.btn_report.pressed.emit()
	check(not hud.report_visible(), "Report button closes the card")
	hud.btn_report.pressed.emit()
	check(hud.report_visible(), "Report button reopens the card anytime")
	hud.btn_baseline.pressed.emit()
	check(not sc.baseline.is_empty() and near(float(sc.baseline.elapsed_s), 60.0), "Save as Baseline stores the run snapshot")
	check(hud.report_delta_box.visible and hud.delta_chips.size() == 6, "A/B delta section appears once a baseline is saved")
	var neutral := true
	for c in hud.delta_chips:
		if int(c.trend) != 0:
			neutral = false
	check(neutral, "identical run shows neutral deltas")
	for f in bad_run_frames():
		f[0]["sim_id"] = sim_id
		sc.on_frame(f[0], f[1])
	await frames(2)
	check(hud.report_visible() and hud.chip_text(hud.report_status_chip) == "COMPLETE", "second run auto-opens its report")
	check(hud.report_delta_text.text == "vs Baseline: +20.0s slower, +1 crush incidents, -16.7% escaped, +2 stumbles", "A/B sentence: %s" % hud.report_delta_text.text)
	var colors := {}
	for c in hud.delta_chips:
		colors[c.key] = c.color
	check(colors.get("time_s") == HudScript.C_CRIMSON and colors.get("crush") == HudScript.C_CRIMSON and colors.get("escaped_pct") == HudScript.C_CRIMSON and colors.get("stumbles") == HudScript.C_CRIMSON and colors.get("max_pinned") == HudScript.C_CRIMSON, "regressions are crimson")
	check(colors.get("p90_s") == HudScript.C_EMERALD, "the faster p90 (-4.0 s) is emerald")
	hud.baseline_clear_requested.emit()
	check(sc.baseline.is_empty() and not hud.report_delta_box.visible, "Clear Baseline removes the A/B section")
	sc.handle_input(key_event(KEY_ESCAPE))
	check(not hud.report_visible(), "Esc closes the report")
	sc.begin_run()
	print("PASS 4b/6 report card auto-shows on completion, toggles anytime, Save as Baseline + colour-coded A/B deltas")


func test_overlays(m) -> void:
	var sc = m.sim_client
	var hud = sc.hud
	var ov = sc.overlays
	sc.begin_run()
	var top: int = m.levels.size() - 1
	sc.apply_floor(top)
	hud.btn_heatmap.pressed.emit()
	check(sc.heatmap_enabled and ov.heat_enabled and ov.heat_root.visible and hud.btn_heatmap.text == "Heatmap: ON", "Heatmap toggle turns the overlay on")
	check(ov.heat_floors.size() == m.levels.size() and ov.heat_instance_total() > 50, "floor-aligned MultiMesh cells built (%d cells)" % ov.heat_instance_total())
	var mmi0: MultiMeshInstance3D = ov.heat_floors[0].mmi
	check(mmi0.multimesh.use_colors and mmi0.multimesh.instance_count == ov.heat_floors[0].cells.size(), "heat cells use per-instance colours")
	var a1: Vector2 = sc.floor_anchor(1)
	var crowd := []
	for i in 8:
		crowd.append(agent_row(i, a1 + Vector2(cos(float(i)) * 0.1, sin(float(i)) * 0.1), 1))
	crowd.append(agent_row(9, sc.floor_anchor(0), 0))
	send_frame(m, 2.0, crowd)
	await frames(2)
	ov.update_density(sc.density_samples(), 30.0)
	check(ov.max_density >= EvacOverlays.DENSITY_CRIT and ov.max_density_floor == 1, "dense cluster detected on F2 (%.2f p/m2)" % ov.max_density)
	var hot: Color = ov.heat_color_at(1, a1)
	check(hot.r > 0.8 and hot.g < 0.45 and hot.a > 0.5, "crowded cell tinted red (%s)" % str(hot))
	var lone: Color = ov.heat_color_at(0, sc.floor_anchor(0))
	check(lone.b > lone.r and lone.a > 0.0, "a lone agent's cell is blue (%s)" % str(lone))
	check(near(ov.heat_color_at(1, a1 + Vector2(30.0, 30.0)).a, 0.0), "empty cells are transparent")
	check(near(EvacOverlays.ramp(0.0).b, 0.95) and EvacOverlays.ramp(0.34).g > 0.8 and EvacOverlays.ramp(0.67).r > 0.9 and EvacOverlays.ramp(1.0).r > 0.9 and EvacOverlays.ramp(1.0).g < 0.2, "ramp blue -> cyan -> yellow -> red")
	sc.apply_floor(0)
	await frames(1)
	check(ov.heat_floors[0].mmi.visible and not ov.heat_floors[1].mmi.visible, "heatmap respects the floor cutaway")
	sc.apply_floor(top)
	await frames(1)
	check(ov.heat_floors[1].mmi.visible, "heatmap reappears with all floors")
	sc.handle_input(key_event(KEY_G))
	check(not sc.heatmap_enabled and not ov.heat_root.visible and hud.btn_heatmap.text == "Heatmap: OFF", "G toggles the heatmap off")
	sc.handle_input(key_event(KEY_G))
	check(sc.heatmap_enabled and ov.heat_root.visible, "G toggles the heatmap on")
	hud.btn_heatmap.pressed.emit()
	check(not ov.heat_root.visible, "Heatmap button hides it again")
	hud.btn_trails.pressed.emit()
	check(sc.trails_enabled and ov.trail_instance.visible and hud.btn_trails.text == "Trails: ON", "Trails toggle turns path trails on")
	sc.select_slot(0)
	var walker := a1
	for k in 14:
		walker += Vector2(0.4, 0.05)
		var rows := [agent_row(0, walker, 1), agent_row(1, a1 + Vector2(0.0, 0.4 * float(k)), 1)]
		send_frame(m, 3.0 + float(k) * 0.1, rows)
		await settle_puppets(sc)
	ov.rebuild_trails(sc.shown_floors(), sc.selected_slot)
	check(ov.trails.has(0) and ov.trails[0].pts.size() >= 5, "ring buffer recorded the walk (%d pts)" % (ov.trails[0].pts.size() if ov.trails.has(0) else 0))
	check(ov.trail_vertex_count > 0 and ov.trail_vertex_count % 6 == 0, "ribbon triangles built (%d verts)" % ov.trail_vertex_count)
	check(ov.trail_alpha_min < 0.1 and ov.trail_alpha_max > 0.8, "trail alpha fades from tail to head (%.2f..%.2f)" % [ov.trail_alpha_min, ov.trail_alpha_max])
	check(ov.trail_selected_vertices > 0 and ov.trail_selected_vertices < ov.trail_vertex_count, "selected agent's trail is emphasised")
	for i in 60:
		ov.record_trail(7, Vector3(float(i) * 0.3, 0.0, 0.0), 0, Color.WHITE)
	check(ov.trails[7].pts.size() == EvacOverlays.TRAIL_POINTS, "trail ring buffer is capped at %d points" % EvacOverlays.TRAIL_POINTS)
	ov.trails.erase(7)
	sc.apply_floor(0)
	ov.rebuild_trails(sc.shown_floors(), sc.selected_slot)
	check(ov.trail_vertex_count == 0, "trails on hidden floors are culled by the cutaway")
	sc.apply_floor(top)
	sc.handle_input(key_event(KEY_P))
	check(not sc.trails_enabled and not ov.trail_instance.visible and hud.btn_trails.text == "Trails: OFF", "P toggles trails off")
	print("PASS 5/6 overlays: MultiMesh density heatmap (blue->red, cutaway aware) and fading selected-emphasis path trails")


func test_camera_and_toast(m) -> void:
	var sc = m.sim_client
	var hud = sc.hud
	var cam = m.cam
	var area: Rect2 = m.building_area()
	cam.pivot = Vector3(area.position.x - 30.0, 0.0, area.position.y - 30.0)
	cam.distance = 5.0
	cam.apply_transform()
	sc.handle_input(key_event(KEY_HOME))
	check(cam.is_flying(), "Home starts a smooth camera flight")
	await process_frame
	var mid: Vector3 = cam.pivot
	check(mid.distance_to(Vector3(area.get_center().x, 0.0, area.get_center().y)) > 0.5, "flight is interpolated, not a jump")
	await wait_until(func(): return not cam.is_flying())
	var y_mid := (float(m.levels[0]) + float(m.levels[-1]) + 3.0) * 0.5
	check(not cam.is_flying() and cam.pivot.distance_to(Vector3(area.get_center().x, y_mid, area.get_center().y)) < 0.01, "Home frames the building centre")
	check(near(cam.distance, cam.frame_distance(area, float(m.levels[-1]) + 3.0 - float(m.levels[0]) + 3.0), 0.01) and near(cam.pitch, -48.0, 0.01), "Home zooms to fit the whole building")
	var corners_ok := true
	for c in [area.position, area.end, Vector2(area.position.x, area.end.y), Vector2(area.end.x, area.position.y)]:
		for y in [float(m.levels[0]), float(m.levels[-1])]:
			if not cam.is_position_in_frustum(Vector3(c.x, y, c.y)):
				corners_ok = false
	check(corners_ok, "every building corner is in view after Home")
	cam.distance = 3.0
	hud.btn_home.pressed.emit()
	check(cam.is_flying(), "Home pill frames the building too")
	await wait_until(func(): return not cam.is_flying())
	sc.state = "running"
	sc.begin_run()
	var spot: Vector2 = sc.floor_anchor(0)
	sc.apply_floor(0)
	send_frame(m, 1.0, [agent_row(4, spot, 0), agent_row(6, spot + Vector2(5.0, 0.0), 0)])
	await settle_puppets(sc)
	var body: Node3D = sc.puppets[4].body
	cam.top_down = false
	cam.following = false
	cam.pivot = body.global_position
	cam.yaw = 10.0
	cam.pitch = -70.0
	cam.distance = 10.0
	cam.apply_transform()
	await process_frame
	cam.apply_transform()
	var screen: Vector2 = cam.unproject_position(body.global_position)
	sc.selected_slot = -1
	cam._unhandled_input(mouse_button(screen, true))
	cam._unhandled_input(mouse_button(screen, false))
	check(sc.selected_slot == 4 and not cam.is_flying(), "single click selects without flying")
	cam._unhandled_input(mouse_button(screen, true, true))
	cam._unhandled_input(mouse_button(screen, false))
	check(cam.is_flying() and cam.fly_node == body and sc.selected_slot == 4, "double-click flies to the agent")
	await wait_until(func(): return not cam.is_flying())
	await process_frame
	check(cam.following and cam.target == body and near(cam.distance, 7.5, 0.01) and near(cam.pitch, -32.0, 0.01), "after the flight the camera follows the agent")
	ui_tick(m)
	check(sc.camera_mode() == "follow" and hud.btn_cam_follow.theme_type_variation == "PillActive", "camera mode pill shows Follow")
	hud.force_hud_size(Vector2(1600, 900))
	hud.show_toast("Baseline saved: 83.3% escaped in 01:00.0", "good")
	check(hud.toast_panel.visible and hud.toast.text.begins_with("Baseline saved"), "toast shows text")
	var b: Vector2 = hud.center_bounds()
	var tr := Rect2(hud.toast_panel.position, hud.toast_panel.size)
	check(absf(tr.get_center().x - (b.x + b.y) * 0.5) < 1.5 and tr.end.y <= 900.0 - HudScript.EDGE_MARGIN + 0.01 and tr.position.y > 800.0, "toast sits bottom-centre between the docks (%s)" % str(tr))
	check(hud.overlapping_pairs().is_empty(), "toast never overlaps other panels %s" % str(hud.overlapping_pairs()))
	await create_timer(HudScript.TOAST_SECONDS + 0.4).timeout
	await process_frame
	check(not hud.toast_panel.visible and hud.toast_panel.modulate.a < 0.01, "toast auto-fades")
	check(not hud.help_panel.visible, "shortcut sheet starts closed")
	sc.handle_input(key_event(KEY_F1))
	check(hud.help_panel.visible, "F1 opens the shortcut sheet")
	var txt: String = hud.controls_text()
	var missing := []
	for needle in ["CAMERA", "FIRST-PERSON", "PROP EDITING", "OVERLAYS & UI", "Home", "Double-click agent", "Shift", "Esc / V", "R / Shift+R", "W / S", "Del / Backspace", "C", "F1 / K", "G", "P"]:
		if not txt.contains(needle):
			missing.append(needle)
	check(missing.is_empty(), "shortcut sheet documents camera, first-person, prop editing and overlays (missing %s)" % str(missing))
	check(hud.overlapping_pairs().is_empty(), "shortcut sheet fits between the docks")
	sc.handle_input(key_event(KEY_F1))
	check(not hud.help_panel.visible, "F1 closes the shortcut sheet")
	hud.force_hud_size(Vector2(1920, 1080))
	print("PASS 6/6 camera QoL: smooth Home framing, double-click fly & follow, bottom-centre auto-fading toasts, F1 shortcut sheet")
