extends SceneTree
## Guard and blocks (run: godot --headless --fixed-fps 60 --path . -s res://test/check_guard.gd; or side by side with env
## GUARD_PART = blocks | idle | shape | fight):
##   1. Every strike gets its own block, with the arm on the side it comes from, before it lands.
##   2. Into a block, through the hit and back out again: no hand jumps, no trunk snaps.
##   3. Between exchanges he is never still: hands, head and hips keep moving over planted feet, and the
##      hands stay near his face. Held guards are alive too, only less.
##   4. The guard follows the fight: walking forward, back or round him, and strike after strike coming in, each change it;
##      every defensive style keeps the hands clear of the head and each other.
##   5. Both fighters use several blocks in a long CPU fight, and all of it is looks: the same seed gives the same fight with the idle guard on or held still.
const FI := preload("res://sim/FightInput.gd")
const MoveDB := preload("res://sim/MoveDB.gd")
const FightSim := preload("res://sim/FightSim.gd")
const DummyAI := preload("res://sim/DummyAI.gd")
const GP := preload("res://world/GuardPoses.gd")
const Gloves := preload("res://test/check_gloves.gd")

const HAND_STEP_CM: float = 9.0   # a glove's largest move in one frame (60 fps), in his own space
const HIT_STEP_CM: float = 12.0    # ...and while a blocked strike knocks it back
const ELBOW_STEP_CM: float = 20.0 # an elbow's largest move in one frame while guarding (more = it flipped over)
const TURN_STEP_DEG: float = 7.0  # the trunk's largest turn in one frame
const FOLD_DEG: float = 8.0       # a body block folds the trunk at least this far from the plain low guard...
const DIP_CM: float = 5.0         # ...and the head comes down at least this much

const HIGH_GUARD: int = FI.BLOCK
const LOW_GUARD: int = FI.BLOCK | FI.MOD_BODY
# name, input, guard, block, arm
const CASES: Array = [
	["jab", FI.LEAD, HIGH_GUARD, GP.PARRY, "rear"], ["cross", FI.REAR, HIGH_GUARD, GP.PARRY, "lead"],
	["lead hook", FI.LEAD | FI.MOD_HOOK, HIGH_GUARD, GP.COVER, "rear"], ["rear hook", FI.REAR | FI.MOD_HOOK, HIGH_GUARD, GP.COVER, "lead"],
	["lead uppercut", FI.LEAD | FI.MOD_CLOSE, HIGH_GUARD, GP.CROSS, "rear"], ["rear uppercut", FI.REAR | FI.MOD_CLOSE, HIGH_GUARD, GP.CROSS, "lead"],
	["head kick", FI.KICK_REAR | FI.MOD_HOOK, HIGH_GUARD, GP.KICK_HIGH, "lead"], ["lead head kick", FI.KICK_LEAD | FI.MOD_HOOK, HIGH_GUARD, GP.KICK_HIGH, "rear"],
	["body jab", FI.LEAD | FI.MOD_BODY, LOW_GUARD, GP.PARRY_LOW, "rear"], ["body cross", FI.REAR | FI.MOD_BODY, LOW_GUARD, GP.ELBOW, "lead"],
	["body kick", FI.KICK_REAR | FI.MOD_BODY, LOW_GUARD, GP.RIBS, "lead"], ["lead body kick", FI.KICK_LEAD | FI.MOD_BODY, LOW_GUARD, GP.RIBS, "rear"],
	["teep", FI.KICK_LEAD | FI.MOD_BODY | FI.MOD_CLOSE, LOW_GUARD, GP.PRESS, "rear"], ["knee", FI.REAR_KNEE_CHORD, LOW_GUARD, GP.PRESS, "lead"],
	["leg kick", FI.KICK_REAR, LOW_GUARD, GP.CHECK, "lead"], ["lead leg kick", FI.KICK_LEAD, LOW_GUARD, GP.CHECK, "lead"]]

var scene: Node
var checks: int = 0
var fails: int = 0


func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		fails += 1
	print("  %s  %s" % ["PASS" if ok else "FAIL", what])


func _setup(dist: int) -> void:
	scene._restart()
	scene.ai_mode = 0
	scene.p1_cpu = false
	scene.p1_override = 0
	scene.p2_override = 0
	scene.sim.fighter(0).pos_y = dist / 2
	scene.sim.fighter(1).pos_y = -dist / 2
	scene._snap_fighters()
	for k: int in 14:
		await physics_frame


