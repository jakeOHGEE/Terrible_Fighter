## His legs in a fall bend the way legs do: every knee stays on its hinge and never goes past straight, hips stop
## where hips stop, kneecaps don't roll out behind him, the hip joint sits in the hip, the legs aren't held out like planks.
## Falls: straight shots, hooks, kicks, to the body, caught in the middle of a kick, on the fence, light and heavy.
## Run: godot --headless --fixed-fps 60 --path . -s res://test/check_ragdoll_legs.gd
## Measured on the bodies themselves, every physics step (LEGS_SHOW=1 prints every fall).
extends SceneTree

const FightInput := preload("res://sim/FightInput.gd")
const SimRng := preload("res://sim/SimRng.gd")
const LEAD_HEAD: int = FightInput.KICK_LEAD | FightInput.MOD_HOOK
const REAR_HEAD: int = FightInput.KICK_REAR | FightInput.MOD_HOOK
const LET_GO: int = 25          # physics steps before the hips are judged: a leg caught mid-kick starts out past them
## [what drops him, his own strike, metres apart x 1000, where he stands, weight, who goes down, steps he starts first]
const FALLS: Dictionary = {
	"cross": [FightInput.REAR, 0, 760, 420, 1, 1, 0],
	"lead hook, heavy": [FightInput.LEAD | FightInput.MOD_HOOK, 0, 760, 420, 2, 1, 0],
	"rear hook on player 1": [FightInput.REAR | FightInput.MOD_HOOK, 0, 760, 420, 1, 0, 0],
	"rear hook on the fence": [FightInput.REAR | FightInput.MOD_HOOK, 0, 760, 3300, 1, 1, 0],
	"head kick, light": [REAR_HEAD, 0, 1000, 420, 0, 1, 0],
	"lead head kick": [LEAD_HEAD, 0, 1000, 420, 1, 1, 0],
	"body cross": [FightInput.REAR | FightInput.MOD_BODY, 0, 760, 420, 1, 1, 0],
	"body kick": [FightInput.KICK_REAR | FightInput.MOD_BODY, 0, 1000, 420, 1, 1, 0],
	"high teep": [FightInput.HIGH_TEEP_CHORD, 0, 1000, 420, 1, 1, 0],
	"cross, caught in a leg kick": [FightInput.REAR, FightInput.KICK_REAR, 850, 425, 1, 1, 2],
	"cross, caught in a body kick": [FightInput.REAR, FightInput.KICK_REAR | FightInput.MOD_BODY, 850, 425, 1, 1, 6],
	"body cross, caught in a head kick": [FightInput.REAR | FightInput.MOD_BODY, REAR_HEAD, 850, 425, 1, 1, 6],
	"body cross, caught in a lead head kick": [FightInput.REAR | FightInput.MOD_BODY, LEAD_HEAD, 850, 425, 1, 1, 4],
	"cross, caught in a lead body kick": [FightInput.REAR, FightInput.KICK_LEAD | FightInput.MOD_BODY, 850, 425, 1, 1, 4],
	"body cross, caught in a head kick on the fence": [FightInput.REAR | FightInput.MOD_BODY, REAR_HEAD, 850, 3200, 1, 1, 6],
}

var scene: Node
var rig: Node3D
var fails: int = 0
var checks: int = 0
var worst: Dictionary = {}
var worst_at: Dictionary = {}


func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		fails += 1
	print("  %s  %s" % ["PASS" if ok else "FAIL", what])


func _steps(k: int) -> void:
	for i: int in k:
		await physics_frame


func _note(what: String, v: float, fall: String) -> void:
	if v > float(worst.get(what, -INF)):
		worst[what] = v
		worst_at[what] = fall


func _drop(f: Array) -> bool:
	var down: int = f[5]
	var over: Array = ["p1_override", "p2_override"]
	for hp: int in [15, 1]:
		scene._set_weight(down, f[4])
		scene._restart()
		await _steps(4)
		var s: Variant = scene.sim
		s.state.rng_state = SimRng.next(7924)
		rig = scene._rigs[down]
		var from: int = -1 if down == 1 else 1
		for i: int in 2:
			s.fighter(i).pos_x = 0
			s.fighter(i).pos_y = int(f[3]) * from - (int(f[2]) * from if i != down else 0)
		scene._snap_fighters()
		await _steps(12)
		s.fighter(down).hp_head = hp
		s.fighter(down).hp_body = hp
		if int(f[1]) != 0:
			scene.set(over[down], f[1])
			await _steps(1)
			scene.set(over[down], 0)
			await _steps(int(f[6]))
		scene.set(over[1 - down], f[0])
		await _steps(1)
		scene.set(over[1 - down], 0)
		for i: int in 60:
			if rig.is_ragdolled() and not rig._kneel_rag:
				return true
			await physics_frame
	return false


