## Facial cuts: four separate wounds per fighter (left / right brow, left / right cheek).
##
## The wound model follows the active-ragdoll toolkit's (one record per wound: where it is, how bad,
## open or closed, re-openable), rebuilt in integers so it is part of the deterministic fight:
##   cut_sev    0..1000  how open the cut is now: what bleeds
##   cut_peak   0..1000  the worst it has been: the tissue damage that treatment can't undo
##   cut_wear   0..1000  bruising / swelling at that spot: makes the skin there split more easily
##   cut_taped  0 / 1    the corner has closed it (a clean shot on it can open it again)
## All four live in FighterState (copy_from / to_ints). Blood itself is only drawn (world/Blood.gd).
##
## LEFT and RIGHT are always the cut fighter's own left and right.
extends RefCounted

const Cfg := preload("res://sim/FightConfig.gd")
const MoveDB := preload("res://sim/MoveDB.gd")
const FightInput := preload("res://sim/FightInput.gd")

const LEFT_CHEEK: int = 0
const LEFT_BROW: int = 1
const RIGHT_CHEEK: int = 2
const RIGHT_BROW: int = 3
const COUNT: int = 4
const NAMES: Array[String] = ["left cheek", "left eyebrow", "right cheek", "right eyebrow"]

## Where each head strike lands, per mille: [left cheek, left brow, right cheek, right brow].
## The fighters face each other, so a left hand finds the other man's right side and a right hand
## his left. Straights come down the middle (mostly their own side); hooks and round kicks only
## ever land on one side; uppercuts and the knee come up from underneath.
const LANDS: Dictionary = {
	MoveDB.JAB: [120, 180, 280, 420],
	MoveDB.CROSS: [340, 410, 110, 140],
	MoveDB.LEAD_HOOK: [0, 0, 550, 450],
	MoveDB.REAR_HOOK: [550, 450, 0, 0],
	MoveDB.LEAD_UPPERCUT: [230, 70, 500, 200],
	MoveDB.REAR_UPPERCUT: [500, 200, 230, 70],
	MoveDB.HEAD_KICK: [400, 600, 0, 0],
	MoveDB.LEAD_HEAD_KICK: [0, 0, 400, 600],
	MoveDB.REAR_KNEE: [270, 430, 120, 180],
	MoveDB.LEAD_KNEE: [120, 180, 270, 430],
}
const LANDS_DEFAULT: Array = [250, 250, 250, 250]

## How well a strike splits skin compared with its damage (per mille): bone on bone cuts, a
## jab mostly scrapes, an uppercut lands on the jaw.
const EDGE: Dictionary = {
	MoveDB.JAB: 900, MoveDB.CROSS: 1000, MoveDB.LEAD_HOOK: 1100, MoveDB.REAR_HOOK: 1100,
	MoveDB.LEAD_UPPERCUT: 800, MoveDB.REAR_UPPERCUT: 800,
	MoveDB.HEAD_KICK: 1300, MoveDB.LEAD_HEAD_KICK: 1300, MoveDB.REAR_KNEE: 1300,
	MoveDB.LEAD_KNEE: 1300, MoveDB.LEAD_HIGH_TEEP: 700, MoveDB.REAR_HIGH_TEEP: 700,
}


static func is_left(spot: int) -> bool:
	return spot == LEFT_CHEEK or spot == LEFT_BROW


static func is_brow(spot: int) -> bool:
	return spot == LEFT_BROW or spot == RIGHT_BROW


## The spot a strike lands on for a roll in [0, 999].
static func spot_for(move_id: int, roll: int) -> int:
	var w: Array = LANDS.get(move_id, LANDS_DEFAULT)
	var sum: int = 0
	for s: int in COUNT:
		sum += int(w[s])
		if roll < sum:
			return s
	return COUNT - 1


## Chance (per mille) that a clean head shot cuts him at `spot`. Zero for light shots.
static func chance_pm(f: Object, spot: int, move_id: int, dmg: int) -> int:
	var edge: int = dmg * int(EDGE.get(move_id, 1000)) / 1000
	if edge < Cfg.CUT_MIN_EDGE:
		return 0
	var c: int = (edge - Cfg.CUT_MIN_EDGE) * Cfg.CUT_CHANCE_PER_EDGE_PERMILLE / 1000 \
		+ Cfg.CUT_CHANCE_BASE + int(f.cut_wear[spot]) * Cfg.CUT_CHANCE_WEAR / 1000
	if int(f.cut_peak[spot]) > 0:
		c += Cfg.CUT_CHANCE_REOPEN # the skin is already split there
	return mini(c, Cfg.CUT_CHANCE_MAX)


