## A small boxer, gloves up, whose parts show how he is: head, body, legs, and his guard as the arms (arms have no
## health of their own). Each part is dark with a glowing outline: pale when sound, amber, then red. It also fills like
## a gauge, so the colour is never the only sign: bright = what he has, faint = what can still come back,
## black = gone for good. A part that is hit flashes. Our own drawing; only reads what it is given.
extends Control

const UiKit := preload("res://world/UiKit.gd")

enum { HEAD, BODY, LEGS, ARMS }
const PARTS: int = 4
const FIGURE: Vector2 = Vector2(74, 126) # px
const SCALE: float = 0.62                # px per unit of the outlines below
const FLASH: float = 0.4                 # s

# One side of him (x out from his middle, y down from the top of his head); the other side is its mirror image.
const TORSO: Array[Vector2] = [Vector2(5, 33), Vector2(6, 38), Vector2(17, 41), Vector2(24, 47), Vector2(21, 62),
	Vector2(18, 78), Vector2(17, 90), Vector2(19, 99)]
const LEG: Array[Vector2] = [Vector2(2, 105), Vector2(19, 103), Vector2(24, 120), Vector2(25, 138), Vector2(23, 151), Vector2(27, 166),
	Vector2(25, 184), Vector2(33, 193), Vector2(32, 199), Vector2(18, 199), Vector2(17, 185), Vector2(14, 168), Vector2(14, 152), Vector2(10, 134), Vector2(3, 116)]
const ARM: Array[Vector2] = [Vector2(31, 50), Vector2(51, 71), Vector2(45, 44)]
const ARM_R: float = 5.0
const GLOVE: Vector2 = Vector2(43, 33)
const GLOVE_R: float = 9.5

static var _shapes: Array = [] # part -> its outlines (px)

var _value: Array[float] = [1.0, 1.0, 1.0, 1.0]
var _cap: Array[float] = [1.0, 1.0, 1.0, 1.0]
var _flash: Array[float] = [0.0, 0.0, 0.0, 0.0]
var _broken: bool = false


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = FIGURE
	if _shapes.is_empty():
		_shapes = _make()


## What he has and what he can get back to, both 0..1, for each part (HEAD, BODY, LEGS, ARMS).
func put(values: Array[float], caps: Array[float], guard_broken: bool, delta: float) -> void:
	var changed: bool = guard_broken != _broken
	_broken = guard_broken
	for p: int in PARTS:
		var v: float = clampf(values[p], 0.0, 1.0)
		if v < _value[p] - 0.012:
			_flash[p] = FLASH
			changed = true
		elif _flash[p] > 0.0:
			_flash[p] = maxf(0.0, _flash[p] - delta)
			changed = true
		# (Healing creeps: not worth a new drawing for less than shows.)
		if absf(v - _value[p]) > 0.004 or absf(caps[p] - _cap[p]) > 0.004:
			_value[p] = v
			_cap[p] = clampf(caps[p], 0.0, 1.0)
			changed = true
	if changed:
		queue_redraw()


func tint(p: int) -> Color:
	var sound: Color = UiKit.STEEL if p == ARMS else Color(0.86, 0.87, 0.86)
	if p == ARMS and _broken:
		return UiKit.BAD
	var v: float = _value[p]
	if v > 0.55:
		return sound.lerp(UiKit.WARN, clampf((0.85 - v) / 0.3, 0.0, 1.0))
	return UiKit.WARN.lerp(UiKit.BAD, clampf((0.55 - v) / 0.3, 0.0, 1.0))


func _draw() -> void:
	draw_set_transform(Vector2(size.x * 0.5, 1.0))
	for p: int in PARTS:
		var col: Color = tint(p)
		var lit: float = _flash[p] / FLASH
		for shape: PackedVector2Array in _shapes[p]:
			draw_colored_polygon(shape, Color(0.02, 0.02, 0.025, 0.92))
			_fill(shape, _cap[p], Color(col, 0.13))
			_fill(shape, _value[p], Color(col.lerp(Color.WHITE, lit), 0.34 + 0.4 * lit))
	for p: int in PARTS: # (all the outlines on top)
		var lit: float = _flash[p] / FLASH
		var col: Color = tint(p).lerp(Color.WHITE, lit)
		for shape: PackedVector2Array in _shapes[p]:
			var ring: PackedVector2Array = shape.duplicate()
			ring.append(shape[0])
			draw_polyline(ring, Color(col, 0.10 + 0.12 * lit), 6.0 + 2.0 * lit, true)
			draw_polyline(ring, Color(col, 0.22 + 0.2 * lit), 3.2, true)
			draw_polyline(ring, Color(col, 0.95), 1.2, true)


## The lowest `share` of a part.
func _fill(shape: PackedVector2Array, share: float, col: Color) -> void:
	if share <= 0.01:
		return
	var box: Rect2 = Rect2(shape[0], Vector2.ZERO)
	for v: Vector2 in shape:
		box = box.expand(v)
	var top: float = box.end.y - box.size.y * share
	var cut: PackedVector2Array = PackedVector2Array([Vector2(box.position.x - 1, top), Vector2(box.end.x + 1, top),
		Vector2(box.end.x + 1, box.end.y + 1), Vector2(box.position.x - 1, box.end.y + 1)])
	for piece: PackedVector2Array in Geometry2D.intersect_polygons(shape, cut):
		if not Geometry2D.triangulate_polygon(piece).is_empty():
			draw_colored_polygon(piece, col)


static func _make() -> Array:
	var head: PackedVector2Array = PackedVector2Array()
	for k: int in 24:
		var a: float = TAU * k / 24.0
		head.append(Vector2(sin(a) * (10.5 - 1.5 * maxf(0.0, -cos(a))), 16.0 - cos(a) * 14.0))
	var torso: PackedVector2Array = PackedVector2Array()
	for v: Vector2 in TORSO:
		torso.append(v)
	for k: int in range(TORSO.size() - 1, -1, -1):
		torso.append(Vector2(-TORSO[k].x, TORSO[k].y))
	var glove: PackedVector2Array = PackedVector2Array()
	for k: int in 20:
		glove.append(GLOVE + Vector2.from_angle(TAU * k / 20.0) * GLOVE_R)
	var arm: PackedVector2Array = Geometry2D.offset_polyline(PackedVector2Array(ARM), ARM_R, Geometry2D.JOIN_ROUND, Geometry2D.END_ROUND)[0]
	arm = Geometry2D.merge_polygons(arm, glove)[0]
	return [[_px(head)], [_px(_round(torso))], _both(_round(PackedVector2Array(LEG))), _both(arm)]


static func _both(side: PackedVector2Array) -> Array:
	var other: PackedVector2Array = PackedVector2Array()
	for v: Vector2 in side:
		other.append(Vector2(-v.x, v.y))
	return [_px(side), _px(other)]


## Takes the corners off (each one becomes two points nearer to its neighbours, twice over).
static func _round(shape: PackedVector2Array) -> PackedVector2Array:
	for _pass: int in 2:
		var out: PackedVector2Array = PackedVector2Array()
		for k: int in shape.size():
			var a: Vector2 = shape[k]
			var b: Vector2 = shape[(k + 1) % shape.size()]
			out.append(a.lerp(b, 0.22))
			out.append(a.lerp(b, 0.78))
		shape = out
	return shape


static func _px(shape: PackedVector2Array) -> PackedVector2Array:
	for k: int in shape.size():
		shape[k] *= SCALE
	return shape
