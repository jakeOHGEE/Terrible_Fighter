## How every strike LOOKS, as key poses. Edit the numbers here to change a punch's arc or a
## kick's chamber: no other code needs to change. Presentation only: the sim decides when a
## strike starts, lands and ends, and these poses are stretched to fit those frames, so nothing
## in here can change hit timing, damage or any fight result.
##
## ---- The strike clock "s" ----------------------------------------------------------------
##   s = 0   the button press (strike starts from the guard)
##   s = 1   end of the wind-up: the first frame the strike can hit (impact pose)
##   s = 2   end of the active frames
##   s = 3   end of recovery: back in the guard
## Each stretch takes as many frames as the move has (MoveDB windup / active / recovery), so a
## faster wind-up in a combo just plays the same keys faster.
##
## ---- Tracks ------------------------------------------------------------------------------
## Each move has tracks: "lead_hand", "rear_hand", "lead_foot", "rear_foot" (positions), and
## "rot" / "off" (torso turn in radians x/y/z, hips offset in metres). A track that's missing
## stays at rest (the guard, the planted foot, or no turn/offset).
## Body tracks ("rot", "off") play BODY_LEAD_FRAMES early: hips and shoulders turn just before
## the fist arrives (the kinetic chain).
##
## ---- Keys ---------------------------------------------------------------------------------
## A track is a list of keys in time order. Each key:
##   "s":    when (strike clock, 0..3)
##   "p":    position (body space: x = toward the rear side, y = up from the canvas... for
##           hands/feet; -z = toward the opponent)
##   "z":    optional, adds z * reach to p.z, where reach = -(the move's range - 0.3 m): use 1.0
##           to put the fist exactly at the move's range whatever its range is
##   "mix":  optional, 0..1+: only go this fraction of the way from rest to p (0.2 = start
##           moving off the guard; 1.04 = a touch past the impact pose)
##   "ease": how the motion INTO this key is timed: "linear", "in", "out", "out3" (fast start,
##           soft landing), "snap" (leaves at once, then snaps in: the punch feel), "inout"
##           (default)
##   "via":  optional control point the path bends through (with "vz" like "z") - arcs for
##           hooks and roundhouse kicks
##   "face": optional, true = p (and via) are measured facing the opponent, not turned with the
##           torso. For a fist or a posting hand that must go where the opponent is while the
##           shoulders turn a long way underneath it
## A strike thrown out of another one starts from where that one left the body (`from` in
## sample()), not from the guard: the turn of a cross is the coil of the hook after it.
## Before the first key the track starts at rest at s = 0. After the last key it holds until
## s = 2 (the active frames), then eases back to rest by s = 3.
##
## ---- "poles" -------------------------------------------------------------------------------
## Which way the elbows / knees point during the move (lead_elbow, rear_elbow, lead_knee,
## rear_knee). Joint limits in FighterRig still apply on top, so nothing can bend backwards.
extends RefCounted

const MoveDB := preload("res://sim/MoveDB.gd")

const BODY_LEAD_FRAMES: float = 2.0
## The chain inside the body: the hips start this many frames before the torso and the shoulders
## this many after it, so every strike runs feet - hips - chest - shoulder - fist (and unwinds in
## the same order).
const HIP_LEAD_FRAMES: float = 1.5
const SHOULDER_LAG_FRAMES: float = 1.0
const REST_EASE: String = "inout"

const CHIN_LEAD: Vector3 = Vector3(-0.1, 0.72, -0.2)   # off hand tucked to the chin
const CHIN_REAR: Vector3 = Vector3(0.09, 0.71, -0.17)
const FOOT_LEAD: Vector3 = Vector3(-0.18, 0.07, -0.29)
const FOOT_REAR: Vector3 = Vector3(0.19, 0.07, 0.31)

## Off hand covers the chin for the whole strike. It takes nearly half the wind-up to get there: in a
## combination it is the hand that just punched, and it comes home as the other one goes.
const COVER_REAR: Array = [{"s": 0.55, "p": CHIN_REAR, "mix": 0.8, "ease": "inout"},
	{"s": 2.5, "p": CHIN_REAR, "mix": 0.8}]
## Kicking with the lead leg drops the lead side of the guard, so fighters bring that glove up
## tight to the chin (looks right; the sim doesn't treat it as a block).
const CHIN_GUARD_LEAD: Array = [{"s": 0.45, "p": Vector3(-0.07, 0.74, -0.15), "mix": 0.9, "ease": "inout"},
	{"s": 2.6, "p": Vector3(-0.07, 0.74, -0.15), "mix": 0.9}]
const COVER_LEAD: Array = [{"s": 0.55, "p": CHIN_LEAD, "mix": 0.8, "ease": "inout"},
	{"s": 2.5, "p": CHIN_LEAD, "mix": 0.8}]

## Round kicks: the lead hand reaches out toward the opponent as the knee comes up (it measures the
## distance and hides the kick), the rear arm swings down and back against the leg.
const POST_LEAD: Array = [{"s": 0.55, "p": Vector3(-0.14, 0.62, -0.5), "face": true, "ease": "inout"},
	{"s": 1.0, "p": Vector3(-0.2, 0.62, -0.46), "face": true}, {"s": 2.0, "p": Vector3(-0.16, 0.66, -0.34), "face": true},
	{"s": 2.6, "p": CHIN_LEAD, "mix": 0.8}]
const SWING_REAR: Vector3 = Vector3(0.3, -0.02, 0.12)
const SWING_ELBOW: Vector3 = Vector3(0.6, -0.1, 1)
## Body and head kicks: which way the knee points once the leg is up ("..._knee_up" poles). The hips have
## turned over, so the knee leads from the inside and the shin whips round from outside it. Never point
## these along the kick (forward / up): the leg lies on that line, and the knee then flips under it.
const KNEE_UP_REAR: Vector3 = Vector3(-1, 0.7, 0)
const KNEE_UP_LEAD: Vector3 = Vector3(1, 0.7, 0)
## Lead-leg kicks: the rear hand stays home but opens a little against the turn.
const COUNTER_REAR: Array = [{"s": 0.45, "p": CHIN_REAR, "mix": 0.8, "ease": "inout"},
	{"s": 1.0, "p": Vector3(0.2, 0.6, -0.24)}, {"s": 2.0, "p": Vector3(0.2, 0.6, -0.24)}, {"s": 2.5, "p": CHIN_REAR, "mix": 0.8}]

