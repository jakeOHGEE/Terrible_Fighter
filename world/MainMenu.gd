## Main menu and pause menu: one overlay drawn over the arena (the gym and both fighters stay
## visible behind it). Presentation only. It never touches the sim: every choice goes through the
## arena's own setters (_set_ai_level, _set_weight, set_cpu_vs_cpu, set_camera_mode ...).
##
## Pages: "home" (Play / Settings / Quit), "play" (mode, difficulty, weight classes, Fight),
## "settings" (camera, reduced motion, fullscreen), "pause" (Resume / Restart / Settings / Main menu).
## Works with mouse, keyboard (arrows or WASD, Enter, Esc) and controller (stick / D-pad, A, B).
## Choices are saved to user://settings.cfg when `persist` is on (never in the headless tests).
extends CanvasLayer

const Cfg := preload("res://sim/FightConfig.gd")
const DummyAI := preload("res://sim/DummyAI.gd")
const BuildInfo := preload("res://updater/BuildInfo.gd")

const SETTINGS_PATH: String = "user://settings.cfg"
const GOLD: Color = Color(0.95, 0.75, 0.25)
const INK: Color = Color(0.07, 0.07, 0.09)
const TEXT: Color = Color(0.93, 0.94, 0.97)
const DIM: Color = Color(0.82, 0.84, 0.9)
const PAGE_TITLES: Dictionary = {"home": "", "play": "FIGHT SETUP", "settings": "SETTINGS", "pause": ""}
const LEVEL_BLURBS: Array[String] = [
	"Amateur: slow to react and easy to read. A good place to learn the controls.",
	"Prospect: defends a little and punishes the biggest mistakes.",
	"Contender: a fair fight. Blocks, counters and manages its stamina.",
	"Ranked: sharp defense and quick counters. Mistakes cost you.",
	"Champion: the best the CPU has. Bring a plan.",
]
const WEIGHT_BLURB: String = "Heavier fighters hit harder and are tougher to push around. Lighter fighters move faster."

var arena: Node
var persist: bool = false
var page: String = ""
var fullscreen: bool = false

var _root: Control
var _title: Label
var _subtitle: Label
var _heading: Label
var _desc: Label
var _hint: Label
var _update: Label
var _pages: Dictionary = {}       # name -> VBoxContainer
var _first: Dictionary = {}       # name -> Control focused when the page opens
var _settings_from: String = "home"
var _font_bold: SystemFont
var _font: SystemFont
var _row_mode: OptionRow
var _row_level: OptionRow
var _row_weight: Array[OptionRow] = []
var _row_camera: OptionRow
var _row_motion: OptionRow
var _row_full: OptionRow
var _row_fps: OptionRow
var _wasd: Dictionary = {KEY_W: "ui_up", KEY_S: "ui_down", KEY_A: "ui_left", KEY_D: "ui_right"}


