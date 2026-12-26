extends CharacterBody3D

signal died(enemy)

const Humanoid = preload("../rl/agent_humanoid.gd")
const ReNav = preload("re_nav.gd")
const ReAudio = preload("re_audio.gd")

enum {PATROL, ALERT, CHASE, ATTACK, DEAD}
const STATE_NAMES = ["PATROL", "ALERT", "CHASE", "ATTACK", "DEAD"]
const TYPES = {
	"walker": {"hp": 90, "speed": 1.7, "damage": 14, "tint": Color(0.56, 0.66, 0.5), "cloth": Color(0.24, 0.27, 0.22),
		"stature": 1.0, "bulk": 1.0, "sight": 13.0, "eye": Color(1.0, 0.12, 0.05), "windup": 0.55, "cooldown": 1.4,
		"reach": 1.55, "hunch": true, "label": "WALKER", "groan": "groan"},
	"runner": {"hp": 65, "speed": 3.3, "damage": 10, "tint": Color(0.74, 0.46, 0.45), "cloth": Color(0.38, 0.1, 0.1),
		"stature": 1.0, "bulk": 0.84, "sight": 16.0, "eye": Color(1.0, 0.42, 0.04), "windup": 0.35, "cooldown": 1.0,
		"reach": 1.5, "hunch": false, "label": "RUNNER", "groan": "shriek"},
	"brute": {"hp": 220, "speed": 1.35, "damage": 26, "tint": Color(0.3, 0.19, 0.34), "cloth": Color(0.12, 0.08, 0.13),
		"stature": 1.25, "bulk": 1.25, "sight": 12.0, "eye": Color(1.0, 0.3, 0.0), "windup": 0.75, "cooldown": 1.8,
		"reach": 1.9, "hunch": true, "label": "BRUTE", "groan": "brute"},
}
const HEAD_HEIGHT = 1.65
const HEAD_RADIUS = 0.16
const HEAD_BONE_LIFT = 0.08
const BODY_LOW = 0.15
const BODY_HIGH = 1.26
const BODY_RADIUS = 0.27
const RADIUS = 0.2
const HIT_LAYER = 2
const ALERT_TIME = 0.6
const LOSE_TIME = 10.0
const FLASH_TIME = 0.14
const BAR_TIME = 4.0
const REPATH = 0.2

static var use_humanoid := true

var kind := "walker"
var cfg := {}
var game
var rn
var body
var hp := 90.0
var max_hp := 90.0
var state := PATROL
var state_t := 0.0
var yaw := 0.0
var ramp = null
var exhausted := false
var contact_push := 0.0
var agent_contact := false
var fallen := false
var recovery_total := 0.0
var recovery_left := 0.0
var move_speed := 0.0
var scale_f := 1.0
var bulk := 1.0
var visual: Node3D
var humanoid
var skeleton: Skeleton3D
var head_bone := -1
var rig := {}
var materials := []
var eyes: Node3D
var eye_mat: StandardMaterial3D
var head_area: Area3D
var body_area: Area3D
var head_shape: CollisionShape3D
var body_shape: CollisionShape3D
var bar_root: Node3D
var bar_fill: MeshInstance3D
var flash_t := 0.0
var bar_t := 0.0
var knock := Vector2.ZERO
var stagger := 0.0
var attack_cd := 0.0
var windup := 0.0
var recover := 0.0
var struck := false
var strike_hit := false
var patrol_target := Vector2.INF
var patrol_wait := 0.0
var stuck_t := 0.0
var last_seen_t := 99.0
var last_known := Vector3.ZERO
var stair_goal = null
var stair_up := true
var repath_t := 0.0
var cached := {}
var groan_t := 0.0
var dead_t := 0.0
var walk_phase := 0.0
var lean := 0.0
var ai_enabled := true
var last_damage := 0.0
var last_headshot := false
var hits_taken := 0
var audio: AudioStreamPlayer3D
var rng := RandomNumberGenerator.new()
var fall_dir := 1.0
var awake := true


