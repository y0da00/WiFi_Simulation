extends CanvasLayer

signal floor_up_pressed
signal floor_down_pressed
signal floor_top_pressed
signal floor_bottom_pressed
signal floor_follow_pressed
signal spawn_popup_confirmed(counts: Dictionary, weights: Array, replace_existing: bool)
signal exit_toggle_requested(exit_index: int)
signal time_limit_requested(seconds: float)
signal place_prop_requested(kind: String)
signal clear_props_requested
signal preset_requested(name: String)
signal ignite_fire_requested
signal clear_fire_requested
signal memory_loss_toggled(enabled: bool)
signal first_person_toggled
signal lighting_toggled(enabled: bool)
signal attention_toggled(enabled: bool)
signal glb_import_requested(path: String)
signal hazard_requested(kind: String, options: Dictionary)

const TOAST_SECONDS = 2.5
const EDGE_MARGIN = 8.0
const PANEL_MARGIN = 5
const FONT_SIZE = 11
const CONTROLS_FONT_SIZE = 10
const CONTROLS_COL_SEP = 12
const CONTROLS_ROW_SEP = 6
const STAMINA_FONT_SIZE = 12
const TOAST_FONT_SIZE = 12
const SUMMARY_FONT_SIZE = 13
const TEXT_COLOR = Color(0.95, 0.97, 1.0)
const HEADER_COLOR = Color(0.62, 0.84, 1.0)
const SHADOW_COLOR = Color(0.0, 0.0, 0.0, 0.88)

static var controls_open := true

var root := Control.new()
var stats_panel := PanelContainer.new()
var stats_scroll := ScrollContainer.new()
var stats := Label.new()
var btn_controls := Button.new()
var btn_tools := Button.new()
var tools_panel := PanelContainer.new()
var tools_scroll := ScrollContainer.new()
var tools_box := VBoxContainer.new()
var exits_box := HFlowContainer.new()
var timer_panel := PanelContainer.new()
var timer_label := Label.new()
var spawn_popup := PanelContainer.new()
var spawn_floors_box := VBoxContainer.new()
var spawn_spinners := []
var spawn_total_label := Label.new()
var spin_yellow := SpinBox.new()
var spin_green := SpinBox.new()
var spin_red := SpinBox.new()
var spawn_replace_check := CheckBox.new()
var tools_expanded := false
var last_exit_count := -1
var last_blocked_exits := []
var btn_mem_loss := Button.new()
var btn_fp := Button.new()
var btn_lighting := Button.new()
var btn_attention := Button.new()
var attention_state := false
var glb_path_input := LineEdit.new()
var mem_loss_state := false
var lighting_state := true
var help_panel := PanelContainer.new()
var help_scroll := ScrollContainer.new()
var help_content := VBoxContainer.new()
var help := Label.new()
var controls_grid := GridContainer.new()
var controls_cols := []
var using_structured_help := false
var legend_panel := PanelContainer.new()
var legend_box := VBoxContainer.new()
var legend_rows := GridContainer.new()
var floor_panel := PanelContainer.new()
var floor_box := VBoxContainer.new()
var floor_label := Label.new()
var btn_up := Button.new()
var btn_down := Button.new()
var btn_top := Button.new()
var btn_bottom := Button.new()
var btn_follow := Button.new()
var summary_panel := PanelContainer.new()
var summary_scroll := ScrollContainer.new()
var summary := Label.new()
var toast := Label.new()
var hint := Label.new()
var hint_panel := PanelContainer.new()
var stamina_panel := PanelContainer.new()
var stamina_box := VBoxContainer.new()
var stamina_label := Label.new()
var stamina_bar := ProgressBar.new()
var stamina_fill := StyleBoxFlat.new()
var btn_normal_style := StyleBoxFlat.new()
var btn_hover_style := StyleBoxFlat.new()
var btn_pressed_style := StyleBoxFlat.new()
var btn_follow_active_style := StyleBoxFlat.new()
var btn_controls_active_style := StyleBoxFlat.new()
var toast_left := 0.0
var mono := SystemFont.new()
var hud_size := Vector2(1152.0, 648.0)
var last_win_size := Vector2i.ZERO
var last_vis_size := Vector2.ZERO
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


