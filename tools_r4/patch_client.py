import sys

p = sys.argv[1]
s = open(p).read()


def rep(old, new, count=1):
    global s
    assert s.count(old) == count, (old[:80], s.count(old))
    s = s.replace(old, new)


rep('const BuildingLoader = preload("res://building_loader.gd")\n', 'const BuildingLoader = preload("res://building_loader.gd")\nconst HazardsR4 = preload("res://rl/hazards_r4.gd")\n')
rep("var command_hook: Callable\n", "var command_hook: Callable\nvar hazard_view\nvar bomb_targeting := false\nvar hazard_snapshot := {}\n")
rep("""	lights = LightsScript.new()
	add_child(lights)
	hud = HudScript.new()""", """	lights = LightsScript.new()
	add_child(lights)
	hazard_view = HazardsR4.new()
	hazard_view.name = "HazardView"
	hazard_view.simulate = false
	add_child(hazard_view)
	hud = HudScript.new()""")
rep("""	hud.glb_import_requested.connect(on_glb_import_requested)
""", """	hud.glb_import_requested.connect(on_glb_import_requested)
	hud.hazard_requested.connect(on_hazard_requested)
""")
rep("""func handle_world_input(event: InputEvent) -> bool:
	if fp_slot >= 0:
		return fp_swallows(event)""", """func handle_world_input(event: InputEvent) -> bool:
	if fp_slot >= 0:
		return fp_swallows(event)
	if bomb_targeting and event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		set_bomb_targeting(false)
		if hud != null:
			hud.show_toast("Bomb targeting cancelled")
		return true""")
rep("""func select_agent_at(screen: Vector2) -> bool:
	if not running():
		return false
	var slot""", """func select_agent_at(screen: Vector2) -> bool:
	if not running():
		return false
	if bomb_targeting:
		return detonate_at(screen)
	var slot""")
rep("""	var attn_snap = stats.get("attention", {})
	if attn_snap is Dictionary:
		sync_attention_visuals(attn_snap)
""", """	var attn_snap = stats.get("attention", {})
	if attn_snap is Dictionary:
		sync_attention_visuals(attn_snap)
	var hz_snap = stats.get("hazards_r4", {})
	if hz_snap is Dictionary and not hz_snap.is_empty():
		sync_hazards(hz_snap)
""")
rep("""	for i in marker_root.get_child_count():
		var marker = marker_root.get_child(i)
		marker.visible = int(marker.get_meta("floor", 0)) < limit
""", """	for i in marker_root.get_child_count():
		var marker = marker_root.get_child(i)
		marker.visible = int(marker.get_meta("floor", 0)) < limit
	if hazard_view != null:
		hazard_view.floor_limit = limit
""")
rep("""	slab_loader = null
	floor_polys = {}
	layout = {}
	stats = {}
	state = "idle"
	message = ""
	changed.emit()
""", """	slab_loader = null
	floor_polys = {}
	layout = {}
	stats = {}
	state = "idle"
	message = ""
	hazard_snapshot = {}
	set_bomb_targeting(false)
	if hazard_view != null:
		hazard_view.clear_view()
	changed.emit()
""")
rep("""	var age = (Time.get_ticks_msec() - last_frame_ms) / 1000.0
	return "Server sim %d %s  t=%.1fs x%.2f  active %d  evacuated %d/%d  %s  objects %d (seen by %d)%s\\n%s" % [
		sim_id, "PAUSED" if stats.get("paused", false) else "running", float(stats.get("t", 0.0)), float(stats.get("speed", 1.0)),
		int(stats.get("active", 0)), int(stats.get("evacuated", 0)), int(stats.get("agents", 0)), " ".join(floor_parts),
		int(stats.get("objects", 0)), int(stats.get("object_sight", 0)), "  (no frames for %.1fs)" % age if age > 1.0 else "", message]
""", """	var age = (Time.get_ticks_msec() - last_frame_ms) / 1000.0
	return "Server sim %d %s  t=%.1fs x%.2f  active %d  evacuated %d/%d  window escapes %d  %s  objects %d (seen by %d)%s\\n%s%s" % [
		sim_id, "PAUSED" if stats.get("paused", false) else "running", float(stats.get("t", 0.0)), float(stats.get("speed", 1.0)),
		int(stats.get("active", 0)), int(stats.get("evacuated", 0)), int(stats.get("agents", 0)), int(stats.get("window_escapes", 0)), " ".join(floor_parts),
		int(stats.get("objects", 0)), int(stats.get("object_sight", 0)), "  (no frames for %.1fs)" % age if age > 1.0 else "", hazard_line(), message]


func hazard_line() -> String:
	var text := str(hazard_snapshot.get("status", ""))
	if text == "" or text == "Hazards: none":
		return ""
	return text + "\\n"


func sync_hazards(snap: Dictionary) -> void:
	hazard_snapshot = snap
	if hazard_view != null:
		hazard_view.apply_snapshot(snap)
	if hud != null:
		hud.set_hazard_status(snap)


func hazard_floor() -> int:
	return clampi(shown_floor_index(), 0, maxi(get_floor_count() - 1, 0))


func set_bomb_targeting(enabled: bool) -> void:
	bomb_targeting = enabled
	if hud != null:
		hud.set_bomb_targeting(enabled)
		hud.set_hint("Bomb armed: left click on floor %d to detonate (Esc cancels)" % (hazard_floor() + 1) if enabled else "")


func detonate_at(screen: Vector2) -> bool:
	if main == null or main.cam == null:
		return false
	var fi := hazard_floor()
	var y := floor_height(fi)
	var p = ControlsScript.plane_point(main.cam, screen, y)
	if p == null:
		return false
	set_bomb_targeting(false)
	command(SimWire.MSG_HAZARD_BOMB, {"floor": fi, "at": Vector3(p.x, y, p.y), "radius": 4.0, "block_doors": true})
	if hud != null:
		hud.show_toast("Bomb detonated on floor %d" % (fi + 1))
	return true


func on_hazard_requested(kind: String, options: Dictionary) -> void:
	if not running():
		if hud != null:
			hud.show_toast("Start the simulation first")
		return
	var fi := hazard_floor()
	match kind:
		"quake":
			command(SimWire.MSG_HAZARD_QUAKE, {"intensity": float(options.get("intensity", 0.8)), "duration": float(options.get("duration", 12.0))})
		"flood":
			command(SimWire.MSG_HAZARD_FLOOD, {"action": str(options.get("action", "toggle")), "rate": float(options.get("rate", 0.14)), "max_height": float(options.get("max_height", 3.0))})
		"bomb":
			var c := floor_anchor(fi) if main != null else Vector2.ZERO
			command(SimWire.MSG_HAZARD_BOMB, {"floor": fi, "at": Vector3(c.x, floor_height(fi), c.y), "radius": float(options.get("radius", 4.0)), "block_doors": bool(options.get("block_doors", true))})
		"bomb_target":
			set_bomb_targeting(bool(options.get("enabled", not bomb_targeting)))
			if hud != null and bomb_targeting:
				hud.show_toast("Bomb armed: click on floor %d" % (fi + 1))
		"threat":
			command(SimWire.MSG_HAZARD_THREAT, {"action": str(options.get("action", "toggle")), "floor": fi, "at": null})
		"clear":
			set_bomb_targeting(false)
			command(SimWire.MSG_HAZARD_CLEAR, {})
""")
open(p, "w").write(s)
print("ok")
