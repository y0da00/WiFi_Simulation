extends Node3D

signal fired(index)
signal hit_landed(enemy, headshot, damage, killed)
signal noise_made(origin, radius)
signal ammo_changed
signal dry_fired

const ReAudio = preload("re_audio.gd")

const WEAPONS = [
	{"name": "9mm Service Pistol", "short": "9MM SERVICE PISTOL", "mag": 12, "reserve": 36, "body": 32, "head": 64,
		"cooldown": 0.24, "reload": 1.3, "auto": false, "range": 70.0, "kick": 0.045, "pitch_kick": 0.035,
		"noise": 24.0, "sound": "pistol", "base": Vector3(0.17, -0.165, -0.36)},
	{"name": "Tactical Rifle", "short": "TACTICAL RIFLE", "mag": 24, "reserve": 48, "body": 24, "head": 48,
		"cooldown": 0.11, "reload": 1.8, "auto": true, "range": 90.0, "kick": 0.03, "pitch_kick": 0.022,
		"noise": 30.0, "sound": "rifle", "base": Vector3(0.15, -0.17, -0.27)},
]
const HIT_MASK = 3
const SWITCH_TIME = 0.32

var game
var camera: Camera3D
var current := 0
var mags := [12, 24]
var reserves := [36, 48]
var cooldown := 0.0
var reloading := false
var reload_left := 0.0
var reload_total := 1.0
var switch_left := 0.0
var trigger := false
var trigger_edge := false
var rigs := []
var muzzles := []
var mag_nodes := []
var flash_light: OmniLight3D
var flash_nodes := []
var flash_left := 0.0
var recoil := 0.0
var sway := Vector2.ZERO
var bob_offset := Vector3.ZERO
var audio: AudioStreamPlayer
var shots_fired := 0
var shots_hit := 0
var headshots := 0
var last_result := {}
var rng := RandomNumberGenerator.new()


func setup(owner_game, cam: Camera3D) -> void:
	game = owner_game
	camera = cam
	rng.randomize()
	name = "Weapon"
	audio = AudioStreamPlayer.new()
	audio.volume_db = -4.0
	add_child(audio)
	rigs = []
	muzzles = []
	mag_nodes = []
	rigs.append(build_pistol())
	rigs.append(build_rifle())
	for rig in rigs:
		add_child(rig)
	flash_light = OmniLight3D.new()
	flash_light.light_color = Color(1.0, 0.72, 0.35)
	flash_light.light_energy = 0.0
	flash_light.omni_range = 7.0
	flash_light.shadow_enabled = false
	add_child(flash_light)
	reset_ammo()


func reset_ammo() -> void:
	mags = [WEAPONS[0].mag, WEAPONS[1].mag]
	reserves = [WEAPONS[0].reserve, WEAPONS[1].reserve]
	current = 0
	cooldown = 0.0
	reloading = false
	reload_left = 0.0
	switch_left = 0.0
	trigger = false
	trigger_edge = false
	recoil = 0.0
	flash_left = 0.0
	shots_fired = 0
	shots_hit = 0
	headshots = 0
	last_result = {}
	for i in rigs.size():
		rigs[i].visible = i == current
	hide_flash()
	ammo_changed.emit()


func info() -> Dictionary:
	return WEAPONS[current]


func reload_progress() -> float:
	if not reloading:
		return 0.0
	return clampf(1.0 - reload_left / maxf(reload_total, 0.001), 0.0, 1.0)


func part(parent: Node3D, mesh: Mesh, mat: Material, pos: Vector3, rot := Vector3.ZERO) -> MeshInstance3D:
	var m = MeshInstance3D.new()
	m.mesh = mesh
	m.material_override = mat
	m.position = pos
	m.rotation = rot
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(m)
	return m


func box(size: Vector3) -> BoxMesh:
	var b = BoxMesh.new()
	b.size = size
	return b


func cylinder(radius: float, height: float) -> CylinderMesh:
	var c = CylinderMesh.new()
	c.top_radius = radius
	c.bottom_radius = radius
	c.height = height
	c.radial_segments = 12
	c.rings = 1
	return c


func view_mat(color: Color, metal := 0.2, rough := 0.6, glow := Color(0, 0, 0), energy := 0.0) -> StandardMaterial3D:
	var m = StandardMaterial3D.new()
	m.albedo_color = color
	m.metallic = metal
	m.roughness = rough
	m.no_depth_test = true
	m.render_priority = 20
	if energy > 0.0:
		m.emission_enabled = true
		m.emission = glow
		m.emission_energy_multiplier = energy
	return m


func flash_mat() -> StandardMaterial3D:
	var m = StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.albedo_color = Color(1.0, 0.78, 0.35, 0.95)
	m.no_depth_test = true
	m.render_priority = 30
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


