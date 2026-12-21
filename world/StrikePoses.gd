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
## Before the first key the track starts at rest at s = 0. After the last key it holds until
## s = 2 (the active frames), then eases back to rest by s = 3.
##
## ---- "poles" -------------------------------------------------------------------------------
## Which way the elbows / knees point during the move (lead_elbow, rear_elbow, lead_knee,
## rear_knee). Joint limits in FighterRig still apply on top, so nothing can bend backwards.
extends RefCounted

const MoveDB := preload("res://sim/MoveDB.gd")

const BODY_LEAD_FRAMES: float = 2.0
const REST_EASE: String = "inout"

const CHIN_LEAD: Vector3 = Vector3(-0.1, 0.72, -0.2)   # off hand tucked to the chin
const CHIN_REAR: Vector3 = Vector3(0.09, 0.71, -0.17)
const FOOT_LEAD: Vector3 = Vector3(-0.18, 0.07, -0.29)
const FOOT_REAR: Vector3 = Vector3(0.19, 0.07, 0.31)

## Off hand covers the chin for the whole strike.
const COVER_REAR: Array = [{"s": 0.15, "p": CHIN_REAR, "mix": 0.8, "ease": "out"},
	{"s": 2.5, "p": CHIN_REAR, "mix": 0.8}]
## Kicking with the lead leg drops the lead side of the guard, so fighters bring that glove up
## tight to the chin (looks right; the sim doesn't treat it as a block).
const CHIN_GUARD_LEAD: Array = [{"s": 0.2, "p": Vector3(-0.07, 0.74, -0.15), "mix": 0.9, "ease": "out"},
	{"s": 2.6, "p": Vector3(-0.07, 0.74, -0.15), "mix": 0.9}]
const COVER_LEAD: Array = [{"s": 0.15, "p": CHIN_LEAD, "mix": 0.8, "ease": "out"},
	{"s": 2.5, "p": CHIN_LEAD, "mix": 0.8}]

