## Delayed KO (reaction phase 3): now and then a knockout leaves him out on his feet before he
## falls. The KO counts the moment it lands; the active ragdoll keeps him up (fighting for his balance: arms out,
## catch steps, all of it getting worse) for the sim's ko_stumble, then he goes down; the fight summary waits for it;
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
func _counter_ko(sd: int, shot: int = FightInput.LEAD, caught: int = FightInput.KICK_REAR, at_once: bool = false) -> int:
	scene._restart()
	await _frames(3)
	var s: Variant = scene.sim
	s.state.rng_state = SimRng.next(sd * 7919 + 5)
	s.fighter(0).pos_x = 0
	s.fighter(0).pos_y = 425
	s.fighter(1).pos_x = 0
	s.fighter(1).pos_y = -425
	if _ko_at != Vector2.ZERO:
		var me: Vector2 = _ko_at - _ko_at.normalized() * 850.0
		s.fighter(0).pos_x = int(me.x)
		s.fighter(0).pos_y = int(me.y)
		s.fighter(1).pos_x = int(_ko_at.x)
		s.fighter(1).pos_y = int(_ko_at.y)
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
			if not at_once:
				await _frames(1)
			return maxi(_last_ko_delay, 0)
	return -1


var _ko_at: Vector2 = Vector2.ZERO # mm: where the man who is knocked out stands (zero: as in part 1)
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
	var up_late: int = 0
	var summary_early: bool = false
	while t < dur + 1.2:
		await _frames(1)
		t += 1.0 / 60.0
		var chest: Node3D = bodies["chest"]
		if chest.global_position.y > 0.95:
			up_until = t

			var pv: Vector3 = (bodies["pelvis"] as Node3D).global_position
			travel_up = Vector2(pv.x - p0.x, pv.z - p0.z).length()
			var hand_y: float = minf((bodies["lead_fore"] as Node3D).global_position.y, (bodies["rear_fore"] as Node3D).global_position.y)
			if t > dur * 0.6:
				up_late += 1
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
	# (They hung from the first moment. The owner wants to see him use his arms to stay up, so that is now for the end of it;
	# part 5 checks that they do come out before that.)
	_check(hands_low > up_late / 2, "his hands hang by the end (guard gone)")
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
			["a head kick", FightInput.REAR, FightInput.KICK_REAR | FightInput.MOD_HOOK], # (a hook is too short: that kick leans him back)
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

	await _the_struggle(delayed_seed)
	await _by_the_fence(delayed_seed)

	print("%d / %d KO stumble checks passed" % [checks - fails, checks])
	quit(1 if fails > 0 else 0)


## Knocks him out with `shot` and makes it a delayed KO of `frames`; `style` picks how he struggles (-1 = his own).
func _long_ko(sd: int, shot: int, caught: int, frames: int, style: int = -1) -> bool:
	if await _counter_ko(sd, shot, caught, true) < 0:
		return false
	scene.sim.fighter(1).ko_stumble = frames
	scene._drop(1)
	var ko: Variant = rig.get("_ko_fight")
	if ko != null and style >= 0:
		for sd2: int in 200:
			rig._ko_fight = ko.get_script().new()
			rig._ko_fight.begin(sd2, frames / 60.0, rig._fall_dir, 0.0, false, float(rig._rag_facing["chest"]), 3.0)
			if rig._ko_fight.style == style:
				break
	await _frames(1)
	return true


## 6. Out on his feet with the fence behind him he goes down on time too: not stuck on it, nor sat up against it.
func _by_the_fence(sd: int) -> void:
	var n: int = 0
	var late: int = 0
	var up: int = 0
	var worst: float = 0.0
	for i: int in 14:
		_ko_at = Vector2.UP.rotated(TAU * float(i) / 16.0) * [3160.0, 2800.0, 3350.0][i % 3]
		var c: Array = [[FightInput.LEAD, FightInput.KICK_REAR], [FightInput.REAR, FightInput.KICK_REAR], [FightInput.LEAD | FightInput.MOD_HOOK, FightInput.KICK_REAR],
			[FightInput.LEAD, FightInput.REAR]][i % 4]
		var frames: int = 92 + (i * 37) % 86
		if not await _long_ko(sd, c[0], c[1], frames):
			continue
		n += 1
		var chest: Node3D = rig.get("_rag_bodies")["chest"]
		var t: int = 0
		while chest.global_position.y > 0.35 and t < frames + 120:
			await _frames(1)
			t += 1
		worst = maxf(worst, float(t - frames) / 60.0)
		late += 1 if t > frames + 30 else 0
		up += 1 if t >= frames + 120 else 0
	_ko_at = Vector2.ZERO
	print("    %d delayed KOs by the fence: %d late, %d never down, the last one %.2f s after his time was up" % [n, late, up, worst])
	_check(n >= 10 and up == 0, "by the fence he never stays propped up on it")
	_check(late <= 1, "...and is on the canvas on time")


