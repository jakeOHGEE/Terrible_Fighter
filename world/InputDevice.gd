## Works out which device the player is using right now (keyboard, Xbox-style pad or
## PlayStation pad) so every on-screen prompt can show the right buttons. One instance lives
## in the arena; everything that shows a prompt asks it (or listens to `changed`).
##
## Rules:
## - Only real presses count: a key or pad button going down, or a stick/trigger pushed well
##   past its dead zone. Mouse movement and clicks never switch anything, and nor does a
##   drifting stick.
## - Hysteresis: after a switch, the prompts stay put for SWITCH_HOLD_MS. Input from the other
##   device during that time is remembered and applied afterwards only if the current device
##   has gone quiet, so mashing both never makes the prompts flicker.
## - Pads listed in `ignore_devices` (player 2's) never change player 1's prompts.
## Presentation only: the sim never sees any of this.
extends Node

signal changed(kind: int)

const KEYBOARD: int = 0
const XBOX: int = 1
const PLAYSTATION: int = 2
const KIND_NAMES: Array[String] = ["Keyboard", "Xbox", "PlayStation"]

const SWITCH_HOLD_MS: int = 500
const STICK_DEADZONE: float = 0.5
const TRIGGER_DEADZONE: float = 0.4
const SONY_VENDOR_ID: int = 0x054C
const PS_NAME_TAGS: Array[String] = ["ps3", "ps4", "ps5", "playstation", "dualsense",
	"dualshock", "sony"]

var kind: int = KEYBOARD
var ignore_devices: Array[int] = []
## For tests: when >= 0 this is used instead of the real clock (milliseconds).
var fake_now_ms: int = -1

var _last_switch_ms: int = -100000
var _last_current_ms: int = -100000
var _pending: int = -1
var _pending_ms: int = 0


func _ready() -> void:
	kind = initial_kind()
	Input.joy_connection_changed.connect(_on_joy_connection)


## Best guess before anything is pressed: the first connected pad, otherwise the keyboard.
static func initial_kind() -> int:
	var pads: Array[int] = Input.get_connected_joypads()
	return pad_kind(pads[0]) if not pads.is_empty() else KEYBOARD


## PlayStation if the pad says it's a Sony pad (by name or USB vendor), otherwise Xbox names:
## Xbox, generic and Switch-style pads all report the Xbox layout in Godot.
static func pad_kind(device: int) -> int:
	if not Input.get_connected_joypads().has(device):
		return XBOX
	var info: Dictionary = Input.get_joy_info(device)
	if int(str(info.get("vendor_id", "0"))) == SONY_VENDOR_ID:
		return PLAYSTATION
	var n: String = Input.get_joy_name(device).to_lower()
	for tag: String in PS_NAME_TAGS:
		if n.contains(tag):
			return PLAYSTATION
	return XBOX


func _input(event: InputEvent) -> void:
	var k: int = classify(event)
	if k >= 0:
		note(k)


## Which device kind an event means, or -1 if it shouldn't affect the prompts.
func classify(event: InputEvent) -> int:
	if event is InputEventKey:
		var ke: InputEventKey = event
		return KEYBOARD if ke.pressed and not ke.echo else -1
	if event is InputEventJoypadButton:
		var jb: InputEventJoypadButton = event
		if not jb.pressed or ignore_devices.has(jb.device):
			return -1
		return pad_kind(jb.device)
	if event is InputEventJoypadMotion:
		var jm: InputEventJoypadMotion = event
		if ignore_devices.has(jm.device):
			return -1
		var trig: bool = jm.axis == JOY_AXIS_TRIGGER_LEFT or jm.axis == JOY_AXIS_TRIGGER_RIGHT
		if absf(jm.axis_value) < (TRIGGER_DEADZONE if trig else STICK_DEADZONE):
			return -1
		return pad_kind(jm.device)
	return -1 # mouse, touch, etc.


## Records input from a device kind and switches when the rules allow it.
func note(k: int) -> void:
	var now: int = _now()
	if k == kind:
		_last_current_ms = now
		_pending = -1
		return
	if now - _last_switch_ms < SWITCH_HOLD_MS:
		_pending = k
		_pending_ms = now
		return
	_switch(k)


func _process(_delta: float) -> void:
	poll()


## Applies a switch that was held back by the hysteresis, once it's allowed.
func poll() -> void:
	if _pending < 0:
		return
	var now: int = _now()
	if now - _last_switch_ms < SWITCH_HOLD_MS:
		return
	if _last_current_ms >= _pending_ms:
		_pending = -1 # the current device was used again since: stay
		return
	_switch(_pending)


func _switch(k: int) -> void:
	_pending = -1
	_last_switch_ms = _now()
	_last_current_ms = _last_switch_ms
	if k == kind:
		return
	kind = k
	changed.emit(kind)


func _on_joy_connection(device: int, connected: bool) -> void:
	if connected or ignore_devices.has(device):
		return
	# The pad in use was unplugged and none is left: back to keyboard prompts.
	if kind != KEYBOARD and Input.get_connected_joypads().is_empty():
		_switch(KEYBOARD)


func _now() -> int:
	return fake_now_ms if fake_now_ms >= 0 else Time.get_ticks_msec()
