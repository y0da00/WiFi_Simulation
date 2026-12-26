class_name EvacOptimizer
extends Node

signal results_ready(kind: StringName, items: Array)
signal grid_edited(edit: RefCounted, undone: bool)
signal baseline_changed

enum Sev {LOW, MEDIUM, HIGH, CRITICAL}
enum BnKind {DOORWAY, CORRIDOR, STAIR_LANDING}

const SEV_NAMES = ["LOW", "MEDIUM", "HIGH", "CRITICAL"]
const KIND_NAMES = ["DOORWAY", "CORRIDOR", "STAIR_LANDING"]
const WALK_SPEED = 1.3
const DOOR_FLOW = 1.33
const STAIR_FLOW = 1.1
const DEFAULT_OCCUPANTS = 120.0
const EXIT_WIDTH = 1.2
const EXIT_GAP = 3.0
const PIN_GAP = 4.0
const PREFILTER_GAP = 2.0
const PREFILTER_KEEP = 16
const EXACT_KEEP = 7
const WINDOW_STRIDE = 2
const WINDOW_STEP = 0.3
const WINDOW_DEPTH = 0.45
const MIN_SPREAD = 2.0
const WALL_DEPTH = 0.9
const STAIR_AVOID = 1.2
const RELAX_EPS = 0.0005
const SQRT2 = 1.41421356
const NEAR_WALL = 2.5
const UNREACH_BONUS = 1000.0
const MIN_ROOM = 16
const EMA_TAU = 5.0
const DENSITY_RADIUS = 1.0
const RHO_JAM = 3.5
const RHO_STOP = 5.4
const B_AMBER = 0.55
const B_RED = 0.75
const B_WATCH = 0.3
const MAX_BOTTLENECKS = 5
const MIN_FLOW_FRACTION = 0.04
const WIDEN_TARGET = 1.6
const NARROW_DOOR = 1.2
const MIN_CLEAR = 0.9
const COMFORT_CLEAR = 1.2
const LANDING_CLEAR = 1.5
const EXIT_NEAR = 2.5
const PROP_REACH = 1.2
const BREACH_MAX_THICK = 0.3
const BREACH_MIN_GAIN = 3.0
const BREACH_REACH = 1.6
const SIGN_RATIO = 1.6
const LOW_DELTA_PCT = 3.0
const OVERLAY_LAYER = 1 << 19
const PIN_COLORS = [Color(0.133, 0.773, 0.369), Color(0.024, 0.714, 0.831), Color(0.961, 0.62, 0.043)]
const AMBER = Color(0.961, 0.62, 0.043)
const RED = Color(0.937, 0.267, 0.267)
const PORTAL_COLOR = Color(0.133, 0.95, 0.42)
const SEV_COLORS = [Color(0.376, 0.647, 0.98), Color(0.961, 0.62, 0.043), Color(0.976, 0.451, 0.086), Color(0.937, 0.267, 0.267)]
const FIX_LABELS = {&"widen": "Widen doorway", &"breach": "Add breach shortcut", &"sign": "Place overhead exit sign", &"remove_prop": "Remove obstructing prop", &"": "Monitor"}


class ExitCandidate:
	extends RefCounted
	var id := 0
	var rank := 0
	var floor_index := 0
	var cells: Array[Vector2i] = []
	var window := PackedInt32Array()
	var exit_cells := PackedInt32Array()
	var wall_cells := PackedInt32Array()
	var center := Vector2.ZERO
	var wall_center := Vector2.ZERO
	var wall_id := -1
	var world_pos := Vector3.ZERO
	var normal := Vector3.ZERO
	var wall_depth := 0.0
	var width_m := 0.0
	var score := 0.0
	var gain := 0.0
	var key := 0.0
	var deltas := {}
	var predicted := {}
	var label := ""

	func to_dict() -> Dictionary:
		return {"id": id, "rank": rank, "floor": floor_index, "center": center, "world_pos": world_pos, "normal": normal,
			"width_m": width_m, "score": score, "deltas": deltas.duplicate(), "predicted": predicted.duplicate(), "label": label,
			"cells": exit_cells.size()}


class Bottleneck:
	extends RefCounted
	var id := 0
	var rank := 0
	var kind := BnKind.CORRIDOR
	var floor_index := 0
	var cells: Array[Vector2i] = []
	var cell_ids := PackedInt32Array()
	var world_pos := Vector3.ZERO
	var b_index := 0.0
	var wait_s := 0.0
	var width_m := 0.0
	var flow := 0.0
	var density := 0.0
	var fix := &""
	var fix_args := {}
	var fix_cells := PackedInt32Array()
	var summary := ""
	var recommendation := ""

	func level() -> String:
		if b_index >= B_RED:
			return "RED"
		if b_index >= B_AMBER:
			return "AMBER"
		return "WATCH"

	func to_dict() -> Dictionary:
		return {"id": id, "rank": rank, "kind": KIND_NAMES[kind], "floor": floor_index, "world_pos": world_pos, "b_index": b_index,
			"wait_s": wait_s, "width_m": width_m, "flow": flow, "fix": String(fix), "summary": summary,
			"recommendation": recommendation, "level": level()}


class SafetyIssue:
	extends RefCounted
	var prop_id := ""
	var kind := ""
	var sev := Sev.LOW
	var floor_index := 0
	var clear_w_m := INF
	var mean_delta_pct := 0.0
	var unreach_created := 0.0
	var exit_distance := INF
	var world_pos := Vector3.ZERO
	var size := Vector3.ONE
	var reason := ""

	func to_dict() -> Dictionary:
		return {"prop_id": prop_id, "kind": kind, "severity": SEV_NAMES[sev], "sev": sev, "floor": floor_index,
			"clear_w_m": clear_w_m, "mean_delta_pct": mean_delta_pct, "world_pos": world_pos, "reason": reason}


class GridEdit:
	extends RefCounted
	var kind := &""
	var floor_index := 0
	var cells: Array[Vector2i] = []
	var cell_ids := PackedInt32Array()
	var prev_bytes := PackedByteArray()
	var hidden_nodes: Array = []
	var disabled_colliders: Array = []
	var spawned_nodes: Array = []
	var added_exit_ids: Array[int] = []
	var label := ""
	var saved := {}
	var spec := {}
	var result := {}


class MetricsSnapshot:
	extends RefCounted
	var mean_m := 0.0
	var mean_s := 0.0
	var p95_m := 0.0
	var p95_s := 0.0
	var max_m := 0.0
	var worst_room_m := 0.0
	var t_clear_s := 0.0
	var unreach_w := 0.0
	var reach_w := 0.0
	var total_w := 0.0
	var per_exit_load := {}

	func to_dict() -> Dictionary:
		return {"mean_m": mean_m, "mean_s": mean_s, "p95_m": p95_m, "p95_s": p95_s, "max_m": max_m, "worst_room_m": worst_room_m,
			"t_clear_s": t_clear_s, "unreach_w": unreach_w, "reach_w": reach_w, "total_w": total_w, "per_exit_load": per_exit_load.duplicate()}


var nav
var loader
var visual_loader
var host: Object
var overlay: Node3D
var occupants := DEFAULT_OCCUPANTS
var generation := 0
var cache_key := 0
var occ := []
var occ_total := 0
var walk_cache := []
var edt_cache := []
var edt_key := 0
var base_field := {}
var base_metrics: MetricsSnapshot
var current_metrics: MetricsSnapshot
var baseline_a: MetricsSnapshot
var flows := []
var fars := []
var stair_flows := {}
var candidates: Array = []
var bottlenecks: Array = []
var issues: Array = []
var edits: Array = []
var props: Array = []
var density := []
var density_peak := []
var hazard_cells := {}
var pin_nodes: Array = []
var ring_nodes: Array = []
var issue_nodes: Array = []
var pulse_time := 0.0
var last_run_ms := {}
var last_status := ""
var headless := false
var async_pending := {}


func _init() -> void:
	name = "EvacOptimizer"
	headless = DisplayServer.get_name() == "headless"


func setup(grid, building_loader = null, host_node: Object = null, overlay_parent: Node = null, wall_loader = null) -> void:
	nav = grid
	loader = building_loader
	visual_loader = wall_loader if wall_loader != null else building_loader
	host = host_node
	if overlay == null or not is_instance_valid(overlay):
		overlay = Node3D.new()
		overlay.name = "OptimizerOverlay"
	if overlay.get_parent() != null:
		overlay.get_parent().remove_child(overlay)
	if overlay_parent != null:
		overlay_parent.add_child(overlay)
	else:
		add_child(overlay)
	invalidate()


func ready_for_analysis() -> bool:
	return nav != null and not nav.floors.is_empty() and nav.width > 0 and nav.height > 0


func invalidate() -> void:
	cache_key = 0
	base_field = {}
	generation += 1


func ground_floor():
	return nav.floors[nav.ground]


func cell_count() -> int:
	return nav.width * nav.height


func grid_key() -> int:
	if not ready_for_analysis():
		return 0
	var parts := []
	for f in nav.floors:
		parts.append(hash(f.raw))
		parts.append(hash(f.free))
		parts.append(hash(f.exit))
		parts.append(hash(f.object_block))
	var g = ground_floor()
	parts.append(g.all_exits.size())
	parts.append(str(g.blocked_indices))
	parts.append(str(hazard_cells.keys()))
	return hash(parts)


func grid_bytes() -> PackedByteArray:
	var out := PackedByteArray()
	if not ready_for_analysis():
		return out
	for f in nav.floors:
		out.append_array(f.raw)
		out.append_array(f.free)
		out.append_array(f.exit)
		out.append_array(f.distance.to_byte_array())
	var g = ground_floor()
	out.append_array(var_to_bytes([g.all_exits, g.blocked_indices, g.exits.size()]))
	return out


func ensure_cache() -> void:
	var key := grid_key()
	if key == cache_key and not base_field.is_empty():
		return
	cache_key = key
	build_walk_cache()
	build_occupancy()
	base_field = solve_full([])
	base_metrics = measure(base_field, {})
	current_metrics = base_metrics
	compute_flows(base_field)
	if density.size() != nav.floors.size():
		density = []
		density_peak = []
		for f in nav.floors:
			density.append({})
			density_peak.append({})


func build_walk_cache() -> void:
	walk_cache = []
	var n := cell_count()
	for f in nav.floors:
		var walk := PackedByteArray()
		walk.resize(n)
		var in_floor: PackedByteArray = f.in_floor
		var raw: PackedByteArray = f.raw
		for idx in n:
			walk[idx] = 1 if in_floor[idx] == 1 and raw[idx] == 0 else 0
		walk_cache.append(walk)


func build_occupancy() -> void:
	occ = []
	occ_total = 0
	var n := cell_count()
	for f in nav.floors:
		var cells := PackedInt32Array()
		var walk: PackedByteArray = walk_cache[f.index]
		var free: PackedByteArray = f.free
		var room_of: PackedInt32Array = f.room_of
		var no_spawn: PackedByteArray = f.no_spawn
		var has_ns := no_spawn.size() == n
		var has_room := room_of.size() == n
		for idx in n:
			if walk[idx] == 1 and free[idx] == 1 and (not has_room or room_of[idx] >= 0) and (not has_ns or no_spawn[idx] == 0):
				cells.append(idx)
		occ.append(cells)
		occ_total += cells.size()


func occupant_weight() -> float:
	return occupants / float(maxi(occ_total, 1))


