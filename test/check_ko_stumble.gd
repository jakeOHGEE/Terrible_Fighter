## Delayed KO (reaction phase 3): now and then a knockout leaves him out on his feet before he
## falls. The KO counts the moment it lands; the active ragdoll keeps him up (swaying, hands
## hanging, shuffling) for the sim's ko_stumble, then he goes down; the fight summary waits for it;
## a restart clears it. A plain KO still drops within a moment.
## Run: godot --headless --fixed-fps 60 --path . -s res://test/check_ko_stumble.gd
extends SceneTree

const FightInput := preload("res://sim/FightInput.gd")
const SimRng := preload("res://sim/SimRng.gd")

var scene: Node
var rig: Node3D
var fails: int = 0
var checks: int = 0
var ko_signals: int = 0


func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		fails += 1
	print("  %s  %s" % ["PASS" if ok else "FAIL", what])


func _frames(k: int) -> void:
	for i in k:
		await process_frame


## Restart with RNG seed `sd` and land the counter that knocks him out (as in the sim test).
## Returns the frames he stays on his feet (0 = plain KO, -1 = no KO).
func _counter_ko(sd: int, shot: int = FightInput.LEAD, caught: int = FightInput.KICK_REAR) -> int:
	scene._restart()
	await _frames(3)
	var s: Variant = scene.sim
	s.state.rng_state = SimRng.next(sd * 7919 + 5)
	s.fighter(0).pos_x = 0
	s.fighter(0).pos_y = 425
	s.fighter(1).pos_x = 0
	s.fighter(1).pos_y = -425
	scene._snap_fighters()
	await _frames(20)
	s.fighter(1).hp_head = 30
	ko_signals = 0
	_last_ko_delay = -1
	scene.p1_override = shot
	scene.p2_override = caught
	await _frames(1)
	scene.p1_override = 0
	scene.p2_override = 0
	for k: int in 25:
		await _frames(1)
		if s.fighter(1).is_ko == 1:
			await _frames(1)
			return _last_ko_delay
	return -1


var _last_ko_delay: int = -1 # frames on his feet, read when ko_started fires


