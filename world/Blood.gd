extends Node3D
## Blood (priority 12, presentation only: reads sim events, never feeds back).
##
## Cuts build up from clean head damage over the fight - never at random. Once a fighter's cut
## passes CUT_START it shows on the brow, a streak runs down the face as it gets worse, and
## drops fall from the chin onto the canvas, more often the worse the cut. Hard clean head
## shots on a cut fighter spray a few extra drops. Splats on the canvas stay for the fight,
## capped (oldest reused) so the exe never slows down. Cleared on restart.
##
## The face mark is a few small meshes on the head; drops and splats share one mesh and one
## material each.

const CUT_START: float = 350.0     # clean head damage taken before a cut opens
const CUT_FULL: float = 1800.0     # ...and before it's at its worst
const DRIP_SLOW_S: float = 3.0     # seconds between drops when the cut just opened
const DRIP_FAST_S: float = 0.55    # ...and at its worst
const MAX_SPLATS: int = 70
const MAX_DROPS: int = 16
const GRAVITY: float = 9.8
const CANVAS_Y: float = 0.004

var rigs: Array = []
var _cut_dmg: Array[float] = [0.0, 0.0]
var _drip_t: Array[float] = [0.0, 0.0]
var _drops: Array = []               # [MeshInstance3D, velocity]
var _splats: Array[MeshInstance3D] = []
var _next_splat: int = 0
var _face: Array = [null, null]      # [cut mark, streak] per fighter
var _drop_mesh: SphereMesh
var _splat_mesh: CylinderMesh
var _mat: StandardMaterial3D
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


func _ready() -> void:
	_rng.seed = 99
	_mat = StandardMaterial3D.new()
	_mat.albedo_color = Color(0.42, 0.02, 0.03)
	_mat.roughness = 0.25
	_mat.metallic_specular = 0.6
	_drop_mesh = SphereMesh.new()
	_drop_mesh.radius = 0.011
	_drop_mesh.height = 0.03
	_drop_mesh.radial_segments = 6
	_drop_mesh.rings = 3
	_splat_mesh = CylinderMesh.new()
	_splat_mesh.top_radius = 0.038
	_splat_mesh.bottom_radius = 0.038
	_splat_mesh.height = 0.002
	_splat_mesh.radial_segments = 10


## 0..1: how bad fighter i's cut is.
func cut_level(i: int) -> float:
	return clampf((_cut_dmg[i] - CUT_START) / (CUT_FULL - CUT_START), 0.0, 1.0)


func reset() -> void:
	_cut_dmg = [0.0, 0.0]
	_drip_t = [0.0, 0.0]
	for d: Array in _drops:
		(d[0] as Node).queue_free()
	_drops.clear()
	for s: MeshInstance3D in _splats:
		s.queue_free()
	_splats.clear()
	_next_splat = 0
	for i: int in 2:
		if _face[i] != null:
			for n: Variant in _face[i]:
				if is_instance_valid(n):
					(n as Node).queue_free()
			_face[i] = null


func on_event(e: Dictionary) -> void:
	if String(e["type"]) != "hit" or int(e["zone"]) != 0:
		return
	var d: int = int(e["defender"])
	var was_cut: bool = cut_level(d) > 0.0
	_cut_dmg[d] += float(e["damage"])
	if was_cut and float(e["damage"]) >= 70.0:
		for k: int in 2 + int(cut_level(d) * 3.0):
			_spawn_drop(d, true)


func _process(delta: float) -> void:
	for i: int in mini(2, rigs.size()):
		var lvl: float = cut_level(i)
		_update_face(i, lvl)
		if lvl <= 0.0:
			continue
		_drip_t[i] -= delta
		if _drip_t[i] <= 0.0:
			_drip_t[i] = lerpf(DRIP_SLOW_S, DRIP_FAST_S, lvl) * _rng.randf_range(0.7, 1.3)
			_spawn_drop(i, false)
	for k: int in range(_drops.size() - 1, -1, -1):
		var m: MeshInstance3D = _drops[k][0]
		var v: Vector3 = _drops[k][1]
		v.y -= GRAVITY * delta
		_drops[k][1] = v
		m.global_position += v * delta
		if m.global_position.y <= CANVAS_Y:
			_splat(Vector3(m.global_position.x, CANVAS_Y, m.global_position.z))
			m.queue_free()
			_drops.remove_at(k)


