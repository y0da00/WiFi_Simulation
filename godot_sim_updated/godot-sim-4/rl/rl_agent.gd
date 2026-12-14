extends CharacterBody3D

const SPEED = 4.0
const HALF_HEIGHT = 0.9
const RADIUS = 0.25
const TURN_RATE = 10.0
const NOMINAL_MPS = 1.4
const NORMAL_MPS_MIN = 1.0
const NORMAL_MPS_MAX = 1.6
const SLOW_CHANCE = 0.15
const SLOW_FACTOR_MIN = 0.4
const SLOW_FACTOR_MAX = 0.8
const SPRINT_MULT = 1.9
const MAX_SPRINT_SPEED = 3.6
const STAIR_SPEED = 0.6
const STAIR_SPRINT_MULT = 1.3
const STAMINA_DRAIN = 0.14
const STAMINA_REGEN_WALK = 0.06
const STAMINA_REGEN_IDLE = 0.16
const IDLE_SPEED_THRESHOLD = 0.3
const EXHAUSTED_FACTOR = 0.75
const EXHAUSTED_RECOVER = 0.35
const ACCEL = 3.0
const DECEL = 5.0
const RECOVERY_MIN = 2.0
const RECOVERY_MAX = 5.0
const SLOW_RECOVERY_BIAS = 0.45
const SLOW_SCALE_MIN = 0.86
const SLOW_SCALE_MAX = 0.95
const SLOW_DARKEN_MIN = 0.18
const SLOW_DARKEN_MAX = 0.48
const FALL_PITCH = 1.48
const KNOWLEDGE_COLORS = [Color(0.15, 0.95, 0.3), Color(1.0, 0.85, 0.1), Color(1.0, 0.25, 0.2)]
const MARKER_RADIUS = 0.11
const MARKER_LIFT = 0.18
const AGENT_LAYER_BITS = ((1 << 10) - 1) << 20

var requested_movement := Vector2.ZERO
var sprint_intent := false
var stamina := 1.0
var sprinting := false
var exhausted := false
var walk_speed := NOMINAL_MPS
var max_speed := NOMINAL_MPS
var yaw := 0.0
var wall_contact := false
var agent_contact := false
var agent_contacts := 0
var contact_push := 0.0
var slow := false
var fallen := false
var recovery_left := 0.0
var recovery_total := 0.0
var standing_layer := 0
var standing_mask := 0
var floor_y := 0.0
var ramp = null
var base_color := Color.WHITE
var body_mesh: Node3D
var body_material: StandardMaterial3D
var pants_material: StandardMaterial3D
var skin_material: StandardMaterial3D
var shoe_material: StandardMaterial3D
var knowledge_material: StandardMaterial3D

var rig_root: Node3D
var pelvis_pivot: Node3D
var torso_pivot: Node3D
var neck_pivot: Node3D
var head_pivot: Node3D
var shoulder_l: Node3D
var elbow_l: Node3D
var shoulder_r: Node3D
var elbow_r: Node3D
var hip_l: Node3D
var knee_l: Node3D
var hip_r: Node3D
var knee_r: Node3D

var anim_time := 0.0
var gait_phase := 0.0
var sloppiness := 0.3
var arm_asym := 1.15
var limp_offset := 0.12
var fall_blend := 0.0
var exhausted_blend := 0.0


func _ready() -> void:
	motion_mode = CharacterBody3D.MOTION_MODE_FLOATING
	collision_layer = 0
	var shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = RADIUS
	capsule.height = HALF_HEIGHT * 2.0 - 0.2
	shape.shape = capsule
	add_child(shape)


