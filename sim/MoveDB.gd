## Frame data for every strike. Pure data: tune numbers here, not in FightSim.
## Wind-ups are deliberately reactable (8+ frames): you should be able to see a shot coming
## and get the guard up. Hit-stun is long enough that cancels off a clean hit still combo.
##
## Frames: a move started on frame 0 is ACTIVE while windup < move_frame <= windup + active,
## and finishes when move_frame reaches windup + active + recovery.
## range_mm is centre-to-centre distance between the two fighters.
## lunge_mm: how far the fighter steps in toward the opponent during the windup
## (hooks and knees step in, so their reach at contact is range_mm + lunge_mm). His feet only make that step while he is
## walking forward; planted, his body goes in over them by as much and comes back (HeadMove.press).
## guard_damage: what a solid one takes off the guard of the man who blocks it (FightConfig.MAX_GUARD; what is
##   behind it and the state of his guard change that: FightSim._guard_cost). Its own thing, not health damage.
## block_knock: how hard it shoves the arm and trunk that stop it (GuardCover.knock, GuardPoses.weight_of).
## punishes: head-movement types this strike "catches". Rock-paper-scissors:
##   slip left  -> eaten by the left (lead) hook      slip right -> eaten by the right (rear) hook
##   duck       -> eaten by uppercuts (a knee has to find the head: HeadMove.knee_finds_head)
##   lean back  -> only as good as the distance: whatever still reaches him lands harder
## Any other head strike misses a head that has moved off its line (sim/HeadMove.gd). Punishes do
## PUNISH multiplier damage.
## limb: which hand or leg throws it. Combo flow between two strikes comes from the limbs
## (see flow() below), so a new strike only needs its limb to chain properly.
extends RefCounted

const NONE: int = -1
const JAB: int = 0
const CROSS: int = 1
const LEAD_HOOK: int = 2
const BODY_JAB: int = 3
const BODY_CROSS: int = 4
const TEEP: int = 5
const REAR_LEG_KICK: int = 6
const REAR_KNEE: int = 7
const REAR_HOOK: int = 8
const LEAD_UPPERCUT: int = 9
const REAR_UPPERCUT: int = 10
const HEAD_KICK: int = 11
const BODY_KICK: int = 12
const LEAD_LEG_KICK: int = 13
const LEAD_BODY_KICK: int = 14
const LEAD_HEAD_KICK: int = 15
const REAR_TEEP: int = 16
const LEAD_KNEE: int = 17
const LEAD_HIGH_TEEP: int = 18
const REAR_HIGH_TEEP: int = 19
const PUSH_OFF: int = 20
const COUNT: int = 21

## Short shots made for close range: stronger inside.
static func is_inside_strike(id: int) -> bool:
	return id == LEAD_HOOK or id == REAR_HOOK or id == LEAD_UPPERCUT or id == REAR_UPPERCUT \
		or is_knee(id)


## The knees: rear (right) and lead (left).
static func is_knee(id: int) -> bool:
	return id == REAR_KNEE or id == LEAD_KNEE


## Hand strikes (not kicks or the knees).
static func is_punch(id: int) -> bool:
	return not bool(MOVES[id]["kick"]) and not is_push(id)


## The two-hand shove: moves him, doesn't hurt him.
static func is_push(id: int) -> bool:
	return id == PUSH_OFF


## Teeps to the face.
static func is_high_teep(id: int) -> bool:
	return id == LEAD_HIGH_TEEP or id == REAR_HIGH_TEEP


## The hand that catches this kick: the one on the side the leg comes in on (they face each other, so his
## right leg is on the other man's left).
static func catching_hand(id: int) -> int:
	return LIMB_LEAD_HAND if int(MOVES[id]["limb"]) == LIMB_REAR_LEG else LIMB_REAR_HAND


## Leg kicks (can be checked).
static func is_leg_kick(id: int) -> bool:
	return id == REAR_LEG_KICK or id == LEAD_LEG_KICK


## Round kicks to the ribs: his forearm has to be there to stop one (sim/GuardCover.gd).
static func is_body_round(id: int) -> bool:
	return id == BODY_KICK or id == LEAD_BODY_KICK


## Kicks to the body that can be caught.
static func is_catchable(id: int) -> bool:
	return id == BODY_KICK or id == LEAD_BODY_KICK or is_teep(id)


