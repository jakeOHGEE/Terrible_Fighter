## Reaction signals on the fighter rig (FighterRig: knocked_down, swept, ko_started, recovered,
## reaction_changed) fire once per change, in the arena, from the sim's reaction state.
## Run: godot --headless --fixed-fps 60 --path . -s res://test/check_reaction_signals.gd
extends SceneTree

const Reaction := preload("res://sim/Reaction.gd")

var scene: Node
var fails: int = 0
var checks: int = 0
var got: Array = []


func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		fails += 1
	print("  %s  %s" % ["PASS" if ok else "FAIL", what])


func _count(name: String) -> int:
	var n: int = 0
	for g: Array in got:
		if String(g[0]) == name:
			n += 1
	return n


func _frames(k: int) -> void:
	for i in k:
		await process_frame


func _init() -> void:
	scene = (load("res://world/DebugArena.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	await _frames(3)
	scene.ai_mode = 0
	scene.p1_override = 0
	scene.p2_override = 0
	scene._restart()
	await _frames(5)
	var rig: Node3D = scene._rigs[1]
	rig.knocked_down.connect(func(i: int, kneeling: bool) -> void: got.append(["knocked_down", i, kneeling]))
	rig.swept.connect(func(i: int) -> void: got.append(["swept", i]))
	rig.ko_started.connect(func(i: int) -> void: got.append(["ko_started", i]))
	rig.recovered.connect(func(i: int) -> void: got.append(["recovered", i]))
	rig.reaction_changed.connect(func(i: int, a: int, b: int) -> void: got.append(["changed", i, a, b]))
	var f = scene.sim.fighter(1)

	# Takes a knee, then gets up.
	f.kd_timer = 40
	f.kd_kind = 1
	await _frames(3)
	_check(_count("knocked_down") == 1, "taking a knee sends knocked_down once (%d)" % _count("knocked_down"))
	var kd: Array = []
	for g: Array in got:
		if String(g[0]) == "knocked_down":
			kd = g
	_check(not kd.is_empty() and int(kd[1]) == 1 and bool(kd[2]), "knocked_down says P2 and kneeling")
	await _frames(70)
	_check(_count("recovered") == 1, "getting up sends recovered once (%d)" % _count("recovered"))

	# Swept, then up.
	got.clear()
	await _frames(120) # let the grace run out
	got.clear()
	f.slip_timer = 30
	await _frames(3)
	_check(_count("swept") == 1 and _count("knocked_down") == 0, "a sweep sends swept, not knocked_down")
	await _frames(60)
	_check(_count("recovered") == 1, "getting up from a sweep sends recovered")

	# Knocked out.
	got.clear()
	f.is_ko = 1
	await _frames(3)
	_check(_count("ko_started") == 1, "a knockout sends ko_started once (%d)" % _count("ko_started"))
	var last_changed: Array = []
	for g: Array in got:
		if String(g[0]) == "changed":
			last_changed = g
	_check(not last_changed.is_empty() and int(last_changed[3]) == Reaction.State.KO_DOWN,
		"reaction_changed reports the new state")

	# Restart: no stray signals from the reset.
	got.clear()
	scene._restart()
	await _frames(5)
	_check(_count("recovered") == 0 and _count("ko_started") == 0, "restarting sends no reaction signals")

	print("%d / %d reaction signal checks passed" % [checks - fails, checks])
	quit(1 if fails > 0 else 0)
