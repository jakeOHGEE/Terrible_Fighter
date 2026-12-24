## Plain data for one fighter. Every field is an int so the whole fight can be copied,
## hashed and restored exactly (rollback-ready). Add new fields to copy_from() and to_ints().
extends RefCounted

const Cfg := preload("res://sim/FightConfig.gd")
const MoveDB := preload("res://sim/MoveDB.gd")

var pos_x: int = 0
var pos_y: int = 0
var vel_fwd: int = 0           # momentum toward the opponent (1/16 mm per frame)
var vel_side: int = 0          # momentum to the right (1/16 mm per frame)
var weight_class: int = 1      # 0 light, 1 middle, 2 heavy (set before the fight)
var stun: int = 0              # 0..1000 recent-hits meter; lowers balance
var prev_buttons: int = 0

var hp_head: int = Cfg.MAX_HP_HEAD
var hp_body: int = Cfg.MAX_HP_BODY
var hp_legs: int = Cfg.MAX_HP_LEGS
# Recoverable ceiling per zone: health heals back up to these, which drop with permanent damage.
var cap_head: int = Cfg.MAX_HP_HEAD
var cap_body: int = Cfg.MAX_HP_BODY
var cap_legs: int = Cfg.MAX_HP_LEGS
var regen_delay: int = 0       # frames until health starts recovering
var stamina: int = Cfg.MAX_STAMINA
var max_stamina: int = Cfg.MAX_STAMINA
var stamina_delay: int = 0     # frames until stamina starts recovering
var exhausted: int = 0         # frames of being "gassed": strikes are slow and weak
var guard: int = Cfg.MAX_GUARD
var guard_broken: int = 0      # frames left of broken guard
var guard_delay: int = 0       # frames until the guard meter starts recovering
var blocking: int = 0          # 0 none, 1 high guard (head), 2 low guard (body and legs)
var guard_break_age: int = 0   # frames since the guard broke (it stays broken while they're close)
var kd_kind: int = 0           # 0 = down (collapsed), 1 = took a knee (flash knockdown)
var burst_head: int = 0        # recent head damage (decays fast): flash knockdowns
var burst_body: int = 0        # recent body damage

var move_id: int = MoveDB.NONE
var move_frame: int = 0
var move_hit_done: int = 0     # 1 once this move has hit, been blocked, evaded or whiffed
var move_connected: int = 0    # 1 if it hit or was blocked (enables cancels)
var move_slow: int = 0         # 1 = thrown while gassed: slower wind-up, half damage
var move_ticks: int = 0        # sim frames since the move started (move_frame lags it when slow)
var move_momentum: int = 0     # forward momentum when the strike was thrown (1/16 mm per frame)
var still_frames: int = 0      # frames standing (nearly) still, for the planted-feet bonus
var move_planted: int = 0      # 1 if this strike was thrown off planted feet
var move_surge: int = 0        # 1 = momentum teep: a teep thrown walking forward, not planted (steps through it)
var move_moving_pm: int = 0    # how fast he was moving when he threw this punch (0..1000; 0 for kicks)
var move_windup_pm: int = 1000 # wind-up length (per mille): combo flow x gassed
var move_aim_x: int = 0        # where this strike is going: the opponent's head as he saw it
var move_aim_y: int = 0
var move_missed: int = 0       # how head movement beat it: HeadMove.CLEARED / PULLED (0 = it didn't)
var move_power_pm: int = 1000  # punching power left by the slip it was thrown from
var move_flow: int = -1        # MoveDB.FLOW_* if this strike was chained, -1 if thrown fresh
var last_move: int = MoveDB.NONE # previous strike (for combo flow)
var since_move: int = 0        # frames since last_move finished
var move_step: int = 0         # how far this follow-up punch steps in behind the last one (mm, PUNCH_CHAIN_STEP_MM)
var move_gone: int = 0         # how much of this strike's step-in his feet have really made (mm): only walking forward. HeadMove.press is the rest
var chain_len: int = 0         # strikes in the current combination (1 = single shot)
var chain_hits: int = 0        # clean hits landed in the current combination

