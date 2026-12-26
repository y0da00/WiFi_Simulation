class_name StudioChrome
extends Control

signal action_requested(id: StringName, args: Dictionary)
signal workspace_changed(ws: int)
signal layout_changed

enum Act {
	FILE_SAVE, FILE_LOAD, FILE_EXPORT_CSV, FILE_EXPORT_MD,
	EDIT_UNDO, EDIT_CLEAR_PROPS, EDIT_RESTORE_WALLS, EDIT_RESET_EXITS,
	SIM_PLAY_PAUSE, SIM_RESET, SPEED_025, SPEED_05, SPEED_1, SPEED_2, SPEED_4,
	VIEW_CAM_ORBIT, VIEW_CAM_TOP, VIEW_CAM_FOLLOW, VIEW_CAM_FP, VIEW_FLOOR_ALL,
	VIEW_OV_HEATMAP, VIEW_OV_TRAILS, VIEW_OV_ATTENTION, VIEW_OV_MINIMAP, VIEW_OV_LIGHTING, VIEW_OV_STUDIO,
	VIEW_RESET_CAMERA, VIEW_CLASSIC_HUD,
	OPT_EXITS, OPT_BOTTLENECK, OPT_SAFETY, OPT_CLEAR, OPT_REPORT, OPT_REVERT,
	HELP_SHORTCUTS, HELP_ABOUT,
	WS_SIMULATE, WS_DESIGN, WS_ANALYZE, WS_CLEAN,
	APPLY_CANDIDATE, TEST_FIX, FOCUS_PROP, REMOVE_PROP, TOGGLE_EXIT, FOLLOW_AGENT, FOCUS_POINT, SELECT_PROP,
	VIEW_FLOOR, PRESET, SPAWN_TOTAL, SELECT_AGENT,
}
enum WS {SIMULATE, DESIGN, ANALYZE, CLEAN}

const ACT_NAMES = {
	Act.FILE_SAVE: &"file_save", Act.FILE_LOAD: &"file_load", Act.FILE_EXPORT_CSV: &"file_export_csv", Act.FILE_EXPORT_MD: &"file_export_md",
	Act.EDIT_UNDO: &"edit_undo", Act.EDIT_CLEAR_PROPS: &"edit_clear_props", Act.EDIT_RESTORE_WALLS: &"edit_restore_walls", Act.EDIT_RESET_EXITS: &"edit_reset_exits",
	Act.SIM_PLAY_PAUSE: &"sim_play_pause", Act.SIM_RESET: &"sim_reset", Act.SPEED_025: &"sim_speed", Act.SPEED_05: &"sim_speed",
	Act.SPEED_1: &"sim_speed", Act.SPEED_2: &"sim_speed", Act.SPEED_4: &"sim_speed",
	Act.VIEW_CAM_ORBIT: &"view_camera", Act.VIEW_CAM_TOP: &"view_camera", Act.VIEW_CAM_FOLLOW: &"view_camera", Act.VIEW_CAM_FP: &"view_first_person",
	Act.VIEW_FLOOR_ALL: &"view_floor", Act.VIEW_OV_HEATMAP: &"view_overlay", Act.VIEW_OV_TRAILS: &"view_overlay",
	Act.VIEW_OV_ATTENTION: &"view_overlay", Act.VIEW_OV_MINIMAP: &"view_overlay", Act.VIEW_OV_LIGHTING: &"view_overlay",
	Act.VIEW_OV_STUDIO: &"view_overlay", Act.VIEW_RESET_CAMERA: &"view_reset_camera", Act.VIEW_CLASSIC_HUD: &"view_classic_hud",
	Act.OPT_EXITS: &"opt_exits", Act.OPT_BOTTLENECK: &"opt_bottlenecks", Act.OPT_SAFETY: &"opt_safety", Act.OPT_CLEAR: &"opt_clear",
	Act.OPT_REPORT: &"opt_report", Act.OPT_REVERT: &"opt_revert",
	Act.HELP_SHORTCUTS: &"help_shortcuts", Act.HELP_ABOUT: &"help_about",
	Act.WS_SIMULATE: &"workspace", Act.WS_DESIGN: &"workspace", Act.WS_ANALYZE: &"workspace", Act.WS_CLEAN: &"workspace",
	Act.APPLY_CANDIDATE: &"opt_apply_candidate", Act.TEST_FIX: &"opt_test_fix", Act.FOCUS_PROP: &"focus_prop", Act.REMOVE_PROP: &"remove_prop",
	Act.TOGGLE_EXIT: &"toggle_exit", Act.FOLLOW_AGENT: &"follow_agent", Act.FOCUS_POINT: &"focus_point", Act.SELECT_PROP: &"select_prop",
	Act.VIEW_FLOOR: &"view_floor", Act.PRESET: &"preset", Act.SPAWN_TOTAL: &"spawn_total", Act.SELECT_AGENT: &"select_agent",
}
const ACT_ARGS = {
	Act.SPEED_025: {"value": 0.25}, Act.SPEED_05: {"value": 0.5}, Act.SPEED_1: {"value": 1.0}, Act.SPEED_2: {"value": 2.0}, Act.SPEED_4: {"value": 4.0},
	Act.VIEW_CAM_ORBIT: {"mode": "orbit"}, Act.VIEW_CAM_TOP: {"mode": "top"}, Act.VIEW_CAM_FOLLOW: {"mode": "follow"},
	Act.VIEW_FLOOR_ALL: {"index": -1}, Act.VIEW_OV_HEATMAP: {"overlay": "heatmap"}, Act.VIEW_OV_TRAILS: {"overlay": "trails"},
	Act.VIEW_OV_ATTENTION: {"overlay": "attention"}, Act.VIEW_OV_MINIMAP: {"overlay": "minimap"}, Act.VIEW_OV_LIGHTING: {"overlay": "lighting"},
	Act.VIEW_OV_STUDIO: {"overlay": "studio"}, Act.FILE_EXPORT_CSV: {"format": "csv"}, Act.FILE_EXPORT_MD: {"format": "md"},
	Act.WS_SIMULATE: {"ws": 0}, Act.WS_DESIGN: {"ws": 1}, Act.WS_ANALYZE: {"ws": 2}, Act.WS_CLEAN: {"ws": 3},
}
const MENU_NAMES = ["File", "Edit", "Simulation", "View", "Optimize", "Help"]
const WS_NAMES = ["Simulate", "Design", "Analyze", "Clean Viewport"]
const WS_SHORT = ["Sim", "Design", "Analyze", "Clean"]
const WS_TIPS = ["Run and watch the evacuation (Ctrl+1)", "Place props, edit exits, audit the layout (Ctrl+2)",
	"Inspect optimizer insights, bottlenecks and KPIs (Ctrl+3)", "Hide every dock: only the 3D viewport (Ctrl+4)"]
const SECTION_NAMES = ["Live KPIs", "Optimization Insights", "Selected Object / Agent", "Scenario Controls"]
const OUTLINER_ROOTS = ["Floors", "Exits", "Stairs", "Props", "Hazards", "Agents"]
const PRESET_BASE = 1000
const FLOOR_BASE = 2000
const AGENT_CAP = 200
const NARROW_WIDTH = 1400.0
const C_PANEL = Color(0.086, 0.102, 0.129, 0.97)
const C_PANEL_HI = Color(0.118, 0.137, 0.169, 0.98)
const C_HEADER = Color(0.063, 0.075, 0.098, 0.98)
const C_BORDER = Color(0.188, 0.216, 0.263)
const C_HOVER = Color(0.165, 0.192, 0.235)
const C_PRESS = Color(0.098, 0.384, 0.565)
const C_ACCENT = Color(0.055, 0.647, 0.914)
const C_TEXT = Color(0.886, 0.91, 0.941)
const C_MUTED = Color(0.58, 0.639, 0.722)
const C_GOOD = Color(0.133, 0.773, 0.369)
const C_WARN = Color(0.961, 0.62, 0.043)
const C_BAD = Color(0.937, 0.267, 0.267)
const SEV_COLORS = {"LOW": Color(0.376, 0.647, 0.98), "MEDIUM": Color(0.961, 0.62, 0.043), "HIGH": Color(0.976, 0.451, 0.086), "CRITICAL": Color(0.937, 0.267, 0.267)}
const PIN_COLORS = [Color(0.133, 0.773, 0.369), Color(0.024, 0.714, 0.831), Color(0.961, 0.62, 0.043)]

var ui_font := SystemFont.new()
var ui_bold := SystemFont.new()
var chrome_theme: Theme
var scale_s := 1.0
var workspace := WS.SIMULATE
var host_rect := Rect2()
var host_override := false
var left_collapsed := false
var right_collapsed := false
var left_min_width := 0.0
var timeline_min_h := 0.0
var timeline_wanted := false
var palette_wanted := true
var handle_transport_keys := false
var view_size := Vector2(1280, 720)
var regions := {}
var last_layout_key := ""
var overlay_states := {}
var camera_mode := "orbit"
var sim_speed := 1.0
var sim_paused := false
var floor_count := 0
var preset_names: Array = []

