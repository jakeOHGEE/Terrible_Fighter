## Sparring AI. Produces one packed input int per frame, like a player's controller.
##
## It READS THE PLAYER: a running, slowly-forgetting model of what the opponent actually does
## (which strikes they throw, which way they slip, how much they block, whether they press
## forward or back off, whether they're throwing a lot) and adapts to it:
##   - jab/cross-heavy players get slipped and countered more
##   - players who slip/duck a lot get the matching punisher (left hook / right hook / uppercut), drawn
##     out with a jab once it's a habit; a head left hanging out there gets found
##   - turtles get guard-breaking hooks and uppercuts, and get hit the moment the guard drops
##   - pressure fighters get teeps, jabs on the back foot and more blocking
##   - runners get cut off and leg-kicked
##   - whiffed strikes get punished in their recovery
##   - gassed, tired or hurt opponents get pressed
## It LOOKS AFTER ITS OWN STAMINA: low on it, it saves energy (backs off, circles, covers up, picks
## cheap shots or real openings) until it has recovered, and never starts a strike it can't pay for.
## It BRAWLS (the better ones on purpose, "nerve" and "brawl" in LEVELS): hit clean, it pulls itself together
## while still locked and fires back, covers up or slips the next one the moment it can; and it throws
## through a shot it sees coming when its own is far enough along to hold (Reaction.strike_hold).
## It stays beatable: reactions have a human delay, only some strikes get a reaction, and it
## sometimes slips the wrong way.
##
## Deterministic: decisions come from its own seeded RNG and the fight state only. It never
## touches the sim's RNG. (The input log, not the AI, is what replays and netcode record.)
extends RefCounted

const Cfg := preload("res://sim/FightConfig.gd")
const MoveDB := preload("res://sim/MoveDB.gd")
const FightInput := preload("res://sim/FightInput.gd")
const FightSim := preload("res://sim/FightSim.gd")
const CombatMath := preload("res://sim/CombatMath.gd")
const Cage := preload("res://sim/Cage.gd")
const SimRng := preload("res://sim/SimRng.gd")
const HeadMove := preload("res://sim/HeadMove.gd")
const Reaction := preload("res://sim/Reaction.gd")
const FighterState := preload("res://sim/FighterState.gd")

const MODE_IDLE: int = 0   # stands still: free target practice
const STRIKE_BITS: int = (FightInput.LEAD | FightInput.REAR | FightInput.KICK_LEAD | FightInput.KICK_REAR
	| FightInput.MOD_HOOK | FightInput.MOD_BODY | FightInput.MOD_CLOSE)
const MODE_BLOCK: int = 1  # holds the guard: test guard breaks and stamina
const MODE_SPAR: int = 2   # fights back and adapts to you
const MODE_COUNT: int = 3
const MODE_NAMES: Array[String] = ["Idle", "Block", "Spar"]

# Difficulty levels (Spar mode). Each number scales one part of how it fights.
#   react: reaction delay in frames (min + random extra)   defense: x block/slip chance
#   wrong: % of slips that go the wrong way (into your punish)
#   punish: x chance to punish your slips/ducks   whiff: % to punish your whiffs
#   counter: % to use its own counter window   pace: x time between its attacks
#   reads: x how quickly it picks up your habits   drop: % chance to abandon a combo midway
const LEVEL_AMATEUR: int = 0
const LEVEL_PROSPECT: int = 1
const LEVEL_CONTENDER: int = 2
const LEVEL_RANKED: int = 3
const LEVEL_CHAMPION: int = 4
const LEVEL_NAMES: Array[String] = ["Amateur", "Prospect", "Contender", "Ranked", "Champion"]
# guard: how often it keeps a high guard when tired, hurt or backing off (per mille of the time)
# shell: how often it covers up between your strikes when you're throwing a lot
# check: % of leg kicks it sees in time and checks; catch: % of body kicks / teeps it tries to catch
# feint: per mille of combos it opens with a feint (pulls the first strike back, then throws it)
# bitten: frames later it is with its next answer after a feint it fell for
# pacing: per mille of its attacks while saving energy that really are cheap ones (else it gets
#   greedy and throws whatever it feels like, as long as it can pay for it)
# nerve: % of clean hits it answers at once (fires back, covers up or slips) instead of losing half a second
# brawl: % of strikes it throws its own through, when it sees that it would hold (or land first)
# headkick: % of good chances for a head kick (he is rattled, or his hands are low) that it goes for
# legsweep: % of the kicks it catches that it answers by kicking the other leg away (else it punches)
# luck: % of the kicks it would catch or check by accident (its guard happens to go up just as they land) that it
#   does; for the others its hands are late
# snap: % of the usual chance to throw into a strike it sees coming, or at a turtle as the guard drops
# swing: how much quicker it attacks when it is ahead (%). 0 = no quicker, so it doesn't run over someone who is hurt
# power: how often it picks a combination with a hook, an uppercut, a knee or a head kick in it (% of the usual)
# sway: how much its head moves by itself in range (% of a full slip; under HEAD_FREE, so it costs nothing)
# flurry: % of its punches that land it follows with one more than it had planned, and how much a hot exchange pulls it in
const LEVELS: Array[Dictionary] = [
	{"flurry": 5, "luck": 0, "snap": 40, "swing": 0, "power": 50,
		"react": 12, "react_rand": 9, "defense": 470, "wrong": 50, "punish": 100, "whiff": 30,
		"counter": 15, "pace": 1600, "reads": 100, "bitten": 16, "drop": 30, "guard": 150, "shell": 0, "check": 0, "catch": 0, "feint": 0, "pacing": 500, "sway": 0, "nerve": 4, "brawl": 1, "headkick": 2, "legsweep": 2},
	{"flurry": 30, "luck": 100, "snap": 100, "swing": 100, "power": 100,
		"react": 9, "react_rand": 6, "defense": 760, "wrong": 38, "punish": 620, "whiff": 82,
		"counter": 58, "pace": 1400, "reads": 425, "bitten": 15, "drop": 25, "guard": 400, "shell": 120, "check": 12, "catch": 5, "feint": 0, "pacing": 650, "sway": 12, "nerve": 25, "brawl": 15, "headkick": 12, "legsweep": 14},
	{"flurry": 45, "luck": 100, "snap": 100, "swing": 100, "power": 100,
		"react": 6, "react_rand": 5, "defense": 1120, "wrong": 28, "punish": 720, "whiff": 86,
		"counter": 74, "pace": 1180, "reads": 650, "bitten": 14, "drop": 14, "guard": 680, "shell": 480, "check": 22, "catch": 10, "feint": 30, "pacing": 800, "sway": 20, "nerve": 42, "brawl": 30, "headkick": 18, "legsweep": 26},
	{"flurry": 58, "luck": 100, "snap": 100, "swing": 100, "power": 100,
		"react": 4, "react_rand": 3, "defense": 1320, "wrong": 14, "punish": 1100, "whiff": 89,
		"counter": 80, "pace": 1065, "reads": 1075, "bitten": 13, "drop": 5, "guard": 850, "shell": 680, "check": 34, "catch": 16, "feint": 70, "pacing": 880, "sway": 25, "nerve": 60, "brawl": 45, "headkick": 24, "legsweep": 38},
	{"flurry": 70, "luck": 100, "snap": 100, "swing": 100, "power": 100,
		"react": 3, "react_rand": 3, "defense": 1600, "wrong": 5, "punish": 1450, "whiff": 90,
		"counter": 88, "pace": 980, "reads": 1400, "bitten": 12, "drop": 0, "guard": 1000, "shell": 1000, "check": 40, "catch": 20, "feint": 90, "pacing": 940, "sway": 29, "nerve": 85, "brawl": 65, "headkick": 30, "legsweep": 50},
]

# Button shorthands for combos
const J: int = FightInput.LEAD
const C: int = FightInput.REAR
const LH: int = FightInput.LEAD | FightInput.MOD_HOOK
const RH: int = FightInput.REAR | FightInput.MOD_HOOK
const LU: int = FightInput.LEAD | FightInput.MOD_CLOSE
const RU: int = FightInput.REAR | FightInput.MOD_CLOSE
const BJ: int = FightInput.LEAD | FightInput.MOD_BODY
const BC: int = FightInput.REAR | FightInput.MOD_BODY
const TEEP: int = FightInput.TEEP_CHORD
const RTEEP: int = FightInput.REAR_TEEP_CHORD
const LLK: int = FightInput.KICK_LEAD
const LBK: int = FightInput.KICK_LEAD | FightInput.MOD_BODY
const LHK: int = FightInput.KICK_LEAD | FightInput.MOD_HOOK
const LEGK: int = FightInput.KICK_REAR
const KNEE: int = FightInput.REAR_KNEE_CHORD
const LKNEE: int = FightInput.LEAD_KNEE_CHORD
const HTEEP: int = FightInput.HIGH_TEEP_CHORD
const RHTEEP: int = FightInput.REAR_HIGH_TEEP_CHORD
const PUSH: int = FightInput.PUSH_OFF_CHORD
const CATCH_SPREAD: int = 7          # frames: four of them catch the kick
const HK: int = FightInput.KICK_REAR | FightInput.MOD_HOOK
const BK: int = FightInput.KICK_REAR | FightInput.MOD_BODY

# [buttons...], base weight. A combo is favoured when the opponent is within a short step of its
# first strike's real reach (MoveDB range + lunge); for the others it walks in first.
const COMBOS: Array = [
	[[J], 10],
	[[J, C], 14],
	[[J, J, C], 6],
	[[J, C, LH], 8],
	[[C, LH, C], 5],
	[[J, BC], 6],
	[[BJ, LH], 5],
	[[J, C, LEGK], 6],
	[[LEGK], 7],
	[[J, LEGK], 5],
	[[TEEP], 2],
	[[RTEEP], 1],
	[[J, RTEEP], 2],
	[[HTEEP], 2],
	[[J, RHTEEP], 1],
	[[C, HTEEP], 1],
	[[LU, C], 4],
	[[J, RU, LH], 4],
	[[RH], 4],
	[[BC, LH], 4],
	[[KNEE], 4],
	[[LKNEE], 4],
	[[LH, KNEE], 3],
	[[C, LKNEE], 3],
	[[LH, RH], 3],
	[[RU, LH, C], 3],
	[[BK], 4],
	[[J, BK], 4],
	[[J, C, HK], 2],
	[[J, HK], 2], # (not off a hook: from there he is too close, it comes out as a body kick)
	[[LLK], 3],
	[[C, LLK], 4],
	[[J, C, LBK], 3],
	[[C, LHK], 2],
]