func setup(owner_game, type_name: String, fi: int, p: Vector2, facing: float) -> void:
	game = owner_game
	rn = game.rn
	kind = type_name if TYPES.has(type_name) else "walker"
	cfg = TYPES[kind]
	rng.randomize()
	max_hp = float(cfg.hp)
	hp = max_hp
	scale_f = float(cfg.stature)
	bulk = float(cfg.bulk)
	exhausted = bool(cfg.hunch)
	collision_layer = 0
	collision_mask = 0
	body = ReNav.Body.new()
	body.radius = RADIUS * bulk
	rn.place(body, fi, p)
	yaw = facing
	name = "%s_%d" % [kind.capitalize(), get_instance_id() % 100000]
	build_visual()
	build_hitboxes()
	build_bar()
	audio = AudioStreamPlayer3D.new()
	audio.unit_size = 4.0
	audio.max_distance = 30.0
	audio.volume_db = -2.0
	add_child(audio)
	groan_t = rng.randf_range(2.0, 7.0)
	sync_transform(0.0)


func alive() -> bool:
	return state != DEAD


func current_speed() -> float:
	return move_speed


func feet() -> Vector3:
	return Vector3(body.pos.x, rn.ground_y(body), body.pos.y)


func chest() -> Vector3:
	return feet() + Vector3(0, 1.2 * scale_f, 0)


func make_mat(color: Color, rough := 0.85) -> StandardMaterial3D:
	var m = StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	m.emission_enabled = true
	m.emission = Color(0, 0, 0)
	m.emission_energy_multiplier = 0.0
	return m


func build_visual() -> void:
	visual = Node3D.new()
	visual.name = "Visual"
	add_child(visual)
	var scene = null
	if use_humanoid and ResourceLoader.exists(Humanoid.MODEL_PATH):
		scene = load(Humanoid.MODEL_PATH)
	if scene is PackedScene:
		humanoid = Humanoid.new()
		visual.add_child(humanoid)
		humanoid.build(cfg.tint, scale_f)
		skeleton = humanoid.skeleton
		head_bone = skeleton.find_bone("Head") if skeleton != null else -1
		for m in [humanoid.body_material, humanoid.joint_material]:
			m.roughness = 0.92
			m.emission_enabled = true
			m.emission = Color(0, 0, 0)
			materials.append(m)
		humanoid.joint_material.albedo_color = cfg.cloth
		humanoid.reset_pose()
	else:
		build_fallback()
	visual.scale = Vector3(bulk, 1.0, bulk)
	eyes = Node3D.new()
	eyes.name = "Eyes"
	add_child(eyes)
	eye_mat = StandardMaterial3D.new()
	eye_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	eye_mat.albedo_color = cfg.eye
	eye_mat.emission_enabled = true
	eye_mat.emission = cfg.eye
	eye_mat.emission_energy_multiplier = 6.0
	var ball = SphereMesh.new()
	ball.radius = 0.019 * scale_f
	ball.height = 0.038 * scale_f
	ball.radial_segments = 8
	ball.rings = 4
	for side in [-1.0, 1.0]:
		var e = MeshInstance3D.new()
		e.mesh = ball
		e.material_override = eye_mat
		e.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		e.position = Vector3(0.034 * side * scale_f, 0.0, 0.0)
		eyes.add_child(e)


func limb(parent: Node3D, radius: float, length: float, mat: Material, pivot: Vector3) -> Node3D:
	var joint = Node3D.new()
	joint.position = pivot
	parent.add_child(joint)
	var cap = CapsuleMesh.new()
	cap.radius = radius
	cap.height = length
	cap.radial_segments = 10
	cap.rings = 2
	var m = MeshInstance3D.new()
	m.mesh = cap
	m.material_override = mat
	m.position = Vector3(0, -length * 0.5, 0)
	joint.add_child(m)
	return joint