## A clean head shot landed: bruises the spot it hit, and may open (or widen) a cut there.
## Returns the "cut" event, or {} when the skin held.
static func on_head_hit(state: Object, d_idx: int, move_id: int, dmg: int) -> Dictionary:
	if dmg <= 0:
		return {}
	var f: Object = state.fighters[d_idx]
	var spot: int = spot_for(move_id, state.roll_permille())
	var c: int = chance_pm(f, spot, move_id, dmg)
	f.cut_wear[spot] = mini(1000, int(f.cut_wear[spot]) + dmg * Cfg.CUT_WEAR_PERMILLE / 1000)
	if c <= 0 or state.roll_permille() >= c:
		return {}
	var edge: int = dmg * int(EDGE.get(move_id, 1000)) / 1000
	var gain: int = clampi(Cfg.CUT_GAIN_BASE + (edge - Cfg.CUT_MIN_EDGE) * Cfg.CUT_GAIN_PER_EDGE,
		Cfg.CUT_GAIN_BASE, Cfg.CUT_GAIN_MAX)
	var opened: bool = int(f.cut_sev[spot]) == 0
	var reopened: bool = opened and int(f.cut_peak[spot]) > 0
	f.cut_sev[spot] = mini(1000, int(f.cut_sev[spot]) + gain)
	f.cut_peak[spot] = maxi(int(f.cut_peak[spot]), int(f.cut_sev[spot]))
	f.cut_taped[spot] = 0 # whatever the corner put on it is gone
	return {"type": "cut", "fighter": d_idx, "spot": spot, "severity": int(f.cut_sev[spot]),
		"gain": gain, "opened": opened, "reopened": reopened, "move": move_id}


## The corner can't close a cut past this: small ones close fully, deep ones stay partly open.
static func floor_of(f: Object, spot: int) -> int:
	return maxi(0, int(f.cut_peak[spot]) - Cfg.CUT_FULL_HEAL_PEAK) * Cfg.CUT_LASTING_PERMILLE / 1000


## True while the corner can still do something for this cut.
static func treatable(f: Object, spot: int) -> bool:
	return int(f.cut_sev[spot]) > floor_of(f, spot)


## The cut the corner is on: the one it's busy with or the fighter asked for, else the worst one it
## can still help.
## -1 = nothing (left) to treat.
static func target(f: Object) -> int:
	if f.cut_focus >= 0 and treatable(f, f.cut_focus):
		return f.cut_focus
	var best: int = -1
	for s: int in COUNT:
		if treatable(f, s) and (best < 0 or int(f.cut_sev[s]) > int(f.cut_sev[best])):
			best = s
	return best


## Which cut a button pressed in the corner picks: hands = eyebrows, kicks = cheeks, lead = left,
## rear = right. On a pad that is the diamond of face buttons laid over his face.
static func focus_from(pressed: int) -> int:
	if pressed & FightInput.LEAD:
		return LEFT_BROW
	if pressed & FightInput.REAR:
		return RIGHT_BROW
	if pressed & FightInput.KICK_LEAD:
		return LEFT_CHEEK
	if pressed & FightInput.KICK_REAR:
		return RIGHT_CHEEK
	return -1


## He tells the corner which cut to see to.
static func ask_for(f: Object, pressed: int) -> void:
	var want: int = focus_from(pressed)
	if want >= 0 and treatable(f, want):
		f.cut_focus = want


## One frame of corner work between rounds. One pair of hands: only one cut at a time, and he stays
## on it until it's done (or he's sent to another), so a badly cut fighter goes back out with some
## of them still open. Never touches health or bruising.
static func treat(f: Object, idx: int, pressed: int) -> Dictionary:
	ask_for(f, pressed)
	var s: int = target(f)
	f.cut_focus = s
	if s < 0:
		return {}
	var low: int = floor_of(f, s)
	f.cut_taped[s] = 1
	f.cut_sev[s] = maxi(low, int(f.cut_sev[s]) - Cfg.CUT_TREAT_PER_FRAME)
	if int(f.cut_sev[s]) > low:
		return {}
	return {"type": "cut_treated", "fighter": idx, "spot": s, "severity": low, "closed": low == 0}


## All his open cuts together, 0..1000.
static func bleeding(f: Object) -> int:
	var sum: int = 0
	for s: int in COUNT:
		sum += int(f.cut_sev[s])
	return mini(1000, sum)


## How much slower his head clears while he bleeds (per mille of the normal recovery lost).
static func regen_loss_pm(f: Object) -> int:
	return bleeding(f) * Cfg.CUT_REGEN_LOSS_PERMILLE / 1000
