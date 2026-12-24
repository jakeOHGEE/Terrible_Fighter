## A man throwing a kick takes his head back, close in by half a metre (Fixlist #26, #40). For each of those kicks:
##   table    what the rules think of it (FightConfig.KICK_BACK_MM) is what is drawn
##   punches  every punch and both knees at him in the middle of it: what counts is on him
## Run: godot --headless --fixed-fps 60 --path . -s res://test/check_kick_back.gd
## Parts to run side by side (env KICK_PART): 0 .. 7
extends SceneTree

const FI := preload("res://sim/FightInput.gd")
const MoveDB := preload("res://sim/MoveDB.gd")
const HeadMove := preload("res://sim/HeadMove.gd")
const Reach := preload("res://test/check_reach.gd")
const BodyShape := preload("res://world/BodyShape.gd")
const SolidContact := preload("res://world/SolidContact.gd")

const HIS: Array[int] = [MoveDB.TEEP, MoveDB.REAR_TEEP, MoveDB.LEAD_HIGH_TEEP, MoveDB.REAR_HIGH_TEEP, MoveDB.HEAD_KICK, MoveDB.LEAD_HEAD_KICK,
	MoveDB.BODY_KICK, MoveDB.LEAD_BODY_KICK]
const MINE: Array[int] = [FI.LEAD, FI.REAR, FI.LEAD | FI.MOD_HOOK, FI.REAR | FI.MOD_HOOK, FI.LEAD | FI.MOD_CLOSE, FI.REAR | FI.MOD_CLOSE,
	FI.LEAD | FI.MOD_BODY, FI.REAR | FI.MOD_BODY, FI.LEAD_KNEE_CHORD, FI.REAR_KNEE_CHORD]
const TABLE_CM: float = 9.0  # the drawn head may be this far from where the rules have it
const TOUCH_CM: float = 2.5  # daylight when it counts or in the two frames before it...
const FEW: int = 12          # ...one in this many may be more than that off (his guard or his hips just moving)...
const WORST_CM: float = 9.0  # ...but none by more than this

var scene: Node
var checks: int = 0
var fails: int = 0


func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		fails += 1
	print("  %s  %s" % ["PASS" if ok else "FAIL", what])


func _setup(dist: int, frames: int) -> void:
	scene._restart()
	scene.ai_mode = 0
	scene.p1_override = 0
	scene.p2_override = 0
	scene.sim.fighter(0).pos_y = dist / 2
	scene.sim.fighter(1).pos_y = -dist / 2
	scene._snap_fighters()
	for k: int in frames:
		await physics_frame


func _table(his: int, press: int) -> void:
	var worst: float = 0.0
	var at: String = ""
	for dist: int in [750, 850, 950]:
		await _setup(dist, 14)
		var home: float = 0.0
		for k: int in 60:
			scene.p2_override = press if k == 1 else 0
			await physics_frame
			var f: Object = scene.sim.fighter(1)
			var z: float = scene._rigs[1].part_node("head").global_position.z - f.pos_y * 0.001
			if f.move_id == MoveDB.NONE:
				if k > 5:
					break
				home = z
				continue
			var m: Dictionary = MoveDB.get_move(f.move_id)
			if f.move_frame > int(m["windup"]) + int(m["active"]): # (after that his man has been kicked away)
				break
			var off: float = absf((home - z) * 100.0 - (HeadMove.kick_back(f, dist) - HeadMove.press(f)) * 0.1) # (planted, he is in over his feet by the step-in: the rules count that too)
			if off > worst:
				worst = off
				at = "frame %d at %d mm" % [f.move_frame, dist]
	_check(worst <= TABLE_CM, "%-15s the rules have his head where it is drawn (%.1f cm off at most, %s)" % [MoveDB.get_move(his)["name"], worst, at])


## How far my glove is off his gloves and arms (cm).
func _off_his_arms(side: String) -> float:
	var him: Node3D = scene._rigs[1]
	if not BodyShape.ready() or him.is_ragdolled():
		return 99.0
	var mine: Array = scene._rigs[0].glove_capsule(side)
	var near: float = 0.99
	for his: String in ["lead", "rear"]:
		var g: Array = him.glove_capsule(his)
		var at: PackedVector3Array = SolidContact.nearest(mine[0], mine[1], g[0], g[1])
		near = minf(near, at[0].distance_to(at[1]) - float(mine[2]) - float(g[2]))
		for part: String in [his + "_fore", his + "_upper"]:
			var d: Array = BodyShape.depth(part, (him.get("_parts")[part] as Node3D).global_transform, mine[1], Reach.FAR)
			if not d.is_empty():
				near = minf(near, -float(d[0]) - float(mine[2]))
	return near * 100.0


