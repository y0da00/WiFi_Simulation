extends Node

const AgentScript = preload("res://rl/rl_agent.gd")

const REMOVE_PICK_RADIUS = 0.6
const SELECT_PICK_RADIUS = 1.0
const DIRECT_HIT_RADIUS = 0.35

var host
var camera
var hud
var enabled := true
var shown_floor := 0
var auto_floor := true
var placing := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func setup(owner_host, cam, hud_node, start_auto_floor := true) -> void:
	host = owner_host
	camera = cam
	hud = hud_node
	auto_floor = start_auto_floor
	if camera != null and camera.has_signal("left_clicked"):
		camera.left_clicked.connect(on_left_click)
	if camera != null and camera.has_signal("left_double_clicked"):
		camera.left_double_clicked.connect(on_left_double_click)
	if hud != null:
		hud.floor_up_pressed.connect(on_floor_up)
		hud.floor_down_pressed.connect(on_floor_down)
		hud.floor_top_pressed.connect(on_floor_top)
		hud.floor_bottom_pressed.connect(on_floor_bottom)
		hud.floor_follow_pressed.connect(on_floor_follow)


func on_left_click(screen: Vector2) -> void:
	if not enabled or host == null:
		return
	if placing:
		if host.has_method("place_agent_at"):
			host.place_agent_at(screen)
	elif host.has_method("select_agent_at"):
		host.select_agent_at(screen)


func on_left_double_click(screen: Vector2) -> void:
	if not enabled or host == null or placing:
		return
	if host.has_method("fly_to_agent_at"):
		host.fly_to_agent_at(screen)


func floor_count() -> int:
	if host != null and host.has_method("get_floor_count"):
		return int(host.get_floor_count())
	return 0


func sync_floor(index: int, auto: bool) -> void:
	var count = floor_count()
	auto_floor = auto
	if count <= 0:
		shown_floor = 0
		if hud != null:
			hud.set_floor_info(0, 0, auto_floor)
		return
	shown_floor = clampi(index, 0, count - 1)
	if hud != null:
		hud.set_floor_info(shown_floor, count, auto_floor)


func goto_floor(index: int) -> void:
	var count = floor_count()
	if count <= 0:
		return
	auto_floor = false
	shown_floor = clampi(index, 0, count - 1)
	if host != null and host.has_method("apply_floor"):
		host.apply_floor(shown_floor)
	if hud != null:
		hud.set_floor_info(shown_floor, count, auto_floor)
		hud.show_toast("Floor %d / %d" % [shown_floor + 1, count])


func step_floor(delta: int) -> void:
	goto_floor(shown_floor + delta)


func on_floor_up() -> void:
	step_floor(1)


func on_floor_down() -> void:
	step_floor(-1)


func on_floor_top() -> void:
	var count = floor_count()
	if count > 0:
		goto_floor(count - 1)


func on_floor_bottom() -> void:
	goto_floor(0)


func on_floor_follow() -> void:
	enable_auto_floor()


func enable_auto_floor() -> void:
	var count = floor_count()
	if count <= 0:
		return
	auto_floor = true
	if host != null and host.has_method("on_auto_floor_enabled"):
		host.on_auto_floor_enabled()
	if hud != null:
		hud.set_floor_info(shown_floor, count, auto_floor)
		hud.show_toast("Floor follows the agent")


func set_placing(on: bool) -> void:
	placing = on
	if hud != null:
		hud.show_toast("Placement mode on: left click on floor %d" % (shown_floor + 1) if placing else "Placement mode off")
		if hud.has_method("set_toggle_state"):
			hud.set_toggle_state("place_agent", placing)


func typing() -> bool:
	var vp = get_viewport()
	return vp != null and vp.gui_get_focus_owner() != null


