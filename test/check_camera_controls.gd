## Camera rework + camera-relative controls (handoff 4, phase 6).
##   1. Screen directions: for both cameras, both fighters, 8 stick directions and placements all
##      over the cage (centre, swapped sides, along each side of the fence, a corner), the fighter
##      must move the way the stick points ON SCREEN (measured through the camera the player was
##      looking through when he pushed it). Blocked by the fence only when pushing into it.
##   2. Holding a direction: up on the side camera circles steadily (no flicker between sectors),
##      toward the opponent keeps walking in. Diagonals are no faster than straight lines.
##   3. Keyboard: WASD gives the same screen vectors as the stick.
##   4. Camera in the room: a CPU-vs-CPU fight plus fights pushed into every wall / corner. The side
##      camera stays inside the walls, clear of the heavy bags, keeps both fighters on screen, and
##      moves smoothly (no jumps outside round starts).
## Run: godot --headless --fixed-fps 60 --path . -s res://test/check_camera_controls.gd
extends SceneTree

const FI := preload("res://sim/FightInput.gd")
const Cfg := preload("res://sim/FightConfig.gd")
const DummyAI := preload("res://sim/DummyAI.gd")
const PadInput := preload("res://world/PadInput.gd")
const GymArena := preload("res://world/GymArena.gd")

var scene: Node
var fails: int = 0
var checks: int = 0


func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		fails += 1
		print("  FAIL  ", what)


func _place(a: Vector2i, b: Vector2i) -> void:
	scene._restart()
	scene.ai_mode = 0
	scene.stick_override = [null, null]
	scene.p1_override = 0
	scene.p2_override = 0
	for i: int in 2:
		var p: Vector2i = a if i == 0 else b
		scene.sim.fighter(i).pos_x = p.x
		scene.sim.fighter(i).pos_y = p.y
	scene._snap_fighters()
	scene._snap_camera()


## Moves fighter `who` with `stick` for `frames` and returns its on-screen movement as seen
## through the camera at the moment the stick was pushed (pixels, y down), plus world metres.
func _push(who: int, stick: Vector2, frames: int) -> Array:
	var cam: Camera3D = scene.get("_camera")
	var cam_xf: Transform3D = cam.global_transform
	var cam_fov: float = cam.fov
	var start: Vector3 = scene.get("_curr_pos")[who]
	if who == 0:
		scene.p1_override = -1
	else:
		scene.p2_override = -1
	var so: Array = [null, null]
	so[who] = stick
	scene.stick_override = so
	for k: int in frames:
		await physics_frame
	scene.stick_override = [null, null]
	scene.p1_override = 0
	scene.p2_override = 0
	var end: Vector3 = scene.get("_curr_pos")[who]
	var now_xf: Transform3D = cam.global_transform
	var now_fov: float = cam.fov
	cam.global_transform = cam_xf
	cam.fov = cam_fov
	var s0: Vector2 = cam.unproject_position(start) # the feet, on the floor
	var s1: Vector2 = cam.unproject_position(end)
	cam.global_transform = now_xf
	cam.fov = now_fov
	return [s1 - s0, end - start, start]


