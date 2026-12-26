extends CanvasLayer

signal resume_requested
signal restart_requested
signal quit_requested
signal building_requested(path)

const FINE = Color(0.36, 1.0, 0.46)
const CAUTION = Color(1.0, 0.7, 0.16)
const DANGER = Color(1.0, 0.2, 0.14)
const CYAN = Color(0.35, 0.9, 1.0)
const BONE = Color(0.86, 0.84, 0.78)
const DIM = Color(0.55, 0.53, 0.5)
const BLOOD = Color(0.62, 0.06, 0.04)
const PANEL_BG = Color(0.015, 0.015, 0.018, 0.62)

const VIGNETTE_SHADER = """
shader_type canvas_item;
uniform float intensity = 0.0;
uniform vec4 tint : source_color = vec4(0.6, 0.0, 0.0, 1.0);
uniform float inner = 0.35;
void fragment() {
	vec2 uv = UV - vec2(0.5);
	float d = length(uv * vec2(1.0, 0.82)) * 1.65;
	float v = smoothstep(inner, 1.05, d);
	COLOR = vec4(tint.rgb, clamp(v * intensity, 0.0, 1.0));
}
"""


class Ecg extends Control:
	var t := 0.0
	var bpm := 72.0
	var color := Color(0.36, 1.0, 0.46)
	var flatline := false

	static func wave(ph: float) -> float:
		if ph < 0.08:
			return 0.1 * sin(ph / 0.08 * PI)
		if ph < 0.13:
			return 0.0
		if ph < 0.15:
			return -0.16 * (ph - 0.13) / 0.02
		if ph < 0.18:
			return lerpf(-0.16, 1.0, (ph - 0.15) / 0.03)
		if ph < 0.21:
			return lerpf(1.0, -0.32, (ph - 0.18) / 0.03)
		if ph < 0.24:
			return lerpf(-0.32, 0.0, (ph - 0.21) / 0.03)
		if ph < 0.4:
			return 0.22 * sin((ph - 0.24) / 0.16 * PI)
		return 0.0

	func _process(delta: float) -> void:
		t += delta
		queue_redraw()

	func _draw() -> void:
		var w = size.x
		var h = size.y
		var mid = h * 0.58
		for gx in range(0, int(w), 26):
			draw_line(Vector2(gx, 0), Vector2(gx, h), Color(color.r, color.g, color.b, 0.07), 1.0)
		for gy in range(0, int(h), 26):
			draw_line(Vector2(0, gy), Vector2(w, gy), Color(color.r, color.g, color.b, 0.07), 1.0)
		var pts = PackedVector2Array()
		var count = 160
		var beats = 2.6
		for i in count:
			var x = w * float(i) / float(count - 1)
			var ph = t * bpm / 60.0 - (1.0 - float(i) / float(count - 1)) * beats
			var y = 0.0 if flatline else wave(fposmod(ph, 1.0))
			pts.append(Vector2(x, mid - y * h * 0.5))
		draw_polyline(pts, Color(color.r, color.g, color.b, 0.25), 7.0, true)
		draw_polyline(pts, color, 2.6, true)
		draw_circle(pts[pts.size() - 1], 5.0, Color(1, 1, 1, 0.9))


class Bar extends Control:
	var value := 1.0
	var color := Color(0.36, 1.0, 0.46)
	var back := Color(0.1, 0.1, 0.1, 0.8)
	var segments := 20

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), back)
		var inner = Rect2(Vector2(3, 3), size - Vector2(6, 6))
		draw_rect(Rect2(inner.position, Vector2(inner.size.x * clampf(value, 0.0, 1.0), inner.size.y)), color)
		if segments > 1:
			for i in range(1, segments):
				var x = inner.position.x + inner.size.x * float(i) / float(segments)
				draw_line(Vector2(x, inner.position.y), Vector2(x, inner.end.y), Color(0, 0, 0, 0.45), 2.0)
		draw_rect(Rect2(Vector2.ZERO, size), Color(1, 1, 1, 0.18), false, 2.0)


