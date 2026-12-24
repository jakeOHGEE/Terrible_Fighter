## Strikes go THROUGH the target instead of being braked onto it, and a miss is one movement, not a pose held in the air.
##   1. Landing: the fist / foot still has a good share of its top speed on the frame the sim counts.
##   2. Out of range: it doesn't stand still while it is out, and nothing shoots out faster than a limb can.
##   3. A new fight starts clean: the first strike goes where this opponent is, not where the last one was hit.
## Measured on the drawn frames, so run it at a high frame rate:
##   godot --headless --fixed-fps 240 --path . -s res://test/check_strike_speed.gd
## Parts can run side by side: SPEED_PART=land | air | again (default: everything).
extends SceneTree

const FI := preload("res://sim/FightInput.gd")
const MoveDB := preload("res://sim/MoveDB.gd")
const Reach := preload("res://test/check_reach.gd")

## Share of its top speed a strike keeps at contact, at least. (Knees and teeps push, they don't whip.)
const WHIP_KICK: float = 0.85
const LONG_PUNCH: float = 0.6
const SHORT_JAB: float = 0.3
const PUSH: float = 0.2
const STILL_MS: float = 90.0     # a miss stands still for this long at most (it was up to 150)
const TOP_SPEED: float = 20.0    # m/s, any limb
const JUMP: float = 0.2          # m the glove moves in one tick at most, first strike of a new fight

var scene: Node
var fails: int = 0
var total: int = 0


func _check(ok: bool, what: String) -> void:
	total += 1
	fails += 0 if ok else 1
	print("  %s  %s" % ["PASS" if ok else "FAIL", what])


func _setup(dist: int) -> void:
	scene._restart()
	scene.ai_mode = 0
	scene.p1_override = 0
	scene.p2_override = 0
	scene.sim.fighter(0).pos_y = dist / 2
	scene.sim.fighter(1).pos_y = -dist / 2
	scene._snap_fighters()
	for k: int in 40:
		await process_frame


## Throws one strike and returns {top, contact (m/s), still (ms after contact time), seen}.
func _throw(buttons: int, dist: int) -> Dictionary:
	await _setup(dist)
	var id: int = FI.strike_from(buttons, buttons)
	var m: Dictionary = MoveDB.get_move(id)
	var a: Node3D = scene._rigs[0]
	var dt: float = scene.get_process_delta_time()
	var t0: int = Engine.get_physics_frames()
	var at: Vector3 = Vector3.INF
	var v: Array[float] = []
	var hit: int = -1
	var out_v: Array[float] = []
	while Engine.get_physics_frames() - t0 < 80:
		scene.p1_override = buttons if Engine.get_physics_frames() - t0 == 2 else 0
		await process_frame
		var f = scene.sim.fighter(0)
		if f.move_id != id:
			if v.is_empty():
				continue
			break
		var limb: int = int(m["limb"])
		var p: Vector3
		if limb >= MoveDB.LIMB_LEAD_LEG:
			p = (a.get("ik_debug")[("lead" if limb == MoveDB.LIMB_LEAD_LEG else "rear") + "_leg"] as Array)[2]
		else:
			p = a.global_transform.affine_inverse() * (a.get("_parts")[("lead" if limb == MoveDB.LIMB_LEAD_HAND else "rear") + "_glove"] as Node3D).global_position
		if at != Vector3.INF:
			v.append(p.distance_to(at) / dt)
			var clock: float = float(f.move_frame) + Engine.get_physics_interpolation_fraction()
			# (He is met where his skin is drawn: it stops there, at the latest as the fight counts it.)
			if hit < 0 and (clock >= float(m["windup"]) + 1.0 or clock >= float(m["windup"]) - 3.0 and (a.get("strike_debug") as Dictionary).get("on_him", false)):
				hit = v.size() - 1
			elif hit >= 0 and scene.sim.state.hitstop == 0:
				out_v.append(v[-1])
		at = p
	if hit < 4:
		return {"seen": false}
	# (Three frames averaged: the ticks of the fight show through the drawn frames otherwise.)
	var even: Array[float] = []
	for i: int in range(1, hit):
		even.append((v[i - 1] + v[i] + v[i + 1 if i + 1 < hit else i]) / 3.0)
	var top: float = even.max()
	var still: int = 0
	for s: float in out_v:
		still += 1 if s < 0.06 * top else 0
	return {"seen": true, "top": top, "contact": even[-1], "still": still * dt * 1000.0}


func _init() -> void:
	scene = (load("res://world/DebugArena.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	for i: int in 8:
		await process_frame
	var part: String = OS.get_environment("SPEED_PART")
	if part == "" or part == "land":
		print("Landing:")
		for s: Array in Reach.STRIKES:
			var id: int = FI.strike_from(int(s[1]), int(s[1]))
			var m: Dictionary = MoveDB.get_move(id)
			var r: Dictionary = await _throw(int(s[1]), int(m["range_mm"]) + int(m["lunge_mm"]) - 120)
			var least: float = PUSH
			if MoveDB.is_leg_kick(id) or MoveDB.is_body_round(id) or id == MoveDB.HEAD_KICK or id == MoveDB.LEAD_HEAD_KICK:
				least = WHIP_KICK
			elif id == MoveDB.BODY_JAB:
				least = SHORT_JAB
			elif MoveDB.is_punch(id):
				least = LONG_PUNCH
			_check(r["seen"] and float(r["contact"]) >= least * float(r["top"]), "%-16s lands at %.1f of its top %.1f m/s (at least %.0f%%)"
				% [s[0], r.get("contact", 0.0), r.get("top", 0.0), least * 100.0])
	if part == "" or part == "air":
		print("Out of range:")
		for s: Array in Reach.STRIKES:
			var r: Dictionary = await _throw(int(s[1]), 2400)
			_check(r["seen"] and float(r["still"]) <= STILL_MS and float(r["top"]) <= TOP_SPEED, "%-16s stands still for %.0f ms, top speed %.1f m/s"
				% [s[0], r.get("still", 0.0), r.get("top", 0.0)])
	if part == "" or part == "again":
		print("A new fight:")
		await _throw(FI.REAR | FI.MOD_CLOSE, 760)
		await _setup(860)
		var a: Node3D = scene._rigs[0]
		var was: Vector3 = Vector3.INF
		var most: float = 0.0
		for k: int in range(1, 40):
			scene.p1_override = (FI.LEAD | FI.MOD_BODY) if k == 2 else 0
			scene.p2_override = FI.BLOCK | FI.MOD_BODY
			await physics_frame
			var p: Vector3 = a.global_transform.affine_inverse() * (a.get("_parts")["lead_glove"] as Node3D).global_position
			if was != Vector3.INF:
				most = maxf(most, p.distance_to(was))
			was = p
		_check(most <= JUMP, "the first strike after a restart is one movement (%.0f cm in a tick at most)" % (most * 100.0))
	print("%d / %d strike speed checks passed" % [total - fails, total])
	quit(1 if fails > 0 else 0)
