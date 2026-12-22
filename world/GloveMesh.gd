extends RefCounted
## A real boxing glove, made in code (no asset files). Shape taken from photos of a 10 oz glove (back,
## palm, thumb side and front) and of gloves in fights: a rounded shell that is widest over the knuckles,
## flat across the punching face, fingers rolled under into the palm, the thumb lying along the index
## side with its tip next to the fingers, and a narrower cuff strapped round the wrist.
##
## Glove space (both hands): +Y = out through the knuckles, +Z = back of the hand, X = across the hand
## (thumb at -X on the right / rear glove, +X on the left / lead one). The origin is the middle of the
## padded fist: the point the rig aims and measures contact from.
##
## The mesh is only what you see. Everything that measures the glove (aim, contact, clipping, physics)
## uses the one simple capsule below, which the padding fills.

const HALF_LEN: float = 0.085   # origin to the knuckle face (m)
const RADIUS: float = 0.06      # origin to the back / palm / little finger side
const HAND: float = 0.05        # wrist joint to the origin
const THUMB_OUT: float = 0.028  # the thumb stands out this much further on its side

const SHELL_RINGS: int = 26
const SHELL_SEGS: int = 30
const THUMB_RINGS: int = 14
const THUMB_SEGS: int = 14
const CUFF_SEGS: int = 26

## Shell, cm: [y, half width, height to the back, depth to the palm]. Hollow behind the fingers (y -2),
## the rolled fingers under the front (y 3..5).
const SHELL: Array = [
	[-9.6, 4.6, 4.3, 4.0], [-6.5, 5.3, 4.9, 4.1], [-3.0, 5.9, 5.5, 3.9], [0.0, 6.35, 5.9, 4.5],
	[2.6, 6.5, 6.0, 5.7], [5.0, 6.4, 5.8, 6.0], [8.5, 6.2, 5.3, 5.7]]
const FACE_FROM: float = 3.4    # cm: from here on it rounds off into the punching face
const FACE_POW: float = 2.5     # > 2 = flatter across the knuckles than a ball
const SECTION_POW: float = 2.4  # cross-section a little squarer than an ellipse
## Thumb, cm, right hand: [centre, radius].
const THUMB: Array = [
	[Vector3(-3.4, -7.6, -0.4), 1.7], [Vector3(-5.6, -4.2, -1.1), 2.35], [Vector3(-6.6, -0.6, -1.9), 2.5],
	[Vector3(-6.0, 2.6, -2.7), 2.2], [Vector3(-4.9, 4.6, -3.3), 1.9]]
## Cuff, cm behind the wrist joint: [y, half width, half height]. The last rings turn in at the opening.
const CUFF: Array = [
	[-3.2, 4.3, 4.0], [-4.1, 4.95, 4.65], [-5.2, 5.05, 4.75], [-7.4, 5.0, 4.7], [-9.6, 5.1, 4.8],
	[-10.6, 5.3, 5.0], [-11.3, 5.25, 4.95], [-11.6, 4.9, 4.6], [-11.2, 4.45, 4.15], [-9.0, 4.2, 3.9]]

static var _cache: Dictionary = {}  # "lead" / "rear" -> [glove mesh, cuff mesh]


## The surface of the glove's capsule from its origin, along `dir` (unit), with the knuckles along `k`.
static func support(k: Vector3, dir: Vector3) -> float:
	return RADIUS + (HALF_LEN - RADIUS) * absf(k.dot(dir))


## [glove, cuff] meshes for a side. Built once, shared by every fighter.
static func meshes(side: String) -> Array:
	if not _cache.has(side):
		_cache[side] = [_build_glove(1.0 if side == "rear" else -1.0), _build_cuff(1.0 if side == "rear" else -1.0)]
	return _cache[side]


static func material(color: Color) -> ShaderMaterial:
	var m: ShaderMaterial = ShaderMaterial.new()
	m.shader = preload("res://world/glove.gdshader")
	m.set_shader_parameter("base_color", color)
	return m


# `hand`: 1 right, -1 left (mirrored across X, triangles turned round to match).
static func _build_glove(hand: float) -> ArrayMesh:
	var b: Dictionary = {"v": PackedVector3Array(), "c": PackedColorArray(), "i": PackedInt32Array(), "n": PackedVector3Array()}
	# ---- shell: rings along the hand, closer together toward the face
	var rows: Array = []
	for r: int in SHELL_RINGS + 1:
		var u: float = float(r) / float(SHELL_RINGS)
		var y: float = lerpf(-9.6, 8.5, sin(u * PI * 0.5))
		var p: Array = _keyed(SHELL, y)
		var t: float = clampf((y - FACE_FROM) / (8.5 - FACE_FROM), 0.0, 1.0)
		var k: float = pow(maxf(0.0, 1.0 - pow(t, FACE_POW)), 1.0 / FACE_POW)
		var ring: PackedVector3Array = PackedVector3Array()
		for s: int in SHELL_SEGS:
			var a: float = TAU * float(s) / float(SHELL_SEGS)
			var ca: float = cos(a)
			var sa: float = sin(a)
			var px: float = signf(ca) * pow(absf(ca), 2.0 / SECTION_POW) * float(p[1])
			var pz: float = signf(sa) * pow(absf(sa), 2.0 / SECTION_POW) * float(p[2] if sa >= 0.0 else p[3])
			# The face leans: it is fullest over the big knuckles and rolls away under the fingers.
			ring.append(Vector3(px * k, y, pz * k - 0.5 * t))
		rows.append(ring)
	_skin_rows(b, rows, hand, Color(0, 0, 0))
	# ---- thumb
	rows = []
	for r: int in THUMB_RINGS + 1:
		var u: float = float(r) / float(THUMB_RINGS)
		var at: Array = _along(THUMB, u)
		var c: Vector3 = at[0]
		var ahead: Vector3 = (_along(THUMB, minf(1.0, u + 0.02))[0] as Vector3) - (_along(THUMB, maxf(0.0, u - 0.02))[0] as Vector3)
		var fw: Vector3 = ahead.normalized()
		var sx: Vector3 = fw.cross(Vector3(0, 0, 1)).normalized()
		var sz: Vector3 = sx.cross(fw).normalized()
		var t: float = clampf((u - 0.68) / 0.32, 0.0, 1.0) # rounded tip
		var rad: float = float(at[1]) * sqrt(maxf(0.0, 1.0 - t * t))
		var ring: PackedVector3Array = PackedVector3Array()
		for s: int in THUMB_SEGS:
			var a: float = TAU * float(s) / float(THUMB_SEGS)
			ring.append(c + (sx * cos(a) + sz * sin(a) * 1.08) * rad)
		rows.append(ring)
	_skin_rows(b, rows, hand, Color(0.5, 0, 0))
	return _commit(b)