static func _at(rig: Node3D, part: String) -> Vector3:
	return rig.to_local((rig.call("part_node", part) as Node3D).global_position)


func _blocks() -> void:
	print("A block for every strike:")
	# The plain low guard, to measure how far a body block folds from it.
	await _setup(1500)
	for k: int in 40:
		scene.p2_override = LOW_GUARD
		await physics_frame
		await process_frame
	var plain: Array = _trunk(scene._rigs[1])
	for c: Array in CASES:
		var id: int = FI.strike_from(int(c[1]), int(c[1]))
		var m: Dictionary = MoveDB.get_move(id)
		await _setup(int(m["range_mm"]) + int(m["lunge_mm"]) - 90)
		var rig: Node3D = scene._rigs[1]
		var kind: int = -1
		var arm: String = ""
		var ready: int = 0
		var last: Dictionary = {}
		var step: float = 0.0
		var jolt: float = 0.0
		var turn: float = 0.0
		var fold: float = 0.0
		var dip: float = 0.0
		for k: int in range(1, 90):
			scene.p1_override = int(c[1]) if k == 2 else 0
			scene.p2_override = int(c[2]) if k < 60 else 0
			await physics_frame
			await process_frame
			var f = scene.sim.fighter(1)
			if f.blockstun > 0:
				var t: Array = _trunk(rig)
				fold = maxf(fold, rad_to_deg((t[0] as Vector3).angle_to(plain[0])))
				dip = maxf(dip, (float(plain[1]) - float(t[1])) * 100.0)
			if kind < 0:
				ready = ready + 1 if rig.get("_block_kind") == int(c[3]) else 0
				if f.blockstun > 0 or f.hitstun > 0:
					kind = rig.get("_block_kind") if f.blockstun > 0 else 0
					arm = rig.get("_block_arm")
			var up: Basis = rig.global_transform.basis.inverse() * (rig.call("part_node", "chest") as Node3D).global_transform.basis.orthonormalized()
			var now: Dictionary = {"lead": _at(rig, "lead_glove"), "rear": _at(rig, "rear_glove"), "up": up.get_rotation_quaternion()}
			if not last.is_empty() and k > 14:
				for side: String in ["lead", "rear"]:
					var d: float = (now[side] as Vector3).distance_to(last[side]) * 100.0
					if f.blockstun > 0:
						jolt = maxf(jolt, d)
					else:
						step = maxf(step, d)
				turn = maxf(turn, rad_to_deg((now["up"] as Quaternion).angle_to(last["up"])))
			last = now
		_check(kind == int(c[3]) and arm == String(c[4]) and ready >= 5, "%-14s %s, %s side, there %d frames before it lands" % [c[0], GP.NAMES[maxi(kind, 0)], arm, ready])
		_check(step <= HAND_STEP_CM and jolt <= HIT_STEP_CM and turn <= TURN_STEP_DEG, "%-14s in and out without a snap (hands %.1f cm, %.1f as it lands, trunk %.1f deg in a frame)" % [c[0], step, jolt, turn])

		if GP.is_body(int(c[3])):
			_check(fold >= FOLD_DEG and dip >= DIP_CM, "%-14s he covers up with his whole body (trunk folds %.0f deg, head drops %.0f cm from the low guard)" % [c[0], fold, dip])


## Which way his trunk stands, and how high his head is (his own space).
static func _trunk(rig: Node3D) -> Array:
	var b: Basis = rig.global_transform.basis.inverse() * (rig.call("part_node", "chest") as Node3D).global_transform.basis.orthonormalized()
	return [b.y, _at(rig, "head").y]


