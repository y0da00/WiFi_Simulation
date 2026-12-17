extends RefCounted

const DEFAULT_FILE = "res://server_data/draw.json"
const BUILDING_ARG = "--building="
const LEVEL_GAP = 1.5
const STAIR_THICKNESS = 0.15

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
		var mat = StandardMaterial3D.new()
		mat.albedo_color = COLORS[kind]
		if kind == "doors" and transparent_doors:
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			mat.albedo_color.a = 0.35
		for piece in pieces(kind):
			var node = make_stair(piece) if kind == "stairs" else make_piece(piece)
			node.material_override = mat
			var i = piece_level(kind, piece)
			var holder = ceiling_nodes[i] if kind == "ceilings" else floor_nodes[i] if kind == "floors" else level_nodes[i]
			holder.add_child(node)
	return {"levels": level_nodes, "floors": floor_nodes, "ceilings": ceiling_nodes}