var top_bar := PanelContainer.new()
var top_row := HBoxContainer.new()
var host_spacer := Control.new()
var menu_bar := MenuBar.new()
var menus := {}
var submenus := {}
var pill_group := ButtonGroup.new()
var pills: Array = []
var transport_box := HBoxContainer.new()
var btn_play := Button.new()
var btn_reset := Button.new()
var speed_label := Label.new()

var left_dock := PanelContainer.new()
var left_box := VBoxContainer.new()
var left_body := VBoxContainer.new()
var left_title := Label.new()
var btn_left_collapse := Button.new()
var filter_edit := LineEdit.new()
var outliner := Tree.new()
var outliner_items := {}
var outliner_roots := {}
var outliner_model := {}
var agent_overflow: TreeItem
var icon_block: Texture2D
var icon_focus: Texture2D
var icon_follow: Texture2D

var right_dock := PanelContainer.new()
var right_box := VBoxContainer.new()
var right_title := Label.new()
var btn_right_collapse := Button.new()
var right_scroll := ScrollContainer.new()
var sections_box := VBoxContainer.new()
var sections: Array = []
var kpi_grid := GridContainer.new()
var kpi_labels := {}
var insights_box := VBoxContainer.new()
var insight_status := Label.new()
var insight_buttons: Array = []
var insights_data := {}
var selected_box := VBoxContainer.new()
var selected_title := Label.new()
var selected_body := Label.new()
var selected_actions := HFlowContainer.new()

const PROP_SWATCHES = [
	["Oak", Color(0.62, 0.42, 0.24)],
	["Slate", Color(0.42, 0.46, 0.52)],
	["Crimson", Color(0.78, 0.12, 0.16)],
	["Emerald", Color(0.08, 0.58, 0.32)],
	["Cobalt", Color(0.12, 0.32, 0.80)],
	["Amber", Color(0.95, 0.66, 0.12)],
]
var prop_color_box := VBoxContainer.new()
var prop_color_picker := ColorPickerButton.new()
var prop_color_default_btn := Button.new()
var prop_color_custom := false
var prop_color_value := Color(0.62, 0.42, 0.24)


func build_prop_color_section(f: FoldableContainer) -> void:
	prop_color_box.add_theme_constant_override("separation", 4)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 5)
	prop_color_picker.edit_alpha = false
	prop_color_picker.color = prop_color_value
	prop_color_picker.custom_minimum_size = Vector2(56, 26)
	prop_color_picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	prop_color_picker.focus_mode = Control.FOCUS_NONE
	prop_color_picker.tooltip_text = "Pick the color for the next object you place, or recolor the selected object"
	prop_color_picker.color_changed.connect(func(c: Color): request_prop_color(c, true))
	row.add_child(prop_color_picker)
	prop_color_default_btn = button("Default", "Use each object's own default material color", "Action")
	prop_color_default_btn.pressed.connect(func(): request_prop_color(prop_color_value, false))
	row.add_child(prop_color_default_btn)
	prop_color_box.add_child(row)
	var swatches := HFlowContainer.new()
	swatches.add_theme_constant_override("h_separation", 4)
	swatches.add_theme_constant_override("v_separation", 4)
	for sw in PROP_SWATCHES:
		var b := Button.new()
		b.custom_minimum_size = Vector2(24, 20)
		b.tooltip_text = "%s swatch" % sw[0]
		b.focus_mode = Control.FOCUS_NONE
		var col: Color = sw[1]
		for state in ["normal", "hover", "pressed", "focus"]:
			var sb := StyleBoxFlat.new()
			sb.bg_color = col if state == "normal" else col.lightened(0.15)
			sb.set_corner_radius_all(4)
			sb.set_border_width_all(2 if state == "pressed" else 1)
			sb.border_color = Color.WHITE if state != "normal" else Color(0, 0, 0, 0.45)
			b.add_theme_stylebox_override(state, sb)
		b.pressed.connect(func(): request_prop_color(col, true))
		swatches.add_child(b)
	prop_color_box.add_child(swatches)
	f.add_child(prop_color_box)
	set_prop_color_state(prop_color_value, prop_color_custom)


func request_prop_color(color: Color, custom: bool) -> void:
	set_prop_color_state(color, custom)
	action_requested.emit(&"prop_color", {"color": prop_color_value, "custom": prop_color_custom})


func set_prop_color_state(color: Color, custom: bool) -> void:
	prop_color_custom = custom
	if custom:
		prop_color_value = Color(color.r, color.g, color.b)
	prop_color_picker.set_pick_color(prop_color_value)
	prop_color_default_btn.modulate = Color(1, 1, 1, 0.55) if custom else Color(1, 1, 1, 1)


var scenario_box := VBoxContainer.new()
var scenario_name := LineEdit.new()
var preset_option := OptionButton.new()
var backrooms_button := Button.new()
var building_theme := "default"
var spawn_spin := SpinBox.new()

var timeline_slot := Control.new()
var status_bar := PanelContainer.new()
var status_labels := {}

var report_dialog := AcceptDialog.new()
var report_text := RichTextLabel.new()
var shortcuts_dialog := AcceptDialog.new()
var about_dialog := AcceptDialog.new()


func _init() -> void:
	name = "StudioChrome"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	focus_mode = Control.FOCUS_NONE
	set_anchors_preset(Control.PRESET_TOP_LEFT)
	ui_font.font_names = PackedStringArray(["Inter", "Noto Sans", "DejaVu Sans", "Liberation Sans", "Sans-Serif"])
	ui_bold.font_names = ui_font.font_names
	ui_bold.font_weight = 650
	icon_block = make_icon(C_BAD)
	icon_focus = make_icon(C_ACCENT)
	icon_follow = make_icon(C_GOOD)
	chrome_theme = build_theme(1.0)
	theme = chrome_theme
	build_top_bar()
	build_left_dock()
	build_right_dock()
	timeline_slot.name = "TimelineSlot"
	timeline_slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(timeline_slot)
	build_status_bar()
	build_dialogs()
	set_workspace(WS.SIMULATE)