# Model "habit" values are decaying event counts x1000; HABIT_STRONG ~ a few recent repeats.
const HABIT_STRONG: int = 2500
## A combo counts as "on" when its first strike is at most this far out of reach: one step.
const FAVOUR_STEP_MM: int = 200
## Spacing, from the strikes' real reach (punches touch out to ~0.95 m, kicks ~1.15-1.3 m).
const PUNCH_RANGE_MM: int = 900     # close enough to punch
const KICK_RANGE_MM: int = 1150     # kick range: kicks land, most punches fall short
const OUTSIDE_MM: int = 1400        # outside: nothing lands without stepping in
const KICK_STEP_OUT_CHANCE: int = 30 # % of kicks it steps back from, x the level's "defense"
const KICK_STEP_OUT_LEAD: int = 8    # needs to start backing off this many frames before it lands
const HELD_LOOK: int = 16           # frames a head stays off the line before it counts as left there
const FAVOURITE_FROM: int = 1300    # one direction seen this much, and most of the time, is worth a trap
const COUNTER_SEE: int = 13         # frames after its slip before it answers, on top of its reaction time
const EVADE_LATE: int = 4           # its slips come up to this many frames (less one) after the ideal moment
const CROWDED_MM: int = 760         # chest to chest: closer than this there is no room to work...
const FENCE_NEAR_MM: int = 685      # this close to the fence it has it at its back...
const FENCE_SOON_MM: int = 585      # ...and from here it goes along it, not further back
const CROWDED_FOR: int = 14         # ...and after this long it thinks about pushing him off
const TRAP_LOOK: int = 24           # how often it thinks about setting a trap for a habit
const LEAN_SPARE_MM: int = 40       # room it wants to spare when it leans back from a strike
const DECAY_EVERY: int = 60        # frames
const DECAY_PERMILLE: int = 950    # keep 95% each second: habits fade over ~15-20 s

# ---- brawling (AGENT_NOTES "Brawling, phase 4")
const ANSWER_LATE: int = 20          # an answer not thrown this many frames after it was decided is dropped
const ANSWER_STEP_MM: int = 200      # this far out of reach it steps in to answer
const COVER_MIN: int = 12            # after the lock it keeps covering up this long...
const COVER_RAND: int = 16           # ...plus up to this
const DECIDE_LEFT: int = 4           # this many frames before the lock ends it looks what he is doing, and answers that
const RATTLED_PM: int = 350          # hurt this much (FighterState.hurt_pm) it is more careful, and so worth going after
const OFF_PRESS_PM: int = 300         # he is this far off balance (FighterState.off_pm): go after him
const OFF_COVER_PM: int = 450         # it is itself: hands up until its feet are back under it
const EFF_PER_DAMAGE_X10: int = 46   # about how hard a strike hits (Reaction.grade_of), from its damage: jab ~200, hook ~480
const HEAD_KICK_LOOK: int = 12       # how often it looks for a head kick...
const HEAD_KICK_ROOM_MM: int = 30    # ...with this much more room than the leg needs to come round

# ---- staying in there (AGENT_NOTES "Punching flow"). Nothing here is a mode it is in: every punch that gets home, his or
# its own, on the guard or past it, warms the exchange up, and that cools off again within a second or two. How far it lets
# itself be pulled in by that (_appetite) is its level, its tank and how badly it is hurt.
const HEAT_PER_CONTACT: Array[int] = [160, 540] # its own, his: it takes two to make an exchange
const HEAT_ON_GUARD: int = 50        # its own on the guard of a man who only covers: hardly one at all
const NERVE_FROM_HEAT: int = 100     # hit in the middle of it he comes round sooner: up to all of the nerve he lacks
const TRADE_COLD: int = 1            # it lets its hands go together with his: per mille per "flurry" out of nothing, more the hotter it is...
const TRADE_MOST_PM: int = 800       # ...this often at most (per mille of the punches it sees start)
const HEAT_COOLS: int = 96           # loses 1/96 of it a frame: half in 1.1 s
const APPETITE_TANK_FROM_PM: int = 300 # with this much left in the tank none at all...
const APPETITE_TANK_FULL_PM: int = 700 # ...and from here on all of it
const AFTER_KO_MORE: int = 560      # he is out: chance (per mille) that it throws one more before it sees that...
const AFTER_KO_LESS: int = 160      # ...and this much less for each one after that
const AFTER_KD_MORE: int = 330      # the same for a man it has only knocked down
const AFTER_KD_AMATEUR: int = 0      # ...but the Amateur leaves him be: with them a beginner beat it 54% of 384 fights, without 61%
const LOAD_UP: int = 25              # % of its follow-ups it sits down on for a beat: slower, and all of its weight in it
const FOLLOW_FADE_PM: int = 890      # every strike in a combination makes one more this much as likely
const FOLLOW_STEP_MM: int = 90       # a follow-up reaches this much further: the feet go with it

# ---- feints (AGENT_NOTES "Feints"). It never knows a strike is a feint before it has come back.
const BITE_HOLD: int = 8             # it lets go of the guard it put up for a feint this long after seeing it was one
const BITE_FOR: int = 45             # a strike started this soon after a feint it fell for finds it late
const FEINT_WARY_FROM: int = 1200    # feints remembered (as habits, x "reads") before it starts to wait and see...
const FEINT_WARY_PER: int = 3        # ...every this many more is another per mille of the time...
const FEINT_WARY_MAX_PM: int = 600   # ...up to this: waiting means the quick strikes get in
# What it throws behind a feint, half the time: something that goes where the feint left him open.
const BEHIND_FEINT: Dictionary = {
	J: [C, BC, LEGK], C: [LH, BC], LH: [RH, BC], RH: [LH, BJ], LU: [C, BC], RU: [LH, BJ], BJ: [C, LH], BC: [LH, RU],
	LEGK: [C, RH], LLK: [C, RH], BK: [C, LH], LBK: [C, RH], TEEP: [C, LEGK], RTEEP: [LH, C],
}
# ---- combinations (AGENT_NOTES "The CPU reads combinations"): which of his strikes usually have another one behind them
const RUNS_ON_KNOWN: int = 3000      # what it assumes before it has seen much (as habits, x "reads"): nothing follows
const RUNS_ON_GAP: int = 12          # frames without a strike before one counts as the last of its combination
const RUNS_ON_HOLD: int = 16         # it keeps the guard up this much longer for the next one
# ---- which guard it holds when it can't see what is coming
const BODY_COVER_PM: int = 1000      # a body shot can't be slipped: this much of its slip chance goes into the low guard instead
const BODY_HABIT_BLOCK: int = 18     # someone who keeps going to the body: this many % more low guards, at every level...
const BODY_HABIT_WRONG_PM: int = 450 # ...and it guesses the wrong height this much as often
const GUESS_FRAMES: int = 24         # it picks high or low again this often (plus up to as much)
const GUESS_KNOWN: int = 2000        # what it assumes before it has seen much (in _strikes counts)...
const GUESS_LOW_PM: int = 200        # ...is this share to the body and legs
const GUESS_LOW_MAX_PM: int = 700    # never lower more often than this: the head is still what ends fights
const GUESS_SORE_PM: int = 150       # sore body (under half): this much more
# ---- stamina (per mille of its current max). Two lines, so it doesn't flicker between modes.
const CONSERVE_BELOW_PM: int = 300   # under this it starts saving energy...
const CONSERVE_UNTIL_PM: int = 600   # ...and goes back to normal above this
const CONSERVE_JITTER_PM: int = 60   # both lines move by up to this either way, re-rolled every switch
const CONSERVE_COMBO_COST: int = 850 # dearest combo it counts as cheap (a jab-cross is 820)
const CONSERVE_PAUSE_MIN: int = 100  # frames between attacks while saving energy (x pace)...
const CONSERVE_PAUSE_RAND: int = 120 # ...plus up to this
const CONSERVE_STILL_PM: int = 400   # out of range, share of the time it stands and breathes (recovers faster)
const CONSERVE_EVADE_PM: int = 300   # slips / ducks this much as often (a slip costs as much as a cross); blocks instead
const CONSERVE_GUARD_MM: int = 1200  # only keeps the guard up closer than this (guarding recovers slowest)
# Noticing that YOU are tired: under OPP_TIRED_BELOW_PM it gets a look every OPP_TIRED_LOOK frames
# (chance = half its "reads"), then presses until you're back over OPP_TIRED_UNTIL_PM.
const OPP_TIRED_BELOW_PM: int = 300
const OPP_TIRED_UNTIL_PM: int = 450
const OPP_TIRED_LOOK: int = 30

var level: int = LEVEL_CONTENDER
var _rng: int = 1
var _plan: Array[int] = []
var _plan_timeout: int = 0
var _plan_started: bool = false
var _idle: int = 30
var _strafe: int = 0
var _strafe_timer: int = 0
var _pref_range: int = 1100
var _scheduled: Array = []       # [frame, buttons, hold_frames]
var _feint_frame: int = -1       # frame to tap the guard and pull the opening strike back
var _feinting_now: bool = false
var _bought: bool = false        # it is doing something about the strike he is throwing now
var _fumbles: bool = false       # it won't catch or check the kick he is throwing now by accident ("luck")
var _bitten_until: int = -1      # it fell for a feint: until this frame its next answer comes late
var _feints_seen: int = 0        # how often he feints lately (decays like the other habits)
var _was_feint: int = 999        # his since_feint a frame ago: it going down is a new feint
var _plan_fresh: bool = false    # the current combo hasn't thrown its first strike yet
var _prev_out: int = 0

# ---- opponent model
var _strikes: Array[int] = []    # per move id
var _evades: Array[int] = [0, 0, 0, 0, 0] # per direction (MoveDB.EVADE_*)
var _opp_zone: int = 0           # where his head is off the line...
var _opp_moved: int = 0          # ...the direction, on the frame it went there
var _opp_out: int = 0            # ...and how long it has been there (frames)
var _sway: int = 0               # its own idle head movement (FightInput head bits)
var _sway_timer: int = 0
var _my_habit: Array[int] = [0, 0, 0, 0] # which way it has been slipping itself (FighterState.slip_habit)
var _block_ema: int = 0          # 0..1000: share of recent time spent behind the guard
var _fwd_ema: int = 0            # 0..1000: share of recent time walking forward
var _back_ema: int = 0           # 0..1000: share of recent time backing off
var _strike_rate: int = 0        # decaying count of strikes thrown
var _whiff_punished: int = -1    # opponent move instance we already punished
var _was_in_teep_range: bool = false
var _crowded: int = 0            # frames he has been on top of it
var _cover_leg: int = 0          # its kick is caught: 1 = it covers up as soon as it can, 2 = it forgets to
var _last_read: String = "watching..."
var _guess_low: bool = false     # the guard it holds on a guess is the low one...
var _guess_until: int = 0        # ...until this frame