func make_material(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.85
	return mat


func add_box(parent: Node3D, size: Vector3, pos: Vector3, mat: StandardMaterial3D) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = mat
	mi.mesh = mesh
	mi.position = pos
	parent.add_child(mi)
	return mi


func add_capsule(parent: Node3D, radius: float, height: float, pos: Vector3, mat: StandardMaterial3D) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := CapsuleMesh.new()
	mesh.radius = radius
	mesh.height = height
	mesh.radial_segments = 8
	mesh.rings = 4
	mesh.material = mat
	mi.mesh = mesh
	mi.position = pos
	parent.add_child(mi)
	return mi


func add_sphere(parent: Node3D, radius: float, pos: Vector3, mat: StandardMaterial3D) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = 8
	mesh.rings = 4
	mesh.material = mat
	mi.mesh = mesh
	mi.position = pos
	parent.add_child(mi)
	return mi


func add_cylinder(parent: Node3D, radius: float, height: float, pos: Vector3, mat: StandardMaterial3D) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = height
	mesh.radial_segments = 8
	mesh.rings = 2
	mesh.material = mat
	mi.mesh = mesh
	mi.position = pos
	parent.add_child(mi)
	return mi


func add_visuals(color: Color) -> void:
	base_color = color
	body_mesh = Node3D.new()
	add_child(body_mesh)
	body_material = make_material(color)
	pants_material = make_material(color.darkened(0.45))
	skin_material = make_material(Color(0.88, 0.72, 0.58))
	shoe_material = make_material(Color(0.14, 0.14, 0.16))
	var face_mat := make_material(Color(0.12, 0.12, 0.15))

	rig_root = Node3D.new()
	rig_root.position = Vector3(0.0, -HALF_HEIGHT, 0.0)
	body_mesh.add_child(rig_root)

	pelvis_pivot = Node3D.new()
	pelvis_pivot.position = Vector3(0.0, 0.90, 0.0)
	rig_root.add_child(pelvis_pivot)
	add_box(pelvis_pivot, Vector3(0.30, 0.14, 0.19), Vector3.ZERO, pants_material)

	torso_pivot = Node3D.new()
	torso_pivot.position = Vector3(0.0, 0.07, 0.0)
	pelvis_pivot.add_child(torso_pivot)
	add_box(torso_pivot, Vector3(0.34, 0.44, 0.21), Vector3(0.0, 0.22, 0.0), body_material)

	neck_pivot = Node3D.new()
	neck_pivot.position = Vector3(0.0, 0.44, 0.0)
	torso_pivot.add_child(neck_pivot)
	add_cylinder(neck_pivot, 0.055, 0.09, Vector3(0.0, 0.045, 0.0), skin_material)

	head_pivot = Node3D.new()
	head_pivot.position = Vector3(0.0, 0.09, 0.0)
	neck_pivot.add_child(head_pivot)
	add_sphere(head_pivot, 0.125, Vector3(0.0, 0.115, 0.0), skin_material)
	add_box(head_pivot, Vector3(0.14, 0.045, 0.05), Vector3(0.0, 0.12, -0.115), face_mat)

	shoulder_l = Node3D.new()
	shoulder_l.position = Vector3(-0.215, 0.39, 0.0)
	torso_pivot.add_child(shoulder_l)
	add_capsule(shoulder_l, 0.048, 0.28, Vector3(0.0, -0.13, 0.0), body_material)
	elbow_l = Node3D.new()
	elbow_l.position = Vector3(0.0, -0.26, 0.0)
	shoulder_l.add_child(elbow_l)
	add_capsule(elbow_l, 0.04, 0.25, Vector3(0.0, -0.12, 0.0), skin_material)
	add_sphere(elbow_l, 0.045, Vector3(0.0, -0.25, 0.0), skin_material)

	shoulder_r = Node3D.new()
	shoulder_r.position = Vector3(0.215, 0.39, 0.0)
	torso_pivot.add_child(shoulder_r)
	add_capsule(shoulder_r, 0.048, 0.28, Vector3(0.0, -0.13, 0.0), body_material)
	elbow_r = Node3D.new()
	elbow_r.position = Vector3(0.0, -0.26, 0.0)
	shoulder_r.add_child(elbow_r)
	add_capsule(elbow_r, 0.04, 0.25, Vector3(0.0, -0.12, 0.0), skin_material)
	add_sphere(elbow_r, 0.045, Vector3(0.0, -0.25, 0.0), skin_material)

	hip_l = Node3D.new()
	hip_l.position = Vector3(-0.095, -0.05, 0.0)
	pelvis_pivot.add_child(hip_l)
	add_capsule(hip_l, 0.068, 0.42, Vector3(0.0, -0.20, 0.0), pants_material)
	knee_l = Node3D.new()
	knee_l.position = Vector3(0.0, -0.41, 0.0)
	hip_l.add_child(knee_l)
	add_capsule(knee_l, 0.052, 0.40, Vector3(0.0, -0.19, 0.0), pants_material)
	add_box(knee_l, Vector3(0.095, 0.07, 0.20), Vector3(0.0, -0.405, -0.045), shoe_material)

	hip_r = Node3D.new()
	hip_r.position = Vector3(0.095, -0.05, 0.0)
	pelvis_pivot.add_child(hip_r)
	add_capsule(hip_r, 0.068, 0.42, Vector3(0.0, -0.20, 0.0), pants_material)
	knee_r = Node3D.new()
	knee_r.position = Vector3(0.0, -0.41, 0.0)
	hip_r.add_child(knee_r)
	add_capsule(knee_r, 0.052, 0.40, Vector3(0.0, -0.19, 0.0), pants_material)
	add_box(knee_r, Vector3(0.095, 0.07, 0.20), Vector3(0.0, -0.405, -0.045), shoe_material)

	var marker := MeshInstance3D.new()
	var dot := SphereMesh.new()
	dot.radius = MARKER_RADIUS
	dot.height = MARKER_RADIUS * 2.0
	dot.radial_segments = 8
	dot.rings = 4
	knowledge_material = StandardMaterial3D.new()
	knowledge_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	knowledge_material.albedo_color = KNOWLEDGE_COLORS[0]
	dot.material = knowledge_material
	marker.mesh = dot
	marker.position = Vector3(0.0, HALF_HEIGHT + MARKER_LIFT, 0.0)
	add_child(marker)

	body_mesh.rotation.y = yaw


func set_tint(color: Color) -> void:
	if body_material != null:
		body_material.albedo_color = color
	if pants_material != null:
		pants_material.albedo_color = color.darkened(0.45)


func set_knowledge_marker(level: int) -> void:
	if knowledge_material == null:
		return
	knowledge_material.albedo_color = KNOWLEDGE_COLORS[clampi(level, 0, KNOWLEDGE_COLORS.size() - 1)]


func sample_max_speed(rng: RandomNumberGenerator) -> void:
	var mps := rng.randf_range(NORMAL_MPS_MIN, NORMAL_MPS_MAX)
	slow = rng.randf() < SLOW_CHANCE
	if slow:
		mps *= rng.randf_range(SLOW_FACTOR_MIN, SLOW_FACTOR_MAX)
	walk_speed = mps
	max_speed = walk_speed
	gait_phase = rng.randf_range(0.0, TAU)
	sloppiness = rng.randf_range(0.18, 0.55)
	arm_asym = rng.randf_range(0.72, 1.38)
	limp_offset = rng.randf_range(-0.24, 0.24)
	apply_body_look()


func recovery_duration(rng: RandomNumberGenerator) -> float:
	var span := rng.randf()
	if slow:
		span = SLOW_RECOVERY_BIAS + (1.0 - SLOW_RECOVERY_BIAS) * span
	return lerpf(RECOVERY_MIN, RECOVERY_MAX, span)


func fall(duration: float) -> void:
	if fallen:
		return
	fallen = true
	if collision_layer != 0:
		standing_layer = collision_layer
		standing_mask = collision_mask
	collision_layer = 0
	collision_mask = standing_mask & ~AGENT_LAYER_BITS
	recovery_total = maxf(duration, 0.05)
	recovery_left = recovery_total
	requested_movement = Vector2.ZERO
	sprint_intent = false
	sprinting = false
	velocity = Vector3.ZERO


func recovery_fraction() -> float:
	if not fallen or recovery_total <= 0.0:
		return 0.0
	return clampf(recovery_left / recovery_total, 0.0, 1.0)


func apply_body_look() -> void:
	if body_mesh == null or body_material == null:
		return
	if not slow:
		body_mesh.scale = Vector3.ONE
		set_tint(base_color)
		return
	var depth := clampf(1.0 - walk_speed / NOMINAL_MPS, 0.0, 1.0)
	body_mesh.scale = Vector3.ONE * lerpf(SLOW_SCALE_MAX, SLOW_SCALE_MIN, depth)
	set_tint(base_color.darkened(lerpf(SLOW_DARKEN_MIN, SLOW_DARKEN_MAX, depth)))


func stand_visual() -> void:
	fall_blend = 0.0
	exhausted_blend = 0.0
	if body_mesh == null or rig_root == null:
		return
	body_mesh.rotation.y = yaw
	rig_root.rotation = Vector3.ZERO
	rig_root.position = Vector3(0.0, -HALF_HEIGHT, 0.0)
	pelvis_pivot.position = Vector3(0.0, 0.90, 0.0)
	pelvis_pivot.rotation = Vector3.ZERO
	torso_pivot.rotation = Vector3.ZERO
	head_pivot.rotation = Vector3.ZERO
	shoulder_l.rotation = Vector3.ZERO
	elbow_l.rotation = Vector3.ZERO
	shoulder_r.rotation = Vector3.ZERO
	elbow_r.rotation = Vector3.ZERO
	hip_l.rotation = Vector3.ZERO
	knee_l.rotation = Vector3.ZERO
	hip_r.rotation = Vector3.ZERO
	knee_r.rotation = Vector3.ZERO


func update_visual(delta: float) -> void:
	if body_mesh == null or rig_root == null:
		return
	body_mesh.rotation.y = yaw
	var blend := clampf(TURN_RATE * delta, 0.0, 1.0)
	fall_blend = lerpf(fall_blend, 1.0 if fallen else 0.0, blend)
	exhausted_blend = lerpf(exhausted_blend, 1.0 if exhausted else 0.0, clampf(5.0 * delta, 0.0, 1.0))

	anim_time += delta
	var spd := current_speed()
	var walk_ref := maxf(walk_speed, 0.5)
	var move_t := clampf(spd / walk_ref, 0.0, 1.0)
	var run_t := clampf((spd - walk_ref * 1.05) / maxf(walk_ref * 0.75, 0.4), 0.0, 1.0)
	var idle_t := 1.0 - move_t
	var active_t := 1.0 - fall_blend

	var stride_freq := lerpf(5.0, 9.8, run_t) * clampf(spd / walk_ref, 0.0, 1.65)
	if exhausted:
		stride_freq *= 0.82
	gait_phase += delta * stride_freq
	if not is_visible_in_tree():
		return

	var ph_l := gait_phase
	var ph_r := gait_phase + PI + limp_offset
	var sin_l := sin(ph_l)
	var sin_r := sin(ph_r)
	var cos_l := cos(ph_l)
	var cos_r := cos(ph_r)

	var breathe := sin(anim_time * 2.2 + gait_phase * 0.1)
	var idle_sway := sin(anim_time * 1.35) * 0.04

	var bob := move_t * (lerpf(0.035, 0.085, run_t) * absf(sin(gait_phase)) + 0.015 * sloppiness * sin(gait_phase * 2.0))
	var crouch := 0.06 * exhausted_blend + 0.04 * run_t
	pelvis_pivot.position.y = lerpf(0.90, 0.90 + bob - crouch, active_t)
	pelvis_pivot.rotation.z = active_t * (move_t * (0.06 + 0.08 * sloppiness) * sin(gait_phase) + idle_t * idle_sway)
	pelvis_pivot.rotation.y = active_t * move_t * lerpf(0.08, 0.18, run_t) * sin(gait_phase)

	var lean := -(0.06 * move_t + 0.28 * run_t + 0.32 * exhausted_blend + 0.10 * sloppiness * move_t)
	torso_pivot.rotation.x = active_t * (lean + idle_t * 0.03 * breathe)
	torso_pivot.rotation.z = active_t * (move_t * (0.07 + 0.11 * sloppiness) * cos(gait_phase) + idle_t * idle_sway * 0.7)
	torso_pivot.rotation.y = active_t * (-move_t * lerpf(0.10, 0.24, run_t) * sin(gait_phase))

	head_pivot.rotation.x = active_t * (-0.22 * exhausted_blend + move_t * (0.06 + 0.09 * sloppiness) * sin(gait_phase * 2.0) + idle_t * 0.04 * breathe)
	head_pivot.rotation.z = active_t * (move_t * 0.12 * sloppiness * sin(gait_phase))

	var leg_amp := move_t * lerpf(0.55, 1.08, run_t) * lerpf(1.0, 0.76, exhausted_blend)
	var knee_lift := move_t * lerpf(0.65, 1.45, run_t) * lerpf(1.0, 0.78, exhausted_blend)
	hip_l.rotation.x = lerpf(sin_l * leg_amp, 0.18, fall_blend)
	hip_r.rotation.x = lerpf(sin_r * leg_amp, -0.12, fall_blend)
	hip_l.rotation.z = lerpf(0.0, -0.18, fall_blend)
	hip_r.rotation.z = lerpf(0.0, 0.22, fall_blend)
	knee_l.rotation.x = lerpf(-maxf(0.0, cos_l + 0.25 * run_t) * knee_lift - 0.12 * exhausted_blend * move_t, -0.25, fall_blend)
	knee_r.rotation.x = lerpf(-maxf(0.0, cos_r + 0.25 * run_t) * knee_lift - 0.12 * exhausted_blend * move_t, -0.35, fall_blend)

	var arm_base := move_t * lerpf(0.50, 1.22, run_t) * lerpf(1.0, 0.55, exhausted_blend)
	var asym_l := arm_asym
	var asym_r := 2.0 - arm_asym
	var flail := move_t * (0.12 + 0.24 * run_t) * sloppiness
	shoulder_l.rotation.x = lerpf(-sin_l * arm_base * asym_l + 0.12 * exhausted_blend + idle_t * 0.04 * breathe, 0.65, fall_blend)
	shoulder_r.rotation.x = lerpf(-sin_r * arm_base * asym_r + 0.12 * exhausted_blend - idle_t * 0.04 * breathe, 0.45, fall_blend)
	shoulder_l.rotation.z = lerpf(-0.08 - flail * (0.6 + 0.5 * absf(sin_l)), -0.55, fall_blend)
	shoulder_r.rotation.z = lerpf(0.08 + flail * (0.6 + 0.5 * absf(sin_r)), 0.48, fall_blend)

	var elbow_flex := move_t * lerpf(0.32, 1.15, run_t) + 0.15 * idle_t + 0.20 * exhausted_blend
	elbow_l.rotation.x = lerpf(elbow_flex + maxf(0.0, -sin_l) * 0.35 * move_t * asym_l, 0.35, fall_blend)
	elbow_r.rotation.x = lerpf(elbow_flex + maxf(0.0, -sin_r) * 0.35 * move_t * asym_r, 0.45, fall_blend)

	rig_root.rotation.x = lerpf(0.0, -FALL_PITCH, fall_blend)
	rig_root.position.y = lerpf(-HALF_HEIGHT, -HALF_HEIGHT + 0.16, fall_blend)


func place(position_on_floor: Vector2, y: float, layer: int, mask: int) -> void:
	floor_y = y
	standing_layer = layer
	standing_mask = mask
	collision_layer = layer
	collision_mask = mask
	ramp = null
	global_position = Vector3(position_on_floor.x, y + HALF_HEIGHT, position_on_floor.y)
	velocity = Vector3.ZERO
	requested_movement = Vector2.ZERO
	sprint_intent = false
	stamina = 1.0
	sprinting = false
	exhausted = false
	wall_contact = false
	agent_contact = false
	agent_contacts = 0
	contact_push = 0.0
	fallen = false
	recovery_left = 0.0
	recovery_total = 0.0
	stand_visual()


func plane_position() -> Vector2:
	return Vector2(global_position.x, global_position.z)


func current_speed() -> float:
	return Vector2(velocity.x, velocity.z).length()


func heading_yaw() -> float:
	return yaw


func set_heading_from(world_dir: Vector2) -> void:
	if world_dir.length_squared() > 1e-6:
		yaw = atan2(-world_dir.x, -world_dir.y)
		if body_mesh != null:
			body_mesh.rotation.y = yaw


func speed_limit() -> float:
	var base := walk_speed
	if exhausted:
		base *= EXHAUSTED_FACTOR
	elif sprinting:
		if ramp != null:
			base = minf(walk_speed * STAIR_SPRINT_MULT, MAX_SPRINT_SPEED)
		else:
			base = minf(walk_speed * SPRINT_MULT, MAX_SPRINT_SPEED)
	if ramp != null:
		base *= STAIR_SPEED
	return base


func nominal_limit() -> float:
	return NOMINAL_MPS * (STAIR_SPEED if ramp != null else 1.0)


func follow_ground() -> void:
	if ramp != null:
		floor_y = ramp.height_at(ramp.along(plane_position()))
	global_position.y = floor_y + HALF_HEIGHT


func update_stamina(delta: float) -> void:
	var spd := current_speed()
	if sprinting and spd > IDLE_SPEED_THRESHOLD and not fallen:
		stamina = maxf(stamina - STAMINA_DRAIN * delta, 0.0)
		if stamina <= 0.0:
			exhausted = true
			sprinting = false
	elif spd < IDLE_SPEED_THRESHOLD:
		stamina = minf(stamina + STAMINA_REGEN_IDLE * delta, 1.0)
	else:
		stamina = minf(stamina + STAMINA_REGEN_WALK * delta, 1.0)
	if exhausted and stamina >= EXHAUSTED_RECOVER:
		exhausted = false


func _physics_process(delta: float) -> void:
	if fallen:
		if collision_layer != 0:
			standing_layer = collision_layer
			standing_mask = collision_mask
			collision_layer = 0
			collision_mask = standing_mask & ~AGENT_LAYER_BITS
		recovery_left = maxf(recovery_left - delta, 0.0)
		if recovery_left <= 0.0:
			fallen = false
			recovery_left = 0.0
			recovery_total = 0.0
			collision_layer = standing_layer
			collision_mask = standing_mask
	if fallen:
		requested_movement = Vector2.ZERO
		sprint_intent = false
		sprinting = false
		velocity = Vector3.ZERO
		move_and_slide()
		update_contacts()
		follow_ground()
		update_stamina(delta)
		update_visual(delta)
		return
	var move := requested_movement.limit_length(1.0)
	var move_len := move.length()
	sprinting = sprint_intent and not exhausted and stamina > 0.0 and move_len > 0.1
	var target_vel := move * speed_limit()
	var cur_vel := Vector2(velocity.x, velocity.z)
	var braking := target_vel.length_squared() <= cur_vel.length_squared() or cur_vel.dot(target_vel) < 0.0
	var rate := DECEL if braking else ACCEL
	var next_vel := cur_vel.move_toward(target_vel, rate * delta)
	velocity = Vector3(next_vel.x, 0.0, next_vel.y)
	move_and_slide()
	update_contacts()
	follow_ground()
	update_stamina(delta)
	if move_len > 0.05:
		var target_yaw := atan2(-move.x, -move.y)
		yaw = lerp_angle(yaw, target_yaw, clampf(TURN_RATE * delta, 0.0, 1.0))
	update_visual(delta)


func update_contacts() -> void:
	wall_contact = false
	agent_contact = false
	agent_contacts = 0
	contact_push = 0.0
	var seen := {}
	for i in get_slide_collision_count():
		var hit := get_slide_collision(i)
		var body := hit.get_collider()
		if body is CharacterBody3D:
			if "fallen" in body and body.fallen:
				continue
			agent_contact = true
			var id := body.get_instance_id()
			if seen.has(id):
				continue
			seen[id] = true
			agent_contacts += 1
			var other := body as CharacterBody3D
			var rel := other.velocity - velocity
			contact_push += absf(rel.dot(hit.get_normal()))
		else:
			wall_contact = true