func make_icon(color: Color) -> Texture2D:
	var img := Image.create(12, 12, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for y in 12:
		for x in 12:
			if Vector2(x - 5.5, y - 5.5).length() <= 4.6:
				img.set_pixel(x, y, color)
	return ImageTexture.create_from_image(img)


func flat(bg: Color, border := Color(0, 0, 0, 0), radius := 4, hm := 8, vm := 3, bw := 0) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(bw)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = hm
	sb.content_margin_right = hm
	sb.content_margin_top = vm
	sb.content_margin_bottom = vm
	sb.anti_aliasing = true
	return sb


func build_theme(s: float) -> Theme:
	var th := Theme.new()
	var fs := roundi(13.0 * s)
	th.default_font = ui_font
	th.default_font_size = fs
	var vm := roundi(2.0 * s)
	for t in ["Button", "MenuBar", "OptionButton", "CheckBox"]:
		th.set_stylebox("normal", t, flat(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 4, roundi(7 * s), vm))
		th.set_stylebox("hover", t, flat(C_HOVER, Color(0, 0, 0, 0), 4, roundi(7 * s), vm))
		th.set_stylebox("pressed", t, flat(C_PRESS, Color(0, 0, 0, 0), 4, roundi(7 * s), vm))
		th.set_stylebox("hover_pressed", t, flat(C_PRESS.lightened(0.1), Color(0, 0, 0, 0), 4, roundi(7 * s), vm))
		th.set_stylebox("disabled", t, flat(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 4, roundi(7 * s), vm))
		th.set_stylebox("focus", t, StyleBoxEmpty.new())
		th.set_color("font_color", t, C_TEXT)
		th.set_color("font_hover_color", t, Color.WHITE)
		th.set_color("font_pressed_color", t, Color.WHITE)
		th.set_color("font_hover_pressed_color", t, Color.WHITE)
		th.set_color("font_disabled_color", t, C_MUTED.darkened(0.3))
		th.set_font_size("font_size", t, fs)
	th.set_type_variation("Pill", "Button")
	th.set_stylebox("normal", "Pill", flat(C_PANEL_HI, C_BORDER, roundi(10 * s), roundi(10 * s), vm, 1))
	th.set_stylebox("hover", "Pill", flat(C_HOVER, C_BORDER.lightened(0.2), roundi(10 * s), roundi(10 * s), vm, 1))
	th.set_stylebox("pressed", "Pill", flat(C_ACCENT.darkened(0.25), C_ACCENT, roundi(10 * s), roundi(10 * s), vm, 1))
	th.set_stylebox("hover_pressed", "Pill", flat(C_ACCENT.darkened(0.15), C_ACCENT.lightened(0.2), roundi(10 * s), roundi(10 * s), vm, 1))
	th.set_type_variation("Action", "Button")
	th.set_stylebox("normal", "Action", flat(C_PANEL_HI, C_BORDER, 4, roundi(8 * s), vm, 1))
	th.set_stylebox("hover", "Action", flat(C_HOVER, C_ACCENT.darkened(0.2), 4, roundi(8 * s), vm, 1))
	th.set_stylebox("pressed", "Action", flat(C_PRESS, C_ACCENT, 4, roundi(8 * s), vm, 1))
	th.set_font_size("font_size", "Action", roundi(12.0 * s))
	th.set_type_variation("Primary", "Button")
	th.set_stylebox("normal", "Primary", flat(C_ACCENT.darkened(0.3), C_ACCENT.darkened(0.1), 4, roundi(8 * s), vm, 1))
	th.set_stylebox("hover", "Primary", flat(C_ACCENT.darkened(0.12), C_ACCENT, 4, roundi(8 * s), vm, 1))
	th.set_stylebox("pressed", "Primary", flat(C_ACCENT.darkened(0.4), C_ACCENT, 4, roundi(8 * s), vm, 1))
	th.set_font_size("font_size", "Primary", roundi(12.0 * s))
	th.set_stylebox("panel", "PanelContainer", flat(C_PANEL, C_BORDER, 0, roundi(6 * s), roundi(4 * s), 1))
	th.set_type_variation("TopBar", "PanelContainer")
	th.set_stylebox("panel", "TopBar", flat(C_HEADER, C_BORDER, 0, roundi(6 * s), 1, 0))
	th.set_type_variation("StatusBar", "PanelContainer")
	th.set_stylebox("panel", "StatusBar", flat(C_HEADER, C_BORDER, 0, roundi(8 * s), 0, 0))
	th.set_type_variation("Rail", "PanelContainer")
	th.set_stylebox("panel", "Rail", flat(C_PANEL, C_BORDER, 0, 1, roundi(4 * s), 1))
	th.set_color("font_color", "Label", C_TEXT)
	th.set_font_size("font_size", "Label", fs)
	th.set_type_variation("Muted", "Label")
	th.set_color("font_color", "Muted", C_MUTED)
	th.set_font_size("font_size", "Muted", roundi(12.0 * s))
	th.set_type_variation("Header", "Label")
	th.set_font("font", "Header", ui_bold)
	th.set_color("font_color", "Header", C_TEXT)
	th.set_font_size("font_size", "Header", roundi(12.0 * s))
	th.set_type_variation("Status", "Label")
	th.set_color("font_color", "Status", C_MUTED)
	th.set_font_size("font_size", "Status", roundi(12.0 * s))
	th.set_stylebox("normal", "LineEdit", flat(Color(0.047, 0.059, 0.078), C_BORDER, 4, roundi(6 * s), vm, 1))
	th.set_stylebox("focus", "LineEdit", flat(Color(0.047, 0.059, 0.078), C_ACCENT, 4, roundi(6 * s), vm, 1))
	th.set_color("font_color", "LineEdit", C_TEXT)
	th.set_color("font_placeholder_color", "LineEdit", C_MUTED.darkened(0.2))
	th.set_stylebox("panel", "Tree", flat(Color(0.063, 0.075, 0.094), C_BORDER, 3, 2, 2, 1))
	th.set_stylebox("focus", "Tree", StyleBoxEmpty.new())
	th.set_stylebox("selected", "Tree", flat(C_PRESS, Color(0, 0, 0, 0), 2, 2, 1))
	th.set_stylebox("selected_focus", "Tree", flat(C_PRESS, Color(0, 0, 0, 0), 2, 2, 1))
	th.set_stylebox("hovered", "Tree", flat(C_HOVER, Color(0, 0, 0, 0), 2, 2, 1))
	th.set_color("font_color", "Tree", C_TEXT)
	th.set_color("font_selected_color", "Tree", Color.WHITE)
	th.set_font_size("font_size", "Tree", roundi(12.0 * s))
	th.set_constant("v_separation", "Tree", roundi(2 * s))
	th.set_stylebox("panel", "PopupMenu", flat(C_PANEL_HI, C_BORDER, 4, 4, 4, 1))
	th.set_stylebox("hover", "PopupMenu", flat(C_PRESS, Color(0, 0, 0, 0), 3, 6, 2))
	th.set_color("font_color", "PopupMenu", C_TEXT)
	th.set_color("font_hover_color", "PopupMenu", Color.WHITE)
	th.set_font_size("font_size", "PopupMenu", fs)
	th.set_stylebox("panel", "FoldableContainer", flat(Color(0.071, 0.082, 0.106), C_BORDER, 0, roundi(6 * s), roundi(4 * s), 0))
	th.set_stylebox("title_panel", "FoldableContainer", flat(C_PANEL_HI, C_BORDER, 3, roundi(6 * s), roundi(3 * s), 1))
	th.set_stylebox("title_hover_panel", "FoldableContainer", flat(C_HOVER, C_ACCENT.darkened(0.3), 3, roundi(6 * s), roundi(3 * s), 1))
	th.set_stylebox("title_collapsed_panel", "FoldableContainer", flat(C_PANEL_HI, C_BORDER, 3, roundi(6 * s), roundi(3 * s), 1))
	th.set_stylebox("title_collapsed_hover_panel", "FoldableContainer", flat(C_HOVER, C_ACCENT.darkened(0.3), 3, roundi(6 * s), roundi(3 * s), 1))
	th.set_font("font", "FoldableContainer", ui_bold)
	th.set_font_size("font_size", "FoldableContainer", roundi(12.0 * s))
	th.set_color("font_color", "FoldableContainer", C_TEXT)
	th.set_stylebox("panel", "ScrollContainer", StyleBoxEmpty.new())
	return th


func label(text: String, variation := "") -> Label:
	var l := Label.new()
	l.text = text
	if variation != "":
		l.theme_type_variation = variation
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func wrap_label(text: String, variation := "") -> Label:
	var l := label(text, variation)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size.x = 40
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return l


func button(text: String, tip: String, variation := "") -> Button:
	var b := Button.new()
	b.text = text
	b.tooltip_text = tip
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	if variation != "":
		b.theme_type_variation = variation
	return b


func emit_act(act: int, extra := {}) -> void:
	var args: Dictionary = ACT_ARGS.get(act, {}).duplicate()
	args.merge(extra, true)
	action_requested.emit(ACT_NAMES[act], args)


func build_top_bar() -> void:
	top_bar.name = "TopBar"
	top_bar.theme_type_variation = "TopBar"
	top_bar.mouse_filter = Control.MOUSE_FILTER_STOP
	top_bar.clip_contents = true
	top_row.mouse_filter = Control.MOUSE_FILTER_PASS
	top_row.add_theme_constant_override("separation", 6)
	host_spacer.name = "HostSpacer"
	host_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_row.add_child(host_spacer)
	var brand := label("◆ EVAC STUDIO", "Header")
	brand.add_theme_color_override("font_color", C_ACCENT)
	top_row.add_child(brand)
	menu_bar.name = "MenuBar"
	menu_bar.prefer_global_menu = false
	menu_bar.flat = true
	menu_bar.focus_mode = Control.FOCUS_NONE
	top_row.add_child(menu_bar)
	build_menus()
	var sp1 := Control.new()
	sp1.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sp1.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_row.add_child(sp1)
	var pill_row := HBoxContainer.new()
	pill_row.name = "WorkspacePills"
	pill_row.add_theme_constant_override("separation", 3)
	for i in WS_NAMES.size():
		var p := button(WS_NAMES[i], WS_TIPS[i], "Pill")
		p.name = "Pill%s" % WS_SHORT[i]
		p.toggle_mode = true
		p.button_group = pill_group
		p.pressed.connect(func(): request_workspace(i))
		pill_row.add_child(p)
		pills.append(p)
	top_row.add_child(pill_row)
	var sp2 := Control.new()
	sp2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sp2.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_row.add_child(sp2)
	transport_box.name = "Transport"
	transport_box.add_theme_constant_override("separation", 3)
	btn_play = button("▶ Play", "Play / pause the simulation (Space)", "Action")
	btn_play.pressed.connect(func(): emit_act(Act.SIM_PLAY_PAUSE))
	btn_reset = button("⟲ Reset", "Reset the simulation (R)", "Action")
	btn_reset.pressed.connect(func(): emit_act(Act.SIM_RESET))
	speed_label = label("1.0x", "Muted")
	speed_label.custom_minimum_size.x = 34
	for c in [btn_play, btn_reset, speed_label]:
		transport_box.add_child(c)
	top_row.add_child(transport_box)
	top_bar.add_child(top_row)
	add_child(top_bar)


func popup(menu_name: String) -> PopupMenu:
	var pm := PopupMenu.new()
	pm.name = menu_name
	pm.id_pressed.connect(func(id: int): on_menu_id(id))
	menu_bar.add_child(pm)
	menus[menu_name] = pm
	return pm


func sub(parent: PopupMenu, sub_name: String, text: String) -> PopupMenu:
	var pm := PopupMenu.new()
	pm.name = sub_name
	pm.id_pressed.connect(func(id: int): on_menu_id(id))
	parent.add_child(pm)
	parent.add_submenu_node_item(text, pm)
	submenus[sub_name] = pm
	return pm


func build_menus() -> void:
	var file := popup("File")
	file.add_item("Save Scenario", Act.FILE_SAVE, KEY_MASK_CTRL | KEY_S)
	file.add_item("Load Scenario", Act.FILE_LOAD, KEY_MASK_CTRL | KEY_O)
	file.add_separator()
	file.add_item("Export Report (CSV)", Act.FILE_EXPORT_CSV)
	file.add_item("Export Report (Markdown)", Act.FILE_EXPORT_MD)
	var edit := popup("Edit")
	edit.add_item("Undo Optimizer Edit", Act.EDIT_UNDO, KEY_MASK_CTRL | KEY_Z)
	edit.add_separator()
	edit.add_item("Clear Placed Props", Act.EDIT_CLEAR_PROPS)
	edit.add_item("Restore Breached Walls", Act.EDIT_RESTORE_WALLS)
	edit.add_item("Reset Exits", Act.EDIT_RESET_EXITS)
	var simm := popup("Simulation")
	simm.add_item("Play / Pause", Act.SIM_PLAY_PAUSE)
	simm.add_item("Reset", Act.SIM_RESET)
	simm.add_separator()
	var speed := sub(simm, "SpeedMenu", "Speed")
	for pair in [["0.25x", Act.SPEED_025], ["0.5x", Act.SPEED_05], ["1x", Act.SPEED_1], ["2x", Act.SPEED_2], ["4x", Act.SPEED_4]]:
		speed.add_radio_check_item(pair[0], pair[1])
	speed.about_to_popup.connect(sync_speed_menu)
	var presets := sub(simm, "PresetsMenu", "Scenario Presets")
	presets.about_to_popup.connect(sync_preset_menu)
	var view := popup("View")
	var cams := sub(view, "CameraMenu", "Camera Modes")
	for pair in [["Orbit", Act.VIEW_CAM_ORBIT], ["Top-Down", Act.VIEW_CAM_TOP], ["Follow", Act.VIEW_CAM_FOLLOW], ["1st-Person", Act.VIEW_CAM_FP]]:
		cams.add_radio_check_item(pair[0], pair[1])
	cams.about_to_popup.connect(sync_camera_menu)
	var cut := sub(view, "CutawayMenu", "Floor Cutaway")
	cut.about_to_popup.connect(sync_floor_menu)
	var ov := sub(view, "OverlaysMenu", "Overlays")
	for pair in [["Heatmap", Act.VIEW_OV_HEATMAP], ["Trails", Act.VIEW_OV_TRAILS], ["Attention", Act.VIEW_OV_ATTENTION], ["Minimap", Act.VIEW_OV_MINIMAP],
			["Lighting", Act.VIEW_OV_LIGHTING], ["Studio Backdrop (Light)", Act.VIEW_OV_STUDIO]]:
		ov.add_check_item(pair[0], pair[1])
	ov.about_to_popup.connect(sync_overlay_menu)
	view.add_separator()
	view.add_item("Reset Camera (Home)", Act.VIEW_RESET_CAMERA)
	view.add_item("Classic HUD", Act.VIEW_CLASSIC_HUD)
	var opt := popup("Optimize")
	opt.add_item("Run Exit Placement Optimizer", Act.OPT_EXITS)
	opt.add_item("Run Bottleneck Auditor", Act.OPT_BOTTLENECK)
	opt.add_item("Run Layout Safety Auditor", Act.OPT_SAFETY)
	opt.add_separator()
	opt.add_item("Clear Optimization Pins", Act.OPT_CLEAR)
	opt.add_item("Revert All Optimizer Edits", Act.OPT_REVERT)
	opt.add_item("Open A/B Report Card", Act.OPT_REPORT)
	var helpm := popup("Help")
	helpm.add_item("Keyboard Shortcuts (F1)", Act.HELP_SHORTCUTS)
	helpm.add_item("About / Controls", Act.HELP_ABOUT)
	rebuild_floor_menu()
	rebuild_preset_menu()


func rebuild_floor_menu() -> void:
	var cut: PopupMenu = submenus["CutawayMenu"]
	cut.clear()
	cut.add_radio_check_item("All Floors", Act.VIEW_FLOOR_ALL)
	for i in floor_count:
		cut.add_radio_check_item("Floor %d" % (i + 1), FLOOR_BASE + i)


func rebuild_preset_menu() -> void:
	var pm: PopupMenu = submenus["PresetsMenu"]
	pm.clear()
	for i in preset_names.size():
		pm.add_item(str(preset_names[i]), PRESET_BASE + i)
	preset_option.clear()
	for i in preset_names.size():
		preset_option.add_item(str(preset_names[i]), i)


func set_presets(names: Array) -> void:
	preset_names = names.duplicate()
	rebuild_preset_menu()


func backrooms_index() -> int:
	for i in preset_names.size():
		if str(preset_names[i]).to_lower().begins_with("backrooms"):
			return i
	return -1


func trigger_backrooms() -> bool:
	var i := backrooms_index()
	backrooms_button.set_pressed_no_signal(building_theme == "backrooms")
	if i < 0:
		return false
	emit_act(Act.PRESET, {"index": i, "name": str(preset_names[i])})
	return true


func set_building_theme(theme_name: String) -> void:
	building_theme = "backrooms" if theme_name == "backrooms" else "default"
	backrooms_button.set_pressed_no_signal(building_theme == "backrooms")
	backrooms_button.text = "Backrooms (Level 0) - active" if building_theme == "backrooms" else "Backrooms (Level 0)"


func set_floor_count(n: int) -> void:
	if n == floor_count:
		return
	floor_count = n
	rebuild_floor_menu()


func sync_speed_menu() -> void:
	var pm: PopupMenu = submenus["SpeedMenu"]
	for i in pm.item_count:
		var v := float(ACT_ARGS.get(pm.get_item_id(i), {}).get("value", -1.0))
		pm.set_item_checked(i, is_equal_approx(v, sim_speed))


func sync_preset_menu() -> void:
	var pm: PopupMenu = submenus["PresetsMenu"]
	var bi := backrooms_index()
	for i in pm.item_count:
		var base := str(preset_names[i]) if i < preset_names.size() else pm.get_item_text(i)
		pm.set_item_text(i, base + "  (active)" if i == bi and building_theme == "backrooms" else base)


func sync_camera_menu() -> void:
	var pm: PopupMenu = submenus["CameraMenu"]
	var want := {"orbit": Act.VIEW_CAM_ORBIT, "top": Act.VIEW_CAM_TOP, "follow": Act.VIEW_CAM_FOLLOW, "fp": Act.VIEW_CAM_FP}
	for i in pm.item_count:
		pm.set_item_checked(i, pm.get_item_id(i) == int(want.get(camera_mode, -1)))


func sync_floor_menu() -> void:
	var pm: PopupMenu = submenus["CutawayMenu"]
	var shown := int(overlay_states.get("floor", -1))
	for i in pm.item_count:
		var id := pm.get_item_id(i)
		pm.set_item_checked(i, (id == Act.VIEW_FLOOR_ALL and shown < 0) or id == FLOOR_BASE + shown)


func sync_overlay_menu() -> void:
	var pm: PopupMenu = submenus["OverlaysMenu"]
	for i in pm.item_count:
		var key := str(ACT_ARGS.get(pm.get_item_id(i), {}).get("overlay", ""))
		pm.set_item_checked(i, bool(overlay_states.get(key, false)))


func set_overlay_states(d: Dictionary) -> void:
	overlay_states.merge(d, true)


func action_for_menu_id(id: int) -> Array:
	if id >= FLOOR_BASE:
		return [&"view_floor", {"index": id - FLOOR_BASE}]
	if id >= PRESET_BASE:
		var i := id - PRESET_BASE
		return [&"preset", {"index": i, "name": str(preset_names[i]) if i < preset_names.size() else ""}]
	if not ACT_NAMES.has(id):
		return [&"", {}]
	return [ACT_NAMES[id], ACT_ARGS.get(id, {}).duplicate()]


func on_menu_id(id: int) -> void:
	var a := action_for_menu_id(id)
	if a[0] == &"":
		return
	action_requested.emit(a[0], a[1])


func menu_entries() -> Array:
	var out := []
	for menu_name in MENU_NAMES:
		var pm: PopupMenu = menus[menu_name]
		collect_entries(menu_name, pm, out)
	return out


func collect_entries(path: String, pm: PopupMenu, out: Array) -> void:
	for i in pm.item_count:
		if pm.is_item_separator(i):
			continue
		var sub_menu := pm.get_item_submenu_node(i)
		if sub_menu != null:
			collect_entries("%s/%s" % [path, pm.get_item_text(i)], sub_menu, out)
			continue
		var a := action_for_menu_id(pm.get_item_id(i))
		out.append({"path": "%s/%s" % [path, pm.get_item_text(i)], "id": pm.get_item_id(i), "action": a[0], "args": a[1]})


func build_left_dock() -> void:
	left_dock.name = "LeftDock"
	left_dock.mouse_filter = Control.MOUSE_FILTER_STOP
	left_dock.clip_contents = true
	left_box.add_theme_constant_override("separation", 4)
	var head := HBoxContainer.new()
	left_title = label("OUTLINER", "Header")
	left_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_title.clip_text = true
	btn_left_collapse = button("◂", "Collapse / expand the outliner dock")
	btn_left_collapse.pressed.connect(func(): set_left_collapsed(not left_collapsed))
	head.add_child(left_title)
	head.add_child(btn_left_collapse)
	left_box.add_child(head)
	filter_edit.placeholder_text = "Search outliner…"
	filter_edit.clear_button_enabled = true
	filter_edit.custom_minimum_size.x = 60
	filter_edit.text_changed.connect(apply_filter)
	left_body.add_theme_constant_override("separation", 4)
	left_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left_body.add_child(filter_edit)
	var quick := HFlowContainer.new()
	quick.name = "QuickActions"
	var b_exp := button("Expand", "Expand every category", "Action")
	b_exp.pressed.connect(func(): set_all_collapsed(false))
	var b_col := button("Collapse", "Collapse every category", "Action")
	b_col.pressed.connect(func(): set_all_collapsed(true))
	var b_ref := button("Refresh", "Rebuild the outliner from the live scene", "Action")
	b_ref.pressed.connect(func():
		outliner_clear()
		set_outliner_model(outliner_model)
		action_requested.emit(&"outliner_refresh", {}))
	var b_foc := button("Focus", "Frame the selected item in the viewport", "Action")
	b_foc.pressed.connect(focus_selected)
	for b in [b_exp, b_col, b_ref, b_foc]:
		quick.add_child(b)
	left_body.add_child(quick)
	outliner.name = "Outliner"
	outliner.columns = 2
	outliner.hide_root = true
	outliner.select_mode = Tree.SELECT_ROW
	outliner.size_flags_vertical = Control.SIZE_EXPAND_FILL
	outliner.custom_minimum_size = Vector2(60, 60)
	outliner.set_column_expand(0, true)
	outliner.set_column_expand(1, false)
	outliner.set_column_custom_minimum_width(1, 22)
	outliner.focus_mode = Control.FOCUS_CLICK
	outliner.button_clicked.connect(on_tree_button)
	outliner.item_selected.connect(on_tree_selected)
	outliner.item_collapsed.connect(on_tree_collapsed)
	var root_item := outliner.create_item()
	root_item.set_text(0, "Scene")
	for r in OUTLINER_ROOTS:
		var it := outliner.create_item(root_item)
		it.set_text(0, r)
		it.set_selectable(0, false)
		it.set_selectable(1, false)
		it.set_custom_color(0, C_MUTED)
		it.set_metadata(0, {"kind": "category", "name": r})
		it.collapsed = r == "Agents"
		outliner_roots[r] = it
	left_body.add_child(outliner)
	left_box.add_child(left_body)
	left_dock.add_child(left_box)
	add_child(left_dock)


func set_all_collapsed(on: bool) -> void:
	for r in outliner_roots:
		outliner_roots[r].collapsed = on
	if not on:
		set_outliner_model(outliner_model)


func outliner_clear() -> void:
	for key in outliner_items.keys():
		var it: TreeItem = outliner_items[key]
		if it != null:
			it.free()
	outliner_items.clear()
	if agent_overflow != null:
		agent_overflow.free()
		agent_overflow = null


func item_label(kind: String, row: Dictionary) -> String:
	return str(row.get("label", "%s %s" % [kind, str(row.get("id", ""))]))


func sync_category(root_name: String, kind: String, rows: Array, key_field: String, button_tex: Texture2D, button_tip: String) -> void:
	var parent: TreeItem = outliner_roots[root_name]
	var want := {}
	var limit := rows.size()
	if kind == "agent":
		limit = mini(rows.size(), AGENT_CAP)
		if parent.collapsed:
			limit = 0
	for i in limit:
		var row: Dictionary = rows[i]
		var key := "%s:%s" % [kind, str(row.get(key_field, i))]
		want[key] = true
		var it: TreeItem = outliner_items.get(key)
		if it == null:
			it = outliner.create_item(parent)
			outliner_items[key] = it
			if button_tex != null:
				it.add_button(1, button_tex, 0, false, button_tip)
		var text := item_label(kind, row)
		if it.get_text(0) != text:
			it.set_text(0, text)
		var meta := row.duplicate()
		meta["kind"] = kind
		it.set_metadata(0, meta)
		var col: Color = row.get("color", C_TEXT)
		it.set_custom_color(0, col)
	for key in outliner_items.keys():
		if str(key).begins_with(kind + ":") and not want.has(key):
			var it: TreeItem = outliner_items[key]
			outliner_items.erase(key)
			it.free()
	parent.set_text(0, "%s (%d)" % [root_name, rows.size()])
	if kind == "agent":
		var extra := rows.size() - AGENT_CAP
		if extra > 0 and not parent.collapsed:
			if agent_overflow == null:
				agent_overflow = outliner.create_item(parent)
				agent_overflow.set_selectable(0, false)
				agent_overflow.set_custom_color(0, C_MUTED)
			agent_overflow.set_text(0, "+%d more…" % extra)
		elif agent_overflow != null:
			agent_overflow.free()
			agent_overflow = null


func set_outliner_model(model: Dictionary) -> void:
	outliner_model = model
	sync_category("Floors", "floor", model.get("floors", []), "index", icon_focus, "Show only this floor")
	sync_category("Exits", "exit", model.get("exits", []), "index", icon_block, "Block / unblock this exit")
	sync_category("Stairs", "stair", model.get("stairs", []), "index", icon_focus, "Focus this stair")
	sync_category("Props", "prop", model.get("props", []), "id", icon_focus, "Focus this prop")
	sync_category("Hazards", "hazard", model.get("hazards", []), "id", icon_focus, "Focus this hazard")
	sync_category("Agents", "agent", model.get("agents", []), "slot", icon_follow, "Follow this agent")
	if filter_edit.text != "":
		apply_filter(filter_edit.text)


func outliner_count(root_name: String) -> int:
	var parent: TreeItem = outliner_roots.get(root_name)
	if parent == null:
		return 0
	var n := 0
	var it := parent.get_first_child()
	while it != null:
		if it != agent_overflow:
			n += 1
		it = it.get_next()
	return n


func outliner_visible_texts() -> Array:
	var out := []
	for r in OUTLINER_ROOTS:
		var it: TreeItem = outliner_roots[r].get_first_child()
		while it != null:
			if it.visible:
				out.append(it.get_text(0))
			it = it.get_next()
	return out


func apply_filter(text: String) -> void:
	var q := text.strip_edges().to_lower()
	for r in OUTLINER_ROOTS:
		var parent: TreeItem = outliner_roots[r]
		var any := false
		var it := parent.get_first_child()
		while it != null:
			var show: bool = q == "" or it.get_text(0).to_lower().contains(q) or r.to_lower().contains(q)
			it.visible = show
			any = any or show
			it = it.get_next()
		parent.visible = q == "" or any
		if q != "" and any:
			parent.collapsed = false


func item_action(meta: Dictionary, from_button: bool) -> Array:
	match str(meta.get("kind", "")):
		"floor":
			return [&"view_floor", {"index": int(meta.get("index", -1))}]
		"exit":
			if from_button:
				return [&"toggle_exit", {"index": int(meta.get("index", -1))}]
			return [&"focus_point", {"pos": meta.get("pos", Vector3.ZERO)}]
		"stair", "hazard":
			return [&"focus_point", {"pos": meta.get("pos", Vector3.ZERO)}]
		"prop":
			if from_button:
				return [&"focus_prop", {"id": str(meta.get("id", ""))}]
			return [&"select_prop", {"id": str(meta.get("id", ""))}]
		"agent":
			if from_button:
				return [&"follow_agent", {"slot": int(meta.get("slot", -1))}]
			return [&"select_agent", {"slot": int(meta.get("slot", -1))}]
	return [&"", {}]


func on_tree_button(item: TreeItem, _column: int, _id: int, _mouse: int) -> void:
	var meta = item.get_metadata(0)
	if not meta is Dictionary:
		return
	var a := item_action(meta, true)
	if a[0] != &"":
		action_requested.emit(a[0], a[1])


func on_tree_selected() -> void:
	var item := outliner.get_selected()
	if item == null:
		return
	var meta = item.get_metadata(0)
	if not meta is Dictionary:
		return
	var a := item_action(meta, false)
	if a[0] != &"":
		action_requested.emit(a[0], a[1])


func on_tree_collapsed(item: TreeItem) -> void:
	if item == outliner_roots.get("Agents") and not item.collapsed:
		set_outliner_model(outliner_model)


func focus_selected() -> void:
	var item := outliner.get_selected()
	if item == null:
		return
	var meta = item.get_metadata(0)
	if meta is Dictionary:
		var a := item_action(meta, true)
		if a[0] != &"":
			action_requested.emit(a[0], a[1])


func set_left_collapsed(on: bool) -> void:
	left_collapsed = on
	left_body.visible = not on
	left_title.visible = not on
	btn_left_collapse.text = "▸" if on else "◂"
	left_dock.theme_type_variation = "Rail" if on else ""
	last_layout_key = ""
	layout_changed.emit()


func set_right_collapsed(on: bool) -> void:
	right_collapsed = on
	right_scroll.visible = not on
	right_title.visible = not on
	btn_right_collapse.text = "◂" if on else "▸"
	right_dock.theme_type_variation = "Rail" if on else ""
	last_layout_key = ""
	layout_changed.emit()


func build_right_dock() -> void:
	right_dock.name = "RightDock"
	right_dock.mouse_filter = Control.MOUSE_FILTER_STOP
	right_dock.clip_contents = true
	right_box.add_theme_constant_override("separation", 4)
	var head := HBoxContainer.new()
	btn_right_collapse = button("▸", "Collapse / expand the details dock")
	btn_right_collapse.pressed.connect(func(): set_right_collapsed(not right_collapsed))
	right_title = label("DETAILS", "Header")
	right_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_title.clip_text = true
	head.add_child(btn_right_collapse)
	head.add_child(right_title)
	right_box.add_child(head)
	right_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	right_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_scroll.custom_minimum_size = Vector2(40, 40)
	sections_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sections_box.add_theme_constant_override("separation", 4)
	right_scroll.add_child(sections_box)
	right_box.add_child(right_scroll)
	right_dock.add_child(right_box)
	add_child(right_dock)
	for i in SECTION_NAMES.size():
		var f := FoldableContainer.new()
		f.name = "Section%d" % i
		f.title = SECTION_NAMES[i]
		f.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		f.mouse_filter = Control.MOUSE_FILTER_PASS
		sections_box.add_child(f)
		sections.append(f)
	build_kpi_section(sections[0])
	build_insights_section(sections[1])
	build_selected_section(sections[2])
	build_scenario_section(sections[3])


func build_kpi_section(f: FoldableContainer) -> void:
	kpi_grid.columns = 2
	kpi_grid.add_theme_constant_override("h_separation", 10)
	kpi_grid.add_theme_constant_override("v_separation", 2)
	for pair in [["state", "State"], ["elapsed", "Elapsed"], ["escaped", "Escaped"], ["active", "Active"], ["fallen", "Fallen"],
			["pinned", "Pinned"], ["casualties", "Casualties"], ["density", "Peak density"], ["speed", "Speed"]]:
		kpi_grid.add_child(label(pair[1], "Muted"))
		var v := label("—")
		v.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		kpi_grid.add_child(v)
		kpi_labels[pair[0]] = v
	f.add_child(kpi_grid)


func build_insights_section(f: FoldableContainer) -> void:
	insights_box.add_theme_constant_override("separation", 4)
	var runs := HFlowContainer.new()
	runs.name = "RunButtons"
	for pair in [["Exits", Act.OPT_EXITS, "Run Exit Placement Optimizer"], ["Bottlenecks", Act.OPT_BOTTLENECK, "Run Bottleneck Auditor"],
			["Safety", Act.OPT_SAFETY, "Run Layout Safety Auditor"]]:
		var b := button("▶ " + pair[0], pair[2], "Primary")
		var act: int = pair[1]
		b.pressed.connect(func(): emit_act(act))
		runs.add_child(b)
	insights_box.add_child(runs)
	insight_status = wrap_label("Run an optimizer to see recommendations.", "Muted")
	insights_box.add_child(insight_status)
	var list := VBoxContainer.new()
	list.name = "InsightList"
	list.add_theme_constant_override("separation", 3)
	insights_box.add_child(list)
	var tail := HFlowContainer.new()
	tail.name = "InsightTail"
	for pair in [["Undo", Act.EDIT_UNDO, "Undo the last optimizer edit (Ctrl+Z)"], ["Revert", Act.OPT_REVERT, "Revert every optimizer edit"],
			["Clear Pins", Act.OPT_CLEAR, "Remove optimization pins from the viewport"], ["A/B Report", Act.OPT_REPORT, "Open the A/B report card"]]:
		var b := button(pair[0], pair[2], "Action")
		var act: int = pair[1]
		b.pressed.connect(func(): emit_act(act))
		tail.add_child(b)
	insights_box.add_child(tail)
	f.add_child(insights_box)


func insight_list() -> VBoxContainer:
	return insights_box.get_node("InsightList")


func add_heading(list: VBoxContainer, text: String) -> void:
	var h := label(text, "Header")
	h.add_theme_color_override("font_color", C_MUTED)
	list.add_child(h)


func add_row(list: VBoxContainer, text: String, color: Color, actions: Array) -> void:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 1)
	var l := wrap_label(text)
	l.add_theme_color_override("font_color", color)
	box.add_child(l)
	if not actions.is_empty():
		var row := HFlowContainer.new()
		for a in actions:
			var b := button(str(a[0]), str(a[3]) if a.size() > 3 else str(a[0]), "Action")
			var act: int = a[1]
			var args: Dictionary = a[2]
			b.pressed.connect(func(): emit_act(act, args))
			row.add_child(b)
			insight_buttons.append(b)
		box.add_child(row)
	list.add_child(box)


