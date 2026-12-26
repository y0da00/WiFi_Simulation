extends SceneTree

const BuildingLoader = preload("res://building_loader.gd")
const SimClientScript = preload("res://rl/sim_client.gd")
const SimHostScript = preload("res://rl/sim_host.gd")
const SimLinkScript = preload("res://rl/sim_link.gd")
const WorldScript = preload("res://rl/rl_world.gd")
const SimWire = preload("res://rl/sim_wire.gd")
const BUILDING = "res://buildings/1098.json"
const WATCHDOG_SECONDS = 180.0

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


func count_commands(name: String) -> int:
	var n := 0
	for c in commands:
		if c.name == name:
			n += 1
	return n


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


func slab_children(holders: Array) -> Array:
	var out := []
	for h in holders:
		for c in h.get_children():
			out.append(c)
	return out


func interior_samples(poly: PackedVector2Array, inset: float) -> Array:
	var c := BuildingLoader.polygon_center(poly)
	var pts := []
	for i in 5:
		for j in 5:
			var a := float(i) / 4.0
			var b := float(j) / 4.0
			var edge_a: Vector2 = poly[0].lerp(poly[1], a)
			var edge_b: Vector2 = poly[3].lerp(poly[2], a)
			var p: Vector2 = edge_a.lerp(edge_b, b)
			p = p + (c - p).normalized() * inset if p.distance_to(c) > inset else p
			pts.append(p)
	return pts


func slab_in_band(node: Node, z0: float, z1: float) -> bool:
	var y0 := float(node.get_meta("y0", -INF))
	var y1 := float(node.get_meta("y1", INF))
	return y1 > z0 + BuildingLoader.SLAB_CLEARANCE and y0 < z1 + BuildingLoader.SLAB_TOP_TOLERANCE


func covered_count(nodes: Array, samples: Array, z0: float, z1: float) -> int:
	var tris := []
	for n in nodes:
		if n is MeshInstance3D and slab_in_band(n, z0, z1):
			tris.append_array(BuildingLoader.top_triangles(n.mesh))
	var hits := 0
	for p in samples:
		if BuildingLoader.covers_point(tris, p):
			hits += 1
	return hits


func agent_record(slot: int, pos: Vector3, yaw: float, floor_index: int) -> PackedFloat32Array:
	var r := PackedFloat32Array()
	r.resize(SimWire.AGENT_STRIDE)
	r[SimWire.I_SLOT] = slot
	r[SimWire.I_X] = pos.x
	r[SimWire.I_Y] = pos.y
	r[SimWire.I_Z] = pos.z
	r[SimWire.I_YAW] = yaw
	r[SimWire.I_FLOOR] = floor_index
	r[SimWire.I_SPEED] = 0.0
	r[SimWire.I_STAMINA] = 1.0
	r[SimWire.I_STATE] = SimWire.STATE_IDLE
	r[SimWire.I_FLAGS] = 0
	r[SimWire.I_KNOWLEDGE] = 0
	r[SimWire.I_WALK] = 1.4
	r[SimWire.I_OBJECT_RAY] = -1.0
	return r


func key_event(keycode: Key, shift := false) -> InputEventKey:
	var ev := InputEventKey.new()
	ev.keycode = keycode
	ev.physical_keycode = keycode
	ev.pressed = true
	ev.shift_pressed = shift
	return ev


func mouse_button(pos: Vector2, pressed: bool, button := MOUSE_BUTTON_LEFT) -> InputEventMouseButton:
	var ev := InputEventMouseButton.new()
	ev.button_index = button
	ev.pressed = pressed
	ev.position = pos
	return ev


func mouse_motion(pos: Vector2, relative := Vector2.ZERO) -> InputEventMouseMotion:
	var ev := InputEventMouseMotion.new()
	ev.position = pos
	ev.relative = relative
	return ev


func look_at_floor(m, p: Vector2, fy: float) -> void:
	m.cam.leave_first_person()
	m.cam.blend_left = 0.0
	m.cam.following = false
	m.cam.top_down = false
	m.cam.pivot = Vector3(p.x, fy, p.y)
	m.cam.yaw = 20.0
	m.cam.pitch = -72.0
	m.cam.distance = 12.0
	m.cam.apply_transform()