## Push kicks to the body with the sole (lead or rear leg).
static func is_teep(id: int) -> bool:
	return id == TEEP or id == REAR_TEEP

## Which way it drives the man it lands on: per mille across, + = to the thrower's right (the rest goes straight back). His left hand
## and leg swing to his right, the right ones to his left; straights and teeps go through the middle.
static func drives_side(id: int) -> int:
	var side: int = 0
	match id:
		JAB, CROSS, BODY_JAB, BODY_CROSS, REAR_KNEE, LEAD_KNEE:
			side = 150
		LEAD_UPPERCUT, REAR_UPPERCUT:
			side = 250
		LEAD_HOOK, REAR_HOOK:
			side = 800
		HEAD_KICK, LEAD_HEAD_KICK:
			side = 850
		BODY_KICK, LEAD_BODY_KICK:
			side = 750
		REAR_LEG_KICK, LEAD_LEG_KICK:
			side = 500
	var limb: int = MOVES[id]["limb"]
	return side if limb == LIMB_LEAD_HAND or limb == LIMB_LEAD_LEG else -side


const ZONE_HEAD: int = 0
const ZONE_BODY: int = 1
const ZONE_LEGS: int = 2

const LIMB_LEAD_HAND: int = 0
const LIMB_REAR_HAND: int = 1
const LIMB_LEAD_LEG: int = 2
const LIMB_REAR_LEG: int = 3

# How naturally one strike flows into the next (FightConfig turns these into frames).
const FLOW_NATURAL: int = 0  # alternating sides, e.g. jab -> cross, cross -> hook, hook -> leg kick
const FLOW_OK: int = 1       # workable, e.g. double jab, anything after a kick (the leg must land)
const FLOW_AWKWARD: int = 2  # same rear hand twice, kick -> kick: slow and easy to read
const FLOW_NAMES: Array[String] = ["natural", "ok", "awkward"]

# Head movement types (FightInput re-exports these).
const EVADE_NONE: int = 0
const EVADE_SLIP_LEFT: int = 1
const EVADE_SLIP_RIGHT: int = 2
const EVADE_DUCK: int = 3  # dipping forward and under
const EVADE_BACK: int = 4  # leaning back

