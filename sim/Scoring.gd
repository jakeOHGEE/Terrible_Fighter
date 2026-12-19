## Fight statistics and the three judges (10-point must system). Integers only, deterministic.
##
## Stats live in FightState.stats as one flat int array:
##   index = (fighter * Cfg.ROUNDS + (round - 1)) * STAT_COUNT + stat
## Judges' round scores live in FightState.cards:
##   index = (judge * Cfg.ROUNDS + (round - 1)) * 2 + fighter
extends RefCounted

const Cfg := preload("res://sim/FightConfig.gd")
const MoveDB := preload("res://sim/MoveDB.gd")

# ---- per fighter, per round
const THROWN: int = 0       # strikes started
const LANDED: int = 1       # clean hits
const SIG_THROWN: int = 2   # significant strikes thrown (power shots)
const SIG_LANDED: int = 3   # significant strikes landed (power shots: everything but jabs)
const HEAD: int = 4         # clean hits by zone
const BODY: int = 5
const LEGS: int = 6
const DAMAGE: int = 7       # damage dealt (clean hits + chip)
const KD: int = 8           # knockdowns scored
const AGGRESSION: int = 9   # frames pressing forward in range (effective aggression)
const CONTROL: int = 10     # frames holding the centre while the opponent is nearer the fence
const BLOCKED: int = 11     # your strikes the opponent blocked
const EVADED: int = 12      # your strikes the opponent slipped/ducked
const STAT_COUNT: int = 13
const STAT_NAMES: Array[String] = ["Strikes thrown", "Strikes landed", "Sig. thrown", "Sig. landed",
	"Head", "Body", "Legs", "Damage", "Knockdowns", "Aggression", "Ring control", "Blocked", "Slipped"]

const JUDGES: int = 3
const JUDGE_NAMES: Array[String] = ["Judge Reyes", "Judge Okafor", "Judge Lindqvist"]
# Each judge weighs the same criteria a little differently (all invented people), which is
# what makes split decisions possible. Points per unit:
#   damage, sig landed, landed, knockdown, aggression frame, control frame (x1/10)
const JUDGE_WEIGHTS: Array = [
	[10, 200, 40, 3000, 10, 5],   # damage-first
	[7, 220, 90, 2500, 10, 5],    # volume: rewards busy, accurate work
	[8, 200, 40, 2800, 30, 15],   # effective aggression and ring control
]
const EVEN_PERMILLE: int = 25        # within 2.5% of each other on points = 10-10
const DOMINANT_RATIO: int = 2500     # winner's points >= 2.5x loser's = 10-8

# Decision kinds (FightState.decision)
const DEC_NONE: int = 0
const DEC_UNANIMOUS: int = 1
const DEC_SPLIT: int = 2
const DEC_MAJORITY: int = 3
const DEC_DRAW: int = 4
const DEC_NAMES: Array[String] = ["", "UNANIMOUS DECISION", "SPLIT DECISION", "MAJORITY DECISION", "DRAW"]


static func stat_index(fighter: int, round: int, stat: int) -> int:
	return (fighter * Cfg.ROUNDS + (clampi(round, 1, Cfg.ROUNDS) - 1)) * STAT_COUNT + stat


static func card_index(judge: int, round: int, fighter: int) -> int:
	return (judge * Cfg.ROUNDS + (round - 1)) * 2 + fighter


static func new_stats() -> Array[int]:
	var a: Array[int] = []
	a.resize(2 * Cfg.ROUNDS * STAT_COUNT)
	a.fill(0)
	return a


static func new_cards() -> Array[int]:
	var a: Array[int] = []
	a.resize(JUDGES * Cfg.ROUNDS * 2)
	a.fill(0)
	return a


## Significant strikes: power shots (everything except the jab and body jab).
static func is_significant_move(move_id: int) -> bool:
	return move_id != MoveDB.JAB and move_id != MoveDB.BODY_JAB


static func total(stats: Array[int], fighter: int, stat: int, last_round: int) -> int:
	var n: int = 0
	for r: int in range(1, last_round + 1):
		n += stats[stat_index(fighter, r, stat)]
	return n


## One judge's points for one fighter in one round.
static func points(stats: Array[int], judge: int, round: int, fighter: int) -> int:
	var w: Array = JUDGE_WEIGHTS[judge]
	return (stats[stat_index(fighter, round, DAMAGE)] * int(w[0])
		+ stats[stat_index(fighter, round, SIG_LANDED)] * int(w[1])
		+ stats[stat_index(fighter, round, LANDED)] * int(w[2])
		+ stats[stat_index(fighter, round, KD)] * int(w[3])
		+ stats[stat_index(fighter, round, AGGRESSION)] * int(w[4]) / 10
		+ stats[stat_index(fighter, round, CONTROL)] * int(w[5]) / 10)


## 10-point must: [score P1, score P2] for one judge and one round.
static func score_round(stats: Array[int], judge: int, round: int) -> Array[int]:
	var p0: int = points(stats, judge, round, 0)
	var p1: int = points(stats, judge, round, 1)
	if absi(p0 - p1) * 1000 <= (p0 + p1) * EVEN_PERMILLE:
		return [10, 10]
	var w: int = 0 if p0 > p1 else 1
	var l: int = 1 - w
	var pw: int = maxi(p0, p1)
	var pl: int = mini(p0, p1)
	var loser_score: int = 9
	var kd_gap: int = stats[stat_index(w, round, KD)] - stats[stat_index(l, round, KD)]
	if kd_gap >= 2 or pw * 1000 >= maxi(1, pl) * DOMINANT_RATIO:
		loser_score = 8
	if kd_gap >= 3:
		loser_score = 7
	var out: Array[int] = [0, 0]
	out[w] = 10
	out[l] = loser_score
	return out


## Writes all three judges' scores for `round` into `cards`.
static func score_round_into(stats: Array[int], cards: Array[int], round: int) -> void:
	for j: int in JUDGES:
		var sc: Array[int] = score_round(stats, j, round)
		cards[card_index(j, round, 0)] = sc[0]
		cards[card_index(j, round, 1)] = sc[1]


static func judge_total(cards: Array[int], judge: int, fighter: int, last_round: int) -> int:
	var n: int = 0
	for r: int in range(1, last_round + 1):
		n += cards[card_index(judge, r, fighter)]
	return n


## [winner (0, 1 or 2 = draw), decision kind] from the scored rounds.
static func decide(cards: Array[int], last_round: int) -> Array[int]:
	var votes: Array[int] = [0, 0, 0] # P1, P2, draw
	for j: int in JUDGES:
		var a: int = judge_total(cards, j, 0, last_round)
		var b: int = judge_total(cards, j, 1, last_round)
		votes[0 if a > b else (1 if b > a else 2)] += 1
	for w: int in 2:
		if votes[w] == 3:
			return [w, DEC_UNANIMOUS]
		if votes[w] == 2 and votes[1 - w] == 1:
			return [w, DEC_SPLIT]
		if votes[w] == 2 and votes[2] == 1:
			return [w, DEC_MAJORITY]
	return [2, DEC_DRAW] # majority draw, split draw or unanimous draw
