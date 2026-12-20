## Procedural strike feel (PRESENTATION ONLY: nothing here reaches the sim).
##
## Every strike gets its own small "feel" rolled when it starts, so no two jabs look the same:
##   power    - how much weight goes into it (move type, planted / moving, tired, deep in a combo)
##   gamma    - wind-up timing: heavy shots load longer and explode late, light ones flick out
##   rec_gamma- recovery timing: heavy or tired shots hang out a moment before coming back
##   arc      - the limb's path bows a little differently each time (up, out, in)
##   ret_arc  - and comes back a little differently (tired hands come back low)
##   load     - anticipation: the torso winds the other way and sits down before letting go
##   follow   - follow-through: a missed shot overcommits, the torso carries on past the line
##   pole     - the elbow / knee points a touch differently
##
## None of it may move the strike at contact: the sim decides hits, and the rig already puts a
## landed strike exactly on the target (FighterRig._punch_aim / _kick_aim, CONTACT_SNAP). So every
## term below fades to zero before the end of the wind-up and stays off through the active
## frames (strike clock 0.8 .. 2.0), and the clock warps keep 0, 1, 2 and 3 where they are.
extends RefCounted

const MoveDB := preload("res://sim/MoveDB.gd")

# Base weight per move (1.0 = a normal power shot).
const BASE_POWER: Dictionary = {
	MoveDB.JAB: 0.78, MoveDB.BODY_JAB: 0.82, MoveDB.CROSS: 1.0, MoveDB.BODY_CROSS: 1.0,
	MoveDB.LEAD_HOOK: 1.05, MoveDB.REAR_HOOK: 1.12, MoveDB.LEAD_UPPERCUT: 0.98,
	MoveDB.REAR_UPPERCUT: 1.08, MoveDB.TEEP: 0.95, MoveDB.REAR_KNEE: 1.05,
	MoveDB.REAR_LEG_KICK: 1.12, MoveDB.BODY_KICK: 1.18, MoveDB.HEAD_KICK: 1.25,
	MoveDB.LEAD_LEG_KICK: 0.95, MoveDB.LEAD_BODY_KICK: 1.0, MoveDB.LEAD_HEAD_KICK: 1.08}

const POWER_MIN: float = 0.6
const POWER_MAX: float = 1.4
const CONTACT_FROM: float = 0.8  # strike clock where every variation has faded out...
const CONTACT_TO: float = 2.0    # ...until here (end of the active frames)


## Roll the feel of a strike that is starting.
## ctx: {"planted": bool, "moving": 0..1, "tired": 0..1, "chain": strikes already in this combo}
static func roll(rng: RandomNumberGenerator, move_id: int, ctx: Dictionary) -> Dictionary:
	var kick: bool = MoveDB.is_kick(move_id)
	var tired: float = clampf(float(ctx.get("tired", 0.0)), 0.0, 1.0)
	var moving: float = clampf(float(ctx.get("moving", 0.0)), 0.0, 1.0)
	var chain: int = int(ctx.get("chain", 0))
	var p: float = float(BASE_POWER.get(move_id, 1.0))
	p *= rng.randf_range(0.9, 1.1)
	if bool(ctx.get("planted", false)):
		p *= 1.08
	p *= 1.0 - 0.14 * moving
	p *= 1.0 - 0.18 * tired
	p *= 1.0 - 0.04 * float(mini(chain, 3))
	p = clampf(p, POWER_MIN, POWER_MAX)
	# 0 = light flick, 1 = everything behind it
	var heavy: float = clampf((p - 0.75) / 0.5, 0.0, 1.0)

	var arc_amp: Vector3 = Vector3(0.05, 0.06, 0.03) if kick else Vector3(0.045, 0.04, 0.02)
	var arc: Vector3 = _in_box(rng) * arc_amp * (1.0 + 0.6 * tired)
	var ret: Vector3 = _in_box(rng) * arc_amp * 0.8
	ret.y -= (0.035 if not kick else 0.02) * tired # tired hands / legs come back low
	return {
		"move": move_id,
		"power": p,
		"heavy": heavy,
		"gamma": clampf(lerpf(0.88, 1.28, heavy) + rng.randf_range(-0.08, 0.08), 0.8, 1.4),
		"rec_gamma": clampf(lerpf(0.9, 1.25, heavy) + 0.25 * tired + rng.randf_range(-0.08, 0.08), 0.8, 1.6),
		"arc": arc,
		"ret_arc": ret,
		"load": lerpf(0.35, 1.0, heavy) * rng.randf_range(0.8, 1.15),
		"follow": lerpf(0.4, 1.0, heavy) * rng.randf_range(0.8, 1.2),
		"pole": _in_box(rng) * 0.18,
		"tired": tired,
	}


