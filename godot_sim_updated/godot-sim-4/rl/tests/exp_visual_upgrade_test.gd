extends SceneTree

const BuildingLoader = preload("res://building_loader.gd")
const Kit = preload("res://rl/visual_kit.gd")
const DoorAnimator = preload("res://rl/door_animator.gd")
const SimClientScript = preload("res://rl/sim_client.gd")
const NavGrid = preload("res://rl/nav_grid.gd")
const BUILDING = "res://buildings/1098.json"
const CRIMSON = Color(0.78, 0.12, 0.16)
const WATCHDOG_SECONDS = 240.0

var failures := []
var passes := 0
var started_ms := 0
var finished := false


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


func near(a: Color, b: Color, eps := 0.004) -> bool:
	return absf(a.r - b.r) < eps and absf(a.g - b.g) < eps and absf(a.b - b.b) < eps


func valid_tex(tex) -> bool:
	return tex is Texture2D and tex.get_width() == 512 and tex.get_height() == 512


func colliders_under(node: Node) -> int:
	var n := 0
	if node is CollisionObject3D or node is CollisionShape3D or node is CSGShape3D:
		n += 1
	for c in node.get_children():
		n += colliders_under(c)
	return n


func lights_under(node: Node) -> int:
	var n := 1 if node is Light3D else 0
	for c in node.get_children():
		n += lights_under(c)
	return n


