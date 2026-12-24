## Phase 1 debug arena: mannequin fighters (world/FighterRig.gd) driven by the integer FightSim.
## Presentation only. It reads sim state and events and never changes the sim's numbers.
##
## Open world/DebugArena.tscn and press F6 (Run Current Scene).
## P1 = controller 0 and/or keyboard. P2 = controller 1 if connected, otherwise the sparring dummy.
extends Node3D

const Cfg := preload("res://sim/FightConfig.gd")
const MoveDB := preload("res://sim/MoveDB.gd")
const FightInput := preload("res://sim/FightInput.gd")
const FightSim := preload("res://sim/FightSim.gd")
const FightState := preload("res://sim/FightState.gd")
const FighterState := preload("res://sim/FighterState.gd")
const DummyAI := preload("res://sim/DummyAI.gd")
const Scoring := preload("res://sim/Scoring.gd")
const FightSummary := preload("res://world/FightSummary.gd")
const PadInput := preload("res://world/PadInput.gd")
const InputDevice := preload("res://world/InputDevice.gd")
const ButtonGlyph := preload("res://world/ButtonGlyph.gd")
const CombatMath := preload("res://sim/CombatMath.gd")
const FighterRig := preload("res://world/FighterRig.gd")
const GymArena := preload("res://world/GymArena.gd")
const FightAudio := preload("res://world/FightAudio.gd")
const Blood := preload("res://world/Blood.gd")
const CutMap := preload("res://world/CutMap.gd")
const Cuts := preload("res://sim/Cuts.gd")
const DebugOverlay := preload("res://world/DebugOverlay.gd")
const MainMenu := preload("res://world/MainMenu.gd")
## Blood and cuts (priority 12). False = none.
const ENABLE_BLOOD: bool = true
const ENABLE_SOUND: bool = false
## Put the cage in the temporary gym (false: the old dark, empty arena around it).
const USE_GYM: bool = true

const MM_TO_M: float = 0.001
const P_COLORS: Array[Color] = [Color(0.85, 0.15, 0.15), Color(0.15, 0.35, 0.9)]
const HIT_FLASH_FRAMES: int = 6
const MESSAGE_FRAMES: int = 90
## Shown in the bottom-right corner. Bump it with every update so it's obvious which build is running.
const BuildInfo := preload("res://updater/BuildInfo.gd")
const Updater := preload("res://updater/Updater.gd")
const GAME_VERSION: String = BuildInfo.VERSION # the version lives in updater/BuildInfo.gd

var sim: FightSim
var ai_mode: int = DummyAI.MODE_SPAR
var _ai: DummyAI
var ai_level: int = DummyAI.LEVEL_AMATEUR
var weight_classes: Array[int] = [1, 1] # Middle / Middle
## Cameras (C / right-stick click cycles them). Movement always follows the camera on screen.
const CAM_SIDE: int = 0   # default: side-on broadcast view, both fighters across the screen
const CAM_BEHIND: int = 1 # over P1's right shoulder, Fight Night style (the old default)
const CAM_NAMES: Array[String] = ["Camera: side", "Camera: behind"]
var cam_mode: int = CAM_SIDE
var stick_override: Array = [null, null] # a Vector2 replaces that player's stick (tests)
var head_override: Array = [null, null] # ...and his right stick
var _head_mem: Array[Dictionary] = [{}, {}]
var _head_latch: Array[bool] = [false, false] # like _move_latch, for the right stick / arrows
var _latched_view: Transform3D = Transform3D.IDENTITY
var paused: bool = false
## Main menu (world/MainMenu.gd). The game opens on it; the automated tests run without a window
## and go straight into a fight, as before. Set this false before adding the scene to skip it.
var start_in_menu: bool = true
var menu_open: bool = false # the main menu is up: the fight behind it is frozen
var _menu: MainMenu
var _menu_mask_pending: bool = false # a menu button just started / resumed the fight
var _menu_held: int = 0 # fight buttons still held from that press: ignored until let go
## Main-menu showcase (presentation only): the player's fighter in his stance close to the camera
## on the right, outside the cage, while two CPUs fight a throwaway demo fight in the cage behind
## him. The demo uses its own DummyAIs and is thrown away (fresh _restart) when your fight starts.
const SHOWCASE_CAM: Vector3 = Vector3(5.8, 1.45, 1.6)  # inside the gym's camera margins, clear of the bags
const SHOWCASE_LOOK: Vector3 = Vector3(0.0, 1.0, 0.0)  # the cage centre: the demo fight sits mid-screen
const SHOWCASE_FOV: float = 40.0
const SHOWCASE_DIST: float = 1.9 # camera -> showcase fighter (m): waist up fills the right side
const SHOWCASE_SIDE: float = 0.6  # how far right of the view line he stands (m)
const DEMO_LEVEL: int = DummyAI.LEVEL_RANKED
const DEMO_RESTART_FRAMES: int = 240 # a finished demo fight starts again after 4 s
var _show_root: Node3D
var _show_rig: FighterRig
var _show_state: FighterState # a never-stepped fight-start state: standing in his guard
var _show_pos: Vector3
var _show_face: Vector3
var _show_attr: CameraAttributesPractical
var _demo_ai: Array[DummyAI] = []
var _demo_end: int = 0
var _checked_fights: int = 0 # fights started without a window: see _fight_seed
var _fade: ColorRect
var p1_override: int = -1 # >= 0 replaces P1's controls (automated tests and demos)
var p2_override: int = -1 # >= 0 replaces P2's controls / the AI (automated tests)
var p1_cpu: bool = false  # CPU vs CPU: P1 is played by its own DummyAI (V / D-pad right / HUD button)
var _ai1: DummyAI          # P1's CPU when p1_cpu
var _cpu_btn: Button
var pads_override: Array[int] = [] # non-empty replaces the connected-controller list (tests)

var _rigs: Array[FighterRig] = []
# Render interpolation: sim runs at 60 Hz, the screen may run faster. Positions are drawn
# between the previous and current tick so movement stays smooth at any refresh rate.
var _tick_held: bool = false # the last tick was part of an impact freeze: nothing moved in it
var _prev_pos: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _curr_pos: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _render_pos: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _last_hit: Array[Dictionary] = [{}, {}] # per defender, for ragdoll direction
var _fence_mat: ShaderMaterial
var _arena: Node3D = null
var _frame_mat: ShaderMaterial
var _flash: Array[int] = [0, 0]
var _camera: Camera3D
# Camera kick: an offset spring knocked along the direction of each hit (no random shake).
var _cam_kick: Vector3 = Vector3.ZERO
var _cam_kick_v: Vector3 = Vector3.ZERO
var reduced_motion: bool = false
var _last_defender: int = -1
var _hud_labels: Array[Label] = []
var _bars: Array[Dictionary] = []
var _clock_label: Label
var _message_label: Label
var _message_timer: int = 0
var _prev_debug_buttons: int = 0
var _hud_layer: CanvasLayer
var _summary: Control
var _input_dev: InputDevice
var _audio: FightAudio
var show_fps: bool = true # the frame counter bottom right (F3, or Settings)
var _fps_label: Label
var _fps_wait: float = 0.0
var _fps_shown: int = -1
var _prev_fps_key: bool = false
var _blood: Blood
var updater: Updater
var _update_label: Label
var _prev_update_key: bool = false
var _fov_kick: float = 0.0 # degrees the camera zooms in on a power shot (decays fast)
# Side camera: horizontal direction from the action out to the camera. It turns smoothly to stay
# side-on and keeps whichever side it is on, so fighters swap screen sides like on TV.
var _side_dir: Vector3 = Vector3(0, 0, 1)
var _side_turn_v: float = 0.0 # its turning speed (rad/s)
var _cam_vel: Vector3 = Vector3.ZERO # camera follow speed (m/s)
var _side_need: float = 4.6 # how far back the side camera wants to be to frame both fighters
var _fov_kick_prev: float = 0.0 # last frame's punch-in, taken off before easing to the goal fov
# Movement sector per player (PadInput.screen_move_sector), for its hysteresis.
var _move_sector: Array[int] = [-1, -1]
# On a camera switch a held stick keeps the old camera's directions until it is released.
var _move_latch: Array[bool] = [false, false]
var _latched_cam: Transform3D = Transform3D.IDENTITY
var _latched_fov: float = 34.0
var _view_xf: Transform3D = Transform3D.IDENTITY # where the camera is settling (see _camera_goal)
var _view_fov: float = 34.0
var _prev_mute_key: bool = false
var _prev_hide_key: bool = false
var _debug: DebugOverlay # O: reaction states, sweep meter, KO rolls, CPU mode
var _prev_debug_key: bool = false
var debug_on: bool = false # wanted; it still hides with the rest of the HUD (U, pause, menu)
var ui_hidden: bool = false # "hide all": every on-screen element except the end-of-fight summary
# Controller ownership. P1 = every pad that woke up together on the first press (a pad that
# Windows/Steam lists twice still counts as one player). P2 is the AI until a DIFFERENT pad
# presses Start, so an extra or virtual device can never switch the AI off by itself.
var _p1_pads: Array[int] = []
var _p2_pad: int = -1
var _pad_was_active: Dictionary = {} # device -> bool, for rising-edge detection
var _pad_start_prev: Dictionary = {} # device -> bool


func _ready() -> void:
	Engine.physics_ticks_per_second = Cfg.TICK_RATE
	# Which device the player is on decides every prompt (controls panel, rematch hint).
	_input_dev = InputDevice.new()
	_input_dev.name = "InputDevice"
	add_child(_input_dev)
	_input_dev.kind = InputDevice.initial_kind()
	_input_dev.changed.connect(_on_device_changed)
	# Update check: every launch, in the background (the fight never waits on it).
	updater = Updater.new()
	updater.name = "Updater"
	updater.current_version = GAME_VERSION
	add_child(updater)
	updater.status_changed.connect(_on_update_status)
	# The arena has loaded and drawn a frame: this version starts fine, keep it (see updater/Boot.gd).
	# Marked right away, so closing the game straight after a restart isn't mistaken for a crash.
	get_tree().process_frame.connect(Updater.mark_running, CONNECT_ONE_SHOT)
	# Not when run without a window (the automated tests): hundreds of test launches used up
	# GitHub's 60 checks an hour for the whole connection, so the real game got "HTTP 403".
	if DisplayServer.get_name() != "headless":
		get_tree().create_timer(3.0).timeout.connect(updater.check)
	# All sound is off for now (user's request, v0.2.22). Set ENABLE_SOUND to true to bring it back.
	if ENABLE_SOUND:
		_audio = FightAudio.new()
		_audio.name = "FightAudio"
		add_child(_audio)
	_build_environment()
	_build_physics_world()
	for i: int in 2:
		var rig: FighterRig = FighterRig.new()
		add_child(rig)
		rig.setup(i, P_COLORS[i], self)
		rig.set_weight_class(weight_classes[i])
		_rigs.append(rig)
	_rigs[1].guard_style = "compact" # (the two don't stand like twins)
	_rigs[0].opponent = _rigs[1]
	_rigs[1].opponent = _rigs[0]
	if ENABLE_BLOOD:
		_blood = Blood.new()
		_blood.name = "Blood"
		add_child(_blood)
		_blood.rigs = _rigs
	_camera = Camera3D.new()
	_camera.fov = 55.0
	add_child(_camera)
	_build_hud()
	_debug = DebugOverlay.new()
	_debug.name = "DebugOverlay"
	add_child(_debug)
	_build_showcase()
	_restart()
	_menu = MainMenu.new()
	_menu.name = "MainMenu"
	add_child(_menu)
	_menu.setup(self)
	if DisplayServer.get_name() != "headless":
		_menu.persist = true
		_menu.load_settings()
		_message("", Color.WHITE)
		if start_in_menu:
			open_menu()


## Main menu up: the showcase (your fighter close up, a CPU-vs-CPU demo in the cage behind him)
## and the fight HUD is put away.
func open_menu() -> void:
	menu_open = true
	paused = false
	_start_demo()
	_message("", Color.WHITE)
	_hud_layer.visible = false
	_set_showcase(true)
	_menu.open("home")


## "Fight" in the menu: close it, throw the demo away and start from round 1 with the chosen settings.
func start_fight() -> void:
	menu_open = false
	_hud_layer.visible = true
	_menu.close()
	_set_showcase(false)
	_demo_ai.clear()
	_prev_debug_buttons = -1 # nothing held on the way out counts as a fresh press
	_menu_mask_pending = true
	_restart()
	if _fade != null: # a quick fade in from black, so the cut from the demo isn't a jump
		_fade.color.a = 1.0
		create_tween().tween_property(_fade, "color:a", 0.0, 0.35)


