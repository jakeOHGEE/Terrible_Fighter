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
const Cage := preload("res://sim/Cage.gd")
const Scoring := preload("res://sim/Scoring.gd")
const Reaction := preload("res://sim/Reaction.gd")
const Cuts := preload("res://sim/Cuts.gd")
const HeadMove := preload("res://sim/HeadMove.gd")
const GuardCover := preload("res://sim/GuardCover.gd")
const FaceBlood := preload("res://sim/FaceBlood.gd")
const Balance := preload("res://sim/Balance.gd")
const SimRng := preload("res://sim/SimRng.gd")

var state: FightState = FightState.new()


func _init(seed_value: int = 12345) -> void:
	state.setup(seed_value)


func fighter(i: int) -> FighterState:
	return state.fighters[i]


## Advance the fight by exactly one frame.
func step(p1_input: int, p2_input: int) -> Array[Dictionary]:
	var events: Array[Dictionary] = []
	if state.winner != -1:
		_phase_after_fight([p1_input, p2_input], events) # the result is final; what was under way just plays out
		return events
	state.frame += 1

	var inputs: Array[int] = [p1_input, p2_input]
	if state.break_frames_left > 0:
		_phase_break(inputs, events)
		return events
	if state.kd_reset > 0 and state.hitstop == 0 and fighter(0).kd_timer == 0 and fighter(1).kd_timer == 0:
		_phase_corner_reset(inputs, events)
		return events
	if state.hitstop > 0:
		_phase_hitstop(inputs)
		return events

	for i: int in 2:
		_phase_controls(i, inputs[i], events)

	_phase_movement(inputs, events)
	_phase_heads(inputs)

	var results: Array[Dictionary] = [_check_hit(0, 1), _check_hit(1, 0)]
	for i: int in 2:
		if not results[i].is_empty():
			_apply_hit(i, 1 - i, results[i], events)
	_check_finish_simultaneous(events)
	if state.kd_reset > 0 and state.winner == -1:
		for i: int in 2:
			if _may_follow(i):
				_follow_punches(i, true, events)

	for i: int in 2:
		_phase_timers(i, events)
		HeadMove.watch(fighter(i))
	_phase_round_clock(events)
	return events


# --------------------------------------------------------------------------- A. controls

func _phase_controls(i: int, buttons: int, events: Array[Dictionary]) -> void:
	var f: FighterState = fighter(i)
	var pressed: int = buttons & ~f.prev_buttons
	f.prev_buttons = buttons

	if Reaction.is_down(f): # kneeling, down or out: no controls at all
		f.blocking = 0
		return
	if state.kd_reset > 0:
		# The count is on: the standing fighter can't attack (or queue anything) either, once the other one is down.
		f.blocking = 0
		if _may_follow(i):
			_press_punches(f, pressed, buttons)
		else:
			f.buffered_move = MoveDB.NONE
			f.buffered_move2 = MoveDB.NONE
			f.buffer_frames = 0
		return
	if f.caught_leg > 0:
		# Hopping on one leg with the other one held: he can't strike or slip, only cover up.
		if f.blockstun == 0:
			_guard_on_one_leg(f, buttons)
		return

	var requested: int = FightInput.strike_from(pressed, buttons)
	if requested != MoveDB.NONE:
		_queue_strike(f, requested)
	_queue_quick_slip(f, pressed)

	if f.hitstun > 0:
		f.blocking = 0
		return
	if f.blockstun > 0:
		return # guard stays up while absorbing a blocked shot

	# The guard button calls off the queued strikes; early in a wind-up it pulls the strike
	# itself back (a feint: he shows it first, see _phase_timers), which keeps its full stamina cost
	# and takes a moment to recover.
	# (Not when the guard is part of the press: a knee, a push-off.)
	if (pressed & FightInput.BLOCK) != 0 and not FightInput.is_guard_strike(pressed, buttons) and (f.move_id != MoveDB.NONE or f.buffered_move != MoveDB.NONE):
		f.buffered_move = MoveDB.NONE
		f.buffered_move2 = MoveDB.NONE
		f.buffer_frames = 0
		if f.move_id != MoveDB.NONE and f.move_hit_done == 0 and f.caught_leg == 0:
			var mw: int = int(MoveDB.get_move(f.move_id)["windup"])
			if f.move_frame * 1000 < mw * Cfg.FEINT_WINDOW_PERMILLE:
				f.move_feint = 1
				return
	if f.feint_lock > 0 and f.since_feint < Cfg.FEINT_GUARD_FRAMES:
		f.blocking = 0 # hands still coming back
		return

	# Combinations: a strike queued during another one cuts into its recovery once the
	# cancel point for that pair is reached (earlier for natural pairs and for shots that
	# connected; awkward pairs never cut in and just wait for the first strike to finish).
	if f.move_id != MoveDB.NONE:
		if _can_quick_slip(f) and MoveDB.is_punch(f.move_id) and not MoveDB.is_committed(f.move_id, f.move_frame):
			_start_quick_slip(i, requested != MoveDB.NONE, events) # slips while the hand comes back
			return
		if f.buffer_frames > 0 and f.buffered_move != MoveDB.NONE and not MoveDB.is_push(f.move_id):
			var fl: int = MoveDB.flow(f.move_id, f.buffered_move)
			var after: int = _or_never((Cfg.CHAIN_CANCEL_ON_CONNECT if f.move_connected == 1 else Cfg.CHAIN_CANCEL_ON_WHIFF)[fl])
			if _punch_into_kick(f.move_id, f.buffered_move) and fl != MoveDB.FLOW_AWKWARD:
				# Punches roll straight into kicks: the hips are already turning.
				after = _or_never((Cfg.PUNCH_KICK_CANCEL_ON_CONNECT if f.move_connected == 1
					else Cfg.PUNCH_KICK_CANCEL_ON_WHIFF)[fl])
			elif _punch_into_punch(f.move_id, f.buffered_move):
				# (landed_last: it went in. Connected without that: a guard stopped it.)
				after = punch_chain_after(f, fl)
			if after != NEVER:
				if MoveDB.is_kick(f.move_id):
					after += Cfg.CHAIN_KICK_EXTRA_FRAMES
				var m0: Dictionary = MoveDB.get_move(f.move_id)
				var into_recovery: int = f.move_frame - int(m0["windup"]) - int(m0["active"])
				if into_recovery >= after:
					_start_move(i, f.buffered_move, events, true, into_recovery - after)
		if f.caught_age > 0 and f.move_id != MoveDB.NONE:
			_guard_on_one_leg(f, buttons) # let go of: the guard stays up while the leg comes down
		return

	if _can_quick_slip(f):
		_start_quick_slip(i, requested != MoveDB.NONE, events)
		return
	if f.evade_type != 0:
		# He can punch straight out of a quick slip; kicks and knees wait for his feet.
		f.blocking = 0
		if f.buffer_frames > 0 and f.buffered_move != MoveDB.NONE and f.evade_frame >= Cfg.QUICK_PUNCH_FRAME \
				and MoveDB.is_punch(f.buffered_move) and f.feint_lock == 0 and not Balance.holds_back(f, f.buffered_move):
			_start_move(i, f.buffered_move, events, false)
		return

	# High guard covers the head; add the body modifier for the low guard (body and legs).
	f.blocking = 0
	if (buttons & FightInput.BLOCK) != 0 and f.guard_broken == 0 and f.guard_lag == 0: # (still hurt: hands on their way up)
		f.blocking = 2 if (buttons & FightInput.MOD_BODY) != 0 else 1
		# A fresh tap of the guard (not one that's been held): times checks and catches.
		if (pressed & FightInput.BLOCK) != 0 \
				or ((pressed & FightInput.MOD_BODY) != 0 and f.blocking == 2):
			f.guard_age = 0

	if f.buffer_frames > 0 and f.buffered_move != MoveDB.NONE and f.feint_lock == 0 and f.stumble == 0 \
			and not Balance.holds_back(f, f.buffered_move):
		_start_move(i, f.buffered_move, events, false)


## The guard of a man whose kick was caught. His hands drop as the leg is grabbed (CATCH_DROP_FRAMES), then
## he guards as always - except that he has no free leg to check a leg kick with.
func _guard_on_one_leg(f: FighterState, buttons: int) -> void:
	f.blocking = 0
	if (buttons & FightInput.BLOCK) != 0 and f.guard_broken == 0 and f.caught_age > Cfg.CATCH_DROP_FRAMES:
		f.blocking = 2 if (buttons & FightInput.MOD_BODY) != 0 else 1
	f.guard_age = 999


## A flick of the stick / slip key. One pressed a moment too early waits QUICK_BUFFER_FRAMES.
func _queue_quick_slip(f: FighterState, pressed: int) -> void:
	var ev: int = FightInput.evade_from(pressed)
	if ev != MoveDB.EVADE_NONE:
		f.evade_buf = ev
		f.evade_buf_frames = Cfg.QUICK_BUFFER_FRAMES
	elif f.evade_buf_frames > 0:
		f.evade_buf_frames -= 1
		if f.evade_buf_frames == 0:
			f.evade_buf = MoveDB.EVADE_NONE


## One is waiting and he may start it: straight away, or out of another one the other way.
func _can_quick_slip(f: FighterState) -> bool:
	if f.evade_buf == MoveDB.EVADE_NONE or f.stumble > 0 or Balance.holds_back(f, MoveDB.JAB):
		return false
	return f.evade_type == 0 or (f.evade_type != f.evade_buf and f.evade_frame >= Cfg.QUICK_CHAIN_FRAME)


func _start_quick_slip(i: int, keep_queue: bool, events: Array[Dictionary]) -> void:
	var f: FighterState = fighter(i)
	var ev: int = f.evade_buf
	f.evade_buf = MoveDB.EVADE_NONE
	f.evade_buf_frames = 0
	f.blocking = 0
	f.evade_type = ev
	f.evade_frame = 0
	f.evade_age = 0
	_spend_stamina(f, Cfg.EVADE_COST * (1000 + f.slip_habit[ev - 1] * Cfg.HABIT_COST_PERMILLE / 1000) / 1000)
	if not keep_queue: # (a punch pressed together with the flick comes out of it)
		f.buffered_move = MoveDB.NONE
		f.buffered_move2 = MoveDB.NONE
		f.buffer_frames = 0
	f.last_move = MoveDB.NONE # head movement resets the combination
	events.append({"type": "evade_start", "fighter": i, "evade": ev})


## Pulls the strike back during its wind-up.
func _feint(i: int, events: Array[Dictionary]) -> void:
	var f: FighterState = fighter(i)
	var move_id: int = f.move_id
	var m: Dictionary = MoveDB.get_move(move_id)
	# No stamina back: the strike was paid for in full when it started (phase 4).
	f.since_feint = 0
	f.feint_lock = Cfg.FEINT_LOCK_KICK_FRAMES if bool(m["kick"]) else Cfg.FEINT_LOCK_HAND_FRAMES
	f.move_feint = 0
	f.move_id = MoveDB.NONE
	f.move_frame = 0
	f.move_ticks = 0
	f.move_hit_done = 0
	f.move_connected = 0
	f.blocking = 0
	f.last_move = MoveDB.NONE # a feint breaks the combination
	f.chain_len = 0
	if not MoveDB.is_push(move_id):
		state.add_stat(i, Scoring.THROWN, -1) # it was never thrown
		if Scoring.is_significant_move(move_id):
			state.add_stat(i, Scoring.SIG_THROWN, -1)
	events.append({"type": "feint", "fighter": i, "move": move_id})


## Power (per mille) a strike keeps at center distance `d`: straight punches get smothered and
## kicks crowded when the fighters are chest to chest; hooks, uppercuts and knees dig in harder.
static func _range_power(move_id: int, d: int) -> int:
	if MoveDB.is_inside_strike(move_id):
		var t: int = clampi((Cfg.INSIDE_START_MM - d) * 1000 / (Cfg.INSIDE_START_MM - Cfg.INSIDE_FULL_MM), 0, 1000)
		return 1000 + Cfg.INSIDE_BONUS_PERMILLE * t / 1000
	if MoveDB.is_kick(move_id):
		var tk: int = clampi((Cfg.KICK_CROWD_START_MM - d) * 1000 / (Cfg.KICK_CROWD_START_MM - Cfg.KICK_CROWD_FULL_MM), 0, 1000)
		return 1000 - (1000 - Cfg.SMOTHER_KICK_PERMILLE) * tk / 1000
	var tp: int = clampi((Cfg.INSIDE_START_MM - d) * 1000 / (Cfg.INSIDE_START_MM - Cfg.INSIDE_FULL_MM), 0, 1000)
	return 1000 - (1000 - Cfg.SMOTHER_PUNCH_PERMILLE) * tp / 1000


## How tired a fighter is: 0 at or above the fatigue line (30% of his tank), 1000 when empty.
static func _fatigue_pm(f: FighterState) -> int:
	return f.fatigue_pm()


static func _punch_into_kick(prev: int, next: int) -> bool:
	return prev != MoveDB.NONE and not MoveDB.is_kick(prev) and MoveDB.is_kick(next)


static func _punch_into_punch(prev: int, next: int) -> bool:
	return prev != MoveDB.NONE and MoveDB.is_punch(prev) and MoveDB.is_punch(next)


const NEVER: int = 9999 # this pair doesn't cut in: it waits for the first one to finish

static func _or_never(after: int) -> int:
	return NEVER if after < 0 else after


## Recovery frames of the punch `f` is throwing before the next one can cut in (below 0: before its active frames are over), or NEVER.
## (landed_last: it went in. Connected without that: a guard stopped it.) The rig asks this too (_roll_on).
## `out`: at a man who is already out. There is no impact freeze then, so the glove needs those frames to be on him at all.
static func punch_chain_after(f: FighterState, fl: int, out: bool = false) -> int:
	if f.move_connected == 0:
		return _or_never(Cfg.PUNCH_CHAIN_ON_WHIFF[fl])
	if f.landed_last == 0:
		return _or_never(Cfg.PUNCH_CHAIN_ON_BLOCK[fl])
	return _or_never(Cfg.PUNCH_CHAIN_ON_HIT[fl]) - (Cfg.PUNCH_CHAIN_LANDED_EARLY if fl == MoveDB.FLOW_NATURAL and not out else 0)


## Is there a punch queued behind the one he is throwing, one that runs on out of it?
static func _has_next_punch(f: FighterState) -> bool:
	return f.buffer_frames > 0 and f.buffered_move != MoveDB.NONE and _punch_into_punch(f.move_id, f.buffered_move) \
		and MoveDB.flow(f.move_id, f.buffered_move) != MoveDB.FLOW_AWKWARD


## Wind-up of a punch thrown behind another one, per mille of a fresh one. `beat`: frames since it could have gone.
static func _punch_chain_windup(move_id: int, fl: int, beat: int) -> int:
	var quick: int = Cfg.PUNCH_CHAIN_WINDUP_PERMILLE[fl]
	var pm: int = quick + (Cfg.PUNCH_CHAIN_SET_WINDUP_PERMILLE[fl] - quick) * beat / Cfg.PUNCH_CHAIN_SET_FRAMES
	var ticks: int = Cfg.PUNCH_CHAIN_MIN_TICKS_BENT if MoveDB.is_inside_strike(move_id) else Cfg.PUNCH_CHAIN_MIN_TICKS
	return maxi(pm, ticks * 1000 / int(MoveDB.get_move(move_id)["windup"]))


## How far a follow-up punch steps in: what the man in front of him has gone back (and is still sliding), no more than that.
## (`over`: he is in over his planted feet by that much behind the last one, and goes on from there.)
func _punch_chain_step(i: int, move_id: int, over: int = 0) -> int:
	var f: FighterState = fighter(i)
	var o: FighterState = fighter(1 - i)
	if f.vel_fwd < 0: # he is backing off
		return 0
	var away: int = CombatMath.isqrt(CombatMath.dist_sq(f.pos_x, f.pos_y, o.pos_x + o.push_x, o.pos_y + o.push_y))
	var there: int = int(MoveDB.get_move(move_id)["range_mm"]) + int(MoveDB.get_move(move_id)["lunge_mm"]) - Cfg.PUNCH_CHAIN_STEP_SPARE_MM
	return clampi(away - there, 0, Cfg.PUNCH_CHAIN_STEP_MM + over)


