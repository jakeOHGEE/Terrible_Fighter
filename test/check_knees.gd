## The knee strikes, left (lead) and right (rear).
##   throws   both knees from inside to out of range, standing / walking in / backing off / circling, against
##            a man standing, guarding high and low, and ducking, at every pair of weight classes: when the sim
##            counts it the kneecap is on him, when it doesn't there is daylight; it lands above the belt; the
##            hips drive forward and he stands on a leg that is under him; the foot comes home.
##   flow     out of and into punches, the other knee, the guard and head movement: nothing jumps.
##   controls RT + A / RT + B and Space + K / Space + L, and that A and B alone still kick.
##   fights   CPU v CPU: both men use both knees, and every knee the sim counts touches.
## Parts can run side by side: KNEE_PART=throws0 | throws1 | flow | controls | usage | fights0 | fights1 (default: everything).
## Run: godot --headless --fixed-fps 60 --path . -s res://test/check_knees.gd
extends SceneTree

const FI := preload("res://sim/FightInput.gd")
const MoveDB := preload("res://sim/MoveDB.gd")
const FightSim := preload("res://sim/FightSim.gd")
const DummyAI := preload("res://sim/DummyAI.gd")
const PadInput := preload("res://world/PadInput.gd")
const Reach := preload("res://test/check_reach.gd")

const TOUCH_CM: float = 2.0     # a counted knee: daylight at most this
const DEEP_CM: float = 5.0      # ...and no deeper than this
const MISS_CM: float = 1.0      # a miss stays at least this clear
const ABOVE_BELT: float = 0.1   # m the kneecap lands above the hip joints of the man it hits
const STAND_OFF: float = 0.32    # m the standing foot may be in front of or behind the hips at contact
const FLOOR_CM: float = 9.0     # the standing ankle: no higher than this over its flat height (up on the ball of the foot)
const KNEE_CM: float = 26.0     # the knee in one frame: as fast as a body kick's was (they are smoother since, so it is a number now)
const HIP_CM: float = 10.5       # the hips in one frame, with the step in (a combination packs the wind-up into 7 frames)
const DUCK_CM: float = 8.0      # a man dropping into a knee on its way up: his ribs move 15 cm a frame
const KNEES: Array = [["left knee", FI.LEAD_KNEE_CHORD, "lead", "rear", MoveDB.LEAD_KNEE],
	["right knee", FI.REAR_KNEE_CHORD, "rear", "lead", MoveDB.REAR_KNEE]]

var scene: Node
var checks: int = 0
var fails: int = 0


func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		fails += 1
	print("  %s  %s" % ["PASS" if ok else "FAIL", what])


func _setup(dist: int, weights: Array = [1, 1]) -> void:
	for i in 2:
		scene._set_weight(i, weights[i])
	scene._restart()
	scene.ai_mode = 0
	scene.p1_override = 0
	scene.p2_override = 0
	scene.sim.fighter(0).pos_y = dist / 2
	scene.sim.fighter(1).pos_y = -(dist - dist / 2)
	scene._snap_fighters()
	for k in 8:
		await physics_frame


## Kneecap to the trunk of `d`, both at their real size (cm, negative = inside).
static func gap_cm(a: Node3D, d: Node3D, side: String) -> float:
	var knee: Vector3 = (a.get("_body") as Node3D).to_global(a.get("ik_debug")[side + "_leg"][1])
	# A knee that is going for a lowered face is measured to that, any other to the trunk.
	var to_face: bool = int(a.get("_knee_head")) == int(a.get("_strike_n"))
	var t: Array = Reach.target_capsule(d, MoveDB.ZONE_HEAD if to_face else MoveDB.ZONE_BODY)
	return (Reach.seg_seg(knee, knee, t[0], t[1]) - 0.07 * (a.get("_body") as Node3D).scale.x
		- float(t[2]) * (d.get("_body") as Node3D).scale.x) * 100.0


static func leg_world(a: Node3D, side: String) -> Array:
	var b: Node3D = a.get("_body")
	var l: Array = a.get("ik_debug")[side + "_leg"]
	return [b.to_global(l[0]), b.to_global(l[1]), b.to_global(l[2])]