## A new throwaway CPU-vs-CPU fight for behind the main menu. Its CPUs are its own (fixed level,
## spar mode): your difficulty, mode and P1 / P2 AIs are never touched.
func _start_demo() -> void:
	_restart()
	_demo_ai.clear()
	var s: int = _fight_seed()
	for i: int in 2:
		var a: DummyAI = DummyAI.new(s ^ (0xD3A0 + i * 7919))
		a.level = DEMO_LEVEL
		_demo_ai.append(a)
	_demo_end = 0


func _step_demo() -> void:
	if _demo_ai.size() < 2:
		return
	if sim.state.winner != -1:
		_demo_end += 1
		if _demo_end >= DEMO_RESTART_FRAMES:
			_start_demo()
			return
	_advance(_demo_ai[0].think(sim.state, 0, DummyAI.MODE_SPAR), _demo_ai[1].think(sim.state, 1, DummyAI.MODE_SPAR))


## Builds the showcase fighter (a third rig, never in the sim) with its own key and rim light.
func _build_showcase() -> void:
	_show_root = Node3D.new()
	_show_root.name = "MenuShowcase"
	add_child(_show_root)
	var fwd: Vector3 = SHOWCASE_LOOK - SHOWCASE_CAM
	fwd.y = 0.0
	fwd = fwd.normalized()
	var right: Vector3 = fwd.cross(Vector3.UP)
	_show_pos = SHOWCASE_CAM + fwd * SHOWCASE_DIST + right * SHOWCASE_SIDE
	_show_pos.y = 0.0
	_show_face = SHOWCASE_CAM - right * 0.9 # looks just past the camera, toward the menu
	_show_face.y = 0.0
	_show_rig = FighterRig.new()
	_show_root.add_child(_show_rig)
	_show_rig.setup(0, P_COLORS[0], _show_root)
	_show_rig.set_weight_class(weight_classes[0])
	_show_state = FightSim.new(1).fighter(0)
	var chest: Vector3 = _show_pos + Vector3.UP * 1.3
	var key: SpotLight3D = SpotLight3D.new()
	key.transform = Transform3D(Basis(), _show_pos - fwd * 1.3 - right * 0.9 + Vector3.UP * 2.4).looking_at(chest, Vector3.UP)
	key.spot_range = 4.5
	key.spot_angle = 32.0
	key.light_energy = 2.6
	key.light_color = Color(1.0, 0.93, 0.82)
	_show_root.add_child(key)
	var rim: OmniLight3D = OmniLight3D.new()
	rim.position = _show_pos + fwd * 0.9 + right * 0.5 + Vector3.UP * 2.0
	rim.omni_range = 2.2
	rim.light_energy = 1.6
	rim.light_color = Color(0.7, 0.8, 1.0)
	_show_root.add_child(rim)
	# Soft depth of field: the close-up is sharp, the cage fight behind a little soft.
	_show_attr = CameraAttributesPractical.new()
	_show_attr.dof_blur_far_enabled = true
	_show_attr.dof_blur_far_distance = SHOWCASE_DIST + 1.2
	_show_attr.dof_blur_far_transition = 2.5
	_show_attr.dof_blur_amount = 0.05
	var fl: CanvasLayer = CanvasLayer.new()
	fl.layer = 30
	add_child(fl)
	_fade = ColorRect.new()
	_fade.color = Color(0, 0, 0, 0)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fade.set_anchors_preset(Control.PRESET_FULL_RECT)
	fl.add_child(_fade)
	_set_showcase(false)


func _set_showcase(on: bool) -> void:
	if _show_root == null:
		return
	_show_root.visible = on
	_show_root.process_mode = Node.PROCESS_MODE_INHERIT if on else Node.PROCESS_MODE_DISABLED
	_camera.attributes = _show_attr if on else null
	_camera.h_offset = 0.0
	if on:
		_show_rig.set_weight_class(weight_classes[0])
		_show_rig.reset_pose(_show_pos, _show_face)


## Showcase camera: fixed composition with a slow, small drift (less with reduced motion).
func _showcase_camera() -> void:
	var t: float = float(Time.get_ticks_msec()) * 0.001
	var sway: Vector3 = Vector3(sin(t * 0.23) * 0.05, sin(t * 0.31) * 0.025, cos(t * 0.19) * 0.05)
	_camera.position = SHOWCASE_CAM + sway * (0.3 if reduced_motion else 1.0)
	_camera.look_at(SHOWCASE_LOOK, Vector3.UP)
	_camera.fov = SHOWCASE_FOV
	_cam_kick = Vector3.ZERO
	_cam_kick_v = Vector3.ZERO
	_cam_vel = Vector3.ZERO
	_fov_kick = 0.0
	_fov_kick_prev = 0.0


func set_paused(p: bool) -> void:
	paused = p
	_message("PAUSED" if paused else "", Color.WHITE)
	if ui_hidden:
		_message_label.visible = paused # pausing always says so, even with the UI hidden
	if _menu != null and not menu_open:
		_hud_layer.visible = not paused # the pause menu covers it (and shows the update line itself)
		if paused:
			_menu.open("pause")
		else:
			_menu.close()


## Resume picked in the pause menu: the button that picked it (A, Space, B ...) is also a
## fight button, so it is ignored until it is let go.
func resume_from_menu() -> void:
	_prev_debug_buttons = -1
	_menu_mask_pending = true
	set_paused(false)


## Every fight is a new one, seeded from the clock. Without a window (the automated checks) they come in a fixed order
## instead: the same check sees the same fights every time, or it passes and fails by the moment it was started.
## FIGHT_SEED=1, 2, .. in the environment gives it other ones.
func _fight_seed() -> int:
	if DisplayServer.get_name() != "headless":
		return int(Time.get_ticks_msec()) & 0x7FFFFFFF
	_checked_fights += 1
	return 1000 + _checked_fights * 7919 + int(OS.get_environment("FIGHT_SEED")) * 1000003


func _restart() -> void:
	var seed_value: int = _fight_seed()
	sim = FightSim.new(seed_value)
	_ai = DummyAI.new(seed_value ^ 0x5EED)
	_ai.level = ai_level
	_ai1 = DummyAI.new(seed_value ^ 0xC0DE)
	_ai1.level = ai_level
	for i: int in 2:
		sim.fighter(i).weight_class = weight_classes[i]
		_rigs[i].stroll.who = seed_value * 2 + i # (his way of walking, for this fight)
	_snap_fighters()
	if _summary != null:
		_summary.queue_free()
		_summary = null
	if _blood != null:
		_blood.state = sim.state
		_blood.reset()
	if _debug != null:
		_debug.reset()
	_message("ROUND 1  -  FIGHT!", Color(1, 0.85, 0.3))
	_snap_camera()


## Jump visuals straight to the sim positions (fight start, new round).
const GUARD_UP_FRAMES: int = 45       # this long before the next round their hands come up


func _snap_fighters() -> void:
	for i: int in 2:
		_curr_pos[i] = _world_pos(sim.fighter(i))
		_prev_pos[i] = _curr_pos[i]
		_render_pos[i] = _curr_pos[i]
	for i: int in 2:
		_rigs[i].reset_pose(_curr_pos[i], _curr_pos[1 - i])


# --------------------------------------------------------------------------- frame loop

func _physics_process(_delta: float) -> void:
	if menu_open:
		_update_devices() # pads can still claim P1 / join as P2 while the menu is up
		_step_demo()
		return
	_handle_debug_buttons()
	if paused or menu_open:
		return
	# Head movement is camera-relative too: the right stick / arrows go the way you push on screen.
	# (Through the picture as it is right now, not _view_xf: moving the head can't turn the camera back.)
	var turn: Array[float] = [0.0, 0.0]
	for i: int in 2:
		turn[i] = PadInput.screen_head_turn(_latched_view if _head_latch[i] else _camera.global_transform, _curr_pos[i], _curr_pos[1 - i])
	var p1: int = PadInput.read_keyboard(turn[0])
	var sticks: Array[Vector2] = [PadInput.keyboard_stick(), Vector2.ZERO]
	for d: int in _p1_pads:
		var pad: int = PadInput.read_pad(d, turn[0])
		p1 |= pad & ~FightInput.HEAD_MASK if p1 & FightInput.HEAD_MASK else pad # one stick moves the head
		sticks[0] += PadInput.pad_stick(d)
	if _menu_mask_pending:
		_menu_mask_pending = false
		_menu_held = p1 & ~FightInput.HEAD_MASK
	_menu_held &= p1
	p1 &= ~_menu_held
	var p2: int
	if _p2_pad >= 0:
		p2 = PadInput.read_pad(_p2_pad, turn[1])
		sticks[1] = PadInput.pad_stick(_p2_pad)
	elif stick_override[1] != null:
		p2 = 0 # a test drives P2's stick: the AI stays out
	else:
		p2 = _ai.think(sim.state, 1, ai_mode)
	if head_override[0] != null:
		p1 |= PadInput.head_from_stick(_head_mem[0], head_override[0], turn[0])
	if head_override[1] != null:
		p2 |= PadInput.head_from_stick(_head_mem[1], head_override[1], turn[1])
	var head_keys: int = FightInput.HEAD_MASK | FightInput.SLIP_LEFT | FightInput.SLIP_RIGHT | FightInput.DUCK | FightInput.SLIP_BACK
	_head_latch[0] = _head_latch[0] and p1 & head_keys != 0 # let go: follow the camera again
	_head_latch[1] = _head_latch[1] and p2 & head_keys != 0
	# Movement is camera-relative: the stick's screen direction becomes the sim's
	# toward / away / circle bits here, so the sim never sees the camera.
	var human: Array[bool] = [true, _p2_pad >= 0 or stick_override[1] != null]
	if p1_cpu and stick_override[0] == null:
		# CPU vs CPU: P1's own AI plays (same level); the pads / keyboard only drive the menus.
		p1 = _ai1.think(sim.state, 0, DummyAI.MODE_SPAR)
		human[0] = false
	for i: int in 2:
		if stick_override[i] != null:
			sticks[i] = stick_override[i]
		if not human[i]:
			_move_sector[i] = -1
			continue
		if sticks[i].length() < PadInput.STICK_DEADZONE:
			_move_latch[i] = false # stick back to neutral: follow the camera again
		var cam_xf: Transform3D = _latched_cam if _move_latch[i] else _view_xf
		var fov: float = _latched_fov if _move_latch[i] else _view_fov
		var ref: Vector3 = (_curr_pos[0] + _curr_pos[1]) * 0.5
		_move_sector[i] = PadInput.screen_move_sector(sticks[i], cam_xf, fov, _curr_pos[i], _curr_pos[1 - i], ref, _move_sector[i])
	p1 |= PadInput.sector_bits(_move_sector[0])
	if human[1]:
		p2 |= PadInput.sector_bits(_move_sector[1])
	if p1_override >= 0:
		p1 = p1_override
	if p2_override >= 0:
		p2 = p2_override
	_advance(p1, p2)


## One sim tick with these inputs, then events, hit flashes and the message timer.
func _advance(p1: int, p2: int) -> void:
	for i: int in 2:
		_prev_pos[i] = _curr_pos[i]
	_tick_held = sim.state.hitstop > 0
	var events: Array[Dictionary] = sim.step(p1, p2)
	for i: int in 2:
		_curr_pos[i] = _world_pos(sim.fighter(i))
	for e: Dictionary in events:
		_on_event(e)
	for i: int in 2:
		if _flash[i] > 0:
			_flash[i] -= 1
	if _message_timer > 0:
		_message_timer -= 1
		if _message_timer == 0:
			_message_label.text = ""


