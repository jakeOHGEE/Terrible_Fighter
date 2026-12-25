## The red | what | blue comparison table and the judges' cards. One place for both, used between rounds,
## in the pause menu and on the results screen. Only reads the fight state.
extends RefCounted

const Cfg := preload("res://sim/FightConfig.gd")
const FightState := preload("res://sim/FightState.gd")
const Scoring := preload("res://sim/Scoring.gd")
const UiKit := preload("res://world/UiKit.gd")

const SHORT: Array[String] = ["Strikes landed", "Power strikes", "Damage dealt", "Knockdowns"]
const FULL: Array[String] = ["Strikes landed", "Power strikes", "Head / body / legs", "Damage dealt", "Knockdowns",
	"Blocked / slipped", "Aggression", "Cage control"]


## [what is shown, what the bar compares] for one fighter. `only_round` 0 = the whole fight.
static func value(st: FightState, i: int, row: String, only_round: int = 0) -> Array:
	var s: Callable = func(stat: int) -> int:
		return st.stats[Scoring.stat_index(i, only_round, stat)] if only_round > 0 else Scoring.total(st.stats, i, stat, st.round)
	match row:
		"Strikes landed":
			return _of(s.call(Scoring.LANDED), s.call(Scoring.THROWN))
		"Power strikes":
			return _of(s.call(Scoring.SIG_LANDED), s.call(Scoring.SIG_THROWN))
		"Head / body / legs":
			return ["%d / %d / %d" % [s.call(Scoring.HEAD), s.call(Scoring.BODY), s.call(Scoring.LEGS)], -1]
		"Damage dealt":
			return [str(s.call(Scoring.DAMAGE)), s.call(Scoring.DAMAGE)]
		"Knockdowns":
			return [str(s.call(Scoring.KD)), s.call(Scoring.KD)]
		"Blocked / slipped":
			return ["%d / %d" % [s.call(Scoring.BLOCKED), s.call(Scoring.EVADED)], -1]
		"Aggression":
			return ["%d s" % (s.call(Scoring.AGGRESSION) / Cfg.TICK_RATE), s.call(Scoring.AGGRESSION)]
		"Cage control":
			return ["%d s" % (s.call(Scoring.CONTROL) / Cfg.TICK_RATE), s.call(Scoring.CONTROL)]
	return ["", -1]


static func _of(a: int, b: int) -> Array:
	return ["%d of %d" % [a, b], a]


## The table: red on the left, blue on the right, the better number of the two lit.
static func table(st: FightState, rows: Array[String], width: float, only_round: int = 0, size: int = 17) -> Control:
	var v: VBoxContainer = VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	for row: String in rows:
		var a: Array = value(st, 0, row, only_round)
		var b: Array = value(st, 1, row, only_round)
		var h: HBoxContainer = HBoxContainer.new()
		h.add_theme_constant_override("separation", 0)
		for k: int in 3:
			var words: String = [String(a[0]), row.to_upper(), String(b[0])][k]
			var better: bool = int(a[1]) > int(b[1]) if k == 0 else int(b[1]) > int(a[1])
			var col: Color = UiKit.DIM if k == 1 else (UiKit.CORNERS_LIGHT[k / 2] if better else UiKit.TEXT)
			var l: Label = UiKit.text(words, size - 3 if k == 1 else size, col, UiKit.HEAD, false)
			l.custom_minimum_size = Vector2(width * (0.36 if k == 1 else 0.32), size + 8)
			l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			h.add_child(l)
		v.add_child(h)
		var line: ColorRect = ColorRect.new()
		line.color = UiKit.LINE
		line.custom_minimum_size = Vector2(width, 1)
		v.add_child(line)
	return v


## Three judges, a column per round and the total.
static func cards(st: FightState, size: int = 16) -> Control:
	var g: GridContainer = GridContainer.new()
	g.columns = Cfg.ROUNDS + 2
	g.add_theme_constant_override("h_separation", 18)
	g.add_theme_constant_override("v_separation", 5)
	g.add_child(UiKit.text("", size, UiKit.DIM))
	for r: int in range(1, Cfg.ROUNDS + 1):
		g.add_child(_cell("R%d" % r, size - 2, UiKit.DIM))
	g.add_child(_cell("TOTAL", size - 2, UiKit.DIM))
	for j: int in Scoring.JUDGES:
		g.add_child(UiKit.text(Scoring.JUDGE_NAMES[j].to_upper(), size, UiKit.TEXT, UiKit.HEAD, false))
		for r: int in range(1, Cfg.ROUNDS + 1):
			if r > st.rounds_scored:
				g.add_child(_cell("-", size, UiKit.DIM))
			else:
				g.add_child(_score(st.cards[Scoring.card_index(j, r, 0)], st.cards[Scoring.card_index(j, r, 1)], size))
		g.add_child(_score(Scoring.judge_total(st.cards, j, 0, st.rounds_scored), Scoring.judge_total(st.cards, j, 1, st.rounds_scored), size + 2))
	return g


static func _score(a: int, b: int, size: int) -> Label:
	return _cell("%d-%d" % [a, b], size, UiKit.CORNERS_LIGHT[0] if a > b else (UiKit.CORNERS_LIGHT[1] if b > a else UiKit.TEXT))


static func _cell(words: String, size: int, col: Color) -> Label:
	var l: Label = UiKit.text(words, size, col, UiKit.HEAD, false)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return l


## "RED CORNER | <title> | BLUE CORNER", each corner on its own colour.
static func corner_header(title: String, width: float, names: Array[String] = UiKit.CORNER_NAMES) -> Control:
	var h: HBoxContainer = HBoxContainer.new()
	h.add_theme_constant_override("separation", 0)
	for k: int in 3:
		var l: Label = UiKit.text([names[0], title, names[1]][k], 17, UiKit.GOLD if k == 1 else UiKit.TEXT, UiKit.HEAD, false)
		l.custom_minimum_size = Vector2(width * (0.36 if k == 1 else 0.32), 28)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		if k != 1:
			l.add_theme_stylebox_override("normal", UiKit.plate(UiKit.CORNERS[k / 2], 6, 0))
		h.add_child(l)
	return h
