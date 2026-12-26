import sys

p = sys.argv[1]
s = open(p).read()


def rep(old, new, count=1):
    global s
    assert s.count(old) == count, (old[:80], s.count(old))
    s = s.replace(old, new)


rep("signal glb_import_requested(path: String)\n", "signal glb_import_requested(path: String)\nsignal hazard_requested(kind: String, options: Dictionary)\n")
rep("var last_vis_size := Vector2.ZERO\n", """var last_vis_size := Vector2.ZERO
var btn_quake := Button.new()
var btn_flood := Button.new()
var btn_bomb_center := Button.new()
var btn_bomb_click := Button.new()
var btn_threat := Button.new()
var btn_clear_hazards := Button.new()
var hazard_status := Label.new()
var hazard_panel := PanelContainer.new()
var hazard_label := Label.new()
var hazard_preset_buttons := {}
var bomb_targeting := false
var flood_on := false
var threat_on := false
var last_hazard_text := ""
""")
rep("""		["Furnished+Signs", "furnished_signs", "Place tables, chairs, lamps, and readable EXIT signs"],
	]:
		var b := Button.new()
		style_button(b, spec[0], spec[2], Vector2(124, 24))
		var pname: String = spec[1]
		b.pressed.connect(func(): preset_requested.emit(pname))
		p_grid.add_child(b)
	tools_box.add_child(p_grid)
""", """		["Furnished+Signs", "furnished_signs", "Place tables, chairs, lamps, and readable EXIT signs"],
		["Earthquake", "earthquake", "Agents on every floor, strong earthquake with falling rubble and camera shake"],
		["Rising Flood", "rising_flood", "Crowded lower floors, rising flood submerges exits and forces agents upstairs"],
		["Bomb Blast", "bomb_blast", "Blast near an exit: knockback, smoke, rubble and blocked doorways"],
		["Active Threat", "active_threat", "Armed attacker patrols and chases evacuees, who flee on sight"],
	]:
		var b := Button.new()
		style_button(b, spec[0], spec[2], Vector2(124, 24))
		var pname: String = spec[1]
		b.pressed.connect(func(): preset_requested.emit(pname))
		p_grid.add_child(b)
		if pname in ["earthquake", "rising_flood", "bomb_blast", "active_threat"]:
			hazard_preset_buttons[pname] = b
	tools_box.add_child(p_grid)
	build_hazard_controls()
""")
rep("""func build_timer_banner(style: StyleBoxFlat) -> void:""", """func build_hazard_controls() -> void:
	var h_r4 := Label.new()
	h_r4.text = "ROUND 4 HAZARDS"
	style_label(h_r4, 11, HEADER_COLOR)
	tools_box.add_child(h_r4)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 4)
	grid.add_theme_constant_override("v_separation", 4)
	style_button(btn_quake, "Earthquake", "Trigger an earthquake: decaying seismic waves, falling rubble, panic & stumbles", Vector2(124, 24))
	btn_quake.pressed.connect(func(): hazard_requested.emit("quake", {"intensity": 0.8, "duration": 12.0}))
	style_button(btn_flood, "Rising Flood", "Start / stop a rising flood from the lowest floor", Vector2(124, 24))
	btn_flood.pressed.connect(func(): hazard_requested.emit("flood", {"action": "stop" if flood_on else "start", "rate": 0.14, "max_height": 3.0}))
	style_button(btn_bomb_center, "Bomb: Center", "Detonate a bomb at the middle of the shown floor", Vector2(124, 24))
	btn_bomb_center.pressed.connect(func(): hazard_requested.emit("bomb", {"radius": 4.0, "block_doors": true}))
	style_button(btn_bomb_click, "Bomb: Click", "Arm click-to-detonate: next left click on the shown floor detonates (Esc cancels)", Vector2(124, 24))
	btn_bomb_click.pressed.connect(func(): hazard_requested.emit("bomb_target", {"enabled": not bomb_targeting}))
	style_button(btn_threat, "Active Threat", "Spawn / clear an armed attacker on the shown floor", Vector2(124, 24))
	btn_threat.pressed.connect(func(): hazard_requested.emit("threat", {"action": "clear" if threat_on else "spawn"}))
	style_button(btn_clear_hazards, "Clear Hazards", "Remove all Round 4 hazards, rubble and blockages", Vector2(124, 24))
	btn_clear_hazards.pressed.connect(func(): hazard_requested.emit("clear", {}))
	for b in [btn_quake, btn_flood, btn_bomb_center, btn_bomb_click, btn_threat, btn_clear_hazards]:
		grid.add_child(b)
	tools_box.add_child(grid)
	hazard_status.text = "Hazards: none  |  window escapes 0"
	style_label(hazard_status, 10, Color(1.0, 0.86, 0.55))
	hazard_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hazard_status.custom_minimum_size = Vector2(252, 0)
	tools_box.add_child(hazard_status)
	hazard_panel.add_theme_stylebox_override("panel", panel_style(Color(0.10, 0.03, 0.02, 0.72), 6, Color(1.0, 0.42, 0.22, 0.7)))
	hazard_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hazard_panel.focus_mode = Control.FOCUS_NONE
	style_label(hazard_label, 12, Color(1.0, 0.82, 0.62))
	hazard_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hazard_panel.add_child(hazard_label)
	hazard_panel.visible = false
	root.add_child(hazard_panel)


func set_bomb_targeting(enabled: bool) -> void:
	bomb_targeting = enabled
	btn_bomb_click.text = "Bomb: ARMED" if enabled else "Bomb: Click"
	btn_bomb_click.add_theme_stylebox_override("normal", button_style(Color(0.55, 0.20, 0.06, 0.85), Color(1.0, 0.55, 0.2, 0.9)) if enabled else btn_normal_style)


func set_hazard_status(snap: Dictionary) -> void:
	var st: Dictionary = snap.get("stats", {})
	var flood_snap: Dictionary = snap.get("flood", {})
	var threat_snap: Dictionary = snap.get("threat", {})
	flood_on = bool(flood_snap.get("active", false)) and bool(flood_snap.get("rising", false))
	threat_on = bool(threat_snap.get("active", false))
	btn_flood.text = "Flood: STOP" if flood_on else "Rising Flood"
	btn_threat.text = "Threat: CLEAR" if threat_on else "Active Threat"
	var status := str(snap.get("status", "Hazards: none"))
	var escapes := int(st.get("window_escapes", 0))
	hazard_status.text = "%s  |  window escapes %d  sheltered %d  threat hits %d  quake stumbles %d  blast KOs %d" % [status, escapes,
		int(st.get("flood_sheltered", 0)), int(st.get("threat_incidents", 0)), int(st.get("quake_stumbles", 0)), int(st.get("blast_knockdowns", 0))]
	var banner := status if status != "Hazards: none" else ""
	if banner != "" or escapes > 0:
		banner = "%s%sWindow escapes: %d" % [banner, "  |  " if banner != "" else "", escapes]
	if banner != last_hazard_text:
		last_hazard_text = banner
		hazard_label.text = banner
		hazard_panel.visible = banner != ""
		place_hazard_panel()
		if tools_panel.visible:
			place_tools()


func place_hazard_panel() -> void:
	if not hazard_panel.visible:
		return
	hazard_panel.reset_size()
	var y := EDGE_MARGIN
	if timer_panel.visible:
		y = timer_panel.position.y + timer_panel.size.y + 4.0
	hazard_panel.position = Vector2(maxf(EDGE_MARGIN, (hud_size.x - hazard_panel.size.x) * 0.5), y)


func build_timer_banner(style: StyleBoxFlat) -> void:""")
rep("""	place_timer()
	place_help()
	place_stamina()""", """	place_timer()
	place_hazard_panel()
	place_help()
	place_stamina()""")
rep("""		timer_label.add_theme_color_override("font_color", col)
	place_timer()
""", """		timer_label.add_theme_color_override("font_color", col)
	place_timer()
	place_hazard_panel()
""")
rep("""			{"title": "SIM & VIEW", "rows": [""", """			{"title": "ROUND 4 HAZARDS", "rows": [
				["Tools", "quake/flood/bomb/threat"],
				["Bomb: Click", "LMB detonates (Esc)"],
			]},
			{"title": "SIM & VIEW", "rows": [""")
open(p, "w").write(s)
print("ok")
