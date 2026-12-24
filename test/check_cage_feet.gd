extends SceneTree
## Feet and the fence: no part of either foot (heel, toes, sides) goes past the edge of the canvas, whatever he does
## there, and he still fights right up against the chain link, on feet that don't cross, jitter or drag. Hit hard with his
## back to it, his head, back, elbows and gloves stop at the chain link.
## Run: godot --headless --fixed-fps 60 --path . -s res://test/check_cage_feet.gd (144 works too)
## CAGE_PART = back | circle | strikes | hurt | slammed | knee | turns | fight for one part only.

const FI := preload("res://sim/FightInput.gd")
const Cfg := preload("res://sim/FightConfig.gd")
const MoveDB := preload("res://sim/MoveDB.gd")
const DummyAI := preload("res://sim/DummyAI.gd")
const SimRng := preload("res://sim/SimRng.gd")

const PAST_CM: float = 0.5        # what a foot may be past the edge of the canvas
const LINK_CM: float = 4.7         # the chain link hangs this far outside that edge (DebugArena._build_cage)
const PRESSED_CM: float = 37.0    # backed up, his middle is no further from the fence than this
## The outline of a foot as FighterMesh draws it: along the foot from its middle (toes +), to the side. m, middleweight.
const PRINT: Array[Vector2] = [Vector2(-0.1, 0), Vector2(-0.085, -0.032), Vector2(-0.085, 0.032), Vector2(0.08, -0.048),
	Vector2(0.08, 0.048), Vector2(0.119, -0.033), Vector2(0.119, 0.033), Vector2(0.126, 0)]
const WEIGHTS: Array[String] = ["light", "middle", "heavy"]
const STRIKES: Dictionary = {"jab": FI.LEAD, "cross": FI.REAR, "lead hook": FI.LEAD | FI.MOD_HOOK, "rear hook": FI.REAR | FI.MOD_HOOK,
	"leg kick": FI.KICK_REAR, "body kick": FI.KICK_REAR | FI.MOD_BODY, "head kick": FI.KICK_REAR | FI.MOD_HOOK,
	"lead leg kick": FI.KICK_LEAD, "lead body kick": FI.KICK_LEAD | FI.MOD_BODY, "lead head kick": FI.KICK_LEAD | FI.MOD_HOOK,
	"teep": FI.TEEP_CHORD, "rear teep": FI.REAR_TEEP_CHORD, "knee": FI.REAR_KNEE_CHORD, "lead knee": FI.LEAD_KNEE_CHORD, "push": FI.PUSH_OFF_CHORD}

var scene: Node
var checks: int = 0
var fails: int = 0
var worst: float = -9.0      # cm past the edge, since _begin
var worst_at: String = ""
var worst_body: Dictionary = {} # part -> cm its skin is past the edge
var crossed: int = 0
var looked: int = 0
var nearest: float = 99.0    # cm from his middle to the fence
var steps: int = 0
var drift: float = 0.0       # m the feet travelled
var _was: Dictionary = {}
var _air: Dictionary = {}
var _ko: bool = false


func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		fails += 1
	print("  %s  %s" % ["PASS" if ok else "FAIL", what])


## How far a point is past the edge of the canvas (m): the furthest of the eight sides.
static func past(p: Vector3) -> float:
	var out: float = -9.0
	for k: int in 8:
		var ang: float = TAU * (float(k) + 0.5) / 8.0
		out = maxf(out, p.x * sin(ang) + p.z * cos(ang))
	return out - Cfg.RING_RADIUS_MM * 0.001 * cos(PI / 8.0)


