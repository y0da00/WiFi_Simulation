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
signal play_pause_requested
signal reset_requested
signal speed_requested(value: float)
signal camera_mode_requested(mode: String)
signal floor_view_requested(index: int)
signal home_requested
signal report_toggle_requested
signal baseline_save_requested
signal baseline_clear_requested
signal heatmap_toggled(enabled: bool)
signal trails_toggled(enabled: bool)
signal ceilings_toggle_requested
signal labels_toggled(enabled: bool)
signal spawn_count_requested(total: int)
signal agent_place_toggle_requested
signal agents_per_floor_requested
signal breach_mode_toggled(enabled: bool)
signal restore_walls_requested
signal scenario_save_requested(scenario_name: String)
signal scenario_load_requested(scenario_name: String)
signal report_export_requested
signal timeline_scrubbed(index: int)
signal timeline_step_requested(delta: int)
signal timeline_live_requested
signal minimap_toggled(enabled: bool)
signal studio_background_toggled(light: bool)
signal studio_action_requested(id: StringName, args: Dictionary)
signal prop_color_changed(color: Color, custom: bool)

const EvacMetrics = preload("res://rl/evac_metrics.gd")
const EvacMinimap = preload("res://rl/evac_minimap.gd")
const StudioChromeScript = preload("res://rl/studio_chrome.gd")
const STUDIO_STATUS_SECONDS = 0.25
const STUDIO_ROUTED = [&"opt_exits", &"opt_bottlenecks", &"opt_safety", &"opt_clear", &"opt_report", &"opt_revert", &"opt_apply_candidate",
	&"opt_test_fix", &"focus_prop", &"remove_prop", &"focus_point", &"select_prop", &"follow_agent", &"select_agent", &"outliner_refresh",
	&"edit_undo", &"edit_reset_exits", &"prop_color"]

const TOAST_SECONDS = 2.6
const EDGE_MARGIN = 8.0
const GAP = 8.0
const PANEL_MARGIN = 10
const FONT_SIZE = 12
const SMALL_FONT = 11
const CAPTION_FONT = 10
const TITLE_FONT = 14
const BIG_FONT = 22
const CONTROLS_FONT_SIZE = 11
const CONTROLS_COL_SEP = 22
const CONTROLS_ROW_SEP = 10
const PALETTE_WIDTH = 260.0
const INSPECTOR_WIDTH = 265.0
const PAGE_WIDTH = 226.0
const TOP_BAR_Y = 10.0
const LEFT_TOP_CLIENT = 205.0
const LEFT_TOP_STANDALONE = 64.0
const RIGHT_TOP = 60.0
const DEFAULT_RESERVE_WIDTH = 620.0
const TOAST_SLOT = 34.0
const RESERVE_CHECK_SECONDS = 0.25
const SPEED_STEPS = [0.5, 1.0, 2.0, 4.0]
const TIMELINE_MAX_WIDTH = 820.0
const TIMELINE_MIN_WIDTH = 300.0
const MINIMAP_MIN_WIDTH = 190.0
const MINIMAP_MAX_WIDTH = 300.0
const MINIMAP_SCREEN_FRACTION = 0.16
const MINIMAP_ASPECT = 0.72
const MINIMAP_MIN_MAP_HEIGHT = 70.0
const DEFAULT_SCENARIO_NAME = "demo_scenario"
const TAB_NAMES = ["Scenario", "Crowd", "Props", "Hazards", "Overlays"]
const PRESETS = [
	["Office Fire", "office_fire", "Ignite spreading fire & smoke with a 90 s timer"],
	["Blocked Exit", "blocked_exit", "Block one exit (agents discover it on sight), 90 s timer"],
	["Stair Crush", "stair_crush", "Dense upper-floor crowd converging on the stairs, 90 s timer"],
	["Timed 60s", "timed_evac", "60-second timed evacuation with rising adrenaline urgency"],
	["Furnished+Signs", "furnished_signs", "Tables, chairs, lamps and readable EXIT signs"],
	["Backrooms", "backrooms", "Backrooms Level 0: yellow wallpaper, damp carpet, fluorescent drop ceiling, no doors, lost unfamiliar wanderers"],
]
const ATTENTION_KINDS = ["Agent", "Door", "Stair", "Exit", "Sign"]

const C_BG = Color(0.0588, 0.0902, 0.1647, 0.92)
const C_BG_SOLID = Color(0.0588, 0.0902, 0.1647, 0.97)
const C_DEEP = Color(0.0078, 0.0235, 0.0902, 0.62)
const C_SURFACE = Color(0.1176, 0.1608, 0.2314, 0.95)
const C_SURFACE_HI = Color(0.1529, 0.2039, 0.2863, 1.0)
const C_BORDER = Color(0.2, 0.2549, 0.3333)
const C_BORDER_HI = Color(0.2784, 0.3333, 0.4118)
const C_TEXT = Color(0.8863, 0.9098, 0.9412)
const C_BRIGHT = Color(0.973, 0.98, 0.988)
const C_MUTED = Color(0.5804, 0.6392, 0.7216)
const C_DIM = Color(0.3922, 0.4549, 0.5451)
const C_CYAN = Color(0.0549, 0.6471, 0.9137)
const C_CYAN_HI = Color(0.2196, 0.7412, 0.9725)
const C_EMERALD = Color(0.0627, 0.7255, 0.5059)
const C_AMBER = Color(0.9608, 0.6196, 0.0431)
const C_CRIMSON = Color(0.9373, 0.2667, 0.2667)
const C_VIOLET = Color(0.655, 0.545, 0.98)
const TEXT_COLOR = C_TEXT
const HEADER_COLOR = C_MUTED
const PROFILE_COLORS = {"child": C_VIOLET, "adult": C_CYAN_HI, "elderly": C_AMBER, "athletic": C_EMERALD}

static var controls_open := false

var root := Control.new()
var theme_res: Theme
var ui_font := SystemFont.new()
var ui_bold := SystemFont.new()
var mono := SystemFont.new()
var chip_styles := {}
var fill_styles := {}
var client_server := false
var reserve_node: Control
var last_reserve := Rect2()
var reserve_check_left := 0.0
var forced_size := Vector2.ZERO

var btn_controls := Button.new()
var top_bar := PanelContainer.new()
var top_rows := VBoxContainer.new()
var bar_groups := []
var bar_layout_key := ""
var g_floor: PanelContainer
var btn_play := Button.new()
var btn_reset := Button.new()
var speed_buttons := {}
var preset_select := OptionButton.new()
var btn_cam_orbit := Button.new()
var btn_cam_top := Button.new()
var btn_cam_follow := Button.new()
var btn_fp := Button.new()
var btn_home := Button.new()
var floor_pills_box := HBoxContainer.new()
var floor_pills := []
var btn_floor_all := Button.new()
var btn_floor_auto := Button.new()
var floor_total := 0
var floor_shown := 0
var floor_auto := false
var sim_running := false
var sim_paused := false
var sim_speed := 1.0
var camera_mode := "orbit"

var btn_tools := Button.new()
var tools_panel := PanelContainer.new()
var palette_box := VBoxContainer.new()
var tools_scroll := ScrollContainer.new()
var tools_box := VBoxContainer.new()
var tab_buttons := []
var tab_pages := []
var preset_buttons := {}
var building_theme := "default"
var active_tab := 0
var tools_expanded := false
var exits_box := HFlowContainer.new()
var last_exit_count := -1
var last_blocked_exits := []
var spawn_count := SpinBox.new()
var btn_mem_loss := Button.new()
var btn_lighting := Button.new()
var btn_attention := Button.new()
var btn_heatmap := Button.new()
var btn_trails := Button.new()
var btn_ceilings := Button.new()
var btn_labels := Button.new()
var btn_report := Button.new()
var btn_baseline := Button.new()
var btn_place_agent := Button.new()
var glb_path_input := LineEdit.new()
var attention_state := false
var mem_loss_state := false
var lighting_state := true
var heatmap_state := false
var trails_state := false
var labels_state := false
var ceilings_state := true

var btn_inspector := Button.new()
var inspector_panel := PanelContainer.new()
var inspector_scroll := ScrollContainer.new()
var inspector_box := VBoxContainer.new()
var inspector_expanded := true
var run_chip: PanelContainer
var elapsed_label: Label
var timer_panel := PanelContainer.new()
var timer_label: Label
var escaped_label: Label
var escaped_bar: ProgressBar
var badge_active: PanelContainer
var badge_fallen: PanelContainer
var badge_pinned: PanelContainer
var badge_casualties: PanelContainer
var alert_chip: PanelContainer
var alert_level := "normal"
var timer_level := "normal"
var floors_box := VBoxContainer.new()
var floor_rows := []
var agent_card := PanelContainer.new()
var agent_empty := PanelContainer.new()
var agent_title: Label
var profile_chip: PanelContainer
var state_chip: PanelContainer
var agent_meta: Label
var stamina_bar := ProgressBar.new()
var stamina_fill := StyleBoxFlat.new()
var stamina_label := Label.new()
var adrenaline_bar := ProgressBar.new()
var adrenaline_fill := StyleBoxFlat.new()
var adrenaline_label := Label.new()
var attention_box := VBoxContainer.new()
var attention_hint: Label
var stats_panel := PanelContainer.new()
var stats_scroll := ScrollContainer.new()
var stats: Label
var kpi := {}
var agent_info := {}
var inspector_height := -1.0

var summary_panel := PanelContainer.new()
var summary_scroll := ScrollContainer.new()
var report_box := VBoxContainer.new()
var summary: Label
var report_status_chip: PanelContainer
var report_subtitle: Label
var report_tiles := {}
var report_grid := GridContainer.new()
var report_floors := GridContainer.new()
var report_delta_box := VBoxContainer.new()
var report_delta_grid := GridContainer.new()
var report_delta_text: Label
var report_baseline_label: Label
var report_data := {}
var report_baseline := {}
var report_delta := {}
var delta_chips := []

var help_panel := PanelContainer.new()
var help_scroll := ScrollContainer.new()
var help_content := VBoxContainer.new()
var help: Label
var controls_grid := GridContainer.new()
var controls_cols := []
var using_structured_help := false

var spawn_popup := PanelContainer.new()
var spawn_floors_box := VBoxContainer.new()
var spawn_spinners := []
var spawn_total_label: Label
var spin_yellow := SpinBox.new()
var spin_green := SpinBox.new()
var spin_red := SpinBox.new()
var spawn_replace_check := CheckBox.new()

var legend_panel := PanelContainer.new()
var legend_box := VBoxContainer.new()
var legend_rows := GridContainer.new()

var toast_panel := PanelContainer.new()
var toast: Label
var toast_left := 0.0
var toast_kind := "info"
var hint: Label
var hint_panel := PanelContainer.new()

var btn_breach := Button.new()
var btn_restore_walls := Button.new()
var breach_caption: Label
var breach_state := false
var breach_count := 0
var scenario_name_input := LineEdit.new()
var btn_scenario_save := Button.new()
var btn_scenario_load := Button.new()
var btn_export := Button.new()
var btn_minimap := Button.new()
var btn_studio := Button.new()
var minimap_state := false
var studio_light := false

var timeline_panel := PanelContainer.new()
var timeline_slider := HSlider.new()
var timeline_label: Label
var btn_step_back := Button.new()
var btn_step_fwd := Button.new()
var btn_live := Button.new()
var timeline_enabled := true
var timeline_has_frames := false
var timeline_live := true
var timeline_count := 0
var timeline_index := -1
var timeline_updating := false

var minimap_panel := PanelContainer.new()
var minimap_title: Label
var minimap: Control

var hud_size := Vector2(1152.0, 648.0)
var last_win_size := Vector2i.ZERO
var last_vis_size := Vector2.ZERO

var studio_mode := false
var chrome
var studio_host_rect := Rect2()
var studio_host_override := false
var studio_status_left := 0.0
var studio_step_ms := 0.0
var studio_status_text := "Ready"
var studio_tool := "Select"
var studio_regions := {}
var studio_layout_busy := false


func _ready() -> void:
	layer = 20
	process_mode = Node.PROCESS_MODE_ALWAYS
	ui_font.font_names = PackedStringArray(["Inter", "Noto Sans", "DejaVu Sans", "Liberation Sans", "Sans-Serif"])
	ui_bold.font_names = ui_font.font_names
	ui_bold.font_weight = 650
	mono.font_names = PackedStringArray(["JetBrains Mono", "DejaVu Sans Mono", "Liberation Mono", "Noto Sans Mono", "Monospace"])
	theme_res = build_theme()
	root.theme = theme_res
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.focus_mode = Control.FOCUS_NONE
	add_child(root)
	build_controls_button()
	build_top_bar()
	build_palette()
	build_inspector()
	build_legend()
	build_report()
	build_help()
	build_spawn_popup()
	build_timeline()
	build_minimap()
	build_toast_and_hint()
	set_controls(default_controls())
	help_panel.visible = controls_open
	update_controls_button()
	var vp = get_viewport()
	if vp != null:
		vp.size_changed.connect(update_scale)
	update_scale()
	call_deferred("update_scale")
	if studio_default_enabled():
		call_deferred("set_studio_mode", true)


func panel_style(color: Color, margin: int, border := Color(0.0, 0.0, 0.0, 0.0), radius := 8) -> StyleBoxFlat:
	var style = StyleBoxFlat.new()
	style.bg_color = color
	if border.a > 0.0:
		style.border_color = border
		style.set_border_width_all(1)
	style.set_corner_radius_all(radius)
	style.set_content_margin_all(margin)
	style.anti_aliasing = true
	return style


func button_style(bg: Color, border: Color, radius := 6, h_margin := 9, v_margin := 4) -> StyleBoxFlat:
	var s = StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(1)
	s.set_corner_radius_all(radius)
	s.content_margin_left = h_margin
	s.content_margin_right = h_margin
	s.content_margin_top = v_margin
	s.content_margin_bottom = v_margin
	s.anti_aliasing = true
	return s


func set_button_variant(th: Theme, variant: String, bg: Color, border: Color, text: Color, radius := 6, h_margin := 9, v_margin := 4) -> void:
	th.set_type_variation(variant, "Button")
	th.set_stylebox("normal", variant, button_style(bg, border, radius, h_margin, v_margin))
	th.set_stylebox("hover", variant, button_style(bg.lightened(0.08), border.lightened(0.18), radius, h_margin, v_margin))
	th.set_stylebox("pressed", variant, button_style(bg.darkened(0.15), border.lightened(0.25), radius, h_margin, v_margin))
	th.set_stylebox("hover_pressed", variant, button_style(bg.darkened(0.1), border.lightened(0.25), radius, h_margin, v_margin))
	th.set_stylebox("disabled", variant, button_style(Color(bg, bg.a * 0.5), Color(border, 0.4), radius, h_margin, v_margin))
	th.set_stylebox("focus", variant, StyleBoxEmpty.new())
	th.set_color("font_color", variant, text)
	th.set_color("font_hover_color", variant, text.lightened(0.15))
	th.set_color("font_pressed_color", variant, text)
	th.set_color("font_hover_pressed_color", variant, text)
	th.set_color("font_focus_color", variant, text)
	th.set_color("font_disabled_color", variant, C_DIM)


func set_label_variant(th: Theme, variant: String, color: Color, size: int, font: Font) -> void:
	th.set_type_variation(variant, "Label")
	th.set_color("font_color", variant, color)
	th.set_font_size("font_size", variant, size)
	th.set_font("font", variant, font)


func set_panel_variant(th: Theme, variant: String, style: StyleBoxFlat) -> void:
	th.set_type_variation(variant, "PanelContainer")
	th.set_stylebox("panel", variant, style)


