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
	speed = speed * (1000 - f.hurt_pm() * Cfg.HURT_HEAD_PERMILLE / 1000) / 1000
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


## Where d's head is with it at (hx, hy): [to his right, up from the canvas, toward the opponent] in mm.
## Slips and dips lower it; so do a low guard and going down for a body punch.
static func head_place(d: Object, hx: int, hy: int) -> Array[int]:
	var dip: int = maxi(0, hy)
	var back: int = maxi(0, -hy)
	var side: int = hx * Cfg.HEAD_SIDE_MM / 1000
	var low: int = dip * 386 / 1000 - dip * dip * 86 / 1000000 + absi(hx) * dip * 60 / 1000000 \
		+ hx * hx * 94 / 1000000 + back * back * 90 / 1000000
	var fwd: int = dip * Cfg.HEAD_DIP_FWD_MM / 1000 - back * Cfg.HEAD_LEAN_BACK_MM / 1000
	if d.blocking == 2:
		low += Cfg.HEAD_GUARD_LOW[0]
		fwd += Cfg.HEAD_GUARD_LOW[1]
	if d.move_id == MoveDB.BODY_JAB or d.move_id == MoveDB.BODY_CROSS:
		var m: Dictionary = MoveDB.get_move(d.move_id)
		var into: int = mini(1000, d.move_frame * 1000 / int(m["windup"]))
		var out: int = d.move_frame - int(m["windup"]) - int(m["active"])
		if out > 0:
			into = maxi(0, 1000 - out * 1000 / int(m["recovery"]))
		var by: Array[int] = Cfg.HEAD_BODY_JAB if d.move_id == MoveDB.BODY_JAB else Cfg.HEAD_BODY_CROSS
		low += by[0] * into / 1000
		fwd += by[1] * into / 1000
		side += by[2] * into / 1000
	return [side, (Cfg.HEAD_HEIGHT_MM - low) * Cfg.WEIGHT_HEIGHT[d.weight_class] / 1000, fwd]


## Does a knee meet his head on its way? It comes up in front of the one who throws it, along one line, to
## one height: the head has to hang low enough, in front of him, and on that line. (Nothing here asks
## whether he "ducked": a head beside the knee, over it or back out of its way is missed.)
static func knee_finds_head(a: Object, move_id: int, dist: int, hx: int, hy: int, d: Object) -> bool:
	if d.kd_timer > 0 or d.kneel_timer > 0 or d.ko_stumble > 0:
		return false # (on a knee: the strike to the body, as before)
	var head: Array[int] = head_place(d, hx, hy)
	if head[1] - Cfg.HEAD_RADIUS_MM > Cfg.KNEE_TOP_MM * Cfg.WEIGHT_HEIGHT[a.weight_class] / 1000:
		return false
	var line: int = Cfg.KNEE_LINE_MM[0 if move_id == MoveDB.LEAD_KNEE else 1]
	if absi(-head[0] - line) > Cfg.KNEE_WIDE_MM: # (they face each other: his right is the other one's left)
		return false
	var out: int = mini(Cfg.KNEE_OUT_MM, dist - Cfg.KNEE_TRUNK_MM)
	return absi(dist - head[2] - out) <= Cfg.KNEE_DEEP_MM


## What d's head at (hx, hy) does to strike `move_id`, aimed at (ax, ay), `dist` mm away with `reach`
## mm of range. Pure.  = who throws it (knees: how tall he is).
static func outcome(move_id: int, dist: int, reach: int, ax: int, ay: int, hx: int, hy: int, d: Object, a: Object = null) -> int:
	if MoveDB.is_knee(move_id):
		if knee_finds_head(a if a != null else d, move_id, dist, hx, hy, d):
			return INTO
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
	# Thrown hurt, it isn't put on the spot: less of a slip gets clear of it.
	var wild: int = a.move_hurt * Cfg.HURT_AIM_LOSS / 1000 if a != null else 0
	if clear >= (Cfg.HEAD_CLEAR_DIP if under else Cfg.HEAD_CLEAR) - wild and (not under or hy >= Cfg.HEAD_CLEAR - wild):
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


## How far back (mm) d's head is because of the kick he is throwing, `dist` mm from the other man, `ahead` frames from now.
static func kick_back(d: Object, dist: int, ahead: int = 0) -> int:
	if d.move_id == MoveDB.NONE or d.caught_leg > 0 or not Cfg.KICK_BACK_MM.has(d.move_id): # (held by the leg he stays where he is)
		return 0
	var at: Array[int] = [0, 0]
	for k: int in 2:
		var row: Array = Cfg.KICK_BACK_MM[d.move_id][k]
		var fr: int = d.move_frame + ahead
		var i: int = fr / 3
		if i >= row.size():
			continue
		var next: int = int(row[i + 1]) if i + 1 < row.size() else 0
		at[k] = int(row[i]) + (next - int(row[i])) * (fr % 3) / 3
	var near: int = clampi((950 - dist) * 1000 / 200, 0, 1000)
	return (at[1] + (at[0] - at[1]) * near / 1000) * Cfg.KICK_BACK_BUILD[d.weight_class] / 1000


