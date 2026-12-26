extends SceneTree

const SimClientScript = preload("res://rl/sim_client.gd")
const SimHostScript = preload("res://rl/sim_host.gd")
const SimLinkScript = preload("res://rl/sim_link.gd")
const SimWire = preload("res://rl/sim_wire.gd")
const CamScript = preload("res://rl/rl_camera.gd")
const HazardsR4 = preload("res://rl/hazards_r4.gd")
const BUILDING = "res://buildings/1098.json"
const WATCHDOG_SECONDS = 420.0
const SIM_SPEED = 4.0

var failures := []
var passes := 0
var started_ms := 0
var finished := false
var commands := []
var world
var hz
var cam


func _init() -> void:
	started_ms = Time.get_ticks_msec()
	call_deferred("run_tests")


func _process(_delta: float) -> bool:
	if not finished and Time.get_ticks_msec() - started_ms > WATCHDOG_SECONDS * 1000.0:
		print("FAIL watchdog: tests did not finish in %d s" % int(WATCHDOG_SECONDS))
		finished = true
		quit(1)
	return false


func check(cond: bool, label: String) -> void:
	if cond:
		passes += 1
	else:
		failures.append(label)
		print("  FAIL: %s" % label)


func record_command(name: String, payload: Dictionary) -> void:
	commands.append({"name": name, "payload": payload.duplicate(true)})


func last_command(name: String) -> Dictionary:
	for i in range(commands.size() - 1, -1, -1):
		if commands[i].name == name:
			return commands[i].payload
	return {}


func make_world():
	var gs := GDScript.new()
	gs.source_code = "extends \"res://rl/rl_world.gd\"\n\n\nfunc seed_rng() -> void:\n\trng.seed = 4242\n\n\nfunc parse_pool() -> Array:\n\treturn [\"%s\"]\n\n\nfunc load_policy() -> void:\n\tpolicy = null\n\tdriver = Driver.GUIDE\n" % BUILDING
	gs.reload()
	var w = load("res://rl/rl_building.tscn").instantiate()
	w.set_script(gs)
	root.add_child(w)
	return w


func frames(n: int) -> void:
	for i in n:
		await physics_frame


func spawn(counts: Dictionary) -> Array:
	world.spawn_per_floor(counts, true)
	var out := []
	for c in world.controllers:
		out.append(c)
	return out


func place(c, fi: int, p: Vector2) -> void:
	c.start_episode_at(fi, p)
	c.needs_reset = false


func max_adrenaline() -> float:
	var best := 0.0
	for c in world.controllers:
		if not c.retired and not c.dormant:
			best = maxf(best, c.agent.adrenaline)
	return best


func landed_count(kind := "") -> int:
	var n := 0
	for d in hz.debris:
		if d.landed and (kind == "" or d.kind == kind):
			n += 1
	return n


func find_named(node: Node, prefix: String) -> Array:
	var out := []
	for c in node.get_children():
		if str(c.name).begins_with(prefix):
			out.append(c)
		out.append_array(find_named(c, prefix))
	return out


func run_tests() -> void:
	await process_frame
	world = make_world()
	await process_frame
	await process_frame
	check(world.nav != null and world.building_path == BUILDING, "world built %s" % BUILDING)
	hz = world.hazards
	check(hz != null and hz.simulate and hz.nav == world.nav, "hazards_r4 module attached to rl_world")
	hz.rng.seed = 99
	world.use_guide(true)
	cam = CamScript.new()
	root.add_child(cam)
	cam.pivot = Vector3(0.0, 0.0, 0.0)
	cam.following = false
	cam.apply_transform()
	await process_frame
	world.set_speed(SIM_SPEED)
	await test_earthquake()
	await test_flood()
	await test_bomb()
	await test_threat()
	await test_windows()
	await test_presets_and_wire()
	world.set_speed(1.0)
	cam.queue_free()
	world.queue_free()
	await process_frame
	await process_frame
	finished = true
	if failures.is_empty():
		print("ALL ROUND 4 HAZARD SMOKE TESTS PASSED (%d checks)" % passes)
		quit(0)
	else:
		print("ROUND 4 HAZARD SMOKE TESTS FAILED: %d of %d checks failed" % [failures.size(), failures.size() + passes])
		for f in failures:
			print("  - %s" % f)
		quit(1)


