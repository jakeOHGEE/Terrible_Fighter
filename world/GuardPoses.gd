extends RefCounted
## How a guard looks, and which block answers which strike (visual only: the sim knows "high" and "low", and
## decides alone what is blocked).
##
## Taken from photos of the real blocks (boxing and Muay Thai coaching pages, see AGENT_NOTES "Guard and blocks"):
##   PARRY      jab, cross           the glove on that side meets it out in front and swats it across; the other stays on the cheek
##   COVER      hooks                glove to the ear, elbow pointing at him, chin behind the shoulder
##   CROSS      uppercuts, high teeps, knees to a lowered head     both forearms across, one over the other, under the chin
##   KICK_HIGH  head kicks           both forearms up on that side, turned into it and leaning away
##   PARRY_LOW  body jab             the glove on that side knocks it down
##   ELBOW      body cross           that elbow comes round in front of the ribs
##   RIBS       round body kicks     forearm down along the ribs, folded over that side
##   PRESS      teeps, knees         both gloves pushed down in front of the belt, hips back
##   CHECK      leg kicks            shin up and out, elbow down to meet the knee, body upright
##   LATE_LOW   a body shot under the high guard: he sees it too late, that elbow is only starting down
##   LATE_HIGH  a head shot over the low guard: the hands are only starting up
## Without a strike on its way it is the plain high or low guard (HIGH, LOW).
##
## A strike from his left hand or leg comes in on this fighter's right, so "near" is the arm on the side it comes
## from. Poses are written for near = right (+x); for the other side everything is mirrored.

const MoveDB := preload("res://sim/MoveDB.gd")
const HeadMove := preload("res://sim/HeadMove.gd")
const Cfg := preload("res://sim/FightConfig.gd")
const FighterState := preload("res://sim/FighterState.gd")

const NONE: int = 0
const HIGH: int = 1
const LOW: int = 2
const PARRY: int = 3
const COVER: int = 4
const CROSS: int = 5
const KICK_HIGH: int = 6
const PARRY_LOW: int = 7
const ELBOW: int = 8
const RIBS: int = 9
const PRESS: int = 10
const CHECK: int = 11
const LATE_LOW: int = 12
const LATE_HIGH: int = 13
const NAMES: Array[String] = ["none", "high guard", "low guard", "parry", "ear cover", "cross-arm", "double forearm", "low parry",
	"elbow in front", "forearm to the ribs", "press down", "shin check", "late elbow", "late hands"]

const REACT_TICKS: int = 17       # he moves into the block at most this long (sim ticks) before the strike gets there
const LATE_TICKS: int = 6         # ...and only this long before one his guard is in the wrong place for
const REACT_RANGE_MM: int = 220   # ...if it could reach him, or falls short by no more than this
const CLOSE_M: float = 0.8        # this close there is no room to reach out: hands no further forward than CLOSE_Z...
const CLOSE_FAR_M: float = 1.05   # ...from here on, the poses as they are written
const CLOSE_Z: float = -0.24
## An arm that is off his ribs (GuardCover.open): where the fist goes when it is all the way off - in across him, up and out in front.
const OPEN_ARM: Vector3 = Vector3(-0.2, 0.32, -0.12)

