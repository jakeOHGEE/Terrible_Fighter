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
## No two steps are the same and no two men walk alike. Three things are laid over the plain walk:
##   the man    - his own stride, bounce, arms, posture and a left side that isn't quite his right one (_get_to_know). The
##                two in a fight always come out on opposite sides of the middle.
##   the moment - how this fight has treated him: worn out, hurt leg (he limps), hurt ribs (a hand on them), just been down, just
##                dropped the other man, on his way out for the next round (_how_is_he).
##   the step   - each one a little longer, quicker, wider or higher than the last, drifting rather than jumping (_roll_step).
## Plus where he looks (_look_about) and now and then a small thing of his own (_things). All of it comes from `who` and what
## the sim says, never from chance: the same fight looks the same every time. Where he is and how fast he goes stays the sim's.
##
## FighterRig asks it for the way he faces (face), hands it the feet while he strolls (feet) and adds the rest in _pose.

const Cfg := preload("res://sim/FightConfig.gd")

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
# Away from a man he has just put down: nobody is hurrying him (Cfg.KD_WALK_TURN_FRAMES).
const EASY_OMEGA: float = 7.5
const EASY_FAST: float = 4.4
const EASY_READY: Vector2 = Vector2(10.0, 5.3) # back at his mark, the fight about to go on: omega, and rad/s at the most
const EASY_LEGS_PER_S: float = 2.8
const EASY_ARMS_PER_S: float = 1.9
# Before that he stands there and looks at him: his hands come down some of the way, some men's more than others'.
const WATCH_ARMS_PER_S: float = 1.3
const WATCH_ARMS: Vector2 = Vector2(0.18, 0.72) # least, most
const WATCH_DOWN: float = -0.3        # rad his chin comes down to look at him there
const WATCH_OMEGA: float = 6.0
const LEGS_PER_S: float = 4.5         # stance to stroll and back
const ARMS_DOWN_PER_S: float = 3.0
const ARMS_UP_PER_S: float = 2.8
const GUARD_AT_M: float = 0.55        # this close to his mark after a count the hands come up again

# What the trunk and arms do at full stride.
const HIP_TURN: float = 0.15          # rad
const SHOULDER_TURN: float = 0.09
const ARM_SWING: float = 0.18         # m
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

# The man himself: how far his own way of walking goes from the plain one, either way.
const OWN_STRIDE: float = 0.04        # share of a step: long and slow, or short and quick
const OWN_WIDE: float = 0.018         # m
const OWN_SWING: float = 0.3          # share of the arm swing
const OWN_CARRY: float = 0.045        # m the hands hang lower, or are carried higher with the elbows bent
const OWN_POSTURE: float = 0.032      # rad: chest up, or a bit round in the shoulders
const OWN_TOE: float = 0.07           # rad
const OWN_UNEVEN: float = 0.022       # share of a step his left and right differ by...
const OWN_ARM: float = 0.2            # ...and his arms, share of their swing
const BUILD_STRIDE: Array[float] = [-0.08, -0.05, -0.03] # light, middle, heavy: short quick steps, or long slow ones...
const BUILD_ARMS: Array[float] = [20.0, 18.0, 15.5]     # ...and how quickly the arms swing with them (rad/s: a heavy arm trails)
const STRIDE_LEAST: float = 0.84
const STRIDE_MOST: float = 1.005      # (longer than this and the leg he leaves behind runs out)

# One step and the next: this much either way, drifting (real walking wanders a few percent, most of all in width).
const DRIFT: float = 0.55             # how much of a new roll each step brings: under 1 it goes by the last one too
const STEP_TIME: float = 0.04         # share
const STEP_LONG: float = 0.018        # m further out or nearer
const STEP_WIDE: float = 0.022        # m
const STEP_HIGH: float = 0.3          # share of the lift
const STEP_TOE: float = 0.05          # rad
const STEP_ARM: float = 0.16          # share of the arm swing

# Over the leg that carries him.
const SWAY: float = 0.013             # m the hips go over it, on top of FighterRig._weight_shift...
const SHOULDER_ROLL: float = 0.042    # ...and rad the shoulders lean out over it: they roll as he walks
const BOUNCE: float = 0.003           # m
const BEND_SHORT: float = 0.1         # round a bend his steps are this much shorter (share)...
const BEND_RATE: float = 1.6          # ...turning at this many rad/s
const SWAY_OMEGA: float = 15.0
const BACK_SWING: float = 0.8         # an arm swings back this much of what it swings forward
const ARM_DAMP: float = 0.42          # under 1: it swings on a little when he stops
const ARM_AHEAD_S: float = 0.11       # s his arms go by where the legs will be: the hands follow their mark a little late...
const ARM_EVEN: float = 0.68          # ...and this takes out again what that and the swinging add to how far they go

