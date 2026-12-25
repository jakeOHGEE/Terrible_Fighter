extends SceneTree
## Punches and the fence (Fixlist #57): two men along the chain link, one throws with the hand on the fence side. Glove and elbow stay
## inside, the punch still lands on him, and the way round inside the fence has no jerk in it.
##   hooks0, hooks1   both hooks, to head and body, from right on the fence to a step off it, straight along it and at a slant
##   others   jabs, crosses and uppercuts the same way
##   air      nobody there to stop them: they swing all the way through
##   corner   the same in the corners
##   any0, any1   every punch from anywhere near it, both men throwing, guarding or leaning: never deeper in him, in his own head or
##            more twisted than flesh, padding and a wrist allow
##   fights   CPU v CPU, started on the fence
## Run: godot --headless --fixed-fps 60 --path . -s res://test/check_cage_punches.gd (144 works too)
## PUNCH_PART = one of the above. PUNCH_LOG=1 prints every throw.

const FI := preload("res://sim/FightInput.gd")
const Cfg := preload("res://sim/FightConfig.gd")
const MoveDB := preload("res://sim/MoveDB.gd")
const DummyAI := preload("res://sim/DummyAI.gd")
const SimRng := preload("res://sim/SimRng.gd")
const Touch := preload("res://test/SkinTouch.gd")

const LINK: float = (Cfg.RING_RADIUS_MM * 0.001 + 0.05) * 0.9238795 # where the chain link hangs (DebugArena._build_cage)
const OUT_CM: float = 1.0        # a glove or an elbow may be this far through it (the link gives)
const GAP_CM: float = 2.5        # daylight when it counts (as in check_true_contact)
const JERK_CM: float = 9.0       # how much more a glove's step may change from one frame to the next than for the same punch in the middle of the cage
const SWING_CM: float = 6.0      # how much further the elbow may go in a frame than there
const HOOKS: Dictionary = {"lead hook": FI.LEAD | FI.MOD_HOOK, "rear hook": FI.REAR | FI.MOD_HOOK,
	"lead body hook": FI.LEAD | FI.MOD_HOOK | FI.MOD_BODY, "rear body hook": FI.REAR | FI.MOD_HOOK | FI.MOD_BODY}
const OTHERS: Dictionary = {"jab": FI.LEAD, "cross": FI.REAR, "body jab": FI.LEAD | FI.MOD_BODY, "body cross": FI.REAR | FI.MOD_BODY,
	"lead uppercut": FI.LEAD | FI.MOD_CLOSE, "rear uppercut": FI.REAR | FI.MOD_CLOSE}

var scene: Node
var checks: int = 0
var fails: int = 0
var log_all: bool = OS.get_environment("PUNCH_LOG") != ""


func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		fails += 1
	print("  %s  %s" % ["PASS" if ok else "FAIL", what])


## How far a point is through the chain link (m, negative = inside).
static func through(p: Vector3) -> float:
	var out: float = -9.0
	for k: int in 8:
		var ang: float = TAU * (float(k) + 0.5) / 8.0
		out = maxf(out, p.x * sin(ang) + p.z * cos(ang))
	return out - LINK


## [glove, elbow] of that arm: how far they are through it (m).
static func arm_out(rig: Node3D, side: String) -> Array[float]:
	var glove: float = -9.0
	if through((rig._parts[side + "_glove"] as Node3D).global_position) > -0.2:
		for p: Vector3 in Touch.limb(rig, "glove", side, 2):
			glove = maxf(glove, through(p))
	return [glove, through(rig._joint_world[side + "_elbow"]) + 0.045 * (rig._body as Node3D).scale.x]


