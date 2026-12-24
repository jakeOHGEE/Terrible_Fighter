## Out on his feet (delayed KO): what a man does who has been knocked out and has not fallen yet.
##
## This is the head of it, not the body: every physics step FighterRig tells it where his weight and his feet are, and
## it says what he tries to do about it - where his feet press, when and where he steps, which way his trunk and arms
## swing against the fall, how much each leg still holds. The rig turns that into forces on the ragdoll (_drive_ko).
##
## He stands the way anybody does: his weight is a pole on top of his feet. Pressing his feet down past where the pole
## is going (`_xi`) brings it back; once that is outside his feet only a step can catch it. Early on he sees it coming
## and steps past it. Later he is late, the steps land short or beside it, and the next one has more to catch. That is
## the whole struggle: nothing here plays a sway or a fall.
##
## Which way he struggles is picked from the knockout itself (`begin`), so the same knockout always looks about the same.
extends RefCounted

enum Style {
	HEELS,    # goes back on his heels, each step a bit short of his weight
	WEAK_LEG, # one leg keeps giving under him and he catches it later every time
	FORWARD,  # pitches forward and stabs short steps after his own head
	ROUND,    # a hook turned him: his feet follow his shoulders round
}
const STYLE_NAMES: Array[String] = ["heels", "weak leg", "forward", "round"]

const TIP_RATE: float = 3.2          # 1/s: how fast a standing man tips over (root of gravity / height of his weight)
const SOLE: Vector2 = Vector2(0.1, 0.05)       # m his feet can press beyond their middle: fresh, gone
const LATE: Vector2 = Vector2(0.03, 0.2)       # s before he answers with a step: fresh, gone
const STEP_TIME: Vector2 = Vector2(0.2, 0.32)  # s a step takes
const STEP_WAIT: Vector2 = Vector2(0.03, 0.14) # s both feet are down after it
const STEP_LIFT: Vector2 = Vector2(0.1, 0.035) # m
const STEP_FAR: float = 0.44         # m from under his weight, the longest
const STEP_MIN: float = 0.09         # m: anything shorter is no step
const STEP_PAST: Vector2 = Vector2(0.07, -0.07)# m past where his weight is going (+), or short of it (-)
const STEP_ERROR: Vector2 = Vector2(0.015, 0.13)
const WIDTH: Vector2 = Vector2(0.17, 0.1)      # m each foot stands out from his middle
const SWAY: Vector2 = Vector2(0.06, 0.12)      # m his idea of "upright" wanders
const TRAVEL: float = 0.65           # m from where he was hit: from here on he only tries to stop
const FOOT_UP: float = 0.16          # m: a foot higher than this is not standing, whatever he thinks
const LEAN: Vector2 = Vector2(1.5, 0.8)        # rad of trunk thrown against each metre his weight is off
const LEAN_MAX: float = 0.48
const LEAN_HZ: Vector2 = Vector2(1.6, 0.85)
const LEAN_DAMP: Vector2 = Vector2(0.55, 0.22)
const ARMS_UP: float = 1.35          # rad out from hanging, arms out for balance
const ARMS_TONE: Vector2 = Vector2(1.0, 0.0)
const ARMS_FROM: float = 0.3         # share of his time up when the arms start to drop...
const ARMS_TO: float = 0.6           # ...and when they hang
const SUNK_FROM: float = 0.36        # share of his height his hips have dropped: that is on his knees
const SAT_UP: float = 0.7            # x more he tips once he is on his knees and still upright
const BUCKLE_IN: float = 0.06        # s a knee takes to give...
const BUCKLE_OUT: float = 0.22       # ...and to catch again

# What he is doing this moment, for the rig.
var style: int = Style.HEELS
var press: Vector3 = Vector3.ZERO    # where his feet push (flat, world)
var lean: Vector3 = Vector3.ZERO     # chest tipped this way (flat, world, rad)
var lean_hips: Vector3 = Vector3.ZERO
var upright: float = 1.0             # how well he keeps his trunk up at all
var topple: Vector3 = Vector3.ZERO   # N m per kg, once nothing holds him
var legs: Dictionary = {"lead": 1.0, "rear": 1.0} # what each leg still holds
var carries: float = 1.0             # ...and the two together, by where his weight is
var brakes: float = 1.0              # how hard he holds himself back
var low: float = 0.0                 # share of his standing height his hips have sunk (the rig says)
var sunk: float = 0.0                # 1 = down on his knees with nothing left: he does not get up off them again
var sits: float = 0.0                # 1 = sunk, with his trunk still upright (the rig says)
var arms: Dictionary = {"lead": Vector3.DOWN, "rear": Vector3.DOWN} # upper arm, in the frame of the way he faces
var elbows: Dictionary = {"lead": 0.4, "rear": 0.4}
var arm_tone: Dictionary = {"lead": 0.0, "rear": 0.0}
var neck: float = 1.0
var turned: float = 0.0              # rad his shoulders have turned since the hit
var gives_at: float = 0.0            # s after the hit when his legs go for good
var off_balance: float = 0.0         # m his weight is going outside his feet (tests)
var missed: Array = []               # [time, m each step landed from where it had to] (tests)