## One knee. Returns what the sim said and what the picture showed.
func _throw(kn: Array, dist: int, held: int, p2: int, weights: Array, start: int = 14) -> Dictionary:
	await _setup(dist, weights)
	var a: Node3D = scene._rigs[0]
	var d: Node3D = scene._rigs[1]
	var r: Dictionary = {"out": "miss", "best": 99.0, "deep": 99.0, "gap": 99.0, "home": 99.0, "top": 0.0, "bend": 180.0}
	var lunged: bool = false
	for k in range(1, start + 60):
		scene.p1_override = held | (int(kn[1]) if k == start else 0)
		scene.p2_override = p2 if p2 != FI.DUCK or k == start + 6 else 0
		await physics_frame
		var f: Object = scene.sim.fighter(0)
		var o: Object = scene.sim.fighter(1)
		# (A big one can fold or drop him, which ends the strike on the frame it lands.)
		var dropped: bool = lunged and (o.kneel_timer > 0 or o.kd_timer > 0) and r["out"] == "miss"
		if f.move_id != kn[4] and not dropped:
			if lunged:
				break
			continue
		lunged = true
		# (Once he is on his way down the ragdoll has him: the frame before is the contact.)
		var g: float = gap_cm(a, d, kn[2]) if not d.call("is_ragdolled") else float(r.get("last", 99.0))
		var was: float = float(r.get("last", 99.0))
		r["last"] = g
		var leg: Array = leg_world(a, kn[2])
		var stand: Array = leg_world(a, kn[3])
		var active: bool = not dropped and MoveDB.is_active(f.move_id, f.move_frame)
		if r["out"] == "miss" and (dropped or f.move_connected == 1 or o.hitstun > 0 or o.blockstun > 0):
			r["out"] = "blocked" if o.blockstun > 0 else "hit"
			r["gap"] = minf(g, was) # (he is already flying back on the frame the sim counts it)
			var belt: float = ((leg_world(d, "lead")[0] as Vector3).y + (leg_world(d, "rear")[0] as Vector3).y) * 0.5
			r["height"] = (leg[1] as Vector3).y - belt
			r["thigh"] = rad_to_deg(asin(clampf(((leg[1] as Vector3) - (leg[0] as Vector3)).normalized().y, -1, 1)))
			var fw: Vector3 = -a.global_transform.basis.z
			r["hips"] = (((leg[0] as Vector3) + (stand[0] as Vector3)) * 0.5 - a.global_position).dot(fw)
			r["stand"] = ((stand[2] as Vector3) - ((leg[0] as Vector3) + (stand[0] as Vector3)) * 0.5).dot(fw)
			r["ankle"] = ((stand[2] as Vector3).y - 0.07) * 100.0
		if dropped:
			r["deep"] = minf(r["deep"], g)
			break
		if active:
			r["best"] = minf(r["best"], g)
		r["deep"] = minf(r["deep"], g)
		r["top"] = maxf(r["top"], (leg[1] as Vector3).y)
		r["bend"] = minf(r["bend"], rad_to_deg(((leg[0] as Vector3) - (leg[1] as Vector3)).angle_to((leg[2] as Vector3) - (leg[1] as Vector3))))
	r["thrown"] = lunged
	scene.p1_override = 0
	scene.p2_override = 0
	for k in 60: # (one that drops him runs out like any other)
		if scene.sim.fighter(0).move_id == MoveDB.NONE:
			break
		await physics_frame
	for k in 14:
		await physics_frame
	r["home"] = ((leg_world(a, kn[2])[2] as Vector3).y - 0.07) * 100.0
	return r


