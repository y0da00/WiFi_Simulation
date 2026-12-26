extends RefCounted

const NavGrid = preload("../rl/nav_grid.gd")

const UNREACHED = 1073741824
const SUBSTEP = 0.06
const STAIR_ENTER_BACK = 0.42
const STAIR_ENTER_DEPTH = 0.8
const STAIR_EXIT = 0.45
const STAIR_SIDE_PAD = 0.12
const SLIDE_ANGLES = [0.6, -0.6, 1.1, -1.1]


class Body:
	var floor_index := 0
	var stair = null
	var pos := Vector2.ZERO
	var radius := 0.2


var nav
var w := 0
var h := 0
var n := 0
var field := []
var seed_stair := []
var field_via := []
var stair_lo := PackedInt32Array()
var stair_hi := PackedInt32Array()
var stair_cost := PackedInt32Array()
var stair_mask := []


func setup(grid) -> void:
	nav = grid
	w = nav.width
	h = nav.height
	n = w * h
	field = []
	seed_stair = []
	field_via = []
	for f in nav.floors:
		var arr = PackedInt32Array()
		arr.resize(n)
		arr.fill(UNREACHED)
		field.append(arr)
		var via = PackedInt32Array()
		via.resize(n)
		via.fill(0)
		field_via.append(via)
		seed_stair.append({})
	stair_lo = PackedInt32Array()
	stair_hi = PackedInt32Array()
	stair_cost = PackedInt32Array()
	for s in nav.stairs:
		stair_lo.append(free_near(s.lo, s.foot_point, s.foot_cell))
		stair_hi.append(free_near(s.hi, s.top_point, s.top_cell))
		stair_cost.append(int(ceil(s.slope / NavGrid.CELL)) + 4)
	stair_mask = []
	for f in nav.floors:
		var m = PackedByteArray()
		m.resize(n)
		m.fill(0)
		stair_mask.append(m)
	for s in nav.stairs:
		var cells = nav.cells_in_polygon(NavGrid.grow(s.box(), 0.25))
		for fi in [s.lo, s.hi]:
			var m: PackedByteArray = stair_mask[fi]
			for idx in cells:
				m[idx] = 1
			stair_mask[fi] = m


func floor_count() -> int:
	return nav.floors.size()


func floor_y(fi: int) -> float:
	return nav.floors[clampi(fi, 0, nav.floors.size() - 1)].y


func walkable(fi: int, idx: int) -> bool:
	if idx < 0:
		return false
	var f = nav.floors[fi]
	return f.in_floor[idx] == 1 and f.raw[idx] == 0


func is_free(fi: int, idx: int) -> bool:
	return idx >= 0 and nav.floors[fi].free[idx] == 1


func can_stand(fi: int, p: Vector2, r: float) -> bool:
	if fi < 0 or fi >= nav.floors.size():
		return false
	var f = nav.floors[fi]
	var d = r * 0.7071
	for o in [Vector2.ZERO, Vector2(r, 0.0), Vector2(-r, 0.0), Vector2(0.0, r), Vector2(0.0, -r),
			Vector2(d, d), Vector2(-d, d), Vector2(d, -d), Vector2(-d, -d)]:
		var idx = nav.cell_at(p + o)
		if idx < 0 or f.in_floor[idx] != 1 or f.raw[idx] != 0:
			return false
	return true


func free_near(fi: int, p: Vector2, fallback: int, reach := 1.2) -> int:
	var f = nav.floors[fi]
	var middle = nav.cell_at(p)
	if middle < 0:
		return fallback
	if f.free[middle] == 1:
		return middle
	var cells = int(ceil(reach / NavGrid.CELL))
	var mx = middle % w
	var my = middle / w
	var best = -1
	var best_d = INF
	for dy in range(-cells, cells + 1):
		for dx in range(-cells, cells + 1):
			var x = mx + dx
			var y = my + dy
			if x < 0 or y < 0 or x >= w or y >= h:
				continue
			var idx = y * w + x
			if f.free[idx] != 1:
				continue
			var dist = nav.center(idx).distance_squared_to(p)
			if dist < best_d:
				best_d = dist
				best = idx
	return best if best >= 0 else fallback