var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _dur: float = 1.5
var _start: Vector3 = Vector3.INF
var _heading: Vector3 = Vector3.ZERO
var _facing: float = 0.0
var _spin: float = 0.0               # rad he turns round in all
var _weak: String = "lead"
var _tempo: float = 1.0
var _short: float = 1.0
var _late: float = 0.0
var _restless: bool = false
var _next: float = 0.0
var _lean_v: Vector3 = Vector3.ZERO
var _phase: Array[float] = [0.0, 0.0, 0.0, 0.0]
var _hz: Array[float] = [0.6, 0.45]
var _arm_rate: float = 1.7
var _arm_late: Dictionary = {"lead": 0.0, "rear": 0.0}
var _buckle: Dictionary = {}         # leg -> [when, how deep, how long]
var _steps: Dictionary = {"lead": 0, "rear": 0}
var _planned: Array[float] = []      # knees go at these times whatever he does
var _second: float = 0.12            # s between one leg going for good and the other
var _against_fence: bool = false


## `shot`: the way it drove him (flat, world). `across`: +1 .. -1 across him (his right = +). `room`: m behind him to the fence.
func begin(seed_value: int, seconds: float, shot: Vector3, across: float, from_below: bool, facing: float, room: float) -> void:
	_rng.seed = seed_value
	for i: int in 3: # (the first numbers from close seeds are close)
		_rng.randf()
	_dur = maxf(seconds, 0.5)
	_facing = facing
	var odds: Array[float] = [3.0, 3.0, 2.5, 1.5]
	if absf(across) > 0.3:
		odds = [1.2, 2.2, 1.5, 5.0]
	elif from_below:
		odds = [2.0, 3.0, 4.5, 0.5]
	if room < 0.7:
		odds[Style.HEELS] += 4.0
	style = _pick(odds)
	_weak = "lead" if _rng.randf() < 0.5 else "rear"
	var a_side: float = -1.0 if _rng.randf() < 0.5 else 1.0
	_tempo = _rng.randf_range(0.85, 1.2)
	_short = _rng.randf_range(0.7, 1.3)
	_arm_rate = _rng.randf_range(1.4, 2.1) * a_side
	_arm_late = {"lead": _rng.randf_range(-0.07, 0.09), "rear": _rng.randf_range(-0.07, 0.09)}
	for i: int in 4:
		_phase[i] = _rng.randf_range(0.0, TAU)
	_hz = [_rng.randf_range(0.5, 0.85), _rng.randf_range(0.35, 0.6)]
	_second = _rng.randf_range(0.08, 0.2)
	var me: Basis = Basis(Vector3.UP, facing)
	var last: float = 0.48
	_spin = _rng.randf_range(0.1, 0.35) * a_side
	match style:
		Style.HEELS:
			_heading = shot.rotated(Vector3.UP, _rng.randf_range(-0.45, 0.45))
		Style.WEAK_LEG:
			_heading = (me.x * _out(_weak) + shot * _rng.randf_range(0.1, 0.8)).normalized()
			last = 0.46
		Style.FORWARD:
			# Past the man in front of him, not into him.
			_heading = (-me.z).rotated(Vector3.UP, a_side * _rng.randf_range(0.8, 1.2))
			_spin = a_side * _rng.randf_range(0.4, 0.8)
			_second = _rng.randf_range(0.02, 0.07)
			last = 0.55
		Style.ROUND:
			var way: float = -signf(across) if absf(across) > 0.3 else a_side
			_spin = way * _rng.randf_range(1.4, 2.3)
			_heading = shot
	if room < 0.7:
		last += 0.08 # (down the fence takes longer)
	gives_at = maxf(_dur - last * _rng.randf_range(0.9, 1.1), _dur * 0.66)
	_planned = [_rng.randf_range(0.36, 0.46) * _dur, _rng.randf_range(0.56, 0.66) * _dur]