## near / far: where the two fists go (hip space: -z = forward). *_elbow: which way that elbow points. *_back: the way
## the back of that hand faces. rot / off: what the trunk does. by: what stops the strike ("glove", "fore" = the
## near forearm, at `at` of the way from elbow to wrist, "shin"). give / give_rot / give_off: how the arm, trunk and hips move when it lands.
## The body blocks are done with the whole body: knees dip, the trunk folds over the side it comes from, the elbow drops to the hip.
const POSES: Dictionary = {
	HIGH: {"near": Vector3(0.09, 0.7, -0.2), "far": Vector3(-0.09, 0.7, -0.22),
		"near_elbow": Vector3(0.32, -1, 0.1), "far_elbow": Vector3(-0.32, -1, 0.1),
		"near_back": Vector3(0.4, 0, -0.9), "far_back": Vector3(-0.4, 0, -0.9),
		"rot": Vector3(-0.06, 0, 0), "off": Vector3(0, -0.02, 0.01), "by": "glove", "give": Vector3(0, 0, 0.05), "give_rot": Vector3(0.05, 0, 0)},
	LOW: {"near": Vector3(0.13, 0.34, -0.2), "far": Vector3(-0.13, 0.36, -0.22),
		"near_elbow": Vector3(0.06, -1, 0.3), "far_elbow": Vector3(-0.06, -1, 0.3),
		"near_back": Vector3(0.6, 0.1, -0.8), "far_back": Vector3(-0.6, 0.1, -0.8),
		"rot": Vector3(-0.14, 0, 0), "off": Vector3(0, -0.07, 0), "by": "glove", "give": Vector3(0, 0, 0.04), "give_rot": Vector3(-0.04, 0, 0)},
	PARRY: {"near": Vector3(0.065, 0.71, -0.35), "far": Vector3(-0.1, 0.69, -0.16),
		"near_elbow": Vector3(0.45, -1, 0.0), "far_elbow": Vector3(-0.24, -1, 0.1),
		"near_back": Vector3(0.75, 0.2, 0.3), "far_back": Vector3(-0.6, 0, -0.8),
		"rot": Vector3(-0.02, 0.13, -0.02), "off": Vector3(-0.01, -0.015, 0.015), "by": "glove", "give": Vector3(-0.11, -0.05, 0.0), "give_rot": Vector3(0.02, 0.1, 0.03)},
	COVER: {"near": Vector3(0.175, 0.79, -0.08), "far": Vector3(-0.08, 0.68, -0.18),
		"near_elbow": Vector3(0.25, -0.35, -1), "far_elbow": Vector3(-0.24, -1, 0.0),
		"near_back": Vector3(1, 0, -0.2), "far_back": Vector3(-0.5, 0, -0.85),
		"rot": Vector3(-0.06, 0.16, 0.07), "off": Vector3(-0.025, -0.035, 0.01), "by": "glove", "give": Vector3(-0.02, 0.0, 0.02), "give_rot": Vector3(0.0, 0.12, 0.1)},
	CROSS: {"near": Vector3(-0.07, 0.57, -0.31), "far": Vector3(0.08, 0.7, -0.22),
		"near_elbow": Vector3(0.9, -0.7, -0.4), "far_elbow": Vector3(-0.9, -0.7, -0.5),
		"near_back": Vector3(0, 0.6, -0.8), "far_back": Vector3(0, 0.3, -0.9),
		"rot": Vector3(-0.07, 0.06, 0), "off": Vector3(0, -0.035, 0.03), "by": "fore", "at": 0.55, "give": Vector3(0, 0.05, 0.015), "give_rot": Vector3(0.1, 0, 0)},
	KICK_HIGH: {"near": Vector3(0.19, 0.86, -0.13), "far": Vector3(0.03, 0.8, -0.21),
		"near_elbow": Vector3(0.4, -0.8, -0.7), "far_elbow": Vector3(-0.1, -1, -0.5),
		"near_back": Vector3(1, 0, -0.3), "far_back": Vector3(0.6, 0, -0.8),
		"rot": Vector3(-0.03, -0.24, 0.1), "off": Vector3(-0.035, -0.04, 0.01), "by": "fore", "at": 0.6, "give": Vector3(-0.05, 0.0, 0.02), "give_rot": Vector3(0, 0.12, 0.16)},
	PARRY_LOW: {"near": Vector3(0.03, 0.27, -0.33), "far": Vector3(-0.08, 0.61, -0.18),
		"near_elbow": Vector3(0.45, -1, 0.2), "far_elbow": Vector3(-0.24, -1, 0.0),
		"near_back": Vector3(0.4, 0.8, -0.5), "far_back": Vector3(-0.6, 0, -0.8),
		"rot": Vector3(-0.38, 0.2, -0.14), "off": Vector3(0, -0.15, 0.05), "by": "glove", "give": Vector3(-0.12, -0.08, 0.05), "give_rot": Vector3(-0.06, 0.12, 0), "give_off": Vector3(-0.02, -0.01, 0.04)},
	ELBOW: {"near": Vector3(0.06, 0.45, -0.24), "far": Vector3(-0.07, 0.61, -0.18),
		"near_elbow": Vector3(0.12, -1, -0.2), "far_elbow": Vector3(-0.24, -1, 0.0),
		"near_back": Vector3(0.3, 0, -0.95), "far_back": Vector3(-0.6, 0, -0.8),
		"rot": Vector3(-0.4, 0.34, -0.18), "off": Vector3(0, -0.15, 0.06), "by": "fore", "at": 0.5, "give": Vector3(-0.01, -0.02, 0.05), "give_rot": Vector3(-0.12, 0.08, 0), "give_off": Vector3(0, -0.02, 0.07)},
	RIBS: {"near": Vector3(0.2, 0.43, -0.17), "far": Vector3(-0.05, 0.64, -0.19),
		"near_elbow": Vector3(0.2, -1, 0.12), "far_elbow": Vector3(-0.24, -1, 0.0),
		"near_back": Vector3(0.9, 0, -0.4), "far_back": Vector3(-0.5, 0, -0.85),
		"rot": Vector3(-0.3, -0.16, -0.3), "off": Vector3(-0.05, -0.14, 0.04), "by": "fore", "at": 0.35, "give": Vector3(-0.04, 0.0, 0.02), "give_rot": Vector3(-0.05, 0.12, -0.08), "give_off": Vector3(-0.07, -0.02, 0.02)},
	PRESS: {"near": Vector3(0.07, 0.27, -0.33), "far": Vector3(-0.07, 0.31, -0.31),
		"near_elbow": Vector3(0.5, -0.9, 0.25), "far_elbow": Vector3(-0.5, -0.9, 0.25),
		"near_back": Vector3(0.2, 0.9, -0.3), "far_back": Vector3(-0.2, 0.9, -0.3),
		"rot": Vector3(-0.42, 0, 0), "off": Vector3(0, -0.13, 0.12), "by": "glove", "give": Vector3(0, -0.04, 0.07), "give_rot": Vector3(-0.1, 0, 0), "give_off": Vector3(0, -0.01, 0.07)},
	CHECK: {"near": Vector3(0.17, 0.47, -0.24), "far": Vector3(-0.09, 0.62, -0.2),
		"near_elbow": Vector3(0.2, -1, -0.1), "far_elbow": Vector3(-0.24, -1, 0.0),
		"near_back": Vector3(0.8, 0, -0.5), "far_back": Vector3(-0.5, 0, -0.85),
		"rot": Vector3(-0.08, 0, 0.0), "off": Vector3(0.0, -0.045, 0.07), "by": "shin", "at": 0.35, "give": Vector3(0, 0.02, 0.02), "give_rot": Vector3(0, 0, 0.05)},
	LATE_LOW: {"near": Vector3(0.08, 0.7, -0.27), "far": Vector3(-0.08, 0.68, -0.2),
		"near_elbow": Vector3(0.1, -0.8, -0.6), "far_elbow": Vector3(-0.24, -1, 0.1),
		"near_back": Vector3(0.7, 0, -0.7), "far_back": Vector3(-0.4, 0, -0.9),
		"rot": Vector3(-0.14, -0.08, -0.12), "off": Vector3(-0.02, -0.05, 0.03), "by": "glove", "give": Vector3(0.0, -0.03, 0.03), "give_rot": Vector3(-0.1, 0, -0.08), "give_off": Vector3(-0.02, -0.02, 0.03)},
	LATE_HIGH: {"near": Vector3(0.15, 0.52, -0.23), "far": Vector3(-0.12, 0.47, -0.22),
		"near_elbow": Vector3(0.12, -1, 0.1), "far_elbow": Vector3(-0.1, -1, 0.1),
		"near_back": Vector3(0.6, 0, -0.8), "far_back": Vector3(-0.6, 0, -0.8),
		"rot": Vector3(0.02, 0.06, 0.04), "off": Vector3(0, -0.04, 0.03), "by": "glove", "give": Vector3(0, 0.06, 0.03), "give_rot": Vector3(0.03, 0, 0)},
}


