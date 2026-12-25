extends HBoxContainer
## HUD: a fighter's four facial cuts and his nose and mouth, each on its own (reads the fight state, draws only).
##
## A little face with the cuts where they are and one line that says what it costs him; between rounds also a line per spot. His left is drawn on the left,
## like the buttons that pick it. Between rounds it shows which cut the corner is working on and, for
## a human player, the button that sends the corner to another one. The nose and mouth have no button: the corner
## sees to them along with whichever cut it is on. Hidden until he bleeds.

const Cfg := preload("res://sim/FightConfig.gd")
const Cuts := preload("res://sim/Cuts.gd")
const FaceBlood := preload("res://sim/FaceBlood.gd")
const UiKit := preload("res://world/UiKit.gd")

const SHORT: Array[String] = ["L cheek", "L brow", "R cheek", "R brow"]
const GRID_ORDER: Array[int] = [Cuts.LEFT_BROW, Cuts.RIGHT_BROW, Cuts.LEFT_CHEEK, Cuts.RIGHT_CHEEK]
const FACE_SHORT: Array[String] = ["Nose", "Mouth"]
const FACE_SIZE: Vector2 = Vector2(50, 62)
const FACE_POS: Array[Vector2] = [Vector2(-13, 9), Vector2(-11, -10), Vector2(13, 9), Vector2(11, -10)]

var prompts: Array[String] = ["", "", "", ""] # button per spot, as text for `make_prompt`
var make_prompt: Callable                     # (text, size) -> Control: the arena's button icons
var _face: Control
var _labels: Array[Label] = []
var _holders: Array[Control] = []
var _head_label: Label
var _grid: GridContainer
var _sev: Array = [0, 0, 0, 0]
var _peak: Array = [0, 0, 0, 0]
var _taped: Array = [0, 0, 0, 0]
var _target: int = -1
var _bleed: Array = [0, 0]             # nose, mouth: how much each bleeds now
var _bled: Array = [false, false]      # ...and whether it has at all in this fight
var _face_labels: Array[Label] = []
var _shown_key: String = ""


func _init() -> void:
	visible = false
	add_theme_constant_override("separation", 10)
	_face = Control.new()
	_face.custom_minimum_size = FACE_SIZE
	_face.draw.connect(_draw_face)
	add_child(_face)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var col: VBoxContainer = VBoxContainer.new()
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_theme_constant_override("separation", 4)
	add_child(col)
	_head_label = _label(15, UiKit.TEXT)
	col.add_child(_head_label)
	var grid: GridContainer = GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 1)
	col.add_child(grid)
	_grid = grid
	_labels.resize(Cuts.COUNT)
	_holders.resize(Cuts.COUNT)
	for s: int in GRID_ORDER:
		var row: HBoxContainer = HBoxContainer.new()
		row.custom_minimum_size = Vector2(94, 19)
		row.add_theme_constant_override("separation", 4)
		_holders[s] = HBoxContainer.new()
		row.add_child(_holders[s])
		_labels[s] = _label(15, UiKit.TEXT)
		row.add_child(_labels[s])
		grid.add_child(row)
	for w: int in FaceBlood.COUNT:
		var line: HBoxContainer = HBoxContainer.new()
		line.custom_minimum_size = Vector2(94, 19)
		line.add_theme_constant_override("separation", 4)
		line.add_child(Control.new()) # (no button here, but in line with the ones that have one)
		_face_labels.append(_label(15, UiKit.TEXT))
		line.add_child(_face_labels[w])
		grid.add_child(line)


static func _label(size_px: int, col: Color) -> Label:
	return UiKit.text("", size_px, col)


## `pick` = a human plays him, so show the buttons that choose the cut.
func update(f: Object, in_break: bool, pick: bool) -> void:
	var any: bool = false
	for s: int in Cuts.COUNT:
		any = any or int(f.cut_peak[s]) > 0
	var cut: bool = any
	for w: int in FaceBlood.COUNT:
		_bled[w] = int(f.face_wear[w]) > 0 and (bool(_bled[w]) or int(f.face_bleed[w]) > 0) # (a new fight starts clean)
		any = any or bool(_bled[w])
	visible = any
	if not any:
		return
	_target = Cuts.target(f) if in_break else -1
	var key: String = "%s%s%s%s%s%d%s%s%s" % [f.cut_sev, f.cut_peak, f.cut_taped, f.face_bleed, _bled, _target, in_break, pick, prompts]
	if key == _shown_key:
		return
	_shown_key = key
	_grid.visible = in_break
	_sev = f.cut_sev.duplicate()
	_peak = f.cut_peak.duplicate()
	_taped = f.cut_taped.duplicate()
	_bleed = f.face_bleed.duplicate()
	var runs: PackedStringArray = []       # nose and mouth: what still bleeds...
	var helped: PackedStringArray = []     # ...and what the corner can still slow down
	for w: int in FaceBlood.COUNT:
		if int(_bleed[w]) > 0:
			runs.append(FaceBlood.NAMES[w])
		if int(_bleed[w]) > FaceBlood.lasting(f, w):
			helped.append(FaceBlood.NAMES[w])
		_face_labels[w].text = "%s %s" % [FACE_SHORT[w], "ok" if not _bled[w] else "stopped" if int(_bleed[w]) == 0 else "%d%%" % maxi(1, int(_bleed[w]) / 10)]
		_face_labels[w].add_theme_color_override("font_color", _shade(bool(_bled[w]), int(_bleed[w])))
	var loss: int = Cuts.regen_loss_pm(f) / 10
	if _target >= 0:
		_head_label.text = "CORNER: closing the %s" % Cuts.NAMES[_target]
	elif in_break and not helped.is_empty():
		_head_label.text = "CORNER: stopping the %s" % " and ".join(helped)
	elif in_break:
		_head_label.text = "CORNER: all he can do"
	elif loss > 0:
		_head_label.text = "BLEEDING: head recovers %d%% slower" % loss
	elif not runs.is_empty():
		_head_label.text = "BLEEDING: %s" % " and ".join(runs)
	else:
		_head_label.text = "CUTS: closed" if cut else "BLEEDING: stopped"
	for s: int in Cuts.COUNT:
		_labels[s].text = "%s %s" % [SHORT[s], _word(s)]
		_labels[s].add_theme_color_override("font_color", Color(1, 0.9, 0.4) if s == _target else _color(s))
		var want: String = prompts[s] if in_break and pick and Cuts.treatable(f, s) else ""
		if String(_holders[s].get_meta("shown", "")) != want:
			_holders[s].set_meta("shown", want)
			for c: Node in _holders[s].get_children():
				c.queue_free()
			if want != "" and make_prompt.is_valid():
				_holders[s].add_child(make_prompt.call(want, 12))
	_face.queue_redraw()
	queue_redraw()