func _pick(odds: Array[float]) -> int:
	var all: float = 0.0
	for o: float in odds:
		all += o
	var at: float = _rng.randf() * all
	for i: int in odds.size():
		at -= odds[i]
		if at <= 0.0:
			return i
	return odds.size() - 1


static func _out(leg: String) -> float:
	return -1.0 if leg == "lead" else 1.0


static func _flat(v: Vector3) -> Vector3:
	return Vector3(v.x, 0.0, v.z)


## One physics step. `weight` and `speed`: where his weight is and goes. `feet`: leg -> its foot. `up`: the leg in the air ("" = none).
## `room`: m to the fence the way he is going. Returns the step he wants to take now: {} or {"leg", "to", "time", "lift"}.
func think(delta: float, t: float, weight: Vector3, speed: Vector3, feet: Dictionary, up: String, room: float) -> Dictionary:
	weight = _flat(weight)
	speed = _flat(speed)
	if _start == Vector3.INF:
		_start = weight
	var u: float = clampf(t / _dur, 0.0, 1.0)
	var lost: float = smoothstep(0.22, 0.85, u)
	var me: Basis = Basis(Vector3.UP, _facing + turned)
	var heading: Vector3 = _heading.rotated(Vector3.UP, turned * 0.8) if style == Style.ROUND else _heading
	turned = _spin * smoothstep(0.06, 0.95, u)

	# Where his weight is going, and where his feet can press.
	var going: Vector3 = weight + speed / TIP_RATE
	var off_ground: String = up
	for leg: String in ["lead", "rear"]: # (left behind on its toes and pulled up off the canvas as he stood up)
		if up == "" and (feet[leg] as Vector3).y > FOOT_UP and (feet[leg] as Vector3).y > (feet["rear" if leg == "lead" else "lead"] as Vector3).y:
			off_ground = leg
	var a: Vector3 = _flat(feet["lead"]) if off_ground != "lead" else _flat(feet["rear"])
	var b: Vector3 = _flat(feet["rear"]) if off_ground != "rear" else a
	var middle: Vector3 = (a + b) * 0.5
	var sway: float = lerpf(SWAY.x, SWAY.y, lost)
	var wander: Vector3 = me.x * sin(TAU * _hz[0] * t + _phase[0]) * sway + me.z * sin(TAU * _hz[1] * t + _phase[1]) * sway * 0.7
	var travelled: Vector3 = weight - _start
	var pull: float = {Style.HEELS: 0.13, Style.WEAK_LEG: 0.05, Style.FORWARD: 0.15, Style.ROUND: 0.08}[style] * smoothstep(0.05, 0.3, u)
	brakes = 1.0
	if travelled.dot(speed) > 0.0:
		if travelled.length() > TRAVEL:
			pull *= -0.5
		brakes = 1.0 + 5.0 * smoothstep(0.35, 0.85, travelled.length()) + 1.5 * smoothstep(0.5, 1.0, speed.length())
	var aim: Vector3 = middle + heading * pull + wander
	var want: Vector3 = going + (going - aim) * 0.9
	var on: Vector3 = Geometry3D.get_closest_point_to_segment(want, a, b)
	var sole: float = lerpf(SOLE.x, SOLE.y, lost)
	if off_ground != "":
		sole += 0.1 * (1.0 - smoothstep(0.35, 0.6, t)) # (caught on one leg, he gets the other one down before he goes)
	press = on + (want - on).limit_length(sole)
	var held: Vector3 = Geometry3D.get_closest_point_to_segment(going, a, b)
	off_balance = maxf(0.0, going.distance_to(held) - sole)

	_legs(t, a, b, off_ground, lost)
	_trunk(delta, t, u, lost, weight - middle + speed * 0.3, heading, me)
	_arms(t, u, weight - middle + speed * 0.3, me)
	neck = lerpf(1.0, 0.05, smoothstep(0.35, 0.75, u))
	_goes(t, heading, me, speed, room)

	if u > 0.45 and low > SUNK_FROM:
		sunk = minf(1.0, sunk + delta / 0.12)
	_late = _late + delta if off_balance > 0.015 or (off_ground != "" and up == "") else maxf(0.0, _late - delta * 2.0)
	# (Caught square on both feet he hardly has to move. Nobody stands that out quietly: he rocks and has to shuffle.)
	var taken: int = int(_steps["lead"]) + int(_steps["rear"])
	_restless = taken < 2 and u > (0.16 if taken == 0 else 0.4)
	if up != "" or t < _next or t > gives_at - 0.04 or (_late < lerpf(LATE.x, LATE.y, lost) * _tempo and not _restless):
		return {}
	return _step(t, lost, weight, going, feet, me, travelled, off_ground)


