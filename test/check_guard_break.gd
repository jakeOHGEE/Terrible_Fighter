## How it looks when a guard wears out and breaks, when a kick is checked, how much a light and a hard punch move him,
## and that the shorts fill the fold of the hip. Only the look: the rules are in SimScenarios.
## godot --headless --fixed-fps 60 --path . -s res://test/check_guard_break.gd
extends SceneTree

const FI := preload("res://sim/FightInput.gd")
const Cfg := preload("res://sim/FightConfig.gd")

var scene: Node
var rig: Node3D
var passed: int = 0
var total: int = 0


func _check(ok: bool, what: String) -> void:
	total += 1
	passed += 1 if ok else 0
	print("  %s  %s" % ["PASS" if ok else "FAIL", what])


func _wait(n: int) -> void:
	for i in n:
		await process_frame


func _setup(gap: int) -> void:
	scene.p1_override = 0
	scene.p2_override = 0
	scene._restart()
	scene.sim.fighter(0).pos_y = gap / 2
	scene.sim.fighter(1).pos_y = -gap / 2
	scene._snap_fighters()
	for r: Node3D in scene._rigs:
		r._idle.still = true
	await _wait(40)


## Where a part is, seen from the fighter (cm: right, up, back).
func _at(who: int, part: String) -> Vector3:
	var r: Node3D = scene._rigs[who]
	return r.global_transform.affine_inverse() * (r.part_node(part) as Node3D).global_position * 100.0


## P1 lands this on a man standing still: the most his head and gloves move, and for how long they are away.
func _hit(bits: int, counter: bool = false) -> Dictionary:
	await _setup(850)
	var rest: Array[Vector3] = [_at(1, "head"), _at(1, "lead_glove"), _at(1, "rear_glove")]
	if counter:
		scene.sim.fighter(0).counter_window = 40
	scene.p1_override = bits
	await _wait(3)
	scene.p1_override = 0
	var out: Dictionary = {"head": 0.0, "hands": 0.0, "s": 0.0}
	for i in 80:
		await process_frame
		var head: float = _at(1, "head").distance_to(rest[0])
		var hands: float = maxf(_at(1, "lead_glove").distance_to(rest[1]), _at(1, "rear_glove").distance_to(rest[2]))
		out["head"] = maxf(out["head"], head)
		out["hands"] = maxf(out["hands"], hands)
		if head > 2.0 or hands > 5.0:
			out["s"] += 1.0 / 60.0
	return out


## P1's leg kick is checked by a guard tapped on this frame: how far his head dips and how long the foot stays up.
func _checked(tap: int) -> Dictionary:
	await _setup(1100)
	var rest: Vector3 = _at(0, "head")
	var floor_y: float = _at(0, "rear_foot").y
	var legs: int = scene.sim.fighter(0).hp_legs
	scene.p1_override = FI.KICK_REAR
	var out: Dictionary = {"lost": 0, "dip": 0.0, "up": 0, "jump": 0.0}
	var last: Vector3 = Vector3.ZERO
	for i in 110:
		if i == 2:
			scene.p1_override = 0
		scene.p2_override = FI.BLOCK | FI.MOD_BODY if i >= tap and i < tap + 12 else 0
		await process_frame
		out["lost"] = legs - scene.sim.fighter(0).hp_legs if out["lost"] == 0 else out["lost"]
		if out["lost"] == 0:
			continue
		var foot: Vector3 = _at(0, "rear_foot")
		out["dip"] = maxf(out["dip"], rest.y - _at(0, "head").y)
		out["up"] += 1 if foot.y > floor_y + 4.0 else 0
		out["jump"] = maxf(out["jump"], foot.distance_to(last)) if last != Vector3.ZERO else 0.0
		last = foot
	out["end"] = _at(0, "rear_foot").y - floor_y
	return out