func vertex_count(mesh: Mesh) -> int:
	var total := 0
	for i in mesh.get_surface_count():
		total += (mesh.surface_get_arrays(i)[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	return total


func step(anim, people: Array, seconds: float) -> void:
	var frames := int(ceil(seconds * 60.0))
	for i in frames:
		anim.update(1.0 / 60.0, people)


func run_tests() -> void:
	var t0 := Time.get_ticks_msec()
	test_textures()
	print("PASS 1/5 wall plaster + oak textures load (%d ms)" % (Time.get_ticks_msec() - t0))
	t0 = Time.get_ticks_msec()
	test_walls_and_doors()
	print("PASS 2/5 plaster walls, breach, detailed doors, swing animation (%d ms)" % (Time.get_ticks_msec() - t0))
	t0 = Time.get_ticks_msec()
	var m = make_main()
	test_main_integration(m)
	print("PASS 3/5 live main.gd scene upgrade through sim_client (%d ms)" % (Time.get_ticks_msec() - t0))
	t0 = Time.get_ticks_msec()
	test_props(m.sim_client)
	print("PASS 4/5 chair, table, floor lamp detail + tinting (%d ms)" % (Time.get_ticks_msec() - t0))
	t0 = Time.get_ticks_msec()
	await test_ghosts(m.sim_client)
	print("PASS 5/5 ghost previews (%d ms)" % (Time.get_ticks_msec() - t0))
	finished = true
	if failures.is_empty():
		print("ALL VISUAL UPGRADE TESTS PASSED (%d checks)" % passes)
		quit(0)
	else:
		print("VISUAL UPGRADE TESTS FAILED: %d of %d checks failed" % [failures.size(), failures.size() + passes])
		for f in failures:
			print("  - %s" % f)
		quit(1)


func test_textures() -> void:
	for path in [Kit.WALL_ALBEDO, Kit.WALL_NORMAL, Kit.WOOD_ALBEDO, Kit.WOOD_NORMAL]:
		check(valid_tex(Kit.texture(path)), "%s loads as a 512x512 texture" % path)
	check(Kit.texture(Kit.WALL_ALBEDO) == Kit.texture(Kit.WALL_ALBEDO), "textures are cached and shared")
	var wm: StandardMaterial3D = Kit.wall_material()
	check(wm == Kit.wall_material(), "wall material is a single shared instance")
	check(valid_tex(wm.albedo_texture) and valid_tex(wm.normal_texture), "wall material has plaster albedo + normal textures")
	check(wm.uv1_triplanar == true, "wall material uses uv1_triplanar")
	check(wm.uv1_scale.is_equal_approx(Vector3(0.75, 0.75, 0.75)), "wall uv1_scale is 0.75")
	check(is_equal_approx(wm.roughness, 0.88) and is_equal_approx(wm.metallic, 0.0), "wall roughness 0.88, metallic 0")
	check(wm.normal_enabled and is_equal_approx(wm.normal_scale, 0.55), "wall normal map enabled at 0.55")
	check(near(wm.albedo_color, Color(0.96, 0.96, 0.95)), "wall albedo tint 0.96/0.96/0.95")


func test_walls_and_doors() -> void:
	var loader = BuildingLoader.new()
	check(loader.load_file(BUILDING) == "", "loader parses %s" % BUILDING)
	var holder := Node3D.new()
	root.add_child(holder)
	var vis: Dictionary = loader.build_visuals(holder)
	var wall_ok := true
	var wall_count := 0
	for id in loader.wall_nodes:
		for node in loader.wall_nodes[id]:
			wall_count += 1
			if node.material_override != Kit.wall_material():
				wall_ok = false
	check(wall_count > 100 and wall_ok, "every registered wall node (%d) shares the plaster material" % wall_count)
	var segs: Array = loader.get_wall_segments(0)
	var target: Dictionary = segs[0]
	for seg in segs:
		if bool(seg.is_interior):
			target = seg
			break
	check(loader.breach_wall_segment(int(target.id)), "wall breach still works")
	var node: Node3D = loader.wall_nodes[int(target.id)][0]
	check(not node.visible, "breached wall hidden")
	var rubble: Node3D = loader.rubble_nodes.get(int(target.id))
	var tooth: MeshInstance3D = null
	if rubble != null:
		for c in rubble.get_children():
			if c is MeshInstance3D and str(c.name).begins_with("BrokenEdge"):
				tooth = c
				break
	check(tooth != null and valid_tex(tooth.material_override.albedo_texture) and tooth.material_override.uv1_triplanar, "breached segment edges use the plaster texture")
	check(loader.restore_wall_segment(int(target.id)) and node.visible, "wall restore still works")

	var doors: Array = vis.get("doors", [])
	check(doors.size() >= 10, "detailed doors spawned at doorways (%d)" % doors.size())
	check(doors.size() <= loader.pieces("doors").size(), "door duplicates merged (%d of %d pieces)" % [doors.size(), loader.pieces("doors").size()])
	var levels: Array = vis.levels
	var parts_ok := true
	var leaf_ok := true
	var span_ok := true
	var handle_ok := true
	var collide := 0
	var parent_ok := true
	for d in doors:
		var r: Node3D = d.root
		if not r.get_parent() in levels:
			parent_ok = false
		var frame := r.get_node_or_null("Frame") as MeshInstance3D
		var pivot := r.get_node_or_null("HingePivot") as Node3D
		var leaf := r.get_node_or_null("HingePivot/Leaf") as MeshInstance3D
		var handles := r.get_node_or_null("HingePivot/Handles") as MeshInstance3D
		if frame == null or pivot == null or leaf == null or handles == null:
			parts_ok = false
			continue
		var wood: StandardMaterial3D = leaf.material_override
		if int(leaf.get_meta("panel_count", 0)) != 2 or int(leaf.mesh.get_meta("panel_count", 0)) != 2 or not valid_tex(wood.albedo_texture) or not valid_tex(wood.normal_texture):
			leaf_ok = false
		if not near(wood.albedo_color, Color(0.87, 0.75, 0.58)) or absf(wood.roughness - 0.52) > 0.001:
			leaf_ok = false
		var hm: StandardMaterial3D = handles.material_override
		if not near(hm.albedo_color, Color(0.11, 0.11, 0.12)) or absf(hm.metallic - 0.35) > 0.001 or absf(hm.roughness - 0.42) > 0.001 or int(handles.get_meta("handle_count", 0)) != 2:
			handle_ok = false
		var leaf_box: AABB = leaf.mesh.get_aabb()
		var frame_box: AABB = frame.mesh.get_aabb()
		if leaf_box.size.x < float(d.width) - 0.1 or frame_box.size.x < float(d.width) or frame_box.size.y < float(d.height):
			print("door span mismatch w=%.3f h=%.3f leaf=%s frame=%s" % [float(d.width), float(d.height), str(leaf_box.size), str(frame_box.size)])
			span_ok = false
		collide += colliders_under(pivot)
	check(parent_ok, "doors are attached under their level nodes")
	check(parts_ok, "every door has Frame, HingePivot, Leaf and Handles")
	check(leaf_ok, "leaves are 2-panel light oak with oak albedo + normal textures")
	check(span_ok, "frames span the real doorway width and height, leaves fill the opening")
	check(handle_ok, "matte-black lever handles on both faces")
	check(collide == 0, "zero colliders on swinging leaves (%d)" % collide)
	check(vertex_count(doors[0].leaf.mesh) > 300 and vertex_count(doors[0].frame.mesh) > 150, "leaf and frame are multi-part meshes")
	var shared := {}
	for d in doors:
		shared[d.leaf.mesh] = true
	check(shared.size() < doors.size() or doors.size() < 3, "door leaf meshes are shared between equal doorways (%d unique)" % shared.size())
	var proxies := 0
	var proxy_hidden := true
	for lvl in levels:
		for c in lvl.get_children():
			if c.has_meta("door_proxy"):
				proxies += 1
				if c.visible:
					proxy_hidden = false
	check(proxies > 0 and proxy_hidden, "old solid door boxes hidden (%d)" % proxies)

	var anim = DoorAnimator.new()
	anim.setup(doors)
	var d0: Dictionary = doors[0]
	var o: Vector3 = DoorAnimator.door_origin(d0)
	var n: Vector3 = DoorAnimator.door_normal(d0)
	var person := o + n * 1.0
	step(anim, [person], 1.0)
	var opened := rad_to_deg(anim.open_amount(0))
	check(opened > 45.0 and opened <= 88.5, "door swings open (%.1f deg) when an agent is within 1.8 m" % opened)
	check(float(d0.angle) > 0.0, "door swings away from the approaching side (+Z side -> leaf toward -Z)")
	check(is_equal_approx(d0.pivot.rotation.y, float(d0.angle)), "hinge pivot carries the swing angle")
	var others_closed := true
	for i in range(1, doors.size()):
		if doors[i].root.get_parent() == d0.root.get_parent() and DoorAnimator.door_origin(doors[i]).distance_to(o) > 2.5 and anim.open_amount(i) > 0.01:
			others_closed = false
	check(others_closed, "distant doors stay closed")
	step(anim, [], 0.2)
	check(rad_to_deg(anim.open_amount(0)) > 45.0, "door holds open briefly after the agent clears")
	step(anim, [], 3.0)
	check(rad_to_deg(anim.open_amount(0)) < 2.0, "door swings back shut once clear (%.2f deg)" % rad_to_deg(anim.open_amount(0)))
	step(anim, [o - n * 1.0], 1.0)
	check(float(d0.angle) < deg_to_rad(-45.0), "approach from the other side swings the other way (%.1f deg)" % rad_to_deg(float(d0.angle)))
	step(anim, [], 3.0)
	step(anim, [o + Vector3(0.0, 6.0, 0.0)], 1.0)
	check(anim.open_amount(0) < 0.01, "agent on another floor does not open the door")
	step(anim, [o + Vector3(2.5, 0.0, 0.0)], 1.0)
	check(anim.open_amount(0) < 0.01, "agent beyond 1.8 m does not open the door")
	anim.set_blocked_points([o])
	check(bool(d0.blocked), "door near a blocked exit is marked blocked")
	step(anim, [person], 1.0)
	check(anim.open_amount(0) < 0.01, "blocked exit door stays closed")
	anim.set_blocked_points([])
	step(anim, [person], 1.0)
	check(rad_to_deg(anim.open_amount(0)) > 45.0, "unblocked door opens again")
	var lvl_node: Node3D = d0.root.get_parent()
	lvl_node.visible = false
	check(not d0.leaf.is_visible_in_tree() and not d0.frame.is_visible_in_tree(), "hidden floor hides its doors")
	lvl_node.visible = true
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
	return m


func test_main_integration(m) -> void:
	var sc = m.sim_client
	var anim = sc.door_animator
	check(anim.door_count() > 10, "sim_client builds animated doors for the live scene (%d)" % anim.door_count())
	var walls_ok := true
	for id in sc.slab_loader.wall_nodes:
		for node in sc.slab_loader.wall_nodes[id]:
			if node.material_override != Kit.wall_material():
				walls_ok = false
	check(walls_ok, "main.gd walls restyled with the plaster material")
	var hidden := 0
	var shown := 0
	for lvl in m.level_nodes:
		for c in lvl.get_children():
			if c.has_meta("door_proxy"):
				if c.visible:
					shown += 1
				else:
					hidden += 1
	check(hidden > 0 and shown == 0, "main.gd door boxes replaced by detailed doors (%d hidden)" % hidden)
	var top_door = null
	for d in anim.doors:
		if int(d.level) == m.levels.size() - 1:
			top_door = d
	if m.levels.size() > 1 and top_door != null:
		m.show_floors(1)
		check(not top_door.root.is_visible_in_tree(), "floor cutaway hides upper-floor doors")
		m.show_floors(m.levels.size())
		check(top_door.root.is_visible_in_tree(), "showing all floors reveals doors again")
	var d0: Dictionary = anim.doors[0]
	var o: Vector3 = DoorAnimator.door_origin(d0)
	sc.layout = {"all_exits": [o], "blocked_exits": [0]}
	sc.process_doors(0.016)
	check(bool(d0.blocked), "sim_client marks doors at blocked exits")
	sc.layout = {"all_exits": [o], "blocked_exits": []}
	sc.process_doors(0.016)
	check(not bool(d0.blocked), "sim_client clears blocked flag when exit reopens")
	sc.layout = {}
	sc.process_doors(0.016)
	check(sc.door_people() is Array, "door_people gathers agents + camera")
	sc.on_building_loaded()
	var count := 0
	for lvl in m.level_nodes:
		for c in lvl.get_children():
			if c.has_meta("door_visual") and not c.is_queued_for_deletion():
				count += 1
	check(count == sc.door_animator.door_count(), "rebuilding the building does not duplicate doors (%d)" % count)


func wood_part(node: Node3D) -> MeshInstance3D:
	for c in node.get_children():
		if c is MeshInstance3D:
			return c
	return null


func shade_part(node: Node3D) -> MeshInstance3D:
	for c in node.get_children():
		if c is MeshInstance3D and c.mesh is CylinderMesh and is_equal_approx(c.mesh.height, 0.32):
			return c
	return null


func test_props(sc) -> void:
	sc.state = ""
	sc.apply_floor(0)
	var expect := {"chair": [Color(0.84, 0.65, 0.44), 0.50, 400], "table": [Color(0.86, 0.68, 0.46), 0.48, 250]}
	for kind in expect:
		var node: Node3D = sc.build_prop_node(kind, sc.PROP_SPECS[kind])
		var mi := wood_part(node)
		check(mi != null and mi.mesh is ArrayMesh, "%s builds a merged ArrayMesh" % kind)
		var mat: StandardMaterial3D = mi.material_override
		check(valid_tex(mat.albedo_texture) and valid_tex(mat.normal_texture) and mat.normal_enabled, "%s uses oak albedo + normal textures" % kind)
		check(near(mat.albedo_color, expect[kind][0]) and absf(mat.roughness - float(expect[kind][1])) < 0.001, "%s default warm oak tint + roughness" % kind)
		check(vertex_count(mi.mesh) >= int(expect[kind][2]), "%s is multi-part geometry (%d verts)" % [kind, vertex_count(mi.mesh)])
		check((node.get_meta("prop_parts", []) as Array).size() >= 5, "%s lists its parts" % kind)
		var box: AABB = mi.mesh.get_aabb()
		var size: Vector3 = sc.PROP_SPECS[kind]
		check(box.size.x <= size.x + 0.01 and box.size.y <= size.y + 0.01 and box.size.z <= size.z + 0.01 and box.size.y > size.y * 0.9, "%s geometry fits its box footprint %s" % [kind, str(box.size)])
		check(colliders_under(node) == 0, "%s visual has no trimesh/physics colliders" % kind)
		sc.apply_prop_color(node, kind, CRIMSON)
		var tinted: StandardMaterial3D = wood_part(node).material_override
		check(near(tinted.albedo_color, CRIMSON) and valid_tex(tinted.albedo_texture), "%s custom color tints the wood cleanly" % kind)
		check(near(Kit.wood_material("ChairOak" if kind == "chair" else "TableOak", Color.WHITE, 0.5).albedo_color, expect[kind][0]), "%s shared oak material untouched by tint" % kind)
		sc.apply_prop_color(node, kind, null)
		check(near(wood_part(node).material_override.albedo_color, expect[kind][0]), "%s default restores oak" % kind)
		node.free()
	var lamp: Node3D = sc.build_prop_node("lamp", sc.PROP_SPECS.lamp)
	var brass := wood_part(lamp)
	var shade := shade_part(lamp)
	check(brass != null and brass.mesh is ArrayMesh and vertex_count(brass.mesh) > 500, "lamp has a multi-part brass base + stepped pole + pull chain")
	var bm: StandardMaterial3D = brass.material_override
	check(near(bm.albedo_color, Color(0.83, 0.68, 0.34)) and is_equal_approx(bm.metallic, 0.85) and is_equal_approx(bm.roughness, 0.28), "brushed brass material")
	check(shade != null and shade.mesh.top_radius < shade.mesh.bottom_radius, "tapered drum shade (height 0.32)")
	var shm: StandardMaterial3D = shade.material_override
	check(near(shm.albedo_color, Color(0.97, 0.96, 0.93)) and shm.emission_enabled, "warm white linen shade with soft emissive glow")
	check(lights_under(lamp) == 0, "lamp has zero point lights")
	check(colliders_under(lamp) == 0, "lamp visual has no colliders")
	var chain_ok := false
	var arrays: Array = brass.mesh.surface_get_arrays(0)
	var shade_bottom := shade.position.y - 0.16
	for v in arrays[Mesh.ARRAY_VERTEX]:
		if v.y < shade_bottom - 0.05 and v.y > shade_bottom - 0.14 and absf(v.x - 0.028) < 0.01:
			chain_ok = true
			break
	check(chain_ok, "pull chain hangs just under the shade")
	sc.apply_prop_color(lamp, "lamp", CRIMSON)
	check(near(shade_part(lamp).material_override.albedo_color, CRIMSON) and near(wood_part(lamp).material_override.albedo_color, Color(0.83, 0.68, 0.34)), "lamp custom color tints only the shade")
	sc.apply_prop_color(lamp, "lamp", null)
	check(near(shade_part(lamp).material_override.albedo_color, Color(0.97, 0.96, 0.93)), "lamp default restores linen")
	lamp.free()
	sc.clear_private()
	for kind in ["table", "chair", "lamp"]:
		var id: String = sc.add_private_prop(kind, Vector3(0.0, sc.floor_height(0) + sc.PROP_SPECS[kind].y * 0.5, 0.0))
		var poly: PackedVector2Array = NavGrid.object_polygon(sc.private[id].pos, sc.private[id].size, 0.0)
		check(poly.size() == 4, "%s keeps a simple box collider footprint" % kind)
		sc.set_object_color(id, CRIMSON)
		check(near(sc.prop_primary_color(id), CRIMSON), "%s prop_primary_color reports custom tint" % kind)
		sc.set_object_color(id, null)
		var want: Color = Color(0.97, 0.96, 0.93) if kind == "lamp" else Kit.TABLE_WOOD_TINT if kind == "table" else Kit.CHAIR_WOOD_TINT
		check(near(sc.prop_primary_color(id), want), "%s prop_primary_color reports default %s" % [kind, str(sc.prop_primary_color(id))])
	sc.clear_private()


func test_ghosts(sc) -> void:
	for kind in ["table", "chair", "lamp"]:
		sc.select_object("")
		sc.prop_color_custom = true
		sc.prop_color = CRIMSON
		check(sc.begin_prop_placement(kind), "begin placing %s" % kind)
		sc.prop_ghost_ok = true
		sc.refresh_prop_ghost_paint()
		var all_tinted := true
		var parts := 0
		for c in sc.prop_ghost.get_children():
			if c is MeshInstance3D:
				parts += 1
				if not near(c.material_override.albedo_color, CRIMSON) or c.material_override.albedo_color.a >= 1.0:
					all_tinted = false
		check(parts >= 1 and all_tinted, "%s ghost preview builds the detailed mesh and tints it" % kind)
		sc.cancel_prop_placement(false)
		await process_frame
	sc.prop_color_custom = false