const MOVES: Dictionary = {
	MoveDB.JAB: {
		# Side-on: the lead shoulder is pushed out ahead of the chin (it comes up to cover it) and the
		# front foot takes the weight. No loading phase: a jab that winds up is a jab you can see.
		"lead_hand": [
			{"s": 1.0, "p": Vector3(-0.04, 0.66, 0), "z": 1.0, "face": true, "ease": "snap"},
			{"s": 1.6, "p": Vector3(-0.04, 0.66, 0), "z": 1.0, "face": true, "mix": 1.04},
			{"s": 2.0, "p": Vector3(-0.04, 0.66, 0), "z": 1.0, "face": true},
			{"s": 2.65, "p": Vector3(-0.13, 0.62, -0.3), "mix": 0.0, "ease": "out"}], # hand is home before the body
		"rear_hand": COVER_REAR,
		"rot": [{"s": 1.0, "p": Vector3(-0.06, -0.3, -0.05), "ease": "snap"},
			{"s": 2.0, "p": Vector3(-0.07, -0.34, -0.06)}, {"s": 2.6, "p": Vector3(-0.02, 0.05, 0.0)}],
		"off": [{"s": 1.0, "p": Vector3(-0.025, -0.035, -0.06), "ease": "snap"},
			{"s": 2.0, "p": Vector3(-0.03, -0.04, -0.065)}, {"s": 2.65, "p": Vector3(0.0, -0.012, 0.012)}],
		"poles": {"lead_elbow": Vector3(-0.8, -0.9, 0.1)},
	},
	MoveDB.BODY_JAB: {
		# Level change: the knees bend and the chest folds over the front thigh, so the punch still
		# travels straight from the shoulder.
		"lead_hand": [
			{"s": 1.0, "p": Vector3(-0.04, 0.3, 0.05), "z": 1.0, "face": true, "ease": "snap"},
			{"s": 1.6, "p": Vector3(-0.04, 0.3, 0.05), "z": 1.0, "face": true, "mix": 1.04},
			{"s": 2.0, "p": Vector3(-0.04, 0.3, 0.05), "z": 1.0, "face": true},
			{"s": 2.7, "p": Vector3(-0.13, 0.62, -0.3), "mix": 0.0, "ease": "out"}],
		"rear_hand": COVER_REAR,
		"rot": [{"s": 1.0, "p": Vector3(-0.27, -0.34, -0.05), "ease": "snap"},
			{"s": 2.0, "p": Vector3(-0.29, -0.4, -0.06)}, {"s": 2.65, "p": Vector3(-0.07, 0.05, 0.0)}],
		"off": [{"s": 1.0, "p": Vector3(-0.03, -0.17, -0.08), "ease": "snap"},
			{"s": 2.0, "p": Vector3(-0.035, -0.18, -0.085)}, {"s": 2.7, "p": Vector3(0.0, -0.04, 0.01)}],
		"poles": {"lead_elbow": Vector3(-0.8, -0.9, 0.1)},
	},
	MoveDB.CROSS: {
		# Load onto the rear leg for a beat, then the rear hip and shoulder come all the way through:
		# at impact the rear shoulder is in front, the weight on a bent front knee, the head off the
		# centre line over that knee.
		"rear_hand": [
			{"s": 1.0, "p": Vector3(0.02, 0.66, 0), "z": 1.0, "face": true, "ease": "snap"},
			{"s": 1.6, "p": Vector3(0.02, 0.66, 0), "z": 1.0, "face": true, "mix": 1.04},
			{"s": 2.0, "p": Vector3(0.02, 0.66, 0), "z": 1.0, "face": true},
			{"s": 2.65, "p": Vector3(0.12, 0.62, -0.2), "mix": 0.0, "ease": "out"}],
		"lead_hand": COVER_LEAD,
		"rot": [{"s": 0.3, "p": Vector3(-0.02, -0.14, -0.04), "ease": "out"},
			{"s": 1.0, "p": Vector3(-0.15, 0.78, 0.09), "ease": "snap"},
			{"s": 2.0, "p": Vector3(-0.17, 0.88, 0.1)}, {"s": 2.65, "p": Vector3(-0.05, 0.06, 0.02)}],
		"off": [{"s": 0.3, "p": Vector3(0.02, -0.035, 0.025), "ease": "out"},
			{"s": 1.0, "p": Vector3(-0.045, -0.05, -0.12), "ease": "snap"},
			{"s": 2.0, "p": Vector3(-0.05, -0.055, -0.13)}, {"s": 2.7, "p": Vector3(0.0, -0.02, 0.0)}],
		"poles": {"rear_elbow": Vector3(0.7, -1, 0.1)},
	},
	MoveDB.BODY_CROSS: {
		"rear_hand": [
			{"s": 1.0, "p": Vector3(0.02, 0.3, 0.05), "z": 1.0, "face": true, "ease": "snap"},
			{"s": 1.6, "p": Vector3(0.02, 0.3, 0.05), "z": 1.0, "face": true, "mix": 1.04},
			{"s": 2.0, "p": Vector3(0.02, 0.3, 0.05), "z": 1.0, "face": true},
			{"s": 2.7, "p": Vector3(0.12, 0.62, -0.2), "mix": 0.0, "ease": "out"}],
		"lead_hand": COVER_LEAD,
		"rot": [{"s": 0.3, "p": Vector3(-0.1, -0.12, -0.04), "ease": "out"},
			{"s": 1.0, "p": Vector3(-0.32, 0.68, 0.07), "ease": "snap"},
			{"s": 2.0, "p": Vector3(-0.34, 0.77, 0.08)}, {"s": 2.7, "p": Vector3(-0.1, 0.06, 0.02)}],
		"off": [{"s": 0.3, "p": Vector3(0.02, -0.09, 0.02), "ease": "out"},
			{"s": 1.0, "p": Vector3(-0.045, -0.19, -0.1), "ease": "snap"},
			{"s": 2.0, "p": Vector3(-0.05, -0.2, -0.11)}, {"s": 2.7, "p": Vector3(0.0, -0.05, 0.0)}],
		"poles": {"rear_elbow": Vector3(0.7, -1, 0.1)},
	},
	MoveDB.LEAD_HOOK: {
		# Coil: the weight sinks onto the front leg and the lead shoulder drops back. Then the lead hip
		# and shoulder whip round TOWARD the opponent (turn is negative: lead side comes forward) and
		# carry a bent arm across; the weight ends on the rear leg. The fist rides on the turn, the arm
		# hardly opens: a hook thrown with a straight arm looks like a flailing swing.
		"lead_hand": [
			{"s": 0.42, "p": Vector3(-0.34, 0.58, -0.2), "ease": "out"},
			{"s": 1.0, "p": Vector3(0.06, 0.6, -0.44), "face": true, "ease": "out3",
				"via": Vector3(-0.44, 0.58, -0.4)},
			{"s": 2.0, "p": Vector3(0.12, 0.6, -0.4), "face": true},
			{"s": 2.7, "p": Vector3(-0.13, 0.62, -0.3), "mix": 0.0, "ease": "inout"}],
		"rear_hand": COVER_REAR,
		"rot": [{"s": 0.42, "p": Vector3(-0.07, 0.26, 0.1), "ease": "out"},
			{"s": 1.0, "p": Vector3(-0.02, -0.72, -0.07), "ease": "out3"},
			{"s": 2.0, "p": Vector3(0.0, -0.86, -0.09)}, {"s": 2.7, "p": Vector3(-0.02, -0.08, 0.0)}],
		"off": [{"s": 0.42, "p": Vector3(-0.05, -0.06, -0.03), "ease": "out"},
			{"s": 1.0, "p": Vector3(0.02, -0.035, -0.09), "ease": "out3"},
			{"s": 2.0, "p": Vector3(0.035, -0.04, -0.075)}, {"s": 2.7, "p": Vector3(0.0, -0.02, 0.0)}],
		"poles": {"lead_elbow": Vector3(-1, 0, 0.25)}, # elbow level with the shoulders
	},
	MoveDB.REAR_HOOK: {
		# The same from the back leg: coil over the rear hip, then the rear side comes all the way round.
		"rear_hand": [
			{"s": 0.42, "p": Vector3(0.36, 0.57, -0.14), "ease": "out"},
			{"s": 1.0, "p": Vector3(-0.06, 0.6, -0.42), "face": true, "ease": "out3",
				"via": Vector3(0.44, 0.6, -0.38)},
			{"s": 2.0, "p": Vector3(-0.12, 0.58, -0.38), "face": true},
			{"s": 2.7, "p": Vector3(0.12, 0.62, -0.2), "mix": 0.0, "ease": "inout"}],
		"lead_hand": COVER_LEAD,
		"rot": [{"s": 0.42, "p": Vector3(-0.05, -0.28, -0.1), "ease": "out"},
			{"s": 1.0, "p": Vector3(-0.1, 0.82, 0.1), "ease": "out3"},
			{"s": 2.0, "p": Vector3(-0.12, 0.98, 0.12)}, {"s": 2.7, "p": Vector3(-0.04, 0.1, 0.02)}],
		"off": [{"s": 0.42, "p": Vector3(0.04, -0.06, 0.03), "ease": "out"},
			{"s": 1.0, "p": Vector3(-0.045, -0.045, -0.11), "ease": "out3"},
			{"s": 2.0, "p": Vector3(-0.055, -0.05, -0.12)}, {"s": 2.7, "p": Vector3(0.0, -0.02, 0.0)}],
		"poles": {"rear_elbow": Vector3(1, 0, 0.25)}, # elbow level with the shoulders
	},
	MoveDB.LEAD_UPPERCUT: {
		# Dip over the front knee with the hand dropping, then the legs straighten and drive it up
		# under the chin; the fist carries on upward after it lands.
		"lead_hand": [
			{"s": 0.42, "p": Vector3(-0.17, 0.24, -0.2), "ease": "inout"},
			{"s": 1.0, "p": Vector3(-0.03, 0.66, 0.05), "z": 0.8, "face": true, "ease": "out3",
				"via": Vector3(-0.1, 0.22, -0.4)},
			{"s": 2.0, "p": Vector3(0.0, 0.76, 0.1), "z": 0.8, "face": true},
			{"s": 2.7, "p": Vector3(-0.13, 0.62, -0.3), "mix": 0.0, "ease": "inout"}],
		"rear_hand": COVER_REAR,
		"rot": [{"s": 0.42, "p": Vector3(-0.17, 0.2, 0.14), "ease": "out"},
			{"s": 1.0, "p": Vector3(0.05, -0.48, -0.08), "ease": "out3"},
			{"s": 2.0, "p": Vector3(0.1, -0.58, -0.12)}, {"s": 2.7, "p": Vector3(0.0, -0.04, 0.0)}],
		"off": [{"s": 0.42, "p": Vector3(-0.05, -0.13, -0.02), "ease": "out"},
			{"s": 1.0, "p": Vector3(0.0, 0.0, -0.09), "ease": "out3"},
			{"s": 2.0, "p": Vector3(0.01, 0.015, -0.09)}, {"s": 2.7, "p": Vector3(0.0, -0.015, 0.0)}],
		"poles": {"lead_elbow": Vector3(-0.5, -1, 0.3)},
	},
	MoveDB.REAR_UPPERCUT: {
		# The one in the reference fight: the rear shoulder sinks and the hand drops to the hip, then
		# the back leg drives the whole rear side through - hips, back and shoulder turned right over
		# at impact, back leg long behind him on its toes.
		"rear_hand": [
			{"s": 0.42, "p": Vector3(0.22, 0.16, -0.1), "ease": "inout"},
			{"s": 1.0, "p": Vector3(0.03, 0.66, 0.05), "z": 0.8, "face": true, "ease": "out3",
				"via": Vector3(0.14, 0.14, -0.4)},
			{"s": 2.0, "p": Vector3(0.0, 0.78, 0.1), "z": 0.8, "face": true},
			{"s": 2.7, "p": Vector3(0.12, 0.62, -0.2), "mix": 0.0, "ease": "inout"}],
		"lead_hand": COVER_LEAD,
		"rot": [{"s": 0.42, "p": Vector3(-0.15, -0.26, -0.18), "ease": "out"},
			{"s": 1.0, "p": Vector3(-0.04, 0.82, 0.08), "ease": "out3"},
			{"s": 2.0, "p": Vector3(0.02, 0.98, 0.12)}, {"s": 2.7, "p": Vector3(-0.02, 0.1, 0.02)}],
		"off": [{"s": 0.42, "p": Vector3(0.04, -0.14, 0.02), "ease": "out"},
			{"s": 1.0, "p": Vector3(-0.045, -0.03, -0.13), "ease": "out3"},
			{"s": 2.0, "p": Vector3(-0.05, -0.02, -0.14)}, {"s": 2.7, "p": Vector3(0.0, -0.02, 0.0)}],
		"poles": {"rear_elbow": Vector3(0.5, -1, 0.3)},
	},
	MoveDB.TEEP: {
		# Knee up in front, then push the sole straight out: the hips go forward under a chest that
		# leans back, the lead arm drops along the leg to balance it.
		"lead_foot": [
			{"s": 0.45, "p": Vector3(-0.12, 0.65, -0.35), "ease": "out"},
			{"s": 1.0, "p": Vector3(-0.08, 0.95, 0.05), "z": 1.0, "ease": "out3"},
			{"s": 2.0, "p": Vector3(-0.08, 0.95, 0.05), "z": 1.0},
			{"s": 2.45, "p": Vector3(-0.12, 0.6, -0.36), "ease": "inout"}], # knee back in before the foot goes down
		"lead_hand": [{"s": 1.0, "p": Vector3(-0.3, 0.34, -0.22), "mix": 0.8, "ease": "inout"},
			{"s": 2.0, "p": Vector3(-0.3, 0.34, -0.22), "mix": 0.8}],
		"rear_hand": COVER_REAR,
		"rot": [{"s": 0.45, "p": Vector3(0.14, -0.08, 0)}, {"s": 1.0, "p": Vector3(0.34, -0.2, 0), "ease": "out3"},
			{"s": 2.0, "p": Vector3(0.35, -0.22, 0)}, {"s": 2.6, "p": Vector3(0.05, 0.0, 0)}],
		"off": [{"s": 0.4, "p": Vector3(0.03, -0.03, 0.03), "ease": "out"},
			{"s": 1.0, "p": Vector3(0.02, 0.04, -0.12), "ease": "out3"}, {"s": 2.0, "p": Vector3(0.02, 0.04, -0.12)},
			{"s": 2.6, "p": Vector3(0.01, -0.02, -0.02)}], # drive the hips through it
		"poles": {"lead_knee": Vector3(0, 1, -0.6)},
	},
	MoveDB.REAR_TEEP: {
		# Back knee comes up through the middle, the hips square up to the opponent and the sole
		# drives straight out along the centre line. The rear hand drops back to counterbalance.
		"rear_foot": [
			{"s": 0.45, "p": Vector3(0.08, 0.65, -0.3), "ease": "out"},
			{"s": 1.0, "p": Vector3(0.02, 0.95, 0.05), "z": 1.0, "ease": "out3"},
			{"s": 2.0, "p": Vector3(0.02, 0.95, 0.05), "z": 1.0},
			{"s": 2.45, "p": Vector3(0.08, 0.6, -0.3), "ease": "inout"}],
		"rear_hand": [{"s": 1.0, "p": Vector3(0.38, 0.16, 0.1), "mix": 0.85, "ease": "inout"},
			{"s": 2.0, "p": Vector3(0.38, 0.16, 0.1), "mix": 0.85}],
		"lead_hand": COVER_LEAD,
		"rot": [{"s": 0.45, "p": Vector3(0.12, 0.25, 0)}, {"s": 1.0, "p": Vector3(0.34, 0.52, 0.04), "ease": "out3"},
			{"s": 2.0, "p": Vector3(0.35, 0.56, 0.05)}, {"s": 2.6, "p": Vector3(0.06, 0.2, 0)}],
		"off": [{"s": 0.4, "p": Vector3(-0.04, -0.03, -0.02), "ease": "out"},
			{"s": 1.0, "p": Vector3(-0.03, 0.04, -0.16), "ease": "out3"}, {"s": 2.0, "p": Vector3(-0.03, 0.04, -0.16)},
			{"s": 2.6, "p": Vector3(-0.02, -0.02, -0.03)}], # whole hip behind it
		"poles": {"rear_knee": Vector3(0, 1, -0.6)},
	},
	MoveDB.LEAD_HIGH_TEEP: {
		# The front knee comes right up to the chest first, then the shin opens and the sole goes straight at
		# the face. He makes the height with his hips and his back: hips up and through, chest well back over
		# a standing leg that comes up on its ball, rear hand home, lead arm down along the thigh to balance.
		"lead_foot": [
			{"s": 0.55, "p": Vector3(-0.13, 0.86, -0.34), "ease": "inout"},
			{"s": 1.0, "p": Vector3(-0.05, 1.5, 0.12), "z": 1.0, "ease": "out3"},
			{"s": 2.0, "p": Vector3(-0.05, 1.5, 0.12), "z": 1.0},
			{"s": 2.4, "p": Vector3(-0.13, 0.84, -0.4), "ease": "inout"}, # back the way it went: knee first
			{"s": 2.72, "p": Vector3(-0.17, 0.36, -0.36), "ease": "inout"}],
		"lead_hand": [{"s": 1.0, "p": Vector3(-0.36, 0.26, -0.1), "mix": 0.9, "ease": "inout"},
			{"s": 2.0, "p": Vector3(-0.36, 0.26, -0.1), "mix": 0.9}],
		"rear_hand": COVER_REAR,
		"rot": [{"s": 0.4, "p": Vector3(0.06, -0.06, 0.02), "ease": "out"}, {"s": 1.0, "p": Vector3(0.58, -0.3, -0.05), "ease": "out3"},
			{"s": 2.0, "p": Vector3(0.58, -0.32, -0.05)}, {"s": 2.6, "p": Vector3(0.1, -0.04, 0)}],
		"off": [{"s": 0.35, "p": Vector3(0.04, -0.045, 0.05), "ease": "out"},
			{"s": 1.0, "p": Vector3(0.05, 0.1, -0.11), "ease": "out3"}, {"s": 2.0, "p": Vector3(0.05, 0.1, -0.11)},
			{"s": 2.6, "p": Vector3(0.02, -0.02, -0.01)}],
		"poles": {"lead_knee": Vector3(-0.1, 1, -0.5), "lead_elbow": Vector3(-0.7, -0.7, 0.8)},
	},
	MoveDB.REAR_HIGH_TEEP: {
		# From the back leg it has further to come: the weight rolls onto the front leg, the knee swings up
		# through the middle, the hips turn square behind it and the whole back side reaches. The rear arm is
		# thrown down and back, the lead hand stays on the chin.
		"rear_foot": [
			{"s": 0.3, "p": Vector3(0.18, 0.3, 0.2), "ease": "out"},
			{"s": 0.62, "p": Vector3(0.12, 0.88, -0.3), "ease": "inout"},
			{"s": 1.0, "p": Vector3(0.0, 1.5, 0.12), "z": 1.0, "ease": "out3"},
			{"s": 2.0, "p": Vector3(0.0, 1.5, 0.12), "z": 1.0},
			{"s": 2.4, "p": Vector3(0.12, 0.84, -0.36), "ease": "inout"},
			{"s": 2.72, "p": Vector3(0.18, 0.34, 0.06), "ease": "inout"}],
		"rear_hand": [{"s": 1.0, "p": Vector3(0.4, 0.12, 0.08), "mix": 0.9, "ease": "inout"},
			{"s": 2.0, "p": Vector3(0.4, 0.12, 0.08), "mix": 0.9}],
		"lead_hand": COVER_LEAD,
		"rot": [{"s": 0.4, "p": Vector3(-0.02, 0.1, -0.02), "ease": "out"}, {"s": 1.0, "p": Vector3(0.58, 0.58, 0.07), "ease": "out3"},
			{"s": 2.0, "p": Vector3(0.6, 0.62, 0.08)}, {"s": 2.6, "p": Vector3(0.1, 0.22, 0.02)}],
		"off": [{"s": 0.35, "p": Vector3(-0.05, -0.05, -0.05), "ease": "out"},
			{"s": 1.0, "p": Vector3(-0.07, 0.1, -0.2), "ease": "out3"}, {"s": 2.0, "p": Vector3(-0.07, 0.1, -0.21)},
			{"s": 2.6, "p": Vector3(-0.03, -0.02, -0.03)}],
		"poles": {"rear_knee": Vector3(0.1, 1, -0.5), "rear_elbow": Vector3(0.7, -0.7, 0.8)},
	},
	MoveDB.PUSH_OFF: {
		# He sinks, both hands come in under his chin with the elbows down, then the back leg drives and both
		# arms go out together, palms first (FighterRig._push_aim puts them on the chest). The weight ends
		# over the front foot; hands and hips come home together.
		"lead_hand": [{"s": 0.45, "p": Vector3(-0.13, 0.47, -0.2), "face": true, "ease": "out"},
			{"s": 1.0, "p": Vector3(-0.1, 0.42, 0.14), "z": 1.0, "face": true, "ease": "out3"},
			{"s": 2.0, "p": Vector3(-0.1, 0.42, 0.0), "z": 1.0, "face": true},
			{"s": 2.7, "p": Vector3(-0.13, 0.62, -0.3), "mix": 0.0, "ease": "inout"}],
		"rear_hand": [{"s": 0.45, "p": Vector3(0.13, 0.46, -0.17), "face": true, "ease": "out"},
			{"s": 1.0, "p": Vector3(0.1, 0.42, 0.14), "z": 1.0, "face": true, "ease": "out3"},
			{"s": 2.0, "p": Vector3(0.1, 0.42, 0.0), "z": 1.0, "face": true},
			{"s": 2.7, "p": Vector3(0.12, 0.62, -0.2), "mix": 0.0, "ease": "inout"}],
		"rot": [{"s": 0.4, "p": Vector3(0.05, 0.0, 0), "ease": "out"}, {"s": 1.0, "p": Vector3(-0.17, 0.1, 0), "ease": "out3"},
			{"s": 2.0, "p": Vector3(-0.26, 0.13, 0)}, {"s": 2.65, "p": Vector3(-0.03, 0.02, 0)}],
		"off": [{"s": 0.4, "p": Vector3(0.01, -0.08, 0.05), "ease": "out"},
			{"s": 1.0, "p": Vector3(-0.02, -0.05, -0.1), "ease": "out3"}, {"s": 2.0, "p": Vector3(-0.03, -0.045, -0.18)},
			{"s": 2.7, "p": Vector3(0.0, -0.02, 0.0)}],
		"poles": {"lead_elbow": Vector3(-0.6, -1, 0.2), "rear_elbow": Vector3(0.6, -1, 0.2)},
	},
	MoveDB.REAR_LEG_KICK: {
		# Roundhouse: the weight goes onto the front leg, the knee leads with the shin hanging behind
		# it, then the hip turns over and the shin sweeps into the thigh. The lead hand posts toward
		# the opponent and the rear arm swings down and back against the leg.
		"rear_foot": [
			{"s": 0.4, "p": Vector3(0.36, 0.48, 0.18), "ease": "inout"},
			{"s": 1.0, "p": Vector3(-0.12, 0.5, 0.15), "z": 1.0, "ease": "out3",
				"via": Vector3(0.55, 0.55, 0.0825), "vz": 0.55},
			{"s": 2.0, "p": Vector3(-0.12, 0.5, 0.15), "z": 1.0},
			{"s": 2.45, "p": Vector3(0.22, 0.42, -0.08), "ease": "inout"}],
		"rear_hand": [{"s": 1.0, "p": SWING_REAR, "mix": 0.9, "ease": "inout"},
			{"s": 2.0, "p": SWING_REAR, "mix": 0.9}],
		"lead_hand": POST_LEAD,
		"rot": [{"s": 0.35, "p": Vector3(-0.05, -0.1, -0.03), "ease": "out"},
			{"s": 1.0, "p": Vector3(0.02, 0.98, 0.26), "ease": "out3"},
			{"s": 2.0, "p": Vector3(0.03, 1.06, 0.28)}, {"s": 2.6, "p": Vector3(-0.02, 0.18, 0.04)}],
		# Weight goes onto the front leg first: it bends, then the hips turn over on top of it.
		"off": [{"s": 0.35, "p": Vector3(-0.06, -0.06, -0.05), "ease": "out"},
			{"s": 1.0, "p": Vector3(-0.08, -0.06, -0.06), "ease": "out"}, {"s": 2.0, "p": Vector3(-0.08, -0.055, -0.06)},
			{"s": 2.6, "p": Vector3(-0.05, -0.03, -0.03)}],
		"poles": {"rear_knee": Vector3(1, 0.5, -0.5), "rear_elbow": SWING_ELBOW},
	},
	MoveDB.BODY_KICK: {
		"rear_foot": [
			{"s": 0.45, "p": Vector3(0.36, 0.52, -0.26), "ease": "inout"},
			{"s": 1.0, "p": Vector3(-0.12, 0.98, 0.15), "z": 1.0, "ease": "out3",
				"via": Vector3(0.52, 1.0, -0.28), "vz": 0.55},
			{"s": 2.0, "p": Vector3(-0.12, 0.98, 0.15), "z": 1.0},
			{"s": 2.4, "p": Vector3(0.28, 0.66, -0.38), "ease": "inout"},
				{"s": 2.7, "p": Vector3(0.24, 0.36, 0.0), "ease": "inout"}], # shin folds under a high knee, then down
		"rear_hand": [{"s": 1.0, "p": SWING_REAR, "ease": "inout"}, {"s": 2.0, "p": SWING_REAR}],
		"lead_hand": POST_LEAD,
		"rot": [{"s": 0.35, "p": Vector3(-0.04, -0.12, -0.04), "ease": "out"},
			{"s": 1.0, "p": Vector3(0.08, 1.08, 0.4), "ease": "out3"},
			{"s": 2.0, "p": Vector3(0.09, 1.18, 0.43)}, {"s": 2.6, "p": Vector3(0.02, 0.2, 0.06)}],
		"off": [{"s": 0.35, "p": Vector3(-0.06, -0.06, -0.05), "ease": "out"},
			{"s": 1.0, "p": Vector3(-0.09, 0.0, -0.05), "ease": "out"}, {"s": 2.0, "p": Vector3(-0.09, 0.0, -0.05)},
			{"s": 2.6, "p": Vector3(-0.05, -0.025, -0.03)}],
		"poles": {"rear_knee": Vector3(0.1, 0.4, -1), "rear_knee_up": KNEE_UP_REAR, "rear_elbow": SWING_ELBOW},
	},
	MoveDB.HEAD_KICK: {
		# Knee comes up in front of the hip first (shin folded under it, never out to the side). Keep
		# the chamber foot key well away from the hip: too close and the leg can only fold by throwing the
		# knee up against his own chest. That is the pose the owner saw as "bends the wrong way". It is
		# checked in check_strike_flow. Then the hips turn over and the shin whips around on an arc up to head height, the chest
		# leaning well away. Comes back the same way: knee in, then down.
		"rear_foot": [
			{"s": 0.5, "p": Vector3(0.33, 0.7, -0.32), "ease": "inout"},
			{"s": 1.0, "p": Vector3(-0.12, 1.36, 0.3), "z": 1.0, "ease": "out3",
				"via": Vector3(0.455, 1.17, -0.5), "vz": 0.5},
			{"s": 2.0, "p": Vector3(-0.12, 1.36, 0.3), "z": 1.0},
			{"s": 2.4, "p": Vector3(0.28, 0.86, -0.42), "ease": "inout"},
				{"s": 2.7, "p": Vector3(0.24, 0.42, -0.02), "ease": "inout"}],
		"rear_hand": [{"s": 1.0, "p": SWING_REAR, "ease": "inout"}, {"s": 2.0, "p": SWING_REAR}],
		"lead_hand": POST_LEAD,
		"rot": [{"s": 0.35, "p": Vector3(-0.04, -0.12, -0.04), "ease": "out"},
			{"s": 1.0, "p": Vector3(0.1, 1.08, 0.55), "ease": "out3"},
			{"s": 2.0, "p": Vector3(0.1, 1.18, 0.58)}, {"s": 2.6, "p": Vector3(0.03, 0.26, 0.1)}],
		"off": [{"s": 0.35, "p": Vector3(-0.06, -0.06, -0.04), "ease": "out"},
			{"s": 1.0, "p": Vector3(-0.12, 0.18, -0.06), "ease": "snap"}, {"s": 2.0, "p": Vector3(-0.12, 0.18, -0.06)},
			{"s": 2.6, "p": Vector3(-0.06, 0.0, -0.03)}], # up on the toes, hips forward
		"poles": {"rear_knee": Vector3(0.05, 0.5, -1), "rear_knee_up": KNEE_UP_REAR, "rear_elbow": SWING_ELBOW},
	},
	# ---- lead (left) leg kicks: thrown off the front foot, so there's no long turn to load. The back
	# foot steps up under the hips instead (STEP_UP) and that is where the drive comes from.
	MoveDB.LEAD_LEG_KICK: {
		"lead_foot": [
			{"s": 0.4, "p": Vector3(-0.32, 0.46, -0.14), "ease": "out"},
			{"s": 1.0, "p": Vector3(0.12, 0.5, 0.15), "z": 1.0, "ease": "out3",
				"via": Vector3(-0.5, 0.55, 0.0825), "vz": 0.55},
			{"s": 2.0, "p": Vector3(0.12, 0.5, 0.15), "z": 1.0},
			{"s": 2.45, "p": Vector3(-0.24, 0.42, -0.3), "ease": "inout"}],
		"lead_hand": CHIN_GUARD_LEAD, # lead hand up to the chin as the lead leg goes
		"rear_hand": COUNTER_REAR,
		"rot": [{"s": 0.35, "p": Vector3(-0.04, 0.12, 0.03), "ease": "out"},
			{"s": 1.0, "p": Vector3(0.04, -0.82, -0.24), "ease": "out3"},
			{"s": 2.0, "p": Vector3(0.05, -0.9, -0.26)}, {"s": 2.55, "p": Vector3(0.0, -0.3, -0.06)}],
		"off": [{"s": 0.35, "p": Vector3(0.05, -0.06, 0.05), "ease": "out"},
			{"s": 1.0, "p": Vector3(0.08, -0.05, 0.0), "ease": "out"}, {"s": 2.0, "p": Vector3(0.08, -0.05, 0.0)},
			{"s": 2.6, "p": Vector3(0.04, -0.03, 0.01)}],
		"poles": {"lead_knee": Vector3(-0.8, 0.5, -0.6)},
	},
	MoveDB.LEAD_BODY_KICK: {
		"lead_foot": [
			{"s": 0.45, "p": Vector3(-0.34, 0.55, -0.36), "ease": "inout"},
			{"s": 1.0, "p": Vector3(0.12, 0.98, 0.15), "z": 1.0, "ease": "out3",
				"via": Vector3(-0.5, 1.0, -0.28), "vz": 0.55},
			{"s": 2.0, "p": Vector3(0.12, 0.98, 0.15), "z": 1.0},
			{"s": 2.4, "p": Vector3(-0.28, 0.66, -0.44), "ease": "inout"},
				{"s": 2.7, "p": Vector3(-0.22, 0.34, -0.3), "ease": "inout"}],
		"lead_hand": CHIN_GUARD_LEAD, # lead hand up to the chin as the lead leg goes
		"rear_hand": COUNTER_REAR,
		"rot": [{"s": 0.35, "p": Vector3(-0.03, 0.12, 0.04), "ease": "out"},
			{"s": 1.0, "p": Vector3(0.1, -0.92, -0.36), "ease": "out3"},
			{"s": 2.0, "p": Vector3(0.11, -1.0, -0.39)}, {"s": 2.55, "p": Vector3(0.02, -0.38, -0.1)}],
		"off": [{"s": 0.35, "p": Vector3(0.05, -0.06, 0.05), "ease": "out"},
			{"s": 1.0, "p": Vector3(0.09, 0.01, 0.0), "ease": "out"}, {"s": 2.0, "p": Vector3(0.09, 0.01, 0.0)},
			{"s": 2.6, "p": Vector3(0.05, -0.02, 0.01)}],
		"poles": {"lead_knee": Vector3(-0.1, 0.4, -1), "lead_knee_up": KNEE_UP_LEAD},
	},
	MoveDB.LEAD_HEAD_KICK: {
		# Knee up in front first, then the shin whips round to the head.
		"lead_foot": [
			{"s": 0.5, "p": Vector3(-0.32, 0.72, -0.38), "ease": "inout"},
			{"s": 1.0, "p": Vector3(0.12, 1.36, 0.3), "z": 1.0, "ease": "out3",
				"via": Vector3(-0.455, 1.17, -0.5), "vz": 0.5},
			{"s": 2.0, "p": Vector3(0.12, 1.36, 0.3), "z": 1.0},
			{"s": 2.4, "p": Vector3(-0.28, 0.86, -0.46), "ease": "inout"},
				{"s": 2.7, "p": Vector3(-0.22, 0.4, -0.3), "ease": "inout"}],
		"lead_hand": CHIN_GUARD_LEAD, # lead hand up to the chin as the lead leg goes
		"rear_hand": COUNTER_REAR,
		"rot": [{"s": 0.35, "p": Vector3(-0.03, 0.12, 0.04), "ease": "out"},
			{"s": 1.0, "p": Vector3(0.1, -0.98, -0.48), "ease": "out3"},
			{"s": 2.0, "p": Vector3(0.1, -1.06, -0.51)}, {"s": 2.55, "p": Vector3(0.03, -0.42, -0.16)}],
		"off": [{"s": 0.35, "p": Vector3(0.06, -0.06, 0.04), "ease": "out"},
			{"s": 1.0, "p": Vector3(0.11, 0.18, -0.06), "ease": "snap"}, {"s": 2.0, "p": Vector3(0.11, 0.18, -0.06)},
			{"s": 2.6, "p": Vector3(0.06, 0.0, -0.01)}], # up on the toes, hips forward
		"poles": {"lead_knee": Vector3(-0.05, 0.5, -1), "lead_knee_up": KNEE_UP_LEAD},
	},
	MoveDB.REAR_KNEE: {
		# From the owner's reference clip: he sinks and drives forward over the front leg with the back
		# leg trailing, heel up and shin folded; the knee then comes through past the standing leg, the
		# hips thrust under it and he stands tall on a nearly straight leg, chest a little back. The lead
		# hand frames on the head and pulls, the rear arm is thrown back and down against the leg. The
		# foot keys only shape the way up and the way home: at contact the thigh is put on the target
		# (KNEES, FighterRig._knee_drive).
		"rear_foot": [
			{"s": 0.28, "p": Vector3(0.18, 0.25, 0.3), "ease": "out"},
			{"s": 0.62, "p": Vector3(0.16, 0.5, 0.1), "ease": "linear"},
			{"s": 1.0, "p": Vector3(0.12, 0.62, -0.1), "ease": "out"},
			{"s": 2.0, "p": Vector3(0.12, 0.62, -0.1)},
			{"s": 2.4, "p": Vector3(0.14, 0.5, -0.02), "ease": "inout"},
			{"s": 2.72, "p": Vector3(0.18, 0.25, 0.16), "ease": "inout"}],
		"lead_hand": [{"s": 0.66, "p": Vector3(-0.1, 0.72, -0.54), "face": true, "ease": "inout"},
			{"s": 1.0, "p": Vector3(-0.07, 0.66, -0.55), "face": true, "ease": "inout"},
			{"s": 2.0, "p": Vector3(-0.07, 0.58, -0.48), "face": true}, {"s": 2.6, "p": CHIN_LEAD, "mix": 0.8}],
		"rear_hand": [{"s": 0.4, "p": Vector3(0.12, 0.62, -0.36), "ease": "out"},
			{"s": 1.0, "p": Vector3(0.36, 0.1, 0.1), "ease": "inout"}, {"s": 2.0, "p": Vector3(0.37, 0.08, 0.13)},
			{"s": 2.35, "p": Vector3(0.3, 0.36, -0.12)}, {"s": 2.75, "p": CHIN_REAR, "mix": 0.7}],
		"rot": [{"s": 0.4, "p": Vector3(-0.13, -0.05, -0.03), "ease": "inout"},
			{"s": 1.0, "p": Vector3(0.13, 0.46, 0.1), "ease": "out"}, {"s": 2.0, "p": Vector3(0.17, 0.54, 0.12)},
			{"s": 2.6, "p": Vector3(0.0, 0.14, 0.02)}],
		"off": [{"s": 0.4, "p": Vector3(-0.04, -0.09, -0.06), "ease": "inout"},
			{"s": 1.0, "p": Vector3(-0.07, 0.07, -0.2), "ease": "out"}, {"s": 2.0, "p": Vector3(-0.07, 0.08, -0.22)},
			{"s": 2.65, "p": Vector3(-0.03, -0.02, -0.03)}],
		"poles": {"rear_knee": Vector3(0.05, 0.4, -1), "rear_elbow": Vector3(0.7, -0.7, 0.8)},
	},
	MoveDB.LEAD_KNEE: {
		# Off the front foot there is no trailing leg to swing: the back foot skips up under the hips
		# (STEP_UP) and that push sends the lead hip up and through. A shorter, more upright knee: less
		# turn, up on the toes, the lead side of the body lengthening. The rear hand frames.
		"lead_foot": [
			{"s": 0.3, "p": Vector3(-0.17, 0.16, -0.18), "ease": "inout"},
			{"s": 0.68, "p": Vector3(-0.15, 0.48, -0.06), "ease": "inout"},
			{"s": 1.0, "p": Vector3(-0.11, 0.64, -0.24), "ease": "out"},
			{"s": 2.0, "p": Vector3(-0.11, 0.64, -0.24)},
			{"s": 2.4, "p": Vector3(-0.14, 0.48, -0.26), "ease": "inout"},
			{"s": 2.72, "p": Vector3(-0.17, 0.22, -0.3), "ease": "inout"}],
		"rear_hand": [{"s": 0.66, "p": Vector3(0.1, 0.72, -0.42), "face": true, "ease": "inout"},
			{"s": 1.0, "p": Vector3(0.08, 0.67, -0.5), "face": true, "ease": "inout"},
			{"s": 2.0, "p": Vector3(0.06, 0.6, -0.48), "face": true}, {"s": 2.6, "p": CHIN_REAR, "mix": 0.8}],
		"lead_hand": [{"s": 0.35, "p": Vector3(-0.16, 0.6, -0.36), "ease": "out"},
			{"s": 1.0, "p": Vector3(-0.38, 0.14, 0.02), "ease": "inout"}, {"s": 2.0, "p": Vector3(-0.39, 0.12, 0.05)},
			{"s": 2.35, "p": Vector3(-0.3, 0.38, -0.18)}, {"s": 2.75, "p": CHIN_LEAD, "mix": 0.7}],
		"rot": [{"s": 0.35, "p": Vector3(-0.09, 0.1, 0.02), "ease": "inout"},
			{"s": 1.0, "p": Vector3(0.17, -0.34, -0.09), "ease": "out"}, {"s": 2.0, "p": Vector3(0.21, -0.4, -0.11)},
			{"s": 2.6, "p": Vector3(0.0, -0.1, -0.02)}],
		"off": [{"s": 0.35, "p": Vector3(0.03, -0.07, -0.02), "ease": "inout"},
			{"s": 1.0, "p": Vector3(0.07, 0.06, -0.17), "ease": "out"}, {"s": 2.0, "p": Vector3(0.07, 0.07, -0.19)},
			{"s": 2.65, "p": Vector3(0.03, -0.015, -0.02)}],
		"poles": {"lead_knee": Vector3(-0.05, 0.4, -1), "lead_elbow": Vector3(-0.7, -0.7, 0.8)},
	},
}


