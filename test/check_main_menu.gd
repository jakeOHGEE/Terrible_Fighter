extends SceneTree
## Main menu and pause menu (world/MainMenu.gd): a CPU-vs-CPU demo runs behind the main menu with your fighter close up, the
## menu can be worked with ui actions (keyboard / pad), its choices reach the arena, Fight starts
## the fight, pause shows the pause menu, and nothing is saved to disk from a test.
## Run: godot --headless --fixed-fps 60 --path . -s res://test/check_main_menu.gd

var _fails: int = 0
var _count: int = 0
var scene: Node


func _check(ok: bool, what: String) -> void:
	_count += 1
	print("  %s  %s" % ["PASS" if ok else "FAIL", what])
	if not ok:
		_fails += 1


func _act(action: String) -> void:
	for down: bool in [true, false]:
		var e: InputEventAction = InputEventAction.new()
		e.action = action
		e.pressed = down
		Input.parse_input_event(e)
		for i in 2:
			await physics_frame


## A real controller button (not the ui action): what a PlayStation / Xbox pad actually sends.
func _pad(button: int) -> void:
	for down: bool in [true, false]:
		var e: InputEventJoypadButton = InputEventJoypadButton.new()
		e.device = 0
		e.button_index = button as JoyButton
		e.pressed = down
		Input.parse_input_event(e)
		for i in 2:
			await physics_frame


func _focus_text() -> String:
	var f: Control = root.gui_get_focus_owner()
	if f == null:
		return ""
	return (f as Button).text if f is Button else String(f.get("name_label").text)