## A neutral feel (no variation at all): strike clock and pose exactly as keyed.
static func neutral(move_id: int) -> Dictionary:
	return {"move": move_id, "power": 1.0, "heavy": 0.5, "gamma": 1.0, "rec_gamma": 1.0,
		"arc": Vector3.ZERO, "ret_arc": Vector3.ZERO, "load": 0.0, "follow": 0.0,
		"pole": Vector3.ZERO, "tired": 0.0}


## The strike clock as this strike's limbs follow it. 0, 1, 2 and 3 stay put (press, impact, end
## of active, back in guard), so the sim's timing is untouched; in between, a heavy shot holds
## back and then explodes into the target, a light one flicks out early.
static func warp(sc: float, feel: Dictionary) -> float:
	if sc < 1.0:
		return pow(maxf(sc, 0.0), float(feel["gamma"]))
	if sc <= 2.0:
		return sc
	return 2.0 + pow(minf(sc - 2.0, 1.0), float(feel["rec_gamma"]))


## How much of the outgoing path bow applies (0 at the press, peak mid wind-up, gone by contact).
static func out_bump(sc: float) -> float:
	if sc <= 0.0 or sc >= CONTACT_FROM:
		return 0.0
	return sin(PI * sc / CONTACT_FROM)


## How much of the return path bow applies (only during the recovery).
static func back_bump(sc: float) -> float:
	if sc <= CONTACT_TO or sc >= 3.0:
		return 0.0
	return sin(PI * (sc - CONTACT_TO))


## Anticipation weight: winds up early in the wind-up and is gone before contact.
static func load_bump(sc: float) -> float:
	if sc <= 0.0 or sc >= 0.7:
		return 0.0
	return sin(PI * sc / 0.7)


## Follow-through weight: after the active frames, peaking early in the recovery.
static func follow_bump(sc: float) -> float:
	if sc <= CONTACT_TO or sc >= 3.0:
		return 0.0
	var u: float = (sc - CONTACT_TO)
	return sin(PI * u) * (1.0 - 0.5 * u)


## Torso offsets this strike adds on top of its key poses at strike-clock `sc`.
## key_rot_impact: the move's keyed torso turn at impact (its direction of commitment).
## missed: the sim says it whiffed or was evaded (overcommits instead of stopping on the target).
## Returns [rot, off] in pivot space.
static func body(sc: float, feel: Dictionary, key_rot_impact: Vector3, missed: bool) -> Array:
	var rot: Vector3 = Vector3.ZERO
	var off: Vector3 = Vector3.ZERO
	var lb: float = load_bump(sc) * float(feel["load"])
	if lb > 0.0:
		# Wind the other way and sit into the stance before letting it go.
		rot.y -= key_rot_impact.y * 0.22 * lb
		rot.x -= 0.03 * lb
		off.y -= 0.018 * lb
		off.z += 0.02 * lb
	var fb: float = follow_bump(sc) * float(feel["follow"])
	if fb > 0.0:
		# Carry on past the line: a whiff drags the body after it, a landed shot settles back.
		var k: float = 0.35 if missed else 0.1
		rot.y += key_rot_impact.y * k * fb
		rot.x += (0.06 if missed else 0.02) * fb
		off.z -= (0.05 if missed else 0.012) * fb
		off.y -= 0.012 * fb
	return [rot, off]


## Path bow for the striking hand / foot at strike-clock `sc` (pivot or body space offset).
static func limb_offset(sc: float, feel: Dictionary) -> Vector3:
	return (feel["arc"] as Vector3) * out_bump(sc) + (feel["ret_arc"] as Vector3) * back_bump(sc)


## Elbow / knee direction for the striking limb, turned a touch differently every time.
## Like everything else here, it settles back to the keyed direction around contact.
static func pole(base: Vector3, sc: float, feel: Dictionary) -> Vector3:
	var w: float = maxf(out_bump(sc), back_bump(sc))
	return base + (feel["pole"] as Vector3) * w


static func _in_box(rng: RandomNumberGenerator) -> Vector3:
	return Vector3(rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0))