func ground_y(b: Body) -> float:
	if b.stair != null:
		return b.stair.height_at(b.stair.along(b.pos))
	return floor_y(b.floor_index)


func place(b: Body, fi: int, p: Vector2) -> void:
	b.floor_index = fi
	b.stair = null
	b.pos = p


func move(b: Body, delta: Vector2) -> Vector2:
	var total = delta.length()
	if total < 0.000001:
		return Vector2.ZERO
	var start = b.pos
	var steps = int(ceil(total / SUBSTEP))
	var part = delta / float(steps)
	for i in steps:
		if try_step(b, part):
			continue
		var moved = false
		var ax = Vector2(part.x, 0.0)
		var az = Vector2(0.0, part.y)
		var order = [ax, az] if absf(part.x) >= absf(part.y) else [az, ax]
		for axis in order:
			if axis.length() > 0.00001 and try_step(b, axis):
				moved = true
				break
		if not moved:
			for ang in SLIDE_ANGLES:
				if try_step(b, part.rotated(ang) * cos(ang)):
					moved = true
					break
		if not moved:
			break
	return b.pos - start


func try_step(b: Body, d: Vector2) -> bool:
	var to = b.pos + d
	if b.stair != null:
		return step_on_stair(b, to)
	for s in nav.stairs_touching(b.floor_index):
		if stair_entry(s, b.floor_index, b.pos, to):
			b.stair = s
			b.pos = to
			return true
	if can_stand(b.floor_index, to, b.radius):
		b.pos = to
		return true
	return false


func stair_entry(s, fi: int, from: Vector2, to: Vector2) -> bool:
	if absf(s.lateral(to)) > s.width * 0.5 - STAIR_SIDE_PAD:
		return false
	var x0 = s.along(from)
	var x1 = s.along(to)
	if fi == s.lo and x1 > x0 and x1 >= -STAIR_ENTER_BACK and x1 <= STAIR_ENTER_DEPTH:
		return true
	if fi == s.hi and x1 < x0 and x1 <= s.run + STAIR_ENTER_BACK and x1 >= s.run - STAIR_ENTER_DEPTH:
		return true
	return false


func step_on_stair(b: Body, to: Vector2) -> bool:
	var s = b.stair
	var x = s.along(to)
	var lat = s.lateral(to)
	var lim = maxf(s.width * 0.5 - b.radius * 0.75, 0.1)
	if absf(lat) > lim:
		if x <= 0.05:
			return leave(b, s.lo, to)
		if x >= s.run - 0.05:
			return leave(b, s.hi, to)
		return false
	if x < -STAIR_EXIT:
		return leave(b, s.lo, to)
	if x > s.run + STAIR_EXIT:
		return leave(b, s.hi, to)
	b.pos = to
	return true


func leave(b: Body, fi: int, to: Vector2) -> bool:
	if can_stand(fi, to, b.radius):
		b.stair = null
		b.floor_index = fi
		b.pos = to
		return true
	var idx = nav.nearest_walkable(nav.floors[fi], to)
	if idx >= 0 and nav.center(idx).distance_to(to) < 0.8 and can_stand(fi, nav.center(idx), b.radius * 0.6):
		b.stair = null
		b.floor_index = fi
		b.pos = nav.center(idx)
		return true
	return false


