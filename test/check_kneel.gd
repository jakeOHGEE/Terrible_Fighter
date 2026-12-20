## Body-shot kneel (reaction phase 2), played by the active ragdoll: body shots put him on a knee
## (no count), he sinks onto it under physics and holds it, shots on the knee visibly land and move
## him, a hard one turns the same ragdoll into a knockdown, and he gets back up into the animated rig.
## Run: godot --headless --fixed-fps 60 --path . -s res://test/check_kneel.gd
extends SceneTree

const FightInput := preload("res://sim/FightInput.gd")
const Cfg := preload("res://sim/FightConfig.gd")

var scene: Node
var rig: Node3D
var fails: int = 0
var checks: int = 0
var got: Array = []


func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		fails += 1
	print("  %s  %s" % ["PASS" if ok else "FAIL", what])


func _frames(k: int) -> void:
	for i in k:
		await process_frame


func _y(part: String) -> float:
	return (rig.get("_rag_bodies")[part] as Node3D).global_position.y


func _tilt() -> float:
	var ch: Node3D = rig.get("_rag_bodies")["chest"]
	return rad_to_deg(ch.global_transform.basis.y.normalized().angle_to(Vector3.UP))


## Restart, put them 850-900 mm apart, and land a body jab with his body burst one punch short.
func _into_kneel(dist: int) -> void:
	scene._restart()
	await _frames(3)
	var s: Variant = scene.sim
	s.fighter(0).pos_x = 0
	s.fighter(0).pos_y = dist / 2
	s.fighter(1).pos_x = 0
	s.fighter(1).pos_y = -(dist - dist / 2)
	scene._snap_fighters()
	await _frames(20)
	got.clear()
	s.fighter(1).burst_body = Cfg.BURST_FLASH_BODY - 10
	scene.p1_override = FightInput.LEAD | FightInput.MOD_BODY
	await _frames(1)
	scene.p1_override = 0
	var t: int = 0
	while s.fighter(1).kneel_timer == 0 and t < 40:
		await _frames(1)
		t += 1


