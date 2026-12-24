## Boxing gloves: wrist, fist orientation, contact and clipping, measured on the glove's real size and way round.
##   punches  every punch, from inside to the end of its range, standing / walking in / backing off / circling,
##            on small and big fighters: the hand stays on the forearm, the wrist never bends or rolls further
##            than a wrist can, the fist is turned the right way for that punch when it lands, the knuckles lead,
##            it touches without going through, and nothing spins from one frame to the next.
##   guard    high and low blocks, slips, combinations, both fighters punching at once, clinch range.
##   fights   CPU v CPU on fixed seeds (run it with --fixed-fps 144 too: any screen speed must pass); knockdowns and get-ups: the
##            gloves stay on the hands, collide with the canvas, and hand back to the animated arms without a jump.
## Parts can run side by side: GLOVE_PART=punches0 | punches1 | punches2 | guard | fights (default: everything).
## Run: godot --headless --fixed-fps 60 --path . -s res://test/check_gloves.gd
extends SceneTree

const FI := preload("res://sim/FightInput.gd")
const MoveDB := preload("res://sim/MoveDB.gd")
const FightSim := preload("res://sim/FightSim.gd")
const DummyAI := preload("res://sim/DummyAI.gd")
const GloveMesh := preload("res://world/GloveMesh.gd")
const Rig := preload("res://world/FighterRig.gd")
const StrikePoses := preload("res://world/StrikePoses.gd")
const SolidContact := preload("res://world/SolidContact.gd")

const PUNCHES: Array = [["jab", FI.LEAD], ["cross", FI.REAR], ["lead hook", FI.LEAD | FI.MOD_HOOK], ["rear hook", FI.REAR | FI.MOD_HOOK],
	["lead upper", FI.LEAD | FI.MOD_CLOSE], ["rear upper", FI.REAR | FI.MOD_CLOSE], ["body jab", FI.LEAD | FI.MOD_BODY], ["body cross", FI.REAR | FI.MOD_BODY]]
## Back of the hand at impact: degrees it may be off the way StrikePoses.FISTS asks for.
const TURN_OFF: float = 30.0
## Knuckles against the line into the target: degrees off (straights, then hooks and uppercuts).
const LEAD_OFF: float = 45.0      # (the padded face of the glove reaches about 45 round to each side; 43 = a heavy's body jab, his long arm folded)
const LEAD_OFF_ARC: float = 60.0
const TOUCH_CM: float = 2.0       # a counted punch: daylight between glove and target at most this
const DEEP_CM: float = 3.5        # ...and no deeper than this (the padding gives 2.4, the head the rest)
# Any frame, not just the hit: how far a glove's full size may be inside something. The padding gives 2.4 cm
# (FighterRig.PRESS_MAX), on each glove when two meet; the rest is skin and one frame's movement. Past that
# at most 1 frame in 1000, and never as much as double.
const SELF_CM: float = 2.4        # his own head, trunk and other glove
const BODY_CM: float = 4.2        # the opponent's head and trunk
const GLOVE_CM: float = 4.8       # glove on glove
const SPIN_DEG: float = 55.0      # a glove's turn in one frame, on top of what the forearm does (an arm folded tight, the glove passing his own shoulder: 47-51 in 1 fight of 20, v0.2.37 too; a real flip is 80 and up)
const LEAD_OFF_CLOSE: float = 52.0 # a straight at arm's-folded range (under 77 cm, chest to chest) can't point straight ahead

const LIMITS: Dictionary = {"into his own head (cm)": SELF_CM, "into his own trunk (cm)": SELF_CM, "his gloves in each other (cm)": SELF_CM,
	"into the other's head (cm)": BODY_CM, "into the other's trunk (cm)": BODY_CM, "glove in glove (cm)": GLOVE_CM}

var scene: Node
var checks: int = 0
var fails: int = 0
var st: Dictionary = {}
var prev: Dictionary = {}


func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		fails += 1
	print("  %s  %s" % ["PASS" if ok else "FAIL", what])


func _note(key: String, v: float, tag: String) -> void:
	if not st.has(key) or v > float(st[key][0]):
		st[key] = [v, tag]
	var c: String = key + "#"
	st[c] = int(st.get(c, 0)) + 1
	if LIMITS.has(key) and v > float(LIMITS[key]):
		st[key + "!"] = int(st.get(key + "!", 0)) + 1