# ---- his combinations, per move id (decaying like the other habits)
var _ran_on: Array[int] = []     # another strike came straight behind it
var _was_last: Array[int] = []   # nothing did
var _opp_last: int = MoveDB.NONE # his last strike, until it is clear which of the two it was
var _more: bool = false          # it expects another one behind the strike he is throwing now
var _wait_out: bool = false      # it lets the strike he is throwing now go by before it starts anything itself
var _prev_block: int = 0         # blockstun a frame ago

# ---- brawling
var _prev_lock: int = 0          # hitstun a frame ago: it going up is a new clean hit
var _answer: Array[int] = []     # strikes it is about to fire back with...
var _answer_at: int = 0          # ...from this frame on
var _gathering: bool = false     # hit, but it has its wits about it: decides what to do as the lock ends
var _fired_back: bool = false    # its plan is the rest of an answer: pressed while locked, so don't drop it
var _probe: FighterState = FighterState.new() # scratch, to ask Reaction how well a strike would hold
var _run_on: bool = false        # its next punch is as good as thrown: pressed before this one is even there
var _heat: int = 0              # how much is going on between them right now (HEAT_PER_CONTACT)
var _seen_home: Array[int] = [0, 0] # move_connected a frame ago, its own and his: it going up is a contact
var _followed: bool = false      # it has made up its mind what to do behind the punch it just landed
var _next_at: int = 0            # it doesn't press the next one before this frame: its rhythm
var _after: int = -1             # he is out: how many more it throws before it sees that (-1: not thought about yet)

# ---- how the fight is going for the AI (drives its movement)
var _dmg_dealt: int = 0          # decaying health taken off the opponent recently
var _dmg_taken: int = 0          # decaying health lost recently
var _prev_my_hp: int = -1
var _prev_opp_hp: int = -1
var _mood: int = 0               # -1 backing off, 0 even (in-and-out), 1 pressing
var _conserving: bool = false    # saving energy
var _conserve_line: int = CONSERVE_BELOW_PM # where it switches next (jittered)
var _opp_tired: bool = false     # it has noticed you're low on stamina


func _lv(key: String) -> int:
	return int(LEVELS[level][key])


## 0-999, fixed for a whole window of `period` frames, so a habit that "fires" stays on for the
## window instead of flickering the guard on and off every frame. Deterministic.
static func _window_roll(frame: int, period: int) -> int:
	var w: int = frame / period
	return ((w * 7919 + period * 104729) ^ (w >> 3)) % 1000


func _init(seed_value: int = 1) -> void:
	_rng = SimRng.next(seed_value | 1)
	_strikes.resize(MoveDB.COUNT)
	_strikes.fill(0)
	_ran_on.resize(MoveDB.COUNT)
	_ran_on.fill(0)
	_was_last.resize(MoveDB.COUNT)
	_was_last.fill(0)


func _roll(n: int) -> int:
	_rng = SimRng.next(_rng)
	return _rng % n


## One line for the HUD: how the AI is fighting and what it thinks of your style.
func read_text() -> String:
	var mood: String = ["BACKING OFF", "feeling you out", "PRESSING"][_mood + 1]
	if _conserving:
		mood = "SAVING ENERGY"
	elif _opp_tired:
		mood += " (you look tired)"
	return mood + " | " + _last_read


## Its stamina mode in a word or two, for the debug overlay.
func mode_text() -> String:
	if _conserving:
		return "saving energy"
	return "pressing (opponent tired)" if _opp_tired else "normal"


## True while it is saving energy.
func is_conserving() -> bool:
	return _conserving


func think(st: Object, me: int, mode: int) -> int:
	var o: Object = st.fighters[1 - me]
	_observe(st, o)
	if mode == MODE_IDLE:
		return 0
	if mode == MODE_BLOCK:
		return FightInput.BLOCK
	if st.winner != -1:
		return _after_knockout(st, me)
	if st.kd_reset > 0 and o.kd_timer > 0 and o.fall_t > 0 and st.fighters[me].kd_timer == 0:
		return _after_knockout(st, me) # (he is only knocked down, but on his way down all the same)
	_after = -1
	_feinting_now = false
	var out: int = _spar(st, me)
	# The guard button pulls back a strike that's still winding up (a feint): never tap it
	# by accident while throwing, only when the CPU means to feint.
	var f: Object = st.fighters[me]
	if (f.move_id != MoveDB.NONE and f.move_hit_done == 0 and not _feinting_now
			and (_prev_out & FightInput.BLOCK) == 0 and not FightInput.is_guard_strike(out, out)):
		out &= ~FightInput.BLOCK
	# Strikes and evades trigger on press: release for a frame between repeated presses.
	var edge_bits: int = (FightInput.LEAD | FightInput.REAR | FightInput.KICK_LEAD
		| FightInput.KICK_REAR | FightInput.SLIP_LEFT | FightInput.SLIP_RIGHT | FightInput.DUCK
		| FightInput.SLIP_BACK)
	if out & _prev_out & edge_bits:
		if FightInput.is_guard_strike(out, out):
			out &= ~FightInput.BLOCK # the guard was only there for the strike
		out &= ~edge_bits
	if _fumbles and _would_trap(o, out):
		out &= ~(FightInput.BLOCK | FightInput.MOD_BODY) # (its hands are late)
	_prev_out = out
	return out


## Would the guard going up right now catch or check the kick on its way, by its timing alone?
func _would_trap(o: Object, out: int) -> bool:
	if (out & FightInput.BLOCK) == 0 or FightInput.is_guard_strike(out, out) or o.move_id == MoveDB.NONE or o.move_hit_done == 1:
		return false
	var low: bool = (out & FightInput.MOD_BODY) != 0
	if (_prev_out & FightInput.BLOCK) != 0 and (not low or (_prev_out & FightInput.MOD_BODY) != 0):
		return false # it was up already: a plain block
	var lands_in: int = (int(MoveDB.get_move(o.move_id)["windup"]) - o.move_frame) * o.move_windup_pm / 1000
	if MoveDB.is_leg_kick(o.move_id):
		return low and lands_in <= Cfg.CHECK_WINDOW_FRAMES
	return MoveDB.is_catchable(o.move_id) and lands_in <= Cfg.CATCH_WINDOW_FRAMES


# =========================================================================== reading the player

func _observe(st: Object, o: Object) -> void:
	var learn: int = _lv("reads")
	if o.move_id != MoveDB.NONE and o.move_ticks == 1:
		_fumbles = _lv("luck") < 100 and _roll(100) >= _lv("luck")
		_strikes[o.move_id] += learn
		_strike_rate += 1000
		if _opp_last != MoveDB.NONE:
			_ran_on[_opp_last] += learn
		_opp_last = o.move_id
	elif _opp_last != MoveDB.NONE and o.move_id == MoveDB.NONE and (o.since_move >= RUNS_ON_GAP or o.hitstun > 0 or o.feint_lock > 0):
		if o.hitstun == 0 and o.feint_lock == 0: # (hit or pulled back, it says nothing about his habits)
			_was_last[_opp_last] += learn
		_opp_last = MoveDB.NONE
	_opp_moved = o.head_zone if o.head_zone != _opp_zone else 0
	_opp_out = 0 if o.head_zone != _opp_zone else mini(_opp_out + 1, 999)
	_opp_zone = o.head_zone
	if _opp_moved != 0 and o.hitstun == 0:
		_evades[_opp_moved] += learn
	var b: int = o.prev_buttons
	_block_ema += ((1000 if o.blocking != 0 else 0) - _block_ema) / 240
	_fwd_ema += ((1000 if b & FightInput.MOVE_FWD else 0) - _fwd_ema) / 240
	_back_ema += ((1000 if b & FightInput.MOVE_BACK else 0) - _back_ema) / 240
	if st.frame % DECAY_EVERY == 0:
		_dmg_dealt = _dmg_dealt * 850 / 1000
		_dmg_taken = _dmg_taken * 850 / 1000
		for i: int in _strikes.size():
			_strikes[i] = _strikes[i] * DECAY_PERMILLE / 1000
			_ran_on[i] = _ran_on[i] * DECAY_PERMILLE / 1000
			_was_last[i] = _was_last[i] * DECAY_PERMILLE / 1000
		for i: int in _evades.size():
			_evades[i] = _evades[i] * DECAY_PERMILLE / 1000
		_strike_rate = _strike_rate * 900 / 1000
		_feints_seen = _feints_seen * DECAY_PERMILLE / 1000
		_last_read = _describe()


func _track_damage(f: Object, o: Object) -> void:
	var my_hp: int = f.hp_head + f.hp_body + f.hp_legs
	var opp_hp: int = o.hp_head + o.hp_body + o.hp_legs
	if _prev_my_hp >= 0:
		_dmg_taken += maxi(0, _prev_my_hp - my_hp)
		_dmg_dealt += maxi(0, _prev_opp_hp - opp_hp)
	_prev_my_hp = my_hp
	_prev_opp_hp = opp_hp


func _straights() -> int:
	return (_strikes[MoveDB.JAB] + _strikes[MoveDB.CROSS] + _strikes[MoveDB.BODY_JAB]
		+ _strikes[MoveDB.BODY_CROSS])


func _hooks() -> int:
	return _strikes[MoveDB.LEAD_HOOK] + _strikes[MoveDB.REAR_HOOK]


func _uppers() -> int:
	return _strikes[MoveDB.LEAD_UPPERCUT] + _strikes[MoveDB.REAR_UPPERCUT] + _strikes[MoveDB.REAR_KNEE] \
		+ _strikes[MoveDB.LEAD_KNEE]


func _kicks() -> int:
	return (_strikes[MoveDB.TEEP] + _strikes[MoveDB.REAR_LEG_KICK] + _strikes[MoveDB.HEAD_KICK]
		+ _strikes[MoveDB.BODY_KICK] + _strikes[MoveDB.LEAD_LEG_KICK] + _strikes[MoveDB.LEAD_BODY_KICK]
		+ _strikes[MoveDB.LEAD_HEAD_KICK] + _strikes[MoveDB.REAR_TEEP] + _strikes[MoveDB.LEAD_HIGH_TEEP]
		+ _strikes[MoveDB.REAR_HIGH_TEEP])


## How much of their offence goes to the body and legs (vs the head), from what it has seen.
func _low_shots() -> int:
	var n: int = 0
	for id: int in MoveDB.COUNT:
		if int(MoveDB.get_move(id)["zone"]) != MoveDB.ZONE_HEAD:
			n += _strikes[id]
	return n