func test_camera_shake() -> void:
	cam.trauma = 0.0
	cam.trauma_floor = 0.0
	cam.update_shake(0.016)
	check(cam.shake_offset == Vector3.ZERO and cam.shake_rot == Vector3.ZERO, "camera at rest has zero shake")
	cam.add_trauma(0.8)
	cam.update_shake(0.016)
	check(cam.trauma > 0.0 and cam.shake_offset.length() > 0.001, "camera trauma produces a shake offset (%.3f)" % cam.shake_offset.length())
	var peak: float = float(cam.shake_offset.length())
	for i in 40:
		cam.update_shake(0.05)
	check(cam.trauma == 0.0 and cam.shake_offset == Vector3.ZERO and cam.shake_rot == Vector3.ZERO, "orbit camera shake decays cleanly to zero")
	cam.first_person = true
	cam.add_trauma(0.8)
	cam.update_shake(0.016)
	var fp_amp: float = float(cam.shake_offset.length())
	check(fp_amp > 0.0 and fp_amp < peak * 1.01, "first-person shake active and damped (%.3f vs orbit %.3f)" % [fp_amp, peak])
	for i in 40:
		cam.update_shake(0.05)
	check(cam.trauma == 0.0 and cam.shake_offset == Vector3.ZERO, "first-person shake decays cleanly to zero")
	cam.first_person = false
	cam.hold_trauma(0.6)
	cam.update_shake(0.016)
	check(cam.trauma >= 0.55, "hold_trauma keeps sustained shake during an event")
	cam.hold_trauma(0.0)
	for i in 60:
		cam.update_shake(0.05)
	check(cam.trauma == 0.0 and cam.shake_offset == Vector3.ZERO, "sustained shake releases to zero")


func test_earthquake() -> void:
	test_camera_shake()
	hz.clear_all(true)
	spawn({0: 6, 1: 4})
	var base_adr := max_adrenaline()
	var res: Dictionary = hz.trigger_earthquake(0.95, 6.0)
	check(res.ok and hz.quake.active, "earthquake triggered")
	var peak_mag := 0.0
	var peak_trauma := 0.0
	var peak_adr := 0.0
	var mags := []
	for i in 300:
		await physics_frame
		peak_mag = maxf(peak_mag, hz.quake_mag)
		peak_trauma = maxf(peak_trauma, cam.trauma)
		peak_adr = maxf(peak_adr, max_adrenaline())
		if i % 30 == 0:
			mags.append(snappedf(hz.quake_mag, 0.01))
	check(peak_mag > 0.5, "seismic magnitude peaks above 0.5 (%.2f) waves %s" % [peak_mag, str(mags)])
	check(peak_trauma > 0.2, "camera received earthquake trauma (%.2f)" % peak_trauma)
	check(peak_adr > maxf(base_adr, 0.5), "agents panic during strong shaking (adrenaline %.2f -> %.2f)" % [base_adr, peak_adr])
	var limit := 0
	while hz.quake.active and limit < 600:
		await physics_frame
		limit += 1
	check(not hz.quake.active and hz.quake_mag == 0.0, "earthquake ends after its duration")
	await frames(90)
	var landed := landed_count("quake")
	check(landed >= 3, "falling rubble landed (%d chunks, %d spawned)" % [landed, int(hz.quake.spawned)])
	check(int(hz.stats.quake_stumbles) > 0, "quake stumbles recorded (%d)" % int(hz.stats.quake_stumbles))
	check(world.nav.hazard_cell_count() > 0, "nav grid has live debris cells (%d)" % world.nav.hazard_cell_count())
	var blocked_ok := 0
	var agents_clear := true
	for d in hz.debris:
		if not d.landed:
			continue
		var f = world.nav.floors[d.floor]
		var idx: int = world.nav.cell_at(d.pos)
		if world.nav.hazard_blocked(f, idx) and not f.walkable(idx) and f.distance[idx] == INF:
			blocked_ok += 1
		check(d.has("body") and is_instance_valid(d.body) and d.body.collision_layer == world.wall_mask(d.floor), "debris %d has a physics collider" % int(d.id))
	check(blocked_ok == landed, "every landed chunk blocks its nav cell (%d/%d)" % [blocked_ok, landed])
	for c in world.controllers:
		if c.retired or c.dormant or c.stair != null:
			continue
		if world.nav.object_blocked(c.nav_floor, world.nav.cell_at(c.agent.plane_position())):
			agents_clear = false
	check(agents_clear, "no agent stands inside fallen rubble")
	var g = world.nav.floors[0]
	var probe_d = hz.debris[0]
	var route_ok := true
	for c in world.controllers:
		if c.retired or c.dormant or c.stair != null or c.floor_index != probe_d.floor:
			continue
		var wp: Vector2 = world.nav.route_waypoint(c.floor_index, c.agent.plane_position(), null, 8)
		var wi: int = world.nav.cell_at(wp)
		if wi >= 0 and world.nav.hazard_blocked(world.nav.floors[c.floor_index], wi):
			route_ok = false
	check(route_ok and g.exits.size() > 0, "agent routes avoid debris cells")
	await process_frame
	await process_frame
	check(hz.debris_nodes.size() == hz.debris.size() and not find_named(hz.view_root, "Rubble").is_empty(), "3D rubble meshes rendered (%d)" % hz.debris_nodes.size())
	print("PASS 1/6 earthquake: peak M%.2f, %d rubble chunks on nav grid (%d cells), %d stumbles, camera trauma %.2f -> 0" % [peak_mag, landed, world.nav.hazard_cell_count(), int(hz.stats.quake_stumbles), peak_trauma])


