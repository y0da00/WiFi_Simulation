extends RefCounted

const CELL = 0.15
const BODY_LOW = 0.1
const BODY_HIGH = 1.7
const STAIR_REACH_BELOW = 0.05
const WALL_KINDS = ["walls", "railings", "windows", "elevators"]
const SHAFT_KINDS = ["stairs_elevators", "landings"]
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
const SQRT2 = 1.41421356
const STEPS = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
	Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1)]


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
	var blockers := []
	var doors := []
	var rooms := []
	var exits := []
	var exit_rule := ""
	var max_distance := 0.0
	var min_distance := INF
	var spawn_count := 0
	var targets := []
	var blocker_kinds := []
	var physics_blockers := []
	var stairs_down := []
	var stairs_up := []

	func walkable(idx: int) -> bool:
		return in_floor[idx] == 1 and raw[idx] == 0

	func usable() -> bool:
		return spawn_count >= MIN_SPAWN_CELLS


class Stair:
	var index := 0
	var lo := 0
	var hi := 0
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
	var foot_cell := -1
	var top_cell := -1
	var foot_point := Vector2.ZERO
	var top_point := Vector2.ZERO
	var d_foot := INF
	var d_base := INF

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
		var t = clamp(x, -reach, run + reach)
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
		return distance_along(run + foot)

	func top_entry() -> Vector2:
		return point(run - 0.5, 0.0)

	func box() -> PackedVector2Array:
		return PackedVector2Array([point(0.0, -width * 0.5), point(run, -width * 0.5), point(run, width * 0.5), point(0.0, width * 0.5)])

	func inside(p: Vector2, pad := 0.0) -> bool:
		var x = along(p)
		return x >= 0.0 and x <= run and abs(lateral(p)) <= width * 0.5 + pad

	func in_band(p: Vector2, floor_index: int, reach: float, pad: float) -> bool:
		if abs(lateral(p)) > width * 0.5 + pad:
			return false
		var x = along(p)
		if floor_index == hi and x >= run - 0.05 and x <= run + reach:
			return true
		return floor_index == lo and x <= 0.05 and x >= -reach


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
var stairs := []
var multifloor := false
var mode_note := ""
var build_msec := 0


func build(loader, mode := -1) -> void:
	var started = Time.get_ticks_msec()
	var rect = loader.area().grow(1.0)
	origin = rect.position
	width = int(ceil(rect.size.x / CELL)) + 1
	height = int(ceil(rect.size.y / CELL)) + 1
	floors.clear()
	stairs.clear()
	for i in loader.levels.size():
		floors.append(build_floor(loader, i))
	choose_mode(loader, mode)
	if multifloor:
		for i in floors.size():
			floors[i] = build_floor(loader, i, true)
		link_stairs()
		if stairs.is_empty():
			multifloor = false
			mode_note = "single floor (no stair could be linked)"
			for i in floors.size():
				floors[i] = build_floor(loader, i, false)
	for f in floors:
		var seeds = stair_seeds(f)
		find_exits(loader, f)
		compute_distance(f, seeds)
		summarize_rooms(f)
		if not multifloor:
			f.physics_blockers = f.blockers.duplicate()
	build_msec = Time.get_ticks_msec() - started


func choose_mode(loader, mode: int) -> void:
	multifloor = false
	var exterior = false
	if not floors.is_empty():
		for d in floors[0].doors:
			exterior = exterior or d.exterior
	if mode == 0:
		mode_note = "single floor (forced)"
		return
	if not exterior:
		mode_note = "single floor (floor 1 has no exterior door)"
		if mode == 1:
			push_warning("--multifloor=1 needs an exterior door on floor 1, staying in single floor mode")
		return
	if floors.size() < 2:
		mode_note = "single floor (one level)"
		return
	find_stairs(loader)
	if stairs.is_empty():
		mode_note = "single floor (no stair connects two floors)"
		return
	multifloor = true
	mode_note = "multi floor (%s)" % ("forced" if mode == 1 else "auto")


func level_index(y: float) -> int:
	for f in floors:
		if abs(f.y - y) <= LEVEL_MATCH:
			return f.index
	return -1


func find_stairs(loader) -> void:
	for piece in loader.pieces("stairs"):
		var lo = level_index(piece["z0"])
		var hi = level_index(piece["z1"])
		if lo < 0 or hi <= lo:
			continue
		var low = plan(piece["low"])
		var high = plan(piece["high"])
		var s = Stair.new()
		s.lo = lo
		s.hi = hi
		s.z0 = floors[lo].y
		s.z1 = floors[hi].y
		s.mid_low = (low[0] + low[1]) / 2
		s.mid_high = (high[0] + high[1]) / 2
		var run = s.mid_high - s.mid_low
		s.run = max(run.length(), 0.1)
		s.u = run / s.run
		s.across = s.u.orthogonal()
		s.width = low[0].distance_to(low[1])
		s.slope = sqrt(s.run * s.run + (s.z1 - s.z0) * (s.z1 - s.z0))
		s.foot = STAIR_FOOT
		s.reach = STAIR_BAND_REACH
		s.index = stairs.size()
		stairs.append(s)


