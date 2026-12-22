## The body holds together (head on the neck, every joint) from the punch to back in his stance, and he
## gets up off a planted hand from however he lies.
## Falls: every kind of strike, in the open and against the fence, light / middle / heavyweight.
## Get-ups: laid on his back, front, left and right side, in the open and by the fence, for both hands.
## Run: godot --headless --fixed-fps 60 --path . -s res://test/check_ragdoll_joints.gd
## One part only (they don't depend on each other): RAG_PART = mid | cage | light | heavy | up | up_cage
## RAG_REDUCED=1 runs it with the reduced motion setting on.
## Works at any render rate (everything is measured per physics step).
extends SceneTree

const FightInput := preload("res://sim/FightInput.gd")
const Cfg := preload("res://sim/FightConfig.gd")
const FighterRig := preload("res://world/FighterRig.gd")
const NECK_CM: float = 4.0       # it came apart by 12.4 cm before the ragdoll muscles were fixed
const JOINT_CM: float = 6.0
const SHAKES: int = 8            # times the head's spin may reverse in the first second (it was 56)
const SINK_CM: float = 7.0       # how far a trunk part may press into the canvas for a moment
const FASTEST: float = 7.5       # m/s any part of him moves as he gets up and back into his stance (a walking step is 6.7, a snap 15 or more)
const HAND_TICKS: int = 24       # physics steps the pushing hand spends on the canvas
const HAND_SLIDE_CM: float = 14.0

const MOVES: Dictionary = {"cross": FightInput.REAR, "jab": FightInput.LEAD, "lead hook": FightInput.LEAD | FightInput.MOD_HOOK,
	"rear hook": FightInput.REAR | FightInput.MOD_HOOK, "rear uppercut": FightInput.REAR | FightInput.MOD_CLOSE,
	"head kick": FightInput.KICK_REAR | FightInput.MOD_HOOK, "body cross": FightInput.REAR | FightInput.MOD_BODY,
	"high teep": FightInput.HIGH_TEEP_CHORD, "rear high teep": FightInput.REAR_HIGH_TEEP_CHORD}

var scene: Node
var _seen: Dictionary = {}   # part -> where it was drawn last frame
var _fast: float = 0.0
var _fast_at: String = ""
var _watch: bool = false
var _span: float = 0.0
var rig: Node3D
var fails: int = 0
var checks: int = 0


func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		fails += 1
	print("  %s  %s" % ["PASS" if ok else "FAIL", what])


func _steps(k: int) -> void:
	for i: int in k:
		await physics_frame


## Knocks fighter 2 down with `move`. False if the strike didn't do it.
func _knock_down(move: String, y: int, weight: int) -> bool:
	scene._set_weight(1, weight)
	scene._restart()
	await _steps(4)
	var s: Object = scene.sim
	rig = scene._rigs[1]
	s.fighter(0).pos_x = 0
	s.fighter(0).pos_y = y + (1000 if (move == "head kick" or move.ends_with("teep")) else 760)
	s.fighter(1).pos_x = 0
	s.fighter(1).pos_y = y
	scene._snap_fighters()
	await _steps(6)
	s.fighter(1).hp_head = 15
	s.fighter(1).hp_body = 15
	scene.p1_override = MOVES[move]
	await process_frame
	await physics_frame
	scene.p1_override = 0
	for i: int in 90:
		if rig.is_ragdolled():
			return true
		await physics_frame
	return false


## Runs after the arena each frame: how fast each part moves on screen.
func _look(delta: float) -> void:
	if not _watch:
		_seen.clear()
		_span = 0.0
		return
	_span += delta
	if _span < 0.0333: # (the ragdoll moves 60 times a second whatever the frame rate, so not per frame)
		return
	delta = _span
	_span = 0.0
	for p: String in FighterRig.RAG_MASSES:
		var at: Vector3 = rig.part_node(p).global_position
		if _seen.has(p):
			var v: float = at.distance_to(_seen[p]) / delta
			if v > _fast:
				_fast = v
				_fast_at = "%s, %s" % [p, "%.2f of the way up, hand-over %.2f" % [rig._getup_g, rig._rag_blend] if rig.is_ragdolled() else "in his stance"]
		_seen[p] = at


