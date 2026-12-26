extends RefCounted

const CELL = 0.15
const BODY_LOW = 0.1
const BODY_HIGH = 1.7
const STAIR_REACH_BELOW = 0.05
const WALL_KINDS = ["walls", "railings", "windows", "elevators"]
const SHAFT_KINDS = ["stairs_elevators", "landings"]
const NON_SPAWN_ZONES = ["BALCONY", "LOGGIA", "TERRACE", "PATIO", "GARDEN", "OUTDOOR_VOID", "LIGHTWELL",
	"SHAFT", "TRANSPORT_SHAFT", "ELEVATOR", "VOID", "AIR"]
const ZONE_LEVEL_TOLERANCE = 0.3
const STAIR_MARGIN = 0.25
const CLEARANCE = 0.22
const LOOSE_START = 0.3
const NEAR_WALL_COST = 2.5
const EDGE_STEP = 0.05
const DOOR_REACH = 0.45
const DOOR_MERGE = 0.25
const EXTERIOR_PROBE = 0.6
const STAIR_FOOT_OFFSET = 0.6
const EXIT_RADIUS = 0.7
const EXIT_SEARCH = 1.5
const MIN_ROOM_CELLS = 16
const MIN_SPAWN_CELLS = 100
const LEVEL_MATCH = 0.05
const STAIR_FOOT = STAIR_MARGIN + STAIR_FOOT_OFFSET
const STAIR_BAND_REACH = 1.1
const STAIR_BAND_PAD = 0.3
const STAIR_GUARD = 0.12
const STAIR_ENTRY_DEPTH = 0.6
const STAIR_AIM_PAD = -0.15
const HEADROOM = 2.0
const OVERHEAD_SLAB_PENALTY = 40.0
const CEILING_CLEAR_RATIO = 0.35
const STEP_TOLERANCE = 0.3
const STAIR_BLOCK_PAD = 0.08
const CHAIN_GAP = 3.0
const CHAIN_DEPTH = 6
const MIN_CONNECT_RUN = 1.0
const CHAIN_WIDTH_MIN = 0.9
const CHAIN_WIDTH_MAX = 1.4
const END_NEAR = 0.15
const END_FAR = 0.9
const END_MIN_FRACTION = 0.35
const END_MIN_CELLS = 3
const SYNTH_WIDTH = 1.1
const SYNTH_RUNS = [3.0, 2.4, 3.6]
const SYNTH_DIRECTIONS = 12
const SYNTH_ANCHOR_REACH = 3.0
const SYNTH_STEP_NEAR = 0.35
const SYNTH_STEP_FAR = 0.7
const SYNTH_ANGLE_BUCKET = 7.5
const SYNTH_MAX_RUNS = 6
const SIGNIFICANT_CELLS = 400
const MAX_CONNECT_PER_FLOOR = 6
const ENTRY_CLEAR = 1.0
const TARGET_KEEP = 0.6
const SLIT_STEP = 0.075
const SLIT_WIDTH = 0.5
const SYNTH_COMMITS = 5
const SIGNIFICANT_FRACTION = 0.1
const SYNTH_SAMPLE = 0.3
const SYNTH_TRIALS = 8
const SYNTH_KEEP = 0.97
const SYNTH_OUTSIDE = 0.1
const SYNTH_ANCHOR_WEIGHT = 0.6
const SYNTH_EXIT_HALF = 0.5
const SYNTH_EXIT_FAR = 15.0
const EXIT_GROW = 0.35
const BOUNDARY_REACH = 0.8
const EXIT_ROOM_CELLS = 200
const SQRT2 = 1.41421356
const RELAX_EPSILON = 0.0005
const NEAR_SLACK = 0.01
const SYNTH_DEPTHS = [0.45, 0.2, 0.75]
const STEPS = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
	Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1)]
const CROSS = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]


class Floor:
	var index := 0
	var y := 0.0
	var in_floor := PackedByteArray()
	var raw := PackedByteArray()
	var free := PackedByteArray()
	var exit := PackedByteArray()
	var door_of := PackedInt32Array()
	var room_of := PackedInt32Array()
	var distance := PackedFloat32Array()
	var component := PackedInt32Array()
	var reserved := PackedByteArray()
	var hard := PackedByteArray()
	var main_component := -1
	var component_sizes := PackedInt32Array()
	var main_size := 0
	var blockers := []
	var doors := []
	var rooms := []
	var exits := []
	var exit_cells := []
	var all_exits := []
	var all_exit_cells := []
	var synthetic_exits := []
	var synthetic_normals := []
	var blocked_exits := []
	var blocked_indices := []
	var blocked_exit_mask := PackedByteArray()
	var ceiling_solid := PackedByteArray()
	var nominal_distance := PackedFloat32Array()
	var nominal_exit := PackedByteArray()
	var exit_rule := ""
	var max_distance := 0.0
	var min_distance := INF
	var spawn_count := 0
	var targets := []
	var blocker_kinds := []
	var physics_blockers := []
	var holes := []
	var stairs_down := []
	var stairs_up := []
	var stairs_out := []
	var object_block := PackedByteArray()
	var no_spawn := PackedByteArray()
	var has_zones := false

	func walkable(idx: int) -> bool:
		return in_floor[idx] == 1 and raw[idx] == 0

	func usable() -> bool:
		return spawn_count >= MIN_SPAWN_CELLS

	func main_cell(idx: int) -> bool:
		return idx >= 0 and main_component >= 0 and component[idx] == main_component

	func significant(idx: int, minimum: int) -> bool:
		if idx < 0 or main_component < 0:
			return false
		var c = component[idx]
		return c >= 0 and component_sizes[c] >= minimum


class Stair:
	var index := 0
	var lo := 0
	var hi := 0
	var kind := "plan"
	var segments := []
	var mid_low := Vector2.ZERO
	var mid_high := Vector2.ZERO
	var u := Vector2.ZERO
	var across := Vector2.ZERO
	var run := 1.0
	var width := 1.0
	var z0 := 0.0
	var z1 := 0.0
	var slope := 1.0
	var foot := 0.0
	var reach := 1.0
	var x_head := 1.0
	var foot_cell := -1
	var top_cell := -1
	var foot_point := Vector2.ZERO
	var top_point := Vector2.ZERO
	var d_foot := INF
	var d_base := INF
	var up := false
	var ceiling_blocked := false

	func opening_poly() -> PackedVector2Array:
		var x0 := maxf(0.0, x_head - 0.2)
		var half := width * 0.5 + 0.08
		return PackedVector2Array([point(x0, -half), point(run, -half), point(run, half), point(x0, half)])

	func toward(x: float) -> float:
		return run - x if up else x

	func src() -> int:
		return lo if up else hi

	func dst() -> int:
		return hi if up else lo

	func src_point() -> Vector2:
		return foot_point if up else top_point

	func dst_point() -> Vector2:
		return top_point if up else foot_point

	func dst_cell() -> int:
		return top_cell if up else foot_cell

	func dst_mid() -> Vector2:
		return mid_high if up else mid_low

	func src_x() -> float:
		return 0.0 if up else run

	func dst_x() -> float:
		return run if up else 0.0

	func dst_y() -> float:
		return z1 if up else z0

	func src_entry() -> Vector2:
		return point(0.5, 0.0) if up else point(run - 0.5, 0.0)

	func along(p: Vector2) -> float:
		return (p - mid_low).dot(u)

	func lateral(p: Vector2) -> float:
		return (p - mid_low).dot(across)

	func point(x: float, side: float) -> Vector2:
		return mid_low + u * x + across * side

	func height_at(x: float) -> float:
		return z0 + (z1 - z0) * clamp(x / run, 0.0, 1.0)

	func distance_along(x: float) -> float:
		var base = d_base if d_base < INF else d_foot + foot
		var t = clamp(toward(x), -reach, run + reach)
		if t < 0.0:
			return max(base + t, min(base, d_foot))
		if t <= run:
			return base + slope * t / run
		return base + slope + t - run

	func opening() -> float:
		return max(width * 0.5 - 0.25, 0.05)

	func band_distance(p: Vector2) -> float:
		return distance_along(along(p)) + max(abs(lateral(p)) - opening(), 0.0)

	func top_distance() -> float:
		return distance_along(-foot if up else run + foot)

	func top_entry() -> Vector2:
		return point(run - 0.5, 0.0)

	func box() -> PackedVector2Array:
		return PackedVector2Array([point(0.0, -width * 0.5), point(run, -width * 0.5), point(run, width * 0.5), point(0.0, width * 0.5)])

	func inside(p: Vector2, pad := 0.0) -> bool:
		var x = along(p)
		return x >= 0.0 and x <= run and abs(lateral(p)) <= width * 0.5 + pad

	func in_band(p: Vector2, floor_index: int, band_reach: float, pad: float) -> bool:
		if abs(lateral(p)) > width * 0.5 + pad:
			return false
		var x = along(p)
		if floor_index == hi and x >= run - 0.05 and x <= run + band_reach:
			return true
		return floor_index == lo and x <= 0.05 and x >= -band_reach


class MinHeap:
	var keys := PackedFloat32Array()
	var values := PackedInt32Array()

	func is_empty() -> bool:
		return values.is_empty()

	func push(key: float, value: int) -> void:
		keys.append(key)
		values.append(value)
		var i = values.size() - 1
		while i > 0:
			var parent = (i - 1) >> 1
			if keys[parent] <= keys[i]:
				break
			swap(i, parent)
			i = parent

	func pop() -> int:
		var top = values[0]
		var last = values.size() - 1
		swap(0, last)
		keys.resize(last)
		values.resize(last)
		var i = 0
		while true:
			var smallest = i
			var left = 2 * i + 1
			var right = left + 1
			if left < last and keys[left] < keys[smallest]:
				smallest = left
			if right < last and keys[right] < keys[smallest]:
				smallest = right
			if smallest == i:
				break
			swap(i, smallest)
			i = smallest
		return top

	func swap(a: int, b: int) -> void:
		var k = keys[a]
		keys[a] = keys[b]
		keys[b] = k
		var v = values[a]
		values[a] = values[b]
		values[b] = v


var origin := Vector2.ZERO
var width := 0
var height := 0
var floors := []
var touching_cache := {}
var stairs := []:
	set(value):
		stairs = value
		touching_cache = {}
var segments := []
var connection_segments := {}
var connection_notes := []
var multifloor := false
var ground := 0
var mode_note := ""
var build_msec := 0
var area_cache := {}
var base_raw := {}
var base_free := {}
var object_cells := {}
var object_msec := 0
var object_list := []
var hazard_blocks := []
var hazard_cells := {}
var hazard_revision := 0
var flooded := {}
var field_cache := {}
var astar_cache := {}


func build(loader, mode := -1) -> void:
	var started = Time.get_ticks_msec()
	var rect = loader.area().grow(1.5)
	origin = rect.position
	width = int(ceil(rect.size.x / CELL)) + 1
	height = int(ceil(rect.size.y / CELL)) + 1
	floors.clear()
	stairs.clear()
	touching_cache = {}
	area_cache = {}
	base_raw = {}
	base_free = {}
	object_cells = {}
	object_list = []
	hazard_blocks = []
	hazard_cells = {}
	flooded = {}
	field_cache = {}
	astar_cache = {}
	hazard_revision += 1
	connection_segments = {}
	connection_notes = []
	segments = parse_segments(loader)
	choose_mode(loader, mode)
	ground = pick_ground(loader.levels)
	for i in loader.levels.size():
		floors.append(build_floor(loader, i, multifloor))
	if multifloor:
		link_stairs()
		if stairs.is_empty():
			multifloor = false
			mode_note = "single floor (no stair could be linked)"
			floors.clear()
			for i in loader.levels.size():
				floors.append(build_floor(loader, i, false))
	for f in floors:
		label_components(f)
	setup_exits(loader)
	solve_distances()
	build_msec = Time.get_ticks_msec() - started


func pick_ground(levels: Array) -> int:
	var best = 0
	for i in levels.size():
		var y = float(levels[i])
		var best_y = float(levels[best])
		if abs(y) < abs(best_y) - 0.05 or (abs(abs(y) - abs(best_y)) <= 0.05 and y > best_y):
			best = i
	return best


func solve_order() -> Array:
	var order = [ground]
	for i in range(ground - 1, -1, -1):
		order.append(i)
	for i in range(ground + 1, floors.size()):
		order.append(i)
	return order


func choose_mode(loader, mode: int) -> void:
	multifloor = false
	if mode == 0:
		mode_note = "single floor (forced)"
		return
	if loader.levels.size() < 2:
		mode_note = "single floor (one level)"
		return
	stairs = find_connections(loader)
	if stairs.is_empty():
		mode_note = "single floor (no way to connect floors)"
		return
	for i in stairs.size():
		stairs[i].index = i
	multifloor = true
	mode_note = "multi floor (%s)" % ("forced" if mode == 1 else "auto")


func level_y(i: int) -> float:
	return floors[i].y if i < floors.size() else 0.0


func level_index_in(levels: Array, y: float) -> int:
	for i in levels.size():
		if abs(levels[i] - y) <= LEVEL_MATCH:
			return i
	return -1