# How the fight has gone.
const LEG_HURTS: Vector2 = Vector2(0.3, 0.8) # share of the legs' health gone: from here on he limps, from there he can hardly walk on it
const RIBS_HURT: Vector2 = Vector2(0.4, 0.85)
const SORE_SIDE: String = "lead"      # leg kicks land on the front leg
const LIMP_QUICK: float = 0.24        # the good foot hurries past (share of its step)...
const LIMP_SLOW: float = 0.1          # ...the sore one takes its time...
const LIMP_OFF: float = 0.5           # ...and is picked up again this much sooner
const LIMP_SHORT: float = 0.07        # all his steps are this much shorter (share)
const LIMP_NEAR: float = 0.13         # m the good foot comes down short
const LIMP_DIP: float = 0.04          # m he sinks onto the sore leg...
const LIMP_LEAN: float = 0.14         # ...and rad he leans over it
const RIBS: Vector3 = Vector3(0.185, 0.25, -0.1) # the hand that holds them (hip space, his right)
const RIBS_ELBOW: Vector3 = Vector3(0.4, -0.7, 0.7)
const RIBS_BEND: float = 0.09         # rad he folds over them
const SPENT_FADES: float = 0.03       # a second: the bell gives him his wind back, he still walks like a tired man
const MOMENT_PER_S: float = 1.6
const DROOP: float = 0.06             # rad his shoulders come forward worn out, or after he has been down
const CHEST_UP: float = 0.05          # rad after dropping the other man

# Where he looks (rad on his neck).
const NECK_TURNS: float = 0.72
const BEHIND_HIM: float = 2.4         # rad: the other man is further round than this
const LOOK_DOWN: float = -0.2
const LOOK_OMEGA: float = 7.5
const TURN_LOOK_OMEGA: float = 11.0
const LOOK_S: Vector2 = Vector2(0.55, 1.5) # s before he looks somewhere else: at least, and up to this much more
const HEAD_STEADY: float = 0.75       # share of what the trunk does that the head doesn't
const TURN_SHOULDERS: float = 0.2     # coming round: rad the shoulders are ahead of the hips, after the head
const TURN_OWN: float = 0.1           # share one man comes round quicker, the other slower
const TURN_ABOUT: float = 2.7         # rad: further round than this he may as well go the other way about
const TURN_FROM: float = 0.3          # rad still to go: more than this and his head goes first

# Small things of his own, one at a time and never both men at once: how long each takes (s).
const THINGS: Dictionary = {"shake": 0.95, "shoulders": 1.0, "nose": 0.85, "breath": 1.5, "neck": 1.2}
const THING_WALKS: float = 0.6        # share of his walks that have one...
const THING_FROM: Vector2 = Vector2(0.4, 0.7) # ...this long after setting off: at least, and up to this much more
const THING_RESTS: Vector2 = Vector2(1.3, 0.8) # the same standing in his corner: over before he walks out again
const THING_WAITS: float = 0.2        # s he holds one back while the other man is at his; after that he lets it be
const NOSE_ROUND: Vector3 = Vector3(0.03, 0.0, -0.09) # ...and how far out it goes round his chest on the way (m)
const NOSE: Vector3 = Vector3(0.06, 0.66, -0.17) # the glove across it (hip space, his right)

var resting: bool = false             # no fighting right now (the break, or a count and the walk back after it): set by the arena
var ready_soon: bool = false          # ...but it is about to start again: hands up
var watching: bool = false            # he has put the other one down and is taking that in: set by the arena
var unhurried: bool = false           # this walk is the one after a knockdown: set by the arena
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
var _at_was: Vector3 = Vector3.INF
var _going: Vector3 = Vector3.ZERO    # m/s, smoothed