func _idle() -> void:
	print("Between exchanges:")
	for g: Array in [["hands free", 0, 9.0, 4.0], ["high guard", HIGH_GUARD, 4.0, 2.5], ["low guard", LOW_GUARD, 4.0, 2.5]]:
		await _setup(1500)
		var rig: Node3D = scene._rigs[1]
		var lo: Dictionary = {}
		var hi: Dictionary = {}
		var still: int = 0
		var longest: int = 0
		var last: Vector3 = Vector3.ZERO
		for k: int in 720:
			scene.p2_override = int(g[1])
			await physics_frame
			await process_frame
			if k < 60:
				continue
			for part: String in ["lead_glove", "rear_glove", "head", "lead_foot", "rear_foot"]:
				var p: Vector3 = _at(rig, part) if not part.ends_with("foot") else rig.get("ik_debug")[part.replace("foot", "leg")][2]
				lo[part] = p if not lo.has(part) else (lo[part] as Vector3).min(p)
				hi[part] = p if not hi.has(part) else (hi[part] as Vector3).max(p)
			var hand: Vector3 = _at(rig, "lead_glove")
			still = still + 1 if k > 60 and hand.distance_to(last) < 0.0003 else 0
			longest = maxi(longest, still)
			last = hand
		var r: Dictionary = {}
		for part: String in lo:
			r[part] = ((hi[part] as Vector3) - (lo[part] as Vector3)).length() * 100.0
		_check(minf(r["lead_glove"], r["rear_glove"]) >= float(g[2]) and float(r["head"]) >= float(g[3]) and longest < 20,
			"%-10s alive: gloves move over %.0f and %.0f cm, head over %.0f cm, never still for more than %d frames" % [g[0], r["lead_glove"], r["rear_glove"], r["head"], longest])
		_check(maxf(r["lead_glove"], r["rear_glove"]) < 40.0 and float(r["head"]) < 16.0, "%-10s ...but stays a guard" % g[0])
		var slide: float = maxf(Vector2(hi["lead_foot"].x - lo["lead_foot"].x, hi["lead_foot"].z - lo["lead_foot"].z).length(), Vector2(hi["rear_foot"].x - lo["rear_foot"].x, hi["rear_foot"].z - lo["rear_foot"].z).length()) * 100.0
		_check(slide < 1.5, "%-10s feet stay planted (%.1f cm)" % [g[0], slide])


## Where his hands are on average, from his shoulders' middle, while P2 holds `input`.
func _carry(input: int, frames: int, dist: int, press: float = 0.0, style: String = "standard") -> Dictionary:
	await _setup(dist)
	var rig: Node3D = scene._rigs[1]
	rig.set("guard_style", style)
	var sum: Dictionary = {"lead": Vector3.ZERO, "rear": Vector3.ZERO}
	var n: int = 0
	var deep: float = -9.0
	for k: int in frames:
		scene.p2_override = input
		rig.set("_pressure", press)
		await physics_frame
		await process_frame
		if k < 25:
			continue
		n += 1
		var caps: Dictionary = {}
		for side: String in ["lead", "rear"]:
			sum[side] = (sum[side] as Vector3) + _at(rig, side + "_glove") - _at(rig, "chest")
			caps[side] = Gloves.capsule_of(rig, side)
			deep = maxf(deep, -Gloves.gap(caps[side], Gloves.head_of(rig)) * 100.0)
		deep = maxf(deep, -Gloves.gap(caps["lead"], caps["rear"]) * 100.0)
	rig.set("guard_style", "standard")
	return {"lead": (sum["lead"] as Vector3) * 100.0 / n, "rear": (sum["rear"] as Vector3) * 100.0 / n, "deep": deep}


func _shape() -> void:
	print("The guard follows the fight:")
	var stand: Dictionary = await _carry(0, 200, 1500)
	var fwd: Dictionary = await _carry(FI.MOVE_FWD, 75, 3000)
	var back: Dictionary = await _carry(FI.MOVE_BACK, 75, 1500)
	var left: Dictionary = await _carry(FI.MOVE_LEFT, 110, 1700)
	var right: Dictionary = await _carry(FI.MOVE_RIGHT, 110, 1700)
	_check(back["lead"].z - fwd["lead"].z > 3.0 and back["lead"].y - fwd["lead"].y > 1.0, "coming forward the lead hand is out in front, backing off it is home and higher (%.1f cm back, %.1f cm up)" % [back["lead"].z - fwd["lead"].z, back["lead"].y - fwd["lead"].y])
	var tilt_l: float = left["lead"].y - left["rear"].y
	var tilt_r: float = right["lead"].y - right["rear"].y
	_check(absf(tilt_l - tilt_r) > 3.0, "circling, the hand on the side he walks into is the higher one (%.1f cm between the two ways)" % absf(tilt_l - tilt_r))
	var press: Dictionary = await _carry(0, 200, 1500, 1.0)
	_check(press["lead"].z - stand["lead"].z > 2.5 and press["lead"].y - stand["lead"].y > 1.0, "under pressure the guard closes up (lead hand %.1f cm nearer, %.1f cm higher)" % [press["lead"].z - stand["lead"].z, press["lead"].y - stand["lead"].y])
	# The real thing: a burst of punches on his guard, then a rest.
	await _setup(850)
	var rig: Node3D = scene._rigs[1]
	var top: float = 0.0
	for k: int in 260:
		scene.p1_override = ([FI.LEAD, FI.REAR, FI.LEAD | FI.MOD_HOOK][(k / 14) % 3] if k % 14 == 2 else 0) if k < 90 else 0
		scene.p2_override = FI.BLOCK if k < 100 else 0
		await physics_frame
		top = maxf(top, float(rig.get("_pressure")))
	_check(top > 0.6 and float(rig.get("_pressure")) < 0.3, "a burst of punches brings the pressure up (%.2f) and it fades after (%.2f)" % [top, float(rig.get("_pressure"))])
	for style: String in GP.STYLES:
		var free: Dictionary = await _carry(0, 150, 1500, 0.0, style)
		var up: Dictionary = await _carry(HIGH_GUARD, 90, 1500, 0.0, style)
		var far: float = maxf((free["lead"] as Vector3).distance_to(stand["lead"]), (free["rear"] as Vector3).distance_to(stand["rear"]))
		_check((style == "standard" or far > 2.5) and maxf(free["deep"], up["deep"]) < 2.4, "style %-9s hands %.1f cm from the standard guard, clear of head and each other (%.1f cm)" % [style, far, maxf(free["deep"], up["deep"])])

