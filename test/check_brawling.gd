## Brawling, as it is drawn: a fighter who is hit in the middle of his own punch and punches through it
## (FightSim "absorbed") still lands with his glove on the other man, without his arm or body snapping;
## so does a punch thrown while still hurt; and getting up hurt still sends the rig's recovered signal.
## Run: godot --headless --fixed-fps 60 --path . -s res://test/check_brawling.gd
extends SceneTree

const FI := preload("res://sim/FightInput.gd")
const Cfg := preload("res://sim/FightConfig.gd")
const MoveDB := preload("res://sim/MoveDB.gd")
const Reach := preload("res://test/check_reach.gd")
const TOUCH_CM: float = 3.0     # same as check_strike_contact: a counted hit is this close or closer
const JUMP_EXTRA_M: float = 0.10 # one-frame glove travel over the same punch thrown in peace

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
	scene.p1_override = 0
	scene.p2_override = 0
	scene.sim.fighter(0).pos_y = dist / 2
	scene.sim.fighter(1).pos_y = -dist / 2
	scene._snap_fighters()
	for k: int in 12:
		await physics_frame


## P1 throws `input`; P2 throws a jab `late` frames later (-1: nothing). `hurt`: P1 starts out that hurt.
## {landed, absorbed, gap (cm, when P1's hit counted), jump (m, the furthest his glove went in one frame)}
func _throw(input: int, dist: int, late: int, hurt: int = 0) -> Dictionary:
	await _setup(dist)
	var a: Node3D = scene._rigs[0]
	var d: Node3D = scene._rigs[1]
	var f: Object = scene.sim.fighter(0)
	scene._last_hit[0] = {}
	scene._last_hit[1] = {}
	if hurt > 0:
		f.hurt = Cfg.HURT_FRAMES_MAX
		f.hurt_sev = hurt
	var move_id: int = FI.strike_from(input, input)
	var side: String = "lead" if int(MoveDB.get_move(move_id)["limb"]) == MoveDB.LIMB_LEAD_HAND else "rear"
	var glove: Node3D = a.get("_parts")[side + "_glove"]
	var res: Dictionary = {"landed": false, "absorbed": false, "gap": 99.0, "jump": 0.0}
	var was: Vector3 = a.to_local(glove.global_position)
	for k: int in 60:
		scene.p1_override = input if k == 2 else 0
		scene.p2_override = FI.LEAD if late >= 0 and k == 2 + late else 0
		await physics_frame
		await process_frame
		var now: Vector3 = a.to_local(glove.global_position)
		res["jump"] = maxf(float(res["jump"]), now.distance_to(was))
		was = now
		if not (scene._last_hit[0] as Dictionary).is_empty() and bool(scene._last_hit[0].get("absorbed", false)):
			res["absorbed"] = true
		if bool(res["landed"]) and not res.has("drawn"): # (the picture is a tick behind the fight here: this one shows the hit)
			res["drawn"] = true
			res["gap"] = minf(float(res["gap"]), Reach.gap_cm(a, d, "glove", side, int(MoveDB.get_move(move_id)["zone"])))
		if not bool(res["landed"]) and not (scene._last_hit[1] as Dictionary).is_empty():
			res["landed"] = true
			res["gap"] = Reach.gap_cm(a, d, "glove", side, int(MoveDB.get_move(move_id)["zone"]))
	return res


func _init() -> void:
	scene = (load("res://world/DebugArena.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	for i: int in 4:
		await physics_frame
	for s: Array in [["cross", FI.REAR], ["lead hook", FI.LEAD | FI.MOD_HOOK], ["rear hook", FI.REAR | FI.MOD_HOOK],
			["rear uppercut", FI.REAR | FI.MOD_CLOSE], ["body cross", FI.REAR | FI.MOD_BODY]]:
		var through: int = 0
		var worst: float = -99.0
		var jump: float = 0.0
		var calm: float = 0.0
		for dist: int in [740, 820, 900]:
			calm = maxf(calm, float((await _throw(int(s[1]), dist, -1))["jump"]))
			for late: int in range(0, 9, 2):
				var r: Dictionary = await _throw(int(s[1]), dist, late)
				if bool(r["absorbed"]) and bool(r["landed"]):
					through += 1
					worst = maxf(worst, float(r["gap"]))
					jump = maxf(jump, float(r["jump"]))
		_check(through > 0, "%-13s goes through a jab sometimes (%d of 15)" % [s[0], through])
		_check(worst <= TOUCH_CM, "%-13s ...and the glove is on him when it counts (worst %.1f cm)" % [s[0], worst])
		_check(jump <= calm + JUMP_EXTRA_M, "%-13s ...without snapping (%.2f m in a frame, %.2f in peace)" % [s[0], jump, calm])
		var hurt: Dictionary = await _throw(int(s[1]), 820, -1, 1000)
		_check(bool(hurt["landed"]) and float(hurt["gap"]) <= TOUCH_CM, "%-13s thrown hurt still touches (%.1f cm)" % [s[0], float(hurt["gap"])])

	# On a knee and hit there: he gets up still hurt, and the rig still says so.
	await _setup(1200)
	var ups: Array[int] = [0]
	scene._rigs[1].recovered.connect(func(_i: int) -> void: ups[0] += 1)
	var f: Object = scene.sim.fighter(1)
	f.kd_timer = 30
	f.kd_kind = 1
	f.hurt = 200
	f.hurt_sev = 800
	for k: int in 60:
		await physics_frame
		await process_frame
	_check(ups[0] == 1, "getting up while still hurt sends recovered once (%d)" % ups[0])
	print("%d / %d brawling checks passed" % [checks - fails, checks])
	quit(1 if fails > 0 else 0)