const MOVES: Array[Dictionary] = [
	{ # JAB
		"limb": LIMB_LEAD_HAND, "name": "Jab", "windup": 8, "active": 3, "recovery": 11,
		"damage": 45, "stamina_cost": 300, "range_mm": 950, "zone": ZONE_HEAD,
		"guard_damage": 110, "block_knock": 60, "hit_stun": 20, "block_stun": 8, "push_mm": 40,
		"lunge_mm": 0, "stamina_drain": 0, "max_stamina_drain": 0, "kick": false, "punishes": [],
	},
	{ # CROSS
		"limb": LIMB_REAR_HAND, "name": "Cross", "windup": 12, "active": 3, "recovery": 16,
		"damage": 85, "stamina_cost": 520, "range_mm": 1000, "zone": ZONE_HEAD,
		"guard_damage": 240, "block_knock": 110, "hit_stun": 24, "block_stun": 11, "push_mm": 70,
		"lunge_mm": 60, "stamina_drain": 0, "max_stamina_drain": 0, "kick": false, "punishes": [],
	},
	{ # LEAD_HOOK
		"limb": LIMB_LEAD_HAND, "name": "Lead Hook", "windup": 14, "active": 3, "recovery": 18,
		"damage": 105, "stamina_cost": 620, "range_mm": 750, "zone": ZONE_HEAD,
		"guard_damage": 250, "block_knock": 140, "hit_stun": 26, "block_stun": 12, "push_mm": 40,
		"lunge_mm": 160, "stamina_drain": 0, "max_stamina_drain": 0, "kick": false, "punishes": [EVADE_SLIP_LEFT],
	},
	{ # BODY_JAB
		"limb": LIMB_LEAD_HAND, "name": "Body Jab", "windup": 9, "active": 3, "recovery": 13,
		"damage": 40, "stamina_cost": 330, "range_mm": 1000, "zone": ZONE_BODY,
		"guard_damage": 100, "block_knock": 60, "hit_stun": 20, "block_stun": 8, "push_mm": 30,
		"lunge_mm": 0, "stamina_drain": 300, "max_stamina_drain": 60, "kick": false, "punishes": [],
	},
	{ # BODY_CROSS
		"limb": LIMB_REAR_HAND, "name": "Body Cross", "windup": 13, "active": 3, "recovery": 18,
		"damage": 80, "stamina_cost": 560, "range_mm": 1050, "zone": ZONE_BODY,
		"guard_damage": 225, "block_knock": 110, "hit_stun": 24, "block_stun": 11, "push_mm": 50,
		"lunge_mm": 60, "stamina_drain": 600, "max_stamina_drain": 140, "kick": false, "punishes": [],
	},
	{ # TEEP
		"limb": LIMB_LEAD_LEG, "name": "Teep", "windup": 14, "active": 4, "recovery": 20,
		"damage": 60, "stamina_cost": 620, "range_mm": 1150, "zone": ZONE_BODY,
		"guard_damage": 200, "block_knock": 120, "hit_stun": 22, "block_stun": 12, "push_mm": 450,
		"lunge_mm": 0, "stamina_drain": 250, "max_stamina_drain": 50, "kick": true, "punishes": [],
	},
	{ # REAR_LEG_KICK
		"limb": LIMB_REAR_LEG, "name": "Rear Leg Kick", "windup": 17, "active": 4, "recovery": 22,
		"damage": 110, "stamina_cost": 850, "range_mm": 1300, "zone": ZONE_LEGS,
		"guard_damage": 200, "block_knock": 120, "hit_stun": 22, "block_stun": 10, "push_mm": 20,
		"lunge_mm": 0, "stamina_drain": 0, "max_stamina_drain": 0, "kick": true, "punishes": [],
	},
	{ # REAR_KNEE
		"limb": LIMB_REAR_LEG, "name": "Rear Knee", "windup": 14, "active": 4, "recovery": 20,
		"damage": 110, "stamina_cost": 740, "range_mm": 790, "zone": ZONE_BODY,
		"guard_damage": 320, "block_knock": 180, "hit_stun": 28, "block_stun": 14, "push_mm": 60,
		"lunge_mm": 170, "stamina_drain": 700, "max_stamina_drain": 180, "kick": true, "punishes": [],
	},
	{ # REAR_HOOK
		"limb": LIMB_REAR_HAND, "name": "Rear Hook", "windup": 15, "active": 3, "recovery": 19,
		"damage": 115, "stamina_cost": 680, "range_mm": 725, "zone": ZONE_HEAD,
		"guard_damage": 265, "block_knock": 150, "hit_stun": 27, "block_stun": 13, "push_mm": 40,
		"lunge_mm": 160, "stamina_drain": 0, "max_stamina_drain": 0, "kick": false,
		"punishes": [EVADE_SLIP_RIGHT],
	},
	{ # LEAD_UPPERCUT
		"limb": LIMB_LEAD_HAND, "name": "Lead Uppercut", "windup": 11, "active": 3, "recovery": 16,
		"damage": 80, "stamina_cost": 480, "range_mm": 800, "zone": ZONE_HEAD,
		"guard_damage": 230, "block_knock": 130, "hit_stun": 26, "block_stun": 11, "push_mm": 30,
		"lunge_mm": 220, "stamina_drain": 0, "max_stamina_drain": 0, "kick": false,
		"punishes": [EVADE_DUCK],
	},
	{ # REAR_UPPERCUT
		"limb": LIMB_REAR_HAND, "name": "Rear Uppercut", "windup": 14, "active": 3, "recovery": 19,
		"damage": 110, "stamina_cost": 620, "range_mm": 800, "zone": ZONE_HEAD,
		"guard_damage": 285, "block_knock": 160, "hit_stun": 28, "block_stun": 13, "push_mm": 40,
		"lunge_mm": 240, "stamina_drain": 0, "max_stamina_drain": 0, "kick": false,
		"punishes": [EVADE_DUCK],
	},
	{ # HEAD_KICK - slow, expensive and easy to read, but it ends fights
		"limb": LIMB_REAR_LEG, "name": "Head Kick", "windup": 22, "active": 4, "recovery": 26,
		"damage": 150, "stamina_cost": 1150, "range_mm": 1200, "zone": ZONE_HEAD,
		"guard_damage": 430, "block_knock": 260, "hit_stun": 32, "block_stun": 14, "push_mm": 120,
		"lunge_mm": 0, "stamina_drain": 0, "max_stamina_drain": 0, "kick": true, "punishes": [],
	},
	{ # BODY_KICK - roundhouse to the ribs: drains the tank
		"limb": LIMB_REAR_LEG, "name": "Body Kick", "windup": 18, "active": 4, "recovery": 22,
		"damage": 125, "stamina_cost": 950, "range_mm": 1250, "zone": ZONE_BODY,
		"guard_damage": 350, "block_knock": 200, "hit_stun": 26, "block_stun": 12, "push_mm": 150,
		"lunge_mm": 0, "stamina_drain": 450, "max_stamina_drain": 90, "kick": true, "punishes": [],
	},
	# Lead-leg (left) kicks: quicker and cheaper than the rear-leg versions, but lighter - the
	# lead hip has less room to turn over.
	{ # LEAD_LEG_KICK - quick chop to the lead thigh
		"limb": LIMB_LEAD_LEG, "name": "Lead Leg Kick", "windup": 14, "active": 4, "recovery": 19,
		"damage": 80, "stamina_cost": 680, "range_mm": 1325, "zone": ZONE_LEGS,
		"guard_damage": 150, "block_knock": 100, "hit_stun": 20, "block_stun": 9, "push_mm": 20,
		"lunge_mm": 0, "stamina_drain": 0, "max_stamina_drain": 0, "kick": true, "punishes": [],
	},
	{ # LEAD_BODY_KICK - lead round kick to the ribs
		"limb": LIMB_LEAD_LEG, "name": "Lead Body Kick", "windup": 15, "active": 4, "recovery": 20,
		"damage": 95, "stamina_cost": 780, "range_mm": 1225, "zone": ZONE_BODY,
		"guard_damage": 300, "block_knock": 160, "hit_stun": 24, "block_stun": 11, "push_mm": 120,
		"lunge_mm": 0, "stamina_drain": 350, "max_stamina_drain": 70, "kick": true, "punishes": [],
	},
	{ # LEAD_HEAD_KICK - faster than the rear head kick, hits lighter
		"limb": LIMB_LEAD_LEG, "name": "Lead Head Kick", "windup": 19, "active": 4, "recovery": 24,
		"damage": 120, "stamina_cost": 980, "range_mm": 1150, "zone": ZONE_HEAD,
		"guard_damage": 350, "block_knock": 210, "hit_stun": 30, "block_stun": 13, "push_mm": 100,
		"lunge_mm": 0, "stamina_drain": 0, "max_stamina_drain": 0, "kick": true, "punishes": [],
	},
	{ # REAR_TEEP - push kick off the back leg: slower and easier to see than the lead teep,
		# but the whole hip drives it, so it shoves harder.
		"limb": LIMB_REAR_LEG, "name": "Rear Teep", "windup": 17, "active": 4, "recovery": 22,
		"damage": 70, "stamina_cost": 720, "range_mm": 1150, "zone": ZONE_BODY,
		"guard_damage": 240, "block_knock": 140, "hit_stun": 24, "block_stun": 13, "push_mm": 550,
		"lunge_mm": 0, "stamina_drain": 300, "max_stamina_drain": 60, "kick": true, "punishes": [],
	},
	{ # LEAD_KNEE - the front knee, off a quick step-up of the back foot: sooner and cheaper than the
		# rear knee, but lighter (the same trade as the lead-leg kicks), with a shorter step in.
		"limb": LIMB_LEAD_LEG, "name": "Lead Knee", "windup": 12, "active": 4, "recovery": 18,
		"damage": 85, "stamina_cost": 600, "range_mm": 780, "zone": ZONE_BODY,
		"guard_damage": 250, "block_knock": 145, "hit_stun": 26, "block_stun": 12, "push_mm": 50,
		"lunge_mm": 180, "stamina_drain": 540, "max_stamina_drain": 140, "kick": true, "punishes": [],
	},
	# High teeps: the sole to the face. Longer than any punch and quicker than a head kick, but far lighter,
	# and easy to read: a slip either way, a dip or a lean back all beat them, and so does being close.
	{ # LEAD_HIGH_TEEP
		"limb": LIMB_LEAD_LEG, "name": "Lead High Teep", "windup": 17, "active": 4, "recovery": 24,
		"damage": 75, "stamina_cost": 800, "range_mm": 1050, "zone": ZONE_HEAD,
		"guard_damage": 210, "block_knock": 130, "hit_stun": 24, "block_stun": 11, "push_mm": 260,
		"lunge_mm": 60, "stamina_drain": 0, "max_stamina_drain": 0, "kick": true, "punishes": [],
	},
	{ # REAR_HIGH_TEEP - the whole hip behind it: slower, harder
		"limb": LIMB_REAR_LEG, "name": "Rear High Teep", "windup": 20, "active": 4, "recovery": 26,
		"damage": 95, "stamina_cost": 920, "range_mm": 1080, "zone": ZONE_HEAD,
		"guard_damage": 265, "block_knock": 160, "hit_stun": 26, "block_stun": 13, "push_mm": 340,
		"lunge_mm": 60, "stamina_drain": 0, "max_stamina_drain": 0, "kick": true, "punishes": [],
	},
	{ # PUSH_OFF - both palms on the chest (FightSim._apply_push_off). hit_stun is shorter than its own
		# recovery: it buys room, never a free hit.
		"limb": LIMB_LEAD_HAND, "name": "Push-Off", "windup": 11, "active": 4, "recovery": 24,
		"damage": 0, "stamina_cost": 480, "range_mm": 790, "zone": ZONE_BODY,
		"guard_damage": 0, "block_knock": 0, "hit_stun": 14, "block_stun": 12, "push_mm": 620,
		"lunge_mm": 120, "stamina_drain": 0, "max_stamina_drain": 0, "kick": false, "punishes": [],
	},
]


