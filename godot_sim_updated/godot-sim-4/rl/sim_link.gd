extends Node

const SimWire = preload("res://rl/sim_wire.gd")
const CONNECT_TIMEOUT = 20.0
const PARENT_CHECK = 1.0
const OBJECT_DELAY = 0.1
const MIN_SPEED = 0.25
const MAX_SPEED = 8.0

var world
var port := 0
var token := ""
var parent_pid := 0
var stream := StreamPeerTCP.new()
var reader := SimWire.new()
var greeted := false
var waited := 0.0
var parent_left := PARENT_CHECK
var frame_left := 0.0
var pending_objects = null
var object_left := 0.0
var drill_reported := 0
var probes := []
var leaving := false


func setup(w, args: Dictionary) -> void:
	world = w
	port = int(args.get("sim_link", "0"))
	token = str(args.get("sim_token", ""))
	parent_pid = int(args.get("sim_parent", "0"))
	process_mode = Node.PROCESS_MODE_ALWAYS
	if port <= 0 or stream.connect_to_host("127.0.0.1", port) != OK:
		leave()


func send(message: Dictionary) -> void:
	if not SimWire.send(stream, message):
		leave()


func leave() -> void:
	if leaving:
		return
	leaving = true
	get_tree().paused = false
	get_tree().quit()


func parent_alive() -> bool:
	if parent_pid <= 0 or not DirAccess.dir_exists_absolute("/proc"):
		return true
	return DirAccess.dir_exists_absolute("/proc/%d" % parent_pid)


func _process(delta: float) -> void:
	if leaving:
		return
	parent_left -= delta
	if parent_left <= 0.0:
		parent_left = PARENT_CHECK
		if not parent_alive():
			leave()
			return
	stream.poll()
	var status = stream.get_status()
	if status == StreamPeerTCP.STATUS_CONNECTING:
		waited += delta
		if waited > CONNECT_TIMEOUT:
			leave()
		return
	if status != StreamPeerTCP.STATUS_CONNECTED:
		leave()
		return
	if not greeted:
		greeted = true
		send({"type": "hello", "token": token, "pid": OS.get_process_id()})
		if world.error != "" or world.nav == null:
			send({"type": "error", "message": world.error if world.error != "" else "The world did not build"})
			leave()
			return
		var layout = world.sim_layout()
		layout["type"] = "ready"
		send(layout)
	for message in reader.feed(stream):
		handle(message)
		if leaving:
			return
	if reader.broken:
		leave()
		return
	if pending_objects != null:
		object_left -= delta
		if object_left <= 0.0:
			var list = pending_objects
			pending_objects = null
			var result = world.apply_user_objects(list)
			result["type"] = "objects_applied"
			send(result)
	frame_left -= delta
	if frame_left <= 0.0:
		frame_left = SimWire.FRAME_SECONDS
		var snap = world.sim_snapshot()
		snap["type"] = "frame"
		send(snap)
	if world.drill_complete and world.drill_serial != drill_reported and not world.drill_report_cache.is_empty():
		drill_reported = world.drill_serial
		var report = world.drill_report_cache
		send({"type": "drill", "evacuated": report.get("evacuated", 0), "agents": report.get("agents", 0),
			"evacuated_pct": report.get("evacuated_pct", 0.0), "evacuation_time_s": report.get("evacuation_time_s", 0.0),
			"last_out_s": report.get("last_out_s", 0.0)})


