extends RefCounted

const SimWire = preload("res://rl/sim_wire.gd")
const RESTART_EPSILON = 0.25

var elapsed := 0.0
var last_t := -1.0
var total := 0
var escape_times := {}
var start_floors := {}
var fallen_prev := {}
var edge_stumbles := 0
var server_stumbles := -1
var max_pinned := 0
var crush := 0
var casualties := 0
var floor_seen := {}
var floor_clear := {}
var last_escape_t := 0.0
var complete := false
var complete_t := -1.0
var frames := 0
var active := 0


func reset() -> void:
	elapsed = 0.0
	last_t = -1.0
	total = 0
	escape_times = {}
	start_floors = {}
	fallen_prev = {}
	edge_stumbles = 0
	server_stumbles = -1
	max_pinned = 0
	crush = 0
	casualties = 0
	floor_seen = {}
	floor_clear = {}
	last_escape_t = 0.0
	complete = false
	complete_t = -1.0
	frames = 0
	active = 0


func ingest(stats: Dictionary, data: PackedFloat32Array) -> bool:
	var t := float(stats.get("t", elapsed))
	var restarted := false
	if last_t >= 0.0 and t < last_t - RESTART_EPSILON:
		reset()
		restarted = true
	last_t = t
	frames += 1
	if not complete:
		elapsed = t
	var stride := SimWire.AGENT_STRIDE
	var occupancy := {}
	var seen := 0
	var resolved := 0
	var live := 0
	for i in range(0, data.size() - stride + 1, stride):
		var slot := int(data[i + SimWire.I_SLOT])
		var flags := int(data[i + SimWire.I_FLAGS])
		var fi := int(data[i + SimWire.I_FLOOR])
		if flags & SimWire.FLAG_DORMANT:
			continue
		seen += 1
		if not start_floors.has(slot):
			start_floors[slot] = fi
		var gone := flags & SimWire.FLAG_RETIRED != 0
		if flags & SimWire.FLAG_EVACUATED and not escape_times.has(slot):
			escape_times[slot] = t
			last_escape_t = maxf(last_escape_t, t)
		if gone:
			resolved += 1
		else:
			live += 1
			occupancy[fi] = int(occupancy.get(fi, 0)) + 1
		var fallen := flags & SimWire.FLAG_FALLEN != 0
		if fallen and not bool(fallen_prev.get(slot, false)):
			edge_stumbles += 1
		fallen_prev[slot] = fallen
	var escapes = stats.get("escapes", [])
	if escapes is Array:
		for row in escapes:
			if row is Array and row.size() >= 2:
				var s := int(row[0])
				var et := float(row[1])
				if not escape_times.has(s) or absf(float(escape_times[s]) - et) > 0.0001:
					escape_times[s] = et
					last_escape_t = maxf(last_escape_t, et)
				if row.size() >= 3 and not start_floors.has(s):
					start_floors[s] = int(row[2])
	total = maxi(maxi(total, int(stats.get("agents", 0))), seen)
	active = int(stats.get("active", live))
	if stats.has("stumbles"):
		server_stumbles = int(stats.get("stumbles", 0))
	max_pinned = maxi(max_pinned, int(stats.get("pinned_agents", 0)))
	crush = maxi(crush, int(stats.get("crush_incidents", 0)))
	casualties = maxi(casualties, int(stats.get("casualties", 0)))
	for fi in occupancy:
		floor_seen[fi] = true
		floor_clear[fi] = -1.0
	for fi in floor_seen:
		if not occupancy.has(fi) and float(floor_clear.get(fi, -1.0)) < 0.0:
			floor_clear[fi] = t
	if not complete:
		var done_flag := bool(stats.get("drill_complete", false)) or bool(stats.get("time_expired", false))
		var all_resolved := total > 0 and live == 0 and resolved > 0 and active == 0
		if done_flag or all_resolved:
			complete = true
			complete_t = t
			elapsed = t
			if escape_times.size() == total and total > 0:
				elapsed = max_escape()
	return restarted


func max_escape() -> float:
	var best := 0.0
	for s in escape_times:
		best = maxf(best, float(escape_times[s]))
	return best


func stumbles() -> int:
	return server_stumbles if server_stumbles >= 0 else edge_stumbles


func sorted_times() -> Array:
	var xs := []
	for s in escape_times:
		xs.append(float(escape_times[s]))
	xs.sort()
	return xs


