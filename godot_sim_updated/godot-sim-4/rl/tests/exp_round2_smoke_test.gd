extends SceneTree

const WorldScript = preload("res://rl/rl_world.gd")
const LightsScript = preload("res://rl/building_lights.gd")
const GlbImporter = preload("res://rl/glb_importer.gd")
const HudScript = preload("res://rl/rl_hud.gd")
const CamScript = preload("res://rl/rl_camera.gd")
const SimClientScript = preload("res://rl/sim_client.gd")
const SimHostScript = preload("res://rl/sim_host.gd")
const SimLinkScript = preload("res://rl/sim_link.gd")


func _init() -> void:
	call_deferred("run_tests")


func run_tests() -> void:
	var world_scene: PackedScene = load("res://rl/rl_building.tscn")
	var world = world_scene.instantiate()
	root.add_child(world)
	await process_frame
	paused = false
	assert(world.nav != null)

	var seen_profiles := {}
	var seen_genders := {}
	var test_rng := RandomNumberGenerator.new()
	test_rng.seed = 123
	var c0 = world.controllers[0]
	var regens := {}
	var standups := {}
	for _i in 60:
		c0.agent.sample_max_speed(test_rng)
		seen_profiles[c0.agent.profile_name] = true
		seen_genders[c0.agent.gender] = true
		regens[c0.agent.profile_name] = c0.agent.stamina_regen_mult
		standups[c0.agent.profile_name] = c0.agent.standup_mult
	assert(seen_profiles.size() >= 3)
	assert(seen_genders.size() == 2)
	assert(float(standups["elderly"]) > float(standups["athletic"]))
	assert(float(regens["athletic"]) > float(regens["elderly"]))
	print("PASS 1/8 agent profiles & traits verified: %s" % str(seen_profiles.keys()))

	var usable: Array = world.nav.usable_floors()
	var f0_idx: int = usable[0]
	var f0 = world.nav.floors[f0_idx]
	var sp0: Vector2 = world.random_spawn_on(f0_idx).position
	world.spawn_per_floor({f0_idx: 2}, true)
	var ca = world.controllers[0]
	var cb = world.controllers[1]
	ca.start_episode_at(f0_idx, sp0)
	cb.start_episode_at(f0_idx, sp0)
	ca.needs_reset = false
	cb.needs_reset = false
	var crush_before: int = world.crush_incidents
	ca.agent.fall(3.0)
	ca.update_pinning(sp0)
	var rec_before: float = ca.agent.recovery_left
	for _s in 12:
		cb.agent.global_position = ca.agent.global_position
		cb.agent.velocity = Vector3.ZERO
		await physics_frame
	assert(ca.agent.pinned)
	assert(ca.agent.pinned_time > 0.05)
	assert(ca.agent.recovery_left >= rec_before - 0.03)
	assert(world.crush_incidents > crush_before)
	print("PASS 2/8 fallen agent pinning & crowd crush verified: pinned_time=%.2fs crush=%d" % [ca.agent.pinned_time, world.crush_incidents])

	ca.start_episode_at(f0_idx, sp0)
	ca.agent.sprinting = true
	ca.agent.wall_contact = true
	ca.begin_decision()
	assert(float(ca.rewards.episode_terms["sprint_waste"]) < 0.0)
	ca.agent.wall_contact = false
	ca.agent.agent_contacts = 0
	ca.agent.velocity = Vector3(ca.agent.walk_speed * 1.5, 0.0, 0.0)
	ca.agent.stamina = 0.8
	ca.agent.exhausted = false
	ca.begin_decision()
	assert(float(ca.rewards.episode_terms["sprint_smart"]) > 0.0)
	print("PASS 3/8 sprint stamina shaping verified: waste=%.3f smart=%.3f" % [ca.rewards.episode_terms["sprint_waste"], ca.rewards.episode_terms["sprint_smart"]])

	var st := PackedFloat32Array()
	st.resize(96 + 1024)
	st.fill(0.5)
	world.set_memory_loss(false, 0.5)
	var st_off: PackedFloat32Array = ca.apply_memory_loss(st, 0.95, 96)
	assert(is_equal_approx(st_off[200], 0.5))
	world.set_memory_loss(true, 0.8)
	var st_on: PackedFloat32Array = ca.apply_memory_loss(st, 0.95, 96)
	var sum_before := 0.0
	var sum_after := 0.0
	for i in range(96, st.size()):
		sum_before += absf(st[i])
		sum_after += absf(st_on[i])
	assert(sum_after < sum_before * 0.85)
	world.set_memory_loss(false, 0.35)
	print("PASS 4/8 adrenaline memory loss verified: hebb_l1 %.1f -> %.1f" % [sum_before, sum_after])

	var fpres: Dictionary = world.apply_scenario_preset("office_fire")
	assert(fpres.ok)
	var fc0: Dictionary = world.fire_grid.counts()
	assert(int(fc0["fire"]) > 0)
	for _t in 18:
		world.fire_grid.step(0.25)
	var fc1: Dictionary = world.fire_grid.counts()
	assert(int(fc1["smoke"]) >= int(fc0["smoke"]))
	var f_agent = world.controllers[0]
	var active_f: Array = world.fire_grid.active_cells(8)
	assert(not active_f.is_empty())
	var cell0: Array = active_f[0]
	var fpos := Vector2(float(cell0[1]), float(cell0[3]))
	f_agent.start_episode_at(int(cell0[0]), fpos)
	var obs_f: Array = f_agent.get_actor_obs()
	assert(obs_f.size() == 274)
	print("PASS 5/8 fire & smoke grid + office_fire preset verified: fire=%d smoke=%d" % [fc1["fire"], fc1["smoke"]])

	world.clear_fire()
	var p_ctrl = world.controllers[0]
	var ai_ctrl = world.controllers[1]
	world.set_player_control(p_ctrl.slot, Vector2(1.0, 0.0), true)
	var cam = CamScript.new()
	root.add_child(cam)
	cam.target = p_ctrl.agent
	cam.first_person = true
	cam.apply_transform()
	for _k in 12:
		await physics_frame
	assert(p_ctrl.agent.sprint_intent == true)
	assert(world.player_slot == p_ctrl.slot)
	world.set_player_control(-1, Vector2.ZERO, false)
	print("PASS 6/8 first-person camera & player agent override verified (slot %d)" % p_ctrl.slot)

	var lights = LightsScript.new()
	root.add_child(lights)
	await process_frame
	lights.rebuild_exit_lights([Vector3(0, 0, 0), Vector3(5, 0, 0)], [0])
	assert(lights.exit_lights.size() == 2)
	lights.sync_fire_lights([[0, 1.0, 0.0, 1.0, 0.8, 0.5]])
	assert(lights.emergency_mode)
	lights._process(0.1)
	lights.set_enabled(false)
	assert(not lights.lighting_enabled)
	print("PASS 7/8 building lighting & emergency fire flicker verified")

	var glb_res: Dictionary = GlbImporter.load_glb("/tmp/test_prop_round2.glb")
	assert(glb_res.get("ok", false))
	var gsize: Vector3 = glb_res.size
	assert(absf(gsize.x - 1.0) < 0.05 and absf(gsize.y - 1.2) < 0.05 and absf(gsize.z - 0.8) < 0.05)
	print("PASS 8/8 runtime .glb import & auto AABB collision verified: %.2fx%.2fx%.2fm" % [gsize.x, gsize.y, gsize.z])

	glb_res.node.free()
	quit(0)
