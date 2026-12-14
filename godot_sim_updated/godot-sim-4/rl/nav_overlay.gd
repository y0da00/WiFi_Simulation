extends Node3D

const EXIT_COLOR = Color(0.1, 1.0, 0.35)
const EVACUATED_COLOR = Color(0.25, 0.72, 1.0, 0.9)
const ROUTE_COLOR = Color(1.0, 0.9, 0.1)
const RAY_COLOR = Color(0.3, 0.8, 1.0, 0.6)
const DOOR_RAY_COLOR = Color(1.0, 0.45, 0.1, 0.8)
const AGENT_RAY_COLOR = Color(1.0, 0.2, 0.8, 0.8)
const DOOR_COLORS = [Color(0.6, 0.6, 0.6, 0.35), Color(1.0, 0.85, 0.1, 0.8), Color(1.0, 0.15, 0.1, 0.9)]
const LIFT = 0.04
const STAIR_COLOR = Color(1.0, 0.6, 0.15)
const BLOCKED_COLOR = Color(1.0, 0.12, 0.1)

var world
var nav
var floor_nodes := []
var door_materials := []
var heatmaps := []
var route_mesh := ImmediateMesh.new()
var ray_mesh := ImmediateMesh.new()
var show_route := true
var show_rays := false
var show_heatmap := false
var evac_markers := []


func setup(w) -> void:
	world = w
	nav = w.nav
	var door_states = []
	for c in DOOR_COLORS:
		door_states.append(unshaded(c))
	door_materials = door_states
	for f in nav.floors:
		var node = Node3D.new()
		node.name = "NavFloor%d" % (f.index + 1)
		add_child(node)
		floor_nodes.append(node)
		for e in f.exits:
			add_exit_marker(node, Vector3(e.x, f.y, e.y))
		for e in f.blocked_exits:
			add_blocked_marker(node, Vector3(e.x, f.y, e.y))
		if nav.multifloor:
			for st in f.stairs_out:
				add_stair_marker(node, Vector3(st.src_point().x, f.y, st.src_point().y))
		for d in f.doors:
			var marker = MeshInstance3D.new()
			var disc = CylinderMesh.new()
			disc.top_radius = 0.28
			disc.bottom_radius = 0.28
			disc.height = 0.02
			marker.mesh = disc
			marker.material_override = door_materials[0]
			marker.position = Vector3(d.center.x, f.y + LIFT + 0.01, d.center.y)
			marker.name = "Door%d" % d.id
			node.add_child(marker)
		heatmaps.append(null)
	add_line_instance(route_mesh)
	add_line_instance(ray_mesh)


func unshaded(color: Color) -> StandardMaterial3D:
	var mat = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = color
	mat.vertex_color_use_as_albedo = true
	if color.a < 1.0:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return mat


func add_line_instance(mesh: ImmediateMesh) -> void:
	var instance = MeshInstance3D.new()
	instance.mesh = mesh
	var mat = unshaded(Color.WHITE)
	mat.no_depth_test = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	instance.material_override = mat
	add_child(instance)


func add_exit_marker(parent: Node3D, at: Vector3) -> void:
	var ring = MeshInstance3D.new()
	var disc = CylinderMesh.new()
	disc.top_radius = 0.55
	disc.bottom_radius = 0.55
	disc.height = 0.04
	ring.mesh = disc
	var mat = unshaded(Color(EXIT_COLOR, 0.7))
	ring.material_override = mat
	ring.position = at + Vector3(0, LIFT, 0)
	parent.add_child(ring)
	var pole = MeshInstance3D.new()
	var beam = CylinderMesh.new()
	beam.top_radius = 0.05
	beam.bottom_radius = 0.05
	beam.height = 2.2
	pole.mesh = beam
	pole.material_override = unshaded(Color(EXIT_COLOR, 0.5))
	pole.position = at + Vector3(0, 1.1, 0)
	parent.add_child(pole)
	var label = Label3D.new()
	label.text = "EXIT"
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.modulate = EXIT_COLOR
	label.outline_size = 8
	label.font_size = 48
	label.pixel_size = 0.006
	label.position = at + Vector3(0, 2.4, 0)
	parent.add_child(label)


func add_blocked_marker(parent: Node3D, at: Vector3) -> void:
	var ring = MeshInstance3D.new()
	var disc = CylinderMesh.new()
	disc.top_radius = 0.55
	disc.bottom_radius = 0.55
	disc.height = 0.04
	ring.mesh = disc
	ring.material_override = unshaded(Color(BLOCKED_COLOR, 0.75))
	ring.position = at + Vector3(0, LIFT, 0)
	parent.add_child(ring)


func add_stair_marker(parent: Node3D, at: Vector3) -> void:
	var ring = MeshInstance3D.new()
	var disc = CylinderMesh.new()
	disc.top_radius = 0.35
	disc.bottom_radius = 0.35
	disc.height = 0.03
	ring.mesh = disc
	ring.material_override = unshaded(Color(STAIR_COLOR, 0.7))
	ring.position = at + Vector3(0, LIFT, 0)
	parent.add_child(ring)
	var label = Label3D.new()
	label.text = "STAIRS DOWN"
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.modulate = STAIR_COLOR
	label.outline_size = 8
	label.font_size = 36
	label.pixel_size = 0.006
	label.position = at + Vector3(0, 1.6, 0)
	parent.add_child(label)