func _body_shots() -> int:
	var n: int = 0
	for id: int in MoveDB.COUNT:
		if int(MoveDB.get_move(id)["zone"]) == MoveDB.ZONE_BODY:
			n += _strikes[id]
	return n


func _head_shots() -> int:
	var n: int = 0
	for id: int in MoveDB.COUNT:
		if int(MoveDB.get_move(id)["zone"]) == MoveDB.ZONE_HEAD:
			n += _strikes[id]
	return n


## The guard that covers `zone` (high for the head, low for body and legs).
static func _guard_for(zone: int) -> int:
	return FightInput.BLOCK if zone == MoveDB.ZONE_HEAD else FightInput.BLOCK | FightInput.MOD_BODY


## Where it expects the next shot when it has to guess: as often to the body as he has been going there.
func _guess_zone(f: Object, frame: int) -> int:
	if frame >= _guess_until:
		var low: int = _body_shots() + (_low_shots() - _body_shots()) / 2 # (the legs: half, a low guard is a dear way to save a leg)
		var pm: int = (low * 1000 + GUESS_KNOWN * GUESS_LOW_PM) / (_low_shots() + _head_shots() + GUESS_KNOWN)
		if f.hp_body * 2 < Cfg.MAX_HP_BODY:
			pm += GUESS_SORE_PM
		_guess_low = _roll(1000) < mini(pm, GUESS_LOW_MAX_PM)
		_guess_until = frame + GUESS_FRAMES + _roll(GUESS_FRAMES)
	return MoveDB.ZONE_BODY if _guess_low else MoveDB.ZONE_HEAD


func _turtle() -> bool:
	return _block_ema > 450


func _pressure() -> bool:
	return _fwd_ema > 400 and _fwd_ema > _back_ema * 2


func _runner() -> bool:
	return _back_ema > 350 and _back_ema > _fwd_ema * 2


func _busy() -> bool:
	return _strike_rate > 6000 # throwing a lot recently


func _describe() -> String:
	var notes: Array[String] = []
	if _evades[FightInput.EVADE_SLIP_LEFT] >= HABIT_STRONG:
		notes.append("you slip left a lot - watch the left hook")
	if _evades[FightInput.EVADE_SLIP_RIGHT] >= HABIT_STRONG:
		notes.append("you slip right a lot - watch the right hook")
	if _evades[FightInput.EVADE_DUCK] >= HABIT_STRONG:
		notes.append("you duck a lot - watch the uppercut")
	if _evades[FightInput.EVADE_BACK] >= HABIT_STRONG:
		notes.append("you lean back a lot - watch the long shots")
	if _turtle():
		notes.append("you shell up - it's attacking your guard")
	if _pressure():
		notes.append("you press forward - it's using teeps and counters")
	if _runner():
		notes.append("you back off - it's cutting you off")
	if _straights() >= HABIT_STRONG * 2 and _straights() > _hooks() * 2:
		notes.append("lots of straights - it's slipping and countering")
	if _hooks() >= HABIT_STRONG:
		notes.append("lots of hooks - it's ducking them")
	if _kicks() >= HABIT_STRONG:
		notes.append("lots of kicks - it's closing the distance")
	if notes.is_empty():
		return "reading you..."
	return "; ".join(notes.slice(0, 2))


# =========================================================================== fighting