func open_exit_seeds(f, extra: Array) -> Dictionary:
	var seeds := {}
	var blocked: PackedByteArray = f.object_block
	var has_blocked := not blocked.is_empty()
	if f.index == nav.ground:
		for i in f.all_exit_cells.size():
			if i in f.blocked_indices:
				continue
			for idx in f.all_exit_cells[i]:
				if has_blocked and blocked[idx] == 1:
					continue
				seeds[idx] = [0.0, i, -1]
		for e in extra:
			for idx in e.cells:
				if has_blocked and blocked[idx] == 1:
					continue
				seeds[idx] = [0.0, int(e.owner), -1]
	elif not nav.multifloor:
		for cells in f.exit_cells:
			for idx in cells:
				if has_blocked and blocked[idx] == 1:
					continue
				seeds[idx] = [0.0, -2, -1]
	return seeds


func field_distance_at(dist: PackedFloat32Array, p: Vector2) -> float:
	var idx: int = nav.cell_at(p)
	if idx < 0:
		return INF
	if dist[idx] < INF:
		return dist[idx]
	var best := INF
	for nb in nav.neighbors(idx):
		best = minf(best, dist[nb] + nav.CELL)
	return best


func along_cost(s, base: float, d_foot: float, x: float) -> float:
	var t: float = clampf(s.toward(x), -s.reach, s.run + s.reach)
	if t < 0.0:
		return maxf(base + t, minf(base, d_foot))
	if t <= s.run:
		return base + s.slope * t / s.run
	return base + s.slope + t - s.run


func stair_seeds_for(f, field: Dictionary, seeds: Dictionary) -> void:
	if not nav.multifloor:
		return
	var walk: PackedByteArray = walk_cache[f.index]
	for s in f.stairs_out:
		var dst_dist: PackedFloat32Array = field.dist[s.dst()]
		var dst_owner: PackedInt32Array = field.owner[s.dst()]
		var cell: int = s.dst_cell()
		if cell < 0:
			continue
		var d_foot: float = dst_dist[cell]
		if d_foot == INF:
			continue
		var at_zero := field_distance_at(dst_dist, s.dst_mid())
		var base: float = at_zero if at_zero < INF else d_foot + s.foot
		var own: int = dst_owner[cell]
		var entry = nav.quad(s, -s.reach, 0.0, -s.opening(), s.opening()) if s.up else nav.quad(s, s.run, s.run + s.reach, -s.opening(), s.opening())
		for idx in nav.cells_in_polygon(entry):
			if walk[idx] != 1:
				continue
			var v: float = along_cost(s, base, d_foot, s.along(nav.center(idx)))
			var cur = seeds.get(idx)
			if cur == null or v < float(cur[0]):
				seeds[idx] = [v, own, s.index]


func new_field() -> Dictionary:
	var n := cell_count()
	var dist := []
	var own := []
	var parent := []
	var order := []
	var via := []
	for f in nav.floors:
		var d := PackedFloat32Array()
		d.resize(n)
		d.fill(INF)
		dist.append(d)
		var o := PackedInt32Array()
		o.resize(n)
		o.fill(-1)
		own.append(o)
		var p := PackedInt32Array()
		p.resize(n)
		p.fill(-1)
		parent.append(p)
		order.append(PackedInt32Array())
		via.append({})
	return {"dist": dist, "owner": own, "parent": parent, "order": order, "via": via}


func copy_field(src: Dictionary) -> Dictionary:
	var dist := []
	var own := []
	for d in src.dist:
		dist.append(d.duplicate())
	for o in src.owner:
		own.append(o.duplicate())
	return {"dist": dist, "owner": own}


func solve_full(extra: Array) -> Dictionary:
	var field := new_field()
	for fi in nav.solve_order():
		var f = nav.floors[fi]
		var seeds := open_exit_seeds(f, extra)
		stair_seeds_for(f, field, seeds)
		relax_floor(f, field, seeds, true, true)
	return field


func solve_delta(extra: Array, ground_only := false) -> Dictionary:
	var field := copy_field(base_field)
	for fi in nav.solve_order():
		var f = nav.floors[fi]
		if fi != nav.ground and ground_only:
			continue
		var seeds := {}
		if fi == nav.ground:
			var blocked: PackedByteArray = f.object_block
			var has_blocked := not blocked.is_empty()
			for e in extra:
				for idx in e.cells:
					if has_blocked and blocked[idx] == 1:
						continue
					seeds[idx] = [0.0, int(e.owner), -1]
		else:
			stair_seeds_for(f, field, seeds)
		if not seeds.is_empty():
			relax_floor(f, field, seeds, false, false)
	return field


func relax_floor(f, field: Dictionary, seeds: Dictionary, track: bool, exit_force: bool) -> int:
	var fi: int = f.index
	var w: int = nav.width
	var h: int = nav.height
	var walk: PackedByteArray = walk_cache[fi]
	var free: PackedByteArray = f.free
	var dist: PackedFloat32Array = field.dist[fi]
	var own: PackedInt32Array = field.owner[fi]
	var parent := PackedInt32Array()
	var order := PackedInt32Array()
	var via: Dictionary = {}
	if track:
		parent = field.parent[fi]
		via = field.via[fi]
	var keys := PackedFloat32Array()
	var vals := PackedInt32Array()
	keys.resize(maxi(seeds.size() * 2, 64))
	vals.resize(keys.size())
	var size := 0
	var improved := 0
	var seed_keys := seeds.keys()
	seed_keys.sort()
	for idx in seed_keys:
		var sd: Array = seeds[idx]
		var v: float = sd[0]
		var is_exit: bool = int(sd[2]) < 0 and v == 0.0 and exit_force
		if not is_exit and (walk[idx] != 1 or not (v < dist[idx] - RELAX_EPS)):
			continue
		if is_exit and not (v < dist[idx]) and dist[idx] == 0.0 and own[idx] >= 0:
			continue
		dist[idx] = v
		own[idx] = int(sd[1])
		if track:
			parent[idx] = -1
			if int(sd[2]) >= 0:
				via[idx] = int(sd[2])
		improved += 1
		if size >= keys.size():
			keys.resize(keys.size() * 2)
			vals.resize(vals.size() * 2)
		keys[size] = v
		vals[size] = idx
		var j := size
		size += 1
		while j > 0:
			var pj := (j - 1) >> 1
			if keys[pj] <= keys[j]:
				break
			var tk := keys[pj]
			keys[pj] = keys[j]
			keys[j] = tk
			var tv := vals[pj]
			vals[pj] = vals[j]
			vals[j] = tv
			j = pj
	var sx := PackedInt32Array([1, -1, 0, 0, 1, 1, -1, -1])
	var sy := PackedInt32Array([0, 0, 1, -1, 1, -1, 1, -1])
	var straight: float = nav.CELL
	var diag: float = nav.CELL * SQRT2
	while size > 0:
		var top_key: float = keys[0]
		var idx: int = vals[0]
		var last := size - 1
		keys[0] = keys[last]
		vals[0] = vals[last]
		size = last
		var i := 0
		while true:
			var smallest := i
			var left := 2 * i + 1
			var right := left + 1
			if left < last and keys[left] < keys[smallest]:
				smallest = left
			if right < last and keys[right] < keys[smallest]:
				smallest = right
			if smallest == i:
				break
			var tk2 := keys[i]
			keys[i] = keys[smallest]
			keys[smallest] = tk2
			var tv2 := vals[i]
			vals[i] = vals[smallest]
			vals[smallest] = tv2
			i = smallest
		if top_key > dist[idx]:
			continue
		if track:
			order.append(idx)
		var x := idx % w
		var y := idx / w
		var base_d: float = dist[idx]
		var base_o: int = own[idx]
		for k in 8:
			var nx := x + sx[k]
			var ny := y + sy[k]
			if nx < 0 or ny < 0 or nx >= w or ny >= h:
				continue
			var m := ny * w + nx
			if walk[m] == 0:
				continue
			var diagonal := k >= 4
			if diagonal and not (walk[y * w + nx] == 1 and walk[ny * w + x] == 1):
				continue
			var step: float = (diag if diagonal else straight) * (1.0 if free[m] == 1 else NEAR_WALL)
			var cand: float = base_d + step
			if cand < dist[m] - RELAX_EPS:
				dist[m] = cand
				own[m] = base_o
				improved += 1
				if track:
					parent[m] = idx
				if size >= keys.size():
					keys.resize(keys.size() * 2)
					vals.resize(vals.size() * 2)
				keys[size] = cand
				vals[size] = m
				var j2 := size
				size += 1
				while j2 > 0:
					var pj2 := (j2 - 1) >> 1
					if keys[pj2] <= keys[j2]:
						break
					var tk3 := keys[pj2]
					keys[pj2] = keys[j2]
					keys[j2] = tk3
					var tv3 := vals[pj2]
					vals[pj2] = vals[j2]
					vals[j2] = tv3
					j2 = pj2
	field.dist[fi] = dist
	field.owner[fi] = own
	if track:
		field.parent[fi] = parent
		field.order[fi] = order
		field.via[fi] = via
	return improved


func exit_width(owner: int, extra_widths: Dictionary) -> float:
	if extra_widths.has(owner):
		return float(extra_widths[owner])
	if owner < 0:
		return 1.0
	var g = ground_floor()
	if owner >= g.all_exits.size():
		return EXIT_WIDTH
	var c: Vector2 = g.all_exits[owner]
	for d in g.doors:
		if d.exterior and d.center.distance_to(c) < 0.6:
			var poly: PackedVector2Array = d.poly
			var longest := 0.0
			for i in poly.size():
				longest = maxf(longest, poly[i].distance_to(poly[(i + 1) % poly.size()]))
			return clampf(longest, 0.7, 3.0)
	var r := Rect2()
	var first := true
	for idx in g.all_exit_cells[owner]:
		var p: Vector2 = nav.center(idx)
		if first:
			r = Rect2(p, Vector2.ZERO)
			first = false
		else:
			r = r.expand(p)
	return clampf(maxf(r.size.x, r.size.y), 0.8, 2.4)


func measure(field: Dictionary, extra_widths: Dictionary) -> MetricsSnapshot:
	var snap := MetricsSnapshot.new()
	var w := occupant_weight()
	var vals := PackedFloat32Array()
	var sum := 0.0
	var far := {}
	var loads := {}
	for f in nav.floors:
		var dist: PackedFloat32Array = field.dist[f.index]
		var own: PackedInt32Array = field.owner[f.index]
		var cells: PackedInt32Array = occ[f.index]
		for idx in cells:
			var v: float = dist[idx]
			if v == INF:
				snap.unreach_w += w
				continue
			vals.append(v)
			sum += v
			snap.max_m = maxf(snap.max_m, v)
			var o: int = own[idx]
			loads[o] = loads.get(o, 0.0) + w
			far[o] = maxf(far.get(o, 0.0), v)
		for room in f.rooms:
			if room.cells.size() < MIN_ROOM:
				continue
			var best := INF
			for idx in room.cells:
				best = minf(best, dist[idx])
			if best < INF:
				snap.worst_room_m = maxf(snap.worst_room_m, best)
	snap.reach_w = w * vals.size()
	snap.total_w = snap.reach_w + snap.unreach_w
	if not vals.is_empty():
		snap.mean_m = sum / vals.size()
		vals.sort()
		snap.p95_m = vals[clampi(int(ceil(0.95 * vals.size())) - 1, 0, vals.size() - 1)]
	snap.mean_s = snap.mean_m / WALK_SPEED
	snap.p95_s = snap.p95_m / WALK_SPEED
	var t := 0.0
	for o in loads:
		var cap := exit_width(int(o), extra_widths) * DOOR_FLOW
		t = maxf(t, float(far[o]) / WALK_SPEED + float(loads[o]) / maxf(cap, 0.1))
	snap.t_clear_s = t
	snap.per_exit_load = loads
	return snap


func pct(base: float, now: float) -> float:
	if base <= 0.000001:
		return 0.0
	return (base - now) / base * 100.0


