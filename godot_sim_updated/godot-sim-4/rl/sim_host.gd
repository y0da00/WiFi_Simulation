extends Node

const SimWire = preload("res://rl/sim_wire.gd")
const WORLD_SCENE = "res://rl/rl_building.tscn"
const MAX_SESSIONS = 6
const MAX_AGENTS = 64
const DEFAULT_AGENTS = 12
const MAX_OBJECTS = 200
const START_TIMEOUT = 180.0
const HELLO_TIMEOUT = 10.0
const STOP_GRACE = 2.0
const SCENE_CHECK = 0.25
const MIN_SPEED = 0.25
const MAX_SPEED = 8.0

var main
var server := TCPServer.new()
var link_port := 0
var sessions := {}
var waiting := []
var dying := []
var scene_left := 0.0
var scene_mark := 0
var scene_list := []
var serial := 0


func setup(m) -> String:
	main = m
	name = "SimHost"
	if server.listen(0, "127.0.0.1") != OK:
		return "Agent simulations are off: no local port for workers"
	link_port = server.get_local_port()
	return ""


func now() -> float:
	return Time.get_ticks_msec() / 1000.0


func building_file() -> String:
	return main.DATA_FOLDER + "draw/" + main.project_file + ".json"


func notify(peer: int, info: Dictionary) -> void:
	if peer in main.multiplayer.get_peers():
		main.sim_event.rpc_id(peer, info)


func status_info(s: Dictionary, state: String, message := "") -> Dictionary:
	return {"kind": "status", "sim_id": s.sim_id, "state": state, "message": message, "layout": s.layout,
		"objects": s.private.size(), "follow_scene": s.follow_scene}


func floors_arg(value) -> String:
	if value is Array:
		var parts = []
		for v in value:
			var n = int(v)
			if n >= 1 and n <= 99 and not str(n) in parts:
				parts.append(str(n))
		if not parts.is_empty():
			return ",".join(parts)
	return "all"


func clean_object(raw) -> Dictionary:
	if not raw is Dictionary:
		return {}
	var size = raw.get("size")
	var pos = raw.get("pos")
	var rot = raw.get("rot", 0.0)
	if not size is Vector3 or not pos is Vector3 or not (rot is float or rot is int):
		return {}
	if not size.is_finite() or not pos.is_finite() or not is_finite(float(rot)):
		return {}
	if size.clamp(Vector3.ONE * 0.05, Vector3.ONE * 20.0) != size:
		return {}
	var id = str(raw.get("id", "")).strip_edges().left(40)
	if id == "":
		return {}
	var kind := str(raw.get("kind", "box"))
	if not kind in ["box", "table", "chair", "lamp", "exit_sign", "custom_glb"]:
		kind = "box"
	var dir = raw.get("dir", Vector2.ZERO)
	var clean_dir: Vector2 = dir if dir is Vector2 and dir.is_finite() else Vector2.ZERO
	return {"id": "sim:" + id, "kind": kind, "size": size, "pos": pos, "rot": float(rot), "dir": clean_dir}


func start(peer: int, options: Dictionary) -> void:
	if sessions.has(peer):
		stop(peer, "replaced by a new simulation")
	if sessions.size() >= MAX_SESSIONS:
		notify(peer, {"kind": "status", "sim_id": 0, "state": "error", "message": "The server already runs %d simulations" % MAX_SESSIONS})
		return
	serial += 1
	var agents = clampi(int(options.get("agents", DEFAULT_AGENTS)), 1, MAX_AGENTS)
	var drill = bool(options.get("drill", true))
	var seed = int(options.get("seed", randi()))
	var token = Crypto.new().generate_random_bytes(16).hex_encode()
	var args = ["--headless", "--quiet", "--path", ProjectSettings.globalize_path("res://"), WORLD_SCENE, "--",
		"--standalone", "--buildings=" + building_file(), "--rotate=0", "--mirror=0", "--multifloor=auto",
		"--agents=%d" % agents, "--spawn_floors=" + floors_arg(options.get("spawn_floors")), "--drill=%d" % int(drill),
		"--env_seed=%d" % seed, "--sim_link=%d" % link_port, "--sim_token=" + token, "--sim_parent=%d" % OS.get_process_id()]
	var pid = OS.create_process(OS.get_executable_path(), args)
	var s = {"peer": peer, "sim_id": serial, "pid": pid, "token": token, "stream": null, "reader": SimWire.new(),
		"state": "starting", "since": now(), "layout": {}, "private": {}, "follow_scene": bool(options.get("follow_scene", true)),
		"sent_mark": -1, "frames": 0, "speed": clampf(float(options.get("speed", 1.0)), MIN_SPEED, MAX_SPEED),
		"driver": "guide" if str(options.get("driver", "policy")) == "guide" else "policy"}
	var initial = options.get("objects", [])
	if initial is Array:
		for raw in initial.slice(0, MAX_OBJECTS):
			var o = clean_object(raw)
			if not o.is_empty():
				s.private[o.id] = o
	if pid <= 0:
		notify(peer, status_info(s, "error", "Could not start the simulation worker"))
		return
	sessions[peer] = s
	main.say("%s started simulation %d (pid %d, %d agents)" % [main.players.get(peer, "Player %d" % peer), s.sim_id, pid, agents])
	notify(peer, status_info(s, "starting", "Building the navigation grid on the server"))