func _ready() -> void:
	layer = 20
	process_mode = Node.PROCESS_MODE_ALWAYS
	mono.font_names = PackedStringArray(["DejaVu Sans Mono", "Liberation Mono", "Noto Sans Mono", "Monospace"])
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.focus_mode = Control.FOCUS_NONE
	add_child(root)
	var style = panel_style(Color(0.04, 0.05, 0.08, 0.60), PANEL_MARGIN, Color(0.36, 0.44, 0.54, 0.42))
	var summary_style = panel_style(Color(0.04, 0.05, 0.08, 0.64), 10, Color(0.42, 0.50, 0.62, 0.52))
	var nav_style = panel_style(Color(0.04, 0.05, 0.08, 0.62), PANEL_MARGIN, Color(0.36, 0.44, 0.54, 0.46))
	init_button_styles()
	for panel in [stats_panel, help_panel, legend_panel]:
		panel.add_theme_stylebox_override("panel", style)
		panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		panel.focus_mode = Control.FOCUS_NONE
		root.add_child(panel)
	help_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	summary_panel.add_theme_stylebox_override("panel", summary_style)
	summary_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	summary_panel.focus_mode = Control.FOCUS_NONE
	summary_panel.visible = false
	root.add_child(summary_panel)
	style_label(stats, FONT_SIZE)
	style_label(help, CONTROLS_FONT_SIZE)
	style_label(summary, SUMMARY_FONT_SIZE)
	configure_scroll(stats_scroll)
	stats_scroll.add_child(stats)
	stats_panel.add_child(stats_scroll)
	configure_scroll(help_scroll)
	help_scroll.mouse_filter = Control.MOUSE_FILTER_PASS
	help_content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	controls_grid.columns = 2
	controls_grid.add_theme_constant_override("h_separation", CONTROLS_COL_SEP)
	controls_grid.add_theme_constant_override("v_separation", CONTROLS_ROW_SEP)
	controls_grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	help.visible = false
	help_content.add_child(controls_grid)
	help_content.add_child(help)
	help_scroll.add_child(help_content)
	help_panel.add_child(help_scroll)
	style_button(btn_controls, "Controls", "Show/hide controls (K / F1)", Vector2(76, 22))
	btn_controls.pressed.connect(toggle_help)
	root.add_child(btn_controls)
	set_controls(default_controls())
	help_panel.visible = controls_open
	update_controls_button()
	configure_scroll(summary_scroll)
	summary_scroll.add_child(summary)
	summary_panel.add_child(summary_scroll)
	legend_box.add_theme_constant_override("separation", 2)
	legend_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	legend_rows.columns = 2
	legend_rows.add_theme_constant_override("h_separation", 10)
	legend_rows.add_theme_constant_override("v_separation", 2)
	legend_rows.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var title = legend_label("LEGEND  (L hide)")
	title.add_theme_color_override("font_color", HEADER_COLOR)
	legend_box.add_child(title)
	legend_box.add_child(legend_rows)
	legend_panel.add_child(legend_box)
	legend_panel.visible = false
	build_floor_nav(nav_style)
	stamina_panel.add_theme_stylebox_override("panel", style)
	stamina_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stamina_panel.focus_mode = Control.FOCUS_NONE
	style_label(stamina_label, STAMINA_FONT_SIZE)
	stamina_bar.custom_minimum_size = Vector2(210, 10)
	stamina_bar.min_value = 0.0
	stamina_bar.max_value = 1.0
	stamina_bar.step = 0.001
	stamina_bar.show_percentage = false
	stamina_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var back = StyleBoxFlat.new()
	back.bg_color = Color(0.10, 0.12, 0.16, 0.62)
	back.set_corner_radius_all(3)
	stamina_fill.bg_color = Color(0.2, 0.82, 0.34)
	stamina_fill.set_corner_radius_all(3)
	stamina_bar.add_theme_stylebox_override("background", back)
	stamina_bar.add_theme_stylebox_override("fill", stamina_fill)
	stamina_box.add_theme_constant_override("separation", 3)
	stamina_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stamina_box.add_child(stamina_label)
	stamina_box.add_child(stamina_bar)
	stamina_panel.add_child(stamina_box)
	stamina_panel.visible = false
	root.add_child(stamina_panel)
	toast.add_theme_font_override("font", mono)
	toast.add_theme_font_size_override("font_size", TOAST_FONT_SIZE)
	toast.add_theme_color_override("font_color", TEXT_COLOR)
	toast.add_theme_color_override("font_outline_color", Color.BLACK)
	toast.add_theme_constant_override("outline_size", 4)
	toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	toast.focus_mode = Control.FOCUS_NONE
	root.add_child(toast)
	hint_panel.add_theme_stylebox_override("panel", panel_style(Color(0.04, 0.05, 0.08, 0.72), 6, Color(1.0, 0.85, 0.2, 0.55)))
	hint_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hint_panel.focus_mode = Control.FOCUS_NONE
	hint_panel.visible = false
	hint.add_theme_font_override("font", mono)
	hint.add_theme_font_size_override("font_size", TOAST_FONT_SIZE)
	hint.add_theme_color_override("font_color", Color(1.0, 0.93, 0.62))
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hint.focus_mode = Control.FOCUS_NONE
	hint_panel.add_child(hint)
	root.add_child(hint_panel)
	build_tools_drawer(style)
	build_timer_banner(style)
	build_spawn_popup(summary_style)
	var vp = get_viewport()
	if vp != null:
		vp.size_changed.connect(update_scale)
	update_scale()
	call_deferred("update_scale")


func style_label(label: Label, font_size: int, color := TEXT_COLOR) -> void:
	label.add_theme_font_override("font", mono)
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_shadow_color", SHADOW_COLOR)
	label.add_theme_constant_override("shadow_offset_x", 1)
	label.add_theme_constant_override("shadow_offset_y", 1)
	label.add_theme_constant_override("line_spacing", 0)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.focus_mode = Control.FOCUS_NONE


func default_controls() -> Array:
	return [
		[
			{"title": "MOUSE", "rows": [
				["LMB drag", "pan (grab world)"],
				["LMB click", "select / place"],
				["RMB drag", "orbit camera"],
				["Shift+RMB", "pan camera"],
				["Wheel", "zoom"],
				["MMB click", "remove agent"],
			]},
			{"title": "CAMERA", "rows": [
				["WASD", "fly (Shift fast)"],
				["E / Q", "up / down"],
				["F / R / T", "follow/reset/top"],
			]},
			{"title": "OBJECTS & BUILDING", "rows": [
				["LMB object", "select / drag"],
				["W / S", "object floor"],
				["R/Shift+R", "turn 15 deg"],
				["Del / Bksp", "remove object"],
				["Tools props", "LMB place, RMB/Esc"],
				["C", "toggle ceilings"],
			]},
		],
		[
			{"title": "AGENTS & FLOORS", "rows": [
				["X + LMB", "place agent"],
				["Shift+X", "add all floors"],
				["Delete", "remove agent"],
				["Tab / N", "next (Shift prev)"],
				["1-9", "show floor"],
				["PgUp/PgDn", "floor up / down"],
				["0", "floor follows"],
			]},
			{"title": "ROUND 4 HAZARDS", "rows": [
				["Tools", "quake/flood/bomb/threat"],
				["Bomb: Click", "LMB detonates (Esc)"],
			]},
			{"title": "SIM & VIEW", "rows": [
				["Space", "pause / resume"],
				["+ / -", "sim speed"],
				["Enter", "reset / restart"],
				["M", "cycle driver"],
				["V", "1st person (Esc)"],
				["P / V / G", "route/rays/map"],
				["L / H", "legend / HUD"],
				["K / F1", "toggle controls"],
				["Esc", "cancel / back"],
			]},
		],
	]