## One setting: a name on the left and its choices as chips on the right. The whole row takes
## focus, left / right changes the value, and a mouse click on a chip picks it.
class OptionRow extends PanelContainer:
	signal picked(k: int)
	var value: int = 0
	var chips: Array[Button] = []
	var name_label: Label
	var _on: StyleBoxFlat
	var _off: StyleBoxFlat
	var _idle: StyleBoxFlat
	var _lit: StyleBoxFlat

	func build(text: String, names: Array, font: Font, label_w: float) -> void:
		focus_mode = Control.FOCUS_ALL
		_idle = _box(Color(0.03, 0.04, 0.07, 0.38), 0)
		_lit = _box(Color(0.03, 0.04, 0.07, 0.72), 3)
		add_theme_stylebox_override("panel", _idle)
		_on = _chip(GOLD)
		_off = _chip(Color(1, 1, 1, 0.14))
		var row: HBoxContainer = HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		add_child(row)
		name_label = Label.new()
		name_label.text = text
		name_label.custom_minimum_size = Vector2(label_w, 0)
		name_label.add_theme_font_override("font", font)
		name_label.add_theme_font_size_override("font_size", 17)
		name_label.add_theme_color_override("font_color", TEXT)
		name_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.7))
		row.add_child(name_label)
		for k: int in names.size():
			var b: Button = Button.new()
			b.text = String(names[k])
			b.focus_mode = Control.FOCUS_NONE
			b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
			b.add_theme_font_override("font", font)
			b.add_theme_font_size_override("font_size", 15)
			b.pressed.connect(func() -> void:
				grab_focus()
				set_value(k, true))
			row.add_child(b)
			chips.append(b)
		focus_entered.connect(func() -> void: add_theme_stylebox_override("panel", _lit))
		focus_exited.connect(func() -> void: add_theme_stylebox_override("panel", _idle))
		mouse_entered.connect(grab_focus)
		set_value(0)

	func set_value(k: int, tell: bool = false) -> void:
		value = clampi(k, 0, chips.size() - 1)
		for i: int in chips.size():
			var sb: StyleBoxFlat = _on if i == value else _off
			for st: String in ["normal", "hover", "pressed", "focus"]:
				chips[i].add_theme_stylebox_override(st, sb)
			var col: Color = INK if i == value else TEXT
			for c: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
				chips[i].add_theme_color_override(c, col)
		if tell:
			picked.emit(value)

	func _gui_input(e: InputEvent) -> void:
		var step: int = 0
		if e.is_action_pressed("ui_left", true):
			step = -1
		elif e.is_action_pressed("ui_right", true):
			step = 1
		if step != 0:
			accept_event()
			if value + step >= 0 and value + step < chips.size():
				set_value(value + step, true)

	static func _box(col: Color, left: int) -> StyleBoxFlat:
		var sb: StyleBoxFlat = StyleBoxFlat.new()
		sb.bg_color = col
		sb.border_color = GOLD
		sb.border_width_left = left
		sb.set_corner_radius_all(6)
		sb.content_margin_left = 14
		sb.content_margin_right = 10
		sb.content_margin_top = 7
		sb.content_margin_bottom = 7
		return sb

	static func _chip(col: Color) -> StyleBoxFlat:
		var sb: StyleBoxFlat = StyleBoxFlat.new()
		sb.bg_color = col
		sb.set_corner_radius_all(5)
		sb.content_margin_left = 12
		sb.content_margin_right = 12
		sb.content_margin_top = 5
		sb.content_margin_bottom = 5
		return sb


func setup(owner_arena: Node) -> void:
	arena = owner_arena
	layer = 20
	visible = false
	_font_bold = SystemFont.new()
	_font_bold.font_names = PackedStringArray(["Bahnschrift", "Segoe UI", "Arial"])
	_font_bold.font_weight = 700
	_font = SystemFont.new()
	_font.font_names = PackedStringArray(["Segoe UI", "Arial"])
	add_pad_buttons()
	_build()


## Godot's built-in "ui_accept" / "ui_cancel" only have Enter / Space / Escape: no controller
## button. Moving around the menu works on a pad (D-pad / stick are mapped), but select and back
## did nothing. This adds the bottom face button (A on Xbox, Cross on PlayStation) to select and
## the right one (B / Circle) to back, for every pad. Safe to call more than once.
static func add_pad_buttons() -> void:
	for pair: Array in [["ui_accept", JOY_BUTTON_A], ["ui_cancel", JOY_BUTTON_B]]:
		var action: String = pair[0]
		var button: int = pair[1]
		var has: bool = false
		for ev: InputEvent in InputMap.action_get_events(action):
			if ev is InputEventJoypadButton and (ev as InputEventJoypadButton).button_index == button:
				has = true
		if not has:
			var e: InputEventJoypadButton = InputEventJoypadButton.new()
			e.button_index = button as JoyButton
			e.device = -1 # any controller
			InputMap.action_add_event(action, e)


# --------------------------------------------------------------------------- open / close

func open(p: String) -> void:
	visible = true
	sync_from_arena()
	_show(p)


func close() -> void:
	var f: Control = get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	if f != null and _root.is_ancestor_of(f):
		f.release_focus()
	visible = false
	page = ""


