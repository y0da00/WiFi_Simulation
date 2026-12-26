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
const ADRENALINE_BASE = 0.08
const ADRENALINE_DECAY = 0.18
const ADRENALINE_RISE_RATE = 1.4
const ADRENALINE_SPEED_BOOST = 0.18
const ADRENALINE_STAIR_BOOST = 0.08
const ADRENALINE_WALK_BOOST = 0.08
const ADRENALINE_STAMINA_DRAIN_MULT = 0.35
const ADRENALINE_EXHAUSTED_EXTRA_SLOW = 0.08
const ACCEL = 2.6
const DECEL = 4.5
const MAX_STEER_RATE = 4.5
const TURN_SLOW_MIN = 0.55
const RECOVERY_MIN = 2.0
const RECOVERY_MAX = 5.0
const SLOW_RECOVERY_BIAS = 0.45
const SLOW_SCALE_MIN = 0.86
const SLOW_SCALE_MAX = 0.95
const SLOW_DARKEN_MIN = 0.18
const SLOW_DARKEN_MAX = 0.48
const KNOWLEDGE_COLORS = [Color(0.15, 0.95, 0.3), Color(1.0, 0.85, 0.1), Color(1.0, 0.25, 0.2)]
const MARKER_RADIUS = 0.11
const MARKER_LIFT = 0.18
const AGENT_LAYER_BITS = ((1 << 10) - 1) << 20
const PIN_RADIUS = 0.52
const KNOCK_DECAY = 5.5
const HAZARD_STRESS_DECAY = 0.3
const HAZARD_STRESS_DRIVE = 0.8
const PROFILES = {
	"child": {"speed": 0.85, "regen": 1.25, "standup": 0.75, "panic": 1.25, "scale": 0.80, "weight": 0.12},
	"adult": {"speed": 1.00, "regen": 1.00, "standup": 1.00, "panic": 1.00, "scale": 1.00, "weight": 0.56},
	"elderly": {"speed": 0.62, "regen": 0.65, "standup": 1.65, "panic": 1.15, "scale": 0.92, "weight": 0.16},
	"athletic": {"speed": 1.22, "regen": 1.35, "standup": 0.70, "panic": 0.80, "scale": 1.05, "weight": 0.16},
}

const HumanoidScript = preload("res://rl/agent_humanoid.gd")

var requested_movement := Vector2.ZERO
var smoothed_dir := Vector2.ZERO
var sprint_intent := false
var stamina := 1.0
var adrenaline := ADRENALINE_BASE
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
var pinned := false
var pinned_time := 0.0
var crush_incidents := 0
var fire_exposure := 0.0
var recovery_left := 0.0
var recovery_total := 0.0
var profile_name := "adult"
var gender := "female"
var stamina_regen_mult := 1.0
var standup_mult := 1.0
var panic_sens := 1.0
var profile_scale := 1.0
var standing_layer := 0
var standing_mask := 0
var floor_y := 0.0
var ramp = null
var base_color := Color.WHITE
var body_mesh: Node3D
var humanoid: Node3D
var body_material: StandardMaterial3D
var knowledge_material: StandardMaterial3D
var gait_phase := 0.0
var sloppiness := 0.3
var arm_asym := 1.15
var limp_offset := 0.12
var hazard_speed_mult := 1.0
var steer_bias := Vector2.ZERO
var force_sprint := false
var knock_velocity := Vector2.ZERO
var applied_knock := Vector2.ZERO
var hazard_stress := 0.0


func _ready() -> void:
	motion_mode = CharacterBody3D.MOTION_MODE_FLOATING
	collision_layer = 0
	var shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = RADIUS
	capsule.height = HALF_HEIGHT * 2.0 - 0.2
	shape.shape = capsule
	add_child(shape)


func add_visuals(color: Color) -> void:
	base_color = color
	body_mesh = Node3D.new()
	body_mesh.position = Vector3(0.0, -HALF_HEIGHT, 0.0)
	add_child(body_mesh)
	humanoid = HumanoidScript.new()
	body_mesh.add_child(humanoid)
	humanoid.build(color, stature())
	body_material = humanoid.body_material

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


func stature() -> float:
	return remap(arm_asym, 0.72, 1.38, 0.95, 1.04)


func set_tint(color: Color) -> void:
	if humanoid != null:
		humanoid.set_tint(color)


func set_knowledge_marker(level: int) -> void:
	if knowledge_material == null:
		return
	knowledge_material.albedo_color = KNOWLEDGE_COLORS[clampi(level, 0, KNOWLEDGE_COLORS.size() - 1)]


