## Authoritative fight simulation. Call step(p1_input, p2_input) exactly 60 times per second.
## Returns a list of event dictionaries the presentation layer can react to
## (sounds, camera shake, hit sparks). Events never feed back into the sim.
##
## Each frame runs in four phases so neither player gets an advantage for being P1:
##   A. controls   - each fighter reads only their own input and state
##   B. movement   - both move from the SAME start-of-frame positions, then spacing is resolved
##   C. hits       - both fighters' strikes are checked against the same snapshot, then applied together
##   D. timers     - move frames, stun, stamina, knockdown timers, round clock
extends RefCounted

const Cfg := preload("res://sim/FightConfig.gd")
const MoveDB := preload("res://sim/MoveDB.gd")
const FightInput := preload("res://sim/FightInput.gd")
const FighterState := preload("res://sim/FighterState.gd")
const FightState := preload("res://sim/FightState.gd")
const CombatMath := preload("res://sim/CombatMath.gd")

var state: FightState = FightState.new()


func _init(seed_value: int = 12345) -> void:
	state.setup(seed_value)


func fighter(i: int) -> FighterState:
	return state.fighters[i]


## Advance the fight by exactly one frame.
func step(p1_input: int, p2_input: int) -> Array[Dictionary]:
	var events: Array[Dictionary] = []
	if state.winner != -1:
		return events
	state.frame += 1

	var inputs: Array[int] = [p1_input, p2_input]
	if state.break_frames_left > 0:
		_phase_break(inputs, events)
		return events
	if state.hitstop > 0:
		_phase_hitstop(inputs)
		return events

	for i: int in 2:
		_phase_controls(i, inputs[i], events)

	_phase_movement(inputs, events)

	var results: Array[Dictionary] = [_check_hit(0, 1), _check_hit(1, 0)]
	for i: int in 2:
		if not results[i].is_empty():
			_apply_hit(i, 1 - i, results[i], events)
	_check_finish_simultaneous(events)

	for i: int in 2:
		_phase_timers(i, events)
	_phase_round_clock(events)
	return events


# --------------------------------------------------------------------------- A. controls

func _phase_controls(i: int, buttons: int, events: Array[Dictionary]) -> void:
	var f: FighterState = fighter(i)
	var pressed: int = buttons & ~f.prev_buttons
	f.prev_buttons = buttons

	if f.kd_timer > 0 or f.is_ko == 1:
		f.blocking = 0
		return

	var requested: int = FightInput.strike_from(pressed, buttons)
	if requested != MoveDB.NONE:
		f.buffered_move = requested
		f.buffer_frames = Cfg.INPUT_BUFFER_FRAMES
	var evade_req: int = FightInput.evade_from(pressed)

	if f.hitstun > 0:
		f.blocking = 0
		return
	if f.blockstun > 0:
		return # guard stays up while absorbing a blocked shot

	# Combo cancel: a connected move may cancel its recovery into a listed follow-up.
	if f.move_id != MoveDB.NONE:
		var past_active: bool = not MoveDB.is_committed(f.move_id, f.move_frame)
		if (past_active and f.move_connected == 1 and f.buffer_frames > 0
				and MoveDB.can_cancel(f.move_id, f.buffered_move)):
			_start_move(i, f.buffered_move, events, true)
		return

	if f.evade_type != 0:
		return

	f.blocking = 1 if (buttons & FightInput.BLOCK) != 0 and f.guard_broken == 0 else 0

	if evade_req != FightInput.EVADE_NONE:
		f.blocking = 0
		f.evade_type = evade_req
		f.evade_frame = 0
		_spend_stamina(f, Cfg.EVADE_COST)
		f.buffered_move = MoveDB.NONE
		f.buffer_frames = 0
		events.append({"type": "evade_start", "fighter": i, "evade": evade_req})
		return

	if f.buffer_frames > 0 and f.buffered_move != MoveDB.NONE:
		_start_move(i, f.buffered_move, events, false)


