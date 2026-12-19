## Post-fight screen: result, fight statistics and the three judges' scorecards.
## Presentation only: everything it shows is read from the finished FightState.
extends PanelContainer

const Cfg := preload("res://sim/FightConfig.gd")
const FightState := preload("res://sim/FightState.gd")
const Scoring := preload("res://sim/Scoring.gd")

const P_COLORS: Array[Color] = [Color(1.0, 0.45, 0.45), Color(0.5, 0.65, 1.0)]
const HEAD_COLOR: Color = Color(0.55, 0.75, 1.0)
const TEXT: Color = Color(0.92, 0.92, 0.95)
const DIM: Color = Color(0.65, 0.66, 0.72)

var _hint_row: HBoxContainer


func setup(st: FightState) -> void:
	anchor_left = 0.5
	anchor_right = 0.5
	anchor_top = 0.5
	anchor_bottom = 0.5
	grow_horizontal = Control.GROW_DIRECTION_BOTH
	grow_vertical = Control.GROW_DIRECTION_BOTH
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = Color(0.04, 0.05, 0.09, 0.93)
	sb.border_color = Color(0.95, 0.75, 0.25, 0.8)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(8)
	sb.set_content_margin_all(18)
	add_theme_stylebox_override("panel", sb)

	var box: VBoxContainer = VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	add_child(box)
	box.add_child(_label(_result_text(st), 26, Color(1, 0.88, 0.4), true))
	var sub: String = _subtitle(st)
	if sub != "":
		box.add_child(_label(sub, 15, DIM, true))

	var cols: HBoxContainer = HBoxContainer.new()
	cols.add_theme_constant_override("separation", 34)
	box.add_child(cols)
	cols.add_child(_stats_table(st))
	cols.add_child(_cards_table(st))
	_hint_row = HBoxContainer.new()
	_hint_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_hint_row.add_theme_constant_override("separation", 6)
	box.add_child(_hint_row)
	set_hint(null)


## The rematch prompt, drawn for the device in use (the arena passes the button icon).
func set_hint(button: Control) -> void:
	for c: Node in _hint_row.get_children():
		c.queue_free()
	if button == null:
		_hint_row.add_child(_label("Start / R: rematch", 14, DIM, true))
		return
	_hint_row.add_child(button)
	_hint_row.add_child(_label("rematch", 14, DIM, false))


static func _result_text(st: FightState) -> String:
	var who: String = "DRAW" if st.winner == 2 else "P%d WINS" % (st.winner + 1)
	match st.result:
		FightState.RESULT_KO:
			return "%s  -  KNOCKOUT" % who
		FightState.RESULT_TKO:
			return "%s  -  TKO (3 knockdowns)" % who
		FightState.RESULT_DECISION:
			return "%s  -  %s" % [who, Scoring.DEC_NAMES[st.decision]]
	return who


static func _subtitle(st: FightState) -> String:
	if st.result == FightState.RESULT_KO or st.result == FightState.RESULT_TKO:
		var t: int = (Cfg.ROUND_FRAMES - st.round_frames_left) / Cfg.TICK_RATE
		return "Round %d, %d:%02d" % [st.round, t / 60, t % 60]
	var parts: Array[String] = []
	for j: int in Scoring.JUDGES:
		parts.append("%d-%d" % [Scoring.judge_total(st.cards, j, 0, st.rounds_scored),
			Scoring.judge_total(st.cards, j, 1, st.rounds_scored)])
	return "Scorecards (P1-P2): " + ",  ".join(parts)


