extends RefCounted
## The guard between exchanges, alive (visual only). Two layers on top of the standing guard:
##   the rock     - the weight goes from the front foot to the back foot and round, over planted feet, the knees giving at
##                  each end. The hands float on their own, slightly slower clock, so the two never repeat together.
##   the gestures - every second or so a small one of its own: a paw with the lead hand, a twitch of the rear one, the gloves
##                  tapped together, a drop and circle, a dip, a shrug (clips in MotionClips.gd). Behind a raised guard: a peek,
##                  a squeeze, a sway.
##   the walk     - coming forward the lead hand feels out in front, backing off both come home high, circling the hand on the
##                  side he walks into comes up to the cheek.
##   pressure     - strikes coming at him one after another close the guard up; it opens again over a couple of seconds.
## Close to him it is tighter and quicker, far away looser with the hands lower; tired it slows down. It fades out in
## a tenth of a second for anything the fight asks for. No randomness: the order is scrambled from a counter.

const MotionClips := preload("res://world/MotionClips.gd")

const ROCK_TIME: float = 1.45        # s there and back, at medium range
const HANDS_CLOCK: float = 0.73      # the hands' clock runs at this share of twice the rock's
const BLEND_PER_S: float = 4.0       # in over ~0.25 s...
const FADE_PER_S: float = 10.0       # ...out over ~0.1 s
const GAP_MIN: float = 0.35          # s between two gestures
const GAP_MORE: float = 1.0
const SETTLE: float = 0.7            # s back in his stance after an exchange before the next one
const NEAR_M: float = 1.1            # this close he is tight...
const FAR_M: float = 1.9             # ...this far off he is loose
const LOOSE_LEAD: Vector3 = Vector3(-0.02, -0.05, -0.02)
const LOOSE_REAR: Vector3 = Vector3(0.015, -0.035, -0.01)
const TIGHT_LEAD: Vector3 = Vector3(0.015, 0.02, 0.02)
const TIGHT_REAR: Vector3 = Vector3(-0.015, 0.02, 0.0)

# What walking (forward, back, toward his rear side) and pressure add to the hands, the trunk and the hips.
const FWD_LEAD: Vector3 = Vector3(0.0, 0.01, -0.05)
const FWD_REAR: Vector3 = Vector3(-0.01, 0.015, 0.01)
const BACK_LEAD: Vector3 = Vector3(0.015, 0.035, 0.04)
const BACK_REAR: Vector3 = Vector3(-0.01, 0.035, 0.01)
const SIDE_NEAR: Vector3 = Vector3(0.012, 0.045, 0.01)  # (for the rear hand; mirrored for the lead one)
const SIDE_FAR: Vector3 = Vector3(0.01, 0.0, -0.025)
const BACK_ROT: Vector3 = Vector3(0.03, 0, 0)
const DRIFT_PER_S: float = 3.5
const PRESS_LEAD: Vector3 = Vector3(0.022, 0.045, 0.055)
const PRESS_REAR: Vector3 = Vector3(-0.022, 0.045, 0.005)
const PRESS_ROT: Vector3 = Vector3(-0.05, 0, 0)
const PRESS_OFF: Vector3 = Vector3(0, -0.022, 0.015)
const PRESS_PER_S: float = 3.0

const FREE: Array[String] = ["paw", "twitch", "drop", "double_paw", "dip", "touch", "paw", "shrug"]
const GUARDING: Array[String] = ["squeeze", "sway", "peek"]

# What it adds this frame.
var off: Vector3 = Vector3.ZERO      # hips (m)
var rot: Vector3 = Vector3.ZERO      # trunk (rad)
var lead: Vector3 = Vector3.ZERO     # hands (m)
var rear: Vector3 = Vector3.ZERO
var heels: Vector2 = Vector2.ZERO    # heel lift, lead and rear foot (m)

