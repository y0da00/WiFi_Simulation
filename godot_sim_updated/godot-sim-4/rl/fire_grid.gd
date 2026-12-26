extends RefCounted

const FIRE_CELL = 0.6
const FIRE_GROWTH = 0.14
const FIRE_SPREAD = 0.085
const SMOKE_EMIT = 0.45
const SMOKE_DIFFUSE = 0.32
const SMOKE_DECAY = 0.03
const IGNITE_THRESHOLD = 0.18
const STEP_INTERVAL = 0.25

var origin := Vector2.ZERO
var width := 0
var height := 0
var floors := []
var accum := 0.0


func setup(nav) -> void:
	floors.clear()
	accum = 0.0
	if nav == null or nav.floors.is_empty():
		width = 0
		height = 0
		return
	origin = nav.origin
	var world_w: float = float(nav.width) * float(nav.CELL)
	var world_h: float = float(nav.height) * float(nav.CELL)
	width = maxi(int(ceil(world_w / FIRE_CELL)), 1)
	height = maxi(int(ceil(world_h / FIRE_CELL)), 1)
	var n := width * height
	for f in nav.floors:
		var walk := PackedByteArray()
		walk.resize(n)
		walk.fill(0)
		var fire := PackedFloat32Array()
		fire.resize(n)
		fire.fill(0.0)
		var smoke := PackedFloat32Array()
		smoke.resize(n)
		smoke.fill(0.0)
		for gy in height:
			for gx in width:
				var p := cell_center(gx, gy)
				var nav_idx: int = nav.cell_at(p)
				if nav_idx >= 0 and f.walkable(nav_idx):
					walk[gy * width + gx] = 1
		floors.append({"index": f.index, "y": f.y, "walk": walk, "fire": fire, "smoke": smoke, "active": false})


func cell_center(gx: int, gy: int) -> Vector2:
	return origin + Vector2((float(gx) + 0.5) * FIRE_CELL, (float(gy) + 0.5) * FIRE_CELL)


func cell_at(p: Vector2) -> int:
	if width <= 0 or height <= 0:
		return -1
	var gx := int(floor((p.x - origin.x) / FIRE_CELL))
	var gy := int(floor((p.y - origin.y) / FIRE_CELL))
	if gx < 0 or gy < 0 or gx >= width or gy >= height:
		return -1
	return gy * width + gx


func clear() -> void:
	for fd in floors:
		fd.fire.fill(0.0)
		fd.smoke.fill(0.0)
		fd.active = false


func has_active_fire() -> bool:
	for fd in floors:
		if fd.active:
			return true
	return false


func ignite(floor_index: int, pos: Vector2, radius := 1.1) -> bool:
	if floor_index < 0 or floor_index >= floors.size():
		return false
	var fd: Dictionary = floors[floor_index]
	var walk: PackedByteArray = fd.walk
	var fire: PackedFloat32Array = fd.fire
	var smoke: PackedFloat32Array = fd.smoke
	var r2 := radius * radius
	var any := false
	for gy in height:
		for gx in width:
			var idx := gy * width + gx
			if walk[idx] == 0:
				continue
			var d2 := cell_center(gx, gy).distance_squared_to(pos)
			if d2 <= r2:
				var intensity := clampf(1.0 - sqrt(d2) / maxf(radius, 0.1) * 0.45, 0.4, 1.0)
				fire[idx] = maxf(fire[idx], intensity)
				smoke[idx] = maxf(smoke[idx], intensity * 0.6)
				any = true
	if not any:
		var best := -1
		var best_d2 := INF
		for gy in height:
			for gx in width:
				var idx := gy * width + gx
				if walk[idx] == 1:
					var d2 := cell_center(gx, gy).distance_squared_to(pos)
					if d2 < best_d2:
						best_d2 = d2
						best = idx
		if best >= 0:
			fire[best] = 0.85
			smoke[best] = 0.5
			any = true
	if any:
		fd.active = true
	return any


func step(delta: float) -> void:
	if not has_active_fire():
		return
	accum += delta
	while accum >= STEP_INTERVAL:
		accum -= STEP_INTERVAL
		step_once(STEP_INTERVAL)


