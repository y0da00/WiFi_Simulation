extends RefCounted

const Kit = preload("res://rl/visual_kit.gd")
const OPEN_ANGLE = deg_to_rad(88.0)
const TRIGGER_RADIUS = 1.8
const HOLD_SECONDS = 0.45
const SWING_RATE = 5.5
const SETTLE_EPS = 0.0005
const MERGE_DIST = 0.3
const MIN_WIDTH = 0.3
const MAX_WIDTH = 3.2
const JAMB = 0.035
const CASING_W = 0.075
const CASING_T = 0.018
const BAND_W = 0.024
const BAND_T = 0.012
const CROWN_H = 0.028
const CROWN_OVER = 0.018
const LEAF_GAP = 0.004
const FLOOR_GAP = 0.012
const RECESS = 0.008
const BLOCK_RADIUS = 1.6
const BELOW_TOLERANCE = 0.4
const ABOVE_TOLERANCE = 2.6

var doors := []
var blocked_points := []
var hidden := false


static func door_specs(loader) -> Array:
	var specs := []
	for piece in loader.pieces("doors"):
		var poly: PackedVector2Array = loader.plan(piece[0])
		if poly.size() < 3:
			continue
		var axis: Dictionary = loader.segment_axis(poly)
		var p0: Vector2 = axis.p0
		var p1: Vector2 = axis.p1
		var width := p0.distance_to(p1)
		if width < MIN_WIDTH or width > MAX_WIDTH:
			continue
		var level: int = loader.piece_level("doors", piece)
		var center := (p0 + p1) * 0.5
		var dup := false
		for s in specs:
			if int(s.level) == level and s.center.distance_to(center) < MERGE_DIST:
				dup = true
				break
		if dup:
			continue
		var depth := maxf(float(axis.thickness), 0.08)
		var wid: int = loader.find_wall_segment_near(Vector3(center.x, 0.0, center.y), level, 0.8)
		if wid >= 0:
			depth = maxf(depth, float(loader.get_wall_segment(wid).thickness) + 0.01)
		depth = clampf(depth, 0.08, 0.4)
		specs.append({"level": level, "center": center, "u": (p1 - p0) / width, "width": width,
			"height": clampf(float(piece[2]), 1.6, 3.2), "y0": float(piece[1]), "depth": depth})
	return specs


static func quad_prism(st: SurfaceTool, q: Array, z0: float, z1: float, grain: Vector3) -> void:
	Kit.add_hexa(st, [Vector3(q[0].x, q[0].y, z0), Vector3(q[1].x, q[1].y, z0), Vector3(q[2].x, q[2].y, z0), Vector3(q[3].x, q[3].y, z0),
		Vector3(q[0].x, q[0].y, z1), Vector3(q[1].x, q[1].y, z1), Vector3(q[2].x, q[2].y, z1), Vector3(q[3].x, q[3].y, z1)], Transform3D.IDENTITY, grain)


