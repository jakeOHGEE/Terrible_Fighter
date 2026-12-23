extends SceneTree
## A body kick against a guard looks like what it did: stopped = the shin is on the forearm, partly = on the arm and the
## ribs, under and around = on the ribs with the arm out of its way. And the guards themselves: elbows near the body.
## Run: godot --headless --fixed-fps 60 --path . -s res://test/check_guard_cover.gd
const FI := preload("res://sim/FightInput.gd")
const MoveDB := preload("res://sim/MoveDB.gd")
const GuardCover := preload("res://sim/GuardCover.gd")

const LOW: int = FI.BLOCK | FI.MOD_BODY
const ON_ARM: float = 0.135    # m between the middle of the shin and the middle of the forearm: they touch
const ON_RIBS: float = 0.235   # ...and the middle of the trunk
const CLEAR: float = 0.075     # nearer than this it would go through the arm (0.1 = touching, the rest is give)
const SQUASHED: float = 0.045  # (a leg stopped by an arm sinks in this far, a full block's too)
const IN_RIBS: float = -0.05   # m the middle of the shin from his skin: he folds over the leg, it does not go into him
const ELBOW_OUT: float = 0.06  # m an elbow may be outside its shoulder in a guard

const SNAP: float = 0.25       # m the elbow and the gloves move in one frame at most: shoved aside, it does not flip over

const BUILDS: Array[String] = ["light", "middle", "heavy"]

var scene: Node
var build: Array = [1, 1]      # weight classes: the kicker, the man he kicks
var passed: int = 0
var total: int = 0


func _check(ok: bool, what: String) -> void:
	total += 1
	passed += 1 if ok else 0
	print("  %s  %s" % ["PASS" if ok else "FAIL", what])