func set_controls(columns_data: Array) -> void:
	for child in controls_grid.get_children():
		controls_grid.remove_child(child)
		child.queue_free()
	controls_cols.clear()
	for col_sections in columns_data:
		var col = VBoxContainer.new()
		col.add_theme_constant_override("separation", 4)
		col.mouse_filter = Control.MOUSE_FILTER_IGNORE
		for sec in col_sections:
			var sec_box = VBoxContainer.new()
			sec_box.add_theme_constant_override("separation", 1)
			sec_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
			var hdr = Label.new()
			hdr.text = str(sec["title"])
			style_label(hdr, CONTROLS_FONT_SIZE, HEADER_COLOR)
			sec_box.add_child(hdr)
			var lines = []
			for row in sec["rows"]:
				lines.append("%-10s %s" % [str(row[0]), str(row[1])])
			var body = Label.new()
			body.text = "\n".join(lines)
			style_label(body, CONTROLS_FONT_SIZE)
			sec_box.add_child(body)
			col.add_child(sec_box)
		controls_grid.add_child(col)
		controls_cols.append(col)
	controls_grid.visible = true
	help.visible = false
	using_structured_help = true
	if help_panel.visible:
		place_help()


func update_controls_button() -> void:
	btn_controls.add_theme_stylebox_override("normal", btn_controls_active_style if help_panel.visible else btn_normal_style)


func configure_scroll(scroll: ScrollContainer) -> void:
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	scroll.follow_focus = false
	scroll.focus_mode = Control.FOCUS_NONE
	scroll.mouse_filter = Control.MOUSE_FILTER_IGNORE


func init_button_styles() -> void:
	btn_normal_style = button_style(Color(0.10, 0.13, 0.18, 0.62), Color(0.38, 0.46, 0.56, 0.68))
	btn_hover_style = button_style(Color(0.18, 0.24, 0.33, 0.78), Color(0.58, 0.72, 0.88, 0.88))
	btn_pressed_style = button_style(Color(0.07, 0.10, 0.14, 0.78), Color(0.45, 0.55, 0.68, 0.88))
	btn_follow_active_style = button_style(Color(0.10, 0.34, 0.20, 0.72), Color(0.28, 0.78, 0.42, 0.88))
	btn_controls_active_style = button_style(Color(0.12, 0.24, 0.38, 0.72), Color(0.42, 0.70, 0.96, 0.88))


func button_style(bg: Color, border: Color) -> StyleBoxFlat:
	var s = StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(1)
	s.set_corner_radius_all(3)
	s.content_margin_left = 6
	s.content_margin_right = 6
	s.content_margin_top = 2
	s.content_margin_bottom = 2
	return s


func style_button(btn: Button, text: String, tip: String, min_size: Vector2) -> void:
	btn.text = text
	btn.tooltip_text = tip
	btn.custom_minimum_size = min_size
	btn.mouse_filter = Control.MOUSE_FILTER_STOP
	btn.focus_mode = Control.FOCUS_NONE
	btn.add_theme_font_override("font", mono)
	btn.add_theme_font_size_override("font_size", FONT_SIZE)
	btn.add_theme_color_override("font_color", TEXT_COLOR)
	btn.add_theme_color_override("font_hover_color", Color.WHITE)
	btn.add_theme_color_override("font_pressed_color", TEXT_COLOR)
	btn.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.65))
	btn.add_theme_constant_override("outline_size", 1)
	btn.add_theme_stylebox_override("normal", btn_normal_style)
	btn.add_theme_stylebox_override("hover", btn_hover_style)
	btn.add_theme_stylebox_override("pressed", btn_pressed_style)


func build_floor_nav(nav_style: StyleBoxFlat) -> void:
	floor_panel.add_theme_stylebox_override("panel", nav_style)
	floor_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	floor_panel.focus_mode = Control.FOCUS_NONE
	floor_panel.visible = false
	floor_box.add_theme_constant_override("separation", 3)
	floor_box.mouse_filter = Control.MOUSE_FILTER_PASS
	floor_label.text = "Floor 1 / 1"
	floor_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	style_label(floor_label, FONT_SIZE)
	floor_label.mouse_filter = Control.MOUSE_FILTER_PASS
	var up_row = HBoxContainer.new()
	up_row.add_theme_constant_override("separation", 3)
	up_row.mouse_filter = Control.MOUSE_FILTER_PASS
	style_button(btn_up, "▲", "Floor up (PgUp)", Vector2(54, 22))
	btn_up.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	style_button(btn_top, "Top", "Top floor", Vector2(36, 22))
	up_row.add_child(btn_up)
	up_row.add_child(btn_top)
	var down_row = HBoxContainer.new()
	down_row.add_theme_constant_override("separation", 3)
	down_row.mouse_filter = Control.MOUSE_FILTER_PASS
	style_button(btn_down, "▼", "Floor down (PgDn)", Vector2(54, 22))
	btn_down.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	style_button(btn_bottom, "Bot", "Bottom floor", Vector2(36, 22))
	down_row.add_child(btn_down)
	down_row.add_child(btn_bottom)
	style_button(btn_follow, "Follow (0)", "Follow selected agent (0)", Vector2(93, 22))
	btn_up.pressed.connect(on_up_pressed)
	btn_down.pressed.connect(on_down_pressed)
	btn_top.pressed.connect(on_top_pressed)
	btn_bottom.pressed.connect(on_bottom_pressed)
	btn_follow.pressed.connect(on_follow_pressed)
	floor_box.add_child(floor_label)
	floor_box.add_child(up_row)
	floor_box.add_child(down_row)
	floor_box.add_child(btn_follow)
	floor_panel.add_child(floor_box)
	root.add_child(floor_panel)


