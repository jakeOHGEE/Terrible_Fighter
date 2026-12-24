extends SceneTree
## Board item 54, as drawn: a strike from planted feet leaves him where he stands, one thrown walking in takes the feet along with the
## body, and no two low kicks look the same (but the same fight always looks the same).
## Run: godot --headless --fixed-fps 60 --path . -s res://test/check_planted_strikes.gd
const FI := preload("res://sim/FightInput.gd")
const MoveDB := preload("res://sim/MoveDB.gd")
const Reach := preload("res://test/check_reach.gd")
const STRIKES: Array = [["jab", FI.LEAD], ["cross", FI.REAR], ["left hook", FI.LEAD | FI.MOD_HOOK], ["right hook", FI.REAR | FI.MOD_HOOK],
	["left uppercut", FI.LEAD | FI.MOD_CLOSE], ["right uppercut", FI.REAR | FI.MOD_CLOSE], ["left low kick", FI.KICK_LEAD], ["right low kick", FI.KICK_REAR],
	["left body kick", FI.KICK_LEAD | FI.MOD_BODY], ["right body kick", FI.KICK_REAR | FI.MOD_BODY], ["left head kick", FI.KICK_LEAD | FI.MOD_HOOK],
	["right head kick", FI.KICK_REAR | FI.MOD_HOOK], ["left teep", FI.TEEP_CHORD], ["right teep", FI.REAR_TEEP_CHORD]]
const FOOT_STAYS: float = 14.0   # cm the foot he stands on may turn and settle
const FOOT_JUMP: float = 6.5     # cm in a frame
const FOOT_LAGS: float = 12.0    # cm the standing foot of a gliding teep may fall behind the hips from lift to landing

var scene: Node
var checks: int = 0
var fails: int = 0


func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		fails += 1
	print("  %s  %s" % ["PASS" if ok else "FAIL", what])


func _set_up(dist: int, settle: int = 14) -> void:
	scene._restart()
	scene.ai_mode = 0
	scene.p1_override = 0
	scene.p2_override = 0
	for i: int in 2:
		scene.sim.fighter(i).pos_x = 0
		scene.sim.fighter(i).pos_y = dist / 2 * (1 if i == 0 else -1)
	scene._snap_fighters()
	for k: int in settle:
		await process_frame


func _foot(side: String) -> Vector3:
	var p: Vector3 = (scene._rigs[0]._parts[side + "_foot"] as Node3D).global_position
	return Vector3(p.x, 0.0, p.z)


