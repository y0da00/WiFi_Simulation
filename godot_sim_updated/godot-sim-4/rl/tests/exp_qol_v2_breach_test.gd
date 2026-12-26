extends SceneTree

const BuildingLoader = preload("res://building_loader.gd")
const SimClientScript = preload("res://rl/sim_client.gd")
const HudScript = preload("res://rl/rl_hud.gd")
const EvacMetrics = preload("res://rl/evac_metrics.gd")
const EvacReplay = preload("res://rl/evac_replay.gd")
const EvacMinimap = preload("res://rl/evac_minimap.gd")
const ControllerScript = preload("res://rl/rl_controller.gd")
const SimWire = preload("res://rl/sim_wire.gd")
const BUILDING = "res://buildings/1098.json"
const WATCHDOG_SECONDS = 420.0
const SIZES = [Vector2(1280, 720), Vector2(1600, 900), Vector2(1920, 1080), Vector2(2560, 1440)]
const LONG_HINT = "Breach Wall on floor 1:  hover a wall  |  LMB breach  |  RMB / Esc / B exit"
const SCENARIO_NAME = "v2_breach_test_scenario"
const EXPECTED_OBS = 274

var failures := []
var passes := 0
var started_ms := 0
var finished := false
var commands := []
var sim_id := 21
var world
var host
var link
var wall_pick := {}
var created_files := []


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


func near(a: float, b: float, eps := 0.0001) -> bool:
	return absf(a - b) <= eps


func record_command(name: String, payload: Dictionary) -> void:
	commands.append({"name": name, "payload": payload.duplicate(true)})


func last_command(name: String) -> Dictionary:
	for i in range(commands.size() - 1, -1, -1):
		if commands[i].name == name:
			return commands[i].payload
	return {}


func count_commands(name: String) -> int:
	var n := 0
	for c in commands:
		if c.name == name:
			n += 1
	return n


func frames(n: int) -> void:
	for _i in n:
		await process_frame


func wait_until(cond: Callable, ms := 4000) -> bool:
	var t0 := Time.get_ticks_msec()
	while not bool(cond.call()):
		if Time.get_ticks_msec() - t0 > ms:
			return false
		await process_frame
	return true


func mouse_button(pos: Vector2, pressed: bool, button := MOUSE_BUTTON_LEFT) -> InputEventMouseButton:
	var ev := InputEventMouseButton.new()
	ev.button_index = button
	ev.pressed = pressed
	ev.position = pos
	return ev


func mouse_motion(pos: Vector2) -> InputEventMouseMotion:
	var ev := InputEventMouseMotion.new()
	ev.position = pos
	return ev


func key_event(keycode: Key) -> InputEventKey:
	var ev := InputEventKey.new()
	ev.keycode = keycode
	ev.physical_keycode = keycode
	ev.pressed = true
	return ev


func find_buttons(node: Node) -> Array:
	var out := []
	for c in node.get_children():
		if c is Button:
			out.append(c)
		out.append_array(find_buttons(c))
	return out


func button_named(node: Node, text: String) -> Button:
	for b in find_buttons(node):
		if b.text == text:
			return b
	return null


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
	var err = m.load_building(FileAccess.get_file_as_string(BUILDING))
	check(err == "", "main loads %s" % BUILDING)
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


func make_world():
	var gs := GDScript.new()
	gs.source_code = "extends \"res://rl/rl_world.gd\"\n\n\nfunc _ready():\n\tpass\n"
	gs.reload()
	var w = gs.new()
	var sync_node := Node.new()
	sync_node.name = "Sync"
	w.add_child(sync_node)
	root.add_child(w)
	w.headless = true
	w.multifloor_mode = 1
	w.building_pool = [BUILDING]
	w.rng.seed = 7
	var err: String = w.build_world(true)
	check(err == "", "server world builds %s (%s)" % [BUILDING, err])
	return w


func make_host():
	var gs := GDScript.new()
	gs.source_code = "extends \"res://rl/sim_host.gd\"\n\nvar sent := []\nvar notified := []\n\n\nfunc send(s: Dictionary, message: Dictionary) -> void:\n\tsent.append(message)\n\n\nfunc notify(peer: int, info: Dictionary) -> void:\n\tnotified.append(info)\n"
	gs.reload()
	var h = gs.new()
	h.sessions[42] = {"peer": 42, "sim_id": sim_id, "stream": null, "private": {}, "sent_mark": -1, "follow_scene": false, "layout": {}}
	return h


func make_link(w):
	var gs := GDScript.new()
	gs.source_code = "extends \"res://rl/sim_link.gd\"\n\nvar sent := []\n\n\nfunc send(message: Dictionary) -> void:\n\tsent.append(message)\n"
	gs.reload()
	var l = gs.new()
	l.world = w
	return l


func relay_to_server(sc) -> int:
	var relayed := 0
	for c in commands:
		if c.name in ["breach_wall", "restore_wall", "restore_walls", "set_breached_walls"]:
			host.command(42, c.name, c.payload)
			relayed += 1
	commands.clear()
	for msg in host.sent:
		link.handle(msg)
	host.sent.clear()
	for msg in link.sent:
		host.handle(host.sessions[42], msg)
	link.sent.clear()
	for info in host.notified:
		sc.on_event(info)
	host.notified.clear()
	return relayed


func run_tests() -> void:
	await process_frame
	test_loader_registry()
	world = make_world()
	host = make_host()
	link = make_link(world)
	await physics_frame
	await physics_frame
	await test_server_breach()
	var m = make_main()
	await frames(2)
	await test_client_breach(m)
	await test_timeline(m)
	await test_minimap(m)
	await test_scenario_and_export(m)
	await test_exit_sign_token()
	await test_layout_v2(m)
	await test_studio(m)
	cleanup_files()
	m.sim_client.clear()
	m.queue_free()
	host.sessions.clear()
	host.free()
	link.free()
	world.queue_free()
	await frames(3)
	finished = true
	if failures.is_empty():
		print("ALL QOL V2 BREACH TESTS PASSED (%d checks)" % passes)
		quit(0)
	else:
		print("QOL V2 BREACH TESTS FAILED: %d of %d checks failed" % [failures.size(), failures.size() + passes])
		for f in failures:
			print("  - %s" % f)
		quit(1)


func cleanup_files() -> void:
	for path in created_files:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)


func visible_wall_nodes(loader, floor_index: int) -> int:
	var n := 0
	for id in loader.wall_nodes:
		var seg: Dictionary = loader.get_wall_segment(id)
		if int(seg.floor) != floor_index:
			continue
		for node in loader.wall_nodes[id]:
			if is_instance_valid(node) and node.visible:
				n += 1
	return n


