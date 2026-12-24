extends SceneTree
## Walking with nothing left to fight about (world/CornerWalk.gd): to the neutral corner after a knockdown, back to
## his mark after the count, to his corner after a round and out of it again. He faces the way he goes, the feet take
## turns, the one that carries him stays where it is, one of them is always down, and the arms, shoulders and hips go
## with them. In the corner he stands easy, and his guard is up again before the fight goes on.
## No two steps, walks or men are quite the same, a kicked leg shows, and the same fight still looks the same every time (_alive).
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
	await _alive()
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
	# (On a walk of a couple of steps one more or less makes a rate of its own: the one he sets off with doesn't count there.)
	var rate: float = float(int(a["steps"]) - (1 if float(a["dist"]) < 2.0 and int(a["steps"]) > 3 else 0)) / secs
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


# --------------------------------------------------------------------------- not a machine

const FIGHTS: int = 6

func _alive() -> void:
	for i: int in 2:
		scene._rigs[i].set_weight_class(1)
		scene.weight_classes[i] = 1
	# One of them straight across the cage, enough of a walk to see his steps, the other one out of his way.
	var varies: float = 0.0
	var least: float = 9.0
	var most: float = 0.0
	var wide: float = 9.0
	var slowest: float = 0.0
	var quickest: float = 9.0
	var apart: float = 9.0
	var jumps: Dictionary = {"hips": 0.0, "head": 0.0, "hand": 0.0, "look": 0.0}
	var things: int = 0
	var together: int = 0
	var late: int = 0
	for fight: int in FIGHTS:
		var far: int = fight % 2
		await _fresh(Vector2i(1500, -2300) if far == 0 else Vector2i(-2300, 1500), Vector2i(-2300, -1500) if far == 0 else Vector2i(1500, 2300))
		var r: Array = await _filmed()
		var s: Dictionary = _steps(r[far])
		least = minf(least, _spread(s["long"]))
		most = maxf(most, _spread(s["long"]))
		varies += _spread(s["long"]) / float(FIGHTS)
		wide = minf(wide, (s["wide"] as Array).max() - (s["wide"] as Array).min())
		slowest = maxf(slowest, (s["time"] as Array).max())
		quickest = minf(quickest, (s["time"] as Array).min())
		for i: int in 2:
			_jumps(r[i], jumps)
		for k: int in (r[0] as Array).size():
			var a: Dictionary = r[0][k]
			var b: Dictionary = r[1][k]
			things += 1 if a["thing"] != "" or b["thing"] != "" else 0
			together += 1 if a["thing"] != "" and b["thing"] != "" else 0
			late += 1 if a["left"] == 1 and (a["thing"] != "" or b["thing"] != "") else 0
		# (From the same spots, the one the mirror image of the other.)
		await _fresh(Vector2i(0, 700), Vector2i(0, -700))
		r = await _filmed()
		apart = minf(apart, _apart(r[0], r[1]))
		for i: int in 2:
			_jumps(r[i], jumps)
	_check(varies > 0.05 and least > 0.025 and most < 0.35 and wide > 0.005, "no two steps the same, none out of place (%d walks: the longest is %.0f to %.0f%% longer than the shortest, %.0f%% on average; width changes by %.1f cm or more)" % [FIGHTS, least * 100.0, most * 100.0, varies * 100.0, wide * 100.0])
	_check(quickest > 0.28 and slowest < 0.46, "a step takes %.2f to %.2f s" % [quickest, slowest])
	_check(apart > 0.02, "the two men never walk alike (hands and head %.1f cm apart on average, at least)" % (apart * 100.0))
	_check(jumps["hips"] < 0.017 and jumps["head"] < 0.024 and jumps["hand"] < 0.025 and jumps["look"] < 3.0,
		"nothing jumps (change of speed in a frame at most: hips %.1f, head %.1f, hands %.1f cm, where he looks %.1f deg)" % [jumps["hips"] * 100.0, jumps["head"] * 100.0, jumps["hand"] * 100.0, jumps["look"]])
	_check(things > 30 and together == 0 and late == 0, "small things of his own now and then (%d frames), never both men at once (%d), none left when the round starts (%d)" % [things, together, late])

	# The same way to the corner twice in one fight, then the whole fight again.
	var first: int = scene._checked_fights
	var film: Array = []
	for go: int in 2:
		scene._checked_fights = first
		await _fresh(Vector2i(0, Cfg.START_DISTANCE_MM / 2), Vector2i(0, -Cfg.START_DISTANCE_MM / 2))
		film.append(await _filmed())
		await _wait(40) # (into his stance first)
		for i: int in 2:
			scene._rigs[i].stroll._last = "rear" # (sets off with the same foot, or the two walks would only be out of step)
		film.append(await _filmed())
	var again: float = minf(_apart(film[0][0], film[1][0]), _apart(film[0][1], film[1][1]))
	_check(again > 0.004, "no man walks the same way twice (%.1f cm apart on average)" % (again * 100.0))
	var same: float = maxf(_apart(film[0][0], film[2][0], true), _apart(film[0][1], film[2][1], true))
	_check(same < 0.0001, "but the same fight looks the same again (%.2f mm)" % (same * 1000.0))

	# A leg that has been kicked to pieces: less time on it, a short step past it. Not when he is fresh.
	var limps: Array[float] = []
	var short: Array[float] = []
	var stands: Vector3 = Vector3.ZERO
	for legs: int in [1000, 150]:
		scene._checked_fights = first
		await _fresh(Vector2i(1300, -2300), Vector2i(-1300, 2300))
		scene.sim.fighter(0).hp_legs = legs
		scene.sim.fighter(1).hp_body = legs
		var r: Array = await _filmed()
		var s: Dictionary = _steps(r[0])
		stands = stands.max(_stands(r[0])).max(_stands(r[1]))
		limps.append(_mean(s["on_lead"]) / _mean(s["on_rear"]))
		short.append(_mean(s["past_lead"]) / _mean(s["past_rear"]))
	_check(absf(limps[0] - 1.0) < 0.1 and limps[1] < 0.9 and short[1] < 0.7, "a hurt left leg shows (he stands on it %.0f%% as long as on the other, fresh %.0f%%; the step past it is %.0f%% as long, fresh %.0f%%)"
		% [limps[1] * 100.0, limps[0] * 100.0, short[1] * 100.0, short[0] * 100.0])

	_check(stands.x < 0.004 and stands.y == 0.0 and stands.z < 0.58, "hurt or not, the standing foot stays put (%.1f mm), one is always down (%d frames not) and no leg is left behind (%.2f m)" % [stands.x * 1000.0, int(stands.y), stands.z])

	# Reduced motion: he walks, and leaves the rest of it.
	scene.reduced_motion = true
	var still: int = 0
	for fight: int in 3:
		await _fresh(Vector2i(0, 700), Vector2i(0, -700))
		var r: Array = await _filmed()
		for i: int in 2:
			for a: Dictionary in r[i]:
				still += 1 if a["thing"] != "" else 0
	scene.reduced_motion = false
	_check(still == 0, "reduced motion: none of the small things (%d frames)" % still)

	# A new fight in the middle of it: nothing left of the walk.
	await _fresh(Vector2i(1300, -2300), Vector2i(-1300, 2300))
	scene.sim.state.round_frames_left = 2
	await _wait(80)
	scene._restart()
	await _wait(2)
	var clean: bool = true
	for i: int in 2:
		var w: Object = scene._rigs[i].stroll
		clean = clean and w.legs == 0.0 and w.arms == 0.0 and w.get("head") == Vector3.ZERO and w.get("thing") == "" and _hand(scene._rigs[i], "lead").y > 1.2 and _hand(scene._rigs[i], "rear").y > 1.2
	_check(clean, "a new fight in the middle of a walk starts clean")