## `beat`: how many frames after it could have cut in this one was thrown (strikes that wait for the last one to end: all of it).
func _start_move(i: int, requested_id: int, events: Array[Dictionary], is_cancel: bool, beat: int = Cfg.PUNCH_CHAIN_SET_FRAMES) -> void:
	var f: FighterState = fighter(i)
	var move_id: int = requested_id
	var too_close: bool = false
	if move_id == MoveDB.HEAD_KICK or move_id == MoveDB.LEAD_HEAD_KICK:
		# No room for the leg to come round high: it comes out as a body kick.
		var o: FighterState = fighter(1 - i)
		if CombatMath.dist_sq(f.pos_x, f.pos_y, o.pos_x, o.pos_y) \
				< Cfg.HEAD_KICK_MIN_RANGE_MM * Cfg.HEAD_KICK_MIN_RANGE_MM:
			move_id = MoveDB.BODY_KICK if move_id == MoveDB.HEAD_KICK else MoveDB.LEAD_BODY_KICK
			too_close = true
	elif MoveDB.is_high_teep(move_id):
		# Nor for the knee to come up in front of him: it lands on the body, a plain teep.
		var ot: FighterState = fighter(1 - i)
		if CombatMath.dist_sq(f.pos_x, f.pos_y, ot.pos_x, ot.pos_y) \
				< Cfg.HIGH_TEEP_MIN_RANGE_MM * Cfg.HIGH_TEEP_MIN_RANGE_MM:
			move_id = MoveDB.TEEP if move_id == MoveDB.LEAD_HIGH_TEEP else MoveDB.REAR_TEEP
			too_close = true
	var m: Dictionary = MoveDB.get_move(move_id)
	var was_gassed: bool = f.is_gassed()
	# Combo flow: chained if it cuts into the last strike or starts right after it ends.
	var prev: int = f.move_id if is_cancel else f.last_move
	var chained: bool = prev != MoveDB.NONE and (is_cancel or f.since_move <= Cfg.CHAIN_GAP_FRAMES)
	f.move_flow = MoveDB.flow(prev, move_id) if chained else -1
	f.move_windup_pm = Cfg.CHAIN_WINDUP_PERMILLE[f.move_flow] if chained else 1000
	var over: int = HeadMove.press(f) if is_cancel else 0
	f.move_step = 0
	f.move_gone = 0
	var rush: int = 0
	if chained and _punch_into_punch(prev, move_id):
		beat = mini(beat, Cfg.PUNCH_CHAIN_SET_FRAMES)
		f.move_windup_pm = _punch_chain_windup(move_id, f.move_flow, beat)
		if f.move_flow != MoveDB.FLOW_AWKWARD:
			rush = (1000 - Cfg.PUNCH_CHAIN_RUSH_POWER_PERMILLE) * (Cfg.PUNCH_CHAIN_SET_FRAMES - beat) / Cfg.PUNCH_CHAIN_SET_FRAMES
			if f.move_connected == 1:
				f.move_step = _punch_chain_step(i, move_id, over)
	elif chained and _punch_into_kick(prev, move_id) and f.move_flow != MoveDB.FLOW_AWKWARD:
		f.move_windup_pm = Cfg.PUNCH_KICK_WINDUP_PERMILLE[f.move_flow]
		if f.landed_last == 1:
			f.move_windup_pm = f.move_windup_pm * Cfg.LANDED_PUNCH_KICK_WINDUP_PERMILLE / 1000
	f.landed_last = 0
	if was_gassed:
		f.move_windup_pm = f.move_windup_pm * Cfg.GASSED_WINDUP_PERMILLE / 1000
	else:
		# Tired (not yet empty): strikes come out a little slower the lower the tank.
		f.move_windup_pm = f.move_windup_pm * (1000 + _fatigue_pm(f) * Cfg.FATIGUE_WINDUP_PERMILLE / 1000) / 1000
	if chained:
		# Bad legs: hard to keep the weight under you through a combination.
		f.move_windup_pm = f.move_windup_pm * (1000 + f.leg_damage_pm() * Cfg.LEG_COMBO_WINDUP_PERMILLE / 1000) / 1000
		f.chain_len += 1
	else:
		f.chain_len = 1
		f.chain_hits = 0
	f.last_move = move_id
	f.since_move = 0
	if not MoveDB.is_push(move_id): # (a shove is no strike: it never counts for the judges)
		state.add_stat(i, Scoring.THROWN)
		if Scoring.is_significant_move(move_id):
			state.add_stat(i, Scoring.SIG_THROWN)
	f.move_id = move_id
	f.move_frame = 0
	f.move_ticks = 0
	f.move_hit_done = 0
	f.move_connected = 0
	f.move_missed = 0
	f.move_feint = 0
	f.move_way = GuardCover.STOPPED
	f.caught_age = 0
	# Thrown from wherever the head is (sim/HeadMove.gd): a slip loads one hand, a kick has to gather
	# his feet first, and the answer to a punch he timed his slip on comes sooner.
	f.move_power_pm = HeadMove.punch_power(move_id, f.head_x, f.head_y) * (1000 - rush) / 1000
	if not MoveDB.is_punch(move_id):
		f.move_windup_pm = f.move_windup_pm * (1000 + HeadMove.length(f.head_x, f.head_y) * Cfg.SLIP_KICK_WINDUP_PERMILLE / 1000) / 1000
	elif f.counter_window > 0 and f.counter_sharp == 1:
		f.move_windup_pm = f.move_windup_pm * Cfg.SHARP_WINDUP_PERMILLE / 1000
	elif f.off_guard > 0 and not chained:
		f.move_windup_pm = f.move_windup_pm * Cfg.GUARD_ANSWER_WINDUP_PERMILLE / 1000
	f.counter_sharp = 0
	f.off_guard = 0
	# Fighting back hurt: slower and weaker here, less accurate and shorter in HeadMove (outcome, reach_of).
	f.move_hurt = f.hurt_pm()
	f.move_windup_pm = f.move_windup_pm * (1000 + f.move_hurt * Cfg.HURT_WINDUP_PERMILLE / 1000) / 1000
	f.move_power_pm = f.move_power_pm * (1000 - f.move_hurt * Cfg.HURT_POWER_PERMILLE / 1000) / 1000
	f.move_slow = 1 if was_gassed else 0
	f.move_momentum = f.vel_fwd
	f.move_planted = 1 if f.still_frames >= Cfg.PLANTED_FRAMES + f.leg_damage_pm() * Cfg.LEG_PLANT_EXTRA_FRAMES / 1000 else 0
	# Momentum teep: a teep thrown while walking forward (feet not planted) steps through.
	f.move_surge = 1 if (MoveDB.is_teep(move_id) and f.move_planted == 0
		and f.vel_fwd >= Cfg.PRESSURE_VEL) else 0
	f.blocking = 0
	# Stamina is paid here, when the strike really starts (a queued press costs nothing until it
	# comes out) and never given back (feints, interruptions). Punches on the move cost more.
	f.move_moving_pm = 0
	if MoveDB.is_punch(move_id):
		f.move_moving_pm = _moving_pm(f)
	var cost: int = strike_cost(f, move_id, f.move_moving_pm, f.move_surge != 0)
	if MoveDB.is_leg_kick(move_id):
		f.leg_heat += Cfg.LEG_HEAT_PER_KICK
	_spend_stamina(f, cost)
	if f.is_gassed() and not was_gassed:
		events.append({"type": "gassed", "fighter": i})
	f.buffered_move = f.buffered_move2 # the next queued strike moves up
	f.buffer_age = 0
	f.buffer_frames = Cfg.INPUT_BUFFER_FRAMES if f.buffered_move2 != MoveDB.NONE else 0
	f.buffered_move2 = MoveDB.NONE
	events.append({"type": "strike_start", "fighter": i, "move": move_id, "cancel": is_cancel,
		"slow": was_gassed, "flow": f.move_flow, "chain": f.chain_len, "too_close": too_close})


## What `move_id` costs this fighter to throw right now. The CPU asks this too, so it judges what
## it can afford by the same rule it pays by.
static func strike_cost(f: FighterState, move_id: int, moving_pm: int, surge: bool) -> int:
	var cost: int = int(MoveDB.get_move(move_id)["stamina_cost"])
	cost += cost * Cfg.MOVING_PUNCH_COST_PERMILLE / 1000 * moving_pm / 1000
	if surge:
		cost += cost * Cfg.MOMENTUM_TEEP_COST_PERMILLE / 1000
	if MoveDB.is_leg_kick(move_id):
		# Leg-kick spam: each leg kick still "hot" from the last few seconds makes this one dearer.
		cost += cost * Cfg.LEG_HEAT_COST_PERMILLE / 1000 * f.leg_heat / 1000
	return cost


## Two-deep queue: while a strike is out and one is already waiting, a third press goes to
## the second slot instead of replacing it, so a fast jab-cross-hook keeps all three.
func _queue_strike(f: FighterState, requested: int) -> void:
	if f.move_id != MoveDB.NONE and f.buffered_move != MoveDB.NONE and f.buffer_frames > 0:
		f.buffered_move2 = requested
	else:
		f.buffered_move = requested
		f.buffer_frames = Cfg.INPUT_BUFFER_FRAMES
		f.buffer_age = 0


## Impact freeze: nothing moves or ticks, but new presses are buffered so they come out
## the moment the freeze ends (that's what makes hitstop feel responsive, not laggy).
func _phase_hitstop(inputs: Array[int]) -> void:
	state.hitstop -= 1
	for i: int in 2:
		var f: FighterState = fighter(i)
		var pressed: int = inputs[i] & ~f.prev_buttons
		f.prev_buttons = inputs[i]
		if f.caught_age > 0:
			f.caught_age += 1 # (0.3 s on the clock, freeze or not)
		var requested: int = FightInput.strike_from(pressed, inputs[i])
		if state.kd_reset > 0:
			if _may_follow(i):
				_press_punches(f, pressed, inputs[i])
		elif requested != MoveDB.NONE and f.kd_timer == 0 and f.is_ko == 0 and f.slip_timer == 0:
			_queue_strike(f, requested)
		if not Reaction.is_down(f) and state.kd_reset == 0:
			_queue_quick_slip(f, pressed)


func _add_hitstop(frames: int) -> void:
	state.hitstop = maxi(state.hitstop, frames)


## How fast he's moving, 0 (planted) .. 1000 (full walking speed): moving punches cost more and
## hit softer by this much.
func _moving_pm(f: FighterState) -> int:
	var spd: int = absi(f.vel_fwd) + absi(f.vel_side)
	return clampi((spd - Cfg.PLANT_SPEED) * 1000
		/ (Cfg.WALK_FWD_MM * Cfg.VEL_SCALE - Cfg.PLANT_SPEED), 0, 1000)


## A punch is out and nothing else holds him (stun, slip, knockdown...): he may keep walking.
func _can_punch_walk(f: FighterState) -> bool:
	return (f.move_id != MoveDB.NONE and MoveDB.is_punch(f.move_id) and f.hitstun == 0
		and f.blockstun == 0 and f.kd_timer == 0 and f.is_ko == 0
		and f.slip_timer == 0 and f.stumble == 0 and f.caught_leg == 0)


## A round kick out of a step forward: that step carries on into it.
func _finishes_his_step(f: FighterState) -> bool:
	return (MoveDB.is_kick(f.move_id) and not MoveDB.is_knee(f.move_id) and not MoveDB.is_high_teep(f.move_id) and f.move_surge == 0 and f.vel_fwd > 0
		and f.hitstun == 0 and f.move_frame < int(MoveDB.get_move(f.move_id)["windup"]))


## A momentum teep on its way: he walks on through it, stick or no stick, until it lands or is past him.
func _teep_glides(f: FighterState) -> bool:
	return (f.move_surge == 1 and f.move_id != MoveDB.NONE and f.move_hit_done == 0 and MoveDB.is_committed(f.move_id, f.move_frame)
		and f.hitstun == 0 and f.blockstun == 0 and f.kd_timer == 0 and f.is_ko == 0
		and f.slip_timer == 0 and f.stumble == 0 and f.caught_leg == 0 and f.off_bal == 0)


## Missing (whiffing, or getting slipped) costs extra stamina on top of the strike's cost.
func _charge_miss(f: FighterState, move_id: int) -> void:
	var extra: int = int(MoveDB.get_move(move_id)["stamina_cost"]) * Cfg.WHIFF_EXTRA_STAMINA / 1000
	_spend_stamina(f, extra)


## Spending stamina pauses its recovery; emptying the tank pauses it for a full second.
func _spend_stamina(f: FighterState, cost: int) -> void:
	var before: int = f.stamina
	f.stamina = maxi(0, f.stamina - cost)
	# Overwork: the part of this spend that happens below the line wears down max stamina.
	var line: int = f.max_stamina * Cfg.OVERWORK_LINE_PERMILLE / 1000
	# The part of the cost that falls below the line (all of it when already under it or empty).
	var below: int = clampi(cost - maxi(0, before - line), 0, cost)
	var loss: int = below * Cfg.OVERWORK_LOSS_PERMILLE / 1000
	if f.stamina == 0 and before > 0:
		loss += Cfg.OVERWORK_EMPTY_LOSS
	if loss > 0:
		f.max_stamina = maxi(Cfg.MIN_MAX_STAMINA, f.max_stamina - loss)
		f.stamina = mini(f.stamina, f.max_stamina)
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
		# Punching keeps the footwork going (punching rework): the stick still steers while a punch
		# is out, slower, and slower again backing away. A momentum teep walks on by itself; other kicks and the knee plant.
		var punch_walk: bool = _can_punch_walk(f)
		var glides: bool = _teep_glides(f)
		var he_is_down: bool = fighter(o).kd_timer > 0
		if f.is_free() or punch_walk or glides:
			var b: int = inputs[i]
			if glides:
				b = FightInput.MOVE_FWD if dist > Cfg.MIN_SEPARATION_MM else 0
			if he_is_down:
				# His feet are his own until it has sunk in, but he doesn't walk into a falling man.
				if fighter(o).fall_t <= Cfg.KD_SEEN_FRAMES:
					b = 0
					brake = Cfg.HIT_BRAKE
				elif dist < Cfg.AFTER_KO_NEAREST_MM:
					b &= ~FightInput.MOVE_FWD
			if b & FightInput.MOVE_FWD:
				want_f = Cfg.WALK_FWD_MM
			elif b & FightInput.MOVE_BACK:
				want_f = -Cfg.WALK_BACK_MM
			if b & FightInput.MOVE_RIGHT:
				want_s = Cfg.WALK_SIDE_MM
			elif b & FightInput.MOVE_LEFT:
				want_s = -Cfg.WALK_SIDE_MM
			var speed_pm: int = CombatMath.limp_factor(f.hp_legs) * Cfg.WEIGHT_SPEED[f.weight_class] / 1000
			if f.blocking != 0:
				speed_pm = speed_pm * Cfg.BLOCK_MOVE_PERMILLE / 1000
			# Heavy legs: footwork slows as the tank runs low, more again when gassed.
			speed_pm = speed_pm * (1000 - f.fatigue_pm() * Cfg.FATIGUE_MOVE_PERMILLE / 1000) / 1000
			speed_pm = speed_pm * (1000 - HeadMove.length(f.head_x, f.head_y) * Cfg.HEAD_WALK_LOSS_PERMILLE / 1000) / 1000
			speed_pm = speed_pm * (1000 - f.hurt_pm() * Cfg.HURT_MOVE_PERMILLE / 1000) / 1000
			speed_pm = speed_pm * (1000 - f.off_pm() * Cfg.OFF_STEER_LOSS / 1000) / 1000
			if f.is_gassed():
				speed_pm = speed_pm * Cfg.GASSED_MOVE_PERMILLE / 1000
			if want_f != 0 and want_s != 0:
				speed_pm = speed_pm * Cfg.DIAGONAL_PERMILLE / 1000
			if punch_walk or glides:
				speed_pm = speed_pm * Cfg.PUNCH_WALK_PERMILLE / 1000
				if want_f == 0 and want_s == 0:
					brake = Cfg.STRIKE_BRAKE # stick let go: the feet plant under the punch
			want_f = want_f * speed_pm / 1000
			want_s = want_s * speed_pm / 1000
			if punch_walk and want_f < 0:
				want_f = want_f * Cfg.PUNCH_RETREAT_PERMILLE / 1000 # no running away while punching
			if he_is_down and fighter(o).fall_t <= Cfg.KD_SEEN_FRAMES and not punch_walk and dist < Cfg.KD_ROOM_MM:
				want_f = -Cfg.KD_ROOM_WALK_MM # gives him room
		elif f.move_id != MoveDB.NONE:
			brake = Cfg.KICK_WALK_BRAKE if _finishes_his_step(f) else Cfg.STRIKE_BRAKE
		elif f.hitstun > 0 or f.blockstun > 0:
			brake = Cfg.HIT_BRAKE
		# Damaged legs give way now and then while moving: a short stumble.
		if f.is_free() and state.frame % 30 == i * 15 and (want_f != 0 or want_s != 0):
			var over: int = f.leg_damage_pm() - Cfg.STUMBLE_FROM_PERMILLE
			if over > 0:
				var spd: int = mini(1000, (absi(f.vel_fwd) + absi(f.vel_side)) * 1000 / (Cfg.WALK_FWD_MM * Cfg.VEL_SCALE))
				var chance: int = Cfg.STUMBLE_CHANCE_PERMILLE * over / (1000 - Cfg.STUMBLE_FROM_PERMILLE) * (300 + 700 * spd / 1000) / 1000
				if state.roll_permille() < chance:
					f.stumble = Cfg.STUMBLE_FRAMES
					_spend_stamina(f, Cfg.STUMBLE_STAMINA)
					want_f = 0
					want_s = 0
					events.append({"type": "stumble", "fighter": i})
		if f.stumble > 0:
			brake = Cfg.HIT_BRAKE
		var accel: int = maxi(8, Cfg.ACCEL * CombatMath.limp_factor(f.hp_legs) / 1000)
		f.vel_fwd = _approach(f.vel_fwd, want_f * Cfg.VEL_SCALE, accel, brake)
		f.vel_side = _approach(f.vel_side, want_s * Cfg.VEL_SCALE, accel, brake)
		if absi(f.vel_fwd) < Cfg.PLANT_SPEED and absi(f.vel_side) < Cfg.PLANT_SPEED and f.off_bal == 0:
			f.still_frames = mini(f.still_frames + 1, 1000)
		else:
			f.still_frames = 0
		var fwd: int = CombatMath.div_round(f.vel_fwd, Cfg.VEL_SCALE)
		var side: int = CombatMath.div_round(f.vel_side, Cfg.VEL_SCALE)

		# Step-in during a strike's windup (hooks, knees, a punch behind the one before it): only on feet that are walking
		# forward. Standing planted he stays where he is and his body goes in over them instead (HeadMove.press).
		if f.move_id != MoveDB.NONE and f.hitstun == 0 and f.move_frame < int(MoveDB.get_move(f.move_id)["windup"]) \
				and HeadMove.walks_in(f) and dist > Cfg.MIN_SEPARATION_MM and not he_is_down: # (after a man going down: _follow_punches)
			var step: int = HeadMove.step_in(f)[0]
			fwd += step
			f.move_gone += step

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
			var slide: int = CombatMath.isqrt(stepx * stepx + stepy * stepy)
			if slide > Cfg.PUSH_SLIDE_MAX_MM:
				stepx = stepx * Cfg.PUSH_SLIDE_MAX_MM / slide
				stepy = stepy * Cfg.PUSH_SLIDE_MAX_MM / slide
			px += stepx
			py += stepy
			f.push_x -= stepx
			f.push_y -= stepy

		if f.off_bal > 0: # his weight is still going, and he goes with it
			var gone: Array[int] = Balance.carry(f)
			px += gone[0]
			py += gone[1]

		nx[i] = px
		ny[i] = py

	# Neutral corner: while the other fighter is down, the standing one walks to the far side - once he has done what he was
	# doing and seen that he is down (until then he moved like anyone, above).
	for i: int in 2:
		var f: FighterState = fighter(i)
		var o: FighterState = fighter(1 - i)
		if o.kd_timer > 0 and f.kd_timer == 0 and f.is_ko == 0 and (f.walk_t > 0 or _has_taken_it_in(i)):
			f.pos_x = sx[i]
			f.pos_y = sy[i]
			_walk_to(i, _neutral_spot(o), Cfg.CORNER_WALK_MM, Cfg.KD_WALK_TURN_FRAMES)
			nx[i] = f.pos_x
			ny[i] = f.pos_y
			f.vel_fwd = 0
			f.vel_side = 0
			f.push_x = 0
			f.push_y = 0
		else:
			f.walk_t = 0

	for i: int in 2:
		fighter(i).pos_x = nx[i]
		fighter(i).pos_y = ny[i]
	for i: int in 2:
		_drag_by_the_leg(i)
	_resolve_spacing(events)
	_off_the_fence(events)


