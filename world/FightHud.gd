## Everything on screen during a fight: a corner panel each side (who he is, knockdowns this round, head and stamina
## bars, a body figure or three more bars (Settings) for body, legs and guard, what is wrong with him), the clock, short callouts under it, the big
## announcements (round, knockdown, knockout) and the card between rounds.
## Only reads the fight; the arena (DebugArena) builds it, calls refresh() every frame and tick() every sim tick.
extends Control

const Cfg := preload("res://sim/FightConfig.gd")
const CombatMath := preload("res://sim/CombatMath.gd")
const DummyAI := preload("res://sim/DummyAI.gd")
const FightState := preload("res://sim/FightState.gd")
const FighterState := preload("res://sim/FighterState.gd")
const BodyFigure := preload("res://world/BodyFigure.gd")
const CutMap := preload("res://world/CutMap.gd")
const FightStats := preload("res://world/FightStats.gd")
const UiKit := preload("res://world/UiKit.gd")
const UiMeter := preload("res://world/UiMeter.gd")

const W: float = 348.0       # a corner panel
const STRIP: float = 27.0    # its coloured name strip
const PANEL_H: float = 70.0
const FIG_W: float = 82.0     # the body figure hangs under the outer end of the panel...
const FIG_H: float = 132.0
const BARS_H: float = 90.0    # ...or the panel is this high, with a row of three small bars
const MARGIN: Vector2 = Vector2(24, 18)
const CARD_W: float = 400.0
const CARD_OFF_FRAMES: int = 40 # the round card is gone this long before the next round

var arena: Node
var sides: Array[Dictionary] = []
var as_figure: bool = true # how body, legs and guard are shown (set_figure)
var clock_label: Label
var message_label: Label
var _strip_label: Label
var _callout: PanelContainer
var _callout_bar: ColorRect
var _sub_label: Label
var _callout_left: int = 0
var _banner: Control
var _banner_text: Label
var _banner_sub: Label
var _banner_left: int = 0
var _banner_tw: Tween
var _card: PanelContainer
var _card_box: VBoxContainer
var _card_round: int = 0


func setup(owner_arena: Node) -> void:
	arena = owner_arena
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT) # (already in the tree: anchors alone would keep its size at 0)
	for i: int in 2:
		_build_side(i)
	_build_clock()
	_build_callout()
	_build_banner()
	_build_card()
	set_figure(as_figure)


## Body, legs and guard as the body figure, or as three small bars.
func set_figure(on: bool) -> void:
	as_figure = on
	for i: int in 2:
		var s: Dictionary = sides[i]
		var x: float = FIG_W + 6.0 if on else 10.0 # (what hangs under the panel goes beside the figure)
		var h: float = PANEL_H if on else BARS_H
		var w: float = W - x - (4.0 if on else 24.0)
		for c: Control in [s["status"], s["cuts"]]:
			c.size.x = w
			c.position = Vector2(W - x - w if i == 1 else x, h + (2.0 if c == s["status"] else 32.0))
		s["figure"].visible = on
		for k: String in ["Body", "Legs", "Guard"]:
			s[k].visible = not on
			s[k + "Cap"].visible = not on
		s["box"].custom_minimum_size.y = h
		s["box"].offset_bottom = MARGIN.y + h
		s["box"].queue_redraw()


# --------------------------------------------------------------------------- building