## ---- Feet on every strike (handoff 4 phase 3) ------------------------------------------------
## The feet drive a strike: the heel of the foot that pushes comes up and the foot pivots on the
## ball, which is what lets the hips turn over. Per move and side: Vector2(heel lift in metres,
## foot turn in radians; + turns the toe toward the lead side, - toward the rear side). Played on
## the body clock with ENVELOPE (in by the impact, held through the active frames, back by s = 3).
##   straight rear hand: rear heel up, rear foot turns in ("squash the bug")
##   lead hook:          lead foot pivots, heel out
##   round kicks:        the standing foot turns out so the heel points at the opponent
##   teep / knee:        up on the ball of the standing foot
const PIVOTS: Dictionary = {
	MoveDB.JAB: {"rear": Vector2(0.04, 0.2)},
	MoveDB.BODY_JAB: {"rear": Vector2(0.05, 0.2)},
	MoveDB.CROSS: {"rear": Vector2(0.1, 0.9)},
	MoveDB.BODY_CROSS: {"rear": Vector2(0.09, 0.85)},
	MoveDB.REAR_HOOK: {"rear": Vector2(0.1, 0.95)},
	MoveDB.REAR_UPPERCUT: {"rear": Vector2(0.11, 0.9)},
	MoveDB.LEAD_HOOK: {"lead": Vector2(0.05, -0.8), "rear": Vector2(0.0, -0.1)},
	MoveDB.LEAD_UPPERCUT: {"lead": Vector2(0.045, -0.5)},
	MoveDB.TEEP: {"rear": Vector2(0.03, 0.0)},
	MoveDB.REAR_TEEP: {"lead": Vector2(0.04, 0.35)},
	MoveDB.LEAD_HIGH_TEEP: {"rear": Vector2(0.08, -0.55)},
	MoveDB.REAR_HIGH_TEEP: {"lead": Vector2(0.08, 0.7)},
	MoveDB.PUSH_OFF: {"rear": Vector2(0.1, 0.35)},
	MoveDB.REAR_KNEE: {"lead": Vector2(0.06, 0.5)},
	MoveDB.LEAD_KNEE: {"rear": Vector2(0.07, -0.35)},
	MoveDB.REAR_LEG_KICK: {"lead": Vector2(0.02, 1.0)},
	MoveDB.BODY_KICK: {"lead": Vector2(0.03, 1.1)},
	MoveDB.HEAD_KICK: {"lead": Vector2(0.09, 1.2)},
	MoveDB.LEAD_LEG_KICK: {"rear": Vector2(0.02, -0.8)},
	MoveDB.LEAD_BODY_KICK: {"rear": Vector2(0.03, -0.9)},
	MoveDB.LEAD_HEAD_KICK: {"rear": Vector2(0.09, -1.0)},
}
## Lead-leg kicks: the back foot steps up under the hips this far (m, look only) as the leg goes, so
## he kicks standing over his support leg instead of leaning off a foot half a metre behind him.
const STEP_UP: Dictionary = {MoveDB.LEAD_LEG_KICK: 0.12, MoveDB.LEAD_BODY_KICK: 0.15,
	MoveDB.LEAD_HEAD_KICK: 0.17, MoveDB.TEEP: 0.1, MoveDB.LEAD_HIGH_TEEP: 0.15}
