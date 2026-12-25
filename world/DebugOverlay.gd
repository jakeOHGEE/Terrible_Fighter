## Debug overlay (O shows / hides it): what each fighter's reactions are doing right now, straight from
## the sim, plus what the last KO and sweep rolled. Read-only: it never changes the fight, so it's safe
## to leave on. DebugArena shows it only while the fight HUD is up (not in the menus or with "hide all").
extends CanvasLayer

const Cfg := preload("res://sim/FightConfig.gd")
const FighterState := preload("res://sim/FighterState.gd")
const FightSim := preload("res://sim/FightSim.gd")
const FightState := preload("res://sim/FightState.gd")
const DummyAI := preload("res://sim/DummyAI.gd")
const Reaction := preload("res://sim/Reaction.gd")
const MoveDB := preload("res://sim/MoveDB.gd")
const UiKit := preload("res://world/UiKit.gd")

const FONT_SIZE: int = 13
const LOG_LINES: int = 5 # last knockdowns, sweeps and KOs kept on screen

var _label: Label
var _log: Array[String] = []
var _counts: Dictionary = {} # event name -> how many this fight


func _ready() -> void:
	layer = 5 # over the HUD, under the menus (20)
	visible = false
	var panel: PanelContainer = PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiKit.plate(UiKit.PLATE_SOLID, 12, 8))
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Bottom middle: clear of both HUD columns, the clock and the callouts.
	panel.anchor_left = 0.5
	panel.anchor_right = 0.5
	panel.anchor_top = 1.0
	panel.anchor_bottom = 1.0
	panel.offset_bottom = -10
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	add_child(panel)
	_label = Label.new()
	var mono: SystemFont = SystemFont.new()
	mono.font_names = PackedStringArray(["Consolas", "Menlo", "monospace"])
	_label.add_theme_font_override("font", mono)
	_label.add_theme_font_size_override("font_size", FONT_SIZE)
	panel.add_child(_label)


## New fight: forget the last one.
func reset() -> void:
	_log.clear()
	_counts.clear()


## Every sim event goes through here (also while hidden, so the counts are right when it's opened).
func on_event(e: Dictionary, st: FightState) -> void:
	var line: String = ""
	match String(e["type"]):
		"swept":
			_count("sweep")
			line = "P%d swept: %s%s" % [int(e["fighter"]) + 1, String(e["outcome_name"]), " (kick caught)" if bool(e.get("held", false)) else ""]
		"kneel":
			if bool(e.get("sweep", false)):
				return # the sweep line already says so
			_count("body knee")
			line = "P%d body-shot knee, %.1f s" % [int(e["fighter"]) + 1, float(e["frames"]) / Cfg.TICK_RATE]
		"knockdown":
			_count("knockdown")
			line = "P%d knockdown (%s) %d of %d" % [int(e["fighter"]) + 1,
				"flash, knee" if int(e["kind"]) == 1 else "full", int(e["count"]), Cfg.TKO_KNOCKDOWNS_PER_ROUND]
		"ko":
			var d: int = int(e["delayed"])
			line = "P%d KO, delayed roll (%.1f%% chance): %s" % [int(e["fighter"]) + 1,
				Cfg.KO_STUMBLE_CHANCE_PERMILLE / 10.0,
				"YES, %.1f s on his feet" % (float(d) / Cfg.TICK_RATE) if d > 0 else "no"]
		"tko":
			line = "P%d TKO" % (int(e["fighter"]) + 1)
	if line == "":
		return
	_log.append("R%d %s  %s" % [st.round, _clock(st), line])
	if _log.size() > LOG_LINES:
		_log.pop_front()


