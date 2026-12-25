## The menus: one overlay drawn over the arena (the gym and the fighters stay visible behind it).
## Presentation only. It never touches the sim: every choice goes through the arena's own setters
## (_set_ai_level, _set_weight, set_cpu_vs_cpu, set_camera_mode ...). The look comes from UiKit.
##
## Pages: "home", "play" (fight setup: both corners and the tale of the tape), "settings", "controls",
## "pause" (with the fight's numbers so far) and "options" (the fight's own settings, from the pause menu).
## Works with mouse, keyboard (arrows or WASD, Enter, Esc) and controller (stick / D-pad, A, B).
## Choices are saved to user://settings.cfg when `persist` is on (never in the headless tests).
extends CanvasLayer

const Cfg := preload("res://sim/FightConfig.gd")
const DummyAI := preload("res://sim/DummyAI.gd")
const BuildInfo := preload("res://updater/BuildInfo.gd")
const UiKit := preload("res://world/UiKit.gd")
const UiMeter := preload("res://world/UiMeter.gd")
const FightStats := preload("res://world/FightStats.gd")
const ControlsView := preload("res://world/ControlsView.gd")
const ButtonGlyph := preload("res://world/ButtonGlyph.gd")

const SETTINGS_PATH: String = "user://settings.cfg"
const LEFT: float = 64.0      # the margin everything lines up on
const FOOT: float = 42.0      # the strip along the bottom
const SETUP_W: float = 460.0
const PAGE_TITLES: Dictionary = {"play": "FIGHT SETUP", "settings": "SETTINGS", "controls": "CONTROLS",
	"pause": "PAUSED", "options": "FIGHT OPTIONS"}
const LEVEL_BLURBS: Array[String] = [
	"Amateur: slow to react and easy to read. A good place to learn the controls.",
	"Prospect: defends a little and punishes the biggest mistakes.",
	"Contender: a fair fight. Blocks, counters and manages its stamina.",
	"Ranked: sharp defense and quick counters. Mistakes cost you.",
	"Champion: the best the CPU has. Bring a plan.",
]
const WEIGHT_BLURB: String = "Heavier fighters hit harder and are tougher to push around. Lighter fighters move faster."
# How dark it gets: x = the left side, y = everywhere, z = the bottom.
const SHADES: Dictionary = {"home": Vector3(0.86, 0.1, 0.5), "play": Vector3(0.0, 0.24, 0.75), "pause": Vector3(0.7, 0.5, 0.3),
	"controls": Vector3(0.3, 0.84, 0.2)}
const SHADE_ELSE: Vector3 = Vector3(0.55, 0.62, 0.3)
const SHADE_CODE: String = "shader_type canvas_item;
uniform vec3 shade = vec3(0.8, 0.1, 0.5);
void fragment() {
	float left = shade.x * (1.0 - smoothstep(0.08, 0.62, UV.x));
	float low = shade.z * smoothstep(0.6, 1.0, UV.y);
	float edge = 0.35 * smoothstep(0.55, 1.15, length((UV - 0.5) * vec2(1.5, 1.3)));
	float a = 1.0 - (1.0 - left) * (1.0 - low) * (1.0 - edge) * (1.0 - shade.y);
	float grain = fract(sin(dot(floor(FRAGCOORD.xy), vec2(12.9898, 78.233))) * 43758.5453);
	COLOR = vec4(vec3(0.02, 0.022, 0.028) + grain * 0.022, a);
}"

var arena: Node
var persist: bool = false
var page: String = ""
var fullscreen: bool = false

var _root: Control
var _shade: ShaderMaterial
var _brand: Label
var _title: Label
var _slash: Control
var _desc: Label
var _hints: HBoxContainer
var _hints_for: int = -1
var _update: Label
var _pages: Dictionary = {}       # name -> Control
var _first: Dictionary = {}       # name -> Control focused when the page opens
var _back_to: Dictionary = {"play": "home", "settings": "home", "controls": "home", "options": "pause"}
var _rows: Dictionary = {}        # what it sets -> every row that sets it ("level" is on two pages)
var _cards: Array[Dictionary] = [] # setup: the two corner cards
var _tape: Array[Array] = []       # setup: [red meter, red number, blue meter, blue number] per line
var _pause_stats: VBoxContainer
var _controls: ControlsView
var _page_tw: Tween
var _items: Array[UiKit.MenuItem] = []
var _wasd: Dictionary = {KEY_W: "ui_up", KEY_S: "ui_down", KEY_A: "ui_left", KEY_D: "ui_right"}

