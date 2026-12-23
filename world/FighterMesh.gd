extends RefCounted
## The shape of the temporary fighter (placeholder art), made in code: no asset files.
##
## Only geometry lives here. HumanBody.gd hangs it on the rig, and nothing else knows about it, so a real
## character model replaces this file (and HumanBody.build) without touching the rig or the fight.
##
## Everything is drawn in one straight REST pose: standing at the origin facing -Z, legs straight down, arms
## held out from the sides (his right = +X). Each limb is one continuous tube, a list of rings with their own
## width / front / back. The arms are joined into openings in the trunk and the legs of the shorts into its seat
## point by point, so there is no line where they meet. Built once per look and shared.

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
const RELIEF: float = 1.3         # how deep the muscles are cut (1 = as listed below)
const TRUNK_SEGS: int = 36        # points round the trunk (the two pieces must match)

# ---- outlines, metres. Trunk: [height, half width, front, back].
const TORSO: Array = [
	[0.92, 0.150, 0.100, 0.106], [0.99, 0.149, 0.101, 0.102], [1.05, 0.149, 0.105, 0.100], [1.12, 0.158, 0.113, 0.105],
	[1.19, 0.179, 0.123, 0.120], [1.26, 0.201, 0.130, 0.131], [1.31, 0.212, 0.131, 0.135], [1.355, 0.210, 0.123, 0.131],
	[1.39, 0.193, 0.107, 0.123], [1.418, 0.160, 0.088, 0.110], [1.442, 0.124, 0.075, 0.097], [1.465, 0.095, 0.066, 0.083],
	[1.49, 0.073, 0.061, 0.071], [1.52, 0.064, 0.058, 0.064], [1.58, 0.060, 0.055, 0.060]]
const NECK_FROM: float = 1.46    # blood region: neck above this, chest below
const CHEST_TOP: float = 0.236   # ...where the chest's own blood map ends (chest space)
## Muscles and hollows: [angle from the front, height, spread (rad), spread (m), out (m)]; mirrored when angle > 0.
const TORSO_FORMS: Array = [
	[0.52, 1.312, 0.36, 0.036, 0.021], [0.55, 1.246, 0.42, 0.012, -0.009], [0.0, 1.30, 0.10, 0.055, -0.011],          # chest
	[0.0, 1.11, 0.075, 0.085, -0.009], [0.22, 1.200, 0.13, 0.016, 0.0085], [0.21, 1.143, 0.13, 0.016, 0.0095],        # stomach
	[0.20, 1.085, 0.13, 0.018, 0.009], [0.21, 1.171, 0.17, 0.009, -0.003], [0.21, 1.114, 0.17, 0.009, -0.003],
	[0.60, 1.11, 0.1, 0.07, -0.007], [1.05, 1.07, 0.3, 0.05, 0.006], [0.55, 1.015, 0.12, 0.03, -0.005],               # sides
	[1.02, 1.225, 0.14, 0.013, 0.005], [1.08, 1.185, 0.14, 0.013, 0.005], [1.12, 1.145, 0.14, 0.013, 0.004],          # ribs
	[0.75, 1.418, 0.4, 0.010, 0.006], [1.95, 1.26, 0.35, 0.07, 0.014], [PI, 1.2, 0.16, 0.17, -0.017],                 # collarbone, lats, spine
	[2.50, 1.335, 0.28, 0.045, 0.013], [2.60, 1.262, 0.3, 0.014, -0.005], [2.75, 1.08, 0.2, 0.07, 0.009]]             # shoulder blades, low back
