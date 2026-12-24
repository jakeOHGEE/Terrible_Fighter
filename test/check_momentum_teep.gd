## Momentum teep (thrown walking forward): it reaches as far as the drawn leg really does.
## Walks in and throws from every distance, for both legs:
##   - it lands from much further out than a standing one, exactly as far as FightConfig says;
##   - whenever the sim counts it the sole, as drawn, is on him (TOUCH_CM), and a miss stays clear (MISS_CM);
##   - the leg is never longer than it is, hangs on the hip, and is straight at the end of its reach;
##   - a standing teep still lands from where it always did.
## Run: godot --headless --fixed-fps 60 --path . -s res://test/check_momentum_teep.gd
## (parts, to run side by side: env SURGE_PART = 1 Middle, 2 Light and Heavy, 3 against a moving or guarding man)
extends SceneTree

const FI := preload("res://sim/FightInput.gd")
const MoveDB := preload("res://sim/MoveDB.gd")
const Cfg := preload("res://sim/FightConfig.gd")
const Reach := preload("res://test/check_reach.gd")
const Rig := preload("res://world/FighterRig.gd")
const TOUCH_CM: float = 3.0
const MISS_CM: float = 1.0
const WALK: int = 14            # frames of walking in before the button
const STRAIGHT_DEG: float = 130.0
const LEGS: Array = [["left", FI.TEEP_CHORD, MoveDB.TEEP], ["right", FI.REAR_TEEP_CHORD, MoveDB.REAR_TEEP]]

var scene: Node
var fails: int = 0
var checks: int = 0


func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		fails += 1
	print("  %s  %s" % ["PASS" if ok else "FAIL", what])


func _weights(a: int, b: int) -> void:
	for i: int in 2:
		scene.weight_classes[i] = [a, b][i]
		scene._rigs[i].set_weight_class([a, b][i])


## One teep from `start` mm apart. {hit, blocked, dist: mm when it was decided, gap: cm then, best: closest cm
## while it could land, knee: deg then, surge, long: worst leg length error (m), off_hip: m from hip to thigh}.
func _throw(leg: Array, start: int, walk: int, p2: int = 0) -> Dictionary:
	scene._restart()
	scene.ai_mode = 0
	scene.p1_override = 0
	scene.p2_override = 0
	scene.sim.fighter(0).pos_y = start / 2
	scene.sim.fighter(1).pos_y = -(start - start / 2)
	scene._snap_fighters()
	for k: int in 10:
		await physics_frame
	var a: Node3D = scene._rigs[0]
	var d: Node3D = scene._rigs[1]
	var side: String = "lead" if leg[0] == "left" else "rear"
	var out: Dictionary = {"hit": false, "blocked": false, "dist": 0.0, "gap": 99.0, "best": 99.0, "knee": 0.0, "surge": false, "long": 0.0, "off_hip": 0.0}
	for k: int in range(1, walk + 45):
		scene.p1_override = FI.MOVE_FWD if k <= walk else (int(leg[1]) if k == walk + 1 else 0)
		scene.p2_override = p2
		await physics_frame
		await process_frame
		var f: Object = scene.sim.fighter(0)
		var o: Object = scene.sim.fighter(1)
		if f.move_id != int(leg[2]):
			if k > walk + 3:
				break
			continue
		out["surge"] = out["surge"] or f.move_surge != 0
		var bones: Array = a.get("ik_debug")[side + "_leg"]
		out["long"] = maxf(float(out["long"]), maxf(absf(((bones[1] as Vector3) - bones[0]).length() - Rig.THIGH), absf(((bones[2] as Vector3) - bones[1]).length() - Rig.SHIN)))
		var thigh: MeshInstance3D = a.get("_parts")[side + "_thigh"]
		var pelvis: Node3D = a.get("_parts")["pelvis"]
		var hip_w: Vector3 = (a.get("_body") as Node3D).to_global(bones[0])
		var up: Vector3 = thigh.global_transform.basis.y * ((thigh.mesh as CapsuleMesh).height * 0.5 - (thigh.mesh as CapsuleMesh).radius)
		var top: float = minf((thigh.global_position + up).distance_to(hip_w), (thigh.global_position - up).distance_to(hip_w))
		out["off_hip"] = maxf(float(out["off_hip"]), maxf(top, pelvis.global_position.distance_to(hip_w) - 0.12))
		var gap: float = Reach.gap_cm(a, d, "sole", side, MoveDB.ZONE_BODY)
		if MoveDB.is_active(f.move_id, f.move_frame):
			out["best"] = minf(float(out["best"]), gap)
		if float(out["dist"]) == 0.0 and (o.hitstun > 0 or o.blockstun > 0 or f.move_hit_done == 1):
			out["hit"] = o.hitstun > 0
			out["blocked"] = o.blockstun > 0
			out["dist"] = Vector2(f.pos_x - o.pos_x, f.pos_y - o.pos_y).length()
			out["gap"] = gap
			out["knee"] = rad_to_deg(((bones[0] as Vector3) - bones[1]).angle_to((bones[2] as Vector3) - bones[1]))
	return out