func handle_input(event: InputEvent) -> bool:
	if not enabled or host == null:
		return false
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_MIDDLE:
			var vp = get_viewport()
			if vp != null:
				vp.gui_release_focus()
			if host.has_method("remove_agent_at"):
				return bool(host.remove_agent_at(event.position))
			return false
		if event.button_index == MOUSE_BUTTON_LEFT:
			if camera != null and camera.has_signal("left_clicked"):
				return false
			if placing:
				if host.has_method("place_agent_at"):
					host.place_agent_at(event.position)
					return true
			elif host.has_method("select_agent_at"):
				return bool(host.select_agent_at(event.position))
		return false
	if not event is InputEventKey or not event.pressed or event.echo:
		return false
	if typing():
		return false
	var key = event.keycode
	if key >= KEY_1 and key <= KEY_9:
		if key - KEY_1 < floor_count():
			goto_floor(key - KEY_1)
			return true
		return false
	match key:
		KEY_0:
			enable_auto_floor()
			return true
		KEY_PAGEUP:
			step_floor(1)
			return true
		KEY_PAGEDOWN:
			step_floor(-1)
			return true
		KEY_TAB, KEY_N:
			if host.has_method("cycle_agent"):
				host.cycle_agent(-1 if event.shift_pressed else 1)
				return true
		KEY_X:
			if event.shift_pressed:
				if host.has_method("add_agents_all_floors"):
					host.add_agents_all_floors()
					return true
			elif not host.has_method("can_place_agent") or bool(host.can_place_agent()):
				set_placing(not placing)
				return true
		KEY_DELETE:
			if host.has_method("remove_selected_agent"):
				host.remove_selected_agent()
				return true
		KEY_H:
			if hud != null:
				hud.toggle_all()
				return true
		KEY_F1, KEY_K, KEY_SLASH, KEY_QUESTION:
			if hud != null:
				hud.toggle_help()
				return true
		KEY_EQUAL, KEY_PLUS, KEY_KP_ADD:
			if host.has_method("change_speed"):
				host.change_speed(1)
				return true
		KEY_MINUS, KEY_KP_SUBTRACT:
			if host.has_method("change_speed"):
				host.change_speed(-1)
				return true
		KEY_SPACE:
			if host.has_method("toggle_pause"):
				host.toggle_pause()
				return true
		KEY_M:
			if host.has_method("cycle_driver"):
				host.cycle_driver()
				return true
		KEY_ENTER, KEY_KP_ENTER:
			if host.has_method("restart_sim"):
				host.restart_sim()
				return true
		KEY_P:
			if host.has_method("toggle_route"):
				host.toggle_route()
				return true
		KEY_L:
			if hud != null:
				hud.toggle_legend()
				hud.show_toast("Legend %s" % ("on" if hud.legend_panel.visible else "off"))
				return true
		KEY_V:
			if host.has_method("toggle_rays"):
				host.toggle_rays()
				return true
		KEY_G:
			if host.has_method("toggle_heatmap"):
				host.toggle_heatmap()
				return true
		KEY_T:
			if camera != null:
				var td = camera.toggle_top_down()
				if hud != null:
					hud.show_toast("Top-down view" if td else "Perspective view")
				return true
		KEY_F:
			if host.has_method("follow_selected_agent"):
				host.follow_selected_agent()
				return true
		KEY_R:
			if host.has_method("reset_camera_view"):
				host.reset_camera_view()
				return true
		KEY_HOME:
			if host.has_method("frame_building"):
				host.frame_building()
				return true
		KEY_ESCAPE:
			if placing:
				set_placing(false)
				return true
			if host.has_method("on_escape"):
				host.on_escape()
				return true
	return false


static func plane_point(cam: Camera3D, screen: Vector2, y: float):
	if cam == null:
		return null
	var origin = cam.project_ray_origin(screen)
	var dir = cam.project_ray_normal(screen)
	if absf(dir.y) < 0.0001:
		return null
	var t = (y - origin.y) / dir.y
	if t <= 0.0:
		return null
	var hit = origin + dir * t
	return Vector2(hit.x, hit.z)


static func ray_segment_closest(origin: Vector3, dir: Vector3, a: Vector3, b: Vector3) -> Vector2:
	var seg := b - a
	var w := origin - a
	var a_dot := dir.dot(dir)
	var b_dot := dir.dot(seg)
	var c_dot := seg.dot(seg)
	var d_dot := dir.dot(w)
	var e_dot := seg.dot(w)
	var denom := a_dot * c_dot - b_dot * b_dot
	var s := 0.0
	var t := 0.0
	if c_dot <= 1e-8:
		s = 0.0
		t = maxf(0.0, -d_dot / maxf(a_dot, 1e-8))
	else:
		if denom > 1e-8:
			s = clampf((a_dot * e_dot - b_dot * d_dot) / denom, 0.0, 1.0)
		else:
			s = 0.0
		t = (b_dot * s - d_dot) / maxf(a_dot, 1e-8)
		if t < 0.0:
			t = 0.0
			s = clampf(e_dot / c_dot, 0.0, 1.0)
	var p_ray := origin + dir * t
	var p_seg := a + seg * s
	return Vector2(p_ray.distance_to(p_seg), t)


static func pick_body_from_ray(cam: Camera3D, screen: Vector2, entries: Array, max_radius := REMOVE_PICK_RADIUS):
	if cam == null or entries.is_empty():
		return null
	var origin := cam.project_ray_origin(screen)
	var dir := cam.project_ray_normal(screen)
	var best_direct = null
	var best_direct_t := INF
	var best_near = null
	var best_near_dist := max_radius
	for entry in entries:
		var body: Node3D = entry["body"]
		if body == null or not is_instance_valid(body):
			continue
		var half_h := AgentScript.HALF_HEIGHT
		var foot := body.global_position - Vector3(0.0, half_h, 0.0)
		var seg_a: Vector3
		var seg_b: Vector3
		if "fallen" in body and body.fallen:
			var yaw := float(body.yaw) if "yaw" in body else 0.0
			var along := Vector3(-sin(yaw), 0.0, -cos(yaw))
			seg_a = foot + Vector3(0.0, 0.15, 0.0)
			seg_b = seg_a + along * 1.1
		else:
			seg_a = foot + Vector3(0.0, 0.25, 0.0)
			seg_b = foot + Vector3(0.0, maxf(half_h * 2.0 - 0.25, 0.35), 0.0)
		var res := ray_segment_closest(origin, dir, seg_a, seg_b)
		var dist := res.x
		var t := res.y
		if t <= 0.0 or dist > max_radius:
			continue
		if dist <= DIRECT_HIT_RADIUS and t < best_direct_t:
			best_direct = entry["id"]
			best_direct_t = t
		if dist < best_near_dist:
			best_near = entry["id"]
			best_near_dist = dist
	if best_direct != null:
		return best_direct
	return best_near