## Ends the round and films both men until the next one has begun: per man, one entry a frame.
func _filmed() -> Array:
	scene.sim.state.round_frames_left = 2
	await _wait(3)
	var out: Array = [[], []]
	var after: int = 0
	while after < 12:
		await process_frame
		after += 1 if scene.sim.state.break_frames_left == 0 else 0
		for i: int in 2:
			var rig: Node3D = scene._rigs[i]
			var home: Transform3D = rig.global_transform.affine_inverse()
			var look: Basis = home.basis * (rig._head_pivot as Node3D).global_transform.basis
			out[i].append({"at": rig.global_position, "hips": (rig.part_node("pelvis") as Node3D).global_position, "head": (rig.part_node("head") as Node3D).global_position,
				"lead_hand": home * _hand(rig, "lead"), "rear_hand": home * _hand(rig, "rear"), "own_head": home * (rig.part_node("head") as Node3D).global_position,
				"look": Vector2(rad_to_deg(atan2(-look.z.x, look.z.z)), rad_to_deg(asin(clampf(look.z.y, -1.0, 1.0)))),
				"lead": _foot(rig, "lead"), "rear": _foot(rig, "rear"), "lead_t": float(rig._feet["lead"]["t"]), "rear_t": float(rig._feet["rear"]["t"]),
				"walks": scene.sim.fighter(i).walk_t > 0 and scene.sim.state.break_walk > 0, "hang": rig.stroll.arms > 0.99, "left": 1 if scene.sim.state.break_frames_left == 0 else 0,
				"thing": rig.stroll.get("thing") if rig.stroll.get("thing") != null else ""})
	return out