func build_fallback() -> void:
	var holder = Node3D.new()
	holder.name = "ProceduralBody"
	holder.scale = Vector3.ONE * scale_f
	visual.add_child(holder)
	var skin = make_mat(cfg.tint)
	var cloth = make_mat(cfg.cloth)
	materials = [skin, cloth]
	var torso = MeshInstance3D.new()
	var tm = CapsuleMesh.new()
	tm.radius = 0.2
	tm.height = 0.72
	torso.mesh = tm
	torso.material_override = cloth
	torso.position = Vector3(0, 1.17, 0)
	torso.rotation.x = -0.18 if cfg.hunch else -0.05
	holder.add_child(torso)
	var head = MeshInstance3D.new()
	var hm = SphereMesh.new()
	hm.radius = 0.12
	hm.height = 0.25
	head.mesh = hm
	head.material_override = skin
	head.position = Vector3(0, HEAD_HEIGHT, -0.05)
	holder.add_child(head)
	rig["head"] = head
	rig["arm_l"] = limb(holder, 0.055, 0.62, skin, Vector3(-0.25, 1.42, 0))
	rig["arm_r"] = limb(holder, 0.055, 0.62, skin, Vector3(0.25, 1.42, 0))
	rig["leg_l"] = limb(holder, 0.075, 0.86, cloth, Vector3(-0.1, 0.9, 0))
	rig["leg_r"] = limb(holder, 0.075, 0.86, cloth, Vector3(0.1, 0.9, 0))


func build_hitboxes() -> void:
	head_area = Area3D.new()
	head_area.name = "HeadHitbox"
	head_area.collision_layer = HIT_LAYER
	head_area.collision_mask = 0
	head_area.monitoring = false
	head_area.set_meta("enemy", self)
	head_area.set_meta("part", "head")
	head_shape = CollisionShape3D.new()
	var sphere = SphereShape3D.new()
	sphere.radius = HEAD_RADIUS * scale_f
	head_shape.shape = sphere
	head_area.add_child(head_shape)
	add_child(head_area)
	body_area = Area3D.new()
	body_area.name = "BodyHitbox"
	body_area.collision_layer = HIT_LAYER
	body_area.collision_mask = 0
	body_area.monitoring = false
	body_area.set_meta("enemy", self)
	body_area.set_meta("part", "body")
	body_shape = CollisionShape3D.new()
	var cap = CapsuleShape3D.new()
	cap.radius = BODY_RADIUS * bulk
	cap.height = (BODY_HIGH - BODY_LOW) * scale_f + 2.0 * cap.radius
	body_shape.shape = cap
	body_shape.position = Vector3(0, (BODY_LOW + BODY_HIGH) * 0.5 * scale_f, 0)
	body_area.add_child(body_shape)
	add_child(body_area)


func build_bar() -> void:
	bar_root = Node3D.new()
	bar_root.name = "HealthBar"
	bar_root.visible = false
	add_child(bar_root)
	var bg_mat = StandardMaterial3D.new()
	bg_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bg_mat.albedo_color = Color(0.05, 0.02, 0.02, 0.85)
	bg_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	bg_mat.no_depth_test = true
	var fg_mat = StandardMaterial3D.new()
	fg_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fg_mat.albedo_color = Color(0.85, 0.08, 0.05)
	fg_mat.no_depth_test = true
	fg_mat.render_priority = 2
	var bg = MeshInstance3D.new()
	var q = QuadMesh.new()
	q.size = Vector2(0.66, 0.085)
	bg.mesh = q
	bg.material_override = bg_mat
	bg.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	bar_root.add_child(bg)
	bar_fill = MeshInstance3D.new()
	var fq = QuadMesh.new()
	fq.size = Vector2(0.62, 0.05)
	bar_fill.mesh = fq
	bar_fill.material_override = fg_mat
	bar_fill.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	bar_fill.position = Vector3(0, 0, 0.002)
	bar_root.add_child(bar_fill)


func head_center() -> Vector3:
	if skeleton != null and head_bone >= 0 and skeleton.is_inside_tree():
		var p = skeleton.global_transform * skeleton.get_bone_global_pose(head_bone).origin
		return p + Vector3(0, HEAD_BONE_LIFT * scale_f, 0)
	if rig.has("head") and rig.head.is_inside_tree():
		return rig.head.global_position
	return feet() + Vector3(0, HEAD_HEIGHT * scale_f, 0)


func body_segment() -> Array:
	var f = feet()
	return [f + Vector3(0, BODY_LOW * scale_f, 0), f + Vector3(0, BODY_HIGH * scale_f, 0)]


static func ray_sphere(origin: Vector3, dir: Vector3, c: Vector3, r: float) -> float:
	var oc = origin - c
	var b = oc.dot(dir)
	var cc = oc.dot(oc) - r * r
	var disc = b * b - cc
	if disc < 0.0:
		return INF
	var root = sqrt(disc)
	var t = -b - root
	if t < 0.0:
		t = -b + root
	return t if t >= 0.0 else INF