func run_tests() -> void:
	await process_frame
	test_stair_openings_loader()
	var m = make_main()
	await process_frame
	test_stair_openings_client(m)
	await test_first_person(m)
	await test_objects(m)
	test_server_sync()
	test_exit_sign(m)
	m.sim_client.clear()
	m.queue_free()
	await process_frame
	await process_frame
	finished = true
	if failures.is_empty():
		print("ALL ROUND 3 POLISH TESTS PASSED (%d checks)" % passes)
		quit(0)
	else:
		print("ROUND 3 POLISH TESTS FAILED: %d of %d checks failed" % [failures.size(), failures.size() + passes])
		for f in failures:
			print("  - %s" % f)
		quit(1)


func test_stair_openings_loader() -> void:
	var loader = BuildingLoader.new()
	check(loader.load_file(BUILDING) == "", "loader parses %s" % BUILDING)
	var holder := Node3D.new()
	root.add_child(holder)
	var vis: Dictionary = loader.build_visuals(holder)
	var slabs_before := slab_children(vis.floors) + slab_children(vis.ceilings)
	var plan: Array = loader.plan_stairs()
	check(plan.size() >= 3, "building has plan stairs (%d)" % plan.size())
	var openings := BuildingLoader.openings_for(plan)
	var covered_before := 0
	for o in openings:
		covered_before += covered_count(slabs_before, interior_samples(o.poly, 0.05), o.z0, o.z1)
	check(covered_before > 0, "upper slabs covered the stair footprints before carving (%d samples)" % covered_before)
	var lvl1_polys := []
	for piece in loader.pieces("floors"):
		if loader.piece_level("floors", piece) == 1:
			lvl1_polys.append(BuildingLoader.plan(piece[0]))
	var synth_center := Vector2.ZERO
	var best_area := 0.0
	for poly in lvl1_polys:
		var tri := BuildingLoader.triangulated(poly)
		var pts: PackedVector2Array = tri.points
		var idx: PackedInt32Array = tri.indices
		for i in range(0, idx.size() - 2, 3):
			var a := pts[idx[i]]
			var b := pts[idx[i + 1]]
			var c := pts[idx[i + 2]]
			var area := absf((b - a).cross(c - a)) * 0.5
			var cc := (a + b + c) / 3.0
			var far_from_plan := true
			for o in openings:
				if cc.distance_to(BuildingLoader.polygon_center(o.poly)) < 4.0:
					far_from_plan = false
			if far_from_plan and area > best_area:
				best_area = area
				synth_center = cc
	var synth := {"kind": "synthetic", "lo": 0, "hi": 1, "start": synth_center - Vector2(0.6, 0.0), "u": Vector2.RIGHT, "across": Vector2.DOWN,
		"run": 1.2, "width": 0.8, "z0": loader.levels[0], "z1": loader.levels[1]}
	var synth_opening: Dictionary = BuildingLoader.openings_for([synth])[0]
	var synth_before := covered_count(slabs_before, [synth_center], synth_opening.z0, synth_opening.z1)
	check(synth_before == 1, "synthetic stair spot is under a solid slab before carving")
	var report: Dictionary = loader.apply_stair_openings(plan + [synth])
	check(int(report.openings) == plan.size() + 1, "all %d stair openings registered (got %d)" % [plan.size() + 1, int(report.openings)])
	check(int(report.carved) > 0, "slabs were carved (%d)" % int(report.carved))
	check(int(report.fallback) == 0, "every slab triangulated without CSG fallback")
	var slabs_after := slab_children(vis.floors) + slab_children(vis.ceilings)
	var still_covered := 0
	var tri_total := 0
	for n in slabs_after:
		if n is MeshInstance3D:
			tri_total += BuildingLoader.top_triangles(n.mesh).size()
	for o in loader.stair_openings:
		still_covered += covered_count(slabs_after, interior_samples(o.poly, 0.05), o.z0, o.z1)
	check(still_covered == 0, "no slab triangle covers any stair opening interior (covered=%d)" % still_covered)
	check(covered_count(slabs_after, [synth_center], synth_opening.z0, synth_opening.z1) == 0, "synthetic stair opening is open")
	check(tri_total > 50, "carved slabs still have geometry (%d top triangles)" % tri_total)
	var outside_ok := 0
	for o in openings:
		var c := BuildingLoader.polygon_center(o.poly)
		var u: Vector2 = o.row.u
		var across: Vector2 = o.row.across
		var probe := c + across * (float(o.row.width) * 0.5 + BuildingLoader.STAIR_OPENING_MARGIN + 0.6)
		var probe2 := c - across * (float(o.row.width) * 0.5 + BuildingLoader.STAIR_OPENING_MARGIN + 0.6)
		var probe3 := c + u * (float(o.row.run) * 0.5 + 0.6)
		if covered_count(slabs_before, [probe, probe2, probe3], o.z0, o.z1) == covered_count(slabs_after, [probe, probe2, probe3], o.z0, o.z1):
			outside_ok += 1
	check(outside_ok == openings.size(), "slab coverage outside the openings is unchanged (%d/%d)" % [outside_ok, openings.size()])
	var lower_floor_hit := 0
	for n in slab_children([vis.floors[0]]):
		if n is MeshInstance3D and BuildingLoader.covers_point(BuildingLoader.top_triangles(n.mesh), BuildingLoader.polygon_center(openings[0].poly)):
			lower_floor_hit += 1
	check(lower_floor_hit > 0, "ground floor under the first stair stays solid")
	holder.queue_free()
	print("PASS 1/4 stairwell openings: %d openings, %d slabs carved, %d top triangles, 0 covering openings" % [int(report.openings), int(report.carved), tri_total])


