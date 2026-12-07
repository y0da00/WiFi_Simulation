extends CharacterBody3D

const SPEED = 2.5
const HALF_HEIGHT = 0.9
const RADIUS = 0.25
const TURN_RATE = 10.0
const NOMINAL_MPS = 1.4
const NORMAL_MPS_MIN = 1.0
const NORMAL_MPS_MAX = 1.6
const SLOW_CHANCE = 0.15
const SLOW_FACTOR_MIN = 0.4
const SLOW_FACTOR_MAX = 0.8
const RECOVERY_MIN = 2.0
const RECOVERY_MAX = 5.0
const SLOW_RECOVERY_BIAS = 0.45
const SLOW_SCALE_MIN = 0.82
const SLOW_SCALE_MAX = 0.94
const SLOW_DARKEN_MIN = 0.18
const SLOW_DARKEN_MAX = 0.48
const FALL_PITCH = 1.5707963
const KNOWLEDGE_COLORS = [Color(0.15, 0.95, 0.3), Color(1.0, 0.85, 0.1), Color(1.0, 0.25, 0.2)]
const MARKER_RADIUS = 0.11
const MARKER_LIFT = 0.18
const STAIR_SPEED = 0.6

var requested_movement := Vector2.ZERO
var wall_contact := false
var agent_contact := false
var agent_contacts := 0
var contact_push := 0.0
var max_speed := SPEED
var slow := false
var fallen := false
var recovery_left := 0.0
var recovery_total := 0.0
var floor_y := 0.0
var ramp = null
var base_color := Color.WHITE
var body_mesh: Node3D
var body_material: StandardMaterial3D
var knowledge_material: StandardMaterial3D


func _ready() -> void:
	motion_mode = CharacterBody3D.MOTION_MODE_FLOATING
	collision_layer = 0
	var shape = CollisionShape3D.new()
	var capsule = CapsuleShape3D.new()
	capsule.radius = RADIUS
	capsule.height = HALF_HEIGHT * 2 - 0.2
	shape.shape = capsule
	add_child(shape)


func add_visuals(color: Color) -> void:
	base_color = color
	body_mesh = Node3D.new()
	add_child(body_mesh)
	body_material = StandardMaterial3D.new()
	body_material.albedo_color = color
	var body = MeshInstance3D.new()
	var capsule = CapsuleMesh.new()
	capsule.radius = RADIUS
	capsule.height = HALF_HEIGHT * 2 - 0.2
	capsule.material = body_material
	body.mesh = capsule
	body_mesh.add_child(body)
	var nose = MeshInstance3D.new()
	var box = BoxMesh.new()
	box.size = Vector3(0.12, 0.12, 0.25)
	var nose_mat = StandardMaterial3D.new()
	nose_mat.albedo_color = Color(0.1, 0.1, 0.1)
	box.material = nose_mat
	nose.mesh = box
	nose.position = Vector3(0, 0.45, -0.25)
	body_mesh.add_child(nose)
	var marker = MeshInstance3D.new()
	var dot = SphereMesh.new()
	dot.radius = MARKER_RADIUS
	dot.height = MARKER_RADIUS * 2.0
	dot.radial_segments = 8
	dot.rings = 4
	knowledge_material = StandardMaterial3D.new()
	knowledge_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	knowledge_material.albedo_color = KNOWLEDGE_COLORS[0]
	dot.material = knowledge_material
	marker.mesh = dot
	marker.position = Vector3(0, HALF_HEIGHT + MARKER_LIFT, 0)
	add_child(marker)


func set_knowledge_marker(level: int) -> void:
	if knowledge_material == null:
		return
	knowledge_material.albedo_color = KNOWLEDGE_COLORS[clamp(level, 0, KNOWLEDGE_COLORS.size() - 1)]


func sample_max_speed(rng: RandomNumberGenerator) -> void:
	var mps = rng.randf_range(NORMAL_MPS_MIN, NORMAL_MPS_MAX)
	slow = rng.randf() < SLOW_CHANCE
	if slow:
		mps *= rng.randf_range(SLOW_FACTOR_MIN, SLOW_FACTOR_MAX)
	max_speed = SPEED * mps / NOMINAL_MPS
	apply_body_look()


