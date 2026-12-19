extends SceneTree
## Punches only count when they touch: throws every punch from 0.70 m to 1.45 m and checks that
## whenever the sim counts a hit, the glove is actually touching the target (head or ribs) on
## screen, and that the longest-range hit of each punch is a real contact.
## Run: godot --headless --fixed-fps 60 --path . -s res://test/check_reach.gd
const FI := preload("res://sim/FightInput.gd")
const MoveDB := preload("res://sim/MoveDB.gd")
const TOUCH_CM: float = 3.0 # glove surface within 3 cm of the target surface = touching
func seg_dist(p: Vector3, a: Vector3, b: Vector3) -> float:
	var ab := b - a
	var t := clampf((p - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
	return (p - (a + ab * t)).length()
func gap(att, dfn, side: String, zone: int) -> float:
	var g: Vector3 = (att._parts[side + "_glove"] as Node3D).global_position
	if zone == MoveDB.ZONE_HEAD:
		var h: Node3D = dfn._parts["head"]
		var up: Vector3 = h.global_transform.basis.y.normalized() * 0.135 * 0.6
		return seg_dist(g, h.global_position - up, h.global_position + up) - 0.105 - 0.085
	var c: Node3D = dfn._parts["chest"]
	var up2: Vector3 = c.global_transform.basis.y.normalized() * 0.17
	return seg_dist(g, c.global_position - up2, c.global_position + up2) - 0.13 - 0.085
func _init() -> void:
	var scene: Node = (load("res://world/DebugArena.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	for i in 4: await physics_frame
	var moves := {"jab": [FI.LEAD, "lead"], "cross": [FI.REAR, "rear"], "lhook": [FI.LEAD | FI.MOD_HOOK, "lead"],
		"rhook": [FI.REAR | FI.MOD_HOOK, "rear"], "lupper": [FI.LEAD | FI.MOD_CLOSE, "lead"],
		"rupper": [FI.REAR | FI.MOD_CLOSE, "rear"], "bjab": [FI.LEAD | FI.MOD_BODY, "lead"], "bcross": [FI.REAR | FI.MOD_BODY, "rear"]}
	var fails := 0
	for name in moves:
		var line := "%-7s" % name
		var worst_hit := -99.0
		for dist in range(700, 1700, 50):
			scene._restart(); scene.ai_mode = 0
			scene.sim.fighter(0).pos_y = dist / 2; scene.sim.fighter(1).pos_y = -dist / 2
			scene._snap_fighters()
			for k in 12: await physics_frame
			var hit := false; var best := 99.0; var at_hit := 99.0
			var a = scene._rigs[0]; var d = scene._rigs[1]
			for k in range(1, 50):
				scene.p1_override = moves[name][0] if k == 2 else 0
				var f = scene.sim.fighter(0)
				await physics_frame
				await process_frame
				if f.move_id == -1: continue
				var m: Dictionary = MoveDB.get_move(f.move_id)
				var gp: float = gap(a, d, moves[name][1], int(m["zone"])) * 100.0
				if MoveDB.is_active(f.move_id, f.move_frame): best = minf(best, gp)
				if scene.sim.fighter(1).hitstun > 0 and not hit:
					hit = true; at_hit = gp
			line += " %d:%s%.0f" % [dist / 10, "H" if hit else "-", at_hit if hit else best]
			if hit: worst_hit = maxf(worst_hit, at_hit)
		var ok: bool = worst_hit <= TOUCH_CM
		if not ok: fails += 1
		print("  %s  %-7s furthest-from-target counted hit: %.1f cm gap   (%s)" % ["PASS" if ok else "FAIL", name, worst_hit, line])
	print("%d / %d punches only count on contact" % [moves.size() - fails, moves.size()])
	quit(1 if fails > 0 else 0)
