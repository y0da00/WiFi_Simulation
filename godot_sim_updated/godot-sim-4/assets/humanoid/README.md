# Humanoid agent body

`ual_mannequin.glb` is the free **Universal Animation Library (Standard)** by
[Quaternius](https://quaternius.com), packed from the glTF in
https://github.com/J-Ponzo/gltf-universal-animation-library into a single `.glb`.
License: **CC0 1.0** (public domain, see `LICENSE-CC0.txt`). No attribution is required.

- Mesh: one skinned mannequin, about 13.7k triangles, 2 materials (`M_Main` body, `M_Joints`).
  `rl/agent_humanoid.gd` gives every agent its own copies, so status tints never leak between agents.
- Size: 1.83 m in the file. Agents scale it to about 1.76 m (±5% per agent). It faces +Z, so the code turns it 180° to face Godot's -Z.
- 46 clips. The sim uses `Idle`, `Walk`, `Jog_Fwd`, `Sprint` and `Death01` (played forward to fall, then rewound to get back up).
  Also included for later: `Crouch_Fwd`/`Crouch_Idle` (crawling under smoke), `Push` (forcing doors), `Jump_*`, `Roll`, `Interact`, `PickUp_Table`, `Hit_*`, `Sitting_*`.

## Skeleton convention

The import settings (`ual_mannequin.glb.import`) retarget the rig to Godot's
**SkeletonProfileHumanoid**. Bones are renamed to `Hips`, `Spine`, `Chest`, `UpperChest`,
`Neck`, `Head`, `LeftUpperLeg`, `LeftLowerLeg`, `LeftFoot`, `LeftToes`, `LeftUpperArm`, … and the
skeleton node is the unique name `%GeneralSkeleton`. Rest poses are normalized, and position
tracks are normalized by hip height (`motion_scale`). So any clip retargeted to the same
profile plays on this body as is.

## Adding new mocap clips (Mixamo, FreeMoCap, WHAM/GVHMR, Blender exports)

1. Drop the `.fbx`/`.glb` into `assets/humanoid/clips/`. Export it **in place**, with no root motion.
   Clips "without skin" are fine.
2. In the Godot editor, select the file → Import dock → **Advanced…** → the `Skeleton3D` node →
   **Retarget › Bone Map**: create a new `BoneMap` with profile `SkeletonProfileHumanoid`.
   Mixamo (`mixamorig:*`) and most Blender/Rigify rigs auto-map. Check that every
   group is green, then click **Reimport**. Keep "Overwrite Axis", "Fix Silhouette" (off is ok) and
   "Normalize Position Tracks" on, so the clip matches this body.
3. Name looping clips with a `_Loop` or `-loop` suffix so Godot imports them as looping.
4. Load the clip's `AnimationLibrary` into the agent's `AnimationTree`:
   `anim.add_animation_library("mocap", load("res://assets/humanoid/clips/my_clip.res"))`
   (or save the imported animations as a library via the Advanced import dialog). Then add a node in
   `AgentHumanoid.animation_root()`, for example a `OneShot` for a door push, or a new blend point.
5. Run `godot --headless --path . --script res://rl/tests/humanoid_anim_test.gd` and make sure it ends with `RESULT OK`.

Locomotion clips are stretched to a 1 s cycle (`use_custom_timeline`) so the blend space keeps
them in step. If you add a new gait, measure its no-slip ground speed and its left-foot-forward
phase, then add it next to `WALK_MPS`/`JOG_MPS` in `rl/agent_humanoid.gd`.

