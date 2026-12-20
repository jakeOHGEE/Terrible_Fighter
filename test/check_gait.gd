extends SceneTree
## Footwork check: walking and circling should take deliberate steps, not a stutter of tiny ones.
## Run: godot --headless --fixed-fps 144 --path . -s res://test/check_gait.gd
## (144 fps exercises the render interpolation between 60 Hz sim frames, like a real monitor.)
const FI := preload("res://sim/FightInput.gd")

const MIN_AVG_STEP_M: float = 0.35     # average step length while walking / circling
const MAX_TINY: int = 1                # steps under 10 cm (one settling step is fine)
const MAX_STEPS_PER_S: float = 6.5     # cadence at full speed (step-and-follow footwork: ~3 pairs/s)


func _init() -> void:
	var scene: Node = (load("res://world/DebugArena.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	for i in 3:
		await process_frame
	scene.ai_mode = 0
	var fails: int = 0
	for leg: Array in [["forward", FI.MOVE_FWD], ["back", FI.MOVE_BACK], ["circle left", FI.MOVE_LEFT],
			["circle right", FI.MOVE_RIGHT]]:
		scene._restart()
		for i in 3:
			await process_frame
		var sim = scene.sim
		sim.fighter(0).pos_y = 1600
		sim.fighter(1).pos_y = -1600
		scene._snap_fighters()
		var rig = scene._rigs[0]
		scene.p1_override = int(leg[1])
		var steps: int = 0
		var tiny: int = 0
		var total_len: float = 0.0
		var last_t: Dictionary = {"lead": -1.0, "rear": -1.0}
		var f0: int = sim.state.frame
		var counting: bool = false
		while sim.state.frame - f0 < 150:
			await process_frame
			counting = sim.state.frame - f0 > 20 # skip the first steps from rest
			var feet: Dictionary = rig._feet
			for side: String in ["lead", "rear"]:
				var t: float = feet[side]["t"]
				if counting and t >= 0.0 and last_t[side] < 0.0:
					steps += 1
					var l: float = ((feet[side]["to"] as Vector3) - (feet[side]["from"] as Vector3)).length()
					total_len += l
					if l < 0.1:
						tiny += 1
				last_t[side] = t
		var secs: float = 130.0 / 60.0
		var avg: float = total_len / maxf(1.0, steps)
		var rate: float = steps / secs
		var ok: bool = avg >= MIN_AVG_STEP_M and tiny <= MAX_TINY \
			and rate <= MAX_STEPS_PER_S and steps > 0
		if not ok:
			fails += 1
		print("  %s  %-13s %d steps  %.1f/s  avg %.2f m  tiny %d" % ["PASS" if ok else "FAIL", leg[0], steps, rate, avg, tiny])
		scene.p1_override = 0
	print("%d / 4 gait checks passed" % (4 - fails))
	quit()