func setup(owner_arena: Node) -> void:
	arena = owner_arena
	layer = 20
	visible = false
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


## Copy the arena's current choices onto the rows (they can also be changed with the fight's own keys).
func sync_from_arena() -> void:
	_set_rows("mode", 1 if arena.p1_cpu else 0)
	_set_rows("level", arena.ai_level)
	_set_rows("weight0", arena.weight_classes[0])
	_set_rows("weight1", arena.weight_classes[1])
	_set_rows("dummy", [1, 2, 0][arena.ai_mode])
	_set_rows("camera", arena.cam_mode)
	_set_rows("motion", 1 if arena.reduced_motion else 0)
	_set_rows("full", 1 if fullscreen else 0)
	_set_rows("fps", 1 if arena.show_fps else 0)
	_set_rows("health", 0 if arena._hud.as_figure else 1)
	_set_rows("buttons", arena.SCHEME_ORDER.find(arena._scheme))
	for it: UiKit.MenuItem in _items:
		it.still = arena.reduced_motion
	_refresh_setup()


func _set_rows(what: String, k: int) -> void:
	for r: UiKit.OptionRow in _rows.get(what, []):
		r.set_value(k)


func _show(p: String) -> void:
	page = p
	for k: String in _pages:
		(_pages[k] as Control).visible = k == p
	arena.show_corners(p == "play")
	_brand.visible = p != "home"
	_title.text = String(PAGE_TITLES.get(p, ""))
	_slash.visible = p != "home"
	_shade.set_shader_parameter("shade", SHADES.get(p, SHADE_ELSE))
	# The help line: beside the lists, or in the middle under the fight setup.
	_desc.text = ""
	_desc.anchor_left = 0.5 if p == "play" else 0.0
	_desc.anchor_right = _desc.anchor_left
	_desc.offset_left = -SETUP_W * 0.5 if p == "play" else LEFT
	_desc.offset_right = _desc.offset_left + (SETUP_W if p == "play" else 620.0)
	_desc.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER if p == "play" else HORIZONTAL_ALIGNMENT_LEFT
	if p == "pause":
		_fill_pause()
	(_first[p] as Control).grab_focus()
	# The page can be used at once; it only slides the last bit into place.
	if _page_tw != null:
		_page_tw.kill()
	var c: Control = _pages[p]
	c.modulate.a = 1.0
	c.position.x = 0.0
	if not bool(arena.reduced_motion):
		c.modulate.a = 0.0
		c.position.x = -18.0
		_page_tw = create_tween().set_parallel(true).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
		_page_tw.tween_property(c, "modulate:a", 1.0, 0.14)
		_page_tw.tween_property(c, "position:x", 0.0, 0.16)


func _open(p: String, from: String) -> void:
	_back_to[p] = from
	_show(p)


func _back() -> void:
	if page == "pause":
		arena.resume_from_menu()
	elif _back_to.has(page):
		_show(_back_to[page])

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

## What a row does when its value changes. `what` is the same name _rows files it under.
func _pick(k: int, what: String) -> void:
	match what:
		"mode":
			arena.set_cpu_vs_cpu(k == 1)
			_set_rows("dummy", [1, 2, 0][arena.ai_mode])
		"level":
			arena._set_ai_level(k)
			_desc.text = LEVEL_BLURBS[k]
		"weight0":
			arena._set_weight(0, k)
		"weight1":
			arena._set_weight(1, k)
		"dummy":
			arena.ai_mode = [DummyAI.MODE_SPAR, DummyAI.MODE_IDLE, DummyAI.MODE_BLOCK][k]
		"camera":
			arena.set_camera_mode(k)
		"motion":
			arena.reduced_motion = k == 1
			for it: UiKit.MenuItem in _items:
				it.still = k == 1
		"full":
			_on_fullscreen(k)
		"fps":
			arena.set_fps_shown(k == 1)
		"health":
			arena._hud.set_figure(k == 0)
		"page":
			_controls.fill(k)
		"buttons":
			arena._set_scheme(arena.SCHEME_ORDER[k])
	for r: UiKit.OptionRow in _rows[what]:
		if r.value != k:
			r.set_value(k)
	_refresh_setup()
	if not what in ["page", "buttons", "dummy"]:
		_changed()