func sample_max_speed(rng: RandomNumberGenerator) -> void:
	var roll := rng.randf()
	var chosen := "adult"
	var acc := 0.0
	for pname in PROFILES:
		acc += float(PROFILES[pname]["weight"])
		if roll <= acc:
			chosen = pname
			break
	profile_name = chosen
	gender = "female" if rng.randf() < 0.5 else "male"
	var prof: Dictionary = PROFILES[chosen]
	stamina_regen_mult = float(prof["regen"])
	standup_mult = float(prof["standup"])
	panic_sens = float(prof["panic"])
	profile_scale = float(prof["scale"]) * (0.97 if gender == "female" else 1.02)
	var mps := rng.randf_range(NORMAL_MPS_MIN, NORMAL_MPS_MAX) * float(prof["speed"])
	slow = mps < 0.95 or rng.randf() < (SLOW_CHANCE * 0.5)
	if slow and chosen == "adult":
		mps *= rng.randf_range(SLOW_FACTOR_MIN, SLOW_FACTOR_MAX)
	walk_speed = clampf(mps, 0.55, 2.2)
	max_speed = walk_speed
	gait_phase = rng.randf_range(0.0, TAU)
	sloppiness = rng.randf_range(0.18, 0.55)
	arm_asym = rng.randf_range(0.72, 1.38)
	limp_offset = rng.randf_range(-0.24, 0.24)
	if humanoid != null:
		humanoid.set_stature(stature())
	apply_body_look()


func recovery_duration(rng: RandomNumberGenerator) -> float:
	var span := rng.randf()
	if slow:
		span = SLOW_RECOVERY_BIAS + (1.0 - SLOW_RECOVERY_BIAS) * span
	return clampf(lerpf(RECOVERY_MIN, RECOVERY_MAX, span) * standup_mult, 1.0, 9.0)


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
		body_mesh.scale = Vector3.ONE * profile_scale
		set_tint(base_color)
		return
	var depth := clampf(1.0 - walk_speed / NOMINAL_MPS, 0.0, 1.0)
	body_mesh.scale = Vector3.ONE * (profile_scale * lerpf(SLOW_SCALE_MAX, SLOW_SCALE_MIN, depth))
	set_tint(base_color.darkened(lerpf(SLOW_DARKEN_MIN, SLOW_DARKEN_MAX, depth)))


func stand_visual() -> void:
	if body_mesh == null or humanoid == null:
		return
	body_mesh.rotation.y = yaw
	humanoid.reset_pose()


func update_visual(delta: float) -> void:
	if body_mesh == null or humanoid == null:
		return
	body_mesh.rotation.y = yaw
	humanoid.animate(self, delta)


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
	smoothed_dir = Vector2.ZERO
	sprint_intent = false
	stamina = 1.0
	adrenaline = ADRENALINE_BASE
	sprinting = false
	exhausted = false
	wall_contact = false
	agent_contact = false
	agent_contacts = 0
	contact_push = 0.0
	fallen = false
	pinned = false
	pinned_time = 0.0
	crush_incidents = 0
	fire_exposure = 0.0
	recovery_left = 0.0
	recovery_total = 0.0
	clear_hazard_effects()
	stand_visual()


func clear_hazard_effects() -> void:
	hazard_speed_mult = 1.0
	steer_bias = Vector2.ZERO
	force_sprint = false
	knock_velocity = Vector2.ZERO
	applied_knock = Vector2.ZERO
	hazard_stress = 0.0


func hazard_spike(amount: float) -> void:
	var level := clampf(amount, 0.0, 1.0)
	hazard_stress = maxf(hazard_stress, level)
	adrenaline = maxf(adrenaline, clampf(level * panic_sens, ADRENALINE_BASE, 1.0))


func knock(impulse: Vector2) -> void:
	if impulse.is_finite():
		knock_velocity += impulse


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
		base *= EXHAUSTED_FACTOR * (1.0 - ADRENALINE_EXHAUSTED_EXTRA_SLOW * (1.0 - stamina))
	elif sprinting:
		var burst := 1.0 + ((ADRENALINE_STAIR_BOOST if ramp != null else ADRENALINE_SPEED_BOOST) * adrenaline if stamina > 0.15 else 0.0)
		if ramp != null:
			base = minf(walk_speed * STAIR_SPRINT_MULT * burst, MAX_SPRINT_SPEED)
		else:
			base = minf(walk_speed * SPRINT_MULT * burst, MAX_SPRINT_SPEED)
	elif stamina > 0.15:
		base *= 1.0 + ADRENALINE_WALK_BOOST * adrenaline
	if ramp != null:
		base *= STAIR_SPEED
	return base * clampf(hazard_speed_mult, 0.05, 1.0)


func nominal_limit() -> float:
	return NOMINAL_MPS * (STAIR_SPEED if ramp != null else 1.0)


func follow_ground() -> void:
	if ramp != null:
		floor_y = ramp.height_at(ramp.along(plane_position()))
	global_position.y = floor_y + HALF_HEIGHT