func _build_side(i: int) -> void:
	var m: bool = i == 1 # the blue corner is the mirror image
	var box: Control = Control.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.custom_minimum_size = Vector2(W, PANEL_H)
	box.anchor_left = 1.0 if m else 0.0
	box.anchor_right = box.anchor_left
	box.offset_left = -MARGIN.x - W if m else MARGIN.x
	box.offset_right = box.offset_left + W
	box.offset_top = MARGIN.y
	box.offset_bottom = MARGIN.y + PANEL_H
	add_child(box)
	var s: Dictionary = {"box": box, "kds": -1}
	box.draw.connect(_draw_side.bind(i))
	var put: Callable = func(c: Control, x: float, y: float, w: float, h: float) -> void:
		c.position = Vector2(W - x - w if m else x, y)
		c.size = Vector2(w, h)
		box.add_child(c)
	var words: Callable = func(t: String, size: int, col: Color, outer: bool) -> Label:
		var l: Label = UiKit.text(t, size, col, UiKit.HEAD, false)
		l.clip_text = true # (it keeps the width it is given: grown, the mirrored side drifts)
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT if outer == m else HORIZONTAL_ALIGNMENT_LEFT
		return l
	s["name"] = words.call(UiKit.CORNER_NAMES[i], 19, UiKit.TEXT, true)
	put.call(s["name"], 12, 0, 130, STRIP)
	s["who"] = words.call("", 15, Color(1, 1, 1, 0.85), false)
	put.call(s["who"], 130, 0, 146, STRIP)
	# [key, x, y, caption width, bar x, bar y, bar width, bar height, colour, health ramp]
	for r: Array in [["Head", 10, 31, 62, 72, 34, 264, 13, UiKit.TEXT, true], ["Stamina", 10, 49, 62, 72, 53, 264, 8, UiKit.GOLD, false],
			["Body", 10, 66, 36, 46, 72, 62, 7, UiKit.TEXT, true], ["Legs", 120, 66, 33, 154, 72, 62, 7, UiKit.TEXT, true],
			["Guard", 228, 66, 44, 272, 72, 64, 7, UiKit.STEEL, false]]:
		var cap: Label = words.call(String(r[0]).to_upper(), 14, UiKit.TEXT, true)
		put.call(cap, r[1], r[2], r[3], 19)
		s[r[0] + "Cap"] = cap
		var bar: Control = UiMeter.make(r[8], r[9], m)
		bar.show_loss = r[0] != "Stamina" and r[0] != "Guard"
		put.call(bar, r[4], r[5], r[6], r[7])
		s[r[0]] = bar
	var figure: BodyFigure = BodyFigure.new()
	put.call(figure, 4, PANEL_H + 2, BodyFigure.FIGURE.x, BodyFigure.FIGURE.y)
	s["figure"] = figure
	var status: Label = UiKit.text("", 17, UiKit.WARN)
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT if m else HORIZONTAL_ALIGNMENT_LEFT
	put.call(status, 0, 0, 100, 22) # (set_figure says where)
	s["status"] = status
	var cuts: CutMap = CutMap.new()
	cuts.make_prompt = arena._prompt
	cuts.alignment = BoxContainer.ALIGNMENT_END if m else BoxContainer.ALIGNMENT_BEGIN
	put.call(cuts, 0, 0, 100, 0)
	s["cuts"] = cuts
	sides.append(s)


func _draw_side(i: int) -> void:
	var box: Control = sides[i]["box"]
	var m: bool = i == 1
	box.draw_rect(Rect2(0, STRIP, W, (PANEL_H if as_figure else BARS_H) - STRIP), UiKit.PLATE)
	if as_figure:
		box.draw_rect(Rect2(W - FIG_W if m else 0.0, PANEL_H, FIG_W, FIG_H), Color(UiKit.PLATE, 0.6))
	box.draw_rect(Rect2(0, 0, W, STRIP), UiKit.CORNERS[i])
	# Knockdowns this round: one lit mark each; when all are lit it is over.
	for k: int in Cfg.TKO_KNOCKDOWNS_PER_ROUND:
		var x: float = W - 24.0 - k * 18.0
		var r: Rect2 = Rect2(W - x - 16.0 if m else x, 8, 16, 11)
		box.draw_colored_polygon(UiKit.slab(r, m), UiKit.GOLD if k < int(sides[i]["kds"]) else Color(0, 0, 0, 0.45))


func _build_clock() -> void:
	var box: VBoxContainer = VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", 0)
	box.anchor_left = 0.5
	box.anchor_right = 0.5
	box.offset_left = -66
	box.offset_right = 66
	box.offset_top = MARGIN.y
	add_child(box)
	clock_label = UiKit.text("1:30", 36, UiKit.TEXT, UiKit.HEAD, false)
	clock_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	clock_label.add_theme_stylebox_override("normal", UiKit.plate(UiKit.PLATE, 4, 0))
	box.add_child(clock_label)
	_strip_label = UiKit.text("", 15, UiKit.INK, UiKit.HEAD, false)
	_strip_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_strip_label.add_theme_stylebox_override("normal", UiKit.plate(UiKit.GOLD, 4, 1))
	box.add_child(_strip_label)


func _build_callout() -> void:
	_callout = PanelContainer.new()
	_callout.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_callout.add_theme_stylebox_override("panel", UiKit.plate(UiKit.PLATE, 0, 0))
	_callout.anchor_left = 0.5
	_callout.anchor_right = 0.5
	_callout.offset_top = 96
	_callout.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_callout.visible = false
	add_child(_callout)
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	_callout.add_child(row)
	_callout_bar = ColorRect.new()
	_callout_bar.custom_minimum_size = Vector2(5, 0)
	row.add_child(_callout_bar)
	var col: VBoxContainer = VBoxContainer.new()
	col.add_theme_constant_override("separation", -4)
	row.add_child(col)
	message_label = UiKit.text("", 21, UiKit.TEXT, UiKit.HEAD, false)
	message_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(message_label)
	_sub_label = UiKit.text("", 15, UiKit.DIM, UiKit.HEAD, false)
	_sub_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(_sub_label)
	row.add_child(UiKit.gap(1, 0))


