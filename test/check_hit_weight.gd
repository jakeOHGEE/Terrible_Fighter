## Punch reactions: a heavy shot moves him more than a light one, and more of it goes into his trunk and
## legs; a head shot reaches the head first, then the shoulders, then the knees; it turns him the way it
## came from; none of it touches the sim (damage, balance, position).
## Works at any render rate: godot --headless --fixed-fps 60 --path . -s res://test/check_hit_weight.gd
extends SceneTree

const MoveDB := preload("res://sim/MoveDB.gd")

var scene: Node
var rig: Node3D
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


## Lands a shot on the rig alone and follows it for 0.9 s.
func _shot(zone: int, damage: int, move: int, counter: bool = false, blocked: bool = false) -> Dictionary:
	scene._restart()
	await _frames(20)
	var head: Node3D = rig.get("_head_pivot")
	var pivot: Node3D = rig.get("_pivot")
	var out: Dictionary = {"head": 0.0, "trunk": 0.0, "dip": 0.0, "head_t": 0.0, "trunk_t": 0.0, "dip_t": 0.0, "yaw": 0.0, "head_yaw": 0.0, "pitch": 0.0, "end": 0.0}
	var t: float = 0.0
	rig.on_hit(zone, damage, move, counter, blocked)
	while t < 0.9:
		var had: Vector3 = rig.get("_spr_head")
		await process_frame
		t += root.get_process_delta_time()
		var h: Vector3 = rig.get("_spr_head")
		var r: Vector3 = rig.get("_spr_rot")
		var o: Vector3 = rig.get("_spr_off")
		if not (h.is_finite() and r.is_finite() and o.is_finite()):
			out["bad"] = true
		if h.length() > float(out["head"]):
			out["head"] = h.length(); out["head_t"] = t; out["head_yaw"] = h.y
		if r.length() > float(out["trunk"]):
			out["trunk"] = r.length(); out["trunk_t"] = t; out["yaw"] = r.y; out["pitch"] = r.x
		if -o.y > float(out["dip"]):
			out["dip"] = -o.y; out["dip_t"] = t
		out["end"] = maxf(r.length(), h.length())
		out["jump"] = maxf(float(out.get("jump", 0.0)), (h - had).length())
	out["heads"] = head.global_position
	out["hips"] = pivot.position
	return out