func _spar(st: Object, me: int) -> int:
	var f: Object = st.fighters[me]
	var o: Object = st.fighters[1 - me]
	var frame: int = st.frame
	if f.kd_timer > 0 or f.is_ko == 1 or f.slip_timer > 0 or st.break_frames_left > 0 or st.kd_reset > 0:
		_plan.clear()
		_scheduled.clear()
		_forget_answer()
		_prev_lock = 0
		return 0
	var d: int = CombatMath.isqrt(CombatMath.dist_sq(f.pos_x, f.pos_y, o.pos_x, o.pos_y))
	_update_conserving(f)
	_look_for_tired(f, o, frame)
	var tired: bool = _conserving
	var hurt: bool = f.hp_head * 100 < Cfg.MAX_HP_HEAD * 35
	var opp_weak: bool = (o.hp_head * 100 < Cfg.MAX_HP_HEAD * 40 or o.is_gassed()
		or o.guard_broken > 0 or o.kd_timer > 0 or _opp_tired or o.off_pm() > OFF_PRESS_PM)
	_track_damage(f, o)
	_feel_heat(f, o)
	var appetite: int = _appetite(f, o, tired, hurt)
	_my_habit = f.slip_habit
	# Mood from how the exchanges are going (with a little hysteresis so it doesn't flicker).
	var edge: int = _dmg_dealt - _dmg_taken
	if opp_weak or edge > 140:
		_mood = 1
	elif hurt or edge < -140:
		_mood = -1
	elif absi(edge) < 60:
		_mood = 0

	# ---- its own kick is caught: hands back up as soon as they'll go (the better ones remember to)
	if f.caught_age > 0 and f.move_id != MoveDB.NONE:
		if _cover_leg == 0:
			_cover_leg = 1 if _roll(1000) < mini(950, _lv("defense") * 7 / 10) else 2
			_plan.clear()
			_scheduled.clear()
		if f.caught_leg > 0 or o.move_id != MoveDB.NONE:
			if _cover_leg == 2:
				return 0
			var at: int = int(MoveDB.get_move(o.move_id)["zone"]) if o.move_id != MoveDB.NONE and o.move_ticks >= _lv("react") * 2 \
				else MoveDB.ZONE_HEAD
			return _guard_for(at)
	else:
		_cover_leg = 0

	# ---- just been hit clean: does it pull itself together, or lose the next half second?
	var rattled: bool = f.hurt_pm() > RATTLED_PM
	if f.hitstun > _prev_lock:
		_forget_answer()
		if _roll(1000) < _lv("nerve") * 10 + appetite * (100 - _lv("nerve")) / NERVE_FROM_HEAT:
			_gathering = true
			_answer_at = frame + _lv("react") * (1000 - appetite / 2) / 1000 + _roll(_lv("react_rand") + 1)
			_plan.clear()
			_scheduled.clear()
	_prev_lock = f.hitstun
	if _gathering or not _answer.is_empty():
		var now: int = _answer_buttons(f, o, frame, d, hurt or rattled)
		if now != 0:
			return now
	if _fired_back and (f.hitstun > 0 or (f.move_id == MoveDB.NONE and f.buffered_move != MoveDB.NONE)):
		return 0 # it is on its way: a guard now would call it off

	# ---- blocked it, and nothing more is coming: hit him before his hands are back
	if _prev_block > 0 and f.blockstun == 0 and f.is_free() and _plan.is_empty() and _answer.is_empty() and not _more and not tired \
			and (o.move_id == MoveDB.NONE or not MoveDB.is_committed(o.move_id, o.move_frame)) and _roll(100) < _lv("counter"):
		_answer = _fire_back_with(f, d)
		_answer_at = frame + maxi(0, _lv("react") - 3) + _roll(3)
		_scheduled.clear()
	_prev_block = f.blockstun

	# ---- the strike he was throwing came back: a feint
	if o.since_feint < _was_feint:
		_see_feint(f, frame, d)
	_was_feint = o.since_feint

	# ---- react to the strike that's coming (decided once per strike, after a delay)
	if o.move_id != MoveDB.NONE and o.move_ticks == 1:
		_bought = false
		if f.move_id == MoveDB.NONE and _answer.is_empty():
			_more = _expects_more(o.move_id)
		if not tired and not hurt and _trades(f, o, d, appetite):
			_answer = _fire_back_with(f, d)
			_answer_at = frame + _lv("react") / 2 + _roll(3)
			_scheduled.clear()
		elif f.move_id == MoveDB.NONE and _answer.is_empty():
			var before: int = _scheduled.size()
			_react_to(f, o, frame, d, tired or hurt, f.stamina <= Cfg.EVADE_COST * 2)
			_bought = _scheduled.size() > before
		# (Unless what it does about it is a punch of its own.)
		# (And the hotter it is in there the less it waits for its turn: it lets its hands go with his.)
		_wait_out = _plan.is_empty() and _answer.is_empty() and _roll(1000) < _lv("counter") * (1000 - appetite * 7 / 10) / 100

	# ---- punish their head movement (more often if it's a habit)
	# when it goes there, and again if he leaves it there.
	if (_opp_moved != 0 or (_opp_zone != 0 and _opp_out == HELD_LOOK)) and f.is_free() and d <= PUNCH_RANGE_MM + 100:
		var habit: int = _evades[_opp_zone]
		var chance: int = mini(90, (25 + mini(45, habit / 100)) * _lv("punish") / 1000)
		if _roll(100) < chance:
			var punisher: int = _punisher(_opp_zone, d)
			if _roll(100) < 30:
				punisher = [BJ, BC][_roll(2)] # body shots catch any head movement (safer read)
			_start_plan([punisher], 40)

	# ---- a habit it can count on: show him the jab, and have the punisher there when he goes
	var fav: int = _favourite_evade()
	if fav != 0 and _opp_zone == 0 and f.is_free() and _plan.is_empty() and not tired \
			and d <= PUNCH_RANGE_MM + 50 and frame % TRAP_LOOK == 0 and _roll(1000) < _lv("punish") / 5:
		_start_plan([J, _punisher(fav, d)], 60)

	# ---- teep someone walking in: stops the pressure (counter damage, kills their momentum).
	# Decided once, as they step into teep range - not re-rolled every frame they stay there.
	var in_teep_range: bool = d >= PUNCH_RANGE_MM and d <= _reach(TEEP) + 50
	if (in_teep_range and not _was_in_teep_range and o.vel_fwd >= Cfg.PRESSURE_VEL and f.is_free()
			and _plan.is_empty() and not tired and _roll(100) < _lv("counter") / 2):
		_start_plan([TEEP if _roll(3) < 2 else RTEEP], 20) # rear teep a third of the time
	_was_in_teep_range = in_teep_range

	# ---- he is on top of it: push him off, if it has a reason to want the room
	_crowded = _crowded + 1 if d < CROWDED_MM and o.kneel_timer == 0 else 0
	if _crowded >= CROWDED_FOR and _crowded % CROWDED_FOR == 0 and f.is_free() and _plan.is_empty() and o.caught_leg == 0:
		var fenced: bool = Cage.gap(f.pos_x, f.pos_y) < FENCE_NEAR_MM
		var want_room: int = 6 + (14 if fenced else 0) + (12 if hurt else 0) + (8 if tired else 0) \
			+ (10 if _pressure() or _mood == -1 else 0) - (6 if opp_weak else 0)
		if o.blocking == 2:
			want_room /= 3 # sat down behind a low guard he hardly moves
		if _can_afford(f, PUSH) and _roll(100) < want_room:
			_start_plan([PUSH], 20)

	# ---- caught their kick: hit them while they hop (straight right or a hook, maybe two)
	if o.caught_leg > 0 and f.is_free() and _plan.is_empty():
		_scheduled.clear() # let go of the guard
		if _roll(100) < _lv("legsweep"):
			_start_plan([LLK if _roll(3) == 0 else LEGK], 30) # or take the leg he is left with
			_plan_fresh = false # (no feint: there is nothing he could do about it)
		elif o.blocking == 1 and _roll(1000) < _lv("reads"):
			_start_plan([[BC], [BJ, BC], [KNEE]][_roll(3)], 30) # he has his hands back up: go under them
		else:
			_start_plan([[C], [LH], [C, LH], [RU]][_roll(4)], 30)

	# ---- punish a whiffed strike in its recovery
	if (o.move_id != MoveDB.NONE and o.move_hit_done == 1 and o.move_connected == 0
			and not MoveDB.is_committed(o.move_id, o.move_frame)
			and _whiff_punished != frame - o.move_ticks and f.evade_age >= _lv("react") + COUNTER_SEE + 6 and f.is_free() and d <= PUNCH_RANGE_MM + 150):
		_whiff_punished = frame - o.move_ticks
		if _roll(100) < _lv("whiff"):
			_start_plan([[C, J, LH][_roll(3)]], 30)

	# ---- a head kick, when there is something to kick at: he is rattled, or his hands are down
	if frame % HEAD_KICK_LOOK == 0 and f.is_free() and _plan.is_empty() and not tired and not hurt and not rattled \
			and d >= Cfg.HEAD_KICK_MIN_RANGE_MM + HEAD_KICK_ROOM_MM and _head_is_open(o) and _roll(100) < _lv("headkick"):
		var high: int = HK if _roll(3) < 2 else LHK
		if d <= _reach(high) and _can_afford(f, high):
			_start_plan([high], 20)

	# ---- counter in the window our own slip/duck opened
	# (a moment after the slip, not on the very next frame: it has to see that it worked).
	if f.counter_window > 0 and f.evade_age >= _lv("react") + COUNTER_SEE and f.is_free() and _plan.is_empty() and d <= PUNCH_RANGE_MM + 150 \
			and _roll(100) < _lv("counter"):
		# With the hand the slip loaded.
		var answers: Array[int] = [C, LH, RH, C, RU]
		if f.head_x <= -Cfg.HEAD_CLEAR:
			answers = [LH, LH, LU, J, C]
		elif f.head_x >= Cfg.HEAD_CLEAR:
			answers = [C, C, RH, RU, C]
		elif f.head_y >= Cfg.HEAD_CLEAR:
			answers = [LU, RU, BC, LH, C]
		_start_plan([answers[_roll(5)]], 40)

	# ---- go around a held guard: body/legs against a high guard, head against a low one
	if o.blocking != 0 and not tired and f.is_free() and _plan.is_empty() and d <= KICK_RANGE_MM + 100 \
			and _roll(1000) < _lv("reads") / 20:
		if o.blocking == 1:
			_start_plan([[BJ, BC], [BC, LEGK], [LEGK]][_roll(3)], 50)
		else:
			_start_plan([[J, C], [C, LH], [LH, C]][_roll(3)], 50)

	# ---- a turtle drops the guard: hit them right away
	if _turtle() and not tired and o.blocking == 0 and (o.prev_buttons & FightInput.BLOCK) == 0 \
			and f.is_free() and _plan.is_empty() and d <= PUNCH_RANGE_MM + 100 and _roll(100) < 12 * _lv("snap") / 100:
		_start_plan([J, C], 60)

	var out: int = _scheduled_buttons(frame)
	out |= _idle_head(d, tired)

	# ---- offence: start a new combo when ready
	_idle -= 1
	if appetite > 0 and _idle > 0 and _roll(1000) < appetite:
		_idle -= 4 if opp_weak else 2 # (he is there for the taking: no waiting about)
	_follow_up(f, o, frame, d, appetite, opp_weak)
	if _plan.is_empty() and _idle <= 0 and f.is_free():
		if _mood == -1 and not tired and not opp_weak and _roll(1000) < 600 - appetite * 6 / 10:
			_idle = 30 + _roll(40) # catch a breath
		elif d <= 1800:
			_pick_combo(f, o, d)
			_plan_timeout = 150
		var base: int = 80 if _busy() or _pressure() else 60 # let them come, counter-punch
		if _runner():
			base = 28           # keep after him
		elif _mood == 1:
			base += (28 - base) * _lv("swing") / 100 # winning: keep the pressure on
		elif _mood == -1:
			base = 95           # losing: reset, pick shots carefully
		var extra: int = 70
		if tired:
			base = CONSERVE_PAUSE_MIN
			extra = CONSERVE_PAUSE_RAND
		_idle = maxi(_idle, (base + _roll(extra)) * _lv("pace") / 1000)
		# Work at punching range or kicking range (or just outside) - a different one each time.
		var spot: int = _roll(100)
		if spot < 45:
			_pref_range = PUNCH_RANGE_MM + _roll(100)
		elif spot < 80:
			_pref_range = KICK_RANGE_MM + _roll(100)
		else:
			_pref_range = OUTSIDE_MM - 100 + _roll(150)
		if _pressure():
			_pref_range = KICK_RANGE_MM - 100 + _roll(100) # keep them on the end of the teep
		elif _runner() or opp_weak:
			_pref_range = PUNCH_RANGE_MM - 50 + _roll(100)

	# ---- run the current combo
	if not _plan.is_empty():
		_plan_timeout -= 1
		if _plan_timeout <= 0:
			_plan.clear()
		elif f.hitstun > 0 and _fired_back:
			return 0
		elif f.hitstun > 0 or f.blockstun > 0:
			_plan.clear()
		elif not _can_afford(f, _plan[0]):
			_plan.clear() # not enough left for that one: stop here rather than gas out
		elif d > _reach(_plan[0], f) + _follow_reach(f, _plan[0]):
			# Out of reach (or the last shot knocked them back): step in before throwing, rather
			# than punching air.
			return out | FightInput.MOVE_FWD | (_strafe if _roll(3) == 0 else 0)
		elif _wait_out and f.move_id == MoveDB.NONE and o.move_id != MoveDB.NONE and o.move_ticks >= _lv("react") \
				and o.move_hit_done == 0 and MoveDB.is_committed(o.move_id, o.move_frame):
			_plan_timeout += 1 # not into a strike it sees coming: its turn is next
		elif _feint_frame == frame and f.move_id != MoveDB.NONE:
			# The feint: tap the guard early in the wind-up (the same strike is next in the plan).
			_feint_frame = -1
			_feinting_now = true
			return (out & ~STRIKE_BITS) | FightInput.BLOCK
		elif f.feint_lock > 0:
			return out & ~(STRIKE_BITS | FightInput.BLOCK) # let go, then throw it for real
		elif frame < _next_at and f.move_id != MoveDB.NONE:
			return out & ~(STRIKE_BITS | FightInput.BLOCK) # a beat before the next one
		elif f.move_id == MoveDB.NONE or f.move_connected == 1 or (_run_on and f.move_frame >= int(MoveDB.get_move(f.move_id)["windup"])) or not MoveDB.is_committed(f.move_id, f.move_frame):
			# Throwing: drop any scheduled guard first, or a held low guard's body modifier would
			# turn a planned jab into a body jab.
			out = (out & ~(FightInput.BLOCK | FightInput.MOD_BODY)) | _plan[0]
			# (Not while the button is still down from the last one: that press wouldn't count.)
			if (_plan[0] & _prev_out & (FightInput.LEAD | FightInput.REAR | FightInput.KICK_LEAD | FightInput.KICK_REAR)) == 0:
				var thrown: int = _plan[0]
				_plan.remove_at(0)
				if _plan_fresh and f.move_id == MoveDB.NONE and _roll(1000) < _lv("feint"):
					_plan.insert(0, _behind_feint(f, thrown))
					_feint_frame = frame + 2 + _roll(2)
					_plan_timeout += 30
				_plan_fresh = false
				_plan_started = true
				if not _plan.is_empty() and _roll(100) < _lv("drop"):
					_plan.clear() # loses the thread of the combo
				_run_on = not _plan.is_empty() and _feint_frame <= frame and MoveDB.is_punch(FightInput.strike_from(thrown, thrown)) \
					and MoveDB.is_punch(FightInput.strike_from(_plan[0], _plan[0])) and _roll(1000) < _lv("flurry") * 8 + appetite / 3
			return out

	# ---- footwork between exchanges: depends on how the fight is going
	_strafe_timer -= 1
	if _strafe_timer <= 0:
		var r: int = _roll(100)
		_strafe = FightInput.MOVE_LEFT if r < 35 else (FightInput.MOVE_RIGHT if r < 70 else 0)
		_strafe_timer = 30 + _roll(70)
	var near_cage: bool = Cage.gap(f.pos_x, f.pos_y) < FENCE_SOON_MM
	var want: int
	var strafe: int = _strafe
	match -1 if tired else _mood: # saving energy: give ground, whatever the score
		1: # PRESSING: walk them down, cut the ring off, little circling
			want = PUNCH_RANGE_MM - 80 + _roll(80)
			if _runner() or _roll(3) != 0:
				strafe = 0
		-1: # BACKING OFF: get out of range, keep the guard up, pivot off the cage
			want = OUTSIDE_MM + 150 + (200 if hurt else 0)
			if strafe == 0:
				strafe = FightInput.MOVE_RIGHT if (frame / 120) % 2 == 0 else FightInput.MOVE_LEFT
		_: # EVEN: in-and-out rhythm around its preferred range (feints, draws strikes)
			var phase: int = (frame + _rng % 40) % 96
			var bounce: int = 0
			if phase < 24:
				bounce = -220  # step in...
			elif phase >= 48 and phase < 72:
				bounce = 200   # ...and back out
			want = _pref_range + bounce
	if appetite > 400 and want > PUNCH_RANGE_MM:
		want = PUNCH_RANGE_MM # it stays in there instead of stepping back out between punches
	if tired and d > KICK_RANGE_MM + 100 and o.vel_fwd < Cfg.PRESSURE_VEL \
			and _window_roll(frame, 40) < CONSERVE_STILL_PM:
		# Nobody is on top of him: stand and breathe, it recovers faster than walking.
		return out
	var out_move: int = 0
	if d > want + 110:
		out_move |= FightInput.MOVE_FWD
	elif d < want - 110:
		out_move |= FightInput.MOVE_BACK
	if (out_move & FightInput.MOVE_BACK) and near_cage:
		# Don't back straight into the fence: circle out along it instead.
		out_move &= ~FightInput.MOVE_BACK
		if strafe == 0:
			strafe = FightInput.MOVE_RIGHT
	if out & FightInput.MOVE_BACK:
		out_move = 0 # already stepping out of something
	out |= out_move | strafe

	# Guard habits get better with level: amateurs keep their hands low.
	var guard_up: bool = (tired or hurt) and d < 1300 and (frame / 20) % 3 != 0 \
		and _window_roll(frame, 20) < _lv("guard")
	if (_mood == -1 or tired) and d < 1450 and (frame / 18) % 4 != 0 and _window_roll(frame, 18) < _lv("guard"):
		guard_up = true # backing off behind a high guard
	if _busy() and d < 1250 and (frame / 15) % 2 == 0 and _window_roll(frame, 15) < _lv("shell"):
		guard_up = true # they're letting their hands go: shell up between counters
	if tired and d > CONSERVE_GUARD_MM:
		guard_up = false # out of range: hands down, breathe
	if guard_up and (out & FightInput.BLOCK) == 0: # (not over a guard it has up for a strike it sees)
		out |= _guard_for(_guess_zone(f, frame))
	return out