func deltas_of(a: MetricsSnapshot, b: MetricsSnapshot) -> Dictionary:
	var total := maxf(a.total_w, 0.000001)
	return {"mean_pct": pct(a.mean_m, b.mean_m), "p95_pct": pct(a.p95_m, b.p95_m), "worst_room_pct": pct(a.worst_room_m, b.worst_room_m),
		"max_pct": pct(a.max_m, b.max_m), "clear_pct": pct(a.t_clear_s, b.t_clear_s),
		"unreach_fixed_pct": 100.0 * maxf(a.unreach_w - b.unreach_w, 0.0) / total,
		"mean_s_before": a.mean_s, "mean_s_after": b.mean_s, "p95_s_before": a.p95_s, "p95_s_after": b.p95_s,
		"t_clear_before": a.t_clear_s, "t_clear_after": b.t_clear_s}


func compute_flows(field: Dictionary) -> void:
	flows = []
	fars = []
	stair_flows = {}
	var n := cell_count()
	var w := occupant_weight()
	for f in nav.floors:
		var fl := PackedFloat32Array()
		fl.resize(n)
		fl.fill(0.0)
		var fr := PackedFloat32Array()
		fr.resize(n)
		fr.fill(0.0)
		var dist: PackedFloat32Array = field.dist[f.index]
		for idx in occ[f.index]:
			if dist[idx] < INF:
				fl[idx] = w
				fr[idx] = dist[idx]
		flows.append(fl)
		fars.append(fr)
	var order_list: Array = nav.solve_order()
	for k in range(order_list.size() - 1, -1, -1):
		var fi: int = order_list[k]
		var fl: PackedFloat32Array = flows[fi]
		var fr: PackedFloat32Array = fars[fi]
		var order: PackedInt32Array = field.order[fi]
		var parent: PackedInt32Array = field.parent[fi]
		var via: Dictionary = field.via[fi]
		for j in range(order.size() - 1, -1, -1):
			var c: int = order[j]
			var p: int = parent[c]
			if p >= 0:
				fl[p] += fl[c]
				if fr[c] > fr[p]:
					fr[p] = fr[c]
			elif via.has(c):
				var si: int = via[c]
				stair_flows[si] = stair_flows.get(si, 0.0) + fl[c]
				var s = nav.stairs[si]
				var cell: int = s.dst_cell()
				if cell >= 0:
					var dst_fl: PackedFloat32Array = flows[s.dst()]
					var dst_fr: PackedFloat32Array = fars[s.dst()]
					dst_fl[cell] += fl[c]
					dst_fr[cell] = maxf(dst_fr[cell], fr[c])
					flows[s.dst()] = dst_fl
					fars[s.dst()] = dst_fr
		flows[fi] = fl
		fars[fi] = fr


func compute_baseline() -> MetricsSnapshot:
	if not ready_for_analysis():
		return null
	sync_props()
	ensure_cache()
	if baseline_a == null:
		baseline_a = base_metrics
	baseline_changed.emit()
	return base_metrics


func freeze_baseline() -> void:
	ensure_cache()
	baseline_a = base_metrics
	baseline_changed.emit()


func sync_props() -> void:
	if host != null and host.has_method("optimizer_props"):
		var list: Array = host.optimizer_props()
		props = list.duplicate(true)
		if host.has_method("optimizer_shares_nav") and host.optimizer_shares_nav():
			return
		nav.set_objects(props)


func set_props(list: Array) -> void:
	props = list.duplicate(true)
	nav.set_objects(props)
	invalidate()


func set_hazard_cells(floor_index: int, cells: Array) -> void:
	hazard_cells[floor_index] = cells.duplicate()
	invalidate()


func ingest_density(samples: Array, dt: float) -> void:
	if not ready_for_analysis():
		return
	if density.size() != nav.floors.size():
		density = []
		density_peak = []
		for f in nav.floors:
			density.append({})
			density_peak.append({})
	var fresh := []
	for f in nav.floors:
		fresh.append({})
	var reach := int(ceil(DENSITY_RADIUS / nav.CELL))
	var unit := 1.0 / (PI * DENSITY_RADIUS * DENSITY_RADIUS)
	for s in samples:
		var p: Vector2 = s[0]
		var fi := int(s[1])
		if fi < 0 or fi >= nav.floors.size():
			continue
		var c: int = nav.cell_at(p)
		if c < 0:
			continue
		var cx: int = c % nav.width
		var cy: int = c / nav.width
		var bucket: Dictionary = fresh[fi]
		for dy in range(-reach, reach + 1):
			for dx in range(-reach, reach + 1):
				if dx * dx + dy * dy > reach * reach:
					continue
				var nx: int = cx + dx
				var ny: int = cy + dy
				if nx < 0 or ny < 0 or nx >= nav.width or ny >= nav.height:
					continue
				var m: int = ny * nav.width + nx
				bucket[m] = bucket.get(m, 0.0) + unit
	var alpha := 1.0 - exp(-maxf(dt, 0.0) / EMA_TAU)
	for fi in nav.floors.size():
		var cur: Dictionary = density[fi]
		var peak: Dictionary = density_peak[fi]
		var bucket: Dictionary = fresh[fi]
		for m in bucket:
			cur[m] = cur.get(m, 0.0) + (float(bucket[m]) - cur.get(m, 0.0)) * alpha
		for m in cur.keys():
			if not bucket.has(m):
				cur[m] = float(cur[m]) * (1.0 - alpha)
			if float(cur[m]) < 0.01:
				cur.erase(m)
				continue
			peak[m] = maxf(peak.get(m, 0.0), float(cur[m]))


func clear_density() -> void:
	density = []
	density_peak = []


func candidate_windows() -> Array:
	if loader != null and loader.has_method("get_wall_segments"):
		var ws := wall_windows()
		if not ws.is_empty():
			return ws
	return grid_windows()


func window_ok(c: Vector2, cells: PackedInt32Array, stair_list: Array, hazard: Dictionary) -> bool:
	var g = ground_floor()
	for e in g.all_exits:
		if c.distance_to(e) < EXIT_GAP:
			return false
	for s in stair_list:
		if s.inside(c, STAIR_AVOID) or c.distance_to(s.foot_point) < STAIR_AVOID or c.distance_to(s.top_point) < STAIR_AVOID:
			return false
	for idx in cells:
		if hazard.has(idx) or g.exit[idx] == 1:
			return false
	return true


func cell_flag(arr: PackedByteArray, p: Vector2) -> bool:
	var idx: int = nav.cell_at(p)
	return idx >= 0 and arr[idx] == 1


func wall_windows() -> Array:
	var g = ground_floor()
	var walk: PackedByteArray = walk_cache[g.index]
	var outside: PackedByteArray = nav.exterior_mask(g)
	var stair_list := []
	for s in nav.stairs:
		if s.lo == g.index or s.hi == g.index:
			stair_list.append(s)
	var hazard: Dictionary = {}
	for c in hazard_cells.get(g.index, []):
		hazard[int(c)] = true
	var half_w := EXIT_WIDTH * 0.5
	var expected: float = (EXIT_WIDTH * WINDOW_DEPTH) / (nav.CELL * nav.CELL)
	var segs: Array = loader.get_wall_segments(g.index)
	segs.sort_custom(func(a, b): return int(a.id) < int(b.id))
	var windows := []
	for seg in segs:
		if seg.is_interior or seg.breached:
			continue
		var a: Vector2 = seg.p0
		var b: Vector2 = seg.p1
		var length := a.distance_to(b)
		if length < EXIT_WIDTH + 0.2:
			continue
		var u := (b - a) / length
		var n := u.orthogonal()
		var half_t := maxf(float(seg.thickness) * 0.5, 0.05)
		var t := half_w + 0.1
		while t <= length - half_w - 0.1 + 0.001:
			var q := a + u * t
			t += WINDOW_STEP
			var probe := half_t + 0.3
			var out_dir := Vector2.ZERO
			if cell_flag(outside, q + n * probe) and cell_flag(walk, q - n * probe):
				out_dir = n
			elif cell_flag(outside, q - n * probe) and cell_flag(walk, q + n * probe):
				out_dir = -n
			if out_dir == Vector2.ZERO:
				continue
			var beyond := q + out_dir * (half_t + 0.35)
			if not (cell_flag(outside, beyond + u * (half_w - 0.15)) and cell_flag(outside, beyond - u * (half_w - 0.15))):
				continue
			var inner := PackedVector2Array([q + u * half_w - out_dir * half_t, q - u * half_w - out_dir * half_t,
				q - u * half_w - out_dir * (half_t + WINDOW_DEPTH), q + u * half_w - out_dir * (half_t + WINDOW_DEPTH)])
			var cells := PackedInt32Array()
			for idx in nav.cells_in_polygon(inner):
				if walk[idx] == 1:
					cells.append(idx)
			if cells.size() < expected * 0.5:
				continue
			cells.sort()
			var c := q - out_dir * (half_t + WINDOW_DEPTH * 0.5)
			if not window_ok(c, cells, stair_list, hazard):
				continue
			var wall_poly := PackedVector2Array([q + u * half_w + out_dir * half_t, q - u * half_w + out_dir * half_t,
				q - u * half_w - out_dir * half_t, q + u * half_w - out_dir * half_t])
			windows.append({"cells": cells, "wall": nav.cells_in_polygon(wall_poly), "center": c, "wall_center": q, "dir": out_dir,
				"depth": half_t * 2.0, "wall_id": int(seg.id), "width": EXIT_WIDTH})
	return windows


func grid_windows() -> Array:
	var g = ground_floor()
	var n := cell_count()
	var w: int = nav.width
	var h: int = nav.height
	var walk: PackedByteArray = walk_cache[g.index]
	var outside: PackedByteArray = nav.exterior_mask(g)
	var depth_max := int(ceil(WALL_DEPTH / nav.CELL))
	var dirs := [Vector2i(0, -1), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(1, 0)]
	var near_exit := []
	for e in g.all_exits:
		near_exit.append(e)
	var stair_points := []
	for s in nav.stairs:
		if s.lo == g.index or s.hi == g.index:
			stair_points.append(s)
	var hazard: Dictionary = {}
	for c in hazard_cells.get(g.index, []):
		hazard[int(c)] = true
	var lines := {}
	var exit_arr: PackedByteArray = g.exit
	var comp: PackedInt32Array = g.component
	for idx in n:
		if walk[idx] != 1 or exit_arr[idx] == 1:
			continue
		if comp.size() == n:
			var cc: int = comp[idx]
			if cc < 0 or g.component_sizes[cc] < MIN_ROOM:
				continue
		var x := idx % w
		var y := idx / w
		for di in 4:
			var d: Vector2i = dirs[di]
			var hit := -1
			var wall := PackedInt32Array()
			for k in range(1, depth_max + 2):
				var nx := x + d.x * k
				var ny := y + d.y * k
				if nx < 0 or ny < 0 or nx >= w or ny >= h:
					break
				var m := ny * w + nx
				if outside[m] == 1:
					hit = k
					break
				if walk[m] == 1:
					break
				wall.append(m)
			if hit < 2 or wall.is_empty():
				continue
			var line_key := di * 100000 + (y if d.x == 0 else x)
			if not lines.has(line_key):
				lines[line_key] = []
			lines[line_key].append([x if d.x == 0 else y, idx, wall])
	var win_len := int(ceil(EXIT_WIDTH / nav.CELL - 0.001))
	var windows := []
	var line_keys := lines.keys()
	line_keys.sort()
	for lk in line_keys:
		var di: int = lk / 100000
		var entries: Array = lines[lk]
		entries.sort_custom(func(a, b): return a[0] < b[0])
		var runs := []
		var run := []
		for e in entries:
			if not run.is_empty() and int(e[0]) != int(run[-1][0]) + 1:
				runs.append(run)
				run = []
			run.append(e)
		if not run.is_empty():
			runs.append(run)
		for r in runs:
			if r.size() < win_len:
				continue
			var start := 0
			while start + win_len <= r.size():
				var cells := PackedInt32Array()
				var wall_cells := PackedInt32Array()
				var depth := 0
				var c := Vector2.ZERO
				for k in win_len:
					var e: Array = r[start + k]
					cells.append(int(e[1]))
					var wl: PackedInt32Array = e[2]
					wall_cells.append_array(wl)
					depth = maxi(depth, wl.size())
					c += nav.center(int(e[1]))
				c /= win_len
				start += WINDOW_STRIDE
				var ok := true
				for e in near_exit:
					if c.distance_to(e) < EXIT_GAP:
						ok = false
						break
				if not ok:
					continue
				for s in stair_points:
					if s.inside(c, STAIR_AVOID) or c.distance_to(s.foot_point) < STAIR_AVOID or c.distance_to(s.top_point) < STAIR_AVOID:
						ok = false
						break
				if not ok:
					continue
				for idx in cells:
					if hazard.has(idx):
						ok = false
						break
				if not ok:
					continue
				windows.append({"cells": cells, "wall": wall_cells, "center": c, "wall_center": c + Vector2(dirs[di]) * (depth * nav.CELL * 0.5 + nav.CELL),
					"dir": Vector2(dirs[di]), "depth": depth * nav.CELL, "wall_id": -1, "width": cells.size() * nav.CELL})
	return windows


