extends Node3D

const EXIT_LIGHT_COLOR = Color(0.18, 1.0, 0.42)
const BLOCKED_LIGHT_COLOR = Color(1.0, 0.2, 0.15)
const FIRE_LIGHT_COLOR = Color(1.0, 0.45, 0.12)
const MAX_FIRE_LIGHTS = 6

var lighting_enabled := true
var emergency_mode := false
var flicker_phase := 0.0
var base_ambient_energy := 0.75
var base_fill_energy := 0.65
var env_node: WorldEnvironment
var fill_light: DirectionalLight3D
var exit_light_root := Node3D.new()
var fire_light_root := Node3D.new()
var exit_lights := []
var fire_lights := []


func _ready() -> void:
	name = "BuildingLights"
	add_child(exit_light_root)
	add_child(fire_light_root)
	env_node = WorldEnvironment.new()
	var env := Environment.new()
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.75, 0.78, 0.85)
	env.ambient_light_energy = 0.75
	env_node.environment = env
	add_child(env_node)
	fill_light = DirectionalLight3D.new()
	fill_light.shadow_enabled = false
	fill_light.light_energy = 0.65
	fill_light.rotation_degrees = Vector3(-55.0, 35.0, 0.0)
	add_child(fill_light)


func set_enabled(on: bool) -> void:
	lighting_enabled = on
	visible = on
	if env_node != null and env_node.environment != null:
		env_node.environment.ambient_light_energy = base_ambient_energy if on else 1.0


func set_base_energies(ambient: float, fill: float) -> void:
	base_ambient_energy = ambient
	base_fill_energy = fill
	if lighting_enabled and not emergency_mode and env_node != null and env_node.environment != null:
		env_node.environment.ambient_light_energy = ambient
		if fill_light != null:
			fill_light.light_energy = fill


func rebuild_exit_lights(all_exits: Array, blocked: Array) -> void:
	for child in exit_light_root.get_children():
		child.queue_free()
	exit_lights.clear()
	for i in all_exits.size():
		var pos: Vector3 = all_exits[i]
		var is_b := i in blocked
		var l := OmniLight3D.new()
		l.shadow_enabled = false
		l.omni_range = 6.5
		l.light_energy = 1.6 if is_b else 1.25
		l.light_color = BLOCKED_LIGHT_COLOR if is_b else EXIT_LIGHT_COLOR
		l.position = pos + Vector3(0.0, 2.2, 0.0)
		exit_light_root.add_child(l)
		exit_lights.append(l)


func sync_fire_lights(fire_cells: Array) -> void:
	emergency_mode = not fire_cells.is_empty()
	var needed := mini(fire_cells.size(), MAX_FIRE_LIGHTS)
	while fire_lights.size() < needed:
		var l := OmniLight3D.new()
		l.shadow_enabled = false
		l.omni_range = 7.5
		l.light_color = FIRE_LIGHT_COLOR
		l.light_energy = 2.0
		fire_light_root.add_child(l)
		fire_lights.append(l)
	for i in fire_lights.size():
		var l: OmniLight3D = fire_lights[i]
		if i < needed:
			var c: Array = fire_cells[i]
			l.visible = true
			l.position = Vector3(float(c[1]), float(c[2]) + 1.2, float(c[3]))
			l.light_energy = 1.4 + 1.6 * float(c[4])
		else:
			l.visible = false


func _process(delta: float) -> void:
	if not lighting_enabled or env_node == null or env_node.environment == null:
		return
	flicker_phase += delta * 11.0
	if emergency_mode:
		var flicker := 0.28 + 0.14 * sin(flicker_phase) * cos(flicker_phase * 0.43)
		env_node.environment.ambient_light_energy = clampf(flicker, 0.16, 0.45)
		if fill_light != null:
			fill_light.light_energy = clampf(flicker * 0.9, 0.12, 0.42)
		var pulse := 1.4 + 0.55 * absf(sin(flicker_phase * 0.5))
		for l in exit_lights:
			if is_instance_valid(l):
				l.light_energy = pulse
	else:
		env_node.environment.ambient_light_energy = base_ambient_energy
		if fill_light != null:
			fill_light.light_energy = base_fill_energy