## Shoulder: the arm is joined into an opening in the side of the trunk (rows and columns of the trunk's points).
const ARM_OUT: float = 1.05      # how far the arms are held out from straight down at rest (rad)
const HOLE_ROWS: Array = [27, 34]
const HOLE_COLS: Array = [8, 13]
const ARM_SEGS: int = 24         # = points round that opening
const ARM_FROM: float = 0.07     # the arm proper starts this far down; the shoulder is in between
const BEND_AT_ARM: float = 0.74  # how much of the shoulder's bend is done by then
const TURN_FROM: float = 0.125   # bend done; the upper arm's own twist is taken up from here...
const TURN_TO: float = 0.215     # ...to here
## Limbs: [distance down the limb, outer side, inner side, front, back].
const ARM: Array = [
	[0.055, 0.070, 0.055, 0.064, 0.064], [0.09, 0.066, 0.052, 0.062, 0.062], [0.13, 0.057, 0.050, 0.061, 0.061],
	[0.18, 0.053, 0.051, 0.064, 0.060], [0.225, 0.050, 0.049, 0.059, 0.055], [0.27, 0.051, 0.050, 0.054, 0.053],
	[0.31, 0.051, 0.050, 0.051, 0.050], [0.345, 0.056, 0.052, 0.052, 0.051], [0.385, 0.056, 0.051, 0.051, 0.048],
	[0.44, 0.046, 0.043, 0.043, 0.040], [0.50, 0.035, 0.035, 0.032, 0.032], [0.565, 0.030, 0.030, 0.027, 0.027],
	[0.58, 0.002, 0.002, 0.002, 0.002]]
## Muscles of a limb: [angle from the front (+ = its outer side), distance down it, spread (rad), spread (m), out (m)].
const ARM_FORMS: Array = [
	[1.57, 0.085, 0.45, 0.03, 0.004], [0.55, 0.115, 0.35, 0.016, -0.006], [2.45, 0.105, 0.35, 0.016, -0.005], # deltoid and its edge
	[0.0, 0.190, 0.48, 0.040, 0.008], [1.5, 0.200, 0.22, 0.045, -0.006], [-1.5, 0.190, 0.24, 0.050, -0.006],  # biceps, grooves
	[2.45, 0.160, 0.36, 0.036, 0.007], [-2.5, 0.170, 0.38, 0.040, 0.006], [PI, 0.245, 0.35, 0.028, -0.004],   # triceps
	[PI, 0.312, 0.35, 0.016, 0.006], [1.6, 0.305, 0.3, 0.018, 0.003], [-1.6, 0.305, 0.3, 0.018, 0.004], [0.95, 0.350, 0.4, 0.036, 0.006], [-0.95, 0.375, 0.45, 0.040, 0.005],   # elbow, forearm
	[0.05, 0.385, 0.2, 0.045, -0.004], [2.3, 0.380, 0.25, 0.05, -0.003]]
const LEG: Array = [ # the back runs almost straight from the hamstrings into the calf, no notch behind the knee
	[0.10, 0.098, 0.091, 0.100, 0.098], [0.18, 0.098, 0.090, 0.102, 0.096], [0.27, 0.092, 0.086, 0.097, 0.090],
	[0.35, 0.082, 0.079, 0.086, 0.083], [0.41, 0.072, 0.072, 0.074, 0.077], [0.45, 0.067, 0.068, 0.071, 0.073],
	[0.485, 0.064, 0.064, 0.065, 0.071], [0.53, 0.063, 0.063, 0.056, 0.069], [0.585, 0.062, 0.062, 0.050, 0.072],
	[0.64, 0.057, 0.057, 0.046, 0.072], [0.71, 0.045, 0.046, 0.041, 0.054], [0.785, 0.035, 0.035, 0.037, 0.038],
	[0.81, 0.026, 0.026, 0.028, 0.029]] # ...and under the ankle support
const LEG_FORMS: Array = [
	[0.0, 0.26, 0.28, 0.07, 0.004], [0.85, 0.32, 0.34, 0.055, 0.006], [-0.70, 0.385, 0.34, 0.027, 0.009],    # thigh, front
	[0.40, 0.35, 0.15, 0.045, -0.004], [-0.30, 0.35, 0.15, 0.045, -0.004], [1.6, 0.31, 0.2, 0.08, -0.006],
	[2.65, 0.28, 0.32, 0.06, 0.005], [-2.65, 0.28, 0.32, 0.06, 0.005], [PI, 0.34, 0.18, 0.05, -0.005],       # thigh, back
	[0.0, 0.447, 0.42, 0.020, 0.006], [0.95, 0.455, 0.26, 0.020, -0.003], [-0.95, 0.460, 0.26, 0.020, -0.003], [0.0, 0.488, 0.3, 0.012, -0.002], # knee
	[-2.45, 0.605, 0.38, 0.050, 0.007], [2.45, 0.590, 0.36, 0.045, 0.006], [PI, 0.625, 0.15, 0.040, -0.004], # calf
	[0.55, 0.570, 0.28, 0.06, 0.004], [-0.2, 0.60, 0.16, 0.08, 0.003], [1.3, 0.59, 0.2, 0.06, -0.003]]       # shin
