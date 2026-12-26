extends RefCounted

const Kit = preload("res://rl/visual_kit.gd")
const DoorAnimator = preload("res://rl/door_animator.gd")

const DEFAULT_FILE = "res://server_data/draw.json"
const BUILDING_ARG = "--building="
const LEVEL_GAP = 1.5
const STAIR_THICKNESS = 0.15
const STAIR_OPENING_MARGIN = 0.25
const SLAB_CLEARANCE = 0.5
const SLAB_TOP_TOLERANCE = 0.05
const MIN_PART_AREA = 0.0005
const SPLIT_DEPTH = 6
const SHAFT_OVERLAP = 0.5
const STEP_HEIGHT = 0.18
const SLAB_KINDS = ["floors", "ceilings"]
const WALL_KIND = "walls"
const INTERIOR_PROBE = 0.35
const RUBBLE_CHUNKS = 16
const RUBBLE_COLOR = Color(0.62, 0.6, 0.56)
const RUBBLE_DARK = Color(0.42, 0.4, 0.37)
const EDGE_TEETH = 4
const TWIN_OVERLAP = 0.5
const THEME_DEFAULT = "default"
const THEME_BACKROOMS = "backrooms"
const THEMES = [THEME_DEFAULT, THEME_BACKROOMS]
const THEME_META = "theme_base_mat"
const THEME_CEILING_META = "backrooms_ceiling"
const BACKROOMS_CEILING_HEIGHT = 2.6
const BACKROOMS_CEILING_THICKNESS = 0.15
const BACKROOMS_CEILING_GAP = 0.3

enum {SOLID, SLAB, DOOR}
const BLOCKING = {"walls": SOLID, "railings": SOLID, "windows": SOLID, "stairs_elevators": SOLID, "elevators": SOLID,
	"floors": SLAB, "ceilings": SLAB, "doors": DOOR}

const COLORS = {
	"walls": Color(0.9, 0.9, 0.9), "railings": Color(0.3, 0.3, 0.3),
	"stairs_elevators": Color(0.6, 0.6, 0.65), "elevators": Color(0.45, 0.45, 0.55),
	"stairs": Color(0.6, 0.6, 0.65), "landings": Color(0.6, 0.6, 0.65),
	"floors": Color(0.58, 0.40, 0.24), "ceilings": Color(0.8, 0.8, 0.75),
	"doors": Color(0.45, 0.28, 0.12), "windows": Color(0.2, 0.5, 1.0)}

var data = {}
var obstacles = []
var levels = [0.0]
var source = ""
var stair_openings = []
var slab_holders = {}
var slab_mats = {}
var stair_nodes = []
var hidden_shafts = []
var wall_segments = []
var wall_nodes = {}
var wall_colliders = {}
var breached_walls = {}
var rubble_nodes = {}
var rubble_mat: StandardMaterial3D
var rubble_dark_mat: StandardMaterial3D
var door_visuals = []
var building_theme = THEME_DEFAULT


static func building_path() -> String:
	for arg in OS.get_cmdline_args() + OS.get_cmdline_user_args():
		if arg.begins_with(BUILDING_ARG):
			return arg.trim_prefix(BUILDING_ARG)
	return DEFAULT_FILE


static func read_text(path: String) -> String:
	return FileAccess.get_file_as_string(path)


func load_file(path: String = building_path()) -> String:
	source = path
	var text = read_text(path)
	if text == "":
		return "Cannot open %s" % path
	return parse(text)


func parse(text: String) -> String:
	var parsed = JSON.parse_string(text)
	if not parsed is Dictionary or not parsed.has("apartments"):
		return "The building file is broken"
	data = parsed
	wall_segments = []
	obstacles.clear()
	for apt in data.apartments:
		for kind in BLOCKING:
			for piece in apt.get(kind, []):
				add_obstacle(kind, piece)
	find_levels()
	return ""


static func plan(points) -> PackedVector2Array:
	var pts = PackedVector2Array()
	for p in points:
		pts.append(Vector2(p[0], p[1]))
	return pts


static func bounds(poly: PackedVector2Array) -> Rect2:
	var rect = Rect2(poly[0], Vector2.ZERO)
	for p in poly:
		rect = rect.expand(p)
	return rect


func add_obstacle(kind, piece):
	var poly = plan(piece[0])
	if poly.size() < 3:
		return
	var holes = []
	for hole in piece[3]:
		holes.append(plan(hole))
	obstacles.append({"type": BLOCKING[kind], "kind": kind, "poly": poly, "holes": holes, "rect": bounds(poly),
		"y0": piece[1], "y1": piece[1] + piece[2]})


func find_levels():
	var heights = []
	for o in obstacles:
		if o.kind == "floors":
			heights.append(o.y1)
	heights.sort()
	levels = []
	for h in heights:
		if levels.is_empty() or h > levels[-1] + LEVEL_GAP:
			levels.append(h)
	if levels.is_empty():
		levels = [0.0]


func level_of(bottom: float) -> int:
	var level = 0
	for i in levels.size():
		if levels[i] <= bottom + 0.01:
			level = i
	return level


func pieces(kind: String) -> Array:
	var result = []
	for apt in data.get("apartments", []):
		result.append_array(apt.get(kind, []))
	return result


func area() -> Rect2:
	var rect = obstacles[0].rect if not obstacles.is_empty() else Rect2()
	for o in obstacles:
		rect = rect.merge(o.rect)
	return rect


func prism(points, elevation, height):
	var c = CSGPolygon3D.new()
	c.polygon = plan(points)
	c.depth = height
	c.rotation_degrees.x = 90
	c.position.y = elevation
	return c


func make_piece(piece):
	var shape = prism(piece[0], piece[1], piece[2])
	if piece[3].is_empty():
		return shape
	var combiner = CSGCombiner3D.new()
	combiner.add_child(shape)
	for hole in piece[3]:
		var cut = prism(hole, piece[1] - 0.02, piece[2] + 0.04)
		cut.operation = CSGShape3D.OPERATION_SUBTRACTION
		combiner.add_child(cut)
	return combiner