func command(peer: int, name: String, payload: Dictionary) -> void:
	var s = sessions.get(peer)
	if s == null:
		notify(peer, {"kind": "error", "message": "No simulation is running for you"})
		return
	match name:
		"stop":
			stop(peer, "stopped")
		"pause", "resume", "reset":
			send(s, {"type": name})
		"speed":
			s.speed = clampf(float(payload.get("value", 1.0)), MIN_SPEED, MAX_SPEED)
			send(s, {"type": "speed", "value": s.speed})
		"driver":
			s.driver = "guide" if str(payload.get("value", "policy")) == "guide" else "policy"
			send(s, {"type": "driver", "value": s.driver})
		"add_agent":
			var at = payload.get("at")
			send(s, {"type": "add_agent", "floor": int(payload.get("floor", 0)), "at": at if at is Vector2 and at.is_finite() else null})
		SimWire.MSG_REMOVE_AGENT:
			var slot = int(payload.get("slot", -1))
			if slot >= 0:
				send(s, {"type": SimWire.MSG_REMOVE_AGENT, "slot": slot})
		"probe":
			var at = payload.get("at")
			var to = payload.get("to")
			if at is Vector2 and at.is_finite():
				send(s, {"type": "probe", "floor": int(payload.get("floor", 0)), "at": at, "to": to if to is Vector2 and to.is_finite() else null,
					"request": int(payload.get("request", 0))})
		"object_add", "object_update":
			var o = clean_object(payload)
			if o.is_empty() or (not s.private.has(o.id) and s.private.size() >= MAX_OBJECTS):
				notify(peer, {"kind": "error", "message": "That object was rejected"})
				return
			var known: bool = s.private.has(o.id)
			s.private[o.id] = o
			if name == "object_update" and known and s.stream != null and s.sent_mark != -1:
				s.sent_mark = hash(var_to_str(objects_for(s)))
				send(s, {"type": "object_update", "object": o})
			else:
				push_objects(s)
		"object_remove":
			s.private.erase("sim:" + str(payload.get("id", "")))
			push_objects(s)
		"objects_clear":
			s.private.clear()
			push_objects(s)
		"follow_scene":
			s.follow_scene = bool(payload.get("value", true))
			push_objects(s)
		"toggle_exit":
			send(s, {"type": "toggle_exit", "index": int(payload.get("index", -1))})
		"set_blocked_exits":
			send(s, {"type": "set_blocked_exits", "indices": payload.get("indices", [])})
		"spawn_per_floor":
			send(s, {"type": "spawn_per_floor", "counts": payload.get("counts", {}), "replace": bool(payload.get("replace", true))})
		"set_knowledge_split":
			send(s, {"type": "set_knowledge_split", "familiar": float(payload.get("familiar", 0.14)), "partial": float(payload.get("partial", 0.85)), "unfamiliar": float(payload.get("unfamiliar", 0.01))})
		"set_time_limit":
			send(s, {"type": "set_time_limit", "value": float(payload.get("value", 0.0))})
		"apply_preset":
			send(s, {"type": "apply_preset", "name": str(payload.get("name", ""))})
		"ignite_fire":
			var at_f = payload.get("at", Vector2.INF)
			send(s, {"type": "ignite_fire", "floor": int(payload.get("floor", 0)), "at": at_f if at_f is Vector2 and at_f.is_finite() else Vector2.INF})
		"clear_fire":
			send(s, {"type": "clear_fire"})
		"select_attention":
			send(s, {"type": "select_attention", "slot": int(payload.get("slot", -1))})
		"set_memory_loss":
			send(s, {"type": "set_memory_loss", "enabled": bool(payload.get("enabled", false)), "strength": float(payload.get("strength", 0.35))})
		SimWire.MSG_HAZARD_QUAKE, SimWire.MSG_HAZARD_FLOOD, SimWire.MSG_HAZARD_BOMB, SimWire.MSG_HAZARD_THREAT, SimWire.MSG_HAZARD_CLEAR:
			send(s, hazard_message(name, payload))
		"player_control":
			var pm = payload.get("move", Vector2.ZERO)
			send(s, {"type": "player_control", "slot": int(payload.get("slot", -1)), "move": pm if pm is Vector2 and pm.is_finite() else Vector2.ZERO, "sprint": bool(payload.get("sprint", false))})
		_:
			notify(peer, {"kind": "error", "message": "Unknown simulation command %s" % name})