static func ray_capsule(origin: Vector3, dir: Vector3, a: Vector3, b: Vector3, r: float) -> float:
	var v = b - a
	var w0 = origin - a
	var aa = dir.dot(dir)
	var bb = dir.dot(v)
	var cc = v.dot(v)
	var dd = dir.dot(w0)
	var ee = v.dot(w0)
	var denom = aa * cc - bb * bb
	var seg = 0.0
	if denom > 0.000001:
		seg = clampf((aa * ee - bb * dd) / denom, 0.0, 1.0)
	else:
		seg = clampf(ee / maxf(cc, 0.000001), 0.0, 1.0)
	var q = a + v * seg
	var s = maxf((q - origin).dot(dir) / aa, 0.0)
	var closest = origin + dir * s
	var dist = closest.distance_to(q)
	if dist > r:
		return INF
	var t = s - sqrt(r * r - dist * dist)
	return maxf(t, 0.0)


func ray_test(origin: Vector3, dir: Vector3, max_t: float) -> Dictionary:
	if not alive():
		return {}
	var th = ray_sphere(origin, dir, head_center(), HEAD_RADIUS * scale_f)
	var seg = body_segment()
	var tb = ray_capsule(origin, dir, seg[0], seg[1], BODY_RADIUS * bulk)
	var t = minf(th, tb)
	if t >= max_t or t == INF:
		return {}
	return {"t": t, "head": th <= tb}


func take_hit(damage: float, headshot: bool, dir: Vector3) -> bool:
	if not alive():
		return false
	hp = maxf(hp - damage, 0.0)
	last_damage = damage
	last_headshot = headshot
	hits_taken += 1
	flash_t = FLASH_TIME
	bar_t = BAR_TIME
	var push = Vector2(dir.x, dir.z)
	if push.length() > 0.001:
		knock += push.normalized() * (1.6 if headshot else 0.9) / bulk
	stagger = 0.35 if headshot else 0.18
	if hp <= 0.0:
		die(dir)
		return true
	if state == PATROL or state == ALERT:
		become_chase()
	last_seen_t = 0.0
	if game != null and game.player != null:
		last_known = game.player.feet()
	return false


func die(dir: Vector3) -> void:
	state = DEAD
	state_t = 0.0
	dead_t = 0.0
	fallen = true
	recovery_total = 0.0
	recovery_left = 0.0
	move_speed = 0.0
	knock = Vector2.ZERO
	var local = visual.global_basis.inverse() * dir if visual != null else dir
	fall_dir = 1.0 if local.z > 0.0 else -1.0
	head_area.collision_layer = 0
	body_area.collision_layer = 0
	head_shape.disabled = true
	body_shape.disabled = true
	eyes.visible = false
	bar_root.visible = false
	play("kill", 0.0)
	died.emit(self)


func play(kind_name: String, volume := 0.0) -> void:
	if audio == null or not audio.is_inside_tree():
		return
	audio.stream = ReAudio.stream(kind_name)
	audio.volume_db = volume
	audio.pitch_scale = rng.randf_range(0.85, 1.12)
	audio.play()


func hear_noise(origin: Vector3, radius: float) -> void:
	if not alive() or not ai_enabled:
		return
	var f = feet()
	if f.distance_to(origin) > radius or absf(f.y - origin.y) > 3.4:
		return
	last_known = origin
	last_seen_t = 0.0
	if state == PATROL:
		become_alert()


func become_alert() -> void:
	state = ALERT
	state_t = 0.0
	patrol_target = Vector2.INF
	play(cfg.groan, 0.0)


func become_chase() -> void:
	state = CHASE
	state_t = 0.0
	patrol_target = Vector2.INF


