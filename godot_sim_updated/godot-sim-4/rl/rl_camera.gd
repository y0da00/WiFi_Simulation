extends Camera3D

signal left_clicked(screen_pos: Vector2)
signal left_double_clicked(screen_pos: Vector2)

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
const FLY_SECONDS = 0.75
const FRAME_YAW = 30.0
const FRAME_PITCH = -48.0
const FRAME_PADDING = 1.08
const FOLLOW_FLY_DISTANCE = 7.5
const FOLLOW_FLY_PITCH = -32.0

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
var left_double := false
var fly_left := 0.0
var fly_total := 0.0
var fly_from := {}
var fly_to := {}
var fly_node: Node3D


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
	cancel_fly()
	top_down = not top_down
	return top_down


func is_flying() -> bool:
	return fly_left > 0.0


func cancel_fly() -> void:
	if fly_left > 0.0 and fly_node != null and is_instance_valid(fly_node):
		target = fly_node
		following = true
	fly_left = 0.0
	fly_node = null


func fly_to_view(want_pivot: Vector3, want_yaw: float, want_pitch: float, want_distance: float, seconds := FLY_SECONDS, node: Node3D = null) -> void:
	if first_person:
		leave_first_person()
		blend_left = 0.0
	top_down = false
	following = false
	fly_from = {"pivot": pivot, "yaw": yaw, "pitch": pitch, "distance": distance}
	fly_to = {"pivot": want_pivot, "yaw": want_yaw, "pitch": clampf(want_pitch, MIN_PITCH, MAX_PITCH), "distance": clampf(want_distance, MIN_DISTANCE, MAX_DISTANCE)}
	fly_node = node
	fly_total = maxf(seconds, 0.01)
	fly_left = fly_total


func frame_distance(area: Rect2, height: float) -> float:
	var radius := 0.5 * Vector3(area.size.x, height, area.size.y).length()
	var half_fov := deg_to_rad(maxf(fov, 20.0) * 0.5)
	return clampf(radius / sin(half_fov) * FRAME_PADDING, 8.0, MAX_DISTANCE)


func frame_area(area: Rect2, y0: float, y1: float, seconds := FLY_SECONDS) -> void:
	var c := area.get_center()
	var want := Vector3(c.x, (y0 + y1) * 0.5, c.y)
	var dist := frame_distance(area, absf(y1 - y0) + 3.0)
	home = {"pivot": want, "yaw": FRAME_YAW, "pitch": FRAME_PITCH, "distance": dist}
	fly_to_view(want, FRAME_YAW, FRAME_PITCH, dist, seconds)


func fly_to_follow(node: Node3D, seconds := FLY_SECONDS) -> void:
	if not is_instance_valid(node):
		return
	target = node
	fly_to_view(node.global_position, yaw, FOLLOW_FLY_PITCH, FOLLOW_FLY_DISTANCE, seconds, node)


func smooth_reset_view(seconds := FLY_SECONDS) -> void:
	if home.is_empty():
		return
	fly_to_view(home.pivot, home.yaw, home.pitch, home.distance, seconds)


func process_fly(dt: float) -> void:
	if fly_left <= 0.0:
		return
	fly_left = maxf(fly_left - dt, 0.0)
	var w := clampf(1.0 - fly_left / fly_total, 0.0, 1.0)
	var e := w * w * (3.0 - 2.0 * w)
	var to_pivot: Vector3 = fly_to.pivot
	if fly_node != null and is_instance_valid(fly_node):
		to_pivot = fly_node.global_position
	pivot = (fly_from.pivot as Vector3).lerp(to_pivot, e)
	yaw = float(fly_from.yaw) + wrapf(float(fly_to.yaw) - float(fly_from.yaw), -180.0, 180.0) * e
	pitch = lerpf(float(fly_from.pitch), float(fly_to.pitch), e)
	distance = lerpf(float(fly_from.distance), float(fly_to.distance), e)
	if fly_left <= 0.0:
		if fly_node != null and is_instance_valid(fly_node):
			target = fly_node
			following = true
		fly_node = null


func follow(node: Node3D) -> void:
	if fly_node != null and fly_node != node:
		cancel_fly()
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
	cancel_fly()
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
	cancel_fly()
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
			cancel_fly()
			var speed = max(FLY_SPEED, distance * 0.6) * (FAST_FACTOR if Input.is_key_pressed(KEY_SHIFT) else 1.0)
			pivot += move.normalized() * speed * dt
			following = false
	if fly_left > 0.0:
		process_fly(dt)
	elif following and is_instance_valid(target):
		pivot = pivot.lerp(target.global_position, clamp(FOLLOW_SMOOTHING * dt, 0.0, 1.0))
	if first_person:
		update_fp_eye(dt)
	if blend_left > 0.0:
		blend_left = maxf(blend_left - dt, 0.0)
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
					left_double = event.double_click
					left_press_pos = event.position
					left_last_pos = event.position
				elif left_down:
					var was_drag = left_dragging
					left_down = false
					left_dragging = false
					if not was_drag:
						left_clicked.emit(event.position)
						if left_double:
							left_double_clicked.emit(event.position)
					left_double = false
			MOUSE_BUTTON_RIGHT:
				if event.pressed:
					cancel_fly()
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
				cancel_fly()
				distance = clamp(distance * ZOOM_FACTOR, MIN_DISTANCE, MAX_DISTANCE)
			MOUSE_BUTTON_WHEEL_DOWN when event.pressed:
				cancel_fly()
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