func on_up_pressed() -> void:
	floor_up_pressed.emit()


func on_down_pressed() -> void:
	floor_down_pressed.emit()


func on_top_pressed() -> void:
	floor_top_pressed.emit()


func on_bottom_pressed() -> void:
	floor_bottom_pressed.emit()


func on_follow_pressed() -> void:
	floor_follow_pressed.emit()


func panel_style(color: Color, margin: int, border := Color(0.0, 0.0, 0.0, 0.0)) -> StyleBoxFlat:
	var style = StyleBoxFlat.new()
	style.bg_color = color
	if border.a > 0.0:
		style.border_color = border
		style.set_border_width_all(1)
	style.set_corner_radius_all(4)
	style.set_content_margin_all(margin)
	return style


func legend_label(text: String) -> Label:
	var label = Label.new()
	label.text = text
	style_label(label, FONT_SIZE)
	return label


func update_scale() -> void:
	var vp = get_viewport()
	if vp == null:
		return
	var vis = vp.get_visible_rect().size
	if vis.x <= 0.0 or vis.y <= 0.0:
		return
	var win = get_window()
	var win_px = Vector2i(roundi(vis.x), roundi(vis.y))
	if win != null and win.size.x > 0 and win.size.y > 0:
		win_px = win.size
	last_win_size = win_px
	last_vis_size = vis
	var sx = vis.x / float(win_px.x)
	var sy = vis.y / float(win_px.y)
	var s = clamp(min(sx, sy), 0.25, 2.0)
	scale = Vector2(s, s)
	hud_size = vis / s
	root.position = Vector2.ZERO
	root.size = hud_size
	layout_panels()


func layout_panels() -> void:
	place_legend()
	place_floor_nav()
	place_controls_button()
	place_stats()
	place_tools()
	place_timer()
	place_hazard_panel()
	place_help()
	place_stamina()
	place_summary()
	place_spawn_popup()
	place_toast()
	place_hint()


func set_stats(text: String) -> void:
	if stats.text == text:
		return
	stats.text = text
	place_stats()


func set_floor_info(shown: int, total: int, auto: bool) -> void:
	if total <= 0:
		floor_panel.visible = false
		return
	floor_panel.visible = true
	floor_label.text = "Floor %d / %d" % [shown + 1, total]
	btn_follow.text = "Follow: ON" if auto else "Follow (0)"
	btn_follow.add_theme_stylebox_override("normal", btn_follow_active_style if auto else btn_normal_style)
	place_floor_nav()
	if help_panel.visible:
		place_help()


func set_stamina(value: float, text: String, color: Color, show: bool) -> void:
	stamina_panel.visible = show
	if not show:
		return
	stamina_bar.value = clamp(value, 0.0, 1.0)
	stamina_fill.bg_color = color
	stamina_label.text = "STAM %3d%%  %s" % [roundi(value * 100.0), text]
	place_stamina()


func place_stats() -> void:
	var content = stats.get_minimum_size()
	var max_w = max(160.0, min(hud_size.x * 0.44, 420.0) - float(PANEL_MARGIN * 2))
	var bottom_reserve = (legend_panel.size.y + EDGE_MARGIN) if legend_panel.visible else 0.0
	var max_h = max(80.0, hud_size.y - EDGE_MARGIN * 2.0 - bottom_reserve - float(PANEL_MARGIN * 2))
	var need_v = content.y > max_h
	var need_h = content.x > max_w
	var scroll_w = min(content.x + (14.0 if need_v else 0.0), max_w)
	var scroll_h = min(content.y + (14.0 if need_h else 0.0), max_h)
	stats_scroll.custom_minimum_size = Vector2(scroll_w, scroll_h)
	stats_scroll.mouse_filter = Control.MOUSE_FILTER_PASS if (need_v or need_h) else Control.MOUSE_FILTER_IGNORE
	stats_panel.reset_size()
	stats_panel.position = Vector2(EDGE_MARGIN, EDGE_MARGIN)


func place_controls_button() -> void:
	btn_controls.reset_size()
	btn_controls.position = Vector2(maxf(EDGE_MARGIN, hud_size.x - btn_controls.size.x - EDGE_MARGIN), EDGE_MARGIN)


func place_help() -> void:
	if not help_panel.visible:
		return
	place_controls_button()
	var top_y = btn_controls.position.y + btn_controls.size.y + 4.0
	var max_w = maxf(170.0, minf(hud_size.x * 0.48, 460.0) - float(PANEL_MARGIN * 2))
	var bottom_reserve = (floor_panel.size.y + EDGE_MARGIN) if floor_panel.visible else 0.0
	var max_h = maxf(64.0, hud_size.y - top_y - EDGE_MARGIN - bottom_reserve - float(PANEL_MARGIN * 2))
	var content: Vector2
	if using_structured_help and controls_cols.size() >= 2:
		var s0 = controls_cols[0].get_combined_minimum_size()
		var s1 = controls_cols[1].get_combined_minimum_size()
		var two_w = s0.x + s1.x + float(CONTROLS_COL_SEP)
		var use_two = two_w <= max_w and hud_size.x >= 780.0
		controls_grid.columns = 2 if use_two else 1
		if use_two:
			content = Vector2(two_w, maxf(s0.y, s1.y))
		else:
			content = Vector2(maxf(s0.x, s1.x), s0.y + s1.y + float(CONTROLS_ROW_SEP))
	elif using_structured_help:
		controls_grid.columns = 1
		content = controls_grid.get_combined_minimum_size()
	else:
		content = help.get_minimum_size()
	var need_v = content.y > max_h
	var need_h = content.x > max_w
	var scroll_w = minf(content.x + (14.0 if need_v else 0.0), max_w)
	var scroll_h = minf(content.y + (14.0 if need_h else 0.0), max_h)
	help_scroll.custom_minimum_size = Vector2(scroll_w, scroll_h)
	help_scroll.mouse_filter = Control.MOUSE_FILTER_STOP if (need_v or need_h) else Control.MOUSE_FILTER_PASS
	help_panel.reset_size()
	help_panel.position = Vector2(maxf(EDGE_MARGIN, hud_size.x - help_panel.size.x - EDGE_MARGIN), top_y)