## A man whose kick is held hops after the one who walks off with his leg.
func _drag_by_the_leg(i: int) -> void:
	var f: FighterState = fighter(i)
	if f.caught_leg == 0 or absi(f.push_x) + absi(f.push_y) > Cfg.CATCH_DRAG_STEP_MM * 4: # (still being pulled in from the catch)
		return
	var o: FighterState = fighter(1 - i)
	var dx: int = o.pos_x - f.pos_x
	var dy: int = o.pos_y - f.pos_y
	var dist: int = CombatMath.isqrt(dx * dx + dy * dy)
	if dist > Cfg.CATCH_DRAG_MM:
		var by: int = mini(dist - Cfg.CATCH_DRAG_MM, Cfg.CATCH_DRAG_STEP_MM)
		f.pos_x += dx * by / dist
		f.pos_y += dy * by / dist


## May he still hit the other one, who is on his way down but not out?
func _may_follow(i: int) -> bool:
	var o: FighterState = fighter(1 - i)
	return state.kd_reset > 0 and o.kd_timer > 0 and o.fall_t > 0 and not Reaction.is_down(fighter(i))


## The other one is down: has he finished what he was doing and had his look? (Asked once a frame.)
func _has_taken_it_in(i: int) -> bool:
	var f: FighterState = fighter(i)
	if not f.is_free() or f.evade_type != 0 or f.kneel_timer > 0 or fighter(1 - i).fall_t > Cfg.KD_SEEN_FRAMES:
		return false
	f.react_t = maxi(0, f.react_t - 1)
	return f.react_t == 0


## How long that look takes him. From the fight as it stands, never the same twice, and no roll of the dice for it.
func _react_frames(i: int) -> int:
	var f: FighterState = fighter(i)
	var o: FighterState = fighter(1 - i)
	var t: int = Cfg.KD_REACT_FRAMES + Cfg.KD_REACT_SPREAD * _chance_of(i, 1) / 1000
	if f.chain_len >= 3:
		t += Cfg.KD_REACT_COMBO
	t += Cfg.KD_REACT_TIRED * _fatigue_pm(f) / 1000
	if CombatMath.dist_sq(f.pos_x, f.pos_y, o.pos_x, o.pos_y) > Cfg.KD_REACT_FAR_MM * Cfg.KD_REACT_FAR_MM:
		t -= Cfg.KD_REACT_SOONER
	return t


## 0..999 out of the fight as it stands: for how things look and how long they take, without touching the sim's own dice.
func _chance_of(i: int, what: int) -> int:
	var h: int = 2166136261
	for v: int in [state.frame, i, what, fighter(0).hp_head, fighter(1).hp_head, fighter(0).stamina, fighter(1).stamina]:
		h = SimRng.hash_int(h, v)
	return (h >> 7) % 1000


## How long he takes to go down from a shot of `dmg`: the harder, the sooner.
func _fall_frames(i: int, dmg: int, out: bool) -> int:
	var hard: int = clampi((dmg - Cfg.FALL_HARD_FROM) * 1000 / (Cfg.FALL_HARD_FULL - Cfg.FALL_HARD_FROM), 0, 1000)
	var slow: int = ((1000 - hard) * 2 + _chance_of(i, 2)) / 3
	return Cfg.FALL_KO_FRAMES + Cfg.FALL_KO_SPREAD * slow / 1000 if out else Cfg.FALL_KD_FRAMES + Cfg.FALL_KD_SPREAD * slow / 1000


## The neutral spot on the far side of the ring from a downed fighter.
func _neutral_spot(downed: FighterState) -> Array[int]:
	var r: int = Cfg.RING_RADIUS_MM * Cfg.NEUTRAL_CORNER_PERMILLE / 1000
	var dx: int = -downed.pos_x
	var dy: int = -downed.pos_y
	var d: int = CombatMath.isqrt(dx * dx + dy * dy)
	if d < 100:
		return [0, -r if downed.pos_y >= 0 else r]
	return [dx * r / d, dy * r / d]


## One frame of a man walking to `spot` with nothing left to fight about: he turns round, gets going, walks at up to
## `mm` a frame and slows down as he gets there; two of them on the same line go round each other. True once he is there.
## `turn`: how long he takes over a full about-turn. Sent somewhere else on the way, he goes on from how he is moving.
func _walk_to(i: int, spot: Array[int], mm: int, turn: int = Cfg.CORNER_WALK_TURN_FRAMES) -> bool:
	var f: FighterState = fighter(i)
	var o: FighterState = fighter(1 - i)
	var dx: int = spot[0] - f.pos_x
	var dy: int = spot[1] - f.pos_y
	var d: int = CombatMath.isqrt(dx * dx + dy * dy)
	if d <= Cfg.CORNER_ARRIVE_MM:
		f.pos_x = spot[0]
		f.pos_y = spot[1]
		f.walk_t = 0
		f.walk_vx = 0
		f.walk_vy = 0
		return true
	if f.walk_t == 0:
		var at_x: int = o.pos_x - f.pos_x
		var at_y: int = o.pos_y - f.pos_y
		f.walk_t = _turn_head_start(at_x, at_y, dx, dy, d, turn)
		# (Whatever way he was still moving, he moves out of that.)
		var at: int = maxi(1, CombatMath.isqrt(at_x * at_x + at_y * at_y))
		f.walk_vx = (f.vel_fwd * at_x - f.vel_side * at_y) / at
		f.walk_vy = (f.vel_fwd * at_y + f.vel_side * at_x) / at
		f.vel_fwd = 0
		f.vel_side = 0
	elif absi(spot[0] - f.walk_x) + absi(spot[1] - f.walk_y) > 300:
		var goes: int = CombatMath.isqrt(f.walk_vx * f.walk_vx + f.walk_vy * f.walk_vy)
		if goes > 0 and (f.walk_vx * dx + f.walk_vy * dy) * 10 < goes * d * 7: # (not much the same way: he turns round again first)
			f.walk_t = _turn_head_start(f.walk_vx, f.walk_vy, dx, dy, d, turn)
	f.walk_x = spot[0]
	f.walk_y = spot[1]
	f.walk_t = mini(999, f.walk_t + 1)
	var pace: int = clampi(f.walk_t - turn, 0, mm)
	if d < Cfg.CORNER_WALK_BRAKE_MM:
		pace = mini(pace, Cfg.CORNER_WALK_SLOW_MM + (mm - Cfg.CORNER_WALK_SLOW_MM) * d / Cfg.CORNER_WALK_BRAKE_MM)
	pace = mini(pace, d)
	var gx: int = dx * 1000 / d
	var gy: int = dy * 1000 / d
	var ox: int = o.pos_x - f.pos_x
	var oy: int = o.pos_y - f.pos_y
	var od: int = CombatMath.isqrt(ox * ox + oy * oy)
	if od < Cfg.CORNER_PASS_MM and od < d and ox * gx + oy * gy > 0:
		# (To the side the other one isn't on; dead ahead, to his own right. Seen from either of them it is the same way round.)
		var aside: int = 1900 * (Cfg.CORNER_PASS_MM - od) / Cfg.CORNER_PASS_MM
		# (As he comes level he goes straight on again bit by bit, not from one frame to the next.)
		aside = aside * mini((ox * gx + oy * gy) / 1000, Cfg.CORNER_PASS_EASE_MM) / Cfg.CORNER_PASS_EASE_MM
		var side: int = 1 if gx * oy - gy * ox <= 0 else -1
		var rx: int = -gy * side
		var ry: int = gx * side
		gx += rx * aside / 1000
		gy += ry * aside / 1000
		var g: int = maxi(1, CombatMath.isqrt(gx * gx + gy * gy))
		gx = gx * 1000 / g
		gy = gy * 1000 / g
	var change_x: int = gx * pace * Cfg.VEL_SCALE / 1000 - f.walk_vx
	var change_y: int = gy * pace * Cfg.VEL_SCALE / 1000 - f.walk_vy
	var change: int = CombatMath.isqrt(change_x * change_x + change_y * change_y)
	if change > Cfg.CORNER_WALK_STEER_VEL:
		change_x = change_x * Cfg.CORNER_WALK_STEER_VEL / change
		change_y = change_y * Cfg.CORNER_WALK_STEER_VEL / change
	f.walk_vx += change_x
	f.walk_vy += change_y
	f.pos_x += CombatMath.div_round(f.walk_vx, Cfg.VEL_SCALE)
	f.pos_y += CombatMath.div_round(f.walk_vy, Cfg.VEL_SCALE)
	return false


## Setting off he faces the other man (ox, oy): the further round his way lies, the longer he turns before he goes. How many
## of the `turn` frames he can skip (all but 8 with the spot straight ahead, none with it right behind him).
func _turn_head_start(ox: int, oy: int, dx: int, dy: int, d: int, turn: int) -> int:
	var od: int = maxi(1, CombatMath.isqrt(ox * ox + oy * oy))
	var ahead: int = clampi((dx * ox + dy * oy) * 1000 / (d * od), -1000, 1000) # 1000 straight ahead, -1000 right behind him
	return (turn - 8) * (1000 + ahead) / 2000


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
	var push_a: int = (overlap + 1) / 2 # the same for both: an odd millimetre always went to the second one
	var push_b: int = push_a
	a.pos_x -= dx * push_a / d
	a.pos_y -= dy * push_a / d
	b.pos_x += dx * push_b / d
	b.pos_y += dy * push_b / d


func _clamp_to_ring(i: int, events: Array[Dictionary]) -> void:
	var f: FighterState = fighter(i)
	if Cage.gap(f.pos_x, f.pos_y) >= Cfg.FIGHTER_RADIUS_MM:
		return
	var at: Array[int] = Cage.hold(f.pos_x, f.pos_y, Cfg.FIGHTER_RADIUS_MM)
	f.pos_x = at[0]
	f.pos_y = at[1]
	# Knocked into the fence: the remaining knockback bounces back off the side (or the corner) he hit.
	var nx: int = at[2]   # outward normal x1000
	var ny: int = at[3]
	var outward: int = (f.push_x * nx + f.push_y * ny) / 1000
	if outward > 20:
		var k: int = outward * (1000 + Cfg.CAGE_RESTITUTION) / 1000
		f.push_x -= k * nx / 1000
		f.push_y -= k * ny / 1000
		f.stun = mini(1000, f.stun + Cfg.CAGE_STUN)
		events.append({"type": "cage", "fighter": i, "power": outward})


## Both heads move (after both fighters' controls are read), then strikes still in the first half of
## their wind-up follow what the thrower sees of the other head. After that they're on their way.
func _phase_heads(inputs: Array[int]) -> void:
	for i: int in 2:
		var cost: int = HeadMove.step(fighter(i), inputs[i] if state.kd_reset == 0 or _may_follow(i) else 0)
		if cost > 0:
			_spend_stamina(fighter(i), cost)
	for i: int in 2:
		var f: FighterState = fighter(i)
		if f.move_id != MoveDB.NONE and f.move_hit_done == 0 \
				and f.move_frame * 2 <= int(MoveDB.get_move(f.move_id)["windup"]):
			f.move_aim_x = fighter(1 - i).seen_x
			f.move_aim_y = fighter(1 - i).seen_y


# --------------------------------------------------------------------------- C. hits

