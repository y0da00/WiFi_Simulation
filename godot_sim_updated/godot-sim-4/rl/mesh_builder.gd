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
const STEP_TARGET_RISE = 0.18
const MIN_STEPS = 4
const MAX_STEPS = 32
const STAIR_COLOR = Color(0.78, 0.75, 0.70)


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
	var stair_data = collect_stair_flights(loader, nav)
	for kind in BuildingLoader.COLORS:
		var mat = StandardMaterial3D.new()
		mat.albedo_color = STAIR_COLOR if kind == "stairs" else BuildingLoader.COLORS[kind]
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		if kind == "doors" and transparent_doors:
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			mat.albedo_color.a = 0.35
		if kind == "windows":
			mat.albedo_color = Color(0.62, 0.82, 0.95, 0.3)
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		var tools = {}
		for piece in loader.pieces(kind):
			if kind == "stairs_elevators" and overlaps_stair_flight(piece, stair_data.flights):
				continue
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
		if kind == "stairs":
			var max_lvl = max(loader.levels.size() - 1, 0)
			for s in stair_data.synth:
				var lvl = clampi(loader.level_of((s.z0 + s.z1) * 0.5), 0, max_lvl)
				if not tools.has(lvl):
					var st = SurfaceTool.new()
					st.begin(Mesh.PRIMITIVE_TRIANGLES)
					tools[lvl] = st
				add_stair_flight(tools[lvl], s.mid_low, s.u, s.across, s.run, s.width, s.z0, s.z1)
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


static func add_quad(st: SurfaceTool, a0: Vector3, b0: Vector3, b1: Vector3, a1: Vector3) -> void:
	for v in [a0, b0, b1, a0, b1, a1]:
		st.add_vertex(v)


static func add_walls(st: SurfaceTool, poly: PackedVector2Array, y0: float, y1: float) -> void:
	var n = poly.size()
	for i in n:
		var a = poly[i]
		var b = poly[(i + 1) % n]
		if a.is_equal_approx(b):
			continue
		var edge = b - a
		st.set_normal(Vector3(edge.y, 0.0, -edge.x).normalized())
		add_quad(st, Vector3(a.x, y0, a.y), Vector3(b.x, y0, b.y), Vector3(b.x, y1, b.y), Vector3(a.x, y1, a.y))


static func stair_footprint(origin: Vector2, u: Vector2, across: Vector2, length: float, width: float) -> PackedVector2Array:
	var half = width * 0.5
	return PackedVector2Array([
		origin - across * half,
		origin + u * length - across * half,
		origin + u * length + across * half,
		origin + across * half,
	])


static func add_stair(st: SurfaceTool, f) -> void:
	var l0 := Vector2(f["low"][0][0], f["low"][0][1])
	var l1 := Vector2(f["low"][1][0], f["low"][1][1])
	var h0 := Vector2(f["high"][0][0], f["high"][0][1])
	var h1 := Vector2(f["high"][1][0], f["high"][1][1])
	var mid_low := (l0 + l1) * 0.5
	var mid_high := (h0 + h1) * 0.5
	var run := mid_high - mid_low
	var length := run.length()
	if length <= 0.0001:
		return
	var width := l0.distance_to(l1)
	if width <= 0.0001:
		return
	var u := run / length
	var across := Vector2(u.y, -u.x)
	var clip_poly := plan(f["outline"]) if f.get("clip", false) else PackedVector2Array()
	add_stair_flight(st, mid_low, u, across, length, width, float(f["z0"]), float(f["z1"]), clip_poly)


