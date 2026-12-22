extends SceneTree
## The fighter's skin (world/FighterMesh.gd on world/HumanBody.gd): well formed, nothing tears or balloons in a
## CPU-vs-CPU fight or on the ragdoll, limbs stay joined to the trunk, feet stand on the canvas, all weight classes.
## It works out where the skin really is (the same sums the graphics card does), not where the bones are.
## Run: godot --headless --fixed-fps 60 --path . -s res://test/check_fighter_mesh.gd
const FI := preload("res://sim/FightInput.gd")
const DummyAI := preload("res://sim/DummyAI.gd")
const HumanBody := preload("res://world/HumanBody.gd")
const FighterMesh := preload("res://world/FighterMesh.gd")
const FrameEye := preload("res://test/FrameEye.gd")

const MAX_TRIANGLES: int = 18000     # one fighter without gloves
const MAX_STRETCH: float = 2.7       # times its length at rest, any edge of the skin over 1 cm (the plain tubes before this: 2.0)
const MAX_CLOTH: float = 4.2         # the same for the shorts: loose cloth, a high kick or a knee on the canvas pulls it at the crotch
const MAX_GAP: float = 0.001        # m: where two pieces join, they stay together
const MAX_SOLE_OFF: float = 0.03     # m: lowest point of the standing foot, above or below the canvas
const MAX_UNDER: float = 0.05        # m: down or getting up, the skin goes no further under the canvas than the rig's own parts plus this

var scene: Node
var passed: int = 0
var total: int = 0
var edges: Array = []                # per surface: sampled [a, b, rest length]
var surfs: Array = []                # per surface: [vertices, bones, weights]
var worst: Dictionary = {"fight": 0.0, "down": 0.0, "fight cloth": 0.0, "down cloth": 0.0}
var worst_at: Dictionary = {"fight": "", "down": ""}
var joins: Array = []                # [surface, a, b]: two points in the same place at rest
var gap_max: float = 0.0
var under: float = 0.0


func _check(ok: bool, what: String) -> void:
	total += 1
	passed += 1 if ok else 0
	print("  %s  %s" % ["PASS" if ok else "FAIL", what])


func _wait(n: int) -> void:
	for i in n:
		await process_frame


## Where every bone takes the skin right now, in the world.
func _palette(hb: HumanBody) -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	var skin: Skin = hb.mesh_instance.skin
	for b: int in skin.get_bind_count():
		out.append(hb.skeleton.global_transform * hb.skeleton.get_bone_global_pose(skin.get_bind_bone(b)) * skin.get_bind_pose(b))
	return out


func _at(pal: Array[Transform3D], s: Array, i: int) -> Vector3:
	var p: Vector3 = Vector3.ZERO
	for k: int in 4:
		var w: float = s[2][i * 4 + k]
		if w > 0.0:
			p += (pal[s[1][i * 4 + k]] * (s[0][i] as Vector3)) * w
	return p


func _measure(rig: Node3D, kind: String) -> void:
	var pal: Array[Transform3D] = _palette(rig._human)
	var low: float = 0.0
	for k: int in surfs.size():
		for e: Array in edges[k]:
			var a: Vector3 = _at(pal, surfs[k], e[0])
			var longer: float = a.distance_to(_at(pal, surfs[k], e[1])) / float(e[2])
			var what: String = kind + (" cloth" if k == 1 else "")
			if longer > float(worst[what]):
				worst[what] = longer
				worst_at[what] = "surface %d at rest %s" % [k, (surfs[k][0][e[0]] as Vector3).snapped(Vector3.ONE * 0.01)]
			low = minf(low, a.y)
	for j: Array in joins:
		gap_max = maxf(gap_max, _at(pal, surfs[j[0]], j[1]).distance_to(_at(pal, surfs[j[0]], j[2])))
	if kind == "down":
		var rig_low: float = 0.0
		for part: String in HumanBody.SURFACE: # the rig's own capsules (the get-up puts a foot through the canvas)
			var node: MeshInstance3D = rig.part_node(part)
			var cm: CapsuleMesh = node.mesh
			var xf: Transform3D = node.global_transform
			rig_low = minf(rig_low, xf.origin.y - absf(xf.basis.y.y) * (cm.height * 0.5 - cm.radius) - cm.radius)
		under = minf(under, low - rig_low)