func level_index(y: float) -> int:
	for f in floors:
		if abs(f.y - y) <= LEVEL_MATCH:
			return f.index
	return -1


func parse_segments(loader) -> Array:
	var result = []
	for piece in loader.pieces("stairs"):
		if not piece.has("low") or not piece.has("high"):
			continue
		var low = plan(piece["low"])
		var high = plan(piece["high"])
		if low.size() < 2 or high.size() < 2:
			continue
		var a = (low[0] + low[1]) / 2
		var b = (high[0] + high[1]) / 2
		var span = b - a
		var run = max(span.length(), 0.1)
		var z0 = float(piece["z0"])
		var z1 = float(piece["z1"])
		var outline = plan(piece.get("outline", []))
		result.append({
			"id": result.size(),
			"mid_low": a,
			"mid_high": b,
			"u": span / run,
			"across": (span / run).orthogonal(),
			"run": run,
			"width": max(low[0].distance_to(low[1]), 0.3),
			"z0": z0,
			"z1": z1,
			"lo": level_index_in(loader.levels, z0),
			"hi": level_index_in(loader.levels, z1),
			"outline": outline,
		})
	return result


func make_stair(a: Vector2, b: Vector2, stair_width: float, lo: int, hi: int, levels: Array, kind: String) -> Stair:
	var s = Stair.new()
	s.lo = lo
	s.hi = hi
	s.kind = kind
	s.z0 = levels[lo]
	s.z1 = levels[hi]
	s.mid_low = a
	s.mid_high = b
	var span = b - a
	s.run = max(span.length(), 0.1)
	s.u = span / s.run
	s.across = s.u.orthogonal()
	s.width = stair_width
	var rise = s.z1 - s.z0
	s.slope = sqrt(s.run * s.run + rise * rise)
	s.foot = STAIR_FOOT
	s.reach = STAIR_BAND_REACH
	s.x_head = s.run if rise <= HEADROOM else s.run * HEADROOM / rise
	return s


func find_connections(loader) -> Array:
	var levels: Array = loader.levels
	var probe = []
	stairs = []
	for i in levels.size():
		probe.append(probe_floor(loader, i))
	var served = [seed_cells(probe[0], significant_components(probe[0]))]
	var result = []
	for h in range(1, levels.size()):
		var lo = h - 1
		var hi_seeds = []
		for seg in segments:
			if seg.hi != h or seg.lo < 0 or seg.lo >= h:
				continue
			var s = make_stair(seg.mid_low, seg.mid_high, seg.width, seg.lo, seg.hi, levels, "plan")
			s.segments = [seg.id]
			var foot = end_component(probe[s.lo], foot_quad(s), seed_set(probe[s.lo], served[s.lo]))
			var top = end_component(probe[s.hi], top_quad(s), {})
			if foot < 0 or top < 0:
				connection_notes.append("plan stair %d (floor %d -> %d) unusable: %s blocked" % [seg.id, s.lo + 1, s.hi + 1, "foot" if foot < 0 else "top"])
				continue
			if not commit(loader, s, probe, result, served[s.lo], hi_seeds, -1):
				connection_notes.append("plan stair %d (floor %d -> %d) unusable after linking" % [seg.id, s.lo + 1, s.hi + 1])
		var hopeless = []
		for attempt in MAX_CONNECT_PER_FLOOR:
			var target = unserved_component(probe[h], hi_seeds, hopeless)
			if target < 0:
				break
			var target_size = probe[h].component_sizes[target]
			var target_cell = first_cell(probe[h], target)
			var lo_allowed = seed_set(probe[lo], served[lo])
			var done = false
			for s in chain_candidates(lo, h, levels, probe, lo_allowed, target):
				if commit(loader, s, probe, result, served[lo], hi_seeds, target_size):
					done = true
					break
			if not done:
				for s in synthetic_candidates(loader, lo, h, levels, probe, lo_allowed, target):
					if commit(loader, s, probe, result, served[lo], hi_seeds, target_size):
						done = true
						break
			if not done:
				connection_notes.append("floor %d: an area of %d cells has no way down" % [h + 1, target_size])
				hopeless.append(target_cell)
		served.append(hi_seeds.filter(func(c): return c >= 0))
	return result


func commit(loader, s: Stair, probe: Array, result: Array, lo_seeds: Array, hi_seeds: Array, target_size: int) -> bool:
	var saved_lo = probe[s.lo]
	var saved_hi = probe[s.hi]
	var covered_before = seed_set(saved_hi, hi_seeds)
	accept_connection(loader, s, probe, result)
	var fl = probe[s.lo]
	var fh = probe[s.hi]
	var ok = end_component(fl, foot_quad(s), seed_set(fl, lo_seeds)) >= 0
	var top = end_component(fh, top_quad(s), {}) if ok else -1
	ok = ok and top >= 0
	if ok and target_size > 0:
		ok = fh.component_sizes[top] >= max(SIGNIFICANT_CELLS, target_size * TARGET_KEEP) and not seed_set(fh, hi_seeds).has(top)
	if ok:
		for seed in lo_seeds:
			if seed >= 0 and fl.component[seed] < 0:
				ok = false
		for seed in hi_seeds:
			if seed >= 0 and fh.component[seed] < 0:
				ok = false
		if covered_before.size() > seed_set(fh, hi_seeds).size():
			ok = false
	if ok:
		hi_seeds.append(end_seed(fh, top_quad(s)))
		return true
	result.pop_back()
	if s.kind == "plan":
		for id in s.segments:
			connection_segments.erase(id)
	probe[s.lo] = saved_lo
	probe[s.hi] = saved_hi
	return false


func probe_floor(loader, i: int) -> Floor:
	var f = build_floor(loader, i, true)
	label_components(f)
	f.reserved.resize(width * height)
	f.reserved.fill(0)
	mark_hard(f)
	return f


func accept_connection(loader, s: Stair, probe: Array, result: Array) -> void:
	result.append(s)
	if s.kind == "plan":
		for id in s.segments:
			connection_segments[id] = true
	var reserved_lo = probe[s.lo].reserved
	var reserved_hi = probe[s.hi].reserved
	stairs = result.duplicate()
	probe[s.lo] = probe_floor(loader, s.lo)
	probe[s.hi] = probe_floor(loader, s.hi)
	stairs = []
	probe[s.lo].reserved = reserved_lo
	probe[s.hi].reserved = reserved_hi
	var side = s.width * 0.5 + STAIR_GUARD
	for idx in cells_in_polygon(quad(s, -END_FAR, s.x_head + STAIR_GUARD, -side, side)):
		probe[s.lo].reserved[idx] = 1
	for idx in cells_in_polygon(quad(s, -STAIR_GUARD, s.run + END_FAR, -side, side)):
		probe[s.hi].reserved[idx] = 1


func end_seed(f: Floor, poly: PackedVector2Array) -> int:
	var c = end_component(f, poly, {})
	if c < 0:
		return -1
	for idx in cells_in_polygon(poly):
		if f.component[idx] == c:
			return idx
	return -1


func seed_cells(f: Floor, comps: Array) -> Array:
	var result = []
	for c in comps:
		var idx = first_cell(f, c)
		if idx >= 0:
			result.append(idx)
	return result


func first_cell(f: Floor, comp: int) -> int:
	var c: PackedInt32Array = f.component
	var n: int = width * height
	for idx in n:
		if c[idx] == comp:
			return idx
	return -1


func seed_set(f: Floor, seeds: Array) -> Dictionary:
	var result = {}
	for idx in seeds:
		if idx >= 0 and f.component[idx] >= 0:
			result[f.component[idx]] = true
	return result


func unserved_component(f: Floor, seeds: Array, hopeless: Array) -> int:
	var covered = seed_set(f, seeds)
	var skip = seed_set(f, hopeless)
	for c in significant_components(f):
		if not covered.has(c) and not skip.has(c):
			return c
	return -1


func mark_hard(f: Floor) -> void:
	f.hard.resize(width * height)
	f.hard.fill(0)
	for i in f.blockers.size():
		if f.blocker_kinds[i] != "wall":
			continue
		for idx in cells_in_polygon(f.blockers[i]):
			f.hard[idx] = 1
		for idx in cells_on_outline(f.blockers[i]):
			f.hard[idx] = 1


func fill_slits(f: Floor, s: Stair, x0: float, x1: float, low_cap: bool, high_cap: bool) -> void:
	var half = s.width * 0.5 + STAIR_GUARD
	var n = int((x1 - x0) / (CELL * 0.5)) + 1
	for i in n + 1:
		var x = x0 + (x1 - x0) * i / n
		for sign in [-1.0, 1.0]:
			fill_ray(f, s.point(x, sign * half), s.across * sign)
	var m = int(2.0 * half / (CELL * 0.5)) + 1
	for j in m + 1:
		var l = -half + 2.0 * half * j / m
		if low_cap:
			fill_ray(f, s.point(x0, l), -s.u)
		if high_cap:
			fill_ray(f, s.point(x1, l), s.u)
	for sign in [-1.0, 1.0]:
		if low_cap:
			fill_ray(f, s.point(x0, sign * half), (-s.u + s.across * sign).normalized())
		if high_cap:
			fill_ray(f, s.point(x1, sign * half), (s.u + s.across * sign).normalized())


func fill_ray(f: Floor, start: Vector2, dir: Vector2) -> void:
	var cells = []
	var d = SLIT_STEP
	while d <= SLIT_WIDTH:
		var idx = cell_at(start + dir * d)
		if idx < 0 or f.raw[idx] == 1 or f.in_floor[idx] == 0:
			for c in cells:
				f.raw[c] = 1
			return
		cells.append(idx)
		d += SLIT_STEP


func box_clear(s: Stair, fl: Floor, fh: Floor, full: bool) -> bool:
	var half = s.width * 0.5 + STAIR_GUARD
	var n = int(s.run / SYNTH_SAMPLE) + 1
	for i in n + 1:
		var x = s.run * i / n
		var check_lo = full or x <= ENTRY_CLEAR
		var check_hi = full or x >= s.run - ENTRY_CLEAR
		for lane in [-half, -s.width * 0.25, 0.0, s.width * 0.25, half]:
			var idx = cell_at(s.point(x, lane))
			if idx < 0:
				return false
			if (check_lo and fl.hard[idx] == 1) or (check_hi and fh.hard[idx] == 1):
				return false
	return true


func significant_components(f: Floor) -> Array:
	var ids = []
	if f.main_component < 0:
		return ids
	var largest = f.component_sizes[f.main_component]
	for c in f.component_sizes.size():
		if f.component_sizes[c] >= max(SIGNIFICANT_CELLS, largest * SIGNIFICANT_FRACTION):
			ids.append(c)
	ids.sort_custom(func(a, b): return f.component_sizes[a] > f.component_sizes[b])
	return ids


func component_set(ids: Array) -> Dictionary:
	var result = {}
	for c in ids:
		result[c] = true
	return result


func foot_quad(s: Stair) -> PackedVector2Array:
	var op = s.opening()
	return quad(s, -END_FAR, -END_NEAR, -op, op)


func top_quad(s: Stair) -> PackedVector2Array:
	var op = s.opening()
	return quad(s, s.run + END_NEAR, s.run + END_FAR, -op, op)


func end_component(f: Floor, poly: PackedVector2Array, allowed: Dictionary) -> int:
	var cells = cells_in_polygon(poly)
	if cells.is_empty():
		return -1
	var counts = {}
	for idx in cells:
		var c = f.component[idx]
		if c < 0 or (not allowed.is_empty() and not allowed.has(c)):
			continue
		counts[c] = counts.get(c, 0) + 1
	var best = -1
	var best_count = 0
	for c in counts:
		if counts[c] > best_count:
			best = c
			best_count = counts[c]
	if best_count >= END_MIN_CELLS and best_count >= cells.size() * END_MIN_FRACTION:
		return best
	return -1


func connection_ok(s: Stair, lo_floor: Floor, hi_floor: Floor, lo_allowed: Dictionary, hi_comp: int) -> bool:
	if end_component(lo_floor, foot_quad(s), lo_allowed) < 0:
		return false
	return end_component(hi_floor, top_quad(s), {hi_comp: true}) == hi_comp


func chain_candidates(lo: int, hi: int, levels: Array, probe: Array, lo_allowed: Dictionary, hi_comp: int) -> Array:
	var chains = []
	for seg in segments:
		if abs(seg.z0 - levels[lo]) <= LEVEL_MATCH and seg.z1 < levels[hi] - LEVEL_MATCH:
			extend_chain([seg], levels[hi], chains)
	var candidates = []
	for chain in chains:
		var stair_width = INF
		var ids = []
		for seg in chain:
			stair_width = min(stair_width, seg.width)
			ids.append(seg.id)
		stair_width = clamp(stair_width, CHAIN_WIDTH_MIN, CHAIN_WIDTH_MAX)
		var a = chain[0].mid_low
		var b = chain[-1].mid_high
		if a.distance_to(b) >= MIN_CONNECT_RUN:
			candidates.append([a, b, stair_width, ids])
		var ordered = chain.duplicate()
		ordered.sort_custom(func(p, q): return p.run > q.run)
		for seg in ordered:
			if seg.run >= MIN_CONNECT_RUN:
				candidates.append([seg.mid_low, seg.mid_high, stair_width, ids])
	var result = []
	for c in candidates:
		var s = make_stair(c[0], c[1], c[2], lo, hi, levels, "chain")
		s.segments = c[3]
		if connection_ok(s, probe[lo], probe[hi], lo_allowed, hi_comp) and box_clear(s, probe[lo], probe[hi], false):
			var ratio := stair_overhead_ratio(s, probe[lo], probe[hi])
			s.ceiling_blocked = ratio > CEILING_CLEAR_RATIO
			result.append([ratio, s])
	result.sort_custom(func(a, b): return a[0] < b[0])
	var ordered = []
	for entry in result:
		ordered.append(entry[1])
	return ordered