func build_theme() -> Theme:
	var th := Theme.new()
	th.default_font = ui_font
	th.default_font_size = FONT_SIZE
	th.set_color("font_color", "Label", C_TEXT)
	th.set_constant("line_spacing", "Label", 1)
	var dock := panel_style(C_BG, PANEL_MARGIN, C_BORDER, 8)
	dock.shadow_color = Color(0.0, 0.0, 0.0, 0.35)
	dock.shadow_size = 6
	th.set_stylebox("panel", "PanelContainer", dock)
	set_panel_variant(th, "Dock", dock)
	var bar := panel_style(C_BG, 5, C_BORDER, 8)
	bar.shadow_color = Color(0.0, 0.0, 0.0, 0.35)
	bar.shadow_size = 6
	set_panel_variant(th, "Bar", bar)
	set_panel_variant(th, "Segment", panel_style(C_DEEP, 3, Color(C_BORDER, 0.8), 7))
	set_panel_variant(th, "Card", panel_style(Color(C_SURFACE, 0.55), 8, Color(C_BORDER, 0.9), 6))
	var modal := panel_style(C_BG_SOLID, 16, C_BORDER_HI, 10)
	modal.shadow_color = Color(0.0, 0.0, 0.0, 0.55)
	modal.shadow_size = 18
	set_panel_variant(th, "Modal", modal)
	var tile := panel_style(Color(C_SURFACE, 0.7), 9, Color(C_BORDER, 0.9), 6)
	set_panel_variant(th, "Tile", tile)
	var hint_style := panel_style(C_BG_SOLID, 8, Color(C_AMBER, 0.7), 6)
	hint_style.content_margin_left = 12
	hint_style.content_margin_right = 12
	set_panel_variant(th, "Hint", hint_style)
	th.set_stylebox("normal", "Button", button_style(C_SURFACE, C_BORDER))
	th.set_stylebox("hover", "Button", button_style(C_SURFACE_HI, C_BORDER_HI))
	th.set_stylebox("pressed", "Button", button_style(C_SURFACE.darkened(0.2), C_CYAN_HI))
	th.set_stylebox("hover_pressed", "Button", button_style(C_SURFACE_HI, C_CYAN_HI))
	th.set_stylebox("disabled", "Button", button_style(Color(C_SURFACE, 0.5), Color(C_BORDER, 0.5)))
	th.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	th.set_color("font_color", "Button", C_TEXT)
	th.set_color("font_hover_color", "Button", C_BRIGHT)
	th.set_color("font_pressed_color", "Button", C_BRIGHT)
	th.set_color("font_hover_pressed_color", "Button", C_BRIGHT)
	th.set_color("font_focus_color", "Button", C_TEXT)
	th.set_color("font_disabled_color", "Button", C_DIM)
	th.set_font_size("font_size", "Button", FONT_SIZE)
	set_button_variant(th, "Tool", C_SURFACE, C_BORDER, C_TEXT, 6, 8, 5)
	set_button_variant(th, "ToolActive", Color(C_CYAN, 0.2), C_CYAN_HI, C_BRIGHT, 6, 8, 5)
	set_button_variant(th, "ToolGood", Color(C_EMERALD, 0.2), C_EMERALD, C_BRIGHT, 6, 8, 5)
	set_button_variant(th, "ToolDanger", Color(C_CRIMSON, 0.16), Color(C_CRIMSON, 0.85), C_BRIGHT, 6, 8, 5)
	set_button_variant(th, "ToolCompact", C_SURFACE, C_BORDER, C_TEXT, 6, 3, 5)
	set_button_variant(th, "Pill", Color(C_SURFACE, 0.0), Color(C_BORDER, 0.0), C_MUTED, 5, 9, 3)
	set_button_variant(th, "PillActive", Color(C_CYAN, 0.24), C_CYAN_HI, C_BRIGHT, 5, 9, 3)
	set_button_variant(th, "PillGood", Color(C_EMERALD, 0.2), Color(C_EMERALD, 0.9), C_BRIGHT, 5, 10, 3)
	set_button_variant(th, "PillWarn", Color(C_AMBER, 0.18), Color(C_AMBER, 0.9), C_BRIGHT, 5, 10, 3)
	set_button_variant(th, "PillDanger", Color(C_CRIMSON, 0.2), Color(C_CRIMSON, 0.9), C_BRIGHT, 5, 9, 3)
	set_button_variant(th, "Header", Color(C_SURFACE, 0.92), C_BORDER, C_TEXT, 8, 12, 6)
	set_button_variant(th, "HeaderActive", Color(C_CYAN, 0.16), Color(C_CYAN_HI, 0.75), C_BRIGHT, 8, 12, 6)
	set_button_variant(th, "Ghost", Color(C_SURFACE, 0.0), Color(C_BORDER, 0.0), C_MUTED, 5, 6, 2)
	th.set_type_variation("Tab", "Button")
	var tab_normal := button_style(Color(C_SURFACE, 0.0), Color(C_BORDER, 0.0), 5, 2, 5)
	var tab_hover := button_style(Color(C_SURFACE_HI, 0.7), Color(C_BORDER, 0.0), 5, 2, 5)
	for st in ["normal", "pressed", "hover_pressed", "disabled"]:
		th.set_stylebox(st, "Tab", tab_normal)
	th.set_stylebox("hover", "Tab", tab_hover)
	th.set_stylebox("focus", "Tab", StyleBoxEmpty.new())
	th.set_color("font_color", "Tab", C_MUTED)
	th.set_color("font_hover_color", "Tab", C_TEXT)
	th.set_color("font_pressed_color", "Tab", C_TEXT)
	th.set_font_size("font_size", "Tab", SMALL_FONT)
	th.set_type_variation("TabActive", "Button")
	var tab_active := button_style(Color(C_CYAN, 0.18), Color(C_CYAN_HI, 0.0), 5, 2, 5)
	tab_active.border_color = C_CYAN_HI
	tab_active.border_width_bottom = 2
	for st in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		th.set_stylebox(st, "TabActive", tab_active)
	th.set_stylebox("focus", "TabActive", StyleBoxEmpty.new())
	for st in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color"]:
		th.set_color(st, "TabActive", C_BRIGHT)
	th.set_font_size("font_size", "TabActive", SMALL_FONT)
	th.set_font("font", "TabActive", ui_bold)
	set_label_variant(th, "SectionHeader", C_MUTED, CAPTION_FONT, ui_bold)
	set_label_variant(th, "Title", C_BRIGHT, TITLE_FONT, ui_bold)
	set_label_variant(th, "Muted", C_MUTED, SMALL_FONT, ui_font)
	set_label_variant(th, "Caption", C_DIM, CAPTION_FONT, ui_font)
	set_label_variant(th, "Value", C_TEXT, FONT_SIZE, mono)
	set_label_variant(th, "BigValue", C_BRIGHT, BIG_FONT, mono)
	set_label_variant(th, "TileValue", C_BRIGHT, 17, mono)
	set_label_variant(th, "KeyCap", C_CYAN_HI, SMALL_FONT, mono)
	set_label_variant(th, "ChipText", C_TEXT, SMALL_FONT, ui_bold)
	th.set_stylebox("background", "ProgressBar", panel_style(C_DEEP, 0, Color(C_BORDER, 0.6), 4))
	th.set_stylebox("fill", "ProgressBar", panel_style(C_CYAN, 0, Color(0, 0, 0, 0), 4))
	th.set_color("font_color", "ProgressBar", C_TEXT)
	var edit := button_style(C_DEEP, C_BORDER, 6, 8, 4)
	var edit_focus := button_style(C_DEEP, C_CYAN_HI, 6, 8, 4)
	th.set_stylebox("normal", "LineEdit", edit)
	th.set_stylebox("focus", "LineEdit", edit_focus)
	th.set_stylebox("read_only", "LineEdit", edit)
	th.set_color("font_color", "LineEdit", C_TEXT)
	th.set_color("font_placeholder_color", "LineEdit", C_DIM)
	th.set_color("caret_color", "LineEdit", C_CYAN_HI)
	th.set_color("selection_color", "LineEdit", Color(C_CYAN, 0.35))
	th.set_font_size("font_size", "LineEdit", FONT_SIZE)
	for st in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		th.set_stylebox(st, "OptionButton", button_style(C_SURFACE if st != "hover" else C_SURFACE_HI, C_BORDER if st != "hover" else C_BORDER_HI, 5, 10, 3))
	th.set_stylebox("focus", "OptionButton", StyleBoxEmpty.new())
	th.set_color("font_color", "OptionButton", C_TEXT)
	th.set_color("font_hover_color", "OptionButton", C_BRIGHT)
	th.set_color("font_pressed_color", "OptionButton", C_BRIGHT)
	th.set_font_size("font_size", "OptionButton", FONT_SIZE)
	var popup := panel_style(C_BG_SOLID, 6, C_BORDER_HI, 6)
	th.set_stylebox("panel", "PopupMenu", popup)
	th.set_stylebox("hover", "PopupMenu", panel_style(Color(C_CYAN, 0.22), 0, Color(0, 0, 0, 0), 4))
	th.set_color("font_color", "PopupMenu", C_TEXT)
	th.set_color("font_hover_color", "PopupMenu", C_BRIGHT)
	th.set_color("font_disabled_color", "PopupMenu", C_DIM)
	th.set_font_size("font_size", "PopupMenu", FONT_SIZE)
	th.set_stylebox("panel", "TooltipPanel", panel_style(C_BG_SOLID, 7, C_BORDER_HI, 5))
	th.set_color("font_color", "TooltipLabel", C_TEXT)
	th.set_font_size("font_size", "TooltipLabel", SMALL_FONT)
	th.set_color("font_color", "CheckBox", C_TEXT)
	th.set_color("font_hover_color", "CheckBox", C_BRIGHT)
	th.set_color("font_pressed_color", "CheckBox", C_TEXT)
	th.set_color("font_hover_pressed_color", "CheckBox", C_BRIGHT)
	for st in ["normal", "hover", "pressed", "hover_pressed", "focus"]:
		th.set_stylebox(st, "CheckBox", StyleBoxEmpty.new())
	var sep_line := StyleBoxLine.new()
	sep_line.color = Color(C_BORDER, 0.9)
	sep_line.thickness = 1
	th.set_stylebox("separator", "HSeparator", sep_line)
	th.set_constant("separation", "HSeparator", 6)
	for sb in ["VScrollBar", "HScrollBar"]:
		th.set_stylebox("scroll", sb, panel_style(Color(0, 0, 0, 0), 0, Color(0, 0, 0, 0), 3))
		th.set_stylebox("grabber", sb, panel_style(Color(C_BORDER_HI, 0.8), 3, Color(0, 0, 0, 0), 3))
		th.set_stylebox("grabber_highlight", sb, panel_style(Color(C_MUTED, 0.8), 3, Color(0, 0, 0, 0), 3))
		th.set_stylebox("grabber_pressed", sb, panel_style(C_CYAN_HI, 3, Color(0, 0, 0, 0), 3))
	return th


