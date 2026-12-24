## Close range: a caught kick is really held, knees meet a lowered face, high teeps, the push-off, the FPS counter.
##   heads  - where the sim thinks a head is (HeadMove.head_place) is where it is drawn
##   knees  - a knee the sim counts on the head is on the face when it lands; one it doesn't isn't
##   holds  - the catching hand is round the shin all the while, the other one is up; the kicker's hands
##            drop, and are up again after 0.3 s if he guards
##   teeps  - both high teeps: the right leg, the sole on the face, on the guard, or clear of a slipped head
##   push   - both palms on the chest at every distance it lands from; he slides, he isn't moved in a jump;
##            against the fence he stays in the cage
##   fights - CPU v CPU: hands stay on held legs and feet don't jump
##   fps    - the counter shows, follows F3 / Settings / hide-all
## Run: godot --headless --fixed-fps 60 --path . -s res://test/check_close_range.gd
##   l3     - L3 (and F) through real pad and key events: one push-off whatever else is held, no guard left up;
## Parts can run side by side: CLOSE_PART=heads | knees | holds | teeps | push | l3 | fights0 | fights1 | fights2 | fps
extends SceneTree

const FI := preload("res://sim/FightInput.gd")
const PadInput := preload("res://world/PadInput.gd")
const MoveDB := preload("res://sim/MoveDB.gd")
const Cfg := preload("res://sim/FightConfig.gd")
const Cage := preload("res://sim/Cage.gd")
const HeadMove := preload("res://sim/HeadMove.gd")
const SimRng := preload("res://sim/SimRng.gd")
const Reach := preload("res://test/check_reach.gd")
const Rig := preload("res://world/FighterRig.gd")
const GloveMesh := preload("res://world/GloveMesh.gd")

var scene: Node
var fails: int = 0
var checks: int = 0


func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		fails += 1
	print("  %s  %s" % ["PASS" if ok else "FAIL", what])


func _setup(dist: int, p2: int = 0) -> void:
	scene._restart()
	scene.paused = false
	scene.ai_mode = 0
	scene.p1_override = 0
	scene.p2_override = p2
	scene.sim.fighter(0).pos_y = dist / 2
	scene.sim.fighter(1).pos_y = -dist / 2
	scene._snap_fighters()
	for k in 24:
		await physics_frame
		await process_frame


func _step(p1: int, p2: int) -> void:
	scene.p1_override = p1
	scene.p2_override = p2
	await physics_frame
	await process_frame


func _apart() -> int:
	var a: Object = scene.sim.fighter(0)
	var b: Object = scene.sim.fighter(1)
	return roundi(Vector2(a.pos_x - b.pos_x, a.pos_y - b.pos_y).length())


func _part(rig: Node3D, n: String) -> Vector3:
	return (rig.get("_parts")[n] as Node3D).global_position


# ------------------------------------------------------------------ heads
func _heads() -> void:
	print("The sim's head is the drawn head:")
	for c: Array in [["standing", 0], ["dip 50", FI.head_bits(0, 50)], ["dip 100", FI.head_bits(0, 100)], ["right 100", FI.head_bits(100, 0)],
			["left 100", FI.head_bits(-100, 0)], ["dip and right", FI.head_bits(70, 70)], ["lean back", FI.head_bits(0, -100)],
			["high guard", FI.BLOCK], ["low guard", FI.BLOCK | FI.MOD_BODY]]:
		await _setup(1100, c[1])
		for k in 20:
			await _step(0, c[1])
		var f: Object = scene.sim.fighter(1)
		var rig: Node3D = scene._rigs[1]
		var at: Array = HeadMove.head_place(f, f.head_x, f.head_y)
		var h: Vector3 = rig.global_transform.affine_inverse() * _part(rig, "head")
		var off: Vector3 = Vector3(float(at[0]) / 1000.0, float(at[1]) / 1000.0, -float(at[2]) / 1000.0) - h
		_check(off.length() < 0.09, "%-14s %.0f cm apart (drawn %.2f m high, %.2f m forward)" % [c[0], off.length() * 100.0, h.y, -h.z])