const MOVES: Dictionary = {
	MoveDB.JAB: {
		"lead_hand": [
			{"s": 1.0, "p": Vector3(-0.04, 0.66, 0), "z": 1.0, "ease": "snap"},
			{"s": 1.5, "p": Vector3(-0.04, 0.66, 0), "z": 1.0, "mix": 1.04}],
		"rear_hand": COVER_REAR,
		"rot": [{"s": 1.0, "p": Vector3(-0.08, -0.22, 0), "ease": "snap"}],
		"off": [{"s": 1.0, "p": Vector3(0, -0.02, -0.1), "ease": "snap"}], # step in behind it
		"poles": {"lead_elbow": Vector3(-1, -0.6, 0)},
	},
	MoveDB.BODY_JAB: {
		"lead_hand": [
			{"s": 1.0, "p": Vector3(-0.04, 0.3, 0.05), "z": 1.0, "ease": "snap"},
			{"s": 1.5, "p": Vector3(-0.04, 0.3, 0.05), "z": 1.0, "mix": 1.04}],
		"rear_hand": COVER_REAR,
		"rot": [{"s": 1.0, "p": Vector3(-0.2, -0.2, 0), "ease": "snap"}],
		"off": [{"s": 1.0, "p": Vector3(0, -0.14, -0.08), "ease": "snap"}],
		"poles": {"lead_elbow": Vector3(-1, -0.6, 0)},
	},
	MoveDB.CROSS: {
		"rear_hand": [
			{"s": 1.0, "p": Vector3(0.02, 0.66, 0), "z": 1.0, "ease": "snap"},
			{"s": 1.5, "p": Vector3(0.02, 0.66, 0), "z": 1.0, "mix": 1.04}],
		"lead_hand": COVER_LEAD,
		"rot": [{"s": 1.0, "p": Vector3(-0.12, 0.5, 0), "ease": "snap"}],
		"off": [{"s": 1.0, "p": Vector3(0, -0.02, -0.1), "ease": "snap"}], # weight onto the front foot
		"poles": {"rear_elbow": Vector3(1, -0.6, 0)},
	},
	MoveDB.BODY_CROSS: {
		"rear_hand": [
			{"s": 1.0, "p": Vector3(0.02, 0.3, 0.05), "z": 1.0, "ease": "snap"},
			{"s": 1.5, "p": Vector3(0.02, 0.3, 0.05), "z": 1.0, "mix": 1.04}],
		"lead_hand": COVER_LEAD,
		"rot": [{"s": 1.0, "p": Vector3(-0.22, 0.45, 0), "ease": "snap"}],
		"off": [{"s": 1.0, "p": Vector3(0, -0.16, -0.08), "ease": "snap"}],
		"poles": {"rear_elbow": Vector3(1, -0.6, 0)},
	},
	MoveDB.LEAD_HOOK: {
		# Elbow comes up and out, then the fist sweeps across on a curve into the jaw. The
		# impact point is fixed (not stretched to the move's range) so the elbow stays bent at
		# about 90 degrees: a hook thrown with a straight arm looks like a flailing swing.
		"lead_hand": [
			{"s": 0.45, "p": Vector3(-0.42, 0.63, -0.24), "ease": "out"},
			{"s": 1.0, "p": Vector3(0.06, 0.54, -0.36), "ease": "out3",
				"via": Vector3(-0.46, 0.55, -0.34)}],
		"rear_hand": COVER_REAR,
		"rot": [{"s": 0.45, "p": Vector3(0, -0.35, 0)}, {"s": 1.0, "p": Vector3(0, 0.6, 0), "ease": "out3"}],
		"off": [{"s": 1.0, "p": Vector3(0, -0.03, -0.08), "ease": "out3"}],
		"poles": {"lead_elbow": Vector3(-1, 0, 0.25)}, # elbow level with the shoulders
	},
	MoveDB.REAR_HOOK: {
		"rear_hand": [
			{"s": 0.45, "p": Vector3(0.42, 0.63, -0.18), "ease": "out"},
			{"s": 1.0, "p": Vector3(-0.06, 0.54, -0.32), "ease": "out3",
				"via": Vector3(0.46, 0.55, -0.3)}],
		"lead_hand": COVER_LEAD,
		"rot": [{"s": 0.45, "p": Vector3(0, 0.35, 0)}, {"s": 1.0, "p": Vector3(0, -0.55, 0), "ease": "out3"}],
		"off": [{"s": 1.0, "p": Vector3(0, -0.03, -0.08), "ease": "out3"}],
		"poles": {"rear_elbow": Vector3(1, 0, 0.25)}, # elbow level with the shoulders
	},
	MoveDB.LEAD_UPPERCUT: {
		# Dip the knees, drop the hand, then drive it up through the chin.
		"lead_hand": [
			{"s": 0.45, "p": Vector3(-0.12, 0.3, -0.22), "ease": "inout"},
			{"s": 1.0, "p": Vector3(-0.04, 0.72, 0), "z": 0.8, "ease": "out3"}],
		"rear_hand": COVER_REAR,
		"rot": [{"s": 0.45, "p": Vector3(-0.12, 0, 0)}, {"s": 1.0, "p": Vector3(0.08, -0.25, 0), "ease": "out3"}],
		"off": [{"s": 0.45, "p": Vector3(0, -0.12, 0)}, {"s": 1.0, "p": Vector3(0, 0.04, 0), "ease": "out3"}],
		"poles": {"lead_elbow": Vector3(-0.6, -1, 0.6)},
	},
	MoveDB.REAR_UPPERCUT: {
		"rear_hand": [
			{"s": 0.45, "p": Vector3(0.12, 0.3, -0.22), "ease": "inout"},
			{"s": 1.0, "p": Vector3(0.04, 0.72, 0), "z": 0.8, "ease": "out3"}],
		"lead_hand": COVER_LEAD,
		"rot": [{"s": 0.45, "p": Vector3(-0.12, 0, 0)}, {"s": 1.0, "p": Vector3(0.08, 0.4, 0), "ease": "out3"}],
		"off": [{"s": 0.45, "p": Vector3(0, -0.12, 0)}, {"s": 1.0, "p": Vector3(0, 0.04, 0), "ease": "out3"}],
		"poles": {"rear_elbow": Vector3(0.6, -1, 0.6)},
	},
	MoveDB.TEEP: {
		# Knee up in front, then push the sole straight out.
		"lead_foot": [
			{"s": 0.45, "p": Vector3(-0.12, 0.65, -0.35), "ease": "out"},
			{"s": 1.0, "p": Vector3(-0.08, 0.95, 0.05), "z": 1.0, "ease": "out3"}],
		"rot": [{"s": 0.45, "p": Vector3(0.22, 0, 0)}, {"s": 1.0, "p": Vector3(0.26, 0, 0)}],
		"off": [{"s": 1.0, "p": Vector3(0, 0.04, -0.12), "ease": "out3"}], # drive the hips through it
		"poles": {"lead_knee": Vector3(0, 1, -0.6)},
	},
	MoveDB.REAR_TEEP: {
		# Back knee comes up through the middle, the hips square up to the opponent and the sole
		# drives straight out along the centre line. The rear hand drops back to counterbalance.
		"rear_foot": [
			{"s": 0.45, "p": Vector3(0.08, 0.65, -0.3), "ease": "out"},
			{"s": 1.0, "p": Vector3(0.02, 0.95, 0.05), "z": 1.0, "ease": "out3"}],
		"rear_hand": [{"s": 1.0, "p": Vector3(0.4, 0.4, 0.15), "mix": 0.6, "ease": "snap"}],
		"rot": [{"s": 0.45, "p": Vector3(0.2, 0.25, 0)}, {"s": 1.0, "p": Vector3(0.26, 0.45, 0), "ease": "out3"}],
		"off": [{"s": 1.0, "p": Vector3(-0.03, 0.04, -0.16), "ease": "out3"}], # whole hip behind it
		"poles": {"rear_knee": Vector3(0, 1, -0.6)},
	},
	MoveDB.REAR_LEG_KICK: {
		# Roundhouse: knee chambers out to the side, the shin sweeps across into the thigh.
		"rear_foot": [
			{"s": 0.4, "p": Vector3(0.38, 0.5, 0.12), "ease": "inout"},
			{"s": 1.0, "p": Vector3(-0.12, 0.5, 0.15), "z": 1.0, "ease": "out3",
				"via": Vector3(0.55, 0.55, 0.0825), "vz": 0.55},
			{"s": 2.0, "p": Vector3(-0.12, 0.5, 0.15), "z": 1.0},
			{"s": 2.4, "p": Vector3(0.38, 0.5, 0.12), "ease": "inout"}],
		"rear_hand": [{"s": 1.0, "p": Vector3(0.5, 0.35, 0.2), "ease": "snap"}], # counterbalance
		"rot": [{"s": 0.4, "p": Vector3(0, 0.12, 0)}, {"s": 1.0, "p": Vector3(0, 0.85, 0.22), "ease": "out3"}],
		# Weight goes onto the front leg first: it bends, then the hips turn over on top of it.
		"off": [{"s": 0.4, "p": Vector3(-0.05, -0.05, -0.04)}, {"s": 1.0, "p": Vector3(-0.08, -0.06, -0.05), "ease": "out"}],
		"poles": {"rear_knee": Vector3(1, 0.5, -0.5)},
	},
	MoveDB.BODY_KICK: {
		"rear_foot": [
			{"s": 0.4, "p": Vector3(0.38, 0.66, 0.12), "ease": "inout"},
			{"s": 1.0, "p": Vector3(-0.12, 0.98, 0.15), "z": 1.0, "ease": "out3",
				"via": Vector3(0.55, 0.98, 0.0825), "vz": 0.55},
			{"s": 2.0, "p": Vector3(-0.12, 0.98, 0.15), "z": 1.0},
			{"s": 2.4, "p": Vector3(0.38, 0.66, 0.12), "ease": "inout"}],
		"rear_hand": [{"s": 1.0, "p": Vector3(0.55, 0.3, 0.25), "ease": "snap"}],
		"lead_hand": [{"s": 0.2, "p": Vector3(-0.08, 0.74, -0.18), "mix": 0.6, "ease": "out"}],
		"rot": [{"s": 0.4, "p": Vector3(0, 0.12, 0)}, {"s": 1.0, "p": Vector3(0, 0.95, 0.32), "ease": "out3"}],
		"off": [{"s": 0.4, "p": Vector3(-0.05, -0.05, -0.03)}, {"s": 1.0, "p": Vector3(-0.09, 0.0, -0.04), "ease": "out"}],
		"poles": {"rear_knee": Vector3(1, 0.6, -0.4)},
	},
	MoveDB.HEAD_KICK: {
		# Knee comes up in front of the hip first (foot tucked under it, never out to the side),
		# then the hips turn over and the shin whips around on an arc up to head height. Comes
		# back the same way: knee in, then down.
		"rear_foot": [
			{"s": 0.45, "p": Vector3(0.24, 0.55, 0.02), "ease": "out"},
			{"s": 1.0, "p": Vector3(-0.12, 1.36, 0.3), "z": 1.0, "ease": "out3",
				"via": Vector3(0.5, 1.15, 0.12), "vz": 0.5},
			{"s": 2.0, "p": Vector3(-0.12, 1.36, 0.3), "z": 1.0},
			{"s": 2.45, "p": Vector3(0.24, 0.6, 0.02), "ease": "inout"}],
		"rear_hand": [{"s": 1.0, "p": Vector3(0.55, 0.3, 0.25), "ease": "snap"}],
		"lead_hand": [{"s": 0.2, "p": Vector3(-0.08, 0.74, -0.18), "mix": 0.6, "ease": "out"}],
		"rot": [{"s": 0.45, "p": Vector3(0, 0.15, 0)}, {"s": 1.0, "p": Vector3(0, 0.95, 0.5), "ease": "out3"}],
		"off": [{"s": 0.4, "p": Vector3(-0.06, -0.05, -0.03)}, {"s": 1.0, "p": Vector3(-0.12, 0.18, -0.06), "ease": "snap"}], # up on the toes, hips forward
		"poles": {"rear_knee": Vector3(0.6, 0.6, -1)},
	},
	# ---- lead (left) leg kicks: mirror images of the rear-leg ones, thrown off the front foot.
	MoveDB.LEAD_LEG_KICK: {
		"lead_foot": [
			{"s": 0.4, "p": Vector3(-0.32, 0.5, -0.18), "ease": "out"},
			{"s": 1.0, "p": Vector3(0.12, 0.5, 0.15), "z": 1.0, "ease": "out3",
				"via": Vector3(-0.5, 0.55, 0.0825), "vz": 0.55},
			{"s": 2.0, "p": Vector3(0.12, 0.5, 0.15), "z": 1.0},
			{"s": 2.4, "p": Vector3(-0.32, 0.5, -0.18), "ease": "inout"}],
		"lead_hand": CHIN_GUARD_LEAD, # lead hand up to the chin as the lead leg goes
		"rear_hand": COVER_REAR,
		"rot": [{"s": 0.4, "p": Vector3(0, -0.1, 0)}, {"s": 1.0, "p": Vector3(0, -0.7, -0.18), "ease": "out3"}],
		"off": [{"s": 0.4, "p": Vector3(0.05, -0.05, 0.03)}, {"s": 1.0, "p": Vector3(0.08, -0.05, 0), "ease": "out"}],
		"poles": {"lead_knee": Vector3(-0.8, 0.5, -0.6)},
	},
	MoveDB.LEAD_BODY_KICK: {
		"lead_foot": [
			{"s": 0.4, "p": Vector3(-0.3, 0.64, -0.16), "ease": "out"},
			{"s": 1.0, "p": Vector3(0.12, 0.98, 0.15), "z": 1.0, "ease": "out3",
				"via": Vector3(-0.5, 0.98, 0.0825), "vz": 0.55},
			{"s": 2.0, "p": Vector3(0.12, 0.98, 0.15), "z": 1.0},
			{"s": 2.4, "p": Vector3(-0.3, 0.64, -0.16), "ease": "inout"}],
		"lead_hand": CHIN_GUARD_LEAD, # lead hand up to the chin as the lead leg goes
		"rear_hand": [{"s": 0.2, "p": Vector3(0.08, 0.74, -0.18), "mix": 0.6, "ease": "out"}],
		"rot": [{"s": 0.4, "p": Vector3(0, -0.12, 0)}, {"s": 1.0, "p": Vector3(0, -0.8, -0.28), "ease": "out3"}],
		"off": [{"s": 0.4, "p": Vector3(0.05, -0.05, 0.03)}, {"s": 1.0, "p": Vector3(0.09, 0.01, 0), "ease": "out"}],
		"poles": {"lead_knee": Vector3(-0.8, 0.6, -0.5)},
	},
	MoveDB.LEAD_HEAD_KICK: {
		# Knee up in front first, then the shin whips round to the head.
		"lead_foot": [
			{"s": 0.45, "p": Vector3(-0.22, 0.6, -0.3), "ease": "out"},
			{"s": 1.0, "p": Vector3(0.12, 1.36, 0.3), "z": 1.0, "ease": "out3",
				"via": Vector3(-0.45, 1.15, 0.12), "vz": 0.5},
			{"s": 2.0, "p": Vector3(0.12, 1.36, 0.3), "z": 1.0},
			{"s": 2.45, "p": Vector3(-0.22, 0.62, -0.3), "ease": "inout"}],
		"lead_hand": CHIN_GUARD_LEAD, # lead hand up to the chin as the lead leg goes
		"rear_hand": [{"s": 0.2, "p": Vector3(0.08, 0.74, -0.18), "mix": 0.6, "ease": "out"}],
		"rot": [{"s": 0.45, "p": Vector3(0, -0.12, 0)}, {"s": 1.0, "p": Vector3(0, -0.85, -0.42), "ease": "out3"}],
		"off": [{"s": 0.4, "p": Vector3(0.06, -0.05, 0.02)}, {"s": 1.0, "p": Vector3(0.11, 0.18, -0.06), "ease": "snap"}], # up on the toes, hips forward
		"poles": {"lead_knee": Vector3(-0.6, 0.6, -1)},
	},
	MoveDB.REAR_KNEE: {
		# Knee lifts, then the hips drive it straight through: hands pull the head down onto it.
		"rear_foot": [
			{"s": 0.45, "p": Vector3(0.12, 0.42, 0.12), "ease": "out"},
			{"s": 1.0, "p": Vector3(0.08, 0.61, -0.16), "ease": "out3"}],
		"lead_hand": [{"s": 1.0, "p": Vector3(-0.12, 0.6, -0.5), "ease": "snap"}],
		"rear_hand": [{"s": 1.0, "p": Vector3(0.12, 0.6, -0.5), "ease": "snap"}],
		"rot": [{"s": 0.45, "p": Vector3(0.12, 0, 0)}, {"s": 1.0, "p": Vector3(0.2, 0, 0), "ease": "out3"}],
		"off": [{"s": 1.0, "p": Vector3(0, 0.03, -0.1), "ease": "snap"}],
		"poles": {"rear_knee": Vector3(0, 0.6, -1)},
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
	MoveDB.JAB: {"rear": Vector2(0.02, 0.15)},
	MoveDB.BODY_JAB: {"rear": Vector2(0.02, 0.15)},
	MoveDB.CROSS: {"rear": Vector2(0.06, 0.6)},
	MoveDB.BODY_CROSS: {"rear": Vector2(0.06, 0.6)},
	MoveDB.REAR_HOOK: {"rear": Vector2(0.05, 0.7)},
	MoveDB.REAR_UPPERCUT: {"rear": Vector2(0.05, 0.5)},
	MoveDB.LEAD_HOOK: {"lead": Vector2(0.025, -0.6), "rear": Vector2(0.0, -0.1)},
	MoveDB.LEAD_UPPERCUT: {"lead": Vector2(0.02, -0.3)},
	MoveDB.TEEP: {"rear": Vector2(0.03, 0.0)},
	MoveDB.REAR_TEEP: {"lead": Vector2(0.04, 0.35)},
	MoveDB.REAR_KNEE: {"lead": Vector2(0.05, 0.3)},
	MoveDB.REAR_LEG_KICK: {"lead": Vector2(0.01, 1.0)},
	MoveDB.BODY_KICK: {"lead": Vector2(0.02, 1.1)},
	MoveDB.HEAD_KICK: {"lead": Vector2(0.09, 1.2)},
	MoveDB.LEAD_LEG_KICK: {"rear": Vector2(0.01, -0.8)},
	MoveDB.LEAD_BODY_KICK: {"rear": Vector2(0.02, -0.9)},
	MoveDB.LEAD_HEAD_KICK: {"rear": Vector2(0.09, -1.0)},
}
## 0 -> 1 by the impact (punch timing), held through the active frames, back to 0 by s = 3.
const ENVELOPE: Array = [{"s": 1.0, "p": Vector3(1, 0, 0), "ease": "snap"}]


static func pivot(move_id: int, side: String) -> Vector2:
	var p: Dictionary = PIVOTS.get(move_id, {})
	return p.get(side, Vector2.ZERO)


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
## `reach_z` the move's reach offset for "z" keys.
static func sample(keys: Array, s: float, rest: Vector3, reach_z: float) -> Vector3:
	if keys.is_empty():
		return rest
	var prev_s: float = 0.0
	var prev_p: Vector3 = rest
	for k: Dictionary in keys:
		var ks: float = k["s"]
		var kp: Vector3 = _key_pos(k, rest, reach_z)
		if s <= ks:
			var u: float = _ease(clampf((s - prev_s) / maxf(ks - prev_s, 0.0001), 0.0, 1.0),
				String(k.get("ease", "inout")))
			if k.has("via"):
				var via: Vector3 = (k["via"] as Vector3) + Vector3(0, 0, float(k.get("vz", 0.0)) * reach_z)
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


static func _key_pos(k: Dictionary, rest: Vector3, reach_z: float) -> Vector3:
	var p: Vector3 = (k["p"] as Vector3) + Vector3(0, 0, float(k.get("z", 0.0)) * reach_z)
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
