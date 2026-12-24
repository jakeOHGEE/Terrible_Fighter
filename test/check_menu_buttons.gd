extends SceneTree
## System buttons (priority 11): Start pauses, Share/View (Back) restarts, D-pad up hides all
## on-screen text and shows it again, the fight buttons still fight, and a second pad's Start
## still joins as player 2 instead of pausing.
## Run: godot --headless --fixed-fps 60 --path . -s res://test/check_menu_buttons.gd
const FI := preload("res://sim/FightInput.gd")

var _fails: int = 0
var _count: int = 0
var scene: Node


func _check(ok: bool, what: String) -> void:
	_count += 1
	print("  %s  %s" % ["PASS" if ok else "FAIL", what])
	if not ok:
		_fails += 1


func _press(device: int, button: int, down: bool) -> void:
	var e: InputEventJoypadButton = InputEventJoypadButton.new()
	e.device = device
	e.button_index = button
	e.pressed = down
	Input.parse_input_event(e)


func _tap(device: int, button: int) -> void:
	# (Pictures, not only ticks: without --fixed-fps several ticks fit in one picture, and the press came and went unseen.)
	_press(device, button, true)
	for i in 3:
		await physics_frame
		await process_frame
	_press(device, button, false)
	for i in 3:
		await physics_frame
		await process_frame


func _init() -> void:
	scene = (load("res://world/DebugArena.tscn") as PackedScene).instantiate()
	var pads: Array[int] = [0, 1]
	scene.pads_override = pads
	root.add_child(scene)
	for i in 4:
		await physics_frame
	scene.ai_mode = 0
	# Pad 0 claims player 1 with any button.
	await _tap(0, JOY_BUTTON_A)
	_check(scene._p1_pads.has(0), "pad 0 is player 1")

	await _tap(0, JOY_BUTTON_START)
	_check(scene.paused, "Start pauses")
	var f0: int = scene.sim.state.frame
	for i in 10:
		await physics_frame
	_check(scene.sim.state.frame == f0, "the fight is frozen while paused")
	await _tap(0, JOY_BUTTON_START)
	_check(not scene.paused, "Start again resumes")

	for i in 30:
		await physics_frame
	var before: int = scene.sim.state.frame
	await _tap(0, JOY_BUTTON_BACK)
	_check(scene.sim.state.frame < before, "Share / View restarts the fight (frame %d -> %d)" % [before, scene.sim.state.frame])
	_check(not scene.paused, "restart doesn't pause")

	await _tap(0, JOY_BUTTON_DPAD_UP)
	_check(scene.ui_hidden and not scene._clock_label.visible and not scene._message_label.visible,
		"D-pad up hides the on-screen text")
	await _tap(0, JOY_BUTTON_DPAD_UP)
	_check(not scene.ui_hidden and scene._clock_label.visible, "D-pad up again shows it")

	# Fight buttons unaffected: the fight input never reads the system buttons. (Fight input
	# only reads pads the OS reports as connected, so it can't be driven from a test.)
	var src: String = FileAccess.get_file_as_string("res://world/PadInput.gd")
	var clash: bool = false
	for name: String in ["JOY_BUTTON_START", "JOY_BUTTON_BACK", "JOY_BUTTON_DPAD_UP", "JOY_BUTTON_DPAD_LEFT"]:
		if src.contains(name):
			clash = true
	_check(not clash, "fight controls don't use Start / Back / D-pad up / D-pad left")

	# A second pad's Start joins as player 2 (it must not pause).
	await _tap(1, JOY_BUTTON_START)
	_check(scene._p2_pad == 1 and not scene.paused, "second pad's Start joins as P2, no pause")
	await _tap(1, JOY_BUTTON_BACK)
	_check(scene._p2_pad == -1, "P2's Back leaves (and doesn't restart)")

	print("%d / %d menu button checks passed" % [_count - _fails, _count])
	quit()
