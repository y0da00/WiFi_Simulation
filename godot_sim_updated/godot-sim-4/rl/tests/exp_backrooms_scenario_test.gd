extends SceneTree

const BuildingLoader = preload("res://building_loader.gd")
const Kit = preload("res://rl/visual_kit.gd")
const DoorAnimator = preload("res://rl/door_animator.gd")
const SimClientScript = preload("res://rl/sim_client.gd")
const HudScript = preload("res://rl/rl_hud.gd")
const ChromeScript = preload("res://rl/studio_chrome.gd")
const WorldScript = preload("res://rl/rl_world.gd")
const BUILDING = "res://buildings/1098.json"
const WATCHDOG_SECONDS = 300.0
const ENV_PROPS = ["background_mode", "background_color", "ambient_light_source", "ambient_light_color", "ambient_light_energy",
	"fog_enabled", "fog_mode", "fog_light_color", "fog_light_energy", "fog_density", "fog_sky_affect", "fog_sun_scatter"]

var failures := []
var passes := 0
var started_ms := 0
var finished := false
var commands := []


func _init() -> void:
	started_ms = Time.get_ticks_msec()
	call_deferred("run_tests")


func _process(_delta: float) -> bool:
	if not finished and Time.get_ticks_msec() - started_ms > WATCHDOG_SECONDS * 1000.0:
		print("FAIL watchdog")
		finished = true
		quit(1)
	return false


func check(cond: bool, label: String) -> void:
	if cond:
		passes += 1
	else:
		failures.append(label)
		print("FAIL  ", label)


func frames(n: int) -> void:
	for i in n:
		await process_frame


func record_command(name: String, payload: Dictionary) -> void:
	commands.append([name, payload.duplicate(true)])


func last_command(name: String) -> Dictionary:
	for i in range(commands.size() - 1, -1, -1):
		if commands[i][0] == name:
			return commands[i][1]
	return {}


func run_tests() -> void:
	var t0 := Time.get_ticks_msec()
	test_textures_and_materials()
	print("PASS 1/6 backrooms textures + triplanar PBR materials (%d ms)" % (Time.get_ticks_msec() - t0))
	t0 = Time.get_ticks_msec()
	test_loader_theme()
	print("PASS 2/6 loader theme swap: walls, rubble, floors, ceilings, doors, restore (%d ms)" % (Time.get_ticks_msec() - t0))
	t0 = Time.get_ticks_msec()
	test_generated_ceilings()
	print("PASS 3/6 every floor gets a glowing drop ceiling (%d ms)" % (Time.get_ticks_msec() - t0))
	t0 = Time.get_ticks_msec()
	var m = make_main()
	await test_client_theme(m)
	print("PASS 4/6 live scene: environment, fog, doors paused, reversible restore (%d ms)" % (Time.get_ticks_msec() - t0))
	t0 = Time.get_ticks_msec()
	await test_ui(m)
	print("PASS 5/6 Backrooms preset in Classic HUD + Studio UI (%d ms)" % (Time.get_ticks_msec() - t0))
	t0 = Time.get_ticks_msec()
	await test_server_presets()
	print("PASS 6/6 server apply_preset(\"backrooms\") theme + broadcast (%d ms)" % (Time.get_ticks_msec() - t0))
	finished = true
	if failures.is_empty():
		print("ALL BACKROOMS SCENARIO TESTS PASSED (%d checks)" % passes)
		quit(0)
	else:
		print("BACKROOMS SCENARIO TESTS FAILED: %d of %d checks failed" % [failures.size(), failures.size() + passes])
		for f in failures:
			print("  - %s" % f)
		quit(1)


