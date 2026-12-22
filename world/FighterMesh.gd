extends RefCounted
## The shape of the temporary fighter (placeholder art), made in code: no asset files.
##
## Only geometry lives here. HumanBody.gd hangs it on the rig, and nothing else knows about it, so a real
## character model replaces this file (and HumanBody.build) without touching the rig or the fight.
##
## Everything is drawn in one straight REST pose: standing at the origin facing -Z, arms and legs straight
## down (his right = +X). Each limb is one continuous tube from end to end, a list of rings with their own
## width / front / back, so elbows, knees and shoulders are one surface. Built once per look and shared.

# The rig's own proportions (FighterRig: HIP_Y, UPPER_ARM, FOREARM, THIGH, SHIN and where the parts sit).
# If those change the mesh only stretches to fit; nothing breaks.
const HIP_Y: float = 0.88
const UPPER: float = 0.31
const FORE: float = 0.25
const THIGH: float = 0.45
const SHIN: float = 0.44
const FOOT: float = 0.1811
const SHOULDER: Vector3 = Vector3(0.2, 1.38, 0.005)
const HIP: Vector3 = Vector3(0.11, HIP_Y, 0.0)
const HEEL_AT: Vector3 = Vector3(0, -0.03, 0.04)   # from the ankle, as FighterRig._place_leg
const TOE_AT: Vector3 = Vector3(0, -0.05, -0.14)
const TRUNK: Dictionary = { # part -> [middle, scale] at rest
	"pelvis": [Vector3(0, 0.9, 0), Vector3(1.15, 1, 0.85)],
	"chest": [Vector3(0, 1.21, 0), Vector3(1.3, 1, 0.8)],
	"neck": [Vector3(0, 1.51, 0), Vector3.ONE],
	"head": [Vector3(0, 1.64, -0.01), Vector3.ONE],
}
const NOMINAL: Dictionary = {"upper": 0.39, "fore": 0.31, "thigh": 0.55, "shin": 0.52, "foot": 0.22} # carrier capsule heights

## Mesh surfaces, in order: skin (trunk, arms), shorts, legs, trim (waistband, stripes, ankle supports).
const SURFACES: int = 4
const TRUNK_SEGS: int = 36        # points round the trunk (the two pieces must match)

# ---- outlines, metres. Trunk: [height, half width, front, back].
const TORSO: Array = [
	[0.92, 0.148, 0.098, 0.104], [0.99, 0.146, 0.099, 0.100], [1.05, 0.145, 0.103, 0.097], [1.12, 0.151, 0.110, 0.100],
	[1.19, 0.163, 0.115, 0.108], [1.26, 0.179, 0.117, 0.116], [1.31, 0.194, 0.115, 0.119], [1.355, 0.212, 0.107, 0.116],
	[1.39, 0.214, 0.096, 0.110], [1.418, 0.188, 0.084, 0.101], [1.442, 0.137, 0.072, 0.090], [1.465, 0.088, 0.061, 0.075], [1.49, 0.063, 0.056, 0.063],
	[1.52, 0.056, 0.054, 0.057], [1.58, 0.055, 0.052, 0.056]]
const NECK_FROM: float = 1.46    # blood region: neck above this, chest below
const CHEST_TOP: float = 0.236   # ...where the chest's own blood map ends (chest space)
## Muscles and hollows: [angle from the front, height, spread (rad), spread (m), out (m)]; mirrored when angle > 0.
const TORSO_FORMS: Array = [
	[0.52, 1.305, 0.36, 0.036, 0.017], [0.55, 1.245, 0.38, 0.013, -0.005], [0.0, 1.30, 0.11, 0.055, -0.007],
	[0.0, 1.12, 0.085, 0.075, -0.0055], [0.22, 1.195, 0.13, 0.017, 0.0055], [0.21, 1.138, 0.13, 0.017, 0.0065],
	[0.20, 1.080, 0.13, 0.019, 0.006], [0.62, 1.10, 0.1, 0.06, -0.004], [1.05, 1.08, 0.3, 0.05, 0.004],
	[0.75, 1.415, 0.4, 0.010, 0.005], [1.95, 1.27, 0.35, 0.07, 0.010], [PI, 1.2, 0.16, 0.17, -0.012],
	[2.55, 1.335, 0.3, 0.05, 0.009], [2.75, 1.08, 0.2, 0.07, 0.005]]
## Limbs: [distance down the limb, outer side, inner side, front, back].
const ARM: Array = [
	[-0.058, 0.001, 0.001, 0.001, 0.001], [-0.055, 0.019, 0.019, 0.019, 0.019], [-0.047, 0.034, 0.034, 0.034, 0.034],
	[-0.034, 0.047, 0.047, 0.047, 0.047], [-0.018, 0.055, 0.055, 0.055, 0.055], [0.0, 0.058, 0.058, 0.058, 0.058],
	[0.04, 0.061, 0.056, 0.060, 0.059], [0.085, 0.058, 0.050, 0.058, 0.056], [0.13, 0.052, 0.047, 0.057, 0.055], [0.18, 0.049, 0.046, 0.059, 0.054],
	[0.235, 0.045, 0.043, 0.052, 0.047], [0.285, 0.041, 0.040, 0.047, 0.042], [0.32, 0.043, 0.042, 0.047, 0.041],
	[0.36, 0.049, 0.046, 0.047, 0.042], [0.40, 0.047, 0.044, 0.043, 0.040], [0.45, 0.040, 0.039, 0.038, 0.036],
	[0.51, 0.031, 0.031, 0.029, 0.029], [0.565, 0.029, 0.029, 0.026, 0.026], [0.58, 0.002, 0.002, 0.002, 0.002]]
