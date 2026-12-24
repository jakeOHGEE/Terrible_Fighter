## Whole-body strikes and the flow between them (strike animation rework, from the owner's fight videos).
##   1. Every strike turns the body the right way (the striking side comes forward), far enough, hips
##      first and shoulders after, and he is back in his stance when the strike ends, not later.
##   2. Combinations: no snaps (the largest one-frame change of speed of the chest, hips and hands),
##      every counted hit touches, and the body goes from one strike into the next.
##   3. On the move: punches keep the feet going, planted feet don't skate, the body still turns, and
##      hits still touch - advancing, backing off and circling both ways. Kicks thrown out of a walk too.
##   5. Body and head kicks: the knee comes up in front first, shin folded, and only then the leg opens.
##   4. Strike -> guard, strike -> slip, strike -> walk and a feint: no snaps.
## Run: godot --headless --fixed-fps 60 --path . -s res://test/check_strike_flow.gd
extends SceneTree

const FI := preload("res://sim/FightInput.gd")
const MoveDB := preload("res://sim/MoveDB.gd")
const Reach := preload("res://test/check_reach.gd")
const TOUCH_CM: float = 3.0
const TURN_SNAP: float = 0.17   # rad/frame the chest's or hips' turning speed may change by in one frame
const HAND_SNAP: float = 0.175  # m/frame the same for a hand that isn't landing a punch (0.171: jab, cross, lead body kick)
const FOOT_SLIDE: float = 0.03  # m/frame a planted foot may skid
# name -> least turn of the chest from its most coiled to its most turned (rad)
const TURNS: Dictionary = {"jab": 0.2, "body jab": 0.2, "cross": 0.9, "body cross": 0.75, "lead hook": 0.9,
	"rear hook": 1.0, "lead upper": 0.55, "rear upper": 1.0, "leg kick": 1.0, "body kick": 1.1, "head kick": 1.1,
	"lead leg kick": 0.75, "lead body kick": 0.85, "lead head kick": 0.9, "rear teep": 0.4}

var scene: Node
var checks: int = 0
var fails: int = 0


func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		fails += 1
	print("  %s  %s" % ["PASS" if ok else "FAIL", what])


## Turn of a body part relative to the way the fighter faces (rad, + = rear side forward).
static func _turn(rig: Node3D, part: String) -> float:
	var b: Basis = rig.global_transform.basis.inverse() * (rig.get("_parts")[part] as Node3D).global_transform.basis.orthonormalized()
	return atan2(b.z.x, b.z.z)


## Plays `script` ({frame: buttons}, `held` every frame) and records P1 frame by frame.
func _play(dist: int, script: Dictionary, held: int, frames: int, held_until: int = 999) -> Dictionary:
	scene._restart()
	scene.ai_mode = 0
	scene.p1_override = 0
	scene.p2_override = 0
	scene.sim.fighter(0).pos_y = dist / 2
	scene.sim.fighter(1).pos_y = -dist / 2
	scene._snap_fighters()
	for k in 14:
		await physics_frame
	var a: Node3D = scene._rigs[0]
	var d: Node3D = scene._rigs[1]
	var rec: Dictionary = {"chest": [], "pelvis": [], "lead_glove": [], "rear_glove": [], "move": [], "active": [],
		"lead_leg": [], "rear_leg": [], "hits": [], "slide": 0.0, "speed": [], "evade": []}
	var hp: int = -1
	var feet: Dictionary = {}
	for k in range(1, frames):
		scene.p1_override = int(script.get(k, 0)) | (held if k < held_until else 0)
		await physics_frame
		await process_frame
		var f = scene.sim.fighter(0)
		var o = scene.sim.fighter(1)
		rec["chest"].append(_turn(a, "chest"))
		rec["pelvis"].append(_turn(a, "pelvis"))
		for g: String in ["lead_glove", "rear_glove"]:
			rec[g].append(a.global_transform.affine_inverse() * (a.get("_parts")[g] as Node3D).global_position)
		for l: String in ["lead_leg", "rear_leg"]:
			rec[l].append((a.get("ik_debug")[l] as Array).duplicate())
		rec["move"].append(f.move_id)
		rec["evade"].append(f.evade_type)
		rec["active"].append(f.move_id != MoveDB.NONE and f.move_frame >= int(MoveDB.get_move(f.move_id)["windup"]) - 1)
		rec["speed"].append(Vector2(f.vel_fwd, f.vel_side).length())
		var total: int = o.hp_head + o.hp_body + o.hp_legs
		if not rec["hits"].is_empty() and rec["hits"][-1].size() == 3: # (the picture is a tick behind the fight here: this one shows the hit)
			var h: Array = rec["hits"][-1]
			h[1] = minf(h[1], Reach.gap_cm(a, d, h[2][0], h[2][1], h[2][2]))
			h.resize(2)
		if hp >= 0 and total < hp and f.move_id != MoveDB.NONE:
			for s: Array in Reach.STRIKES:
				if FI.strike_from(int(s[1]), int(s[1])) == f.move_id:
					var m: Dictionary = MoveDB.get_move(f.move_id)
					var side: String = "lead" if int(m["limb"]) in [MoveDB.LIMB_LEAD_HAND, MoveDB.LIMB_LEAD_LEG] else "rear"
					rec["hits"].append([s[0], Reach.gap_cm(a, d, s[2], side, int(m["zone"])), [s[2], side, int(m["zone"])]])
		hp = total
		for side: String in ["lead", "rear"]:
			var planted: bool = float((a.get("_feet")[side] as Dictionary)["t"]) < 0.0 and not (a.get("_kick") as Dictionary).has(side)
			var at: Vector3 = (a.get("_feet")[side] as Dictionary)["planted"]
			if planted and feet.has(side):
				rec["slide"] = maxf(float(rec["slide"]), (at - (feet[side] as Vector3)).length())
			if planted:
				feet[side] = at
			else:
				feet.erase(side)
	return rec


