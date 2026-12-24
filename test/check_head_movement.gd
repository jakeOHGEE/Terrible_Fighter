## Head movement as you see it and as you control it (the rules themselves: SimScenarios.gd, "head movement").
##   stick    the right stick becomes a head position in any direction; flicks and only flicks are quick
##            slips; the arrow keys do the same, simpler.
##   poses    the whole circle, half way and all the way out: the head really goes that way, every
##            direction has its own pose, the feet stay planted and he stays over them, nothing bends too far.
##   back     leaning back is a lean: weight on the back leg, trunk tipped, chin and hands down.
##   screen   (screen0 side camera, screen1 behind) the head goes the way the stick, a flick or an arrow points
##            ON SCREEN: both fighters, both ways round, near the fence, and through a camera switch.
##   smooth   from every direction to the others, quick slips, on the move: no frame-to-frame snaps.
##   punches  punches from held slips and out of quick ones land where the sim says, from out there.
##   fights   the CPU against itself: strikes and heads agree in a real exchange.
## HEAD_PARTS=stick,poses picks parts; all of them otherwise.
## Run: godot --headless --fixed-fps 60 --path . -s res://test/check_head_movement.gd
extends SceneTree

const FI := preload("res://sim/FightInput.gd")
const Cfg := preload("res://sim/FightConfig.gd")
const MoveDB := preload("res://sim/MoveDB.gd")
const FightSim := preload("res://sim/FightSim.gd")
const DummyAI := preload("res://sim/DummyAI.gd")
const PadInput := preload("res://world/PadInput.gd")
const Reach := preload("res://test/check_reach.gd")
const TOUCH_CM: float = 3.0
const HEAD_STEP_CM: float = 13.0   # the head's fastest frame at 60 fps: a quick slip (a real one peaks near 3-4 m/s)
const HEAD_STICK_CM: float = 9.5   # ...and following the stick
const BRUSH_CM: float = 3.0        # a slip pressed at the very last moment: the glove may graze him
const FOOT_SLIDE_CM: float = 2.0

var scene: Node
var fails: int = 0
var checks: int = 0


func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		fails += 1
	print("  %s  %s" % ["PASS" if ok else "FAIL", what])


static func _dir(deg: float, depth: int = 100) -> int:
	return FI.head_bits(roundi(cos(deg_to_rad(deg)) * depth), roundi(sin(deg_to_rad(deg)) * depth))


func _setup(dist: int) -> void:
	scene._restart()
	scene.ai_mode = 0
	scene.p1_cpu = false
	scene.p1_override = 0
	scene.p2_override = 0
	scene.sim.fighter(0).pos_y = dist / 2
	scene.sim.fighter(1).pos_y = -dist / 2
	scene._snap_fighters()
	for k in 14:
		await physics_frame


func _tick(p1: int, p2: int = 0) -> void:
	scene.p1_override = p1
	scene.p2_override = p2
	await physics_frame
	await process_frame


func _part(rig: Node3D, part: String) -> Vector3:
	return rig.to_local((rig._parts[part] as Node3D).global_position)


## What matters of a pose, in the fighter's own space (x right, -z toward the opponent).
func _look(rig: Node3D) -> Dictionary:
	var pivot: Node3D = rig._pivot
	var up: Vector3 = (rig.global_transform.basis.inverse() * pivot.global_transform.basis.y).normalized()
	return {"head": _part(rig, "head"), "lead": _part(rig, "lead_glove"), "rear": _part(rig, "rear_glove"),
		"hips": rig.to_local(pivot.global_position), "up": up, "feet": [rig.ik_debug["lead_leg"][2], rig.ik_debug["rear_leg"][2]]}