const LEG: Array = [
	[0.10, 0.088, 0.084, 0.090, 0.088], [0.18, 0.086, 0.081, 0.089, 0.083], [0.27, 0.078, 0.074, 0.082, 0.074],
	[0.35, 0.067, 0.065, 0.071, 0.064], [0.41, 0.058, 0.060, 0.060, 0.056], [0.45, 0.055, 0.056, 0.061, 0.051],
	[0.485, 0.053, 0.053, 0.055, 0.050], [0.53, 0.054, 0.053, 0.047, 0.059], [0.585, 0.055, 0.054, 0.045, 0.067],
	[0.64, 0.050, 0.051, 0.043, 0.062], [0.71, 0.041, 0.042, 0.039, 0.047], [0.785, 0.035, 0.035, 0.037, 0.038],
	[0.81, 0.026, 0.026, 0.028, 0.029]] # ...and under the ankle support
## Shorts, seat: [height, half width, front, back]. Legs: like LEG, down to the hem.
const SEAT: Array = [
	[1.008, 0.142, 0.096, 0.096], [1.012, 0.148, 0.101, 0.101], [1.005, 0.150, 0.103, 0.103], [0.97, 0.153, 0.106, 0.108],
	[0.93, 0.168, 0.113, 0.124], [0.885, 0.180, 0.114, 0.136], [0.84, 0.182, 0.111, 0.136], [0.80, 0.168, 0.100, 0.120],
	[0.772, 0.125, 0.078, 0.090], [0.755, 0.060, 0.040, 0.045], [0.75, 0.002, 0.002, 0.002]]
const SHORT_LEG: Array = [
	[-0.05, 0.002, 0.002, 0.002, 0.002], [-0.044, 0.024, 0.040, 0.034, 0.040], [-0.025, 0.045, 0.065, 0.062, 0.075],
	[0.005, 0.064, 0.082, 0.086, 0.102], [0.045, 0.081, 0.093, 0.100, 0.117],
	[0.10, 0.095, 0.098, 0.105, 0.112], [0.17, 0.101, 0.097, 0.107, 0.104], [0.235, 0.107, 0.099, 0.111, 0.105]]
const HEM: float = 0.235
const BAND_FROM: float = 0.972   # waistband, down to here
## Foot, along the sole from heel to toe: [distance, half width, height, lift off the sole].
const FOOT_FORM: Array = [
	[-0.110, 0.001, 0.002, 0.024], [-0.107, 0.015, 0.028, 0.011], [-0.098, 0.025, 0.044, 0.004], [-0.080, 0.032, 0.052, 0.0],
	[-0.050, 0.032, 0.044, 0.006], [-0.005, 0.032, 0.044, 0.007], [0.030, 0.036, 0.044, 0.005], [0.068, 0.046, 0.043, 0.0],
	[0.092, 0.047, 0.037, 0.0], [0.108, 0.043, 0.032, 0.0], [0.119, 0.032, 0.025, 0.001], [0.126, 0.001, 0.002, 0.010]]
## Head (its own space, middle at 0): [height, half width, front, back].
const HEAD: Array = [
	[-0.128, 0.002, 0.004, 0.002], [-0.124, 0.022, 0.050, 0.016], [-0.113, 0.038, 0.074, 0.030], [-0.096, 0.051, 0.086, 0.044],
	[-0.075, 0.063, 0.091, 0.060], [-0.045, 0.074, 0.094, 0.080], [-0.012, 0.080, 0.095, 0.095], [0.020, 0.082, 0.094, 0.103],
	[0.050, 0.083, 0.095, 0.105], [0.078, 0.079, 0.089, 0.100], [0.102, 0.068, 0.075, 0.086], [0.120, 0.050, 0.055, 0.063],
	[0.131, 0.027, 0.030, 0.034], [0.135, 0.001, 0.001, 0.001]]
const HEAD_FORMS: Array = [
	[0.0, 0.014, 0.10, 0.020, 0.009], [0.0, -0.012, 0.125, 0.012, 0.018],     # nose: bridge, tip
	[0.36, 0.015, 0.17, 0.012, -0.007], [0.42, 0.041, 0.30, 0.008, 0.0045],  # eye sockets, brow ridge
	[0.80, -0.016, 0.26, 0.016, 0.0045], [0.62, -0.050, 0.2, 0.018, -0.004], # cheekbones, hollow cheeks
	[0.0, -0.049, 0.20, 0.0055, 0.0042], [0.0, -0.062, 0.17, 0.005, 0.0035], [0.0, -0.073, 0.24, 0.006, -0.003], # lips, chin crease
	[0.0, -0.094, 0.24, 0.013, 0.006], [1.25, -0.074, 0.3, 0.018, 0.005]]     # chin, corner of the jaw

const LOOKS: Array = [ # per fighter: hair, its height on top, ankle supports
	{"hair": Color(0.075, 0.06, 0.055), "top": 0.007, "quiff": 0.003, "ankle": Color(0.07, 0.07, 0.08)},
	{"hair": Color(0.25, 0.14, 0.075), "top": 0.012, "quiff": 0.016, "ankle": Color(0.86, 0.86, 0.84)}]
