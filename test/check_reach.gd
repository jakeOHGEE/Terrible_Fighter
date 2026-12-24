## Strikes only count on contact: throws every strike from 0.60 m to 1.60 m and checks that
## whenever the sim counts a hit, the striking part is actually touching the target on screen
## (glove for punches, shin or instep for round kicks, sole for the teep, knee for the knee).
## Also prints each strike's furthest touching distance, for tuning ranges.
## Run: godot --headless --fixed-fps 60 --path . -s res://test/check_reach.gd
extends SceneTree

const FI := preload("res://sim/FightInput.gd")
const MoveDB := preload("res://sim/MoveDB.gd")
const BodyShape := preload("res://world/BodyShape.gd")
const GloveMesh := preload("res://world/GloveMesh.gd")
const TOUCH_CM: float = 3.0 # contact surface within 3 cm of the target surface = touching

const STRIKES: Array = [
	["jab", FI.LEAD, "glove"], ["cross", FI.REAR, "glove"],
	["lead hook", FI.LEAD | FI.MOD_HOOK, "glove"], ["rear hook", FI.REAR | FI.MOD_HOOK, "glove"],
	["lead upper", FI.LEAD | FI.MOD_CLOSE, "glove"], ["rear upper", FI.REAR | FI.MOD_CLOSE, "glove"],
	["body jab", FI.LEAD | FI.MOD_BODY, "glove"], ["body cross", FI.REAR | FI.MOD_BODY, "glove"],
	["teep", FI.TEEP_CHORD, "sole"], ["rear teep", FI.REAR_TEEP_CHORD, "sole"], ["knee", FI.REAR_KNEE_CHORD, "knee"],
	["high teep", FI.HIGH_TEEP_CHORD, "sole"], ["rear high teep", FI.REAR_HIGH_TEEP_CHORD, "sole"],
	["lead knee", FI.LEAD_KNEE_CHORD, "knee"],
	["leg kick", FI.KICK_REAR, "shin"], ["body kick", FI.KICK_REAR | FI.MOD_BODY, "shin"],
	["head kick", FI.KICK_REAR | FI.MOD_HOOK, "shin"], ["lead leg kick", FI.KICK_LEAD, "shin"],
	["lead body kick", FI.KICK_LEAD | FI.MOD_BODY, "shin"], ["lead head kick", FI.KICK_LEAD | FI.MOD_HOOK, "shin"],
]


static func seg_seg(p1: Vector3, q1: Vector3, p2: Vector3, q2: Vector3) -> float:
	var pts: PackedVector3Array = Geometry3D.get_closest_points_between_segments(p1, q1, p2, q2)
	return pts[0].distance_to(pts[1])


## The target as a capsule: [a, b, radius] in world space.
static func target_capsule(dfn: Node3D, zone: int) -> Array:
	var parts: Dictionary = dfn.get("_parts")
	if zone == MoveDB.ZONE_HEAD:
		var h: Node3D = parts["head"]
		var up: Vector3 = h.global_transform.basis.y.normalized() * 0.08
		return [h.global_position - up, h.global_position + up, 0.105]
	if zone == MoveDB.ZONE_BODY:
		var c: Node3D = parts["chest"]
		var up2: Vector3 = c.global_transform.basis.y.normalized()
		# Ribs down to the belt line (the teep lands on the stomach).
		return [c.global_position - up2 * 0.3, c.global_position + up2 * 0.17, 0.13]
	var t: Node3D = parts["lead_thigh"]
	var up3: Vector3 = t.global_transform.basis.y.normalized() * 0.22
	return [t.global_position - up3, t.global_position + up3, 0.08]


const ZONE_PARTS: Array = [["head", "neck"], ["chest", "pelvis"], ["lead_thigh", "rear_thigh", "lead_shin", "rear_shin"]]
const FAR: float = 0.14 # m from his skin up to which the drawn body is asked; further off the simple shapes do


