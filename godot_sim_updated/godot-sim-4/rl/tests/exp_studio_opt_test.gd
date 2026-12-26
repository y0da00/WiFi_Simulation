extends SceneTree

const BuildingLoader = preload("res://building_loader.gd")
const NavGrid = preload("res://rl/nav_grid.gd")
const OptimizerScript = preload("res://rl/evac_optimizer.gd")
const ChromeScript = preload("res://rl/studio_chrome.gd")
const HudScript = preload("res://rl/rl_hud.gd")
const SimClientScript = preload("res://rl/sim_client.gd")
const BUILDINGS = ["res://buildings/1098.json", "res://buildings/2143.json"]
const SIZES = [Vector2(1280, 720), Vector2(1600, 900), Vector2(1920, 1080), Vector2(2560, 1440)]
const HOSTS = [Rect2(), Rect2(8, 8, 300, 36), Rect2(8, 8, 700, 40)]
const WATCHDOG_SECONDS = 600.0
const LEGACY_SIGNALS = ["floor_up_pressed", "floor_down_pressed", "floor_top_pressed", "floor_bottom_pressed", "floor_follow_pressed",
	"spawn_popup_confirmed", "exit_toggle_requested", "time_limit_requested", "place_prop_requested", "clear_props_requested",
	"preset_requested", "ignite_fire_requested", "clear_fire_requested", "memory_loss_toggled", "first_person_toggled",
	"lighting_toggled", "attention_toggled", "glb_import_requested", "play_pause_requested", "reset_requested", "speed_requested",
	"camera_mode_requested", "floor_view_requested", "home_requested", "report_toggle_requested", "baseline_save_requested",
	"baseline_clear_requested", "heatmap_toggled", "trails_toggled", "ceilings_toggle_requested", "labels_toggled",
	"spawn_count_requested", "agent_place_toggle_requested", "agents_per_floor_requested", "breach_mode_toggled",
	"restore_walls_requested", "scenario_save_requested", "scenario_load_requested", "report_export_requested",
	"timeline_scrubbed", "timeline_step_requested", "timeline_live_requested", "minimap_toggled", "studio_background_toggled"]
const LEGACY_METHODS = ["set_sim_state", "set_camera_mode", "set_floor_info", "select_tab", "open_tab", "toggle_tools", "toggle_inspector",
	"set_kpis", "set_agent_card", "set_attention_rows", "set_stats", "set_legend", "set_legend_visible", "toggle_legend", "show_report",
	"show_summary", "hide_summary", "report_visible", "set_controls", "set_help", "toggle_help", "toggle_all", "set_timeline_enabled",
	"set_timeline", "set_minimap_visible", "set_minimap_title", "show_toast", "set_hint", "open_spawn_popup", "configure_spawn_floors",
	"set_exits", "set_timer", "set_layout_mode", "reserve_rect", "force_hud_size", "layout_panels", "docked_rects",
	"overlapping_pairs", "center_bounds", "set_toggle_state", "set_breach_count", "scenario_name", "top_bar_rect", "chip_text", "chip_color"]

var failures := []
var passes := 0
var started_ms := 0
var finished := false
var routed := []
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


func frames(n: int) -> void:
	for _i in n:
		await process_frame


func run_tests() -> void:
	await process_frame
	var t0 := Time.get_ticks_msec()
	for path in BUILDINGS:
		await test_exit_optimizer(path)
	print("PASS 1/6 exit placement optimizer: ranked real exterior exits on 1098 + 2143, pins, apply + revert (%d ms)" % (Time.get_ticks_msec() - t0))
	t0 = Time.get_ticks_msec()
	await test_bottlenecks_and_safety("res://buildings/2143.json")
	print("PASS 2/6 bottleneck auditor + layout safety auditor (%d ms)" % (Time.get_ticks_msec() - t0))
	t0 = Time.get_ticks_msec()
	await test_studio_ui()
	print("PASS 3/6 studio chrome: menus, workspaces, outliner, inspector, status bar, routing (%d ms)" % (Time.get_ticks_msec() - t0))
	t0 = Time.get_ticks_msec()
	await test_layout_sweep()
	print("PASS 4/6 zero-overlap layout across 4 resolutions x 4 workspaces x 3 host rects (%d ms)" % (Time.get_ticks_msec() - t0))
	t0 = Time.get_ticks_msec()
	await test_client_integration()
	print("PASS 5/6 client-server integration: studio HUD + optimizer through sim_client (%d ms)" % (Time.get_ticks_msec() - t0))
	t0 = Time.get_ticks_msec()
	await test_server_edit()
	print("PASS 6/6 server world applies + reverts optimizer edits live (%d ms)" % (Time.get_ticks_msec() - t0))
	finished = true
	if failures.is_empty():
		print("ALL STUDIO + OPTIMIZER TESTS PASSED (%d checks)" % passes)
		quit(0)
	else:
		print("STUDIO + OPTIMIZER TESTS FAILED: %d of %d checks failed" % [failures.size(), failures.size() + passes])
		for f in failures:
			print("  - %s" % f)
		quit(1)


func build(path: String) -> Dictionary:
	var loader = BuildingLoader.new()
	check(loader.load_file(path) == "", "loader parses %s" % path)
	var holder := Node3D.new()
	root.add_child(holder)
	loader.build_visuals(holder)
	var grid = NavGrid.new()
	grid.build(loader, -1)
	check(not grid.floors.is_empty(), "nav grid builds for %s" % path)
	var opt = OptimizerScript.new()
	root.add_child(opt)
	opt.setup(grid, loader, null, holder, loader)
	return {"loader": loader, "nav": grid, "opt": opt, "holder": holder}


