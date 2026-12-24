## How a man goes down and what the other one does about it (AGENT_NOTES "Going down"), in the real scene: how long it takes,
## that follow-up punches touch him where he is by then, what they cost him, and that the one left standing finishes, looks,
## turns round and walks without a snap, a slide or a jump.
## Run: godot --headless --fixed-fps 60 --path . -s res://test/check_fall.gd
## Parts (independent): env FALL_PART = ko | ko_after | ko_far | kd | kd_after | kd_fence. FALL_TRACE=1 prints each case.
extends SceneTree

const Cfg := preload("res://sim/FightConfig.gd")
const FightInput := preload("res://sim/FightInput.gd")
const MoveDB := preload("res://sim/MoveDB.gd")

const J: int = FightInput.LEAD
const C: int = FightInput.REAR
const LH: int = FightInput.LEAD | FightInput.MOD_HOOK
const RH: int = FightInput.REAR | FightInput.MOD_HOOK
const COMBOS: Array = [[C], [J, C], [C, LH], [LH, RH], [LH], [J]]
const AFTER: Array = [[LH, C, LH], [J, C, J], [C, LH, C]]
const DIST: Array = [840, 880, 920, 1000]
const KICKS: Array = [FightInput.KICK_REAR | FightInput.MOD_HOOK, FightInput.KICK_LEAD | FightInput.MOD_HOOK] # (from long range)
const KICK_DIST: Array = [1040, 1100, 1160]

const DOWN_AT: float = 0.62       # m: his head is lower than this = he is on the canvas, or as good as
const KO_FALL: Vector2 = Vector2(0.55, 1.15) # s from the end of the impact freeze (it was 0.45 before)
const KD_FALL: Vector2 = Vector2(0.55, 1.15)
const TURN_MOST: float = 330.0    # deg/s the standing man turns at the most (it was over 400 from one moment to the next)
const TURN_JERK: float = 4.5      # deg his turning changes by from one frame to the next
const JUMP: float = 0.055         # m his hips move in one frame at the most
const AGREE: float = 0.8          # share of the punches that cost him something that are seen to touch him
const MORE: float = 1.4           # punches a fall that land after a knockout

var scene: Node
var fails: int = 0
var checks: int = 0


func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		fails += 1
	print("  %s  %s" % ["PASS" if ok else "FAIL", what])