func test_stair_openings_client(m) -> void:
	var sc = m.sim_client
	check(sc.slab_loader != null, "client created a slab loader for the main building")
	var carved := 0
	for n in slab_children(m.floors) + slab_children(m.ceilings):
		if int(n.get_meta("openings", 0)) > 0:
			carved += 1
			check(n is MeshInstance3D, "client carved slab is a mesh")
	check(carved > 0, "client floor/ceiling slabs carved for plan stairs (%d)" % carved)
	check(sc.slab_loader.stair_nodes.size() >= 3, "plan stairs rendered as real steps (%d)" % sc.slab_loader.stair_nodes.size())
	check(sc.slab_loader.hidden_shafts.size() >= 3, "solid stair shaft blocks hidden (%d)" % sc.slab_loader.hidden_shafts.size())
	var before: int = sc.slab_loader.stair_openings.size()
	var synth := {"kind": "synthetic", "lo": 1, "hi": 2, "start": Vector2(-8.0, 4.0), "u": Vector2.RIGHT, "across": Vector2.DOWN,
		"run": 1.4, "width": 0.9, "z0": m.levels[1], "z1": m.levels[2], "slope": 3.2}
	sc.on_event({"kind": "status", "state": "running", "sim_id": 7, "message": "", "layout": {"floors": [], "stairs": [synth], "all_exits": [], "blocked_exits": []}})
	check(sc.slab_loader.stair_openings.size() == before + 1, "layout stairs re-applied openings (%d -> %d)" % [before, sc.slab_loader.stair_openings.size()])
	m.show_floors(2)
	check(m.level_nodes[0].visible and m.level_nodes[1].visible and not m.level_nodes[2].visible, "floor visibility toggles with carved slabs")
	check(m.ceilings[0].visible and not m.ceilings[1].visible, "ceiling visibility toggles with carved slabs")
	check(m.floors[1].get_child_count() > 0 and m.ceilings[0].get_child_count() > 0, "carved slabs stay inside their floor/ceiling holders")
	var on: bool = not m.ceilings[0].visible
	for c in m.ceilings:
		c.visible = on
	check(m.ceilings[0].visible == on, "ceiling toggle (C) still works on carved ceilings")
	for c in m.ceilings:
		c.visible = true
	m.show_floors(m.levels.size())
	sc.state = "idle"
	sc.layout = {}
	print("PASS 1b/4 client slabs carved, layout stairs re-applied, floor & ceiling toggles intact")


