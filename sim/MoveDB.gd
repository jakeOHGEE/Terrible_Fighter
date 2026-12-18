## Frame data for every strike. Pure data: tune numbers here, not in FightSim.
## Wind-ups are deliberately reactable (8+ frames): you should be able to see a shot coming
## and get the guard up. Hit-stun is long enough that cancels off a clean hit still combo.
##
## Frames: a move started on frame 0 is ACTIVE while windup < move_frame <= windup + active,
## and finishes when move_frame reaches windup + active + recovery.
## range_mm is centre-to-centre distance between the two fighters.
## lunge_mm: how far the fighter steps in toward the opponent during the windup
## (hooks and knees step in, so their reach at contact is range_mm + lunge_mm).
## punishes: head-movement types this strike "catches". Rock-paper-scissors:
##   slip left  -> eaten by the left (lead) hook      slip right -> eaten by the right (rear) hook
##   duck       -> eaten by uppercuts and the knee
## Any other head strike is evaded by an active slip/duck. Punishes do PUNISH multiplier damage.
## cancel_into: moves that may be started during recovery, but only if this move connected
## (hit or blocked). Whiffs can't be cancelled, so landing clean is rewarded.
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
const COUNT: int = 11

const ZONE_HEAD: int = 0
const ZONE_BODY: int = 1
const ZONE_LEGS: int = 2

# Head movement types (FightInput re-exports these).
const EVADE_NONE: int = 0
const EVADE_SLIP_LEFT: int = 1
const EVADE_SLIP_RIGHT: int = 2
const EVADE_DUCK: int = 3

