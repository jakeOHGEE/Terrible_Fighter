extends RefCounted
## Keeps a punching arm on this side of the chain link (Fixlist #57). A hook thrown along the fence with the hand next to it
## has no room to come round wide: the glove slides along the inside of the fence, and the elbow drops as far as it must.
## Everything between them is inside too, because the cage bulges outwards all the way round.
##
## Look only: hits are still decided by the sim.

const Cfg := preload("res://sim/FightConfig.gd")
const GloveMesh := preload("res://world/GloveMesh.gd")

const LINK: float = (Cfg.RING_RADIUS_MM * 0.001 + 0.05) * 0.9238795 # from the middle of the cage to the chain link (DebugArena._build_cage)
const SPARE: float = 0.005      # m left between him and it
const ELBOW: float = 0.047      # the elbow as it is drawn
const THUMB: float = 0.025      # the thumb, round its thickest part
const FAR: float = 0.75         # further from the fence than this no arm gets there
const SOFT: float = 0.07        # m before the fence a glove begins to give way to it, so that it doesn't stop dead there
const BACK: float = 0.35        # an elbow that has to go goes down, and this much of it back


static func _side(i: int) -> Vector3:
	var ang: float = TAU * (float(i) + 0.5) / 8.0
	return Vector3(sin(ang), 0, cos(ang))


static func near(xf: Transform3D) -> bool:
	return Vector2(xf.origin.x, xf.origin.z).length() > LINK - FAR


## Where a glove goes that is wanted at `hand` (the space of `xf`, his torso). knuckles: which way they point; thumb: where the
## thumb is from the middle of the fist (both in that space). firm (0..1): on its target, no giving way before it has to.
static func glove(xf: Transform3D, hand: Vector3, knuckles: Vector3, thumb: Vector3, firm: float = 0.0) -> Vector3:
	var k: float = xf.basis.x.length()
	var at: Vector3 = xf * hand
	var k_w: Vector3 = (xf.basis * knuckles).normalized()
	var soft: float = maxf(SOFT * (1.0 - firm), 0.001)
	for _pass: int in 2: # (a corner is two sides)
		for i: int in 8:
			var out: Vector3 = _side(i)
			var size: float = maxf(GloveMesh.support(k_w, out) * k, (xf.basis * thumb).dot(out) + THUMB * k)
			var past: float = at.dot(out) + size - (LINK - SPARE)
			if past > -soft:
				# (Ever slower the nearer it is: never quite there.)
				at -= out * (past + soft * exp(-(past + soft) / soft))
	return xf.affine_inverse() * at


## Where the elbow goes: round the line from shoulder to wrist (the arm keeps its length), down and a little back, only as far as it has to.
static func elbow(xf: Transform3D, shoulder: Vector3, at: Vector3, wrist: Vector3) -> Vector3:
	var k: float = xf.basis.x.length()
	var inv: Basis = xf.basis.orthonormalized().inverse()
	var line: Vector3 = (wrist - shoulder).normalized()
	var mid: Vector3 = shoulder + line * (at - shoulder).dot(line)
	var r: float = at.distance_to(mid)
	if r < 0.01:
		return at
	var room: float = LINK - SPARE - ELBOW * k
	var down: Vector3 = inv * Vector3.DOWN + Vector3(0, 0, BACK)
	for _pass: int in 2:
		for i: int in 8:
			var out: Vector3 = _side(i)
			if (xf * at).dot(out) <= room:
				continue
			var way: Vector3 = inv * out
			way -= line * way.dot(line)
			var m: float = way.length()
			if m < 0.05:
				continue # (the arm points straight at the fence: no turning helps)
			way /= m
			var other: Vector3 = line.cross(way)
			if other.dot(down) < 0.0:
				other = -other
			var c: float = clampf((room - (xf * mid).dot(out)) / (r * m * k), -1.0, 1.0)
			at = mid + (way * c + other * sqrt(1.0 - c * c)) * r
	return at