func extend_chain(path: Array, target: float, chains: Array) -> void:
	var last = path[-1]
	if abs(last.z1 - target) <= LEVEL_MATCH:
		if path.size() > 1:
			chains.append(path.duplicate())
		return
	if path.size() >= CHAIN_DEPTH or last.z1 > target:
		return
	for seg in segments:
		if seg in path:
			continue
		if abs(seg.z0 - last.z1) <= LEVEL_MATCH and seg.mid_low.distance_to(last.mid_high) <= CHAIN_GAP:
			path.append(seg)
			extend_chain(path, target, chains)
			path.pop_back()


func stair_anchors(loader) -> Array:
	var anchors = []
	for kind in SHAFT_KINDS:
		for piece in loader.pieces(kind):
			var poly = plan(piece[0])
			if poly.size() < 3:
				continue
			var middle = Vector2.ZERO
			var longest = Vector2.ZERO
			for i in poly.size():
				middle += poly[i]
				var edge = poly[(i + 1) % poly.size()] - poly[i]
				if edge.length() > longest.length():
					longest = edge
			anchors.append({"center": middle / poly.size(), "axis": longest.normalized(), "length": longest.length()})
	for seg in segments:
		anchors.append({"center": (seg.mid_low + seg.mid_high) * 0.5, "axis": seg.u, "length": seg.run})
	return anchors


func synthetic_candidates(loader, lo: int, hi: int, levels: Array, probe: Array, lo_allowed: Dictionary, hi_comp: int) -> Array:
	var fl: Floor = probe[lo]
	var fh: Floor = probe[hi]
	var result = []
	if lo_allowed.is_empty() or hi_comp < 0:
		return result
	var anchors = stair_anchors(loader)
	var dirs = []
	var seen_angles = {}
	var raw_dirs = []
	for k in SYNTH_DIRECTIONS:
		raw_dirs.append(Vector2.RIGHT.rotated(TAU * k / SYNTH_DIRECTIONS))
	for anchor in anchors:
		if anchor.axis != Vector2.ZERO:
			raw_dirs.append(anchor.axis)
			raw_dirs.append(-anchor.axis)
	for d in raw_dirs:
		var bucket = posmod(int(round(rad_to_deg(d.angle()) / SYNTH_ANGLE_BUCKET)), int(360.0 / SYNTH_ANGLE_BUCKET))
		if seen_angles.has(bucket):
			continue
		seen_angles[bucket] = true
		dirs.append(d)
	var runs = SYNTH_RUNS.duplicate()
	for anchor in anchors:
		var r = snapped(anchor.length, 0.3)
		if r >= 2.0 and r <= 4.5 and not runs.has(r) and runs.size() < SYNTH_MAX_RUNS:
			runs.append(r)
	var hi_set = {hi_comp: true}
	var regions = []
	if not anchors.is_empty():
		var near_region = Rect2(anchors[0].center, Vector2.ZERO)
		for anchor in anchors:
			near_region = near_region.expand(anchor.center)
		regions.append([near_region.grow(SYNTH_ANCHOR_REACH), SYNTH_STEP_NEAR])
	regions.append([component_bounds(fh, hi_comp).grow(1.0), SYNTH_STEP_FAR])
	for entry in regions:
		var best = search_region(entry[0], entry[1], fl, fh, lo_allowed, hi_set, dirs, runs, anchors)
		for cand in best:
			var s = make_stair(cand[1], cand[2], SYNTH_WIDTH, lo, hi, levels, "synthetic")
			if not connection_ok(s, fl, fh, lo_allowed, hi_comp) or not box_clear(s, fl, fh, true):
				continue
			var foot_comp = end_component(fl, foot_quad(s), lo_allowed)
			if keeps_connected(s, fl, true, foot_comp) and keeps_connected(s, fh, false, hi_comp):
				result.append(s)
				if result.size() >= SYNTH_COMMITS:
					return result
	return result


func search_region(region: Rect2, step: float, fl: Floor, fh: Floor, lo_allowed: Dictionary, hi_set: Dictionary, dirs: Array, runs: Array, anchors: Array) -> Array:
	var best = []
	var limit = INF
	var centers = PackedVector2Array()
	for anchor in anchors:
		centers.append(anchor.center)
	var has_anchors = not centers.is_empty()
	var op = max(SYNTH_WIDTH * 0.5 - 0.25, 0.05)
	var lanes = [0.0, -op, op]
	var lo_mask = component_mask(fl, lo_allowed)
	var hi_mask = component_mask(fh, hi_set)
	var sides = []
	var halves = []
	var lo_off = []
	var hi_off = []
	for d in dirs:
		var side = d.orthogonal()
		sides.append(side)
		var hv = PackedVector2Array()
		for r in runs:
			hv.append(d * r * 0.5)
		halves.append(hv)
		var dd = PackedVector2Array()
		var sl = PackedVector2Array()
		for depth in SYNTH_DEPTHS:
			for l in lanes:
				dd.append(d * depth)
				sl.append(side * l)
		lo_off.append(dd)
		hi_off.append(sl)
	var probes: int = SYNTH_DEPTHS.size() * lanes.size()
	var nruns: int = runs.size()
	var ox: float = origin.x
	var oy: float = origin.y
	var w: int = width
	var h: int = height
	var y = region.position.y
	while y <= region.end.y:
		var x = region.position.x
		while x <= region.end.x:
			var c = Vector2(x, y)
			var ci = cell_at(c)
			if ci >= 0 and fl.in_floor[ci] == 1:
				var near_set = PackedVector2Array()
				var near_ready = false
				var skip = false
				if not skip:
					for k in dirs.size():
						if skip:
							break
						var d: Vector2 = dirs[k]
						var hv: PackedVector2Array = halves[k]
						var dd: PackedVector2Array = lo_off[k]
						var sl: PackedVector2Array = hi_off[k]
						for ri in nruns:
							var r = runs[ri]
							var a: Vector2 = c - hv[ri]
							var b: Vector2 = c + hv[ri]
							var ends_ok = true
							for j in probes:
								var pa: Vector2 = a - dd[j] + sl[j]
								var ax: int = int(floor((pa.x - ox) / CELL))
								var ay: int = int(floor((pa.y - oy) / CELL))
								if ax < 0 or ay < 0 or ax >= w or ay >= h or lo_mask[ay * w + ax] == 0:
									ends_ok = false
									break
								var pb: Vector2 = b + dd[j] + sl[j]
								var bx: int = int(floor((pb.x - ox) / CELL))
								var by: int = int(floor((pb.y - oy) / CELL))
								if bx < 0 or by < 0 or bx >= w or by >= h or hi_mask[by * w + bx] == 0:
									ends_ok = false
									break
							if not ends_ok:
								continue
							if not near_ready:
								near_ready = true
								if has_anchors:
									var near_c = INF
									for ac in centers:
										near_c = min(near_c, c.distance_to(ac))
									if SYNTH_ANCHOR_WEIGHT * (near_c - NEAR_SLACK) >= limit:
										skip = true
									else:
										for ac in centers:
											if c.distance_to(ac) <= near_c + NEAR_SLACK * 2.0:
												near_set.append(ac)
							if skip:
								break
							var cost = synthetic_cost(fl, fh, a, b, d, r, near_set, lo_allowed, hi_set, limit)
							if cost >= limit:
								continue
							best.append([cost, a, b])
							best.sort_custom(func(p, q): return p[0] < q[0])
							if best.size() > SYNTH_TRIALS:
								best.resize(SYNTH_TRIALS)
							if best.size() == SYNTH_TRIALS:
								limit = best[-1][0]
			x += step
		y += step
	return best


func component_mask(f: Floor, allowed: Dictionary) -> PackedByteArray:
	var mask = PackedByteArray()
	var n: int = width * height
	mask.resize(n)
	mask.fill(0)
	var comp: PackedInt32Array = f.component
	var flags = PackedByteArray()
	flags.resize(f.component_sizes.size())
	flags.fill(0)
	var any = false
	for c in allowed:
		if c is int and c >= 0 and c < flags.size():
			flags[c] = 1
			any = true
	if not any:
		return mask
	for idx in n:
		var c: int = comp[idx]
		if c >= 0 and flags[c] == 1:
			mask[idx] = 1
	return mask


func in_set(f: Floor, idx: int, allowed: Dictionary) -> bool:
	return idx >= 0 and allowed.has(f.component[idx])


func component_bounds(f: Floor, comp: int) -> Rect2:
	var rect = Rect2()
	var first = true
	var c: PackedInt32Array = f.component
	var n: int = width * height
	for idx in n:
		if c[idx] != comp:
			continue
		var p = center(idx)
		if first:
			rect = Rect2(p, Vector2.ZERO)
			first = false
		else:
			rect = rect.expand(p)
	return rect


func synthetic_cost(fl: Floor, fh: Floor, a: Vector2, b: Vector2, d: Vector2, run: float, near_set: PackedVector2Array, lo_allowed: Dictionary, hi_set: Dictionary, limit: float) -> float:
	var near = 0.0
	if not near_set.is_empty():
		near = INF
		var mid = (a + b) * 0.5
		for ac in near_set:
			near = min(near, mid.distance_to(ac))
	var cost: float = SYNTH_ANCHOR_WEIGHT * near
	if cost >= limit:
		return INF
	var side: Vector2 = d.orthogonal()
	var lo_res: PackedByteArray = fl.reserved
	var hi_res: PackedByteArray = fh.reserved
	var lo_hard: PackedByteArray = fl.hard
	var hi_hard: PackedByteArray = fh.hard
	var lo_door: PackedInt32Array = fl.door_of
	var hi_door: PackedInt32Array = fh.door_of
	var lo_in: PackedByteArray = fl.in_floor
	var hi_in: PackedByteArray = fh.in_floor
	var lo_ceil: PackedByteArray = fl.ceiling_solid
	var has_ceil: bool = lo_ceil.size() == width * height
	var lo_comp: PackedInt32Array = fl.component
	var hi_comp: PackedInt32Array = fh.component
	var ox: float = origin.x
	var oy: float = origin.y
	var w: int = width
	var h: int = height
	var outside: int = 0
	var n: int = int(run / SYNTH_SAMPLE) + 1
	var half: float = SYNTH_WIDTH * 0.5 + STAIR_GUARD
	var cap: float = (n + 1) * 3 * SYNTH_OUTSIDE
	var lanes = [-half, 0.0, half]
	for i in n + 1:
		var x = run * i / n
		for lane in lanes:
			var p: Vector2 = a + d * x + side * lane
			var cx: int = int(floor((p.x - ox) / CELL))
			var cy: int = int(floor((p.y - oy) / CELL))
			if cx < 0 or cy < 0 or cx >= w or cy >= h:
				return INF
			var idx: int = cy * w + cx
			if lo_res[idx] == 1 or hi_res[idx] == 1 or lo_hard[idx] == 1 or hi_hard[idx] == 1:
				return INF
			if lo_door[idx] >= 0 or hi_door[idx] >= 0:
				return INF
			if lo_in[idx] == 0:
				outside += 1
				if outside > cap:
					return INF
			if lo_comp[idx] >= 0:
				cost += 1.0
			if hi_comp[idx] >= 0:
				cost += 1.0
			if x >= run * 0.35 and (hi_in[idx] == 1 or (has_ceil and lo_ceil[idx] == 1)):
				cost += OVERHEAD_SLAB_PENALTY
			if cost >= limit:
				return INF
	return cost


func keeps_connected(s: Stair, f: Floor, is_low: bool, comp: int) -> bool:
	if comp < 0:
		return false
	var side = s.width * 0.5 + STAIR_GUARD
	var cut = PackedByteArray()
	cut.resize(width * height)
	cut.fill(0)
	var poly = quad(s, 0.0, s.x_head + STAIR_GUARD, -side, side) if is_low else quad(s, -STAIR_GUARD, s.run, -side, side)
	var removed = 0
	for idx in cells_in_polygon(poly):
		cut[idx] = 1
		if f.component[idx] == comp:
			removed += 1
	var start = -1
	for idx in cells_in_polygon(foot_quad(s) if is_low else top_quad(s)):
		if f.component[idx] == comp and cut[idx] == 0:
			start = idx
			break
	if start < 0:
		return false
	var seen = PackedByteArray()
	seen.resize(width * height)
	seen.fill(0)
	seen[start] = 1
	var w: int = width
	var h: int = height
	var comps: PackedInt32Array = f.component
	var queue = PackedInt32Array([start])
	var head: int = 0
	while head < queue.size():
		var idx: int = queue[head]
		head += 1
		var x: int = idx % w
		var y: int = idx / w
		for k in 4:
			var nx: int = x + (1 if k == 0 else -1 if k == 1 else 0)
			var ny: int = y + (1 if k == 2 else -1 if k == 3 else 0)
			if nx < 0 or ny < 0 or nx >= w or ny >= h:
				continue
			var m: int = ny * w + nx
			if seen[m] == 1 or cut[m] == 1 or comps[m] != comp:
				continue
			seen[m] = 1
			queue.append(m)
	return queue.size() >= (f.component_sizes[comp] - removed) * SYNTH_KEEP