## The steps of the walk to the corner that he took at full pace.
func _steps(film: Array) -> Dictionary:
	var out: Dictionary = {"long": [], "wide": [], "time": [], "on_lead": [], "on_rear": [], "past_lead": [], "past_rear": []}
	var last: Dictionary = {}
	var down_at: Dictionary = {}
	for k: int in range(3, film.size()):
		var a: Dictionary = film[k]
		if not a["walks"]:
			break
		var v: Vector3 = (a["at"] - film[k - 3]["at"]) * 20.0
		v.y = 0.0
		for s: String in ["lead", "rear"]:
			var was: float = film[k - 1][s + "_t"]
			var t: float = a[s + "_t"]
			var brisk: bool = v.length() > 1.7
			if was >= 0.0 and was < LAND and (t < 0.0 or t >= LAND):
				if brisk and not last.is_empty() and last["side"] != s:
					var way: Vector3 = v.normalized()
					var d: Vector3 = a[s] - last["at"]
					d.y = 0.0
					out["long"].append(d.dot(way))
					out["wide"].append(absf(d.dot(way.cross(Vector3.UP))))
					out["time"].append(float(k - int(last["k"])) / 60.0)
					out["past_lead" if s == "rear" else "past_rear"].append(d.dot(way))
				last = {"side": s, "at": a[s], "k": k} if brisk else {}
				down_at[s] = k if brisk else -1
			elif was < 0.0 and t >= 0.0 and int(down_at.get(s, -1)) >= 0 and brisk:
				out["on_" + s].append(float(k - int(down_at[s])))
	return out


## x: how far a planted foot slid in a frame (m), y: frames with both feet up, z: the furthest a foot got from him (m), on his way to the corner.
func _stands(film: Array) -> Vector3:
	var out: Vector3 = Vector3.ZERO
	for k: int in range(1, film.size()):
		var a: Dictionary = film[k]
		var b: Dictionary = film[k - 1]
		if not (a["walks"] and b["walks"]):
			continue
		var up: int = 0
		for s: String in ["lead", "rear"]:
			var t: float = a[s + "_t"]
			var flat: Vector3 = Vector3(1, 0, 1)
			up += 1 if t >= 0.0 and t < LAND else 0
			if t < 0.0 and float(b[s + "_t"]) < 0.0:
				out.x = maxf(out.x, ((a[s] - b[s]) * flat).length())
			if k > 40: # (out of his stance, not in it)
				out.z = maxf(out.z, ((a[s] - a["at"]) * flat).length())
		out.y += 1.0 if up == 2 else 0.0
	return out


## How far apart two men (or two walks) hold their hands and heads on the way to the corner, on average (m, each in his own space).
## all_of_it: standing there and coming out again as well.
func _apart(a: Array, b: Array, all_of_it: bool = false) -> float:
	var sum: float = 0.0
	var n: int = 0
	for k: int in mini(a.size(), b.size()):
		if not all_of_it and not (a[k]["walks"] and b[k]["walks"]):
			break
		if not (a[k]["hang"] and b[k]["hang"]):
			continue # (the guard he had before isn't the walk)
		for what: String in ["lead_hand", "rear_hand", "own_head"]:
			sum += (a[k][what] as Vector3).distance_to(b[k][what])
			n += 1
	return sum / float(maxi(n, 1))


func _jumps(film: Array, worst: Dictionary) -> void:
	for k: int in range(2, film.size()):
		for what: String in ["hips", "head", "lead_hand", "rear_hand", "look"]:
			var key: String = "hand" if what.ends_with("hand") else what
			worst[key] = maxf(worst[key], (film[k][what] - 2.0 * film[k - 1][what] + film[k - 2][what]).length())


func _spread(a: Array) -> float:
	return (float(a.max()) - float(a.min())) / float(a.min())


func _mean(a: Array) -> float:
	var sum: float = 0.0
	for x: float in a:
		sum += x
	return sum / float(maxi(a.size(), 1))
