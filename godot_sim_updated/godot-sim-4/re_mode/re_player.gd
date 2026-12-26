extends Node3D

signal damaged(amount)
signal healed(amount)
signal died

const ReNav = preload("re_nav.gd")
const ReWeapon = preload("re_weapon.gd")
const ReAudio = preload("re_audio.gd")

const WALK_SPEED = 3.4
const SPRINT_SPEED = 5.9
const ACCEL = 11.0
const DECEL = 13.0
const AIR_CONTROL = 0.3
const JUMP_VELOCITY = 4.3
const GRAVITY = 13.0
const EYE_HEIGHT = 1.62
const RADIUS = 0.22
const MAX_PITCH = 1.4835298641951802
const MOUSE_SENS = 0.0022
const STAMINA_DRAIN = 0.24
const STAMINA_REGEN = 0.34
const STAMINA_DELAY = 0.9
const EXHAUST_RECOVER = 0.3
const INVULN_TIME = 0.6
const MAX_HP = 100.0
const ENEMY_PUSH = 0.62

var game
var rn
var body
var yaw := 0.0
var pitch := 0.0
var head: Node3D
var camera: Camera3D
var flashlight: SpotLight3D
var fill_light: OmniLight3D
var weapon
var audio: AudioStreamPlayer
var hp := MAX_HP
var stamina := 1.0
var stamina_delay := 0.0
var exhausted := false
var velocity := Vector2.ZERO
var jump_offset := 0.0
var vel_y := 0.0
var grounded := true
var jumps := 0
var bob_t := 0.0
var bob_amount := 0.0
var recoil_pitch := 0.0
var invuln := 0.0
var alive := true
var flashlight_on := true
var override_active := false
var override_move := Vector2.ZERO
var override_sprint := false
var jump_queued := false
var look_delta := Vector2.ZERO
var cam_ground := 0.0
var sprinting := false
var land_dip := 0.0
var shake := 0.0
var death_t := 0.0
var max_jump := 0.0
var rng := RandomNumberGenerator.new()


func setup(owner_game, nav_helper) -> void:
	game = owner_game
	rn = nav_helper
	rng.randomize()
	name = "Player"
	body = ReNav.Body.new()
	body.radius = RADIUS
	if head == null:
		head = Node3D.new()
		head.name = "Head"
		head.position.y = EYE_HEIGHT
		add_child(head)
		camera = Camera3D.new()
		camera.name = "Camera"
		camera.fov = 74.0
		camera.near = 0.03
		camera.far = 140.0
		head.add_child(camera)
		flashlight = SpotLight3D.new()
		flashlight.name = "Flashlight"
		flashlight.light_color = Color(1.0, 0.9, 0.74)
		flashlight.light_energy = 3.4
		flashlight.spot_range = 30.0
		flashlight.spot_angle = 27.0
		flashlight.spot_angle_attenuation = 0.9
		flashlight.spot_attenuation = 0.85
		flashlight.shadow_enabled = true
		flashlight.position = Vector3(0.14, -0.12, 0.0)
		flashlight.rotation = Vector3(0.015, 0.03, 0.0)
		camera.add_child(flashlight)
		fill_light = OmniLight3D.new()
		fill_light.name = "FlashFill"
		fill_light.light_color = Color(1.0, 0.88, 0.72)
		fill_light.light_energy = 0.22
		fill_light.omni_range = 4.0
		fill_light.shadow_enabled = false
		camera.add_child(fill_light)
		weapon = ReWeapon.new()
		camera.add_child(weapon)
		weapon.setup(game, camera)
		audio = AudioStreamPlayer.new()
		audio.volume_db = -3.0
		add_child(audio)


func spawn(fi: int, p: Vector2, facing: float) -> void:
	rn.place(body, fi, p)
	yaw = facing
	pitch = 0.0
	hp = MAX_HP
	stamina = 1.0
	stamina_delay = 0.0
	exhausted = false
	velocity = Vector2.ZERO
	jump_offset = 0.0
	vel_y = 0.0
	grounded = true
	jumps = 0
	max_jump = 0.0
	bob_t = 0.0
	bob_amount = 0.0
	recoil_pitch = 0.0
	invuln = 0.0
	alive = true
	death_t = 0.0
	shake = 0.0
	land_dip = 0.0
	sprinting = false
	jump_queued = false
	look_delta = Vector2.ZERO
	override_active = false
	override_move = Vector2.ZERO
	override_sprint = false
	set_flashlight(true)
	cam_ground = rn.ground_y(body)
	weapon.reset_ammo()
	update_transforms(0.0)


