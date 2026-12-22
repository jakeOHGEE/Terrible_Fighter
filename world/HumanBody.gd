extends RefCounted
## Animation step 2: a humanoid body for the procedural rig.
##
## One continuous skinned mesh on a Skeleton3D, generated in code (no asset files). Each bone
## follows one of the rig's existing body parts (the capsules FighterRig already places with
## its IK, springs and joint limits), so nothing about how the fighter moves or how strikes
## land changes: this only replaces what you see. The capsules stay as invisible carriers
## (limb colliders and the ragdoll still read them).
##
## The shape: shoulders and biceps on the upper arm, forearms that taper to the wrist, thighs
## that taper to the knee, calves, a V-tapered torso and shorts. Vertices near a joint are
## shared between the two bones that meet there (linear blend skinning), so elbows, knees,
## shoulders, hips, waist and neck bend as one surface instead of showing separate capsules.
## The head and the gloves stay their own meshes (they flash / swell on their own).
##
## Every vertex also carries where it sits on its own part at rest (UV = x, z; UV2 = height, part), so
## the blood layer (SkinBlood.gd, blood_skin.gdshader) can paint on the skin and stay on it.

const RINGS: int = 14   # rings along each limb
const SEGS: int = 16    # vertices around each ring
const BLEND_U: float = 0.3  # how far along a limb (0..1) the joint blend reaches

## Body part -> the part at its near (proximal) end.
const PARENT: Dictionary = {
	"chest": "pelvis", "neck": "chest",
	"lead_upper": "chest", "rear_upper": "chest", "lead_fore": "lead_upper", "rear_fore": "rear_upper",
	"lead_thigh": "pelvis", "rear_thigh": "pelvis", "lead_shin": "lead_thigh", "rear_shin": "rear_thigh",
	"lead_foot": "lead_shin", "rear_foot": "rear_shin",
}
## Parts whose far (distal) end blends into a child.
const CHILD: Dictionary = {
	"pelvis": "chest", "lead_upper": "lead_fore", "rear_upper": "rear_fore",
	"lead_thigh": "lead_shin", "rear_thigh": "rear_shin", "lead_shin": "lead_foot", "rear_shin": "rear_foot",
}
## Which material each part uses: 0 skin (torso, arms), 1 shorts, 2 legs (shins, feet).
const SURFACE: Dictionary = {
	"pelvis": 1, "chest": 0, "neck": 0, "lead_upper": 0, "rear_upper": 0, "lead_fore": 0, "rear_fore": 0,
	"lead_thigh": 1, "rear_thigh": 1, "lead_shin": 2, "rear_shin": 2, "lead_foot": 2, "rear_foot": 2,
}
## Parts blood can run down (UV2.y; 0 = none). The same numbers as the shader's regions, plus one.
const BLOOD_REGION: Dictionary = {"neck": 2, "chest": 3}
## Muscle profile along each limb: [u, radius multiplier] keys (u 0 = near end, 1 = far end).
const PROFILE: Dictionary = {
	"lead_upper": [[0.0, 1.0], [0.15, 1.22], [0.55, 1.08], [0.9, 0.88], [1.0, 0.9]],
	"lead_fore": [[0.0, 1.0], [0.18, 1.2], [0.5, 1.02], [0.88, 0.74], [1.0, 0.8]],
	"lead_thigh": [[0.0, 1.05], [0.15, 1.12], [0.6, 0.98], [0.9, 0.8], [1.0, 0.85]],
	"lead_shin": [[0.0, 0.95], [0.28, 1.12], [0.6, 0.9], [0.9, 0.62], [1.0, 0.7]],
	"chest": [[0.0, 0.84], [0.2, 0.86], [0.6, 1.04], [0.82, 1.1], [1.0, 1.0]],
	"pelvis": [[0.0, 1.0], [0.5, 1.02], [1.0, 0.95]],
	"neck": [[0.0, 1.15], [0.5, 1.0], [1.0, 1.0]],
	"lead_foot": [[0.0, 1.0], [0.4, 1.05], [1.0, 0.85]],
}
## Cross-section: x / z radius multipliers (flatter shins/feet, wider chest at the shoulders).
const SECTION: Dictionary = {
	"lead_foot": Vector2(1.15, 0.75),
	"chest": Vector2(1.0, 1.0),
}

var skeleton: Skeleton3D
var mesh_instance: MeshInstance3D
var _bones: Dictionary = {}  # part -> bone index
var _joints: Dictionary = {} # child part -> helper bone index at the joint with its parent
var _root: Node3D            # the rig's body node (the skeleton's space)
var _parts: Dictionary       # part -> MeshInstance3D carrier