## Largest one-frame change of speed: [chest, pelvis (rad/frame), hands (m/frame)].
static func _snaps(rec: Dictionary) -> Array:
	var out: Array = [0.0, 0.0, 0.0, ""]
	for i in range(2, (rec["chest"] as Array).size()):
		for j in 2:
			var t: Array = rec["chest" if j == 0 else "pelvis"]
			out[j] = maxf(out[j], absf((t[i] - t[i - 1]) - (t[i - 1] - t[i - 2])))
		if rec["active"][i] or rec["active"][i - 1]:
			continue # a fist stopping on its target is meant to stop dead
		for g: String in ["lead_glove", "rear_glove"]:
			var h: Array = rec[g]
			var jump: float = ((h[i] - h[i - 1]) - (h[i - 1] - h[i - 2])).length()
			if jump > out[2]:
				out[2] = jump
				out[3] = "%s, frame %d, move %d after %d" % [g, i, rec["move"][i], rec["move"][i - 1]]
	return out


static func _range_of(id: int) -> int:
	return int(MoveDB.get_move(id)["range_mm"]) + int(MoveDB.get_move(id)["lunge_mm"])


func _smooth(rec: Dictionary, what: String) -> void:
	var s: Array = _snaps(rec)
	_check(s[0] <= TURN_SNAP and s[1] <= TURN_SNAP and s[2] <= HAND_SNAP,
		"%-34s flows (one-frame change: chest %.3f, hips %.3f rad, hands %.3f m: %s)" % [what, s[0], s[1], s[2], s[3]])


func _touching(rec: Dictionary, what: String, least: int) -> void:
	var worst: float = -99.0
	var which: String = ""
	for h: Array in rec["hits"]:
		if float(h[1]) > worst:
			worst = float(h[1])
			which = h[0]
	_check((rec["hits"] as Array).size() >= least and worst <= TOUCH_CM,
		"%-34s %d counted hits, all touching (worst %.1f cm, %s)" % [what, (rec["hits"] as Array).size(), worst, which])