var who: int = 0                      # this fight's seed * 2 + which of the two he is: set by the arena before the fight
var calm: bool = false                # the reduced motion setting: no small things, half the sway, less looking about
var toe: Dictionary = {"lead": TOE_OUT, "rear": -TOE_OUT} # rad each foot points out (changes only while it is in the air)
var head: Vector3 = Vector3.ZERO      # rad, on his neck
var thing: String = ""                # the small thing he is doing ("" = none)
var limp: float = 0.0                 # 0..1
var step_n: int = 0                   # steps this walk
var _man: Dictionary = {}             # the man: each -1..1
var _now: Dictionary = {}             # the moment: each 0..1, eased...
var _then: Dictionary = {}            # ...towards these
var _build: int = 1
var _walk: int = 0                    # this walk's number, scrambled with how he is
var _walk_n: int = 0
var _walking: bool = false
var _spent: float = 0.0
var _downs: int = 0
var _pace_of: Dictionary = {"lead": 1.0, "rear": 1.0} # this step's time against a plain one
var _near: Dictionary = {"lead": 0.0, "rear": 0.0}    # m it comes down further out (+) or nearer
var _wide: Dictionary = {"lead": WIDE, "rear": WIDE}
var _arm: Dictionary = {"lead": 0.0, "rear": 0.0}     # -1..1, forward +: each arm swings on its own
var _arm_v: Dictionary = {"lead": 0.0, "rear": 0.0}
var _arm_size: float = 1.0
var _side: float = 0.0                # -1 over his left leg .. 1 over his right one
var _side_v: float = 0.0
var _off_way: float = 0.0             # rad he still has to come round
var _twist: float = 0.0
var _about: float = 0.0               # which way round he turns when it is as far either way (0 = the shorter one)
var _bend: float = 0.0                # 0..1: how sharply he is walking round
var _look: Vector2 = Vector2.ZERO     # yaw, pitch he is looking (rad)
var _look_v: Vector2 = Vector2.ZERO
var _look_at: String = "ahead"
var _look_left: float = 0.0
var _look_n: int = 0
var _thing_t: float = 0.0
var _thing_side: String = "rear"
var _thing_in: float = INF            # s until the next one
var _thing_n: int = 0


func _init() -> void:
	_get_to_know()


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
	_t = 0.0
	_going = Vector3.ZERO
	_at_was = Vector3.INF
	_last = "rear"
	heel = {"lead": 0.0, "rear": 0.0}
	toe = {"lead": TOE_OUT, "rear": -TOE_OUT}
	head = Vector3.ZERO
	limp = 0.0
	step_n = 0
	_walk = 0
	_walk_n = 0
	_walking = false
	_spent = 0.0
	_downs = 0
	_now = {}
	_then = {}
	_pace_of = {"lead": 1.0, "rear": 1.0}
	_near = {"lead": 0.0, "rear": 0.0}
	_wide = {"lead": WIDE, "rear": WIDE}
	_thing_n = 0
	_look_n = 0
	_let_go()
	_get_to_know()


## Nothing left of the walk in his arms, trunk and head.
func _let_go() -> void:
	_arm = {"lead": 0.0, "rear": 0.0}
	_arm_v = {"lead": 0.0, "rear": 0.0}
	_arm_size = 1.0
	_side = 0.0
	_side_v = 0.0
	_bend = 0.0
	_off_way = 0.0
	_twist = 0.0
	_about = 0.0
	head = Vector3.ZERO
	_look = Vector2.ZERO
	_look_v = Vector2.ZERO
	_look_at = "ahead"
	_look_left = 0.0
	thing = ""
	_thing_in = INF
	_walking = false


## 0..1, always the same for the same three numbers.
static func _dice(a: int, b: int, c: int) -> float:
	var h: int = (a * 374761393 + b * 668265263 + c * 1274126177) & 0x7FFFFFFFFFFF
	h = ((h ^ (h >> 13)) * 1103515245 + 12345) & 0x7FFFFFFFFFFF
	h = ((h ^ (h >> 17)) * 668265263) & 0x7FFFFFFFFFFF
	return float((h ^ (h >> 16)) & 0xFFFFFF) / float(0xFFFFFF)


## His own way of walking. For each trait one of the two is above the middle and the other below it, by at least a bit.
func _get_to_know() -> void:
	var fight: int = who >> 1
	var k: int = 0
	for trait_name: String in ["stride", "wide", "swing", "carry", "posture", "toe", "roll", "bounce", "uneven", "arm"]:
		k += 1
		var up: bool = (_dice(fight, k, 7) < 0.5) == ((who & 1) == 0)
		_man[trait_name] = (0.4 + 0.6 * _dice(who, k, 11)) * (1.0 if up else -1.0)