func label_components(f: Floor) -> void:
	var n: int = width * height
	var w: int = width
	var h: int = height
	var comp = PackedInt32Array()
	comp.resize(n)
	comp.fill(-1)
	var in_floor: PackedByteArray = f.in_floor
	var raw: PackedByteArray = f.raw
	var sizes = PackedInt32Array()
	var main_component: int = -1
	var main_size: int = 0
	var next_id: int = 0
	var queue = PackedInt32Array()
	queue.resize(n)
	for start in n:
		if comp[start] >= 0 or in_floor[start] != 1 or raw[start] != 0:
			continue
		comp[start] = next_id
		queue[0] = start
		var tail: int = 1
		var head: int = 0
		while head < tail:
			var idx: int = queue[head]
			head += 1
			var x: int = idx % w
			var y: int = idx / w
			if x + 1 < w:
				var m: int = idx + 1
				if comp[m] < 0 and in_floor[m] == 1 and raw[m] == 0:
					comp[m] = next_id
					queue[tail] = m
					tail += 1
			if x > 0:
				var m: int = idx - 1
				if comp[m] < 0 and in_floor[m] == 1 and raw[m] == 0:
					comp[m] = next_id
					queue[tail] = m
					tail += 1
			if y + 1 < h:
				var m: int = idx + w
				if comp[m] < 0 and in_floor[m] == 1 and raw[m] == 0:
					comp[m] = next_id
					queue[tail] = m
					tail += 1
			if y > 0:
				var m: int = idx - w
				if comp[m] < 0 and in_floor[m] == 1 and raw[m] == 0:
					comp[m] = next_id
					queue[tail] = m
					tail += 1
		sizes.append(tail)
		if tail > main_size:
			main_size = tail
			main_component = next_id
		next_id += 1
	f.component = comp
	f.component_sizes = sizes
	f.main_component = main_component
	f.main_size = main_size


func end_cell(f: Floor, poly: PackedVector2Array, aim: Vector2) -> int:
	var best = -1
	var best_score = INF
	for idx in cells_in_polygon(poly):
		if not f.walkable(idx):
			continue
		var score = center(idx).distance_to(aim) + (0.0 if f.free[idx] == 1 else 0.5)
		if score < best_score:
			best = idx
			best_score = score
	return best if best >= 0 else nearest_walkable(f, aim)


func link_stairs() -> void:
	var linked = []
	for f in floors:
		label_components(f)
	for s in stairs:
		s.foot_cell = end_cell(floors[s.lo], foot_quad(s), s.mid_low - s.u * STAIR_FOOT)
		s.top_cell = end_cell(floors[s.hi], top_quad(s), s.mid_high + s.u * STAIR_FOOT)
		if s.foot_cell < 0 or s.top_cell < 0:
			connection_notes.append("stair %d-%d could not be linked" % [s.lo + 1, s.hi + 1])
			continue
		s.foot_point = center(s.foot_cell)
		s.top_point = center(s.top_cell)
		s.index = linked.size()
		s.up = s.hi <= ground
		linked.append(s)
		floors[s.hi].stairs_down.append(s)
		floors[s.lo].stairs_up.append(s)
		floors[s.src()].stairs_out.append(s)
	stairs = linked


func stair_seeds(f: Floor) -> Dictionary:
	var seeds = {}
	if not multifloor:
		return seeds
	for s in f.stairs_out:
		s.d_foot = floors[s.dst()].distance[s.dst_cell()]
		s.d_base = INF
		if s.d_foot == INF:
			continue
		var at_zero = distance_at(floors[s.dst()], s.dst_mid())
		s.d_base = at_zero if at_zero < INF else s.d_foot + s.foot
		var entry = quad(s, -s.reach, 0.0, -s.opening(), s.opening()) if s.up else quad(s, s.run, s.run + s.reach, -s.opening(), s.opening())
		for idx in cells_in_polygon(entry):
			if f.walkable(idx):
				seeds[idx] = min(seeds.get(idx, INF), s.distance_along(s.along(center(idx))))
	return seeds


func stairs_touching(floor_index: int) -> Array:
	var cached = touching_cache.get(floor_index)
	if cached != null:
		return cached
	var result = []
	for s in stairs:
		if s.lo == floor_index or s.hi == floor_index:
			result.append(s)
	touching_cache[floor_index] = result
	return result


func stair_band(floor_index: int, p: Vector2, pad := STAIR_BAND_PAD):
	var best = null
	for s in stairs_touching(floor_index):
		if s.d_foot == INF or not s.in_band(p, floor_index, STAIR_BAND_REACH, pad):
			continue
		if best == null or s.band_distance(p) < best.band_distance(p):
			best = s
	return best


func building_distance(floor_index: int, p: Vector2, stair = null) -> float:
	if stair != null:
		return stair.distance_along(stair.along(p))
	var d = distance_at(floors[floor_index], p)
	if not multifloor:
		return d
	var s = stair_band(floor_index, p)
	if s == null:
		return d
	if s.src() == floor_index:
		return min(d, s.band_distance(p))
	return d if d < INF else s.band_distance(p)


func route_waypoint(floor_index: int, p: Vector2, stair, cells: int) -> Vector2:
	if stair != null:
		return stair.dst_point()
	var f = floors[floor_index]
	if multifloor:
		var aim = stair_band(floor_index, p, STAIR_AIM_PAD)
		if aim != null and aim.src() == floor_index:
			return aim.src_entry()
		var s = stair_band(floor_index, p)
		if s != null and start_cell(f, p) < 0:
			return s.src_entry() if s.src() == floor_index else s.dst_point()
	return waypoint(f, p, cells)


func nominal_waypoint(floor_index: int, p: Vector2, stair, cells: int) -> Vector2:
	if stair != null:
		return stair.dst_point()
	var f = floors[floor_index]
	if f.nominal_distance.size() != width * height:
		return route_waypoint(floor_index, p, stair, cells)
	if multifloor and floor_index != ground:
		return route_waypoint(floor_index, p, stair, cells)
	return waypoint_with(f, f.nominal_distance, f.nominal_exit, p, cells)


func stair_overhead_ratio(s: Stair, fl: Floor, fh: Floor) -> float:
	var x0 := maxf(0.0, s.x_head - 0.15)
	var x1 := maxf(x0 + 0.1, s.run - 0.15)
	var steps: int = max(int(ceil((x1 - x0) / CELL)), 2)
	var total := 0
	var blocked := 0
	var has_ceil := fl.ceiling_solid.size() == width * height
	var half := s.width * 0.35
	for i in steps + 1:
		var x := lerpf(x0, x1, float(i) / float(steps))
		for lane in [-half, 0.0, half]:
			var idx: int = cell_at(s.point(x, lane))
			if idx < 0:
				continue
			total += 1
			if fh.in_floor[idx] == 1 or (has_ceil and fl.ceiling_solid[idx] == 1):
				blocked += 1
	return float(blocked) / float(total) if total > 0 else 0.0


func nearest_target(f: Floor, p: Vector2) -> Vector2:
	var best = p
	var best_distance = INF
	for e in f.targets:
		if p.distance_to(e) < best_distance:
			best = e
			best_distance = p.distance_to(e)
	return best


func overlaps_stair(poly: PackedVector2Array, touching: Array) -> bool:
	for s in touching:
		if not Geometry2D.intersect_polygons(poly, s.box()).is_empty():
			return true
	return false


func linked_blockers(f: Floor) -> Array:
	var touching = stairs_touching(f.index)
	var result = []
	var kinds = []
	for i in f.blockers.size():
		if f.blocker_kinds[i] == "shaft" and overlaps_stair(f.blockers[i], touching):
			continue
		result.append(f.blockers[i])
		kinds.append(f.blocker_kinds[i])
	for hole in f.holes:
		for part in clip_hole(hole, touching):
			result.append(part)
			kinds.append("hole")
	for s in touching:
		for guard in stair_guards(s, f.index):
			result.append(guard)
			kinds.append("guard")
	f.blocker_kinds = kinds
	return result


func clip_hole(hole: PackedVector2Array, touching: Array) -> Array:
	var parts = [hole]
	for s in touching:
		var side = s.width * 0.5 + STAIR_GUARD
		var zone = quad(s, -s.reach, s.run + s.reach, -side, side)
		var next = []
		for part in parts:
			var clipped = Geometry2D.clip_polygons(part, zone)
			if encloses(clipped):
				continue
			for c in clipped:
				if c.size() >= 3:
					next.append(c)
		parts = next
	return parts


func encloses(polys: Array) -> bool:
	for i in polys.size():
		for j in polys.size():
			if i != j and polys[j].size() > 0 and Geometry2D.is_point_in_polygon(polys[j][0], polys[i]):
				return true
	return false


func stair_guards(s: Stair, floor_index: int) -> Array:
	var half = s.width * 0.5
	var out = half + STAIR_GUARD
	var length = s.run if floor_index == s.hi else s.x_head
	var guards = [
		quad(s, 0.0, length, half, out),
		quad(s, 0.0, length, -out, -half),
	]
	var cap = quad(s, length, length + STAIR_GUARD, -out, out) if floor_index == s.lo else quad(s, -STAIR_GUARD, 0.0, -out, out)
	for other in stairs_touching(floor_index):
		if other != s and not Geometry2D.intersect_polygons(cap, entry_zone(other, floor_index)).is_empty():
			return guards
	guards.append(cap)
	return guards


func entry_zone(s: Stair, floor_index: int) -> PackedVector2Array:
	var x0 = -s.reach if floor_index == s.lo else s.run - STAIR_ENTRY_DEPTH
	var x1 = STAIR_ENTRY_DEPTH if floor_index == s.lo else s.run + s.reach
	var side = s.width * 0.5 + STAIR_GUARD
	return quad(s, x0, x1, -side, side)


func quad(s, x0: float, x1: float, l0: float, l1: float) -> PackedVector2Array:
	return PackedVector2Array([s.point(x0, l0), s.point(x1, l0), s.point(x1, l1), s.point(x0, l1)])


func seg_quad(seg: Dictionary, x0: float, x1: float, l0: float, l1: float) -> PackedVector2Array:
	var a = seg.mid_low
	var u = seg.u
	var v = seg.across
	return PackedVector2Array([a + u * x0 + v * l0, a + u * x1 + v * l0, a + u * x1 + v * l1, a + u * x0 + v * l1])


func segment_blocks(seg: Dictionary, y: float) -> Array:
	var rise = seg.z1 - seg.z0
	if rise <= 0.01:
		return []
	var ranges = []
	var body0 = clamp((y + STEP_TOLERANCE - seg.z0) / rise, 0.0, 1.0) * seg.run
	var body1 = clamp((y + HEADROOM - seg.z0) / rise, 0.0, 1.0) * seg.run
	if body1 - body0 > 0.02:
		ranges.append([body0, body1])
	if seg.z1 >= y - STEP_TOLERANCE and seg.z0 < y - STEP_TOLERANCE:
		var drop = clamp((y - STEP_TOLERANCE - seg.z0) / rise, 0.0, 1.0) * seg.run
		if drop > 0.02:
			ranges.append([0.0, drop])
	var half = seg.width * 0.5 + STAIR_BLOCK_PAD
	var result = []
	for r in ranges:
		result.append(seg_quad(seg, r[0], r[1], -half, half))
	return result


func usable_floors() -> Array:
	var result = []
	for f in floors:
		if f.usable():
			result.append(f.index)
	return result


func max_distance() -> float:
	var best = 0.0
	for f in floors:
		best = max(best, f.max_distance)
	return best


func cell_at(p: Vector2) -> int:
	var x = int(floor((p.x - origin.x) / CELL))
	var y = int(floor((p.y - origin.y) / CELL))
	if x < 0 or y < 0 or x >= width or y >= height:
		return -1
	return y * width + x


func center(idx: int) -> Vector2:
	return origin + Vector2((idx % width) + 0.5, (idx / width) + 0.5) * CELL


func distance_at(f: Floor, p: Vector2) -> float:
	var idx = cell_at(p)
	if idx < 0:
		return INF
	if f.distance[idx] < INF:
		return f.distance[idx]
	var best = INF
	for n in neighbors(idx):
		best = min(best, f.distance[n] + CELL)
	return best


func neighbors(idx: int) -> Array:
	var result = []
	var x = idx % width
	var y = idx / width
	for s in STEPS:
		var nx = x + s.x
		var ny = y + s.y
		if nx >= 0 and ny >= 0 and nx < width and ny < height:
			result.append(ny * width + nx)
	return result


