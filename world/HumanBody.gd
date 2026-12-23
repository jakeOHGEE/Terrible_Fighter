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

const SHOULDER_BONES: int = 5     # helper bones per shoulder: 3 round the bend, 2 down the upper arm
const JOINT_OUT: float = 0.004    # m, how far the point of a bent elbow / knee moves out (twice this when folded)
const CROOK: Dictionary = {"fore": 0.052, "shin": 0.073} # m, from the joint to the skin inside the elbow / behind the knee
const CROOK_SOFT: Dictionary = {"fore": 0.003, "shin": 0.026} # m, flesh that fills in there from the first bend (twice this when folded)
const CROOK_MAX: Dictionary = {"fore": 0.040, "shin": 0.060}    # m, furthest that skin moves out when the joint folds
const CREASE: float = 0.09        # m, hip joint to the cloth in front of it: how far the fold of the hip fills out goes by this...
const CREASE_SOFT: float = 0.006  # ...and this, per unit of bend (1.4 = thigh level)
const CREASE_MAX: float = 0.06
const JOINT_FULLER: float = 0.08  # ...and how much thicker it gets when folded

var skeleton: Skeleton3D
var mesh_instance: MeshInstance3D
var head_instance: MeshInstance3D
var _bones: Dictionary = {}  # part -> bone index
var _joints: Dictionary = {} # child part -> helper bone index at the joint with its parent
var _turns: Dictionary = {}  # upper arm -> its shoulder helper bones, chest to arm
var _crooks: Dictionary = {} # forearm / shin -> helper bone for the inside of the elbow / back of the knee
var _creases: Dictionary = {} # thigh -> helper bone for the fold between it and the belly
var _near: Dictionary = {}   # child part -> how far down its own Y axis that joint is (its own units)
var _shoulder_home: Dictionary = {} # upper arm -> its joint at rest, in chest space
var _rest_turn: Dictionary = {}  # part -> how it is turned at rest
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
		_rest_turn[part] = xf.basis.get_rotation_quaternion()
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
		if part.ends_with("_upper"):
			var row: Array = []
			for i: int in SHOULDER_BONES:
				var at: Transform3D = Transform3D(Basis.IDENTITY, (rest[part] as Transform3D).origin - (rest[part] as Transform3D).basis.y * float(_near[part]))
				row.append(skeleton.add_bone("%s_turn%d" % [part, i]))
				skeleton.set_bone_rest(row[i], at)
				skin.add_bind(row[i], at.affine_inverse())
				_shoulder_home[part] = (rest["chest"] as Transform3D).affine_inverse() * at.origin
			_turns[part] = row
			continue
		_joints[part] = skeleton.add_bone(part + "_joint")
		var jxf: Transform3D = _joint(rest[part], rest[PARENT[part]], part)
		skeleton.set_bone_rest(_joints[part], jxf)
		skin.add_bind(_joints[part], jxf.affine_inverse())
		if part.ends_with("_fore") or part.ends_with("_shin"):
			_crooks[part] = skeleton.add_bone(part + "_crook")
			skeleton.set_bone_rest(_crooks[part], jxf)
			skin.add_bind(_crooks[part], jxf.affine_inverse())
		elif part.ends_with("_thigh"):
			_creases[part] = skeleton.add_bone(part + "_crease")
			skeleton.set_bone_rest(_creases[part], jxf)
			skin.add_bind(_creases[part], jxf.affine_inverse())

	var look: int = int(root.get("index")) if root.get("index") != null else 0
	var plain: StandardMaterial3D = StandardMaterial3D.new() # trim, hair, eyes: coloured in the mesh
	plain.vertex_color_use_as_albedo = true
	plain.vertex_color_is_srgb = true
	plain.roughness = 0.8
	var helpers: Dictionary = _joints.duplicate()
	for part: String in _turns:
		helpers[part.trim_suffix("_upper") + "_turn"] = _turns[part]
	for part: String in _crooks:
		helpers[part + "_crook"] = _crooks[part]
	for part: String in _creases:
		helpers[part + "_crease"] = _creases[part]
	mesh_instance = MeshInstance3D.new()
	mesh_instance.name = "HumanMesh"
	mesh_instance.mesh = FighterMesh.body(look, rest, _bones, helpers)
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
	for part: String in _crooks:
		_place(_crooks[part], _joint(now[part], now[PARENT[part]], part, true))
	for part: String in _creases:
		_place(_creases[part], _crease(now[part], now["pelvis"], part))
	for part: String in _turns:
		_shoulder(part, now[part], now["chest"])