func make_stair(f):
	var l0 := Vector2(f["low"][0][0], f["low"][0][1])
	var l1 := Vector2(f["low"][1][0], f["low"][1][1])
	var h0 := Vector2(f["high"][0][0], f["high"][0][1])
	var h1 := Vector2(f["high"][1][0], f["high"][1][1])
	var base: float = f["base"]
	var z0: float = f["z0"]
	var z1: float = f["z1"]
	var run := (h0 + h1) / 2 - (l0 + l1) / 2
	var length := run.length()
	var u := run / length
	var across := Vector2(u.y, -u.x)
	var start := l0 if (l1 - l0).dot(across) > 0 else l1
	var c := CSGPolygon3D.new()
	c.polygon = PackedVector2Array([Vector2(0, z0 - base - STAIR_THICKNESS), Vector2(length, z1 - base - STAIR_THICKNESS),
		Vector2(length, z1 - base), Vector2(0, z0 - base)])
	c.depth = l0.distance_to(l1)
	c.transform = Transform3D(Basis(Vector3(u.x, 0, u.y), Vector3.UP, Vector3(-u.y, 0, u.x)), Vector3(start.x, base, start.y))
	if not f.get("clip", false):
		return c
	var combiner = CSGCombiner3D.new()
	combiner.add_child(c)
	var cut = prism(f["outline"], z0 - STAIR_THICKNESS - 0.02, z1 - z0 + STAIR_THICKNESS + 0.04)
	cut.operation = CSGShape3D.OPERATION_INTERSECTION
	combiner.add_child(cut)
	return combiner


func piece_level(kind: String, piece) -> int:
	if kind == "stairs":
		return level_of((piece["z0"] + piece["z1"]) / 2)
	if kind == "floors":
		return level_of(piece[1] + piece[2])
	return level_of(piece[1] + piece[2] / 2)


func build_visuals(parent: Node3D, transparent_doors := false) -> Dictionary:
	var level_nodes = []
	var floor_nodes = []
	var ceiling_nodes = []
	for i in levels.size():
		var level = Node3D.new()
		level.name = "Level%d" % (i + 1)
		level_nodes.append(level)
		floor_nodes.append(Node3D.new())
		ceiling_nodes.append(Node3D.new())
		level.add_child(floor_nodes[i])
		level.add_child(ceiling_nodes[i])
		parent.add_child(level)
	for kind in COLORS:
		var mat = wall_material() if kind == WALL_KIND else slab_material(kind) if kind in SLAB_KINDS else StandardMaterial3D.new()
		if kind != WALL_KIND:
			mat.albedo_color = COLORS[kind]
		if kind == "doors" and transparent_doors:
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			mat.albedo_color.a = 0.35
		var wall_index = 0
		for piece in pieces(kind):
			var node = null
			if kind == WALL_KIND:
				wall_index += 1
			if kind == "stairs":
				node = make_stair(piece)
			elif kind in SLAB_KINDS:
				node = make_slab(piece, mat)
			else:
				node = make_piece(piece)
			if node == null:
				continue
			node.material_override = mat
			var i = piece_level(kind, piece)
			var holder = ceiling_nodes[i] if kind == "ceilings" else floor_nodes[i] if kind == "floors" else level_nodes[i]
			holder.add_child(node)
			if kind == WALL_KIND:
				register_wall_node(wall_index - 1, node)
			elif kind == "doors":
				hide_door_proxy(node)
	attach_slab_holders(floor_nodes, ceiling_nodes)
	door_visuals = DoorAnimator.build_doors(self, level_nodes, transparent_doors)
	if building_theme != THEME_DEFAULT:
		apply_building_theme()
	return {"levels": level_nodes, "floors": floor_nodes, "ceilings": ceiling_nodes, "doors": door_visuals}


func wall_material() -> StandardMaterial3D:
	return Kit.wall_material()


func hide_door_proxy(node: Node) -> void:
	if not is_instance_valid(node):
		return
	node.set_meta("door_proxy", true)
	node.visible = false
	if node is CSGShape3D and node.is_root_shape():
		node.use_collision = false


func upgrade_main_visuals(level_nodes: Array) -> Array:
	ensure_wall_registry()
	var wall_mat = wall_material()
	for id in wall_nodes:
		for node in wall_nodes[id]:
			if is_instance_valid(node) and node is GeometryInstance3D:
				node.material_override = wall_mat
	var door_keys = {}
	for piece in pieces("doors"):
		var poly = plan(piece[0])
		if poly.size() >= 3:
			door_keys[wall_key(poly, float(piece[1]))] = true
	for level in level_nodes:
		if not is_instance_valid(level):
			continue
		for child in level.get_children():
			if not child is Node3D or child.has_meta("wall_seg_id") or child.has_meta("door_visual"):
				continue
			var poly = node_polygon(child)
			if poly.size() < 3:
				continue
			var y0 = child.position.y if child is CSGPolygon3D else child.get_child(0).position.y
			if door_keys.has(wall_key(poly, y0)):
				hide_door_proxy(child)
	door_visuals = DoorAnimator.build_doors(self, level_nodes, false)
	if building_theme != THEME_DEFAULT:
		apply_building_theme()
	return door_visuals


static func clean_theme(theme_name) -> String:
	var t = str(theme_name).strip_edges().to_lower()
	return t if t in THEMES else THEME_DEFAULT


func is_backrooms() -> bool:
	return building_theme == THEME_BACKROOMS


func set_building_theme(theme_name: String) -> Dictionary:
	building_theme = clean_theme(theme_name)
	return apply_building_theme()


func apply_building_theme() -> Dictionary:
	var on = is_backrooms()
	var report = {"theme": building_theme, "walls": 0, "rubble": 0, "floors": 0, "ceilings": 0, "generated_ceilings": 0, "doors": door_visuals.size()}
	var wall_mat = Kit.backrooms_wall_material()
	for id in wall_nodes:
		for node in wall_nodes[id]:
			if theme_swap(node, wall_mat, on):
				report.walls += 1
	for id in rubble_nodes:
		report.rubble += theme_tree(rubble_nodes[id], wall_mat, on)
	apply_slab_theme(report)
	DoorAnimator.set_doors_visible(door_visuals, not on)
	return report


