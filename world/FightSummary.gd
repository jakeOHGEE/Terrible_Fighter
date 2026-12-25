## Results screen: how it ended, who won, the numbers, the three judges' cards, and what to do next.
## Presentation only: everything it shows is read from the finished FightState.
##
## The next-step buttons only take over once the screen is fully up and no select button has been held for a
## moment, so mashing punches at the end of a fight never picks one by accident.
extends Control

const Cfg := preload("res://sim/FightConfig.gd")
const FightState := preload("res://sim/FightState.gd")
const Scoring := preload("res://sim/Scoring.gd")
const FightStats := preload("res://world/FightStats.gd")
const UiKit := preload("res://world/UiKit.gd")

signal chosen(what: String) # "rematch", "setup" or "menu"

const TABLE_W: float = 430.0
const ARM_AFTER: float = 0.4 # s with nothing pressed

var armed: bool = false
var _quiet: float = 0.0
var _items: Array[UiKit.MenuItem] = []
var _hint_row: HBoxContainer


func setup(st: FightState) -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var dim: ColorRect = ColorRect.new()
	dim.color = Color(0.02, 0.022, 0.028, 0.6)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var mid: CenterContainer = CenterContainer.new()
	mid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mid.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(mid)
	var box: VBoxContainer = VBoxContainer.new()
	box.add_theme_constant_override("separation", 0)
	mid.add_child(box)

	box.add_child(_centered(UiKit.text(_how(st), 66, UiKit.TEXT)))
	var who: Label = _centered(UiKit.text(_winner(st), 26, UiKit.INK if st.winner == 2 else UiKit.TEXT, UiKit.HEAD, false))
	who.add_theme_stylebox_override("normal", UiKit.plate(UiKit.GOLD if st.winner == 2 else UiKit.CORNERS[st.winner], 16, 4))
	box.add_child(who)
	var panel: PanelContainer = PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiKit.plate(UiKit.PLATE_SOLID, 24, 16))
	box.add_child(panel)
	var cols: HBoxContainer = HBoxContainer.new()
	cols.add_theme_constant_override("separation", 38)
	panel.add_child(cols)
	var left: VBoxContainer = VBoxContainer.new()
	left.add_theme_constant_override("separation", 4)
	left.add_child(FightStats.corner_header("FIGHT STATS", TABLE_W))
	left.add_child(FightStats.table(st, FightStats.FULL, TABLE_W))
	cols.add_child(left)
	var right: VBoxContainer = VBoxContainer.new()
	right.add_theme_constant_override("separation", 8)
	right.add_child(UiKit.text("SCORECARDS", 17, UiKit.GOLD, UiKit.HEAD, false))
	right.add_child(FightStats.cards(st))
	right.add_child(UiKit.text("Red score first." if st.result == FightState.RESULT_DECISION else "Red score first. Cards at the time of the stoppage.",
		14, UiKit.DIM, UiKit.BODY, false))
	cols.add_child(right)

	box.add_child(UiKit.gap(0, 14))
	var row: HBoxContainer = HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 14)
	for it: Array in [["REMATCH", "rematch"], ["FIGHT SETUP", "setup"], ["MAIN MENU", "menu"]]:
		var b: UiKit.MenuItem = UiKit.MenuItem.new()
		b.build(it[0], 24, 200, true)
		b.focus_mode = Control.FOCUS_NONE # (until it is armed)
		b.pressed.connect(func() -> void: chosen.emit(it[1]))
		row.add_child(b)
		_items.append(b)
	box.add_child(row)
	box.add_child(UiKit.gap(0, 8))
	_hint_row = HBoxContainer.new()
	_hint_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_hint_row.add_theme_constant_override("separation", 6)
	box.add_child(_hint_row)
	set_hint(null)


## The quick rematch button, drawn for the device in use (the arena passes the icon).
func set_hint(button: Control) -> void:
	for c: Node in _hint_row.get_children():
		c.queue_free()
	if button != null:
		_hint_row.add_child(button)
	_hint_row.add_child(UiKit.text("quick rematch" if button != null else "Share / R: quick rematch", 15, UiKit.DIM, UiKit.BODY))


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		_arm(false) # (paused over it: the pause menu has the buttons now)
		return
	if armed:
		if get_viewport().gui_get_focus_owner() == null:
			_items[0].grab_focus()
		return
	_quiet = 0.0 if modulate.a < 0.99 or Input.is_action_pressed("ui_accept") or Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) else _quiet + delta
	if _quiet >= ARM_AFTER:
		_arm(true)


func _arm(on: bool) -> void:
	if on == armed:
		return
	armed = on
	_quiet = 0.0
	for b: UiKit.MenuItem in _items:
		b.focus_mode = Control.FOCUS_ALL if on else Control.FOCUS_NONE
	if on:
		_items[0].grab_focus()


static func _how(st: FightState) -> String:
	match st.result:
		FightState.RESULT_KO:
			return "KNOCKOUT"
		FightState.RESULT_TKO:
			return "TKO"
		FightState.RESULT_DECISION:
			return Scoring.DEC_NAMES[st.decision]
	return "FIGHT OVER"


static func _winner(st: FightState) -> String:
	var who: String = "NO WINNER" if st.winner == 2 else "%s WINS" % UiKit.CORNER_NAMES[st.winner]
	if st.result == FightState.RESULT_DECISION:
		var parts: Array[String] = []
		for j: int in Scoring.JUDGES:
			parts.append("%d-%d" % [Scoring.judge_total(st.cards, j, 0, st.rounds_scored), Scoring.judge_total(st.cards, j, 1, st.rounds_scored)])
		return "%s    %s" % [who, "   ".join(parts)]
	var t: int = (Cfg.ROUND_FRAMES - st.round_frames_left) / Cfg.TICK_RATE
	return "%s    ROUND %d, %d:%02d%s" % [who, st.round, t / 60, t % 60, "    3 KNOCKDOWNS" if st.result == FightState.RESULT_TKO else ""]


static func _centered(l: Label) -> Label:
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return l