func _throws(part: int) -> void:
	var kn: Array = KNEES[part]
	var m: Dictionary = MoveDB.get_move(kn[4])
	var reach: int = int(m["range_mm"]) + int(m["lunge_mm"])
	print("%s:" % String(kn[0]).capitalize())
	var ways: Array = [["standing", 0], ["walking in", FI.MOVE_FWD], ["backing off", FI.MOVE_BACK], ["circling left", FI.MOVE_LEFT],
		["circling right", FI.MOVE_RIGHT]]
	var men: Array = [["standing", 0], ["high guard", FI.BLOCK], ["ducking", FI.DUCK]]
	for man: Array in men:
		var n: int = 0
		var hits: int = 0
		var w: Dictionary = {"gap": -99.0, "deep": 99.0, "miss": 99.0, "height": 9.0, "hips": 9.0, "front": 0.0, "ankle": 0.0, "home": 0.0,
			"thigh": 90.0, "bend": 180.0}
		var bad: Array = []
		for way: Array in ways:
			for dist: int in [650, 720, 800, 880, reach - 20, reach + 30, reach + 120, reach + 300]:
				var from: int = dist + (300 if int(way[1]) == FI.MOVE_FWD else 0) - (120 if int(way[1]) == FI.MOVE_BACK and dist > 780 else 0)
				var r: Dictionary = await _throw(kn, from, way[1], man[1], [1, 1])
				n += 1
				var tag: String = "%s %d" % [way[0], from]
				if not r["thrown"]:
					bad.append(tag + " never came out")
					continue
				w["home"] = maxf(w["home"], r["home"])
				w["bend"] = minf(w["bend"], r["bend"])
				w["deep"] = minf(w["deep"], r["deep"])
				if r["out"] == "miss":
					w["miss"] = minf(w["miss"], r["best"])
					if float(r["best"]) < MISS_CM:
						bad.append("%s missed but touches (%.1f)" % [tag, r["best"]])
					continue
				hits += 1
				w["gap"] = maxf(w["gap"], r["gap"])
				w["height"] = minf(w["height"], r["height"])
				w["thigh"] = minf(w["thigh"], r["thigh"])
				w["hips"] = minf(w["hips"], r["hips"])
				w["front"] = maxf(w["front"], absf(r["stand"]))
				w["ankle"] = maxf(w["ankle"], r["ankle"])
				if float(r["gap"]) > TOUCH_CM or -float(r["deep"]) > (DUCK_CM if man[0] == "ducking" else DEEP_CM):
					bad.append("%s gap %.1f deep %.1f" % [tag, r["gap"], r["deep"]])
				if float(r["height"]) < ABOVE_BELT and man[0] != "ducking":
					bad.append("%s only %.2f above the belt" % [tag, r["height"]])
		_check(bad.is_empty() and hits >= 15 and n - hits >= 5, "v %s: %d thrown, %d landed: worst daylight %.1f cm, deepest %.1f, closest miss %.1f %s" % [
			man[0], n, hits, w["gap"], -float(w["deep"]), w["miss"], "" if bad.is_empty() else str(bad.size()) + ": " + ", ".join(bad.slice(0, 8))])
		_check(float(w["thigh"]) > -8.0 and float(w["bend"]) > 38.0, "v %s: lands at least %.0f cm above his hips, thigh %.0f deg from level or higher, knee folds to %.0f deg" % [
			man[0], float(w["height"]) * 100.0, w["thigh"], w["bend"]])
		_check(float(w["front"]) < STAND_OFF and float(w["ankle"]) < FLOOR_CM and float(w["home"]) < 6.0,
			"v %s: standing foot within %.0f cm of the hips, ankle %.1f cm up, hips %.0f cm forward or more, foot home again (%.1f cm)" % [
			man[0], float(w["front"]) * 100.0, w["ankle"], float(w["hips"]) * 100.0, w["home"]])
	# Low guard: it lands on the gloves in front of the ribs.
	var on: Array = []
	for dist: int in [700, 850, reach - 20]:
		var r: Dictionary = await _throw(kn, dist, 0, FI.BLOCK | FI.MOD_BODY, [1, 1])
		if r["out"] != "blocked" or -float(r["deep"]) > DEEP_CM:
			on.append("%d %s deep %.1f" % [dist, r["out"], -float(r["deep"])])
	_check(on.is_empty(), "v low guard: blocked every time, and not through it into the ribs %s" % ", ".join(on))
	var bad_w: Array = []
	var worst: float = -99.0
	var deep: float = 0.0
	for a in 3:
		for b in 3:
			for dist: int in [700, 860, reach + 60]:
				var r: Dictionary = await _throw(kn, dist, 0, 0, [a, b])
				if r["out"] == "miss":
					if float(r["best"]) < MISS_CM:
						bad_w.append("%d v %d at %d missed but touches (%.1f)" % [a, b, dist, r["best"]])
					continue
				worst = maxf(worst, r["gap"])
				deep = maxf(deep, -float(r["deep"]))
				if float(r["gap"]) > TOUCH_CM or -float(r["deep"]) > DEEP_CM + 0.5:
					bad_w.append("%d v %d at %d gap %.1f deep %.1f" % [a, b, dist, r["gap"], r["deep"]])
	_check(bad_w.is_empty(), "every pair of weight classes: worst daylight %.1f cm, deepest %.1f %s" % [worst, deep, ", ".join(bad_w.slice(0, 6))])


