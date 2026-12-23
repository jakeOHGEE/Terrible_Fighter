## Losing his balance and getting it back, as it looks (the rules are in the sim scenarios): he leans the way he was hit,
## the trunk swings back over the hips, the arms come out, the feet step, and he ends up back in his stance. No foot
## slides on the canvas, no legs cross, no joint jumps. A light one is small, a bad one is big.
## Run: godot --headless --fixed-fps 60 --path . -s res://test/check_balance.gd
extends SceneTree

const FI := preload("res://sim/FightInput.gd")
const Cfg := preload("res://sim/FightConfig.gd")

const SLIDE_MAX: float = 0.006   # m a planted foot may move in a frame (it rolls on the ball of the foot)
const KNEE_JUMP: float = 24.0    # deg a knee may bend or stretch in a frame...
const ELBOW_JUMP: float = 0.16  # m an elbow may (his own space): it never flips round
const HAND_JUMP: float = 0.16    # m a hand may move (his own space) in a frame: about 10 m/s

var scene: Node
var rig: Node3D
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
	for i in 6:
		await process_frame
	rig = scene._rigs[1]
	var rocked: Dictionary = {"stun": 1000, "hp_legs": 900}
	var worn: Dictionary = {"stun": 600}
	var hook_l: int = FI.LEAD | FI.MOD_HOOK
	var hook_r: int = FI.REAR | FI.MOD_HOOK

	# [name, strike, distance, P2's state, buttons P2 holds, moved to (y mm)]
	var light: Dictionary = await _lose("push-off (light)", FI.PUSH_OFF_CHORD, 750, {})
	var head: Dictionary = await _lose("right head kick (light)", FI.KICK_REAR | FI.MOD_HOOK, 1000, {})
	var mid: Dictionary = await _lose("left hook (medium)", hook_l, 750, worn)
	var left: Dictionary = await _lose("left hook (bad)", hook_l, 750, rocked)
	var right: Dictionary = await _lose("right hook (bad)", hook_r, 750, rocked)
	var upper: Dictionary = await _lose("right uppercut (bad)", FI.REAR | FI.MOD_CLOSE, 750, rocked)
	var fence: Dictionary = await _lose("off the fence", FI.TEEP_CHORD, 1450, {}, 0, -2700, 14)
	var guard: Dictionary = await _lose("off the fence, guarding", FI.TEEP_CHORD, 1450, {}, FI.BLOCK, -2700, 14)
	var all: Array[Dictionary] = [light, head, mid, left, right, upper, guard, fence]
	for r: Dictionary in all:
		_check(int(r["sev"]) > 0 and not bool(r["down"]), "%s: off balance, and stays up" % r["name"])
		_check(float(r["lean"]) > 0.02, "%s: leans the way he was hit (%.0f cm)" % [r["name"], float(r["lean"]) * 100.0])
		_check(int(r["steps"]) >= 1 and int(r["steps"]) <= 12, "%s: steps to get under himself (%d)" % [r["name"], int(r["steps"])])
		_check(float(r["slide"]) <= SLIDE_MAX, "%s: planted feet stay put (%.1f mm in a frame at most, frame %d)" % [r["name"], float(r["slide"]) * 1000.0, int(r["slide_at"])])
		_check(float(r["width"]) > 0.05, "%s: the feet never cross (%.0f cm apart at least)" % [r["name"], float(r["width"]) * 100.0])
		_check(float(r["knee"]) <= KNEE_JUMP, "%s: no knee jumps (%.0f deg in a frame at most, frame %d)" % [r["name"], float(r["knee"]), int(r["knee_at"])])
		_check(float(r["hand"]) <= HAND_JUMP, "%s: no hand jumps (%.0f cm in a frame at most, frame %d)" % [r["name"], float(r["hand"]) * 100.0, int(r["hand_at"])])
		_check(float(r["feet_end"]) < 0.1 and float(r["hands_end"]) < 0.1 and float(r["trunk_end"]) < 0.05,
			"%s: ends in his stance (feet %.0f cm, hands %.0f cm, trunk %.0f cm off)" % [r["name"], float(r["feet_end"]) * 100.0, float(r["hands_end"]) * 100.0, float(r["trunk_end"]) * 100.0])
	for r: Dictionary in all:
		_check(float(r["elbow"]) <= ELBOW_JUMP, "%s: no elbow flips (%.0f cm in a frame at most, frame %d)" % [r["name"], float(r["elbow"]) * 100.0, int(r["elbow_at"])])
	for r: Dictionary in [left, right, upper]:
		_check(int(r["steps"]) >= 2, "%s: more than one step (%d)" % [r["name"], int(r["steps"])])
		_check(float(r["arms"]) > 0.25, "%s: his arms come out for balance (%.0f cm)" % [r["name"], float(r["arms"]) * 100.0])
		_check(float(r["back"]) < -0.05, "%s: the trunk swings back over the hips (%.0f cm past)" % [r["name"], -float(r["back"]) * 100.0])
		_check(float(r["stance"]) > float(r["stance0"]) + 0.2, "%s: a wider stance (%.0f cm, was %.0f)" % [r["name"], float(r["stance"]) * 100.0, float(r["stance0"]) * 100.0])
	_check((left["at"] as Vector3).x * (right["at"] as Vector3).x < 0.0, "left and right hooks take him opposite ways")
	_check(float(light["lean"]) < float(right["lean"]) * 0.75 and int(light["frames"]) < int(right["frames"]), "a shove is a check step next to a bad one")
	_check(float(guard["late"]) < float(fence["late"]) * 0.6, "guarding, his hands stay nearer home")
	_check((left["at"] as Vector3).length() > 0.25, "a bad one carries him across the canvas (%.0f cm)" % ((left["at"] as Vector3).length() * 100.0))

	scene.reduced_motion = true
	var calm: Dictionary = await _lose("right hook (bad), reduced motion", hook_r, 750, rocked)
	scene.reduced_motion = false
	_check(float(calm["lean"]) < float(right["lean"]) * 0.85 and float(calm["arms"]) < float(right["arms"]), "reduced motion: smaller")

	print("%d / %d balance checks passed" % [checks - fails, checks])
	quit(1 if fails > 0 else 0)