## His favourite way out, if he goes there often enough to bet on it (0 = none).
func _favourite_evade() -> int:
	var best: int = 0
	var all: int = 0
	for ev: int in range(1, 5):
		all += _evades[ev]
		if _evades[ev] >= FAVOURITE_FROM and _evades[ev] > _evades[best]:
			best = ev
	return best if _evades[best] * 10 >= all * 6 else 0 # (someone who mixes it up has no favourite)


## The strike that catches a head going (or sitting) that way.
func _punisher(ev: int, d: int) -> int:
	match ev:
		FightInput.EVADE_SLIP_LEFT:
			return LH
		FightInput.EVADE_SLIP_RIGHT:
			return RH
		FightInput.EVADE_DUCK:
			return [RU, LU, KNEE, LKNEE][_roll(4)] if d < 950 else [RU, LU][_roll(2)]
	return [C, C, BC, LEGK][_roll(4)] # leaning back: something long, or what he can't lean away


## A little head movement of its own in range (stick, not slips), so it isn't a still target.
func _idle_head(d: int, tired: bool) -> int:
	var amount: int = _lv("sway")
	if amount == 0 or tired or d > KICK_RANGE_MM + 150:
		_sway_timer = 0
		return 0
	_sway_timer -= 1
	if _sway_timer <= 0:
		_sway_timer = 14 + _roll(34)
		var way: Array = [[0, 0], [-10, 0], [10, 0], [-7, 7], [7, 7], [0, 10], [-7, -4], [7, -4]][_roll(8)]
		_sway = FightInput.head_bits(int(way[0]) * amount / 10, int(way[1]) * amount / 10)
	return _sway


## Saving energy: on when the tank runs low (or empty), off once it is well recovered. Both lines
## are nudged at random on every switch, so it isn't readable to the exact percent.
func _update_conserving(f: Object) -> void:
	var pm: int = f.stamina * 1000 / maxi(1, f.max_stamina)
	if not _conserving and (pm < _conserve_line or f.is_gassed()):
		_conserving = true
		_conserve_line = _jitter(CONSERVE_UNTIL_PM)
		if _plan.size() > 1 and _roll(1000) < _lv("pacing"):
			_plan.resize(1) # cut the combo short
	elif _conserving and pm >= _conserve_line and not f.is_gassed():
		_conserving = false
		_conserve_line = _jitter(CONSERVE_BELOW_PM)


func _jitter(line: int) -> int:
	return line - CONSERVE_JITTER_PM + _roll(CONSERVE_JITTER_PM * 2 + 1)


## Has it noticed that the opponent is low on stamina? Better readers see it sooner. It only goes
## after them while it has the energy to do it.
func _look_for_tired(f: Object, o: Object, frame: int) -> void:
	var pm: int = o.stamina * 1000 / maxi(1, o.max_stamina)
	if _conserving or pm >= OPP_TIRED_UNTIL_PM:
		_opp_tired = false
	elif not _opp_tired and pm < OPP_TIRED_BELOW_PM and frame % OPP_TIRED_LOOK == 0:
		_opp_tired = _roll(1000) < _lv("reads") / 2


## Can it pay for this strike, on top of any already queued, and still not be empty if it misses?
func _can_afford(f: Object, buttons: int) -> bool:
	var id: int = FightInput.strike_from(buttons, buttons)
	if id == MoveDB.NONE:
		return true
	if f.is_gassed():
		return false
	var need: int = _full_cost(f, id)
	if f.buffer_frames > 0 and f.buffered_move != MoveDB.NONE:
		need += _full_cost(f, f.buffered_move)
		if f.buffered_move2 != MoveDB.NONE:
			need += _full_cost(f, f.buffered_move2)
	return f.stamina > need


## A strike's cost at walking speed (the worst case) plus what a miss adds.
func _full_cost(f: Object, id: int) -> int:
	var moving: int = 1000 if MoveDB.is_punch(id) else 0
	return (FightSim.strike_cost(f, id, moving, MoveDB.is_teep(id))
		+ int(MoveDB.get_move(id)["stamina_cost"]) * Cfg.WHIFF_EXTRA_STAMINA / 1000)


## Listed stamina cost of a whole combo.
func _combo_cost(buttons: Array) -> int:
	var total: int = 0
	for b: int in buttons:
		total += int(MoveDB.get_move(FightInput.strike_from(b, b))["stamina_cost"])
	return total


func _start_plan(buttons: Array, timeout: int) -> void:
	_plan.clear()
	for b: int in buttons:
		_plan.append(b)
	_plan_started = true
	_plan_timeout = timeout
	_plan_fresh = true
	_fired_back = false


# =========================================================================== brawling

## He is out on his feet or on his way down, and it takes it a moment to see that: 0 to 3 more, by how hot it was.
## The same for a man who is knocked down and still falling, only less often: that one gets up again.
func _after_knockout(st: Object, me: int) -> int:
	var out: bool = st.winner != -1
	if out and (st.winner != me or st.after_ko == 0):
		return 0
	var f: Object = st.fighters[me]
	var o: Object = st.fighters[1 - me]
	var d: int = CombatMath.isqrt(CombatMath.dist_sq(f.pos_x, f.pos_y, o.pos_x, o.pos_y))
	if _after < 0:
		var p: int = (AFTER_KO_MORE if out else AFTER_KD_MORE) + _heat / 4 + (_lv("flurry") - 45) * 3
		_after = 0
		while _after < (3 if out else (AFTER_KD_AMATEUR if level == LEVEL_AMATEUR else 2)) and _roll(1000) < p:
			_after += 1
			p -= AFTER_KO_LESS
		if _conserving or f.is_gassed():
			_after = mini(_after, 1)
	if _after == 0 or f.buffered_move != MoveDB.NONE or (f.move_id != MoveDB.NONE and f.move_hit_done == 0) or _prev_out != 0:
		_prev_out = 0
		return 0
	var next: int = _next_punch(f, o, d) if f.move_id != MoveDB.NONE else [J, C, LH][_roll(3)]
	_after = _after - 1 if next != 0 else 0
	_prev_out = next
	return next


func _feel_heat(f: Object, o: Object) -> void:
	_heat -= (_heat + HEAT_COOLS - 1) / HEAT_COOLS
	var home: Array[int] = [f.move_connected if f.move_id != MoveDB.NONE else 0, o.move_connected if o.move_id != MoveDB.NONE else 0]
	for i: int in 2:
		if home[i] == 1 and _seen_home[i] == 0:
			_heat = mini(1000, _heat + (HEAT_ON_GUARD if i == 0 and f.landed_last == 0 else HEAT_PER_CONTACT[i]))
	_seen_home = home


## How much it wants to stay in there and trade right now, 0..1000.
func _appetite(f: Object, o: Object, tired: bool, hurt: bool) -> int:
	if tired or _heat == 0:
		return 0
	var tank: int = f.stamina * 1000 / maxi(1, f.max_stamina)
	var want: int = _heat * _lv("flurry") / 50 * clampi((tank - APPETITE_TANK_FROM_PM) * 1000 / (APPETITE_TANK_FULL_PM - APPETITE_TANK_FROM_PM), 0, 1000) / 1000
	if hurt:
		want /= 2
	want = want * (1000 - f.hurt_pm() / 2) / 1000
	if o.hurt_pm() > RATTLED_PM or o.is_gassed() or _opp_tired or o.off_pm() > OFF_PRESS_PM:
		want = want * 3 / 2
	return mini(1000, want)


## A punch of its own got there. When does the next one go, and if none was planned: is there one more in it?
func _follow_up(f: Object, o: Object, frame: int, d: int, appetite: int, opp_weak: bool) -> void:
	if f.move_id == MoveDB.NONE or f.move_connected == 0 or not MoveDB.is_punch(f.move_id):
		_followed = false
		return
	if _followed:
		return
	_followed = true
	if _plan.is_empty() and not _conserving and _answer.is_empty():
		var chance: int = _lv("flurry") * 10 + appetite / 2
		if f.landed_last == 0:
			chance /= 2 # on his guard: he may be about to come back
		if opp_weak:
			chance += chance / 3
		for k: int in range(1, f.chain_len):
			chance = chance * FOLLOW_FADE_PM / 1000
		var tank: int = f.stamina * 1000 / maxi(1, f.max_stamina)
		chance = chance * clampi(tank * 1000 / 600, 0, 1000) / 1000
		if _roll(1000) < chance:
			var next: int = _next_punch(f, o, d)
			if next != 0:
				_plan = [next]
				_plan_timeout = 40
				_plan_fresh = false
				_fired_back = false
	if not _plan.is_empty():
		# No two men have the same rhythm, and nobody has the same one all the time.
		_next_at = frame + _roll(1 + _lv("react") * maxi(0, 1000 - appetite * 3 / 2) / 1000) # (the hotter it is the less it stops to look)
		if _roll(100) < LOAD_UP:
			_next_at += 5 + _roll(4)


## Does another one come behind this strike of his, going by what he has done so far?
func _expects_more(move_id: int) -> bool:
	return _roll(1000) < _ran_on[move_id] * 1000 / (_ran_on[move_id] + _was_last[move_id] + RUNS_ON_KNOWN)


## He has started a punch and they are in the middle of it: does it throw with him, rather than wait for its turn or get out of the way?
## Only as much as it wants to be in there at all (_appetite: its level, its tank, how hurt it is), and only from where it would land.
func _trades(f: Object, o: Object, d: int, appetite: int) -> bool:
	return f.is_free() and _plan.is_empty() and _answer.is_empty() and MoveDB.is_punch(o.move_id) \
		and d <= PUNCH_RANGE_MM + 50 and _roll(1000) < mini(TRADE_MOST_PM, _lv("flurry") * TRADE_COLD + appetite * 3 / 2)


