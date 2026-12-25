extends SceneTree
## Leg kicks don't twitch (board item 24): nothing of the kicking leg jumps out of line for a frame, shakes back and forth or
## turns over in one frame; and a low kick stays low when it is checked. The knee opens once, into the kick (item 76), and the further
## off he is the longer the leg, also at a man just out of range (body kicks too). Any frame rate (60 and 144 are worth running).
## Run: godot --headless --fixed-fps 60 --path . -s res://test/check_leg_kicks.gd
const FI := preload("res://sim/FightInput.gd")
const MoveDB := preload("res://sim/MoveDB.gd")
const LOW: int = FI.BLOCK | FI.MOD_BODY
const POP_MAX: float = 15.0    # cm out of line with the frames around it (was up to 52)
const SHAKE_MAX: float = 4.0   # cm there and back again (was up to 11.9)
const TURN_MAX: float = 32.0   # degrees more in one frame than in the ones around it (was up to 117)
const EARLY_MAX: float = 0.93  # share of its length the leg may have before it lands: it does not swing out to the side on a straight leg (was 1.0)
const LONG_MIN: float = 0.93   # ...and has at least at a man just out of range (was 0.68 to 0.79)
const LONG_SLACK: float = 0.03 # ...and it is never shorter than nearer in by more than this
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
	var hz: float = roundf(1.0 / root.get_process_delta_time()) # (what --fixed-fps says: Godot keeps that option to itself)
	for kick: Array in [["right", FI.KICK_REAR, "rear"], ["left", FI.KICK_LEAD, "lead"]]:
		# name, distance, what he does all along, the other man, from which tick (0 = all along, -1 = nothing, -2 = kick after kick)
		for c: Array in [["close in", 700, 0, 0, -1], ["at range", 1000, 0, 0, -1], ["and misses", 1900, 0, 0, -1],
				["stepping back", 900, FI.MOVE_BACK, 0, -1], ["into the low guard", 1000, 0, LOW, 0], ["and is checked", 1000, 0, LOW, 9],
				["at a man walking in", 1200, 0, FI.MOVE_FWD, 0], ["again and again", 950, 0, 0, -2]]:
			await _one(kick, c, hz)
	for kick: Array in [["right leg", FI.KICK_REAR, "rear"], ["left leg", FI.KICK_LEAD, "lead"], ["right body", FI.KICK_REAR | FI.MOD_BODY, "rear"], ["left body", FI.KICK_LEAD | FI.MOD_BODY, "lead"]]:
		await _reaches(kick, hz)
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


## How long the leg gets as it lands or misses, from close in to well out of range.
func _reaches(kick: Array, hz: float) -> void:
	var m: Dictionary = MoveDB.get_move(FI.strike_from(int(kick[1]), int(kick[1])))
	var wu: int = int(m["windup"])
	var reach: int = int(m["range_mm"])
	var longs: Array[float] = []
	var early: float = 0.0
	for dist: int in [1000, reach - 20, reach + 60, reach + 250]:
		scene._restart()
		scene.ai_mode = 0
		scene.p1_override = 0
		scene.p2_override = 0
		for i: int in 2:
			scene.sim.fighter(i).pos_x = 0
			scene.sim.fighter(i).pos_y = dist / 2 * (1 if i == 0 else -1)
		scene._snap_fighters()
		for k: int in int(hz / 3.0):
			await process_frame
		var rig: Node3D = scene._rigs[0]
		var most: float = 0.0
		for k: int in int(hz * 0.6):
			scene.p1_override = int(kick[1]) if k * 60.0 / hz < 3.0 else 0
			await process_frame
			var leg: Array = rig.ik_debug[str(kick[2]) + "_leg"]
			var share: float = (leg[0] as Vector3).distance_to(leg[2]) / ((leg[0] as Vector3).distance_to(leg[1]) + (leg[1] as Vector3).distance_to(leg[2]))
			var fr: int = scene.sim.fighter(0).move_frame
			if fr >= wu and fr <= wu + 3:
				most = maxf(most, share)
			elif fr > 5 and fr < wu - 1 and dist == reach - 20:
				early = maxf(early, share)
		longs.append(most)
	var ok: bool = minf(longs[2], longs[3]) >= LONG_MIN
	for i: int in 3:
		ok = ok and longs[i + 1] >= longs[i] - LONG_SLACK
	_check(ok, "%s kick reaches further the further off he is (leg %.2f, %.2f, just out of range %.2f, further %.2f of its length)" % [kick[0], longs[0], longs[1], longs[2], longs[3]])
	if MoveDB.is_leg_kick(FI.strike_from(int(kick[1]), int(kick[1]))):
		_check(early < EARLY_MAX, "%s kick opens once, into the kick (%.2f of its length before that)" % [kick[0], early])

func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		fails += 1
	print("  %s  %s" % ["PASS" if ok else "FAIL", what])