func _on_fullscreen(k: int) -> void:
	fullscreen = k == 1
	_apply_fullscreen()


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
	cf.set_value("video", "body_figure", bool(arena._hud.as_figure))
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
	arena._hud.set_figure(bool(cf.get_value("video", "body_figure", true)))
	fullscreen = bool(cf.get_value("video", "fullscreen", false))
	if fullscreen:
		_apply_fullscreen()


# --------------------------------------------------------------------------- building

func _build() -> void:
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_root)
	var back: ColorRect = ColorRect.new()
	_shade = ShaderMaterial.new()
	_shade.shader = Shader.new()
	_shade.shader.code = SHADE_CODE
	back.material = _shade
	back.set_anchors_preset(Control.PRESET_FULL_RECT)
	back.mouse_filter = Control.MOUSE_FILTER_STOP # clicks never reach what is underneath
	_root.add_child(back)

	_brand = UiKit.text("TERRIBLE FIGHTER", 18, UiKit.GOLD)
	_brand.position = Vector2(LEFT + 22, 28)
	_root.add_child(_brand)
	_title = UiKit.text("", 50, UiKit.TEXT)
	_title.position = Vector2(LEFT + 22, 42)
	_root.add_child(_title)
	_slash = Control.new()
	_slash.position = Vector2(LEFT - 8, 32)
	_slash.size = Vector2(26, 62)
	_slash.draw.connect(func() -> void: _slash.draw_colored_polygon(UiKit.slab(Rect2(0, 0, 26, 62), false, 16), UiKit.GOLD))
	_root.add_child(_slash)

	_build_home()
	_build_play()
	_build_settings()
	_build_controls()
	_build_pause()
	_build_options()

	_desc = UiKit.text("", 16, UiKit.TEXT, UiKit.BODY)
	_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_desc.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	_desc.anchor_top = 1.0
	_desc.anchor_bottom = 1.0
	_desc.offset_top = -FOOT - 54
	_desc.offset_bottom = -FOOT - 10
	_root.add_child(_desc)
	_build_foot()


## The strip along the bottom: which buttons do what, the updater's line and the version.
func _build_foot() -> void:
	var foot: PanelContainer = PanelContainer.new()
	foot.add_theme_stylebox_override("panel", UiKit.plate(UiKit.PLATE_SOLID, LEFT, 0))
	foot.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	foot.offset_top = -FOOT
	_root.add_child(foot)
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 24)
	foot.add_child(row)
	_hints = HBoxContainer.new()
	_hints.add_theme_constant_override("separation", 8)
	row.add_child(_hints)
	_update = UiKit.text("", 14, UiKit.DIM, UiKit.BODY, false)
	_update.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_update.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_update.clip_text = true
	row.add_child(_update)
	row.add_child(UiKit.text(BuildInfo.VERSION, 14, UiKit.DIM, UiKit.BODY, false))


func _process(_delta: float) -> void:
	if not visible or arena == null:
		return
	if arena._update_label != null and _update.text != arena._update_label.text:
		_update.text = arena._update_label.text
	if _device() != _hints_for:
		_fill_hints()


## The device in use (InputDevice: 0 keyboard, 1 Xbox, 2 PlayStation).
func _device() -> int:
	var dev: Node = arena.get("_input_dev") if arena != null else null
	return int(dev.get("kind")) if dev != null else 0


## The select / back prompt in words; the strip at the bottom shows the same with button icons.
func hint_text() -> String:
	var out: Array[String] = []
	for h: Array in _hint_list():
		out.append("%s: %s" % [h[0], h[1]])
	return "      ".join(out)


func _hint_list() -> Array:
	match _device():
		2:
			return [["D-pad", "move"], ["Cross", "select"], ["Circle", "back"]]
		1:
			return [["D-pad", "move"], ["A", "select"], ["B", "back"]]
	return [["Arrows", "move"], ["Enter", "select"], ["Esc", "back"]]


