## Head movement: one real position for the head, moved by the stick, that decides what a punch hits.
##
## The position (FighterState.head_x / head_y, -1000..1000 each, never outside the circle) is how far he
## has slipped, seen from himself: +x = to his right, -x = to his left, +y = dipped forward and under,
## -y = leaned back. Nothing here is a "dodge state": a punch misses when the head really isn't where it
## was thrown.
##
##   stick        -> the position follows it at HEAD_SPEED (any direction, any depth)
##   quick slip   -> the head is thrown all the way out at QUICK_SPEED and comes back by itself
##   seen_x / y   -> where the opponent has SEEN the head: it trails the real one. A strike is aimed there
##                   during the first half of its wind-up (FighterState.move_aim_x / y), then it's on its way.
##                   So a head that has just moved is missed, and one held in one spot is found.
##   slip_habit   -> the same direction again and again gets read: strikes lead the head that way.
##
## Everything is integers. FightSim, DummyAI and the rig all ask outcome(), so what you see is what counted.
extends RefCounted

const Cfg := preload("res://sim/FightConfig.gd")
const MoveDB := preload("res://sim/MoveDB.gd")
const FightInput := preload("res://sim/FightInput.gd")
const CombatMath := preload("res://sim/CombatMath.gd")

# What head movement does to a strike that is in range.
const HITS: int = 0     # nothing: the head is where the strike went
const CLEARED: int = 1  # slipped it: it goes through where the head was
const PULLED: int = 2   # leaned back out of its reach
const INTO: int = 3     # moved the head into it (rock-paper-scissors): MULT_PUNISH and up
const CAUGHT: int = 4   # found out of position: held too long, or read
const LEANING: int = 5  # leaned back and it reached him anyway: on his heels, chin up
const MOVING: int = 6   # a body or leg shot: the head moved, the rest of him didn't

## Direction of each quick slip (index = MoveDB.EVADE_*).
const DIR_X: Array[int] = [0, -1000, 1000, 0, 0]
const DIR_Y: Array[int] = [0, 0, 0, 1000, -1000]


static func length(x: int, y: int) -> int:
	return CombatMath.isqrt(x * x + y * y)


## Which way the head is off the line: MoveDB.EVADE_* (0 = near enough the middle).
static func zone_of(x: int, y: int) -> int:
	if length(x, y) < Cfg.HEAD_CLEAR:
		return MoveDB.EVADE_NONE
	if absi(x) >= absi(y):
		return MoveDB.EVADE_SLIP_LEFT if x < 0 else MoveDB.EVADE_SLIP_RIGHT
	return MoveDB.EVADE_DUCK if y > 0 else MoveDB.EVADE_BACK


## Where the stick (or a held slip key) asks the head to be.
static func wanted(buttons: int) -> Array[int]:
	var x: int = FightInput.head_x(buttons) * 10
	var y: int = FightInput.head_y(buttons) * 10
	if x == 0 and y == 0:
		for ev: int in range(1, 5):
			if buttons & FightInput.evade_bit(ev):
				x += DIR_X[ev]
				y += DIR_Y[ev]
	var l: int = length(x, y)
	if l > 1000:
		x = x * 1000 / l
		y = y * 1000 / l
	return [x, y]


## Target and speed of the head this frame: [x, y, speed]. The one place that says who controls it.
static func _goal(f: Object, buttons: int, evade_type: int, blocking: bool) -> Array[int]:
	if f.hitstun > 0 or f.kd_timer > 0 or f.is_ko == 1 or f.slip_timer > 0 or f.kneel_timer > 0 \
			or f.stumble > 0 or f.caught_leg > 0:
		return [0, 0, Cfg.HEAD_RECOVER_SPEED] # no say in it: he comes back upright
	var speed: int = 1000 - f.fatigue_pm() * Cfg.HEAD_FATIGUE_PERMILLE / 1000
	if evade_type != 0:
		return [DIR_X[evade_type], DIR_Y[evade_type], Cfg.QUICK_SPEED * speed / 1000]
	var punching: bool = false
	if f.move_id != MoveDB.NONE:
		if not MoveDB.is_punch(f.move_id):
			return [0, 0, Cfg.HEAD_RECOVER_SPEED] # kicks and knees need him over the standing leg
		punching = true
	var t: Array[int] = wanted(buttons)
	if blocking:
		t[0] = t[0] * Cfg.HEAD_GUARD_PERMILLE / 1000
		t[1] = t[1] * Cfg.HEAD_GUARD_PERMILLE / 1000
	var s: int = Cfg.HEAD_SPEED
	if t[0] == 0 and t[1] == 0:
		# Back to the stance, unhurried; a punch thrown from the slip is thrown from there.
		s = Cfg.HEAD_SETTLE_SPEED if punching and f.move_hit_done == 0 else Cfg.HEAD_RETURN_SPEED
	elif punching:
		s = s * Cfg.HEAD_PUNCH_PERMILLE / 1000
	return [t[0], t[1], s * speed / 1000]