func set_insights(data: Dictionary) -> void:
	insights_data = data
	var list := insight_list()
	insight_buttons.clear()
	for c in list.get_children():
		list.remove_child(c)
		c.queue_free()
	insight_status.text = str(data.get("status", "")) if str(data.get("status", "")) != "" else "Run an optimizer to see recommendations."
	var cands: Array = data.get("candidates", [])
	if not cands.is_empty():
		add_heading(list, "TOP EXIT CANDIDATES")
		for c in cands:
			var dl: Dictionary = c.get("deltas", {})
			var rank := int(c.get("rank", 0))
			var col: Color = PIN_COLORS[(rank - 1) % PIN_COLORS.size()]
			add_row(list, "#%d  mean −%.1f%% · P95 −%.1f%% · worst room −%.1f%% · T-clear −%.1f%%" % [rank, float(dl.get("mean_pct", 0.0)),
				float(dl.get("p95_pct", 0.0)), float(dl.get("worst_room_pct", 0.0)), float(dl.get("clear_pct", 0.0))], col,
				[["Apply #%d" % rank, Act.APPLY_CANDIDATE, {"rank": rank}, "Open this exit on the nav grid (reversible)"],
				["Focus", Act.FOCUS_POINT, {"pos": c.get("world_pos", Vector3.ZERO)}, "Frame this candidate"]])
	var bns: Array = data.get("bottlenecks", [])
	if not bns.is_empty():
		add_heading(list, "BOTTLENECKS")
		for b in bns:
			var lvl := str(b.get("level", "WATCH"))
			var col2: Color = C_BAD if lvl == "RED" else (C_WARN if lvl == "AMBER" else C_MUTED)
			var acts := [["Focus", Act.FOCUS_POINT, {"pos": b.get("world_pos", Vector3.ZERO)}, "Frame this choke point"]]
			if str(b.get("fix", "")) != "":
				acts.push_front(["Test Fix", Act.TEST_FIX, {"id": int(b.get("id", 0))}, str(b.get("recommendation", ""))])
			add_row(list, "#%d %s · %s\n→ %s" % [int(b.get("id", 0)), str(b.get("kind", "")).replace("_", " "), str(b.get("summary", "")), str(b.get("recommendation", ""))], col2, acts)
	var iss: Array = data.get("issues", [])
	if not iss.is_empty():
		add_heading(list, "LAYOUT SAFETY")
		for i in iss:
			var sev := str(i.get("severity", "LOW"))
			add_row(list, "[%s] %s" % [sev, str(i.get("reason", ""))], SEV_COLORS.get(sev, C_TEXT),
				[["Focus", Act.FOCUS_PROP, {"id": str(i.get("prop_id", ""))}, "Frame this prop"],
				["Remove", Act.REMOVE_PROP, {"id": str(i.get("prop_id", ""))}, "Remove this prop (reversible)"]])
	var ab: Dictionary = data.get("ab", {})
	if ab.has("mean_s") and int(data.get("edits", 0)) > 0:
		add_heading(list, "A/B vs BASELINE")
		add_row(list, "Mean %.1f s → %.1f s (−%.1f%%) · T-clear %.1f s → %.1f s (−%.1f%%)" % [float(ab.mean_s[0]), float(ab.mean_s[1]), float(ab.mean_s[2]),
			float(ab.t_clear_s[0]), float(ab.t_clear_s[1]), float(ab.t_clear_s[2])], C_GOOD if float(ab.t_clear_s[2]) >= 0.0 else C_BAD, [])
	last_layout_key = ""