## 5. He fights to stay up, and loses it bit by bit; and not always the same way.
func _the_struggle(sd: int) -> void:
	var hands: Array[float] = [0.0, 0.0]
	var tilt: Array[float] = [0.0, 0.0]
	var counted: Array[int] = [0, 0]
	var missed: Array[float] = [0.0, 0.0]
	var steps: Array[int] = [0, 0]
	var seen: Dictionary = {}
	var n: int = 0
	var tried: int = 0
	var shots: Array = [[FightInput.LEAD, FightInput.KICK_REAR], [FightInput.REAR, FightInput.KICK_REAR], [FightInput.LEAD | FightInput.MOD_HOOK, FightInput.KICK_REAR],
		[FightInput.LEAD | FightInput.MOD_CLOSE, FightInput.KICK_REAR], [FightInput.LEAD, FightInput.REAR], [FightInput.REAR, FightInput.KICK_REAR | FightInput.MOD_HOOK]]
	for i: int in 42: # (8 were too few for his trunk: 1.05 to 1.4 times, one version to the next, with nothing changed; 1.45 over 112)
		var c: Array = [shots[i % 6][0], shots[i % 6][1], 92 + (i * 37) % 86]
		tried += 1
		if not await _long_ko(sd + tried * 3, c[0], c[1], c[2]): # (another roll of the dice each: with the same one they were the same fall over and over)
			continue
		n += 1
		var bodies: Dictionary = rig.get("_rag_bodies")
		var chest: Node3D = bodies["chest"]
		var ko: Variant = rig.get("_ko_fight")
		if ko != null:
			seen[ko.STYLE_NAMES[ko.style]] = int(seen.get(ko.STYLE_NAMES[ko.style], 0)) + 1
		for at_frame: int in int(c[2]):
			await _frames(1)
			var u: float = float(at_frame) / float(c[2])
			if at_frame < 9 or (u > 1.0 / 3.0 and u < 0.6) or chest.global_position.y < 0.95:
				continue
			var k: int = 0 if u < 0.5 else 1
			counted[k] += 1
			hands[k] += ((bodies["lead_fore"] as Node3D).global_position.y + (bodies["rear_fore"] as Node3D).global_position.y) * 0.5 - chest.global_position.y
			tilt[k] += rad_to_deg(chest.global_transform.basis.y.angle_to(Vector3.UP))
		if ko != null:
			for m: Array in ko.missed:
				var at: float = float(m[0]) * 60.0 / float(c[2])
				if at < 1.0 / 3.0 or at > 0.5:
					missed[0 if at < 0.4 else 1] += float(m[1])
					steps[0 if at < 0.4 else 1] += 1
	for k: int in 2:
		hands[k] /= maxf(1.0, counted[k])
		tilt[k] /= maxf(1.0, counted[k])
		missed[k] /= maxf(1.0, steps[k])
	print("    %d delayed KOs, early > late: hands %.2f > %.2f m from his chest, trunk %.0f > %.0f deg off upright, steps land %.0f > %.0f mm off" % [
		n, hands[0], hands[1], tilt[0], tilt[1], missed[0] * 1000.0, missed[1] * 1000.0])
	_check(n >= 7 and counted[0] > n * 20 and hands[0] > -0.08, "his arms come out to keep his balance at first")
	_check(hands[1] < -0.12 and hands[1] < hands[0] - 0.1, "...and hang once it is gone")
	_check(tilt[1] > tilt[0] * 1.15, "his trunk gets harder and harder to keep up")
	_check(steps[0] >= 6 and steps[1] >= 4 and missed[1] > missed[0] * 1.6, "his catch steps get worse")
	# Which way he goes hangs on the knockout itself: over the lengths the sim can pick, each way turns up.
	var brain: Variant = rig.get("_ko_fight")
	if brain != null:
		for frames: int in range(90, 181, 2):
			var b: Variant = brain.get_script().new()
			b.begin(hash([1, frames, 128, 0, 1]), frames / 60.0, Vector3.BACK, 0.0 if frames % 4 == 0 else 0.6, false, 0.0, 3.0)
			seen[b.STYLE_NAMES[b.style]] = int(seen.get(b.STYLE_NAMES[b.style], 0)) + 1
	_check(seen.size() == 4 and seen.values().min() >= 4, "he doesn't always struggle the same way (%s)" % str(seen))

	# The same knockout, struggled four ways.
	var turned: Array[float] = []
	var ahead: Array[float] = []
	var ok: bool = rig.get("_ko_fight") != null
	if ok:
		for style: int in 4:
			var turn: float = 0.0
			var front: float = 0.0
			for rep: int in 2:
				await _long_ko(sd, FightInput.LEAD, FightInput.KICK_REAR, 130 + rep * 20, style)
				var chest: Node3D = rig.get("_rag_bodies")["chest"]
				var pelvis: Node3D = rig.get("_rag_bodies")["pelvis"]
				var from: Vector3 = chest.global_transform.basis.z * Vector3(1, 0, 1)
				var way: float = 0.0
				var was: Vector3 = from
				for i: int in 130 + rep * 20 + 30:
					await _frames(1)
					if chest.global_position.y < 0.8:
						break
					var now: Vector3 = chest.global_transform.basis.z * Vector3(1, 0, 1)
					if rig._rag_time < rig._ko_fight.gives_at: # (after that he twists as he falls, whichever way he struggled)
						way += rad_to_deg(was.signed_angle_to(now, Vector3.UP))
					was = now
				turn += absf(way) * 0.5
				# (Which way his chest goes over, as he faces by then: + = on his face.)
				front += (chest.global_position - pelvis.global_position).dot(-was.normalized()) * 0.5
			turned.append(turn)
			ahead.append(front)
			print("    %s: turns %.0f deg while he is up, goes over %.2f m forward" % [rig._ko_fight.STYLE_NAMES[style], turn, front])
	_check(ok and turned[3] > 50.0 and turned[3] > turned[0] * 1.8, "turned by the shot, he really goes round")
	_check(ok and ahead[2] > ahead[0] + 0.05, "pitching forward, he goes over forward; on his heels he doesn't")