## ---- Where a knee lands -----------------------------------------------------------------------
## "drop": how far under the middle of the chest (m); "across": how far to the kicker's rear side of
## the breastbone (+x); "rise": the most the knee comes up above its own hip (m); "shin": which way the
## shin hangs from the knee at contact (body space); "stand": where the standing foot is set down, under the
## hips, before the knee goes in (the front foot steps in short; the back foot skips up). The rear knee drives in under the breastbone, its
## shin folded back (his front leg is in the way); the lead knee goes to the liver side with more room.
const KNEES: Dictionary = {
	MoveDB.REAR_KNEE: {"drop": 0.03, "across": 0.03, "rise": 0.3, "shin": Vector3(0.1, -0.9, 0.42),
		"stand": Vector3(-0.12, 0.07, -0.17)},
	MoveDB.LEAD_KNEE: {"drop": 0.05, "across": -0.05, "rise": 0.3, "shin": Vector3(-0.08, -0.95, 0.3),
		"stand": Vector3(0.12, 0.07, -0.04)},
}
## ---- How the fist is turned ---------------------------------------------------------------------
## "back": which way the back of the hand faces at impact, seen from the puncher (x = toward his rear
## side, y = up, -z = toward the opponent). FighterRig turns the forearm to get there, never further than
## a forearm goes. "turn": strike clock from which to which it turns over.
##   straights: palm down, turning over in the last part of the way out (the "corkscrew")
##   body straights: the same with the thumb a little higher
##   lead hook: palm toward himself, thumb up (a short hook); rear hook: palm down over the top
##   uppercuts: palm toward himself from the moment the hand drops
const FISTS: Dictionary = {
	MoveDB.JAB: {"back": Vector3(-0.12, 1, 0), "turn": Vector2(0.35, 0.95)},
	MoveDB.CROSS: {"back": Vector3(0.12, 1, 0), "turn": Vector2(0.35, 0.95)},
	MoveDB.BODY_JAB: {"back": Vector3(-0.45, 1, -0.2), "turn": Vector2(0.35, 0.95)},
	MoveDB.BODY_CROSS: {"back": Vector3(0.45, 1, -0.2), "turn": Vector2(0.35, 0.95)},
	MoveDB.LEAD_HOOK: {"back": Vector3(-0.3, 0.45, -1), "turn": Vector2(0.2, 0.85)},
	MoveDB.REAR_HOOK: {"back": Vector3(0.1, 1, -0.35), "turn": Vector2(0.2, 0.85)},
	MoveDB.LEAD_UPPERCUT: {"back": Vector3(-0.15, -0.2, -1), "turn": Vector2(0.05, 0.55)},
	MoveDB.REAR_UPPERCUT: {"back": Vector3(0.15, -0.2, -1), "turn": Vector2(0.05, 0.55)},
}
## 0 -> 1 by the impact (punch timing), held through the active frames, back to 0 by s = 3.
const ENVELOPE: Array = [{"s": 1.0, "p": Vector3(1, 0, 0), "ease": "snap"}]