func _screen_directions() -> void:
	print("Screen directions (2 cameras x 2 fighters x 8 directions x 9 placements):")
	var R: int = Cfg.RING_RADIUS_MM
	var e: int = R - 1500 # near the fence, with room to move along it
	# [name, P1 mm, P2 mm]
	var places: Array = [
		["centre, P1 west", Vector2i(-900, 0), Vector2i(900, 0)],
		["centre, P1 east (swapped)", Vector2i(900, 0), Vector2i(-900, 0)],
		["centre, P1 north", Vector2i(0, -900), Vector2i(0, 900)],
		["diagonal", Vector2i(-650, -650), Vector2i(650, 650)],
		["along north fence", Vector2i(-900, -e), Vector2i(900, -e)],
		["along south fence", Vector2i(900, e), Vector2i(-900, e)],
		["P1 back to east fence", Vector2i(e, 0), Vector2i(e - 1800, 0)],
		["P2 back to west fence", Vector2i(-e + 1800, 300), Vector2i(-e, 300)],
		["corner", Vector2i(e * 7 / 10 - 1100, e * 7 / 10), Vector2i(e * 7 / 10, e * 7 / 10 - 1100)],
	]
	var dirs: Array = [["right", Vector2(1, 0)], ["up-right", Vector2(0.7, 0.7)], ["up", Vector2(0, 1)],
		["up-left", Vector2(-0.7, 0.7)], ["left", Vector2(-1, 0)], ["down-left", Vector2(-0.7, -0.7)],
		["down", Vector2(0, -1)], ["down-right", Vector2(0.7, -0.7)]]
	for cam: int in [scene.CAM_SIDE, scene.CAM_BEHIND]:
		scene.cam_mode = cam
		var worst: float = 0.0
		var blocked: int = 0
		for pl: Array in places:
			for who: int in 2:
				for d: Array in dirs:
					_place(pl[1], pl[2])
					for k: int in 3:
						await physics_frame
					var r: Array = await _push(who, d[1], 20)
					var scr: Vector2 = r[0]
					var world: Vector3 = r[1]
					var want: Vector2 = Vector2(d[1].x, -d[1].y).normalized() # screen y is down
					var tag: String = "%s, P%d, %s, %s" % [scene.CAM_NAMES[cam], who + 1, pl[0], d[0]]
					if Vector2(world.x, world.z).length() < 0.08:
						# Didn't move: only fine if the fence is in the way.
						blocked += 1
						var pos: Vector3 = r[2]
						_check(Vector2(pos.x, pos.z).length() > float(R) * 0.001 - 0.9, tag + ": did not move although not at the fence")
						continue
					var ang: float = rad_to_deg(absf(want.angle_to(scr)))
					worst = maxf(worst, ang)
					_check(ang < 50.0, tag + ": on-screen direction off by %.0f deg" % ang)
		print("  %s: worst on-screen direction error %.0f deg (8 sectors + perspective), %d blocked by the fence" % [scene.CAM_NAMES[cam], worst, blocked])
	scene.cam_mode = scene.CAM_SIDE


func _holding() -> void:
	print("Holding a direction (side camera):")
	scene.cam_mode = scene.CAM_SIDE
	for who: int in 2:
		for stick: Vector2 in [Vector2(0, 1), Vector2(0, -1)]:
			_place(Vector2i(-800, 0), Vector2i(800, 0))
			scene.p1_override = -1 if who == 0 else 0
			scene.p2_override = -1 if who == 1 else 0
			var so: Array = [null, null]
			so[who] = stick
			scene.stick_override = so
			var changes: int = 0
			var last: int = -2
			var circling: int = 0
			for k: int in 180:
				await physics_frame
				var s: int = scene.get("_move_sector")[who]
				if last != -2 and s != last:
					changes += 1
				last = s
				if s == 2 or s == 6:
					circling += 1
			var gap: float = scene.get("_curr_pos")[0].distance_to(scene.get("_curr_pos")[1])
			var tag: String = "P%d holding %s for 3 s" % [who + 1, "up" if stick.y > 0 else "down"]
			print("  %s: %d%% circling, %d direction changes, gap %.2f m (started 1.60)" % [tag, circling * 100 / 180, changes, gap])
			_check(changes <= 1 and circling >= 160, tag + ": circles steadily")
			_check(absf(gap - 1.6) < 0.25, tag + ": circling keeps the distance")
	# Toward the opponent: P1 on the left pushes right.
	_place(Vector2i(-1400, 0), Vector2i(1400, 0))
	var r: Array = await _push(0, Vector2(1, 0), 40)
	await physics_frame
	_check(scene.get("_move_sector")[0] == -1, "stick released -> no movement bits")
	var fwd_m: float = (r[1] as Vector3).x
	_place(Vector2i(-1400, 0), Vector2i(1400, 0))
	r = await _push(0, Vector2(0.7, 0.7), 40)
	var diag_m: float = Vector2((r[1] as Vector3).x, (r[1] as Vector3).z).length()
	print("  P1 pushing right (toward P2) 40 frames: %.2f m in; diagonal: %.2f m (must not be more)" % [fwd_m, diag_m])
	_check(fwd_m > 0.4, "pushing toward the opponent on screen walks in")
	_check(diag_m <= fwd_m + 0.01, "diagonals are no faster than straight")
	# Switching camera mid-move: a held stick keeps its direction until it is let go, then
	# follows the new camera. On the side camera P1 (left) pushing right walks in; seen from
	# behind him, right is a circle step.
	_place(Vector2i(-1400, 0), Vector2i(1400, 0))
	scene.p1_override = -1
	scene.stick_override = [Vector2(1, 0), null]
	for k: int in 10:
		await physics_frame
	var before: int = scene.get("_move_sector")[0]
	scene.set_camera_mode(scene.CAM_BEHIND)
	for k: int in 10:
		await physics_frame
	var held: int = scene.get("_move_sector")[0]
	scene.stick_override = [Vector2.ZERO, null]
	await physics_frame
	scene.stick_override = [Vector2(1, 0), null]
	await physics_frame
	var again: int = scene.get("_move_sector")[0]
	scene.stick_override = [null, null]
	scene.p1_override = 0
	scene.set_camera_mode(scene.CAM_SIDE)
	print("  camera switch while holding right: sector %d -> %d while held, %d after letting go" % [before, held, again])
	_check(before == 0 and held == 0, "a held stick keeps its direction through a camera switch")
	_check(again == 2, "after letting go the stick follows the new camera (right = circle right)")