## Copy the arena's current choices onto the rows (they can also be changed in the fight HUD).
func sync_from_arena() -> void:
	_row_mode.set_value(1 if arena.p1_cpu else 0)
	_row_level.set_value(arena.ai_level)
	for i: int in 2:
		_row_weight[i].set_value(arena.weight_classes[i])
	_row_camera.set_value(arena.cam_mode)
	_row_motion.set_value(1 if arena.reduced_motion else 0)
	_row_full.set_value(1 if fullscreen else 0)
	_row_fps.set_value(1 if arena.show_fps else 0)
	_name_weights()


func _show(p: String) -> void:
	page = p
	for k: String in _pages:
		(_pages[k] as Control).visible = k == p
	_title.text = "PAUSED" if p == "pause" else "TERRIBLE FIGHTER"
	_subtitle.visible = p == "home"
	_heading.text = String(PAGE_TITLES[p])
	_heading.visible = _heading.text != ""
	_desc.text = ""
	(_first[p] as Control).grab_focus()
	if not bool(arena.reduced_motion):
		var c: Control = _pages[p]
		c.modulate.a = 0.0
		create_tween().tween_property(c, "modulate:a", 1.0, 0.18)


func _back() -> void:
	match page:
		"play":
			_show("home")
		"settings":
			_show(_settings_from)
		"pause":
			arena.resume_from_menu()


func _input(e: InputEvent) -> void:
	if arena == null:
		return
	if not visible:
		# Esc during a fight opens the pause menu (P / Start still toggle pause in the arena).
		if e is InputEventKey and e.pressed and not e.echo and e.physical_keycode == KEY_ESCAPE:
			arena.set_paused(true)
			get_viewport().set_input_as_handled()
		return
	if e is InputEventKey and not e.echo and _wasd.has(e.physical_keycode):
		var a: InputEventAction = InputEventAction.new()
		a.action = String(_wasd[e.physical_keycode])
		a.pressed = e.pressed
		Input.parse_input_event(a)
		get_viewport().set_input_as_handled()
		return
	if e.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_back()


# --------------------------------------------------------------------------- actions

func _on_mode(k: int) -> void:
	arena.set_cpu_vs_cpu(k == 1)
	_name_weights()
	_changed()


func _name_weights() -> void:
	var cpu: bool = _row_mode.value == 1
	_row_weight[0].name_label.text = "Red corner weight" if cpu else "Your weight class"
	_row_weight[1].name_label.text = "Blue corner weight" if cpu else "Opponent weight class"


func _on_fullscreen(k: int) -> void:
	fullscreen = k == 1
	_apply_fullscreen()
	_changed()


func _apply_fullscreen() -> void:
	if DisplayServer.get_name() == "headless":
		return
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if fullscreen
		else DisplayServer.WINDOW_MODE_WINDOWED)


func _changed() -> void:
	if persist:
		save_settings()


func save_settings() -> void:
	var cf: ConfigFile = ConfigFile.new()
	cf.set_value("fight", "ai_level", int(arena.ai_level))
	cf.set_value("fight", "cpu_vs_cpu", bool(arena.p1_cpu))
	cf.set_value("fight", "weight_p1", int(arena.weight_classes[0]))
	cf.set_value("fight", "weight_p2", int(arena.weight_classes[1]))
	cf.set_value("video", "camera", int(arena.cam_mode))
	cf.set_value("video", "reduced_motion", bool(arena.reduced_motion))
	cf.set_value("video", "fullscreen", fullscreen)
	cf.set_value("video", "show_fps", bool(arena.show_fps))
	cf.save(SETTINGS_PATH)


