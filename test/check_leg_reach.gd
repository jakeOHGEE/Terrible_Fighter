extends SceneTree
## Legs stay in reach of their feet: walking and fighting, a planted foot must never be further
## from its hip than the leg is long (that is the "front-leg hop": the foot lifts off the canvas).
## The feet take turns while walking (no same-foot double steps). In every kick the standing foot stays down.
## Run: godot --headless --fixed-fps 144 --path . -s res://test/check_leg_reach.gd
const FI := preload("res://sim/FightInput.gd")
const DummyAI := preload("res://sim/DummyAI.gd")
const MoveDB := preload("res://sim/MoveDB.gd")
const STAND_GAP: float = 0.04 # m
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
		var f0: int = sim.state.frame; var lastf := -1; var still := 0
		while sim.state.frame - f0 < (900 if int(leg[1]) == -1 else 180):
			await process_frame
			still += 1
			if still > 600:
				break # (knocked out: the clock has stopped)
			if sim.state.frame != lastf:
				still = 0
				lastf = sim.state.frame
				scene.p1_override = ai1.think(sim.state, 0, DummyAI.MODE_SPAR) if int(leg[1]) == -1 else int(leg[1])
			if rig.is_ragdolled(): continue
			drops[0] += rig._hip_drop; drops[1] = maxf(drops[1], rig._hip_drop); drops[2] += 1
			for side in ["lead", "rear"]:
				var d: Array = rig.ik_debug.get(side + "_leg", [])
				if d.is_empty(): continue
				if rig._kick.has(side) or sim.fighter(0).kd_timer > 0 or sim.fighter(0).slip_timer > 0: continue
				var hip: Vector3 = d[0]; var foot_ik: Vector3 = d[2]
				# (Up on the ball of the foot the ankle is that much higher: where the leg is really sent.)
				var lift: Vector3 = rig._foot_mod[side]
				var want: Vector3 = rig._body.to_local(rig._foot_world(side)) + Vector3(0, lift.x, -lift.z) + rig._on_ball(side)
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
	# Every kick on its own, on a man who stands still: the foot he stands on stays on the canvas.
	for kick: Array in [["leg kick", FI.KICK_REAR], ["lead leg kick", FI.KICK_LEAD], ["body kick", FI.KICK_REAR | FI.MOD_BODY],
			["lead body kick", FI.KICK_LEAD | FI.MOD_BODY], ["head kick", FI.KICK_REAR | FI.MOD_HOOK], ["lead head kick", FI.KICK_LEAD | FI.MOD_HOOK],
			["teep", FI.TEEP_CHORD], ["rear teep", FI.REAR_TEEP_CHORD], ["high teep", FI.HIGH_TEEP_CHORD], ["rear high teep", FI.REAR_HIGH_TEEP_CHORD]]:
		var gap: float = 0.0
		var thrown: bool = false
		for apart: int in [900, 1200, 1500]:
			scene._restart(); scene.ai_mode = 0; scene.p1_override = 0
			scene.sim.fighter(0).pos_y = apart / 2; scene.sim.fighter(1).pos_y = -apart / 2
			scene._snap_fighters()
			var from: int = scene.sim.state.frame
			while scene.sim.state.frame - from < 70:
				var at: int = scene.sim.state.frame - from
				scene.p1_override = int(kick[1]) if at >= 8 and at < 10 else 0
				await process_frame
				var rig: Node3D = scene._rigs[0]
				var id: int = scene.sim.fighter(0).move_id
				if id == MoveDB.NONE or not MoveDB.is_kick(id): continue
				thrown = true
				var on: String = "rear" if int(MoveDB.get_move(id)["limb"]) == MoveDB.LIMB_LEAD_LEG else "lead"
				if rig._kick.has(on) or not rig.ik_debug.has(on + "_leg"): continue
				var up: Vector3 = rig._foot_mod[on]
				gap = maxf(gap, (rig._body.to_local(rig._foot_world(on)) + Vector3(0, up.x, -up.z) + rig._on_ball(on) - (rig.ik_debug[on + "_leg"][2] as Vector3)).length()) # (it turns on its ball: the ankle goes round the toes)
		checks += 1
		var good: bool = thrown and gap <= STAND_GAP
		if not good: fails += 1
		print("  %s %-15s standing foot at most %.1f cm off the canvas spot it stands on%s" % ["ok  " if good else "FAIL", kick[0], gap * 100.0, "" if thrown else " (never thrown)"])
	print("%d / %d leg reach checks passed" % [checks - fails, checks])
	quit()
