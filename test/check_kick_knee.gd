## A kicking knee never bends the wrong way: body and head kicks, both legs, at every distance, against a
## standing, blocking, ducking and slipping opponent, on the move and out of a jab. While the leg is up
## the knee sits above the line from hip to foot (under it = the shin sticking up from a level thigh,
## as in the owner's screenshot) and the thigh is never jammed up against his own chest.
## One distance is not enough: the fault came and went with the range.
## Run: godot --headless --fixed-fps 60 --path . -s res://test/check_kick_knee.gd
extends SceneTree

const FI := preload("res://sim/FightInput.gd")
const UNDER_MAX: float = 0.02  # m the knee may be under the hip-foot line
const STEEP_MAX: float = 62.0  # deg the thigh may point up
const KICKS: Array = [["right high kick", FI.KICK_REAR | FI.MOD_HOOK, "rear_leg"], ["right body kick", FI.KICK_REAR | FI.MOD_BODY, "rear_leg"],
	["left high kick", FI.KICK_LEAD | FI.MOD_HOOK, "lead_leg"], ["left body kick", FI.KICK_LEAD | FI.MOD_BODY, "lead_leg"]]
# name, held by the kicker, pressed by the opponent
const SITUATIONS: Array = [["standing", 0, 0], ["blocking", 0, FI.BLOCK], ["ducking", 0, FI.DUCK], ["slipping", 0, FI.SLIP_LEFT],
	["walking in", FI.MOVE_FWD, 0], ["backing off", FI.MOVE_BACK, 0], ["circling left", FI.MOVE_LEFT, 0], ["circling right", FI.MOVE_RIGHT, 0],
	["after a jab", -1, 0]]
const DISTANCES: Array = [600, 900, 1100, 1250, 1500]


func _init() -> void:
	var scene: Node = (load("res://world/DebugArena.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	for i in 4:
		await physics_frame
	var fails: int = 0
	for kick: Array in KICKS:
		var bad: Array = []
		var seen: int = 0
		var lowest: float = 9.0
		var steepest: float = 0.0
		for sit: Array in SITUATIONS:
			for dist: int in DISTANCES:
				var r: Vector2 = await _kick(scene, kick, sit, dist)
				if r.x < 8.0:
					seen += 1
				lowest = minf(lowest, r.x)
				steepest = maxf(steepest, r.y)
				if r.x < -UNDER_MAX or r.y > STEEP_MAX:
					bad.append("%s %d mm" % [sit[0], dist])
		var ok: bool = bad.is_empty() and seen >= SITUATIONS.size() * DISTANCES.size() * 0.8
		if not ok:
			fails += 1
		print("  %s  %s: %d kicks, knee at worst %.1f cm above the leg line, thigh at most %.0f deg up %s" % ["PASS" if ok else "FAIL",
			kick[0], seen, lowest * 100.0, steepest, "" if bad.is_empty() else "- wrong in %d: %s" % [bad.size(), ", ".join(bad.slice(0, 6))]])
	print("%d / %d kick knee checks passed" % [KICKS.size() - fails, KICKS.size()])
	quit(1 if fails > 0 else 0)


## One kick: x = lowest the knee got relative to the hip-foot line (m), y = steepest thigh (deg).
func _kick(scene: Node, kick: Array, sit: Array, dist: int) -> Vector2:
	scene._restart()
	scene.ai_mode = 0
	scene.p1_override = 0
	scene.p2_override = 0
	scene.sim.fighter(0).pos_y = dist / 2
	scene.sim.fighter(1).pos_y = -dist / 2
	scene._snap_fighters()
	for k in 6:
		await physics_frame
	var out: Vector2 = Vector2(9.0, 0.0)
	var start: int = 2 if int(sit[1]) == 0 else 12
	for k in range(1, start + 56):
		var b: int = maxi(0, int(sit[1]))
		if int(sit[1]) == -1 and k == 2:
			b = FI.LEAD
		if k == start:
			b |= int(kick[1])
		scene.p1_override = b
		scene.p2_override = int(sit[2]) if int(sit[2]) == FI.BLOCK or k == start + 10 else 0
		await physics_frame
		await process_frame
		if k <= start:
			continue
		var leg: Array = scene._rigs[0].ik_debug[kick[2]]
		var thigh: Vector3 = leg[1] - leg[0]
		var line: Vector3 = leg[2] - leg[0]
		if line.y < -0.25:
			continue # leg not up yet
		var d: Vector3 = line.normalized()
		out.x = minf(out.x, (thigh - d * thigh.dot(d)).y)
		out.y = maxf(out.y, rad_to_deg(asin(clampf(thigh.normalized().y, -1.0, 1.0))))
	return out