func _init() -> void:
	scene = (load("res://world/DebugArena.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	for i: int in 6:
		await process_frame
	if scene.menu_open:
		scene.start_fight()
		for i: int in 40:
			await process_frame
	print("Standing still:")
	for s: Array in STRIKES:
		await _planted(s)
	print("Walking in, the push kick glides:")
	for s: Array in [STRIKES[12], STRIKES[13]]:
		await _glides(s)
	print("Low kicks one after the other:")
	for s: Array in [STRIKES[7], STRIKES[6]]:
		await _variety(s)
	print("%d / %d planted strike checks passed" % [checks - fails, checks])
	quit(1 if fails > 0 else 0)


func _planted(s: Array) -> void:
	var id: int = FI.strike_from(s[1], s[1])
	var m: Dictionary = MoveDB.get_move(id)
	await _set_up(int(m["range_mm"]) + int(m["lunge_mm"]) - 60)
	var f: Object = scene.sim.fighter(0)
	var y0: int = f.pos_y
	var kicks: String = "lead" if int(m["limb"]) == MoveDB.LIMB_LEAD_LEG else "rear" if bool(m["kick"]) else ""
	var from: Dictionary = {"lead": _foot("lead"), "rear": _foot("rear")}
	var was: Dictionary = from.duplicate()
	var strays: float = 0.0
	var jumps: float = 0.0
	var root_most: int = 0
	var hit: bool = false
	for k: int in 55:
		scene.p1_override = int(s[1]) if k < 3 else 0
		await process_frame
		hit = hit or f.move_connected == 1
		root_most = maxi(root_most, absi(f.pos_y - y0))
		for side: String in ["lead", "rear"]:
			var at: Vector3 = _foot(side)
			if side != kicks:
				jumps = maxf(jumps, at.distance_to(was[side]) * 100.0)
				# (The back foot of a punch is dragged up on its toes behind the hips; the front one holds its place.)
				if side == "lead" or kicks != "":
					strays = maxf(strays, at.distance_to(from[side]) * 100.0)
			was[side] = at
	_check(hit and root_most == 0 and strays < FOOT_STAYS and jumps < FOOT_JUMP,
		"%-15s lands, he stays put (moved %d mm, standing foot %.1f cm, quickest %.1f cm a frame)" % [s[0], root_most, strays, jumps])


func _glides(s: Array) -> void:
	var id: int = FI.strike_from(s[1], s[1])
	await _set_up(1700)
	for k: int in 14:
		scene.p1_override = FI.MOVE_FWD
		await process_frame
	var f: Object = scene.sim.fighter(0)
	var stand: String = "rear" if s[1] == FI.TEEP_CHORD else "lead"
	var y0: int = f.pos_y
	var foot0: Vector3 = _foot(stand)
	var was: Vector3 = foot0
	var jump: float = 0.0
	var hit_man: float = 0.0
	var hit_foot: float = 0.0
	for k: int in 40:
		scene.p1_override = int(s[1]) if k < 3 else 0
		await process_frame
		var at: Vector3 = _foot(stand)
		jump = maxf(jump, at.distance_to(was) * 100.0)
		was = at
		if f.move_hit_done == 1 and hit_man == 0.0:
			hit_man = (y0 - f.pos_y) / 10.0
			hit_foot = foot0.distance_to(at) * 100.0
	_check(hit_man > 18.0 and hit_foot > hit_man - FOOT_LAGS and jump < 11.0,
		"%-10s lands %.0f cm further on, its standing foot has come %.0f cm with him (quickest %.1f cm a frame)" % [s[0], hit_man, hit_foot, jump])


## Six of the same, stationary. What each looks like as the knee is up and as it lands.
func _six(s: Array) -> Array:
	var out: Array = []
	await _set_up(960, 30)
	scene._rigs[0]._strike_n = 0
	var f: Object = scene.sim.fighter(0)
	var id: int = FI.strike_from(s[1], s[1])
	var side: String = "rear" if s[1] == FI.KICK_REAR else "lead"
	for n: int in 6:
		scene.sim.fighter(1).pos_y = f.pos_y - 960
		scene.sim.fighter(1).hp_legs = 1000
		var look: Array = [null, null, 99.0]
		for k: int in 62:
			scene.p1_override = int(s[1]) if k < 3 else 0
			await process_frame
			var leg: Array = scene._rigs[0].ik_debug[side + "_leg"]
			var rot: Vector3 = (scene._rigs[0]._pivot as Node3D).rotation
			if f.move_id == id and f.move_frame == 8 and look[0] == null:
				look[0] = [leg[2], rot]
				look.append((scene._rigs[0]._low_style as Dictionary).duplicate())
			if f.move_id == id and f.move_hit_done == 1 and look[1] == null:
				look[1] = [leg[2], rot]
			if f.move_id == id and f.move_hit_done == 1:
				look[2] = minf(look[2], Reach.gap_cm(scene._rigs[0], scene._rigs[1], "shin", side, MoveDB.ZONE_LEGS))
		out.append(look)
	return out


func _variety(s: Array) -> void:
	var a: Array = await _six(s)
	var b: Array = await _six(s)
	var all_land: bool = true
	var foot: float = 0.0
	var trunk: float = 0.0
	var nearest: float = 99.0
	var same: bool = true
	var worst: float = -99.0
	for i: int in a.size():
		if a[i][0] == null or a[i][1] == null or b[i][0] == null or b[i][1] == null:
			all_land = false
			continue
		worst = maxf(worst, a[i][2])
		same = same and not (a[i][3] as Dictionary).is_empty() and a[i][3] == b[i][3]
		for j: int in i:
			if a[j][0] == null or a[j][1] == null:
				continue
			var df: float = (a[i][0][0] as Vector3).distance_to(a[j][0][0]) * 100.0
			var dt: float = rad_to_deg((a[i][1][1] as Vector3).distance_to(a[j][1][1]))
			foot = maxf(foot, df)
			trunk = maxf(trunk, dt)
			nearest = minf(nearest, df + dt)
	_check(all_land and worst < 3.0, "%s: all six land, the shin on the leg each time (worst %.1f cm)" % [s[0], worst])
	_check(foot > 4.0 and foot < 22.0 and trunk > 4.0 and trunk < 20.0 and nearest > 0.8,
		"%s: they differ, within the technique (foot up to %.1f cm, trunk %.1f deg, the two most alike %.1f)" % [s[0], foot, trunk, nearest])
	_check(same, "%s: the same six again are thrown the same six ways" % s[0]) # (as drawn they differ by his breathing)