func _process(delta: float) -> void:
	_update_fps(delta)
	if sim == null:
		return
	# Hold the exact pose during the impact freeze (no interpolation back and forth).
	var frozen: bool = sim.state.hitstop > 0
	# (The tick that ends the freeze moves nobody either: drawn as a step, every strike went back a frame and played it again.)
	var alpha: float = 1.0 if paused or frozen or _tick_held else Engine.get_physics_interpolation_fraction()
	if _show_root != null and _show_root.visible:
		_show_rig.reduced_motion = reduced_motion
		_show_rig.update_visual(_show_state, _show_pos, _show_face, 1.0, delta, false)
	for i: int in 2:
		_render_pos[i] = _prev_pos[i].lerp(_curr_pos[i], alpha)
	# (Whoever is striking is posed last: his limb stops on the other one where he is now, not where he was a frame ago.)
	var first: int = 1 if _strike_near(0) > _strike_near(1) else 0
	for i: int in [first, 1 - first]:
		var st: FightState = sim.state
		var me: FighterState = sim.fighter(i)
		var him: FighterState = sim.fighter(1 - i)
		var done: bool = me.move_id == MoveDB.NONE and me.react_t == 0
		_rigs[i].stroll.resting = st.winner == -1 and (st.break_frames_left > 0 or (st.kd_reset > 0 and st.kd_reset_ready < 12 and done))
		# (The other one is down, or out: he has seen it and stands there a moment.)
		_rigs[i].stroll.watching = me.move_id == MoveDB.NONE and me.buffered_move == MoveDB.NONE and me.kd_timer == 0 and me.is_ko == 0 \
			and him.fall_t <= Cfg.KD_SEEN_FRAMES and (him.kd_timer > 0 or him.is_ko == 1 and him.ko_stumble == 0)
		_rigs[i].stroll.unhurried = st.kd_reset > 0
		_rigs[i].stroll.ready_soon = st.kd_reset_ready > 0 or st.break_walk == 0 and st.break_frames_left > 0 and st.break_frames_left <= GUARD_UP_FRAMES
		_rigs[i].reduced_motion = reduced_motion
		_rigs[i].update_visual(sim.fighter(i), _render_pos[i], _render_pos[1 - i], alpha, delta,
			_flash[i] > 0, frozen and i == _last_defender)
	if _strike_near(first) > -999 and _strike_near(1 - first) > -999:
		_rigs[first].settle_again()
	_rigs[first].make_room()
	if _blood != null:
		_blood.state = sim.state
		_blood.paused = paused
	_update_camera(delta)
	_update_fence_focus()
	_update_hud()
	_debug.visible = debug_on and _hud_layer.visible and not ui_hidden
	_debug.refresh(sim, [_ai1 if p1_cpu else null,
		_ai if _p2_pad < 0 and ai_mode == DummyAI.MODE_SPAR else null])


## How far along his strike is: frames past the end of its wind-up (negative: still to go), very low when there is none.
func _strike_near(i: int) -> int:
	var f: FighterState = sim.fighter(i)
	return -999 if f.move_id == MoveDB.NONE else f.move_frame - int(MoveDB.get_move(f.move_id)["windup"])


## True while any button on a pad is held. Sticks and triggers are left out on purpose: some
## devices (pedals, virtual pads) report a stuck axis, and they must never claim a player.
static func _pad_active(d: int) -> bool:
	for btn: int in [JOY_BUTTON_A, JOY_BUTTON_B, JOY_BUTTON_X, JOY_BUTTON_Y, JOY_BUTTON_BACK,
			JOY_BUTTON_START, JOY_BUTTON_LEFT_SHOULDER, JOY_BUTTON_RIGHT_SHOULDER,
			JOY_BUTTON_LEFT_STICK, JOY_BUTTON_RIGHT_STICK, JOY_BUTTON_DPAD_UP,
			JOY_BUTTON_DPAD_DOWN, JOY_BUTTON_DPAD_LEFT, JOY_BUTTON_DPAD_RIGHT]:
		if Input.is_joy_button_pressed(d, btn):
			return true
	return false


## Works out which controller belongs to whom. Runs every tick before input is read.
func _update_devices() -> void:
	var pads: Array[int] = pads_override if not pads_override.is_empty() \
		else Input.get_connected_joypads()
	for d: int in _p1_pads.duplicate():
		if not pads.has(d):
			_p1_pads.erase(d)
	if _p2_pad >= 0 and not pads.has(_p2_pad):
		_p2_pad = -1
		_message("P2 CONTROLLER DISCONNECTED - AI TAKES OVER", Color.WHITE)
	# Pads whose buttons were pressed this tick (rising edge). P1 is the first pad to press a
	# button, plus any pad pressed in the same tick (Windows/Steam duplicates of it).
	var woke: Array[int] = []
	for d: int in pads:
		var active: bool = _pad_active(d)
		if active and _pad_was_active.has(d) and not bool(_pad_was_active[d]):
			woke.append(d)
		_pad_was_active[d] = active
	if _p1_pads.is_empty():
		for d: int in woke:
			if d != _p2_pad:
				_p1_pads.append(d)
	# Join / leave as P2: Start on a pad that isn't P1's joins, Back on the P2 pad leaves.
	var p1_start: bool = false
	for d: int in _p1_pads:
		p1_start = p1_start or Input.is_joy_button_pressed(d, JOY_BUTTON_START)
	for d: int in pads:
		var start: bool = Input.is_joy_button_pressed(d, JOY_BUTTON_START)
		var start_pressed: bool = start and not bool(_pad_start_prev.get(d, false))
		_pad_start_prev[d] = start
		if start_pressed and not p1_start and not _p1_pads.has(d) and _p2_pad != d:
			_p2_pad = d
			_message("PLAYER 2 JOINED", Color(0.5, 0.7, 1.0))
	if _p2_pad >= 0 and Input.is_joy_button_pressed(_p2_pad, JOY_BUTTON_BACK):
		_p2_pad = -1
		_message("PLAYER 2 LEFT - AI TAKES OVER", Color.WHITE)
	if _input_dev != null:
		_input_dev.ignore_devices.clear()
		if _p2_pad >= 0:
			_input_dev.ignore_devices.append(_p2_pad)


func _p1_pad_button(btn: int) -> bool:
	for d: int in _p1_pads:
		if Input.is_joy_button_pressed(d, btn):
			return true
	return false


func _handle_debug_buttons() -> void:
	_update_devices()
	# Bit 0 restart, 1 dummy mode, 2 camera, 3 pause. Pad: Start pauses, Share / View (the
	# "Back" button) restarts, D-pad left = dummy mode, D-pad up = hide all UI.
	var b: int = 0
	# While the pause menu is up the D-pad moves through it, so its shortcuts are off.
	var dpad: bool = not (paused and _menu != null and _menu.visible)
	if Input.is_physical_key_pressed(KEY_R) or _p1_pad_button(JOY_BUTTON_BACK):
		b |= 1
	if Input.is_physical_key_pressed(KEY_TAB) or (dpad and _p1_pad_button(JOY_BUTTON_DPAD_LEFT)):
		b |= 2
	if Input.is_physical_key_pressed(KEY_C) or _p1_pad_button(JOY_BUTTON_RIGHT_STICK):
		b |= 4
	if Input.is_physical_key_pressed(KEY_P) or _p1_pad_button(JOY_BUTTON_START):
		b |= 8
	if Input.is_physical_key_pressed(KEY_H):
		b |= 16
	if Input.is_physical_key_pressed(KEY_M):
		b |= 32
	if Input.is_physical_key_pressed(KEY_V) or (dpad and _p1_pad_button(JOY_BUTTON_DPAD_RIGHT)):
		b |= 64 << 8 # after the level keys 1-5
	if (b & ~_prev_debug_buttons) & (64 << 8):
		set_cpu_vs_cpu(not p1_cpu)
	for k: int in DummyAI.LEVEL_NAMES.size():
		if Input.is_physical_key_pressed(KEY_1 + k):
			b |= 64 << k
	var pressed: int = b & ~_prev_debug_buttons
	_prev_debug_buttons = b
	if pressed & 1:
		_restart()
	if pressed & 2:
		ai_mode = (ai_mode + 1) % DummyAI.MODE_COUNT
		_message("Dummy: " + DummyAI.MODE_NAMES[ai_mode], Color.WHITE)
	if pressed & 4:
		set_camera_mode((cam_mode + 1) % CAM_NAMES.size())
	if pressed & 16:
		_set_controls_open(not _controls_open)
	var hide_key: bool = Input.is_physical_key_pressed(KEY_U) or (dpad and _p1_pad_button(JOY_BUTTON_DPAD_UP))
	if hide_key and not _prev_hide_key:
		set_ui_hidden(not ui_hidden)
	_prev_hide_key = hide_key
	var debug_key: bool = Input.is_physical_key_pressed(KEY_O)
	if debug_key and not _prev_debug_key:
		debug_on = not debug_on
	_prev_debug_key = debug_key
	# Download an available update: only while paused, so Y never clashes with a fight button.
	var upd_key: bool = Input.is_physical_key_pressed(KEY_F) or _p1_pad_button(JOY_BUTTON_Y)
	if upd_key and not _prev_update_key and paused and updater != null and updater.state == "available":
		updater.download()
	_prev_update_key = upd_key
	var fps_key: bool = Input.is_physical_key_pressed(KEY_F3)
	if fps_key and not _prev_fps_key:
		set_fps_shown(not show_fps)
		if _menu != null:
			_menu._changed() # remembered like the choice in the settings menu
	_prev_fps_key = fps_key
	var mute_key: bool = Input.is_physical_key_pressed(KEY_N)
	if mute_key and not _prev_mute_key and _audio != null:
		_audio.set_muted(not _audio.muted)
		_message("Sound " + ("OFF" if _audio.muted else "ON"), Color.WHITE)
	_prev_mute_key = mute_key
	if pressed & 32:
		reduced_motion = not reduced_motion
		_message("Reduced motion " + ("ON" if reduced_motion else "OFF"), Color.WHITE)
	for k: int in DummyAI.LEVEL_NAMES.size():
		if pressed & (64 << k):
			_set_ai_level(k)
	if pressed & 8:
		set_paused(not paused)