func _start_move(i: int, move_id: int, events: Array[Dictionary], is_cancel: bool) -> void:
	var f: FighterState = fighter(i)
	var m: Dictionary = MoveDB.get_move(move_id)
	var was_gassed: bool = f.is_gassed()
	f.move_id = move_id
	f.move_frame = 0
	f.move_ticks = 0
	f.move_hit_done = 0
	f.move_connected = 0
	f.move_slow = 1 if was_gassed else 0
	f.move_momentum = f.vel_fwd
	f.blocking = 0
	_spend_stamina(f, int(m["stamina_cost"]))
	if f.is_gassed() and not was_gassed:
		events.append({"type": "gassed", "fighter": i})
	f.buffered_move = MoveDB.NONE
	f.buffer_frames = 0
	events.append({"type": "strike_start", "fighter": i, "move": move_id, "cancel": is_cancel,
		"slow": was_gassed})


## Impact freeze: nothing moves or ticks, but new presses are buffered so they come out
## the moment the freeze ends (that's what makes hitstop feel responsive, not laggy).
func _phase_hitstop(inputs: Array[int]) -> void:
	state.hitstop -= 1
	for i: int in 2:
		var f: FighterState = fighter(i)
		var pressed: int = inputs[i] & ~f.prev_buttons
		f.prev_buttons = inputs[i]
		var requested: int = FightInput.strike_from(pressed, inputs[i])
		if requested != MoveDB.NONE and f.kd_timer == 0 and f.is_ko == 0:
			f.buffered_move = requested
			f.buffer_frames = Cfg.INPUT_BUFFER_FRAMES


func _add_hitstop(frames: int) -> void:
	state.hitstop = maxi(state.hitstop, frames)


## Spending stamina pauses its recovery; emptying the tank pauses it for a full second.
func _spend_stamina(f: FighterState, cost: int) -> void:
	f.stamina = maxi(0, f.stamina - cost)
	if f.stamina == 0:
		f.stamina_delay = Cfg.STAMINA_DELAY_EXHAUSTED
		f.exhausted = Cfg.EXHAUSTED_FRAMES
	else:
		f.stamina_delay = maxi(f.stamina_delay, Cfg.STAMINA_DELAY_AFTER_ACTION)


# --------------------------------------------------------------------------- B. movement