const TRIM: Color = Color(0.93, 0.92, 0.88)

static var _bodies: Dictionary = {}  # look -> ArrayMesh
static var _heads: Dictionary = {}
static var _parts: Array = []        # the finished surfaces, shared by every look


class Ring:
	var o: Vector3            # middle
	var side: Vector3 = Vector3.RIGHT
	var front: Vector3 = Vector3.FORWARD
	var r: float; var l: float; var f: float; var b: float # half widths: his right, left, front, back
	var at: float = 0.0       # where along the shape (for the muscles)
	var bones: PackedInt32Array
	var weights: PackedFloat32Array


class Buf:
	var v: PackedVector3Array = PackedVector3Array()
	var n: PackedVector3Array = PackedVector3Array()
	var c: PackedColorArray = PackedColorArray()
	var bones: PackedInt32Array = PackedInt32Array()
	var weights: PackedFloat32Array = PackedFloat32Array()
	var uv: PackedVector2Array = PackedVector2Array()
	var uv2: PackedVector2Array = PackedVector2Array()
	var idx: PackedInt32Array = PackedInt32Array()


# --------------------------------------------------------------------------- the rest pose

## Where every body part is in the rest pose, with the scale the rig gives it.
static func rest_pose() -> Dictionary:
	var out: Dictionary = {}
	for part: String in TRUNK:
		out[part] = Transform3D(Basis.from_scale(TRUNK[part][1]), TRUNK[part][0])
	for s: Array in [["lead", -1.0], ["rear", 1.0]]:
		var m: Vector3 = Vector3(float(s[1]), 1, 1)
		var sh: Vector3 = SHOULDER * m
		var hip: Vector3 = HIP * m
		var ankle: Vector3 = hip + Vector3.DOWN * (THIGH + SHIN)
		_limb(out, s[0] + "_upper", sh, sh + Vector3.DOWN * UPPER)
		_limb(out, s[0] + "_fore", sh + Vector3.DOWN * UPPER, sh + Vector3.DOWN * (UPPER + FORE))
		_limb(out, s[0] + "_thigh", hip, hip + Vector3.DOWN * THIGH)
		_limb(out, s[0] + "_shin", hip + Vector3.DOWN * THIGH, ankle)
		_limb(out, s[0] + "_foot", ankle + HEEL_AT, ankle + TOE_AT)
	return out


## A limb's frame as FighterRig._seg_framed makes it: Y along it, X to his right.
static func _limb(out: Dictionary, part: String, a: Vector3, b: Vector3) -> void:
	var y: Vector3 = (b - a).normalized()
	var stretch: float = (b - a).length() / float(NOMINAL[part.get_slice("_", 1)]) + 0.15
	out[part] = Transform3D(Basis(Vector3.RIGHT, y, Vector3.RIGHT.cross(y)) * Basis.from_scale(Vector3(1, stretch, 1)), (a + b) * 0.5)


# --------------------------------------------------------------------------- the body

## The skinned body. `bones`: part -> bone, `joints`: part -> helper bone at its near end.
static func body(look: int, rest: Dictionary, bones: Dictionary, joints: Dictionary) -> ArrayMesh:
	look = posmod(look, LOOKS.size())
	if _bodies.has(look):
		return _bodies[look]
	if _parts.is_empty():
		_parts = _build_body(rest, bones, joints)
	var mesh: ArrayMesh = ArrayMesh.new()
	for k: int in SURFACES:
		var arrays: Array = _arrays(_parts[k])
		if k == SURFACES - 1: # the ankle supports are marked black: give them this fighter's colour
			var c: PackedColorArray = (_parts[k] as Buf).c.duplicate()
			for i: int in c.size():
				if c[i].r < 0.5:
					c[i] = LOOKS[look]["ankle"]
			arrays[Mesh.ARRAY_COLOR] = c
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_bodies[look] = mesh
	return mesh