## Read the saved choices and hand them to the arena. Anything missing or out of range is ignored.
func load_settings() -> void:
	var cf: ConfigFile = ConfigFile.new()
	if cf.load(SETTINGS_PATH) != OK:
		return
	var lvl: int = int(cf.get_value("fight", "ai_level", arena.ai_level))
	if lvl >= 0 and lvl < DummyAI.LEVEL_NAMES.size():
		arena._set_ai_level(lvl)
	arena.set_cpu_vs_cpu(bool(cf.get_value("fight", "cpu_vs_cpu", false)))
	for i: int in 2:
		var w: int = int(cf.get_value("fight", "weight_p%d" % (i + 1), arena.weight_classes[i]))
		if w >= 0 and w < Cfg.WEIGHT_NAMES.size():
			arena._set_weight(i, w)
	var cam: int = int(cf.get_value("video", "camera", arena.cam_mode))
	if cam >= 0 and cam < arena.CAM_NAMES.size():
		arena.set_camera_mode(cam)
	arena.reduced_motion = bool(cf.get_value("video", "reduced_motion", false))
	arena.set_fps_shown(bool(cf.get_value("video", "show_fps", true)))
	fullscreen = bool(cf.get_value("video", "fullscreen", false))
	if fullscreen:
		_apply_fullscreen()


# --------------------------------------------------------------------------- building

func _build() -> void:
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_root)

	# Dark on the left where the text sits, clearing to the right so the cage shows through.
	var grad: Gradient = Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.45, 0.75])
	# Kept light on purpose: the gym and both fighters must stay clearly visible. The text gets its
	# contrast from drop shadows and the dark button plates instead of from a heavy tint.
	grad.colors = PackedColorArray([Color(0.025, 0.03, 0.055, 0.62), Color(0.025, 0.03, 0.055, 0.22),
		Color(0.025, 0.03, 0.055, 0.0)])
	var tex: GradientTexture2D = GradientTexture2D.new()
	tex.gradient = grad
	tex.width = 256
	tex.height = 4
	var back: TextureRect = TextureRect.new()
	back.texture = tex
	back.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	back.stretch_mode = TextureRect.STRETCH_SCALE
	back.set_anchors_preset(Control.PRESET_FULL_RECT)
	back.mouse_filter = Control.MOUSE_FILTER_STOP # clicks never reach the fight HUD underneath
	_root.add_child(back)

	var col: VBoxContainer = VBoxContainer.new()
	col.anchor_top = 0.0
	col.anchor_bottom = 1.0
	col.offset_left = 72
	col.offset_right = 72 + 640
	col.offset_top = 92 # fixed, so the title never jumps between pages
	col.offset_bottom = -64
	col.add_theme_constant_override("separation", 4)
	_root.add_child(col)

	var bar: ColorRect = ColorRect.new()
	bar.color = GOLD
	bar.custom_minimum_size = Vector2(64, 5)
	bar.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	col.add_child(bar)
	_title = _text("TERRIBLE FIGHTER", 58, Color.WHITE, _font_bold)
	col.add_child(_title)
	_subtitle = _text("Stand-up striking  -  work in progress", 16, DIM, _font)
	col.add_child(_subtitle)
	col.add_child(_gap(22))
	_heading = _text("", 15, GOLD, _font_bold)
	col.add_child(_heading)
	col.add_child(_gap(4))

	_build_home(col)
	_build_play(col)
	_build_settings(col)
	_build_pause(col)

	col.add_child(_gap(10))
	_desc = _text("", 15, DIM, _font)
	_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_desc.custom_minimum_size = Vector2(600, 46)
	col.add_child(_desc)

	_hint = _text("Arrows / stick: move      Enter / A: select      Esc / B: back", 13, DIM, _font)
	_hint.anchor_top = 1.0
	_hint.anchor_bottom = 1.0
	_hint.offset_left = 72
	_hint.offset_top = -40
	_hint.offset_bottom = -16
	_root.add_child(_hint)
	var ver: Label = _text(BuildInfo.VERSION, 13, DIM, _font)
	ver.anchor_left = 1.0
	ver.anchor_right = 1.0
	ver.anchor_top = 1.0
	ver.anchor_bottom = 1.0
	ver.offset_left = -220
	ver.offset_right = -20
	ver.offset_top = -40
	ver.offset_bottom = -16
	ver.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_root.add_child(ver)
	# The updater's status line (the fight HUD that normally shows it is hidden under the menu).
	_update = _text("", 13, DIM, _font)
	_update.anchor_left = 1.0
	_update.anchor_right = 1.0
	_update.anchor_top = 1.0
	_update.anchor_bottom = 1.0
	_update.offset_left = -640
	_update.offset_right = -20
	_update.offset_top = -62
	_update.offset_bottom = -40
	_update.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_root.add_child(_update)