## Gap in cm between the striking part's surface and the target's surface (negative = sinking in). Close to him it is his skin as it is
## drawn (world/BodyShape.gd, what the rig stops a limb on), further off the simple shape of the target.
static func gap_cm(att: Node3D, dfn: Node3D, part: String, side: String, zone: int) -> float:
	var rough: float = _capsule_gap_cm(att, dfn, part, side, zone)
	BodyShape.read(att.get("_human"))
	if not BodyShape.ready() or dfn.call("is_ragdolled") or rough > 25.0:
		return rough
	var body: Node3D = att.get("_body")
	var k: float = body.scale.x
	var pts: Array = [] # [point, radius]
	if part == "glove":
		var g: Transform3D = (att.get("_parts")[side + "_glove"] as Node3D).global_transform
		var up: Vector3 = g.basis.y.normalized() * (GloveMesh.HALF_LEN - GloveMesh.RADIUS) * k
		pts = [[g.origin + up, GloveMesh.RADIUS * k], [g.origin, GloveMesh.RADIUS * k], [g.origin - up, GloveMesh.RADIUS * k]]
	else:
		var leg: Array = att.get("ik_debug")[side + "_leg"]
		var knee: Vector3 = body.to_global(leg[1])
		var ankle: Vector3 = body.to_global(leg[2])
		if part == "knee":
			pts = [[knee, 0.07 * k]]
		elif part == "sole":
			var ft: MeshInstance3D = att.get("_parts")[side + "_foot"]
			var up_f: Vector3 = ft.global_transform.basis.y * ((ft.mesh as CapsuleMesh).height * 0.5 - (ft.mesh as CapsuleMesh).radius)
			for e: float in [-0.8, -0.1, 0.6]:
				pts.append([ft.global_position + up_f * e, 0.042 * k])
		else:
			for s: Array in [[0.33, 0.062], [0.5, 0.056], [0.66, 0.05], [0.83, 0.042], [1.0, 0.04]]:
				pts.append([knee.lerp(ankle, s[0]), float(s[1]) * k])
			var ft: MeshInstance3D = att.get("_parts")[side + "_foot"] # (and the foot, where it is drawn)
			var up_f: Vector3 = ft.global_transform.basis.y * ((ft.mesh as CapsuleMesh).height * 0.5 - (ft.mesh as CapsuleMesh).radius)
			for e: float in [-0.8, -0.1, 0.6]:
				pts.append([ft.global_position + up_f * e, 0.042 * k])
	var near: float = -INF
	for his: String in ZONE_PARTS[zone]:
		var xf: Transform3D = (dfn.get("_parts")[his] as Node3D).global_transform
		for p: Array in pts:
			var d: Array = BodyShape.depth(his, xf, p[0], FAR)
			if not d.is_empty():
				near = maxf(near, float(d[0]) + float(p[1]))
	return -near * 100.0 if near > -FAR else maxf(rough, 0.0)


## The same against the simple shapes only.
static func _capsule_gap_cm(att: Node3D, dfn: Node3D, part: String, side: String, zone: int) -> float:
	var tc: Array = target_capsule(dfn, zone)
	var body: Node3D = att.get("_body")
	if part == "glove":
		var g: Vector3 = (att.get("_parts")[side + "_glove"] as Node3D).global_position
		return (seg_seg(g, g, tc[0], tc[1]) - 0.085 - float(tc[2])) * 100.0
	var leg: Array = att.get("ik_debug")[side + "_leg"]
	var knee: Vector3 = body.to_global(leg[1])
	var ankle: Vector3 = body.to_global(leg[2])
	if part == "knee":
		return (seg_seg(knee, knee, tc[0], tc[1]) - 0.07 - float(tc[2])) * 100.0
	if part == "sole":
		# The foot as it is drawn: toes pulled up, heel to toe.
		var ft: MeshInstance3D = att.get("_parts")[side + "_foot"]
		var up_f: Vector3 = ft.global_transform.basis.y * ((ft.mesh as CapsuleMesh).height * 0.5 - (ft.mesh as CapsuleMesh).radius)
		return (seg_seg(ft.global_position - up_f, ft.global_position + up_f, tc[0], tc[1]) - 0.045 - float(tc[2])) * 100.0
	# Round kick: anywhere from the middle of the shin down through the instep (the foot,
	# pointed, carries on about 12 cm past the ankle).
	var shin_top: Vector3 = knee.lerp(ankle, 0.33)
	var instep: Vector3 = ankle + (ankle - knee).normalized() * 0.12
	return (seg_seg(shin_top, instep, tc[0], tc[1]) - 0.062 - float(tc[2])) * 100.0


