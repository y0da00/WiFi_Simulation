extends RefCounted

const BuildingLoader = preload("res://building_loader.gd")

const SHAFT_KINDS = ["stairs_elevators", "landings"]
const SLAB_KINDS = ["floors", "ceilings"]
const SLAB_GAP = 0.01
const SLAB_MIN = 0.03
const EDGE = 0.02
const COLUMN_JOIN = 1.0
const SAME_CENTER = 0.1
const SAME_AREA = 0.1
const HEAD_ROOM = 2.15
const STAIR_PAD = 0.12
const MIN_RISE = 0.05


static func build(loader, parent: Node3D, transparent_doors := false, nav = null) -> Dictionary:
	var level_nodes = []
	var floor_nodes = []
	var ceiling_nodes = []
	for i in loader.levels.size():
		var level = Node3D.new()
		level.name = "Level%d" % (i + 1)
		level_nodes.append(level)
		floor_nodes.append(Node3D.new())
		ceiling_nodes.append(Node3D.new())
		level.add_child(floor_nodes[i])
		level.add_child(ceiling_nodes[i])
		parent.add_child(level)
	var columns = collect_columns(loader)
	var ramps = collect_ramps(loader, nav)
	var bottoms = slab_bottoms(loader)
	for kind in BuildingLoader.COLORS:
		var mat = StandardMaterial3D.new()
		mat.albedo_color = BuildingLoader.COLORS[kind]
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		if kind == "doors" and transparent_doors:
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			mat.albedo_color.a = 0.35
		if kind == "windows":
			mat.albedo_color = Color(0.62, 0.82, 0.95, 0.3)
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		var tools = {}
		for piece in loader.pieces(kind):
			var i = loader.piece_level(kind, piece)
			if not tools.has(i):
				var st = SurfaceTool.new()
				st.begin(Mesh.PRIMITIVE_TRIANGLES)
				tools[i] = st
			if kind == "stairs":
				add_stair(tools[i], piece)
			elif kind in SLAB_KINDS:
				var thickness = trimmed_thickness(piece, bottoms) if kind == "ceilings" else -1.0
				add_piece(tools[i], piece, slab_openings(piece, columns, ramps), thickness)
			else:
				add_piece(tools[i], piece)
		for i in tools:
			var mesh = tools[i].commit()
			if mesh.get_surface_count() == 0:
				continue
			mesh.surface_set_material(0, mat)
			var node = MeshInstance3D.new()
			node.name = kind
			node.mesh = mesh
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var holder = ceiling_nodes[i] if kind == "ceilings" else floor_nodes[i] if kind == "floors" else level_nodes[i]
			holder.add_child(node)
	return {"levels": level_nodes, "floors": floor_nodes, "ceilings": ceiling_nodes}


static func plan(points) -> PackedVector2Array:
	var pts = PackedVector2Array()
	for p in points:
		pts.append(Vector2(p[0], p[1]))
	return pts


static func add_piece(st: SurfaceTool, piece, extra_holes := [], thickness := -1.0) -> void:
	var outline = plan(piece[0])
	if outline.size() < 3:
		return
	var y0: float = piece[1]
	var y1: float = y0 + (float(piece[2]) if thickness < 0.0 else thickness)
	var holes = []
	for h in piece[3]:
		var hole = plan(h)
		if hole.size() >= 3:
			holes.append(hole)
	if not extra_holes.is_empty():
		holes.append_array(extra_holes)
		holes = merge_holes(holes)
	var parts = cut_holes(outline, holes)
	for part in parts:
		var tris = triangulate(part)
		add_cap(st, part, tris, y1, Vector3.UP)
		add_cap(st, part, tris, y0, Vector3.DOWN)
	add_walls(st, outline, y0, y1)
	for hole in holes:
		for rim in Geometry2D.intersect_polygons(hole, outline):
			add_walls(st, rim, y0, y1)


static func cut_holes(outline: PackedVector2Array, holes: Array) -> Array:
	var parts = [outline]
	for hole in holes:
		var lo = hole[0].x
		var hi = hole[0].x
		for p in hole:
			lo = min(lo, p.x)
			hi = max(hi, p.x)
		var mid = (lo + hi) * 0.5
		var next = []
		for part in parts:
			if Geometry2D.intersect_polygons(part, hole).is_empty():
				next.append(part)
				continue
			var box = NavBounds.of(part).merge(NavBounds.of(hole)).grow(1.0)
			var left = PackedVector2Array([Vector2(box.position.x, box.position.y), Vector2(mid, box.position.y), Vector2(mid, box.end.y), Vector2(box.position.x, box.end.y)])
			var right = PackedVector2Array([Vector2(mid, box.position.y), Vector2(box.end.x, box.position.y), Vector2(box.end.x, box.end.y), Vector2(mid, box.end.y)])
			for half in [left, right]:
				for piece in Geometry2D.intersect_polygons(part, half):
					var cw = Geometry2D.is_polygon_clockwise(piece)
					for rest in Geometry2D.clip_polygons(piece, hole):
						if rest.size() < 3:
							continue
						if Geometry2D.is_polygon_clockwise(rest) != cw and Geometry2D.is_point_in_polygon(rest[0], piece):
							continue
						next.append(rest)
		parts = next
	return parts


