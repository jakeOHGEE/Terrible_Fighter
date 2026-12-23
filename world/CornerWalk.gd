extends RefCounted
## A man walking back to his corner with nothing left to fight about, and standing in it (visual only: where he
## is and how fast he goes is the sim's, FightSim._walk_to).
##
## He turns round to where he is going first (the sim gives him the time), then walks like anyone does: the feet take
## turns, one swings while the other carries him, both are down for a moment in between, heel first and off the
## toes. How far the feet are ahead of or behind him drives everything else, so nothing can drift apart: the hip
## goes forward with its leg, the shoulders and the hanging arms go the other way, and he rides over the standing leg.
## In the corner he stands easy, hands down, and his guard comes back up before the fight does.
##
## FighterRig asks it for the way he faces (face), hands it the feet while he strolls (feet) and adds the rest in _pose.

const PACE: float = 1.8               # m/s he settles at (Cfg.CORNER_WALK_MM)
const STEP_S: float = 0.39            # s a step takes at that pace (about 154 a minute: he hurries his feet, not his stride)...
const STEP_SLOWER: float = 0.35       # ...and longer when he slows down (power of the pace)
const SWING: float = 0.84             # share of a step the foot is off the canvas: the rest both carry him
const LAND: float = 0.84              # FighterRig.STEP_LAND: where in its step a foot comes down
const AHEAD: float = 0.58             # share of a step the foot lands in front of him, and is left behind before it lifts
const REACH_FROM: float = 0.42        # from this share of the swing on he eases down to the height the landing needs
const PUSH_OFF: float = 0.25          # the foot lands this much nearer than half a step, and is left that much further behind
const HALF_STEP: float = 0.407        # m, that at full pace
const WIDE: float = 0.085             # m each foot is off the line he walks on
const MOVING: float = 0.12            # m/s: slower than this he is standing
const REST_WIDE: float = 0.14         # standing: feet under the shoulders, one a little back
const REST_BACK: float = 0.06
const TURN_STEP_S: float = 0.32       # stepping round on the spot
const HURRY_FROM: float = 0.5         # the standing foot this share of its way behind him, and the one in the air speeds up
const HURRY: float = 0.12
const SOON_S: float = 0.25            # setting off his feet already go at the pace he will have this much later
const GAIN_MAX: float = 4.5           # m/s2: how hard he sets off or stops, for where a foot has to come down
const UNDER_HIM: float = 0.16         # m: his front foot is this little ahead of him: time for the next step, however far the last one is behind
const EARLY_GAIN: float = 2.5         # m/s2: speeding up this much he picks the foot up without leaving it behind first
const AIM_SPEED: float = 3.0          # m/s: how quickly a foot in the air changes its mind about where it lands
const STAND_OFF: float = 0.075        # m a foot may be off its spot before he shifts it
const LIFT: float = 0.018             # m the foot clears the canvas by...
const LIFT_PER_M: float = 0.03
const HEEL_FROM: float = 0.14         # a foot further behind him than this rolls up onto its toes...
const HEEL_RATE: float = 0.42
const HEEL_MAX: float = 0.125
const HEEL_SPEED: float = 1.1         # m/s it does so at most
const TOES_UP: float = 0.045          # ...and the other one comes down on its heel
const FLAT_S: float = 0.1             # s until that foot is flat
const TOE_OUT: float = 0.13           # rad
const TURN_OMEGA: float = 11.0        # how quickly he comes round...
const TURN_FAST: float = 7.0          # ...rad/s at most
const GOES_FROM: float = 0.5          # m/s: from here on he looks the way he goes...
const GOES_FULL: float = 1.1          # ...and from here on not at his corner
const GOES_LOOK: float = 0.7           # ...or nearly so
const GOES_RATE: float = 14.0
const TURN_READY: float = 16.0        # (the fight is on: at once)
const LEGS_PER_S: float = 4.5         # stance to stroll and back
const ARMS_DOWN_PER_S: float = 3.0
const ARMS_UP_PER_S: float = 2.8
const GUARD_AT_M: float = 0.55        # this close to his mark after a count the hands come up again