func floor_index() -> int:
	return body.floor_index


func on_stair() -> bool:
	return body.stair != null


func plane_pos() -> Vector2:
	return body.pos


func feet() -> Vector3:
	return Vector3(body.pos.x, rn.ground_y(body) + jump_offset, body.pos.y)


func chest() -> Vector3:
	return feet() + Vector3(0, 1.2, 0)


func eye() -> Vector3:
	return camera.global_position


func forward_plane() -> Vector2:
	return Vector2(-sin(yaw), -cos(yaw))


func right_plane() -> Vector2:
	return Vector2(cos(yaw), -sin(yaw))


func apply_look(rel: Vector2) -> void:
	yaw = wrapf(yaw - rel.x * MOUSE_SENS, -PI, PI)
	pitch = clampf(pitch - rel.y * MOUSE_SENS, -MAX_PITCH, MAX_PITCH)
	look_delta += rel


func aim_at(point: Vector3) -> void:
	recoil_pitch = 0.0
	bob_amount = 0.0
	update_transforms(0.0)
	var d = point - camera.global_position
	yaw = atan2(-d.x, -d.z)
	pitch = clampf(atan2(d.y, Vector2(d.x, d.z).length()), -MAX_PITCH, MAX_PITCH)
	update_transforms(0.0)
	var d2 = point - camera.global_position
	yaw = atan2(-d2.x, -d2.z)
	pitch = clampf(atan2(d2.y, Vector2(d2.x, d2.z).length()), -MAX_PITCH, MAX_PITCH)
	update_transforms(0.0)


func add_recoil(kick: float) -> void:
	recoil_pitch = minf(recoil_pitch + kick, 0.25)


func set_flashlight(on: bool) -> void:
	flashlight_on = on
	if flashlight != null:
		flashlight.visible = on
		fill_light.visible = on


func toggle_flashlight() -> bool:
	set_flashlight(not flashlight_on)
	play("flash", -8.0)
	return flashlight_on


func request_jump() -> void:
	jump_queued = true


func play(kind: String, volume := 0.0) -> void:
	if audio == null:
		return
	audio.stream = ReAudio.stream(kind)
	audio.volume_db = volume
	audio.play()


func read_move() -> Vector2:
	if override_active:
		return override_move
	var fwd = Input.get_action_strength("re_forward") - Input.get_action_strength("re_back")
	var side = Input.get_action_strength("re_right") - Input.get_action_strength("re_left")
	return Vector2(side, fwd)


func read_sprint() -> bool:
	if override_active:
		return override_sprint
	return Input.is_action_pressed("re_sprint")


