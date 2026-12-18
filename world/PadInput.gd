## Reads a controller or the keyboard and packs it into one FightInput int.
## This is the ONLY place analog values exist; everything is quantised to on/off bits here.
extends RefCounted

const FightInput := preload("res://sim/FightInput.gd")

const STICK_DEADZONE: float = 0.35
const TRIGGER_THRESHOLD: float = 0.4
const FLICK_THRESHOLD: float = 0.6


## Xbox-style layout (Godot uses Xbox names for every pad):
## Left stick move/circle, X lead hand, Y rear hand, A teep, B rear leg kick,
## LB hook, LT body, RB knee, RT block, right stick flick = slip left/right, down = duck.
static func read_pad(device: int) -> int:
	if not Input.get_connected_joypads().has(device):
		return 0
	var b: int = 0
	var lx: float = Input.get_joy_axis(device, JOY_AXIS_LEFT_X)
	var ly: float = Input.get_joy_axis(device, JOY_AXIS_LEFT_Y)
	if ly < -STICK_DEADZONE: b |= FightInput.MOVE_FWD
	if ly > STICK_DEADZONE: b |= FightInput.MOVE_BACK
	if lx < -STICK_DEADZONE: b |= FightInput.MOVE_LEFT
	if lx > STICK_DEADZONE: b |= FightInput.MOVE_RIGHT
	if Input.is_joy_button_pressed(device, JOY_BUTTON_X): b |= FightInput.LEAD
	if Input.is_joy_button_pressed(device, JOY_BUTTON_Y): b |= FightInput.REAR
	if Input.is_joy_button_pressed(device, JOY_BUTTON_A): b |= FightInput.KICK_LEAD
	if Input.is_joy_button_pressed(device, JOY_BUTTON_B): b |= FightInput.KICK_REAR
	if Input.is_joy_button_pressed(device, JOY_BUTTON_LEFT_SHOULDER): b |= FightInput.MOD_HOOK
	if Input.is_joy_button_pressed(device, JOY_BUTTON_RIGHT_SHOULDER): b |= FightInput.MOD_CLOSE
	if Input.get_joy_axis(device, JOY_AXIS_TRIGGER_LEFT) > TRIGGER_THRESHOLD: b |= FightInput.MOD_BODY
	if Input.get_joy_axis(device, JOY_AXIS_TRIGGER_RIGHT) > TRIGGER_THRESHOLD: b |= FightInput.BLOCK
	var rx: float = Input.get_joy_axis(device, JOY_AXIS_RIGHT_X)
	var ry: float = Input.get_joy_axis(device, JOY_AXIS_RIGHT_Y)
	if absf(rx) >= absf(ry):
		if rx < -FLICK_THRESHOLD: b |= FightInput.SLIP_LEFT
		if rx > FLICK_THRESHOLD: b |= FightInput.SLIP_RIGHT
	elif ry > FLICK_THRESHOLD:
		b |= FightInput.DUCK
	return b


## Keyboard fallback for P1. Right hand J/I/K/L mirrors the X/Y/A/B diamond.
static func read_keyboard() -> int:
	var b: int = 0
	if Input.is_physical_key_pressed(KEY_W): b |= FightInput.MOVE_FWD
	if Input.is_physical_key_pressed(KEY_S): b |= FightInput.MOVE_BACK
	if Input.is_physical_key_pressed(KEY_A): b |= FightInput.MOVE_LEFT
	if Input.is_physical_key_pressed(KEY_D): b |= FightInput.MOVE_RIGHT
	if Input.is_physical_key_pressed(KEY_J): b |= FightInput.LEAD
	if Input.is_physical_key_pressed(KEY_I): b |= FightInput.REAR
	if Input.is_physical_key_pressed(KEY_K): b |= FightInput.KICK_LEAD
	if Input.is_physical_key_pressed(KEY_L): b |= FightInput.KICK_REAR
	if Input.is_physical_key_pressed(KEY_Q): b |= FightInput.MOD_HOOK
	if Input.is_physical_key_pressed(KEY_E): b |= FightInput.MOD_BODY
	if Input.is_physical_key_pressed(KEY_SHIFT): b |= FightInput.MOD_CLOSE
	if Input.is_physical_key_pressed(KEY_SPACE): b |= FightInput.BLOCK
	if Input.is_physical_key_pressed(KEY_LEFT): b |= FightInput.SLIP_LEFT
	if Input.is_physical_key_pressed(KEY_RIGHT): b |= FightInput.SLIP_RIGHT
	if Input.is_physical_key_pressed(KEY_DOWN): b |= FightInput.DUCK
	return b