func make_label(text: String, variation := "", align := HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var l := Label.new()
	l.text = text
	if variation != "":
		l.theme_type_variation = variation
	l.horizontal_alignment = align
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.focus_mode = Control.FOCUS_NONE
	return l


func style_label(label: Label, font_size: int, color := TEXT_COLOR) -> void:
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.focus_mode = Control.FOCUS_NONE


func make_button(text: String, tip: String, variation := "Tool", min_size := Vector2.ZERO) -> Button:
	var b := Button.new()
	style_button(b, text, tip, min_size, variation)
	return b


func style_button(btn: Button, text: String, tip: String, min_size: Vector2, variation := "Tool") -> void:
	btn.text = text
	btn.tooltip_text = tip
	btn.custom_minimum_size = min_size
	btn.theme_type_variation = variation
	btn.mouse_filter = Control.MOUSE_FILTER_STOP
	btn.focus_mode = Control.FOCUS_NONE
	btn.clip_text = false


func set_variant(btn: Control, variation: String) -> void:
	if btn.theme_type_variation != variation:
		btn.theme_type_variation = variation


func hbox(sep := 4) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", sep)
	h.mouse_filter = Control.MOUSE_FILTER_PASS
	return h


func vbox(sep := 6) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", sep)
	v.mouse_filter = Control.MOUSE_FILTER_PASS
	return v


func spacer() -> Control:
	var c := Control.new()
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


func expand(c: Control) -> Control:
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return c


func chip_style(color: Color) -> StyleBoxFlat:
	var key := color.to_html()
	if not chip_styles.has(key):
		var s := panel_style(Color(color, 0.16), 0, Color(color, 0.6), 10)
		s.content_margin_left = 9
		s.content_margin_right = 9
		s.content_margin_top = 2
		s.content_margin_bottom = 2
		chip_styles[key] = s
	return chip_styles[key]


func fill_style(color: Color) -> StyleBoxFlat:
	var key := color.to_html()
	if not fill_styles.has(key):
		fill_styles[key] = panel_style(color, 0, Color(0, 0, 0, 0), 4)
	return fill_styles[key]


func make_chip(text: String, color: Color) -> PanelContainer:
	var p := PanelContainer.new()
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var l := make_label(text, "ChipText", HORIZONTAL_ALIGNMENT_CENTER)
	p.add_child(l)
	set_chip(p, text, color)
	return p


func set_chip(p: PanelContainer, text: String, color: Color) -> void:
	var l: Label = p.get_child(0)
	if l.text != text:
		l.text = text
	if p.has_meta("color") and p.get_meta("color") == color:
		return
	p.add_theme_stylebox_override("panel", chip_style(color))
	l.add_theme_color_override("font_color", color.lightened(0.4))
	p.set_meta("color", color)


func chip_text(p: PanelContainer) -> String:
	return (p.get_child(0) as Label).text


func chip_color(p: PanelContainer) -> Color:
	return p.get_meta("color", Color.WHITE)


func make_bar(color: Color, height := 8.0) -> ProgressBar:
	var b := ProgressBar.new()
	b.min_value = 0.0
	b.max_value = 1.0
	b.step = 0.001
	b.show_percentage = false
	b.custom_minimum_size = Vector2(40, height)
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_theme_stylebox_override("fill", fill_style(color))
	return b


func section_header(parent: Control, text: String) -> Label:
	var l := make_label(text.to_upper(), "SectionHeader")
	parent.add_child(l)
	return l


func caption(parent: Control, text: String) -> Label:
	var l := make_label(text, "Caption")
	parent.add_child(l)
	return l


func segment() -> PanelContainer:
	var p := PanelContainer.new()
	p.theme_type_variation = "Segment"
	p.mouse_filter = Control.MOUSE_FILTER_PASS
	p.add_child(hbox(2))
	return p


func segment_box(p: PanelContainer) -> HBoxContainer:
	return p.get_child(0)


func build_controls_button() -> void:
	style_button(btn_controls, "Controls  F1", "Keyboard & mouse shortcuts (K / F1)", Vector2(0, 26), "Tool")
	btn_controls.pressed.connect(toggle_help)
	root.add_child(btn_controls)


func update_controls_button() -> void:
	set_variant(btn_controls, "ToolActive" if help_panel.visible else "Tool")


func build_top_bar() -> void:
	top_bar.theme_type_variation = "Bar"
	top_bar.mouse_filter = Control.MOUSE_FILTER_STOP
	top_rows.add_theme_constant_override("separation", 5)
	top_rows.mouse_filter = Control.MOUSE_FILTER_PASS
	top_bar.add_child(top_rows)
	root.add_child(top_bar)
	var g_sim := segment()
	style_button(btn_play, "▶  Play", "Run / pause the simulation (Space)", Vector2(76, 0), "PillGood")
	btn_play.pressed.connect(func(): play_pause_requested.emit())
	style_button(btn_reset, "↺  Reset", "Restart the evacuation run (Enter)", Vector2.ZERO, "Pill")
	btn_reset.pressed.connect(func(): reset_requested.emit())
	segment_box(g_sim).add_child(btn_play)
	segment_box(g_sim).add_child(btn_reset)
	var g_speed := segment()
	var sl := make_label("Speed", "Caption")
	sl.custom_minimum_size.x = 38
	sl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	segment_box(g_speed).add_child(sl)
	for v in SPEED_STEPS:
		var b := make_button(speed_text(v), "Simulation speed %s (+ / -)" % speed_text(v), "Pill")
		var val: float = v
		b.pressed.connect(func(): speed_requested.emit(val))
		segment_box(g_speed).add_child(b)
		speed_buttons[v] = b
	var g_preset := segment()
	preset_select.focus_mode = Control.FOCUS_NONE
	preset_select.tooltip_text = "Apply a scenario preset to the running simulation"
	preset_select.add_item("Scenario preset…", 0)
	for i in PRESETS.size():
		preset_select.add_item(PRESETS[i][0], i + 1)
	preset_select.custom_minimum_size = Vector2(150, 0)
	preset_select.item_selected.connect(on_preset_selected)
	segment_box(g_preset).add_child(preset_select)
	var g_cam := segment()
	style_button(btn_cam_orbit, "Orbit", "Free orbit camera (RMB drag)", Vector2.ZERO, "PillActive")
	btn_cam_orbit.pressed.connect(func(): camera_mode_requested.emit("orbit"))
	style_button(btn_cam_top, "Top-Down", "Plan view (T)", Vector2.ZERO, "Pill")
	btn_cam_top.pressed.connect(func(): camera_mode_requested.emit("top"))
	style_button(btn_cam_follow, "Follow", "Follow the selected agent (F)", Vector2.ZERO, "Pill")
	btn_cam_follow.pressed.connect(func(): camera_mode_requested.emit("follow"))
	style_button(btn_fp, "1st Person (V)", "First-person control of the selected agent (V, Esc exits)", Vector2.ZERO, "Pill")
	btn_fp.pressed.connect(func(): first_person_toggled.emit())
	style_button(btn_home, "⌂ Home", "Frame the whole building (Home)", Vector2.ZERO, "Pill")
	btn_home.pressed.connect(func(): home_requested.emit())
	for b in [btn_cam_orbit, btn_cam_top, btn_cam_follow, btn_fp, btn_home]:
		segment_box(g_cam).add_child(b)
	g_floor = segment()
	var fl := make_label("Floor", "Caption")
	fl.custom_minimum_size.x = 36
	fl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	segment_box(g_floor).add_child(fl)
	style_button(btn_floor_all, "All", "Show every floor", Vector2.ZERO, "Pill")
	btn_floor_all.pressed.connect(func(): floor_view_requested.emit(maxi(floor_total - 1, 0)))
	segment_box(g_floor).add_child(btn_floor_all)
	floor_pills_box.add_theme_constant_override("separation", 2)
	floor_pills_box.mouse_filter = Control.MOUSE_FILTER_PASS
	segment_box(g_floor).add_child(floor_pills_box)
	style_button(btn_floor_auto, "Auto", "Cutaway follows the selected agent (0)", Vector2.ZERO, "Pill")
	btn_floor_auto.pressed.connect(func(): floor_follow_pressed.emit())
	segment_box(g_floor).add_child(btn_floor_auto)
	g_floor.visible = false
	bar_groups = [g_sim, g_speed, g_preset, g_cam, g_floor]
	arrange_bar(INF)


func speed_text(v: float) -> String:
	return ("%.1fx" % v) if v < 1.0 else ("%dx" % int(v))


func on_preset_selected(index: int) -> void:
	if index <= 0 or index > PRESETS.size():
		return
	preset_requested.emit(PRESETS[index - 1][1])


func arrange_bar(max_w: float) -> void:
	var sep := 6.0
	var rows := []
	var cur := []
	var cur_w := 0.0
	for g in bar_groups:
		if not g.visible:
			continue
		var w: float = g.get_combined_minimum_size().x
		if not cur.is_empty() and cur_w + sep + w > max_w:
			rows.append(cur)
			cur = []
			cur_w = 0.0
		cur_w += (sep if not cur.is_empty() else 0.0) + w
		cur.append(g)
	if not cur.is_empty():
		rows.append(cur)
	var key_parts := []
	for r in rows:
		var ids := []
		for g in r:
			ids.append(str(bar_groups.find(g)))
		key_parts.append(",".join(ids))
	var key := "|".join(key_parts)
	if key == bar_layout_key:
		return
	bar_layout_key = key
	for g in bar_groups:
		if g.get_parent() != null:
			g.get_parent().remove_child(g)
	for child in top_rows.get_children():
		top_rows.remove_child(child)
		child.queue_free()
	for r in rows:
		var hb := hbox(int(sep))
		hb.alignment = BoxContainer.ALIGNMENT_CENTER
		for g in r:
			hb.add_child(g)
		top_rows.add_child(hb)
	for g in bar_groups:
		if g.get_parent() == null:
			top_rows.add_child(g)
	top_bar.reset_size()


func top_bar_rows() -> int:
	var n := 0
	for c in top_rows.get_children():
		if c is HBoxContainer:
			n += 1
	return n


func set_sim_state(running: bool, paused: bool, speed: float) -> void:
	sim_running = running
	sim_paused = paused
	sim_speed = speed
	var playing := running and not paused
	var want := "❚❚  Pause" if playing else "▶  Play"
	if btn_play.text != want:
		btn_play.text = want
	set_variant(btn_play, "PillWarn" if playing else "PillGood")
	for v in speed_buttons:
		set_variant(speed_buttons[v], "PillActive" if running and absf(float(v) - speed) < 0.01 else "Pill")
	if run_chip != null:
		var st := str(kpi.get("state", ""))
		if st == "complete":
			set_chip(run_chip, "COMPLETE", C_EMERALD)
		elif not running:
			set_chip(run_chip, "IDLE", C_DIM)
		elif paused:
			set_chip(run_chip, "PAUSED", C_AMBER)
		else:
			set_chip(run_chip, "LIVE", C_CYAN_HI)


func set_camera_mode(mode: String) -> void:
	camera_mode = mode
	set_variant(btn_cam_orbit, "PillActive" if mode == "orbit" else "Pill")
	set_variant(btn_cam_top, "PillActive" if mode == "top" else "Pill")
	set_variant(btn_cam_follow, "PillActive" if mode == "follow" else "Pill")
	set_variant(btn_fp, "PillActive" if mode == "fp" else "Pill")


func set_floor_info(shown: int, total: int, auto: bool) -> void:
	floor_shown = shown
	floor_auto = auto
	var rebuilt := false
	if total != floor_total or floor_pills.size() != maxi(total, 0):
		floor_total = total
		for b in floor_pills:
			floor_pills_box.remove_child(b)
			b.queue_free()
		floor_pills = []
		for i in maxi(total, 0):
			var b := make_button("F%d" % (i + 1), "Cutaway: show floors 1-%d (%d)" % [i + 1, i + 1], "Pill")
			var idx := i
			b.pressed.connect(func(): floor_view_requested.emit(idx))
			floor_pills_box.add_child(b)
			floor_pills.append(b)
		rebuilt = true
	var show_all := total > 0 and shown >= total - 1
	set_variant(btn_floor_all, "PillActive" if show_all else "Pill")
	for i in floor_pills.size():
		set_variant(floor_pills[i], "PillActive" if i == shown and not show_all else "Pill")
	set_variant(btn_floor_auto, "PillActive" if auto else "Pill")
	if g_floor.visible != (total > 0):
		g_floor.visible = total > 0
		rebuilt = true
	if rebuilt:
		bar_layout_key = ""
		layout_panels()


func build_palette() -> void:
	style_button(btn_tools, "☰   Tool Palette   ▸", "Expand or collapse the tool palette", Vector2(PALETTE_WIDTH, 30), "Header")
	btn_tools.alignment = HORIZONTAL_ALIGNMENT_LEFT
	btn_tools.pressed.connect(toggle_tools)
	root.add_child(btn_tools)
	tools_panel.theme_type_variation = "Dock"
	tools_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	tools_panel.visible = false
	palette_box.add_theme_constant_override("separation", 6)
	palette_box.mouse_filter = Control.MOUSE_FILTER_PASS
	var tabs := hbox(2)
	for i in TAB_NAMES.size():
		var b := make_button(TAB_NAMES[i], "%s tools" % TAB_NAMES[i], "Tab")
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var idx := i
		b.pressed.connect(func(): select_tab(idx))
		tabs.add_child(b)
		tab_buttons.append(b)
	palette_box.add_child(tabs)
	palette_box.add_child(HSeparator.new())
	tools_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	tools_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	tools_scroll.follow_focus = false
	tools_scroll.focus_mode = Control.FOCUS_NONE
	tools_scroll.mouse_filter = Control.MOUSE_FILTER_STOP
	tools_box.add_theme_constant_override("separation", 0)
	tools_box.mouse_filter = Control.MOUSE_FILTER_PASS
	tools_scroll.add_child(tools_box)
	palette_box.add_child(tools_scroll)
	tools_panel.add_child(palette_box)
	root.add_child(tools_panel)
	for builder in [build_scenario_page, build_crowd_page, build_props_page, build_hazards_page, build_overlays_page]:
		var page := vbox(7)
		page.custom_minimum_size.x = PAGE_WIDTH
		builder.call(page)
		tools_box.add_child(page)
		tab_pages.append(page)
	select_tab(0)


func select_tab(index: int) -> void:
	active_tab = clampi(index, 0, TAB_NAMES.size() - 1)
	for i in tab_buttons.size():
		set_variant(tab_buttons[i], "TabActive" if i == active_tab else "Tab")
		tab_pages[i].visible = i == active_tab
	tools_scroll.scroll_vertical = 0
	if tools_panel.visible:
		layout_panels()


func tab_index(tab_name: String) -> int:
	return TAB_NAMES.find(tab_name)


func button_row(parent: Control, buttons: Array) -> HBoxContainer:
	var r := hbox(5)
	for b in buttons:
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		r.add_child(b)
	parent.add_child(r)
	return r


func full(parent: Control, b: Button) -> Button:
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(b)
	return b


func build_scenario_page(page: VBoxContainer) -> void:
	section_header(page, "Scenario presets")
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 5)
	grid.add_theme_constant_override("v_separation", 5)
	for spec in PRESETS:
		var b := make_button(spec[0], spec[2], "Tool")
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var pname: String = spec[1]
		b.pressed.connect(func(): preset_requested.emit(pname))
		b.name = "Preset_%s" % pname
		preset_buttons[pname] = b
		grid.add_child(b)
	page.add_child(grid)
	section_header(page, "Run & results")
	full(page, make_button("↺  Reset Simulation", "Restart the evacuation run (Enter)", "Tool")).pressed.connect(func(): reset_requested.emit())
	style_button(btn_report, "Evacuation Report", "Open / close the evacuation summary card", Vector2.ZERO, "Tool")
	btn_report.pressed.connect(func(): report_toggle_requested.emit())
	style_button(btn_baseline, "Save as Baseline", "Store this run's metrics for A/B comparison", Vector2.ZERO, "ToolGood")
	btn_baseline.pressed.connect(func(): baseline_save_requested.emit())
	full(page, btn_report)
	full(page, btn_baseline)
	full(page, make_button("Clear Baseline", "Forget the saved A/B baseline", "Tool")).pressed.connect(func(): baseline_clear_requested.emit())
	section_header(page, "Scenario files")
	scenario_name_input.text = DEFAULT_SCENARIO_NAME
	scenario_name_input.placeholder_text = DEFAULT_SCENARIO_NAME
	scenario_name_input.tooltip_text = "Scenario name: saved to WiFi_Simulation_exp/scenarios/<name>.json"
	scenario_name_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page.add_child(scenario_name_input)
	style_button(btn_scenario_save, "Save Scenario", "Save props, blocked exits, timer, fire sources and breached walls", Vector2.ZERO, "ToolGood")
	btn_scenario_save.pressed.connect(func(): scenario_save_requested.emit(scenario_name()))
	style_button(btn_scenario_load, "Load Scenario", "Load the named scenario and apply it to the run", Vector2.ZERO, "Tool")
	btn_scenario_load.pressed.connect(func(): scenario_load_requested.emit(scenario_name()))
	button_row(page, [btn_scenario_save, btn_scenario_load])
	section_header(page, "Escape timer")
	var t_row := hbox(4)
	for tspec in [["Off", 0.0], ["30s", 30.0], ["60s", 60.0], ["90s", 90.0], ["120s", 120.0]]:
		var secs: float = tspec[1]
		var tb := make_button(tspec[0], "Set the escape countdown to %s" % tspec[0], "ToolCompact")
		tb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tb.pressed.connect(func(): time_limit_requested.emit(secs))
		t_row.add_child(tb)
	page.add_child(t_row)
	section_header(page, "Exit blocking")
	exits_box.add_theme_constant_override("h_separation", 4)
	exits_box.add_theme_constant_override("v_separation", 4)
	exits_box.custom_minimum_size = Vector2(PAGE_WIDTH, 26)
	exits_box.mouse_filter = Control.MOUSE_FILTER_PASS
	page.add_child(exits_box)
	caption(page, "Click an exit to block / unblock it.\nAgents only discover blockages on sight.")
	set_exits(0, [])


func build_crowd_page(page: VBoxContainer) -> void:
	section_header(page, "Spawn agents")
	var r := hbox(5)
	r.add_child(make_label("Agents", "Muted"))
	spawn_count.min_value = 1
	spawn_count.max_value = 64
	spawn_count.step = 1
	spawn_count.value = 12
	spawn_count.custom_minimum_size = Vector2(84, 0)
	spawn_count.tooltip_text = "Total agents to spread evenly over all floors"
	r.add_child(spawn_count)
	var go := make_button("Spawn", "Replace the crowd with this many agents spread over every floor", "ToolActive")
	go.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	go.pressed.connect(func():
		var le := spawn_count.get_line_edit()
		if le.has_focus():
			spawn_count.apply()
			le.release_focus()
		spawn_count_requested.emit(int(spawn_count.value))
	)
	r.add_child(go)
	page.add_child(r)
	caption(page, "Spreads agents evenly over all floors\nand replaces the current crowd.")
	full(page, make_button("Per-Floor Spawn…", "Choose exact agent counts per floor and the knowledge split", "Tool")).pressed.connect(func(): open_spawn_popup(maxi(spawn_spinners.size(), maxi(floor_total, 1)), [0.14, 0.85, 0.01]))
	style_button(btn_place_agent, "Place Agent (X)", "Toggle click-to-place agent mode", Vector2.ZERO, "Tool")
	btn_place_agent.pressed.connect(func(): agent_place_toggle_requested.emit())
	var per_floor := make_button("+1 / Floor", "Add one agent on every floor (Shift+X)", "Tool")
	per_floor.pressed.connect(func(): agents_per_floor_requested.emit())
	button_row(page, [btn_place_agent, per_floor])
	section_header(page, "Behaviour")
	style_button(btn_mem_loss, "Mem Loss: OFF", "Toggle panic-induced Hebbian memory loss under high adrenaline", Vector2.ZERO, "Tool")
	btn_mem_loss.pressed.connect(func():
		mem_loss_state = not mem_loss_state
		sync_toggle(btn_mem_loss, "Mem Loss", mem_loss_state)
		memory_loss_toggled.emit(mem_loss_state)
	)
	full(page, btn_mem_loss)
	caption(page, "Under high adrenaline agents may forget\nlearned routes (panic memory loss).")



const PROP_SWATCHES = [
	["Oak", Color(0.62, 0.42, 0.24)],
	["Slate", Color(0.42, 0.46, 0.52)],
	["Crimson", Color(0.78, 0.12, 0.16)],
	["Emerald", Color(0.08, 0.58, 0.32)],
	["Cobalt", Color(0.12, 0.32, 0.80)],
	["Amber", Color(0.95, 0.66, 0.12)],
]
var prop_color_picker := ColorPickerButton.new()
var prop_color_default_btn := Button.new()
var prop_swatch_buttons := []
var prop_color_custom := false
var prop_color_value := Color(0.62, 0.42, 0.24)


func build_prop_color_row(page: Control) -> void:
	section_header(page, "Object color")
	var row := hbox(5)
	prop_color_picker.edit_alpha = false
	prop_color_picker.color = prop_color_value
	prop_color_picker.custom_minimum_size = Vector2(64, 28)
	prop_color_picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	prop_color_picker.tooltip_text = "Pick the color for the next object you place, or recolor the selected object"
	prop_color_picker.focus_mode = Control.FOCUS_NONE
	prop_color_picker.color_changed.connect(func(c: Color): choose_prop_color(c, true))
	row.add_child(prop_color_picker)
	style_button(prop_color_default_btn, "Default", "Use each object's own default material color", Vector2.ZERO, "Tool")
	prop_color_default_btn.pressed.connect(func(): choose_prop_color(prop_color_value, false))
	row.add_child(prop_color_default_btn)
	page.add_child(row)
	var swatches := HFlowContainer.new()
	swatches.add_theme_constant_override("h_separation", 4)
	swatches.add_theme_constant_override("v_separation", 4)
	for sw in PROP_SWATCHES:
		var b := Button.new()
		b.custom_minimum_size = Vector2(26, 22)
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
		b.pressed.connect(func(): choose_prop_color(col, true))
		swatches.add_child(b)
		prop_swatch_buttons.append(b)
	page.add_child(swatches)
	caption(page, "Applies to the next placed object and\nto the selected object right away.")
	refresh_prop_color_ui()


func choose_prop_color(color: Color, custom: bool) -> void:
	prop_color_custom = custom
	if custom:
		prop_color_value = Color(color.r, color.g, color.b)
	refresh_prop_color_ui()
	if chrome != null and is_instance_valid(chrome):
		chrome.set_prop_color_state(prop_color_value, prop_color_custom)
	prop_color_changed.emit(prop_color_value, prop_color_custom)


func set_prop_color_state(color: Color, custom: bool) -> void:
	prop_color_custom = custom
	if custom:
		prop_color_value = Color(color.r, color.g, color.b)
	refresh_prop_color_ui()
	if chrome != null and is_instance_valid(chrome):
		chrome.set_prop_color_state(prop_color_value, prop_color_custom)


func refresh_prop_color_ui() -> void:
	prop_color_picker.set_pick_color(prop_color_value)
	prop_color_default_btn.theme_type_variation = "Tool" if prop_color_custom else "ToolActive"