static func _build_body(rest: Dictionary, bones: Dictionary, joints: Dictionary) -> Array:
	var skin: Buf = Buf.new()
	var shorts: Buf = Buf.new()
	var legs: Buf = Buf.new()
	var trim: Buf = Buf.new()
	# ---- trunk, in two pieces that share the ring where the neck's blood map takes over from the chest's
	var low: Array[Ring] = []
	var high: Array[Ring] = []
	for i: int in 34:
		low.append(_trunk_ring(TORSO, lerpf(0.94, NECK_FROM, float(i) / 33.0), bones, joints))
	for i: int in 7:
		high.append(_trunk_ring(TORSO, lerpf(NECK_FROM, 1.57, float(i) / 6.0), bones, joints))
	var chest_inv: Transform3D = (rest["chest"] as Transform3D).affine_inverse()
	var neck_inv: Transform3D = (rest["neck"] as Transform3D).affine_inverse()
	var from: int = _loft(skin, low, TRUNK_SEGS, 0.3, TORSO_FORMS)
	for i: int in range(from, skin.v.size()):
		var p: Vector3 = chest_inv * skin.v[i]
		skin.uv.append(Vector2(p.x, p.z))
		skin.uv2.append(Vector2(minf(p.y, CHEST_TOP), 3.0))
	var seam: int = skin.v.size()
	_loft(skin, high, TRUNK_SEGS, 0.3, TORSO_FORMS)
	for i: int in range(seam, skin.v.size()):
		var p: Vector3 = neck_inv * skin.v[i]
		skin.uv.append(Vector2(p.x, p.z))
		skin.uv2.append(Vector2(p.y, 2.0))
	for i: int in TRUNK_SEGS: # one surface: the same light on both sides of the seam
		var both: Vector3 = (skin.n[seam - TRUNK_SEGS + i] + skin.n[seam + i]).normalized()
		skin.n[seam - TRUNK_SEGS + i] = both
		skin.n[seam + i] = both
	# ---- seat of the shorts and the waistband over it
	var seat: Array[Ring] = []
	var band: Array[Ring] = []
	for k: Array in SEAT:
		seat.append(_trunk_ring([k], k[0], bones, joints))
	_loft(shorts, _finer(seat, 2), 28)
	for k: Array in [[1.010, -0.007], [1.016, -0.002], [1.017, 0.0015], [1.012, 0.004], [0.985, 0.0045], [BAND_FROM, 0.0045], [BAND_FROM - 0.003, -0.002]]:
		var g: Ring = _trunk_ring(SEAT.slice(2), minf(float(k[0]), 1.005), bones, joints)
		g.o.y = k[0]
		_grow(g, k[1])
		band.append(g)
	_loft(trim, band, 28, 0.0, [], TRIM)
	# ---- limbs
	for s: Array in [["lead", -1.0], ["rear", 1.0]]:
		var side: String = s[0]
		var m: float = s[1]
		var sh: Vector3 = SHOULDER * Vector3(m, 1, 1)
		var hip: Vector3 = HIP * Vector3(m, 1, 1)
		var rings: Array[Ring] = []
		for i: int in 29:
			var u: float = float(i) / 28.0
			var t: float = lerpf(-0.058, 0.58, u * lerpf(0.55, 1.0, minf(1.0, u * 2.5))) # closer together over the shoulder
			rings.append(_limb_ring(ARM, t, sh, m, _arm_weights(side, t, bones, joints)))
		_loft(skin, rings, 16)
		rings = []
		for i: int in 25:
			var t: float = lerpf(0.12, 0.81, float(i) / 24.0)
			rings.append(_limb_ring(LEG, t, hip, m, _leg_weights(side, t, bones, joints)))
		_loft(legs, rings, 18)
		_foot(legs, side, m, rest, bones)
		_ankle(trim, side, m, hip, bones, joints)
		# Leg of the shorts: loose, open at the hem, turned in so you never see through it.
		rings = []
		for i: int in 12:
			var t: float = lerpf(-0.05, HEM, float(i) / 11.0)
			rings.append(_limb_ring(SHORT_LEG, t, hip, m, _leg_weights(side, t, bones, joints)))
		for k: Array in [[HEM + 0.002, -0.004], [HEM - 0.03, -0.010], [HEM - 0.08, -0.030]]:
			var g: Ring = _limb_ring(SHORT_LEG, minf(k[0], HEM), hip, m, _leg_weights(side, k[0], bones, joints))
			g.o.y = hip.y - float(k[0])
			_grow(g, k[1])
			rings.append(g)
		_loft(shorts, rings, 22)
		rings = []
		for k: Array in [[HEM - 0.018, -0.001], [HEM - 0.016, 0.0022], [HEM + 0.003, 0.0025], [HEM + 0.005, -0.003]]:
			var g: Ring = _limb_ring(SHORT_LEG, minf(k[0], HEM), hip, m, _leg_weights(side, k[0], bones, joints))
			g.o.y = hip.y - float(k[0])
			_grow(g, k[1])
			rings.append(g)
		_loft(trim, rings, 22, 0.0, [], TRIM)
	for b: Buf in [skin, shorts, legs, trim]: # no blood map on these (UV2.y 0)
		while b.uv.size() < b.v.size():
			b.uv.append(Vector2.ZERO)
			b.uv2.append(Vector2.ZERO)
	return [skin, shorts, legs, trim]


static func _foot(buf: Buf, side: String, m: float, rest: Dictionary, bones: Dictionary) -> void:
	var xf: Transform3D = (rest[side + "_foot"] as Transform3D).orthonormalized()
	var w: Array = _weights([[bones[side + "_foot"], 1.0]])
	var rings: Array[Ring] = []
	for i: int in 17:
		var u: float = float(i) / 16.0
		var s: float = lerpf(-0.110, 0.126, u - sin(TAU * u) * 0.07) # closer together at the heel and the toes
		var k: PackedFloat32Array = _at(FOOT_FORM, s)
		var g: Ring = Ring.new()
		var sole: float = -0.0295 + s * 0.111 # the rig's foot line drops toward the toes; the canvas doesn't
		g.o = xf * Vector3(-m * 0.006 * smoothstep(0.0, 0.14, s), s, sole + k[2] + k[1] * 0.5)
		g.side = xf.basis.x
		g.front = xf.basis.z
		g.r = k[0]; g.l = k[0]
		g.f = k[1] * 0.5; g.b = k[1] * 0.5
		g.bones = w[0]; g.weights = w[1]
		rings.append(g)
	_loft(buf, rings, 16)


