extends RefCounted

const SimWire = preload("res://rl/sim_wire.gd")
const CAPACITY = 1200
const SAMPLE_HZ = 4.0
const SAMPLE_SECONDS = 1.0 / SAMPLE_HZ
const RESTART_EPSILON = 0.25
const TIME_EPSILON = 0.0005

var capacity := CAPACITY
var sample_seconds := SAMPLE_SECONDS
var ring := []
var head := 0
var count := 0
var last_t := -INF
var scrubbing := false
var scrub_index := -1
var dropped := 0


func _init(cap := CAPACITY, interval := SAMPLE_SECONDS) -> void:
	capacity = maxi(cap, 2)
	sample_seconds = maxf(interval, 0.0)
	clear()


func clear() -> void:
	ring = []
	ring.resize(capacity)
	head = 0
	count = 0
	last_t = -INF
	scrubbing = false
	scrub_index = -1
	dropped = 0


static func make_snapshot(stats: Dictionary, agents: PackedFloat32Array, attention = null) -> Dictionary:
	var stride := SimWire.AGENT_STRIDE
	var n := agents.size() / stride
	var slots := PackedInt32Array()
	var positions := PackedVector3Array()
	var yaws := PackedFloat32Array()
	var states := PackedInt32Array()
	var floors := PackedInt32Array()
	slots.resize(n)
	positions.resize(n)
	yaws.resize(n)
	states.resize(n)
	floors.resize(n)
	for i in n:
		var b := i * stride
		slots[i] = int(agents[b + SimWire.I_SLOT])
		positions[i] = Vector3(agents[b + SimWire.I_X], agents[b + SimWire.I_Y], agents[b + SimWire.I_Z])
		yaws[i] = agents[b + SimWire.I_YAW]
		states[i] = int(agents[b + SimWire.I_STATE])
		floors[i] = int(agents[b + SimWire.I_FLOOR])
	var attn = attention if attention != null else stats.get("attention", {})
	var fire = stats.get("fire_cells", [])
	return {
		"t": float(stats.get("t", 0.0)),
		"slots": slots,
		"positions": positions,
		"yaws": yaws,
		"states": states,
		"floors": floors,
		"agents": agents.duplicate(),
		"fire_cells": fire.duplicate(true) if fire is Array else [],
		"stats": stats.duplicate(true),
		"attention": attn.duplicate(true) if attn is Dictionary else {},
	}


func physical(index: int) -> int:
	return (head - count + index + capacity * 2) % capacity


func should_record(t: float) -> bool:
	return count == 0 or t < last_t - RESTART_EPSILON or t >= last_t + sample_seconds - TIME_EPSILON


func record_frame(snapshot: Dictionary, force := false) -> bool:
	var t := float(snapshot.get("t", 0.0))
	if count > 0 and t < last_t - RESTART_EPSILON:
		clear()
	if count > 0 and not force and t < last_t + sample_seconds - TIME_EPSILON:
		return false
	ring[head] = snapshot
	head = (head + 1) % capacity
	if count < capacity:
		count += 1
	else:
		dropped += 1
		if scrubbing:
			scrub_index = maxi(scrub_index - 1, 0)
	last_t = t
	return true


func get_frame_count() -> int:
	return count


func get_frame(index: int) -> Dictionary:
	if count == 0:
		return {}
	var i := clampi(index, 0, count - 1)
	var f = ring[physical(i)]
	return f if f is Dictionary else {}


func frame_time(index: int) -> float:
	return float(get_frame(index).get("t", 0.0))


func first_time() -> float:
	return frame_time(0) if count > 0 else 0.0


func last_time() -> float:
	return frame_time(count - 1) if count > 0 else 0.0


func get_duration() -> float:
	if count < 2:
		return 0.0
	return last_time() - first_time()


func index_at_time(t: float) -> int:
	if count == 0:
		return -1
	var lo := 0
	var hi := count - 1
	if t <= frame_time(0):
		return 0
	if t >= frame_time(hi):
		return hi
	while hi - lo > 1:
		var mid := (lo + hi) >> 1
		if frame_time(mid) <= t:
			lo = mid
		else:
			hi = mid
	return lo if t - frame_time(lo) <= frame_time(hi) - t else hi


func get_frame_at_time(t: float) -> Dictionary:
	var i := index_at_time(t)
	return get_frame(i) if i >= 0 else {}


func set_scrub_mode(active: bool, index := -1) -> void:
	if not active or count == 0:
		scrubbing = false
		scrub_index = -1
		return
	scrubbing = true
	scrub_index = clampi(index if index >= 0 else (scrub_index if scrub_index >= 0 else count - 1), 0, count - 1)


func is_scrubbing() -> bool:
	return scrubbing


func get_scrub_index() -> int:
	return scrub_index


func scrub_to(index: int) -> Dictionary:
	if count == 0:
		return {}
	set_scrub_mode(true, clampi(index, 0, count - 1))
	return get_frame(scrub_index)


func step(delta: int) -> Dictionary:
	if count == 0:
		return {}
	var base := scrub_index if scrubbing else count - 1
	return scrub_to(base + delta)


func scrub_frame() -> Dictionary:
	return get_frame(scrub_index) if scrubbing else {}