## A strike lands on P2 and he is followed until well after he has his balance back.
func _lose(n: String, strike: int, distance: int, state: Dictionary, holds: int = 0, back: int = 0, walk: int = 0) -> Dictionary:
	scene._restart()
	scene.ai_mode = 0
	scene.p1_override = 0
	scene.p2_override = 0
	var a: Object = scene.sim.fighter(0)
	var d: Object = scene.sim.fighter(1)
	a.pos_x = 0
	d.pos_x = 0
	a.pos_y = distance / 2 + back
	d.pos_y = -distance / 2 + back
	scene._snap_fighters()
	for k in 30:
		await process_frame
	for key: String in state:
		d.set(key, state[key])
	var body: Node3D = rig._body
	var out: Dictionary = {"name": n, "sev": 0, "frames": 0, "down": false, "lean": 0.0, "back": 0.0, "steps": 0, "slide": 0.0, "slide_at": 0, "width": 9.0,
		"knee": 0.0, "knee_at": 0, "hand": 0.0, "hand_at": 0, "elbow": 0.0, "elbow_at": 0, "arms": 0.0, "late": 0.0, "stance": 0.0, "at": Vector3.ZERO, "feet_end": 9.0, "hands_end": 9.0, "trunk_end": 9.0}
	var hands0: Array[Vector3] = [_hand("lead"), _hand("rear")]
	var feet0: Array[Vector3] = [_foot("lead"), _foot("rear")]
	var trunk0: Vector3 = _trunk()
	out["stance0"] = (feet0[1] - feet0[0]).length()
	if walk > 0:
		scene.p1_override = FI.MOVE_FWD
		for k in walk:
			await process_frame
	scene.p1_override = strike
	await process_frame
	scene.p1_override = 0
	for k in 60:
		await process_frame
		if d.off_bal > 0:
			break
	out["sev"] = d.off_sev
	out["frames"] = d.off_total
	if d.off_bal == 0:
		scene.p1_override = 0
		return out
	scene.p2_override = holds
	var way: Vector3 = Vector3(d.off_x, 0, d.off_y).normalized()
	var start: Vector3 = rig.global_position
	var stepping: Dictionary = {"lead": false, "rear": false}
	var planted: Dictionary = {}
	var knees: Dictionary = {}
	var hands: Dictionary = {}
	var elbows: Dictionary = {}
	var total: int = d.off_total
	var k: int = 0
	var after: int = 0
	while after < 45 and k < 300:
		await process_frame
		k += 1
		if d.off_bal == 0:
			after += 1
			scene.p2_override = 0
		out["down"] = bool(out["down"]) or d.kd_timer > 0 or rig._ragdoll != null
		if bool(out["down"]):
			break
		if d.off_bal > 0 and int(d.off_total) != total: # (the fence puts him off balance again, another way)
			total = d.off_total
			way = Vector3(d.off_x, 0, d.off_y).normalized()
			out["sev"] = d.off_sev
			out["frames"] = total
		# The trunk over the hips, along the way he is going (past them the other way: "back").
		var lean: float = (body.global_transform.basis * (_trunk() - trunk0)).dot(way)
		out["lean"] = maxf(float(out["lean"]), lean)
		if k > total / 4 and after == 0:
			out["back"] = minf(float(out["back"]), lean)
		for i: int in 2:
			var side: String = ["lead", "rear"][i]
			var up: bool = float(rig._feet[side]["t"]) >= 0.0
			if up and not bool(stepping[side]):
				out["steps"] += 1
			stepping[side] = up
			var at: Vector3 = body.to_global((rig.ik_debug[side + "_leg"] as Array)[2]) # the foot as drawn
			# (A hard shove is faster than any step: there the feet skid, as they always have.)
			if not up and planted.has(side) and not rig._shoved:
				var slid: float = Vector2(at.x - (planted[side] as Vector3).x, at.z - (planted[side] as Vector3).z).length()
				if slid > float(out["slide"]):
					out["slide"] = slid
					out["slide_at"] = k
			if up:
				planted.erase(side)
			elif rig._shoved:
				planted.erase(side)
			else:
				planted[side] = at
			var leg: Array = rig.ik_debug[side + "_leg"]
			var bend: float = rad_to_deg(((leg[0] as Vector3) - leg[1]).angle_to((leg[2] as Vector3) - leg[1]))
			if knees.has(side) and absf(bend - float(knees[side])) > float(out["knee"]):
				out["knee"] = absf(bend - float(knees[side]))
				out["knee_at"] = k
			knees[side] = bend
			var hand: Vector3 = _hand(side)
			if hands.has(side) and hand.distance_to(hands[side]) > float(out["hand"]):
				out["hand"] = hand.distance_to(hands[side])
				out["hand_at"] = k
			hands[side] = hand
			var elbow: Vector3 = (rig.ik_debug[side + "_arm"] as Array)[1]
			if elbows.has(side) and elbow.distance_to(elbows[side]) > float(out["elbow"]):
				out["elbow"] = elbow.distance_to(elbows[side])
				out["elbow_at"] = k
			elbows[side] = elbow
			if after == 0:
				out["arms"] = maxf(float(out["arms"]), hand.distance_to(hands0[i]))
		if d.off_bal * 2 < total and after == 0: # by now a man who wants his guard has it
			out["late"] = maxf(float(out["late"]), rig._sway.arms)
		var apart: Vector3 = _foot("rear") - _foot("lead")
		out["width"] = minf(float(out["width"]), apart.x)
		if after == 0:
			out["stance"] = maxf(float(out["stance"]), apart.length())
	out["at"] = rig.global_position - start
	out["hands_end"] = maxf(_hand("lead").distance_to(hands0[0]), _hand("rear").distance_to(hands0[1]))
	out["feet_end"] = maxf(_foot("lead").distance_to(feet0[0]), _foot("rear").distance_to(feet0[1]))
	out["trunk_end"] = _trunk().distance_to(trunk0)
	print("    %-34s sev %4d  %3d frames  lean %4.1f cm, back %5.1f cm  arms %3.0f cm  steps %d  stance %3.0f cm  carried %3.0f cm" % [n, int(out["sev"]), int(out["frames"]),
		float(out["lean"]) * 100.0, float(out["back"]) * 100.0, float(out["arms"]) * 100.0, int(out["steps"]), float(out["stance"]) * 100.0, (out["at"] as Vector3).length() * 100.0])
	return out


## Where the shoulders are over the hips (his own space, level).
func _trunk() -> Vector3:
	var pivot: Node3D = rig._pivot
	var up: Vector3 = pivot.transform.basis.y * 0.5
	return Vector3(up.x, 0.0, up.z)


func _hand(side: String) -> Vector3:
	return (rig.ik_debug[side + "_arm"] as Array)[2]


func _foot(side: String) -> Vector3:
	var p: Vector3 = rig._body.to_local(rig._foot_world(side))
	return Vector3(p.x, 0.0, p.z)