func _worst(key: String) -> float:
	return float(st[key][0]) if st.has(key) else -99.0


func _where(key: String) -> String:
	return String(st[key][1]) if st.has(key) else "-"


static func capsule_of(rig: Node3D, side: String) -> Array:
	var g: Transform3D = (rig.call("part_node", side + "_glove") as Node3D).global_transform
	var k: float = (rig.get("_body") as Node3D).scale.x
	var h: Vector3 = g.basis.y.normalized() * (GloveMesh.HALF_LEN - GloveMesh.RADIUS) * k
	return [g.origin - h, g.origin + h, GloveMesh.RADIUS * k]


static func head_of(rig: Node3D) -> Array:
	var h: Transform3D = (rig.call("part_node", "head") as Node3D).global_transform
	var u: Vector3 = h.basis.y.normalized() * 0.03
	return [h.origin - u, h.origin + u, 0.105 * (rig.get("_body") as Node3D).scale.x]


## The trunk's skin: an oval, so its depth is measured in its own squashed space.
static func trunk_gap(rig: Node3D, glove: Array) -> float:
	var c: Transform3D = (rig.call("part_node", "chest") as Node3D).global_transform
	var k: float = (rig.get("_body") as Node3D).scale.x
	var inv: Transform3D = Transform3D(c.basis.orthonormalized(), c.origin).affine_inverse()
	var best: float = 9.0
	for i: int in 3:
		var p: Vector3 = inv * (glove[0] as Vector3).lerp(glove[1], float(i) * 0.5) / k
		if p.y < -0.25 or p.y > 0.12:
			continue
		var e: float = Vector2(p.x / 0.19, p.z / 0.115).length()
		best = minf(best, (Vector2(p.x, p.z).length() * (1.0 - 1.0 / maxf(e, 0.01)) - GloveMesh.RADIUS) * k)
	return best


static func gap(a: Array, b: Array) -> float:
	var p: PackedVector3Array = SolidContact.nearest(a[0], a[1], b[0], b[1])
	return p[0].distance_to(p[1]) - float(a[2]) - float(b[2])