# ------------------------------------------------------------------ knees
func _knees() -> void:
	print("Knees and a lowered head:")
	var on: int = 0
	for c: Array in [["left knee", FI.LEAD_KNEE_CHORD, "lead"], ["right knee", FI.REAR_KNEE_CHORD, "rear"]]:
		for p: Array in [["standing", 0, 0], ["dip 40", 0, 40], ["dip 70", 0, 70], ["dip 100", 0, 100], ["dip to the left", -70, 70], ["dip to the right", 70, 70],
				["slip left", -100, 0], ["slip right", 100, 0], ["lean back", 0, -100]]:
			for dist: int in [660, 780, 880]:
				var hold: int = FI.head_bits(p[1], p[2]) if p[1] != 0 or p[2] != 0 else 0
				await _setup(dist, hold)
				var rig: Node3D = scene._rigs[0]
				var hp: int = scene.sim.fighter(1).hp_head
				var body: int = scene.sim.fighter(1).hp_body
				var near: float = 99.0
				var said: String = "nothing"
				var at: float = 99.0
				for k in range(1, 45):
					await _step(c[1] if k == 2 else 0, hold)
					var f: Object = scene.sim.fighter(0)
					var gap: float = Reach.gap_cm(rig, scene._rigs[1], "knee", c[2], MoveDB.ZONE_HEAD)
					if f.move_id != MoveDB.NONE and MoveDB.is_active(f.move_id, f.move_frame) and said == "nothing":
						near = minf(near, gap)
					if said == "nothing" and scene.sim.fighter(1).hp_head < hp:
						said = "head"
						at = gap
					elif said == "nothing" and scene.sim.fighter(1).hp_body < body:
						said = "body"
				if said == "head":
					on += 1
					_check(at < 4.0 and p[2] > 0, "%-10s %-16s %4d mm: to the face, %.1f cm from it" % [c[0], p[0], dist, at])
				else:
					_check(near > -4.0, "%-10s %-16s %4d mm: %s, the face is clear (%.1f cm)" % [c[0], p[0], dist, said, near])
	_check(on >= 8, "a deep enough head gets kneed from either leg (%d of the 54)" % on)


# ------------------------------------------------------------------ holds
func _good_seed() -> int:
	var s: int = 1
	while SimRng.next(s) % 1000 >= 300:
		s += 1
	return s


func _shin_gap(catcher: Node3D, kicker: Node3D, hand: String, leg: String) -> float:
	var l: Array = kicker.get("ik_debug")[leg + "_leg"]
	var b: Node3D = kicker.get("_body")
	var g: Node3D = catcher.get("_parts")[hand + "_glove"]
	var k: Vector3 = g.global_transform.basis.y.normalized() * (GloveMesh.HALF_LEN - GloveMesh.RADIUS)
	return (Reach.seg_seg(g.global_position - k, g.global_position + k, b.to_global(l[1]), b.to_global(l[2])) - GloveMesh.RADIUS - 0.05) * 100.0


