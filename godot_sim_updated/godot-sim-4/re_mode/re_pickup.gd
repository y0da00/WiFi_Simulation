extends Node3D

const RANGE = 2.4
const AMMO_PISTOL = 18
const AMMO_RIFLE = 24
const HEAL = 45.0
const KINDS = {
	"ammo": {"label": "Ammo Crate", "prompt": "[E] Pick up Ammo Crate (+18 9mm / +24 Rifle)",
		"light": Color(1.0, 0.62, 0.18), "energy": 0.9},
	"medkit": {"label": "Green Herb", "prompt": "[E] Pick up Green Herb (+45 HP)",
		"light": Color(0.25, 1.0, 0.35), "energy": 0.9},
	"keycard": {"label": "Exit Keycard", "prompt": "[E] Take Exit Keycard",
		"light": Color(0.25, 0.9, 1.0), "energy": 1.6},
}

var kind := "ammo"
var floor_index := 0
var plane_pos := Vector2.ZERO
var base_y := 0.0
var taken := false
var t := 0.0
var spin: Node3D
var light: OmniLight3D
var glow_mats := []


func setup(type_name: String, fi: int, p: Vector2, ground: float) -> void:
	kind = type_name if KINDS.has(type_name) else "ammo"
	floor_index = fi
	plane_pos = p
	base_y = ground
	t = randf() * TAU
	name = "%s_%d" % [kind.capitalize(), get_instance_id() % 100000]
	position = Vector3(p.x, ground, p.y)
	spin = Node3D.new()
	spin.name = "Spin"
	add_child(spin)
	match kind:
		"ammo":
			build_ammo()
		"medkit":
			build_herb()
		"keycard":
			build_keycard()
	var ring = MeshInstance3D.new()
	var disc = CylinderMesh.new()
	disc.top_radius = 0.42 if kind == "keycard" else 0.32
	disc.bottom_radius = disc.top_radius
	disc.height = 0.01
	disc.radial_segments = 24
	ring.mesh = disc
	ring.material_override = glow(KINDS[kind].light, 1.4, 0.35)
	ring.position.y = 0.012
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ring)
	light = OmniLight3D.new()
	light.light_color = KINDS[kind].light
	light.light_energy = KINDS[kind].energy
	light.omni_range = 3.2 if kind == "keycard" else 2.4
	light.shadow_enabled = false
	light.position.y = 0.6
	add_child(light)


func glow(color: Color, energy: float, alpha := 1.0) -> StandardMaterial3D:
	var m = StandardMaterial3D.new()
	m.albedo_color = Color(color.r, color.g, color.b, alpha)
	m.emission_enabled = true
	m.emission = color
	m.emission_energy_multiplier = energy
	if alpha < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow_mats.append(m)
	return m


func solid(color: Color, metal := 0.1, rough := 0.7) -> StandardMaterial3D:
	var m = StandardMaterial3D.new()
	m.albedo_color = color
	m.metallic = metal
	m.roughness = rough
	return m


func add_box(size: Vector3, mat: Material, pos: Vector3, rot := Vector3.ZERO) -> MeshInstance3D:
	var m = MeshInstance3D.new()
	var b = BoxMesh.new()
	b.size = size
	m.mesh = b
	m.material_override = mat
	m.position = pos
	m.rotation = rot
	spin.add_child(m)
	return m


func add_cyl(r_top: float, r_bottom: float, height: float, mat: Material, pos: Vector3, rot := Vector3.ZERO) -> MeshInstance3D:
	var m = MeshInstance3D.new()
	var c = CylinderMesh.new()
	c.top_radius = r_top
	c.bottom_radius = r_bottom
	c.height = height
	c.radial_segments = 12
	m.mesh = c
	m.material_override = mat
	m.position = pos
	m.rotation = rot
	spin.add_child(m)
	return m


func build_ammo() -> void:
	var olive = solid(Color(0.24, 0.27, 0.16), 0.2, 0.75)
	var band = glow(Color(1.0, 0.6, 0.12), 2.2)
	var brass = solid(Color(0.85, 0.62, 0.25), 0.9, 0.3)
	add_box(Vector3(0.42, 0.22, 0.28), olive, Vector3(0, 0.11, 0))
	add_box(Vector3(0.43, 0.035, 0.285), band, Vector3(0, 0.17, 0))
	add_box(Vector3(0.12, 0.03, 0.02), solid(Color(0.1, 0.1, 0.1)), Vector3(0, 0.235, 0))
	for i in 5:
		add_cyl(0.014, 0.014, 0.07, brass, Vector3(-0.1 + i * 0.05, 0.26, 0.06))
		add_cyl(0.004, 0.014, 0.02, brass, Vector3(-0.1 + i * 0.05, 0.305, 0.06))


func build_herb() -> void:
	var pot = solid(Color(0.42, 0.24, 0.14), 0.0, 0.9)
	var soil = solid(Color(0.12, 0.08, 0.05))
	var leaf = glow(Color(0.2, 0.95, 0.3), 1.6)
	add_cyl(0.13, 0.1, 0.2, pot, Vector3(0, 0.1, 0))
	add_cyl(0.12, 0.12, 0.02, soil, Vector3(0, 0.2, 0))
	for i in 7:
		var a = TAU * float(i) / 7.0
		var blade = add_box(Vector3(0.05, 0.22, 0.012), leaf, Vector3(cos(a) * 0.05, 0.3, sin(a) * 0.05))
		blade.rotation = Vector3(0.45 * sin(a), -a, 0.45 * cos(a))
	add_box(Vector3(0.05, 0.26, 0.012), leaf, Vector3(0, 0.33, 0))


func build_keycard() -> void:
	var card = glow(Color(0.2, 0.85, 1.0), 2.4)
	var gold = glow(Color(1.0, 0.78, 0.25), 2.0)
	var dark = solid(Color(0.05, 0.06, 0.08), 0.3, 0.4)
	var holder = Node3D.new()
	holder.position = Vector3(0, 0.55, 0)
	holder.rotation = Vector3(0, 0, 0.12)
	spin.add_child(holder)
	for spec in [[Vector3(0.24, 0.15, 0.012), card, Vector3.ZERO], [Vector3(0.06, 0.045, 0.014), gold, Vector3(-0.06, 0.01, 0)],
			[Vector3(0.24, 0.025, 0.014), dark, Vector3(0, -0.05, 0)], [Vector3(0.08, 0.012, 0.014), gold, Vector3(0.06, 0.035, 0)]]:
		var m = MeshInstance3D.new()
		var b = BoxMesh.new()
		b.size = spec[0]
		m.mesh = b
		m.material_override = spec[1]
		m.position = spec[2]
		holder.add_child(m)
	add_cyl(0.16, 0.2, 0.3, solid(Color(0.12, 0.12, 0.13), 0.6, 0.4), Vector3(0, 0.15, 0))


func prompt() -> String:
	return KINDS[kind].prompt


func label() -> String:
	return KINDS[kind].label


func center() -> Vector3:
	return global_position + Vector3(0, 0.3, 0)


func tick(delta: float) -> void:
	if taken:
		return
	t += delta
	spin.rotation.y = t * (1.2 if kind == "keycard" else 0.7)
	spin.position.y = 0.06 + sin(t * 2.2) * 0.05
	var pulse = 0.75 + 0.25 * sin(t * 3.0)
	light.light_energy = KINDS[kind].energy * pulse


func collect() -> void:
	taken = true
	visible = false
