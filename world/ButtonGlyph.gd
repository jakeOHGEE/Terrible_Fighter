## One button prompt drawn as an icon: coloured face buttons for Xbox-style pads, the four
## shape symbols for PlayStation pads, and keycaps / pills for everything else (keys, bumpers,
## triggers, sticks). Drawn with plain shapes so it needs no image files and looks the same
## in the editor and the exported game.
extends Control

const UiKit := preload("res://world/UiKit.gd")

const STYLE_XBOX_FACE: int = 0
const STYLE_PS_FACE: int = 1
const STYLE_PILL: int = 2   # pad buttons with a name (LB, R1, Options, ...)
const STYLE_KEY: int = 3    # keyboard keycap

const XBOX_COLORS: Dictionary = {"A": Color(0.33, 0.72, 0.28), "B": Color(0.86, 0.26, 0.24),
	"X": Color(0.2, 0.47, 0.9), "Y": Color(0.95, 0.75, 0.15)}
const PS_COLORS: Dictionary = {"Cross": Color(0.45, 0.62, 1.0), "Circle": Color(1.0, 0.4, 0.42),
	"Square": Color(0.95, 0.5, 0.85), "Triangle": Color(0.3, 0.85, 0.7)}

var style: int = STYLE_KEY
var text: String = ""
var font_size: int = 13


static func make(token: String, glyph_style: int, size_px: int = 13) -> Control:
	var g: Control = (load("res://world/ButtonGlyph.gd") as GDScript).new()
	g.text = token
	g.style = glyph_style
	g.font_size = size_px
	g.mouse_filter = Control.MOUSE_FILTER_IGNORE
	g.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	g.custom_minimum_size = g._measure()
	return g


func _measure() -> Vector2:
	var h: float = font_size + 7.0
	if style == STYLE_XBOX_FACE or style == STYLE_PS_FACE:
		return Vector2(h, h)
	var font: Font = UiKit.font()
	var w: float = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size - 1).x
	return Vector2(maxf(h, w + 10.0), h)


func _draw() -> void:
	var r: Rect2 = Rect2(Vector2.ZERO, size)
	var c: Vector2 = r.get_center()
	var rad: float = minf(r.size.x, r.size.y) * 0.5 - 0.5
	var font: Font = UiKit.font()
	match style:
		STYLE_XBOX_FACE:
			draw_circle(c, rad, XBOX_COLORS.get(text, Color.GRAY))
			_centered_text(font, text, Color(1, 1, 1) if text != "Y" else Color(0.1, 0.1, 0.1),
				font_size - 1, c)
		STYLE_PS_FACE:
			draw_circle(c, rad, Color(0.13, 0.14, 0.18))
			draw_arc(c, rad, 0.0, TAU, 32, Color(0.45, 0.47, 0.55), 1.0, true)
			_ps_shape(c, rad * 0.5, PS_COLORS.get(text, Color.WHITE))
		_:
			var bg: Color = Color(0.2, 0.22, 0.28) if style == STYLE_PILL else Color(0.9, 0.9, 0.92)
			var fg: Color = Color(0.95, 0.95, 0.97) if style == STYLE_PILL else Color(0.1, 0.1, 0.12)
			var sb: StyleBoxFlat = StyleBoxFlat.new()
			sb.bg_color = bg
			sb.set_corner_radius_all(int(r.size.y * 0.5) if style == STYLE_PILL else 4)
			if style == STYLE_KEY:
				sb.border_width_bottom = 2
				sb.border_color = Color(0.55, 0.55, 0.6)
			draw_style_box(sb, r)
			_centered_text(font, text, fg, font_size - 1, c - Vector2(0, 1 if style == STYLE_KEY else 0))


func _centered_text(font: Font, s: String, col: Color, fs: int, c: Vector2) -> void:
	var sz: Vector2 = font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
	var base: float = c.y + (font.get_ascent(fs) - font.get_descent(fs)) * 0.5
	draw_string(font, Vector2(c.x - sz.x * 0.5, base), s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)


func _ps_shape(c: Vector2, s: float, col: Color) -> void:
	var w: float = maxf(1.5, s * 0.32)
	match text:
		"Cross":
			draw_line(c + Vector2(-s, -s), c + Vector2(s, s), col, w, true)
			draw_line(c + Vector2(-s, s), c + Vector2(s, -s), col, w, true)
		"Circle":
			draw_arc(c, s, 0.0, TAU, 32, col, w, true)
		"Square":
			var q: float = s * 0.9
			draw_rect(Rect2(c - Vector2(q, q), Vector2(q, q) * 2.0), col, false, w)
		"Triangle":
			var pts: PackedVector2Array = PackedVector2Array([c + Vector2(0, -s * 1.05),
				c + Vector2(s, s * 0.75), c + Vector2(-s, s * 0.75), c + Vector2(0, -s * 1.05)])
			draw_polyline(pts, col, w, true)