func teardown(b: Dictionary) -> void:
	b.opt.clear_pins()
	b.opt.queue_free()
	b.holder.queue_free()


func max_field_diff(a: Dictionary, b: Dictionary, nfloors: int) -> float:
	var worst := 0.0
	for fi in nfloors:
		var da: PackedFloat32Array = a.dist[fi]
		var db: PackedFloat32Array = b.dist[fi]
		for i in da.size():
			if da[i] == INF and db[i] == INF:
				continue
			if da[i] == INF or db[i] == INF:
				return INF
			worst = maxf(worst, absf(da[i] - db[i]))
	return worst


func test_exit_optimizer(path: String) -> void:
	var b := build(path)
	var opt = b.opt
	var grid = b.nav
	var tag := path.get_file()
	var base = opt.compute_baseline()
	check(base != null and base.mean_s > 0.0 and is_finite(base.mean_s) and base.unreach_w == 0.0, "%s baseline mean %.1f s finite, all occupants reachable" % [tag, base.mean_s if base != null else -1.0])
	var nav_diff := 0.0
	for f in grid.floors:
		for i in grid.width * grid.height:
			var a: float = f.distance[i]
			var c: float = opt.base_field.dist[f.index][i]
			if a == INF and c == INF:
				continue
			nav_diff = maxf(nav_diff, absf(a - c))
	check(nav_diff < 0.001, "%s optimizer multi-floor Dijkstra reproduces nav_grid distances (max diff %.5f)" % [tag, nav_diff])
	var g = grid.floors[grid.ground]
	var exits_before: int = g.all_exits.size()
	var cands: Array = opt.run_exit_optimizer(3)
	check(cands.size() >= 1 and cands.size() <= 3, "%s optimizer returns 1-3 candidates (%d)" % [tag, cands.size()])
	if cands.is_empty():
		teardown(b)
		return
	var ranks_ok := true
	var scores_ok := true
	var gap_ok := true
	var width_ok := true
	var floor_ok := true
	var exit_gap_ok := true
	for i in cands.size():
		var c = cands[i]
		if c.rank != i + 1:
			ranks_ok = false
		if i > 0 and c.score > cands[i - 1].score + 0.000001:
			scores_ok = false
		for j in range(i + 1, cands.size()):
			if c.center.distance_to(cands[j].center) < OptimizerScript.PIN_GAP - 0.001:
				gap_ok = false
		if c.width_m < 1.2 - 0.001:
			width_ok = false
		if c.floor_index != grid.ground:
			floor_ok = false
		for e in g.all_exits:
			if c.center.distance_to(e) < OptimizerScript.EXIT_GAP:
				exit_gap_ok = false
	check(ranks_ok and scores_ok, "%s candidates ranked #1..#%d by non-increasing score" % [tag, cands.size()])
	check(gap_ok and width_ok, "%s candidates are >= 4 m apart and >= 1.2 m wide" % tag)
	check(floor_ok and exit_gap_ok, "%s candidates sit on the exterior ground floor, >= 3 m from existing exits" % tag)
	var c1 = cands[0]
	check(c1.deltas.mean_pct > 0.0 and c1.deltas.clear_pct > 0.0 and c1.deltas.p95_pct >= 0.0, "%s #1 strictly improves mean travel (-%.1f%%) and clearance T-clear (-%.1f%%), P95 -%.1f%%" % [tag, c1.deltas.mean_pct, c1.deltas.clear_pct, c1.deltas.p95_pct])
	check(c1.deltas.mean_s_after < c1.deltas.mean_s_before and c1.deltas.t_clear_after < c1.deltas.t_clear_before, "%s #1 projected mean %.1f -> %.1f s, T-clear %.1f -> %.1f s" % [tag, c1.deltas.mean_s_before, c1.deltas.mean_s_after, c1.deltas.t_clear_before, c1.deltas.t_clear_after])
	var outside: PackedByteArray = grid.exterior_mask(g)
	var exterior_ok := true
	for c in cands:
		var probe: Vector2 = c.wall_center + Vector2(c.normal.x, c.normal.z) * (c.wall_depth * 0.5 + 0.4)
		var idx: int = grid.cell_at(probe)
		if idx < 0 or outside[idx] != 1:
			exterior_ok = false
		for cell in c.exit_cells:
			if not g.walkable(cell):
				exterior_ok = false
	check(exterior_ok, "%s every candidate opens a walkable interior strip onto the building exterior" % tag)
	var pins: Array = opt.overlay_nodes("exit_pin")
	var labels_ok := pins.size() == cands.size()
	for p in pins:
		var has_label := false
		for ch in p.get_children():
			if ch is Label3D and ch.text.begins_with("#%d" % int(p.get_meta("rank"))) and ch.no_depth_test and ch.billboard == BaseMaterial3D.BILLBOARD_ENABLED:
				has_label = true
		labels_ok = labels_ok and has_label and p.is_inside_tree()
	check(labels_ok, "%s %d glowing 3D pins with floating rank labels (#1..#%d)" % [tag, pins.size(), cands.size()])
	var prune_ok := true
	var worst := 0.0
	for c in cands:
		var d := max_field_diff(opt.full_field_with(c), opt.delta_field_with(c), grid.floors.size())
		worst = maxf(worst, d)
		if d > 0.001:
			prune_ok = false
	check(prune_ok, "%s pruned delta-Dijkstra equals full min(D0, De) re-solve on every cell (max diff %.5f)" % [tag, worst])
	var sig_a := []
	for c in cands:
		sig_a.append([c.center, snappedf(c.score, 0.000001), c.exit_cells])
	var again: Array = opt.run_exit_optimizer(3)
	var sig_b := []
	for c in again:
		sig_b.append([c.center, snappedf(c.score, 0.000001), c.exit_cells])
	check(str(sig_a) == str(sig_b), "%s optimizer is deterministic across runs" % tag)
	c1 = again[0]
	var bytes0: PackedByteArray = opt.grid_bytes()
	var dist0: PackedFloat32Array = g.distance.duplicate()
	var res: Dictionary = opt.apply_candidate(1)
	check(bool(res.get("ok", false)), "%s Apply Candidate #1 succeeds (%s)" % [tag, str(res.get("message", res.get("reason", "")))])
	check(g.all_exits.size() == exits_before + 1 and g.exits.size() == g.all_exits.size() - g.blocked_indices.size(), "%s nav_grid gains a real exit (%d -> %d)" % [tag, exits_before, g.all_exits.size()])
	var cells_ok := true
	for cell in c1.exit_cells:
		if g.exit[cell] != 1 or g.distance[cell] != 0.0:
			cells_ok = false
	check(cells_ok, "%s candidate cells are EXIT cells at distance 0 in nav_grid" % tag)
	var improved := 0
	for i in dist0.size():
		if g.distance[i] < dist0[i] - 0.01:
			improved += 1
	check(improved > 50, "%s live nav distances drop for %d cells after opening the exit" % [tag, improved])
	check(absf(float(res.get("predicted_mean_s", -1.0)) - float(res.get("actual_mean_s", -2.0))) < 0.001, "%s applied mean %.4f s matches prediction %.4f s" % [tag, float(res.get("actual_mean_s", 0.0)), float(res.get("predicted_mean_s", 0.0))])
	var portals: Array = opt.overlay_nodes("exit_portal")
	check(portals.size() == 1, "%s exit portal frame spawned on the building" % tag)
	var edit = opt.edits[-1]
	var hidden_ok := true
	for n in edit.hidden_nodes:
		if n.visible:
			hidden_ok = false
	for sh in edit.disabled_colliders:
		if not sh.disabled:
			hidden_ok = false
	check(hidden_ok, "%s %d intersecting wall node(s) hidden with colliders disabled" % [tag, edit.hidden_nodes.size()])
	var ab: Dictionary = opt.get_ab_report()
	check(ab.has("mean_s") and float(ab.mean_s[2]) > 0.0, "%s A/B report shows mean egress improvement %.1f%%" % [tag, float(ab.mean_s[2]) if ab.has("mean_s") else 0.0])
	check(opt.grid_bytes() != bytes0, "%s grid bytes change while the edit is applied" % tag)
	var hidden_nodes: Array = edit.hidden_nodes.duplicate()
	check(opt.undo(), "%s undo succeeds" % tag)
	check(opt.grid_bytes() == bytes0 and g.distance == dist0, "%s undo restores nav_grid byte-identically" % tag)
	check(g.all_exits.size() == exits_before and opt.edit_count() == 0, "%s exits and edit stack back to baseline" % tag)
	var vis_ok := true
	for n in hidden_nodes:
		if is_instance_valid(n) and not n.visible:
			vis_ok = false
	check(vis_ok and opt.overlay_nodes("exit_portal").is_empty(), "%s walls visible again and portal freed after revert" % tag)
	opt.apply_candidate(2 if again.size() > 1 else 1)
	opt.apply_candidate(1)
	check(opt.edit_count() == 2, "%s two stacked candidate edits" % tag)
	check(opt.revert_all() == 2 and opt.grid_bytes() == bytes0, "%s revert_all unwinds the stack to baseline" % tag)
	opt.clear_pins()
	check(opt.overlay_nodes("exit_pin").is_empty(), "%s Clear Optimization Pins removes pins" % tag)
	var md_path := "user://studio_opt_test_report.md"
	var csv_path := "user://studio_opt_test_report.csv"
	check(opt.export_report(md_path, "md") != "" and FileAccess.get_file_as_string(md_path).contains("Recommended exit locations"), "%s Markdown report exported" % tag)
	check(opt.export_report(csv_path, "csv") != "" and FileAccess.get_file_as_string(csv_path).begins_with("section,rank"), "%s CSV report exported" % tag)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(md_path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(csv_path))
	var gen: int = opt.request_async(&"exits")
	var gen_stale: int = gen
	gen = opt.request_async(&"exits")
	check(not opt.accept_async(&"exits", gen_stale) and opt.accept_async(&"exits", gen), "%s stale async generations are discarded" % tag)
	var key0: int = opt.cache_key
	opt.set_hazard_cells(grid.ground, [0])
	opt.ensure_cache()
	check(opt.cache_key != key0, "%s grid/hazard change invalidates the cache key" % tag)
	teardown(b)
	await frames(1)