func _phase_movement(inputs: Array[int], events: Array[Dictionary]) -> void:
	var sx: Array[int] = [fighter(0).pos_x, fighter(1).pos_x]
	var sy: Array[int] = [fighter(0).pos_y, fighter(1).pos_y]
	var nx: Array[int] = [sx[0], sx[1]]
	var ny: Array[int] = [sy[0], sy[1]]

	for i: int in 2:
		var f: FighterState = fighter(i)
		var o: int = 1 - i
		var dx: int = sx[o] - sx[i]
		var dy: int = sy[o] - sy[i]
		var dist: int = CombatMath.isqrt(dx * dx + dy * dy)
		var ux: int = Cfg.UNIT
		var uy: int = 0
		if dist > 0:
			ux = dx * Cfg.UNIT / dist
			uy = dy * Cfg.UNIT / dist
		# right-hand perpendicular (screen-right when looking at the opponent)
		var rx: int = -uy
		var ry: int = ux

		# Target speed from the stick; momentum eases toward it.
		var want_f: int = 0
		var want_s: int = 0
		var brake: int = Cfg.BRAKE
		if f.is_free():
			var b: int = inputs[i]
			if b & FightInput.MOVE_FWD:
				want_f = Cfg.WALK_FWD_MM
			elif b & FightInput.MOVE_BACK:
				want_f = -Cfg.WALK_BACK_MM
			if b & FightInput.MOVE_RIGHT:
				want_s = Cfg.WALK_SIDE_MM
			elif b & FightInput.MOVE_LEFT:
				want_s = -Cfg.WALK_SIDE_MM
			var speed_pm: int = CombatMath.limp_factor(f.hp_legs) * Cfg.WEIGHT_SPEED[f.weight_class] / 1000
			if f.blocking == 1:
				speed_pm = speed_pm * Cfg.BLOCK_MOVE_PERMILLE / 1000
			if f.is_gassed():
				speed_pm = speed_pm * Cfg.GASSED_MOVE_PERMILLE / 1000
			if want_f != 0 and want_s != 0:
				speed_pm = speed_pm * Cfg.DIAGONAL_PERMILLE / 1000
			want_f = want_f * speed_pm / 1000
			want_s = want_s * speed_pm / 1000
		elif f.move_id != MoveDB.NONE:
			brake = Cfg.STRIKE_BRAKE
		elif f.hitstun > 0 or f.blockstun > 0:
			brake = Cfg.HIT_BRAKE
		var accel: int = maxi(8, Cfg.ACCEL * CombatMath.limp_factor(f.hp_legs) / 1000)
		f.vel_fwd = _approach(f.vel_fwd, want_f * Cfg.VEL_SCALE, accel, brake)
		f.vel_side = _approach(f.vel_side, want_s * Cfg.VEL_SCALE, accel, brake)
		var fwd: int = CombatMath.div_round(f.vel_fwd, Cfg.VEL_SCALE)
		var side: int = CombatMath.div_round(f.vel_side, Cfg.VEL_SCALE)

		# Step-in during a strike's windup (hooks, knees).
		if f.move_id != MoveDB.NONE and f.hitstun == 0:
			var mv: Dictionary = MoveDB.get_move(f.move_id)
			var lunge: int = mv["lunge_mm"]
			var w: int = mv["windup"]
			if lunge > 0 and f.move_frame < w and dist > Cfg.MIN_SEPARATION_MM:
				var lunge_frames: int = w
				if f.move_slow == 1:
					lunge_frames = w * Cfg.GASSED_WINDUP_PERMILLE / 1000
				fwd += lunge / lunge_frames

		var mx: int = (fwd * ux + side * rx) / Cfg.UNIT
		var my: int = (fwd * uy + side * ry) / Cfg.UNIT
		var px: int = sx[i] + mx
		var py: int = sy[i] + my

		# Pure circling keeps the same distance to the opponent (no outward spiral).
		if f.vel_fwd == 0 and side != 0 and dist > 0 and f.move_id == MoveDB.NONE:
			var vx: int = px - sx[o]
			var vy: int = py - sy[o]
			var vd: int = CombatMath.isqrt_round(vx * vx + vy * vy)
			if vd > 0:
				var keep: int = CombatMath.isqrt_round(dx * dx + dy * dy)
				px = sx[o] + CombatMath.div_round(vx * keep, vd)
				py = sy[o] + CombatMath.div_round(vy * keep, vd)

		# Knockback slides out over a few frames.
		if f.push_x != 0 or f.push_y != 0:
			var stepx: int = f.push_x / 4
			var stepy: int = f.push_y / 4
			if stepx == 0:
				stepx = f.push_x
			if stepy == 0:
				stepy = f.push_y
			px += stepx
			py += stepy
			f.push_x -= stepx
			f.push_y -= stepy

		nx[i] = px
		ny[i] = py

	for i: int in 2:
		fighter(i).pos_x = nx[i]
		fighter(i).pos_y = ny[i]
	_resolve_spacing(events)


## Moves velocity v toward target: `accel` when speeding up in the same direction,
## `brake` when slowing down or reversing.
static func _approach(v: int, target: int, accel: int, brake: int) -> int:
	if v == target:
		return v
	var speeding_up: bool = (v == 0 or (v > 0) == (target > 0)) and absi(target) > absi(v)
	var rate: int = accel if speeding_up else brake
	if v < target:
		return mini(v + rate, target)
	return maxi(v - rate, target)


func _resolve_spacing(events: Array[Dictionary]) -> void:
	for _pass: int in 2:
		_separate()
		for i: int in 2:
			_clamp_to_ring(i, events)


func _separate() -> void:
	var a: FighterState = fighter(0)
	var b: FighterState = fighter(1)
	var dx: int = b.pos_x - a.pos_x
	var dy: int = b.pos_y - a.pos_y
	var d: int = CombatMath.isqrt(dx * dx + dy * dy)
	if d >= Cfg.MIN_SEPARATION_MM:
		return
	if d == 0:
		dx = 0
		dy = -1
		d = 1
	var overlap: int = Cfg.MIN_SEPARATION_MM - d
	var push_a: int = overlap / 2
	var push_b: int = overlap - push_a
	a.pos_x -= dx * push_a / d
	a.pos_y -= dy * push_a / d
	b.pos_x += dx * push_b / d
	b.pos_y += dy * push_b / d


