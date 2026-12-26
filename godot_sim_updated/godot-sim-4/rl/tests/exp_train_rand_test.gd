extends SceneTree

const WORLD_SCENE = "res://rl/rl_building.tscn"

var passed := 0
var failed := 0


func _init() -> void:
	call_deferred("run")


func check(cond: bool, label: String) -> void:
	if cond:
		passed += 1
	else:
		failed += 1
		printerr("FAIL: " + label)


func run() -> void:
	var packed: PackedScene = load(WORLD_SCENE)
	check(packed != null, "load rl_building.tscn")
	if packed == null:
		finish_test()
		return
	var world = packed.instantiate()
	world.args = {
		"buildings": "res://buildings/1098.json",
		"curriculum": "0",
		"agents": "4",
		"rotate": "0",
		"mirror": "0",
	}
	get_root().add_child(world)
	await process_frame
	await physics_frame

	check(world.nav != null and world.loader != null, "world built cleanly")
	check(world.controllers.size() >= 1, "controllers spawned")
	var c0 = world.controllers[0]
	var obs_dict: Dictionary = c0.get_obs()
	check(obs_dict["obs"].size() == 274, "obs size stays 274")
	check(obs_dict["critic"].size() == 16, "critic size stays 16")

	world.args = {
		"buildings": "all",
		"exclude_buildings": "res://buildings/18339.json,res://buildings/2143.json,res://buildings/6602.json",
	}
	world.read_world_args()
	check(world.building_pool.size() >= 4, "filtered pool has >= 4 train buildings")
	for banned in ["18339.json", "2143.json", "6602.json"]:
		var found := false
		for bp in world.building_pool:
			if str(bp).ends_with(banned):
				found = true
		check(not found, "excluded building absent: " + banned)

	world.train_signs_prob = 1.0
	world.train_fire_prob = 1.0
	world.train_breach_prob = 1.0
	world.curriculum.enabled = true
	world.curriculum.level = 0
	var gated: Dictionary = world.apply_training_randomization()
	check(int(gated["signs"]) == 0 and int(gated["fires"]) == 0 and int(gated["breaches"]) == 0, "curriculum level 0 gates randomization")

	world.curriculum.enabled = false
	world.rng.seed = 4242
	var applied: Dictionary = world.apply_training_randomization()
	check(int(applied["breaches"]) >= 1 and int(applied["breaches"]) <= 2, "train_breach spawned 1-2 interior breaches")
	check(world.breached_wall_ids().size() >= 1, "loader has breached wall ids")
	check(world.nav.breached_walls.size() >= 1, "nav_grid updated with breached walls")
	for bid in world.breached_wall_ids():
		var seg: Dictionary = world.loader.get_wall_segment(int(bid))
		check(bool(seg.get("is_interior", false)), "breached wall is interior")

	check(int(applied["signs"]) >= 2 and int(applied["signs"]) <= 4, "train_signs spawned 2-4 overhead exit signs")
	check(world.exit_signs.size() >= 2, "world.exit_signs populated")

	var sg: Dictionary = world.exit_signs[0]
	var sg_floor: int = int(sg["floor"])
	var sg_pos: Vector2 = sg["pos"]
	var near_idx: int = world.nav.nearest_walkable(world.nav.floors[sg_floor], sg_pos)
	var test_pos: Vector2 = world.nav.center(near_idx) if near_idx >= 0 else sg_pos
	c0.start_episode_at(sg_floor, test_pos)
	c0.knowledge = c0.Knowledge.UNFAMILIAR
	var sign_vis: Dictionary = c0.visible_exit_sign(test_pos)
	check(bool(sign_vis.get("visible", false)), "unfamiliar agent sees spawned overhead exit sign")
	c0.entity_observation()
	var has_kind4 := false
	for tgt in c0.entity_targets:
		if tgt.size() >= 4 and int(tgt[3]) == 4:
			has_kind4 = true
	check(has_kind4, "entity observation includes kind=4 token for spawned exit sign")

	check(int(applied["fires"]) >= 1 and int(applied["fires"]) <= 2, "train_fire ignited 1-2 fires")
	check(world.fire_grid.has_active_fire(), "fire_grid active after train_fire")
	var fire_floor := -1
	var fire_pos := Vector2.ZERO
	for fd in world.fire_grid.floors:
		if not fd.active:
			continue
		for gy in world.fire_grid.height:
			for gx in world.fire_grid.width:
				if float(fd.fire[gy * world.fire_grid.width + gx]) > 0.35:
					fire_floor = int(fd.index)
					fire_pos = world.fire_grid.cell_center(gx, gy)
					break
			if fire_floor >= 0:
				break
		if fire_floor >= 0:
			break
	check(fire_floor >= 0, "located active fire cell")
	if fire_floor >= 0:
		var near_fire_pos := fire_pos
		var f_obj = world.nav.floors[fire_floor]
		for off in [Vector2(1.1, 0.0), Vector2(-1.1, 0.0), Vector2(0.0, 1.1), Vector2(0.0, -1.1)]:
			var cand: Vector2 = fire_pos + off
			var ci: int = world.nav.cell_at(cand)
			if ci >= 0 and f_obj.walkable(ci):
				near_fire_pos = cand
				break
		c0.start_episode_at(fire_floor, near_fire_pos)
		c0.awaiting_decision = false
		var prev_fp := float(c0.rewards.episode_terms.get("fire_proximity", 0.0)) + float(c0.rewards.episode_terms.get("fire_damage", 0.0))
		c0.track()
		var after_fp := float(c0.rewards.episode_terms.get("fire_proximity", 0.0)) + float(c0.rewards.episode_terms.get("fire_damage", 0.0))
		check(after_fp < prev_fp, "fire avoidance shaping triggers near active fire")

	world.train_signs_prob = 0.0
	world.train_fire_prob = 0.0
	world.train_breach_prob = 0.0
	world.clear_training_randomization(true)
	check(world.train_sign_ids.is_empty() and world.exit_signs.is_empty(), "clear_training_randomization removes training signs")
	check(not world.fire_grid.has_active_fire(), "clear_training_randomization clears training fire")
	check(world.breached_wall_ids().is_empty() and world.nav.breached_walls.is_empty(), "clear_training_randomization restores breached walls")

	var uf_floor: int = world.nav.usable_floors()[0]
	var fl = world.nav.floors[uf_floor]
	var spot_a := Vector2.INF
	var spot_b := Vector2.INF
	var room_a := -1
	for i in fl.in_floor.size():
		if not fl.walkable(i):
			continue
		var p: Vector2 = world.nav.center(i)
		var r: int = fl.room_of[i]
		if r < 0:
			continue
		var far_ex := true
		for ex in world.open_exits(uf_floor):
			if p.distance_to(ex) < 3.5:
				far_ex = false
		for s in fl.stairs_out:
			if s.d_foot < INF and p.distance_to(s.src_point()) < 3.5:
				far_ex = false
		if not far_ex:
			continue
		if not spot_a.is_finite():
			spot_a = p
			room_a = r
		elif r != room_a and not spot_b.is_finite():
			spot_b = p
			break
	check(spot_a.is_finite() and spot_b.is_finite(), "found two distinct rooms away from exits/stairs")
	if spot_a.is_finite() and spot_b.is_finite():
		c0.start_episode_at(uf_floor, spot_a)
		c0.knowledge = c0.Knowledge.UNFAMILIAR
		c0.awaiting_decision = false
		check(int(c0.rewards.episode_counts.get("room_novelty_bonus", 0)) == 0, "room_novelty_bonus starts at 0")
		c0.agent.global_position = Vector3(spot_b.x, fl.y + c0.agent.HALF_HEIGHT, spot_b.y)
		c0.track()
		check(int(c0.rewards.episode_counts.get("room_novelty_bonus", 0)) == 1, "room_novelty_bonus fires once on new room")
		c0.agent.global_position = Vector3(spot_a.x, fl.y + c0.agent.HALF_HEIGHT, spot_a.y)
		c0.track()
		c0.agent.global_position = Vector3(spot_b.x, fl.y + c0.agent.HALF_HEIGHT, spot_b.y)
		c0.track()
		check(int(c0.rewards.episode_counts.get("room_novelty_bonus", 0)) == 1, "room_novelty_bonus does not refire on visited room")

		for _step in range(c0.DEAD_END_LINGER_GRACE + 3):
			c0.begin_decision()
		check(int(c0.rewards.episode_counts.get("dead_end_linger_pen", 0)) >= 1, "dead_end_linger_pen triggers after stalling in dead-end room")
		check(float(c0.rewards.episode_terms.get("dead_end_linger_pen", 0.0)) < 0.0, "dead_end_linger_pen is negative")

		c0.start_episode_at(uf_floor, spot_a)
		check(c0.zone_linger_steps == 0 and c0.room_novelty_awarded == 0, "episode reset clears zone linger and novelty counters")

	world.queue_free()
	finish_test()


func finish_test() -> void:
	print("EXP_TRAIN_RAND_TEST passed=%d failed=%d" % [passed, failed])
	quit(0 if failed == 0 else 1)