## Plays a sequence and follows both knees and the hips frame by frame.
func _flow() -> void:
	print("Into and out of everything else:")
	var L: int = FI.LEAD_KNEE_CHORD
	var R: int = FI.REAR_KNEE_CHORD
	var seqs: Array = [["jab, right knee", {2: FI.LEAD, 12: R}, 0], ["cross, left knee", {2: FI.REAR, 14: L}, 0],
		["left hook, right knee", {2: FI.LEAD | FI.MOD_HOOK, 16: R}, 0], ["right uppercut, left knee", {2: FI.REAR | FI.MOD_CLOSE, 16: L}, 0],
		["right knee, jab, cross", {2: R, 20: FI.LEAD, 30: FI.REAR}, 0], ["left knee, cross, hook", {2: L, 18: FI.REAR, 32: FI.LEAD | FI.MOD_HOOK}, 0],
		["left knee, right knee", {2: L, 22: R}, 0], ["right knee, left knee", {2: R, 24: L}, 0], ["leg kick, left knee", {2: FI.KICK_REAR, 46: L}, 0],
		["right knee out of the guard", {20: FI.KICK_REAR}, FI.BLOCK], ["left knee out of the guard", {20: FI.KICK_LEAD}, FI.BLOCK],
		["slip, left knee", {2: FI.SLIP_LEFT, 18: L}, 0], ["duck, right knee", {2: FI.DUCK, 18: R}, 0]]
	# (For scale, the kicks that were here before the knees.)
	var knee_max: float = 0.0
	var hip_max: float = 0.0
	for s: Array in [["jab, body kick", {2: FI.LEAD, 12: FI.KICK_REAR | FI.MOD_BODY}, 0], ["cross, left body kick", {2: FI.REAR, 14: FI.KICK_LEAD | FI.MOD_BODY}, 0],
			["duck, body kick", {2: FI.DUCK, 18: FI.KICK_REAR | FI.MOD_BODY}, 0]] + seqs:
		await _setup(850)
		var a: Node3D = scene._rigs[0]
		var knees: int = 0
		var landed: int = 0
		var prev: Array = []
		var jk: float = 0.0
		var jh: float = 0.0
		var last: int = -1
		var worst_gap: float = -99.0
		var was_stun: int = 0
		var near: float = 99.0
		for k in range(1, 100):
			scene.p1_override = int(s[1].get(k, 0)) | int(s[2])
			# (The other man stays in reach: this is about the movement, not about being pushed out of range.)
			await physics_frame
			var f: Object = scene.sim.fighter(0)
			var o: Object = scene.sim.fighter(1)
			if f.move_id != last and f.move_id != MoveDB.NONE and MoveDB.is_knee(f.move_id):
				knees += 1
			last = f.move_id
			if o.hitstun > was_stun and last != MoveDB.NONE and MoveDB.is_knee(last):
				landed += 1
				worst_gap = maxf(worst_gap, minf(near, gap_cm(a, scene._rigs[1], "lead" if last == MoveDB.LEAD_KNEE else "rear")))
			was_stun = o.hitstun
			near = gap_cm(a, scene._rigs[1], "lead" if last == MoveDB.LEAD_KNEE else "rear")
			var now: Array = [leg_world(a, "lead")[1], leg_world(a, "rear")[1], a.get("_pivot").global_position]
			if not prev.is_empty():
				jk = maxf(jk, maxf((now[0] - prev[0]).length(), (now[1] - prev[1]).length()))
				jh = maxf(jh, (now[2] - prev[2]).length())
			prev = now
		if String(s[0]).ends_with("body kick"):
			knee_max = maxf(knee_max, jk)
			hip_max = maxf(hip_max, jh)
			print("        (%s: knee %.0f cm, hips %.1f cm)" % [s[0], jk * 100.0, jh * 100.0])
			continue
		var want: int = 2 if String(s[0]).count("knee") == 2 else 1
		_check(knees == want and jk <= KNEE_CM * 0.01 + 0.005 and jh <= (hip_max + 0.005 if String(s[0]).begins_with("duck") else HIP_CM * 0.01) and worst_gap <= TOUCH_CM,
			"%-28s %d knee(s) thrown, %d landed; most in one frame: knee %.0f cm, hips %.1f cm" % [s[0], knees, landed, jk * 100.0, jh * 100.0])