func _stick() -> void:
	print("Stick and keys:")
	var bad: int = 0
	var seen: Dictionary = {}
	for deg: int in 360:
		var mem: Dictionary = {}
		var bits: int = 0
		for k: int in 20: # pushed out over a third of a second: just a position
			var v: Vector2 = Vector2.from_angle(deg_to_rad(deg)) * float(k + 1) / 20.0
			bits = PadInput.head_from_stick(mem, v)
			if bits & ~FI.HEAD_MASK:
				bad += 1
		seen[bits] = true
		var at: Vector2 = Vector2(FI.head_x(bits), FI.head_y(bits))
		if absf(rad_to_deg(angle_difference(at.angle(), deg_to_rad(deg)))) > 0.8 or absf(at.length() - 100.0) > 1.0:
			bad += 1
	_check(bad == 0 and seen.size() >= 355, "all 360 degrees come through as asked (%d different positions), no slips set off" % seen.size())
	var last: float = -1.0
	var steps: int = 0
	for k: int in 101:
		var b: int = PadInput.head_from_stick({}, Vector2(float(k) / 100.0, 0.0))
		if float(FI.head_x(b)) > last:
			steps += 1
		elif float(FI.head_x(b)) < last:
			steps = -999
		last = float(FI.head_x(b))
	_check(steps > 70 and FI.head_x(PadInput.head_from_stick({}, Vector2(0.1, 0.0))) == 0, "small pushes count: %d steps from the middle to the rim" % steps)
	for c: Array in [[Vector2.LEFT, FI.SLIP_LEFT, "left"], [Vector2.RIGHT, FI.SLIP_RIGHT, "right"], [Vector2(0, 1), FI.DUCK, "up"], [Vector2(0, -1), FI.SLIP_BACK, "down"]]:
		var got: Array = _flicks([Vector2.ZERO, Vector2.ZERO, (c[0] as Vector2) * 0.4, c[0], c[0], (c[0] as Vector2) * 0.5, Vector2.ZERO])
		_check(got == [c[1]], "flick %-5s = one quick slip" % c[2])
	var circle: Array[Vector2] = []
	for k: int in 120:
		circle.append(Vector2.from_angle(TAU * float(k) / 60.0 + 0.3) * minf(1.0, float(k) / 12.0))
	_check(_flicks(circle).is_empty(), "rolling the stick round the rim never sets off a slip")
	_check(_flicks([Vector2.ZERO, Vector2.LEFT, Vector2.LEFT, Vector2.LEFT, Vector2.LEFT, Vector2.LEFT, Vector2.LEFT, Vector2(-0.2, 0), Vector2.RIGHT, Vector2.RIGHT]) == [FI.SLIP_LEFT, FI.SLIP_RIGHT],
		"left and straight over to the right = two slips")
	for c: Array in [[KEY_LEFT, FI.SLIP_LEFT], [KEY_RIGHT, FI.SLIP_RIGHT], [KEY_UP, FI.DUCK], [KEY_DOWN, FI.SLIP_BACK]]:
		_key(c[0], true)
		Input.flush_buffered_events()
		var b: int = PadInput.read_keyboard()
		_key(c[0], false)
		Input.flush_buffered_events()
		_check(b == int(c[1]), "%s key" % OS.get_keycode_string(c[0]))


## The slips a run of stick positions sets off.
func _flicks(path: Array) -> Array:
	var mem: Dictionary = {}
	var out: Array = []
	var was: int = 0
	for v: Vector2 in path:
		var b: int = PadInput.head_from_stick(mem, v) & ~FI.HEAD_MASK
		if b & ~was:
			out.append(b & ~was)
		was = b
	return out


static func _key(code: Key, down: bool) -> void:
	var e: InputEventKey = InputEventKey.new()
	e.physical_keycode = code
	e.keycode = code
	e.pressed = down
	Input.parse_input_event(e)


