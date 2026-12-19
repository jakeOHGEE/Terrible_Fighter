## Checks the input-device tracker: keyboard / pad switching, hysteresis, mouse and stick
## drift ignored, player 2's pad ignored. Run:
##   godot --headless --path . -s res://test/check_input_device.gd
extends SceneTree

const InputDevice := preload("res://world/InputDevice.gd")

var _fails: int = 0
var _count: int = 0


func _check(ok: bool, what: String) -> void:
	_count += 1
	if ok:
		print("  PASS  ", what)
	else:
		_fails += 1
		print("  FAIL  ", what)


func _key() -> InputEventKey:
	var e: InputEventKey = InputEventKey.new()
	e.keycode = KEY_J
	e.pressed = true
	return e


func _button(device: int, pressed: bool = true) -> InputEventJoypadButton:
	var e: InputEventJoypadButton = InputEventJoypadButton.new()
	e.device = device
	e.button_index = JOY_BUTTON_A
	e.pressed = pressed
	return e


func _axis(device: int, axis: int, v: float) -> InputEventJoypadMotion:
	var e: InputEventJoypadMotion = InputEventJoypadMotion.new()
	e.device = device
	e.axis = axis
	e.axis_value = v
	return e


func _init() -> void:
	var d: InputDevice = InputDevice.new()
	root.add_child(d)
	d.kind = InputDevice.KEYBOARD
	d.fake_now_ms = 10000
	var switches: Array[int] = []
	d.changed.connect(func(k: int) -> void: switches.append(k))

	d._input(_button(0))
	_check(d.kind == InputDevice.XBOX, "a pad button switches keyboard -> pad")
	d.fake_now_ms += 100
	d._input(_key())
	_check(d.kind == InputDevice.XBOX, "a key 0.1 s later does not switch back yet (hysteresis)")
	d.fake_now_ms += 600
	d.poll()
	_check(d.kind == InputDevice.KEYBOARD, "...but does once the hold is over and the pad went quiet")

	d.fake_now_ms += 1000
	d._input(_button(0))
	d.fake_now_ms += 100
	d._input(_key())
	d.fake_now_ms += 100
	d._input(_button(0))
	d.fake_now_ms += 600
	d.poll()
	_check(d.kind == InputDevice.XBOX, "mashing both: stays on the device used last")

	var n: int = switches.size()
	d.fake_now_ms += 2000
	d._input(_key())
	d.fake_now_ms += 2000
	var mm: InputEventMouseMotion = InputEventMouseMotion.new()
	mm.relative = Vector2(40, 10)
	d._input(mm)
	var mb: InputEventMouseButton = InputEventMouseButton.new()
	mb.pressed = true
	d._input(mb)
	_check(d.kind == InputDevice.KEYBOARD and switches.size() == n + 1, "mouse movement and clicks never switch")

	d.fake_now_ms += 2000
	d._input(_axis(0, JOY_AXIS_LEFT_X, 0.2))
	d._input(_button(0, false))
	_check(d.kind == InputDevice.KEYBOARD, "stick drift and button releases are ignored")
	d._input(_axis(0, JOY_AXIS_LEFT_X, 0.8))
	_check(d.kind == InputDevice.XBOX, "a real stick push switches to the pad")

	d.fake_now_ms += 2000
	d._input(_key())
	d.fake_now_ms += 2000
	d.ignore_devices = [1]
	d._input(_button(1))
	_check(d.kind == InputDevice.KEYBOARD, "player 2's pad doesn't change player 1's prompts")

	var echo: InputEventKey = _key()
	echo.echo = true
	_check(d.classify(echo) == -1, "key repeat doesn't count as a new press")
	print("%d / %d input device checks passed" % [_count - _fails, _count])
	quit(1 if _fails > 0 else 0)