func _holds() -> void:
	print("A caught kick is held:")
	var lucky: int = _good_seed()
	for c: Array in [["lead body kick", FI.KICK_LEAD | FI.MOD_BODY, 1150, "lead"], ["rear body kick", FI.KICK_REAR | FI.MOD_BODY, 1150, "rear"],
			["lead teep", FI.TEEP_CHORD, 1050, "lead"], ["rear teep", FI.REAR_TEEP_CHORD, 1050, "rear"]]:
		for guard: bool in [false, true]:
			await _setup(c[2])
			var kicker: Node3D = scene._rigs[0]
			var catcher: Node3D = scene._rigs[1]
			var hand: String = "rear" if c[3] == "lead" else "lead"
			var other: String = c[3]
			var worst: float = -99.0
			var deep: float = 99.0
			var free_low: float = 9.0
			var drop: float = 9.0
			var up_at: int = -1
			var blocked_at: int = -1
			var held: int = 0
			var jump: float = 0.0
			var foot_at: int = 0
			var foot_was: Vector3 = Vector3.INF
			for k in range(1, 100):
				var f: Object = scene.sim.fighter(0)
				var d_in: int = 0
				if f.move_id != MoveDB.NONE and f.caught_age == 0:
					var left: int = int(MoveDB.get_move(f.move_id)["windup"]) - f.move_frame
					d_in = FI.BLOCK | FI.MOD_BODY if left <= 3 else 0
				scene.sim.state.rng_state = lucky
				await _step(c[1] if k == 2 else (FI.BLOCK if guard and f.caught_age > 0 else 0), d_in)
				var foot: Vector3 = kicker.get("_body").to_global(kicker.get("ik_debug")[c[3] + "_leg"][2])
				if f.caught_age > 0:
					if foot_was != Vector3.INF:
						# (Per 1/60 s: at other frame rates a look covers a little more than one step of the fight.)
						var span: float = maxf(1.0, (Engine.get_process_frames() - foot_at) * scene.get_process_delta_time() * 60.0)
						jump = maxf(jump, foot.distance_to(foot_was) / span)
					foot_was = foot
					foot_at = Engine.get_process_frames()
				if f.caught_leg <= 0:
					continue
				held += 1
				var hands: float = (_part(kicker, "lead_glove").y + _part(kicker, "rear_glove").y) * 0.5
				if f.caught_age <= 18:
					drop = minf(drop, hands)
				if f.blocking > 0 and blocked_at < 0:
					blocked_at = f.caught_age
				if f.caught_age > 18 and up_at < 0 and _part(kicker, "lead_glove").y > 1.38 and _part(kicker, "rear_glove").y > 1.38:
					up_at = f.caught_age
				if f.caught_age > 9:
					var gap: float = _shin_gap(catcher, kicker, hand, c[3])
					worst = maxf(worst, gap)
					deep = minf(deep, gap)
					free_low = minf(free_low, _part(catcher, other + "_glove").y)
			var name: String = "%s%s" % [c[0], ", kicker guards" if guard else ""]
			if held < 20:
				_check(false, "%s: wasn't caught (%d frames)" % [name, held])
				continue
			_check(worst < 3.0 and deep > -6.0, "%-31s the %s hand stays on the shin (%.1f to %.1f cm)" % [name, hand, deep, worst])
			_check(free_low > 1.2, "%-31s his other hand stays up (%.2f m)" % [name, free_low])
			_check(drop < 1.2, "%-31s the kicker's hands drop to %.2f m" % [name, drop])
			_check(jump < 0.13, "%-31s the leg settles without a jump (%.0f cm a frame at most)" % [name, jump * 100.0])
			if guard:
				# (The catch itself reads 1, so 18 frames without a guard end at 20.)
				_check(blocked_at == Cfg.CATCH_DROP_FRAMES + 2, "%-31s %d frames without a guard (0.3 s = %d)" % [name, blocked_at - 2, Cfg.CATCH_DROP_FRAMES])
				_check(up_at > 0 and up_at <= Cfg.CATCH_DROP_FRAMES + 8, "%-31s gloves are up by frame %d" % [name, up_at])