## Decides what attacker a's strike does to defender d this frame, without changing anything.
func _check_hit(a_idx: int, d_idx: int) -> Dictionary:
	var a: FighterState = fighter(a_idx)
	var d: FighterState = fighter(d_idx)
	if a.move_id == MoveDB.NONE or a.move_hit_done == 1:
		return {}
	if not MoveDB.is_active(a.move_id, a.move_frame):
		return {}
	if not Reaction.is_hittable(d):
		return {}
	var m: Dictionary = MoveDB.get_move(a.move_id)
	var reach: int = HeadMove.reach_of(a, a.move_id)
	var dist_sq: int = CombatMath.dist_sq(a.pos_x, a.pos_y, d.pos_x, d.pos_y)
	var apart: int = CombatMath.isqrt(dist_sq)
	var close: int = HeadMove.between(a, d, apart, 1) # (this tick's movement is done, its clock isn't)
	if close < apart:
		dist_sq = close * close
	var knee_up: bool = MoveDB.is_knee(a.move_id) \
		and HeadMove.knee_finds_head(a, a.move_id, CombatMath.isqrt(dist_sq), d.head_x, d.head_y, d)
	if dist_sq > reach * reach and not knee_up: # (a head hanging forward is nearer than the rest of him)
		return {} # out of range this frame; may still land on a later active frame
	if HeadMove.kicked_away(a.move_id, CombatMath.isqrt(dist_sq), reach, d) > 0: # (he is near enough, his head isn't)
		return {}
	if MoveDB.is_push(a.move_id):
		return {"kind": "pushed", "move": a.move_id}

	var zone: int = m["zone"]
	# Where his head is against where this was thrown (sim/HeadMove.gd).
	var head: int = HeadMove.outcome(a.move_id, CombatMath.isqrt(dist_sq), reach,
		a.move_aim_x, a.move_aim_y, d.head_x, d.head_y, d, a)
	if head == HeadMove.CLEARED or head == HeadMove.PULLED:
		return {"kind": "evaded", "move": a.move_id, "how": head}
	var punish: bool = head == HeadMove.INTO
	var caught_moving: bool = head == HeadMove.MOVING # it doesn't take the body or legs out of the way
	var out_of_position: bool = head == HeadMove.CAUGHT or head == HeadMove.LEANING
	if punish:
		zone = MoveDB.ZONE_HEAD

	# Leg check: a low guard tapped just now lifts the shin into the leg kick.
	if MoveDB.is_leg_kick(a.move_id) and d.blocking == 2 and d.guard_broken == 0 \
			and d.guard_age <= Cfg.CHECK_WINDOW_FRAMES and d.check_cd == 0 and d.caught_leg == 0:
		return {"kind": "checked", "move": a.move_id, "zone": zone, "force": _strike_force(a, d, CombatMath.isqrt(dist_sq))}
	# Kick catch: a guard raised just before a body kick / teep lands traps the leg as the arm comes down round it.
	# It is all in the timing: earlier and it is a block, later and the hand isn't there yet.
	if MoveDB.is_catchable(a.move_id) and d.blocking != 0 and d.guard_broken == 0 and d.guard_age >= Cfg.CATCH_FROM_FRAMES \
			and d.guard_age <= Cfg.CATCH_WINDOW_FRAMES and d.caught_leg == 0 and d.move_id == MoveDB.NONE:
		return {"kind": "caught", "move": a.move_id, "zone": zone}

	# High guard covers the head, low guard the body and legs. The wrong guard is a clean hit.
	# (With one leg in the other man's hand nothing saves the one he stands on: a low guard doesn't stop that leg kick.)
	var held_leg: bool = d.caught_leg > 0 and MoveDB.is_leg_kick(a.move_id)
	var guard_up: bool = d.blocking != 0 and d.guard_broken == 0 and not held_leg
	# (And a round kick to the ribs has to find his forearm there: sim/GuardCover.gd.)
	var way: int = GuardCover.way(d, a.move_id, zone) if guard_up else GuardCover.STOPPED
	var blocked: bool = guard_up and way == GuardCover.STOPPED
	var around_guard: bool = guard_up and not blocked
	var caught: bool = d.move_id != MoveDB.NONE and MoveDB.is_committed(d.move_id, d.move_frame)
	var one_leg: bool = (caught and MoveDB.is_kick(d.move_id)) or d.caught_leg > 0 \
		or (d.blocking == 2 and d.guard_age <= Cfg.CHECK_WINDOW_FRAMES and not MoveDB.is_body_round(a.move_id)) # shin up for a check
	var stopped: bool = MoveDB.is_teep(a.move_id) and d.vel_fwd >= Cfg.PRESSURE_VEL
	var counter_kind: String = ""
	var mult: int = 1000
	if knee_up and (blocked or d.head_y < Cfg.HEAD_CLEAR):
		punish = false # his gloves are in front of his face, or it isn't a duck that put his head there
	if punish:
		blocked = false
		var depth: int = maxi(HeadMove.length(d.head_x, d.head_y),
			HeadMove.length(d.head_x - a.move_aim_x, d.head_y - a.move_aim_y))
		mult = Cfg.MULT_PUNISH + Cfg.MULT_PUNISH_DEEP \
			* clampi(depth - Cfg.HEAD_CLEAR, 0, 1000 - Cfg.HEAD_CLEAR) / (1000 - Cfg.HEAD_CLEAR)
	elif not blocked:
		mult = CombatMath.counter_multiplier(caught, a.counter_window > 0)
		# Situational counters take the best multiplier that applies.
		if one_leg and Cfg.MULT_ONE_LEG > mult:
			mult = Cfg.MULT_ONE_LEG
			counter_kind = "one_leg"
		if caught_moving and Cfg.MULT_CAUGHT_MOVING > mult:
			mult = Cfg.MULT_CAUGHT_MOVING
			counter_kind = "caught_moving"
		if out_of_position:
			var om: int = Cfg.MULT_CAUGHT_LEANING if head == HeadMove.LEANING else Cfg.MULT_CAUGHT_SLIPPING
			if om > mult:
				mult = om
				counter_kind = "leaning" if head == HeadMove.LEANING else "out_of_position"
		if stopped and Cfg.MULT_STOP_PRESSURE > mult:
			mult = Cfg.MULT_STOP_PRESSURE
			counter_kind = "stopped"
		if around_guard and counter_kind == "" and mult == 1000:
			counter_kind = "around_guard" # no bonus, but worth telling the player why it landed
	var dmg: int = int(m["damage"]) * mult / 1000
	# Momentum: walking into the shot adds power, moving away takes it off. The attacker's own
	# step counts half: planting your feet (below) is the other way to put weight behind it.
	# Punches can be thrown on the move now, so the feet at impact count too: started planted but
	# walked off = no planted bonus; backing off during it = weaker.
	var a_momentum: int = a.move_momentum
	var moving_pm: int = a.move_moving_pm
	if MoveDB.is_punch(a.move_id):
		moving_pm = maxi(moving_pm, _moving_pm(a))
		if a.vel_fwd < 0:
			a_momentum = mini(a_momentum, a.vel_fwd)
	var closing: int = (a_momentum * Cfg.ATTACKER_MOMENTUM_PERMILLE / 1000 + d.vel_fwd) / Cfg.VEL_SCALE
	var momentum_pm: int = clampi(closing * Cfg.MOMENTUM_DAMAGE_PER_MM,
		Cfg.MOMENTUM_BONUS_MIN, Cfg.MOMENTUM_BONUS_MAX)
	var planted: bool = a.move_planted == 1 and a_momentum >= 0 and moving_pm == 0
	if not blocked:
		var plant_bonus: int = Cfg.PLANTED_BONUS * (1000 - a.leg_damage_pm() * Cfg.LEG_PLANT_BONUS_LOSS_PERMILLE / 1000) / 1000
		dmg = dmg * (1000 + momentum_pm + (plant_bonus if planted else 0)) / 1000
		# Punching on the move: no base under it (phase 4).
		dmg = dmg * (1000 - Cfg.MOVING_PUNCH_DAMAGE_LOSS_PERMILLE * moving_pm / 1000) / 1000
		dmg = dmg * a.move_power_pm / 1000 # thrown from a slip or a lean back
		if a.chain_len >= 2:
			dmg = dmg * (1000 - a.leg_damage_pm() * Cfg.LEG_COMBO_POWER_LOSS_PERMILLE / 1000) / 1000
		# Per reaction state (sim/Reaction.gd), incl. the grace period after getting up.
		dmg = dmg * Reaction.damage_taken_pm(d) / 1000
		if way == GuardCover.PARTIAL:
			dmg = dmg * Cfg.PARTIAL_DAMAGE_PERMILLE / 1000
	if a.guard_broken > 0:
		dmg = dmg * Cfg.GUARD_BROKEN_POWER_PERMILLE / 1000 # arms are gone
	else:
		dmg = dmg * CombatMath.arm_fatigue_factor(a.guard) / 1000
	dmg = dmg * Cfg.WEIGHT_POWER[a.weight_class] / 1000
	if a.move_slow == 1:
		dmg = dmg * Cfg.GASSED_DAMAGE_PERMILLE / 1000
	else:
		dmg = dmg * CombatMath.stamina_factor(a.stamina, a.max_stamina) / 1000
	# Distance: smothered straight shots and crowded kicks lose power, short shots gain inside.
	var range_pm: int = _range_power(a.move_id, CombatMath.isqrt(dist_sq))
	dmg = dmg * range_pm / 1000
	# A real counter (he was made to miss, was on one leg, walked or moved into it...), not just both
	# punching at once: that stops any strike. The hold is read here, before either hit is applied,
	# so a trade comes out the same whoever is P1.
	var real_counter: bool = not blocked and (punish or a.counter_window > 0
		or (counter_kind != "" and counter_kind != "around_guard"))
	return {"kind": "blocked" if blocked else "hit", "damage": dmg, "mult": mult, "zone": zone,
		"range_pm": range_pm, "force": _strike_force(a, d, CombatMath.isqrt(dist_sq)), "real_counter": real_counter, "hold": Reaction.strike_hold(d),
		"move": a.move_id, "punish": punish, "evade": _into_which(a, d) if punish else 0, "out_of_position": out_of_position and not blocked,
		"momentum": momentum_pm if not blocked else 0, "planted": planted and not blocked,
		"one_leg": one_leg and not blocked, "held_leg": held_leg, "stopped": stopped, "counter_kind": counter_kind, "way": way if not punish else GuardCover.STOPPED}


## What is behind a's strike as it lands, per mille of a plain one: his weight, tank and arms, his feet, the way both
## are moving, the room it has. The same things that make a clean hit harder; used where a guard or a shin stops it.
func _strike_force(a: FighterState, d: FighterState, dist: int) -> int:
	var moving: int = a.move_moving_pm
	var step: int = a.move_momentum
	if MoveDB.is_punch(a.move_id):
		moving = maxi(moving, _moving_pm(a))
		if a.vel_fwd < 0:
			step = mini(step, a.vel_fwd)
	var closing: int = (step * Cfg.ATTACKER_MOMENTUM_PERMILLE / 1000 + d.vel_fwd) / Cfg.VEL_SCALE
	var pm: int = 1000 + clampi(closing * Cfg.MOMENTUM_DAMAGE_PER_MM, Cfg.MOMENTUM_BONUS_MIN, Cfg.MOMENTUM_BONUS_MAX)
	if a.move_planted == 1 and step >= 0 and moving == 0:
		pm += Cfg.PLANTED_BONUS * (1000 - a.leg_damage_pm() * Cfg.LEG_PLANT_BONUS_LOSS_PERMILLE / 1000) / 1000
	pm = pm * (1000 - Cfg.MOVING_PUNCH_DAMAGE_LOSS_PERMILLE * moving / 1000) / 1000
	pm = pm * a.move_power_pm / 1000
	pm = pm * (Cfg.GUARD_BROKEN_POWER_PERMILLE if a.guard_broken > 0 else CombatMath.arm_fatigue_factor(a.guard)) / 1000
	pm = pm * Cfg.WEIGHT_POWER[a.weight_class] / 1000
	pm = pm * (Cfg.GASSED_DAMAGE_PERMILLE if a.move_slow == 1 else CombatMath.stamina_factor(a.stamina, a.max_stamina)) / 1000
	return pm * _range_power(a.move_id, dist) / 1000


## What this strike takes off the guard that stops it. Guard points, not health: only strikes on the guard cost any.
## Where it lands counts twice: the arm on that side may still be off its spot from the last one, and tired or hurt
## arms (tired_pm) give more.
static func _guard_cost(d: FighterState, move_id: int, force: int, tired_pm: int) -> int:
	var cost: int = int(MoveDB.get_move(move_id)["guard_damage"]) * clampi(force, Cfg.GUARD_FORCE_MIN, Cfg.GUARD_FORCE_MAX) / 1000
	cost = cost * (1000 + d.arm_off[GuardCover.near_arm(move_id)] * Cfg.GUARD_OPEN_DAMAGE_PERMILLE / 1000) / 1000
	return cost * (1000 + tired_pm * Cfg.FATIGUE_GUARD_DAMAGE_PERMILLE / 1000) / 1000