func test_loader_registry() -> void:
	var loader = BuildingLoader.new()
	check(loader.load_file(BUILDING) == "", "loader parses %s" % BUILDING)
	var holder := Node3D.new()
	root.add_child(holder)
	var vis: Dictionary = loader.build_visuals(holder)
	var raw_walls: int = loader.pieces("walls").size()
	var segs: Array = loader.get_wall_segments(-1)
	check(loader.wall_segment_count() == raw_walls and segs.size() > 100, "registry indexes every wall piece (%d of %d)" % [segs.size(), raw_walls])
	var keys_ok := true
	var floors_ok := true
	var shape_ok := true
	var interior := 0
	var exterior := 0
	for seg in segs:
		for k in ["id", "wall_seg_id", "floor", "p0", "p1", "thickness", "height", "is_interior", "breached"]:
			if not seg.has(k):
				keys_ok = false
		if int(seg.floor) < 0 or int(seg.floor) >= loader.levels.size():
			floors_ok = false
		if float(seg.thickness) <= 0.0 or float(seg.height) <= 0.0 or seg.p0.distance_to(seg.p1) <= 0.01:
			shape_ok = false
		if bool(seg.is_interior):
			interior += 1
		else:
			exterior += 1
	check(keys_ok, "segments expose wall_seg_id, floor, p0, p1, thickness, height, is_interior")
	check(floors_ok and shape_ok, "segment floors and dimensions are valid")
	check(interior > 0 and exterior > 0, "interior (%d) and exterior (%d) walls are classified" % [interior, exterior])
	var per_floor_ok := true
	for fi in loader.levels.size():
		for seg in loader.get_wall_segments(fi):
			if int(seg.floor) != fi:
				per_floor_ok = false
	check(per_floor_ok and not loader.get_wall_segments(0).is_empty(), "get_wall_segments(floor) filters by floor")
	var tagged := 0
	var meta_ok := true
	for seg in segs:
		var nodes: Array = loader.wall_nodes.get(seg.id, [])
		if nodes.is_empty():
			continue
		tagged += 1
		var node: Node = nodes[0]
		if int(node.get_meta("wall_seg_id", -1)) != int(seg.id) or int(node.get_meta("floor", -1)) != int(seg.floor) or not node.has_meta("p0") or not node.has_meta("p1") or not node.has_meta("thickness") or not node.has_meta("height") or not node.has_meta("is_interior"):
			meta_ok = false
	check(tagged == segs.size(), "every wall mesh is tagged with its segment (%d / %d)" % [tagged, segs.size()])
	check(meta_ok, "wall meshes carry wall_seg_id / floor / p0 / p1 / thickness / height / is_interior metadata")
	var target: Dictionary = {}
	for seg in loader.get_wall_segments(0):
		if bool(seg.is_interior) and seg.p0.distance_to(seg.p1) > 1.5 and loader.wall_group(seg.id).size() == 1:
			target = seg
			break
	check(not target.is_empty(), "found an interior single wall on floor 1")
	if target.is_empty():
		holder.queue_free()
		return
	var mid: Vector2 = (target.p0 + target.p1) * 0.5
	check(loader.find_wall_segment_near(Vector3(mid.x, 1.0, mid.y), 0, 0.3) == int(target.id), "find_wall_segment_near returns the segment under a point")
	check(loader.find_wall_segment_near(mid + Vector2(500.0, 500.0), 0, 0.6) == -1, "find_wall_segment_near returns -1 far from walls")
	var before := visible_wall_nodes(loader, 0)
	var stairs_before: Dictionary = loader.apply_stair_openings(loader.plan_stairs())
	check(loader.breach_wall_segment(int(target.id)), "breach_wall_segment succeeds")
	check(not loader.breach_wall_segment(int(target.id)), "breaching twice is refused")
	var node: Node3D = loader.wall_nodes[int(target.id)][0]
	check(not node.visible, "breached wall mesh is hidden")
	check(visible_wall_nodes(loader, 0) == before - 1, "only that segment disappears, the rest of the floor stays intact (%d -> %d)" % [before, visible_wall_nodes(loader, 0)])
	var rubble: Node3D = loader.rubble_nodes.get(int(target.id))
	check(rubble != null and rubble.get_parent() == node.get_parent() and rubble.has_meta("wall_rubble"), "rubble scatter is parented beside the opening")
	var mmi: MultiMeshInstance3D = rubble.get_node_or_null("RubbleScatter") if rubble != null else null
	check(mmi != null and mmi.multimesh.instance_count >= 6, "low rubble scatter MultiMesh has chunks")
	var edges := 0
	if rubble != null:
		for c in rubble.get_children():
			if c is MeshInstance3D and str(c.name).begins_with("BrokenEdge"):
				edges += 1
	check(edges == BuildingLoader.EDGE_TEETH * 2, "broken-edge teeth at both ends of the gap (%d)" % edges)
	var stairs_mid: Dictionary = loader.apply_stair_openings(loader.plan_stairs())
	check(int(stairs_mid.carved) == int(stairs_before.carved) and int(stairs_mid.carved) > 0, "carved stairwell openings are preserved (%d slabs)" % int(stairs_mid.carved))
	check(loader.get_wall_segments(0).filter(func(s): return bool(s.breached)).size() == 1, "registry reports the breached flag")
	var restored: Array = loader.restore_all_walls()
	check(restored == [int(target.id)] and node.visible and loader.rubble_count() == 0, "restore_all_walls shows the mesh and drops the rubble")
	check(not is_instance_valid(rubble) or rubble.is_queued_for_deletion() or rubble.get_parent() == null, "rubble node detached on restore")
	check(visible_wall_nodes(loader, 0) == before, "every wall visible again after restore")
	check(loader.breach_wall_segment(int(target.id)) and loader.restore_wall_segment(int(target.id)) and loader.breached_wall_ids().is_empty(), "restore_wall_segment restores a single segment")
	check(vis.levels.size() == loader.levels.size(), "visual levels built")
	holder.queue_free()
	print("PASS 1a/8 wall segment registry: %d segments tagged, breach hides one mesh + spawns rubble, restore is clean" % segs.size())


func pick_isolated_wall(w) -> Dictionary:
	var g = w.nav.floors[w.nav.ground]
	var best := {}
	var best_gap := 0.0
	for seg in w.loader.get_wall_segments(w.nav.ground):
		if not bool(seg.is_interior) or seg.p0.distance_to(seg.p1) < 1.2:
			continue
		var mid: Vector2 = (seg.p0 + seg.p1) * 0.5
		var n: Vector2 = (seg.p1 - seg.p0).normalized().orthogonal()
		var a: Vector2 = mid + n * (float(seg.thickness) * 0.5 + 0.45)
		var b: Vector2 = mid - n * (float(seg.thickness) * 0.5 + 0.45)
		var da: float = w.nav.distance_at(g, a)
		var db: float = w.nav.distance_at(g, b)
		if da == INF or db == INF:
			continue
		var group: Array = w.loader.wall_group(seg.id)
		var clean := true
		for i in g.solid_polys.size():
			if g.solid_wall_ids[i] in group:
				continue
			if not Geometry2D.intersect_polyline_with_polygon(PackedVector2Array([a, b]), g.solid_polys[i]).is_empty():
				clean = false
				break
		if clean and absf(da - db) > best_gap:
			best_gap = absf(da - db)
			best = {"seg": seg, "a": a if da > db else b, "b": b if da > db else a, "far": maxf(da, db), "near": minf(da, db), "group": group}
	return best


func ray_blocked(w, a: Vector2, b: Vector2, fi: int) -> bool:
	var y: float = w.nav.floors[fi].y + 1.0
	var q := PhysicsRayQueryParameters3D.create(Vector3(a.x, y, a.y), Vector3(b.x, y, b.y), w.wall_mask(fi))
	return not w.get_world_3d().direct_space_state.intersect_ray(q).is_empty()


func route_crosses(points: PackedVector2Array, p0: Vector2, p1: Vector2) -> bool:
	for i in range(1, points.size()):
		if Geometry2D.segment_intersects_segment(points[i - 1], points[i], p0, p1) != null:
			return true
	return false


