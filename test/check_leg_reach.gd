extends SceneTree
## Legs stay in reach of their feet: walking and fighting, a planted foot must never be further
## from its hip than the leg is long (that is the "front-leg hop": the foot lifts off the canvas).
## The feet take turns while walking (no same-foot double steps).
## Run: godot --headless --fixed-fps 144 --path . -s res://test/check_leg_reach.gd
const FI := preload("res://sim/FightInput.gd")
const DummyAI := preload("res://sim/DummyAI.gd")
func _init() -> void:
	var scene: Node = (load("res://world/DebugArena.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	for i in 3: await process_frame
	scene.ai_mode = 0
	var checks := 0
	var fails := 0
	for leg in [["forward", FI.MOVE_FWD], ["back", FI.MOVE_BACK], ["circle L", FI.MOVE_LEFT], ["circle R", FI.MOVE_RIGHT], ["fight (CPU v CPU)", -1]]:
		scene._restart()
		for i in 3: await process_frame
		var sim = scene.sim
		var ai1 = DummyAI.new(4); ai1.level = 3
		if int(leg[1]) == -1:
			scene.ai_mode = DummyAI.MODE_SPAR
		else:
			scene.ai_mode = 0
			sim.fighter(0).pos_y = 1600; sim.fighter(1).pos_y = -1600
			scene._snap_fighters()
		var rig = scene._rigs[0]
		var st := {"lead": [0, 0, 0.0, 0, 0], "rear": [0, 0, 0.0, 0, 0]} # frames, out-of-reach frames, max foot gap, steps, same-foot repeats
		var last_t := {"lead": -1.0, "rear": -1.0}
		var last_side := ""
		var why := {}
		var drops := [0.0, 0.0, 0]  # sum, max, n
		var strides := [0.0, 0]
		var f0: int = sim.state.frame; var lastf := -1
		while sim.state.frame - f0 < (900 if int(leg[1]) == -1 else 180):
			await process_frame
			if sim.state.frame != lastf:
				lastf = sim.state.frame
				scene.p1_override = ai1.think(sim.state, 0, DummyAI.MODE_SPAR) if int(leg[1]) == -1 else int(leg[1])
			if rig.is_ragdolled(): continue
			drops[0] += rig._hip_drop; drops[1] = maxf(drops[1], rig._hip_drop); drops[2] += 1
			for side in ["lead", "rear"]:
				var d: Array = rig.ik_debug.get(side + "_leg", [])
				if d.is_empty(): continue
				if rig._kick.has(side) or sim.fighter(0).kd_timer > 0 or sim.fighter(0).slip_timer > 0: continue
				var hip: Vector3 = d[0]; var foot_ik: Vector3 = d[2]
				var want: Vector3 = rig._body.to_local(rig._foot_world(side))
				var s: Array = st[side]
				s[0] += 1
				if (want - hip).length() > 0.889:
					s[1] += 1
					var stepping: bool = float(rig._feet[side]["t"]) >= 0.0
					var k: String = side + ("_step" if stepping else "_planted")
					why[k] = int(why.get(k, 0)) + 1
				s[2] = maxf(s[2], (want - foot_ik).length())
				var t: float = rig._feet[side]["t"]
				if t >= 0.0 and last_t[side] < 0.0:
					s[3] += 1
					strides[0] += ((rig._feet[side]["to"] as Vector3) - (rig._feet[side]["from"] as Vector3)).length(); strides[1] += 1
					if last_side == side: s[4] += 1
					last_side = side
				last_t[side] = t
		for side in ["lead", "rear"]:
			var s2: Array = st[side]
			var pct: float = s2[1] * 100.0 / maxf(1, s2[0])
			var walk: bool = int(leg[1]) != -1
			checks += 1
			if pct > (2.0 if walk else 3.0) or (walk and s2[4] > 0) or s2[3] == 0:
				fails += 1
				print("  FAIL ", leg[0], " ", side)
		print("   out-of-reach frames by foot state: ", why, "  hip drop avg %.3f max %.3f m  avg step %.2f m" % [drops[0] / maxf(1, drops[2]), drops[1], strides[0] / maxf(1, strides[1])])
		for side in ["lead", "rear"]:
			var s: Array = st[side]
			print("%-18s %-4s steps %3d  same foot twice %2d  out of reach %4.0f%% of frames  worst foot miss %.2f m" % [leg[0], side, s[3], s[4], s[1] * 100.0 / maxf(1, s[0]), s[2]])
	print("%d / %d leg reach checks passed" % [checks - fails, checks])
	quit()