static func pivot(move_id: int, side: String) -> Vector2:
	var p: Dictionary = PIVOTS.get(move_id, {})
	return p.get(side, Vector2.ZERO)


static func fist_back(move_id: int) -> Vector3:
	return (FISTS[move_id] as Dictionary)["back"]


## How far the fist has turned over into the punch at clock s: 0 as he holds his guard, 1 through the
## impact and the active frames, back to 0 on the way home.
static func fist_weight(move_id: int, s: float) -> float:
	if not FISTS.has(move_id):
		return 0.0
	var on: Vector2 = (FISTS[move_id] as Dictionary)["turn"]
	return smoothstep(on.x, on.y, s) * (1.0 - smoothstep(2.0, 2.7, s))


static func envelope(s: float) -> float:
	return sample(ENVELOPE, s, Vector3.ZERO, 0.0).x


## Strike clock from the move's fractional frame (0 = press .. 3 = back in guard).
static func clock(frame: float, windup: float, active: float, recovery: float) -> float:
	if frame <= windup:
		return clampf(frame / maxf(1.0, windup), 0.0, 1.0)
	if frame <= windup + active:
		return 1.0 + (frame - windup) / maxf(1.0, active)
	return minf(3.0, 2.0 + (frame - windup - active) / maxf(1.0, recovery))


