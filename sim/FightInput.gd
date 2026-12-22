## One fighter's input for one frame is a single int of these bits.
## The presentation layer packs controller/keyboard state into this int; the sim never reads devices.
## Analog sticks are quantised before they get here, so stick drift can't desync two machines.
extends RefCounted

const MoveDB := preload("res://sim/MoveDB.gd")

const MOVE_FWD: int = 1 << 0     # toward opponent
const MOVE_BACK: int = 1 << 1
const MOVE_LEFT: int = 1 << 2    # circle left
const MOVE_RIGHT: int = 1 << 3   # circle right
const LEAD: int = 1 << 4         # X  - lead hand
const REAR: int = 1 << 5         # Y  - rear hand
const KICK_LEAD: int = 1 << 6    # A  - lead (left) kick
const KICK_REAR: int = 1 << 7    # B  - rear leg kick
const MOD_HOOK: int = 1 << 8     # LB - hook variant
const MOD_BODY: int = 1 << 9     # LT - body variant
const MOD_CLOSE: int = 1 << 10   # RB - uppercuts (X/Y), high teeps (A/B)
const BLOCK: int = 1 << 11       # RT - high guard
const SLIP_LEFT: int = 1 << 12   # head to his own left (PadInput turns the screen direction into these)
const SLIP_RIGHT: int = 1 << 13  # ...to his right
const DUCK: int = 1 << 14        # ...toward the opponent: dips forward and under
const SLIP_BACK: int = 1 << 15   # ...away from him: leans back
## The four above are quick slips when they go down (a flick of the stick, or a key), and hold the head
## there for as long as they stay down if the stick position below is zero (keyboard).
## Head position asked for by the right stick, -100..100 each way (+x = his right, +y = forward), as two
## signed bytes. 0, 0 = the stance.
const HEAD_X_SHIFT: int = 16
const HEAD_Y_SHIFT: int = 24
const HEAD_MASK: int = (0xFF << HEAD_X_SHIFT) | (0xFF << HEAD_Y_SHIFT)
## Teeps to the body: the body and close modifiers held, and a kick button. LT + RB + A / E + Shift + K is
## the left one, LT + RB + B / E + Shift + L the right one. RB on its own is the high teep, LT the body kick.
const TEEP_CHORD: int = MOD_BODY | MOD_CLOSE | KICK_LEAD
const REAR_TEEP_CHORD: int = MOD_BODY | MOD_CLOSE | KICK_REAR

## High teeps, to the face: RB + A / Shift + K left, RB + B / Shift + L right. (These two used to be a second
## way to throw the right knee; the knees are on the guard button below.)
const HIGH_TEEP_CHORD: int = MOD_CLOSE | KICK_LEAD
const REAR_HIGH_TEEP_CHORD: int = MOD_CLOSE | KICK_REAR
## Push-off: L3 on the pad, F (or Space + Q + J) on the keyboard. PadInput turns those into this set of bits,
## which no pad buttons give by themselves: RT + LB + X is the lead hook.
const PUSH_OFF_CHORD: int = BLOCK | MOD_HOOK | MOD_CLOSE | LEAD

## The knees: hold the guard and press a kick button. RT + A / Space + K is the left (lead) knee,
## RT + B / Space + L the right (rear) one. Any other modifier picks its own strike, so
## LT + RT (low guard) + A is still the body kick.
const LEAD_KNEE_CHORD: int = BLOCK | KICK_LEAD
const REAR_KNEE_CHORD: int = BLOCK | KICK_REAR

const EVADE_NONE: int = MoveDB.EVADE_NONE
const EVADE_SLIP_LEFT: int = MoveDB.EVADE_SLIP_LEFT
const EVADE_SLIP_RIGHT: int = MoveDB.EVADE_SLIP_RIGHT
const EVADE_DUCK: int = MoveDB.EVADE_DUCK
const EVADE_BACK: int = MoveDB.EVADE_BACK


static func head_bits(x: int, y: int) -> int:
	return ((clampi(x, -100, 100) & 0xFF) << HEAD_X_SHIFT) | ((clampi(y, -100, 100) & 0xFF) << HEAD_Y_SHIFT)


static func head_x(buttons: int) -> int:
	return _signed((buttons >> HEAD_X_SHIFT) & 0xFF)


static func head_y(buttons: int) -> int:
	return _signed((buttons >> HEAD_Y_SHIFT) & 0xFF)


static func _signed(v: int) -> int:
	return clampi(v - 256 if v > 127 else v, -100, 100)


## The button of a quick slip (MoveDB.EVADE_*).
static func evade_bit(ev: int) -> int:
	return [0, SLIP_LEFT, SLIP_RIGHT, DUCK, SLIP_BACK][ev]


## Turns newly pressed strike buttons (+ held modifiers) into a move id.
static func strike_from(pressed: int, held: int) -> int:
	if pressed & LEAD:
		if held & MOD_BODY:
			return MoveDB.BODY_JAB
		if ((held | LEAD) & PUSH_OFF_CHORD) == PUSH_OFF_CHORD:
			return MoveDB.PUSH_OFF
		if held & MOD_HOOK:
			return MoveDB.LEAD_HOOK
		if held & MOD_CLOSE:
			return MoveDB.LEAD_UPPERCUT
		return MoveDB.JAB
	if pressed & REAR:
		if held & MOD_BODY:
			return MoveDB.BODY_CROSS
		if held & MOD_HOOK:
			return MoveDB.REAR_HOOK
		if held & MOD_CLOSE:
			return MoveDB.REAR_UPPERCUT
		return MoveDB.CROSS
	if pressed & KICK_LEAD:
		if (held & (MOD_BODY | MOD_CLOSE)) == (MOD_BODY | MOD_CLOSE):
			return MoveDB.TEEP
		if held & MOD_CLOSE:
			return MoveDB.LEAD_HIGH_TEEP
		if held & MOD_HOOK:
			return MoveDB.LEAD_HEAD_KICK
		if held & MOD_BODY:
			return MoveDB.LEAD_BODY_KICK
		if held & BLOCK:
			return MoveDB.LEAD_KNEE
		return MoveDB.LEAD_LEG_KICK
	if pressed & KICK_REAR:
		if (held & (MOD_BODY | MOD_CLOSE)) == (MOD_BODY | MOD_CLOSE):
			return MoveDB.REAR_TEEP
		if held & MOD_CLOSE:
			return MoveDB.REAR_HIGH_TEEP
		if held & MOD_HOOK:
			return MoveDB.HEAD_KICK
		if held & MOD_BODY:
			return MoveDB.BODY_KICK
		if held & BLOCK:
			return MoveDB.REAR_KNEE
		return MoveDB.REAR_LEG_KICK
	return MoveDB.NONE


## The guard button is part of this press (a knee or a push-off), not a guard of its own.
static func is_guard_strike(pressed: int, held: int) -> bool:
	var id: int = strike_from(pressed, held)
	return (held & BLOCK) != 0 and (MoveDB.is_knee(id) or MoveDB.is_push(id))


static func evade_from(pressed: int) -> int:
	if pressed & SLIP_LEFT:
		return EVADE_SLIP_LEFT
	if pressed & SLIP_RIGHT:
		return EVADE_SLIP_RIGHT
	if pressed & DUCK:
		return EVADE_DUCK
	if pressed & SLIP_BACK:
		return EVADE_BACK
	return EVADE_NONE