const MOVES: Array[Dictionary] = [
	{ # JAB
		"name": "Jab", "windup": 8, "active": 3, "recovery": 11,
		"damage": 45, "stamina_cost": 300, "range_mm": 1150, "zone": ZONE_HEAD,
		"guard_damage": 60, "hit_stun": 20, "block_stun": 8, "push_mm": 40,
		"lunge_mm": 0, "stamina_drain": 0, "max_stamina_drain": 0, "kick": false, "punishes": [],
		"cancel_into": [CROSS, LEAD_HOOK, BODY_CROSS, REAR_LEG_KICK, REAR_HOOK, REAR_UPPERCUT],
	},
	{ # CROSS
		"name": "Cross", "windup": 12, "active": 3, "recovery": 16,
		"damage": 85, "stamina_cost": 520, "range_mm": 1250, "zone": ZONE_HEAD,
		"guard_damage": 110, "hit_stun": 24, "block_stun": 11, "push_mm": 70,
		"lunge_mm": 60, "stamina_drain": 0, "max_stamina_drain": 0, "kick": false, "punishes": [],
		"cancel_into": [LEAD_HOOK, BODY_JAB, REAR_LEG_KICK, LEAD_UPPERCUT],
	},
	{ # LEAD_HOOK
		"name": "Lead Hook", "windup": 14, "active": 3, "recovery": 18,
		"damage": 105, "stamina_cost": 620, "range_mm": 1000, "zone": ZONE_HEAD,
		"guard_damage": 140, "hit_stun": 26, "block_stun": 12, "push_mm": 40,
		"lunge_mm": 160, "stamina_drain": 0, "max_stamina_drain": 0, "kick": false, "punishes": [EVADE_SLIP_LEFT],
		"cancel_into": [CROSS, REAR_LEG_KICK, REAR_HOOK, REAR_UPPERCUT],
	},
	{ # BODY_JAB
		"name": "Body Jab", "windup": 9, "active": 3, "recovery": 13,
		"damage": 40, "stamina_cost": 330, "range_mm": 1100, "zone": ZONE_BODY,
		"guard_damage": 60, "hit_stun": 20, "block_stun": 8, "push_mm": 30,
		"lunge_mm": 0, "stamina_drain": 300, "max_stamina_drain": 60, "kick": false, "punishes": [],
		"cancel_into": [CROSS, LEAD_HOOK],
	},
	{ # BODY_CROSS
		"name": "Body Cross", "windup": 13, "active": 3, "recovery": 18,
		"damage": 80, "stamina_cost": 560, "range_mm": 1200, "zone": ZONE_BODY,
		"guard_damage": 110, "hit_stun": 24, "block_stun": 11, "push_mm": 50,
		"lunge_mm": 60, "stamina_drain": 600, "max_stamina_drain": 140, "kick": false, "punishes": [],
		"cancel_into": [LEAD_HOOK],
	},
	{ # TEEP
		"name": "Teep", "windup": 14, "active": 4, "recovery": 20,
		"damage": 60, "stamina_cost": 620, "range_mm": 1450, "zone": ZONE_BODY,
		"guard_damage": 120, "hit_stun": 22, "block_stun": 12, "push_mm": 450,
		"lunge_mm": 0, "stamina_drain": 250, "max_stamina_drain": 50, "kick": true, "punishes": [],
		"cancel_into": [],
	},
	{ # REAR_LEG_KICK
		"name": "Rear Leg Kick", "windup": 17, "active": 4, "recovery": 22,
		"damage": 110, "stamina_cost": 850, "range_mm": 1350, "zone": ZONE_LEGS,
		"guard_damage": 120, "hit_stun": 22, "block_stun": 10, "push_mm": 20,
		"lunge_mm": 0, "stamina_drain": 0, "max_stamina_drain": 0, "kick": true, "punishes": [],
		"cancel_into": [],
	},
	{ # REAR_KNEE
		"name": "Rear Knee", "windup": 14, "active": 4, "recovery": 20,
		"damage": 110, "stamina_cost": 740, "range_mm": 900, "zone": ZONE_BODY,
		"guard_damage": 180, "hit_stun": 28, "block_stun": 14, "push_mm": 60,
		"lunge_mm": 260, "stamina_drain": 700, "max_stamina_drain": 180, "kick": true, "punishes": [EVADE_DUCK],
		"cancel_into": [LEAD_HOOK],
	},
	{ # REAR_HOOK
		"name": "Rear Hook", "windup": 15, "active": 3, "recovery": 19,
		"damage": 115, "stamina_cost": 680, "range_mm": 1000, "zone": ZONE_HEAD,
		"guard_damage": 150, "hit_stun": 27, "block_stun": 13, "push_mm": 40,
		"lunge_mm": 160, "stamina_drain": 0, "max_stamina_drain": 0, "kick": false,
		"punishes": [EVADE_SLIP_RIGHT],
		"cancel_into": [LEAD_HOOK, REAR_LEG_KICK],
	},
	{ # LEAD_UPPERCUT
		"name": "Lead Uppercut", "windup": 11, "active": 3, "recovery": 16,
		"damage": 80, "stamina_cost": 480, "range_mm": 900, "zone": ZONE_HEAD,
		"guard_damage": 130, "hit_stun": 26, "block_stun": 11, "push_mm": 30,
		"lunge_mm": 220, "stamina_drain": 0, "max_stamina_drain": 0, "kick": false,
		"punishes": [EVADE_DUCK],
		"cancel_into": [CROSS, REAR_HOOK, REAR_UPPERCUT],
	},
	{ # REAR_UPPERCUT
		"name": "Rear Uppercut", "windup": 14, "active": 3, "recovery": 19,
		"damage": 110, "stamina_cost": 620, "range_mm": 900, "zone": ZONE_HEAD,
		"guard_damage": 160, "hit_stun": 28, "block_stun": 13, "push_mm": 40,
		"lunge_mm": 240, "stamina_drain": 0, "max_stamina_drain": 0, "kick": false,
		"punishes": [EVADE_DUCK],
		"cancel_into": [LEAD_HOOK],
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


static func can_cancel(from_id: int, to_id: int) -> bool:
	var m: Dictionary = MOVES[from_id]
	var list: Array = m["cancel_into"]
	return list.has(to_id)