func _init() -> void:
	scene = (load("res://world/DebugArena.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	await _frames(3)
	scene.ai_mode = 0
	rig = scene._rigs[1]
	rig.kneeled.connect(func(f: int) -> void: got.append(["kneeled", f]))
	rig.knocked_down.connect(func(f: int, k: bool) -> void: got.append(["knocked_down", f, k]))
	rig.recovered.connect(func(f: int) -> void: got.append(["recovered", f]))

	# 1. Sinks onto the knee under physics and holds it (not a heap on the canvas).
	await _into_kneel(850)
	var s: Variant = scene.sim # (a restart makes a new sim: read it again after each one)
	_check(s.fighter(1).kneel_timer > 0, "a body burst puts him on a knee")
	await _frames(2)
	_check(rig.is_ragdolled() and bool(rig.get("_kneel_rag")), "the active ragdoll plays the kneel")
	var start_pelvis: float = _y("pelvis")
	var min_pelvis: float = 9.0
	var min_head: float = 9.0
	var max_tilt: float = 0.0
	var down_at: float = -1.0
	for k: int in 80:
		await _frames(1)
		min_pelvis = minf(min_pelvis, _y("pelvis"))
		if down_at < 0.0 and _y("pelvis") < 0.48:
			down_at = (k + 1) / 60.0
		if k > 40:
			min_head = minf(min_head, _y("head"))
			max_tilt = maxf(max_tilt, _tilt())
	print("    pelvis %.2f -> %.2f m (on the knee after %.2f s), head lowest %.2f m, trunk lean up to %.0f deg" % [start_pelvis, min_pelvis, down_at, min_head, max_tilt])
	_check(down_at > 0.15 and down_at < 0.9, "sinks onto the knee over a moment, not instantly")
	_check(min_pelvis > 0.25, "held on the knee: hips stay off the canvas")
	_check(min_head > 0.7 and max_tilt < 60.0, "upright on the knee (folded over, not collapsed)")
	_check(_count("kneeled") == 1 and _count("knocked_down") == 0, "kneeled signal, no knockdown signal")
	_check(s.fighter(1).knockdowns == 0 and s.state.kd_reset == 0, "not a knockdown: no count, the clock runs")

	# 2. Back up: the ragdoll hands over to the animated rig, standing.
	var t: int = 0
	while (s.fighter(1).kneel_timer > 0 or rig.is_ragdolled()) and t < 260:
		await _frames(1)
		t += 1
	await _frames(5)
	var head_up: float = (rig.get("_parts")["head"] as Node3D).global_position.y
	_check(not rig.is_ragdolled() and head_up > 1.4, "gets back up into the animated rig (head %.2f m)" % head_up)
	_check(_count("recovered") == 1, "recovered signal when he's up")

	# 3. A jab on the knee lands on him (visibly) and moves him; he stays on the knee.
	await _into_kneel(850)
	s = scene.sim
	await _frames(40)
	var h0: Vector3 = (rig.get("_rag_bodies")["head"] as Node3D).global_position
	var glove: Node3D = scene._rigs[0].get("_parts")["lead_glove"]
	var closest: float = 9.0
	var moved: float = 0.0
	var hit_frame: int = -1
	scene.p1_override = FightInput.LEAD
	await _frames(1)
	scene.p1_override = 0
	for k: int in 30:
		await _frames(1)
		var head: Node3D = rig.get("_rag_bodies").get("head")
		if head == null:
			break
		closest = minf(closest, glove.global_position.distance_to(head.global_position))
		moved = maxf(moved, head.global_position.distance_to(h0))
		if hit_frame < 0 and int(rig.get("kneel_debug").get("hits", 0)) > 0:
			hit_frame = k
	var touch: float = rig.HEAD_RADIUS + rig.GLOVE_RADIUS
	print("    jab: glove came within %.3f m of the head centre (touching at %.3f), head moved %.2f m" % [closest, touch, moved])
	_check(hit_frame >= 0, "the jab lands on the kneeling fighter")
	_check(closest <= touch + 0.03, "the glove visibly reaches his lowered head")
	_check(moved > 0.05, "the shot moves him")
	_check(s.fighter(1).kneel_timer > 0 and s.fighter(1).kd_timer == 0, "a light shot leaves him on the knee")

	# 4. A hard shot on the knee: real knockdown, from the same ragdoll (no rebuild, no jump).
	await _into_kneel(900)
	s = scene.sim
	await _frames(40)
	var rag_node: Node = rig.get("_ragdoll")
	var chest_before: Vector3 = (rig.get("_rag_bodies")["chest"] as Node3D).global_position
	scene.p1_override = FightInput.REAR
	await _frames(1)
	scene.p1_override = 0
	var biggest_jump: float = 0.0
	var last: Vector3 = chest_before
	for k: int in 25:
		await _frames(1)
		if rig.is_ragdolled():
			var c: Vector3 = (rig.get("_rag_bodies")["chest"] as Node3D).global_position
			biggest_jump = maxf(biggest_jump, c.distance_to(last))
			last = c
	_check(s.fighter(1).kd_timer > 0 and s.fighter(1).knockdowns == 1, "a hard shot on the knee is a counted knockdown")
	_check(rig.get("_ragdoll") == rag_node and not bool(rig.get("_kneel_rag")), "the same ragdoll goes limp into it (no rebuild)")
	_check(biggest_jump < 0.12, "no jump when it turns into a knockdown (%.3f m in one frame)" % biggest_jump)
	await _frames(70)
	_check(_y("head") < 0.45, "and he goes down to the canvas (head %.2f m)" % _y("head"))

	# 5. A restart while he's on the knee clears it.
	await _into_kneel(850)
	await _frames(20)
	scene._restart()
	await _frames(3)
	_check(not rig.is_ragdolled() and not bool(rig.get("_kneel_rag")), "a restart clears the kneel")

	print("%d / %d kneel checks passed" % [checks - fails, checks])
	quit(1 if fails > 0 else 0)


func _count(name: String) -> int:
	var n: int = 0
	for g: Array in got:
		if String(g[0]) == name:
			n += 1
	return n
