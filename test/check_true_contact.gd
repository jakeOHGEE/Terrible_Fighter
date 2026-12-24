## Strikes hit true to their animation (Fixlist #19), measured on the body AS IT IS DRAWN (SkinTouch: the skinned mesh and
## the glove mesh), not on the simple shapes the rig aims with.
##   throws   every strike at three distances: when the sim counts it, it is on his skin; at no moment does it go into him
##            further than flesh and padding give
##   through  a strike that lands stops on him; the same strike into the air goes on through and takes his body round with it
##   fights   the same in drawn CPU v CPU fights: walking, slipping, guarding, being hit
## Run: godot --headless --fixed-fps 60 --path . -s res://test/check_true_contact.gd
## Parts to run side by side (env TRUE_PART): throws0 .. throws4 | through0 | through1 | fights0 .. fights3
extends SceneTree

const FI := preload("res://sim/FightInput.gd")
const MoveDB := preload("res://sim/MoveDB.gd")
const Reach := preload("res://test/check_reach.gd")
const Touch := preload("res://test/SkinTouch.gd")

const TOUCH_CM: float = 2.5      # daylight between limb and skin when it counts, or in the two frames before it (then he is already being
                                 # knocked away from it)
const DEEP_CM: float = 4.5       # into head, trunk or legs, on any one frame
const DEEP_ARM_CM: float = 5.5   # into an arm that is just being knocked out of the way
const FIGHT_FRAMES: int = 1500

var scene: Node
var checks: int = 0
var fails: int = 0


func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		fails += 1
	print("  %s  %s" % ["PASS" if ok else "FAIL", what])


func _part(what: String) -> bool:
	var only: String = OS.get_environment("TRUE_PART")
	return only == "" or only == what


static func _side(id: int) -> String:
	var limb: int = int(MoveDB.get_move(id)["limb"])
	return "lead" if limb == MoveDB.LIMB_LEAD_HAND or limb == MoveDB.LIMB_LEAD_LEG else "rear"


static func _kind(id: int) -> String:
	return "glove" if MoveDB.is_punch(id) else "knee" if MoveDB.is_knee(id) else "shin"


func _setup(dist: int) -> void:
	scene._restart()
	scene.ai_mode = 0
	scene.p1_override = 0
	scene.p2_override = 0
	scene.sim.fighter(0).pos_y = dist / 2
	scene.sim.fighter(1).pos_y = -dist / 2
	scene._snap_fighters()
	for k in 20:
		await process_frame


## The striking limb of `a` against `d` now: SkinTouch.measure, or {} when it is nowhere near him.
static func look(a: Node3D, d: Node3D, id: int, every: int = 2) -> Dictionary:
	var limb: PackedVector3Array = Touch.limb(a, _kind(id), _side(id), every)
	var mid: Vector3 = Vector3.ZERO
	for p: Vector3 in limb:
		mid += p / limb.size()
	var zone: String = ["head", "trunk", "leg"][int(MoveDB.get_move(id)["zone"])]
	var his: Array = Touch.skin(d, mid, 0.42)
	return Touch.measure(limb, his, zone) if (his[0] as PackedVector3Array).size() > 0 else {}


func _throws(from: int, to: int) -> void:
	print("Every strike, on the drawn body:")
	for si: int in range(from, mini(to, Reach.STRIKES.size())):
		var s: Array = Reach.STRIKES[si]
		var id: int = FI.strike_from(int(s[1]), int(s[1]))
		var m: Dictionary = MoveDB.get_move(id)
		var gap: float = 0.0
		var deep: float = 0.0
		var arm: float = 0.0
		var hits: int = 0
		for inside: int in [230, 120, 15]:
			var last: Array = [99.0, 99.0]
			await _setup(int(m["range_mm"]) + int(m["lunge_mm"]) - inside)
			for k in range(1, 60):
				scene.p1_override = int(s[1]) if k == 2 else 0
				await physics_frame # (before the next tick: the fight and the picture are the same moment)
				var f = scene.sim.fighter(0)
				if f.move_id == MoveDB.NONE or f.move_frame < int(m["windup"]) - 6:
					continue
				if f.move_frame > int(m["windup"]) + int(m["active"]) + 6:
					break
				var r: Dictionary = look(scene._rigs[0], scene._rigs[1], id)
				if r.is_empty():
					continue
				last = [last[1], last[2] if last.size() > 2 else 99.0, float(r["gap"]) * 100.0]
				if f.move_hit_done == 1 and scene.sim.state.hitstop > 0 and hits < 3 and not has_meta("seen%d" % inside):
					set_meta("seen%d" % inside, true)
					hits += 1
					gap = maxf(gap, last.min())
				for g: String in r["in"]:
					if g == "arm":
						arm = maxf(arm, float(r["in"][g]) * 100.0)
					else:
						deep = maxf(deep, float(r["in"][g]) * 100.0)
			remove_meta("seen%d" % inside)
		_check(hits == 3 and gap <= TOUCH_CM and deep <= DEEP_CM and arm <= DEEP_ARM_CM,
			"%-15s %d of 3 land, on his skin when they count (%.1f cm off at most), never deeper than %.1f cm (an arm in the way %.1f)" % [s[0], hits, gap, deep, arm])