static func frame_mesh(width: float, height: float, depth: float) -> Mesh:
	var key := "door_frame_%d_%d_%d" % [roundi(width * 1000.0), roundi(height * 1000.0), roundi(depth * 1000.0)]
	var cached := Kit.cached_mesh(key)
	if cached != null:
		return cached
	var st := Kit.begin()
	var hw := width * 0.5
	var xi := hw - JAMB
	var yi := height - JAMB
	Kit.add_box(st, Vector3(-hw + JAMB * 0.5, yi * 0.5, 0.0), Vector3(JAMB, yi, depth), Transform3D.IDENTITY, Vector3.UP)
	Kit.add_box(st, Vector3(hw - JAMB * 0.5, yi * 0.5, 0.0), Vector3(JAMB, yi, depth), Transform3D.IDENTITY, Vector3.UP)
	Kit.add_box(st, Vector3(0.0, height - JAMB * 0.5, 0.0), Vector3(width, JAMB, depth), Transform3D.IDENTITY, Vector3.RIGHT)
	var xo := xi + CASING_W
	var yo := yi + CASING_W
	var xb := xo - BAND_W
	var yb := yo - BAND_W
	for s in [-1.0, 1.0]:
		var z0: float = s * depth * 0.5
		var z1: float = s * (depth * 0.5 + CASING_T)
		var z2: float = s * (depth * 0.5 + CASING_T + BAND_T)
		quad_prism(st, [Vector2(-xo, 0.0), Vector2(-xi, 0.0), Vector2(-xi, yi), Vector2(-xo, yo)], z0, z1, Vector3.UP)
		quad_prism(st, [Vector2(xi, 0.0), Vector2(xo, 0.0), Vector2(xo, yo), Vector2(xi, yi)], z0, z1, Vector3.UP)
		quad_prism(st, [Vector2(-xi, yi), Vector2(xi, yi), Vector2(xo, yo), Vector2(-xo, yo)], z0, z1, Vector3.RIGHT)
		quad_prism(st, [Vector2(-xo, 0.0), Vector2(-xb, 0.0), Vector2(-xb, yb), Vector2(-xo, yo)], z1, z2, Vector3.UP)
		quad_prism(st, [Vector2(xb, 0.0), Vector2(xo, 0.0), Vector2(xo, yo), Vector2(xb, yb)], z1, z2, Vector3.UP)
		quad_prism(st, [Vector2(-xb, yb), Vector2(xb, yb), Vector2(xo, yo), Vector2(-xo, yo)], z1, z2, Vector3.RIGHT)
		var cz: float = s * (depth * 0.5 + (CASING_T + BAND_T + 0.008) * 0.5)
		Kit.add_box(st, Vector3(0.0, yo + CROWN_H * 0.5, cz), Vector3((xo + CROWN_OVER) * 2.0, CROWN_H, CASING_T + BAND_T + 0.008), Transform3D.IDENTITY, Vector3.RIGHT)
		var lz: float = s * (depth * 0.5 + (CASING_T + BAND_T + 0.016) * 0.5)
		Kit.add_box(st, Vector3(0.0, yo + CROWN_H + 0.007, lz), Vector3((xo + CROWN_OVER * 1.6) * 2.0, 0.014, CASING_T + BAND_T + 0.016), Transform3D.IDENTITY, Vector3.RIGHT)
	return Kit.store_mesh(key, Kit.commit(st))


static func leaf_layout(leaf_w: float, leaf_h: float) -> Dictionary:
	var stile := clampf(leaf_w * 0.14, 0.07, 0.13)
	var top_rail := stile
	var mid_rail := stile * 1.25
	var bottom_rail := stile * 1.7
	var y0 := FLOOR_GAP
	var lower0 := y0 + bottom_rail
	var mid0 := y0 + leaf_h * 0.36
	var mid1 := mid0 + mid_rail
	var upper1 := y0 + leaf_h - top_rail
	return {"stile": stile, "y0": y0, "y1": y0 + leaf_h, "panels": [[lower0, mid0], [mid1, upper1]],
		"rails": [[y0, lower0], [mid0, mid1], [upper1, y0 + leaf_h]]}


