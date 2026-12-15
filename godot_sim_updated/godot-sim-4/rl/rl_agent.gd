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
const THIGH_LEN = 0.41
const SHIN_LEN = 0.40
const ANKLE_HEIGHT = 0.045
const LEG_REACH = 0.805
const SOLE_BACK = 0.145
const SOLE_FRONT = 0.055
const WALK_DUTY = 0.62
const RUN_DUTY = 0.40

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
var ankle_l: Node3D
var ankle_r: Node3D

var anim_time := 0.0
var gait_phase := 0.0
var prev_anim_pos := Vector3.ZERO
var anim_pos_valid := false
var move_blend := 0.0
var run_blend := 0.0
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
	ankle_l = Node3D.new()
	ankle_l.position = Vector3(0.0, -SHIN_LEN, 0.0)
	knee_l.add_child(ankle_l)
	add_box(ankle_l, Vector3(0.095, 0.07, 0.20), Vector3(0.0, -0.01, -0.045), shoe_material)

	hip_r = Node3D.new()
	hip_r.position = Vector3(0.095, -0.05, 0.0)
	pelvis_pivot.add_child(hip_r)
	add_capsule(hip_r, 0.068, 0.42, Vector3(0.0, -0.20, 0.0), pants_material)
	knee_r = Node3D.new()
	knee_r.position = Vector3(0.0, -0.41, 0.0)
	hip_r.add_child(knee_r)
	add_capsule(knee_r, 0.052, 0.40, Vector3(0.0, -0.19, 0.0), pants_material)
	ankle_r = Node3D.new()
	ankle_r.position = Vector3(0.0, -SHIN_LEN, 0.0)
	knee_r.add_child(ankle_r)
	add_box(ankle_r, Vector3(0.095, 0.07, 0.20), Vector3(0.0, -0.01, -0.045), shoe_material)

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
	ankle_l.rotation = Vector3.ZERO
	ankle_r.rotation = Vector3.ZERO
	anim_pos_valid = false
	move_blend = 0.0
	run_blend = 0.0


func smooth_step(edge0: float, edge1: float, x: float) -> float:
	var t := clampf((x - edge0) / (edge1 - edge0), 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)


func foot_pitch(c: float, run_t: float) -> float:
	var heel := deg_to_rad(lerpf(14.0, -4.0, run_t))
	var toe := deg_to_rad(-38.0)
	var clear := deg_to_rad(lerpf(6.0, 16.0, run_t))
	if c < 0.12:
		return lerpf(heel, 0.0, smooth_step(0.0, 0.12, c))
	if c < 0.36:
		return 0.0
	if c < 0.62:
		return lerpf(0.0, toe, smooth_step(0.36, 0.62, c))
	if c < 0.80:
		return lerpf(toe, clear, smooth_step(0.62, 0.80, c))
	return lerpf(clear, heel, smooth_step(0.80, 1.0, c))


func sole_drop(pitch: float) -> float:
	var a := absf(pitch)
	var ext := SOLE_BACK if pitch < 0.0 else SOLE_FRONT
	return ext * sin(a) - ANKLE_HEIGHT * (1.0 - cos(a))


func solve_leg(hip: Node3D, knee: Node3D, ankle: Node3D, fwd: float, down: float, pitch: float) -> void:
	var d := sqrt(fwd * fwd + down * down)
	d = clampf(d, 0.2, THIGH_LEN + SHIN_LEN - 0.0005)
	var hip_line := atan2(fwd, down)
	var cos_a := clampf((THIGH_LEN * THIGH_LEN + d * d - SHIN_LEN * SHIN_LEN) / (2.0 * THIGH_LEN * d), -1.0, 1.0)
	var cos_k := clampf((THIGH_LEN * THIGH_LEN + SHIN_LEN * SHIN_LEN - d * d) / (2.0 * THIGH_LEN * SHIN_LEN), -1.0, 1.0)
	var hip_x := hip_line + acos(cos_a)
	var knee_x := acos(cos_k) - PI
	hip.rotation.x = hip_x
	knee.rotation.x = knee_x
	ankle.rotation.x = pitch - hip_x - knee_x