## How squarely d's raised shin meets a leg kick, per mille: when he tapped, and what is left of that leg.
static func _check_square(d: FighterState) -> int:
	var pm: int = 1000
	if d.guard_age < Cfg.CHECK_SQUARE_FROM:
		pm = Cfg.CHECK_LATE_PERMILLE
	elif d.guard_age > Cfg.CHECK_SQUARE_TO:
		pm = Cfg.CHECK_SINKING_PERMILLE
	return pm * (1000 - d.leg_damage_pm() * Cfg.CHECK_BAD_LEG_PERMILLE / 1000) / 1000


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
		state.add_stat(a_idx, Scoring.EVADED)
		_charge_miss(a, move_id)
		a.move_missed = int(r["how"])
		# A quick slip timed on the punch: some of its cost back, and a sharper, longer window.
		var timed: bool = d.evade_age <= Cfg.QUICK_SHARP_FRAMES
		d.counter_window = maxi(d.counter_window,
			Cfg.COUNTER_WINDOW_FRAMES if timed else Cfg.COUNTER_WINDOW_STICK_FRAMES)
		d.counter_sharp = 1 if timed else 0
		if timed:
			d.stamina = mini(d.max_stamina, d.stamina + Cfg.EVADE_COST * Cfg.QUICK_REFUND_PERMILLE / 1000)
		events.append({"type": "evaded", "attacker": a_idx, "defender": d_idx, "move": move_id,
			"timed": timed, "pulled": a.move_missed == HeadMove.PULLED})
		return

	if kind == "checked":
		# The kicker's shin meets the checker's: the kicker gets the worst of it, and the harder he kicked the worse.
		# A leg that has been checked before (or chopped at) is sore already: it adds up.
		var kick_dmg: int = int(m["damage"])
		var self_dmg: int = kick_dmg * Cfg.CHECK_KICKER_DAMAGE_PERMILLE / 1000 * int(r["force"]) / 1000 * _check_square(d) / 1000
		self_dmg = self_dmg * (1000 + a.leg_damage_pm() * Cfg.CHECK_SORE_PERMILLE / 1000) / 1000
		var bad: int = 0 if self_dmg < Cfg.CHECK_SOLID_FROM else (1 if self_dmg < Cfg.CHECK_HARD_FROM else 2)
		_damage_zone(a, MoveDB.ZONE_LEGS, self_dmg)
		_lower_cap(a, MoveDB.ZONE_LEGS, self_dmg * Cfg.PERMANENT_DAMAGE_PERMILLE / 1000)
		_damage_zone(d, MoveDB.ZONE_LEGS, kick_dmg * Cfg.CHECK_CHIP_PERMILLE / 1000)
		a.regen_delay = Cfg.HP_REGEN_DELAY_FRAMES
		a.move_id = MoveDB.NONE
		a.move_frame = 0
		a.last_move = MoveDB.NONE
		a.hitstun = Cfg.CHECK_KICKER_STUN[bad]
		if bad == 2:
			a.stumble = maxi(a.stumble, a.hitstun + Cfg.CHECK_HARD_STUMBLE)
		_charge_miss(a, move_id)
		d.check_cd = Cfg.CHECK_COOLDOWN_FRAMES
		d.guard_age = 999
		_spend_stamina(d, Cfg.CHECK_STAMINA)
		d.counter_window = Cfg.COUNTER_WINDOW_FRAMES
		d.damage_dealt += self_dmg
		state.add_stat(d_idx, Scoring.DAMAGE, self_dmg)
		state.add_stat(a_idx, Scoring.BLOCKED)
		_add_hitstop(Cfg.HITSTOP_BLOCK + 1 + bad)
		events.append({"type": "checked", "attacker": a_idx, "defender": d_idx, "move": move_id,
			"damage": self_dmg, "bad": bad})
		return
	if kind == "pushed":
		_apply_push_off(a_idx, d_idx, events)
		return
	if kind == "caught":
		# Leg trapped: the kicker hops, the catcher's hands are free to punch.
		a.caught_leg = Cfg.CATCH_HOLD_FRAMES
		a.caught_age = 1
		a.blocking = 0
		a.move_connected = 1
		# The catcher drags the leg in: the kicker ends up in punching range.
		var dx: int = d.pos_x - a.pos_x
		var dy: int = d.pos_y - a.pos_y
		var dist: int = CombatMath.isqrt(dx * dx + dy * dy)
		if dist > Cfg.CATCH_PULL_TO_MM:
			a.push_x += dx * (dist - Cfg.CATCH_PULL_TO_MM) / dist
			a.push_y += dy * (dist - Cfg.CATCH_PULL_TO_MM) / dist
		a.last_move = MoveDB.NONE
		d.blocking = 0
		d.guard_age = 999
		d.counter_window = Cfg.CATCH_HOLD_FRAMES
		state.add_stat(a_idx, Scoring.BLOCKED)
		_add_hitstop(Cfg.HITSTOP_BLOCK)
		events.append({"type": "caught", "attacker": a_idx, "defender": d_idx, "move": move_id})
		return

	a.move_connected = 1
	var dmg: int = r["damage"]
	var zone: int = r["zone"]
	var mult: int = r["mult"]
	# Weight: heavier attackers move you further, heavier victims move less.
	var share: int = 2000 * a.weight() / (a.weight() + d.weight())  # 1000 when equal
	var push: int = int(m["push_mm"]) / (2 if kind == "blocked" else 1) * share / 1000
	if MoveDB.is_teep(move_id):
		# Stepping into a teep sends them further; teeping while backing off barely moves them.
		var fwd_mm: int = a.move_momentum / Cfg.VEL_SCALE
		if a.move_surge != 0:
			# Momentum teep: thrown walking in, the whole body goes through it - up to 2.5x,
			# capped so the rear teep (bigger base push) tops out at the same shove.
			push = mini(push * clampi(1000 + fwd_mm * Cfg.MOMENTUM_TEEP_PUSH_PER_MM, 1000,
				Cfg.MOMENTUM_TEEP_PUSH_MAX) / 1000, Cfg.MOMENTUM_TEEP_PUSH_CAP_MM * share / 1000
				/ (2 if kind == "blocked" else 1))
		else:
			push = push * clampi(1000 + fwd_mm * Cfg.TEEP_PUSH_PER_MM,
				Cfg.TEEP_PUSH_MIN, Cfg.TEEP_PUSH_MAX) / 1000
		if bool(r.get("stopped", false)):
			d.vel_fwd = 0 # the teep kills their forward momentum, blocked or not
	_push(a, d, push)

	if kind == "blocked":
		# A tired blocker lets more through, and absorbing the shot costs him stamina.
		var tired_pm: int = maxi(_fatigue_pm(d), d.hurt_pm() * Cfg.HURT_BLOCK_LEAK_PERMILLE / 1000)
		var chip: int = dmg * (Cfg.BLOCK_CHIP_PERMILLE + tired_pm * Cfg.FATIGUE_BLOCK_CHIP_PERMILLE / 1000) / 1000
		_spend_stamina(d, int(m["stamina_cost"]) * Cfg.BLOCK_STAMINA_PERMILLE / 1000)
		_damage_zone(d, zone, chip)
		if chip > 0:
			d.regen_delay = maxi(d.regen_delay, Cfg.HP_REGEN_DELAY_FRAMES / 2) # chip heals sooner
			d.head_regen_delay = maxi(d.head_regen_delay, Cfg.HP_REGEN_DELAY_FRAMES / 2)
		a.damage_dealt += chip
		state.add_stat(a_idx, Scoring.DAMAGE, chip)
		state.add_stat(a_idx, Scoring.BLOCKED)
		d.guard -= _guard_cost(d, move_id, int(r["force"]), tired_pm)
		d.guard_delay = Cfg.GUARD_REGEN_DELAY_FRAMES
		d.blockstun = int(m["block_stun"])
		GuardCover.knock(d, move_id)
		var kicker_dmg: int = 0
		if MoveDB.is_leg_kick(move_id):
			# Shin into a raised knee / low guard: the kicker's leg pays for it.
			kicker_dmg = int(m["damage"]) * Cfg.BLOCKED_LEG_KICK_KICKER_PERMILLE / 1000 * int(r["force"]) / 1000
			_damage_zone(a, MoveDB.ZONE_LEGS, kicker_dmg)
			a.regen_delay = maxi(a.regen_delay, Cfg.HP_REGEN_DELAY_FRAMES / 2)
		events.append({"type": "blocked", "attacker": a_idx, "defender": d_idx,
			"move": move_id, "damage": chip, "kicker_damage": kicker_dmg, "surge": a.move_surge != 0})
		_add_hitstop(Cfg.HITSTOP_BLOCK)
		if d.guard <= 0:
			d.guard = 0
			d.guard_broken = Cfg.GUARD_BREAK_FRAMES
			d.guard_break_age = 0
			d.blocking = 0
			d.blockstun += Cfg.GUARD_BREAK_EXTRA_STUN
			events.append({"type": "guard_break", "fighter": d_idx, "attacker": a_idx, "move": move_id})
		return

	a.move_way = int(r["way"])
	if a.move_way == GuardCover.PARTIAL:
		# His arm took its share of it (it can't break the guard: the rest went into his ribs).
		d.guard = maxi(1, d.guard - _guard_cost(d, move_id, int(r["force"]), _fatigue_pm(d)) * Cfg.PARTIAL_GUARD_PERMILLE / 1000)
		d.guard_delay = Cfg.GUARD_REGEN_DELAY_FRAMES
	# Clean hit: part of it is permanent (lowers the recovery cap), and it resets the heal delay.
	_damage_zone(d, zone, dmg)
	_lower_cap(d, zone, dmg * Cfg.PERMANENT_DAMAGE_PERMILLE / 1000)
	d.regen_delay = Cfg.HP_REGEN_DELAY_FRAMES
	d.head_regen_delay = Cfg.HEAD_REGEN_DELAY_FRAMES
	a.damage_dealt += dmg
	state.add_stat(a_idx, Scoring.DAMAGE, dmg)
	state.add_stat(a_idx, Scoring.LANDED)
	state.add_stat(a_idx, [Scoring.HEAD, Scoring.BODY, Scoring.LEGS][zone])
	if Scoring.is_significant_move(move_id):
		state.add_stat(a_idx, Scoring.SIG_LANDED)
	a.counter_window = 0
	a.chain_hits += 1
	a.landed_last = 1
	# How bad it is, and whether it stops what he was throwing (sim/Reaction.gd).
	# Hit with the guard down: the guard meter is untouched (it only drains on blocked shots).
	var eff: int = _shot_eff(d, dmg, bool(r.get("one_leg", false)))
	var real_counter: bool = bool(r["real_counter"])
	var grade: int = Reaction.grade_of(eff, real_counter)
	var stops: int = eff * Cfg.HOLD_LEGS_PERMILLE / 1000 if zone == MoveDB.ZONE_LEGS else eff
	var absorbed: bool = not real_counter and stops < Cfg.GRADE_HEAVY and stops < int(r["hold"])
	if absorbed:
		# He punches through it: the strike goes on with less behind it, and he feels it afterwards.
		d.combo_taken = 0
		d.move_power_pm = d.move_power_pm * (1000 - Cfg.ABSORB_POWER_LOSS * stops / Cfg.GRADE_HEAVY) / 1000
	else:
		_stop_and_lock(d, m, r, eff, grade, real_counter)
	_set_hurt(d, eff)
	d.stamina = maxi(0, d.stamina - int(m["stamina_drain"]))
	d.max_stamina = maxi(Cfg.MIN_MAX_STAMINA,
		d.max_stamina - int(m["max_stamina_drain"]) * Cfg.MAX_STAMINA_DRAIN_PERMILLE / 1000)
	d.stamina = mini(d.stamina, d.max_stamina)
	var stop: int = clampi(Cfg.HITSTOP_MIN + dmg / Cfg.HITSTOP_DAMAGE_PER_FRAME - 1,
		Cfg.HITSTOP_MIN, Cfg.HITSTOP_MAX)
	if mult > 1000:
		stop += Cfg.HITSTOP_COUNTER_EXTRA
	if not real_counter and grade < Reaction.Grade.HEAVY and MoveDB.is_punch(move_id) and (absorbed or _has_next_punch(a)):
		stop = mini(stop, Cfg.HITSTOP_RUN_ON)
	_add_hitstop(stop)
	events.append({"type": "hit", "attacker": a_idx, "defender": d_idx, "move": move_id,
		"damage": dmg, "zone": zone, "counter": mult > 1000, "mult": mult,
		"chain_hits": a.chain_hits, "planted": bool(r.get("planted", false)), "surge": a.move_surge != 0,
		"counter_kind": String(r.get("counter_kind", "")), "grade": grade, "eff": eff, "absorbed": absorbed,
		"punish": bool(r.get("punish", false)), "evade": int(r.get("evade", 0)),
		"momentum": int(r.get("momentum", 0)), "range_pm": int(r.get("range_pm", 1000)), "way": a.move_way})
	if zone == MoveDB.ZONE_HEAD:
		# Clean shots to the face bruise the spot they land on and now and then split it open.
		var cut: Dictionary = Cuts.on_head_hit(state, d_idx, move_id, dmg)
		if not cut.is_empty():
			events.append(cut)
		events.append_array(FaceBlood.on_head_hit(d, d_idx, move_id, dmg))

	# Balance: flinch, stagger, or knocked off his feet (even with health left).
	# (The leg he stands on kicked away with the other one held: he falls whatever his balance is. _sweep_held)
	var held_leg: bool = bool(r.get("held_leg", false))
	var balance_drop: bool = not held_leg and _balance_check(a_idx, d_idx, dmg, events, bool(r.get("one_leg", false)), absorbed, move_id, push)

	d.recent_damage += dmg
	# Accumulated damage (decays fast): a flurry can drop him even with health left.
	if zone == MoveDB.ZONE_HEAD:
		d.burst_head += dmg
	elif zone == MoveDB.ZONE_BODY:
		d.burst_body += dmg
	var head_burst: bool = d.burst_head >= Cfg.BURST_FLASH_HEAD and d.kd_protect == 0
	var body_burst: bool = d.burst_body >= Cfg.BURST_FLASH_BODY and d.kd_protect == 0
	var burst: bool = head_burst or body_burst
	var kneeling: bool = Reaction.of(d) == Reaction.State.KNEELING

	# Knockdowns and finishes
	var out_of_health: bool = d.hp_head <= 0 or d.hp_body <= 0
	if out_of_health and zone == MoveDB.ZONE_HEAD and mult > 1000:
		# Now and then he's out on his feet for a moment before he falls (never from a knee).
		var standing: bool = Reaction.of(d) < Reaction.State.KNEELING
		if standing and state.roll_permille() < Cfg.KO_STUMBLE_CHANCE_PERMILLE:
			d.ko_stumble = Cfg.KO_STUMBLE_MIN_FRAMES \
				+ (Cfg.KO_STUMBLE_MAX_FRAMES - Cfg.KO_STUMBLE_MIN_FRAMES) * state.roll_permille() / 1000
		d.kneel_timer = 0
		d.kneel_sweep = 0
		_finish(d_idx, FightState.RESULT_KO, events, dmg)
		return
	var flash: bool = false
	if (d.kd_protect == 0 and not out_of_health and zone == MoveDB.ZONE_HEAD and mult > 1000
			and d.hp_head * 1000 < Cfg.MAX_HP_HEAD * Cfg.FLASH_KD_HEAD_PERMILLE):
		flash = state.roll_permille() < Cfg.FLASH_KD_CHANCE_PERMILLE
	if held_leg and not out_of_health:
		_sweep_held(d_idx, events)
		return
	# A leg kick doesn't knock anyone out: when it takes the legs it's a sweep, not a knockdown.
	# Never in the grace period after getting up (no sweeping him again the moment he's up).
	if zone == MoveDB.ZONE_LEGS and not out_of_health and not flash and not burst:
		if Reaction.in_grace(d) or kneeling: # on a knee his legs are already out from under him
			return
		_sweep_check(a, d_idx, balance_drop, bool(r.get("one_leg", false)), mult > 1000, events)
		return
	# Hurt on a knee and caught with a hard one: down for a real count.
	var hard_on_knee: bool = kneeling and dmg >= Cfg.KNEEL_DROP_DAMAGE
	if out_of_health or balance_drop or hard_on_knee:
		_knockdown(d_idx, flash, events, 0, dmg)   # collapses (ragdoll)
	elif flash or head_burst:
		_knockdown(d_idx, true, events, 1, dmg)    # flash knockdown: takes a knee, counted
	elif body_burst and not kneeling:
		_kneel(d_idx, events)                 # body shots: clutches his body, takes a knee (no count)


## Push-off: both palms on his chest. No damage: it moves him, breaks off what he was starting and costs
## him a moment. It moves him by as much as there is room for; with the fence at his back it is mostly the
## one who pushes that goes backward.
func _apply_push_off(a_idx: int, d_idx: int, events: Array[Dictionary]) -> void:
	var a: FighterState = fighter(a_idx)
	var d: FighterState = fighter(d_idx)
	var m: Dictionary = MoveDB.get_move(MoveDB.PUSH_OFF)
	a.move_connected = 1
	var amount: int = int(m["push_mm"]) * 2 * a.weight() / (a.weight() + d.weight())
	amount = amount * (1000 - _fatigue_pm(a) * Cfg.PUSH_OFF_TIRED_LOSS / 1000) / 1000
	var braced: bool = d.blocking == 2 and d.guard_broken == 0 # sat down behind a low guard
	var one_leg: bool = d.caught_leg > 0 or (d.move_id != MoveDB.NONE and MoveDB.is_kick(d.move_id) \
		and MoveDB.is_committed(d.move_id, d.move_frame))
	if braced:
		amount = amount * Cfg.PUSH_OFF_BRACED_PERMILLE / 1000
	elif one_leg:
		amount = amount * Cfg.PUSH_OFF_ONE_LEG_PERMILLE / 1000
	var room: int = _room_behind(a, d)
	var back: int = maxi(0, amount - room) * Cfg.PUSH_OFF_FENCE_BACK / 1000
	_push(a, d, amount if room >= Cfg.PUSH_OFF_SLAM_MM else mini(amount, room))
	_push(d, a, back)
	d.vel_fwd = 0
	if d.blocking != 0 and d.guard_broken == 0:
		d.blockstun = int(m["block_stun"])
	else:
		d.hitstun = int(m["hit_stun"])
		d.blocking = 0
	if one_leg:
		d.stumble = maxi(d.stumble, Cfg.PUSH_OFF_STUMBLE)
	d.move_id = MoveDB.NONE
	d.move_frame = 0
	d.caught_leg = 0
	d.last_move = MoveDB.NONE
	d.chain_len = 0
	d.chain_hits = 0
	d.landed_last = 0
	d.buffered_move = MoveDB.NONE
	d.buffered_move2 = MoveDB.NONE
	d.buffer_frames = 0
	d.evade_type = 0
	d.evade_buf = MoveDB.EVADE_NONE
	d.evade_buf_frames = 0
	events.append({"type": "pushed", "attacker": a_idx, "defender": d_idx, "move": MoveDB.PUSH_OFF,
		"power": amount, "braced": braced, "one_leg": one_leg, "room": room})
	if not braced:
		_lose_balance(a, d_idx, amount * Cfg.OFF_PER_SHOVE / maxi(1, _balance_left(d, false)), MoveDB.PUSH_OFF, events, false)


## How far d can go straight away from a before he has the fence at his back (mm).
func _room_behind(a: FighterState, d: FighterState) -> int:
	return Cage.room(d.pos_x, d.pos_y, d.pos_x - a.pos_x, d.pos_y - a.pos_y, Cfg.FIGHTER_RADIUS_MM)


## Which way he moved his head into this strike (for the message, and the CPU's memory).
static func _into_which(a: FighterState, d: FighterState) -> int:
	var ev: int = HeadMove.zone_of(d.head_x, d.head_y)
	if ev != 0 and (MoveDB.is_knee(a.move_id) or MoveDB.punishes(a.move_id, ev)):
		return ev
	return HeadMove.zone_of(d.head_x - a.move_aim_x, d.head_y - a.move_aim_y)


## Body shots took his wind: he clutches his body and takes a knee for 1.5-2.5 s. Not a knockdown
## (no count, the clock runs, no neutral corner). No guard, no controls, and he can be hit there.
## A leg sweep uses the same kneel, shorter (sweep = true: his legs went, he isn't winded).
func _kneel(d_idx: int, events: Array[Dictionary], sweep: bool = false) -> void:
	var d: FighterState = fighter(d_idx)
	if not Reaction.can_enter(d, Reaction.State.KNEELING):
		return
	if sweep:
		d.kneel_timer = Cfg.SWEEP_KNEE_MIN_FRAMES \
			+ (Cfg.SWEEP_KNEE_MAX_FRAMES - Cfg.SWEEP_KNEE_MIN_FRAMES) * state.roll_permille() / 1000
	else:
		d.kneel_timer = Cfg.KNEEL_MIN_FRAMES \
			+ (Cfg.KNEEL_MAX_FRAMES - Cfg.KNEEL_MIN_FRAMES) * state.roll_permille() / 1000
	d.kneel_sweep = 1 if sweep else 0
	d.clear_hurt() # (the knee is the reaction now)
	d.burst_body = 0
	d.burst_head = 0
	d.move_id = MoveDB.NONE
	d.move_frame = 0
	d.buffered_move = MoveDB.NONE
	d.buffered_move2 = MoveDB.NONE
	d.buffer_frames = 0
	d.caught_leg = 0
	d.evade_type = 0
	d.blocking = 0
	d.vel_fwd = 0
	d.vel_side = 0
	events.append({"type": "kneel", "fighter": d_idx, "frames": d.kneel_timer, "sweep": sweep})