func _init() -> void:
	scene = (load("res://world/DebugArena.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	await _frames(3)
	scene.ai_mode = 0
	rig = scene._rigs[1]
	rig.ko_started.connect(func(_f: int) -> void:
		ko_signals += 1
		_last_ko_delay = int(rig.get("sim_state").ko_stumble))

	# Find a seed that rolls a delayed KO, and one that doesn't.
	var delayed_seed: int = -1
	var plain_seed: int = -1
	for sd: int in 120:
		var d: int = await _counter_ko(sd)
		if d > 0 and delayed_seed < 0:
			delayed_seed = sd
		elif d == 0 and plain_seed < 0:
			plain_seed = sd
		if delayed_seed >= 0 and plain_seed >= 0:
			break
	_check(delayed_seed >= 0 and plain_seed >= 0, "both kinds of KO happen (delayed seed %d, plain seed %d)" % [delayed_seed, plain_seed])
	if delayed_seed < 0 or plain_seed < 0:
		print("%d / %d KO stumble checks passed" % [checks - fails, checks])
		quit(1)
		return

	# 1. Delayed KO: counts at once, he stays up, sways and shuffles, then goes down.
	var on_feet: int = await _counter_ko(delayed_seed)
	var s: Variant = scene.sim
	var dur: float = float(on_feet) / 60.0
	_check(s.state.winner == 0 and s.fighter(1).is_ko == 1, "the KO counts the moment it lands")
	_check(rig.is_ragdolled() and bool(rig.get("_ko_long")), "the active ragdoll keeps him on his feet (%.2f s)" % dur)
	var bodies: Dictionary = rig.get("_rag_bodies")
	var p0: Vector3 = (bodies["pelvis"] as Node3D).global_position
	var t: float = 0.0
	var up_until: float = 0.0
	var canvas: float = -1.0
	var travel_up: float = 0.0
	var hands_low: int = 0
	var up_frames: int = 0
	var summary_early: bool = false
	while t < dur + 1.2:
		await _frames(1)
		t += 1.0 / 60.0
		var chest: Node3D = bodies["chest"]
		if chest.global_position.y > 0.95:
			up_until = t
			up_frames += 1
			var pv: Vector3 = (bodies["pelvis"] as Node3D).global_position
			travel_up = Vector2(pv.x - p0.x, pv.z - p0.z).length()
			var hand_y: float = minf((bodies["lead_fore"] as Node3D).global_position.y, (bodies["rear_fore"] as Node3D).global_position.y)
			if hand_y < chest.global_position.y - 0.1:
				hands_low += 1
		if canvas < 0.0 and chest.global_position.y < 0.35:
			canvas = t
		var summary: Variant = scene.get("_summary")
		if summary != null and t < up_until + 0.05 and (summary as CanvasItem).modulate.a > 0.01:
			summary_early = true
	print("    on his feet %.2f s planned: chest up until %.2f s, on the canvas at %.2f s, %d steps, drifted %.2f m while up" % [
		dur, up_until, canvas, int(rig.get("stumble_debug").get("steps", 0)), travel_up])
	_check(up_until >= dur * 0.55, "stays on his feet for most of it")
	_check(canvas > 0.0 and canvas <= dur + 0.5, "then goes down to the canvas")
	_check(int(rig.get("stumble_debug").get("steps", 0)) >= 2, "shuffles his feet while he's out on them")
	_check(travel_up < 1.2, "rocked, not sent across the cage")
	_check(hands_low > up_frames / 2, "hands hang (guard gone)")
	_check(ko_signals == 1, "ko_started once (out on his feet -> down is the same KO)")
	_check(not summary_early, "the fight summary waits until he's down")
	_check(s.fighter(1).ko_stumble == 0, "the sim's countdown ran out with him")

	# 2. A plain KO still drops within a moment.
	var plain: int = await _counter_ko(plain_seed)
	bodies = rig.get("_rag_bodies")
	t = 0.0
	canvas = -1.0
	while t < 2.0 and canvas < 0.0:
		await _frames(1)
		t += 1.0 / 60.0
		if (bodies["chest"] as Node3D).global_position.y < 0.35:
			canvas = t
	_check(plain == 0 and canvas > 0.0 and canvas < 1.4, "a plain KO drops within a moment (%.2f s)" % canvas)

	# 3. A restart while he's out on his feet clears it.
	await _counter_ko(delayed_seed)
	await _frames(20)
	scene._restart()
	await _frames(3)
	_check(not rig.is_ragdolled() and scene.sim.fighter(1).ko_stumble == 0, "a restart clears the delayed KO")

	# 4. Whatever he was throwing when he was caught, he stands there on both feet: the kicking leg comes
	# down (it used to hang in the air for seconds) and his legs hold him up until they go.
	for c: Array in [["a leg kick", FightInput.LEAD | FightInput.MOD_HOOK, FightInput.KICK_REAR],
			["a head kick", FightInput.LEAD | FightInput.MOD_HOOK, FightInput.KICK_REAR | FightInput.MOD_HOOK],
			["a cross", FightInput.LEAD, FightInput.REAR]]:
		var up: int = await _counter_ko(delayed_seed, c[1], c[2])
		if up <= 0 or not rig.is_ragdolled():
			_check(false, "caught throwing %s: a delayed KO (%d)" % [c[0], up])
			continue
		await _frames(20) # (the shot itself, and the leg coming down)
		var n: int = int(up * 0.6) - 20
		var raised: int = 0
		var hips: float = 0.0
		for i: int in n:
			await _frames(1)
			if maxf(rig._foot_point("lead").y, rig._foot_point("rear").y) > 0.2:
				raised += 1
			hips += (rig.get("_rag_bodies")["pelvis"] as Node3D).global_position.y / float(rig.get("_stand_pose_h")) / float(n)
		_check(raised < n / 3 and hips > 0.88, "caught throwing %s he stands on both feet (one up %d%% of the time, hips at %d%% of his height)" % [
			c[0], raised * 100 / n, int(hips * 100.0)])

	print("%d / %d KO stumble checks passed" % [checks - fails, checks])
	quit(1 if fails > 0 else 0)
