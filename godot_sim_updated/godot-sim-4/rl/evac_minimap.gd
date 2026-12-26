extends Control

signal jump_requested(world_pos: Vector2)

const C_BG = Color(0.027, 0.086, 0.180, 0.96)
const C_FRAME = Color(0.231, 0.510, 0.965, 0.55)
const C_GRID = Color(0.302, 0.553, 0.902, 0.12)
const C_GRID_MAJOR = Color(0.302, 0.553, 0.902, 0.24)
const C_WALL = Color(0.741, 0.855, 1.0, 0.92)
const C_WALL_INTERIOR = Color(0.580, 0.725, 0.925, 0.78)
const C_BREACH = Color(0.133, 0.925, 0.996)
const C_EXIT_OPEN = Color(0.133, 0.906, 0.420)
const C_EXIT_BLOCKED = Color(0.973, 0.231, 0.180)
const C_FIRE = Color(1.0, 0.420, 0.078)
const C_FIRE_HOT = Color(1.0, 0.180, 0.08)
const C_SMOKE = Color(0.62, 0.64, 0.70, 0.32)
const C_SELECT = Color(1.0, 0.85, 0.15)
const C_TEXT = Color(0.741, 0.855, 1.0, 0.9)
const PAD = 10.0
const GRID_METERS = 1.0
const MAJOR_EVERY = 5
const AGENT_RADIUS = 3.2
const EXIT_RADIUS = 4.5
const DASH = 4.0

var area := Rect2(-5.0, -5.0, 10.0, 10.0)
var floor_index := 0
var floor_label := ""
var walls := []
var exits := []
var fire_cells := []
var agents := []
var selected_slot := -1
var draws := 0
var font: Font


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	focus_mode = Control.FOCUS_NONE
	tooltip_text = "Blueprint minimap: click to fly the camera to that spot"
	font = ThemeDB.fallback_font


func set_area(r: Rect2) -> void:
	if r.size.x <= 0.01 or r.size.y <= 0.01:
		return
	area = r.grow(1.0)
	queue_redraw()


func set_floor_data(fi: int, label: String, wall_list: Array, exit_list: Array, fire_list: Array, agent_list: Array, selected := -1) -> void:
	floor_index = fi
	floor_label = label
	walls = wall_list
	exits = exit_list
	fire_cells = fire_list
	agents = agent_list
	selected_slot = selected
	queue_redraw()


func view_rect() -> Rect2:
	return Rect2(Vector2(PAD, PAD), (size - Vector2(PAD, PAD) * 2.0).max(Vector2(1.0, 1.0)))


func map_scale() -> float:
	var vr := view_rect()
	return minf(vr.size.x / maxf(area.size.x, 0.01), vr.size.y / maxf(area.size.y, 0.01))


func map_offset() -> Vector2:
	var vr := view_rect()
	return vr.position + (vr.size - area.size * map_scale()) * 0.5


func world_to_minimap(pos) -> Vector2:
	var p := Vector2.ZERO
	if pos is Vector3:
		p = Vector2(pos.x, pos.z)
	elif pos is Vector2:
		p = pos
	return map_offset() + (p - area.position) * map_scale()


func minimap_to_world(local_pos: Vector2) -> Vector2:
	var sc := maxf(map_scale(), 0.000001)
	return area.position + (local_pos - map_offset()) / sc


func map_rect() -> Rect2:
	return Rect2(map_offset(), area.size * map_scale())


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		click_at(event.position)
		accept_event()


func click_at(local_pos: Vector2) -> Vector2:
	var mr := map_rect()
	var clamped := Vector2(clampf(local_pos.x, mr.position.x, mr.end.x), clampf(local_pos.y, mr.position.y, mr.end.y))
	var world := minimap_to_world(clamped)
	jump_requested.emit(world)
	return world