func test_textures_and_materials() -> void:
	check(Kit.BACKROOMS_TEXTURES.size() == 6, "six backrooms textures are declared")
	for path in Kit.BACKROOMS_TEXTURES:
		var tex = Kit.texture(path)
		check(tex != null and tex is Texture2D and tex is ImageTexture, "%s loads as an ImageTexture" % path)
		check(tex != null and tex.get_width() == 512 and tex.get_height() == 512, "%s is 512x512" % path)
	var wall: StandardMaterial3D = Kit.backrooms_wall_material()
	var floor_mat: StandardMaterial3D = Kit.backrooms_floor_material()
	var ceil: StandardMaterial3D = Kit.backrooms_ceiling_material()
	check(wall == Kit.backrooms_wall_material() and floor_mat == Kit.backrooms_floor_material() and ceil == Kit.backrooms_ceiling_material(), "backrooms materials are cached shared instances")
	check(wall.albedo_texture == Kit.texture(Kit.BACKROOMS_WALL_ALBEDO) and wall.normal_enabled and wall.normal_texture == Kit.texture(Kit.BACKROOMS_WALL_NORMAL), "wallpaper albedo + normal")
	check(wall.uv1_triplanar and wall.uv1_scale.is_equal_approx(Vector3(0.45, 0.45, 0.45)) and is_equal_approx(wall.roughness, 0.88), "wallpaper triplanar 0.45 scale, roughness 0.88")
	check(floor_mat.albedo_texture == Kit.texture(Kit.BACKROOMS_CARPET_ALBEDO) and floor_mat.normal_texture == Kit.texture(Kit.BACKROOMS_CARPET_NORMAL), "carpet albedo + normal")
	check(floor_mat.uv1_triplanar and floor_mat.uv1_scale.is_equal_approx(Vector3(0.75, 0.75, 0.75)) and is_equal_approx(floor_mat.roughness, 0.94), "carpet triplanar 0.75 scale, roughness 0.94")
	check(ceil.albedo_texture == Kit.texture(Kit.BACKROOMS_CEILING_ALBEDO) and ceil.uv1_triplanar and ceil.uv1_scale.is_equal_approx(Vector3(0.4, 0.4, 0.4)), "ceiling tiles triplanar 0.4 scale")
	check(ceil.emission_enabled and ceil.emission_texture == Kit.texture(Kit.BACKROOMS_CEILING_EMISSION), "ceiling is emissive with the fluorescent panel mask")
	check(ceil.emission_energy_multiplier >= 1.4 and ceil.emission_energy_multiplier <= 1.8, "ceiling emission energy in 1.4-1.8")
	check(ceil.cull_mode == BaseMaterial3D.CULL_DISABLED, "ceiling is double-sided")
	check(Kit.wall_material().albedo_texture == Kit.texture(Kit.WALL_ALBEDO) and Kit.wall_material().uv1_scale.is_equal_approx(Vector3(0.75, 0.75, 0.75)), "plaster wall material untouched")


func slab_children(loader, kind: String) -> Array:
	var out := []
	for holder in loader.slab_holders.get(kind, []):
		for c in holder.get_children():
			if c is GeometryInstance3D and not c.is_queued_for_deletion():
				out.append(c)
	return out


func door_parts_visible(doors: Array, want: bool) -> bool:
	for d in doors:
		for key in ["root", "frame", "leaf", "handles"]:
			if d[key].visible != want:
				return false
	return true