# ------------------------------------------------------------------ high teeps
func _teeps() -> void:
	print("High teeps:")
	var shape: Array = []
	for c: Array in [["left high teep", FI.MOD_CLOSE | FI.KICK_LEAD, "lead", MoveDB.LEAD_HIGH_TEEP], ["right high teep", FI.MOD_CLOSE | FI.KICK_REAR, "rear", MoveDB.REAR_HIGH_TEEP]]:
		for dist: int in [820, 950, 1080]:
			await _setup(dist)
			var rig: Node3D = scene._rigs[0]
			var stand: String = "rear" if c[2] == "lead" else "lead"
			var hp: int = scene.sim.fighter(1).hp_head
			var gap: float = 99.0
			var thrown: int = -1
			var knee_top: float = 0.0
			var lean: float = 0.0
			var pivot: float = 0.0
			var still: float = 0.0
			var stood: Vector3 = Vector3.INF
			for k in range(1, 70):
				await _step(c[1] if k == 2 else 0, 0)
				var f: Object = scene.sim.fighter(0)
				if f.move_id == MoveDB.NONE:
					continue
				thrown = f.move_id
				var body: Node3D = rig.get("_body")
				var leg: Array = rig.get("ik_debug")[c[2] + "_leg"]
				if gap > 90.0:
					knee_top = maxf(knee_top, (leg[1] as Vector3).y)
				if MoveDB.is_active(f.move_id, f.move_frame):
					lean = maxf(lean, (_part(rig, "head") - _part(rig, "pelvis")).dot(rig.global_transform.basis.z.normalized()))
					pivot = maxf(pivot, absf((rig.get("_foot_mod")[stand] as Vector3).y - (Rig.REAR_TOE_OUT if stand == "rear" else Rig.LEAD_TOE_IN)))
					var foot: Vector3 = body.to_global(rig.get("ik_debug")[stand + "_leg"][2])
					if stood != Vector3.INF:
						still = maxf(still, foot.distance_to(stood))
					stood = foot
				if scene.sim.fighter(1).hp_head < hp and gap > 90.0:
					gap = Reach.gap_cm(rig, scene._rigs[1], "sole", c[2], MoveDB.ZONE_HEAD)
			_check(thrown == c[3] and gap < 3.0 and gap > -4.0, "%-15s %4d mm: the sole is on his face (%.1f cm)" % [c[0], dist, gap])
			_check(knee_top > 1.0 and lean > 0.2 and pivot > 0.3, "%-15s %4d mm: knee up to %.2f m, chest back %.0f cm, standing foot turns %.2f rad" % [c[0], dist, knee_top, lean * 100.0, pivot])
			_check(still < 0.03, "%-15s %4d mm: the standing foot holds (%.1f cm a frame)" % [c[0], dist, still * 100.0])
			shape.append(lean)


# ------------------------------------------------------------------ push-off
## A palm's distance from the trunk (cm), as the rig itself measures it.
func _palm_gap(att: Node3D, dfn: Node3D, side: String) -> float:
	var g: Node3D = att.get("_parts")[side + "_glove"]
	var chest: Node3D = dfn.get("_parts")["chest"]
	var q: Vector3 = Transform3D(chest.global_transform.basis.orthonormalized(), chest.global_position).affine_inverse() * g.global_position
	var r: float = GloveMesh.support(g.global_transform.basis.y.normalized(), (chest.global_transform.basis.orthonormalized() * Vector3(q.x, 0, q.z)).normalized())
	var flat: Vector2 = Vector2(q.x, q.z)
	var edge: float = 1.0 / Vector2(flat.normalized().x / 0.17, flat.normalized().y / 0.125).length()
	return (flat.length() - edge - r) * 100.0


func _push() -> void:
	print("Push-off:")
	for c: Array in [["up close", 640, 0], ["close", 740, 0], ["end of its reach", 860, 0], ["into the high guard", 740, FI.BLOCK], ["into the low guard", 740, FI.BLOCK | FI.MOD_BODY],
			["too far", 1150, 0]]:
		await _setup(c[1], c[2])
		var a: Node3D = scene._rigs[0]
		var b: Node3D = scene._rigs[1]
		var seen: bool = false
		var worst: float = -99.0
		var with_him: int = 0
		var fastest: float = 0.0
		var was: Vector3 = b.global_position
		var high: Vector2 = Vector2(9, 0)
		var before: int = 0
		for k in range(1, 80):
			await _step(FI.PUSH_OFF_CHORD if k == 2 else 0, c[2])
			if k == 1:
				before = _apart()
			fastest = maxf(fastest, b.global_position.distance_to(was))
			was = b.global_position
			var f: Object = scene.sim.fighter(0)
			if f.move_id == MoveDB.PUSH_OFF and f.move_hit_done == 1 and f.move_missed == 0:
				var gap: float = maxf(_palm_gap(a, b, "lead"), _palm_gap(a, b, "rear"))
				if not seen:
					seen = true
					worst = gap
					for g: String in ["lead_glove", "rear_glove"]:
						high = Vector2(minf(high.x, _part(a, g).y), maxf(high.y, _part(a, g).y))
				if gap < 5.0:
					with_him += 1
		var room: int = _apart() - before
		if c[0] == "too far":
			_check(not seen or room < 60, "%-20s nothing to push, nobody moves (%d mm)" % [c[0], room])
			continue
		_check(seen and worst < 4.0, "%-20s both palms on him (%.1f cm), %.2f-%.2f m up" % [c[0], worst, high.x, high.y])
		_check(with_him >= 2, "%-20s the hands go with him (%d frames)" % [c[0], with_him])
		_check(room > (180 if c[2] == 0 else 80) and fastest < 0.09, "%-20s %d mm more room, %.1f cm a frame at most" % [c[0], room, fastest * 100.0])
	# Backed onto the fence: he stops there.
	for gap_mm: int in [60, 250]:
		await _setup(720)
		scene.sim.fighter(1).pos_y = -(Cage.corner_mm(Cfg.FIGHTER_RADIUS_MM) - gap_mm)
		scene.sim.fighter(0).pos_y = scene.sim.fighter(1).pos_y + 720
		scene._snap_fighters()
		var out: float = 0.0
		for k in range(1, 70):
			await _step(FI.PUSH_OFF_CHORD if k == 2 else 0, 0)
			out = maxf(out, Vector2(scene._rigs[1].global_position.x, scene._rigs[1].global_position.z).length())
		_check(out <= float(Cage.corner_mm(Cfg.FIGHTER_RADIUS_MM)) / 1000.0 + 0.002, "%d mm of room behind him: pushed onto the fence, never through (%.2f m from the middle)" % [gap_mm, out])