static func add_stair_flight(st: SurfaceTool, origin: Vector2, u: Vector2, across: Vector2, length: float, width: float, z0: float, z1: float, clip_poly := PackedVector2Array()) -> void:
	if length <= 0.0001 or width <= 0.0001:
		return
	if z1 < z0:
		origin = origin + u * length
		u = -u
		across = -across
		var tmp = z0
		z0 = z1
		z1 = tmp
	var rise := z1 - z0
	var half := width * 0.5
	var thick := BuildingLoader.STAIR_THICKNESS
	var steps := clampi(int(round(rise / STEP_TARGET_RISE)), MIN_STEPS, MAX_STEPS) if rise >= MIN_RISE else 1
	var dx := length / float(steps)
	var dy := rise / float(steps)
	var slope_normal := Vector3(-u.x * rise, length, -u.y * rise).normalized()
	var riser_normal := Vector3(-u.x, 0.0, -u.y).normalized()
	for k in steps:
		var x0 := float(k) * dx
		var x1 := float(k + 1) * dx
		var y_prev := z0 + float(k) * dy
		var y_top := z0 + float(k + 1) * dy
		var step_rect := PackedVector2Array([
			origin + u * x0 - across * half,
			origin + u * x1 - across * half,
			origin + u * x1 + across * half,
			origin + u * x0 + across * half,
		])
		var shapes = Geometry2D.intersect_polygons(step_rect, clip_poly) if clip_poly.size() >= 3 else [step_rect]
		for poly in shapes:
			if poly.size() < 3:
				continue
			var tris = triangulate(poly)
			if tris.is_empty():
				continue
			add_cap(st, poly, tris, y_top, Vector3.UP)
			var bots = PackedFloat32Array()
			for p in poly:
				var along = clamp((p - origin).dot(u) / length, 0.0, 1.0)
				bots.append(z0 + rise * along - thick)
			st.set_normal(-slope_normal)
			for t in tris:
				st.add_vertex(Vector3(poly[t].x, bots[t], poly[t].y))
			var area_sign := 1.0 if signed_poly_area(poly) >= 0.0 else -1.0
			var n = poly.size()
			for i in n:
				var j = (i + 1) % n
				var a = poly[i]
				var b = poly[j]
				if a.is_equal_approx(b):
					continue
				var ax = (a - origin).dot(u)
				var bx = (b - origin).dot(u)
				if k < steps - 1 and abs(ax - x1) < 0.002 and abs(bx - x1) < 0.002:
					continue
				if k > 0 and abs(ax - x0) < 0.002 and abs(bx - x0) < 0.002:
					st.set_normal(riser_normal)
					add_quad(st, Vector3(a.x, y_prev, a.y), Vector3(b.x, y_prev, b.y), Vector3(b.x, y_top, b.y), Vector3(a.x, y_top, a.y))
					continue
				var edge = b - a
				var normal = Vector3(edge.y * area_sign, 0.0, -edge.x * area_sign).normalized()
				st.set_normal(normal)
				add_quad(st, Vector3(a.x, bots[i], a.y), Vector3(b.x, bots[j], b.y), Vector3(b.x, y_top, b.y), Vector3(a.x, y_top, a.y))


static func collect_stair_flights(loader, nav) -> Dictionary:
	var flights = []
	var explicit = []
	for f in loader.pieces("stairs"):
		var l0 := Vector2(f["low"][0][0], f["low"][0][1])
		var l1 := Vector2(f["low"][1][0], f["low"][1][1])
		var h0 := Vector2(f["high"][0][0], f["high"][0][1])
		var h1 := Vector2(f["high"][1][0], f["high"][1][1])
		var mid_low := (l0 + l1) * 0.5
		var run := (h0 + h1) * 0.5 - mid_low
		var length := run.length()
		var width := l0.distance_to(l1)
		if length <= 0.0001 or width <= 0.0001:
			continue
		var u := run / length
		var across := Vector2(u.y, -u.x)
		var rect = stair_footprint(mid_low, u, across, length, width)
		var polys = [rect]
		if f.get("clip", false):
			var outline = plan(f["outline"])
			if outline.size() >= 3:
				polys = Geometry2D.intersect_polygons(rect, outline)
		var z0 := float(f["z0"])
		var z1 := float(f["z1"])
		for poly in polys:
			if poly.size() < 3:
				continue
			var entry = {"poly": poly, "rect": NavBounds.of(poly).grow(0.05), "z0": min(z0, z1), "z1": max(z0, z1)}
			flights.append(entry)
			explicit.append(entry)
	var synth = []
	if nav != null:
		for s in nav.stairs:
			if s.kind == "plan":
				continue
			var poly: PackedVector2Array = s.box()
			if poly.size() < 3:
				continue
			var s_rect = NavBounds.of(poly).grow(0.05)
			var sz0 = min(float(s.z0), float(s.z1))
			var sz1 = max(float(s.z0), float(s.z1))
			var covered = false
			for e in explicit:
				if e.z1 <= sz0 + 0.2 or e.z0 >= sz1 - 0.2 or not e.rect.intersects(s_rect):
					continue
				for inter in Geometry2D.intersect_polygons(poly, e.poly):
					if inter.size() >= 3 and poly_area(inter) > 0.1:
						covered = true
						break
				if covered:
					break
			if covered:
				continue
			synth.append(s)
			flights.append({"poly": poly, "rect": s_rect, "z0": sz0, "z1": sz1})
	return {"flights": flights, "synth": synth}


static func overlaps_stair_flight(piece, flights: Array) -> bool:
	if flights.is_empty():
		return false
	var poly = plan(piece[0])
	if poly.size() < 3:
		return false
	var y0: float = piece[1]
	var y1: float = y0 + float(piece[2])
	var area = NavBounds.of(poly).grow(0.05)
	for f in flights:
		if f.z1 <= y0 - 0.5 or f.z0 >= y1 + 0.5:
			continue
		if not f.rect.intersects(area):
			continue
		if not Geometry2D.intersect_polygons(poly, f.poly).is_empty():
			return true
	return false


static func signed_poly_area(poly: PackedVector2Array) -> float:
	var total = 0.0
	for i in poly.size():
		var a = poly[i]
		var b = poly[(i + 1) % poly.size()]
		total += a.x * b.y - b.x * a.y
	return total * 0.5


static func poly_area(poly: PackedVector2Array) -> float:
	return abs(signed_poly_area(poly))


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
