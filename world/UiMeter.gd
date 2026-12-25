## A slanted meter: what he has now, a dim part behind it for what can still come back, and a pale
## piece that hangs on for a moment after a hit so you can see how much it took. Draws only when it changes.
extends Control

const UiKit := preload("res://world/UiKit.gd")
const HOLD: float = 0.35 # s the lost piece stays before it drains
const DRAIN: float = 0.9 # ...and how fast it goes then (share of the bar a second)

var mirrored: bool = false        # the blue corner: fills from the right
var color: Color = UiKit.TEXT
var ramp: bool = false            # health: turns amber, then red, as it runs low
var show_loss: bool = true
var _value: float = 1.0
var _cap: float = 0.0
var _loss: float = 1.0
var _hold: float = 0.0


static func make(col: Color, is_ramp: bool, is_mirrored: bool) -> Control:
	var m: Control = (load("res://world/UiMeter.gd") as GDScript).new()
	m.color = col
	m.ramp = is_ramp
	m.mirrored = is_mirrored
	m.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return m


## `value` and `cap` (what he can get back to) are 0..1.
func put(value: float, cap: float = 0.0, delta: float = 0.0) -> void:
	value = clampf(value, 0.0, 1.0)
	var loss: float = _loss
	if value >= loss or not show_loss:
		loss = value
	elif value < _value - 0.012:
		_hold = HOLD
	elif _hold > 0.0:
		_hold -= delta
	else:
		loss = maxf(value, loss - DRAIN * delta)
	if is_equal_approx(value, _value) and is_equal_approx(cap, _cap) and is_equal_approx(loss, _loss):
		return
	_value = value
	_cap = cap
	_loss = loss
	queue_redraw()


func fill_color() -> Color:
	if not ramp or _value > 0.6:
		return color
	return UiKit.WARN if _value > 0.3 else UiKit.BAD


func _draw() -> void:
	_piece(0.0, 1.0, UiKit.SLOT)
	_piece(0.0, _cap, Color(fill_color(), 0.28))
	_piece(_value, _loss, Color(1, 1, 1, 0.75))
	_piece(0.0, _value, fill_color())


func _piece(from: float, to: float, col: Color) -> void:
	var lean: float = size.y * 0.5
	var room: float = size.x - lean
	if (to - from) * room < 0.5:
		return
	var pts: PackedVector2Array = UiKit.slab(Rect2(from * room, 0.0, (to - from) * room + lean, size.y), false, lean)
	if mirrored:
		for k: int in pts.size():
			pts[k].x = size.x - pts[k].x
	draw_colored_polygon(pts, col)
