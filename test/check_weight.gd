extends SceneTree
## Weight and grounding (weight-transfer pass, from the owner's reference GIF): one foot is always on
## the canvas, planted feet neither slide nor spin, quick changes of direction don't drop the hips or
## lock a knee, the first step comes at once, and the hips stand bladed.
## Run: godot --headless --fixed-fps 144 --path . -s res://test/check_weight.gd
const FI := preload("res://sim/FightInput.gd")

const MAX_AIR_PCT: float = 12.0       # frames with both feet travelling
const MAX_SLIDE_CM: float = 0.5       # a planted foot between two 144 Hz frames
const MAX_SPIN: float = 0.6           # rad a planted foot turns in all over 3 s
const MIN_HIP_M: float = 0.74         # lowest pelvis (it stands at ~0.85)
const MIN_KNEE_DEG: float = 20.0      # straightest knee
const MAX_KNEE_LINK: float = 0.25     # correlation of the two knees' bend (1 = the legs bend as one, -1 = opposite)
const MAX_START_FRAMES: int = 6       # sim frames from the stick to the first foot lifting


func _init() -> void:
	var scene: Node = (load("res://world/DebugArena.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	for i in 3:
		await process_frame
	scene.ai_mode = 0
	var fails: int = 0
	var checks: int = 0
	# name, input (-2 left/right, -3 forward/back flips every half second), P1's distance from the centre (mm)
	for leg: Array in [["forward", FI.MOVE_FWD, 1600], ["back", FI.MOVE_BACK, 600], ["circle left", FI.MOVE_LEFT, 1600],
			["circle right", FI.MOVE_RIGHT, 1600], ["left-right", -2, 1600], ["forward-back", -3, 1600],
			["back on the cage", FI.MOVE_BACK, 3300]]:
		scene._restart()
		for i in 3:
			await process_frame
		var sim = scene.sim
		sim.fighter(0).pos_y = int(leg[2])
		sim.fighter(1).pos_y = -1600
		scene._snap_fighters()
		var rig = scene._rigs[0]
		var f0: int = sim.state.frame
		var n: int = 0
		var air: int = 0
		var first: int = -1
		var slide: float = 0.0
		var spin: Dictionary = {"lead": 0.0, "rear": 0.0}
		var hip: float = 9.0
		var knee: float = 999.0
		var blade: float = 0.0
		var knees: Dictionary = {"lead": [], "rear": []}
		var was: Dictionary = {}
		while sim.state.frame - f0 < 120:
			var k: int = sim.state.frame - f0
			var input: int = int(leg[1])
			if input == -2:
				input = FI.MOVE_LEFT if (k / 30) % 2 == 0 else FI.MOVE_RIGHT
			elif input == -3:
				input = FI.MOVE_FWD if (k / 30) % 2 == 0 else FI.MOVE_BACK
			scene.p1_override = input
			await process_frame
			n += 1
			var up: int = 0
			for side: String in ["lead", "rear"]:
				var stepping: bool = float(rig._feet[side]["t"]) >= 0.0
				if stepping:
					up += 1
					if first < 0:
						first = sim.state.frame - f0
				var toe: Vector3 = (rig._parts[side + "_foot"] as Node3D).global_transform.basis.y
				var yaw: float = atan2(toe.x, toe.z)
				var at: Vector3 = rig._feet[side]["planted"]
				if not stepping and was.has(side) and k > 20:
					slide = maxf(slide, (at - (was[side][0] as Vector3)).length() * 100.0)
					spin[side] += absf(wrapf(yaw - float(was[side][1]), -PI, PI))
				if stepping:
					was.erase(side)
				else:
					was[side] = [at, yaw]
				var l: Array = rig.ik_debug[side + "_leg"]
				var bend: float = rad_to_deg(PI - (l[0] - l[1]).angle_to(l[2] - l[1]))
				knee = minf(knee, bend)
				if k > 20:
					(knees[side] as Array).append(bend)
			if up == 2:
				air += 1
			hip = minf(hip, rig._pivot.position.y)
			blade += rig._parts["pelvis"].rotation.y + rig._pivot.rotation.y
		var air_pct: float = air * 100.0 / n
		var turn: float = maxf(spin["lead"], spin["rear"])
		blade /= n
		var caged: bool = int(leg[2]) > 3000 # nowhere to go: he may well not step at all
		var link: float = _correlation(knees["lead"], knees["rear"])
		var ok: bool = air_pct <= MAX_AIR_PCT and slide <= MAX_SLIDE_CM and turn <= MAX_SPIN and hip >= MIN_HIP_M \
			and knee >= MIN_KNEE_DEG and blade < -0.15 and (caged or link <= MAX_KNEE_LINK) and (caged or (first >= 0 and first <= MAX_START_FRAMES))
		checks += 1
		if not ok:
			fails += 1
		print("  %s  %-17s both feet up %2.0f%%  slide %.2f cm  spin %.2f rad  lowest hips %.3f m  straightest knee %2.0f  first step frame %d  blade %.2f  knees linked %.2f" % [
			"PASS" if ok else "FAIL", leg[0], air_pct, slide, turn, hip, knee, first, blade, link])
	print("%d / %d weight checks passed" % [checks - fails, checks])
	quit()


static func _correlation(a: Array, b: Array) -> float:
	var ma: float = 0.0
	var mb: float = 0.0
	for i: int in a.size():
		ma += float(a[i]) / a.size()
		mb += float(b[i]) / b.size()
	var ab: float = 0.0
	var aa: float = 0.0
	var bb: float = 0.0
	for i: int in a.size():
		ab += (float(a[i]) - ma) * (float(b[i]) - mb)
		aa += (float(a[i]) - ma) ** 2
		bb += (float(b[i]) - mb) ** 2
	return ab / maxf(sqrt(aa * bb), 0.000001)