func draw_summary() -> Dictionary:
	var out := {"walls": 0, "breached": 0, "exits_open": 0, "exits_blocked": 0, "fire": 0, "smoke": 0, "agents": 0, "selected": false}
	for w in walls:
		if bool(w.get("breached", false)):
			out.breached += 1
		else:
			out.walls += 1
	for e in exits:
		if bool(e.get("blocked", false)):
			out.exits_blocked += 1
		else:
			out.exits_open += 1
	for c in fire_cells:
		if float(c.get("fire", 0.0)) > 0.15:
			out.fire += 1
		else:
			out.smoke += 1
	for a in agents:
		out.agents += 1
		if bool(a.get("selected", false)):
			out.selected = true
	return out


func _draw() -> void:
	draws += 1
	var full := Rect2(Vector2.ZERO, size)
	draw_rect(full, C_BG, true)
	var mr := map_rect()
	var sc := map_scale()
	if sc > 0.0:
		var step := GRID_METERS * sc
		if step >= 4.0:
			var x0 := ceilf(area.position.x / GRID_METERS) * GRID_METERS
			var x := x0
			while x <= area.end.x:
				var gx := world_to_minimap(Vector2(x, area.position.y)).x
				var major := int(roundf(x / GRID_METERS)) % MAJOR_EVERY == 0
				draw_line(Vector2(gx, mr.position.y), Vector2(gx, mr.end.y), C_GRID_MAJOR if major else C_GRID, 1.0)
				x += GRID_METERS
			var y := ceilf(area.position.y / GRID_METERS) * GRID_METERS
			while y <= area.end.y:
				var gy := world_to_minimap(Vector2(area.position.x, y)).y
				var major_y := int(roundf(y / GRID_METERS)) % MAJOR_EVERY == 0
				draw_line(Vector2(mr.position.x, gy), Vector2(mr.end.x, gy), C_GRID_MAJOR if major_y else C_GRID, 1.0)
				y += GRID_METERS
	for c in fire_cells:
		var cp := world_to_minimap(c.get("pos", Vector2.ZERO))
		var hot := float(c.get("fire", 0.0))
		var half := maxf(0.25 * sc, 1.5)
		if hot > 0.15:
			draw_rect(Rect2(cp - Vector2(half, half), Vector2(half, half) * 2.0), C_FIRE.lerp(C_FIRE_HOT, clampf(hot, 0.0, 1.0)), true)
		else:
			draw_rect(Rect2(cp - Vector2(half, half), Vector2(half, half) * 2.0), C_SMOKE, true)
	for w in walls:
		var a := world_to_minimap(w.get("p0", Vector2.ZERO))
		var b := world_to_minimap(w.get("p1", Vector2.ZERO))
		if bool(w.get("breached", false)):
			draw_dashed_line(a, b, C_BREACH, 2.0, DASH)
		else:
			var thick := clampf(float(w.get("thickness", 0.15)) * sc, 1.0, 3.0)
			draw_line(a, b, C_WALL_INTERIOR if bool(w.get("is_interior", false)) else C_WALL, thick)
	for e in exits:
		var ep := world_to_minimap(e.get("pos", Vector2.ZERO))
		var blocked := bool(e.get("blocked", false))
		var col := C_EXIT_BLOCKED if blocked else C_EXIT_OPEN
		draw_circle(ep, EXIT_RADIUS, Color(col, 0.35))
		draw_arc(ep, EXIT_RADIUS, 0.0, TAU, 20, col, 1.5)
		if blocked:
			var r := EXIT_RADIUS * 0.6
			draw_line(ep + Vector2(-r, -r), ep + Vector2(r, r), col, 1.5)
			draw_line(ep + Vector2(-r, r), ep + Vector2(r, -r), col, 1.5)
	for ag in agents:
		var p := world_to_minimap(ag.get("pos", Vector2.ZERO))
		var col: Color = ag.get("color", Color.WHITE)
		if bool(ag.get("selected", false)):
			draw_circle(p, AGENT_RADIUS + 3.0, Color(C_SELECT, 0.25))
			draw_arc(p, AGENT_RADIUS + 3.0, 0.0, TAU, 20, C_SELECT, 1.5)
		draw_circle(p, AGENT_RADIUS, col)
	draw_rect(full.grow(-0.5), C_FRAME, false, 1.0)
	if font != null and floor_label != "":
		draw_string(font, Vector2(PAD, size.y - 4.0), floor_label, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, C_TEXT)
