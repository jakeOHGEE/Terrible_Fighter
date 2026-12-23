## Bloody noses and mouths: hard clean shots to the face add up at the nose and at the mouth until they bleed, and
## every good shot after that makes it worse. The cuts (sim/Cuts.gd) are separate wounds and work as they always did.
##   0 = nose, 1 = mouth
##   face_wear   what each has taken so far (stays for the whole fight)
##   face_bleed  0..1000 how much it bleeds now
## Nothing is rolled, and it changes nothing about the fight: world/Blood.gd shows it.
extends RefCounted

const Cfg := preload("res://sim/FightConfig.gd")
const MoveDB := preload("res://sim/MoveDB.gd")

const NOSE: int = 0
const MOUTH: int = 1
const COUNT: int = 2
const NAMES: Array[String] = ["nose", "mouth"]

## How much of a shot each takes (per mille): straights and knees come down the middle onto the nose, hooks land on
## the jaw, uppercuts drive the teeth together.
const TAKES: Dictionary = {
	MoveDB.JAB: [900, 350], MoveDB.CROSS: [850, 450],
	MoveDB.LEAD_HOOK: [150, 850], MoveDB.REAR_HOOK: [150, 850],
	MoveDB.LEAD_UPPERCUT: [350, 900], MoveDB.REAR_UPPERCUT: [350, 900],
	MoveDB.HEAD_KICK: [250, 700], MoveDB.LEAD_HEAD_KICK: [250, 700],
	MoveDB.REAR_KNEE: [900, 600], MoveDB.LEAD_KNEE: [900, 600],
	MoveDB.LEAD_HIGH_TEEP: [800, 600], MoveDB.REAR_HIGH_TEEP: [800, 600],
}
const TAKES_DEFAULT: Array = [500, 500]


## A clean head shot landed. Returns what started or got worse: [{"type": "bleed", ...}].
static func on_head_hit(f: Object, d_idx: int, move_id: int, dmg: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var hard: int = dmg - Cfg.FACE_MIN_DAMAGE
	if hard <= 0:
		return out
	var takes: Array = TAKES.get(move_id, TAKES_DEFAULT)
	for w: int in COUNT:
		var got: int = hard * int(takes[w]) / 1000
		if got <= 0:
			continue
		f.face_wear[w] = mini(1000, f.face_wear[w] + got)
		if got < Cfg.FACE_MIN_SHARE or f.face_wear[w] < Cfg.FACE_BLEEDS_AT:
			continue
		var opened: bool = f.face_bleed[w] == 0
		f.face_bleed[w] = mini(1000, f.face_bleed[w] + Cfg.FACE_BLEED_BASE + got * Cfg.FACE_BLEED_PER_POINT)
		out.append({"type": "bleed", "fighter": d_idx, "where": w, "severity": f.face_bleed[w], "opened": opened, "move": move_id})
	return out


## As far down as the corner can get it (0 = it stops).
static func lasting(f: Object, w: int) -> int:
	return maxi(0, f.face_wear[w] - Cfg.FACE_LASTING_FROM) * Cfg.FACE_LASTING_PERMILLE / 1000


## One frame in the corner: pressure on the nose, water for the mouth. A bad one doesn't stop altogether.
static func treat(f: Object) -> void:
	for w: int in COUNT:
		f.face_bleed[w] = maxi(mini(lasting(f, w), f.face_bleed[w]), f.face_bleed[w] - Cfg.FACE_TREAT_PER_FRAME)