func _poses() -> void:
	print("Poses round the circle:")
	await _setup(2600)
	var rig: Node3D = scene._rigs[0]
	rig.get("_idle").still = true # measured against one stance, not one that rocks
	for k: int in 20:
		await _tick(0)
	var home: Dictionary = _look(rig)
	for depth: int in [50, 100]:
		var wrong: Array[String] = []
		var heads: Array[Vector3] = []
		var slide: float = 0.0
		var tip: float = 0.0
		var over: float = 0.0
		var hips: float = 9.0
		for deg: int in range(0, 360, 15):
			for k: int in 14:
				scene.sim.fighter(0).stamina = Cfg.MAX_STAMINA
				await _tick(_dir(deg, depth))
			var l: Dictionary = _look(rig)
			var d: Vector3 = (l["head"] as Vector3) - (home["head"] as Vector3)
			heads.append(d)
			var c: float = cos(deg_to_rad(deg))
			var s: float = sin(deg_to_rad(deg))
			# Sideways the way it was pushed; forward it goes forward and down, back it goes back.
			if absf(c) > 0.3 and (signf(d.x) != signf(c) or absf(d.x) < 0.12 * absf(c) * depth / 100.0):
				wrong.append("%d: x %.2f" % [deg, d.x])
			if s > 0.3 and (d.z > -0.03 * s or d.y > -0.12 * s * depth / 100.0):
				wrong.append("%d: z %.2f y %.2f" % [deg, d.z, d.y])
			if s < -0.3 and d.z < 0.1 * -s * depth / 100.0:
				wrong.append("%d: z %.2f" % [deg, d.z])
			for i: int in 2:
				var ft: Vector3 = (l["feet"][i] as Vector3) - (home["feet"][i] as Vector3)
				slide = maxf(slide, Vector2(ft.x, ft.z).length() * 100.0)
			tip = maxf(tip, rad_to_deg((l["up"] as Vector3).angle_to(Vector3.UP)))
			hips = minf(hips, (l["hips"] as Vector3).y)
			# Balance: the middle of him (between hips and head) stays over the space between his feet.
			var mid: Vector3 = (l["hips"] as Vector3).lerp(l["head"], 0.4)
			var a2: Vector2 = Vector2((l["feet"][0] as Vector3).x, (l["feet"][0] as Vector3).z)
			var b2: Vector2 = Vector2((l["feet"][1] as Vector3).x, (l["feet"][1] as Vector3).z)
			var m2: Vector2 = Vector2(mid.x, mid.z)
			over = maxf(over, m2.distance_to(Geometry2D.get_closest_point_to_segment(m2, a2, b2)))
		var closest: float = 9.0
		var widest: float = 0.0
		for i: int in heads.size():
			var gap: float = heads[i].distance_to(heads[(i + 1) % heads.size()])
			closest = minf(closest, gap)
			widest = maxf(widest, gap)
		_check(wrong.is_empty(), "%3d%%: the head goes where the stick is, all the way round %s" % [depth, ", ".join(wrong.slice(0, 4))])
		_check(closest > 0.01 * depth / 100.0 and widest < 0.16, "%3d%%: every 15 degrees is its own pose, blended (%.1f to %.1f cm apart)" % [depth, closest * 100.0, widest * 100.0])
		_check(slide < FOOT_SLIDE_CM, "%3d%%: feet stay planted (%.1f cm)" % [depth, slide])
		_check(tip < 34.0 and hips > 0.5, "%3d%%: trunk tips at most %.0f deg, hips no lower than %.2f m" % [depth, tip, hips])
		_check(over < 0.2, "%3d%%: he stays over his feet (%.0f cm off the line between them)" % [depth, over * 100.0])
	for k: int in 30:
		await _tick(0)
	var back: Dictionary = _look(rig)
	_check((back["head"] as Vector3).distance_to(home["head"]) < 0.05, "let go: back in the stance")
	rig.get("_idle").still = false


func _back() -> void:
	print("Leaning back:")
	await _setup(2600)
	var rig: Node3D = scene._rigs[0]
	rig.get("_idle").still = true # measured against one stance, not one that rocks
	for k: int in 20:
		await _tick(0)
	var home: Dictionary = _look(rig)
	for k: int in 16:
		await _tick(_dir(270))
	var l: Dictionary = _look(rig)
	var head: Vector3 = (l["head"] as Vector3) - (home["head"] as Vector3)
	var hips: Vector3 = (l["hips"] as Vector3) - (home["hips"] as Vector3)
	_check(head.z > 0.2 and head.z < 0.45, "head %.0f cm further from him" % (head.z * 100.0))
	_check(hips.z > 0.05 and head.z > hips.z * 1.8, "weight onto the back leg (hips %.0f cm back), the trunk leans the rest" % (hips.z * 100.0))
	var knee_now: float = _knee(rig, "rear")
	_check(hips.y < -0.03 and knee_now < 172.0, "back knee bent (%.0f deg)" % knee_now)
	var dy: float = maxf((l["lead"] as Vector3).y - (home["lead"] as Vector3).y, (l["rear"] as Vector3).y - (home["rear"] as Vector3).y)
	_check(dy < -0.03, "hands lower (%.0f cm)" % (dy * 100.0))
	rig.get("_idle").still = false