func insight_buttons_with(text: String) -> Array:
	var out := []
	for b in insight_buttons:
		if is_instance_valid(b) and b.text.begins_with(text):
			out.append(b)
	return out


func build_selected_section(f: FoldableContainer) -> void:
	selected_box.add_theme_constant_override("separation", 3)
	selected_title = label("Nothing selected", "Header")
	selected_body = wrap_label("Click an agent, prop or exit in the viewport or the outliner.", "Muted")
	selected_box.add_child(selected_title)
	selected_box.add_child(selected_body)
	selected_box.add_child(selected_actions)
	f.add_child(selected_box)
	var color_head := label("OBJECT COLOR", "Header")
	f.add_child(color_head)
	build_prop_color_section(f)


func set_inspector_target(info: Dictionary) -> void:
	var title := str(info.get("title", "Nothing selected"))
	if selected_title.text != title:
		selected_title.text = title
	var body := str(info.get("body", "Click an agent, prop or exit in the viewport or the outliner."))
	if selected_body.text != body:
		selected_body.text = body
	var actions: Array = info.get("actions", [])
	var sig := str(actions)
	if selected_actions.get_meta("sig", "") == sig:
		return
	selected_actions.set_meta("sig", sig)
	for c in selected_actions.get_children():
		selected_actions.remove_child(c)
		c.queue_free()
	for a in actions:
		var b := button(str(a[0]), str(a[0]), "Action")
		var act: int = a[1]
		var args: Dictionary = a[2]
		b.pressed.connect(func(): emit_act(act, args))
		selected_actions.add_child(b)