func test_first_person(m) -> void:
	var sc = m.sim_client
	sc.state = "running"
	sc.sim_id = 3
	commands.clear()
	var fi0: float = m.levels[0]
	var spot: Vector2 = sc.floor_anchor(0)
	var data := PackedFloat32Array()
	data.append_array(agent_record(0, Vector3(spot.x, fi0 + 0.9, spot.y), 0.6, 0))
	data.append_array(agent_record(1, Vector3(spot.x + 1.0, fi0 + 0.9, spot.y), 0.0, 0))
	sc.on_frame({"sim_id": 3}, data)
	await process_frame
	await process_frame
	check(sc.puppets.size() == 2, "two puppets spawned from frames")
	sc.selected_slot = -1
	sc.toggle_first_person()
	check(sc.fp_slot >= 0, "entering first person sets fp_slot (got %d)" % sc.fp_slot)
	check(sc.selected_slot == sc.fp_slot, "first person auto-selected an active agent")
	check(m.cam.first_person and m.cam.target == sc.puppets[sc.fp_slot].body, "camera is in first person on the agent")
	check(is_equal_approx(m.cam.fp_yaw, wrapf(rad_to_deg(0.6), -180.0, 180.0)), "camera yaw starts at the agent yaw")
	check(sc.hud.btn_fp.text == "Exit 1stP (V)", "HUD button shows exit label")
	await process_frame
	await process_frame
	var body: Node3D = sc.puppets[sc.fp_slot].body
	check(not body.visible, "controlled agent mannequin is hidden in first person")
	var eye_want: Vector3 = body.global_position + Vector3(0.0, m.cam.fp_eye_height - 0.9, 0.0)
	check(m.cam.global_position.distance_to(eye_want) < 0.05 or m.cam.blend_left > 0.0, "camera sits at eye height above the agent")
	check(absf(m.cam.fp_eye.y - (fi0 + 1.55)) < 0.02, "eye height is 1.55 m above the feet (%.3f)" % (m.cam.fp_eye.y - fi0))
	var yaw0: float = m.cam.fp_yaw
	var pitch0: float = m.cam.fp_pitch
	check(sc.handle_fp_input(mouse_motion(Vector2.ZERO, Vector2(100.0, 50.0))), "mouse motion is consumed in first person")
	check(absf(m.cam.fp_yaw - wrapf(yaw0 - 12.0, -180.0, 180.0)) < 0.001, "mouse x rotates yaw without RMB")
	check(absf(m.cam.fp_pitch - (pitch0 - 6.0)) < 0.001, "mouse y rotates pitch")
	sc.handle_fp_input(mouse_motion(Vector2.ZERO, Vector2(0.0, 5000.0)))
	check(is_equal_approx(m.cam.fp_pitch, -80.0), "pitch clamps at -80 deg")
	sc.handle_fp_input(mouse_motion(Vector2.ZERO, Vector2(0.0, -9000.0)))
	check(is_equal_approx(m.cam.fp_pitch, 80.0), "pitch clamps at +80 deg")
	m.cam.fp_yaw = 0.0
	check(sc.fp_move_for_keys(true, false, false, false).distance_to(Vector2(0.0, -1.0)) < 0.001, "W moves along look direction")
	check(sc.fp_move_for_keys(false, false, true, false).distance_to(Vector2(0.0, 1.0)) < 0.001, "S moves backward")
	check(sc.fp_move_for_keys(false, false, false, true).distance_to(Vector2(1.0, 0.0)) < 0.001, "D strafes right")
	check(sc.fp_move_for_keys(false, true, false, false).distance_to(Vector2(-1.0, 0.0)) < 0.001, "A strafes left")
	check(absf(sc.fp_move_for_keys(true, false, false, true).length() - 1.0) < 0.001, "diagonal movement is normalized")
	m.cam.fp_yaw = 90.0
	check(sc.fp_move_for_keys(true, false, false, false).distance_to(Vector2(-1.0, 0.0)) < 0.001, "W follows the turned look direction")
	check(sc.fp_move_for_keys(false, false, false, false) == Vector2.ZERO, "no keys means no movement")
	await process_frame
	var pc: Dictionary = last_command("player_control")
	check(int(pc.get("slot", -9)) == sc.fp_slot, "server receives player_control for the controlled agent")
	check(sc.fp_swallows(key_event(KEY_W)) and sc.fp_swallows(mouse_button(Vector2.ZERO, true)), "WASD and mouse buttons do not reach camera/main in first person")
	check(not sc.can_left_pan(Vector2(10, 10)) and sc.is_left_pan_blocked(), "left pan is blocked in first person")
	var moved := Vector3(spot.x + 1.2, fi0 + 0.9, spot.y)
	var data2 := PackedFloat32Array()
	data2.append_array(agent_record(0, moved, 0.6, 0))
	data2.append_array(agent_record(1, Vector3(spot.x + 1.0, fi0 + 0.9, spot.y), 0.0, 0))
	var eye_start: Vector3 = m.cam.fp_eye
	sc.on_frame({"sim_id": 3}, data2)
	await process_frame
	var step1: float = m.cam.fp_eye.distance_to(eye_start)
	check(step1 < 1.2 - 0.05, "eye does not jump to the new snapshot in one frame (moved %.3f m)" % step1)
	for _i in 90:
		await process_frame
	var target_eye := Vector3(moved.x, moved.y + 0.65, moved.z)
	check(m.cam.fp_eye.distance_to(target_eye) < 0.05, "eye converges smoothly onto the agent (%.3f m left)" % m.cam.fp_eye.distance_to(target_eye))
	var slot: int = sc.fp_slot
	commands.clear()
	check(sc.handle_fp_input(key_event(KEY_ESCAPE)), "Esc is handled in first person")
	check(sc.fp_slot == -1, "Esc releases fp_slot")
	check(not m.cam.first_person, "camera leaves first person")
	check(Input.get_mouse_mode() != Input.MOUSE_MODE_CAPTURED, "mouse is released")
	check(int(last_command("player_control").get("slot", -9)) == -1, "server player_control override cleared")
	check(sc.hud.btn_fp.text == "1st Person (V)", "HUD button restored")
	await process_frame
	check(sc.puppets[slot].body.visible, "controlled agent mannequin visible again after exit")
	check(m.cam.blend_left >= 0.0 and m.cam.following, "camera returns to a following 3rd-person view")
	sc.toggle_first_person()
	check(sc.fp_slot == slot, "V re-enters first person on the selected agent")
	check(sc.handle_fp_input(key_event(KEY_V)), "V is handled in first person")
	check(sc.fp_slot == -1 and sc.puppets[slot].body.visible, "V exits first person and restores the mannequin")
	sc.clear_agents()
	await process_frame
	print("PASS 2/4 first person: no yaw crash, hidden mannequin, mouse look (+/-80 deg), WASD along look, smooth eye, clean exit")