static func _toward(x: int, y: int, goal: Array[int]) -> Array[int]:
	var dx: int = goal[0] - x
	var dy: int = goal[1] - y
	var l: int = length(dx, dy)
	if l <= goal[2]:
		return [goal[0], goal[1]]
	return [x + CombatMath.div_round(dx * goal[2], l), y + CombatMath.div_round(dy * goal[2], l)]


## Moves the head one frame. Returns what it costs him (stamina). FightSim calls it for both fighters
## after both have had their controls read.
static func step(f: Object, buttons: int) -> int:
	var x: int = f.head_x
	var y: int = f.head_y
	var goal: Array[int] = _goal(f, buttons, f.evade_type, f.blocking != 0)
	var at: Array[int] = _toward(x, y, goal)
	f.head_px = x
	f.head_py = y
	f.head_x = at[0]
	f.head_y = at[1]
	if f.evade_type != 0:
		if f.evade_frame == 0:
			f.slip_habit[f.evade_type - 1] = mini(Cfg.HABIT_MAX, f.slip_habit[f.evade_type - 1] + Cfg.HABIT_PER_SLIP)
		f.evade_frame += 1
		if f.evade_frame >= Cfg.QUICK_FRAMES:
			f.evade_type = 0
			f.evade_frame = 0
		f.head_zone = zone_of(f.head_x, f.head_y)
		return 0 # paid for when it started
	var z: int = zone_of(f.head_x, f.head_y)
	if z != f.head_zone:
		if z != 0 and f.evade_age > Cfg.QUICK_FRAMES + 4:
			f.slip_habit[z - 1] = mini(Cfg.HABIT_MAX, f.slip_habit[z - 1] + Cfg.HABIT_PER_LEAN)
		f.head_zone = z
	if goal[0] == 0 and goal[1] == 0:
		return 0
	var deep: int = length(at[0], at[1])
	if deep <= Cfg.HEAD_FREE:
		return 0
	return length(at[0] - x, at[1] - y) * Cfg.HEAD_MOVE_COST / 1000 + deep * Cfg.HEAD_HOLD_COST / 1000


## End of the frame: what the opponent has seen of it catches up, and habits fade.
static func watch(f: Object) -> void:
	var at: Array[int] = _toward(f.seen_x, f.seen_y, [f.head_x, f.head_y, Cfg.HEAD_SEEN_SPEED])
	f.seen_x = at[0]
	f.seen_y = at[1]
	if f.evade_age < 999:
		f.evade_age += 1
	for i: int in 4:
		if f.slip_habit[i] > 0:
			f.slip_habit[i] = maxi(0, f.slip_habit[i] - Cfg.HABIT_DECAY)


static func reset(f: Object) -> void:
	f.head_x = 0
	f.head_y = 0
	f.head_px = 0
	f.head_py = 0
	f.seen_x = 0
	f.seen_y = 0
	f.head_zone = 0
	f.evade_type = 0
	f.evade_frame = 0
	f.evade_buf = 0
	f.evade_buf_frames = 0


## How much a strike leads the head in direction `ev` because he always goes there (0 = not read).
static func read_lead(d: Object, ev: int) -> int:
	if ev == 0:
		return 0
	return clampi((d.slip_habit[ev - 1] - Cfg.HABIT_FREE) * Cfg.HABIT_LEAD_PERMILLE / 1000, 0, Cfg.HABIT_LEAD_MAX)


