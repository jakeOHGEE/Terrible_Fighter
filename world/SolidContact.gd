extends RefCounted
## Keeps a striking limb out of the other fighter's body as it is drawn (BodyShape): it is carried from where it was to
## where its path wants it in small steps, and after each one put back on his skin. So it stops on what it meets, or
## slides off along it, and never comes out on the other side however fast it is going.
##
## Look only: hits are still decided by the sim.

const BodyShape := preload("res://world/BodyShape.gd")

const STEP: float = 0.05        # m a limb goes at most before it is checked again
const STEPS_MAX: int = 8
const PUSHES: int = 8           # times it is pushed out per step (two parts of him can meet in a corner)


## Where two lines (a - b and c - d, m) are nearest: [on the first, on the second]. Godot's own takes them for parallel when they are
## as short as a glove (its measure of that is in metres to the fourth), and was up to 5 cm off: asked in centimetres it is right.
static func nearest(a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> PackedVector3Array:
	var p: PackedVector3Array = Geometry3D.get_closest_points_between_segments(a * 100.0, b * 100.0, c * 100.0, d * 100.0)
	return PackedVector3Array([p[0] * 0.01, p[1] * 0.01])


## The deepest of these points (world, each a ball of radius `r`) in `him`: [depth m, way out (world), which point], depth <= 0: clear
## by that much, as far as can be told. `also`: more things in the way, capsules [end, end, radius] (world).
static func deepest(him: Node3D, pts: PackedVector3Array, r: PackedFloat32Array, parts: Array, also: Array = []) -> Array:
	var best: Array = [-1.0, Vector3.UP, 0]
	var nodes: Dictionary = him.get("_parts")
	for part: String in parts:
		var xf: Transform3D = (nodes[part] as Node3D).global_transform
		for i: int in pts.size():
			if pts[i].distance_squared_to(xf.origin) > 0.36:
				continue
			var d: Array = BodyShape.depth(part, xf, pts[i], r[i] + 0.03)
			if not d.is_empty() and float(d[0]) + r[i] > float(best[0]):
				best = [float(d[0]) + r[i], d[1], i]
	for c: Array in also:
		for i: int in pts.size():
			var off: Vector3 = pts[i] - Geometry3D.get_closest_point_to_segment(pts[i], c[0], c[1])
			if r[i] + float(c[2]) - off.length() > float(best[0]):
				best = [r[i] + float(c[2]) - off.length(), off.normalized() if off.length() > 0.001 else Vector3.UP, i]
	return best


## Carries `from` to `to` (any space). `shape`: Callable(at) -> [points (world), radii, how much each point moves with `at` (0..1)].
## `world`: that space's basis in the world. `give`: how far in is still all right (padding, flesh). `root`, `length`: the shoulder or hip it hangs on and how
## far from it the limb goes. `lean` (world): the way it would rather get round him. Returns [where it ended up, was it stopped, way out (world)].
static func carry(him: Node3D, from: Vector3, to: Vector3, shape: Callable, world: Basis, parts: Array, give: float,
		root: Vector3, length: float, lean: Vector3 = Vector3.ZERO, also: Array = []) -> Array:
	# (Never where it could not be anyway: the arm would bring it back, into him as like as not.)
	to = root + (to - root).limit_length(length)
	var at: Vector3 = root + (from - root).limit_length(length)
	var n: int = clampi(int(ceil(from.distance_to(to) / STEP)), 1, STEPS_MAX)
	var inv: Basis = world.inverse()
	var met: bool = false
	var out: Vector3 = Vector3.ZERO
	for i: int in n:
		at += (to - at) / float(n - i)
		for _k: int in PUSHES:
			var s: Array = shape.call(at)
			var d: Array = deepest(him, s[0], s[1], parts, also)
			var into: float = float(d[0]) - give
			if into <= 0.0005:
				break
			met = true
			out = d[1]
			var go: Vector3 = (out + lean).normalized()
			if go.dot(out) < 0.3:
				go = lean.normalized() if lean != Vector3.ZERO else out # (right under his arm: round it the way the limb is going)
			into /= maxf(go.dot(out), 0.3)
			at += inv * (go * minf(into / maxf(float((s[2] as PackedFloat32Array)[d[2]]), 0.5), STEP * 1.5))
			at = root + (at - root).limit_length(length) # (pulled back by the arm it comes out to the side of him instead)
	return [at, met, out]
