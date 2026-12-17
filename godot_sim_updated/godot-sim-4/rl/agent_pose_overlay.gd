extends SkeletonModifier3D

## Procedural posture layered on top of the AnimationTree pose. Works in skeleton
## space (the mannequin faces +Z there), so it is independent of bone roll axes and
## applies unchanged to any clip retargeted to SkeletonProfileHumanoid.

const SPINE = [&"Spine", &"Chest", &"UpperChest"]
const BREATH_RATE = 7.5
const BREATH_PITCH = 0.04

var hunch := 0.0
var brace := 0.0
var breath := 0.0
var clock := 0.0
var spine := PackedInt32Array()
var neck := -1
var head := -1


func _skeleton_changed(_old: Skeleton3D, new: Skeleton3D) -> void:
	spine = PackedInt32Array()
	neck = -1
	head = -1
	if new == null:
		return
	for bone in SPINE:
		var i := new.find_bone(bone)
		if i >= 0:
			spine.append(i)
	neck = new.find_bone(&"Neck")
	head = new.find_bone(&"Head")


func _process_modification_with_delta(delta: float) -> void:
	clock += delta
	var sk := get_skeleton()
	if sk == null:
		return
	if spine.is_empty() and head < 0:
		_skeleton_changed(null, sk)
	var pitch := hunch + brace * 0.5 + breath * BREATH_PITCH * sin(clock * BREATH_RATE)
	if absf(pitch) < 0.002:
		return
	var per := pitch / maxf(spine.size(), 1)
	for bone in spine:
		bend(sk, bone, per)
	bend(sk, neck, -pitch * 0.35)
	bend(sk, head, -pitch * 0.15 + hunch * 0.3)


func bend(sk: Skeleton3D, bone: int, angle: float) -> void:
	if bone < 0 or absf(angle) < 0.0001:
		return
	var pose := sk.get_bone_global_pose(bone)
	pose.basis = Basis(Vector3.RIGHT, angle) * pose.basis
	sk.set_bone_global_pose(bone, pose)

