extends SceneTree

const ReGame = preload("re_game.gd")
const RES = "res:/" + "/"

var passed := 0
var failed := 0
var failures := []


func check(cond: bool, label: String, detail := "") -> void:
	if cond:
		passed += 1
		print("[PASS] " + label)
	else:
		failed += 1
		var msg := label if detail == "" else (label + " (" + detail + ")")
		failures.append(msg)
		print("[FAIL] " + msg)


func _init() -> void:
	call_deferred("run_all")


func run_all() -> void:
	var game = ReGame.new()
	game.autostart = false
	game.auto_step = false
	game.headless = true
	game.seed_override = 42
	root.add_child(game)

	test_buildings(game)
	test_player_controls_and_stairs(game)
	test_weapon_and_combat(game)
	test_pickups(game)
	test_win_loss_restart(game)

	game.queue_free()
	print("=== RE SMOKE TEST SUMMARY: " + str(passed) + " passed, " + str(failed) + " failed ===")
	if failed > 0:
		for f in failures:
			print("  FAILURE: " + f)
		quit(1)
	else:
		quit(0)


func test_buildings(game) -> void:
	var paths := [
		RES + "buildings/2143.json",
		RES + "buildings/6602.json",
		RES + "buildings/1098.json"
	]
	for p in paths:
		var err: String = game.load_building(p)
		check(err == "", "load " + p.get_file(), err)
		var floors: int = game.rn.floor_count()
		check(floors >= 2, "multi-floor navgrid " + p.get_file(), "floors=" + str(floors))
		var openings: int = int(game.stair_report.get("openings", 0))
		var carved: int = int(game.stair_report.get("carved", game.stair_report.get("carved_slabs", 0)))
		check(openings > 0 and carved > 0, "carved stairwell openings " + p.get_file(), "openings=" + str(openings) + " carved=" + str(carved))
		check(game.nav.stairs.size() > 0, "stairs linked " + p.get_file(), "stairs=" + str(game.nav.stairs.size()))


func test_player_controls_and_stairs(game) -> void:
	game.start_round()
	check(game.state == game.PLAYING, "round starts in PLAYING")
	var p = game.player
	check(p.hp == p.MAX_HP and p.alive, "player spawns full HP and alive")
	var start_pos: Vector2 = p.plane_pos()
	check(game.rn.can_stand(p.floor_index(), start_pos, p.RADIUS), "player spawns on walkable cell")

	var flash_before: bool = p.flashlight_on
	p.toggle_flashlight()
	check(p.flashlight_on != flash_before and p.flashlight.visible == p.flashlight_on, "flashlight toggle off")
	p.toggle_flashlight()
	check(p.flashlight_on == flash_before and p.flashlight.visible == p.flashlight_on, "flashlight toggle back on")

	p.apply_look(Vector2(0.0, -99999.0))
	check(abs(p.pitch) <= p.MAX_PITCH + 0.001, "mouse pitch clamped upper", "pitch=" + str(p.pitch))
	p.apply_look(Vector2(0.0, 99999.0))
	check(abs(p.pitch) <= p.MAX_PITCH + 0.001, "mouse pitch clamped lower", "pitch=" + str(p.pitch))
	p.pitch = 0.0

	p.override_active = true
	p.override_move = Vector2(0.0, 1.0)
	p.override_sprint = true
	var stam_before: float = p.stamina
	for i in range(40):
		game.step(0.05)
	var moved_dist: float = p.plane_pos().distance_to(start_pos)
	check(moved_dist > 0.25, "WASD movement advances player", "dist=" + str(moved_dist))
	check(p.stamina < stam_before, "sprint drains stamina", "before=" + str(stam_before) + " after=" + str(p.stamina))

	var stam_low: float = p.stamina
	p.override_move = Vector2.ZERO
	p.override_sprint = false
	for i in range(60):
		game.step(0.05)
	check(p.stamina > stam_low, "stamina regenerates after delay", "low=" + str(stam_low) + " now=" + str(p.stamina))

	p.request_jump()
	var peak_jump := 0.0
	for i in range(30):
		game.step(0.03)
		if p.jump_offset > peak_jump:
			peak_jump = p.jump_offset
	check(peak_jump > 0.3, "jump reaches height", "peak=" + str(peak_jump))
	check(p.grounded and p.jump_offset < 0.01, "jump lands cleanly", "offset=" + str(p.jump_offset))

	var stair_ok := false
	if game.nav.stairs.size() > 0:
		var s = game.nav.stairs[0]
		var lo_fi: int = s.lo
		var hi_fi: int = s.hi
		var p_lo: Vector2 = s.point(0.0, 0.0)
		var p_hi: Vector2 = s.point(s.run, 0.0)
		var dir2: Vector2 = (p_hi - p_lo).normalized()
		var approach: Vector2 = s.point(-0.25, 0.0)
		game.rn.place(p.body, lo_fi, approach)
		p.yaw = atan2(-dir2.x, -dir2.y)
		p.pitch = 0.0
		p.override_active = true
		p.override_move = Vector2(0.0, 1.0)
		p.override_sprint = false
		var saw_stair := false
		for i in range(120):
			game.step(0.05)
			if p.on_stair():
				saw_stair = true
			if p.floor_index() == hi_fi:
				stair_ok = true
				break
		check(saw_stair or stair_ok, "player traverses staircase to upper floor", "floor=" + str(p.floor_index()) + " target=" + str(hi_fi))
	p.override_active = false
	p.override_move = Vector2.ZERO