func link_stairs() -> void:
	var linked = []
	for s in stairs:
		s.foot_cell = nearest_walkable(floors[s.lo], s.mid_low - s.u * STAIR_FOOT)
		s.top_cell = nearest_walkable(floors[s.hi], s.mid_high + s.u * STAIR_FOOT)
		if s.foot_cell < 0 or s.top_cell < 0:
			continue
		s.foot_point = center(s.foot_cell)
		s.top_point = center(s.top_cell)
		s.index = linked.size()
		linked.append(s)
		floors[s.hi].stairs_down.append(s)
		floors[s.lo].stairs_up.append(s)
	stairs = linked


func stair_seeds(f: Floor) -> Dictionary:
	var seeds = {}
	if not multifloor:
		return seeds
	for s in f.stairs_down:
		s.d_foot = floors[s.lo].distance[s.foot_cell]
		if s.d_foot == INF:
			continue
		var at_zero = distance_at(floors[s.lo], s.mid_low)
		s.d_base = at_zero if at_zero < INF else s.d_foot + s.foot
		for idx in cells_in_polygon(quad(s, s.run, s.run + s.reach, -s.opening(), s.opening())):
			if f.walkable(idx):
				seeds[idx] = min(seeds.get(idx, INF), s.distance_along(s.along(center(idx))))
	return seeds


func stairs_touching(floor_index: int) -> Array:
	var result = []
	for s in stairs:
		if s.lo == floor_index or s.hi == floor_index:
			result.append(s)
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
	if s.hi == floor_index:
		return min(d, s.band_distance(p))
	return d if d < INF else s.band_distance(p)


func route_waypoint(floor_index: int, p: Vector2, stair, cells: int) -> Vector2:
	if stair != null:
		return stair.foot_point
	var f = floors[floor_index]
	if multifloor:
		var aim = stair_band(floor_index, p, STAIR_AIM_PAD)
		if aim != null and aim.hi == floor_index:
			return aim.top_entry()
		var s = stair_band(floor_index, p)
		if s != null and start_cell(f, p) < 0:
			return s.top_entry() if s.hi == floor_index else s.foot_point
	return waypoint(f, p, cells)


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
		if f.blocker_kinds[i] != "wall" and overlaps_stair(f.blockers[i], touching):
			continue
		result.append(f.blockers[i])
		kinds.append(f.blocker_kinds[i])
	for s in touching:
		for guard in stair_guards(s, f.index):
			result.append(guard)
			kinds.append("guard")
	f.blocker_kinds = kinds
	return result


func stair_guards(s: Stair, floor_index: int) -> Array:
	var half = s.width * 0.5
	var out = half + STAIR_GUARD
	var guards = [
		quad(s, 0.0, s.run, half, out),
		quad(s, 0.0, s.run, -out, -half),
	]
	var cap = quad(s, s.run, s.run + STAIR_GUARD, -out, out) if floor_index == s.lo else quad(s, -STAIR_GUARD, 0.0, -out, out)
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


func quad(s: Stair, x0: float, x1: float, l0: float, l1: float) -> PackedVector2Array:
	return PackedVector2Array([s.point(x0, l0), s.point(x1, l0), s.point(x1, l1), s.point(x0, l1)])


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


func waypoint(f: Floor, p: Vector2, cells: int) -> Vector2:
	var idx = start_cell(f, p)
	if idx < 0:
		return p
	if f.exit[idx] == 1:
		return center(idx)
	var best = downhill(f, idx)
	var current = idx
	for i in cells:
		if f.exit[current] == 1:
			break
		var next = downhill(f, current)
		if next == current:
			break
		current = next
		if line_clear(f, p, center(current)):
			best = current
	return center(best)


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
	for arr in [f.in_floor, f.raw, f.free, f.exit]:
		arr.resize(n)
	f.in_floor.fill(0)
	f.raw.fill(0)
	f.free.fill(0)
	f.exit.fill(0)
	f.door_of.resize(n)
	f.door_of.fill(-1)
	f.room_of.resize(n)
	f.room_of.fill(-1)
	f.distance.resize(n)
	f.distance.fill(INF)
	mark_floor_area(loader, f)
	collect_blockers(loader, f)
	var solid = f.blockers
	if linked:
		f.blockers = linked_blockers(f)
		f.physics_blockers = f.blockers.duplicate()
		solid = f.blockers.duplicate()
		for s in stairs_touching(i):
			solid.append(s.box())
	for poly in solid:
		for idx in cells_in_polygon(poly):
			f.raw[idx] = 1
		for idx in cells_on_outline(poly):
			f.raw[idx] = 1
	mark_clearance(f)
	collect_doors(loader, f)
	find_rooms(f)
	return f