static func _key(code: Key, down: bool) -> void:
	var e: InputEventKey = InputEventKey.new()
	e.physical_keycode = code
	e.keycode = code
	e.pressed = down
	Input.parse_input_event(e)


## What a press throws: `first` is held for a while, then `press` goes down with it.
static func _thrown(first: int, press: int) -> int:
	var sim: FightSim = FightSim.new(3)
	for k in 10:
		sim.step(first, 0)
	for k in 3:
		sim.step(first | press, 0)
	return sim.fighter(0).move_id


func _controls() -> void:
	print("Controls:")
	var A: int = FI.KICK_LEAD
	var B: int = FI.KICK_REAR
	var RT: int = FI.BLOCK
	var LT: int = FI.MOD_BODY
	var LB: int = FI.MOD_HOOK
	var RB: int = FI.MOD_CLOSE
	for c: Array in [["RT held, then A", RT, A, MoveDB.LEAD_KNEE], ["RT held, then B", RT, B, MoveDB.REAR_KNEE],
			["RT and A in the same instant", 0, RT | A, MoveDB.LEAD_KNEE], ["RT and B in the same instant", 0, RT | B, MoveDB.REAR_KNEE],
			["A", 0, A, MoveDB.LEAD_LEG_KICK], ["B", 0, B, MoveDB.REAR_LEG_KICK], ["LT + A", LT, A, MoveDB.LEAD_BODY_KICK], ["LT + B", LT, B, MoveDB.BODY_KICK],
			["LB + A", LB, A, MoveDB.LEAD_HEAD_KICK], ["LB + B", LB, B, MoveDB.HEAD_KICK], ["RB + A", RB, A, MoveDB.LEAD_HIGH_TEEP], ["RB + B", RB, B, MoveDB.REAR_HIGH_TEEP],
			["LB + RB + A", LB | RB, A, MoveDB.LEAD_HIGH_TEEP], ["LB + RB + B", LB | RB, B, MoveDB.REAR_HIGH_TEEP],
			["low guard (RT + LT) + A", RT | LT, A, MoveDB.LEAD_BODY_KICK], ["low guard (RT + LT) + B", RT | LT, B, MoveDB.BODY_KICK],
			["LT + RB + A", LT | RB, A, MoveDB.TEEP], ["LT + RB + B", LT | RB, B, MoveDB.REAR_TEEP],
			["RT + LB + A", RT | LB, A, MoveDB.LEAD_HEAD_KICK], ["RT + LB + B", RT | LB, B, MoveDB.HEAD_KICK], ["RT + X", RT, FI.LEAD, MoveDB.JAB], ["RT + Y", RT, FI.REAR, MoveDB.CROSS]]:
		var got: int = _thrown(c[1], c[2])
		_check(got == c[3], "%-28s %s" % [c[0], "nothing" if got < 0 else MoveDB.get_move(got)["name"]])
	# The guard still pulls a strike back (a feint) when it comes after it.
	var sim: FightSim = FightSim.new(3)
	for k in 4: sim.step(B, 0)
	sim.step(RT, 0)
	for k in 12: sim.step(0, 0) # (it is shown first, then comes back)
	_check(sim.fighter(0).move_id == MoveDB.NONE and sim.fighter(0).feint_lock > 0, "B, then RT a moment later: still a feint")
	# Letting go of RT during the knee changes nothing; holding it, the guard is back up afterwards.
	for hold: bool in [false, true]:
		sim = FightSim.new(3)
		for k in 6: sim.step(RT, 0)
		sim.step(RT | A, 0)
		var id: int = sim.fighter(0).move_id
		for k in 50: sim.step(RT if hold else 0, 0)
		_check(id == MoveDB.LEAD_KNEE and sim.fighter(0).move_id == MoveDB.NONE and (sim.fighter(0).blocking == 1) == hold,
			"left knee with RT %s: %s afterwards" % ["held on" if hold else "let go", "guard up" if hold else "hands free"])
	# The keyboard, through real key events.
	for c: Array in [["Space + K", KEY_K, MoveDB.LEAD_KNEE, [KEY_SPACE]], ["Space + L", KEY_L, MoveDB.REAR_KNEE, [KEY_SPACE]],
			["K", KEY_K, MoveDB.LEAD_LEG_KICK, []], ["L", KEY_L, MoveDB.REAR_LEG_KICK, []],
			["E + K", KEY_K, MoveDB.LEAD_BODY_KICK, [KEY_E]], ["E + L", KEY_L, MoveDB.BODY_KICK, [KEY_E]],
			["E + Shift + K", KEY_K, MoveDB.TEEP, [KEY_E, KEY_SHIFT]], ["E + Shift + L", KEY_L, MoveDB.REAR_TEEP, [KEY_E, KEY_SHIFT]],
			["Space + Q + K", KEY_K, MoveDB.LEAD_HEAD_KICK, [KEY_SPACE, KEY_Q]],
			["Space + E + K", KEY_K, MoveDB.LEAD_BODY_KICK, [KEY_SPACE, KEY_E]], ["Q + K", KEY_K, MoveDB.LEAD_HEAD_KICK, [KEY_Q]],
			["Shift + K", KEY_K, MoveDB.LEAD_HIGH_TEEP, [KEY_SHIFT]], ["Shift + L", KEY_L, MoveDB.REAR_HIGH_TEEP, [KEY_SHIFT]],
			["Space + Q + J", KEY_J, MoveDB.PUSH_OFF, [KEY_SPACE, KEY_Q]], ["Q + J", KEY_J, MoveDB.LEAD_HOOK, [KEY_Q]]]:
		for h: Key in c[3]:
			_key(h, true)
		await process_frame
		var held: int = PadInput.read_keyboard()
		_key(c[1], true)
		await process_frame
		var got: int = _thrown(held, PadInput.read_keyboard())
		_key(c[1], false)
		for h: Key in c[3]:
			_key(h, false)
		await process_frame
		_check(got == c[2], "%-28s %s" % [c[0], "nothing" if got < 0 else MoveDB.get_move(got)["name"]])
	# Both men, same presses: the same result to the last number, twice.
	var ends: Array = []
	for run in 2:
		var s2: FightSim = FightSim.new(77)
		for k in 900:
			var b1: int = FI.MOVE_FWD | ((RT | A) if k % 50 == 10 else 0) | ((RT | B) if k % 50 == 35 else 0)
			s2.step(b1, FI.MOVE_FWD | ((RT | B) if k % 47 == 5 else 0))
		ends.append(hash([s2.fighter(0).to_ints(), s2.fighter(1).to_ints()]))
	_check(ends[0] == ends[1], "a 15 s exchange of knees plays out identically twice")