func test_server_breach() -> void:
	var w = world
	wall_pick = pick_isolated_wall(w)
	check(not wall_pick.is_empty(), "found an isolated interior wall separating two long routes")
	if wall_pick.is_empty():
		return
	var seg: Dictionary = wall_pick.seg
	var fi: int = w.nav.ground
	var g = w.nav.floors[fi]
	var raw_before: PackedByteArray = g.raw.duplicate()
	var free_before: PackedByteArray = g.free.duplicate()
	var dist_before: PackedFloat32Array = g.distance.duplicate()
	var shapes: Array = w.loader.wall_colliders.get(int(seg.id), [])
	check(not shapes.is_empty() and not shapes[0].disabled, "server wall colliders are tagged by segment")
	var total_shapes := 0
	for id in w.loader.wall_colliders:
		total_shapes += w.loader.wall_colliders[id].size()
	check(ray_blocked(w, wall_pick.a, wall_pick.b, fi), "the wall blocks a physics ray before the breach")
	check(not w.nav.line_clear(g, wall_pick.a, wall_pick.b), "nav grid line is blocked before the breach")
	host.command(42, "breach_wall", {"id": int(seg.id)})
	check(host.sent.size() == 1 and host.sent[0].type == "breach_wall" and int(host.sent[0].id) == int(seg.id), "sim_host forwards breach_wall to the worker")
	link.handle(host.sent[0])
	host.sent.clear()
	check(link.sent.size() == 1 and link.sent[0].type == "walls_updated" and bool(link.sent[0].ok), "sim_link answers with walls_updated")
	var breached: Array = link.sent[0].breached if link.sent.size() > 0 else []
	check(int(seg.id) in breached and breached == w.breached_wall_ids(), "walls_updated broadcasts the breached ids %s" % str(breached))
	host.handle(host.sessions[42], link.sent[0])
	link.sent.clear()
	check(host.notified.size() == 1 and host.notified[0].kind == "walls_updated" and int(host.notified[0].sim_id) == sim_id, "sim_host relays walls_updated to the client")
	host.notified.clear()
	var disabled := 0
	var still := 0
	for id in w.loader.wall_colliders:
		for sh in w.loader.wall_colliders[id]:
			if sh.disabled:
				disabled += 1
			else:
				still += 1
	var expected_off := 0
	for gid in wall_pick.group:
		expected_off += w.loader.wall_colliders.get(gid, []).size()
	check(shapes[0].disabled and disabled == expected_off and still == total_shapes - expected_off and disabled >= 1, "only the breached segment colliders are disabled (%d of %d)" % [disabled, total_shapes])
	await physics_frame
	await physics_frame
	check(not ray_blocked(w, wall_pick.a, wall_pick.b, fi), "physics ray passes through the breach")
	var opened := 0
	for i in g.raw.size():
		if raw_before[i] == 1 and g.raw[i] == 0:
			opened += 1
	check(opened > 10, "nav grid opened walkable cells across the gap (%d)" % opened)
	check(w.nav.line_clear(g, wall_pick.a, wall_pick.b), "nav grid line crosses the gap after the breach")
	var far_after: float = w.nav.distance_at(g, wall_pick.a)
	check(far_after < float(wall_pick.far) - 1.0 and far_after <= float(wall_pick.near) + 2.5, "distance field recomputed: far side %.2f -> %.2f (near side %.2f)" % [float(wall_pick.far), far_after, float(wall_pick.near)])
	var path: PackedVector2Array = w.nav.route(g, wall_pick.a, 600)
	check(route_crosses(path, seg.p0, seg.p1), "agents' route now goes through the breached wall")
	check(g.component[w.nav.cell_at(wall_pick.a)] == g.component[w.nav.cell_at(wall_pick.b)], "connectivity relabelled: both sides share a component")
	host.command(42, "restore_walls", {})
	link.handle(host.sent[0])
	host.sent.clear()
	check(link.sent.size() == 1 and link.sent[0].breached.is_empty(), "restore_walls clears every breach on the server")
	link.sent.clear()
	check(g.raw == raw_before and g.free == free_before, "nav grid cells restored exactly")
	check(g.distance == dist_before, "distance field restored exactly")
	check(not shapes[0].disabled, "colliders re-enabled on restore")
	await physics_frame
	await physics_frame
	check(ray_blocked(w, wall_pick.a, wall_pick.b, fi), "the wall blocks the ray again after restore")
	link.handle({"type": "breach_wall", "id": int(seg.id)})
	link.sent.clear()
	link.handle({"type": "reset"})
	var reset_walls := false
	for msg in link.sent:
		if msg.type == "walls_updated" and msg.breached.is_empty():
			reset_walls = true
	link.sent.clear()
	check(reset_walls and w.breached_wall_ids().is_empty() and g.distance == dist_before, "Reset restores walls, nav cells and distances")
	print("PASS 1b/8 server breach: colliders off, %d nav cells opened, distance %.1f m -> %.1f m, route through the gap, exact restore" % [opened, float(wall_pick.far), far_after])


func look_at_point(m, p: Vector3) -> Vector2:
	var cam = m.cam
	cam.cancel_fly()
	cam.top_down = false
	cam.following = false
	cam.target = null
	cam.pivot = p
	cam.yaw = 20.0
	cam.pitch = -62.0
	cam.distance = 9.0
	cam.apply_transform()
	return cam.unproject_position(p)


func test_client_breach(m) -> void:
	var sc = m.sim_client
	var hud = sc.hud
	var loader = sc.slab_loader
	check(loader != null and loader.wall_nodes.size() == loader.get_wall_segments(-1).size(), "client tags every main.gd wall mesh (%d)" % (loader.wall_nodes.size() if loader != null else 0))
	if wall_pick.is_empty() or loader == null:
		return
	sc.state = "running"
	sc.sim_id = sim_id
	sc.begin_run()
	commands.clear()
	var seg: Dictionary = wall_pick.seg
	var server_seg: Dictionary = world.loader.get_wall_segment(int(seg.id))
	var client_seg: Dictionary = loader.get_wall_segment(int(seg.id))
	check(client_seg.p0.distance_to(server_seg.p0) < 0.001 and client_seg.p1.distance_to(server_seg.p1) < 0.001 and int(client_seg.floor) == int(server_seg.floor), "client and server share wall segment ids")
	var fi := int(seg.floor)
	sc.apply_floor(fi)
	await frames(1)
	hud.open_tab("Hazards")
	var b_breach := button_named(hud.tab_pages[3], "Breach Wall")
	var b_restore := button_named(hud.tab_pages[3], "Restore Walls")
	check(b_breach != null and b_restore != null and b_breach == hud.btn_breach, "Hazards tab has Breach Wall and Restore Walls buttons")
	b_breach.pressed.emit()
	check(sc.breach_mode and hud.btn_breach.theme_type_variation == "ToolActive" and hud.hint_panel.visible, "Breach Wall enters breach mode with a hint")
	var mid: Vector2 = (seg.p0 + seg.p1) * 0.5
	var screen := look_at_point(m, Vector3(mid.x, sc.floor_height(fi) + 1.2, mid.y))
	await process_frame
	m.cam.apply_transform()
	screen = m.cam.unproject_position(Vector3(mid.x, sc.floor_height(fi) + 1.2, mid.y))
	sc.handle_world_input(mouse_motion(screen))
	check(sc.breach_hover in wall_pick.group and sc.breach_highlight.visible, "hovering highlights the wall segment (%d)" % sc.breach_hover)
	check(hud.hint.text.contains("Wall segment") and hud.hint.text.contains("LMB breach"), "hover feedback in the hint bar (%s)" % hud.hint.text)
	var level: Node = loader.wall_nodes[int(seg.id)][0].get_parent()
	var handled: bool = sc.handle_world_input(mouse_button(screen, true))
	check(handled and loader.is_wall_breached(int(seg.id)), "clicking breaches the hovered wall")
	check(hud.toast.text.begins_with("Breached wall"), "breach toast shown (%s)" % hud.toast.text)
	check(not loader.wall_nodes[int(seg.id)][0].visible and loader.rubble_count() == 1, "client mesh hidden and rubble spawned")
	var rubble: Node = loader.rubble_nodes.values()[0] if loader.rubble_count() > 0 else null
	check(rubble != null and rubble.get_parent() == level, "rubble parented to the floor's level node (follows the cutaway)")
	check(count_commands("breach_wall") == 1, "client sends breach_wall to the server")
	check(hud.breach_count == 1 and hud.btn_restore_walls.theme_type_variation == "ToolGood", "Hazards tab shows 1 breached segment")
	var relayed := relay_to_server(sc)
	check(relayed == 1 and world.breached_wall_ids() == loader.breached_wall_ids() and not loader.breached_wall_ids().is_empty(), "client and server breached ids match %s" % str(world.breached_wall_ids()))
	var cs: Dictionary = sc.apply_stair_openings()
	check(int(cs.get("carved", 0)) > 0, "client stairwell openings still carved (%d)" % int(cs.get("carved", 0)))
	var ceil_before: bool = m.ceilings[0].visible
	sc.toggle_ceilings()
	check(m.ceilings[0].visible != ceil_before and hud.btn_ceilings.text.begins_with("Ceilings: %s" % ("ON" if not ceil_before else "OFF")), "C ceiling toggle still works with breaches")
	sc.toggle_ceilings()
	check(m.ceilings[0].visible == ceil_before, "C ceiling toggle restores")
	sc.handle_world_input(key_event(KEY_ESCAPE))
	check(not sc.breach_mode and not sc.breach_highlight.visible and not hud.hint_panel.visible, "Esc leaves breach mode")
	sc.handle_input(key_event(KEY_B))
	check(sc.breach_mode, "B toggles breach mode on")
	sc.handle_input(key_event(KEY_B))
	check(not sc.breach_mode, "B toggles breach mode off")
	b_restore.pressed.emit()
	check(count_commands("restore_walls") == 1 and loader.breached_wall_ids().is_empty() and loader.rubble_count() == 0 and loader.wall_nodes[int(seg.id)][0].visible, "Restore Walls rebuilds the mesh and removes rubble")
	relay_to_server(sc)
	check(world.breached_wall_ids().is_empty(), "server restored too")
	sc.breach_wall(int(seg.id))
	relay_to_server(sc)
	check(not world.breached_wall_ids().is_empty(), "breach again before reset")
	sc.restart_sim()
	check(loader.breached_wall_ids().is_empty() and count_commands("reset") == 1, "Reset restores client walls immediately")
	commands.clear()
	world.reset_simulation()
	sc.on_event({"kind": "walls_updated", "ok": true, "breached": world.breached_wall_ids(), "sim_id": sim_id})
	check(world.breached_wall_ids().is_empty() and loader.breached_wall_ids().is_empty(), "client and server agree after reset")
	world.breach_wall(int(seg.id))
	sc.on_event({"kind": "walls_updated", "ok": true, "breached": world.breached_wall_ids(), "sim_id": sim_id})
	check(loader.breached_wall_ids() == world.breached_wall_ids() and loader.rubble_count() == 1, "server-initiated breach broadcast is mirrored on the client")
	world.restore_walls()
	sc.on_event({"kind": "walls_updated", "ok": true, "breached": [], "sim_id": sim_id})
	check(loader.rubble_count() == 0 and loader.breached_wall_ids().is_empty(), "server restore broadcast clears client rubble")
	if hud.tools_expanded:
		hud.toggle_tools()
	sc.apply_floor(m.levels.size() - 1)
	print("PASS 2/8 client breach tool: hover + click breach, rubble, server sync, Restore Walls & Reset restore")


