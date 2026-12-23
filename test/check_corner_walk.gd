extends SceneTree
## Walking with nothing left to fight about (world/CornerWalk.gd): to the neutral corner after a knockdown, back to
## his mark after the count, to his corner after a round and out of it again. He faces the way he goes, the feet take
## turns, the one that carries him stays where it is, one of them is always down, and the arms, shoulders and hips go
## with them. In the corner he stands easy, and his guard is up again before the fight goes on.
## Run: godot --headless --fixed-fps 60 --path . -s res://test/check_corner_walk.gd
const FI := preload("res://sim/FightInput.gd")
const Cfg := preload("res://sim/FightConfig.gd")
const LAND: float = 0.84

var scene: Node
var passed: int = 0
var total: int = 0


func _check(ok: bool, what: String) -> void:
	total += 1
	passed += 1 if ok else 0
	print("  %s  %s" % ["PASS" if ok else "FAIL", what])


func _init() -> void:
	scene = (load("res://world/DebugArena.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	await _wait(4)
	await _knockdown("in the middle", Vector2i(0, 420), Vector2i(0, -420))
	await _knockdown("near the fence", Vector2i(900, 420), Vector2i(1500, -420))
	await _round(Vector2i(0, 700), Vector2i(0, -700), "from the middle")
	await _round(Vector2i(300, -900), Vector2i(-200, 900), "from the wrong sides")
	# The lightest and the heaviest build, right in front of each other on the wrong sides: they have to go round each other.
	await _round(Vector2i(0, -425), Vector2i(0, 425), "face to face on the wrong sides, light and heavy", [0, 2])
	print("%d / %d corner walk checks passed" % [passed, total])
	quit(0 if passed == total else 1)


func _wait(n: int) -> void:
	for k: int in n:
		await process_frame


func _fresh(a: Vector2i, b: Vector2i) -> void:
	scene.ai_mode = 0
	scene.p1_cpu = false
	scene.p1_override = 0
	scene.p2_override = 0
	scene._restart()
	for i: int in 2:
		scene.sim.fighter(i).pos_x = [a, b][i].x
		scene.sim.fighter(i).pos_y = [a, b][i].y
	scene._snap_fighters()
	await _wait(20)


func _knockdown(where: String, a: Vector2i, b: Vector2i) -> void:
	await _fresh(a, b)
	scene.sim.fighter(1).hp_head = 15
	scene.p1_override = FI.REAR
	await _wait(3)
	scene.p1_override = 0
	var w: Array = [_new(), _new()]
	var down: bool = false
	for k: int in 1500:
		await process_frame
		var st: Object = scene.sim.state
		down = down or sim_down()
		if down and st.kd_reset == 0:
			break
		_watch(w)
	_verdict(w[0], "knockdown %s, the man who scored it" % where)
	_verdict(w[1], "knockdown %s, the man who got up" % where)


func sim_down() -> bool:
	return scene.sim.fighter(1).kd_timer > 0


func _round(a: Vector2i, b: Vector2i, how: String, builds: Array = [1, 1]) -> void:
	for i: int in 2:
		scene._rigs[i].set_weight_class(builds[i])
	await _fresh(a, b)
	var far: float = maxf(absf(a.y - Cfg.REST_MM), absf(b.y + Cfg.REST_MM)) * 0.001
	scene.sim.state.round_frames_left = 2
	await _wait(4)
	var w: Array = [_new(), _new()]
	var took: int = 0
	while scene.sim.state.break_walk > 0:
		await process_frame
		took += 1
		_watch(w)
	_check(float(took) / 60.0 < 1.1 + far / 1.8, "end of a round %s: both in their corners %.1f s after the bell (%.1f m)" % [how, took / 60.0, far])
	_verdict(w[0], "end of a round %s, red" % how)
	_verdict(w[1], "end of a round %s, blue" % how)
	await _wait(70)
	# In the corner: his own one, facing out of it, hands down, feet under him, standing up.
	for i: int in 2:
		var rig: Node3D = scene._rigs[i]
		var want: float = Cfg.REST_MM * 0.001 * (1.0 if i == 0 else -1.0)
		var hands: float = maxf(_hand(rig, "lead").y, _hand(rig, "rear").y)
		var hip: float = (rig.part_node("pelvis") as Node3D).global_position.y
		var spread: float = _foot(rig, "lead").distance_to(_foot(rig, "rear"))
		_check(absf(rig.global_position.z - want) < 0.03 and _facing(rig, -rig.global_position) < 12.0 and hands < 1.05
			and hip > 0.9 and spread < 0.42, "P%d rests in his own corner, facing out (%.0f deg), hands down (%.2f m), feet %.2f m apart, hips %.2f m"
			% [i + 1, _facing(rig, -rig.global_position), hands, spread, hip])
	var w2: Array = [_new(), _new()]
	var jump: float = 0.0
	var turn: float = 0.0
	var last: Array = [scene._rigs[0].global_position, scene._rigs[1].global_position]
	var last_b: Array = [scene._rigs[0].global_transform.basis, scene._rigs[1].global_transform.basis]
	var hands_up: float = 9.0
	var after: int = 0
	while after < 30:
		await process_frame
		if scene.sim.state.break_frames_left > 0:
			_watch(w2)
		else:
			after += 1
		for i: int in 2:
			var rig: Node3D = scene._rigs[i]
			jump = maxf(jump, last[i].distance_to(rig.global_position))
			turn = maxf(turn, rad_to_deg((last_b[i].z as Vector3).angle_to(rig.global_transform.basis.z)))
			last[i] = rig.global_position
			last_b[i] = rig.global_transform.basis
			if after == 1:
				hands_up = minf(hands_up, minf(_hand(rig, "lead").y, _hand(rig, "rear").y))
	_verdict(w2[0], "out for the next round, red")
	_verdict(w2[1], "out for the next round, blue")
	_check(jump < 0.035 and turn < 8.0, "into the next round without a jump (%.1f cm, %.1f deg in a frame)" % [jump * 100.0, turn])
	_check(hands_up > 1.15, "hands up when it starts (the lower one %.2f m)" % hands_up)


# --------------------------------------------------------------------------- one walk, frame by frame

func _new() -> Dictionary:
	return {"n": 0, "dist": 0.0, "face": 0.0, "steps": 0, "same": 0, "last": "", "slide": 0.0, "air2": 0, "far": 0.0, "top": 0.0,
		"hip_lo": 9.0, "hip_hi": 0.0, "arms": 0.0, "arm_n": 0, "hips": 0.0, "was": Vector3.INF, "foot": {}, "t": {}, "still": 0, "jolt": 0.0, "v": 0.0,
		"pace_n": 0, "hip_was": INF, "bob": 0.0, "lo": 9.0, "hi": 0.0, "swing": 0.0, "load": 0.0}


func _watch(w: Array) -> void:
	for i: int in 2:
		var rig: Node3D = scene._rigs[i]
		var a: Dictionary = w[i]
		if rig.is_ragdolled() or scene.sim.fighter(i).walk_t == 0:
			a["was"] = Vector3.INF
			a["foot"] = {}
			a["last"] = "" # (he stood and turned in between)
			continue
		var p: Vector3 = rig.global_position
		var walks: bool = false
		if a["was"] != Vector3.INF:
			var v: Vector3 = p - (a["was"] as Vector3)
			v.y = 0.0
			walks = v.length() > 0.006
			if walks:
				a["n"] += 1
				a["dist"] += v.length()
				a["top"] = maxf(a["top"], v.length() * 60.0)
				a["face"] += _facing(rig, v)
				var hip: float = (rig.part_node("pelvis") as Node3D).global_position.y
				a["hip_lo"] = minf(a["hip_lo"], hip)
				a["hip_hi"] = maxf(a["hip_hi"], hip)
				_gait(a, rig, v, hip)
				# The arm goes forward with the foot on the other side.
				var dir: Vector3 = v.normalized()
				var foot: float = (_foot(rig, "lead") - _foot(rig, "rear")).dot(dir)
				var hand: float = (_hand(rig, "lead") - _hand(rig, "rear")).dot(dir)
				if absf(foot) > 0.3 and rig.stroll.arms > 0.99:
					a["arm_n"] += 1
					a["arms"] += 1.0 if foot * hand < 0.0 else 0.0
		var air: int = 0
		for s: String in ["lead", "rear"]:
			var t: float = rig._feet[s]["t"]
			var at: Vector3 = _foot(rig, s)
			at.y = 0.0
			if t >= 0.0 and t < LAND:
				air += 1
			if (a["t"] as Dictionary).has(s) and t >= 0.0 and (float(a["t"][s]) < 0.0 or t < float(a["t"][s])):
				a["steps"] += 1 if walks else 0 # (not the ones he turns round with)
				a["same"] += 1 if a["last"] == s else 0
				a["last"] = s
			if (a["foot"] as Dictionary).has(s) and t < 0.0 and float(a["t"][s]) < 0.0:
				a["slide"] = maxf(a["slide"], (a["foot"][s] as Vector3).distance_to(at))
			a["foot"][s] = at
			a["t"][s] = t
			a["far"] = maxf(a["far"], at.distance_to(Vector3(p.x, 0.0, p.z)))
		a["air2"] += 1 if air == 2 else 0
		a["was"] = p


## At full pace: how far his hips go up and down and how quickly, how far the knee of the swinging leg bends, and that of
## the leg his weight comes down on.
func _gait(a: Dictionary, rig: Node3D, v: Vector3, hip: float) -> void:
	if v.length() * 60.0 < 1.1 or rig.stroll.arms < 0.99:
		a["hip_was"] = INF
		return
	a["pace_n"] += 1
	if float(a["hip_was"]) != INF:
		a["bob"] = maxf(a["bob"], absf(hip - float(a["hip_was"])) * 60.0)
	a["hip_was"] = hip
	a["lo"] = minf(a["lo"], hip)
	a["hi"] = maxf(a["hi"], hip)
	for s: String in ["lead", "rear"]:
		var l: Array = rig.ik_debug[s + "_leg"]
		var bend: float = rad_to_deg(((l[1] as Vector3) - (l[0] as Vector3)).angle_to((l[2] as Vector3) - (l[1] as Vector3)))
		var t: float = rig._feet[s]["t"]
		if t >= 0.0 and t < LAND:
			a["swing"] = maxf(a["swing"], bend)
		elif (_foot(rig, s) - rig.global_position).dot(v.normalized()) > 0.05:
			a["load"] = maxf(a["load"], bend)


func _verdict(a: Dictionary, what: String) -> void:
	if int(a["n"]) < 40:
		_check(true, "%s: hardly had to walk" % what)
		return
	var secs: float = float(a["n"]) / 60.0
	var rate: float = float(a["steps"]) / secs
	var face: float = float(a["face"]) / float(a["n"])
	_check(face < 15.0 and float(a["top"]) < 2.0 and (float(a["dist"]) < 1.5 or float(a["top"]) > 1.6), "%s: faces the way he walks (%.0f deg off), %.1f m at up to %.1f m/s" % [what, face, a["dist"], a["top"]])
	_check(float(a["slide"]) < 0.004 and int(a["air2"]) == 0 and int(a["same"]) <= 1 and float(a["far"]) < 0.58,
		"%s: feet take turns and don't slide (worst %.1f mm, both up %d frames, same foot twice %d, furthest %.2f m)"
		% [what, float(a["slide"]) * 1000.0, a["air2"], a["same"], a["far"]])
	_check(rate > 1.3 and rate < 3.4 and float(a["hip_hi"]) - float(a["hip_lo"]) < 0.09 and float(a["hip_hi"]) > 0.92,
		"%s: %.1f steps a second, standing up (hips %.2f to %.2f m)" % [what, rate, a["hip_lo"], a["hip_hi"]])
	if int(a["pace_n"]) > 40:
		_check(float(a["bob"]) < 0.6 and float(a["hi"]) - float(a["lo"]) < 0.06 and float(a["swing"]) > 45.0 and float(a["swing"]) < 72.0 and float(a["load"]) < 32.0,
			"%s: a brisk walk, no bobbing or marching (hips up and down %.1f cm, %.2f m/s at most, the swinging knee bends %.0f deg, the one he lands on %.0f)"
			% [what, (float(a["hi"]) - float(a["lo"])) * 100.0, a["bob"], a["swing"], a["load"]])
	if int(a["arm_n"]) > 10:
		_check(float(a["arms"]) / float(a["arm_n"]) > 0.8, "%s: arms swing against the legs (%.0f%% of the time)" % [what, 100.0 * float(a["arms"]) / float(a["arm_n"])])


## Degrees between where he looks and this way.
func _facing(rig: Node3D, way: Vector3) -> float:
	var f: Vector3 = -rig.global_transform.basis.z
	return rad_to_deg(Vector3(f.x, 0, f.z).angle_to(Vector3(way.x, 0, way.z)))


func _foot(rig: Node3D, side: String) -> Vector3:
	return rig._body.to_global((rig.ik_debug[side + "_leg"] as Array)[2])


func _hand(rig: Node3D, side: String) -> Vector3:
	return rig._pivot.to_global((rig.ik_debug[side + "_arm"] as Array)[3])