func add_flash(rig: Node3D, at: Vector3, size: float) -> void:
	var holder = Node3D.new()
	holder.position = at
	holder.visible = false
	rig.add_child(holder)
	var q = QuadMesh.new()
	q.size = Vector2(size, size)
	var mat = flash_mat()
	part(holder, q, mat, Vector3.ZERO)
	var side = QuadMesh.new()
	side.size = Vector2(size * 0.5, size * 1.6)
	part(holder, side, mat, Vector3(0, 0, -size * 0.6), Vector3(PI * 0.5, 0, 0))
	part(holder, side, mat, Vector3(0, 0, -size * 0.6), Vector3(PI * 0.5, 0, PI * 0.5))
	flash_nodes.append(holder)


func build_hands(rig: Node3D, grip: Vector3, support: Vector3) -> void:
	var glove = view_mat(Color(0.07, 0.07, 0.065), 0.0, 0.9)
	var sleeve = view_mat(Color(0.07, 0.09, 0.14), 0.0, 0.95)
	var cuff = view_mat(Color(0.12, 0.12, 0.11), 0.1, 0.8)
	part(rig, box(Vector3(0.055, 0.085, 0.075)), glove, grip)
	part(rig, box(Vector3(0.07, 0.075, 0.32)), sleeve, grip + Vector3(0.035, -0.04, 0.2), Vector3(0.12, -0.18, 0))
	part(rig, box(Vector3(0.074, 0.079, 0.04)), cuff, grip + Vector3(0.012, -0.012, 0.06), Vector3(0.12, -0.18, 0))
	part(rig, box(Vector3(0.05, 0.07, 0.08)), glove, support)
	part(rig, box(Vector3(0.068, 0.072, 0.34)), sleeve, support + Vector3(-0.07, -0.05, 0.2), Vector3(0.1, 0.32, 0))


func build_pistol() -> Node3D:
	var rig = Node3D.new()
	rig.name = "Pistol"
	var steel = view_mat(Color(0.13, 0.13, 0.14), 0.75, 0.35)
	var polymer = view_mat(Color(0.06, 0.06, 0.06), 0.1, 0.75)
	var tritium = view_mat(Color(0.3, 1.0, 0.4), 0.0, 0.5, Color(0.3, 1.0, 0.4), 3.0)
	part(rig, box(Vector3(0.034, 0.036, 0.19)), steel, Vector3(0, 0.022, -0.05))
	part(rig, box(Vector3(0.03, 0.022, 0.16)), polymer, Vector3(0, -0.006, -0.04))
	part(rig, cylinder(0.007, 0.02), steel, Vector3(0, 0.022, -0.15), Vector3(PI * 0.5, 0, 0))
	part(rig, box(Vector3(0.03, 0.1, 0.045)), polymer, Vector3(0, -0.058, 0.03), Vector3(-0.22, 0, 0))
	part(rig, box(Vector3(0.008, 0.024, 0.045)), polymer, Vector3(0, -0.03, -0.022))
	part(rig, box(Vector3(0.006, 0.01, 0.006)), tritium, Vector3(0, 0.045, -0.135))
	part(rig, box(Vector3(0.006, 0.008, 0.006)), tritium, Vector3(-0.008, 0.044, 0.036))
	part(rig, box(Vector3(0.006, 0.008, 0.006)), tritium, Vector3(0.008, 0.044, 0.036))
	var mag = part(rig, box(Vector3(0.024, 0.04, 0.034)), steel, Vector3(0, -0.108, 0.04), Vector3(-0.22, 0, 0))
	mag_nodes.append(mag)
	build_hands(rig, Vector3(0.0, -0.075, 0.05), Vector3(-0.03, -0.07, 0.02))
	var muzzle = Node3D.new()
	muzzle.position = Vector3(0, 0.022, -0.17)
	rig.add_child(muzzle)
	muzzles.append(muzzle)
	add_flash(rig, Vector3(0, 0.022, -0.2), 0.12)
	rig.position = WEAPONS[0].base
	return rig