var still: bool = false             # hold it still (tests that measure what goes on top of it)
var gesture: String = ""             # what he is doing right now ("" = just rocking)
var _a: float = 0.0
var _b: float = 0.0
var _start: float = 0.0
var _body_w: float = 0.0
var _hand_w: float = 0.0
var _loose: float = 0.5
var _t: float = 0.0
var _wait: float = 0.6
var _n: int = 0
var _last: String = ""
var _g_w: float = 0.0
var _was_guarding: bool = false
var _drift: Vector2 = Vector2.ZERO  # smoothed walk: x toward his rear side, y forward (-1..1)
var _press: float = 0.0
var _trunk_w: float = 0.0
var _size: float = 1.0


## `start` (0..1): where in the rock this fighter begins, so the two are never in step.
func reset(start: float) -> void:
	_start = start
	_a = start * TAU
	_b = start * 5.0 + 1.0
	_body_w = 0.0
	_hand_w = 0.0
	_loose = 0.5
	_drift = Vector2.ZERO
	_press = 0.0
	_trunk_w = 0.0
	gesture = ""
	_t = 0.0
	_g_w = 0.0
	_wait = 0.4 + start * 0.6


## busy: something from the fight has the body. guarding: the guard is up. alarmed: a strike is on its way.
## walk: his velocity in his own space (m/s; x toward his rear side, -z forward). pressure: 0..1, how much has come at
## him lately. apart: metres between the two. tired: 0..1.
func step(delta: float, busy: bool, guarding: bool, alarmed: bool, walk: Vector3, pressure: float, apart: float, tired: float, calm: bool) -> void:
	if still:
		off = Vector3.ZERO
		rot = Vector3.ZERO
		lead = Vector3.ZERO
		rear = Vector3.ZERO
		heels = Vector2.ZERO
		return
	var walking: float = clampf(Vector2(walk.x, walk.z).length() / 0.4, 0.0, 1.0)
	var fresh: float = 1.0 - 0.65 * tired
	var want_body: float = 0.0 if busy else (1.0 - walking) * (0.6 if guarding else 1.0) * (0.35 if alarmed else 1.0) * fresh
	var want_hand: float = 0.0 if busy else (1.0 - 0.45 * walking) * (0.4 if guarding else 1.0) * (0.3 if alarmed else 1.0) * fresh
	_body_w = move_toward(_body_w, want_body, (BLEND_PER_S if want_body > _body_w else FADE_PER_S) * delta)
	_hand_w = move_toward(_hand_w, want_hand, (BLEND_PER_S if want_hand > _hand_w else FADE_PER_S) * delta)
	_loose = move_toward(_loose, clampf((apart - NEAR_M) / (FAR_M - NEAR_M), 0.0, 1.0) * (1.0 - pressure), 1.2 * delta)
	# The pace wanders a little, so it never settles into a metronome.
	var pace: float = lerpf(1.18, 0.9, _loose) * (1.0 - 0.4 * tired) * (1.0 + 0.16 * sin(_b * 0.31))
	_a = fposmod(_a + TAU * delta / ROCK_TIME * pace, TAU * 100.0)
	_b = fposmod(_b + TAU * delta / ROCK_TIME * pace * 2.0 * HANDS_CLOCK, TAU * 100.0)
	var big: float = 0.85 + 0.25 * sin(_a * 0.23 + 1.3)
	var s: float = sin(_a) # +1: weight on the front foot
	off = Vector3(-0.014 * sin(_a + 0.6), -0.007 - 0.013 * s * s, -0.032 * s) * _body_w * big
	rot = Vector3(-0.02 * s, 0.065 * sin(_a - 0.5), 0.018 * sin(_b * 0.5)) * _body_w * big
	heels = Vector2(0.022 * maxf(0.0, -s), 0.018 * maxf(0.0, s)) * _body_w
	lead = Vector3(0.013 * sin(_b), 0.02 * sin(_b + 0.9) + 0.008 * sin(2.0 * _a), -0.03 * maxf(0.0, sin(_a + 0.4)) + 0.008) * big
	rear = Vector3(-0.01 * sin(_b + 0.7), 0.017 * sin(_b + 2.4), -0.016 * sin(_a + 2.2)) * big
	if not guarding:
		lead += TIGHT_LEAD.lerp(LOOSE_LEAD, _loose)
		rear += TIGHT_REAR.lerp(LOOSE_REAR, _loose)
	lead *= _hand_w
	rear *= _hand_w
	_walk_and_pressure(delta, busy, guarding, alarmed, walk, pressure)
	_gestures(delta, busy or alarmed, guarding, walking, fresh * (0.5 if calm else 1.0))
	if busy:
		_wait = SETTLE