func _process(_delta: float) -> void:
	if visible and arena != null and arena._update_label != null:
		_update.text = arena._update_label.text
	if visible and _hint != null:
		var h: String = hint_text()
		if _hint.text != h:
			_hint.text = h


## The select / back prompt, named for the device in use (InputDevice: 0 keyboard, 1 Xbox, 2 PlayStation).
func hint_text() -> String:
	var dev: Node = arena.get("_input_dev") if arena != null else null
	match int(dev.get("kind")) if dev != null else 0:
		2:
			return "D-pad / stick: move      Cross: select      Circle: back"
		1:
			return "D-pad / stick: move      A: select      B: back"
	return "Arrows / WASD: move      Enter: select      Esc: back"


func _page(parent: Control, p: String) -> VBoxContainer:
	var v: VBoxContainer = VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	v.visible = false
	parent.add_child(v)
	_pages[p] = v
	return v


func _build_home(parent: Control) -> void:
	var v: VBoxContainer = _page(parent, "home")
	var play: Button = _button("PLAY", "Set up a fight and step into the cage.", func() -> void: _show("play"), true)
	v.add_child(play)
	v.add_child(_button("SETTINGS", "Camera, motion and display options.", _open_settings.bind("home")))
	v.add_child(_button("QUIT", "Close the game.", func() -> void: get_tree().quit()))
	_first["home"] = play


func _build_play(parent: Control) -> void:
	var v: VBoxContainer = _page(parent, "play")
	_row_mode = _row("Mode", ["You vs CPU", "CPU vs CPU"],
		"You vs CPU: you are the red fighter. A second controller can press Start mid-fight to join as player 2.")
	_row_mode.picked.connect(_on_mode)
	v.add_child(_row_mode)
	_row_level = _row("Difficulty", DummyAI.LEVEL_NAMES, LEVEL_BLURBS[0])
	_row_level.picked.connect(func(k: int) -> void:
		arena._set_ai_level(k)
		_desc.text = LEVEL_BLURBS[k]
		_changed())
	_row_level.focus_entered.connect(func() -> void: _desc.text = LEVEL_BLURBS[_row_level.value])
	v.add_child(_row_level)
	for i: int in 2:
		var r: OptionRow = _row("Weight class", Cfg.WEIGHT_NAMES, WEIGHT_BLURB)
		r.picked.connect(func(k: int) -> void:
			arena._set_weight(i, k)
			_changed())
		v.add_child(r)
		_row_weight.append(r)
	v.add_child(_gap(8))
	var fight: Button = _button("FIGHT", "Start the fight with these choices.", func() -> void: arena.start_fight(), true)
	v.add_child(fight)
	v.add_child(_button("BACK", "Return to the main menu.", _back))
	_first["play"] = fight


