extends SceneTree
const FI := preload("res://sim/FightInput.gd")
## Joint-limit check for the animated rig, across every strike and a minute of hit reactions.
## Run: godot --headless --fixed-fps 60 --path . -s res://test/check_joints.gd
# Joint sanity across every strike and hit reactions. Legs are in body space, arms in pivot
# space; everything is converted to the pivot (pelvis/torso) frame: -Z forward, +X = rear side.
var worst := {}
func note(key: String, val: float, tag: String, bigger_is_worse: bool = true) -> void:
	var mv: String = tag.split("@")[0].split(" ")[0]
	var k2: String = key.substr(0, 12) + "|" + mv
	if not worst.has(k2) or (val > worst[k2][0] if bigger_is_worse else val < worst[k2][0]):
		worst[k2] = [val, tag]
	if not worst.has(key) or (val > worst[key][0] if bigger_is_worse else val < worst[key][0]):
		worst[key] = [val, tag]
func measure(rig, tag: String) -> void:
	var piv: Node3D = rig._pivot
	var body: Node3D = rig._body
	for side in ["lead", "rear"]:
		if rig.ik_debug.has(side + "_leg"):
			var L: Array = rig.ik_debug[side + "_leg"]
			var h: Vector3 = piv.to_local(body.to_global(L[0]))
			var k: Vector3 = piv.to_local(body.to_global(L[1]))
			var f: Vector3 = piv.to_local(body.to_global(L[2]))
			var line: Vector3 = (f - h).normalized()
			var b: Vector3 = (k - h) - line * (k - h).dot(line)
			var ang: float = rad_to_deg((h - k).angle_to(f - k))
			if b.length() > 0.02:
				note("knee bends backward (dot fwd, -1 worst)", b.normalized().dot(Vector3(0, 0, -1)), tag, false)
			note("knee interior angle min (deg)", ang, tag, false)
			var thigh: Vector3 = (k - h).normalized()
			note("thigh behind hip (dot back)", thigh.dot(Vector3(0, 0, 1)), tag)
		if rig.ik_debug.has(side + "_arm"):
			var A: Array = rig.ik_debug[side + "_arm"]
			var s: Vector3 = A[0]; var e: Vector3 = A[1]; var w: Vector3 = A[2]
			var line2: Vector3 = ((A[3] as Vector3) - s).normalized() # shoulder to wrist: the hand can bend off it
			var b2: Vector3 = (e - s) - line2 * (e - s).dot(line2)
			var outward: Vector3 = Vector3(-1, 0, 0) if side == "lead" else Vector3(1, 0, 0)
			var allowed: Vector3 = (outward + Vector3(0, -0.6, 0) + Vector3(0, 0, 0.4)).normalized()
			if b2.length() > 0.02:
				note("elbow bends inward-up (dot allowed, -1 worst)", b2.normalized().dot(allowed), tag, false)
			note("hand behind shoulder (m)", w.z - s.z, tag)
			var cross: float = w.x if side == "lead" else -w.x
			# A punch aimed onto the opponent's chin may finish across the centre line (hooks);
			# measure how far past the allowance for that moment it goes.
			var aim_w: float = float(rig._aim_w.get(side, 0.0)) if rig._aim_w != null else 0.0
			var allowance: float = lerpf(rig.HAND_CROSS_MAX, rig.AIM_CROSS_MAX, aim_w)
			note("hand crossed past centre (m)", cross - (allowance - rig.HAND_CROSS_MAX), tag)
func _init() -> void:
	var scene: Node = (load("res://world/DebugArena.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	for i in 4: await physics_frame
	scene.ai_mode = 0
	var moves := {"jab": FI.LEAD, "cross": FI.REAR, "lhook": FI.LEAD | FI.MOD_HOOK, "rhook": FI.REAR | FI.MOD_HOOK,
		"lupper": FI.LEAD | FI.MOD_CLOSE, "rupper": FI.REAR | FI.MOD_CLOSE, "bjab": FI.LEAD | FI.MOD_BODY,
		"bcross": FI.REAR | FI.MOD_BODY, "teep": FI.TEEP_CHORD, "rteep": FI.REAR_TEEP_CHORD, "legkick": FI.KICK_REAR, "llegkick": FI.KICK_LEAD,
		"lbodykick": FI.KICK_LEAD | FI.MOD_BODY, "lheadkick": FI.KICK_LEAD | FI.MOD_HOOK,
		"knee": FI.REAR_KNEE_CHORD, "high teep": FI.HIGH_TEEP_CHORD, "rear high teep": FI.REAR_HIGH_TEEP_CHORD, "push": FI.PUSH_OFF_CHORD, "bodykick": FI.KICK_REAR | FI.MOD_BODY, "headkick": FI.KICK_REAR | FI.MOD_HOOK}
	for name in moves:
		for dist in [800, 1200, 1800]:
			scene._restart(); scene.ai_mode = 0
			scene.sim.fighter(0).pos_y = dist / 2; scene.sim.fighter(1).pos_y = -dist / 2
			scene._snap_fighters()
			for k in range(1, 75):
				scene.p1_override = moves[name] if k == 2 else 0
				await process_frame
				measure(scene._rigs[0], "%s@%d f%d" % [name, dist, k])
	# Hit reactions: AI Champion beats on an idle P1 (P1 rig measured).
	scene._restart(); scene.ai_mode = 2; scene._set_ai_level(4)
	scene.p1_override = 0
	for k in 1500:
		await process_frame
		var f = scene.sim.fighter(0)
		if f.kd_timer == 0 and f.is_ko == 0 and scene._rigs[0]._ragdoll == null:
			measure(scene._rigs[0], "hit-reactions f%d" % k)
	# Limits (with a little slack for float error): see the joint-limit consts in FighterRig.gd.
	var checks: Array = [
		["knee bends backward (dot fwd, -1 worst)", -0.11, false],
		["thigh behind hip (dot back)", 0.41, true],
		["elbow bends inward-up (dot allowed, -1 worst)", -0.06, false],
		["hand behind shoulder (m)", 0.125, true],
		["hand crossed past centre (m)", 0.125, true],
	]
	var failed: int = 0
	for c in checks:
		var w: Array = worst[c[0]]
		var bad: bool = float(w[0]) > float(c[1]) if c[2] else float(w[0]) < float(c[1])
		print("  %s  %-45s %7.3f  (worst at %s)" % ["FAIL" if bad else "PASS", c[0], w[0], w[1]])
		if bad:
			failed += 1
	print("%d / %d joint checks passed" % [checks.size() - failed, checks.size()])
	quit(1 if failed > 0 else 0)