static func leaf_mesh(leaf_w: float, leaf_h: float, thick: float) -> Mesh:
	var key := "door_leaf_%d_%d_%d" % [roundi(leaf_w * 1000.0), roundi(leaf_h * 1000.0), roundi(thick * 1000.0)]
	var cached := Kit.cached_mesh(key)
	if cached != null:
		return cached
	var lay := leaf_layout(leaf_w, leaf_h)
	var st := Kit.begin()
	var sw: float = lay.stile
	var y0: float = lay.y0
	var y1: float = lay.y1
	var core_t := thick - RECESS * 2.0
	Kit.add_box(st, Vector3(leaf_w * 0.5, (y0 + y1) * 0.5, 0.0), Vector3(leaf_w - sw * 2.0 + 0.02, y1 - y0 - 0.02, core_t), Transform3D.IDENTITY, Vector3.UP)
	Kit.add_box(st, Vector3(sw * 0.5, (y0 + y1) * 0.5, 0.0), Vector3(sw, y1 - y0, thick), Transform3D.IDENTITY, Vector3.UP)
	Kit.add_box(st, Vector3(leaf_w - sw * 0.5, (y0 + y1) * 0.5, 0.0), Vector3(sw, y1 - y0, thick), Transform3D.IDENTITY, Vector3.UP)
	for r in lay.rails:
		Kit.add_box(st, Vector3(leaf_w * 0.5, (r[0] + r[1]) * 0.5, 0.0), Vector3(leaf_w - sw * 2.0, r[1] - r[0], thick), Transform3D.IDENTITY, Vector3.RIGHT)
	var mw := 0.018
	var mt := RECESS * 0.7
	for p in lay.panels:
		var px0 := sw
		var px1 := leaf_w - sw
		var py0: float = p[0]
		var py1: float = p[1]
		for s in [-1.0, 1.0]:
			var zc: float = s * core_t * 0.5
			var zm: float = s * (core_t * 0.5 + mt)
			quad_prism(st, [Vector2(px0, py0), Vector2(px0 + mw, py0 + mw), Vector2(px0 + mw, py1 - mw), Vector2(px0, py1)], zc, zm, Vector3.UP)
			quad_prism(st, [Vector2(px1 - mw, py0 + mw), Vector2(px1, py0), Vector2(px1, py1), Vector2(px1 - mw, py1 - mw)], zc, zm, Vector3.UP)
			quad_prism(st, [Vector2(px0, py0), Vector2(px1, py0), Vector2(px1 - mw, py0 + mw), Vector2(px0 + mw, py0 + mw)], zc, zm, Vector3.RIGHT)
			quad_prism(st, [Vector2(px0 + mw, py1 - mw), Vector2(px1 - mw, py1 - mw), Vector2(px1, py1), Vector2(px0, py1)], zc, zm, Vector3.RIGHT)
			var fi := mw + 0.014
			var bevel := 0.012
			var fz0: float = zc
			var fz1: float = s * (core_t * 0.5 + RECESS * 0.45)
			Kit.add_hexa(st, [
				Vector3(px0 + fi, py0 + fi, fz0), Vector3(px1 - fi, py0 + fi, fz0), Vector3(px1 - fi, py1 - fi, fz0), Vector3(px0 + fi, py1 - fi, fz0),
				Vector3(px0 + fi + bevel, py0 + fi + bevel, fz1), Vector3(px1 - fi - bevel, py0 + fi + bevel, fz1),
				Vector3(px1 - fi - bevel, py1 - fi - bevel, fz1), Vector3(px0 + fi + bevel, py1 - fi - bevel, fz1)], Transform3D.IDENTITY, Vector3.UP)
	var mesh := Kit.commit(st)
	mesh.set_meta("panel_count", lay.panels.size())
	return Kit.store_mesh(key, mesh)


static func handle_height(leaf_h: float) -> float:
	return clampf(1.0, leaf_h * 0.35, leaf_h * 0.55)