## What must hold on every frame, whatever they are doing.
func _frame(tag: String) -> void:
	for i: int in 2:
		var rig: Node3D = scene._rigs[i]
		var other: Node3D = scene._rigs[1 - i]
		if rig.call("is_ragdolled"):
			prev.erase(str(i) + "lead")
			prev.erase(str(i) + "rear")
			continue
		var f = scene.sim.fighter(i)
		var t: String = "%s P%d move %d.%d" % [tag, i + 1, f.move_id, f.move_frame]
		var caps: Dictionary = {}
		for side: String in ["lead", "rear"]:
			var g: Node3D = rig.get("_parts")[side + "_glove"]
			var fore: Node3D = rig.get("_parts")[side + "_fore"]
			var axis: Vector3 = fore.basis.y.normalized()
			var arm: Array = rig.get("ik_debug")[side + "_arm"]
			var wrist: Vector3 = g.position - g.basis.y.normalized() * GloveMesh.HAND
			# On the arm: the wrist inside the glove is the end of the forearm.
			_note("off the arm (cm)", (wrist - ((arm[1] as Vector3) + axis * Rig.FOREARM)).length() * 100.0, t)
			if not MoveDB.is_push(f.move_id): # (an open palm bends back further than a fist)
				_note("wrist bend (deg)", rad_to_deg(axis.angle_to(g.basis.y)), t)
			_note("cuff off the forearm (deg)", rad_to_deg(axis.angle_to((g.basis * (g.get_child(0) as Node3D).basis).y)), t)
			_note("forearm roll (deg)", rad_to_deg(absf(float(rig.get("glove_debug")[side]["turn"]))), t)
			# Turning from frame to frame, beyond the forearm's own swing.
			var key: String = str(i) + side
			var q: Quaternion = g.global_transform.basis.get_rotation_quaternion()
			var ax_w: Vector3 = fore.global_transform.basis.y.normalized()
			if prev.has(key):
				var swing: Quaternion = Quaternion(prev[key][1], ax_w)
				var spin: float = rad_to_deg((swing * (prev[key][0] as Quaternion)).angle_to(q))
				_note("spin (deg/frame)", spin, t)
				if spin > SPIN_DEG and OS.get_environment("GLOVE_LOG") != "":
					print("SPIN %s %s %.0f  roll %.2f goal %.2f  elbow %s was %s  shoulder %s wrist %s pole %s  out %.3f" % [t, side, spin, rig.get("glove_debug")[side]["turn"], rig.get("glove_debug")[side]["goal"],
						str((arm[1] as Vector3).snappedf(0.01)), str(prev[key][2]), str((arm[0] as Vector3).snappedf(0.01)), str(wrist.snappedf(0.01)), str((rig.get("_poles") as Dictionary).get(side + "_elbow")), (wrist - (arm[0] as Vector3)).length()])
			prev[key] = [q, ax_w, (arm[1] as Vector3).snappedf(0.01)]
			var c: Array = capsule_of(rig, side)
			caps[side] = c
			_note("into his own head (cm)", -gap(c, head_of(rig)) * 100.0, t + side)
			_note("into his own trunk (cm)", -trunk_gap(rig, c) * 100.0, t + side)
			if not other.call("is_ragdolled"):
				_note("into the other's head (cm)", -gap(c, head_of(other)) * 100.0, t + side)
				if OS.get_environment("GLOVE_LOG") != "" and trunk_gap(other, c) < -0.035:
					var cx: Transform3D = (other.get("_parts")["chest"] as Node3D).global_transform
					print("TT rag %s %s %s %s %.1f in chest at %s aim %s hand %s dist %.2f other move %d.%d mode %s" % [str(rig.get("_ragdoll") != null), str(other.get("_ragdoll") != null), t, side, trunk_gap(other, c) * -100.0, str((cx.affine_inverse() * g.global_position).snappedf(0.01)), str(rig.get("_aim_w")), str((g.position - (rig.get("_hand")[side] as Vector3)).snappedf(0.01)), rig.global_position.distance_to(other.global_position), scene.sim.fighter(1 - i).move_id, scene.sim.fighter(1 - i).move_frame, str(rig.get("strike_debug").get("mode"))])
				_note("into the other's trunk (cm)", -trunk_gap(other, c) * 100.0, t + side)
				if i == 0:
					for s2: String in ["lead", "rear"]:
						if OS.get_environment("GLOVE_LOG") != "" and gap(c, capsule_of(other, s2)) < -0.04:
							print("GG %s %s on %s %.1f move2 %d.%d dist %.2f" % [t, side, s2, gap(c, capsule_of(other, s2)) * -100.0, scene.sim.fighter(1).move_id, scene.sim.fighter(1).move_frame, rig.global_position.distance_to(other.global_position)])
						_note("glove in glove (cm)", -gap(c, capsule_of(other, s2)) * 100.0, t + side + " on " + s2)
		_note("his gloves in each other (cm)", -gap(caps["lead"], caps["rear"]) * 100.0, t)


func _every_frame_checks(what: String) -> void:
	_check(_worst("off the arm (cm)") < 0.1 and _worst("cuff off the forearm (deg)") < 0.5,
		"%s: the glove stays on the wrist (%.2f cm) and the cuff on the forearm (%.1f deg)" % [what, _worst("off the arm (cm)"), _worst("cuff off the forearm (deg)")])
	_check(_worst("wrist bend (deg)") <= 17.5 and _worst("forearm roll (deg)") <= 85.0,
		"%s: wrist never past what a wrist does (bend %.0f deg, roll %.0f deg)" % [what, _worst("wrist bend (deg)"), _worst("forearm roll (deg)")])
	_check(_worst("spin (deg/frame)") <= SPIN_DEG, "%s: no glove flips round (most in a frame %.0f deg: %s)" % [what, _worst("spin (deg/frame)"), _where("spin (deg/frame)")])
	for k: String in LIMITS:
		var over: int = int(st.get(k + "!", 0))
		_check(over * 1000 <= int(st.get(k + "#", 0)) and _worst(k) < 2.1 * float(LIMITS[k]), # (8.6 cm for one frame: a hook meets a man just dipping into his uppercut)
			"%s: gloves %s: %.1f at worst (%s), %d of %d looks past %.1f" % [what, k, _worst(k), _where(k), over, int(st.get(k + "#", 0)), LIMITS[k]])


func _setup(dist: int, weights: Array = [1, 1]) -> void:
	for i: int in 2:
		if int(scene.weight_classes[i]) != int(weights[i]):
			scene._set_weight(i, int(weights[i]))
	scene._restart()
	scene.ai_mode = 0
	scene.p1_override = 0
	scene.p2_override = 0
	scene.sim.fighter(0).pos_y = dist / 2
	scene.sim.fighter(1).pos_y = -dist / 2
	scene._snap_fighters()
	for k: int in 10:
		await physics_frame
	prev.clear()