func agent_row(slot: int, p: Vector2, fi: int, flags := 0, state := SimWire.STATE_MOVING) -> Dictionary:
	return {"slot": slot, "p": p, "floor": fi, "flags": flags, "state": state}


func pack_rows(m, rows: Array) -> PackedFloat32Array:
	var data := PackedFloat32Array()
	for row in rows:
		var r := PackedFloat32Array()
		r.resize(SimWire.AGENT_STRIDE)
		var p: Vector2 = row.p
		r[SimWire.I_SLOT] = row.slot
		r[SimWire.I_X] = p.x
		r[SimWire.I_Y] = float(m.levels[row.floor]) + 0.9
		r[SimWire.I_Z] = p.y
		r[SimWire.I_YAW] = 0.3 * float(row.slot)
		r[SimWire.I_FLOOR] = row.floor
		r[SimWire.I_SPEED] = 1.2
		r[SimWire.I_STAMINA] = 0.8
		r[SimWire.I_STATE] = row.state
		r[SimWire.I_FLAGS] = row.flags
		r[SimWire.I_KNOWLEDGE] = 1
		r[SimWire.I_WALK] = 1.4
		r[SimWire.I_OBJECT_RAY] = -1.0
		data.append_array(r)
	return data


func walk_rows(sc, t: float) -> Array:
	var a0: Vector2 = sc.floor_anchor(0)
	var a1: Vector2 = sc.floor_anchor(1)
	var evac := SimWire.FLAG_EVACUATED | SimWire.FLAG_RETIRED
	return [agent_row(0, a0 + Vector2(0.2 * t, 0.0), 0), agent_row(1, a1 + Vector2(0.0, 0.15 * t), 1),
		agent_row(2, a0 + Vector2(0.0, 1.0), 0, evac if t >= 6.0 else 0, SimWire.STATE_EVACUATED if t >= 6.0 else SimWire.STATE_MOVING)]


func walk_stats(t: float) -> Dictionary:
	return {"sim_id": sim_id, "t": t, "agents": 3, "active": 2 if t >= 6.0 else 3, "evacuated": 1 if t >= 6.0 else 0, "paused": false, "speed": 1.0,
		"attention": {"slot": 0, "origin": [t, 1.0, 0.0], "links": [[t, 1.0, 1.0, 0.6, 3], [1.0, 1.0, t, 0.4, 0]]},
		"fire_cells": [[0, 1.0 + t, 0.0, 2.0, 0.8, 0.5]], "time_limit_s": 0.0}


func test_timeline(m) -> void:
	var sc = m.sim_client
	var hud = sc.hud
	var rb = EvacReplay.new()
	check(rb.capacity == 1200 and near(rb.sample_seconds, 0.25), "replay ring buffer: 1200 keyframes at 4 Hz (5 minutes)")
	for i in 1300:
		var st := {"t": float(i) * 0.25, "agents": 0}
		rb.record_frame(EvacReplay.make_snapshot(st, PackedFloat32Array()))
	check(rb.get_frame_count() == 1200 and near(rb.first_time(), 25.0) and near(rb.last_time(), 324.75) and near(rb.get_duration(), 299.75), "ring buffer keeps the newest 1200 frames (%.2f..%.2f)" % [rb.first_time(), rb.last_time()])
	check(not rb.record_frame(EvacReplay.make_snapshot({"t": 324.8}, PackedFloat32Array())), "samples closer than 0.25 s are skipped")
	rb.clear()
	check(rb.get_frame_count() == 0 and rb.get_duration() == 0.0 and rb.get_frame(0).is_empty(), "clear() empties the recorder")
	sc.state = "running"
	sc.sim_id = sim_id
	sc.begin_run()
	commands.clear()
	check(not hud.timeline_panel.visible, "timeline hidden before any frame")
	for i in 241:
		var t := float(i) * 0.05
		sc.on_frame(walk_stats(t), pack_rows(m, walk_rows(sc, t)))
	var rep = sc.replay
	check(rep.get_frame_count() == 49 and near(rep.get_duration(), 12.0, 0.001), "recorded 49 keyframes over 12 s (%d, %.2f s)" % [rep.get_frame_count(), rep.get_duration()])
	var f0: Dictionary = rep.get_frame(0)
	var keys_ok := true
	for k in ["t", "positions", "yaws", "states", "floors", "fire_cells", "stats", "attention", "slots", "agents"]:
		if not f0.has(k):
			keys_ok = false
	check(keys_ok and f0.positions.size() == 3 and f0.yaws.size() == 3 and f0.states.size() == 3 and f0.floors.size() == 3, "frame stores time, positions, yaws, states, floors, fire, stats and attention")
	check(near(float(rep.get_frame_at_time(5.1).t), 5.0) and near(float(rep.get_frame_at_time(5.2).t), 5.25), "get_frame_at_time snaps to the nearest keyframe")
	check(hud.timeline_panel.visible and hud.timeline_label.text == "00:12.0 / 00:12.0" and hud.btn_live.text == "● LIVE", "timeline shows live time / duration (%s)" % hud.timeline_label.text)
	check(int(hud.timeline_slider.max_value) == 48 and int(hud.timeline_slider.value) == 48, "slider spans the recorded frames")
	hud.timeline_slider.value = 20
	check(rep.is_scrubbing() and rep.get_scrub_index() == 20, "dragging the slider enters scrub mode at frame 20")
	check(count_commands("pause") == 1, "scrubbing pauses live playback on the server")
	var f20: Dictionary = rep.get_frame(20)
	check(near(float(f20.t), 5.0), "frame 20 is t=5.0 s")
	var p0: Vector3 = sc.puppets[0].to
	check(p0.distance_to(f20.positions[0]) < 0.001, "puppets scrub to the recorded positions")
	sc.ui_left = 0.0
	sc.process_ui(0.0)
	check(hud.elapsed_label.text == "00:05.0", "KPI dashboard shows the recorded time (%s)" % hud.elapsed_label.text)
	check(hud.escaped_label.text.begins_with("0 / 3"), "KPI escaped count from the recorded frame (%s)" % hud.escaped_label.text)
	var att: Dictionary = sc.stats.get("attention", {})
	check(att.get("links", []).size() == 2 and near(float(att.links[0][0]), 5.0), "attention beams scrub to the recorded weights")
	check(sc.stats.get("fire_cells", []).size() == 1 and near(float(sc.stats.fire_cells[0][1]), 6.0), "fire cells scrub to the recorded frame")
	check(hud.btn_live.text == "▶ LIVE" and hud.timeline_label.text == "00:05.0 / 00:12.0", "LIVE pill invites returning (%s)" % hud.timeline_label.text)
	sc.on_frame(walk_stats(12.0), pack_rows(m, walk_rows(sc, 12.0)))
	check(sc.puppets[0].to.distance_to(f20.positions[0]) < 0.001 and rep.get_scrub_index() == 20, "incoming live frames do not move scrubbed puppets")
	hud.btn_step_back.pressed.emit()
	check(rep.get_scrub_index() == 19 and near(float(sc.stats.t), 4.75), "Step Back moves one keyframe back")
	hud.btn_step_fwd.pressed.emit()
	hud.btn_step_fwd.pressed.emit()
	check(rep.get_scrub_index() == 21 and near(float(sc.stats.t), 5.25), "Step Forward moves one keyframe forward")
	check(count_commands("pause") == 1, "stepping does not re-send pause")
	hud.btn_live.pressed.emit()
	check(not rep.is_scrubbing() and count_commands("resume") == 1, "LIVE resumes the simulation")
	var live_rows := walk_rows(sc, 12.0)
	check(sc.puppets[0].to.distance_to(Vector3(live_rows[0].p.x, float(m.levels[0]) + 0.9, live_rows[0].p.y)) < 0.001, "puppets snap back to the live frame")
	sc.ui_left = 0.0
	sc.process_ui(0.0)
	check(hud.elapsed_label.text == "00:12.0" and hud.btn_live.text == "● LIVE", "KPI back to live time (%s)" % hud.elapsed_label.text)
	hud.btn_step_back.pressed.emit()
	check(rep.is_scrubbing() and rep.get_scrub_index() == 47, "Step Back from live starts scrubbing one frame back")
	sc.play_pause()
	check(not rep.is_scrubbing() and count_commands("resume") == 2, "Play while scrubbing returns to live")
	print("PASS 3/8 timeline replay: 1200-frame ring buffer @4 Hz, scrub/step puppets + KPI + attention, LIVE resumes")