func make_candidate(win: Dictionary, id: int) -> ExitCandidate:
	var g = ground_floor()
	var cand := ExitCandidate.new()
	cand.id = id
	cand.floor_index = g.index
	cand.window = win.cells
	cand.wall_cells = win.wall
	cand.center = win.center
	cand.wall_depth = win.depth
	var d: Vector2 = win.dir
	cand.normal = Vector3(d.x, 0.0, d.y)
	cand.wall_center = win.wall_center
	cand.wall_id = int(win.wall_id)
	cand.world_pos = Vector3(cand.center.x, g.y, cand.center.y)
	cand.width_m = float(win.width)
	for idx in win.cells:
		cand.cells.append(Vector2i(idx % nav.width, idx / nav.width))
	var grown: PackedInt32Array = nav.grow_exit(g, win.cells)
	grown.sort()
	cand.exit_cells = grown
	return cand


func run_exit_optimizer(k := 3) -> Array:
	var started := Time.get_ticks_msec()
	candidates = []
	if not ready_for_analysis():
		results_ready.emit(&"exits", [])
		return []
	sync_props()
	ensure_cache()
	var g = ground_floor()
	var new_owner: int = g.all_exits.size()
	var windows := candidate_windows()
	var d0: PackedFloat32Array = base_field.dist[g.index]
	for win in windows:
		var s := 0.0
		for idx in win.cells:
			s += d0[idx] if d0[idx] < INF else UNREACH_BONUS
		win["key"] = s / maxf(win.cells.size(), 1.0)
	windows.sort_custom(func(a, b):
		if not is_equal_approx(float(a.key), float(b.key)):
			return float(a.key) > float(b.key)
		return int(a.cells[0]) < int(b.cells[0]))
	var picked := []
	for win in windows:
		var ok := true
		for p in picked:
			if (p.center as Vector2).distance_to(win.center) < PREFILTER_GAP:
				ok = false
				break
		if ok:
			picked.append(win)
		if picked.size() >= PREFILTER_KEEP:
			break
	var pre := []
	var w := occupant_weight()
	for i in picked.size():
		var cand := make_candidate(picked[i], i + 1)
		var field := solve_delta([{"cells": cand.exit_cells, "owner": new_owner}], true)
		var d1: PackedFloat32Array = field.dist[g.index]
		var gain := 0.0
		for idx in occ[g.index]:
			var a: float = d0[idx]
			var b: float = d1[idx]
			if a == INF and b < INF:
				gain += UNREACH_BONUS * w
			elif b < a:
				gain += (a - b) * w
		for s in nav.stairs:
			if s.dst() != g.index or s.dst_cell() < 0:
				continue
			var a2: float = d0[s.dst_cell()]
			var b2: float = d1[s.dst_cell()]
			if b2 < a2 and a2 < INF:
				gain += (a2 - b2) * float(stair_flows.get(s.index, 0.0))
			elif a2 == INF and b2 < INF:
				gain += UNREACH_BONUS * float(stair_flows.get(s.index, 0.0))
		cand.gain = gain
		pre.append(cand)
	pre.sort_custom(func(a, b):
		if not is_equal_approx(a.gain, b.gain):
			return a.gain > b.gain
		return a.id < b.id)
	var exact := []
	for cand in pre:
		if cand.gain <= 0.0:
			continue
		var ok := true
		for e in exact:
			if e.center.distance_to(cand.center) < PIN_GAP:
				ok = false
				break
		if ok:
			exact.append(cand)
		if exact.size() >= EXACT_KEEP:
			break
	for cand in exact:
		evaluate_candidate(cand, new_owner)
	exact.sort_custom(func(a, b):
		if not is_equal_approx(a.score, b.score):
			return a.score > b.score
		if a.center.x != b.center.x:
			return a.center.x < b.center.x
		return a.center.y < b.center.y)
	var out := []
	for cand in exact:
		if cand.score <= 0.0 and cand.deltas.get("mean_pct", 0.0) <= 0.0:
			continue
		var ok := true
		for e in out:
			if e.center.distance_to(cand.center) < PIN_GAP:
				ok = false
				break
		if ok:
			out.append(cand)
		if out.size() >= k:
			break
	for i in out.size():
		out[i].rank = i + 1
		var dl: Dictionary = out[i].deltas
		out[i].label = "#%d  -%.1f%% mean | -%.1f%% P95 | -%.1f%% T-clear" % [i + 1, dl.mean_pct, dl.p95_pct, dl.clear_pct]
	candidates = out
	last_run_ms["exits"] = Time.get_ticks_msec() - started
	last_status = "Exit optimizer: %d windows, %d scored, top %d in %d ms" % [windows.size(), exact.size(), out.size(), last_run_ms["exits"]]
	render_pins()
	var items := []
	for c in out:
		items.append(c.to_dict())
	results_ready.emit(&"exits", items)
	return out


func evaluate_candidate(cand: ExitCandidate, new_owner: int) -> void:
	var field := solve_delta([{"cells": cand.exit_cells, "owner": new_owner}], false)
	var m := measure(field, {new_owner: cand.width_m})
	cand.predicted = m.to_dict()
	cand.deltas = deltas_of(base_metrics, m)
	var dl := cand.deltas
	cand.score = 0.35 * dl.mean_pct + 0.30 * dl.p95_pct + 0.35 * dl.clear_pct + 2.0 * dl.unreach_fixed_pct


func full_field_with(cand: ExitCandidate) -> Dictionary:
	ensure_cache()
	return solve_full([{"cells": cand.exit_cells, "owner": ground_floor().all_exits.size()}])


func delta_field_with(cand: ExitCandidate) -> Dictionary:
	ensure_cache()
	return solve_delta([{"cells": cand.exit_cells, "owner": ground_floor().all_exits.size()}], false)


func candidate_by_rank(rank: int) -> ExitCandidate:
	for c in candidates:
		if c.rank == rank:
			return c
	return null


func edge_rect(cells: PackedInt32Array) -> Rect2:
	var r := Rect2()
	var first := true
	for idx in cells:
		var p: Vector2 = nav.center(idx)
		if first:
			r = Rect2(p, Vector2.ZERO)
			first = false
		else:
			r = r.expand(p)
	return r.grow(nav.CELL * 0.6)


func apply_candidate(rank: int) -> Dictionary:
	var cand := candidate_by_rank(rank)
	if cand == null:
		return {"ok": false, "reason": "No candidate #%d (run the optimizer first)" % rank}
	if baseline_a == null:
		freeze_baseline()
	var spec := {"kind": "open_exit", "floor": cand.floor_index, "exit_cells": cand.exit_cells, "wall_cells": cand.wall_cells,
		"center": cand.center, "portal": cand.wall_center, "normal": Vector2(cand.normal.x, cand.normal.z), "width": cand.width_m, "wall_id": cand.wall_id,
		"label": "Candidate #%d exit" % rank, "rank": rank, "predicted": cand.predicted.duplicate()}
	var res := apply_spec(spec)
	if res.get("ok", false):
		var m: MetricsSnapshot = current_metrics
		res["predicted_mean_s"] = float(cand.predicted.get("mean_s", 0.0))
		res["actual_mean_s"] = m.mean_s
		res["message"] = "Opened candidate exit #%d: mean egress %.1f s -> %.1f s (%.1f%%)" % [rank, base_or_a().mean_s, m.mean_s, pct(base_or_a().mean_s, m.mean_s)]
	return res


func base_or_a() -> MetricsSnapshot:
	return baseline_a if baseline_a != null else base_metrics


func apply_spec(spec: Dictionary) -> Dictionary:
	if not ready_for_analysis():
		return {"ok": false, "reason": "No nav grid"}
	var kind := StringName(str(spec.get("kind", "")))
	var edit := GridEdit.new()
	edit.kind = kind
	edit.spec = spec.duplicate(true)
	edit.label = str(spec.get("label", String(kind)))
	edit.floor_index = int(spec.get("floor", nav.ground))
	var ok := false
	match kind:
		&"open_exit":
			ok = do_open_exit(edit, spec)
		&"widen":
			ok = do_carve(edit, spec)
		&"breach":
			ok = do_breach(edit, spec)
		&"sign":
			ok = do_sign(edit, spec)
		&"remove_prop":
			ok = do_remove_prop(edit, spec)
	if not ok:
		return {"ok": false, "reason": str(edit.result.get("reason", "Edit could not be applied"))}
	edits.append(edit)
	invalidate()
	ensure_cache()
	current_metrics = base_metrics
	edit.result["after"] = current_metrics.to_dict()
	if host != null and host.has_method("optimizer_after_edit"):
		host.optimizer_after_edit(edit, false)
	grid_edited.emit(edit, false)
	return {"ok": true, "edit": edit, "kind": String(kind), "label": edit.label, "metrics": current_metrics.to_dict()}


func do_open_exit(edit: GridEdit, spec: Dictionary) -> bool:
	var g = ground_floor()
	var cells: PackedInt32Array = PackedInt32Array(spec.get("exit_cells", PackedInt32Array()))
	if cells.is_empty():
		edit.result["reason"] = "Empty exit"
		return false
	edit.saved = {"all_exits": g.all_exits.duplicate(), "all_exit_cells": g.all_exit_cells.duplicate(), "blocked": g.blocked_indices.duplicate()}
	edit.cell_ids = cells
	for idx in cells:
		edit.cells.append(Vector2i(idx % nav.width, idx / nav.width))
	var prev := PackedByteArray()
	for idx in cells:
		prev.append(g.exit[idx])
	edit.prev_bytes = prev
	var center: Vector2 = spec.get("center", nav.center(cells[0]))
	var new_id: int = g.all_exits.size()
	g.all_exits.append(center)
	g.all_exit_cells.append(cells)
	edit.added_exit_ids.append(new_id)
	nav.apply_blocked_indices(g.blocked_indices.duplicate())
	var wall_cells: PackedInt32Array = PackedInt32Array(spec.get("wall_cells", PackedInt32Array()))
	var opening := edge_rect(wall_cells if not wall_cells.is_empty() else cells)
	hide_walls_in(edit, g.index, opening, float(spec.get("width", EXIT_WIDTH)))
	var normal: Vector2 = spec.get("normal", Vector2.ZERO)
	var portal := make_portal(spec.get("portal", center), g.y, normal, float(spec.get("width", EXIT_WIDTH)), str(spec.get("label", "NEW EXIT")))
	overlay.add_child(portal)
	edit.spawned_nodes.append(portal)
	return true