static func handles_mesh(leaf_w: float, leaf_h: float, thick: float) -> Mesh:
	var key := "door_handles_%d_%d_%d" % [roundi(leaf_w * 1000.0), roundi(leaf_h * 1000.0), roundi(thick * 1000.0)]
	var cached := Kit.cached_mesh(key)
	if cached != null:
		return cached
	var st := Kit.begin()
	var xl := leaf_w - 0.065
	var yh := handle_height(leaf_h)
	var half := thick * 0.5
	for s in [-1.0, 1.0]:
		Kit.add_box(st, Vector3(xl, yh - 0.035, s * (half + 0.004)), Vector3(0.036, 0.21, 0.008))
		Kit.add_box(st, Vector3(xl, yh, s * (half + 0.008 + 0.021)), Vector3(0.02, 0.02, 0.042))
		Kit.add_box(st, Vector3(xl - 0.056, yh, s * (half + 0.008 + 0.042)), Vector3(0.132, 0.018, 0.016))
		Kit.add_box(st, Vector3(xl - 0.118, yh - 0.004, s * (half + 0.008 + 0.036)), Vector3(0.018, 0.024, 0.02))
		Kit.add_box(st, Vector3(xl, yh - 0.1, s * (half + 0.0095)), Vector3(0.012, 0.024, 0.003))
	for hy in [FLOOR_GAP + 0.22, FLOOR_GAP + leaf_h - 0.22]:
		Kit.add_cylinder(st, Vector3(-0.002, hy - 0.05, 0.0), 0.1, 0.009, 0.009, 10, true)
	var mesh := Kit.commit(st)
	mesh.set_meta("handle_count", 2)
	return Kit.store_mesh(key, mesh)


static func make_door(spec: Dictionary, translucent := false) -> Dictionary:
	var width: float = spec.width
	var height: float = spec.height
	var depth: float = spec.depth
	var u: Vector2 = spec.u
	var x_axis := Vector3(u.x, 0.0, u.y)
	var z_axis := x_axis.cross(Vector3.UP).normalized()
	var root := Node3D.new()
	root.name = "Door"
	root.transform = Transform3D(Basis(x_axis, Vector3.UP, z_axis), Vector3(spec.center.x, spec.y0, spec.center.y))
	root.set_meta("door_visual", true)
	root.set_meta("floor", int(spec.level))
	var wood := Kit.door_wood(translucent)
	var frame := MeshInstance3D.new()
	frame.name = "Frame"
	frame.mesh = frame_mesh(width, height, depth)
	frame.material_override = wood
	frame.set_meta("door_part", "frame")
	root.add_child(frame)
	var xi := width * 0.5 - JAMB
	var yi := height - JAMB
	var leaf_w := xi * 2.0 - LEAF_GAP * 2.0
	var leaf_h := yi - FLOOR_GAP - LEAF_GAP
	var thick := clampf(depth * 0.4, 0.035, 0.045)
	var pivot := Node3D.new()
	pivot.name = "HingePivot"
	pivot.position = Vector3(-xi + LEAF_GAP, 0.0, 0.0)
	pivot.set_meta("door_part", "hinge")
	root.add_child(pivot)
	var leaf := MeshInstance3D.new()
	leaf.name = "Leaf"
	leaf.mesh = leaf_mesh(leaf_w, leaf_h, thick)
	leaf.material_override = wood
	leaf.set_meta("door_part", "leaf")
	leaf.set_meta("panel_count", 2)
	pivot.add_child(leaf)
	var handles := MeshInstance3D.new()
	handles.name = "Handles"
	handles.mesh = handles_mesh(leaf_w, leaf_h, thick)
	handles.material_override = Kit.handle_material()
	handles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	handles.set_meta("door_part", "handles")
	handles.set_meta("handle_count", 2)
	pivot.add_child(handles)
	return {"root": root, "pivot": pivot, "leaf": leaf, "handles": handles, "frame": frame, "level": int(spec.level),
		"width": width, "height": height, "angle": 0.0, "target": 0.0, "hold": 0.0, "dir": 1.0, "blocked": false}


static func build_doors(loader, level_nodes: Array, translucent := false) -> Array:
	var out := []
	for level in level_nodes:
		if not is_instance_valid(level):
			continue
		for child in level.get_children():
			if child.has_meta("door_visual"):
				level.remove_child(child)
				child.queue_free()
	var n := 0
	for spec in door_specs(loader):
		var li := int(spec.level)
		if li < 0 or li >= level_nodes.size() or not is_instance_valid(level_nodes[li]):
			continue
		var door := make_door(spec, translucent)
		door.root.name = "Door%d" % n
		n += 1
		level_nodes[li].add_child(door.root)
		out.append(door)
	return out