class Crosshair extends Control:
	var spread := 0.0
	var color := Color(0.92, 0.92, 0.88, 0.85)

	func _draw() -> void:
		var c = size * 0.5
		var gap = 10.0 + spread * 26.0
		var length = 16.0
		for d in [Vector2.RIGHT, Vector2.LEFT, Vector2.UP, Vector2.DOWN]:
			draw_line(c + d * gap, c + d * (gap + length), Color(0, 0, 0, 0.6), 5.0)
			draw_line(c + d * gap, c + d * (gap + length), color, 2.5)
		draw_circle(c, 2.4, color)


class Hitmarker extends Control:
	var t := 0.0
	var headshot := false
	var killed := false

	func _process(delta: float) -> void:
		if t > 0.0:
			t = maxf(t - delta, 0.0)
			queue_redraw()

	func _draw() -> void:
		if t <= 0.0:
			return
		var c = size * 0.5
		var k = clampf(t / 0.3, 0.0, 1.0)
		var col = Color(1.0, 0.16, 0.1, k) if headshot or killed else Color(1, 1, 1, k)
		var inner = 14.0
		var outer = 30.0 + (8.0 if killed else 0.0)
		for d in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
			var n = d.normalized()
			draw_line(c + n * inner, c + n * outer, Color(0, 0, 0, 0.6 * k), 6.0)
			draw_line(c + n * inner, c + n * outer, col, 3.0)


var font: SystemFont
var root: Control
var ecg: Ecg
var condition_label: Label
var hp_label: Label
var hp_bar: Bar
var stamina_bar: Bar
var stamina_label: Label
var weapon_label: Label
var mag_label: Label
var reserve_label: Label
var reload_bar: Bar
var reload_label: Label
var flash_badge: Label
var flash_panel: PanelContainer
var objective_label: Label
var keycard_label: Label
var kills_label: Label
var floor_label: Label
var building_label: Label
var crosshair: Crosshair
var hitmarker: Hitmarker
var prompt_label: Label
var message_label: Label
var message_t := 0.0
var damage_rect: ColorRect
var damage_mat: ShaderMaterial
var dark_rect: ColorRect
var damage_flash := 0.0
var low_hp := false
var pulse_t := 0.0
var pause_overlay: Control
var end_overlay: Control
var end_title: Label
var end_sub: Label
var end_stats: Label
var loading_overlay: Control
var loading_label: Label
var hud_group: Control
var current_hp := 100.0
var health_state := "FINE"


func _ready() -> void:
	layer = 10
	process_mode = Node.PROCESS_MODE_ALWAYS


func build(buildings: Array) -> void:
	font = SystemFont.new()
	font.font_names = PackedStringArray(["Oswald", "Bebas Neue", "DejaVu Sans Condensed", "Liberation Sans Narrow", "Noto Sans", "Sans"])
	font.font_weight = 600
	root = Control.new()
	root.name = "HUDRoot"
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	full(root)
	add_child(root)
	dark_rect = vignette(Color(0, 0, 0, 1), 0.72, 0.42)
	damage_rect = vignette(Color(0.65, 0.0, 0.0, 1), 0.0, 0.3)
	damage_mat = damage_rect.material
	hud_group = Control.new()
	hud_group.mouse_filter = Control.MOUSE_FILTER_IGNORE
	full(hud_group)
	root.add_child(hud_group)
	build_health()
	build_weapon()
	build_objective()
	build_center()
	build_pause(buildings)
	build_end()
	build_loading()


func full(c: Control) -> void:
	c.anchor_left = 0.0
	c.anchor_top = 0.0
	c.anchor_right = 1.0
	c.anchor_bottom = 1.0
	c.offset_left = 0.0
	c.offset_top = 0.0
	c.offset_right = 0.0
	c.offset_bottom = 0.0


func anchor(c: Control, a: Vector4, o: Vector4) -> void:
	c.anchor_left = a.x
	c.anchor_top = a.y
	c.anchor_right = a.z
	c.anchor_bottom = a.w
	c.offset_left = o.x
	c.offset_top = o.y
	c.offset_right = o.z
	c.offset_bottom = o.w