static func triangulate(poly: PackedVector2Array) -> PackedInt32Array:
	var tris = Geometry2D.triangulate_polygon(poly)
	if not tris.is_empty():
		return tris
	var all = Geometry2D.triangulate_delaunay(poly)
	var kept = PackedInt32Array()
	for t in range(0, all.size(), 3):
		var c = (poly[all[t]] + poly[all[t + 1]] + poly[all[t + 2]]) / 3.0
		if Geometry2D.is_point_in_polygon(c, poly):
			kept.append(all[t])
			kept.append(all[t + 1])
			kept.append(all[t + 2])
	return kept


static func add_cap(st: SurfaceTool, poly: PackedVector2Array, tris: PackedInt32Array, y: float, normal: Vector3) -> void:
	st.set_normal(normal)
	for t in tris:
		st.add_vertex(Vector3(poly[t].x, y, poly[t].y))


static func add_walls(st: SurfaceTool, poly: PackedVector2Array, y0: float, y1: float) -> void:
	var n = poly.size()
	for i in n:
		var a = poly[i]
		var b = poly[(i + 1) % n]
		if a.is_equal_approx(b):
			continue
		var edge = b - a
		st.set_normal(Vector3(edge.y, 0.0, -edge.x).normalized())
		var a0 = Vector3(a.x, y0, a.y)
		var b0 = Vector3(b.x, y0, b.y)
		var a1 = Vector3(a.x, y1, a.y)
		var b1 = Vector3(b.x, y1, b.y)
		for v in [a0, b0, b1, a0, b1, a1]:
			st.add_vertex(v)


static func add_stair(st: SurfaceTool, f) -> void:
	var l0 := Vector2(f["low"][0][0], f["low"][0][1])
	var l1 := Vector2(f["low"][1][0], f["low"][1][1])
	var h0 := Vector2(f["high"][0][0], f["high"][0][1])
	var h1 := Vector2(f["high"][1][0], f["high"][1][1])
	var z0: float = f["z0"]
	var z1: float = f["z1"]
	var run := (h0 + h1) / 2 - (l0 + l1) / 2
	var length := run.length()
	if length <= 0.0001:
		return
	var u := run / length
	var across := Vector2(u.y, -u.x)
	var start := l0 if (l1 - l0).dot(across) > 0 else l1
	var depth := l0.distance_to(l1)
	var side := Vector2(-u.y, u.x)
	var rect = PackedVector2Array([start, start + u * length, start + u * length - side * depth, start - side * depth])
	var shapes = [rect]
	if f.get("clip", false):
		var outline = plan(f["outline"])
		shapes = Geometry2D.intersect_polygons(rect, outline) if outline.size() >= 3 else []
	var thick = BuildingLoader.STAIR_THICKNESS
	var rise = z1 - z0
	var slope_normal = Vector3(-u.x * rise, length, -u.y * rise).normalized()
	for poly in shapes:
		if poly.size() < 3:
			continue
		var tris = triangulate(poly)
		var tops = PackedFloat32Array()
		for p in poly:
			tops.append(z0 + rise * (p - start).dot(u) / length)
		st.set_normal(slope_normal)
		for t in tris:
			st.add_vertex(Vector3(poly[t].x, tops[t], poly[t].y))
		st.set_normal(-slope_normal)
		for t in tris:
			st.add_vertex(Vector3(poly[t].x, tops[t] - thick, poly[t].y))
		var n = poly.size()
		for i in n:
			var j = (i + 1) % n
			var a = poly[i]
			var b = poly[j]
			if a.is_equal_approx(b):
				continue
			var edge = b - a
			st.set_normal(Vector3(edge.y, 0.0, -edge.x).normalized())
			var a0 = Vector3(a.x, tops[i] - thick, a.y)
			var b0 = Vector3(b.x, tops[j] - thick, b.y)
			var a1 = Vector3(a.x, tops[i], a.y)
			var b1 = Vector3(b.x, tops[j], b.y)
			for v in [a0, b0, b1, a0, b1, a1]:
				st.add_vertex(v)


static func poly_area(poly: PackedVector2Array) -> float:
	var total = 0.0
	for i in poly.size():
		var a = poly[i]
		var b = poly[(i + 1) % poly.size()]
		total += a.x * b.y - b.x * a.y
	return abs(total) * 0.5


static func poly_center(poly: PackedVector2Array) -> Vector2:
	var total = Vector2.ZERO
	for p in poly:
		total += p
	return total / poly.size()


static func slab_bottoms(loader) -> PackedFloat32Array:
	var result = PackedFloat32Array()
	for piece in loader.pieces("floors"):
		result.append(float(piece[1]))
	return result


static func trimmed_thickness(piece, bottoms: PackedFloat32Array) -> float:
	var y0: float = piece[1]
	var y1: float = y0 + float(piece[2])
	var top = y1
	for b in bottoms:
		if b > y0 + SLAB_MIN and b <= y1 + 0.001:
			top = min(top, b - SLAB_GAP)
	return top - y0