func test_loader_theme() -> void:
	var loader = BuildingLoader.new()
	check(loader.load_file(BUILDING) == "", "loader parses %s" % BUILDING)
	var holder := Node3D.new()
	root.add_child(holder)
	var vis: Dictionary = loader.build_visuals(holder)
	loader.apply_stair_openings(loader.plan_stairs())
	var doors: Array = vis.doors
	var before := {}
	for id in loader.wall_nodes:
		for node in loader.wall_nodes[id]:
			before[node] = node.material_override
	var floors_before := {}
	for kind in ["floors", "ceilings"]:
		for node in slab_children(loader, kind):
			floors_before[node] = node.material_override
	check(doors.size() > 10 and door_parts_visible(doors, true), "oak doors visible before theming")
	var rep: Dictionary = loader.set_building_theme("backrooms")
	check(loader.building_theme == "backrooms" and loader.is_backrooms(), "loader theme is backrooms")
	var walls_ok := true
	for node in before:
		if node.material_override != Kit.backrooms_wall_material():
			walls_ok = false
	check(walls_ok and int(rep.walls) == before.size(), "all %d walls use the backrooms wallpaper" % before.size())
	var floors: Array = slab_children(loader, "floors")
	var ceils: Array = slab_children(loader, "ceilings")
	check(floors.size() > 0 and floors.all(func(n): return n.material_override == Kit.backrooms_floor_material()), "all floor slabs use the carpet (%d)" % floors.size())
	check(ceils.size() > 0 and ceils.all(func(n): return n.material_override == Kit.backrooms_ceiling_material()), "all ceiling slabs use the glowing tile ceiling (%d)" % ceils.size())
	check(ceils[0].material_override.emission_enabled and ceils[0].material_override.emission_texture != null, "ceiling slabs emit through the panel texture")
	check(door_parts_visible(doors, false), "every door frame, leaf and handle is hidden")
	var segs: Array = loader.get_wall_segments(0)
	var target: Dictionary = segs[0]
	for seg in segs:
		if bool(seg.is_interior):
			target = seg
			break
	check(loader.breach_wall_segment(int(target.id)), "breach works in the backrooms")
	var rubble: Node3D = loader.rubble_nodes.get(int(target.id))
	var rubble_ok := rubble != null
	var rubble_parts := 0
	if rubble != null:
		for c in rubble.get_children():
			if c is GeometryInstance3D:
				rubble_parts += 1
				if c.material_override != Kit.backrooms_wall_material():
					rubble_ok = false
	check(rubble_ok and rubble_parts > 0, "breach rubble uses the wallpaper (%d parts)" % rubble_parts)
	var rb: Dictionary = loader.rebuild_slabs()
	check(int(rb.slabs) > 0 and slab_children(loader, "floors").all(func(n): return n.material_override == Kit.backrooms_floor_material()), "slab rebuild keeps the carpet while backrooms is active")
	check(slab_children(loader, "ceilings").all(func(n): return n.material_override == Kit.backrooms_ceiling_material()), "slab rebuild keeps the ceiling tiles while backrooms is active")
	loader.set_building_theme("default")
	var restored := true
	for node in before:
		if node.material_override != before[node]:
			restored = false
	check(restored and before.values().all(func(mat): return mat == Kit.wall_material()), "default restores the white plaster walls")
	check(slab_children(loader, "floors").all(func(n): return n.material_override == loader.slab_material("floors")), "default restores the original floor material")
	check(slab_children(loader, "ceilings").all(func(n): return n.material_override == loader.slab_material("ceilings")), "default restores the original ceiling material")
	check(door_parts_visible(doors, true), "default shows the oak doors again")
	var plaster_rubble := true
	for c in rubble.get_children():
		if c is GeometryInstance3D and not c.material_override in [loader.rubble_material(false), loader.rubble_material(true)]:
			plaster_rubble = false
	check(plaster_rubble, "default restores plaster rubble")
	check(loader.restore_wall_segment(int(target.id)), "wall restore still works")
	var no_meta := true
	for node in before:
		if node.has_meta(BuildingLoader.THEME_META):
			no_meta = false
	check(no_meta, "no theme bookkeeping left on walls after restore")
	check(BuildingLoader.clean_theme("BACKROOMS") == "backrooms" and BuildingLoader.clean_theme("weird") == "default", "theme names are sanitized")
	holder.queue_free()