func _same_fight() -> void:
	print("Long exchanges, CPU v CPU:")
	var kinds: Array[Dictionary] = [{}, {}]
	var sums: Array[int] = []
	var elbow: float = 0.0
	for run: int in 2:
		await physics_frame # (both start counting on the same side of a tick)
		scene._restart()
		scene.sim = FightSim.new(201) # (any one will do in which they both cover up: in 192 one of them happened not to)
		scene._ai = DummyAI.new(201 ^ 0x5EED)
		scene._ai1 = DummyAI.new(201 ^ 0xC0DE)
		scene._ai.level = 4
		scene._ai1.level = 4
		scene._snap_fighters()
		scene.p1_cpu = true
		scene.ai_mode = DummyAI.MODE_SPAR
		scene.p1_override = -1
		scene.p2_override = -1
		for rig: Node3D in scene._rigs:
			rig.get("_idle").still = run == 1
		var sum: int = 0
		var was: Dictionary = {}
		for k: int in 2400:
			await physics_frame
			sum = (sum * 31 + int(scene.sim.state.checksum())) & 0x7FFFFFFFFFFF
			for i: int in 2:
				if GP.is_answer(scene._rigs[i].get("_block_kind")):
					kinds[i][GP.NAMES[scene._rigs[i].get("_block_kind")]] = true
				var f = scene.sim.fighter(i)
				for side: String in ["lead", "rear"]:
					var key: String = side + str(i)
					# (the first ticks of a guard his arm may still be on its way back from his own strike)
					if f.blocking == 0 or f.guard_age < 8 or f.move_id != MoveDB.NONE or f.hitstun > 0 or scene._rigs[i].is_ragdolled():
						was.erase(key)
						continue
					var at: Vector3 = scene._rigs[i].get("ik_debug")[side + "_arm"][1]
					if was.has(key):
						elbow = maxf(elbow, at.distance_to(was[key]) * 100.0)
					was[key] = at
		sums.append(sum)
	for rig: Node3D in scene._rigs:
		rig.get("_idle").still = false
	for i: int in 2:
		_check(kinds[i].size() >= 2, "fighter %d used %d different blocks (%s)" % [i + 1, kinds[i].size(), ", ".join(kinds[i].keys())])
	_check(elbow < ELBOW_STEP_CM, "from one block straight into another no elbow flips over (%.1f cm in a frame at most)" % elbow)
	_check(sums[0] == sums[1], "same seed, same fight, tick for tick, with the idle guard on or held still")


func _init() -> void:
	scene = (load("res://world/DebugArena.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	for i: int in 4:
		await physics_frame
	var part: String = OS.get_environment("GUARD_PART")
	if part in ["", "blocks"]:
		await _blocks()
	if part in ["", "idle"]:
		await _idle()
	if part in ["", "shape"]:
		await _shape()
	if part in ["", "fight"]:
		await _same_fight()
	print("%d / %d guard checks passed" % [checks - fails, checks])
	quit(1 if fails > 0 else 0)
