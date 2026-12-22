extends RefCounted
## Animation step 2: a humanoid body for the procedural rig.
##
## One skinned mesh on a Skeleton3D plus a head. Each bone follows one of the rig's existing body parts
## (the capsules FighterRig already places with its IK, springs and joint limits), so nothing about how
## the fighter moves or how strikes land changes: this only replaces what you see. The capsules stay as
## invisible carriers (limb colliders and the ragdoll still read them).
##
## What he looks like is in FighterMesh.gd (temporary art, made in code). It is drawn in one fixed rest
## pose, so the skin is the same whatever he was doing when it was put on him. Vertices near a joint hang
## on a helper bone between the two parts that meet there, so elbows, knees, shoulders, hips, waist and
## neck bend as one surface. The gloves stay their own meshes.
##
## Every vertex of the trunk also carries where it sits on its own part at rest (UV = x, z; UV2 = height,
## part), so the blood layer (SkinBlood.gd, blood_skin.gdshader) can paint on the skin and stay on it. The
## head is a mesh of its own in the head part's space, which is where the cuts and its blood are placed.

const FighterMesh := preload("res://world/FighterMesh.gd")

## Body part -> the part at its near (proximal) end.
const PARENT: Dictionary = {
	"chest": "pelvis", "neck": "chest",
	"lead_upper": "chest", "rear_upper": "chest", "lead_fore": "lead_upper", "rear_fore": "rear_upper",
	"lead_thigh": "pelvis", "rear_thigh": "pelvis", "lead_shin": "lead_thigh", "rear_shin": "rear_thigh",
	"lead_foot": "lead_shin", "rear_foot": "rear_shin",
}
## The parts this body draws (the rig hides their capsules) and the material each one wears:
## 0 skin (torso, arms), 1 shorts, 2 legs (below the shorts), 3 head.
const SURFACE: Dictionary = {
	"pelvis": 1, "chest": 0, "neck": 0, "lead_upper": 0, "rear_upper": 0, "lead_fore": 0, "rear_fore": 0,
	"lead_thigh": 1, "rear_thigh": 1, "lead_shin": 2, "rear_shin": 2, "lead_foot": 2, "rear_foot": 2, "head": 3,
}
## Outline of the parts blood runs down: [u, radius multiplier] keys (u 0 = lower end, 1 = upper end).
## SkinBlood.gd moves the trickles over this simple shape; the skin shows them at the same angle and height.
const PROFILE: Dictionary = {
	"chest": [[0.0, 0.84], [0.2, 0.86], [0.6, 1.04], [0.82, 1.1], [1.0, 1.0]],
	"neck": [[0.0, 1.15], [0.5, 1.0], [1.0, 1.0]],
}

var skeleton: Skeleton3D
var mesh_instance: MeshInstance3D
var head_instance: MeshInstance3D
var _bones: Dictionary = {}  # part -> bone index
var _joints: Dictionary = {} # child part -> helper bone index at the joint with its parent
var _near: Dictionary = {}   # child part -> how far down its own Y axis that joint is (its own units)
var _rest_scale: Dictionary = {}
var _root: Node3D            # the rig's body node (the skeleton's space)
var _parts: Dictionary       # part -> MeshInstance3D carrier


