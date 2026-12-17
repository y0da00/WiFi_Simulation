extends Node3D

## Rigged humanoid body for an evacuation agent: the CC0 Quaternius mannequin
## (retargeted to Godot's SkeletonProfileHumanoid on import) driven by an
## AnimationTree, plus small procedural overlays (banking, stair lean, hunch).
## Built only for windowed runs; headless training never instantiates it.

const PoseOverlay = preload("res://rl/agent_pose_overlay.gd")
const MODEL_PATH = "res://assets/humanoid/ual_mannequin.glb"
const MODEL_HEIGHT = 1.829
const TARGET_HEIGHT = 1.76
const MODEL_SCALE = TARGET_HEIGHT / MODEL_HEIGHT

## Ground speed (m/s, at model scale) at which each clip's planted foot does not slide.
const WALK_MPS = 1.03
const JOG_MPS = 3.4
const SPRINT_MPS = 4.8
## Brisk walking keeps the walk clip (raising cadence) up to this speed before jogging.
const WALK_TOP_MPS = 1.75
## Native cycle lengths (s) and the phase where the left foot is furthest forward.
const WALK_LEN = 1.3333
const JOG_LEN = 0.9167
const SPRINT_LEN = 0.6667
const JOG_PHASE = 0.97
const SPRINT_PHASE = 0.854

const GAIT_IDLE = 0.0
const GAIT_WALK = 1.0
const GAIT_JOG = 2.0
const GAIT_SPRINT = 3.0
const START_SPEED = 0.04
const FULL_STEP_SPEED = 0.3
const MIN_STEP_SHARE = 0.25

## Death01 clip timeline used for stumbles: skip the stagger, lie still, rewind to stand.
const FALL_CLIP = &"Death01"
const FALL_START = 0.3
const FALL_RATE = 1.15
const FALL_DOWN = 1.15
const FALL_BLEND_IN = 7.0
const GETUP_MAX = 1.4
const GETUP_SHARE = 0.45
const PUPPET_GETUP = 1.0

const BANK_GAIN = 0.045
const BANK_MAX = 0.2
const STAIR_LEAN_GAIN = 0.12
const STAIR_LEAN_MAX = 0.12
const HUNCH_EXHAUSTED = 0.3
const HUNCH_CLIMB = 0.08
const BRACE_MAX = 0.6

const P_GAIT = &"parameters/loco/blend_position"
const P_RATE = &"parameters/loco_rate/scale"
const P_FALL_SEEK = &"parameters/fall_seek/seek_request"
const P_FALL_HOLD = &"parameters/fall_hold/scale"
const P_FALL_MIX = &"parameters/fall_mix/blend_amount"

static var model_scene: PackedScene
static var shared_root: AnimationNodeBlendTree

var tilt: Node3D
var model: Node3D
var skeleton: Skeleton3D
var mesh: MeshInstance3D
var anim: AnimationTree
var overlay: SkeletonModifier3D
var body_material: StandardMaterial3D
var joint_material: StandardMaterial3D
var stature := 1.0

var speed := 0.0
var gait := 0.0
var bank := 0.0
var stair_lean := 0.0
var hunch := 0.0
var brace := 0.0
var prev_pos := Vector3.ZERO
var prev_yaw := 0.0
var pos_valid := false
var fall_time := 0.0
var fall_weight := 0.0
var fall_clip_t := 0.0
var getup_time := -1.0
var getup_from := 0.0


func build(color: Color, body_stature: float) -> void:
	if model_scene == null:
		model_scene = load(MODEL_PATH)
	tilt = Node3D.new()
	add_child(tilt)
	model = model_scene.instantiate()
	model.rotation.y = PI
	tilt.add_child(model)
	set_stature(body_stature)
	skeleton = model.find_child("GeneralSkeleton", true, false)
	for node in skeleton.find_children("*", "MeshInstance3D", true, false):
		mesh = node
		break
	body_material = make_material(color)
	joint_material = make_material(color.darkened(0.45))
	mesh.set_surface_override_material(0, body_material)
	mesh.set_surface_override_material(1, joint_material)

	anim = AnimationTree.new()
	anim.tree_root = animation_root()
	anim.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	model.add_child(anim)
	anim.anim_player = anim.get_path_to(model.find_child("AnimationPlayer", true, false))
	anim.set(P_FALL_HOLD, 0.0)
	anim.set(P_FALL_MIX, 0.0)
	anim.active = true

	overlay = PoseOverlay.new()
	skeleton.add_child(overlay)