func test_bottlenecks_and_safety(path: String) -> void:
	var b := build(path)
	var opt = b.opt
	var grid = b.nav
	opt.compute_baseline()
	var bns: Array = opt.run_bottleneck_audit()
	check(bns.size() >= 1, "bottleneck auditor finds %d real choke point(s)" % bns.size())
	if bns.is_empty():
		teardown(b)
		return
	var rec_ok := true
	var fixable := []
	for bn in bns:
		if bn.recommendation == "" or bn.summary == "" or bn.b_index < OptimizerScript.B_WATCH:
			rec_ok = false
		if bn.fix != &"":
			fixable.append(bn)
	check(rec_ok, "every bottleneck carries a B index, summary and engineering recommendation")
	check(not fixable.is_empty(), "%d bottleneck(s) offer a one-click Test Fix" % fixable.size())
	var kinds := {}
	for bn in bns:
		kinds[OptimizerScript.KIND_NAMES[bn.kind]] = true
	check(kinds.has("DOORWAY"), "a doorway bottleneck is classified (%s)" % str(kinds.keys()))
	var rings: Array = opt.overlay_nodes("bottleneck_ring")
	check(rings.size() == bns.size(), "%d pulsing amber/red 3D rings rendered" % rings.size())
	var mat: StandardMaterial3D = null
	for ch in rings[0].get_children():
		if ch is MeshInstance3D and ch.has_meta("pulse"):
			mat = ch.material_override
			break
	await frames(2)
	var e1: float = mat.emission_energy_multiplier if mat != null else 0.0
	await create_timer(0.2).timeout
	var e2: float = mat.emission_energy_multiplier if mat != null else 0.0
	check(mat != null and absf(e1 - e2) > 0.0001, "rings pulse (emission %.2f -> %.2f)" % [e1, e2])
	var door = bns[0]
	for bn in bns:
		if bn.kind == OptimizerScript.BnKind.DOORWAY:
			door = bn
			break
	var samples := []
	var c := Vector2(door.world_pos.x, door.world_pos.z)
	for i in 14:
		samples.append([c + Vector2(cos(i * 0.9), sin(i * 0.9)) * 0.25, door.floor_index])
	for k in 30:
		opt.ingest_density(samples, 0.5)
	var hot: Array = opt.run_bottleneck_audit()
	var red := false
	for bn in hot:
		if bn.floor_index == door.floor_index and Vector2(bn.world_pos.x, bn.world_pos.z).distance_to(c) < 2.0 and bn.b_index >= OptimizerScript.B_RED:
			red = true
	check(red, "injected live crowd density at the doorway escalates it to RED (B >= 0.75)")
	bns = opt.bottlenecks
	var widen = null
	for bn in bns:
		if bn.fix == &"widen":
			widen = bn
			break
	check(widen != null, "narrow doorway gets a widen-doorway fix")
	if widen != null:
		var bytes0: PackedByteArray = opt.grid_bytes()
		var before: float = opt.current_metrics.t_clear_s
		var res: Dictionary = opt.apply_fix(widen.id)
		check(bool(res.get("ok", false)) and opt.grid_bytes() != bytes0, "Test Fix widens the doorway on nav_grid (%s)" % str(res.get("message", res.get("reason", ""))))
		check(float(res.get("delta_mean_pct", -1.0)) >= 0.0, "widening never lengthens mean egress (%.2f%%), T-clear %.1f s" % [float(res.get("delta_mean_pct", 0.0)), before])
		check(opt.undo() and opt.grid_bytes() == bytes0, "widen fix reverts byte-identically")
	opt.clear_density()
	var g = grid.floors[door.floor_index]
	var block := {"id": "doorblock", "kind": "box", "pos": Vector3(c.x, g.y + 0.5, c.y), "size": Vector3(0.6, 1.0, 0.6), "rot": 0.0}
	var spot := open_room_spot(opt, grid)
	var calm := {"id": "calm", "kind": "chair", "pos": Vector3(spot.x, grid.floors[grid.ground].y + 0.42, spot.y), "size": Vector3(0.3, 0.85, 0.3), "rot": 0.0}
	opt.set_props([block, calm])
	var issues: Array = opt.run_safety_audit()
	var flagged = null
	var calm_issue = null
	for i in issues:
		if i.prop_id == "doorblock":
			flagged = i
		if i.prop_id == "calm":
			calm_issue = i
	check(flagged != null and flagged.sev >= OptimizerScript.Sev.HIGH, "prop in the egress doorway flagged %s: %s" % [OptimizerScript.SEV_NAMES[flagged.sev] if flagged != null else "none", flagged.reason if flagged != null else ""])
	check(calm_issue == null or calm_issue.sev == OptimizerScript.Sev.LOW, "chair in an open room is not flagged above LOW")
	check(opt.overlay_nodes("safety_issue").size() == issues.size(), "safety issues render severity markers")
	var bytes1: PackedByteArray = opt.grid_bytes()
	var rem: Dictionary = opt.remove_prop("doorblock")
	check(bool(rem.get("ok", false)) and opt.grid_bytes() != bytes1 and opt.props.size() == 1, "remove_prop clears the obstruction from nav_grid")
	check(opt.undo() and opt.grid_bytes() == bytes1 and opt.props.size() == 2, "remove_prop is reversible")
	teardown(b)
	await frames(1)


