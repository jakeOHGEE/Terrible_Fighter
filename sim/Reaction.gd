## Hit-reaction state machine: the ONE place that says what state a fighter's reaction is in,
## which state wins when two apply, and what each state allows.
##
## Pattern: an enum, worked out (derived) from the fighter's existing timers every time it's
## asked, plus a rules table per state. Why not state nodes or a stored "state" field:
##   - the sim has no Nodes (determinism rule 5), and
##   - the timers (hitstun, kd_timer, slip_timer, ...) are already the saved, checksummed, rolled-back
##     truth. A second stored field could disagree with them; deriving it can't. No new fields
##     means replays, rollback and every existing test keep working.
## So a state is "entered" by setting its timer (FightSim._knockdown, _slip, ...) and "left" when
## the timer runs out; use can_enter() before starting a reaction so a weaker one never replaces
## a stronger one (a stagger can't override a ragdoll).
##
## States, strongest first (only one at a time):
##   KO_DOWN       knocked out, the fight is over (is_ko)
##   KO_STUMBLING  knocked out but still on his feet for a moment (ko_stumble; the KO already counts)
##   RAGDOLLED     a full knockdown (kd_kind 0) or swept off his feet (slip_timer)
##   KNEE_DOWN     a counted knockdown on one knee (kd_kind 1: flash knockdown); can't be hit
##   KNEELING      hurt by body shots: clutching the body on one knee (kneel_timer). Not a
##                 knockdown, and wide open: he can be hit, and a hard shot puts him down
##   STAGGERED     in hit-stun after a clean hit (incl. the extra stun of a stagger)
##   STUMBLING     legs gave way / overran a missed momentum teep (stumble)
##   OFF_BALANCE   fighting to stay up (off_bal, sim/Balance.gd): carried along, steers badly, can guard,
##                 can't throw until his weight is back under him (Balance.holds_back)
##   HURT          the lock has worn off but the shot hasn't (hurt): he can do everything, badly
##   RECOVERING    just got up: the grace period (kd_protect)
##   NORMAL
## Deterministic: integers only, no Nodes (see AGENT_NOTES "Determinism rules").
extends RefCounted

const Cfg := preload("res://sim/FightConfig.gd")
const MoveDB := preload("res://sim/MoveDB.gd")

enum State { NORMAL, RECOVERING, HURT, OFF_BALANCE, STUMBLING, STAGGERED, KNEELING, KNEE_DOWN, RAGDOLLED, KO_STUMBLING, KO_DOWN }

## How bad a clean hit is, from its power against his balance (FightSim._shot_eff).
enum Grade { MINOR, MODERATE, HEAVY, SEVERE }
const GRADE_NAMES: Array[String] = ["minor", "moderate", "heavy", "severe"]

## Names for logs, HUD and debug output (same order as State).
const NAMES: Array[String] = ["NORMAL", "RECOVERING", "HURT", "OFF_BALANCE", "STUMBLING", "STAGGERED", "KNEELING",
	"KNEE_DOWN", "RAGDOLLED", "KO_STUMBLING", "KO_DOWN"]

## What each state allows. "hittable": a strike can land on him at all. "damage": per mille of a
## clean hit's damage (tuning numbers live in FightConfig).
##   move / attack / block are what the controls phase lets through. STAGGERED and STUMBLING keep
##   the finer rules they already had inside FightSim (strikes pressed in hit-stun are queued,
##   a stumbling fighter can still hold a guard).
const RULES: Dictionary = {
	State.NORMAL:       {"move": true,  "attack": true,  "block": true,  "hittable": true,
		"damage": Cfg.REACTION_DAMAGE_NORMAL_PERMILLE},
	State.RECOVERING:   {"move": true,  "attack": true,  "block": true,  "hittable": true,
		"damage": Cfg.REACTION_DAMAGE_RECOVERING_PERMILLE},
	State.HURT:         {"move": true,  "attack": true,  "block": true,  "hittable": true,
		"damage": Cfg.REACTION_DAMAGE_NORMAL_PERMILLE},
	State.OFF_BALANCE:  {"move": true,  "attack": false, "block": true,  "hittable": true,
		"damage": Cfg.REACTION_DAMAGE_NORMAL_PERMILLE},
	State.STUMBLING:    {"move": false, "attack": false, "block": true,  "hittable": true,
		"damage": Cfg.REACTION_DAMAGE_STUMBLING_PERMILLE},
	State.STAGGERED:    {"move": false, "attack": false, "block": false, "hittable": true,
		"damage": Cfg.REACTION_DAMAGE_STAGGERED_PERMILLE},
	State.KNEELING:     {"move": false, "attack": false, "block": false, "hittable": true,
		"damage": Cfg.REACTION_DAMAGE_KNEELING_PERMILLE},
	State.KNEE_DOWN:    {"move": false, "attack": false, "block": false, "hittable": false, "damage": 0},
	State.RAGDOLLED:    {"move": false, "attack": false, "block": false, "hittable": false, "damage": 0},
	State.KO_STUMBLING: {"move": false, "attack": false, "block": false, "hittable": false, "damage": 0},
	State.KO_DOWN:      {"move": false, "attack": false, "block": false, "hittable": false, "damage": 0},
}


