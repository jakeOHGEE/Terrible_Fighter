extends SceneTree
## Every screen (world/UiKit, MainMenu, FightHud, FightSummary, ControlsView) at several window shapes: all of it is inside
## the window, nothing you can pick is under something else, every button is reached with up / down alone,
## every option steps through all its choices, the fight HUD's parts keep clear of each other, and the results
## buttons only work once the player has let go.
## Run: godot --headless --fixed-fps 60 --path . -s res://test/check_ui.gd

const BodyFigure := preload("res://world/BodyFigure.gd")
const UiKit := preload("res://world/UiKit.gd")
const Cfg := preload("res://sim/FightConfig.gd")

# In the UI's own units: 16:9 (the smallest there is), 4:3 and 21:9.
const SHAPES: Array[Vector2i] = [Vector2i(1152, 648), Vector2i(1152, 864), Vector2i(1536, 648)]

var _fails: int = 0
var _count: int = 0
var scene: Node
var menu: CanvasLayer


func _check(ok: bool, what: String) -> void:
	_count += 1
	print("  %s  %s" % ["PASS" if ok else "FAIL", what])
	if not ok:
		_fails += 1


func _frames(n: int) -> void:
	for i in n:
		await physics_frame


func _press(action: String, down: bool) -> void:
	var e: InputEventAction = InputEventAction.new()
	e.action = action
	e.pressed = down
	Input.parse_input_event(e)
	await _frames(2)


func _act(action: String) -> void:
	await _press(action, true)
	await _press(action, false)


## Every visible label, button, row and plate under `n`.
func _shown(n: Node, out: Array[Control] = []) -> Array[Control]:
	for c: Node in n.get_children():
		if c is Control and not (c as Control).visible:
			continue
		if c is PanelContainer or c is Button or c is UiKit.OptionRow or (c is Label and (c as Label).text != ""):
			out.append(c)
		_shown(c, out)
	return out


func _outside(n: Node, area: Rect2) -> String:
	var bad: String = ""
	for c: Control in _shown(n):
		if not area.grow(1.0).encloses(c.get_global_rect()):
			bad += " %s%s" % [c.get("text") if c.get("text") != null else c.get_class(), c.get_global_rect()]
	return bad


func _picks(n: Node) -> Array[Control]:
	return _shown(n).filter(func(c: Control) -> bool: return c.focus_mode == Control.FOCUS_ALL)