## What the sim knows about both men.
func _fight() -> Array:
	var out: Array = [scene.sim.state.rng_state]
	for i: int in 2:
		var f: Object = scene.sim.fighter(i)
		for p: Dictionary in f.get_property_list():
			if int(p["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE:
				var v: Variant = f.get(p["name"])
				out.append(v if v is int or v is bool else str(v))
	return out


func _say(n: String, d: Dictionary) -> void:
	print("    %-22s head %4.1f deg at %.2f s, trunk %4.1f deg at %.2f s, knees dip %4.1f cm at %.2f s, left after 0.9 s %.1f deg" % [n,
		rad_to_deg(d["head"]), d["head_t"], rad_to_deg(d["trunk"]), d["trunk_t"], float(d["dip"]) * 100.0, d["dip_t"], rad_to_deg(d["end"])])


func _init() -> void:
	scene = (load("res://world/DebugArena.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	await _frames(3)
	scene.ai_mode = 0
	rig = scene._rigs[1]

	var jab: Dictionary = await _shot(MoveDB.ZONE_HEAD, 45, MoveDB.JAB)
	var cross: Dictionary = await _shot(MoveDB.ZONE_HEAD, 85, MoveDB.CROSS)
	var lhook: Dictionary = await _shot(MoveDB.ZONE_HEAD, 105, MoveDB.LEAD_HOOK)
	var rhook: Dictionary = await _shot(MoveDB.ZONE_HEAD, 115, MoveDB.REAR_HOOK)
	var upper: Dictionary = await _shot(MoveDB.ZONE_HEAD, 110, MoveDB.REAR_UPPERCUT)
	var big: Dictionary = await _shot(MoveDB.ZONE_HEAD, 150, MoveDB.CROSS, true)
	var body_light: Dictionary = await _shot(MoveDB.ZONE_BODY, 35, MoveDB.JAB)
	var body: Dictionary = await _shot(MoveDB.ZONE_BODY, 90, MoveDB.CROSS)
	var block: Dictionary = await _shot(MoveDB.ZONE_HEAD, 60, MoveDB.CROSS, false, true)
	for row: Array in [["jab", jab], ["cross", cross], ["lead hook", lhook], ["rear hook", rhook], ["rear uppercut", upper],
			["counter cross", big], ["body, light", body_light], ["body, hard", body], ["blocked cross", block]]:
		_say(row[0], row[1])

	_check(float(jab["head"]) > deg_to_rad(6.0), "a jab still snaps the head")
	_check(float(cross["head"]) > float(jab["head"]) * 1.5 and float(rhook["head"]) > float(jab["head"]) * 1.7, "heavier punches move the head further")
	_check(float(cross["trunk"]) / float(cross["head"]) > float(jab["trunk"]) / float(jab["head"]) * 1.25, "more of a cross than of a jab goes into the trunk")
	_check(float(jab["dip"]) < 0.015 and float(rhook["dip"]) > 0.03, "a hook reaches his knees, a jab doesn't")
	_check(float(cross["trunk_t"]) > float(cross["head_t"]) + 0.015 and float(rhook["dip_t"]) > float(rhook["head_t"]) + 0.03, "head first, then the shoulders, then the knees")
	_check(float(lhook["head_yaw"]) * float(rhook["head_yaw"]) < 0.0 and float(lhook["yaw"]) * float(rhook["yaw"]) < 0.0, "left and right hooks turn him opposite ways")
	_check(float(upper["head"]) > 0.3 and absf(float(upper["head_yaw"])) < 0.12, "an uppercut drives the head up, not round")
	_check(float(cross["pitch"]) > 0.0 and float(body["pitch"]) < 0.0, "a head shot rocks him back, a body shot folds him forward")
	_check(float(body["trunk"]) > float(body_light["trunk"]) * 2.5, "a hard body shot folds him far more than a light one")
	_check(float(block["head"]) < float(cross["head"]) * 0.5 and float(block["trunk"]) > 0.01, "a blocked shot rocks him, it doesn't snap his head")
	_check(float(big["trunk"]) <= 0.91 and float(big["head"]) <= 1.11 and float(big["dip"]) < 0.2, "even the biggest counter stays within what a neck and back can do")
	var settled: bool = true
	for d: Dictionary in [jab, cross, lhook, rhook, upper, body_light, body, block]:
		settled = settled and float(d["end"]) < 0.09 and not d.has("bad")
	_check(settled, "he's back in his stance within a second")

	# From the side: the same cross rocks him away from where it came from.
	scene._restart()
	await _frames(20)
	var opp: Node3D = rig.get("opponent")
	var at: Vector3 = opp.global_position
	var right: Vector3 = rig.global_transform.basis.x.normalized()
	opp.global_position = rig.global_position + right * 0.9
	var before: Array = _fight()
	rig.on_hit(MoveDB.ZONE_HEAD, 85, MoveDB.CROSS, false, false)
	var after: Array = _fight()
	opp.global_position = at
	var v: Vector3 = rig.get("_spr_head_v")
	var head_goes: Vector3 = v.cross(Vector3.UP) # which way the top of the head is thrown, in his own space
	_check(head_goes.x < -3.0 and absf(head_goes.z) < absf(head_goes.x), "a shot from his right throws his head to the left (%.1f, %.1f)" % [head_goes.x, head_goes.z])

	scene._restart()
	await _frames(3)
	_check(before == after and (rig.get("_jolts") as Array).is_empty(), "the fight itself is untouched, and a restart clears it all")
	print("%d / %d hit weight checks passed" % [checks - fails, checks])
	quit(1 if fails > 0 else 0)
