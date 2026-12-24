## The few punches a man may still throw at one he has just knocked out (AGENT_NOTES "Punching flow"), in the real scene:
## they land on him where he is by now, move him like a limp man, stop by themselves, and change nothing.
## Run: godot --headless --fixed-fps 60 --path . -s res://test/check_after_ko.gd (120 and 240 work too)
## Parts (independent): env AFTER_PART = straights | hooks | body | standing | rest
## AFTER_TRACE=1 prints every frame. AFTER_SHOTS=<folder> (not headless) saves a picture of every 3rd frame.
extends SceneTree

const Cfg := preload("res://sim/FightConfig.gd")
const FightInput := preload("res://sim/FightInput.gd")
const MoveDB := preload("res://sim/MoveDB.gd")
const FightState := preload("res://sim/FightState.gd")

const J: int = FightInput.LEAD
const C: int = FightInput.REAR
const LH: int = FightInput.LEAD | FightInput.MOD_HOOK
const RH: int = FightInput.REAR | FightInput.MOD_HOOK
const BC: int = FightInput.REAR | FightInput.MOD_BODY
const BJ: int = FightInput.LEAD | FightInput.MOD_BODY

const TOUCH: float = 0.13    # m between glove and man (as round balls) at the nearest: that is on him, or just past him as he falls
                             # (he falls a little differently every run; one that is past him, 7 cm and up, does not move him either)
const DEEP: float = -0.075   # further in than this is through him (a glove and a face give a little)
const AIR: float = 0.35      # m short of him: a punch that ends further off than this should have stayed home
const HIPS: float = 0.38     # m between their hips while the other one is still up: no nearer
const CLEAR: float = 0.6     # ...and when he has stopped
const FLUNG: float = 3.5     # m/s one of them never gives any part of him more than this

var scene: Node
var s: Variant
var fails: int = 0
var checks: int = 0
var per: int = 1
var trace: bool = OS.get_environment("AFTER_TRACE") != ""
var shots: String = OS.get_environment("AFTER_SHOTS")


func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		fails += 1
	print("  %s  %s" % ["PASS" if ok else "FAIL", what])


## Frames of the fight (60 a second), however many pictures each of them gets.
func _frames(k: int) -> void:
	for i in k * per:
		await process_frame


