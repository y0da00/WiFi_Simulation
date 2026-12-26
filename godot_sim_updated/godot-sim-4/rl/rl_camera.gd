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
const FP_LOOK_SENSITIVITY = 0.12
const FP_PITCH_LIMIT = 80.0
const FP_SMOOTHING = 14.0
const FP_SNAP_DISTANCE = 3.0
const AGENT_HALF_HEIGHT = 0.9
const BLEND_SECONDS = 0.45
const EXIT_FP_DISTANCE = 6.0
const EXIT_FP_PITCH = -28.0
const SHAKE_DECAY = 0.85
const SHAKE_MAX_OFFSET = 0.32
const SHAKE_MAX_ROLL = 2.6
const SHAKE_MAX_TILT = 1.8
const SHAKE_FREQ = 17.0
const SHAKE_FP_SCALE = 0.45

var pivot := Vector3.ZERO
var yaw := 30.0
var pitch := -50.0
var distance := 20.0
var target: Node3D
var following := true
var top_down := false
var first_person := false
var fp_eye_height := 1.55
var fp_yaw := 0.0
var fp_pitch := 0.0
var fp_eye := Vector3.ZERO
var fp_has_eye := false
var blend_from := Transform3D.IDENTITY
var blend_left := 0.0
var ws_blocked: Callable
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
var trauma := 0.0
var trauma_floor := 0.0
var shake_time := 0.0
var shake_offset := Vector3.ZERO
var shake_rot := Vector3.ZERO


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	current = true
	far = 1000.0
	last_tick = Time.get_ticks_usec()


func set_home(area: Rect2, y: float) -> void:
	home = {"pivot": Vector3(area.get_center().x, y, area.get_center().y), "yaw": 30.0, "pitch": -60.0,
		"distance": clamp(max(area.size.x, area.size.y) * 1.1, 8.0, MAX_DISTANCE)}


func add_trauma(amount: float) -> void:
	if is_finite(amount) and amount > 0.0:
		trauma = clampf(trauma + amount, 0.0, 1.0)


func hold_trauma(amount: float) -> void:
	if is_finite(amount):
		trauma_floor = clampf(amount, 0.0, 1.0)
		trauma = maxf(trauma, trauma_floor)


func shake_strength() -> float:
	return trauma * trauma


func update_shake(dt: float) -> void:
	if trauma_floor > 0.0:
		trauma = maxf(trauma, trauma_floor)
		trauma_floor = maxf(trauma_floor - SHAKE_DECAY * dt * 2.0, 0.0)
	if trauma <= 0.0:
		trauma = 0.0
		shake_offset = Vector3.ZERO
		shake_rot = Vector3.ZERO
		return
	shake_time += dt
	var k := shake_strength() * (SHAKE_FP_SCALE if first_person else 1.0)
	var t := shake_time * SHAKE_FREQ
	var amp := SHAKE_MAX_OFFSET * maxf(1.0, distance * 0.06) if not first_person else SHAKE_MAX_OFFSET
	shake_offset = Vector3(sin(t * 1.0) * 0.6 + sin(t * 2.31) * 0.4, sin(t * 1.37 + 1.1) * 0.6 + sin(t * 2.83) * 0.4, sin(t * 1.13 + 2.3) * 0.6 + sin(t * 2.57 + 0.7) * 0.4) * (amp * k)
	shake_rot = Vector3(deg_to_rad(SHAKE_MAX_TILT) * sin(t * 1.21 + 0.4), deg_to_rad(SHAKE_MAX_TILT) * sin(t * 0.93 + 1.9), deg_to_rad(SHAKE_MAX_ROLL) * sin(t * 1.53 + 2.7)) * k
	trauma = maxf(trauma - SHAKE_DECAY * dt, 0.0)
	if trauma <= 0.0:
		shake_offset = Vector3.ZERO
		shake_rot = Vector3.ZERO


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


func fp_eye_target() -> Vector3:
	return target.global_position + Vector3(0.0, fp_eye_height - AGENT_HALF_HEIGHT, 0.0)


func fp_basis() -> Basis:
	return Basis.from_euler(Vector3(deg_to_rad(fp_pitch), deg_to_rad(fp_yaw), 0.0))


func fp_look(relative: Vector2) -> void:
	fp_yaw = wrapf(fp_yaw - relative.x * FP_LOOK_SENSITIVITY, -180.0, 180.0)
	fp_pitch = clampf(fp_pitch - relative.y * FP_LOOK_SENSITIVITY, -FP_PITCH_LIMIT, FP_PITCH_LIMIT)


func fp_forward() -> Vector2:
	return Vector2(-sin(deg_to_rad(fp_yaw)), -cos(deg_to_rad(fp_yaw)))


func fp_right() -> Vector2:
	return Vector2(cos(deg_to_rad(fp_yaw)), -sin(deg_to_rad(fp_yaw)))


func update_fp_eye(dt: float) -> void:
	if not is_instance_valid(target):
		return
	var want := fp_eye_target()
	if not fp_has_eye or fp_eye.distance_to(want) > FP_SNAP_DISTANCE:
		fp_eye = want
		fp_has_eye = true
		return
	fp_eye = fp_eye.lerp(want, 1.0 - exp(-FP_SMOOTHING * dt))


func begin_blend() -> void:
	if is_inside_tree():
		blend_from = global_transform
		blend_left = BLEND_SECONDS


func enter_first_person(node: Node3D, yaw_deg: float) -> void:
	begin_blend()
	target = node
	following = true
	first_person = true
	top_down = false
	orbiting = false
	panning = false
	left_down = false
	left_dragging = false
	fp_yaw = wrapf(yaw_deg, -180.0, 180.0)
	fp_pitch = 0.0
	fp_has_eye = false


func leave_first_person() -> void:
	if not first_person:
		return
	begin_blend()
	first_person = false
	fp_has_eye = false
	yaw = fp_yaw
	pitch = EXIT_FP_PITCH
	distance = EXIT_FP_DISTANCE
	top_down = false
	if is_instance_valid(target):
		pivot = target.global_position
		following = true


func apply_transform() -> void:
	var want := Transform3D.IDENTITY
	if first_person and is_instance_valid(target):
		if not fp_has_eye:
			fp_eye = fp_eye_target()
			fp_has_eye = true
		want = Transform3D(fp_basis(), fp_eye)
	else:
		var b = view_basis()
		want = Transform3D(b, pivot + b.z * distance)
	if blend_left > 0.0:
		var w := clampf(1.0 - blend_left / BLEND_SECONDS, 0.0, 1.0)
		want = blend_from.interpolate_with(want, w * w * (3.0 - 2.0 * w))
	if shake_offset != Vector3.ZERO or shake_rot != Vector3.ZERO:
		want = Transform3D(want.basis * Basis.from_euler(shake_rot), want.origin + want.basis * shake_offset)
	global_transform = want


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
	blend_left = 0.0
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
	if input_enabled and not first_person and not typing() and not Input.is_key_pressed(KEY_CTRL):
		var move = Vector3.ZERO
		if not block_ws and not (ws_blocked.is_valid() and bool(ws_blocked.call())):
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
	if first_person:
		update_fp_eye(dt)
	if blend_left > 0.0:
		blend_left = maxf(blend_left - dt, 0.0)
	update_shake(dt)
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
				if first_person:
					left_down = false
					left_dragging = false
					return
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
		if first_person:
			if orbiting or Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED:
				fp_look(event.relative)
			return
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
