## The game's one visual design system: every screen takes its colours, type, plates, buttons and
## option rows from here, so they all look like the same game. Presentation only, no asset files.
##
## The look: flat charcoal plates with slanted ends, condensed capitals, gold for "this is selected",
## red and blue only for the two corners. Nothing else may use those three colours for something else.
extends RefCounted

const INK: Color = Color(0.055, 0.058, 0.066)          # text on gold
const PLATE: Color = Color(0.035, 0.038, 0.046, 0.8)   # behind text over the fight
const PLATE_SOLID: Color = Color(0.045, 0.048, 0.057, 0.94)
const SLOT: Color = Color(0.0, 0.0, 0.0, 0.55)         # the empty part of a meter
const LINE: Color = Color(1.0, 1.0, 1.0, 0.12)
const TEXT: Color = Color(0.95, 0.95, 0.94)
const DIM: Color = Color(0.71, 0.72, 0.74)
const GOLD: Color = Color(0.95, 0.74, 0.22)
const CORNERS: Array[Color] = [Color(0.8, 0.13, 0.13), Color(0.13, 0.34, 0.8)]
const CORNERS_LIGHT: Array[Color] = [Color(1.0, 0.46, 0.43), Color(0.5, 0.69, 1.0)]
const CORNER_NAMES: Array[String] = ["RED CORNER", "BLUE CORNER"]
const GOOD: Color = Color(0.45, 0.85, 0.55)
const WARN: Color = Color(1.0, 0.62, 0.2)
const BAD: Color = Color(1.0, 0.3, 0.26)
const STEEL: Color = Color(0.55, 0.68, 0.82)           # the guard

const HEAD: int = 0 # condensed bold: titles, names, numbers, buttons
const BODY: int = 1 # regular: sentences
const SLANT: float = 0.35 # how far the end of a plate leans, as a share of its height

static var _fonts: Dictionary = {}


## Windows' own Bahnschrift (falls back to Arial / the engine's font), so nothing is added to the download.
static func font(kind: int = HEAD) -> Font:
	if not _fonts.has(kind):
		var f: SystemFont = SystemFont.new()
		f.font_names = PackedStringArray(["Bahnschrift", "Arial Narrow", "Arial"] if kind == HEAD else ["Bahnschrift", "Segoe UI", "Arial"])
		f.font_weight = 700 if kind == HEAD else 400
		f.font_stretch = 75 if kind == HEAD else 87
		_fonts[kind] = f
	return _fonts[kind]


static func text(words: String, size: int, col: Color = TEXT, kind: int = HEAD, shadow: bool = true) -> Label:
	var l: Label = Label.new()
	l.text = words
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_override("font", font(kind))
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	if shadow:
		l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.7))
		l.add_theme_constant_override("shadow_offset_x", 1)
		l.add_theme_constant_override("shadow_offset_y", 1)
		l.add_theme_constant_override("shadow_outline_size", 3)
	return l


static func paint(l: Label, col: Color) -> void:
	if l.get_theme_color("font_color") != col:
		l.add_theme_color_override("font_color", col)


static func plate(col: Color = PLATE, margin_x: float = 16.0, margin_y: float = 12.0) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = col
	sb.content_margin_left = margin_x
	sb.content_margin_right = margin_x
	sb.content_margin_top = margin_y
	sb.content_margin_bottom = margin_y
	return sb


## The four corners of a plate with slanted ends ("/", or "\" when mirrored).
static func slab(r: Rect2, mirrored: bool = false, lean: float = -1.0) -> PackedVector2Array:
	var s: float = r.size.y * SLANT if lean < 0.0 else lean
	var a: Vector2 = r.position
	var b: Vector2 = r.end
	if mirrored:
		return PackedVector2Array([a, Vector2(b.x - s, a.y), b, Vector2(a.x + s, b.y)])
	return PackedVector2Array([Vector2(a.x + s, a.y), Vector2(b.x, a.y), Vector2(b.x - s, b.y), Vector2(a.x, b.y)])


static func gap(w: float, h: float) -> Control:
	var c: Control = Control.new()
	c.custom_minimum_size = Vector2(w, h)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