func _on_event(e: Dictionary) -> void:
	if _debug != null:
		_debug.on_event(e, sim.state)
	if _blood != null:
		_blood.on_event(e)
	if _audio != null:
		_audio.on_event(e, e.has("move") and int(e["move"]) >= 0 and MoveDB.is_kick(int(e["move"])))
	match String(e["type"]):
		"checked":
			_rigs[int(e["attacker"])].on_checked(int(e["move"]), int(e["bad"]))
			_kick_camera(int(e["attacker"]), 0.3 + 0.25 * float(e["bad"]))
			_message(["CHECKED", "CHECKED  -  THAT HURT HIS SHIN", "CHECKED HARD  -  HIS LEG GIVES"][int(e["bad"])], Color(1, 0.85, 0.3), 45)
		"caught":
			_message("CAUGHT THE KICK", Color(1, 0.7, 0.2), 50)
		"pushed":
			_rigs[int(e["defender"])].on_pushed(int(e["power"]), bool(e["braced"]))
			_kick_camera(int(e["defender"]), 0.4)
			_message("HOLDS HIS GROUND" if bool(e["braced"]) else "PUSHED OFF", Color(0.9, 0.9, 0.9), 30)
		"kd_recover":
			if sim.state.winner == -1 and sim.state.break_frames_left == 0:
				_message("BACK UP  +%d HEALTH\nBack to your corners" % int(e.get("recovered", 0)),
					Color(0.6, 1.0, 0.6), 90)
		"feint":
			if int(e["fighter"]) == 0:
				_message("FEINT", Color(0.8, 0.8, 0.85), 20)
		"stumble":
			if bool(e.get("sweep", false)):
				_message("LEG SWEPT  -  LOSES HIS FOOTING", Color(1, 0.8, 0.4), 50)
			else:
				_message("STUMBLES", Color(0.9, 0.75, 0.5), 25)
		"swept":
			_rigs[int(e["fighter"])].on_swept(int(e["outcome"]), bool(e.get("held", false)))
			_kick_camera(int(e["fighter"]), 0.6)
		"slipped_down":
			_message("%s\nSweep - not a knockdown" % ("CAUGHT AND SWEPT OFF HIS FEET" if bool(e.get("held", false)) else "SWEPT OFF HIS FEET"), Color(1, 0.8, 0.4), 75)
			_drop(int(e["fighter"]))
		"fight_resumed":
			if sim.state.winner == -1:
				_message("FIGHT!", Color(1, 0.85, 0.3), 45)
		"strike_start":
			if bool(e.get("too_close", false)):
				_message("TOO CLOSE FOR A HIGH TEEP - TEEP" if MoveDB.is_teep(int(e["move"])) \
					else "TOO CLOSE FOR A HEAD KICK - BODY KICK", Color(0.9, 0.9, 0.9), 50)
		"hit":
			var d: int = e["defender"]
			_flash[d] = HIT_FLASH_FRAMES
			_last_hit[d] = e
			_rigs[d].on_hit(int(e["zone"]), int(e["damage"]), int(e["move"]), bool(e["counter"]), false,
				bool(e.get("absorbed", false)), int(e.get("way", 0)), int(e.get("eff", -1)))
			_damage_popup(int(e["defender"]), int(e["damage"]), int(e["zone"]), false, bool(e["counter"]),
				int(e.get("momentum", 0)))
			# Light shots nudge the camera a little; power shots and counters punch it in.
			var power: bool = float(e["damage"]) >= 90.0 or bool(e["counter"])
			_kick_camera(d, (0.45 if power else 0.25) + float(e["damage"]) / 140.0)
			if power:
				_fov_kick = maxf(_fov_kick, clampf(float(e["damage"]) / 40.0, 2.0, 4.5) * (0.3 if reduced_motion else 1.0))
			_last_defender = d
			if bool(e.get("punish", false)):
				var into: String = "DIPPED INTO IT" if int(e["evade"]) == FightInput.EVADE_DUCK \
					else "SLIPPED INTO IT"
				if MoveDB.is_knee(int(e["move"])):
					into = "KNEE TO THE FACE"
				_message("%s  x%.2f" % [into, float(e["mult"]) / 1000.0], Color(1, 0.55, 0.1))
				_kick_camera(d, 1.6)
			elif String(e.get("counter_kind", "")) == "around_guard":
				_message(["AROUND THE GUARD", "PARTLY BLOCKED", "UNDER THE GUARD", "AROUND THE GUARD", "OVER THE GUARD"][int(e.get("way", 0))], Color(0.9, 0.9, 0.9))
			elif String(e.get("counter_kind", "")) != "":
				var names: Dictionary = {"one_leg": "CAUGHT ON ONE LEG", "caught_moving": "CAUGHT MOVING",
					"stopped": "TEEP STOPS THE PRESSURE",
					"leaning": "CAUGHT LEANING BACK", "out_of_position": "FOUND THE HEAD"}
				_message("%s  x%.2f" % [names.get(String(e["counter_kind"]), "COUNTER"),
					float(e["mult"]) / 1000.0], Color(1, 0.8, 0.2))
			elif bool(e.get("absorbed", false)):
				_message("PUNCHES THROUGH IT", Color(1, 0.75, 0.45), 30)
			elif bool(e["counter"]):
				_message("COUNTER  x%.2f" % (float(e["mult"]) / 1000.0), Color(1, 0.8, 0.2))
			elif int(e.get("range_pm", 1000)) < 800:
				_message("SMOTHERED", Color(0.75, 0.75, 0.75), 30)
			elif int(e.get("chain_hits", 0)) >= 3:
				_message("%d-HIT COMBO" % int(e["chain_hits"]), P_COLORS[int(e["attacker"])].lightened(0.4))
			elif bool(e.get("surge", false)):
				_message("MOMENTUM TEEP", Color(0.9, 0.9, 0.9), 30)
		"cut":
			_message("P%d %s  -  %s" % [int(e["fighter"]) + 1, "CUT REOPENED" if bool(e["reopened"]) \
				else ("CUT" if bool(e["opened"]) else "CUT GETS WORSE"),
				String(Cuts.NAMES[int(e["spot"])]).to_upper()], Color(1, 0.25, 0.25), 60)
		"bleed":
			if bool(e["opened"]):
				_message("P%d %s" % [int(e["fighter"]) + 1, "NOSEBLEED" if int(e["where"]) == 0 else "BLOOD FROM THE MOUTH"], Color(1, 0.25, 0.25), 60)
		"blocked":
			_rigs[int(e["defender"])].on_hit(0, int(e["damage"]) * 6, int(e["move"]), false, true)
			_last_defender = int(e["defender"])
			_kick_camera(int(e["defender"]), 0.35)
			if int(e["damage"]) > 0:
				_damage_popup(int(e["defender"]), int(e["damage"]), 0, true, false)
		"stagger":
			var sd: int = e["fighter"]
			_rigs[sd].on_stagger(int(e["eff"]), bool(e["save"]), Vector3(float(e["way_x"]), 0.0, float(e["way_y"])) * 0.001)
			if bool(e["save"]) and not bool(e["fall"]):
				_message("STAGGERED", Color(1, 0.7, 0.3))
		"off_balance":
			if bool(e["struggle"]):
				_message("FIGHTS TO STAY UP", Color(1, 0.6, 0.25), 60)
		"cage":
			var cd: int = e["fighter"]
			_rigs[cd].on_cage()
			_kick_camera(cd, 1.0)
			_message("INTO THE CAGE", Color(0.85, 0.85, 1.0))
		"gassed":
			if int(e["fighter"]) == 0:
				_message("GASSED  -  strikes are slow and weak", Color(0.6, 1.0, 0.6))
		"evaded":
			_message("%s%s" % ["TIMED " if bool(e["timed"]) else "", "LEAN BACK" if bool(e["pulled"]) else "SLIP"],
				Color(0.6, 0.9, 1.0) if not bool(e["timed"]) else Color(0.5, 1.0, 0.85))
		"guard_break":
			_rigs[int(e["fighter"])].on_guard_break()
			_kick_camera(int(e["fighter"]), 0.6)
			_message("GUARD BROKEN - GET OUT OF RANGE", Color(1, 0.5, 0.2))
		"knockdown":
			var knee: bool = int(e.get("kind", 0)) == 1
			_message("%s  %d of %d\n%s" % ["FLASH KNOCKDOWN" if knee else "KNOCKDOWN", int(e["count"]),
				Cfg.TKO_KNOCKDOWNS_PER_ROUND, "Takes a knee - neutral corner" if knee else "Neutral corner"],
				Color(1, 0.3, 0.3))
			_kick_camera(int(e["fighter"]), 1.8)
			if not knee:
				_drop(int(e["fighter"]))
		"kneel":
			# On a knee, but not a knockdown (no count, the clock runs): body shots, or a leg sweep.
			if bool(e.get("sweep", false)):
				_message("LEG SWEPT  -  DROPS TO A KNEE", Color(1, 0.8, 0.4), 60)
			else:
				_message("HURT  -  TAKES A KNEE", Color(1, 0.6, 0.25))
				_kick_camera(int(e["fighter"]), 1.0)
		"ko":
			_message("KNOCKOUT!", Color(1, 0.2, 0.2))
			# A delayed KO stays on his feet a moment: hold the summary back until he's down.
			_summary_delay = float(e.get("delayed", 0)) / 60.0
			_kick_camera(int(e["fighter"]), 2.2)
			_drop(int(e["fighter"]))
		"fall_strike": # (on his way down: it costs him a little)
			if _rigs[int(e["attacker"])].after_landed():
				_kick_camera(int(e["defender"]), 0.3)
		"after_strike": # (he is out already: no number, no flash, and it changes nothing)
			if _rigs[int(e["attacker"])].after_landed():
				_kick_camera(int(e["defender"]), 0.3)
			_hold_summary(SUMMARY_AFTER_LAST)
		"round_end":
			if sim.state.winner == -1:
				_message("END OF ROUND %d" % int(e["round"]), Color.WHITE, Cfg.ROUND_BREAK_FRAMES)
		"round_start":
			# (They walked out to their marks already: only put them there if they are somewhere else.)
			if _curr_pos[0].distance_to(_world_pos(sim.fighter(0))) > 0.05 or _curr_pos[1].distance_to(_world_pos(sim.fighter(1))) > 0.05:
				_snap_fighters()
				_snap_camera()
			_message("ROUND %d  -  FIGHT!" % int(e["round"]), Color(1, 0.85, 0.3))
		"tko":
			_message("TKO!", Color(1, 0.2, 0.2))
			# The third knockdown ends it: make sure he falls even if that one was a flash
			# knockdown (a knee), which doesn't start the ragdoll on its own.
			if not _rigs[int(e["fighter"])].is_ragdolled():
				_kick_camera(int(e["fighter"]), 2.2)
				_drop(int(e["fighter"]))
		"round_scored":
			if sim.state.winner == -1:
				var parts: Array[String] = []
				for sc: Array in e["scores"]:
					parts.append("%d-%d" % [int(sc[0]), int(sc[1])])
				_message("END OF ROUND %d\nJudges: %s" % [int(e["round"]), "   ".join(parts)],
					Color.WHITE, Cfg.ROUND_BREAK_FRAMES)
		"fight_end":
			_message("", Color.WHITE, 1)
			if not menu_open: # the menu's demo fight just starts again (_step_demo)
				_show_summary()


# --------------------------------------------------------------------------- scene building

func _build_environment() -> void:
	if USE_GYM:
		_arena = GymArena.new()
		_arena.name = "GymArena"
		add_child(_arena)
	else:
		_build_dark_arena()
	_build_cage_floor()


func _build_dark_arena() -> void:
	var env: Environment = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.04, 0.05, 0.09)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.5, 0.52, 0.6)
	env.ambient_light_energy = 0.6
	var we: WorldEnvironment = WorldEnvironment.new()
	we.environment = env
	add_child(we)

	var key: DirectionalLight3D = DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-60, 30, 0)
	key.light_energy = 1.2
	key.shadow_enabled = true
	add_child(key)

	# Arena floor beyond the apron (seen when the camera is outside the cage).
	var outside: MeshInstance3D = MeshInstance3D.new()
	var ocyl: CylinderMesh = CylinderMesh.new()
	ocyl.top_radius = 16.0
	ocyl.bottom_radius = 16.0
	ocyl.height = 0.05
	outside.mesh = ocyl
	outside.position.y = -0.12
	outside.material_override = _mat(Color(0.06, 0.06, 0.09))
	add_child(outside)


## The cage: octagon canvas, apron and fence, sized from the sim's fight area.
func _build_cage_floor() -> void:
	var ring_r: float = Cfg.RING_RADIUS_MM * MM_TO_M
	var canvas: MeshInstance3D = MeshInstance3D.new()
	var cyl: CylinderMesh = CylinderMesh.new()
	cyl.top_radius = ring_r
	cyl.bottom_radius = ring_r
	cyl.height = 0.1
	cyl.radial_segments = 8 # octagon
	canvas.mesh = cyl
	canvas.position.y = -0.05
	canvas.material_override = _mat(Color(0.55, 0.56, 0.6))
	add_child(canvas)

	var apron: MeshInstance3D = MeshInstance3D.new()
	var acyl: CylinderMesh = CylinderMesh.new()
	acyl.top_radius = ring_r + 0.6
	acyl.bottom_radius = ring_r + 0.6
	acyl.height = 0.08
	acyl.radial_segments = 8
	apron.mesh = acyl
	apron.position.y = -0.07
	apron.material_override = _mat(Color(0.12, 0.12, 0.16))
	add_child(apron)

	_build_cage(ring_r)


## Chain-link octagon: fence panels, padded posts, top and bottom rails. Everything uses
## CageFence.gdshader, which clears the fence near the camera and in front of the fighters.
func _build_cage(ring_r: float) -> void:
	var shader: Shader = load("res://world/CageFence.gdshader")
	_fence_mat = ShaderMaterial.new()
	_fence_mat.shader = shader
	_frame_mat = ShaderMaterial.new()
	_frame_mat.shader = shader
	_frame_mat.set_shader_parameter("chain_link", false)
	_frame_mat.set_shader_parameter("color", Color(0.05, 0.05, 0.06, 1.0))
	_frame_mat.set_shader_parameter("max_alpha", 1.0)

	var corner_r: float = ring_r + 0.05
	var bottom: float = 0.12
	var top: float = 1.82
	var corners: Array[Vector3] = []
	for k: int in 8:
		var ang: float = TAU * float(k) / 8.0 # matches the canvas octagon's corners
		corners.append(Vector3(sin(ang), 0, cos(ang)) * corner_r)
	var edge_len: float = corners[0].distance_to(corners[1])
	_fence_mat.set_shader_parameter("panel_size", Vector2(edge_len, top - bottom))

	for k: int in 8:
		var a: Vector3 = corners[k]
		var b: Vector3 = corners[(k + 1) % 8]
		var along: Vector3 = (b - a).normalized()
		var normal: Vector3 = along.cross(Vector3.UP).normalized()
		var mid: Vector3 = (a + b) * 0.5

		var panel: MeshInstance3D = MeshInstance3D.new()
		var quad: QuadMesh = QuadMesh.new()
		quad.size = Vector2(edge_len, top - bottom)
		panel.mesh = quad
		panel.material_override = _fence_mat
		panel.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		panel.transform = Transform3D(Basis(along, Vector3.UP, normal), mid + Vector3.UP * (bottom + top) * 0.5)
		add_child(panel)

		for rail_y: float in [bottom, top]:
			var rail: MeshInstance3D = MeshInstance3D.new()
			var rm: CylinderMesh = CylinderMesh.new()
			var r: float = 0.075 if rail_y == top else 0.04 # padded top rail
			rm.top_radius = r
			rm.bottom_radius = r
			rm.height = edge_len
			rail.mesh = rm
			rail.material_override = _frame_mat
			rail.basis = Basis(Quaternion(Vector3.UP, along)) # cylinder axis along the edge
			rail.position = mid + Vector3.UP * rail_y
			add_child(rail)

		var post: MeshInstance3D = MeshInstance3D.new()
		var pm: CylinderMesh = CylinderMesh.new()
		pm.top_radius = 0.085
		pm.bottom_radius = 0.085
		pm.height = top + 0.12
		post.mesh = pm
		post.material_override = _frame_mat
		post.position = a + Vector3.UP * pm.height * 0.5
		add_child(post)