## One throw: [landed, how far the limb goes on past where it was at the impact (m, any way), how far the body turns on (deg), how far
## in front of his feet the limb gets (m), how much of that after the impact].
func _after(input: int, part: String, dist: int) -> Array:
	var id: int = FI.strike_from(input, input)
	var m: Dictionary = MoveDB.get_move(id)
	var side: String = _side(id)
	await _setup(dist)
	var a: Node3D = scene._rigs[0]
	var at: Vector3 = Vector3.INF
	var on: float = 0.0
	var his0: Vector3 = Vector3.ZERO
	var yaw: float = 0.0
	var turn: float = 0.0
	var out: float = 0.0
	var more: float = 0.0
	var landed: bool = false
	for k in range(1, 70):
		scene.p1_override = input if k == 2 else 0
		await physics_frame # (before the next tick: the fight and the picture are the same moment)
		var f = scene.sim.fighter(0)
		if f.move_id == MoveDB.NONE:
			if k > 6:
				break
			continue
		var p: Vector3 = a._parts[side + "_glove"].global_position if part == "glove" else a._body.to_global(a.ik_debug[side + "_leg"][1 if part == "knee" else 2])
		var his: Vector3 = a._body.to_local(scene._rigs[1]._parts[["head", "chest", "lead_thigh"][int(m["zone"])]].global_position)
		p = a._body.to_local(p)
		landed = landed or f.move_connected == 1
		out = maxf(out, -p.z)
		if f.move_frame < int(m["windup"]) + 2 or f.move_frame > int(m["windup"]) + int(m["active"]) + 4 or landed and f.move_frame > int(m["windup"]) + 3:
			continue
		if at == Vector3.INF:
			at = p
			his0 = his
			yaw = absf(rad_to_deg(a._pivot.rotation.y))
		# (Measured on him: what he is knocked aside the limb goes with him. Back the way it came doesn't count.)
		var went: Vector3 = p - at - (his - his0)
		var alone: Vector3 = p - at
		on = maxf(on, minf(Vector2(went.x, maxf(0.0, went.y)).length(), Vector2(alone.x, maxf(0.0, alone.y)).length()))
		more = maxf(more, at.z - p.z)
		turn = maxf(turn, absf(rad_to_deg(a._pivot.rotation.y)) - yaw)
	return [landed, on, turn, out, more]


func _through(odd: int) -> void:
	print("Stops on him, goes through the air:")
	for si: int in Reach.STRIKES.size():
		if si % 2 != odd:
			continue
		var s: Array = Reach.STRIKES[si]
		var id: int = FI.strike_from(int(s[1]), int(s[1]))
		var m: Dictionary = MoveDB.get_move(id)
		var reach: int = int(m["range_mm"]) + int(m["lunge_mm"])
		var hit: Array = await _after(int(s[1]), s[2], reach - 100)
		var air: Array = await _after(int(s[1]), s[2], reach + 260)
		# Round ones carry him round, straight ones go further out.
		var arc: bool = s[2] == "shin" or MoveDB.is_punch(id) and MoveDB.is_inside_strike(id)
		var on_through: bool = float(air[1]) > float(hit[1]) + 0.05 and float(air[2]) > 5.0 if arc else float(air[3]) > float(hit[3]) + 0.02
		if s[2] == "knee": # up past where he would have been
			on_through = float(air[1]) > float(hit[1]) + 0.05
		elif s[2] == "sole": # the hips follow it in
			on_through = float(air[4]) > 0.02
		_check(hit[0] and not air[0] and float(hit[2]) < 2.0 and on_through,
			"%-15s lands: %3.0f cm on, %2.0f deg, out to %3.0f cm | misses: %3.0f cm on, %2.0f deg, out to %3.0f cm" % [s[0], hit[1] * 100.0, hit[2], hit[3] * 100.0, air[1] * 100.0, air[2], air[3] * 100.0])