func build_scenario_section(f: FoldableContainer) -> void:
	scenario_box.add_theme_constant_override("separation", 4)
	scenario_name.placeholder_text = "scenario name"
	scenario_name.text = "demo_scenario"
	scenario_name.custom_minimum_size.x = 60
	scenario_box.add_child(scenario_name)
	var io := HFlowContainer.new()
	for pair in [["Save", Act.FILE_SAVE], ["Load", Act.FILE_LOAD], ["Export", Act.FILE_EXPORT_MD]]:
		var b := button(pair[0], "%s scenario / report" % pair[0], "Action")
		var act: int = pair[1]
		b.pressed.connect(func(): emit_act(act, {"name": scenario_name.text.strip_edges()}))
		io.add_child(b)
	scenario_box.add_child(io)
	preset_option.fit_to_longest_item = false
	preset_option.custom_minimum_size.x = 60
	preset_option.item_selected.connect(func(i: int): emit_act(Act.PRESET, {"index": i, "name": str(preset_names[i]) if i < preset_names.size() else ""}))
	scenario_box.add_child(preset_option)
	backrooms_button = button("Backrooms (Level 0)", "Scenario preset: endless yellow wallpaper, humming fluorescent drop ceiling, no doors, lost unfamiliar wanderers", "Action")
	backrooms_button.name = "BackroomsPreset"
	backrooms_button.toggle_mode = true
	backrooms_button.pressed.connect(trigger_backrooms)
	scenario_box.add_child(backrooms_button)
	var spawn_row := HBoxContainer.new()
	spawn_spin.min_value = 1
	spawn_spin.max_value = 500
	spawn_spin.value = 40
	spawn_spin.custom_minimum_size.x = 60
	spawn_spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var spawn_btn := button("Spawn", "Spawn this many agents across floors", "Action")
	spawn_btn.pressed.connect(func(): emit_act(Act.SPAWN_TOTAL, {"total": int(spawn_spin.value)}))
	spawn_row.add_child(spawn_spin)
	spawn_row.add_child(spawn_btn)
	scenario_box.add_child(spawn_row)
	f.add_child(scenario_box)


