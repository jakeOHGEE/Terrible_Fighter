extends SceneTree
## Real fighter's footwork: the foot on the side you're moving steps first (lead foot forward /
## toward the lead side, rear foot back / toward the rear side), the other foot follows, the
## feet never cross, bunch up or splay out.
## Footwork check (run: godot --headless --fixed-fps 144 --path . -s res://test/check_footwork.gd): which foot starts each move, whether the other foot follows, and whether the
## stance (feet apart, lead foot in front) is kept.
const FI := preload("res://sim/FightInput.gd")
const DummyAI := preload("res://sim/DummyAI.gd")
func _init() -> void:
	var scene: Node = (load("res://world/DebugArena.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	for i in 3: await process_frame
	scene.ai_mode = 0
	# [name, input, correct first foot, frames]
	var checks := 0
	var fails := 0
	var legs := [["forward", FI.MOVE_FWD, "lead", 120], ["back", FI.MOVE_BACK, "rear", 120],
		["left", FI.MOVE_LEFT, "lead", 120], ["right", FI.MOVE_RIGHT, "rear", 120],
		["fwd-stop x4", -2, "lead", 240], ["back-stop x4", -3, "rear", 240], ["fight", -1, "", 900]]
	for leg in legs:
		scene._restart()
		for i in 3: await process_frame
		var sim = scene.sim
		var ai1 = DummyAI.new(4); ai1.level = 3
		var mode: int = int(leg[1])
		scene.ai_mode = DummyAI.MODE_SPAR if mode == -1 else 0
		if mode != -1:
			sim.fighter(0).pos_y = 1600; sim.fighter(1).pos_y = -1600
			scene._snap_fighters()
		var rig = scene._rigs[0]
		var seq: Array = []          # step starts: side
		var fresh: Array = []        # places in seq where he set off again after standing still
		var last_t := {"lead": -1.0, "rear": -1.0}
		var frames := 0; var crossed := 0; var narrow := 0; var wide := 0; var short := 0
		var min_len := 9.0; var max_len := 0.0; var min_w := 9.0
		var f0: int = sim.state.frame; var lastf := -1; var strolled := -99
		var moving_prev := false; var bursts := 0; var burst_ok := 0; var burst_first := ""
		while sim.state.frame - f0 < int(leg[3]):
			await process_frame
			var k: int = sim.state.frame - f0
			if sim.state.frame != lastf:
				lastf = sim.state.frame
				var inp: int = 0
				if mode == -1: inp = ai1.think(sim.state, 0, DummyAI.MODE_SPAR)
				elif mode == -2: inp = FI.MOVE_FWD if (k % 60) < 25 else 0
				elif mode == -3: inp = FI.MOVE_BACK if (k % 60) < 25 else 0
				else: inp = mode
				scene.p1_override = inp
				var mv: bool = (inp & (FI.MOVE_FWD | FI.MOVE_BACK | FI.MOVE_LEFT | FI.MOVE_RIGHT)) != 0
				if mv and not moving_prev:
					burst_first = "?"
				moving_prev = mv
			if rig.is_ragdolled() or sim.fighter(0).kd_timer > 0: continue
			for side in ["lead", "rear"]:
				var t: float = rig._feet[side]["t"]
				if t >= 0.0 and last_t[side] < 0.0:
					seq.append(side)
					if burst_first == "?":
						burst_first = side
						fresh.append(seq.size() - 1)
						bursts += 1
						if side == leg[2]: burst_ok += 1
						if OS.has_environment("FWDBG"): print("   burst ", bursts, " starts ", side, " at frame ", sim.state.frame - f0)
				last_t[side] = t
			# Strolling to his corner after a knockdown is not a stance: one foot passes the other, as in any walk.
			# Nor is the one step back into it.
			if rig.stroll.on: strolled = sim.state.frame
			if rig._kick.size() > 0 or sim.state.frame - strolled <= 12: continue
			frames += 1
			var a: Vector3 = rig._body.to_local(rig._foot_world("lead"))
			var b: Vector3 = rig._body.to_local(rig._foot_world("rear"))
			var length: float = b.z - a.z   # rear foot behind lead (+z is back)
			var width: float = b.x - a.x    # rear foot to the right of lead
			min_len = minf(min_len, length); max_len = maxf(max_len, length); min_w = minf(min_w, width)
			if length < 0.15: short += 1
			if width < 0.0: crossed += 1
			elif width < 0.12: narrow += 1
			if Vector2(width, length).length() > 1.0: wide += 1
		var follows := 0; var repeats := 0
		for i in range(1, seq.size()):
			if seq[i] != seq[i - 1]: follows += 1
			# Three steps (rear, lead, rear), a pause, then rear again is right: he sets off with the
			# correct foot. Only the same foot twice within one spell of walking is a stutter.
			elif i in fresh: pass
			else: repeats += 1
		var first_ok := "-" if leg[2] == "" or bursts == 0 else "%d/%d" % [burst_ok, bursts]
		print("%-13s steps %2d  alternates %2d  same foot twice %2d  starts with right foot %s  | stance length %.2f-%.2f m  min width %.2f  crossed %d%%  narrow %d%%  bunched %d%%  over-wide %d%%" % [
			leg[0], seq.size(), follows, repeats, first_ok, min_len, max_len, min_w,
			crossed * 100 / maxi(1, frames), narrow * 100 / maxi(1, frames), short * 100 / maxi(1, frames), wide * 100 / maxi(1, frames)])
		print("    order: ", "".join(seq.map(func(s): return "L" if s == "lead" else "R")))
		var ok: bool = crossed == 0 and seq.size() > 0
		if mode != -1:
			# Walking: the right foot starts, the other one follows every time, stance keeps shape.
			ok = ok and burst_ok * 5 >= bursts * 4 and repeats <= (1 if mode < -1 else 0) \
				and narrow == 0 and short == 0 and wide == 0
		else:
			ok = ok and narrow * 100 / maxi(1, frames) <= 3 and short * 100 / maxi(1, frames) <= 3
		checks += 1
		if not ok:
			fails += 1
		print("  %s  %s" % ["PASS" if ok else "FAIL", leg[0]])
	print("%d / %d footwork checks passed" % [checks - fails, checks])
	quit()