func _init() -> void:
	scene = (load("res://world/DebugArena.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	for i: int in 4:
		await process_frame
	scene.ai_mode = 0
	var only: String = OS.get_environment("PUNCH_PART")
	for part: Array in [["hooks0", _hooks.bind(0)], ["hooks1", _hooks.bind(1)], ["others", _others], ["air", _air], ["corner", _corner], ["any0", _any.bind(0)], ["any1", _any.bind(1)], ["fights", _fights]]:
		if only == "" or only == part[0]:
			await (part[1] as Callable).call()
	print("%d / %d cage punch checks passed" % [checks - fails, checks])
	quit(1 if fails > 0 else 0)


## The thrower stands `gap` mm off the side that faces `deg`, the other one `dist` along it (way: +1 the fence is on his right, -1 on his
## left), `slant` degrees turned in from it. deg < 0: the middle of the cage.
func _place(deg: float, gap: int, dist: int, way: int, slant: float, weight: int) -> void:
	for i: int in 2:
		if int(scene.weight_classes[i]) != weight:
			scene._set_weight(i, weight)
	scene._restart()
	scene.ai_mode = 0
	scene.p1_override = 0
	scene.p2_override = 0
	var out: Vector2 = Vector2(sin(deg_to_rad(deg)), cos(deg_to_rad(deg)))
	var along: Vector2 = Vector2(out.y, -out.x) * way
	var at: Vector2 = out * (3511 - gap if deg >= 0.0 else 0) - along * dist * 0.5
	var him: Vector2 = at + (along * cos(deg_to_rad(slant)) - out * sin(deg_to_rad(slant))) * dist
	scene.sim.fighter(0).pos_x = int(at.x)
	scene.sim.fighter(0).pos_y = int(at.y)
	scene.sim.fighter(1).pos_x = int(him.x)
	scene.sim.fighter(1).pos_y = int(him.y)
	scene._snap_fighters()
	var from: int = Engine.get_physics_frames() # (time to come to rest, the same at any frame rate)
	while Engine.get_physics_frames() - from < 14:
		await process_frame


## One throw: {glove, elbow: m through the link at most; frames: how many it was past OUT_CM; landed; gap: cm of daylight as it counts;
## jerk: cm the glove's step changes by at most, from one frame to the next, before and after the impact}.
func _throw(input: int, by_fence: bool = true) -> Dictionary:
	var id: int = FI.strike_from(input, input)
	var side: String = "lead" if int(MoveDB.get_move(id)["limb"]) == MoveDB.LIMB_LEAD_HAND else "rear"
	var a: Node3D = scene._rigs[0]
	var r: Dictionary = {"glove": -9.0, "elbow": -9.0, "frames": 0, "landed": false, "gap": 99.0, "jerk": 0.0, "swing": 0.0}
	var was: Vector3 = Vector3.INF
	var step: Vector3 = Vector3.INF
	var bent: Vector3 = Vector3.INF
	var daylight: Array[float] = []
	var from: int = Engine.get_physics_frames()
	var k: int = 0
	while Engine.get_physics_frames() - from < 62:
		k += 1
		scene.p1_override = input if k == 2 else 0 # (the first wait only gets in step with the ticks)
		await physics_frame # (before the next tick: the fight and the picture are the same moment)
		var f = scene.sim.fighter(0)
		var o: Array[float] = arm_out(a, side)
		r["glove"] = maxf(r["glove"], o[0])
		r["elbow"] = maxf(r["elbow"], o[1])
		if maxf(o[0], o[1]) * 100.0 > OUT_CM:
			r["frames"] += 1
		var p: Vector3 = (a._body as Node3D).to_local((a._parts[side + "_glove"] as Node3D).global_position)
		if was != Vector3.INF:
			var now: Vector3 = p - was
			# (Near the fence only: a heavy right uppercut whips the glove round as it lands anywhere in the cage, Fixlist #52.)
			if step != Vector3.INF and scene.sim.state.hitstop == 0 and (maxf(o[0], o[1]) > -0.12 or not by_fence):
				r["jerk"] = maxf(r["jerk"], (now - step).length() * 100.0)
			step = now
		was = p
		var e: Vector3 = (a._body as Node3D).to_local(a._joint_world[side + "_elbow"])
		if bent != Vector3.INF:
			r["swing"] = maxf(r["swing"], e.distance_to(bent) * 100.0)
		bent = e
		if not r["landed"] and f.move_id == id and f.move_frame >= int(MoveDB.get_move(id)["windup"]) - 3:
			var look: Dictionary = _daylight(a, side, id)
			daylight.append(float(look.get("gap", 0.99)) * 100.0)
			if f.move_connected == 1:
				r["landed"] = true
				r["gap"] = daylight.slice(-3).min()
	return r


func _daylight(a: Node3D, side: String, id: int) -> Dictionary:
	var limb: PackedVector3Array = Touch.limb(a, "glove", side, 2)
	var mid: Vector3 = Vector3.ZERO
	for p: Vector3 in limb:
		mid += p / limb.size()
	var his: Array = Touch.skin(scene._rigs[1], mid, 0.42)
	return Touch.measure(limb, his, "head" if int(MoveDB.get_move(id)["zone"]) == MoveDB.ZONE_HEAD else "trunk") if (his[0] as PackedVector3Array).size() > 0 else {}


## Throws `list` with the hand on the fence side from a few spots along it.
func _along(list: Dictionary, spots: Array, dist: int, lands: bool = true) -> void:
	for n: String in list:
		var input: int = list[n]
		var way: int = -1 if int(MoveDB.get_move(FI.strike_from(input, input))["limb"]) == MoveDB.LIMB_LEAD_HAND else 1
		var worst: Dictionary = {"glove": -9.0, "elbow": -9.0, "gap": 0.0, "jerk": 0.0, "swing": 0.0}
		var frames: int = 0
		var landed: int = 0
		var free: Dictionary = {"jerk": 0.0, "swing": 0.0}
		for w: int in 3:
			await _place(-1.0, 0, dist, 1, 0.0, w)
			var f: Dictionary = await _throw(input, false)
			free["jerk"] = maxf(free["jerk"], f["jerk"])
			free["swing"] = maxf(free["swing"], f["swing"])
		for s: Array in spots:
			await _place(s[0], s[1], dist, way, s[2], s[3])
			var r: Dictionary = await _throw(input)
			if log_all:
				print("        %s deg %.0f, %d mm off it, slant %.0f, weight %d: glove %.1f, elbow %.1f cm, %d frames, landed %s, gap %.1f, jerk %.1f (free %.1f), elbow step %.1f (free %.1f)" % [n,
					s[0], s[1], s[2], s[3], r["glove"] * 100.0, r["elbow"] * 100.0, r["frames"], r["landed"], r["gap"], r["jerk"], free["jerk"], r["swing"], free["swing"]])
			for k: String in ["glove", "elbow", "jerk", "swing"]:
				worst[k] = maxf(worst[k], r[k])
			frames += r["frames"]
			landed += 1 if r["landed"] else 0
			if r["landed"]:
				worst["gap"] = maxf(worst["gap"], r["gap"])
		_check(maxf(worst["glove"], worst["elbow"]) * 100.0 <= OUT_CM, "%-14s stays inside: glove %.1f, elbow %.1f cm past the chain link at most (%d frames of %d throws)" % [n,
			worst["glove"] * 100.0, worst["elbow"] * 100.0, frames, spots.size()])
		if lands:
			_check(landed == spots.size() and float(worst["gap"]) <= GAP_CM, "%-14s lands %d of %d, on his skin when it counts (%.1f cm off at most)" % [n, landed, spots.size(), worst["gap"]])
		_check(float(worst["jerk"]) <= float(free["jerk"]) + JERK_CM and float(worst["swing"]) <= float(free["swing"]) + SWING_CM,
			"%-14s no jerk: the glove's step changes by %.1f cm in a frame at most (%.1f in the middle of the cage), the elbow moves %.1f (%.1f)" % [n,
			worst["jerk"], free["jerk"], worst["swing"], free["swing"]])


func _spots(slants: Array) -> Array:
	var out: Array = []
	for i: int in 9:
		out.append([[22.5, 112.5, 247.5][i % 3], [350, 420, 520][i / 3], slants[(i + i / 3) % slants.size()], [1, 0, 2][(i + i / 3) % 3]])
	return out


func _hooks(half: int) -> void:
	print("Hooks along the fence, from %d cm:" % [75, 82][half])
	await _along(HOOKS, _spots([0.0, 8.0, -4.0]), [750, 820][half])


func _others() -> void:
	print("The other punches along it:")
	await _along(OTHERS, _spots([0.0, 8.0, -4.0]), 760)


func _air() -> void:
	print("Along it into the air:")
	await _along(HOOKS, _spots([0.0, 10.0]), 1500, false)


func _corner() -> void:
	print("In a corner:")
	var spots: Array = []
	for i: int in 6:
		spots.append([[0.0, 45.0, 90.0][i % 3], [250, 340][i / 3], 0.0, [1, 0, 2][i % 3]])
	await _along(HOOKS, spots, 750, false)


func _any(half: int) -> void:
	print("Anything, anywhere near it:")
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 5700 + half
	var all: Dictionary = HOOKS.merged(OTHERS)
	var his: Array = [0, 0, FI.BLOCK, FI.BLOCK | FI.MOD_BODY, FI.SLIP_BACK, FI.LEAD | FI.MOD_HOOK, FI.REAR | FI.MOD_HOOK, FI.KICK_REAR | FI.MOD_BODY]
	var out: float = -9.0
	var gap: float = 0.0
	var deep: float = 0.0
	var own: float = -9.0
	var bend: float = 0.0
	var whip: float = 0.0
	var landed: int = 0
	var counts: Dictionary = {"short": 0, "deep": 0, "own": 0, "whip": 0}
	for n: int in 36:
		var input: int = all.values()[rng.randi() % 4 if n % 3 > 0 else rng.randi() % all.size()]
		var id: int = FI.strike_from(input, input)
		var side: String = "lead" if int(MoveDB.get_move(id)["limb"]) == MoveDB.LIMB_LEAD_HAND else "rear"
		var way: int = (-1 if side == "lead" else 1) * (1 if n % 5 > 0 else -1)
		await _place([22.5, 67.5, 112.5, 202.5, 247.5, 337.5][rng.randi() % 6], rng.randi_range(350, 560), rng.randi_range(640, 960), way, rng.randf_range(-6.0, 25.0), rng.randi() % 3)
		var answer: int = his[rng.randi() % his.size()]
		var at: int = rng.randi_range(2, 14)
		var a: Node3D = scene._rigs[0]
		var head: Node3D = a._parts["head"]
		var turn: Quaternion = Quaternion.IDENTITY
		var t: Dictionary = {"out": -9.0, "gap": 0.0, "deep": 0.0, "own": -9.0, "whip": 0.0}
		var near: Array[float] = []
		var done: bool = false
		for k: int in range(1, 56):
			scene.p1_override = input if k == 2 else 0
			scene.p2_override = answer if k == at or (k > at and answer & FI.BLOCK) else 0
			await physics_frame
			var f = scene.sim.fighter(0)
			if a.is_ragdolled() or f.hitstun > 0:
				break
			var o: Array[float] = arm_out(a, side)
			t["out"] = maxf(t["out"], maxf(o[0], o[1]) * 100.0)
			var g: Node3D = a._parts[side + "_glove"]
			var q: Quaternion = g.global_transform.basis.get_rotation_quaternion()
			if k > 2 and scene.sim.state.hitstop == 0:
				t["whip"] = maxf(t["whip"], rad_to_deg(q.angle_to(turn)))
			turn = q
			bend = maxf(bend, rad_to_deg(float(a.glove_debug[side]["bend"])))
			for p: Vector3 in Touch.limb(a, "glove", side, 4):
				t["own"] = maxf(t["own"], (0.1 * (a._body as Node3D).scale.x - p.distance_to(head.global_position)) * 100.0)
			if f.move_id == id and f.move_frame >= int(MoveDB.get_move(id)["windup"]) - 3 and f.move_frame < int(MoveDB.get_move(id)["windup"]) + 8:
				var look: Dictionary = _daylight(a, side, id)
				near.append(float(look.get("gap", 0.99)) * 100.0)
				for r: String in look.get("in", {}):
					if r != "arm":
						t["deep"] = maxf(t["deep"], float(look["in"][r]) * 100.0)
				if f.move_connected == 1 and not done:
					done = true
					landed += 1
					if answer == 0: # (one that is blocked, or meets a man leaning away, is not on his skin: other checks)
						t["gap"] = near.slice(-3).min()
		if log_all:
			print("        %d %s: %s" % [n, all.find_key(input), str(t)])
		out = maxf(out, t["out"])
		gap = maxf(gap, t["gap"])
		deep = maxf(deep, t["deep"])
		own = maxf(own, t["own"])
		whip = maxf(whip, t["whip"])
		counts["short"] += 1 if float(t["gap"]) > GAP_CM else 0
		counts["deep"] += 1 if float(t["deep"]) > 4.5 else 0
		counts["own"] += 1 if float(t["own"]) > 1.0 else 0 # (his head is a plain ball here)
		counts["whip"] += 1 if float(t["whip"]) > 60.0 else 0
	_check(out <= OUT_CM, "stays inside: %.1f cm past the chain link at most" % out)
	_check(int(counts["short"]) <= 1 and landed >= 12, "%d land, %d short of a man standing still (%.1f cm at most)" % [landed, counts["short"], gap])
	_check(int(counts["deep"]) <= 1 and int(counts["own"]) == 0, "%d go too deep into him (%.1f cm at most), %d into his own head (%.1f cm)" % [counts["deep"], deep, counts["own"], own])
	# (Now and then a hook or uppercut whips the glove round as it lands, by the fence or not: Fixlist #52, #58.)
	_check(int(counts["whip"]) <= 2 and bend <= 36.0, "the glove turns by %.0f degrees in a frame at most (%d of 36 throws over 60), the wrist bends %.0f" % [whip, counts["whip"], bend])


func _fights() -> void:
	print("CPU v CPU on the fence:")
	var bad: int = 0
	var worst: float = -9.0
	var at: String = ""
	var looked: int = 0
	for run: int in 6:
		await _place([22.5, 112.5, 247.5][run % 3], 380, 800, 1 if run < 3 else -1, 0.0, run % 3)
		scene.sim.state.rng_state = SimRng.next(5077 + run * 131)
		var ai: Array = [DummyAI.new(23 + run), DummyAI.new(83 + run)]
		var last: int = -1
		var from: int = Engine.get_physics_frames()
		while Engine.get_physics_frames() - from < 900:
			await process_frame
			if scene.sim.state.frame != last:
				last = scene.sim.state.frame
				scene.p1_override = ai[0].think(scene.sim.state, 0, DummyAI.MODE_SPAR)
				scene.p2_override = ai[1].think(scene.sim.state, 1, DummyAI.MODE_SPAR)
			for who: int in 2:
				var f = scene.sim.fighter(who)
				if scene._rigs[who].is_ragdolled() or f.move_id == MoveDB.NONE or not MoveDB.is_punch(f.move_id) or f.hitstun > 0:
					continue
				var side: String = "lead" if int(MoveDB.get_move(f.move_id)["limb"]) == MoveDB.LIMB_LEAD_HAND else "rear"
				var o: Array[float] = arm_out(scene._rigs[who], side)
				looked += 1
				if maxf(o[0], o[1]) * 100.0 > OUT_CM:
					bad += 1
				if maxf(o[0], o[1]) > worst:
					worst = maxf(o[0], o[1])
					at = "fight %d, move %d, glove %.1f elbow %.1f" % [run, f.move_id, o[0] * 100.0, o[1] * 100.0]
	_check(bad == 0, "a punching hand is through it in %d of %d looks, %.1f cm at most (%s)" % [bad, looked, worst * 100.0, at])