# What the trunk and arms do at full stride.
const HIP_TURN: float = 0.15          # rad
const SHOULDER_TURN: float = 0.09
const ARM_SWING: float = 0.18         # m
const ARM_LEAD_S: float = 0.05        # s
const ARM_BEND: float = 0.05          # m the hand comes up as it swings forward
const HAND: Vector3 = Vector3(0.265, -0.065, -0.05) # hanging, elbow a little bent (hip space, his right)
const HAND_TIRED: Vector3 = Vector3(0.0, -0.02, -0.03)
const ELBOW: Vector3 = Vector3(0.45, -0.2, 1.0)
const HAND_BACK: Vector3 = Vector3(1.0, 0.0, -0.35)
const TALL: float = 0.065             # m he stands taller than in his stance: nobody strolls on bent knees...
const STRAIGHT: float = 0.992         # ...and his legs may straighten this far (share of their length)
const HEEL_GONE: float = 0.75         # share of the swing by which the pushed-off heel has come down level
const LEAN: float = -0.055            # rad forward as he walks
const SLUMP: float = -0.05            # standing in his corner
const BREATH: float = 0.022           # rad his chest heaves there
const BREATH_RATE: float = 2.6        # rad/s

var resting: bool = false             # no fighting right now (the break, or a count and the walk back after it): set by the arena
var ready_soon: bool = false          # ...but it is about to start again: hands up
var legs: float = 0.0                 # 0 = his stance, 1 = strolling
var arms: float = 0.0                 # 0 = guard, 1 = hanging
var stride: float = 0.0               # -1..1: how far his left foot is in front of his right one, against a full step
var swing: float = 0.0                # the same for his arms, a touch ahead: the hands follow their mark a little late
var over: float = 0.0                 # 0..1: on one leg, the other passing it
var heel: Dictionary = {"lead": 0.0, "rear": 0.0} # + heel up, - toes up (m)
var on: bool = false                  # the feet are his (feet() moves them)
var _yaw: float = 0.0
var _yaw_v: float = 0.0
var _turned: bool = false             # facing somewhere else than the other man
var _last: String = "rear"
var _was_moving: bool = false
var _speed_was: float = 0.0
var _gain: float = 0.0                # m/s2 he is speeding up (+) or slowing down (-) by, smoothed
var _t: float = 0.0
var _at_was: Vector3 = Vector3.ZERO
var _going: Vector3 = Vector3.ZERO    # m/s, smoothed


func reset() -> void:
	legs = 0.0
	arms = 0.0
	stride = 0.0
	swing = 0.0
	over = 0.0
	on = false
	_turned = false
	_yaw_v = 0.0
	_was_moving = false
	_speed_was = 0.0
	_gain = 0.0


## The weights, and the way he faces (yaw, -Z forward). at / opp: where the two are; free: he is up on his feet.
func face(f: Object, at: Vector3, opp: Vector3, was: float, free: bool, delta: float) -> float:
	_t += delta
	if delta > 0.0:
		var v: Vector3 = Vector3(at.x - _at_was.x, 0.0, at.z - _at_was.z) / delta
		_going = _going.lerp(v if v.length() < 4.0 else Vector3.ZERO, 1.0 - exp(-GOES_RATE * delta))
		_at_was = at
	var to: Vector3 = opp - at
	var at_him: float = atan2(-to.x, -to.z) if Vector2(to.x, to.z).length() > 0.01 else was
	if not free:
		legs = 0.0
		arms = 0.0
		on = false
		_turned = false
		_yaw_v = 0.0
		return at_him
	var walking: bool = f.walk_t > 0
	var goal: Vector3 = Vector3(float(f.walk_x) * 0.001 - at.x, 0.0, float(f.walk_y) * 0.001 - at.z)
	on = walking or resting
	legs = move_toward(legs, 1.0 if on else 0.0, LEGS_PER_S * delta)
	var hang: bool = resting and not ready_soon if not walking else not ready_soon and (resting or goal.length() > GUARD_AT_M)
	arms = move_toward(arms, 1.0 if hang else 0.0, (ARMS_DOWN_PER_S if hang else ARMS_UP_PER_S) * delta)
	if not on:
		stride = move_toward(stride, 0.0, 4.0 * delta)
		swing = move_toward(swing, 0.0, 4.0 * delta)
		over = move_toward(over, 0.0, 4.0 * delta)
	if walking and not _turned:
		_turned = true
		_yaw = was
		_yaw_v = 0.0
	if not _turned:
		return at_him
	var want: float = at_him
	if walking and goal.length() > 0.12:
		want = atan2(-goal.x, -goal.z)
		if _going.length() > GOES_FROM: # (round the other man he looks where he is going, not at his corner)
			want = lerp_angle(want, atan2(-_going.x, -_going.z), GOES_LOOK * smoothstep(GOES_FROM, GOES_FULL, _going.length()))
	elif walking:
		want = _yaw # (the last hand's breadth: he doesn't spin round on it)
	var off: float = wrapf(want - _yaw, -PI, PI)
	var omega: float = TURN_OMEGA if on else TURN_READY
	var steps: int = clampi(ceili(delta * 240.0), 1, 12)
	for k: int in steps:
		var h: float = delta / float(steps)
		_yaw_v += (off * omega * omega - _yaw_v * 2.0 * omega) * h
		if on:
			_yaw_v = clampf(_yaw_v, -TURN_FAST, TURN_FAST)
		_yaw += _yaw_v * h
		off -= _yaw_v * h
	_yaw = wrapf(_yaw, -PI, PI)
	if not on and absf(off) < 0.004 and absf(_yaw_v) < 0.05:
		_turned = false # facing him again
		return at_him
	return _yaw


