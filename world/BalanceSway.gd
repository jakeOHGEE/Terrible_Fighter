extends RefCounted
## A man off balance, getting it back (look only: how bad, which way and how long come from the sim, FighterState.off_*).
## What people really do, in this order, each on top of the last as it gets worse:
##   the trunk goes the way he was hit, the hips a beat behind it;
##   the hips go on out that way while the trunk swings back over them (they work against each other), and the arms come
##   out and round, away from the way he is falling;
##   the feet step out wider and under where his weight is going (FighterRig._update_feet takes the steps, spot() moves
##   the places they go to), low, on bent knees;
##   he swings a little past upright the other way, the hands come home and one last step closes the stance.
## The same curves serve a light stagger (a small lean and check) and a real stumble: only the size changes.

# (how far through it he is, how much): straight lines between them, rounded off.
const TRUNK: Array[Vector2] = [Vector2(0, 0), Vector2(0.12, 1.0), Vector2(0.3, 0.55), Vector2(0.48, -0.6), Vector2(0.66, 0.34), Vector2(0.83, -0.1), Vector2(1, 0)]
const HIPS: Array[Vector2] = [Vector2(0, 0), Vector2(0.1, 0.2), Vector2(0.3, 1.0), Vector2(0.5, 0.75), Vector2(0.7, -0.25), Vector2(0.86, 0.08), Vector2(1, 0)]
const WOBBLE: Array[Vector2] = [Vector2(0, 0), Vector2(0.2, 0.3), Vector2(0.4, -0.65), Vector2(0.58, 0.5), Vector2(0.78, -0.2), Vector2(1, 0)]
const DIP: Array[Vector2] = [Vector2(0, 0), Vector2(0.15, 0.6), Vector2(0.35, 1.0), Vector2(0.7, 0.6), Vector2(1, 0)]
# (The arms come after the shot itself: first they are where it knocked them.)
const ARMS: Array[Vector2] = [Vector2(0, 0), Vector2(0.14, 0.05), Vector2(0.34, 1.0), Vector2(0.55, 0.8), Vector2(0.78, 0.15), Vector2(0.9, 0), Vector2(1, 0)]
const WIDE: Array[Vector2] = [Vector2(0, 0), Vector2(0.1, 1.0), Vector2(0.7, 1.0), Vector2(0.85, 0), Vector2(1, 0)]
const UNDER: Array[Vector2] = [Vector2(0, 0), Vector2(0.08, 1.0), Vector2(0.45, 0.8), Vector2(0.72, 0), Vector2(1, 0)]

# All at their worst (size 1).
const LEAN: float = 0.42            # rad the trunk goes over
const CROSS: float = 0.35           # share of that he sways across it
const HIPS_OUT: float = 0.15        # m the hips go
const DIP_M: float = 0.1            # m he sinks into his knees
const ARM_CIRCLE: float = 0.13      # m the hands go round...
const ARM_HZ: float = 1.7           # ...this often
const ARM_AWAY: float = 0.2         # m they reach away from the way he is falling
const ARM_TILT: float = 0.14        # m the far one goes up and the near one down, falling sideways
const WIDE_M: Vector2 = Vector2(0.09, 0.05) # m each foot goes out: to its side, and forward / back
const UNDER_M: float = 0.13         # m both go the way he is falling
const ARM_LEAD: Vector3 = Vector3(-0.45, 0.5, -0.2) # where the hands come out to (hip space)
const ARM_REAR: Vector3 = Vector3(0.45, 0.48, -0.13)
const ARM_CLEAR: Vector3 = Vector3(0.3, 0.34, -0.12) # however he is falling they stay this far out to the side, up, and in front of him
const ELBOW: Vector3 = Vector3(0.6, -1.0, 0.25)      # where the elbows point meanwhile (rear one)
const FEET_FROM: Vector2 = Vector2(0.18, 0.4) # sizes at which the feet start to widen, and do all of it
const ARMS_FROM: Vector2 = Vector2(0.12, 0.75)
const GUARDING_ARMS: float = 0.35   # behind his guard the arms do this much of it
const FADE_PER_S: float = 9.0       # a strike takes over from it (and gives it back) this fast