func test_flood() -> void:
	hz.clear_all(true)
	check(world.nav.hazard_cell_count() == 0 and hz.debris.is_empty(), "clear_all removed rubble and nav blocks")
	await frames(2)
	check(hz.collider_root.get_child_count() == 0, "rubble colliders freed")
	var people := spawn({0: 6, 1: 2})
	var ok: Dictionary = hz.start_flood(0.6, 2.6)
	check(ok.ok and hz.flood.active and hz.flood.rising, "rising flood started")
	var lv0: float = hz.flood.level
	await frames(30)
	var lv1: float = hz.flood.level
	await frames(30)
	var lv2: float = hz.flood.level
	check(lv1 > lv0 + 0.1 and lv2 > lv1, "water level rises steadily (%.2f -> %.2f -> %.2f)" % [lv0, lv1, lv2])
	await process_frame
	check(hz.water != null and hz.water.visible and absf(hz.water.position.y - lv2) < 0.2, "translucent water plane follows the level")
	hz.flood.rising = false
	hz.set_flood_depth(0.3)
	await frames(12)
	var ground_agent = null
	for c in people:
		if not c.retired and c.floor_index == 0 and c.stair == null:
			ground_agent = c
			break
	check(ground_agent != null, "an agent stands in the shallow water")
	if ground_agent != null:
		var a = ground_agent.agent
		var mult: float = a.hazard_speed_mult
		var limited: float = a.speed_limit()
		a.hazard_speed_mult = 1.0
		var dry: float = a.speed_limit()
		a.hazard_speed_mult = mult
		check(mult > 0.5 and mult < 0.85 and limited < dry * 0.86, "shallow water slows movement (x%.2f, %.2f -> %.2f m/s)" % [mult, dry, limited])
		check(a.adrenaline > 0.35, "shallow water raises adrenaline (%.2f)" % a.adrenaline)
	check(not world.nav.is_flooded(0) and world.open_exits(0).size() > 0, "shallow water keeps exits usable")
	var upper = null
	for c in people:
		if not c.retired and c.floor_index == 1:
			upper = c
	if upper != null:
		check(is_equal_approx(upper.agent.hazard_speed_mult, 1.0), "dry upper floor agents are not slowed")
	hz.window_escapes_enabled = false
	hz.set_flood_depth(1.2)
	check(world.nav.is_flooded(0) and not world.nav.exits_available(0) and world.open_exits(0).is_empty(), "deep water marks ground exits unavailable")
	check(hz.flood_blocks_escape() and not hz.floor_deep(1), "deep ground floor blocks escape, floor 2 stays dry")
	var g = world.nav.floors[0]
	var exit_c = people[0]
	var exit_cell: int = g.exit_cells[0][0]
	var refuge_seen := false
	var climbed := false
	place(exit_c, 0, world.nav.center(exit_cell))
	var before: int = exit_c.successes
	var ref_dist: float = world.nav.refuge_distance(0, people[1].agent.plane_position())
	check(ref_dist < INF, "refuge field reaches the stairs up (%.1f m)" % ref_dist)
	for i in 2400:
		await physics_frame
		for c in world.controllers:
			if c.retired or c.dormant:
				continue
			var st: Dictionary = hz.state_for(c)
			if st.mode == "refuge":
				refuge_seen = true
			if c.start_floor == 0 and c.floor_index >= 1:
				climbed = true
		if climbed and int(hz.stats.flood_sheltered) > 0 and i > 60:
			break
	check(exit_c.successes == before, "submerged exit cell does not count as an escape")
	check(refuge_seen, "agents in deep water switch to upward refuge routing")
	check(climbed, "an agent from the flooded floor climbed to a dry floor")
	check(int(hz.stats.flood_sheltered) > 0, "dry-floor shelter tracked (%d)" % int(hz.stats.flood_sheltered))
	hz.window_escapes_enabled = true
	var snap: Dictionary = hz.snapshot()
	check(snap.flood.blocks_exits and 0 in snap.flood.deep, "snapshot reports submerged floors")
	hz.stop_flood()
	var drained := false
	for i in 900:
		await physics_frame
		if not hz.flood.active:
			drained = true
			break
	check(drained and not world.nav.is_flooded(0) and world.open_exits(0).size() > 0, "flood drains and exits reopen")
	await frames(10)
	var reset_ok := true
	for c in world.controllers:
		if not c.retired and not is_equal_approx(c.agent.hazard_speed_mult, 1.0):
			reset_ok = false
	check(reset_ok, "speed multipliers restored after the flood")
	var free_c = world.controllers[0]
	place(free_c, 0, world.nav.center(exit_cell))
	var before2: int = free_c.successes
	await frames(12)
	check(free_c.successes > before2, "normal exit escape still works with the flood off")
	print("PASS 2/6 rising flood: level %.2f->%.2f, shallow slowdown, deep exits blocked, upward refuge + %d sheltered, drained cleanly" % [lv0, lv2, int(hz.stats.flood_sheltered)])


