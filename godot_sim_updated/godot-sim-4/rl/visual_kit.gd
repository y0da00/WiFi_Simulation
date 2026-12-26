extends RefCounted

const WALL_ALBEDO = "res://textures/wall_plaster_albedo.png"
const WALL_NORMAL = "res://textures/wall_plaster_normal.png"
const WOOD_ALBEDO = "res://textures/wood_oak_albedo.png"
const WOOD_NORMAL = "res://textures/wood_oak_normal.png"
const WALL_TINT = Color(0.96, 0.96, 0.95)
const DOOR_WOOD_TINT = Color(0.87, 0.75, 0.58)
const CHAIR_WOOD_TINT = Color(0.84, 0.65, 0.44)
const TABLE_WOOD_TINT = Color(0.86, 0.68, 0.46)
const HANDLE_TINT = Color(0.11, 0.11, 0.12)
const BRASS_TINT = Color(0.83, 0.68, 0.34)
const LINEN_TINT = Color(0.97, 0.96, 0.93)
const LINEN_GLOW = Color(1.0, 0.86, 0.62)
const WOOD_UV_SCALE = 1.7
const BACKROOMS_WALL_ALBEDO = "res://textures/backrooms_wallpaper_albedo.png"
const BACKROOMS_WALL_NORMAL = "res://textures/backrooms_wallpaper_normal.png"
const BACKROOMS_CARPET_ALBEDO = "res://textures/backrooms_carpet_albedo.png"
const BACKROOMS_CARPET_NORMAL = "res://textures/backrooms_carpet_normal.png"
const BACKROOMS_CEILING_ALBEDO = "res://textures/backrooms_ceiling_albedo.png"
const BACKROOMS_CEILING_EMISSION = "res://textures/backrooms_ceiling_emission.png"
const BACKROOMS_TEXTURES = [BACKROOMS_WALL_ALBEDO, BACKROOMS_WALL_NORMAL, BACKROOMS_CARPET_ALBEDO, BACKROOMS_CARPET_NORMAL,
	BACKROOMS_CEILING_ALBEDO, BACKROOMS_CEILING_EMISSION]
const BACKROOMS_WALL_SCALE = Vector3(0.45, 0.45, 0.45)
const BACKROOMS_CARPET_SCALE = Vector3(0.75, 0.75, 0.75)
const BACKROOMS_CEILING_SCALE = Vector3(0.4, 0.4, 0.4)
const BACKROOMS_CEILING_GLOW = Color(1.0, 0.96, 0.82)
const BACKROOMS_CEILING_ENERGY = 1.6

static var textures := {}
static var materials := {}
static var meshes := {}


static func texture(path: String) -> Texture2D:
	if textures.has(path):
		return textures[path]
	var tex: Texture2D = null
	var abs_path := ProjectSettings.globalize_path(path)
	if FileAccess.file_exists(abs_path) or FileAccess.file_exists(path):
		var img := Image.load_from_file(abs_path)
		if img != null and not img.is_empty():
			img.generate_mipmaps()
			tex = ImageTexture.create_from_image(img)
	textures[path] = tex
	return tex


static func wall_material() -> StandardMaterial3D:
	if materials.has("wall"):
		return materials["wall"]
	var mat := StandardMaterial3D.new()
	mat.resource_name = "WallPlaster"
	mat.albedo_color = WALL_TINT
	mat.albedo_texture = texture(WALL_ALBEDO)
	mat.normal_enabled = true
	mat.normal_texture = texture(WALL_NORMAL)
	mat.normal_scale = 0.55
	mat.roughness = 0.88
	mat.metallic = 0.0
	mat.uv1_triplanar = true
	mat.uv1_scale = Vector3(0.75, 0.75, 0.75)
	materials["wall"] = mat
	return mat


static func plaster_tinted(key: String, tint: Color, roughness: float) -> StandardMaterial3D:
	if materials.has(key):
		return materials[key]
	var mat: StandardMaterial3D = wall_material().duplicate()
	mat.resource_name = key
	mat.albedo_color = tint
	mat.roughness = roughness
	materials[key] = mat
	return mat