## A punch or a knee at a man in the middle of his own kick: how many mm he has taken himself out of its reach (0 = he hasn't).
## (The ribs stay in reach, except when he leans right back to kick high.)
static func kicked_away(move_id: int, dist: int, reach: int, d: Object, ahead: int = 0) -> int:
	if not MoveDB.is_punch(move_id) and not MoveDB.is_knee(move_id):
		return 0
	var back: int = kick_back(d, dist, ahead)
	if MoveDB.is_knee(move_id) and back >= Cfg.KICK_BACK_KNEE_MM and dist > reach - Cfg.KICK_BACK_KNEE_END_MM:
		return maxi(1, dist + back - reach) # (nothing leans in after him behind a knee that only just gets there)
	if int(MoveDB.get_move(move_id)["zone"]) != MoveDB.ZONE_HEAD:
		back = back * Cfg.KICK_BACK_BODY_PERMILLE / 1000 if MoveDB.is_high_teep(d.move_id) else 0
	return maxi(0, dist + back - maxi(reach, dist) - Cfg.KICK_BACK_SPARE_MM) if back > 0 else 0


## Walking forward into the strike he is throwing? A punch goes by his feet right now, anything else by how he came into it.
static func walks_in(f: Object) -> bool:
	return (f.vel_fwd if MoveDB.is_punch(f.move_id) else f.move_momentum) >= Cfg.PLANT_SPEED


## The step-in of the strike he is throwing, mm a tick, and how many ticks it takes.
static func step_in(f: Object) -> Array[int]:
	var ticks: int = maxi(1, int(MoveDB.get_move(f.move_id)["windup"]) * f.move_windup_pm / 1000)
	return [maxi(0, int(MoveDB.get_move(f.move_id)["lunge_mm"]) + f.move_step) / ticks, ticks]


## How far (mm) his body is in over his planted feet behind his own strike, `ahead` ticks from now: the part of the step-in
## that his feet didn't make. All of it by the time it can land, gone again when the strike is over. Where he stands is not touched.
static func press(f: Object, ahead: int = 0) -> int:
	if f.move_id == MoveDB.NONE or f.hitstun > 0 or f.kd_timer > 0 or f.caught_leg > 0:
		return 0
	var m: Dictionary = MoveDB.get_move(f.move_id)
	var by: Array[int] = step_in(f)
	if by[0] == 0:
		return 0
	var walks: bool = walks_in(f)
	var to_go: int = maxi(0, by[1] - f.move_ticks)
	if to_go > 0 and f.move_frame < int(m["windup"]):
		if walks:
			return maxi(0, by[0] * f.move_ticks - f.move_gone) # (the rest of it his feet will make)
		return maxi(0, by[0] * mini(by[1], f.move_ticks + ahead) - f.move_gone)
	var most: int = maxi(0, by[0] * by[1] - f.move_gone)
	var out: int = f.move_frame + ahead - int(m["windup"]) - int(m["active"])
	return most if MoveDB.is_committed(f.move_id, f.move_frame) else most * maxi(0, int(m["recovery"]) - out) / int(m["recovery"])


## The distance that counts between them, their feet being `dist` apart: both may be leaning in behind a strike.
static func between(a: Object, d: Object, dist: int, ahead: int = 0) -> int:
	return maxi(mini(dist, Cfg.MIN_SEPARATION_MM), dist - press(a, ahead) - press(d, ahead))


## A strike's range from where the attacker's own body is: leaning back, his fists start further away.
static func reach_of(a: Object, move_id: int) -> int:
	var r: int = int(MoveDB.get_move(move_id)["range_mm"])
	if MoveDB.is_punch(move_id):
		r -= maxi(0, -a.head_y) * Cfg.LEAN_BACK_REACH_MM / 1000
		r -= a.move_hurt * Cfg.HURT_REACH_MM / 1000 # thrown hurt: no legs under it
		r = maxi(r, Cfg.MIN_SEPARATION_MM + 20) # chest to chest it still gets there
	return r + surge_reach(a, move_id)


## What a momentum teep (thrown walking in) has on top of a standing one's range.
static func surge_reach(a: Object, move_id: int) -> int:
	if a.move_surge == 0 or not MoveDB.is_teep(move_id):
		return 0
	return int(Cfg.MOMENTUM_TEEP_REACH_MM[0 if move_id == MoveDB.TEEP else 1][a.weight_class])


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