func update_adrenaline(delta: float, hazard: float, crowd_pressure: float, stalled: float, contagion: float, time_urgency := 0.0) -> void:
	if fallen:
		var fall_target := clampf(adrenaline + 0.35 * delta, ADRENALINE_BASE, 1.0)
		adrenaline = fall_target
		return
	var drive := (0.55 * clampf(hazard, 0.0, 1.0) + 0.45 * clampf(crowd_pressure, 0.0, 1.0) + 0.35 * clampf(stalled, 0.0, 1.0) + 0.40 * clampf(contagion, 0.0, 1.0) + 0.50 * clampf(time_urgency, 0.0, 1.0) + HAZARD_STRESS_DRIVE * hazard_stress) * panic_sens
	var target := clampf(ADRENALINE_BASE + drive, ADRENALINE_BASE, 1.0)
	var rate := ADRENALINE_RISE_RATE if target > adrenaline else ADRENALINE_DECAY
	adrenaline = clampf(adrenaline + (target - adrenaline) * minf(rate * delta, 1.0), 0.0, 1.0)


func update_stamina(delta: float) -> void:
	var spd := current_speed()
	if sprinting and spd > IDLE_SPEED_THRESHOLD and not fallen:
		var drain := STAMINA_DRAIN * (1.0 + ADRENALINE_STAMINA_DRAIN_MULT * adrenaline)
		stamina = maxf(stamina - drain * delta, 0.0)
		if stamina <= 0.0:
			exhausted = true
			sprinting = false
	elif spd < IDLE_SPEED_THRESHOLD:
		stamina = minf(stamina + STAMINA_REGEN_IDLE * stamina_regen_mult * delta, 1.0)
	else:
		stamina = minf(stamina + STAMINA_REGEN_WALK * stamina_regen_mult * delta, 1.0)
	if exhausted and stamina >= EXHAUSTED_RECOVER:
		exhausted = false


func _physics_process(delta: float) -> void:
	if hazard_stress > 0.0:
		hazard_stress = maxf(hazard_stress - HAZARD_STRESS_DECAY * delta, 0.0)
	if knock_velocity != Vector2.ZERO:
		knock_velocity = knock_velocity.move_toward(Vector2.ZERO, KNOCK_DECAY * delta)
	if fallen:
		if collision_layer != 0:
			standing_layer = collision_layer
			standing_mask = collision_mask
			collision_layer = 0
			collision_mask = standing_mask & ~AGENT_LAYER_BITS
		if pinned:
			pinned_time += delta
		else:
			recovery_left = maxf(recovery_left - delta, 0.0)
		if recovery_left <= 0.0:
			fallen = false
			pinned = false
			recovery_left = 0.0
			recovery_total = 0.0
			collision_layer = standing_layer
			collision_mask = standing_mask
	if fallen:
		requested_movement = Vector2.ZERO
		sprint_intent = false
		sprinting = false
		velocity = Vector3(knock_velocity.x, 0.0, knock_velocity.y)
		applied_knock = knock_velocity
		move_and_slide()
		update_contacts()
		follow_ground()
		update_stamina(delta)
		update_visual(delta)
		return
	var move := (requested_movement + steer_bias).limit_length(1.0)
	var move_len := move.length()
	var turn_scale := 1.0
	if move_len > 0.05:
		var want_dir := move / move_len
		if smoothed_dir.length_squared() < 0.01:
			smoothed_dir = want_dir
		else:
			var cur_ang := smoothed_dir.angle()
			var want_ang := want_dir.angle()
			var diff := wrapf(want_ang - cur_ang, -PI, PI)
			var max_turn := MAX_STEER_RATE * delta
			var next_ang := cur_ang + clampf(diff, -max_turn, max_turn)
			smoothed_dir = Vector2(cos(next_ang), sin(next_ang))
			var align := clampf(smoothed_dir.dot(want_dir), -1.0, 1.0)
			turn_scale = lerpf(TURN_SLOW_MIN, 1.0, 0.5 + 0.5 * align)
		move = smoothed_dir * move_len
	else:
		smoothed_dir = Vector2.ZERO
	sprinting = (sprint_intent or force_sprint) and not exhausted and stamina > 0.0 and move_len > 0.1
	var target_vel := move * (speed_limit() * turn_scale)
	var cur_vel := Vector2(velocity.x, velocity.z) - applied_knock
	var braking := target_vel.length_squared() <= cur_vel.length_squared() or cur_vel.dot(target_vel) < 0.0
	var rate := DECEL if braking else ACCEL
	var next_vel := cur_vel.move_toward(target_vel, rate * delta)
	velocity = Vector3(next_vel.x + knock_velocity.x, 0.0, next_vel.y + knock_velocity.y)
	applied_knock = knock_velocity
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