func _fill_hints() -> void:
	_hints_for = _device()
	for c: Node in _hints.get_children():
		c.queue_free()
	for h: Array in _hint_list():
		_hints.add_child(ButtonGlyph.make(h[0], [ButtonGlyph.STYLE_KEY, ButtonGlyph.STYLE_XBOX_FACE, ButtonGlyph.STYLE_PS_FACE][_hints_for] \
			if h[0] != "D-pad" else ButtonGlyph.STYLE_PILL, 14))
		_hints.add_child(UiKit.text(h[1], 15, UiKit.TEXT, UiKit.BODY, false))
		_hints.add_child(UiKit.gap(8, 0))


# --------------------------------------------------------------------------- pages

func _page(p: String) -> Control:
	var c: Control = Control.new()
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.visible = false
	_root.add_child(c)
	_pages[p] = c
	return c


## A column of a page: `x` from the left edge, or centred when x < 0.
func _column(parent: Control, x: float, top: float, width: float, separation: int = 4) -> VBoxContainer:
	var v: VBoxContainer = VBoxContainer.new()
	v.add_theme_constant_override("separation", separation)
	v.anchor_left = 0.5 if x < 0.0 else 0.0
	v.anchor_right = v.anchor_left
	v.offset_left = -width * 0.5 if x < 0.0 else x
	v.offset_right = v.offset_left + width
	v.offset_top = top
	parent.add_child(v)
	return v


func _build_home() -> void:
	var p: Control = _page("home")
	var name_box: Control = Control.new()
	name_box.position = Vector2(LEFT, 66)
	name_box.draw.connect(func() -> void:
		name_box.draw_colored_polygon(UiKit.slab(Rect2(-2, 168, 300, 7)), UiKit.GOLD))
	p.add_child(name_box)
	for k: int in 2:
		var l: Label = UiKit.text(["TERRIBLE", "FIGHTER"][k], 88, UiKit.TEXT)
		l.position = Vector2(-4, k * 74 - 14)
		name_box.add_child(l)
	var v: VBoxContainer = _column(p, LEFT, 278, 330, 2)
	_first["home"] = _item(v, "PLAY", "Set up a fight and step into the cage.", _show.bind("play"), 38)
	_item(v, "SETTINGS", "Camera, motion and display options.", _open.bind("settings", "home"))
	_item(v, "CONTROLS", "Every strike, block and counter, with the buttons for your controller.", _open.bind("controls", "home"))
	_item(v, "QUIT", "Close the game.", func() -> void: get_tree().quit())


## Both corners stand either side; what they fight as is set in the middle.
func _build_play() -> void:
	var p: Control = _page("play")
	var plate: PanelContainer = PanelContainer.new()
	plate.add_theme_stylebox_override("panel", UiKit.plate(UiKit.PLATE_SOLID, 14, 14))
	plate.anchor_left = 0.5
	plate.anchor_right = 0.5
	plate.offset_left = -SETUP_W * 0.5 - 14
	plate.offset_right = SETUP_W * 0.5 + 14
	plate.offset_top = 104
	p.add_child(plate)
	var v: VBoxContainer = VBoxContainer.new()
	v.add_theme_constant_override("separation", 5)
	plate.add_child(v)
	_row(v, "mode", "Mode", ["You vs CPU", "CPU vs CPU"],
		"You vs CPU: you are the red corner. A second controller can press Start mid-fight to join as player 2.")
	_row(v, "level", "CPU level", DummyAI.LEVEL_NAMES, "")
	_row(v, "weight0", "Red corner weight", Cfg.WEIGHT_NAMES, WEIGHT_BLURB)
	_row(v, "weight1", "Blue corner weight", Cfg.WEIGHT_NAMES, WEIGHT_BLURB)
	v.add_child(UiKit.gap(0, 2))
	v.add_child(FightStats.corner_header("TALE OF THE TAPE", SETUP_W, ["RED", "BLUE"]))
	for what: String in ["SPEED", "POWER", "SIZE"]:
		var h: HBoxContainer = HBoxContainer.new()
		h.add_theme_constant_override("separation", 8)
		var line: Array = []
		for k: int in 5: # number, bar, what, bar, number
			var c: Control
			if k == 1 or k == 3:
				c = UiMeter.make(UiKit.CORNERS_LIGHT[k / 2], false, k == 1) # (both grow outward from the middle)
				c.show_loss = false
				c.custom_minimum_size = Vector2(118, 9)
				c.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			else:
				var l: Label = UiKit.text(what if k == 2 else "", 16, UiKit.DIM if k == 2 else UiKit.TEXT, UiKit.HEAD, false)
				l.custom_minimum_size = Vector2(84 if k == 2 else 54, 22)
				l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
				c = l
			h.add_child(c)
			line.append(c)
		v.add_child(h)
		_tape.append(line)
	v.add_child(UiKit.gap(0, 4))
	_first["play"] = _item(v, "FIGHT", "Start the fight with these choices.", func() -> void: arena.start_fight(), 32, SETUP_W, true)
	_item(v, "BACK", "Return to the main menu.", _back, 20, SETUP_W, true)
	for i: int in 2:
		var card: VBoxContainer = VBoxContainer.new()
		card.add_theme_constant_override("separation", 0)
		card.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT if i == 1 else Control.PRESET_BOTTOM_LEFT)
		card.offset_left = -40 - 230 if i == 1 else 40
		card.offset_right = card.offset_left + 230
		card.offset_top = -FOOT - 112
		p.add_child(card)
		var d: Dictionary = {}
		for r: Array in [["corner", 17], ["who", 38], ["weight", 18]]:
			var l: Label = UiKit.text("", r[1], UiKit.TEXT, UiKit.HEAD, r[0] != "corner")
			l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT if i == 1 else HORIZONTAL_ALIGNMENT_LEFT
			card.add_child(l)
			d[r[0]] = l
		(d["corner"] as Label).text = UiKit.CORNER_NAMES[i]
		(d["corner"] as Label).add_theme_stylebox_override("normal", UiKit.plate(UiKit.CORNERS[i], 10, 2))
		_cards.append(d)