func hide_walls_in(edit: GridEdit, floor_index: int, opening: Rect2, width_m: float) -> void:
	var reg = visual_loader
	if reg == null or not reg.has_method("get_wall_segments"):
		return
	var ids: Array = []
	if reg.has_method("find_wall_segments_in_rect"):
		ids = reg.find_wall_segments_in_rect(floor_index, opening, false)
	for id in ids:
		var seg: Dictionary = reg.get_wall_segment(int(id))
		if seg.is_empty():
			continue
		var length: float = (seg.p0 as Vector2).distance_to(seg.p1)
		if length > maxf(2.5, width_m * 2.2) or reg.is_wall_breached(int(id)):
			continue
		for node in reg.wall_nodes.get(int(id), []):
			if is_instance_valid(node) and node.visible:
				reg.set_wall_node_active(node, false)
				edit.hidden_nodes.append(node)
		for shape in reg.wall_colliders.get(int(id), []):
			if is_instance_valid(shape) and not shape.disabled:
				shape.disabled = true
				edit.disabled_colliders.append(shape)


func carve_targets(f, idx_list: PackedInt32Array) -> PackedInt32Array:
	var out := PackedInt32Array()
	for idx in idx_list:
		if idx >= 0 and idx < cell_count() and f.in_floor[idx] == 1 and f.raw[idx] == 1:
			out.append(idx)
	return out


func write_raw(f, cells: PackedInt32Array, values: PackedByteArray) -> void:
	var raw: PackedByteArray = f.raw
	for i in cells.size():
		raw[cells[i]] = values[i]
	f.raw = raw
	for store in [nav.base_raw, nav.wall_raw]:
		if store.has(f.index):
			var arr: PackedByteArray = store[f.index]
			for i in cells.size():
				arr[cells[i]] = values[i]
			store[f.index] = arr
	if nav.base_raw.has(f.index):
		nav.base_free[f.index] = nav.clearance_of(nav.base_raw[f.index], f.in_floor)
		nav.apply_object_cells(f, nav.object_cells.get(f.index, PackedInt32Array()))
	else:
		f.free = nav.clearance_of(f.raw, f.in_floor)
	nav.label_components(f)
	nav.refresh_distances([f.index])
	if f.index == nav.ground and f.nominal_distance.size() == cell_count():
		nav.solve_nominal_ground()


func do_carve(edit: GridEdit, spec: Dictionary) -> bool:
	var fi := int(spec.get("floor", nav.ground))
	if fi < 0 or fi >= nav.floors.size():
		return false
	var f = nav.floors[fi]
	var cells := carve_targets(f, PackedInt32Array(spec.get("carve_cells", PackedInt32Array())))
	if cells.is_empty():
		edit.result["reason"] = "Nothing to carve"
		return false
	edit.floor_index = fi
	edit.cell_ids = cells
	var prev := PackedByteArray()
	var zeros := PackedByteArray()
	for idx in cells:
		prev.append(f.raw[idx])
		zeros.append(0)
		edit.cells.append(Vector2i(idx % nav.width, idx / nav.width))
	edit.prev_bytes = prev
	write_raw(f, cells, zeros)
	var marker := make_carve_marker(cells, f.y)
	if marker != null:
		overlay.add_child(marker)
		edit.spawned_nodes.append(marker)
	return true


func do_breach(edit: GridEdit, spec: Dictionary) -> bool:
	var id := int(spec.get("wall_id", -1))
	if loader == null or id < 0:
		edit.result["reason"] = "No wall to breach"
		return false
	if loader.is_wall_breached(id):
		edit.result["reason"] = "Wall %d is already breached" % id
		return false
	if not loader.breach_wall_segment(id):
		edit.result["reason"] = "Wall %d cannot be breached" % id
		return false
	if visual_loader != null and visual_loader != loader and not visual_loader.is_wall_breached(id):
		visual_loader.breach_wall_segment(id)
		edit.saved["visual"] = true
	nav.set_breached_walls(loader.breached_wall_ids())
	edit.saved["wall_id"] = id
	return true


func do_sign(edit: GridEdit, spec: Dictionary) -> bool:
	var pos: Vector3 = spec.get("pos", Vector3.ZERO)
	var rot := float(spec.get("rot", 0.0))
	var node := make_sign_node(pos, rot)
	overlay.add_child(node)
	edit.spawned_nodes.append(node)
	if host != null and host.has_method("optimizer_add_sign"):
		edit.saved["prop_id"] = str(host.optimizer_add_sign(pos, rot))
	else:
		var id := "opt_sign_%d" % edits.size()
		props.append({"id": id, "kind": "exit_sign", "pos": pos, "size": Vector3(0.48, 0.24, 0.06), "rot": rot})
		edit.saved["prop_id"] = id
	return true


func prop_index(id: String) -> int:
	for i in props.size():
		if str(props[i].get("id", "")) == id:
			return i
	return -1


func do_remove_prop(edit: GridEdit, spec: Dictionary) -> bool:
	var id := str(spec.get("prop_id", ""))
	if host != null and host.has_method("optimizer_remove_prop"):
		var saved: Dictionary = host.optimizer_remove_prop(id)
		if saved.is_empty():
			edit.result["reason"] = "Prop %s not found" % id
			return false
		edit.saved = {"prop": saved}
		sync_props()
		return true
	var i := prop_index(id)
	if i < 0:
		edit.result["reason"] = "Prop %s not found" % id
		return false
	edit.saved = {"prop": props[i].duplicate(true), "index": i}
	props.remove_at(i)
	nav.set_objects(props)
	return true


func undo() -> bool:
	if edits.is_empty():
		return false
	var edit: GridEdit = edits.pop_back()
	match edit.kind:
		&"open_exit":
			var g = ground_floor()
			g.all_exits = edit.saved.all_exits.duplicate()
			g.all_exit_cells = edit.saved.all_exit_cells.duplicate()
			nav.apply_blocked_indices(edit.saved.blocked.duplicate())
		&"widen":
			write_raw(nav.floors[edit.floor_index], edit.cell_ids, edit.prev_bytes)
		&"breach":
			var id := int(edit.saved.get("wall_id", -1))
			loader.restore_wall_segment(id)
			if edit.saved.get("visual", false) and visual_loader != null:
				visual_loader.restore_wall_segment(id)
			nav.set_breached_walls(loader.breached_wall_ids())
		&"sign":
			var sid := str(edit.saved.get("prop_id", ""))
			if host != null and host.has_method("optimizer_remove_prop"):
				host.optimizer_remove_prop(sid)
			else:
				var i := prop_index(sid)
				if i >= 0:
					props.remove_at(i)
		&"remove_prop":
			if host != null and host.has_method("optimizer_restore_prop"):
				host.optimizer_restore_prop(edit.saved.prop)
				sync_props()
			else:
				props.insert(clampi(int(edit.saved.get("index", props.size())), 0, props.size()), edit.saved.prop)
				nav.set_objects(props)
	for node in edit.hidden_nodes:
		if is_instance_valid(node):
			if visual_loader != null and visual_loader.has_method("set_wall_node_active"):
				visual_loader.set_wall_node_active(node, true)
			else:
				node.visible = true
	for shape in edit.disabled_colliders:
		if is_instance_valid(shape):
			shape.disabled = false
	for node in edit.spawned_nodes:
		if is_instance_valid(node):
			if node.get_parent() != null:
				node.get_parent().remove_child(node)
			node.free()
	edit.spawned_nodes.clear()
	invalidate()
	ensure_cache()
	current_metrics = base_metrics
	if host != null and host.has_method("optimizer_after_edit"):
		host.optimizer_after_edit(edit, true)
	grid_edited.emit(edit, true)
	return true


func revert_all() -> int:
	var n := 0
	while undo():
		n += 1
	return n


func edit_count() -> int:
	return edits.size()


func build_edt(fi: int) -> PackedFloat32Array:
	var w: int = nav.width
	var h: int = nav.height
	var n := w * h
	var walk: PackedByteArray = walk_cache[fi]
	var d := PackedFloat32Array()
	d.resize(n)
	for idx in n:
		d[idx] = 1000000.0 if walk[idx] == 1 else 0.0
	for y in h:
		for x in w:
			var idx := y * w + x
			if d[idx] == 0.0:
				continue
			var best := d[idx]
			if x > 0:
				best = minf(best, d[idx - 1] + 1.0)
			if y > 0:
				best = minf(best, d[idx - w] + 1.0)
				if x > 0:
					best = minf(best, d[idx - w - 1] + SQRT2)
				if x < w - 1:
					best = minf(best, d[idx - w + 1] + SQRT2)
			else:
				best = minf(best, 1.0)
			if x == 0:
				best = minf(best, 1.0)
			d[idx] = best
	for y in range(h - 1, -1, -1):
		for x in range(w - 1, -1, -1):
			var idx := y * w + x
			if d[idx] == 0.0:
				continue
			var best := d[idx]
			if x < w - 1:
				best = minf(best, d[idx + 1] + 1.0)
			else:
				best = minf(best, 1.0)
			if y < h - 1:
				best = minf(best, d[idx + w] + 1.0)
				if x < w - 1:
					best = minf(best, d[idx + w + 1] + SQRT2)
				if x > 0:
					best = minf(best, d[idx + w - 1] + SQRT2)
			else:
				best = minf(best, 1.0)
			d[idx] = best
	for idx in n:
		d[idx] = maxf(d[idx] - 0.5, 0.0) * nav.CELL
	return d


func edt(fi: int) -> PackedFloat32Array:
	if edt_key != cache_key or edt_cache.size() != nav.floors.size():
		edt_cache = []
		for f in nav.floors:
			edt_cache.append(PackedFloat32Array())
		edt_key = cache_key
	if (edt_cache[fi] as PackedFloat32Array).is_empty():
		edt_cache[fi] = build_edt(fi)
	return edt_cache[fi]


func local_width(fi: int, idx: int) -> float:
	var e := edt(fi)
	var w: int = nav.width
	var x := idx % w
	var y := idx / w
	var best := 0.0
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			var nx := x + dx
			var ny := y + dy
			if nx < 0 or ny < 0 or nx >= w or ny >= nav.height:
				continue
			best = maxf(best, e[ny * w + nx])
	return maxf(2.0 * best + nav.CELL, nav.CELL)


func stair_near(fi: int, p: Vector2, reach: float) -> bool:
	for s in nav.stairs:
		if s.lo == fi and (s.foot_point.distance_to(p) < reach or s.inside(p, 0.2)):
			return true
		if s.hi == fi and (s.top_point.distance_to(p) < reach or s.inside(p, 0.2)):
			return true
	return false