func open_room_spot(opt, grid) -> Vector2:
	var fi: int = grid.ground
	var e: PackedFloat32Array = opt.edt(fi)
	var fl: PackedFloat32Array = opt.flows[fi]
	var best := -1
	for i in e.size():
		if fl[i] > 0.0 and fl[i] < opt.occupants * 0.01 and (best < 0 or e[i] > e[best]):
			best = i
	return grid.center(best) if best >= 0 else Vector2.ZERO


func find_all(node: Node, cls: String) -> Array:
	var out := []
	for c in node.get_children():
		if c.is_class(cls):
			out.append(c)
		out.append_array(find_all(c, cls))
	return out


func make_hud():
	var hud = HudScript.new()
	root.add_child(hud)
	await frames(2)
	hud.set_studio_mode(true)
	hud.set_floor_info(3, 4, false)
	hud.set_timeline(30, 29, 7.25, 7.25, true)
	hud.set_toggle_state("minimap", true)
	hud.set_legend_visible(true)
	hud.studio_action_requested.connect(func(id, args): routed.append([id, args]))
	await frames(1)
	return hud


func test_studio_ui() -> void:
	var hud = await make_hud()
	var ch = hud.get_chrome()
	check(ch != null and hud.studio_active() and ch.visible, "studio chrome mounts inside the HUD")
	for s in LEGACY_SIGNALS:
		check(hud.has_signal(s), "legacy signal %s preserved" % s)
	for m in LEGACY_METHODS:
		check(hud.has_method(m), "legacy method %s preserved" % m)
	var menus := []
	for c in ch.menu_bar.get_children():
		if c is PopupMenu:
			menus.append(str(c.name))
	check(menus == ChromeScript.MENU_NAMES, "MenuBar has exactly File/Edit/Simulation/View/Optimize/Help (%s)" % str(menus))
	var subs: Dictionary = ch.submenus
	check(subs.has("SpeedMenu") and subs.SpeedMenu.item_count == 5, "Simulation > Speed submenu has 0.25x-4x")
	check(subs.has("PresetsMenu") and subs.PresetsMenu.item_count == HudScript.PRESETS.size(), "Simulation > Scenario Presets submenu lists %d presets" % HudScript.PRESETS.size())
	check(subs.has("CameraMenu") and subs.CameraMenu.item_count == 4, "View > Camera Modes has Orbit/Top-Down/Follow/1st-Person")
	check(subs.has("CutawayMenu") and subs.CutawayMenu.item_count == 5, "View > Floor Cutaway lists All + 4 floors")
	check(subs.has("OverlaysMenu") and subs.OverlaysMenu.item_count == 6, "View > Overlays has Heatmap/Trails/Attention/Minimap/Lighting/Studio")
	var texts := []
	for e in ch.menu_entries():
		texts.append(str(e.path))
	for want in ["File/Save Scenario", "File/Load Scenario", "File/Export Report (CSV)", "File/Export Report (Markdown)", "Edit/Clear Placed Props",
			"Edit/Restore Breached Walls", "Edit/Reset Exits", "Simulation/Play / Pause", "Simulation/Reset", "Simulation/Speed/0.25x",
			"Simulation/Speed/4x", "View/Camera Modes/Top-Down", "View/Floor Cutaway/Floor 2", "View/Overlays/Heatmap", "View/Reset Camera (Home)",
			"Optimize/Run Exit Placement Optimizer", "Optimize/Run Bottleneck Auditor", "Optimize/Run Layout Safety Auditor",
			"Optimize/Clear Optimization Pins", "Optimize/Open A/B Report Card", "Help/Keyboard Shortcuts (F1)", "Help/About / Controls"]:
		check(want in texts, "menu item %s present" % want)
	var emitted := {}
	var speed_seen := []
	hud.play_pause_requested.connect(func(): emitted["play"] = true)
	hud.speed_requested.connect(func(v): speed_seen.append(v))
	hud.camera_mode_requested.connect(func(m): emitted["cam_" + m] = true)
	hud.heatmap_toggled.connect(func(on): emitted["heatmap"] = on)
	hud.floor_view_requested.connect(func(i): emitted["floor"] = i)
	hud.preset_requested.connect(func(p): emitted["preset"] = p)
	var all_routed := true
	var bad := []
	for e in ch.menu_entries():
		if e.action == &"view_classic_hud":
			continue
		if not hud._route_action(e.action, e.args):
			all_routed = false
			bad.append(e.path)
	check(all_routed, "every menu item id routes through _route_action (%s)" % str(bad))
	check(hud._route_action(&"view_classic_hud", {}) and not hud.studio_active(), "View > Classic HUD falls back to the legacy layout")
	hud.set_studio_mode(true)
	await frames(1)
	check(emitted.get("play", false) and speed_seen.has(0.25) and speed_seen.has(4.0) and emitted.get("cam_top", false), "menus drive the existing play / speed / camera signals")
	check(emitted.has("heatmap") and emitted.has("floor") and str(emitted.get("preset", "")) != "", "menus drive overlays, floor cutaway and presets")
	var opt_ids := []
	for r in routed:
		opt_ids.append(r[0])
	check(&"opt_exits" in opt_ids and &"opt_bottlenecks" in opt_ids and &"opt_safety" in opt_ids and &"opt_clear" in opt_ids and &"opt_report" in opt_ids, "Optimize menu forwards optimizer actions to the host")
	check(ch.pills.size() == 4, "workspace switcher has 4 pills")
	var names_ok := true
	for i in 4:
		if not str(ch.pills[i].text) in [ChromeScript.WS_NAMES[i], ChromeScript.WS_SHORT[i]]:
			names_ok = false
	check(names_ok, "pills read Simulate | Design | Analyze | Clean Viewport")
	hud.force_hud_size(Vector2(1920, 1080))
	ch.pills[1].pressed.emit()
	await frames(1)
	check(ch.workspace == ChromeScript.WS.DESIGN and hud.tools_panel.visible and hud.tab_pages[hud.tab_index("Props")].visible, "Design workspace opens the Props palette")
	check(not ch.section_folded(2) and not ch.section_folded(1) and ch.section_folded(0) and not hud.timeline_panel.visible, "Design focuses Selected + Insights and collapses the timeline")
	ch.pills[2].pressed.emit()
	await frames(1)
	check(ch.workspace == ChromeScript.WS.ANALYZE and not hud.btn_tools.visible and hud.timeline_panel.visible and not ch.section_folded(1) and not ch.section_folded(0), "Analyze shows outliner + insights + KPIs + timeline")
	ch.pills[3].pressed.emit()
	await frames(1)
	var vis_keys: Array = hud.studio_rects().keys()
	vis_keys.erase("toast")
	vis_keys.erase("hint")
	vis_keys.sort()
	check(vis_keys == ["chrome_status", "chrome_top"], "Clean Viewport shows only the top bar and status bar (%s)" % str(vis_keys))
	ch.pills[0].pressed.emit()
	await frames(1)
	check(ch.workspace == ChromeScript.WS.SIMULATE and hud.timeline_panel.visible and hud.btn_tools.visible and not ch.section_folded(0) and not ch.section_folded(3), "Simulate shows KPIs, scenario controls, palette and timeline")
	var model := {"floors": [{"index": 0, "label": "Floor 1"}, {"index": 1, "label": "Floor 2"}, {"index": 2, "label": "Floor 3"}],
		"exits": [{"index": 0, "label": "Exit 1"}, {"index": 1, "label": "Exit 2  · BLOCKED"}],
		"stairs": [{"index": 0, "label": "Stair 1  F1 → F2"}],
		"props": [{"id": "p1", "label": "Table p1"}, {"id": "p2", "label": "Chair p2"}],
		"hazards": [{"id": 0, "label": "Fire source 1"}],
		"agents": []}
	for i in 230:
		model.agents.append({"slot": i, "label": "Agent %d" % i})
	ch.outliner_roots["Agents"].collapsed = false
	hud.set_outliner_model(model)
	check(ch.outliner_count("Floors") == 3 and ch.outliner_count("Exits") == 2 and ch.outliner_count("Stairs") == 1 and ch.outliner_count("Props") == 2 and ch.outliner_count("Hazards") == 1, "outliner lists Floors / Exits / Stairs / Props / Hazards")
	check(ch.outliner_count("Agents") == ChromeScript.AGENT_CAP and ch.agent_overflow != null and ch.agent_overflow.get_text(0).begins_with("+30"), "Agents capped at 200 with a +N more row")
	var exit_item: TreeItem = ch.outliner_items.get("exit:1")
	model.exits[1].label = "Exit 2"
	hud.set_outliner_model(model)
	check(ch.outliner_items.get("exit:1") == exit_item and exit_item.get_text(0) == "Exit 2", "outliner diff-updates items in place")
	ch.filter_edit.text = "chair"
	ch.apply_filter("chair")
	var shown: Array = ch.outliner_visible_texts()
	check(shown == ["Chair p2"], "search filter narrows the outliner (%s)" % str(shown))
	ch.apply_filter("")
	ch.filter_edit.text = ""
	routed.clear()
	var toggled := []
	hud.exit_toggle_requested.connect(func(i): toggled.append(i))
	ch.on_tree_button(ch.outliner_items["exit:0"], 1, 0, MOUSE_BUTTON_LEFT)
	ch.on_tree_button(ch.outliner_items["prop:p2"], 1, 0, MOUSE_BUTTON_LEFT)
	ch.on_tree_button(ch.outliner_items["agent:7"], 1, 0, MOUSE_BUTTON_LEFT)
	check(toggled == [0], "clicking an exit in the outliner blocks / unblocks it")
	check(routed.size() == 2 and routed[0][0] == &"focus_prop" and routed[1][0] == &"follow_agent" and int(routed[1][1].slot) == 7, "outliner props focus and agents follow")
	var sections: Array = ch.sections
	var titles := []
	for f in sections:
		titles.append(f.title)
	check(titles == ChromeScript.SECTION_NAMES and sections[0] is FoldableContainer, "accordion inspector has the 4 UE5-style foldouts")
	var b = build("res://buildings/2143.json")
	b.opt.compute_baseline()
	b.opt.run_exit_optimizer(3)
	b.opt.run_bottleneck_audit()
	hud.set_insights(b.opt.insights())
	var apply_btns: Array = ch.insight_buttons_with("Apply #")
	var fix_btns: Array = ch.insight_buttons_with("Test Fix")
	check(apply_btns.size() == b.opt.candidates.size() and not fix_btns.is_empty(), "insights list %d Apply buttons and %d Test Fix buttons" % [apply_btns.size(), fix_btns.size()])
	routed.clear()
	apply_btns[0].pressed.emit()
	fix_btns[0].pressed.emit()
	check(routed.size() == 2 and routed[0][0] == &"opt_apply_candidate" and int(routed[0][1].rank) == 1 and routed[1][0] == &"opt_test_fix", "Apply #1 / Test Fix buttons route to the optimizer host")
	teardown(b)
	hud.set_kpis({"state": "running", "running": true, "paused": false, "speed": 2.0, "elapsed": 12.5, "escaped": 7, "total": 20, "active": 13})
	hud.set_studio_status({"step_ms": 0.063, "text": "Exit optimizer ready"})
	var st: Dictionary = ch.status_labels
	check(st.fps.text.ends_with("FPS") and st.step.text.contains("0.063 ms/step") and st.agents.text == "Escaped 7 · Active 13" and st.floor.text.begins_with("Floor") and st.text.text == "Exit optimizer ready", "status bar shows mode, FPS, C++ ms/step, Escaped/Active, floor, status")
	check(ch.kpi_labels.escaped.text.begins_with("7 / 20") and ch.btn_play.text.contains("Pause"), "Live KPIs and transport mirror the HUD state")
	ch.handle_transport_keys = true
	var space := InputEventKey.new()
	space.keycode = KEY_SPACE
	space.pressed = true
	ch.filter_edit.grab_focus()
	await frames(1)
	check(ch.shortcut_action(space)[0] == &"", "Space is ignored while a LineEdit has focus")
	ch.filter_edit.release_focus()
	await frames(1)
	check(ch.shortcut_action(space)[0] == &"sim_play_pause", "Space toggles play/pause without text focus")
	var undo := InputEventKey.new()
	undo.keycode = KEY_Z
	undo.ctrl_pressed = true
	undo.pressed = true
	var ws3 := InputEventKey.new()
	ws3.keycode = KEY_3
	ws3.ctrl_pressed = true
	ws3.pressed = true
	check(ch.shortcut_action(undo)[0] == &"edit_undo" and int(ch.shortcut_action(ws3)[1].ws) == 2, "Ctrl+Z undo and Ctrl+1-4 workspace shortcuts")
	ch.handle_transport_keys = false
	hud.queue_free()
	await frames(2)