func _keyboard() -> void:
	print("Keyboard:")
	var cases: Array = [[KEY_D, Vector2(1, 0)], [KEY_A, Vector2(-1, 0)], [KEY_W, Vector2(0, 1)], [KEY_S, Vector2(0, -1)]]
	for c: Array in cases:
		var ev: InputEventKey = InputEventKey.new()
		ev.physical_keycode = c[0]
		ev.pressed = true
		Input.parse_input_event(ev)
		Input.flush_buffered_events()
		var got: Vector2 = PadInput.keyboard_stick()
		ev = ev.duplicate()
		ev.pressed = false
		Input.parse_input_event(ev)
		Input.flush_buffered_events()
		_check(got == c[1], "key %s -> %s (got %s)" % [OS.get_keycode_string(c[0]), c[1], got])
	print("  WASD -> screen right / left / up / down: checked")


func _camera_in_room() -> void:
	print("Camera stays in the gym and frames both fighters (side camera):")
	scene.cam_mode = scene.CAM_SIDE
	var R: int = Cfg.RING_RADIUS_MM
	var hx: float = GymArena.ROOM_HALF_X - 0.2 # never closer than 20 cm to a wall
	var hz: float = GymArena.ROOM_HALF_Z - 0.2
	var ai1: DummyAI = DummyAI.new(77)
	# [name, P1 mm, P2 mm, frames]
	var runs: Array = [["CPU v CPU", Vector2i(-900, 0), Vector2i(900, 0), 2400]]
	for a: float in [0.0, 45.0, 90.0, 135.0, 180.0, 225.0, 270.0, 315.0]:
		var dir: Vector2 = Vector2.from_angle(deg_to_rad(a))
		var tang: Vector2 = dir.orthogonal()
		# P2's back to the fence, P1 in front of him (camera looks along the fence).
		var spot: Vector2 = dir * float(R - 400)
		runs.append(["pinned at %d deg" % int(a), Vector2i(spot - dir * 1500.0), Vector2i(spot), 300])
		# Both along the fence (camera is pushed out toward the gym wall).
		var along: Vector2 = dir * float(R - 700)
		runs.append(["along the fence at %d deg" % int(a), Vector2i(along - tang * 800.0), Vector2i(along + tang * 800.0), 300])
	var out_room: int = 0
	var near_bag: int = 0
	var off_screen: int = 0
	var frames: int = 0
	var max_jump: float = 0.0
	var max_jerk: float = 0.0 # biggest change in camera velocity from one frame to the next (m per frame)
	var max_fov: float = 0.0
	var cam: Camera3D = scene.get("_camera")
	for run: Array in runs:
		_place(run[1], run[2])
		var run_off: int = 0
		var run_fov: float = 0.0
		var run_bag: int = 0
		var run_jump: float = 0.0
		var jump_info: String = ""
		var what_off: Dictionary = {}
		scene.p1_override = 0
		scene.p2_override = -1
		scene.ai_mode = DummyAI.MODE_SPAR
		var last: Vector3 = cam.global_position
		var last_step: Vector3 = Vector3.ZERO
		for k: int in int(run[3]):
			scene.p1_override = ai1.think(scene.sim.state, 0, DummyAI.MODE_SPAR)
			var before_round: int = scene.sim.state.round
			await process_frame
			var p: Vector3 = cam.global_position
			if scene.sim.state.round == before_round and k > 2:
				max_jump = maxf(max_jump, p.distance_to(last))
				if k > 3:
					var jk: float = ((p - last) - last_step).length()
					if jk > max_jerk:
						max_jerk = jk
				if p.distance_to(last) > run_jump:
					run_jump = p.distance_to(last)
					jump_info = "frame %d kick %.3f m, gap %.2f m, kd %d/%d" % [k, (scene.get("_cam_kick") as Vector3).length(), scene.get("_render_pos")[0].distance_to(scene.get("_render_pos")[1]), scene.sim.fighter(0).kd_timer, scene.sim.fighter(1).kd_timer]
			last_step = p - last
			last = p
			frames += 1
			max_fov = maxf(max_fov, cam.fov)
			run_fov = maxf(run_fov, cam.fov)
			if absf(p.x) > hx or absf(p.z) > hz:
				out_room += 1
			for b: Vector2 in GymArena.BAG_SPOTS:
				if Vector2(p.x, p.z).distance_to(b) < 0.35: # bag radius 0.19 + room for the lens
					near_bag += 1
					run_bag += 1
			var vp: Vector2 = cam.get_viewport().get_visible_rect().size
			var off: bool = false
			for i: int in 2:
				var rp: Vector3 = scene.get("_render_pos")[i]
				for h: float in [0.1, 1.6]:
					var s: Vector2 = cam.unproject_position(rp + Vector3.UP * h)
					if cam.is_position_behind(rp + Vector3.UP * h) or s.x < 0 or s.y < 0 or s.x > vp.x or s.y > vp.y:
						off = true
						var key: String = "P%d %s" % [i + 1, "feet" if h < 1.0 else "head"]
						what_off[key] = int(what_off.get(key, 0)) + 1
			if off:
				off_screen += 1
				run_off += 1
				if run_off == 1:
					var f0: Variant = scene.sim.fighter(0)
					var f1: Variant = scene.sim.fighter(1)
					print("      first off-screen frame %d: P1 (%d, %d) P2 (%d, %d) kd %d/%d, cam (%.2f, %.2f) fov %.0f" % [k,
						f0.pos_x, f0.pos_y, f1.pos_x, f1.pos_y, f0.kd_timer, f1.kd_timer, p.x, p.z, cam.fov])
			if scene.sim.state.winner != -1:
				break
		if run_off > 0 or run_fov > 34.5 or run_bag > 0 or run_jump > 0.1:
			print("    %s: off screen %d frames %s, widest lens %.0f deg, in a bag %d, biggest move %.3f m (%s)" % [run[0], run_off, what_off, run_fov, run_bag, run_jump, jump_info])
	print("  %d frames: outside the walls %d, inside a heavy bag %d, fighter head/feet off screen %d, biggest camera move in one frame %.3f m, biggest change of camera speed %.3f m/frame, widest lens %.0f deg"
		% [frames, out_room, near_bag, off_screen, max_jump, max_jerk, max_fov])
	_check(out_room == 0, "camera never leaves the room")
	_check(near_bag == 0, "camera never goes into a heavy bag")
	_check(off_screen <= frames / 100, "both fighters stay on screen (head and feet)")
	_check(max_jerk < 0.03, "camera moves smoothly (no sudden starts, stops or pops)")
	_check(max_jump < 0.2, "camera never races (under 12 m/s)")
	scene.ai_mode = 0


func _init() -> void:
	scene = (load("res://world/DebugArena.tscn") as PackedScene).instantiate()
	# A 16:9 screen like the game window (headless runs give the root window a square one).
	var screen: SubViewport = SubViewport.new()
	screen.size = Vector2i(1920, 1080)
	root.add_child(screen)
	screen.add_child(scene)
	for i in 4:
		await physics_frame
	scene.call("_set_controls_open", false)
	print("Screen ", scene.get_viewport().get_visible_rect().size)
	await _keyboard()
	await _screen_directions()
	await _holding()
	await _camera_in_room()
	print("%d / %d camera + control checks passed" % [checks - fails, checks])
	quit(1 if fails > 0 else 0)
