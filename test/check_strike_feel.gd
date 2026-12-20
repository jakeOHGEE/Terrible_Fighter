## Procedural strike feel and hit reactions (world/StrikeFeel.gd, FighterRig on_hit / recoil).
##   1. The variation never touches the sim's timing: the warped strike clock keeps 0, 1, 2 and 3,
##      and every path / torso term is zero through the contact window.
##   2. Strikes are weighted: heavier moves roll more power, tired and moving ones less.
##   3. No two jabs travel the same path, but every one still lands on the head (within TOUCH_CM).
##   4. No two hits rock the defender the same way, and none is superhuman (head spring stays
##      well inside its limit for a jab).
##   5. Hooks turn the head the way they're thrown (the physical push agrees with the scripted one).
##   6. Body shots make the hurt side's hand cover up some of the time; landed strikes recoil.
## Run: godot --headless --fixed-fps 60 --path . -s res://test/check_strike_feel.gd
extends SceneTree

const FI := preload("res://sim/FightInput.gd")
const MoveDB := preload("res://sim/MoveDB.gd")
const StrikeFeel := preload("res://world/StrikeFeel.gd")
const Reach := preload("res://test/check_reach.gd")
const TOUCH_CM: float = 3.0
const JAB_HEAD_MAX: float = 0.6  # rad: a jab never whips the head further than this

var scene: Node
var fails: int = 0
var checks: int = 0


func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		fails += 1
	print("  %s  %s" % ["PASS" if ok else "FAIL", what])


func _setup(dist: int) -> void:
	scene._restart()
	scene.ai_mode = 0
	scene.p2_override = 0
	scene.p1_override = 0
	scene.sim.fighter(0).pos_y = dist / 2
	scene.sim.fighter(1).pos_y = -dist / 2
	scene._snap_fighters()
	for k in 12:
		await physics_frame


## Throws `input` from `dist`; returns the glove's place (relative to the attacker, in its facing
## frame) mid-wind-up, the gap when it counted, and the defender's biggest head-spring angle/yaw.
func _throw(input: int, dist: int) -> Dictionary:
	await _setup(dist)
	var a: Node3D = scene._rigs[0]
	var d: Node3D = scene._rigs[1]
	var res: Dictionary = {"mid": Vector3.ZERO, "at_hit": 99.0, "head": 0.0, "yaw": 0.0, "hit": false,
		"cover": false, "recoil": 0.0}
	var move_id: int = MoveDB.NONE
	for k in range(1, 80):
		scene.p1_override = input if k == 2 else 0
		await physics_frame
		await process_frame
		var f = scene.sim.fighter(0)
		var o = scene.sim.fighter(1)
		if f.move_id != MoveDB.NONE:
			move_id = f.move_id
			var m: Dictionary = MoveDB.get_move(move_id)
			var limb: int = int(m["limb"])
			var side: String = "lead" if limb == MoveDB.LIMB_LEAD_HAND else "rear"
			if f.move_frame == int(m["windup"]) / 2:
				var g: Vector3 = (a.get("_parts")[side + "_glove"] as Node3D).global_position
				res["mid"] = a.global_transform.affine_inverse() * g
			if not res["hit"] and o.hitstun > 0:
				res["hit"] = true
				res["at_hit"] = Reach.gap_cm(a, d, "glove", side, int(m["zone"]))
		if res["hit"]:
			var sh: Vector3 = d.get("_spr_head")
			res["head"] = maxf(float(res["head"]), sh.length())
			if absf(sh.y) > absf(float(res["yaw"])):
				res["yaw"] = sh.y
			if float(d.get("_cover_t")) > 0.0:
				res["cover"] = true
			res["recoil"] = maxf(float(res["recoil"]), (a.get("_spr_rot") as Vector3).length())
	res["move"] = move_id
	return res


func _spread(pts: Array) -> float:
	var c: Vector3 = Vector3.ZERO
	for p: Vector3 in pts:
		c += p
	c /= float(pts.size())
	var worst: float = 0.0
	for p: Vector3 in pts:
		worst = maxf(worst, p.distance_to(c))
	return worst