func build_rifle() -> Node3D:
	var rig = Node3D.new()
	rig.name = "Rifle"
	var steel = view_mat(Color(0.1, 0.105, 0.1), 0.7, 0.4)
	var tan = view_mat(Color(0.34, 0.3, 0.22), 0.05, 0.8)
	var dark = view_mat(Color(0.05, 0.05, 0.05), 0.2, 0.7)
	var dot = view_mat(Color(1.0, 0.1, 0.05), 0.0, 0.4, Color(1.0, 0.1, 0.05), 5.0)
	part(rig, box(Vector3(0.046, 0.07, 0.32)), steel, Vector3(0, 0, -0.05))
	part(rig, box(Vector3(0.056, 0.062, 0.24)), tan, Vector3(0, 0.004, -0.3))
	part(rig, box(Vector3(0.012, 0.01, 0.24)), dark, Vector3(0, 0.04, -0.3))
	part(rig, cylinder(0.011, 0.34), steel, Vector3(0, 0.01, -0.55), Vector3(PI * 0.5, 0, 0))
	part(rig, cylinder(0.017, 0.06), dark, Vector3(0, 0.01, -0.73), Vector3(PI * 0.5, 0, 0))
	var mag = part(rig, box(Vector3(0.03, 0.16, 0.066)), dark, Vector3(0, -0.105, -0.08), Vector3(0.22, 0, 0))
	mag_nodes.append(mag)
	part(rig, box(Vector3(0.032, 0.092, 0.04)), tan, Vector3(0, -0.075, 0.07), Vector3(-0.35, 0, 0))
	part(rig, box(Vector3(0.042, 0.08, 0.22)), tan, Vector3(0, -0.012, 0.21))
	part(rig, box(Vector3(0.03, 0.02, 0.06)), dark, Vector3(0, 0.044, -0.04))
	part(rig, cylinder(0.02, 0.05), dark, Vector3(0, 0.068, -0.04), Vector3(PI * 0.5, 0, 0))
	part(rig, box(Vector3(0.005, 0.005, 0.005)), dot, Vector3(0, 0.068, -0.015))
	part(rig, box(Vector3(0.03, 0.06, 0.03)), dark, Vector3(0, -0.05, -0.33))
	build_hands(rig, Vector3(0.0, -0.09, 0.08), Vector3(-0.02, -0.055, -0.33))
	var muzzle = Node3D.new()
	muzzle.position = Vector3(0, 0.01, -0.77)
	rig.add_child(muzzle)
	muzzles.append(muzzle)
	add_flash(rig, Vector3(0, 0.01, -0.8), 0.16)
	rig.position = WEAPONS[1].base
	return rig


func play(kind: String, volume := 0.0) -> void:
	if audio == null:
		return
	audio.stream = ReAudio.stream(kind)
	audio.volume_db = volume
	audio.play()


func switch_to(index: int) -> bool:
	if index < 0 or index >= WEAPONS.size() or index == current:
		return false
	current = index
	reloading = false
	reload_left = 0.0
	switch_left = SWITCH_TIME
	cooldown = 0.0
	for i in rigs.size():
		rigs[i].visible = i == current
	hide_flash()
	play("switch", -6.0)
	ammo_changed.emit()
	return true


func start_reload() -> bool:
	if reloading or switch_left > 0.0:
		return false
	if mags[current] >= WEAPONS[current].mag or reserves[current] <= 0:
		return false
	reloading = true
	reload_total = WEAPONS[current].reload
	reload_left = reload_total
	play("reload", -3.0)
	ammo_changed.emit()
	return true


func finish_reload() -> void:
	reloading = false
	reload_left = 0.0
	var need = WEAPONS[current].mag - mags[current]
	var take = mini(need, reserves[current])
	mags[current] += take
	reserves[current] -= take
	ammo_changed.emit()


func add_reserve(pistol: int, rifle: int) -> void:
	reserves[0] += pistol
	reserves[1] += rifle
	ammo_changed.emit()


func set_trigger(down: bool) -> void:
	if down and not trigger:
		trigger_edge = true
	trigger = down


func tick(delta: float, look_delta: Vector2, speed_frac: float, sprinting: bool, bob_t: float) -> void:
	cooldown = maxf(cooldown - delta, 0.0)
	switch_left = maxf(switch_left - delta, 0.0)
	if reloading:
		reload_left -= delta
		if reload_left <= 0.0:
			finish_reload()
	if trigger and (WEAPONS[current].auto or trigger_edge) and not sprinting:
		try_fire()
	trigger_edge = false
	animate(delta, look_delta, speed_frac, sprinting, bob_t)