## Defensive styles: what one fighter's guard adds to the standard one (lead hand, rear hand, both elbows outward, trunk).
## `hands` shapes the free guard, `high` the plain raised one; the blocks that answer a strike are the same for all.
## A fighter gets one with `guard_style` on his rig: the first fighter "standard", the second "compact" (DebugArena).
const STYLES: Dictionary = {
	"compact": {"hands": [Vector3(0.018, 0.022, 0.035), Vector3(-0.012, 0.028, 0.0)], "high": [Vector3(0.008, 0.005, 0.01), Vector3(-0.008, 0.01, 0.01)], "elbow": -0.05, "rot": Vector3(-0.03, 0, 0)},
	"standard": {"hands": [Vector3.ZERO, Vector3.ZERO], "high": [Vector3.ZERO, Vector3.ZERO], "elbow": 0.0, "rot": Vector3.ZERO},
	"high": {"hands": [Vector3(0.025, 0.05, 0.06), Vector3(-0.02, 0.06, 0.0)], "high": [Vector3(0, 0.015, 0), Vector3(0, 0.015, 0)], "elbow": 0.0, "rot": Vector3(-0.02, 0, 0)},
	"mid": {"hands": [Vector3(0, -0.08, 0.0), Vector3(0, -0.06, 0.0)], "high": [Vector3(0, -0.02, 0), Vector3(0, -0.02, 0)], "elbow": 0.0, "rot": Vector3.ZERO},
	"tight": {"hands": [Vector3(0.035, 0.04, 0.09), Vector3(-0.03, 0.05, 0.02)], "high": [Vector3(0.01, 0, 0.01), Vector3(-0.01, 0, 0.01)], "elbow": -0.15, "rot": Vector3(-0.07, 0, 0)},
	"wide": {"hands": [Vector3(-0.05, 0.0, -0.05), Vector3(0.05, 0.02, -0.03)], "high": [Vector3(-0.025, 0, -0.03), Vector3(0.025, 0, -0.03)], "elbow": 0.3, "rot": Vector3(0.02, 0, 0)},
	"muay_thai": {"hands": [Vector3(-0.02, 0.07, -0.06), Vector3(0.02, 0.08, -0.05)], "high": [Vector3(-0.015, 0.03, -0.05), Vector3(0.015, 0.03, -0.05)], "elbow": 0.25, "rot": Vector3(0.04, 0, 0)},
}