## Knockdown or KO: the fighter goes limp and falls as a physics ragdoll.
func _drop(d: int) -> void:
	var hit: Dictionary = _last_hit[d]
	var attacker: Vector3 = _render_pos[1 - d]
	var zone: int = int(hit.get("zone", MoveDB.ZONE_HEAD))
	_rigs[d].start_ragdoll(attacker, zone, int(hit.get("damage", 80)), bool(hit.get("counter", false)),
		int(hit.get("move", -1)))


## Tell the fence shader where the fighters are, so it stays clear between them and the camera.
func _update_fence_focus() -> void:
	var pts: Array[Vector3] = []
	for i: int in 2:
		if _rigs[i].is_ragdolled():
			pts.append(_rigs[i].ragdoll_focus())
		else:
			pts.append(_render_pos[i] + Vector3.UP * 1.25)
	for m: ShaderMaterial in [_fence_mat, _frame_mat]:
		if m == null:
			continue
		m.set_shader_parameter("focus_a", pts[0])
		m.set_shader_parameter("focus_b", pts[1])


func _world_pos(f: FighterState) -> Vector3:
	return Vector3(float(f.pos_x) * MM_TO_M, 0.0, float(f.pos_y) * MM_TO_M)


## Side camera framing (UFC-style broadcast angle).
const SIDE_FOV: float = 34.0     # long lens from further back, like TV: little perspective warp
const SIDE_MAX_FOV: float = 70.0   # widest it opens up when a wall pulls it in (wider looks warped)
const SIDE_MIN_DIST: float = 4.6   # closest it sits to the fighters' midpoint (m)
const SIDE_MAX_DIST: float = 7.5
const SIDE_EDGE_M: float = 0.95    # room left beside each fighter for kicks and lean
const SIDE_HEIGHT: float = 2.0     # lens height; looks down at the fighters so footwork and depth read
const SIDE_LOOK_Y: float = 1.0
const SIDE_DEPTH_DEG: float = 4.0  # turned slightly off square, toward the left fighter's back
const SIDE_TURN_TIME: float = 0.2  # how quickly it swings to stay side-on (s, critically damped)
const SIDE_SLIDE_DEG: float = 20.0 # how far round it may slide along a wall to keep its distance
const SIDE_MAX_TURN: float = 1.4  # fastest swing (rad/s, ~80 deg/s): close fighters pivoting can't whip it
const BEHIND_FOV: float = 55.0
const CAMERA_STOP_SLACK: float = 0.25 # see the last-resort stop in _update_camera
const CAMERA_FOLLOW_TIME: float = 0.3 # how quickly the camera catches up with where it wants to be (s)


func set_camera_mode(mode: int) -> void:
	if mode == cam_mode:
		return
	# A stick already held keeps moving the way it was going until it is let go.
	_latched_cam = _view_xf
	_latched_view = _camera.global_transform
	_latched_fov = _view_fov
	_move_latch = [true, true]
	_head_latch = [true, true]
	cam_mode = mode
	_message(CAM_NAMES[cam_mode], Color.WHITE, 60)
	_snap_camera()


## Where the camera wants to be: [position, look-at point, fov]. `delta` < 0 snaps the side
## camera's direction straight to its target (fight start, new round, camera switch).
func _camera_goal(p1: Vector3, p2: Vector3, delta: float) -> Array:
	var mid: Vector3 = (p1 + p2) * 0.5
	var fwd: Vector3 = p2 - p1
	fwd.y = 0
	if fwd.length() < 0.01:
		fwd = Vector3(0, 0, -1)
	fwd = fwd.normalized()
	var right: Vector3 = fwd.cross(Vector3.UP)
	var gap: float = Vector2(p2.x - p1.x, p2.z - p1.z).length()
	var desired: Vector3
	var look: Vector3
	var fov: float = BEHIND_FOV
	if cam_mode == CAM_SIDE:
		# Square to the line between the fighters, on whichever side the camera already is, so it
		# never whips around; when they trade places it lets them swap sides on screen. At the
		# start of a fight / round P1 is on the left (camera on P1's right-hand side).
		var perp: Vector3 = right
		if delta >= 0.0 and perp.dot(_side_dir) < 0.0:
			perp = -perp
		var screen_right: Vector3 = (-perp).cross(Vector3.UP)
		var goal: Vector3 = (perp - screen_right * tan(deg_to_rad(SIDE_DEPTH_DEG))).normalized()
		look = mid + Vector3.UP * SIDE_LOOK_Y
		var lens: Vector3 = Vector3(look.x, SIDE_HEIGHT, look.z)
		# Back off just enough to fit both fighters across the screen.
		var vp: Vector2 = get_viewport().get_visible_rect().size if is_inside_tree() else Vector2(16, 9)
		var aspect: float = vp.x / maxf(vp.y, 1.0)
		var tan_h: float = tan(deg_to_rad(SIDE_FOV) * 0.5) * aspect
		var dist: float = clampf((gap * 0.5 + SIDE_EDGE_M) / tan_h, SIDE_MIN_DIST, SIDE_MAX_DIST)
		# Walls and heavy bags: if the square-on spot is blocked, slide around along the wall to the
		# nearest angle (up to SIDE_SLIDE_DEG either way) that has the room, like a camera operator
		# stepping along the barrier. Only if none has, it pulls in and widens the lens (below).
		if _arena != null and GymArena.camera_room(lens, goal) < dist:
			var best_dir: Vector3 = goal
			var best_room: float = GymArena.camera_room(lens, goal)
			for step: int in range(1, int(SIDE_SLIDE_DEG / 5.0) + 1):
				var found: bool = false
				for sgn: float in [1.0, -1.0]:
					var d: Vector3 = goal.rotated(Vector3.UP, deg_to_rad(5.0 * step) * sgn)
					var rm: float = GymArena.camera_room(lens, d)
					if rm > best_room + 0.05:
						best_room = rm
						best_dir = d
					if rm >= dist:
						found = true
				if found:
					break
			goal = best_dir
		if delta < 0.0:
			_side_dir = goal
			_side_turn_v = 0.0
		elif delta > 0.0:
			# Critically damped turn (eases in and out, so neither a new goal nor the wall slide's
			# steps ever kick it), slower when they stand nearly on one spot (the line between them
			# is noisy there), and never faster than SIDE_MAX_TURN.
			var t: float = SIDE_TURN_TIME / maxf(clampf((gap - 0.3) / 0.6, 0.0, 1.0), 0.15)
			var a: float = atan2(_side_dir.x, _side_dir.z)
			var change: float = -wrapf(atan2(goal.x, goal.z) - a, -PI, PI)
			var omega: float = 2.0 / t
			var x: float = omega * delta
			var ex: float = 1.0 / (1.0 + x + 0.48 * x * x + 0.235 * x * x * x)
			var temp: float = (_side_turn_v + omega * change) * delta
			_side_turn_v = clampf((_side_turn_v - omega * temp) * ex, -SIDE_MAX_TURN, SIDE_MAX_TURN)
			# goal + (change + temp) * ex, written relative to a so the angle wrap can't bite.
			var na: float = a - change + (change + temp) * ex
			if absf(na - a) > SIDE_MAX_TURN * delta:
				na = a + signf(na - a) * SIDE_MAX_TURN * delta
			_side_dir = Vector3(sin(na), 0.0, cos(na))
		var room: float = GymArena.camera_room(lens, _side_dir) if _arena != null else 99.0
		desired = lens + _side_dir * clampf(room, 1.4, dist)
		# The lens is set from where the camera really ends up (_update_camera), so a camera
		# pulled in by a wall widens just enough to keep the same framing.
		fov = SIDE_FOV
		_side_need = dist
	else: # over P1's right shoulder, Fight Night style
		desired = p1 - fwd * (2.4 + gap * 0.3) + right * 1.05 + Vector3.UP * 2.1
		look = p1.lerp(p2, 0.62) + Vector3.UP * 1.1
	# The camera may go outside the cage; the fence shader clears the view.
	# Aim a little left of the action so the fighters sit right of the controls panel.
	if _controls_panel != null and _controls_open:
		var sr: Vector3 = (look - desired).cross(Vector3.UP).normalized()
		look -= sr * 0.55
	if _arena != null:
		desired = GymArena.clamp_camera(desired) # stay inside the gym's walls
	# The view the camera is settling into (no hit shake). Movement is read through this, not the
	# camera's eased in-between position: while a fighter circles the camera trails him a little,
	# and reading the stick through that lag would bend "down" into "back" and spiral him outward.
	if desired.distance_to(look) > 0.01:
		_view_xf = Transform3D(Basis(), desired).looking_at(look, Vector3.UP)
		_view_fov = fov
		if cam_mode == CAM_SIDE:
			_view_fov = _side_fov(Vector2(desired.x - mid.x, desired.z - mid.z).length())
	return [desired, look, fov]


func _update_camera(delta: float) -> void:
	if menu_open and _show_root != null and _show_root.visible:
		_showcase_camera()
		return
	var goal: Array = _camera_goal(_render_pos[0], _render_pos[1], delta)
	var desired: Vector3 = goal[0]
	var look: Vector3 = goal[1]
	var k: float = 1.0 - exp(-6.0 * delta)
	# Critically damped follow (eases in and out), so a bend in the goal's path, such as a wall
	# starting to pull it in, never jolts the picture.
	if delta > 0.0:
		var omega: float = 2.0 / CAMERA_FOLLOW_TIME
		var x: float = omega * delta
		var ex: float = 1.0 / (1.0 + x + 0.48 * x * x + 0.235 * x * x * x)
		var change: Vector3 = _camera.position - desired
		var temp: Vector3 = (_cam_vel + change * omega) * delta
		_cam_vel = (_cam_vel - temp * omega) * ex
		_camera.position = desired + (change + temp) * ex
	# Camera kick spring (natural frequency 18 rad/s, damping ratio 0.5), substepped for stability.
	var steps: int = clampi(int(ceil(delta * 240.0)), 1, 8)
	var h: float = delta / float(steps)
	for _i: int in steps:
		_cam_kick_v += (-18.0 * 18.0 * _cam_kick - 2.0 * 0.5 * 18.0 * _cam_kick_v) * h
		_cam_kick += _cam_kick_v * h
	_camera.look_at(look + _cam_kick * 0.6, Vector3.UP)
	_camera.position += _cam_kick * 0.4
	if _arena != null:
		_camera.position = GymArena.clamp_camera(_camera.position, CAMERA_STOP_SLACK) # a hit kick can't push it into a wall
		# Last-resort stop on where the camera really is (not just where it is heading): while it eases
		# toward its goal it could otherwise trail through a wall or a heavy bag. It allows a little
		# (CAMERA_STOP_SLACK) into the margins its goal keeps, so it rarely has to shove the camera.
		var anchor: Vector3 = (_render_pos[0] + _render_pos[1]) * 0.5
		anchor.y = _camera.position.y
		var v: Vector3 = _camera.position - anchor
		var reach: float = v.length()
		if reach > 0.01:
			var allowed: float = GymArena.camera_room(anchor, v / reach, CAMERA_STOP_SLACK)
			if reach > allowed:
				_camera.position = anchor + v / reach * allowed
	# Lens: the side camera widens only as far as a wall has pulled it in, so the fighters keep the
	# same size on screen (it follows the camera's own smooth movement, so no extra easing).
	var base_fov: float = lerpf(_camera.fov + _fov_kick_prev, float(goal[2]), k)
	if cam_mode == CAM_SIDE:
		var mid: Vector3 = (_render_pos[0] + _render_pos[1]) * 0.5
		var actual: float = Vector2(_camera.position.x - mid.x, _camera.position.z - mid.z).length()
		base_fov = _side_fov(actual)
	# Camera punch: a quick zoom-in on power shots, gone in ~0.2 s.
	_fov_kick *= exp(-delta * 11.0)
	_camera.fov = base_fov - _fov_kick
	_fov_kick_prev = _fov_kick