func apply_slab_theme(report := {}) -> Dictionary:
	var on = is_backrooms()
	remove_generated_ceilings()
	if on:
		report["generated_ceilings"] = add_generated_ceilings()
	for kind in SLAB_KINDS:
		var mat = Kit.backrooms_floor_material() if kind == "floors" else Kit.backrooms_ceiling_material()
		var n = 0
		for holder in slab_holders.get(kind, []):
			if not is_instance_valid(holder):
				continue
			for child in holder.get_children():
				if not child.is_queued_for_deletion() and theme_swap(child, mat, on):
					n += 1
		report[kind] = n
	return report


static func theme_swap(node, mat: Material, on: bool) -> bool:
	if not is_instance_valid(node) or not node is GeometryInstance3D:
		return false
	if on:
		if not node.has_meta(THEME_META):
			node.set_meta(THEME_META, [node.material_override])
		node.material_override = mat
		return true
	if not node.has_meta(THEME_META):
		return false
	var saved = node.get_meta(THEME_META)
	node.material_override = saved[0] if saved is Array and not saved.is_empty() else null
	node.remove_meta(THEME_META)
	return true


static func theme_tree(node, mat: Material, on: bool) -> int:
	if not is_instance_valid(node):
		return 0
	var n = 1 if theme_swap(node, mat, on) else 0
	for child in node.get_children():
		n += theme_tree(child, mat, on)
	return n


static func holder_has_slab(holder: Node) -> bool:
	for child in holder.get_children():
		if child is GeometryInstance3D and not child.has_meta(THEME_CEILING_META) and not child.is_queued_for_deletion():
			return true
	return false


func remove_generated_ceilings() -> int:
	var n = 0
	for holder in slab_holders.get("ceilings", []):
		if not is_instance_valid(holder):
			continue
		for child in holder.get_children():
			if child.has_meta(THEME_CEILING_META):
				holder.remove_child(child)
				child.queue_free()
				n += 1
	return n


func generated_ceiling_y(level_index: int) -> float:
	var base = float(levels[level_index]) if level_index < levels.size() else 0.0
	var height = BACKROOMS_CEILING_HEIGHT
	if level_index + 1 < levels.size():
		height = minf(height, float(levels[level_index + 1]) - base - BACKROOMS_CEILING_GAP)
	return base + maxf(height, 2.0)


func add_generated_ceilings() -> int:
	var holders: Array = slab_holders.get("ceilings", [])
	var n = 0
	for piece in pieces("floors"):
		var i = piece_level("floors", piece)
		if i < 0 or i >= holders.size() or not is_instance_valid(holders[i]) or holder_has_slab(holders[i]):
			continue
		var ceiling = [piece[0], generated_ceiling_y(i), BACKROOMS_CEILING_THICKNESS, piece[3] if piece.size() > 3 else []]
		var node = make_slab(ceiling, Kit.backrooms_ceiling_material())
		if node == null:
			continue
		node.name = "BackroomsCeiling%d" % n
		node.set_meta(THEME_CEILING_META, true)
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		holders[i].add_child(node)
		n += 1
	return n


func slab_material(kind: String) -> StandardMaterial3D:
	if not slab_mats.has(kind):
		var mat = StandardMaterial3D.new()
		mat.albedo_color = COLORS.get(kind, Color.WHITE)
		slab_mats[kind] = mat
	return slab_mats[kind]


func attach_slab_holders(floor_nodes: Array, ceiling_nodes: Array) -> void:
	slab_holders = {"floors": floor_nodes, "ceilings": ceiling_nodes}


static func stair_row(s) -> Dictionary:
	if not s is Dictionary:
		return {}
	if s.has("low") and s.has("high"):
		var low = plan(s["low"])
		var high = plan(s["high"])
		if low.size() < 2 or high.size() < 2:
			return {}
		var a = (low[0] + low[1]) * 0.5
		var b = (high[0] + high[1]) * 0.5
		var span = b - a
		if span.length() < 0.1:
			return {}
		var dir = span.normalized()
		return {"kind": "plan", "start": a, "u": dir, "across": dir.orthogonal(), "run": span.length(),
			"width": maxf(low[0].distance_to(low[1]), 0.3), "z0": float(s.get("z0", 0.0)), "z1": float(s.get("z1", 0.0))}
	var u = s.get("u", Vector2.RIGHT)
	var start = s.get("start", Vector2.ZERO)
	if not u is Vector2 or not start is Vector2 or not u.is_finite() or not start.is_finite() or u.length_squared() < 0.000001:
		return {}
	u = u.normalized()
	var across = s.get("across", u.orthogonal())
	if not across is Vector2 or not across.is_finite() or across.length_squared() < 0.000001:
		across = u.orthogonal()
	return {"kind": str(s.get("kind", "synthetic")), "start": start, "u": u, "across": across.normalized(),
		"run": maxf(float(s.get("run", 1.0)), 0.1), "width": maxf(float(s.get("width", 1.0)), 0.3),
		"z0": float(s.get("z0", 0.0)), "z1": float(s.get("z1", 0.0))}


static func stair_opening(row: Dictionary, margin := STAIR_OPENING_MARGIN) -> PackedVector2Array:
	var start: Vector2 = row.start
	var u: Vector2 = row.u
	var across: Vector2 = row.across
	var half: float = float(row.width) * 0.5 + margin
	var back: Vector2 = start - u * margin
	var front: Vector2 = start + u * float(row.run)
	return PackedVector2Array([back - across * half, front - across * half, front + across * half, back + across * half])