static func get_move(id: int) -> Dictionary:
	return MOVES[id]


static func total_frames(id: int) -> int:
	var m: Dictionary = MOVES[id]
	return int(m["windup"]) + int(m["active"]) + int(m["recovery"])


static func is_active(id: int, frame: int) -> bool:
	var m: Dictionary = MOVES[id]
	var w: int = m["windup"]
	return frame > w and frame <= w + int(m["active"])


## True while the move hasn't finished its active frames (windup or active).
## Being hit during this window counts as "caught mid-strike".
static func is_committed(id: int, frame: int) -> bool:
	var m: Dictionary = MOVES[id]
	return frame <= int(m["windup"]) + int(m["active"])


static func punishes(move_id: int, evade_type: int) -> bool:
	var m: Dictionary = MOVES[move_id]
	var list: Array = m["punishes"]
	return list.has(evade_type)


static func is_kick(id: int) -> bool:
	return bool(MOVES[id]["kick"])


## How well `next` follows `prev` in a combination. Based on which limb throws each:
##   opposite hands                     -> natural   (jab-cross, cross-hook, hook-cross)
##   hand -> leg on the other side      -> natural   (hook/jab -> rear leg kick, cross -> teep)
##   jab -> lead hook / lead uppercut    -> natural   (the classic double-up)
##   jab <-> body jab                   -> natural   (level change)
##   lead hand again                    -> ok        (double jab, hook-jab)
##   hand -> leg on the same side       -> ok
##   leg -> anything but a leg          -> ok        (the kicking leg has to land first)
##   rear hand again, leg -> leg        -> awkward
static func flow(prev: int, next: int) -> int:
	var a: int = MOVES[prev]["limb"]
	var b: int = MOVES[next]["limb"]
	var a_leg: bool = a >= LIMB_LEAD_LEG
	var b_leg: bool = b >= LIMB_LEAD_LEG
	if a_leg and b_leg:
		return FLOW_AWKWARD
	if a_leg:
		return FLOW_OK
	if a == b:
		# The jab sets up the lead hook / lead uppercut: the classic double-up flows.
		if prev == JAB and (next == LEAD_HOOK or next == LEAD_UPPERCUT):
			return FLOW_NATURAL
		# Level change with the lead hand: jab to the body, jab to the head (and back).
		if (prev == JAB and next == BODY_JAB) or (prev == BODY_JAB and next == JAB):
			return FLOW_NATURAL
		return FLOW_OK if a == LIMB_LEAD_HAND else FLOW_AWKWARD
	if b_leg:
		var same_side: bool = (a == LIMB_LEAD_HAND) == (b == LIMB_LEAD_LEG)
		return FLOW_OK if same_side else FLOW_NATURAL
	return FLOW_NATURAL
