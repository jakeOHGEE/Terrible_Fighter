## Edge cases of the hit reactions (reaction phase 6) in the real scene: hit while getting up, knocked
## out on a knee, leg kicks during a delayed KO, the bell going while he's down (between rounds and at
## the end of the fight), and getting up from awkward ragdoll poses.
## Run: godot --headless --fixed-fps 60 --path . -s res://test/check_edge_cases.gd
## One part only (they're independent): ... -- getup | knee | ko | bell | poses
extends SceneTree

const Cfg := preload("res://sim/FightConfig.gd")
const FightInput := preload("res://sim/FightInput.gd")
const MoveDB := preload("res://sim/MoveDB.gd")
const FightState := preload("res://sim/FightState.gd")
const Reaction := preload("res://sim/Reaction.gd")

var scene: Node
var rig: Node3D
var s: Variant
var fails: int = 0
var checks: int = 0


func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		fails += 1
	print("  %s  %s" % ["PASS" if ok else "FAIL", what])


func _frames(k: int) -> void:
	for i in k:
		await process_frame


## Height of a body part as it is drawn: the ragdoll's while there is one.
func _y(part: String) -> float:
	var bodies: Dictionary = rig.get("_rag_bodies")
	var n: Node3D = bodies.get(part) if rig.is_ragdolled() else rig.get("_parts")[part]
	return n.global_position.y


func _standing() -> bool:
	return not rig.is_ragdolled() and _y("head") > 1.35


## Restart, stand them `dist` mm apart, settled.
func _fresh(dist: int, z: int = 0) -> void:
	scene._restart()
	s = scene.sim
	scene.p1_override = 0
	scene.p2_override = 0
	s.fighter(0).pos_x = 0
	s.fighter(0).pos_y = z + dist / 2
	s.fighter(1).pos_x = 0
	s.fighter(1).pos_y = z - (dist - dist / 2)
	scene._snap_fighters()
	await _frames(20)


## Puts P2 down / on a knee through the sim, events shown by the arena as in a fight.
func _do(what: String) -> void:
	var ev: Array[Dictionary] = []
	match what:
		"slip":
			s._slip(1, ev)
		"kneel":
			s._kneel(1, ev)
		"knockdown":
			s._knockdown(1, false, ev, 0)
	for e: Dictionary in ev:
		scene._on_event(e)


func _press(buttons: int) -> void:
	scene.p1_override = buttons
	await _frames(1)
	scene.p1_override = 0