func mark_floor_area(loader, f: Floor) -> void:
	for piece in loader.pieces("floors"):
		if loader.level_of(piece[1] + piece[2]) != f.index:
			continue
		var holes = []
		for h in piece[3]:
			holes.append(plan(h))
		for idx in cells_in_polygon(plan(piece[0]), holes):
			f.in_floor[idx] = 1


func overlaps_body(f: Floor, y0: float, y1: float, reach_below := 0.0) -> bool:
	return y1 > f.y + BODY_LOW - reach_below and y0 < f.y + BODY_HIGH


func collect_blockers(loader, f: Floor) -> void:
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
	for stair in loader.pieces("stairs"):
		if overlaps_body(f, stair["z0"], stair["z1"], BODY_LOW + STAIR_REACH_BELOW):
			f.blockers.append(grow(plan(stair["outline"]), STAIR_MARGIN))
			f.blocker_kinds.append("stair")


func mark_clearance(f: Floor) -> void:
	var reach = int(ceil(CLEARANCE / CELL))
	var offsets = []
	for dy in range(-reach, reach + 1):
		for dx in range(-reach, reach + 1):
			if Vector2(dx, dy).length() * CELL <= CLEARANCE + 0.0001:
				offsets.append(Vector2i(dx, dy))
	var near = PackedByteArray()
	near.resize(width * height)
	near.fill(0)
	for idx in width * height:
		if f.raw[idx] == 0:
			continue
		var x = idx % width
		var y = idx / width
		for o in offsets:
			var nx = x + o.x
			var ny = y + o.y
			if nx >= 0 and ny >= 0 and nx < width and ny < height:
				near[ny * width + nx] = 1
	for idx in width * height:
		f.free[idx] = 1 if f.in_floor[idx] == 1 and near[idx] == 0 else 0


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
			"exterior": f.index == 0 and side_a != side_b})
		for idx in cells_in_polygon(grow(poly, DOOR_REACH)):
			if f.walkable(idx) and f.door_of[idx] < 0:
				f.door_of[idx] = id
				f.doors[id].cells += 1


func find_rooms(f: Floor) -> void:
	for start in width * height:
		if f.room_of[start] >= 0 or not f.walkable(start) or f.door_of[start] >= 0:
			continue
		var id = f.rooms.size()
		var members = PackedInt32Array([start])
		f.room_of[start] = id
		var head = 0
		while head < members.size():
			var idx = members[head]
			head += 1
			var x = idx % width
			var y = idx / width
			for s in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var nx = x + s.x
				var ny = y + s.y
				if nx < 0 or ny < 0 or nx >= width or ny >= height:
					continue
				var n = ny * width + nx
				if f.room_of[n] < 0 and f.walkable(n) and f.door_of[n] < 0:
					f.room_of[n] = id
					members.append(n)
		f.rooms.append({"id": id, "cells": members, "best": INF, "doors": [], "spawn": [], "center": Vector2.ZERO})
	for room in f.rooms:
		if room.cells.size() < MIN_ROOM_CELLS:
			for idx in room.cells:
				f.room_of[idx] = -2
	for idx in width * height:
		var d = f.door_of[idx]
		if d < 0:
			continue
		for n in neighbors(idx):
			var r = f.room_of[n]
			if r >= 0 and not r in f.doors[d].rooms:
				f.doors[d].rooms.append(r)
				f.rooms[r].doors.append(d)


func flood_exit(f: Floor, start: int) -> void:
	var reached = {start: 0.0}
	var frontier = [start]
	while not frontier.is_empty():
		var idx = frontier.pop_front()
		f.exit[idx] = 1
		for n in neighbors(idx):
			if not f.walkable(n):
				continue
			var cost = reached[idx] + center(idx).distance_to(center(n))
			if cost <= EXIT_RADIUS and cost < reached.get(n, INF):
				reached[n] = cost
				frontier.append(n)