func build_props_page(page: VBoxContainer) -> void:
	section_header(page, "Place objects")
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 5)
	grid.add_theme_constant_override("v_separation", 5)
	for fspec in [
		["Table", "table", "Place a solid table on the shown floor"],
		["Chair", "chair", "Place a solid chair on the shown floor"],
		["Lamp", "lamp", "Place a floor lamp obstacle on the shown floor"],
		["Exit Sign", "exit_sign", "Place an overhead EXIT sign agents perceive in their FOV"],
	]:
		var fkind: String = fspec[1]
		var fb := make_button(fspec[0], fspec[2], "Tool")
		fb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		fb.pressed.connect(func(): place_prop_requested.emit(fkind))
		grid.add_child(fb)
	page.add_child(grid)
	build_prop_color_row(page)
	caption(page, "A ghost preview follows the cursor:\nLMB place · Shift+LMB keep placing\nR / Shift+R rotate · RMB / Esc cancel")
	section_header(page, "Edit placed objects")
	caption(page, "LMB select & drag · R rotate 15°\nW / S move floor · Del remove · Esc deselect")
	section_header(page, "Import custom .glb")
	glb_path_input.placeholder_text = "/path/to/model.glb"
	glb_path_input.tooltip_text = "Absolute path to a .glb or .gltf file to import as a physical obstacle"
	glb_path_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page.add_child(glb_path_input)
	full(page, make_button("Import .glb", "Load the model with auto box collision and place it with the ghost preview", "Tool")).pressed.connect(func(): glb_import_requested.emit(glb_path_input.text))
	full(page, make_button("Clear Placed Objects", "Remove all placed furniture, boxes and exit signs", "ToolDanger")).pressed.connect(func(): clear_props_requested.emit())


func build_hazards_page(page: VBoxContainer) -> void:
	section_header(page, "Fire & smoke")
	var ign := make_button("Ignite Fire", "Ignite spreading fire & smoke on the shown floor", "ToolDanger")
	ign.pressed.connect(func(): ignite_fire_requested.emit())
	var clr := make_button("Clear Fire", "Extinguish all fire and smoke", "Tool")
	clr.pressed.connect(func(): clear_fire_requested.emit())
	button_row(page, [ign, clr])
	caption(page, "Fire ignites on the floor currently shown\nand spreads with smoke over time.")
	section_header(page, "Structural breaching")
	style_button(btn_breach, "Breach Wall", "Toggle breach mode: click a wall segment on the shown floor to knock it out (B)", Vector2.ZERO, "ToolDanger")
	btn_breach.pressed.connect(func():
		set_toggle_state("breach", not breach_state)
		breach_mode_toggled.emit(breach_state)
	)
	style_button(btn_restore_walls, "Restore Walls", "Rebuild every breached wall and restore the nav grid", Vector2.ZERO, "Tool")
	btn_restore_walls.pressed.connect(func(): restore_walls_requested.emit())
	button_row(page, [btn_breach, btn_restore_walls])
	breach_caption = caption(page, "Hover a wall to preview, click to breach.\nAgents reroute through the opening.")
	set_breach_count(0)


func build_overlays_page(page: VBoxContainer) -> void:
	section_header(page, "Visual overlays")
	style_button(btn_attention, "Attention: OFF", "Toggle live 3D attention focus beams for the selected agent", Vector2.ZERO, "Tool")
	btn_attention.pressed.connect(func():
		attention_state = not attention_state
		sync_toggle(btn_attention, "Attention", attention_state)
		attention_toggled.emit(attention_state)
	)
	full(page, btn_attention)
	style_button(btn_heatmap, "Heatmap: OFF", "Toggle the live congestion / density heatmap (G)", Vector2.ZERO, "Tool")
	btn_heatmap.pressed.connect(func():
		heatmap_state = not heatmap_state
		sync_toggle(btn_heatmap, "Heatmap", heatmap_state)
		heatmap_toggled.emit(heatmap_state)
	)
	full(page, btn_heatmap)
	var scale_box := vbox(2)
	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.33, 0.66, 1.0])
	grad.colors = PackedColorArray([Color(0.15, 0.35, 0.95), Color(0.05, 0.85, 0.95), Color(1.0, 0.9, 0.15), Color(0.95, 0.15, 0.1)])
	var gt := GradientTexture2D.new()
	gt.gradient = grad
	gt.width = 226
	gt.height = 6
	var tr := TextureRect.new()
	tr.texture = gt
	tr.custom_minimum_size = Vector2(PAGE_WIDTH, 6)
	tr.stretch_mode = TextureRect.STRETCH_SCALE
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	scale_box.add_child(tr)
	var ticks := hbox(0)
	ticks.add_child(make_label("0", "Caption"))
	ticks.add_child(spacer())
	ticks.add_child(make_label("LOS E 1.1", "Caption"))
	ticks.add_child(spacer())
	ticks.add_child(make_label("LOS F 2.2+ p/m²", "Caption"))
	scale_box.add_child(ticks)
	page.add_child(scale_box)
	style_button(btn_trails, "Trails: OFF", "Toggle fading occupant path trails (P)", Vector2.ZERO, "Tool")
	btn_trails.pressed.connect(func():
		trails_state = not trails_state
		sync_toggle(btn_trails, "Trails", trails_state)
		trails_toggled.emit(trails_state)
	)
	full(page, btn_trails)
	style_button(btn_ceilings, "Ceilings: ON (C)", "Show / hide ceilings (C)", Vector2.ZERO, "ToolActive")
	btn_ceilings.pressed.connect(func(): ceilings_toggle_requested.emit())
	full(page, btn_ceilings)
	style_button(btn_labels, "Labels: OFF (L)", "Show / hide the agent state legend & labels (L)", Vector2.ZERO, "Tool")
	btn_labels.pressed.connect(func():
		toggle_legend()
		labels_toggled.emit(labels_state)
	)
	full(page, btn_labels)
	style_button(btn_minimap, "Minimap: OFF", "Toggle the live 2D blueprint minimap (click it to fly the camera)", Vector2.ZERO, "Tool")
	btn_minimap.pressed.connect(func():
		set_toggle_state("minimap", not minimap_state)
		minimap_toggled.emit(minimap_state)
	)
	full(page, btn_minimap)
	section_header(page, "Presentation")
	style_button(btn_studio, "Studio: Dark Slate", "Switch the backdrop between Dark Slate and Clean Light Studio for screenshots", Vector2.ZERO, "Tool")
	btn_studio.pressed.connect(func():
		set_toggle_state("studio", not studio_light)
		studio_background_toggled.emit(studio_light)
	)
	full(page, btn_studio)
	section_header(page, "Lighting")
	style_button(btn_lighting, "Lighting: ON", "Toggle indoor ambient, emergency exit lights and fire flicker", Vector2.ZERO, "ToolActive")
	btn_lighting.pressed.connect(func():
		lighting_state = not lighting_state
		sync_toggle(btn_lighting, "Lighting", lighting_state)
		lighting_toggled.emit(lighting_state)
	)
	full(page, btn_lighting)


func sync_toggle(btn: Button, label: String, on: bool, suffix := "") -> void:
	btn.text = "%s: %s%s" % [label, "ON" if on else "OFF", suffix]
	set_variant(btn, "ToolActive" if on else "Tool")


func set_building_theme(theme_name: String) -> void:
	building_theme = "backrooms" if theme_name == "backrooms" else "default"
	var b: Button = preset_buttons.get("backrooms")
	if b != null:
		b.text = "Backrooms (active)" if building_theme == "backrooms" else "Backrooms"
	if chrome != null and chrome.has_method("set_building_theme"):
		chrome.set_building_theme(building_theme)


func set_toggle_state(key: String, on: bool) -> void:
	match key:
		"attention":
			attention_state = on
			sync_toggle(btn_attention, "Attention", on)
		"heatmap":
			heatmap_state = on
			sync_toggle(btn_heatmap, "Heatmap", on)
		"trails":
			trails_state = on
			sync_toggle(btn_trails, "Trails", on)
		"ceilings":
			ceilings_state = on
			sync_toggle(btn_ceilings, "Ceilings", on, " (C)")
		"labels":
			labels_state = on
			sync_toggle(btn_labels, "Labels", on, " (L)")
		"mem_loss":
			mem_loss_state = on
			sync_toggle(btn_mem_loss, "Mem Loss", on)
		"lighting":
			lighting_state = on
			sync_toggle(btn_lighting, "Lighting", on)
		"place_agent":
			btn_place_agent.text = "Placing… (X)" if on else "Place Agent (X)"
			set_variant(btn_place_agent, "ToolActive" if on else "Tool")
		"breach":
			breach_state = on
			btn_breach.text = "Breaching… (Esc)" if on else "Breach Wall"
			set_variant(btn_breach, "ToolActive" if on else "ToolDanger")
		"minimap":
			minimap_state = on
			sync_toggle(btn_minimap, "Minimap", on)
			set_minimap_visible(on)
		"studio":
			studio_light = on
			btn_studio.text = "Studio: Clean Light" if on else "Studio: Dark Slate"
			set_variant(btn_studio, "ToolActive" if on else "Tool")


func scenario_name() -> String:
	var n := scenario_name_input.text.strip_edges()
	return n if n != "" else DEFAULT_SCENARIO_NAME


func set_breach_count(n: int) -> void:
	breach_count = n
	if breach_caption != null:
		breach_caption.text = ("%d wall segment%s breached · Restore to rebuild.\nAgents reroute through the openings." % [n, "" if n == 1 else "s"]) if n > 0 else "Hover a wall to preview, click to breach.\nAgents reroute through the opening."
	set_variant(btn_restore_walls, "ToolGood" if n > 0 else "Tool")


func toggle_tools() -> void:
	tools_expanded = not tools_expanded
	tools_panel.visible = tools_expanded
	btn_tools.text = "☰   Tool Palette" + ("   ▾" if tools_expanded else "   ▸")
	set_variant(btn_tools, "HeaderActive" if tools_expanded else "Header")
	layout_panels()


func open_tab(tab_name: String) -> void:
	if not tools_expanded:
		toggle_tools()
	select_tab(tab_index(tab_name))


func build_inspector() -> void:
	style_button(btn_inspector, "◉   Live Inspector   ▾", "Expand or collapse the live KPI dashboard & agent inspector", Vector2(INSPECTOR_WIDTH, 30), "HeaderActive")
	btn_inspector.alignment = HORIZONTAL_ALIGNMENT_LEFT
	btn_inspector.pressed.connect(toggle_inspector)
	root.add_child(btn_inspector)
	inspector_panel.theme_type_variation = "Dock"
	inspector_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	inspector_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	inspector_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	inspector_scroll.follow_focus = false
	inspector_scroll.focus_mode = Control.FOCUS_NONE
	inspector_scroll.mouse_filter = Control.MOUSE_FILTER_STOP
	inspector_box.add_theme_constant_override("separation", 8)
	inspector_box.mouse_filter = Control.MOUSE_FILTER_PASS
	inspector_box.custom_minimum_size.x = INSPECTOR_WIDTH - float(PANEL_MARGIN * 2) - 12.0
	var head := hbox(6)
	head.add_child(make_label("Evacuation Dashboard", "Title"))
	head.add_child(spacer())
	run_chip = make_chip("IDLE", C_DIM)
	head.add_child(run_chip)
	inspector_box.add_child(head)
	var time_row := hbox(6)
	var tbox := vbox(0)
	tbox.add_child(make_label("ELAPSED", "SectionHeader"))
	elapsed_label = make_label("00:00.0", "BigValue")
	tbox.add_child(elapsed_label)
	time_row.add_child(tbox)
	time_row.add_child(spacer())
	timer_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	timer_panel.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	var cbox := vbox(0)
	cbox.add_child(make_label("COUNTDOWN", "SectionHeader", HORIZONTAL_ALIGNMENT_RIGHT))
	timer_label = make_label("", "Value", HORIZONTAL_ALIGNMENT_RIGHT)
	cbox.add_child(timer_label)
	timer_panel.add_child(cbox)
	timer_panel.visible = false
	time_row.add_child(timer_panel)
	inspector_box.add_child(time_row)
	var esc_row := hbox(6)
	esc_row.add_child(make_label("ESCAPED", "SectionHeader"))
	esc_row.add_child(spacer())
	escaped_label = make_label("0 / 0  ·  0.0%", "Value", HORIZONTAL_ALIGNMENT_RIGHT)
	esc_row.add_child(escaped_label)
	inspector_box.add_child(esc_row)
	escaped_bar = make_bar(C_EMERALD, 10)
	escaped_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inspector_box.add_child(escaped_bar)
	var badges := GridContainer.new()
	badges.columns = 2
	badges.add_theme_constant_override("h_separation", 5)
	badges.add_theme_constant_override("v_separation", 5)
	badge_active = make_chip("Active  0", C_CYAN_HI)
	badge_fallen = make_chip("Fallen  0", C_DIM)
	badge_pinned = make_chip("Pinned  0", C_DIM)
	badge_casualties = make_chip("Casualties  0", C_DIM)
	for b in [badge_active, badge_fallen, badge_pinned, badge_casualties]:
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		badges.add_child(b)
	inspector_box.add_child(badges)
	alert_chip = make_chip("●  Flow normal", C_EMERALD)
	alert_chip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inspector_box.add_child(alert_chip)
	section_header(inspector_box, "Floor occupancy")
	floors_box.add_theme_constant_override("separation", 3)
	floors_box.mouse_filter = Control.MOUSE_FILTER_PASS
	inspector_box.add_child(floors_box)
	inspector_box.add_child(HSeparator.new())
	agent_empty.theme_type_variation = "Card"
	agent_empty.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ev := vbox(2)
	ev.add_child(make_label("SELECTED AGENT", "SectionHeader"))
	ev.add_child(make_label("Click an agent to inspect it.\nDouble-click to fly to & follow it.", "Muted"))
	agent_empty.add_child(ev)
	inspector_box.add_child(agent_empty)
	build_agent_card()
	inspector_box.add_child(agent_card)
	stats_panel.theme_type_variation = "Card"
	stats_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stats_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	stats_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	stats_scroll.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stats = make_label("", "Value")
	stats.add_theme_font_size_override("font_size", CAPTION_FONT)
	stats_scroll.add_child(stats)
	stats_panel.add_child(stats_scroll)
	stats_panel.visible = false
	inspector_box.add_child(stats_panel)
	inspector_scroll.add_child(inspector_box)
	inspector_panel.add_child(inspector_scroll)
	root.add_child(inspector_panel)
	set_floor_rows({}, 0)


func build_agent_card() -> void:
	agent_card.theme_type_variation = "Card"
	agent_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	agent_card.visible = false
	var v := vbox(6)
	var r1 := hbox(6)
	agent_title = make_label("Agent", "Title")
	r1.add_child(agent_title)
	r1.add_child(spacer())
	profile_chip = make_chip("adult", C_CYAN_HI)
	r1.add_child(profile_chip)
	v.add_child(r1)
	var r2 := hbox(6)
	state_chip = make_chip("walking", C_EMERALD)
	r2.add_child(state_chip)
	r2.add_child(spacer())
	agent_meta = make_label("", "Muted", HORIZONTAL_ALIGNMENT_RIGHT)
	r2.add_child(agent_meta)
	v.add_child(r2)
	for spec in [["STAMINA", stamina_bar, stamina_fill, stamina_label, C_EMERALD], ["ADRENALINE", adrenaline_bar, adrenaline_fill, adrenaline_label, C_AMBER]]:
		var row := hbox(6)
		var cap := make_label(spec[0], "SectionHeader")
		cap.custom_minimum_size.x = 72
		row.add_child(cap)
		var bar: ProgressBar = spec[1]
		bar.min_value = 0.0
		bar.max_value = 1.0
		bar.step = 0.001
		bar.show_percentage = false
		bar.custom_minimum_size = Vector2(60, 8)
		bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var fill: StyleBoxFlat = spec[2]
		fill.bg_color = spec[4]
		fill.set_corner_radius_all(4)
		bar.add_theme_stylebox_override("fill", fill)
		row.add_child(bar)
		var lbl: Label = spec[3]
		lbl.theme_type_variation = "Value"
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		lbl.custom_minimum_size.x = 40
		lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(lbl)
		v.add_child(row)
	v.add_child(make_label("ATTENTION FOCUS", "SectionHeader"))
	attention_box.add_theme_constant_override("separation", 3)
	attention_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(attention_box)
	attention_hint = make_label("Turn on Overlays ▸ Attention to stream\nthe agent's top attended targets.", "Caption")
	v.add_child(attention_hint)
	agent_card.add_child(v)


func toggle_inspector() -> void:
	inspector_expanded = not inspector_expanded
	inspector_panel.visible = inspector_expanded
	btn_inspector.text = "◉   Live Inspector" + ("   ▾" if inspector_expanded else "   ▸")
	set_variant(btn_inspector, "HeaderActive" if inspector_expanded else "Header")
	layout_panels()