func _init() -> void:
	scene = (load("res://world/DebugArena.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	await _frames(3)
	scene.ai_mode = 0
	rig = scene._rigs[1]
	var only: PackedStringArray = OS.get_cmdline_user_args()
	for part: String in ["getup", "knee", "ko", "bell", "poses"]:
		if only.is_empty() or only.has(part):
			print(part)
			await call("_part_" + part)
	print("%d / %d edge case checks passed" % [checks - fails, checks])
	quit(1 if fails > 0 else 0)


## Hit while getting up: nothing lands before he's up, and a knockdown the moment he's up (while the
## ragdoll is still handing over to the animated body) takes him down again properly.
func _part_getup() -> void:
	await _fresh(850)
	_do("slip")
	var hp: int = s.fighter(1).hp_head
	var landed: bool = false
	while s.fighter(1).slip_timer > 2:
		scene.p1_override = FightInput.LEAD if s.fighter(1).slip_timer % 30 == 0 else 0
		await _frames(1)
		landed = landed or s.fighter(1).hp_head < hp
	scene.p1_override = 0
	_check(not landed, "punches at a man getting up don't land")

	for from: String in ["slip", "kneel"]:
		var bad: Array[int] = []
		var stuck: Array[int] = []
		for wait: int in [0, 2, 4, 6, 8, 10, 14]:
			await _fresh(850)
			_do(from)
			while s.fighter(1).slip_timer > 0 or s.fighter(1).kneel_timer > 0:
				await _frames(1)
			await _frames(wait)
			_do("knockdown")
			await _frames(110)
			if not rig.is_ragdolled() or _y("head") > 0.6:
				bad.append(wait)
			while s.fighter(1).kd_timer > 0:
				await _frames(1)
			await _frames(25)
			if not _standing():
				stuck.append(wait)
		_check(bad.is_empty(), "knocked down 0-14 frames after getting up from a %s: goes down (not at %s)" % [from, bad])
		_check(stuck.is_empty(), "...and gets up again (not at %s)" % [stuck])


## Knocked out on a knee: a counter KO and the third knockdown both drop him from the knee.
func _part_knee() -> void:
	for how: String in ["ko", "tko"]:
		await _fresh(850)
		_do("kneel")
		await _frames(45)
		if how == "ko":
			s.fighter(1).hp_head = 5
			s.fighter(0).counter_window = 60
		else:
			s.fighter(1).round_knockdowns = Cfg.TKO_KNOCKDOWNS_PER_ROUND - 1
		await _press(FightInput.REAR)
		await _frames(30)
		var want: int = FightState.RESULT_KO if how == "ko" else FightState.RESULT_TKO
		_check(s.state.winner == 0 and s.state.result == want, "%s on a knee ends the fight" % how.to_upper())
		_check(s.fighter(1).ko_stumble == 0 and Reaction.of(s.fighter(1)) == Reaction.State.KO_DOWN, "%s: down at once, no standing back up to stumble" % how.to_upper())
		await _frames(90)
		_check(s.fighter(0).move_id == MoveDB.NONE, "%s: the winner isn't left frozen mid-strike" % how.to_upper())
		_check(rig.is_ragdolled() and _y("head") < 0.6, "%s: he falls from the knee (head %.2f m)" % [how.to_upper(), _y("head")])


## Leg kicks at a man out on his feet: the fight is over, he isn't swept, and he still falls on time.
func _part_ko() -> void:
	await _fresh(1200)
	s.fighter(1).ko_stumble = 120
	s.fighter(1).sweep_build = Cfg.SWEEP_THRESHOLD
	s.fighter(1).hp_legs = 60
	var ev: Array[Dictionary] = []
	s._finish(1, FightState.RESULT_KO, ev)
	s._check_finish_simultaneous(ev)
	for e: Dictionary in ev:
		scene._on_event(e)
	var legs: int = s.fighter(1).hp_legs
	for k: int in 3:
		await _press(FightInput.KICK_REAR)
		await _frames(25)
	_check(s.fighter(1).slip_timer == 0 and s.fighter(1).kneel_timer == 0 and s.fighter(1).hp_legs == legs, "leg kicks don't sweep a man who's out on his feet")
	_check(_y("chest") > 0.6, "he's still on his feet, sagging (chest %.2f m)" % _y("chest"))
	await _frames(100)
	_check(s.fighter(1).ko_stumble == 0 and _y("head") < 0.6, "then he falls as planned (head %.2f m)" % _y("head"))


## The bell while he's down.
func _part_bell() -> void:
	for final: bool in [false, true]:
		for how: String in ["slip", "kneel"]:
			for wait: int in [4, 40, 100]:
				await _fresh(1200)
				if final:
					s.state.round = Cfg.ROUNDS
				_do(how)
				s.state.round_frames_left = wait
				await _frames(wait + 5)
				var over: bool = s.state.winner != -1 if final else s.state.break_frames_left > 0
				await _frames(200)
				_check(over and _standing(), "%s bell %d frames into a %s: back on his feet (head %.2f m)" % [
					"final" if final else "round", wait, how, _y("head")])
	# The next round starts clean.
	await _fresh(1200)
	_do("slip")
	s.state.round_frames_left = 30
	await _frames(35)
	while s.state.break_frames_left > 0:
		await _frames(1)
	await _frames(10)
	_check(s.state.round == 2 and _standing() and Reaction.of(s.fighter(1)) == Reaction.State.NORMAL, "the next round starts with him standing")


## Up from awkward poses: the ragdoll is turned every which way (and against the cage) before he rises.
func _part_poses() -> void:
	var turns: Array[Vector3] = [Vector3.ZERO, Vector3(PI, 0, 0), Vector3(0, PI, 0), Vector3(0, 0, PI / 2),
		Vector3(0, 0, -PI / 2), Vector3(PI / 2, 0, 0), Vector3(-PI / 2, 1.0, 0.7), Vector3(2.2, 2.0, 1.1)]
	for z: int in [0, -(Cfg.RING_RADIUS_MM - 500)]:
		var worst_jump: float = 0.0
		var worst_i: int = -1
		var bad: Array[int] = []
		for i: int in turns.size():
			await _fresh(850, z)
			_do("knockdown")
			await _frames(75)
			var bodies: Dictionary = rig.get("_rag_bodies")
			var pivot: Vector3 = (bodies["pelvis"] as Node3D).global_position
			var q: Basis = Basis.from_euler(turns[i])
			for part: String in bodies:
				var rb: RigidBody3D = bodies[part]
				var xf: Transform3D = rb.global_transform
				rb.global_transform = Transform3D(q * xf.basis, pivot + Vector3.UP * 0.9 + q * (xf.origin - pivot))
				rb.linear_velocity = Vector3.ZERO
				rb.angular_velocity = Vector3.ZERO
			await _frames(45)
			var last: Vector3 = Vector3.INF
			while s.fighter(1).kd_timer > 0:
				await _frames(1)
				if s.fighter(1).kd_timer < 100 and rig.is_ragdolled():
					var c: Vector3 = (rig.get("_rag_bodies")["chest"] as Node3D).global_position
					if last != Vector3.INF and c.distance_to(last) > worst_jump:
						worst_jump = c.distance_to(last)
						worst_i = i
					last = c
			await _frames(25)
			var head: Vector3 = (rig.get("_parts")["head"] as Node3D).global_position
			if not _standing() or not head.is_finite():
				bad.append(i)
		var where: String = "by the cage" if z != 0 else "mid-cage"
		_check(bad.is_empty(), "%s: gets up from all %d awkward poses (not %s)" % [where, turns.size(), bad])
		_check(worst_jump < 0.15, "%s: no snapping on the way up (chest moves %.3f m in a frame at most, pose %d)" % [where, worst_jump, worst_i])
