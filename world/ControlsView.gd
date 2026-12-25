## The list of controls, three pages of it, with the buttons drawn for the device in use. Shown in the menu
## (Controls) and beside the fight (H). `arena` draws the button icons and knows the device.
extends VBoxContainer

const UiKit := preload("res://world/UiKit.gd")

const PAGE_NAMES: Array[String] = ["Hands & defense", "Legs & counters", "Combos & system"]
# Which sections each page shows: rows of columns; a list inside a row is a column of several sections.
const PAGES: Array = [[[0, 1], [2, 3]], [[4, 5]], [[[6, 7], 8]]]

# [section, [[pad input, keyboard input, action], ...]]
const CONTROLS: Array = [
	["MOVEMENT", [
		["Left stick", "W A S D", "Move the way you push on screen"],
	]],
	["DEFENSE", [
		["RT (hold)", "Space (hold)", "High guard (head)"],
		["RT + LT", "Space + E", "Low guard (body, legs)"],
		["RT + LT (tap)", "Space + E (tap)", "Check a leg kick (tap as it lands)"],
		["Guard as it lands", "Guard as it lands", "Catch a body kick / teep, then punch"],
		["A / B with it caught", "K / L with it caught", "Sweep him (let go of the guard)"],
		["RT mid-combo", "Space mid-combo", "Cancel the queued strikes"],
		["RT early in a strike", "Space early in a strike", "Feint (pull it back)"],
	]],
	["HEAD MOVEMENT  (the way you push on screen)", [
		["Right stick", "Hold the arrows", "Head goes that way on screen"],
		["RS flick at him", "Tap toward him", "Quick dip, forward and under"],
		["RS flick away", "Tap away from him", "Quick lean back"],
		["RS flick across", "Tap across", "Quick slip to that side"],
		["Punch while slipped", "Punch while slipped", "Counter from there"],
		["Flick as it lands", "Tap as it lands", "Timed: faster counter"],
		["Same way again", "Same way again", "You get read and caught"],
	]],
	["HANDS", [
		["X", "J", "Jab"],
		["Y", "I", "Cross"],
		["LB + X / Y", "Q + J / I", "Left / right hook"],
		["RB + X / Y", "Shift + J / I", "Left / right uppercut"],
		["LT + X / Y", "E + J / I", "Body jab / body cross"],
		["LS click", "F", "Push-off (both hands, close)"],
	]],
	["LEGS", [
		["A", "K", "Lead leg kick"],
		["LT + A", "E + K", "Lead body kick"],
		["LB + A", "Q + K", "Lead head kick"],
		["B", "L", "Rear leg kick"],
		["LT + B", "E + L", "Rear body kick"],
		["LB + B", "Q + L", "Rear head kick"],
		["RT (hold) + A", "Space (hold) + K", "Left knee"],
		["RT (hold) + B", "Space (hold) + L", "Right knee"],
		["RB + A / B", "Shift + K / L", "Left / right high teep (face)"],
		["LT + RB + A", "E + Shift + K", "Left body teep (push kick)"],
		["LT + RB + B", "E + Shift + L", "Right body teep (harder push)"],
		["Teep walking in", "Teep walking in", "Momentum teep: big shove"],
	]],
	["COUNTERS", [
		["They slip left", "They slip left", "Left hook (x2+)"],
		["They slip right", "They slip right", "Right hook (x2+)"],
		["They dip", "They dip", "Uppercut, or a knee to the face"],
		["They lean back", "They lean back", "Step in: cross (x1.6)"],
		["They stay slipped", "They stay slipped", "Straight punch (x1.4)"],
		["They hold your leg", "They hold your leg", "Guard: it is back after 0.3 s"],
		["They kick", "They kick", "Hit them on one leg (x1.6)"],
		["Head off the line", "Head off the line", "Body or leg shot (x1.5)"],
		["They walk in", "They walk in", "Teep stops them (x1.5)"],
	]],
	["COMBOS  (alternate sides = fastest)", [
		["X, Y, LB+X", "J, I, Q+J", "Jab-cross-hook: flows"],
		["LB+X, B", "Q+J, L", "Hook into leg kick: flows"],
		["Y, A", "I, K", "Cross into lead kick: flows"],
		["Kick first", "Kick first", "Slower: the leg must land"],
		["Y, Y", "I, I", "Same rear hand: slow"],
	]],
	["CORNER  (between rounds)", [
		["X / Y", "J / I", "Close the left / right eyebrow cut"],
		["A / B", "K / L", "Close the left / right cheek cut"],
	]],
	["SYSTEM", [
		["Start", "P", "Pause"],
		["Back", "R", "Restart"],
		["D-pad left", "Tab", "Dummy mode"],
		["D-pad right", "V", "CPU vs CPU on / off"],
		["D-pad up", "U", "Hide everything on screen (again to show)"],
		["Start (2nd pad)", "-", "Player 2 joins (Back leaves)"],
		["RS click", "C", "Camera"],
		["-", "H", "Controls beside the fight"],
		["-", "O", "Debug overlay (states, sweeps, KO rolls)"],
		["-", "1 - 5", "CPU level"],
		["-", "M", "Reduced motion"],
		["Settings", "F3", "FPS counter on / off"],
	]],
]

var arena: Node
var page: int = 0
var _stale: bool = true # (filled when it is first looked at, not while hidden)


func setup(owner_arena: Node) -> void:
	arena = owner_arena
	add_theme_constant_override("separation", 14)
	visibility_changed.connect(func() -> void:
		if _stale and is_visible_in_tree():
			fill(page))


func fill(p: int) -> void:
	page = p
	_stale = not is_visible_in_tree()
	if _stale:
		return
	for c: Node in get_children():
		remove_child(c)
		c.queue_free()
	for cols: Array in PAGES[page]:
		var row: HBoxContainer = HBoxContainer.new()
		row.add_theme_constant_override("separation", 34)
		for what: Variant in cols:
			if what is int:
				row.add_child(_section(CONTROLS[what]))
				continue
			var stack: VBoxContainer = VBoxContainer.new()
			stack.add_theme_constant_override("separation", 14)
			for k: int in what:
				stack.add_child(_section(CONTROLS[k]))
			row.add_child(stack)
		add_child(row)


func _section(data: Array) -> Control:
	var col: VBoxContainer = VBoxContainer.new()
	col.add_theme_constant_override("separation", 3)
	col.add_child(UiKit.text(String(data[0]), 17, UiKit.GOLD, UiKit.HEAD, false))
	var grid: GridContainer = GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 2)
	for e: Array in data[1]:
		var key: Control = arena._prompt(String(e[1] if arena._scheme == arena.SCHEME_KEYS else e[0]), 14)
		key.custom_minimum_size = Vector2(150, 21)
		grid.add_child(key)
		var l: Label = UiKit.text(String(e[2]), 14, UiKit.TEXT, UiKit.BODY, false)
		l.custom_minimum_size = Vector2(238, 0)
		grid.add_child(l)
	col.add_child(grid)
	return col