func set_floor_rows(per_floor: Dictionary, count: int) -> void:
	if floor_rows.size() != count:
		for c in floors_box.get_children():
			floors_box.remove_child(c)
			c.queue_free()
		floor_rows = []
		for i in range(count - 1, -1, -1):
			var row := hbox(6)
			var name_l := make_label("F%d" % (i + 1), "Value")
			name_l.custom_minimum_size.x = 30
			row.add_child(name_l)
			var bar := make_bar(C_CYAN, 7)
			bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(bar)
			var cnt := make_label("0", "Value", HORIZONTAL_ALIGNMENT_RIGHT)
			cnt.custom_minimum_size.x = 30
			row.add_child(cnt)
			floors_box.add_child(row)
			floor_rows.append({"floor": i, "bar": bar, "count": cnt})
		if count == 0:
			floors_box.add_child(make_label("No building loaded", "Caption"))
	var peak := 1
	for k in per_floor:
		peak = maxi(peak, int(per_floor[k]))
	for row in floor_rows:
		var n := int(per_floor.get(row.floor, 0))
		var txt := str(n)
		if row.count.text != txt:
			row.count.text = txt
		row.bar.value = float(n) / float(peak)
		var col := C_DIM if n == 0 else (C_CRIMSON if row.floor == int(kpi.get("hot_floor", -9)) and alert_level == "crush" else (C_AMBER if row.floor == int(kpi.get("hot_floor", -9)) and alert_level == "congested" else C_CYAN))
		row.bar.add_theme_stylebox_override("fill", fill_style(col))


func set_kpis(d: Dictionary) -> void:
	kpi = d
	var elapsed := float(d.get("elapsed", 0.0))
	var clock := EvacMetrics.clock(elapsed)
	if elapsed_label.text != clock:
		elapsed_label.text = clock
	timer_level = str(d.get("timer_level", "normal"))
	elapsed_label.add_theme_color_override("font_color", level_color(timer_level, C_BRIGHT))
	var total := int(d.get("total", 0))
	var escaped := int(d.get("escaped", 0))
	var pct := 100.0 * float(escaped) / float(total) if total > 0 else 0.0
	var etxt := "%d / %d  ·  %.1f%%" % [escaped, total, pct]
	if escaped_label.text != etxt:
		escaped_label.text = etxt
	escaped_bar.value = pct / 100.0
	set_chip(badge_active, "Active  %d" % int(d.get("active", 0)), C_CYAN_HI if int(d.get("active", 0)) > 0 else C_DIM)
	var fallen := int(d.get("fallen", 0))
	set_chip(badge_fallen, "Fallen  %d" % fallen, C_AMBER if fallen > 0 else C_DIM)
	var pinned := int(d.get("pinned", 0))
	set_chip(badge_pinned, "Pinned  %d" % pinned, C_CRIMSON if pinned > 0 else C_DIM)
	var cas := int(d.get("casualties", 0))
	set_chip(badge_casualties, "Casualties  %d" % cas, C_CRIMSON if cas > 0 else C_DIM)
	alert_level = str(d.get("alert", "normal"))
	var atext := str(d.get("alert_text", "Flow normal"))
	match alert_level:
		"crush":
			set_chip(alert_chip, "✖  " + atext, C_CRIMSON)
		"congested":
			set_chip(alert_chip, "▲  " + atext, C_AMBER)
		_:
			set_chip(alert_chip, "●  " + atext, C_EMERALD)
	set_floor_rows(d.get("per_floor", {}), int(d.get("floor_count", 0)))
	set_sim_state(bool(d.get("running", sim_running)), bool(d.get("paused", sim_paused)), float(d.get("speed", sim_speed)))
	refit_inspector()
	if studio_active():
		chrome.set_kpis(d)


func level_color(level: String, normal: Color) -> Color:
	match level:
		"critical", "crush":
			return C_CRIMSON
		"warning", "congested":
			return C_AMBER
	return normal


func set_agent_card(info: Dictionary) -> void:
	agent_info = info
	var show := not info.is_empty()
	agent_card.visible = show
	agent_empty.visible = not show
	if show:
		var title := "Agent %d" % (int(info.get("slot", 0)) + 1)
		if agent_title.text != title:
			agent_title.text = title
		var profile := str(info.get("profile", ""))
		set_chip(profile_chip, profile if profile != "" else "profile n/a", PROFILE_COLORS.get(profile, C_DIM))
		var state := str(info.get("state", "walking"))
		set_chip(state_chip, state, state_color(state))
		var meta := "%.2f m/s  ·  F%d" % [float(info.get("speed", 0.0)), int(info.get("floor", 0)) + 1]
		if agent_meta.text != meta:
			agent_meta.text = meta
		var st := clampf(float(info.get("stamina", 0.0)), 0.0, 1.0)
		stamina_bar.value = st
		stamina_fill.bg_color = C_EMERALD if st > 0.5 else (C_AMBER if st > 0.2 else C_CRIMSON)
		stamina_label.text = "%d%%" % roundi(st * 100.0)
		var adr := float(info.get("adrenaline", -1.0))
		adrenaline_bar.value = clampf(adr, 0.0, 1.0)
		adrenaline_fill.bg_color = C_AMBER if adr < 0.7 else C_CRIMSON
		adrenaline_label.text = "%d%%" % roundi(adr * 100.0) if adr >= 0.0 else "—"
		set_attention_rows(info.get("attention", []))
	refit_inspector()


func state_color(state: String) -> Color:
	match state:
		"escaped":
			return C_EMERALD
		"pinned":
			return C_CRIMSON
		"stumbled", "exhausted":
			return C_AMBER
		"sprinting":
			return C_CYAN_HI
		"idle":
			return C_MUTED
	return C_EMERALD


func set_attention_rows(rows: Array) -> void:
	var existing := attention_box.get_child_count()
	if existing != rows.size():
		for c in attention_box.get_children():
			attention_box.remove_child(c)
			c.queue_free()
		for _i in rows.size():
			var r := hbox(6)
			var n := make_label("", "Muted")
			n.custom_minimum_size.x = 54
			r.add_child(n)
			var bar := make_bar(C_CYAN_HI, 6)
			bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			r.add_child(bar)
			var p := make_label("", "Value", HORIZONTAL_ALIGNMENT_RIGHT)
			p.custom_minimum_size.x = 40
			r.add_child(p)
			attention_box.add_child(r)
	for i in rows.size():
		var r: HBoxContainer = attention_box.get_child(i)
		var item: Array = rows[i]
		(r.get_child(0) as Label).text = str(item[0])
		(r.get_child(1) as ProgressBar).value = clampf(float(item[1]) / 100.0, 0.0, 1.0)
		(r.get_child(2) as Label).text = "%d%%" % roundi(float(item[1]))
	attention_hint.visible = rows.is_empty()


func attention_row_texts() -> Array:
	var out := []
	for r in attention_box.get_children():
		out.append([(r.get_child(0) as Label).text, (r.get_child(2) as Label).text])
	return out


func set_stamina(value: float, text: String, color: Color, show: bool) -> void:
	if not show:
		return
	stamina_bar.value = clampf(value, 0.0, 1.0)
	stamina_fill.bg_color = color
	stamina_label.text = "%d%%" % roundi(value * 100.0)
	if text != "" and agent_meta.text != text and agent_info.is_empty():
		agent_meta.text = text


func refit_inspector() -> void:
	var h := inspector_box.get_combined_minimum_size().y
	if absf(h - inspector_height) > 0.5:
		inspector_height = h
		place_inspector()
		place_toast()
		place_hint()
		place_modals(last_reserve)


func set_stats(text: String) -> void:
	if stats.text == text:
		return
	stats.text = text
	stats_panel.visible = text != ""
	refit_inspector()


func build_legend() -> void:
	legend_panel.theme_type_variation = "Dock"
	legend_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	legend_box.add_theme_constant_override("separation", 4)
	legend_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	legend_rows.columns = 2
	legend_rows.add_theme_constant_override("h_separation", 12)
	legend_rows.add_theme_constant_override("v_separation", 3)
	legend_rows.mouse_filter = Control.MOUSE_FILTER_IGNORE
	legend_box.add_child(make_label("LEGEND  ·  L to hide", "SectionHeader"))
	legend_box.add_child(legend_rows)
	legend_panel.add_child(legend_box)
	legend_panel.visible = false
	root.add_child(legend_panel)


func legend_label(text: String) -> Label:
	return make_label(text, "Muted")


func set_legend(entries: Array) -> void:
	for child in legend_rows.get_children():
		legend_rows.remove_child(child)
		child.queue_free()
	for entry in entries:
		var row := hbox(6)
		var swatch := ColorRect.new()
		swatch.custom_minimum_size = Vector2(10, 10)
		swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		swatch.color = entry["color"]
		swatch.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(swatch)
		row.add_child(legend_label(entry["label"]))
		legend_rows.add_child(row)
	legend_panel.visible = true
	labels_state = true
	sync_toggle(btn_labels, "Labels", true, " (L)")
	call_deferred("layout_panels")


func set_legend_visible(on: bool) -> void:
	legend_panel.visible = on
	labels_state = on
	sync_toggle(btn_labels, "Labels", on, " (L)")
	layout_panels()


func toggle_legend() -> void:
	legend_panel.visible = not legend_panel.visible
	labels_state = legend_panel.visible
	sync_toggle(btn_labels, "Labels", labels_state, " (L)")
	layout_panels()


func build_report() -> void:
	summary_panel.theme_type_variation = "Modal"
	summary_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	summary_panel.visible = false
	summary_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	summary_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	summary_scroll.mouse_filter = Control.MOUSE_FILTER_STOP
	summary_scroll.follow_focus = false
	report_box.add_theme_constant_override("separation", 10)
	report_box.mouse_filter = Control.MOUSE_FILTER_PASS
	var head := hbox(8)
	head.add_child(make_label("Evacuation Report", "Title"))
	report_status_chip = make_chip("IN PROGRESS", C_AMBER)
	head.add_child(report_status_chip)
	head.add_child(spacer())
	var close := make_button("✕", "Close the report", "Ghost")
	close.pressed.connect(hide_summary)
	head.add_child(close)
	report_box.add_child(head)
	report_subtitle = make_label("", "Muted")
	report_box.add_child(report_subtitle)
	var grid := report_grid
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	for spec in [["escape_rate", "Escape rate"], ["elapsed", "Total time"], ["p50", "Median p50"], ["p90", "p90 time"],
			["escaped", "Escaped"], ["max_pinned", "Max pinned"], ["crush", "Crush incidents"], ["stumbles", "Stumbles"]]:
		var tile := PanelContainer.new()
		tile.theme_type_variation = "Tile"
		tile.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tile.custom_minimum_size = Vector2(112, 0)
		var tv := vbox(1)
		tv.add_child(make_label(str(spec[1]).to_upper(), "SectionHeader"))
		var val := make_label("—", "TileValue")
		tv.add_child(val)
		tile.add_child(tv)
		grid.add_child(tile)
		report_tiles[spec[0]] = val
	report_box.add_child(grid)
	section_header(report_box, "Per-floor clearance")
	report_floors.columns = 4
	report_floors.add_theme_constant_override("h_separation", 14)
	report_floors.add_theme_constant_override("v_separation", 3)
	report_box.add_child(report_floors)
	report_delta_box.add_theme_constant_override("separation", 6)
	report_delta_box.add_child(HSeparator.new())
	section_header(report_delta_box, "A/B comparison vs baseline")
	report_baseline_label = make_label("", "Muted")
	report_delta_box.add_child(report_baseline_label)
	report_delta_grid.columns = 3
	report_delta_grid.add_theme_constant_override("h_separation", 6)
	report_delta_grid.add_theme_constant_override("v_separation", 6)
	report_delta_box.add_child(report_delta_grid)
	report_delta_text = make_label("", "Caption")
	report_delta_box.add_child(report_delta_text)
	report_delta_box.visible = false
	report_box.add_child(report_delta_box)
	summary = make_label("", "Value")
	summary.visible = false
	report_box.add_child(summary)
	var actions := hbox(8)
	var save := make_button("★  Save as Baseline", "Store these metrics for A/B comparison", "ToolGood")
	save.pressed.connect(func(): baseline_save_requested.emit())
	actions.add_child(save)
	var clear_b := make_button("Clear Baseline", "Forget the saved baseline", "Tool")
	clear_b.pressed.connect(func(): baseline_clear_requested.emit())
	actions.add_child(clear_b)
	style_button(btn_export, "⇩  Export CSV / MD", "Write the run summary and A/B delta table to WiFi_Simulation_exp/exports/", Vector2.ZERO, "Tool")
	btn_export.pressed.connect(func(): report_export_requested.emit())
	actions.add_child(btn_export)
	actions.add_child(spacer())
	var close2 := make_button("Close", "Close the report", "Tool")
	close2.pressed.connect(hide_summary)
	actions.add_child(close2)
	report_box.add_child(actions)
	summary_scroll.add_child(report_box)
	summary_panel.add_child(summary_scroll)
	root.add_child(summary_panel)


func show_report(data: Dictionary, baseline := {}, delta := {}) -> void:
	report_data = data
	report_baseline = baseline
	report_delta = delta
	var complete := bool(data.get("complete", false))
	set_chip(report_status_chip, "COMPLETE" if complete else "IN PROGRESS", C_EMERALD if complete else C_AMBER)
	report_subtitle.text = "%d agents  ·  %s" % [int(data.get("agents", 0)), "all agents resolved" if complete else "live snapshot of the current run"]
	var rate := float(data.get("escape_rate_pct", 0.0))
	report_tiles.escape_rate.text = "%.1f%%" % rate
	report_tiles.escape_rate.add_theme_color_override("font_color", C_EMERALD if rate >= 99.95 else (C_AMBER if rate >= 75.0 else C_CRIMSON))
	report_tiles.elapsed.text = EvacMetrics.clock(float(data.get("elapsed_s", 0.0)))
	report_tiles.p50.text = "%.1fs" % float(data.get("p50_s", 0.0))
	report_tiles.p90.text = "%.1fs" % float(data.get("p90_s", 0.0))
	report_tiles.escaped.text = "%d / %d" % [int(data.get("escaped", 0)), int(data.get("agents", 0))]
	report_tiles.max_pinned.text = str(int(data.get("max_pinned", 0)))
	report_tiles.max_pinned.add_theme_color_override("font_color", C_CRIMSON if int(data.get("max_pinned", 0)) > 0 else C_BRIGHT)
	report_tiles.crush.text = str(int(data.get("crush_incidents", 0)))
	report_tiles.crush.add_theme_color_override("font_color", C_CRIMSON if int(data.get("crush_incidents", 0)) > 0 else C_BRIGHT)
	report_tiles.stumbles.text = str(int(data.get("stumbles", 0)))
	for c in report_floors.get_children():
		report_floors.remove_child(c)
		c.queue_free()
	var clearance: Dictionary = data.get("floor_clearance", {})
	var keys := clearance.keys()
	keys.sort()
	if keys.is_empty():
		report_floors.add_child(make_label("No floor data yet", "Caption"))
	for fi in keys:
		var t := float(clearance[fi])
		report_floors.add_child(make_label("Floor %d" % (int(fi) + 1), "Muted"))
		var v := make_label(EvacMetrics.clock(t) if t >= 0.0 else "occupied", "Value")
		v.add_theme_color_override("font_color", C_EMERALD if t >= 0.0 else C_AMBER)
		report_floors.add_child(v)
	render_delta(baseline, delta)
	open_modal(summary_panel)


func render_delta(baseline: Dictionary, delta: Dictionary) -> void:
	for c in report_delta_grid.get_children():
		report_delta_grid.remove_child(c)
		c.queue_free()
	delta_chips = []
	report_delta_box.visible = not baseline.is_empty()
	if baseline.is_empty():
		report_delta_text.text = ""
		return
	report_baseline_label.text = "Baseline: %d agents · %.1f%% escaped · %s total · p90 %.1fs" % [int(baseline.get("agents", 0)),
		float(baseline.get("escape_rate_pct", 0.0)), EvacMetrics.clock(float(baseline.get("elapsed_s", 0.0))), float(baseline.get("p90_s", 0.0))]
	for item in EvacMetrics.delta_items(delta):
		var trend := int(item.trend)
		var col := C_EMERALD if trend > 0 else (C_CRIMSON if trend < 0 else C_MUTED)
		var chip := make_chip(str(item.text), col)
		chip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		report_delta_grid.add_child(chip)
		delta_chips.append({"key": item.key, "text": item.text, "trend": trend, "color": col})
	report_delta_text.text = EvacMetrics.delta_text(delta) + ("" if bool(report_data.get("complete", false)) else "  (provisional: run in progress)")


func show_summary(text: String) -> void:
	summary.text = text
	summary.visible = text != ""
	open_modal(summary_panel)


func hide_summary() -> void:
	summary_panel.visible = false
	layout_panels()


func report_visible() -> bool:
	return summary_panel.visible


func build_help() -> void:
	help_panel.theme_type_variation = "Modal"
	help_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	help_panel.visible = false
	help_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	help_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	help_scroll.follow_focus = false
	help_scroll.focus_mode = Control.FOCUS_NONE
	help_scroll.mouse_filter = Control.MOUSE_FILTER_STOP
	help_content.add_theme_constant_override("separation", 10)
	help_content.mouse_filter = Control.MOUSE_FILTER_PASS
	var head := hbox(8)
	head.add_child(make_label("Keyboard & Mouse Shortcuts", "Title"))
	head.add_child(spacer())
	head.add_child(make_label("F1 / K to toggle", "Caption"))
	var close := make_button("✕", "Close", "Ghost")
	close.pressed.connect(toggle_help)
	head.add_child(close)
	help_content.add_child(head)
	controls_grid.columns = 2
	controls_grid.add_theme_constant_override("h_separation", CONTROLS_COL_SEP)
	controls_grid.add_theme_constant_override("v_separation", CONTROLS_ROW_SEP)
	controls_grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	help_content.add_child(controls_grid)
	help = make_label("", "Value")
	help.visible = false
	help_content.add_child(help)
	help_scroll.add_child(help_content)
	help_panel.add_child(help_scroll)
	root.add_child(help_panel)


