## Debug overlay (O): off by default, hides with the HUD, shows each fighter's state, sweep meter,
## stamina, KO rolls and CPU mode, and never changes the fight.
## Run: godot --headless --fixed-fps 60 --path . -s res://test/check_debug_overlay.gd
extends SceneTree

const Cfg := preload("res://sim/FightConfig.gd")
const FightState := preload("res://sim/FightState.gd")

var scene: Node
var fails: int = 0
var checks: int = 0


func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		fails += 1
	print("  %s  %s" % ["PASS" if ok else "FAIL", what])


func _frames(k: int) -> void:
	for i in k:
		await process_frame


func _text() -> String:
	return (scene._debug.get("_label") as Label).text


func _has(words: Array) -> bool:
	for w: String in words:
		if not _text().contains(w):
			print("    missing '%s' in:\n%s" % [w, _text()])
			return false
	return true


func _init() -> void:
	scene = (load("res://world/DebugArena.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	await _frames(3)
	_check(not scene._debug.visible, "off until asked for")
	scene.debug_on = true
	await _frames(2)
	_check(scene._debug.visible, "shows when turned on")
	_check(_has(["State", "Stamina", "Sweep meter", "KO risk", "CPU", "player", "normal"]), "every row, player and CPU told apart")
	scene.set_ui_hidden(true)
	await _frames(2)
	_check(not scene._debug.visible, "'hide all' hides it")
	scene.set_ui_hidden(false)

	scene.ai_mode = 0
	var s: Variant = scene.sim
	s.fighter(1).sweep_build = Cfg.SWEEP_THRESHOLD
	s.fighter(1).hp_head = Cfg.MAX_HP_HEAD / 10
	await _frames(1)
	_check(_has(["READY", "flash KD 25%"]), "a full sweep meter and low head health stand out")
	var before: int = s.state.checksum()
	scene._debug.refresh(s, [null, scene._ai])
	_check(s.state.checksum() == before, "drawing it doesn't touch the fight")

	var ev: Array[Dictionary] = [{"type": "swept", "fighter": 1, "outcome": 0, "outcome_name": "knee"}]
	s._kneel(1, ev, true)
	for e: Dictionary in ev:
		scene._on_event(e)
	await _frames(2)
	_check(_has(["KNEELING", "P2 swept: knee", "1 sweeps"]), "a sweep shows the state and what it rolled")
	s.fighter(1).kneel_timer = 0
	s.fighter(1).ko_stumble = 90
	ev.clear()
	s._finish(1, FightState.RESULT_KO, ev)
	for e: Dictionary in ev:
		scene._on_event(e)
	await _frames(1)
	_check(_has(["KO_STUMBLING", "YES, 1.5 s on his feet"]), "a delayed KO shows its roll")
	scene._restart()
	await _frames(2)
	_check(not _text().contains("KO_STUMBLING") and _text().contains("0 sweeps"), "a restart clears it")
	print("%d / %d debug overlay checks passed" % [checks - fails, checks])
	quit(1 if fails > 0 else 0)