func step_once(dt: float) -> void:
	var w := width
	var h := height
	var n := w * h
	for fd in floors:
		if not fd.active:
			continue
		var walk: PackedByteArray = fd.walk
		var fire: PackedFloat32Array = fd.fire
		var smoke: PackedFloat32Array = fd.smoke
		var next_f := fire.duplicate()
		var next_s := smoke.duplicate()
		var any := false
		for gy in h:
			for gx in w:
				var idx := gy * w + gx
				if walk[idx] == 0:
					continue
				var f_val := fire[idx]
				var s_val := smoke[idx]
				var n_fire := 0.0
				var n_smoke := 0.0
				var n_cnt := 0
				if gx > 0 and walk[idx - 1] == 1:
					n_fire += fire[idx - 1]
					n_smoke += smoke[idx - 1]
					n_cnt += 1
				if gx + 1 < w and walk[idx + 1] == 1:
					n_fire += fire[idx + 1]
					n_smoke += smoke[idx + 1]
					n_cnt += 1
				if gy > 0 and walk[idx - w] == 1:
					n_fire += fire[idx - w]
					n_smoke += smoke[idx - w]
					n_cnt += 1
				if gy + 1 < h and walk[idx + w] == 1:
					n_fire += fire[idx + w]
					n_smoke += smoke[idx + w]
					n_cnt += 1
				var nf := f_val
				if f_val > 0.01:
					nf = clampf(f_val + FIRE_GROWTH * dt * (1.0 - f_val), 0.0, 1.0)
				elif n_fire > IGNITE_THRESHOLD:
					nf = clampf(FIRE_SPREAD * n_fire * dt, 0.0, 1.0)
				var avg_s := (n_smoke / float(n_cnt)) if n_cnt > 0 else 0.0
				var ns := s_val + SMOKE_DIFFUSE * (avg_s - s_val) * dt + SMOKE_EMIT * nf * dt - SMOKE_DECAY * s_val * dt
				ns = clampf(ns, 0.0, 1.0)
				next_f[idx] = nf
				next_s[idx] = ns
				if nf > 0.01 or ns > 0.01:
					any = true
		fd.fire = next_f
		fd.smoke = next_s
		fd.active = any


func fire_at(floor_index: int, pos: Vector2) -> float:
	if floor_index < 0 or floor_index >= floors.size():
		return 0.0
	var idx := cell_at(pos)
	if idx < 0:
		return 0.0
	return float(floors[floor_index].fire[idx])


func smoke_at(floor_index: int, pos: Vector2) -> float:
	if floor_index < 0 or floor_index >= floors.size():
		return 0.0
	var idx := cell_at(pos)
	if idx < 0:
		return 0.0
	return float(floors[floor_index].smoke[idx])


func fire_near(floor_index: int, pos: Vector2, radius := 2.5) -> float:
	if floor_index < 0 or floor_index >= floors.size() or radius <= 0.0:
		return 0.0
	var fd: Dictionary = floors[floor_index]
	if not fd.active:
		return 0.0
	var fire: PackedFloat32Array = fd.fire
	var cx := int(floor((pos.x - origin.x) / FIRE_CELL))
	var cy := int(floor((pos.y - origin.y) / FIRE_CELL))
	var span := maxi(int(ceil(radius / FIRE_CELL)), 1)
	var x0 := maxi(cx - span, 0)
	var x1 := mini(cx + span, width - 1)
	var y0 := maxi(cy - span, 0)
	var y1 := mini(cy + span, height - 1)
	var best := 0.0
	for gy in range(y0, y1 + 1):
		for gx in range(x0, x1 + 1):
			var f_val := float(fire[gy * width + gx])
			if f_val <= 0.05:
				continue
			var d := cell_center(gx, gy).distance_to(pos)
			if d < radius:
				var prox := f_val * (1.0 - d / radius)
				if prox > best:
					best = prox
	return best


func counts() -> Dictionary:
	var f_cnt := 0
	var s_cnt := 0
	for fd in floors:
		if not fd.active:
			continue
		var fire: PackedFloat32Array = fd.fire
		var smoke: PackedFloat32Array = fd.smoke
		for i in fire.size():
			if fire[i] > 0.15:
				f_cnt += 1
			if smoke[i] > 0.12:
				s_cnt += 1
	return {"fire": f_cnt, "smoke": s_cnt}


func active_cells(max_count := 96) -> Array:
	var out := []
	for fd in floors:
		if not fd.active:
			continue
		var fire: PackedFloat32Array = fd.fire
		var smoke: PackedFloat32Array = fd.smoke
		var fy: float = fd.y
		var fi: int = fd.index
		for gy in height:
			for gx in width:
				var idx := gy * width + gx
				var fv := fire[idx]
				var sv := smoke[idx]
				if fv > 0.15 or sv > 0.18:
					var c := cell_center(gx, gy)
					out.append([fi, snappedf(c.x, 0.05), snappedf(fy, 0.05), snappedf(c.y, 0.05), snappedf(fv, 0.02), snappedf(sv, 0.02)])
					if out.size() >= max_count:
						return out
	return out