## What the fight has done to him, read as he sets off.
func _how_is_he(f: Object, o: Object, at: Vector3, goal: Vector3) -> void:
	_walk_n += 1
	step_n = 0
	_walk = int(_dice(who, _walk_n, f.hp_head + f.hp_body * 1009 + f.hp_legs * 9176 + f.stamina * 31 + f.damage_dealt * 57) * 1.0e6)
	_build = clampi(f.weight_class, 0, 2)
	var been_down: bool = f.knockdowns > _downs
	_downs = f.knockdowns
	var score: float = 0.0
	if o != null:
		score = float((f.hp_head + f.hp_body) - (o.hp_head + o.hp_body)) / float(Cfg.MAX_HP_HEAD)
	_then = {
		"spent": _spent,
		"down": 1.0 if been_down else clampf(0.3 * float(f.round_knockdowns) - 0.4 * score, 0.0, 0.7),
		"up": 1.0 if o != null and o.kd_timer > 0 else clampf(score * 1.2, 0.0, 0.7),
		"out": 1.0 if (at + goal).length() < at.length() - 0.5 and not been_down else 0.0,
		"leg": smoothstep(LEG_HURTS.x, LEG_HURTS.y, 1.0 - float(f.hp_legs) / float(Cfg.MAX_HP_LEGS)),
		"ribs": smoothstep(RIBS_HURT.x, RIBS_HURT.y, 1.0 - float(f.hp_body) / float(Cfg.MAX_HP_BODY)),
		"nose": 1.0 if f.face_bleed[0] > 0 or f.face_bleed[1] > 0 else 0.0,
	}
	if legs <= 0.0 or _now.is_empty():
		_now = _then.duplicate() # (nothing of it shows yet)
	_arm_size = 1.0
	_look_at = "ahead"
	_look_left = 0.3
	_thing_in = THING_FROM.x + THING_FROM.y * _dice(_walk, 1, 3) if _dice(_walk, 2, 3) < THING_WALKS else INF


func _is(what: String) -> float:
	return float(_now.get(what, 0.0))


## Everything about the next step that isn't the same as the last one.
func _roll_step(side: String) -> void:
	step_n += 1
	var s: float = -1.0 if side == "lead" else 1.0
	var own: float = 1.0 + OWN_STRIDE * float(_man["stride"]) + BUILD_STRIDE[_build] - 0.05 * _is("down") - 0.03 * _is("spent") - LIMP_SHORT * _is("leg") - BEND_SHORT * _bend
	var quick: float = own + OWN_UNEVEN * float(_man["uneven"]) * s + STEP_TIME * _drift(0)
	limp = _is("leg")
	var sore: bool = side == SORE_SIDE
	_pace_of[side] = clampf(quick, STRIDE_LEAST, STRIDE_MOST) * (1.0 + (LIMP_SLOW if sore else -LIMP_QUICK) * limp)
	_near[side] = STEP_LONG * _drift(1) - (0.0 if sore else LIMP_NEAR * limp)
	_wide[side] = WIDE + OWN_WIDE * float(_man["wide"]) + STEP_WIDE * _drift(2) + 0.012 * maxf(_is("down"), limp)
	toe[side] = -s * (TOE_OUT + OWN_TOE * float(_man["toe"]) + STEP_TOE * _drift(3))
	_arm_size = 1.0 + STEP_ARM * _drift(4)


## -1..1, wandering from step to step.
func _drift(what: int) -> float:
	var x: float = float(step_n) * DRIFT + 0.5
	var k: int = floori(x)
	return lerpf(_dice(_walk, k, what + 20), _dice(_walk, k + 1, what + 20), smoothstep(0.0, 1.0, x - float(k))) * 2.0 - 1.0


