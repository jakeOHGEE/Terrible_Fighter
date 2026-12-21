## Leg sweeps (reaction phase 4) in the real scene: the knee outcome drops him to a knee under the
## active ragdoll (quicker and shorter than a body-shot kneel, lead glove reaching down, not clutching),
## the stumble outcome dips him hard but keeps him on his feet, and a real leg kick on a full sweep
## meter sweeps him and sends the rig's leg_swept signal with the sim's outcome.
## Run: godot --headless --fixed-fps 60 --path . -s res://test/check_sweep.gd
extends SceneTree

const FightInput := preload("res://sim/FightInput.gd")
const Cfg := preload("res://sim/FightConfig.gd")
const FightSim := preload("res://sim/FightSim.gd")
const SimRng := preload("res://sim/SimRng.gd")

var scene: Node
var rig: Node3D
var fails: int = 0
var checks: int = 0
var got: Array = []


func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		fails += 1
	print("  %s  %s" % ["PASS" if ok else "FAIL", what])


func _frames(k: int) -> void:
	for i in k:
		await process_frame


func _ry(part: String) -> float:
	return (rig.get("_rag_bodies")[part] as Node3D).global_position.y


func _head() -> float:
	return (rig.get("_parts")["head"] as Node3D).global_position.y


## Restart and stand them `dist` mm apart, settled.
func _fresh(dist: int) -> void:
	scene._restart()
	await _frames(3)
	var s: Variant = scene.sim
	s.fighter(0).pos_x = 0
	s.fighter(0).pos_y = dist / 2
	s.fighter(1).pos_x = 0
	s.fighter(1).pos_y = -(dist - dist / 2)
	scene._snap_fighters()
	await _frames(20)
	got.clear()


## Plays a sweep outcome on P2 through the arena, as the sim would report it.
func _sweep(outcome: int) -> void:
	var s: Variant = scene.sim
	var ev: Array[Dictionary] = [{"type": "swept", "fighter": 1, "outcome": outcome,
		"outcome_name": FightSim.SWEEP_NAMES[outcome]}]
	if outcome == FightSim.SWEEP_KNEE:
		s._kneel(1, ev, true)
	elif outcome == FightSim.SWEEP_STUMBLE:
		s._sweep_stumble(1, ev)
	for e: Dictionary in ev:
		scene._on_event(e)