func test_generated_ceilings() -> void:
	var loader = BuildingLoader.new()
	check(loader.load_file(BUILDING) == "", "loader parses %s again" % BUILDING)
	for apt in loader.data.apartments:
		apt["ceilings"] = []
	var holder := Node3D.new()
	root.add_child(holder)
	loader.build_visuals(holder)
	check(slab_children(loader, "ceilings").is_empty(), "stripped building has no ceilings")
	var rep: Dictionary = loader.set_building_theme("backrooms")
	var per_level := {}
	for i in loader.slab_holders.ceilings.size():
		for c in loader.slab_holders.ceilings[i].get_children():
			if c.has_meta(BuildingLoader.THEME_CEILING_META) and c.material_override == Kit.backrooms_ceiling_material():
				per_level[i] = true
	check(int(rep.generated_ceilings) > 0 and per_level.size() == loader.levels.size(), "every floor gets a generated backrooms ceiling (%d levels)" % per_level.size())
	var ok_height := true
	for i in loader.slab_holders.ceilings.size():
		for c in loader.slab_holders.ceilings[i].get_children():
			if c.has_meta(BuildingLoader.THEME_CEILING_META):
				var y0 := float(c.get_meta("y0"))
				if y0 < float(loader.levels[i]) + 2.0 or (i + 1 < loader.levels.size() and y0 > float(loader.levels[i + 1])):
					ok_height = false
	check(ok_height, "generated ceilings sit above head height and below the next floor")
	loader.rebuild_slabs()
	check(slab_children(loader, "ceilings").size() > 0, "generated ceilings survive a slab rebuild")
	loader.set_building_theme("default")
	check(slab_children(loader, "ceilings").is_empty(), "default removes generated ceilings")
	holder.queue_free()


func make_main():
	var gs := GDScript.new()
	gs.source_code = "extends \"res://main.gd\"\n\n\nfunc _ready():\n\tpass\n\n\nfunc _unhandled_input(_event):\n\tpass\n"
	gs.reload()
	var m = gs.new()
	root.add_child(m)
	m.add_child(m.building)
	m.add_child(m.boxes)
	m.add_child(m.cam)
	m.menu.visible = false
	check(m.load_building(FileAccess.get_file_as_string(BUILDING)) == "", "main loads %s" % BUILDING)
	m.build_building()
	m.floor_box.max_value = m.levels.size()
	m.floor_box.set_value_no_signal(m.levels.size())
	m.sim_client = SimClientScript.new()
	m.add_child(m.sim_client)
	m.sim_client.setup(m)
	m.show_floors(m.levels.size())
	m.place_camera()
	m.sim_client.on_building_loaded()
	m.sim_client.set_view_active(true)
	m.sim_client.command_hook = record_command
	return m


func env_snapshot(sc) -> Array:
	var out := []
	for env in sc.studio_environments():
		var d := {}
		for p in ENV_PROPS:
			d[p] = env.get(p)
		out.append(d)
	return out


func light_snapshot(sc) -> Array:
	var out := []
	for l in sc.theme_lights():
		out.append([l.light_color, l.light_energy])
	return out


func main_doors_visible(sc, want: bool) -> bool:
	for d in sc.door_animator.doors:
		for key in ["root", "frame", "leaf", "handles"]:
			if d[key].visible != want:
				return false
	return true


func live_walls_use(sc, mat: Material) -> bool:
	for id in sc.slab_loader.wall_nodes:
		for node in sc.slab_loader.wall_nodes[id]:
			if is_instance_valid(node) and node.material_override != mat:
				return false
	return true


func live_slabs(m, list_name: String) -> Array:
	var out := []
	for h in m.get(list_name):
		for c in h.get_children():
			if c is GeometryInstance3D and not c.is_queued_for_deletion():
				out.append(c)
	return out