## A leg kick landed clean: it fills his sweep meter (less if the kicker has been throwing them
## lately). Once the meter is full, or the kick knocked him clean off balance, it may sweep him:
## to one knee, a stumble or the canvas (_sweep_outcome). Then the meter empties and he is immune.
func _sweep_check(a: FighterState, d_idx: int, balance_drop: bool, one_leg: bool, counter: bool,
		events: Array[Dictionary]) -> void:
	var d: FighterState = fighter(d_idx)
	if d.sweep_immune > 0:
		return
	var build: int = Cfg.SWEEP_BUILD_PER_KICK \
		* (1000 + Cfg.SWEEP_BUILD_LEG_DAMAGE_PERMILLE * d.leg_damage_pm() / 1000) / 1000
	var earlier: int = maxi(0, a.leg_heat - Cfg.LEG_HEAT_PER_KICK) # this kick's own heat doesn't count
	build = build * 1000 / (1000 + Cfg.LEG_HEAT_BUILD_LOSS_PERMILLE * earlier / 1000)
	d.sweep_build = mini(Cfg.SWEEP_THRESHOLD, d.sweep_build + build)
	if not balance_drop and (d.sweep_build < Cfg.SWEEP_THRESHOLD or not _slip_roll(d, one_leg)):
		return
	var outcome: int = _sweep_outcome(d, one_leg or counter, balance_drop)
	d.sweep_build = 0
	d.sweep_immune = Cfg.SWEEP_IMMUNE_FRAMES
	events.append({"type": "swept", "fighter": d_idx, "outcome": outcome,
		"outcome_name": SWEEP_NAMES[outcome]})
	match outcome:
		SWEEP_KNEE:
			_kneel(d_idx, events, true)
		SWEEP_STUMBLE:
			_sweep_stumble(d_idx, events)
		_:
			_slip(d_idx, events)


## His kick was caught and the leg he stands on is kicked away: the full fall, every time. No meter, no roll, and neither
## the immunity after a sweep nor the grace after getting up saves him: he threw the kick that got him here.
func _sweep_held(d_idx: int, events: Array[Dictionary]) -> void:
	var d: FighterState = fighter(d_idx)
	d.sweep_build = 0
	d.sweep_immune = Cfg.SWEEP_IMMUNE_FRAMES
	events.append({"type": "swept", "fighter": d_idx, "outcome": SWEEP_RAGDOLL,
		"outcome_name": SWEEP_NAMES[SWEEP_RAGDOLL], "held": true})
	_slip(d_idx, events, true)


## Sweep outcomes (the "swept" event's "outcome").
const SWEEP_KNEE: int = 0
const SWEEP_STUMBLE: int = 1
const SWEEP_RAGDOLL: int = 2
const SWEEP_NAMES: Array[String] = ["knee", "stumble", "ragdoll"]


## Meter full: does this leg kick take his legs? A roll, higher on one leg, moving, or on bad legs.
func _slip_roll(d: FighterState, one_leg: bool) -> bool:
	var chance: int = Cfg.SLIP_BASE_PERMILLE
	if one_leg:
		chance += Cfg.SLIP_ONE_LEG_PERMILLE
	chance += Cfg.SLIP_MOMENTUM_PERMILLE * _speed_pm(d) / 1000
	chance += Cfg.SLIP_LEG_DAMAGE_PERMILLE * d.leg_damage_pm() / 1000
	return state.roll_permille() < mini(chance, Cfg.SLIP_MAX_PERMILLE)


## How fast he's moving, 0..1000 of full walking speed.
func _speed_pm(d: FighterState) -> int:
	return mini(1000, (absi(d.vel_fwd) + absi(d.vel_side)) * 1000 / (Cfg.WALK_FWD_MM * Cfg.VEL_SCALE))


## The sweep's weights for this moment (knee, stumble, ragdoll), shifted by context: caught out
## (mid-strike / on one leg, moving fast, tired, knocked off balance) -> bigger outcomes; set
## (blocking, standing still) -> the stumble.
func sweep_weights(d: FighterState, caught_out: bool, balance_drop: bool) -> Array[int]:
	var w_knee: int = Cfg.SWEEP_KNEE_WEIGHT
	var w_stumble: int = Cfg.SWEEP_STUMBLE_WEIGHT
	var w_rag: int = Cfg.SWEEP_RAGDOLL_WEIGHT
	var big: int = 0
	if caught_out:
		big += 1
	if _speed_pm(d) > Cfg.SWEEP_FAST_PERMILLE:
		big += 1
	if d.stamina * 1000 < d.max_stamina * Cfg.SWEEP_TIRED_PERMILLE:
		big += 1
	if balance_drop:
		big += 1
	var settled: int = 0
	if d.blocking != 0:
		settled += 1
	if d.still_frames >= Cfg.PLANTED_FRAMES:
		settled += 1
	for k: int in big:
		var t: int = mini(Cfg.SWEEP_SHIFT, w_stumble)
		w_stumble -= t
		w_knee += t - t / 2
		w_rag += t / 2
	for k: int in settled:
		var from_knee: int = mini(Cfg.SWEEP_SHIFT * 2 / 3, w_knee)
		var from_rag: int = mini(Cfg.SWEEP_SHIFT - Cfg.SWEEP_SHIFT * 2 / 3, w_rag)
		w_knee -= from_knee
		w_rag -= from_rag
		w_stumble += from_knee + from_rag
	return [w_knee, w_stumble, w_rag]


func _sweep_outcome(d: FighterState, caught_out: bool, balance_drop: bool) -> int:
	var w: Array[int] = sweep_weights(d, caught_out, balance_drop)
	var total: int = w[0] + w[1] + w[2]
	if total <= 0:
		return SWEEP_STUMBLE
	var roll: int = state.roll_permille() * total / 1000
	if roll < w[0]:
		return SWEEP_KNEE
	if roll < w[0] + w[1]:
		return SWEEP_STUMBLE
	return SWEEP_RAGDOLL


## Leg swept but he keeps his feet: a moment with no footing (can't move or strike, can still
## block). Not a knockdown. Reuses the damaged-legs stumble.
func _sweep_stumble(d_idx: int, events: Array[Dictionary]) -> void:
	var d: FighterState = fighter(d_idx)
	if Reaction.is_down(d):
		return
	d.stumble = maxi(d.stumble, Cfg.SWEEP_STUMBLE_FRAMES)
	d.move_id = MoveDB.NONE # (a punch he was throwing through the kick goes with his footing)
	d.move_frame = 0
	d.buffered_move = MoveDB.NONE
	d.buffered_move2 = MoveDB.NONE
	d.buffer_frames = 0
	d.evade_type = 0
	d.vel_fwd = 0
	d.vel_side = 0
	events.append({"type": "stumble", "fighter": d_idx, "sweep": true, "frames": d.stumble})


## Swept off his feet by a leg kick: down for a moment, then up. No count, no knockdown rules.
## `held`: his other leg was in the kicker's hand (for the message).
func _slip(d_idx: int, events: Array[Dictionary], held: bool = false) -> void:
	var d: FighterState = fighter(d_idx)
	if not Reaction.can_enter(d, Reaction.State.RAGDOLLED):
		return
	d.slip_timer = Cfg.SLIP_FRAMES
	d.clear_hurt()
	d.move_id = MoveDB.NONE
	d.move_frame = 0
	d.buffered_move = MoveDB.NONE
	d.buffered_move2 = MoveDB.NONE
	d.buffer_frames = 0
	d.caught_leg = 0
	d.evade_type = 0
	d.blocking = 0
	d.hitstun = 0
	d.vel_fwd = 0
	d.vel_side = 0
	events.append({"type": "slipped_down", "fighter": d_idx, "held": held})


## A clean hit gets through to him: whatever he was doing stops, and he has no controls while the lock
## lasts. Shorter the longer the combination goes on (Reaction.lock_frames), never after a counter.
func _stop_and_lock(d: FighterState, m: Dictionary, r: Dictionary, eff: int, grade: int, counter: bool) -> void:
	var stun: int = int(m["hit_stun"])
	if bool(r.get("punish", false)):
		stun += Cfg.PUNISH_EXTRA_STUN
	elif bool(r.get("out_of_position", false)):
		stun += Cfg.CAUGHT_EXTRA_STUN
	if String(r.get("counter_kind", "")) == "stopped":
		stun += Cfg.STOP_PRESSURE_STUN
	d.combo_taken = d.combo_taken + 1 if d.hitstun > 0 or d.guard_lag > 0 else 1 # (in a row: his hands weren't back up yet)
	d.off_guard = 0
	d.hitstun = Reaction.lock_frames(stun, grade, d.combo_taken, counter, bool(m["kick"]))
	d.guard_lag = Reaction.guard_lag(eff, 1 if counter else d.combo_taken)
	d.move_id = MoveDB.NONE
	d.move_frame = 0
	d.caught_leg = 0 # a caught leg is let go when the punch lands
	d.last_move = MoveDB.NONE # getting hit breaks your combination
	d.chain_len = 0
	d.chain_hits = 0
	d.landed_last = 0
	# What he had queued is gone with it; what he presses from now on comes out when the lock ends.
	d.buffered_move = MoveDB.NONE
	d.buffered_move2 = MoveDB.NONE
	d.buffer_frames = 0
	d.evade_type = 0
	d.evade_buf = MoveDB.EVADE_NONE # that one came too late
	d.evade_buf_frames = 0
	d.blocking = 0


## Impaired once he can act again. A light shot never shortens what a big one did.
func _set_hurt(d: FighterState, eff: int) -> void:
	var sev: int = Reaction.hurt_severity(eff)
	var before: int = d.hurt_pm()
	d.hurt = maxi(d.hurt, Cfg.HURT_FRAMES_MIN + (Cfg.HURT_FRAMES_MAX - Cfg.HURT_FRAMES_MIN) * sev / 1000)
	d.hurt_sev = maxi(before, sev)


## A clean hit's power against his balance: his weight, the legs under him, and how rattled he already is.
func _shot_eff(d: FighterState, dmg: int, one_leg: bool) -> int:
	return dmg * 1000 / Cfg.BALANCE_POWER_DAMAGE * 1000 / maxi(1, _balance_left(d, one_leg))


## How well he stands up to a shot right now: his weight, his legs, how rattled he is (1000 = a fresh middleweight).
func _balance_left(d: FighterState, one_leg: bool) -> int:
	var legs: int = 700 + 300 * d.hp_legs / Cfg.MAX_HP_LEGS
	var bal: int = d.weight() * legs / 1000 * (1000 - Cfg.STUN_BALANCE_LOSS * d.stun / 1000) / 1000
	if one_leg:
		bal = bal * (1000 - Cfg.ONE_LEG_BALANCE_LOSS) / 1000 # caught standing on one leg
	if d.kd_protect > 0:
		bal = bal * Cfg.KD_PROTECT_BALANCE_PERMILLE / 1000
	return bal


## Returns true if the hit knocks him off his feet.
func _balance_check(a_idx: int, d_idx: int, dmg: int, events: Array[Dictionary],
		one_leg: bool = false, absorbed: bool = false, move_id: int = MoveDB.CROSS, push: int = 0) -> bool:
	var a: FighterState = fighter(a_idx)
	var d: FighterState = fighter(d_idx)
	var eff: int = _shot_eff(d, dmg, one_leg)
	d.stun = mini(1000, d.stun + dmg * 1000 / Cfg.BALANCE_POWER_DAMAGE * Cfg.STUN_PER_POWER / 1000)
	# (A leg kick this hard takes the leg itself, and on a knee there are no feet to save it with.)
	var falls_at: int = Cfg.BALANCE_FALL if MoveDB.is_leg_kick(move_id) or Reaction.is_down(d) else Balance.fall_line(d, one_leg)
	var way: Array[int] = Balance.shot_way(a, d, move_id)
	if eff >= falls_at:
		_spend_stamina(d, Cfg.STAGGER_FALL_STAMINA)
		events.append({"type": "stagger", "fighter": d_idx, "eff": eff, "save": true, "fall": true, "way_x": way[0], "way_y": way[1]})
		return true
	if eff >= Cfg.BALANCE_FLINCH and Reaction.can_enter(d, Reaction.State.STAGGERED):
		# Stagger: extra stun and pushed further, scaled by how far over the flinch line it was.
		var over: int = (eff - Cfg.BALANCE_FLINCH) * 1000 / (Cfg.BALANCE_FALL - Cfg.BALANCE_FLINCH)
		if eff >= Cfg.GRADE_HEAVY and (d.combo_taken <= Cfg.STAGGER_EXTRA_STUN_HITS or eff >= Cfg.BALANCE_SAVE):
			d.hitstun += Cfg.STAGGER_MAX_EXTRA_STUN * mini(over, 1000) / 1000
		if not absorbed: # (he is sat down on his own punch: it costs him, but doesn't move him)
			var further: int = eff * Cfg.STAGGER_PUSH_PER_EFF / 1000
			if eff >= Cfg.GRADE_HEAVY: # a heavy one drives him the way it was going, not just back
				d.push_x += way[0] * further / 1000
				d.push_y += way[1] * further / 1000
			else:
				_push(a, d, further)
		# Fighting for balance burns stamina, more the worse the stagger (phase 4).
		_spend_stamina(d, Cfg.STAGGER_STAMINA_MIN
			+ (Cfg.STAGGER_STAMINA_MAX - Cfg.STAGGER_STAMINA_MIN) * mini(over, 1000) / 1000)
		if absorbed:
			return false
		events.append({"type": "stagger", "fighter": d_idx, "eff": eff,
			"save": eff >= Cfg.BALANCE_SAVE, "fall": false, "way_x": way[0], "way_y": way[1]})
		_lose_balance(a, d_idx, eff + push * Cfg.OFF_PER_PUSH / 1000, move_id, events, one_leg)
	return false


## Off balance, if it was hard enough for that (sim/Balance.gd).
func _lose_balance(a: FighterState, d_idx: int, power: int, move_id: int, events: Array[Dictionary], one_leg: bool) -> void:
	var d: FighterState = fighter(d_idx)
	var way: Array[int] = Balance.shot_way(a, d, move_id)
	if Balance.enter(d, power, way, Balance.going(a, d, way), one_leg, Cfg.OFF_SHOVE_CARRY if MoveDB.is_push(move_id) or MoveDB.is_teep(move_id) else 1000):
		_say_off_balance(d_idx, events, "shove" if MoveDB.is_push(move_id) else "shot")


## "struggle": bad enough that it was nearly a knockdown.
func _say_off_balance(d_idx: int, events: Array[Dictionary], from: String) -> void:
	var d: FighterState = fighter(d_idx)
	events.append({"type": "off_balance", "fighter": d_idx, "sev": d.off_sev, "frames": d.off_total, "way_x": d.off_x, "way_y": d.off_y,
		"from": from, "struggle": d.off_sev >= Cfg.OFF_STRUGGLE_SEV})


## Whoever was thrown into the fence this frame (_clamp_to_ring says so) comes off it with his weight going the other way.
func _off_the_fence(events: Array[Dictionary]) -> void:
	for e: Dictionary in events.duplicate():
		if e["type"] != "cage":
			continue
		var i: int = e["fighter"]
		var f: FighterState = fighter(i)
		if Reaction.is_down(f):
			continue
		var way: Array[int] = Balance.way_of(f.push_x, f.push_y)
		if way == [0, 0]:
			way = Balance.way_of(-f.pos_x, -f.pos_y)
		if Balance.enter(f, int(e["power"]) * Cfg.OFF_PER_FENCE / maxi(1, _balance_left(f, false)), way):
			_say_off_balance(i, events, "fence")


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


## The man holding a caught kick needs that hand (or both feet) for something else.
static func _let_go(holder: FighterState, kick_id: int) -> bool:
	if Reaction.is_down(holder):
		return true
	return holder.move_id != MoveDB.NONE and holder.move_hit_done == 1 \
		and not (MoveDB.is_punch(holder.move_id) and int(MoveDB.get_move(holder.move_id)["limb"]) != MoveDB.catching_hand(kick_id))


## The man holding a caught kick has a leg kick on its way to the leg that is left: he doesn't let go before it is there.
static func _sweeping(holder: FighterState) -> bool:
	return holder.move_id != MoveDB.NONE and MoveDB.is_leg_kick(holder.move_id) and holder.move_hit_done == 0 and holder.move_feint == 0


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


