extends SceneTree
## Feet that stand still stay where they are: a foot about to step lifts from where it stood, however far behind him it is, a shove doesn't
## throw it along the canvas, and the foot he kicks from doesn't hop about. That leg is as straight in a left kick as in a right one, and
## his feet never come together when he turns round quickly.
## Run: godot --headless --fixed-fps 60 --path . -s res://test/check_feet_still.gd
const FI := preload("res://sim/FightInput.gd")
const MoveDB := preload("res://sim/MoveDB.gd")
const FIRST_CM: float = 1.0     # a foot goes in the frame it lifts
const SHOVE_CM: float = 7.0     # ... in one frame of a hard shove (he himself goes 5)
const STAND_CM: float = 4.0     # the standing foot of a kick in one frame (it steps up under him, and turns)
const STEP_CM: float = 8.0      # ... finishing a step he was in the middle of
const APART_CM: float = 48.0    # between the ankles
# name, right leg, left leg, deg the standing knee may be bent more in the left one (the high teep has to have that foot right under him)
const PAIRS: Array = [["leg kick", FI.KICK_REAR, FI.KICK_LEAD, 13.0], ["body kick", FI.KICK_REAR | FI.MOD_BODY, FI.KICK_LEAD | FI.MOD_BODY, 13.0],
	["head kick", FI.KICK_REAR | FI.MOD_HOOK, FI.KICK_LEAD | FI.MOD_HOOK, 13.0], ["high teep", FI.REAR_HIGH_TEEP_CHORD, FI.HIGH_TEEP_CHORD, 21.0]]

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
	for i: int in 6:
		await process_frame
	rig = scene._rigs[0]
	for side: String in ["lead", "rear"]:
		for behind: float in [0.2, 0.3, 0.38]:
			await _begin(2400)
			rig._feet[side]["planted"] += Vector3(0, 0, behind if side == "rear" else -behind)
			var stood: Vector3 = rig._feet[side]["planted"]
			var first: float = -1.0
			for k: int in 12:
				await process_frame
				if first < 0.0 and float(rig._feet[side]["t"]) >= 0.0:
					first = _flat(rig._foot_world(side) - stood)
			_check(first >= 0.0 and first <= FIRST_CM, "%s foot %.0f cm off its spot: goes %.1f cm in the frame it lifts" % [side, behind * 100.0, first])
	for behind: float in [0.2, 0.45]:
		await _begin(2400)
		rig._feet["rear"]["planted"] += Vector3(0, 0, -behind)
		var at: Vector3 = rig._feet["rear"]["planted"]
		scene.sim.fighter(0).push_y = 200
		var far: float = 0.0
		for k: int in 12:
			await process_frame
			if float(rig._feet["rear"]["t"]) > 0.0:
				break
			far = maxf(far, _flat(rig._foot_world("rear") - at))
			at = rig._foot_world("rear")
		_check(far <= SHOVE_CM, "shoved with a foot %.0f cm off its spot: it goes %.1f cm in one frame at most" % [behind * 100.0, far])
	for pair: Array in PAIRS:
		var right: Vector3 = Vector3.ZERO
		var left: Vector3 = Vector3.ZERO
		for walk: int in [0, FI.MOVE_FWD, FI.MOVE_BACK]:
			var r: Vector3 = await _kick(int(pair[1]), walk)
			var l: Vector3 = await _kick(int(pair[2]), walk)
			right = Vector3(right.x + r.x / 3.0, maxf(right.y, r.y), maxf(right.z, r.z))
			left = Vector3(left.x + l.x / 3.0, maxf(left.y, l.y), maxf(left.z, l.z))
		_check(left.x <= right.x + float(pair[3]), "%s: standing knee bent %.0f deg on the right leg's, %.0f on the left leg's" % [pair[0], right.x, left.x])
		_check(maxf(right.y, left.y) <= STAND_CM and maxf(right.z, left.z) <= STEP_CM, "%s: the foot he stands on goes %.1f / %.1f cm in one frame at most, %.1f / %.1f in a step" % [pair[0],
			right.y, left.y, right.z, left.z])
	for every: int in [8, 12, 16, 24]:
		var near: float = 999.0
		for way: Array in [[FI.MOVE_FWD, FI.MOVE_BACK], [FI.MOVE_FWD | FI.MOVE_LEFT, FI.MOVE_BACK | FI.MOVE_RIGHT], [FI.MOVE_RIGHT, FI.MOVE_BACK, FI.MOVE_LEFT, FI.MOVE_FWD]]:
			await _begin(2000)
			for k: int in 300:
				scene.p1_override = int(way[(k / every) % way.size()])
				await process_frame
				near = minf(near, _flat(_ankle("lead") - _ankle("rear")))
		_check(near >= APART_CM, "another way every %d frames: his feet are never nearer than %.0f cm" % [every, near])
	print("%d / %d still feet checks passed" % [checks - fails, checks])
	quit(1 if fails > 0 else 0)


func _begin(apart: int) -> void:
	scene._restart()
	scene.ai_mode = 0
	scene.p1_override = 0
	scene.p2_override = 0
	scene.sim.fighter(0).pos_y = apart / 2
	scene.sim.fighter(1).pos_y = -apart / 2
	scene._snap_fighters()
	for k: int in 10:
		await process_frame


## Where the ankle is drawn (world).
func _ankle(side: String) -> Vector3:
	return rig._body.to_global(rig.ik_debug[side + "_leg"][2])


func _flat(d: Vector3) -> float:
	return Vector2(d.x, d.z).length() * 100.0


## One kick at a man in range: x = how far the standing knee is bent on average while the kick is on him (deg), y = the most that foot goes
## along the canvas in one frame standing (cm), z = and in the air.
func _kick(press: int, walk: int) -> Vector3:
	await _begin(1050)
	var bent: float = 0.0
	var n: int = 0
	var far: float = 0.0
	var step: float = 0.0
	var stood: bool = false
	var was: Vector3 = Vector3.INF
	for k: int in 70:
		scene.p1_override = walk if k < 14 else press if k < 16 else 0
		await process_frame
		var id: int = scene.sim.fighter(0).move_id
		if id == MoveDB.NONE or not MoveDB.is_kick(id):
			continue
		var side: String = "rear" if int(MoveDB.get_move(id)["limb"]) == MoveDB.LIMB_LEAD_LEG else "lead"
		var stands: bool = float(rig._feet[side]["t"]) < 0.0
		if was != Vector3.INF and stood and stands:
			far = maxf(far, _flat(_ankle(side) - was))
		elif was != Vector3.INF:
			step = maxf(step, _flat(_ankle(side) - was))
		was = _ankle(side)
		stood = stands
		if MoveDB.is_active(id, scene.sim.fighter(0).move_frame):
			var leg: Array = rig.ik_debug[side + "_leg"]
			bent += 180.0 - rad_to_deg((leg[0] - leg[1]).angle_to(leg[2] - leg[1]))
			n += 1
	return Vector3(bent / maxf(1.0, n), far, step)