func test_client_theme(m) -> void:
	var sc = m.sim_client
	var fill_light := DirectionalLight3D.new()
	fill_light.light_energy = 0.5
	fill_light.light_color = Color(0.9, 0.95, 1.0)
	m.add_child(fill_light)
	var env_before := env_snapshot(sc)
	var lights_before := light_snapshot(sc)
	var clear_before: Color = RenderingServer.get_default_clear_color()
	var base_before := [sc.lights.base_ambient_energy, sc.lights.base_fill_energy]
	var ceil_before := {}
	for c in live_slabs(m, "ceilings"):
		ceil_before[c] = c.material_override
	var floor_before := {}
	for c in live_slabs(m, "floors"):
		floor_before[c] = c.material_override
	var ceil_vis := []
	for c in m.ceilings:
		ceil_vis.append(c.visible)
	check(env_before.size() >= 1 and lights_before.size() >= 2, "client sees the environment and directional lights")
	check(sc.building_theme == "default" and live_walls_use(sc, Kit.wall_material()) and main_doors_visible(sc, true), "client starts with plaster walls and visible oak doors")
	sc.state = ""
	sc.on_preset_requested("backrooms")
	check(sc.building_theme == "backrooms" and sc.slab_loader.building_theme == "backrooms", "Backrooms preset switches the live theme")
	check(live_walls_use(sc, Kit.backrooms_wall_material()), "live walls use the wallpaper")
	check(live_slabs(m, "floors").all(func(n): return n.material_override == Kit.backrooms_floor_material()), "live floors use the carpet")
	var cs: Array = live_slabs(m, "ceilings")
	check(cs.size() >= m.levels.size() and cs.all(func(n): return n.material_override == Kit.backrooms_ceiling_material()), "live ceilings use the emissive tile grid (%d)" % cs.size())
	check(cs[0].material_override.emission_enabled and cs[0].material_override.emission_texture != null, "live ceiling emission enabled with texture")
	var cv := []
	for c in m.ceilings:
		cv.append(c.visible)
	check(cv == ceil_vis, "ceiling cutaway visibility untouched by the theme")
	check(sc.door_animator.is_hidden() and main_doors_visible(sc, false), "all live doors hidden")
	var d0: Dictionary = sc.door_animator.doors[0]
	var o: Vector3 = DoorAnimator.door_origin(d0)
	for i in 60:
		sc.door_animator.update(1.0 / 60.0, [o + DoorAnimator.door_normal(d0)])
	check(sc.door_animator.open_amount(0) < 0.001, "door animation paused while hidden")
	var env = sc.lights.env_node.environment
	check(env.fog_enabled and env.fog_density > 0.0 and env.fog_light_color.r > env.fog_light_color.b, "yellow-olive distance fog enabled")
	check(env.ambient_light_color.is_equal_approx(sc.BACKROOMS_AMBIENT) and env.ambient_light_color.r > env.ambient_light_color.b + 0.2, "warm yellow fluorescent ambient light")
	sc.lights._process(0.016)
	check(is_equal_approx(env.ambient_light_energy, sc.BACKROOMS_AMBIENT_ENERGY), "BuildingLights keeps the backrooms ambient energy every frame")
	var warm := true
	for l in sc.theme_lights():
		if not l.light_color.is_equal_approx(sc.BACKROOMS_LIGHT):
			warm = false
	check(warm, "directional lights tinted fluorescent yellow")
	var omni_before: int = m.find_children("*", "OmniLight3D", true, false).size()
	sc.set_building_theme("backrooms")
	check(m.find_children("*", "OmniLight3D", true, false).size() == omni_before, "theme spawns zero point lights")
	sc.on_building_loaded()
	await frames(1)
	check(live_walls_use(sc, Kit.backrooms_wall_material()) and main_doors_visible(sc, false), "rebuilding the building while backrooms is active re-applies the theme")
	check(live_slabs(m, "ceilings").all(func(n): return n.material_override == Kit.backrooms_ceiling_material()), "rebuilt ceilings keep the backrooms tiles")
	var door_nodes := 0
	for lvl in m.level_nodes:
		for c in lvl.get_children():
			if c.has_meta("door_visual") and not c.is_queued_for_deletion():
				door_nodes += 1
	check(door_nodes == sc.door_animator.door_count(), "no duplicate doors after rebuild")
	sc.on_preset_requested("office_fire")
	check(sc.building_theme == "default", "another preset restores the default theme")
	check(live_walls_use(sc, Kit.wall_material()), "plaster walls restored")
	check(main_doors_visible(sc, true) and not sc.door_animator.is_hidden(), "oak doors visible again")
	d0 = sc.door_animator.doors[0]
	o = DoorAnimator.door_origin(d0)
	for i in 60:
		sc.door_animator.update(1.0 / 60.0, [o + DoorAnimator.door_normal(d0)])
	check(rad_to_deg(sc.door_animator.open_amount(0)) > 45.0, "door animation resumes")
	check(env_snapshot(sc) == env_before, "environment restored 100% identically")
	check(light_snapshot(sc) == lights_before, "directional lights restored identically")
	check(RenderingServer.get_default_clear_color() == clear_before, "clear color restored")
	check([sc.lights.base_ambient_energy, sc.lights.base_fill_energy] == base_before, "BuildingLights base energies restored")
	var slab_mat_ok := true
	for c in live_slabs(m, "floors"):
		if c.material_override != sc.slab_loader.slab_material("floors"):
			slab_mat_ok = false
	for c in live_slabs(m, "ceilings"):
		if c.material_override != sc.slab_loader.slab_material("ceilings") or c.has_meta(BuildingLoader.THEME_CEILING_META):
			slab_mat_ok = false
	check(slab_mat_ok, "original floor + ceiling materials restored")
	sc.on_preset_requested("backrooms")
	sc.restart_sim()
	check(sc.building_theme == "default" and env_snapshot(sc) == env_before, "Reset restores the default theme")
	sc.on_preset_requested("backrooms")
	sc.apply_scenario({"props": [], "blocked_exits": [], "time_limit_s": 0.0})
	check(sc.building_theme == "default" and live_walls_use(sc, Kit.wall_material()), "loading a normal scenario restores the default theme")
	sc.state = "running"
	sc.sim_id = 7
	commands.clear()
	sc.on_preset_requested("backrooms")
	check(last_command("apply_preset").get("name", "") == "backrooms" and sc.building_theme == "backrooms", "running client sends apply_preset backrooms")
	sc.on_frame({"sim_id": 7, "theme": "default", "t": 0.0}, PackedFloat32Array())
	check(sc.building_theme == "backrooms", "stale server frame does not flicker the theme during the hold window")
	sc.on_event({"kind": "theme", "name": "default"})
	check(sc.building_theme == "default" and live_walls_use(sc, Kit.wall_material()), "server theme broadcast restores default")
	sc.on_frame({"sim_id": 7, "theme": "backrooms", "t": 0.1}, PackedFloat32Array())
	check(sc.building_theme == "backrooms", "server frame state syncs backrooms to the client")
	sc.on_event({"kind": "theme", "name": "default"})
	sc.state = ""
	check(env_snapshot(sc) == env_before and main_doors_visible(sc, true), "broadcast restore is identical")
	fill_light.queue_free()