func test_bomb() -> void:
	hz.clear_all(true)
	var people := spawn({0: 8})
	var target = null
	for c in people:
		if not c.retired and c.stair == null and c.floor_index == 0:
			target = c
			break
	check(target != null, "agent available near the epicenter")
	var tp: Vector2 = target.agent.plane_position()
	var f = world.nav.floors[0]
	var epi := tp + Vector2(0.9, 0.0)
	var ei: int = world.nav.cell_at(epi)
	if ei < 0 or not f.walkable(ei):
		epi = tp + Vector2(-0.9, 0.0)
	var adr0: float = target.agent.adrenaline
	var d0 := tp.distance_to(epi)
	var res: Dictionary = hz.trigger_bomb_blast(Vector3(epi.x, 0.0, epi.y), 4.5, false)
	check(res.ok and int(res.knocked) >= 1, "blast knocked down agents (%d)" % int(res.knocked))
	check(target.agent.fallen and target.agent.knock_velocity.length() > 1.0, "shockwave knockback impulse applied (%.2f m/s)" % target.agent.knock_velocity.length())
	check(target.agent.adrenaline > 0.6 and target.agent.adrenaline > adr0, "blast adrenaline spike (%.2f -> %.2f)" % [adr0, target.agent.adrenaline])
	await frames(2)
	await process_frame
	check(hz.blast_nodes.size() == 1, "blast visual spawned")
	var entry: Dictionary = hz.blast_nodes.values()[0]
	check(entry.flash.visible and entry.flash.scale.x > 0.3, "expanding flash sphere visible")
	check(entry.puffs.size() == 7 and entry.root.get_node("FlashLight") != null, "smoke plume + flash light built")
	await frames(30)
	var d1: float = Vector2(res.pos.x, res.pos.z).distance_to(target.agent.plane_position())
	check(d1 > d0 + 0.2, "target pushed away from the epicenter (%.2f -> %.2f m)" % [d0, d1])
	await frames(60)
	await process_frame
	check(not entry.flash.visible, "flash fades out")
	var smoke_visible := 0
	for puff in entry.puffs:
		if puff.node.visible:
			smoke_visible += 1
	check(smoke_visible >= 5 and entry.puffs[0].node.position.y > 1.0, "smoke plume rising (%d puffs)" % smoke_visible)
	check(landed_count("blast") >= 3, "blast rubble landed (%d)" % landed_count("blast"))
	await frames(50)
	check(world.nav.hazard_cell_count() > 0, "blast rubble on nav grid (%d cells)" % world.nav.hazard_cell_count())
	var door = null
	for d in f.doors:
		if d.exterior:
			continue
		var near: int = world.nav.nearest_walkable(f, d.center)
		if near >= 0 and f.main_cell(near) and Vector2(d.center).distance_to(epi) > 6.0:
			door = d
			break
	check(door != null, "interior door found for structural blockage")
	if door != null:
		var res2: Dictionary = hz.trigger_bomb_blast(Vector3(door.center.x, 0.0, door.center.y), 3.0, true)
		check(int(res2.doors_blocked) >= 1, "blast blocked %d doorway(s)" % int(res2.doors_blocked))
		var dc: int = world.nav.cell_at(door.center)
		check(world.nav.hazard_blocked(f, dc) and not f.walkable(dc), "blocked doorway is solid on the nav grid")
		check(not world.nav.usable_floors().is_empty(), "building still has usable floors after door blockage")
	var ex: Vector2 = f.all_exits[0]
	var res3: Dictionary = hz.trigger_bomb_blast(Vector3(ex.x, 0.0, ex.y), 2.5, true)
	check(0 in res3.exits_blocked and 0 in f.blocked_indices and f.exits.size() == f.all_exits.size() - 1, "blast at exit 1 blocks that exit (%s)" % str(f.blocked_indices))
	check(world.blocked_root != null and world.blocked_root.get_child_count() > 0, "blocked exit collider rebuilt")
	hz.clear_all(false)
	check(f.blocked_indices.is_empty() and f.exits.size() == f.all_exits.size(), "clear_all reopens blast-blocked exits")
	check(world.nav.hazard_cell_count() == 0, "clear_all clears blast rubble from nav")
	print("PASS 3/6 bomb blast: %d knocked down, flash+smoke rendered, %d rubble, doorway + exit blockage, clean restore" % [int(hz.stats.blast_knockdowns), landed_count("blast")])