# ------------------------------------------------------------------ push-off on L3
func _pad(button: int, down: bool) -> void:
	var e: InputEventJoypadButton = InputEventJoypadButton.new()
	e.device = 0
	e.button_index = button
	e.pressed = down
	Input.parse_input_event(e)


func _trigger(axis: int, amount: float) -> void:
	var e: InputEventJoypadMotion = InputEventJoypadMotion.new()
	e.device = 0
	e.axis = axis
	e.axis_value = amount
	Input.parse_input_event(e)


## Holds or lets go of a pad button, a trigger ("LT" / "RT") or a key (its name).
func _hold(what: Variant, down: bool) -> void:
	if not what is String:
		_pad(what, down)
	elif what == "LT" or what == "RT":
		_trigger(JOY_AXIS_TRIGGER_LEFT if what == "LT" else JOY_AXIS_TRIGGER_RIGHT, 1.0 if down else 0.0)
	else:
		var e: InputEventKey = InputEventKey.new()
		e.physical_keycode = OS.find_keycode_from_string(what)
		e.keycode = e.physical_keycode
		e.pressed = down
		Input.parse_input_event(e)


## Real pad and key events through the whole game: holds `held`, then presses `button` (see _hold) for
## `frames`. Returns what he threw in the next second, and how long his guard was up in it.
func _press(held: Array, button: Variant, frames: int) -> Dictionary:
	await _setup(740)
	scene.p1_override = -1
	for h: Variant in held:
		_hold(h, true)
	for k: int in 30: # (whatever the held buttons themselves throw is over by then)
		await physics_frame
	var out: Dictionary = {"thrown": [], "guard": 0}
	var was: int = scene.sim.fighter(0).move_id
	for k: int in 60:
		if k == 0:
			_hold(button, true)
		elif k == frames:
			_hold(button, false)
		await physics_frame
		var f: Object = scene.sim.fighter(0)
		if f.move_id != MoveDB.NONE and f.move_id != was:
			(out["thrown"] as Array).append(f.move_id)
		was = f.move_id
		out["guard"] += 1 if f.blocking != 0 else 0
	for h: Variant in held:
		_hold(h, false)
	_hold(button, false)
	await physics_frame
	scene.p1_override = 0
	return out