static func openings_for(stairs: Array, margin := STAIR_OPENING_MARGIN) -> Array:
	var result = []
	var seen = {}
	for s in stairs:
		var row = stair_row(s)
		if row.is_empty() or float(row.z1) <= float(row.z0) + SLAB_CLEARANCE:
			continue
		var poly = stair_opening(row, margin)
		var key = "%.2f,%.2f,%.2f,%.2f,%.2f,%.2f" % [poly[0].x, poly[0].y, poly[2].x, poly[2].y, row.z0, row.z1]
		if seen.has(key):
			continue
		seen[key] = true
		result.append({"poly": poly, "rect": bounds(poly), "z0": float(row.z0), "z1": float(row.z1), "kind": row.kind, "row": row})
	return result


func plan_stairs() -> Array:
	var result = []
	for piece in pieces("stairs"):
		if piece is Dictionary and piece.has("low") and piece.has("high"):
			result.append(piece)
	return result


func cuts_for_slab(y0: float, y1: float, rect: Rect2) -> Array:
	var cuts = []
	for o in stair_openings:
		if y1 > float(o.z0) + SLAB_CLEARANCE and y0 < float(o.z1) + SLAB_TOP_TOLERANCE and rect.intersects(o.rect):
			cuts.append(o.poly)
	return cuts


func apply_stair_openings(stairs: Array) -> Dictionary:
	stair_openings = openings_for(stairs)
	return rebuild_slabs()


func rebuild_slabs() -> Dictionary:
	var report = {"slabs": 0, "carved": 0, "openings": stair_openings.size(), "fallback": 0}
	if slab_holders.is_empty():
		return report
	for kind in SLAB_KINDS:
		var holders: Array = slab_holders.get(kind, [])
		for holder in holders:
			if is_instance_valid(holder):
				for child in holder.get_children():
					holder.remove_child(child)
					child.queue_free()
		var mat = slab_material(kind)
		for piece in pieces(kind):
			var i = piece_level(kind, piece)
			if i >= holders.size() or not is_instance_valid(holders[i]):
				continue
			var node = make_slab(piece, mat)
			if node == null:
				continue
			holders[i].add_child(node)
			report.slabs += 1
			if int(node.get_meta("openings", 0)) > 0:
				report.carved += 1
			if not node is MeshInstance3D:
				report.fallback += 1
	if building_theme != THEME_DEFAULT:
		apply_slab_theme()
	return report


func make_slab(piece, mat: Material) -> Node3D:
	var outer = plan(piece[0])
	if outer.size() < 3:
		return null
	var y0 = float(piece[1])
	var y1 = y0 + float(piece[2])
	var cuts = []
	for hole in piece[3]:
		var hp = plan(hole)
		if hp.size() >= 3:
			cuts.append(hp)
	var openings = cuts_for_slab(y0, y1, bounds(outer))
	cuts.append_array(openings)
	var mesh = slab_mesh(carve_polygon(outer, cuts), y0, y1)
	var node: Node3D = null
	if mesh != null:
		var inst = MeshInstance3D.new()
		inst.mesh = mesh
		node = inst
	else:
		node = make_cut_piece(piece, openings)
	node.material_override = mat
	node.set_meta("slab", true)
	node.set_meta("openings", openings.size())
	node.set_meta("y0", y0)
	node.set_meta("y1", y1)
	return node


func make_cut_piece(piece, openings: Array) -> Node3D:
	var node = make_piece(piece)
	if openings.is_empty():
		return node
	var combiner = node
	if not node is CSGCombiner3D:
		combiner = CSGCombiner3D.new()
		combiner.add_child(node)
	for poly in openings:
		var cut = prism(poly, float(piece[1]) - 0.02, float(piece[2]) + 0.04)
		cut.operation = CSGShape3D.OPERATION_SUBTRACTION
		combiner.add_child(cut)
	return combiner


static func signed_area(poly: PackedVector2Array) -> float:
	var a = 0.0
	for i in poly.size():
		a += poly[i].cross(poly[(i + 1) % poly.size()])
	return a * 0.5


static func has_holes(parts: Array) -> bool:
	if parts.size() < 2:
		return false
	var outer_sign = 0.0
	var largest = -1.0
	for part in parts:
		var a = signed_area(part)
		if absf(a) > largest:
			largest = absf(a)
			outer_sign = signf(a)
	for part in parts:
		if signf(signed_area(part)) != outer_sign and absf(signed_area(part)) > MIN_PART_AREA:
			return true
	return false


static func outer_parts(parts: Array) -> Array:
	var outer_sign = 0.0
	var largest = -1.0
	for part in parts:
		var a = signed_area(part)
		if absf(a) > largest:
			largest = absf(a)
			outer_sign = signf(a)
	var result = []
	for part in parts:
		if signf(signed_area(part)) == outer_sign and absf(signed_area(part)) > MIN_PART_AREA:
			result.append(part)
	return result


static func polygon_center(poly: PackedVector2Array) -> Vector2:
	var c = Vector2.ZERO
	for p in poly:
		c += p
	return c / maxf(float(poly.size()), 1.0)


static func split_polygon(poly: PackedVector2Array, center: Vector2, depth: int) -> Array:
	var r = bounds(poly)
	var reach = r.size.length() + center.distance_to(r.get_center()) + 10.0
	var d = Vector2.RIGHT.rotated(0.37 + float(depth) * 1.13)
	var n = d.orthogonal()
	var result = []
	for side in [1.0, -1.0]:
		var half_plane = PackedVector2Array([center - d * reach, center + d * reach, center + d * reach + n * reach * side,
			center - d * reach + n * reach * side])
		for part in Geometry2D.intersect_polygons(poly, half_plane):
			if absf(signed_area(part)) > MIN_PART_AREA:
				result.append(part)
	return result


static func subtract_polygon(poly: PackedVector2Array, cut: PackedVector2Array, depth := 0) -> Array:
	if not bounds(poly).intersects(bounds(cut)):
		return [poly]
	var clipped = Geometry2D.clip_polygons(poly, cut)
	if not has_holes(clipped):
		var kept = []
		for part in clipped:
			if absf(signed_area(part)) > MIN_PART_AREA:
				kept.append(part)
		return kept
	if depth >= SPLIT_DEPTH:
		return outer_parts(clipped)
	var result = []
	for half in split_polygon(poly, polygon_center(cut), depth):
		result.append_array(subtract_polygon(half, cut, depth + 1))
	return result