func test_minimap(m) -> void:
	var sc = m.sim_client
	var hud = sc.hud
	var mm = hud.minimap
	check(hud.tab_pages[4].is_ancestor_of(hud.btn_minimap) and hud.btn_minimap.text == "Minimap: OFF", "Minimap toggle lives in the Overlays tab")
	hud.btn_minimap.pressed.emit()
	check(sc.minimap_enabled and hud.minimap_panel.visible and hud.btn_minimap.text == "Minimap: ON", "Minimap: ON shows the blueprint widget")
	var area: Rect2 = m.building_area()
	check(mm.area.encloses(area), "minimap area covers the building")
	mm.size = Vector2(240, 170)
	var ok_round := true
	var inside := true
	for p in [area.position, area.end, area.get_center(), area.position + area.size * Vector2(0.25, 0.8)]:
		var local: Vector2 = mm.world_to_minimap(p)
		if mm.minimap_to_world(local).distance_to(p) > 0.001:
			ok_round = false
		if not Rect2(Vector2.ZERO, mm.size).grow(0.01).has_point(local):
			inside = false
	check(ok_round, "minimap_to_world inverts world_to_minimap")
	check(inside, "building corners map inside the widget")
	check(mm.world_to_minimap(Vector3(1.0, 9.0, 2.0)).distance_to(mm.world_to_minimap(Vector2(1.0, 2.0))) < 0.0001, "world_to_minimap accepts Vector3 world positions")
	sc.apply_floor(0)
	sc.layout["all_exits"] = [Vector3(area.position.x + 1.0, 0.0, area.position.y + 1.0), Vector3(area.end.x - 1.0, 0.0, area.end.y - 1.0)]
	sc.layout["blocked_exits"] = [1]
	sc.layout["ground"] = 0
	var seg: Dictionary = wall_pick.get("seg", {})
	if not seg.is_empty():
		sc.breach_wall(int(seg.id))
	var a0: Vector2 = sc.floor_anchor(0)
	var st := walk_stats(12.0)
	st["fire_cells"] = [[0, a0.x, 0.0, a0.y, 0.9, 0.6], [0, a0.x + 2.0, 0.0, a0.y, 0.0, 0.4], [1, a0.x, 2.9, a0.y, 0.9, 0.6]]
	sc.on_frame(st, pack_rows(m, walk_rows(sc, 12.0)))
	sc.selected_slot = 0
	var d: Dictionary = sc.update_minimap()
	var summary: Dictionary = mm.draw_summary()
	check(d.walls.size() == sc.slab_loader.get_wall_segments(0).size() and summary.walls > 50, "minimap draws the floor's wall segments (%d)" % summary.walls)
	check(summary.breached >= 1, "breached wall gaps drawn dashed cyan (%d)" % summary.breached)
	check(summary.exits_open == 1 and summary.exits_blocked == 1, "exits drawn green (open) and red (blocked)")
	check(summary.fire == 1 and summary.smoke == 1, "fire and smoke cells of the shown floor only")
	check(summary.agents == 1 and summary.selected, "live agent dots on the shown floor, selected agent highlighted")
	check(mm.floor_index == 0 and hud.minimap_title.text.begins_with("BLUEPRINT · F1"), "minimap follows the current floor (%s)" % hud.minimap_title.text)
	sc.apply_floor(1)
	sc.update_minimap()
	check(mm.floor_index == 1 and mm.draw_summary().agents == 1 and mm.draw_summary().exits_open == 0, "switching floors redraws floor 2")
	var target := area.position + area.size * Vector2(0.3, 0.6)
	var local_t: Vector2 = mm.world_to_minimap(target)
	mm._gui_input(mouse_button(local_t, true))
	var cam = m.cam
	check(cam.is_flying(), "clicking the minimap starts a camera flight")
	var want := Vector3(target.x, sc.floor_height(1), target.y)
	check(cam.fly_to.pivot.distance_to(want) < 0.01, "flight targets the clicked spot on the current floor (%s)" % str(cam.fly_to.pivot))
	await wait_until(func(): return not cam.is_flying())
	check(cam.pivot.distance_to(want) < 0.01, "camera framed on the clicked spot")
	if not seg.is_empty():
		sc.restore_walls()
	commands.clear()
	sc.apply_floor(m.levels.size() - 1)
	print("PASS 4/8 blueprint minimap: walls, cyan breach gaps, green/red exits, fire, agent dots, click-to-fly conversion")


