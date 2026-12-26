extends Node3D

const CELL = 1.25
const DENSITY_RADIUS = 1.0
const DENSITY_WARN = 1.08
const DENSITY_CRIT = 2.17
const DENSITY_SMOOTH = 3.5
const HEAT_LIFT = 0.07
const HEAT_MIN_ALPHA = 0.04
const TRAIL_LIFT = 0.1
const TRAIL_POINTS = 48
const TRAIL_STEP = 0.25
const TRAIL_JUMP = 2.5
const TRAIL_WIDTH = 0.1
const TRAIL_SELECTED_WIDTH = 0.24
const TRAIL_SELECTED_COLOR = Color(0.22, 0.74, 0.973)
const RAMP = [Color(0.15, 0.35, 0.95), Color(0.05, 0.85, 0.95), Color(1.0, 0.9, 0.15), Color(0.95, 0.15, 0.1)]

var heat_enabled := false
var trails_enabled := false
var heat_root := Node3D.new()
var trail_instance := MeshInstance3D.new()
var trail_mesh := ImmediateMesh.new()
var heat_mat := StandardMaterial3D.new()
var trail_mat := StandardMaterial3D.new()
var area := Rect2()
var nx := 0
var ny := 0
var levels := []
var inside_check: Callable
var heat_floors := []
var density := []
var max_density := 0.0
var max_density_floor := -1
var heat_built := false
var floor_limit := 9999
var trails := {}
var trail_vertex_count := 0
var trail_selected_vertices := 0
var trail_alpha_min := 1.0
var trail_alpha_max := 0.0


func _ready() -> void:
	name = "EvacOverlays"
	heat_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	heat_mat.vertex_color_use_as_albedo = true
	heat_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	heat_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	heat_mat.render_priority = 1
	trail_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	trail_mat.vertex_color_use_as_albedo = true
	trail_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	trail_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	trail_mat.render_priority = 2
	heat_root.name = "DensityHeatmap"
	heat_root.visible = false
	add_child(heat_root)
	trail_instance.name = "PathTrails"
	trail_instance.mesh = trail_mesh
	trail_instance.material_override = trail_mat
	trail_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	trail_instance.visible = false
	add_child(trail_instance)


func configure(rect: Rect2, floor_levels: Array, inside: Callable) -> void:
	clear_heat()
	area = rect.grow(CELL)
	levels = floor_levels.duplicate()
	inside_check = inside
	nx = maxi(int(ceil(area.size.x / CELL)), 1)
	ny = maxi(int(ceil(area.size.y / CELL)), 1)
	density = []
	for _fi in levels.size():
		var d := PackedFloat32Array()
		d.resize(nx * ny)
		d.fill(0.0)
		density.append(d)
	max_density = 0.0
	max_density_floor = -1
	if heat_enabled:
		build_heat()


func clear_heat() -> void:
	for entry in heat_floors:
		if is_instance_valid(entry.mmi):
			entry.mmi.queue_free()
	heat_floors = []
	heat_built = false


func clear_agents() -> void:
	trails = {}
	for fi in density.size():
		var d: PackedFloat32Array = density[fi]
		d.fill(0.0)
		density[fi] = d
	max_density = 0.0
	max_density_floor = -1
	rebuild_trails(floor_limit, -1)
	refresh_heat()


func cell_center(ix: int, iy: int) -> Vector2:
	return area.position + Vector2((float(ix) + 0.5) * CELL, (float(iy) + 0.5) * CELL)


func cell_of(p: Vector2) -> Vector2i:
	return Vector2i(int(floor((p.x - area.position.x) / CELL)), int(floor((p.y - area.position.y) / CELL)))


func density_at(fi: int, p: Vector2) -> float:
	if fi < 0 or fi >= density.size():
		return 0.0
	var c := cell_of(p)
	if c.x < 0 or c.y < 0 or c.x >= nx or c.y >= ny:
		return 0.0
	return density[fi][c.y * nx + c.x]