func _knockdown(d_idx: int, flash: bool, events: Array[Dictionary], kind: int = 0, dmg: int = 80) -> void:
	var d: FighterState = fighter(d_idx)
	if not Reaction.can_enter(d, Reaction.State.KNEE_DOWN if kind == 1 else Reaction.State.RAGDOLLED):
		return
	d.kd_kind = kind
	d.kneel_timer = 0
	d.kneel_sweep = 0
	d.caught_leg = 0
	d.kd_damage = d.recent_damage
	d.kd_protect = 0
	d.burst_head = 0
	d.burst_body = 0
	d.knockdowns += 1
	d.round_knockdowns += 1
	state.add_stat(1 - d_idx, Scoring.KD)
	d.vel_fwd = 0
	d.vel_side = 0
	d.hitstun = 0
	d.clear_hurt()
	d.move_id = MoveDB.NONE
	d.evade_type = 0
	d.blocking = 0
	_add_hitstop(Cfg.HITSTOP_KNOCKDOWN)
	events.append({"type": "knockdown", "fighter": d_idx, "flash": flash, "kind": kind,
		"count": d.round_knockdowns, "total": d.knockdowns})
	if d.round_knockdowns >= Cfg.TKO_KNOCKDOWNS_PER_ROUND:
		_finish(d_idx, FightState.RESULT_TKO, events, dmg)
		return
	d.kd_timer = Cfg.KNOCKDOWN_KNEE_FRAMES if kind == 1 else Cfg.KNOCKDOWN_FRAMES
	d.fall_total = _fall_frames(d_idx, dmg, false) if kind == 0 else 0
	d.fall_t = d.fall_total
	d.kd_chip = [0, 0]
	# Stop the clock. The other one's strike runs out like any other; of what he had coming only the punches do (_follow_punches).
	state.kd_reset = 1
	state.kd_reset_ready = 0
	state.after_punches = 0
	var a: FighterState = fighter(1 - d_idx)
	a.caught_leg = 0 # (nobody is holding it any more)
	a.blocking = 0
	a.react_t = _react_frames(1 - d_idx)
	_punches_only(a)
	events.append({"type": "clock_stopped", "fighter": d_idx})


## After the fight is decided: no hits, no damage, no controls (but see _follow_punches), and what was under way plays out.
## A delayed KO's time on his feet counts down, then he falls. Anyone not knocked out finishes his
## strike and gets back up if the end caught him down (last bell, or a trade), so nobody is left
## frozen mid-kick or on the canvas behind the fight summary.
func _phase_after_fight(inputs: Array[int], events: Array[Dictionary]) -> void:
	var w: int = state.winner if state.after_ko > 0 else -1
	if w >= 0:
		var pressed: int = inputs[w] & ~fighter(w).prev_buttons
		fighter(w).prev_buttons = inputs[w]
		_press_punches(fighter(w), pressed, inputs[w])
	for i: int in 2:
		var f: FighterState = fighter(i)
		if f.ko_stumble > 0:
			f.ko_stumble -= 1
			if f.ko_stumble == 0:
				events.append({"type": "ko_fall", "fighter": i})
	if state.hitstop > 0:
		state.hitstop -= 1
		return
	for i: int in 2:
		if fighter(i).is_ko == 0:
			if i != w:
				fighter(i).buffered_move = MoveDB.NONE
				fighter(i).buffered_move2 = MoveDB.NONE
				fighter(i).buffer_frames = 0
			_settle_after_fight(fighter(i))
		elif fighter(i).ko_stumble == 0:
			fighter(i).fall_t = maxi(0, fighter(i).fall_t - 1)
	if w >= 0:
		_follow_punches(w, false, events)
		state.after_ko -= 1


## What he presses at a man who is on his way down, or out. Punches only; the guard calls them off as ever.
func _press_punches(f: FighterState, pressed: int, buttons: int) -> void:
	var requested: int = FightInput.strike_from(pressed, buttons)
	if requested != MoveDB.NONE and MoveDB.is_punch(requested):
		_queue_strike(f, requested)
	elif (pressed & FightInput.BLOCK) != 0:
		f.buffered_move = MoveDB.NONE
	_punches_only(f)


## Nothing but punches stays queued.
func _punches_only(f: FighterState) -> void:
	if f.buffered_move == MoveDB.NONE or not MoveDB.is_punch(f.buffered_move):
		f.buffered_move = MoveDB.NONE
		f.buffered_move2 = MoveDB.NONE
		f.buffer_frames = 0
	elif f.buffered_move2 != MoveDB.NONE and not MoveDB.is_punch(f.buffered_move2):
		f.buffered_move2 = MoveDB.NONE


## A few more at a man who is going down: he hasn't seen it yet. They start, chain and come home like any other punch and
## never go through _check_hit. Two kinds, never mixed:
##   he is out (`counts` false): they cost nothing and count for nothing. "after_strike" is for the eye alone.
##   he is only knocked down (`counts`): they cost what a punch costs, have to get to him in time, and do KD_CHIP_*: "fall_strike".
func _follow_punches(w: int, counts: bool, events: Array[Dictionary]) -> void:
	var f: FighterState = fighter(w)
	var o: FighterState = fighter(1 - w)
	var dx: int = o.pos_x - f.pos_x
	var dy: int = o.pos_y - f.pos_y
	var d: int = maxi(1, CombatMath.isqrt(dx * dx + dy * dy))
	if state.after_punches > 0 and f.move_id != MoveDB.NONE and MoveDB.is_punch(f.move_id) and f.move_hit_done == 0:
		# His feet go in after him.
		var step_in: int = clampi(d - Cfg.AFTER_KO_NEAREST_MM, 0, Cfg.AFTER_KO_STEP_MM)
		f.pos_x += dx * step_in / d
		f.pos_y += dy * step_in / d
		_clamp_to_ring(w, [])
		d -= step_in
		if MoveDB.is_active(f.move_id, f.move_frame):
			f.move_hit_done = 1
			if not counts or (o.fall_t >= Cfg.KD_FOLLOW_LAST_HIT and d <= _punch_reach(f.move_id) + Cfg.KD_FOLLOW_SLACK_MM):
				f.move_connected = 1
				f.landed_last = 1
				var e: Dictionary = {"type": "after_strike", "attacker": w, "defender": 1 - w, "move": f.move_id,
					"zone": int(MoveDB.get_move(f.move_id)["zone"]), "n": state.after_punches}
				if counts:
					e["type"] = "fall_strike"
					e["damage"] = _chip_falling(w, f.move_id)
				events.append(e)
	if f.buffered_move == MoveDB.NONE or f.buffer_frames == 0:
		return
	if state.after_punches >= Cfg.KD_FOLLOW_PUNCHES or o.fall_t < Cfg.KD_FOLLOW_LAST_START if counts \
			else state.after_ko < Cfg.AFTER_KO_LAST_START or state.after_punches >= Cfg.AFTER_KO_PUNCHES:
		f.buffered_move = MoveDB.NONE # that was the last of them
		f.buffered_move2 = MoveDB.NONE
		f.buffer_frames = 0
		return
	if f.hitstun > 0 or f.kneel_timer > 0 or f.slip_timer > 0 or f.kd_timer > 0 or f.stumble > 0:
		return
	var id: int = f.buffered_move
	if d - HeadMove.press(f) > _punch_reach(id) + (Cfg.KD_FOLLOW_REACH_MM if counts else Cfg.AFTER_KO_REACH_MM):
		return
	if counts and (f.feint_lock > 0 or f.evade_type != 0 or f.caught_leg > 0):
		return
	var pm: int = 1000
	f.move_flow = -1
	if f.move_id != MoveDB.NONE:
		var fl: int = MoveDB.flow(f.move_id, id)
		var after: int = punch_chain_after(f, fl, true) if f.move_hit_done == 1 and _punch_into_punch(f.move_id, id) else NEVER
		var m0: Dictionary = MoveDB.get_move(f.move_id)
		if after == NEVER or f.move_frame - int(m0["windup"]) - int(m0["active"]) < after:
			return
		pm = _punch_chain_windup(id, fl, 0)
		f.move_flow = fl
	state.after_punches += 1
	if counts:
		if f.is_gassed():
			pm = pm * Cfg.GASSED_WINDUP_PERMILLE / 1000
		_spend_stamina(f, strike_cost(f, id, 0, false))
	f.move_id = id
	f.last_move = id
	f.move_frame = 0
	f.move_ticks = 0
	f.move_windup_pm = pm * (1000 + _fatigue_pm(f) * Cfg.FATIGUE_WINDUP_PERMILLE / 1000) / 1000
	f.move_hit_done = 0
	f.move_connected = 0
	f.move_missed = 0
	f.move_feint = 0
	f.move_way = GuardCover.STOPPED
	f.move_step = 0
	f.move_gone = 0
	f.move_surge = 0
	f.move_moving_pm = 0
	f.move_momentum = 0
	f.move_planted = 0
	f.move_aim_x = 0
	f.move_aim_y = 0
	f.buffered_move = f.buffered_move2
	f.buffered_move2 = MoveDB.NONE
	f.buffer_frames = Cfg.INPUT_BUFFER_FRAMES if f.buffered_move != MoveDB.NONE else 0
	f.buffer_age = 0


func _punch_reach(id: int) -> int:
	return int(MoveDB.get_move(id)["range_mm"]) + int(MoveDB.get_move(id)["lunge_mm"])


## What a punch does to a man on his way down: a share of it, and never more than KD_CHIP_MAX for the whole fall. It can't
## knock him out: _recover_from_knockdown gets him up with at least his share, less this.
func _chip_falling(a_idx: int, move_id: int) -> int:
	var a: FighterState = fighter(a_idx)
	var d: FighterState = fighter(1 - a_idx)
	var chip: int = mini(maxi(1, int(MoveDB.get_move(move_id)["damage"]) * Cfg.KD_CHIP_PERMILLE / 1000), Cfg.KD_CHIP_MAX - d.kd_chip[0] - d.kd_chip[1])
	if chip <= 0:
		return 0
	if int(MoveDB.get_move(move_id)["zone"]) == MoveDB.ZONE_BODY:
		d.kd_chip[1] += chip
		d.hp_body = maxi(0, d.hp_body - chip)
	else:
		d.kd_chip[0] += chip
		d.hp_head = maxi(0, d.hp_head - chip)
	a.damage_dealt += chip
	state.add_stat(a_idx, Scoring.DAMAGE, chip)
	return chip


func _settle_after_fight(f: FighterState) -> void:
	f.blocking = 0
	f.vel_fwd = 0
	f.vel_side = 0
	f.caught_leg = 0
	if f.move_id != MoveDB.NONE:
		f.move_ticks += 1
		var w: int = int(MoveDB.get_move(f.move_id)["windup"])
		if f.move_windup_pm != 1000 and f.move_frame < w: # (as in _phase_timers)
			f.move_frame = mini(w, f.move_ticks * 1000 / f.move_windup_pm)
		else:
			f.move_frame += 1
		if f.move_frame >= MoveDB.total_frames(f.move_id):
			f.move_id = MoveDB.NONE
			f.move_frame = 0
	f.evade_type = 0
	HeadMove.step(f, 0) # his head comes back over his feet
	f.hitstun = maxi(0, f.hitstun - 1)
	f.hurt = maxi(0, f.hurt - 1)
	f.blockstun = maxi(0, f.blockstun - 1)
	f.stumble = maxi(0, f.stumble - 1)
	f.off_bal = maxi(0, f.off_bal - 1)
	f.slip_timer = maxi(0, f.slip_timer - 1)
	f.kneel_timer = maxi(0, f.kneel_timer - 1)
	f.kd_timer = maxi(0, f.kd_timer - 1)


func _finish(loser: int, result: int, events: Array[Dictionary], dmg: int = 80) -> void:
	_add_hitstop(Cfg.HITSTOP_KNOCKDOWN)
	_score_round(events) # the stoppage round goes on the cards too (for the summary)
	var d: FighterState = fighter(loser)
	d.is_ko = 1
	d.fall_total = _fall_frames(loser, dmg, true)
	d.fall_t = d.fall_total
	d.clear_balance()
	d.move_id = MoveDB.NONE
	d.blocking = 0
	# Winner is decided after both hits are applied (see _check_finish_simultaneous).
	state.result = result
	events.append({"type": "ko" if result == FightState.RESULT_KO else "tko", "fighter": loser,
		"delayed": d.ko_stumble}) # frames he stays on his feet first (0 = drops at once)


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
	if state.winner != 2:
		var out: FighterState = fighter(1 - state.winner)
		state.after_ko = out.fall_total + Cfg.AFTER_KO_HOME + mini(out.ko_stumble, Cfg.AFTER_KO_STANDING)
		state.after_punches = 0
	events.append({"type": "fight_end", "winner": state.winner, "result": state.result})


# --------------------------------------------------------------------------- D. timers