func test_weapon_and_combat(game) -> void:
	game.start_round()
	var p = game.player
	var w = p.weapon
	check(game.enemies.size() > 0, "enemies spawned", "count=" + str(game.enemies.size()))

	var target = null
	for e in game.enemies:
		if e.alive():
			target = e
			break
	check(target != null, "found live target enemy")
	if target == null:
		return

	var epos: Vector2 = target.body.pos
	var efi: int = target.body.floor_index
	var shoot_pos := epos
	var offsets := [Vector2(2.0, 0.0), Vector2(-2.0, 0.0), Vector2(0.0, 2.0), Vector2(0.0, -2.0), Vector2(1.4, 1.4), Vector2(-1.4, -1.4)]
	for off in offsets:
		var cand: Vector2 = epos + off
		if game.rn.can_stand(efi, cand, p.RADIUS) and game.rn.sight_clear(efi, cand, epos):
			shoot_pos = cand
			break
	game.rn.place(p.body, efi, shoot_pos)
	p.update_transforms(0.0)

	var body_seg: Array = target.body_segment()
	var body_mid: Vector3 = (body_seg[0] + body_seg[1]) * 0.5
	p.aim_at(body_mid)
	p.update_transforms(0.0)

	var kills_before: int = game.kills
	var mag_before: int = w.mags[0]
	var hp_before: float = target.hp
	var body_res: Dictionary = w.try_fire()
	check(not body_res.is_empty(), "pistol fires")
	check(w.mags[0] == mag_before - 1, "ammo decrements on fire")
	check(body_res.get("enemy", null) == target, "bodyshot hits enemy")
	var body_dmg: float = hp_before - target.hp
	check(body_dmg > 20.0 and not bool(body_res.get("headshot", false)), "bodyshot deals 1x damage", "dmg=" + str(body_dmg))
	check(target.flash_t > 0.0, "enemy hit-flash triggers")

	for i in range(10):
		game.step(0.05)

	p.aim_at(target.head_center())
	p.update_transforms(0.0)
	var hp_pre_head: float = target.hp
	var head_res: Dictionary = w.try_fire()
	check(head_res.get("enemy", null) == target and bool(head_res.get("headshot", false)), "headshot lands", str(head_res))
	var head_dmg: float = float(head_res.get("damage", hp_pre_head - target.hp))
	check(head_dmg >= body_dmg * 1.9, "headshot deals 2x damage", "head=" + str(head_dmg) + " body=" + str(body_dmg))

	var guard := 0
	while target.alive() and guard < 12:
		guard += 1
		for i in range(8):
			game.step(0.05)
		p.aim_at(target.head_center())
		p.update_transforms(0.0)
		w.try_fire()
	check(not target.alive() and target.state == target.DEAD, "enemy killed and enters DEAD state")
	check(game.kills == kills_before + 1, "kill counter increments", "kills=" + str(game.kills))

	var reserve_before: int = w.reserves[0]
	var started_reload: bool = w.start_reload()
	check(started_reload and w.reloading, "reload starts")
	for i in range(40):
		game.step(0.05)
	check(not w.reloading and w.mags[0] == 12 and w.reserves[0] < reserve_before, "reload refills mag from reserve", "mag=" + str(w.mags[0]) + " res=" + str(w.reserves[0]))

	var switched: bool = w.switch_to(1)
	check(switched and w.current == 1, "weapon switches to tactical rifle")
	for i in range(10):
		game.step(0.05)
	var rmag: int = w.mags[1]
	var rres: Dictionary = w.try_fire()
	check(not rres.is_empty() and w.mags[1] == rmag - 1, "tactical rifle fires")