func test_scenario_and_export(m) -> void:
	var sc = m.sim_client
	var hud = sc.hud
	check(hud.scenario_name_input.text == "demo_scenario" and hud.tab_pages[0].is_ancestor_of(hud.btn_scenario_save) and hud.tab_pages[0].is_ancestor_of(hud.btn_scenario_load), "Scenario tab has a name field (demo_scenario) with Save / Load")
	var expected_dir := ProjectSettings.globalize_path("res://").path_join("../../scenarios").simplify_path()
	check(sc.scenario_dir() == expected_dir and expected_dir.ends_with("WiFi_Simulation_exp/scenarios"), "scenarios saved to %s" % sc.scenario_dir())
	sc.state = "running"
	sc.sim_id = sim_id
	sc.clear_private()
	commands.clear()
	var a0: Vector2 = sc.floor_anchor(0)
	sc.add_private_prop("table", Vector3(a0.x, 0.39, a0.y), 0.5)
	sc.add_private_prop("chair", Vector3(a0.x + 1.0, 0.425, a0.y), 0.0)
	sc.add_private_prop("exit_sign", Vector3(a0.x, 2.25, a0.y + 1.0), 0.0, Vector2(1.0, 0.0))
	sc.layout["blocked_exits"] = [1]
	sc.on_time_limit_requested(90.0)
	var st := walk_stats(20.0)
	st["time_limit_s"] = 90.0
	st["fire_cells"] = [[0, a0.x, 0.0, a0.y, 0.9, 0.6], [0, a0.x + 0.3, 0.0, a0.y, 0.8, 0.6], [0, a0.x + 4.0, 0.0, a0.y, 0.7, 0.5]]
	sc.on_frame(st, pack_rows(m, walk_rows(sc, 20.0)))
	var seg: Dictionary = wall_pick.get("seg", {})
	var other := -1
	for s in sc.slab_loader.get_wall_segments(1):
		if bool(s.is_interior) and sc.slab_loader.wall_group(s.id).size() == 1:
			other = int(s.id)
			break
	if not seg.is_empty():
		sc.breach_wall(int(seg.id))
	if other >= 0:
		sc.breach_wall(other)
	var primaries: Array = sc.slab_loader.breach_primaries()
	hud.scenario_name_input.text = SCENARIO_NAME
	hud.btn_scenario_save.pressed.emit()
	var path := expected_dir.path_join(SCENARIO_NAME + ".json")
	created_files.append(path)
	check(FileAccess.file_exists(path) and sc.last_scenario_path == path, "Save Scenario writes %s" % path)
	check(hud.toast.text.contains(path), "save toast shows the path")
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	check(parsed is Dictionary, "scenario file is valid JSON")
	if not parsed is Dictionary:
		return
	check(parsed.props.size() == 3 and parsed.props[0].kind == "table" and parsed.props[2].kind == "exit_sign", "props saved with kinds")
	check(near(float(parsed.props[0].pos[0]), a0.x, 0.001) and near(float(parsed.props[0].rot), 0.5, 0.001), "prop transform saved")
	check(parsed.blocked_exits == [1.0] or parsed.blocked_exits == [1], "blocked exits saved")
	check(near(float(parsed.time_limit_s), 90.0), "time limit saved")
	check(parsed.fire_sources.size() == 2, "fire sources saved (clustered hot cells: %d)" % parsed.fire_sources.size())
	var saved_walls := []
	for v in parsed.breached_walls:
		saved_walls.append(int(v))
	check(saved_walls == primaries and saved_walls.size() == (2 if other >= 0 else 1), "breached wall ids saved %s" % str(saved_walls))
	sc.clear_private()
	sc.restore_walls()
	sc.time_limit_s = 0.0
	commands.clear()
	hud.btn_scenario_load.pressed.emit()
	check(sc.private.size() == 3, "Load Scenario recreates the props")
	var kinds := []
	for id in sc.private:
		kinds.append(sc.private[id].kind)
	kinds.sort()
	check(kinds == ["chair", "exit_sign", "table"], "prop kinds round-trip %s" % str(kinds))
	var table_ok := false
	for id in sc.private:
		var o: Dictionary = sc.private[id]
		if o.kind == "table" and o.pos.distance_to(Vector3(a0.x, 0.39, a0.y)) < 0.001 and near(float(o.rot), 0.5, 0.001):
			table_ok = true
		if o.kind == "exit_sign":
			check(o.dir.distance_to(Vector2(1.0, 0.0)) < 0.001, "exit sign direction round-trips")
	check(table_ok, "prop transforms round-trip")
	check(sc.slab_loader.breach_primaries() == primaries and sc.slab_loader.rubble_count() == primaries.size(), "breached walls round-trip with rubble")
	check(near(sc.time_limit_s, 90.0) and near(float(last_command("set_time_limit").get("value", -1.0)), 90.0), "time limit round-trips and is sent")
	check(last_command("set_blocked_exits").get("indices", []) == [1], "blocked exits sent on load")
	check(count_commands("ignite_fire") == 2 and last_command("ignite_fire").get("at") is Vector2 and count_commands("clear_fire") == 1, "fire sources re-ignited at their saved spots")
	check(count_commands("object_add") == 3, "props pushed to the server")
	var sent_ids: Array = last_command("set_breached_walls").get("ids", [])
	check(sent_ids == sc.slab_loader.breached_wall_ids(), "breached walls pushed to the server")
	sc.state = "idle"
	commands.clear()
	sc.clear_private()
	sc.load_scenario(SCENARIO_NAME)
	check(sc.private.size() == 3 and not sc.pending_scenario.is_empty() and count_commands("set_time_limit") == 0, "offline load keeps server settings pending")
	sc.on_event({"kind": "status", "sim_id": sim_id, "state": "starting", "message": "", "layout": {}})
	check(count_commands("set_time_limit") == 0 and count_commands("set_breached_walls") == 0 and not sc.pending_scenario.is_empty(), "nothing is pushed while the worker is still starting")
	sc.on_event({"kind": "status", "sim_id": sim_id, "state": "running", "message": "", "layout": {}})
	check(near(float(last_command("set_time_limit").get("value", -1.0)), 90.0) and sc.pending_scenario.is_empty(), "pending scenario applied once the worker is running")
	check(last_command("set_breached_walls").get("ids", []) == sc.slab_loader.breached_wall_ids() and not sc.slab_loader.breached_wall_ids().is_empty(), "locally breached walls pushed once the worker is running")
	sc.restore_walls()
	sc.clear_private()
	commands.clear()
	sc.begin_run()
	sc.baseline = {}
	var good := [[0.0, 0], [10.0, 1], [20.0, 2], [30.0, 3]]
	for row in good:
		var t: float = row[0]
		var out: int = row[1]
		var rows := []
		for slot in 3:
			var flags := SimWire.FLAG_EVACUATED | SimWire.FLAG_RETIRED if slot < out else 0
			rows.append(agent_row(slot, Vector2(float(slot), 0.0), 0, flags))
		sc.on_frame({"sim_id": sim_id, "t": t, "agents": 3, "active": 3 - out}, pack_rows(m, rows))
	await frames(1)
	check(hud.report_visible(), "report card open after the run completes")
	sc.save_baseline()
	var export_btn := button_named(hud.summary_panel, "⇩  Export CSV / MD")
	check(export_btn != null and export_btn == hud.btn_export, "report card has an Export CSV / MD button")
	var expected_exports := ProjectSettings.globalize_path("res://").path_join("../../exports").simplify_path()
	check(sc.export_dir() == expected_exports, "exports go to %s" % expected_exports)
	if export_btn != null:
		export_btn.pressed.emit()
	var res: Dictionary = sc.last_export
	check(bool(res.get("ok", false)), "export succeeded %s" % str(res))
	if not bool(res.get("ok", false)):
		return
	created_files.append(res.csv)
	created_files.append(res.md)
	check(res.csv.get_file().begins_with("report_") and res.csv.ends_with(".csv") and res.md == res.csv.get_basename() + ".md" and res.csv.get_base_dir() == expected_exports, "files named report_<timestamp>.csv / .md")
	check(FileAccess.file_exists(res.csv) and FileAccess.file_exists(res.md), "CSV and Markdown files exist")
	check(hud.toast.text.contains(res.csv), "confirmation toast shows the saved path (%s)" % hud.toast.text)
	var csv := FileAccess.get_file_as_string(res.csv)
	var lines := csv.strip_edges().split("\n")
	check(lines[0] == "section,metric,current,baseline,delta,trend", "CSV header")
	var rate_row := ""
	for line in lines:
		if line.begins_with("summary,escape_rate_pct,"):
			rate_row = line
	check(rate_row == "summary,escape_rate_pct,100.00,100.00,+0.00,same", "CSV run summary + baseline delta row (%s)" % rate_row)
	check(csv.contains("floor_clearance,floor_1_s,") and csv.contains("summary,elapsed_s,"), "CSV has clearance and time rows")
	var md := FileAccess.get_file_as_string(res.md)
	check(md.contains("Evacuation Report") and md.contains("| Metric | Current | Baseline | Delta | Trend |") and md.contains("| Escape rate (%) | 100.00 | 100.00 | +0.00 | same |"), "Markdown A/B delta table")
	check(md.contains("A/B verdict") and md.contains("vs Baseline:"), "Markdown verdict sentence")
	var res2: Dictionary = sc.export_report()
	created_files.append(str(res2.get("csv", "")))
	created_files.append(str(res2.get("md", "")))
	check(bool(res2.get("ok", false)) and res2.csv != res.csv, "a second export in the same second gets a unique name")
	sc.clear_baseline()
	hud.hide_summary()
	print("PASS 5/8 scenario save/load round-trip (props, exits, timer, fire, walls) + CSV/MD report export with A/B table")