## Low on the screen, over the canvas: higher up it covered their heads just when there was something to see.
func _build_banner() -> void:
	_banner = Control.new()
	_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner.anchor_right = 1.0
	_banner.anchor_top = 1.0
	_banner.anchor_bottom = 1.0
	_banner.offset_top = -138
	_banner.offset_bottom = -34
	_banner.visible = false
	_banner.draw.connect(func() -> void:
		var r: Rect2 = Rect2(_banner.size.x * 0.5 - 290, 0, 580, _banner.size.y)
		_banner.draw_colored_polygon(UiKit.slab(r), UiKit.PLATE_SOLID)
		_banner.draw_colored_polygon(UiKit.slab(Rect2(r.position.x - 14, r.end.y - 5, 580, 5)), _banner.get_meta("col", UiKit.GOLD)))
	add_child(_banner)
	_banner_text = UiKit.text("", 60, UiKit.TEXT, UiKit.HEAD, false)
	_banner_sub = UiKit.text("", 19, UiKit.DIM, UiKit.HEAD, false)
	for l: Label in [_banner_text, _banner_sub]:
		l.anchor_right = 1.0
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_banner.add_child(l)


func _build_card() -> void:
	_card = PanelContainer.new()
	_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card.add_theme_stylebox_override("panel", UiKit.plate(UiKit.PLATE_SOLID, 0, 0))
	_card.anchor_left = 0.5
	_card.anchor_right = 0.5
	_card.offset_top = 150
	_card.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_card.visible = false
	add_child(_card)
	_card_box = VBoxContainer.new()
	_card_box.add_theme_constant_override("separation", 6)
	_card.add_child(_card_box)


# --------------------------------------------------------------------------- messages

## A short line under the clock. A second line (after "\n") is smaller. "" clears it.
func callout(words: String, col: Color, frames: int) -> void:
	_callout_left = frames if words != "" else 0
	_callout.visible = words != ""
	message_label.text = words.get_slice("\n", 0)
	_sub_label.text = words.get_slice("\n", 1) if words.contains("\n") else ""
	_sub_label.visible = _sub_label.text != ""
	_callout_bar.color = col
	_callout.size = Vector2.ZERO # (a container never shrinks by itself)


## The big one: a round starting, a knockdown, the end.
func announce(words: String, sub: String, col: Color, frames: int) -> void:
	callout("", col, 0)
	_banner_left = frames
	_banner.visible = true
	_banner.set_meta("col", col)
	_banner_text.text = words
	_banner_sub.text = sub
	_banner_text.position.y = 6.0 if sub != "" else 12.0
	_banner_sub.position.y = 72.0
	_banner.queue_redraw()
	if _banner_tw != null:
		_banner_tw.kill()
	_banner.modulate.a = 1.0
	if not arena.reduced_motion and is_inside_tree():
		_banner.modulate.a = 0.0
		_banner_tw = create_tween()
		_banner_tw.tween_property(_banner, "modulate:a", 1.0, 0.08)


func clear_messages() -> void:
	callout("", UiKit.TEXT, 0)
	_banner_left = 0
	_banner.visible = false


## One sim tick: how long messages stay is counted in fight time, so a pause holds them.
func tick() -> void:
	if _callout_left > 0:
		_callout_left -= 1
		if _callout_left == 0:
			callout("", UiKit.TEXT, 0)
	if _banner_left > 0:
		_banner_left -= 1
		if _banner_left == 0:
			_banner.visible = false


## The card between rounds: this round's numbers and how each judge scored it.
func show_round(st: FightState, round_no: int, scores: Array) -> void:
	_card_round = round_no
	for c: Node in _card_box.get_children():
		c.queue_free()
	_card_box.add_child(FightStats.corner_header("ROUND %d" % round_no, CARD_W))
	_card_box.add_child(FightStats.table(st, FightStats.SHORT, CARD_W, round_no))
	var row: HBoxContainer = HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 22)
	row.add_child(UiKit.text("JUDGES", 15, UiKit.DIM, UiKit.HEAD, false))
	for sc: Array in scores:
		row.add_child(FightStats._score(int(sc[0]), int(sc[1]), 19))
	_card_box.add_child(row)
	_card_box.add_child(UiKit.gap(0, 2))


func new_fight() -> void:
	_card_round = 0
	_card.visible = false


# --------------------------------------------------------------------------- every frame