## Side camera lens for a camera `dist` metres from the fighters' midpoint: the normal long lens,
## opened up (to SIDE_MAX_FOV at most) when a wall holds it closer than it wants to be.
func _side_fov(dist: float) -> float:
	if dist >= _side_need or dist < 0.1:
		return SIDE_FOV
	return minf(rad_to_deg(2.0 * atan(tan(deg_to_rad(SIDE_FOV) * 0.5) * _side_need / dist)), SIDE_MAX_FOV)


## Knock the camera along the hit direction (attacker -> defender), sized by the hit.
func _kick_camera(defender: int, power: float) -> void:
	var dir: Vector3 = _render_pos[defender] - _render_pos[1 - defender]
	dir.y = 0
	dir = dir.normalized() if dir.length() > 0.01 else Vector3.FORWARD
	var k: float = 0.35 * power * (0.3 if reduced_motion else 1.0)
	_cam_kick_v += dir * k * 2.2 + Vector3.DOWN * k * 0.9


func _snap_camera() -> void:
	var goal: Array = _camera_goal(_world_pos(sim.fighter(0)), _world_pos(sim.fighter(1)), -1.0)
	_camera.position = goal[0]
	_camera.look_at(goal[1], Vector3.UP)
	_camera.fov = goal[2]
	_fov_kick = 0.0
	_fov_kick_prev = 0.0
	_cam_kick = Vector3.ZERO
	_cam_kick_v = Vector3.ZERO
	_cam_vel = Vector3.ZERO


# --------------------------------------------------------------------------- physics world (ragdolls only)

func _build_physics_world() -> void:
	var floor_body: StaticBody3D = StaticBody3D.new()
	floor_body.collision_layer = FighterRig.LAYER_WORLD
	var fs: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = Vector3(16, 1, 16)
	fs.shape = box
	fs.position = Vector3(0, -0.5, 0)
	floor_body.add_child(fs)
	var pm: PhysicsMaterial = PhysicsMaterial.new()
	pm.friction = 1.0
	floor_body.physics_material_override = pm
	add_child(floor_body)
	# Fence: eight walls on the octagon edges keep ragdolls in the ring.
	var ring_r: float = Cfg.RING_RADIUS_MM * MM_TO_M
	var thick: float = 1.0 # deep behind the mesh: a hard fall can't get through, and is pushed back inside
	var apothem: float = ring_r * cos(PI / 8.0) + thick * 0.5
	# Chain link gives and he slides down it: with canvas-like grip a fighter dropped at the fence hung on it.
	var mesh_pm: PhysicsMaterial = PhysicsMaterial.new()
	mesh_pm.friction = 0.25
	var side_len: float = 2.0 * ring_r * sin(PI / 8.0) + 0.3
	for k: int in 8:
		var wall: StaticBody3D = StaticBody3D.new()
		wall.collision_layer = FighterRig.LAYER_WORLD
		wall.physics_material_override = mesh_pm
		var ws: CollisionShape3D = CollisionShape3D.new()
		var wb: BoxShape3D = BoxShape3D.new()
		wb.size = Vector3(side_len + thick, 3.0, thick)
		ws.shape = wb
		wall.add_child(ws)
		var ang: float = TAU * (float(k) + 0.5) / 8.0 # octagon edge midpoints (mesh corners at k*45 deg)
		wall.position = Vector3(sin(ang) * apothem, 1.0, cos(ang) * apothem)
		wall.rotation.y = ang
		add_child(wall)


# --------------------------------------------------------------------------- HUD

func _build_hud() -> void:
	var layer: CanvasLayer = CanvasLayer.new()
	add_child(layer)
	_hud_layer = layer
	for i: int in 2:
		var box: VBoxContainer = VBoxContainer.new()
		box.custom_minimum_size = Vector2(300, 0)
		box.position = Vector2(16, 12) if i == 0 else Vector2(0, 12)
		if i == 1:
			box.anchor_left = 1.0
			box.anchor_right = 1.0
			box.offset_left = -316
		layer.add_child(box)
		var title: Label = _label("P%d" % (i + 1), 18, P_COLORS[i].lightened(0.3))
		box.add_child(title)
		var bars: Dictionary = {}
		var bar_colors: Dictionary = {"Head": Color(0.9, 0.2, 0.2), "Body": Color(0.95, 0.55, 0.15),
			"Legs": Color(0.95, 0.85, 0.2), "Stamina": Color(0.3, 0.85, 0.4),
			"Guard": Color(0.35, 0.6, 1.0)}
		for key: String in ["Head", "Body", "Legs", "Stamina", "Guard"]:
			var row: HBoxContainer = HBoxContainer.new()
			var lab: Label = _label(key, 14, Color(0.9, 0.9, 0.9))
			lab.custom_minimum_size = Vector2(70, 0)
			row.add_child(lab)
			# Health bars sit on top of a dim "recoverable" bar: the dim part heals back.
			var holder: Control = Control.new()
			holder.custom_minimum_size = Vector2(220, 14)
			row.add_child(holder)
			if key in ["Head", "Body", "Legs", "Stamina"]:
				var cap: ProgressBar = _make_bar((bar_colors[key] as Color).darkened(0.55),
					Color(0.1, 0.1, 0.14, 0.85))
				holder.add_child(cap)
				bars[key + "Cap"] = cap
			var bar: ProgressBar = _make_bar(bar_colors[key],
				Color(0, 0, 0, 0) if key in ["Head", "Body", "Legs", "Stamina"] else Color(0.1, 0.1, 0.14, 0.85))
			holder.add_child(bar)
			box.add_child(row)
			bars[key] = bar
		var cut_map: CutMap = CutMap.new()
		cut_map.make_prompt = _prompt
		box.add_child(cut_map)
		bars["cuts"] = cut_map
		var status: Label = _label("", 14, Color(0.8, 0.8, 0.85))
		status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		status.custom_minimum_size = Vector2(300, 0)
		box.add_child(status)
		box.add_child(_build_weight_picker(i))
		if i == 0:
			_cpu_btn = _toggle_button("CPU vs CPU (V)", null, 3)
			_cpu_btn.tooltip_text = "P1 is played by the CPU too (V / D-pad right)"
			_cpu_btn.button_pressed = p1_cpu
			_cpu_btn.pressed.connect(func() -> void: set_cpu_vs_cpu(_cpu_btn.button_pressed))
			box.add_child(_cpu_btn)
			box.add_child(_build_controls_panel())
		else:
			box.add_child(_build_level_picker())
		_bars.append(bars)
		_hud_labels.append(status)

	_clock_label = _label("3:00", 28, Color.WHITE)
	_clock_label.anchor_left = 0.5
	_clock_label.anchor_right = 0.5
	_clock_label.offset_left = -60
	_clock_label.offset_right = 60
	_clock_label.offset_top = 10
	_clock_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	layer.add_child(_clock_label)

	# Callouts (COUNTER, SLIPPED, KNOCKDOWN...) sit under the round clock, out of the action.
	_message_label = _label("", 30, Color.WHITE)
	_message_label.anchor_left = 0.5
	_message_label.anchor_right = 0.5
	_message_label.offset_left = -300
	_message_label.offset_right = 300
	_message_label.offset_top = 52
	_message_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_message_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_message_label.add_theme_constant_override("outline_size", 8)
	layer.add_child(_message_label)

	var ver: Label = _label("Terrible Fighter " + GAME_VERSION, 13, Color(0.75, 0.77, 0.85, 0.8))
	ver.anchor_left = 1.0
	ver.anchor_right = 1.0
	ver.anchor_top = 1.0
	ver.anchor_bottom = 1.0
	ver.offset_left = -220
	ver.offset_right = -10
	ver.offset_top = -26
	ver.offset_bottom = -6
	ver.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	ver.add_theme_color_override("font_color", Color.WHITE)
	ver.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	ver.add_theme_constant_override("outline_size", 5)
	layer.add_child(ver)

	# Frames per second, on the same line as the version.
	_fps_label = _label("", 13, Color.WHITE)
	_fps_label.anchor_left = 1.0
	_fps_label.anchor_right = 1.0
	_fps_label.anchor_top = 1.0
	_fps_label.anchor_bottom = 1.0
	_fps_label.offset_left = -310
	_fps_label.offset_right = -222
	_fps_label.offset_top = -26
	_fps_label.offset_bottom = -6
	_fps_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_fps_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	_fps_label.add_theme_constant_override("outline_size", 5)
	_fps_label.visible = show_fps
	layer.add_child(_fps_label)

	_update_label = _label("", 14, Color(0.6, 0.95, 0.6))
	_update_label.anchor_left = 1.0
	_update_label.anchor_right = 1.0
	_update_label.anchor_top = 1.0
	_update_label.anchor_bottom = 1.0
	_update_label.offset_left = -620
	_update_label.offset_right = -10
	_update_label.offset_top = -48
	_update_label.offset_bottom = -28
	_update_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_update_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	_update_label.add_theme_constant_override("outline_size", 5)
	layer.add_child(_update_label)


## The frame counter: the engine's own count (frames drawn in the last second), written out four times a second
## and only when it has changed. Nothing in the fight reads it.
func _update_fps(delta: float) -> void:
	if _fps_label == null or not _fps_label.visible:
		return
	_fps_wait -= delta
	if _fps_wait > 0.0:
		return
	_fps_wait = 0.25
	var fps: int = roundi(Engine.get_frames_per_second())
	if fps != _fps_shown:
		_fps_shown = fps
		_fps_label.text = "%d FPS" % fps


func set_fps_shown(on: bool) -> void:
	show_fps = on
	if _fps_label != null:
		_fps_label.visible = on and not ui_hidden
		_fps_wait = 0.0


func _on_update_status(text: String) -> void:
	if _update_label == null:
		return
	if updater.state == "available":
		text += "  -  pause, then %s to download" % ("F" if _scheme == SCHEME_KEYS else "Y")
	elif updater.state == "checking":
		text = "Checking for updates..."
	elif updater.state == "none":
		text = "No update: " + updater.last_error
	_update_label.text = text
	_update_label.modulate = Color(1, 0.6, 0.5) if updater.state == "failed" else (
		Color(0.75, 0.75, 0.8) if updater.state in ["none", "checking"] else Color.WHITE)
	if updater.state == "none":
		# Just so you know it looked; gone after a few seconds.
		get_tree().create_timer(8.0).timeout.connect(func() -> void:
			if updater.state == "none":
				_update_label.text = "")


# --------------------------------------------------------------------------- controls panel

const SCHEME_PAD: int = 0   # Xbox names
const SCHEME_KEYS: int = 1
const SCHEME_PS: int = 2    # PlayStation names (same physical buttons)
const SCHEME_ORDER: Array[int] = [SCHEME_PAD, SCHEME_PS, SCHEME_KEYS]
const SCHEME_NAMES: Array[String] = ["Xbox", "PlayStation", "Keyboard"]
const PS_NAMES: Dictionary = {"A": "Cross", "B": "Circle", "X": "Square", "Y": "Triangle",
	"LB": "L1", "RB": "R1", "LT": "L2", "RT": "R2", "Start": "Options", "Back": "Share"}
const KEY_COLOR: Color = Color(1.0, 0.82, 0.35)
const SECTION_COLOR: Color = Color(0.55, 0.75, 1.0)