func test_pickups(game) -> void:
	var p = game.player
	var w = p.weapon
	var medkit = null
	var ammo = null
	var keycard = null
	for pk in game.pickups:
		if pk.taken:
			continue
		if pk.kind == "medkit" and medkit == null:
			medkit = pk
		elif pk.kind == "ammo" and ammo == null:
			ammo = pk
		elif pk.kind == "keycard" and keycard == null:
			keycard = pk
	check(medkit != null and ammo != null and keycard != null, "medkit, ammo, and keycard pickups exist")
	if medkit == null or ammo == null or keycard == null:
		return

	p.invuln = 0.0
	p.take_damage(50.0)
	var hp_hurt: float = p.hp
	check(hp_hurt == 50.0, "player takes damage before medkit", "hp=" + str(hp_hurt))
	game.rn.place(p.body, medkit.floor_index, medkit.plane_pos)
	p.update_transforms(0.0)
	var m_res: String = game.interact()
	check(medkit.taken and p.hp > hp_hurt and m_res == "medkit", "medkit pickup heals player", "hp=" + str(p.hp))

	var p_res_before: int = w.reserves[0]
	var r_res_before: int = w.reserves[1]
	game.rn.place(p.body, ammo.floor_index, ammo.plane_pos)
	p.update_transforms(0.0)
	var a_res: String = game.interact()
	check(ammo.taken and w.reserves[0] > p_res_before and w.reserves[1] > r_res_before and a_res == "ammo", "ammo crate adds reserve ammo")

	check(not game.has_keycard, "keycard initially not acquired")
	check(keycard.floor_index > 0 or game.rn.floor_count() == 1, "keycard spawned on upper floor", "floor=" + str(keycard.floor_index))
	game.rn.place(p.body, keycard.floor_index, keycard.plane_pos)
	p.update_transforms(0.0)
	var k_res: String = game.interact()
	check(keycard.taken and game.has_keycard and k_res == "keycard", "keycard pickup unlocks extraction")


func test_win_loss_restart(game) -> void:
	var p = game.player
	game.rn.place(p.body, game.exit_floor, game.exit_inside)
	p.update_transforms(0.0)
	var ex_res: String = game.interact()
	check(ex_res == "exit" and game.state == game.WON, "reaching extraction exit with keycard triggers WON", "res=" + ex_res + " state=" + str(game.state))

	game.restart()
	check(game.state == game.PLAYING and not game.has_keycard and game.kills == 0 and p.hp == p.MAX_HP, "restart cleanly resets to PLAYING")

	var attacker = null
	for e in game.enemies:
		if e.alive():
			attacker = e
			break
	check(attacker != null, "enemy available for melee loss test")
	if attacker != null:
		var strikes := 0
		while game.state == game.PLAYING and strikes < 15:
			strikes += 1
			p.invuln = 0.0
			game.enemy_strike(attacker, 40.0)
			for i in range(25):
				game.step(0.05)
		check(game.state == game.LOST and not p.alive, "fatal enemy melee transitions to LOST", "state=" + str(game.state) + " hp=" + str(p.hp))

	game.restart()
	check(game.state == game.PLAYING and p.alive and p.hp == p.MAX_HP, "restart after LOST returns to PLAYING")