func _init() -> void:
	scene = (load("res://world/DebugArena.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	for i in 4:
		await physics_frame

	print("Whole body:")
	for s: Array in Reach.STRIKES:
		var id: int = FI.strike_from(int(s[1]), int(s[1]))
		var m: Dictionary = MoveDB.get_move(id)
		var limb: int = int(m["limb"])
		var way: float = -1.0 if limb == MoveDB.LIMB_LEAD_HAND or limb == MoveDB.LIMB_LEAD_LEG else 1.0
		var rec: Dictionary = await _play(_range_of(id) - 120, {2: int(s[1])}, 0, 90)
		var chest: Array = rec["chest"]
		var moves: Array = rec["move"]
		var first: int = moves.find(id)
		var last: int = moves.rfind(id)
		var hit: int = (rec["active"] as Array).find(true) + 1
		var top: float = -9.0
		var coil: float = 9.0
		for i in range(maxi(0, first - 1), last + 1):
			top = maxf(top, chest[i] * way)
			if i <= hit:
				coil = minf(coil, chest[i] * way)
		if TURNS.has(s[0]):
			_check(top - coil >= float(TURNS[s[0]]) and chest[hit] * way > coil + (top - coil) * 0.5,
				"%-15s striking side comes forward: chest turns %.2f rad, %.0f%% of it by impact" % [s[0], top - coil,
				(chest[hit] * way - coil) / maxf(top - coil, 0.01) * 100.0])
		# Hips before shoulders: when each passes half of its own turn.
		if TURNS.has(s[0]) and float(TURNS[s[0]]) >= 0.75:
			var when: Array = [0.0, 0.0]
			for j in 2:
				var t: Array = rec["pelvis" if j == 0 else "chest"]
				var lo: float = 9.0
				var hi: float = -9.0
				var lo_i: int = first
				for i in range(first, hit + 2):
					if t[i] * way < lo:
						lo = t[i] * way
						lo_i = i
				for i in range(lo_i, hit + 2):
					hi = maxf(hi, t[i] * way)
				for i in range(lo_i + 1, hit + 2):
					if t[i] * way >= (lo + hi) * 0.5:
						when[j] = float(i) - (t[i] * way - (lo + hi) * 0.5) / maxf(absf(t[i] - t[i - 1]), 0.0001)
						break
			_check(when[1] - when[0] > 0.1, "%-15s hips lead the shoulders by %.1f frames" % [s[0], when[1] - when[0]])
		# Home when it ends: the chest is within 0.12 rad of where it settles.
		var rest: float = 0.0
		for i in range(last + 20, mini(last + 30, chest.size())):
			rest = chest[i]
		_check(absf(chest[mini(last + 2, chest.size() - 1)] - rest) < 0.12,
			"%-15s back in his stance as it ends (%.2f rad off)" % [s[0], absf(chest[mini(last + 2, chest.size() - 1)] - rest)])
		_smooth(rec, s[0])

	print("Knee first (body and head kicks):")
	for s: Array in Reach.STRIKES:
		var id: int = FI.strike_from(int(s[1]), int(s[1]))
		if not id in [MoveDB.BODY_KICK, MoveDB.HEAD_KICK, MoveDB.LEAD_BODY_KICK, MoveDB.LEAD_HEAD_KICK]:
			continue
		var rec: Dictionary = await _play(_range_of(id) - 120, {2: int(s[1])}, 0, 80)
		var legs: Array = rec["lead_leg" if int(MoveDB.get_move(id)["limb"]) == MoveDB.LIMB_LEAD_LEG else "rear_leg"]
		var steep: float = 0.0    # steepest the thigh points up (deg; 90 = knee jammed against his own chest)
		var folded: float = 0.0   # knee bend at the moment the knee reaches hip height
		var ahead: float = 0.0    # and how far in front of the hip it is then (m)
		for i in legs.size():
			if rec["move"][i] != id:
				continue
			var thigh: Vector3 = legs[i][1] - legs[i][0]
			steep = maxf(steep, rad_to_deg(asin(clampf(thigh.normalized().y, -1.0, 1.0))))
			if folded == 0.0 and thigh.y >= 0.0:
				folded = 180.0 - rad_to_deg((-thigh).angle_to(legs[i][2] - legs[i][1]))
				ahead = -thigh.z
		_check(steep <= 60.0 and folded >= 90.0 and ahead >= 0.3,
			"%-15s knee up in front (%.0f cm ahead, shin folded %.0f deg), then the leg opens (thigh never steeper than %.0f deg)" \
			% [s[0], ahead * 100.0, folded, steep])

	print("Combinations:")
	var hk: int = FI.MOD_HOOK
	var bd: int = FI.MOD_BODY
	var cl: int = FI.MOD_CLOSE
	var combos: Array = [
		["jab, cross", 850, {2: FI.LEAD, 8: FI.REAR}, 2],
		["jab, cross, lead hook", 850, {2: FI.LEAD, 8: FI.REAR, 14: FI.LEAD | hk}, 2], # the third finds him knocked out of range
		["cross, lead hook, cross", 850, {2: FI.REAR, 10: FI.LEAD | hk, 18: FI.REAR}, 2], # (same here)
		["jab, rear upper, lead hook", 850, {2: FI.LEAD, 8: FI.REAR | cl, 16: FI.LEAD | hk}, 3],
		["lead hook, rear hook", 800, {2: FI.LEAD | hk, 12: FI.REAR | hk}, 2],
		["body jab, jab, cross", 900, {2: FI.LEAD | bd, 8: FI.LEAD, 16: FI.REAR}, 2],
		["jab, body cross, lead upper", 850, {2: FI.LEAD, 8: FI.REAR | bd, 16: FI.LEAD | cl}, 2],
		["jab, cross, lead body kick", 950, {2: FI.LEAD, 8: FI.REAR, 14: FI.KICK_LEAD | bd}, 2],
		["lead hook, rear leg kick", 850, {2: FI.LEAD | hk, 12: FI.KICK_REAR}, 2],
		["jab, head kick", 940, {2: FI.LEAD, 8: FI.KICK_REAR | hk}, 1],
		["leg kick, cross", 1000, {2: FI.KICK_REAR, 20: FI.REAR}, 1],
		["cross, teep", 950, {2: FI.REAR, 10: FI.TEEP_CHORD}, 2]]
	for c: Array in combos:
		var rec: Dictionary = await _play(int(c[1]), c[2], 0, 120)
		_smooth(rec, c[0])
		_touching(rec, c[0], int(c[3]))

	print("On the move:")
	for dir: Array in [["forward", FI.MOVE_FWD, 1700], ["back", FI.MOVE_BACK, 800], ["left", FI.MOVE_LEFT, 850], ["right", FI.MOVE_RIGHT, 850]]:
		for combo: Array in [["jab, cross", {24: FI.LEAD, 30: FI.REAR}], ["hook, rear upper", {24: FI.LEAD | hk, 32: FI.REAR | cl}],
				["cross, body jab", {24: FI.REAR, 32: FI.LEAD | bd}], ["rear body kick", {24: FI.KICK_REAR | bd}],
				["lead leg kick", {24: FI.KICK_LEAD}]]:
			var what: String = "%s: %s" % [dir[0], combo[0]]
			var rec: Dictionary = await _play(int(dir[2]), combo[1], int(dir[1]), 84)
			_smooth(rec, what)
			if (rec["hits"] as Array).size() > 0:
				_touching(rec, what, 1)
			var kick: bool = String(combo[0]).contains("kick")
			var slowest: float = 1.0e9
			var turned: Array = [9.0, -9.0]
			for i in range(26, 60):
				if rec["move"][i] != MoveDB.NONE:
					slowest = minf(slowest, float(rec["speed"][i]))
					turned = [minf(turned[0], rec["chest"][i]), maxf(turned[1], rec["chest"][i])]
			_check(float(rec["slide"]) <= FOOT_SLIDE and turned[1] - turned[0] > 0.4 and (kick or slowest > 0.0),
				"%-34s feet hold (skid %.1f cm), body turns %.2f rad%s" % [what, float(rec["slide"]) * 100.0,
				turned[1] - turned[0], "" if kick else ", never stops moving"])

	print("Into something else:")
	_smooth(await _play(900, {2: FI.REAR}, 0, 80), "cross, stand")
	_smooth(await _play(1400, {2: FI.REAR, 36: FI.MOVE_FWD, 37: FI.MOVE_FWD, 38: FI.MOVE_FWD, 39: FI.MOVE_FWD, 40: FI.MOVE_FWD}, 0, 80), "cross, walk")
	_smooth(await _play(1400, {2: FI.REAR | hk, 30: FI.BLOCK, 31: FI.BLOCK, 32: FI.BLOCK, 33: FI.BLOCK, 34: FI.BLOCK, 35: FI.BLOCK,
		36: FI.BLOCK, 37: FI.BLOCK, 38: FI.BLOCK, 39: FI.BLOCK, 40: FI.BLOCK, 41: FI.BLOCK, 42: FI.BLOCK, 43: FI.BLOCK}, 0, 80), "rear hook, guard")
	_smooth(await _play(1400, {2: FI.REAR, 6: FI.BLOCK, 7: FI.BLOCK, 8: FI.BLOCK, 9: FI.BLOCK}, 0, 60), "feint a cross")
	_smooth(await _play(1400, {2: FI.KICK_REAR | bd, 8: FI.BLOCK, 9: FI.BLOCK}, 0, 60), "feint a body kick")

	print("%d / %d strike flow checks passed" % [checks - fails, checks])
	quit(1 if fails > 0 else 0)