# [section, [[pad input, keyboard input, action], ...]]
const CONTROLS: Array = [
	["MOVEMENT", [
		["Left stick", "W A S D", "Move the way you push on screen"],
	]],
	["DEFENSE", [
		["RT (hold)", "Space (hold)", "High guard (head)"],
		["RT + LT", "Space + E", "Low guard (body, legs)"],
		["RT + LT (tap)", "Space + E (tap)", "Check a leg kick (tap as it lands)"],
		["Guard as it lands", "Guard as it lands", "Catch a body kick / teep, then punch"],
		["A / B with it caught", "K / L with it caught", "Sweep him (let go of the guard)"],
		["RT mid-combo", "Space mid-combo", "Cancel the queued strikes"],
		["RT early in a strike", "Space early in a strike", "Feint (pull it back)"],
	]],
	["HEAD MOVEMENT  (the way you push on screen)", [
		["Right stick", "Hold the arrows", "Head goes that way on screen"],
		["RS flick at him", "Tap toward him", "Quick dip, forward and under"],
		["RS flick away", "Tap away from him", "Quick lean back"],
		["RS flick across", "Tap across", "Quick slip to that side"],
		["Punch while slipped", "Punch while slipped", "Counter from there"],
		["Flick as it lands", "Tap as it lands", "Timed: faster counter"],
		["Same way again", "Same way again", "You get read and caught"],
	]],
	["HANDS", [
		["X", "J", "Jab"],
		["Y", "I", "Cross"],
		["LB + X / Y", "Q + J / I", "Left / right hook"],
		["RB + X / Y", "Shift + J / I", "Left / right uppercut"],
		["LT + X / Y", "E + J / I", "Body jab / body cross"],
		["LS click", "F", "Push-off (both hands, close)"],
	]],
	["LEGS", [
		["A", "K", "Lead leg kick"],
		["LT + A", "E + K", "Lead body kick"],
		["LB + A", "Q + K", "Lead head kick"],
		["B", "L", "Rear leg kick"],
		["LT + B", "E + L", "Rear body kick"],
		["LB + B", "Q + L", "Rear head kick"],
		["RT (hold) + A", "Space (hold) + K", "Left knee"],
		["RT (hold) + B", "Space (hold) + L", "Right knee"],
		["RB + A / B", "Shift + K / L", "Left / right high teep (face)"],
		["LT + RB + A", "E + Shift + K", "Left body teep (push kick)"],
		["LT + RB + B", "E + Shift + L", "Right body teep (harder push)"],
		["Teep walking in", "Teep walking in", "Momentum teep: big shove"],
	]],
	["COUNTERS", [
		["They slip left", "They slip left", "Left hook (x2+)"],
		["They slip right", "They slip right", "Right hook (x2+)"],
		["They dip", "They dip", "Uppercut, or a knee to the face"],
		["They lean back", "They lean back", "Step in: cross (x1.6)"],
		["They stay slipped", "They stay slipped", "Straight punch (x1.4)"],
		["They hold your leg", "They hold your leg", "Guard: it is back after 0.3 s"],
		["They kick", "They kick", "Hit them on one leg (x1.6)"],
		["Head off the line", "Head off the line", "Body or leg shot (x1.5)"],
		["They walk in", "They walk in", "Teep stops them (x1.5)"],
	]],
	["COMBOS  (alternate sides = fastest)", [
		["X, Y, LB+X", "J, I, Q+J", "Jab-cross-hook: flows"],
		["LB+X, B", "Q+J, L", "Hook into leg kick: flows"],
		["Y, A", "I, K", "Cross into lead kick: flows"],
		["Kick first", "Kick first", "Slower: the leg must land"],
		["Y, Y", "I, I", "Same rear hand: slow"],
	]],
	["CORNER  (between rounds)", [
		["X / Y", "J / I", "Close the left / right eyebrow cut"],
		["A / B", "K / L", "Close the left / right cheek cut"],
	]],
	["SYSTEM", [
		["Start", "P", "Pause"],
		["Back", "R", "Restart"],
		["D-pad left", "Tab", "Dummy mode"],
		["D-pad right", "V", "CPU vs CPU on / off"],
		["D-pad up", "U", "Hide all on-screen text (again to show)"],
		["Start (2nd pad)", "-", "Player 2 joins (Back leaves)"],
		["RS click", "C", "Camera"],
		["-", "H", "Hide this panel"],
		["-", "O", "Debug overlay (states, sweeps, KO rolls)"],
		["-", "1 - 5", "AI level"],
		["-", "M", "Reduced motion"],
		["Settings", "F3", "FPS counter on / off"],
	]],
]

var _scheme: int = SCHEME_PAD
var _controls_panel: PanelContainer
var _controls_body: VBoxContainer
var _scheme_buttons: Array[Button] = []
var _controls_page: int = 0 # 0: hands and defence, 1: legs and counters, 2: combos and system
var _page_row: HBoxContainer
var _controls_open: bool = false
var _toggle_btn: Button
var _level_buttons: Array[Button] = []


func _build_controls_panel() -> Control:
	_scheme = _scheme_for(_input_dev.kind) if _input_dev != null else _detect_scheme()
	_controls_panel = PanelContainer.new()
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.06, 0.1, 0.62)
	sb.border_color = Color(0.3, 0.35, 0.5, 0.6)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(10)
	_controls_panel.add_theme_stylebox_override("panel", sb)
	var outer: VBoxContainer = VBoxContainer.new()
	outer.add_theme_constant_override("separation", 6)
	_controls_panel.add_child(outer)

	var header: HBoxContainer = HBoxContainer.new()
	header.add_child(_label("CONTROLS", 16, Color.WHITE))
	var spacer: Control = Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(spacer)
	var group: ButtonGroup = ButtonGroup.new()
	for k: int in SCHEME_ORDER.size():
		var btn: Button = _toggle_button(SCHEME_NAMES[k], group)
		btn.button_pressed = SCHEME_ORDER[k] == _scheme
		btn.pressed.connect(_set_scheme.bind(SCHEME_ORDER[k]))
		header.add_child(btn)
		_scheme_buttons.append(btn)
	_toggle_btn = Button.new()
	_toggle_btn.focus_mode = Control.FOCUS_NONE
	_toggle_btn.add_theme_font_size_override("font_size", 14)
	_toggle_btn.pressed.connect(func() -> void: _set_controls_open(not _controls_open))
	header.add_child(_toggle_btn)
	outer.add_child(header)

	# Three pages so the panel never runs off the bottom of the screen.
	_page_row = HBoxContainer.new()
	_page_row.add_theme_constant_override("separation", 4)
	var pgroup: ButtonGroup = ButtonGroup.new()
	for k: int in 3:
		var pb: Button = _toggle_button(["Hands & defense", "Legs & counters", "Combos & system"][k], pgroup, 4, 13)
		pb.button_pressed = k == _controls_page
		pb.pressed.connect(func() -> void:
			_controls_page = k
			_fill_controls())
		_page_row.add_child(pb)
	outer.add_child(_page_row)
	_controls_body = VBoxContainer.new()
	outer.add_child(_controls_body)
	_fill_controls()
	_set_controls_open(false) # starts collapsed: press H or Show to open
	return _controls_panel


func _set_controls_open(open: bool) -> void:
	_controls_open = open
	_controls_body.visible = open
	for b: Button in _scheme_buttons:
		b.visible = open
	if _page_row != null:
		_page_row.visible = open
	_toggle_btn.text = "Hide (H)" if open else "Show (H)"


## Gold-when-selected toggle button that never takes keyboard/pad focus
## (so Space or a pad button can't accidentally click it mid-fight).
func _toggle_button(text: String, group: ButtonGroup, margin: int = 5, font: int = 14) -> Button:
	var btn: Button = Button.new()
	btn.text = text
	btn.toggle_mode = true
	btn.button_group = group
	btn.focus_mode = Control.FOCUS_NONE
	btn.add_theme_font_size_override("font_size", font)
	var on: StyleBoxFlat = StyleBoxFlat.new()
	on.bg_color = Color(0.95, 0.75, 0.25)
	on.set_corner_radius_all(4)
	on.set_content_margin_all(margin)
	var off: StyleBoxFlat = StyleBoxFlat.new()
	off.bg_color = Color(0.2, 0.22, 0.3, 0.9)
	off.set_corner_radius_all(4)
	off.set_content_margin_all(margin)
	btn.add_theme_stylebox_override("pressed", on)
	btn.add_theme_stylebox_override("hover_pressed", on)
	btn.add_theme_stylebox_override("normal", off)
	btn.add_theme_stylebox_override("hover", off)
	btn.add_theme_color_override("font_pressed_color", Color(0.08, 0.08, 0.1))
	btn.add_theme_color_override("font_hover_pressed_color", Color(0.08, 0.08, 0.1))
	btn.add_theme_color_override("font_color", Color(0.85, 0.85, 0.9))
	return btn


## Weight class picker for each fighter (takes effect right away and at every restart).
func _build_weight_picker(i: int) -> Control:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 3)
	row.add_child(_label("Build", 14, Color(0.8, 0.8, 0.85)))
	var group: ButtonGroup = ButtonGroup.new()
	for k: int in Cfg.WEIGHT_NAMES.size():
		var btn: Button = _toggle_button(Cfg.WEIGHT_NAMES[k], group, 3)
		btn.button_pressed = k == weight_classes[i]
		btn.pressed.connect(_set_weight.bind(i, k))
		row.add_child(btn)
	return row


func _set_weight(i: int, k: int) -> void:
	weight_classes[i] = k
	if sim != null:
		sim.fighter(i).weight_class = k
	_rigs[i].set_weight_class(k)
	if i == 0 and _show_rig != null:
		_show_rig.set_weight_class(k)
	_message("P%d: %s" % [i + 1, Cfg.WEIGHT_NAMES[k]], Color.WHITE)


## AI difficulty picker under P2's bars.
func _build_level_picker() -> Control:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 2)
	var group: ButtonGroup = ButtonGroup.new()
	for k: int in DummyAI.LEVEL_NAMES.size():
		var btn: Button = _toggle_button(DummyAI.LEVEL_NAMES[k], group, 2, 12)
		btn.tooltip_text = "AI level (key %d)" % (k + 1)
		btn.button_pressed = k == ai_level
		btn.pressed.connect(_set_ai_level.bind(k))
		row.add_child(btn)
		_level_buttons.append(btn)
	return row


## CPU vs CPU on / off: P1 is handed to its own CPU (same level as P2's) or back to you.
func set_cpu_vs_cpu(on: bool) -> void:
	p1_cpu = on
	if on:
		ai_mode = DummyAI.MODE_SPAR # an idle / blocking P2 would just get beaten up
	if _cpu_btn != null:
		_cpu_btn.set_pressed_no_signal(on)
	_message("CPU vs CPU" if on else "P1: you", Color.WHITE)


func _set_ai_level(k: int) -> void:
	ai_level = k
	if _ai != null:
		_ai.level = k
	if _ai1 != null:
		_ai1.level = k
	for i: int in _level_buttons.size():
		_level_buttons[i].set_pressed_no_signal(i == k)
	_message("AI: " + DummyAI.LEVEL_NAMES[k], Color.WHITE)


## Keyboard with no pad; PlayStation names if a Sony pad is connected; otherwise Xbox names.
static func _detect_scheme() -> int:
	var pads: Array[int] = Input.get_connected_joypads()
	if pads.is_empty():
		return SCHEME_KEYS
	for d: int in pads:
		var n: String = Input.get_joy_name(d).to_lower()
		for tag: String in ["ps4", "ps5", "ps3", "playstation", "dualsense", "dualshock", "sony"]:
			if n.contains(tag):
				return SCHEME_PS
	return SCHEME_PAD


## "LB + X" -> "L1 + Square" (Godot reads both pads the same way; only the names differ).
static func _ps_label(text: String) -> String:
	var t: String = text.replace("RS click", "R3").replace("LS click", "L3")
	var re: RegEx = RegEx.create_from_string("[A-Za-z0-9]+")
	var out: String = ""
	var last: int = 0
	for m: RegExMatch in re.search_all(t):
		out += t.substr(last, m.get_start() - last)
		var w: String = m.get_string()
		out += String(PS_NAMES.get(w, w))
		last = m.get_end()
	return out + t.substr(last)


func _set_scheme(scheme: int) -> void:
	_scheme = scheme
	_fill_controls()


static func _scheme_for(device_kind: int) -> int:
	match device_kind:
		InputDevice.PLAYSTATION:
			return SCHEME_PS
		InputDevice.XBOX:
			return SCHEME_PAD
	return SCHEME_KEYS


## The player picked up another device: every prompt follows (the buttons in the panel header
## still let you look at another layout by hand until the next switch).
func _on_device_changed(device_kind: int) -> void:
	_scheme = _scheme_for(device_kind)
	for k: int in _scheme_buttons.size():
		_scheme_buttons[k].set_pressed_no_signal(SCHEME_ORDER[k] == _scheme)
	if _controls_body != null:
		_fill_controls()
	if _summary != null and _summary.has_method("set_hint"):
		_summary.call("set_hint", _prompt(_rematch_text()))


func _rematch_text() -> String:
	return "R" if _scheme == SCHEME_KEYS else "Back"


const PAD_BUTTON_WORDS: Array[String] = ["A", "B", "X", "Y", "LB", "RB", "LT", "RT", "Start",
	"Back", "RS", "LS"]
const KEY_WORDS: Array[String] = ["Space", "Shift", "Tab", "Enter", "Esc", "Left", "Right", "Down",
	"Up"]