func test_layout_sweep() -> void:
	var hud = await make_hud()
	var ch = hud.get_chrome()
	hud.show_report({"agents": 40, "escaped": 37, "escape_rate_pct": 92.5, "elapsed_s": 94.2, "p50_s": 41.0, "p90_s": 77.5, "max_pinned": 2, "crush_incidents": 3, "stumbles": 9, "floor_clearance": {0: 70.2, 1: 61.4}, "complete": true})
	var total := 0
	var bad_states := 0
	for size in SIZES:
		for ws in 4:
			for host in HOSTS:
				for extras in [0, 1]:
					hud.force_hud_size(size)
					if host.has_area():
						hud.set_host_reserved_rect(host)
					else:
						hud.set_host_reserved_rect(Rect2())
					hud.set_workspace(ws)
					if extras == 1:
						hud.show_toast("Opened candidate exit #1: mean egress 23.4 s -> 14.3 s (39.0%)")
						hud.set_hint("Breach Wall on floor 1:  hover a wall  |  LMB breach  |  RMB / Esc / B exit")
						if not hud.summary_panel.visible:
							hud.report_toggle_requested.emit()
							hud.show_report({"agents": 40, "escaped": 37, "escape_rate_pct": 92.5, "elapsed_s": 94.2, "p50_s": 41.0, "p90_s": 77.5, "max_pinned": 2, "crush_incidents": 3, "stumbles": 9, "floor_clearance": {0: 70.2}, "complete": true})
					else:
						hud.toast_panel.visible = false
						hud.set_hint("")
						hud.hide_summary()
					await process_frame
					hud.force_hud_size(size)
					total += 1
					var label := "%s ws=%d host=%s extras=%d" % [str(size), ws, str(host), extras]
					var bad: Array = hud.validate_layout_no_overlap()
					if not bad.is_empty():
						bad_states += 1
						print("    overlap %s: %s" % [label, str(bad)])
					check(bad.is_empty(), "zero overlapping visible rects at %s" % label)
					var r: Dictionary = hud.studio_regions
					var cw: float = r.center.size.x
					check(cw >= 0.55 * size.x - 0.5, "3D viewport keeps >= 55%% width at %s (%.0f px)" % [label, cw])
					var cpt: Vector2 = r.center.get_center()
					var blockers: Array = hud.stop_controls_at(cpt)
					if extras == 1:
						blockers.erase("report")
					check(blockers.is_empty(), "viewport centre passes input through at %s (%s)" % [label, str(blockers)])
					if host.has_area():
						var hit := false
						for k in ch.panel_rects():
							if ch.panel_rects()[k].grow(-0.5).intersects(host):
								hit = true
						check(not hit, "no chrome panel covers main.gd host buttons at %s" % label)
						if host.end.x <= 0.35 * size.x:
							check(ch.top_bar.position.x >= host.end.x + 8.0 - 0.5, "TopBar starts right of narrow host at %s" % label)
						else:
							check(ch.top_bar.position.y >= host.end.y, "TopBar drops below wide host at %s" % label)
					if ws == ChromeScript.WS.CLEAN:
						var keys: Array = ch.panel_rects().keys()
						keys.sort()
						check(keys == ["chrome_status", "chrome_top"], "Clean workspace shows only top + status bars at %s" % label)
					elif not host.has_area():
						var s := clampf(size.y / 1080.0, 0.9, 1.4)
						check(absf(ch.top_bar.size.y - maxf(roundf(32.0 * s), r.top_h)) <= 1.0 and absf(ch.status_bar.size.y - r.status_h) <= 1.0, "bar heights follow the scaled formula at %s" % label)
						check(absf(ch.right_dock.size.x - clampf(roundf(0.21 * size.x), 260.0 * s, 420.0 * s)) <= 1.0, "right dock width follows the scaled formula at %s" % label)
	print("    %d studio layout states checked, %d with overlaps" % [total, bad_states])
	hud.clear_host_reserved_rect()
	hud.set_studio_mode(false)
	hud.force_hud_size(Vector2(1600, 900))
	await process_frame
	hud.force_hud_size(Vector2(1600, 900))
	check(hud.top_bar.visible and hud.btn_inspector.visible and hud.overlapping_pairs().is_empty(), "classic HUD restores cleanly with zero overlaps")
	hud.queue_free()
	await frames(2)