func build_status_bar() -> void:
	status_bar.name = "StatusBar"
	status_bar.theme_type_variation = "StatusBar"
	status_bar.mouse_filter = Control.MOUSE_FILTER_STOP
	status_bar.clip_contents = true
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	for key in ["mode", "fps", "step", "agents", "floor", "text"]:
		var l := label("", "Status")
		l.clip_text = true
		if key == "text":
			l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			l.custom_minimum_size.x = 20
		row.add_child(l)
		status_labels[key] = l
	status_bar.add_child(row)
	add_child(status_bar)
	set_status({})


func set_status(d: Dictionary) -> void:
	var texts := {
		"mode": "● %s · %s" % [WS_NAMES[workspace], str(d.get("tool", "Select"))],
		"fps": "%d FPS" % int(d.get("fps", Engine.get_frames_per_second())),
		"step": "C++ %.3f ms/step" % float(d.get("step_ms", 0.0)),
		"agents": "Escaped %d · Active %d" % [int(d.get("escaped", 0)), int(d.get("active", 0))],
		"floor": "Floor %s" % str(d.get("floor", "All")),
		"text": str(d.get("text", "Ready")),
	}
	for k in texts:
		var l: Label = status_labels[k]
		if l.text != texts[k]:
			l.text = texts[k]
	status_labels["mode"].add_theme_color_override("font_color", C_ACCENT)


func set_kpis(d: Dictionary) -> void:
	var total := int(d.get("total", 0))
	var esc := int(d.get("escaped", 0))
	var vals := {
		"state": str(d.get("state", "idle")).capitalize(),
		"elapsed": "%.1f s" % float(d.get("elapsed", 0.0)),
		"escaped": "%d / %d (%.0f%%)" % [esc, total, 100.0 * esc / maxf(total, 1.0)],
		"active": str(int(d.get("active", 0))),
		"fallen": str(int(d.get("fallen", 0))),
		"pinned": str(int(d.get("pinned", 0))),
		"casualties": str(int(d.get("casualties", 0))),
		"density": "%.1f p/m²" % float(d.get("density", 0.0)),
		"speed": "%sx" % str(float(d.get("speed", sim_speed))),
	}
	for k in vals:
		var l: Label = kpi_labels[k]
		if l.text != vals[k]:
			l.text = vals[k]
	set_sim_state(bool(d.get("paused", sim_paused)), float(d.get("speed", sim_speed)), bool(d.get("running", false)))


func set_sim_state(paused: bool, speed: float, running: bool) -> void:
	sim_paused = paused
	sim_speed = speed
	var t := "▶ Play" if paused or not running else "❚❚ Pause"
	if btn_play.text != t:
		btn_play.text = t
	var st := "%sx" % str(snappedf(speed, 0.01))
	if speed_label.text != st:
		speed_label.text = st


func build_dialogs() -> void:
	report_dialog.title = "A/B Report Card"
	report_dialog.name = "ReportCard"
	report_text.fit_content = true
	report_text.bbcode_enabled = true
	report_text.custom_minimum_size = Vector2(480, 120)
	report_dialog.add_child(report_text)
	add_child(report_dialog)
	shortcuts_dialog.title = "Keyboard Shortcuts"
	shortcuts_dialog.name = "Shortcuts"
	shortcuts_dialog.dialog_text = "\n".join([
		"Space  Play / pause          R  Reset simulation",
		"Home  Reset camera           F1  Shortcuts",
		"Ctrl+Z  Undo optimizer edit  Ctrl+S  Save scenario",
		"Ctrl+O  Load scenario        Ctrl+1..4  Workspaces",
		"1-9  Show floor              Tab/N  Next agent",
		"H  Heatmap   T  Trails   M  Minimap   L  Labels",
	])
	add_child(shortcuts_dialog)
	about_dialog.title = "About Evac Studio"
	about_dialog.name = "About"
	about_dialog.dialog_text = "Evac Studio: evacuation simulation, exit placement optimizer,\nbottleneck auditor and layout safety auditor.\n\nLMB select / pan · RMB orbit · Wheel zoom · Outliner on the left,\nDetails on the right, status at the bottom."
	add_child(about_dialog)