func _clamp_to_ring(i: int, events: Array[Dictionary]) -> void:
	var f: FighterState = fighter(i)
	var limit: int = Cfg.RING_RADIUS_MM - Cfg.FIGHTER_RADIUS_MM
	var d2: int = f.pos_x * f.pos_x + f.pos_y * f.pos_y
	if d2 <= limit * limit:
		return
	var d: int = CombatMath.isqrt(d2)
	f.pos_x = f.pos_x * limit / d
	f.pos_y = f.pos_y * limit / d
	# Knocked into the fence: the remaining knockback bounces back off it.
	var nx: int = f.pos_x * 1000 / limit   # outward normal x1000
	var ny: int = f.pos_y * 1000 / limit
	var outward: int = (f.push_x * nx + f.push_y * ny) / 1000
	if outward > 20:
		var k: int = outward * (1000 + Cfg.CAGE_RESTITUTION) / 1000
		f.push_x -= k * nx / 1000
		f.push_y -= k * ny / 1000
		f.stun = mini(1000, f.stun + Cfg.CAGE_STUN)
		events.append({"type": "cage", "fighter": i, "power": outward})


# --------------------------------------------------------------------------- C. hits

## Decides what attacker a's strike does to defender d this frame, without changing anything.
func _check_hit(a_idx: int, d_idx: int) -> Dictionary:
	var a: FighterState = fighter(a_idx)
	var d: FighterState = fighter(d_idx)
	if a.move_id == MoveDB.NONE or a.move_hit_done == 1:
		return {}
	if not MoveDB.is_active(a.move_id, a.move_frame):
		return {}
	if d.kd_timer > 0 or d.is_ko == 1:
		return {}
	var m: Dictionary = MoveDB.get_move(a.move_id)
	var reach: int = m["range_mm"]
	if CombatMath.dist_sq(a.pos_x, a.pos_y, d.pos_x, d.pos_y) > reach * reach:
		return {} # out of range this frame; may still land on a later active frame

	var zone: int = m["zone"]
	var punish: bool = false
	if d.is_evading_now():
		if MoveDB.punishes(a.move_id, d.evade_type):
			# Rock-paper-scissors: they moved their head straight into this shot.
			punish = true
			zone = MoveDB.ZONE_HEAD
		elif zone == MoveDB.ZONE_HEAD:
			return {"kind": "evaded", "move": a.move_id}

	# The guard covers head, body and legs. Get around it with head movement, guard breaks,
	# counters and catching opponents mid-strike.
	var blocked: bool = d.blocking == 1 and d.guard_broken == 0
	var caught: bool = d.move_id != MoveDB.NONE and MoveDB.is_committed(d.move_id, d.move_frame)
	var mult: int = 1000
	if punish:
		blocked = false
		mult = Cfg.MULT_PUNISH
	elif not blocked:
		mult = CombatMath.counter_multiplier(caught, a.counter_window > 0)
	var dmg: int = int(m["damage"]) * mult / 1000
	# Momentum: walking into the shot (either fighter) adds power, moving away takes it off.
	var closing: int = (a.move_momentum + d.vel_fwd) / Cfg.VEL_SCALE
	var momentum_pm: int = clampi(closing * Cfg.MOMENTUM_DAMAGE_PER_MM,
		Cfg.MOMENTUM_BONUS_MIN, Cfg.MOMENTUM_BONUS_MAX)
	if not blocked:
		dmg = dmg * (1000 + momentum_pm) / 1000
	if a.guard_broken > 0:
		dmg = dmg * Cfg.GUARD_BROKEN_POWER_PERMILLE / 1000 # arms are gone
	else:
		dmg = dmg * CombatMath.arm_fatigue_factor(a.guard) / 1000
	dmg = dmg * Cfg.WEIGHT_POWER[a.weight_class] / 1000
	if a.move_slow == 1:
		dmg = dmg * Cfg.GASSED_DAMAGE_PERMILLE / 1000
	else:
		dmg = dmg * CombatMath.stamina_factor(a.stamina, a.max_stamina) / 1000
	return {"kind": "blocked" if blocked else "hit", "damage": dmg, "mult": mult, "zone": zone,
		"move": a.move_id, "punish": punish, "evade": d.evade_type if punish else 0,
		"momentum": momentum_pm if not blocked else 0}


