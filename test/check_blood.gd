extends SceneTree
## Blood and facial cuts as they are shown: every cut bleeds from its own place on the right side of
## the face, blood runs down to the torso and stays on the skin through a whole fight and on the
## ragdoll, worse cuts bleed more, the corner cleans up, and none of it touches the fight.
## Run: godot --headless --fixed-fps 60 --path . -s res://test/check_blood.gd
const FI := preload("res://sim/FightInput.gd")
const Cuts := preload("res://sim/Cuts.gd")
const FaceBlood := preload("res://sim/FaceBlood.gd")
const Blood := preload("res://world/Blood.gd")
const SkinBlood := preload("res://world/SkinBlood.gd")

var scene: Node
var passed: int = 0
var total: int = 0


func _check(ok: bool, what: String) -> void:
	total += 1
	passed += 1 if ok else 0
	print("  %s  %s" % ["PASS" if ok else "FAIL", what])


func _wait(n: int) -> void:
	for i in n:
		await process_frame


## A new fight with both standing still, hands off.
func _fresh() -> void:
	scene.p1_cpu = false
	scene.ai_mode = 0
	scene.p1_override = 0
	scene.p2_override = 0
	scene._restart()
	await _wait(10)


func _cut(i: int, sev: Array) -> void:
	var f: Object = scene.sim.fighter(i)
	for s: int in 4:
		f.cut_sev[s] = int(sev[s])
		f.cut_peak[s] = maxi(int(f.cut_peak[s]), int(sev[s]))


## Texels of blood on the front of the face between two heights (m, on the head).
func _painted(skin: SkinBlood, lo: float, hi: float) -> int:
	var n: int = 0
	for y: int in range(int(skin.texel("head", skin.head_point(0.0, lo)).y), int(skin.texel("head", skin.head_point(0.0, hi)).y)):
		for x: int in range(SkinBlood.MAP_W * 3 / 8, SkinBlood.MAP_W * 5 / 8):
			if skin._data[(y * SkinBlood.MAP_W + x) * 2] > 100:
				n += 1
	return n


## The face map on the HUD shows the nose and mouth too, without a cut as well, and what the corner does about them.
func _on_the_hud() -> void:
	for i: int in 2:
		await _fresh()
		await _wait(2)
		var map: Control = scene._bars[i]["cuts"]
		var f: Object = scene.sim.fighter(i)
		var ok: bool = not map.visible
		f.face_wear[0] = 300
		f.face_bleed[0] = 420
		await _wait(2)
		var said: Array[String] = [map._head_label.text, map._face_labels[0].text, map._face_labels[1].text]
		ok = ok and map.visible and said == (["BLEEDING: nose", "Nose 42%", "Mouth ok"] as Array[String])
		f.face_wear[1] = 200
		f.face_bleed[1] = 90
		map.update(f, true, true)
		said.append(map._head_label.text)
		ok = ok and said[3] == "CORNER: stopping the nose and mouth"
		f.face_bleed[0] = 0
		f.face_bleed[1] = 0
		await _wait(2)
		said.append_array([map._head_label.text, map._face_labels[0].text])
		ok = ok and said[4] == "BLEEDING: stopped" and said[5] == "Nose stopped"
		await _fresh()
		await _wait(2)
		_check(ok and not map.visible, "P%d: the face map shows the nose and mouth, and is gone in a new fight %s" % [i + 1, said])


