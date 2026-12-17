extends CanvasLayer

signal floor_up_pressed
signal floor_down_pressed
signal floor_top_pressed
signal floor_bottom_pressed
signal floor_follow_pressed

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


func _ready() -> void:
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
			{"title": "BOXES & BUILDING", "rows": [
				["LMB box", "select / drag"],
				["W / S", "box floor"],
				["Shift+W/S", "box nudge 1 cm"],
				["R/Shift+R", "turn box"],
				["Delete", "remove box"],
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
			{"title": "SIM & VIEW", "rows": [
				["Space", "pause / resume"],
				["+ / -", "sim speed"],
				["Enter", "reset / restart"],
				["M", "cycle driver"],
				["Arrows", "walk (+Shift run)"],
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
	place_help()
	place_stamina()
	place_summary()
	place_toast()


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