func test_threat() -> void:
	hz.clear_all(true)
	await frames(2)
	var people := spawn({0: 8})
	var f = world.nav.floors[0]
	var far_idx: int = world.nav.random_free_cell(f, hz.rng)
	var res: Dictionary = hz.spawn_active_threat(Vector3(world.nav.center(far_idx).x, 0.0, world.nav.center(far_idx).y), 0)
	check(res.ok and hz.threat.active and hz.threat.floor == 0, "active threat spawned")
	for c in people:
		if not c.retired:
			c.agent.global_position = Vector3(c.agent.global_position.x, c.agent.global_position.y, c.agent.global_position.z)
	var moved_from: Vector2 = hz.threat.pos
	var on_walkable := true
	for i in 120:
		await physics_frame
		var ti: int = world.nav.cell_at(hz.threat.pos)
		if ti < 0 or not f.walkable(ti):
			on_walkable = false
	check(float(hz.threat.travelled) > 0.5, "threat patrols/chases along the nav grid (%.1f m)" % float(hz.threat.travelled))
	check(on_walkable, "threat stays on walkable cells")
	var victim = null
	for c in world.controllers:
		if not c.retired and not c.dormant and c.floor_index == 0 and c.stair == null and not c.agent.fallen:
			victim = c
			break
	check(victim != null, "evacuee available for detection test")
	if victim == null:
		return
	var vp: Vector2 = victim.agent.plane_position()
	var spot := -1
	for k in 24:
		var cand: Vector2 = vp + Vector2.RIGHT.rotated(TAU * float(k) / 24.0) * 3.0
		var ci: int = world.nav.cell_at(cand)
		if ci >= 0 and f.free[ci] == 1 and world.nav.sight_clear(f, vp, cand):
			spot = ci
			break
	if spot < 0:
		spot = world.nav.open_cell_near(f, vp + Vector2(1.5, 0.0))
	hz.threat.pos = world.nav.center(spot)
	hz.threat.path = PackedVector2Array()
	hz.threat.path_i = 0
	var st: Dictionary = hz.state_for(victim)
	st.sight_left = 0.0
	st.cool = 0.0
	var aware := false
	var flee_ok := false
	var chased := false
	var adr_peak := 0.0
	var away_vel := false
	for i in 40:
		await physics_frame
		var tpos: Vector2 = hz.threat.pos
		var vpos: Vector2 = victim.agent.plane_position()
		if hz.threat.mode == "chase":
			chased = true
		if bool(hz.state_for(victim).aware):
			aware = true
			var away := (vpos - tpos).normalized()
			if victim.agent.steer_bias.length() > 1.0 and victim.agent.steer_bias.normalized().dot(away) > 0.0 and victim.agent.force_sprint:
				flee_ok = true
			var vel := Vector2(victim.agent.velocity.x, victim.agent.velocity.z)
			if vel.length() > 0.3 and vel.normalized().dot(away) > 0.2:
				away_vel = true
		adr_peak = maxf(adr_peak, victim.agent.adrenaline)
	check(chased, "threat switches to chase mode on sighting an evacuee")
	check(aware, "evacuee detects the threat (distance + line of sight)")
	check(flee_ok, "strong flee steering vector points away from the threat")
	check(away_vel, "evacuee actually moves away from the threat")
	check(adr_peak > 0.75, "threat spikes adrenaline (%.2f)" % adr_peak)
	var incidents0: int = int(hz.stats.threat_incidents)
	var prey = null
	for c in world.controllers:
		if not c.retired and not c.dormant and c.floor_index == 0 and c.stair == null and not c.agent.fallen and float(hz.state_for(c).cool) <= 0.0:
			prey = c
			break
	if prey != null:
		hz.threat.pos = prey.agent.plane_position() + Vector2(0.2, 0.0)
		hz.threat.pause = 0.0
		hz.state_for(prey).sight_left = 0.0
		await frames(4)
		check(int(hz.stats.threat_incidents) > incidents0 and prey.agent.fallen, "caught evacuee records a threat incident and stumbles")
	await process_frame
	check(hz.threat_node != null and hz.threat_node.visible, "red attacker mesh + beacon rendered")
	check(hz.threat_light != null and hz.threat_light.light_color.r > 0.9 and hz.threat_light.light_color.g < 0.3, "threat beacon light is red")
	var snap: Dictionary = hz.snapshot()
	check(snap.threat.active and snap.threat.pos.size() == 3, "threat in snapshot")
	hz.clear_active_threat()
	await frames(3)
	var bias_clear := true
	for c in world.controllers:
		if not c.retired and c.agent.steer_bias != Vector2.ZERO:
			bias_clear = false
	check(not hz.threat.active and bias_clear, "clearing the threat removes flee steering")
	print("PASS 4/6 active threat: patrol %.1f m, chase + LOS detection, flee steering, %d incident(s)" % [float(hz.threat.travelled), int(hz.stats.threat_incidents)])