func _l3() -> void:
	print("Push-off on L3:")
	var one: Array[int] = [0]
	scene.pads_override = one
	PadInput.test_pads = one
	_pad(JOY_BUTTON_A, true) # pad 0 is player 1's
	for k: int in 3:
		await physics_frame
	_pad(JOY_BUTTON_A, false)
	for k: int in 60:
		await physics_frame
	var l3: int = JOY_BUTTON_LEFT_STICK
	for c: Array in [["a click", [], 3], ["held in for a second", [], 60], ["with the guard (RT) up", ["RT"], 3], ["with LT held", ["LT"], 3],
			["with the low guard (LT + RT) up", ["LT", "RT"], 3], ["with LB held", [JOY_BUTTON_LEFT_SHOULDER], 3], ["with RB held", [JOY_BUTTON_RIGHT_SHOULDER], 3],
			["with X still down from a jab", [JOY_BUTTON_X], 3]]:
		var r: Dictionary = await _press(c[1], l3, c[2])
		_check(r["thrown"] == [MoveDB.PUSH_OFF], "%-32s one push-off, nothing else %s" % [c[0], r["thrown"]])
		if not (c[1] as Array).has("RT"):
			_check(int(r["guard"]) == 0, "%-32s and no guard left up behind it (%d frames)" % [c[0], r["guard"]])
	var old: Dictionary = await _press(["RT", JOY_BUTTON_LEFT_SHOULDER], JOY_BUTTON_X, 3)
	_check(old["thrown"] == [MoveDB.LEAD_HOOK], "RT + LB + X is the left hook now %s" % [old["thrown"]])
	var four: Dictionary = await _press(["RT", JOY_BUTTON_LEFT_SHOULDER, JOY_BUTTON_RIGHT_SHOULDER], JOY_BUTTON_X, 3)
	_check(four["thrown"] == [MoveDB.LEAD_HOOK], "...with RB held as well %s" % [four["thrown"]])
	for c: Array in [["X", [], JOY_BUTTON_X, MoveDB.JAB], ["LB + X", [JOY_BUTTON_LEFT_SHOULDER], JOY_BUTTON_X, MoveDB.LEAD_HOOK], ["Y", [], JOY_BUTTON_Y, MoveDB.CROSS],
			["LT + X", ["LT"], JOY_BUTTON_X, MoveDB.BODY_JAB], ["RT + A", ["RT"], JOY_BUTTON_A, MoveDB.LEAD_KNEE]]:
		var r2: Dictionary = await _press(c[1], c[2], 3)
		_check(r2["thrown"] == [c[3]], "%-7s is what it was %s" % [c[0], r2["thrown"]])
	for c: Array in [["F", [], "F", MoveDB.PUSH_OFF], ["F with the guard up", ["Space"], "F", MoveDB.PUSH_OFF], ["F with E held", ["E"], "F", MoveDB.PUSH_OFF], ["F with J still down", ["J"], "F", MoveDB.PUSH_OFF],
			["Space + Q + J", ["Space", "Q"], "J", MoveDB.PUSH_OFF], ["Q + J", ["Q"], "J", MoveDB.LEAD_HOOK], ["J", [], "J", MoveDB.JAB]]:
		var r3: Dictionary = await _press(c[1], c[2], 60 if c[0] == "F" else 3)
		_check(r3["thrown"] == [c[3]] and (int(r3["guard"]) == 0 or (c[1] as Array).has("Space")), "keyboard, %-20s %s" % [c[0], r3["thrown"]])
	# What the sim is given: the push-off's buttons for exactly one tick.
	var mem: Dictionary = {}
	var ticks: Array = []
	for k: int in 6:
		ticks.append(PadInput.push_click(mem, 0, k >= 1 and k < 5))
	_check(ticks == [0, FI.PUSH_OFF_CHORD, 0, 0, 0, 0], "the sim sees one press, one tick long %s" % [ticks])
	PadInput.test_pads = []