func _step(t: float, lost: float, weight: Vector3, going: Vector3, feet: Dictionary, me: Basis, travelled: Vector3, must: String) -> Dictionary:
	var time: float = lerpf(STEP_TIME.x, STEP_TIME.y, lost) * _tempo
	var catch: Vector3 = press + (going - press) * exp(TIP_RATE * time) - weight
	if _restless and catch.length() < 0.16:
		catch = (catch + _heading * 0.16).limit_length(0.2)
	var way: Vector3 = catch.normalized()
	catch = catch.limit_length(STEP_FAR)
	var best: String = ""
	var best_far: float = 0.0
	var best_to: Vector3 = Vector3.ZERO
	for leg: String in ["lead", "rear"]:
		var to: Vector3 = weight + catch + me.x * _out(leg) * lerpf(WIDTH.x, WIDTH.y, lost)
		var far: float = _flat(feet[leg]).distance_to(to)
		if (far > best_far and must == "") or leg == must:
			best = leg
			best_far = far
			best_to = to
	if best_far < STEP_MIN and must == "" and not _restless:
		return {}
	var past: float = lerpf(STEP_PAST.x, STEP_PAST.y * _short, lost)
	if travelled.length() > TRAVEL and travelled.dot(way) > 0.0:
		past = STEP_PAST.x * 1.5
	elif style == Style.FORWARD or style == Style.HEELS:
		past -= 0.03
	var error: float = lerpf(STEP_ERROR.x, STEP_ERROR.y, lost) * _rng.randf_range(0.5, 1.2)
	var wrong: Vector3 = way * past + Vector3.RIGHT.rotated(Vector3.UP, _rng.randf_range(0.0, TAU)) * error
	if best == _weak and style == Style.WEAK_LEG:
		wrong -= way * 0.05
	missed.append([t, wrong.length() if past < 0.0 else error])
	_steps[best] = int(_steps[best]) + 1
	_late = 0.0
	_next = t + time + lerpf(STEP_WAIT.x, STEP_WAIT.y, lost) * _tempo * _rng.randf_range(0.6, 1.6)
	return {"leg": best, "to": best_to + wrong, "time": time, "lift": lerpf(STEP_LIFT.x, STEP_LIFT.y, lost) * _rng.randf_range(0.7, 1.2)}


## A foot has come down: the knee over it may not take the weight.
func landed(leg: String, t: float) -> void:
	var u: float = t / _dur
	var gives: bool = _rng.randf() < lerpf(0.1, 0.65, smoothstep(0.2, 0.8, u))
	if style == Style.WEAK_LEG:
		gives = leg == _weak and t > 0.15
	if gives:
		_give(leg, t, smoothstep(0.1, 0.8, u))


func _give(leg: String, t: float, how: float) -> void:
	var deep: float = lerpf(0.62, 0.95, how) * _rng.randf_range(0.85, 1.1)
	var other: Array = _buckle.get("rear" if leg == "lead" else "lead", [-9.0, 0.0, 0.0])
	if low > 0.1 or t - float(other[0]) < 0.3: # (he gets back up from the last one first, or he'd sit down on his heels too soon)
		return
	if style == Style.WEAK_LEG:
		deep = minf(deep + 0.08, 0.92)
	_buckle[leg] = [t, minf(deep, 1.0), lerpf(0.09, 0.17, how) * _rng.randf_range(0.8, 1.3)]


func _legs(t: float, a: Vector3, b: Vector3, up: String, lost: float) -> void:
	var line: Vector3 = b - a
	var on_rear: float = clampf((press - a).dot(line) / maxf(line.length_squared(), 0.0001), 0.0, 1.0)
	if up != "":
		on_rear = 1.0 if up == "lead" else 0.0
	if not _planned.is_empty() and t > _planned[0]:
		_planned.pop_front()
		var loaded: String = "rear" if on_rear > 0.5 else "lead"
		_give(_weak if style == Style.WEAK_LEG else loaded, t, lost)
	for leg: String in ["lead", "rear"]:
		var holds: float = lerpf(1.0, 0.9, lost)
		if _buckle.has(leg):
			var k: Array = _buckle[leg]
			var s: float = t - float(k[0])
			holds *= 1.0 - float(k[1]) * smoothstep(0.0, BUCKLE_IN, s) * (1.0 - smoothstep(float(k[2]), float(k[2]) + BUCKLE_OUT, s))
		# And in the end for good: one leg first.
		var first: bool = leg == _weak
		var s2: float = t - gives_at - (0.0 if first else _second)
		var fade: float = 0.16 if style == Style.FORWARD else (0.2 if first else 0.28)
		if _against_fence:
			fade = 0.36
		legs[leg] = holds * (1.0 - smoothstep(0.0, fade, s2))
	carries = lerpf(legs["lead"], legs["rear"], on_rear)