func place_floor_nav() -> void:
	if not floor_panel.visible:
		return
	floor_panel.reset_size()
	floor_panel.position = Vector2(
		max(EDGE_MARGIN, hud_size.x - floor_panel.size.x - EDGE_MARGIN),
		max(EDGE_MARGIN, hud_size.y - floor_panel.size.y - EDGE_MARGIN)
	)


func place_stamina() -> void:
	if not stamina_panel.visible:
		return
	stamina_panel.reset_size()
	var max_x = max(EDGE_MARGIN, hud_size.x - stamina_panel.size.x - EDGE_MARGIN)
	stamina_panel.position = Vector2(clamp((hud_size.x - stamina_panel.size.x) * 0.5, EDGE_MARGIN, max_x), EDGE_MARGIN)


func set_help(text: String) -> void:
	help.text = text
	controls_grid.visible = false
	help.visible = true
	using_structured_help = false
	if help_panel.visible:
		place_help()


func set_legend(entries: Array) -> void:
	for child in legend_rows.get_children():
		child.queue_free()
	for entry in entries:
		var row = HBoxContainer.new()
		row.add_theme_constant_override("separation", 5)
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var swatch = ColorRect.new()
		swatch.custom_minimum_size = Vector2(10, 10)
		swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		swatch.color = entry["color"]
		swatch.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var label = legend_label(entry["label"])
		row.add_child(swatch)
		row.add_child(label)
		legend_rows.add_child(row)
	legend_panel.visible = true
	call_deferred("layout_panels")


func toggle_help() -> void:
	controls_open = not help_panel.visible
	help_panel.visible = controls_open
	update_controls_button()
	if help_panel.visible:
		place_help()


func toggle_legend() -> void:
	legend_panel.visible = not legend_panel.visible
	layout_panels()


func toggle_all() -> void:
	visible = not visible


func show_summary(text: String) -> void:
	summary.text = text
	summary_panel.visible = true
	call_deferred("place_summary")


func hide_summary() -> void:
	summary_panel.visible = false


func place_legend() -> void:
	if not legend_panel.visible:
		return
	legend_panel.reset_size()
	legend_panel.position = Vector2(EDGE_MARGIN, max(EDGE_MARGIN, hud_size.y - legend_panel.size.y - EDGE_MARGIN))


func place_summary() -> void:
	if not summary_panel.visible:
		return
	var content = summary.get_minimum_size()
	var max_w = max(200.0, hud_size.x * 0.85 - 20.0)
	var max_h = max(120.0, hud_size.y * 0.85 - 20.0)
	var need_v = content.y > max_h
	var need_h = content.x > max_w
	summary_scroll.custom_minimum_size = Vector2(min(content.x + (14.0 if need_v else 0.0), max_w), min(content.y + (14.0 if need_h else 0.0), max_h))
	summary_scroll.mouse_filter = Control.MOUSE_FILTER_PASS if (need_v or need_h) else Control.MOUSE_FILTER_IGNORE
	summary_panel.reset_size()
	summary_panel.position = Vector2(
		max(EDGE_MARGIN, (hud_size.x - summary_panel.size.x) * 0.5),
		max(EDGE_MARGIN, (hud_size.y - summary_panel.size.y) * 0.5)
	)


func place_toast() -> void:
	toast.reset_size()
	var max_x = max(EDGE_MARGIN, hud_size.x - toast.size.x - EDGE_MARGIN)
	toast.position = Vector2(
		clamp((hud_size.x - toast.size.x) * 0.5, EDGE_MARGIN, max_x),
		max(EDGE_MARGIN, hud_size.y - toast.size.y - 14.0)
	)


func set_hint(text: String) -> void:
	hint.text = text
	hint_panel.visible = text != ""
	place_hint()


func place_hint() -> void:
	if not hint_panel.visible:
		return
	hint_panel.reset_size()
	var max_x = max(EDGE_MARGIN, hud_size.x - hint_panel.size.x - EDGE_MARGIN)
	hint_panel.position = Vector2(
		clamp((hud_size.x - hint_panel.size.x) * 0.5, EDGE_MARGIN, max_x),
		max(EDGE_MARGIN, hud_size.y - hint_panel.size.y - 44.0)
	)


func show_toast(text: String) -> void:
	toast.text = text
	toast_left = TOAST_SECONDS
	toast.modulate.a = 1.0
	place_toast()


func _process(delta: float) -> void:
	var vp = get_viewport()
	if vp != null:
		var vis = vp.get_visible_rect().size
		var win = get_window()
		var win_px = win.size if win != null else Vector2i.ZERO
		if win_px != last_win_size or vis != last_vis_size:
			update_scale()
	if toast_left > 0.0:
		toast_left -= delta / max(Engine.time_scale, 0.01)
		toast.modulate.a = clamp(toast_left, 0.0, 1.0)


