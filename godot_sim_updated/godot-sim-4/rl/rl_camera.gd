extends Camera3D

signal left_clicked(screen_pos: Vector2)

const ORBIT_SPEED = 0.25
const PAN_SPEED = 0.0016
const LEFT_DRAG_THRESHOLD = 6.0
const ZOOM_FACTOR = 0.88
const MIN_DISTANCE = 1.0
const MAX_DISTANCE = 250.0
const MIN_PITCH = -89.5
const MAX_PITCH = 25.0
const TOP_DOWN_PITCH = -89.9
const FLY_SPEED = 4.0
const FAST_FACTOR = 4.0
const FOLLOW_SMOOTHING = 8.0

var pivot := Vector3.ZERO
var yaw := 30.0
var pitch := -50.0
var distance := 20.0
var target: Node3D
var following := true
var top_down := false
var orbiting := false
var panning := false
var left_down := false
var left_dragging := false
var left_press_pos := Vector2.ZERO
var left_last_pos := Vector2.ZERO
var can_left_pan: Callable
var left_pan_blocked: Callable
var input_enabled := true
var block_ws := false
var home := {}
var last_tick := 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	current = true
	far = 1000.0
	last_tick = Time.get_ticks_usec()


func set_home(area: Rect2, y: float) -> void:
	home = {"pivot": Vector3(area.get_center().x, y, area.get_center().y), "yaw": 30.0, "pitch": -60.0,
		"distance": clamp(max(area.size.x, area.size.y) * 1.1, 8.0, MAX_DISTANCE)}


func reset_view() -> void:
	if home.is_empty():
		return
	pivot = home.pivot
	yaw = home.yaw
	pitch = home.pitch
	distance = home.distance
	top_down = false
	following = false


func toggle_top_down() -> bool:
	top_down = not top_down
	return top_down


func follow(node: Node3D) -> void:
	target = node
	following = true


func focus_height(y: float) -> void:
	following = false
	pivot.y = y


func view_basis() -> Basis:
	return Basis.from_euler(Vector3(deg_to_rad(TOP_DOWN_PITCH if top_down else pitch), deg_to_rad(yaw), 0.0))


func flat_forward() -> Vector3:
	return Vector3(-sin(deg_to_rad(yaw)), 0.0, -cos(deg_to_rad(yaw)))


func flat_right() -> Vector3:
	return Vector3(cos(deg_to_rad(yaw)), 0.0, -sin(deg_to_rad(yaw)))


func typing() -> bool:
	return get_viewport().gui_get_focus_owner() != null


func apply_transform() -> void:
	var b = view_basis()
	global_transform = Transform3D(b, pivot + b.z * distance)


func plane_hit(screen: Vector2, y: float):
	var origin = project_ray_origin(screen)
	var dir = project_ray_normal(screen)
	if absf(dir.y) < 0.08:
		return null
	var t = (y - origin.y) / dir.y
	if t <= 0.0 or t > distance * 6.0:
		return null
	return origin + dir * t


func pan_world(from_screen: Vector2, to_screen: Vector2) -> void:
	apply_transform()
	var p0 = plane_hit(from_screen, pivot.y)
	var p1 = plane_hit(to_screen, pivot.y)
	if p0 != null and p1 != null:
		var delta = p0 - p1
		delta.y = 0.0
		var max_step = maxf(distance * 1.5, 2.0)
		if delta.length() > max_step:
			delta = delta.normalized() * max_step
		pivot += delta
	else:
		var rel = to_screen - from_screen
		var b = view_basis()
		pivot += (-b.x * rel.x + b.y * rel.y) * distance * PAN_SPEED
	following = false
	apply_transform()


func _process(_delta: float) -> void:
	var now = Time.get_ticks_usec()
	var dt = clamp((now - last_tick) / 1000000.0, 0.0, 0.1)
	last_tick = now
	if left_down and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		left_down = false
		left_dragging = false
	if (orbiting or panning) and not Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
		orbiting = false
		panning = false
	if input_enabled and not typing() and not Input.is_key_pressed(KEY_CTRL):
		var move = Vector3.ZERO
		if not block_ws:
			if Input.is_physical_key_pressed(KEY_W):
				move += flat_forward()
			if Input.is_physical_key_pressed(KEY_S):
				move -= flat_forward()
		if Input.is_physical_key_pressed(KEY_D):
			move += flat_right()
		if Input.is_physical_key_pressed(KEY_A):
			move -= flat_right()
		if Input.is_physical_key_pressed(KEY_E):
			move += Vector3.UP
		if Input.is_physical_key_pressed(KEY_Q):
			move -= Vector3.UP
		if move != Vector3.ZERO:
			var speed = max(FLY_SPEED, distance * 0.6) * (FAST_FACTOR if Input.is_key_pressed(KEY_SHIFT) else 1.0)
			pivot += move.normalized() * speed * dt
			following = false
	if following and is_instance_valid(target):
		pivot = pivot.lerp(target.global_position, clamp(FOLLOW_SMOOTHING * dt, 0.0, 1.0))
	apply_transform()


func _unhandled_input(event: InputEvent) -> void:
	if not input_enabled:
		orbiting = false
		panning = false
		left_down = false
		left_dragging = false
		return
	if event is InputEventMouseButton:
		match event.button_index:
			MOUSE_BUTTON_LEFT:
				if event.pressed:
					if orbiting or panning:
						return
					if can_left_pan.is_valid() and not bool(can_left_pan.call(event.position)):
						left_down = false
						left_dragging = false
						return
					left_down = true
					left_dragging = false
					left_press_pos = event.position
					left_last_pos = event.position
				elif left_down:
					var was_drag = left_dragging
					left_down = false
					left_dragging = false
					if not was_drag:
						left_clicked.emit(event.position)
			MOUSE_BUTTON_RIGHT:
				if event.pressed:
					left_down = false
					left_dragging = false
					if event.shift_pressed:
						panning = true
						orbiting = false
					else:
						orbiting = true
						panning = false
				else:
					orbiting = false
					panning = false
			MOUSE_BUTTON_WHEEL_UP when event.pressed:
				distance = clamp(distance * ZOOM_FACTOR, MIN_DISTANCE, MAX_DISTANCE)
			MOUSE_BUTTON_WHEEL_DOWN when event.pressed:
				distance = clamp(distance / ZOOM_FACTOR, MIN_DISTANCE, MAX_DISTANCE)
	elif event is InputEventMouseMotion:
		if orbiting:
			yaw -= event.relative.x * ORBIT_SPEED
			if not top_down:
				pitch = clamp(pitch - event.relative.y * ORBIT_SPEED, MIN_PITCH, MAX_PITCH)
		elif panning:
			var b = view_basis()
			pivot += (-b.x * event.relative.x + b.y * event.relative.y) * distance * PAN_SPEED
			following = false
		elif left_down:
			if left_pan_blocked.is_valid() and bool(left_pan_blocked.call()):
				left_down = false
				left_dragging = false
				return
			if not left_dragging:
				if event.position.distance_to(left_press_pos) >= LEFT_DRAG_THRESHOLD:
					left_dragging = true
					pan_world(left_press_pos, event.position)
					left_last_pos = event.position
			else:
				pan_world(left_last_pos, event.position)
				left_last_pos = event.position