## Nose and mouth: from their own places, by how bad they are, from the shots that really landed.
func _nose_and_mouth(blood: Blood) -> void:
	for i: int in 2:
		for w: int in FaceBlood.COUNT:
			var got: Array[int] = []
			var above: int = 0
			for sev: int in [160, 500, 950]:
				await _fresh()
				scene.sim.fighter(i).face_bleed[w] = sev
				scene.sim.fighter(i).face_wear[w] = sev
				await _wait(60 * 14)
				var skin: SkinBlood = blood._skin[i]
				above += _painted(skin, -0.018, 0.09) if w == 0 else _painted(skin, -0.044, 0.09)
				got.append(_painted(skin, -0.09, -0.02))
			var at: Vector3 = (blood._skin[i] as SkinBlood).to_world("head", Vector3.ZERO).direction_to(blood.cut_position(i, Blood.FACE_AT + w))
			_check(above == 0 and got[0] > 0 and got[0] < got[1] and got[1] < got[2] and at.dot(-scene._rigs[i].global_transform.basis.z) > 0.7,
				"P%d %s: runs down from there and nowhere above it, more when it is worse %s" % [i + 1, FaceBlood.NAMES[w], got])
	# Soft shots don't do it; hard clean ones do, and it stays.
	await _fresh()
	for t: Array in [[FI.LEAD, false], [FI.REAR, true]]:
		var f: Object = scene.sim.fighter(1)
		for k: int in 4:
			scene.sim.fighter(0).pos_y = 430
			f.pos_y = -430
			f.hp_head = 1000
			scene.p1_override = t[0]
			await _wait(3)
			scene.p1_override = 0
			await _wait(70)
		var bled: bool = f.face_bleed[0] > 0
		_check(bled == t[1], "four clean %s to the face: nose %s (%d)" % ["crosses" if t[1] else "jabs", "bleeds" if bled else "is fine", f.face_bleed[0]])
	await _wait(240)
	_check(scene._rigs[1]._head_mat.next_pass != null and _painted(blood._skin[1], -0.09, -0.02) > 0, "and it is still on him seconds later")


## The furthest any trickle is off the skin it runs on (m), as that body part is placed right now.
func _off_skin(i: int) -> float:
	var skin: SkinBlood = scene._blood._skin[i]
	skin.track(scene._rigs[i])
	var worst: float = 0.0
	for t in skin.trickles:
		worst = maxf(worst, absf(skin.outside(t.part, skin.to_world(t.part, t.p))))
	return worst


