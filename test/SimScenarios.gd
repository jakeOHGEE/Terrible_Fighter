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
const SimRng := preload("res://sim/SimRng.gd")
const DummyAI := preload("res://sim/DummyAI.gd")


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
				FightInput.SLIP_RIGHT, FightInput.DUCK][(s >> 8) % 10]
		out.append(b)
	return out


# --------------------------------------------------------------------------- strikes

static func test_jab_hits_in_range() -> String:
	var sim: FightSim = make_sim(1000)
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
	var sim: FightSim = make_sim(1000)
	var ev: Array[Dictionary] = run(sim, 40, {2: FightInput.REAR}, {}, 0, FightInput.BLOCK)
	if find(ev, "blocked").is_empty():
		return "expected a blocked event"
	var f: FighterState = sim.fighter(1)
	if f.hp_head >= Cfg.MAX_HP_HEAD or f.hp_head < Cfg.MAX_HP_HEAD - 20:
		return "blocked cross should only chip (got head hp %d)" % f.hp_head
	if f.guard >= Cfg.MAX_GUARD:
		return "guard meter should drop"
	return ""


static func test_guard_covers_head_body_and_legs() -> String:
	for move_btn: int in [FightInput.LEAD, FightInput.LEAD | FightInput.MOD_BODY, FightInput.KICK_REAR]:
		var sim: FightSim = make_sim(1100)
		var ev: Array[Dictionary] = run(sim, 50, {1: move_btn}, {}, 0, FightInput.BLOCK)
		if find(ev, "blocked").is_empty() or not find(ev, "hit").is_empty():
			return "guard should block button %d" % move_btn
	return ""


static func test_kicks_damage_legs_and_body() -> String:
	var sim: FightSim = make_sim(1100)
	run(sim, 50, {1: FightInput.KICK_REAR}, {})
	if sim.fighter(1).hp_legs >= Cfg.MAX_HP_LEGS:
		return "leg kick should damage the legs"
	sim = make_sim(1300)
	run(sim, 50, {1: FightInput.KICK_LEAD}, {})
	if sim.fighter(1).hp_body >= Cfg.MAX_HP_BODY:
		return "teep should damage the body"
	return ""


static func test_hook_and_knee_land_from_normal_range() -> String:
	for btn: int in [FightInput.LEAD | FightInput.MOD_HOOK, FightInput.KICK_REAR | FightInput.MOD_CLOSE]:
		var sim: FightSim = make_sim(1100)
		var ev: Array[Dictionary] = run(sim, 40, {1: btn}, {})
		if find(ev, "hit").is_empty():
			return "button %d should land from 1.1 m thanks to its step-in" % btn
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
	var sim: FightSim = make_sim(1000)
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


static func test_no_cancel_after_whiff() -> String:
	var sim: FightSim = make_sim(2000)
	var ev: Array[Dictionary] = run(sim, 40, {1: FightInput.LEAD, 10: FightInput.REAR}, {})
	for e: Dictionary in ev:
		if e["type"] == "strike_start" and e["cancel"]:
			return "a whiffed jab must not cancel"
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
	var sim: FightSim = make_sim(1000)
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
	var sim: FightSim = make_sim(1000)
	var ev: Array[Dictionary] = run(sim, 25,
		{1: FightInput.LEAD | FightInput.MOD_BODY}, {3: FightInput.DUCK})
	if find(ev, "hit").is_empty():
		return "ducking must not avoid a body jab"
	return ""


static func test_caught_mid_strike_multiplier() -> String:
	var sim: FightSim = make_sim(1000)
	# P2 throws a slow rear leg kick; P1's jab lands during its windup.
	var ev: Array[Dictionary] = run(sim, 12, {1: FightInput.LEAD}, {1: FightInput.KICK_REAR})
	var hit: Dictionary = find(ev, "hit")
	if hit.is_empty() or int(hit["attacker"]) != 0:
		return "jab should land first"
	if int(hit["mult"]) != Cfg.MULT_CAUGHT_MID_STRIKE:
		return "expected caught-mid-strike multiplier, got %d" % int(hit["mult"])
	return ""


# --------------------------------------------------------------------------- recovery

static func test_health_recovers_after_break() -> String:
	var sim: FightSim = make_sim(1000)
	run(sim, 30, {1: FightInput.REAR}, {})
	var hurt: int = sim.fighter(1).hp_head
	if hurt >= Cfg.MAX_HP_HEAD:
		return "cross should have landed"
	run(sim, Cfg.HP_REGEN_DELAY_FRAMES - 40, {}, {})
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
	var sim: FightSim = make_sim(1000)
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
static func _vs_evade(strike: int, evade_btn: int, distance: int = 1100) -> Array[Dictionary]:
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
			FightInput.KICK_REAR | FightInput.MOD_CLOSE]:
		var ev: Array[Dictionary] = _vs_evade(strike, FightInput.DUCK, 1000)
		var hit: Dictionary = find(ev, "hit")
		if hit.is_empty() or not bool(hit["punish"]):
			return "ducking into button %d should get punished" % strike
		if int(hit["zone"]) != MoveDB.ZONE_HEAD:
			return "ducking into a knee should take it to the head"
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
		var ev: Array[Dictionary] = _vs_evade(int(c[0]), int(c[1]), 1000)
		if find(ev, "evaded").is_empty() or not find(ev, "hit").is_empty():
			return "strike %d should miss evade %d" % [int(c[0]), int(c[1])]
	return ""