static func collect_columns(loader) -> Array:
	var items = []
	for kind in SHAFT_KINDS:
		for piece in loader.pieces(kind):
			var poly = plan(piece[0])
			if poly.size() < 3:
				continue
			items.append({"poly": poly, "y0": float(piece[1]), "y1": float(piece[1]) + float(piece[2]),
				"center": poly_center(poly), "area": poly_area(poly), "rect": NavBounds.of(poly).grow(0.05)})
	var columns = []
	for a in items:
		for b in items:
			if b.y0 < a.y1 - EDGE or b.y0 - a.y1 > COLUMN_JOIN:
				continue
			if a.center.distance_to(b.center) > SAME_CENTER:
				continue
			if abs(a.area - b.area) > SAME_AREA * max(a.area, b.area):
				continue
			columns.append({"poly": a.poly, "y0": a.y1 - EDGE, "y1": b.y0 + EDGE, "rect": a.rect})
	return columns


static func make_ramp(origin: Vector2, u: Vector2, side: Vector2, length: float, half: float, z0: float, z1: float, clip: PackedVector2Array) -> Dictionary:
	var reach = half + STAIR_PAD
	var end = origin + u * length
	var box = PackedVector2Array([origin + side * reach, end + side * reach, end - side * reach, origin - side * reach])
	return {"origin": origin, "u": u, "side": side, "length": length, "half": half, "z0": z0, "z1": z1, "clip": clip, "rect": NavBounds.of(box).grow(0.05)}


static func collect_ramps(loader, nav) -> Array:
	var ramps = []
	for f in loader.pieces("stairs"):
		var l0 := Vector2(f["low"][0][0], f["low"][0][1])
		var l1 := Vector2(f["low"][1][0], f["low"][1][1])
		var h0 := Vector2(f["high"][0][0], f["high"][0][1])
		var h1 := Vector2(f["high"][1][0], f["high"][1][1])
		var run := (h0 + h1) / 2 - (l0 + l1) / 2
		var length := run.length()
		if length <= 0.0001:
			continue
		var u := run / length
		var across := Vector2(u.y, -u.x)
		var start := l0 if (l1 - l0).dot(across) > 0 else l1
		var depth := l0.distance_to(l1)
		var side := Vector2(-u.y, u.x)
		var clip = plan(f["outline"]) if f.get("clip", false) else PackedVector2Array()
		ramps.append(make_ramp(start - side * depth * 0.5, u, side, length, depth * 0.5, float(f["z0"]), float(f["z1"]), clip))
	if nav != null:
		for s in nav.stairs:
			if s.kind == "plan":
				continue
			ramps.append(make_ramp(s.mid_low, s.u, s.across, s.run, s.width * 0.5, s.z0, s.z1, PackedVector2Array()))
	return ramps


static func ramp_cut(r: Dictionary, y0: float, y1: float) -> Array:
	var rise: float = r.z1 - r.z0
	if rise < MIN_RISE or y1 <= r.z0 + MIN_RISE or y0 >= r.z1 - EDGE:
		return []
	var from: float = r.length * clamp((y0 - HEAD_ROOM - r.z0) / rise, 0.0, 1.0)
	if r.length - from < EDGE:
		return []
	var reach: float = r.half + STAIR_PAD
	var a: Vector2 = r.origin + r.u * from
	var b: Vector2 = r.origin + r.u * r.length
	var poly = PackedVector2Array([a + r.side * reach, b + r.side * reach, b - r.side * reach, a - r.side * reach])
	if r.clip.size() >= 3:
		return Geometry2D.intersect_polygons(poly, r.clip)
	return [poly]


static func slab_openings(piece, columns: Array, ramps: Array) -> Array:
	var result = []
	var outline = plan(piece[0])
	if outline.size() < 3:
		return result
	var y0: float = piece[1]
	var y1: float = y0 + float(piece[2])
	var area = NavBounds.of(outline)
	for c in columns:
		if y0 >= c.y0 and y1 <= c.y1 and c.rect.intersects(area):
			result.append(c.poly)
	for r in ramps:
		if r.rect.intersects(area):
			for poly in ramp_cut(r, y0, y1):
				if poly.size() >= 3:
					result.append(poly)
	return result


static func merge_holes(holes: Array) -> Array:
	var merged = []
	for hole in holes:
		var current: PackedVector2Array = hole
		var again = true
		while again:
			again = false
			for i in merged.size():
				if Geometry2D.intersect_polygons(merged[i], current).is_empty():
					continue
				var joined = Geometry2D.merge_polygons(merged[i], current)
				if joined.size() != 1:
					continue
				current = joined[0]
				merged.remove_at(i)
				again = true
				break
		merged.append(current)
	return merged


class NavBounds:
	static func of(poly: PackedVector2Array) -> Rect2:
		var rect = Rect2(poly[0], Vector2.ZERO)
		for p in poly:
			rect = rect.expand(p)
		return rect