func setup(list: Array) -> void:
	doors = list
	for d in doors:
		d.angle = 0.0
		d.target = 0.0
		d.hold = 0.0
	if hidden:
		apply_hidden()


static func set_door_visible(d: Dictionary, on: bool) -> void:
	for key in ["root", "frame", "leaf", "handles"]:
		var node = d.get(key)
		if node is Node3D and is_instance_valid(node):
			node.visible = on


static func set_doors_visible(list: Array, on: bool) -> void:
	for d in list:
		if d is Dictionary:
			set_door_visible(d, on)


func set_hidden(on: bool) -> void:
	hidden = on
	apply_hidden()


func apply_hidden() -> void:
	set_doors_visible(doors, not hidden)
	if not hidden:
		return
	for d in doors:
		d.angle = 0.0
		d.target = 0.0
		d.hold = 0.0
		if is_instance_valid(d.pivot):
			d.pivot.rotation.y = 0.0


func is_hidden() -> bool:
	return hidden


func clear() -> void:
	doors = []
	blocked_points = []


func door_count() -> int:
	return doors.size()


func set_blocked_points(points: Array) -> void:
	if points == blocked_points:
		return
	blocked_points = points.duplicate()
	for d in doors:
		if is_instance_valid(d.root):
			d.blocked = is_near_blocked(d)


func is_near_blocked(d: Dictionary) -> bool:
	if not is_instance_valid(d.root) or blocked_points.is_empty():
		return false
	var o: Vector3 = door_origin(d)
	for p in blocked_points:
		if p is Vector3 and Vector2(p.x - o.x, p.z - o.z).length() < BLOCK_RADIUS and absf(p.y - o.y) < 1.5:
			return true
	return false


func set_door_blocked(index: int, blocked: bool) -> void:
	if index >= 0 and index < doors.size():
		doors[index].blocked = blocked


static func door_origin(d: Dictionary) -> Vector3:
	var root: Node3D = d.root
	return root.global_transform.origin if root.is_inside_tree() else root.transform.origin


static func door_normal(d: Dictionary) -> Vector3:
	var root: Node3D = d.root
	return (root.global_transform.basis.z if root.is_inside_tree() else root.transform.basis.z).normalized()


func update(delta: float, people: Array) -> void:
	if hidden:
		return
	var r2 := TRIGGER_RADIUS * TRIGGER_RADIUS
	var blend := 1.0 - exp(-SWING_RATE * maxf(delta, 0.0))
	for d in doors:
		var pivot: Node3D = d.pivot
		if not is_instance_valid(pivot):
			continue
		if d.blocked:
			d.hold = 0.0
			d.target = 0.0
		else:
			var o := door_origin(d)
			var n := door_normal(d)
			var best := INF
			var side := 0.0
			for p in people:
				if not p is Vector3:
					continue
				var dy: float = p.y - o.y
				if dy < -BELOW_TOLERANCE or dy > ABOVE_TOLERANCE:
					continue
				var dx: float = p.x - o.x
				var dz: float = p.z - o.z
				var dd := dx * dx + dz * dz
				if dd <= r2 and dd < best:
					best = dd
					side = dx * n.x + dz * n.z
			if best < INF:
				if absf(d.angle) < deg_to_rad(3.0) or d.hold <= 0.0 and absf(d.target) < 0.001:
					d.dir = 1.0 if side >= 0.0 else -1.0
				d.hold = HOLD_SECONDS
			else:
				d.hold = maxf(d.hold - delta, 0.0)
			d.target = OPEN_ANGLE * d.dir if d.hold > 0.0 else 0.0
		var prev: float = d.angle
		var next: float = lerpf(prev, d.target, blend)
		if absf(next - d.target) < SETTLE_EPS:
			next = d.target
		if next != prev:
			d.angle = next
			pivot.rotation.y = next


func open_amount(index: int) -> float:
	if index < 0 or index >= doors.size():
		return 0.0
	return absf(float(doors[index].angle))
