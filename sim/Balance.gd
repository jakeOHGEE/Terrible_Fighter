## Losing his balance, and fighting to get it back.
##
## A shot that moves his weight off his feet (or a shove, or the fence) puts a fighter OFF BALANCE for a while instead of
## only staggering him: he is carried the way it drove him, steps to get under himself, and until he has settled he
## can't throw (the worse it is the longer), steers badly and is easier to put down. How bad it is and how long it
## takes come from what hit him, which way he was already moving, his feet, his legs, his tank and what he has taken.
##
## State (FighterState): off_bal frames left, off_total frames in all, off_sev how bad (0..1000), off_x / off_y which
## way (per mille, in the cage; shorter when he is carried less). Entered by enter(), eased by the clock in FightSim._phase_timers. Nothing is rolled.
extends RefCounted

const Cfg := preload("res://sim/FightConfig.gd")
const MoveDB := preload("res://sim/MoveDB.gd")
const CombatMath := preload("res://sim/CombatMath.gd")


## What he has left to stay up with, 0..1000: legs, tank, a clear head, both feet down, not already going.
static func hold_pm(d: Object, one_leg: bool = false) -> int:
	var pm: int = 1000
	pm -= Cfg.OFF_HOLD_TIRED * (1000 - d.stamina * 1000 / maxi(1, d.max_stamina)) / 1000
	pm -= Cfg.OFF_HOLD_LEGS * d.leg_damage_pm() / 1000
	pm -= Cfg.OFF_HOLD_HEAD * (Cfg.MAX_HP_HEAD - d.hp_head) / Cfg.MAX_HP_HEAD
	pm -= Cfg.OFF_HOLD_AGAIN * d.off_pm() / 1000
	if one_leg:
		pm -= Cfg.OFF_HOLD_ONE_LEG
	return clampi(pm, 0, 1000)


## How hard a shot (on the scale of FightSim._shot_eff) has to be to put him down at once. A man with something left
## saves himself from one a little over BALANCE_FALL; one who is already off balance goes to much less.
static func fall_line(d: Object, one_leg: bool = false) -> int:
	return Cfg.BALANCE_FALL + Cfg.OFF_SAVE_BAND * hold_pm(d, one_leg) / 1000 - Cfg.OFF_FALL_DROP * d.off_pm() / 1000


## Which way a strike drives him (per mille, in the cage): away from the man who threw it, or across with a hook or a
## round kick, and on the way he was already moving.
static func shot_way(a: Object, d: Object, move_id: int) -> Array[int]:
	var ux: int = d.pos_x - a.pos_x
	var uy: int = d.pos_y - a.pos_y
	var dist: int = maxi(1, CombatMath.isqrt(ux * ux + uy * uy))
	ux = ux * 1000 / dist
	uy = uy * 1000 / dist
	var side: int = MoveDB.drives_side(move_id)
	var back: int = CombatMath.isqrt(1000000 - side * side)
	# (The thrower's right is (-uy, ux); the other man faces him, so his own forward is -u and his own right (uy, -ux).)
	var fwd: int = d.vel_fwd * Cfg.OFF_WAY_PER_MM / Cfg.VEL_SCALE
	var right: int = d.vel_side * Cfg.OFF_WAY_PER_MM / Cfg.VEL_SCALE
	return way_of((ux * (back - fwd) + (right - side) * uy) / 1000, (uy * (back - fwd) - (right - side) * ux) / 1000)


## How fast he was already going that way (mm per frame, 0 = not at all): it carries him further.
static func going(a: Object, d: Object, way: Array[int]) -> int:
	var ux: int = d.pos_x - a.pos_x
	var uy: int = d.pos_y - a.pos_y
	var dist: int = maxi(1, CombatMath.isqrt(ux * ux + uy * uy))
	var vx: int = (-d.vel_fwd * ux + d.vel_side * uy) / dist
	var vy: int = (-d.vel_fwd * uy - d.vel_side * ux) / dist
	return maxi(0, (vx * way[0] + vy * way[1]) / 1000 / Cfg.VEL_SCALE)


## Puts him off balance if `power` (what it did to him, on the scale of _shot_eff) is enough for it. True if it did.
## carried: how much of carry() is left to do (per mille), when the shove itself already slides him along.
static func enter(d: Object, power: int, way: Array[int], along: int = 0, one_leg: bool = false, carried: int = 1000) -> bool:
	power += power * Cfg.OFF_LOAD_TIRED * d.fatigue_pm() / 1000000
	power += along * Cfg.OFF_LOAD_PER_MM
	if d.blocking != 0:
		power = power * Cfg.OFF_LOAD_GUARD_PERMILLE / 1000
	elif d.still_frames >= Cfg.PLANTED_FRAMES:
		power = power * Cfg.OFF_LOAD_PLANTED_PERMILLE / 1000
	var sev: int = (power - Cfg.OFF_FROM) * 1000 / (Cfg.OFF_FULL - Cfg.OFF_FROM)
	if sev < Cfg.OFF_MIN_SEV:
		return false
	sev = mini(1000, sev)
	var hold: int = hold_pm(d, one_leg)
	var frames: int = Cfg.OFF_FRAMES_MIN + (Cfg.OFF_FRAMES_MAX - Cfg.OFF_FRAMES_MIN) * sev / 1000
	frames = frames * (1000 + Cfg.OFF_SLOWER * (1000 - hold) / 1000) / 1000
	var now: int = d.off_pm()
	if now > 0:
		# On top of the last one: they add up, and he goes on the way both of them drive him.
		way = way_of(d.off_x * now / 1000 + way[0] * sev / 1000, d.off_y * now / 1000 + way[1] * sev / 1000)
		sev = mini(1000, maxi(sev, now) + mini(sev, now) / 3)
		frames = maxi(frames, d.off_bal)
	d.off_sev = sev
	d.off_total = frames
	d.off_bal = frames
	d.off_x = way[0] * carried / 1000
	d.off_y = way[1] * carried / 1000
	return true


## May he throw this yet? Punches need his weight back under him, kicks his feet as well.
static func holds_back(f: Object, move_id: int) -> bool:
	if f.off_bal == 0 or move_id == MoveDB.NONE:
		return false
	var share: int = f.off_sev * Cfg.OFF_NO_PUNCH / 1000
	if not MoveDB.is_punch(move_id):
		share += Cfg.OFF_NO_KICK
	return (f.off_total - f.off_bal) * 1000 < f.off_total * share


## How far his weight carries him this frame (mm).
static func carry(f: Object) -> Array[int]:
	var mm: int = Cfg.OFF_CARRY_MM * f.off_pm() # (x1000)
	return [CombatMath.div_round(f.off_x * mm, 1000000), CombatMath.div_round(f.off_y * mm, 1000000)]


## A direction, per mille ([0, 0] if there is none).
static func way_of(x: int, y: int) -> Array[int]:
	var l: int = CombatMath.isqrt(x * x + y * y)
	if l == 0:
		return [0, 0]
	return [x * 1000 / l, y * 1000 / l]
