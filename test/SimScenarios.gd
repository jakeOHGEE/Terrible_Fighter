## Fight-sim test scenarios. Each test_* function returns "" on success or an error message.
## Shared by the GUT suite (test/unit/test_fight_sim.gd) and the standalone runner
## (test/run_sim_tests.gd), so the tests also run on machines without GUT.
extends RefCounted

const Cfg := preload("res://sim/FightConfig.gd")
const MoveDB := preload("res://sim/MoveDB.gd")
const FightInput := preload("res://sim/FightInput.gd")
const FightSim := preload("res://sim/FightSim.gd")
const FightState := preload("res://sim/FightState.gd")
const FighterState := preload("res://sim/FighterState.gd")
const HeadMove := preload("res://sim/HeadMove.gd")
const SimRng := preload("res://sim/SimRng.gd")
const DummyAI := preload("res://sim/DummyAI.gd")
const CombatMath := preload("res://sim/CombatMath.gd")
const Cage := preload("res://sim/Cage.gd")
const Scoring := preload("res://sim/Scoring.gd")
const Reaction := preload("res://sim/Reaction.gd")
const Cuts := preload("res://sim/Cuts.gd")
const GuardCover := preload("res://sim/GuardCover.gd")
const FaceBlood := preload("res://sim/FaceBlood.gd")
const Balance := preload("res://sim/Balance.gd")


static func all_tests() -> Array[String]:
	var names: Array[String] = []
	for m: Dictionary in (load("res://test/SimScenarios.gd") as Script).get_script_method_list():
		var n: String = m["name"]
		if n.begins_with("test_"):
			names.append(n)
	names.sort()
	return names


# --------------------------------------------------------------------------- helpers

## New sim with the fighters facing each other `distance_mm` apart along the y axis.
static func make_sim(distance_mm: int) -> FightSim:
	var sim: FightSim = FightSim.new(777)
	sim.fighter(0).pos_x = 0
	sim.fighter(0).pos_y = distance_mm / 2
	sim.fighter(1).pos_x = 0
	sim.fighter(1).pos_y = -(distance_mm - distance_mm / 2)
	return sim


## Runs `frames` frames. p1/p2 are Dictionaries {frame_number: buttons}; missing frames = 0.
## A "press" is a button down on one frame and up on the next, because strikes trigger on press.
static func run(sim: FightSim, frames: int, p1: Dictionary, p2: Dictionary,
		hold1: int = 0, hold2: int = 0) -> Array[Dictionary]:
	var all_events: Array[Dictionary] = []
	for k: int in range(1, frames + 1):
		var b1: int = int(p1.get(k, 0)) | hold1
		var b2: int = int(p2.get(k, 0)) | hold2
		all_events.append_array(sim.step(b1, b2))
	return all_events


static func find(events: Array[Dictionary], type: String) -> Dictionary:
	for e: Dictionary in events:
		if e["type"] == type:
			return e
	return {}


static func count(events: Array[Dictionary], type: String) -> int:
	var n: int = 0
	for e: Dictionary in events:
		if e["type"] == type:
			n += 1
	return n


static func dist(sim: FightSim) -> int:
	var a: FighterState = sim.fighter(0)
	var b: FighterState = sim.fighter(1)
	var dx: int = b.pos_x - a.pos_x
	var dy: int = b.pos_y - a.pos_y
	return int(sqrt(float(dx * dx + dy * dy))) # floats are fine in tests, never in sim/


## Pseudo-random but reproducible button stream, roughly like a mashing player.
static func random_inputs(seed_value: int, frames: int) -> PackedInt64Array:
	var out: PackedInt64Array = PackedInt64Array()
	var s: int = seed_value
	var held: int = 0
	for _k: int in frames:
		s = SimRng.next(s)
		var r: int = s % 100
		if r < 10:
			held = 0
		elif r < 25:
			held = [FightInput.MOVE_FWD, FightInput.MOVE_BACK, FightInput.MOVE_LEFT,
				FightInput.MOVE_RIGHT, FightInput.BLOCK][s % 5]
		var b: int = held
		s = SimRng.next(s)
		if s % 100 < 9:
			b |= [FightInput.LEAD, FightInput.REAR, FightInput.KICK_LEAD, FightInput.KICK_REAR,
				FightInput.LEAD | FightInput.MOD_HOOK, FightInput.REAR | FightInput.MOD_BODY,
				FightInput.KICK_REAR | FightInput.MOD_CLOSE, FightInput.SLIP_LEFT,
				FightInput.SLIP_RIGHT, FightInput.DUCK, FightInput.SLIP_BACK,
				FightInput.PUSH_OFF_CHORD, FightInput.HIGH_TEEP_CHORD, FightInput.LEAD_KNEE_CHORD][(s >> 8) % 14]
		if s % 100 >= 70: # the right stick somewhere on its circle
			b |= FightInput.head_bits(s / 100 % 201 - 100, s / 40000 % 201 - 100)
		out.append(b)
	return out


# --------------------------------------------------------------------------- strikes

static func test_jab_hits_in_range() -> String:
	var sim: FightSim = make_sim(850)
	var ev: Array[Dictionary] = run(sim, 30, {1: FightInput.LEAD}, {})
	var hit: Dictionary = find(ev, "hit")
	if hit.is_empty():
		return "expected a hit event"
	if sim.fighter(1).hp_head != Cfg.MAX_HP_HEAD - 45:
		return "head hp should be %d, got %d" % [Cfg.MAX_HP_HEAD - 45, sim.fighter(1).hp_head]
	return ""


static func test_jab_whiffs_out_of_range() -> String:
	var sim: FightSim = make_sim(2000)
	var ev: Array[Dictionary] = run(sim, 30, {1: FightInput.LEAD}, {})
	if not find(ev, "hit").is_empty():
		return "jab should not reach 2 m"
	if find(ev, "whiff").is_empty():
		return "expected a whiff event"
	return ""


static func test_strike_costs_stamina() -> String:
	var sim: FightSim = make_sim(2000)
	sim.step(FightInput.REAR, 0)
	var expected: int = Cfg.MAX_STAMINA - int(MoveDB.get_move(MoveDB.CROSS)["stamina_cost"])
	if sim.fighter(0).stamina != expected:
		return "stamina should be %d after a cross, got %d" % [expected, sim.fighter(0).stamina]
	return ""


static func test_block_reduces_damage_and_guard() -> String:
	var sim: FightSim = make_sim(850)
	var ev: Array[Dictionary] = run(sim, 40, {2: FightInput.REAR}, {}, 0, FightInput.BLOCK)
	if find(ev, "blocked").is_empty():
		return "expected a blocked event"
	var f: FighterState = sim.fighter(1)
	if f.hp_head >= Cfg.MAX_HP_HEAD or f.hp_head < Cfg.MAX_HP_HEAD - 20:
		return "blocked cross should only chip (got head hp %d)" % f.hp_head
	if f.guard >= Cfg.MAX_GUARD:
		return "guard meter should drop"
	return ""


static func test_high_and_low_guard() -> String:
	# High guard (block) covers the head only; low guard (block + body modifier) covers body
	# and legs only. The wrong guard is a clean hit.
	var cases: Array = [
		[FightInput.LEAD, FightInput.BLOCK, true],
		[FightInput.LEAD, FightInput.BLOCK | FightInput.MOD_BODY, false],
		[FightInput.LEAD | FightInput.MOD_BODY, FightInput.BLOCK | FightInput.MOD_BODY, true],
		[FightInput.LEAD | FightInput.MOD_BODY, FightInput.BLOCK, false],
		[FightInput.KICK_REAR, FightInput.BLOCK | FightInput.MOD_BODY, true],
		[FightInput.KICK_REAR, FightInput.BLOCK, false],
	]
	for c: Array in cases:
		var sim: FightSim = make_sim(900)
		# Guard up well before the strike (a guard tapped just before it would check / catch).
		var ev: Array[Dictionary] = run(sim, 70, {20: int(c[0])}, {}, 0, int(c[1]))
		var was_blocked: bool = not find(ev, "blocked").is_empty() and find(ev, "hit").is_empty()
		if was_blocked != bool(c[2]):
			return "strike %d vs guard %d: blocked=%s, expected %s" % [int(c[0]), int(c[1]),
				str(was_blocked), str(c[2])]
		if not bool(c[2]) and String(find(ev, "hit").get("counter_kind", "")) != "around_guard":
			return "a shot around the guard should be flagged around_guard"
	return ""


## P2 holds `guard` from frame `guard_from`; P1 throws `strike` on frame 1. Returns the events.
static func _strike_vs_guard_tap(strike: int, guard: int, guard_from: int, dist: int = 1100) -> Array[Dictionary]:
	var sim: FightSim = make_sim(dist)
	var ev: Array[Dictionary] = []
	for k: int in range(1, 60):
		ev.append_array(sim.step(strike if k == 1 else 0, guard if k >= guard_from else 0))
	return ev


static func test_leg_check_hurts_the_kicker() -> String:
	var low: int = FightInput.BLOCK | FightInput.MOD_BODY
	var windup: int = int(MoveDB.get_move(MoveDB.REAR_LEG_KICK)["windup"])
	# Tapped just before it lands: checked.
	var ev: Array[Dictionary] = _strike_vs_guard_tap(FightInput.KICK_REAR, low, windup - 5)
	var c: Dictionary = find(ev, "checked")
	if c.is_empty():
		return "a low guard tapped 5 frames before the leg kick lands should check it"
	if int(c["damage"]) <= 0:
		return "the check should hurt the kicker's legs"
	# Raised long before: just a normal block.
	ev = _strike_vs_guard_tap(FightInput.KICK_REAR, low, 1)
	if not find(ev, "checked").is_empty():
		ev = _strike_vs_guard_tap(FightInput.KICK_REAR, low, 1)
	if not find(ev, "checked").is_empty() or find(ev, "blocked").is_empty():
		return "a low guard held from the start is a block, not a check"
	# A punch into a fighter standing on one leg for a check: one-leg counter.
	var sim: FightSim = make_sim(850)
	var ev2: Array[Dictionary] = []
	for k: int in range(1, 40):
		ev2.append_array(sim.step(FightInput.REAR if k == 1 else 0, low if k >= 6 else 0))
	if String(find(ev2, "hit").get("counter_kind", "")) != "one_leg":
		return "a cross into a raised shin should land as a one-leg counter"
	return ""


static func test_kick_catch() -> String:
	# All in the timing (owner, Dec 2026: no dice): the same tap does the same thing whatever the seed.
	var windup: int = int(MoveDB.get_move(MoveDB.BODY_KICK)["windup"])
	var catches: int = 0
	for tap: int in range(1, windup + 2):
		var got: Array[bool] = []
		for sd: int in [31, 62, 93]:
			var sim: FightSim = FightSim.new(sd)
			sim.fighter(0).pos_y = 550
			sim.fighter(1).pos_y = -550
			var ev: Array[Dictionary] = []
			for k: int in range(1, 40):
				ev.append_array(sim.step(FightInput.KICK_REAR | FightInput.MOD_BODY if k == 1 else 0,
					FightInput.BLOCK if k >= tap and k < 30 else 0))
			got.append(not find(ev, "caught").is_empty())
		if got[0] != got[1] or got[0] != got[2]:
			return "a guard tapped on frame %d catches it only some of the time" % tap
		if got[0]:
			catches += 1
			if tap < windup - 6:
				return "a guard up from frame %d is a block, not a catch" % tap
	if catches != Cfg.CATCH_WINDOW_FRAMES - Cfg.CATCH_FROM_FRAMES + 1:
		return "%d frames of the wind-up catch the kick" % catches
	# A caught kicker is stuck, and the catcher's punch lands as a one-leg counter and frees him.
	for seed2: int in range(1, 30):
		var sim2: FightSim = FightSim.new(seed2 * 31)
		sim2.fighter(0).pos_y = 550
		sim2.fighter(1).pos_y = -550
		var ev3: Array[Dictionary] = []
		var punched: bool = false
		for k: int in range(1, 70):
			var p2: int = FightInput.BLOCK if k >= windup - 3 and k < windup + 5 else 0
			if sim2.fighter(0).caught_leg > 0 and not punched and k > windup + 4:
				p2 = FightInput.REAR
				punched = true
			ev3.append_array(sim2.step(FightInput.LEAD if sim2.fighter(0).caught_leg > 0 else (FightInput.KICK_REAR | FightInput.MOD_BODY if k == 1 else 0), p2))
		if find(ev3, "caught").is_empty():
			continue
		var h: Dictionary = {}
		for e: Dictionary in ev3:
			if e["type"] == "hit" and int(e["attacker"]) == 1:
				h = e
		if h.is_empty():
			return "the catcher's punch should land on the caught kicker"
		if int(h.get("mult", 1000)) < Cfg.MULT_ONE_LEG:
			return "a punch on a caught kicker should land as a counter (x%d)" % int(h.get("mult", 1000))
		if sim2.fighter(0).caught_leg != 0:
			return "the punch should free the leg"
		var p1_strikes: int = 0
		for e2: Dictionary in ev3:
			if e2["type"] == "strike_start" and int(e2["fighter"]) == 0:
				p1_strikes += 1
		if p1_strikes > 1:
			return "a caught kicker can't throw anything (%d strikes)" % p1_strikes
		return ""
	return "setup: no catch happened in 29 tries"


static func test_inside_range_power() -> String:
	# Chest to chest, a jab is smothered and a hook digs in; at normal range both are normal.
	var close: Dictionary = find(_strike_vs_guard_tap(FightInput.LEAD, 0, 999, 660), "hit")
	var normal: Dictionary = find(_strike_vs_guard_tap(FightInput.LEAD, 0, 999, 900), "hit")
	if close.is_empty() or normal.is_empty():
		return "setup: jabs should land"
	if int(close["range_pm"]) >= 800 or int(close["damage"]) >= int(normal["damage"]):
		return "a jab chest to chest should be smothered (%d vs %d)" % [int(close["damage"]), int(normal["damage"])]
	var hook_close: Dictionary = find(_strike_vs_guard_tap(FightInput.LEAD | FightInput.MOD_HOOK, 0, 999, 660), "hit")
	if hook_close.is_empty() or int(hook_close["range_pm"]) <= 1000:
		return "a hook inside should dig in harder"
	var kick_close: Dictionary = find(_strike_vs_guard_tap(FightInput.KICK_REAR | FightInput.MOD_BODY, 0, 999, 700), "hit")
	if kick_close.is_empty() or int(kick_close["range_pm"]) >= 700:
		return "a body kick thrown chest to chest should be crowded"
	return ""


static func test_holding_a_slip_gets_found() -> String:
	# Hold the slip: the head stays out there long after a tapped one is back, and it costs stamina.
	var sim: FightSim = make_sim(850)
	run(sim, 3, {}, {})
	var st0: int = sim.fighter(1).stamina
	run(sim, 25, {}, {}, 0, FightInput.SLIP_RIGHT)
	var f: FighterState = sim.fighter(1)
	if not f.is_evading_now() or f.head_x < 950:
		return "a held slip should still be all the way out after 25 frames"
	# Out there a while he has been seen: it isn't a safe place to stay.
	var ev: Array[Dictionary] = run(sim, 14, {1: FightInput.LEAD}, {}, 0, FightInput.SLIP_RIGHT)
	var hit: Dictionary = find(ev, "hit")
	if hit.is_empty() or int(hit["mult"]) != Cfg.MULT_CAUGHT_SLIPPING:
		return "a jab should find a head that has been left in a slip"
	if f.stamina >= st0 - Cfg.EVADE_COST - Cfg.HEAD_HOLD_COST * 10:
		return "holding the slip should drain stamina (%d -> %d)" % [st0, f.stamina]
	run(sim, 45, {}, {})
	if f.head_zone != 0 or f.head_x != 0:
		return "letting go should bring the head back"
	return ""


static func test_guard_break_lasts_until_distance() -> String:
	var sim: FightSim = make_sim(850)
	var f: FighterState = sim.fighter(1)
	f.guard_broken = Cfg.GUARD_BREAK_FRAMES
	run(sim, Cfg.GUARD_BREAK_FRAMES + 30, {}, {})
	if f.guard_broken == 0:
		return "guard should stay broken while the opponent is close"
	# Walk away: it starts rebuilding once out of range.
	for k: int in 90:
		sim.step(0, FightInput.MOVE_BACK)
	if f.guard_broken != 0:
		return "guard should recover once out of range (dist %d)" % dist(sim)
	# And it can't last forever even when close.
	sim = make_sim(900)
	sim.fighter(1).guard_broken = Cfg.GUARD_BREAK_FRAMES
	run(sim, Cfg.GUARD_BREAK_MAX_FRAMES + 5, {}, {})
	if sim.fighter(1).guard_broken != 0:
		return "guard break should end after %d frames at most" % Cfg.GUARD_BREAK_MAX_FRAMES
	return ""


static func test_kicks_damage_legs_and_body() -> String:
	var sim: FightSim = make_sim(900)
	run(sim, 50, {1: FightInput.KICK_REAR}, {})
	if sim.fighter(1).hp_legs >= Cfg.MAX_HP_LEGS:
		return "leg kick should damage the legs"
	sim = make_sim(1100)
	run(sim, 50, {1: FightInput.TEEP_CHORD}, {})
	if sim.fighter(1).hp_body >= Cfg.MAX_HP_BODY:
		return "teep should damage the body"
	return ""


static func test_head_and_body_kicks() -> String:
	# LB+B = head kick (head), LT+B = body kick (body, drains stamina).
	var sim: FightSim = make_sim(1100)
	var ev: Array[Dictionary] = run(sim, 60, {1: FightInput.KICK_REAR | FightInput.MOD_HOOK}, {})
	var h: Dictionary = find(ev, "hit")
	if h.is_empty() or int(h["move"]) != MoveDB.HEAD_KICK or int(h["zone"]) != MoveDB.ZONE_HEAD:
		return "LB+B should land a head kick, got %s" % str(h)
	sim = make_sim(1100)
	var st0: int = sim.fighter(1).stamina
	ev = run(sim, 60, {1: FightInput.KICK_REAR | FightInput.MOD_BODY}, {})
	h = find(ev, "hit")
	if h.is_empty() or int(h["move"]) != MoveDB.BODY_KICK or int(h["zone"]) != MoveDB.ZONE_BODY:
		return "LT+B should land a body kick, got %s" % str(h)
	if sim.fighter(1).stamina >= st0:
		return "body kick should drain the defender's stamina"
	# The head kick is the biggest single shot in the game, and the slowest to wind up.
	var hk: Dictionary = MoveDB.get_move(MoveDB.HEAD_KICK)
	for id: int in MoveDB.COUNT:
		if id != MoveDB.HEAD_KICK and int(MoveDB.get_move(id)["damage"]) >= int(hk["damage"]):
			return "head kick should out-damage %s" % MoveDB.get_move(id)["name"]
		if id != MoveDB.HEAD_KICK and int(MoveDB.get_move(id)["windup"]) >= int(hk["windup"]):
			return "head kick should be the slowest wind-up"
	return ""


static func test_head_kick_blocked_by_high_guard_body_kick_by_low() -> String:
	var sim: FightSim = make_sim(1100)
	var ev: Array[Dictionary] = run(sim, 60, {1: FightInput.KICK_REAR | FightInput.MOD_HOOK}, {},
		0, FightInput.BLOCK)
	if find(ev, "blocked").is_empty():
		return "high guard should block the head kick"
	sim = make_sim(1100)
	ev = run(sim, 60, {1: FightInput.KICK_REAR | FightInput.MOD_BODY}, {},
		0, FightInput.BLOCK | FightInput.MOD_BODY)
	if find(ev, "blocked").is_empty():
		return "low guard should block the body kick"
	return ""


static func test_head_kick_too_close_becomes_body_kick() -> String:
	var sim: FightSim = make_sim(Cfg.HEAD_KICK_MIN_RANGE_MM - 150)
	var ev: Array[Dictionary] = run(sim, 60, {1: FightInput.KICK_REAR | FightInput.MOD_HOOK}, {})
	var st: Dictionary = find(ev, "strike_start")
	if int(st.get("move", -1)) != MoveDB.BODY_KICK or not bool(st.get("too_close", false)):
		return "a head kick from too close should come out as a body kick, got %s" % str(st)
	var h: Dictionary = find(ev, "hit")
	if h.is_empty() or int(h["zone"]) != MoveDB.ZONE_BODY:
		return "the converted kick should land to the body"
	# With room it stays a head kick.
	sim = make_sim(Cfg.HEAD_KICK_MIN_RANGE_MM + 150)
	ev = run(sim, 5, {1: FightInput.KICK_REAR | FightInput.MOD_HOOK}, {})
	if int(find(ev, "strike_start").get("move", -1)) != MoveDB.HEAD_KICK:
		return "with room it should stay a head kick"
	return ""


static func test_overwork_wears_down_max_stamina() -> String:
	# Normal use (above a quarter tank) costs nothing permanent.
	var sim: FightSim = make_sim(2500)
	run(sim, 20, {1: FightInput.REAR}, {})
	if sim.fighter(0).max_stamina != Cfg.MAX_STAMINA:
		return "a fresh cross must not touch max stamina (%d)" % sim.fighter(0).max_stamina
	# Throwing on fumes wears it down, and emptying the tank costs a little more.
	sim = make_sim(2500)
	var f: FighterState = sim.fighter(0)
	f.stamina = 600
	run(sim, 20, {1: FightInput.REAR}, {})
	var lost: int = Cfg.MAX_STAMINA - f.max_stamina
	var expected: int = 600 * Cfg.OVERWORK_LOSS_PERMILLE / 1000 + Cfg.OVERWORK_EMPTY_LOSS
	if absi(lost - expected) > 40:
		return "emptying a 600 tank should cost about %d max stamina, lost %d" % [expected, lost]
	# Phase 4: 2.5x the old lasting loss, but not over-tuned: gassing out ten times still costs
	# under half the tank.
	if lost * 10 > Cfg.MAX_STAMINA / 2:
		return "overwork is too punishing (%d per empty tank)" % lost
	return ""


static func test_hook_and_knee_land_from_normal_range() -> String:
	for btn: int in [FightInput.LEAD | FightInput.MOD_HOOK, FightInput.REAR_KNEE_CHORD]:
		var sim: FightSim = make_sim(900)
		var ev: Array[Dictionary] = run(sim, 40, {1: btn}, {})
		if find(ev, "hit").is_empty():
			return "button %d should land from 0.9 m thanks to its step-in" % btn
	return ""


static func test_guard_breaks_under_pressure() -> String:
	var sim: FightSim = make_sim(900)
	sim.fighter(1).guard = 100
	var ev: Array[Dictionary] = run(sim, 40, {1: FightInput.LEAD | FightInput.MOD_HOOK}, {},
		0, FightInput.BLOCK)
	if find(ev, "guard_break").is_empty():
		return "hook into a 100 guard should break it"
	if sim.fighter(1).guard_broken == 0 and sim.fighter(1).guard > Cfg.GUARD_REGEN * 40:
		return "guard should be broken"
	return ""


static func test_combo_cancel_on_hit() -> String:
	var sim: FightSim = make_sim(850)
	# Cross pressed just as the jab lands; it cancels the jab's recovery.
	var lands: int = int(MoveDB.get_move(MoveDB.JAB)["windup"]) + 2
	var ev: Array[Dictionary] = run(sim, 60, {1: FightInput.LEAD, lands: FightInput.REAR}, {})
	var cancelled: bool = false
	for e: Dictionary in ev:
		if e["type"] == "strike_start" and e["move"] == MoveDB.CROSS and e["cancel"]:
			cancelled = true
	if not cancelled:
		return "cross should cancel the jab's recovery"
	if count(ev, "hit") != 2:
		return "expected jab + cross to both land, got %d hits" % count(ev, "hit")
	return ""


static func test_whiff_cancels_later_than_hit() -> String:
	# Same jab -> cross, once landing (1000 mm) and once whiffing (2000 mm). The whiffed jab
	# may still flow into the cross (natural pair) but only later in its recovery.
	var starts: Array[int] = []
	for d: int in [850, 2000]:
		var sim: FightSim = make_sim(d)
		var at: int = -1
		for k: int in range(1, 60):
			var b: int = FightInput.LEAD if k == 1 else (FightInput.REAR if k == 4 else 0)
			for e: Dictionary in sim.step(b, 0):
				if e["type"] == "strike_start" and e["move"] == MoveDB.CROSS and at < 0:
					at = k
					if not bool(e["cancel"]):
						return "cross should cut into the jab (%d mm)" % d
		starts.append(at)
	if starts[0] < 0 or starts[1] <= starts[0]:
		return "whiffed jab should cut in later than a landed one (hit %d, whiff %d)" % starts
	return ""


static func test_awkward_pair_never_cuts_in() -> String:
	# Rear hand twice (cross -> cross) is awkward: the second waits for the first to finish
	# and winds up slower.
	var sim: FightSim = make_sim(850)
	var ev: Array[Dictionary] = run(sim, 80, {1: FightInput.REAR, 6: FightInput.REAR}, {})
	var second: Dictionary = {}
	for e: Dictionary in ev:
		if e["type"] == "strike_start" and e["move"] == MoveDB.CROSS:
			second = e
	if bool(second.get("cancel", true)):
		return "awkward follow-up must not cancel"
	if int(second.get("flow", -1)) != MoveDB.FLOW_AWKWARD:
		return "second cross should be an awkward chain, got %s" % str(second.get("flow"))
	return ""


## Frame on which the 3rd strike of a combination first becomes active.
static func _third_active_frame(moves: Array[int], buttons: Array[int]) -> int:
	var sim: FightSim = make_sim(900)
	var f: FighterState = sim.fighter(0)
	var started: int = 0
	var k_press: int = 1
	var pressed: int = 0
	for k: int in range(1, 200):
		var b: int = 0
		# Press each next button as soon as the previous strike has started (mash-style).
		if pressed < buttons.size() and k >= k_press:
			b = buttons[pressed]
			pressed += 1
			k_press = k + 2
		for e: Dictionary in sim.step(b, 0):
			if e["type"] == "strike_start":
				started += 1
		if started == 3 and f.move_id == moves[2] \
				and MoveDB.is_active(f.move_id, f.move_frame):
			return k
	return 9999


static func test_lead_kick_controls() -> String:
	var cases: Array = [
		[FightInput.KICK_LEAD, MoveDB.LEAD_LEG_KICK, "A"],
		[FightInput.KICK_LEAD | FightInput.MOD_BODY, MoveDB.LEAD_BODY_KICK, "LT + A"],
		[FightInput.KICK_LEAD | FightInput.MOD_HOOK, MoveDB.LEAD_HEAD_KICK, "LB + A"],
		[FightInput.KICK_LEAD | FightInput.MOD_CLOSE, MoveDB.LEAD_HIGH_TEEP, "RB + A"],
		[FightInput.TEEP_CHORD, MoveDB.TEEP, "LT + RB + A"],
	]
	for c: Array in cases:
		var sim: FightSim = make_sim(1300)
		run(sim, 2, {1: int(c[0])}, {})
		if sim.fighter(0).move_id != int(c[1]):
			return "%s should throw %s, got %d" % [c[2], MoveDB.get_move(int(c[1]))["name"],
				sim.fighter(0).move_id]
	# Holding LT and RB first, then pressing A, also teeps.
	var both: int = FightInput.MOD_BODY | FightInput.MOD_CLOSE
	var sim2: FightSim = make_sim(1300)
	run(sim2, 4, {1: both, 2: both, 3: FightInput.TEEP_CHORD}, {})
	if sim2.fighter(0).move_id != MoveDB.TEEP:
		return "holding LT + RB then pressing A should teep"
	# LT + RB without A throws nothing.
	var sim3: FightSim = make_sim(1300)
	run(sim3, 4, {1: both}, {})
	if sim3.fighter(0).move_id != MoveDB.NONE:
		return "LT + RB alone shouldn't throw anything"
	return ""


static func test_knees_from_the_guard() -> String:
	var rt: int = FightInput.BLOCK
	var cases: Array = [
		[rt, FightInput.KICK_LEAD, MoveDB.LEAD_KNEE, "RT held + A"], [rt, FightInput.KICK_REAR, MoveDB.REAR_KNEE, "RT held + B"],
		[0, FightInput.LEAD_KNEE_CHORD, MoveDB.LEAD_KNEE, "RT + A together"], [0, FightInput.REAR_KNEE_CHORD, MoveDB.REAR_KNEE, "RT + B together"],
		[rt | FightInput.MOD_BODY, FightInput.KICK_LEAD, MoveDB.LEAD_BODY_KICK, "low guard + A"],
		[rt | FightInput.MOD_BODY, FightInput.KICK_REAR, MoveDB.BODY_KICK, "low guard + B"],
		[0, FightInput.KICK_LEAD, MoveDB.LEAD_LEG_KICK, "A alone"], [0, FightInput.KICK_REAR, MoveDB.REAR_LEG_KICK, "B alone"],
	]
	for c: Array in cases:
		var sim: FightSim = make_sim(1000)
		for k: int in 12:
			sim.step(int(c[0]), 0)
		sim.step(int(c[0]) | int(c[1]), 0)
		if sim.fighter(0).move_id != int(c[2]):
			return "%s should throw %s, got %d" % [c[3], MoveDB.get_move(int(c[2]))["name"], sim.fighter(0).move_id]
	# The guard pressed after a kick has started is still a feint.
	var sim2: FightSim = make_sim(1000)
	run(sim2, 14, {1: FightInput.KICK_REAR, 5: FightInput.BLOCK}, {})
	if sim2.fighter(0).move_id != MoveDB.NONE or sim2.fighter(0).feint_lock == 0:
		return "RT after B should still feint the kick"
	return ""


static func test_both_knees_land_to_the_body() -> String:
	for chord: int in [FightInput.LEAD_KNEE_CHORD, FightInput.REAR_KNEE_CHORD]:
		var id: int = FightInput.strike_from(chord, chord)
		var m: Dictionary = MoveDB.get_move(id)
		var reach: int = int(m["range_mm"]) + int(m["lunge_mm"])
		for dist: int in [650, 800, reach - 20, reach + 60]:
			var sim: FightSim = make_sim(dist)
			var hp: int = sim.fighter(1).hp_body
			var gas: int = sim.fighter(1).stamina
			var ev: Array[Dictionary] = run(sim, 30, {1: chord}, {})
			var hit: Dictionary = find(ev, "hit")
			if dist > reach:
				if not hit.is_empty():
					return "%s should fall short at %d mm" % [m["name"], dist]
				continue
			if hit.is_empty() or int(hit["zone"]) != MoveDB.ZONE_BODY or sim.fighter(1).hp_body >= hp:
				return "%s should land to the body at %d mm" % [m["name"], dist]
			if sim.fighter(1).stamina >= gas:
				return "%s should take his wind" % m["name"]
		# The low guard stops it, the high guard doesn't.
		for g: Array in [[FightInput.BLOCK, "hit"], [FightInput.BLOCK | FightInput.MOD_BODY, "blocked"]]:
			var sim3: FightSim = make_sim(800)
			var ev3: Array[Dictionary] = []
			for k: int in 30:
				ev3.append_array(sim3.step(chord if k == 5 else 0, int(g[0])))
			if find(ev3, g[1]).is_empty():
				return "%s into guard %d should be %s" % [m["name"], g[0], g[1]]
		if not MoveDB.is_knee(id) or MoveDB.is_punch(id) or MoveDB.is_catchable(id):
			return "%s is no punch and can't be caught" % m["name"]
	# The lead knee is the quick one, the rear knee the heavy one.
	var l: Dictionary = MoveDB.get_move(MoveDB.LEAD_KNEE)
	var r: Dictionary = MoveDB.get_move(MoveDB.REAR_KNEE)
	for key: String in ["windup", "recovery", "damage", "stamina_cost", "guard_damage"]:
		if int(l[key]) >= int(r[key]):
			return "lead knee should have less %s than the rear knee" % key
	if MoveDB.flow(MoveDB.CROSS, MoveDB.LEAD_KNEE) != MoveDB.FLOW_NATURAL or MoveDB.flow(MoveDB.JAB, MoveDB.REAR_KNEE) != MoveDB.FLOW_NATURAL:
		return "a hand into the opposite knee should flow"
	return ""


static func test_lead_kicks_land() -> String:
	var zones: Dictionary = {FightInput.KICK_LEAD: "hp_legs", FightInput.KICK_LEAD | FightInput.MOD_BODY: "hp_body",
		FightInput.KICK_LEAD | FightInput.MOD_HOOK: "hp_head"}
	for b: int in zones:
		var sim: FightSim = make_sim(1100)
		var d: FighterState = sim.fighter(1)
		var before: int = int(d.get(zones[b]))
		var ev: Array[Dictionary] = run(sim, 60, {1: b}, {})
		if find(ev, "hit").is_empty() or int(d.get(zones[b])) >= before:
			return "lead kick (%d) should land on %s" % [b, zones[b]]
	# Too close for the lead head kick: it comes out as the lead body kick.
	var close: FightSim = make_sim(700)
	run(close, 3, {1: FightInput.KICK_LEAD | FightInput.MOD_HOOK}, {})
	if close.fighter(0).move_id != MoveDB.LEAD_BODY_KICK:
		return "a lead head kick from too close should become a lead body kick"
	return ""


static func test_punch_into_kick_flows() -> String:
	# Cross -> lead leg kick and hook -> rear leg kick roll in faster than the same kick after
	# a kick (the leg has to land first), and as fast as the punch -> punch version.
	var pk: int = _third_active_frame([MoveDB.JAB, MoveDB.CROSS, MoveDB.LEAD_LEG_KICK],
		[FightInput.LEAD, FightInput.REAR, FightInput.KICK_LEAD])
	var kk: int = _third_active_frame([MoveDB.JAB, MoveDB.REAR_LEG_KICK, MoveDB.LEAD_LEG_KICK],
		[FightInput.LEAD, FightInput.KICK_REAR, FightInput.KICK_LEAD])
	var hk: int = _third_active_frame([MoveDB.JAB, MoveDB.LEAD_HOOK, MoveDB.REAR_LEG_KICK],
		[FightInput.LEAD, FightInput.LEAD | FightInput.MOD_HOOK, FightInput.KICK_REAR])
	if pk >= 9999 or hk >= 9999:
		return "punch -> kick combos didn't complete (%d, %d)" % [pk, hk]
	if kk < 9999 and pk >= kk:
		return "cross -> kick should be quicker than kick -> kick (%d vs %d)" % [pk, kk]
	return ""


static func test_head_recovers_faster() -> String:
	var sim: FightSim = make_sim(3000)
	var f: FighterState = sim.fighter(0)
	f.hp_head = 200; f.hp_body = 200
	f.regen_delay = Cfg.HP_REGEN_DELAY_FRAMES
	f.head_regen_delay = Cfg.HEAD_REGEN_DELAY_FRAMES
	run(sim, Cfg.HP_REGEN_DELAY_FRAMES + 60, {}, {})
	if f.hp_head - 200 < (f.hp_body - 200) * 3 / 2:
		return "temporary head damage should come back faster than body (+%d vs +%d)" % [
			f.hp_head - 200, f.hp_body - 200]
	return ""


static func test_natural_combo_flows_faster() -> String:
	# The handoff's example: jab -> cross -> teep should land its third strike sooner than
	# teep -> cross -> teep (starting from a kick, the leg has to land first).
	var natural: int = _third_active_frame([MoveDB.JAB, MoveDB.CROSS, MoveDB.TEEP],
		[FightInput.LEAD, FightInput.REAR, FightInput.TEEP_CHORD])
	var clunky: int = _third_active_frame([MoveDB.TEEP, MoveDB.CROSS, MoveDB.TEEP],
		[FightInput.TEEP_CHORD, FightInput.REAR, FightInput.TEEP_CHORD])
	if natural >= 9999 or clunky >= 9999:
		return "combination didn't complete (natural %d, clunky %d)" % [natural, clunky]
	if natural >= clunky:
		return "jab-cross-teep (%d) should be faster than teep-cross-teep (%d)" % [natural, clunky]
	return ""


static func test_queued_press_expires() -> String:
	# A jab pressed early in a whiffed head kick can't cut in (whiff + kick) and the kick's
	# recovery is longer than the queue limit, so it is dropped instead of firing much later.
	var sim: FightSim = make_sim(2600)
	var ev: Array[Dictionary] = run(sim, 90, {1: FightInput.KICK_REAR | FightInput.MOD_HOOK, 5: FightInput.LEAD}, {})
	if count(ev, "strike_start") != 1:
		return "the stale jab should have been dropped (%d strikes started)" % count(ev, "strike_start")
	return ""


static func test_jab_hook_is_natural() -> String:
	if MoveDB.flow(MoveDB.JAB, MoveDB.LEAD_HOOK) != MoveDB.FLOW_NATURAL:
		return "jab -> lead hook should be a natural combination"
	if MoveDB.flow(MoveDB.LEAD_HOOK, MoveDB.JAB) != MoveDB.FLOW_OK:
		return "hook -> jab should stay ok (same hand)"
	return ""


static func test_early_press_is_queued() -> String:
	# Pressing the cross during the jab's wind-up (long before the old 8-frame buffer) still
	# comes out as a combination.
	var sim: FightSim = make_sim(850)
	var ev: Array[Dictionary] = run(sim, 70, {1: FightInput.LEAD, 3: FightInput.REAR}, {})
	if count(ev, "strike_start") != 2:
		return "early cross should be queued, got %d strikes" % count(ev, "strike_start")
	if count(ev, "hit") != 2:
		return "jab and cross should both land, got %d" % count(ev, "hit")
	var last: Dictionary = {}
	for e: Dictionary in ev:
		if e["type"] == "hit":
			last = e
	if int(last.get("chain_hits", 0)) != 2:
		return "second hit should count as a 2-hit combo, got %s" % str(last.get("chain_hits"))
	return ""


static func test_input_buffer() -> String:
	var sim: FightSim = make_sim(2000)
	# Cross pressed 5 frames before the jab ends should still come out.
	var press: int = MoveDB.total_frames(MoveDB.JAB) - 5
	var ev: Array[Dictionary] = run(sim, 60, {1: FightInput.LEAD, press: FightInput.REAR}, {})
	if count(ev, "strike_start") != 2:
		return "buffered cross should start after the jab"
	return ""


# --------------------------------------------------------------------------- defence

static func test_slip_evades_and_opens_counter() -> String:
	var sim: FightSim = make_sim(850)
	var ev: Array[Dictionary] = run(sim, 20, {1: FightInput.LEAD}, {3: FightInput.SLIP_RIGHT})
	if find(ev, "evaded").is_empty():
		return "slip should evade the jab"
	if sim.fighter(1).hp_head != Cfg.MAX_HP_HEAD:
		return "slipped jab must do no damage"
	if sim.fighter(1).counter_window <= 0:
		return "slip should open a counter window"
	# Counter with a cross right away.
	ev = run(sim, 20, {}, {1: FightInput.REAR})
	var hit: Dictionary = find(ev, "hit")
	if hit.is_empty() or not hit["counter"]:
		return "counter cross should land as a counter"
	if int(hit["damage"]) <= 85:
		return "counter should do more than base 85 damage (got %d)" % int(hit["damage"])
	return ""


static func test_duck_does_not_avoid_body_shots() -> String:
	var sim: FightSim = make_sim(850)
	var ev: Array[Dictionary] = run(sim, 25,
		{1: FightInput.LEAD | FightInput.MOD_BODY}, {3: FightInput.DUCK})
	if find(ev, "hit").is_empty():
		return "ducking must not avoid a body jab"
	return ""


static func test_caught_mid_strike_multiplier() -> String:
	var sim: FightSim = make_sim(850)
	# P2 throws a cross; P1's faster jab lands during its windup.
	var ev: Array[Dictionary] = run(sim, 12, {1: FightInput.LEAD}, {1: FightInput.REAR})
	var hit: Dictionary = find(ev, "hit")
	if hit.is_empty() or int(hit["attacker"]) != 0:
		return "jab should land first"
	if int(hit["mult"]) != Cfg.MULT_CAUGHT_MID_STRIKE:
		return "expected caught-mid-strike multiplier, got %d" % int(hit["mult"])
	return ""


static func test_one_leg_counter() -> String:
	# Any strike landing while they're kicking catches them on one leg.
	var sim: FightSim = make_sim(850)
	var ev: Array[Dictionary] = run(sim, 12, {1: FightInput.LEAD}, {1: FightInput.KICK_REAR})
	var hit: Dictionary = find(ev, "hit")
	if hit.is_empty() or int(hit["attacker"]) != 0:
		return "jab should land first"
	if int(hit["mult"]) != Cfg.MULT_ONE_LEG or String(hit["counter_kind"]) != "one_leg":
		return "expected one-leg counter, got x%d %s" % [int(hit["mult"]), hit["counter_kind"]]
	return ""


static func test_body_shot_catches_head_movement() -> String:
	# Slipping takes the head away, not the body: a body jab lands during the slip at x1.5.
	var sim: FightSim = make_sim(850)
	var ev: Array[Dictionary] = run(sim, 20, {1: FightInput.LEAD | FightInput.MOD_BODY},
		{3: FightInput.SLIP_RIGHT})
	var hit: Dictionary = find(ev, "hit")
	if hit.is_empty():
		return "body jab should land on a slipping fighter"
	if String(hit["counter_kind"]) != "caught_moving" or int(hit["mult"]) != Cfg.MULT_CAUGHT_MOVING:
		return "expected caught-moving x1.5, got x%d %s" % [int(hit["mult"]), hit["counter_kind"]]
	return ""


static func test_teep_stops_pressure() -> String:
	# P2 walks forward into P1's teep: counter, and their forward momentum is killed.
	var sim: FightSim = make_sim(1700)
	var ev: Array[Dictionary] = []
	for k: int in range(1, 40):
		var b1: int = FightInput.TEEP_CHORD if k == 10 else 0
		ev.append_array(sim.step(b1, FightInput.MOVE_FWD if k < 30 else 0))
		var h: Dictionary = find(ev, "hit")
		if not h.is_empty():
			if String(h["counter_kind"]) != "stopped":
				return "teep into a walking opponent should be a 'stopped' counter, got '%s'" % h["counter_kind"]
			if sim.fighter(1).vel_fwd > 0:
				return "teep should kill forward momentum (vel %d)" % sim.fighter(1).vel_fwd
			return ""
	return "teep never landed"


static func _teep_push(walk_frames: int, start: int, chord: int = FightInput.TEEP_CHORD) -> int:
	var sim: FightSim = make_sim(start)
	var y0: int = 0
	for k: int in range(1, walk_frames + 60):
		var b1: int = FightInput.MOVE_FWD if k <= walk_frames else 0
		if k == walk_frames + 1:
			b1 = chord
			y0 = sim.fighter(1).pos_y
		sim.step(b1, 0)
	return absi(sim.fighter(1).pos_y - y0)


## Walks in for `walk_frames`, then throws `chord`; returns [events, sim].
static func _walk_then(walk_frames: int, start: int, chord: int, frames_after: int = 60) -> Array:
	var sim: FightSim = make_sim(start)
	var ev: Array[Dictionary] = []
	for k: int in range(1, walk_frames + frames_after):
		var b1: int = FightInput.MOVE_FWD if k <= walk_frames else 0
		if k == walk_frames + 1:
			b1 = chord
		ev.append_array(sim.step(b1, 0))
	return [ev, sim]


static func test_rear_teep_controls() -> String:
	var sim: FightSim = make_sim(1300)
	run(sim, 2, {1: FightInput.REAR_TEEP_CHORD}, {})
	if sim.fighter(0).move_id != MoveDB.REAR_TEEP:
		return "LT + RB + B should throw the rear teep, got %d" % sim.fighter(0).move_id
	# RB + B alone is the high one.
	sim = make_sim(1300)
	run(sim, 2, {1: FightInput.KICK_REAR | FightInput.MOD_CLOSE}, {})
	if sim.fighter(0).move_id != MoveDB.REAR_HIGH_TEEP:
		return "RB + B should be the right high teep"
	# Holding LT and RB first, then pressing B, also rear-teeps.
	var both: int = FightInput.MOD_BODY | FightInput.MOD_CLOSE
	sim = make_sim(1300)
	run(sim, 4, {1: both, 2: both, 3: FightInput.REAR_TEEP_CHORD}, {})
	if sim.fighter(0).move_id != MoveDB.REAR_TEEP:
		return "holding LT + RB then pressing B should rear-teep"
	if MoveDB.flow(MoveDB.JAB, MoveDB.REAR_TEEP) != MoveDB.FLOW_NATURAL:
		return "jab -> rear teep should be a natural pair (hand into the other-side leg)"
	return ""


static func test_rear_teep_pushes_harder_but_slower() -> String:
	var sim: FightSim = make_sim(1100)
	var ev: Array[Dictionary] = run(sim, 60, {1: FightInput.REAR_TEEP_CHORD}, {})
	if find(ev, "hit").is_empty() or sim.fighter(1).hp_body >= Cfg.MAX_HP_BODY:
		return "a standing rear teep at 1.1 m should land on the body"
	var lead: int = _teep_push(0, 1100)
	var rear: int = _teep_push(0, 1100, FightInput.REAR_TEEP_CHORD)
	if rear <= lead:
		return "the rear teep should push further than the lead teep (%d vs %d mm)" % [rear, lead]
	if int(MoveDB.get_move(MoveDB.REAR_TEEP)["windup"]) <= int(MoveDB.get_move(MoveDB.TEEP)["windup"]):
		return "the rear teep should be slower to come out than the lead teep"
	if not MoveDB.is_catchable(MoveDB.REAR_TEEP):
		return "the rear teep should be catchable like the lead teep"
	return ""


static func test_momentum_teep() -> String:
	# Standing: a normal teep. Walking in: a momentum teep that shoves much further.
	var stand: Array = _walk_then(0, 1100, FightInput.TEEP_CHORD)
	var h0: Dictionary = find(stand[0], "hit")
	if h0.is_empty() or bool(h0["surge"]):
		return "a standing teep should land and not be a momentum teep"
	var walk: Array = _walk_then(14, 1450, FightInput.TEEP_CHORD)
	var h1: Dictionary = find(walk[0], "hit")
	if h1.is_empty() or not bool(h1["surge"]):
		return "a teep thrown walking in should land as a momentum teep"
	var standing: int = _teep_push(0, 1100)
	var surging: int = _teep_push(14, 1450)
	if surging < standing * 3 / 2:
		return "a momentum teep should push at least 1.5x a standing one (%d vs %d mm)" % [surging, standing]
	if surging > standing * 23 / 10:
		return "a momentum teep should stay under 2.3x a standing one (%d vs %d mm)" % [surging, standing]
	# Same top shove off either leg (the cap), and it works off the rear leg too.
	var rear_surge: Array = _walk_then(14, 1500, FightInput.REAR_TEEP_CHORD)
	var h2: Dictionary = find(rear_surge[0], "hit")
	if h2.is_empty() or not bool(h2["surge"]):
		return "a rear teep thrown walking in should also be a momentum teep"
	var rear_push: int = _teep_push(14, 1500, FightInput.REAR_TEEP_CHORD)
	if rear_push > surging * 1150 / 1000:
		return "the rear momentum teep should top out near the lead one (%d vs %d mm)" % [rear_push, surging]
	return ""


## Distance at which a teep thrown from `start` (after walking in) landed, or 0. `wc` = the kicker's weight.
static func _teep_lands_at(walk: int, start: int, chord: int, wc: int = 1) -> int:
	var sim: FightSim = make_sim(start)
	sim.fighter(0).weight_class = wc
	for k: int in range(1, walk + 60):
		var d: int = absi(sim.fighter(0).pos_y - sim.fighter(1).pos_y)
		var ev: Array[Dictionary] = sim.step(FightInput.MOVE_FWD if k <= walk else (chord if k == walk + 1 else 0), 0)
		if not find(ev, "hit").is_empty():
			return d
	return 0


static func test_momentum_teep_reaches_out() -> String:
	# Thrown walking in it lands from as far as the drawn leg goes; standing still nothing has changed.
	for leg: Array in [[FightInput.TEEP_CHORD, MoveDB.TEEP, 0], [FightInput.REAR_TEEP_CHORD, MoveDB.REAR_TEEP, 1]]:
		var plain: int = int(MoveDB.get_move(leg[1])["range_mm"])
		if _teep_lands_at(0, plain, leg[0]) == 0 or _teep_lands_at(0, plain + 10, leg[0]) != 0:
			return "a standing teep should land from %d mm and no further" % plain
		for wc: int in 3:
			var reach: int = plain + int(Cfg.MOMENTUM_TEEP_REACH_MM[leg[2]][wc])
			var furthest: int = 0
			for start: int in range(reach + 200, reach + 700, 5):
				furthest = maxi(furthest, _teep_lands_at(14, start, leg[0], wc))
			if furthest > reach + Cfg.WALK_FWD_MM or furthest < reach - 10:
				return "a momentum teep (weight %d) should land from %d mm, not %d" % [wc, reach, furthest]
	# (A light man's legs are shorter; the right hip turns through, so the right foot gets further.)
	if int(Cfg.MOMENTUM_TEEP_REACH_MM[0][0]) >= int(Cfg.MOMENTUM_TEEP_REACH_MM[0][1]) or int(Cfg.MOMENTUM_TEEP_REACH_MM[1][1]) <= int(Cfg.MOMENTUM_TEEP_REACH_MM[0][1]):
		return "Light should reach less than Middle, the left leg less than the right"
	return ""

## The CPU knows it: walking in it throws the push kick from beyond a standing one's reach, and that lands.
static func test_cpu_uses_the_momentum_teeps_reach() -> String:
	for leg: Array in [[FightInput.TEEP_CHORD, MoveDB.TEEP], [FightInput.REAR_TEEP_CHORD, MoveDB.REAR_TEEP]]:
		for wc: int in 3:
			var sim: FightSim = make_sim(1750)
			var ai: DummyAI = DummyAI.new(5)
			var f: FighterState = sim.fighter(1)
			f.weight_class = wc
			ai._start_plan([leg[0]], 150)
			ai._idle = 400
			var from: int = 0
			var ev: Array[Dictionary] = []
			for k: int in 90:
				ev.append_array(sim.step(0, ai.think(sim.state, 1, DummyAI.MODE_SPAR)))
				if from == 0 and f.move_id == int(leg[1]):
					from = CombatMath.isqrt(CombatMath.dist_sq(f.pos_x, f.pos_y, sim.fighter(0).pos_x, sim.fighter(0).pos_y))
			var plain: int = int(MoveDB.get_move(leg[1])["range_mm"])
			if from <= plain:
				return "weight %d: threw the walking %s from %d mm, a standing one reaches %d" % [wc, MoveDB.get_move(leg[1])["name"], from, plain]
			if find(ev, "hit").is_empty():
				return "weight %d: the %s it threw from %d mm missed" % [wc, MoveDB.get_move(leg[1])["name"], from]
	return ""


static func test_momentum_teep_with_the_buttons_held() -> String:
	# LT and RB go down before the button: they cost him no speed, it is a momentum teep all the same.
	var plain: int = _teep_push(14, 1450)
	for early: int in [3, 8, 20]:
		var sim: FightSim = make_sim(1450 + early * 14)
		var ev: Array[Dictionary] = []
		for k: int in range(1, 75 + early):
			var mods: int = FightInput.MOD_BODY | FightInput.MOD_CLOSE
			var b: int = FightInput.MOVE_FWD | (mods if k > 14 else 0)
			if k == 15 + early:
				b = FightInput.TEEP_CHORD
			elif k > 15 + early:
				b = 0
			ev.append_array(sim.step(b, 0))
		var h: Dictionary = find(ev, "hit")
		if h.is_empty() or not bool(h["surge"]):
			return "walking in, LT + RB held %d frames before A: should be a momentum teep" % early
	# Standing still or backing up there is no walk behind it.
	for hold: int in [0, FightInput.MOVE_BACK]:
		var sim2: FightSim = make_sim(1100)
		for k: int in 12:
			sim2.step(hold | FightInput.MOD_BODY | FightInput.MOD_CLOSE, 0)
		sim2.step(hold | FightInput.TEEP_CHORD, 0)
		if sim2.fighter(0).move_id != MoveDB.TEEP or sim2.fighter(0).move_surge != 0:
			return "standing or backing up it is a normal teep"
	return "" if plain > 0 else "setup: the walking teep should push"


static func test_momentum_teep_costs_and_overruns() -> String:
	# Costs more stamina than a standing teep.
	var a: FightSim = make_sim(3000)
	var s0: int = a.fighter(0).stamina
	run(a, 2, {1: FightInput.TEEP_CHORD}, {})
	var stand_cost: int = s0 - a.fighter(0).stamina
	var bsim: FightSim = make_sim(3000)
	run(bsim, 14, {}, {}, FightInput.MOVE_FWD)
	var s1: int = bsim.fighter(0).stamina
	bsim.step(FightInput.TEEP_CHORD, 0)
	if bsim.fighter(0).move_surge != 1:
		return "setup: walking teep should be a momentum teep"
	var walk_cost: int = s1 - bsim.fighter(0).stamina
	if walk_cost <= stand_cost:
		return "a momentum teep should cost more stamina (%d vs %d)" % [walk_cost, stand_cost]
	# Missing it with the body behind it: a short stumble once the leg lands.
	var miss: Array = _walk_then(14, 3000, FightInput.TEEP_CHORD, 60)
	if find(miss[0], "whiff").is_empty():
		return "setup: the teep from 3 m should whiff"
	if find(miss[0], "stumble").is_empty():
		return "a missed momentum teep should stumble"
	var still_miss: Array = _walk_then(0, 3000, FightInput.TEEP_CHORD, 60)
	if not find(still_miss[0], "stumble").is_empty():
		return "a missed standing teep shouldn't stumble"
	return ""


static func test_teep_push_grows_with_momentum() -> String:
	var standing: int = _teep_push(0, 1100)
	var stepping: int = _teep_push(14, 1450)
	if stepping <= standing * 1200 / 1000:
		return "a stepping teep should push clearly further (%d mm vs %d mm standing)" % [stepping, standing]
	return ""


static func _jab_damage(hold: int) -> int:
	var sim: FightSim = make_sim(850)
	var ev: Array[Dictionary] = []
	for k: int in range(1, 60):
		ev.append_array(sim.step((FightInput.LEAD if k == 30 else 0) | (hold if k < 30 else 0), 0))
	var hit: Dictionary = find(ev, "hit")
	return int(hit.get("damage", 0))


static func test_planted_feet_hit_harder() -> String:
	var planted: int = _jab_damage(0)
	var drifting: int = _jab_damage(FightInput.MOVE_RIGHT)
	if planted <= drifting:
		return "jab off planted feet (%d) should beat one thrown while drifting (%d)" % [planted, drifting]
	return ""


## Holds `hold` for 25 frames, then presses `strike` (still holding `hold2` from then on) and
## returns how far P1 travelled (mm along y, + = toward P2) over the strike's next 20 frames.
static func _travel_during(strike: int, hold: int, hold2: int) -> int:
	var sim: FightSim = make_sim(3000)
	for k: int in 25:
		sim.step(hold, 0)
	sim.step(strike | hold2, 0)
	var y0: int = sim.fighter(0).pos_y
	for k: int in 20:
		sim.step(hold2, 0)
	return y0 - sim.fighter(0).pos_y


static func test_punches_keep_the_feet_moving() -> String:
	var fwd: int = FightInput.MOVE_FWD
	var walking: int = _travel_during(FightInput.REAR, fwd, fwd)
	var plain: int = _travel_during(0, fwd, fwd) # just walking, for scale
	if walking < plain * 45 / 100 or walking > plain * 75 / 100:
		return "walking through a cross should go ~60%% of walking speed (%d vs %d mm)" % [walking, plain]
	var still: int = _travel_during(FightInput.REAR, 0, 0)
	if still != 0: # (his body goes in over them instead: test_a_planted_strike_stays_where_it_is)
		return "a cross from a standstill shouldn't move the feet (%d mm)" % still
	var stops: int = _travel_during(FightInput.REAR, fwd, 0)
	if stops >= walking / 2:
		return "letting go of the stick during a punch should plant the feet (%d vs %d mm)" % [stops, walking]
	var kick: int = _travel_during(FightInput.KICK_REAR, fwd, fwd)
	if kick >= walking / 2:
		return "kicks should still plant (%d mm vs %d punching)" % [kick, walking]
	# Change direction mid-punch: the stick steers.
	var sim: FightSim = make_sim(3000)
	for k: int in 20:
		sim.step(FightInput.MOVE_LEFT, 0)
	sim.step(FightInput.REAR | FightInput.MOVE_RIGHT, 0)
	var x0: int = sim.fighter(0).pos_x
	for k: int in 20:
		sim.step(FightInput.MOVE_RIGHT, 0)
	var x1: int = sim.fighter(0).pos_x
	var sim2: FightSim = make_sim(3000)
	for k: int in 20:
		sim2.step(FightInput.MOVE_LEFT, 0)
	sim2.step(FightInput.REAR | FightInput.MOVE_LEFT, 0)
	var x2: int = sim2.fighter(0).pos_x
	for k: int in 20:
		sim2.step(FightInput.MOVE_LEFT, 0)
	if signi(x1 - x0) == signi(sim2.fighter(0).pos_x - x2) or x1 == x0:
		return "turning the stick during a punch should change direction (%d vs %d)" % [x1 - x0, sim2.fighter(0).pos_x - x2]
	return ""


const EVERY_STRIKE: Array = [FightInput.LEAD, FightInput.REAR, FightInput.LEAD | FightInput.MOD_BODY, FightInput.REAR | FightInput.MOD_BODY,
	FightInput.LEAD | FightInput.MOD_HOOK, FightInput.REAR | FightInput.MOD_HOOK, FightInput.LEAD | FightInput.MOD_CLOSE, FightInput.REAR | FightInput.MOD_CLOSE,
	FightInput.KICK_LEAD, FightInput.KICK_REAR, FightInput.KICK_LEAD | FightInput.MOD_BODY, FightInput.KICK_REAR | FightInput.MOD_BODY,
	FightInput.KICK_LEAD | FightInput.MOD_HOOK, FightInput.KICK_REAR | FightInput.MOD_HOOK, FightInput.TEEP_CHORD, FightInput.REAR_TEEP_CHORD,
	FightInput.LEAD_KNEE_CHORD, FightInput.REAR_KNEE_CHORD]


## Board item 54: thrown from planted feet no strike takes him anywhere, alone or in a combination, hit or miss; and it still lands
## from exactly as far as its range and its step-in say.
static func test_a_planted_strike_stays_where_it_is() -> String:
	for press: int in EVERY_STRIKE:
		var id: int = FightInput.strike_from(press, press)
		var m: Dictionary = MoveDB.get_move(id)
		var reach: int = int(m["range_mm"]) + int(m["lunge_mm"])
		for dist: int in [reach - 60, 2400]:
			var sim: FightSim = make_sim(dist)
			var y0: int = sim.fighter(0).pos_y
			var seen: bool = false
			for k: int in range(1, 60):
				sim.step(press if k == 3 else 0, 0)
				seen = seen or sim.fighter(0).move_id == id
				if sim.fighter(0).pos_y != y0 or sim.fighter(0).pos_x != 0:
					return "a planted %s moved him %d mm" % [m["name"], y0 - sim.fighter(0).pos_y]
			if not seen:
				return "%s didn't come out" % m["name"]
		var furthest: int = 0
		for d: int in range(reach - 40, reach + 30, 2):
			if not find(run(make_sim(d), 40, {1: press}, {}), "hit").is_empty():
				furthest = d
		if furthest > reach or furthest < reach - 16: # (whole millimetres a tick: a step-in may come out a little short)
			return "a planted %s should land from %d mm, not %d" % [m["name"], reach, furthest]
	# One after the other, buttons mashed.
	for combo: Array in [[FightInput.LEAD, FightInput.REAR, FightInput.LEAD | FightInput.MOD_HOOK], [FightInput.REAR, FightInput.LEAD | FightInput.MOD_CLOSE, FightInput.REAR | FightInput.MOD_HOOK],
			[FightInput.KICK_REAR, FightInput.KICK_REAR, FightInput.KICK_LEAD], [FightInput.LEAD, FightInput.REAR, FightInput.KICK_LEAD]]:
		for dist: int in [900, 2400]:
			var sim2: FightSim = make_sim(dist)
			var at: int = sim2.fighter(0).pos_y
			for k: int in 120:
				sim2.step(int(combo[(k / 14) % combo.size()]) if k % 14 < 3 else 0, 0)
				if sim2.fighter(0).pos_y != at:
					return "a planted combination %s moved him %d mm by tick %d" % [str(combo), at - sim2.fighter(0).pos_y, k]
	return ""


## The same strikes thrown walking forward take the walk with them: punches and momentum teeps go on through, a round kick finishes its step.
static func test_a_walking_strike_carries_the_walk() -> String:
	var fwd: int = FightInput.MOVE_FWD
	var plain: int = _travel_during(0, fwd, fwd)
	for press: int in EVERY_STRIKE:
		var m: Dictionary = MoveDB.get_move(FightInput.strike_from(press, press))
		var gone: int = _travel_during(press, fwd, fwd)
		if gone < 60:
			return "%s thrown walking in should carry on forward (%d mm)" % [m["name"], gone]
		if gone > plain + int(m["lunge_mm"]):
			return "%s should not go further than walking there (%d vs %d mm)" % [m["name"], gone, plain]
	# A momentum teep glides, stick let go or not: forward on every tick until it is out, never faster than a punch walks.
	for chord: int in [FightInput.TEEP_CHORD, FightInput.REAR_TEEP_CHORD]:
		var m2: Dictionary = MoveDB.get_move(FightInput.strike_from(chord, chord))
		var sim: FightSim = make_sim(3000)
		for k: int in 25:
			sim.step(fwd, 0)
		sim.step(chord, 0)
		for k: int in int(m2["windup"]):
			var y0: int = sim.fighter(0).pos_y
			sim.step(0, 0)
			var step: int = y0 - sim.fighter(0).pos_y
			if step < 10 or step > Cfg.WALK_FWD_MM:
				return "%s walking in should glide the whole way (%d mm on tick %d)" % [m2["name"], step, k]
	return ""


static func test_punching_backing_away_is_slower() -> String:
	var back: int = -_travel_during(FightInput.REAR, FightInput.MOVE_BACK, FightInput.MOVE_BACK)
	var fwd: int = _travel_during(FightInput.REAR, FightInput.MOVE_FWD, FightInput.MOVE_FWD)
	var plain_back: int = -_travel_during(0, FightInput.MOVE_BACK, FightInput.MOVE_BACK)
	if back <= 0:
		return "you can still back off while punching (%d mm)" % back
	if back > plain_back * 40 / 100:
		return "backing off while punching should be ~30%% of backing-off speed (%d vs %d mm)" % [back, plain_back]
	if back * 1000 / maxi(1, plain_back) >= fwd * 1000 / maxi(1, _travel_during(0, FightInput.MOVE_FWD, FightInput.MOVE_FWD)):
		return "punching while backing off should lose more speed than punching forward"
	return ""


## Damage of a cross thrown after 30 frames standing still, holding `during` from the press on.
static func _cross_damage(during: int) -> int:
	var sim: FightSim = make_sim(900)
	var ev: Array[Dictionary] = []
	for k: int in range(1, 60):
		var b: int = FightInput.REAR if k == 30 else 0
		if k >= 30:
			b |= during
		ev.append_array(sim.step(b, 0))
	return int(find(ev, "hit").get("damage", 0))


static func test_walking_off_a_planted_punch_loses_power() -> String:
	var planted: int = _cross_damage(0)
	var walked_off: int = _cross_damage(FightInput.MOVE_RIGHT)
	var backed_off: int = _cross_damage(FightInput.MOVE_BACK)
	if planted == 0 or walked_off == 0 or backed_off == 0:
		return "setup: all three crosses should land (%d / %d / %d)" % [planted, walked_off, backed_off]
	if walked_off >= planted:
		return "stepping off during a planted cross should lose the planted power (%d vs %d)" % [walked_off, planted]
	if backed_off >= planted:
		return "backing off during a planted cross should lose power (%d vs %d)" % [backed_off, planted]
	if planted * 1000 / walked_off > 1500:
		return "planted shouldn't be overwhelmingly stronger than moving (%d vs %d)" % [planted, walked_off]
	return ""


static func test_blocking_costs_stamina() -> String:
	var sim: FightSim = make_sim(850)
	var d: FighterState = sim.fighter(1)
	var before: int = d.stamina
	var ev: Array[Dictionary] = run(sim, 20, {1: FightInput.REAR}, {}, 0, FightInput.BLOCK)
	if find(ev, "blocked").is_empty():
		return "setup: the cross should be blocked"
	var cost: int = int(MoveDB.get_move(MoveDB.CROSS)["stamina_cost"]) * Cfg.BLOCK_STAMINA_PERMILLE / 1000
	if before - d.stamina < cost:
		return "absorbing a blocked cross should cost about %d stamina (cost %d)" % [cost, before - d.stamina]
	return ""


static func test_fatigue_slows_strikes_and_weakens_blocks() -> String:
	# Windup: a tired fighter's cross lands later than a fresh one's.
	var at: Array[int] = []
	for tired: bool in [false, true]:
		var sim: FightSim = make_sim(850)
		if tired:
			sim.fighter(0).stamina = sim.fighter(0).max_stamina / 20 # 5%: tired, not empty
		var hit_at: int = -1
		for k: int in range(1, 40):
			for e: Dictionary in sim.step(FightInput.REAR if k == 1 else 0, 0):
				if e["type"] == "hit" and hit_at < 0:
					hit_at = k
		at.append(hit_at)
	if at[0] < 0 or at[1] <= at[0]:
		return "a tired cross should land later (fresh frame %d, tired frame %d)" % [at[0], at[1]]
	# Blocks: a tired blocker takes more chip and loses more guard.
	var chip: Array[int] = []
	var guard_left: Array[int] = []
	for tired2: bool in [false, true]:
		var sim2: FightSim = make_sim(850)
		if tired2:
			sim2.fighter(1).stamina = sim2.fighter(1).max_stamina / 20
		var ev: Array[Dictionary] = run(sim2, 20, {1: FightInput.REAR}, {}, 0, FightInput.BLOCK)
		chip.append(int(find(ev, "blocked").get("damage", -1)))
		guard_left.append(sim2.fighter(1).guard)
	if chip[1] <= chip[0] or guard_left[1] >= guard_left[0]:
		return "a tired block should let more through (chip %s, guard %s)" % [str(chip), str(guard_left)]
	return ""


static func test_moving_slows_stamina_recovery() -> String:
	var still: FightSim = make_sim(3000)
	var moving: FightSim = make_sim(3000)
	still.fighter(0).stamina = 2000
	moving.fighter(0).stamina = 2000
	run(still, 60, {}, {})
	var presses: Dictionary = {}
	for k: int in range(1, 61):
		presses[k] = FightInput.MOVE_LEFT
	run(moving, 60, presses, {})
	if moving.fighter(0).stamina >= still.fighter(0).stamina:
		return "footwork should recover stamina slower than standing still"
	return ""


static func test_tired_legs_and_slips() -> String:
	# Footwork: the same 40 frames of walking cover less ground on a near-empty tank.
	var fresh: FightSim = make_sim(3000)
	var tired: FightSim = make_sim(3000)
	var presses: Dictionary = {}
	for k: int in range(1, 41):
		presses[k] = FightInput.MOVE_LEFT
	tired.fighter(0).stamina = tired.fighter(0).max_stamina / 20
	var x0: int = fresh.fighter(0).pos_x
	run(fresh, 40, presses, {})
	run(tired, 40, presses, {})
	var d_fresh: int = absi(fresh.fighter(0).pos_x - x0)
	var d_tired: int = absi(tired.fighter(0).pos_x - x0)
	if d_tired >= d_fresh or d_tired < d_fresh * 7 / 10:
		return "tired footwork should be a bit slower, not crippled (%d vs %d mm)" % [d_tired, d_fresh]
	# Head movement: a tired slip takes longer to get clear, but still gets there.
	var clear_at: Array[int] = [0, 0]
	for i: int in 2:
		var s: FightSim = [fresh, tired][i]
		s.fighter(0).stamina = Cfg.MAX_STAMINA if i == 0 else 0
		for k: int in range(1, 12):
			s.step(FightInput.SLIP_LEFT if k == 1 else 0, 0)
			if clear_at[i] == 0 and s.fighter(0).is_evading_now():
				clear_at[i] = k
	if clear_at[0] == 0 or clear_at[1] <= clear_at[0]:
		return "a tired slip should get clear later than a fresh one (frame %d vs %d)" % [clear_at[1], clear_at[0]]
	return ""


static func test_guard_cancels_the_queue() -> String:
	# Jab, cross, hook queued fast; the guard while the jab is already out calls off the rest.
	var sim: FightSim = make_sim(850)
	var ev: Array[Dictionary] = run(sim, 60, {1: FightInput.LEAD, 3: FightInput.REAR,
		5: FightInput.LEAD | FightInput.MOD_HOOK, 9: FightInput.BLOCK}, {})
	var starts: int = 0
	for e: Dictionary in ev:
		if e["type"] == "strike_start":
			starts += 1
	if starts != 1:
		return "only the jab should come out (%d strikes)" % starts
	if find(ev, "feint").size() > 0:
		return "a jab already past its feint window can't be pulled back"
	# Without the guard all three come out.
	var free: FightSim = make_sim(850)
	ev = run(free, 80, {1: FightInput.LEAD, 3: FightInput.REAR, 5: FightInput.LEAD | FightInput.MOD_HOOK}, {})
	starts = 0
	for e: Dictionary in ev:
		if e["type"] == "strike_start":
			starts += 1
	if starts != 3:
		return "setup: the combo should normally come out whole (%d)" % starts
	return ""


static func test_feint_pulls_the_strike_back() -> String:
	var sim: FightSim = make_sim(850)
	var f: FighterState = sim.fighter(0)
	var full: int = f.stamina
	var ev: Array[Dictionary] = run(sim, 4, {1: FightInput.REAR, 4: FightInput.BLOCK}, {})
	# It has to be seen: it goes on to FEINT_SHOW_PERMILLE of the wind-up before it comes back.
	if not find(ev, "feint").is_empty() or f.move_id != MoveDB.CROSS:
		return "a feint should show the strike before it comes back"
	var shown: int = 0
	while f.move_id == MoveDB.CROSS and shown < 20:
		shown = f.move_frame
		ev = run(sim, 1, {}, {})
	if find(ev, "feint").is_empty() or f.move_id != MoveDB.NONE:
		return "the guard early in the cross's wind-up should pull it back"
	if (shown + 1) * 1000 < int(MoveDB.get_move(MoveDB.CROSS)["windup"]) * Cfg.FEINT_SHOW_PERMILLE:
		return "the cross came back after %d frames, too soon to be seen" % shown
	var cost: int = int(MoveDB.get_move(MoveDB.CROSS)["stamina_cost"])
	# Phase 4: paid in full when the strike started, nothing back for pulling it.
	if full - f.stamina < cost:
		return "a feint should keep the strike's full stamina cost (%d of %d)" % [full - f.stamina, cost]
	# Not a free escape: no guard straight away, no strike until the hands are back.
	if f.blocking != 0:
		return "no guard on the frame of the feint"
	ev = run(sim, Cfg.FEINT_LOCK_HAND_FRAMES + 12, {2: FightInput.LEAD}, {})
	if find(ev, "strike_start").is_empty():
		return "a strike pressed during the feint recovery should come out once it ends"
	if find(ev, "hit").is_empty():
		return "the real jab after the feint should land"
	if sim.state.stats[Scoring.stat_index(0, 1, Scoring.THROWN)] != 1:
		return "a feint isn't a thrown strike (stats say %d)" % sim.state.stats[Scoring.stat_index(0, 1, Scoring.THROWN)]
	return ""


static func test_feint_limits() -> String:
	# Late in the wind-up it's too late to pull it back: the cross still comes out.
	var late: FightSim = make_sim(850)
	var w: int = int(MoveDB.get_move(MoveDB.CROSS)["windup"])
	var ev: Array[Dictionary] = run(late, 20, {1: FightInput.REAR, w: FightInput.BLOCK}, {})
	if not find(ev, "feint").is_empty() or find(ev, "hit").is_empty():
		return "a cross about to land can't be feinted"
	# The guard comes back only after FEINT_GUARD_FRAMES.
	var g: FightSim = make_sim(850)
	run(g, 3, {1: FightInput.REAR}, {})
	for k: int in 12: # (held from here on: the strike shows, and comes back)
		if g.fighter(0).move_id != MoveDB.NONE:
			run(g, 1, {}, {}, FightInput.BLOCK)
	if g.fighter(0).move_id != MoveDB.NONE or g.fighter(0).blocking != 0:
		return "no guard right after a feint"
	run(g, Cfg.FEINT_GUARD_FRAMES + 1, {}, {}, FightInput.BLOCK)
	if g.fighter(0).blocking == 0:
		return "the guard should come up a moment after the feint"
	# Feint spam: the second feint inside a second costs the full strike too (as every feint now).
	var sp: FightSim = make_sim(850)
	var f: FighterState = sp.fighter(0)
	run(sp, 4, {1: FightInput.REAR, 4: FightInput.BLOCK}, {})
	var s1: int = f.stamina
	run(sp, Cfg.FEINT_LOCK_HAND_FRAMES + 12, {}, {})
	var s2: int = f.stamina
	run(sp, 4, {1: FightInput.REAR, 4: FightInput.BLOCK}, {})
	var cost: int = int(MoveDB.get_move(MoveDB.CROSS)["stamina_cost"])
	if s2 - f.stamina < cost - 5:
		return "a second feint inside a second should cost the full strike (%d of %d)" % [s2 - f.stamina, cost]
	if s2 < s1:
		return "setup: stamina should recover between the feints"
	return ""


## However early the guard comes, every strike that can be feinted is shown as far as FEINT_SHOW_PERMILLE, never
## lands, and keeps him busy longer than it did (feints slower).
static func test_every_feint_is_shown_and_slow() -> String:
	if Cfg.FEINT_SHOW_PERMILLE >= Cfg.FEINT_WINDOW_PERMILLE:
		return "a feint pressed at the last moment must not be past the point it comes back from"
	var rt: int = FightInput.BLOCK
	for b: int in [FightInput.LEAD, FightInput.REAR, FightInput.LEAD | FightInput.MOD_HOOK, FightInput.REAR | FightInput.MOD_CLOSE,
			FightInput.KICK_REAR, FightInput.KICK_REAR | FightInput.MOD_BODY, FightInput.KICK_LEAD | FightInput.MOD_HOOK,
			FightInput.TEEP_CHORD, FightInput.LEAD_KNEE_CHORD, FightInput.REAR_KNEE_CHORD]:
		var sim: FightSim = make_sim(1250 if b == (FightInput.KICK_LEAD | FightInput.MOD_HOOK) else 850)
		var id: int = FightInput.strike_from(b, b)
		var nm: String = MoveDB.get_move(id)["name"]
		var f: FighterState = sim.fighter(0)
		# (A knee is thrown with the guard held: let go of it and press it again.)
		var ev: Array[Dictionary] = run(sim, 3, {1: b, 3: rt}, {})
		var last: int = 0
		var busy: int = 3
		while (f.move_id != MoveDB.NONE or f.feint_lock > 0) and busy < 60:
			if f.move_id != MoveDB.NONE:
				last = f.move_frame
			ev.append_array(run(sim, 1, {}, {}))
			busy += 1
		if find(ev, "feint").is_empty() or not find(ev, "hit").is_empty() or not find(ev, "whiff").is_empty():
			return "%s: the guard on frame 3 should feint it" % nm
		if (last + 1) * 1000 < int(MoveDB.get_move(id)["windup"]) * Cfg.FEINT_SHOW_PERMILLE:
			return "%s: came back after %d frames, too soon to be seen" % [nm, last]
		var old: int = 3 + (16 if MoveDB.is_kick(id) else 10)
		if busy <= old:
			return "%s: a feint should take longer than it used to (%d, was %d)" % [nm, busy, old]
	return ""


## Showing it is a risk: a punch that arrives meanwhile catches him in the middle of a strike.
static func test_a_feint_can_be_hit() -> String:
	var sim: FightSim = make_sim(850)
	var ev: Array[Dictionary] = run(sim, 30, {1: FightInput.KICK_REAR | FightInput.MOD_BODY, 3: FightInput.BLOCK}, {1: FightInput.LEAD})
	var hit: Dictionary = find(ev, "hit")
	if hit.is_empty() or int(hit["attacker"]) != 1:
		return "his jab should land while the kick is being shown"
	if not find(ev, "feint").is_empty() or sim.fighter(0).feint_lock != 0:
		return "hit out of it, there is nothing left to pull back"
	# And the next strike he throws is a real one again.
	ev = run(sim, 60, {40: FightInput.LEAD}, {})
	if find(ev, "strike_start").is_empty() or not find(ev, "feint").is_empty():
		return "a feint he was hit out of must not stick to his next strike"
	return ""


## The CPU against feints, over many seeds: `feints` strikes (`b`) pulled back one after another, then the real one.
## Returns [landed, times it fell for the last feint] of `n`. The two are held at 850 mm and it never attacks by itself.
static func _cpu_against_feints(level: int, feints: int, n: int, b: int = FightInput.REAR) -> Array[int]:
	# The cross is pressed a frame or two after the last feint is over.
	var gap: int = int(MoveDB.get_move(FightInput.strike_from(b, b))["windup"]) * Cfg.FEINT_SHOW_PERMILLE / 1000 + Cfg.FEINT_LOCK_HAND_FRAMES + 3
	var landed: int = 0
	var fell: int = 0
	for t: int in n:
		var sim: FightSim = FightSim.new(400 + t)
		var ai: DummyAI = DummyAI.new(90 + t * 13)
		ai.level = level
		var real_at: int = 25
		var script: Dictionary = {}
		for k: int in feints:
			script[real_at] = b
			script[real_at + 3] = FightInput.BLOCK
			real_at += gap if k == feints - 1 else 90
		script[real_at] = FightInput.REAR
		for k: int in real_at + 20:
			for i: int in 2:
				sim.fighter(i).pos_x = 0
				sim.fighter(i).pos_y = 455 - 910 * i # (850 with the cross's own 60 mm in it)
				sim.fighter(i).stamina = sim.fighter(i).max_stamina
			ai._idle = 60
			var hit: Dictionary = find(sim.step(int(script.get(k, 0)), ai.think(sim.state, 1, DummyAI.MODE_SPAR)), "hit")
			if k == real_at and ai._bitten_until > sim.state.frame:
				fell += 1
			if k > real_at and not hit.is_empty() and int(hit["attacker"]) == 0:
				landed += 1
				break
	return [landed, fell]


## A feint is worth something against the levels that defend: the cross behind one lands clearly more often.
## (Against the Champion a quick one: he punches into anything as slow as a cross while it is being shown.)
static func test_a_feint_opens_the_cpu() -> String:
	for lv: int in [DummyAI.LEVEL_CONTENDER, DummyAI.LEVEL_RANKED, DummyAI.LEVEL_CHAMPION]:
		var plain: Array[int] = _cpu_against_feints(lv, 0, 80)
		var after: Array[int] = _cpu_against_feints(lv, 1, 80, FightInput.LEAD if lv == DummyAI.LEVEL_CHAMPION else FightInput.REAR)
		if after[0] < plain[0] + 8:
			return "%s: the cross landed %d of 80 behind a feint, %d without" % [DummyAI.LEVEL_NAMES[lv], after[0], plain[0]]
	return ""


## ...but not for ever: the good ones stop falling for it.
static func test_the_cpu_learns_feints() -> String:
	for lv: int in [DummyAI.LEVEL_RANKED, DummyAI.LEVEL_CHAMPION]:
		var first: Array[int] = _cpu_against_feints(lv, 1, 80)
		var fifth: Array[int] = _cpu_against_feints(lv, 5, 80)
		if fifth[1] * 10 > first[1] * 8:
			return "%s fell for the first feint %d times of 80 and for the fifth %d" % [DummyAI.LEVEL_NAMES[lv], first[1], fifth[1]]
	return ""


## It can't tell a feint from the real thing before it comes back: up to then it does exactly the same.
static func test_the_cpu_does_not_see_a_feint_coming() -> String:
	for t: int in 40:
		var a: FightSim = FightSim.new(700 + t)
		var b: FightSim = FightSim.new(700 + t)
		var ai_a: DummyAI = DummyAI.new(50 + t)
		var ai_b: DummyAI = DummyAI.new(50 + t)
		ai_a.level = DummyAI.LEVEL_CHAMPION
		ai_b.level = DummyAI.LEVEL_CHAMPION
		for k: int in 60:
			var kick: int = FightInput.KICK_REAR | FightInput.MOD_BODY if k == 30 else 0
			a.step(kick, ai_a.think(a.state, 1, DummyAI.MODE_SPAR))
			b.step(FightInput.BLOCK if k == 33 else kick, ai_b.think(b.state, 1, DummyAI.MODE_SPAR))
			if b.fighter(0).move_id == MoveDB.NONE and k > 30:
				break
			if ai_a._prev_out != ai_b._prev_out:
				return "it did something else against a feint %d frames in, before it was pulled back" % (k - 30)
	return ""


# --------------------------------------------------------------------------- phase 4: stamina

## A strike pressed while another is out waits in the queue for free; it pays when it starts.
static func test_queued_strike_pays_when_it_starts() -> String:
	var sim: FightSim = make_sim(2500)
	var f: FighterState = sim.fighter(0)
	var jab: int = int(MoveDB.get_move(MoveDB.JAB)["stamina_cost"])
	var cross: int = int(MoveDB.get_move(MoveDB.CROSS)["stamina_cost"])
	run(sim, 3, {1: FightInput.LEAD, 3: FightInput.REAR}, {})
	if f.buffered_move != MoveDB.CROSS:
		return "setup: the cross should be waiting in the queue"
	if f.stamina != Cfg.MAX_STAMINA - jab:
		return "a queued cross must cost nothing yet (spent %d, jab is %d)" % [Cfg.MAX_STAMINA - f.stamina, jab]
	var started_at: int = -1
	for k: int in 80:
		var before: int = f.stamina
		var ev: Array[Dictionary] = sim.step(0, 0)
		var st: Dictionary = find(ev, "strike_start")
		if not st.is_empty() and int(st["move"]) == MoveDB.CROSS:
			started_at = k
			if before - f.stamina < cross:
				return "the cross should pay its %d stamina the frame it starts (paid %d)" % [cross, before - f.stamina]
			break
	if started_at < 0:
		return "the queued cross never came out"
	return ""


## Clearing the queue with the guard gives nothing back, and neither does being hit mid wind-up.
static func test_no_stamina_back_on_cancel() -> String:
	var sim: FightSim = make_sim(1000)
	var f: FighterState = sim.fighter(0)
	var hook: int = int(MoveDB.get_move(MoveDB.REAR_HOOK)["stamina_cost"])
	# P1 winds up a rear hook (long wind-up); P2's jab lands first and interrupts it.
	run(sim, 1, {1: FightInput.REAR | FightInput.MOD_HOOK}, {1: FightInput.LEAD})
	if f.move_id != MoveDB.REAR_HOOK:
		return "setup: the rear hook should be winding up"
	for _k: int in 30:
		for e: Dictionary in sim.step(0, 0):
			if e["type"] == "hit" and int(e["defender"]) == 0:
				# Checked on the frame it's interrupted (normal recovery starts again after).
				if f.move_id != MoveDB.NONE:
					return "setup: the hook should be interrupted"
				if f.stamina > Cfg.MAX_STAMINA - hook:
					return "an interrupted hook keeps its full cost (stamina %d, should be at most %d)" % [f.stamina, Cfg.MAX_STAMINA - hook]
				return ""
	return "setup: the jab should interrupt the hook"


## Moving while punching: costs more stamina and lands softer. Kicks aren't affected.
static func _moving_strike(btn: int, hold: int, dist_mm: int) -> Dictionary:
	var sim: FightSim = make_sim(dist_mm)
	var f: FighterState = sim.fighter(0)
	var ev: Array[Dictionary] = []
	var paid: int = 0
	for k: int in range(1, 70):
		var before: int = f.stamina
		var step_ev: Array[Dictionary] = sim.step((btn if k == 30 else 0) | (hold if k <= 30 else 0), 0)
		if not find(step_ev, "strike_start").is_empty():
			paid = before - f.stamina
		ev.append_array(step_ev)
	var hit: Dictionary = find(ev, "hit")
	return {"paid": paid, "damage": int(hit.get("damage", 0)), "moving": f.move_moving_pm}


static func test_moving_punch_costs_more_and_hits_softer() -> String:
	var still: Dictionary = _moving_strike(FightInput.REAR, 0, 900)
	var moving: Dictionary = _moving_strike(FightInput.REAR, FightInput.MOVE_RIGHT, 900)
	var cross: int = int(MoveDB.get_move(MoveDB.CROSS)["stamina_cost"])
	if int(still["paid"]) != cross:
		return "a cross off still feet costs its normal %d (paid %d)" % [cross, int(still["paid"])]
	if int(moving["paid"]) <= cross * 1150 / 1000:
		return "a cross thrown while circling should cost clearly more (%d vs %d)" % [int(moving["paid"]), cross]
	if int(still["damage"]) == 0 or int(moving["damage"]) == 0:
		return "setup: both crosses should land (%d / %d)" % [int(still["damage"]), int(moving["damage"])]
	# Loses the planted bonus (12%) and the moving cut on top: well under 85% of the still one.
	if int(moving["damage"]) * 1000 > int(still["damage"]) * 850:
		return "a cross thrown while circling should hit clearly softer (%d vs %d)" % [int(moving["damage"]), int(still["damage"])]
	# Kicks pay their normal price on the move.
	var kick: Dictionary = _moving_strike(FightInput.KICK_REAR, FightInput.MOVE_RIGHT, 900)
	var kc: int = int(MoveDB.get_move(MoveDB.REAR_LEG_KICK)["stamina_cost"])
	if int(kick["paid"]) != kc:
		return "a leg kick on the move should cost its normal %d (paid %d)" % [kc, int(kick["paid"])]
	return ""


## A stagger costs stamina, more the worse it is; a plain flinch costs none.
static func test_stagger_drains_stamina_by_severity() -> String:
	var drops: Array[int] = []
	for dmg: int in [20, 90, 150, 400]:
		var sim: FightSim = make_sim(900)
		var ev: Array[Dictionary] = []
		var before: int = sim.fighter(1).stamina
		sim._balance_check(0, 1, dmg, ev)
		drops.append(before - sim.fighter(1).stamina)
	if drops[0] != 0:
		return "a light flinch should cost no stamina (cost %d)" % drops[0]
	if drops[1] < Cfg.STAGGER_STAMINA_MIN or drops[2] <= drops[1] or drops[3] < drops[2]:
		return "stagger stamina should grow with how bad it is: %s" % str(drops)
	if drops[3] < Cfg.STAGGER_FALL_STAMINA:
		return "being knocked off balance should cost the most (%d)" % drops[3]
	return ""


## Lasting stamina loss is 2.5x what it was before phase 4 (body shots, whiffed kicks, overwork).
static func test_lasting_stamina_loss_is_heavier() -> String:
	var sim: FightSim = make_sim(900)
	var ev: Array[Dictionary] = run(sim, 40, {1: FightInput.REAR | FightInput.MOD_BODY}, {})
	if find(ev, "hit").is_empty():
		return "setup: the body cross should land"
	var drain: int = int(MoveDB.get_move(MoveDB.BODY_CROSS)["max_stamina_drain"])
	var lost: int = Cfg.MAX_STAMINA - sim.fighter(1).max_stamina
	if lost < drain * 2 or lost > drain * 3:
		return "a body cross should take 2-3x its old %d off max stamina (took %d)" % [drain, lost]
	var whiff: FightSim = make_sim(3000)
	run(whiff, 60, {1: FightInput.KICK_REAR}, {})
	var wl: int = Cfg.MAX_STAMINA - whiff.fighter(0).max_stamina
	if wl < 120 or wl > 180:
		return "a whiffed kick should cost 2-3x the old 60 max stamina (cost %d)" % wl
	return ""


static func test_level_change_jab_flows() -> String:
	if MoveDB.flow(MoveDB.JAB, MoveDB.BODY_JAB) != MoveDB.FLOW_NATURAL \
			or MoveDB.flow(MoveDB.BODY_JAB, MoveDB.JAB) != MoveDB.FLOW_NATURAL:
		return "jab <-> body jab is a natural level change"
	if MoveDB.flow(MoveDB.CROSS, MoveDB.CROSS) != MoveDB.FLOW_AWKWARD:
		return "double cross stays awkward"
	return ""


static func test_blocked_leg_kick_hurts_kicker() -> String:
	var sim: FightSim = make_sim(1100)
	var legs0: int = sim.fighter(0).hp_legs
	# P2 holds the low guard (no fresh tap, so it's a block, not a check).
	var ev: Array[Dictionary] = run(sim, 40, {20: FightInput.KICK_REAR}, {}, 0, FightInput.BLOCK | FightInput.MOD_BODY)
	var b: Dictionary = find(ev, "blocked")
	if b.is_empty():
		return "setup: the leg kick should be blocked"
	if int(b.get("kicker_damage", 0)) <= 0 or sim.fighter(0).hp_legs >= legs0:
		return "a blocked leg kick should hurt the kicker's leg"
	# A blocked punch doesn't.
	var p: FightSim = make_sim(850)
	run(p, 40, {20: FightInput.LEAD}, {}, 0, FightInput.BLOCK)
	if p.fighter(0).hp_legs != Cfg.MAX_HP_LEGS:
		return "a blocked punch shouldn't hurt the puncher's legs"
	return ""


static func test_damaged_legs_stumble_and_weaken_combos() -> String:
	# Walking on wrecked legs: stumbles now and then, never on healthy legs.
	var stumbles: int = 0
	for sd: int in 10:
		var sim: FightSim = FightSim.new(sd)
		sim.state.fighters[0].pos_y = 2500
		sim.state.fighters[1].pos_y = -2500
		sim.fighter(0).hp_legs = 100
		sim.fighter(0).cap_legs = 100
		var presses: Dictionary = {}
		for k: int in range(1, 600):
			presses[k] = FightInput.MOVE_LEFT if (k / 120) % 2 == 0 else FightInput.MOVE_RIGHT
		for e: Dictionary in run(sim, 600, presses, {}):
			if e["type"] == "stumble":
				stumbles += 1
				if int(e["fighter"]) != 0:
					return "only the damaged fighter should stumble"
	if stumbles < 3 or stumbles > 40:
		return "wrecked legs should stumble sometimes (%d in 100 s of walking)" % stumbles
	var fresh: FightSim = FightSim.new(3)
	fresh.state.fighters[0].pos_y = 2500
	fresh.state.fighters[1].pos_y = -2500
	var pr: Dictionary = {}
	for k: int in range(1, 600):
		pr[k] = FightInput.MOVE_LEFT
	if not find(run(fresh, 600, pr, {}), "stumble").is_empty():
		return "healthy legs never stumble"
	# Combo: the second strike is weaker and slower on wrecked legs.
	var dmg: Array[int] = []
	var t: Array[int] = []
	for legs: int in [Cfg.MAX_HP_LEGS, 0]:
		var c: FightSim = make_sim(900)
		c.fighter(0).hp_legs = legs
		var ev: Array[Dictionary] = run(c, 60, {1: FightInput.LEAD, 8: FightInput.REAR}, {})
		var hits: Array[Dictionary] = []
		for e: Dictionary in ev:
			if e["type"] == "hit":
				hits.append(e)
		if hits.size() < 2:
			return "setup: jab-cross should land twice (%d)" % hits.size()
		dmg.append(int(hits[1]["damage"]))
		t.append(c.fighter(0).move_windup_pm)
	if dmg[1] >= dmg[0]:
		return "the cross in a combo should hit softer on wrecked legs (%d vs %d)" % [dmg[1], dmg[0]]
	if dmg[1] < dmg[0] * 7 / 10:
		return "but not crippled (%d vs %d)" % [dmg[1], dmg[0]]
	return ""


static func test_missing_costs_more_stamina() -> String:
	var landed: FightSim = make_sim(850)
	var whiffed: FightSim = make_sim(2200)
	run(landed, 16, {1: FightInput.REAR}, {})
	run(whiffed, 16, {1: FightInput.REAR}, {})
	if whiffed.fighter(0).stamina >= landed.fighter(0).stamina:
		return "a whiffed cross should cost more (%d left vs %d)" % [whiffed.fighter(0).stamina,
			landed.fighter(0).stamina]
	return ""


# --------------------------------------------------------------------------- recovery

static func test_health_recovers_after_break() -> String:
	var sim: FightSim = make_sim(850)
	run(sim, 30, {1: FightInput.REAR}, {})
	var hurt: int = sim.fighter(1).hp_head
	if hurt >= Cfg.MAX_HP_HEAD:
		return "cross should have landed"
	run(sim, Cfg.HEAD_REGEN_DELAY_FRAMES - 40, {}, {})
	if sim.fighter(1).hp_head != hurt:
		return "health must not recover before the delay"
	run(sim, 400, {}, {})
	var f: FighterState = sim.fighter(1)
	if f.hp_head <= hurt:
		return "health should recover after the delay"
	if f.hp_head != f.cap_head or f.cap_head >= Cfg.MAX_HP_HEAD:
		return "recovery should stop at the cap, below max (hp %d cap %d)" % [f.hp_head, f.cap_head]
	return ""


static func test_new_hit_resets_recovery() -> String:
	var sim: FightSim = make_sim(750)
	run(sim, 30, {1: FightInput.REAR}, {})
	run(sim, Cfg.HP_REGEN_DELAY_FRAMES - 50, {}, {})
	run(sim, 30, {1: FightInput.LEAD}, {})
	var after_jab: int = sim.fighter(1).hp_head
	run(sim, 60, {}, {})
	if sim.fighter(1).hp_head != after_jab:
		return "a fresh hit should restart the recovery delay"
	return ""


static func test_stamina_drains_with_volume() -> String:
	var sim: FightSim = make_sim(2000)
	var presses: Dictionary = {}
	for k: int in 20:
		presses[1 + k * 18] = FightInput.LEAD if k % 2 == 0 else FightInput.REAR
	run(sim, 20 * 18, presses, {})
	if sim.fighter(0).stamina * 100 / Cfg.MAX_STAMINA > 55:
		return "20 straight punches should spend about half the tank (left %d%%)" \
			% (sim.fighter(0).stamina * 100 / Cfg.MAX_STAMINA)
	return ""


# --------------------------------------------------------------------------- rock-paper-scissors

## Attacker throws `strike` at frame 1; the defender reacts with `evade_btn` timed so the
## slip/duck is active when the strike arrives.
static func _vs_evade(strike: int, evade_btn: int, distance: int = 850) -> Array[Dictionary]:
	var sim: FightSim = make_sim(distance)
	var move_id: int = FightInput.strike_from(strike, strike)
	var react: int = maxi(2, int(MoveDB.get_move(move_id)["windup"]) - 3)
	return run(sim, 60, {1: strike}, {react: evade_btn})


static func _clean_damage(strike: int, distance: int = 1100) -> int:
	var sim: FightSim = make_sim(distance)
	var hit: Dictionary = find(run(sim, 45, {1: strike}, {}), "hit")
	return int(hit.get("damage", 0))


static func test_left_hook_punishes_slip_left() -> String:
	var hook: int = FightInput.LEAD | FightInput.MOD_HOOK
	var hit: Dictionary = find(_vs_evade(hook, FightInput.SLIP_LEFT), "hit")
	if hit.is_empty() or not bool(hit["punish"]):
		return "slipping left into a left hook should get punished"
	if int(hit["damage"]) < _clean_damage(hook) * 19 / 10:
		return "punish should do about double (%d vs %d)" % [int(hit["damage"]), _clean_damage(hook)]
	return ""


static func test_right_hook_punishes_slip_right() -> String:
	var hit: Dictionary = find(_vs_evade(FightInput.REAR | FightInput.MOD_HOOK, FightInput.SLIP_RIGHT), "hit")
	if hit.is_empty() or not bool(hit["punish"]):
		return "slipping right into a right hook should get punished"
	return ""


static func test_uppercuts_and_knee_punish_duck() -> String:
	for strike: int in [FightInput.LEAD | FightInput.MOD_CLOSE, FightInput.REAR | FightInput.MOD_CLOSE,
			FightInput.REAR_KNEE_CHORD, FightInput.LEAD_KNEE_CHORD]:
		var ev: Array[Dictionary] = _vs_evade(strike, FightInput.DUCK, 850)
		var hit: Dictionary = find(ev, "hit")
		if hit.is_empty() or not bool(hit["punish"]):
			return "ducking into button %d should get punished" % strike
		if int(hit["zone"]) != MoveDB.ZONE_HEAD:
			return "ducking into a knee should take it to the head"
	return ""


# --------------------------------------------------------------------------- head movement

## P2 holds the right stick at `deg` (0 = his right, 90 = forward), `depth` 0..100, for `frames`.
static func _stick(sim: FightSim, deg: float, depth: int, frames: int) -> void:
	var b: int = FightInput.head_bits(roundi(cos(deg_to_rad(deg)) * depth), roundi(sin(deg_to_rad(deg)) * depth))
	for k: int in frames:
		sim.step(0, b)


static func test_every_stick_direction_is_its_own_head_position() -> String:
	for depth: int in [25, 60, 100]:
		var seen: Dictionary = {}
		for deg: int in range(0, 360, 5):
			var sim: FightSim = make_sim(2500)
			_stick(sim, deg, depth, 16)
			var f: FighterState = sim.fighter(1)
			var at: Vector2 = Vector2(f.head_x, f.head_y)
			if absf(at.length() - depth * 10) > 25.0:
				return "stick %d deg at %d%%: the head is %.0f out" % [deg, depth, at.length()]
			if absf(rad_to_deg(angle_difference(at.angle(), deg_to_rad(deg)))) > 2.5:
				return "stick %d deg: the head went %.0f deg" % [deg, rad_to_deg(at.angle())]
			seen[at] = true
		if seen.size() != 72:
			return "72 directions at %d%% gave only %d head positions" % [depth, seen.size()]
	return ""


static func test_head_never_jumps() -> String:
	# From every direction to every other, and quick slips on top: never more than its top speed a frame.
	var sim: FightSim = make_sim(2500)
	var f: FighterState = sim.fighter(1)
	var was: Vector2 = Vector2.ZERO
	var quick: Array[int] = [FightInput.SLIP_LEFT, FightInput.SLIP_RIGHT, FightInput.DUCK, FightInput.SLIP_BACK]
	for a: int in 12:
		for b: int in 12:
			for k: int in 14:
				var deg: float = deg_to_rad((a if k < 7 else b) * 30)
				var bits: int = FightInput.head_bits(roundi(cos(deg) * 100), roundi(sin(deg) * 100))
				if (a * 12 + b) % 7 == 0 and k == 9:
					bits |= quick[b % 4]
				f.stamina = Cfg.MAX_STAMINA
				sim.step(0, bits)
				var now: Vector2 = Vector2(f.head_x, f.head_y)
				if now.distance_to(was) > Cfg.QUICK_SPEED + 3 or now.length() > 1003.0:
					return "the head jumped %.0f in a frame (to %s)" % [now.distance_to(was), now]
				was = now
	return ""


static func test_quick_slips_go_out_and_come_back() -> String:
	var quick: Array[int] = [FightInput.SLIP_LEFT, FightInput.SLIP_RIGHT, FightInput.DUCK, FightInput.SLIP_BACK]
	for q: int in 4:
		var sim: FightSim = make_sim(2500)
		var f: FighterState = sim.fighter(1)
		var clear_from: int = 0
		var clear_to: int = 0
		for k: int in range(1, 41):
			sim.step(0, quick[q] if k == 1 else 0)
			if f.head_zone == q + 1:
				clear_from = k if clear_from == 0 else clear_from
				clear_to = k
		if clear_from == 0 or clear_from > 3:
			return "quick slip %d should be off the line within 3 frames (%d)" % [q + 1, clear_from]
		if clear_to < 9 or clear_to > 18 or f.head_x != 0 or f.head_y != 0:
			return "quick slip %d should be short and end in the stance (clear until %d)" % [q + 1, clear_to]
	return ""


static func test_quick_slip_is_all_timing() -> String:
	# A jab lands on frame 9. Pressed right it misses; too soon or too late it doesn't.
	var clear: Array[int] = []
	for at: int in range(2, 24):
		var sim: FightSim = make_sim(850)
		var ev: Array[Dictionary] = run(sim, 45, {20: FightInput.LEAD}, {at + 5: FightInput.SLIP_RIGHT})
		if find(ev, "hit").is_empty() and not find(ev, "evaded").is_empty():
			clear.append(at + 5)
	if clear.size() < 6 or clear.size() > 18:
		return "the slip should work in a window, got presses %s" % str(clear)
	if clear[-1] - clear[0] != clear.size() - 1 or clear[-1] > 28:
		return "one window that closes before the jab lands: %s" % str(clear)
	return ""


static func test_timed_slip_makes_the_counter_quicker() -> String:
	var sim: FightSim = make_sim(850)
	var ev: Array[Dictionary] = run(sim, 60, {1: FightInput.LEAD}, {6: FightInput.SLIP_RIGHT, 12: FightInput.REAR})
	var e: Dictionary = find(ev, "evaded")
	var hit: Dictionary = find(ev, "hit")
	if e.is_empty() or not bool(e["timed"]):
		return "a slip pressed as the jab comes is a timed one"
	if hit.is_empty() or int(hit["attacker"]) != 1 or int(hit["mult"]) < Cfg.MULT_COUNTER_WINDOW:
		return "the cross after it should land as a counter"
	# Straight away: the punch starts while the head is still out, before the jab hand is home.
	sim = make_sim(850)
	run(sim, 13, {1: FightInput.LEAD}, {6: FightInput.SLIP_RIGHT, 12: FightInput.REAR})
	var f: FighterState = sim.fighter(1)
	if f.move_id != MoveDB.CROSS or f.head_x < Cfg.HEAD_CLEAR or sim.fighter(0).move_id != MoveDB.JAB:
		return "the counter should start at once, from the slip (head at %d)" % f.head_x
	if f.move_windup_pm != Cfg.SHARP_WINDUP_PERMILLE:
		return "and be quicker to land (%d)" % f.move_windup_pm
	return ""


static func test_quick_slip_out_of_a_punch() -> String:
	# Throw and slip: the flick waits for the punch to have done its work, not for the hand to be home.
	var sim: FightSim = make_sim(2000)
	var started: int = 0
	for k: int in range(1, 30):
		for e: Dictionary in sim.step(0, FightInput.LEAD if k == 1 else (FightInput.SLIP_LEFT if k == 9 else 0)):
			if e["type"] == "evade_start":
				started = k
	var m: Dictionary = MoveDB.get_move(MoveDB.JAB)
	if started <= int(m["windup"]) + int(m["active"]) or started >= MoveDB.total_frames(MoveDB.JAB):
		return "slip out of a jab should start in its recovery (frame %d)" % started
	return ""


static func test_lean_back_is_about_distance() -> String:
	# At the end of its range a cross is pulled away from; inside it lands, harder than on a man standing still.
	var far: Array[Dictionary] = _vs_evade(FightInput.REAR, FightInput.SLIP_BACK, 1020)
	if find(far, "evaded").is_empty() or not bool(find(far, "evaded")["pulled"]) or not find(far, "hit").is_empty():
		return "leaning back should take the head out of reach of a cross at range"
	var near: Dictionary = find(_vs_evade(FightInput.REAR, FightInput.SLIP_BACK, 800), "hit")
	if near.is_empty() or String(near["counter_kind"]) != "leaning" or int(near["mult"]) != Cfg.MULT_CAUGHT_LEANING:
		return "leaning back up close should get caught, chin up"
	return ""


static func test_coming_up_into_a_punch_is_no_dip() -> String:
	# Aimed at a head leaned back; he comes forward: that meets the punch. Only a head that is low is under it.
	var d: Object = FightSim.new(1).fighter(1)
	var up: int = HeadMove.outcome(MoveDB.CROSS, 800, 1100, -130, -430, 200, 200, d)
	var low: int = HeadMove.outcome(MoveDB.CROSS, 800, 1100, -130, -430, 0, 900, d)
	if up != HeadMove.HITS or low != HeadMove.CLEARED:
		return "coming up %d (should be hit), low %d (should clear)" % [up, low]
	return ""


static func test_same_slip_again_gets_read() -> String:
	# The same way every time: it stops working. Mixing the sides keeps working.
	var results: Array = []
	for mix: bool in [false, true]:
		var sim: FightSim = make_sim(850)
		var line: Array[bool] = []
		for n: int in 6:
			var q: int = FightInput.SLIP_LEFT if mix and n % 2 == 1 else FightInput.SLIP_RIGHT
			for i: int in 2:
				sim.fighter(i).stamina = Cfg.MAX_STAMINA
				sim.fighter(i).hitstun = 0
			sim.fighter(0).pos_x = 0
			sim.fighter(1).pos_x = 0
			sim.fighter(0).pos_y = 425
			sim.fighter(1).pos_y = -425
			line.append(find(run(sim, 45, {1: FightInput.LEAD}, {6: q}), "hit").is_empty())
		results.append(line)
	if not results[0][0] or not results[0][1] or results[0][4] or results[0][5]:
		return "slipping the same way 6 times in a row should work at first and then get caught: %s" % str(results[0])
	if (results[1] as Array).has(false):
		return "slips to alternating sides should keep working: %s" % str(results[1])
	return ""


static func test_punch_comes_from_where_the_head_is() -> String:
	var dmg: Dictionary = {}
	for side: int in [-100, 0, 100]:
		for strike: int in [FightInput.LEAD, FightInput.REAR]:
			var sim: FightSim = make_sim(850)
			var hold: int = FightInput.head_bits(side, 0)
			var hit: Dictionary = {}
			for k: int in range(1, 45):
				for e: Dictionary in sim.step(0, hold | (strike if k == 14 else 0)):
					if e["type"] == "hit":
						hit = e
						if side != 0 and absi(sim.fighter(1).head_x) < 900:
							return "the head came back for the punch (%d)" % sim.fighter(1).head_x
			if hit.is_empty():
				return "punch %d from a slip at %d should land" % [strike, side]
			dmg[[side, strike]] = int(hit["damage"])
	if dmg[[-100, FightInput.LEAD]] <= dmg[[100, FightInput.LEAD]] or dmg[[100, FightInput.REAR]] <= dmg[[-100, FightInput.REAR]]:
		return "the hand the slip loads should hit harder: %s" % str(dmg)
	return ""


static func test_kick_waits_for_a_quick_slip() -> String:
	var sim: FightSim = make_sim(2000)
	var started: int = 0
	for k: int in range(1, 30):
		for e: Dictionary in sim.step(0, FightInput.SLIP_LEFT if k == 1 else (FightInput.KICK_REAR if k == 3 else 0)):
			if e["type"] == "strike_start":
				started = k
	if started <= Cfg.QUICK_FRAMES or started > Cfg.QUICK_FRAMES + 3:
		return "a kick pressed in a quick slip should come right after it (frame %d)" % started
	return ""


static func test_head_moves_while_walking() -> String:
	var plain: FightSim = make_sim(3000)
	var slipping: FightSim = make_sim(3000)
	for k: int in 40:
		plain.step(0, FightInput.MOVE_FWD)
		slipping.step(0, FightInput.MOVE_FWD | FightInput.head_bits(100, 0))
	var a: int = 3000 - dist(plain)
	var b: int = 3000 - dist(slipping)
	if slipping.fighter(1).head_x < 950 or b < a / 2 or b >= a:
		return "he should walk with his head off the line, a bit slower (%d vs %d mm)" % [b, a]
	return ""


static func test_guard_keeps_the_head_in() -> String:
	# Behind the guard the stick only rolls the head a little: no guard and slip in one.
	var sim: FightSim = make_sim(850)
	run(sim, 20, {}, {}, 0, FightInput.BLOCK | FightInput.head_bits(100, 0))
	var f: FighterState = sim.fighter(1)
	if f.head_x <= 0 or f.head_zone != 0 or f.blocking != 1:
		return "guarding, the head should move a little and stay behind the gloves (%d)" % f.head_x
	return ""


static func test_leaning_body_shot_still_lands() -> String:
	if find(_vs_evade(FightInput.REAR | FightInput.MOD_BODY, FightInput.SLIP_BACK), "hit").is_empty():
		return "a body cross should land on a man leaning back"
	return ""


static func test_ai_leans_back_and_reads_habits() -> String:
	# The CPU uses all four, and does better against a man who always goes the same way.
	var evades: Dictionary = {}
	var taken: Array[int] = [0, 0]
	for mix: int in 2:
		for sd: int in 20:
			var sim: FightSim = FightSim.new(sd + 50)
			var ai: DummyAI = DummyAI.new(sd + 50)
			ai.level = DummyAI.LEVEL_RANKED
			for k: int in 1800:
				var b: int = FightInput.MOVE_FWD if dist(sim) > 900 else 0
				var o: FighterState = sim.fighter(1)
				if o.move_id != MoveDB.NONE and o.move_ticks == 4:
					b |= [FightInput.SLIP_RIGHT, FightInput.SLIP_LEFT, FightInput.DUCK][(k / 7) % 3] if mix == 1 else FightInput.SLIP_RIGHT
				elif k % 50 == 0:
					b |= FightInput.LEAD
				sim.fighter(0).stamina = Cfg.MAX_STAMINA
				for e: Dictionary in sim.step(b, ai.think(sim.state, 1, DummyAI.MODE_SPAR)):
					if e["type"] == "evade_start" and int(e["fighter"]) == 1:
						evades[int(e["evade"])] = true
					if e["type"] == "hit" and int(e["defender"]) == 0 and int(e["zone"]) == MoveDB.ZONE_HEAD:
						taken[mix] += int(e["damage"])
				if sim.state.winner != -1:
					break
	if evades.size() < 4:
		return "the CPU should use all four quick slips over 40 fights: %s" % str(evades.keys())
	if taken[0] <= taken[1]:
		return "always slipping the same way should cost more head damage than mixing it (%d vs %d)" % [taken[0], taken[1]]
	return ""

static func test_wrong_counter_gets_evaded() -> String:
	# Hooks sail over a duck; a left hook misses a slip to the right; uppercuts miss slips.
	var cases: Array = [
		[FightInput.LEAD | FightInput.MOD_HOOK, FightInput.DUCK],
		[FightInput.REAR | FightInput.MOD_HOOK, FightInput.DUCK],
		[FightInput.LEAD | FightInput.MOD_HOOK, FightInput.SLIP_RIGHT],
		[FightInput.REAR | FightInput.MOD_HOOK, FightInput.SLIP_LEFT],
		[FightInput.REAR | FightInput.MOD_CLOSE, FightInput.SLIP_LEFT],
		[FightInput.REAR, FightInput.DUCK],
	]
	for c: Array in cases:
		var ev: Array[Dictionary] = _vs_evade(int(c[0]), int(c[1]), 850)
		if find(ev, "evaded").is_empty() or not find(ev, "hit").is_empty():
			return "strike %d should miss evade %d" % [int(c[0]), int(c[1])]
	return ""


# --------------------------------------------------------------------------- guard meter

static func test_clean_hits_leave_the_guard_alone() -> String:
	var sim: FightSim = make_sim(850)
	var ev: Array[Dictionary] = run(sim, 40, {1: FightInput.REAR | FightInput.MOD_HOOK}, {})
	if find(ev, "hit").is_empty():
		return "hook should land clean"
	if sim.fighter(1).guard != Cfg.MAX_GUARD:
		return "getting hit with the guard down must not damage the guard (%d)" % sim.fighter(1).guard
	return ""


static func test_guard_recovers_before_health() -> String:
	var sim: FightSim = make_sim(850)
	run(sim, 30, {1: FightInput.REAR}, {}, 0, FightInput.BLOCK)
	var guard_after: int = sim.fighter(1).guard
	var head_after: int = sim.fighter(1).hp_head
	if guard_after >= Cfg.MAX_GUARD or head_after >= Cfg.MAX_HP_HEAD:
		return "blocked cross should drain guard and chip health"
	run(sim, Cfg.GUARD_REGEN_DELAY_FRAMES + 5, {}, {})
	if sim.fighter(1).guard <= guard_after:
		return "guard should already be recovering"
	if sim.fighter(1).hp_head != head_after:
		return "health should still be waiting"
	return ""


# --------------------------------------------------------------------------- gassed

static func _first_hit(sim: FightSim, frames: int, p1: Dictionary) -> Dictionary:
	for step: int in range(1, frames + 1):
		for e: Dictionary in sim.step(int(p1.get(step, 0)), 0):
			if e["type"] == "hit":
				e["at"] = step
				return e
	return {}


static func test_gassed_strikes_are_slow_and_weak() -> String:
	var fresh: FightSim = make_sim(850)
	var gassed: FightSim = make_sim(850)
	gassed.fighter(0).stamina = 0
	gassed.fighter(0).exhausted = Cfg.EXHAUSTED_FRAMES
	var h1: Dictionary = _first_hit(fresh, 60, {1: FightInput.REAR})
	var h2: Dictionary = _first_hit(gassed, 60, {1: FightInput.REAR})
	if h1.is_empty() or h2.is_empty():
		return "both crosses should still land"
	if int(h2["at"]) <= int(h1["at"]) + 3:
		return "gassed cross should arrive later (%d vs %d)" % [int(h2["at"]), int(h1["at"])]
	if int(h2["damage"]) > int(h1["damage"]) / 2 + 1:
		return "gassed cross should do about half (%d vs %d)" % [int(h2["damage"]), int(h1["damage"])]
	return ""


static func test_strike_that_empties_tank_is_full_speed() -> String:
	var sim: FightSim = make_sim(2000)
	sim.fighter(0).stamina = 100
	var ev: Array[Dictionary] = run(sim, 1, {1: FightInput.REAR}, {})
	if find(ev, "gassed").is_empty():
		return "emptying the tank should report gassed"
	if sim.fighter(0).move_slow != 0:
		return "the strike that empties the tank still comes out at full speed"
	return ""


static func test_gassed_fighter_can_still_move_and_block() -> String:
	var sim: FightSim = make_sim(2000)
	sim.fighter(0).stamina = 100
	run(sim, MoveDB.total_frames(MoveDB.CROSS) + 2, {1: FightInput.REAR}, {})
	if sim.fighter(0).exhausted <= 0:
		return "should be gassed"
	var y0: int = sim.fighter(0).pos_y
	run(sim, 10, {}, {}, FightInput.MOVE_BACK | FightInput.BLOCK, 0)
	if sim.fighter(0).pos_y == y0 or sim.fighter(0).blocking != 1:
		return "gassed fighters can still move and hold their guard"
	return ""


static func test_gassed_wears_off() -> String:
	var sim: FightSim = make_sim(2000)
	sim.fighter(0).stamina = 100
	run(sim, MoveDB.total_frames(MoveDB.CROSS) + Cfg.EXHAUSTED_FRAMES + 30, {1: FightInput.REAR}, {})
	if sim.fighter(0).is_gassed():
		return "should have caught a second wind"
	run(sim, 2, {1: FightInput.LEAD}, {})
	if sim.fighter(0).move_id != MoveDB.JAB or sim.fighter(0).move_slow != 0:
		return "strikes should be back to full speed"
	return ""


# --------------------------------------------------------------------------- sparring AI

static func _ai_fight(seed_value: int, frames: int, p1_stream: PackedInt64Array) -> Dictionary:
	var sim: FightSim = FightSim.new(seed_value)
	var ai: DummyAI = DummyAI.new(seed_value)
	var moves: Dictionary = {}
	var evades: Dictionary = {}
	var outputs: PackedInt64Array = PackedInt64Array()
	var blocks: int = 0
	for k: int in frames:
		var b: int = ai.think(sim.state, 1, DummyAI.MODE_SPAR)
		outputs.append(b)
		for e: Dictionary in sim.step(p1_stream[k], b):
			if e["type"] == "strike_start" and int(e["fighter"]) == 1:
				moves[int(e["move"])] = true
			if e["type"] == "evade_start" and int(e["fighter"]) == 1:
				evades[int(e["evade"])] = true
			if e["type"] == "blocked" and int(e["defender"]) == 1:
				blocks += 1
		if sim.state.winner != -1:
			sim = FightSim.new(seed_value + k) # keep sparring: new fight, same AI
	return {"moves": moves, "evades": evades, "blocks": blocks, "outputs": outputs, "sim": sim}


static func test_ai_is_varied() -> String:
	# A busy opponent mixing straights, hooks and uppercuts while pressing forward.
	var mix: Array[int] = [FightInput.LEAD, FightInput.REAR, FightInput.LEAD | FightInput.MOD_HOOK,
		FightInput.REAR | FightInput.MOD_HOOK, FightInput.LEAD, FightInput.REAR | FightInput.MOD_CLOSE]
	var p1: PackedInt64Array = PackedInt64Array()
	for k: int in 5400:
		var b: int = FightInput.MOVE_FWD if (k / 120) % 2 == 0 else 0
		if k % 35 == 0:
			b |= mix[(k / 35) % mix.size()]
		p1.append(b)
	var r: Dictionary = _ai_fight(3, 5400, p1)
	if (r["moves"] as Dictionary).size() < 7:
		return "AI only used %d different strikes" % (r["moves"] as Dictionary).size()
	# Head movement is chosen by chance, so look across a few fights rather than one seed.
	var evades: Dictionary = (r["evades"] as Dictionary).duplicate()
	var blocks: int = int(r["blocks"])
	for sd: int in [4, 5, 6, 7, 8]:
		var r2: Dictionary = _ai_fight(sd, 5400, p1)
		evades.merge(r2["evades"])
		blocks += int(r2["blocks"])
	if evades.size() < 2:
		return "AI should use more than one kind of head movement"
	if blocks < 18: # ~3 a fight (it presses instead once this player gasses)
		return "AI should block some strikes (%d over 6 fights)" % blocks
	return ""


static func test_ai_is_deterministic() -> String:
	var p1: PackedInt64Array = random_inputs(78, 2400)
	var a: Dictionary = _ai_fight(9, 2400, p1)
	var b: Dictionary = _ai_fight(9, 2400, p1)
	if a["outputs"] != b["outputs"]:
		return "same seed and inputs must give the same AI decisions"
	if (a["sim"] as FightSim).state.checksum() != (b["sim"] as FightSim).state.checksum():
		return "same seed and inputs must give the same fight"
	return ""


static func _mood_share(ai_hp: int, p1_aggressive: bool, frames: int, seed_value: int = 4) -> Dictionary:
	var sim: FightSim = FightSim.new(seed_value)
	var ai: DummyAI = DummyAI.new(seed_value)
	sim.fighter(1).hp_head = ai_hp
	sim.fighter(1).cap_head = ai_hp
	var counts: Dictionary = {-1: 0, 0: 0, 1: 0}
	for k: int in frames:
		var p1: int = 0
		if p1_aggressive:
			p1 = FightInput.MOVE_FWD
			if k % 30 == 0:
				p1 |= FightInput.LEAD
			elif k % 30 == 10:
				p1 |= FightInput.REAR
		sim.step(p1, ai.think(sim.state, 1, DummyAI.MODE_SPAR))
		var m: int = ai.get("_mood")
		counts[m] = int(counts[m]) + 1
		if sim.state.winner != -1:
			break
	return counts


static func test_ai_presses_when_winning() -> String:
	var c: Dictionary = _mood_share(1000, false, 1200)
	if int(c[1]) < int(c[0]) + int(c[-1]):
		return "AI beating an idle player should mostly press forward %s" % str(c)
	return ""


static func test_ai_backs_off_when_hurt() -> String:
	# (57-60% of the time over 60 seeds, 23% in the odd one: it depends on who gets the better of it.)
	var back: int = 0
	var all: int = 0
	for sd: int in range(4, 24):
		var c: Dictionary = _mood_share(320, true, 900, sd)
		back += int(c[-1])
		all += int(c[-1]) + int(c[0]) + int(c[1])
	if back * 100 < all * 45:
		return "hurt AI under pressure should spend time backing off (%d of %d frames)" % [back, all]
	return ""


## Summed over seeds 21-56: one 90 s spar is mostly luck (phase 4 check: even before phase 4 the
## Champion out-landed the Amateur on only 4 of 6 single seeds). Twelve still turn it round now and then
## (1 set in 18, any version), three dozen show the level.
static func _level_stats(level: int) -> Dictionary:
	var total: Dictionary = {"defended": 0, "landed_on_ai": 0, "ai_landed": 0}
	for s: int in range(21, 57):
		var one: Dictionary = _level_stats_seed(level, s)
		for key: String in total.keys():
			total[key] = int(total[key]) + int(one[key])
	return total


static func _level_stats_seed(level: int, seed_value: int) -> Dictionary:
	# Same busy player against each level.
	var sim: FightSim = FightSim.new(seed_value)
	var ai: DummyAI = DummyAI.new(seed_value)
	ai.level = level
	var stats: Dictionary = {"defended": 0, "landed_on_ai": 0, "ai_landed": 0}
	for k: int in 5400:
		var p1: int = 0
		match k % 45:
			0: p1 = FightInput.LEAD
			12: p1 = FightInput.REAR
			30: p1 = FightInput.LEAD | FightInput.MOD_HOOK
		for e: Dictionary in sim.step(p1, ai.think(sim.state, 1, DummyAI.MODE_SPAR)):
			if (e["type"] == "blocked" or e["type"] == "evaded") and int(e["defender"]) == 1:
				stats["defended"] = int(stats["defended"]) + 1
			if e["type"] == "hit" and int(e["defender"]) == 1:
				stats["landed_on_ai"] = int(stats["landed_on_ai"]) + 1
			if e["type"] == "hit" and int(e["defender"]) == 0:
				stats["ai_landed"] = int(stats["ai_landed"]) + 1
		if sim.state.winner != -1:
			sim = FightSim.new(seed_value + k)
	return stats


static func test_ai_levels_get_harder() -> String:
	var a: Dictionary = _level_stats(DummyAI.LEVEL_AMATEUR)
	var c: Dictionary = _level_stats(DummyAI.LEVEL_CHAMPION)
	var def_a: int = int(a["defended"]) * 1000 / maxi(1, int(a["defended"]) + int(a["landed_on_ai"]))
	var def_c: int = int(c["defended"]) * 1000 / maxi(1, int(c["defended"]) + int(c["landed_on_ai"]))
	if def_c <= def_a:
		return "Champion should defend more than Amateur (%d vs %d per 1000)" % [def_c, def_a]
	if int(c["ai_landed"]) <= int(a["ai_landed"]):
		return "Champion should land more than Amateur (%d vs %d)" % [int(c["ai_landed"]), int(a["ai_landed"])]
	return ""


static func test_ai_level_numbers_only_get_better() -> String:
	# Every difficulty setting must improve (or stay) from one level to the next, so no level
	# is accidentally easier than the one below it in some respect.
	var lower_is_harder: Array[String] = ["react", "react_rand", "wrong", "pace", "drop", "bitten"]
	for lv: int in range(1, DummyAI.LEVELS.size()):
		var a: Dictionary = DummyAI.LEVELS[lv - 1]
		var b: Dictionary = DummyAI.LEVELS[lv]
		for key: String in a.keys():
			var worse: bool = int(b[key]) > int(a[key]) if lower_is_harder.has(key) \
				else int(b[key]) < int(a[key])
			if worse:
				return "%s is easier than %s on '%s'" % [DummyAI.LEVEL_NAMES[lv], DummyAI.LEVEL_NAMES[lv - 1], key]
	return ""


# --------------------------------------------------------------------------- AI stamina awareness

## Two lines: starts saving energy around 30%, stops around 60%, and holds its mode in between.
static func test_ai_saves_energy_between_two_lines() -> String:
	var low: int = DummyAI.CONSERVE_BELOW_PM
	var high: int = DummyAI.CONSERVE_UNTIL_PM
	var j: int = DummyAI.CONSERVE_JITTER_PM
	if low + j >= high - j:
		return "the two lines must not overlap"
	var ons: Dictionary = {}
	for s: int in range(1, 21):
		var sim: FightSim = FightSim.new(s)
		var ai: DummyAI = DummyAI.new(s)
		var f: FighterState = sim.fighter(1)
		var on_at: int = -1
		for cycle: int in 2: # the lines are re-rolled each switch
			for pm: int in range(1000, 0, -10):
				f.stamina = f.max_stamina * pm / 1000
				ai.think(sim.state, 1, DummyAI.MODE_SPAR)
				if ai.is_conserving():
					on_at = pm
					break
			if on_at < low - j - 10 or on_at > low + j:
				return "seed %d: started saving energy at %d per mille" % [s, on_at]
			var off_at: int = -1
			for pm: int in range(on_at, 1001, 10):
				f.stamina = f.max_stamina * pm / 1000
				ai.think(sim.state, 1, DummyAI.MODE_SPAR)
				if not ai.is_conserving():
					off_at = pm
					break
			if off_at < high - j or off_at > high + j + 10:
				return "seed %d: stopped saving energy at %d per mille" % [s, off_at]
			ons[on_at] = true
	if ons.size() < 4:
		return "the switching point should vary (%d different)" % ons.size()
	return ""


## Real fights, every level: it never starts a strike it can't pay for, so it never gasses itself.
static func test_ai_never_throws_what_it_cant_afford() -> String:
	for lv: int in DummyAI.LEVELS.size():
		for s: int in 4:
			var sim: FightSim = FightSim.new(300 + s)
			var ais: Array[DummyAI] = [DummyAI.new(s + 1), DummyAI.new(s + 50)]
			ais[0].level = lv
			ais[1].level = lv
			for i: int in 2: # start worn down, so it comes up often
				sim.fighter(i).max_stamina = 6000
				sim.fighter(i).stamina = 2500
			for k: int in 3600:
				var before: Array[int] = [sim.fighter(0).stamina, sim.fighter(1).stamina]
				for e: Dictionary in sim.step(ais[0].think(sim.state, 0, DummyAI.MODE_SPAR),
						ais[1].think(sim.state, 1, DummyAI.MODE_SPAR)):
					if e["type"] == "gassed":
						return "level %d seed %d: gassed itself out" % [lv, s]
					if e["type"] == "strike_start" and before[int(e["fighter"])] \
							< int(MoveDB.get_move(int(e["move"]))["stamina_cost"]):
						return "level %d seed %d: threw a strike it couldn't pay for" % [lv, s]
				if sim.state.winner != -1:
					break
	return ""


## Held at one stamina level against a player who stands there, summed over `seeds` seeds.
static func _ai_at_stamina(pm: int, p1_pm: int, level: int, frames: int, seeds: int = 6) -> Dictionary:
	var r: Dictionary = {"strikes": 0, "cost": 0, "dist": 0, "frames": 0, "noticed": 0, "strafe": 0}
	for s: int in seeds:
		var sim: FightSim = FightSim.new(60 + s)
		var ai: DummyAI = DummyAI.new(60 + s)
		ai.level = level
		for k: int in frames:
			for i: int in 2:
				var f: FighterState = sim.fighter(i)
				f.stamina = f.max_stamina * (pm if i == 1 else p1_pm) / 1000
				f.hp_head = f.cap_head # keep the fight even: only stamina differs
				f.hp_body = f.cap_body
				f.hp_legs = f.cap_legs
				f.burst_head = 0 # ...and no knockdowns: the count and the walk back would drown what is measured
				f.burst_body = 0
				f.stun = 0
			var b: int = ai.think(sim.state, 1, DummyAI.MODE_SPAR)
			for e: Dictionary in sim.step(0, b):
				if e["type"] == "strike_start" and int(e["fighter"]) == 1:
					r["strikes"] = int(r["strikes"]) + 1
					r["cost"] = int(r["cost"]) + int(MoveDB.get_move(int(e["move"]))["stamina_cost"])
			if b & (FightInput.MOVE_LEFT | FightInput.MOVE_RIGHT):
				r["strafe"] = int(r["strafe"]) + 1
			if bool(ai.get("_opp_tired")):
				r["noticed"] = int(r["noticed"]) + 1
			r["dist"] = int(r["dist"]) + CombatMath.isqrt(CombatMath.dist_sq(sim.fighter(0).pos_x,
				sim.fighter(0).pos_y, sim.fighter(1).pos_x, sim.fighter(1).pos_y))
			r["frames"] = int(r["frames"]) + 1
			if sim.state.winner != -1:
				break
	return r


static func test_tired_ai_backs_off_and_throws_cheap() -> String:
	var fresh: Dictionary = _ai_at_stamina(900, 900, DummyAI.LEVEL_RANKED, 1200)
	var tired: Dictionary = _ai_at_stamina(220, 900, DummyAI.LEVEL_RANKED, 1200)
	if int(tired["strikes"]) == 0:
		return "a tired AI should still throw now and then"
	if int(tired["strikes"]) * 10 > int(fresh["strikes"]) * 7:
		return "a tired AI should throw a lot less (%d vs %d)" % [tired["strikes"], fresh["strikes"]]
	var ct: int = int(tired["cost"]) / int(tired["strikes"])
	var cf: int = int(fresh["cost"]) / int(fresh["strikes"])
	if ct >= cf:
		return "a tired AI should throw cheaper strikes (%d vs %d)" % [ct, cf]
	if int(tired["dist"]) / int(tired["frames"]) < int(fresh["dist"]) / int(fresh["frames"]) + 150:
		return "a tired AI should keep its distance (%d vs %d mm)" % [
			int(tired["dist"]) / int(tired["frames"]), int(fresh["dist"]) / int(fresh["frames"])]
	if int(tired["strafe"]) * 4 < int(tired["frames"]):
		return "a tired AI should circle"
	return ""


static func test_ai_presses_a_tired_player() -> String:
	var fresh: Dictionary = _ai_at_stamina(900, 900, DummyAI.LEVEL_RANKED, 1200, 36) # (5-12% more: six seeds can hide it)
	var tired: Dictionary = _ai_at_stamina(900, 200, DummyAI.LEVEL_RANKED, 1200, 36)
	if int(fresh["noticed"]) > 0:
		return "it should not think a fresh player is tired"
	if int(tired["strikes"]) <= int(fresh["strikes"]):
		return "it should throw more at a tired player (%d vs %d)" % [tired["strikes"], fresh["strikes"]]
	var am: Dictionary = _ai_at_stamina(900, 200, DummyAI.LEVEL_AMATEUR, 300)
	var ch: Dictionary = _ai_at_stamina(900, 200, DummyAI.LEVEL_CHAMPION, 300)
	if int(ch["noticed"]) <= int(am["noticed"]):
		return "a Champion should notice sooner than an Amateur (%d vs %d)" % [ch["noticed"], am["noticed"]]
	if int(_ai_at_stamina(220, 200, DummyAI.LEVEL_CHAMPION, 300)["noticed"]) > 0:
		return "it should not go after a tired player while it is saving energy itself"
	return ""


# --------------------------------------------------------------------------- the CPU reads combinations

## [share of the last jabs it expected something behind, clean crosses of the last ten] for a man who throws
## `behind` after every jab (0 = nothing), against a Champion held at 850 mm.
static func _cpu_after_jabs(behind: int) -> Array[int]:
	var expected: int = 0
	var clean: int = 0
	var jabs: int = 0
	for t: int in 8:
		var sim: FightSim = FightSim.new(300 + t)
		var ai: DummyAI = DummyAI.new(40 + t * 13)
		ai.level = DummyAI.LEVEL_CHAMPION
		for k: int in 20 * 80:
			for i: int in 2:
				var f: FighterState = sim.fighter(i)
				f.pos_x = 0
				f.pos_y = 425 - 850 * i
				f.stamina = f.max_stamina
				f.hp_head = f.cap_head
				f.burst_head = 0
				f.stun = 0
			ai._idle = 60 # (nothing of its own, only answers)
			var at: int = k % 80
			# (What it would hit back with stays in its hands: held here he can't get away from it, and out cold he throws no combinations.)
			var its: int = ai.think(sim.state, 1, DummyAI.MODE_SPAR) & ~(FightInput.LEAD | FightInput.REAR | FightInput.KICK_LEAD | FightInput.KICK_REAR)
			var ev: Array[Dictionary] = sim.step(FightInput.LEAD if at == 20 else (behind if at == 25 else 0), its)
			if k < 10 * 80:
				continue
			if at == 21 and sim.fighter(0).last_move == MoveDB.JAB:
				jabs += 1
				expected += 1 if ai._more else 0
			var hit: Dictionary = find(ev, "hit")
			if not hit.is_empty() and int(hit["attacker"]) == 0 and int(hit["move"]) == MoveDB.CROSS:
				clean += 1
	return [100 * expected / maxi(1, jabs), clean]


static func test_cpu_learns_his_combinations() -> String:
	var lone: Array[int] = _cpu_after_jabs(0)
	var twos: Array[int] = _cpu_after_jabs(FightInput.REAR)
	if lone[0] > 5:
		return "nothing ever follows his jab, and it still expects something %d%% of the time" % lone[0]
	if twos[0] < 45:
		return "ten one-twos and it expects the cross behind only %d%% of the jabs" % twos[0]
	return ""


## Blocked and nothing more coming: the better it is, the more often it hits back at once.
static func test_cpu_counters_off_a_block() -> String:
	var share: Array[int] = []
	for lv: int in [DummyAI.LEVEL_AMATEUR, DummyAI.LEVEL_CONTENDER, DummyAI.LEVEL_CHAMPION]:
		var blocked: int = 0
		var back: int = 0
		for t: int in 60:
			var sim: FightSim = make_sim(850)
			var ai: DummyAI = DummyAI.new(500 + t * 7)
			ai.level = lv
			var done: int = -1
			for k: int in 60:
				ai._idle = 60
				var b: int = ai.think(sim.state, 1, DummyAI.MODE_SPAR)
				if done < 0:
					b = FightInput.BLOCK # (made to block the cross; what it does then is its own idea)
				var ev: Array[Dictionary] = sim.step(FightInput.REAR if k == 5 else 0, b)
				if not find(ev, "blocked").is_empty():
					blocked += 1
					done = k
				var st: Dictionary = find(ev, "strike_start")
				if done >= 0 and not st.is_empty() and int(st["fighter"]) == 1:
					back += 1
					break
		share.append(100 * back / maxi(1, blocked))
	if share[0] >= share[1] or share[1] >= share[2] or share[2] < 60:
		return "hit back off a block: Amateur %d%%, Contender %d%%, Champion %d%%" % share
	return ""


# --------------------------------------------------------------------------- the CPU brawls (phase 4)

## CPU v the same CPU: [clean hits that locked him, answered within 30 frames, strikes of his that went through a hit].
static func _brawl_stats(level: int) -> Array[int]:
	var n: Array[int] = [0, 0, 0]
	for sd: int in 6:
		var sim: FightSim = FightSim.new(900 + sd)
		var ai: Array[DummyAI] = [DummyAI.new(sd + 1), DummyAI.new(sd + 70)]
		ai[0].level = level
		ai[1].level = level
		var hit_at: Array[int] = [-1, -1]
		for k: int in 5400:
			for e: Dictionary in sim.step(ai[0].think(sim.state, 0, DummyAI.MODE_SPAR), ai[1].think(sim.state, 1, DummyAI.MODE_SPAR)):
				if e["type"] == "hit":
					var d: int = e["defender"]
					if bool(e["absorbed"]):
						n[2] += 1
					else:
						n[0] += 1
						hit_at[d] = sim.state.frame
				elif e["type"] == "strike_start" and hit_at[int(e["fighter"])] >= 0:
					if sim.state.frame - hit_at[int(e["fighter"])] <= 30:
						n[1] += 1
					hit_at[int(e["fighter"])] = -1
			if sim.state.winner != -1:
				break
	return n


static func test_better_ai_answers_a_hit_sooner() -> String:
	var share: Array[int] = []
	for lv: int in [DummyAI.LEVEL_AMATEUR, DummyAI.LEVEL_CHAMPION]:
		var n: Array[int] = _brawl_stats(lv)
		if n[2] == 0:
			return "%s never punched through anything" % DummyAI.LEVEL_NAMES[lv]
		share.append(n[1] * 1000 / maxi(1, n[0]))
	if share[1] < share[0] + 50:
		return "a Champion should answer more hits within half a second (%d v %d per 1000)" % [share[1], share[0]]
	return ""


## What it picks to throw through a strike really lands: every hand strike of his, at its own pace.
static func test_ai_throws_through_only_what_it_can() -> String:
	var tried: int = 0
	for theirs: int in [FightInput.LEAD, FightInput.REAR, FightInput.LEAD | FightInput.MOD_HOOK, FightInput.REAR | FightInput.MOD_HOOK,
			FightInput.REAR | FightInput.MOD_BODY, FightInput.REAR | FightInput.MOD_CLOSE]:
		for delay: int in [3, 6, 9]:
			var sim: FightSim = make_sim(850)
			var ai: DummyAI = DummyAI.new(1)
			sim.step(theirs, 0)
			var o: FighterState = sim.fighter(0)
			var pick: int = ai._throw_through(sim.fighter(1), o, int(MoveDB.get_move(o.move_id)["windup"]) - delay, 850)
			if pick == 0:
				continue
			tried += 1
			var landed: bool = false
			for k: int in range(1, 45):
				for e: Dictionary in sim.step(0, pick if k == delay else 0):
					if e["type"] == "hit" and int(e["attacker"]) == 1:
						landed = true
			if not landed:
				return "strike %d into %d after %d frames: his never landed" % [pick, theirs, delay]
	return "" if tried >= 4 else "it hardly ever finds anything to throw (%d of 18)" % tried


## Head kicks go where there is a head to kick: at low hands, never into a high guard, and with room for the leg.
static func test_ai_head_kicks_make_sense() -> String:
	var kicks: Dictionary = {}
	for guard: int in [FightInput.BLOCK, FightInput.BLOCK | FightInput.MOD_BODY]:
		kicks[guard] = 0
		for sd: int in 48: # (a kick every other fight: 12 of them said nothing, 4 to 8 with the same CPU)
			var sim: FightSim = make_sim(1000)
			var ai: DummyAI = DummyAI.new(sd + 1)
			ai.level = DummyAI.LEVEL_CHAMPION
			for k: int in 1500:
				sim.fighter(0).guard = Cfg.MAX_GUARD
				sim.fighter(0).hp_head = Cfg.MAX_HP_HEAD
				sim.fighter(0).hp_body = Cfg.MAX_HP_BODY
				for e: Dictionary in sim.step(guard, ai.think(sim.state, 1, DummyAI.MODE_SPAR)):
					if e["type"] == "strike_start" and int(e["fighter"]) == 1 \
							and (int(e["move"]) == MoveDB.HEAD_KICK or int(e["move"]) == MoveDB.LEAD_HEAD_KICK):
						kicks[guard] = int(kicks[guard]) + 1
				if sim.state.winner != -1:
					break
	var high: int = kicks[FightInput.BLOCK]
	var low: int = kicks[FightInput.BLOCK | FightInput.MOD_BODY]
	print("    head kicks: %d over a low guard, %d at a high one" % [low, high])
	if low < 24 or low <= high * 2:
		return "it should kick over a low guard, not into a high one (%d v %d)" % [low, high]
	return ""

# --------------------------------------------------------------------------- stats and judges

static func test_stats_count_thrown_landed_and_damage() -> String:
	var sim: FightSim = make_sim(850)
	run(sim, 60, {1: FightInput.LEAD, 30: FightInput.REAR}, {})
	var st: Array[int] = sim.state.stats
	if st[Scoring.stat_index(0, 1, Scoring.THROWN)] != 2:
		return "expected 2 thrown, got %d" % st[Scoring.stat_index(0, 1, Scoring.THROWN)]
	if st[Scoring.stat_index(0, 1, Scoring.LANDED)] != 2 or st[Scoring.stat_index(0, 1, Scoring.HEAD)] != 2:
		return "expected 2 landed to the head"
	if st[Scoring.stat_index(0, 1, Scoring.SIG_LANDED)] != 1:
		return "only the cross should be significant (got %d)" % st[Scoring.stat_index(0, 1, Scoring.SIG_LANDED)]
	var dmg: int = Cfg.MAX_HP_HEAD - sim.fighter(1).hp_head
	if absi(st[Scoring.stat_index(0, 1, Scoring.DAMAGE)] - dmg) > 2:
		return "damage stat %d should match damage done %d" % [st[Scoring.stat_index(0, 1, Scoring.DAMAGE)], dmg]
	return ""


static func test_judges_ten_point_must() -> String:
	var st: Array[int] = Scoring.new_stats()
	# P1 clearly wins round 1.
	st[Scoring.stat_index(0, 1, Scoring.DAMAGE)] = 400
	st[Scoring.stat_index(0, 1, Scoring.SIG_LANDED)] = 12
	st[Scoring.stat_index(0, 1, Scoring.LANDED)] = 20
	st[Scoring.stat_index(1, 1, Scoring.DAMAGE)] = 250
	st[Scoring.stat_index(1, 1, Scoring.SIG_LANDED)] = 7
	st[Scoring.stat_index(1, 1, Scoring.LANDED)] = 14
	for j: int in Scoring.JUDGES:
		var sc: Array[int] = Scoring.score_round(st, j, 1)
		if sc[0] != 10 or sc[1] != 9:
			return "judge %d should score 10-9 P1, got %s" % [j, str(sc)]
	# Two knockdowns make it 10-8.
	st[Scoring.stat_index(0, 1, Scoring.KD)] = 2
	if Scoring.score_round(st, 0, 1)[1] != 8:
		return "two knockdowns should be 10-8"
	# Dead even = 10-10.
	var even: Array[int] = Scoring.new_stats()
	even[Scoring.stat_index(0, 2, Scoring.DAMAGE)] = 300
	even[Scoring.stat_index(1, 2, Scoring.DAMAGE)] = 301
	if Scoring.score_round(even, 1, 2) != [10, 10]:
		return "an even round should be 10-10"
	return ""


static func _cards(rows: Array) -> Array[int]:
	# rows[judge][round] = [p1, p2]
	var c: Array[int] = Scoring.new_cards()
	for j: int in rows.size():
		for r: int in (rows[j] as Array).size():
			c[Scoring.card_index(j, r + 1, 0)] = int(rows[j][r][0])
			c[Scoring.card_index(j, r + 1, 1)] = int(rows[j][r][1])
	return c


static func test_decision_kinds() -> String:
	var p1: Array = [[10, 9], [10, 9], [9, 10]]   # 29-28 P1
	var p2: Array = [[9, 10], [9, 10], [10, 9]]   # 28-29 P2
	var ev: Array = [[10, 9], [9, 10], [10, 10]]  # 29-29
	var cases: Array = [
		[[p1, p1, p1], 0, Scoring.DEC_UNANIMOUS],
		[[p1, p2, p1], 0, Scoring.DEC_SPLIT],
		[[p1, p1, ev], 0, Scoring.DEC_MAJORITY],
		[[p2, ev, p2], 1, Scoring.DEC_MAJORITY],
		[[p1, p2, ev], 2, Scoring.DEC_DRAW],
		[[ev, ev, p1], 2, Scoring.DEC_DRAW],
	]
	for c: Array in cases:
		var d: Array[int] = Scoring.decide(_cards(c[0]), 3)
		if d[0] != int(c[1]) or d[1] != int(c[2]):
			return "cards %s should give winner %d kind %d, got %s" % [str(c[0]), int(c[1]), int(c[2]), str(d)]
	return ""


static func test_full_fight_goes_to_the_judges() -> String:
	# P1 keeps jabbing from range for three rounds; P2 does nothing. P1 must win a unanimous
	# decision with every round scored.
	var sim: FightSim = make_sim(900)
	var k: int = 0
	var end: Dictionary = {}
	while sim.state.winner == -1 and k < 30000:
		k += 1
		var b: int = FightInput.LEAD if k % 70 == 1 else 0
		for e: Dictionary in sim.step(b, 0):
			if e["type"] == "fight_end":
				end = e
	if end.is_empty():
		return "fight never ended"
	if int(end["result"]) != FightState.RESULT_DECISION:
		return "expected a decision, got result %d" % int(end["result"])
	if sim.state.winner != 0 or sim.state.decision != Scoring.DEC_UNANIMOUS:
		return "P1 should win a unanimous decision (winner %d, kind %d)" % [sim.state.winner, sim.state.decision]
	if sim.state.rounds_scored != Cfg.ROUNDS:
		return "all %d rounds should be scored, got %d" % [Cfg.ROUNDS, sim.state.rounds_scored]
	return ""


# --------------------------------------------------------------------------- finishes

static func test_damage_burst_takes_a_knee() -> String:
	# Plenty of health left, but a burst of recent head damage drops him to a knee (flash KD).
	var sim: FightSim = make_sim(850)
	var d: FighterState = sim.fighter(1)
	d.burst_head = Cfg.BURST_FLASH_HEAD - 20
	var ev: Array[Dictionary] = run(sim, 20, {1: FightInput.REAR}, {})
	var kd: Dictionary = find(ev, "knockdown")
	if kd.is_empty():
		return "a burst over the flash line should knock him down"
	if int(kd["kind"]) != 1 or d.kd_kind != 1:
		return "burst knockdown should be a knee knockdown"
	if d.kd_timer > Cfg.KNOCKDOWN_KNEE_FRAMES or d.hp_head <= 0:
		return "knee knockdown: shorter count, health left (timer %d, head %d)" % [d.kd_timer, d.hp_head]
	# Burst fades: the same cross a few seconds later does nothing special.
	sim = make_sim(850)
	sim.fighter(1).burst_head = Cfg.BURST_FLASH_HEAD - 20
	run(sim, 200, {}, {})
	ev = run(sim, 20, {1: FightInput.REAR}, {})
	if not find(ev, "knockdown").is_empty():
		return "accumulated damage should fade over time"
	return ""


static func test_neutral_corner_during_count() -> String:
	var sim: FightSim = make_sim(850)
	sim.fighter(1).hp_head = 30
	run(sim, 30, {1: FightInput.LEAD}, {})
	if sim.fighter(1).kd_timer == 0:
		return "setup: P2 should be down"
	run(sim, Cfg.KNOCKDOWN_FRAMES - 40, {}, {}, FightInput.MOVE_FWD, 0) # P1 tries to stand over him (he has a look first, then goes)
	var r: int = Cfg.RING_RADIUS_MM * Cfg.NEUTRAL_CORNER_PERMILLE / 1000
	var d: int = dist(sim)
	if d < r:
		return "standing fighter should be sent to the far side (dist %d, want >= %d)" % [d, r]
	return ""


static func test_corner_recovers_lasting_damage() -> String:
	var sim: FightSim = make_sim(2000)
	var f: FighterState = sim.fighter(0)
	f.cap_head = 600
	f.max_stamina = 6000
	sim.state.round_frames_left = 2
	run(sim, 3, {}, {})
	if sim.state.break_frames_left <= 0:
		return "setup: should be in the break"
	if f.cap_head <= 600 or f.max_stamina <= 6000:
		return "the corner should restore some lasting damage (cap %d, max stamina %d)" % [f.cap_head, f.max_stamina]
	return ""


static func test_knockdown_when_head_empty() -> String:
	var sim: FightSim = make_sim(850)
	sim.fighter(1).hp_head = 30
	var ev: Array[Dictionary] = run(sim, 20, {1: FightInput.LEAD}, {})
	if find(ev, "knockdown").is_empty():
		return "expected a knockdown"
	if sim.fighter(1).kd_timer <= 0 or sim.fighter(1).knockdowns != 1:
		return "fighter should be down with 1 knockdown"
	ev = run(sim, Cfg.KNOCKDOWN_FRAMES + 5, {}, {})
	if find(ev, "kd_recover").is_empty():
		return "fighter should get back up"
	if sim.fighter(1).hp_head < Cfg.MAX_HP_HEAD * Cfg.KNOCKDOWN_RECOVER_HP_PERMILLE / 1000:
		return "head health should recover to the floor after a knockdown"
	return ""


## Knocks P2 down with `beating` recent damage on him, lets him rise, returns the sim.
static func _kd_and_rise(beating: int, earlier_kds: int = 0) -> FightSim:
	var sim: FightSim = make_sim(850)
	var d: FighterState = sim.fighter(1)
	d.recent_damage = beating
	d.round_knockdowns = earlier_kds
	d.hp_head = 30
	run(sim, 20, {1: FightInput.LEAD}, {})
	run(sim, Cfg.KNOCKDOWN_FRAMES + 2, {}, {})
	# Then both walk back to their corners and the referee restarts it.
	var guard: int = 0
	while sim.state.kd_reset > 0 and guard < Cfg.CORNER_RESET_MAX_FRAMES + 10:
		sim.step(0, 0)
		guard += 1
	return sim


static func test_knockdown_recovery_depends_on_damage() -> String:
	var light: FightSim = _kd_and_rise(0)
	var heavy: FightSim = _kd_and_rise(700)
	if light.fighter(1).kd_timer != 0 or heavy.fighter(1).kd_timer != 0:
		return "setup: both should be back up"
	var floor_hp: int = Cfg.MAX_HP_HEAD * Cfg.KNOCKDOWN_RECOVER_HP_PERMILLE / 1000
	var gl: int = light.fighter(1).hp_head - floor_hp
	var gh: int = heavy.fighter(1).hp_head - floor_hp
	if gl < Cfg.KD_RECOVER_MIN - 5:
		return "even a flash knockdown should give a little back (%d)" % gl
	if gh <= gl + 50:
		return "a fighter who took a beating should recover more (heavy +%d vs light +%d)" % [gh, gl]
	if gh > Cfg.KD_RECOVER_MAX + 10:
		return "recovery must be capped (+%d)" % gh
	var second: FightSim = _kd_and_rise(700, 1)
	var g2: int = second.fighter(1).hp_head - floor_hp
	if absi(g2 * 2 - gh) > 12:
		return "a second knockdown in the round should give back about half (+%d vs +%d)" % [g2, gh]
	return ""


static func test_regaining_footing_window() -> String:
	var sim: FightSim = _kd_and_rise(400)
	var d: FighterState = sim.fighter(1)
	if d.kd_protect <= 0:
		return "should be regaining footing right after getting up"
	sim.fighter(0).pos_x = 0; sim.fighter(0).pos_y = 500
	d.pos_x = 0; d.pos_y = -500
	sim.fighter(0).move_id = MoveDB.NONE
	# Clean hits still land and hurt (not invincible), just a bit less.
	var before: int = d.hp_head
	var ev: Array[Dictionary] = run(sim, 16, {1: FightInput.REAR}, {})
	if find(ev, "hit").is_empty() or d.hp_head >= before:
		return "a cross should still land and hurt"
	var protected_dmg: int = before - d.hp_head
	var fresh: FightSim = make_sim(850)
	fresh.fighter(1).hp_head = before
	run(fresh, 16, {1: FightInput.REAR}, {})
	var normal_dmg: int = before - fresh.fighter(1).hp_head
	if protected_dmg >= normal_dmg:
		return "hits should do less while regaining footing (%d vs %d)" % [protected_dmg, normal_dmg]
	# No flash knockdown from a burst during the window.
	run(sim, 20, {}, {})
	d.burst_head = Cfg.BURST_FLASH_HEAD + 100
	ev = run(sim, 16, {1: FightInput.LEAD}, {})
	if not find(ev, "knockdown").is_empty() and d.hp_head > 0:
		return "no flash knockdowns while regaining footing"
	run(sim, Cfg.KD_PROTECT_FRAMES + 5, {}, {})
	if d.kd_protect != 0:
		return "the window must end"
	return ""


static func test_recent_damage_fades() -> String:
	var sim: FightSim = make_sim(3000)
	sim.fighter(1).recent_damage = 500
	run(sim, 600, {}, {})
	var left: int = sim.fighter(1).recent_damage
	if left > 250 or left < 100:
		return "recent damage should fade over ~10 s (500 -> %d after 10 s)" % left
	return ""


static func test_three_knockdowns_is_tko() -> String:
	var sim: FightSim = make_sim(850)
	sim.fighter(1).hp_head = 30
	sim.fighter(1).knockdowns = 2
	sim.fighter(1).round_knockdowns = 2
	var ev: Array[Dictionary] = run(sim, 20, {1: FightInput.LEAD}, {})
	if find(ev, "tko").is_empty():
		return "third knockdown in a round should be a TKO"
	if sim.state.winner != 0 or sim.state.result != FightState.RESULT_TKO:
		return "P1 should win by TKO"
	return ""


static func test_knockdown_stops_clock_and_resets_to_corners() -> String:
	var sim: FightSim = make_sim(850)
	sim.fighter(1).hp_head = 30
	var ev: Array[Dictionary] = run(sim, 20, {1: FightInput.LEAD}, {})
	if find(ev, "knockdown").is_empty() or sim.state.kd_reset == 0:
		return "setup: should be a knockdown with the clock stopped"
	var clock: int = sim.state.round_frames_left
	# During the count and the walk back: no clock, and the standing fighter can't attack.
	var presses: Dictionary = {}
	for k: int in range(1, 400, 9):
		presses[k] = FightInput.REAR
	var resumed: bool = false
	var hits: int = 0
	var frames: int = 0
	while frames < Cfg.KNOCKDOWN_FRAMES + Cfg.CORNER_RESET_MAX_FRAMES:
		var b: int = int(presses.get(frames % 400, 0))
		for e: Dictionary in sim.step(b, 0):
			if e["type"] == "fight_resumed":
				resumed = true
			if e["type"] == "hit" or e["type"] == "strike_start":
				hits += 1
		frames += 1
		if resumed:
			break
	if not resumed:
		return "the fight should resume after the reset"
	if hits > 0:
		return "no strikes while the clock is stopped (%d)" % hits
	if sim.state.round_frames_left != clock:
		return "the clock must stay stopped (%d -> %d)" % [clock, sim.state.round_frames_left]
	for i: int in 2:
		var mark: Array[int] = FightState.corner_mark(i)
		var f: FighterState = sim.fighter(i)
		if absi(f.pos_x - mark[0]) + absi(f.pos_y - mark[1]) > Cfg.CORNER_ARRIVE_MM * 2:
			return "fighter %d should be at his corner (%d, %d)" % [i, f.pos_x, f.pos_y]
	# Then the clock runs and strikes work again.
	run(sim, 30, {}, {})
	if sim.state.round_frames_left >= clock:
		return "the clock should run again"
	ev = run(sim, 10, {1: FightInput.REAR}, {})
	if find(ev, "strike_start").is_empty():
		return "strikes should work again after the restart"
	return ""


static func test_leg_kick_slip_is_not_a_knockdown() -> String:
	# A fighter walking in on chopped-up legs, sweep meter full: leg kicks should sweep him some of
	# the time, and when it's the full fall it isn't a knockdown.
	var slips: int = 0
	var sweeps: int = 0
	for sd: int in 40:
		var sim: FightSim = FightSim.new(sd)
		sim.state.fighters[0].pos_y = 650
		sim.state.fighters[1].pos_y = -650
		var d: FighterState = sim.fighter(1)
		d.hp_legs = 150
		d.cap_legs = 150
		d.sweep_build = Cfg.SWEEP_THRESHOLD
		var p2: Dictionary = {}
		for k: int in range(1, 40):
			p2[k] = FightInput.MOVE_FWD
		var ev: Array[Dictionary] = run(sim, 30, {1: FightInput.KICK_REAR}, {}, 0, FightInput.MOVE_FWD)
		if not find(ev, "swept").is_empty():
			sweeps += 1
		if not find(ev, "slipped_down").is_empty():
			slips += 1
			if d.round_knockdowns != 0 or d.knockdowns != 0 or d.kd_timer != 0:
				return "a slip must not count as a knockdown"
			if sim.state.kd_reset != 0:
				return "a slip must not stop the clock"
			if d.slip_timer <= 0:
				return "he should be down for a moment"
			# Can't be hit while down; back up after SLIP_FRAMES.
			var ev2: Array[Dictionary] = run(sim, 20, {1: FightInput.REAR}, {})
			if not find(ev2, "hit").is_empty():
				return "no hits on a fighter who slipped"
			ev2 = run(sim, Cfg.SLIP_FRAMES, {}, {})
			if find(ev2, "slip_up").is_empty() or d.slip_timer != 0:
				return "he should get up after the slip"
	if sweeps < 5 or sweeps > 35 or slips == 0:
		return "a leg kick on a moving, damaged fighter should sweep him sometimes (%d of 40, %d falls)" % [sweeps, slips]
	# Meter empty: never, however he's standing.
	for sd2: int in 20:
		var calm: FightSim = FightSim.new(sd2)
		calm.state.fighters[0].pos_y = 650
		calm.state.fighters[1].pos_y = -650
		if not find(run(calm, 30, {1: FightInput.KICK_REAR}, {}), "swept").is_empty():
			return "one leg kick on an empty sweep meter shouldn't sweep him"
	return ""


static func test_counter_on_empty_head_is_ko() -> String:
	var sim: FightSim = make_sim(850)
	sim.fighter(1).hp_head = 30
	var ev: Array[Dictionary] = run(sim, 20, {1: FightInput.LEAD}, {1: FightInput.KICK_REAR})
	if find(ev, "ko").is_empty():
		return "a counter that empties the head should be a clean KO"
	if sim.state.winner != 0 or sim.state.result != FightState.RESULT_KO:
		return "P1 should win by KO"
	var frame_at_end: int = sim.state.frame
	sim.step(FightInput.LEAD, 0)
	if sim.state.frame != frame_at_end:
		return "sim must stop after the fight ends"
	return ""


static func test_round_ends_in_decision() -> String:
	var sim: FightSim = make_sim(850)
	sim.state.round = Cfg.ROUNDS
	sim.state.round_frames_left = 40
	var ev: Array[Dictionary] = run(sim, 60, {1: FightInput.LEAD}, {})
	var end: Dictionary = find(ev, "fight_end")
	if end.is_empty() or int(end["result"]) != FightState.RESULT_DECISION:
		return "round clock should end the fight with a decision"
	if sim.state.winner != 0:
		return "P1 landed more and should win the decision"
	return ""


# --------------------------------------------------------------------------- balance / stagger

static func test_light_hit_only_flinches() -> String:
	var sim: FightSim = make_sim(850)
	var ev: Array[Dictionary] = run(sim, 30, {1: FightInput.LEAD}, {})
	if find(ev, "hit").is_empty():
		return "jab should land"
	if not find(ev, "stagger").is_empty():
		return "a jab on a fresh fighter should only flinch"
	return ""


static func test_solid_hit_staggers() -> String:
	var plain: FightSim = make_sim(850)
	var ev: Array[Dictionary] = run(plain, 3, {}, {})
	var sim: FightSim = make_sim(850)
	ev = run(sim, 30, {1: FightInput.REAR | FightInput.MOD_HOOK}, {})
	var st: Dictionary = find(ev, "stagger")
	if st.is_empty():
		return "a clean right hook should stagger"
	if bool(st["fall"]):
		return "one hook on a fresh fighter should not drop him"
	if sim.fighter(1).stun <= 0:
		return "hits should build the stun meter"
	return ""


static func test_stun_drains() -> String:
	var sim: FightSim = make_sim(3000)
	sim.fighter(1).stun = 600
	run(sim, 60, {}, {})
	if sim.fighter(1).stun >= 600:
		return "stun should drain while not getting hit"
	return ""


static func test_rattled_fighter_drops_with_health_left() -> String:
	var sim: FightSim = make_sim(850)
	sim.fighter(1).stun = 950
	sim.fighter(1).hp_legs = 250
	var ev: Array[Dictionary] = run(sim, 30, {1: FightInput.REAR | FightInput.MOD_HOOK}, {})
	if find(ev, "knockdown").is_empty():
		return "a hook on a rattled fighter with bad legs should knock him down"
	if sim.fighter(1).hp_head < Cfg.MAX_HP_HEAD / 2:
		return "this knockdown should come from balance, not an empty head"
	return ""


static func test_broken_guard_waits_then_rebuilds() -> String:
	var sim: FightSim = make_sim(3000)
	var f: FighterState = sim.fighter(1)
	f.guard = 0
	f.guard_broken = Cfg.GUARD_BREAK_FRAMES
	run(sim, Cfg.GUARD_BREAK_FRAMES - 5, {}, {})
	if f.guard != 0:
		return "no guard recovery for the first second after a break"
	run(sim, 20, {}, {})
	if f.guard <= 0:
		return "the guard should start rebuilding after the second"
	if f.guard > Cfg.MAX_GUARD / 3:
		return "it should rebuild gradually from empty, not jump back (%d)" % f.guard
	return ""


static func test_broken_guard_punches_weaker() -> String:
	var fresh: FightSim = make_sim(850)
	var broken: FightSim = make_sim(850)
	broken.fighter(0).guard = 0
	broken.fighter(0).guard_broken = 500
	var h1: Dictionary = find(run(fresh, 40, {1: FightInput.REAR}, {}), "hit")
	var h2: Dictionary = find(run(broken, 40, {1: FightInput.REAR}, {}), "hit")
	if h1.is_empty() or h2.is_empty():
		return "both should land"
	var expected: int = int(h1["damage"]) * Cfg.GUARD_BROKEN_POWER_PERMILLE / 1000
	if absi(int(h2["damage"]) - expected) > 1:
		return "broken guard should hit at 60%% (%d vs %d)" % [int(h2["damage"]), expected]
	return ""


static func test_dead_legs_crawl() -> String:
	var fresh: FightSim = make_sim(4000)
	var dead: FightSim = make_sim(4000)
	dead.fighter(0).hp_legs = 0
	dead.fighter(0).cap_legs = 0
	run(fresh, 60, {}, {}, FightInput.MOVE_FWD, 0)
	run(dead, 60, {}, {}, FightInput.MOVE_FWD, 0)
	var a: int = absi(fresh.fighter(0).pos_y - 2000)
	var b: int = absi(dead.fighter(0).pos_y - 2000)
	if b * 100 > a * 35:
		return "with no leg health you should move at about a quarter speed (%d vs %d mm)" % [b, a]
	return ""


# --------------------------------------------------------------------------- weight classes

static func _hook_on(victim_class: int) -> Dictionary:
	var sim: FightSim = make_sim(850)
	sim.fighter(1).weight_class = victim_class
	var x0: int = sim.fighter(1).pos_x
	var y0: int = sim.fighter(1).pos_y
	var ev: Array[Dictionary] = run(sim, 60, {1: FightInput.REAR | FightInput.MOD_HOOK}, {})
	var st: Dictionary = find(ev, "stagger")
	# (All the way he went: a hook hard enough to put him off balance drives him sideways as well as back.)
	return {"moved": int(Vector2(sim.fighter(1).pos_x - x0, sim.fighter(1).pos_y - y0).length()), "eff": int(st.get("eff", 0))}


static func test_heavies_absorb_lights_fly() -> String:
	var light: Dictionary = _hook_on(0)
	var heavy: Dictionary = _hook_on(2)
	if int(light["moved"]) <= int(heavy["moved"]):
		return "a light fighter should be knocked further (%d vs %d mm)" % [int(light["moved"]), int(heavy["moved"])]
	if int(light["eff"]) <= int(heavy["eff"]):
		return "the same hook should rock a light fighter more than a heavy one"
	return ""


static func test_heavies_hit_harder_and_walk_slower() -> String:
	var a: FightSim = make_sim(850)
	var b: FightSim = make_sim(850)
	a.fighter(0).weight_class = 0
	b.fighter(0).weight_class = 2
	var ha: Dictionary = find(run(a, 40, {1: FightInput.REAR}, {}), "hit")
	var hb: Dictionary = find(run(b, 40, {1: FightInput.REAR}, {}), "hit")
	if int(hb["damage"]) <= int(ha["damage"]):
		return "heavy cross should hit harder than light"
	var la: FightSim = make_sim(4000)
	var hv: FightSim = make_sim(4000)
	la.fighter(0).weight_class = 0
	hv.fighter(0).weight_class = 2
	run(la, 40, {}, {}, FightInput.MOVE_FWD, 0)
	run(hv, 40, {}, {}, FightInput.MOVE_FWD, 0)
	if absi(hv.fighter(0).pos_y - 2000) >= absi(la.fighter(0).pos_y - 2000):
		return "heavy should cover less ground than light"
	return ""


# --------------------------------------------------------------------------- cage

static func test_knocked_into_cage_bounces() -> String:
	var sim: FightSim = make_sim(850)
	var limit: int = Cage.corner_mm(Cfg.FIGHTER_RADIUS_MM) # (the y axis runs into a corner)
	# Put P2 with his back to the fence and teep him into it.
	sim.fighter(1).pos_y = -(limit - 60)
	sim.fighter(0).pos_y = -(limit - 60) + 1050
	var ev: Array[Dictionary] = run(sim, 60, {1: FightInput.TEEP_CHORD}, {})
	if find(ev, "hit").is_empty():
		return "teep should land"
	if find(ev, "cage").is_empty():
		return "being driven into the fence should bounce off it"
	if absi(sim.fighter(1).pos_y) > limit:
		return "never through the fence"
	return ""


# --------------------------------------------------------------------------- hitstop

static func _stop_after_hit(strike: int) -> int:
	var sim: FightSim = make_sim(850)
	for k: int in range(1, 60):
		for e: Dictionary in sim.step(strike if k == 1 else 0, 0):
			if e["type"] == "hit":
				return sim.state.hitstop
	return -1


static func test_hitstop_freezes_both_fighters() -> String:
	var sim: FightSim = make_sim(850)
	var landed: bool = false
	for k: int in range(1, 60):
		for e: Dictionary in sim.step(FightInput.REAR if k == 1 else 0, 0):
			if e["type"] == "hit":
				landed = true
		if landed:
			break
	if not landed or sim.state.hitstop <= 0:
		return "a clean hit should start hitstop"
	var a_frame: int = sim.fighter(0).move_frame
	var b_stun: int = sim.fighter(1).hitstun
	var clock: int = sim.state.round_frames_left
	sim.step(0, FightInput.MOVE_BACK)
	if sim.fighter(0).move_frame != a_frame or sim.fighter(1).hitstun != b_stun:
		return "nothing should advance during hitstop"
	if sim.state.round_frames_left != clock:
		return "the clock should hold during hitstop"
	return ""


static func test_heavier_hits_freeze_longer() -> String:
	var jab: int = _stop_after_hit(FightInput.LEAD)
	var hook: int = _stop_after_hit(FightInput.REAR | FightInput.MOD_HOOK)
	if jab <= 0 or hook <= jab:
		return "a right hook should freeze longer than a jab (%d vs %d)" % [hook, jab]
	return ""


static func test_press_during_hitstop_comes_out() -> String:
	var sim: FightSim = make_sim(850)
	var landed_at: int = -1
	for k: int in range(1, 60):
		for e: Dictionary in sim.step(FightInput.LEAD if k == 1 else 0, 0):
			if e["type"] == "hit":
				landed_at = k
		if landed_at > 0:
			break
	# Press cross during the freeze; it should cancel the jab as soon as the freeze ends.
	sim.step(FightInput.REAR, 0)
	var ev: Array[Dictionary] = run(sim, 30, {}, {})
	for e: Dictionary in ev:
		if e["type"] == "strike_start" and int(e["move"]) == MoveDB.CROSS:
			return ""
	return "a cross pressed during hitstop should come out after it"


# --------------------------------------------------------------------------- rounds

static func _finish_round(sim: FightSim) -> Array[Dictionary]:
	sim.state.round_frames_left = 2
	var out: Array[Dictionary] = []
	for k: int in 2 + Cfg.REST_WALK_MAX_FRAMES + Cfg.ROUND_BREAK_FRAMES + 2:
		var ev: Array[Dictionary] = sim.step(0, 0)
		out.append_array(ev)
		if not find(ev, "round_start").is_empty():
			break
	out.append_array(run(sim, 1, {}, {}))
	return out


static func test_round_break_and_next_round() -> String:
	var sim: FightSim = make_sim(850)
	var ev: Array[Dictionary] = _finish_round(sim)
	if find(ev, "round_end").is_empty() or find(ev, "round_start").is_empty():
		return "round should end and the next one start"
	if sim.state.round != 2 or sim.state.round_frames_left < Cfg.ROUND_FRAMES - 5:
		return "should be early in round 2 (round %d)" % sim.state.round
	if sim.fighter(0).pos_y != Cfg.START_DISTANCE_MM / 2:
		return "fighters should be back on their marks"
	return ""


static func test_no_fighting_during_break() -> String:
	var sim: FightSim = make_sim(850)
	sim.state.round_frames_left = 2
	run(sim, 3, {}, {})
	if sim.state.break_frames_left <= 0:
		return "should be in the break"
	var ev: Array[Dictionary] = run(sim, 30, {2: FightInput.LEAD, 10: FightInput.REAR}, {},
		FightInput.MOVE_FWD, 0)
	if not find(ev, "strike_start").is_empty():
		return "no strikes between rounds"
	return ""


static func test_knockdowns_reset_each_round() -> String:
	var sim: FightSim = make_sim(850)
	sim.fighter(1).knockdowns = 2
	sim.fighter(1).round_knockdowns = 2
	_finish_round(sim)
	if sim.fighter(1).round_knockdowns != 0 or sim.fighter(1).knockdowns != 2:
		return "round count should reset, fight total should stay"
	# A knockdown in the new round is only the first of that round: no TKO.
	sim.fighter(0).pos_y = 425
	sim.fighter(1).pos_y = -425
	sim.fighter(1).hp_head = 30
	var ev: Array[Dictionary] = run(sim, 20, {1: FightInput.LEAD}, {})
	if find(ev, "knockdown").is_empty():
		return "expected a knockdown in round 2"
	if not find(ev, "tko").is_empty() or sim.state.winner != -1:
		return "2 knockdowns last round + 1 this round must not be a TKO"
	return ""


static func test_saved_by_the_bell() -> String:
	var sim: FightSim = make_sim(850)
	sim.fighter(1).hp_head = 30
	run(sim, 20, {1: FightInput.LEAD}, {})
	if sim.fighter(1).kd_timer <= 0:
		return "should be down"
	var ev: Array[Dictionary] = _finish_round(sim)
	if sim.fighter(1).kd_timer != 0 or find(ev, "kd_recover").is_empty():
		return "the bell should get the downed fighter up"
	if sim.state.winner != -1:
		return "fight should continue"
	return ""


static func test_decision_only_after_last_round() -> String:
	var sim: FightSim = make_sim(850)
	run(sim, 30, {1: FightInput.LEAD}, {})
	for r: int in range(1, Cfg.ROUNDS):
		_finish_round(sim)
		if sim.state.winner != -1:
			return "fight ended early after round %d" % r
	sim.state.round_frames_left = 2
	var ev: Array[Dictionary] = run(sim, 5, {}, {})
	var end: Dictionary = find(ev, "fight_end")
	if end.is_empty() or int(end["result"]) != FightState.RESULT_DECISION:
		return "decision should come after round %d" % Cfg.ROUNDS
	return ""


static func test_determinism_across_rounds() -> String:
	var frames: int = 900
	var in1: PackedInt64Array = random_inputs(31, frames)
	var in2: PackedInt64Array = random_inputs(32, frames)
	var a: FightSim = FightSim.new(7)
	var b: FightSim = FightSim.new(7)
	a.state.round_frames_left = 300
	b.state.round_frames_left = 300
	for k: int in frames:
		a.step(in1[k], in2[k])
		b.step(in1[k], in2[k])
		if a.state.checksum() != b.state.checksum():
			return "diverged at frame %d (round transition)" % k
	if a.state.round < 2:
		return "test should have crossed into round 2"
	return ""


# --------------------------------------------------------------------------- stamina delay

static func test_empty_tank_waits_a_second() -> String:
	var sim: FightSim = make_sim(2000)
	sim.fighter(0).stamina = 100
	sim.step(FightInput.REAR, 0) # cross costs more than 100: tank empties
	if sim.fighter(0).stamina != 0:
		return "tank should be empty"
	run(sim, 50, {}, {})
	if sim.fighter(0).stamina != 0:
		return "no recovery for a second after emptying (got %d)" % sim.fighter(0).stamina
	run(sim, 80, {}, {})
	if sim.fighter(0).stamina <= 0:
		return "recovery should resume after the pause"
	return ""


static func test_spamming_pauses_recovery() -> String:
	var sim: FightSim = make_sim(2000)
	sim.fighter(0).stamina = 5000
	run(sim, MoveDB.total_frames(MoveDB.JAB) + 2, {1: FightInput.LEAD}, {})
	if sim.fighter(0).move_id != MoveDB.NONE:
		return "jab should be finished"
	# The jab is over, but recovery stays paused for a moment after the strike.
	var before: int = sim.fighter(0).stamina
	sim.step(0, 0)
	if sim.fighter(0).stamina != before:
		return "recovery should stay paused briefly after a strike"
	run(sim, 30, {}, {})
	if sim.fighter(0).stamina <= before:
		return "recovery should resume"
	return ""


# --------------------------------------------------------------------------- footwork

static func test_ring_keeps_fighters_inside() -> String:
	var sim: FightSim = make_sim(2000)
	run(sim, 600, {}, {}, FightInput.MOVE_BACK, FightInput.MOVE_BACK)
	for i: int in 2:
		var f: FighterState = sim.fighter(i)
		if Cage.gap(f.pos_x, f.pos_y) < Cfg.FIGHTER_RADIUS_MM:
			return "fighter %d left the ring (%d mm from the fence)" % [i, Cage.gap(f.pos_x, f.pos_y)]
	return ""


## Somewhere outside or inside, in every direction: held inside the real, eight-sided fence, at the nearest spot, and the
## same (mirrored) answer whichever of the eight sides or corners it is.
static func test_the_fence_has_eight_sides() -> String:
	var keep: int = Cfg.FIGHTER_RADIUS_MM
	for x: int in range(-5200, 5201, 137):
		for y: int in range(-5200, 5201, 143):
			var at: Array[int] = Cage.hold(x, y, keep)
			if Cage.gap(at[0], at[1]) < keep:
				return "(%d, %d) is put %d mm from the fence" % [x, y, Cage.gap(at[0], at[1])]
			if Cage.gap(x, y) >= keep:
				if at[0] != x or at[1] != y:
					return "(%d, %d) is inside and should be left alone" % [x, y]
			else:
				if Cage.gap(at[0], at[1]) > keep + 3:
					return "(%d, %d) is pulled %d mm away from the fence" % [x, y, Cage.gap(at[0], at[1])]
				# It comes straight in: the way out points from there to where it was.
				var bx: int = x - at[0]
				var by: int = y - at[1]
				var d: int = CombatMath.isqrt(bx * bx + by * by)
				if d > 200 and (bx * at[2] + by * at[3]) / d < 920:
					return "(%d, %d) is moved sideways, to (%d, %d)" % [x, y, at[0], at[1]]
			var turned: Array[int] = Cage.hold(-x, -y, keep)
			var flipped: Array[int] = Cage.hold(y, x, keep)
			for k: int in 4:
				if turned[k] != -at[k] or flipped[k] != at[[1, 0, 3, 2][k]]:
					return "(%d, %d): not the same seen from the other side" % [x, y]
	# The middle of a side is nearer than a corner, and both can be reached.
	if Cage.corner_mm(keep) - (Cage.SIDE_MM - keep) < 200 or Cage.corner_mm(keep) < Cfg.RING_RADIUS_MM - keep - 60:
		return "a corner should stay a corner (%d mm from the middle)" % Cage.corner_mm(keep)
	for r: Array in [[0, 0, 1, 0, Cage.corner_mm(keep)], [0, 0, 5, 12, 3170], [0, 3000, 0, 7, Cage.corner_mm(keep) - 3000], [0, 3000, 0, -7, Cage.corner_mm(keep) + 3000]]:
		var room: int = Cage.room(r[0], r[1], r[2], r[3], keep)
		if absi(room - int(r[4])) > 12:
			return "from (%d, %d) toward (%d, %d) there is %d mm of room, not %d" % [r[0], r[1], r[2], r[3], room, r[4]]
	return ""


## Every place a fight puts a man on its own is well inside it.
static func test_marks_are_inside_the_fence() -> String:
	var marks: Array = []
	for i: int in 2:
		marks.append(FightState.start_mark(i))
		marks.append(FightState.rest_mark(i))
		marks.append([0, Cfg.CORNER_RESET_MM if i == 0 else -Cfg.CORNER_RESET_MM])
	var sim: FightSim = make_sim(900)
	for deg: int in range(0, 360, 15):
		sim.fighter(1).pos_x = int(3000.0 * sin(deg_to_rad(deg)))
		sim.fighter(1).pos_y = int(3000.0 * cos(deg_to_rad(deg)))
		marks.append(sim._neutral_spot(sim.fighter(1)))
	for at: Array in marks:
		if Cage.gap(at[0], at[1]) < Cfg.FIGHTER_RADIUS_MM + 300:
			return "the mark at (%d, %d) is %d mm from the fence" % [at[0], at[1], Cage.gap(at[0], at[1])]
	return ""


## Walked back, pressed and shoved into it from every direction: never through it, always up against it, no jumping about
## there, and the same fight turned half round for the other man.
static func test_nobody_leaves_the_cage_from_any_direction() -> String:
	for deg: int in range(0, 360, 9):
		var sims: Array[FightSim] = [make_sim(900), make_sim(900)]
		var x: int = int(2700.0 * sin(deg_to_rad(deg)))
		var y: int = int(2700.0 * cos(deg_to_rad(deg)))
		for k: int in 2:
			var s: int = 1 if k == 0 else -1
			sims[k].fighter(k).pos_x = x * s
			sims[k].fighter(k).pos_y = y * s
			sims[k].fighter(1 - k).pos_x = x * 6 / 10 * s
			sims[k].fighter(1 - k).pos_y = y * 6 / 10 * s
		var last: Vector2i = Vector2i.ZERO
		for k: int in 260:
			var back: int = FightInput.MOVE_BACK | (FightInput.MOVE_LEFT if k > 120 and k < 190 else 0)
			var on: int = FightInput.MOVE_FWD if k % 90 > 20 else (FightInput.TEEP_CHORD if k % 90 == 1 else 0)
			sims[0].step(back, on)
			sims[1].step(on, back)
			var f: FighterState = sims[0].fighter(0)
			var g: FighterState = sims[1].fighter(1)
			for i: int in 2:
				if Cage.gap(sims[0].fighter(i).pos_x, sims[0].fighter(i).pos_y) < Cfg.FIGHTER_RADIUS_MM:
					return "%d deg, frame %d: fighter %d is through the fence" % [deg, k, i]
			if f.pos_x != -g.pos_x or f.pos_y != -g.pos_y:
				return "%d deg, frame %d: P1 and P2 come out differently (%d, %d against %d, %d)" % [deg, k, f.pos_x, f.pos_y, -g.pos_x, -g.pos_y]
			var here: Vector2i = Vector2i(f.pos_x, f.pos_y)
			if k > 0 and (here - last).length() > float(Cfg.PUSH_SLIDE_MAX_MM + Cfg.WALK_BACK_MM + 5):
				return "%d deg, frame %d: he jumps %d mm" % [deg, k, int((here - last).length())]
			last = here
			if k == 89 and Cage.gap(f.pos_x, f.pos_y) > Cfg.FIGHTER_RADIUS_MM + 60:
				return "%d deg: he should be up against the fence, not %d mm off it" % [deg, Cage.gap(f.pos_x, f.pos_y)]
	return ""


## Knocked into a side he comes off that side; into a corner, straight back out of it.
static func test_bounce_goes_by_the_side_he_hits() -> String:
	for c: Array in [["a side", 22.5, Vector2(0, 1), 22.5], ["a side, at a slant", 22.5, Vector2(0.6, 0.6), 22.5], ["a side the other way", 202.5, Vector2(0, -1), 202.5],
			["the corner on the axis", 0.0, Vector2(0, 1), 0.0], ["the corner between", 45.0, Vector2(0.7, 0.7), 45.0]]:
		var sim: FightSim = make_sim(2000)
		var f: FighterState = sim.fighter(1)
		var out: Vector2 = Vector2(sin(deg_to_rad(c[1])), cos(deg_to_rad(c[1])))
		var r: float = float(Cage.corner_mm(Cfg.FIGHTER_RADIUS_MM) if fmod(float(c[1]), 45.0) == 0.0 else Cage.SIDE_MM - Cfg.FIGHTER_RADIUS_MM) - 10.0
		f.pos_x = int(out.x * r)
		f.pos_y = int(out.y * r)
		var push: Vector2 = (c[2] as Vector2) * 400.0
		f.push_x = int(push.x)
		f.push_y = int(push.y)
		var hit: Dictionary = {}
		var before: Vector2 = push
		for k: int in 6:
			before = Vector2(f.push_x, f.push_y)
			hit = find(sim.step(0, 0), "cage")
			if not hit.is_empty():
				break
		if hit.is_empty():
			return "%s: he should bounce" % c[0]
		var kept: Vector2 = Vector2(f.push_x, f.push_y)
		if kept.dot(out) >= 0.0:
			return "%s: he should come back off it (%s)" % [c[0], kept]
		# What he had along the fence carries on.
		var tang: Vector2 = out.orthogonal()
		if absf(kept.dot(tang) - before.dot(tang) * 0.75) > 25.0:
			return "%s: he should keep sliding along it (%.0f, was %.0f)" % [c[0], kept.dot(tang), before.dot(tang)]
	return ""


static func test_fighters_never_overlap() -> String:
	var sim: FightSim = make_sim(2000)
	run(sim, 300, {}, {}, FightInput.MOVE_FWD, FightInput.MOVE_FWD)
	if dist(sim) < Cfg.MIN_SEPARATION_MM - 2:
		return "fighters overlap (distance %d)" % dist(sim)
	return ""


static func test_circling_keeps_distance() -> String:
	var sim: FightSim = make_sim(1500)
	var before: int = dist(sim)
	run(sim, 120, {}, {}, FightInput.MOVE_RIGHT, 0)
	var after: int = dist(sim)
	if absi(after - before) > 20: # under 2 cm of rounding drift over 2 s
		return "circling should hold range (%d -> %d)" % [before, after]
	if sim.fighter(0).pos_x == 0:
		return "fighter should have moved around the opponent"
	return ""


static func test_leg_damage_slows_footwork() -> String:
	var fresh: FightSim = make_sim(3000)
	var hurt: FightSim = make_sim(3000)
	hurt.fighter(0).hp_legs = 0
	run(fresh, 30, {}, {}, FightInput.MOVE_FWD, 0)
	run(hurt, 30, {}, {}, FightInput.MOVE_FWD, 0)
	if dist(hurt) <= dist(fresh):
		return "a damaged lead leg should cover less ground"
	return ""


# --------------------------------------------------------------------------- momentum

static func test_momentum_builds_up() -> String:
	var sim: FightSim = make_sim(3000)
	var y0: int = sim.fighter(0).pos_y
	sim.step(FightInput.MOVE_FWD, 0)
	var first_step: int = absi(sim.fighter(0).pos_y - y0)
	if first_step >= Cfg.WALK_FWD_MM:
		return "first frame should not be full speed (%d mm)" % first_step
	run(sim, 25, {}, {}, FightInput.MOVE_FWD, 0)
	var y1: int = sim.fighter(0).pos_y
	sim.step(FightInput.MOVE_FWD, 0)
	if absi(sim.fighter(0).pos_y - y1) < Cfg.WALK_FWD_MM - 2:
		return "should reach full speed after a moment"
	return ""


static func test_momentum_carries_after_release() -> String:
	var sim: FightSim = make_sim(3000)
	run(sim, 25, {}, {}, FightInput.MOVE_FWD, 0)
	var y1: int = sim.fighter(0).pos_y
	sim.step(0, 0)
	if sim.fighter(0).pos_y == y1:
		return "letting go of the stick should not stop you dead"
	run(sim, 20, {}, {})
	var y2: int = sim.fighter(0).pos_y
	sim.step(0, 0)
	if sim.fighter(0).pos_y != y2:
		return "you should come to a stop shortly after"
	return ""


static func test_stepping_in_hits_harder() -> String:
	# Phase 4: punching while YOU move is now weaker (test_moving_punch_costs_more_and_hits_softer),
	# so this checks the other half of momentum: the opponent stepping into your shot.
	var still: FightSim = make_sim(900)
	var walking: FightSim = make_sim(STEP_IN_START_MM)
	var h_still: Dictionary = find(run(still, 60, {15: FightInput.REAR}, {}), "hit")
	var h_walk: Dictionary = find(run(walking, 60, {STEP_IN_PRESS: FightInput.REAR}, {}, 0, FightInput.MOVE_FWD), "hit")
	if h_still.is_empty() or h_walk.is_empty():
		return "both crosses should land (%s / %s)" % [str(h_still), str(h_walk)]
	if int(h_walk["damage"]) <= int(h_still["damage"]):
		return "walking into a cross should hurt more (%d vs %d)" % [int(h_walk["damage"]), int(h_still["damage"])]
	return ""

const STEP_IN_START_MM: int = 1500
const STEP_IN_PRESS: int = 15


static func test_moving_away_softens_hits() -> String:
	var still: FightSim = make_sim(900)
	var backing: FightSim = make_sim(700)
	var h_still: Dictionary = find(run(still, 40, {1: FightInput.REAR}, {}), "hit")
	var h_back: Dictionary = find(run(backing, 40, {1: FightInput.REAR}, {}, 0, FightInput.MOVE_BACK), "hit")
	if h_back.is_empty():
		return "cross should still catch a fighter backing up"
	if int(h_back["damage"]) >= int(h_still["damage"]):
		return "moving away should soften the shot"
	return ""


# --------------------------------------------------------------------------- injuries

static func test_worn_guard_weakens_your_strikes() -> String:
	var fresh: FightSim = make_sim(850)
	var worn: FightSim = make_sim(850)
	worn.fighter(0).guard = 0
	worn.fighter(0).guard_delay = 1000 # keep it empty for the test
	var h1: Dictionary = find(run(fresh, 40, {1: FightInput.REAR}, {}), "hit")
	var h2: Dictionary = find(run(worn, 40, {1: FightInput.REAR}, {}), "hit")
	if h1.is_empty() or h2.is_empty():
		return "both should land"
	var expected: int = int(h1["damage"]) * Cfg.WEAK_ARMS_MIN_DAMAGE_PERMILLE / 1000
	if absi(int(h2["damage"]) - expected) > 1:
		return "empty guard meter should take strikes to 75%% (%d vs %d)" % [int(h2["damage"]), expected]
	return ""


static func test_body_damage_slows_stamina_recovery() -> String:
	var fresh: FightSim = make_sim(3000)
	var hurt: FightSim = make_sim(3000)
	fresh.fighter(0).stamina = 2000
	hurt.fighter(0).stamina = 2000
	hurt.fighter(0).hp_body = 0
	hurt.fighter(0).cap_body = 0
	run(fresh, 60, {}, {})
	run(hurt, 60, {}, {})
	var g_fresh: int = fresh.fighter(0).stamina - 2000
	var g_hurt: int = hurt.fighter(0).stamina - 2000
	if g_hurt * 1000 > g_fresh * (Cfg.BODY_REGEN_MIN_PERMILLE + 20):
		return "body damage should slow recovery (%d vs %d)" % [g_hurt, g_fresh]
	return ""


static func test_leg_damage_slows_acceleration() -> String:
	var fresh: FightSim = make_sim(3000)
	var hurt: FightSim = make_sim(3000)
	hurt.fighter(0).hp_legs = 0
	run(fresh, 6, {}, {}, FightInput.MOVE_FWD, 0)
	run(hurt, 6, {}, {}, FightInput.MOVE_FWD, 0)
	if absi(hurt.fighter(0).vel_fwd) >= absi(fresh.fighter(0).vel_fwd):
		return "hurt legs should get up to speed more slowly"
	return ""


# --------------------------------------------------------------------------- determinism

static func test_same_inputs_same_fight() -> String:
	var frames: int = 3000
	var in1: PackedInt64Array = random_inputs(11, frames)
	var in2: PackedInt64Array = random_inputs(22, frames)
	var a: FightSim = FightSim.new(99)
	var b: FightSim = FightSim.new(99)
	var events_seen: int = 0
	for k: int in frames:
		events_seen += a.step(in1[k], in2[k]).size()
		b.step(in1[k], in2[k])
		if a.state.checksum() != b.state.checksum():
			return "checksums diverged at frame %d" % k
	if events_seen < 50:
		return "random fight produced too few events (%d) to be a useful test" % events_seen
	return ""


static func test_rollback_restore_replays_exactly() -> String:
	var frames: int = 1200
	var in1: PackedInt64Array = random_inputs(5, frames)
	var in2: PackedInt64Array = random_inputs(6, frames)
	var sim: FightSim = FightSim.new(4242)
	for k: int in 600:
		sim.step(in1[k], in2[k])
	var snapshot: Object = sim.state.duplicate_state()
	for k: int in range(600, frames):
		sim.step(in1[k], in2[k])
	var final_sum: int = sim.state.checksum()
	sim.state.copy_from(snapshot)
	for k: int in range(600, frames):
		sim.step(in1[k], in2[k])
	if sim.state.checksum() != final_sum:
		return "restoring a snapshot and replaying must give the identical fight"
	return ""


static func test_different_inputs_change_checksum() -> String:
	var a: FightSim = make_sim(850)
	var b: FightSim = make_sim(850)
	run(a, 30, {1: FightInput.LEAD}, {})
	run(b, 30, {1: FightInput.REAR}, {})
	if a.state.checksum() == b.state.checksum():
		return "checksum should detect different fights"
	return ""


static func test_seed_changes_rng_only() -> String:
	var a: FightSim = FightSim.new(1)
	var b: FightSim = FightSim.new(2)
	if a.state.rng_state == b.state.rng_state:
		return "different seeds should give different RNG states"
	return ""


# --------------------------------------------------------------------------- reaction states

static func test_reaction_state_follows_the_timers() -> String:
	var f: FighterState = FighterState.new()
	var cases: Array = [
		[{}, Reaction.State.NORMAL],
		[{"kd_protect": 30}, Reaction.State.RECOVERING],
		[{"hurt": 5, "kd_protect": 30}, Reaction.State.HURT],
		[{"off_bal": 5, "hurt": 5}, Reaction.State.OFF_BALANCE],
		[{"stumble": 5, "off_bal": 5}, Reaction.State.STUMBLING],
		[{"stumble": 5, "hurt": 5}, Reaction.State.STUMBLING],
		[{"stumble": 5, "kd_protect": 30}, Reaction.State.STUMBLING],
		[{"hitstun": 5, "stumble": 5}, Reaction.State.STAGGERED],
		[{"kneel_timer": 50, "hitstun": 5, "kd_protect": 30}, Reaction.State.KNEELING],
		[{"kd_timer": 50, "kd_kind": 1, "kneel_timer": 50}, Reaction.State.KNEE_DOWN],
		[{"kd_timer": 50, "kd_kind": 0}, Reaction.State.RAGDOLLED],
		[{"slip_timer": 50}, Reaction.State.RAGDOLLED],
		[{"is_ko": 1, "slip_timer": 50}, Reaction.State.KO_DOWN],
	]
	for c: Array in cases:
		var g: FighterState = FighterState.new()
		for key: String in (c[0] as Dictionary):
			g.set(key, (c[0] as Dictionary)[key])
		if Reaction.of(g) != int(c[1]):
			return "%s should be %s, got %s" % [c[0], Reaction.name_of(int(c[1])), Reaction.name_of(Reaction.of(g))]
	if Reaction.of(f) != Reaction.State.NORMAL:
		return "a fresh fighter should be NORMAL"
	return ""


# --------------------------------------------------------------------------- brawling: graded hits, punching through, fighting hurt

const HOOK: int = FightInput.LEAD | FightInput.MOD_HOOK


## Fighter `first` throws `a` on frame 1, the other one `b` on frame 1 + gap (-gap: the other way round).
static func _overlap(first: int, a: int, b: int, gap: int, mm: int = 740) -> Array[Dictionary]:
	var sim: FightSim = make_sim(mm)
	var pa: Dictionary = {1 + maxi(0, -gap): a}
	var pb: Dictionary = {1 + maxi(0, gap): b}
	return run(sim, 70, pa if first == 0 else pb, pb if first == 0 else pa)


static func _hits_by(ev: Array[Dictionary], who: int) -> int:
	var n: int = 0
	for e: Dictionary in ev:
		if e["type"] == "hit" and int(e["attacker"]) == who:
			n += 1
	return n


static func test_hit_grades_follow_power() -> String:
	var G: Dictionary = Reaction.Grade
	var got: Array[int] = []
	for b: int in [FightInput.LEAD, FightInput.REAR, FightInput.KICK_REAR | FightInput.MOD_HOOK]:
		got.append(int(find(run(make_sim(900), 40, {1: b}, {}), "hit").get("grade", -1)))
	if got != [G["MINOR"], G["MODERATE"], G["HEAVY"]]:
		return "jab, cross, head kick should be minor, moderate, heavy; got %s" % [got]
	if Reaction.grade_of(Cfg.BALANCE_SAVE, false) != G["SEVERE"]:
		return "nearly off his feet should be severe"
	if Reaction.grade_of(10, true) != G["MODERATE"]:
		return "a real counter is never just a flinch"
	var prev: int = 0
	for g: int in Reaction.Grade.values():
		var lock: int = Reaction.lock_frames(24, g, 1, false)
		if g >= G["HEAVY"] and lock <= prev:
			return "a worse hit should lock him longer (grade %d: %d after %d)" % [g, lock, prev]
		prev = lock
	return ""


static func test_long_combinations_leave_gaps() -> String:
	# The first follow-up can be relied on; hit after hit in a row he gets more room. Not after a counter.
	var a: int = Reaction.lock_frames(26, Reaction.Grade.MODERATE, 1, false)
	var b: int = Reaction.lock_frames(26, Reaction.Grade.MODERATE, 3, false)
	if b >= a or b < Cfg.LOCK_MIN_FRAMES:
		return "the third hit in a row should lock him less than the first (%d, %d)" % [a, b]
	if Reaction.lock_frames(26, Reaction.Grade.MODERATE, 3, true) != a:
		return "a counter always gets its full lock"
	# On a man who just holds his guard from the first hit on: jab-cross lands, the chain doesn't go on for ever.
	var sim: FightSim = make_sim(760)
	run(sim, 12, {}, {})
	var chain: Array[int] = [FightInput.LEAD, FightInput.REAR, HOOK, FightInput.REAR, HOOK, FightInput.REAR, HOOK]
	var i: int = 0
	var hits: int = 0
	for k: int in 300:
		var press: int = chain[i] if k % 2 == 0 and i < chain.size() and sim.fighter(0).buffered_move == MoveDB.NONE else 0
		for e: Dictionary in sim.step(press, FightInput.BLOCK if hits > 0 else 0):
			if e["type"] == "strike_start":
				i += 1
			elif e["type"] == "hit":
				hits += 1
			elif e["type"] == "blocked":
				return "" if hits >= 2 and hits <= 4 else "got his guard up after %d hits, expected 2-4" % hits
			elif e["type"] == "knockdown":
				return "went down before he could get his guard up"
	return "never got to block anything (%d hits)" % hits


static func test_light_shot_does_not_stop_a_hook_on_its_way() -> String:
	for first: int in 2: # the same whoever is P1
		# The jab lands just before the hook does: he takes it and the hook still lands.
		var late: Array[Dictionary] = _overlap(first, FightInput.LEAD, HOOK, -4, 800)
		if _hits_by(late, first) != 1 or _hits_by(late, 1 - first) != 1:
			return "a jab on a hook that is nearly there: both should land (P%d jabs: %d, %d)" % [first + 1, _hits_by(late, first), _hits_by(late, 1 - first)]
		if not bool(find(late, "hit").get("absorbed", false)):
			return "the jab should be marked as absorbed"
		# The jab lands while the hook is only starting: it stops it.
		var early: Array[Dictionary] = _overlap(first, FightInput.LEAD, HOOK, 5, 800)
		if _hits_by(early, first) != 1 or _hits_by(early, 1 - first) != 0:
			return "a jab on a hook that is only starting should stop it"
	return ""


static func test_overlapping_crosses_trade_only_when_close() -> String:
	for first: int in 2:
		for gap: int in [0, 2]:
			var ev: Array[Dictionary] = _overlap(first, FightInput.REAR, FightInput.REAR, gap, 850)
			if _hits_by(ev, 0) != 1 or _hits_by(ev, 1) != 1:
				return "crosses %d frames apart should both land (%d, %d)" % [gap, _hits_by(ev, 0), _hits_by(ev, 1)]
		var beaten: Array[Dictionary] = _overlap(first, FightInput.REAR, FightInput.REAR, 6, 850)
		if _hits_by(beaten, first) != 1 or _hits_by(beaten, 1 - first) != 0:
			return "a cross 6 frames sooner should beat the other one"
	return ""


static func test_walking_through_a_shot_costs() -> String:
	# A cross thrown through a jab: it loses power, and he is hurt by what he walked into.
	var sim: FightSim = make_sim(850)
	var d: FighterState = sim.fighter(1)
	var absorbed: bool = false
	for k: int in 60:
		var power: int = d.move_power_pm
		var hp: int = d.hp_head
		for e: Dictionary in sim.step(FightInput.LEAD if k == 2 else 0, FightInput.REAR if k == 0 else 0):
			if e["type"] != "hit":
				continue
			if int(e["attacker"]) == 0:
				absorbed = bool(e["absorbed"])
				if not absorbed or d.move_id != MoveDB.CROSS:
					return "the cross should go on through the jab"
				if d.move_power_pm >= power:
					return "punching through a shot should take something off his own (%d, was %d)" % [d.move_power_pm, power]
				if d.hp_head >= hp or d.hurt == 0:
					return "he should still take the damage and feel it"
			elif absorbed:
				return ""
	return "the jab and then the cross should both have landed"


static func test_heavy_shots_and_counters_stop_any_strike() -> String:
	# Same moment, one frame before his hook lands: a jab goes by, a big shot or a real counter doesn't.
	for c: Array in [[FightInput.LEAD, 0, true], [FightInput.LEAD, 40, false], [FightInput.REAR | FightInput.MOD_CLOSE, 0, false]]:
		var sim: FightSim = make_sim(740)
		var a: FighterState = sim.fighter(0)
		var d: FighterState = sim.fighter(1)
		run(sim, 12, {}, {})
		sim.step(int(c[0]), HOOK)
		a.move_frame = int(MoveDB.get_move(a.move_id)["windup"]) + 1
		a.counter_window = int(c[1])
		d.move_frame = 13
		var hit: Dictionary = find(sim.step(0, 0), "hit")
		if hit.is_empty():
			return "the set-up strike should land"
		if bool(hit["absorbed"]) != bool(c[2]) or (d.move_id != MoveDB.NONE) != bool(c[2]):
			return "%s with counter window %d: went through = %s, expected %s" % [MoveDB.get_move(int(hit["move"]))["name"], c[1], hit["absorbed"], c[2]]
	return ""


static func test_fighting_back_hurt_is_worse() -> String:
	var fresh: FightSim = make_sim(850)
	var hurt: FightSim = make_sim(850)
	hurt.fighter(0).hurt = Cfg.HURT_FRAMES_MAX
	hurt.fighter(0).hurt_sev = 1000
	var at: Array[int] = [0, 0]
	var dmg: Array[int] = [0, 0]
	for k: int in 2:
		var s: FightSim = [fresh, hurt][k]
		for n: int in range(1, 40):
			for e: Dictionary in s.step(FightInput.REAR if n == 1 else 0, 0):
				if e["type"] == "hit":
					at[k] = n
					dmg[k] = int(e["damage"])
	if dmg[1] == 0:
		return "a hurt fighter must still be able to hit someone in front of him"
	if at[1] <= at[0] or dmg[1] >= dmg[0]:
		return "hurt: should be slower and softer (frame %d / %d, damage %d / %d)" % [at[0], at[1], dmg[0], dmg[1]]
	var a: FighterState = FighterState.new()
	var d: FighterState = FighterState.new()
	var small: int = Cfg.HEAD_CLEAR - 100 # a slip too small to get clear of a fresh cross
	var ok: int = HeadMove.outcome(MoveDB.CROSS, 850, 1000, 0, 0, small, 0, d, a)
	var reach: int = HeadMove.reach_of(a, MoveDB.CROSS)
	a.move_hurt = 1000
	if ok != HeadMove.HITS or HeadMove.outcome(MoveDB.CROSS, 850, 1000, 0, 0, small, 0, d, a) != HeadMove.CLEARED:
		return "a small slip should beat a hurt man's cross, not a fresh one's"
	if HeadMove.reach_of(a, MoveDB.CROSS) >= reach:
		return "a hurt man's punch should fall short sooner"
	return ""


static func test_punch_pressed_while_locked_comes_out() -> String:
	var sim: FightSim = make_sim(850)
	var pressed: bool = false
	var free: bool = false
	for k: int in 80:
		var d: FighterState = sim.fighter(1)
		var press: int = 0
		if d.hitstun > 0 and not pressed:
			press = FightInput.REAR # right at the start of the lock
			pressed = true
		for e: Dictionary in sim.step(FightInput.LEAD if k == 0 else 0, press):
			if e["type"] == "strike_start" and int(e["fighter"]) == 1:
				if d.hurt == 0:
					return "he should still be hurt when it comes out"
				free = true
	return "" if free else "a punch pressed while locked should come out when the lock ends"


static func test_guard_is_late_after_a_hit() -> String:
	var sim: FightSim = make_sim(850)
	var d: FighterState = sim.fighter(1)
	for k: int in 30:
		if d.hitstun == 0:
			sim.step(FightInput.REAR if k == 0 else 0, 0)
	if d.hitstun == 0:
		return "the cross should have landed"
	var gap: int = 0
	for k: int in 80:
		sim.step(0, FightInput.BLOCK)
		if d.hitstun == 0 and sim.state.hitstop == 0:
			if d.blocking != 0:
				return "" if gap >= Cfg.HURT_GUARD_LAG_MIN else "the guard was up at once"
			gap += 1
	return "the guard never came up"


static func test_hurt_wears_off_and_is_saved() -> String:
	var sim: FightSim = make_sim(850)
	run(sim, 20, {1: FightInput.REAR}, {})
	var d: FighterState = sim.fighter(1)
	if d.hurt == 0 or d.hurt_sev == 0:
		return "a clean cross should leave him hurt"
	var copy: Object = sim.state.duplicate_state()
	if copy.checksum() != sim.state.checksum():
		return "a copy should have the same checksum"
	for field: String in ["hurt", "hurt_sev", "guard_lag", "combo_taken", "move_hurt"]:
		var f: Object = copy.fighters[1]
		var was: int = f.get(field)
		if was != int(d.get(field)):
			return "%s isn't copied" % field
		f.set(field, was + 1)
		if copy.checksum() == sim.state.checksum():
			return "%s isn't in the checksum" % field
		f.set(field, was)
	var worst: int = 1001
	for k: int in 120:
		sim.step(0, 0)
		if d.hurt_pm() > worst:
			return "it should only wear off"
		worst = d.hurt_pm()
	if d.hurt != 0 or d.hurt_sev != 0 or Reaction.of(d) != Reaction.State.NORMAL:
		return "he should be himself again after two seconds"
	return ""


static func test_brawl_replays_and_rolls_back() -> String:
	# Both swinging at close range all the time: same inputs, same fight, also from a saved state.
	# (Several brawls: in any one of them it is chance whether somebody punches through a shot.)
	var through: int = 0
	for sd: int in [4242, 4243, 4244, 4245]:
		var r: Array = _brawl_twice(sd)
		if r[0] != "":
			return r[0]
		through += int(r[1])
	return "" if through > 0 else "nobody ever punched through anything: the test isn't testing it"


static func _brawl_twice(s: int) -> Array:
	var inputs: Array[PackedInt64Array] = [PackedInt64Array(), PackedInt64Array()]
	for k: int in 900:
		for i: int in 2:
			s = SimRng.next(s)
			var b: int = FightInput.MOVE_FWD
			if k % 2 == 0 and s % 100 < 60:
				b |= [FightInput.LEAD, FightInput.REAR, HOOK, FightInput.REAR | FightInput.MOD_CLOSE][(s >> 8) % 4]
			inputs[i].append(b)
	var one: FightSim = make_sim(800)
	var two: FightSim = make_sim(800)
	var through: int = 0
	for k: int in 900:
		for e: Dictionary in one.step(inputs[0][k], inputs[1][k]):
			if e["type"] == "hit" and bool(e["absorbed"]):
				through += 1
		two.step(inputs[0][k], inputs[1][k])
		if k == 300:
			var saved: Object = two.state.duplicate_state()
			for j: int in range(301, 360):
				two.step(inputs[0][j], inputs[1][j])
			two.state.copy_from(saved)
		if one.state.checksum() != two.state.checksum():
			return ["the two fights came apart on frame %d" % k, through]
	return ["", through]


static func test_reaction_priority() -> String:

	var f: FighterState = FighterState.new()
	f.hitstun = 10
	if not Reaction.can_enter(f, Reaction.State.RAGDOLLED):
		return "a ragdoll must override a stagger"
	f.slip_timer = 50
	if Reaction.can_enter(f, Reaction.State.STAGGERED):
		return "a stagger must not override a ragdoll"
	f.is_ko = 1
	if Reaction.can_enter(f, Reaction.State.RAGDOLLED) or Reaction.can_enter(f, Reaction.State.KNEELING):
		return "nothing overrides a knockout"
	for st: int in Reaction.State.values():
		var r: Dictionary = Reaction.RULES[st]
		for key: String in ["move", "attack", "block", "hittable", "damage"]:
			if not r.has(key):
				return "%s has no '%s' rule" % [Reaction.name_of(st), key]
	return ""


static func test_down_fighters_have_no_controls_and_cant_be_hit() -> String:
	# Down on a knee for a count: no guard, no strikes, and a punch thrown at him doesn't land.
	var sim: FightSim = make_sim(850)
	var d: FighterState = sim.fighter(1)
	d.kd_timer = 100
	d.kd_kind = 1
	var ev: Array[Dictionary] = run(sim, 25, {1: FightInput.LEAD}, {1: FightInput.REAR}, 0, FightInput.BLOCK)
	if Reaction.of(d) != Reaction.State.KNEE_DOWN:
		return "should still be down on the knee"
	if d.blocking != 0 or d.move_id != MoveDB.NONE:
		return "a kneeling fighter can't guard or strike"
	if not find(ev, "hit").is_empty():
		return "a kneeling fighter can't be hit"
	return ""


static func test_grace_after_a_sweep() -> String:
	# Swept, back up: he gets the regaining-footing grace, and a leg kick in it can't sweep him.
	var sim: FightSim = make_sim(650)
	var d: FighterState = sim.fighter(1)
	d.slip_timer = 2
	var ev: Array[Dictionary] = run(sim, 3, {}, {})
	if find(ev, "slip_up").is_empty():
		return "he should be up"
	if Reaction.of(d) != Reaction.State.RECOVERING or d.kd_protect != Cfg.SLIP_PROTECT_FRAMES - 1:
		return "getting up from a sweep should start the grace period (%s, %d)" % [Reaction.name_of(Reaction.of(d)), d.kd_protect]
	# Legs gone, on one leg-ish (moving in): normally a likely sweep. Not during the grace.
	d.hp_legs = 60
	d.cap_legs = 60
	var swept: int = 0
	for sd: int in 30:
		var s2: FightSim = make_sim(1300)
		s2.state.rng_state = SimRng.next(sd * 7919 + 1)
		var d2: FighterState = s2.fighter(1)
		d2.hp_legs = 60
		d2.cap_legs = 60
		d2.kd_protect = Cfg.SLIP_PROTECT_FRAMES
		d2.sweep_build = Cfg.SWEEP_THRESHOLD
		if not find(run(s2, 30, {1: FightInput.KICK_REAR}, {}, 0, FightInput.MOVE_FWD), "swept").is_empty():
			swept += 1
	if swept != 0:
		return "no sweeps in the grace period (%d of 30)" % swept
	# Control: the same kicks without the grace do sweep him (so the check above means something).
	var control: int = 0
	for sd3: int in 30:
		var s3: FightSim = make_sim(1300)
		s3.state.rng_state = SimRng.next(sd3 * 7919 + 1)
		s3.fighter(1).hp_legs = 60
		s3.fighter(1).cap_legs = 60
		s3.fighter(1).sweep_build = Cfg.SWEEP_THRESHOLD
		if not find(run(s3, 30, {1: FightInput.KICK_REAR}, {}, 0, FightInput.MOVE_FWD), "swept").is_empty():
			control += 1
	if control == 0:
		return "control: the same leg kicks without the grace should sweep him sometimes"
	return ""


# --------------------------------------------------------------------------- reaction phase 2: body-shot kneel

## A body fighter whose body burst is one punch short of the line (one body jab tips it).
static func _near_body_burst(distance: int) -> FightSim:
	var sim: FightSim = make_sim(distance)
	sim.fighter(1).burst_body = Cfg.BURST_FLASH_BODY - 10
	return sim


static func test_body_burst_takes_a_hurt_knee() -> String:
	var sim: FightSim = _near_body_burst(850)
	var d: FighterState = sim.fighter(1)
	var ev: Array[Dictionary] = run(sim, 20, {1: FightInput.LEAD | FightInput.MOD_BODY}, {})
	var kn: Dictionary = find(ev, "kneel")
	if kn.is_empty():
		return "a body burst over the line should put him on a knee"
	if not find(ev, "knockdown").is_empty() or d.knockdowns != 0 or d.round_knockdowns != 0:
		return "the body-shot knee is not a knockdown (no count)"
	if Reaction.of(d) != Reaction.State.KNEELING:
		return "should be KNEELING, is %s" % Reaction.name_of(Reaction.of(d))
	if int(kn["frames"]) < Cfg.KNEEL_MIN_FRAMES or int(kn["frames"]) > Cfg.KNEEL_MAX_FRAMES:
		return "kneel length %d outside %d-%d" % [int(kn["frames"]), Cfg.KNEEL_MIN_FRAMES, Cfg.KNEEL_MAX_FRAMES]
	if sim.state.kd_reset != 0 or d.kd_timer != 0:
		return "the clock keeps running (no knockdown reset)"
	# On the knee: no guard, no strikes.
	run(sim, 5, {}, {1: FightInput.REAR}, 0, FightInput.BLOCK)
	if d.blocking != 0 or d.move_id != MoveDB.NONE:
		return "kneeling: no guard and no strikes"
	# Back up after the kneel, with a moment of regaining footing.
	var up_frames: int = 0
	while d.kneel_timer > 0 and up_frames < Cfg.KNEEL_MAX_FRAMES + 5:
		run(sim, 1, {}, {})
		up_frames += 1
	if d.kneel_timer != 0:
		return "he should stand up after the kneel"
	if d.kd_protect < Cfg.KNEEL_PROTECT_FRAMES - 1:
		return "standing up starts a moment of regaining footing (%d)" % d.kd_protect
	if Reaction.is_down(d):
		return "standing again: controls back"
	return ""


static func test_kneel_length_varies() -> String:
	var lengths: Dictionary = {}
	for sd: int in 12:
		var sim: FightSim = _near_body_burst(850)
		sim.state.rng_state = SimRng.next(sd * 104729 + 3)
		var kn: Dictionary = find(run(sim, 20, {1: FightInput.LEAD | FightInput.MOD_BODY}, {}), "kneel")
		if kn.is_empty():
			return "seed %d: no kneel" % sd
		lengths[int(kn["frames"])] = true
	if lengths.size() < 4:
		return "the kneel should vary between 1.5 and 2.5 s (got %s)" % [lengths.keys()]
	return ""


static func test_kneeling_fighter_can_be_hit_light_shots_keep_him_there() -> String:
	var sim: FightSim = make_sim(850)
	var d: FighterState = sim.fighter(1)
	d.kneel_timer = 120
	var hp: int = d.hp_head
	var ev: Array[Dictionary] = run(sim, 20, {1: FightInput.LEAD}, {})
	var h: Dictionary = find(ev, "hit")
	if h.is_empty():
		return "a kneeling fighter can be hit"
	if int(h["damage"]) >= Cfg.KNEEL_DROP_DAMAGE:
		return "test needs a light shot (jab did %d)" % int(h["damage"])
	if d.hp_head >= hp:
		return "the jab should do damage"
	if Reaction.of(d) != Reaction.State.KNEELING or not find(ev, "knockdown").is_empty():
		return "a light shot leaves him on the knee (%s)" % Reaction.name_of(Reaction.of(d))
	return ""


static func test_hard_shot_on_the_knee_drops_him() -> String:
	var sim: FightSim = make_sim(900)
	var d: FighterState = sim.fighter(1)
	d.kneel_timer = 120
	var ev: Array[Dictionary] = run(sim, 25, {1: FightInput.REAR}, {})
	var h: Dictionary = find(ev, "hit")
	if h.is_empty() or int(h["damage"]) < Cfg.KNEEL_DROP_DAMAGE:
		return "test needs a hard shot (cross did %s)" % [h.get("damage", "no hit")]
	var kd: Dictionary = find(ev, "knockdown")
	if kd.is_empty() or int(kd["kind"]) != 0:
		return "a hard shot on the knee should drop him for a full count"
	if d.knockdowns != 1 or d.kneel_timer != 0 or Reaction.of(d) != Reaction.State.RAGDOLLED:
		return "counted knockdown, kneel over (%d, %d, %s)" % [d.knockdowns, d.kneel_timer, Reaction.name_of(Reaction.of(d))]
	return ""


static func test_no_sweep_on_the_knee() -> String:
	# A leg kick on a kneeling fighter doesn't "sweep" him: his legs are already gone.
	for sd: int in 15:
		var sim: FightSim = make_sim(1250)
		sim.state.rng_state = SimRng.next(sd * 7919 + 11)
		var d: FighterState = sim.fighter(1)
		d.kneel_timer = 140
		d.hp_legs = 60
		d.cap_legs = 60
		d.sweep_build = Cfg.SWEEP_THRESHOLD
		var ev: Array[Dictionary] = run(sim, 30, {1: FightInput.KICK_REAR}, {})
		if not find(ev, "swept").is_empty():
			return "seed %d: swept while kneeling" % sd
	return ""


static func test_head_burst_is_still_a_counted_knee() -> String:
	# The flash knockdown (head) keeps its count; only the body-shot knee changed.
	var sim: FightSim = make_sim(850)
	var d: FighterState = sim.fighter(1)
	d.burst_head = Cfg.BURST_FLASH_HEAD - 20
	var ev: Array[Dictionary] = run(sim, 20, {1: FightInput.REAR}, {})
	if find(ev, "knockdown").is_empty() or d.knockdowns != 1 or Reaction.of(d) != Reaction.State.KNEE_DOWN:
		return "a head burst is a counted knee knockdown (%s)" % Reaction.name_of(Reaction.of(d))
	if not find(ev, "kneel").is_empty():
		return "a head burst isn't the body-shot kneel"
	return ""


static func test_kneel_is_saved_in_the_state() -> String:
	# Rollback / replays: the kneel is part of the copied, checksummed state.
	var a: FightSim = make_sim(850)
	a.fighter(1).kneel_timer = 77
	var b: FighterState = FighterState.new()
	b.copy_from(a.fighter(1))
	if b.kneel_timer != 77:
		return "copy_from must copy kneel_timer"
	var c: FighterState = FighterState.new()
	c.copy_from(a.fighter(1))
	c.kneel_timer = 76
	if c.to_ints() == b.to_ints():
		return "to_ints must include kneel_timer"
	return ""


# --------------------------------------------------------------------------- reaction phase 3: delayed KO

## The counter KO from test_counter_on_empty_head_is_ko, with RNG seed `sd`.
static func _counter_ko(sd: int) -> Array:
	var sim: FightSim = make_sim(850)
	sim.state.rng_state = SimRng.next(sd * 7919 + 5)
	sim.fighter(1).hp_head = 30
	var ev: Array[Dictionary] = run(sim, 20, {1: FightInput.LEAD}, {1: FightInput.KICK_REAR})
	return [sim, ev]


static func test_delayed_ko_is_rare_and_counts_at_once() -> String:
	var delayed: int = 0
	var kos: int = 0
	for sd: int in 200:
		var r: Array = _counter_ko(sd)
		var sim: FightSim = r[0]
		var ko: Dictionary = find(r[1], "ko")
		if ko.is_empty():
			continue
		kos += 1
		var d: FighterState = sim.fighter(1)
		if sim.state.winner != 0 or sim.state.result != FightState.RESULT_KO or d.is_ko != 1:
			return "seed %d: the KO must count the moment it lands" % sd
		var on_feet: int = int(ko["delayed"]) # (the countdown has run a few frames since)
		if on_feet > 0:
			delayed += 1
			if on_feet < Cfg.KO_STUMBLE_MIN_FRAMES or on_feet > Cfg.KO_STUMBLE_MAX_FRAMES:
				return "seed %d: on his feet %d frames, outside %d-%d" % [sd, on_feet, Cfg.KO_STUMBLE_MIN_FRAMES, Cfg.KO_STUMBLE_MAX_FRAMES]
			if d.ko_stumble <= 0 or d.ko_stumble >= on_feet:
				return "seed %d: his time on his feet should be counting down (%d of %d)" % [sd, d.ko_stumble, on_feet]
			if Reaction.of(d) != Reaction.State.KO_STUMBLING:
				return "seed %d: should be KO_STUMBLING" % sd
		elif Reaction.of(d) != Reaction.State.KO_DOWN:
			return "seed %d: a plain KO is KO_DOWN at once" % sd
	if kos < 190:
		return "the counter should KO (%d of 200)" % kos
	# 12.5%: expect ~25 of 200; allow plenty of room for the RNG.
	if delayed < 10 or delayed > 45:
		return "delayed KOs should be rare, about 1 in 8 (%d of %d)" % [delayed, kos]
	return ""


static func test_delayed_ko_falls_and_nothing_else_moves() -> String:
	for sd: int in 200:
		var r: Array = _counter_ko(sd)
		var sim: FightSim = r[0]
		var d: FighterState = sim.fighter(1)
		if d.ko_stumble == 0:
			continue
		var frame: int = sim.state.frame
		var hp: Array[int] = [sim.fighter(0).hp_head, d.hp_head, d.hp_body]
		var t: int = d.ko_stumble
		var ev: Array[Dictionary] = run(sim, t + 10, {1: FightInput.REAR}, {1: FightInput.REAR})
		if find(ev, "ko_fall").is_empty() or d.ko_stumble != 0:
			return "he should fall when his time on his feet runs out"
		if Reaction.of(d) != Reaction.State.KO_DOWN:
			return "then KO_DOWN"
		if not find(ev, "hit").is_empty() or [sim.fighter(0).hp_head, d.hp_head, d.hp_body] != hp:
			return "nothing else happens after the KO (no hits while he stands there)"
		if sim.state.frame != frame or sim.state.winner != 0:
			return "the fight stays over (frame %d -> %d)" % [frame, sim.state.frame]
		return ""
	return "no delayed KO in 200 seeds"


static func test_ko_stumble_is_saved_in_the_state() -> String:
	var a: FighterState = FighterState.new()
	a.ko_stumble = 99
	var b: FighterState = FighterState.new()
	b.copy_from(a)
	if b.ko_stumble != 99:
		return "copy_from must copy ko_stumble"
	b.ko_stumble = 98
	var c: FighterState = FighterState.new()
	c.copy_from(a)
	if c.to_ints() == b.to_ints():
		return "to_ints must include ko_stumble"
	var f: FighterState = FighterState.new()
	f.is_ko = 1
	f.ko_stumble = 5
	if Reaction.of(f) != Reaction.State.KO_STUMBLING or Reaction.is_hittable(f):
		return "KO_STUMBLING: out (can't be hit)"
	return ""


# --------------------------------------------------------------------------- reaction phase 4: sweep rework


static func test_sweep_meter_builds_and_drains() -> String:
	# One clean leg kick fills part of the meter and can't sweep; the meter drains again.
	var sim: FightSim = make_sim(1300)
	var d: FighterState = sim.fighter(1)
	var ev: Array[Dictionary] = run(sim, 30, {1: FightInput.KICK_REAR}, {})
	var hit: Dictionary = find(ev, "hit")
	if hit.is_empty() or int(hit["zone"]) != MoveDB.ZONE_LEGS:
		return "the leg kick should land on the legs"
	if not find(ev, "swept").is_empty():
		return "one leg kick on an empty meter must not sweep him"
	if d.sweep_build <= 0 or d.sweep_build >= Cfg.SWEEP_THRESHOLD:
		return "one leg kick should fill part of the meter (%d)" % d.sweep_build
	var b: int = d.sweep_build
	run(sim, 60, {}, {})
	if d.sweep_build != maxi(0, b - 60 * Cfg.SWEEP_BUILD_DECAY):
		return "the meter should drain %d a frame (%d -> %d)" % [Cfg.SWEEP_BUILD_DECAY, b, d.sweep_build]
	return ""


static func test_leg_kick_spam_builds_less_and_costs_more() -> String:
	# Same leg kick, fresh kicker vs one who has thrown two in the last moment.
	var fresh: FightSim = make_sim(1300)
	var hot: FightSim = make_sim(1300)
	hot.fighter(0).leg_heat = 2 * Cfg.LEG_HEAT_PER_KICK
	var st0: int = fresh.fighter(0).stamina
	run(fresh, 1, {1: FightInput.KICK_REAR}, {})
	run(hot, 1, {1: FightInput.KICK_REAR}, {})
	var cost_fresh: int = st0 - fresh.fighter(0).stamina
	var cost_hot: int = st0 - hot.fighter(0).stamina
	if cost_hot <= cost_fresh * 1400 / 1000:
		return "a hot leg kick should cost more stamina (%d vs %d)" % [cost_hot, cost_fresh]
	run(fresh, 29, {}, {})
	run(hot, 29, {}, {})
	var b_fresh: int = fresh.fighter(1).sweep_build
	var b_hot: int = hot.fighter(1).sweep_build
	if b_fresh <= 0 or b_hot <= 0:
		return "both leg kicks should land and build (%d, %d)" % [b_fresh, b_hot]
	if b_hot * 1000 > b_fresh * 650:
		return "a leg kick thrown hot should build much less (%d vs %d)" % [b_hot, b_fresh]
	if fresh.fighter(0).leg_heat <= 0 or fresh.fighter(0).leg_heat >= Cfg.LEG_HEAT_PER_KICK:
		return "leg heat should rise with a kick and fade (%d)" % fresh.fighter(0).leg_heat
	return ""


static func test_sweep_immunity() -> String:
	# Immune: a leg kick neither sweeps him nor builds the meter, even full and on bad legs.
	for sd: int in 30:
		var sim: FightSim = make_sim(1300)
		sim.state.rng_state = SimRng.next(sd * 7919 + 3)
		var d: FighterState = sim.fighter(1)
		d.hp_legs = 60
		d.cap_legs = 60
		d.sweep_immune = 200
		d.sweep_build = Cfg.SWEEP_THRESHOLD
		var ev: Array[Dictionary] = run(sim, 30, {1: FightInput.KICK_REAR}, {}, 0, FightInput.MOVE_FWD)
		if not find(ev, "swept").is_empty():
			return "seed %d: swept while immune" % sd
	# ...and the meter doesn't move up while he's immune.
	var s1: FightSim = make_sim(1300)
	s1.fighter(1).sweep_immune = 200
	s1.fighter(1).sweep_build = 500
	var ev1: Array[Dictionary] = run(s1, 30, {1: FightInput.KICK_REAR}, {})
	if find(ev1, "hit").is_empty() or s1.fighter(1).sweep_build > 500:
		return "an immune fighter's meter shouldn't fill (%d)" % s1.fighter(1).sweep_build
	# The immunity only counts down while he's on his feet.
	var s2: FightSim = make_sim(2000)
	var f: FighterState = s2.fighter(1)
	f.slip_timer = 40
	f.sweep_immune = 100
	run(s2, 10, {}, {})
	if f.sweep_immune != 100:
		return "immunity shouldn't run down while he's on the canvas (%d)" % f.sweep_immune
	f.slip_timer = 0
	f.kd_protect = 0
	run(s2, 10, {}, {})
	if f.sweep_immune != 90:
		return "immunity should run down on his feet (%d)" % f.sweep_immune
	# A new round starts clean.
	f.sweep_build = 500
	s2.fighter(0).leg_heat = 900
	s2.state.round_frames_left = 2
	run(s2, 5, {}, {})
	if f.sweep_immune != 0 or f.sweep_build != 0 or s2.fighter(0).leg_heat != 0:
		return "the bell should clear the sweep meter, immunity and leg heat"
	return ""


static func test_sweep_outcome_weights() -> String:
	var sim: FightSim = make_sim(2000)
	var d: FighterState = sim.fighter(1)
	d.still_frames = 0
	d.blocking = 0
	d.vel_fwd = 0
	d.vel_side = 0
	var w: Array[int] = sim.sweep_weights(d, false, false)
	if w != [Cfg.SWEEP_KNEE_WEIGHT, Cfg.SWEEP_STUMBLE_WEIGHT, Cfg.SWEEP_RAGDOLL_WEIGHT]:
		return "no context: the configured weights (%s)" % str(w)
	var caught: Array[int] = sim.sweep_weights(d, true, false)
	if not (caught[1] < w[1] and caught[0] > w[0] and caught[2] > w[2]):
		return "caught mid-strike: away from the stumble, toward the knee and the fall (%s)" % str(caught)
	d.stamina = d.max_stamina * 100 / 1000
	d.vel_fwd = Cfg.WALK_FWD_MM * Cfg.VEL_SCALE
	var worst: Array[int] = sim.sweep_weights(d, true, true)
	if worst[2] <= caught[2] or worst[1] != 0:
		return "caught out, fast, tired, off balance: the biggest outcomes (%s)" % str(worst)
	d.stamina = d.max_stamina
	d.vel_fwd = 0
	d.blocking = 1
	d.still_frames = Cfg.PLANTED_FRAMES
	var set_w: Array[int] = sim.sweep_weights(d, false, false)
	if not (set_w[1] > w[1] and set_w[0] < w[0] and set_w[2] < w[2] and set_w[2] > 0):
		return "blocking and planted: toward the stumble (%s)" % str(set_w)
	# The roll follows the weights (45 / 40 / 15).
	d.blocking = 0
	d.still_frames = 0
	var counts: Array[int] = [0, 0, 0]
	for k: int in 3000:
		counts[sim._sweep_outcome(d, false, false)] += 1
	var want: Array[int] = [Cfg.SWEEP_KNEE_WEIGHT, Cfg.SWEEP_STUMBLE_WEIGHT, Cfg.SWEEP_RAGDOLL_WEIGHT]
	for o: int in 3:
		var got_pm: int = counts[o] * 1000 / 3000
		if absi(got_pm - want[o]) > 40:
			return "outcome %s: %d per mille, want ~%d" % [FightSim.SWEEP_NAMES[o], got_pm, want[o]]
	return ""


static func test_sweep_outcomes_play_as_reactions() -> String:
	# Knee: the short, sweep kind of kneel. No count, the clock runs.
	var sim: FightSim = make_sim(1300)
	var d: FighterState = sim.fighter(1)
	var ev: Array[Dictionary] = []
	sim._kneel(1, ev, true)
	if Reaction.of(d) != Reaction.State.KNEELING or d.kneel_sweep != 1:
		return "knee outcome: KNEELING, sweep kind"
	if d.kneel_timer < Cfg.SWEEP_KNEE_MIN_FRAMES or d.kneel_timer > Cfg.SWEEP_KNEE_MAX_FRAMES:
		return "knee outcome: short (%d frames)" % d.kneel_timer
	if not bool(find(ev, "kneel").get("sweep", false)):
		return "knee outcome: the kneel event says it's a sweep"
	var ev2: Array[Dictionary] = run(sim, Cfg.SWEEP_KNEE_MAX_FRAMES + 1, {}, {})
	if find(ev2, "kneel_up").is_empty() or d.kneel_sweep != 0 or d.knockdowns != 0 or sim.state.kd_reset != 0:
		return "knee outcome: back up, no knockdown, no clock stop"
	# Stumble: loses his footing but keeps his feet, and can still block.
	var s2: FightSim = make_sim(1300)
	var d2: FighterState = s2.fighter(1)
	var ev3: Array[Dictionary] = []
	s2._sweep_stumble(1, ev3)
	if Reaction.of(d2) != Reaction.State.STUMBLING or not bool(Reaction.rules(d2)["block"]):
		return "stumble outcome: STUMBLING, guard still works"
	if d2.stumble != Cfg.SWEEP_STUMBLE_FRAMES or not bool(find(ev3, "stumble").get("sweep", false)):
		return "stumble outcome: %d frames, sweep stumble event" % Cfg.SWEEP_STUMBLE_FRAMES
	# The whole path, meter full: every outcome turns up, each as its reaction, then immunity.
	var seen: Dictionary = {}
	for sd: int in 160:
		var s3: FightSim = make_sim(1300)
		s3.state.rng_state = SimRng.next(sd * 104729 + 7)
		var d3: FighterState = s3.fighter(1)
		d3.hp_legs = 150
		d3.cap_legs = 150
		d3.sweep_build = Cfg.SWEEP_THRESHOLD
		var ev4: Array[Dictionary] = run(s3, 30, {1: FightInput.KICK_REAR}, {}, 0, FightInput.MOVE_FWD)
		var sw: Dictionary = find(ev4, "swept")
		if sw.is_empty():
			continue
		var o: int = int(sw["outcome"])
		seen[o] = true
		if d3.sweep_build != 0 or d3.sweep_immune <= 0:
			return "seed %d: a sweep empties the meter and starts the immunity" % sd
		if d3.knockdowns != 0 or s3.state.kd_reset != 0:
			return "seed %d: a sweep is never a knockdown" % sd
		match o:
			FightSim.SWEEP_KNEE:
				if d3.kneel_timer <= 0 or d3.kneel_sweep != 1:
					return "seed %d: knee outcome should kneel" % sd
			FightSim.SWEEP_STUMBLE:
				if d3.stumble <= 0:
					return "seed %d: stumble outcome should stumble" % sd
			_:
				if d3.slip_timer <= 0 or find(ev4, "slipped_down").is_empty():
					return "seed %d: ragdoll outcome should put him on the canvas" % sd
	if seen.size() != 3:
		return "all three outcomes should turn up over 160 sweeps-in-waiting (%s)" % str(seen.keys())
	return ""


static func test_leg_kick_spam_cant_chain_sweeps() -> String:
	# Leg kicks every 40 frames for 15 s into a fighter on bad legs: sweeps are spaced by the
	# immunity, and far fewer than kicks.
	for sd: int in 6:
		var sim: FightSim = make_sim(1300)
		sim.state.rng_state = SimRng.next(sd * 31 + 5)
		var d: FighterState = sim.fighter(1)
		d.hp_legs = 120
		d.cap_legs = 120
		var p1: Dictionary = {}
		for k: int in range(1, 900, 40):
			p1[k] = FightInput.KICK_REAR
		var last_up: int = -100000
		var standing: int = 0
		var sweeps: int = 0
		for k: int in range(1, 901):
			var ev: Array[Dictionary] = sim.step(int(p1.get(k, 0)), 0)
			if not Reaction.is_down(d):
				standing += 1
			if not find(ev, "swept").is_empty():
				sweeps += 1
				if standing - last_up < Cfg.SWEEP_IMMUNE_FRAMES:
					return "seed %d: swept again after only %d frames on his feet" % [sd, standing - last_up]
				last_up = standing
		if sweeps > 3:
			return "seed %d: %d sweeps from 23 leg kicks is too many" % [sd, sweeps]
	return ""


static func test_sweep_fields_are_saved_in_the_state() -> String:
	var a: FighterState = FighterState.new()
	a.kneel_sweep = 1
	a.sweep_build = 700
	a.sweep_immune = 120
	a.leg_heat = 1500
	var b: FighterState = FighterState.new()
	b.copy_from(a)
	if b.kneel_sweep != 1 or b.sweep_build != 700 or b.sweep_immune != 120 or b.leg_heat != 1500:
		return "copy_from must copy the sweep fields"
	for field: String in ["kneel_sweep", "sweep_build", "sweep_immune", "leg_heat"]:
		var c: FighterState = FighterState.new()
		c.copy_from(a)
		c.set(field, int(c.get(field)) + 1)
		if c.to_ints() == b.to_ints():
			return "to_ints must include %s" % field
	return ""


# --------------------------------------------------------------------------- reaction phase 6: edge cases

static func test_final_bell_lets_a_downed_fighter_up() -> String:
	for timer: String in ["slip_timer", "kneel_timer"]:
		var sim: FightSim = make_sim(1500)
		var d: FighterState = sim.fighter(1)
		sim.state.round = Cfg.ROUNDS
		sim.state.round_frames_left = 5
		d.set(timer, 120)
		run(sim, 5, {}, {})
		if sim.state.winner == -1:
			return "%s: the final bell should end the fight" % timer
		if int(d.get(timer)) == 0:
			return "%s: the test needs him still down at the bell" % timer
		var winner: int = sim.state.winner
		var cards: Array[int] = sim.state.cards.duplicate()
		run(sim, 130, {1: FightInput.REAR}, {1: FightInput.REAR})
		if Reaction.is_down(d):
			return "%s: he should get up after the final bell, not stay down for good" % timer
		if sim.state.winner != winner or sim.state.cards != cards or sim.fighter(0).move_id != MoveDB.NONE:
			return "%s: the decision stands and nobody can fight on" % timer
	return ""


static func test_winner_finishes_his_strike_and_impact_freeze_ends() -> String:
	var sim: FightSim = make_sim(900)
	var a: FighterState = sim.fighter(0)
	var d: FighterState = sim.fighter(1)
	d.round_knockdowns = Cfg.TKO_KNOCKDOWNS_PER_ROUND - 1
	d.hp_head = 5
	run(sim, 25, {1: FightInput.REAR}, {})
	if sim.state.winner != 0:
		return "test needs the cross to end it"
	var hp: Array[int] = [a.hp_head, a.stamina, a.max_stamina, d.hp_head]
	run(sim, 90, {}, {})
	if a.move_id != MoveDB.NONE or sim.state.hitstop != 0:
		return "the winner's strike and the impact freeze should finish (move %d, freeze %d)" % [a.move_id, sim.state.hitstop]
	if d.is_ko != 1 or Reaction.of(d) != Reaction.State.KO_DOWN:
		return "the loser stays down"
	if [a.hp_head, a.stamina, a.max_stamina, d.hp_head] != hp:
		return "no health or stamina changes after the fight"
	return ""


static func test_winner_dropped_in_a_trade_gets_up() -> String:
	# Both land on the same frame: one is knocked out, the other knocked down. The winner gets up.
	var sim: FightSim = make_sim(900)
	var ev: Array[Dictionary] = []
	sim._finish(1, FightState.RESULT_KO, ev)
	sim._knockdown(0, false, ev, 0)
	sim._check_finish_simultaneous(ev)
	if sim.state.winner != 0 or Reaction.of(sim.fighter(0)) != Reaction.State.RAGDOLLED:
		return "test needs a winner who's down"
	run(sim, Cfg.KNOCKDOWN_FRAMES + Cfg.HITSTOP_KNOCKDOWN + 5, {}, {})
	if Reaction.is_down(sim.fighter(0)) or Reaction.of(sim.fighter(1)) != Reaction.State.KO_DOWN:
		return "the winner gets up, the loser stays down"
	return ""


static func test_ko_on_the_knee_is_never_delayed() -> String:
	for sd: int in 60:
		var sim: FightSim = make_sim(850)
		sim.state.rng_state = SimRng.next(sd * 7919 + 5)
		var d: FighterState = sim.fighter(1)
		d.kneel_timer = 120
		d.hp_head = 5
		sim.fighter(0).counter_window = 60
		var ko: Dictionary = find(run(sim, 25, {1: FightInput.LEAD}, {}), "ko")
		if ko.is_empty():
			return "seed %d: a counter that empties the head on the knee is a KO" % sd
		if int(ko["delayed"]) != 0 or d.kneel_timer != 0 or Reaction.of(d) != Reaction.State.KO_DOWN:
			return "seed %d: out on the knee: down at once" % sd
	return ""


static func test_no_sweep_during_a_delayed_ko() -> String:
	var sim: FightSim = make_sim(1250)
	var d: FighterState = sim.fighter(1)
	d.ko_stumble = 100
	d.sweep_build = Cfg.SWEEP_THRESHOLD
	d.hp_legs = 60
	var ev: Array[Dictionary] = []
	sim._finish(1, FightState.RESULT_KO, ev)
	sim._check_finish_simultaneous(ev)
	var after: Array[Dictionary] = run(sim, 110, {1: FightInput.KICK_REAR, 50: FightInput.KICK_REAR}, {})
	if not find(after, "swept").is_empty() or not find(after, "hit").is_empty() or d.hp_legs != 60:
		return "leg kicks do nothing to a man who's already out on his feet"
	if count(after, "ko_fall") != 1 or Reaction.of(d) != Reaction.State.KO_DOWN:
		return "he falls once, on time"
	return ""


static func test_leg_kicks_at_a_steady_pace_can_sweep() -> String:
	# One leg kick a second into a man standing still, from an empty meter: the meter must be able to
	# fill in play (at the old threshold of 1000 it never did, whatever the pace).
	var swept: int = 0
	for sd: int in 20:
		var sim: FightSim = make_sim(1200)
		sim.state.rng_state = SimRng.next(sd * 7919 + 1)
		for g: int in 900:
			var b: int = FightInput.KICK_REAR if g % 60 == 0 else 0
			if dist(sim) > 1220 and sim.fighter(0).move_id == MoveDB.NONE:
				b |= FightInput.MOVE_FWD
			if not find(sim.step(b, 0), "swept").is_empty():
				swept += 1
				break
	if swept < 4:
		return "steady leg kicks should sweep a standing man some of the time (%d of 20)" % swept
	return ""


static func test_body_punches_in_a_row_take_a_knee() -> String:
	# Body jab, body cross, over and over on a man standing still: a knee after about 6, not at once.
	var sim: FightSim = make_sim(850)
	var hits: int = 0
	var thrown: int = 0
	for g: int in 420:
		var b: int = 0
		if g % 6 == 0:
			b = FightInput.MOD_BODY | (FightInput.LEAD if thrown % 2 == 0 else FightInput.REAR)
		if dist(sim) > 880:
			b |= FightInput.MOVE_FWD
		var ev: Array[Dictionary] = sim.step(b, 0)
		thrown += count(ev, "strike_start")
		hits += count(ev, "hit")
		if not find(ev, "kneel").is_empty():
			return "" if hits >= 4 and hits <= 8 else "the knee took %d body punches, want about 6" % hits
	return "no knee after %d body punches" % hits


# --------------------------------------------------------------------------- facial cuts

## Sets fighter i's four cuts as if he'd taken them in the fight.
static func _set_cuts(f: FighterState, sev: Array) -> void:
	for s: int in Cuts.COUNT:
		f.cut_sev[s] = int(sev[s])
		f.cut_peak[s] = int(sev[s])


## Runs the bell and the whole break. p1 = {frame of the break: buttons}. Stops as round 2 starts.
static func _run_break(sim: FightSim, p1: Dictionary = {}) -> Array[Dictionary]:
	sim.state.round_frames_left = 1
	var ev: Array[Dictionary] = sim.step(0, 0)
	var k: int = 0
	while sim.state.break_frames_left > 0:
		k += 1
		ev.append_array(sim.step(int(p1.get(k, 0)), 0))
	return ev


static func test_every_spot_can_be_cut_alone() -> String:
	# The same clean shot with different luck: each of the four spots gets cut, always just one per shot.
	var seen: Array[int] = [0, 0, 0, 0]
	for sd: int in 400:
		var st: FightState = FightState.new()
		st.setup(sd * 7919 + 3)
		var e: Dictionary = Cuts.on_head_hit(st, 1, MoveDB.CROSS, 140)
		var d: FighterState = st.fighters[1]
		var open: int = 0
		for s: int in Cuts.COUNT:
			open += 1 if d.cut_sev[s] > 0 else 0
		if e.is_empty():
			if open != 0:
				return "no cut event but a cut is open (seed %d)" % sd
			continue
		if open != 1 or d.cut_sev[int(e["spot"])] != int(e["severity"]):
			return "one shot opens exactly the spot it reports (seed %d)" % sd
		if Cuts.bleeding(st.fighters[0]) != 0:
			return "the man who threw it got cut"
		seen[int(e["spot"])] += 1
	for s: int in Cuts.COUNT:
		if seen[s] == 0:
			return "%s was never cut in 400 shots %s" % [Cuts.NAMES[s], seen]
	return ""


static func test_cuts_land_on_the_right_side() -> String:
	# Facing each other: his left hand / leg finds the other man's right side, and the other way round.
	for roll: int in 1000:
		for m: int in [MoveDB.LEAD_HOOK, MoveDB.LEAD_HEAD_KICK]:
			if Cuts.is_left(Cuts.spot_for(m, roll)):
				return "a left hook / kick can't cut his left side"
		for m: int in [MoveDB.REAR_HOOK, MoveDB.HEAD_KICK]:
			if not Cuts.is_left(Cuts.spot_for(m, roll)):
				return "a right hook / kick can't cut his right side"
	for m: int in Cuts.LANDS.keys():
		var sum: int = 0
		for w: int in Cuts.LANDS[m]:
			sum += w
		if sum != 1000:
			return "%s: landing spots add up to %d, not 1000" % [MoveDB.get_move(m)["name"], sum]
	return ""


static func test_light_and_blocked_shots_never_cut() -> String:
	var f: FighterState = FighterState.new()
	for s: int in Cuts.COUNT:
		f.cut_wear[s] = 1000
		if Cuts.chance_pm(f, s, MoveDB.JAB, int(MoveDB.get_move(MoveDB.JAB)["damage"])) != 0:
			return "a plain jab must never cut"
	for sd: int in 60:
		var sim: FightSim = make_sim(900)
		sim.state.rng_state = SimRng.next(sd * 7919 + 1)
		var ev: Array[Dictionary] = run(sim, 30, {4: FightInput.REAR}, {}, 0, FightInput.BLOCK)
		if find(ev, "blocked").is_empty():
			return "setup: the cross should be blocked"
		if not find(ev, "cut").is_empty() or sim.fighter(1).cut_wear != ([0, 0, 0, 0] as Array[int]):
			return "a blocked shot marked his face"
	return ""


static func test_cut_chance_follows_power_and_wear() -> String:
	var f: FighterState = FighterState.new()
	var soft: int = Cuts.chance_pm(f, 0, MoveDB.CROSS, 85)
	var hard: int = Cuts.chance_pm(f, 0, MoveDB.CROSS, 170)
	var kick: int = Cuts.chance_pm(f, 0, MoveDB.HEAD_KICK, 170)
	if not (soft > 0 and hard > soft and kick > hard):
		return "harder shots and shins cut more (%d, %d, %d)" % [soft, hard, kick]
	if soft > 150:
		return "an ordinary cross should rarely cut (%d per mille)" % soft
	f.cut_wear[0] = 800
	var worn: int = Cuts.chance_pm(f, 0, MoveDB.CROSS, 85)
	if worn <= soft or Cuts.chance_pm(f, 1, MoveDB.CROSS, 85) != soft:
		return "only the battered spot gets easier to cut"
	f.cut_peak[0] = 300
	if Cuts.chance_pm(f, 0, MoveDB.CROSS, 85) <= worn:
		return "an old cut opens more easily"
	if Cuts.chance_pm(f, 0, MoveDB.HEAD_KICK, 900) > Cfg.CUT_CHANCE_MAX:
		return "chance over its cap"
	return ""


static func test_cuts_get_worse_and_stay_separate() -> String:
	var st: FightState = FightState.new()
	st.setup(5)
	var d: FighterState = st.fighters[1]
	_set_cuts(d, [0, 0, 200, 0])
	var before: int = 200
	var worse: int = 0
	for k: int in 400:
		var e: Dictionary = Cuts.on_head_hit(st, 1, MoveDB.LEAD_HOOK, 150)
		if d.cut_sev[Cuts.LEFT_CHEEK] != 0 or d.cut_sev[Cuts.LEFT_BROW] != 0:
			return "left hooks opened a cut on his left side"
		if d.cut_sev[Cuts.RIGHT_CHEEK] < before:
			return "a cut got better from being hit"
		if d.cut_sev[Cuts.RIGHT_CHEEK] > before:
			worse += 1
			if int(e["spot"]) != Cuts.RIGHT_CHEEK or bool(e["opened"]):
				return "a cut that was open already should be reported as widened"
		before = d.cut_sev[Cuts.RIGHT_CHEEK]
	if worse == 0 or before != 1000 or d.cut_peak[Cuts.RIGHT_CHEEK] != 1000:
		return "it should have built up to its worst (%d)" % before
	return ""


static func test_cut_state_is_saved_copied_and_checksummed() -> String:
	var a: FightState = FightState.new()
	a.setup(9)
	var base: int = a.checksum()
	for field: String in ["cut_sev", "cut_peak", "cut_wear", "cut_taped"]:
		for s: int in Cuts.COUNT:
			for i: int in 2:
				var b: FightState = a.duplicate_state()
				(b.fighters[i].get(field) as Array)[s] = 1
				if b.checksum() == base:
					return "%s[%d] isn't in the checksum" % [field, s]
				if a.checksum() != base:
					return "%s is shared between a saved state and the live one" % field
				if (b.duplicate_state() as FightState).checksum() != b.checksum():
					return "%s isn't copied" % field
	var c: FightState = a.duplicate_state()
	c.fighters[0].cut_focus = 2
	if c.checksum() == base or (c.duplicate_state() as FightState).checksum() != c.checksum():
		return "cut_focus isn't saved"
	return ""


static func test_rollback_through_cuts_and_the_corner() -> String:
	# Save before the bell, play the break with a cut picked, rewind, play it again: same fight.
	var sim: FightSim = make_sim(1400)
	_set_cuts(sim.fighter(0), [300, 500, 0, 800])
	_set_cuts(sim.fighter(1), [0, 250, 700, 0])
	sim.state.round_frames_left = 5
	var saved: FightState = sim.state.duplicate_state()
	var sums: Array[int] = [0, 0]
	for go: int in 2:
		sim.state.copy_from(saved)
		run(sim, 400, {60: FightInput.KICK_LEAD, 340: FightInput.REAR}, {90: FightInput.REAR})
		sums[go] = sim.state.checksum()
	return "" if sums[0] == sums[1] else "replaying the break gave a different fight"


static func test_corner_closes_small_cuts() -> String:
	var sim: FightSim = make_sim(2400)
	_set_cuts(sim.fighter(0), [0, 260, 0, 0])
	var ev: Array[Dictionary] = _run_break(sim)
	var f: FighterState = sim.fighter(0)
	if f.cut_sev[Cuts.LEFT_BROW] != 0 or f.cut_taped[Cuts.LEFT_BROW] != 1:
		return "a small cut should be closed (%d)" % f.cut_sev[Cuts.LEFT_BROW]
	if f.cut_peak[Cuts.LEFT_BROW] != 260:
		return "a closed cut is still a weak spot: its worst is kept"
	var t: Dictionary = find(ev, "cut_treated")
	if t.is_empty() or not bool(t["closed"]) or int(t["fighter"]) != 0 or count(ev, "cut_treated") != 1:
		return "it should be reported closed, once"
	return ""


static func test_corner_cannot_close_a_deep_cut() -> String:
	var sim: FightSim = make_sim(2400)
	_set_cuts(sim.fighter(1), [0, 0, 850, 0]) # CPU's side: the corner works for both
	_run_break(sim)
	var f: FighterState = sim.fighter(1)
	var left: int = (850 - Cfg.CUT_FULL_HEAL_PEAK) * Cfg.CUT_LASTING_PERMILLE / 1000
	if f.cut_sev[Cuts.RIGHT_CHEEK] != maxi(left, 850 - Cfg.CUT_TREAT_PER_FRAME * Cfg.ROUND_BREAK_FRAMES):
		return "a deep cut should come out better but still open (%d)" % f.cut_sev[Cuts.RIGHT_CHEEK]
	# A second break can't take it any further.
	var again: int = f.cut_sev[Cuts.RIGHT_CHEEK]
	_run_break(sim)
	return "" if f.cut_sev[Cuts.RIGHT_CHEEK] == mini(again, left) else "lasting damage was healed away"


static func test_corner_runs_out_of_time() -> String:
	# Four bad cuts: he finishes them one at a time, worst first, and some stay as they were.
	var sim: FightSim = make_sim(2400)
	var start: Array = [440, 430, 420, 410]
	_set_cuts(sim.fighter(0), start)
	_run_break(sim)
	var f: FighterState = sim.fighter(0)
	if f.cut_sev[0] != 0:
		return "the worst cut is done first (%s)" % [f.cut_sev]
	if f.cut_sev[2] != 420 or f.cut_sev[3] != 410 or f.cut_taped[2] == 1 or f.cut_taped[3] == 1:
		return "there's no time for the last two: they stay open (%s)" % [f.cut_sev]
	if f.cut_sev[1] <= 0 or f.cut_sev[1] >= 430:
		return "the second should be part done (%s)" % [f.cut_sev]
	return "" if f.cut_focus == -1 else "the pick should be forgotten when the round starts"


static func test_pick_which_cut_gets_treated() -> String:
	var keys: Dictionary = {FightInput.LEAD: Cuts.LEFT_BROW, FightInput.REAR: Cuts.RIGHT_BROW,
		FightInput.KICK_LEAD: Cuts.LEFT_CHEEK, FightInput.KICK_REAR: Cuts.RIGHT_CHEEK}
	for b: int in keys.keys():
		var sim: FightSim = make_sim(2400)
		_set_cuts(sim.fighter(0), [440, 440, 440, 440])
		var ev: Array[Dictionary] = _run_break(sim, {2: b})
		var want: int = keys[b]
		if sim.fighter(0).cut_sev[want] != 0 or int(find(ev, "cut_treated")["spot"]) != want:
			return "button %d should have the %s closed first" % [b, Cuts.NAMES[want]]
	# Asking for a spot that isn't cut changes nothing, and no strike comes out of it.
	var s2: FightSim = make_sim(2400)
	_set_cuts(s2.fighter(0), [0, 0, 0, 300])
	var ev2: Array[Dictionary] = _run_break(s2, {2: FightInput.LEAD})
	if s2.fighter(0).cut_sev[3] != 0 or not find(ev2, "strike_start").is_empty():
		return "picking a spot with no cut should leave the corner on the real one"
	return ""


static func test_treatment_leaves_everything_else_alone() -> String:
	# The same break with and without cuts: only the cuts differ afterwards.
	var sums: Array[int] = []
	var wear: Array[int] = [120, 340, 560, 780]
	for cut: int in 2:
		var sim: FightSim = make_sim(2400)
		var f: FighterState = sim.fighter(0)
		f.hp_head = 300; f.cap_head = 600; f.hp_body = 500; f.cap_body = 700; f.hp_legs = 200; f.cap_legs = 400
		f.max_stamina = 7000; f.stamina = 1000; f.knockdowns = 2
		f.cut_wear = wear.duplicate()
		if cut == 1:
			_set_cuts(f, [300, 0, 900, 0])
		_run_break(sim)
		if f.cut_wear != wear:
			return "treating the cuts changed the bruising"
		_set_cuts(f, [0, 0, 0, 0])
		f.cut_taped = [0, 0, 0, 0]
		sums.append(sim.state.checksum())
	return "" if sums[0] == sums[1] else "treating cuts changed something that isn't a cut"


static func test_closed_cut_can_be_opened_again() -> String:
	var st: FightState = FightState.new()
	st.setup(77)
	var d: FighterState = st.fighters[1]
	d.cut_peak[Cuts.LEFT_CHEEK] = 400
	d.cut_taped[Cuts.LEFT_CHEEK] = 1
	for k: int in 300:
		var e: Dictionary = Cuts.on_head_hit(st, 1, MoveDB.REAR_HOOK, 110)
		if e.is_empty() or int(e["spot"]) != Cuts.LEFT_CHEEK:
			continue
		if not bool(e["reopened"]) or d.cut_taped[Cuts.LEFT_CHEEK] != 0 or d.cut_sev[Cuts.LEFT_CHEEK] <= 0:
			return "the strips come off and it bleeds again"
		return "" if d.cut_peak[Cuts.LEFT_CHEEK] >= 400 else "its worst can't go down"
	return "300 hooks never opened it again"


static func test_bleeding_slows_head_recovery_only() -> String:
	# 20 s of rest from the same state: (head, body) recovered with no cuts, some, and all pouring.
	var head: Array[int] = []
	var body: Array[int] = []
	for sev: int in [0, 500, 1000]:
		var sim: FightSim = make_sim(2400)
		var f: FighterState = sim.fighter(0)
		f.hp_head = 100; f.hp_body = 100
		_set_cuts(f, [sev, 0, 0, 0])
		run(sim, 600, {}, {})
		head.append(f.hp_head - 100)
		body.append(f.hp_body - 100)
	if body[0] != body[1] or body[1] != body[2]:
		return "cuts shouldn't touch the body's recovery %s" % [body]
	for k: int in [1, 2]:
		var want: int = head[0] * (1000 - k * Cfg.CUT_REGEN_LOSS_PERMILLE / 2) / 1000
		if absi(head[k] - want) > 2:
			return "head recovery %s, want about %d for step %d" % [head, want, k]
	return ""


static func test_cuts_are_rare_and_the_same_every_time() -> String:
	# CPU vs CPU: cuts happen, on both men, from a small share of the clean head shots, and the same
	# fight cuts the same way twice.
	var heads: int = 0
	var cuts: Array[int] = [0, 0]
	for sd: int in 8:
		var sums: Array[int] = []
		for go: int in (2 if sd < 2 else 1):
			var sim: FightSim = FightSim.new(500 + sd * 31)
			var ai: Array[DummyAI] = [DummyAI.new(sd + 1), DummyAI.new(sd + 100)]
			for a: DummyAI in ai:
				a.level = 3
			var g: int = 0
			while sim.state.winner == -1 and g < 60 * 100:
				g += 1
				for e: Dictionary in sim.step(ai[0].think(sim.state, 0, DummyAI.MODE_SPAR), ai[1].think(sim.state, 1, DummyAI.MODE_SPAR)):
					if go == 0 and e["type"] == "hit" and int(e["zone"]) == MoveDB.ZONE_HEAD:
						heads += 1
					elif go == 0 and e["type"] == "cut":
						cuts[int(e["fighter"])] += 1
			sums.append(sim.state.checksum())
		if sums.size() == 2 and sums[0] != sums[1]:
			return "fight %d went differently the second time" % sd
	var share: float = float(cuts[0] + cuts[1]) / float(maxi(1, heads))
	if cuts[0] == 0 or cuts[1] == 0:
		return "both fighters should pick up cuts over 8 fights %s" % [cuts]
	if share < 0.02 or share > 0.15:
		return "%.1f%% of clean head shots cut, want 2-15%%" % (share * 100.0)
	return ""

# --------------------------------------------------------------------------- blocking after a caught kick

## A fight in which P2 has just caught P1's `chord` (the seed is looked for: a catch is a 60% roll).
static func _caught(chord: int, kicker: int = 1, catcher: int = 1) -> FightSim:
	var windup: int = int(MoveDB.get_move(FightInput.strike_from(chord, chord))["windup"])
	for sd: int in range(1, 60):
		var sim: FightSim = FightSim.new(sd)
		sim.fighter(0).weight_class = kicker
		sim.fighter(1).weight_class = catcher
		sim.fighter(0).pos_y = 550
		sim.fighter(1).pos_y = -550
		sim.fighter(0).pos_x = 0
		sim.fighter(1).pos_x = 0
		for k: int in range(1, windup + 8):
			sim.step(chord if k == 1 else 0, FightInput.BLOCK | FightInput.MOD_BODY if k > windup - 3 else 0)
			if sim.fighter(0).caught_leg > 0:
				return sim
	return null


static func test_guard_comes_back_after_a_caught_kick() -> String:
	for chord: int in [FightInput.KICK_REAR | FightInput.MOD_BODY, FightInput.KICK_LEAD | FightInput.MOD_BODY,
			FightInput.TEEP_CHORD, FightInput.REAR_TEEP_CHORD]:
		var sim: FightSim = _caught(chord)
		if sim == null:
			return "kick %d was never caught" % chord
		var f: FighterState = sim.fighter(0)
		for k: int in range(1, 60):
			sim.step(FightInput.BLOCK, 0)
			var want: int = 1 if k >= Cfg.CATCH_DROP_FRAMES else 0
			if f.blocking != want:
				return "guard is %d, %d frames after the catch (leg held %d)" % [f.blocking, k, f.caught_leg]
			if k == Cfg.CATCH_DROP_FRAMES and f.caught_leg == 0:
				return "he should be able to guard while the leg is still held"
		# Not locked in, not locked out.
		sim.step(0, 0)
		if f.blocking != 0:
			return "letting go of the button should lower the guard"
	if Cfg.CATCH_DROP_FRAMES != 18:
		return "0.3 s is 18 frames"
	return ""


static func test_caught_guard_follows_the_button_and_the_level() -> String:
	var sim: FightSim = _caught(FightInput.KICK_REAR | FightInput.MOD_BODY)
	run(sim, 20, {}, {}, 0)
	var f: FighterState = sim.fighter(0)
	for c: Array in [[FightInput.BLOCK, 1], [0, 0], [FightInput.BLOCK | FightInput.MOD_BODY, 2], [0, 0]]:
		sim.step(int(c[0]), 0)
		if f.caught_leg == 0 or f.blocking != int(c[1]):
			return "buttons %d: guard %d (held %d)" % [c[0], f.blocking, f.caught_leg]
	# He still can't strike out of it.
	sim.step(FightInput.LEAD, 0)
	sim.step(0, 0)
	if f.last_move == MoveDB.JAB or f.buffered_move != MoveDB.NONE:
		return "no striking on one leg"
	return ""


static func test_caught_kick_punch_too_early_and_too_late() -> String:
	# A cross thrown at once lands while his hands are down; one thrown late meets the guard.
	for c: Array in [[1, "hit"], [16, "blocked"]]:
		var sim: FightSim = _caught(FightInput.KICK_REAR | FightInput.MOD_BODY)
		var ev: Array[Dictionary] = []
		for k: int in range(1, 60):
			ev.append_array(sim.step(FightInput.BLOCK, FightInput.REAR if k == int(c[0]) else 0))
		if find(ev, c[1]).is_empty():
			return "a cross %d frames after the catch should be %s" % [c[0], c[1]]
	# The guard still up when the leg is let go, and the high guard doesn't cover the body.
	var sim2: FightSim = _caught(FightInput.KICK_REAR | FightInput.MOD_BODY)
	var ev2: Array[Dictionary] = []
	for k: int in range(1, 60):
		ev2.append_array(sim2.step(FightInput.BLOCK, FightInput.REAR | FightInput.MOD_BODY if k == 16 else 0))
	if find(ev2, "hit").is_empty() or int(find(ev2, "hit")["zone"]) != MoveDB.ZONE_BODY:
		return "a body cross should go under the high guard"
	return ""


static func test_leg_is_let_go_when_the_hand_is_needed() -> String:
	# The right leg is held in the left hand: a left hook (blocked) lets it go, a right cross doesn't. A kick does (a leg
	# kick can't be blocked by a man on one leg: test_leg_kick_sweeps_a_held_man_every_time).
	var body: int = FightInput.KICK_REAR | FightInput.MOD_BODY
	for c: Array in [[FightInput.LEAD | FightInput.MOD_HOOK, true], [FightInput.REAR, false], [body, true]]:
		var sim: FightSim = _caught(FightInput.KICK_REAR | FightInput.MOD_BODY)
		var ev: Array[Dictionary] = []
		var after: int = -1
		for k: int in range(1, 45):
			ev = sim.step(FightInput.BLOCK if int(c[0]) != body else FightInput.BLOCK | FightInput.MOD_BODY,
				int(c[0]) if k == 6 else 0)
			if not find(ev, "blocked").is_empty():
				after = sim.fighter(0).caught_leg
				break
		if after == -1:
			return "%d was not blocked" % c[0]
		if (after == 0) != bool(c[1]):
			return "%d: leg held %d more frames" % [c[0], after]
	return ""


# --------------------------------------------------------------------------- caught, and the other leg swept (Fixlist #22)

const CATCHABLE: Array[int] = [FightInput.KICK_REAR | FightInput.MOD_BODY, FightInput.KICK_LEAD | FightInput.MOD_BODY,
	FightInput.TEEP_CHORD, FightInput.REAR_TEEP_CHORD]


## P2 holds P1's leg and presses `kick` `at` frames after the catch; P1 holds `guard`, P2 `walk`. Everything that happens in `frames`.
static func _sweep_held(sim: FightSim, kick: int, at: int = 12, guard: int = 0, walk: int = 0, frames: int = 80) -> Array[Dictionary]:
	return run(sim, frames, {}, {at: kick}, guard, walk)


static func _fell(ev: Array[Dictionary]) -> bool:
	return bool(find(ev, "swept").get("held", false)) and int(find(ev, "swept")["outcome"]) == FightSim.SWEEP_RAGDOLL \
		and not find(ev, "slipped_down").is_empty()


static func test_leg_kick_sweeps_a_held_man_every_time() -> String:
	# Every kick that can be caught, both leg kicks, all weights, whatever he does with his guard.
	var falls: int = 0
	for chord: int in CATCHABLE:
		for kick: int in [FightInput.KICK_LEAD, FightInput.KICK_REAR]:
			for kicker: int in 3:
				for catcher: int in 3:
					for guard: int in [0, FightInput.BLOCK, LOW_GUARD]:
						var sim: FightSim = _caught(chord, kicker, catcher)
						# (Late enough that his guard is back up when it lands.)
						var ev: Array[Dictionary] = _sweep_held(sim, kick, 12, guard, 0, 40)
						var a: FighterState = sim.fighter(0)
						var what: String = "kick %d caught, leg kick %d, weights %d v %d, guard %d" % [chord, kick, kicker, catcher, guard]
						if not _fell(ev):
							return "%s: not swept" % what
						if not find(ev, "blocked").is_empty() or not find(ev, "checked").is_empty() or not find(ev, "knockdown").is_empty() \
								or not find(ev, "stumble").is_empty() or not find(ev, "kneel").is_empty() or not find(ev, "stagger").is_empty():
							return "%s: a clean fall and nothing else" % what
						if a.slip_timer == 0 or Reaction.of(a) != Reaction.State.RAGDOLLED or a.knockdowns != 0 or sim.state.kd_reset != 0:
							return "%s: on the canvas, not a knockdown" % what
						if a.caught_leg != 0 or a.caught_age != 0 or a.move_id != MoveDB.NONE or a.blocking != 0 or a.hitstun != 0 \
								or a.buffered_move != MoveDB.NONE or a.off_bal != 0 or a.sweep_build != 0 or a.sweep_immune != Cfg.SWEEP_IMMUNE_FRAMES:
							return "%s: nothing of the hold is left" % what
						falls += 1
						# Up again after the usual time, with the usual grace, and both can go on.
						var up: Array[Dictionary] = run(sim, Cfg.SLIP_FRAMES + 5, {}, {})
						if find(up, "slip_up").is_empty() or a.kd_protect == 0 or not a.is_free() or not sim.fighter(1).is_free():
							return "%s: back up and free" % what
	return "" if falls == 4 * 2 * 9 * 3 else "%d falls" % falls


static func test_nothing_saves_a_held_man_from_the_sweep() -> String:
	# Not the immunity after the last sweep, not the grace after getting up, not a lean, not luck; bad legs and an empty tank don't matter either.
	for kick: int in [FightInput.KICK_LEAD, FightInput.KICK_REAR]:
		for c: int in 8:
			for sd: int in range(1, 6):
				var sim: FightSim = _caught(CATCHABLE[sd % 4])
				var a: FighterState = sim.fighter(0)
				sim.state.rng_state = SimRng.next(sd * 7919 + 1)
				var hold: int = 0
				match c:
					0: a.sweep_immune = Cfg.SWEEP_IMMUNE_FRAMES
					1: a.kd_protect = 200
					2: hold = FightInput.head_bits(0, -100)
					3: hold = FightInput.head_bits(100, 0) | FightInput.BLOCK
					4: a.hp_legs = 0
					5: a.stamina = 0
					6: sim.fighter(1).stamina = 0
					7: a.guard = 1
				if not _fell(_sweep_held(sim, kick, 10, hold)):
					return "case %d, leg kick %d: not swept" % [c, kick]
	return ""


static func test_the_leg_is_held_until_the_leg_kick_is_there() -> String:
	# However late in the hold he presses, it still works: standing still, backing off with the leg, out of breath.
	var window: Dictionary = {}
	for kick: int in [FightInput.KICK_LEAD, FightInput.KICK_REAR]:
		for walk: int in [0, FightInput.MOVE_BACK, FightInput.MOVE_LEFT]:
			for tired: bool in [false, true]:
				var last: int = 0
				for at: int in range(1, 80):
					var sim: FightSim = _caught(CATCHABLE[at % 4])
					if tired:
						sim.fighter(1).stamina = 0
						sim.fighter(1).exhausted = 90
					var held: bool = false
					var ev: Array[Dictionary] = []
					for k: int in range(1, at + 60):
						if k == at:
							held = sim.fighter(0).caught_leg > 0
						ev.append_array(sim.step(0, walk | (kick if k == at else 0)))
					if _fell(ev) != held:
						return "leg kick %d pressed %d frames after the catch (leg %s, walk %d, tired %s): %s" % [kick, at, "held" if held else "free", walk, tired,
							"swept" if _fell(ev) else "not swept"]
					if held:
						last = at
				window[last] = true
				if last < 24:
					return "only %d frames to press it in" % last
	print("    frames after the catch in which a leg kick can be pressed: ", window.keys())
	return ""


static func test_the_hold_is_no_longer_for_anything_else() -> String:
	# Only a leg kick on its way keeps the leg: nothing pressed, a feinted leg kick or one that starts too late doesn't.
	var plain: int = -1
	var sim: FightSim = _caught(CATCHABLE[0])
	for k: int in range(1, 90):
		sim.step(0, 0)
		if sim.fighter(0).caught_leg == 0:
			plain = k
			break
	if plain != Cfg.CATCH_HOLD_FRAMES + Cfg.HITSTOP_BLOCK - 1: # (the frame it is caught on is one of them)
		return "the leg is held %d frames" % plain
	var s2: FightSim = _caught(CATCHABLE[0])
	var ev: Array[Dictionary] = []
	for k: int in range(1, plain + 10):
		# (Early in the wind-up the guard pulls it back.)
		ev.append_array(s2.step(0, FightInput.KICK_REAR if k == plain - 4 else (FightInput.BLOCK if k == plain - 1 else 0)))
	if find(ev, "feint").is_empty() or s2.fighter(0).caught_leg != 0:
		return "a feinted leg kick doesn't keep hold of him (%d)" % s2.fighter(0).caught_leg
	# (Nor for as long as it is still shown: he lets go when he would have anyway.)
	for tap: int in [plain - 3, plain - 2, plain - 1]:
		var s5: FightSim = _caught(CATCHABLE[0])
		for k: int in range(1, plain + 2):
			s5.step(0, FightInput.KICK_REAR if k == plain - 4 else (FightInput.BLOCK if k == tap else 0))
		if s5.fighter(0).caught_leg != 0:
			return "a leg kick being pulled back holds on to him"
	# Let go of, it is a leg kick like any other.
	var s3: FightSim = _caught(CATCHABLE[0])
	var ev3: Array[Dictionary] = _sweep_held(s3, FightInput.KICK_REAR, plain + 1)
	if find(ev3, "hit").is_empty() or bool(find(ev3, "swept").get("held", false)) or s3.fighter(0).slip_timer != 0:
		return "a leg kick after he has let go is a plain one"
	# With the guard still held the same buttons are a body kick or a knee: they hit him, but take nothing away.
	for b: Array in [[LOW_GUARD, MoveDB.BODY_KICK], [FightInput.MOD_BODY, MoveDB.BODY_KICK], [FightInput.BLOCK, MoveDB.REAR_KNEE]]:
		var s4: FightSim = _caught(CATCHABLE[0])
		var ev4: Array[Dictionary] = _sweep_held(s4, FightInput.KICK_REAR, 12, 0, b[0])
		if int(find(ev4, "strike_start").get("move", -1)) != int(b[1]) or bool(find(ev4, "swept").get("held", false)) or s4.fighter(0).caught_leg != 0:
			return "holding %d it is the %s and no sweep" % [b[0], MoveDB.get_move(b[1])["name"]]
	return ""


static func test_he_hops_after_the_man_with_his_leg() -> String:
	# Walked back with, he stays in reach of the hand (and of the leg kick), without a jump.
	var sim: FightSim = _caught(CATCHABLE[0])
	var far: int = 0
	var step: int = 0
	var was: int = sim.fighter(0).pos_y
	for k: int in range(1, 46):
		sim.step(0, FightInput.MOVE_BACK)
		far = maxi(far, sim.fighter(0).pos_y - sim.fighter(1).pos_y)
		if k > 20:
			step = maxi(step, absi(sim.fighter(0).pos_y - was))
		was = sim.fighter(0).pos_y
	if sim.fighter(0).caught_leg == 0 or sim.fighter(1).pos_y > -900 or far > Cfg.CATCH_DRAG_MM + 5 or step > Cfg.CATCH_DRAG_STEP_MM:
		return "%d mm apart at most, %d mm a frame" % [far, step]
	return ""


static func test_a_held_sweep_does_not_save_a_beaten_man() -> String:
	# Out of health it is the knockdown it always was, and the third one in a round still ends the fight.
	var sim: FightSim = _caught(CATCHABLE[0])
	sim.fighter(0).hp_body = 0
	sim.fighter(0).cap_body = 0
	sim.fighter(0).regen_delay = 600
	var ev: Array[Dictionary] = _sweep_held(sim, FightInput.KICK_REAR)
	if find(ev, "knockdown").is_empty() or not find(ev, "slipped_down").is_empty() or sim.fighter(0).knockdowns != 1:
		return "out of health: a counted knockdown, not a sweep"
	var s2: FightSim = _caught(CATCHABLE[0])
	s2.fighter(0).hp_body = 0
	s2.fighter(0).cap_body = 0
	s2.fighter(0).regen_delay = 600
	s2.fighter(0).round_knockdowns = Cfg.TKO_KNOCKDOWNS_PER_ROUND - 1
	if find(_sweep_held(s2, FightInput.KICK_REAR), "tko").is_empty() or s2.state.winner != 1:
		return "the last knockdown of the round ends the fight"
	return ""


static func test_held_sweep_replays_and_rolls_back() -> String:
	# From a copy taken with the kick on its way and the hold run out, the same inputs give the same fight.
	var sim: FightSim = _caught(CATCHABLE[1])
	run(sim, 44, {}, {38: FightInput.KICK_REAR}, FightInput.BLOCK)
	var saved: FightState = FightState.new()
	saved.copy_from(sim.state)
	var ends: Array = []
	var fell: Array[bool] = []
	for pass_n: int in 2:
		if pass_n == 1:
			sim.state.copy_from(saved)
		var ev: Array[Dictionary] = []
		var inp: PackedInt64Array = random_inputs(77, 400)
		for k: int in inp.size():
			ev.append_array(sim.step(inp[k], 0 if k < 14 else inp[inp.size() - 1 - k]))
		fell.append(_fell(ev))
		ends.append(sim.state.checksum())
	if not fell[0] or not fell[1]:
		return "setup: he should be swept"
	return "" if ends[0] == ends[1] else "the replay from the saved state differs"


static func test_cpu_sweeps_a_caught_kicker_more_by_level() -> String:
	var share: Array[int] = []
	for lv: int in DummyAI.LEVELS.size():
		var falls: int = 0
		var punches: int = 0
		for sd: int in 120:
			var sim: FightSim = _caught(CATCHABLE[sd % 4])
			var ai: DummyAI = DummyAI.new(sd * 31 + 7)
			ai.level = lv
			var ev: Array[Dictionary] = []
			for k: int in 50:
				ev.append_array(sim.step(0, ai.think(sim.state, 1, DummyAI.MODE_SPAR)))
			falls += 1 if _fell(ev) else 0
			punches += 1 if not find(ev, "hit").is_empty() and MoveDB.is_punch(int(find(ev, "hit")["move"])) else 0
		share.append(100 * falls / 120)
		if punches < 30:
			return "%s: hardly punches a caught man any more (%d of 120)" % [DummyAI.LEVEL_NAMES[lv], punches]
	print("    caught kicks the CPU answers with the sweep: %d / %d / %d / %d / %d%% by level" % share)
	for lv: int in range(1, share.size()):
		if share[lv] <= share[lv - 1]:
			return "more of them at every level: %s" % str(share)
	return "" if share[0] <= 7 and share[4] >= 35 else "Amateur next to never, Champion often: %s" % str(share)


# --------------------------------------------------------------------------- knees and a lowered head

## One knee into a man holding his head at (hx, hy) (per cent) the whole time.
static func _knee_at(chord: int, dist: int, hx: int, hy: int, hold: int = 0) -> Dictionary:
	var sim: FightSim = make_sim(dist)
	var out: Dictionary = {}
	var b: int = FightInput.head_bits(hx, hy) | hold
	for k: int in range(1, 50):
		for e: Dictionary in sim.step(chord if k == 20 else 0, b):
			if e["type"] in ["hit", "blocked"] and out.is_empty():
				out = e.duplicate()
	return out


static func test_knees_reach_a_lowered_head() -> String:
	for chord: int in [FightInput.LEAD_KNEE_CHORD, FightInput.REAR_KNEE_CHORD]:
		for dist: int in [700, 850, 950]:
			var low: Dictionary = _knee_at(chord, dist, 0, 100)
			if low.is_empty() or int(low["zone"]) != MoveDB.ZONE_HEAD:
				return "%d at %d mm: a deep dip should meet the knee with the face, got %s" % [chord, dist, low]
			for c: Array in [[0, 0, "standing"], [0, 35, "a little dip"], [100, 0, "slipped right"], [-100, 0, "slipped left"],
					[0, -100, "leaning back"], [75, 65, "low, but off to the right"], [-75, 65, "low, but off to the left"]]:
				var e: Dictionary = _knee_at(chord, dist, c[0], c[1])
				if e.is_empty() or int(e["zone"]) != MoveDB.ZONE_BODY:
					return "%d at %d mm, %s: should land on the body, got %s" % [chord, dist, c[2], e]
	return ""


static func test_knee_height_is_what_decides() -> String:
	# From standing to a full dip, body until the head is low enough, then head: one change, no gaps.
	for chord: int in [FightInput.LEAD_KNEE_CHORD, FightInput.REAR_KNEE_CHORD]:
		var from: int = -1
		for hy: int in range(0, 101, 5):
			var z: int = int(_knee_at(chord, 800, 0, hy).get("zone", -1))
			if z == MoveDB.ZONE_HEAD and from < 0:
				from = hy
			elif from >= 0 and z != MoveDB.ZONE_HEAD:
				return "%d: head at %d but not at %d" % [chord, from, hy]
		if from < 50 or from > 80:
			return "%d: head found from %d%% of a dip" % [chord, from]
	# Behind the high guard he can't dip that far: it goes to the body. Low guard and a dip: the face.
	if int(_knee_at(FightInput.REAR_KNEE_CHORD, 800, 0, 100, FightInput.BLOCK)["zone"]) != MoveDB.ZONE_BODY:
		return "high guard: should be the body"
	var lg: Dictionary = _knee_at(FightInput.REAR_KNEE_CHORD, 800, 0, 100, FightInput.BLOCK | FightInput.MOD_BODY)
	if int(lg["zone"]) != MoveDB.ZONE_HEAD or String(lg["type"]) != "hit":
		return "bent over behind a low guard his face is open"
	if String(_knee_at(FightInput.REAR_KNEE_CHORD, 800, 0, 0, FightInput.BLOCK | FightInput.MOD_BODY)["type"]) != "blocked":
		return "upright behind a low guard the knee is blocked"
	# Out of reach is out of reach.
	if not _knee_at(FightInput.REAR_KNEE_CHORD, 1150, 0, 100).is_empty():
		return "a knee from 1.15 m should fall short of a dipped head"
	return ""


# --------------------------------------------------------------------------- high teeps

static func test_high_teep_controls_and_neighbours() -> String:
	var rb: int = FightInput.MOD_CLOSE
	for c: Array in [[rb | FightInput.KICK_LEAD, MoveDB.LEAD_HIGH_TEEP], [rb | FightInput.KICK_REAR, MoveDB.REAR_HIGH_TEEP],
			[rb | FightInput.LEAD, MoveDB.LEAD_UPPERCUT], [rb | FightInput.REAR, MoveDB.REAR_UPPERCUT],
			[FightInput.TEEP_CHORD, MoveDB.TEEP], [FightInput.REAR_TEEP_CHORD, MoveDB.REAR_TEEP],
			[FightInput.LEAD_KNEE_CHORD, MoveDB.LEAD_KNEE], [FightInput.REAR_KNEE_CHORD, MoveDB.REAR_KNEE],
			[FightInput.PUSH_OFF_CHORD, MoveDB.PUSH_OFF], [FightInput.LEAD | FightInput.MOD_HOOK, MoveDB.LEAD_HOOK],
			[FightInput.REAR | FightInput.MOD_HOOK | FightInput.BLOCK, MoveDB.REAR_HOOK],
			[FightInput.LEAD | FightInput.MOD_HOOK | FightInput.BLOCK, MoveDB.LEAD_HOOK],
			[FightInput.LEAD | FightInput.BLOCK, MoveDB.JAB]]:
		var sim: FightSim = make_sim(1300)
		if not FightInput.is_guard_strike(int(c[0]), int(c[0])): # (guard and punch in the same press call each other off)
			sim.step(int(c[0]) & FightInput.BLOCK, 0)
		sim.step(int(c[0]), 0)
		sim.step(int(c[0]), 0)
		if sim.fighter(0).move_id != int(c[1]):
			return "buttons %d should throw %s, got %d" % [c[0], MoveDB.get_move(int(c[1]))["name"], sim.fighter(0).move_id]
	return ""


static func test_high_teeps_land_and_are_beaten() -> String:
	for chord: int in [FightInput.HIGH_TEEP_CHORD, FightInput.REAR_HIGH_TEEP_CHORD]:
		var id: int = FightInput.strike_from(chord, chord)
		var m: Dictionary = MoveDB.get_move(id)
		var reach: int = int(m["range_mm"]) + int(m["lunge_mm"])
		for c: Array in [[900, 0, 0, 0, "hit"], [reach - 20, 0, 0, 0, "hit"], [reach + 60, 0, 0, 0, "whiff"],
				[950, FightInput.BLOCK, 0, 0, "blocked"], [950, FightInput.BLOCK | FightInput.MOD_BODY, 0, 0, "hit"],
				[950, 0, 100, 0, "evaded"], [950, 0, -100, 0, "evaded"], [950, 0, 0, 100, "evaded"], [1040, 0, 0, -100, "evaded"]]:
			var sim: FightSim = make_sim(int(c[0]))
			var ev: Array[Dictionary] = []
			for k: int in range(1, 60):
				# (he moves once it is on its way)
				var h: int = FightInput.head_bits(int(c[2]), int(c[3])) if k > int(m["windup"]) - 7 else 0
				ev.append_array(sim.step(chord if k == 1 else 0, int(c[1]) | h))
			if find(ev, c[4]).is_empty():
				return "%s at %d, guard %d, head %d/%d should be %s" % [m["name"], c[0], c[1], c[2], c[3], c[4]]
			var hit: Dictionary = find(ev, "hit")
			if not hit.is_empty() and int(hit["zone"]) != MoveDB.ZONE_HEAD:
				return "%s should land on the head" % m["name"]
		# No room for it: a plain teep to the body.
		var sim2: FightSim = make_sim(700)
		sim2.step(chord, 0)
		if not MoveDB.is_teep(sim2.fighter(0).move_id):
			return "%s from 0.7 m should come out as a plain teep" % m["name"]
		if MoveDB.is_catchable(id) or MoveDB.is_punch(id) or MoveDB.is_teep(id):
			return "%s is too high to catch, and no plain teep" % m["name"]
	# Between the jab and the head kick, whichever leg.
	for p: Array in [[MoveDB.LEAD_HIGH_TEEP, MoveDB.LEAD_HEAD_KICK], [MoveDB.REAR_HIGH_TEEP, MoveDB.HEAD_KICK]]:
		var t: Dictionary = MoveDB.get_move(int(p[0]))
		var k2: Dictionary = MoveDB.get_move(int(p[1]))
		if int(t["damage"]) * 3 > int(k2["damage"]) * 2 or int(t["windup"]) >= int(k2["windup"]):
			return "%s should be quicker and much lighter than %s" % [t["name"], k2["name"]]
	return ""


# --------------------------------------------------------------------------- push-off

## P1 pushes P2 off at `dist`; both `out` mm along the line toward the fence behind P2.
static func _pushed(dist: int, out: int = 0, p2: int = 0) -> Dictionary:
	var sim: FightSim = make_sim(dist)
	sim.fighter(0).pos_y -= out
	sim.fighter(1).pos_y -= out
	var ev: Array[Dictionary] = []
	var most: int = 0
	var step_max: int = 0
	var y: int = sim.fighter(1).pos_y
	for k: int in range(1, 70):
		ev.append_array(sim.step(FightInput.PUSH_OFF_CHORD if k == 1 else 0, p2))
		for i: int in 2:
			var f: FighterState = sim.fighter(i)
			most = maxi(most, CombatMath.isqrt(f.pos_x * f.pos_x + f.pos_y * f.pos_y))
		step_max = maxi(step_max, absi(sim.fighter(1).pos_y - y))
		y = sim.fighter(1).pos_y
	return {"ev": ev, "gap": dist(sim), "most": most, "step": step_max, "sim": sim}


static func test_push_off_makes_room() -> String:
	var reach: int = int(MoveDB.get_move(MoveDB.PUSH_OFF)["range_mm"]) + int(MoveDB.get_move(MoveDB.PUSH_OFF)["lunge_mm"])
	for dist_mm: int in [650, 700, 800, reach - 10]:
		var r: Dictionary = _pushed(dist_mm)
		if find(r["ev"], "pushed").is_empty():
			return "should reach him from %d mm" % dist_mm
		if int(r["gap"]) < 1150 or int(r["gap"]) > 1700:
			return "from %d mm he ends up %d mm away" % [dist_mm, r["gap"]]
		if int(r["step"]) > Cfg.PUSH_SLIDE_MAX_MM + 2:
			return "he moved %d mm in one frame" % r["step"]
		var d: FighterState = (r["sim"] as FightSim).fighter(1)
		if d.hp_head != Cfg.MAX_HP_HEAD or d.hp_body != Cfg.MAX_HP_BODY or (r["sim"] as FightSim).fighter(0).damage_dealt != 0:
			return "a push does no damage"
		if not find(r["ev"], "hit").is_empty():
			return "a push is no strike"
	for dist_mm: int in [reach + 30, 1200, 2000]:
		var r2: Dictionary = _pushed(dist_mm)
		if not find(r2["ev"], "pushed").is_empty() or find(r2["ev"], "whiff").is_empty():
			return "from %d mm it should miss" % dist_mm
	return ""


static func test_push_off_and_the_fence() -> String:
	var limit: int = Cage.corner_mm(Cfg.FIGHTER_RADIUS_MM) # (the y axis runs into a corner)
	for room: int in [0, 60, 200, 400, 900]:
		var r: Dictionary = _pushed(700, limit - 350 - room)
		if find(r["ev"], "pushed").is_empty():
			return "%d mm from the fence: no push" % room
		if int(r["most"]) > limit:
			return "%d mm from the fence: somebody is %d mm through it" % [room, int(r["most"]) - limit]
		if room < Cfg.PUSH_OFF_SLAM_MM and not find(r["ev"], "cage").is_empty():
			return "already on the fence: nothing to slam into"
		# Against the fence there is less to win, but the one who pushes gets some of it.
		var gap: int = r["gap"]
		if gap < 850 or gap > 1500:
			return "%d mm from the fence: they end up %d mm apart" % [room, gap]
	return ""


static func test_push_off_can_be_punished_and_resisted() -> String:
	# Sat down behind a low guard he goes half as far and keeps his guard.
	var plain: int = _pushed(700)["gap"]
	var braced: Dictionary = _pushed(700, 0, FightInput.BLOCK | FightInput.MOD_BODY)
	if int(braced["gap"]) > plain - 200:
		return "a low guard should hold him (%d against %d)" % [braced["gap"], plain]
	# A jab beats it to the punch.
	var sim: FightSim = make_sim(720)
	var ev: Array[Dictionary] = run(sim, 40, {1: FightInput.PUSH_OFF_CHORD}, {1: FightInput.LEAD})
	if find(ev, "hit").is_empty() or not find(ev, "pushed").is_empty():
		return "a jab thrown at the same moment should stop it"
	# One that misses leaves him open to a cross; one that lands never gives a free hit.
	var sim2: FightSim = make_sim(980)
	var ev2: Array[Dictionary] = run(sim2, 50, {1: FightInput.PUSH_OFF_CHORD}, {14: FightInput.REAR})
	if find(ev2, "hit").is_empty():
		return "a missed push should be punishable"
	var m: Dictionary = MoveDB.get_move(MoveDB.PUSH_OFF)
	if int(m["hit_stun"]) >= int(m["recovery"]):
		return "the push should not stun longer than it takes to recover from it"
	# Not a strike for the judges, but it costs him.
	var sim3: FightSim = make_sim(700)
	run(sim3, 40, {1: FightInput.PUSH_OFF_CHORD}, {})
	if Scoring.total(sim3.state.stats, 0, Scoring.THROWN, 1) != 0 or Scoring.total(sim3.state.stats, 0, Scoring.LANDED, 1) != 0:
		return "a push should not count as a strike"
	if sim3.fighter(0).max_stamina - sim3.fighter(0).stamina < 100:
		return "a push should cost stamina"
	return ""


static func test_push_off_from_a_held_guard_is_no_feint() -> String:
	var guard: int = FightInput.BLOCK | FightInput.MOD_HOOK | FightInput.MOD_CLOSE
	var sim: FightSim = make_sim(700)
	for k: int in 10:
		sim.step(guard, 0)
	sim.step(guard | FightInput.LEAD, 0)
	if sim.fighter(0).move_id != MoveDB.PUSH_OFF:
		return "the push-off's buttons with the guard already held should push off, got %d" % sim.fighter(0).move_id
	for k: int in 10:
		sim.step(guard, 0)
	if sim.fighter(0).move_id != MoveDB.PUSH_OFF:
		return "holding the guard should not call it off"
	return ""


static func test_new_moves_replay_and_roll_back() -> String:
	# The same inputs give the same fight, also from a copy taken in the middle of a caught kick.
	var sim: FightSim = _caught(FightInput.KICK_REAR | FightInput.MOD_BODY)
	run(sim, 7, {}, {}, FightInput.BLOCK)
	var saved: FightState = FightState.new()
	saved.copy_from(sim.state)
	var ends: Array = []
	for pass_n: int in 2:
		if pass_n == 1:
			sim.state.copy_from(saved)
		var inp: PackedInt64Array = random_inputs(99, 400)
		for k: int in inp.size():
			sim.step(inp[k] | (FightInput.BLOCK if k < 30 else 0), inp[inp.size() - 1 - k])
		ends.append(sim.state.checksum())
	return "" if ends[0] == ends[1] else "the replay from the saved state differs"


static func test_cpu_covers_up_when_caught() -> String:
	# The better the level, the more often its hands are back up when the punch comes.
	var by_level: Array[int] = [0, 0]
	for lv: int in 2:
		for sd: int in 40:
			var sim: FightSim = _caught(FightInput.KICK_REAR | FightInput.MOD_BODY)
			var ai: DummyAI = DummyAI.new(sd + 1)
			ai.level = [DummyAI.LEVEL_AMATEUR, DummyAI.LEVEL_CHAMPION][lv]
			for k: int in 30:
				sim.step(ai.think(sim.state, 0, DummyAI.MODE_SPAR), 0)
			by_level[lv] += 1 if sim.fighter(0).blocking != 0 else 0
	if by_level[1] < 30 or by_level[0] >= by_level[1] or by_level[0] == 0:
		return "covered up %d of 40 times as an amateur, %d as a champion" % by_level
	return ""


# --------------------------------------------------------------------------- the Amateur and a beginner (Fixlist #23)

## Kicks at a CPU held at `range_mm` that starts nothing itself, half of them at one who is hurt and hiding behind
## its guard: [caught or checked, thrown].
static func _kicks_trapped(level: int, n: int, range_mm: int = 1050) -> Array[int]:
	var kicks: Array[int] = [FightInput.KICK_REAR | FightInput.MOD_BODY, FightInput.TEEP_CHORD, FightInput.KICK_REAR,
		FightInput.KICK_LEAD | FightInput.MOD_BODY, FightInput.REAR_TEEP_CHORD, FightInput.KICK_LEAD]
	var out: Array[int] = [0, 0]
	for t: int in n:
		var sim: FightSim = make_sim(range_mm)
		var ai: DummyAI = DummyAI.new(300 + t * 11)
		ai.level = level
		if (t / kicks.size()) % 2 == 1:
			sim.fighter(1).hp_head = 300
		var at: int = 20 + t % 23
		for k: int in at + 24:
			for i: int in 2:
				sim.fighter(i).pos_x = 0
				sim.fighter(i).pos_y = range_mm / 2 - range_mm * i
			ai._idle = 60
			var ev: Array[Dictionary] = sim.step(kicks[t % kicks.size()] if k == at else 0, ai.think(sim.state, 1, DummyAI.MODE_SPAR))
			out[0] += 0 if find(ev, "caught").is_empty() and find(ev, "checked").is_empty() else 1
		out[1] += 1
	return out


## A new player's kicks don't get caught or checked: not on purpose, and not because its guard goes up at the right
## moment by accident either (that was nearly all of them).
static func test_amateur_does_not_catch_kicks() -> String:
	var am: Array[int] = _kicks_trapped(DummyAI.LEVEL_AMATEUR, 480)
	var pro: Array[int] = _kicks_trapped(DummyAI.LEVEL_PROSPECT, 240)
	print("    kicks caught or checked: Amateur %d of %d, Prospect %d of %d" % [am[0], am[1], pro[0], pro[1]])
	if am[0] * 100 > am[1]:
		return "the Amateur caught or checked %d of %d kicks" % am
	if pro[0] * 100 < pro[1] * 4:
		return "setup: a Prospect should still catch some (%d of %d)" % pro
	return ""


## Clean hits per 1000 strikes a CPU gives back within half a second. It starts nothing by itself: all of them are counters.
static func _countered_pm(level: int, n: int) -> int:
	var strikes: Array[int] = [FightInput.LEAD, FightInput.REAR, FightInput.KICK_REAR, FightInput.LEAD | FightInput.MOD_HOOK,
		FightInput.KICK_REAR | FightInput.MOD_BODY]
	var back: int = 0
	for t: int in n:
		var sim: FightSim = make_sim(850 if t % 3 > 0 else 1080) # (one in three falls short)
		var ai: DummyAI = DummyAI.new(700 + t * 11)
		ai.level = level
		for k: int in 85:
			ai._idle = 60
			var hit: Dictionary = find(sim.step(strikes[t % strikes.size()] if k == 20 else 0, ai.think(sim.state, 1, DummyAI.MODE_SPAR)), "hit")
			if k > 20 and not hit.is_empty() and int(hit["attacker"]) == 1:
				back += 1
				break
	return back * 1000 / n


static func test_amateur_seldom_counters() -> String:
	var am: int = _countered_pm(DummyAI.LEVEL_AMATEUR, 400)
	var pro: int = _countered_pm(DummyAI.LEVEL_PROSPECT, 400)
	print("    strikes countered per 1000: Amateur %d, Prospect %d" % [am, pro])
	if am * 5 > pro * 2:
		return "the Amateur countered %d strikes in 1000, a Prospect %d" % [am, pro]
	return ""


## Someone new to the game against a CPU: walks in, misjudges the distance, a strike or a one-two every 0.7 to 1.3 s
## (one kick to three punches), no guard, and a moment to collect himself when he is hit.
## {"wins", "landed" (by the CPU), "thrown", "frames"} over `fights` fights.
static func _beginner_fights(level: int, fights: int, first_seed: int = 1) -> Dictionary:
	var jab: int = FightInput.LEAD
	var cross: int = FightInput.REAR
	var throws: Array = [[jab], [jab, cross], [FightInput.KICK_REAR], [cross], [jab, cross], [jab], [jab | FightInput.MOD_HOOK],
		[FightInput.KICK_REAR | FightInput.MOD_BODY]]
	var out: Dictionary = {"wins": 0, "landed": 0, "thrown": 0, "frames": 0}
	for sd: int in range(first_seed, first_seed + fights):
		var sim: FightSim = FightSim.new(sd * 31 + 5)
		var ai: DummyAI = DummyAI.new(sd * 17 + 9)
		ai.level = level
		var rng: int = SimRng.next(sd * 7919 + 1)
		var next: int = 40
		var second: int = -1 # when the other half of his one-two comes
		var stop_at: int = 1000
		var was_hit: int = 0
		while sim.state.winner == -1 and sim.state.frame < 25000:
			var k: int = sim.state.frame
			var f: FighterState = sim.fighter(0)
			var o: FighterState = sim.fighter(1)
			var d: int = CombatMath.isqrt(CombatMath.dist_sq(f.pos_x, f.pos_y, o.pos_x, o.pos_y))
			rng = SimRng.next(rng)
			if k % 80 == 0:
				stop_at = 820 + rng % 440
			if f.hitstun > was_hit:
				next = maxi(next, k + 24 + rng % 24)
				second = -1
			was_hit = f.hitstun
			var b: int = FightInput.MOVE_FWD if d > stop_at else 0
			if k == second:
				b |= cross
			elif k >= next and d < 1350:
				var what: Array = throws[(rng >> 5) % throws.size()]
				b |= int(what[0])
				next = k + 40 + rng % 40
				second = k + 14 if what.size() > 1 else -1
			for e: Dictionary in sim.step(b, ai.think(sim.state, 1, DummyAI.MODE_SPAR)):
				if e["type"] == "hit" and int(e["attacker"]) == 1:
					out["landed"] += 1
				elif e["type"] == "strike_start" and int(e["fighter"]) == 1:
					out["thrown"] += 1
			out["frames"] += 1
		out["wins"] += 1 if sim.state.winner == 0 else 0
	return out


## The lowest level is for people who are new: they beat it more often than not, and it still comes at them and lands.
static func test_a_beginner_beats_the_amateur() -> String:
	var r: Dictionary = _beginner_fights(DummyAI.LEVEL_AMATEUR, 72)
	var landed: int = int(r["landed"]) * 3600 / int(r["frames"])
	var thrown: int = int(r["thrown"]) * 3600 / int(r["frames"])
	print("    a beginner beat the Amateur %d times of 72; it threw %d a minute and landed %d" % [r["wins"], thrown, landed])
	if int(r["wins"]) < 37: # (61% over 384; 24 fights were too few: 11 to 19 from one set of seeds to the next)
		return "a beginner beat the Amateur only %d times of 72" % r["wins"]
	if thrown < 15 or landed < 12:
		return "the Amateur is a punch bag: %d strikes a minute, %d land" % [thrown, landed]
	return ""


## Hurt, it backs off: whoever is winning against it gets a rest, not more of it.
static func test_a_hurt_amateur_slows_down() -> String:
	var thrown: Array[int] = [0, 0]
	for hurt: int in 2:
		for sd: int in 24: # (8 were too few: 40 to 76% from one lot of 8 to the next, 53 to 56% over 80)
			var sim: FightSim = FightSim.new(sd * 13 + 3)
			var ai: DummyAI = DummyAI.new(sd * 7 + 21)
			ai.level = DummyAI.LEVEL_AMATEUR
			for k: int in 1800:
				for i: int in 2:
					sim.fighter(i).hp_head = Cfg.MAX_HP_HEAD if i == 0 or hurt == 0 else 330
					sim.fighter(i).hp_body = Cfg.MAX_HP_BODY
				var d: int = CombatMath.isqrt(CombatMath.dist_sq(sim.fighter(0).pos_x, sim.fighter(0).pos_y, sim.fighter(1).pos_x, sim.fighter(1).pos_y))
				var b: int = FightInput.MOVE_FWD if d > 950 else 0
				b |= FightInput.LEAD if k % 70 == 0 else (FightInput.REAR if k % 70 == 14 else 0)
				for e: Dictionary in sim.step(b, ai.think(sim.state, 1, DummyAI.MODE_SPAR)):
					thrown[hurt] += 1 if e["type"] == "strike_start" and int(e["fighter"]) == 1 else 0
				if sim.state.winner != -1:
					break
	print("    strikes the Amateur threw in 12 minutes: fresh %d, hurt %d" % thrown)
	# (58% here; 71% if it doesn't slow down when it is behind)
	return "" if thrown[1] * 20 < thrown[0] * 13 else "hurt it threw %d strikes, fresh %d" % [thrown[1], thrown[0]]


## Nobody has to go and find it: it walks up to a man who just stands there and hits him.
static func test_amateur_still_attacks() -> String:
	var quiet: int = 0
	for sd: int in 12:
		var sim: FightSim = FightSim.new(40 + sd)
		var ai: DummyAI = DummyAI.new(60 + sd)
		ai.level = DummyAI.LEVEL_AMATEUR
		var landed: int = 0
		for k: int in 1200:
			for e: Dictionary in sim.step(0, ai.think(sim.state, 1, DummyAI.MODE_SPAR)):
				landed += 1 if e["type"] == "hit" else 0
			if sim.state.winner != -1:
				break
		quiet += 1 if landed < 5 else 0
	return "" if quiet <= 1 else "in %d of 12 spars it landed fewer than 5 in 20 seconds on a man who stands there" % quiet


## [stopped, clean] on `zone` out of everything a scripted man lands on the CPU, throwing `presses` in turn.
static func _cpu_stops(level: int, presses: Array[int], zone: int, fights: int = 6) -> Array[int]:
	var out: Array[int] = [0, 0]
	for sd: int in fights:
		var sim: FightSim = FightSim.new(700 + sd)
		var ai: DummyAI = DummyAI.new(sd * 7 + 3)
		ai.level = level
		var next: int = 30
		for k: int in 3600:
			var a: Object = sim.fighter(0)
			var b: Object = sim.fighter(1)
			var d: int = CombatMath.isqrt(CombatMath.dist_sq(a.pos_x, a.pos_y, b.pos_x, b.pos_y))
			var p1: int = FightInput.MOVE_FWD if d > 880 else 0
			if k >= next and d < 1000:
				p1 |= presses[(k * 7 + sd) % presses.size()]
				next = k + 28 + (k * 13 + sd) % 40
			for e: Dictionary in sim.step(p1, ai.think(sim.state, 1, DummyAI.MODE_SPAR)):
				if int(e.get("attacker", -1)) != 0 or not e.has("move") or int(MoveDB.get_move(int(e["move"]))["zone"]) != zone:
					continue
				if e["type"] in ["blocked", "caught", "checked"]:
					out[0] += 1
				elif e["type"] == "hit":
					out[1] += 1
			if sim.state.winner != -1:
				break
	return out


static func test_cpu_guards_its_body() -> String:
	# Someone who keeps going to the body finds a low guard there, more often the better the CPU (owner, 22 Dec 2026).
	var body: Array[int] = [FightInput.LEAD | FightInput.MOD_BODY, FightInput.REAR | FightInput.MOD_BODY, FightInput.KICK_REAR | FightInput.MOD_BODY]
	var share: Array[int] = []
	for lv: int in [DummyAI.LEVEL_AMATEUR, DummyAI.LEVEL_CONTENDER, DummyAI.LEVEL_CHAMPION]:
		var n: Array[int] = _cpu_stops(lv, body, MoveDB.ZONE_BODY, 40) # (16 fights swing by 5% either way)
		share.append(100 * n[0] / maxi(1, n[0] + n[1]))
	print("    body shots stopped: Amateur %d%%, Contender %d%%, Champion %d%%" % share)
	if share[0] >= share[1] or share[1] < 40 or share[2] < 46: # (Champion 51-53% over 96 fights)
		return "body shots stopped: Amateur %d%%, Contender %d%%, Champion %d%%" % share
	# And it doesn't leave its head open for it when he mixes them up.
	var mixed: Array[int] = [FightInput.LEAD, FightInput.LEAD | FightInput.MOD_BODY, FightInput.REAR, FightInput.REAR | FightInput.MOD_BODY]
	var head: Array[int] = _cpu_stops(DummyAI.LEVEL_CONTENDER, mixed, MoveDB.ZONE_HEAD)
	if head[0] * 100 < (head[0] + head[1]) * 15:
		return "only %d of %d head shots stopped from a man who mixes them" % [head[0], head[0] + head[1]]
	return ""

static func test_cpu_uses_the_new_options() -> String:
	var used: Dictionary = {"pushed": 0, "high": 0, "guard": 0, "caught": 0}
	# (Planted strikes don't carry them into each other any more: a push-off comes about once in eight fights.)
	var fights: int = 0
	for sd: int in 40:
		if sd >= 12 and used["pushed"] > 0 and used["high"] > 0:
			break
		fights += 1
		var sim: FightSim = FightSim.new(500 + sd)
		var ai: Array = [DummyAI.new(40 + sd), DummyAI.new(90 + sd)]
		for a: Object in ai:
			a.level = DummyAI.LEVEL_RANKED
		for k: int in 5400:
			var e: Array[Dictionary] = sim.step(ai[0].think(sim.state, 0, DummyAI.MODE_SPAR), ai[1].think(sim.state, 1, DummyAI.MODE_SPAR))
			for x: Dictionary in e:
				if x["type"] == "pushed":
					used["pushed"] += 1
				elif x["type"] == "caught":
					used["caught"] += 1
				elif x["type"] == "strike_start" and MoveDB.is_high_teep(int(x["move"])):
					used["high"] += 1
			for i: int in 2:
				if sim.fighter(i).caught_leg > 0 and sim.fighter(i).blocking != 0:
					used["guard"] += 1
			if sim.state.winner != -1:
				break
	if used["pushed"] == 0 or used["high"] == 0:
		return "never used: %s" % used
	if used["pushed"] > 15 * fights:
		return "pushes all the time: %s" % used
	print("    CPU use over %d fights: " % fights, used)
	return ""


# --------------------------------------------------------------------------- where the arms really are (sim/GuardCover.gd)

const LOW_GUARD: int = FightInput.BLOCK | FightInput.MOD_BODY


## One round kick at the ribs of a man whose guard goes up `early` frames before it lands (999 = has been up).
static func _kick_ribs(kick: int, guard: int, early: int, head: int = 0, off: int = 0, stamina: int = -1, sd: int = 777) -> Dictionary:
	var sim: FightSim = FightSim.new(sd)
	sim.fighter(0).pos_y = 550
	sim.fighter(1).pos_y = -550
	var wind: int = int(MoveDB.get_move(FightInput.strike_from(kick, kick))["windup"])
	for k: int in 80:
		if off > 0 and k == 30 + wind:
			sim.fighter(1).arm_off = [off, off]
		if stamina >= 0:
			sim.fighter(1).stamina = stamina
		var g: int = (guard if k > 30 + wind - early else 0) | FightInput.head_bits(head, 0)
		for e: Dictionary in sim.step(kick if k == 30 else 0, g):
			if e["type"] in ["hit", "blocked", "caught"]:
				return e
	return {}


static func test_body_kick_needs_the_forearm_there() -> String:
	for kick: int in [FightInput.KICK_REAR | FightInput.MOD_BODY, FightInput.KICK_LEAD | FightInput.MOD_BODY]:
		var id: int = FightInput.strike_from(kick, kick)
		if String(_kick_ribs(kick, LOW_GUARD, 999).get("type", "")) != "blocked":
			return "%d: a low guard that is there should block it" % id
		if String(_kick_ribs(kick, LOW_GUARD, 12).get("type", "")) != "blocked":
			return "%d: a low guard up in good time should block it" % id
		var late: Dictionary = _kick_ribs(kick, LOW_GUARD, 1)
		if String(late.get("type", "")) != "hit" or int(late["zone"]) != MoveDB.ZONE_BODY or int(late["way"]) != GuardCover.UNDER:
			return "%d: a guard still on its way down should let it in underneath: %s" % [id, late]
		if String(late["counter_kind"]) != "around_guard":
			return "%d: it is no counter, just a guard that wasn't there: %s" % [id, late]
		var high: Dictionary = _kick_ribs(kick, FightInput.BLOCK, 999)
		if String(high.get("type", "")) != "hit" or int(high["way"]) != GuardCover.UNDER:
			return "%d: it should go in under a high guard: %s" % [id, high]
	return ""


static func test_body_kick_partial_and_around() -> String:
	var kick: int = FightInput.KICK_REAR | FightInput.MOD_BODY
	var clean: int = int(_kick_ribs(kick, 0, 0)["damage"])
	var chip: int = int(_kick_ribs(kick, LOW_GUARD, 999)["damage"])
	# Leaning off the side it lands on (his left: he leans right) opens the ribs a bit; the other way doesn't.
	var open: Dictionary = _kick_ribs(kick, LOW_GUARD, 999, 100)
	if int(open.get("way", -1)) != GuardCover.PARTIAL:
		return "leaning away from the kick should leave the arm only half in its way: %s" % open
	if int(open["damage"]) <= chip * 2 or int(open["damage"]) >= clean * 4 / 5:
		return "half in the way: between a block (%d) and a clean one (%d), got %d" % [chip, clean, open["damage"]]
	if String(_kick_ribs(kick, LOW_GUARD, 999, -100).get("type", "")) != "blocked":
		return "leaning toward it keeps the elbow on the ribs: a block"
	# The same lean against the other leg is the other way round.
	var lead: int = FightInput.KICK_LEAD | FightInput.MOD_BODY
	if String(_kick_ribs(lead, LOW_GUARD, 999, 100).get("type", "")) != "blocked" or int(_kick_ribs(lead, LOW_GUARD, 999, -100).get("way", -1)) != GuardCover.PARTIAL:
		return "the lead kick lands on the other side"
	# An arm knocked right off its spot: round behind it.
	var round_it: Dictionary = _kick_ribs(kick, LOW_GUARD, 999, 0, 800)
	if int(round_it.get("way", -1)) != GuardCover.AROUND or int(round_it["damage"]) != clean:
		return "an arm knocked aside should let it round: %s" % round_it
	# Tired arms alone still block; tired and slow to come down they don't.
	if String(_kick_ribs(kick, LOW_GUARD, 999, 0, 0, 0).get("type", "")) != "blocked":
		return "tired, but the guard was there"
	if String(_kick_ribs(kick, LOW_GUARD, 8, 0, 0, 0).get("type", "")) != "hit" or String(_kick_ribs(kick, LOW_GUARD, 8).get("type", "")) != "blocked":
		return "tired arms should take longer to come down"
	# Nothing rolled.
	for sd: int in range(1, 12):
		for early: int in [1, 2, 4, 9]:
			var a: Dictionary = _kick_ribs(kick, LOW_GUARD, early)
			var b: Dictionary = _kick_ribs(kick, LOW_GUARD, early, 0, 0, -1, sd * 131)
			if a["type"] != b["type"] or a.get("way", 0) != b.get("way", 0) or a.get("damage", 0) != b.get("damage", 0):
				return "seed %d changes what a kick %d frames later does" % [sd, early]
	return ""


static func test_blocked_shot_knocks_the_arm_aside() -> String:
	# A body cross on the guard and the rear kick straight after it lands on the same arm.
	var sim: FightSim = make_sim(900)
	run(sim, 20, {}, {}, 0, LOW_GUARD)
	var ev: Array[Dictionary] = run(sim, 30, {1: FightInput.REAR | FightInput.MOD_BODY}, {}, 0, LOW_GUARD)
	if find(ev, "blocked").is_empty():
		return "setup: the body cross should be blocked"
	var d: FighterState = sim.fighter(1)
	if d.arm_off[GuardCover.LEAD] <= 0 or d.arm_off[GuardCover.REAR] != 0:
		return "it should move the arm it landed on: %s" % [d.arm_off]
	run(sim, 120, {}, {}, 0, LOW_GUARD)
	if d.arm_off[GuardCover.LEAD] != 0:
		return "the arm should come back"
	return ""


static func test_other_strikes_still_go_by_height() -> String:
	# Punches, teeps and leg kicks into a low guard that has only just gone up: as before.
	for s: int in [FightInput.LEAD | FightInput.MOD_BODY, FightInput.REAR | FightInput.MOD_BODY]:
		var sim: FightSim = make_sim(900)
		var wind: int = int(MoveDB.get_move(FightInput.strike_from(s, s))["windup"])
		var ev: Array[Dictionary] = []
		for k: int in 40:
			ev.append_array(sim.step(s if k == 5 else 0, LOW_GUARD if k >= 5 + wind else 0))
		if find(ev, "blocked").is_empty():
			return "%d should still be blocked" % s
	return ""


# --------------------------------------------------------------------------- bloody nose and mouth (sim/FaceBlood.gd)

static func test_face_bleeds_from_what_landed() -> String:
	var f: FighterState = FighterState.new()
	for k: int in 40:
		FaceBlood.on_head_hit(f, 0, MoveDB.JAB, int(MoveDB.get_move(MoveDB.JAB)["damage"]))
	if f.face_bleed != [0, 0] or f.face_wear != [0, 0]:
		return "plain jabs should never draw blood: %s" % [f.face_bleed]
	var cross: int = 0
	while f.face_bleed[FaceBlood.NOSE] == 0 and cross < 20:
		cross += 1
		FaceBlood.on_head_hit(f, 0, MoveDB.CROSS, 95)
	if cross < 2 or cross > 5 or f.face_bleed[FaceBlood.MOUTH] != 0:
		return "a few crosses should bloody the nose first (%d, %s)" % [cross, f.face_bleed]
	var was: int = f.face_bleed[FaceBlood.NOSE]
	FaceBlood.on_head_hit(f, 0, MoveDB.CROSS, 95)
	if f.face_bleed[FaceBlood.NOSE] <= was:
		return "and the next one should make it worse"
	var g: FighterState = FighterState.new()
	for k: int in 5:
		FaceBlood.on_head_hit(g, 0, MoveDB.LEAD_HOOK, 110)
	if g.face_bleed[FaceBlood.MOUTH] == 0 or g.face_bleed[FaceBlood.NOSE] != 0:
		return "hooks land on the mouth, not the nose: %s" % [g.face_bleed]
	var h: FighterState = FighterState.new()
	if FaceBlood.on_head_hit(h, 1, MoveDB.REAR_KNEE, 200).is_empty() or h.face_bleed[FaceBlood.NOSE] == 0:
		return "one hard knee is enough"
	return ""


static func test_face_blood_in_a_fight_and_in_the_corner() -> String:
	var sim: FightSim = make_sim(850)
	var f: FighterState = sim.fighter(1)
	f.face_wear = [240, 700]
	f.face_bleed = [300, 900]
	run(sim, 200, {}, {})
	if f.face_bleed != [300, 900]:
		return "it should keep bleeding through the round"
	var hp: int = f.hp_head
	_run_break(sim)
	if f.face_bleed[0] != 0 or f.face_bleed[1] <= 0 or f.face_bleed[1] >= 900:
		return "the corner stops a small one and slows a bad one: %s" % [f.face_bleed]
	if f.hp_head < hp:
		return "it is for the eyes only"
	# Body shots and blocked punches: nothing.
	var s2: FightSim = make_sim(850)
	run(s2, 60, {1: FightInput.REAR | FightInput.MOD_BODY}, {})
	run(s2, 60, {1: FightInput.REAR}, {}, 0, FightInput.BLOCK)
	if s2.fighter(1).face_wear != [0, 0]:
		return "only clean head shots count: %s" % [s2.fighter(1).face_wear]
	return ""


# --------------------------------------------------------------------------- walking to the corner and back

static func test_walks_between_rounds_without_a_jump() -> String:
	for at: Array in [[0, 425, 0, -425], [0, -425, 0, 425], [300, -900, -200, 900], [600, -1500, -500, 1500], [0, -2900, 0, 2900], [2500, 300, 2400, -500], [-3000, -900, 1000, 2600]]:
		var sim: FightSim = make_sim(850)
		for i: int in 2:
			sim.fighter(i).pos_x = at[i * 2]
			sim.fighter(i).pos_y = at[i * 2 + 1]
		sim.state.round_frames_left = 1
		sim.step(0, 0)
		var prev: Array[int] = [0, 0, 0, 0]
		var last: Array[int] = [0, 0]
		var went: Array[int] = [0, 0, 0, 0]
		var rested: int = 0
		var frames: int = 0
		var near: int = 99999
		for i: int in 2:
			prev[i * 2] = sim.fighter(i).pos_x
			prev[i * 2 + 1] = sim.fighter(i).pos_y
		while sim.state.break_frames_left > 0 and frames < 900:
			sim.step(0, 0)
			frames += 1
			near = mini(near, dist(sim))
			var still: bool = true
			for i: int in 2:
				var f: FighterState = sim.fighter(i)
				var step_mm: int = CombatMath.isqrt((f.pos_x - prev[i * 2]) * (f.pos_x - prev[i * 2]) + (f.pos_y - prev[i * 2 + 1]) * (f.pos_y - prev[i * 2 + 1]))
				if step_mm > 36:
					return "%s: fighter %d moved %d mm in one frame (frame %d)" % [at, i, step_mm, frames]
				if step_mm > maxi(Cfg.CORNER_ARRIVE_MM, last[i] + 4):
					return "%s: fighter %d set off with a jerk (%d -> %d mm)" % [at, i, last[i], step_mm]
				# (Round the other man and straight on again: no kink in his way.)
				var kink_x: int = f.pos_x - prev[i * 2] - went[i * 2]
				var kink_y: int = f.pos_y - prev[i * 2 + 1] - went[i * 2 + 1]
				if last[i] > Cfg.CORNER_ARRIVE_MM and step_mm > Cfg.CORNER_ARRIVE_MM and CombatMath.isqrt(kink_x * kink_x + kink_y * kink_y) > 6:
					return "%s: fighter %d changed his way by %d, %d mm from one frame to the next (frame %d)" % [at, i, kink_x, kink_y, frames]
				went[i * 2] += kink_x
				went[i * 2 + 1] += kink_y
				if step_mm > 0:
					still = false
				last[i] = step_mm
				prev[i * 2] = f.pos_x
				prev[i * 2 + 1] = f.pos_y
			if still:
				rested += 1
		if rested < 120:
			return "%s: only %d frames of rest in the corner" % [at, rested]
		if near < Cfg.MIN_SEPARATION_MM * 3 / 4:
			return "%s: they walked through each other (%d mm)" % [at, near]
		if sim.state.round != 2 or frames > Cfg.ROUND_BREAK_FRAMES + Cfg.REST_WALK_MAX_FRAMES:
			return "%s: the break took %d frames" % [at, frames]
	return ""


static func test_new_fight_state_is_copied_and_hashed() -> String:
	var st: FightState = FightState.new()
	st.setup(9)
	var base: int = st.checksum()
	var f: FighterState = st.fighters[1]
	for field: String in ["arms_low", "move_way", "walk_t", "walk_x", "walk_y", "walk_vx", "walk_vy", "fall_t", "fall_total", "react_t"]:
		f.set(field, 3)
		if st.checksum() == base or (st.duplicate_state() as FightState).checksum() != st.checksum():
			return "%s is not part of the fight" % field
		f.set(field, 0)
	for field: String in ["arm_off", "face_wear", "face_bleed", "kd_chip"]:
		(f.get(field) as Array)[1] = 5
		var c: FightState = st.duplicate_state()
		if st.checksum() == base or c.checksum() != st.checksum():
			return "%s is not part of the fight" % field
		(c.fighters[1].get(field) as Array)[1] = 9
		if int((f.get(field) as Array)[1]) != 5:
			return "%s is shared between two copies" % field
		(f.get(field) as Array)[1] = 0
	st.break_walk = 4
	if st.checksum() == base or (st.duplicate_state() as FightState).checksum() != st.checksum():
		return "break_walk is not part of the fight"
	return ""

# --------------------------------------------------------------------------- what a guard takes, what a check costs

## P1 throws these strikes in turn at P2, who holds `guard` all along (put back on their spots each time). Returns how
## many he blocked before it broke (99 = it never did). `prep` gets the sim first.
static func _blocks_to_break(strikes: Array, guard: int, dist: int, prep: Callable = Callable()) -> int:
	var sim: FightSim = make_sim(dist)
	if prep.is_valid():
		prep.call(sim)
	run(sim, 30, {}, {}, 0, guard)
	var blocked: int = 0
	for k: int in 25:
		sim.fighter(0).pos_x = 0; sim.fighter(0).pos_y = dist / 2
		sim.fighter(1).pos_x = 0; sim.fighter(1).pos_y = -(dist - dist / 2)
		var ev: Array[Dictionary] = sim.step(int(strikes[k % strikes.size()]), guard)
		for i: int in 80:
			ev.append_array(sim.step(0, guard))
			if sim.fighter(0).move_id == MoveDB.NONE and sim.fighter(0).hitstun == 0:
				break
		blocked += count(ev, "blocked")
		if not find(ev, "guard_break").is_empty():
			return blocked
	return 99


static func test_about_four_solid_punches_break_a_guard() -> String:
	var hi: int = FightInput.BLOCK
	var lo: int = FightInput.BLOCK | FightInput.MOD_BODY
	for c: Array in [
			["crosses", [FightInput.REAR], hi, 850, 4, 5],
			["hooks", [FightInput.LEAD | FightInput.MOD_HOOK, FightInput.REAR | FightInput.MOD_HOOK], hi, 800, 3, 5],
			["uppercuts", [FightInput.LEAD | FightInput.MOD_CLOSE, FightInput.REAR | FightInput.MOD_CLOSE], hi, 800, 3, 5],
			["body crosses", [FightInput.REAR | FightInput.MOD_BODY], lo, 850, 4, 5],
			["jabs", [FightInput.LEAD], hi, 850, 7, 11],
			["head kicks", [FightInput.KICK_REAR | FightInput.MOD_HOOK], hi, 1100, 2, 3],
			["body kicks", [FightInput.KICK_REAR | FightInput.MOD_BODY], lo, 1100, 2, 3],
			["teeps", [FightInput.TEEP_CHORD], lo, 1100, 4, 6]]:
		var n: int = _blocks_to_break(c[1], c[2], c[3])
		if n < int(c[4]) or n > int(c[5]):
			return "%s should break a held guard in %d to %d, took %d" % [c[0], c[4], c[5], n]
	return ""


static func test_tired_arms_and_weak_punches_change_the_guard() -> String:
	var cross: Array = [FightInput.REAR]
	var fresh: int = _blocks_to_break(cross, FightInput.BLOCK, 850)
	var tired: int = _blocks_to_break(cross, FightInput.BLOCK, 850, func(sim: FightSim) -> void:
		sim.fighter(1).stamina = 0
		sim.fighter(1).stamina_delay = 9999)
	var weak: int = _blocks_to_break(cross, FightInput.BLOCK, 850, func(sim: FightSim) -> void:
		sim.fighter(0).guard = 100
		sim.fighter(0).guard_delay = 9999)
	if tired >= fresh:
		return "a tired man's guard should break sooner (%d, fresh %d)" % [tired, fresh]
	if weak <= fresh:
		return "worn arms should need more punches to break a guard (%d, fresh %d)" % [weak, fresh]
	return ""


static func test_guard_break_is_an_opening_not_a_knockdown() -> String:
	var sim: FightSim = make_sim(850)
	run(sim, 20, {}, {}, 0, FightInput.BLOCK)
	sim.fighter(1).guard = 60
	var legs: int = sim.fighter(1).hp_legs
	var ev: Array[Dictionary] = run(sim, 52, {1: FightInput.REAR}, {}, 0, FightInput.BLOCK)
	var b: Dictionary = find(ev, "guard_break")
	if b.is_empty() or int(b["attacker"]) != 0 or int(b["move"]) != MoveDB.CROSS:
		return "a cross on a nearly gone guard should break it: %s" % str(b)
	var f: FighterState = sim.fighter(1)
	if not find(ev, "knockdown").is_empty() or f.stun > 0 or f.hp_legs != legs or f.hp_head < Cfg.MAX_HP_HEAD - 30:
		return "it costs him his guard, not his health or his feet"
	if f.blockstun > 0 or f.hitstun > 0:
		return "two thirds of a second later he should be able to act again"
	# He can't guard now: the follow-up lands clean.
	ev = run(sim, 30, {1: FightInput.LEAD}, {}, 0, FightInput.BLOCK)
	if find(ev, "hit").is_empty():
		return "the follow-up should get through"
	# Left alone it is back within two seconds, but only partly, and climbs from there.
	run(sim, Cfg.GUARD_BREAK_MAX_FRAMES, {}, {})
	if f.guard_broken != 0 or f.guard < Cfg.GUARD_AFTER_BREAK or f.guard > Cfg.MAX_GUARD * 3 / 4:
		return "it should be partly back by now (%d, broken %d)" % [f.guard, f.guard_broken]
	var had: int = f.guard
	run(sim, 60, {}, {})
	if f.guard <= had and had < Cfg.MAX_GUARD:
		return "and go on climbing"
	return ""


## P1 kicks low, P2 taps the low guard `before` frames before it lands. [the checked event, sim]
static func _check(kick: int, before: int, prep: Callable = Callable()) -> Array:
	var sim: FightSim = make_sim(1100)
	if prep.is_valid():
		prep.call(sim)
	var id: int = MoveDB.REAR_LEG_KICK if kick == FightInput.KICK_REAR else MoveDB.LEAD_LEG_KICK
	var from: int = int(MoveDB.get_move(id)["windup"]) - before
	var ev: Array[Dictionary] = []
	for k: int in range(1, 40):
		ev.append_array(sim.step(kick if k == 1 else 0, FightInput.BLOCK | FightInput.MOD_BODY if k >= from else 0))
	return [find(ev, "checked"), sim]


static func test_checks_hurt_by_kick_timing_and_leg() -> String:
	var good: Array = _check(FightInput.KICK_REAR, 5)
	var late: Array = _check(FightInput.KICK_REAR, -1)
	var light: Array = _check(FightInput.KICK_LEAD, 5)
	var bad_leg: Array = _check(FightInput.KICK_REAR, 5, func(sim: FightSim) -> void: sim.fighter(1).hp_legs = 300)
	var tired: Array = _check(FightInput.KICK_REAR, 5, func(sim: FightSim) -> void: sim.fighter(0).stamina = 1500)
	for c: Array in [good, late, light, bad_leg, tired]:
		if (c[0] as Dictionary).is_empty():
			return "setup: every one of these should be a check"
	var d: int = good[0]["damage"]
	for c: Array in [["a late one", late], ["a lead leg kick", light], ["one with a bad leg", bad_leg], ["a tired kick", tired]]:
		if int(c[1][0]["damage"]) >= d:
			return "%s should hurt the kicker less than a square check (%d vs %d)" % [c[0], int(c[1][0]["damage"]), d]
	var sim2: FightSim = good[1]
	if Cfg.MAX_HP_LEGS - sim2.fighter(0).hp_legs < d * 9 / 10:
		return "the kicker's own leg should pay for it"
	if Cfg.MAX_HP_LEGS - sim2.fighter(1).hp_legs > 15:
		return "the man who checked it shouldn't (%d)" % (Cfg.MAX_HP_LEGS - sim2.fighter(1).hp_legs)
	if int(good[0]["bad"]) <= int(late[0]["bad"]):
		return "a square check should be a worse one than a late one"
	return ""


static func test_repeated_checks_add_up() -> String:
	var sim: FightSim = make_sim(1100)
	var windup: int = int(MoveDB.get_move(MoveDB.REAR_LEG_KICK)["windup"])
	var took: Array[int] = []
	var worst: int = 0
	for n: int in 4:
		sim.fighter(0).pos_x = 0; sim.fighter(0).pos_y = 550
		sim.fighter(1).pos_x = 0; sim.fighter(1).pos_y = -550
		var ev: Array[Dictionary] = []
		for k: int in range(1, 100):
			ev.append_array(sim.step(FightInput.KICK_REAR if k == 1 else 0,
				FightInput.BLOCK | FightInput.MOD_BODY if k >= windup - 5 and k < windup + 6 else 0))
		var c: Dictionary = find(ev, "checked")
		if c.is_empty():
			return "setup: check %d" % (n + 1)
		took.append(int(c["damage"]))
		worst = maxi(worst, int(c["bad"]))
	if took[3] <= took[0]:
		return "a shin that has been checked should hurt more each time: %s" % str(took)
	if sim.fighter(0).hp_legs > Cfg.MAX_HP_LEGS * 7 / 10 or sim.fighter(0).hp_legs < Cfg.MAX_HP_LEGS * 3 / 10:
		return "four checks should have cost him a good part of his legs, not all (%d left)" % sim.fighter(0).hp_legs
	return ""


static func test_a_jab_does_not_stagger_a_walking_man() -> String:
	# It used to, one time in four: walking onto it was enough. A cross still does.
	var jab: FightSim = make_sim(1150)
	var ev: Array[Dictionary] = run(jab, 40, {8: FightInput.LEAD}, {}, 0, FightInput.MOVE_FWD)
	if find(ev, "hit").is_empty():
		return "setup: the jab should land"
	if not find(ev, "stagger").is_empty():
		return "a jab he walks onto should snap his head, not stagger him"
	if int(find(ev, "hit").get("eff", -1)) <= 0:
		return "the hit should say how hard it was for him"
	var cross: FightSim = make_sim(1150)
	ev = run(cross, 45, {1: FightInput.REAR}, {}, 0, FightInput.MOVE_FWD) # (earlier: it is slower, and too close smothers it)
	if find(ev, "stagger").is_empty():
		return "a cross he walks onto should"
	return ""


static func test_guard_and_checks_replay_the_same() -> String:
	# A copy taken in the middle of a break / after a check goes on exactly like the original.
	var a: FightSim = make_sim(850)
	run(a, 20, {}, {}, 0, FightInput.BLOCK)
	a.fighter(1).guard = 60
	run(a, 30, {1: FightInput.REAR}, {}, 0, FightInput.BLOCK)
	if a.fighter(1).guard_broken == 0:
		return "setup: broken guard"
	var b: FightSim = FightSim.new(1)
	b.state.copy_from(a.state)
	for k: int in 240:
		var p1: int = FightInput.KICK_REAR if k % 60 == 5 else FightInput.REAR if k % 60 == 40 else 0
		var p2: int = FightInput.BLOCK | FightInput.MOD_BODY if k % 60 >= 16 and k % 60 < 30 else FightInput.BLOCK if k % 60 >= 30 else 0
		a.step(p1, p2)
		b.step(p1, p2)
		if a.state.checksum() != b.state.checksum():
			return "the copy went its own way on frame %d" % k
	return ""


# --------------------------------------------------------------------------- off balance (sim/Balance.gd)

## One strike on a man in the state `set_`, followed until he has his feet back (or 200 frames). `swap`: P2 throws it at P1.
static func _unbalance(strike: int, set_: Dictionary, distance: int = 750, swap: bool = false, x: int = 0) -> Dictionary:
	var sim: FightSim = make_sim(distance)
	var hitter: int = 1 if swap else 0
	for i: int in 2:
		sim.fighter(i).pos_x = x
	var d: FighterState = sim.fighter(1 - hitter)
	for key: String in set_:
		d.set(key, set_[key])
	var ev: Array[Dictionary] = []
	for k: int in 200:
		var b: int = strike if k == 1 else 0
		ev.append_array(sim.step(0 if swap else b, b if swap else 0))
	return {"off": find(ev, "off_balance"), "back": find(ev, "balance_back"), "down": find(ev, "knockdown"), "hit": find(ev, "hit"),
		"x": d.pos_x - x, "sum": d.off_bal, "ev": ev, "d": d}


const WORN: Dictionary = {"stun": 600}
const R_HOOK: int = FightInput.REAR | FightInput.MOD_HOOK


static func test_off_balance_goes_the_way_of_the_shot() -> String:
	# P2 looks toward +y: a left hook swings across and drives him to +x, a right one to -x.
	var left: Dictionary = _unbalance(HOOK, WORN)
	var right: Dictionary = _unbalance(R_HOOK, WORN)
	var upper: Dictionary = _unbalance(FightInput.REAR | FightInput.MOD_CLOSE, WORN)
	var shove: Dictionary = _unbalance(FightInput.PUSH_OFF_CHORD, {})
	for r: Dictionary in [left, right, upper, shove]:
		if (r["off"] as Dictionary).is_empty():
			return "a hard shot on a rattled man, or a push-off, should put him off balance (%s)" % str(r["hit"])
		if int(r["off"]["way_y"]) >= 0:
			return "all of them drive him back, away from the other man"
	if int(left["off"]["way_x"]) < 500 or int(right["off"]["way_x"]) > -500:
		return "hooks should drive him across, each its own way (%d, %d)" % [int(left["off"]["way_x"]), int(right["off"]["way_x"])]
	if int(left["x"]) < 20 or int(right["x"]) > -20:
		return "...and he should go that way (%d, %d mm)" % [int(left["x"]), int(right["x"])]
	if absi(int(upper["off"]["way_x"])) > 400 or int(shove["off"]["way_x"]) != 0:
		return "an uppercut goes mostly back, a push-off straight back"
	return ""


static func test_off_balance_is_only_for_hard_shots() -> String:
	for strike: int in [FightInput.LEAD, FightInput.REAR, HOOK, R_HOOK, FightInput.TEEP_CHORD]:
		var r: Dictionary = _unbalance(strike, {}, 850)
		if (r["hit"] as Dictionary).is_empty():
			return "setup: it should land"
		if not (r["off"] as Dictionary).is_empty():
			return "one punch or a standing teep on a fresh, set man should not put him off balance (%s)" % str(r["off"])
	return ""


static func test_off_balance_recovers() -> String:
	var r: Dictionary = _unbalance(R_HOOK, WORN)
	if (r["back"] as Dictionary).is_empty() or not (r["down"] as Dictionary).is_empty():
		return "left alone he should get his balance back, on his feet"
	var d: FighterState = r["d"]
	if d.off_bal != 0 or d.off_sev != 0 or Reaction.of(d) == Reaction.State.OFF_BALANCE:
		return "and be done with it"
	# Until then he can guard but not throw; after it he can.
	var sim: FightSim = make_sim(2500)
	var f: FighterState = sim.fighter(0)
	if not Balance.enter(f, 1000, [0, 1000]):
		return "setup: off balance"
	sim.step(FightInput.BLOCK, 0)
	if f.blocking == 0:
		return "he should be able to guard while he is off balance"
	sim.step(0, 0)
	sim.step(FightInput.KICK_REAR, 0)
	if f.move_id != MoveDB.NONE:
		return "he should not be able to kick with no feet under him"
	run(sim, f.off_bal + 2, {}, {})
	if f.off_bal > 0:
		return "setup: it should be over"
	f.buffer_frames = 0
	f.buffered_move = MoveDB.NONE
	sim.step(0, 0)
	sim.step(FightInput.KICK_REAR, 0)
	sim.step(0, 0)
	if f.move_id == MoveDB.NONE:
		return "with his balance back he should kick again"
	return ""


static func test_a_clean_hit_drops_a_man_off_balance() -> String:
	var set_: Dictionary = {"stun": 750}
	var steady: Dictionary = _unbalance(R_HOOK, set_)
	if not (steady["down"] as Dictionary).is_empty():
		return "setup: with his feet under him he should stay up"
	set_["off_bal"] = 80; set_["off_total"] = 80; set_["off_sev"] = 900 # (held in place, so the hook still reaches)
	if (_unbalance(R_HOOK, set_)["down"] as Dictionary).is_empty():
		return "the same hook while he is off balance should put him down"
	return ""


static func test_he_struggles_where_he_used_to_drop() -> String:
	# Just over BALANCE_FALL: a man with something left fights to stay up, one with bad legs and no wind goes down.
	var fresh: Dictionary = _unbalance(R_HOOK, {"stun": 1000, "hp_legs": 900})
	var eff: int = int(fresh["hit"].get("eff", 0))
	if eff < Cfg.BALANCE_FALL or eff > Cfg.BALANCE_FALL + Cfg.OFF_SAVE_BAND:
		return "setup: that hook should be just over the line (%d)" % eff
	if not (fresh["down"] as Dictionary).is_empty() or (fresh["off"] as Dictionary).is_empty() or not bool(fresh["off"]["struggle"]):
		return "a man with his legs and his wind should fight to stay up"
	var spent: Dictionary = _unbalance(R_HOOK, {"stun": 1000, "stamina": 500, "hp_legs": 700, "hp_head": 500})
	if (spent["down"] as Dictionary).is_empty():
		return "a spent one should go down"
	# And past the band everybody goes, there and then.
	var sim: FightSim = make_sim(850)
	var ev: Array[Dictionary] = []
	var dmg: int = (Cfg.BALANCE_FALL + Cfg.OFF_SAVE_BAND + 20) * Cfg.BALANCE_POWER_DAMAGE / 1000
	if not sim._balance_check(0, 1, dmg, ev) or not find(ev, "off_balance").is_empty():
		return "a severe shot should drop a fresh man at once"
	return ""


static func test_tired_and_hurt_struggle_longer() -> String:
	var fresh: Dictionary = _unbalance(FightInput.PUSH_OFF_CHORD, {})
	var tired: Dictionary = _unbalance(FightInput.PUSH_OFF_CHORD, {"stamina": 500})
	var legs: Dictionary = _unbalance(FightInput.PUSH_OFF_CHORD, {"hp_legs": 400})
	for r: Dictionary in [tired, legs]:
		if int(r["off"].get("frames", 0)) <= int(fresh["off"].get("frames", 0)) or int(r["off"]["sev"]) <= int(fresh["off"]["sev"]):
			return "the same shove should cost a tired or hurt man more (%s, fresh %s)" % [str(r["off"]), str(fresh["off"])]
	var guard: FighterState = FighterState.new()
	var walking: FighterState = FighterState.new()
	guard.blocking = 1
	Balance.enter(guard, 900, [0, 1000])
	Balance.enter(walking, 900, [0, 1000], 20)
	if guard.off_sev >= walking.off_sev:
		return "behind his guard he should be steadier than going the way he is hit"
	return ""


static func test_off_the_fence_off_balance() -> String:
	var met: bool = false
	for back: int in [2500, 2700, 2900]: # (a momentum teep with the wall behind him, whatever shape the cage has)
		var sim: FightSim = make_sim(1450)
		for i: int in 2:
			sim.fighter(i).pos_y -= back
		run(sim, 14, {}, {}, FightInput.MOVE_FWD)
		for e: Dictionary in run(sim, 60, {1: FightInput.TEEP_CHORD}, {}):
			met = met or e["type"] == "cage"
			if e["type"] == "off_balance" and e["from"] == "fence":
				return "" if int(e["way_y"]) > 500 else "he should come off it inwards"
	return "kicked into the fence, he should come off it off balance" if met else "setup: he should hit the fence"

static func test_off_balance_is_the_same_for_both() -> String:
	for strike: int in [HOOK, R_HOOK, FightInput.PUSH_OFF_CHORD, FightInput.KICK_REAR | FightInput.MOD_HOOK]:
		var one: Dictionary = _unbalance(strike, WORN)
		var two: Dictionary = _unbalance(strike, WORN, 750, true)
		if (one["off"] as Dictionary).is_empty() != (two["off"] as Dictionary).is_empty() or int(one["x"]) != -int(two["x"]):
			return "player 1 and 2 should lose their balance alike"
		if not (one["off"] as Dictionary).is_empty() and (int(one["off"]["sev"]) != int(two["off"]["sev"]) or int(one["off"]["frames"]) != int(two["off"]["frames"])):
			return "player 1 and 2 should lose their balance alike (%s, %s)" % [str(one["off"]), str(two["off"])]
	return ""


static func test_off_balance_is_copied_and_hashed() -> String:
	var a: FightSim = make_sim(750)
	a.fighter(1).stun = 400
	run(a, 25, {1: R_HOOK}, {})
	if a.fighter(1).off_bal == 0:
		return "setup: off balance"
	for key: String in ["off_bal", "off_total", "off_sev", "off_x", "off_y"]:
		var c: FightState = a.state.duplicate_state()
		c.fighters[1].set(key, int(c.fighters[1].get(key)) + 1)
		if c.checksum() == a.state.checksum():
			return "the checksum should see %s" % key
	var b: FightSim = FightSim.new(1)
	b.state.copy_from(a.state)
	for k: int in 150:
		var p1: int = R_HOOK if k == 20 else 0
		a.step(p1, 0)
		b.step(p1, 0)
		if a.state.checksum() != b.state.checksum():
			return "the copy went its own way on frame %d" % k
	return ""

# --------------------------------------------------------------------------- punching flow (AGENT_NOTES "Punching flow")

## [impact freeze of every hit] when he throws `presses` {frame: button} at an idle man.
static func _freezes(presses: Dictionary) -> Array[int]:
	var sim: FightSim = make_sim(850)
	var out: Array[int] = []
	for k: int in range(1, 90):
		for e: Dictionary in sim.step(int(presses.get(k, 0)), 0):
			if e["type"] == "hit":
				out.append(sim.state.hitstop)
	return out


static func test_the_freeze_runs_on_in_a_combination() -> String:
	# With the next punch already behind it a hit holds the picture for a moment only; the last one keeps all of its own.
	var hook: int = FightInput.LEAD | FightInput.MOD_HOOK
	var alone: Array[int] = _freezes({1: FightInput.REAR})
	var both: Array[int] = _freezes({1: FightInput.REAR, 6: hook})
	if alone.size() != 1 or both.size() != 2:
		return "test needs a cross alone and a cross and a hook that land (%s, %s)" % [alone, both]
	if alone[0] <= Cfg.HITSTOP_RUN_ON or both[0] > Cfg.HITSTOP_RUN_ON or both[1] <= Cfg.HITSTOP_RUN_ON:
		return "alone %s, with a hook behind it %s (runs on at %d)" % [alone, both, Cfg.HITSTOP_RUN_ON]
	return ""


static func test_it_takes_two_to_warm_the_cpu_up() -> String:
	# What he lands on it warms it up most, then what it lands clean; its punches on a guard hardly count.
	var heat: Array[int] = []
	for kind: int in 3: # his, its own clean, its own on the guard
		var sim: FightSim = make_sim(850)
		var ai: DummyAI = DummyAI.new(1)
		var puncher: FighterState = sim.fighter(0 if kind == 0 else 1)
		puncher.move_id = MoveDB.JAB
		ai._feel_heat(sim.fighter(1), sim.fighter(0))
		puncher.move_connected = 1
		puncher.landed_last = 0 if kind == 2 else 1
		ai._feel_heat(sim.fighter(1), sim.fighter(0))
		heat.append(ai._heat)
	if heat[0] <= heat[1] or heat[1] <= heat[2] or heat[2] <= 0:
		return "his, its own, on the guard: %s" % [heat]
	return ""


static func test_the_cpu_throws_along_when_it_is_hot() -> String:
	# He starts a punch: cold it hardly ever throws with him, in the middle of an exchange often, and never from out of range.
	var n: Array[int] = [0, 0, 0]
	for kind: int in 3:
		var sim: FightSim = make_sim(850)
		var ai: DummyAI = DummyAI.new(5)
		ai.level = DummyAI.LEVEL_CHAMPION
		sim.fighter(0).move_id = MoveDB.JAB
		for k: int in 500:
			if ai._trades(sim.fighter(1), sim.fighter(0), 2000 if kind == 2 else 850, 0 if kind == 0 else 500):
				n[kind] += 1
	if n[0] > 80 or n[1] < 250 or n[2] != 0:
		return "of 500: cold %d, hot %d, out of range %d" % n
	return ""

## Throws `chain` as fast as a queue takes it, at a man who does `other` (held) once hit. Returns
## [frames of the contacts (hit or blocked), all events, sim].
static func _throws(chain: Array, distance: int, other: int = 0, walk: int = 0) -> Array:
	var sim: FightSim = make_sim(distance)
	var i: int = 0
	var at: Array[int] = []
	var all: Array[Dictionary] = []
	for k: int in 40 * chain.size():
		var press: int = chain[i] if k % 2 == 0 and i < chain.size() and sim.fighter(0).buffered_move == MoveDB.NONE else 0
		for e: Dictionary in sim.step(press | walk, other if not at.is_empty() else 0):
			e["k"] = k
			all.append(e)
			if e["type"] == "strike_start" and int(e["fighter"]) == 0:
				i += 1
			elif (e["type"] == "hit" or e["type"] == "blocked") and int(e.get("attacker", 1 - int(e.get("defender", 1)))) == 0:
				at.append(k)
	return [at, all, sim]


static func test_punches_roll_into_punches() -> String:
	for c: Array in [["jab, cross, hook, cross", [FightInput.LEAD, FightInput.REAR, HOOK, FightInput.REAR]],
			["jab, jab, cross", [FightInput.LEAD, FightInput.LEAD, FightInput.REAR]],
			["cross, hook", [FightInput.REAR, HOOK]]]:
		var at: Array = _throws(c[1], 760)[0]
		if at.size() < 2:
			return "%s: only %d of them got there" % [c[0], at.size()]
		for i: int in range(1, at.size()):
			var gap: int = at[i] - at[i - 1]
			if gap > 18:
				return "%s: %d frames from one landing to the next, a pause" % [c[0], gap]
			if gap < 9:
				return "%s: %d frames from one landing to the next, a machine gun" % [c[0], gap]
	return ""


static func test_a_lone_punch_is_as_it_was() -> String:
	# Only a punch behind a punch is quicker: one on its own keeps its whole wind-up and power.
	var sim: FightSim = make_sim(850)
	run(sim, 2, {1: FightInput.REAR}, {})
	var f: FighterState = sim.fighter(0)
	if f.move_windup_pm != 1000 or f.move_power_pm != 1000 or f.move_step != 0:
		return "a lone cross: wind-up %d, power %d, step %d" % [f.move_windup_pm, f.move_power_pm, f.move_step]
	return ""


static func test_a_rushed_punch_has_less_behind_it_than_a_set_one() -> String:
	var quick: int = FightSim._punch_chain_windup(MoveDB.CROSS, MoveDB.FLOW_NATURAL, 0)
	var set_: int = FightSim._punch_chain_windup(MoveDB.CROSS, MoveDB.FLOW_NATURAL, Cfg.PUNCH_CHAIN_SET_FRAMES)
	if not (quick < set_ and set_ < 1000):
		return "wind-ups: straight behind the last one %d, set %d" % [quick, set_]
	var awkward: int = FightSim._punch_chain_windup(MoveDB.CROSS, MoveDB.FLOW_AWKWARD, 0)
	return "" if awkward > 1000 else "an awkward pair is still slower than a lone punch (%d)" % awkward


static func test_a_follow_up_goes_in_after_him() -> String:
	var stepped: int = 0
	var sim: FightSim = make_sim(960)
	var i: int = 0
	for k: int in 90:
		var press: int = [FightInput.REAR, HOOK][i] if k % 2 == 0 and i < 2 and sim.fighter(0).buffered_move == MoveDB.NONE else 0
		for e: Dictionary in sim.step(press, 0):
			if e["type"] == "strike_start":
				i += 1
		stepped = maxi(stepped, sim.fighter(0).move_step)
	# (Planted, he goes on from where he is in over his feet already: the cross's own step-in.)
	if stepped > Cfg.PUNCH_CHAIN_STEP_MM + int(MoveDB.get_move(MoveDB.CROSS)["lunge_mm"]):
		return "steps in %d mm, more than he may" % stepped
	if stepped == 0:
		return "a landed cross knocks him back: the hook behind it should go in after him"
	return ""


static func test_a_combination_does_not_hold_a_guard_down() -> String:
	# He holds his guard from the first clean hit on: it is up again before long, whatever is thrown.
	for chain: Array in [[FightInput.LEAD, FightInput.REAR, HOOK, FightInput.REAR, HOOK, FightInput.REAR],
			[FightInput.REAR, HOOK, FightInput.REAR, HOOK, FightInput.REAR, HOOK]]:
		var r: Array = _throws(chain, 760, FightInput.BLOCK, FightInput.MOVE_FWD) # (walking in behind it: planted he runs out of reach)
		var clean: int = 0
		var blocked: bool = false
		for e: Dictionary in r[1]:
			if e["type"] == "knockdown" or e["type"] == "blocked":
				blocked = e["type"] == "blocked"
				break
			if e["type"] == "hit" and int(e["attacker"]) == 0:
				clean += 1
		if not blocked or clean > 4:
			return "%d clean ones before he stops one" % clean
	return ""


static func test_a_press_behind_the_guard_is_kept() -> String:
	# Pressed while his guard soaks one up: it comes out as soon as he can, and sooner than from a standing start.
	var sim: FightSim = make_sim(850)
	var d: FighterState = sim.fighter(1)
	var pressed: bool = false
	for k: int in 80:
		var b: int = FightInput.BLOCK
		if d.blockstun > 0 and not pressed:
			b |= FightInput.LEAD
			pressed = true
		elif pressed:
			b = 0
		sim.step(FightInput.REAR if k == 2 else 0, b)
		if pressed and d.move_id != MoveDB.NONE:
			return "" if d.move_windup_pm < 1000 else "the answer off a block should be quicker (%d)" % d.move_windup_pm
	return "his answer never came" if pressed else "nothing was blocked"


## A knockout by a counter, with nothing more pressed yet (seed 777: he drops at once).
static func _knocked_out(delayed: bool) -> FightSim:
	for sd: int in 200:
		var r: Array = _counter_ko(sd)
		var sim: FightSim = r[0]
		if sim.state.winner == 0 and (sim.fighter(1).ko_stumble > 0) == delayed:
			return sim
	return null


static func test_punches_after_a_knockout_change_nothing() -> String:
	for delayed: bool in [false, true]:
		var sim: FightSim = _knocked_out(delayed)
		var st: FightState = sim.state
		var a: FighterState = sim.fighter(0)
		var d: FighterState = sim.fighter(1)
		var was: Array = [st.winner, st.result, st.frame, st.rng_state, st.stats.duplicate(), st.cards.duplicate(), a.stamina, a.max_stamina, a.hp_head, d.hp_head, d.hp_body, d.hp_legs, d.knockdowns]
		var after: int = 0
		for k: int in 200:
			# Both hammer every button there is.
			var b: int = ([FightInput.LEAD, FightInput.REAR, HOOK, FightInput.KICK_REAR][(k / 2) % 4]) if k % 2 == 0 else 0
			for e: Dictionary in sim.step(b, b):
				if e["type"] == "after_strike":
					after += 1
					if int(e["attacker"]) != 0:
						return "the man who is out threw one"
				elif e["type"] != "ko_fall":
					return "after the knockout: %s" % e["type"]
			if d.move_id != MoveDB.NONE or (a.move_id != MoveDB.NONE and k > 30 and MoveDB.is_kick(a.move_id)):
				return "punches only, and only the winner's"
		if after < 1 or after > Cfg.AFTER_KO_PUNCHES:
			return "%d punches after the knockout" % after
		if was != [st.winner, st.result, st.frame, st.rng_state, st.stats, st.cards, a.stamina, a.max_stamina, a.hp_head, d.hp_head, d.hp_body, d.hp_legs, d.knockdowns]:
			return "they changed something that counts"
		if st.after_ko != 0 or a.move_id != MoveDB.NONE:
			return "he should have stopped by now"
	return ""


static func test_punches_after_a_knockout_replay_and_roll_back() -> String:
	var one: FightSim = _knocked_out(false)
	var two: FightSim = FightSim.new(1)
	two.state.copy_from(one.state)
	for k: int in 120:
		var b: int = [FightInput.LEAD, FightInput.REAR][(k / 2) % 2] if k % 2 == 0 else 0
		one.step(b, 0)
		two.step(b, 0)
		if k == 12:
			var saved: Object = two.state.duplicate_state()
			for j: int in 9:
				two.step(HOOK if j % 2 == 0 else 0, 0)
			two.state.copy_from(saved)
		if one.state.checksum() != two.state.checksum():
			return "came apart on frame %d" % k
	var c: int = one.state.checksum()
	one.state.after_ko += 1
	return "" if one.state.checksum() != c else "after_ko belongs in the checksum"


# --------------------------------------------------------------------------- a man going down, and the one who put him there

## P2 knocked down (not out) by `with`, the frame it happens. `sd` and `left` make each of them another fight.
static func _floored(with: int = FightInput.REAR, sd: int = 1, at: int = 850, left: int = 30) -> FightSim:
	var sim: FightSim = FightSim.new(sd)
	sim.fighter(0).pos_x = 0; sim.fighter(0).pos_y = at / 2
	sim.fighter(1).pos_x = 0; sim.fighter(1).pos_y = at / 2 - at
	sim.fighter(1).hp_head = left
	sim.fighter(1).hp_body = left
	sim.fighter(0).stamina -= left * 37
	for k: int in 40:
		sim.step(with if k == 1 else 0, 0)
		if sim.fighter(1).kd_timer > 0:
			return sim
	return null


static func test_a_falling_man_can_be_hit_for_a_little() -> String:
	var worst: int = 0
	for combo: Array in [[FightInput.LEAD, FightInput.REAR, FightInput.LEAD], [HOOK, FightInput.REAR, HOOK], [FightInput.REAR | FightInput.MOD_BODY, HOOK, FightInput.REAR]]:
		for sd: int in [1, 5, 9]:
			var sim: FightSim = _floored(FightInput.REAR, sd)
			var twin: FightSim = FightSim.new(1)
			if sim == null or sim.fighter(1).kd_kind != 0:
				return "setup: he should be falling"
			twin.state.copy_from(sim.state)
			var d: FighterState = sim.fighter(1)
			var clock: int = sim.state.round_frames_left
			var stamina: int = sim.fighter(0).stamina
			var took: Array[int] = [0, 0]
			var thrown: int = 0
			var n: int = 0
			for k: int in Cfg.KNOCKDOWN_FRAMES + 40:
				# He hammers away all the time he is down, and the man who is down presses everything too.
				var b: int = combo[(k / 2) % combo.size()] if k % 2 == 0 else 0
				var falling: bool = d.fall_t > 0
				var was_down: bool = d.kd_timer > 0
				for e: Dictionary in sim.step(b, b):
					if e["type"] == "fall_strike":
						n += 1
						if int(e["attacker"]) != 0 or not falling:
							return "a punch counted that wasn't thrown at a falling man"
						took[1 if MoveDB.get_move(int(e["move"]))["zone"] == MoveDB.ZONE_BODY else 0] += int(e["damage"])
					elif e["type"] in ["hit", "knockdown", "ko", "tko", "fight_end"]:
						return "a man on his way down: %s" % e["type"]
				thrown = maxi(thrown, sim.state.after_punches)
				twin.step(0, 0)
				if was_down and d.kd_timer == 0:
					var t: FighterState = twin.fighter(1)
					if t.hp_head - d.hp_head != took[0] or t.hp_body - d.hp_body != took[1]:
						return "it should cost him just that: %s, he got up with %d, %d less" % [took, t.hp_head - d.hp_head, t.hp_body - d.hp_body]
					break
			if n < 1 or thrown > Cfg.KD_FOLLOW_PUNCHES:
				return "%d landed, %d thrown (at most %d)" % [n, thrown, Cfg.KD_FOLLOW_PUNCHES]
			if d.kd_timer > 0 or d.knockdowns != 1 or d.round_knockdowns != 1 or sim.state.winner != -1 or sim.state.round_frames_left != clock:
				return "one knockdown, and the fight goes on: %d, winner %d" % [d.knockdowns, sim.state.winner]
			worst = maxi(worst, took[0] + took[1])
			if stamina <= 0:
				return "setup: stamina"
	if worst > Cfg.KD_CHIP_MAX or worst < 1:
		return "%d damage in one fall (at most %d)" % [worst, Cfg.KD_CHIP_MAX]
	return ""


static func test_only_punches_and_only_within_reach_at_a_falling_man() -> String:
	var far: FightSim = _floored()
	far.fighter(0).pos_y += 900
	var kicks: FightSim = _floored()
	for k: int in 120:
		for e: Dictionary in far.step(FightInput.LEAD if k % 4 == 0 else 0, 0):
			if e["type"] == "fall_strike":
				return "hit him from a metre too far away"
		kicks.step(FightInput.KICK_REAR if k % 4 == 0 else 0, 0)
		if k > 40 and kicks.fighter(0).move_id != MoveDB.NONE:
			return "he shouldn't kick a man who is going down"
	if far.fighter(1).kd_chip != [0, 0] or kicks.fighter(1).kd_chip != [0, 0]:
		return "that shouldn't have cost him anything"
	return ""


static func test_punches_at_a_falling_man_replay_and_roll_back() -> String:
	var one: FightSim = _floored()
	var two: FightSim = FightSim.new(1)
	two.state.copy_from(one.state)
	for k: int in 420:
		var b: int = [FightInput.LEAD, FightInput.REAR][(k / 2) % 2] if k % 2 == 0 and k < 60 else 0
		one.step(b, 0)
		two.step(b, 0)
		if k in [6, 25, 90, 260]:
			var saved: Object = two.state.duplicate_state()
			for j: int in 9:
				two.step(HOOK if j % 2 == 0 else 0, FightInput.LEAD)
			two.state.copy_from(saved)
		if one.state.checksum() != two.state.checksum():
			return "came apart on frame %d" % k
	return ""


static func test_he_finishes_his_strike_and_looks_before_he_walks_off() -> String:
	var starts: Dictionary = {}
	for sd: int in 24:
		var sim: FightSim = _floored([FightInput.REAR, FightInput.LEAD, HOOK][sd % 3], sd + 1, 850, 12 + sd)
		if sim == null or sim.fighter(1).kd_kind != 0:
			return "setup: he should be falling (%d)" % sd
		var a: FighterState = sim.fighter(0)
		if a.move_id == MoveDB.NONE:
			return "his strike shouldn't be cut off by the knockdown"
		var walks: int = -1
		var free: int = -1
		var hold: int = 0
		for k: int in 200:
			hold += 1 if sim.state.hitstop > 0 else 0
			sim.step(0, 0)
			if a.move_id == MoveDB.NONE and free < 0:
				free = k
			if a.walk_t > 0:
				walks = k - hold
				break
		if walks < 0 or free < 0:
			return "he never set off"
		if sim.fighter(1).fall_t > Cfg.KD_SEEN_FRAMES:
			return "he walked off before that one was down"
		if walks < 30 or walks > 110:
			return "he set off after %d frames" % walks
		starts[walks] = true
	return "" if starts.size() >= 8 else "always the same: %s" % [starts.keys()]


static func test_walks_off_from_a_knockdown_without_a_jump() -> String:
	for at: Array in [[0, 425, 0, -425], [300, -900, -200, -1580], [1500, -1500, 900, -900], [0, -2900, 0, -2060], [2500, 300, 2400, -500], [-2800, -900, -2000, -900]]:
		for keys: int in [0, FightInput.MOVE_FWD, FightInput.MOVE_BACK, FightInput.MOVE_LEFT]:
			var sim: FightSim = make_sim(850)
			for i: int in 2:
				sim.fighter(i).pos_x = at[i * 2]
				sim.fighter(i).pos_y = at[i * 2 + 1]
			sim.fighter(1).hp_head = 20
			run(sim, 40, {1: FightInput.LEAD}, {}, keys, 0)
			if sim.state.kd_reset == 0:
				continue
			var prev: Array[int] = [0, 0, 0, 0]
			var went: Array[int] = [0, 0, 0, 0]
			for i: int in 2:
				prev[i * 2] = sim.fighter(i).pos_x
				prev[i * 2 + 1] = sim.fighter(i).pos_y
			var frames: int = 0
			while sim.state.kd_reset > 0 and frames < 900:
				var stopped: bool = sim.state.hitstop > 0
				sim.step(keys, 0)
				frames += 1
				for i: int in 2:
					var f: FighterState = sim.fighter(i)
					var gx: int = f.pos_x - prev[i * 2]
					var gy: int = f.pos_y - prev[i * 2 + 1]
					prev[i * 2] = f.pos_x
					prev[i * 2 + 1] = f.pos_y
					var by: int = CombatMath.isqrt((gx - went[i * 2]) * (gx - went[i * 2]) + (gy - went[i * 2 + 1]) * (gy - went[i * 2 + 1]))
					if CombatMath.isqrt(gx * gx + gy * gy) > 40:
						return "%s keys %d: fighter %d moved %d, %d mm in one frame (%d)" % [at, keys, i, gx, gy, frames]
					if by > 9 and not stopped and f.walk_t > 1:
						return "%s keys %d: fighter %d changed his way by %d mm from one frame to the next (%d)" % [at, keys, i, by, frames]
					went[i * 2] = gx
					went[i * 2 + 1] = gy
			if frames >= 900:
				return "%s: the fight never went on" % [at]
	return ""


static func test_a_knockout_takes_its_time_and_counts_at_once() -> String:
	var took: Dictionary = {}
	for sd: int in 200:
		var r: Array = _counter_ko(sd)
		var sim: FightSim = r[0]
		var d: FighterState = sim.fighter(1)
		if sim.state.winner != 0 or d.ko_stumble > 0:
			continue
		if d.is_ko != 1 or d.fall_total < Cfg.FALL_KO_FRAMES or d.fall_total > Cfg.FALL_KO_FRAMES + Cfg.FALL_KO_SPREAD:
			return "%d frames to fall" % d.fall_total
		if sim.state.after_ko < d.fall_t:
			return "his moment should last as long as the fall"
		took[d.fall_total] = true
	return "" if not took.is_empty() else "setup: nobody was knocked out"


static func test_the_cpu_goes_on_for_a_moment_and_stops() -> String:
	var some: int = 0
	for sd: int in 30:
		var sim: FightSim = _knocked_out(false)
		var ai: DummyAI = DummyAI.new(sd + 1)
		ai.level = DummyAI.LEVEL_CONTENDER
		var n: int = 0
		for k: int in 160:
			for e: Dictionary in sim.step(ai.think(sim.state, 0, DummyAI.MODE_SPAR), 0):
				if e["type"] == "after_strike":
					n += 1
		if n > 3 or sim.fighter(0).move_id != MoveDB.NONE:
			return "seed %d: %d more, or it never stopped" % [sd, n]
		some += 1 if n > 0 else 0
	return "" if some >= 8 and some <= 28 else "it goes on after %d of 30 knockouts" % some