func _init() -> void:
	scene = (load("res://world/DebugArena.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	await _wait(5)
	scene.ai_mode = 0
	rig = scene._rigs[1]

	# ---- how much a punch moves him
	var jab: Dictionary = await _hit(FI.LEAD)
	var body_jab: Dictionary = await _hit(FI.LEAD | FI.MOD_BODY)
	var cross: Dictionary = await _hit(FI.REAR)
	var hook: Dictionary = await _hit(FI.REAR | FI.MOD_HOOK)
	var counter: Dictionary = await _hit(FI.LEAD, true)
	_check(float(jab["head"]) > 4.0 and float(jab["head"]) < 10.0, "a jab shows but doesn't throw his head about (%.1f cm)" % jab["head"])
	_check(float(jab["hands"]) < 14.0 and float(jab["s"]) < 0.45, "his guard stays up and he is himself again at once (gloves %.1f cm, %.2f s)" % [jab["hands"], jab["s"]])
	_check(float(body_jab["head"]) > 1.2 and float(body_jab["head"]) < float(jab["head"]), "a body jab can be seen too (%.1f cm)" % body_jab["head"])
	_check(float(cross["head"]) > 3.0 * float(jab["head"]) and float(hook["head"]) > float(cross["head"]), "a cross moves him far more, a hook more still (%.1f, %.1f cm)" % [cross["head"], hook["head"]])
	_check(float(counter["head"]) > 2.0 * float(jab["head"]) and float(counter["head"]) < float(cross["head"]), "a counter jab lies in between (%.1f cm)" % counter["head"])

	# ---- the guard wears out
	var hands: Dictionary = {}
	for g: int in [Cfg.MAX_GUARD, 60]:
		await _setup(1400)
		scene.p2_override = FI.BLOCK
		var low: float = 0.0
		var move: float = 0.0
		var last: Vector3 = Vector3.ZERO
		for i in 80:
			scene.sim.fighter(1).guard = g
			await process_frame
			if i >= 50:
				var at: Vector3 = _at(1, "lead_glove")
				low += at.y / 30.0
				move = maxf(move, at.distance_to(last)) if i > 50 else 0.0
				last = at
		hands[g] = [low, move]
	_check(float(hands[Cfg.MAX_GUARD][0]) - float(hands[60][0]) > 2.0, "a guard nearly gone sags (%.1f cm lower)" % (float(hands[Cfg.MAX_GUARD][0]) - float(hands[60][0])))
	_check(float(hands[60][1]) > float(hands[Cfg.MAX_GUARD][1]) + 0.05 and float(hands[60][1]) < 2.0, "...and shakes, a little (%.2f cm a frame, fresh %.2f)" % [hands[60][1], hands[Cfg.MAX_GUARD][1]])

	# ---- it breaks
	await _setup(850)
	scene.p2_override = FI.BLOCK
	await _wait(25)
	scene.sim.fighter(1).guard = 60
	var up: float = (_at(1, "lead_glove").y + _at(1, "rear_glove").y) * 0.5
	var wide: float = absf(_at(1, "lead_glove").x - _at(1, "rear_glove").x)
	scene.p1_override = FI.REAR
	for i in 60:
		await process_frame
		if i == 3:
			scene.p1_override = 0
		if scene.sim.fighter(1).guard_broken > 0:
			break
	_check(scene.sim.fighter(1).guard_broken > 0, "a cross goes through it")
	var drop: float = 0.0
	var open: float = 0.0
	var jump: float = 0.0
	var was: Vector3 = _at(1, "lead_glove")
	for i in 40:
		await process_frame
		var l: Vector3 = _at(1, "lead_glove")
		drop = maxf(drop, up - (l.y + _at(1, "rear_glove").y) * 0.5)
		open = maxf(open, absf(l.x - _at(1, "rear_glove").x) - wide)
		jump = maxf(jump, l.distance_to(was))
		was = l
	_check(drop > 20.0 and open > 8.0, "his arms are knocked down and apart (%.0f cm lower, %.0f cm wider)" % [drop, open])
	_check(jump < 14.0, "they fall there, they don't jump (at most %.1f cm a frame)" % jump)
	_check(not rig.is_ragdolled() and scene.sim.fighter(1).kd_timer == 0, "he stays on his feet")
	for i in 400:
		if scene.sim.fighter(1).guard_broken == 0:
			break
		await process_frame
	jump = 0.0
	was = _at(1, "lead_glove")
	for i in 60:
		await process_frame
		jump = maxf(jump, _at(1, "lead_glove").distance_to(was))
		was = _at(1, "lead_glove")
	_check(up - (_at(1, "lead_glove").y + _at(1, "rear_glove").y) * 0.5 < 9.0 and jump < 8.0, "then the hands come back up, not in a snap (%.1f cm a frame)" % jump)

	# ---- a checked kick
	var late: Dictionary = await _checked(18)
	var good: Dictionary = await _checked(13)
	_check(int(good["lost"]) > int(late["lost"]) and int(late["lost"]) > 0, "a square check costs him more (%d, late %d)" % [good["lost"], late["lost"]])
	_check(float(good["dip"]) > float(late["dip"]) + 2.0 and float(good["dip"]) < 25.0, "he folds more over it (%.1f cm, late %.1f)" % [good["dip"], late["dip"]])
	_check(int(good["up"]) >= int(late["up"]) + 5, "and is slower to stand on the leg (%d frames, late %d)" % [good["up"], late["up"]])
	_check(float(good["jump"]) < 25.0 and absf(good["end"]) < 1.5, "the foot comes away and down without a jump (%.1f cm a frame)" % good["jump"])

	# ---- the fold of the hip
	await _setup(1600)
	var body: Object = null
	for k: Dictionary in rig.get_property_list():
		var v: Variant = rig.get(k["name"])
		if v is Object and (v as Object).get("_creases") is Dictionary:
			body = v
	_check(body != null, "the body has its hip folds")
	if body != null:
		var sk: Skeleton3D = body.skeleton
		var size: float = 0.0
		var hang: float = 0.0
		for deg: float in [0.0, 90.0]:
			var pelvis: Transform3D = Transform3D.IDENTITY
			var joint: Vector3 = Vector3.ZERO
			var thigh: Transform3D = Transform3D(Basis(Vector3.RIGHT, PI + deg_to_rad(deg)), Vector3.ZERO) # its Y runs down it; swung to the front
			joint = body._joint(thigh, pelvis, "lead_thigh").origin
			var out: Vector3 = body._crease(thigh, pelvis, "lead_thigh").origin - joint
			if deg == 0.0:
				hang = out.length()
			else:
				size = out.length()
		_check(hang < 0.002, "hanging, the fold is flat (%.1f mm)" % (hang * 1000.0))
		_check(size > 0.02 and size < 0.07, "with the thigh level it fills out to the corner (%.1f cm)" % (size * 100.0))
		_check(sk.find_bone("lead_thigh_crease") >= 0 and sk.find_bone("rear_thigh_crease") >= 0 and sk.find_bone("pelvis") >= 0, "helper bones added, the old ones still there")
	print("%d / %d guard break checks passed" % [passed, total])
	quit(0 if passed == total else 1)