## The lowest point of a trunk part, and how far it is past the fence (m).
func _depths() -> Vector2:
	var low: float = 9.0
	var out: float = -9.0
	var wall: float = Cfg.RING_RADIUS_MM * 0.001 * cos(PI / 8.0)
	for p: String in ["head", "chest", "pelvis"]:
		var c: Array = rig._body_capsules(rig._rag_bodies[p])[0]
		low = minf(low, minf((c[0] as Vector3).y, (c[1] as Vector3).y) - float(c[2]))
		for k: int in 8:
			var ang: float = TAU * (float(k) + 0.5) / 8.0
			out = maxf(out, (rig._rag_bodies[p] as Node3D).global_position.dot(Vector3(sin(ang), 0, cos(ang))) - wall)
	return Vector2(low, out)


func _falls(where: String) -> void:
	var y: int = -3300 if where == "cage" else -420
	var weight: int = {"light": 0, "heavy": 2}.get(where, 1)
	for move: String in MOVES:
		if not await _knock_down(move, y, weight):
			_check(false, "%s, %s: no knockdown" % [where, move])
			continue
		var neck: float = 0.0
		var worst: float = 0.0
		var worst_at: String = ""
		var shakes: int = 0
		var spin: Vector3 = Vector3.ZERO
		var low: float = 9.0
		var out: float = -9.0
		var t: int = 0
		while rig.is_ragdolled() and t < 330:
			for pair: Array in FighterRig.JOINTED_PAIRS:
				var g: float = rig.joint_gap(pair[0], pair[1]) * 100.0
				if pair[1] == "head":
					neck = maxf(neck, g)
				if g > worst:
					worst = g
					worst_at = "%s-%s at %.2f s" % [pair[0], pair[1], float(t) / 60.0]
			var w: Vector3 = (rig._rag_bodies["head"] as RigidBody3D).angular_velocity
			if t < 60 and w.dot(spin) < 0.0 and w.length() > 4.0:
				shakes += 1
			spin = w
			var d: Vector2 = _depths()
			low = minf(low, d.x)
			out = maxf(out, d.y)
			await physics_frame
			t += 1
		_check(neck <= NECK_CM and worst <= JOINT_CM and shakes <= SHAKES and low * -100.0 <= SINK_CM and out <= 0.0 and t < 330,
			"%s, %s: neck opens %.1f cm at most, worst joint %.1f cm (%s), head shakes %d, %.1f cm into the canvas, up after %.1f s" % [
			where, move, neck, worst, worst_at, shakes, maxf(0.0, low * -100.0), float(t) / 60.0])


## Lays the ragdoll on the canvas: head away from (or toward) his man, on the side asked for.
func _lay(how: String) -> void:
	rig._stumble_dur = 0.0
	var turn: Basis = {"back": Basis(Vector3.RIGHT, PI * 0.5), "front": Basis(Vector3.RIGHT, -PI * 0.5),
		"left side": Basis(Vector3.BACK, PI * 0.5), "right side": Basis(Vector3.BACK, -PI * 0.5)}[how]
	var at: Transform3D = (rig._rag_bodies["pelvis"] as Node3D).global_transform
	var goal: Transform3D = Transform3D(rig.global_transform.basis.orthonormalized() * turn, Vector3(at.origin.x, 0.25, at.origin.z))
	for p: String in rig._rag_bodies:
		var b: RigidBody3D = rig._rag_bodies[p]
		b.global_transform = goal * (at.affine_inverse() * b.global_transform)
		b.linear_velocity = Vector3.ZERO
		b.angular_velocity = Vector3.ZERO