func entity_token(obs: Array, kind: int) -> Array:
	var base := ControllerScript.RAY_COUNT * ControllerScript.RAY_CHANNELS
	for j in ControllerScript.ENTITY_SLOTS:
		var off := base + j * ControllerScript.ENTITY_FEATURES
		if float(obs[off]) > 0.5 and float(obs[off + 6 + kind]) > 0.5:
			return obs.slice(off, off + ControllerScript.ENTITY_FEATURES)
	return []


func test_exit_sign_token() -> void:
	var w = world
	check(ControllerScript.OBS_SIZE == EXPECTED_OBS, "observation layout stays 274-dim (%d)" % ControllerScript.OBS_SIZE)
	var fi: int = w.nav.ground
	var g = w.nav.floors[fi]
	var spot := {}
	var sign_p := Vector2.ZERO
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	for attempt in 400:
		var idx: int = w.nav.pick_spawn(g, INF, 0.0, rng)
		if idx < 0:
			continue
		var p: Vector2 = w.nav.center(idx)
		for ang in 8:
			var q: Vector2 = p + Vector2.RIGHT.rotated(TAU * float(ang) / 8.0) * 4.0
			var qi: int = w.nav.cell_at(q)
			if qi >= 0 and g.walkable(qi) and g.free[qi] == 1 and w.nav.line_clear(g, p, q) and w.nav.distance_at(g, p) > 3.0:
				spot = {"p": p}
				sign_p = q
				break
		if not spot.is_empty():
			break
	check(not spot.is_empty(), "found an agent spot with a sign 4 m away in line of sight")
	if spot.is_empty():
		return
	var res: Dictionary = w.apply_user_objects([{"id": "sim:test_sign", "kind": "exit_sign", "size": Vector3(0.48, 0.24, 0.06),
		"pos": Vector3(sign_p.x, g.y + 2.25, sign_p.y), "rot": 0.0, "dir": Vector2.ZERO}])
	check(int(res.get("signs", 0)) == 1 and w.exit_signs.size() == 1 and int(w.exit_signs[0].floor) == fi, "exit sign registered on floor %d" % (fi + 1))
	var sdir: Vector2 = w.exit_signs[0].dir
	check(near(sdir.length(), 1.0, 0.001), "rebuild_exit_signs stores a unit heading at the sign")
	var c = w.add_agent(fi, spot.p)
	check(c != null, "agent spawned for the sign test")
	if c == null:
		return
	c.knowledge = ControllerScript.Knowledge.UNFAMILIAR
	c.partial_sign_available = false
	await physics_frame
	await physics_frame
	await physics_frame
	var pos: Vector2 = c.agent.plane_position()
	var obs: Array = c.get_obs().obs
	check(obs.size() == EXPECTED_OBS, "get_obs returns exactly 274 values (%d)" % obs.size())
	var tok := entity_token(obs, 4)
	check(tok.size() == ControllerScript.ENTITY_FEATURES, "a kind=4 exit-sign token is present")
	if tok.is_empty():
		return
	var rel: Vector2 = c.world_to_local(sign_p - pos)
	var dist := pos.distance_to(sign_p)
	check(near(float(tok[1]), rel.x / ControllerScript.ENTITY_RADIUS, 0.0005) and near(float(tok[2]), rel.y / ControllerScript.ENTITY_RADIUS, 0.0005), "token carries the sign's relative (dx, dz) position (%.3f, %.3f)" % [float(tok[1]), float(tok[2])])
	check(near(float(tok[3]), dist / ControllerScript.ENTITY_RADIUS, 0.0005), "token distance channel = |sign - agent| / radius (%.3f)" % float(tok[3]))
	var heading_local := Vector2(float(tok[4]), float(tok[5]))
	check(near(heading_local.length(), 1.0, 0.002), "token heading is a unit vector (%.3f)" % heading_local.length())
	var wp: Vector2 = c.route_waypoint_for_sign(pos)
	var want_world := (wp - pos).normalized()
	var heading_world: Vector2 = c.to_world(heading_local)
	check(heading_world.dot(want_world) > 0.999, "heading points along the viewer's own exit route (dot %.4f)" % heading_world.dot(want_world))
	check(w.nav.line_clear(g, pos, pos + heading_world * 0.6) or g.free[w.nav.cell_at(pos + heading_world * 0.3)] == 1, "heading never points into a wall from where the agent stands")
	var all_ok := true
	for i in tok.size():
		if float(tok[i]) < -1.0 or float(tok[i]) > 1.0:
			all_ok = false
	check(all_ok and float(tok[3]) >= 0.0, "all channels clamped to [-1, 1] like other entity tokens")
	var onehot := 0.0
	for k in 5:
		onehot += float(tok[6 + k])
	check(near(onehot, 1.0) and near(float(tok[10]), 1.0) and near(float(tok[0]), 1.0), "presence flag and one-hot kind=4 exact")
	var direct: Array = c.exit_sign_token(pos, sign_p, c.exit_sign_heading(pos, sdir))
	var same := true
	for i in tok.size():
		if not near(float(direct[i]), float(tok[i]), 0.00001):
			same = false
	check(same, "exit_sign_token reproduces the observed token exactly")
	var old_style: Vector2 = c.world_to_local(sdir) * ControllerScript.SIGN_DISTANCE / ControllerScript.ENTITY_RADIUS
	check(Vector2(float(tok[1]), float(tok[2])).distance_to(old_style) > 0.01 or rel.normalized().dot(sdir) > 0.99, "position is no longer the sign arrow (bug from REPORT section 6)")
	var far_tok: Array = c.exit_sign_token(pos, pos + Vector2(40.0, 0.0), Vector2(1.0, 0.0))
	check(near(maxf(absf(float(far_tok[1])), absf(float(far_tok[2]))), 1.0, 0.0001) and absf(float(far_tok[1])) <= 1.0 and absf(float(far_tok[2])) <= 1.0 and near(float(far_tok[3]), 1.0), "far signs clamp to the entity radius")
	var ent_base := ControllerScript.RAY_COUNT * ControllerScript.RAY_CHANNELS
	check(ent_base == 120 and ent_base + ControllerScript.ENTITY_SLOTS * ControllerScript.ENTITY_FEATURES + ControllerScript.PROPRIO_SIZE == EXPECTED_OBS, "120 ray + 12x11 entity + 22 proprio layout unchanged")
	var targets: Array = c.entity_targets
	var sign_target := false
	for t in targets:
		if int(t[3]) == 4 and Vector2(float(t[0]), float(t[2])).distance_to(sign_p) < 0.001:
			sign_target = true
	check(sign_target, "attention target for the sign sits at the physical sign")
	w.remove_agent(c)
	w.apply_user_objects([])
	print("PASS 6/8 exit-sign token kind=4: relative (dx, dz) %.2f m + per-viewer exit heading, clamped, 274-dim layout intact" % dist)