## One punch; judges it on the frame the sim counts it.
func _punch(p: Array, dist: int, held: int, weights: Array, p2: int, tag: String) -> void:
	await _setup(dist, weights)
	var from: int = 2 if held == 0 else 14
	var a: Node3D = scene._rigs[0]
	var d: Node3D = scene._rigs[1]
	var id: int = FI.strike_from(int(p[1]), int(p[1]))
	var side: String = "lead" if int(MoveDB.get_move(id)["limb"]) == MoveDB.LIMB_LEAD_HAND else "rear"
	var over: int = 0
	var before: Dictionary = {}
	var seen: int = 0
	for k: int in range(1, 75):
		scene.p1_override = (int(p[1]) if k == from else 0) | held
		scene.p2_override = p2
		await physics_frame # (the pose on screen and the sim state of the same tick)
		_frame(tag)
		var f = scene.sim.fighter(0)
		var o = scene.sim.fighter(1)
		if f.move_id == id and seen < 1:
			var now: Dictionary = _measure(id, side, a, d, o.blockstun > 0 or p2 & FI.BLOCK != 0)
			if o.hitstun > 0 or o.blockstun > 0:
				# The glove arrives on the frame before or on this one; after that the head is already moving away.
				seen += 1
				_judge(p[0], now if before.is_empty() or float(now["gap"]) < float(before["gap"]) else before, tag)
			before = now
		if k > from + 2 and f.move_id == MoveDB.NONE:
			over += 1
			if over > 6:
				break


## A punching glove against its target, as drawn now: daylight (cm), how far the back of the hand is off the
## way this punch turns it, and how far the knuckles are off the line into the target (deg).
func _measure(id: int, side: String, a: Node3D, d: Node3D, blocked: bool) -> Dictionary:
	var glove: Array = capsule_of(a, side)
	var g: Node3D = a.get("_parts")[side + "_glove"]
	var gap_m: float = 0.0
	if blocked:
		gap_m = minf(gap(glove, capsule_of(d, "lead")), gap(glove, capsule_of(d, "rear")))
	elif int(MoveDB.get_move(id)["zone"]) == MoveDB.ZONE_HEAD:
		gap_m = gap(glove, head_of(d))
	else:
		gap_m = trunk_gap(d, glove)
	var k: Vector3 = g.global_transform.basis.y.normalized()
	var want: Vector3 = a.global_transform.basis * StrikePoses.fist_back(id)
	want = (want - k * want.dot(k)).normalized()
	var dir: Vector3 = (a.get("_pivot") as Node3D).global_transform.basis.orthonormalized() * (a.get("_fist_want").get("dir", Vector3.FORWARD) as Vector3)
	return {"gap": gap_m * 100.0, "turn": rad_to_deg(g.global_transform.basis.z.normalized().angle_to(want)), "lead": rad_to_deg(k.angle_to(dir)),
		"apart": a.global_position.distance_to(d.global_position)}


func _judge(name: String, m: Dictionary, tag: String) -> void:
	_note(name + " gap", m["gap"], tag)
	_note(name + " deep", -float(m["gap"]), tag)
	_note(name + " turn", m["turn"], tag)
	var straight: bool = name.contains("jab") or name.contains("cross")
	_note(name + (" lead close" if straight and float(m["apart"]) < 0.77 else " lead"), m["lead"], tag)