static func wood_material(key: String, tint: Color, roughness: float, translucent := false) -> StandardMaterial3D:
	var full_key := key + ("_alpha" if translucent else "")
	if materials.has(full_key):
		return materials[full_key]
	var mat := StandardMaterial3D.new()
	mat.resource_name = full_key
	mat.albedo_color = tint
	mat.albedo_texture = texture(WOOD_ALBEDO)
	mat.normal_enabled = true
	mat.normal_texture = texture(WOOD_NORMAL)
	mat.normal_scale = 0.6
	mat.roughness = roughness
	mat.metallic = 0.0
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	if translucent:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.albedo_color.a = 0.35
	materials[full_key] = mat
	return mat


static func door_wood(translucent := false) -> StandardMaterial3D:
	return wood_material("DoorOak", DOOR_WOOD_TINT, 0.52, translucent)


static func chair_wood() -> StandardMaterial3D:
	return wood_material("ChairOak", CHAIR_WOOD_TINT, 0.50)


static func table_wood() -> StandardMaterial3D:
	return wood_material("TableOak", TABLE_WOOD_TINT, 0.48)


static func handle_material() -> StandardMaterial3D:
	if materials.has("handle"):
		return materials["handle"]
	var mat := StandardMaterial3D.new()
	mat.resource_name = "MatteBlackHardware"
	mat.albedo_color = HANDLE_TINT
	mat.metallic = 0.35
	mat.roughness = 0.42
	materials["handle"] = mat
	return mat


static func brass_material() -> StandardMaterial3D:
	if materials.has("brass"):
		return materials["brass"]
	var mat := StandardMaterial3D.new()
	mat.resource_name = "BrushedBrass"
	mat.albedo_color = BRASS_TINT
	mat.metallic = 0.85
	mat.roughness = 0.28
	mat.metallic_specular = 0.6
	mat.anisotropy_enabled = false
	materials["brass"] = mat
	return mat


static func linen_material() -> StandardMaterial3D:
	if materials.has("linen"):
		return materials["linen"]
	var mat := StandardMaterial3D.new()
	mat.resource_name = "WarmLinenShade"
	mat.albedo_color = LINEN_TINT
	mat.roughness = 0.92
	mat.metallic = 0.0
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.emission_enabled = true
	mat.emission = LINEN_GLOW
	mat.emission_energy_multiplier = 0.55
	materials["linen"] = mat
	return mat


static func backrooms_base(key: String, albedo: String, normal: String, uv_scale: Vector3, roughness: float, normal_scale: float) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.resource_name = key
	mat.albedo_color = Color.WHITE
	mat.albedo_texture = texture(albedo)
	if normal != "":
		mat.normal_enabled = true
		mat.normal_texture = texture(normal)
		mat.normal_scale = normal_scale
	mat.roughness = roughness
	mat.metallic = 0.0
	mat.metallic_specular = 0.3
	mat.uv1_triplanar = true
	mat.uv1_world_triplanar = true
	mat.uv1_triplanar_sharpness = 4.0
	mat.uv1_scale = uv_scale
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return mat


static func backrooms_wall_material() -> StandardMaterial3D:
	if materials.has("backrooms_wall"):
		return materials["backrooms_wall"]
	var mat := backrooms_base("BackroomsWallpaper", BACKROOMS_WALL_ALBEDO, BACKROOMS_WALL_NORMAL, BACKROOMS_WALL_SCALE, 0.88, 0.45)
	materials["backrooms_wall"] = mat
	return mat


static func backrooms_floor_material() -> StandardMaterial3D:
	if materials.has("backrooms_floor"):
		return materials["backrooms_floor"]
	var mat := backrooms_base("BackroomsCarpet", BACKROOMS_CARPET_ALBEDO, BACKROOMS_CARPET_NORMAL, BACKROOMS_CARPET_SCALE, 0.94, 0.7)
	mat.metallic_specular = 0.15
	materials["backrooms_floor"] = mat
	return mat


static func backrooms_ceiling_material() -> StandardMaterial3D:
	if materials.has("backrooms_ceiling"):
		return materials["backrooms_ceiling"]
	var mat := backrooms_base("BackroomsCeilingTiles", BACKROOMS_CEILING_ALBEDO, "", BACKROOMS_CEILING_SCALE, 0.9, 0.0)
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.emission_enabled = true
	mat.emission = BACKROOMS_CEILING_GLOW
	mat.emission_texture = texture(BACKROOMS_CEILING_EMISSION)
	mat.emission_energy_multiplier = BACKROOMS_CEILING_ENERGY
	mat.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY
	materials["backrooms_ceiling"] = mat
	return mat