func tick(delta: float) -> void:
	if not alive:
		death_t += delta
		var k = clampf(death_t / 1.1, 0.0, 1.0)
		head.position.y = lerpf(EYE_HEIGHT, 0.32, k * k)
		camera.rotation.z = lerpf(0.0, 1.15, k)
		camera.position = Vector3.ZERO
		return
	var mv = read_move()
	if mv.length() > 1.0:
		mv = mv.normalized()
	var wish = forward_plane() * mv.y + right_plane() * mv.x
	if wish.length() > 1.0:
		wish = wish.normalized()
	var want_sprint = read_sprint() and mv.y > 0.1 and wish.length() > 0.1
	sprinting = want_sprint and not exhausted and stamina > 0.0
	var speed = SPRINT_SPEED if sprinting else WALK_SPEED
	if weapon.reloading:
		speed *= 0.85
	var target = wish * speed
	var rate = ACCEL if wish.length() > 0.05 else DECEL
	if not grounded:
		rate *= AIR_CONTROL
	velocity = velocity.lerp(target, 1.0 - exp(-rate * delta))
	if sprinting and velocity.length() > 0.5:
		stamina = maxf(stamina - STAMINA_DRAIN * delta, 0.0)
		stamina_delay = STAMINA_DELAY
		if stamina <= 0.0:
			exhausted = true
			sprinting = false
	else:
		stamina_delay = maxf(stamina_delay - delta, 0.0)
		if stamina_delay <= 0.0:
			stamina = minf(stamina + STAMINA_REGEN * delta, 1.0)
		if exhausted and stamina >= EXHAUST_RECOVER:
			exhausted = false
	if delta > 0.0:
		var intended = velocity * delta
		var moved = rn.move(body, intended)
		if intended.length() > 0.0001:
			velocity = velocity * clampf(moved.length() / intended.length(), 0.0, 1.0) if moved.length() < intended.length() * 0.98 else velocity
	push_from_enemies()
	if jump_queued and grounded:
		vel_y = JUMP_VELOCITY
		grounded = false
		jumps += 1
	jump_queued = false
	if not grounded:
		vel_y -= GRAVITY * delta
		jump_offset += vel_y * delta
		max_jump = maxf(max_jump, jump_offset)
		if jump_offset <= 0.0:
			land_dip = clampf(-vel_y * 0.018, 0.0, 0.11)
			jump_offset = 0.0
			vel_y = 0.0
			grounded = true
	var flat_speed = velocity.length()
	if grounded and flat_speed > 0.4:
		bob_t += delta * (6.0 + flat_speed * 1.6)
		var goal = (0.05 if sprinting else 0.032) * clampf(flat_speed / WALK_SPEED, 0.0, 1.3)
		bob_amount = lerpf(bob_amount, goal, 1.0 - exp(-8.0 * delta))
	else:
		bob_amount = lerpf(bob_amount, 0.0, 1.0 - exp(-6.0 * delta))
	recoil_pitch = lerpf(recoil_pitch, 0.0, 1.0 - exp(-8.5 * delta))
	land_dip = lerpf(land_dip, 0.0, 1.0 - exp(-9.0 * delta))
	shake = maxf(shake - delta, 0.0)
	invuln = maxf(invuln - delta, 0.0)
	update_transforms(delta)
	weapon.tick(delta, look_delta, flat_speed / WALK_SPEED, sprinting, bob_t)
	look_delta = Vector2.ZERO


func push_from_enemies() -> void:
	if game == null:
		return
	for e in game.enemies:
		if not is_instance_valid(e) or not e.alive() or e.body.floor_index != body.floor_index:
			continue
		var d = body.pos - e.body.pos
		var reach = ENEMY_PUSH * e.bulk
		if d.length() < reach and d.length() > 0.001:
			rn.move(body, d.normalized() * (reach - d.length()))


func update_transforms(delta: float) -> void:
	var ground = rn.ground_y(body)
	if delta > 0.0:
		cam_ground = lerpf(cam_ground, ground, 1.0 - exp(-16.0 * delta))
	if delta <= 0.0 or absf(cam_ground - ground) > 1.0:
		cam_ground = ground
	position = Vector3(body.pos.x, ground + jump_offset, body.pos.y)
	rotation = Vector3(0.0, yaw, 0.0)
	var bob_y = sin(bob_t * 2.0) * bob_amount
	var bob_x = cos(bob_t) * bob_amount * 0.6
	head.position = Vector3(0.0, EYE_HEIGHT + (cam_ground - ground) + bob_y - land_dip, 0.0)
	head.rotation = Vector3(clampf(pitch + recoil_pitch, -MAX_PITCH, MAX_PITCH), 0.0, 0.0)
	var jolt = Vector3.ZERO
	if shake > 0.0:
		jolt = Vector3(rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0), 0.0) * shake * 0.05
	camera.position = Vector3(bob_x, 0.0, 0.0) + jolt
	camera.rotation = Vector3(0.0, 0.0, cos(bob_t) * bob_amount * 0.22)


func take_damage(amount: float, from := Vector3.INF) -> bool:
	if not alive or invuln > 0.0 or amount <= 0.0:
		return false
	hp = maxf(hp - amount, 0.0)
	invuln = INVULN_TIME
	shake = 0.35
	if from != Vector3.INF:
		var away = Vector2(body.pos.x - from.x, body.pos.y - from.z)
		if away.length() > 0.01:
			rn.move(body, away.normalized() * 0.25)
	play("hurt", -1.0)
	damaged.emit(amount)
	if hp <= 0.0:
		alive = false
		death_t = 0.0
		weapon.set_trigger(false)
		died.emit()
	return true


func heal(amount: float) -> float:
	var before = hp
	hp = minf(hp + amount, MAX_HP)
	healed.emit(hp - before)
	return hp - before