func _watch(fall: String) -> void:
	var axes: Dictionary = {}
	for h: Array in rig._hinges:
		axes[h[0]] = (h[2] as HingeJoint3D).get_meta("axis_local")
	for side: String in ["lead", "rear"]:
		var at: Vector3 = rig._rag_anchor[["pelvis", side + "_thigh"]][1]
		_note("joint", Vector2(at.x, at.z).length() * 100.0, fall)
	var stiff: int = 0
	var seen: int = 0
	var t: int = 0
	while rig.is_ragdolled() and not rig._getup_active and t < 130:
		var pelvis: Basis = (rig._rag_bodies["pelvis"] as Node3D).global_transform.basis.orthonormalized()
		for side: String in ["lead", "rear"]:
			var k: float = -1.0 if side == "lead" else 1.0
			var thigh: Basis = (rig._rag_bodies[side + "_thigh"] as Node3D).global_transform.basis.orthonormalized()
			var shin: Vector3 = (rig._rag_bodies[side + "_shin"] as Node3D).global_transform.basis.y.normalized()
			var axis: Vector3 = (thigh * (axes[side + "_thigh"] as Vector3)).normalized()
			var bend: float = rad_to_deg(atan2(thigh.y.cross(shin).dot(axis), thigh.y.dot(shin)))
			_note("past straight", -bend, fall)
			_note("folded", bend, fall)
			_note("sideways", absf(rad_to_deg(asin(clampf(shin.dot(axis), -1.0, 1.0)))), fall)
			_note("knee gap", rig.joint_gap(side + "_thigh", side + "_shin") * 100.0, fall)
			if t < LET_GO:
				continue
			var d: Vector3 = (pelvis.inverse() * thigh.y).normalized()
			_note("spread", rad_to_deg(asin(clampf(d.x * k, -1.0, 1.0))), fall)
			_note("crossed", rad_to_deg(asin(clampf(-d.x * k, -1.0, 1.0))), fall)
			if absf(d.x) < 0.8:
				_note("behind", rad_to_deg(atan2(d.z, -d.y)) if d.y < 0.3 else -90.0, fall)
			# Which way the kneecap points, with the thigh swung there from the middle of the hip's range.
			var rest: Basis = Basis(Vector3.RIGHT, 0.95) * Basis(Vector3.RIGHT, PI)
			var a: Vector3 = (Basis(Quaternion(rest.y, d)) * rest).inverse() * (pelvis.inverse() * axis)
			var out: float = rad_to_deg(atan2(a.z * k, -a.x))
			_note("kneecap out", out, fall)
			_note("kneecap in", -out, fall)
			if t > 45 and t < 100:
				seen += 1
				if bend < 12.0:
					stiff += 1
		await physics_frame
		t += 1
	_note("stiff", 100.0 * float(stiff) / maxf(1.0, float(seen)), fall)
	worst["stiff all"] = float(worst.get("stiff all", 0.0)) + 100.0 * float(stiff) / maxf(1.0, float(seen)) / float(FALLS.size())


func _limit(what: String, most: float, words: String) -> void:
	_check(float(worst.get(what, INF)) <= most, "%s: %.1f at most (%s), limit %.0f" % [words, float(worst.get(what, INF)), worst_at.get(what, "-"), most])


func _init() -> void:
	scene = (load("res://world/DebugArena.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	await _steps(4)
	scene.ai_mode = 0
	for fall: String in FALLS:
		if await _drop(FALLS[fall]):
			await _watch(fall)
		else:
			_check(false, "%s: he didn't go down" % fall)
	_limit("joint", 3.0, "the hip joint sits at the top of the thigh (cm off its axis)")
	_limit("past straight", 4.0, "a knee never bends past straight (degrees)")
	_limit("folded", 145.0, "nor folds further than a knee can (degrees)")
	_limit("sideways", 12.0, "nor sideways off its hinge (degrees)")
	_limit("knee gap", 4.0, "and stays together (cm)")
	_limit("spread", 66.0, "legs spread (degrees out from under him)")
	_limit("crossed", 50.0, "legs cross (degrees)")
	_limit("behind", 30.0, "a thigh behind him (degrees)")
	_limit("kneecap out", 62.0, "kneecaps turned out (degrees)")
	_limit("kneecap in", 45.0, "kneecaps turned in (degrees)")
	_check(float(worst["stiff all"]) <= 27.0, "his legs give as he goes over, they aren't held out straight (%.0f%% of the time, limit 27)" % float(worst["stiff all"]))
	print("%d / %d ragdoll leg checks passed" % [checks - fails, checks])
	quit(1 if fails > 0 else 0)