## Every distance for one leg. `name` says who against whom.
func _sweep(leg: Array, name: String, wc: int, step: int) -> void:
	var range_mm: int = int(MoveDB.get_move(leg[2])["range_mm"]) + int(Cfg.MOMENTUM_TEEP_REACH_MM[0 if leg[0] == "left" else 1][wc])
	var worst_hit: float = -99.0
	var worst_miss: float = 99.0
	var furthest: float = 0.0
	var nearest_miss: float = 9999.0
	var knee: float = 0.0
	var longest: float = 0.0
	var off_hip: float = 0.0
	var surge: bool = true
	# (Walking in and gliding on through it cover about this much; the right one takes longer.)
	var covers: int = 525 if leg[0] == "left" else 575
	for start: int in range(range_mm + covers - 325, range_mm + covers + 130, step):
		var r: Dictionary = await _throw(leg, start, WALK)
		surge = surge and bool(r["surge"])
		longest = maxf(longest, float(r["long"]))
		off_hip = maxf(off_hip, float(r["off_hip"]))
		if bool(r["hit"]):
			worst_hit = maxf(worst_hit, float(r["gap"]))
			if float(r["dist"]) > furthest:
				furthest = r["dist"]
				knee = r["knee"]
		else:
			worst_miss = minf(worst_miss, float(r["best"]))
			nearest_miss = minf(nearest_miss, float(r["dist"]))
	print("%s, %s leg:" % [name, leg[0]])
	_check(surge and furthest > range_mm - step - 2 and furthest <= range_mm and nearest_miss > range_mm,
		"lands out to %.0f mm (range %d, a standing one %d), misses from %.0f" % [furthest, range_mm, int(MoveDB.get_move(leg[2])["range_mm"]), nearest_miss])
	_check(worst_hit <= TOUCH_CM, "the sole is on him every time it counts (worst %.1f cm)" % worst_hit)
	_check(worst_miss > MISS_CM, "out of reach it stays clear of him (closest %.1f cm)" % worst_miss)
	_check(longest < 0.002 and off_hip < 0.08, "the leg keeps its length (%.1f mm off) and stays on the hip (%.1f cm)" % [longest * 1000.0, off_hip * 100.0])
	# (Heavies get no more than a middleweight's range though their legs are longer: theirs stays a little bent.)
	_check(knee >= (STRAIGHT_DEG if wc < 2 else STRAIGHT_DEG - 15.0), "at the end of its reach the leg is out straight (knee %.0f deg)" % knee)


func _init() -> void:
	scene = (load("res://world/DebugArena.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	for i: int in 4:
		await physics_frame
	if scene.menu_open:
		scene.start_fight()
	_weights(1, 1)
	var part: String = OS.get_environment("SURGE_PART")
	if part == "" or part == "1":
		for leg: Array in LEGS:
			await _sweep(leg, "Middle v Middle", 1, 25)
			var near: Dictionary = await _throw(leg, 1140, 0)
			var far: Dictionary = await _throw(leg, 1170, 0)
			_check(bool(near["hit"]) and not bool(near["surge"]) and not bool(far["hit"]) and float(near["gap"]) <= TOUCH_CM,
				"standing still it is the old teep: lands from 1140 mm, not from 1170")
	if part == "" or part == "2":
		for c: Array in [["Light v Heavy", 0, 2], ["Heavy v Light", 2, 0]]:
			_weights(c[1], c[2])
			for leg: Array in LEGS:
				await _sweep(leg, c[0], c[1], 40)
		_weights(1, 1)
	if part == "" or part == "3":
		print("Against a man who does something:")
		for c: Array in [["walking back", FI.MOVE_BACK], ["walking in", FI.MOVE_FWD], ["circling", FI.MOVE_RIGHT], ["leaning back", FI.head_bits(0, -100)],
				["dipping", FI.head_bits(0, 100)], ["slipped left", FI.head_bits(-100, 0)], ["high guard", FI.BLOCK]]:
			for leg: Array in LEGS:
				var hits: int = 0
				var worst: float = -99.0
				var long: float = 0.0
				var first: int = 1150 if c[0] == "walking back" else 1500 # (he is out of it before it lands from further away)
				for start: int in range(first, first + 600, 50):
					var r: Dictionary = await _throw(leg, start, WALK, c[1])
					long = maxf(long, float(r["long"]))
					if bool(r["hit"]):
						hits += 1
						worst = maxf(worst, float(r["gap"]))
				_check(hits >= 3 and worst <= TOUCH_CM and long < 0.002, "%-13s %-5s leg: %2d land, the sole on him each time (worst %.1f cm)" % [c[0], leg[0], hits, worst])
	print("%d / %d momentum teep checks passed" % [checks - fails, checks])
	quit(1 if fails > 0 else 0)