func update_density(samples: Array, dt: float) -> void:
	if density.is_empty():
		return
	var targets := []
	for _fi in density.size():
		var t := PackedFloat32Array()
		t.resize(nx * ny)
		t.fill(0.0)
		targets.append(t)
	var disk := PI * DENSITY_RADIUS * DENSITY_RADIUS
	var reach := int(ceil(DENSITY_RADIUS / CELL)) + 1
	for s in samples:
		var p: Vector2 = s[0]
		var fi := int(s[1])
		if fi < 0 or fi >= targets.size():
			continue
		var c := cell_of(p)
		var tgt: PackedFloat32Array = targets[fi]
		for dy in range(-reach, reach + 1):
			for dx in range(-reach, reach + 1):
				var ix := c.x + dx
				var iy := c.y + dy
				if ix < 0 or iy < 0 or ix >= nx or iy >= ny:
					continue
				if cell_center(ix, iy).distance_to(p) <= DENSITY_RADIUS:
					tgt[iy * nx + ix] += 1.0 / disk
		targets[fi] = tgt
	var k := 1.0 - exp(-DENSITY_SMOOTH * maxf(dt, 0.0))
	max_density = 0.0
	max_density_floor = -1
	for fi in density.size():
		var d: PackedFloat32Array = density[fi]
		var t: PackedFloat32Array = targets[fi]
		for i in d.size():
			var v := d[i] + (t[i] - d[i]) * k
			d[i] = v if v > 0.0005 else 0.0
			if d[i] > max_density:
				max_density = d[i]
				max_density_floor = fi
		density[fi] = d
	if heat_enabled:
		refresh_heat()


func level_of_density(value: float) -> String:
	if value >= DENSITY_CRIT:
		return "critical"
	if value >= DENSITY_WARN:
		return "congested"
	return "normal"


static func ramp(t: float) -> Color:
	var x := clampf(t, 0.0, 1.0) * float(RAMP.size() - 1)
	var i := mini(int(floor(x)), RAMP.size() - 2)
	return (RAMP[i] as Color).lerp(RAMP[i + 1], x - float(i))


static func heat_color(value: float) -> Color:
	if value < HEAT_MIN_ALPHA:
		return Color(0.0, 0.0, 0.0, 0.0)
	var c := ramp(value / DENSITY_CRIT)
	c.a = clampf(0.28 + 0.42 * value / DENSITY_CRIT, 0.28, 0.72)
	return c


func build_heat() -> void:
	clear_heat()
	var plane := PlaneMesh.new()
	plane.size = Vector2(CELL * 0.92, CELL * 0.92)
	for fi in levels.size():
		var cells := PackedInt32Array()
		for iy in ny:
			for ix in nx:
				var c := cell_center(ix, iy)
				if not inside_check.is_valid() or bool(inside_check.call(fi, c)):
					cells.append(iy * nx + ix)
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = plane
		mm.instance_count = cells.size()
		var y := float(levels[fi]) + HEAT_LIFT
		var colors := PackedColorArray()
		colors.resize(cells.size())
		for i in cells.size():
			var idx := cells[i]
			var c2 := cell_center(idx % nx, idx / nx)
			mm.set_instance_transform(i, Transform3D(Basis(), Vector3(c2.x, y, c2.y)))
			mm.set_instance_color(i, Color(0.0, 0.0, 0.0, 0.0))
			colors[i] = Color(0.0, 0.0, 0.0, 0.0)
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "HeatFloor%d" % (fi + 1)
		mmi.multimesh = mm
		mmi.material_override = heat_mat
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mmi.visible = fi < floor_limit
		heat_root.add_child(mmi)
		heat_floors.append({"mmi": mmi, "cells": cells, "floor": fi, "colors": colors})
	heat_built = true


func heat_instance_total() -> int:
	var n := 0
	for entry in heat_floors:
		n += entry.cells.size()
	return n


func refresh_heat() -> void:
	if not heat_built:
		return
	for entry in heat_floors:
		var fi: int = entry.floor
		var mmi: MultiMeshInstance3D = entry.mmi
		mmi.visible = fi < floor_limit
		if not mmi.visible or fi >= density.size():
			continue
		var d: PackedFloat32Array = density[fi]
		var cells: PackedInt32Array = entry.cells
		var colors: PackedColorArray = entry.colors
		for i in cells.size():
			var col := heat_color(d[cells[i]])
			if col != colors[i]:
				colors[i] = col
				mmi.multimesh.set_instance_color(i, col)
		entry.colors = colors