func test_objects(m) -> void:
	var sc = m.sim_client
	sc.state = "running"
	commands.clear()
	sc.apply_floor(0)
	await process_frame
	check(sc.shown_floor_index() == 0, "showing floor 1")
	var fy: float = m.levels[0]
	var anchor: Vector2 = sc.floor_anchor(0)
	look_at_floor(m, anchor, fy)
	await process_frame
	look_at_floor(m, anchor, fy)
	sc.on_place_prop_requested("table")
	check(sc.prop_kind == "table" and sc.prop_ghost != null, "Table button enters click-to-place mode with a ghost")
	var ghost_mesh: MeshInstance3D = null
	for c in sc.prop_ghost.get_children():
		if c is MeshInstance3D:
			ghost_mesh = c
	check(ghost_mesh != null and ghost_mesh.material_override.albedo_color.a < 1.0, "placement ghost is translucent")
	check(not sc.can_left_pan(Vector2(5, 5)) and sc.is_left_pan_blocked(), "left pan is blocked while placing")
	sc.update_prop_ghost(null, true)
	check(sc.inside_floor(0, sc.prop_spot), "no-hit fallback keeps the ghost inside the building")
	var screen: Vector2 = m.cam.unproject_position(Vector3(anchor.x, fy, anchor.y))
	sc.update_prop_ghost(screen, true)
	check(sc.prop_spot.distance_to(anchor) < 0.06, "ghost tracks the mouse raycast on the floor plane")
	check(absf(sc.prop_ghost.get_meta("target").y - (fy + 0.39)) < 0.001, "table ghost snaps to floor height")
	check(sc.handle_world_input(mouse_button(screen, true)), "LMB places during placement")
	var table_id: String = sc.obj_selected
	check(table_id != "" and sc.private.has(table_id), "table placed and auto-selected")
	var t: Dictionary = sc.private.get(table_id, {})
	check(t.get("kind", "") == "table" and int(t.get("floor", -1)) == 0, "table recorded on floor 1")
	check(Vector2(t.pos.x, t.pos.z).distance_to(anchor) < 0.06 and absf(t.pos.y - (fy + 0.39)) < 0.001, "table placed at the cursor on the floor")
	check(sc.prop_kind == "", "placement mode ends after LMB")
	check(last_command("object_add").get("id", "") == table_id, "object_add synced to the server")
	sc.on_place_prop_requested("exit_sign")
	var sign_spot: Vector2 = sc.interior_point(0, anchor + Vector2(1.5, 0.0))
	var sign_screen: Vector2 = m.cam.unproject_position(Vector3(sign_spot.x, fy, sign_spot.y))
	var sign_id: String = sc.place_prop_at(sign_screen)
	var sgn: Dictionary = sc.private.get(sign_id, {})
	check(sgn.get("kind", "") == "exit_sign", "exit sign placed")
	check(absf(float(sgn.pos.y) - (fy + 2.25)) < 0.001, "exit sign mounted at floor + 2.25 m (%.3f)" % (float(sgn.pos.y) - fy))
	check(Vector2(sgn.pos.x, sgn.pos.z).distance_to(sign_spot) < 0.08, "exit sign follows the floor raycast")
	sc.on_place_prop_requested("chair")
	var area: Rect2 = m.building_area()
	var far := area.end + Vector2(25.0, 25.0)
	var far_screen: Vector2 = m.cam.unproject_position(Vector3(far.x, fy, far.y))
	var chair_id: String = sc.place_prop_at(far_screen)
	var ch: Dictionary = sc.private.get(chair_id, {})
	check(not ch.is_empty() and sc.inside_floor(0, Vector2(ch.pos.x, ch.pos.z)), "click outside the building is clamped inside the floor")
	check(not ch.is_empty() and Vector2(ch.pos.x, ch.pos.z).distance_to(far) < far.distance_to(anchor), "clamped placement lands near the clicked edge")
	sc.select_object(chair_id)
	check(sc.handle_world_input(key_event(KEY_BACKSPACE)) and not sc.private.has(chair_id), "Backspace removes the selected object")
	sc.on_place_prop_requested("lamp")
	check(sc.handle_world_input(mouse_button(screen, true, MOUSE_BUTTON_RIGHT)) and sc.prop_kind == "", "RMB cancels placement")
	sc.on_place_prop_requested("lamp")
	check(sc.handle_world_input(key_event(KEY_ESCAPE)) and sc.prop_kind == "", "Esc cancels placement")
	sc.select_object("")
	look_at_floor(m, anchor, fy)
	await process_frame
	look_at_floor(m, anchor, fy)
	var table_screen: Vector2 = m.cam.unproject_position(t.pos)
	check(sc.object_at(table_screen) == table_id, "ray-AABB hit test finds the table")
	check(not sc.can_left_pan(table_screen), "camera will not pan when pressing on an object")
	check(sc.handle_world_input(mouse_button(table_screen, true)), "LMB on object is consumed")
	check(sc.obj_selected == table_id and sc.obj_dragging, "LMB selects the table and starts dragging")
	await process_frame
	check(sc.select_highlight.visible, "selection highlight visible")
	check(sc.select_highlight.transform.origin.distance_to(t.pos) < 0.001, "highlight wraps the selected object")
	check(sc.hud.hint.text.begins_with("Selected Table: LMB drag move | R/Shift+R rotate | W/S floor | Del remove | Esc deselect"), "HUD shows the selection hint")
	check(sc.is_left_pan_blocked(), "left pan blocked while dragging")
	check(sc.is_ws_blocked(), "camera W/S fly blocked while an object is selected")
	var grab_world: Vector2 = plane_hit_2d(m, table_screen, t.pos.y)
	var target2: Vector2 = sc.interior_point(0, Vector2(t.pos.x, t.pos.z) + Vector2(0.5, 0.0))
	var delta2 := target2 - Vector2(t.pos.x, t.pos.z)
	var drag_screen: Vector2 = m.cam.unproject_position(Vector3(grab_world.x + delta2.x, t.pos.y, grab_world.y + delta2.y))
	var before_pos: Vector3 = t.pos
	commands.clear()
	check(sc.handle_world_input(mouse_motion(drag_screen)), "drag motion consumed")
	check(Vector2(t.pos.x, t.pos.z).distance_to(target2) < 0.08, "drag moves the table across the floor (%.3f m off)" % Vector2(t.pos.x, t.pos.z).distance_to(target2))
	check(absf(t.pos.y - before_pos.y) < 0.0001, "drag keeps the table on its floor")
	check(sc.handle_world_input(mouse_button(drag_screen, false)) and not sc.obj_dragging, "LMB release ends dragging")
	var upd: Dictionary = last_command("object_update")
	check(upd.get("id", "") == table_id and upd.get("pos", Vector3.ZERO).distance_to(t.pos) < 0.0001, "object_update synced after drag")
	check(t.node.position.distance_to(t.pos) < 0.0001, "client node follows the moved object")
	sc.handle_world_input(key_event(KEY_R))
	check(absf(t.rot - deg_to_rad(15.0)) < 0.0001, "R rotates +15 deg")
	sc.handle_world_input(key_event(KEY_R, true))
	sc.handle_world_input(key_event(KEY_R, true))
	check(absf(t.rot - deg_to_rad(-15.0)) < 0.0001, "Shift+R rotates -15 deg")
	check(absf(float(last_command("object_update").get("rot", 0.0)) - deg_to_rad(-15.0)) < 0.0001, "rotation synced to the server")
	sc.handle_world_input(key_event(KEY_W))
	check(int(t.floor) == 1 and absf(t.pos.y - (float(m.levels[1]) + 0.39)) < 0.001, "W moves the table up one floor")
	check(sc.shown_floor_index() == 1, "view follows the object to the new floor")
	check(absf(float(last_command("object_update").get("pos", Vector3.ZERO).y) - t.pos.y) < 0.0001, "floor change synced to the server")
	sc.handle_world_input(key_event(KEY_S))
	check(int(t.floor) == 0 and absf(t.pos.y - (fy + 0.39)) < 0.001, "S moves the table back down")
	sc.handle_world_input(key_event(KEY_S))
	check(int(t.floor) == 0, "S clamps at the bottom floor")
	sc.select_object(sign_id)
	sc.handle_world_input(key_event(KEY_R))
	var sdir: Vector2 = sgn.dir
	check(sdir.distance_to(Vector2(cos(deg_to_rad(15.0)), -sin(deg_to_rad(15.0)))) < 0.0001, "R on an exit sign updates its direction vector")
	check(last_command("object_update").get("dir", Vector2.ZERO).distance_to(sdir) < 0.0001, "exit sign direction synced")
	sc.handle_world_input(key_event(KEY_W))
	check(absf(float(sgn.pos.y) - (float(m.levels[1]) + 2.25)) < 0.001, "exit sign keeps its 2.25 m mount on the new floor")
	sc.handle_world_input(key_event(KEY_ESCAPE))
	check(sc.obj_selected == "" and not sc.select_highlight.visible, "Esc deselects")
	sc.select_object(table_id)
	commands.clear()
	check(sc.handle_world_input(key_event(KEY_DELETE)), "Delete consumed for selected object")
	check(not sc.private.has(table_id) and sc.obj_selected == "", "Delete removes the table on the client")
	check(last_command("object_remove").get("id", "") == table_id, "object_remove synced to the server")
	sc.apply_floor(0)
	sc.clear_private()
	sc.state = "idle"
	print("PASS 3/4 objects: ghost placement, fallback & clamping, select by ray, drag, R rotate, W/S floor, Delete, server sync")