func _init() -> void:
	# ---- 1. timing and contact untouched
	print("Timing and contact:")
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var keeps := true
	var mono := true
	var clean_contact := true
	for i in 200:
		var feel: Dictionary = StrikeFeel.roll(rng, i % MoveDB.COUNT,
			{"planted": i % 2 == 0, "moving": float(i % 5) / 4.0, "tired": float(i % 3) / 2.0, "chain": i % 4})
		for s: float in [0.0, 1.0, 2.0, 3.0]:
			keeps = keeps and absf(StrikeFeel.warp(s, feel) - s) < 0.0001
		var prev: float = -1.0
		for k in 301:
			var s2: float = float(k) / 100.0
			var w: float = StrikeFeel.warp(s2, feel)
			mono = mono and w >= prev - 0.00001
			prev = w
			if s2 >= StrikeFeel.CONTACT_FROM and s2 <= StrikeFeel.CONTACT_TO:
				var b: Array = StrikeFeel.body(s2, feel, Vector3(0, 0.5, 0), true)
				clean_contact = clean_contact and StrikeFeel.limb_offset(s2, feel) == Vector3.ZERO \
					and (b[0] as Vector3) == Vector3.ZERO and (b[1] as Vector3) == Vector3.ZERO \
					and StrikeFeel.pole(Vector3.UP, s2, feel) == Vector3.UP
	_check(keeps, "warped clock keeps press / impact / end of active / guard (0, 1, 2, 3)")
	_check(mono, "warped clock never runs backwards")
	_check(clean_contact, "no path, torso or elbow variation from s 0.8 to 2.0 (contact)")

	# ---- 2. weight
	print("Weight:")
	var avg: Dictionary = {}
	for id: int in [MoveDB.JAB, MoveDB.CROSS, MoveDB.HEAD_KICK]:
		var sum: float = 0.0
		for i in 100:
			sum += float(StrikeFeel.roll(rng, id, {})["power"])
		avg[id] = sum / 100.0
	_check(float(avg[MoveDB.JAB]) < float(avg[MoveDB.CROSS]) and float(avg[MoveDB.CROSS]) < float(avg[MoveDB.HEAD_KICK]),
		"jab < cross < head kick on average (%.2f / %.2f / %.2f)" % [avg[MoveDB.JAB], avg[MoveDB.CROSS], avg[MoveDB.HEAD_KICK]])
	var fresh: float = 0.0
	var spent: float = 0.0
	for i in 100:
		fresh += float(StrikeFeel.roll(rng, MoveDB.CROSS, {"planted": true})["power"])
		spent += float(StrikeFeel.roll(rng, MoveDB.CROSS, {"tired": 1.0, "moving": 1.0})["power"])
	_check(spent < fresh * 0.8, "a tired cross on the move carries less weight (%.2f vs %.2f)" % [spent / 100.0, fresh / 100.0])

	scene = (load("res://world/DebugArena.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	for i in 4:
		await physics_frame

	# ---- 3. jabs: all different on the way out, all landing
	print("Jabs:")
	var mids: Array = []
	var gaps: Array = []
	var heads: Array = []
	var recoils: Array = []
	for i in 6:
		var r: Dictionary = await _throw(FI.LEAD, 850)
		mids.append(r["mid"])
		gaps.append(float(r["at_hit"]))
		heads.append(float(r["head"]))
		recoils.append(float(r["recoil"]))
	var worst_gap: float = 0.0
	for g: float in gaps:
		worst_gap = maxf(worst_gap, g)
	_check(worst_gap <= TOUCH_CM, "every jab still lands on the head (worst gap %.1f cm)" % worst_gap)
	var hmin: float = 99.0
	var hmax: float = 0.0
	for h: float in heads:
		hmin = minf(hmin, h)
		hmax = maxf(hmax, h)
	_check(hmax - hmin > 0.02 * hmax, "no two jabs rock the head the same (%.3f .. %.3f rad)" % [hmin, hmax])
	_check(hmin > 0.05, "a jab always moves the head a little (smallest %.3f rad)" % hmin)
	_check(hmax < JAB_HEAD_MAX, "a jab is not superhuman (largest head snap %.2f rad < %.2f)" % [hmax, JAB_HEAD_MAX])
	var rmin: float = 99.0
	for rc: float in recoils:
		rmin = minf(rmin, rc)
	_check(rmin > 0.003, "the jabber's body recoils off every landed jab (smallest %.3f rad)" % rmin)

	# Against the same jabs with the variation off (they still differ a little: the guard bounce
	# and breathing are at a different point each time), the paths must spread clearly further.
	scene._rigs[0].strike_variation = false
	var plain: Array = []
	for i in 6:
		var r2: Dictionary = await _throw(FI.LEAD, 850)
		plain.append(r2["mid"])
	scene._rigs[0].strike_variation = true
	_check(_spread(mids) > _spread(plain) + 0.01,
		"six jabs take six paths (mid wind-up spread %.1f cm, %.1f cm with the variation off)"
		% [_spread(mids) * 100.0, _spread(plain) * 100.0])

	# ---- 5. hooks turn the head the way they're thrown
	print("Hooks:")
	var same_way: int = 0
	for i in 5:
		var r3: Dictionary = await _throw(FI.LEAD | FI.MOD_HOOK, 700)
		if bool(r3["hit"]) and float(r3["yaw"]) > 0.0:
			same_way += 1
	_check(same_way == 5, "lead hooks turn the head away every time (%d / 5)" % same_way)

	# ---- 6. body shots
	print("Body shots:")
	var covered: int = 0
	var landed: int = 0
	for i in 8:
		var r4: Dictionary = await _throw(FI.REAR | FI.MOD_BODY, 900)
		if bool(r4["hit"]):
			landed += 1
		if bool(r4["cover"]):
			covered += 1
	_check(landed >= 6 and covered >= 1 and covered < landed,
		"body crosses: the hurt side is covered sometimes, not always (%d of %d)" % [covered, landed])

	print("%d / %d strike feel checks passed" % [checks - fails, checks])
	quit(1 if fails > 0 else 0)