## Between rounds there is a list to read: a plate behind it.
func _draw() -> void:
	if _grid.visible:
		draw_rect(Rect2(Vector2.ZERO, size).grow_individual(5, 5, 5, 7), UiKit.PLATE)


func _word(s: int) -> String:
	if int(_peak[s]) == 0:
		return "ok"
	if int(_sev[s]) == 0:
		return "closed"
	return "%d%%" % maxi(1, int(_sev[s]) / 10)


func _color(s: int) -> Color:
	return _shade(int(_peak[s]) > 0, int(_sev[s]))


## Grey = nothing there, green = dealt with, redder the worse it bleeds.
static func _shade(hurt: bool, sev: int) -> Color:
	if not hurt:
		return Color(0.6, 0.62, 0.68)
	if sev == 0:
		return Color(0.65, 0.9, 0.65)
	return Color(1.0, 0.62, 0.5).lerp(Color(1.0, 0.22, 0.2), float(sev) / 1000.0)


func _draw_face() -> void:
	var c: Vector2 = FACE_SIZE * 0.5
	_face.draw_set_transform(c, 0.0, Vector2(0.76, 1.0))
	_face.draw_circle(Vector2.ZERO, 30.0, Color(0.1, 0.1, 0.14, 0.85))
	_face.draw_circle(Vector2.ZERO, 28.0, Color(0.72, 0.58, 0.48))
	_face.draw_set_transform(c)
	for x: float in [-9.0, 9.0]:
		_face.draw_line(Vector2(x - 4, -4), Vector2(x + 4, -4), Color(0.25, 0.2, 0.2), 2.0)
	_face.draw_polyline(PackedVector2Array([Vector2(0, -1), Vector2(-3, 8), Vector2(3, 8)]), Color(0.5, 0.36, 0.3), 1.5)
	_face.draw_line(Vector2(-6, 18), Vector2(6, 18), Color(0.4, 0.25, 0.22), 2.0)
	var blood: Color = Color(0.7, 0.05, 0.07)
	var nose: float = float(_bleed[FaceBlood.NOSE]) / 1000.0
	if nose > 0.0: # out of the nostrils, over the lip when it is bad
		_face.draw_line(Vector2(-2, 9), Vector2(-2.5, 12.0 + 8.0 * nose), blood, 1.5 + 1.5 * nose)
		if nose > 0.35:
			_face.draw_line(Vector2(2, 9), Vector2(2.5, 10.0 + 8.0 * nose), blood, 1.5 + 1.5 * nose)
	var mouth: float = float(_bleed[FaceBlood.MOUTH]) / 1000.0
	if mouth > 0.0: # along the lips and down the chin
		_face.draw_line(Vector2(-6, 18), Vector2(6, 18), blood, 2.0 + 2.0 * mouth)
		_face.draw_line(Vector2(4, 18), Vector2(4, 21.0 + 6.0 * mouth), blood, 1.5 + 2.0 * mouth)
	for s: int in Cuts.COUNT:
		if int(_peak[s]) == 0:
			continue
		var p: Vector2 = FACE_POS[s]
		var half: float = lerpf(3.0, 7.5, float(_peak[s]) / 1000.0)
		var open: float = float(_sev[s]) / 1000.0
		if open > 0.0: # how far down it runs = how badly it bleeds
			_face.draw_line(p, p + Vector2(0, 4.0 + 16.0 * open), Color(0.7, 0.05, 0.07), 1.5 + 2.0 * open)
		_face.draw_line(p - Vector2(half, 0), p + Vector2(half, 0), Color(0.45, 0.02, 0.04), 1.5 + 2.5 * open)
		if int(_taped[s]) == 1:
			for k: float in [-0.5, 0.5]:
				_face.draw_line(p + Vector2(half * k, -4), p + Vector2(half * k, 4), Color(0.95, 0.93, 0.88), 2.0)
		if s == _target:
			_face.draw_arc(p, half + 4.0, 0.0, TAU, 20, Color(1, 0.9, 0.4), 1.5, true)