func _apply_hit(a_idx: int, d_idx: int, r: Dictionary, events: Array[Dictionary]) -> void:
	var a: FighterState = fighter(a_idx)
	var d: FighterState = fighter(d_idx)
	# Use the move recorded at check time: in a trade the attacker may already have been
	# interrupted by the other fighter's hit, but both strikes still land.
	var move_id: int = r["move"]
	var m: Dictionary = MoveDB.get_move(move_id)
	a.move_hit_done = 1
	var kind: String = r["kind"]

	if kind == "evaded":
		d.counter_window = Cfg.COUNTER_WINDOW_FRAMES
		events.append({"type": "evaded", "attacker": a_idx, "defender": d_idx, "move": move_id})
		return

	a.move_connected = 1
	var dmg: int = r["damage"]
	var zone: int = r["zone"]
	var mult: int = r["mult"]
	# Weight: heavier attackers move you further, heavier victims move less.
	var share: int = 2000 * a.weight() / (a.weight() + d.weight())  # 1000 when equal
	_push(a, d, int(m["push_mm"]) / (2 if kind == "blocked" else 1) * share / 1000)

	if kind == "blocked":
		var chip: int = dmg * Cfg.BLOCK_CHIP_PERMILLE / 1000
		_damage_zone(d, zone, chip)
		if chip > 0:
			d.regen_delay = maxi(d.regen_delay, Cfg.HP_REGEN_DELAY_FRAMES / 2) # chip heals sooner
		a.damage_dealt += chip
		d.guard -= int(m["guard_damage"])
		d.guard_delay = Cfg.GUARD_REGEN_DELAY_FRAMES
		d.blockstun = int(m["block_stun"])
		events.append({"type": "blocked", "attacker": a_idx, "defender": d_idx,
			"move": move_id, "damage": chip})
		_add_hitstop(Cfg.HITSTOP_BLOCK)
		if d.guard <= 0:
			d.guard = 0
			d.guard_broken = Cfg.GUARD_BREAK_FRAMES
			d.blocking = 0
			d.blockstun += Cfg.GUARD_BREAK_EXTRA_STUN
			events.append({"type": "guard_break", "fighter": d_idx})
		return

	# Clean hit: part of it is permanent (lowers the recovery cap), and it resets the heal delay.
	_damage_zone(d, zone, dmg)
	_lower_cap(d, zone, dmg * Cfg.PERMANENT_DAMAGE_PERMILLE / 1000)
	d.regen_delay = Cfg.HP_REGEN_DELAY_FRAMES
	a.damage_dealt += dmg
	a.counter_window = 0
	d.hitstun = int(m["hit_stun"])
	if bool(r.get("punish", false)):
		d.hitstun += Cfg.PUNISH_EXTRA_STUN
	# Hit with the guard down: the guard meter is untouched (it only drains on blocked shots).
	d.move_id = MoveDB.NONE # interrupted
	d.move_frame = 0
	d.evade_type = 0
	d.blocking = 0
	d.stamina = maxi(0, d.stamina - int(m["stamina_drain"]))
	d.max_stamina = maxi(Cfg.MIN_MAX_STAMINA, d.max_stamina - int(m["max_stamina_drain"]))
	d.stamina = mini(d.stamina, d.max_stamina)
	var stop: int = clampi(Cfg.HITSTOP_MIN + dmg / Cfg.HITSTOP_DAMAGE_PER_FRAME - 1,
		Cfg.HITSTOP_MIN, Cfg.HITSTOP_MAX)
	if mult > 1000:
		stop += Cfg.HITSTOP_COUNTER_EXTRA
	_add_hitstop(stop)
	events.append({"type": "hit", "attacker": a_idx, "defender": d_idx, "move": move_id,
		"damage": dmg, "zone": zone, "counter": mult > 1000, "mult": mult,
		"punish": bool(r.get("punish", false)), "evade": int(r.get("evade", 0)),
		"momentum": int(r.get("momentum", 0))})

	# Balance: flinch, stagger, or knocked off his feet (even with health left).
	var balance_drop: bool = _balance_check(a_idx, d_idx, dmg, events)

	# Knockdowns and finishes
	var out_of_health: bool = d.hp_head <= 0 or d.hp_body <= 0
	if out_of_health and zone == MoveDB.ZONE_HEAD and mult > 1000:
		_finish(d_idx, FightState.RESULT_KO, events)
		return
	var flash: bool = false
	if (not out_of_health and zone == MoveDB.ZONE_HEAD and mult > 1000
			and d.hp_head * 1000 < Cfg.MAX_HP_HEAD * Cfg.FLASH_KD_HEAD_PERMILLE):
		flash = state.roll_permille() < Cfg.FLASH_KD_CHANCE_PERMILLE
	if out_of_health or flash or balance_drop:
		_knockdown(d_idx, flash, events)