func set_layout_state(hud, tools: bool, inspector: bool, extras: int) -> void:
	if hud.tools_expanded != tools:
		hud.toggle_tools()
	if hud.inspector_expanded != inspector:
		hud.toggle_inspector()
	hud.set_legend_visible(extras == 1 or extras == 3)
	if extras >= 1:
		hud.show_toast("Breached wall 155 on floor 1: agents can route through the gap")
		hud.set_hint(LONG_HINT)
	else:
		hud.toast_panel.visible = false
		hud.toast_left = 0.0
		hud.set_hint("")
	if extras == 1:
		hud.show_report(sample_summary(), sample_summary(), EvacMetrics.delta(sample_summary(), sample_summary()))
	elif extras == 2:
		if not hud.help_panel.visible:
			hud.toggle_help()
	elif extras == 3:
		hud.open_spawn_popup(5, [0.14, 0.85, 0.01])
	else:
		hud.hide_summary()
		if hud.help_panel.visible:
			hud.toggle_help()
		hud.spawn_popup.visible = false


func sample_summary() -> Dictionary:
	return {"agents": 40, "escaped": 37, "escape_rate_pct": 92.5, "elapsed_s": 94.2, "p50_s": 41.0, "p90_s": 77.5,
		"max_pinned": 2, "crush_incidents": 3, "stumbles": 9, "floor_clearance": {0: 70.2, 1: 61.4, 2: -1.0, 3: 50.0, 4: 33.3}, "complete": true}


func rects_inside(hud, size: Vector2) -> bool:
	var screen := Rect2(Vector2.ZERO, size).grow(0.5)
	var rects: Dictionary = hud.docked_rects()
	for k in rects:
		if k == "main_controls":
			continue
		if not screen.encloses(rects[k]):
			print("    out of screen: %s %s in %s" % [k, str(rects[k]), str(size)])
			return false
	return true


func sweep(hud, label: String) -> void:
	var bad_total := 0
	var checks := 0
	for size in SIZES:
		for combo in [[false, true, 0], [true, true, 1], [true, false, 2], [false, false, 3], [true, true, 2], [true, true, 3], [true, true, 0]]:
			hud.force_hud_size(size)
			set_layout_state(hud, combo[0], combo[1], combo[2])
			await process_frame
			hud.force_hud_size(size)
			var rects: Dictionary = hud.docked_rects()
			var bad: Array = hud.overlapping_pairs()
			checks += 1
			if not bad.is_empty():
				bad_total += 1
				print("    overlap %s %s combo %s: %s" % [label, str(size), str(combo), str(bad)])
			check(rects.has("timeline") and rects.has("minimap"), "%s: timeline and minimap are both docked at %s" % [label, str(size)])
			check(bad.is_empty(), "%s: zero overlapping panels with timeline + minimap at %s combo %s" % [label, str(size), str(combo)])
			check(rects_inside(hud, size), "%s: every panel on screen at %s combo %s" % [label, str(size), str(combo)])
			var tl: Rect2 = rects.get("timeline", Rect2())
			var mmr: Rect2 = rects.get("minimap", Rect2())
			var b: Vector2 = hud.center_bounds()
			check(absf(tl.get_center().x - (b.x + b.y) * 0.5) < 1.5 and near(tl.end.y, size.y - HudScript.EDGE_MARGIN, 0.6), "%s: timeline docked bottom-centre at %s (%s)" % [label, str(size), str(tl)])
			check(tl.position.x >= b.x - 0.5 and tl.end.x <= b.y + 0.5 and mmr.position.x >= b.x - 0.5 and mmr.end.x <= b.y + 0.5, "%s: timeline and minimap stay between the docks at %s" % [label, str(size)])
			check(mmr.end.y <= tl.position.y - HudScript.GAP + 0.5 and mmr.size.x >= 150.0 and mmr.size.y >= 100.0, "%s: minimap sits in the corner above the timeline at %s (%s)" % [label, str(size), str(mmr)])
			check(mmr.position.y >= hud.top_bar.position.y + hud.top_bar.size.y, "%s: minimap clears the top bar and floor nav at %s" % [label, str(size)])
			if hud.toast_panel.visible:
				check(hud.toast_panel.position.y + hud.toast_panel.size.y <= tl.position.y - 0.5, "%s: toast sits above the timeline at %s" % [label, str(size)])
			var mm_size: Vector2 = hud.minimap.size
			var local_c: Vector2 = hud.minimap.world_to_minimap(hud.minimap.area.get_center())
			check(Rect2(Vector2.ZERO, mm_size).has_point(local_c), "%s: minimap map centre inside the widget at %s" % [label, str(size)])
	print("    %s: %d layout states checked, %d with overlaps" % [label, checks, bad_total])


func test_layout_v2(m) -> void:
	var sc = m.sim_client
	var hud = sc.hud
	sc.state = "running"
	sc.sim_id = sim_id
	sc.begin_run()
	for i in 9:
		var t := float(i) * 0.25
		sc.on_frame(walk_stats(t), pack_rows(m, walk_rows(sc, t)))
	if not sc.minimap_enabled:
		hud.btn_minimap.pressed.emit()
	check(hud.timeline_panel.visible and hud.minimap_panel.visible, "client HUD shows timeline and minimap together")
	await sweep(hud, "client-server default")
	var ui := CanvasLayer.new()
	root.add_child(ui)
	m.main_ui.position = Vector2(10, 10)
	m.main_ui.custom_minimum_size = Vector2(1180, 230)
	ui.add_child(m.main_ui)
	await frames(2)
	hud.layout_panels()
	await sweep(hud, "client-server measured")
	ui.remove_child(m.main_ui)
	ui.queue_free()
	set_layout_state(hud, false, true, 0)
	var solo = HudScript.new()
	root.add_child(solo)
	await frames(2)
	solo.set_floor_info(3, 4, false)
	solo.set_timeline(30, 29, 7.25, 7.25, true)
	solo.set_toggle_state("minimap", true)
	await sweep(solo, "standalone")
	solo.queue_free()
	hud.force_hud_size(Vector2(1920, 1080))
	await frames(1)
	print("PASS 7/8 layout: zero overlaps with Timeline Scrubber + Minimap at 1280x720, 1600x900, 1920x1080, 2560x1440")


func test_studio(m) -> void:
	var sc = m.sim_client
	var hud = sc.hud
	check(hud.tab_pages[4].is_ancestor_of(hud.btn_studio) and hud.btn_studio.text == "Studio: Dark Slate", "Studio Background toggle lives in the Overlays tab")
	hud.btn_studio.pressed.emit()
	var envs: Array = sc.studio_environments()
	check(envs.size() >= 1, "found WorldEnvironment resources (%d)" % envs.size())
	var light_ok := true
	for env in envs:
		if env.background_mode != Environment.BG_COLOR or not env.background_color.is_equal_approx(SimClientScript.STUDIO_LIGHT) or not env.ambient_light_color.is_equal_approx(SimClientScript.STUDIO_LIGHT_AMBIENT):
			light_ok = false
	check(sc.studio_light and light_ok and hud.btn_studio.text == "Studio: Clean Light", "Clean Light Studio sets a bright backdrop and ambient")
	hud.btn_studio.pressed.emit()
	var dark_ok := true
	for env in envs:
		if env.background_mode != Environment.BG_COLOR or not env.background_color.is_equal_approx(SimClientScript.STUDIO_DARK) or not env.ambient_light_color.is_equal_approx(SimClientScript.STUDIO_DARK_AMBIENT):
			dark_ok = false
	check(not sc.studio_light and dark_ok and hud.btn_studio.text == "Studio: Dark Slate", "Dark Slate restores the slate backdrop")
	check(hud.tab_pages[4].is_ancestor_of(hud.btn_heatmap) and hud.tab_pages[4].is_ancestor_of(hud.btn_trails) and hud.tab_pages[4].is_ancestor_of(hud.btn_ceilings), "existing overlay toggles preserved")
	check(hud.tab_buttons.size() == 5, "still exactly 5 HUD tabs")
	print("PASS 8/8 presentation: Studio Background toggles Dark Slate / Clean Light WorldEnvironment backdrops")