## The arm on the side a strike with this limb comes in on.
static func near_side(move_id: int) -> String:
	var limb: int = int(MoveDB.get_move(move_id)["limb"])
	return "rear" if limb == MoveDB.LIMB_LEAD_HAND or limb == MoveDB.LIMB_LEAD_LEG else "lead"


## The block for a strike while holding this guard (sim: 1 high, 2 low). A strike this guard doesn't stop
## gets no special block. `at_head`: a knee on its way to a lowered head.
static func block_for(guard: int, move_id: int, at_head: bool = false) -> int:
	if move_id == MoveDB.NONE or MoveDB.is_push(move_id):
		return guard
	if MoveDB.is_knee(move_id):
		if guard == 1:
			return CROSS if at_head else LATE_LOW
		return PRESS
	var zone: int = int(MoveDB.get_move(move_id)["zone"])
	if (zone == MoveDB.ZONE_HEAD) != (guard == 1):
		return LATE_HIGH if guard == 2 else LATE_LOW if zone == MoveDB.ZONE_BODY else guard
	match move_id:
		MoveDB.JAB, MoveDB.CROSS:
			return PARRY
		MoveDB.LEAD_HOOK, MoveDB.REAR_HOOK:
			return COVER
		MoveDB.LEAD_UPPERCUT, MoveDB.REAR_UPPERCUT, MoveDB.LEAD_HIGH_TEEP, MoveDB.REAR_HIGH_TEEP:
			return CROSS
		MoveDB.HEAD_KICK, MoveDB.LEAD_HEAD_KICK:
			return KICK_HIGH
		MoveDB.BODY_JAB:
			return PARRY_LOW
		MoveDB.BODY_CROSS:
			return ELBOW
		MoveDB.BODY_KICK, MoveDB.LEAD_BODY_KICK:
			return RIBS
		MoveDB.TEEP, MoveDB.REAR_TEEP:
			return PRESS
		MoveDB.REAR_LEG_KICK, MoveDB.LEAD_LEG_KICK:
			return CHECK
	return guard