func test_windows() -> void:
	hz.clear_all(true)
	await frames(2)
	var w0: Array = hz.windows.get(0, [])
	var w1: Array = hz.windows.get(1, [])
	check(w0.size() > 0 and w1.size() > 0, "window escape points on floor 1 (%d) and floor 2 (%d)" % [w0.size(), w1.size()])
	check(not w0.is_empty() and w0[0].source == "window", "uses real window segments from building JSON")
	var fake_nav = world.nav
	var perim: Array = fake_nav.perimeter_points(fake_nav.floors[0])
	check(perim.size() > 0 and perim[0].source == "perimeter", "perimeter fallback produces exterior points (%d)" % perim.size())
	var people := spawn({0: 1, 1: 1})
	var c0 = people[0]
	var c1 = people[1]
	hz.window_escapes_enabled = true
	hz.flood.rising = false
	hz.set_flood_depth(1.2)
	var wp0: Dictionary = w0[0]
	place(c0, 0, wp0.pos)
	c1.agent.visible = true
	place(c1, 1, world.nav.center(world.nav.random_free_cell(world.nav.floors[1], hz.rng)))
	var esc0 := false
	for i in 400:
		await physics_frame
		if int(hz.stats.window_escapes) >= 1:
			esc0 = true
			break
	check(esc0, "flooded floor 1 agent escapes through a lower-floor window")
	check(c0.last_result == "window", "escape recorded as window result")
	hz.clear_all(false)
	var esc_before: int = int(hz.stats.window_escapes)
	var res: Array = hz.block_exits_near(world.nav.floors[0].all_exits[0], 1.0)
	check(0 in res and hz.hazards_present(), "regular exit 1 blocked by hazard")
	var wp1: Dictionary = w1[0]
	place(c1, 1, wp1.pos)
	c1.agent.adrenaline = 0.95
	c1.agent.hazard_stress = 1.0
	var esc1 := false
	for i in 400:
		await physics_frame
		if c1.floor_index == 1 and c1.agent.adrenaline < 0.75:
			c1.agent.hazard_spike(0.95)
		if int(hz.stats.window_escapes) > esc_before:
			esc1 = true
			break
	check(esc1, "panicked floor 2 agent with a blocked exit climbs out of a window")
	check(int(hz.stats.window_escapes) >= 2, "window_escapes counted separately (%d)" % int(hz.stats.window_escapes))
	await process_frame
	check(not hz.window_events.is_empty() and not find_named(hz.view_root, "WindowEscape").is_empty(), "window escape visual feedback rendered")
	var snap: Dictionary = world.sim_snapshot()
	check(int(snap.stats.window_escapes) >= 2 and int(snap.stats.hazards_r4.stats.window_escapes) >= 2, "window_escapes in server snapshot")
	var drill_view: Dictionary = world.drill_snapshot()
	check(int(drill_view.window_escapes) >= 2, "window_escapes in drill report")
	hz.clear_all(false)
	print("PASS 5/6 window escapes: %d real windows F1, %d F2, flood + blocked-exit escapes, window_escapes=%d" % [w0.size(), w1.size(), int(hz.stats.window_escapes)])


func fake_main_script() -> GDScript:
	var gs := GDScript.new()
	gs.source_code = "extends Node\n\n\nvar cam\nvar levels = [0.0, 2.9, 5.8, 8.7]\n"
	gs.reload()
	return gs


func wire_roundtrip(name: String, payload: Dictionary) -> Dictionary:
	var msg: Dictionary = SimHostScript.hazard_message(name, payload)
	var packed: PackedByteArray = SimWire.pack(msg)
	var size := packed.decode_u32(0)
	var back = bytes_to_var(packed.slice(4, 4 + size))
	return back if back is Dictionary else {}


