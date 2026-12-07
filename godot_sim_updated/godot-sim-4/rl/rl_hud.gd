extends CanvasLayer

const TOAST_SECONDS = 2.5

var stats_panel := PanelContainer.new()
var stats := Label.new()
var help_panel := PanelContainer.new()
var help := Label.new()
var legend_panel := PanelContainer.new()
var legend_box := VBoxContainer.new()
var legend_rows := VBoxContainer.new()
var summary_panel := PanelContainer.new()
var summary := Label.new()
var toast := Label.new()
var toast_left := 0.0
var mono := SystemFont.new()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	mono.font_names = PackedStringArray(["DejaVu Sans Mono", "Liberation Mono", "Noto Sans Mono", "Monospace"])
	var style = panel_style(Color(0.05, 0.06, 0.08, 0.72), 10)
	var summary_style = panel_style(Color(0.04, 0.06, 0.09, 0.92), 16)
	for panel in [stats_panel, help_panel, legend_panel]:
		panel.add_theme_stylebox_override("panel", style)
		panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(panel)
	summary_panel.add_theme_stylebox_override("panel", summary_style)
	summary_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	summary_panel.visible = false
	add_child(summary_panel)
	for label in [stats, help, summary]:
		label.add_theme_font_override("font", mono)
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stats.add_theme_font_size_override("font_size", 13)
	help.add_theme_font_size_override("font_size", 13)
	summary.add_theme_font_size_override("font_size", 16)
	stats_panel.position = Vector2(10, 10)
	stats_panel.add_child(stats)
	help_panel.add_child(help)
	help_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	legend_box.add_theme_constant_override("separation", 4)
	legend_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	legend_rows.add_theme_constant_override("separation", 4)
	legend_rows.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var title = legend_label("AGENTS")
	var hint = legend_label("L  toggle")
	legend_box.add_child(title)
	legend_box.add_child(legend_rows)
	legend_box.add_child(hint)
	legend_panel.add_child(legend_box)
	legend_panel.visible = false
	summary_panel.add_child(summary)
	toast.add_theme_font_size_override("font_size", 18)
	toast.add_theme_color_override("font_outline_color", Color.BLACK)
	toast.add_theme_constant_override("outline_size", 6)
	toast.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	toast.grow_horizontal = Control.GROW_DIRECTION_BOTH
	toast.grow_vertical = Control.GROW_DIRECTION_BEGIN
	toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	toast.position.y -= 30
	toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(toast)


func panel_style(color: Color, margin: int) -> StyleBoxFlat:
	var style = StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(6)
	style.set_content_margin_all(margin)
	return style


func legend_label(text: String) -> Label:
	var label = Label.new()
	label.text = text
	label.add_theme_font_override("font", mono)
	label.add_theme_font_size_override("font_size", 13)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


func set_stats(text: String) -> void:
	stats.text = text


func set_help(text: String) -> void:
	help.text = text
	help_panel.reset_size()
	help_panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_MINSIZE, 10)


func set_legend(entries: Array) -> void:
	for child in legend_rows.get_children():
		child.queue_free()
	for entry in entries:
		var row = HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var swatch = ColorRect.new()
		swatch.custom_minimum_size = Vector2(14, 14)
		swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		swatch.color = entry["color"]
		swatch.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var label = legend_label(entry["label"])
		row.add_child(swatch)
		row.add_child(label)
		legend_rows.add_child(row)
	legend_panel.visible = true
	call_deferred("place_legend")


func toggle_help() -> void:
	help_panel.visible = not help_panel.visible


func toggle_legend() -> void:
	legend_panel.visible = not legend_panel.visible
	if legend_panel.visible:
		place_legend()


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
	var view = get_viewport().get_visible_rect().size
	legend_panel.position = Vector2(10, view.y - legend_panel.size.y - 10)


func place_summary() -> void:
	if not summary_panel.visible:
		return
	summary_panel.reset_size()
	var view = get_viewport().get_visible_rect().size
	summary_panel.position = (view - summary_panel.size) * 0.5


func show_toast(text: String) -> void:
	toast.text = text
	toast_left = TOAST_SECONDS
	toast.modulate.a = 1.0


func _process(delta: float) -> void:
	if summary_panel.visible:
		place_summary()
	if legend_panel.visible:
		place_legend()
	if toast_left > 0.0:
		toast_left -= delta / max(Engine.time_scale, 0.01)
		toast.modulate.a = clamp(toast_left, 0.0, 1.0)