func _knee(rig: Node3D, side: String) -> float:
	var leg: Array = rig.ik_debug[side + "_leg"]
	return rad_to_deg(((leg[0] as Vector3) - (leg[1] as Vector3)).angle_to((leg[2] as Vector3) - (leg[1] as Vector3)))


## Where a direction on the canvas points on screen (x right, y up = away from the lens).
func _seen(world: Vector3) -> Vector2:
	var b: Basis = (scene.get("_camera") as Camera3D).global_transform.basis
	return Vector2(world.dot(Vector3(b.x.x, 0, b.x.z).normalized()), world.dot(Vector3(-b.z.x, 0, -b.z.z).normalized()))


## The head as the rules have it, on screen: per mille.
func _seen_head(who: int) -> Vector2:
	var f: Object = scene.sim.fighter(who)
	var u: Vector3 = scene._curr_pos[1 - who] - scene._curr_pos[who]
	u = Vector3(u.x, 0, u.z).normalized()
	return _seen(u.cross(Vector3.UP) * f.head_x + u * f.head_y)


func _stand(cam: int, a: Vector2i, b: Vector2i) -> void:
	scene._restart()
	scene.ai_mode = 0
	scene.p1_cpu = false
	scene.cam_mode = cam
	scene.stick_override = [null, Vector2.ZERO]
	scene.head_override = [Vector2.ZERO, Vector2.ZERO]
	scene.p1_override = -1
	scene.p2_override = -1
	for i: int in 2:
		scene.sim.fighter(i).pos_x = [a, b][i].x
		scene.sim.fighter(i).pos_y = [a, b][i].y
	scene._snap_fighters()
	scene._snap_camera()
	for k: int in 14:
		await physics_frame


func _screen(cam: int) -> void:
	print("On screen, %s:" % scene.CAM_NAMES[cam])
	var e: int = Cfg.RING_RADIUS_MM - 900
	for pl: Array in [["P1 left", Vector2i(-700, 0), Vector2i(700, 0)], ["P1 right", Vector2i(700, 0), Vector2i(-700, 0)],
			["P1 far", Vector2i(-500, -500), Vector2i(500, 500)], ["at the fence", Vector2i(e, -700), Vector2i(e, 700)]]:
		for who: int in 2:
			await _stand(cam, pl[1], pl[2])
			var rig: Node3D = scene._rigs[who]
			var home: Vector3 = (rig._parts["head"] as Node3D).global_position
			var rule: float = 0.0
			var shown: float = 0.0
			var slips: int = 0
			for deg: int in range(0, 360, 45):
				var way: Vector2 = Vector2.from_angle(deg_to_rad(deg))
				for k: int in 24: # eased out, so it is a push and not a flick
					scene.head_override[who] = way * minf(1.0, float(k + 1) / 12.0)
					await physics_frame
					if scene.sim.fighter(who).evade_type != 0:
						slips += 1
				await process_frame
				rule = maxf(rule, rad_to_deg(absf(way.angle_to(_seen_head(who)))))
				shown = maxf(shown, rad_to_deg(absf(way.angle_to(_seen((rig._parts["head"] as Node3D).global_position - home)))))
				scene.head_override[who] = Vector2.ZERO
				for k: int in 16:
					await physics_frame
			_check(rule < 6.0 and shown < 35.0 and slips == 0, "%-12s P%d: 8 directions, rules off by %.1f deg, the body by %.0f at most" % [pl[0], who + 1, rule, shown])
			var off: float = 0.0
			var done: int = 0
			for key: Array in [[KEY_RIGHT, Vector2.RIGHT], [KEY_LEFT, Vector2.LEFT], [KEY_UP, Vector2(0, 1)], [KEY_DOWN, Vector2(0, -1)]]:
				for how: int in (2 if who == 0 else 1): # 0 = a flick, 1 = the arrow key (P1 only)
					if how == 1:
						scene.head_override[who] = null
						_key(key[0], true)
					else:
						scene.head_override[who] = key[1]
					var quick: int = 0
					for k: int in 9:
						await physics_frame
						quick = maxi(quick, scene.sim.fighter(who).evade_type)
					if quick != 0:
						done += 1
					off = maxf(off, rad_to_deg(absf((key[1] as Vector2).angle_to(_seen_head(who)))))
					if how == 1:
						_key(key[0], false)
					scene.head_override[who] = Vector2.ZERO
					for k: int in 40:
						await physics_frame
			_check(done == (8 if who == 0 else 4) and off <= 46.0, "%-12s P%d: flicks%s are quick slips that way (nearest of four, off by %.0f deg at most)" % [
				pl[0], who + 1, " and arrows" if who == 0 else "", off])
	# Walking round him with the head held out: it stays on that side of the picture as the camera swings.
	await _stand(cam, Vector2i(-700, 0), Vector2i(700, 0))
	var drift: float = 0.0
	for k: int in 150:
		scene.stick_override = [Vector2(0, 1), Vector2.ZERO]
		scene.head_override[0] = Vector2.RIGHT * minf(1.0, float(k + 1) / 12.0)
		await physics_frame
		if k > 24:
			drift = maxf(drift, rad_to_deg(absf(Vector2.RIGHT.angle_to(_seen_head(0)))))
	_check(drift < 8.0, "circling with the head held right: it stays right on screen (%.1f deg at most)" % drift)
	# Held through a camera switch: the head stays put until the stick is let go.
	await _stand(cam, Vector2i(-700, 0), Vector2i(700, 0))
	for k: int in 24:
		scene.head_override[0] = Vector2.RIGHT * minf(1.0, float(k + 1) / 12.0)
		await physics_frame
	var f: Object = scene.sim.fighter(0)
	var was: Vector2 = Vector2(f.head_x, f.head_y)
	scene.set_camera_mode(1 - cam)
	for k: int in 12:
		await physics_frame
	_check(was.distance_to(Vector2(f.head_x, f.head_y)) < 20.0, "a held stick keeps the head there through a camera switch")
	scene.head_override[0] = Vector2.ZERO
	for k: int in 20:
		await physics_frame
	for k: int in 24:
		scene.head_override[0] = Vector2.RIGHT * minf(1.0, float(k + 1) / 12.0)
		await physics_frame
	_check(rad_to_deg(absf(Vector2.RIGHT.angle_to(_seen_head(0)))) < 6.0, "...and follows the new camera after that")
	scene.cam_mode = scene.CAM_SIDE
	scene.head_override = [null, null]
	scene.stick_override = [null, null]