static func track(move_id: int, name: String) -> Array:
	var m: Dictionary = MOVES.get(move_id, {})
	return m.get(name, [])


static func pole(move_id: int, name: String, fallback: Vector3) -> Vector3:
	var m: Dictionary = MOVES.get(move_id, {})
	var poles: Dictionary = m.get("poles", {})
	return poles.get(name, fallback)


## Where a track is at clock s. `rest` is its resting value (guard / planted foot / zero) and
## `reach_z` the move's reach offset for "z" keys. `from`: where the track is at s = 0 (a strike
## cutting into another one starts from there; leave it out for `rest`). `yaw`: how far the torso is
## turned (for "face" keys).
static func sample(keys: Array, s: float, rest: Vector3, reach_z: float, from: Vector3 = Vector3.INF,
		yaw: float = 0.0) -> Vector3:
	var start: Vector3 = from if from.is_finite() else rest
	if keys.is_empty():
		return start.lerp(rest, _ease(clampf(s, 0.0, 1.0), REST_EASE))
	var prev_s: float = 0.0
	var prev_p: Vector3 = start
	for k: Dictionary in keys:
		var ks: float = k["s"]
		var kp: Vector3 = _key_pos(k, rest, reach_z, yaw)
		if s <= ks:
			var u: float = _ease(clampf((s - prev_s) / maxf(ks - prev_s, 0.0001), 0.0, 1.0),
				String(k.get("ease", "inout")))
			if k.has("via"):
				var via: Vector3 = (k["via"] as Vector3) + Vector3(0, 0, float(k.get("vz", 0.0)) * reach_z)
				if k.get("face", false):
					via = via.rotated(Vector3.UP, -yaw)
				return prev_p.lerp(via, u).lerp(via.lerp(kp, u), u)
			return prev_p.lerp(kp, u)
		prev_s = ks
		prev_p = kp
	# Past the last key: hold through the active frames, then back to rest.
	var hold_end: float = maxf(prev_s, 2.0)
	if s <= hold_end:
		return prev_p
	var r: float = clampf((s - hold_end) / maxf(3.0 - hold_end, 0.0001), 0.0, 1.0)
	return prev_p.lerp(rest, _ease(r, REST_EASE))


static func _key_pos(k: Dictionary, rest: Vector3, reach_z: float, yaw: float = 0.0) -> Vector3:
	var p: Vector3 = (k["p"] as Vector3) + Vector3(0, 0, float(k.get("z", 0.0)) * reach_z)
	if k.get("face", false):
		p = p.rotated(Vector3.UP, -yaw)
	if k.has("mix"):
		return rest.lerp(p, float(k["mix"]))
	return p


static func _ease(u: float, kind: String) -> float:
	match kind:
		"linear":
			return u
		"in":
			return u * u
		"out":
			return 1.0 - (1.0 - u) * (1.0 - u)
		"out3":
			return 1.0 - pow(1.0 - u, 3.0)
		"snap":
			# Strike timing: moves off the guard at once (20% by 40% of the way), then snaps
			# out and lands softly. Feels instant without changing when it lands.
			if u <= 0.4:
				var a: float = u / 0.4
				return 0.2 * (1.0 - (1.0 - a) * (1.0 - a))
			return lerpf(0.2, 1.0, 1.0 - pow(1.0 - (u - 0.4) / 0.6, 3.0))
	return u * u * (3.0 - 2.0 * u)