static func hazard_point(raw):
	if raw is Vector3 and raw.is_finite():
		return raw
	if raw is Vector2 and raw.is_finite():
		return raw
	return null


static func finite_or(raw, fallback: float) -> float:
	var v := float(raw) if (raw is float or raw is int) else fallback
	return v if is_finite(v) else fallback


static func hazard_message(name: String, payload: Dictionary) -> Dictionary:
	match name:
		SimWire.MSG_HAZARD_QUAKE:
			return {"type": name, "intensity": clampf(finite_or(payload.get("intensity", 0.8), 0.8), 0.05, 1.5),
				"duration": clampf(finite_or(payload.get("duration", 12.0), 12.0), 1.0, 120.0)}
		SimWire.MSG_HAZARD_FLOOD:
			var action := str(payload.get("action", "toggle"))
			return {"type": name, "action": action if action in ["start", "stop", "toggle"] else "toggle",
				"rate": clampf(finite_or(payload.get("rate", 0.12), 0.12), 0.01, 1.0),
				"max_height": clampf(finite_or(payload.get("max_height", 3.0), 3.0), 0.2, 40.0)}
		SimWire.MSG_HAZARD_BOMB:
			return {"type": name, "at": hazard_point(payload.get("at")), "floor": clampi(int(finite_or(payload.get("floor", 0), 0.0)), 0, 99),
				"radius": clampf(finite_or(payload.get("radius", 4.0), 4.0), 1.0, 12.0), "block_doors": bool(payload.get("block_doors", true))}
		SimWire.MSG_HAZARD_THREAT:
			var t_action := str(payload.get("action", "toggle"))
			return {"type": name, "action": t_action if t_action in ["spawn", "clear", "toggle"] else "toggle",
				"at": hazard_point(payload.get("at")), "floor": clampi(int(finite_or(payload.get("floor", 0), 0.0)), 0, 99)}
	return {"type": SimWire.MSG_HAZARD_CLEAR}


func send(s: Dictionary, message: Dictionary) -> void:
	if s.stream != null:
		SimWire.send(s.stream, message)


func objects_for(s: Dictionary) -> Array:
	var list = scene_list.duplicate() if s.follow_scene else []
	list.append_array(s.private.values())
	return list


func push_objects(s: Dictionary) -> void:
	if s.stream == null:
		return
	var list = objects_for(s)
	var mark = hash(var_to_str(list))
	if mark == s.sent_mark:
		return
	s.sent_mark = mark
	send(s, {"type": "objects", "list": list})


func refresh_scene() -> void:
	var list = []
	var ids = main.objects.keys()
	ids.sort()
	for id in ids:
		var o = main.objects[id]
		list.append({"id": "scene:%d" % id, "size": o.size, "pos": o.pos, "rot": o.rot})
	var mark = hash(var_to_str(list))
	if mark == scene_mark:
		return
	scene_mark = mark
	scene_list = list
	for s in sessions.values():
		push_objects(s)