func run_bottleneck_audit() -> Array:
	var started := Time.get_ticks_msec()
	bottlenecks = []
	if not ready_for_analysis():
		results_ready.emit(&"bottlenecks", [])
		return []
	sync_props()
	ensure_cache()
	var min_flow := occupants * MIN_FLOW_FRACTION
	var cells_by_floor := []
	var all_b := []
	for f in nav.floors:
		var fi: int = f.index
		var fl: PackedFloat32Array = flows[fi]
		var fr: PackedFloat32Array = fars[fi]
		var dist: PackedFloat32Array = base_field.dist[fi]
		var bmap := {}
		var dens: Dictionary = density_peak[fi] if fi < density_peak.size() else {}
		for idx in cell_count():
			var q: float = fl[idx]
			if q < min_flow or dist[idx] == INF:
				continue
			var width := local_width(fi, idx)
			var spread := maxf((fr[idx] - dist[idx]) / WALK_SPEED, MIN_SPREAD)
			var demand := q / spread
			var cap := width * DOOR_FLOW
			var u := demand / maxf(cap, 0.05)
			var rho := demand / maxf(width * WALK_SPEED, 0.05)
			rho = maxf(rho, float(dens.get(idx, 0.0)))
			var stall := clampf(rho / RHO_STOP, 0.0, 1.0)
			var b := 0.40 * clampf(rho / RHO_JAM, 0.0, 1.0) + 0.30 * stall + 0.30 * clampf(u / 1.5, 0.0, 1.0)
			bmap[idx] = [b, width, q, rho]
			all_b.append(b)
		cells_by_floor.append(bmap)
	all_b.sort()
	var tau := B_AMBER
	var amber_cells := 0
	for b in all_b:
		if b >= B_AMBER:
			amber_cells += 1
	if amber_cells < 6 and not all_b.is_empty():
		tau = maxf(B_WATCH, all_b[clampi(int(all_b.size() * 0.97), 0, all_b.size() - 1)])
	var clusters := []
	for f in nav.floors:
		var fi: int = f.index
		var bmap: Dictionary = cells_by_floor[fi]
		var seen := {}
		var keys := bmap.keys()
		keys.sort()
		for idx in keys:
			if seen.has(idx) or float(bmap[idx][0]) < tau:
				continue
			var stack := [idx]
			seen[idx] = true
			var members := PackedInt32Array()
			while not stack.is_empty():
				var c: int = stack.pop_back()
				members.append(c)
				var x: int = c % nav.width
				var y: int = c / nav.width
				for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
					var nx: int = x + d.x
					var ny: int = y + d.y
					if nx < 0 or ny < 0 or nx >= nav.width or ny >= nav.height:
						continue
					var m: int = ny * nav.width + nx
					if seen.has(m) or not bmap.has(m) or float(bmap[m][0]) < tau:
						continue
					seen[m] = true
					stack.append(m)
			if members.size() >= 2:
				clusters.append(make_bottleneck(f, members, bmap))
	clusters.sort_custom(func(a, b):
		var ka: float = a.b_index * (1.0 + a.wait_s)
		var kb: float = b.b_index * (1.0 + b.wait_s)
		if not is_equal_approx(ka, kb):
			return ka > kb
		return a.cell_ids[0] < b.cell_ids[0])
	var out := []
	for c in clusters:
		var ok := true
		for o in out:
			if o.floor_index == c.floor_index and Vector2(o.world_pos.x, o.world_pos.z).distance_to(Vector2(c.world_pos.x, c.world_pos.z)) < 1.5:
				ok = false
				break
		if ok:
			out.append(c)
		if out.size() >= MAX_BOTTLENECKS:
			break
	for i in out.size():
		out[i].id = i + 1
		out[i].rank = i + 1
		choose_fix(out[i])
	add_sign_recommendation(out)
	bottlenecks = out
	last_run_ms["bottlenecks"] = Time.get_ticks_msec() - started
	last_status = "Bottleneck audit: %d choke points (threshold B=%.2f) in %d ms" % [out.size(), tau, last_run_ms["bottlenecks"]]
	render_rings()
	var items := []
	for b in out:
		items.append(b.to_dict())
	results_ready.emit(&"bottlenecks", items)
	return out


func make_bottleneck(f, members: PackedInt32Array, bmap: Dictionary) -> Bottleneck:
	var bn := Bottleneck.new()
	bn.floor_index = f.index
	members.sort()
	bn.cell_ids = members
	var c := Vector2.ZERO
	var best_b := 0.0
	var min_w := INF
	var max_q := 0.0
	var max_rho := 0.0
	var door_votes := {}
	for idx in members:
		bn.cells.append(Vector2i(idx % nav.width, idx / nav.width))
		var row: Array = bmap[idx]
		c += nav.center(idx)
		best_b = maxf(best_b, float(row[0]))
		min_w = minf(min_w, float(row[1]))
		max_q = maxf(max_q, float(row[2]))
		max_rho = maxf(max_rho, float(row[3]))
		if f.door_of.size() == cell_count() and f.door_of[idx] >= 0:
			door_votes[f.door_of[idx]] = door_votes.get(f.door_of[idx], 0) + 1
	c /= members.size()
	bn.world_pos = Vector3(c.x, f.y, c.y)
	bn.b_index = best_b
	bn.width_m = min_w
	bn.flow = max_q
	bn.density = max_rho
	bn.wait_s = max_q / maxf(min_w * DOOR_FLOW, 0.05)
	if not door_votes.is_empty():
		bn.kind = BnKind.DOORWAY
		var best_door := -1
		var votes := -1
		for d in door_votes:
			if int(door_votes[d]) > votes:
				votes = int(door_votes[d])
				best_door = int(d)
		bn.fix_args["door"] = best_door
	elif stair_near(f.index, c, 2.0 * nav.CELL + 1.0):
		bn.kind = BnKind.STAIR_LANDING
	else:
		bn.kind = BnKind.CORRIDOR
	return bn


func door_widen_cells(f, door_id: int) -> PackedInt32Array:
	if door_id < 0 or door_id >= f.doors.size():
		return PackedInt32Array()
	var door: Dictionary = f.doors[door_id]
	var poly: PackedVector2Array = door.poly
	var normal: Vector2 = door.normal
	var along := normal.orthogonal()
	var half_depth := 0.0
	var half_len := 0.0
	for p in poly:
		half_depth = maxf(half_depth, absf((p - door.center).dot(normal)))
		half_len = maxf(half_len, absf((p - door.center).dot(along)))
	half_len = maxf(half_len, WIDEN_TARGET * 0.5)
	half_depth += 0.12
	var rect := PackedVector2Array([door.center + along * half_len + normal * half_depth, door.center - along * half_len + normal * half_depth,
		door.center - along * half_len - normal * half_depth, door.center + along * half_len - normal * half_depth])
	return carve_targets(f, nav.cells_in_polygon(rect))


func breach_option(bn: Bottleneck) -> Dictionary:
	if loader == null or not loader.has_method("get_wall_segments"):
		return {}
	var f = nav.floors[bn.floor_index]
	var dist: PackedFloat32Array = base_field.dist[bn.floor_index]
	var c := Vector2(bn.world_pos.x, bn.world_pos.z)
	var best := {}
	for seg in loader.get_wall_segments(bn.floor_index):
		if not seg.is_interior or float(seg.thickness) > BREACH_MAX_THICK or seg.breached:
			continue
		var a: Vector2 = seg.p0
		var b: Vector2 = seg.p1
		var q := Geometry2D.get_closest_point_to_segment(c, a, b)
		if q.distance_to(c) > BREACH_REACH or a.distance_to(b) < 0.6:
			continue
		var n := (b - a).normalized().orthogonal()
		var off := float(seg.thickness) * 0.5 + 0.45
		var da := field_distance_at(dist, q + n * off)
		var db := field_distance_at(dist, q - n * off)
		if da == INF or db == INF:
			continue
		var gain := absf(da - db) - (off * 2.0)
		if gain >= BREACH_MIN_GAIN and (best.is_empty() or gain > float(best.gain)):
			best = {"wall_id": int(seg.id), "gain": gain, "at": q}
	return best


func props_near(fi: int, p: Vector2, reach: float) -> Array:
	var out := []
	for o in props:
		if str(o.get("kind", "box")) == "exit_sign":
			continue
		var pos: Vector3 = o.pos
		var size: Vector3 = o.size
		if not fi in nav.object_floors(pos, size):
			continue
		var poly: PackedVector2Array = nav.object_polygon(pos, size, float(o.get("rot", 0.0)))
		var d := INF
		if Geometry2D.is_point_in_polygon(p, poly):
			d = 0.0
		else:
			for i in poly.size():
				d = minf(d, p.distance_to(Geometry2D.get_closest_point_to_segment(p, poly[i], poly[(i + 1) % poly.size()])))
		if d <= reach:
			out.append([d, str(o.get("id", ""))])
	out.sort_custom(func(x, y): return x[0] < y[0])
	return out


func choose_fix(bn: Bottleneck) -> void:
	var f = nav.floors[bn.floor_index]
	var c := Vector2(bn.world_pos.x, bn.world_pos.z)
	var where := "floor %d" % (bn.floor_index + 1)
	bn.summary = "%s %.2f m wide on %s: %.0f occupants funnel through (B=%.2f, %s, queue ~%.0f s)" % [
		KIND_NAMES[bn.kind].capitalize(), bn.width_m, where, bn.flow, bn.b_index, bn.level(), bn.wait_s]
	var near := props_near(bn.floor_index, c, 0.9)
	if not near.is_empty():
		bn.fix = &"remove_prop"
		bn.fix_args["prop_id"] = near[0][1]
		bn.recommendation = "Remove / relocate the prop narrowing this %s" % KIND_NAMES[bn.kind].to_lower()
		return
	if bn.kind == BnKind.DOORWAY and bn.width_m < NARROW_DOOR:
		var cells := door_widen_cells(f, int(bn.fix_args.get("door", -1)))
		if not cells.is_empty():
			bn.fix = &"widen"
			bn.fix_cells = cells
			bn.recommendation = "Widen / clear doorway from %.2f m to %.1f m (+%.0f%% door capacity)" % [bn.width_m, WIDEN_TARGET, (WIDEN_TARGET / maxf(bn.width_m, 0.1) - 1.0) * 100.0]
			return
	var breach := breach_option(bn)
	if not breach.is_empty():
		bn.fix = &"breach"
		bn.fix_args["wall_id"] = int(breach.wall_id)
		bn.recommendation = "Add breach shortcut through partition wall %d (saves ~%.1f m detour)" % [int(breach.wall_id), float(breach.gain)]
		return
	var sign := sign_spot(bn)
	if not sign.is_empty():
		bn.fix = &"sign"
		bn.fix_args = sign
		bn.recommendation = "Place overhead exit sign here pointing to the under-used exit"
		return
	bn.fix = &""
	bn.recommendation = "Keep this %s clear; consider widening in the next design pass" % KIND_NAMES[bn.kind].to_lower().replace("_", " ")


func sign_spot(bn: Bottleneck) -> Dictionary:
	var g = ground_floor()
	var loads: Dictionary = base_metrics.per_exit_load
	var open := []
	for i in g.all_exits.size():
		if not i in g.blocked_indices:
			open.append(i)
	if open.size() < 2:
		return {}
	var hi := -1
	var lo := -1
	for i in open:
		var l := float(loads.get(i, 0.0))
		if hi < 0 or l > float(loads.get(hi, 0.0)):
			hi = i
		if lo < 0 or l < float(loads.get(lo, 0.0)):
			lo = i
	if hi == lo or float(loads.get(hi, 0.0)) < SIGN_RATIO * maxf(float(loads.get(lo, 0.0)), 0.5):
		return {}
	var c := Vector2(bn.world_pos.x, bn.world_pos.z)
	var target: Vector2 = g.all_exits[lo]
	var dir := (target - c).normalized()
	return {"pos": Vector3(c.x, nav.floors[bn.floor_index].y + 2.25, c.y), "rot": atan2(dir.x, dir.y), "toward": lo}


func add_sign_recommendation(out: Array) -> void:
	for b in out:
		if b.fix == &"sign":
			return
	if out.is_empty():
		return
	var first: Bottleneck = out[0]
	if first.fix != &"":
		return
	var s := sign_spot(first)
	if not s.is_empty():
		first.fix = &"sign"
		first.fix_args = s
		first.recommendation = "Exit loads are unbalanced: place an overhead exit sign toward exit %d" % (int(s.toward) + 1)


func bottleneck_by_id(id: int) -> Bottleneck:
	for b in bottlenecks:
		if b.id == id:
			return b
	return null