## The feet, instead of the shuffle. body: his feet-space transform; vel: how fast he is really going; turn: rad/s he is
## coming round at; ft: FighterRig._feet.
func feet(delta: float, body: Transform3D, vel: Vector3, turn: float, ft: Dictionary, yaw: float) -> void:
	var speed: float = vel.length()
	var moving: bool = speed > MOVING
	var dir: Vector3 = vel / speed if moving else -body.basis.z.normalized()
	if delta > 0.0:
		_gain = clampf(lerpf(_gain, clampf((speed - _speed_was) / delta, -30.0, 30.0), 1.0 - exp(-14.0 * delta)), -GAIN_MAX, GAIN_MAX)
	_speed_was = speed
	var pace: float = clampf(speed + maxf(0.0, _gain) * SOON_S, 0.35, PACE)
	var step_s: float = STEP_S * pow(PACE / pace, STEP_SLOWER) if moving else TURN_STEP_S
	var half: float = speed * step_s * AHEAD
	var at: Vector3 = body.origin
	var in_air: bool = false
	var lag: Dictionary = {}
	var off: Dictionary = {}
	for side: String in ["lead", "rear"]:
		var q: Dictionary = ft[side]
		if float(q["t"]) >= 0.0:
			# (Setting off he speeds up under a foot that is still in the air: it hurries, so the one carrying him isn't left behind.)
			var stood: Vector3 = ft["rear" if side == "lead" else "lead"]["planted"]
			var late: float = maxf(0.0, (at - stood).dot(dir) - half * HURRY_FROM) / HALF_STEP if moving else 0.0
			q["dur"] = minf(float(q.get("dur", step_s)), step_s * SWING / LAND) / (1.0 + HURRY * late * delta * 60.0)
			q["t"] = float(q["t"]) + delta / float(q["dur"])
			if float(q["t"]) < LAND:
				# It keeps aiming at where he will be when it comes down.
				var aim: Vector3 = _spot(side, body, at, vel, dir, half, turn, (LAND - float(q["t"])) * float(q["dur"]), moving)
				q["to"] = (q["to"] as Vector3).move_toward(aim, AIM_SPEED * delta)
			if float(q["t"]) >= 1.0:
				q["t"] = -1.0
				q["planted"] = q["to"]
				q["peel"] = 0.0
			elif float(q["t"]) >= LAND and not bool(q.get("down", false)):
				q["down"] = true
				q["yaw"] = yaw
				q["flat"] = 0.0
				q["peel"] = 0.0
		if float(q["t"]) >= 0.0:
			in_air = true
		var p: Vector3 = q["to"] if float(q["t"]) >= LAND else q["planted"]
		lag[side] = (at - p).dot(dir)
		var home: Vector3 = _spot(side, body, at, Vector3.ZERO, dir, 0.0, 0.0, 0.0, false)
		off[side] = Vector2(home.x - p.x, home.z - p.z).length() + absf(wrapf(yaw - float(q["yaw"]), -PI, PI)) * 0.12
	if not in_air:
		var go: String = ""
		if moving:
			var back: String = "lead" if float(lag["lead"]) > float(lag["rear"]) else "rear"
			if absf(float(lag["lead"]) - float(lag["rear"])) < (0.05 if _was_moving else 0.26): # (setting off: not with the foot he just turned round on)
				back = "rear" if _last == "lead" else "lead"
			# (Speeding up he steps early: the leg he pushes off with isn't left behind him.)
			# (On a bend he may be over his front foot already: then the other one has to come, however far behind it is.)
			var over_front: bool = float(lag["rear" if back == "lead" else "lead"]) > -UNDER_HIM and float(lag[back]) > half * 0.6
			if float(lag[back]) >= half * (0.97 + PUSH_OFF * (1.0 - clampf(_gain / EARLY_GAIN, 0.0, 1.0))) or over_front or not _was_moving:
				go = back
				_was_moving = true
		else:
			_was_moving = false
			var worse: String = "lead" if float(off["lead"]) > float(off["rear"]) else "rear"
			var other: String = "rear" if worse == "lead" else "lead"
			if worse == _last and float(off[other]) > STAND_OFF:
				worse = other # they take turns here too
			if float(off[worse]) > STAND_OFF:
				go = worse
		if go != "":
			var q: Dictionary = ft[go]
			q["from"] = q["planted"]
			q["dur"] = step_s * SWING / LAND
			q["t"] = 0.0
			q["to"] = _spot(go, body, at, vel, dir, half, turn, step_s * SWING, moving)
			q["arc"] = LIFT + LIFT_PER_M * (q["to"] as Vector3).distance_to(q["from"])
			q["lift"] = 1.0
			q["down"] = false
			_last = go
	# Heels and toes, and how far the feet are apart (that is what everything above them goes by).
	var along: Dictionary = {}
	for side: String in ["lead", "rear"]:
		var q: Dictionary = ft[side]
		var t: float = q["t"]
		q["flat"] = float(q.get("flat", 1.0)) + delta / FLAT_S
		if t < 0.0 or t >= LAND:
			var up: float = clampf((float(lag[side]) - HEEL_FROM) * HEEL_RATE, 0.0, HEEL_MAX) if moving else 0.0
			q["peel"] = move_toward(float(q["peel"]), up, (HEEL_SPEED if moving else 0.5) * delta)
			heel[side] = float(q["peel"]) - TOES_UP * (1.0 - smoothstep(0.0, 1.0, float(q["flat"]))) * clampf(half / HALF_STEP, 0.0, 1.0)
			along[side] = -float(lag[side])
		else:
			var a: float = t / LAND
			heel[side] = float(q["peel"]) * (1.0 - smoothstep(0.1, 0.65, a)) - TOES_UP * smoothstep(0.55, 1.0, a) * clampf(half / HALF_STEP, 0.0, 1.0)
			var e: float = ease_in_out(a)
			along[side] = ((q["from"] as Vector3).lerp(q["to"], e) - at).dot(dir)
	var want: float = clampf((float(along["lead"]) - float(along["rear"])) * 0.5 / HALF_STEP, -1.0, 1.0) if moving else 0.0
	var before: float = stride
	stride = lerpf(stride, want, 1.0 - exp(-45.0 * delta))
	if delta > 0.0:
		swing = lerpf(swing, clampf(stride + (stride - before) / delta * ARM_LEAD_S, -1.1, 1.1), 1.0 - exp(-40.0 * delta))
	over = lerpf(over, (1.0 - absf(want)) * clampf(speed / PACE, 0.0, 1.0) if moving else 0.0, 1.0 - exp(-18.0 * delta))