static func _build_cuff(hand: float) -> ArrayMesh:
	var b: Dictionary = {"v": PackedVector3Array(), "c": PackedColorArray(), "i": PackedInt32Array(), "n": PackedVector3Array()}
	var rows: Array = []
	for i: int in range(CUFF.size() - 1, -1, -1):
		var ring: PackedVector3Array = PackedVector3Array()
		for s: int in CUFF_SEGS:
			var a: float = TAU * float(s) / float(CUFF_SEGS)
			ring.append(Vector3(cos(a) * float(CUFF[i][1]), float(CUFF[i][0]), sin(a) * float(CUFF[i][2])))
		rows.append(ring)
	_skin_rows(b, rows, hand, Color(1, 0, 0))
	return _commit(b)


## Joins rings (cm) into a skin with smooth normals.
static func _skin_rows(b: Dictionary, rows: Array, hand: float, tag: Color) -> void:
	var base: int = (b["v"] as PackedVector3Array).size()
	var v: PackedVector3Array = b["v"]
	var c: PackedColorArray = b["c"]
	var idx: PackedInt32Array = b["i"]
	var n: PackedVector3Array = b["n"]
	var segs: int = (rows[0] as PackedVector3Array).size()
	for ring: PackedVector3Array in rows:
		for p: Vector3 in ring:
			v.append(Vector3(p.x * hand, p.y, p.z) * 0.01)
			c.append(tag)
			n.append(Vector3.ZERO)
	for r: int in rows.size() - 1:
		for s: int in segs:
			var a0: int = base + r * segs + s
			var a1: int = base + r * segs + (s + 1) % segs
			for tri: Array in [[a0, a1, a0 + segs], [a1, a1 + segs, a0 + segs]]:
				var i0: int = tri[0]
				var i1: int = tri[1] if hand > 0.0 else tri[2]
				var i2: int = tri[2] if hand > 0.0 else tri[1]
				idx.append_array(PackedInt32Array([i0, i1, i2]))
				# Godot's front faces are clockwise: the outward normal is (c - a) x (b - a).
				var fn: Vector3 = (v[i2] - v[i0]).cross(v[i1] - v[i0])
				n[i0] += fn
				n[i1] += fn
				n[i2] += fn
	b["v"] = v
	b["c"] = c
	b["i"] = idx
	b["n"] = n


static func _commit(b: Dictionary) -> ArrayMesh:
	var n: PackedVector3Array = b["n"]
	var v: PackedVector3Array = b["v"]
	for i: int in n.size():
		n[i] = n[i].normalized() if n[i].length() > 1e-12 else Vector3(0, signf(v[i].y), 0)
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = v
	arrays[Mesh.ARRAY_NORMAL] = n
	arrays[Mesh.ARRAY_COLOR] = b["c"]
	arrays[Mesh.ARRAY_INDEX] = b["i"]
	var m: ArrayMesh = ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return m


## A row of `keys` at y, smoothly between the keyed ones (no overshoot).
static func _keyed(keys: Array, y: float) -> Array:
	for i: int in range(1, keys.size()):
		if y <= float(keys[i][0]):
			var t: float = clampf((y - float(keys[i - 1][0])) / (float(keys[i][0]) - float(keys[i - 1][0])), 0.0, 1.0)
			var out: Array = [y]
			for j: int in range(1, 4):
				var before: float = float(keys[maxi(0, i - 2)][j])
				var after: float = float(keys[mini(keys.size() - 1, i + 1)][j])
				out.append(cubic_interpolate(float(keys[i - 1][j]), float(keys[i][j]), before, after, t))
			return out
	return keys[keys.size() - 1]


static func _along(keys: Array, u: float) -> Array:
	var x: float = clampf(u, 0.0, 1.0) * float(keys.size() - 1)
	var i: int = mini(int(x), keys.size() - 2)
	var t: float = x - float(i)
	var a: Array = keys[i]
	var b: Array = keys[i + 1]
	var pre: Array = keys[maxi(0, i - 1)]
	var post: Array = keys[mini(keys.size() - 1, i + 2)]
	return [(a[0] as Vector3).cubic_interpolate(b[0], pre[0], post[0], t),
		cubic_interpolate(float(a[1]), float(b[1]), float(pre[1]), float(post[1]), t)]