## The cut mark on the brow and the streak down the face (children of the head mesh).
func _update_face(i: int, lvl: float) -> void:
	var rig: Node = rigs[i]
	if rig == null or not rig.has_method("head_node"):
		return
	if lvl <= 0.0:
		return
	var head: Node3D = rig.head_node()
	if head == null:
		return
	if _face[i] != null:
		var marks: Array = _face[i]
		if not is_instance_valid(marks[0]) or not is_instance_valid(marks[1]):
			# They hung off the ragdoll's head piece, which is freed when he gets up: make new ones.
			_face[i] = null
		elif (marks[0] as Node).get_parent() != head:
			# Knocked down / back up: the head node changed (animated head <-> ragdoll piece).
			for n: Node in marks:
				n.reparent(head, false)
	if _face[i] == null:
		var cut: MeshInstance3D = MeshInstance3D.new()
		var cm: SphereMesh = SphereMesh.new()
		cm.radius = 0.018
		cm.height = 0.02
		cut.mesh = cm
		cut.material_override = _mat
		head.add_child(cut)
		var streak: MeshInstance3D = MeshInstance3D.new()
		var sm: CapsuleMesh = CapsuleMesh.new()
		sm.radius = 0.007
		sm.height = 0.1
		streak.mesh = sm
		streak.material_override = _mat
		head.add_child(streak)
		_face[i] = [cut, streak]
	var cut2: MeshInstance3D = _face[i][0]
	var streak2: MeshInstance3D = _face[i][1]
	# Brow over the lead eye, on the front of the head (-z faces the opponent).
	cut2.position = Vector3(0.035, 0.06, -0.093)
	cut2.scale = Vector3(1.0 + lvl * 0.6, 0.55, 0.45)
	var len: float = lerpf(0.15, 1.0, lvl)
	streak2.scale = Vector3(1.0, len, 0.6)
	streak2.position = Vector3(0.038, 0.06 - 0.05 * len, -0.1)


func _spawn_drop(i: int, spray: bool) -> void:
	if _drops.size() >= MAX_DROPS:
		return
	var rig: Node = rigs[i]
	if rig == null or not rig.has_method("head_node"):
		return
	var head: Node3D = rig.head_node()
	if head == null or not head.is_visible_in_tree():
		return
	var m: MeshInstance3D = MeshInstance3D.new()
	m.mesh = _drop_mesh
	m.material_override = _mat
	add_child(m)
	# From the chin, a little in front of the face.
	var fwd: Vector3 = -head.global_transform.basis.z.normalized()
	m.global_position = head.global_position + Vector3(0, -0.09, 0) + fwd * 0.06
	# Drops fall off a moving, bobbing head: a little drift so they don't stack in one spot.
	var v: Vector3 = Vector3(_rng.randf_range(-0.25, 0.25), 0.0, _rng.randf_range(-0.25, 0.25))
	if spray:
		v = fwd * _rng.randf_range(-0.6, 0.6) + Vector3(_rng.randf_range(-0.8, 0.8), _rng.randf_range(0.2, 1.2),
			_rng.randf_range(-0.8, 0.8))
	_drops.append([m, v])


func _splat(p: Vector3) -> void:
	var s: MeshInstance3D
	if _splats.size() < MAX_SPLATS:
		s = MeshInstance3D.new()
		s.mesh = _splat_mesh
		s.material_override = _mat
		add_child(s)
		_splats.append(s)
	else:
		s = _splats[_next_splat] # reuse the oldest
		_next_splat = (_next_splat + 1) % MAX_SPLATS
	s.global_position = p
	var r: float = _rng.randf_range(0.5, 1.3)
	s.scale = Vector3(r * _rng.randf_range(0.8, 1.3), 1.0, r)
	s.rotation.y = _rng.randf() * TAU
