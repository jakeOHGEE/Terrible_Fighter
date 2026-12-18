## Integer geometry and damage helpers. No floats.
extends RefCounted

const Cfg := preload("res://sim/FightConfig.gd")


## Integer square root (floor). Exact and identical on every machine.
static func isqrt(n: int) -> int:
	if n <= 0:
		return 0
	var x: int = n
	var y: int = (x + 1) / 2
	while y < x:
		x = y
		y = (x + n / x) / 2
	return x


## Square root rounded to the nearest integer (avoids a systematic downward drift).
static func isqrt_round(n: int) -> int:
	var r: int = isqrt(n)
	if n - r * r > r:
		return r + 1
	return r


## Integer division rounded to nearest (half away from zero). b must be > 0.
static func div_round(a: int, b: int) -> int:
	if a >= 0:
		return (a + b / 2) / b
	return -((-a + b / 2) / b)


static func dist_sq(ax: int, ay: int, bx: int, by: int) -> int:
	var dx: int = bx - ax
	var dy: int = by - ay
	return dx * dx + dy * dy


## Damage multiplier from the attacker's stamina: full power down to half a tank,
## then scaling down to the floor at empty. Gassed fighters hit softer.
static func stamina_factor(stamina: int, max_stamina: int) -> int:
	var floor_pm: int = Cfg.LOW_STAMINA_DAMAGE_FLOOR_PERMILLE
	if max_stamina <= 0:
		return floor_pm
	if stamina * 2 >= max_stamina:
		return 1000
	return floor_pm + (1000 - floor_pm) * stamina * 2 / max_stamina


## Footwork speed multiplier from leg damage (the limp).
static func limp_factor(hp_legs: int) -> int:
	var lo: int = Cfg.LIMP_MIN_SPEED_PERMILLE
	return lo + (1000 - lo) * hp_legs / Cfg.MAX_HP_LEGS


## Worn-out arms: a beaten-down guard meter takes power off your own strikes.
static func arm_fatigue_factor(guard: int) -> int:
	var knee: int = Cfg.MAX_GUARD * Cfg.WEAK_ARMS_GUARD_PERMILLE / 1000
	if guard >= knee:
		return 1000
	var lo: int = Cfg.WEAK_ARMS_MIN_DAMAGE_PERMILLE
	return lo + (1000 - lo) * guard / knee


## Body damage slows stamina recovery.
static func body_regen_factor(hp_body: int) -> int:
	var lo: int = Cfg.BODY_REGEN_MIN_PERMILLE
	return lo + (1000 - lo) * hp_body / Cfg.MAX_HP_BODY


static func counter_multiplier(caught_mid_strike: bool, in_counter_window: bool) -> int:
	if caught_mid_strike and in_counter_window:
		return Cfg.MULT_BOTH
	if in_counter_window:
		return Cfg.MULT_COUNTER_WINDOW
	if caught_mid_strike:
		return Cfg.MULT_CAUGHT_MID_STRIKE
	return 1000