func _init() -> void:
	scene = (load("res://world/DebugArena.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	for i: int in 4:
		await process_frame
	scene.ai_mode = 0
	scene.menu_open = false
	var only: String = OS.get_environment("FALL_PART")
	for part: String in ["ko", "ko_after", "ko_far", "kd", "kd_after", "kd_fence"]:
		if only == "" or only == part:
			print(part)
			await _part(part)
	print("%d / %d fall checks passed" % [checks - fails, checks])
	quit(1 if fails > 0 else 0)


func _part(part: String) -> void:
	var ko: bool = part.begins_with("ko")
	var then: bool = part.ends_with("after")
	var rows: Array = []
	var n: int = 0
	while rows.size() < 9 and n < 30:
		var r: Dictionary = await _case(n, ko, then or part.ends_with("far"), part.ends_with("fence"), part.ends_with("far"))
		n += 1
		if r.is_empty():
			continue
		rows.append(r)
		if OS.get_environment("FALL_TRACE") != "":
			print("    ", r)
	_check(rows.size() == 9, "%d falls to look at" % rows.size())
	var window: Vector2 = KO_FALL if ko else KD_FALL
	var falls: Array = rows.map(func(r: Dictionary) -> float: return r["down"])
	falls.sort()
	var middle: float = falls[falls.size() / 2]
	_check(middle > window.x and middle < window.y, "he takes %.2f s to go down (%.2f to %.2f)" % [middle, falls[0], falls[-1]])
	_check(float(falls[-1]) < window.y + 0.35, "nobody hangs in the air")
	_check(rows.all(func(r: Dictionary) -> bool: return bool(r["same"])), "the result is what it was when the shot landed")
	if then:
		var costs: int = 0
		var seen: int = 0
		var threw: int = 0
		for r: Dictionary in rows:
			costs += int(r["n"])
			seen += int(r["seen"])
			threw += 1 if int(r["n"]) > 0 else 0
		_check(threw >= 7, "there is time for more: %d of %d" % [threw, rows.size()])
		if ko: # (the last one is often pulled: he is on the canvas by then. check_after_ko has those that go into the air)
			_check(float(seen) >= MORE * float(rows.size()), "%d of the %d after it touch him on his way down" % [seen, costs])
		else:
			_check(float(seen) >= AGREE * float(costs), "%d of the %d that count are seen to touch him" % [seen, costs])
	if ko:
		_check(rows.all(func(r: Dictionary) -> bool: return int(r["cost"]) == 0), "and nothing thrown after it costs anybody anything")
		return
	_check(rows.all(func(r: Dictionary) -> bool: return int(r["cost"]) <= Cfg.KD_CHIP_MAX and (then or int(r["cost"]) == 0)), "what it costs him: %s" % [rows.map(func(r: Dictionary) -> int: return r["cost"])])
	var first: Array = rows.map(func(r: Dictionary) -> float: return snappedf(float(r["walk"]), 0.01))
	var ways: Dictionary = {}
	for w: float in first:
		ways[w] = true
	_check(first.min() > 0.4 and first.max() < 2.0 and ways.size() >= 3, "he sets off when he has seen it, not always the same: %s s" % [first])
	_check(rows.map(func(r: Dictionary) -> float: return r["yaw"]).max() < TURN_MOST, "he turns round, he doesn't snap round (%.0f deg/s)" % rows.map(func(r: Dictionary) -> float: return r["yaw"]).max())
	_check(rows.map(func(r: Dictionary) -> float: return r["jerk"]).max() < TURN_JERK, "and gets into it and out of it (%.1f deg from frame to frame)" % rows.map(func(r: Dictionary) -> float: return r["jerk"]).max())
	_check(rows.map(func(r: Dictionary) -> float: return r["jump"]).max() < JUMP, "no jumps (%.1f cm in a frame)" % (rows.map(func(r: Dictionary) -> float: return r["jump"]).max() * 100.0))
	_check(rows.all(func(r: Dictionary) -> bool: return bool(r["on"])), "and the fight goes on")


func _case(n: int, ko: bool, then: bool, fence: bool, far: bool = false) -> Dictionary:
	for i: int in 2:
		scene._rigs[i].set_weight_class([1, 1, 0, 2][(n / 3 + i) % 4])
	scene._restart()
	var s: Object = scene.sim
	var a: Object = s.fighter(0)
	var d: Object = s.fighter(1)
	var ang: float = float(n) * 2.4
	var mid: Vector2 = Vector2(cos(ang * 1.7), sin(ang * 1.7)) * (2350.0 if fence else 0.0 if n % 3 == 0 else 700.0 if n % 3 == 1 else 1900.0)
	var way: Vector2 = Vector2(cos(ang), sin(ang)) * float(KICK_DIST[n % 3] if far else DIST[n % 4]) * 0.5
	a.pos_x = int(mid.x + way.x); a.pos_y = int(mid.y + way.y)
	d.pos_x = int(mid.x - way.x); d.pos_y = int(mid.y - way.y)
	scene.p1_override = 0
	scene.p2_override = 0
	scene._snap_fighters()
	for k: int in 20:
		await process_frame
	var todo: Array = [KICKS[n % 2]] if far else (COMBOS[n % 6] as Array).duplicate()
	var need: int = todo.size()
	if then:
		todo += AFTER[n % 3]
	var ra: Node3D = scene._rigs[0]
	var rd: Node3D = scene._rigs[1]
	var landed: int = 0
	var was: int = 0
	var t0: int = -1
	var held: int = 0
	var yaw: float = 0.0
	var turning: float = 0.0
	var at: Vector3 = Vector3.ZERO
	var hp: Array = []
	var out: Dictionary = {"n": 0, "seen": 0, "yaw": 0.0, "jerk": 0.0, "jump": 0.0, "same": true, "on": false}
	var last_n: int = -1
	for t: int in 900:
		var press: int = 0
		if not todo.is_empty() and a.buffered_move == MoveDB.NONE and (a.move_id == MoveDB.NONE or a.move_frame > 4) and scene.p1_override == 0:
			press = todo.pop_front()
		scene.p1_override = press
		if t0 < 0:
			if a.move_connected == 1 and was == 0:
				landed += 1
			was = a.move_connected if a.move_id != MoveDB.NONE else 0
			if landed >= need - 1:
				d.hp_head = 5
				d.kd_protect = 0
				a.counter_window = 60 if ko else 0 # (a counter is what turns a knockdown into a knockout)
		await process_frame
		if t0 < 0:
			if t > 160:
				return {}
			if not (s.state.winner == 0 if ko else d.kd_timer > 0):
				continue
			if d.ko_stumble > 0 or not ko and d.kd_kind != 0:
				return {} # (out on his feet, or down on a knee: check_ko_stumble and check_kneel have those)
			t0 = t
			yaw = ra._body_yaw()
			at = ra.part_node("pelvis").global_position
			hp = [d.hp_head, d.hp_body, a.hp_head, a.hp_body, d.knockdowns, s.state.winner, s.state.result]
			continue
		if s.state.hitstop > 0:
			held += 1
		var secs: float = float(t - t0 - held) / 60.0
		if not out.has("down") and rd.part_node("head").global_position.y < DOWN_AT:
			out["down"] = secs
		var now: Dictionary = ra.get("_after")
		if not now.is_empty() and bool(now["on"]) and bool(now["done"]) and int(now["n"]) != last_n:
			last_n = int(now["n"])
			out["seen"] += 1
		if s.state.after_punches > 0 and ko:
			out["n"] = s.state.after_punches
		if ko:
			if s.state.winner != 0 or s.state.result != hp[6]:
				out["same"] = false
			if t - t0 > 140:
				out["cost"] = absi(hp[0] - d.hp_head) + absi(hp[1] - d.hp_body) + absi(hp[2] - a.hp_head) + absi(hp[3] - a.hp_body)
				if not out.has("down"):
					out["down"] = 9.0
				return out
			continue
		if d.kd_timer > 0:
			if d.kd_chip[0] + d.kd_chip[1] > int(out.get("cost", 0)):
				out["n"] += 1 # (one more that counted)
			out["cost"] = d.kd_chip[0] + d.kd_chip[1]
		if s.state.winner != -1 or d.knockdowns != hp[4]:
			out["same"] = false
		if a.walk_t > 0 and not out.has("walk"):
			out["walk"] = secs
		var y: float = ra._body_yaw()
		var dv: float = rad_to_deg(wrapf(y - yaw, -PI, PI))
		var here: Vector3 = ra.part_node("pelvis").global_position
		if a.move_id == MoveDB.NONE and s.state.hitstop == 0 and secs > 0.3:
			out["yaw"] = maxf(out["yaw"], absf(dv) * 60.0)
			out["jerk"] = maxf(out["jerk"], absf(dv - turning))
			out["jump"] = maxf(out["jump"], Vector2(here.x - at.x, here.z - at.z).length())
		turning = dv
		yaw = y
		at = here
		if s.state.kd_reset == 0:
			out["on"] = s.state.winner == -1
			break
	if not out.has("down"):
		out["down"] = 9.0
	if not out.has("walk"):
		out["walk"] = 9.0
	return out