static func is_backrooms_material(mat) -> bool:
	return mat != null and mat in [materials.get("backrooms_wall"), materials.get("backrooms_floor"), materials.get("backrooms_ceiling")]


static func cached_mesh(key: String) -> Mesh:
	return meshes.get(key, null)


static func store_mesh(key: String, mesh: Mesh) -> Mesh:
	meshes[key] = mesh
	return mesh


static func begin() -> SurfaceTool:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	return st


static func commit(st: SurfaceTool, tangents := true) -> ArrayMesh:
	if tangents:
		st.generate_tangents()
	return st.commit()


static func face_uv(p: Vector3, n: Vector3, grain: Vector3) -> Vector2:
	var gv := grain - n * n.dot(grain)
	if gv.length() < 0.2:
		var alt := Vector3.RIGHT if absf(n.y) < 0.9 else Vector3.BACK
		gv = alt - n * n.dot(alt)
	gv = gv.normalized()
	var gu := n.cross(gv).normalized()
	return Vector2(p.dot(gu), p.dot(gv)) * WOOD_UV_SCALE


static func add_tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, n: Vector3, grain: Vector3) -> void:
	if (b - a).cross(c - a).dot(n) > 0.0:
		var t := b
		b = c
		c = t
	for p in [a, b, c]:
		st.set_normal(n)
		st.set_uv(face_uv(p, n, grain))
		st.add_vertex(p)


static func add_quad(st: SurfaceTool, q: Array, center: Vector3, grain: Vector3) -> void:
	var n: Vector3 = (q[1] - q[0]).cross(q[2] - q[0])
	if n.length() < 0.0000001:
		n = (q[2] - q[0]).cross(q[3] - q[0])
	if n.length() < 0.0000001:
		return
	n = n.normalized()
	var mid: Vector3 = (q[0] + q[1] + q[2] + q[3]) * 0.25
	if n.dot(mid - center) < 0.0:
		n = -n
	add_tri(st, q[0], q[1], q[2], n, grain)
	add_tri(st, q[0], q[2], q[3], n, grain)


static func add_hexa(st: SurfaceTool, c: Array, xform := Transform3D.IDENTITY, grain := Vector3.ZERO) -> void:
	var p := []
	for v in c:
		p.append(xform * v)
	var center := Vector3.ZERO
	for v in p:
		center += v
	center /= 8.0
	var g := grain
	if g == Vector3.ZERO:
		var ex: Vector3 = (p[1] - p[0])
		var ez: Vector3 = (p[3] - p[0])
		var ey: Vector3 = (p[4] - p[0])
		g = ex
		if ey.length() > g.length():
			g = ey
		if ez.length() > g.length():
			g = ez
	else:
		g = xform.basis * g
	g = g.normalized()
	add_quad(st, [p[0], p[1], p[2], p[3]], center, g)
	add_quad(st, [p[4], p[5], p[6], p[7]], center, g)
	for i in 4:
		var j := (i + 1) % 4
		add_quad(st, [p[i], p[j], p[j + 4], p[i + 4]], center, g)


static func add_box(st: SurfaceTool, center: Vector3, size: Vector3, xform := Transform3D.IDENTITY, grain := Vector3.ZERO) -> void:
	var h := size * 0.5
	add_hexa(st, [
		center + Vector3(-h.x, -h.y, -h.z), center + Vector3(h.x, -h.y, -h.z), center + Vector3(h.x, -h.y, h.z), center + Vector3(-h.x, -h.y, h.z),
		center + Vector3(-h.x, h.y, -h.z), center + Vector3(h.x, h.y, -h.z), center + Vector3(h.x, h.y, h.z), center + Vector3(-h.x, h.y, h.z)], xform, grain)


static func add_tapered(st: SurfaceTool, bottom: Vector3, height: float, bottom_half: Vector2, top_half: Vector2, top_shift := Vector3.ZERO, xform := Transform3D.IDENTITY) -> void:
	var b := bottom
	var t := bottom + Vector3(0.0, height, 0.0) + top_shift
	add_hexa(st, [
		b + Vector3(-bottom_half.x, 0.0, -bottom_half.y), b + Vector3(bottom_half.x, 0.0, -bottom_half.y),
		b + Vector3(bottom_half.x, 0.0, bottom_half.y), b + Vector3(-bottom_half.x, 0.0, bottom_half.y),
		t + Vector3(-top_half.x, 0.0, -top_half.y), t + Vector3(top_half.x, 0.0, -top_half.y),
		t + Vector3(top_half.x, 0.0, top_half.y), t + Vector3(-top_half.x, 0.0, top_half.y)], xform, Vector3.UP)


