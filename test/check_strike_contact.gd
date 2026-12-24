## What you see agrees with the sim, and strikes adapt to distance (handoff 4, phase 3).
##   1. Misses miss: every strike thrown from inside its range to 0.4 m outside it. Whenever the
##      sim does NOT count it, the striking part must stay clear of the target (gap > MISS_CM);
##      when it does, it must touch (gap <= TOUCH_CM, same rule as check_reach).
##   2. Slips: head strikes into a slip / duck the sim calls evaded never touch the head.
##   3. Blocks: a blocked strike lands on the guard (a glove within GUARD_CM), not through it onto
##      the head / ribs behind.
##   4. Distance: a jab from close in is short with the elbow bent, one at the end of its range is
##      straight with the hips leaning in and the front foot stepping in; a cross lifts and turns
##      the rear heel; a rear round kick turns the standing foot out.
## Run: godot --headless --fixed-fps 60 --path . -s res://test/check_strike_contact.gd
extends SceneTree

const FI := preload("res://sim/FightInput.gd")
const MoveDB := preload("res://sim/MoveDB.gd")
const Reach := preload("res://test/check_reach.gd")
const Rig := preload("res://world/FighterRig.gd")
const TOUCH_CM: float = 3.0
const MISS_CM: float = 1.0
const GUARD_CM: float = 5.0

var scene: Node
var fails: int = 0
var checks: int = 0


## CONTACT_PART=1..4 runs only that section (they don't depend on each other), 0 / unset all of them.
## Section 1 is long: parts 1, 5 and 6 do a third of it each.
func _part(n: int) -> bool:
	var only: int = int(OS.get_environment("CONTACT_PART"))
	return only == 0 or only == n


func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		fails += 1
	print("  %s  %s" % ["PASS" if ok else "FAIL", what])


func _side(move_id: int) -> String:
	var limb: int = int(MoveDB.get_move(move_id)["limb"])
	return "lead" if limb == MoveDB.LIMB_LEAD_HAND or limb == MoveDB.LIMB_LEAD_LEG else "rear"


## Sets both fighters `dist` mm apart, standing, and lets the rigs settle.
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


static func _glove_gap_to_guard(att: Node3D, dfn: Node3D, part: String, side: String) -> float:
	# Striking part's position (glove, or the lower shin / instep for kicks) to the nearest guard glove.
	var parts: Dictionary = dfn.get("_parts")
	var best: float = 99.0
	for g: String in ["lead_glove", "rear_glove"]:
		var gp: Vector3 = (parts[g] as Node3D).global_position
		var p: Vector3
		var r: float = 0.085
		if part == "glove":
			p = (att.get("_parts")[side + "_glove"] as Node3D).global_position
		else:
			var leg: Array = att.get("ik_debug")[side + "_leg"]
			var body: Node3D = att.get("_body")
			var knee: Vector3 = body.to_global(leg[1])
			var ankle: Vector3 = body.to_global(leg[2])
			var pts: PackedVector3Array = Geometry3D.get_closest_points_between_segments(
				knee.lerp(ankle, 0.33), ankle + (ankle - knee).normalized() * 0.12, gp, gp)
			p = pts[0]
			r = 0.062
		best = minf(best, (p.distance_to(gp) - r - 0.085) * 100.0)
	return best


## Throws `input` at `dist` with P2 doing `p2_input` (held, or pressed once on frame `p2_at`).
## Returns {outcome: "hit"/"blocked"/"evaded"/"miss", at_hit: gap when it counted, best: closest
## gap to the target over the active frames, guard: closest gap to a guard glove, plan: rig plan}.
func _throw(input: int, part: String, dist: int, p2_input: int = 0, p2_at: int = -1) -> Dictionary:
	await _setup(dist)
	var a: Node3D = scene._rigs[0]
	var d: Node3D = scene._rigs[1]
	var res: Dictionary = {"outcome": "miss", "at_hit": 99.0, "best": 99.0, "guard": 99.0}
	var move_id: int = MoveDB.NONE
	var events_seen: Array = []
	for k in range(1, 70):
		scene.p1_override = input if k == 2 else 0
		if p2_at < 0:
			scene.p2_override = p2_input
		else:
			scene.p2_override = p2_input if k == p2_at else 0
		await physics_frame
		await process_frame
		var f = scene.sim.fighter(0)
		var o = scene.sim.fighter(1)
		if f.move_id == MoveDB.NONE and move_id == MoveDB.NONE:
			continue
		var ended: bool = f.move_id == MoveDB.NONE
		if not ended:
			move_id = f.move_id
		var zone: int = int(MoveDB.get_move(move_id)["zone"])
		var gp: float = Reach.gap_cm(a, d, part, _side(move_id), zone)
		if not ended and MoveDB.is_active(f.move_id, f.move_frame):
			res["best"] = minf(float(res["best"]), gp)
			res["guard"] = minf(float(res["guard"]), _glove_gap_to_guard(a, d, part, _side(move_id)))
		if not res.has("decided"):
			# Judged from the defender (a big punish can drop him and cancel the strike on the
			# same frame it lands, so the attacker's move may already be gone).
			if o.hitstun > 0 or o.kd_timer > 0:
				res["outcome"] = "hit"
			elif o.blockstun > 0:
				res["outcome"] = "blocked"
			elif not ended and f.move_hit_done == 1:
				res["outcome"] = "evaded" if f.move_missed != 0 else "miss"
			if String(res["outcome"]) != "miss" or (not ended and f.move_hit_done == 1):
				res["decided"] = true
				res["at_hit"] = gp
				res["guard_at"] = _glove_gap_to_guard(a, d, part, _side(move_id))
		elif not res.has("drawn"): # (the picture is a tick behind the fight here: this one shows the hit)
			res["drawn"] = true
			res["at_hit"] = minf(float(res["at_hit"]), gp)
		if ended:
			break
	res["move"] = move_id
	return res


