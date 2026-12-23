extends SceneTree
## Ragdoll weight check (run: godot --headless --fixed-fps 60 --path . -s res://test/check_ragdoll_weight.gd): how long a knocked-out fighter takes to hit the canvas, how far he
## slides, how much he bounces and how long the limbs keep flapping. A knockdown is a stumble
## down: he fights for balance with catch steps for about a second, then goes down stretched out
## (not curled into a ball), on the canvas well before the get-up starts.
const FightInput := preload("res://sim/FightInput.gd")
const Cfg := preload("res://sim/FightConfig.gd")
var scene: Node
func frames(k: int) -> void:
	for i in k:
		await process_frame
func _init() -> void:
	scene = (load("res://world/DebugArena.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	await frames(2)
	scene.set("ai_mode", 0)
	var rows: Array = []
	for n in 6:
		scene.call("_restart")
		await frames(3)
		var sim = scene.get("sim")
		var rig = scene.get("_rigs")[1]
		sim.fighter(0).pos_x = 0; sim.fighter(0).pos_y = 420
		sim.fighter(1).pos_x = 0; sim.fighter(1).pos_y = -420
		scene.call("_snap_fighters")
		await frames(5)
		sim.fighter(1).hp_head = 15
		scene.set("p1_override", [FightInput.REAR, FightInput.LEAD, FightInput.REAR][n % 3])
		await frames(1)
		scene.set("p1_override", 0)
		var g := 0
		while not rig.is_ragdolled() and g < 60:
			await frames(1); g += 1
		if not rig.is_ragdolled():
			print("no ragdoll"); continue
		var bodies: Dictionary = rig._rag_bodies
		var chest: RigidBody3D = bodies["chest"]
		var start: Vector3 = chest.global_position
		var t := 0.0; var t_ground := -1.0; var max_y := start.y; var bounces := 0
		var was_down := false; var settle := -1.0; var max_limb_w := 0.0
		var prev_vy := 0.0
		var per := {}
		var per_t := {}
		var head_feet := 0.0 # as he lies there: the last look before the get-up pulls his knees in
		while t < 3.0 and rig.is_ragdolled():
			await frames(1)
			t += 1.0 / 60.0
			var y: float = chest.global_position.y
			max_y = maxf(max_y, y)
			if t_ground < 0.0 and y < 0.35: t_ground = t
			if t < float(Cfg.KNOCKDOWN_FRAMES - 110) / 60.0 - 0.05: # (110 = FighterRig.GETUP_FRAMES)
				head_feet = ((bodies["head"] as RigidBody3D).global_position - (rig._foot_point("lead") + rig._foot_point("rear")) * 0.5).length()
			var vy: float = chest.linear_velocity.y
			if t_ground >= 0.0 and prev_vy < 0.0 and vy > 0.25: bounces += 1
			prev_vy = vy
			for p in bodies:
				var w: float = (bodies[p] as RigidBody3D).angular_velocity.length()
				max_limb_w = maxf(max_limb_w, w)
				if w > float(per.get(p, 0.0)): per_t[p] = t
				per[p] = maxf(float(per.get(p, 0.0)), w)
			var moving := false
			for p in bodies:
				if (bodies[p] as RigidBody3D).linear_velocity.length() > 0.15: moving = true
			if settle < 0.0 and t_ground >= 0.0 and not moving: settle = t
		var slide: Vector3 = chest.global_position - start
		slide.y = 0
		var ks: Array = per.keys(); ks.sort_custom(func(a, b): return per[a] > per[b])
		print("   spin by part: ", ks.slice(0, 5).map(func(k): return "%s %.0f @%.2fs" % [k, per[k], per_t[k]]))
		rows.append([t_ground, max_y - start.y, slide.length(), bounces, settle, max_limb_w,
			float(rig.stumble_debug.get("steps", 0)), head_feet])
		print("kd %d  to canvas %.2f s  rises %.2f m  travel %.2f m  bounces %d  still after %.2f s  fastest limb spin %.0f rad/s" % [n, t_ground, max_y - start.y, slide.length(), bounces, settle, max_limb_w])
	var avg := [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
	var latest := 0.0
	var rig_getup: int = (load("res://world/FighterRig.gd") as GDScript).get_script_constant_map()["GETUP_FRAMES"]
	var getup_starts: float = float(Cfg.KNOCKDOWN_FRAMES - rig_getup) / 60.0
	var missed := 0 # knockdowns that never reached the canvas (no averaging those away)
	# Not quite at rest when the get-up starts. The physics is chaotic: over 90 knockouts it happens to
	# 7-14% of them whatever the strike looks like, so one in six is chance and half of them is a fault.
	var restless := 0
	for r in rows:
		if float(r[0]) < 0.0:
			missed += 1
		elif float(r[4]) < 0.0:
			restless += 1
			r[4] = getup_starts
		for i in 8: avg[i] += float(r[i]) / rows.size()
		latest = maxf(latest, float(r[0]) if float(r[0]) >= 0.0 else 99.0)
	var ok := [avg[0] >= 0.7 and avg[0] <= 1.6 and latest < getup_starts - 0.3 and missed == 0, avg[3] <= 0.5,
		avg[4] > 0.0 and avg[4] <= getup_starts and restless <= 2, avg[1] <= 0.12, avg[6] >= 1.0, avg[7] >= 1.1]
	print("%s stumbles before he goes down (0.7-1.6 s), down well before the get-up (latest %.2f s, get-up at %.2f s, %d of %d never down): %.2f s" % ["PASS" if ok[0] else "FAIL", latest, getup_starts, missed, rows.size(), avg[0]])
	print("%s doesn't bounce off the canvas: %.1f bounces" % ["PASS" if ok[1] else "FAIL", avg[3]])
	print("%s lies still by the time the get-up starts (%.2f s): %.2f s, %d of %d still moving" % ["PASS" if ok[2] else "FAIL", getup_starts, avg[4], restless, rows.size()])
	print("%s isn't launched upward (straightening out of the flinch only): rises %.2f m" % ["PASS" if ok[3] else "FAIL", avg[1]])
	print("%s takes catch steps while he fights for balance: %.1f steps" % ["PASS" if ok[4] else "FAIL", avg[6]])
	print("%s lands stretched out, not balled up: head to feet %.2f m" % ["PASS" if ok[5] else "FAIL", avg[7]])
	print("%d / %d ragdoll weight checks passed" % [ok.count(true), ok.size()])
	print("AVG to canvas %.2f s  rises %.2f m  travel %.2f m  bounces %.1f  still after %.2f s  limb spin %.0f  steps %.1f  head-feet %.2f" % avg)
	quit()