func default_controls() -> Array:
	return [
		[
			{"title": "Camera", "rows": [
				["RMB drag", "orbit"],
				["Shift+RMB / LMB drag", "pan"],
				["Wheel", "zoom"],
				["W A S D  ·  E / Q", "fly  ·  up / down (Shift fast)"],
				["T", "top-down plan view"],
				["F", "follow selected agent"],
				["R", "reset view"],
				["Home", "frame the whole building"],
				["Double-click agent", "fly to & follow it"],
			]},
			{"title": "First-Person", "rows": [
				["V", "enter / exit first person"],
				["Mouse", "look around"],
				["W A S D", "walk"],
				["Shift", "sprint"],
				["Esc / V", "exit first person"],
			]},
			{"title": "Prop editing", "rows": [
				["Tools ▸ Props", "pick table / chair / lamp / sign"],
				["LMB", "place  ·  select & drag"],
				["Shift+LMB", "keep placing"],
				["R / Shift+R", "rotate ±15°"],
				["W / S", "move object up / down a floor"],
				["Del / Backspace", "remove object"],
				["RMB / Esc", "cancel  ·  deselect"],
			]},
		],
		[
			{"title": "Agents & floors", "rows": [
				["LMB agent", "select & inspect"],
				["X + LMB", "place agent"],
				["Shift+X", "add one agent per floor"],
				["Tab / N", "next agent (Shift: previous)"],
				["MMB", "remove agent"],
				["1 – 9", "cutaway to floor"],
				["PgUp / PgDn", "floor up / down"],
				["0", "cutaway follows agent"],
			]},
			{"title": "Simulation", "rows": [
				["Space", "play / pause"],
				["+ / -", "simulation speed"],
				["Enter", "reset run"],
				["M", "cycle driver (policy / guide)"],
				["B + LMB wall", "breach wall  ·  Restore in Hazards"],
				["Timeline ◀ ▶ / drag", "replay  ·  LIVE returns"],
			]},
			{"title": "Overlays & UI", "rows": [
				["C", "toggle ceilings"],
				["G", "density heatmap"],
				["P", "path trails"],
				["L", "legend & labels"],
				["H", "hide / show HUD"],
				["F1 / K", "this shortcut sheet"],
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
		var col := vbox(CONTROLS_ROW_SEP)
		col.mouse_filter = Control.MOUSE_FILTER_IGNORE
		for sec in col_sections:
			var sec_box := vbox(3)
			sec_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
			sec_box.add_child(make_label(str(sec["title"]).to_upper(), "SectionHeader"))
			var g := GridContainer.new()
			g.columns = 2
			g.add_theme_constant_override("h_separation", 12)
			g.add_theme_constant_override("v_separation", 2)
			g.mouse_filter = Control.MOUSE_FILTER_IGNORE
			for row in sec["rows"]:
				var k := make_label(str(row[0]), "KeyCap")
				k.custom_minimum_size.x = 132
				g.add_child(k)
				g.add_child(make_label(str(row[1]), "Muted"))
			sec_box.add_child(g)
			col.add_child(sec_box)
		controls_grid.add_child(col)
		controls_cols.append(col)
	controls_grid.visible = true
	help.visible = false
	using_structured_help = true
	if help_panel.visible:
		place_modals(last_reserve)


func controls_text() -> String:
	var parts := []
	for col in controls_cols:
		for sec in col.get_children():
			for c in sec.get_children():
				if c is Label:
					parts.append(c.text)
				elif c is GridContainer:
					for l in c.get_children():
						parts.append((l as Label).text)
	return "\n".join(parts)


func set_help(text: String) -> void:
	help.text = text
	controls_grid.visible = false
	help.visible = true
	using_structured_help = false
	if help_panel.visible:
		place_modals(last_reserve)


func toggle_help() -> void:
	if help_panel.visible:
		help_panel.visible = false
	else:
		open_modal(help_panel)
	controls_open = help_panel.visible
	update_controls_button()
	layout_panels()


func toggle_all() -> void:
	visible = not visible


func build_timeline() -> void:
	timeline_panel.theme_type_variation = "Bar"
	timeline_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	timeline_panel.visible = false
	var row := hbox(6)
	row.mouse_filter = Control.MOUSE_FILTER_PASS
	style_button(btn_step_back, "◀", "Step back one recorded frame (0.25 s)", Vector2(28, 0), "Pill")
	btn_step_back.pressed.connect(func(): timeline_step_requested.emit(-1))
	style_button(btn_step_fwd, "▶", "Step forward one recorded frame (0.25 s)", Vector2(28, 0), "Pill")
	btn_step_fwd.pressed.connect(func(): timeline_step_requested.emit(1))
	timeline_label = make_label("00:00.0 / 00:00.0", "Value", HORIZONTAL_ALIGNMENT_CENTER)
	timeline_label.custom_minimum_size.x = 128
	timeline_slider.min_value = 0
	timeline_slider.max_value = 1
	timeline_slider.step = 1
	timeline_slider.focus_mode = Control.FOCUS_NONE
	timeline_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	timeline_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	timeline_slider.custom_minimum_size = Vector2(120, 16)
	timeline_slider.tooltip_text = "Drag to scrub through the recorded run"
	timeline_slider.value_changed.connect(func(v: float):
		if not timeline_updating:
			timeline_scrubbed.emit(int(roundf(v)))
	)
	style_button(btn_live, "● LIVE", "Return to the live simulation", Vector2(64, 0), "PillActive")
	btn_live.pressed.connect(func(): timeline_live_requested.emit())
	var cap := make_label("REPLAY", "SectionHeader")
	cap.custom_minimum_size.x = 44
	for c in [cap, btn_step_back, timeline_label, timeline_slider, btn_step_fwd, btn_live]:
		row.add_child(c)
	timeline_panel.add_child(row)
	root.add_child(timeline_panel)


func set_timeline_enabled(on: bool) -> void:
	timeline_enabled = on
	refresh_timeline_visibility()


func refresh_timeline_visibility() -> void:
	var want := timeline_enabled and timeline_has_frames
	if timeline_panel.visible != want:
		timeline_panel.visible = want
		layout_panels()


func set_timeline(count: int, index: int, current_t: float, total_t: float, live: bool) -> void:
	timeline_count = count
	timeline_index = index
	timeline_live = live
	timeline_has_frames = count > 0
	timeline_updating = true
	timeline_slider.max_value = maxf(float(count - 1), 1.0)
	timeline_slider.set_value_no_signal(float(clampi(index, 0, maxi(count - 1, 0))))
	timeline_slider.editable = count > 1
	timeline_updating = false
	var txt := "%s / %s" % [EvacMetrics.clock(current_t), EvacMetrics.clock(total_t)]
	if timeline_label.text != txt:
		timeline_label.text = txt
	btn_live.text = "● LIVE" if live else "▶ LIVE"
	set_variant(btn_live, "PillActive" if live else "PillWarn")
	btn_step_back.disabled = count < 2 or index <= 0
	btn_step_fwd.disabled = count < 2 or live or index >= count - 1
	refresh_timeline_visibility()


func timeline_slot() -> float:
	if not timeline_panel.visible:
		return 0.0
	return timeline_panel.get_combined_minimum_size().y + GAP


func place_timeline() -> void:
	if studio_active():
		layout_studio()
		return
	if not timeline_panel.visible:
		return
	var b := center_bounds()
	var avail := b.y - b.x
	var w := clampf(avail, minf(TIMELINE_MIN_WIDTH, avail), TIMELINE_MAX_WIDTH)
	timeline_panel.reset_size()
	timeline_panel.size = Vector2(w, timeline_panel.get_combined_minimum_size().y)
	var x := roundf(b.x + (avail - w) * 0.5)
	timeline_panel.position = Vector2(x, hud_size.y - EDGE_MARGIN - timeline_panel.size.y)


func build_minimap() -> void:
	minimap_panel.theme_type_variation = "Dock"
	minimap_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	minimap_panel.visible = false
	var box := vbox(4)
	box.mouse_filter = Control.MOUSE_FILTER_PASS
	var head := hbox(6)
	minimap_title = make_label("BLUEPRINT", "SectionHeader")
	head.add_child(minimap_title)
	head.add_child(spacer())
	head.add_child(make_label("click to fly", "Caption"))
	box.add_child(head)
	minimap = EvacMinimap.new()
	minimap.custom_minimum_size = Vector2(MINIMAP_MIN_WIDTH, MINIMAP_MIN_WIDTH * MINIMAP_ASPECT)
	box.add_child(minimap)
	minimap_panel.add_child(box)
	root.add_child(minimap_panel)


func set_minimap_visible(on: bool) -> void:
	if minimap_panel.visible != on:
		minimap_panel.visible = on
		layout_panels()


func set_minimap_title(text: String) -> void:
	if minimap_title != null and minimap_title.text != text:
		minimap_title.text = text


func minimap_bottom() -> float:
	return (hint_panel.position.y if hint_panel.visible else hint_top()) - GAP


func center_top(reserve: Rect2) -> float:
	var b := center_bounds()
	var bar := top_bar_rect()
	var top := (bar.end.y if bar.has_area() else EDGE_MARGIN) + GAP
	if reserve.has_area() and reserve.end.x > b.x:
		top = maxf(top, reserve.end.y + GAP)
	return top


func place_minimap(reserve := Rect2()) -> void:
	if studio_active():
		layout_studio()
		return
	if not minimap_panel.visible:
		return
	var b := center_bounds()
	var pad := dock_padding(minimap_panel)
	var box: Control = minimap_panel.get_child(0)
	var chrome := box.get_combined_minimum_size().y - minimap.custom_minimum_size.y
	var avail_w := b.y - b.x
	var w := clampf(hud_size.x * MINIMAP_SCREEN_FRACTION, MINIMAP_MIN_WIDTH, MINIMAP_MAX_WIDTH)
	w = minf(w, maxf(avail_w * 0.5, 120.0))
	var bottom := minimap_bottom()
	var top := center_top(reserve)
	var map_w := w - pad.x
	var map_h := map_w * MINIMAP_ASPECT
	var max_map_h := bottom - top - chrome - pad.y
	if map_h > max_map_h:
		map_h = maxf(max_map_h, MINIMAP_MIN_MAP_HEIGHT)
	minimap.custom_minimum_size = Vector2(map_w, map_h)
	minimap_panel.reset_size()
	minimap_panel.size = Vector2(w, map_h + chrome + pad.y)
	minimap_panel.position = Vector2(roundf(b.y - w), roundf(bottom - minimap_panel.size.y))


func build_toast_and_hint() -> void:
	toast_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	toast_panel.visible = false
	toast = make_label("", "", HORIZONTAL_ALIGNMENT_CENTER)
	toast.clip_text = true
	toast.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	toast.add_theme_color_override("font_color", C_BRIGHT)
	toast_panel.add_child(toast)
	root.add_child(toast_panel)
	hint_panel.theme_type_variation = "Hint"
	hint_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hint_panel.visible = false
	hint = make_label("", "", HORIZONTAL_ALIGNMENT_CENTER)
	hint.clip_text = true
	hint.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	hint.add_theme_color_override("font_color", Color(1.0, 0.89, 0.62))
	hint.add_theme_font_size_override("font_size", SMALL_FONT)
	hint_panel.add_child(hint)
	root.add_child(hint_panel)


func toast_style(kind: String) -> StyleBoxFlat:
	var col := C_CYAN_HI
	match kind:
		"good":
			col = C_EMERALD
		"warn":
			col = C_AMBER
		"bad":
			col = C_CRIMSON
	var s := panel_style(C_BG_SOLID, 7, Color(col, 0.75), 14)
	s.content_margin_left = 16
	s.content_margin_right = 16
	s.border_width_left = 3
	s.shadow_color = Color(0, 0, 0, 0.4)
	s.shadow_size = 8
	return s


func show_toast(text: String, kind := "info") -> void:
	toast.text = text
	toast_kind = kind
	toast_panel.add_theme_stylebox_override("panel", toast_style(kind))
	toast_left = TOAST_SECONDS
	toast_panel.modulate.a = 1.0
	toast_panel.visible = text != ""
	place_toast()


func set_hint(text: String) -> void:
	hint.text = text
	hint_panel.visible = text != ""
	place_hint()
	place_minimap(last_reserve)
	place_modals(last_reserve)


func build_spawn_popup() -> void:
	spawn_popup.theme_type_variation = "Modal"
	spawn_popup.mouse_filter = Control.MOUSE_FILTER_STOP
	spawn_popup.visible = false
	var box := vbox(9)
	var head := hbox(8)
	head.add_child(make_label("Spawn Agents per Floor", "Title"))
	head.add_child(spacer())
	var close := make_button("✕", "Close", "Ghost")
	close.pressed.connect(func():
		spawn_popup.visible = false
		layout_panels()
	)
	head.add_child(close)
	box.add_child(head)
	spawn_floors_box.add_theme_constant_override("separation", 4)
	box.add_child(spawn_floors_box)
	spawn_total_label = make_label("", "Muted")
	box.add_child(spawn_total_label)
	box.add_child(make_label("KNOWLEDGE SPLIT (%)  ·  DEFAULT 85 Y / 14 G / 1 R", "SectionHeader"))
	var k_row := hbox(6)
	for pair in [["Yellow", spin_yellow, 85.0, Color(1.0, 0.85, 0.1)], ["Green", spin_green, 14.0, Color(0.15, 0.95, 0.3)], ["Red", spin_red, 1.0, Color(1.0, 0.25, 0.2)]]:
		var lbl := make_label(pair[0], "Muted")
		lbl.add_theme_color_override("font_color", pair[3])
		k_row.add_child(lbl)
		var sp: SpinBox = pair[1]
		sp.min_value = 0
		sp.max_value = 100
		sp.step = 1
		sp.value = pair[2]
		sp.custom_minimum_size = Vector2(70, 0)
		k_row.add_child(sp)
	box.add_child(k_row)
	spawn_replace_check.text = "Replace existing agents"
	spawn_replace_check.button_pressed = true
	spawn_replace_check.focus_mode = Control.FOCUS_NONE
	spawn_replace_check.tooltip_text = "Clear current agents before spawning the new per-floor counts"
	box.add_child(spawn_replace_check)
	var actions := hbox(8)
	var btn_ok := make_button("Spawn Agents", "Spawn the configured number of agents on each floor", "ToolActive")
	btn_ok.pressed.connect(confirm_spawn_popup)
	var btn_cancel := make_button("Cancel", "Close without spawning", "Tool")
	btn_cancel.pressed.connect(func():
		spawn_popup.visible = false
		layout_panels()
	)
	actions.add_child(spacer())
	actions.add_child(btn_cancel)
	actions.add_child(btn_ok)
	box.add_child(actions)
	spawn_popup.add_child(box)
	root.add_child(spawn_popup)


func configure_spawn_floors(floor_count: int) -> void:
	var n := maxi(floor_count, 1)
	if spawn_spinners.size() == n:
		return
	for child in spawn_floors_box.get_children():
		spawn_floors_box.remove_child(child)
		child.queue_free()
	spawn_spinners.clear()
	for i in n:
		var row := hbox(8)
		var lbl := make_label("Floor %d" % (i + 1), "Muted")
		lbl.custom_minimum_size = Vector2(84, 0)
		var sp := SpinBox.new()
		sp.min_value = 0
		sp.max_value = 64
		sp.step = 1
		sp.value = 4
		sp.custom_minimum_size = Vector2(90, 0)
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
	open_modal(spawn_popup)


func confirm_spawn_popup() -> void:
	var counts := {}
	for i in spawn_spinners.size():
		counts[i] = int(spawn_spinners[i].value)
	var weights := [spin_green.value / 100.0, spin_yellow.value / 100.0, spin_red.value / 100.0]
	spawn_popup.visible = false
	layout_panels()
	spawn_popup_confirmed.emit(counts, weights, spawn_replace_check.button_pressed)


func set_exits(total_count: int, blocked: Array) -> void:
	if total_count == last_exit_count and blocked == last_blocked_exits:
		return
	last_exit_count = total_count
	last_blocked_exits = blocked.duplicate()
	for child in exits_box.get_children():
		exits_box.remove_child(child)
		child.queue_free()
	if total_count <= 0:
		exits_box.add_child(make_label("No exits loaded yet", "Caption"))
		if tools_panel.visible:
			layout_panels()
		return
	for i in total_count:
		var is_blocked := i in blocked
		var b := make_button("Exit %d: %s" % [i + 1, "BLOCKED" if is_blocked else "OPEN"],
			"Toggle Exit %d blocked / open (agents must discover blockages visually)" % (i + 1), "ToolDanger" if is_blocked else "ToolGood", Vector2(108, 0))
		var idx := i
		b.pressed.connect(func(): exit_toggle_requested.emit(idx))
		exits_box.add_child(b)
	if tools_panel.visible:
		layout_panels()


func set_timer(limit_s: float, remaining_s: float, escaped: int, total: int, expired: bool) -> void:
	if limit_s <= 0.0:
		if timer_panel.visible:
			timer_panel.visible = false
			refit_inspector()
		return
	var was := timer_panel.visible
	timer_panel.visible = true
	var pct := (100.0 * float(escaped) / float(total)) if total > 0 else 0.0
	if expired:
		timer_label.text = "TIME UP · %.0fs" % limit_s
		timer_label.add_theme_color_override("font_color", C_CRIMSON)
	else:
		timer_label.text = "%.1fs / %.0fs" % [remaining_s, limit_s]
		var frac := remaining_s / maxf(limit_s, 0.1)
		timer_label.add_theme_color_override("font_color", C_CRIMSON if frac < 0.15 else (C_AMBER if frac < 0.35 else C_TEXT))
	timer_label.tooltip_text = "Escaped %d/%d (%.1f%%)" % [escaped, total, pct]
	if not was:
		refit_inspector()


func open_modal(panel: PanelContainer) -> void:
	for p in [summary_panel, help_panel, spawn_popup]:
		if p != panel:
			p.visible = false
	panel.visible = true
	controls_open = help_panel.visible
	update_controls_button()
	layout_panels()


func set_layout_mode(is_client_server: bool, reserve: Control = null) -> void:
	client_server = is_client_server
	reserve_node = reserve
	layout_panels()


func reserve_rect() -> Rect2:
	if not client_server:
		return Rect2()
	var r := Rect2(EDGE_MARGIN, EDGE_MARGIN, DEFAULT_RESERVE_WIDTH, LEFT_TOP_CLIENT - EDGE_MARGIN - GAP)
	if reserve_node != null and is_instance_valid(reserve_node) and reserve_node.is_inside_tree() and reserve_node.is_visible_in_tree():
		var g := reserve_node.get_global_rect()
		var s := scale.x if scale.x > 0.0 else 1.0
		if g.size.x > 1.0 and g.size.y > 1.0:
			r = Rect2(g.position / s, g.size / s)
	return r


func update_scale() -> void:
	if forced_size != Vector2.ZERO:
		hud_size = forced_size
		root.position = Vector2.ZERO
		root.size = hud_size
		layout_panels()
		return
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


func force_hud_size(size: Vector2) -> void:
	forced_size = size
	update_scale()


func layout_panels() -> void:
	if not is_inside_tree():
		return
	if studio_active():
		layout_studio()
		return
	var reserve := reserve_rect()
	last_reserve = reserve
	place_controls_button()
	place_top_bar(reserve)
	place_inspector()
	place_palette(reserve)
	place_legend()
	place_timeline()
	place_toast()
	place_hint()
	place_minimap(reserve)
	place_modals(reserve)


func place_controls_button() -> void:
	if studio_active():
		layout_studio()
		return
	btn_controls.reset_size()
	btn_controls.position = Vector2(maxf(EDGE_MARGIN, hud_size.x - btn_controls.size.x - EDGE_MARGIN), EDGE_MARGIN)


func bar_padding() -> float:
	var sb := top_bar.get_theme_stylebox("panel")
	return sb.get_margin(SIDE_LEFT) + sb.get_margin(SIDE_RIGHT) if sb != null else 10.0


func place_top_bar(reserve: Rect2) -> void:
	if studio_active():
		layout_studio()
		return
	var right_limit := btn_controls.position.x - GAP * 1.5
	var left_limit := EDGE_MARGIN
	if reserve.has_area() and reserve.position.y < TOP_BAR_Y + 160.0:
		left_limit = maxf(left_limit, reserve.end.x + GAP * 1.5)
	arrange_bar(maxf(right_limit - left_limit - bar_padding(), 80.0))
	top_bar.reset_size()
	var w := top_bar.size.x
	var x := (hud_size.x - w) * 0.5
	x = clampf(x, left_limit, maxf(left_limit, right_limit - w))
	top_bar.position = Vector2(roundf(x), TOP_BAR_Y)


func top_bar_rect() -> Rect2:
	return Rect2(top_bar.position, top_bar.size) if top_bar.visible else Rect2()


func dock_padding(panel: PanelContainer) -> Vector2:
	var sb := panel.get_theme_stylebox("panel")
	if sb == null:
		return Vector2(PANEL_MARGIN * 2, PANEL_MARGIN * 2)
	return Vector2(sb.get_margin(SIDE_LEFT) + sb.get_margin(SIDE_RIGHT), sb.get_margin(SIDE_TOP) + sb.get_margin(SIDE_BOTTOM))


func place_inspector() -> void:
	if studio_active():
		layout_studio()
		return
	var col_x := hud_size.x - EDGE_MARGIN - INSPECTOR_WIDTH
	var y := maxf(RIGHT_TOP, btn_controls.position.y + btn_controls.size.y + GAP)
	var bar := top_bar_rect()
	if bar.has_area() and bar.end.x > col_x - GAP:
		y = maxf(y, bar.end.y + GAP)
	if last_reserve.has_area() and last_reserve.end.x > col_x - GAP:
		y = maxf(y, last_reserve.end.y + GAP)
	btn_inspector.custom_minimum_size.x = INSPECTOR_WIDTH
	btn_inspector.reset_size()
	btn_inspector.position = Vector2(hud_size.x - EDGE_MARGIN - btn_inspector.size.x, y)
	if not inspector_panel.visible:
		return
	var py := btn_inspector.position.y + btn_inspector.size.y + 4.0
	var pad := dock_padding(inspector_panel)
	var max_h := maxf(60.0, hud_size.y - EDGE_MARGIN - py - pad.y)
	var content := inspector_box.get_combined_minimum_size()
	inspector_scroll.custom_minimum_size = Vector2(INSPECTOR_WIDTH - pad.x, minf(content.y, max_h))
	inspector_panel.reset_size()
	inspector_panel.size.y = minf(inspector_panel.size.y, hud_size.y - EDGE_MARGIN - py)
	inspector_panel.position = Vector2(hud_size.x - EDGE_MARGIN - inspector_panel.size.x, py)


func palette_top(reserve: Rect2) -> float:
	var top := LEFT_TOP_CLIENT if client_server else LEFT_TOP_STANDALONE
	if reserve.has_area():
		top = maxf(top, reserve.end.y + GAP)
	var bar := top_bar_rect()
	if bar.has_area() and bar.position.x < EDGE_MARGIN + PALETTE_WIDTH + GAP:
		top = maxf(top, bar.end.y + GAP)
	return top


func place_palette(reserve: Rect2) -> void:
	if studio_active():
		layout_studio()
		return
	var top := palette_top(reserve)
	btn_tools.custom_minimum_size.x = PALETTE_WIDTH
	btn_tools.reset_size()
	btn_tools.position = Vector2(EDGE_MARGIN, top)
	if not tools_panel.visible:
		return
	var py := top + btn_tools.size.y + 4.0
	var bottom_reserve := 0.0
	if legend_panel.visible:
		legend_panel.reset_size()
		bottom_reserve = legend_panel.size.y + GAP
	var pad := dock_padding(tools_panel)
	var max_h := maxf(80.0, hud_size.y - EDGE_MARGIN - bottom_reserve - py - pad.y)
	tools_scroll.custom_minimum_size = Vector2.ZERO
	var chrome := palette_box.get_combined_minimum_size().y - tools_scroll.get_combined_minimum_size().y
	var page_h := tools_box.get_combined_minimum_size().y
	tools_scroll.custom_minimum_size = Vector2(PALETTE_WIDTH - pad.x, clampf(page_h, 40.0, maxf(max_h - chrome, 40.0)))
	tools_panel.reset_size()
	tools_panel.size.y = minf(tools_panel.size.y, hud_size.y - EDGE_MARGIN - bottom_reserve - py)
	tools_panel.position = Vector2(EDGE_MARGIN, py)


func place_legend() -> void:
	if studio_active():
		layout_studio()
		return
	if not legend_panel.visible:
		return
	legend_panel.reset_size()
	legend_panel.position = Vector2(EDGE_MARGIN, maxf(EDGE_MARGIN, hud_size.y - legend_panel.size.y - EDGE_MARGIN))


func center_bounds() -> Vector2:
	var left := EDGE_MARGIN + PALETTE_WIDTH + GAP
	left = maxf(left, btn_tools.position.x + btn_tools.size.x + GAP)
	if tools_panel.visible:
		left = maxf(left, tools_panel.position.x + tools_panel.size.x + GAP)
	if legend_panel.visible:
		left = maxf(left, legend_panel.position.x + legend_panel.size.x + GAP)
	var right := hud_size.x - EDGE_MARGIN - INSPECTOR_WIDTH - GAP
	right = minf(right, btn_inspector.position.x - GAP)
	if inspector_panel.visible:
		right = minf(right, inspector_panel.position.x - GAP)
	return Vector2(left, maxf(right, left + 40.0))


func fit_label_width(label: Label, panel: PanelContainer, max_w: float) -> void:
	var font := label.get_theme_font("font")
	var fs := label.get_theme_font_size("font_size")
	var text_w := font.get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x if font != null else float(label.text.length() * 7)
	var pad := dock_padding(panel).x
	label.custom_minimum_size.x = clampf(ceilf(text_w) + 2.0, 10.0, maxf(max_w - pad, 10.0))


func place_toast() -> void:
	if studio_active():
		layout_studio()
		return
	if not toast_panel.visible:
		return
	var b := center_bounds()
	fit_label_width(toast, toast_panel, b.y - b.x)
	toast_panel.reset_size()
	toast_panel.size.x = minf(toast_panel.size.x, b.y - b.x)
	var x := clampf((b.x + b.y - toast_panel.size.x) * 0.5, b.x, maxf(b.x, b.y - toast_panel.size.x))
	toast_panel.position = Vector2(roundf(x), hud_size.y - EDGE_MARGIN - timeline_slot() - 4.0 - toast_panel.size.y)


func hint_top() -> float:
	return hud_size.y - EDGE_MARGIN - timeline_slot() - 4.0 - TOAST_SLOT - GAP


func place_hint() -> void:
	if studio_active():
		layout_studio()
		return
	if not hint_panel.visible:
		return
	var b := center_bounds()
	fit_label_width(hint, hint_panel, b.y - b.x)
	hint_panel.reset_size()
	hint_panel.size.x = minf(hint_panel.size.x, b.y - b.x)
	var x := clampf((b.x + b.y - hint_panel.size.x) * 0.5, b.x, maxf(b.x, b.y - hint_panel.size.x))
	hint_panel.position = Vector2(roundf(x), hint_top() - hint_panel.size.y)


func modal_region(reserve: Rect2) -> Rect2:
	var b := center_bounds()
	var top := center_top(reserve)
	var bottom := hint_top() - GAP
	if hint_panel.visible:
		bottom = hint_panel.position.y - GAP
	var region := Rect2(b.x, top, b.y - b.x, maxf(bottom - top, 60.0))
	if not minimap_panel.visible:
		return region
	var m := Rect2(minimap_panel.position, minimap_panel.size)
	var beside := Rect2(region.position, Vector2(m.position.x - GAP - region.position.x, region.size.y))
	var above := Rect2(region.position, Vector2(region.size.x, m.position.y - GAP - region.position.y))
	var beside_ok := beside.size.x >= 60.0
	var above_ok := above.size.y >= 60.0
	if beside_ok and (not above_ok or beside.get_area() >= above.get_area()):
		return beside
	if above_ok:
		return above
	return region


func fit_modal(panel: PanelContainer, scroll: ScrollContainer, content: Control, region: Rect2) -> void:
	var pad := dock_padding(panel)
	var want := content.get_combined_minimum_size()
	var vbar := 12.0 if want.y > region.size.y - pad.y else 0.0
	scroll.custom_minimum_size = Vector2(minf(want.x + vbar, region.size.x - pad.x), minf(want.y, region.size.y - pad.y))
	panel.reset_size()
	panel.size = Vector2(minf(panel.size.x, region.size.x), minf(panel.size.y, region.size.y))
	panel.position = Vector2(
		roundf(region.position.x + maxf(0.0, (region.size.x - panel.size.x) * 0.5)),
		roundf(region.position.y + maxf(0.0, (region.size.y - panel.size.y) * 0.5)))


func adapt_columns(grid: GridContainer, wide: int, narrow: int, panel: PanelContainer, content: Control, region: Rect2) -> void:
	grid.columns = wide
	if content.get_combined_minimum_size().x + dock_padding(panel).x + 12.0 > region.size.x:
		grid.columns = narrow


func place_modals(reserve := Rect2()) -> void:
	if studio_active():
		layout_studio()
		return
	var region := modal_region(reserve)
	if summary_panel.visible:
		adapt_columns(report_grid, 4, 2, summary_panel, report_box, region)
		fit_modal(summary_panel, summary_scroll, report_box, region)
	if help_panel.visible and using_structured_help:
		adapt_columns(controls_grid, 2, 1, help_panel, help_content, region)
	if help_panel.visible:
		fit_modal(help_panel, help_scroll, help_content, region)
	if spawn_popup.visible:
		var box: Control = spawn_popup.get_child(0)
		spawn_popup.reset_size()
		spawn_popup.size = Vector2(minf(spawn_popup.size.x, region.size.x), minf(spawn_popup.size.y, region.size.y))
		spawn_popup.position = Vector2(
			roundf(region.position.x + maxf(0.0, (region.size.x - spawn_popup.size.x) * 0.5)),
			roundf(region.position.y + maxf(0.0, (region.size.y - spawn_popup.size.y) * 0.5)))
		box.size = spawn_popup.size - dock_padding(spawn_popup)


func place_summary() -> void:
	place_modals(last_reserve)


func place_help() -> void:
	place_modals(last_reserve)


func place_spawn_popup() -> void:
	place_modals(last_reserve)


func place_timer() -> void:
	refit_inspector()


func place_tools() -> void:
	place_palette(last_reserve)


func place_stats() -> void:
	refit_inspector()


func docked_rects() -> Dictionary:
	var out := {}
	var items := {"controls_button": btn_controls, "top_bar": top_bar, "tools_toggle": btn_tools, "tools_panel": tools_panel,
		"inspector_toggle": btn_inspector, "inspector_panel": inspector_panel, "legend": legend_panel, "toast": toast_panel,
		"hint": hint_panel, "report": summary_panel, "help": help_panel, "spawn_popup": spawn_popup,
		"timeline": timeline_panel, "minimap": minimap_panel}
	for k in items:
		var c: Control = items[k]
		if c.visible:
			out[k] = Rect2(c.position, c.size)
	if client_server:
		out["main_controls"] = last_reserve
	return out


func overlapping_pairs() -> Array:
	var rects := docked_rects()
	var keys := rects.keys()
	var bad := []
	for i in keys.size():
		for j in range(i + 1, keys.size()):
			var a: Rect2 = rects[keys[i]]
			var b: Rect2 = rects[keys[j]]
			if a.has_area() and b.has_area() and a.grow(-0.5).intersects(b.grow(-0.5)):
				bad.append("%s x %s" % [keys[i], keys[j]])
	return bad


func _process(delta: float) -> void:
	if forced_size == Vector2.ZERO:
		var vp = get_viewport()
		if vp != null:
			var vis = vp.get_visible_rect().size
			var win = get_window()
			var win_px = win.size if win != null else Vector2i.ZERO
			if win_px != last_win_size or vis != last_vis_size:
				update_scale()
	if client_server:
		reserve_check_left -= delta
		if reserve_check_left <= 0.0:
			reserve_check_left = RESERVE_CHECK_SECONDS
			var r := reserve_rect()
			if not r.is_equal_approx(last_reserve):
				layout_panels()
	if studio_active():
		studio_status_left -= delta
		if studio_status_left <= 0.0:
			studio_status_left = STUDIO_STATUS_SECONDS
			push_studio_status()
	if toast_left > 0.0:
		toast_left -= delta / maxf(Engine.time_scale, 0.01)
		toast_panel.modulate.a = clampf(toast_left / 0.6, 0.0, 1.0)
		if toast_left <= 0.0:
			toast_panel.visible = false


func studio_default_enabled() -> bool:
	var args := OS.get_cmdline_user_args()
	if "--studio-ui" in args:
		return true
	if "--classic-hud" in args:
		return false
	return DisplayServer.get_name() != "headless"


func studio_active() -> bool:
	return studio_mode and chrome != null and is_instance_valid(chrome)


func get_chrome():
	return chrome


func ensure_chrome() -> void:
	if chrome != null and is_instance_valid(chrome):
		return
	chrome = StudioChromeScript.new()
	root.add_child(chrome)
	root.move_child(chrome, 0)
	chrome.action_requested.connect(_on_chrome_action)
	chrome.layout_changed.connect(layout_panels)
	var names := []
	for p in PRESETS:
		names.append(p[0])
	chrome.set_presets(names)
	chrome.set_building_theme(building_theme)
	chrome.set_floor_count(floor_total)
	chrome.scenario_name.text = scenario_name()
	chrome.set_prop_color_state(prop_color_value, prop_color_custom)


func set_studio_mode(on: bool) -> void:
	if on:
		ensure_chrome()
	studio_mode = on
	if chrome != null and is_instance_valid(chrome):
		chrome.visible = on
	if not on:
		restore_legacy_visibility()
	else:
		push_studio_status()
	layout_panels()


func toggle_studio_mode() -> void:
	set_studio_mode(not studio_mode)


func restore_legacy_visibility() -> void:
	top_bar.visible = true
	btn_controls.visible = true
	btn_inspector.visible = true
	inspector_panel.visible = inspector_expanded
	btn_tools.visible = true
	tools_panel.visible = tools_expanded
	timeline_panel.visible = timeline_enabled and timeline_has_frames
	minimap_panel.visible = minimap_state
	legend_panel.visible = labels_state


func set_workspace(ws: int) -> void:
	if not studio_active():
		set_studio_mode(true)
	if ws == StudioChromeScript.WS.DESIGN:
		select_tab(tab_index("Props"))
		if not tools_expanded:
			toggle_tools()
	elif ws == StudioChromeScript.WS.SIMULATE and active_tab == tab_index("Props"):
		select_tab(tab_index("Scenario"))
	chrome.set_workspace(ws)
	studio_tool = ["Select", "Place / Audit", "Inspect", "Viewport"][clampi(ws, 0, 3)]
	push_studio_status()
	layout_panels()


func workspace() -> int:
	return chrome.workspace if studio_active() else -1


func set_host_reserved_rect(r: Rect2) -> void:
	studio_host_rect = r
	studio_host_override = true
	layout_panels()


func clear_host_reserved_rect() -> void:
	studio_host_override = false
	layout_panels()


func studio_host() -> Rect2:
	if studio_host_override:
		return studio_host_rect
	return reserve_rect()


func palette_min_width() -> float:
	var saved := tools_scroll.custom_minimum_size
	tools_scroll.custom_minimum_size = Vector2.ZERO
	var w := palette_box.get_combined_minimum_size().x + dock_padding(tools_panel).x
	tools_scroll.custom_minimum_size = saved
	return ceilf(maxf(w, 120.0))


func layout_studio() -> void:
	if studio_layout_busy or not is_inside_tree() or not studio_active():
		return
	studio_layout_busy = true
	last_reserve = reserve_rect()
	chrome.host_rect = studio_host()
	chrome.left_min_width = palette_min_width()
	chrome.timeline_min_h = ceilf(timeline_panel.get_combined_minimum_size().y)
	chrome.timeline_wanted = timeline_enabled and timeline_has_frames
	chrome.palette_wanted = true
	chrome.set_floor_count(floor_total)
	var r: Dictionary = chrome.apply_layout(hud_size)
	studio_regions = r
	var clean: bool = chrome.workspace == StudioChromeScript.WS.CLEAN
	for c in [top_bar, btn_controls, btn_inspector, inspector_panel]:
		c.visible = false
	var tools_r: Rect2 = r.left_tools
	btn_tools.visible = tools_r.has_area()
	tools_panel.visible = tools_expanded and tools_r.has_area()
	if tools_r.has_area():
		studio_place_palette(tools_r)
	timeline_panel.visible = bool(r.timeline_on)
	if timeline_panel.visible:
		var tr: Rect2 = r.timeline
		timeline_panel.custom_minimum_size = Vector2.ZERO
		timeline_panel.reset_size()
		timeline_panel.position = tr.position
		timeline_panel.size = tr.size
	minimap_panel.visible = minimap_state and not clean
	legend_panel.visible = labels_state and not clean
	studio_place_center(r.center)
	studio_layout_busy = false


func studio_place_palette(rect: Rect2) -> void:
	var pad := dock_padding(tools_panel)
	btn_tools.custom_minimum_size.x = rect.size.x
	btn_tools.reset_size()
	btn_tools.position = rect.position
	btn_tools.size = Vector2(rect.size.x, btn_tools.size.y)
	if not tools_panel.visible:
		return
	var py := rect.position.y + btn_tools.size.y + 4.0
	var max_h := rect.end.y - py
	tools_scroll.custom_minimum_size = Vector2.ZERO
	var chrome_h := palette_box.get_combined_minimum_size().y - tools_scroll.get_combined_minimum_size().y
	var scroll_h := max_h - chrome_h - pad.y
	if scroll_h < 30.0:
		tools_panel.visible = false
		return
	var page_h := tools_box.get_combined_minimum_size().y
	tools_scroll.custom_minimum_size = Vector2(rect.size.x - pad.x, minf(page_h, scroll_h))
	tools_panel.reset_size()
	tools_panel.position = Vector2(rect.position.x, py)
	tools_panel.size = Vector2(rect.size.x, minf(tools_panel.size.y, max_h))


func carve_region(region: Rect2, obstacle: Rect2) -> Rect2:
	if not obstacle.has_area() or not region.intersects(obstacle):
		return region
	var above := Rect2(region.position, Vector2(region.size.x, obstacle.position.y - GAP - region.position.y))
	var left := Rect2(region.position, Vector2(obstacle.position.x - GAP - region.position.x, region.size.y))
	var right := Rect2(Vector2(obstacle.end.x + GAP, region.position.y), Vector2(region.end.x - obstacle.end.x - GAP, region.size.y))
	var best := Rect2()
	for cand in [above, left, right]:
		if cand.size.x >= 60.0 and cand.size.y >= 60.0 and cand.get_area() > best.get_area():
			best = cand
	return best if best.has_area() else Rect2(region.position, Vector2(region.size.x, maxf(above.size.y, 1.0)))


func studio_place_center(center: Rect2) -> void:
	var inner := center.grow(-GAP)
	if inner.size.x < 40.0 or inner.size.y < 40.0:
		for c in [toast_panel, hint_panel, minimap_panel, legend_panel, summary_panel, help_panel, spawn_popup]:
			c.visible = false
		return
	var bottom := inner.end.y
	var legend_r := Rect2()
	if legend_panel.visible:
		legend_panel.reset_size()
		legend_panel.size = Vector2(minf(legend_panel.size.x, inner.size.x * 0.4), minf(legend_panel.size.y, inner.size.y * 0.5))
		legend_panel.position = Vector2(inner.position.x, bottom - legend_panel.size.y)
		legend_r = Rect2(legend_panel.position, legend_panel.size)
	var mini_r := Rect2()
	if minimap_panel.visible:
		var pad := dock_padding(minimap_panel)
		var box: Control = minimap_panel.get_child(0)
		var chrome_h := box.get_combined_minimum_size().y - minimap.custom_minimum_size.y
		var w := clampf(hud_size.x * MINIMAP_SCREEN_FRACTION, MINIMAP_MIN_WIDTH, MINIMAP_MAX_WIDTH)
		w = minf(w, maxf(inner.size.x * 0.4, 120.0))
		var map_w := w - pad.x
		var map_h := minf(map_w * MINIMAP_ASPECT, maxf(inner.size.y * 0.45 - chrome_h - pad.y, MINIMAP_MIN_MAP_HEIGHT))
		minimap.custom_minimum_size = Vector2(map_w, map_h)
		minimap_panel.reset_size()
		minimap_panel.size = Vector2(w, map_h + chrome_h + pad.y)
		minimap_panel.position = Vector2(roundf(inner.end.x - w), roundf(bottom - minimap_panel.size.y))
		mini_r = Rect2(minimap_panel.position, minimap_panel.size)
	var band_l := inner.position.x + (legend_r.size.x + GAP if legend_r.has_area() else 0.0)
	var band_r := inner.end.x - (mini_r.size.x + GAP if mini_r.has_area() else 0.0)
	var band_bottom := bottom
	if band_r - band_l < 220.0:
		band_l = inner.position.x
		band_r = inner.end.x
		var tops := bottom
		if legend_r.has_area():
			tops = minf(tops, legend_r.position.y)
		if mini_r.has_area():
			tops = minf(tops, mini_r.position.y)
		band_bottom = tops - GAP
	var band_w := band_r - band_l
	if toast_panel.visible:
		fit_label_width(toast, toast_panel, band_w)
		toast_panel.reset_size()
		toast_panel.size.x = minf(toast_panel.size.x, band_w)
		toast_panel.position = Vector2(roundf(band_l + (band_w - toast_panel.size.x) * 0.5), band_bottom - toast_panel.size.y)
	var slot_top := band_bottom - TOAST_SLOT
	if toast_panel.visible:
		slot_top = minf(slot_top, toast_panel.position.y)
	if hint_panel.visible:
		fit_label_width(hint, hint_panel, band_w)
		hint_panel.reset_size()
		hint_panel.size.x = minf(hint_panel.size.x, band_w)
		hint_panel.position = Vector2(roundf(band_l + (band_w - hint_panel.size.x) * 0.5), slot_top - GAP - hint_panel.size.y)
		slot_top = hint_panel.position.y
	var region := Rect2(inner.position, Vector2(inner.size.x, maxf(slot_top - GAP - inner.position.y, 60.0)))
	region = carve_region(region, legend_r)
	region = carve_region(region, mini_r)
	if summary_panel.visible:
		adapt_columns(report_grid, 4, 2, summary_panel, report_box, region)
		fit_modal(summary_panel, summary_scroll, report_box, region)
	if help_panel.visible and using_structured_help:
		adapt_columns(controls_grid, 2, 1, help_panel, help_content, region)
	if help_panel.visible:
		fit_modal(help_panel, help_scroll, help_content, region)
	if spawn_popup.visible:
		var sbox: Control = spawn_popup.get_child(0)
		spawn_popup.reset_size()
		spawn_popup.size = Vector2(minf(spawn_popup.size.x, region.size.x), minf(spawn_popup.size.y, region.size.y))
		spawn_popup.position = Vector2(
			roundf(region.position.x + maxf(0.0, (region.size.x - spawn_popup.size.x) * 0.5)),
			roundf(region.position.y + maxf(0.0, (region.size.y - spawn_popup.size.y) * 0.5)))
		sbox.size = spawn_popup.size - dock_padding(spawn_popup)


func studio_rects() -> Dictionary:
	var out := {}
	if studio_active() and chrome.visible:
		out.merge(chrome.panel_rects())
	var items := {"controls_button": btn_controls, "top_bar": top_bar, "tools_toggle": btn_tools, "tools_panel": tools_panel,
		"inspector_toggle": btn_inspector, "inspector_panel": inspector_panel, "legend": legend_panel, "toast": toast_panel,
		"hint": hint_panel, "report": summary_panel, "help": help_panel, "spawn_popup": spawn_popup,
		"timeline": timeline_panel, "minimap": minimap_panel}
	for k in items:
		var c: Control = items[k]
		if c.visible and c.is_visible_in_tree():
			out[k] = Rect2(c.position, c.size)
	return out


func validate_layout_no_overlap() -> Array[String]:
	var bad: Array[String] = []
	if not studio_active():
		for b in overlapping_pairs():
			bad.append(str(b))
		return bad
	var rects := studio_rects()
	var host := studio_host()
	if host.has_area():
		rects["host"] = host
	var keys := rects.keys()
	var screen := Rect2(Vector2.ZERO, hud_size).grow(0.5)
	for i in keys.size():
		var a: Rect2 = rects[keys[i]]
		if keys[i] != "host" and a.has_area() and not screen.encloses(a):
			bad.append("%s outside viewport %s" % [keys[i], str(a)])
		for j in range(i + 1, keys.size()):
			var b: Rect2 = rects[keys[j]]
			if a.has_area() and b.has_area() and a.grow(-0.5).intersects(b.grow(-0.5)):
				bad.append("%s x %s" % [keys[i], keys[j]])
	return bad


func studio_center_rect() -> Rect2:
	return studio_regions.get("center", Rect2())


func stop_controls_at(p: Vector2) -> Array:
	var out := []
	var rects := studio_rects()
	for k in rects:
		var r: Rect2 = rects[k]
		if r.has_point(p) and k != "toast" and k != "hint":
			out.append(k)
	return out


func _on_chrome_action(id: StringName, args: Dictionary) -> void:
	_route_action(id, args)


func _route_action(id: StringName, args: Dictionary) -> bool:
	match id:
		&"file_save":
			var n := str(args.get("name", "")).strip_edges()
			if n != "":
				scenario_name_input.text = n
			scenario_save_requested.emit(scenario_name())
		&"file_load":
			var n2 := str(args.get("name", "")).strip_edges()
			if n2 != "":
				scenario_name_input.text = n2
			scenario_load_requested.emit(scenario_name())
		&"file_export_csv", &"file_export_md":
			report_export_requested.emit()
			studio_action_requested.emit(&"opt_export", {"format": str(args.get("format", "md"))})
		&"edit_clear_props":
			clear_props_requested.emit()
		&"edit_restore_walls":
			restore_walls_requested.emit()
		&"sim_play_pause":
			play_pause_requested.emit()
		&"sim_reset":
			reset_requested.emit()
		&"sim_speed":
			speed_requested.emit(float(args.get("value", 1.0)))
		&"preset":
			var i := int(args.get("index", -1))
			if i < 0 or i >= PRESETS.size():
				return false
			preset_requested.emit(PRESETS[i][1])
		&"view_camera":
			camera_mode_requested.emit(str(args.get("mode", "orbit")))
		&"view_first_person":
			first_person_toggled.emit()
		&"view_floor":
			var fi := int(args.get("index", -1))
			floor_view_requested.emit(maxi(floor_total - 1, 0) if fi < 0 else fi)
		&"view_overlay":
			var b: Button = {"heatmap": btn_heatmap, "trails": btn_trails, "attention": btn_attention, "minimap": btn_minimap,
				"lighting": btn_lighting, "studio": btn_studio}.get(str(args.get("overlay", "")))
			if b == null:
				return false
			b.pressed.emit()
		&"view_reset_camera":
			home_requested.emit()
		&"view_classic_hud":
			set_studio_mode(false)
		&"toggle_exit":
			exit_toggle_requested.emit(int(args.get("index", -1)))
		&"spawn_total":
			spawn_count_requested.emit(int(args.get("total", 1)))
		&"help_shortcuts":
			if studio_active():
				chrome.open_shortcuts()
			else:
				toggle_help()
		&"help_about":
			if studio_active():
				chrome.open_about()
			else:
				toggle_help()
		&"workspace":
			set_workspace(int(args.get("ws", 0)))
		&"prop_color":
			choose_prop_color(args.get("color", prop_color_value), bool(args.get("custom", true)))
		_:
			if id in STUDIO_ROUTED:
				studio_action_requested.emit(id, args)
			else:
				return false
	return true


func set_outliner_model(model: Dictionary) -> void:
	if studio_active():
		chrome.set_outliner_model(model)


func set_insights(data: Dictionary) -> void:
	if studio_active():
		chrome.set_insights(data)
		layout_panels()


func set_inspector_target(info: Dictionary) -> void:
	if studio_active():
		chrome.set_inspector_target(info)


func set_studio_status(d: Dictionary) -> void:
	if d.has("step_ms"):
		studio_step_ms = float(d.step_ms)
	if d.has("text"):
		studio_status_text = str(d.text)
	if d.has("tool"):
		studio_tool = str(d.tool)
	push_studio_status()


func open_report_card(bbcode: String) -> void:
	if studio_active():
		chrome.open_report_card(bbcode)
	else:
		show_toast(bbcode.left(120))


func push_studio_status() -> void:
	if not studio_active():
		return
	var floor_txt := "All"
	if floor_total > 0 and floor_shown < floor_total - 1:
		floor_txt = "%d / %d" % [floor_shown + 1, floor_total]
	elif floor_total > 0:
		floor_txt = "All (%d)" % floor_total
	chrome.camera_mode = camera_mode
	chrome.set_overlay_states({"heatmap": heatmap_state, "trails": trails_state, "attention": attention_state, "minimap": minimap_state,
		"lighting": lighting_state, "studio": studio_light, "floor": -1 if floor_total <= 0 or floor_shown >= floor_total - 1 else floor_shown})
	chrome.set_status({"tool": studio_tool, "fps": Engine.get_frames_per_second(), "step_ms": studio_step_ms,
		"escaped": int(kpi.get("escaped", 0)), "active": int(kpi.get("active", 0)), "floor": floor_txt, "text": studio_status_text})


func _shortcut_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F2 and not event.ctrl_pressed:
		toggle_studio_mode()
		get_viewport().set_input_as_handled()