func _init() -> void:
	scene = (load("res://world/DebugArena.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	await _wait(3)
	var blood: Blood = scene._blood

	# ---- each cut on its own, both fighters
	for i: int in 2:
		var ok: bool = true
		var why: String = ""
		for s: int in Cuts.COUNT:
			await _fresh()
			var sev: Array = [0, 0, 0, 0]
			sev[s] = 700
			_cut(i, sev)
			await _wait(330) # set by hand (no "cut" event), so the first trickle takes a few seconds
			var skin: SkinBlood = blood._skin[i]
			var rig: Node3D = scene._rigs[i]
			var local: Vector3 = rig.head_node().global_transform.affine_inverse() * blood.cut_position(i, s)
			# He faces -z, so his left is -x. Which side the blood is on, from the mask itself.
			var side: Array[int] = [0, 0]
			for y: int in range(0, 152):
				for x: int in SkinBlood.MAP_W:
					if skin._data[(y * SkinBlood.MAP_W + x) * 2] > 100:
						side[0 if x < SkinBlood.MAP_W / 2 else 1] += 1
			var mine: int = side[0] if Cuts.is_left(s) else side[1]
			if (local.x < 0.0) != Cuts.is_left(s) or local.z > 0.0 or (local.y > 0.0) != Cuts.is_brow(s):
				ok = false; why = "%s is in the wrong place %s" % [Cuts.NAMES[s], local]
			elif mine < 20 or mine < (side[0] + side[1]) * 9 / 10:
				ok = false; why = "%s bled on the wrong side (left %d, right %d texels)" % [Cuts.NAMES[s], side[0], side[1]]
			elif skin.amount_at("head", skin.head_point(Blood.SPOTS[s][0], Blood.SPOTS[s][1] - 0.012)) <= 0.0 \
					and skin.coverage("head") <= 0.0:
				ok = false; why = "%s doesn't bleed" % Cuts.NAMES[s]
			if (blood._skin[1 - i] as SkinBlood).painted:
				ok = false; why = "the other fighter got P%d's blood" % (i + 1)
		_check(ok, "P%d: each cut alone bleeds from its place, on its side %s" % [i + 1, why])

	await _nose_and_mouth(blood)
	await _on_the_hud()

	# ---- severity: light, medium, bad (same time, same place)
	var cover: Array[float] = []
	var torso: Array[float] = []
	for sev: int in [180, 500, 950]:
		await _fresh()
		_cut(1, [0, sev, 0, 0])
		await _wait(60 * 25)
		cover.append((blood._skin[1] as SkinBlood).coverage("head"))
		torso.append((blood._skin[1] as SkinBlood).coverage("chest"))
	_check(cover[0] > 0.0 and cover[0] < cover[1] and cover[1] < cover[2], "worse cuts put more blood on the face %s" % [cover])
	_check(torso[0] < torso[2] and torso[2] > 0.0, "only the worse ones reach the torso %s" % [torso])

	# ---- all four at once: still a face under it
	await _fresh()
	_cut(1, [900, 900, 900, 900])
	await _wait(60 * 60)
	var most: float = (blood._skin[1] as SkinBlood).coverage("head")
	_check(most > 0.04 and most < 0.35, "a minute with four terrible cuts covers %.0f%% of the head" % (most * 100.0))
	_check((blood._skin[1] as SkinBlood).coverage("neck") > 0.0 and (blood._skin[1] as SkinBlood).coverage("chest") > 0.0,
		"it runs down the neck and onto the chest")

	# ---- presentation only: a minute of bleeding leaves the fight's checksum alone
	scene.paused = true
	var sum: int = scene.sim.state.checksum()
	blood.set_process(false)
	for k: int in 600:
		blood.paused = false
		blood._process(1.0 / 60.0)
	blood.on_event({"type": "hit", "zone": 0, "damage": 150, "defender": 1, "attacker": 0})
	blood.on_event({"type": "cut", "fighter": 1, "spot": 2, "severity": 900})
	_check(scene.sim.state.checksum() == sum, "bleeding never changes the fight")
	blood.set_process(true)
	scene.paused = false

	# ---- a real CPU vs CPU fight, both of them cut: on the skin all the way, within its limits
	await _fresh()
	scene.p1_override = -1
	scene.p2_override = -1
	scene.p1_cpu = true
	scene.ai_mode = 2
	scene.ai_level = 3
	scene._ai.level = 3
	scene._ai1.level = 3
	_cut(0, [600, 300, 700, 900])
	_cut(1, [900, 700, 300, 600])
	var off: float = 0.0
	var trickles: int = 0
	var drops: int = 0
	var usec: int = 0
	var frames: int = 0
	var nodes: int = blood.get_child_count()
	for k: int in 60 * 60:
		await process_frame
		if scene.sim.state.winner != -1:
			break
		frames += 1
		var t0: int = Time.get_ticks_usec()
		blood._process(0.0) # what one frame costs (no time passes in it)
		usec += Time.get_ticks_usec() - t0
		for i: int in 2:
			off = maxf(off, _off_skin(i))
			trickles = maxi(trickles, (blood._skin[i] as SkinBlood).trickles.size())
		drops = maxi(drops, blood._drops.size())
	_check(frames > 300 and off < 0.0015, "%d fight frames: blood never leaves the skin (worst %.2f mm)" % [frames, off * 1000.0])
	_check(trickles <= SkinBlood.MAX_TRICKLES and drops <= Blood.MAX_DROPS and blood._pools.size() <= Blood.MAX_POOLS
		and blood.get_child_count() == nodes, "caps hold, no nodes spawned (%d trickles, %d drops, %d pools)" % [trickles, drops, blood._pools.size()])
	var ms: float = float(usec) / float(maxi(1, frames)) / 1000.0
	_check(ms < 2.0, "cost: %.2f ms a frame for both fighters" % ms)

	# ---- knocked down: the blood goes with the ragdoll and runs toward the canvas from there
	await _fresh()
	_cut(1, [900, 900, 900, 900])
	await _wait(120)
	scene.sim.fighter(0).pos_y = 430
	scene.sim.fighter(1).pos_y = -430
	scene.sim.fighter(1).hp_head = 5
	scene.p1_override = FI.REAR
	await _wait(3)
	scene.p1_override = 0
	off = 0.0
	var down_frames: int = 0
	var uphill: int = 0
	var moved: int = 0
	var last: Dictionary = {}
	for k: int in 200:
		await process_frame
		if not scene._rigs[1].is_ragdolled():
			continue
		down_frames += 1
		off = maxf(off, _off_skin(1))
		var skin: SkinBlood = blood._skin[1]
		var now: Dictionary = {}
		for t in skin.trickles:
			now[t] = [t.part, t.p]
			if last.has(t) and last[t][0] == t.part and skin.world_normal(t.part, t.p).y > -0.4:
				moved += 1
				if skin.to_world(t.part, t.p).y > skin.to_world(t.part, last[t][1]).y + 0.0003:
					uphill += 1
		last = now
	_check(down_frames > 60 and off < 0.0015, "on the ragdoll too (%d frames, worst %.2f mm)" % [down_frames, off * 1000.0])
	_check(moved > 50 and uphill * 20 <= moved, "lying down it runs downhill (%d of %d steps went up)" % [uphill, moved])

	# ---- the corner: one cut closes, one stays open, the towel cleans him up
	await _fresh()
	_cut(0, [0, 440, 0, 900])
	await _wait(60 * 20)
	var before: float = (blood._skin[0] as SkinBlood).coverage("head")
	scene.sim.state.round_frames_left = 1
	await _wait(4)
	var walked: float = (blood._skin[0] as SkinBlood).coverage("head")
	while scene.sim.state.break_walk > 0:
		walked = maxf(walked, (blood._skin[0] as SkinBlood).coverage("head"))
		await process_frame
	_check(walked >= before * 0.9, "nobody wipes him down before he is in his corner")
	while scene.sim.state.break_frames_left > 1:
		await process_frame
	var f: Object = scene.sim.fighter(0)
	_check(before > 0.0 and (blood._skin[0] as SkinBlood).coverage("head") < before * 0.35,
		"the towel takes most of it off (%.3f -> %.3f)" % [before, (blood._skin[0] as SkinBlood).coverage("head")])
	_check(f.cut_sev[Cuts.RIGHT_BROW] > 0 and f.cut_taped[Cuts.RIGHT_BROW] == 1, "the deep cut is better, not gone")
	# Next round: a closed cut is dry, an open one still bleeds.
	await _wait(5)
	f.cut_sev[Cuts.LEFT_BROW] = 0
	var skin0: SkinBlood = blood._skin[0]
	skin0.trickles.clear()
	var from: Array[int] = [0, 0, 0, 0, 0, 0]
	for k: int in 60 * 12:
		await process_frame
		for t in skin0.trickles:
			if t.spot >= 0:
				from[t.spot] += 1
	_check(from[Cuts.LEFT_BROW] == 0 and from[Cuts.RIGHT_BROW] > 0, "a closed cut stays dry, an open one bleeds on")

	# ---- a new fight starts clean
	await _fresh()
	var clean: bool = blood._pools.is_empty() and blood._drops.is_empty()
	for i: int in 2:
		clean = clean and (blood._skin[i] as SkinBlood).coverage("head") == 0.0 and (blood._skin[i] as SkinBlood).trickles.is_empty() \
			and scene._rigs[i]._head_mat.next_pass == null and scene._rigs[i]._skin_mat.next_pass == null
	_check(clean, "a new fight starts clean")
	print("%d / %d blood checks passed" % [passed, total])
	quit(0 if passed == total else 1)