## Shorts, seat: [height, half width, front, back]. Legs: like LEG, down to the hem.
const SEAT: Array = [
	[1.008, 0.145, 0.098, 0.098], [1.012, 0.151, 0.103, 0.103], [1.005, 0.153, 0.105, 0.105], [0.97, 0.157, 0.108, 0.112],
	[0.93, 0.174, 0.115, 0.130], [0.895, 0.186, 0.117, 0.143], [0.865, 0.192, 0.116, 0.146]]
const SHORT_LEG: Array = [[0.15, 0.108, 0.101, 0.116, 0.114], [0.19, 0.113, 0.103, 0.118, 0.112], [0.235, 0.117, 0.105, 0.120, 0.113]]
const LEG_FROM: float = 0.15     # the legs of the shorts split from the seat at its last ring and are round from here
const CREASE_AT: Array = [-0.09, -0.015, 0.03, 0.125] # how far below the hip joint its fold begins, is full, ends
const CROTCH_Y: float = 0.758
const SEAT_SEGS: int = 32
const CROTCH: int = 5            # points under the crotch, shared by both legs
const CROOK_REACH: Dictionary = {"fore": 0.085, "shin": 0.125} # how far up and down the limb the crook of an elbow / knee fills out
const HEM: float = 0.235
const SKIN_IN: float = 0.014     # under the shorts the thigh is this much thinner: it came through the cloth above the hem
const BAND_FROM: float = 0.972   # waistband, down to here
## Foot, along the sole toward the toes (the ankle support covers the heel): [distance, half width, height, lift off the sole].
const FOOT_FORM: Array = [
	[0.0, 0.002, 0.004, 0.022], [0.005, 0.018, 0.026, 0.014], [0.018, 0.030, 0.038, 0.009], [0.030, 0.037, 0.045, 0.005], [0.068, 0.047, 0.044, 0.0],
	[0.092, 0.048, 0.038, 0.0], [0.108, 0.044, 0.033, 0.0], [0.119, 0.033, 0.026, 0.001], [0.126, 0.001, 0.002, 0.010]]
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
		var lift: Basis = Basis(Vector3.BACK, ARM_OUT * float(s[1]))
		for part: String in [s[0] + "_upper", s[0] + "_fore"]:
			var xf: Transform3D = out[part]
			out[part] = Transform3D(lift * xf.basis, sh + lift * (xf.origin - sh))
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
	for i: int in 38: # 7 wider steps past the arm openings
		var y: float = lerpf(0.94, 1.28, float(i) / 27.0) if i <= 27 else (lerpf(1.28, 1.42, float(i - 27) / 7.0) if i <= 34 else lerpf(1.42, NECK_FROM, float(i - 34) / 3.0))
		low.append(_trunk_ring(TORSO, y, bones, joints))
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
	_open_arms(skin, from, bones, joints)
	# ---- shorts and the waistband over them
	_shorts(shorts, trim, bones, joints)
	var band: Array[Ring] = []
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
		var hip: Vector3 = HIP * Vector3(m, 1, 1)
		_arm(skin, from, side, m, bones, joints)
		var rings: Array[Ring] = []
		for i: int in 33:
			var t: float = lerpf(0.16, 0.81, float(i) / 32.0)
			var ring: Ring = _limb_ring(LEG, t, hip, m, _leg_weights(side, t, bones, joints))
			_grow(ring, -SKIN_IN * (1.0 - smoothstep(HEM - 0.04, HEM - 0.004, t)))
			rings.append(ring)
		_crook(legs, _loft(legs, rings, 22, 0.0, LEG_FORMS, Color.WHITE, m), hip + Vector3.DOWN * THIGH, Vector3.DOWN, Vector3.BACK,
			joints[side + "_shin"], joints[side + "_shin_crook"], CROOK_REACH["shin"])
		_foot(legs, side, m, rest, bones)
		_ankle(trim, side, m, hip, bones, joints)
	for b: Buf in [skin, shorts, legs, trim]: # no blood map on these (UV2.y 0)
		while b.uv.size() < b.v.size():
			b.uv.append(Vector2.ZERO)
			b.uv2.append(Vector2.ZERO)
	return [skin, shorts, legs, trim]


