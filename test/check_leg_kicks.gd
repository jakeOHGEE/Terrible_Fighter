extends SceneTree
## Leg kicks don't twitch (board item 24): nothing of the kicking leg jumps out of line for a frame, shakes back and forth or
## turns over in one frame; and a low kick stays low when it is checked. Any frame rate (60 and 144 are worth running).
## Run: godot --headless --fixed-fps 60 --path . -s res://test/check_leg_kicks.gd
const FI := preload("res://sim/FightInput.gd")
const LOW: int = FI.BLOCK | FI.MOD_BODY
const POP_MAX: float = 15.0    # cm out of line with the frames around it (was up to 52)
const SHAKE_MAX: float = 4.0   # cm there and back again (was up to 11.9)
const TURN_MAX: float = 32.0   # degrees more in one frame than in the ones around it (was up to 117)
const HIGH_MAX: float = 0.85   # m: how high the foot of a checked low kick may get (was 1.24)

var scene: Node
var checks: int = 0
var fails: int = 0


func _init() -> void:
	scene = (load("res://world/DebugArena.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	for i: int in 6:
		await process_frame
	if scene.get("menu_open"):
		scene.start_fight()
		for i: int in 40:
			await process_frame
	var hz: float = 60.0
	for a: String in OS.get_cmdline_args():
		if a.is_valid_int() and int(a) >= 30:
			hz = float(a)
	for kick: Array in [["right", FI.KICK_REAR, "rear"], ["left", FI.KICK_LEAD, "lead"]]:
		# name, distance, what he does all along, the other man, from which tick (0 = all along, -1 = nothing, -2 = kick after kick)
		for c: Array in [["close in", 700, 0, 0, -1], ["at range", 1000, 0, 0, -1], ["and misses", 1900, 0, 0, -1],
				["stepping back", 900, FI.MOVE_BACK, 0, -1], ["into the low guard", 1000, 0, LOW, 0], ["and is checked", 1000, 0, LOW, 9],
				["at a man walking in", 1200, 0, FI.MOVE_FWD, 0], ["again and again", 950, 0, 0, -2]]:
			await _one(kick, c, hz)
	print("%d / %d leg kick checks passed" % [checks - fails, checks])
	quit(1 if fails > 0 else 0)


func _one(kick: Array, c: Array, hz: float) -> void:
	scene._restart()
	scene.ai_mode = 0
	scene.p1_override = 0
	scene.p2_override = 0
	for i: int in 2:
		scene.sim.fighter(i).pos_x = 0
		scene.sim.fighter(i).pos_y = int(c[1]) / 2 * (1 if i == 0 else -1)
	scene._snap_fighters()
	for k: int in int(hz / 3.0):
		await process_frame
	scene.p1_override = int(c[2])
	if int(c[4]) == 0:
		scene.p2_override = int(c[3])
	for k: int in int(hz / 5.0):
		await process_frame
	var rig: Node3D = scene._rigs[0]
	var side: String = kick[2]
	var hist: Array = [[], []]
	var pop: float = 0.0
	var shake: float = 0.0
	var turn: float = 0.0
	var high: float = 0.0
	for k: int in int(hz * (2.6 if int(c[4]) == -2 else 1.25)):
		var t: float = k * 60.0 / hz
		if int(c[4]) == -2:
			scene.p1_override = int(kick[1]) if int(t) % 8 < 4 else 0
		else:
			scene.p1_override = int(c[2]) | (int(kick[1]) if t < 3.0 else 0)
		if int(c[4]) > 0:
			scene.p2_override = int(c[3]) if t >= c[4] and t < c[4] + 8 else 0
		await process_frame
		if rig.is_ragdolled():
			break
		var leg: Array = rig.ik_debug[side + "_leg"]
		high = maxf(high, (leg[2] as Vector3).y)
		for j: int in 2:
			var part: Node3D = rig._parts[side + ("_thigh" if j == 0 else "_foot")]
			var h: Array = hist[j]
			h.append([leg[1 + j], part.global_transform.basis.get_rotation_quaternion()])
			var z: int = h.size() - 1
			if z < 4:
				continue
			var d1: Vector3 = h[z][0] - h[z - 1][0]
			var d2: Vector3 = h[z - 1][0] - h[z - 2][0]
			var d3: Vector3 = h[z - 2][0] - h[z - 3][0]
			pop = maxf(pop, (d1 - 2.0 * d2 + d3).length() * 100.0 / 3.0)
			if d1.dot(d2) < 0.0 and d2.dot(d3) < 0.0:
				shake = maxf(shake, minf(d1.length(), minf(d2.length(), d3.length())) * 100.0)
			var mid: float = (h[z - 1][1] as Quaternion).angle_to(h[z - 2][1])
			turn = maxf(turn, rad_to_deg(mid - maxf((h[z][1] as Quaternion).angle_to(h[z - 1][1]), (h[z - 2][1] as Quaternion).angle_to(h[z - 3][1]))))
	var ok: bool = pop < POP_MAX and shake < SHAKE_MAX and turn < TURN_MAX
	_check(ok, "%s leg kick %s runs smoothly (jumps %.1f cm, shakes %.1f cm, turns %d deg)" % [kick[0], c[0], pop, shake, int(turn)])
	if int(c[3]) == LOW:
		_check(high < HIGH_MAX, "%s leg kick %s stays low (foot %.2f m up at most)" % [kick[0], c[0], high])


func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		fails += 1
	print("  %s  %s" % ["PASS" if ok else "FAIL", what])
