## Reads a controller or the keyboard and packs it into one FightInput int.
## This is the ONLY place analog values exist; everything is quantised to on/off bits here.
extends RefCounted

const FightInput := preload("res://sim/FightInput.gd")
const Cfg := preload("res://sim/FightConfig.gd")

const STICK_DEADZONE: float = 0.35
const TRIGGER_THRESHOLD: float = 0.4
const FLICK_THRESHOLD: float = 0.6
## Degrees past a sector edge before the movement direction switches to the neighbouring
## 45-degree sector, so a stick held near an edge or a slowly turning camera can't flicker.
const SECTOR_HOLD_DEG: float = 12.0

## Sector -> sim bits. Sector 0 = toward the opponent, 2 = the sim's MOVE_RIGHT side,
## 4 = away, 6 = MOVE_LEFT side. Diagonals are slowed by the sim (DIAGONAL_PERMILLE).
const _SECTOR_BITS: Array[int] = [
	FightInput.MOVE_FWD,
	FightInput.MOVE_FWD | FightInput.MOVE_RIGHT,
	FightInput.MOVE_RIGHT,
	FightInput.MOVE_BACK | FightInput.MOVE_RIGHT,
	FightInput.MOVE_BACK,
	FightInput.MOVE_BACK | FightInput.MOVE_LEFT,
	FightInput.MOVE_LEFT,
	FightInput.MOVE_FWD | FightInput.MOVE_LEFT,
]


# --------------------------------------------------------------------------- movement (screen-relative)
# Movement is read as a SCREEN direction (x = right, y = up) and turned into the sim's
# opponent-relative MOVE bits through the camera the player is looking through
# (screen_move_sector + sector_bits). read_pad / read_keyboard below leave movement out.

static func pad_stick(device: int) -> Vector2:
	if not Input.get_connected_joypads().has(device):
		return Vector2.ZERO
	return Vector2(Input.get_joy_axis(device, JOY_AXIS_LEFT_X), -Input.get_joy_axis(device, JOY_AXIS_LEFT_Y))


static func keyboard_stick() -> Vector2:
	var v: Vector2 = Vector2.ZERO
	if Input.is_physical_key_pressed(KEY_W): v.y += 1.0
	if Input.is_physical_key_pressed(KEY_S): v.y -= 1.0
	if Input.is_physical_key_pressed(KEY_A): v.x -= 1.0
	if Input.is_physical_key_pressed(KEY_D): v.x += 1.0
	return v


## Which of the sim's 8 movement directions (sectors, see _SECTOR_BITS) best matches the stick
## ON SCREEN for the fighter standing at `me`, or -1 for a stick in the deadzone.
## The sim only knows toward / away / circle (and the four diagonals) relative to the opponent,
## so each of those 8 floor directions is put through the camera and the one that moves him
## closest to the stick's screen direction wins. This is not the same as turning the stick by
## the camera's yaw: steps into the depth of the picture are squashed on screen (the camera looks
## down), so a direction a few degrees off in the world can look 30+ degrees off on screen.
## They are measured at `ref`, a spot on the floor in the middle of the picture (the arena passes
## the point between the fighters), not at each fighter's own feet: there the lens' perspective
## would make "up" mean something different for the fighter on the left than for the one on the
## right (walking straight away from the lens off to one side drifts toward the middle), and
## holding up would circle one fighter but spiral the other outward. Measured this way both
## fighters circle when holding up / down, as on TV, and the on-screen error stays within the
## 8-direction limit (test/check_camera_controls.gd).
## `cam` is the camera's transform, `fov_deg` its vertical field of view.
## `prev` (last frame's sector) is kept unless another is SECTOR_HOLD_DEG better.
## Presentation only: the sim just gets the resulting bits, so it stays deterministic.
static func screen_move_sector(stick: Vector2, cam: Transform3D, fov_deg: float,
		me: Vector3, opp: Vector3, ref: Vector3, prev: int) -> int:
	if stick.length() < STICK_DEADZONE:
		return -1
	var u: Vector3 = opp - me
	u.y = 0.0
	# Same fallback as the sim when both stand on one spot.
	u = u.normalized() if u.length() > 0.0001 else Vector3(1, 0, 0)
	var r: Vector3 = u.cross(Vector3.UP) # the sim's "right": (-uy, ux) in sim x / y
	var inv: Transform3D = cam.affine_inverse()
	var th: float = tan(deg_to_rad(fov_deg) * 0.5)
	var feet: Vector3 = Vector3(ref.x, 0.0, ref.z)
	var c0: Vector3 = inv * feet
	var on_screen: bool = c0.z < -0.05
	var right_flat: Vector3 = Vector3(cam.basis.x.x, 0.0, cam.basis.x.z).normalized()
	var up_flat: Vector3 = Vector3(-cam.basis.z.x, 0.0, -cam.basis.z.z).normalized()
	var best: int = -1
	var best_err: float = 999.0
	var prev_err: float = 999.0
	for k: int in 8:
		# The sim's own speeds, so a diagonal points where the sim will really send him.
		var f: float = float(Cfg.WALK_FWD_MM) if k in [0, 1, 7] else (-float(Cfg.WALK_BACK_MM) if k in [3, 4, 5] else 0.0)
		var s: float = float(Cfg.WALK_SIDE_MM) if k in [1, 2, 3] else (-float(Cfg.WALK_SIDE_MM) if k in [5, 6, 7] else 0.0)
		var w: Vector3 = (u * f + r * s).normalized()
		var scr: Vector2
		var c1: Vector3 = inv * (feet + w * 0.05)
		if on_screen and c1.z < -0.05:
			# Screen position in pixel proportions (x scaled by aspect), y up.
			var a0: Vector2 = Vector2(c0.x / (-c0.z * th), c0.y / (-c0.z * th))
			var a1: Vector2 = Vector2(c1.x / (-c1.z * th), c1.y / (-c1.z * th))
			scr = a1 - a0
		else: # feet behind the lens: screen axes laid flat on the floor
			scr = Vector2(w.dot(right_flat), w.dot(up_flat))
		var err: float = absf(stick.angle_to(scr)) if scr.length() > 0.000001 else PI
		if err < best_err:
			best_err = err
			best = k
		if k == prev:
			prev_err = err
	if prev >= 0 and prev_err <= best_err + deg_to_rad(SECTOR_HOLD_DEG):
		return prev
	return best


static func sector_bits(sector: int) -> int:
	return 0 if sector < 0 else _SECTOR_BITS[sector]


# --------------------------------------------------------------------------- buttons

## Xbox-style layout (Godot uses Xbox names for every pad):
## Left stick = movement (pad_stick), X lead hand, Y rear hand, A teep, B rear leg kick,
## LB hook, LT body, RB knee, RT block, right stick flick = slip left/right, down = duck.
static func read_pad(device: int) -> int:
	if not Input.get_connected_joypads().has(device):
		return 0
	var b: int = 0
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


## Keyboard fallback for P1. Right hand J/I/K/L mirrors the X/Y/A/B diamond. Movement: keyboard_stick.
static func read_keyboard() -> int:
	var b: int = 0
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