var hitstun: int = 0           # locked by a clean hit: no controls
var hurt: int = 0              # frames left of fighting impaired after that (only runs once hitstun is over)
var hurt_sev: int = 0          # how badly, 0..1000 (hurt_pm() is what counts right now)
var guard_lag: int = 0         # frames before his hands are back up after it
var combo_taken: int = 0       # clean hits taken in a row without getting out of the lock
var move_hurt: int = 0         # hurt_pm() when he threw the current strike: slower, weaker, less accurate
var blockstun: int = 0
var off_guard: int = 0         # frames left to fire back off the guard that just stopped one (GUARD_ANSWER_FRAMES)
var evade_type: int = 0        # quick slip under way (MoveDB.EVADE_*)
var evade_frame: int = 0
var evade_age: int = 999       # frames since the last quick slip started
var evade_buf: int = 0         # a quick slip pressed too early, waiting...
var evade_buf_frames: int = 0  # ...this many frames
# Head movement (sim/HeadMove.gd), per mille of a full slip: + = his right / forward.
var head_x: int = 0
var head_y: int = 0
var head_px: int = 0           # where it was a frame ago (the rig draws between the two)
var head_py: int = 0
var seen_x: int = 0            # where the opponent has seen it (trails the real one): strikes are aimed there
var seen_y: int = 0
var head_zone: int = 0         # which way it is off the line (MoveDB.EVADE_*)
var slip_habit: Array[int] = [0, 0, 0, 0] # how often lately, per direction (left, right, forward, back)
var counter_sharp: int = 0     # 1 = this counter window comes from a timed quick slip
var counter_window: int = 0

var buffered_move: int = MoveDB.NONE
var buffer_frames: int = 0
var buffered_move2: int = MoveDB.NONE # second queued strike (fast three-button combos)
var buffer_age: int = 0        # frames the front queued strike has waited
var recent_damage: int = 0     # clean damage taken lately (fades over ~10 s)
var kd_damage: int = 0         # recent damage at the moment of the last knockdown
var kd_protect: int = 0        # frames left of post-knockdown protection
var head_regen_delay: int = 0  # head health starts recovering when this reaches 0
var guard_age: int = 999       # frames since the guard was last tapped up (checks / catches)
var arms_low: int = 0          # how far his forearms are down over his ribs, 0 (up) .. 1000 (sim/GuardCover.gd)
var arm_off: Array[int] = [0, 0] # lead, rear: how far a blocked shot knocked that arm off its spot, 0..1000
var move_feint: int = 0        # 1 = he means to pull this strike back: it goes as far as FEINT_SHOW_PERMILLE first
var move_way: int = 0          # how his strike got on against a raised guard (GuardCover.STOPPED ..)
var walk_t: int = 0            # frames he has been walking to a corner or back out of it (0 = he isn't)
var walk_x: int = 0            # ...where to
var walk_y: int = 0
var walk_vx: int = 0           # ...and how he is going right now (1/16 mm per frame)
var walk_vy: int = 0
var check_cd: int = 0          # frames until the next leg check can happen
var caught_leg: int = 0        # frames left with the kicking leg held by the opponent
var caught_age: int = 0        # frames since this kick was caught (0 = it wasn't): his hands drop, then he can guard again
var landed_last: int = 0       # 1 if his current / last strike landed clean (punch -> kick flow)
var stumble: int = 0           # frames left of a stumble on damaged legs
# Off balance (sim/Balance.gd): he is fighting to stay up, not down.
var off_bal: int = 0            # frames until he has it back
var off_total: int = 0          # ...of this many
var off_sev: int = 0            # how badly, 0..1000 (off_pm() is what counts right now)
var off_x: int = 0              # which way it takes him (per mille, in the cage)
var off_y: int = 0
var feint_lock: int = 0        # frames after a feint before he can strike again
var since_feint: int = 999     # frames since the last feint
var ko_stumble: int = 0        # knocked out but still on his feet: frames until he falls (phase 3)
var kneel_timer: int = 0       # frames left on one knee after a body-shot burst (not a knockdown)
var slip_timer: int = 0        # frames left on the canvas after a leg kick swept him (not a knockdown)
var kneel_sweep: int = 0       # 1 if the current kneel is a leg sweep's (not body shots) (phase 4)
var sweep_build: int = 0       # sweep meter: leg kicks taken lately (a sweep needs SWEEP_THRESHOLD)
var sweep_immune: int = 0      # frames on his feet left with no sweep possible after one
var leg_heat: int = 0          # leg kicks HE threw lately (anti-spam: less build, more stamina)

# Facial cuts, one entry per spot (see sim/Cuts.gd: left cheek, left brow, right cheek, right brow).
var cut_sev: Array[int] = [0, 0, 0, 0]   # 0..1000 how open each cut is: what bleeds
var cut_peak: Array[int] = [0, 0, 0, 0]  # the worst each has been (treatment can't undo all of it)
var cut_wear: Array[int] = [0, 0, 0, 0]  # bruising per spot: splits more easily
var cut_taped: Array[int] = [0, 0, 0, 0] # 1 = closed up by the corner
var cut_focus: int = -1        # between rounds: the cut the corner is working on (-1 = none yet: takes the worst)