## Cuts the arm openings in the trunk (its points start at `from`) and lets the skin round them give with the arm.
static func _open_arms(buf: Buf, from: int, bones: Dictionary, joints: Dictionary) -> void:
	var idx: PackedInt32Array = PackedInt32Array()
	var quad: int = 0
	for k: int in range(0, buf.idx.size(), 6): # the trunk is the first thing in the buffer, six indices a quad
		var row: int = quad / TRUNK_SEGS
		var col: int = quad % TRUNK_SEGS
		quad += 1
		if row >= HOLE_ROWS[0] and row < HOLE_ROWS[1]:
			if col >= HOLE_COLS[0] and col < HOLE_COLS[1] or TRUNK_SEGS - 1 - col >= HOLE_COLS[0] and TRUNK_SEGS - 1 - col < HOLE_COLS[1]:
				continue
		idx.append_array(buf.idx.slice(k, k + 6))
	buf.idx = idx
	for i: int in range(from, from + (HOLE_ROWS[1] + 3) * TRUNK_SEGS): # not the last row: the neck joins on there
		var p: Vector3 = buf.v[i]
		var give: float = 0.48 * (1.0 - smoothstep(0.07, 0.20, (Vector3(absf(p.x), p.y, p.z) - SHOULDER).length())) * (1.0 - smoothstep(1.41, NECK_FROM, p.y))
		if give > 0.0:
			for k: int in 4:
				buf.weights[i * 4 + k] *= 1.0 - give
			buf.bones[i * 4 + 3] = joints["lead_turn" if p.x < 0.0 else "rear_turn"][0]
			buf.weights[i * 4 + 3] = give


## The points round the right arm's opening, in the order the arm's own rings run (from the front, over the top).
static func _opening(left: bool) -> PackedInt32Array:
	var r0: int = HOLE_ROWS[0]
	var r1: int = HOLE_ROWS[1]
	var c0: int = HOLE_COLS[0]
	var c1: int = HOLE_COLS[1]
	var at: Array = []
	for r: int in range((r0 + r1) / 2 + 1, r1): at.append([r, c0])
	for c: int in range(c0, c1): at.append([r1, c])
	for r: int in range(r1, r0, -1): at.append([r, c1])
	for c: int in range(c1, c0, -1): at.append([r0, c])
	for r: int in range(r0, (r0 + r1) / 2 + 1): at.append([r, c0])
	var out: PackedInt32Array = PackedInt32Array()
	for k: Array in at:
		out.append(int(k[0]) * TRUNK_SEGS + (TRUNK_SEGS - int(k[1]) if left else int(k[1])))
	return out


## An arm, joined to the trunk's opening. Drawn as the right one; the left is its mirror image.
static func _arm(buf: Buf, from: int, side: String, m: float, bones: Dictionary, joints: Dictionary) -> void:
	var mirror: Vector3 = Vector3(m, 1, 1)
	var lift: Basis = Basis(Vector3.BACK, ARM_OUT)
	var edge: PackedInt32Array = _opening(m < 0.0)
	var turn: Array = joints[side + "_turn"]
	var arm: Array = []
	var arm_w: Array = []
	for i: int in 27:
		var t: float = lerpf(ARM_FROM, 0.58, float(i) / 26.0)
		var w: Array = _arm_weights(side, t, bones, joints)
		var g: Ring = _limb_ring(ARM, t, SHOULDER, 1.0, w)
		var row: PackedVector3Array = PackedVector3Array()
		for j: int in ARM_SEGS:
			var a: float = wrapf(TAU * (float(j) + 0.5) / float(ARM_SEGS), -PI, PI)
			var r: float = _round(a, g.r, g.l, g.f, g.b, 2.15) + _forms(ARM_FORMS, a, t, 1.0) * RELIEF
			row.append(SHOULDER + lift * (g.o + (g.side * sin(a) + g.front * cos(a)) * r - SHOULDER))
		arm.append(row)
		arm_w.append(w)
	var mid: Vector3 = Vector3.ZERO
	for k: int in edge:
		mid += buf.v[from + k] * mirror / float(edge.size())
	var rows: Array = []
	var weights: Array = [] # per row: one [bones, weights] for all its points, or one each
	for i: int in 6:
		var u: float = float(i) / 6.0
		var row: PackedVector3Array = PackedVector3Array()
		var row_w: Array = []
		for j: int in ARM_SEGS:
			var at: int = from + edge[j]
			var p: Vector3 = buf.v[at] * mirror
			var n: Vector3 = buf.n[at] * mirror
			var to: Vector3 = arm[0][j]
			var way: float = (to - p).length()
			var off: Vector3 = mid - p # leaves along the trunk's surface, arrives along the arm
			off = (off - n * off.dot(n)).normalized() * way * 0.85
			row.append(_curve(p, off, to, lift * Vector3.DOWN * way * 0.9, u))
			if i == 0:
				row_w.append([buf.bones.slice(at * 4, at * 4 + 4), buf.weights.slice(at * 4, at * 4 + 4)])
			else:
				row_w.append(_along([bones["chest"], turn[0], turn[1], turn[2]], lerpf(buf.weights[at * 4 + 3] / 3.0, BEND_AT_ARM, u)))
		rows.append(row)
		weights.append(row_w)
	rows.append_array(arm)
	weights.append_array(arm_w)
	var first: int = _rows(buf, rows, weights, mirror)
	_crook(buf, first, (SHOULDER + lift * Vector3.DOWN * UPPER) * mirror, lift * Vector3.DOWN * mirror, Vector3.FORWARD,
		joints[side + "_fore"], joints[side + "_fore_crook"], CROOK_REACH["fore"])
	for j: int in ARM_SEGS: # the same light on both sides of the join
		buf.n[first + j] = buf.n[from + edge[j]]