static func carve_polygon(outer: PackedVector2Array, cuts: Array) -> Array:
	var parts = [outer]
	for cut in cuts:
		if cut.size() < 3:
			continue
		var next = []
		for part in parts:
			next.append_array(subtract_polygon(part, cut))
		parts = next
	return parts


static func simplify_polygon(poly: PackedVector2Array) -> PackedVector2Array:
	var pts = PackedVector2Array()
	for p in poly:
		if pts.is_empty() or pts[-1].distance_squared_to(p) > 0.00000001:
			pts.append(p)
	if pts.size() > 1 and pts[0].distance_squared_to(pts[-1]) <= 0.00000001:
		pts.remove_at(pts.size() - 1)
	var changed = true
	while changed and pts.size() > 3:
		changed = false
		for i in pts.size():
			var a = pts[(i - 1 + pts.size()) % pts.size()]
			var b = pts[i]
			var c = pts[(i + 1) % pts.size()]
			if absf((b - a).cross(c - b)) < 0.0000001:
				pts.remove_at(i)
				changed = true
				break
	return pts


static func triangulated(poly: PackedVector2Array) -> Dictionary:
	var idx = Geometry2D.triangulate_polygon(poly)
	if not idx.is_empty():
		return {"points": poly, "indices": idx}
	var cleaned = simplify_polygon(poly)
	if cleaned.size() < 3:
		return {}
	idx = Geometry2D.triangulate_polygon(cleaned)
	if not idx.is_empty():
		return {"points": cleaned, "indices": idx}
	var pts = PackedVector2Array()
	var out = PackedInt32Array()
	for part in Geometry2D.decompose_polygon_in_convex(cleaned):
		var base = pts.size()
		pts.append_array(part)
		for i in range(1, part.size() - 1):
			out.append_array(PackedInt32Array([base, base + i, base + i + 1]))
	if out.is_empty():
		return {}
	return {"points": pts, "indices": out}


static func add_triangle(verts: PackedVector3Array, normals: PackedVector3Array, a: Vector3, b: Vector3, c: Vector3, n: Vector3) -> void:
	if (b - a).cross(c - a).dot(n) > 0.0:
		var t = b
		b = c
		c = t
	verts.append_array(PackedVector3Array([a, b, c]))
	normals.append_array(PackedVector3Array([n, n, n]))


static func slab_mesh(parts: Array, y0: float, y1: float) -> ArrayMesh:
	var verts = PackedVector3Array()
	var normals = PackedVector3Array()
	for part in parts:
		if part.size() < 3:
			continue
		var tri = triangulated(part)
		if tri.is_empty():
			return null
		var pts: PackedVector2Array = tri.points
		var idx: PackedInt32Array = tri.indices
		for i in range(0, idx.size() - 2, 3):
			var a = pts[idx[i]]
			var b = pts[idx[i + 1]]
			var c = pts[idx[i + 2]]
			add_triangle(verts, normals, Vector3(a.x, y1, a.y), Vector3(b.x, y1, b.y), Vector3(c.x, y1, c.y), Vector3.UP)
			add_triangle(verts, normals, Vector3(a.x, y0, a.y), Vector3(b.x, y0, b.y), Vector3(c.x, y0, c.y), Vector3.DOWN)
		var ccw = signed_area(part) > 0.0
		for i in part.size():
			var p = part[i]
			var q = part[(i + 1) % part.size()]
			var d = q - p
			if d.length_squared() < 0.00000001:
				continue
			var n2 = Vector2(d.y, -d.x).normalized() if ccw else Vector2(-d.y, d.x).normalized()
			var n3 = Vector3(n2.x, 0.0, n2.y)
			var pt = Vector3(p.x, y1, p.y)
			var qt = Vector3(q.x, y1, q.y)
			var pb = Vector3(p.x, y0, p.y)
			var qb = Vector3(q.x, y0, q.y)
			add_triangle(verts, normals, pt, qt, qb, n3)
			add_triangle(verts, normals, pt, qb, pb, n3)
	if verts.is_empty():
		return null
	var arrays = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	var mesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


static func top_triangles(mesh: Mesh) -> Array:
	var result = []
	if mesh == null:
		return result
	for surface in mesh.get_surface_count():
		var arrays = mesh.surface_get_arrays(surface)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		for i in range(0, verts.size() - 2, 3):
			if normals[i].y > 0.9:
				result.append([Vector2(verts[i].x, verts[i].z), Vector2(verts[i + 1].x, verts[i + 1].z), Vector2(verts[i + 2].x, verts[i + 2].z)])
	return result


static func covers_point(triangles: Array, p: Vector2) -> bool:
	for t in triangles:
		if Geometry2D.point_is_inside_triangle(p, t[0], t[1], t[2]):
			return true
	return false


static func make_steps(row: Dictionary, mat: Material) -> Node3D:
	var holder = Node3D.new()
	holder.name = "StairSteps"
	holder.set_meta("stair_steps", true)
	var z0 = float(row.z0)
	var rise = float(row.z1) - z0
	var count = maxi(ceili(rise / STEP_HEIGHT), 1)
	var depth = float(row.run) / float(count)
	var u: Vector2 = row.u
	var start: Vector2 = row.start
	var yaw = atan2(-u.y, u.x)
	for i in count:
		var top = z0 + rise * float(i + 1) / float(count)
		var p = start + u * depth * (float(i) + 0.5)
		var thick = maxf(top - z0, 0.05)
		var step = MeshInstance3D.new()
		var box = BoxMesh.new()
		box.size = Vector3(depth, thick, float(row.width))
		step.mesh = box
		step.material_override = mat
		step.position = Vector3(p.x, top - thick * 0.5, p.y)
		step.rotation.y = yaw
		holder.add_child(step)
	return holder


static func node_polygon(node: Node) -> PackedVector2Array:
	if node is CSGPolygon3D:
		return node.polygon
	if node is CSGCombiner3D and node.get_child_count() > 0 and node.get_child(0) is CSGPolygon3D:
		return node.get_child(0).polygon
	return PackedVector2Array()