func build_tools_drawer(style: StyleBoxFlat) -> void:
	style_button(btn_tools, "Tools [+]", "Expand or collapse scenarios, per-floor spawn, exit blocking, timer, and furniture/exit sign tools", Vector2(96, 26))
	btn_tools.pressed.connect(toggle_tools)
	root.add_child(btn_tools)

	tools_panel.add_theme_stylebox_override("panel", style)
	tools_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	tools_panel.focus_mode = Control.FOCUS_NONE
	tools_panel.visible = false
	configure_scroll(tools_scroll)
	tools_scroll.mouse_filter = Control.MOUSE_FILTER_STOP
	tools_box.add_theme_constant_override("separation", 6)

	var h_presets := Label.new()
	h_presets.text = "SCENARIO PRESETS"
	style_label(h_presets, 11, HEADER_COLOR)
	tools_box.add_child(h_presets)
	var p_grid := GridContainer.new()
	p_grid.columns = 2
	p_grid.add_theme_constant_override("h_separation", 4)
	p_grid.add_theme_constant_override("v_separation", 4)
	for spec in [
		["Office Fire", "office_fire", "Ignite spreading fire & smoke with 90s timer"],
		["Blocked Exit", "blocked_exit", "Block 1 exit (hidden from agents until seen), 90s timer"],
		["Stair Crush", "stair_crush", "Dense upper-floor crowd converging on stairs, 90s timer"],
		["Timed 60s", "timed_evac", "60-second timed evacuation with rising adrenaline urgency"],
		["Furnished+Signs", "furnished_signs", "Place tables, chairs, lamps, and readable EXIT signs"],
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

	var h_spawn := Label.new()
	h_spawn.text = "AGENTS & ESCAPE TIMER"
	style_label(h_spawn, 11, HEADER_COLOR)
	tools_box.add_child(h_spawn)
	var btn_spawn := Button.new()
	style_button(btn_spawn, "Per-Floor Spawn Popup...", "Choose exact agent count per floor and 85/14/1 knowledge split", Vector2(252, 26))
	btn_spawn.pressed.connect(func(): open_spawn_popup(max(spawn_spinners.size(), 1), [0.14, 0.85, 0.01]))
	tools_box.add_child(btn_spawn)

	var t_row := HBoxContainer.new()
	t_row.add_theme_constant_override("separation", 4)
	for tspec in [["Off", 0.0], ["30s", 30.0], ["60s", 60.0], ["90s", 90.0], ["120s", 120.0]]:
		var tb := Button.new()
		var secs: float = tspec[1]
		style_button(tb, tspec[0], "Set escape countdown timer to %s" % tspec[0], Vector2(46, 22))
		tb.pressed.connect(func(): time_limit_requested.emit(secs))
		t_row.add_child(tb)
	tools_box.add_child(t_row)

	var h_exits := Label.new()
	h_exits.text = "EXITS (CLICK TO BLOCK / UNBLOCK)"
	style_label(h_exits, 11, HEADER_COLOR)
	tools_box.add_child(h_exits)
	exits_box.add_theme_constant_override("h_separation", 4)
	exits_box.add_theme_constant_override("v_separation", 4)
	exits_box.custom_minimum_size = Vector2(252, 24)
	tools_box.add_child(exits_box)

	var h_props := Label.new()
	h_props.text = "PLACE FURNITURE & EXIT SIGNS"
	style_label(h_props, 11, HEADER_COLOR)
	tools_box.add_child(h_props)
	var f_row := HBoxContainer.new()
	f_row.add_theme_constant_override("separation", 4)
	for fspec in [
		["Table", "table", "Place a solid 3D table on current floor"],
		["Chair", "chair", "Place a solid 3D chair on current floor"],
		["Lamp", "lamp", "Place a floor lamp obstacle on current floor"],
		["Sign", "exit_sign", "Place a readable overhead EXIT sign agents perceive in FOV"],
	]:
		var fb := Button.new()
		var fkind: String = fspec[1]
		style_button(fb, fspec[0], fspec[2], Vector2(58, 24))
		fb.pressed.connect(func(): place_prop_requested.emit(fkind))
		f_row.add_child(fb)
	tools_box.add_child(f_row)
	var btn_clear := Button.new()
	style_button(btn_clear, "Clear Placed Objects", "Remove all placed furniture, boxes, and exit signs", Vector2(252, 22))
	btn_clear.pressed.connect(func(): clear_props_requested.emit())
	tools_box.add_child(btn_clear)

	var h_exp := Label.new()
	h_exp.text = "HAZARDS, 1ST-PERSON & LIGHTING"
	style_label(h_exp, 11, HEADER_COLOR)
	tools_box.add_child(h_exp)
	var fire_row := HBoxContainer.new()
	fire_row.add_theme_constant_override("separation", 4)
	var b_ign := Button.new()
	style_button(b_ign, "Ignite Fire", "Ignite spreading fire & smoke on the current floor", Vector2(124, 24))
	b_ign.pressed.connect(func(): ignite_fire_requested.emit())
	var b_clr_f := Button.new()
	style_button(b_clr_f, "Clear Fire", "Extinguish all fire and smoke", Vector2(124, 24))
	b_clr_f.pressed.connect(func(): clear_fire_requested.emit())
	fire_row.add_child(b_ign)
	fire_row.add_child(b_clr_f)
	tools_box.add_child(fire_row)

	var mode_row := HBoxContainer.new()
	mode_row.add_theme_constant_override("separation", 4)
	style_button(btn_fp, "1st Person (V)", "Toggle first-person view & WASD control of the selected agent", Vector2(124, 24))
	btn_fp.pressed.connect(func(): first_person_toggled.emit())
	style_button(btn_mem_loss, "Mem Loss: OFF", "Toggle panic-induced Hebbian memory loss under high adrenaline", Vector2(124, 24))
	btn_mem_loss.pressed.connect(func():
		mem_loss_state = not mem_loss_state
		btn_mem_loss.text = "Mem Loss: ON" if mem_loss_state else "Mem Loss: OFF"
		memory_loss_toggled.emit(mem_loss_state)
	)
	mode_row.add_child(btn_fp)
	mode_row.add_child(btn_mem_loss)
	tools_box.add_child(mode_row)

	style_button(btn_lighting, "Lighting: ON", "Toggle indoor ambient, emergency exit lights, and fire flicker", Vector2(252, 22))
	btn_lighting.pressed.connect(func():
		lighting_state = not lighting_state
		btn_lighting.text = "Lighting: ON" if lighting_state else "Lighting: OFF"
		lighting_toggled.emit(lighting_state)
	)
	var vis_row := HBoxContainer.new()
	vis_row.add_theme_constant_override("separation", 4)
	btn_lighting.custom_minimum_size = Vector2(124, 22)
	style_button(btn_attention, "Attention: OFF", "Toggle live 3D entity attention focus beams for selected agent", Vector2(124, 22))
	btn_attention.pressed.connect(func():
		attention_state = not attention_state
		btn_attention.text = "Attention: ON" if attention_state else "Attention: OFF"
		attention_toggled.emit(attention_state)
	)
	vis_row.add_child(btn_lighting)
	vis_row.add_child(btn_attention)
	tools_box.add_child(vis_row)

	var h_glb := Label.new()
	h_glb.text = "IMPORT CUSTOM 3D OBJECT (.GLB)"
	style_label(h_glb, 11, HEADER_COLOR)
	tools_box.add_child(h_glb)
	var glb_row := HBoxContainer.new()
	glb_row.add_theme_constant_override("separation", 4)
	glb_path_input.placeholder_text = "/path/to/model.glb"
	glb_path_input.custom_minimum_size = Vector2(172, 24)
	glb_path_input.tooltip_text = "Absolute path to a .glb or .gltf file to import as a physical obstacle"
	var b_glb := Button.new()
	style_button(b_glb, "Import", "Load .glb with auto-generated box collision on current floor", Vector2(76, 24))
	b_glb.pressed.connect(func(): glb_import_requested.emit(glb_path_input.text))
	glb_row.add_child(glb_path_input)
	glb_row.add_child(b_glb)
	tools_box.add_child(glb_row)

	tools_scroll.add_child(tools_box)
	tools_panel.add_child(tools_scroll)
	root.add_child(tools_panel)


func build_hazard_controls() -> void:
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


func build_timer_banner(style: StyleBoxFlat) -> void:
	timer_panel.add_theme_stylebox_override("panel", style)
	timer_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	timer_panel.focus_mode = Control.FOCUS_NONE
	style_label(timer_label, 14, TEXT_COLOR)
	timer_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	timer_panel.add_child(timer_label)
	timer_panel.visible = false
	root.add_child(timer_panel)


func build_spawn_popup(style: StyleBoxFlat) -> void:
	spawn_popup.add_theme_stylebox_override("panel", style)
	spawn_popup.mouse_filter = Control.MOUSE_FILTER_STOP
	spawn_popup.visible = false
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	var title := Label.new()
	title.text = "SPAWN AGENTS PER FLOOR"
	style_label(title, 15, HEADER_COLOR)
	box.add_child(title)
	spawn_floors_box.add_theme_constant_override("separation", 4)
	box.add_child(spawn_floors_box)
	style_label(spawn_total_label, 12, TEXT_COLOR)
	box.add_child(spawn_total_label)

	var k_hdr := Label.new()
	k_hdr.text = "KNOWLEDGE SPLIT (%) — DEFAULT 85% Y / 14% G / 1% R"
	style_label(k_hdr, 11, HEADER_COLOR)
	box.add_child(k_hdr)
	var k_row := HBoxContainer.new()
	k_row.add_theme_constant_override("separation", 6)
	for pair in [["Yellow", spin_yellow, 85.0, Color(1.0, 0.85, 0.1)], ["Green", spin_green, 14.0, Color(0.15, 0.95, 0.3)], ["Red", spin_red, 1.0, Color(1.0, 0.25, 0.2)]]:
		var lbl := Label.new()
		lbl.text = pair[0]
		style_label(lbl, 11, pair[3])
		k_row.add_child(lbl)
		var sp: SpinBox = pair[1]
		sp.min_value = 0
		sp.max_value = 100
		sp.step = 1
		sp.value = pair[2]
		sp.custom_minimum_size = Vector2(64, 24)
		k_row.add_child(sp)
	box.add_child(k_row)

	spawn_replace_check.text = "Replace existing agents"
	spawn_replace_check.button_pressed = true
	spawn_replace_check.tooltip_text = "Clear current agents before spawning the new per-floor counts"
	box.add_child(spawn_replace_check)

	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 8)
	var btn_ok := Button.new()
	style_button(btn_ok, "Spawn Agents", "Spawn the configured number of agents on each floor", Vector2(120, 28))
	btn_ok.pressed.connect(confirm_spawn_popup)
	var btn_cancel := Button.new()
	style_button(btn_cancel, "Cancel", "Close without spawning", Vector2(90, 28))
	btn_cancel.pressed.connect(func(): spawn_popup.visible = false)
	actions.add_child(btn_ok)
	actions.add_child(btn_cancel)
	box.add_child(actions)
	spawn_popup.add_child(box)
	root.add_child(spawn_popup)