func animate(delta: float, look_delta: Vector2, speed_frac: float, sprinting: bool, bob_t: float) -> void:
	recoil = lerpf(recoil, 0.0, 1.0 - exp(-11.0 * delta))
	var target = Vector2(clampf(-look_delta.x * 0.00035, -0.05, 0.05), clampf(look_delta.y * 0.00035, -0.05, 0.05))
	sway = sway.lerp(target, 1.0 - exp(-9.0 * delta))
	var amp = clampf(speed_frac, 0.0, 1.5)
	var goal_bob = Vector3(cos(bob_t) * 0.012 * amp, -absf(sin(bob_t)) * 0.014 * amp, 0.0)
	bob_offset = bob_offset.lerp(goal_bob, 1.0 - exp(-12.0 * delta))
	var w = WEAPONS[current]
	var rig: Node3D = rigs[current]
	var reload_t = reload_progress()
	var reload_dip = sin(reload_t * PI) if reloading else 0.0
	var switch_dip = switch_left / SWITCH_TIME
	var sprint_tuck = 1.0 if sprinting and amp > 0.3 else 0.0
	var pos = w.base + Vector3(sway.x, sway.y, 0.0) + bob_offset
	pos += Vector3(0.0, -0.09 * reload_dip - 0.25 * switch_dip - 0.05 * sprint_tuck, w.kick * recoil)
	rig.position = rig.position.lerp(pos, 1.0 - exp(-25.0 * delta))
	var rot = Vector3(recoil * 0.22 - 0.35 * reload_dip - 0.6 * switch_dip - 0.25 * sprint_tuck,
		sway.x * 1.5 + 0.4 * sprint_tuck, -0.55 * reload_dip - sway.x * 2.0)
	rig.rotation = rig.rotation.lerp(rot, 1.0 - exp(-22.0 * delta))
	var mag: Node3D = mag_nodes[current]
	mag.visible = not reloading or reload_t < 0.3 or reload_t > 0.62
	if flash_left > 0.0:
		flash_left -= delta
		var k = clampf(flash_left / 0.06, 0.0, 1.0)
		flash_light.light_energy = 5.0 * k
		if flash_left <= 0.0:
			hide_flash()


func hide_flash() -> void:
	for f in flash_nodes:
		f.visible = false
	if flash_light != null:
		flash_light.light_energy = 0.0
	flash_left = 0.0


func show_flash() -> void:
	flash_left = 0.06
	var holder: Node3D = flash_nodes[current]
	holder.visible = true
	holder.rotation.z = rng.randf_range(0.0, TAU)
	holder.scale = Vector3.ONE * rng.randf_range(0.8, 1.25)
	flash_light.global_position = muzzles[current].global_position
	flash_light.light_energy = 5.0


func can_fire() -> bool:
	return switch_left <= 0.0 and not reloading and cooldown <= 0.0


func try_fire() -> Dictionary:
	if not can_fire():
		return {}
	var w = WEAPONS[current]
	if mags[current] <= 0:
		if reserves[current] > 0:
			start_reload()
		else:
			cooldown = 0.3
			play("dry", -6.0)
			dry_fired.emit()
		return {}
	mags[current] -= 1
	cooldown = w.cooldown
	shots_fired += 1
	recoil = 1.0
	show_flash()
	play(w.sound, -2.0)
	var origin = camera.global_position
	var dir = -camera.global_basis.z.normalized()
	var result = shoot_ray(origin, dir, w.range)
	if result.enemy != null:
		var dmg = w.head if result.headshot else w.body
		var killed = result.enemy.take_hit(dmg, result.headshot, dir)
		shots_hit += 1
		if result.headshot:
			headshots += 1
		result["damage"] = dmg
		result["killed"] = killed
		hit_landed.emit(result.enemy, result.headshot, dmg, killed)
	if game != null:
		game.spawn_tracer(muzzles[current].global_position, result.point, result.enemy != null)
		game.player_recoil(w.pitch_kick)
	noise_made.emit(origin, w.noise)
	fired.emit(current)
	ammo_changed.emit()
	last_result = result
	return result


func shoot_ray(origin: Vector3, dir: Vector3, max_range: float) -> Dictionary:
	var wall_t = max_range
	var hit_enemy = null
	var headshot = false
	var best_t = INF
	var via = "none"
	if is_inside_tree():
		var space = get_world_3d().direct_space_state
		if space != null:
			var q = PhysicsRayQueryParameters3D.create(origin, origin + dir * max_range, HIT_MASK)
			q.collide_with_areas = true
			q.collide_with_bodies = true
			var r = space.intersect_ray(q)
			if not r.is_empty():
				var t = origin.distance_to(r.position)
				var col = r.collider
				if col is Area3D and col.has_meta("enemy"):
					var e = col.get_meta("enemy")
					if is_instance_valid(e) and e.alive():
						best_t = t
						hit_enemy = e
						headshot = str(col.get_meta("part")) == "head"
						via = "physics"
				else:
					wall_t = minf(wall_t, t)
	if game != null and game.rn != null:
		wall_t = minf(wall_t, game.rn.block_distance(origin, dir, wall_t))
		for e in game.enemies:
			if not is_instance_valid(e) or not e.alive():
				continue
			var g = e.ray_test(origin, dir, wall_t)
			if g.is_empty():
				continue
			if g.t < best_t - 0.001:
				best_t = g.t
				hit_enemy = e
				headshot = g.head
				via = "geometry"
			elif hit_enemy == e and g.head and not headshot and absf(g.t - best_t) < 0.08:
				headshot = true
	var end_t = best_t if hit_enemy != null else wall_t
	return {"enemy": hit_enemy, "headshot": headshot, "point": origin + dir * minf(end_t, max_range),
		"distance": end_t, "via": via, "wall": wall_t}