static func add_bevel_slab(st: SurfaceTool, center: Vector3, size: Vector3, bevel: float, grain := Vector3.RIGHT) -> void:
	var h := size * 0.5
	var core := h.y * 0.5
	var b := minf(bevel, minf(h.x, h.z) * 0.5)
	add_box(st, center + Vector3(0.0, -core * 0.5, 0.0), Vector3(size.x, size.y - core, size.z), Transform3D.IDENTITY, grain)
	var y0 := center.y + h.y - core
	var y1 := center.y + h.y
	add_hexa(st, [
		Vector3(center.x - h.x, y0, center.z - h.z), Vector3(center.x + h.x, y0, center.z - h.z),
		Vector3(center.x + h.x, y0, center.z + h.z), Vector3(center.x - h.x, y0, center.z + h.z),
		Vector3(center.x - h.x + b, y1, center.z - h.z + b), Vector3(center.x + h.x - b, y1, center.z - h.z + b),
		Vector3(center.x + h.x - b, y1, center.z + h.z - b), Vector3(center.x - h.x + b, y1, center.z + h.z - b)], Transform3D.IDENTITY, grain)


static func emit_tri(st: SurfaceTool, v: Array, outward: Vector3) -> void:
	var a: Vector3 = v[0][0]
	var b: Vector3 = v[1][0]
	var c: Vector3 = v[2][0]
	var order := [0, 1, 2]
	if (b - a).cross(c - a).dot(outward) > 0.0:
		order = [0, 2, 1]
	for k in order:
		st.set_normal(v[k][1])
		st.set_uv(v[k][2])
		st.add_vertex(v[k][0])


static func add_cylinder(st: SurfaceTool, bottom: Vector3, height: float, r_bottom: float, r_top: float, segments := 20, caps := true) -> void:
	var y0 := bottom.y
	var y1 := bottom.y + height
	var slope := (r_bottom - r_top) / maxf(height, 0.0001)
	var cb := Vector3(bottom.x, y0, bottom.z)
	var ct := Vector3(bottom.x, y1, bottom.z)
	for i in segments:
		var a0 := TAU * float(i) / float(segments)
		var a1 := TAU * float(i + 1) / float(segments)
		var d0 := Vector3(cos(a0), 0.0, sin(a0))
		var d1 := Vector3(cos(a1), 0.0, sin(a1))
		var n0 := (d0 + Vector3(0.0, slope, 0.0)).normalized()
		var n1 := (d1 + Vector3(0.0, slope, 0.0)).normalized()
		var p00 := cb + d0 * r_bottom
		var p01 := cb + d1 * r_bottom
		var p10 := ct + d0 * r_top
		var p11 := ct + d1 * r_top
		var u0 := float(i) / float(segments)
		var u1 := float(i + 1) / float(segments)
		var out := d0 + d1
		emit_tri(st, [[p00, n0, Vector2(u0, 1.0)], [p10, n0, Vector2(u0, 0.0)], [p11, n1, Vector2(u1, 0.0)]], out)
		emit_tri(st, [[p00, n0, Vector2(u0, 1.0)], [p11, n1, Vector2(u1, 0.0)], [p01, n1, Vector2(u1, 1.0)]], out)
		if caps:
			emit_tri(st, [[ct, Vector3.UP, Vector2(0.5, 0.5)], [p11, Vector3.UP, Vector2(0.5 + d1.x * 0.5, 0.5 + d1.z * 0.5)], [p10, Vector3.UP, Vector2(0.5 + d0.x * 0.5, 0.5 + d0.z * 0.5)]], Vector3.UP)
			emit_tri(st, [[cb, Vector3.DOWN, Vector2(0.5, 0.5)], [p00, Vector3.DOWN, Vector2(0.5 + d0.x * 0.5, 0.5 + d0.z * 0.5)], [p01, Vector3.DOWN, Vector2(0.5 + d1.x * 0.5, 0.5 + d1.z * 0.5)]], Vector3.DOWN)