func _fights(part: int) -> void:
	print("CPU fights:")
	# (The first eight fights in which a knee lands clean. When the fight rules change, pick them again.)
	await _drawn([1, 5, 12, 13] if part == 0 else [14, 15, 20, 21])


func _usage() -> void:
	# How often, over many fights (the sim alone, so it is quick).
	var thrown: Array = [{}, {}]
	var hit: Dictionary = {}
	var all: int = 0
	for sd: int in range(1, 25):
		var sim: FightSim = FightSim.new(sd)
		var ai: Array = [DummyAI.new(sd ^ 0xC0DE), DummyAI.new(sd ^ 0x5EED)]
		for k in 3600:
			var ev: Array = sim.step(ai[0].think(sim.state, 0, DummyAI.MODE_SPAR), ai[1].think(sim.state, 1, DummyAI.MODE_SPAR))
			for e: Dictionary in ev:
				if e["type"] == "strike_start":
					all += 1
					thrown[int(e["fighter"])][int(e["move"])] = int(thrown[int(e["fighter"])].get(int(e["move"]), 0)) + 1
				elif e["type"] == "hit":
					hit[int(e["move"])] = int(hit.get(int(e["move"]), 0)) + 1
	for id: int in [MoveDB.LEAD_KNEE, MoveDB.REAR_KNEE, MoveDB.BODY_KICK, MoveDB.LEAD_BODY_KICK, MoveDB.TEEP, MoveDB.REAR_LEG_KICK, MoveDB.LEAD_UPPERCUT, MoveDB.JAB]:
		var n: int = int(thrown[0].get(id, 0)) + int(thrown[1].get(id, 0))
		print("        %-14s thrown %4d (%.1f%% of strikes), landed %d" % [MoveDB.get_move(id)["name"], n, 100.0 * n / maxi(1, all), int(hit.get(id, 0))])
	for i in 2:
		var ln: int = int(thrown[i].get(MoveDB.LEAD_KNEE, 0))
		var rn: int = int(thrown[i].get(MoveDB.REAR_KNEE, 0))
		# (Which knee one corner prefers is chance; the point is that neither is forgotten.)
		_check(ln >= 5 and rn >= 5 and ln + rn < all / 6, "%s corner uses both knees, and not too much: %d left, %d right in 24 minutes" % [["red", "blue"][i], ln, rn])