func test_presets_and_wire() -> void:
	hz.clear_all(true)
	for preset in ["earthquake", "rising_flood", "bomb_blast", "active_threat"]:
		var res: Dictionary = world.apply_scenario_preset(preset)
		check(res.ok, "preset %s applied (%s)" % [preset, str(res.get("message", ""))])
		check(world.controllers.size() >= 8, "preset %s spawned agents (%d)" % [preset, world.controllers.size()])
		await frames(30)
		match preset:
			"earthquake":
				check(hz.quake.active, "earthquake preset shakes")
			"rising_flood":
				check(hz.flood.active and hz.flood.rising and hz.flood.level > hz.flood.base, "flood preset rising")
			"bomb_blast":
				check(not hz.blasts.is_empty() and not hz.debris.is_empty(), "bomb preset detonated with rubble")
				check(0 in world.nav.floors[0].blocked_indices, "bomb preset blocks the nearby exit")
			"active_threat":
				check(hz.threat.active, "threat preset spawned attacker")
				check(not hz.flood.active and not hz.quake.active and hz.blasts.is_empty(), "presets start from a clean hazard state")
	world.apply_scenario_preset("office_fire")
	check(not hz.threat.active and world.fire_grid.has_active_fire(), "legacy office_fire preset still works and clears Round 4 hazards")
	world.clear_fire()
	var client = SimClientScript.new()
	root.add_child(client)
	client.setup(null)
	client.command_hook = record_command
	client.state = "running"
	client.sim_id = 1
	var hud = client.hud
	check(hud.hazard_preset_buttons.size() == 4, "HUD has 4 Round 4 scenario presets")
	for preset in ["earthquake", "rising_flood", "bomb_blast", "active_threat"]:
		hud.hazard_preset_buttons[preset].pressed.emit()
		check(str(last_command("apply_preset").get("name", "")) == preset, "HUD preset button %s sends apply_preset" % preset)
	hud.btn_quake.pressed.emit()
	hud.btn_flood.pressed.emit()
	hud.btn_bomb_center.pressed.emit()
	hud.btn_threat.pressed.emit()
	check(not last_command(SimWire.MSG_HAZARD_QUAKE).is_empty(), "HUD Earthquake sends hazard_quake")
	check(str(last_command(SimWire.MSG_HAZARD_FLOOD).get("action", "")) == "start", "HUD Rising Flood sends hazard_flood start")
	check(last_command(SimWire.MSG_HAZARD_BOMB).get("at") is Vector3, "HUD Bomb: Center sends hazard_bomb with a target")
	check(str(last_command(SimWire.MSG_HAZARD_THREAT).get("action", "")) == "spawn", "HUD Active Threat sends hazard_threat spawn")
	hud.btn_bomb_click.pressed.emit()
	check(client.bomb_targeting and hud.bomb_targeting and hud.btn_bomb_click.text == "Bomb: ARMED", "Bomb: Click arms targeting mode")
	var fake = fake_main_script().new()
	var fcam = CamScript.new()
	root.add_child(fcam)
	fcam.following = false
	fcam.top_down = true
	fcam.pivot = Vector3(3.0, 0.0, -4.0)
	fcam.distance = 25.0
	fcam.apply_transform()
	fake.cam = fcam
	client.main = fake
	var vsize: Vector2 = root.get_visible_rect().size
	var n_bomb := 0
	for c in commands:
		if c.name == SimWire.MSG_HAZARD_BOMB:
			n_bomb += 1
	var clicked: bool = client.select_agent_at(vsize * 0.5)
	client.main = null
	var click_payload: Dictionary = last_command(SimWire.MSG_HAZARD_BOMB)
	var n_bomb2 := 0
	for c in commands:
		if c.name == SimWire.MSG_HAZARD_BOMB:
			n_bomb2 += 1
	check(clicked and n_bomb2 == n_bomb + 1 and click_payload.at is Vector3 and Vector2(click_payload.at.x, click_payload.at.z).distance_to(Vector2(3.0, -4.0)) < 1.0, "world click detonates at the clicked point (%s)" % str(click_payload.get("at")))
	check(not client.bomb_targeting, "click-to-detonate disarms after firing")
	hud.btn_clear_hazards.pressed.emit()
	check(not last_command(SimWire.MSG_HAZARD_CLEAR).is_empty() or commands[-1].name == SimWire.MSG_HAZARD_CLEAR, "HUD Clear Hazards sends hazard_clear")
	var bad: Dictionary = SimHostScript.hazard_message(SimWire.MSG_HAZARD_BOMB, {"at": Vector3(INF, 0.0, 0.0), "radius": 999.0, "floor": -5})
	check(bad.at == null and is_equal_approx(float(bad.radius), 12.0) and int(bad.floor) == 0, "sim_host sanitizes hazard payloads")
	var junk: Dictionary = SimHostScript.hazard_message(SimWire.MSG_HAZARD_FLOOD, {"action": "explode", "rate": "x"})
	check(junk.action == "toggle" and is_equal_approx(float(junk.rate), 0.12), "sim_host rejects malformed flood payload")
	hz.clear_all(true)
	world.spawn_per_floor({0: 4, 1: 2}, true)
	var link = SimLinkScript.new()
	link.world = world
	link.leaving = true
	var host = SimHostScript.new()
	host.sessions[42] = {"peer": 42, "sim_id": 1, "stream": null, "private": {}, "sent_mark": -1, "follow_scene": false, "layout": {}}
	for cmd in [SimWire.MSG_HAZARD_QUAKE, SimWire.MSG_HAZARD_FLOOD, SimWire.MSG_HAZARD_BOMB, SimWire.MSG_HAZARD_THREAT]:
		host.command(42, cmd, last_command(cmd))
		var msg := wire_roundtrip(cmd, last_command(cmd))
		check(str(msg.get("type", "")) == cmd, "%s survives sim_host -> wire serialization" % cmd)
		link.handle(msg)
	var bomb_msg := wire_roundtrip(SimWire.MSG_HAZARD_BOMB, click_payload)
	link.handle(bomb_msg)
	check(hz.quake.active, "wire: hazard_quake reached rl_world")
	check(hz.flood.active and hz.flood.rising, "wire: hazard_flood reached rl_world")
	check(hz.blasts.size() >= 2, "wire: hazard_bomb (center + click) reached rl_world (%d)" % hz.blasts.size())
	check(hz.threat.active, "wire: hazard_threat reached rl_world")
	await frames(40)
	var snap: Dictionary = world.sim_snapshot()
	var stats: Dictionary = snap.stats
	var round_trip = bytes_to_var(var_to_bytes(stats))
	check(round_trip is Dictionary and round_trip.has("hazards_r4") and round_trip.has("window_escapes"), "frame stats with hazards serialize over the wire")
	stats["sim_id"] = 1
	client.on_frame(stats, snap.agents)
	await process_frame
	await process_frame
	var view = client.hazard_view
	check(view != null and not view.simulate and not view.snap.is_empty(), "sim_client mirrors the hazard snapshot")
	check(view.water != null and view.water.visible, "client renders the flood water plane")
	check(view.threat_node != null and view.threat_node.visible, "client renders the red attacker")
	check(view.debris_nodes.size() == hz.debris.size() and view.blast_nodes.size() == hz.blasts.size(), "client renders rubble (%d) and blasts (%d)" % [view.debris_nodes.size(), view.blast_nodes.size()])
	var t0: Vector3 = view.threat_node.position
	await frames(30)
	var snap2: Dictionary = world.sim_snapshot()
	var stats2: Dictionary = snap2.stats
	stats2["sim_id"] = 1
	client.on_frame(stats2, snap2.agents)
	for i in 20:
		await process_frame
	check(view.threat_node.position.distance_to(t0) > 0.05, "client attacker moves live with snapshots")
	check("window escapes" in hud.hazard_status.text and hud.hazard_panel.visible, "HUD shows hazard status + window escapes")
	check("window escapes" in client.status_text(), "client status line shows window escapes")
	link.handle(wire_roundtrip(SimWire.MSG_HAZARD_CLEAR, {}))
	check(not hz.quake.active and not hz.flood.active and not hz.threat.active and hz.blasts.is_empty() and hz.debris.is_empty(), "wire: hazard_clear resets all hazards")
	world.trigger_earthquake(0.6, 5.0)
	world.trigger_bomb_blast(Vector3(world.nav.floors[0].all_exits[0].x, 0.0, world.nav.floors[0].all_exits[0].y), 3.0, true)
	world.start_flood(0.3, 2.0)
	await frames(60)
	world.reset_simulation()
	await frames(3)
	check(not hz.quake.active and not hz.flood.active and hz.debris.is_empty() and hz.blasts.is_empty() and world.nav.hazard_cell_count() == 0, "reset_simulation clears every hazard")
	check(world.nav.floors[0].blocked_indices.is_empty() and world.nav.flooded.is_empty() and int(hz.stats.window_escapes) == 0, "reset restores exits, flood state and stats")
	check(hz.collider_root.get_child_count() == 0, "reset frees hazard colliders")
	world.reshuffle()
	await frames(3)
	check(world.hazards == hz and hz.nav == world.nav and not hz.windows.is_empty() and not hz.engaged(), "building rebuild re-attaches a clean hazard module")
	var empty_snap: Dictionary = world.sim_snapshot()
	check(empty_snap.stats.hazards_r4.status == "Hazards: none", "idle snapshot reports no hazards")
	client.on_frame(empty_snap.stats.merged({"sim_id": 1}), empty_snap.agents)
	for i in 4:
		await process_frame
	check(not view.water.visible and not view.threat_node.visible and view.debris_nodes.is_empty(), "client visuals clear with the server")
	host.sessions.clear()
	host.free()
	link.free()
	client.clear()
	client.queue_free()
	fcam.queue_free()
	fake.free()
	await process_frame
	print("PASS 6/6 presets + wire: 4 HUD presets, hazard buttons, click-to-detonate, sim_host -> sim_link -> rl_world, client mirror, clean reset")