func heatmap_for(f) -> MeshInstance3D:
	if heatmaps[f.index] != null:
		return heatmaps[f.index]
	var img = Image.create(nav.width, nav.height, false, Image.FORMAT_RGBA8)
	var top = max(f.max_distance, 1.0)
	for idx in nav.width * nav.height:
		var d = f.distance[idx]
		var color = Color(0, 0, 0, 0)
		if f.exit[idx] == 1:
			color = Color(EXIT_COLOR, 0.8)
		elif d < INF:
			color = Color.from_hsv(0.33 * (1.0 - clamp(d / top, 0.0, 1.0)), 0.85, 0.95, 0.55)
		elif f.in_floor[idx] == 1 and f.raw[idx] == 0:
			color = Color(0.3, 0.3, 1.0, 0.45)
		img.set_pixel(idx % nav.width, idx / nav.width, color)
	var mat = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	mat.albedo_texture = ImageTexture.create_from_image(img)
	var plane = PlaneMesh.new()
	plane.size = Vector2(nav.width, nav.height) * nav.CELL
	var mesh = MeshInstance3D.new()
	mesh.mesh = plane
	mesh.material_override = mat
	mesh.position = Vector3(nav.origin.x + plane.size.x / 2, f.y + LIFT, nav.origin.y + plane.size.y / 2)
	floor_nodes[f.index].add_child(mesh)
	heatmaps[f.index] = mesh
	return mesh


func clear_evac_markers() -> void:
	for marker in evac_markers:
		if is_instance_valid(marker):
			marker.queue_free()
	evac_markers.clear()


func add_evac_marker(floor_index: int, at: Vector2) -> void:
	if floor_index < 0 or floor_index >= floor_nodes.size():
		return
	var marker = MeshInstance3D.new()
	var disc = CylinderMesh.new()
	disc.top_radius = 0.22
	disc.bottom_radius = 0.22
	disc.height = 0.025
	marker.mesh = disc
	marker.material_override = unshaded(EVACUATED_COLOR)
	marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var y = nav.floors[floor_index].y
	marker.position = Vector3(at.x, y + LIFT + 0.03, at.y)
	floor_nodes[floor_index].add_child(marker)
	evac_markers.append(marker)


func set_shown_floor(index: int) -> void:
	for i in floor_nodes.size():
		floor_nodes[i].visible = i == index
	for f in nav.floors:
		if show_heatmap and f.index == index:
			heatmap_for(f).visible = true
		elif heatmaps[f.index] != null:
			heatmaps[f.index].visible = false


func toggle_heatmap(index: int) -> bool:
	show_heatmap = not show_heatmap
	set_shown_floor(index)
	return show_heatmap


func refresh(controller) -> void:
	route_mesh.clear_surfaces()
	ray_mesh.clear_surfaces()
	if controller == null:
		return
	var f = controller.nav_floor
	for d in f.doors:
		var marker = floor_nodes[f.index].get_node_or_null("Door%d" % d.id)
		if marker:
			var passes = controller.door_passes.get(controller.door_key(d.id), 0)
			marker.material_override = door_materials[min(passes, DOOR_COLORS.size() - 1)]
	if show_route:
		var points = route_points(controller)
		if points.size() >= 2:
			route_mesh.surface_begin(Mesh.PRIMITIVE_LINE_STRIP)
			for p in points:
				route_mesh.surface_set_color(ROUTE_COLOR)
				route_mesh.surface_add_vertex(p)
			route_mesh.surface_end()
	if show_rays and not controller.ray_hits.is_empty():
		var from = controller.agent.global_position + Vector3(0, controller.RAY_LIFT, 0)
		ray_mesh.surface_begin(Mesh.PRIMITIVE_LINES)
		for k in controller.ray_hits.size():
			var hit = controller.ray_hits[k]
			var color = RAY_COLOR
			if controller.ray_doors[k]:
				color = DOOR_RAY_COLOR
			elif k < controller.ray_agents.size() and controller.ray_agents[k]:
				color = AGENT_RAY_COLOR
			ray_mesh.surface_set_color(color)
			ray_mesh.surface_add_vertex(from)
			ray_mesh.surface_set_color(color)
			ray_mesh.surface_add_vertex(hit)
		ray_mesh.surface_end()


func route_points(controller) -> Array:
	var lift = 0.12
	var result = []
	var pos = controller.agent.plane_position()
	var f = controller.nav_floor
	var stair = controller.stair
	if stair == null:
		var band = nav.stair_band(controller.floor_index, pos) if nav.multifloor else null
		if band != null and band.src() == controller.floor_index:
			stair = band
	if stair != null:
		result.append(controller.agent.global_position - Vector3(0, controller.agent.HALF_HEIGHT - lift, 0))
		var start_x = clamp(stair.along(pos), 0.0, stair.run) if controller.stair != null else stair.src_x()
		append_stair(result, stair, lift, start_x)
		f = nav.floors[stair.dst()]
		pos = stair.dst_point()
	var current = f
	for hop in nav.floors.size():
		var points = nav.route(current, pos)
		for p in points:
			result.append(Vector3(p.x, current.y + lift, p.y))
		if not nav.multifloor or points.is_empty():
			break
		var last = points[points.size() - 1]
		var next = null
		for s in current.stairs_out:
			if s.d_foot < INF and s.in_band(last, current.index, nav.STAIR_BAND_REACH, nav.STAIR_BAND_PAD):
				next = s
		if next == null:
			break
		append_stair(result, next, lift, next.src_x())
		current = nav.floors[next.dst()]
		pos = next.dst_point()
	return result


func append_stair(result: Array, s, lift: float, start_x := -1.0) -> void:
	var xs = [start_x if start_x >= 0.0 else s.src_x(), s.dst_x()]
	for x in xs:
		var p = s.point(x, 0.0)
		result.append(Vector3(p.x, s.height_at(x) + lift, p.y))
	result.append(Vector3(s.dst_point().x, s.dst_y() + lift, s.dst_point().y))
