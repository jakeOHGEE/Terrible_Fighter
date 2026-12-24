extends RefCounted
## Measures one fighter's striking limb against the other one's body AS IT IS DRAWN: the skinned mesh and the
## glove mesh (with its padding squashed, as the shader does it), not the simple shapes the rig aims with.
## Used by check_true_contact.gd.

const REGION: Dictionary = {"head": "head", "neck": "head", "chest": "trunk", "pelvis": "trunk", "upper": "arm", "fore": "arm",
	"thigh": "leg", "shin": "leg", "foot": "leg"}

static var _cache: Dictionary = {} # mesh -> bones' points: bone -> {v, n, b, w, r}


## The points of a skinned mesh sorted by the bone they hang on most.
static func _groups(mesh: ArrayMesh, surfaces: int) -> Dictionary:
	if _cache.has(mesh):
		return _cache[mesh]
	var out: Dictionary = {}
	for s: int in mini(surfaces, mesh.get_surface_count()):
		var a: Array = mesh.surface_get_arrays(s)
		var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		var n: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
		var b: PackedInt32Array = a[Mesh.ARRAY_BONES]
		var w: PackedFloat32Array = a[Mesh.ARRAY_WEIGHTS]
		var per: int = b.size() / v.size()
		for i: int in v.size():
			var top: int = 0
			for k: int in per:
				if w[i * per + k] > w[i * per + top]:
					top = k
			var g: Dictionary = out.get_or_add(b[i * per + top], {"v": [], "n": [], "bw": []})
			g["v"].append(v[i])
			g["n"].append(n[i])
			var bw: Array = []
			for k: int in per:
				if w[i * per + k] > 0.004:
					bw.append([b[i * per + k], w[i * per + k]])
			g["bw"].append(bw)
	_cache[mesh] = out
	return out


static func _region(bone_name: String) -> String:
	for k: String in REGION:
		if bone_name.contains(k):
			return REGION[k]
	return "arm" if bone_name.contains("turn") else ""


## Points of `rig`'s skin (world) within `near` of `at`: [points, normals, regions]. `only`: bone names must contain one of these.
static func skin(rig: Node3D, at: Vector3, near: float, only: Array = []) -> Array:
	var human: Object = rig.get("_human")
	var sk: Skeleton3D = human.skeleton
	var mi: MeshInstance3D = human.mesh_instance
	var pts: PackedVector3Array = PackedVector3Array()
	var nrm: PackedVector3Array = PackedVector3Array()
	var reg: PackedStringArray = PackedStringArray()
	var xf: Array[Transform3D] = []
	for i: int in sk.get_bone_count():
		xf.append(sk.global_transform * sk.get_bone_global_pose(i))
	var m: Array[Transform3D] = []
	for i: int in mi.skin.get_bind_count():
		m.append(xf[mi.skin.get_bind_bone(i)] * mi.skin.get_bind_pose(i))
	var by: Dictionary = _groups(mi.mesh, 3)
	for bone: int in by:
		var bname: String = sk.get_bone_name(bone)
		if not only.is_empty() and not only.any(func(o: String) -> bool: return bname.contains(o)):
			continue
		if xf[bone].origin.distance_to(at) > near + 0.42:
			continue
		var g: Dictionary = by[bone]
		var r: String = _region(bname)
		for i: int in (g["v"] as Array).size():
			var p: Vector3 = Vector3.ZERO
			var n: Vector3 = Vector3.ZERO
			for bw: Array in g["bw"][i]:
				p += (m[bw[0]] * (g["v"][i] as Vector3)) * float(bw[1])
				n += (m[bw[0]].basis * (g["n"][i] as Vector3)) * float(bw[1])
			if p.distance_squared_to(at) < near * near:
				pts.append(p)
				nrm.append(n.normalized())
				reg.append(r)
	if only.is_empty():
		var hm: MeshInstance3D = human.head_instance
		if hm.global_position.distance_to(at) < near + 0.25:
			var a: Array = (hm.mesh as ArrayMesh).surface_get_arrays(0)
			for i: int in (a[Mesh.ARRAY_VERTEX] as PackedVector3Array).size():
				var p: Vector3 = hm.global_transform * (a[Mesh.ARRAY_VERTEX][i] as Vector3)
				if p.distance_squared_to(at) < near * near:
					pts.append(p)
					nrm.append((hm.global_transform.basis * (a[Mesh.ARRAY_NORMAL][i] as Vector3)).normalized())
					reg.append("head")
	return [pts, nrm, reg]


## The striking part as it is drawn (world points): "glove", or a leg's "shin" (shin and foot), "sole", "knee".
static func limb(rig: Node3D, part: String, side: String, every: int = 3) -> PackedVector3Array:
	var out: PackedVector3Array = PackedVector3Array()
	if part == "glove":
		var g: MeshInstance3D = rig.get("_parts")[side + "_glove"]
		var press: Vector4 = rig.get("_press")[side]["sent"]
		var dir: Vector3 = Vector3(press.x, press.y, press.z)
		var v: PackedVector3Array = (g.mesh as ArrayMesh).surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		for i: int in range(0, v.size(), every):
			var p: Vector3 = v[i]
			if press.w > 0.0 and p.dot(dir) > press.w:
				p -= dir * (p.dot(dir) - press.w) * 0.92
			out.append(g.global_transform * p)
		return out
	var leg: Array = rig.get("ik_debug")[side + "_leg"]
	var body: Node3D = rig.get("_body")
	var at: Vector3 = body.to_global((leg[1] as Vector3).lerp(leg[2], 0.5))
	var names: Array = [side + "_shin", side + "_foot"] if part != "knee" else [side + "_shin", side + "_thigh"]
	var all: PackedVector3Array = skin(rig, at if part != "knee" else body.to_global(leg[1]), 0.5 if part != "knee" else 0.2, names)[0]
	for i: int in range(0, all.size(), every):
		out.append(all[i])
	return out


## How a limb lies against him: {"in": {region: deepest point under his skin, m}, "gap": m from the nearest part of `zone` (0 when touching), "at": where}.
static func measure(limb_pts: PackedVector3Array, his: Array, zone: String) -> Dictionary:
	var pts: PackedVector3Array = his[0]
	var nrm: PackedVector3Array = his[1]
	var reg: PackedStringArray = his[2]
	var deep: Dictionary = {}
	var gap: float = 9.0
	var where: Vector3 = Vector3.ZERO
	for p: Vector3 in limb_pts:
		var best: float = 9.0
		var bi: int = -1
		var zb: float = 9.0
		for i: int in pts.size():
			var d: float = p.distance_squared_to(pts[i])
			if d < best:
				best = d
				bi = i
			if d < zb and reg[i] == zone:
				zb = d
		if bi < 0:
			continue
		var side: float = (p - pts[bi]).dot(nrm[bi])
		# (Close to it: from the surface there, not from the nearest point of the mesh, which may be a centimetre along.)
		gap = minf(gap, maxf(side, 0.0) if reg[bi] == zone and side > 0.0 and best < 0.0016 else sqrt(zb))
		if side < 0.0 and sqrt(best) < 0.14:
			if reg[bi] == zone:
				gap = 0.0
			if -side > float(deep.get(reg[bi], 0.0)):
				deep[reg[bi]] = -side
				where = p
	return {"in": deep, "gap": gap, "at": where}