func _smooth() -> void:
	print("Smooth:")
	for c: Array in [["standing", 0], ["walking in and out", FI.MOVE_FWD], ["circling", FI.MOVE_RIGHT]]:
		await _setup(2600)
		var rig: Node3D = scene._rigs[0]
		var f: Object = scene.sim.fighter(0)
		var was: Vector3 = _part(rig, "head")
		var hands: Array = [_part(rig, "lead_glove"), _part(rig, "rear_glove")]
		var worst: float = 0.0
		var quick: float = 0.0
		var hand: float = 0.0
		var drawn_was: int = Engine.get_process_frames()
		for n: int in 40:
			var deg: float = float((n * 7919) % 360) # any direction to any other
			var walk: int = int(c[1])
			if walk == FI.MOVE_FWD and n % 2 == 1:
				walk = FI.MOVE_BACK
			var b: int = _dir(deg, 100 if n % 3 else 45) | walk
			var flick: bool = n % 5 == 4
			for k: int in 9:
				f.stamina = Cfg.MAX_STAMINA
				await _tick(b | ([FI.SLIP_LEFT, FI.SLIP_RIGHT, FI.DUCK, FI.SLIP_BACK][(n / 5) % 4] if flick and k == 1 else 0))
				var now: Vector3 = _part(rig, "head")
				# Per 1/60 s: at 144 fps one step of the rules is 2 or 3 pictures long, never exactly 1/60 s.
				var drawn: int = Engine.get_process_frames()
				var per: float = 100.0 / (60.0 * float(maxi(1, drawn - drawn_was)) * root.get_process_delta_time())
				drawn_was = drawn
				if f.evade_age < 14:
					quick = maxf(quick, now.distance_to(was) * per)
				else:
					worst = maxf(worst, now.distance_to(was) * per)
				was = now
				for i: int in 2:
					var h: Vector3 = _part(rig, ["lead_glove", "rear_glove"][i])
					hand = maxf(hand, h.distance_to(hands[i]) * per)
					hands[i] = h
		_check(worst < HEAD_STICK_CM and quick < HEAD_STEP_CM and hand < 16.0,
			"%-18s head at most %.1f cm a frame with the stick, %.1f in a quick slip, gloves %.1f" % [c[0], worst, quick, hand])