static func node_depth(node: Node) -> float:
	if node is CSGPolygon3D:
		return node.depth
	if node is CSGCombiner3D and node.get_child_count() > 0 and node.get_child(0) is CSGPolygon3D:
		return node.get_child(0).depth
	return 0.0


func show_plan_stairs(level_nodes: Array) -> int:
	for n in stair_nodes:
		if is_instance_valid(n):
			if n.get_parent() != null:
				n.get_parent().remove_child(n)
			n.queue_free()
	stair_nodes = []
	for shaft in hidden_shafts:
		if is_instance_valid(shaft):
			shaft.visible = true
	hidden_shafts = []
	var mat = StandardMaterial3D.new()
	mat.albedo_color = COLORS["stairs"]
	for piece in plan_stairs():
		var row = stair_row(piece)
		if row.is_empty():
			continue
		var i = piece_level("stairs", piece)
		if i >= level_nodes.size() or not is_instance_valid(level_nodes[i]):
			continue
		hide_shafts_over(level_nodes[i], stair_opening(row, 0.0), float(row.z0), float(row.z1))
		var steps = make_steps(row, mat)
		level_nodes[i].add_child(steps)
		stair_nodes.append(steps)
	return stair_nodes.size()


func hide_shafts_over(level_node: Node, footprint: PackedVector2Array, z0: float, z1: float) -> void:
	var foot_area = absf(signed_area(footprint))
	for child in level_node.get_children():
		if child.has_meta("stair_steps") or not child is Node3D:
			continue
		var poly = node_polygon(child)
		if poly.size() < 3 or node_depth(child) < 1.0:
			continue
		var bottom = child.position.y if child is CSGPolygon3D else child.get_child(0).position.y
		if bottom < z0 - 0.5 or bottom > z1:
			continue
		var area = absf(signed_area(poly))
		var inter = 0.0
		for part in Geometry2D.intersect_polygons(poly, footprint):
			inter += absf(signed_area(part))
		if inter >= SHAFT_OVERLAP * area and inter >= SHAFT_OVERLAP * foot_area:
			child.visible = false
			hidden_shafts.append(child)


static func segment_axis(poly: PackedVector2Array) -> Dictionary:
	if poly.size() < 2:
		var only = poly[0] if poly.size() == 1 else Vector2.ZERO
		return {"p0": only, "p1": only, "thickness": 0.0}
	var u = Vector2.RIGHT
	var longest = -1.0
	for i in poly.size():
		var e = poly[(i + 1) % poly.size()] - poly[i]
		if e.length() > longest:
			longest = e.length()
			u = e.normalized() if e.length() > 0.000001 else Vector2.RIGHT
	var n = u.orthogonal()
	var c = polygon_center(poly)
	var s0 = INF
	var s1 = -INF
	var t0 = INF
	var t1 = -INF
	for p in poly:
		var d = p - c
		s0 = minf(s0, d.dot(u))
		s1 = maxf(s1, d.dot(u))
		t0 = minf(t0, d.dot(n))
		t1 = maxf(t1, d.dot(n))
	var mid = c + n * ((t0 + t1) * 0.5)
	return {"p0": mid + u * s0, "p1": mid + u * s1, "thickness": t1 - t0}


func ensure_wall_registry() -> void:
	if not wall_segments.is_empty() or data.is_empty():
		return
	var slabs = {}
	for piece in pieces("floors"):
		var lvl = piece_level("floors", piece)
		var fp = plan(piece[0])
		if fp.size() >= 3:
			if not slabs.has(lvl):
				slabs[lvl] = []
			slabs[lvl].append(fp)
	var id = 0
	for piece in pieces(WALL_KIND):
		var poly = plan(piece[0])
		var axis = segment_axis(poly)
		var lvl = piece_level(WALL_KIND, piece)
		var p0: Vector2 = axis.p0
		var p1: Vector2 = axis.p1
		var thick = float(axis.thickness)
		var valid = poly.size() >= 3 and p0.distance_to(p1) > 0.01
		var interior = false
		if valid:
			var mid = (p0 + p1) * 0.5
			var n = (p1 - p0).normalized().orthogonal()
			var reach = thick * 0.5 + INTERIOR_PROBE
			interior = inside_any(slabs.get(lvl, []), mid + n * reach) and inside_any(slabs.get(lvl, []), mid - n * reach)
		wall_segments.append({"id": id, "wall_seg_id": id, "floor": lvl, "p0": p0, "p1": p1, "thickness": thick,
			"height": float(piece[2]), "y0": float(piece[1]), "is_interior": interior, "valid": valid, "poly": poly,
			"rect": bounds(poly) if poly.size() >= 1 else Rect2()})
		id += 1


static func inside_any(polys: Array, p: Vector2) -> bool:
	for poly in polys:
		if Geometry2D.is_point_in_polygon(p, poly):
			return true
	return false


func wall_segment_count() -> int:
	ensure_wall_registry()
	return wall_segments.size()


func get_wall_segment(wall_seg_id: int) -> Dictionary:
	ensure_wall_registry()
	if wall_seg_id < 0 or wall_seg_id >= wall_segments.size():
		return {}
	return wall_segments[wall_seg_id]


func wall_info(seg: Dictionary) -> Dictionary:
	return {"id": seg.id, "wall_seg_id": seg.id, "floor": seg.floor, "p0": seg.p0, "p1": seg.p1, "thickness": seg.thickness,
		"height": seg.height, "y0": seg.y0, "is_interior": seg.is_interior, "breached": breached_walls.has(seg.id)}


func get_wall_segments(floor_index: int) -> Array:
	ensure_wall_registry()
	var out = []
	for seg in wall_segments:
		if seg.valid and (floor_index < 0 or int(seg.floor) == floor_index):
			out.append(wall_info(seg))
	return out


func wall_meta(node: Node, seg: Dictionary) -> void:
	node.set_meta("wall_seg_id", seg.id)
	node.set_meta("floor", seg.floor)
	node.set_meta("p0", seg.p0)
	node.set_meta("p1", seg.p1)
	node.set_meta("thickness", seg.thickness)
	node.set_meta("height", seg.height)
	node.set_meta("is_interior", seg.is_interior)