func configure_spawn_floors(floor_count: int) -> void:
	var n := maxi(floor_count, 1)
	if spawn_spinners.size() == n:
		return
	for child in spawn_floors_box.get_children():
		child.queue_free()
	spawn_spinners.clear()
	for i in n:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		var lbl := Label.new()
		lbl.text = "Floor %d:" % (i + 1)
		lbl.custom_minimum_size = Vector2(84, 24)
		style_label(lbl, 12, TEXT_COLOR)
		var sp := SpinBox.new()
		sp.min_value = 0
		sp.max_value = 64
		sp.step = 1
		sp.value = 4
		sp.custom_minimum_size = Vector2(80, 24)
		sp.value_changed.connect(func(_v): update_spawn_total())
		row.add_child(lbl)
		row.add_child(sp)
		spawn_floors_box.add_child(row)
		spawn_spinners.append(sp)
	update_spawn_total()


func update_spawn_total() -> void:
	var total := 0
	for sp in spawn_spinners:
		total += int(sp.value)
	spawn_total_label.text = "Total agents: %d (max 64)" % total


func open_spawn_popup(floor_count: int, weights := []) -> void:
	configure_spawn_floors(floor_count)
	if weights.size() == 3:
		spin_green.value = roundf(float(weights[0]) * 100.0)
		spin_yellow.value = roundf(float(weights[1]) * 100.0)
		spin_red.value = roundf(float(weights[2]) * 100.0)
	spawn_popup.visible = true
	place_spawn_popup()