## The trunk is thrown against the fall, the hips the other way, and both come back late and too far as it goes on.
func _trunk(delta: float, t: float, u: float, lost: float, off: Vector3, heading: Vector3, me: Basis) -> void:
	var to: Vector3 = (-off * lerpf(LEAN.x, LEAN.y, lost)).limit_length(LEAN_MAX)
	match style:
		Style.HEELS:
			to += heading * lerpf(0.02, 0.14, u)
		Style.WEAK_LEG:
			to += me.x * _out(_weak) * (1.0 - float(legs[_weak])) * 0.3
		Style.FORWARD:
			to += (-me.z * 0.6 + heading * 0.4) * lerpf(0.05, 0.5, smoothstep(0.1, 0.8, u))
	var slack: float = lerpf(0.05, 0.22, lost)
	to += me.x * sin(TAU * _hz[1] * 1.7 * t + _phase[2]) * slack + me.z * sin(TAU * _hz[0] * 1.3 * t + _phase[3]) * slack
	var w: float = TAU * lerpf(LEAN_HZ.x, LEAN_HZ.y, lost)
	_lean_v += ((to - lean) * w * w - _lean_v * 2.0 * w * lerpf(LEAN_DAMP.x, LEAN_DAMP.y, lost)) * delta
	lean = (lean + _lean_v * delta).limit_length(0.75)
	lean_hips = (-lean * 0.35 + off * 0.25).limit_length(0.3)


func _arms(t: float, u: float, off: Vector3, me: Basis) -> void:
	var mine: Vector3 = me.inverse() * off # x to his right, z behind him
	for side: String in ["lead", "rear"]:
		var k: float = _out(side)
		var late: float = float(_arm_late[side])
		var tries: float = 1.0 - smoothstep(ARMS_FROM + late, ARMS_TO + late, u)
		var round_: float = TAU * _arm_rate * t + _phase[2] + k * 0.9
		# Out to the side, the arm away from the fall higher; swung to the front as he goes back, and the other way about.
		var out: float = ARMS_UP + clampf(-mine.x * k * 2.5, -0.45, 0.5) + 0.32 * cos(round_)
		var front: float = 0.35 + clampf(mine.z * 2.2, -0.5, 0.8) + 0.5 * sin(round_)
		out = lerpf(0.2, out, tries)
		arms[side] = Vector3(k * sin(out) * cos(front), -cos(out), -sin(out) * sin(front)).normalized()
		elbows[side] = lerpf(0.3, 0.55 + 0.3 * sin(round_ + 1.0), tries)
		arm_tone[side] = lerpf(ARMS_TONE.y, ARMS_TONE.x, tries) * smoothstep(0.03, 0.2, t)


## The end: his trunk stops being held a little after (or before) his legs, and he goes the way he was going.
func _goes(t: float, heading: Vector3, me: Basis, speed: Vector3, room: float) -> void:
	var s: float = t - gives_at
	if s < 0.0:
		upright = lerpf(1.0, 0.6, clampf(t / gives_at, 0.0, 1.0))
		_against_fence = style != Style.FORWARD and room < 0.5
		topple = Vector3.ZERO
		return
	var wait: float = 0.2 if style == Style.FORWARD else 0.03
	var over: float = 0.36 if _against_fence else 0.28
	upright = 0.6 * (1.0 - smoothstep(wait, wait + over, s))
	var way: Vector3 = heading
	match style:
		Style.WEAK_LEG:
			way = me.x * _out(_weak) + heading * 0.4
		Style.FORWARD:
			way = -me.z + heading * 0.7
		Style.ROUND:
			way = heading + me.x * _out(_weak) * 0.8
	way = (way.normalized() + speed * 0.8).normalized()
	topple = way * smoothstep(wait, wait + 0.3, s) * (2.5 if _against_fence else 8.0)
	# (Sunk to his knees he could stay sat up on his heels for half a second, quite steady. A man who is out tips over.)
	topple *= 1.0 + SAT_UP * sits * smoothstep(0.15, 0.4, s)