func register_wall_node(wall_seg_id: int, node: Node3D) -> void:
	var seg = get_wall_segment(wall_seg_id)
	if seg.is_empty() or node == null:
		return
	wall_meta(node, seg)
	if not wall_nodes.has(wall_seg_id):
		wall_nodes[wall_seg_id] = []
	if not node in wall_nodes[wall_seg_id]:
		wall_nodes[wall_seg_id].append(node)
	node.set_meta("load_bearing", not bool(seg.is_interior))
	if not node.is_in_group("evac_wall"):
		node.add_to_group("evac_wall")
	if breached_walls.has(wall_seg_id):
		set_wall_node_active(node, false)


func register_wall_collider(wall_seg_id: int, shape: CollisionShape3D) -> void:
	var seg = get_wall_segment(wall_seg_id)
	if seg.is_empty() or shape == null:
		return
	wall_meta(shape, seg)
	if not wall_colliders.has(wall_seg_id):
		wall_colliders[wall_seg_id] = []
	wall_colliders[wall_seg_id].append(shape)
	if breached_walls.has(wall_seg_id):
		shape.disabled = true


static func wall_key(poly: PackedVector2Array, y0: float) -> String:
	if poly.size() < 2:
		return ""
	return "%.3f,%.3f|%.3f,%.3f|%.3f|%d" % [poly[0].x, poly[0].y, poly[1].x, poly[1].y, y0, poly.size()]


func tag_wall_nodes(level_nodes: Array) -> int:
	ensure_wall_registry()
	var wanted = {}
	for seg in wall_segments:
		if not seg.valid:
			continue
		var key = wall_key(seg.poly, seg.y0)
		if not wanted.has(key):
			wanted[key] = []
		wanted[key].append(seg.id)
	var tagged = 0
	for level in level_nodes:
		if not is_instance_valid(level):
			continue
		for child in level.get_children():
			if not child is Node3D or child.has_meta("wall_seg_id"):
				continue
			var poly = node_polygon(child)
			if poly.size() < 3:
				continue
			var y0 = child.position.y if child is CSGPolygon3D else child.get_child(0).position.y
			var key = wall_key(poly, y0)
			if not wanted.has(key) or wanted[key].is_empty():
				continue
			register_wall_node(wanted[key].pop_front(), child)
			tagged += 1
	return tagged


func set_wall_node_active(node: Node, active: bool) -> void:
	if not is_instance_valid(node):
		return
	node.visible = active
	if node is CSGShape3D and node.is_root_shape():
		if not active:
			node.set_meta("wall_use_collision", node.use_collision)
			node.use_collision = false
		elif node.has_meta("wall_use_collision"):
			node.use_collision = bool(node.get_meta("wall_use_collision"))


func is_wall_breached(wall_seg_id: int) -> bool:
	return breached_walls.has(wall_seg_id)


func breached_wall_ids() -> Array:
	var ids = breached_walls.keys()
	ids.sort()
	return ids


func wall_group(wall_seg_id: int) -> Array:
	var seg = get_wall_segment(wall_seg_id)
	if seg.is_empty() or not seg.valid:
		return []
	if seg.has("group"):
		return seg.group
	var group = [wall_seg_id]
	var area = absf(signed_area(seg.poly))
	for other in wall_segments:
		if other.id == wall_seg_id or not other.valid or int(other.floor) != int(seg.floor) or not seg.rect.intersects(other.rect):
			continue
		var shared = 0.0
		for part in Geometry2D.intersect_polygons(seg.poly, other.poly):
			shared += absf(signed_area(part))
		if shared >= TWIN_OVERLAP * minf(area, absf(signed_area(other.poly))):
			group.append(other.id)
	seg["group"] = group
	return group


func breach_wall_segment(wall_seg_id: int) -> bool:
	var seg = get_wall_segment(wall_seg_id)
	if seg.is_empty() or not seg.valid or breached_walls.has(wall_seg_id):
		return false
	var any = false
	for gid in wall_group(wall_seg_id):
		if breached_walls.has(gid):
			continue
		breached_walls[gid] = wall_seg_id
		any = true
		for node in wall_nodes.get(gid, []):
			set_wall_node_active(node, false)
		for shape in wall_colliders.get(gid, []):
			if is_instance_valid(shape):
				shape.disabled = true
	if any:
		spawn_rubble(seg)
	return any


func restore_wall_segment(wall_seg_id: int) -> bool:
	if not breached_walls.has(wall_seg_id):
		return false
	var primary = int(breached_walls[wall_seg_id])
	var ids = [wall_seg_id, primary]
	for gid in breached_walls.keys():
		if int(breached_walls[gid]) == primary and not gid in ids:
			ids.append(gid)
	for gid in ids:
		if not breached_walls.has(gid):
			continue
		breached_walls.erase(gid)
		for node in wall_nodes.get(gid, []):
			set_wall_node_active(node, true)
		for shape in wall_colliders.get(gid, []):
			if is_instance_valid(shape):
				shape.disabled = false
		var rubble = rubble_nodes.get(gid)
		rubble_nodes.erase(gid)
		if rubble != null and is_instance_valid(rubble):
			if rubble.get_parent() != null:
				rubble.get_parent().remove_child(rubble)
			rubble.queue_free()
	return true


func breach_primaries() -> Array:
	var out = []
	for gid in breached_walls:
		if int(breached_walls[gid]) == int(gid):
			out.append(int(gid))
	out.sort()
	return out


func restore_all_walls() -> Array:
	var restored = breached_wall_ids()
	for id in restored:
		restore_wall_segment(id)
	return restored


func rubble_count() -> int:
	var n = 0
	for id in rubble_nodes:
		if is_instance_valid(rubble_nodes[id]):
			n += 1
	return n


