extends SceneTree
## Joint skin check (handoff 4, phase 1): through a CPU-vs-CPU fight at 144 fps,
##  - no limb twists about its own axis against its parent (the cause of joints that seemed to
##    grow and shrink: the skin between two twisted bones wrings thin), and never flips;
##  - the skin around elbows and knees keeps at least MIN_THICKNESS of its shape when they bend.
## Run: godot --headless --fixed-fps 144 --path . -s res://test/check_joint_skin.gd
const DummyAI := preload("res://sim/DummyAI.gd")
const HB := preload("res://world/HumanBody.gd")
const MAX_TWIST_DEG: float = 5.0
const MIN_THICKNESS: float = 0.4 # worst single moment (typically 80-95%; 3-14% before phase 1)
const MAX_WAIST_TWIST_DEG: float = 40.0 # the waist does twist: hips and shoulders turn by different amounts
const SECONDS: int = 20

const REST := {"lead_upper": Vector3.DOWN, "rear_upper": Vector3.DOWN, "lead_thigh": Vector3.DOWN, "rear_thigh": Vector3.DOWN,
	"lead_fore": Vector3.UP, "rear_fore": Vector3.UP, "lead_shin": Vector3.UP, "rear_shin": Vector3.UP,
	"lead_foot": Vector3(0, 0, 1), "rear_foot": Vector3(0, 0, 1), "chest": Vector3.UP, "neck": Vector3.UP}
func rest_basis(d: Vector3) -> Basis:
	if d.is_equal_approx(Vector3.UP): return Basis.IDENTITY
	if d.is_equal_approx(Vector3.DOWN): return Basis(Vector3.RIGHT, PI)
	return Basis(Quaternion(Vector3.UP, d))
## Twist of the child about its own long axis, relative to "parent frame + no-twist swing" (swing-twist split).
func twist_of(part: String, parent: Basis, child: Basis) -> float:
	var rel: Basis = parent.orthonormalized().inverse() * child.orthonormalized()
	var q: Quaternion = (rest_basis(REST[part]).inverse() * rel).get_rotation_quaternion()
	# q takes the rest frame to the child frame; split off its rotation about the child's own Y.
	var axis: Vector3 = (Basis(q) * Vector3.UP).normalized()
	var swing: Quaternion = Quaternion(Vector3.UP, axis) if Vector3.UP.dot(axis) > -0.9999 else Quaternion(Vector3.RIGHT, PI)
	var tw: Quaternion = swing.inverse() * q
	return rad_to_deg(wrapf(2.0 * atan2(tw.y, tw.w), -PI, PI))

func _init() -> void:
	var scene: Node = (load("res://world/DebugArena.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	for i in 3: await process_frame
	scene.ai_mode = DummyAI.MODE_SPAR
	var ai1 = DummyAI.new(9); ai1.level = 3
	for i in 30: await process_frame
	var rig = scene._rigs[1]
	var hb = rig._human
	var sk: Skeleton3D = hb.skeleton
	var mesh: ArrayMesh = hb.mesh_instance.mesh
	var skin: Skin = hb.mesh_instance.skin
	var binds := {}
	for b in skin.get_bind_count(): binds[skin.get_bind_bone(b)] = skin.get_bind_pose(b)
	var joints := {"lead elbow": ["lead_upper", "lead_fore"], "lead knee": ["lead_thigh", "lead_shin"],
		"rear elbow": ["rear_upper", "rear_fore"], "rear knee": ["rear_thigh", "rear_shin"]}
	var verts := []
	for s in mesh.get_surface_count():
		var a: Array = mesh.surface_get_arrays(s)
		var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]; var bo: PackedInt32Array = a[Mesh.ARRAY_BONES]; var we: PackedFloat32Array = a[Mesh.ARRAY_WEIGHTS]
		for i in v.size(): verts.append([v[i], [bo[i*4], bo[i*4+1], bo[i*4+2]], [we[i*4], we[i*4+1], we[i*4+2]]])
	var rest_j := {}
	var near := {}
	for j in joints:
		var child: String = joints[j][1]
		var r: Transform3D = sk.get_bone_rest(sk.find_bone(child))
		var cm: CapsuleMesh = (rig._parts[child] as MeshInstance3D).mesh
		rest_j[j] = r.origin - r.basis.y * (cm.height * 0.5 - cm.radius)
		near[j] = []
		for k in verts.size():
			var d: float = (verts[k][0] - rest_j[j]).length()
			if d < 0.07 and d > 0.02: near[j].append(k)
	var worst_twist := 0.0
	var worst_twist_part := ""
	var worst_waist := 0.0
	var thick := {}
	var last := -1; var frames := 0
	while frames < 144 * SECONDS:
		await process_frame
		frames += 1
		if scene.sim.state.frame != last:
			last = scene.sim.state.frame
			scene.p1_override = ai1.think(scene.sim.state, 0, DummyAI.MODE_SPAR)
		if rig.is_ragdolled(): continue
		for part in HB.PARENT.keys():
			if part == "neck": continue # the head really turns on the neck
			var t: float = absf(twist_of(part, (rig._parts[HB.PARENT[part]] as Node3D).global_transform.basis,
				(rig._parts[part] as Node3D).global_transform.basis))
			if part == "chest":
				worst_waist = maxf(worst_waist, t)
				continue
			if t > worst_twist:
				worst_twist = t
				worst_twist_part = part
		if frames % 3 != 0: continue
		for j in joints:
			var child: String = joints[j][1]
			var cp: Transform3D = sk.get_bone_global_pose(sk.find_bone(child))
			var cm: CapsuleMesh = (rig._parts[child] as MeshInstance3D).mesh
			var jp: Vector3 = cp.origin - cp.basis.y * (cm.height * 0.5 - cm.radius)
			for k in near[j]:
				var vv: Array = verts[k]
				var p := Vector3.ZERO
				for n in 3:
					var w: float = vv[2][n]
					if w <= 0.0: continue
					var bi: int = vv[1][n]
					p += (sk.get_bone_global_pose(bi) * binds[bi] * vv[0]) * w
				var ratio: float = (p - jp).length() / (vv[0] - rest_j[j]).length()
				thick[j] = minf(float(thick.get(j, 9.0)), ratio)
	var fails := 0
	var ok: bool = worst_twist <= MAX_TWIST_DEG
	fails += 0 if ok else 1
	print("  %s  limbs don't twist against their parents (worst %.1f deg%s)" % ["PASS" if ok else "FAIL", worst_twist, (", " + worst_twist_part) if worst_twist_part != "" else ""])
	ok = worst_waist <= MAX_WAIST_TWIST_DEG
	fails += 0 if ok else 1
	print("  %s  waist twist (hips vs shoulders) stays natural (worst %.0f deg, max %.0f)" % ["PASS" if ok else "FAIL", worst_waist, MAX_WAIST_TWIST_DEG])
	for j in joints:
		var tk: float = thick.get(j, 1.0)
		ok = tk >= MIN_THICKNESS
		fails += 0 if ok else 1
		print("  %s  %s keeps its shape when bent (worst %.0f%%)" % ["PASS" if ok else "FAIL", j, tk * 100.0])
	print("%d / 6 joint skin checks passed" % (6 - fails))
	quit()