## Builds the skeleton and mesh from the parts' current placement (their rest pose).
## `root` is the fighter node itself (not the body node, which is hidden while ragdolled).
func build(root: Node3D, parts: Dictionary, mats: Array) -> void:
	_root = root
	_parts = parts
	skeleton = Skeleton3D.new()
	skeleton.name = "HumanSkeleton"
	root.add_child(skeleton)
	var rest: Dictionary = {}
	for part: String in SURFACE.keys():
		var idx: int = skeleton.add_bone(part)
		_bones[part] = idx
		var xf: Transform3D = _part_xform(part)
		rest[part] = xf
		skeleton.set_bone_rest(idx, xf)
	# Joint helper bones: one at each joint, turned halfway between the two parts. The skin around
	# a joint follows it, so a bent elbow / knee keeps its thickness instead of pinching thin (the
	# classic linear-blend-skinning collapse).
	for part: String in PARENT.keys():
		var jdx: int = skeleton.add_bone(part + "_joint")
		_joints[part] = jdx
		var jxf: Transform3D = _joint_xform(part, {})
		rest[part + "_joint"] = jxf
		skeleton.set_bone_rest(jdx, jxf)
	var skin: Skin = Skin.new()
	for part: String in SURFACE.keys():
		skin.add_bind(_bones[part], (rest[part] as Transform3D).affine_inverse())
	for part: String in PARENT.keys():
		skin.add_bind(_joints[part], (rest[part + "_joint"] as Transform3D).affine_inverse())

	var mesh: ArrayMesh = ArrayMesh.new()
	for surf: int in 3:
		var verts: PackedVector3Array = PackedVector3Array()
		var normals: PackedVector3Array = PackedVector3Array()
		var bones: PackedInt32Array = PackedInt32Array()
		var weights: PackedFloat32Array = PackedFloat32Array()
		var indices: PackedInt32Array = PackedInt32Array()
		var uv: PackedVector2Array = PackedVector2Array()
		var uv2: PackedVector2Array = PackedVector2Array()
		for part: String in SURFACE.keys():
			if int(SURFACE[part]) != surf:
				continue
			_add_limb(part, rest[part], verts, normals, bones, weights, indices, uv, uv2)
		var arrays: Array = []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = verts
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_TEX_UV] = uv
		arrays[Mesh.ARRAY_TEX_UV2] = uv2
		arrays[Mesh.ARRAY_BONES] = bones
		arrays[Mesh.ARRAY_WEIGHTS] = weights
		arrays[Mesh.ARRAY_INDEX] = indices
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(surf, mats[surf])
	mesh_instance = MeshInstance3D.new()
	mesh_instance.name = "HumanMesh"
	mesh_instance.mesh = mesh
	mesh_instance.skin = skin
	skeleton.add_child(mesh_instance)
	mesh_instance.skeleton = NodePath("..")
	for part: String in SURFACE.keys():
		(parts[part] as MeshInstance3D).visible = false
	sync({})


## Every frame: each bone takes its part's current transform - or, while the fighter is a
## ragdoll, the transform of that part's ragdoll piece (`override`: part -> Node3D).
func sync(override: Dictionary = {}) -> void:
	var inv: Transform3D = _root.global_transform.affine_inverse()
	for part: String in _bones.keys():
		var src: Node3D = override[part] if override.has(part) else _parts[part]
		var xf: Transform3D = inv * src.global_transform
		var idx: int = _bones[part]
		skeleton.set_bone_pose_position(idx, xf.origin)
		skeleton.set_bone_pose_rotation(idx, xf.basis.get_rotation_quaternion())
		skeleton.set_bone_pose_scale(idx, xf.basis.get_scale())
	for part: String in _joints.keys():
		var jxf: Transform3D = _joint_xform(part, override)
		var jdx: int = _joints[part]
		skeleton.set_bone_pose_position(jdx, jxf.origin)
		skeleton.set_bone_pose_rotation(jdx, jxf.basis.get_rotation_quaternion())
		skeleton.set_bone_pose_scale(jdx, Vector3.ONE)


## The helper bone between `part` and its parent: at the part's near end, turned halfway between
## the two parts (skeleton space). `override` as in sync().
func _joint_xform(part: String, override: Dictionary) -> Transform3D:
	var inv: Transform3D = _root.global_transform.affine_inverse()
	var c_src: Node3D = override[part] if override.has(part) else _parts[part]
	var par: String = PARENT[part]
	var p_src: Node3D = override[par] if override.has(par) else _parts[par]
	var cx: Transform3D = inv * c_src.global_transform
	var px: Transform3D = inv * p_src.global_transform
	var h: float = ((_parts[part] as MeshInstance3D).mesh as CapsuleMesh).height
	var cm: CapsuleMesh = (_parts[part] as MeshInstance3D).mesh
	var near_end: Vector3 = cx.origin - cx.basis.y * (h * 0.5 - cm.radius)
	var qc: Quaternion = cx.basis.orthonormalized().get_rotation_quaternion()
	var qp: Quaternion = px.basis.orthonormalized().get_rotation_quaternion()
	if qp.dot(qc) < 0.0:
		qp = -qp
	return Transform3D(Basis(qp.slerp(qc, 0.5)), near_end)


