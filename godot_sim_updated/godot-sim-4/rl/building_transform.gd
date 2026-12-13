extends RefCounted

const PIECE_KINDS = ["walls", "doors", "windows", "railings", "floors", "ceilings", "stairs_elevators", "elevators", "landings"]
const STAIR_KINDS = ["stairs"]
const STAIR_POINT_KEYS = ["low", "high", "outline"]


static func apply(data: Dictionary, rotate_deg: float, mirror: bool) -> Dictionary:
	var result: Dictionary = data.duplicate(true)
	if is_zero_approx(fposmod(rotate_deg, 360.0)) and not mirror:
		return result
	var pivot = centroid(result)
	var angle = deg_to_rad(rotate_deg)
	var basis = Transform2D(angle, Vector2.ZERO)
	for apt in result.get("apartments", []):
		if not apt is Dictionary:
			continue
		for kind in apt.keys():
			var items = apt[kind]
			if not items is Array:
				continue
			if kind in STAIR_KINDS:
				for stair in items:
					if stair is Dictionary:
						transform_stair(stair, pivot, basis, mirror)
			elif kind in PIECE_KINDS or looks_like_pieces(items):
				for piece in items:
					transform_piece(piece, pivot, basis, mirror)
	return result


static func looks_like_pieces(items: Array) -> bool:
	if items.is_empty():
		return false
	var first = items[0]
	return first is Array and first.size() >= 1 and first[0] is Array and is_point_list(first[0])


static func is_point(value) -> bool:
	return value is Array and value.size() >= 2 and (value[0] is float or value[0] is int) and (value[1] is float or value[1] is int)


static func is_point_list(value) -> bool:
	if not value is Array or value.is_empty():
		return false
	for p in value:
		if not is_point(p):
			return false
	return true


static func centroid(data: Dictionary) -> Vector2:
	var rect = Rect2()
	var first = true
	for apt in data.get("apartments", []):
		if not apt is Dictionary:
			continue
		for kind in apt.keys():
			var items = apt[kind]
			if not items is Array:
				continue
			for item in items:
				var points = []
				if item is Dictionary:
					for key in STAIR_POINT_KEYS:
						if is_point_list(item.get(key, null)):
							points.append_array(item[key])
				elif item is Array and item.size() >= 1 and is_point_list(item[0]):
					points = item[0]
				for p in points:
					var v = Vector2(float(p[0]), float(p[1]))
					if first:
						rect = Rect2(v, Vector2.ZERO)
						first = false
					else:
						rect = rect.expand(v)
	return rect.get_center()


static func map_point(p: Array, pivot: Vector2, basis: Transform2D, mirror: bool) -> Array:
	var v = Vector2(float(p[0]), float(p[1])) - pivot
	if mirror:
		v.y = -v.y
	v = basis * v + pivot
	var out = p.duplicate()
	out[0] = v.x
	out[1] = v.y
	return out


static func map_list(points: Array, pivot: Vector2, basis: Transform2D, mirror: bool) -> Array:
	var out = []
	for p in points:
		out.append(map_point(p, pivot, basis, mirror))
	if mirror and out.size() >= 3:
		out.reverse()
	return out


static func transform_piece(piece, pivot: Vector2, basis: Transform2D, mirror: bool) -> void:
	if not piece is Array or piece.is_empty():
		return
	if is_point_list(piece[0]):
		piece[0] = map_list(piece[0], pivot, basis, mirror)
	if piece.size() > 3 and piece[3] is Array:
		var holes = []
		for hole in piece[3]:
			holes.append(map_list(hole, pivot, basis, mirror) if is_point_list(hole) else hole)
		piece[3] = holes


static func transform_stair(stair: Dictionary, pivot: Vector2, basis: Transform2D, mirror: bool) -> void:
	for key in stair.keys():
		var value = stair[key]
		if key == "low" or key == "high":
			if is_point_list(value):
				var pair = []
				for p in value:
					pair.append(map_point(p, pivot, basis, mirror))
				stair[key] = pair
		elif is_point_list(value):
			stair[key] = map_list(value, pivot, basis, mirror)
		elif is_point(value) and value.size() == 2:
			stair[key] = map_point(value, pivot, basis, mirror)