func _getups(cage: bool) -> void:
	for how: String in ["back", "front", "left side", "right side"]:
		var tag: String = "%s%s" % [how, ", by the fence" if cage else ""]
		if not await _knock_down("cross", -2700 if cage else -420, 1):
			_check(false, "%s: no knockdown" % tag)
			continue
		await _steps(35)
		_lay(how)
		while not rig._getup_active and rig.is_ragdolled():
			await physics_frame
		var hand: String = rig._gu["hand"]
		_fast = 0.0
		_watch = true
		var worst: float = 0.0
		var worst_at: String = ""
		var on: int = 0
		var on_from: Vector3 = Vector3.INF
		var slide: float = 0.0
		var chest0: float = (rig._rag_bodies["chest"] as Node3D).global_position.y
		var chest_off: float = 0.0
		var bent: float = 180.0
		var straight: float = 0.0
		var foot_front: float = -9.0
		var out: float = -9.0
		var t: int = 0
		var after: int = 0
		while after < 12 and t < 260:
			var rag: bool = rig.is_ragdolled()

			if rag:
				for pair: Array in FighterRig.JOINTED_PAIRS:
					var g: float = rig.joint_gap(pair[0], pair[1]) * 100.0
					if g > worst:
						worst = g
						worst_at = "%s-%s at %.2f" % [pair[0], pair[1], rig._getup_g]
				out = maxf(out, _depths().y)
				var glove: Vector3 = rig.part_node(hand + "_glove").global_position
				if glove.y < 0.12 and rig._getup_g < 0.9 and rig._rag_blend < 0.0:
					on += 1
					var flat: Vector3 = Vector3(glove.x, 0, glove.z)
					if rig._getup_g > 0.58 and rig._getup_g < 0.75: # the last push, off the one hand
						if on_from == Vector3.INF:
							on_from = flat
						slide = maxf(slide, flat.distance_to(on_from) * 100.0)
						chest_off = maxf(chest_off, (rig._rag_bodies["chest"] as Node3D).global_position.y - chest0)
					var el: float = rad_to_deg((rig._rag_bodies[hand + "_upper"] as Node3D).global_transform.basis.y.angle_to((rig._rag_bodies[hand + "_fore"] as Node3D).global_transform.basis.y))
					bent = minf(bent, 180.0 - el)
					straight = maxf(straight, 180.0 - el)
				elif glove.y >= 0.12 and rig._getup_g < 0.66:
					on_from = Vector3.INF # picked up to be put down somewhere else
					slide = 0.0
				if rig._getup_g > 0.7 and rig._getup_g < 0.8:
					var face: Vector3 = -(rig._gu["spot"] as Transform3D).basis.z.normalized() if not rig._gu.is_empty() else Vector3.FORWARD
					foot_front = maxf(foot_front, (rig._foot_point("lead") - (rig._rag_bodies["pelvis"] as Node3D).global_position).dot(face))
			else:
				after += 1
			await physics_frame
			t += 1
		_watch = false
		_check(_fast <= FASTEST and worst <= JOINT_CM and out <= 0.0 and t < 260,
			"up off his %s: nothing jumps (fastest %.1f m/s: %s), joints within %.1f cm (%s)" % [tag, _fast, _fast_at, worst, worst_at])
		_check(on >= HAND_TICKS and slide <= HAND_SLIDE_CM and chest_off >= 0.2 and foot_front >= 0.12,
			"up off his %s: %s hand on the canvas for %.2f s (slides %.0f cm), chest pushed up %.0f cm over it, elbow %.0f-%.0f deg, lead foot %.0f cm in front of the hips" % [
			tag, hand, float(on) / 60.0, slide, chest_off * 100.0, bent, straight, foot_front * 100.0])


func _init() -> void:
	scene = (load("res://world/DebugArena.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	await _steps(4)
	scene.ai_mode = 0
	scene.reduced_motion = OS.get_environment("RAG_REDUCED") == "1"
	var eye: Node = (load("res://test/FrameEye.gd") as GDScript).new()
	eye.set("seen", _look)
	eye.process_priority = 1000
	root.add_child(eye)
	var part: String = OS.get_environment("RAG_PART")
	for where: String in ["mid", "cage", "light", "heavy"]:
		if part == "" or part == where:
			await _falls(where)
	if part == "" or part == "up":
		await _getups(false)
	if part == "" or part == "up_cage":
		await _getups(true)
	print("%d / %d ragdoll joint checks passed" % [checks - fails, checks])
	quit(1 if fails > 0 else 0)
