extends SceneTree
## Humanoid body check (animation step 2): the skinned body is built, every bone sits exactly on
## the body part it follows (standing and as a ragdoll), and the old capsules are hidden.
## Run: godot --headless --fixed-fps 60 --path . -s res://test/check_body.gd
const FI := preload("res://sim/FightInput.gd")
const HumanBody := preload("res://world/HumanBody.gd")


func _bone_error(rig: Node3D, rag: bool) -> float:
	var hb = rig._human
	# (process_frame fires before the rig's own _process, so bring the bones up to date first.)
	hb.sync(rig._rag_mesh if rag else {})
	var worst: float = 0.0
	for part: String in HumanBody.SURFACE.keys():
		var idx: int = hb.skeleton.find_bone(part)
		var bone: Transform3D = hb.skeleton.global_transform * hb.skeleton.get_bone_global_pose(idx)
		var src: Node3D = rig._rag_mesh[part] if rag else rig._parts[part]
		worst = maxf(worst, bone.origin.distance_to(src.global_transform.origin))
	return worst


func _init() -> void:
	var scene: Node = (load("res://world/DebugArena.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	for i in 3:
		await process_frame
	scene.ai_mode = 0
	scene._restart()
	for i in 20:
		await process_frame
	var fails: int = 0
	var rig: Node3D = scene._rigs[1]
	if rig._human == null:
		print("  FAIL  the humanoid body wasn't built")
		quit(1)
		return
	var hidden: bool = true
	for part: String in HumanBody.SURFACE.keys():
		if (rig._parts[part] as MeshInstance3D).visible:
			hidden = false
	print("  %s  old capsules hidden" % ("PASS" if hidden else "FAIL"))
	fails += 0 if hidden else 1
	var e1: float = _bone_error(rig, false)
	print("  %s  bones on their parts standing (worst %.4f m)" % ["PASS" if e1 < 0.001 else "FAIL", e1])
	fails += 0 if e1 < 0.001 else 1
	# Knock him down: the skin should follow the ragdoll.
	var sim = scene.sim
	sim.fighter(0).pos_y = 420
	sim.fighter(1).pos_y = -420
	scene._snap_fighters()
	for i in 10:
		await process_frame
	sim.fighter(1).hp_head = 10
	scene.p1_override = FI.REAR
	var f0: int = sim.state.frame
	while sim.state.frame - f0 < 2:
		await process_frame
	scene.p1_override = 0
	while sim.state.frame - f0 < 60:
		await process_frame
	if not rig.is_ragdolled():
		print("  FAIL  setup: should be ragdolled")
		fails += 1
	else:
		var e2: float = _bone_error(rig, true)
		print("  %s  bones on the ragdoll while down (worst %.4f m)" % ["PASS" if e2 < 0.001 else "FAIL", e2])
		fails += 0 if e2 < 0.001 else 1
		print("  %s  skin visible while down" % ("PASS" if rig._human.mesh_instance.is_visible_in_tree() else "FAIL"))
		fails += 0 if rig._human.mesh_instance.is_visible_in_tree() else 1
	print("%d failures in body checks" % fails if fails > 0 else "4 / 4 body checks passed")
	quit()