func downhill(f: Floor, idx: int) -> int:
	var best = idx
	var best_distance = f.distance[idx]
	for n in neighbors(idx):
		if f.distance[n] < best_distance:
			best = n
			best_distance = f.distance[n]
	return best


func start_cell(f: Floor, p: Vector2) -> int:
	var idx = cell_at(p)
	if idx < 0:
		return -1
	if f.distance[idx] < INF:
		return idx
	var best = -1
	for n in neighbors(idx):
		if f.distance[n] < INF and (best < 0 or f.distance[n] < f.distance[best]):
			best = n
	return best


func downhill_field(dist: PackedFloat32Array, idx: int) -> int:
	var best = idx
	var best_distance = dist[idx]
	for n in neighbors(idx):
		if dist[n] < best_distance:
			best = n
			best_distance = dist[n]
	return best


func start_cell_field(dist: PackedFloat32Array, p: Vector2) -> int:
	var idx = cell_at(p)
	if idx < 0:
		return -1
	if dist[idx] < INF:
		return idx
	var best = -1
	for n in neighbors(idx):
		if dist[n] < INF and (best < 0 or dist[n] < dist[best]):
			best = n
	return best


func waypoint_with(f: Floor, dist: PackedFloat32Array, exit_arr: PackedByteArray, p: Vector2, cells: int) -> Vector2:
	var idx = start_cell_field(dist, p)
	if idx < 0:
		return p
	if exit_arr[idx] == 1:
		return center(idx)
	var best = downhill_field(dist, idx)
	var current = idx
	for i in cells:
		if exit_arr[current] == 1:
			break
		var next = downhill_field(dist, current)
		if next == current:
			break
		current = next
		if line_clear(f, p, center(current)):
			best = current
	return center(best)


func waypoint(f: Floor, p: Vector2, cells: int) -> Vector2:
	return waypoint_with(f, f.distance, f.exit, p, cells)


func line_clear(f: Floor, a: Vector2, b: Vector2) -> bool:
	var length = a.distance_to(b)
	var steps = max(int(ceil(length / (CELL * 0.5))), 1)
	for s in range(1, steps + 1):
		var t = float(s) / steps
		var idx = cell_at(a.lerp(b, t))
		if idx < 0:
			return false
		if t * length <= LOOSE_START:
			if not f.walkable(idx):
				return false
		elif f.free[idx] == 0:
			return false
	return true


func route(f: Floor, p: Vector2, max_cells := 600) -> PackedVector2Array:
	var points = PackedVector2Array([p])
	var idx = start_cell(f, p)
	if idx < 0:
		return points
	for i in max_cells:
		if f.exit[idx] == 1:
			break
		var next = downhill(f, idx)
		if next == idx:
			break
		idx = next
		if i % 3 == 0:
			points.append(center(idx))
	points.append(center(idx))
	return points


func nearest_exit(f: Floor, p: Vector2) -> Vector2:
	var best = p
	var best_distance = INF
	for e in f.exits:
		if p.distance_to(e) < best_distance:
			best = e
			best_distance = p.distance_to(e)
	return best


func cells_in_polygon(poly: PackedVector2Array, holes := []) -> PackedInt32Array:
	var result = PackedInt32Array()
	if poly.size() < 3:
		return result
	var rect = bounds(poly)
	var x0 = max(int(floor((rect.position.x - origin.x) / CELL)), 0)
	var y0 = max(int(floor((rect.position.y - origin.y) / CELL)), 0)
	var x1 = min(int(ceil((rect.end.x - origin.x) / CELL)), width - 1)
	var y1 = min(int(ceil((rect.end.y - origin.y) / CELL)), height - 1)
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			var idx = y * width + x
			var c = center(idx)
			if not Geometry2D.is_point_in_polygon(c, poly):
				continue
			var in_hole = false
			for hole in holes:
				if Geometry2D.is_point_in_polygon(c, hole):
					in_hole = true
					break
			if not in_hole:
				result.append(idx)
	return result


func cells_on_outline(poly: PackedVector2Array) -> PackedInt32Array:
	var result = PackedInt32Array()
	for i in poly.size():
		var a = poly[i]
		var b = poly[(i + 1) % poly.size()]
		var samples = max(int(ceil(a.distance_to(b) / EDGE_STEP)), 1)
		for s in samples + 1:
			var idx = cell_at(a.lerp(b, float(s) / samples))
			if idx >= 0:
				result.append(idx)
	return result


static func bounds(poly: PackedVector2Array) -> Rect2:
	var rect = Rect2(poly[0], Vector2.ZERO)
	for p in poly:
		rect = rect.expand(p)
	return rect


static func grow(poly: PackedVector2Array, amount: float) -> PackedVector2Array:
	var grown = Geometry2D.offset_polygon(poly, amount, Geometry2D.JOIN_MITER)
	var best = poly
	var best_area = 0.0
	for g in grown:
		var area = bounds(g).get_area()
		if area > best_area:
			best = g
			best_area = area
	return best


static func plan(points) -> PackedVector2Array:
	var pts = PackedVector2Array()
	for p in points:
		pts.append(Vector2(p[0], p[1]))
	return pts


func build_floor(loader, i: int, linked := false) -> Floor:
	var f = Floor.new()
	f.index = i
	f.y = loader.levels[i]
	var n = width * height
	for arr in [f.in_floor, f.raw, f.free, f.exit, f.ceiling_solid, f.blocked_exit_mask, f.nominal_exit]:
		arr.resize(n)
		arr.fill(0)
	f.nominal_distance.resize(n)
	f.nominal_distance.fill(INF)
	f.door_of.resize(n)
	f.door_of.fill(-1)
	f.room_of.resize(n)
	f.room_of.fill(-1)
	f.distance.resize(n)
	f.distance.fill(INF)
	mark_floor_area(loader, f)
	collect_blockers(loader, f, linked)
	var solid = f.blockers
	if linked:
		f.blockers = linked_blockers(f)
		solid = f.blockers.duplicate()
		for s in stairs_touching(i):
			if s.hi == i:
				var opening: PackedVector2Array = s.opening_poly()
				solid.append(s.box())
				for idx in cells_in_polygon(opening):
					f.in_floor[idx] = 0
			else:
				solid.append(quad(s, 0.0, s.x_head, -s.width * 0.5, s.width * 0.5))
				for idx in cells_in_polygon(s.opening_poly()):
					f.ceiling_solid[idx] = 0
	f.physics_blockers = f.blockers.duplicate()
	for poly in solid:
		for idx in cells_in_polygon(poly):
			f.raw[idx] = 1
		for idx in cells_on_outline(poly):
			f.raw[idx] = 1
	if linked:
		for s in stairs_touching(i):
			if s.kind != "plan":
				if s.hi == i:
					fill_slits(f, s, -STAIR_GUARD, s.run, true, false)
				else:
					fill_slits(f, s, 0.0, s.x_head + STAIR_GUARD, false, true)
	mark_clearance(f)
	mark_zones(loader, f)
	collect_doors(loader, f)
	find_rooms(f)
	return f


func zone_level(loader, elevation: float) -> int:
	var best = -1
	var best_gap = ZONE_LEVEL_TOLERANCE
	for i in loader.levels.size():
		var gap = abs(float(loader.levels[i]) - elevation)
		if gap <= best_gap:
			best_gap = gap
			best = i
	return best


func mark_zones(loader, f: Floor) -> void:
	var n = width * height
	f.no_spawn.resize(n)
	f.no_spawn.fill(0)
	f.has_zones = false
	var indoor = PackedByteArray()
	indoor.resize(n)
	indoor.fill(0)
	for piece in loader.pieces("rooms"):
		if not piece is Array or piece.size() < 5 or piece[0].size() < 3:
			continue
		f.has_zones = true
		if zone_level(loader, float(piece[1])) != f.index:
			continue
		var holes = []
		for h in piece[3]:
			holes.append(plan(h))
		var blocked_zone = str(piece[4]) in NON_SPAWN_ZONES
		for idx in cells_in_polygon(plan(piece[0]), holes):
			if blocked_zone:
				f.no_spawn[idx] = 1
			else:
				indoor[idx] = 1
	for idx in n:
		if indoor[idx] == 1:
			f.no_spawn[idx] = 0


func door_opens_to_outside_zone(f: Floor, d) -> bool:
	if not f.has_zones:
		return false
	var side_a = d.center + d.normal * EXTERIOR_PROBE
	var side_b = d.center - d.normal * EXTERIOR_PROBE
	var inside = side_a if in_floor_at(f, side_a) else side_b
	var idx = cell_at(inside)
	if idx >= 0 and f.no_spawn[idx] == 1:
		return true
	idx = cell_at(d.center)
	return idx >= 0 and f.no_spawn[idx] == 1


func mark_floor_area(loader, f: Floor) -> void:
	if area_cache.has(f.index):
		var cached = area_cache[f.index]
		f.in_floor = cached[0].duplicate()
		for hole in cached[1]:
			f.holes.append(hole)
		f.ceiling_solid = cached[2].duplicate()
		return
	for piece in loader.pieces("floors"):
		if loader.level_of(piece[1] + piece[2]) != f.index:
			continue
		var holes = []
		for h in piece[3]:
			holes.append(plan(h))
			if plan(h).size() >= 3:
				f.holes.append(plan(h))
		for idx in cells_in_polygon(plan(piece[0]), holes):
			f.in_floor[idx] = 1
	for piece in loader.pieces("ceilings"):
		if loader.level_of(piece[1]) != f.index:
			continue
		var choles = []
		for h in piece[3]:
			choles.append(plan(h))
		for idx in cells_in_polygon(plan(piece[0]), choles):
			f.ceiling_solid[idx] = 1
	area_cache[f.index] = [f.in_floor.duplicate(), f.holes.duplicate(), f.ceiling_solid.duplicate()]


func overlaps_body(f: Floor, y0: float, y1: float, reach_below := 0.0) -> bool:
	return y1 > f.y + BODY_LOW - reach_below and y0 < f.y + BODY_HIGH


func collect_blockers(loader, f: Floor, linked: bool) -> void:
	for kind in WALL_KINDS:
		for piece in loader.pieces(kind):
			if overlaps_body(f, piece[1], piece[1] + piece[2]) and piece[0].size() >= 3:
				f.blockers.append(plan(piece[0]))
				f.blocker_kinds.append("wall")
	for kind in SHAFT_KINDS:
		for piece in loader.pieces(kind):
			if overlaps_body(f, piece[1], piece[1] + piece[2], BODY_LOW + STAIR_REACH_BELOW) and piece[0].size() >= 3:
				f.blockers.append(grow(plan(piece[0]), STAIR_MARGIN))
				f.blocker_kinds.append("shaft")
	if not linked:
		for stair in loader.pieces("stairs"):
			if overlaps_body(f, stair["z0"], stair["z1"], BODY_LOW + STAIR_REACH_BELOW) and stair["outline"].size() >= 3:
				f.blockers.append(grow(plan(stair["outline"]), STAIR_MARGIN))
				f.blocker_kinds.append("stair")
		return
	for seg in segments:
		if connection_segments.has(seg.id):
			continue
		for poly in segment_blocks(seg, f.y):
			f.blockers.append(poly)
			f.blocker_kinds.append("stair")


func mark_clearance(f: Floor) -> void:
	var reach = int(ceil(CLEARANCE / CELL))
	var ox = PackedInt32Array()
	var oy = PackedInt32Array()
	for dy in range(-reach, reach + 1):
		for dx in range(-reach, reach + 1):
			if Vector2(dx, dy).length() * CELL <= CLEARANCE + 0.0001:
				ox.append(dx)
				oy.append(dy)
	var no: int = ox.size()
	var w: int = width
	var h: int = height
	var n: int = w * h
	var near = PackedByteArray()
	near.resize(n)
	near.fill(0)
	var raw: PackedByteArray = f.raw
	for idx in n:
		if raw[idx] == 0:
			continue
		var x: int = idx % w
		var y: int = idx / w
		for k in no:
			var nx: int = x + ox[k]
			var ny: int = y + oy[k]
			if nx >= 0 and ny >= 0 and nx < w and ny < h:
				near[ny * w + nx] = 1
	var in_floor: PackedByteArray = f.in_floor
	var free = PackedByteArray()
	free.resize(n)
	for idx in n:
		free[idx] = 1 if in_floor[idx] == 1 and near[idx] == 0 else 0
	f.free = free


func door_normal(poly: PackedVector2Array) -> Vector2:
	var longest = Vector2.RIGHT
	for i in poly.size():
		var edge = poly[(i + 1) % poly.size()] - poly[i]
		if edge.length() > longest.length():
			longest = edge
	return longest.normalized().orthogonal()


func in_floor_at(f: Floor, p: Vector2) -> bool:
	var idx = cell_at(p)
	return idx >= 0 and f.in_floor[idx] == 1