## Ankle support: a sleeve from the low shin over the ankle to the middle of the foot. It hides where they meet.
static func _ankle(buf: Buf, side: String, m: float, hip: Vector3, bones: Dictionary, joints: Dictionary) -> void:
	var a: Vector3 = hip + Vector3.DOWN * (THIGH + SHIN)
	var rings: Array[Ring] = []
	# [middle from the ankle (up, forward), tilt toward the foot 0..1, half width, front / top, back / sole, shin share]
	for k: Array in [[0.108, 0.0, 0.0, 0.032, 0.034, 0.035, 1.0], [0.110, 0.0, 0.0, 0.0385, 0.040, 0.041, 1.0],
			[0.075, 0.0, 0.0, 0.038, 0.040, 0.041, 0.86], [0.035, 0.0, 0.05, 0.039, 0.041, 0.043, 0.66],
			[0.006, 0.002, 0.22, 0.040, 0.043, 0.050, 0.48], [-0.016, 0.014, 0.5, 0.041, 0.044, 0.055, 0.32],
			[-0.030, 0.034, 0.8, 0.0405, 0.043, 0.047, 0.16], [-0.036, 0.055, 0.95, 0.0405, 0.036, 0.037, 0.05],
			[-0.040, 0.076, 1.0, 0.0425, 0.031, 0.033, 0.0], [-0.041, 0.079, 1.0, 0.038, 0.026, 0.030, 0.0]]:
		var g: Ring = Ring.new()
		var tilt: float = float(k[2]) * PI * 0.5
		g.o = a + Vector3(-m * 0.001, k[0], -float(k[1]))
		g.front = Vector3(0, sin(tilt), -cos(tilt))
		g.r = k[3]; g.l = k[3]; g.f = k[4]; g.b = k[5]
		var sh: float = k[6]
		var h: float = 1.0 - absf(sh * 2.0 - 1.0)
		var w: Array = _weights([[bones[side + "_shin"], maxf(0.0, sh * 2.0 - 1.0)], [joints[side + "_foot"], h],
			[bones[side + "_foot"], maxf(0.0, 1.0 - sh * 2.0)]])
		g.bones = w[0]; g.weights = w[1]
		rings.append(g)
	_loft(buf, _finer(rings, 1), 16, 0.0, [], Color.BLACK)


# --------------------------------------------------------------------------- the head

## Surface 0: skin (head space, so the cuts and the blood find their place on it). 1: hair, brows, eyes, mouth.
static func head(look: int) -> ArrayMesh:
	look = posmod(look, LOOKS.size())
	if _heads.has(look):
		return _heads[look]
	var skin: Buf = Buf.new()
	var face: Buf = Buf.new()
	var style: Dictionary = LOOKS[look]
	var rows: Array = []
	for i: int in 35:
		var y: float = lerpf(-0.128, 0.135, float(i) / 34.0)
		y = lerpf(y, 0.0035 - 0.1315 * cos(PI * float(i) / 34.0), 0.35) # closer together at the chin and the crown
		var row: PackedVector3Array = PackedVector3Array()
		var k: PackedFloat32Array = _at(HEAD, y)
		for j: int in 38:
			row.append(_head_point(_front_dense(j, 38, 0.5), y, k))
		rows.append(row)
	_skin_rows(skin, rows, Color.WHITE)
	for m: float in [-1.0, 1.0]:
		_ear(skin, m)
		_eye(face, m)
		# Brow: under the brow cuts, so those stay in the open.
		_patch(face, 0.15 * m, 0.60 * m, func(u: float) -> float: return 0.0285 + 0.0085 * sin(u * 2.0),
			func(u: float) -> float: return 0.0036 * (1.0 - 0.55 * u), 0.003, (style["hair"] as Color) * 0.9)
	_patch(face, -0.25, 0.25, func(u: float) -> float: return -0.0560 - 0.0015 * sin(PI * u),
		func(u: float) -> float: return 0.0016 * sin(PI * lerpf(0.1, 0.9, u)), 0.0012, Color(0.28, 0.10, 0.09))
	_hair(face, style)
	var mesh: ArrayMesh = ArrayMesh.new()
	for b: Buf in [skin, face]:
		var arrays: Array = []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = b.v
		arrays[Mesh.ARRAY_NORMAL] = b.n
		arrays[Mesh.ARRAY_COLOR] = b.c
		arrays[Mesh.ARRAY_INDEX] = b.idx
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_heads[look] = mesh
	return mesh


## The head's surface at this angle from the front (+ = his right) and height.
static func _head_point(a: float, y: float, k: PackedFloat32Array = PackedFloat32Array()) -> Vector3:
	if k.is_empty():
		k = _at(HEAD, y)
	var r: float = _round(a, k[0], k[0], k[1], k[2], 2.2)
	r += _forms(HEAD_FORMS, a, y) * smoothstep(0.0, 0.04, r)
	return Vector3(sin(a) * r, y, -cos(a) * r)