## The weights, and the way he faces (yaw, -Z forward). at / opp: where the two are; free: he is up on his feet.
## o: the other man's state; quiet: he is doing one of his small things (they never do that together).
func face(f: Object, at: Vector3, opp: Vector3, was: float, free: bool, delta: float, o: Object = null, quiet: bool = false) -> float:
	_t += delta
	_spent = maxf(1.0 - float(f.stamina) / float(Cfg.MAX_STAMINA), _spent - SPENT_FADES * delta)
	if _at_was == Vector3.INF:
		_at_was = at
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
		_let_go()
		return at_him
	var walking: bool = f.walk_t > 0
	var goal: Vector3 = Vector3(float(f.walk_x) * 0.001 - at.x, 0.0, float(f.walk_y) * 0.001 - at.z)
	on = walking or resting
	if walking and not _walking:
		_how_is_he(f, o, at, goal)
	elif _walking and not walking:
		_thing_in = THING_RESTS.x + THING_RESTS.y * _dice(_walk, 5, 3)
	_walking = walking
	for what: String in _then:
		_now[what] = move_toward(_is(what), float(_then[what]), MOMENT_PER_S * delta)
	legs = move_toward(legs, 1.0 if on else 0.0, (EASY_LEGS_PER_S if on and unhurried else LEGS_PER_S) * delta)
	var hang: bool = resting and not ready_soon if not walking else not ready_soon and (resting or goal.length() > GUARD_AT_M)
	if watching and not hang:
		arms = move_toward(arms, lerpf(WATCH_ARMS.x, WATCH_ARMS.y, _dice(who, f.damage_dealt, 31)), WATCH_ARMS_PER_S * delta)
	else:
		arms = move_toward(arms, 1.0 if hang else 0.0, ((EASY_ARMS_PER_S if unhurried else ARMS_DOWN_PER_S) if hang else ARMS_UP_PER_S) * delta)
	if not on:
		stride = move_toward(stride, 0.0, 4.0 * delta)
		swing = move_toward(swing, 0.0, 4.0 * delta)
		over = move_toward(over, 0.0, 4.0 * delta)
	_things(delta, quiet)
	_look_about(delta, wrapf(at_him - (_yaw if _turned else was), -PI, PI), walking)
	if walking and not _turned:
		_turned = true
		_yaw = was
		_yaw_v = 0.0
	if not _turned:
		_off_way = 0.0
		return at_him
	var want: float = at_him
	if walking and goal.length() > 0.12:
		want = atan2(-goal.x, -goal.z)
		if _going.length() > GOES_FROM: # (round the other man he looks where he is going, not at his corner)
			want = lerp_angle(want, atan2(-_going.x, -_going.z), GOES_LOOK * smoothstep(GOES_FROM, GOES_FULL, _going.length()))
	elif walking:
		want = _yaw # (the last hand's breadth: he doesn't spin round on it)
	var off: float = wrapf(want - _yaw, -PI, PI)
	if not on or absf(off) < TURN_ABOUT - 0.5:
		_about = 0.0
	elif absf(off) > TURN_ABOUT and _about == 0.0:
		# (Out of his stance to his right, where the back foot is: the other way round he would cross his legs. In his corner as he likes.)
		_about = -1.0 if walking or _dice(_walk, 2, 15) < 0.5 else 1.0
	if off * _about < 0.0:
		off += TAU * _about
	var omega: float = (EASY_OMEGA if unhurried else TURN_OMEGA) * (1.0 + TURN_OWN * float(_man["bounce"])) if on else TURN_READY
	var fast: float = (EASY_FAST if unhurried else TURN_FAST) * (1.0 + TURN_OWN * float(_man["bounce"]))
	if unhurried and not on:
		omega = EASY_READY.x
		fast = EASY_READY.y
	var steps: int = clampi(ceili(delta * 240.0), 1, 12)
	for k: int in steps:
		var h: float = delta / float(steps)
		_yaw_v += (off * omega * omega - _yaw_v * 2.0 * omega) * h
		if on or unhurried:
			_yaw_v = clampf(_yaw_v, -fast, fast)
		_yaw += _yaw_v * h
		off -= _yaw_v * h
	_yaw = wrapf(_yaw, -PI, PI)
	_off_way = off
	if not on and absf(off) < 0.004 and absf(_yaw_v) < 0.05:
		_turned = false # facing him again
		return at_him
	return _yaw


## The feet, instead of the shuffle. body: his feet-space transform; vel: how fast he is really going; turn: rad/s he is
## coming round at; ft: FighterRig._feet.
func feet(delta: float, body: Transform3D, vel: Vector3, turn: float, ft: Dictionary, yaw: float) -> void:
	var speed: float = vel.length()
	_bend = lerpf(_bend, clampf(absf(turn) / BEND_RATE, 0.0, 1.0), 1.0 - exp(-10.0 * delta))
	var moving: bool = speed > MOVING
	var dir: Vector3 = vel / speed if moving else -body.basis.z.normalized()
	if delta > 0.0:
		_gain = clampf(lerpf(_gain, clampf((speed - _speed_was) / delta, -30.0, 30.0), 1.0 - exp(-14.0 * delta)), -GAIN_MAX, GAIN_MAX)
	_speed_was = speed
	var pace: float = clampf(speed + maxf(0.0, _gain) * SOON_S, 0.35, PACE)
	var step_s: float = STEP_S * pow(PACE / pace, STEP_SLOWER) if moving else TURN_STEP_S
	var plain: float = step_s
	var half: float = speed * step_s * AHEAD * lerpf(float(_pace_of["lead"]), float(_pace_of["rear"]), 0.5)
	var at: Vector3 = body.origin
	var in_air: bool = false
	var lag: Dictionary = {}
	var off: Dictionary = {}
	for side: String in ["lead", "rear"]:
		var q: Dictionary = ft[side]
		step_s = plain * float(_pace_of[side]) if moving else plain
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
			if float(lag[back]) >= half * (1.0 - LIMP_OFF * limp if back == SORE_SIDE else 1.0) * (0.97 + PUSH_OFF * (1.0 - clampf(_gain / EARLY_GAIN, 0.0, 1.0))) or over_front or not _was_moving:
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
			if moving:
				_roll_step(go)
				step_s = plain * float(_pace_of[go])
			else:
				step_s = plain
			q["from"] = q["planted"]
			q["dur"] = step_s * SWING / LAND
			q["t"] = 0.0
			q["to"] = _spot(go, body, at, vel, dir, half, turn, step_s * SWING, moving)
			q["arc"] = (LIFT + LIFT_PER_M * (q["to"] as Vector3).distance_to(q["from"])) * (1.0 + STEP_HIGH * _drift(5) - 0.25 * _is("spent"))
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
		swing = lerpf(swing, clampf(stride + (stride - before) / delta * (ARM_AHEAD_S + 2.0 * ARM_DAMP / _arm_omega()), -1.6, 1.6), 1.0 - exp(-40.0 * delta))
	var carries: float = 0.0
	for side: String in ["lead", "rear"]:
		var t: float = float(ft[side]["t"])
		if moving and t >= 0.0:
			carries += sin(PI * clampf(t, 0.0, 1.0)) * (1.0 if side == "lead" else -1.0) * clampf(speed / PACE, 0.0, 1.0)
	var parts: int = clampi(ceili(delta * 240.0), 1, 12)
	var h: float = delta / float(parts)
	for k: int in parts:
		_side_v += ((carries - _side) * SWAY_OMEGA * SWAY_OMEGA - _side_v * 2.0 * SWAY_OMEGA) * h
		_side += _side_v * h
	over = lerpf(over, (1.0 - absf(want)) * clampf(speed / PACE, 0.0, 1.0) if moving else 0.0, 1.0 - exp(-18.0 * delta))