func compute_field(fi: int, p: Vector2, on_stair, max_steps: int, floor_span: int) -> void:
	for i in field.size():
		field[i].fill(UNREACHED)
		field_via[i].fill(0)
		seed_stair[i] = {}
	var pending = {}
	if on_stair != null:
		var s = on_stair
		var x = clampf(s.along(p), 0.0, s.run)
		seed_stair[s.lo][stair_lo[s.index]] = s
		seed_stair[s.hi][stair_hi[s.index]] = s
		add_seed(pending, s.lo, stair_lo[s.index], int(x / NavGrid.CELL))
		add_seed(pending, s.hi, stair_hi[s.index], int((s.run - x) / NavGrid.CELL))
	else:
		add_seed(pending, fi, free_near(fi, p, nav.cell_at(p)), 0)
	var guard = 0
	while not pending.is_empty() and guard < 96:
		guard += 1
		var best_floor = -1
		var best_value = UNREACHED
		for k in pending:
			for idx in pending[k]:
				if pending[k][idx] < best_value:
					best_value = pending[k][idx]
					best_floor = k
		if best_floor < 0:
			break
		var seeds: Dictionary = pending[best_floor]
		pending.erase(best_floor)
		flood(best_floor, seeds, max_steps)
		for s in nav.stairs_touching(best_floor):
			var other = s.hi if best_floor == s.lo else s.lo
			if absi(other - fi) > floor_span:
				continue
			var here_cell = stair_lo[s.index] if best_floor == s.lo else stair_hi[s.index]
			var other_cell = stair_hi[s.index] if best_floor == s.lo else stair_lo[s.index]
			if here_cell < 0 or other_cell < 0:
				continue
			var d = field[best_floor][here_cell]
			if d >= UNREACHED:
				continue
			var cand = d + stair_cost[s.index]
			if cand < field[other][other_cell] and cand <= max_steps:
				seed_stair[other][other_cell] = s
				add_seed(pending, other, other_cell, cand)


func add_seed(pending: Dictionary, fi: int, idx: int, value: int) -> void:
	if idx < 0 or fi < 0 or fi >= field.size():
		return
	if not pending.has(fi):
		pending[fi] = {}
	if value < pending[fi].get(idx, UNREACHED):
		pending[fi][idx] = value


func flood(fi: int, seeds: Dictionary, max_steps: int) -> void:
	var f = nav.floors[fi]
	var d: PackedInt32Array = field[fi]
	var via: PackedInt32Array = field_via[fi]
	var free: PackedByteArray = f.free
	var keys = seeds.keys()
	keys.sort_custom(func(a, b): return seeds[a] < seeds[b])
	var q = PackedInt32Array()
	for idx in keys:
		if seeds[idx] < d[idx]:
			d[idx] = seeds[idx]
			var s = seed_stair[fi].get(idx)
			via[idx] = s.index + 1 if s != null else 0
			q.append(idx)
	var head = 0
	var ww: int = w
	var nn: int = n
	while head < q.size():
		var idx: int = q[head]
		head += 1
		var nd: int = d[idx] + 1
		if nd > max_steps:
			continue
		var tag: int = via[idx]
		var x: int = idx % ww
		if x + 1 < ww:
			var m: int = idx + 1
			if free[m] == 1 and nd < d[m]:
				d[m] = nd
				via[m] = tag
				q.append(m)
		if x > 0:
			var m: int = idx - 1
			if free[m] == 1 and nd < d[m]:
				d[m] = nd
				via[m] = tag
				q.append(m)
		if idx + ww < nn:
			var m: int = idx + ww
			if free[m] == 1 and nd < d[m]:
				d[m] = nd
				via[m] = tag
				q.append(m)
		if idx - ww >= 0:
			var m: int = idx - ww
			if free[m] == 1 and nd < d[m]:
				d[m] = nd
				via[m] = tag
				q.append(m)
	field[fi] = d
	field_via[fi] = via


func field_value(fi: int, p: Vector2) -> int:
	var idx = nav.cell_at(p)
	if idx < 0 or fi < 0 or fi >= field.size():
		return UNREACHED
	var d: PackedInt32Array = field[fi]
	var best = d[idx]
	for m in nav.neighbors(idx):
		best = mini(best, d[m] + 1)
	return best