## Where a foot belongs `left` seconds from now.
func _spot(side: String, body: Transform3D, at: Vector3, vel: Vector3, dir: Vector3, half: float, turn: float, left: float, moving: bool) -> Vector3:
	var s: float = -1.0 if side == "lead" else 1.0
	var p: Vector3
	if moving:
		p = at + vel * left + dir * (maxf(_gain * left, -vel.length()) * left * 0.5 + half * (1.0 - PUSH_OFF)) + dir.cross(Vector3.UP) * s * WIDE
	else:
		p = at + Basis(Vector3.UP, clampf(turn * left, -0.9, 0.9)) * (body.basis * Vector3(s * REST_WIDE, 0.0, s * REST_BACK))
	p.y = 0.07
	return p


## A foot swings evenly: off the canvas slowly, quickest as it passes the other, slowly down.
static func ease_in_out(a: float) -> float:
	return a * a * (3.0 - 2.0 * a)


## A hanging hand (hip space): it swings against the leg on its own side.
func hand(side: String, tired: float) -> Vector3:
	var s: float = -1.0 if side == "lead" else 1.0
	var fwd: float = swing * s # his left arm goes forward with his right foot
	return (HAND + HAND_TIRED * tired) * Vector3(s, 1, 1) + Vector3(-s * 0.03 * maxf(0.0, fwd), ARM_BEND * maxf(0.0, fwd), -ARM_SWING * fwd)


func elbow(side: String) -> Vector3:
	return ELBOW * Vector3(-1.0 if side == "lead" else 1.0, 1, 1)


func hand_back(side: String) -> Vector3:
	return HAND_BACK * Vector3(-1.0 if side == "lead" else 1.0, 1, 1)


## What the trunk adds: x lean, y shoulders against the stride.
func trunk() -> Vector3:
	var stand: float = 1.0 - clampf(absf(stride) + over, 0.0, 1.0)
	return Vector3(lerpf(LEAN, SLUMP, stand) - BREATH * sin(_t * BREATH_RATE) * stand, SHOULDER_TURN * stride, 0.0) * legs


## How far the hips turn with the leg that is in front (rad, on top of the trunk).
func hips() -> float:
	return -(HIP_TURN + SHOULDER_TURN) * stride * legs