func _phase_timers(i: int, events: Array[Dictionary]) -> void:
	var f: FighterState = fighter(i)

	if f.guard_age < 999:
		f.guard_age += 1
	GuardCover.step(f)
	if f.move_id == MoveDB.NONE:
		f.caught_age = 0
	elif f.caught_age > 0:
		f.caught_age += 1
	if f.feint_lock > 0:
		f.feint_lock -= 1
	if f.stumble > 0:
		f.stumble -= 1
	if f.off_bal > 0:
		f.off_bal -= 1
		if f.off_bal == 0:
			events.append({"type": "balance_back", "fighter": i, "sev": f.off_sev})
			f.clear_balance()
	if f.since_feint < 999:
		f.since_feint += 1
	if f.check_cd > 0:
		f.check_cd -= 1
	if f.caught_leg > 0:
		# Held by the leg: the kick is frozen where it was caught, and hopping costs stamina.
		f.caught_leg -= 1
		if _let_go(fighter(1 - i), f.move_id):
			f.caught_leg = 0
		elif f.caught_leg == 0 and _sweeping(fighter(1 - i)):
			f.caught_leg = 1
		f.stamina = maxi(0, f.stamina - Cfg.CATCH_HOP_STAMINA)
	elif f.move_id != MoveDB.NONE:
		var m: Dictionary = MoveDB.get_move(f.move_id)
		f.move_ticks += 1
		var w: int = m["windup"]
		if f.move_windup_pm != 1000 and f.move_frame < w:
			# Combo flow and being gassed stretch or shrink the wind-up only;
			# active and recovery frames are unchanged.
			f.move_frame = mini(w, f.move_ticks * 1000 / f.move_windup_pm)
		else:
			f.move_frame += 1
		if f.move_feint == 1 and f.move_frame * 1000 >= w * Cfg.FEINT_SHOW_PERMILLE:
			_feint(i, events) # shown far enough: now it comes back
		elif f.move_hit_done == 0 and not MoveDB.is_committed(f.move_id, f.move_frame):
			f.move_hit_done = 1
			_charge_miss(f, f.move_id)
			if bool(m["kick"]):
				f.max_stamina = maxi(Cfg.MIN_MAX_STAMINA,
					f.max_stamina - Cfg.WHIFF_KICK_MAX_STAMINA_DRAIN)
				f.stamina = mini(f.stamina, f.max_stamina)
			events.append({"type": "whiff", "fighter": i, "move": f.move_id})
			if f.move_surge != 0:
				f.move_surge = 2 # missed with the body behind it: overruns when the leg lands
		if f.move_id != MoveDB.NONE and f.move_frame >= MoveDB.total_frames(f.move_id):
			if f.move_surge == 2:
				f.stumble = Cfg.MOMENTUM_TEEP_WHIFF_STUMBLE
				events.append({"type": "stumble", "fighter": i})
			f.move_surge = 0
			f.move_id = MoveDB.NONE
			f.move_frame = 0
	elif f.since_move < 1000:
		f.since_move += 1

	if f.stun > 0:
		f.stun = maxi(0, f.stun - Cfg.STUN_DRAIN)
	if f.hitstun > 0:
		f.hitstun -= 1
	else:
		f.guard_lag = maxi(0, f.guard_lag - 1)
		f.hurt = maxi(0, f.hurt - 1)
		if f.hurt == 0:
			f.hurt_sev = 0
	if f.off_guard > 0:
		f.off_guard -= 1
	if f.blockstun > 0:
		f.blockstun -= 1
		if f.blockstun == 0 and f.guard_broken == 0:
			f.off_guard = Cfg.GUARD_ANSWER_FRAMES
	if f.counter_window > 0:
		f.counter_window -= 1
		if f.counter_window == 0:
			f.counter_sharp = 0
	# Queued presses wait out your own strike, but not forever: the clock only runs once the
	# current strike is past its hit (its wind-up and active frames don't count).
	var committed: bool = f.move_id != MoveDB.NONE and MoveDB.is_committed(f.move_id, f.move_frame)
	if f.buffered_move != MoveDB.NONE and not committed:
		f.buffer_age += 1
		if f.buffer_age > Cfg.INPUT_QUEUE_MAX_FRAMES:
			f.buffered_move = MoveDB.NONE
			f.buffered_move2 = MoveDB.NONE
			f.buffer_frames = 0
	if f.buffer_frames > 0 and f.move_id == MoveDB.NONE and f.feint_lock == 0 and f.stumble == 0 and not Balance.holds_back(f, f.buffered_move) \
			and f.evade_type == 0 and f.hitstun == 0 and f.blockstun == 0: # (pressed while locked, or while his arms soak one up: he fires back as it ends)
		f.buffer_frames -= 1
		if f.buffer_frames == 0:
			f.buffered_move = MoveDB.NONE
			f.buffered_move2 = MoveDB.NONE
	if f.guard_broken > 0:
		# After the first second it stays broken while the opponent is close: you have to get
		# out of range (or survive 4 s) before the guard starts rebuilding.
		var o: FighterState = fighter(1 - i)
		var close: bool = CombatMath.dist_sq(f.pos_x, f.pos_y, o.pos_x, o.pos_y) \
			< Cfg.GUARD_RECOVER_DIST_MM * Cfg.GUARD_RECOVER_DIST_MM
		f.guard_break_age += 1
		if not (f.guard_broken == 1 and close and f.guard_break_age < Cfg.GUARD_BREAK_MAX_FRAMES):
			f.guard_broken -= 1
		if f.guard_broken == 0:
			f.guard = Cfg.GUARD_AFTER_BREAK # his hands are up again, but not for long: rebuilds gradually from here
			f.guard_break_age = 0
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
		var moving: bool = f.vel_fwd != 0 or f.vel_side != 0
		var regen: int = Cfg.STAMINA_REGEN_BLOCKING if f.blocking != 0 else (
			Cfg.STAMINA_REGEN_MOVING if moving else Cfg.STAMINA_REGEN)
		regen = maxi(1, regen * CombatMath.body_regen_factor(f.hp_body) / 1000)
		f.stamina = mini(f.max_stamina, f.stamina + regen)

	# Health recovery once the fighter has gone a while without taking a clean hit.
	# The head clears sooner and faster than the body and legs (being rocked wears off).
	# (No health back on the walk to the corners: the reset isn't a rest, it only stops the clock.)
	var regen_tick: bool = f.kd_timer == 0 and f.is_ko == 0 and state.frame % Cfg.HP_REGEN_EVERY_FRAMES == 0 \
		and not (state.kd_reset > 0 and fighter(0).kd_timer == 0 and fighter(1).kd_timer == 0)
	if f.head_regen_delay > 0:
		f.head_regen_delay -= 1
	elif regen_tick:
		# Bleeding slows it: the lost share is taken off as whole points spread over the ticks.
		var tick: int = state.frame / Cfg.HP_REGEN_EVERY_FRAMES
		var loss: int = Cfg.HEAD_REGEN_PER_STEP * Cuts.regen_loss_pm(f)
		f.hp_head = mini(f.cap_head, f.hp_head + Cfg.HEAD_REGEN_PER_STEP
			- ((tick + 1) * loss / 1000 - tick * loss / 1000))
	if f.regen_delay > 0:
		f.regen_delay -= 1
	elif regen_tick:
		f.hp_body = mini(f.cap_body, f.hp_body + 1)
		f.hp_legs = mini(f.cap_legs, f.hp_legs + 1)

	if f.recent_damage > 0 and state.frame % 10 == 0:
		f.recent_damage -= maxi(1, f.recent_damage / Cfg.RECENT_DAMAGE_FADE)
	if f.kd_protect > 0 and f.kd_timer == 0 and state.kd_reset == 0: # starts when the fight does
		f.kd_protect -= 1
	f.burst_head = maxi(0, f.burst_head - Cfg.BURST_DECAY)
	f.burst_body = maxi(0, f.burst_body - Cfg.BURST_DECAY_BODY)

	f.fall_t = maxi(0, f.fall_t - 1)
	if f.kd_timer > 0:
		f.kd_timer -= 1
		if f.kd_timer == 0:
			_recover_from_knockdown(i, events)
	f.sweep_build = maxi(0, f.sweep_build - Cfg.SWEEP_BUILD_DECAY)
	f.leg_heat = maxi(0, f.leg_heat - Cfg.LEG_HEAT_DECAY)
	if f.sweep_immune > 0 and not Reaction.is_down(f): # only counts while he's on his feet
		f.sweep_immune -= 1
	if f.kneel_timer > 0:
		f.kneel_timer -= 1
		if f.kneel_timer == 0:
			f.kneel_sweep = 0
		if f.kneel_timer == 0 and f.is_ko == 0:
			# Back on his feet: a moment of regaining footing (no second kneel straight away).
			f.kd_protect = maxi(f.kd_protect, Cfg.KNEEL_PROTECT_FRAMES)
			events.append({"type": "kneel_up", "fighter": i})
	if f.slip_timer > 0:
		f.slip_timer -= 1
		if f.slip_timer == 0:
			# Up again: the same regaining-footing grace as after a knockdown, shorter.
			f.kd_protect = maxi(f.kd_protect, Cfg.SLIP_PROTECT_FRAMES)
			events.append({"type": "slip_up", "fighter": i})


func _recover_from_knockdown(i: int, events: Array[Dictionary]) -> void:
	var f: FighterState = fighter(i)
	f.kd_timer = 0
	f.fall_t = 0
	# (What he took on his way down is off either way: off the health he had, or off what he would have got up with.)
	var floor_head: int = Cfg.MAX_HP_HEAD * Cfg.KNOCKDOWN_RECOVER_HP_PERMILLE / 1000 - f.kd_chip[0]
	var floor_body: int = Cfg.MAX_HP_BODY * Cfg.KNOCKDOWN_RECOVER_HP_PERMILLE / 1000 - f.kd_chip[1]
	f.kd_chip = [0, 0]
	f.hp_head = maxi(f.hp_head, floor_head)
	f.hp_body = maxi(f.hp_body, floor_body)
	# Recovery from the beating that led to the knockdown: more after a big one, less after a
	# flash knockdown, halved for each extra knockdown this round.
	var bonus: int = clampi(f.kd_damage * Cfg.KD_RECOVER_PERMILLE / 1000, Cfg.KD_RECOVER_MIN, Cfg.KD_RECOVER_MAX)
	for k: int in range(1, f.round_knockdowns):
		bonus /= 2
	f.cap_head = mini(Cfg.MAX_HP_HEAD, maxi(f.cap_head, f.hp_head) + bonus / 2)
	f.cap_body = mini(Cfg.MAX_HP_BODY, maxi(f.cap_body, f.hp_body) + bonus / 2)
	f.hp_head = mini(f.cap_head, f.hp_head + bonus)
	f.hp_body = mini(f.cap_body, f.hp_body + bonus)
	f.guard = Cfg.MAX_GUARD
	f.guard_broken = 0
	f.stun = 0
	f.burst_head = 0
	f.burst_body = 0
	f.recent_damage = 0
	f.regen_delay = 0 # starts healing straight away
	f.head_regen_delay = 0
	f.kd_protect = Cfg.KD_PROTECT_FRAMES
	events.append({"type": "kd_recover", "fighter": i, "recovered": bonus})


func _phase_round_clock(events: Array[Dictionary]) -> void:
	if state.winner != -1:
		return
	if state.kd_reset > 0:
		return # stopped for the knockdown
	_track_ring_stats()
	state.round_frames_left -= 1
	if state.round_frames_left > 0:
		return
	if state.round < Cfg.ROUNDS:
		_end_round(events)
		return
	# Final bell: it goes to the three judges.
	events.append({"type": "round_end", "round": state.round})
	_score_round(events)
	var dec: Array[int] = Scoring.decide(state.cards, state.rounds_scored)
	state.winner = dec[0]
	state.decision = dec[1]
	state.result = FightState.RESULT_DECISION
	events.append({"type": "fight_end", "winner": state.winner, "result": state.result,
		"decision": state.decision})


## The judges score the current round (once).
func _score_round(events: Array[Dictionary]) -> void:
	if state.rounds_scored >= state.round:
		return
	Scoring.score_round_into(state.stats, state.cards, state.round)
	state.rounds_scored = state.round
	var sc: Array = []
	for j: int in Scoring.JUDGES:
		sc.append([state.cards[Scoring.card_index(j, state.round, 0)],
			state.cards[Scoring.card_index(j, state.round, 1)]])
	events.append({"type": "round_scored", "round": state.round, "scores": sc})


## Effective aggression (pressing forward in range) and ring control (holding the centre while
## the opponent is nearer the fence), counted per frame for the judges.
func _track_ring_stats() -> void:
	var a: FighterState = fighter(0)
	var b: FighterState = fighter(1)
	var d2: int = CombatMath.dist_sq(a.pos_x, a.pos_y, b.pos_x, b.pos_y)
	for i: int in 2:
		var f: FighterState = fighter(i)
		if d2 < Cfg.AGGRESSION_RANGE_MM * Cfg.AGGRESSION_RANGE_MM and f.vel_fwd >= Cfg.AGGRESSION_VEL \
				and f.hitstun == 0 and f.kd_timer == 0:
			state.add_stat(i, Scoring.AGGRESSION)
	if d2 < Cfg.CONTROL_RANGE_MM * Cfg.CONTROL_RANGE_MM and a.kd_timer == 0 and b.kd_timer == 0:
		# (To the nearest side of the octagon: in front of a corner there is more room behind him than the same distance
		# from the middle leaves in front of a side.)
		var ga: int = Cage.gap(a.pos_x, a.pos_y)
		var gb: int = Cage.gap(b.pos_x, b.pos_y)
		if ga > gb + Cfg.CONTROL_MARGIN_MM:
			state.add_stat(0, Scoring.CONTROL)
		elif gb > ga + Cfg.CONTROL_MARGIN_MM:
			state.add_stat(1, Scoring.CONTROL)


## Bell: fighters stop, anyone down is saved by the bell, and they go to their corners.
func _end_round(events: Array[Dictionary]) -> void:
	state.kd_reset = 0
	state.kd_reset_ready = 0
	for ci: int in 2:
		fighter(ci).caught_leg = 0
		fighter(ci).slip_timer = 0
		fighter(ci).kneel_timer = 0
		fighter(ci).kneel_sweep = 0
		fighter(ci).ko_stumble = 0
		fighter(ci).stumble = 0
		fighter(ci).sweep_build = 0
		fighter(ci).sweep_immune = 0
		fighter(ci).leg_heat = 0
	events.append({"type": "round_end", "round": state.round})
	_score_round(events)
	for i: int in 2:
		var f: FighterState = fighter(i)
		if f.kd_timer > 0:
			_recover_from_knockdown(i, events)
		f.kd_protect = 0 # the break itself is the recovery
		f.move_id = MoveDB.NONE
		f.move_frame = 0
		f.move_hit_done = 0
		f.move_connected = 0
		f.hitstun = 0
		f.clear_hurt()
		f.blockstun = 0
		HeadMove.reset(f)
		f.slip_habit = [0, 0, 0, 0]
		f.counter_window = 0
		f.counter_sharp = 0
		f.buffered_move = MoveDB.NONE
		f.buffered_move2 = MoveDB.NONE
		f.buffer_frames = 0
		f.last_move = MoveDB.NONE
		f.chain_len = 0
		f.chain_hits = 0
		f.push_x = 0
		f.push_y = 0
		f.blocking = 0
		f.arms_low = 0
		f.arm_off = [0, 0]
		f.walk_t = 0
		f.react_t = 0
		f.guard = Cfg.MAX_GUARD
		f.guard_broken = 0
		f.guard_delay = 0
		f.regen_delay = 0
		f.head_regen_delay = 0
		f.stun = 0
		f.stamina_delay = 0
		f.exhausted = 0
		# The corner patches up part of the lasting damage and the drained tank.
		f.cap_head += (Cfg.MAX_HP_HEAD - f.cap_head) * Cfg.BREAK_CAP_RECOVER_PERMILLE / 1000
		f.cap_body += (Cfg.MAX_HP_BODY - f.cap_body) * Cfg.BREAK_CAP_RECOVER_PERMILLE / 1000
		f.cap_legs += (Cfg.MAX_HP_LEGS - f.cap_legs) * Cfg.BREAK_CAP_RECOVER_PERMILLE / 1000
		f.max_stamina += (Cfg.MAX_STAMINA - f.max_stamina) * Cfg.BREAK_MAX_STAMINA_RECOVER_PERMILLE / 1000
		f.stamina += (f.max_stamina - f.stamina) * Cfg.BREAK_STAMINA_RECOVER_PERMILLE / 1000
		f.burst_head = 0
		f.burst_body = 0
	state.break_frames_left = Cfg.ROUND_BREAK_FRAMES
	state.break_walk = 1
	state.hitstop = 0


## After a knockdown, once the downed fighter is up: both walk back to their own corner marks
## (no strikes, no guard), stand there a moment, then the round goes on. The clock stays stopped.
func _phase_corner_reset(inputs: Array[int], events: Array[Dictionary]) -> void:
	state.kd_reset += 1
	var arrived: int = 0
	for i: int in 2:
		var f: FighterState = fighter(i)
		f.prev_buttons = inputs[i] # a button held through the reset doesn't fire on "fight"
		f.react_t = 0
		f.blocking = 0
		f.move_id = MoveDB.NONE
		f.buffered_move = MoveDB.NONE
		f.buffered_move2 = MoveDB.NONE
		f.buffer_frames = 0
		f.hitstun = 0
		f.clear_hurt()
		f.blockstun = 0
		f.caught_leg = 0
		f.evade_type = 0
		f.evade_frame = 0
		HeadMove.step(f, 0)
		HeadMove.watch(f)
		f.vel_fwd = 0
		f.vel_side = 0
		f.push_x = 0
		f.push_y = 0
		# (One who is walking already goes on to there from where he is; he doesn't stop dead because the other one is up.)
		if (state.kd_reset > Cfg.CORNER_WAIT_FRAMES or f.walk_t > 0) and _walk_to(i, FightState.corner_mark(i), Cfg.CORNER_WALK_MM, Cfg.KD_WALK_TURN_FRAMES):
			arrived += 1
		_phase_timers(i, events) # stamina and health keep recovering
	if arrived == 2:
		state.kd_reset_ready += 1
	if state.kd_reset_ready >= Cfg.CORNER_READY_FRAMES or state.kd_reset >= Cfg.CORNER_RESET_MAX_FRAMES:
		fighter(0).walk_t = 0
		fighter(1).walk_t = 0
		state.kd_reset = 0
		state.kd_reset_ready = 0
		events.append({"type": "fight_resumed"})


## Between rounds: no fighting; health keeps recovering; inputs are only tracked so a
## button held through the bell doesn't fire a strike at the start of the next round.
## They walk to their corners, then the break itself starts (the corner gets to work), and near the end of it they
## walk out to their marks.
func _phase_break(inputs: Array[int], events: Array[Dictionary]) -> void:
	if state.break_walk > 0:
		state.break_walk += 1
		var there: int = 0
		for i: int in 2:
			var w: FighterState = fighter(i)
			Cuts.ask_for(w, inputs[i] & ~w.prev_buttons) # (he can tell his corner on the way)
			w.prev_buttons = inputs[i]
			var to: Array[int] = FightState.rest_mark(i)
			var far: int = CombatMath.isqrt((to[0] - w.pos_x) * (to[0] - w.pos_x) + (to[1] - w.pos_y) * (to[1] - w.pos_y))
			if _walk_to(i, to, maxi(Cfg.CORNER_WALK_MM, far / maxi(60, Cfg.REST_WALK_MAX_FRAMES - 60 - state.break_walk))):
				there += 1
		if there == 2 or state.break_walk > Cfg.REST_WALK_MAX_FRAMES:
			state.break_walk = 0
			fighter(0).walk_t = 0
			fighter(1).walk_t = 0
		return
	if state.break_frames_left <= Cfg.REST_WALK_OUT_FRAMES:
		for i: int in 2:
			_walk_to(i, FightState.start_mark(i), Cfg.CORNER_WALK_MM)
	for i: int in 2:
		var f: FighterState = fighter(i)
		var picked: Dictionary = Cuts.treat(f, i, inputs[i] & ~f.prev_buttons)
		if not picked.is_empty():
			events.append(picked)
		f.prev_buttons = inputs[i]
		FaceBlood.treat(f)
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
		fighter(i).cut_focus = -1
	events.append({"type": "round_start", "round": state.round})