func refresh(delta: float) -> void:
	var st: FightState = arena.sim.state
	_refresh_clock(st)
	_card.visible = _card_round == st.round and st.winner == -1 and (st.break_walk > 0 or st.break_frames_left > CARD_OFF_FRAMES)
	for i: int in 2:
		var f: FighterState = arena.sim.fighter(i)
		var s: Dictionary = sides[i]
		s["Head"].put(float(f.hp_head) / Cfg.MAX_HP_HEAD, float(f.cap_head) / Cfg.MAX_HP_HEAD, delta)
		s["Stamina"].put(float(f.stamina) / Cfg.MAX_STAMINA, float(f.max_stamina) / Cfg.MAX_STAMINA, delta)
		var has: Array[float] = [float(f.hp_head) / Cfg.MAX_HP_HEAD, float(f.hp_body) / Cfg.MAX_HP_BODY, float(f.hp_legs) / Cfg.MAX_HP_LEGS, float(f.guard) / Cfg.MAX_GUARD]
		var can: Array[float] = [float(f.cap_head) / Cfg.MAX_HP_HEAD, float(f.cap_body) / Cfg.MAX_HP_BODY, float(f.cap_legs) / Cfg.MAX_HP_LEGS, 1.0]
		(s["figure"] as BodyFigure).put(has, can, f.guard_broken > 0, delta)
		for k: int in 3:
			var part: String = ["Body", "Legs", "Guard"][k]
			s[part].put(has[k + 1], can[k + 1] if k < 2 else 0.0, delta)
			var a: float = 0.45 if has[k + 1] >= 0.97 else 1.0 # nothing wrong there: it steps back
			s[part].modulate.a = a
			s[part + "Cap"].modulate.a = a
		if int(s["kds"]) != f.round_knockdowns:
			s["kds"] = f.round_knockdowns
			s["box"].queue_redraw()
		_set_text(s["who"], who(i))
		var bad: Array = condition(f)
		_set_text(s["status"], bad[0])
		UiKit.paint(s["status"], bad[1])
		var cuts: CutMap = s["cuts"]
		# In the corner: hands pick the eyebrows, kicks the cheeks (Cuts.focus_from).
		cuts.prompts.assign(["K", "J", "L", "I"] if arena._scheme == arena.SCHEME_KEYS else ["A", "X", "B", "Y"])
		cuts.update(f, st.break_frames_left > 0, arena.is_human(i))


func _refresh_clock(st: FightState) -> void:
	var secs: int = (st.round_frames_left + Cfg.TICK_RATE - 1) / Cfg.TICK_RATE
	var strip: String = "ROUND %d OF %d" % [st.round, Cfg.ROUNDS]
	if st.break_walk > 0:
		strip = "END OF ROUND %d" % st.round
	elif st.break_frames_left > 0:
		secs = st.break_frames_left / Cfg.TICK_RATE + 1
		strip = "ROUND %d IN" % (st.round + 1)
	elif st.kd_reset > 0 and st.winner == -1:
		strip = "CLOCK STOPPED"
	_set_text(clock_label, "%d:%02d" % [secs / 60, secs % 60])
	_set_text(_strip_label, strip)


static func _set_text(l: Label, words: String) -> void:
	if l.text != words:
		l.text = words


## Who is in that corner: "PLAYER 1", "CPU  CONTENDER", or a practice dummy.
func who(i: int) -> String:
	if arena.is_human(i):
		return "PLAYER %d" % (i + 1)
	if i == 1 and arena.ai_mode != DummyAI.MODE_SPAR:
		return "DUMMY  " + ("STANDS STILL" if arena.ai_mode == DummyAI.MODE_IDLE else "BLOCKS")
	return "CPU  " + DummyAI.LEVEL_NAMES[arena.ai_level].to_upper()


## What is wrong with him right now, worst first, at most three things: [text, colour].
static func condition(f: FighterState) -> Array:
	if f.is_ko == 1:
		return ["OUT", UiKit.BAD]
	if f.kd_timer > 0:
		return ["DOWN", UiKit.BAD]
	var bad: Array[String] = []
	if f.slip_timer > 0:
		bad.append("OFF HIS FEET")
	elif f.off_pm() >= 200:
		bad.append("OFF BALANCE")
	elif f.hurt_pm() >= 350:
		bad.append("ROCKED")
	if f.guard_broken > 0:
		bad.append("GUARD BROKEN")
	if f.is_gassed():
		bad.append("GASSED")
	var col: Color = UiKit.BAD if not bad.is_empty() else UiKit.WARN
	var legs: int = 1000 - CombatMath.limp_factor(f.hp_legs)
	if legs >= 50:
		bad.append("LEGS -%d%%" % (legs / 10))
	var body: int = 1000 - CombatMath.body_regen_factor(f.hp_body)
	if body >= 60:
		bad.append("WIND -%d%%" % (body / 10))
	var arms: int = 1000 - CombatMath.arm_fatigue_factor(f.guard)
	if arms >= 30:
		bad.append("ARMS -%d%%" % (arms / 10))
	if bad.is_empty() and f.counter_window > 0:
		return ["COUNTER WINDOW", UiKit.GOLD]
	return ["   ".join(bad.slice(0, 3)), col]