func stop(peer: int, reason: String, state := "stopped") -> void:
	var s = sessions.get(peer)
	if s == null:
		return
	sessions.erase(peer)
	send(s, {"type": "stop"})
	if s.stream != null:
		s.stream.disconnect_from_host()
	dying.append({"pid": s.pid, "since": now(), "killed": false})
	main.say("Simulation %d stopped: %s" % [s.sim_id, reason])
	notify(peer, status_info(s, state, reason))


func stop_all(reason := "server shutting down") -> void:
	for peer in sessions.keys():
		stop(peer, reason)
	for d in dying:
		if OS.is_process_running(d.pid):
			OS.kill(d.pid)
	for d in dying:
		for i in 20:
			if not OS.is_process_running(d.pid):
				break
			OS.delay_msec(10)
	dying.clear()


func worker_count() -> int:
	return sessions.size() + dying.size()


func _process(delta: float) -> void:
	while server.is_connection_available():
		waiting.append({"stream": server.take_connection(), "reader": SimWire.new(), "since": now()})
	for w in waiting.duplicate():
		check_waiting(w)
	for peer in sessions.keys():
		if sessions.has(peer):
			poll_session(sessions[peer])
	scene_left -= delta
	if scene_left <= 0.0:
		scene_left = SCENE_CHECK
		refresh_scene()
	reap()


func check_waiting(w: Dictionary) -> void:
	var stream: StreamPeerTCP = w.stream
	stream.poll()
	if stream.get_status() != StreamPeerTCP.STATUS_CONNECTED or now() - w.since > HELLO_TIMEOUT or w.reader.broken:
		stream.disconnect_from_host()
		waiting.erase(w)
		return
	var messages = w.reader.feed(stream)
	if messages.is_empty():
		return
	waiting.erase(w)
	var hello = messages.pop_front()
	if hello.get("type") == "hello":
		for s in sessions.values():
			if s.stream == null and s.token == str(hello.get("token", "")):
				s.stream = stream
				s.reader = w.reader
				for message in messages:
					handle(s, message)
					if not sessions.has(s.peer):
						return
				return
	stream.disconnect_from_host()


func poll_session(s: Dictionary) -> void:
	if s.stream == null:
		if not OS.is_process_running(s.pid):
			fail(s, "The simulation worker exited before it was ready")
		elif now() - s.since > START_TIMEOUT:
			fail(s, "The simulation worker did not start in time")
		return
	s.stream.poll()
	for message in s.reader.feed(s.stream):
		handle(s, message)
		if not sessions.has(s.peer):
			return
	if s.stream.get_status() != StreamPeerTCP.STATUS_CONNECTED or s.reader.broken:
		fail(s, "The simulation worker stopped")


func fail(s: Dictionary, reason: String) -> void:
	stop(s.peer, reason, "error")


func handle(s: Dictionary, message: Dictionary) -> void:
	match str(message.get("type", "")):
		"ready":
			message.erase("type")
			s.layout = message
			s.state = "running"
			if not is_equal_approx(s.speed, 1.0):
				send(s, {"type": "speed", "value": s.speed})
			if s.driver == "guide":
				send(s, {"type": "driver", "value": "guide"})
			push_objects(s)
			notify(s.peer, status_info(s, "running", "Simulation %d is running on the server" % s.sim_id))
		"frame":
			s.frames += 1
			var stats = message.get("stats", {})
			stats["sim_id"] = s.sim_id
			stats["seq"] = s.frames
			if s.peer in main.multiplayer.get_peers():
				main.sim_frame.rpc_id(s.peer, stats, message.get("agents", PackedFloat32Array()))
		"error":
			fail(s, str(message.get("message", "The simulation failed")))
		"objects_applied", "probe", "notice", "drill", "exits_updated":
			var info = message.duplicate()
			info["kind"] = info["type"]
			info.erase("type")
			info["sim_id"] = s.sim_id
			notify(s.peer, info)


func reap() -> void:
	for d in dying.duplicate():
		if not OS.is_process_running(d.pid):
			dying.erase(d)
		elif not d.killed and now() - d.since > STOP_GRACE:
			OS.kill(d.pid)
			d.killed = true


func _exit_tree() -> void:
	stop_all()
	server.stop()