func _init() -> void:
	scene = (load("res://world/DebugArena.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	await _frames(3)
	scene.ai_mode = 0
	if scene.has_method("set_cpu_vs_cpu"):
		scene.set_cpu_vs_cpu(false)
	rig = scene._rigs[1]
	rig.leg_swept.connect(func(f: int, o: int) -> void: got.append(["leg_swept", f, o]))
	rig.kneeled.connect(func(f: int) -> void: got.append(["kneeled", f]))
	rig.knocked_down.connect(func(f: int, k: bool) -> void: got.append(["knocked_down", f, k]))
	rig.recovered.connect(func(f: int) -> void: got.append(["recovered", f]))

	# 1. Knee: down onto a knee quickly, lead glove down, back up in about a second.
	await _fresh(1300)
	var s: Variant = scene.sim
	_sweep(FightSim.SWEEP_KNEE)
	var total: int = s.fighter(1).kneel_timer
	await _frames(2)
	_check(rig.is_ragdolled() and bool(rig.get("_kneel_rag")), "knee: the active ragdoll plays it")
	var min_pelvis: float = 9.0
	var min_head: float = 9.0
	var down_at: float = -1.0
	var low_glove: float = 9.0
	for k: int in total - 4:
		await _frames(1)
		if not rig.is_ragdolled():
			break
		min_pelvis = minf(min_pelvis, _ry("pelvis"))
		min_head = minf(min_head, _ry("head"))
		low_glove = minf(low_glove, _ry("lead_fore"))
		if down_at < 0.0 and _ry("pelvis") < 0.6:
			down_at = (k + 3) / 60.0
	print("    knee (%d frames): hips lowest %.2f m (under 0.6 m after %.2f s), head lowest %.2f m, lead forearm lowest %.2f m" % [total, min_pelvis, down_at, min_head, low_glove])
	_check(down_at > 0.0 and down_at < 0.6, "knee: drops onto the knee quickly")
	_check(min_pelvis > 0.22 and min_head > 0.6, "knee: on the knee, not on the canvas")
	_check(low_glove < 0.6, "knee: the lead glove reaches down (forearm under 0.6 m), not clutching the ribs")
	_check(_count("kneeled") == 1 and _count("knocked_down") == 0, "knee: kneeled signal, no knockdown signal")
	_check(_has_swept(FightSim.SWEEP_KNEE), "knee: leg_swept signal with the knee outcome")
	var t: int = 0
	while (s.fighter(1).kneel_timer > 0 or rig.is_ragdolled()) and t < 200:
		await _frames(1)
		t += 1
	await _frames(5)
	print("    knee: back in the animated rig %.2f s after the sweep" % ((total + t) / 60.0))
	_check(not rig.is_ragdolled() and _head() > 1.4, "knee: back up, standing (head %.2f m)" % _head())
	_check(t < 120, "knee: short - up well inside 2 s of the kneel ending")

	# 2. Stumble: a deep dip and sway, but he keeps his feet.
	await _fresh(1300)
	s = scene.sim
	var head0: float = _head()
	_sweep(FightSim.SWEEP_STUMBLE)
	var low_head: float = 9.0
	var ragged: bool = false
	for k: int in Cfg.SWEEP_STUMBLE_FRAMES + 20:
		await _frames(1)
		low_head = minf(low_head, _head())
		ragged = ragged or rig.is_ragdolled()
	await _frames(30)
	print("    stumble: head %.2f -> lowest %.2f m (dip %.2f m), back to %.2f m" % [head0, low_head, head0 - low_head, _head()])
	_check(not ragged and s.fighter(1).slip_timer == 0 and s.fighter(1).kneel_timer == 0, "stumble: stays on his feet (no ragdoll)")
	_check(head0 - low_head > 0.08, "stumble: a visible dip as the leg goes")
	_check(absf(_head() - head0) < 0.06, "stumble: back to his stance after")
	_check(_has_swept(FightSim.SWEEP_STUMBLE), "stumble: leg_swept signal with the stumble outcome")

	# 3. A real leg kick on a full meter sweeps him; the rig's signal carries the sim's outcome.
	var swept_seen: int = -1
	var tries: int = 0
	while swept_seen < 0 and tries < 25:
		tries += 1
		await _fresh(1300)
		s = scene.sim
		s.state.rng_state = SimRng.next(tries * 7919 + 1)
		s.fighter(1).hp_legs = 150
		s.fighter(1).cap_legs = 150
		s.fighter(1).sweep_build = Cfg.SWEEP_THRESHOLD
		scene.p1_override = FightInput.KICK_REAR
		await _frames(1)
		scene.p1_override = 0
		for k: int in 40:
			await _frames(1)
			if s.fighter(1).sweep_immune > 0:
				break
		if s.fighter(1).sweep_immune > 0:
			for g: Array in got:
				if String(g[0]) == "leg_swept":
					swept_seen = int(g[2])
	print("    real leg kick: swept after %d tries, outcome %s" % [tries, FightSim.SWEEP_NAMES[swept_seen] if swept_seen >= 0 else "-"])
	_check(swept_seen >= 0, "a leg kick on a full meter sweeps him (rig signal sent)")
	_check(s.fighter(1).sweep_build == 0 and s.fighter(1).knockdowns == 0, "the meter empties, and it's not a knockdown")

	# 4. A restart mid-sweep clears it.
	await _fresh(1300)
	_sweep(FightSim.SWEEP_KNEE)
	await _frames(15)
	scene._restart()
	await _frames(3)
	_check(not rig.is_ragdolled() and scene.sim.fighter(1).kneel_sweep == 0, "a restart clears a sweep")

	print("%d / %d sweep checks passed" % [checks - fails, checks])
	quit(1 if fails > 0 else 0)


func _has_swept(outcome: int) -> bool:
	for g: Array in got:
		if String(g[0]) == "leg_swept" and int(g[1]) == 1 and int(g[2]) == outcome:
			return true
	return false


func _count(name: String) -> int:
	var n: int = 0
	for g: Array in got:
		if String(g[0]) == name:
			n += 1
	return n