func confirm_spawn_popup() -> void:
	var counts := {}
	for i in spawn_spinners.size():
		counts[i] = int(spawn_spinners[i].value)
	var weights := [spin_green.value / 100.0, spin_yellow.value / 100.0, spin_red.value / 100.0]
	spawn_popup.visible = false
	spawn_popup_confirmed.emit(counts, weights, spawn_replace_check.button_pressed)


func toggle_tools() -> void:
	tools_expanded = not tools_expanded
	tools_panel.visible = tools_expanded
	btn_tools.text = "Tools [-]" if tools_expanded else "Tools [+]"
	place_tools()


func set_exits(total_count: int, blocked: Array) -> void:
	if total_count == last_exit_count and blocked == last_blocked_exits:
		return
	last_exit_count = total_count
	last_blocked_exits = blocked.duplicate()
	for child in exits_box.get_children():
		child.queue_free()
	if total_count <= 0:
		var none := Label.new()
		none.text = "(no exits loaded)"
		style_label(none, 11, TEXT_COLOR)
		exits_box.add_child(none)
		place_tools()
		return
	for i in total_count:
		var is_blocked := i in blocked
		var b := Button.new()
		var txt := "Exit %d: BLOCKED" % (i + 1) if is_blocked else "Exit %d: OPEN" % (i + 1)
		style_button(b, txt, "Click to toggle Exit %d blocked/open (agents must discover blockages visually)" % (i + 1), Vector2(120, 24))
		if is_blocked:
			b.add_theme_stylebox_override("normal", button_style(Color(0.55, 0.14, 0.14, 0.85), Color(0.95, 0.25, 0.25, 0.9)))
		var idx := i
		b.pressed.connect(func(): exit_toggle_requested.emit(idx))
		exits_box.add_child(b)
	place_tools()


func set_timer(limit_s: float, remaining_s: float, escaped: int, total: int, expired: bool) -> void:
	if limit_s <= 0.0:
		timer_panel.visible = false
		return
	timer_panel.visible = true
	var pct := (100.0 * float(escaped) / float(total)) if total > 0 else 0.0
	if expired:
		timer_label.text = "TIME UP (%.0fs)  |  Escaped: %d/%d (%.1f%%)" % [limit_s, escaped, total, pct]
		timer_label.add_theme_color_override("font_color", Color(1.0, 0.3, 0.25))
	else:
		timer_label.text = "TIME LEFT: %.1fs / %.0fs  |  Escaped: %d/%d (%.1f%%)" % [remaining_s, limit_s, escaped, total, pct]
		var frac := remaining_s / maxf(limit_s, 0.1)
		var col := Color(1.0, 0.3, 0.25) if frac < 0.15 else (Color(1.0, 0.85, 0.15) if frac < 0.35 else TEXT_COLOR)
		timer_label.add_theme_color_override("font_color", col)
	place_timer()
	place_hazard_panel()


func place_tools() -> void:
	btn_tools.reset_size()
	var top_y := (stats_panel.position.y + stats_panel.size.y + 6.0) if stats_panel.visible else 210.0
	btn_tools.position = Vector2(EDGE_MARGIN, top_y)
	if not tools_panel.visible:
		return
	var panel_y := btn_tools.position.y + btn_tools.size.y + 4.0
	var bottom_reserve := (legend_panel.size.y + EDGE_MARGIN) if legend_panel.visible else 0.0
	var max_h := maxf(120.0, hud_size.y - panel_y - EDGE_MARGIN - bottom_reserve - float(PANEL_MARGIN * 2))
	var content := tools_box.get_combined_minimum_size()
	var scroll_w := minf(maxf(content.x + 12.0, 268.0), 320.0)
	var scroll_h := minf(content.y + 8.0, max_h)
	tools_scroll.custom_minimum_size = Vector2(scroll_w, scroll_h)
	tools_panel.reset_size()
	tools_panel.position = Vector2(EDGE_MARGIN, panel_y)


func place_timer() -> void:
	if not timer_panel.visible:
		return
	timer_panel.reset_size()
	timer_panel.position = Vector2(maxf(EDGE_MARGIN, (hud_size.x - timer_panel.size.x) * 0.5), EDGE_MARGIN)


func place_spawn_popup() -> void:
	if not spawn_popup.visible:
		return
	spawn_popup.reset_size()
	spawn_popup.position = Vector2(
		maxf(EDGE_MARGIN, (hud_size.x - spawn_popup.size.x) * 0.5),
		maxf(EDGE_MARGIN, (hud_size.y - spawn_popup.size.y) * 0.5)
	)