func heat_color_at(fi: int, p: Vector2) -> Color:
	var c := cell_of(p)
	var idx := c.y * nx + c.x
	for entry in heat_floors:
		if entry.floor != fi:
			continue
		var pos: int = (entry.cells as PackedInt32Array).find(idx)
		return entry.colors[pos] if pos >= 0 else Color(0.0, 0.0, 0.0, 0.0)
	return Color(0.0, 0.0, 0.0, 0.0)


func set_heat_enabled(on: bool) -> void:
	heat_enabled = on
	heat_root.visible = on
	if on and not heat_built and not levels.is_empty():
		build_heat()
	if on:
		refresh_heat()


func set_trails_enabled(on: bool) -> void:
	trails_enabled = on
	trail_instance.visible = on


func set_floor_limit(limit: int) -> void:
	if limit == floor_limit:
		return
	floor_limit = limit
	for entry in heat_floors:
		entry.mmi.visible = entry.floor < floor_limit
	if heat_enabled:
		refresh_heat()


func record_trail(slot: int, feet: Vector3, fi: int, color: Color) -> void:
	var tr: Dictionary = trails.get(slot, {})
	if tr.is_empty():
		tr = {"pts": PackedVector3Array(), "floors": PackedInt32Array(), "color": color}
		trails[slot] = tr
	tr.color = color
	var pts: PackedVector3Array = tr.pts
	var floors: PackedInt32Array = tr.floors
	if not pts.is_empty() and pts[pts.size() - 1].distance_to(feet) < TRAIL_STEP:
		return
	pts.append(feet)
	floors.append(fi)
	if pts.size() > TRAIL_POINTS:
		pts = pts.slice(pts.size() - TRAIL_POINTS)
		floors = floors.slice(floors.size() - TRAIL_POINTS)
	tr.pts = pts
	tr.floors = floors


func forget_missing(alive: Dictionary) -> void:
	for slot in trails.keys():
		if not alive.has(slot):
			trails.erase(slot)


func rebuild_trails(limit: int, selected: int) -> void:
	trail_mesh.clear_surfaces()
	trail_vertex_count = 0
	trail_selected_vertices = 0
	trail_alpha_min = 1.0
	trail_alpha_max = 0.0
	if not trails_enabled:
		return
	var verts := PackedVector3Array()
	var cols := PackedColorArray()
	var dim := 0.45 if trails.has(selected) else 1.0
	for slot in trails:
		var tr: Dictionary = trails[slot]
		var pts: PackedVector3Array = tr.pts
		var floors: PackedInt32Array = tr.floors
		var n := pts.size()
		if n < 2:
			continue
		var is_sel: bool = slot == selected
		var base: Color = TRAIL_SELECTED_COLOR if is_sel else tr.color
		var half := (TRAIL_SELECTED_WIDTH if is_sel else TRAIL_WIDTH) * 0.5
		var peak := 0.95 if is_sel else 0.6 * dim
		for i in range(1, n):
			if floors[i] >= limit or floors[i - 1] >= limit:
				continue
			var a := pts[i - 1]
			var b := pts[i]
			var seg := b - a
			if seg.length() > TRAIL_JUMP:
				continue
			var flat := Vector3(seg.x, 0.0, seg.z)
			if flat.length() < 0.001:
				continue
			var side := Vector3(-flat.z, 0.0, flat.x).normalized() * half
			var a0 := peak * float(i - 1) / float(n - 1)
			var a1 := peak * float(i) / float(n - 1)
			var ca := Color(base, a0)
			var cb := Color(base, a1)
			var lift := Vector3(0.0, TRAIL_LIFT + (0.01 if is_sel else 0.0), 0.0)
			for v in [[a - side, ca], [a + side, ca], [b + side, cb], [a - side, ca], [b + side, cb], [b - side, cb]]:
				verts.append(v[0] + lift)
				cols.append(v[1])
			trail_alpha_min = minf(trail_alpha_min, a0)
			trail_alpha_max = maxf(trail_alpha_max, a1)
			if is_sel:
				trail_selected_vertices += 6
	if verts.is_empty():
		return
	trail_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in verts.size():
		trail_mesh.surface_set_color(cols[i])
		trail_mesh.surface_add_vertex(verts[i])
	trail_mesh.surface_end()
	trail_vertex_count = verts.size()