# Nose and mouth (sim/FaceBlood.gd).
var face_wear: Array[int] = [0, 0]
var face_bleed: Array[int] = [0, 0]

var push_x: int = 0            # remaining knockback (mm)
var push_y: int = 0

var knockdowns: int = 0        # whole fight
var round_knockdowns: int = 0  # this round (3 = TKO)
var kd_timer: int = 0
var fall_t: int = 0            # frames of his fall left: his head and chest can still be got at (Cfg.FALL_*)
var fall_total: int = 0        # ...of this many
var kd_chip: Array[int] = [0, 0] # head, body: what punches took off him on his way down this time (Cfg.KD_CHIP_*)
var react_t: int = 0           # the other one is down: frames until he has taken it in and turns away (Cfg.KD_REACT_*)
var is_ko: int = 0
var damage_dealt: int = 0


func copy_from(o: Object) -> void:
	pos_x = o.pos_x; pos_y = o.pos_y; prev_buttons = o.prev_buttons
	vel_fwd = o.vel_fwd; vel_side = o.vel_side; move_momentum = o.move_momentum
	weight_class = o.weight_class; stun = o.stun
	hp_head = o.hp_head; hp_body = o.hp_body; hp_legs = o.hp_legs
	cap_head = o.cap_head; cap_body = o.cap_body; cap_legs = o.cap_legs
	regen_delay = o.regen_delay
	stamina = o.stamina; max_stamina = o.max_stamina; stamina_delay = o.stamina_delay; exhausted = o.exhausted
	guard = o.guard; guard_broken = o.guard_broken; guard_delay = o.guard_delay; blocking = o.blocking
	move_id = o.move_id; move_frame = o.move_frame
	move_hit_done = o.move_hit_done; move_connected = o.move_connected
	move_slow = o.move_slow; move_ticks = o.move_ticks
	move_windup_pm = o.move_windup_pm; move_flow = o.move_flow; last_move = o.last_move
	since_move = o.since_move; move_step = o.move_step; move_gone = o.move_gone; chain_len = o.chain_len; chain_hits = o.chain_hits
	guard_break_age = o.guard_break_age; evade_age = o.evade_age
	evade_buf = o.evade_buf; evade_buf_frames = o.evade_buf_frames
	head_x = o.head_x; head_y = o.head_y; head_px = o.head_px; head_py = o.head_py; seen_x = o.seen_x; seen_y = o.seen_y; head_zone = o.head_zone
	slip_habit = o.slip_habit.duplicate(); counter_sharp = o.counter_sharp
	move_aim_x = o.move_aim_x; move_aim_y = o.move_aim_y
	move_missed = o.move_missed; move_power_pm = o.move_power_pm
	kd_kind = o.kd_kind; burst_head = o.burst_head; burst_body = o.burst_body
	recent_damage = o.recent_damage; kd_damage = o.kd_damage; kd_protect = o.kd_protect
	head_regen_delay = o.head_regen_delay
	arms_low = o.arms_low; arm_off = o.arm_off.duplicate(); move_way = o.move_way; walk_t = o.walk_t; walk_x = o.walk_x; walk_y = o.walk_y
	walk_vx = o.walk_vx; walk_vy = o.walk_vy
	fall_t = o.fall_t; fall_total = o.fall_total; kd_chip = o.kd_chip.duplicate(); react_t = o.react_t
	face_wear = o.face_wear.duplicate(); face_bleed = o.face_bleed.duplicate()
	guard_age = o.guard_age; check_cd = o.check_cd; caught_leg = o.caught_leg; caught_age = o.caught_age; slip_timer = o.slip_timer
	kneel_timer = o.kneel_timer
	ko_stumble = o.ko_stumble
	kneel_sweep = o.kneel_sweep; sweep_build = o.sweep_build; sweep_immune = o.sweep_immune; leg_heat = o.leg_heat
	move_feint = o.move_feint; feint_lock = o.feint_lock; since_feint = o.since_feint; stumble = o.stumble
	landed_last = o.landed_last
	off_bal = o.off_bal; off_total = o.off_total; off_sev = o.off_sev; off_x = o.off_x; off_y = o.off_y
	buffered_move2 = o.buffered_move2; buffer_age = o.buffer_age; still_frames = o.still_frames; move_planted = o.move_planted
	move_moving_pm = o.move_moving_pm; move_surge = o.move_surge
	hitstun = o.hitstun; blockstun = o.blockstun; off_guard = o.off_guard
	hurt = o.hurt; hurt_sev = o.hurt_sev; guard_lag = o.guard_lag; combo_taken = o.combo_taken; move_hurt = o.move_hurt
	evade_type = o.evade_type; evade_frame = o.evade_frame; counter_window = o.counter_window
	buffered_move = o.buffered_move; buffer_frames = o.buffer_frames
	push_x = o.push_x; push_y = o.push_y
	knockdowns = o.knockdowns; round_knockdowns = o.round_knockdowns; kd_timer = o.kd_timer; is_ko = o.is_ko
	damage_dealt = o.damage_dealt
	# Copies, never shared: a saved state must not change when the live fight goes on.
	cut_sev = o.cut_sev.duplicate(); cut_peak = o.cut_peak.duplicate()
	cut_wear = o.cut_wear.duplicate(); cut_taped = o.cut_taped.duplicate()
	cut_focus = o.cut_focus