func plane_hit_2d(m, screen: Vector2, y: float) -> Vector2:
	var p = preload("res://rl/viewer_controls.gd").plane_point(m.cam, screen, y)
	return p if p != null else Vector2.ZERO


func test_server_sync() -> void:
	var world = WorldScript.new()
	var list := [{"id": "sim:p1", "kind": "table", "size": Vector3(1.4, 0.78, 0.8), "pos": Vector3(1, 0.39, 1), "rot": 0.0, "dir": Vector2.ZERO},
		{"id": "sim:p2", "kind": "exit_sign", "size": Vector3(0.48, 0.24, 0.06), "pos": Vector3(2, 2.25, 2), "rot": 0.0, "dir": Vector2.ZERO}]
	var merged: Array = world.merge_user_object(list, {"id": "sim:p1", "kind": "table", "size": Vector3(1.4, 0.78, 0.8), "pos": Vector3(3, 3.29, 4), "rot": 0.5, "dir": Vector2.ZERO})
	check(merged.size() == 2 and merged[0].pos == Vector3(3, 3.29, 4) and is_equal_approx(merged[0].rot, 0.5), "rl_world merges an updated object in place")
	var added: Array = world.merge_user_object(merged, {"id": "sim:p3", "kind": "lamp", "size": Vector3(0.42, 1.75, 0.42), "pos": Vector3(0, 0.875, 0), "rot": 0.0})
	check(added.size() == 3, "rl_world appends unknown objects")
	var link = SimLinkScript.new()
	link.world = world
	world.user_objects = list
	link.handle({"type": "object_update", "object": {"id": "sim:p2", "kind": "exit_sign", "size": Vector3(0.48, 0.24, 0.06), "pos": Vector3(5, 2.25, 5), "rot": 0.26, "dir": Vector2(0.97, -0.26)}})
	check(link.pending_objects != null and link.pending_objects.size() == 2, "sim_link queues the in-place update")
	check(link.pending_objects[1].pos == Vector3(5, 2.25, 5) and link.pending_objects[1].dir.distance_to(Vector2(0.97, -0.26)) < 0.0001, "sim_link update carries position and sign direction")
	var host = SimHostScript.new()
	host.sessions[42] = {"peer": 42, "sim_id": 1, "stream": null, "private": {}, "sent_mark": -1, "follow_scene": false, "layout": {}}
	host.command(42, "object_add", {"id": "p9", "kind": "table", "size": Vector3(1.4, 0.78, 0.8), "pos": Vector3(1, 0.39, 1), "rot": 0.0})
	host.command(42, "object_update", {"id": "p9", "kind": "table", "size": Vector3(1.4, 0.78, 0.8), "pos": Vector3(2, 0.39, 2), "rot": 0.25})
	check(host.sessions[42].private.has("sim:p9") and host.sessions[42].private["sim:p9"].pos == Vector3(2, 0.39, 2), "sim_host stores object_update")
	host.command(42, "object_remove", {"id": "p9"})
	check(not host.sessions[42].private.has("sim:p9"), "sim_host removes objects")
	host.sessions.clear()
	host.free()
	link.free()
	world.free()
	print("PASS 3b/4 server sync chain: sim_host -> sim_link -> rl_world object_update/remove")