func vignette(color: Color, intensity: float, inner: float) -> ColorRect:
	var r = ColorRect.new()
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	full(r)
	var sh = Shader.new()
	sh.code = VIGNETTE_SHADER
	var mat = ShaderMaterial.new()
	mat.shader = sh
	mat.set_shader_parameter("intensity", intensity)
	mat.set_shader_parameter("tint", color)
	mat.set_shader_parameter("inner", inner)
	r.material = mat
	root.add_child(r)
	return r


func label(text: String, size: int, color: Color, outline := 6) -> Label:
	var l = Label.new()
	l.text = text
	var s = LabelSettings.new()
	s.font = font
	s.font_size = size
	s.font_color = color
	s.outline_size = outline
	s.outline_color = Color(0, 0, 0, 0.85)
	s.shadow_size = 4
	s.shadow_color = Color(0, 0, 0, 0.5)
	s.shadow_offset = Vector2(2, 3)
	l.label_settings = s
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func panel(accent: Color) -> PanelContainer:
	var p = PanelContainer.new()
	var sb = StyleBoxFlat.new()
	sb.bg_color = PANEL_BG
	sb.border_color = Color(accent.r, accent.g, accent.b, 0.75)
	sb.border_width_left = 5
	sb.border_width_bottom = 1
	sb.border_width_top = 1
	sb.border_width_right = 1
	sb.content_margin_left = 22
	sb.content_margin_right = 22
	sb.content_margin_top = 14
	sb.content_margin_bottom = 14
	sb.corner_radius_top_right = 6
	sb.corner_radius_bottom_right = 6
	p.add_theme_stylebox_override("panel", sb)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return p


func build_health() -> void:
	var p = panel(FINE)
	anchor(p, Vector4(0, 1, 0, 1), Vector4(44, -330, 664, -44))
	hud_group.add_child(p)
	var box = VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	p.add_child(box)
	var top = HBoxContainer.new()
	box.add_child(top)
	top.add_child(label("CONDITION", 26, DIM, 4))
	var spacer = Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(spacer)
	condition_label = label("FINE", 40, FINE)
	top.add_child(condition_label)
	ecg = Ecg.new()
	ecg.custom_minimum_size = Vector2(570, 104)
	ecg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(ecg)
	var hp_row = HBoxContainer.new()
	hp_row.add_theme_constant_override("separation", 14)
	box.add_child(hp_row)
	hp_bar = Bar.new()
	hp_bar.custom_minimum_size = Vector2(440, 30)
	hp_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hp_row.add_child(hp_bar)
	hp_label = label("100", 34, BONE)
	hp_row.add_child(hp_label)
	var st_row = HBoxContainer.new()
	st_row.add_theme_constant_override("separation", 14)
	box.add_child(st_row)
	stamina_bar = Bar.new()
	stamina_bar.custom_minimum_size = Vector2(440, 14)
	stamina_bar.segments = 10
	stamina_bar.color = Color(0.85, 0.85, 0.75)
	stamina_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	st_row.add_child(stamina_bar)
	stamina_label = label("STAMINA", 22, DIM, 4)
	st_row.add_child(stamina_label)