func _stats_table(st: FightState) -> Control:
	var v: VBoxContainer = VBoxContainer.new()
	v.add_child(_label("FIGHT STATS", 15, HEAD_COLOR))
	var g: GridContainer = GridContainer.new()
	g.columns = 3
	g.add_theme_constant_override("h_separation", 18)
	g.add_theme_constant_override("v_separation", 3)
	v.add_child(g)
	g.add_child(_label("", 14, DIM))
	g.add_child(_label("P1", 15, P_COLORS[0]))
	g.add_child(_label("P2", 15, P_COLORS[1]))
	var last: int = st.round
	var rows: Array = [
		["Strikes landed", func(i: int) -> String: return _ratio(st, i, Scoring.LANDED, Scoring.THROWN, last)],
		["Significant", func(i: int) -> String: return _ratio(st, i, Scoring.SIG_LANDED, Scoring.SIG_THROWN, last)],
		["Head / body / legs", func(i: int) -> String: return "%d / %d / %d" % [
			_t(st, i, Scoring.HEAD, last), _t(st, i, Scoring.BODY, last), _t(st, i, Scoring.LEGS, last)]],
		["Damage dealt", func(i: int) -> String: return str(_t(st, i, Scoring.DAMAGE, last))],
		["Knockdowns", func(i: int) -> String: return str(_t(st, i, Scoring.KD, last))],
		["Blocked / slipped", func(i: int) -> String: return "%d / %d" % [
			_t(st, i, Scoring.BLOCKED, last), _t(st, i, Scoring.EVADED, last)]],
		["Aggression", func(i: int) -> String: return "%d s" % (_t(st, i, Scoring.AGGRESSION, last) / Cfg.TICK_RATE)],
		["Ring control", func(i: int) -> String: return "%d s" % (_t(st, i, Scoring.CONTROL, last) / Cfg.TICK_RATE)],
	]
	for r: Array in rows:
		g.add_child(_label(String(r[0]), 14, DIM))
		var fn: Callable = r[1]
		for i: int in 2:
			g.add_child(_label(fn.call(i), 14, TEXT))
	return v


func _cards_table(st: FightState) -> Control:
	var v: VBoxContainer = VBoxContainer.new()
	v.add_child(_label("SCORECARDS  (P1-P2)", 15, HEAD_COLOR))
	var g: GridContainer = GridContainer.new()
	g.columns = Cfg.ROUNDS + 2
	g.add_theme_constant_override("h_separation", 14)
	g.add_theme_constant_override("v_separation", 3)
	v.add_child(g)
	g.add_child(_label("", 14, DIM))
	for r: int in range(1, Cfg.ROUNDS + 1):
		g.add_child(_label("R%d" % r, 14, DIM))
	g.add_child(_label("Total", 14, DIM))
	for j: int in Scoring.JUDGES:
		g.add_child(_label(Scoring.JUDGE_NAMES[j], 14, TEXT))
		for r: int in range(1, Cfg.ROUNDS + 1):
			if r > st.rounds_scored:
				g.add_child(_label("-", 14, DIM))
				continue
			var a: int = st.cards[Scoring.card_index(j, r, 0)]
			var b: int = st.cards[Scoring.card_index(j, r, 1)]
			var col: Color = P_COLORS[0] if a > b else (P_COLORS[1] if b > a else TEXT)
			g.add_child(_label("%d-%d" % [a, b], 14, col))
		var ta: int = Scoring.judge_total(st.cards, j, 0, st.rounds_scored)
		var tb: int = Scoring.judge_total(st.cards, j, 1, st.rounds_scored)
		var tcol: Color = P_COLORS[0] if ta > tb else (P_COLORS[1] if tb > ta else TEXT)
		g.add_child(_label("%d-%d" % [ta, tb], 15, tcol))
	if st.result != FightState.RESULT_DECISION:
		v.add_child(_label("Cards at the time of the stoppage", 12, DIM))
	return v


static func _t(st: FightState, i: int, stat: int, last: int) -> int:
	return Scoring.total(st.stats, i, stat, last)


static func _ratio(st: FightState, i: int, num: int, den: int, last: int) -> String:
	var a: int = _t(st, i, num, last)
	var b: int = _t(st, i, den, last)
	return "%d of %d  (%d%%)" % [a, b, a * 100 / maxi(1, b)]


static func _label(text: String, size: int, col: Color, center: bool = false) -> Label:
	var l: Label = Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	if center:
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return l