static func _hair(buf: Buf, style: Dictionary) -> void:
	var rows: Array = []
	for i: int in 10:
		var v: float = float(i) / 9.0
		var row: PackedVector3Array = PackedVector3Array()
		for j: int in 32:
			var a: float = _front_dense(j, 32, 0.2)
			var side: float = absf(a)
			# Hairline: forehead, temples, down in front of the ear, round it, down to the nape.
			var line: float = lerpf(0.082, 0.070, smoothstep(0.0, 0.55, side))
			line = lerpf(line, 0.012, smoothstep(0.85, 1.25, side))
			line = lerpf(line, 0.034, smoothstep(1.32, 1.55, side))
			line = lerpf(line, -0.045, smoothstep(1.75, 2.4, side))
			var y: float = lerpf(line, 0.1349, 1.0 - pow(1.0 - v, 1.5))
			var p: Vector3 = _head_point(a, y)
			var top: float = smoothstep(0.075, 0.115, y)
			var thick: float = lerpf(0.0035, float(style["top"]), top) \
				+ float(style["quiff"]) * smoothstep(0.08, 0.12, y) * smoothstep(0.03, -0.07, p.z)
			thick = lerpf(-0.002, thick, smoothstep(0.0, 0.16, v))
			row.append(p + (p - Vector3(0, 0.02, 0)).normalized() * thick)
		rows.append(row)
	_skin_rows(buf, rows, style["hair"])


static func _ear(buf: Buf, m: float) -> void:
	var at: Vector3 = _head_point(1.62 * m, 0.002)
	var tilt: Basis = Basis(Vector3.RIGHT, -0.18) * Basis(Vector3.UP, 0.35 * m)
	var rows: Array = []
	for i: int in 7:
		var th: float = PI * float(i) / 6.0
		var row: PackedVector3Array = PackedVector3Array()
		for j: int in 10:
			var a: float = TAU * float(j) / 10.0
			var wide: float = lerpf(0.012, 0.018, 0.5 - 0.5 * cos(th)) # the lobe is narrower than the top
			row.append(at + tilt * Vector3(sin(th) * cos(a) * 0.010, -cos(th) * 0.030, sin(th) * sin(a) * wide))
		rows.append(row)
	_skin_rows(buf, rows, Color.WHITE)


static func _eye(buf: Buf, m: float) -> void:
	var white: Color = Color(0.92, 0.90, 0.87)
	var dark: Color = Color(0.09, 0.06, 0.05)
	for ring: Array in [[0.0, 0.5, dark], [0.5, 1.0, white]]:
		var rows: Array = []
		for i: int in 4:
			var q: float = lerpf(ring[0], ring[1], float(i) / 3.0)
			var row: PackedVector3Array = PackedVector3Array()
			for j: int in 14:
				var an: float = TAU * float(j) / 14.0
				var high: float = minf(sin(an) * 0.0105 * q, 0.0060) # the lid lies across the top
				var wide: float = cos(an) * q * lerpf(0.0105, 0.0145, float(ring[1]) - 0.5 + 0.5 * q)
				var p: Vector3 = _head_point(0.375 * m + wide / 0.088, 0.0150 + high * 0.8)
				row.append(p + Vector3(p.x, 0, p.z).normalized() * (0.0042 * (1.0 - q * q) - 0.0004))
			rows.append(row)
		_skin_rows(buf, rows, ring[2], Vector3(0, 0.015, 0))


## A thin raised strip on the face from angle `a0` to `a1`; `y` and `half` give its height and half-width (u 0..1).
static func _patch(buf: Buf, a0: float, a1: float, y: Callable, half: Callable, lift: float, color: Color) -> void:
	var rows: Array = []
	for i: int in 9:
		var u: float = float(i) / 8.0
		var a: float = lerpf(a0, a1, u)
		var row: PackedVector3Array = PackedVector3Array()
		for j: int in 6: # over the front, back under the skin
			var an: float = TAU * float(j) / 6.0
			var p: Vector3 = _head_point(a, float(y.call(u)) + sin(an) * float(half.call(u)))
			row.append(p + Vector3(p.x, 0, p.z).normalized() * cos(an) * lift * minf(1.0, minf(u, 1.0 - u) * 8.0 + 0.1))
		rows.append(row)
	_skin_rows(buf, rows, color)


# --------------------------------------------------------------------------- rings

static func _trunk_ring(keys: Array, y: float, bones: Dictionary, joints: Dictionary) -> Ring:
	var k: PackedFloat32Array = _at(keys, y)
	var g: Ring = Ring.new()
	g.o = Vector3(0, y, 0)
	g.at = y
	g.r = k[0]; g.l = k[0]; g.f = k[1]; g.b = k[2]
	# The waist twists between hips and ribs, the neck bends at its base.
	var waist: float = smoothstep(0.99, 1.12, y)
	var ribs: float = smoothstep(1.12, 1.25, y)
	var neck: float = smoothstep(1.415, 1.485, y)
	var up: float = smoothstep(1.485, 1.545, y)
	var w: Array
	if y < 1.12:
		w = _weights([[bones["pelvis"], 1.0 - waist], [joints["chest"], waist]])
	elif y < 1.35:
		w = _weights([[joints["chest"], 1.0 - ribs], [bones["chest"], ribs]])
	else:
		w = _weights([[bones["chest"], 1.0 - neck], [joints["neck"], neck - up], [bones["neck"], up]])
	g.bones = w[0]; g.weights = w[1]
	return g


## `m` 1 = his right limb, -1 = the left one, mirrored.
static func _limb_ring(keys: Array, t: float, top: Vector3, m: float, w: Array) -> Ring:
	var k: PackedFloat32Array = _at(keys, t)
	var g: Ring = Ring.new()
	g.o = top + Vector3.DOWN * t
	g.at = t
	g.r = k[0] if m > 0.0 else k[1]
	g.l = k[1] if m > 0.0 else k[0]
	g.f = k[2]; g.b = k[3]
	g.bones = w[0]; g.weights = w[1]
	return g