func _init() -> void:
	scene = (load("res://world/DebugArena.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	await _wait(4)
	# Same against same, and the lightest and the heaviest against each other.
	for pair: Array in [[1, 1], [0, 0], [2, 2], [0, 2], [2, 0]]:
		build = pair
		print("%s kicks %s:" % [BUILDS[pair[0]], BUILDS[pair[1]]])
		for lead: bool in [false, true]:
			var kick: int = (FI.KICK_LEAD if lead else FI.KICK_REAR) | FI.MOD_BODY
			var name: String = "lead" if lead else "rear"
			await _kick(name + " body kick, hands free", kick, 0, 0, "", -1)
			await _kick(name + " body kick into a low guard", kick, LOW, 40, "", GuardCover.STOPPED)
			await _kick(name + " body kick under a high guard", kick, FI.BLOCK, 40, "", GuardCover.UNDER)
			await _kick(name + " body kick, the arms still coming down", kick, LOW, 0, "", GuardCover.UNDER)
			await _kick(name + " body kick past an arm that was knocked aside", kick, LOW, 40, "knocked", GuardCover.AROUND)
			await _kick(name + " body kick, leaning off that side", kick, LOW, 40, "lean", GuardCover.PARTIAL)
		await _elbows()
	print("%d / %d guard cover checks passed" % [passed, total])
	quit(0 if passed == total else 1)


func _wait(n: int) -> void:
	for k: int in n:
		await process_frame


func _setup(dist: int) -> void:
	for i: int in 2:
		scene._set_weight(i, build[i])
	scene._restart()
	scene.ai_mode = 0
	scene.p1_cpu = false
	scene.p1_override = 0
	scene.p2_override = 0
	for i: int in 2:
		scene.sim.fighter(i).pos_x = 0
		scene.sim.fighter(i).pos_y = dist / 2 if i == 0 else -dist / 2
	scene._snap_fighters()
	await _wait(20)


func _kick(what: String, kick: int, guard: int, before: int, extra: String, want: int) -> void:
	var id: int = FI.strike_from(kick, kick)
	var m: Dictionary = MoveDB.get_move(id)
	var near: String = "lead" if GuardCover.near_arm(id) == GuardCover.LEAD else "rear"
	var leg: String = "lead" if int(m["limb"]) == MoveDB.LIMB_LEAD_LEG else "rear"
	for short: int in [80, 220]:
		await _setup(int(m["range_mm"]) + int(m["lunge_mm"]) - short)
		var d: Object = scene.sim.fighter(1)
		var a: Object = scene.sim.fighter(0)
		var hit_at: int = -1
		var way: int = -1
		var got: String = "nothing"
		var arm: float = 9.0
		var first: float = 9.0
		var ribs: float = 9.0
		var skin: float = 9.0
		var foot_was: Vector3 = Vector3.INF
		var foot_jump: float = 0.0
		var line: Vector3 = Vector3.ZERO
		var msg_hp: int = d.hp_body
		var elbow: Vector3 = Vector3.INF
		var snap: float = 0.0
		var glove_was: Dictionary = {}
		var glove: float = 0.0
		for k: int in 70:
			scene.p1_override = kick if k == 45 else 0
			scene.p2_override = guard if k >= 45 + int(m["windup"]) - before else 0
			if extra == "lean":
				scene.p2_override |= FI.head_bits(100 if near == "lead" else -100, 0)
			elif extra == "knocked" and k > 45:
				d.arm_off[0] = 800
				d.arm_off[1] = 800
			await physics_frame
			await process_frame
			if hit_at < 0 and a.move_id == id and a.move_hit_done == 1:
				hit_at = k
				way = a.move_way
				got = "block" if d.blockstun > 0 else "hit"
			if hit_at >= 0:
				# Going home the foot keeps to its path: how sharply it changes its speed from one frame to the next.
				var fp: Vector3 = _pts(scene._rigs[0], leg + "_leg", "_body")[2]
				if foot_was != Vector3.INF:
					if line != Vector3.ZERO:
						foot_jump = maxf(foot_jump, (fp - foot_was - line).length())
					line = fp - foot_was
				foot_was = fp
			if hit_at >= 0 and k < hit_at + 7:
				var l: Array = _pts(scene._rigs[0], leg + "_leg", "_body")
				var fore: Array = _pts(scene._rigs[1], near + "_arm", "_pivot")
				arm = minf(arm, _apart(l[1], l[2], fore[1], fore[2]))
				first = arm if k == hit_at else first
				snap = maxf(snap, elbow.distance_to(fore[1])) if elbow != Vector3.INF else 0.0
				elbow = fore[1]
				for s: String in ["lead", "rear"]:
					var g: Vector3 = _pts(scene._rigs[1], s + "_arm", "_pivot")[2]
					glove = maxf(glove, g.distance_to(glove_was.get(s, g)))
					glove_was[s] = g
				var c: Node3D = scene._rigs[1].part_node("chest")
				var up: Vector3 = c.global_transform.basis.y.normalized()
				skin = minf(skin, _off_skin(l[1], l[2]))
				ribs = minf(ribs, _apart((l[1] as Vector3).lerp(l[2], 0.33), l[2], c.global_position - up * 0.2, c.global_position + up * 0.12))
		var hurt: int = msg_hp - d.hp_body
		var ok: bool = way == maxi(want, 0) and got == ("block" if want == GuardCover.STOPPED else "hit")
		# (A bigger shin and a wider man: further from middle to middle when they touch.)
		var shin: float = 0.05 * (float(scene._rigs[0]._body.scale.x) - 1.0)
		var him: float = float(scene._rigs[1]._body.scale.x) - 1.0
		var on_arm: float = ON_ARM + shin + 0.045 * him
		var on_ribs: float = ON_RIBS + shin + 0.16 * him
		var look: bool
		match want:
			GuardCover.STOPPED: look = arm < on_arm and arm > SQUASHED and hurt < 40
			GuardCover.PARTIAL: look = first < on_arm and arm > SQUASHED and ribs < on_ribs + 0.015 and hurt > 0
			_: look = ribs < on_ribs and arm > CLEAR and hurt > 0
		_check(ok and look and snap < SNAP and glove < SNAP and skin > IN_RIBS, "%s (%d mm short of its reach): %s, way %d; shin %.0f cm from the forearm, %.0f cm from the spine (%.0f off his skin), elbow %.0f and glove %.0f cm a frame, foot jolt %.0f cm, body -%d"
			% [what, short, got, way, arm * 100.0, ribs * 100.0, skin * 100.0, snap * 100.0, glove * 100.0, foot_jump * 100.0, hurt])


func _pts(rig: Node3D, key: String, space: String) -> Array:
	var from: Node3D = rig.get(space)
	return (rig.ik_debug[key] as Array).map(func(p: Vector3) -> Vector3: return from.to_global(p))


## How far the middle of a shin is outside the kicked man's chest and pelvis (m, less than 0 = inside).
func _off_skin(knee: Vector3, foot: Vector3) -> float:
	var rig: Node3D = scene._rigs[1]
	var size: float = rig._body.scale.x
	var least: float = 9.0
	for part: String in ["chest", "pelvis"]:
		var n: Node3D = rig.part_node(part)
		for e: int in 13:
			var q: Vector3 = n.global_transform.basis.orthonormalized().inverse() * (knee.lerp(foot, e / 12.0) - n.global_position) / size
			var round_it: float = (q / Vector3(0.165, 0.2, 0.115)).length()
			least = minf(least, q.length() * (1.0 - 1.0 / maxf(0.05, round_it)) * size)
	return least


static func _apart(a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> float:
	var p: PackedVector3Array = Geometry3D.get_closest_points_between_segments(a, b, c, d)
	return p[0].distance_to(p[1])


## Both fighters, every way of holding the hands, standing and moving, and on the way from one to the other.
func _elbows() -> void:
	for g: Array in [["hands free", 0, 0], ["high guard", FI.BLOCK, 0], ["low guard", LOW, 0], ["walking in", FI.MOVE_FWD, 0],
			["walking back", FI.MOVE_BACK, 0], ["free, high, low and back", 0, 1]]:
		await _setup(2600)
		var worst: float = -9.0
		var who: String = ""
		for k: int in 120:
			var hold: int = int(g[1]) if int(g[2]) == 0 else [0, FI.BLOCK, LOW, FI.BLOCK, 0][mini(4, k / 24)]
			scene.p1_override = hold
			scene.p2_override = hold
			await physics_frame
			await process_frame
			if k < 25 or (int(g[1]) & (FI.MOVE_FWD | FI.MOVE_BACK) and k > 60):
				continue
			for i: int in 2:
				for s: String in ["lead", "rear"]:
					var p: Array = _pts(scene._rigs[i], s + "_arm", "_pivot")
					var b: Basis = (scene._rigs[i].part_node("chest") as Node3D).global_transform.basis.orthonormalized()
					var out: float = (b.inverse() * ((p[1] as Vector3) - (p[0] as Vector3))).x * (-1.0 if s == "lead" else 1.0) \
						/ float(scene._rigs[i]._body.scale.x) # (on a man built like the middleweight)
					if out > worst:
						worst = out
						who = "P%d %s" % [i + 1, s]
		_check(worst < ELBOW_OUT, "%s: elbows near the body (the widest is %.1f cm outside its shoulder, %s)" % [g[0], worst * 100.0, who])