# --------------------------------------------------------------------------- guard meter

static func test_clean_hits_leave_the_guard_alone() -> String:
	var sim: FightSim = make_sim(1000)
	var ev: Array[Dictionary] = run(sim, 40, {1: FightInput.REAR | FightInput.MOD_HOOK}, {})
	if find(ev, "hit").is_empty():
		return "hook should land clean"
	if sim.fighter(1).guard != Cfg.MAX_GUARD:
		return "getting hit with the guard down must not damage the guard (%d)" % sim.fighter(1).guard
	return ""


static func test_guard_recovers_before_health() -> String:
	var sim: FightSim = make_sim(1000)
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
	var fresh: FightSim = make_sim(1000)
	var gassed: FightSim = make_sim(1000)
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
	if (r["evades"] as Dictionary).size() < 2:
		return "AI should use more than one kind of head movement"
	if int(r["blocks"]) < 3:
		return "AI should block some strikes"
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


static func _mood_share(ai_hp: int, p1_aggressive: bool, frames: int) -> Dictionary:
	var sim: FightSim = FightSim.new(4)
	var ai: DummyAI = DummyAI.new(4)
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
	var c: Dictionary = _mood_share(320, true, 900)
	if int(c[-1]) < 300:
		return "hurt AI under pressure should spend time backing off %s" % str(c)
	return ""


static func _level_stats(level: int) -> Dictionary:
	# Same busy player against each level.
	var sim: FightSim = FightSim.new(21)
	var ai: DummyAI = DummyAI.new(21)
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
			sim = FightSim.new(21 + k)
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


# --------------------------------------------------------------------------- finishes

static func test_knockdown_when_head_empty() -> String:
	var sim: FightSim = make_sim(1000)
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


static func test_three_knockdowns_is_tko() -> String:
	var sim: FightSim = make_sim(1000)
	sim.fighter(1).hp_head = 30
	sim.fighter(1).knockdowns = 2
	sim.fighter(1).round_knockdowns = 2
	var ev: Array[Dictionary] = run(sim, 20, {1: FightInput.LEAD}, {})
	if find(ev, "tko").is_empty():
		return "third knockdown in a round should be a TKO"
	if sim.state.winner != 0 or sim.state.result != FightState.RESULT_TKO:
		return "P1 should win by TKO"
	return ""


static func test_counter_on_empty_head_is_ko() -> String:
	var sim: FightSim = make_sim(1000)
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
	var sim: FightSim = make_sim(1000)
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
	var sim: FightSim = make_sim(1000)
	var ev: Array[Dictionary] = run(sim, 30, {1: FightInput.LEAD}, {})
	if find(ev, "hit").is_empty():
		return "jab should land"
	if not find(ev, "stagger").is_empty():
		return "a jab on a fresh fighter should only flinch"
	return ""


static func test_solid_hit_staggers() -> String:
	var plain: FightSim = make_sim(1000)
	var ev: Array[Dictionary] = run(plain, 3, {}, {})
	var sim: FightSim = make_sim(1000)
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
	var sim: FightSim = make_sim(1000)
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
	var fresh: FightSim = make_sim(1000)
	var broken: FightSim = make_sim(1000)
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
	var sim: FightSim = make_sim(1000)
	sim.fighter(1).weight_class = victim_class
	var y0: int = sim.fighter(1).pos_y
	var ev: Array[Dictionary] = run(sim, 60, {1: FightInput.REAR | FightInput.MOD_HOOK}, {})
	var st: Dictionary = find(ev, "stagger")
	return {"moved": absi(sim.fighter(1).pos_y - y0), "eff": int(st.get("eff", 0))}


static func test_heavies_absorb_lights_fly() -> String:
	var light: Dictionary = _hook_on(0)
	var heavy: Dictionary = _hook_on(2)
	if int(light["moved"]) <= int(heavy["moved"]):
		return "a light fighter should be knocked further (%d vs %d mm)" % [int(light["moved"]), int(heavy["moved"])]
	if int(light["eff"]) <= int(heavy["eff"]):
		return "the same hook should rock a light fighter more than a heavy one"
	return ""