var rot: Vector3 = Vector3.ZERO     # what it adds: trunk (rad)
var off: Vector3 = Vector3.ZERO     # ...hips (m)
var arms: float = 0.0               # 0..1 how far the hands have left the guard...
var lead: Vector3 = Vector3.ZERO    # ...for here
var rear: Vector3 = Vector3.ZERO
var size: float = 0.0               # 0..1 how bad it looks right now (0 = nothing going on)
var _wide: float = 0.0
var _under: Vector3 = Vector3.ZERO
var _turn: float = 0.0
var _w: float = 1.0


func reset() -> void:
	rot = Vector3.ZERO
	off = Vector3.ZERO
	arms = 0.0
	size = 0.0
	_wide = 0.0
	_under = Vector3.ZERO
	_turn = 0.0
	_w = 1.0


## One frame. u: how far through it he is (0..1), s: how bad (0..1), way: which way he is going (his own space, x = his right,
## z = back), side: which way the first sway goes, busy: a strike has his body, guarding: his hands are up.
func step(delta: float, u: float, s: float, way: Vector3, side: float, busy: bool, guarding: bool) -> void:
	_w = move_toward(_w, 0.0 if busy else 1.0, FADE_PER_S * delta)
	size = s * _w
	var lean: float = LEAN * size * curve(TRUNK, u)
	var cross: float = LEAN * CROSS * size * curve(WOBBLE, u) * side
	# (Leaning back is +x, leaning to his right -z.)
	rot = Vector3(way.z * lean + way.x * cross, 0.0, -way.x * lean + way.z * cross)
	var out: float = HIPS_OUT * size * curve(HIPS, u)
	off = Vector3(way.x * out, -DIP_M * size * curve(DIP, u), way.z * out)
	arms = smoothstep(ARMS_FROM.x, ARMS_FROM.y, s) * _w * curve(ARMS, u) * (GUARDING_ARMS if guarding else 1.0)
	_turn = fmod(_turn + TAU * ARM_HZ * delta, TAU)
	var away: Vector3 = -way * ARM_AWAY * curve(TRUNK, u)
	var sideways: float = absf(way.x)
	lead = _clear(ARM_LEAD + away + Vector3(0, ARM_TILT * way.x, 0) + _round(way, _turn), -1.0)
	rear = _clear(ARM_REAR + away - Vector3(0, ARM_TILT * way.x, 0) + _round(way, _turn + PI * sideways), 1.0)
	var feet: float = smoothstep(FEET_FROM.x, FEET_FROM.y, s) * _w
	_wide = feet * lerpf(0.5, 1.0, s) * curve(WIDE, u)
	_under = way * UNDER_M * s * feet * curve(UNDER, u)


## How far a foot's place in the stance is moved (m, his own space).
func spot(foot: String) -> Vector3:
	var m: float = -1.0 if foot == "lead" else 1.0
	return Vector3(WIDE_M.x * m, 0.0, WIDE_M.y * m) * _wide + _under


func _round(way: Vector3, at: float) -> Vector3:
	return (Vector3.UP * sin(at) + way * cos(at)) * ARM_CIRCLE


static func _clear(at: Vector3, side: float) -> Vector3:
	return Vector3(maxf(at.x * side, ARM_CLEAR.x) * side, maxf(at.y, ARM_CLEAR.y), minf(at.z, ARM_CLEAR.z))


static func curve(keys: Array[Vector2], u: float) -> float:
	for i: int in range(1, keys.size()):
		if u <= keys[i].x:
			return lerpf(keys[i - 1].y, keys[i].y, smoothstep(keys[i - 1].x, keys[i].x, u))
	return keys[keys.size() - 1].y
