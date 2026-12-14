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
		"pause":
			get_tree().paused = true
		"resume":
			get_tree().paused = false
		"speed":
			world.set_speed(clampf(float(message.get("value", 1.0)), MIN_SPEED, MAX_SPEED))
		"reset":
			world.reset_simulation()
			send({"type": "notice", "message": "Simulation reset"})
		"driver":
			world.use_guide(str(message.get("value", "policy")) == "guide")
			send({"type": "notice", "message": "Driver: %s" % world.driver_name()})
		"add_agent":
			add_agent(message)
		SimWire.MSG_REMOVE_AGENT:
			remove_agent(message)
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