## Returns true if the hit knocks him off his feet.
func _balance_check(a_idx: int, d_idx: int, dmg: int, events: Array[Dictionary]) -> bool:
	var a: FighterState = fighter(a_idx)
	var d: FighterState = fighter(d_idx)
	var power: int = dmg * 1000 / Cfg.BALANCE_POWER_DAMAGE
	# Balance: weight, legs under him, and how rattled he already is.
	var legs: int = 700 + 300 * d.hp_legs / Cfg.MAX_HP_LEGS
	var bal: int = d.weight() * legs / 1000 * (1000 - Cfg.STUN_BALANCE_LOSS * d.stun / 1000) / 1000
	var eff: int = power * 1000 / maxi(1, bal)
	d.stun = mini(1000, d.stun + power * Cfg.STUN_PER_POWER / 1000)
	if eff >= Cfg.BALANCE_FALL:
		events.append({"type": "stagger", "fighter": d_idx, "eff": eff, "save": true, "fall": true})
		return true
	if eff >= Cfg.BALANCE_FLINCH:
		# Stagger: extra stun and pushed further, scaled by how far over the flinch line it was.
		var over: int = (eff - Cfg.BALANCE_FLINCH) * 1000 / (Cfg.BALANCE_FALL - Cfg.BALANCE_FLINCH)
		d.hitstun += Cfg.STAGGER_MAX_EXTRA_STUN * over / 1000
		_push(a, d, eff * Cfg.STAGGER_PUSH_PER_EFF / 1000)
		events.append({"type": "stagger", "fighter": d_idx, "eff": eff,
			"save": eff >= Cfg.BALANCE_SAVE, "fall": false})
	return false


func _damage_zone(f: FighterState, zone: int, amount: int) -> void:
	match zone:
		MoveDB.ZONE_HEAD:
			f.hp_head = maxi(0, f.hp_head - amount)
		MoveDB.ZONE_BODY:
			f.hp_body = maxi(0, f.hp_body - amount)
		_:
			f.hp_legs = maxi(0, f.hp_legs - amount)


func _lower_cap(f: FighterState, zone: int, amount: int) -> void:
	match zone:
		MoveDB.ZONE_HEAD:
			f.cap_head = maxi(f.hp_head, f.cap_head - amount)
		MoveDB.ZONE_BODY:
			f.cap_body = maxi(f.hp_body, f.cap_body - amount)
		_:
			f.cap_legs = maxi(f.hp_legs, f.cap_legs - amount)


func _push(a: FighterState, d: FighterState, amount: int) -> void:
	if amount <= 0:
		return
	var dx: int = d.pos_x - a.pos_x
	var dy: int = d.pos_y - a.pos_y
	var dist: int = CombatMath.isqrt(dx * dx + dy * dy)
	if dist == 0:
		return
	d.push_x += dx * amount / dist
	d.push_y += dy * amount / dist


func _knockdown(d_idx: int, flash: bool, events: Array[Dictionary]) -> void:
	var d: FighterState = fighter(d_idx)
	d.knockdowns += 1
	d.round_knockdowns += 1
	d.vel_fwd = 0
	d.vel_side = 0
	d.hitstun = 0
	d.move_id = MoveDB.NONE
	d.evade_type = 0
	d.blocking = 0
	_add_hitstop(Cfg.HITSTOP_KNOCKDOWN)
	events.append({"type": "knockdown", "fighter": d_idx, "flash": flash,
		"count": d.round_knockdowns, "total": d.knockdowns})
	if d.round_knockdowns >= Cfg.TKO_KNOCKDOWNS_PER_ROUND:
		_finish(d_idx, FightState.RESULT_TKO, events)
		return
	d.kd_timer = Cfg.KNOCKDOWN_FRAMES