func _init() -> void:
	scene = (load("res://world/DebugArena.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	for i in 4:
		await physics_frame

	# ---- 1. misses miss, hits touch (defender standing still)
	print("Misses miss, hits touch:")
	for si: int in Reach.STRIKES.size():
		if not _part([1, 5, 6][si % 3]):
			continue
		var s: Array = Reach.STRIKES[si]
		var move_id: int = FI.strike_from(int(s[1]), int(s[1]))
		var m: Dictionary = MoveDB.get_move(move_id)
		var reach: int = int(m["range_mm"]) + int(m["lunge_mm"])
		var worst_miss: float = 99.0
		var worst_hit: float = -99.0
		var line: String = ""
		for dist: int in range(reach - 100, reach + 450, 50):
			var r: Dictionary = await _throw(int(s[1]), s[2], dist)
			var o: String = r["outcome"]
			if o == "hit" or o == "blocked":
				worst_hit = maxf(worst_hit, float(r["at_hit"]))
				line += " %d:H%.0f" % [dist / 10, float(r["at_hit"])]
			else:
				worst_miss = minf(worst_miss, float(r["best"]))
				line += " %d:-%.0f" % [dist / 10, float(r["best"])]
		_check(worst_hit <= TOUCH_CM and worst_miss > MISS_CM,
			"%-15s counted hits touch (worst %.1f cm), misses stay clear (closest %.1f cm)" % [s[0], worst_hit, worst_miss])
		print("        ", line)

	# ---- 2. slips and ducks: an evaded head strike never touches the head
	print("Slips:")
	var head_strikes: Array = [["jab", FI.LEAD, "glove"], ["cross", FI.REAR, "glove"],
		["lead hook", FI.LEAD | FI.MOD_HOOK, "glove"], ["rear hook", FI.REAR | FI.MOD_HOOK, "glove"],
		["lead upper", FI.LEAD | FI.MOD_CLOSE, "glove"], ["head kick", FI.KICK_REAR | FI.MOD_HOOK, "shin"],
		["high teep", FI.HIGH_TEEP_CHORD, "sole"], ["rear high teep", FI.REAR_HIGH_TEEP_CHORD, "sole"]]
	for s: Array in head_strikes if _part(2) else []:
		var move_id: int = FI.strike_from(int(s[1]), int(s[1]))
		var m: Dictionary = MoveDB.get_move(move_id)
		var dist: int = int(m["range_mm"]) + int(m["lunge_mm"]) - 120
		for ev: Array in [["slip L", FI.SLIP_LEFT], ["slip R", FI.SLIP_RIGHT], ["dip", FI.DUCK], ["lean", FI.SLIP_BACK]]:
			# Flick so the slip is at its deepest as the strike arrives.
			var at: int = 2 + int(m["windup"]) - 4
			var r: Dictionary = await _throw(int(s[1]), s[2], dist, int(ev[1]), at)
			if String(r["outcome"]) == "evaded":
				_check(float(r["best"]) > MISS_CM, "%-11s into a %-6s evaded and clear of the head (closest %.1f cm)" % [
					s[0], ev[0], float(r["best"])])
			elif String(r["outcome"]) == "hit":
				# Rock-paper-scissors punish: it must land.
				_check(float(r["at_hit"]) <= TOUCH_CM, "%-11s into a %-6s punished and touching (%.1f cm)" % [
					s[0], ev[0], float(r["at_hit"])])
			else:
				_check(false, "%-11s into a %-6s: expected evaded or punished, sim said %s" % [s[0], ev[0], r["outcome"]])

	# ---- 3. blocks land on the guard, not through it
	print("Blocks:")
	var blocked: Array = [["jab", FI.LEAD, "glove", FI.BLOCK], ["cross", FI.REAR, "glove", FI.BLOCK],
		["lead hook", FI.LEAD | FI.MOD_HOOK, "glove", FI.BLOCK], ["rear hook", FI.REAR | FI.MOD_HOOK, "glove", FI.BLOCK],
		["body jab", FI.LEAD | FI.MOD_BODY, "glove", FI.BLOCK | FI.MOD_BODY],
		["body cross", FI.REAR | FI.MOD_BODY, "glove", FI.BLOCK | FI.MOD_BODY],
		["head kick", FI.KICK_REAR | FI.MOD_HOOK, "shin", FI.BLOCK]]
	for s: Array in blocked if _part(3) else []:
		var move_id: int = FI.strike_from(int(s[1]), int(s[1]))
		var m: Dictionary = MoveDB.get_move(move_id)
		var dist: int = int(m["range_mm"]) + int(m["lunge_mm"]) - 100
		var r: Dictionary = await _throw(int(s[1]), s[2], dist, int(s[3]))
		if String(r["outcome"]) != "blocked":
			_check(false, "%-11s into the guard: expected blocked, sim said %s" % [s[0], r["outcome"]])
			continue
		# A shin is long: kicked into a high guard it lies across the forearm pressed against the
		# head, so it may brush the head by a couple of cm. A glove must not get through at all.
		var through: float = -3.0 if s[2] == "shin" else -1.0
		_check(float(r["guard_at"]) <= GUARD_CM and float(r["best"]) > through,
			"%-11s blocked: lands on the guard (%.1f cm from a glove), not on the target behind it (%.1f cm)" % [
			s[0], float(r["guard_at"]), float(r["best"])])

	# ---- 4. distance changes the strike's shape
	if not _part(4):
		_done()
		return
	await _elbows_home()
	await _straight_limbs()
	print("Distance:")
	var close: Dictionary = await _shape(FI.LEAD, 720)
	var long: Dictionary = await _shape(FI.LEAD, 945)
	# (Straight up close as well, the owner's wish: the chest waits for the arm, FighterRig._chest_waits.)
	_check(float(close["elbow"]) > 150.0 and float(long["elbow"]) > 150.0,
		"jab elbow at impact: %.0f deg close in, %.0f deg at the end of its range" % [close["elbow"], long["elbow"]])
	_check(float(long["hips_fwd"]) - float(close["hips_fwd"]) > 0.05,
		"jab hips further forward at range (%.2f m vs %.2f m)" % [long["hips_fwd"], close["hips_fwd"]])
	_check(float(long["lead_step"]) > 0.05 and float(close["lead_step"]) < 0.02,
		"front foot steps in at range (%.2f m), not up close (%.2f m)" % [long["lead_step"], close["lead_step"]])
	var cross: Dictionary = await _shape(FI.REAR, 900)
	_check(float(cross["rear_heel"]) > 0.03 and float(cross["rear_turn"]) > 0.3,
		"cross: rear heel up %.2f m and the foot turned %.2f rad" % [cross["rear_heel"], cross["rear_turn"]])
	var kick: Dictionary = await _shape(FI.KICK_REAR | FI.MOD_BODY, 1150)
	_check(float(kick["lead_turn"]) > 0.6,
		"body kick: standing foot turned out %.2f rad" % float(kick["lead_turn"]))

	_done()


func _done() -> void:
	print("%d / %d strike contact checks passed" % [checks - fails, checks])
	quit(1 if fails > 0 else 0)


## Jab, cross and every teep finish with a straight arm or leg, on every build (a big man has the same range and
## longer limbs), and the punches in the air as well.
func _straight_limbs() -> void:
	for build: int in 3:
		for t: Array in [["jab", FI.LEAD, "lead_arm", [760, 850, 1200]], ["cross", FI.REAR, "rear_arm", [820, 960, 1310]],
				["left teep", FI.TEEP_CHORD, "lead_leg", [960, 1050]], ["right teep", FI.REAR_TEEP_CHORD, "rear_leg", [830, 950, 1050]],
				["left high teep", FI.HIGH_TEEP_CHORD, "lead_leg", [1010]], ["right high teep", FI.REAR_HIGH_TEEP_CHORD, "rear_leg", [1040]]]:
			var id: int = FI.strike_from(int(t[1]), int(t[1]))
			var least: float = 180.0
			for d: int in t[3]:
				for i: int in 2:
					scene._set_weight(i, build)
				scene._restart()
				scene.ai_mode = 0
				scene.p1_cpu = false
				scene.p1_override = 0
				scene.p2_override = 0
				for i: int in 2:
					scene.sim.fighter(i).pos_x = 0
					scene.sim.fighter(i).pos_y = d / 2 if i == 0 else -d / 2
				scene._snap_fighters()
				for i: int in 20:
					await process_frame
				var open: float = 0.0
				for k: int in 40:
					scene.p1_override = int(t[1]) if k == 2 else 0
					await physics_frame
					await process_frame
					var f: Object = scene.sim.fighter(0)
					var l: Array = scene._rigs[0].ik_debug[t[2]]
					if f.move_id == id and f.move_frame > int(MoveDB.get_move(id)["windup"]) and f.move_frame <= int(MoveDB.get_move(id)["windup"]) + int(MoveDB.get_move(id)["active"]):
						open = maxf(open, 180.0 - rad_to_deg(((l[1] as Vector3) - l[0]).angle_to((l[2] as Vector3) - l[1])))
				least = minf(least, open)
			_check(least > 148.0, "%-6s %-15s finishes straight (%.0f deg at worst)" % [["light", "middle", "heavy"][build], t[0], least])
	for i: int in 2:
		scene._set_weight(i, 1)

## After a kick, a knee or a hook the elbow comes back to the guard low, not up over the shoulder.
func _elbows_home() -> void:
	for t: Array in [["leg kick", FI.KICK_REAR, "rear"], ["body kick", FI.KICK_REAR | FI.MOD_BODY, "rear"], ["right knee", FI.REAR_KNEE_CHORD, "rear"],
			["left knee", FI.LEAD_KNEE_CHORD, "lead"], ["right hook", FI.REAR | FI.MOD_HOOK, "rear"], ["left hook", FI.LEAD | FI.MOD_HOOK, "lead"]]:
		var m: Dictionary = MoveDB.get_move(FI.strike_from(int(t[1]), int(t[1])))
		var d: int = int(m["range_mm"]) + int(m["lunge_mm"]) - 110
		scene._restart()
		scene.ai_mode = 0
		scene.p1_cpu = false
		scene.p1_override = 0
		scene.p2_override = 0
		for i: int in 2:
			scene.sim.fighter(i).pos_x = 0
			scene.sim.fighter(i).pos_y = d / 2 if i == 0 else -d / 2
		scene._snap_fighters()
		for i: int in 30:
			await process_frame
		var up: float = -1.0
		var back: int = int(m["windup"]) + int(m["active"]) + 8
		for k: int in back + int(m["recovery"]) + 24:
			scene.p1_override = int(t[1]) if k == 4 else 0
			await physics_frame
			await process_frame
			var arm: Array = scene._rigs[0].ik_debug[String(t[2]) + "_arm"]
			if k > back:
				up = maxf(up, (arm[1] as Vector3).y - (arm[0] as Vector3).y)
		_check(up < 0.08, "%-11s elbow comes home low (%.0f cm over the shoulder at most)" % [t[0], up * 100.0])

## Shape of a strike on its first active frame: elbow angle (deg, punching arm), how far the hips
## moved toward the target, how far the front foot stepped, rear/lead heel lift and foot turn.
func _shape(input: int, dist: int) -> Dictionary:
	await _setup(dist)
	var a: Node3D = scene._rigs[0]
	var body: Node3D = a.get("_body")
	var piv0: Vector3 = (a.get("_pivot") as Node3D).position
	var lead0: Vector3 = body.to_local((a.get("_feet")["lead"] as Dictionary)["planted"])
	var out: Dictionary = {}
	for k in range(1, 40):
		scene.p1_override = input if k == 2 else 0
		await physics_frame
		await process_frame
		var f = scene.sim.fighter(0)
		if f.move_id != MoveDB.NONE and MoveDB.is_active(f.move_id, f.move_frame):
			var side: String = _side(f.move_id)
			if not MoveDB.is_kick(f.move_id):
				var arm: Array = a.get("ik_debug")[side + "_arm"]
				var u: Vector3 = (arm[0] as Vector3) - (arm[1] as Vector3)
				var v: Vector3 = (arm[2] as Vector3) - (arm[1] as Vector3)
				out["elbow"] = rad_to_deg(u.angle_to(v))
			out["hips_fwd"] = -((a.get("_pivot") as Node3D).position.z - piv0.z)
			var lead_leg: Array = a.get("ik_debug")["lead_leg"]
			out["lead_step"] = -((lead_leg[2] as Vector3).z - lead0.z)
			var mods: Dictionary = a.get("_foot_mod")
			out["rear_heel"] = (mods["rear"] as Vector3).x
			# Turn measured from the stance angle (the rear foot stands turned out, the lead toes a touch in).
			out["rear_turn"] = (mods["rear"] as Vector3).y - Rig.REAR_TOE_OUT
			out["lead_turn"] = (mods["lead"] as Vector3).y - Rig.LEAD_TOE_IN
			# Wait for the full impact pose (second active frame).
			if f.move_frame >= int(MoveDB.get_move(f.move_id)["windup"]) + 2:
				break
	return out