func collect_doors(loader, f: Floor) -> void:
	for piece in loader.pieces("doors"):
		if loader.level_of(piece[1] + 0.01) != f.index or abs(piece[1] - f.y) > 0.3:
			continue
		var poly = plan(piece[0])
		if poly.size() < 3:
			continue
		var middle = Vector2.ZERO
		for p in poly:
			middle += p
		middle /= poly.size()
		var duplicate = false
		for d in f.doors:
			if d.center.distance_to(middle) < DOOR_MERGE:
				duplicate = true
				break
		if duplicate:
			continue
		var normal = door_normal(poly)
		var side_a = in_floor_at(f, middle + normal * EXTERIOR_PROBE)
		var side_b = in_floor_at(f, middle - normal * EXTERIOR_PROBE)
		var id = f.doors.size()
		f.doors.append({"id": id, "poly": poly, "center": middle, "normal": normal, "rooms": [], "cells": 0,
			"exterior": f.index == ground and side_a != side_b})
		if f.doors[id].exterior and door_opens_to_outside_zone(f, f.doors[id]):
			f.doors[id].exterior = false
		for idx in cells_in_polygon(grow(poly, DOOR_REACH)):
			if f.walkable(idx) and f.door_of[idx] < 0:
				f.door_of[idx] = id
				f.doors[id].cells += 1


func find_rooms(f: Floor) -> void:
	var w: int = width
	var h: int = height
	var n: int = w * h
	var in_floor: PackedByteArray = f.in_floor
	var raw: PackedByteArray = f.raw
	var door_of: PackedInt32Array = f.door_of
	var room_of: PackedInt32Array = f.room_of
	var open = PackedByteArray()
	open.resize(n)
	for idx in n:
		open[idx] = 1 if in_floor[idx] == 1 and raw[idx] == 0 and door_of[idx] < 0 else 0
	var queue = PackedInt32Array()
	queue.resize(n)
	for start in n:
		if open[start] == 0 or room_of[start] >= 0:
			continue
		var id: int = f.rooms.size()
		room_of[start] = id
		queue[0] = start
		var tail: int = 1
		var head: int = 0
		while head < tail:
			var idx: int = queue[head]
			head += 1
			var x: int = idx % w
			var y: int = idx / w
			if x + 1 < w:
				var m: int = idx + 1
				if open[m] == 1 and room_of[m] < 0:
					room_of[m] = id
					queue[tail] = m
					tail += 1
			if x > 0:
				var m: int = idx - 1
				if open[m] == 1 and room_of[m] < 0:
					room_of[m] = id
					queue[tail] = m
					tail += 1
			if y + 1 < h:
				var m: int = idx + w
				if open[m] == 1 and room_of[m] < 0:
					room_of[m] = id
					queue[tail] = m
					tail += 1
			if y > 0:
				var m: int = idx - w
				if open[m] == 1 and room_of[m] < 0:
					room_of[m] = id
					queue[tail] = m
					tail += 1
		f.rooms.append({"id": id, "cells": queue.slice(0, tail), "best": INF, "doors": [], "spawn": [], "center": Vector2.ZERO})
	for room in f.rooms:
		if room.cells.size() < MIN_ROOM_CELLS:
			for idx in room.cells:
				room_of[idx] = -2
	f.room_of = room_of
	for idx in n:
		var d: int = door_of[idx]
		if d < 0:
			continue
		for m in neighbors(idx):
			var r: int = room_of[m]
			if r >= 0 and not r in f.doors[d].rooms:
				f.doors[d].rooms.append(r)
				f.rooms[r].doors.append(d)


func flood_exit(f: Floor, start: int) -> PackedInt32Array:
	var reached = {start: 0.0}
	var frontier = [start]
	var cells = PackedInt32Array()
	while not frontier.is_empty():
		var idx = frontier.pop_front()
		if not idx in cells:
			cells.append(idx)
		for n in neighbors(idx):
			if not f.walkable(n):
				continue
			var cost = reached[idx] + center(idx).distance_to(center(n))
			if cost <= EXIT_RADIUS and cost < reached.get(n, INF):
				reached[n] = cost
				frontier.append(n)
	return cells


func nearest_walkable(f: Floor, p: Vector2) -> int:
	var best = -1
	var best_score = INF
	var reach = int(ceil(EXIT_SEARCH / CELL))
	var middle = cell_at(p)
	if middle < 0:
		return -1
	var mx = middle % width
	var my = middle / width
	var labelled = f.component.size() == width * height and f.main_component >= 0
	for dy in range(-reach, reach + 1):
		for dx in range(-reach, reach + 1):
			var x = mx + dx
			var y = my + dy
			if x < 0 or y < 0 or x >= width or y >= height:
				continue
			var idx = y * width + x
			if not f.walkable(idx):
				continue
			var gap = center(idx).distance_to(p)
			if gap > EXIT_SEARCH:
				continue
			var score = gap + (0.0 if f.free[idx] == 1 else 1.0)
			if labelled and f.component[idx] != f.main_component:
				score += 2.0
			if score < best_score:
				best = idx
				best_score = score
	return best


func setup_exits(loader) -> void:
	for f in floors:
		f.exits = []
		f.exit_cells = []
		f.targets = []
		f.synthetic_exits = []
		f.synthetic_normals = []
		f.blocked_exits = []
		if multifloor and f.index != ground:
			f.exit_rule = "stairs up" if f.index < ground else "stairs down"
		elif f.index == ground:
			for d in f.doors:
				if not d.exterior:
					continue
				var cells = PackedInt32Array()
				for idx in width * height:
					if f.door_of[idx] == d.id:
						cells.append(idx)
				if cells.is_empty():
					continue
				f.exits.append(d.center)
				f.exit_cells.append(grow_exit(f, cells))
			var doors_found = not f.exits.is_empty()
			var covered = {}
			for cells in f.exit_cells:
				for idx in cells:
					if f.component[idx] >= 0:
						covered[f.component[idx]] = true
			for comp in significant_components(f):
				if not covered.has(comp):
					add_synthetic_exit(f, comp)
			if f.synthetic_exits.is_empty():
				f.exit_rule = "exterior door" if doors_found else "none"
			else:
				f.exit_rule = "exterior door + synthetic exit" if doors_found else "synthetic exit"
		else:
			stair_access(loader, f)
			if f.exits.is_empty() and f.main_component >= 0:
				add_synthetic_exit(f, f.main_component)
		f.all_exits = f.exits.duplicate()
		f.all_exit_cells = f.exit_cells.duplicate()


func grow_exit(f: Floor, cells: PackedInt32Array) -> PackedInt32Array:
	var reached = {}
	var queue = []
	for idx in cells:
		reached[idx] = 0.0
		queue.append(idx)
	var head = 0
	while head < queue.size():
		var idx = queue[head]
		head += 1
		for n in neighbors(idx):
			if not f.walkable(n):
				continue
			var cost = reached[idx] + center(idx).distance_to(center(n))
			if cost <= EXIT_GROW and cost < reached.get(n, INF):
				reached[n] = cost
				queue.append(n)
	var result = PackedInt32Array()
	for idx in reached:
		result.append(idx)
	return result


func stair_access(loader, f: Floor) -> void:
	f.exit_rule = "stair access"
	var feet = []
	for piece in loader.pieces("stairs"):
		if abs(float(piece["z0"]) - f.y) > LEVEL_MATCH:
			continue
		var low = plan(piece["low"])
		var high = plan(piece["high"])
		var a = (low[0] + low[1]) / 2
		var b = (high[0] + high[1]) / 2
		feet.append(a - (b - a).normalized() * STAIR_FOOT)
	for s in stairs:
		if s.lo == f.index:
			feet.append(s.mid_low - s.u * STAIR_FOOT)
		elif s.hi == f.index:
			feet.append(s.mid_high + s.u * STAIR_FOOT)
	for foot in feet:
		var start = nearest_walkable(f, foot)
		if start < 0:
			continue
		f.exits.append(center(start))
		f.exit_cells.append(flood_exit(f, start))


func exterior_mask(f: Floor) -> PackedByteArray:
	var outside = PackedByteArray()
	outside.resize(width * height)
	outside.fill(0)
	var queue = PackedInt32Array()
	for x in width:
		for y in [0, height - 1]:
			var idx = y * width + x
			if f.in_floor[idx] == 0 and outside[idx] == 0:
				outside[idx] = 1
				queue.append(idx)
	for y in height:
		for x in [0, width - 1]:
			var idx = y * width + x
			if f.in_floor[idx] == 0 and outside[idx] == 0:
				outside[idx] = 1
				queue.append(idx)
	var head: int = 0
	var w: int = width
	var h: int = height
	var in_floor: PackedByteArray = f.in_floor
	while head < queue.size():
		var idx: int = queue[head]
		head += 1
		var x: int = idx % w
		var y: int = idx / w
		for k in 4:
			var nx: int = x + (1 if k == 0 else -1 if k == 1 else 0)
			var ny: int = y + (1 if k == 2 else -1 if k == 3 else 0)
			if nx < 0 or ny < 0 or nx >= w or ny >= h:
				continue
			var m: int = ny * w + nx
			if outside[m] == 0 and in_floor[m] == 0:
				outside[m] = 1
				queue.append(m)
	return outside


func outward_direction(outside: PackedByteArray, p: Vector2, reach := BOUNDARY_REACH) -> Vector2:
	var total = Vector2.ZERO
	for k in 16:
		var dir = Vector2.RIGHT.rotated(TAU * k / 16)
		var d = CELL
		while d <= reach:
			var idx = cell_at(p + dir * d)
			if idx >= 0 and outside[idx] == 1:
				total += dir / d
				break
			d += CELL
	return total.normalized() if total.length() > 0.001 else Vector2.ZERO


func add_synthetic_exit(f: Floor, comp: int) -> void:
	var outside = exterior_mask(f)
	var best = pick_synthetic_exit(f, comp, true)
	if best < 0:
		best = pick_synthetic_exit(f, comp, false)
	if best < 0:
		return
	var spot = center(best)
	var cells = PackedInt32Array()
	for idx in cells_in_polygon(square(spot, SYNTH_EXIT_HALF + CELL)):
		if f.walkable(idx) and center(idx).distance_to(spot) <= SYNTH_EXIT_HALF:
			cells.append(idx)
	if cells.is_empty():
		cells.append(best)
	f.exits.append(spot)
	f.exit_cells.append(cells)
	f.synthetic_exits.append(spot)
	f.synthetic_normals.append(outward_direction(outside, spot, reach_used))


var reach_used := BOUNDARY_REACH


func pick_synthetic_exit(f: Floor, comp: int, indoor_only: bool) -> int:
	var outside = exterior_mask(f)
	var feet = []
	for s in stairs:
		if s.lo == f.index:
			feet.append(s.foot_point if s.foot_cell >= 0 else s.mid_low)
		if s.hi == f.index:
			feet.append(s.top_point if s.top_cell >= 0 else s.mid_high)
	for seg in segments:
		if seg.lo == f.index:
			feet.append(seg.mid_low)
	var middle = Vector2.ZERO
	var count = 0
	for idx in width * height:
		if f.component[idx] == comp:
			middle += center(idx)
			count += 1
	if count == 0:
		return -1
	middle /= count
	var best = -1
	var best_score = -INF
	var reach = BOUNDARY_REACH
	while best < 0 and reach <= BOUNDARY_REACH * 16.0:
		for idx in width * height:
			if f.component[idx] != comp or f.free[idx] == 0:
				continue
			if indoor_only and f.no_spawn[idx] == 1:
				continue
			var p = center(idx)
			var dir = outward_direction(outside, p, reach)
			if dir == Vector2.ZERO:
				continue
			var score = synthetic_score(f, idx, p, feet, middle)
			if score > best_score:
				best_score = score
				best = idx
		reach *= 2.0
	reach_used = reach / 2.0 if best >= 0 else reach
	return best


func synthetic_score(f: Floor, idx: int, p: Vector2, feet: Array, middle: Vector2) -> float:
	var score = 0.0
	if feet.is_empty():
		score = p.distance_to(middle)
	else:
		score = INF
		for foot in feet:
			score = min(score, p.distance_to(foot))
		score = min(score, SYNTH_EXIT_FAR)
	var room = f.room_of[idx]
	if room >= 0 and f.rooms[room].cells.size() >= EXIT_ROOM_CELLS:
		score += 100.0
	elif f.door_of[idx] >= 0:
		score += 50.0
	score -= 0.01 * p.distance_to(middle)
	return score


func square(p: Vector2, half: float) -> PackedVector2Array:
	return PackedVector2Array([p + Vector2(-half, -half), p + Vector2(half, -half), p + Vector2(half, half), p + Vector2(-half, half)])


func exit_component(f: Floor, cells: PackedInt32Array) -> int:
	var counts = {}
	for idx in cells:
		var c = f.component[idx] if f.component.size() == width * height else -1
		if c >= 0:
			counts[c] = counts.get(c, 0) + 1
	var best = -1
	var best_count = 0
	for c in counts:
		if counts[c] > best_count:
			best = c
			best_count = counts[c]
	return best