func downhill(d: PackedInt32Array, idx: int) -> int:
	var x = idx % w
	var y = idx / w
	var best = idx
	var best_d = d[idx]
	for dy in range(-1, 2):
		var ny = y + dy
		if ny < 0 or ny >= h:
			continue
		for dx in range(-1, 2):
			var nx = x + dx
			if nx < 0 or nx >= w or (dx == 0 and dy == 0):
				continue
			var m = ny * w + nx
			if d[m] < best_d:
				best = m
				best_d = d[m]
	return best


func reached_near(d: PackedInt32Array, idx: int, reach: int) -> int:
	var x = idx % w
	var y = idx / w
	var best = -1
	for dy in range(-reach, reach + 1):
		var ny = y + dy
		if ny < 0 or ny >= h:
			continue
		for dx in range(-reach, reach + 1):
			var nx = x + dx
			if nx < 0 or nx >= w:
				continue
			var m = ny * w + nx
			if d[m] < UNREACHED and (best < 0 or d[m] < d[best]):
				best = m
	return best


func field_waypoint(fi: int, p: Vector2, look: int) -> Dictionary:
	if fi < 0 or fi >= field.size():
		return {}
	var d: PackedInt32Array = field[fi]
	var idx = nav.cell_at(p)
	if idx < 0:
		return {}
	var cur = idx
	if d[cur] >= UNREACHED:
		cur = reached_near(d, idx, 3)
		if cur < 0:
			return {}
	var start_value = d[cur]
	var f = nav.floors[fi]
	var best = cur
	for i in look:
		var nxt = downhill(d, cur)
		if nxt == cur:
			break
		cur = nxt
		if i < 2 or nav.line_clear(f, p, nav.center(cur)):
			best = cur
	var tag = field_via[fi][best]
	var stair = nav.stairs[tag - 1] if tag > 0 and tag - 1 < nav.stairs.size() else null
	var end_point = Vector2.INF
	if stair != null:
		var end_cell = stair_lo[stair.index] if fi == stair.lo else stair_hi[stair.index]
		end_point = nav.center(end_cell)
	return {"point": nav.center(best), "value": start_value, "stair": stair, "end_point": end_point}


func sight_clear(fi: int, a: Vector2, b: Vector2) -> bool:
	if fi < 0 or fi >= nav.floors.size():
		return false
	var f = nav.floors[fi]
	var length = a.distance_to(b)
	var steps = maxi(int(ceil(length / (NavGrid.CELL * 0.6))), 1)
	for s in range(1, steps):
		var idx = nav.cell_at(a.lerp(b, float(s) / float(steps)))
		if idx < 0 or f.raw[idx] == 1:
			return false
	return true


func floor_for_height(y: float) -> int:
	var best = 0
	for f in nav.floors:
		if f.y <= y + 0.05:
			best = f.index
	return best


func block_distance(origin: Vector3, dir: Vector3, max_t: float) -> float:
	var step = 0.08
	var t = 0.0
	var prev_floor = floor_for_height(origin.y)
	while t < max_t:
		t += step
		var p = origin + dir * t
		var idx = nav.cell_at(Vector2(p.x, p.z))
		if idx < 0:
			continue
		var fi = floor_for_height(p.y)
		if fi != prev_floor:
			var crossing = maxi(fi, prev_floor)
			if nav.floors[crossing].in_floor[idx] == 1 and stair_mask[crossing][idx] == 0:
				return t
			prev_floor = fi
		var f = nav.floors[fi]
		var rel = p.y - f.y
		if rel > NavGrid.BODY_LOW and rel < 2.2 and f.raw[idx] == 1 and f.in_floor[idx] == 1 and stair_mask[fi][idx] == 0:
			return t
	return INF


func random_free_cell(fi: int, rng: RandomNumberGenerator, tries := 400) -> int:
	var f = nav.floors[fi]
	for i in tries:
		var idx = rng.randi() % n
		if f.free[idx] == 1 and f.room_of[idx] >= 0 and f.no_spawn[idx] == 0:
			return idx
	return -1