func _finish(loser: int, result: int, events: Array[Dictionary]) -> void:
	_add_hitstop(Cfg.HITSTOP_KNOCKDOWN)
	var d: FighterState = fighter(loser)
	d.is_ko = 1
	d.move_id = MoveDB.NONE
	d.blocking = 0
	# Winner is decided after both hits are applied (see _check_finish_simultaneous).
	state.result = result
	events.append({"type": "ko" if result == FightState.RESULT_KO else "tko", "fighter": loser})


func _check_finish_simultaneous(events: Array[Dictionary]) -> void:
	var down0: bool = fighter(0).is_ko == 1
	var down1: bool = fighter(1).is_ko == 1
	if not down0 and not down1:
		return
	if down0 and down1:
		state.winner = 2
	elif down0:
		state.winner = 1
	else:
		state.winner = 0
	events.append({"type": "fight_end", "winner": state.winner, "result": state.result})


# --------------------------------------------------------------------------- D. timers

func _phase_timers(i: int, events: Array[Dictionary]) -> void:
	var f: FighterState = fighter(i)

	if f.move_id != MoveDB.NONE:
		var m: Dictionary = MoveDB.get_move(f.move_id)
		f.move_ticks += 1
		var w: int = m["windup"]
		if f.move_slow == 1 and f.move_frame < w:
			# Gassed: the wind-up stretches to 1.5x; active and recovery frames are unchanged.
			f.move_frame = mini(w, f.move_ticks * 1000 / Cfg.GASSED_WINDUP_PERMILLE)
		else:
			f.move_frame += 1
		if f.move_hit_done == 0 and not MoveDB.is_committed(f.move_id, f.move_frame):
			f.move_hit_done = 1
			if bool(m["kick"]):
				f.max_stamina = maxi(Cfg.MIN_MAX_STAMINA,
					f.max_stamina - Cfg.WHIFF_KICK_MAX_STAMINA_DRAIN)
				f.stamina = mini(f.stamina, f.max_stamina)
			events.append({"type": "whiff", "fighter": i, "move": f.move_id})
		if f.move_frame >= MoveDB.total_frames(f.move_id):
			f.move_id = MoveDB.NONE
			f.move_frame = 0

	if f.evade_type != 0:
		f.evade_frame += 1
		if f.evade_frame >= Cfg.EVADE_TOTAL_FRAMES:
			f.evade_type = 0
			f.evade_frame = 0

	if f.stun > 0:
		f.stun = maxi(0, f.stun - Cfg.STUN_DRAIN)
	if f.hitstun > 0:
		f.hitstun -= 1
	if f.blockstun > 0:
		f.blockstun -= 1
	if f.counter_window > 0:
		f.counter_window -= 1
	if f.buffer_frames > 0:
		f.buffer_frames -= 1
		if f.buffer_frames == 0:
			f.buffered_move = MoveDB.NONE
	if f.guard_broken > 0:
		f.guard_broken -= 1
		if f.guard_broken == 0:
			f.guard = 0 # rebuilds gradually from empty
	elif f.guard_delay > 0:
		f.guard_delay -= 1
	elif f.blocking == 0 and f.guard < Cfg.MAX_GUARD:
		f.guard = mini(Cfg.MAX_GUARD, f.guard + Cfg.GUARD_REGEN)

	var acting: bool = f.move_id != MoveDB.NONE or f.evade_type != 0
	if f.exhausted > 0 and not acting:
		f.exhausted -= 1
	if f.stamina_delay > 0:
		if not acting:
			f.stamina_delay -= 1 # the pause starts once the strike/slip is over
	elif not acting and f.is_ko == 0:
		var regen: int = Cfg.STAMINA_REGEN_BLOCKING if f.blocking == 1 else Cfg.STAMINA_REGEN
		regen = maxi(1, regen * CombatMath.body_regen_factor(f.hp_body) / 1000)
		f.stamina = mini(f.max_stamina, f.stamina + regen)

	# Health recovery once the fighter has gone a while without taking a clean hit.
	if f.regen_delay > 0:
		f.regen_delay -= 1
	elif f.kd_timer == 0 and f.is_ko == 0 and state.frame % Cfg.HP_REGEN_EVERY_FRAMES == 0:
		f.hp_head = mini(f.cap_head, f.hp_head + 1)
		f.hp_body = mini(f.cap_body, f.hp_body + 1)
		f.hp_legs = mini(f.cap_legs, f.hp_legs + 1)

	if f.kd_timer > 0:
		f.kd_timer -= 1
		if f.kd_timer == 0:
			_recover_from_knockdown(i, events)