func set_breached_walls(ids: Array) -> Dictionary:
	var want = {}
	for v in ids:
		var id = int(v)
		var seg = get_wall_segment(id)
		if not seg.is_empty() and seg.valid:
			want[id] = true
	var added = []
	var removed = []
	for id in breached_wall_ids():
		if not want.has(id) and breached_walls.has(id):
			restore_wall_segment(id)
			removed.append(id)
	for id in want:
		if not breached_walls.has(id) and breach_wall_segment(id):
			added.append(id)
	return {"added": added, "removed": removed, "breached": breached_wall_ids()}


static func distance_to_segment(p: Vector2, a: Vector2, b: Vector2) -> float:
	return p.distance_to(Geometry2D.get_closest_point_to_segment(p, a, b))


func find_wall_segment_near(world_pos, floor_index: int, max_dist := 0.6) -> int:
	ensure_wall_registry()
	var p = Vector2.ZERO
	if world_pos is Vector3:
		p = Vector2(world_pos.x, world_pos.z)
	elif world_pos is Vector2:
		p = world_pos
	else:
		return -1
	var best = -1
	var best_d = max_dist
	for seg in wall_segments:
		if not seg.valid or int(seg.floor) != floor_index:
			continue
		var d = maxf(distance_to_segment(p, seg.p0, seg.p1) - float(seg.thickness) * 0.5, 0.0)
		if d <= best_d:
			best_d = d
			best = seg.id
	return best


func rubble_material(dark: bool) -> StandardMaterial3D:
	if rubble_mat == null:
		rubble_mat = Kit.plaster_tinted("RubblePlaster", RUBBLE_COLOR, 0.95)
		rubble_dark_mat = Kit.plaster_tinted("RubblePlasterDark", RUBBLE_DARK, 1.0)
	return rubble_dark_mat if dark else rubble_mat


func make_rubble(seg: Dictionary) -> Node3D:
	var holder = Node3D.new()
	holder.name = "WallRubble%d" % seg.id
	holder.set_meta("wall_rubble", seg.id)
	var p0: Vector2 = seg.p0
	var p1: Vector2 = seg.p1
	var length = maxf(p0.distance_to(p1), 0.05)
	var u = (p1 - p0) / length
	var n = u.orthogonal()
	var yaw = atan2(-u.y, u.x)
	var thick = maxf(float(seg.thickness), 0.08)
	var y0 = float(seg.y0)
	var rng = RandomNumberGenerator.new()
	rng.seed = hash("rubble-%d" % seg.id)
	var chunks = MultiMesh.new()
	chunks.transform_format = MultiMesh.TRANSFORM_3D
	var chunk_mesh = BoxMesh.new()
	chunk_mesh.size = Vector3.ONE
	chunks.mesh = chunk_mesh
	var count = clampi(int(RUBBLE_CHUNKS * clampf(length / 2.0, 0.5, 2.0)), 6, RUBBLE_CHUNKS * 2)
	chunks.instance_count = count
	for i in count:
		var along = rng.randf_range(0.05, 0.95) * length
		var side = rng.randf_range(-1.0, 1.0) * (thick * 0.5 + 0.35)
		var s = Vector3(rng.randf_range(0.08, 0.26), rng.randf_range(0.04, 0.14), rng.randf_range(0.07, 0.22))
		var at = p0 + u * along + n * side
		var basis = Basis.from_euler(Vector3(rng.randf_range(-0.4, 0.4), yaw + rng.randf_range(-PI, PI), rng.randf_range(-0.4, 0.4))).scaled(s)
		chunks.set_instance_transform(i, Transform3D(basis, Vector3(at.x, y0 + s.y * 0.45, at.y)))
	var scatter = MultiMeshInstance3D.new()
	scatter.name = "RubbleScatter"
	scatter.multimesh = chunks
	scatter.material_override = rubble_material(false)
	scatter.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	holder.add_child(scatter)
	var height = maxf(float(seg.height), 0.5)
	for end in [0, 1]:
		var base = p0 if end == 0 else p1
		var inward = u if end == 0 else -u
		for k in EDGE_TEETH:
			var tooth_h = height * rng.randf_range(0.25, 0.95)
			var tooth_w = rng.randf_range(0.06, 0.16)
			var tooth = MeshInstance3D.new()
			tooth.name = "BrokenEdge%d_%d" % [end, k]
			var box = BoxMesh.new()
			box.size = Vector3(tooth_w, tooth_h, thick)
			tooth.mesh = box
			tooth.material_override = rubble_material(true)
			tooth.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var at = base + inward * (tooth_w * 0.5 + float(k) * 0.07)
			tooth.position = Vector3(at.x, y0 + tooth_h * 0.5, at.y)
			tooth.rotation.y = yaw
			holder.add_child(tooth)
	return holder


func spawn_rubble(seg: Dictionary) -> void:
	var parent: Node = null
	for node in wall_nodes.get(seg.id, []):
		if is_instance_valid(node) and node.get_parent() != null:
			parent = node.get_parent()
			break
	if parent == null:
		return
	var rubble = make_rubble(seg)
	parent.add_child(rubble)
	rubble_nodes[seg.id] = rubble
	if is_backrooms():
		theme_tree(rubble, Kit.backrooms_wall_material(), true)


func find_wall_segments_in_rect(floor_index: int, rect: Rect2, interior_only := false) -> Array:
	ensure_wall_registry()
	var out = []
	for seg in wall_segments:
		if not seg.valid or int(seg.floor) != floor_index:
			continue
		if interior_only and not seg.is_interior:
			continue
		if seg.rect.intersects(rect):
			out.append(seg.id)
	return out


func find_wall_nodes_in_aabb(aabb: AABB) -> Array:
	ensure_wall_registry()
	var out = []
	for id in wall_nodes:
		for node in wall_nodes[id]:
			if not is_instance_valid(node) or not node is Node3D:
				continue
			var seg = get_wall_segment(int(id))
			if seg.is_empty():
				continue
			var r: Rect2 = seg.rect
			var box = AABB(Vector3(r.position.x, float(seg.y0), r.position.y), Vector3(r.size.x, maxf(float(seg.height), 0.01), r.size.y))
			if box.intersects(aabb) and not node in out:
				out.append(node)
	return out