## The inside of an elbow or the back of a knee (`inner`): the skin there hangs on a helper that moves out as the
## joint folds, so the two muscles meet in a crease instead of leaving a hole between them.
static func _crook(buf: Buf, from: int, at: Vector3, down: Vector3, inner: Vector3, joint: int, crook: int, reach: float) -> void:
	for i: int in range(from, buf.v.size()):
		var off: Vector3 = buf.v[i] - at
		var along: float = off.dot(down)
		if absf(along) > reach:
			continue
		off -= down * along
		var share: float = smoothstep(0.0, 0.8, off.normalized().dot(inner)) * (1.0 - smoothstep(reach * 0.1, reach, absf(along)))
		var has: int = -1
		var free: int = -1
		for k: int in 4:
			if buf.weights[i * 4 + k] <= 0.0:
				free = k if free < 0 else free
			elif buf.bones[i * 4 + k] == joint:
				has = k
		if has >= 0 and free >= 0 and share > 0.0:
			buf.bones[i * 4 + free] = crook
			buf.weights[i * 4 + free] = buf.weights[i * 4 + has] * share
			buf.weights[i * 4 + has] *= 1.0 - share


## The shorts: one piece of cloth from the waist to both hems, then turned in so you never see through it.
static func _shorts(buf: Buf, trim: Buf, bones: Dictionary, joints: Dictionary) -> void:
	var seat: Array[Ring] = []
	for k: Array in SEAT:
		seat.append(_trunk_ring([k], k[0], bones, joints))
	seat = _finer(seat, 2)
	var rows: Array = []
	var weights: Array = []
	for g: Ring in seat:
		var row: PackedVector3Array = PackedVector3Array()
		var row_w: Array = []
		for j: int in SEAT_SEGS:
			var a: float = _front_dense(j, SEAT_SEGS, 0.0)
			var p: Vector3 = g.o + (Vector3.RIGHT * sin(a) + Vector3.FORWARD * cos(a)) * _round(a, g.r, g.l, g.f, g.b, 2.15)
			row.append(p)
			row_w.append(_cloth_weights("lead" if p.x < 0.0 else "rear", p, bones, joints))
		rows.append(row)
		weights.append(row_w)
	_rows(buf, rows, weights, Vector3.ONE)
	var last: PackedVector3Array = rows[rows.size() - 1]
	var above: PackedVector3Array = rows[rows.size() - 2]
	# Right leg's first row: his right half of that ring, then back to the front under the crotch.
	var half: int = SEAT_SEGS / 2
	var top: PackedVector3Array = PackedVector3Array()
	var off: PackedVector3Array = PackedVector3Array()
	var angle: PackedFloat32Array = PackedFloat32Array()
	for j: int in half + 1:
		top.append(last[j])
		off.append((last[j] - above[j]).normalized())
		angle.append(lerpf(-0.85, PI + 0.85, float(j) / float(half)))
	for j: int in range(1, CROTCH + 1):
		var u: float = float(j) / float(CROTCH + 1)
		var deep: float = pow(sin(PI * u), 0.7)
		top.append(Vector3(0, lerpf(last[0].y, CROTCH_Y, deep), lerpf(last[half].z, last[0].z, 0.5 - 0.5 * cos(PI * u))))
		off.append(Vector3(1.0, -0.9, 0).normalized())
		angle.append(lerpf(PI + 0.85, TAU - 0.85, u))
	for s: Array in [["lead", -1.0], ["rear", 1.0]]:
		var side: String = s[0]
		rows = []
		weights = []
		var start: PackedVector3Array = _short_ring(LEG_FROM, 0.0, angle)
		for i: int in 7:
			var u: float = float(i) / 7.0
			var row: PackedVector3Array = PackedVector3Array()
			var row_w: Array = []
			for j: int in top.size():
				var way: float = (start[j] - top[j]).length()
				var p: Vector3 = _curve(top[j], off[j] * way, start[j], Vector3.DOWN * way * 0.9, u)
				row.append(p)
				row_w.append(_cloth_weights(side, p, bones, joints))
			rows.append(row)
			weights.append(row_w)
		for k: Array in [[LEG_FROM, 0.0], [0.18, 0.0], [0.21, 0.0], [HEM, 0.0], [HEM + 0.002, -0.004], [HEM - 0.03, -0.010], [HEM - 0.07, -0.022]]:
			rows.append(_short_ring(k[0], k[1], angle))
			weights.append(_cloth_row(side, rows[rows.size() - 1], bones, joints))
		_rows(buf, rows, weights, Vector3(s[1], 1, 1))
		rows = []
		weights = []
		for k: Array in [[HEM - 0.018, -0.001], [HEM - 0.016, 0.0022], [HEM + 0.003, 0.0025], [HEM + 0.005, -0.003]]:
			rows.append(_short_ring(k[0], k[1], angle))
			weights.append(_cloth_row(side, rows[rows.size() - 1], bones, joints))
		_rows(trim, rows, weights, Vector3(s[1], 1, 1), TRIM)
	_weld(buf)
	_crease(buf, bones, joints)