func build_weapon() -> void:
	var p = panel(CAUTION)
	anchor(p, Vector4(1, 1, 1, 1), Vector4(-604, -300, -44, -44))
	hud_group.add_child(p)
	var box = VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	p.add_child(box)
	weapon_label = label("9MM SERVICE PISTOL", 32, BONE)
	weapon_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	box.add_child(weapon_label)
	var ammo_row = HBoxContainer.new()
	ammo_row.alignment = BoxContainer.ALIGNMENT_END
	ammo_row.add_theme_constant_override("separation", 12)
	box.add_child(ammo_row)
	mag_label = label("12", 96, Color(1, 1, 0.94), 8)
	ammo_row.add_child(mag_label)
	reserve_label = label("/ 36", 48, DIM)
	reserve_label.size_flags_vertical = Control.SIZE_SHRINK_END
	ammo_row.add_child(reserve_label)
	var reload_row = HBoxContainer.new()
	reload_row.alignment = BoxContainer.ALIGNMENT_END
	reload_row.add_theme_constant_override("separation", 12)
	box.add_child(reload_row)
	reload_label = label("RELOADING", 22, CAUTION, 4)
	reload_label.visible = false
	reload_row.add_child(reload_label)
	reload_bar = Bar.new()
	reload_bar.custom_minimum_size = Vector2(300, 16)
	reload_bar.color = CAUTION
	reload_bar.segments = 1
	reload_bar.visible = false
	reload_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	reload_row.add_child(reload_bar)
	var badge_row = HBoxContainer.new()
	badge_row.alignment = BoxContainer.ALIGNMENT_END
	box.add_child(badge_row)
	flash_panel = PanelContainer.new()
	var sb = StyleBoxFlat.new()
	sb.bg_color = Color(0.95, 0.88, 0.6, 0.18)
	sb.border_color = Color(0.95, 0.88, 0.6, 0.8)
	sb.set_border_width_all(2)
	sb.content_margin_left = 14
	sb.content_margin_right = 14
	sb.content_margin_top = 2
	sb.content_margin_bottom = 2
	sb.set_corner_radius_all(4)
	flash_panel.add_theme_stylebox_override("panel", sb)
	flash_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	badge_row.add_child(flash_panel)
	flash_badge = label("FLASHLIGHT ON", 24, Color(1.0, 0.93, 0.7), 3)
	flash_panel.add_child(flash_badge)


func build_objective() -> void:
	var p = panel(BLOOD)
	anchor(p, Vector4(0, 0, 0, 0), Vector4(44, 40, 1084, 270))
	hud_group.add_child(p)
	var box = VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	p.add_child(box)
	box.add_child(label("OBJECTIVE", 22, Color(0.85, 0.25, 0.2), 4))
	objective_label = label("FIND THE EXIT KEYCARD (UPPER FLOOR)", 38, BONE)
	box.add_child(objective_label)
	keycard_label = label("KEYCARD:  NOT FOUND", 28, DANGER, 4)
	box.add_child(keycard_label)
	var row = HBoxContainer.new()
	row.add_theme_constant_override("separation", 36)
	box.add_child(row)
	kills_label = label("KILLS  0", 28, BONE, 4)
	row.add_child(kills_label)
	floor_label = label("FLOOR  1 / 1", 28, BONE, 4)
	row.add_child(floor_label)
	building_label = label("BUILDING", 28, DIM, 4)
	row.add_child(building_label)


func build_center() -> void:
	crosshair = Crosshair.new()
	crosshair.mouse_filter = Control.MOUSE_FILTER_IGNORE
	anchor(crosshair, Vector4(0.5, 0.5, 0.5, 0.5), Vector4(-80, -80, 80, 80))
	hud_group.add_child(crosshair)
	hitmarker = Hitmarker.new()
	hitmarker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	anchor(hitmarker, Vector4(0.5, 0.5, 0.5, 0.5), Vector4(-80, -80, 80, 80))
	hud_group.add_child(hitmarker)
	prompt_label = label("", 40, Color(1.0, 0.95, 0.8), 8)
	prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	anchor(prompt_label, Vector4(0.5, 0.5, 0.5, 0.5), Vector4(-700, 110, 700, 170))
	hud_group.add_child(prompt_label)
	message_label = label("", 44, CAUTION, 8)
	message_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	anchor(message_label, Vector4(0.5, 0, 0.5, 0), Vector4(-900, 300, 900, 370))
	hud_group.add_child(message_label)