# ------------------------------------------------------------------ fights
func _fights(seeds: Array) -> void:
	print("CPU fights:")
	var held: int = 0
	var off: int = 0
	var worst: float = -99.0
	var pushes: int = 0
	var touching: int = 0
	var was_push: Array = [false, false]
	for sd: int in seeds:
		scene._restart()
		scene.paused = false
		scene.set_cpu_vs_cpu(true)
		scene.ai_mode = 2
		scene.p1_override = -1
		scene.p2_override = -1
		scene.sim.state.rng_state = SimRng.next(sd)
		scene._set_ai_level(2 + sd % 3)
		for k in 3000:
			await physics_frame
			await process_frame
			for i in 2:
				var f: Object = scene.sim.fighter(i)
				var o: Object = scene.sim.fighter(1 - i)
				if scene._rigs[0].is_ragdolled() or scene._rigs[1].is_ragdolled():
					continue
				if f.caught_leg > 0 and f.caught_age > 9 and f.move_id != MoveDB.NONE and o.move_id == MoveDB.NONE and o.hitstun == 0:
					var hand: String = "lead" if MoveDB.catching_hand(f.move_id) == MoveDB.LIMB_LEAD_HAND else "rear"
					var gap: float = _shin_gap(scene._rigs[1 - i], scene._rigs[i], hand, "rear" if hand == "lead" else "lead")
					held += 1
					worst = maxf(worst, gap)
					if gap > 5.0:
						off += 1
				var now: bool = f.move_id == MoveDB.PUSH_OFF and f.move_hit_done == 1 and f.move_missed == 0
				if now and not was_push[i]:
					pushes += 1
					var g: float = maxf(_palm_gap(scene._rigs[i], scene._rigs[1 - i], "lead"), _palm_gap(scene._rigs[i], scene._rigs[1 - i], "rear"))
					if g < 6.0:
						touching += 1
				was_push[i] = now
	_check(held == 0 or float(off) / held < 0.1, "held legs: %d frames, %d with the hand off it (furthest %.1f cm)" % [held, off, worst])
	_check(touching == pushes, "%d of %d push-offs land with both palms" % [touching, pushes])


# ------------------------------------------------------------------ FPS counter
func _fps() -> void:
	print("FPS counter:")
	await _setup(1000)
	var l: Label = scene._fps_label
	for k in 40:
		await process_frame
	_check(l.visible and l.text.ends_with(" FPS") and l.text.get_slice(" ", 0).is_valid_int(), "on from the start: \"%s\"" % l.text)
	var changes: int = 0
	var was: String = l.text
	for k in 120:
		await process_frame
		if l.text != was:
			changes += 1
		was = l.text
	_check(changes <= 9, "written at most four times a second (%d times in 2 s)" % changes)
	var box: Rect2 = l.get_global_rect()
	var view: Vector2 = scene.get_viewport().get_visible_rect().size
	_check(box.position.x > view.x * 0.7 and box.position.y > view.y * 0.9 and box.end.x <= view.x, "bottom right corner %s of %s" % [box, view])
	for other: Node in scene._hud_layer.get_children():
		if other is Label and other != l and (other as Label).text != "" and (other as Label).visible and (other as Label).get_global_rect().intersects(box):
			_check(false, "overlaps \"%s\"" % (other as Label).text)
	scene.set_ui_hidden(true)
	_check(not l.visible, "gone with the rest of the text")
	scene.set_ui_hidden(false)
	_check(l.visible, "back with it")
	for want: bool in [false, true]:
		var e: InputEventKey = InputEventKey.new()
		e.physical_keycode = KEY_F3
		e.pressed = true
		Input.parse_input_event(e)
		for k in 3: await _step(0, 0)
		e = e.duplicate()
		e.pressed = false
		Input.parse_input_event(e)
		for k in 3: await _step(0, 0)
		_check(l.visible == want and scene.show_fps == want, "F3 switches it %s" % ["on" if want else "off"])
	scene.set_fps_shown(false)
	scene.set_ui_hidden(true)
	scene.set_ui_hidden(false)
	_check(not l.visible, "switched off, it stays off when the text comes back")


func _init() -> void:
	scene = (load("res://world/DebugArena.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	for i in 6:
		await process_frame
	if scene.menu_open:
		scene.start_fight()
	var part: String = OS.get_environment("CLOSE_PART")
	for p: Array in [["heads", _heads], ["knees", _knees], ["holds", _holds], ["teeps", _teeps], ["push", _push], ["l3", _l3], ["fights0", _fights.bind([3, 8, 14])], ["fights1", _fights.bind([21, 25, 34])], ["fights2", _fights.bind([40, 47, 53])], ["fps", _fps]]:
		if part == "" or part == p[0]:
			await (p[1] as Callable).call()
	print("%d / %d close range checks passed" % [checks - fails, checks])
	quit(1 if fails > 0 else 0)