func set_visible(v: bool) -> void:
	if mesh_instance != null:
		mesh_instance.visible = v


func _part_xform(part: String) -> Transform3D:
	return _root.global_transform.affine_inverse() * (_parts[part] as Node3D).global_transform


## One limb: a tube along the capsule's local Y with rounded ends, shaped by PROFILE,
## written in skeleton space at the rest pose.
func _add_limb(part: String, rest: Transform3D, verts: PackedVector3Array, normals: PackedVector3Array,
		bones: PackedInt32Array, weights: PackedFloat32Array, indices: PackedInt32Array,
		uv: PackedVector2Array, uv2: PackedVector2Array) -> void:
	var cm: CapsuleMesh = (_parts[part] as MeshInstance3D).mesh
	var r: float = cm.radius
	var h: float = cm.height
	var key: String = part.replace("rear_", "lead_")
	var prof: Array = PROFILE.get(key, [[0.0, 1.0], [1.0, 1.0]])
	var sec: Vector2 = SECTION.get(key, Vector2.ONE)
	var base: int = verts.size()
	var self_b: int = _bones[part]
	# Near ends blend into the joint helper bones (see build), not straight into the neighbour.
	var par_b: int = _joints[part] if _joints.has(part) else -1
	var child_b: int = _joints[CHILD[part]] if CHILD.has(part) and _joints.has(CHILD[part]) else -1
	# Rings run from tip to tip of the capsule (end rings close to points).
	for ri: int in RINGS + 1:
		var u: float = float(ri) / float(RINGS)
		var y: float = -h * 0.5 + h * u
		# Capsule end rounding: inside the end caps the radius follows the hemisphere.
		var core: float = clampf(y, -h * 0.5 + r, h * 0.5 - r)
		var dy: float = y - core
		var cap: float = sqrt(maxf(0.0, r * r - dy * dy))
		var rad: float = maxf(cap * _sample(prof, u), 0.002)
		# Joint blending: near ends share the vertex with the neighbouring part.
		var w_par: float = 0.0
		var w_child: float = 0.0
		if par_b >= 0 and u < BLEND_U:
			w_par = 1.0 * _smooth(1.0 - u / BLEND_U)
		if child_b >= 0 and u > 1.0 - BLEND_U:
			w_child = 1.0 * _smooth((u - (1.0 - BLEND_U)) / BLEND_U)
		var w_self: float = 1.0 - w_par - w_child
		for si: int in SEGS:
			var a: float = TAU * float(si) / float(SEGS)
			var dir: Vector3 = Vector3(cos(a) * sec.x, 0.0, sin(a) * sec.y)
			var p_local: Vector3 = Vector3(dir.x * rad, y, dir.z * rad)
			# Normal: radial, tilted toward the axis in the rounded ends.
			var n_local: Vector3 = Vector3(cos(a) / sec.x, 0.0, sin(a) / sec.y).normalized() * (cap / r) \
				+ Vector3(0, dy / r, 0)
			verts.append(rest * p_local)
			uv.append(Vector2(p_local.x, p_local.z))
			uv2.append(Vector2(y, float(BLOOD_REGION.get(part, 0))))
			normals.append((rest.basis * n_local).normalized())
			bones.append_array(PackedInt32Array([self_b, maxi(par_b, 0), maxi(child_b, 0), 0]))
			weights.append_array(PackedFloat32Array([w_self, w_par, w_child, 0.0]))
	for ri: int in RINGS:
		for si: int in SEGS:
			var a0: int = base + ri * SEGS + si
			var a1: int = base + ri * SEGS + (si + 1) % SEGS
			var b0: int = a0 + SEGS
			var b1: int = a1 + SEGS
			indices.append_array(PackedInt32Array([a0, a1, b0, a1, b1, b0]))


static func _sample(keys: Array, u: float) -> float:
	for i: int in range(1, keys.size()):
		var k0: Array = keys[i - 1]
		var k1: Array = keys[i]
		if u <= float(k1[0]):
			var t: float = (u - float(k0[0])) / maxf(0.0001, float(k1[0]) - float(k0[0]))
			return lerpf(float(k0[1]), float(k1[1]), _smooth(t))
	return float((keys[keys.size() - 1] as Array)[1])


static func _smooth(t: float) -> float:
	t = clampf(t, 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)