## How far my knee is off his legs, thighs and shins as they are drawn (cm).
func _off_his_legs(side: String) -> float:
	var him: Node3D = scene._rigs[1]
	if not BodyShape.ready() or him.is_ragdolled():
		return 99.0
	var body: Node3D = scene._rigs[0].get("_body")
	var knee: Vector3 = body.to_global((scene._rigs[0].get("ik_debug")[side + "_leg"] as Array)[1])
	var near: float = -0.99
	for part: String in BodyShape.LEGS:
		var d: Array = BodyShape.depth(part, (him.get("_parts")[part] as Node3D).global_transform, knee, Reach.FAR)
		if not d.is_empty():
			near = maxf(near, float(d[0]) + 0.07 * body.scale.x)
	return -near * 100.0

func _punches(his: int, press: int) -> void:
	var hits: int = 0
	var off: Array[float] = []
	var said: Array[String] = []
	for mine: int in MINE:
		for dist: int in [700, 800, 900]:
			for lead: int in [-6, 1, 5, 9, 15, 23]: # how long after his kick starts the punch starts
				await _setup(dist, 8)
				var near: Array[float] = [99.0, 99.0, 99.0]
				for k: int in 60:
					scene.p1_override = mine if k == 6 + lead else 0
					scene.p2_override = press if k == 6 else 0
					await physics_frame
					var f: Object = scene.sim.fighter(0)
					if f.hitstun > 0 or f.blockstun > 0:
						break
					if f.move_id == MoveDB.NONE:
						continue
					var m: Dictionary = MoveDB.get_move(f.move_id)
					var side: String = "lead" if int(m["limb"]) == MoveDB.LIMB_LEAD_HAND or int(m["limb"]) == MoveDB.LIMB_LEAD_LEG else "rear"
					var is_at: float = Reach.gap_cm(scene._rigs[0], scene._rigs[1], "knee" if MoveDB.is_knee(f.move_id) else "glove", side, int(m["zone"]))
					if MoveDB.is_knee(f.move_id): # (from close in it meets the leg he is bringing up for his kick before it meets his ribs: that is on him too)
						is_at = minf(is_at, _off_his_legs(side))
					else: # (nor does a fist go through the glove or the arm he has in front of him)
						is_at = minf(is_at, _off_his_arms(side))
					near = [is_at, near[0], near[1]]
					if f.move_hit_done == 1:
						if f.move_connected == 1:
							hits += 1
							var gap: float = near.min()
							if scene._rigs[1].is_ragdolled(): # (it put him down: how he stood when it met him is not to be seen any more, only a frame before)
								gap = minf(gap, near[1] - maxf(0.0, near[2] - near[1]))
							if gap > TOUCH_CM:
								off.append(gap)
								said.append("%s %.1f cm at %d mm" % [m["name"], gap, int(Vector2(f.pos_x - scene.sim.fighter(1).pos_x, f.pos_y - scene.sim.fighter(1).pos_y).length())])
						break
	_check(hits >= 10 and off.size() * FEW <= hits and (off.is_empty() or off.max() <= WORST_CM),
		"%-15s what counts on him is on him (%d of %d not) %s" % [MoveDB.get_move(his)["name"], off.size(), hits, ", ".join(said.slice(0, 5))])


func _init() -> void:
	scene = (load("res://world/DebugArena.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	for i: int in 6:
		await physics_frame
	var only: String = OS.get_environment("KICK_PART")
	for i: int in HIS.size():
		if only != "" and int(only) != i:
			continue
		var press: int = 0
		for s: Array in Reach.STRIKES:
			if FI.strike_from(int(s[1]), int(s[1])) == HIS[i]:
				press = int(s[1])
		await _table(HIS[i], press)
		await _punches(HIS[i], press)
	print("%d / %d kick-back checks passed" % [checks - fails, checks])
	quit(1 if fails > 0 else 0)