func _fights(n: int) -> void:
	var gaps: Array = []
	var deep: Dictionary = {"head": [], "trunk": [], "leg": [], "arm": []}
	var ghosts: Array = []
	var said: Array = []
	scene._restart()
	scene.p1_override = -1
	scene.p2_override = -1
	scene.ai_mode = scene.DummyAI.MODE_SPAR
	scene._set_ai_level([2, 3, 4, 3][n])
	if not scene.p1_cpu:
		scene.set_cpu_vs_cpu(true)
	for i: int in 2:
		scene._set_weight(i, [1, 1, 2, 0][n] if i == 0 else [1, 1, 0, 2][n])
	seed(n)
	scene._restart()
	var strike: Array = [{}, {}]
	for k: int in FIGHT_FRAMES:
		await physics_frame # (before the next tick: the fight and the picture are the same moment)
		for i: int in 2:
			var f = scene.sim.fighter(i)
			var o = scene.sim.fighter(1 - i)
			var st: Dictionary = strike[i]
			var over: bool = f.move_id == MoveDB.NONE or f.move_id != st.get("id", f.move_id) or f.move_frame < int(st.get("frame", 0))
			if over and not st.is_empty():
				if st.has("deep"):
					for g: String in st["deep"]:
						(deep[g] as Array).append(st["deep"][g])
						if float(st["deep"][g]) > (6.0 if g != "arm" else 8.0):
							said.append("%s in the %s %.1f" % [MoveDB.get_move(st["id"])["name"], g, st["deep"][g]])
					if not st["counted"]:
						var into: float = maxf(float(st["deep"].get("head", 0.0)), maxf(float(st["deep"].get("trunk", 0.0)), 0.0))
						ghosts.append(into)
				strike[i] = {}
				st = strike[i]
			if f.move_id == MoveDB.NONE or MoveDB.is_push(f.move_id) or f.caught_age > 0:
				continue
			if o.kd_timer > 0 or o.is_ko == 1 or o.slip_timer > 0 or o.kneel_timer > 0 or scene._rigs[1 - i].is_ragdolled() or scene._rigs[i].is_ragdolled():
				strike[i] = {}
				continue
			st["id"] = f.move_id
			st["frame"] = f.move_frame
			var m: Dictionary = MoveDB.get_move(f.move_id)
			var counts: bool = f.move_connected == 1 and not st.get("counted", false)
			st["counted"] = f.move_connected == 1
			if not counts and (f.move_frame < int(m["windup"]) - 2 or f.move_frame > int(m["windup"]) + int(m["active"]) + 2 or f.move_frame > int(m["windup"]) + 1 and k % 2 == 1):
				continue
			var r: Dictionary = look(scene._rigs[i], scene._rigs[1 - i], f.move_id, 3)
			if r.is_empty():
				if counts:
					gaps.append(minf(30.0, float(st.get("near1", 99.0))))
				continue
			var d: Dictionary = st.get_or_add("deep", {})
			for g: String in r["in"]:
				d[g] = maxf(float(d.get(g, 0.0)), float(r["in"][g]) * 100.0)
			var any: float = 0.0 if not (r["in"] as Dictionary).is_empty() else float(r["gap"]) * 100.0
			var before: float = minf(float(st.get("near1", 99.0)), float(st.get("near2", 99.0)))
			st["near2"] = st.get("near1", 99.0)
			st["near1"] = any
			if counts and o.blockstun == 0:
				any = minf(any, before)
				gaps.append(any)
				if any > TOUCH_CM:
					said.append("%s counted %.1f cm off" % [m["name"], any])
	gaps.sort()
	var far: int = gaps.filter(func(x: float) -> bool: return x > TOUCH_CM).size()
	print("  fight %d: %d clean hits, %d more than %.1f cm off when they counted (worst %.1f)" % [n, gaps.size(), far, TOUCH_CM, gaps[-1] if gaps.size() > 0 else 0.0])
	var all: int = 0
	var bad: int = 0
	for g: String in deep:
		var l: Array = deep[g]
		l.sort()
		if l.is_empty():
			continue
		var limit: float = DEEP_ARM_CM if g == "arm" else DEEP_CM
		var over_it: int = l.filter(func(x: float) -> bool: return x > limit).size()
		all += l.size()
		bad += over_it
		print("    into the %-5s %3d strikes: half under %.1f cm, 95%% under %.1f, worst %.1f; %d over %.1f" % [g, l.size(), l[l.size() / 2], l[l.size() * 19 / 20], l[-1], over_it, limit])
	var touched: int = ghosts.filter(func(x: float) -> bool: return x > TOUCH_CM).size()
	print("    misses that went into head or trunk: %d of %d" % [touched, ghosts.size()])
	print("    ", ", ".join(said.slice(0, 14)))
	_check(gaps.size() >= 5 and far * 20 <= gaps.size(), "fight %d: what counts is on him (%d of %d not)" % [n, far, gaps.size()])
	_check(bad * 12 <= all, "fight %d: limbs stay out of him (%d of %d went too deep)" % [n, bad, all])
	_check(touched * 10 <= maxi(10, ghosts.size()), "fight %d: what misses does not touch him (%d of %d did)" % [n, touched, ghosts.size()])


func _init() -> void:
	scene = (load("res://world/DebugArena.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	for i in 6:
		await physics_frame
	for i: int in 5:
		if _part("throws%d" % i):
			await _throws(i * 4, i * 4 + 4)
	for i: int in 2:
		if _part("through%d" % i):
			await _through(i)
	for i: int in 4:
		if _part("fights%d" % i):
			await _fights(i)
	print("%d / %d true contact checks passed" % [checks - fails, checks])
	quit(1 if fails > 0 else 0)