## `ai`: the CPU playing each fighter, or null for a person.
func refresh(sim: FightSim, ai: Array) -> void:
	if not visible:
		return
	var cols: Array[Array] = [_fighter_rows(sim, 0, ai[0]), _fighter_rows(sim, 1, ai[1])]
	var out: String = "%-15s %-30s %s\n" % ["DEBUG (O)", "P1", "P2"]
	for k: int in cols[0].size():
		out += "%-15s %-30s %s\n" % [cols[0][k][0], cols[0][k][1], cols[1][k][1]]
	out += "This fight: %d knockdowns, %d body knees, %d sweeps" % [int(_counts.get("knockdown", 0)),
		int(_counts.get("body knee", 0)), int(_counts.get("sweep", 0))]
	for i: int in 2:
		if ai[i] != null:
			out += "\nP%d CPU read: %s" % [i + 1, ai[i].read_text()]
	for l: String in _log:
		out += "\n" + l
	_label.text = out


func _fighter_rows(sim: FightSim, i: int, ai: DummyAI) -> Array:
	var f: FighterState = sim.fighter(i)
	var st: int = Reaction.of(f)
	var left: int = _state_frames(f, st)
	var state: String = Reaction.name_of(st) + ("  %.1f s" % (float(left) / Cfg.TICK_RATE) if left > 0 else "")
	var sweep: String = "%d / %d" % [f.sweep_build, Cfg.SWEEP_THRESHOLD]
	if f.sweep_immune > 0:
		sweep = "immune %.1f s" % (float(f.sweep_immune) / Cfg.TICK_RATE)
	elif f.sweep_build >= Cfg.SWEEP_THRESHOLD:
		sweep += "  READY"
	var mode: String = "player"
	if ai != null:
		mode = ai.mode_text()
	return [
		["State", state],
		["Strike", String(MoveDB.get_move(f.move_id)["name"]) if f.move_id != MoveDB.NONE else "-"],
		["Hurt", "%d%%  hits in a row %d" % [f.hurt_pm() / 10, f.combo_taken if f.hitstun > 0 else 0]],
		["Stamina", "%d%% of %d%%%s" % [f.stamina * 100 / maxi(1, f.max_stamina),
			f.max_stamina * 100 / Cfg.MAX_STAMINA, "  GASSED" if f.is_gassed() else ""]],
		["Sweep meter", sweep],
		["Leg-kick heat", "%.1f kicks" % (float(f.leg_heat) / Cfg.LEG_HEAT_PER_KICK)],
		["Burst head/body", "%d/%d  %d/%d" % [f.burst_head, Cfg.BURST_FLASH_HEAD, f.burst_body, Cfg.BURST_FLASH_BODY]],
		["KO risk", _ko_text(f)],
		["CPU", mode],
	]


## What a clean counter to the head would do now, by the rules in FightSim._apply_hit.
func _ko_text(f: FighterState) -> String:
	if f.is_ko == 1:
		return "out"
	var pm: int = f.hp_head * 1000 / Cfg.MAX_HP_HEAD
	var t: String = "head %d%%" % (pm / 10)
	if f.kd_protect == 0 and pm < Cfg.FLASH_KD_HEAD_PERMILLE:
		t += ", flash KD %d%%" % (Cfg.FLASH_KD_CHANCE_PERMILLE / 10)
	return t


## Frames left of the state he's in (0 = no timer).
static func _state_frames(f: FighterState, st: int) -> int:
	match st:
		Reaction.State.RECOVERING:
			return f.kd_protect
		Reaction.State.HURT:
			return f.hurt
		Reaction.State.OFF_BALANCE:
			return f.off_bal
		Reaction.State.STUMBLING:
			return f.stumble
		Reaction.State.STAGGERED:
			return f.hitstun
		Reaction.State.KNEELING:
			return f.kneel_timer
		Reaction.State.KNEE_DOWN, Reaction.State.RAGDOLLED:
			return maxi(f.kd_timer, f.slip_timer)
		Reaction.State.KO_STUMBLING:
			return f.ko_stumble
	return 0


static func _clock(st: FightState) -> String:
	var secs: int = st.round_frames_left / Cfg.TICK_RATE
	return "%d:%02d" % [secs / 60, secs % 60]


func _count(what: String) -> void:
	_counts[what] = int(_counts.get(what, 0)) + 1