## One line of a menu: big capitals, and a gold slab behind the one that is selected.
class MenuItem extends Button:
	const Kit := preload("res://world/UiKit.gd")
	var still: bool = false # no movement (reduced motion)
	var _lit: float = 0.0
	var _pad: StyleBoxEmpty = StyleBoxEmpty.new()
	var _back: Control
	var _tw: Tween
	var _centered: bool = false

	func build(words: String, size: int, width: float, centered: bool = false) -> void:
		text = words
		_centered = centered
		alignment = HORIZONTAL_ALIGNMENT_CENTER if centered else HORIZONTAL_ALIGNMENT_LEFT
		custom_minimum_size = Vector2(width, size * 1.42)
		size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		add_theme_font_override("font", Kit.font())
		add_theme_font_size_override("font_size", size)
		for st: String in ["normal", "hover", "pressed", "focus", "disabled"]:
			add_theme_stylebox_override(st, _pad)
		_back = Control.new()
		_back.show_behind_parent = true
		_back.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_back.set_anchors_preset(Control.PRESET_FULL_RECT)
		_back.draw.connect(_draw_back)
		add_child(_back)
		_set_lit(0.0)
		focus_entered.connect(_go.bind(1.0))
		focus_exited.connect(_go.bind(0.0))
		mouse_entered.connect(grab_focus)

	func _go(to: float) -> void:
		if _tw != null:
			_tw.kill()
		if still or not is_inside_tree():
			_set_lit(to)
			return
		_tw = create_tween()
		_tw.tween_method(_set_lit, _lit, to, 0.09)

	func _set_lit(v: float) -> void:
		_lit = v
		_pad.content_margin_left = 0.0 if _centered else 6.0 + 14.0 * v
		var col: Color = Kit.TEXT.lerp(Kit.INK, v)
		for c: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
			add_theme_color_override(c, col)
		add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.55 * (1.0 - v)))
		add_theme_constant_override("outline_size", 4)
		_back.queue_redraw()

	func _draw_back() -> void:
		var r: Rect2 = Rect2(Vector2.ZERO, size)
		if _centered:
			_back.draw_colored_polygon(Kit.slab(r), Color(1, 1, 1, 0.08))
		if _lit > 0.02:
			_back.draw_colored_polygon(Kit.slab(Rect2(0, 0, maxf(size.x * _lit, size.y), size.y)), Kit.GOLD)


## One setting: its name on the left, the value between two arrows on the right, and a tick per choice.
## The whole row takes focus and turns gold; left / right (or a click on an arrow) changes it.
class OptionRow extends Control:
	signal picked(k: int)
	const Kit := preload("res://world/UiKit.gd")
	const H: float = 40.0
	const ARROW: float = 30.0
	var value: int = 0
	var names: Array = []
	var name_label: Label
	var value_label: Label
	var _value_w: float = 190.0
	var _on: bool = false

	func build(words: String, choices: Array, width: float, value_w: float = 190.0) -> void:
		names = choices
		_value_w = value_w
		focus_mode = Control.FOCUS_ALL
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		custom_minimum_size = Vector2(width, H)
		size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		name_label = Kit.text(words, 19, Kit.TEXT, Kit.HEAD, false)
		name_label.position = Vector2(18, 0)
		name_label.size = Vector2(width - value_w - 24, H)
		name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		add_child(name_label)
		value_label = Kit.text("", 19, Kit.GOLD, Kit.HEAD, false)
		value_label.position = Vector2(width - value_w - 10, -2)
		value_label.size = Vector2(value_w, H - 3)
		value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		value_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		add_child(value_label)
		focus_entered.connect(_light.bind(true))
		focus_exited.connect(_light.bind(false))
		mouse_entered.connect(grab_focus)
		set_value(0)

	func _light(on: bool) -> void:
		_on = on
		Kit.paint(name_label, Kit.INK if on else Kit.TEXT)
		Kit.paint(value_label, Kit.INK if on else Kit.GOLD)
		queue_redraw()

	func set_value(k: int, tell: bool = false) -> void:
		value = clampi(k, 0, names.size() - 1)
		value_label.text = String(names[value]).to_upper()
		queue_redraw()
		if tell:
			picked.emit(value)

	func step(by: int) -> void:
		if value + by >= 0 and value + by < names.size():
			set_value(value + by, true)

	func _gui_input(e: InputEvent) -> void:
		if e.is_action_pressed("ui_left", true):
			accept_event()
			step(-1)
		elif e.is_action_pressed("ui_right", true):
			accept_event()
			step(1)
		elif e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			accept_event()
			grab_focus()
			var from: float = size.x - _value_w - 10.0
			if e.position.x >= from:
				step(-1 if e.position.x < from + _value_w * 0.5 else 1)

	func _draw() -> void:
		draw_colored_polygon(Kit.slab(Rect2(Vector2.ZERO, size)), Kit.GOLD if _on else Color(1, 1, 1, 0.06))
		var x0: float = size.x - _value_w - 10.0
		var ink: Color = Kit.INK if _on else Kit.TEXT
		var y: float = size.y * 0.5 - 2.0
		for side: int in 2: # the arrows; faint at the end of the list
			var can: bool = value > 0 if side == 0 else value < names.size() - 1
			var x: float = x0 + 12.0 if side == 0 else x0 + _value_w - 12.0
			var d: float = -1.0 if side == 0 else 1.0
			draw_colored_polygon(PackedVector2Array([Vector2(x + 5.0 * d, y), Vector2(x - 4.0 * d, y - 7.0), Vector2(x - 4.0 * d, y + 7.0)]),
				Color(ink, 0.95 if can else 0.22))
		var w: float = 16.0
		var left: float = x0 + (_value_w - names.size() * (w + 4.0) + 4.0) * 0.5
		for k: int in names.size():
			draw_rect(Rect2(left + k * (w + 4.0), size.y - 8.0, w, 3.0), Color(ink, 0.95 if k == value else 0.25))