func record_command(name: String, payload: Dictionary) -> void:
	commands.append({"name": name, "payload": payload.duplicate(true)})


func make_main(path: String):
	var gs := GDScript.new()
	gs.source_code = "extends \"res://main.gd\"\n\n\nfunc _ready():\n\tpass\n\n\nfunc _unhandled_input(_event):\n\tpass\n"
	gs.reload()
	var m = gs.new()
	root.add_child(m)
	m.add_child(m.building)
	m.add_child(m.boxes)
	m.add_child(m.cam)
	m.menu.visible = false
	var err = m.load_building(FileAccess.get_file_as_string(path))
	check(err == "", "main loads %s" % path)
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


func test_client_integration() -> void:
	var m = make_main("res://buildings/2143.json")
	await frames(2)
	var sc = m.sim_client
	var hud = sc.hud
	check(not hud.studio_active(), "headless client keeps the classic HUD unless studio mode is requested")
	hud.set_studio_mode(true)
	hud.force_hud_size(Vector2(1600, 900))
	await frames(2)
	hud.force_hud_size(Vector2(1600, 900))
	var bad: Array = hud.validate_layout_no_overlap()
	check(bad.is_empty(), "client-server studio layout never overlaps main.gd controls (%s)" % str(bad))
	sc.layout = {"all_exits": [], "blocked_exits": [], "ground": 0, "stairs": []}
	sc.on_studio_action(&"opt_exits", {})
	check(sc.optimizer != null and not sc.optimizer.candidates.is_empty(), "client optimizer ranks exits on its local analysis grid")
	check(not hud.chrome.insight_buttons_with("Apply #").is_empty(), "client pushes ranked candidates into the inspector")
	var g = sc.optimizer.ground_floor()
	var before: int = g.all_exits.size()
	sc.state = "running"
	commands.clear()
	sc.on_studio_action(&"opt_apply_candidate", {"rank": 1})
	check(g.all_exits.size() == before + 1 and sc.layout.all_exits.size() == before + 1, "Apply #1 opens the exit and updates client exit markers")
	var sent := false
	for c in commands:
		if c.name == "optimizer_edit" and str(c.payload.op) == "apply" and str(c.payload.spec.kind) == "open_exit":
			sent = true
	check(sent, "Apply #1 is relayed to the live server sim")
	sc.on_studio_action(&"edit_undo", {})
	check(g.all_exits.size() == before and sc.layout.all_exits.size() == before, "Ctrl+Z reverts the client exit")
	sc.state = "idle"
	sc.add_private_box(Vector3(0.6, 1.0, 0.6), Vector3(0.0, 0.5, 0.0), 0.0)
	sc.on_studio_action(&"opt_safety", {})
	sc.on_studio_action(&"opt_bottlenecks", {})
	check(not sc.optimizer.bottlenecks.is_empty(), "client bottleneck audit reports choke points")
	sc.push_outliner()
	check(hud.chrome.outliner_count("Floors") == m.levels.size() and hud.chrome.outliner_count("Props") == 1, "outliner mirrors live floors and placed props")
	sc.on_studio_action(&"opt_revert", {})
	sc.clear()
	m.queue_free()
	await frames(3)


