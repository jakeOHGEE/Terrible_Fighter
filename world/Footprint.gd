extends RefCounted
## What a foot takes up on the canvas, and how far it has to come in so that none of it is through the fence.
## The sim keeps his middle off the fence (sim/Cage.gd); with his back to it the stance is longer than the room behind
## him, so the feet close up by as much as is missing, wherever they are put down or drawn (FighterRig).

const Cfg := preload("res://sim/FightConfig.gd")

## The outline of a foot round its ankle as FighterMesh draws it (x across, y back from the ankle, m, middleweight).
const OUTLINE: Array[Vector2] = [Vector2(0, 0.052), Vector2(-0.034, 0.038), Vector2(0.034, 0.038), Vector2(-0.05, -0.12),
	Vector2(0.05, -0.12), Vector2(-0.035, -0.168), Vector2(0.035, -0.168), Vector2(0, -0.178)]
const LONGEST: float = 0.18
const MIDDLE: float = 0.052 # the middle of the drawn foot is this far in front of the ankle (m)
const EDGE: float = Cfg.RING_RADIUS_MM * 0.001 * 0.92388 # the middle of a side, from the middle of the cage: the edge of the canvas
const SPARE: float = 0.012 # m left between a foot and that edge (the chain link hangs 4 cm further out)
## A foot in the air in front of him may be on its way to a man on the fence: it is only held back from what is
## beside and behind him (how far a side faces the way he does, from here to here).
const AHEAD_FROM: float = 0.55
const AHEAD_TO: float = 0.2
## With the fence at a slant behind him the room comes out of the length of the stance, not its width (this share of the
## sideways part is kept): moved straight off the fence, the back foot ended up behind the front one.
const SIDEWAYS: float = 0.25


## The way out through the side a spot (world) is nearest to.
static func nearest(at: Vector3) -> Vector3:
	var best: Vector3 = Vector3.FORWARD
	for side: int in 8:
		var ang: float = TAU * (float(side) + 0.5) / 8.0
		var out: Vector3 = Vector3(sin(ang), 0, cos(ang))
		if side == 0 or at.dot(out) > at.dot(best):
			best = out
	return best


## How far a spot (world) is from the nearest side.
static func room(at: Vector3) -> float:
	return EDGE - at.dot(nearest(at))

## How far (world, level) a foot has to move to be inside. ankle: world; yaw: which way the toes point (0 = -Z);
## size: how big he is built; across: his right, level, length 1; facing: his forward, for a kicking foot (ZERO = hold it
## back from every side).
static func short_of_fence(ankle: Vector3, yaw: float, size: float, across: Vector3, facing: Vector3 = Vector3.ZERO) -> Vector3:
	return short_as_turned(ankle, Basis(Vector3.UP, yaw), size, across, facing)


## The same for a foot turned any way (turn: its x across, -z along the toes): one with the toes pointed along the shin of a kick.
static func short_as_turned(ankle: Vector3, turn: Basis, size: float, across: Vector3, facing: Vector3 = Vector3.ZERO) -> Vector3:
	var room: float = EDGE - SPARE
	if Vector2(ankle.x, ankle.z).length() < room - LONGEST * size:
		return Vector3.ZERO
	var shift: Vector3 = Vector3.ZERO
	for _pass: int in 3: # (a corner is two sides)
		for side: int in 8:
			var ang: float = TAU * (float(side) + 0.5) / 8.0
			var out: Vector3 = Vector3(sin(ang), 0, cos(ang))
			var at: float = (ankle + shift).dot(out) - room
			if at < -LONGEST * size:
				continue
			var over: float = 0.0
			for p: Vector2 in OUTLINE:
				over = maxf(over, at + (turn * Vector3(p.x, 0, p.y)).dot(out) * size)
			if facing != Vector3.ZERO:
				over *= 1.0 - smoothstep(AHEAD_TO, AHEAD_FROM, facing.dot(out))
			var way: Vector3 = out - across * out.dot(across) * (1.0 - SIDEWAYS)
			shift -= way * over / way.dot(out)
	return shift
