## The complete state of a fight. Copying this object is a full save state:
## rollback netcode = restore an old copy and re-run step() with corrected inputs.
extends RefCounted

const Cfg := preload("res://sim/FightConfig.gd")
const FighterState := preload("res://sim/FighterState.gd")
const SimRng := preload("res://sim/SimRng.gd")
const Scoring := preload("res://sim/Scoring.gd")

const RESULT_NONE: int = 0
const RESULT_KO: int = 1
const RESULT_TKO: int = 2
const RESULT_DECISION: int = 3

## Adds to one fighter's stat for the current round.
func add_stat(fighter: int, stat: int, amount: int = 1) -> void:
	stats[Scoring.stat_index(fighter, round, stat)] += amount

var frame: int = 0
var round: int = 1
var round_frames_left: int = Cfg.ROUND_FRAMES
var break_frames_left: int = 0  # > 0 while fighters are in their corners between rounds
var break_walk: int = 0         # > 0 after the bell until both are in their corners (then the break's own clock runs)
var hitstop: int = 0            # frames left of impact freeze
var kd_reset: int = 0           # > 0 after a knockdown until both are back in their corners (clock stopped)
var kd_reset_ready: int = 0     # frames both have stood at their corner marks
var rng_state: int = 1
var winner: int = -1        # -1 fighting, 0 = P1, 1 = P2, 2 = draw
var result: int = RESULT_NONE
var fighters: Array = [FighterState.new(), FighterState.new()]
var stats: Array[int] = Scoring.new_stats()  # see Scoring.gd for the layout
var cards: Array[int] = Scoring.new_cards()  # judges' round scores
var rounds_scored: int = 0
var decision: int = 0                        # Scoring.DEC_* when it went to the judges
var after_ko: int = 0           # > 0 just after a knockout: the winner may still be punching (Cfg.AFTER_KO_FRAMES)
var after_punches: int = 0      # how many he has thrown since (or since the last knockdown: Cfg.KD_FOLLOW_PUNCHES)


func setup(seed_value: int) -> void:
	frame = 0
	round = 1
	round_frames_left = Cfg.ROUND_FRAMES
	break_frames_left = 0
	break_walk = 0
	hitstop = 0
	kd_reset = 0
	kd_reset_ready = 0
	rng_state = SimRng.next(seed_value)
	winner = -1
	result = RESULT_NONE
	fighters = [FighterState.new(), FighterState.new()]
	stats = Scoring.new_stats()
	cards = Scoring.new_cards()
	rounds_scored = 0
	decision = 0
	after_ko = 0
	after_punches = 0
	place_fighters()


## Puts both fighters back at their starting marks (fight start and every new round).
func place_fighters() -> void:
	for f: Object in fighters:
		f.vel_fwd = 0
		f.vel_side = 0
		f.walk_t = 0
	for i: int in 2:
		var at: Array[int] = start_mark(i)
		fighters[i].pos_x = at[0]
		fighters[i].pos_y = at[1]


## Where fighter i starts a round.
static func start_mark(i: int) -> Array[int]:
	return [0, Cfg.START_DISTANCE_MM / 2 if i == 0 else -(Cfg.START_DISTANCE_MM / 2)]


## Where fighter i rests between rounds.
static func rest_mark(i: int) -> Array[int]:
	return [0, Cfg.REST_MM if i == 0 else -Cfg.REST_MM]


## Where fighter i stands for a reset after a knockdown (its own side of the cage).
static func corner_mark(i: int) -> Array[int]:
	return [0, Cfg.CORNER_RESET_MM if i == 0 else -Cfg.CORNER_RESET_MM]


func duplicate_state() -> Object:
	var c: Object = get_script().new()
	c.copy_from(self)
	return c


func copy_from(o: Object) -> void:
	frame = o.frame
	round = o.round
	round_frames_left = o.round_frames_left
	break_frames_left = o.break_frames_left
	break_walk = o.break_walk
	hitstop = o.hitstop
	kd_reset = o.kd_reset
	kd_reset_ready = o.kd_reset_ready
	rng_state = o.rng_state
	winner = o.winner
	result = o.result
	stats = o.stats.duplicate()
	cards = o.cards.duplicate()
	rounds_scored = o.rounds_scored
	decision = o.decision
	after_ko = o.after_ko
	after_punches = o.after_punches
	for i: int in 2:
		fighters[i].copy_from(o.fighters[i])


## Seeded roll in [0, 999]. The only source of randomness the sim may use.
func roll_permille() -> int:
	rng_state = SimRng.next(rng_state)
	return rng_state % 1000


## 32-bit checksum of everything. Two machines with equal checksums have identical fights.
func checksum() -> int:
	var h: int = 2166136261
	for v: int in [frame, round, round_frames_left, break_frames_left, hitstop, rng_state, winner, result,
			kd_reset, kd_reset_ready, break_walk, after_ko, after_punches]:
		h = SimRng.hash_int(h, v)
	for f: Object in fighters:
		for v: int in f.to_ints():
			h = SimRng.hash_int(h, v)
	for v: int in stats:
		h = SimRng.hash_int(h, v)
	for v: int in cards:
		h = SimRng.hash_int(h, v)
	h = SimRng.hash_int(h, rounds_scored)
	h = SimRng.hash_int(h, decision)
	return h