func tick(delta: float) -> void:
	if state == DEAD:
		tick_dead(delta)
		return
	flash_t = maxf(flash_t - delta, 0.0)
	bar_t = maxf(bar_t - delta, 0.0)
	attack_cd = maxf(attack_cd - delta, 0.0)
	stagger = maxf(stagger - delta, 0.0)
	repath_t -= delta
	state_t += delta
	var wish = Vector2.ZERO
	var speed = 0.0
	if ai_enabled and game != null and game.player != null:
		perceive(delta)
		match state:
			PATROL:
				var r = patrol(delta)
				wish = r[0]
				speed = r[1]
			ALERT:
				face_toward(Vector2(last_known.x, last_known.z), delta, 6.0)
				if state_t >= ALERT_TIME:
					become_chase()
			CHASE:
				var r = chase(delta)
				wish = r[0]
				speed = r[1]
			ATTACK:
				var r = attack(delta)
				wish = r[0]
				speed = r[1]
		groan_t -= delta
		if groan_t <= 0.0:
			groan_t = rng.randf_range(4.0, 9.0) if state != PATROL else rng.randf_range(8.0, 16.0)
			play(cfg.groan, -4.0 if state == PATROL else 0.0)
	if stagger > 0.0:
		speed *= 0.25
	var step = Vector2.ZERO
	if wish.length() > 0.001 and speed > 0.0:
		step = wish.normalized() * speed * delta
		if state != ATTACK:
			face_toward(body.pos + wish, delta, 7.0)
	step += separation() * delta
	if knock.length() > 0.001:
		step += knock * delta
		knock = knock.lerp(Vector2.ZERO, 1.0 - exp(-7.0 * delta))
	var intended = step.length()
	var moved = rn.move(body, step) if intended > 0.00001 else Vector2.ZERO
	if delta > 0.0:
		move_speed = lerpf(move_speed, moved.length() / delta, 1.0 - exp(-10.0 * delta))
	if intended > 0.02 * delta and moved.length() < intended * 0.15:
		stuck_t += delta
	else:
		stuck_t = maxf(stuck_t - delta * 2.0, 0.0)
	if stair_goal != null and body.stair == null and body.floor_index != (stair_goal.lo if stair_up else stair_goal.hi):
		stair_goal = null
	ramp = body.stair
	sync_transform(delta)


func perceive(delta: float) -> void:
	var player = game.player
	if not player.alive:
		if state == CHASE or state == ALERT:
			state = PATROL
		return
	var to_p = player.feet() - feet()
	var dist = to_p.length()
	var sensed = false
	if absf(to_p.y) < 1.8 and dist < float(cfg.sight):
		var facing = Vector2(-sin(yaw), -cos(yaw))
		var flat = Vector2(to_p.x, to_p.z)
		var in_fov = flat.length() < 0.01 or facing.dot(flat.normalized()) > 0.35
		if player.body.floor_index == body.floor_index and body.stair == null and player.body.stair == null:
			if (in_fov or dist < 3.0 or (player.flashlight_on and dist < float(cfg.sight) * 0.45)) and rn.sight_clear(body.floor_index, body.pos, player.body.pos):
				sensed = true
		elif dist < 4.5:
			sensed = true
	if not sensed and absf(to_p.y) < 1.8:
		if player.sprinting and dist < 8.0:
			sensed = true
		elif player.velocity.length() > 1.0 and dist < 3.2:
			sensed = true
	if sensed:
		last_seen_t = 0.0
		last_known = player.feet()
		if state == PATROL:
			become_alert()
	else:
		last_seen_t += delta
		if state == CHASE and last_seen_t > LOSE_TIME and dist > 18.0:
			state = PATROL
			patrol_wait = rng.randf_range(1.0, 2.5)


func face_toward(p: Vector2, delta: float, rate: float) -> void:
	var d = p - body.pos
	if d.length() < 0.01:
		return
	var target = atan2(-d.x, -d.y)
	yaw = lerp_angle(yaw, target, 1.0 - exp(-rate * delta))


func patrol(delta: float) -> Array:
	if patrol_wait > 0.0:
		patrol_wait -= delta
		return [Vector2.ZERO, 0.0]
	if patrol_target == Vector2.INF or body.pos.distance_to(patrol_target) < 0.45 or stuck_t > 1.2:
		if patrol_target != Vector2.INF and stuck_t <= 1.2:
			patrol_wait = rng.randf_range(1.0, 3.5)
		stuck_t = 0.0
		patrol_target = pick_patrol()
		if patrol_target == Vector2.INF:
			patrol_wait = rng.randf_range(1.0, 2.0)
			return [Vector2.ZERO, 0.0]
	return [patrol_target - body.pos, float(cfg.speed) * 0.42]


