extends SceneTree
## Phase 4 stamina look (run: godot --headless --fixed-fps 60 --path . -s res://test/check_breathing.gd):
## heavy breathing starts when the tank empties, lasts until it is back to about half, and its
## pace never speeds up while he recovers; a stagger makes him stumble (sway + scrambling steps),
## longer and bigger the worse it is.
const FightInput := preload("res://sim/FightInput.gd")
const Cfg := preload("res://sim/FightConfig.gd")
var scene: Node
var passed: int = 0
var total: int = 0


func frames(k: int) -> void:
	for i in k:
		await process_frame


func check(ok: bool, name: String, detail: String) -> void:
	total += 1
	if ok:
		passed += 1
		print("  PASS  ", name, "  ", detail)
	else:
		print("  FAIL  ", name, "  ", detail)


func _init() -> void:
	scene = (load("res://world/DebugArena.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	await frames(2)
	scene.set("ai_mode", 0) # idle CPU
	scene.call("_restart")
	await frames(3)
	var sim = scene.get("sim")
	var rig = scene.get("_rigs")[1]
	var f = sim.fighter(1)
	sim.fighter(0).pos_x = 0; sim.fighter(0).pos_y = 1500
	f.pos_x = 0; f.pos_y = -1500
	scene.call("_snap_fighters")
	await frames(5)

	# ---- breathing: empty the tank, then watch him recover to full.
	f.stamina = 0
	f.exhausted = Cfg.EXHAUSTED_FRAMES
	f.stamina_delay = Cfg.STAMINA_DELAY_EXHAUSTED
	var started := false
	var share_when_cleared := -1.0
	var rate_rises_recovering := 0
	var max_rate := 0.0
	var prev_rate: float = rig._breath_rate
	var prev_stam: int = f.stamina
	var phase_jump := 0.0
	var prev_phase: float = rig._breath_phase
	for k in 60 * 12:
		await frames(1)
		var share: float = float(f.stamina) / float(f.max_stamina)
		if rig._breath_w > 0.3:
			started = true
		if started and share_when_cleared < 0.0 and not rig._winded:
			share_when_cleared = share
		if f.stamina > prev_stam and rig._breath_rate > prev_rate + 0.0001:
			rate_rises_recovering += 1
		max_rate = maxf(max_rate, rig._breath_rate)
		var dp: float = fposmod(rig._breath_phase - prev_phase, TAU)
		phase_jump = maxf(phase_jump, dp)
		prev_rate = rig._breath_rate
		prev_stam = f.stamina
		prev_phase = rig._breath_phase
	check(started, "heavy breathing starts when the tank empties", "weight reached > 0.3: %s" % started)
	check(share_when_cleared >= 0.45 and share_when_cleared <= 0.6, "lasts until about half a tank",
		"cleared at %.0f%% of the tank" % (share_when_cleared * 100.0))
	check(rate_rises_recovering == 0, "pace never speeds up while recovering",
		"%d frames sped up while stamina rose (max pace %.2f rad/s)" % [rate_rises_recovering, max_rate])
	# One frame at 60 fps should move the breath clock by its rate / 60 at most (no jumps).
	check(phase_jump <= rig.BREATH_RATE_MAX / 60.0 * 1.5 + 0.001, "breath clock has no jumps",
		"largest step %.3f rad" % phase_jump)

	# ---- stagger stumble: a small and a big stagger.
	var durs: Array[float] = []
	for eff in [400, 1000]:
		rig.on_stagger(eff, eff >= Cfg.BALANCE_SAVE)
		durs.append(rig._stag_t)
		await frames(2)
	check(durs[1] > durs[0] and durs[0] > 0.0, "worse stagger stumbles longer",
		"%.2f s vs %.2f s" % [durs[1], durs[0]])
	# In a real exchange: hit him with a hook into a stagger and count his steps while it lasts.
	f.stamina = f.max_stamina
	sim.fighter(0).pos_x = 0; sim.fighter(0).pos_y = 420
	f.pos_x = 0; f.pos_y = -420
	scene.call("_snap_fighters")
	await frames(30)
	var steps := 0
	var max_lift := 0.0
	var staggered := false
	var stam_before: int = f.stamina
	var stam_min: int = f.stamina
	scene.set("p1_override", FightInput.REAR | FightInput.MOD_HOOK)
	await frames(1)
	scene.set("p1_override", 0)
	var was_stepping := {"lead": false, "rear": false}
	for k in 90:
		await frames(1)
		stam_min = mini(stam_min, f.stamina)
		if rig._stag_t > 0.0:
			staggered = true
			for side in ["lead", "rear"]:
				var ft: Dictionary = rig._feet[side]
				var stepping: bool = float(ft["t"]) >= 0.0
				if stepping and not was_stepping[side]:
					steps += 1
					max_lift = maxf(max_lift, float(ft.get("lift", 1.0)))
				was_stepping[side] = stepping
	check(staggered, "a clean rear hook staggers and starts the stumble", "stumbled: %s" % staggered)
	check(steps >= 1 and max_lift > 1.2, "feet scramble during the stumble",
		"%d steps, highest lift x%.1f" % [steps, max_lift])
	check(stam_min < stam_before, "the stagger cost stamina", "%d -> lowest %d" % [stam_before, stam_min])
	print("")
	print("%d / %d breathing/stumble checks passed" % [passed, total])
	quit(0 if passed == total else 1)