## True for a block that answers one strike (not the plain high or low guard).
static func is_answer(kind: int) -> bool:
	return kind > LOW


## True when the guard is in the wrong place for the strike: he only starts to move.
static func is_late(kind: int) -> bool:
	return kind == LATE_LOW or kind == LATE_HIGH


## True for a block that covers the body: held a little longer and felt a little longer, so it can be seen.
static func is_body(kind: int) -> bool:
	return kind >= PARRY_LOW and kind <= PRESS


## The sim's guard (0 none, 1 high, 2 low) a block belongs to.
static func guard_of(kind: int) -> int:
	if kind == NONE:
		return 0
	return 1 if kind == HIGH or (kind >= PARRY and kind <= KICK_HIGH) or kind == LATE_LOW else 2


## The strike `a` has on its way to `d`, if it will be there within REACT_TICKS and could reach him: its id, or NONE.
static func coming(a: FighterState, d: FighterState) -> int:
	return a.move_id if ticks_left(a, d) >= 0 else MoveDB.NONE


## Sim ticks until that strike gets there, or -1 when there is none.
static func ticks_left(a: FighterState, d: FighterState) -> int:
	if a == null or a.move_id == MoveDB.NONE or a.move_hit_done != 0 or a.hitstun > 0 or not MoveDB.is_committed(a.move_id, a.move_frame):
		return -1
	var m: Dictionary = MoveDB.get_move(a.move_id)
	var wind: int = maxi(1, int(m["windup"]) * a.move_windup_pm / 1000)
	var left: int = maxi(0, wind + 1 - a.move_ticks)
	if left > REACT_TICKS:
		return -1
	var dist: float = Vector2(float(d.pos_x - a.pos_x), float(d.pos_y - a.pos_y)).length()
	var step: float = float(int(m["lunge_mm"]) * left) / float(wind) # (his feet's, or his body's over them)
	return left if dist - step - float(HeadMove.press(a)) <= float(HeadMove.reach_of(a, a.move_id) + REACT_RANGE_MM) else -1


## The pose for a block with that arm nearest: hands, elbows and backs of the hands by side, trunk, give.
## part: metres between the two.
static func pose(kind: int, near: String, apart: float = 1.0) -> Dictionary:
	var p: Dictionary = POSES[kind]
	var s: float = 1.0 if near == "rear" else -1.0
	var across: Vector3 = Vector3(s, 1, 1)
	var turn: Vector3 = Vector3(1, s, s)
	var far: String = "lead" if near == "rear" else "rear"
	# (Crossed forearms keep their room: a hand across his chest and close to it leaves the elbow nowhere to go.)
	var close: float = 0.0 if kind == CROSS else 1.0 - smoothstep(CLOSE_M, CLOSE_FAR_M, apart)
	var hands: Array[Vector3] = [p["near"], p["far"]]
	for i: int in 2:
		hands[i].z = lerpf(hands[i].z, maxf(hands[i].z, CLOSE_Z), close)
	return {near: hands[0] * across, far: hands[1] * across,
		near + "_elbow": (p["near_elbow"] as Vector3) * across, far + "_elbow": (p["far_elbow"] as Vector3) * across,
		near + "_back": (p["near_back"] as Vector3) * across, far + "_back": (p["far_back"] as Vector3) * across,
		"rot": (p["rot"] as Vector3) * turn, "off": (p["off"] as Vector3) * across,
		"give": (p["give"] as Vector3) * across, "give_rot": (p["give_rot"] as Vector3) * turn,
		"give_off": (p.get("give_off", Vector3.ZERO) as Vector3) * across}


## How hard a strike lands on a guard, for the look (1 = a hook), from what the sim says it shoves the arm.
static func weight_of(move_id: int) -> float:
	return clampf(float(MoveDB.get_move(move_id)["block_knock"]) / 140.0, 0.4, 1.8)