func test_server_edit() -> void:
	var gs := GDScript.new()
	gs.source_code = "extends \"res://rl/rl_world.gd\"\n\n\nfunc _ready():\n\tpass\n"
	gs.reload()
	var w = gs.new()
	var sync_node := Node.new()
	sync_node.name = "Sync"
	w.add_child(sync_node)
	root.add_child(w)
	w.headless = true
	w.multifloor_mode = -1
	w.building_pool = ["res://buildings/2143.json"]
	w.rng.seed = 7
	check(w.build_world(true) == "", "server world builds 2143.json")
	var opt = w.ensure_optimizer()
	opt.compute_baseline()
	var cands: Array = opt.run_exit_optimizer(3)
	check(not cands.is_empty(), "server-side optimizer ranks candidates on the live nav grid")
	var g = w.nav.floors[w.nav.ground]
	var before: int = g.all_exits.size()
	var spec := {"kind": "open_exit", "floor": w.nav.ground, "exit_cells": cands[0].exit_cells, "center": cands[0].center,
		"portal": cands[0].wall_center, "normal": Vector2(cands[0].normal.x, cands[0].normal.z), "width": cands[0].width_m, "label": "Candidate #1 exit"}
	var res: Dictionary = w.optimizer_edit("apply", spec)
	check(bool(res.get("ok", false)) and g.all_exits.size() == before + 1 and w.sim_layout().all_exits.size() == before + 1, "server applies the relayed exit edit for live agents")
	check(float(w.sim_snapshot().stats.get("step_ms", -1.0)) >= 0.0, "server frames report native step latency (ms/step)")
	res = w.optimizer_edit("undo", {})
	check(bool(res.get("ok", false)) and g.all_exits.size() == before, "server reverts the exit edit")
	w.queue_free()
	await frames(2)