## A shoulder: the skin leaves the chest sideways and bends round to wherever the arm points, without wringing
## (first three bones); the twist that leaves against the arm itself is spread down the upper arm (last two).
func _shoulder(part: String, arm: Transform3D, chest: Transform3D) -> void:
	var out: Vector3 = Vector3.LEFT if part.begins_with("lead") else Vector3.RIGHT
	var qp: Quaternion = chest.basis.get_rotation_quaternion()
	var qa: Quaternion = qp.inverse() * arm.basis.get_rotation_quaternion() * (_rest_turn[part] as Quaternion).inverse() # the arm's turn from rest
	var hung: Vector3 = (_rest_turn[part] as Quaternion) * Vector3.UP # down the arm at rest
	var to: Vector3 = (qa * hung).normalized()
	var bend: Quaternion = Quaternion(out, to) if out.dot(to) > -0.999 else Quaternion(Vector3.UP, PI)
	var down: Quaternion = Quaternion(out, hung)
	var at: Vector3 = arm.origin - arm.basis.y * float(_near[part])
	var home: Vector3 = chest * (_shoulder_home[part] as Vector3) # where the chest would hold the joint
	var size: Basis = Basis.from_scale(arm.basis.get_scale() / (_rest_scale[part] as Vector3))
	var full: Quaternion = bend * down.inverse()
	if full.dot(qa) < 0.0:
		full = -full
	var row: Array = _turns[part]
	for i: int in 3:
		var u: float = float(i + 1) / 3.0
		var q: Quaternion = Quaternion.IDENTITY.slerp(bend, u) * Quaternion.IDENTITY.slerp(down, u).inverse()
		_place(row[i], Transform3D(Basis(qp * q) * size, home.lerp(at, u)))
	for i: int in 2:
		_place(row[3 + i], Transform3D(Basis(qp * full.slerp(qa, float(i + 1) / 3.0)) * size, at))


func _place(bone: int, xf: Transform3D) -> void:
	skeleton.set_bone_pose_position(bone, xf.origin)
	skeleton.set_bone_pose_rotation(bone, xf.basis.get_rotation_quaternion())
	skeleton.set_bone_pose_scale(bone, xf.basis.get_scale())


## The helper bone between `part` (at `child`) and its parent: at the part's near end, turned halfway
## between the two, and as much bigger or smaller than at rest as the part is (weight classes).
func _joint(child: Transform3D, parent: Transform3D, part: String, crook: bool = false) -> Transform3D:
	# Both as turns away from rest: halving the parts' own frames instead adds a false twist when a limb swings sideways.
	var qc: Quaternion = child.basis.get_rotation_quaternion() * (_rest_turn[part] as Quaternion).inverse()
	var qp: Quaternion = parent.basis.get_rotation_quaternion() * (_rest_turn[PARENT[part]] as Quaternion).inverse()
	if qp.dot(qc) < 0.0:
		qp = -qp
	var size: Vector3 = child.basis.get_scale() / (_rest_scale[part] as Vector3)
	var at: Vector3 = child.origin - child.basis.y * float(_near[part])
	if part.ends_with("_fore") or part.ends_with("_shin"): # a bent elbow / knee fills out and its point stands proud, as bone does
		var out: Vector3 = parent.basis.y.normalized() - child.basis.y.normalized() # length 0 straight .. 2 folded
		at += out * JOINT_OUT * size.x
		size *= 1.0 + JOINT_FULLER * out.length_squared() * 0.25
		if crook: # out to where the insides of the two limbs meet
			var limb: String = part.get_slice("_", 1)
			var open: float = sqrt(maxf(0.0, 1.0 - out.length_squared() * 0.25))
			at -= out.normalized() * minf(float(CROOK_MAX[limb]), float(CROOK[limb]) * (1.0 / maxf(open, 0.1) - 1.0) + float(CROOK_SOFT[limb]) * out.length()) * size.x
	return Transform3D(Basis(qp.slerp(qc, 0.5)) * Basis.from_scale(size), at)


## The fold of the hip. Turned halfway like the joint there, and moved out between belly and thigh as the leg comes up:
## halfway alone cuts the corner, and you saw through the notch between the waistband and the top of the thigh.
func _crease(thigh: Transform3D, pelvis: Transform3D, part: String) -> Transform3D:
	var xf: Transform3D = _joint(thigh, pelvis, part)
	var out: Vector3 = pelvis.basis.y.normalized() + thigh.basis.y.normalized() # (a thigh's Y runs down it) 0 hanging .. 1.4 level
	var ahead: Vector3 = -pelvis.basis.z.normalized()
	var side: Vector3 = pelvis.basis.x.normalized() * (-1.0 if part.begins_with("lead") else 1.0)
	var flat: Vector3 = out - pelvis.basis.y.normalized() * out.dot(pelvis.basis.y.normalized())
	if flat.length() > 0.001: # not when the leg goes back or across: there is no fold on this side then
		out *= smoothstep(-0.2, 0.5, maxf(flat.normalized().dot(ahead), flat.normalized().dot(side)))
	out *= 1.0 - 0.6 * smoothstep(1.55, 1.95, out.length()) # knee to his chest (on the canvas): they touch, nothing to fill
	var open: float = sqrt(maxf(0.0, 1.0 - out.length_squared() * 0.25)) # out to the corner where belly and thigh meet, no further
	xf.origin += out.normalized() * minf(CREASE_MAX, CREASE * (1.0 / maxf(open, 0.1) - 1.0) + CREASE_SOFT * out.length()) \
		* thigh.basis.get_scale().x / (_rest_scale[part] as Vector3).x
	return xf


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