func recovery_duration(rng: RandomNumberGenerator) -> float:
	var span = rng.randf()
	if slow:
		span = SLOW_RECOVERY_BIAS + (1.0 - SLOW_RECOVERY_BIAS) * span
	return lerpf(RECOVERY_MIN, RECOVERY_MAX, span)


func fall(duration: float) -> void:
	if fallen:
		return
	fallen = true
	recovery_total = max(duration, 0.05)
	recovery_left = recovery_total
	requested_movement = Vector2.ZERO
	velocity = Vector3.ZERO


func recovery_fraction() -> float:
	if not fallen or recovery_total <= 0.0:
		return 0.0
	return clamp(recovery_left / recovery_total, 0.0, 1.0)


func apply_body_look() -> void:
	if body_mesh == null or body_material == null:
		return
	if not slow:
		body_mesh.scale = Vector3.ONE
		body_material.albedo_color = base_color
		return
	var depth = clamp(1.0 - max_speed / SPEED, 0.0, 1.0)
	body_mesh.scale = Vector3.ONE * lerpf(SLOW_SCALE_MAX, SLOW_SCALE_MIN, depth)
	body_material.albedo_color = base_color.darkened(lerpf(SLOW_DARKEN_MIN, SLOW_DARKEN_MAX, depth))


func stand_visual() -> void:
	if body_mesh == null:
		return
	body_mesh.rotation.x = 0.0
	body_mesh.position.y = 0.0


func update_visual(delta: float) -> void:
	if body_mesh == null:
		return
	var blend = clamp(TURN_RATE * delta, 0.0, 1.0)
	var pitch = FALL_PITCH if fallen else 0.0
	var drop = (HALF_HEIGHT - RADIUS) if fallen else 0.0
	body_mesh.rotation.x = lerp_angle(body_mesh.rotation.x, pitch, blend)
	body_mesh.position.y = lerpf(body_mesh.position.y, -drop, blend)


func place(position_on_floor: Vector2, y: float, layer: int, mask: int) -> void:
	floor_y = y
	collision_layer = layer
	collision_mask = mask
	ramp = null
	global_position = Vector3(position_on_floor.x, y + HALF_HEIGHT, position_on_floor.y)
	velocity = Vector3.ZERO
	requested_movement = Vector2.ZERO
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


func speed_limit() -> float:
	return max_speed * (STAIR_SPEED if ramp != null else 1.0)


func nominal_limit() -> float:
	return SPEED * (STAIR_SPEED if ramp != null else 1.0)


func follow_ground() -> void:
	if ramp != null:
		floor_y = ramp.height_at(ramp.along(plane_position()))
	global_position.y = floor_y + HALF_HEIGHT


func _physics_process(delta: float) -> void:
	if fallen:
		recovery_left = max(recovery_left - delta, 0.0)
		if recovery_left <= 0.0:
			fallen = false
			recovery_left = 0.0
			recovery_total = 0.0
	if fallen:
		requested_movement = Vector2.ZERO
		velocity = Vector3.ZERO
		move_and_slide()
		update_contacts()
		follow_ground()
		update_visual(delta)
		return
	var move = requested_movement.limit_length(1.0)
	velocity = Vector3(move.x, 0.0, move.y) * speed_limit()
	move_and_slide()
	update_contacts()
	follow_ground()
	if body_mesh and move.length() > 0.05:
		var target = atan2(-move.x, -move.y)
		body_mesh.rotation.y = lerp_angle(body_mesh.rotation.y, target, clamp(TURN_RATE * delta, 0.0, 1.0))
	update_visual(delta)


func update_contacts() -> void:
	wall_contact = false
	agent_contact = false
	agent_contacts = 0
	contact_push = 0.0
	var seen := {}
	for i in get_slide_collision_count():
		var hit = get_slide_collision(i)
		var body = hit.get_collider()
		if body is CharacterBody3D:
			agent_contact = true
			var id = body.get_instance_id()
			if seen.has(id):
				continue
			seen[id] = true
			agent_contacts += 1
			var other := body as CharacterBody3D
			var rel = other.velocity - velocity
			contact_push += abs(rel.dot(hit.get_normal()))
		else:
			wall_contact = true