func apply_blocked_indices(indices: Array) -> Dictionary:
	if floors.is_empty():
		return {"ok": false, "blocked": []}
	var g = floors[ground]
	var n = g.all_exits.size()
	var clean = []
	for raw in indices:
		var idx := int(raw)
		if idx >= 0 and idx < n and not idx in clean:
			clean.append(idx)
	if n > 1 and clean.size() >= n:
		clean.pop_back()
	if n <= 1:
		clean.clear()
	clean.sort()
	g.blocked_indices = clean
	g.blocked_exits = []
	g.blocked_exit_mask.fill(0)
	var open_exits = []
	var open_cells = []
	for i in n:
		if i in clean:
			g.blocked_exits.append(g.all_exits[i])
			for cell_idx in g.all_exit_cells[i]:
				g.blocked_exit_mask[cell_idx] = 1
		else:
			open_exits.append(g.all_exits[i])
			open_cells.append(g.all_exit_cells[i])
	g.exits = open_exits
	g.exit_cells = open_cells
	solve_nominal_ground()
	solve_distances()
	return {"ok": true, "blocked": g.blocked_indices.duplicate(), "open": g.exits.size(), "total": n}


func toggle_exit_blocked(exit_index: int) -> Dictionary:
	if floors.is_empty():
		return {"ok": false, "blocked": []}
	var g = floors[ground]
	var next = g.blocked_indices.duplicate()
	if exit_index in next:
		next.erase(exit_index)
	else:
		if g.all_exits.size() <= 1 or next.size() + 1 >= g.all_exits.size():
			return {"ok": false, "blocked": g.blocked_indices.duplicate(), "reason": "At least one exit must remain open"}
		next.append(exit_index)
	return apply_blocked_indices(next)


func solve_nominal_ground() -> void:
	if floors.is_empty():
		return
	var g = floors[ground]
	var saved_exit: PackedByteArray = g.exit.duplicate()
	var saved_dist: PackedFloat32Array = g.distance.duplicate()
	g.exit.fill(0)
	g.nominal_exit.fill(0)
	for cells in g.all_exit_cells:
		for idx in cells:
			g.exit[idx] = 1
			g.nominal_exit[idx] = 1
	compute_distance(g, {})
	g.nominal_distance = g.distance.duplicate()
	g.exit = saved_exit
	g.distance = saved_dist


func roll_blocked_exits(rng: RandomNumberGenerator, enabled: bool) -> void:
	if floors.is_empty():
		return
	var g = floors[ground]
	var n = g.all_exits.size()
	var blocked = []
	if enabled and n > 1:
		var groups = {}
		for i in n:
			var c = exit_component(g, g.all_exit_cells[i])
			if not groups.has(c):
				groups[c] = []
			groups[c].append(i)
		var blockable = []
		for c in groups:
			var members: Array = groups[c].duplicate()
			if members.size() < 2:
				continue
			for i in range(members.size() - 1, 0, -1):
				var j = rng.randi_range(0, i)
				var t = members[i]
				members[i] = members[j]
				members[j] = t
			blockable.append_array(members.slice(0, members.size() - 1))
		if not blockable.is_empty():
			for i in range(blockable.size() - 1, 0, -1):
				var j = rng.randi_range(0, i)
				var t = blockable[i]
				blockable[i] = blockable[j]
				blockable[j] = t
			var k = rng.randi_range(1, blockable.size())
			blocked = blockable.slice(0, k)
	apply_blocked_indices(blocked)


func solve_distances() -> void:
	for i in solve_order():
		solve_floor(floors[i])


func solve_floor(f: Floor) -> void:
	f.exit.fill(0)
	f.distance.fill(INF)
	for cells in f.exit_cells:
		for idx in cells:
			f.exit[idx] = 1
	if multifloor and f.index != ground:
		f.targets = []
	else:
		f.targets = f.exits.duplicate()
	var seeds = stair_seeds(f)
	if multifloor and f.index != ground:
		for s in f.stairs_out:
			if s.d_foot < INF:
				f.targets.append(s.src_point())
	compute_distance(f, seeds)
	summarize_rooms(f)


func compute_distance(f: Floor, seeds := {}) -> void:
	var w: int = width
	var h: int = height
	var n: int = w * h
	var in_floor: PackedByteArray = f.in_floor
	var raw: PackedByteArray = f.raw
	var free: PackedByteArray = f.free
	var exit: PackedByteArray = f.exit
	var blocked: PackedByteArray = f.object_block
	var has_blocked: bool = not blocked.is_empty()
	var dist: PackedFloat32Array = f.distance
	var walk = PackedByteArray()
	walk.resize(n)
	for idx in n:
		walk[idx] = 1 if in_floor[idx] == 1 and raw[idx] == 0 else 0
	var keys = PackedFloat32Array()
	var values = PackedInt32Array()
	var size: int = 0
	var pending = []
	for idx in seeds:
		if walk[idx] == 1 and seeds[idx] < dist[idx]:
			dist[idx] = seeds[idx]
			pending.append([seeds[idx], idx])
	for idx in n:
		if exit[idx] == 1 and not (has_blocked and blocked[idx] == 1):
			dist[idx] = 0.0
			pending.append([0.0, idx])
	keys.resize(max(pending.size(), 16))
	values.resize(max(pending.size(), 16))
	for entry in pending:
		var key: float = entry[0]
		keys[size] = key
		values[size] = entry[1]
		var i: int = size
		size += 1
		var stored: float = keys[i]
		while i > 0:
			var parent: int = (i - 1) >> 1
			if keys[parent] <= stored:
				break
			keys[i] = keys[parent]
			values[i] = values[parent]
			keys[parent] = stored
			values[parent] = entry[1]
			i = parent
	var sx = PackedInt32Array([1, -1, 0, 0, 1, 1, -1, -1])
	var sy = PackedInt32Array([0, 0, 1, -1, 1, -1, 1, -1])
	var straight: float = CELL * 1.0
	var diag: float = CELL * SQRT2
	while size > 0:
		var top_key: float = keys[0]
		var idx: int = values[0]
		var last: int = size - 1
		keys[0] = keys[last]
		values[0] = values[last]
		size = last
		var i: int = 0
		while true:
			var smallest: int = i
			var left: int = 2 * i + 1
			var right: int = left + 1
			if left < last and keys[left] < keys[smallest]:
				smallest = left
			if right < last and keys[right] < keys[smallest]:
				smallest = right
			if smallest == i:
				break
			var tk: float = keys[i]
			keys[i] = keys[smallest]
			keys[smallest] = tk
			var tv: int = values[i]
			values[i] = values[smallest]
			values[smallest] = tv
			i = smallest
		if top_key > dist[idx]:
			continue
		var x: int = idx % w
		var y: int = idx / w
		for k in 8:
			var ddx: int = sx[k]
			var ddy: int = sy[k]
			var nx: int = x + ddx
			var ny: int = y + ddy
			if nx < 0 or ny < 0 or nx >= w or ny >= h:
				continue
			var m: int = ny * w + nx
			if walk[m] == 0:
				continue
			var diagonal: bool = k >= 4
			if diagonal and not (walk[y * w + nx] == 1 and walk[ny * w + x] == 1):
				continue
			var step: float = (diag if diagonal else straight) * (1.0 if free[m] == 1 else NEAR_WALL_COST)
			var candidate: float = dist[idx] + step
			if candidate < dist[m] - RELAX_EPSILON:
				dist[m] = candidate
				if size >= keys.size():
					keys.resize(keys.size() * 2)
					values.resize(values.size() * 2)
				keys[size] = candidate
				values[size] = m
				var j: int = size
				size += 1
				var stored: float = keys[j]
				while j > 0:
					var parent: int = (j - 1) >> 1
					if keys[parent] <= stored:
						break
					keys[j] = keys[parent]
					values[j] = values[parent]
					keys[parent] = stored
					values[parent] = m
					j = parent
	f.distance = dist


func summarize_rooms(f: Floor) -> void:
	f.max_distance = 0.0
	f.min_distance = INF
	f.spawn_count = 0
	for room in f.rooms:
		var spawn = []
		var total = Vector2.ZERO
		room.best = INF
		for idx in room.cells:
			total += center(idx)
			var d = f.distance[idx]
			room.best = min(room.best, d)
			if d < INF and f.free[idx] == 1 and f.exit[idx] == 0 and f.room_of[idx] >= 0 and f.no_spawn[idx] == 0:
				spawn.append(idx)
		room.center = total / max(room.cells.size(), 1)
		spawn.sort_custom(func(a, b): return f.distance[a] < f.distance[b])
		room.spawn = spawn
		f.spawn_count += spawn.size()
		if not spawn.is_empty():
			f.max_distance = max(f.max_distance, f.distance[spawn[-1]])
			f.min_distance = min(f.min_distance, f.distance[spawn[0]])


func pick_spawn(f: Floor, max_distance: float, min_distance: float, rng: RandomNumberGenerator) -> int:
	var candidates = []
	for room in f.rooms:
		if not room.spawn.is_empty() and f.distance[room.spawn[0]] <= max_distance:
			candidates.append(room)
	if candidates.is_empty():
		return -1
	var room = candidates[rng.randi() % candidates.size()]
	var spawn: Array = room.spawn
	var upper = count_within(f, spawn, max_distance)
	var lower = count_within(f, spawn, min_distance)
	if lower >= upper:
		lower = 0
	return spawn[rng.randi_range(lower, upper - 1)]


func count_within(f: Floor, spawn: Array, limit: float) -> int:
	var lo = 0
	var hi = spawn.size()
	while lo < hi:
		var mid = (lo + hi) >> 1
		if f.distance[spawn[mid]] <= limit:
			lo = mid + 1
		else:
			hi = mid
	return lo


func spawn_cell_ok(f: Floor, p: Vector2) -> bool:
	var idx = cell_at(p)
	return idx >= 0 and f.walkable(idx) and f.distance[idx] < INF and f.exit[idx] == 0 and f.no_spawn[idx] == 0


func routes_down(f: Floor) -> bool:
	if not multifloor or f.index == ground:
		return not f.exits.is_empty()
	for s in f.stairs_out:
		if s.d_foot < INF:
			return true
	return false


func describe() -> String:
	var lines = ["mode: %s, connecting stairs %d, data stair segments %d" % [mode_note, stairs.size(), segments.size()]]
	for s in stairs:
		lines.append("stair %d (%s) floor %d -> %d run %.2f m slope %.2f m width %.2f m foot distance %.1f top distance %.1f" % [
			s.index, s.kind, s.lo + 1, s.hi + 1, s.run, s.slope, s.width, s.d_foot, s.top_distance()])
	for note in connection_notes:
		lines.append("note: %s" % note)
	for f in floors:
		var exterior = 0
		for d in f.doors:
			if d.exterior:
				exterior += 1
		var real_rooms = 0
		for r in f.rooms:
			if r.cells.size() >= MIN_ROOM_CELLS:
				real_rooms += 1
		lines.append("floor %d y=%.2f rooms=%d doors=%d exterior_doors=%d exits=%d synthetic=%d blocked=%d targets=%d rule=%s spawn_cells=%d max_distance=%.1f route_down=%s" % [
			f.index + 1, f.y, real_rooms, f.doors.size(), exterior, f.exits.size(), f.synthetic_exits.size(), f.blocked_exits.size(),
			f.targets.size(), f.exit_rule, f.spawn_count, f.max_distance, "yes" if routes_down(f) and f.usable() else "NO"])
	return "\n".join(lines)


static func object_polygon(center_point: Vector3, size: Vector3, rot: float) -> PackedVector2Array:
	var half = Vector2(size.x, size.z) * 0.5
	var c = Vector2(center_point.x, center_point.z)
	var poly = PackedVector2Array()
	for corner in [Vector2(-half.x, -half.y), Vector2(half.x, -half.y), half, Vector2(-half.x, half.y)]:
		poly.append(c + corner.rotated(-rot))
	return poly


func object_floors(center_point: Vector3, size: Vector3) -> Array:
	var y0 = center_point.y - size.y * 0.5
	var y1 = center_point.y + size.y * 0.5
	var result = []
	for f in floors:
		if overlaps_body(f, y0, y1):
			result.append(f.index)
	return result


func set_objects(objects: Array) -> Dictionary:
	var started = Time.get_ticks_msec()
	object_list = objects.duplicate()
	var wanted = {}
	hazard_cells = {}
	for block in hazard_blocks:
		var fi := int(block.get("floor", -1))
		var hpoly: PackedVector2Array = block.get("poly", PackedVector2Array())
		if fi < 0 or fi >= floors.size() or hpoly.size() < 3:
			continue
		var hcells = cells_in_polygon(hpoly)
		hcells.append_array(cells_on_outline(hpoly))
		if not wanted.has(fi):
			wanted[fi] = {}
		if not hazard_cells.has(fi):
			hazard_cells[fi] = {}
		for idx in hcells:
			wanted[fi][idx] = true
			hazard_cells[fi][idx] = true
	for o in objects:
		if str(o.get("kind", "box")) == "exit_sign":
			continue
		var poly = object_polygon(o.pos, o.size, o.rot)
		var cells = cells_in_polygon(poly)
		cells.append_array(cells_on_outline(poly))
		for fi in object_floors(o.pos, o.size):
			if not wanted.has(fi):
				wanted[fi] = {}
			var bucket: Dictionary = wanted[fi]
			for idx in cells:
				bucket[idx] = true
	var changed = []
	for f in floors:
		var cells = PackedInt32Array(wanted.get(f.index, {}).keys())
		cells.sort()
		var before: PackedInt32Array = object_cells.get(f.index, PackedInt32Array())
		if cells == before:
			continue
		apply_object_cells(f, cells)
		changed.append(f.index)
	if not changed.is_empty():
		refresh_distances(changed)
		field_cache = {}
		astar_cache = {}
		hazard_revision += 1
	object_msec = Time.get_ticks_msec() - started
	var counts = {}
	for fi in object_cells:
		counts[fi] = object_cells[fi].size()
	return {"changed": changed, "cells": counts, "msec": object_msec}


