extends SceneTree
## Ragdoll weight check (run: godot --headless --fixed-fps 60 --path . -s res://test/check_ragdoll_weight.gd): how long a knocked-out fighter takes to hit the canvas, how far he
## slides, how much he bounces and how long the limbs keep flapping.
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
		while t < 3.0 and rig.is_ragdolled():
			await frames(1)
			t += 1.0 / 60.0
			var y: float = chest.global_position.y
			max_y = maxf(max_y, y)
			if t_ground < 0.0 and y < 0.35: t_ground = t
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
		rows.append([t_ground, max_y - start.y, slide.length(), bounces, settle, max_limb_w])
		print("kd %d  to canvas %.2f s  rises %.2f m  travel %.2f m  bounces %d  still after %.2f s  fastest limb spin %.0f rad/s" % [n, t_ground, max_y - start.y, slide.length(), bounces, settle, max_limb_w])
	var avg := [0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
	for r in rows:
		for i in 6: avg[i] += float(r[i]) / rows.size()
	var ok := [avg[0] >= 0.3 and avg[0] <= 0.7, avg[3] <= 0.5, avg[4] > 0.0 and avg[4] <= 1.6, avg[1] <= 0.08]
	print("%s falls to the canvas like dead weight (0.3-0.7 s): %.2f s" % ["PASS" if ok[0] else "FAIL", avg[0]])
	print("%s doesn't bounce off the canvas: %.1f bounces" % ["PASS" if ok[1] else "FAIL", avg[3]])
	print("%s comes to rest within 1.6 s of landing: %.2f s" % ["PASS" if ok[2] else "FAIL", avg[4]])
	print("%s isn't launched upward: rises %.2f m" % ["PASS" if ok[3] else "FAIL", avg[1]])
	print("%d / 4 ragdoll weight checks passed" % ok.count(true))
	print("AVG to canvas %.2f s  rises %.2f m  travel %.2f m  bounces %.1f  still after %.2f s  limb spin %.0f" % avg)
	quit()