func _drawn(seeds: Array) -> void:
	var landed: int = 0
	var worst: float = -99.0
	var deep: float = 0.0
	var where: String = ""
	var frames: int = 0
	# (Whether a knee lands in one of these fights at all is chance: on with new ones until there are a few to look at.)
	var more: Array = seeds.duplicate()
	for extra: int in 12:
		more.append(int(seeds[-1]) + 100 + extra)
	for sd: int in more:
		if landed >= 3 or (landed >= 1 and not seeds.has(sd) and frames >= 9000):
			break
		await _setup(1500)
		scene.sim = FightSim.new(sd)
		scene._ai = DummyAI.new(sd ^ 0x5EED)
		scene._ai1 = DummyAI.new(sd ^ 0xC0DE)
		scene.ai_mode = DummyAI.MODE_SPAR
		scene.p1_cpu = true
		scene.p1_override = -1
		scene.p2_override = -1
		var last: Array = [-1, -1]
		for k in 1500:
			await physics_frame
			frames += 1
			for i in 2:
				var f: Object = scene.sim.fighter(i)
				var o: Object = scene.sim.fighter(1 - i)
				if f.move_id != MoveDB.NONE and MoveDB.is_knee(f.move_id):
					if f.move_connected == 1 and last[i] == 0 and o.kd_timer == 0 and o.kneel_timer == 0 and o.blockstun == 0:
						landed += 1
						var g: float = gap_cm(scene._rigs[i], scene._rigs[1 - i], "lead" if f.move_id == MoveDB.LEAD_KNEE else "rear")
						if g > worst:
							worst = g
							where = "seed %d frame %d" % [sd, k]
						deep = maxf(deep, -g)
					last[i] = f.move_connected
				else:
					last[i] = -1
	_check(landed >= 1 and worst <= TOUCH_CM + 1.0 and deep <= DEEP_CM + 1.0, "%d clean knees in %d frames: worst daylight %.1f cm (%s), deepest %.1f" % [
		landed, frames, worst, where, deep])


func _init() -> void:
	scene = (load("res://world/DebugArena.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	for i in 4:
		await physics_frame
	var part: String = OS.get_environment("KNEE_PART")
	if part == "" or part == "controls":
		await _controls()
	if part == "" or part == "throws0":
		await _throws(0)
	if part == "" or part == "throws1":
		await _throws(1)
	if part == "" or part == "flow":
		await _flow()
	if part == "" or part == "usage":
		print("How often the CPU throws them:")
		_usage()
	if part == "" or part == "fights0":
		await _fights(0)
	if part == "" or part == "fights1":
		await _fights(1)
	print("%d / %d knee checks passed" % [checks - fails, checks])
	quit(1 if fails > 0 else 0)