func pose_foot(hip: Node3D, knee: Node3D, ankle: Node3D, u: float, duty: float, half: float, lift: float, run_t: float, hip_y: float, flat: float) -> float:
	var fwd := 0.0
	var clear := 0.0
	var pitch := 0.0
	if u < duty:
		fwd = half * (1.0 - 2.0 * u / duty)
		pitch = foot_pitch(u / duty * 0.62, run_t)
	else:
		var s := (u - duty) / (1.0 - duty)
		fwd = -half + 2.0 * half * smooth_step(0.0, 1.0, s)
		clear = lift * pow(sin(PI * s), 0.85)
		pitch = foot_pitch(0.62 + s * 0.38, run_t)
	pitch *= 1.0 - flat
	var down := hip_y - ANKLE_HEIGHT - sole_drop(pitch) - clear
	down = minf(down, LEG_REACH - 0.002)
	var reach := sqrt(maxf(LEG_REACH * LEG_REACH - down * down, 0.0))
	fwd = clampf(fwd, -reach, reach)
	solve_leg(hip, knee, ankle, fwd, down, pitch)
	return fwd


func update_visual(delta: float) -> void:
	if body_mesh == null or rig_root == null:
		return
	body_mesh.rotation.y = yaw
	var pos := global_position
	var spd := current_speed()
	if anim_pos_valid and delta > 0.00001:
		var moved := Vector2(pos.x - prev_anim_pos.x, pos.z - prev_anim_pos.z).length() / delta
		if moved < 8.0:
			spd = moved
	prev_anim_pos = pos
	anim_pos_valid = true

	var blend := clampf(TURN_RATE * delta, 0.0, 1.0)
	fall_blend = lerpf(fall_blend, 1.0 if fallen else 0.0, blend)
	exhausted_blend = lerpf(exhausted_blend, 1.0 if exhausted else 0.0, clampf(5.0 * delta, 0.0, 1.0))
	var walk_ref := maxf(walk_speed, 0.5)
	move_blend = lerpf(move_blend, smooth_step(0.05, 0.45, spd), clampf(8.0 * delta, 0.0, 1.0))
	run_blend = lerpf(run_blend, smooth_step(walk_ref * 1.15, walk_ref * 1.65, spd), clampf(6.0 * delta, 0.0, 1.0))

	anim_time += delta
	var body_scale := body_mesh.scale.x
	var duty := lerpf(WALK_DUTY, RUN_DUTY, run_blend)
	var stride := (lerpf(0.62, 0.82, run_blend) + lerpf(0.36, 0.40, run_blend) * spd) * body_scale * lerpf(1.0, 1.12, exhausted_blend)
	var half := 0.5 * duty * stride
	var max_half := lerpf(0.36, 0.42, run_blend) * body_scale
	if half > max_half:
		half = max_half
		stride = 2.0 * half / duty
	gait_phase = fposmod(gait_phase + delta * (spd / maxf(stride, 0.2)) * TAU, TAU)
	if not is_visible_in_tree():
		return

	var move_t := move_blend
	var run_t := run_blend * move_blend
	var idle_t := 1.0 - move_t
	var active_t := 1.0 - fall_blend
	var u_l := gait_phase / TAU
	var u_r := fposmod(gait_phase + PI + limp_offset * (1.0 - run_t), TAU) / TAU

	var breathe := sin(anim_time * 2.2)
	var idle_sway := sin(anim_time * 1.35) * 0.035
	var dbl := cos(2.0 * gait_phase)
	var walk_bob := -lerpf(0.012, 0.026, clampf(spd / walk_ref, 0.0, 1.3)) * dbl
	var run_bob := -0.035 * dbl
	var bob := move_t * lerpf(walk_bob, run_bob, run_t) + idle_t * 0.004 * breathe
	var crouch := 0.05 * exhausted_blend + 0.10 * run_t + 0.012 * move_t
	var pelvis_y := 0.90 + bob - crouch - move_t * (1.0 - run_t) * 0.05
	pelvis_pivot.position.y = lerpf(0.90, pelvis_y, active_t)
	var hip_y := pelvis_y - 0.05

	var stance_l := 1.0 if u_l < duty else 0.0
	var stance_r := 1.0 if u_r < duty else 0.0
	pelvis_pivot.rotation.z = active_t * (move_t * (1.0 - run_t) * 0.03 * (stance_l - stance_r) + idle_t * idle_sway)
	pelvis_pivot.rotation.y = active_t * move_t * lerpf(0.07, 0.14, run_t) * sin(gait_phase)

	var lean := -(0.04 * move_t + 0.24 * run_t + 0.30 * exhausted_blend + 0.06 * sloppiness * move_t)
	torso_pivot.rotation.x = active_t * (lean + idle_t * 0.025 * breathe)
	torso_pivot.rotation.z = active_t * (move_t * 0.05 * sloppiness * cos(gait_phase) + idle_t * idle_sway * 0.7)
	torso_pivot.rotation.y = active_t * (-move_t * lerpf(0.09, 0.18, run_t) * sin(gait_phase))

	head_pivot.rotation.x = active_t * (-lean * 0.6 - 0.2 * exhausted_blend + idle_t * 0.03 * breathe)
	head_pivot.rotation.z = active_t * (move_t * 0.06 * sloppiness * sin(gait_phase))

	var lift := lerpf(0.055, 0.17, run_t) * lerpf(1.0, 0.7, exhausted_blend) * body_scale
	var flat := 1.0 - move_t
	var fwd_l := pose_foot(hip_l, knee_l, ankle_l, u_l, duty, half * move_t, lift * move_t, run_t, hip_y, flat)
	var fwd_r := pose_foot(hip_r, knee_r, ankle_r, u_r, duty, half * move_t, lift * move_t, run_t, hip_y, flat)
	hip_l.rotation.z = lerpf(0.0, -0.18, fall_blend)
	hip_r.rotation.z = lerpf(0.0, 0.22, fall_blend)
	if fall_blend > 0.001:
		hip_l.rotation.x = lerpf(hip_l.rotation.x, 0.18, fall_blend)
		hip_r.rotation.x = lerpf(hip_r.rotation.x, -0.12, fall_blend)
		knee_l.rotation.x = lerpf(knee_l.rotation.x, -0.25, fall_blend)
		knee_r.rotation.x = lerpf(knee_r.rotation.x, -0.35, fall_blend)
		ankle_l.rotation.x = lerpf(ankle_l.rotation.x, 0.0, fall_blend)
		ankle_r.rotation.x = lerpf(ankle_r.rotation.x, 0.0, fall_blend)

	var norm := maxf(half, 0.08)
	var swing_l := clampf(fwd_l / norm, -1.2, 1.2)
	var swing_r := clampf(fwd_r / norm, -1.2, 1.2)
	var arm_amp := lerpf(0.38, 0.62, run_t) * lerpf(1.0, 0.55, exhausted_blend)
	var asym_l := arm_asym
	var asym_r := 2.0 - arm_asym
	var flail := move_t * (0.06 + 0.10 * run_t) * sloppiness
	shoulder_l.rotation.x = lerpf(-swing_l * arm_amp * asym_l + 0.06 * run_t + idle_t * 0.03 * breathe, 0.65, fall_blend)
	shoulder_r.rotation.x = lerpf(-swing_r * arm_amp * asym_r + 0.06 * run_t - idle_t * 0.03 * breathe, 0.45, fall_blend)
	shoulder_l.rotation.z = lerpf(-0.07 - flail - 0.05 * run_t, -0.55, fall_blend)
	shoulder_r.rotation.z = lerpf(0.07 + flail + 0.05 * run_t, 0.48, fall_blend)
	shoulder_l.rotation.y = active_t * 0.25 * run_t
	shoulder_r.rotation.y = active_t * -0.25 * run_t

	var elbow_flex := move_t * lerpf(0.28, 1.35, run_t) + 0.12 * idle_t + 0.25 * exhausted_blend
	elbow_l.rotation.x = lerpf(elbow_flex + maxf(0.0, -swing_l) * lerpf(0.15, 0.3, run_t) * move_t, 0.35, fall_blend)
	elbow_r.rotation.x = lerpf(elbow_flex + maxf(0.0, -swing_r) * lerpf(0.15, 0.3, run_t) * move_t, 0.45, fall_blend)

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
