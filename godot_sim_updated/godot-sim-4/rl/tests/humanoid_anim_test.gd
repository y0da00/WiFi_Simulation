extends SceneTree

## Headless regression check for the rigged agent body:
##   godot --headless --path . --script res://rl/tests/humanoid_anim_test.gd
## Verifies scale, ground contact, facing, foot sliding per gait, the stumble
## timeline, per-agent tint isolation and the exhausted posture overlay.

const AgentScript = preload("res://rl/rl_agent.gd")
const DT = 1.0 / 60.0

var failures := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, what: String) -> void:
	print(("PASS  " if ok else "FAIL  ") + what)
	if not ok:
		failures += 1


func make_agent(color: Color) -> CharacterBody3D:
	var agent := CharacterBody3D.new()
	agent.set_script(AgentScript)
	get_root().add_child(agent)
	agent.set_physics_process(false)
	agent.add_visuals(color)
	agent.global_position = Vector3(0.0, AgentScript.HALF_HEIGHT, 0.0)
	agent.stand_visual()
	return agent


func bone_world(agent, bone: StringName) -> Vector3:
	var sk: Skeleton3D = agent.humanoid.skeleton
	return sk.global_transform * sk.get_bone_global_pose(sk.find_bone(bone)).origin


func step(agent, velocity: Vector3) -> void:
	agent.global_position += velocity * DT
	agent.velocity = velocity
	agent.update_visual(DT)
	await process_frame


func run() -> void:
	var agent := make_agent(Color(0.2, 0.75, 0.25))
	for i in 30:
		await step(agent, Vector3.ZERO)
	var mesh: MeshInstance3D = agent.humanoid.mesh
	var box: AABB = mesh.global_transform * mesh.get_aabb()
	var feet := agent.global_position.y - AgentScript.HALF_HEIGHT
	print("rest box min y %.3f max y %.3f (ground %.3f, stature %.3f)" % [box.position.y, box.end.y, feet, agent.humanoid.stature])
	check(absf(box.position.y - feet) < 0.02, "rest mesh sole sits on the floor")
	var height: float = (box.end.y - box.position.y)
	check(height > 1.60 and height < 1.85, "standing height %.3f m" % height)
	var toe := minf(bone_world(agent, &"LeftToes").y, bone_world(agent, &"RightToes").y) - feet
	check(toe > -0.02 and toe < 0.05, "idle toes on ground (%.3f m)" % toe)
	var facing := bone_world(agent, &"LeftToes").z - bone_world(agent, &"LeftFoot").z
	check(facing < 0.0, "yaw 0 faces -Z (toe dz %.3f)" % facing)

	for spd: float in [0.6, 1.3, 2.4, 3.5]:
		agent.global_position = Vector3(0.0, AgentScript.HALF_HEIGHT, 0.0)
		agent.stand_visual()
		var samples := []
		for i in 240:
			await step(agent, Vector3(0.0, 0.0, -spd))
			if i >= 60:
				samples.append(bone_world(agent, &"LeftToes"))
		var low := INF
		for p in samples:
			low = minf(low, p.y)
		var slides := []
		for i in range(1, samples.size()):
			var vz: float = (samples[i].z - samples[i - 1].z) / DT
			if samples[i].y < low + 0.015 and samples[i - 1].y < low + 0.015 and vz > -spd:
				slides.append(absf(vz))
		slides.sort()
		var med: float = slides[slides.size() / 2] if not slides.is_empty() else 0.0
		print("speed %.1f m/s gait %.2f rate %.2f planted-toe slide median %.2f m/s (%d samples) toe min y %.3f" % [spd, agent.humanoid.gait, agent.humanoid.anim.get(&"parameters/loco_rate/scale"), med, slides.size(), low - feet])
		var limit: float = 0.25 * spd + 0.1 if spd < 2.0 else 0.6 * spd
		check(med < limit, "planted foot slide %.2f < %.2f m/s at %.1f m/s" % [med, limit, spd])
		check(low - feet > -0.06 and low - feet < 0.06, "feet stay on the floor at %.1f m/s" % spd)

	agent.global_position = Vector3(0.0, AgentScript.HALF_HEIGHT, 0.0)
	agent.stand_visual()
	for i in 30:
		await step(agent, Vector3.ZERO)
	agent.fall(3.0)
	var lowest := INF
	var t := 0.0
	while agent.fallen:
		agent.recovery_left = maxf(agent.recovery_left - DT, 0.0)
		if agent.recovery_left <= 0.0:
			agent.fallen = false
		await step(agent, Vector3.ZERO)
		t += DT
		lowest = minf(lowest, bone_world(agent, &"Hips").y - feet)
	for i in 10:
		await step(agent, Vector3.ZERO)
	var hips_after := bone_world(agent, &"Hips").y - feet
	print("fall: lowest hips %.3f m, hips after recovery %.3f m, fall weight %.2f" % [lowest, hips_after, agent.humanoid.fall_weight])
	check(lowest < 0.3, "stumble reaches the floor")
	check(hips_after > 0.75 and agent.humanoid.fall_weight == 0.0, "agent is fully upright after recovery")

	var other := make_agent(Color(0.25, 0.55, 0.95))
	agent.set_tint(Color(1, 0, 0))
	other.set_tint(Color(0, 0, 1))
	var a_col: Color = agent.humanoid.mesh.get_surface_override_material(0).albedo_color
	var b_col: Color = other.humanoid.mesh.get_surface_override_material(0).albedo_color
	check(a_col == Color(1, 0, 0) and b_col == Color(0, 0, 1), "tints are per agent")

	var head_before := await modified_head(agent)
	agent.exhausted = true
	for i in 90:
		await step(agent, Vector3.ZERO)
	var head_after := await modified_head(agent)
	print("overlay hunch %.3f active %s exhausted %s" % [agent.humanoid.overlay.hunch, agent.humanoid.overlay.active, agent.exhausted])
	print("exhausted head shift forward %.3f m, down %.3f m" % [head_before.z - head_after.z, head_before.y - head_after.y])
	check(head_before.z - head_after.z > 0.03, "exhausted agents hunch forward")

	agent.visible = false
	agent.update_visual(DT)
	check(not agent.humanoid.overlay.active, "hidden agents skip pose work")

	print("RESULT %s (%d failures)" % ["OK" if failures == 0 else "FAILED", failures])
	quit(1 if failures > 0 else 0)


## Modifier output only exists between modification_processed and the skeleton's
## pose restore, so sample the head there.
func modified_head(agent) -> Vector3:
	agent.update_visual(DT)
	await agent.humanoid.overlay.modification_processed
	return bone_world(agent, &"Head")

