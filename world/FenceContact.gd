extends RefCounted
## The chain link behind a man on his feet: what stops his hips, his back, his head and his arms when a shot drives him
## into it. Look only (the feet have Footprint, a man going down has the ragdoll's own walls).
##
## Hips first, then the trunk comes up off it over them, then the head on its neck: each only as far as it is through.
## Nothing here remembers anything: the more a shot takes him into the fence the more it holds, so nothing jumps.

const Cfg := preload("res://sim/FightConfig.gd")
const BodyShape := preload("res://world/BodyShape.gd")

const AT: float = (Cfg.RING_RADIUS_MM * 0.001 + 0.05) * 0.92388 # the middle of a panel, from the middle of the cage (DebugArena._build_cage)
const SPARE: float = 0.01        # m kept off it
const NEAR: float = 1.0          # m from it the middle of him has to be for any of him to get there
const HIPS_GIVE: float = 0.1     # his hips come this far forward...
const TRUNK_GIVES: float = 0.5   # ...for every this many rad his trunk is held up
const TRUNK_MOST: float = 1.0    # rad
const HEAD_MOST: float = 1.6     # rad the neck gives (snapped back it is bent a long way to begin with)
const SHOULDER_R: float = 0.065  # m, middleweight
const ELBOW_R: float = 0.064

static var _skins: Dictionary = {}


## The outside of a part of him in its own space: a few points all round it, enough for "how far does it stick out that way".
static func skin(part: String) -> PackedVector3Array:
	if not _skins.has(part):
		var pts: PackedVector3Array = PackedVector3Array()
		var t: Dictionary = BodyShape._made[part]
		var rows: int = t["rows"]
		for row: int in range(0, rows, 3):
			for s: int in range(0, BodyShape.SEGS, 2):
				var r: float = (t["r"] as PackedFloat32Array)[row * BodyShape.SEGS + s]
				var a: float = TAU * float(s) / float(BodyShape.SEGS)
				pts.append(Vector3(sin(a) * r, float(t["y0"]) + BodyShape.ROW * row, -cos(a) * r) / (t["size"] as Vector3))
		_skins[part] = pts
	return _skins[part]


## The sides of the cage a man standing at `body` could touch: [way out, room], in his own space (a point p is through it
## when p.dot(way out) > room; the way out carries his size, so it is not length 1).
static func sides(body: Transform3D) -> Array:
	var out: Array = []
	if not BodyShape.ready():
		return out
	for side: int in 8:
		var ang: float = TAU * (float(side) + 0.5) / 8.0
		var way: Vector3 = Vector3(sin(ang), 0, cos(ang))
		var room: float = AT - SPARE - body.origin.dot(way)
		if room < NEAR:
			out.append([way * body.basis, room])
	return out


## How far the furthest of `pts` is along `way`: [m, which].
static func _furthest(pts: PackedVector3Array, way: Vector3) -> Array:
	var most: float = -INF
	var which: int = 0
	for i: int in pts.size():
		var d: float = pts[i].dot(way)
		if d > most:
			most = d
			which = i
	return [most, which]


## Holds the trunk (rot, about the hips; hip: where they are) inside. `pelvis` and `chest`: their skin round the hips, as
## the hips and shoulders are turned. Returns [rot, how far the hips moved].
static func hold_trunk(near: Array, rot: Vector3, hip: Vector3, pelvis: PackedVector3Array, chest: PackedVector3Array) -> Array:
	var turn: Basis = Basis.from_euler(rot)
	var moved: Vector3 = Vector3.ZERO
	var tipped: float = 0.0
	for _i: int in 6:
		var done: bool = true
		for side: Array in near:
			var way: Vector3 = side[0]
			var flat: Vector3 = Vector3(way.x, 0, way.z).normalized()
			var size: float = way.dot(flat)
			var over: float = float(_furthest(pelvis, way * turn)[0]) + (hip + moved).dot(way) - float(side[1])
			if over > 0.0005:
				moved -= flat * (over / size)
				done = false
			var far: Array = _furthest(chest, way * turn)
			over = float(far[0]) + (hip + moved).dot(way) - float(side[1])
			if over > 0.0005 and tipped < TRUNK_MOST:
				over /= size
				var high: float = maxf((turn * chest[far[1]]).y, 0.0)
				var share: float = HIPS_GIVE * HIPS_GIVE + pow(TRUNK_GIVES * high, 2.0)
				var tip: float = over * TRUNK_GIVES * TRUNK_GIVES * high / share
				moved -= flat * (over * HIPS_GIVE * HIPS_GIVE / share)
				turn = Basis(flat.cross(Vector3.UP).normalized(), tip) * turn
				tipped += tip
				done = false
		if done:
			break
	return [turn.get_euler() if tipped > 0.0 else rot, moved]


## The same for the head on its neck: `turn` = how the neck is turned (in the trunk), `trunk` = the trunk, `at` = the bottom
## of the neck, both in his own space.
static func hold_head(near: Array, turn: Basis, trunk: Basis, at: Vector3, head: PackedVector3Array) -> Basis:
	for side: Array in near:
		var way: Vector3 = side[0]
		var room: float = float(side[1]) - at.dot(way)
		if float(_furthest(head, way * trunk * turn)[0]) <= room:
			continue
		var axis: Vector3 = trunk.inverse() * Vector3(way.x, 0, way.z).normalized().cross(Vector3.UP)
		var low: float = 0.0
		var high: float = HEAD_MOST
		for _i: int in 11:
			var mid: float = (low + high) * 0.5
			if float(_furthest(head, way * trunk * Basis(axis, mid) * turn)[0]) > room:
				low = mid
			else:
				high = mid
		turn = Basis(axis, high) * turn
	return turn


## How far a ball at `p` has to move to be inside (`near`: from sides()).
static func hold_ball(near: Array, p: Vector3, radius: float) -> Vector3:
	var shift: Vector3 = Vector3.ZERO
	for side: Array in near:
		var way: Vector3 = side[0]
		var size: float = way.length()
		shift -= way / size * maxf(0.0, ((p + shift).dot(way) - float(side[1])) / size + radius)
	return shift