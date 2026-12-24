extends RefCounted
## The fighter's body as it is DRAWN, in a form that can be asked "how deep is this point in him?".
##
## The rig aims with a few simple capsules (HEAD_RADIUS, RIBS_RADIUS ...). The skin people see is bigger, rounder and
## has shoulders, so a limb that stops on those capsules stops inside him. This reads the surface off the real mesh
## (HumanBody / FighterMesh) once: for every body part, how far out the skin is at each height and each way round. A
## new character model needs nothing here.
##
## Look only: the sim never asks it anything.

const ROW: float = 0.0125      # m between two heights
const SEGS: int = 24           # directions round
const NEAR: float = 0.05       # m outside the skin up to which a distance is given

## Part -> the bones whose skin belongs to it (joints belong to both sides of them).
const BONES: Dictionary = {
	"head": [], "neck": ["neck", "neck_joint"],
	"chest": ["chest", "chest_joint", "neck_joint"], # (not the shoulders: at rest the arms are held out, they belong to the arm)
	"pelvis": ["pelvis", "chest_joint", "lead_thigh_joint", "rear_thigh_joint"],
	"lead_upper": ["lead_upper", "lead_upper_turn0", "lead_upper_turn1", "lead_upper_turn2", "lead_upper_turn3", "lead_upper_turn4", "lead_fore_joint"],
	"rear_upper": ["rear_upper", "rear_upper_turn0", "rear_upper_turn1", "rear_upper_turn2", "rear_upper_turn3", "rear_upper_turn4", "rear_fore_joint"],
	"lead_fore": ["lead_fore", "lead_fore_joint", "lead_fore_crook"], "rear_fore": ["rear_fore", "rear_fore_joint", "rear_fore_crook"],
	"lead_thigh": ["lead_thigh", "lead_thigh_joint", "lead_shin_joint"], "rear_thigh": ["rear_thigh", "rear_thigh_joint", "rear_shin_joint"],
	"lead_shin": ["lead_shin", "lead_shin_joint", "lead_shin_crook"], "rear_shin": ["rear_shin", "rear_shin_joint", "rear_shin_crook"],
}
const TRUNK: Array[String] = ["head", "neck", "chest", "pelvis"]
const ARMS: Array[String] = ["lead_upper", "rear_upper", "lead_fore", "rear_fore"]
const LEGS: Array[String] = ["lead_thigh", "rear_thigh", "lead_shin", "rear_shin"]

static var _made: Dictionary = {} # part -> {"y0", "rows", "r": PackedFloat32Array, "size": Vector3, "far": float}


## Reads the skin (once, all fighters share one body).
static func read(human: Object) -> void:
	if not _made.is_empty() or human == null:
		return
	var sk: Skeleton3D = human.skeleton
	var mi: MeshInstance3D = human.mesh_instance
	var pts: Dictionary = {}
	for part: String in BONES:
		pts[part] = PackedVector3Array()
	var rest: Dictionary = {}
	for i: int in sk.get_bone_count():
		rest[String(sk.get_bone_name(i))] = sk.get_bone_rest(i)
	for s: int in 3: # skin, shorts, legs
		var a: Array = (mi.mesh as ArrayMesh).surface_get_arrays(s)
		var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		var b: PackedInt32Array = a[Mesh.ARRAY_BONES]
		var w: PackedFloat32Array = a[Mesh.ARRAY_WEIGHTS]
		var per: int = b.size() / v.size()
		for i: int in v.size():
			var top: int = i * per
			for k: int in range(i * per, i * per + per):
				if w[k] > w[top]:
					top = k
			var bone: String = sk.get_bone_name(b[top])
			for part: String in BONES:
				if (BONES[part] as Array).has(bone):
					var own: PackedVector3Array = pts[part]
					own.append((rest[part] as Transform3D).orthonormalized().affine_inverse() * v[i])
					pts[part] = own
	var head: Vector3 = (rest["head"] as Transform3D).basis.get_scale()
	var hv: PackedVector3Array = ((human.head_instance as MeshInstance3D).mesh as ArrayMesh).surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	for i: int in hv.size():
		hv[i] = hv[i] * head
	pts["head"] = hv
	for part: String in BONES:
		_made[part] = _table(pts[part], (rest[part] as Transform3D).basis.get_scale())


static func ready() -> bool:
	return not _made.is_empty()