## The punch that comes naturally out of the last one: the other hand, and what there is room for.
func _next_punch(f: Object, o: Object, d: int) -> int:
	var lead: bool = int(MoveDB.get_move(f.move_id)["limb"]) == MoveDB.LIMB_LEAD_HAND
	var from: Array = [C, C, C, RH, RU, BC] if lead else [LH, LH, LH, J, LU, BJ]
	if d < Cfg.INSIDE_START_MM:
		from = [C, RH, RU, RU, BC] if lead else [LH, LH, LU, LU, BJ]
	if o.blocking == 1 and _roll(1000) < _lv("reads"):
		from = [BC, BC, RU] if lead else [BJ, BJ, LH]
	var next: int = from[_roll(from.size())]
	return next if d <= _reach(next) + FOLLOW_STEP_MM and _can_afford(f, next) else 0


## His feet go with a follow-up (Cfg.PUNCH_CHAIN_STEP_MM), so it doesn't have to stop and walk in first.
func _follow_reach(f: Object, buttons: int) -> int:
	return FOLLOW_STEP_MM if f.move_id != MoveDB.NONE and f.move_connected == 1 and MoveDB.is_punch(f.move_id) \
		and MoveDB.is_punch(FightInput.strike_from(buttons, buttons)) else 0


func _forget_answer() -> void:
	_answer.clear()
	_gathering = false
	_fired_back = false

## Hands up as soon as they'll go, for a moment after the lock.
func _cover_up(f: Object, frame: int, zone: int) -> void:
	var hold: int = f.hitstun + f.guard_lag + COVER_MIN + _roll(COVER_RAND)
	if _roll(100) < _lv("wrong"):
		zone = MoveDB.ZONE_BODY if zone == MoveDB.ZONE_HEAD else MoveDB.ZONE_HEAD
	_scheduled.append([frame, _guard_for(zone), hold])
	_idle = maxi(_idle, hold)


## One or two punches that reach from here, the first a quick one more often than not.
func _fire_back_with(f: Object, d: int) -> Array[int]:
	var can: Array[int] = []
	for b: int in [J, J, LU, C, C, LH, RU, BC] if d >= Cfg.INSIDE_START_MM else [LU, LU, LH, LH, RU, RH, J]:
		if _reach(b) >= d and _can_afford(f, b):
			can.append(b)
	if can.is_empty():
		return can
	var first: int = can[_roll(can.size())]
	var out: Array[int] = [first]
	if _roll(100) < 50:
		out.append(C if first & FightInput.LEAD else LH)
	return out


## The lock is wearing off. Lower levels mostly just stand there; one with the nerve looks what he is doing now
## and has the press in as it ends. He is still coming: slip it, cover up, or throw through it if that would
## hold. He isn't: fire back. Whatever it does is still done hurt (slower, softer, a leaky guard).
func _decide(f: Object, o: Object, frame: int, d: int, careful: bool) -> int:
	_gathering = false
	if f.off_pm() > OFF_COVER_PM: # still fighting for balance: nothing to throw from, so cover up
		_cover_up(f, frame, _guess_zone(f, frame))
		return 0
	var coming: bool = o.move_id != MoveDB.NONE and o.move_hit_done == 0 and o.move_ticks >= _lv("react") \
		and MoveDB.is_committed(o.move_id, o.move_frame)
	if coming:
		var m: Dictionary = MoveDB.get_move(o.move_id)
		var mine: int = (int(m["windup"]) - o.move_frame) * o.move_windup_pm / 1000 - f.hitstun
		if _roll(100) < _lv("brawl"):
			var through: int = _throw_through(f, o, mine, d)
			if through != 0:
				_answer = [through]
				return 0
		if int(m["zone"]) == MoveDB.ZONE_HEAD and not _conserving and f.stamina > Cfg.EVADE_COST * 2 and _roll(100) < 60:
			return _wrong_evade(o.move_id, d) if _roll(100) < _lv("wrong") else _good_evade(o.move_id, d)
		_cover_up(f, frame, int(m["zone"]))
		return 0
	if _roll(100) < (45 if careful or _conserving else 80):
		_answer = _fire_back_with(f, d)
		if _answer.is_empty() and d <= _reach(C) + ANSWER_STEP_MM and _can_afford(f, C):
			_start_plan([[J, C], [C], [C, LH]][_roll(3)], ANSWER_LATE + ANSWER_LATE) # knocked out of range: steps back in with it
			_fired_back = true
			return 0
	if _answer.is_empty():
		_cover_up(f, frame, _guess_zone(f, frame))
	return 0


## What to press now (0 = nothing yet).
func _answer_buttons(f: Object, o: Object, frame: int, d: int, careful: bool) -> int:
	if (f.hitstun == 0 and frame > _answer_at + ANSWER_LATE) or f.blockstun > 0 or f.stumble > 0 or (f.move_id != MoveDB.NONE and f.hitstun == 0):
		_forget_answer() # too late, or something else came up
		return 0
	if frame < _answer_at or f.hitstun > DECIDE_LEFT:
		return 0
	if _gathering:
		var slip: int = _decide(f, o, frame, d, careful)
		if slip != 0 or _answer.is_empty():
			return slip
	if _answer[0] & _prev_out & (FightInput.LEAD | FightInput.REAR):
		return 0 # still held from the last one: let go first
	var rest: Array[int] = _answer.duplicate()
	var first: int = rest.pop_front()
	_answer.clear()
	if not _can_afford(f, first):
		return 0
	_start_plan(rest, 60)
	_plan_fresh = false # (no feints here)
	_fired_back = true
	return first

## The hardest punch it could throw into his strike that lands first, or is far enough along to hold when his
## arrives. `lands`: how many frames of it he'll have had by then. 0 = none: better defend.
func _throw_through(f: Object, o: Object, lands: int, d: int) -> int:
	# (It would catch him in the middle of his own strike, which is worse, and nothing holds against a heavy one.)
	var hard: int = int(MoveDB.get_move(o.move_id)["damage"]) * EFF_PER_DAMAGE_X10 / 10 * Cfg.MULT_CAUGHT_MID_STRIKE / 1000
	var best: int = 0
	var best_damage: int = 0
	_probe.stamina = f.stamina
	_probe.max_stamina = f.max_stamina
	_probe.hurt = f.hurt
	_probe.hurt_sev = f.hurt_sev
	for b: int in [J, C, LH, RH, LU, RU]:
		_probe.move_id = FightInput.strike_from(b, b)
		_probe.move_frame = lands
		var mine: Dictionary = MoveDB.get_move(_probe.move_id)
		if int(mine["damage"]) <= best_damage or d > _reach(b) or not _can_afford(f, b):
			continue
		if lands > int(mine["windup"]) + 1 or (lands > 0 and hard < Cfg.GRADE_HEAVY and Reaction.strike_hold(_probe) > hard):
			best = b
			best_damage = int(mine["damage"])
	return best


## Is there a head to kick? He is rattled or worn out, or his guard is low or gone.
func _head_is_open(o: Object) -> bool:
	if o.kneel_timer > 0 or o.blocking == 1 or o.head_zone != 0:
		return false
	return o.blocking == 2 or o.guard_broken > 0 or o.is_gassed() or o.hurt_pm() > RATTLED_PM \
		or (_opp_tired and _block_ema < 300)


## His strike came back. If it was covering up or slipping for it, it has been had: what it was about to do in
## the next moment still happens, and its next answer comes late. If it had waited, it may go for him instead.
func _see_feint(f: Object, frame: int, d: int) -> void:
	_feints_seen += _lv("reads")
	var notice: int = frame + _lv("react")
	var kept: Array = []
	for s: Array in _scheduled:
		if int(s[0]) < notice:
			kept.append([s[0], s[1], mini(int(s[2]), notice + BITE_HOLD - int(s[0]))])
	_scheduled = kept
	if _bought and not kept.is_empty():
		_bitten_until = frame + BITE_FOR
	elif f.is_free() and _plan.is_empty() and _answer.is_empty() and not _conserving and d <= _reach(J) \
			and _can_afford(f, J) and _roll(100) < _lv("counter") / 2:
		_answer = [J, C] # his hands are still on their way back
		_answer_at = notice
	_bought = false


## Behind a feint: the same strike for real, or one that goes somewhere else.
func _behind_feint(f: Object, feinted: int) -> int:
	if BEHIND_FEINT.has(feinted) and _roll(100) < 50:
		var other: Array = BEHIND_FEINT[feinted]
		var b: int = other[_roll(other.size())]
		if _can_afford(f, b):
			return b
	return feinted