## The fold between belly and thigh, front and outer side: the cloth there hangs on a helper that moves out as the leg
## comes up (HumanBody._crease). Goes by the place only, so points that share a spot still move together.
static func _crease(buf: Buf, bones: Dictionary, joints: Dictionary) -> void:
	for i: int in buf.v.size():
		var p: Vector3 = buf.v[i]
		var t: float = HIP_Y - p.y
		var side: String = "lead" if p.x < 0.0 else "rear"
		var a: float = atan2(absf(p.x) - HIP.x, -p.z) # round the hip joint: 0 = front, + = outer side
		var share: float = smoothstep(CREASE_AT[0], CREASE_AT[1], t) * (1.0 - smoothstep(CREASE_AT[2], CREASE_AT[3], t)) \
			* smoothstep(-1.2, -0.4, a) * (1.0 - smoothstep(1.6, 2.5, a)) * smoothstep(0.005, 0.085, absf(p.x))
		if share <= 0.001:
			continue
		var sum: Dictionary = {}
		for k: int in 4:
			if buf.weights[i * 4 + k] > 0.0:
				sum[buf.bones[i * 4 + k]] = buf.weights[i * 4 + k] * (1.0 - share)
		if sum.size() == 4: # no room: the other leg's own bone goes in with its joint
			var other: String = "rear" if side == "lead" else "lead"
			sum[joints[other + "_thigh"]] = float(sum.get(joints[other + "_thigh"], 0.0)) + float(sum[bones[other + "_thigh"]])
			sum.erase(bones[other + "_thigh"])
		sum[joints[side + "_thigh_crease"]] = share
		var pairs: Array = []
		for bone: int in sum:
			pairs.append([bone, sum[bone]])
		var w: Array = _weights(pairs)
		for k: int in 4:
			buf.bones[i * 4 + k] = w[0][k]
			buf.weights[i * 4 + k] = w[1][k]