func _build_settings(parent: Control) -> void:
	var v: VBoxContainer = _page(parent, "settings")
	_row_camera = _row("Camera", ["Side", "Behind"],
		"Side: TV-style view of both fighters. Behind: over your fighter's shoulder. C or right-stick click switches mid-fight.")
	_row_camera.picked.connect(func(k: int) -> void:
		arena.set_camera_mode(k)
		_changed())
	v.add_child(_row_camera)
	_row_motion = _row("Reduced motion", ["Off", "On"], "Tones down camera kicks and zooms on big hits.")
	_row_motion.picked.connect(func(k: int) -> void:
		arena.reduced_motion = k == 1
		_changed())
	v.add_child(_row_motion)
	_row_full = _row("Fullscreen", ["Off", "On"], "Fill the whole screen, or play in a window.")
	_row_full.picked.connect(_on_fullscreen)
	v.add_child(_row_full)
	_row_fps = _row("FPS counter", ["Off", "On"], "Frames per second, small, in the bottom right corner. F3 switches it mid-fight.")
	_row_fps.picked.connect(func(k: int) -> void:
		arena.set_fps_shown(k == 1)
		_changed())
	v.add_child(_row_fps)
	var snd: HBoxContainer = HBoxContainer.new()
	snd.add_child(_gap_w(14))
	var snd_name: Label = _text("Sound", 17, Color(TEXT, 0.6), _font_bold)
	snd_name.custom_minimum_size = Vector2(206, 34)
	snd_name.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	snd.add_child(snd_name)
	snd.add_child(_text("Off for now (not in this build yet)", 15, Color(DIM, 0.85), _font))
	v.add_child(snd)
	v.add_child(_gap(8))
	v.add_child(_button("BACK", "Your choices are saved automatically.", _back))
	_first["settings"] = _row_camera


func _build_pause(parent: Control) -> void:
	var v: VBoxContainer = _page(parent, "pause")
	var resume: Button = _button("RESUME", "Back to the fight.", func() -> void: arena.resume_from_menu(), true)
	v.add_child(resume)
	v.add_child(_button("RESTART FIGHT", "Start this fight again from round 1.", func() -> void:
		arena._restart()
		arena.resume_from_menu()))
	v.add_child(_button("SETTINGS", "Camera, motion and display options.", _open_settings.bind("pause")))
	v.add_child(_button("MAIN MENU", "Leave this fight and go back to the main menu.", func() -> void: arena.open_menu()))
	_first["pause"] = resume


func _open_settings(from: String) -> void:
	_settings_from = from
	_show("settings")


func _row(text: String, names: Array, blurb: String) -> OptionRow:
	var r: OptionRow = OptionRow.new()
	r.build(text, names, _font_bold, 200)
	r.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	r.focus_entered.connect(func() -> void: _desc.text = blurb)
	return r


## Big left-aligned menu button. Gold when it has focus (keyboard, pad or mouse hover).
func _button(text: String, blurb: String, action: Callable, primary: bool = false) -> Button:
	var b: Button = Button.new()
	b.text = text
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.custom_minimum_size = Vector2(340, 54 if primary else 46)
	b.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.add_theme_font_override("font", _font_bold)
	b.add_theme_font_size_override("font_size", 26 if primary else 20)
	var idle: StyleBoxFlat = _button_box(Color(0.03, 0.04, 0.07, 0.72 if primary else 0.55))
	var lit: StyleBoxFlat = _button_box(GOLD)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	var paint: Callable = func(on: bool) -> void:
		for st: String in ["normal", "hover", "pressed"]:
			b.add_theme_stylebox_override(st, lit if on else idle)
		for c: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
			b.add_theme_color_override(c, INK if on else TEXT)
	paint.call(false)
	b.focus_entered.connect(func() -> void:
		paint.call(true)
		_desc.text = blurb)
	b.focus_exited.connect(func() -> void: paint.call(false))
	b.mouse_entered.connect(b.grab_focus)
	b.pressed.connect(action)
	return b


static func _button_box(col: Color) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = col
	sb.set_corner_radius_all(8)
	sb.content_margin_left = 22
	sb.content_margin_right = 22
	return sb


func _text(text: String, size: int, col: Color, font: Font) -> Label:
	var l: Label = Label.new()
	l.text = text
	l.add_theme_font_override("font", font)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.75))
	l.add_theme_constant_override("shadow_offset_x", 1)
	l.add_theme_constant_override("shadow_offset_y", 2)
	l.add_theme_constant_override("shadow_outline_size", 3 if size < 30 else 6)
	return l


static func _gap_w(w: float) -> Control:
	var c: Control = Control.new()
	c.custom_minimum_size = Vector2(w, 0)
	return c


static func _gap(h: float) -> Control:
	var c: Control = Control.new()
	c.custom_minimum_size = Vector2(0, h)
	return c