## The cards and the tape follow the choices.
func _refresh_setup() -> void:
	if _cards.is_empty():
		return
	for i: int in 2:
		var w: int = arena.weight_classes[i]
		(_cards[i]["who"] as Label).text = "CPU" if not arena.is_human(i) else ("YOU" if i == 0 else "PLAYER 2")
		(_cards[i]["weight"] as Label).text = ("%sWEIGHT" % Cfg.WEIGHT_NAMES[w]).to_upper() \
			+ ("" if arena.is_human(i) else "   " + DummyAI.LEVEL_NAMES[arena.ai_level].to_upper())
		for k: int in 3:
			var pm: int = [Cfg.WEIGHT_SPEED, Cfg.WEIGHT_POWER, Cfg.WEIGHT_VALUES][k][w]
			(_tape[k][0 if i == 0 else 4] as Label).text = "%d%%" % roundi(pm / 10.0)
			_tape[k][1 if i == 0 else 3].put((pm - 750.0) / 500.0) # (75 to 125%: the real differences are small)


func _build_settings() -> void:
	var v: VBoxContainer = _column(_page("settings"), LEFT, 124, 560, 6)
	_first["settings"] = _row(v, "camera", "Camera", ["Side", "Behind"],
		"Side: TV-style view of both fighters. Behind: over your fighter's shoulder. C or right-stick click switches mid-fight.", 560)
	_row(v, "health", "Body, legs and guard", ["Body figure", "Bars"],
		"In the fight: a figure whose parts fill and change colour (his arms are his guard), or three small bars.", 560)
	_row(v, "motion", "Reduced motion", ["Off", "On"], "Tones down camera kicks, zooms on big hits and menu movement.", 560)
	_row(v, "full", "Fullscreen", ["Off", "On"], "Fill the whole screen, or play in a window.", 560)
	_row(v, "fps", "FPS counter", ["Off", "On"], "Frames per second, small, in the bottom right corner. F3 switches it mid-fight.", 560)
	v.add_child(UiKit.gap(0, 4))
	_item(v, "BACK", "Your choices are saved automatically.", _back, 24, 200)
	v.add_child(UiKit.gap(0, 4))
	v.add_child(UiKit.text("Sound is not in this build yet.", 15, UiKit.DIM, UiKit.BODY))


func _build_controls() -> void:
	var p: Control = _page("controls")
	var v: VBoxContainer = _column(p, LEFT, 108, 900, 5)
	var top: HBoxContainer = HBoxContainer.new()
	top.add_theme_constant_override("separation", 14)
	v.add_child(top)
	_first["controls"] = _row(top, "page", "Page", ControlsView.PAGE_NAMES, "", 400, 270)
	var second: UiKit.OptionRow = _row(top, "buttons", "Buttons", arena.SCHEME_NAMES, "", 400, 230)
	# (Side by side, and left / right change the value: up / down go from one to the other.)
	var first: Control = _first["controls"]
	for pair: Array in [[first, second], [second, first]]:
		pair[0].focus_neighbor_top = pair[0].get_path_to(pair[1])
		pair[0].focus_neighbor_bottom = pair[0].get_path_to(pair[1])
	v.add_child(UiKit.gap(0, 4))
	_controls = ControlsView.new()
	_controls.setup(arena)
	v.add_child(_controls)