## How the shorts hang between the legs: halfway between both in the middle and under the crotch, with their own leg
## out at the side and down at the hem. Only the place counts, so neighbours never pull apart.
static func _cloth_weights(side: String, p: Vector3, bones: Dictionary, joints: Dictionary) -> Array:
	var t: float = HIP_Y - p.y
	var own: float = lerpf(0.5, 1.0, smoothstep(0.0, 1.0, absf(p.x) / 0.14 + maxf(0.0, CROTCH_Y - p.y) / 0.14))
	var sum: Dictionary = {}
	for part: Array in [[side, own], ["rear" if side == "lead" else "lead", 1.0 - own]]:
		var w: Array = _hip_weights(part[0], t, bones, joints)
		for k: int in 4:
			if w[1][k] * part[1] > 0.0:
				sum[w[0][k]] = float(sum.get(w[0][k], 0.0)) + w[1][k] * part[1]
	var pairs: Array = []
	for bone: int in sum:
		pairs.append([bone, sum[bone]])
	return _weights(pairs)


static func _cloth_row(side: String, row: PackedVector3Array, bones: Dictionary, joints: Dictionary) -> Array:
	var out: Array = []
	for p: Vector3 in row:
		out.append(_cloth_weights(side, p, bones, joints))
	return out


## A ring of the right leg of the shorts, `by` bigger, through these angles.
static func _short_ring(t: float, by: float, angle: PackedFloat32Array) -> PackedVector3Array:
	var g: Ring = _limb_ring(SHORT_LEG, minf(t, HEM), HIP, 1.0, [PackedInt32Array(), PackedFloat32Array()])
	_grow(g, by)
	var row: PackedVector3Array = PackedVector3Array()
	for a: float in angle:
		row.append(HIP + Vector3.DOWN * t + (g.side * sin(a) + g.front * cos(a)) * _round(a, g.r, g.l, g.f, g.b, 2.15))
	return row


## A smooth curve from `a` (leaving along `da`) to `b` (arriving along `db`).
static func _curve(a: Vector3, da: Vector3, b: Vector3, db: Vector3, u: float) -> Vector3:
	var u2: float = u * u
	var u3: float = u2 * u
	return a * (2.0 * u3 - 3.0 * u2 + 1.0) + da * (u3 - 2.0 * u2 + u) + b * (3.0 * u2 - 2.0 * u3) + db * (u3 - u2)


## Rows of points with their weights (one for the row, or one per point) into a surface. Returns the first point.
static func _rows(buf: Buf, rows: Array, weights: Array, mirror: Vector3, color: Color = Color.WHITE) -> int:
	var from: int = buf.v.size()
	var placed: Array = []
	for i: int in rows.size():
		var row: PackedVector3Array = rows[i]
		for j: int in row.size():
			row[j] = row[j] * mirror
			var w: Array = weights[i] if weights[i][0] is PackedInt32Array else weights[i][j]
			buf.bones.append_array(w[0])
			buf.weights.append_array(w[1])
		placed.append(row)
	_skin_rows(buf, placed, color)
	return from


## Points in the same place get the same light, so a join between two pieces can't be seen.
static func _weld(buf: Buf) -> void:
	var sum: Dictionary = {}
	for i: int in buf.v.size():
		var key: Vector3i = Vector3i((buf.v[i] * 20000.0).round())
		sum[key] = (sum.get(key, Vector3.ZERO) as Vector3) + buf.n[i]
	for i: int in buf.v.size():
		var n: Vector3 = sum[Vector3i((buf.v[i] * 20000.0).round())]
		if n.length_squared() > 1e-8:
			buf.n[i] = n.normalized()

static func _foot(buf: Buf, side: String, m: float, rest: Dictionary, bones: Dictionary) -> void:
	var xf: Transform3D = (rest[side + "_foot"] as Transform3D).orthonormalized()
	var w: Array = _weights([[bones[side + "_foot"], 1.0]])
	var rings: Array[Ring] = []
	for i: int in 14:
		var u: float = float(i) / 13.0
		var s: float = lerpf(0.0, 0.126, u - sin(TAU * u) * 0.07) # closer together at the ends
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