func button(text: String, accent: Color) -> Button:
	var b = Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(560, 74)
	b.add_theme_font_override("font", font)
	b.add_theme_font_size_override("font_size", 34)
	b.add_theme_color_override("font_color", BONE)
	b.add_theme_color_override("font_hover_color", Color(1, 1, 1))
	b.focus_mode = Control.FOCUS_NONE
	for state in ["normal", "hover", "pressed"]:
		var sb = StyleBoxFlat.new()
		sb.bg_color = Color(0.05, 0.03, 0.03, 0.9) if state == "normal" else (Color(accent.r * 0.45, accent.g * 0.45, accent.b * 0.45, 0.95) if state == "hover" else Color(accent.r * 0.7, accent.g * 0.7, accent.b * 0.7, 1.0))
		sb.border_color = accent
		sb.set_border_width_all(2)
		sb.border_width_left = 6
		sb.set_corner_radius_all(4)
		b.add_theme_stylebox_override(state, sb)
	return b


func overlay_base(color: Color) -> Control:
	var o = ColorRect.new()
	o.color = color
	full(o)
	o.mouse_filter = Control.MOUSE_FILTER_STOP
	o.visible = false
	root.add_child(o)
	return o


func centered_box(parent: Control) -> VBoxContainer:
	var center = CenterContainer.new()
	full(center)
	parent.add_child(center)
	var box = VBoxContainer.new()
	box.add_theme_constant_override("separation", 16)
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	center.add_child(box)
	return box


func build_pause(buildings: Array) -> void:
	pause_overlay = overlay_base(Color(0.0, 0.0, 0.0, 0.72))
	var box = centered_box(pause_overlay)
	var title = label("PAUSED", 110, Color(0.85, 0.12, 0.08), 10)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	var resume = button("RESUME", FINE)
	resume.pressed.connect(func(): resume_requested.emit())
	box.add_child(resume)
	var restart = button("RESTART", CAUTION)
	restart.pressed.connect(func(): restart_requested.emit())
	box.add_child(restart)
	var sw = label("SWITCH BUILDING", 30, DIM, 4)
	sw.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(sw)
	for entry in buildings:
		var b = button(str(entry[0]), CYAN)
		var path = str(entry[1])
		b.pressed.connect(func(): building_requested.emit(path))
		box.add_child(b)
	var quit = button("QUIT", DANGER)
	quit.pressed.connect(func(): quit_requested.emit())
	box.add_child(quit)
	var hint = label("WASD MOVE  SHIFT SPRINT  SPACE JUMP  LMB FIRE  R RELOAD  F FLASHLIGHT  E INTERACT  1/2 WEAPONS  ESC PAUSE", 24, DIM, 3)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(hint)


func build_end() -> void:
	end_overlay = overlay_base(Color(0.02, 0.0, 0.0, 0.82))
	var box = centered_box(end_overlay)
	end_title = label("YOU DIED", 150, DANGER, 12)
	end_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(end_title)
	end_sub = label("", 38, BONE, 6)
	end_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(end_sub)
	end_stats = label("", 34, BONE, 5)
	end_stats.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(end_stats)
	var restart = button("RESTART", CAUTION)
	restart.pressed.connect(func(): restart_requested.emit())
	box.add_child(restart)
	var quit = button("QUIT", DANGER)
	quit.pressed.connect(func(): quit_requested.emit())
	box.add_child(quit)


func build_loading() -> void:
	loading_overlay = overlay_base(Color(0, 0, 0, 1))
	var box = centered_box(loading_overlay)
	loading_label = label("LOADING", 60, Color(0.85, 0.12, 0.08), 8)
	loading_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(loading_label)


func _process(delta: float) -> void:
	if root == null:
		return
	damage_flash = maxf(damage_flash - delta * 1.6, 0.0)
	pulse_t += delta
	var pulse = 0.0
	if low_hp:
		pulse = 0.38 + 0.22 * sin(pulse_t * 5.2)
	damage_mat.set_shader_parameter("intensity", clampf(maxf(damage_flash, pulse), 0.0, 1.4))
	if message_t > 0.0:
		message_t -= delta
		message_label.modulate.a = clampf(message_t / 0.6, 0.0, 1.0)
		if message_t <= 0.0:
			message_label.text = ""