## A row of button icons and text for one prompt, e.g. "LB + X / Y" or "Shift + J / I", drawn
## for the current device.
func _prompt(text: String, size_px: int = 13) -> Control:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 3)
	var pad: bool = _scheme != SCHEME_KEYS
	var t: String = text.replace(" click", "") if _scheme == SCHEME_PS else text # (R3 / L3 says it)
	var re: RegEx = RegEx.create_from_string("[A-Za-z0-9]+")
	var plain: String = ""
	var last: int = 0
	var flush: Callable = func(s: String) -> void:
		var st: String = s.strip_edges()
		if st != "":
			row.add_child(_label(st, size_px, KEY_COLOR))
	for m: RegExMatch in re.search_all(t):
		plain += t.substr(last, m.get_start() - last)
		last = m.get_end()
		var w: String = m.get_string()
		var glyph: Control = null
		if pad and PAD_BUTTON_WORDS.has(w):
			var face: bool = w.length() == 1
			var name: String = w
			if _scheme == SCHEME_PS:
				name = {"RS": "R3", "LS": "L3"}[w] if text.contains(w + " click") else String(PS_NAMES.get(w, w))
			if face:
				glyph = ButtonGlyph.make(name, ButtonGlyph.STYLE_PS_FACE if _scheme == SCHEME_PS \
					else ButtonGlyph.STYLE_XBOX_FACE, size_px)
			else:
				glyph = ButtonGlyph.make(name, ButtonGlyph.STYLE_PILL, size_px)
		elif not pad and (w.length() == 1 or KEY_WORDS.has(w)) and _is_key_token(t, m):
			glyph = ButtonGlyph.make(w, ButtonGlyph.STYLE_KEY, size_px)
		if glyph == null:
			plain += w
			continue
		flush.call(plain)
		plain = ""
		row.add_child(glyph)
	plain += t.substr(last)
	flush.call(plain)
	return row


## Single letters count as keys only when they stand alone ("Q + J"), not inside words.
static func _is_key_token(t: String, m: RegExMatch) -> bool:
	if m.get_string().length() > 1:
		return true
	var before: String = t.substr(m.get_start() - 1, 1) if m.get_start() > 0 else " "
	var after: String = t.substr(m.get_end(), 1) if m.get_end() < t.length() else " "
	return not before.is_valid_identifier() and not after.is_valid_identifier() \
		and before != "("


func _fill_controls() -> void:
	for c: Node in _controls_body.get_children():
		c.queue_free()
	# Sections laid out two per row so the panel stays short.
	var pairs: Array = [[[0, 1], [2, 3]], [[4, 5]], [[[6, 7], 8]]][_controls_page]
	for pair: Array in pairs:
		var row: HBoxContainer = HBoxContainer.new()
		row.add_theme_constant_override("separation", 18)
		for idx: Variant in pair:
			if idx is int:
				row.add_child(_section(CONTROLS[idx]))
				continue
			var stack: VBoxContainer = VBoxContainer.new() # two short sections on top of each other
			for sub: int in idx:
				stack.add_child(_section(CONTROLS[sub]))
			row.add_child(stack)
		_controls_body.add_child(row)


func _section(data: Array) -> Control:
	var col: VBoxContainer = VBoxContainer.new()
	col.custom_minimum_size = Vector2(205, 0)
	col.add_theme_constant_override("separation", 1)
	col.add_child(_label(String(data[0]), 14, SECTION_COLOR))
	var grid: GridContainer = GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 0)
	for entry: Array in data[1]:
		var txt: String = String(entry[0]) if _scheme != SCHEME_KEYS else String(entry[SCHEME_KEYS])
		var key: Control = _prompt(txt)
		key.custom_minimum_size = Vector2(96, 0)
		grid.add_child(key)
		grid.add_child(_label(String(entry[2]), 14, Color(0.88, 0.88, 0.92)))
	col.add_child(grid)
	return col


func _update_hud() -> void:
	if sim.state.break_walk > 0:
		_clock_label.text = "END OF ROUND %d" % sim.state.round
	elif sim.state.break_frames_left > 0:
		_clock_label.text = "ROUND %d IN %d" % [sim.state.round + 1,
			sim.state.break_frames_left / Cfg.TICK_RATE + 1]
	else:
		var secs: int = (sim.state.round_frames_left + Cfg.TICK_RATE - 1) / Cfg.TICK_RATE
		_clock_label.text = "R%d   %d:%02d%s" % [sim.state.round, secs / 60, secs % 60,
			"   CLOCK STOPPED" if sim.state.kd_reset > 0 and sim.state.winner == -1 else ""]
	for i: int in 2:
		var f: FighterState = sim.fighter(i)
		var bars: Dictionary = _bars[i]
		(bars["HeadCap"] as ProgressBar).value = f.cap_head
		(bars["BodyCap"] as ProgressBar).value = f.cap_body
		(bars["LegsCap"] as ProgressBar).value = f.cap_legs
		(bars["Head"] as ProgressBar).value = f.hp_head
		(bars["Body"] as ProgressBar).value = f.hp_body
		(bars["Legs"] as ProgressBar).value = f.hp_legs
		(bars["Stamina"] as ProgressBar).value = f.stamina * 1000 / Cfg.MAX_STAMINA
		# The dim part shows the tank you still have; the empty end is what's gone for good.
		(bars["StaminaCap"] as ProgressBar).value = f.max_stamina * 1000 / Cfg.MAX_STAMINA
		(bars["Guard"] as ProgressBar).value = f.guard
		var cut_map: CutMap = bars["cuts"]
		# In the corner: hands pick the eyebrows, kicks the cheeks (Cuts.focus_from).
		cut_map.prompts.assign(["K", "J", "L", "I"] if _scheme == SCHEME_KEYS else ["A", "X", "B", "Y"])
		cut_map.update(f, sim.state.break_frames_left > 0, not p1_cpu if i == 0 else _p2_pad >= 0)
		var s: String = _state_text(f)
		s += "   max stamina %d%%   KDs %d/%d this round (%d total)" % [
			f.max_stamina * 100 / Cfg.MAX_STAMINA, f.round_knockdowns, Cfg.TKO_KNOCKDOWNS_PER_ROUND,
			f.knockdowns]
		if f.is_gassed():
			s += "   GASSED"
		# Injuries
		var inj: Array[String] = []
		var limp: int = 1000 - CombatMath.limp_factor(f.hp_legs)
		if limp >= 50:
			inj.append("LEGS: %d%% slower" % (limp / 10))
		var arms: int = 1000 - CombatMath.arm_fatigue_factor(f.guard)
		if arms >= 30:
			inj.append("ARMS worn: -%d%% power" % (arms / 10))
		var body: int = 1000 - CombatMath.body_regen_factor(f.hp_body)
		if body >= 60:
			inj.append("BODY: stamina recovers %d%% slower" % (body / 10))
		if not inj.is_empty():
			s += "\n" + "   ".join(inj)
		if i == 0 and p1_cpu:
			s += "\nP1: CPU  " + DummyAI.LEVEL_NAMES[ai_level] + "   V = take over"
		if i == 1 and _p2_pad >= 0:
			s += "\nP2: PLAYER (controller)   Back on that pad = hand back to the AI"
		elif i == 1:
			s += "\nP2: AI  " + DummyAI.LEVEL_NAMES[ai_level] + " - " + DummyAI.MODE_NAMES[ai_mode]
			if ai_mode == DummyAI.MODE_SPAR:
				s += "\nAI read: " + _ai.read_text()
		_hud_labels[i].text = s


func _state_text(f: FighterState) -> String:
	if f.is_ko == 1:
		return "OUT"
	if f.kd_timer > 0:
		return "DOWN (%d)" % (f.kd_timer / Cfg.TICK_RATE + 1)
	if f.slip_timer > 0:
		return "SLIPPED"
	if f.hitstun > 0:
		return "HURT"
	if f.off_pm() >= 200:
		return "OFF BALANCE"
	if f.kd_protect > 0:
		return "REGAINING FOOTING"
	if f.guard_broken > 0:
		return "GUARD BROKEN"
	if f.move_id != MoveDB.NONE:
		return String(MoveDB.get_move(f.move_id)["name"]).to_upper()
	if f.hurt_pm() >= 350:
		return "ROCKED"
	if f.head_zone != 0:
		return ["", "SLIP L", "SLIP R", "DIP", "LEAN BACK"][f.head_zone]
	if f.blocking == 1:
		return "HIGH GUARD"
	if f.blocking == 2:
		return "LOW GUARD"
	if f.guard_broken > 0:
		return "GUARD BROKEN"
	if f.counter_window > 0:
		return "COUNTER WINDOW"
	return "READY"


## Post-fight screen with the result, stats and the judges' cards (shown a moment after the end
## so the finish itself can be seen).
const SUMMARY_AFTER_LAST: float = 1.5 # s it waits after the last punch he throws at a man who is already out
var _summary_in: Tween = null
var _summary_wait: float = 0.0
var _summary_delay: float = 0.0 # extra wait before the fight summary (a delayed KO still on his feet)


func _show_summary() -> void:
	if _summary != null:
		_summary.queue_free()
	var p: FightSummary = FightSummary.new()
	p.setup(sim.state)
	p.set_hint(_prompt(_rematch_text()))
	p.modulate.a = 0.0
	_hud_layer.add_child(p)
	_summary = p
	_summary_in = null
	_hold_summary(1.6 + _summary_delay)
	_summary_delay = 0.0


## The summary comes up `secs` from now, or when it was going to if that is later.
func _hold_summary(secs: float) -> void:
	if _summary == null:
		return
	if _summary_in != null:
		secs = maxf(secs, _summary_wait - _summary_in.get_total_elapsed_time())
		_summary_in.kill()
	_summary_wait = secs
	_summary_in = create_tween()
	_summary_in.tween_property(_summary, "modulate:a", 1.0, 0.4).set_delay(secs)


func _message(text: String, col: Color, frames: int = MESSAGE_FRAMES) -> void:
	_message_label.text = text
	_message_label.add_theme_color_override("font_color", col)
	_message_timer = frames


# --------------------------------------------------------------------------- helpers

func _make_bar(fill_col: Color, bg_col: Color) -> ProgressBar:
	var bar: ProgressBar = ProgressBar.new()
	bar.set_anchors_preset(Control.PRESET_FULL_RECT)
	bar.show_percentage = false
	bar.max_value = 1000
	var fill: StyleBoxFlat = StyleBoxFlat.new()
	fill.bg_color = fill_col
	var bg: StyleBoxFlat = StyleBoxFlat.new()
	bg.bg_color = bg_col
	bar.add_theme_stylebox_override("fill", fill)
	bar.add_theme_stylebox_override("background", bg)
	return bar


## Floating "-110 LEGS" number over the fighter who got hit.
## Hide all: every on-screen element (both HUD panels, clock, callouts, damage numbers, controls
## panel, version) - for a clean view or screenshots. The end-of-fight summary stays, since the
## rematch prompt is on it. Same button again brings everything back.
func set_ui_hidden(h: bool) -> void:
	ui_hidden = h
	if _hud_layer == null:
		return
	for c: Node in _hud_layer.get_children():
		if c is CanvasItem and c != _summary:
			(c as CanvasItem).visible = not h
	set_fps_shown(show_fps) # (stays off if it was off)
	for n: Node in get_children():
		if n is Label3D and n.has_meta("popup"):
			(n as Label3D).visible = not h


func _damage_popup(fighter_idx: int, amount: int, zone: int, blocked: bool, counter: bool,
		momentum: int = 0) -> void:
	if menu_open:
		return # no damage numbers over the menu's demo fight
	var f: FighterState = sim.fighter(fighter_idx)
	var heights: Array[float] = [1.9, 1.35, 0.6]
	var names: Array[String] = ["HEAD", "BODY", "LEGS"]
	var lab: Label3D = Label3D.new()
	lab.set_meta("popup", true)
	lab.visible = not ui_hidden
	lab.text = ("BLOCKED -%d" % amount) if blocked else ("-%d %s" % [amount, names[zone]])
	if not blocked and absi(momentum) >= 50:
		lab.text += "  %s%d%% momentum" % ["+" if momentum > 0 else "", momentum / 10]
	lab.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lab.no_depth_test = true
	lab.font_size = 48 if counter else 36
	lab.outline_size = 10
	lab.modulate = Color(0.7, 0.8, 1.0) if blocked else (Color(1, 0.8, 0.2) if counter else Color(1, 0.35, 0.3))
	lab.pixel_size = 0.004
	var jitter: float = sin(float(sim.state.frame) * 12.9898) * 0.15 # varies per hit, no randomness
	lab.position = _world_pos(f) + Vector3(jitter, heights[zone], 0)
	add_child(lab)
	var tw: Tween = create_tween()
	tw.set_parallel(true)
	tw.tween_property(lab, "position:y", lab.position.y + 0.5, 0.9)
	tw.tween_property(lab, "modulate:a", 0.0, 0.9).set_delay(0.3)
	tw.chain().tween_callback(lab.queue_free)


func _label(text: String, size: int, col: Color) -> Label:
	var l: Label = Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	return l


func _mat(col: Color) -> StandardMaterial3D:
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = 0.8
	return m
