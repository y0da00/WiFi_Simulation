extends Node3D

const SimWire = preload("res://rl/sim_wire.gd")
const AgentScript = preload("res://rl/rl_agent.gd")
const WorldScript = preload("res://rl/rl_world.gd")
const Viewer = preload("res://rl/rl_viewer.gd")
const PRIVATE_COLOR = Color(1.0, 0.55, 0.1, 0.55)
const EXIT_COLOR = Color(0.1, 0.95, 0.35)
const MAX_EVENTS = 64

signal changed

var main
var state := "idle"
var sim_id := 0
var message := ""
var layout := {}
var stats := {}
var agents := PackedFloat32Array()
var frames := 0
var events := []
var puppets := {}
var private := {}
var next_private := 1
var marker_root := Node3D.new()
var private_root := Node3D.new()
var puppet_root := Node3D.new()
var last_frame_ms := 0


func setup(m) -> void:
	main = m
	name = "SimClient"
	for node in [marker_root, private_root, puppet_root]:
		add_child(node)


func running() -> bool:
	return state == "starting" or state == "running"


func start(options := {}) -> void:
	var list = []
	for id in private:
		list.append(wire_object(id))
	options["objects"] = list
	state = "starting"
	message = "Asking the server for a simulation"
	main.sim_start.rpc_id(1, options)
	changed.emit()


func command(name: String, payload := {}) -> void:
	main.sim_command.rpc_id(1, name, payload)


func wire_object(id: String) -> Dictionary:
	var o = private[id]
	return {"id": id, "size": o.size, "pos": o.pos, "rot": o.rot}


func add_private_box(size: Vector3, pos: Vector3, rot: float) -> String:
	var id = "p%d" % next_private
	next_private += 1
	var node = MeshInstance3D.new()
	node.mesh = BoxMesh.new()
	node.mesh.size = size
	var mat = StandardMaterial3D.new()
	mat.albedo_color = PRIVATE_COLOR
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	node.material_override = mat
	node.position = pos
	node.rotation.y = rot
	private_root.add_child(node)
	private[id] = {"size": size, "pos": pos, "rot": rot, "node": node}
	if running():
		command("object_add", wire_object(id))
	changed.emit()
	return id


func move_private_box(id: String, pos: Vector3, rot: float) -> void:
	if not private.has(id):
		return
	var o = private[id]
	o.pos = pos
	o.rot = rot
	o.node.position = pos
	o.node.rotation.y = rot
	if running():
		command("object_update", wire_object(id))


func remove_private_box(id: String) -> void:
	if not private.has(id):
		return
	private[id].node.queue_free()
	private.erase(id)
	if running():
		command("object_remove", {"id": id})
	changed.emit()


func clear_private() -> void:
	for id in private:
		private[id].node.queue_free()
	private.clear()
	if running():
		command("objects_clear")
	changed.emit()


func on_event(info: Dictionary) -> void:
	events.append(info)
	if events.size() > MAX_EVENTS:
		events.pop_front()
	match str(info.get("kind", "")):
		"status":
			state = str(info.get("state", state))
			sim_id = int(info.get("sim_id", sim_id))
			message = str(info.get("message", ""))
			var new_layout = info.get("layout", {})
			if new_layout is Dictionary and not new_layout.is_empty() and new_layout != layout:
				layout = new_layout
				build_markers()
			if not running():
				clear_agents()
		"notice", "error":
			message = str(info.get("message", ""))
		"objects_applied":
			message = "Agents now see %d object(s), nav grid updated in %d ms" % [int(info.get("count", 0)), int(info.get("msec", 0))]
		"drill":
			message = "Drill done: %d/%d evacuated, last out %.1f s" % [int(info.get("evacuated", 0)), int(info.get("agents", 0)), float(info.get("last_out_s", 0.0))]
	changed.emit()


func on_frame(frame_stats: Dictionary, data: PackedFloat32Array) -> void:
	if not running() or int(frame_stats.get("sim_id", -1)) != sim_id:
		return
	stats = frame_stats
	agents = data
	frames += 1
	last_frame_ms = Time.get_ticks_msec()
	var seen = {}
	var stride = SimWire.AGENT_STRIDE
	for i in range(0, data.size() - stride + 1, stride):
		var slot = int(data[i + SimWire.I_SLOT])
		seen[slot] = true
		update_puppet(slot, data.slice(i, i + stride))
	for slot in puppets.keys():
		if not seen.has(slot):
			puppets[slot].body.queue_free()
			puppets.erase(slot)