func test_ui(m) -> void:
	var sc = m.sim_client
	var hud = sc.hud
	check(HudScript.PRESETS.any(func(p): return p[1] == "backrooms" and p[0] == "Backrooms"), "Classic HUD PRESETS lists Backrooms")
	var b: Button = hud.preset_buttons.get("backrooms")
	check(b != null and b.is_inside_tree(), "Classic HUD Scenario tab has a Backrooms button")
	var found_item := false
	for i in hud.preset_select.item_count:
		if hud.preset_select.get_item_text(i) == "Backrooms":
			found_item = true
	check(found_item, "Classic HUD preset dropdown lists Backrooms")
	var emitted := []
	hud.preset_requested.connect(func(p): emitted.append(p))
	b.pressed.emit()
	check(emitted.has("backrooms") and sc.building_theme == "backrooms", "Classic HUD Backrooms button triggers the preset")
	check(b.text.contains("active"), "Classic HUD button shows the active theme")
	sc.on_preset_requested("timed_evac")
	check(sc.building_theme == "default" and not b.text.contains("active"), "Classic HUD button resets with the theme")
	hud.set_studio_mode(true)
	await frames(2)
	var ch = hud.get_chrome()
	check(ch != null and hud.studio_active(), "Studio chrome mounted")
	var pm: PopupMenu = ch.submenus["PresetsMenu"]
	check(pm.item_count == HudScript.PRESETS.size(), "Studio Presets menu lists %d presets" % HudScript.PRESETS.size())
	var bi: int = ch.backrooms_index()
	check(bi >= 0 and pm.get_item_text(bi) == "Backrooms", "Studio Presets menu has a Backrooms item")
	check(ch.preset_option.get_item_text(bi) == "Backrooms", "Studio scenario dropdown has Backrooms")
	emitted.clear()
	ch.on_menu_id(pm.get_item_id(bi))
	check(emitted.has("backrooms") and sc.building_theme == "backrooms", "Studio menu Backrooms item triggers the preset")
	check(ch.building_theme == "backrooms" and ch.backrooms_button.button_pressed, "Studio Backrooms button reflects the active theme")
	ch.sync_preset_menu()
	check(pm.get_item_text(bi).contains("active"), "Studio menu marks Backrooms active")
	sc.on_preset_requested("blocked_exit")
	ch.sync_preset_menu()
	check(pm.get_item_text(bi) == "Backrooms" and not ch.backrooms_button.button_pressed, "Studio UI resets with the theme")
	emitted.clear()
	check(ch.backrooms_button.is_inside_tree() and ch.backrooms_button.name == "BackroomsPreset", "Studio scenario section has a Backrooms quick button")
	ch.backrooms_button.pressed.emit()
	check(emitted.has("backrooms") and sc.building_theme == "backrooms", "Studio quick button triggers the preset")
	sc.on_preset_requested("office_fire")
	check(sc.building_theme == "default", "UI returns to default")