## Builds the skeleton and puts the skin on it.
## `root` is the fighter node itself (not the body node, which is hidden while ragdolled).
func build(root: Node3D, parts: Dictionary, mats: Array) -> void:
	_root = root
	_parts = parts
	skeleton = Skeleton3D.new()
	skeleton.name = "HumanSkeleton"
	root.add_child(skeleton)
	var rest: Dictionary = FighterMesh.rest_pose()
	var skin: Skin = Skin.new()
	for part: String in SURFACE:
		var xf: Transform3D = rest[part]
		_bones[part] = skeleton.add_bone(part)
		_rest_scale[part] = xf.basis.get_scale()
		skeleton.set_bone_rest(_bones[part], xf)
		skin.add_bind(_bones[part], xf.affine_inverse())
	# Joint helper bones: one at each joint, turned halfway between the two parts. The skin around
	# a joint follows it, so a bent elbow / knee keeps its thickness instead of pinching thin (the
	# classic linear-blend-skinning collapse).
	for part: String in PARENT:
		var cm: CapsuleMesh = (parts[part] as MeshInstance3D).mesh
		var stretch: float = (_rest_scale[part] as Vector3).y
		# Limbs: exactly the joint (FighterRig._seg_framed draws a part of length L at L / height + 0.15).
		_near[part] = cm.height * 0.5 - cm.radius if part in ["chest", "neck"] else (stretch - 0.15) * cm.height * 0.5 / stretch
		_joints[part] = skeleton.add_bone(part + "_joint")
		var jxf: Transform3D = _joint(rest[part], rest[PARENT[part]], part)
		skeleton.set_bone_rest(_joints[part], jxf)
		skin.add_bind(_joints[part], jxf.affine_inverse())

	var look: int = int(root.get("index")) if root.get("index") != null else 0
	var plain: StandardMaterial3D = StandardMaterial3D.new() # trim, hair, eyes: coloured in the mesh
	plain.vertex_color_use_as_albedo = true
	plain.vertex_color_is_srgb = true
	plain.roughness = 0.8
	mesh_instance = MeshInstance3D.new()
	mesh_instance.name = "HumanMesh"
	mesh_instance.mesh = FighterMesh.body(look, rest, _bones, _joints)
	mesh_instance.skin = skin
	skeleton.add_child(mesh_instance)
	mesh_instance.skeleton = NodePath("..")
	# The meshes are shared, so each fighter wears his own materials (damage colours, blood) on the instance.
	for surf: int in FighterMesh.SURFACES:
		mesh_instance.set_surface_override_material(surf, mats[surf] if surf < mats.size() else plain)
	head_instance = MeshInstance3D.new()
	head_instance.name = "HumanHead"
	head_instance.mesh = FighterMesh.head(look)
	head_instance.set_surface_override_material(0, (parts["head"] as MeshInstance3D).material_override)
	head_instance.set_surface_override_material(1, plain)
	skeleton.add_child(head_instance)
	for part: String in SURFACE:
		(parts[part] as MeshInstance3D).visible = false
	sync({})


## Every frame: each bone takes its part's current transform - or, while the fighter is a
## ragdoll, the transform of that part's ragdoll piece (`override`: part -> Node3D).
func sync(override: Dictionary = {}) -> void:
	var inv: Transform3D = _root.global_transform.affine_inverse()
	var now: Dictionary = {}
	for part: String in _bones:
		var src: Node3D = override[part] if override.has(part) else _parts[part]
		var xf: Transform3D = inv * src.global_transform
		now[part] = xf
		_place(_bones[part], xf)
	head_instance.transform = now["head"]
	for part: String in _joints:
		_place(_joints[part], _joint(now[part], now[PARENT[part]], part))


func _place(bone: int, xf: Transform3D) -> void:
	skeleton.set_bone_pose_position(bone, xf.origin)
	skeleton.set_bone_pose_rotation(bone, xf.basis.get_rotation_quaternion())
	skeleton.set_bone_pose_scale(bone, xf.basis.get_scale())


## The helper bone between `part` (at `child`) and its parent: at the part's near end, turned halfway
## between the two, and as much bigger or smaller than at rest as the part is (weight classes).
func _joint(child: Transform3D, parent: Transform3D, part: String) -> Transform3D:
	var qc: Quaternion = child.basis.get_rotation_quaternion()
	var qp: Quaternion = parent.basis.get_rotation_quaternion()
	if qp.dot(qc) < 0.0:
		qp = -qp
	return Transform3D(Basis(qp.slerp(qc, 0.5)) * Basis.from_scale(child.basis.get_scale() / (_rest_scale[part] as Vector3)),
		child.origin - child.basis.y * float(_near[part]))


func set_visible(v: bool) -> void:
	if mesh_instance != null:
		mesh_instance.visible = v
		head_instance.visible = v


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