func apply_fix(bn_id: int) -> Dictionary:
	var bn := bottleneck_by_id(bn_id)
	if bn == null:
		return {"ok": false, "reason": "No bottleneck #%d" % bn_id}
	if baseline_a == null:
		freeze_baseline()
	var before: MetricsSnapshot = current_metrics if current_metrics != null else base_metrics
	var spec := {}
	match bn.fix:
		&"widen":
			spec = {"kind": "widen", "floor": bn.floor_index, "carve_cells": bn.fix_cells, "label": "Widen doorway #%d" % bn.id}
		&"breach":
			spec = {"kind": "breach", "floor": bn.floor_index, "wall_id": int(bn.fix_args.wall_id), "label": "Breach shortcut #%d" % bn.id}
		&"sign":
			spec = {"kind": "sign", "floor": bn.floor_index, "pos": bn.fix_args.pos, "rot": float(bn.fix_args.rot), "label": "Exit sign #%d" % bn.id}
		&"remove_prop":
			spec = {"kind": "remove_prop", "floor": bn.floor_index, "prop_id": str(bn.fix_args.prop_id), "label": "Remove prop #%d" % bn.id}
		_:
			return {"ok": false, "reason": "Bottleneck #%d has no automatic fix" % bn_id}
	var res := apply_spec(spec)
	if res.get("ok", false):
		var after: MetricsSnapshot = current_metrics
		res["delta_clear_pct"] = pct(before.t_clear_s, after.t_clear_s)
		res["delta_mean_pct"] = pct(before.mean_m, after.mean_m)
		res["message"] = "%s: T-clear %.1f s -> %.1f s, mean %.1f s -> %.1f s (Ctrl+Z to undo)" % [
			FIX_LABELS.get(bn.fix, "Fix"), before.t_clear_s, after.t_clear_s, before.mean_s, after.mean_s]
	return res


func footprint_cells(o: Dictionary) -> PackedInt32Array:
	var poly: PackedVector2Array = nav.object_polygon(o.pos, o.size, float(o.get("rot", 0.0)))
	var cells: PackedInt32Array = nav.cells_in_polygon(poly)
	cells.append_array(nav.cells_on_outline(poly))
	return cells


func prop_clearance(fi: int, cells: PackedInt32Array) -> float:
	var w: int = nav.width
	var h: int = nav.height
	var e := edt(fi)
	var walk: PackedByteArray = walk_cache[fi]
	var reach := int(ceil(PROP_REACH / nav.CELL))
	var near := {}
	var queue := []
	for idx in cells:
		near[idx] = 0
		queue.append(idx)
	var head := 0
	while head < queue.size():
		var c: int = queue[head]
		head += 1
		var dc: int = near[c]
		if dc >= reach:
			continue
		var x := c % w
		var y := c / w
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var nx: int = x + d.x
			var ny: int = y + d.y
			if nx < 0 or ny < 0 or nx >= w or ny >= h:
				continue
			var m: int = ny * w + nx
			if near.has(m):
				continue
			near[m] = dc + 1
			queue.append(m)
	var best := INF
	for c in near:
		if walk[c] != 1 or int(near[c]) == 0:
			continue
		var x := int(c) % w
		var y := int(c) / w
		var v: float = e[c]
		var ridge := false
		if x > 0 and x < w - 1 and v >= e[c - 1] and v >= e[c + 1]:
			ridge = true
		if y > 0 and y < h - 1 and v >= e[c - w] and v >= e[c + w]:
			ridge = true
		if not ridge:
			continue
		var to_prop: float = float(near[c]) * nav.CELL
		if to_prop > v + 2.0 * nav.CELL:
			continue
		best = minf(best, 2.0 * v + nav.CELL)
	return best


func on_flow(fi: int, cells: PackedInt32Array, threshold: float) -> bool:
	var fl: PackedFloat32Array = flows[fi]
	var w: int = nav.width
	for idx in cells:
		var x := idx % w
		var y := idx / w
		for dy in range(-4, 5):
			for dx in range(-4, 5):
				var nx := x + dx
				var ny := y + dy
				if nx < 0 or ny < 0 or nx >= w or ny >= nav.height:
					continue
				if fl[ny * w + nx] >= threshold:
					return true
	return false


func flow_quantile(q: float) -> float:
	var vals := PackedFloat32Array()
	for fl in flows:
		for v in fl:
			if v > 0.0:
				vals.append(v)
	if vals.is_empty():
		return INF
	vals.sort()
	return vals[clampi(int(vals.size() * q), 0, vals.size() - 1)]


func exit_distance(p: Vector2) -> float:
	var g = ground_floor()
	var best := INF
	for i in g.all_exits.size():
		if i in g.blocked_indices:
			continue
		best = minf(best, p.distance_to(g.all_exits[i]))
	return best


func run_safety_audit() -> Array:
	var started := Time.get_ticks_msec()
	issues = []
	if not ready_for_analysis():
		results_ready.emit(&"safety", [])
		return []
	sync_props()
	ensure_cache()
	var w0 := occupant_weight()
	var top_load := flow_quantile(0.75)
	var any_flow := occupants * 0.01
	var with_m: MetricsSnapshot = base_metrics
	var list := props.duplicate(true)
	var out := []
	for o in list:
		if str(o.get("kind", "box")) == "exit_sign":
			continue
		var pos: Vector3 = o.pos
		var size: Vector3 = o.size
		var cells := footprint_cells(o)
		for fi in nav.object_floors(pos, size):
			var issue := SafetyIssue.new()
			issue.prop_id = str(o.get("id", ""))
			issue.kind = str(o.get("kind", "box"))
			issue.floor_index = fi
			issue.world_pos = Vector3(pos.x, nav.floors[fi].y, pos.z)
			issue.size = size
			issue.clear_w_m = prop_clearance(fi, cells)
			var p2 := Vector2(pos.x, pos.z)
			issue.exit_distance = exit_distance(p2) if fi == nav.ground else INF
			var flowing := on_flow(fi, cells, any_flow)
			var heavy := on_flow(fi, cells, top_load)
			var landing := stair_near(fi, p2, LANDING_CLEAR + 1.0)
			if flowing or issue.clear_w_m < COMFORT_CLEAR:
				var without := props.duplicate(true)
				var keep := []
				for other in without:
					if str(other.get("id", "")) != issue.prop_id:
						keep.append(other)
				nav.set_objects(keep)
				build_walk_cache()
				var alt := solve_full([])
				var alt_m := measure(alt, {})
				nav.set_objects(props)
				build_walk_cache()
				issue.unreach_created = maxf(with_m.unreach_w - alt_m.unreach_w, 0.0)
				issue.mean_delta_pct = -pct(alt_m.mean_m, with_m.mean_m)
			var name_txt := issue.kind.capitalize()
			if issue.unreach_created > w0 * 0.5:
				issue.sev = Sev.CRITICAL
				issue.reason = "%s cuts off %.0f occupants from every exit" % [name_txt, issue.unreach_created]
			elif issue.exit_distance <= EXIT_NEAR and issue.clear_w_m < MIN_CLEAR:
				issue.sev = Sev.CRITICAL
				issue.reason = "%s leaves %.2f m clear %.1f m from an exit (min %.1f m)" % [name_txt, issue.clear_w_m, issue.exit_distance, MIN_CLEAR]
			elif flowing and issue.clear_w_m < MIN_CLEAR:
				issue.sev = Sev.HIGH
				issue.reason = "%s pinches an egress path to %.2f m (min %.1f m)" % [name_txt, issue.clear_w_m, MIN_CLEAR]
			elif issue.exit_distance <= EXIT_NEAR and issue.clear_w_m < COMFORT_CLEAR:
				issue.sev = Sev.HIGH
				issue.reason = "%s narrows the exit approach to %.2f m (min %.1f m)" % [name_txt, issue.clear_w_m, COMFORT_CLEAR]
			elif heavy and issue.clear_w_m <= COMFORT_CLEAR:
				issue.sev = Sev.MEDIUM
				issue.reason = "%s narrows a high-load corridor to %.2f m" % [name_txt, issue.clear_w_m]
			elif landing and issue.clear_w_m < LANDING_CLEAR:
				issue.sev = Sev.MEDIUM
				issue.reason = "%s crowds a stair landing (%.2f m clear, min %.1f m)" % [name_txt, issue.clear_w_m, LANDING_CLEAR]
			elif issue.mean_delta_pct > LOW_DELTA_PCT:
				issue.sev = Sev.LOW
				issue.reason = "%s adds %.1f%% to mean egress distance" % [name_txt, issue.mean_delta_pct]
			else:
				continue
			out.append(issue)
	out.sort_custom(func(a, b):
		if a.sev != b.sev:
			return a.sev > b.sev
		if not is_equal_approx(a.clear_w_m, b.clear_w_m):
			return a.clear_w_m < b.clear_w_m
		return a.prop_id < b.prop_id)
	issues = out
	invalidate()
	ensure_cache()
	last_run_ms["safety"] = Time.get_ticks_msec() - started
	last_status = "Layout safety audit: %d issue(s) across %d prop(s) in %d ms" % [out.size(), list.size(), last_run_ms["safety"]]
	render_issues()
	var items := []
	for i in out:
		items.append(i.to_dict())
	results_ready.emit(&"safety", items)
	return out


func remove_prop(id: String) -> Dictionary:
	if baseline_a == null:
		freeze_baseline()
	return apply_spec({"kind": "remove_prop", "prop_id": id, "label": "Remove prop %s" % id})


func focus_prop(id: String) -> Dictionary:
	for o in props:
		if str(o.get("id", "")) == id:
			var pos: Vector3 = o.pos
			if host != null and host.has_method("optimizer_focus"):
				host.optimizer_focus(pos)
			return {"ok": true, "pos": pos}
	return {"ok": false}


func focus_point(pos: Vector3) -> void:
	if host != null and host.has_method("optimizer_focus"):
		host.optimizer_focus(pos)


func get_ab_report() -> Dictionary:
	ensure_cache()
	var a: MetricsSnapshot = base_or_a()
	var b: MetricsSnapshot = current_metrics if current_metrics != null else base_metrics
	var out := {}
	for key in ["mean_s", "p95_s", "worst_room_m", "max_m", "t_clear_s", "unreach_w"]:
		var va := float(a.get(key))
		var vb := float(b.get(key))
		out[key] = [va, vb, pct(va, vb)]
	out["edits"] = [edits.size(), edits.size(), 0.0]
	return out


func insights() -> Dictionary:
	var c := []
	for x in candidates:
		c.append(x.to_dict())
	var b := []
	for x in bottlenecks:
		b.append(x.to_dict())
	var s := []
	for x in issues:
		s.append(x.to_dict())
	return {"candidates": c, "bottlenecks": b, "issues": s, "ab": get_ab_report() if ready_for_analysis() else {},
		"edits": edits.size(), "status": last_status}


