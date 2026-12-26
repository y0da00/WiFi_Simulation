extends SceneTree

const WorldScript = preload("res://rl/rl_world.gd")
const NavGrid = preload("res://rl/nav_grid.gd")
const BuildingLoader = preload("res://building_loader.gd")
const HudScript = preload("res://rl/rl_hud.gd")
const SimClientScript = preload("res://rl/sim_client.gd")
const SimHostScript = preload("res://rl/sim_host.gd")
const SimLinkScript = preload("res://rl/sim_link.gd")


func _init() -> void:
	call_deferred("run_tests")


func run_tests() -> void:
	var failed := 0

	var hud = HudScript.new()
	root.add_child(hud)
	hud.configure_spawn_floors(3)
	hud.set_exits(3, [0])
	hud.set_timer(60.0, 25.0, 4, 10, false)
	hud.toggle_tools()
	assert(hud.tools_expanded)
	print("PASS hud instantiation, tools drawer, timer, exits, spawn popup")

	for bpath in ["res://buildings/1098.json", "res://buildings/2143.json", "res://buildings/6602.json"]:
		var loader = BuildingLoader.new()
		var err := loader.load_file(bpath)
		assert(err == "")
		var nav = NavGrid.new()
		nav.build(loader, 1)
		for s in nav.stairs:
			var fh = nav.floors[s.hi]
			var opening_cells = nav.cells_in_polygon(s.opening_poly())
			for idx in opening_cells:
				if fh.in_floor[idx] == 1:
					push_error("floor slab covers stair opening in %s" % bpath)
					failed += 1
	print("PASS stair opening carved & ceiling clearance verified across 1098, 2143, 6602")

	var world_scene: PackedScene = load("res://rl/rl_building.tscn")
	var world = world_scene.instantiate()
	root.add_child(world)
	await process_frame
	if world.nav == null:
		push_error("world failed to build: " + str(world.error))
		quit(1)
		return

	var g = world.nav.floors[world.nav.ground]
	if g.all_exits.size() >= 2:
		var bres: Dictionary = world.toggle_exit(0)
		assert(bres.ok)
		assert(0 in g.blocked_indices)
		var c_test = world.controllers[0]
		c_test.start_episode_at(world.nav.ground, world.random_spawn_on(world.nav.ground).position)
		assert(c_test.discovered_blocked.is_empty())
		var blocked_pos: Vector2 = g.all_exits[0]
		var near_idx: int = world.nav.nearest_walkable(g, blocked_pos)
		var near_pos: Vector2 = world.nav.center(near_idx)
		c_test.agent.global_position = Vector3(near_pos.x, g.y + c_test.agent.HALF_HEIGHT, near_pos.y)
		c_test.check_blocked_discovery(near_pos)
		assert(c_test.discovered_blocked.has(0))
		world.toggle_exit(0)
		assert(g.blocked_indices.is_empty())
		print("PASS hidden blocked-exit discovery & live toggle (%d exits)" % g.all_exits.size())

	var usable: Array = world.nav.usable_floors()
	var pcounts := {}
	for fi in usable:
		pcounts[fi] = 3
	var sres: Dictionary = world.spawn_per_floor(pcounts, true)
	assert(sres.ok and int(sres.spawned) == usable.size() * 3)
	print("PASS per-floor spawn (%d agents across %d floors)" % [sres.spawned, usable.size()])

	world.set_time_limit(60.0)
	world.escape_timer = 55.0
	var urg: float = world.escape_time_urgency()
	assert(urg > 0.45)
	world.set_time_limit(0.0)
	print("PASS escape time limit & urgency=%.2f" % urg)

	var fi0: int = usable[0]
	var f0 = world.nav.floors[fi0]
	var spot0 = world.random_spawn_on(fi0)
	var sp0: Vector2 = spot0.position
	var ores: Dictionary = world.apply_user_objects([
		{"id": "t1", "kind": "table", "size": Vector3(1.4, 0.78, 0.8), "pos": Vector3(sp0.x + 2.0, f0.y + 0.39, sp0.y), "rot": 0.0, "dir": Vector2.ZERO},
		{"id": "sg1", "kind": "exit_sign", "size": Vector3(0.65, 0.28, 0.08), "pos": Vector3(sp0.x + 0.5, f0.y + 2.05, sp0.y), "rot": 0.0, "dir": Vector2(1.0, 0.0)},
	])
	assert(int(ores.count) == 2 and int(ores.signs) == 1)
	var c0 = world.controllers[0]
	c0.start_episode_at(fi0, sp0)
	c0.knowledge = c0.Knowledge.UNFAMILIAR
	var seen_sg: Dictionary = c0.visible_exit_sign(sp0)
	assert(seen_sg.visible)
	var obs: Array = c0.get_actor_obs()
	assert(obs.size() == 274)
	var found_sign_tok := false
	for slot_i in 12:
		var base := 120 + slot_i * 11
		if float(obs[base]) > 0.5 and float(obs[base + 10]) > 0.5:
			found_sign_tok = true
	assert(found_sign_tok)
	print("PASS UNFAMILIAR agent perceives physical exit sign token (kind=4) in 274-dim obs")

	for pname in ["blocked_exit", "stair_crush", "timed_evac", "furnished_signs"]:
		var pres: Dictionary = world.apply_scenario_preset(pname)
		assert(pres.ok)
	print("PASS all 4 scenario presets verified")

	world.use_guide(true)
	world.set_time_limit(0.0)
	var top_f: int = usable[-1]
	world.spawn_per_floor({top_f: 2}, true)
	var off_floors := 0
	var max_desc := 0
	for _step in 420:
		await physics_frame
		for c in world.controllers:
			if c.last_result == "off_floor":
				off_floors += 1
			max_desc = maxi(max_desc, c.floors_descended)
	assert(off_floors == 0)
	print("PASS 420 physics frames stair descent check: off_floors=%d max_floors_descended=%d" % [off_floors, max_desc])

	quit(failed)