## Where a foot belongs `left` seconds from now.
func _spot(side: String, body: Transform3D, at: Vector3, vel: Vector3, dir: Vector3, half: float, turn: float, left: float, moving: bool) -> Vector3:
	var s: float = -1.0 if side == "lead" else 1.0
	var p: Vector3
	if moving:
		p = at + vel * left + dir * (maxf(_gain * left, -vel.length()) * left * 0.5 + half * (1.0 - PUSH_OFF) + float(_near[side]) * clampf(half / HALF_STEP, 0.0, 1.0)) + dir.cross(Vector3.UP) * s * float(_wide[side])
	else:
		p = at + Basis(Vector3.UP, clampf(turn * left, -0.9, 0.9)) * (body.basis * Vector3(s * REST_WIDE, 0.0, s * REST_BACK))
	p.y = 0.07
	return p


## A foot swings evenly: off the canvas slowly, quickest as it passes the other, slowly down.
static func ease_in_out(a: float) -> float:
	return a * a * (3.0 - 2.0 * a)


## The arms, trunk and head for this frame: before hand(), trunk() and the rest are asked.
func carry(delta: float) -> void:
	var omega: float = _arm_omega()
	var parts: int = clampi(ceili(delta * 240.0), 1, 12)
	var h: float = delta / float(parts)
	for side: String in ["lead", "rear"]:
		var want: float = swing * (-1.0 if side == "lead" else 1.0) # his left arm goes forward with his right foot
		for k: int in parts:
			_arm_v[side] = float(_arm_v[side]) + ((want - float(_arm[side])) * omega * omega - float(_arm_v[side]) * 2.0 * ARM_DAMP * omega) * h
			_arm[side] = clampf(float(_arm[side]) + float(_arm_v[side]) * h, -2.0, 2.0)
	var ease: float = 1.0 - exp(-9.0 * delta)
	_twist = lerpf(_twist, clampf(_off_way, -1.0, 1.0) * TURN_SHOULDERS, ease)


## How quickly his arms swing by themselves (rad/s).
func _arm_omega() -> float:
	return BUILD_ARMS[_build] - 2.0 * _is("spent")


func _sway_size() -> float:
	return (1.0 + 0.55 * float(_man["roll"]) + 0.35 * _is("up") + 0.25 * _is("spent")) * (0.5 if calm else 1.0)


## A hanging hand (hip space): it swings against the leg on its own side.
func hand(side: String, tired: float) -> Vector3:
	var s: float = -1.0 if side == "lead" else 1.0
	var fwd: float = float(_arm[side]) * ARM_EVEN * _arm_size * (1.0 + OWN_SWING * float(_man["swing"])) * (1.0 + OWN_ARM * float(_man["arm"]) * s) \
		* (1.0 - 0.25 * _is("down") + 0.2 * _is("up"))
	if fwd < 0.0:
		fwd *= BACK_SWING
	var up: float = OWN_CARRY * float(_man["carry"]) + 0.035 * _is("out") - 0.02 * _is("spent")
	var at: Vector3 = HAND + HAND_TIRED * tired + Vector3(0.0, up, -absf(up) * 0.9 if up > 0.0 else 0.0)
	at = at * Vector3(s, 1, 1) + Vector3(-s * 0.03 * maxf(0.0, fwd), ARM_BEND * maxf(0.0, fwd), -ARM_SWING * fwd)
	if side == _ribs_hand():
		at = at.lerp(RIBS * Vector3(s, 1, 1), 0.95 * _is("ribs"))
	if thing != "":
		var w: float = _thing_w()
		var mine: bool = side == _thing_side
		match thing:
			"shake":
				if mine:
					at += Vector3(s * (0.1 + 0.08 * sin(_thing_t * 22.0)), -0.02, -0.06 + 0.07 * cos(_thing_t * 22.0)) * w
			"shoulders":
				at += Vector3(s * 0.02, 0.035, -0.02) * w
			"nose":
				if mine:
					at = at.lerp(NOSE * Vector3(s, 1, 1) + Vector3(-s * 0.07 * sin(_thing_t / float(THINGS["nose"]) * TAU), 0.0, 0.0), w)
					at += NOSE_ROUND * Vector3(s, 1, 1) * 4.0 * w * (1.0 - w)
			"breath":
				at += Vector3(s * 0.035, 0.03, 0.0) * w
	return at


