## The fence as it really stands: an octagon (integers only), corners at every 45 degrees with one on each axis.
## Used for everything that asks where the cage ends, so the fight stops where the chain link is drawn
## (world/DebugArena._build_cage) all the way round, not on a circle that runs through the middle of its sides.
##
## Everything is worked out in one eighth of the cage (0 <= x <= y) and turned back: any two spots that mirror each
## other get answers that mirror each other to the millimetre.
extends RefCounted

const Cfg := preload("res://sim/FightConfig.gd")
const CombatMath := preload("res://sim/CombatMath.gd")

const ONE: int = 100000
const SIN_S: int = 38268  # which way a side faces: 22.5 degrees off the axis
const COS_S: int = 92388
const DIAG: int = 70711   # ...and a corner between two axes
const SIDE_MM: int = Cfg.RING_RADIUS_MM * COS_S / ONE # from the middle to the middle of a side


## How far a spot is inside the nearest side (mm; negative = through it).
static func gap(x: int, y: int) -> int:
	var lo: int = mini(absi(x), absi(y))
	var hi: int = maxi(absi(x), absi(y))
	return SIDE_MM - (lo * SIN_S + hi * COS_S + ONE - 1) / ONE


## How far from the middle a corner is for someone who keeps `margin` mm away from both of its sides.
static func corner_mm(margin: int) -> int:
	return (SIDE_MM - margin) * ONE / COS_S


## The nearest spot at least `margin` mm inside every side, and the way out through the fence from there:
## [x, y, out x, out y], the last two per mille. In a corner the way out is straight into the corner.
static func hold(x: int, y: int, margin: int) -> Array[int]:
	var sx: int = -1 if x < 0 else 1
	var sy: int = -1 if y < 0 else 1
	var turned: bool = absi(x) > absi(y)
	var lo: int = mini(absi(x), absi(y))
	var hi: int = maxi(absi(x), absi(y))
	var nx: int = SIN_S * 1000 / ONE
	var ny: int = COS_S * 1000 / ONE
	var over: int = margin - gap(x, y)
	if over > 0:
		lo -= (over * SIN_S + ONE - 1) / ONE
		hi -= (over * COS_S + ONE - 1) / ONE
		if lo <= 0: # past the end of this side: into the corner on the axis
			lo = 0
			hi = corner_mm(margin)
			nx = 0
			ny = 1000
		elif lo >= hi: # ...or the one between the axes
			lo = (SIDE_MM - margin) * ONE / (SIN_S + COS_S)
			hi = lo
			nx = DIAG * 1000 / ONE
			ny = nx
	if turned:
		return [hi * sx, lo * sy, ny * sx, nx * sy]
	return [lo * sx, hi * sy, nx * sx, ny * sy]


## How far someone can go from a spot in the direction (dx, dy) before he is `margin` mm off a side (mm).
static func room(x: int, y: int, dx: int, dy: int, margin: int) -> int:
	var dist: int = CombatMath.isqrt(dx * dx + dy * dy)
	if dist == 0:
		return 0
	var best: int = 4 * Cfg.RING_RADIUS_MM
	for side: int in 8:
		var a: int = SIN_S if side & 4 == 0 else COS_S
		var b: int = COS_S if side & 4 == 0 else SIN_S
		var ox: int = a if side & 1 == 0 else -a
		var oy: int = b if side & 2 == 0 else -b
		var toward: int = ox * dx + oy * dy
		if toward > 0:
			best = mini(best, maxi(0, (SIDE_MM - margin) * ONE - ox * x - oy * y) * dist / toward)
	return best