func export_report(path: String, fmt := "md") -> String:
	var ab := get_ab_report()
	var lines := []
	if fmt == "csv":
		lines.append("section,rank,label,metric_a,metric_b,delta_pct,detail")
		for key in ab:
			lines.append("ab,,%s,%.3f,%.3f,%.2f," % [key, ab[key][0], ab[key][1], ab[key][2]])
		for c in candidates:
			lines.append("exit,%d,\"%s\",%.3f,%.3f,%.2f,\"p95 %.1f%% clear %.1f%%\"" % [c.rank, c.label, c.deltas.mean_s_before, c.deltas.mean_s_after, c.deltas.mean_pct, c.deltas.p95_pct, c.deltas.clear_pct])
		for b in bottlenecks:
			lines.append("bottleneck,%d,%s,%.3f,%.3f,,\"%s\"" % [b.rank, KIND_NAMES[b.kind], b.b_index, b.width_m, b.recommendation])
		for i in issues:
			lines.append("safety,,%s,%.3f,,,\"%s\"" % [SEV_NAMES[i.sev], i.clear_w_m, i.reason])
	else:
		lines.append("# Evacuation Optimization Report")
		lines.append("")
		lines.append("## A/B metrics")
		lines.append("| Metric | Baseline A | Current B | Delta |")
		lines.append("|---|---|---|---|")
		for key in ab:
			lines.append("| %s | %.2f | %.2f | %.1f%% |" % [key, ab[key][0], ab[key][1], ab[key][2]])
		lines.append("")
		lines.append("## Recommended exit locations")
		for c in candidates:
			lines.append("- **#%d** at (%.1f, %.1f): mean -%.1f%%, P95 -%.1f%%, worst room -%.1f%%, T-clear -%.1f%%" % [c.rank, c.center.x, c.center.y, c.deltas.mean_pct, c.deltas.p95_pct, c.deltas.worst_room_pct, c.deltas.clear_pct])
		lines.append("")
		lines.append("## Bottlenecks")
		for b in bottlenecks:
			lines.append("- **#%d %s** (%s): %s. Fix: %s" % [b.rank, KIND_NAMES[b.kind], b.level(), b.summary, b.recommendation])
		lines.append("")
		lines.append("## Layout safety")
		for i in issues:
			lines.append("- **%s** prop %s: %s" % [SEV_NAMES[i.sev], i.prop_id, i.reason])
	var text := "\n".join(lines) + "\n"
	var dir := path.get_base_dir()
	if dir != "" and not DirAccess.dir_exists_absolute(dir):
		DirAccess.make_dir_recursive_absolute(dir)
	var fh := FileAccess.open(path, FileAccess.WRITE)
	if fh == null:
		return ""
	fh.store_string(text)
	fh.close()
	return path


func request_async(kind: StringName) -> int:
	generation += 1
	async_pending[kind] = generation
	return generation


func accept_async(kind: StringName, gen: int) -> bool:
	return int(async_pending.get(kind, -1)) == gen and gen == generation


func drop(node) -> void:
	if node != null and is_instance_valid(node):
		if node.get_parent() != null:
			node.get_parent().remove_child(node)
		node.free()


func clear_pins() -> void:
	for arr in [pin_nodes, ring_nodes, issue_nodes]:
		for node in arr:
			drop(node)
		arr.clear()


func clear_results() -> void:
	clear_pins()
	candidates = []
	bottlenecks = []
	issues = []
	results_ready.emit(&"cleared", [])


func glow_material(color: Color, energy := 2.0, alpha := 1.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(color.r, color.g, color.b, alpha)
	m.emission_enabled = true
	m.emission = color
	m.emission_energy_multiplier = energy
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	if alpha < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return m


func mesh_node(mesh: Mesh, mat: Material, at: Vector3) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = at
	mi.layers = OVERLAY_LAYER | 1
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


func tag_label(text: String, color: Color, at: Vector3, font := 30) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.modulate = color
	l.outline_modulate = Color(0.02, 0.04, 0.09, 0.95)
	l.outline_size = 10
	l.font_size = font
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.fixed_size = true
	l.pixel_size = 0.0011
	l.position = at
	l.layers = OVERLAY_LAYER | 1
	return l


func render_pins() -> void:
	for node in pin_nodes:
		drop(node)
	pin_nodes.clear()
	for c in candidates:
		var color: Color = PIN_COLORS[(c.rank - 1) % PIN_COLORS.size()]
		var pin := Node3D.new()
		pin.name = "ExitPin%d" % c.rank
		pin.set_meta("rank", c.rank)
		pin.set_meta("kind", "exit_pin")
		var out_dir := Vector3(c.normal.x, 0.0, c.normal.z)
		pin.position = Vector3(c.wall_center.x, c.world_pos.y, c.wall_center.y) + out_dir * (c.wall_depth * 0.5 + 0.15)
		var cap := CapsuleMesh.new()
		cap.radius = 0.16
		cap.height = 0.9
		pin.add_child(mesh_node(cap, glow_material(color, 2.6), Vector3(0.0, 1.55, 0.0)))
		var ring := TorusMesh.new()
		ring.inner_radius = 0.42
		ring.outer_radius = 0.56
		var ring_node := mesh_node(ring, glow_material(color, 2.0, 0.85), Vector3(0.0, 0.06, 0.0))
		ring_node.set_meta("pulse", true)
		pin.add_child(ring_node)
		var arrow := CylinderMesh.new()
		arrow.top_radius = 0.0
		arrow.bottom_radius = 0.2
		arrow.height = 0.45
		var arrow_node := mesh_node(arrow, glow_material(color, 2.2), out_dir * 0.75 + Vector3(0.0, 0.9, 0.0))
		if out_dir.length() > 0.1:
			arrow_node.basis = Basis(Quaternion(Vector3.UP, out_dir.normalized()))
		pin.add_child(arrow_node)
		var beam := BoxMesh.new()
		beam.size = Vector3(c.width_m, 2.0, 0.06)
		var beam_node := mesh_node(beam, glow_material(color, 1.4, 0.28), Vector3(0.0, 1.0, 0.0))
		beam_node.rotation.y = atan2(out_dir.x, out_dir.z)
		pin.add_child(beam_node)
		pin.add_child(tag_label(c.label, color, Vector3(0.0, 2.35, 0.0), 34))
		if not headless:
			var light := OmniLight3D.new()
			light.light_color = color
			light.light_energy = 1.4
			light.omni_range = 2.6
			light.position = Vector3(0.0, 1.2, 0.0)
			pin.add_child(light)
		overlay.add_child(pin)
		pin_nodes.append(pin)


func render_rings() -> void:
	for node in ring_nodes:
		drop(node)
	ring_nodes.clear()
	for b in bottlenecks:
		var t := clampf((b.b_index - B_AMBER) / 0.2, 0.0, 1.0)
		var color: Color = AMBER.lerp(RED, t)
		var root := Node3D.new()
		root.name = "BottleneckRing%d" % b.id
		root.set_meta("kind", "bottleneck_ring")
		root.set_meta("b_index", b.b_index)
		root.position = b.world_pos + Vector3(0.0, 0.08, 0.0)
		var ring := TorusMesh.new()
		var r := clampf(maxf(b.width_m, 0.6) * 0.75, 0.5, 1.6)
		ring.inner_radius = r
		ring.outer_radius = r + 0.12
		var ring_node := mesh_node(ring, glow_material(color, 2.4, 0.9), Vector3.ZERO)
		ring_node.set_meta("pulse", true)
		root.add_child(ring_node)
		var inner := TorusMesh.new()
		inner.inner_radius = r * 0.55
		inner.outer_radius = r * 0.55 + 0.06
		var inner_node := mesh_node(inner, glow_material(color, 1.6, 0.6), Vector3(0.0, 0.02, 0.0))
		inner_node.set_meta("pulse", true)
		root.add_child(inner_node)
		root.add_child(tag_label("#%d %s  B=%.2f  %.2f m" % [b.id, KIND_NAMES[b.kind].replace("_", " "), b.b_index, b.width_m], color, Vector3(0.0, 1.9, 0.0), 26))
		overlay.add_child(root)
		ring_nodes.append(root)


func render_issues() -> void:
	for node in issue_nodes:
		drop(node)
	issue_nodes.clear()
	for i in issues:
		var color: Color = SEV_COLORS[i.sev]
		var root := Node3D.new()
		root.name = "SafetyIssue_%s" % i.prop_id
		root.set_meta("kind", "safety_issue")
		root.position = i.world_pos + Vector3(0.0, 0.05, 0.0)
		var ring := TorusMesh.new()
		var r := clampf(maxf(i.size.x, i.size.z) * 0.7, 0.4, 1.4)
		ring.inner_radius = r
		ring.outer_radius = r + 0.08
		var ring_node := mesh_node(ring, glow_material(color, 2.2, 0.9), Vector3.ZERO)
		ring_node.set_meta("pulse", true)
		root.add_child(ring_node)
		root.add_child(tag_label("%s  %.2f m clear" % [SEV_NAMES[i.sev], i.clear_w_m if i.clear_w_m < INF else 9.99], color, Vector3(0.0, maxf(i.size.y, 1.0) + 0.6, 0.0), 24))
		overlay.add_child(root)
		issue_nodes.append(root)


func make_portal(center: Vector2, y: float, normal: Vector2, width_m: float, text: String) -> Node3D:
	var root := Node3D.new()
	root.name = "OptimizerExitPortal"
	root.set_meta("kind", "exit_portal")
	root.position = Vector3(center.x, y, center.y)
	if normal.length() > 0.1:
		root.rotation.y = atan2(normal.x, normal.y)
	var mat := glow_material(PORTAL_COLOR, 2.2)
	var post := BoxMesh.new()
	post.size = Vector3(0.1, 2.1, 0.18)
	root.add_child(mesh_node(post, mat, Vector3(-width_m * 0.5, 1.05, 0.0)))
	root.add_child(mesh_node(post, mat, Vector3(width_m * 0.5, 1.05, 0.0)))
	var lintel := BoxMesh.new()
	lintel.size = Vector3(width_m + 0.1, 0.1, 0.18)
	root.add_child(mesh_node(lintel, mat, Vector3(0.0, 2.1, 0.0)))
	var panel := BoxMesh.new()
	panel.size = Vector3(width_m, 2.0, 0.04)
	root.add_child(mesh_node(panel, glow_material(PORTAL_COLOR, 0.9, 0.22), Vector3(0.0, 1.0, 0.0)))
	root.add_child(tag_label("EXIT  %s" % text, PORTAL_COLOR, Vector3(0.0, 2.45, 0.0), 26))
	return root


func make_carve_marker(cells: PackedInt32Array, y: float) -> Node3D:
	if cells.is_empty():
		return null
	var r := edge_rect(cells)
	var root := Node3D.new()
	root.name = "OptimizerCarve"
	root.set_meta("kind", "carve")
	var c := r.get_center()
	root.position = Vector3(c.x, y, c.y)
	var box := BoxMesh.new()
	box.size = Vector3(maxf(r.size.x, 0.2), 2.0, maxf(r.size.y, 0.2))
	root.add_child(mesh_node(box, glow_material(Color(0.13, 0.83, 0.93), 1.0, 0.25), Vector3(0.0, 1.0, 0.0)))
	return root


func make_sign_node(pos: Vector3, rot: float) -> Node3D:
	var root := Node3D.new()
	root.name = "OptimizerSign"
	root.set_meta("kind", "sign")
	root.position = pos
	root.rotation.y = rot
	var box := BoxMesh.new()
	box.size = Vector3(0.48, 0.24, 0.06)
	root.add_child(mesh_node(box, glow_material(Color(0.08, 0.72, 0.24), 2.4), Vector3.ZERO))
	root.add_child(tag_label("EXIT >", Color(0.2, 1.0, 0.45), Vector3(0.0, 0.32, 0.0), 22))
	return root


func overlay_nodes(kind: String) -> Array:
	var out := []
	if overlay == null:
		return out
	for c in overlay.get_children():
		if str(c.get_meta("kind", "")) == kind:
			out.append(c)
	return out


func _process(delta: float) -> void:
	pulse_time += delta
	var s := 0.6 + 0.4 * sin(pulse_time * 4.0)
	for arr in [pin_nodes, ring_nodes, issue_nodes]:
		for root in arr:
			if not is_instance_valid(root):
				continue
			for child in root.get_children():
				if child is MeshInstance3D and child.has_meta("pulse"):
					var mat := child.material_override as StandardMaterial3D
					if mat != null:
						mat.emission_energy_multiplier = 0.6 + 2.0 * s
					child.scale = Vector3.ONE * (0.94 + 0.08 * s)