func elbow(side: String) -> Vector3:
	var s: Vector3 = Vector3(-1.0 if side == "lead" else 1.0, 1, 1)
	var e: Vector3 = ELBOW * s
	if side == _ribs_hand():
		e = e.lerp(RIBS_ELBOW * s, _is("ribs"))
	if thing == "nose" and side == _thing_side:
		e = e.lerp(Vector3(0.7, -1.0, 0.1) * s, _thing_w())
	return e


func hand_back(side: String) -> Vector3:
	var s: Vector3 = Vector3(-1.0 if side == "lead" else 1.0, 1, 1)
	var b: Vector3 = HAND_BACK * s
	if side == _ribs_hand():
		b = b.lerp(Vector3(0.5, 0.0, -1.0) * s, _is("ribs"))
	if thing == "nose" and side == _thing_side:
		b = b.lerp(Vector3(0.6, 0.2, -1.0) * s, _thing_w())
	return b


## Which hand he holds his ribs with, on its own side of him.
func _ribs_hand() -> String:
	return "rear" if _dice(who, 91, 5) < 0.5 else "lead"


## What the trunk adds: x lean, y shoulders against the stride, z over the leg that carries him.
func trunk() -> Vector3:
	var stand: float = 1.0 - clampf(absf(stride) + over, 0.0, 1.0)
	var r: Vector3 = Vector3(lerpf(LEAN, SLUMP, stand) - BREATH * (1.0 + 0.8 * _is("spent")) * sin(_t * BREATH_RATE) * stand, SHOULDER_TURN * (1.0 + 0.45 * float(_man["swing"])) * stride, 0.0)
	r.x += OWN_POSTURE * float(_man["posture"]) + CHEST_UP * _is("up") - DROOP * maxf(_is("spent"), _is("down")) - RIBS_BEND * _is("ribs")
	r.y += _twist
	r.z += _rolls() + 0.06 * _is("ribs") * (1.0 if _ribs_hand() == "lead" else -1.0)
	if thing != "":
		var w: float = _thing_w()
		var a: float = _thing_t / float(THINGS[thing])
		match thing:
			"shoulders":
				r += Vector3(0.035 * cos(a * TAU), 0.11 * sin(a * TAU), 0.08 * sin(a * TAU)) * w
			"breath":
				r.x += lerpf(0.075, -0.05, smoothstep(0.4, 0.75, a)) * w
			"shake":
				r.z += 0.03 * w * (1.0 if _thing_side == "lead" else -1.0)
	return r * legs


## How far his shoulders are out over the leg that carries him (rad).
func _rolls() -> float:
	return -SHOULDER_ROLL * _sway_size() * _side + LIMP_LEAN * limp * maxf(0.0, -_side)


## ...which his hips don't go along with.
func hips_level() -> float:
	return -_rolls() * legs


## How far the hips turn with the leg that is in front (rad, on top of the trunk).
func hips() -> float:
	return -((HIP_TURN + SHOULDER_TURN * (1.0 + 0.45 * float(_man["swing"]))) * stride + _twist * 0.8) * legs


## Where his hips are carried (m): taller than in his stance, over the leg that has his weight, sinking onto a sore one.
func hips_at() -> Vector3:
	var w: float = smoothstep(0.0, 1.0, legs)
	var up: float = TALL + BOUNCE * float(_man["bounce"]) * (absf(_side) - 0.5) * (0.5 if calm else 1.0) - 0.012 * _is("spent")
	up -= LIMP_DIP * limp * maxf(0.0, -_side)
	return Vector3(SWAY * _sway_size() * _side, up, 0.0) * w