func set_health(hp: float, max_hp: float) -> void:
	current_hp = hp
	var frac = clampf(hp / max_hp, 0.0, 1.0)
	var col = FINE
	health_state = "FINE"
	ecg.bpm = 72.0
	if hp < 30.0:
		col = DANGER
		health_state = "DANGER"
		ecg.bpm = 138.0
	elif hp < 65.0:
		col = CAUTION
		health_state = "CAUTION"
		ecg.bpm = 104.0
	ecg.color = col
	ecg.flatline = hp <= 0.0
	condition_label.text = health_state if hp > 0.0 else "DECEASED"
	condition_label.label_settings.font_color = col
	hp_bar.value = frac
	hp_bar.color = col
	hp_bar.queue_redraw()
	hp_label.text = "%d" % int(ceil(hp))
	low_hp = hp > 0.0 and hp < 30.0


func set_stamina(value: float, exhausted: bool) -> void:
	stamina_bar.value = value
	stamina_bar.color = DANGER if exhausted else Color(0.85, 0.85, 0.75)
	stamina_bar.queue_redraw()
	stamina_label.text = "WINDED" if exhausted else "STAMINA"


func set_weapon(title: String, mag: int, reserve: int, reloading: bool, progress: float) -> void:
	weapon_label.text = title
	mag_label.text = "%d" % mag
	mag_label.label_settings.font_color = DANGER if mag == 0 else Color(1, 1, 0.94)
	reserve_label.text = "/ %d" % reserve
	reload_bar.visible = reloading
	reload_label.visible = reloading
	reload_bar.value = progress
	reload_bar.queue_redraw()


func set_flashlight(on: bool) -> void:
	flash_badge.text = "FLASHLIGHT ON" if on else "FLASHLIGHT OFF"
	flash_panel.modulate = Color(1, 1, 1, 1) if on else Color(0.55, 0.55, 0.55, 0.8)


func set_objective(text: String) -> void:
	objective_label.text = text


func set_keycard(has: bool) -> void:
	keycard_label.text = "KEYCARD:  ACQUIRED" if has else "KEYCARD:  NOT FOUND"
	keycard_label.label_settings.font_color = CYAN if has else DANGER


func set_kills(n: int) -> void:
	kills_label.text = "KILLS  %d" % n


func set_floor(index: int, total: int, on_stairs: bool) -> void:
	floor_label.text = ("FLOOR  %d / %d" % [index + 1, total]) + ("  STAIRS" if on_stairs else "")


func set_building(text: String) -> void:
	building_label.text = text


func set_prompt(text: String) -> void:
	prompt_label.text = text


func set_crosshair(spread: float, visible_now: bool) -> void:
	crosshair.spread = lerpf(crosshair.spread, spread, 0.3)
	crosshair.visible = visible_now
	crosshair.queue_redraw()


func show_hitmarker(headshot: bool, killed: bool) -> void:
	hitmarker.t = 0.3
	hitmarker.headshot = headshot
	hitmarker.killed = killed
	hitmarker.queue_redraw()


func flash_damage(amount: float) -> void:
	damage_flash = clampf(damage_flash + 0.45 + amount / 40.0, 0.0, 1.3)


func show_message(text: String, color := CAUTION, duration := 2.6) -> void:
	message_label.text = text
	message_label.label_settings.font_color = color
	message_label.modulate.a = 1.0
	message_t = duration


func show_pause(on: bool) -> void:
	pause_overlay.visible = on


func show_end(won: bool, stats: String) -> void:
	end_overlay.visible = true
	end_title.text = "YOU ESCAPED" if won else "YOU DIED"
	end_title.label_settings.font_color = FINE if won else DANGER
	end_sub.text = "Extraction successful. The city burns behind you." if won else "The infected overwhelmed you."
	end_stats.text = stats
	hud_group.visible = false


func hide_end() -> void:
	end_overlay.visible = false
	hud_group.visible = true


func show_loading(on: bool, text := "") -> void:
	loading_overlay.visible = on
	if text != "":
		loading_label.text = text


func reset_view() -> void:
	damage_flash = 0.0
	low_hp = false
	message_t = 0.0
	message_label.text = ""
	prompt_label.text = ""
	hitmarker.t = 0.0
	hide_end()
	show_pause(false)