static func percentile(xs: Array, p: float) -> float:
	if xs.is_empty():
		return 0.0
	var ordered := xs.duplicate()
	ordered.sort()
	var rank := clampf(p, 0.0, 100.0) / 100.0 * float(ordered.size() - 1)
	var lo := int(floor(rank))
	var hi := mini(lo + 1, ordered.size() - 1)
	return float(ordered[lo]) + (float(ordered[hi]) - float(ordered[lo])) * (rank - float(lo))


func summary() -> Dictionary:
	var xs := sorted_times()
	var escaped := xs.size()
	var mean := 0.0
	for x in xs:
		mean += float(x)
	mean = mean / float(escaped) if escaped > 0 else 0.0
	var clearance := {}
	var keys := floor_seen.keys()
	keys.sort()
	for fi in keys:
		clearance[fi] = float(floor_clear.get(fi, -1.0))
	return {
		"agents": total,
		"escaped": escaped,
		"escape_rate_pct": 100.0 * float(escaped) / float(total) if total > 0 else 0.0,
		"elapsed_s": elapsed,
		"p50_s": percentile(xs, 50.0),
		"p90_s": percentile(xs, 90.0),
		"mean_s": mean,
		"last_out_s": float(xs[-1]) if escaped > 0 else 0.0,
		"max_pinned": max_pinned,
		"crush_incidents": crush,
		"stumbles": stumbles(),
		"casualties": casualties,
		"floor_clearance": clearance,
		"complete": complete,
		"stalled_s": maxf(0.0, last_t - maxf(last_escape_t, 0.0)) if active > 0 else 0.0,
	}


static func delta(current: Dictionary, baseline: Dictionary) -> Dictionary:
	return {
		"time_s": float(current.get("elapsed_s", 0.0)) - float(baseline.get("elapsed_s", 0.0)),
		"p50_s": float(current.get("p50_s", 0.0)) - float(baseline.get("p50_s", 0.0)),
		"p90_s": float(current.get("p90_s", 0.0)) - float(baseline.get("p90_s", 0.0)),
		"crush": int(current.get("crush_incidents", 0)) - int(baseline.get("crush_incidents", 0)),
		"escaped_pct": float(current.get("escape_rate_pct", 0.0)) - float(baseline.get("escape_rate_pct", 0.0)),
		"stumbles": int(current.get("stumbles", 0)) - int(baseline.get("stumbles", 0)),
		"max_pinned": int(current.get("max_pinned", 0)) - int(baseline.get("max_pinned", 0)),
	}


static func trend(value: float, lower_is_better: bool) -> int:
	if absf(value) < 0.05:
		return 0
	var better := value < 0.0 if lower_is_better else value > 0.0
	return 1 if better else -1


static func delta_items(d: Dictionary) -> Array:
	var items := []
	var t := float(d.get("time_s", 0.0))
	items.append({"key": "time_s", "text": "%+.1fs %s" % [t, "faster" if t < 0.0 else "slower"] if absf(t) >= 0.05 else "±0.0s total time", "trend": trend(t, true)})
	var p90 := float(d.get("p90_s", 0.0))
	items.append({"key": "p90_s", "text": "%+.1fs p90" % p90 if absf(p90) >= 0.05 else "±0.0s p90", "trend": trend(p90, true)})
	var c := int(d.get("crush", 0))
	items.append({"key": "crush", "text": "%+d crush incidents" % c if c != 0 else "±0 crush incidents", "trend": trend(float(c), true)})
	var e := float(d.get("escaped_pct", 0.0))
	items.append({"key": "escaped_pct", "text": "%+.1f%% escaped" % e if absf(e) >= 0.05 else "±0.0% escaped", "trend": trend(e, false)})
	var s := int(d.get("stumbles", 0))
	items.append({"key": "stumbles", "text": "%+d stumbles" % s if s != 0 else "±0 stumbles", "trend": trend(float(s), true)})
	var mp := int(d.get("max_pinned", 0))
	items.append({"key": "max_pinned", "text": "%+d max pinned" % mp if mp != 0 else "±0 max pinned", "trend": trend(float(mp), true)})
	return items


static func delta_text(d: Dictionary) -> String:
	var parts := []
	for item in delta_items(d):
		if item.key in ["time_s", "crush", "escaped_pct", "stumbles"]:
			parts.append(item.text)
	return "vs Baseline: " + ", ".join(parts)


static func clock(seconds: float) -> String:
	var s := maxf(seconds, 0.0)
	var m := int(s / 60.0)
	return "%02d:%04.1f" % [m, s - float(m) * 60.0]