func close_dialogs() -> void:
	for d in [report_dialog, shortcuts_dialog, about_dialog]:
		if d.visible:
			d.hide()


func open_report_card(bbcode: String) -> void:
	close_dialogs()
	report_text.text = bbcode
	report_dialog.popup_centered(Vector2i(560, 320))


func open_shortcuts() -> void:
	close_dialogs()
	shortcuts_dialog.popup_centered()


func open_about() -> void:
	close_dialogs()
	about_dialog.popup_centered()


func request_workspace(ws: int) -> void:
	emit_act([Act.WS_SIMULATE, Act.WS_DESIGN, Act.WS_ANALYZE, Act.WS_CLEAN][clampi(ws, 0, 3)])


func set_workspace(ws: int) -> void:
	workspace = clampi(ws, 0, 3) as WS
	for i in pills.size():
		pills[i].set_pressed_no_signal(i == workspace)
	match workspace:
		WS.SIMULATE:
			fold_sections([false, true, true, false])
			set_left_collapsed(false)
			set_right_collapsed(false)
		WS.DESIGN:
			fold_sections([true, false, false, true])
			outliner_roots["Props"].collapsed = false
			outliner_roots["Exits"].collapsed = false
			outliner_roots["Agents"].collapsed = true
			set_left_collapsed(false)
			set_right_collapsed(false)
		WS.ANALYZE:
			fold_sections([false, false, true, true])
			outliner_roots["Exits"].collapsed = false
			outliner_roots["Hazards"].collapsed = false
			set_left_collapsed(false)
			set_right_collapsed(false)
	last_layout_key = ""
	workspace_changed.emit(workspace)
	layout_changed.emit()


func fold_sections(folds: Array) -> void:
	for i in sections.size():
		sections[i].folded = bool(folds[i])


func section_folded(i: int) -> bool:
	return sections[i].folded


func set_host_reserved_rect(r: Rect2, override := true) -> void:
	host_rect = r
	host_override = override
	last_layout_key = ""


func clear_host_override() -> void:
	host_override = false
	last_layout_key = ""


func compute_layout(view: Vector2, ws: int, host: Rect2) -> Dictionary:
	var W := view.x
	var H := view.y
	var s := clampf(H / 1080.0, 0.9, 1.4)
	var top_h := maxf(roundf(32.0 * s), ceilf(top_bar.get_combined_minimum_size().y))
	var status_h := maxf(roundf(24.0 * s), ceilf(status_bar.get_combined_minimum_size().y))
	var timeline_on := timeline_wanted and (ws == WS.SIMULATE or ws == WS.ANALYZE)
	var tl_h := maxf(roundf(36.0 * s), timeline_min_h) if timeline_on else 0.0
	var rail := roundf(28.0 * s)
	var clean := ws == WS.CLEAN
	var left_open := not clean and not left_collapsed
	var right_open := not clean and not right_collapsed
	var left_w := 0.0
	var right_w := 0.0
	var palette_on := palette_wanted and left_open and (ws == WS.SIMULATE or ws == WS.DESIGN)
	if not clean:
		left_w = clampf(roundf(0.18 * W), 220.0 * s, 360.0 * s) if left_open else rail
		if palette_on:
			left_w = maxf(left_w, left_min_width)
		right_w = clampf(roundf(0.21 * W), 260.0 * s, 420.0 * s) if right_open else rail
		if W - left_w - right_w < 0.55 * W:
			var k := (0.45 * W) / (left_w + right_w)
			left_w = floorf(left_w * k)
			right_w = floorf(right_w * k)
	var x_top := 0.0
	var top_y := 0.0
	var host_y := 0.0
	var has_host := host.has_area()
	var narrow_host := has_host and host.end.x <= 0.35 * W
	if has_host and narrow_host:
		x_top = roundf(host.end.x + 8.0)
		host_y = roundf(host.end.y + 6.0)
	elif has_host:
		top_y = roundf(host.end.y + 4.0)
	var y0 := top_y + top_h
	var bottom := H - status_h
	var left_top := maxf(y0, host_y)
	var r := {}
	r["s"] = s
	r["top"] = Rect2(x_top, top_y, W - x_top, top_h)
	r["status"] = Rect2(0.0, bottom, W, status_h)
	r["left"] = Rect2(0.0, left_top, left_w, bottom - left_top) if left_w > 0.0 else Rect2()
	r["left_tools"] = Rect2()
	if palette_on:
		var col_h := bottom - left_top
		var frac := 0.36 if ws == WS.SIMULATE else 0.44
		var out_h := roundf(col_h * frac)
		r["left"] = Rect2(0.0, left_top, left_w, out_h)
		r["left_tools"] = Rect2(0.0, left_top + out_h + 1.0, left_w, bottom - left_top - out_h - 1.0)
	r["right"] = Rect2(W - right_w, y0, right_w, bottom - y0) if right_w > 0.0 else Rect2()
	r["timeline"] = Rect2(left_w, bottom - tl_h, W - left_w - right_w, tl_h) if timeline_on else Rect2()
	var c_top := y0
	if has_host and narrow_host and host.end.x > left_w:
		c_top = maxf(c_top, host_y)
	var c_bottom := bottom - tl_h
	r["center"] = Rect2(left_w, c_top, W - left_w - right_w, maxf(c_bottom - c_top, 0.0))
	r["x_top"] = x_top
	r["y0"] = y0
	r["palette_on"] = palette_on
	r["timeline_on"] = timeline_on
	r["left_w"] = left_w
	r["right_w"] = right_w
	r["top_h"] = top_h
	r["status_h"] = status_h
	r["timeline_h"] = tl_h
	return r


func apply_layout(view: Vector2) -> Dictionary:
	view_size = view
	var s := clampf(view.y / 1080.0, 0.9, 1.4)
	if not is_equal_approx(s, scale_s):
		scale_s = s
		chrome_theme = build_theme(s)
		theme = chrome_theme
	var narrow := view.x < NARROW_WIDTH
	for i in pills.size():
		var t: String = WS_SHORT[i] if narrow else WS_NAMES[i]
		if pills[i].text != t:
			pills[i].text = t
	speed_label.visible = not narrow
	host_spacer.custom_minimum_size.x = 0.0
	regions = compute_layout(view, workspace, host_rect)
	position = Vector2.ZERO
	size = view
	place(top_bar, regions.top)
	place(status_bar, regions.status)
	place(left_dock, regions.left)
	place(right_dock, regions.right)
	place(timeline_slot, regions.timeline)
	return regions


func place(c: Control, r: Rect2) -> void:
	c.visible = r.has_area()
	if not c.visible:
		return
	c.set_anchors_preset(Control.PRESET_TOP_LEFT)
	c.position = r.position
	c.custom_minimum_size = Vector2.ZERO
	c.size = r.size


func panel_rects() -> Dictionary:
	var out := {}
	for pair in [["chrome_top", top_bar], ["chrome_left", left_dock], ["chrome_right", right_dock], ["chrome_status", status_bar]]:
		var c: Control = pair[1]
		if c.visible and c.is_visible_in_tree():
			out[pair[0]] = Rect2(c.position + position, c.size)
	return out


func shortcut_action(event: InputEvent) -> Array:
	if not event is InputEventKey or not event.pressed or event.echo:
		return [&"", {}]
	var vp := get_viewport()
	if vp != null:
		var focus := vp.gui_get_focus_owner()
		if focus is LineEdit or focus is TextEdit or focus is SpinBox:
			return [&"", {}]
	var k: int = event.keycode
	if event.ctrl_pressed:
		match k:
			KEY_Z:
				return [ACT_NAMES[Act.EDIT_UNDO], {}]
			KEY_S:
				return [ACT_NAMES[Act.FILE_SAVE], {}]
			KEY_O:
				return [ACT_NAMES[Act.FILE_LOAD], {}]
			KEY_1, KEY_2, KEY_3, KEY_4:
				return [&"workspace", {"ws": k - KEY_1}]
		return [&"", {}]
	if not handle_transport_keys:
		return [&"", {}]
	match k:
		KEY_SPACE:
			return [ACT_NAMES[Act.SIM_PLAY_PAUSE], {}]
		KEY_R:
			return [ACT_NAMES[Act.SIM_RESET], {}]
		KEY_HOME:
			return [ACT_NAMES[Act.VIEW_RESET_CAMERA], {}]
		KEY_F1:
			return [ACT_NAMES[Act.HELP_SHORTCUTS], {}]
	return [&"", {}]


func _shortcut_input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	var a := shortcut_action(event)
	if a[0] == &"":
		return
	action_requested.emit(a[0], a[1])
	get_viewport().set_input_as_handled()