func _react_to(f: Object, o: Object, frame: int, d: int, defensive: bool, evade_too_dear: bool) -> void:
	var move_id: int = o.move_id
	var m: Dictionary = MoveDB.get_move(move_id)
	# As fast as he is really throwing it: a strike rolling out of another one is there up to a third sooner.
	var windup: int = maxi(1, int(m["windup"]) * o.move_windup_pm / 1000)
	var zone: int = m["zone"]
	var block_chance: int = 38 if defensive else 28
	var evade_chance: int = 32
	# Lean on what works against THIS player.
	if _straights() > HABIT_STRONG * 2 and zone == MoveDB.ZONE_HEAD:
		evade_chance += 14     # slip the straights they love
	if _hooks() + _uppers() > HABIT_STRONG:
		block_chance += 10     # they throw punishers: don't gamble on slips as much
		evade_chance -= 6
	if _pressure():
		block_chance += 8
	var trade_chance: int = 0 if defensive else (14 if _pressure() else 8) * _lv("snap") / 100
	if _conserving:
		# Slipping is dear: mostly cover up instead (always, if a slip would about empty him).
		var keep: int = 0 if evade_too_dear else evade_chance * CONSERVE_EVADE_PM / 1000
		block_chance += evade_chance - keep
		evade_chance = keep
	if zone == MoveDB.ZONE_BODY:
		# Can't be slipped: what it would slip upstairs, it covers up from down here.
		block_chance += evade_chance * BODY_COVER_PM / 1000
		evade_chance = 0
	block_chance = block_chance * _lv("defense") / 1000
	var wrong: int = _lv("wrong")
	if zone == MoveDB.ZONE_BODY and _body_shots() > HABIT_STRONG:
		block_chance += BODY_HABIT_BLOCK
		wrong = wrong * BODY_HABIT_WRONG_PM / 1000
	evade_chance = evade_chance * _lv("defense") / 1000
	# Still sorting itself out after a feint it fell for: everything it does about this one comes late.
	var bitten: bool = frame < _bitten_until
	# They're kicking: beat it with a fast jab while they stand on one leg if close enough,
	# otherwise step back out of its reach (a kick is slow enough to see coming).
	if not bitten and bool(m["kick"]) and d <= _reach(J) + 100 and _roll(100) < mini(70, _lv("punish") / 15):
		_plan.clear()
		_start_plan([J], 20)
		return
	var delay: int = _lv("react") + _roll(_lv("react_rand") + 1) # human-ish reaction time
	if bitten:
		delay += _lv("bitten")
	elif _roll(1000) < clampi((_feints_seen - FEINT_WARY_FROM) / FEINT_WARY_PER, 0, FEINT_WARY_MAX_PM):
		# He feints a lot: wait until the strike is past where a feint comes back, and only then do something.
		delay = maxi(delay, windup * Cfg.FEINT_SHOW_PERMILLE / 1000 + 1 + _lv("react"))
	# Leg kick seen in time: tap the low guard so the shin comes up as it lands (a check).
	if MoveDB.is_leg_kick(move_id) and delay + 3 < windup and _roll(100) < _lv("check"):
		_plan.clear()
		_fumbles = false # (it means this one)
		var at: int = maxi(delay, windup - Cfg.CHECK_WINDOW_FRAMES + 3)
		_scheduled.append([frame + at, FightInput.BLOCK | FightInput.MOD_BODY, windup + int(m["active"]) + 4 - at])
		return
	# Body kick / teep seen in time: snap the guard down on it to catch the leg.
	if MoveDB.is_catchable(move_id) and delay + 3 < windup and _roll(100) < _lv("catch"):
		_plan.clear()
		_fumbles = false
		# (Its timing isn't perfect: a little early is a block, a little late lets it in.)
		var at2: int = maxi(delay, windup - Cfg.CATCH_WINDOW_FRAMES - 1 + _roll(CATCH_SPREAD))
		_scheduled.append([frame + at2, FightInput.BLOCK | FightInput.MOD_BODY, windup + int(m["active"]) + 2 - at2])
		return
	# A kick seen early enough: step back out of its reach.
	if bool(m["kick"]) and not MoveDB.is_knee(move_id) and delay + KICK_STEP_OUT_LEAD < windup \
			and _roll(100) < KICK_STEP_OUT_CHANCE * _lv("defense") / 1000:
		_plan.clear()
		_scheduled.append([frame + delay, FightInput.MOVE_BACK, windup + int(m["active"]) - delay])
		return
	# Its own punch would hold (or get there first): throw it and take what comes.
	# (Not into the first of several: it would hold against this one and run into the next.)
	if not _more and _roll(100) < _lv("brawl") / (3 if defensive else 1):
		var through: int = _throw_through(f, o, windup - delay, d)
		if through != 0:
			_plan.clear()
			_scheduled.clear()
			_answer = [through]
			_answer_at = frame + delay
			_idle = maxi(_idle, delay + 2)
			return
	var r: int = _roll(100)
	if r < block_chance:
		_plan.clear() # stop the attack to defend
		# Read the level of the shot: high guard for head strikes, low guard for body and legs.
		var guard_btn: int = _guard_for(zone)
		if _roll(100) < wrong:
			guard_btn = _guard_for(MoveDB.ZONE_BODY if zone == MoveDB.ZONE_HEAD else MoveDB.ZONE_HEAD)
		_scheduled.append([frame + delay, guard_btn, windup + int(m["active"]) + 6 + (RUNS_ON_HOLD if _more else 0)])
	elif r < block_chance + evade_chance and zone == MoveDB.ZONE_HEAD:
		var evade: int = _good_evade(move_id, d)
		if _roll(100) < _lv("wrong"):
			evade = _wrong_evade(move_id, d) # guesses wrong: walks into the punish
		_plan.clear()
		_scheduled.append([frame + maxi(delay, windup - 4 + _roll(EVADE_LATE)), evade, 1]) # its timing isn't perfect either
	elif not bitten and not _more and r < block_chance + evade_chance + trade_chance and d <= _reach(TEEP):
		_start_plan([TEEP] if _pressure() and d > _reach(J) else [J], 20)


func _good_evade(move_id: int, d: int) -> int:
	var m: Dictionary = MoveDB.get_move(move_id)
	var options: Array[int] = []
	var stale: Array[int] = []
	for ev: int in range(1, 5):
		if MoveDB.punishes(move_id, ev):
			continue
		if ev == FightInput.EVADE_BACK \
				and d - int(m["lunge_mm"]) + Cfg.LEAN_BACK_MM < int(m["range_mm"]) + LEAN_SPARE_MM:
			continue # too close: it would still reach
		# Not the same way every time: the good ones know they're being read too.
		if _my_habit[ev - 1] > Cfg.HABIT_FREE / 2 and _roll(1000) < _lv("reads"):
			stale.append(ev)
		else:
			options.append(ev)
	if options.is_empty():
		options = stale
	# Against hook throwers prefer ducking hooks, otherwise mix it up.
	if _hooks() > HABIT_STRONG and options.has(FightInput.EVADE_DUCK) and _roll(2) == 0:
		return FightInput.DUCK
	return _evade_button(options[_roll(options.size())])


func _wrong_evade(move_id: int, d: int) -> int:
	for ev: int in range(1, 5):
		if MoveDB.punishes(move_id, ev):
			return _evade_button(ev)
	return _good_evade(move_id, d)


func _evade_button(ev: int) -> int:
	return FightInput.evade_bit(ev)


func _scheduled_buttons(frame: int) -> int:
	var out: int = 0
	var keep: Array = []
	for s: Array in _scheduled:
		var start: int = s[0]
		var hold: int = s[2]
		if frame >= start and frame < start + hold:
			out |= int(s[1])
		if frame < start + hold:
			keep.append(s)
	_scheduled = keep
	return out


## Distance (mm) at which this button's strike connects, including its step-in. With `f` (itself) given: thrown
## right now, so a push kick out of a walk counts with the extra reach of a momentum teep.
func _reach(buttons: int, f: Object = null) -> int:
	var id: int = FightInput.strike_from(buttons, buttons)
	if id == MoveDB.NONE:
		return 0
	var m: Dictionary = MoveDB.get_move(id)
	var extra: int = 0
	if f != null and f.vel_fwd >= Cfg.PRESSURE_VEL and f.still_frames < Cfg.PLANTED_FRAMES:
		extra = _walk_in_extra(id, f)
	return int(m["range_mm"]) + int(m["lunge_mm"]) + extra - 80


## What walking into it adds to this strike's reach: the momentum teep's, nothing for the others.
static func _walk_in_extra(id: int, f: Object) -> int:
	if id == MoveDB.NONE or not MoveDB.is_teep(id):
		return 0
	return int(Cfg.MOMENTUM_TEEP_REACH_MM[0 if id == MoveDB.TEEP else 1][f.weight_class])


func _pick_combo(f: Object, o: Object, d: int) -> void:
	_plan_started = false
	_fired_back = false
	# Saving energy: only cheap combos, unless he's wide open (worth spending on) or it gets greedy.
	var open: bool = o.is_gassed() or o.guard_broken > 0 or o.hitstun > 0 or o.off_pm() > OFF_PRESS_PM
	var cheap: bool = _conserving and not open and _roll(1000) < _lv("pacing")
	var weights: Array[int] = []
	var total: int = 0
	for c: Array in COMBOS:
		var w: int = 0
		if _can_afford(f, int((c[0] as Array)[0])) \
				and (not cheap or _combo_cost(c[0]) <= CONSERVE_COMBO_COST):
			w = _weight(c, d, f)
			if cheap and (int((c[0] as Array)[0]) == KNEE or int((c[0] as Array)[0]) == LKNEE):
				w /= 5 # one strike, but a dear one: hardly ever while saving energy
		weights.append(w)
		total += w
	if total == 0:
		return
	var pick: int = _roll(total)
	for k: int in COMBOS.size():
		pick -= weights[k]
		if pick < 0:
			_plan.clear()
			for b: int in COMBOS[k][0]:
				_plan.append(b)
			return


## Combo weight, adapted to the player.
func _weight(c: Array, d: int, f: Object) -> int:
	var w: int = int(c[1]) * 10
	var first: int = int((c[0] as Array)[0])
	# (Further out he has to walk in anyway, and a push kick out of a walk goes further.)
	if d <= _reach(first) + _walk_in_extra(FightInput.strike_from(first, first), f) + FAVOUR_STEP_MM:
		w *= 2
	# Chest to chest: short shots, not straight ones or kicks (they get smothered).
	if d < Cfg.INSIDE_START_MM:
		var first_id: int = FightInput.strike_from(first, first)
		if MoveDB.is_inside_strike(first_id):
			w *= 3
		elif MoveDB.is_kick(first_id):
			w /= 4
		else:
			w /= 2
	var buttons: Array = c[0]
	var has_lh: bool = buttons.has(LH)
	var has_rh: bool = buttons.has(RH)
	var has_up: bool = buttons.has(LU) or buttons.has(RU) or buttons.has(KNEE) \
		or buttons.has(LKNEE)
	var has_kick: bool = buttons.has(LEGK) or buttons.has(TEEP) or buttons.has(HK) or buttons.has(BK) \
		or buttons.has(LLK) or buttons.has(LBK) or buttons.has(LHK) or buttons.has(RTEEP) \
		or buttons.has(HTEEP) or buttons.has(RHTEEP)
	if has_lh or has_rh or has_up or buttons.has(HK) or buttons.has(LHK):
		w = w * _lv("power") / 100
	# Set traps for their favourite head movement.
	if has_lh:
		w += w * mini(3000, _evades[FightInput.EVADE_SLIP_LEFT]) / 1000
	if has_rh:
		w += w * mini(3000, _evades[FightInput.EVADE_SLIP_RIGHT]) / 1000
	if has_up:
		w += w * mini(3000, _evades[FightInput.EVADE_DUCK]) / 1000
	# Turtle: heavy guard damage (hooks, uppercuts, knee) to break the shell.
	if _turtle() and (has_lh or has_rh or has_up):
		w *= 3
	# Pressure fighter: teeps and single jabs to keep them off.
	if _pressure() and (buttons == [TEEP] or buttons == [RTEEP] or buttons == [J] or buttons == [HTEEP]):
		w *= 3
	# Runner: chop the legs.
	if _runner() and (buttons.has(LEGK) or buttons.has(LLK)):
		w *= 3
	# Kicker: get inside and work close.
	if _kicks() >= HABIT_STRONG and (has_lh or has_rh or has_up):
		w *= 2
	if has_kick and _kicks() >= HABIT_STRONG:
		w = w / 2
	return maxi(1, w)