func _build_pause() -> void:
	var p: Control = _page("pause")
	var v: VBoxContainer = _column(p, LEFT, 130, 330, 2)
	_first["pause"] = _item(v, "RESUME", "Back to the fight.", func() -> void: arena.resume_from_menu(), 36)
	_item(v, "RESTART FIGHT", "Start this fight again from round 1.", func() -> void:
		arena._restart()
		arena.resume_from_menu())
	_item(v, "FIGHT OPTIONS", "CPU level, weights, who fights, or a practice dummy. Changes count right away.", _open.bind("options", "pause"))
	_item(v, "CONTROLS", "Every strike, block and counter, with the buttons for your controller.", _open.bind("controls", "pause"))
	_item(v, "SETTINGS", "Camera, motion and display options.", _open.bind("settings", "pause"))
	_item(v, "MAIN MENU", "Leave this fight and go back to the main menu.", func() -> void: arena.open_menu())
	var plate: PanelContainer = PanelContainer.new()
	plate.add_theme_stylebox_override("panel", UiKit.plate(UiKit.PLATE_SOLID, 20, 16))
	plate.anchor_left = 1.0
	plate.anchor_right = 1.0
	plate.offset_right = -LEFT
	plate.offset_left = -LEFT - 480
	plate.offset_top = 130
	p.add_child(plate)
	_pause_stats = VBoxContainer.new()
	_pause_stats.add_theme_constant_override("separation", 8)
	plate.add_child(_pause_stats)


## The fight so far, for the pause menu.
func _fill_pause() -> void:
	for c: Node in _pause_stats.get_children():
		c.queue_free()
	var st: Object = arena.sim.state
	_pause_stats.add_child(FightStats.corner_header("ROUND %d OF %d" % [st.round, Cfg.ROUNDS], 440))
	_pause_stats.add_child(FightStats.table(st, FightStats.FULL, 440))


func _build_options() -> void:
	var v: VBoxContainer = _column(_page("options"), LEFT, 124, 560, 6)
	_first["options"] = _row(v, "level", "CPU level", DummyAI.LEVEL_NAMES, "", 560)
	_row(v, "mode", "Mode", ["You vs CPU", "CPU vs CPU"], "Hand the red corner to the CPU, or take it back.", 560)
	_row(v, "dummy", "Blue corner", ["Fights", "Stands still", "Blocks"], "Fights: a real opponent. The other two are a dummy to practice on.", 560)
	_row(v, "weight0", "Red corner weight", Cfg.WEIGHT_NAMES, WEIGHT_BLURB, 560)
	_row(v, "weight1", "Blue corner weight", Cfg.WEIGHT_NAMES, WEIGHT_BLURB, 560)
	v.add_child(UiKit.gap(0, 4))
	_item(v, "BACK", "Back to the pause menu.", _back, 24, 200)


# --------------------------------------------------------------------------- pieces

func _row(parent: Control, what: String, words: String, choices: Array, blurb: String, width: float = SETUP_W, value_w: float = 200.0) -> UiKit.OptionRow:
	var r: UiKit.OptionRow = UiKit.OptionRow.new()
	r.build(words, choices, width, value_w)
	r.focus_entered.connect(func() -> void: _desc.text = LEVEL_BLURBS[r.value] if what == "level" else blurb)
	r.picked.connect(_pick.bind(what))
	parent.add_child(r)
	if not _rows.has(what):
		_rows[what] = []
	_rows[what].append(r)
	return r


func _item(parent: Control, words: String, blurb: String, action: Callable, size: int = 28, width: float = 330.0, centered: bool = false) -> UiKit.MenuItem:
	var b: UiKit.MenuItem = UiKit.MenuItem.new()
	b.build(words, size, width, centered)
	b.focus_entered.connect(func() -> void: _desc.text = blurb)
	b.pressed.connect(action)
	parent.add_child(b)
	_items.append(b)
	return b