func pick_patrol() -> Vector2:
	if body.stair != null:
		var s = body.stair
		return s.point(-1.0, 0.0) if s.along(body.pos) < s.run * 0.5 else s.point(s.run + 1.0, 0.0)
	var f = rn.nav.floors[body.floor_index]
	for i in 14:
		var ang = rng.randf_range(0.0, TAU)
		var p = body.pos + Vector2(cos(ang), sin(ang)) * rng.randf_range(1.8, 7.0)
		if rn.can_stand(body.floor_index, p, body.radius) and rn.nav.line_clear(f, body.pos, p):
			return p
	return Vector2.INF


func chase(delta: float) -> Array:
	var player = game.player
	var speed = float(cfg.speed)
	var pp: Vector2 = player.body.pos
	var to_p = player.chest() - chest()
	var dist3 = to_p.length()
	if dist3 < float(cfg.reach) * 0.85 and absf(to_p.y) < 1.3 and attack_cd <= 0.0 and player.alive:
		state = ATTACK
		state_t = 0.0
		windup = float(cfg.windup)
		recover = 0.0
		struck = false
		strike_hit = false
		return [Vector2.ZERO, 0.0]
	var flat = pp.distance_to(body.pos)
	var same_level = player.body.floor_index == body.floor_index and body.stair == null and player.body.stair == null
	if dist3 < 1.0:
		return [Vector2.ZERO, 0.0]
	if (same_level and flat < 16.0 and rn.sight_clear(body.floor_index, body.pos, pp)) or (dist3 < 2.6 and absf(to_p.y) < 1.2):
		stair_goal = null
		return [pp - body.pos, speed]
	if body.stair != null:
		var s = body.stair
		var up = stair_up if stair_goal == s else field_prefers_up(s)
		return [stair_carrot(s, up) - body.pos, speed * 0.85]
	if stair_goal != null:
		var s = stair_goal
		var entry = rn.nav.center(rn.stair_lo[s.index] if stair_up else rn.stair_hi[s.index])
		if body.pos.distance_to(entry) > 3.5:
			stair_goal = null
		else:
			return [stair_carrot(s, stair_up) - body.pos, speed * 0.9]
	if repath_t <= 0.0 or cached.is_empty():
		repath_t = REPATH
		cached = rn.field_waypoint(body.floor_index, body.pos, 8)
	if cached.is_empty():
		var lk = Vector2(last_known.x, last_known.z)
		if body.pos.distance_to(lk) < 0.6:
			return [Vector2.ZERO, 0.0]
		return [lk - body.pos, speed * 0.7]
	if cached.stair != null and cached.end_point != Vector2.INF and body.pos.distance_to(cached.end_point) < 1.1:
		stair_goal = cached.stair
		stair_up = body.floor_index == stair_goal.lo
		cached = {}
		return [stair_carrot(stair_goal, stair_up) - body.pos, speed * 0.9]
	var target: Vector2 = cached.point
	if body.pos.distance_to(target) < 0.12:
		repath_t = 0.0
	return [target - body.pos, speed]


func field_prefers_up(s) -> bool:
	var lo_cell = rn.stair_lo[s.index]
	var hi_cell = rn.stair_hi[s.index]
	var lo_v = rn.field[s.lo][lo_cell] if lo_cell >= 0 else ReNav.UNREACHED
	var hi_v = rn.field[s.hi][hi_cell] if hi_cell >= 0 else ReNav.UNREACHED
	return hi_v < lo_v


func stair_carrot(s, up: bool) -> Vector2:
	var x = s.along(body.pos)
	if up:
		return s.point(clampf(x + 1.0, -0.3, s.run + 1.2), 0.0)
	return s.point(clampf(x - 1.0, -1.2, s.run + 0.3), 0.0)


func attack(delta: float) -> Array:
	var player = game.player
	var pp: Vector2 = player.body.pos
	face_toward(pp, delta, 10.0)
	if not struck:
		windup -= delta
		var k = 1.0 - clampf(windup / float(cfg.windup), 0.0, 1.0)
		lean = lerpf(0.0, 0.28, k)
		if windup <= 0.0:
			struck = true
			recover = 0.45
			lean = -0.45
			var to_p = player.chest() - chest()
			if to_p.length() <= float(cfg.reach) and absf(to_p.y) < 1.3 and player.alive:
				strike_hit = true
				game.enemy_strike(self, float(cfg.damage))
		var gap = pp.distance_to(body.pos)
		return [pp - body.pos, float(cfg.speed) * 0.55 if gap > 0.9 else 0.0]
	recover -= delta
	lean = lerpf(lean, 0.0, 1.0 - exp(-8.0 * delta))
	if recover <= 0.0:
		attack_cd = float(cfg.cooldown)
		state = CHASE
		state_t = 0.0
	return [Vector2.ZERO, 0.0]