func _recover_from_knockdown(i: int, events: Array[Dictionary]) -> void:
	var f: FighterState = fighter(i)
	f.kd_timer = 0
	var floor_head: int = Cfg.MAX_HP_HEAD * Cfg.KNOCKDOWN_RECOVER_HP_PERMILLE / 1000
	var floor_body: int = Cfg.MAX_HP_BODY * Cfg.KNOCKDOWN_RECOVER_HP_PERMILLE / 1000
	f.hp_head = maxi(f.hp_head, floor_head)
	f.hp_body = maxi(f.hp_body, floor_body)
	f.cap_head = maxi(f.cap_head, f.hp_head)
	f.cap_body = maxi(f.cap_body, f.hp_body)
	f.guard = Cfg.MAX_GUARD
	f.guard_broken = 0
	f.stun = 0
	f.regen_delay = Cfg.HP_REGEN_DELAY_FRAMES
	events.append({"type": "kd_recover", "fighter": i})


func _phase_round_clock(events: Array[Dictionary]) -> void:
	if state.winner != -1:
		return
	state.round_frames_left -= 1
	if state.round_frames_left > 0:
		return
	if state.round < Cfg.ROUNDS:
		_end_round(events)
		return
	# Final bell. Phase 1 placeholder decision: most damage landed wins (10-point-must comes later).
	var d0: int = fighter(0).damage_dealt
	var d1: int = fighter(1).damage_dealt
	state.winner = 0 if d0 > d1 else (1 if d1 > d0 else 2)
	state.result = FightState.RESULT_DECISION
	events.append({"type": "round_end", "round": state.round})
	events.append({"type": "fight_end", "winner": state.winner, "result": state.result})


## Bell: fighters stop, anyone down is saved by the bell, and they go to their corners.
func _end_round(events: Array[Dictionary]) -> void:
	events.append({"type": "round_end", "round": state.round})
	for i: int in 2:
		var f: FighterState = fighter(i)
		if f.kd_timer > 0:
			_recover_from_knockdown(i, events)
		f.move_id = MoveDB.NONE
		f.move_frame = 0
		f.move_hit_done = 0
		f.move_connected = 0
		f.hitstun = 0
		f.blockstun = 0
		f.evade_type = 0
		f.evade_frame = 0
		f.counter_window = 0
		f.buffered_move = MoveDB.NONE
		f.buffer_frames = 0
		f.push_x = 0
		f.push_y = 0
		f.blocking = 0
		f.guard = Cfg.MAX_GUARD
		f.guard_broken = 0
		f.guard_delay = 0
		f.regen_delay = 0
		f.stun = 0
		f.stamina_delay = 0
		f.exhausted = 0
		f.stamina += (f.max_stamina - f.stamina) * Cfg.BREAK_STAMINA_RECOVER_PERMILLE / 1000
	state.break_frames_left = Cfg.ROUND_BREAK_FRAMES
	state.hitstop = 0


## Between rounds: no fighting; health keeps recovering; inputs are only tracked so a
## button held through the bell doesn't fire a strike at the start of the next round.
func _phase_break(inputs: Array[int], events: Array[Dictionary]) -> void:
	for i: int in 2:
		var f: FighterState = fighter(i)
		f.prev_buttons = inputs[i]
		if state.frame % Cfg.HP_REGEN_EVERY_FRAMES == 0:
			f.hp_head = mini(f.cap_head, f.hp_head + 1)
			f.hp_body = mini(f.cap_body, f.hp_body + 1)
			f.hp_legs = mini(f.cap_legs, f.hp_legs + 1)
	state.break_frames_left -= 1
	if state.break_frames_left > 0:
		return
	state.round += 1
	state.round_frames_left = Cfg.ROUND_FRAMES
	state.place_fighters()
	for i: int in 2:
		fighter(i).round_knockdowns = 0
	events.append({"type": "round_start", "round": state.round})