## Ankle support: one sleeve from the low shin round the heel to the middle of the foot, toes free. There is no
## skin under the bend, so nothing can come through it however far the foot points.
static func _ankle(buf: Buf, side: String, m: float, hip: Vector3, bones: Dictionary, joints: Dictionary) -> void:
	var a: Vector3 = hip + Vector3.DOWN * (THIGH + SHIN)
	var rings: Array[Ring] = []
	# [middle from the ankle (up, forward), tilt toward the foot 0..1, half width, front / top, back / heel / sole, shin share]
	for k: Array in [[0.108, 0.0, 0.0, 0.033, 0.035, 0.036, 1.0], [0.111, 0.0, 0.0, 0.0405, 0.0425, 0.0435, 1.0],
			[0.080, 0.0, 0.0, 0.0385, 0.041, 0.042, 1.0], [0.048, 0.0, 0.04, 0.039, 0.042, 0.044, 0.86],
			[0.018, 0.002, 0.18, 0.040, 0.044, 0.054, 0.64], [-0.005, 0.010, 0.42, 0.041, 0.045, 0.070, 0.46],
			[-0.019, 0.022, 0.63, 0.0415, 0.046, 0.060, 0.30], [-0.030, 0.038, 0.85, 0.041, 0.042, 0.041, 0.12],
			[-0.036, 0.055, 0.97, 0.041, 0.036, 0.035, 0.0], [-0.040, 0.078, 1.0, 0.0435, 0.032, 0.031, 0.0],
			[-0.041, 0.081, 1.0, 0.038, 0.026, 0.027, 0.0]]:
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
	var smooth: Array[Ring] = [rings[0]]
	smooth.append_array(_finer(rings.slice(1, 10), 2))
	smooth.append(rings[10])
	_loft(buf, smooth, 16, 0.0, [], Color.BLACK)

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


static func _arm_weights(side: String, t: float, bones: Dictionary, joints: Dictionary) -> Array:
	var turn: Array = joints[side + "_turn"]
	if t < TURN_FROM:
		return _along([bones["chest"], turn[0], turn[1], turn[2]], lerpf(BEND_AT_ARM, 1.0, (t - ARM_FROM) / (TURN_FROM - ARM_FROM)))
	if t < TURN_TO:
		return _along((joints[side + "_turn"] as Array).slice(2) + [bones[side + "_upper"]], (t - TURN_FROM) / (TURN_TO - TURN_FROM))
	var el: float = 1.0 - smoothstep(0.0, 0.1, absf(t - UPPER))
	return _weights([[joints[side + "_fore"], el], [bones[side + ("_upper" if t < UPPER else "_fore")], 1.0 - el]])

## From the hips to the leg over the hip joint.
static func _hip_weights(side: String, t: float, bones: Dictionary, joints: Dictionary) -> Array:
	return _along([bones["pelvis"], joints[side + "_thigh"], bones[side + "_thigh"]], smoothstep(-0.06, 0.2, t))


static func _leg_weights(side: String, t: float, bones: Dictionary, joints: Dictionary) -> Array:
	if t < 0.2:
		return _hip_weights(side, t, bones, joints)
	var kn: float = 1.0 - smoothstep(0.0, 0.125, absf(t - THIGH))
	var an: float = 1.0 - smoothstep(0.0, 0.06, absf(t - THIGH - SHIN))
	var part: String = "_thigh" if t < THIGH else ("_shin" if t < THIGH + SHIN else "_foot")
	return _weights([[joints[side + "_shin"], kn], [joints[side + "_foot"], an], [bones[side + part], 1.0 - an - kn]])


## Weights at `u` 0..1 along a row of bones: always the two nearest.
static func _along(row: Array, u: float) -> Array:
	var x: float = clampf(u, 0.0, 1.0) * float(row.size() - 1)
	var i: int = mini(int(x), row.size() - 2)
	return _weights([[row[i], 1.0 - (x - float(i))], [row[i + 1], x - float(i)]])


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
			g.side = a.side.lerp(b.side, t).normalized()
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
static func _loft(buf: Buf, rings: Array[Ring], segs: int, dense: float = 0.0, forms: Array = [], color: Color = Color.WHITE, limb: float = 0.0) -> int:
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
				r += _forms(forms, a, g.at, limb) * RELIEF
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


## `limb` 0: the same on both sides. 1 / -1: a right / left limb, + angles toward its outer side.
static func _forms(forms: Array, a: float, y: float, limb: float = 0.0) -> float:
	var out: float = 0.0
	for k: Array in forms:
		var dy: float = (y - float(k[1])) / float(k[3])
		if absf(dy) > 3.0:
			continue
		var da: float = (absf(a) - float(k[0]) if limb == 0.0 else wrapf(a * limb - float(k[0]), -PI, PI)) / float(k[2])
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