## The shape of the guard for where he is going and what has been coming at him.
func _walk_and_pressure(delta: float, busy: bool, guarding: bool, alarmed: bool, walk: Vector3, pressure: float) -> void:
	_drift = _drift.move_toward(Vector2(clampf(walk.x / 0.8, -1.0, 1.0), clampf(-walk.z / 0.8, -1.0, 1.0)), DRIFT_PER_S * delta)
	_press = move_toward(_press, pressure, PRESS_PER_S * delta)
	# (a block that answers a strike has its own hands: this steps aside for it)
	_trunk_w = move_toward(_trunk_w, 0.0 if busy else 0.25 if alarmed and guarding else 1.0, (BLEND_PER_S if not busy else FADE_PER_S) * delta)
	var walk_w: float = _trunk_w * (0.4 if guarding else 1.0) * (1.0 - 0.5 * _press)
	var fwd: float = maxf(_drift.y, 0.0) * walk_w
	var back: float = maxf(-_drift.y, 0.0) * walk_w
	var right: float = maxf(_drift.x, 0.0) * walk_w
	var left: float = maxf(-_drift.x, 0.0) * walk_w
	var mir: Vector3 = Vector3(-1, 1, 1)
	lead += FWD_LEAD * fwd + BACK_LEAD * back + SIDE_NEAR * mir * left + SIDE_FAR * mir * right
	rear += FWD_REAR * fwd + BACK_REAR * back + SIDE_NEAR * right + SIDE_FAR * left
	rot += BACK_ROT * back
	var press_w: float = _press * _trunk_w * (0.45 if guarding else 1.0) # (a raised guard is most of the way there)
	var room: Vector3 = Vector3(1, 1, 0) if guarding else Vector3.ONE # (those hands are close enough to him already)
	lead += PRESS_LEAD * room * press_w
	rear += PRESS_REAR * room * press_w
	rot += PRESS_ROT * press_w
	off += PRESS_OFF * press_w


func _gestures(delta: float, stop: bool, guarding: bool, walking: float, size: float) -> void:
	if guarding != _was_guarding:
		_was_guarding = guarding
		stop = true
	if stop:
		# Let go of it from where it is: the weight goes, the clip carries on until it is gone.
		_g_w = move_toward(_g_w, 0.0, FADE_PER_S * delta)
		if _g_w <= 0.0:
			gesture = ""
			_wait = 0.3
	if gesture == "":
		_wait -= delta
		if _wait > 0.0 or stop:
			return
		_n += 1
		var list: Array[String] = GUARDING if guarding else FREE
		# Any of them but the last one, a little bigger or smaller each time.
		var pick: int = int(_scatter(1.0) * float(list.size())) % list.size()
		if list[pick] == _last:
			pick = (pick + 1) % list.size()
		gesture = list[pick]
		_last = gesture
		_size = lerpf(0.75, 1.2, _scatter(2.0))
		_t = 0.0
		_g_w = 1.0
	_t += delta / MotionClips.length(gesture)
	if _t >= 1.0:
		gesture = ""
		_wait = GAP_MIN + GAP_MORE * _scatter(3.0)
		return
	var c: Dictionary = MotionClips.sample(gesture, _t)
	var w: float = _g_w * size * _size * (1.0 - 0.7 * _press)
	lead += (c["lead_hand"] as Vector3) * w
	rear += (c["rear_hand"] as Vector3) * w
	rot += (c["rot"] as Vector3) * w
	off += (c["off"] as Vector3) * w * (1.0 - walking)


## 0..1, scrambled from the count of gestures: looks random, is the same every time.
func _scatter(salt: float) -> float:
	return fposmod(sin(float(_n) * 12.9898 + _start * 78.233 + salt * 37.719) * 43758.5453, 1.0)