## What d's head at (hx, hy) does to strike `move_id`, aimed at (ax, ay), `dist` mm away with `reach`
## mm of range. Pure.
static func outcome(move_id: int, dist: int, reach: int, ax: int, ay: int, hx: int, hy: int, d: Object) -> int:
	if d.hitstun > 0 or d.kd_timer > 0 or d.kneel_timer > 0 or d.ko_stumble > 0:
		return HITS # not moving his head: it's being moved for him
	var head_strike: bool = int(MoveDB.get_move(move_id)["zone"]) == MoveDB.ZONE_HEAD
	# The way he went since it was aimed, less whatever was read in advance.
	var dx: int = hx - ax
	var dy: int = hy - ay
	var went: int = length(dx, dy)
	var clear: int = went
	if went >= Cfg.HEAD_CLEAR:
		clear = went - read_lead(d, zone_of(dx, dy))
	for ev: int in range(1, 5):
		if MoveDB.punishes(move_id, ev):
			if _heads(hx, hy, ev) or (head_strike and _heads(dx, dy, ev)):
				return INTO
	if not head_strike:
		return MOVING if length(hx, hy) >= Cfg.HEAD_CLEAR else HITS
	if hy <= -Cfg.HEAD_FREE and dist + lean_mm(hy) > reach: # (a little sway doesn't count)
		return PULLED
	# Forward only gets under it if the head is really down there: coming up out of a lean meets the punch.
	var under: bool = dy > absi(dx)
	if clear >= (Cfg.HEAD_CLEAR_DIP if under else Cfg.HEAD_CLEAR) and (not under or hy >= Cfg.HEAD_CLEAR):
		# Leaning straight back only gets away from a strike by its reach (above).
		if hy >= 0 or absi(dx) >= Cfg.HEAD_CLEAR:
			return CLEARED
	if hy <= -Cfg.HEAD_CLEAR:
		return LEANING
	return CAUGHT if length(hx, hy) >= Cfg.HEAD_CLEAR else HITS


## Is (x, y) a real move in direction `ev` (within 45 degrees of it)?
static func _heads(x: int, y: int, ev: int) -> bool:
	return zone_of(x, y) == ev


## How far back (mm) a lean of `hy` takes the chin.
static func lean_mm(hy: int) -> int:
	return maxi(0, -hy) * Cfg.LEAN_BACK_MM / 1000


## A strike's range from where the attacker's own body is: leaning back, his fists start further away.
static func reach_of(a: Object, move_id: int) -> int:
	var r: int = int(MoveDB.get_move(move_id)["range_mm"])
	if MoveDB.is_punch(move_id):
		r -= maxi(0, -a.head_y) * Cfg.LEAN_BACK_REACH_MM / 1000
		r = maxi(r, Cfg.MIN_SEPARATION_MM + 20) # chest to chest it still gets there
	return r


## Punching power (per mille) from this head position: a slip loads one side (left: the lead hand,
## right: the rear hand) and takes the weight off the other; leaning back there is little behind it.
static func punch_power(move_id: int, x: int, y: int) -> int:
	if not MoveDB.is_punch(move_id):
		return 1000
	var off: int = x if int(MoveDB.get_move(move_id)["limb"]) == MoveDB.LIMB_LEAD_HAND else -x
	return 1000 - maxi(0, off) * Cfg.SLIP_WRONG_SIDE_LOSS / 1000 - maxi(0, -y) * Cfg.LEAN_BACK_POWER_LOSS / 1000


## The head `frames` from now if he keeps doing what he's doing (the rig aims strikes with it).
static func predict(f: Object, frames: int) -> Array[int]:
	var at: Array[int] = [f.head_x, f.head_y]
	var ev: int = f.evade_type
	var ef: int = f.evade_frame
	for k: int in mini(frames, 30):
		var goal: Array[int] = _goal(f, f.prev_buttons, ev, f.blocking != 0)
		at = _toward(at[0], at[1], goal)
		if ev != 0:
			ef += 1
			if ef >= Cfg.QUICK_FRAMES:
				ev = 0
		elif at[0] == goal[0] and at[1] == goal[1]:
			break
	return at