func _init() -> void:
	scene = (load("res://world/DebugArena.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	await _frames(4)
	menu = scene._menu
	for shape: Vector2i in SHAPES:
		root.size = shape
		root.content_scale_size = shape
		await _frames(2)
		var screen: Rect2 = root.get_visible_rect()
		_check(Vector2i(screen.size) == shape, "the screen is %s" % shape)
		await _menu_fits(shape, screen)
		for figure: bool in [true, false]:
			await _hud_fits(shape, screen, figure)
	root.size = SHAPES[0]
	root.content_scale_size = SHAPES[0]
	_figure_reads()
	await _navigation()
	await _options()
	await _results()
	print("%d / %d UI checks passed" % [_count - _fails, _count])
	quit(1 if _fails > 0 else 0)


func _menu_fits(shape: Vector2i, screen: Rect2) -> void:
	scene.open_menu()
	var room: Rect2 = Rect2(screen.position, screen.size - Vector2(0, menu.FOOT)) # above the strip at the bottom
	for p: String in menu._pages:
		menu._show(p)
		for k: int in (3 if p == "controls" else 1):
			if p == "controls":
				menu._controls.fill(k)
			await _frames(12)
			var bad: String = _outside(menu._pages[p], room)
			_check(bad == "", "%s: %s%s is all on screen%s" % [shape, p, " %d" % (k + 1) if p == "controls" else "", bad])
		# The help text of each choice stays clear of everything you can pick (the longest one counts).
		var hit: String = ""
		for c: Control in _picks(menu._pages[p]):
			c.grab_focus()
			await process_frame
			var used: Rect2 = menu._desc.get_global_rect()
			var lines: float = menu._desc.get_line_count() * menu._desc.get_line_height()
			if menu._desc.text == "":
				continue
			used.position.y = used.end.y - lines
			used.size.y = lines
			for o: Control in _picks(menu._pages[p]):
				if o.get_global_rect().intersects(used):
					hit = String(menu._desc.text)
		_check(hit == "", "%s: %s: the help text covers nothing %s" % [shape, p, hit])


## The body figure: each part shows its own number, sound to red, and flashes when it is hit.
func _figure_reads() -> void:
	var fig: BodyFigure = BodyFigure.new()
	root.add_child(fig)
	for p: int in BodyFigure.PARTS:
		var v: Array[float] = [1.0, 1.0, 1.0, 1.0]
		var full: Array[float] = [1.0, 1.0, 1.0, 1.0]
		fig.put(v, full, false, 1.0)
		fig.put(v, full, false, 1.0)
		var sound: Array = range(BodyFigure.PARTS).map(func(q: int) -> Color: return fig.tint(q))
		v[p] = 0.1
		fig.put(v, full, false, 0.016)
		var ok: bool = fig._flash[p] > 0.0 and fig.tint(p).is_equal_approx(UiKit.BAD)
		for q: int in BodyFigure.PARTS:
			if q != p:
				ok = ok and fig._flash[q] == 0.0 and fig.tint(q) == sound[q]
		_check(ok, "body figure: part %d alone turns red and flashes" % p)
	fig.free()


func _hud_fits(shape: Vector2i, screen: Rect2, figure: bool) -> void:
	scene.start_fight()
	await _frames(3)
	var hud: Control = scene._hud
	hud.set_figure(figure)
	var small: Array = ["Body", "Legs", "Guard"]
	_check(hud.sides.all(func(s: Dictionary) -> bool: return s["figure"].visible == figure and small.all(func(k: String) -> bool: return s[k].visible != figure)),
		"%s: %s" % [shape, "body figure, no small bars" if figure else "small bars, no body figure"])
	var f: Object = scene.sim.fighter(1)
	scene.sim.fighter(0).cut_sev[1] = 500
	scene.sim.fighter(0).cut_peak[1] = 500
	f.cut_sev[1] = 500
	f.cut_peak[1] = 500
	hud.callout("COUNTER  x1.65\nHEAD OFF THE LINE", UiKit.GOLD, 60)
	await _frames(2)
	_check(hud.size == screen.size, "%s: the HUD fills the screen %s" % [shape, hud.size])
	var bad: String = _outside(hud, screen)
	_check(bad == "", "%s: the fight HUD is all on screen%s" % [shape, bad])
	var boxes: Array[Rect2] = [hud.sides[0]["box"].get_global_rect(), hud.clock_label.get_parent().get_global_rect(),
		hud.sides[1]["box"].get_global_rect(), hud._callout.get_global_rect(),
		hud.sides[0]["cuts"].get_global_rect(), hud.sides[1]["cuts"].get_global_rect()]
	if figure:
		boxes.append_array([hud.sides[0]["figure"].get_global_rect(), hud.sides[1]["figure"].get_global_rect()])
	_check(_apart(boxes), "%s: corners, clock, callout and cuts keep clear of each other" % shape)
	for i: int in 2: # within a corner's panel: captions beside their bars, the same in the mirrored one
		var parts: Array[Rect2] = []
		for k: String in ["Head", "Stamina"] if figure else ["Head", "Stamina", "Body", "Legs", "Guard"]:
			parts.append(hud.sides[i][k].get_global_rect())
			var cap: Rect2 = hud.sides[i][k + "Cap"].get_global_rect()
			parts.append(cap.grow_individual(0, -3, 0, -3)) # (line spacing, not letters)
		var inside: bool = parts.all(func(r: Rect2) -> bool: return boxes[i * 2].grow(0.5).encloses(r))
		_check(_apart(parts) and inside, "%s: corner %d: captions and bars don't touch" % [shape, i + 1])
	hud.announce("FLASH KNOCKDOWN", "BLUE CORNER  -  1 OF 3 THIS ROUND", UiKit.BAD, 60)
	hud.show_round(scene.sim.state, scene.sim.state.round, [[10, 9], [10, 9], [9, 10]])
	scene.sim.state.break_frames_left = 300
	await _frames(3)
	bad = _outside(hud, screen)
	_check(bad == "", "%s: announcement and round card are all on screen%s" % [shape, bad])
	boxes[3] = hud._card.get_global_rect()
	boxes[4] = hud.sides[0]["cuts"].get_global_rect()
	boxes[5] = hud.sides[1]["cuts"].get_global_rect()
	boxes.append(hud._banner.get_global_rect())
	_check(hud._card.visible and _apart(boxes), "%s: round card, corners and announcement keep clear of each other" % shape)


func _apart(boxes: Array[Rect2]) -> bool:
	var ok: bool = true
	for a: int in boxes.size():
		for b: int in range(a + 1, boxes.size()):
			if boxes[a].grow(-0.5).intersects(boxes[b].grow(-0.5)):
				print("    touching: ", boxes[a], " ", boxes[b])
				ok = false
	return ok


## Up and down alone reach everything on every page (the two rows on the controls page are side by side: left / right
## changes them, so they need up / down as well).
func _navigation() -> void:
	scene.open_menu()
	for p: String in menu._pages:
		menu._show(p)
		await _frames(2)
		var all: Array[Control] = _picks(menu._pages[p])
		var seen: Dictionary = {}
		for way: String in ["ui_up", "ui_down", "ui_up"]:
			for i: int in all.size() + 1:
				seen[root.gui_get_focus_owner()] = true
				await _act(way)
		var missed: Array = all.filter(func(c: Control) -> bool: return not seen.has(c))
		_check(missed.is_empty(), "%s: all %d choices are reached with up / down %s" % [p, all.size(), missed])


func _options() -> void:
	for p: String in menu._pages:
		menu._show(p)
		await _frames(2)
		for c: Control in _picks(menu._pages[p]):
			if not c is UiKit.OptionRow:
				continue
			var row: UiKit.OptionRow = c
			var was: int = row.value
			row.grab_focus()
			for i: int in row.names.size():
				await _act("ui_left")
			var got: Array[String] = [row.value_label.text]
			for i: int in row.names.size() - 1:
				await _act("ui_right")
				got.append(row.value_label.text)
			var want: Array = row.names.map(func(s: Variant) -> String: return String(s).to_upper())
			_check(Array(got) == want, "%s: %s steps through all of its choices" % [p, row.name_label.text])
			for i: int in row.names.size() - 1 - was:
				await _act("ui_left")
			_check(row.value == was, "%s: %s goes back to what it was" % [p, row.name_label.text])


func _results() -> void:
	for what: String in ["rematch", "setup", "menu"]:
		scene.start_fight()
		await _frames(3)
		var fight: Object = scene.sim
		scene.sim.state.winner = 0
		scene.sim.state.result = 1
		scene._show_summary()
		await _press("ui_accept", true) # mashing at the end of the fight
		await _frames(170)
		var s: Control = scene._summary
		_check(s.modulate.a > 0.99 and not s.armed and scene.sim == fight, "%s: with a button held down the results wait" % what)
		await _press("ui_accept", false)
		await _frames(40)
		_check(s.armed and root.gui_get_focus_owner() == s._items[0], "%s: let go, the buttons come on, Rematch first" % what)
		_check(_outside(s, root.get_visible_rect()) == "", "%s: the results are all on screen" % what)
		for i: int in ["rematch", "setup", "menu"].find(what):
			await _act("ui_right")
		await _act("ui_accept")
		await _frames(3)
		match what:
			"rematch":
				_check(scene.sim != fight and scene.sim.state.winner == -1 and not scene.menu_open and scene._summary == null, "Rematch starts a new fight")
			"setup":
				_check(scene.menu_open and menu.page == "play", "Fight setup opens the setup page")
			"menu":
				_check(scene.menu_open and menu.page == "home", "Main menu goes to the main menu")