func _punches() -> void:
	print("Punches from slips:")
	var hk: int = FI.MOD_HOOK
	var up: int = FI.MOD_CLOSE
	var bd: int = FI.MOD_BODY
	for deg: int in [180, 0, 135, 45, 90, 225, 315]:
		var worst: float = -99.0
		var bad: Array[String] = []
		var kept: int = 9999
		for p: Array in [["jab", FI.LEAD], ["cross", FI.REAR], ["left hook", FI.LEAD | hk], ["right hook", FI.REAR | hk],
				["left upper", FI.LEAD | up], ["right upper", FI.REAR | up], ["body jab", FI.LEAD | bd], ["body cross", FI.REAR | bd]]:
			var id: int = FI.strike_from(int(p[1]), int(p[1]))
			var m: Dictionary = MoveDB.get_move(id)
			var r: Dictionary = await _punch_from({}, _dir(deg), int(p[1]), int(m["range_mm"]) + int(m["lunge_mm"]) - 200, 12)
			kept = mini(kept, int(r["out"]))
			if not bool(r["hit"]):
				bad.append("%s missed" % p[0])
			else:
				worst = maxf(worst, float(r["gap"]))
				if float(r["gap"]) > TOUCH_CM:
					bad.append("%s %.1f cm short" % [p[0], r["gap"]])
		_check(bad.is_empty() and kept > 850, "head at %3d deg: all 8 punches land from there (worst %.1f cm, head still %d%% out) %s" % [
			deg, worst, kept / 10, ", ".join(bad)])
	for q: Array in [["left", FI.SLIP_LEFT, FI.LEAD | hk], ["right", FI.SLIP_RIGHT, FI.REAR], ["dip", FI.DUCK, FI.REAR | up], ["back", FI.SLIP_BACK, FI.REAR]]:
		var r: Dictionary = await _punch_from({2: int(q[1])}, 0, int(q[2]), 780, 6)
		_check(bool(r["hit"]) and float(r["gap"]) <= TOUCH_CM and int(r["wait"]) <= 1,
			"quick slip %-5s straight into %s: lands (%.1f cm), out %d frame(s) after the press" % [q[0], MoveDB.get_move(FI.strike_from(int(q[2]), int(q[2])))["name"], r["gap"], r["wait"]])


func _punch_from(taps: Dictionary, hold: int, punch: int, dist: int, at: int) -> Dictionary:
	await _setup(dist)
	var a: Node3D = scene._rigs[0]
	var f: Object = scene.sim.fighter(0)
	var o: Object = scene.sim.fighter(1)
	var r: Dictionary = {"hit": false, "gap": 99.0, "out": 0, "wait": 99}
	for k: int in range(1, 60):
		await _tick(hold | int(taps.get(k, 0)) | (punch if k == at else 0))
		if f.move_id != MoveDB.NONE and int(r["wait"]) == 99:
			r["wait"] = k - at
		if o.hitstun > 0:
			var m: Dictionary = MoveDB.get_move(f.move_id)
			r["hit"] = true
			r["out"] = roundi(Vector2(f.head_x, f.head_y).length())
			r["gap"] = Reach.gap_cm(a, scene._rigs[1], "glove", "lead" if int(m["limb"]) == MoveDB.LIMB_LEAD_HAND else "rear", int(m["zone"]))
			break
	return r