func _init() -> void:
	scene = (load("res://world/DebugArena.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	for i: int in 4:
		await process_frame
	scene.ai_mode = 0
	var only: String = OS.get_environment("CAGE_PART")
	for part: Array in [["back", _part_back], ["circle", _part_circle], ["strikes", _part_strikes], ["hurt", _part_hurt], ["slammed", _part_slammed], ["knee", _part_knee],
			["turns", _part_turns], ["fight", _part_fight]]:
		if only == "" or only == part[0]:
			await (part[1] as Callable).call()
	print("%d / %d cage foot checks passed" % [checks - fails, checks])
	quit(1 if fails > 0 else 0)


## Fighter 1 `away` mm from the middle in the direction `deg` (a corner is every 45, the middle of a side in between), the other one`n## `dist` in front of him, `slant` degrees off the straight line back to the middle.
func _place(deg: float, away: int, dist: int, weight: int = 1, slant: float = 0.0) -> void:
	for i: int in 2:
		if int(scene.weight_classes[i]) != weight:
			scene._set_weight(i, weight)
	scene._restart()
	scene.ai_mode = 0
	scene.p1_override = 0
	scene.p2_override = 0
	var dir: Vector2 = Vector2(sin(deg_to_rad(deg)), cos(deg_to_rad(deg)))
	var at: Vector2 = dir * away
	var him: Vector2 = at - dir.rotated(deg_to_rad(slant)) * dist
	scene.sim.fighter(0).pos_x = int(at.x)
	scene.sim.fighter(0).pos_y = int(at.y)
	scene.sim.fighter(1).pos_x = int(him.x)
	scene.sim.fighter(1).pos_y = int(him.y)
	scene._snap_fighters()
	for k: int in 3:
		await process_frame


func _begin() -> void:
	worst = -9.0
	worst_at = ""
	worst_body = {}
	crossed = 0
	looked = 0
	nearest = 99.0
	_ko = false
	_count()


func _count() -> void:
	steps = 0
	drift = 0.0
	_was = {}
	_air = {}


## The outline of both feet as they are drawn.
func _feet_out(rig: Node3D, tag: String) -> void:
	for side: String in ["lead", "rear"]:
		var xf: Transform3D = (rig._parts[side + "_foot"] as Node3D).global_transform
		var on: Vector3 = xf.basis.y.normalized()
		var across: Vector3 = xf.basis.x.normalized()
		for p: Vector2 in PRINT:
			var out: float = past(xf.origin + (on * p.x + across * p.y) * (rig._body as Node3D).scale.x) * 100.0
			if out > worst:
				worst = out
				worst_at = "%s foot, %s" % [side, tag]


func _look(who: int, tag: String) -> void:
	var rig: Node3D = scene._rigs[who]
	if not rig.is_ragdolled():
		_feet_out(rig, tag)
	if rig.is_ragdolled() or scene.sim.fighter(who).kd_timer > 0 or scene.sim.fighter(who).kneel_timer > 0 \
			or scene.sim.fighter(who).slip_timer > 0 or scene.sim.fighter(who).is_ko == 1:
		_ko = true
		_was = {}
		return
	var k: float = (rig._body as Node3D).scale.x
	for side: String in ["lead", "rear"]:
		var ankle: Vector3 = rig._foot_world(side)
		var air: bool = float(rig._feet[side]["t"]) >= 0.0
		if air and not bool(_air.get(side, false)):
			steps += 1
		_air[side] = air
		var flat: Vector3 = Vector3(ankle.x, 0, ankle.z)
		if _was.has(side):
			drift += flat.distance_to(_was[side])
		_was[side] = flat
	for b: Array in [["pelvis", 0.13], ["chest", 0.12], ["head", 0.1], ["lead_glove", 0.07], ["rear_glove", 0.07]]:
		if rig._parts.has(b[0]):
			var c: Vector3 = (rig._parts[b[0]] as Node3D).global_position
			worst_body[b[0]] = maxf(float(worst_body.get(b[0], -99.0)), (past(c) + float(b[1]) * k) * 100.0)
	nearest = minf(nearest, -past(rig.global_position) * 100.0)
	if rig._kick.is_empty() and scene.sim.fighter(who).move_id == MoveDB.NONE and not rig.stroll.on:
		looked += 1
		var a: Vector3 = rig._body.to_local(rig._foot_world("lead"))
		var c: Vector3 = rig._body.to_local(rig._foot_world("rear"))
		if c.z - a.z < 0.15 or c.x - a.x < 0.05:
			crossed += 1


func _run(frames: int, p1: int, p2: int, tag: String) -> void:
	scene.p1_override = p1
	scene.p2_override = p2
	# (Counted in physics steps: the same length of fight at any frame rate.)
	var from: int = Engine.get_physics_frames()
	while Engine.get_physics_frames() - from < frames:
		await process_frame
		_look(0, tag)


func _says() -> String:
	return "%.1f cm past the edge at most (%s)" % [worst, worst_at]


# ------------------------------------------------------------------ walking back into it
func _part_back() -> void:
	print("Backing into the fence, 8 to 16 directions:")
	for w: int in 3:
		_begin()
		var far: float = 0.0
		var restless: int = 0
		var slid: float = 0.0
		for i: int in (16 if w == 1 else 8):
			var deg: float = 11.25 * float(i * (5 if w == 1 else 11) % 32)
			await _place(deg, 2750, 1300, w, [0.0, 25.0, -25.0][i % 3])
			nearest = 99.0
			await _run(75, FI.MOVE_BACK, 0, "backing up at %d deg" % int(deg))
			far = maxf(far, nearest)
			await _run(25, 0, 0, "standing at %d deg" % int(deg))
			_count()
			await _run(30, 0, 0, "standing at %d deg" % int(deg))
			restless += steps
			slid = maxf(slid, drift)
			# Still pushing back against it he must not march on the spot either.
			await _run(25, FI.MOVE_BACK, 0, "pushing at %d deg" % int(deg))
		_check(worst <= PAST_CM, "%-6s %s" % [WEIGHTS[w], _says()])
		_check(far <= PRESSED_CM, "%-6s gets right up to it: his middle %.0f cm away or less" % [WEIGHTS[w], far])
		_check(crossed == 0, "%-6s his feet keep their shape (%d of %d frames not)" % [WEIGHTS[w], crossed, looked])
		_check(restless == 0 and slid < 0.02, "%-6s and stand still there (%d steps, %.1f cm)" % [WEIGHTS[w], restless, slid * 100.0])
		print("        trunk and hands: %s" % _body_says())


func _body_says() -> String:
	var out: PackedStringArray = []
	for p: String in worst_body:
		out.append("%s %.0f" % [p, worst_body[p]])
	return ", ".join(out) + " cm past the edge"


# ------------------------------------------------------------------ along it
func _part_circle() -> void:
	print("Along the fence, both ways:")
	for w: int in [0, 2]:
		for way: int in [FI.MOVE_LEFT, FI.MOVE_RIGHT]:
			_begin()
			await _place(10.0, 3050, 1100, w)
			await _run(20, FI.MOVE_BACK, 0, "backing up")
			_count()
			# (The other one follows him, so he stays on the fence all the way.)
			for k: int in 5:
				await _run(50, way | FI.MOVE_BACK, FI.MOVE_FWD, "circling back")
				await _run(24, way, FI.MOVE_FWD, "circling")
			_check(worst <= PAST_CM, "%-6s to his %s: %s" % [WEIGHTS[w], "left" if way == FI.MOVE_LEFT else "right", _says()])
			_check(crossed == 0 and steps >= 12, "%-6s to his %s: he walks, %d steps, feet never cross (%d of %d frames)" % [WEIGHTS[w],
				"left" if way == FI.MOVE_LEFT else "right", steps, crossed, looked])


# ------------------------------------------------------------------ striking with his back to it
func _part_strikes() -> void:
	print("Every strike with his back to a side and in a corner:")
	for w: int in [0, 2]:
		for deg: float in [22.5, 90.0]:
			_begin()
			for s: String in STRIKES:
				await _place(deg, 3300, 900, w, 15.0 if STRIKES.keys().find(s) % 2 == 0 else -15.0)
				await _run(12, FI.MOVE_BACK, 0, "backing up")
				await _run(1, STRIKES[s], 0, s)
				await _run(54, 0, 0, s)
			_check(worst <= PAST_CM, "%-6s %s: %s" % [WEIGHTS[w], "side" if deg == 22.5 else "corner", _says()])


# ------------------------------------------------------------------ being hit into it
func _part_hurt() -> void:
	print("Hit and pushed into it:")
	for w: int in [0, 2]:
		_begin()
		for deg: float in [22.5, 60.0, 90.0]:
			for s: String in ["cross", "body kick", "head kick", "teep", "rear teep", "push", "leg kick"]:
				await _place(deg, 3000, 720 if s == "push" else 900, w)
				await _run(12, 0, 0, s)
				await _run(1, 0, STRIKES[s], "hit by a " + s)
				await _run(60, 0, 0, "hit by a " + s)
		_check(worst <= PAST_CM, "%-6s %s" % [WEIGHTS[w], _says()])
		print("        trunk and hands: %s" % _body_says())


# ------------------------------------------------------------------ hit hard with his back on it
func _part_slammed() -> void:
	print("Hit hard with his back on it:")
	for w: int in [1, 2]:
		_begin()
		var elbow: float = -99.0
		var quickest: float = 0.0 # cm a frame, his head
		var landed: int = 0
		for deg: float in [22.5, 45.0, 200.0]:
			for s: String in ["cross", "lead hook", "rear hook", "body kick", "head kick", "knee", "rear teep"]:
				await _place(deg, 3280, 720 if s == "knee" else 880, w)
				await _run(12, FI.MOVE_BACK, 0, s)
				scene.sim.fighter(0).stamina = 200
				scene.sim.fighter(0).hp_legs = 400
				var rig: Node3D = scene._rigs[0]
				var head: Vector3 = rig._parts["head"].global_position
				var hp: int = _hp(0)
				var start: int = Engine.get_physics_frames()
				scene.p1_override = 0
				while Engine.get_physics_frames() - start < 50:
					scene.p2_override = STRIKES[s] if Engine.get_physics_frames() == start else 0
					var from: int = Engine.get_physics_frames()
					await process_frame
					_look(0, "hit by a " + s)
					if rig.is_ragdolled():
						break
					for side: String in ["lead", "rear"]:
						elbow = maxf(elbow, past(rig._joint_world[side + "_elbow"]) * 100.0)
					var now: Vector3 = rig._parts["head"].global_position
					quickest = maxf(quickest, now.distance_to(head) * 100.0 / maxf(1.0, float(Engine.get_physics_frames() - from)))
					head = now
				landed += 1 if _hp(0) < hp else 0
		_check(landed >= 15, "%-6s hit %d times out of 21" % [WEIGHTS[w], landed])
		_check(float(worst_body["head"]) < LINK_CM and float(worst_body["chest"]) < LINK_CM and float(worst_body["pelvis"]) < LINK_CM,
			"%-6s his head and back stay inside (head %.1f, back %.1f, seat %.1f cm past the edge, the chain link hangs at %.1f)" % [
			WEIGHTS[w], worst_body["head"], worst_body["chest"], worst_body["pelvis"], LINK_CM])
		_check(maxf(worst_body["lead_glove"], worst_body["rear_glove"]) < LINK_CM and elbow < LINK_CM, "%-6s his gloves and elbows too (%.1f and %.1f, elbows %.1f)" % [
			WEIGHTS[w], worst_body["lead_glove"], worst_body["rear_glove"], elbow])
		_check(quickest < 20.0, "%-6s and his head is stopped there, not put there (%.1f cm in a frame at most)" % [WEIGHTS[w], quickest])


func _hp(who: int) -> int:
	return scene.sim.fighter(who).hp_head + scene.sim.fighter(who).hp_body


# ------------------------------------------------------------------ down on a knee there
func _part_knee() -> void:
	print("Dropped to a knee against it:")
	for w: int in [0, 2]:
		_begin()
		for deg: float in [22.5, 45.0]:
			await _place(deg, 3300, 1100, w)
			await _run(12, FI.MOVE_BACK, 0, "backing up")
			var ev: Array[Dictionary] = []
			scene.sim._knockdown(0, true, ev, 1)
			await _run(Cfg.KNOCKDOWN_KNEE_FRAMES + 40, 0, 0, "taking a knee")
			_check(scene.sim.fighter(0).kd_timer == 0 and _ko, "%-6s up again at %d deg" % [WEIGHTS[w], int(deg)])
		_check(worst <= PAST_CM, "%-6s %s" % [WEIGHTS[w], _says()])


# ------------------------------------------------------------------ changing direction
func _part_turns() -> void:
	print("Changing direction against it:")
	for w: int in [0, 2]:
		_begin()
		for deg: float in [22.5, 45.0, 75.0]:
			await _place(deg, 3150, 1000, w)
			for k: int in 4:
				for go: int in [FI.MOVE_BACK, FI.MOVE_LEFT, FI.MOVE_BACK | FI.MOVE_RIGHT, FI.MOVE_FWD, FI.MOVE_BACK | FI.MOVE_LEFT]:
					await _run(9 + k * 3, go, 0, "turning about")
			await _run(8, FI.MOVE_BACK, 0, "turning about")
			await _run(1, FI.MOVE_BACK | FI.REAR, 0, "a cross going back")
			await _run(40, FI.MOVE_BACK, 0, "a cross going back")
		_check(worst <= PAST_CM and crossed == 0, "%-6s %s, feet crossed in %d of %d frames" % [WEIGHTS[w], _says(), crossed, looked])


# ------------------------------------------------------------------ CPU v CPU on fixed seeds, started on the fence
func _part_fight() -> void:
	print("CPU v CPU, both of them:")
	_begin()
	for run: int in 3:
		await _place([22.5, 90.0, 200.0][run], 3300, 900, run)
		scene.sim.state.rng_state = SimRng.next(4021 + run * 97)
		var ai: Array = [DummyAI.new(11 + run), DummyAI.new(71 + run)]
		var last: int = -1
		var from: int = Engine.get_physics_frames()
		while Engine.get_physics_frames() - from < 1200:
			await process_frame
			if scene.sim.state.frame != last:
				last = scene.sim.state.frame
				scene.p1_override = ai[0].think(scene.sim.state, 0, DummyAI.MODE_SPAR)
				scene.p2_override = ai[1].think(scene.sim.state, 1, DummyAI.MODE_SPAR)
			for who: int in 2:
				_look(who, "fight %d at %.1f s" % [run, float(Engine.get_physics_frames() - from) / 60.0])
	_check(worst <= PAST_CM, _says())
	print("        trunk and hands: %s" % _body_says())