func _init() -> void:
	scene = (load("res://world/DebugArena.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	await _frames(3)
	per = maxi(1, roundi(1.0 / 60.0 / root.get_process_delta_time()))
	scene.ai_mode = 0
	scene.menu_open = false
	if shots != "":
		scene.start_fight()
		scene.ai_mode = 0
		await _frames(10)
	var only: String = OS.get_environment("AFTER_PART")
	for part: String in ["straights", "hooks", "body", "standing", "rest"]:
		if only == "" or only == part:
			print(part)
			await call("_part_" + part)
	print("%d / %d after-knockout checks passed" % [checks - fails, checks])
	quit(1 if fails > 0 else 0)


func _part_straights() -> void:
	await _case("jab, cross: knocked out by the cross, goes on 1-2-1", [J, C], [J, C, J], 880)
	await _case("the same from further out", [J, C], [J, C, J], 960)


func _part_hooks() -> void:
	await _case("cross, hook: knocked out by the hook, goes on cross, hook", [C, LH], [C, LH, C], 860)
	await _case("knocked out by a rear hook, goes on hook, cross", [LH, RH], [LH, C], 840)


func _part_body() -> void:
	await _case("goes down out of his reach, he had hooks coming", [J, C], [RH, LH], 926, 0, 0)
	await _case("goes on to the body", [J, C], [BJ, BC], 880)
	await _case("knocked out by the jab, then a cross", [C, J], [C, LH], 880)


func _part_standing() -> void:
	await _case("out on his feet: 1-2-1", [], [J, C, J], 880, 110)
	await _case("out on his feet: hook, cross, hook, cross", [], [LH, C, LH, C], 840, 110)


## Stands them up, lands `first`, the last of which knocks him out, and presses `then` straight behind it.
func _case(name: String, first: Array, then: Array, dist: int, stumble: int = 0, least: int = 1) -> void:
	scene._restart()
	s = scene.sim
	scene.p1_override = 0
	scene.p2_override = 0
	var a: Variant = s.fighter(0)
	var d: Variant = s.fighter(1)
	a.pos_x = 0; a.pos_y = dist / 2; d.pos_x = 0; d.pos_y = dist / 2 - dist
	scene._snap_fighters()
	await _frames(20)
	if stumble > 0: # (one in eight stays on his feet a while)
		d.ko_stumble = stumble
		var ev: Array[Dictionary] = []
		s._finish(1, FightState.RESULT_KO, ev)
		s._check_finish_simultaneous(ev)
		for e: Dictionary in ev:
			scene._on_event(e)
	var ra: Node3D = scene._rigs[0]
	var rd: Node3D = scene._rigs[1]
	var todo: Array = first + then
	var landed: int = 0
	var was: int = 0
	var over: int = -1
	var hp: Array = []
	var thrown: Array = []
	var last: Dictionary = {}
	var near: float = INF
	var fastest: float = 0.0
	var hips: float = INF
	var air: Array = []
	var clear: float = INF
	var speed: Dictionary = {}
	var last_busy: int = 0
	var seen_at: int = -1
	var t: int = 0
	var shot: int = 0
	while t < 300:
		# Pressed as people do: the next one while this one is on its way.
		var press: int = 0
		if not todo.is_empty() and a.buffered_move == MoveDB.NONE and (a.move_id == MoveDB.NONE or a.move_frame > 4) and scene.p1_override == 0:
			press = todo.pop_front()
		scene.p1_override = press
		await _frames(1)
		t += 1
		if s.state.winner == -1:
			d.stamina = d.max_stamina
			if a.move_connected == 1 and was == 0:
				landed += 1
			was = a.move_connected if a.move_id != MoveDB.NONE else 0
			if landed >= first.size() - 1:
				d.hp_head = 5
				a.counter_window = 60 # (a counter is what turns a knockdown into a knockout)
			if landed >= first.size() and s.state.winner == -1:
				break
			continue
		if over < 0:
			over = t
			if stumble == 0:
				d.ko_stumble = 0
			hp = [a.hp_head, a.hp_body, a.stamina, d.hp_head, d.hp_body, d.hp_legs, s.state.stats.duplicate(), s.state.cards.duplicate(), s.state.result, s.state.frame]
		if a.move_id != MoveDB.NONE:
			last_busy = t - over
		if seen_at < 0 and scene._summary != null and scene._summary.modulate.a > 0.02:
			seen_at = t - over
		# ---- the one on its way
		var now: Dictionary = ra.get("_after")
		if not now.is_empty() and rd.is_ragdolled():
			if last.is_empty() or int(last["n"]) != int(now["n"]):
				last = {"n": now["n"], "near": INF, "at": t - over}
				thrown.append(last)
			var glove: Node3D = ra.part_node(("lead" if int(MoveDB.get_move(int(ra.get("_out_move")))["limb"]) == MoveDB.LIMB_LEAD_HAND else "rear") + "_glove") if int(ra.get("_out_move")) >= 0 and int(ra.get("_out_move")) != MoveDB.NONE else null
			last["on"] = now["on"]
			last["part"] = now["part"]
			last["done"] = now["done"]
			if glove != null:
				near = INF
				for part: String in ["head", "chest"]:
					var g: float = glove.global_position.distance_to(rd.part_node(part).global_position) - (0.105 if part == "head" else 0.13) - 0.075
					if part == now["part"]:
						near = g
					last["deep"] = minf(float(last.get("deep", INF)), g)
				if a.move_hit_done == 1 and (ra.get("_rolling") as Dictionary).is_empty() and not bool(last.get("seen", false)) and a.move_id != MoveDB.NONE:
					last["seen"] = true
					if near > AIR and not bool(ra.get("_held")):
						air.append("%.0f cm short" % (near * 100.0))
				if near < float(last["near"]):
					last["near"] = near
					last["hit_at"] = t - over
		if rd.is_ragdolled():
			var apart: Vector3 = ra.part_node("pelvis").global_position - rd.part_node("pelvis").global_position
			if absf(apart.y) < 0.35: # (while he is still up)
				hips = minf(hips, Vector2(apart.x, apart.z).length())
			if t - over == 100 and rd.part_node("head").global_position.y > 0.62: # (long done, and that one still not down)
				clear = Vector2(apart.x, apart.z).length()
			for part: String in ["head", "chest", "pelvis"]:
				var v: Vector3 = (rd.get("_rag_bodies")[part] as RigidBody3D).linear_velocity
				if speed.has(part) and t - over > 4 and rd.part_node("head").global_position.y > 0.3: # (not the canvas stopping him)
					fastest = maxf(fastest, (v - (speed[part] as Vector3)).length())
				speed[part] = v
		if trace:
			print("%4d buf %d/%d todo %d in %d d %d mv %2d fr %2d hs %d left %2d | aim %-5s on %s near %.3f | head %.2f chest %.2f y | bend %.2f in %.2f | v %.1f" % [t - over, a.buffered_move, a.buffer_frames, todo.size(), scene.p1_override, int(Vector2(a.pos_x - d.pos_x, a.pos_y - d.pos_y).length()), a.move_id, a.move_frame, s.state.hitstop, s.state.after_ko,
				now.get("part", "-"), now.get("on", "-"), near, rd.part_node("head").global_position.y, rd.part_node("chest").global_position.y, ra.get("_after_bend"), (ra.get("_after_in") as Vector3).length(),
				(rd.get("_rag_bodies")["head"] as RigidBody3D).linear_velocity.length() if rd.is_ragdolled() else 0.0])
		if shots != "" and (t - over) % 3 == 0 and t - over < 100:
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png("%s/%s_%03d.png" % [shots, name.validate_filename().replace(" ", "_").left(24), shot])
			shot += 1
	var hits: int = 0
	var text: String = ""
	for one: Dictionary in thrown:
		hits += 1 if bool(one["on"]) else 0
		text += "  [%d: %s %s %.1f cm at %d]" % [int(one["at"]), one["part"], "on" if bool(one["on"]) else "short", float(one["near"]) * 100.0, int(one.get("hit_at", -1))]
	print("  %s:%s  fastest %.1f m/s, last busy %d, summary %d, hips %.0f cm apart, %.0f later" % [name, text, fastest, last_busy, seen_at, hips * 100.0, clear * 100.0])
	_check(s.state.winner == 0 and over >= 0, name + ": knocked out")
	if over < 0:
		return
	_check(thrown.size() >= least and thrown.size() <= Cfg.AFTER_KO_PUNCHES and hits >= least, "goes on for a moment (%d thrown, %d get there)" % [thrown.size(), hits])
	var bad: Array = []
	for one: Dictionary in thrown:
		if bool(one["on"]) and (float(one["near"]) > TOUCH or not bool(one["done"])):
			bad.append("%.1f cm away" % (float(one["near"]) * 100.0))
		if float(one.get("deep", 0.0)) < DEEP:
			bad.append("%.1f cm in him" % (float(one["deep"]) * -100.0))
	_check(bad.is_empty(), "every one that gets there touches him, none goes through him %s" % [bad])
	_check(air.is_empty(), "he doesn't punch the air where that one was %s" % [air])
	_check(hips > HIPS, "he keeps room for him (%.0f cm between their hips)" % (hips * 100.0))
	_check(clear > CLEAR, "and clears out when he is done")
	_check(fastest < FLUNG, "he is not flung about (%.1f m/s at most)" % fastest)
	_check([a.hp_head, a.hp_body, a.stamina, d.hp_head, d.hp_body, d.hp_legs, s.state.stats, s.state.cards, s.state.result, s.state.frame] == hp and s.state.winner == 0, "nothing of it counts: health, stamina, stats, cards, result and clock as they were")
	_check(last_busy < Cfg.AFTER_KO_FRAMES + Cfg.HITSTOP_KNOCKDOWN + 8 + mini(stumble, Cfg.AFTER_KO_STANDING) and a.move_id == MoveDB.NONE and not ra.is_ragdolled(), "he stops by himself (busy until %d) and stands there" % last_busy)
	_check(seen_at > last_busy, "the summary waits for him (%d, he was done at %d)" % [seen_at, last_busy])


func _finish_him(dist: int, who: int = 1) -> void:
	scene._restart()
	s = scene.sim
	scene.p1_override = 0
	scene.p2_override = 0
	s.fighter(0).pos_x = 0; s.fighter(0).pos_y = dist / 2
	s.fighter(1).pos_x = 0; s.fighter(1).pos_y = dist / 2 - dist
	scene._snap_fighters()
	await _frames(10)
	var ev: Array[Dictionary] = []
	s._finish(who, FightState.RESULT_KO, ev)
	if who == 2:
		return
	s._check_finish_simultaneous(ev)
	for e: Dictionary in ev:
		scene._on_event(e)


## When nothing is thrown.
func _part_rest() -> void:
	await _finish_him(1900)
	for k: int in 6:
		scene.p1_override = J if k % 2 == 0 else 0
		await _frames(4)
	_check(s.fighter(0).move_id == MoveDB.NONE and s.state.after_punches == 0, "too far away: nothing is thrown at the air")
	await _finish_him(950)
	for k: int in 12:
		scene.p1_override = FightInput.KICK_REAR if k % 2 == 0 else 0
		scene.p2_override = C if k % 2 == 0 else 0
		await _frames(4)
	_check(s.fighter(0).move_id == MoveDB.NONE and s.fighter(1).move_id == MoveDB.NONE and s.state.after_punches == 0, "no kicks, and the man who is out does nothing at all")
	await _finish_him(950)
	await _frames(Cfg.AFTER_KO_FRAMES + Cfg.HITSTOP_KNOCKDOWN + 5)
	for k: int in 12:
		scene.p1_override = J if k % 2 == 0 else 0
		await _frames(4)
	_check(s.state.after_ko == 0 and s.fighter(0).move_id == MoveDB.NONE and s.state.after_punches == 0, "once the moment has passed his buttons do nothing")
	await _finish_him(950)
	for k: int in 40:
		scene.p1_override = (J if k % 4 == 0 else C) if k % 2 == 0 else 0
		await _frames(2)
	_check(s.state.after_punches > 0 and s.state.after_punches <= Cfg.AFTER_KO_PUNCHES, "hammering the buttons: %d at most (%d)" % [Cfg.AFTER_KO_PUNCHES, s.state.after_punches])
	scene._restart()
	s = scene.sim
	await _frames(5)
	_check(s.state.after_ko == 0 and int(scene._rigs[0].get("_ko_n")) == -1 and (scene._rigs[0].get("_after_in") as Vector3) == Vector3.ZERO, "a new fight starts clean")