func handle(message: Dictionary) -> void:
	match str(message.get("type", "")):
		"objects":
			var list = message.get("list", [])
			pending_objects = list if list is Array else []
			object_left = OBJECT_DELAY if object_left <= 0.0 else object_left
		"object_update":
			var base = pending_objects if pending_objects != null else world.user_objects
			pending_objects = world.merge_user_object(base, message.get("object", {}))
			object_left = OBJECT_DELAY if object_left <= 0.0 else object_left
		"pause":
			get_tree().paused = true
		"resume":
			get_tree().paused = false
		"speed":
			world.set_speed(clampf(float(message.get("value", 1.0)), MIN_SPEED, MAX_SPEED))
		"reset":
			world.reset_simulation()
			send({"type": "notice", "message": "Simulation reset"})
			send_theme()
			send_walls({"ok": true, "breached": world.breached_wall_ids()}, "reset")
		"driver":
			world.use_guide(str(message.get("value", "policy")) == "guide")
			send({"type": "notice", "message": "Driver: %s" % world.driver_name()})
		"add_agent":
			add_agent(message)
		SimWire.MSG_REMOVE_AGENT:
			remove_agent(message)
		"toggle_exit":
			var res: Dictionary = world.toggle_exit(int(message.get("index", -1)))
			send({"type": "exits_updated", "ok": res.get("ok", false), "blocked": res.get("blocked", []), "reason": res.get("reason", "")})
		"set_blocked_exits":
			var list_b = message.get("indices", [])
			var res_b: Dictionary = world.set_blocked_exits(list_b if list_b is Array else [])
			send({"type": "exits_updated", "ok": res_b.get("ok", false), "blocked": res_b.get("blocked", []), "reason": res_b.get("reason", "")})
		"spawn_per_floor":
			var counts_map = message.get("counts", {})
			var res_s: Dictionary = world.spawn_per_floor(counts_map if counts_map is Dictionary else {}, bool(message.get("replace", true)))
			send({"type": "notice", "message": "Spawned %d agents across floors" % int(res_s.get("spawned", 0))})
		"set_knowledge_split":
			world.set_knowledge_split(float(message.get("familiar", 0.14)), float(message.get("partial", 0.85)), float(message.get("unfamiliar", 0.01)))
			send({"type": "notice", "message": "Knowledge split updated"})
		"set_time_limit":
			var tl := float(message.get("value", 0.0))
			world.set_time_limit(tl)
			send({"type": "notice", "message": "Escape timer: %.0fs" % tl if tl > 0.0 else "Escape timer: off"})
		"apply_preset":
			var res_p: Dictionary = world.apply_scenario_preset(str(message.get("name", "")))
			send({"type": "exits_updated", "ok": res_p.get("ok", false), "blocked": res_p.get("blocked", []), "reason": ""})
			send({"type": "notice", "message": str(res_p.get("message", "Preset applied"))})
			send_theme()
		"set_theme":
			world.set_building_theme(str(message.get("name", "default")))
			send_theme()
		"ignite_fire":
			var f_idx := int(message.get("floor", 0))
			var at_p = message.get("at", Vector2.INF)
			var ires: Dictionary = world.ignite_fire(f_idx, at_p if at_p is Vector2 else Vector2.INF)
			send({"type": "notice", "message": "Fire ignited on floor %d" % (f_idx + 1) if ires.get("ok", false) else "Could not ignite fire"})
		"clear_fire":
			world.clear_fire()
			send({"type": "notice", "message": "Fire & smoke cleared"})
		"select_attention":
			world.set_attention_slot(int(message.get("slot", -1)))
		"set_memory_loss":
			var ml_on := bool(message.get("enabled", false))
			world.set_memory_loss(ml_on, float(message.get("strength", 0.35)))
			send({"type": "notice", "message": "Panic memory loss: %s" % ("ON" if ml_on else "OFF")})
		"optimizer_edit":
			var spec = message.get("spec", {})
			var res_o: Dictionary = world.optimizer_edit(str(message.get("op", "")), spec if spec is Dictionary else {})
			var lay: Dictionary = world.sim_layout()
			send({"type": "exits_updated", "ok": bool(res_o.get("ok", false)), "blocked": lay.get("blocked_exits", []), "all_exits": lay.get("all_exits", []),
				"reason": str(res_o.get("reason", ""))})
		"breach_wall":
			send_walls(world.breach_wall(int(message.get("id", -1))), "breach")
		"restore_wall":
			send_walls(world.restore_wall(int(message.get("id", -1))), "restore")
		"restore_walls":
			send_walls(world.restore_walls(), "restore_all")
		"set_breached_walls":
			var ids = message.get("ids", [])
			send_walls(world.set_breached_walls(ids if ids is Array else []), "set")
		"player_control":
			var mv = message.get("move", Vector2.ZERO)
			world.set_player_control(int(message.get("slot", -1)), mv if mv is Vector2 else Vector2.ZERO, bool(message.get("sprint", false)))
		"probe":
			probes.append(message)
		"stop":
			leave()


func _physics_process(_delta: float) -> void:
	if leaving or probes.is_empty():
		return
	for message in probes:
		var p = message.get("at", Vector2.ZERO)
		var result = world.probe(int(message.get("floor", 0)), p if p is Vector2 else Vector2.ZERO, message.get("to"))
		result["type"] = "probe"
		result["request"] = message.get("request", 0)
		send(result)
	probes.clear()


func send_theme() -> void:
	send({"type": "theme", "name": world.building_theme})


func send_walls(res: Dictionary, action: String) -> void:
	send({"type": "walls_updated", "ok": bool(res.get("ok", false)), "action": action, "breached": res.get("breached", []),
		"changed": res.get("changed", []), "reason": str(res.get("reason", "")), "msec": int(res.get("msec", 0))})


func add_agent(message: Dictionary) -> void:
	var floor_index = int(message.get("floor", 0))
	var p = message.get("at")
	var spot = {}
	if p is Vector2 and world.spawn_point_ok(floor_index, p):
		spot = {"floor": floor_index, "position": p}
	else:
		spot = world.random_spawn_on(floor_index)
	if spot.is_empty():
		send({"type": "notice", "message": "No room for an agent on floor %d" % (floor_index + 1)})
		return
	var c = world.add_agent(int(spot.floor), spot.position)
	send({"type": "notice", "message": "Agent %d added on floor %d" % [c.slot + 1, floor_index + 1] if c != null else "Agent limit reached"})


func remove_agent(message: Dictionary) -> void:
	var slot = int(message.get("slot", -1))
	if world.remove_agent_by_slot(slot):
		send({"type": "notice", "message": "Agent %d removed" % (slot + 1)})
	else:
		send({"type": "notice", "message": "Agent %d not found" % (slot + 1)})