func _init() -> void:
	scene = (load("res://world/DebugArena.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	for i in 6:
		await physics_frame
	var menu: CanvasLayer = scene._menu
	_check(not scene.menu_open and not menu.visible, "no menu without a window: tests go straight into a fight")
	_check(scene.sim.state.frame > 0, "the fight runs")
	_check(not menu.persist, "nothing is saved to disk from a test")

	scene.open_menu()
	await physics_frame
	var f0: int = scene.sim.state.frame
	for i in 10:
		await physics_frame
	_check(scene.menu_open and menu.visible and menu.page == "home", "open_menu shows the home page")
	_check(scene.sim.state.frame > f0, "a CPU-vs-CPU demo fight runs behind the menu")
	_check(scene._show_root.visible and scene._camera.attributes != null, "your fighter is shown close up (showcase on)")
	_check(not scene.p1_cpu and scene.ai_level == 0 and scene._demo_ai.size() == 2
		and scene._demo_ai[0] != scene._ai1 and scene._demo_ai[1] != scene._ai, "the demo uses its own CPUs, your settings untouched")
	_check(scene._menu.hint_text().contains("Enter"), "keyboard select / back hint")
	_check(not scene._hud_layer.visible, "the fight HUD is put away")
	_check(_focus_text() == "PLAY", "Play has focus first")

	# Home: Play, Settings, Quit. Down then up comes back to Play.
	await _act("ui_down")
	_check(_focus_text() == "SETTINGS", "down moves to Settings")
	await _act("ui_up")
	await _act("ui_accept")
	_check(menu.page == "play" and _focus_text() == "FIGHT", "accept on Play opens fight setup, Fight focused")

	# Up from Fight: opponent weight, your weight, difficulty, mode.
	await _act("ui_up")
	await _act("ui_right")
	_check(scene.weight_classes[1] == 2 and scene.sim.fighter(1).weight_class == 2, "opponent weight -> Heavy reaches the sim")
	await _act("ui_up")
	await _act("ui_left")
	_check(scene.weight_classes[0] == 0 and scene._rigs[0].weight_class == 0 and scene._show_rig.weight_class == 0,
		"your weight -> Light reaches the rig and the showcase fighter")
	await _act("ui_up")
	await _act("ui_right")
	await _act("ui_right")
	_check(scene.ai_level == 2, "difficulty moved two steps to Contender")
	await _act("ui_left")
	await _act("ui_left")
	await _act("ui_left")
	_check(scene.ai_level == 0, "difficulty stops at the first level")
	await _act("ui_right")
	await _act("ui_up")
	await _act("ui_right")
	_check(scene.p1_cpu, "mode -> CPU vs CPU")
	await _act("ui_left")
	_check(not scene.p1_cpu, "mode -> You vs CPU")

	# Back, then Settings.
	await _act("ui_cancel")
	_check(menu.page == "home", "cancel goes back to home")
	await _act("ui_down")
	await _act("ui_accept")
	_check(menu.page == "settings", "Settings opens")
	await _act("ui_right")
	_check(scene.cam_mode == 1, "camera -> behind")
	await _act("ui_left")
	await _act("ui_down")
	await _act("ui_right")
	_check(not scene._hud.as_figure, "body, legs and guard -> bars")
	await _act("ui_left")
	_check(scene._hud.as_figure, "...and back to the body figure")
	await _act("ui_down")
	await _act("ui_right")
	_check(scene.reduced_motion, "reduced motion on")
	await _act("ui_left")
	await _act("ui_cancel")
	_check(menu.page == "home", "cancel leaves settings")

	# Fight.
	await _act("ui_up")
	await _act("ui_accept")
	var demo_sim: Object = scene.sim
	await _act("ui_accept")
	_check(scene.sim != demo_sim and scene.sim.state.frame <= 6 and scene.sim.state.winner == -1,
		"your fight is a fresh fight, not the demo")
	_check(not scene._show_root.visible and scene._camera.attributes == null and scene._demo_ai.is_empty(),
		"the showcase and demo are put away when your fight starts")
	for i in 20:
		await physics_frame
	_check(not scene.menu_open and not menu.visible, "Fight closes the menu")
	_check(scene._hud_layer.visible, "the fight HUD is back")
	_check(scene.sim.state.frame > 5, "the fight runs again")
	_check(scene.sim.fighter(0).weight_class == 0 and scene.sim.fighter(1).weight_class == 2
		and scene._ai.level == 1, "the new fight uses the chosen weights and level")
	_check(root.gui_get_focus_owner() == null, "no menu control keeps focus during the fight")

	# Pause menu.
	scene.set_paused(true)
	await physics_frame
	_check(menu.visible and menu.page == "pause" and _focus_text() == "RESUME", "pausing shows the pause menu")
	var f1: int = scene.sim.state.frame
	for i in 6:
		await physics_frame
	_check(scene.sim.state.frame == f1, "the fight is frozen while paused")
	await _act("ui_accept")
	_check(not scene.paused and not menu.visible, "Resume unpauses")
	scene.set_paused(true)
	await physics_frame
	await _act("ui_cancel")
	_check(not scene.paused, "cancel in the pause menu resumes")
	scene.set_paused(true)
	await physics_frame
	await _act("ui_up") # wraps or stays; go down to Main menu explicitly
	scene._menu._first["pause"].grab_focus()
	for i in 5: # Restart fight, Fight options, Controls, Settings, Main menu
		await _act("ui_down")
	_check(_focus_text() == "MAIN MENU", "pause menu ends with Main menu")
	await _act("ui_accept")
	_check(scene.menu_open and not scene.paused and menu.page == "home", "Main menu leaves the fight")
	_check(scene._show_root.visible and scene._demo_ai.size() == 2, "back on the main menu the showcase returns")
	# A finished demo fight starts again by itself.
	scene.sim.state.winner = 0
	for i in scene.DEMO_RESTART_FRAMES + 3:
		await physics_frame
	_check(scene.sim.state.winner == -1, "a finished demo fight restarts")

	# Controller face buttons (not only the ui actions): A / Cross selects, B / Circle goes back.
	scene._menu._first["home"].grab_focus()
	await _pad(JOY_BUTTON_A)
	_check(menu.page == "play", "pad A / Cross selects (Play opens fight setup)")
	if menu.page != "play":
		await _act("ui_accept") # so the back check stands on its own
	await _pad(JOY_BUTTON_B)
	_check(menu.page == "home", "pad B / Circle goes back")

	print("%d / %d main menu checks passed" % [_count - _fails, _count])
	quit(1 if _fails > 0 else 0)