## A small thing under way: 0 as it starts and ends, and nothing of it once his hands go up.
func _thing_w() -> float:
	if thing == "":
		return 0.0
	var a: float = _thing_t / float(THINGS[thing])
	return smoothstep(0.0, 0.28, a) * (1.0 - smoothstep(0.68, 1.0, a)) * smoothstep(0.2, 0.9, arms)


func _things(delta: float, quiet: bool) -> void:
	if thing != "":
		_thing_t += delta
		if _thing_t >= float(THINGS[thing]) or arms <= 0.2:
			thing = ""
			_thing_in = INF
		return
	_thing_in -= delta
	if _thing_in < -THING_WAITS:
		_thing_in = INF
	if _thing_in > 0.0 or not on or arms < 0.98 or ready_soon or quiet or calm:
		return
	_thing_n += 1
	var pick: float = _dice(_walk, _thing_n, 6)
	_thing_side = "lead" if _dice(_walk, _thing_n, 8) < 0.5 else "rear"
	if _is("nose") > 0.5 and pick < 0.45 or not _walking and pick < 0.15:
		thing = "nose"
	elif _is("spent") > 0.45 and pick < 0.75:
		thing = "breath"
	else:
		thing = ["shake", "shoulders", "neck", "shake", "shoulders", "breath"][int(_dice(_walk, _thing_n, 9) * 5.99)]
	if thing in ["nose", "shake"] and _is("ribs") > 0.2:
		_thing_side = "lead" if _ribs_hand() == "rear" else "rear"
	_thing_t = 0.0


## His head stays steadier than the rest of him and looks about: where he is going, at the canvas, at the other man. In a turn it
## goes first. him: how far round the other man is (rad).
func _look_about(delta: float, him: float, walking: bool) -> void:
	if not on and not _turned and not watching and _look.length_squared() + _look_v.length_squared() < 0.000001:
		_look = Vector2.ZERO
		_look_v = Vector2.ZERO
		_look_at = "ahead"
	else:
		_look_left -= delta
		if _look_at == "him" and absf(him) > BEHIND_HIM:
			_look_at = "ahead" # (he went past behind his back: he doesn't look over his other shoulder for him)
		if _look_left <= 0.0:
			_look_n += 1
			var x: float = _dice(_walk, _look_n, 12)
			var low: float = 0.25 + 0.3 * maxf(_is("spent"), _is("down"))
			var at_him: float = 0.3 + 0.25 * maxf(_is("up"), _is("out"))
			var was: String = _look_at
			_look_at = "down" if x < low else "him" if x < low + at_him and absf(him) < 1.9 else "side" if x > 0.86 else "ahead"
			if _look_at == was:
				_look_at = "ahead" if was != "ahead" else "down"
			_look_left = LOOK_S.x + LOOK_S.y * _dice(_walk, _look_n, 13)
		var to: Vector2 = Vector2(0.0, 0.02 - 0.1 * maxf(_is("down"), _is("spent")))
		var omega: float = LOOK_OMEGA
		if watching and not on:
			to = Vector2(0.0, WATCH_DOWN)
			omega = WATCH_OMEGA
		elif absf(_off_way) > TURN_FROM:
			var ahead: float = NECK_TURNS if on else minf(absf(_look.x), NECK_TURNS) # (the fight is about to go on, he comes round quicker: no further ahead of that)
			to.x = clampf(_off_way * 0.8, -ahead, ahead)
			omega = TURN_LOOK_OMEGA
		elif not on: # (coming round to him for the fight his head still goes first, and then it is just his guard)
			to = Vector2.ZERO
			omega = TURN_LOOK_OMEGA
		elif ready_soon:
			to = Vector2.ZERO
		elif _look_at == "down":
			to.y = LOOK_DOWN
		elif _look_at == "him":
			to.x = clampf(him, -NECK_TURNS, NECK_TURNS)
		elif _look_at == "side":
			to.x = 0.45 if _dice(_walk, _look_n, 14) < 0.5 else -0.45
		if calm and absf(_off_way) <= TURN_FROM:
			to *= 0.4
		var parts: int = clampi(ceili(delta * 240.0), 1, 12)
		var h: float = delta / float(parts)
		for k: int in parts:
			_look_v += ((to - _look) * omega * omega - _look_v * 2.0 * omega) * h
			_look += _look_v * h
	var r: Vector3 = trunk()
	head = Vector3(_look.y - r.x * 0.3, clampf(_look.x - r.y * HEAD_STEADY, -NECK_TURNS, NECK_TURNS), -r.z * HEAD_STEADY * 0.6)
	if thing == "neck":
		var a: float = _thing_t / float(THINGS["neck"])
		head += Vector3(-0.1, 0.0, 0.42 * sin(a * TAU)) * _thing_w()