func _init() -> void:
	# In real time the pictures fall where they like between the ticks, and the same kick is 5 cm in or 4 cm short.
	for i in 3: await process_frame
	var rate: float = root.get_process_delta_time()
	for i in 6:
		await process_frame
		if not is_equal_approx(rate, root.get_process_delta_time()):
			print("check_reach only measures the same thing twice at a fixed rate: add --fixed-fps 60")
			quit(2)
			return
	var scene: Node = (load("res://world/DebugArena.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	for i in 4: await physics_frame
	var fails: int = 0
	# REACH_FROM / REACH_TO (strike numbers, optional): check only part of the list, so several runs can share it.
	var from: int = int(OS.get_environment("REACH_FROM")) if OS.get_environment("REACH_FROM") != "" else 0
	var to: int = int(OS.get_environment("REACH_TO")) if OS.get_environment("REACH_TO") != "" else STRIKES.size()
	var picked: Array = STRIKES.slice(from, to)
	for s: Array in picked:
		var move_id: int = FI.strike_from(int(s[1]), int(s[1]))
		var m: Dictionary = MoveDB.get_move(move_id)
		var limb: int = int(m["limb"])
		var side: String = "lead" if limb == MoveDB.LIMB_LEAD_HAND or limb == MoveDB.LIMB_LEAD_LEG else "rear"
		var worst: float = -99.0
		var furthest_touch: int = 0
		var line: String = ""
		for dist: int in range(600, 1650, 50):
			scene._restart()
			scene.ai_mode = 0
			scene.sim.fighter(0).pos_y = dist / 2
			scene.sim.fighter(1).pos_y = -dist / 2
			scene._snap_fighters()
			for k in 12: await physics_frame
			var a: Node3D = scene._rigs[0]
			var d: Node3D = scene._rigs[1]
			var hit: bool = false
			var drawn: bool = false
			var at_hit: float = 99.0
			var best: float = 99.0
			for k in range(1, 60):
				scene.p1_override = int(s[1]) if k == 2 else 0
				await physics_frame
				await process_frame
				var f = scene.sim.fighter(0)
				if f.move_id == MoveDB.NONE:
					continue
				var zone: int = int(MoveDB.get_move(f.move_id)["zone"])
				var gp: float = gap_cm(a, d, s[2], side, zone)
				if MoveDB.is_active(f.move_id, f.move_frame):
					best = minf(best, gp)
				if hit and at_hit != 99.0 and not drawn: # (the picture is a tick behind the fight here: this one shows the hit)
					drawn = true
					at_hit = minf(at_hit, gp)
				if scene.sim.fighter(1).hitstun > 0 and not hit:
					hit = true
					at_hit = gp
			if hit:
				worst = maxf(worst, at_hit)
			if best <= 2.0:
				furthest_touch = dist
			line += " %d:%s%.0f" % [dist / 10, "H" if hit else "-", at_hit if hit else best]
		var ok: bool = worst <= TOUCH_CM
		if not ok:
			fails += 1
		print("  %s  %-15s worst counted-hit gap %5.1f cm | touches out to %d mm | range %d" % [
			"PASS" if ok else "FAIL", s[0], worst, furthest_touch, int(m["range_mm"])])
		print("        ", line)
	print("%d / %d strikes only count on contact" % [picked.size() - fails, picked.size()])
	quit(1 if fails > 0 else 0)