func apply_object_cells(f: Floor, cells: PackedInt32Array) -> void:
	if not base_raw.has(f.index):
		base_raw[f.index] = f.raw.duplicate()
		base_free[f.index] = f.free.duplicate()
	var raw: PackedByteArray = base_raw[f.index].duplicate()
	var free: PackedByteArray = base_free[f.index].duplicate()
	var blocked = PackedByteArray()
	if not cells.is_empty():
		var reach = int(ceil(CLEARANCE / CELL))
		var ox = PackedInt32Array()
		var oy = PackedInt32Array()
		for dy in range(-reach, reach + 1):
			for dx in range(-reach, reach + 1):
				if Vector2(dx, dy).length() * CELL <= CLEARANCE + 0.0001:
					ox.append(dx)
					oy.append(dy)
		var w: int = width
		var h: int = height
		blocked.resize(raw.size())
		blocked.fill(0)
		for idx in cells:
			raw[idx] = 1
			blocked[idx] = 1
			var x: int = idx % w
			var y: int = idx / w
			for k in ox.size():
				var nx: int = x + ox[k]
				var ny: int = y + oy[k]
				if nx >= 0 and ny >= 0 and nx < w and ny < h:
					free[ny * w + nx] = 0
	f.raw = raw
	f.free = free
	f.object_block = blocked
	if cells.is_empty():
		object_cells.erase(f.index)
	else:
		object_cells[f.index] = cells


func refresh_distances(changed: Array) -> void:
	var dirty = {}
	for i in changed:
		dirty[i] = true
	for i in solve_order():
		var f = floors[i]
		var redo = dirty.has(i)
		if not redo and multifloor:
			for s in f.stairs_out:
				if dirty.has(s.dst()) and stair_seed_changed(s):
					redo = true
					break
		if redo:
			dirty[i] = true
			solve_floor(f)


func stair_seed_changed(s: Stair) -> bool:
	var dst: Floor = floors[s.dst()]
	var foot: float = dst.distance[s.dst_cell()] if s.dst_cell() >= 0 else INF
	if not is_equal_approx(foot, s.d_foot) and not (foot == INF and s.d_foot == INF):
		return true
	if foot == INF:
		return false
	var at_zero := distance_at(dst, s.dst_mid())
	var base := at_zero if at_zero < INF else foot + s.foot
	return not is_equal_approx(base, s.d_base)


func object_blocked(f: Floor, idx: int) -> bool:
	return idx >= 0 and not f.object_block.is_empty() and f.object_block[idx] == 1


func set_hazard_blocks(blocks: Array) -> Dictionary:
	hazard_blocks = []
	for b in blocks:
		if b is Dictionary and b.has("poly") and b.has("floor"):
			hazard_blocks.append({"floor": int(b.floor), "poly": b.poly})
	return set_objects(object_list)


func hazard_blocked(f: Floor, idx: int) -> bool:
	return idx >= 0 and hazard_cells.has(f.index) and hazard_cells[f.index].has(idx)


func hazard_cell_count() -> int:
	var total := 0
	for fi in hazard_cells:
		total += hazard_cells[fi].size()
	return total


func set_flooded(indices: Array) -> bool:
	var next := {}
	for raw_i in indices:
		var fi := int(raw_i)
		if fi >= 0 and fi < floors.size():
			next[fi] = true
	if next.keys() == flooded.keys():
		return false
	flooded = next
	return true


func is_flooded(floor_index: int) -> bool:
	return flooded.has(floor_index)


func exits_available(floor_index: int) -> bool:
	return not flooded.has(floor_index)


func seed_field(f: Floor, seeds: PackedInt32Array) -> Dictionary:
	var n: int = width * height
	var mask := PackedByteArray()
	mask.resize(n)
	mask.fill(0)
	for idx in seeds:
		if idx >= 0 and idx < n and f.walkable(idx):
			mask[idx] = 1
	var saved_exit: PackedByteArray = f.exit
	var saved_dist: PackedFloat32Array = f.distance
	var dist := PackedFloat32Array()
	dist.resize(n)
	dist.fill(INF)
	f.exit = mask
	f.distance = dist
	compute_distance(f, {})
	var result: PackedFloat32Array = f.distance
	f.exit = saved_exit
	f.distance = saved_dist
	return {"dist": result, "mask": mask}


func refuge_field(floor_index: int) -> Dictionary:
	var key := "refuge:%d" % floor_index
	if field_cache.has(key):
		return field_cache[key]
	var out := {}
	if floor_index >= 0 and floor_index < floors.size():
		var f: Floor = floors[floor_index]
		var seeds := PackedInt32Array()
		for s in f.stairs_up:
			for idx in cells_in_polygon(quad(s, -s.reach, 0.0, -s.opening(), s.opening())):
				if f.walkable(idx):
					seeds.append(idx)
		if not seeds.is_empty():
			out = seed_field(f, seeds)
	field_cache[key] = out
	return out


func refuge_distance(floor_index: int, p: Vector2) -> float:
	var fld := refuge_field(floor_index)
	if fld.is_empty():
		return INF
	var idx := start_cell_field(fld.dist, p)
	return float(fld.dist[idx]) if idx >= 0 else INF


func refuge_waypoint(floor_index: int, p: Vector2, cells: int) -> Vector2:
	if floor_index < 0 or floor_index >= floors.size():
		return p
	var f: Floor = floors[floor_index]
	for s in f.stairs_up:
		if s.in_band(p, floor_index, STAIR_BAND_REACH, 0.1):
			return s.point(0.8, 0.0)
	var fld := refuge_field(floor_index)
	if fld.is_empty():
		return p
	return waypoint_with(f, fld.dist, fld.mask, p, cells)


func points_field(floor_index: int, key: String, points: Array, radius: float) -> Dictionary:
	var cache_key := "%s:%d" % [key, floor_index]
	if field_cache.has(cache_key):
		return field_cache[cache_key]
	var out := {}
	if floor_index >= 0 and floor_index < floors.size() and not points.is_empty():
		var f: Floor = floors[floor_index]
		var seeds := PackedInt32Array()
		var reach := int(ceil(radius / CELL))
		for pt in points:
			var c := cell_at(pt)
			if c < 0:
				continue
			var cx := c % width
			var cy := c / width
			for dy in range(-reach, reach + 1):
				for dx in range(-reach, reach + 1):
					var x := cx + dx
					var y := cy + dy
					if x < 0 or y < 0 or x >= width or y >= height:
						continue
					var idx := y * width + x
					if f.walkable(idx) and center(idx).distance_to(pt) <= radius:
						seeds.append(idx)
		if not seeds.is_empty():
			out = seed_field(f, seeds)
	field_cache[cache_key] = out
	return out


func field_distance(fld: Dictionary, p: Vector2) -> float:
	if fld.is_empty():
		return INF
	var idx := start_cell_field(fld.dist, p)
	return float(fld.dist[idx]) if idx >= 0 else INF


func field_waypoint(floor_index: int, fld: Dictionary, p: Vector2, cells: int) -> Vector2:
	if fld.is_empty() or floor_index < 0 or floor_index >= floors.size():
		return p
	return waypoint_with(floors[floor_index], fld.dist, fld.mask, p, cells)


func sight_clear(f: Floor, a: Vector2, b: Vector2) -> bool:
	var length := a.distance_to(b)
	var steps: int = maxi(int(ceil(length / (CELL * 0.5))), 1)
	for s in range(1, steps + 1):
		var idx := cell_at(a.lerp(b, float(s) / float(steps)))
		if idx < 0 or not f.walkable(idx):
			return false
	return true


func random_free_cell(f: Floor, rng: RandomNumberGenerator, near := Vector2.INF, reach := 0.0) -> int:
	for attempt in 64:
		var p: Vector2
		if near.is_finite() and reach > 0.0:
			p = near + Vector2(rng.randf_range(-reach, reach), rng.randf_range(-reach, reach))
		else:
			p = origin + Vector2(rng.randf() * width, rng.randf() * height) * CELL
		var idx := cell_at(p)
		if idx >= 0 and f.free[idx] == 1 and f.main_cell(idx) and not hazard_blocked(f, idx):
			return idx
	return -1


func floor_astar(floor_index: int) -> AStarGrid2D:
	if astar_cache.has(floor_index):
		return astar_cache[floor_index]
	var grid := AStarGrid2D.new()
	grid.region = Rect2i(0, 0, width, height)
	grid.cell_size = Vector2(CELL, CELL)
	grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	grid.default_compute_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	grid.default_estimate_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	grid.update()
	var f: Floor = floors[floor_index]
	var free_arr: PackedByteArray = f.free
	for y in height:
		var row := y * width
		var run_start := -1
		for x in width + 1:
			var solid: bool = x < width and free_arr[row + x] == 0
			if solid and run_start < 0:
				run_start = x
			elif not solid and run_start >= 0:
				grid.fill_solid_region(Rect2i(run_start, y, x - run_start, 1), true)
				run_start = -1
	astar_cache[floor_index] = grid
	return grid


func open_cell_near(f: Floor, p: Vector2) -> int:
	var idx := cell_at(p)
	if idx >= 0 and f.free[idx] == 1:
		return idx
	var best := -1
	var best_d := INF
	var reach := int(ceil(1.2 / CELL))
	if idx < 0:
		return -1
	var cx := idx % width
	var cy := idx / width
	for dy in range(-reach, reach + 1):
		for dx in range(-reach, reach + 1):
			var x := cx + dx
			var y := cy + dy
			if x < 0 or y < 0 or x >= width or y >= height:
				continue
			var m := y * width + x
			if f.free[m] == 1:
				var d := center(m).distance_squared_to(p)
				if d < best_d:
					best_d = d
					best = m
	return best


func grid_path(floor_index: int, from: Vector2, to: Vector2) -> PackedVector2Array:
	var out := PackedVector2Array()
	if floor_index < 0 or floor_index >= floors.size():
		return out
	var f: Floor = floors[floor_index]
	var a := open_cell_near(f, from)
	var b := open_cell_near(f, to)
	if a < 0 or b < 0:
		return out
	var grid := floor_astar(floor_index)
	var ids := grid.get_id_path(Vector2i(a % width, a / width), Vector2i(b % width, b / width))
	for k in range(1, ids.size()):
		if k % 2 == 0 or k == ids.size() - 1:
			out.append(center(ids[k].y * width + ids[k].x))
	return out


func window_points(loader, max_floor := 1) -> Dictionary:
	var result := {}
	var limit := mini(max_floor, floors.size() - 1)
	for fi in range(0, limit + 1):
		result[fi] = []
	if loader != null:
		for piece in loader.pieces("windows"):
			var fi: int = loader.piece_level("windows", piece)
			if fi < 0 or fi > limit:
				continue
			var poly := plan(piece[0])
			if poly.size() < 3:
				continue
			var f: Floor = floors[fi]
			var middle := Vector2.ZERO
			for p in poly:
				middle += p
			middle /= poly.size()
			var normal := door_normal(poly)
			if normal.length_squared() < 0.01:
				continue
			var a_in := in_floor_at(f, middle + normal * EXTERIOR_PROBE)
			var b_in := in_floor_at(f, middle - normal * EXTERIOR_PROBE)
			if a_in == b_in:
				continue
			var out_dir := normal if not a_in else -normal
			var stand := nearest_walkable(f, middle - out_dir * 0.55)
			if stand < 0 or not f.main_cell(stand):
				continue
			var sp := center(stand)
			if sp.distance_to(middle) > 1.3:
				continue
			add_window_point(result[fi], sp, out_dir, Vector3(middle.x, f.y + float(piece[1]), middle.y), "window")
	for fi in result:
		if result[fi].is_empty():
			result[fi] = perimeter_points(floors[fi])
	return result


func add_window_point(list: Array, sp: Vector2, out_dir: Vector2, sill: Vector3, source: String) -> void:
	for w in list:
		if w.pos.distance_to(sp) < 1.0:
			return
	list.append({"pos": sp, "out": out_dir, "sill": sill, "source": source})


func perimeter_points(f: Floor) -> Array:
	var list := []
	var outside := exterior_mask(f)
	var step := int(ceil(2.5 / CELL))
	for y in range(0, height, step):
		for x in range(0, width, step):
			var idx := y * width + x
			var p := center(idx)
			var dir := outward_direction(outside, p, 1.0)
			if dir == Vector2.ZERO:
				continue
			var stand := nearest_walkable(f, p - dir * 0.3)
			if stand < 0 or not f.main_cell(stand) or f.exit[stand] == 1:
				continue
			var sp := center(stand)
			var probe := cell_at(sp + dir * 0.9)
			if probe < 0 or outside[probe] == 0:
				continue
			add_window_point(list, sp, dir, Vector3(sp.x + dir.x * 0.3, f.y + 0.9, sp.y + dir.y * 0.3), "perimeter")
			if list.size() >= 24:
				return list
	return list