func find_all(node: Node, cls: String) -> Array:
	var out := []
	for c in node.get_children():
		if c.is_class(cls):
			out.append(c)
		out.append_array(find_all(c, cls))
	return out


func test_exit_sign(m) -> void:
	var sc = m.sim_client
	for sign_node in [sc.build_prop_node("exit_sign", sc.PROP_SPECS.exit_sign), WorldScript.make_exit_sign()]:
		var meshes := find_all(sign_node, "MeshInstance3D")
		var housing: MeshInstance3D = null
		var face: MeshInstance3D = null
		for mi in meshes:
			if mi.mesh is BoxMesh and mi.mesh.size.is_equal_approx(Vector3(0.48, 0.24, 0.06)):
				housing = mi
			if mi.mesh is BoxMesh and mi.mesh.size.is_equal_approx(Vector3(0.44, 0.20, 0.064)):
				face = mi
		check(housing != null, "white housing BoxMesh 0.48 x 0.24 x 0.06")
		if housing != null:
			var hm: StandardMaterial3D = housing.material_override
			check(hm.albedo_color.r > 0.9 and hm.albedo_color.g > 0.9 and hm.albedo_color.b > 0.9, "housing is bright white")
			check(hm.emission_enabled and hm.emission.is_equal_approx(Color.WHITE) and hm.emission_energy_multiplier < 0.5, "housing has subtle white emission")
		check(face != null, "green face BoxMesh 0.44 x 0.20 x 0.064")
		if face != null:
			var fm: StandardMaterial3D = face.material_override
			check(fm.albedo_color.is_equal_approx(Color(0.06, 0.58, 0.18)), "face albedo emerald green")
			check(fm.emission_enabled and fm.emission.is_equal_approx(Color(0.08, 0.72, 0.24)) and is_equal_approx(fm.emission_energy_multiplier, 0.9), "face has green emission at 0.9")
		var labels := find_all(sign_node, "Label3D")
		check(labels.size() == 2, "exactly two Label3D (front & back), got %d" % labels.size())
		var zs := []
		for lbl in labels:
			check(lbl.text == "EXIT" and not "->" in lbl.text, "label text is EXIT without arrow")
			check(lbl.billboard == BaseMaterial3D.BILLBOARD_DISABLED, "label is not billboarded")
			check(lbl.font_size == 64 and is_equal_approx(lbl.pixel_size, 0.0022) and lbl.outline_size == 0, "label font 64, pixel 0.0022, no outline")
			check(lbl.modulate.is_equal_approx(Color.WHITE), "label is white")
			zs.append(snappedf(lbl.position.z, 0.0001))
			if lbl.position.z < 0.0:
				check(absf(absf(lbl.rotation.y) - PI) < 0.001, "back label rotated PI")
			else:
				check(absf(lbl.rotation.y) < 0.001, "front label faces +Z")
		zs.sort()
		check(zs == [-0.033, 0.033], "labels sit flush at -0.033 / +0.033 (%s)" % str(zs))
		if face != null:
			check(absf(zs[1]) > face.mesh.size.z * 0.5, "front label is in front of the face (no z-fighting)")
		var lights := find_all(sign_node, "OmniLight3D")
		check(lights.size() == 1, "one green OmniLight3D")
		if lights.size() == 1:
			var lt: OmniLight3D = lights[0]
			check(lt.light_color.is_equal_approx(Color(0.15, 0.95, 0.35)) and is_equal_approx(lt.light_energy, 0.45) and is_equal_approx(lt.omni_range, 2.8), "light color/energy/range match")
		sign_node.free()
	print("PASS 4/4 exit sign: white housing, emerald emissive face, two flush non-billboard EXIT labels, green omni light")
