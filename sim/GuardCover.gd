## Where a fighter's arms really are when a round kick comes in at his ribs, and what that does to it.
##
## Holding the low guard isn't enough: the forearm has to be there. His arms take a few frames to come down
## (slower tired or hurt), a blocked shot knocks the arm it lands on off its spot for a moment, and leaning away
## from the side the kick comes from opens the ribs on it. All of it is kept in the fight state; nothing is rolled.
##
## FightSim asks way() what a kick does, the rig (world/) asks the same question to show it.
extends RefCounted

const Cfg := preload("res://sim/FightConfig.gd")
const MoveDB := preload("res://sim/MoveDB.gd")

## How a strike got on against a raised guard.
const STOPPED: int = 0  # on the guard: a block
const PARTIAL: int = 1  # the arm got a piece of it, the ribs the rest
const UNDER: int = 2    # in below his arms (still up, or on their way down)
const AROUND: int = 3   # behind an arm that was knocked or leaned off its spot
const OVER: int = 4     # above a low guard, to the head

const LEAD: int = 0
const REAR: int = 1


## The arm on the side this strike comes in on: his left hand and leg find the other man's right.
static func near_arm(move_id: int) -> int:
	var limb: int = int(MoveDB.get_move(move_id)["limb"])
	return REAR if limb == MoveDB.LIMB_LEAD_HAND or limb == MoveDB.LIMB_LEAD_LEG else LEAD


## How far his arms come down in one frame (per mille of the way).
static func pace(f: Object) -> int:
	var slow: int = maxi(f.fatigue_pm(), f.hurt_pm()) * Cfg.ARMS_SLOW_PERMILLE / 1000
	return Cfg.ARMS_DOWN_PER_FRAME * (1000 - slow) / 1000


## Once a frame: the arms go where the guard wants them, and a knocked arm comes back.
static func step(f: Object) -> void:
	if f.blocking == 2:
		f.arms_low = mini(1000, f.arms_low + pace(f))
	else:
		f.arms_low = maxi(0, f.arms_low - Cfg.ARMS_UP_PER_FRAME)
	for s: int in 2:
		f.arm_off[s] = maxi(0, f.arm_off[s] - Cfg.ARM_BACK_PER_FRAME)


## A strike landed on his guard: the arm that stopped it gives.
static func knock(d: Object, move_id: int) -> void:
	var s: int = near_arm(move_id)
	d.arm_off[s] = mini(Cfg.ARM_OFF_MAX, d.arm_off[s] + int(MoveDB.get_move(move_id)["guard_damage"]) * Cfg.ARM_OFF_PER_GUARD)


## How far that arm is off his ribs (0 = elbow on them, 1000 = wide open): knocked aside, or he leans away from that side.
static func open(d: Object, s: int, ahead: int = 0) -> int:
	var off: int = maxi(0, d.arm_off[s] - Cfg.ARM_BACK_PER_FRAME * ahead)
	var away: int = clampi(d.head_x if s == LEAD else -d.head_x, 0, 1000) # (+ = his right)
	return 1000 - (1000 - off) * (1000 - away * Cfg.LEAN_OPENS_PERMILLE / 1000) / 1000


## How well the near forearm covers the ribs this kick is going for, 0..1000, `ahead` frames from now.
static func cover(d: Object, move_id: int, ahead: int = 0) -> int:
	var low: int = mini(1000, d.arms_low + pace(d) * ahead) if d.blocking == 2 else 0
	var c: int = low * (1000 - open(d, near_arm(move_id), ahead)) / 1000
	return c * (1000 - d.fatigue_pm() * Cfg.TIRED_OPENS_PERMILLE / 1000) / 1000


## What the guard he is holding does to a strike to `zone`: one of the constants above. Only asked with a guard up.
static func way(d: Object, move_id: int, zone: int, ahead: int = 0) -> int:
	if (zone == MoveDB.ZONE_HEAD) != (d.blocking == 1):
		return OVER if zone == MoveDB.ZONE_HEAD else UNDER
	if zone != MoveDB.ZONE_BODY or not MoveDB.is_body_round(move_id):
		return STOPPED
	var c: int = cover(d, move_id, ahead)
	if c >= Cfg.COVER_BLOCKS:
		return STOPPED
	if c >= Cfg.COVER_TOUCHES:
		return PARTIAL
	return UNDER if mini(1000, d.arms_low + pace(d) * ahead) < 500 else AROUND