## The fighter's reaction state right now (f: FighterState). Strongest state wins.
static func of(f: Object) -> int:
	if f.is_ko == 1:
		return State.KO_STUMBLING if f.ko_stumble > 0 else State.KO_DOWN
	if f.slip_timer > 0 or (f.kd_timer > 0 and f.kd_kind == 0):
		return State.RAGDOLLED
	if f.kd_timer > 0:
		return State.KNEE_DOWN
	if f.kneel_timer > 0:
		return State.KNEELING
	if f.hitstun > 0:
		return State.STAGGERED
	if f.stumble > 0:
		return State.STUMBLING
	if f.off_bal > 0:
		return State.OFF_BALANCE
	if f.hurt > 0:
		return State.HURT
	if f.kd_protect > 0:
		return State.RECOVERING
	return State.NORMAL


static func rules(f: Object) -> Dictionary:
	return RULES[of(f)]


## On a knee, down or out: none of the controls work (not even a guard), for as long as it lasts.
static func is_down(f: Object) -> bool:
	return of(f) >= State.KNEELING


static func is_hittable(f: Object) -> bool:
	return bool(rules(f)["hittable"])


## Clean-hit damage multiplier (per mille) for the state he's in. The grace period after getting
## up counts even when a hit has just put him in hit-stun (it's protection, not a pose).
static func damage_taken_pm(f: Object) -> int:
	var pm: int = int(rules(f)["damage"])
	if f.kd_protect > 0 and of(f) != State.RECOVERING:
		pm = pm * Cfg.REACTION_DAMAGE_RECOVERING_PERMILLE / 1000
	return pm


## Grade of a clean hit. A real counter is never brushed off.
static func grade_of(eff: int, counter: bool) -> int:
	if eff >= Cfg.BALANCE_SAVE:
		return Grade.SEVERE
	if eff >= Cfg.GRADE_HEAVY:
		return Grade.HEAVY
	return Grade.MODERATE if eff >= Cfg.BALANCE_FLINCH or counter else Grade.MINOR


## Frames without controls after a hit of this grade. `stun`: the strike's whole stun; `taken`: clean
## hits in a row he has taken without getting out of it (this one included).
static func lock_frames(stun: int, grade: int, taken: int, counter: bool, kick: bool = false) -> int:
	var lock: int = stun * maxi(Cfg.GRADE_LOCK_PERMILLE[grade], Cfg.LOCK_KICK_PERMILLE if kick else 0) / 1000
	if grade == Grade.SEVERE or counter:
		return lock
	return maxi(mini(lock, Cfg.LOCK_MIN_FRAMES), lock - Cfg.COMBO_LOOSEN_FRAMES * maxi(0, taken - 1))


## Frames after that lock before his hands are back up. They come up sooner the longer he has been under fire: he knows
## what is coming. `taken`: as above.
static func guard_lag(eff: int, taken: int) -> int:
	var lag: int = Cfg.HURT_GUARD_LAG_MIN + Cfg.HURT_GUARD_LAG * hurt_severity(eff) / 1000
	return maxi(Cfg.HURT_GUARD_LAG_MIN, lag - Cfg.COMBO_GUARD_SOONER * maxi(0, taken - 1))


## How badly a hit impairs him once he can act again, 0..1000.
static func hurt_severity(eff: int) -> int:
	return clampi((eff - Cfg.HURT_FROM_EFF) * 1000 / (Cfg.HURT_FULL_EFF - Cfg.HURT_FROM_EFF), 0, 1000)


## How hard f's strike is to stop right now (same scale as a hit's eff). 0 = anything stops it.
static func strike_hold(f: Object) -> int:
	if f.move_id == MoveDB.NONE or f.move_hit_done == 1 or f.caught_leg > 0 or MoveDB.is_push(f.move_id):
		return 0
	var m: Dictionary = MoveDB.get_move(f.move_id)
	var w: int = m["windup"]
	var punch: bool = MoveDB.is_punch(f.move_id)
	var from: int = w * (Cfg.HOLD_PUNCH_FROM_PERMILLE if punch else Cfg.HOLD_FROM_PERMILLE) / 1000
	var along: int = clampi((f.move_frame - from) * 1000 / maxi(1, w - from), 0, 1000)
	var hold: int = ((Cfg.HOLD_PUNCH_BASE if punch else Cfg.HOLD_BASE) + int(m["damage"]) * Cfg.HOLD_PER_DAMAGE) * along / 1000
	if f.move_frame > w - Cfg.HOLD_RELEASED_FRAMES:
		hold += Cfg.HOLD_RELEASED
	hold = hold * (1000 - f.fatigue_pm() * Cfg.HOLD_TIRED_LOSS / 1000) / 1000
	return hold * (1000 - f.hurt_pm() * Cfg.HOLD_HURT_LOSS / 1000) / 1000


## In the grace period after getting up (from a knockdown or a sweep).
static func in_grace(f: Object) -> bool:
	return f.kd_protect > 0


## May a reaction `next` start now? Only if it's at least as strong as the current one, so a
## stagger never replaces a ragdoll, and nothing replaces a knockout.
static func can_enter(f: Object, next: int) -> bool:
	return next >= of(f)


static func name_of(state: int) -> String:
	return NAMES[clampi(state, 0, NAMES.size() - 1)]