func test_server_presets() -> void:
	var world_scene: PackedScene = load("res://rl/rl_building.tscn")
	var world = world_scene.instantiate()
	root.add_child(world)
	await process_frame
	paused = false
	check(world.nav != null, "server world built")
	check("backrooms" in WorldScript.SCENARIO_PRESETS, "server preset list includes backrooms")
	check(world.building_theme == "default" and str(world.sim_layout().get("theme", "")) == "default", "server starts in default theme")
	var weights_before: Array = world.knowledge_weights.duplicate()
	world.fire_grid.ignite(world.nav.usable_floors()[0], world.random_spawn_on(world.nav.usable_floors()[0]).position, 1.0)
	var res: Dictionary = world.apply_scenario_preset("backrooms")
	check(bool(res.get("ok", false)) and str(res.get("theme", "")) == "backrooms", "apply_preset backrooms succeeds: %s" % str(res.get("message", "")))
	check(world.building_theme == "backrooms", "server theme is backrooms")
	check(float(world.knowledge_weights[2]) >= 0.9, "unfamiliar ratio >= 0.9 (%.2f)" % float(world.knowledge_weights[2]))
	check(int(world.fire_grid.counts().get("fire", 0)) == 0 and world.user_objects.is_empty(), "hazards and props cleared")
	check(world.controllers.size() > 0, "agents spawned (%d)" % world.controllers.size())
	check(str(world.sim_layout().get("theme", "")) == "backrooms", "init/layout message carries the backrooms theme")
	check(str(world.sim_snapshot().stats.get("theme", "")) == "backrooms", "state frames carry the backrooms theme")
	for pname in ["office_fire", "blocked_exit", "stair_crush", "timed_evac", "furnished_signs"]:
		world.apply_scenario_preset("backrooms")
		var r: Dictionary = world.apply_scenario_preset(pname)
		check(bool(r.get("ok", false)) and world.building_theme == "default", "%s restores the default theme" % pname)
		check(world.knowledge_weights == weights_before, "%s restores the knowledge split" % pname)
		check(str(world.sim_snapshot().stats.get("theme", "")) == "default", "%s broadcasts default in state frames" % pname)
	world.apply_scenario_preset("backrooms")
	world.apply_scenario_preset("no_such_preset")
	check(world.building_theme == "backrooms", "unknown preset leaves the theme alone")
	world.reset_simulation()
	check(world.building_theme == "default" and str(world.sim_layout().get("theme", "")) == "default", "reset restores the default theme")
	world.apply_scenario_preset("backrooms")
	check(world.set_building_theme("default") == "default" and world.knowledge_weights == weights_before, "set_theme default restores weights")
	world.queue_free()
	await process_frame