func update_puppet(slot: int, r: PackedFloat32Array) -> void:
	var p = puppets.get(slot)
	var target = Vector3(r[SimWire.I_X], r[SimWire.I_Y], r[SimWire.I_Z])
	if p == null:
		var body = CharacterBody3D.new()
		body.set_script(AgentScript)
		puppet_root.add_child(body)
		body.collision_layer = 0
		body.collision_mask = 0
		body.set_physics_process(false)
		body.add_visuals(WorldScript.AGENT_COLORS[slot % WorldScript.AGENT_COLORS.size()])
		body.position = target
		p = {"body": body, "from": target, "to": target, "yaw_from": r[SimWire.I_YAW], "yaw_to": r[SimWire.I_YAW], "t": 1.0, "record": r, "color": Color.BLACK}
		puppets[slot] = p
	var body = p.body
	p.from = body.position
	p.to = target
	p.yaw_from = body.yaw
	p.yaw_to = r[SimWire.I_YAW]
	p.t = 0.0
	p.record = r
	var flags = int(r[SimWire.I_FLAGS])
	var speed = r[SimWire.I_SPEED]
	var heading = Vector2(-sin(p.yaw_to), -cos(p.yaw_to)) * speed
	body.velocity = Vector3(heading.x, 0.0, heading.y)
	body.walk_speed = r[SimWire.I_WALK]
	body.stamina = r[SimWire.I_STAMINA]
	body.sprinting = flags & SimWire.FLAG_SPRINTING != 0
	body.exhausted = flags & SimWire.FLAG_EXHAUSTED != 0
	body.fallen = flags & SimWire.FLAG_FALLEN != 0
	if body.slow != (flags & SimWire.FLAG_SLOW != 0):
		body.slow = flags & SimWire.FLAG_SLOW != 0
		body.apply_body_look()
	body.set_knowledge_marker(int(r[SimWire.I_KNOWLEDGE]))
	var color = state_color(flags)
	if color != p.color:
		p.color = color
		body.set_tint(color)


func state_color(flags: int) -> Color:
	if flags & SimWire.FLAG_EVACUATED:
		return Viewer.COLOR_EVACUATED
	if flags & SimWire.FLAG_FALLEN:
		return Viewer.COLOR_STUMBLED
	if flags & SimWire.FLAG_EXHAUSTED:
		return Viewer.COLOR_EXHAUSTED
	if flags & SimWire.FLAG_SPRINTING:
		return Viewer.COLOR_SPRINTING
	if flags & SimWire.FLAG_SLOW:
		return Viewer.COLOR_SLOW
	return Viewer.COLOR_MOVING


func shown_floors() -> int:
	return int(main.floor_box.value) if main != null else 999


func _process(delta: float) -> void:
	var limit = shown_floors()
	for slot in puppets:
		var p = puppets[slot]
		var body = p.body
		p.t = minf(p.t + delta / SimWire.FRAME_SECONDS, 1.0)
		body.position = p.from.lerp(p.to, p.t)
		body.yaw = lerp_angle(p.yaw_from, p.yaw_to, p.t)
		var flags = int(p.record[SimWire.I_FLAGS])
		body.visible = flags & (SimWire.FLAG_RETIRED | SimWire.FLAG_DORMANT) == 0 and int(p.record[SimWire.I_FLOOR]) < limit
		if body.visible:
			body.update_visual(delta)
	for i in marker_root.get_child_count():
		var marker = marker_root.get_child(i)
		marker.visible = int(marker.get_meta("floor", 0)) < limit


func build_markers() -> void:
	for child in marker_root.get_children():
		child.queue_free()
	var mat = StandardMaterial3D.new()
	mat.albedo_color = EXIT_COLOR
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	for f in layout.get("floors", []):
		for e in f.get("exits", []):
			var marker = MeshInstance3D.new()
			marker.mesh = CylinderMesh.new()
			marker.mesh.top_radius = 0.35
			marker.mesh.bottom_radius = 0.35
			marker.mesh.height = 0.06
			marker.material_override = mat
			marker.position = e + Vector3(0.0, 0.04, 0.0)
			marker.set_meta("floor", int(f.get("index", 0)))
			marker_root.add_child(marker)


func clear_agents() -> void:
	for slot in puppets:
		puppets[slot].body.queue_free()
	puppets.clear()
	agents = PackedFloat32Array()


func clear() -> void:
	clear_agents()
	for child in marker_root.get_children():
		child.queue_free()
	for id in private:
		private[id].node.queue_free()
	private.clear()
	layout = {}
	stats = {}
	state = "idle"
	message = ""
	changed.emit()


func status_text() -> String:
	if state == "idle":
		return "Agents: not running    %d sim-only box(es)" % private.size()
	if state != "running" or stats.is_empty():
		return "Server sim %d: %s  %s" % [sim_id, state, message]
	var floor_parts = []
	var per_floor = stats.get("per_floor", {})
	var keys = per_floor.keys()
	keys.sort()
	for k in keys:
		floor_parts.append("F%d:%d" % [int(k) + 1, per_floor[k]])
	var age = (Time.get_ticks_msec() - last_frame_ms) / 1000.0
	return "Server sim %d %s  t=%.1fs x%.2f  active %d  evacuated %d/%d  %s  objects %d (seen by %d)%s\n%s" % [
		sim_id, "PAUSED" if stats.get("paused", false) else "running", float(stats.get("t", 0.0)), float(stats.get("speed", 1.0)),
		int(stats.get("active", 0)), int(stats.get("evacuated", 0)), int(stats.get("agents", 0)), " ".join(floor_parts),
		int(stats.get("objects", 0)), int(stats.get("object_sight", 0)), "  (no frames for %.1fs)" % age if age > 1.0 else "", message]