func _fights(half: int) -> void:
	print("CPU against CPU:")
	var hits: int = 0
	var short: int = 0
	var through: int = 0
	var evaded: int = 0
	var snaps: int = 0
	var kinds: Dictionary = {}
	for sd: int in range(half * 10, half * 10 + 10): # (five gave 4-7 slips: one brush decided it)
		seed(sd)
		await _setup(1400)
		# The arena seeds its fights from the clock: these are the same every run.
		scene.sim = FightSim.new(sd + 1)
		scene._ai = DummyAI.new(sd + 101)
		scene._ai1 = DummyAI.new(sd + 201)
		scene.sim.fighter(0).pos_x = 0
		scene.sim.fighter(1).pos_x = 0
		scene.sim.fighter(0).pos_y = 700
		scene.sim.fighter(1).pos_y = -700
		scene._snap_fighters()
		scene._ai.level = 4
		scene._ai1.level = 4 - sd % 2
		scene.p1_override = -1
		scene.p2_override = -1
		scene.p1_cpu = true
		scene.ai_mode = 2
		var was: Array = [Vector3.ZERO, Vector3.ZERO]
		var done: Array[int] = [0, 0]
		var near: Array[float] = [99.0, 99.0]
		for k: int in 1500:
			await physics_frame
			await process_frame
			if scene.sim.state.winner != -1:
				break
			for i: int in 2:
				var a: Object = scene.sim.fighter(i)
				var d: Object = scene.sim.fighter(1 - i)
				var rig: Node3D = scene._rigs[i]
				if a.head_zone != 0:
					kinds[a.head_zone] = true
				var h: Vector3 = rig._slip.get("h", Vector3.ZERO)
				if h.distance_to(was[i]) > 0.36:
					snaps += 1
				was[i] = h
				if a.move_id == MoveDB.NONE or not MoveDB.is_punch(a.move_id) or int(MoveDB.get_move(a.move_id)["zone"]) != MoveDB.ZONE_HEAD \
						or a.move_hit_done == 0:
					done[i] = 0
					near[i] = 99.0
					continue
				# The picture runs a frame or two behind the rules, so the exchange is judged on the third.
				done[i] += 1
				var side: String = "lead" if int(MoveDB.get_move(a.move_id)["limb"]) == MoveDB.LIMB_LEAD_HAND else "rear"
				var gap: float = Reach.gap_cm(rig, scene._rigs[1 - i], "glove", side, MoveDB.ZONE_HEAD)
				near[i] = minf(near[i], gap)
				if done[i] != 3:
					continue
				var what: String = "%s, head at %d,%d, aimed %d,%d" % [MoveDB.get_move(a.move_id)["name"], d.head_x, d.head_y, a.move_aim_x, a.move_aim_y]
				if a.move_connected == 1 and d.hitstun > 0 and Vector2(d.head_x, d.head_y).length() > 250.0:
					hits += 1
					if near[i] > TOUCH_CM:
						short += 1
						print("        landed but %.1f cm short on screen: %s" % [near[i], what])
				elif a.move_missed != 0:
					evaded += 1
					if gap < -BRUSH_CM:
						through += 1
						print("        slipped but %.1f cm into the head on screen: %s" % [-gap, what])
	scene.p1_cpu = false
	# (3-4% of slips brush him on screen, on any version: one in a handful is chance.)
	_check(evaded >= 4 and through <= maxi(2, evaded / 10), "%d punches slipped, %d of them touched the head on screen" % [evaded, through])
	_check(short * 10 <= maxi(hits, 1), "%d landed on a head out of position, %d of them short on screen" % [hits, short])
	_check(snaps == 0 and kinds.size() >= 3, "heads moved %d ways, no snaps" % kinds.size())


func _init() -> void:
	scene = (load("res://world/DebugArena.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	if scene.updater != null:
		scene.updater.free()
	for i in 4:
		await physics_frame
	if scene.menu_open:
		scene.start_fight()
	var want: String = OS.get_environment("HEAD_PARTS")
	var parts: PackedStringArray = (want if want != "" else "stick,poses,back,screen0,screen1,smooth,punches,fights0,fights1").split(",")
	for p: String in parts:
		match p:
			"stick": _stick()
			"poses": await _poses()
			"back": await _back()
			"screen0": await _screen(0)
			"screen1": await _screen(1)
			"smooth": await _smooth()
			"punches": await _punches()
			"fights0": await _fights(0)
			"fights1": await _fights(1)
			_:
				if p.begins_with("fights"): # more of them, to measure how often it goes wrong
					await _fights(int(p.trim_prefix("fights")))
	print("%d / %d head movement checks passed" % [checks - fails, checks])
	quit(1 if fails > 0 else 0)
