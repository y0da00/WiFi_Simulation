extends RefCounted


static func load_glb(path: String) -> Dictionary:
	var clean := path.strip_edges()
	if clean == "" or not FileAccess.file_exists(clean):
		return {"ok": false, "error": "File not found: %s" % clean}
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var err := doc.append_from_file(clean, state)
	if err != OK:
		return {"ok": false, "error": "GLTF parse failed (%d)" % err}
	var scene := doc.generate_scene(state)
	if scene == null:
		return {"ok": false, "error": "GLTF scene generation failed"}
	var holder := Node3D.new()
	holder.add_child(scene)
	var bounds := compute_bounds(scene, Transform3D.IDENTITY)
	var size: Vector3 = bounds.size if bounds.has_bounds else Vector3.ONE
	size = size.clamp(Vector3(0.15, 0.15, 0.15), Vector3(18.0, 12.0, 18.0))
	if bounds.has_bounds:
		var center: Vector3 = bounds.aabb.get_center()
		scene.position = -center
	return {"ok": true, "node": holder, "size": size, "name": clean.get_file()}


static func compute_bounds(node: Node, xform: Transform3D) -> Dictionary:
	var cur := xform
	if node is Node3D:
		cur = xform * (node as Node3D).transform
	var has_b := false
	var total := AABB()
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh != null:
			var local_aabb := mi.mesh.get_aabb()
			var corners := [
				local_aabb.position,
				local_aabb.position + Vector3(local_aabb.size.x, 0.0, 0.0),
				local_aabb.position + Vector3(0.0, local_aabb.size.y, 0.0),
				local_aabb.position + Vector3(0.0, 0.0, local_aabb.size.z),
				local_aabb.position + Vector3(local_aabb.size.x, local_aabb.size.y, 0.0),
				local_aabb.position + Vector3(local_aabb.size.x, 0.0, local_aabb.size.z),
				local_aabb.position + Vector3(0.0, local_aabb.size.y, local_aabb.size.z),
				local_aabb.position + local_aabb.size,
			]
			for c in corners:
				var wc: Vector3 = cur * c
				if not has_b:
					total = AABB(wc, Vector3.ZERO)
					has_b = true
				else:
					total = total.expand(wc)
	for child in node.get_children():
		var sub := compute_bounds(child, cur)
		if sub.has_bounds:
			if not has_b:
				total = sub.aabb
				has_b = true
			else:
				total = total.merge(sub.aabb)
	return {"has_bounds": has_b, "aabb": total, "size": total.size}