static func _table(pts: PackedVector3Array, size: Vector3) -> Dictionary:
	var lo: float = INF
	var hi: float = -INF
	for p: Vector3 in pts:
		lo = minf(lo, p.y)
		hi = maxf(hi, p.y)
	var rows: int = maxi(2, int(ceil((hi - lo) / ROW)) + 1)
	var r: PackedFloat32Array = PackedFloat32Array()
	r.resize(rows * SEGS)
	r.fill(-1.0)
	for p: Vector3 in pts:
		var row: int = clampi(roundi((p.y - lo) / ROW), 0, rows - 1)
		var seg: int = posmod(roundi(atan2(p.x, -p.z) / TAU * SEGS), SEGS)
		r[row * SEGS + seg] = maxf(r[row * SEGS + seg], Vector2(p.x, p.z).length())
	# Places no point of the mesh fell on: from the nearest ones round the same height, then from the heights either side.
	var full: Array[bool] = []
	for row: int in rows:
		var got: Array[int] = []
		for s: int in SEGS:
			if r[row * SEGS + s] >= 0.0:
				got.append(s)
		full.append(got.size() >= 4)
		if not full[row]:
			continue
		for s: int in SEGS:
			if r[row * SEGS + s] >= 0.0:
				continue
			var before: int = got[-1] - SEGS
			var after: int = got[0] + SEGS
			for g: int in got:
				if g < s:
					before = g
				elif g > s:
					after = g
					break
			r[row * SEGS + s] = lerpf(r[row * SEGS + posmod(before, SEGS)], r[row * SEGS + posmod(after, SEGS)], float(s - before) / float(after - before))
	for row: int in rows:
		if full[row]:
			continue
		var a: int = row - 1
		while a >= 0 and not full[a]:
			a -= 1
		var b: int = row + 1
		while b < rows and not full[b]:
			b += 1
		for s: int in SEGS:
			var ra: float = r[a * SEGS + s] if a >= 0 else 0.0
			var rb: float = r[b * SEGS + s] if b < rows else 0.0
			r[row * SEGS + s] = lerpf(ra, rb, float(row - a) / float(b - a))
	var far: float = 0.0
	for x: float in r:
		far = maxf(far, x)
	return {"y0": lo, "rows": rows, "r": r, "size": size, "far": far}


## How far under the skin of the part (q: metres, in the part's own frame), measured straight out from its axis.
static func _under(t: Dictionary, q: Vector3) -> float:
	var h: float = clampf((q.y - float(t["y0"])) / ROW, 0.0, float(int(t["rows"]) - 1))
	var row: int = mini(int(h), int(t["rows"]) - 2)
	var u: float = h - row
	var a: float = fposmod(atan2(q.x, -q.z) / TAU * SEGS, SEGS)
	var s: int = int(a) % SEGS
	var s1: int = (s + 1) % SEGS
	var v: float = a - floorf(a)
	var r: PackedFloat32Array = t["r"]
	return lerpf(lerpf(r[row * SEGS + s], r[row * SEGS + s1], v), lerpf(r[(row + 1) * SEGS + s], r[(row + 1) * SEGS + s1], v), u) \
		- sqrt(q.x * q.x + q.z * q.z)


## Point `p` (world) against `part`, carried by `xf` (the global transform of the rig's body part): [depth under the skin in m
## (negative: outside), the way out (unit, world)], or [] when it is nowhere near.
static func depth(part: String, xf: Transform3D, p: Vector3, near: float = NEAR) -> Array:
	var t: Dictionary = _made[part]
	var size: Vector3 = t["size"]
	var q: Vector3 = (xf.affine_inverse() * p) * size
	var y0: float = t["y0"]
	var y1: float = y0 + ROW * float(int(t["rows"]) - 1)
	if q.y < y0 or q.y > y1 or q.x * q.x + q.z * q.z > (float(t["far"]) + near) * (float(t["far"]) + near):
		return []
	var f: float = _under(t, q)
	if f < -near * 1.5:
		return []
	const E: float = 0.006
	var g: Vector3 = Vector3(_under(t, q + Vector3(E, 0, 0)) - _under(t, q - Vector3(E, 0, 0)), _under(t, q + Vector3(0, E, 0)) - _under(t, q - Vector3(0, E, 0)),
		_under(t, q + Vector3(0, 0, E)) - _under(t, q - Vector3(0, 0, E))) / (2.0 * E)
	var steep: float = maxf(g.length(), 0.5)
	# (The part may be drawn bigger or smaller than at rest: weight classes.)
	var k: float = xf.basis.x.length() / size.x
	var turn: Basis = xf.basis.orthonormalized()
	return [f / steep * k, (turn * -g).normalized()]