func _init() -> void:
	scene = (load("res://world/DebugArena.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	await _wait(3)
	scene.ai_mode = 0
	scene._restart()
	await _wait(20)
	var hb: HumanBody = scene._rigs[1]._human
	var mesh: ArrayMesh = hb.mesh_instance.mesh

	# ---- well formed
	var ok: bool = true
	var tris: int = 0
	for m: ArrayMesh in [mesh, hb.head_instance.mesh]:
		for k: int in m.get_surface_count():
			var a: Array = m.surface_get_arrays(k)
			var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
			var n: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
			var idx: PackedInt32Array = a[Mesh.ARRAY_INDEX]
			tris += idx.size() / 3
			for i: int in v.size():
				ok = ok and v[i].is_finite() and absf(n[i].length() - 1.0) < 0.02
			if m != mesh:
				continue
			var w: PackedFloat32Array = a[Mesh.ARRAY_WEIGHTS]
			for i: int in v.size():
				ok = ok and absf(w[i * 4] + w[i * 4 + 1] + w[i * 4 + 2] + w[i * 4 + 3] - 1.0) < 0.01
			surfs.append([v, a[Mesh.ARRAY_BONES], w])
			var seen: Dictionary = {}
			for i: int in v.size():
				var key: Vector3i = Vector3i((v[i] * 20000.0).round())
				if k < 2 and seen.has(key): # arms to trunk, neck to trunk, legs of the shorts to the seat
					joins.append([k, seen[key], i])
				seen[key] = i
			var some: Array = []
			for t: int in range(k, idx.size() - 1, 37): # an even spread of edges, all over him
				var j: int = t if t % 3 != 2 else t - 1
				var d: float = v[idx[j]].distance_to(v[idx[j + 1]])
				if d > 0.01:
					some.append([idx[j], idx[j + 1], d])
			edges.append(some)
	_check(ok, "every vertex is sound, its weights add up to 1")
	_check(tris <= MAX_TRIANGLES, "%d triangles a fighter (at most %d)" % [tris, MAX_TRIANGLES])
	var a_hb: HumanBody = scene._rigs[0]._human
	_check(a_hb.mesh_instance.get_surface_override_material(0) != hb.mesh_instance.get_surface_override_material(0)
		and a_hb.mesh_instance.get_surface_override_material(0) == scene._rigs[0]._skin_mat
		and a_hb.head_instance.get_surface_override_material(0) == scene._rigs[0]._head_mat, "each fighter wears his own skin (damage and blood stay his)")
	_check(not (scene._rigs[1]._parts["head"] as Node3D).visible and hb.head_instance.is_visible_in_tree(), "the new head replaces the old one")

	# ---- his feet are on the canvas and the skin meets the gloves, in every weight class
	for k: int in 3:
		scene._rigs[1].set_weight_class(k)
		await _wait(10)
		var pal: Array[Transform3D] = _palette(hb)
		var low: float = INF
		for i: int in (surfs[2][0] as PackedVector3Array).size():
			low = minf(low, _at(pal, surfs[2], i).y)
		var gap: float = 0.0
		for side: String in ["lead", "rear"]:
			var cuff: Vector3 = ((scene._rigs[1]._parts[side + "_glove"] as Node3D).get_child(0) as Node3D).global_position
			var near: float = INF
			for i: int in (surfs[0][0] as PackedVector3Array).size():
				near = minf(near, _at(pal, surfs[0], i).distance_to(cuff))
			gap = maxf(gap, near)
		_check(absf(low) < MAX_SOLE_OFF and gap < 0.05, "weight class %d: soles %.1f cm off the canvas, wrists in the gloves (%.1f cm)" % [k, low * 100.0, gap * 100.0])
	scene._rigs[1].set_weight_class(1)

	# ---- a real fight, both of them busy
	var eye: Node = FrameEye.new()
	var count: Array[int] = [0, 0]
	eye.seen = func(_d: float) -> void:
		count[0] += 1
		if count[0] % 5 != 0:
			return
		var rig: Node3D = scene._rigs[(count[0] / 5) % 2]
		if rig._human == null:
			return
		var kind: String = "down" if rig.is_ragdolled() else "fight"
		count[1] += 1 if kind == "down" else 0
		_measure(rig, kind)
	root.add_child(eye) # after the arena: sees each frame as it is drawn
	eye.process_priority = 1000
	scene.p1_override = -1
	scene.p2_override = -1
	scene.p1_cpu = true
	scene.ai_mode = DummyAI.MODE_SPAR
	for lv: Object in [scene._ai, scene._ai1]:
		lv.level = 4
	await _wait(60 * 40)
	# ---- and knocked down, up again: punch, hook, head kick
	scene.p1_cpu = false
	scene.ai_mode = 0
	for hit: int in [FI.REAR, FI.LEAD | FI.MOD_HOOK, FI.KICK_REAR | FI.MOD_HOOK]:
		scene.p1_override = 0
		scene.p2_override = 0
		scene._restart()
		scene.sim.fighter(0).pos_y = 420
		scene.sim.fighter(1).pos_y = -420
		scene._snap_fighters()
		await _wait(10)
		scene.sim.fighter(1).hp_head = 10
		scene.p1_override = hit
		await _wait(3)
		scene.p1_override = 0
		await _wait(420)
	_check(float(worst["fight"]) < MAX_STRETCH, "40 s of fighting: the skin never tears or stretches (worst x%.1f, %s)" % [float(worst["fight"]), worst_at["fight"]])
	_check(count[1] > 40 and float(worst["down"]) < MAX_STRETCH, "going down and getting up either (%d looks, worst x%.1f, %s)" % [count[1], float(worst["down"]), worst_at["down"]])
	_check(float(worst["fight cloth"]) < MAX_CLOTH and float(worst["down cloth"]) < MAX_CLOTH, "the shorts give but don't tear (worst x%.1f fighting, x%.1f down)" % [float(worst["fight cloth"]), float(worst["down cloth"])])
	_check(joins.size() > 80 and gap_max < MAX_GAP, "shoulders, neck and shorts never come apart at the joins (%d points, worst %.2f mm)" % [joins.size(), gap_max * 1000.0])
	_check(under > -MAX_UNDER, "lying down, the skin stays with the rig (at most %.1f cm lower)" % (-under * 100.0))
	print("%d / %d fighter mesh checks passed" % [passed, total])
	quit(0 if passed == total else 1)