static func test_heavies_hit_harder_and_walk_slower() -> String:
	var a: FightSim = make_sim(1000)
	var b: FightSim = make_sim(1000)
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
	var sim: FightSim = make_sim(1000)
	var limit: int = Cfg.RING_RADIUS_MM - Cfg.FIGHTER_RADIUS_MM
	# Put P2 with his back to the fence and teep him into it.
	sim.fighter(1).pos_y = -(limit - 60)
	sim.fighter(0).pos_y = -(limit - 60) + 1200
	var ev: Array[Dictionary] = run(sim, 60, {1: FightInput.KICK_LEAD}, {})
	if find(ev, "hit").is_empty():
		return "teep should land"
	if find(ev, "cage").is_empty():
		return "being driven into the fence should bounce off it"
	if absi(sim.fighter(1).pos_y) > limit:
		return "never through the fence"
	return ""


# --------------------------------------------------------------------------- hitstop

static func _stop_after_hit(strike: int) -> int:
	var sim: FightSim = make_sim(1000)
	for k: int in range(1, 60):
		for e: Dictionary in sim.step(strike if k == 1 else 0, 0):
			if e["type"] == "hit":
				return sim.state.hitstop
	return -1


static func test_hitstop_freezes_both_fighters() -> String:
	var sim: FightSim = make_sim(1000)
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
	var sim: FightSim = make_sim(1000)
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
	return run(sim, 2 + Cfg.ROUND_BREAK_FRAMES + 2, {}, {})


static func test_round_break_and_next_round() -> String:
	var sim: FightSim = make_sim(1000)
	var ev: Array[Dictionary] = _finish_round(sim)
	if find(ev, "round_end").is_empty() or find(ev, "round_start").is_empty():
		return "round should end and the next one start"
	if sim.state.round != 2 or sim.state.round_frames_left < Cfg.ROUND_FRAMES - 5:
		return "should be early in round 2 (round %d)" % sim.state.round
	if sim.fighter(0).pos_y != Cfg.START_DISTANCE_MM / 2:
		return "fighters should be back on their marks"
	return ""


static func test_no_fighting_during_break() -> String:
	var sim: FightSim = make_sim(1000)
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
	var sim: FightSim = make_sim(1000)
	sim.fighter(1).knockdowns = 2
	sim.fighter(1).round_knockdowns = 2
	_finish_round(sim)
	if sim.fighter(1).round_knockdowns != 0 or sim.fighter(1).knockdowns != 2:
		return "round count should reset, fight total should stay"
	# A knockdown in the new round is only the first of that round: no TKO.
	sim.fighter(0).pos_y = 500
	sim.fighter(1).pos_y = -500
	sim.fighter(1).hp_head = 30
	var ev: Array[Dictionary] = run(sim, 20, {1: FightInput.LEAD}, {})
	if find(ev, "knockdown").is_empty():
		return "expected a knockdown in round 2"
	if not find(ev, "tko").is_empty() or sim.state.winner != -1:
		return "2 knockdowns last round + 1 this round must not be a TKO"
	return ""


static func test_saved_by_the_bell() -> String:
	var sim: FightSim = make_sim(1000)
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
	var sim: FightSim = make_sim(1000)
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
	var limit: int = Cfg.RING_RADIUS_MM - Cfg.FIGHTER_RADIUS_MM
	for i: int in 2:
		var f: FighterState = sim.fighter(i)
		var r: int = int(sqrt(float(f.pos_x * f.pos_x + f.pos_y * f.pos_y)))
		if r > limit + 1:
			return "fighter %d left the ring (r=%d)" % [i, r]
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
	var still: FightSim = make_sim(1100)
	var walking: FightSim = make_sim(1900)
	var h_still: Dictionary = find(run(still, 40, {1: FightInput.REAR}, {}), "hit")
	# Walk forward, throw the cross while still moving in.
	var presses: Dictionary = {}
	for k: int in range(1, 21):
		presses[k] = FightInput.MOVE_FWD
	presses[21] = FightInput.MOVE_FWD | FightInput.REAR
	var h_walk: Dictionary = find(run(walking, 70, presses, {}), "hit")
	if h_still.is_empty() or h_walk.is_empty():
		return "both crosses should land"
	if int(h_walk["damage"]) <= int(h_still["damage"]):
		return "stepping in should hit harder (%d vs %d)" % [int(h_walk["damage"]), int(h_still["damage"])]
	return ""


static func test_moving_away_softens_hits() -> String:
	var still: FightSim = make_sim(1100)
	var backing: FightSim = make_sim(1000)
	var h_still: Dictionary = find(run(still, 40, {1: FightInput.REAR}, {}), "hit")
	var h_back: Dictionary = find(run(backing, 40, {1: FightInput.REAR}, {}, 0, FightInput.MOVE_BACK), "hit")
	if h_back.is_empty():
		return "cross should still catch a fighter backing up"
	if int(h_back["damage"]) >= int(h_still["damage"]):
		return "moving away should soften the shot"
	return ""


# --------------------------------------------------------------------------- injuries

static func test_worn_guard_weakens_your_strikes() -> String:
	var fresh: FightSim = make_sim(1000)
	var worn: FightSim = make_sim(1000)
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
	var a: FightSim = make_sim(1000)
	var b: FightSim = make_sim(1000)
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