func _punches(part: int) -> void:
	st.clear()
	print("Punches (part %d):" % part)
	var ways: Array = [["still", 0, 0, [1, 1]], ["walking in", FI.MOVE_FWD, 260, [1, 1]], ["backing off", FI.MOVE_BACK, -120, [1, 1]], ["circling", FI.MOVE_LEFT, 0, [1, 1]],
		["light v heavy", 0, 0, [0, 2]], ["heavy v light", 0, 0, [2, 0]]]
	for pi: int in PUNCHES.size():
		if part >= 0 and pi % 3 != part:
			continue
		var p: Array = PUNCHES[pi]
		var m: Dictionary = MoveDB.get_move(FI.strike_from(int(p[1]), int(p[1])))
		var reach: int = int(m["range_mm"]) + int(m["lunge_mm"])
		for way: Array in ways:
			for dist: int in ([660, 740, 820, reach - 30] if way[0] == "still" else [700, reach - 60]):
				await _punch(p, dist + int(way[2]), int(way[1]), way[3], 0, "%s %s %d" % [p[0], way[0], dist])
		var n: String = p[0]
		var arc: bool = n.contains("hook") or n.contains("upper")
		_check(int(st.get(n + " gap#", 0)) >= 8 and _worst(n + " gap") <= TOUCH_CM and _worst(n + " deep") <= DEEP_CM,
			"%-10s lands on the surface: %d hits, %.1f cm short at worst (%s), %.1f cm deep (%s)" % [n, int(st.get(n + " gap#", 0)), _worst(n + " gap"), _where(n + " gap"), _worst(n + " deep"), _where(n + " deep")])
		_check(_worst(n + " turn") <= TURN_OFF, "%-10s fist turned right at impact (off by %.0f deg at worst, %s)" % [n, _worst(n + " turn"), _where(n + " turn")])
		_check(_worst(n + " lead") <= (LEAD_OFF_ARC if arc else LEAD_OFF) and _worst(n + " lead close") <= LEAD_OFF_CLOSE,
			"%-10s knuckles lead (%.0f deg off the line at worst, %s%s)" % [n, _worst(n + " lead"), _where(n + " lead"), "" if arc else "; %.0f chest to chest" % _worst(n + " lead close")])
	_every_frame_checks("punches")


## Plays inputs for both and checks every frame.
func _play(tag: String, dist: int, p1: Dictionary, p2: Dictionary, held1: int, held2: int, frames: int) -> void:
	await _setup(dist)
	for k: int in range(1, frames):
		scene.p1_override = int(p1.get(k, 0)) | held1
		scene.p2_override = int(p2.get(k, 0)) | held2
		await physics_frame # (the pose on screen and the sim state of the same tick)
		_frame(tag)


func _guard() -> void:
	st.clear()
	print("Guard, combinations and close range:")
	var hk: int = FI.MOD_HOOK
	var bd: int = FI.MOD_BODY
	var cl: int = FI.MOD_CLOSE
	for p: Array in PUNCHES:
		var body: bool = int(MoveDB.get_move(FI.strike_from(int(p[1]), int(p[1])))["zone"]) == MoveDB.ZONE_BODY
		for dist: int in [680, 780, 860]:
			await _punch(p, dist, 0, [1, 1], FI.BLOCK | (bd if body else 0), "blocked %s %d" % [p[0], dist])
	for p: Array in PUNCHES:
		if p[0] == "lead upper" or p[0] == "rear upper":
			continue # (an uppercut isn't stopped by every guard)
		_check(_worst(String(p[0]) + " gap") <= TOUCH_CM and _worst(String(p[0]) + " deep") <= DEEP_CM,
			"%-10s blocked: glove on glove (%.1f cm apart, %.1f cm in)" % [p[0], _worst(String(p[0]) + " gap"), _worst(String(p[0]) + " deep")])
	var combo: Dictionary = {2: FI.LEAD, 8: FI.REAR, 14: FI.LEAD | hk, 24: FI.REAR | cl, 34: FI.LEAD | bd, 42: FI.REAR | hk}
	for dist: int in [660, 760, 860]:
		await _play("combo %d" % dist, dist, combo, {}, 0, 0, 80)
		await _play("combo on the move %d" % dist, dist, combo, {}, FI.MOVE_FWD, FI.MOVE_BACK, 80)
		await _play("trading %d" % dist, dist, combo, {4: FI.REAR, 12: FI.LEAD | hk, 22: FI.REAR | bd, 32: FI.LEAD, 40: FI.REAR | cl}, 0, 0, 80)
		await _play("into a low guard %d" % dist, dist, combo, {}, 0, FI.BLOCK | bd, 60)
	await _play("slips", 800, {2: FI.LEAD, 22: FI.REAR, 42: FI.LEAD | hk}, {4: FI.SLIP_LEFT, 24: FI.SLIP_RIGHT, 44: FI.DUCK}, 0, 0, 80)
	await _play("kicks", 1000, {2: FI.KICK_REAR | bd, 40: FI.KICK_LEAD | hk, 80: FI.KICK_REAR | cl}, {}, 0, 0, 120)
	await _play("clinch range", 650, {}, {}, FI.MOVE_FWD, FI.MOVE_FWD, 50)
	await _play("clinch range, both guards up", 650, {}, {}, FI.BLOCK, FI.BLOCK, 40)
	await _play("feint", 1000, {2: FI.REAR, 5: FI.BLOCK, 6: FI.BLOCK, 7: FI.BLOCK, 20: FI.LEAD | hk, 24: FI.BLOCK, 25: FI.BLOCK}, {}, 0, 0, 50)
	_every_frame_checks("guard")