## The shoulder end is a ball round the joint, set into the trunk: it looks the same however the arm turns.
static func _arm_weights(side: String, t: float, bones: Dictionary, joints: Dictionary) -> Array:
	var el: float = 1.0 - smoothstep(0.0, 0.1, absf(t - UPPER))
	return _weights([[joints[side + "_fore"], el], [bones[side + ("_upper" if t < UPPER else "_fore")], 1.0 - el]])


static func _leg_weights(side: String, t: float, bones: Dictionary, joints: Dictionary) -> Array:
	if t < 0.2: # the top turns half as far as the leg, inside the seat of the shorts
		var hp: float = 1.0 - smoothstep(-0.04, 0.2, t)
		return _weights([[joints[side + "_thigh"], hp], [bones[side + "_thigh"], 1.0 - hp]])
	var kn: float = 1.0 - smoothstep(0.0, 0.125, absf(t - THIGH))
	var an: float = 1.0 - smoothstep(0.0, 0.06, absf(t - THIGH - SHIN))
	var part: String = "_thigh" if t < THIGH else ("_shin" if t < THIGH + SHIN else "_foot")
	return _weights([[joints[side + "_shin"], kn], [joints[side + "_foot"], an], [bones[side + part], 1.0 - an - kn]])


static func _weights(pairs: Array) -> Array:
	var b: PackedInt32Array = PackedInt32Array([0, 0, 0, 0])
	var w: PackedFloat32Array = PackedFloat32Array([0, 0, 0, 0])
	for i: int in pairs.size():
		b[i] = pairs[i][0]
		w[i] = pairs[i][1]
	return [b, w]


static func _grow(g: Ring, by: float) -> void:
	g.r += by; g.l += by; g.f += by; g.b += by


## Puts `n` - 1 smooth rings between each two (bones as the nearer one: use where neighbours share them).
static func _finer(rings: Array[Ring], n: int) -> Array[Ring]:
	var out: Array[Ring] = []
	for i: int in rings.size() - 1:
		var a: Ring = rings[i]
		var b: Ring = rings[i + 1]
		var a0: Ring = rings[maxi(0, i - 1)]
		var b1: Ring = rings[mini(rings.size() - 1, i + 2)]
		for k: int in n:
			var t: float = float(k) / float(n)
			var g: Ring = Ring.new()
			g.o = a.o.cubic_interpolate(b.o, a0.o, b1.o, t)
			g.at = lerpf(a.at, b.at, t)
			g.side = a.side
			g.front = a.front.lerp(b.front, t).normalized()
			g.r = cubic_interpolate(a.r, b.r, a0.r, b1.r, t)
			g.l = cubic_interpolate(a.l, b.l, a0.l, b1.l, t)
			g.f = cubic_interpolate(a.f, b.f, a0.f, b1.f, t)
			g.b = cubic_interpolate(a.b, b.b, a0.b, b1.b, t)
			var w: Array = _mix(a, b, t)
			g.bones = w[0]; g.weights = w[1]
			out.append(g)
	out.append(rings[rings.size() - 1])
	return out


## The weights between two rings: every bone either of them hangs on (never more than four here).
static func _mix(a: Ring, b: Ring, t: float) -> Array:
	var sum: Dictionary = {}
	for i: int in 4:
		if a.weights[i] > 0.0:
			sum[a.bones[i]] = float(sum.get(a.bones[i], 0.0)) + a.weights[i] * (1.0 - t)
		if b.weights[i] > 0.0:
			sum[b.bones[i]] = float(sum.get(b.bones[i], 0.0)) + b.weights[i] * t
	var pairs: Array = []
	for k: int in sum:
		pairs.append([k, sum[k]])
	return _weights(pairs)


# --------------------------------------------------------------------------- skinning rings into a surface

## Joins the rings into a skin. Returns the first vertex it added.
static func _loft(buf: Buf, rings: Array[Ring], segs: int, dense: float = 0.0, forms: Array = [], color: Color = Color.WHITE) -> int:
	var from: int = buf.v.size()
	var rows: Array = []
	var angles: PackedFloat32Array = PackedFloat32Array()
	for j: int in segs:
		angles.append(_front_dense(j, segs, dense))
	for g: Ring in rings:
		var row: PackedVector3Array = PackedVector3Array()
		for a: float in angles:
			var r: float = _round(a, g.r, g.l, g.f, g.b, 2.15)
			if not forms.is_empty():
				r += _forms(forms, a, g.at)
			row.append(g.o + (g.side * sin(a) + g.front * cos(a)) * r)
			buf.bones.append_array(g.bones)
			buf.weights.append_array(g.weights)
		rows.append(row)
	_skin_rows(buf, rows, color)
	return from