func separation() -> Vector2:
	var push = Vector2.ZERO
	if game == null:
		return push
	for e in game.enemies:
		if e == self or not is_instance_valid(e) or not e.alive() or e.body.floor_index != body.floor_index:
			continue
		var d = body.pos - e.body.pos
		var reach = (body.radius + e.body.radius) * 1.6
		var l = d.length()
		if l < reach and l > 0.001:
			push += d / l * (reach - l) * 4.0
	return push


func tick_dead(delta: float) -> void:
	dead_t += delta
	if dead_t > 3.0:
		return
	if humanoid != null:
		visual.rotation = Vector3(0, yaw, 0)
		if awake:
			humanoid.animate(self, delta)
	else:
		var k = clampf(dead_t / 0.7, 0.0, 1.0)
		var ease_k = k * k * (3.0 - 2.0 * k)
		visual.rotation = Vector3(fall_dir * PI * 0.48 * ease_k, yaw, 0)
		visual.position.y = -0.05 * ease_k
	set_flash(0.0)


func set_flash(k: float) -> void:
	for m in materials:
		m.emission = Color(1.0, 0.18, 0.1)
		m.emission_energy_multiplier = 2.2 * k


func sync_transform(delta: float) -> void:
	global_position = feet()
	if visual != null:
		visual.rotation = Vector3(lean if state == ATTACK or absf(lean) > 0.01 else 0.0, yaw, 0.0)
		if state != ATTACK:
			lean = lerpf(lean, 0.0, 1.0 - exp(-8.0 * maxf(delta, 0.0)))
	set_flash(clampf(flash_t / FLASH_TIME, 0.0, 1.0))
	if humanoid != null:
		if awake and delta > 0.0:
			humanoid.animate(self, delta)
	else:
		animate_fallback(delta)
	var hc = head_center()
	head_area.global_position = hc
	body_area.global_position = feet()
	var fwd = Vector3(-sin(yaw), 0, -cos(yaw))
	eyes.global_position = hc + fwd * 0.1 * scale_f + Vector3(0, 0.012 * scale_f, 0)
	eyes.global_rotation = Vector3(0, yaw, 0)
	var flicker = 5.0 + 1.5 * sin(Time.get_ticks_msec() * 0.004 + get_instance_id())
	eye_mat.emission_energy_multiplier = flicker * (1.6 if state == CHASE or state == ATTACK else 1.0)
	bar_root.visible = bar_t > 0.0 and alive()
	if bar_root.visible:
		bar_root.global_position = feet() + Vector3(0, 2.05 * scale_f, 0)
		var frac = clampf(hp / max_hp, 0.0, 1.0)
		bar_fill.scale = Vector3(maxf(frac, 0.001), 1, 1)
		bar_fill.position = Vector3(-0.31 * (1.0 - frac), 0, 0.002)
		if game != null and game.player != null and game.player.camera != null and game.player.camera.is_inside_tree():
			bar_root.global_basis = game.player.camera.global_basis


func animate_fallback(delta: float) -> void:
	if rig.is_empty():
		return
	var spd = clampf(move_speed / 2.0, 0.0, 1.6)
	walk_phase += delta * (2.0 + move_speed * 2.6)
	var swing = sin(walk_phase) * 0.55 * spd
	rig.leg_l.rotation.x = swing
	rig.leg_r.rotation.x = -swing
	var reach = -1.35 if state == CHASE or state == ATTACK else -1.0
	if state == ATTACK and struck:
		reach = -1.7
	rig.arm_l.rotation.x = reach + sin(walk_phase * 0.5) * 0.12
	rig.arm_r.rotation.x = reach - sin(walk_phase * 0.5 + 0.7) * 0.12


func set_awake(on: bool) -> void:
	awake = on
	visible = on