func nearest_walkable(f: Floor, p: Vector2) -> int:
	var best = -1
	var best_score = INF
	var reach = int(ceil(EXIT_SEARCH / CELL))
	var middle = cell_at(p)
	if middle < 0:
		return -1
	var mx = middle % width
	var my = middle / width
	for dy in range(-reach, reach + 1):
		for dx in range(-reach, reach + 1):
			var x = mx + dx
			var y = my + dy
			if x < 0 or y < 0 or x >= width or y >= height:
				continue
			var idx = y * width + x
			if not f.walkable(idx):
				continue
			var score = center(idx).distance_to(p) + (0.0 if f.free[idx] == 1 else 1.0)
			if score < best_score and center(idx).distance_to(p) <= EXIT_SEARCH:
				best = idx
				best_score = score
	return best


func find_exits(loader, f: Floor) -> void:
	if multifloor and f.index > 0:
		f.exit_rule = "stairs down"
		for s in f.stairs_down:
			if s.d_foot < INF:
				f.targets.append(s.top_point)
		return
	if f.index == 0:
		for d in f.doors:
			if not d.exterior:
				continue
			for idx in width * height:
				if f.door_of[idx] == d.id:
					f.exit[idx] = 1
			f.exits.append(d.center)
	if not f.exits.is_empty():
		f.exit_rule = "exterior door"
		f.targets = f.exits.duplicate()
		return
	f.exit_rule = "stair access"
	for stair in loader.pieces("stairs"):
		if abs(stair["z0"] - f.y) > 0.05:
			continue
		var low = (plan(stair["low"])[0] + plan(stair["low"])[1]) / 2
		var high = (plan(stair["high"])[0] + plan(stair["high"])[1]) / 2
		var foot = low - (high - low).normalized() * (STAIR_MARGIN + STAIR_FOOT_OFFSET)
		var start = nearest_walkable(f, foot)
		if start < 0:
			continue
		flood_exit(f, start)
		f.exits.append(center(start))
	f.targets = f.exits.duplicate()


func compute_distance(f: Floor, seeds := {}) -> void:
	var heap = MinHeap.new()
	for idx in seeds:
		if f.walkable(idx) and seeds[idx] < f.distance[idx]:
			f.distance[idx] = seeds[idx]
			heap.push(seeds[idx], idx)
	for idx in width * height:
		if f.exit[idx] == 1:
			f.distance[idx] = 0.0
			heap.push(0.0, idx)
	while not heap.is_empty():
		var top_key = heap.keys[0]
		var idx = heap.pop()
		if top_key > f.distance[idx]:
			continue
		var x = idx % width
		var y = idx / width
		for s in STEPS:
			var nx = x + s.x
			var ny = y + s.y
			if nx < 0 or ny < 0 or nx >= width or ny >= height:
				continue
			var n = ny * width + nx
			if not f.walkable(n):
				continue
			var diagonal = s.x != 0 and s.y != 0
			if diagonal and not (f.walkable(y * width + nx) and f.walkable(ny * width + x)):
				continue
			var step = CELL * (SQRT2 if diagonal else 1.0) * (1.0 if f.free[n] == 1 else NEAR_WALL_COST)
			var candidate = f.distance[idx] + step
			if candidate < f.distance[n]:
				f.distance[n] = candidate
				heap.push(candidate, n)


func summarize_rooms(f: Floor) -> void:
	f.max_distance = 0.0
	f.min_distance = INF
	f.spawn_count = 0
	for room in f.rooms:
		var spawn = []
		var total = Vector2.ZERO
		for idx in room.cells:
			total += center(idx)
			var d = f.distance[idx]
			room.best = min(room.best, d)
			if d < INF and f.free[idx] == 1 and f.exit[idx] == 0 and f.room_of[idx] >= 0:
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


func describe() -> String:
	var lines = ["mode: %s, connecting stairs %d" % [mode_note, stairs.size()]]
	for s in stairs:
		lines.append("stair %d floor %d -> %d run %.2f m slope %.2f m width %.2f m foot distance %.1f top distance %.1f" % [
			s.index, s.lo + 1, s.hi + 1, s.run, s.slope, s.width, s.d_foot, s.top_distance()])
	for f in floors:
		var exterior = 0
		for d in f.doors:
			if d.exterior:
				exterior += 1
		var real_rooms = 0
		for r in f.rooms:
			if r.cells.size() >= MIN_ROOM_CELLS:
				real_rooms += 1
		lines.append("floor %d y=%.2f rooms=%d doors=%d exterior_doors=%d exits=%d targets=%d rule=%s spawn_cells=%d max_distance=%.1f" % [
			f.index + 1, f.y, real_rooms, f.doors.size(), exterior, f.exits.size(), f.targets.size(), f.exit_rule, f.spawn_count, f.max_distance])
	return "\n".join(lines)