## Rows of points -> triangles with smooth normals, turned to face away from `inside` (default: the middle of each row).
static func _skin_rows(buf: Buf, rows: Array, color: Color, inside: Vector3 = Vector3.INF) -> void:
	var base: int = buf.v.size()
	var segs: int = (rows[0] as PackedVector3Array).size()
	var n: PackedVector3Array = PackedVector3Array()
	n.resize(rows.size() * segs)
	var v: PackedVector3Array = PackedVector3Array()
	for row: PackedVector3Array in rows:
		v.append_array(row)
	for i: int in rows.size() - 1:
		for j: int in segs:
			var a0: int = i * segs + j
			var a1: int = i * segs + (j + 1) % segs
			var b0: int = a0 + segs
			var b1: int = a1 + segs
			# The whole quad at once: fine for shading, half the work.
			var fn: Vector3 = (v[b1] - v[a0]).cross(v[a1] - v[b0])
			n[a0] += fn; n[a1] += fn; n[b0] += fn; n[b1] += fn
	var out: float = 0.0
	for i: int in rows.size():
		var mid: Vector3 = inside
		if inside == Vector3.INF:
			mid = Vector3.ZERO
			for j: int in segs:
				mid += v[i * segs + j]
			mid /= float(segs)
		for j: int in segs:
			out += n[i * segs + j].dot(v[i * segs + j] - mid)
	var turn: float = 1.0 if out >= 0.0 else -1.0
	for i: int in rows.size() - 1:
		for j: int in segs:
			var a0: int = base + i * segs + j
			var a1: int = base + i * segs + (j + 1) % segs
			var b0: int = a0 + segs
			var b1: int = a1 + segs
			if turn > 0.0: # Godot's front faces are clockwise: outward = (c - a) x (b - a)
				buf.idx.append_array(PackedInt32Array([a0, a1, b0, a1, b1, b0]))
			else:
				buf.idx.append_array(PackedInt32Array([a0, b0, a1, a1, b0, b1]))
	for i: int in n.size():
		var away: Vector3 = n[i] * turn
		n[i] = away.normalized() if away.length_squared() > 1e-20 else Vector3.UP
		buf.c.append(color)
	buf.v.append_array(v)
	buf.n.append_array(n)


## Angle of vertex j (0 = front), packed closer together at the front by `dense` 0..1.
static func _front_dense(j: int, segs: int, dense: float) -> float:
	var a: float = TAU * float(j) / float(segs)
	if a > PI:
		a -= TAU
	return a - sin(a) * dense


## Radius at angle `a` of an oval with its own half width each way (`p` 2 = ellipse, more = squarer).
static func _round(a: float, r: float, l: float, f: float, b: float, p: float) -> float:
	var s: float = sin(a)
	var c: float = cos(a)
	return pow(pow(absf(s) / (r if s >= 0.0 else l), p) + pow(absf(c) / (f if c >= 0.0 else b), p), -1.0 / p)


static func _forms(forms: Array, a: float, y: float) -> float:
	var out: float = 0.0
	for k: Array in forms:
		var dy: float = (y - float(k[1])) / float(k[3])
		if absf(dy) > 3.0:
			continue
		var da: float = (absf(a) - float(k[0])) / float(k[2])
		if absf(da) > 3.0:
			continue
		out += float(k[4]) * exp(-0.5 * (da * da + dy * dy))
	return out


## The values of the keys at `x`, smoothly in between.
static func _at(keys: Array, x: float) -> PackedFloat32Array:
	var last: int = keys.size() - 1
	var up: float = 1.0 if last == 0 or float(keys[last][0]) > float(keys[0][0]) else -1.0
	var i: int = 0
	while i < last - 1 and (x - float(keys[i + 1][0])) * up > 0.0:
		i += 1
	var k0: Array = keys[i]
	var k1: Array = keys[mini(i + 1, last)]
	var pre: Array = keys[maxi(i - 1, 0)]
	var post: Array = keys[mini(i + 2, last)]
	var out: PackedFloat32Array = PackedFloat32Array()
	var span: float = float(k1[0]) - float(k0[0])
	var t: float = clampf((x - float(k0[0])) / span, 0.0, 1.0) if span != 0.0 else 0.0
	for c: int in range(1, k0.size()):
		var v: float = float(k0[c])
		if span != 0.0:
			# Slopes at both ends from the keys either side (flat where it turns round, so nothing overshoots).
			var mid: float = (float(k1[c]) - v) / span
			var s0: float = _slope(mid, (v - float(pre[c])) / (float(k0[0]) - float(pre[0])) if i > 0 else mid)
			var s1: float = _slope(mid, (float(post[c]) - float(k1[c])) / (float(post[0]) - float(k1[0])) if i + 2 <= last else mid)
			var t2: float = t * t
			var t3: float = t2 * t
			v = (2.0 * t3 - 3.0 * t2 + 1.0) * v + (t3 - 2.0 * t2 + t) * span * s0 \
				+ (3.0 * t2 - 2.0 * t3) * float(k1[c]) + (t3 - t2) * span * s1
		out.append(v)
	return out


static func _slope(a: float, b: float) -> float:
	return 0.0 if a * b <= 0.0 else 2.0 * a * b / (a + b)


static func _arrays(b: Buf) -> Array:
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = b.v
	arrays[Mesh.ARRAY_NORMAL] = b.n
	arrays[Mesh.ARRAY_TEX_UV] = b.uv
	arrays[Mesh.ARRAY_TEX_UV2] = b.uv2
	arrays[Mesh.ARRAY_BONES] = b.bones
	arrays[Mesh.ARRAY_WEIGHTS] = b.weights
	arrays[Mesh.ARRAY_INDEX] = b.idx
	return arrays