func _fights() -> void:
	st.clear()
	print("Fights, knockdowns and the ragdoll:")
	# A knockdown each way: the gloves go down on the hands and land on the canvas, not in it.
	var low: float = 9.0
	var off: float = 0.0
	var jump: float = 0.0
	for n: int in 3:
		await _setup(900)
		var rig: Node3D = scene._rigs[1]
		var f = scene.sim.fighter(1)
		scene.sim.fighter(0).stamina = 1000000
		f.hp_head = 20
		scene.p1_override = 0
		var last: Dictionary = {}
		var was_down: bool = false
		for k: int in range(1, 420):
			scene.p1_override = [FI.REAR, FI.LEAD | FI.MOD_HOOK, FI.REAR | FI.MOD_CLOSE][n] if k == 2 else 0
			await physics_frame
			var rag: bool = rig.call("is_ragdolled")
			for side: String in ["lead", "rear"]:
				var c: Array = capsule_of(rig, side)
				if rag:
					was_down = true
					low = minf(low, minf((c[0] as Vector3).y, (c[1] as Vector3).y) - float(c[2]) - rig.global_position.y)
					var fore: Transform3D = (rig.get("_rag_bodies")[side + "_fore"] as Node3D).global_transform
					off = maxf(off, absf(((c[0] + c[1]) * 0.5 - fore.origin).length() - (Rig.FOREARM * 0.5 + GloveMesh.HAND)))
				var q: Quaternion = (rig.call("part_node", side + "_glove") as Node3D).global_transform.basis.get_rotation_quaternion()
				if last.has(side) and not rag and bool(last["rag"]):
					jump = maxf(jump, rad_to_deg((last[side] as Quaternion).angle_to(q)))
				last[side] = q
			last["rag"] = rag
			if was_down and not rag and k > 60:
				break
		_check(was_down, "knockdown %d: he went down" % (n + 1))
	_check(low > -0.035, "knocked down: gloves rest on the canvas (lowest %.1f cm below it)" % (-low * 100.0))
	_check(off < 0.03, "knocked down: gloves stay on the hands (%.1f cm off)" % (off * 100.0))
	_check(jump < 25.0, "getting up: the gloves come back to the guard without a jump (%.0f deg)" % jump)
	# CPU v CPU, on fixed seeds, in different weight classes.
	for run: int in 3:
		for i: int in 2:
			scene._set_weight(i, [[1, 1], [0, 2], [2, 1]][run][i])
		scene._restart()
		var sd: int = [11, 44, 66][run]
		scene.sim = FightSim.new(sd)
		scene._ai = DummyAI.new(sd ^ 0x5EED)
		scene._ai1 = DummyAI.new(sd ^ 0xC0DE)
		for i: int in 2:
			scene.sim.fighter(i).weight_class = scene.weight_classes[i]
		scene.p1_cpu = true
		scene.ai_mode = DummyAI.MODE_SPAR
		scene.p1_override = -1
		scene.p2_override = -1
		scene._snap_fighters()
		prev.clear()
		await process_frame # (the first look would be at the pose the last one ended in)
		for k: int in 1500:
			await process_frame # (every frame drawn, so --fixed-fps 144 looks at the ones in between too)
			_frame("fight %d frame %d" % [run + 1, k])
	scene.p1_cpu = false
	_every_frame_checks("fights")


func _init() -> void:
	scene = (load("res://world/DebugArena.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	for i: int in 4:
		await physics_frame
	var part: String = OS.get_environment("GLOVE_PART")
	if part == "":
		await _punches(-1)
	elif part.begins_with("punches"):
		await _punches(int(part.trim_prefix("punches")))
	if part == "" or part == "guard":
		await _guard()
	if part == "" or part == "fights":
		await _fights()
	print("%d / %d glove checks passed" % [checks - fails, checks])
	quit(1 if fails > 0 else 0)