func to_ints() -> PackedInt64Array:
	var out: PackedInt64Array = PackedInt64Array([
		pos_x, pos_y, prev_buttons, hp_head, hp_body, hp_legs, stamina, max_stamina,
		guard, guard_broken, blocking, move_id, move_frame, move_hit_done, move_connected,
		hitstun, blockstun, evade_type, evade_frame, counter_window, buffered_move,
		buffer_frames, push_x, push_y, knockdowns, kd_timer, is_ko, damage_dealt,
		cap_head, cap_body, cap_legs, regen_delay, round_knockdowns, stamina_delay, guard_delay, exhausted, move_slow, move_ticks, vel_fwd, vel_side, move_momentum, weight_class, stun,
		move_windup_pm, move_flow, last_move, since_move, chain_len, chain_hits, buffered_move2,
		still_frames, move_planted, guard_break_age, evade_age, evade_buf, evade_buf_frames, kd_kind, burst_head, burst_body, buffer_age,
		recent_damage, kd_damage, kd_protect, head_regen_delay, guard_age, check_cd, caught_leg, caught_age, slip_timer, feint_lock, since_feint, stumble, landed_last,
		move_moving_pm, move_surge, kneel_timer, ko_stumble, kneel_sweep, sweep_build, sweep_immune, leg_heat,
		cut_focus, hurt, hurt_sev, guard_lag, combo_taken, move_hurt,
		head_x, head_y, head_px, head_py, seen_x, seen_y, head_zone, counter_sharp, move_aim_x, move_aim_y, move_missed, move_power_pm,
		arms_low, move_way, walk_t, walk_x, walk_y, move_feint,
		off_bal, off_total, off_sev, off_x, off_y, move_step, move_gone, off_guard,
		walk_vx, walk_vy, fall_t, fall_total, react_t,
	])
	for cuts: Array[int] in [slip_habit, cut_sev, cut_peak, cut_wear, cut_taped, arm_off, face_wear, face_bleed, kd_chip]:
		for v: int in cuts:
			out.append(v)
	return out


## Can act freely (walk, block, start strikes or head movement).
func is_free() -> bool:
	return (move_id == MoveDB.NONE and hitstun == 0 and blockstun == 0
		and kd_timer == 0 and is_ko == 0 and slip_timer == 0 and stumble == 0)


## Share of the legs' health gone, 0..1000.
func leg_damage_pm() -> int:
	return (Cfg.MAX_HP_LEGS - hp_legs) * 1000 / Cfg.MAX_HP_LEGS


func weight() -> int:
	return Cfg.WEIGHT_VALUES[weight_class]


## Out of gas: the tank is empty or the fighter is still recovering from emptying it.
func is_gassed() -> bool:
	return exhausted > 0 or stamina == 0


## How tired, 0 at FATIGUE_LINE_PERMILLE of the tank and above -> 1000 when empty.
func fatigue_pm() -> int:
	var line: int = max_stamina * Cfg.FATIGUE_LINE_PERMILLE / 1000
	if line <= 0 or stamina >= line:
		return 0
	return (line - stamina) * 1000 / line


## How impaired he is by the last hits, 0..1000: full until it starts to wear off at the end.
func hurt_pm() -> int:
	return hurt_sev * mini(hurt, Cfg.HURT_FADE_FRAMES) / Cfg.HURT_FADE_FRAMES


func clear_hurt() -> void:
	hurt = 0
	hurt_sev = 0
	guard_lag = 0
	combo_taken = 0
	clear_balance()


## How far off balance he is right now, 0..1000: it eases off as he gets under himself.
func off_pm() -> int:
	return off_sev * off_bal / maxi(1, off_total)


func clear_balance() -> void:
	off_bal = 0
	off_total = 0
	off_sev = 0
	off_x = 0
	off_y = 0


## His head is off the line right now (which strikes that beats: HeadMove.outcome).
func is_evading_now() -> bool:
	return head_zone != 0