func make_material(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.7
	return mat


func set_stature(value: float) -> void:
	stature = value
	if model != null:
		model.scale = Vector3.ONE * MODEL_SCALE * stature


func set_tint(color: Color) -> void:
	if body_material != null:
		body_material.albedo_color = color
	if joint_material != null:
		joint_material.albedo_color = color.darkened(0.45)


static func cycle_clip(clip: StringName, length: float, phase: float) -> AnimationNodeAnimation:
	var node := AnimationNodeAnimation.new()
	node.animation = clip
	node.use_custom_timeline = true
	node.timeline_length = 1.0
	node.stretch_time_scale = true
	node.start_offset = phase * length
	node.loop_mode = Animation.LOOP_LINEAR
	return node


## One cycle of every locomotion clip is stretched to 1 s so the blend space keeps
## them phase-locked; loco_rate then plays cycles per second to match ground speed.
static func animation_root() -> AnimationNodeBlendTree:
	if shared_root != null:
		return shared_root
	var root := AnimationNodeBlendTree.new()
	var loco := AnimationNodeBlendSpace1D.new()
	loco.min_space = GAIT_IDLE
	loco.max_space = GAIT_SPRINT
	loco.sync = true
	var idle := AnimationNodeAnimation.new()
	idle.animation = &"Idle"
	loco.add_blend_point(idle, GAIT_IDLE, -1, &"idle")
	loco.add_blend_point(cycle_clip(&"Walk", WALK_LEN, 0.0), GAIT_WALK, -1, &"walk")
	loco.add_blend_point(cycle_clip(&"Jog_Fwd", JOG_LEN, JOG_PHASE), GAIT_JOG, -1, &"jog")
	loco.add_blend_point(cycle_clip(&"Sprint", SPRINT_LEN, SPRINT_PHASE), GAIT_SPRINT, -1, &"sprint")
	root.add_node(&"loco", loco, Vector2(0, 0))
	root.add_node(&"loco_rate", AnimationNodeTimeScale.new(), Vector2(200, 0))
	root.connect_node(&"loco_rate", 0, &"loco")
	var fall := AnimationNodeAnimation.new()
	fall.animation = FALL_CLIP
	root.add_node(&"fall_clip", fall, Vector2(0, 200))
	root.add_node(&"fall_seek", AnimationNodeTimeSeek.new(), Vector2(200, 200))
	root.connect_node(&"fall_seek", 0, &"fall_clip")
	root.add_node(&"fall_hold", AnimationNodeTimeScale.new(), Vector2(400, 200))
	root.connect_node(&"fall_hold", 0, &"fall_seek")
	root.add_node(&"fall_mix", AnimationNodeBlend2.new(), Vector2(600, 0))
	root.connect_node(&"fall_mix", 0, &"loco_rate")
	root.connect_node(&"fall_mix", 1, &"fall_hold")
	root.connect_node(&"output", 0, &"fall_mix")
	shared_root = root
	return root


func reset_pose() -> void:
	speed = 0.0
	gait = 0.0
	bank = 0.0
	stair_lean = 0.0
	hunch = 0.0
	brace = 0.0
	pos_valid = false
	fall_time = 0.0
	fall_weight = 0.0
	fall_clip_t = 0.0
	getup_time = -1.0
	if tilt != null:
		tilt.rotation = Vector3.ZERO
	if anim != null:
		anim.set(P_FALL_MIX, 0.0)
		anim.set(P_GAIT, GAIT_IDLE)
		anim.set(P_RATE, 1.0)


func body_scale() -> float:
	var parent := get_parent() as Node3D
	return stature * (parent.scale.x if parent != null else 1.0)


## Blend-space coordinate for a ground speed: idle..walk widens the step with speed,
## then walk -> jog -> sprint at the clips' natural speeds.
func gait_for(spd: float, s: float) -> float:
	var walk := WALK_MPS * MODEL_SCALE * s
	var jog := JOG_MPS * MODEL_SCALE * s
	var sprint := SPRINT_MPS * MODEL_SCALE * s
	if spd < walk:
		var share := smoothstep(START_SPEED, FULL_STEP_SPEED, spd) * lerpf(0.55, 1.0, spd / walk)
		return GAIT_IDLE + share
	var walk_top := WALK_TOP_MPS * MODEL_SCALE * s
	if spd < walk_top:
		return GAIT_WALK
	if spd < jog:
		return GAIT_WALK + (spd - walk_top) / (jog - walk_top)
	if spd < sprint:
		return GAIT_JOG + (spd - jog) / (sprint - jog)
	return GAIT_SPRINT


## Metres travelled per gait cycle at a blend-space coordinate.
func stride_for(g: float, s: float) -> float:
	var walk := WALK_MPS * WALK_LEN
	var jog := JOG_MPS * JOG_LEN
	var sprint := SPRINT_MPS * SPRINT_LEN
	var stride := walk * maxf(g, MIN_STEP_SHARE)
	if g > GAIT_JOG:
		stride = lerpf(jog, sprint, g - GAIT_JOG)
	elif g > GAIT_WALK:
		stride = lerpf(walk, jog, g - GAIT_WALK)
	return stride * MODEL_SCALE * s


func animate(agent: CharacterBody3D, delta: float) -> void:
	if anim == null or delta <= 0.0:
		return
	var pos := agent.global_position
	var raw: float = agent.current_speed()
	var vy := 0.0
	var yaw_rate := 0.0
	if pos_valid:
		var moved := Vector2(pos.x - prev_pos.x, pos.z - prev_pos.z).length() / delta
		if moved < 8.0:
			raw = moved
			vy = (pos.y - prev_pos.y) / delta
		yaw_rate = angle_difference(prev_yaw, agent.yaw) / delta
	prev_pos = pos
	prev_yaw = agent.yaw
	pos_valid = true

	var s := body_scale()
	speed = lerpf(speed, raw, clampf(10.0 * delta, 0.0, 1.0))
	gait = lerpf(gait, gait_for(speed, s), clampf(8.0 * delta, 0.0, 1.0))
	var cadence := speed / maxf(stride_for(gait, s), 0.05)
	var rate := lerpf(1.0, cadence, clampf(gait, 0.0, 1.0))

	update_fall(agent, delta)
	var upright := 1.0 - fall_weight
	var follow := clampf(6.0 * delta, 0.0, 1.0)
	var on_stairs: bool = agent.ramp != null
	var climbing := on_stairs and vy > 0.05
	var exhausted: bool = agent.exhausted
	bank = lerpf(bank, clampf(yaw_rate * speed * BANK_GAIN, -BANK_MAX, BANK_MAX) * upright, follow)
	var lean_goal := clampf(vy * STAIR_LEAN_GAIN, -STAIR_LEAN_MAX * 0.5, STAIR_LEAN_MAX) if on_stairs else 0.0
	stair_lean = lerpf(stair_lean, lean_goal * upright, follow)
	var hunch_goal := (HUNCH_EXHAUSTED if exhausted else 0.0) + (HUNCH_CLIMB if climbing else 0.0)
	hunch = lerpf(hunch, hunch_goal * upright, clampf(3.0 * delta, 0.0, 1.0))
	var push: float = agent.contact_push
	var brace_goal := clampf(push * 0.25 + (0.25 if agent.agent_contact else 0.0), 0.0, BRACE_MAX)
	brace = lerpf(brace, brace_goal * upright, follow)

	if not is_visible_in_tree():
		overlay.active = false
		return
	tilt.rotation = Vector3(-stair_lean, 0.0, bank)
	overlay.active = true
	overlay.hunch = hunch
	overlay.brace = brace
	overlay.breath = 1.0 if exhausted else 0.0
	anim.set(P_GAIT, gait)
	anim.set(P_RATE, rate)
	anim.set(P_FALL_MIX, fall_weight)
	if fall_weight > 0.0:
		anim.set(P_FALL_SEEK, fall_clip_t)
	anim.advance(delta)


## Stumble: drop through the fall clip, lie still, then rewind it as a push-up recovery
## timed to end exactly when the simulation lets the agent stand again.
func update_fall(agent: CharacterBody3D, delta: float) -> void:
	if agent.fallen:
		getup_time = -1.0
		fall_time += delta
		var down := minf(FALL_START + fall_time * FALL_RATE, FALL_DOWN)
		var rise := 0.0
		var total: float = agent.recovery_total
		if total > 0.0:
			var getup := minf(GETUP_MAX, GETUP_SHARE * total)
			rise = clampf(1.0 - float(agent.recovery_left) / getup, 0.0, 1.0)
		fall_clip_t = lerpf(down, 0.0, smoothstep(0.0, 1.0, rise))
		var target := 1.0 - smoothstep(0.82, 1.0, rise)
		fall_weight = minf(move_toward(fall_weight, target, FALL_BLEND_IN * delta), target)
		return
	fall_time = 0.0
	if fall_weight <= 0.0:
		getup_time = -1.0
		return
	if getup_time < 0.0:
		getup_time = 0.0
		getup_from = fall_clip_t
	getup_time += delta
	var k := clampf(getup_time / PUPPET_GETUP, 0.0, 1.0)
	fall_clip_t = lerpf(getup_from, 0.0, smoothstep(0.0, 1.0, k))
	fall_weight = 0.0 if k >= 1.0 else minf(fall_weight, 1.0 - smoothstep(0.82, 1.0, k))

