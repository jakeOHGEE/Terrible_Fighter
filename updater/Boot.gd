extends Node
## Boot step (the project's main scene): picks which game data to run, then opens the arena.
##
##   1. If the last update tried never reached the arena (crashed on start-up), mark it bad and
##      go back to the last good one - or the game built into the exe.
##   2. If a newer, sealed, intact update is installed, load its pack over the built-in game.
##      Its seal and SHA-256 are checked again here, every launch.
##   3. Otherwise run the game built into the exe.
##
## The exe itself is never changed. This script must not load anything from world/ or sim/
## before the pack is loaded (that would keep the old version cached), so it only uses
## UpdateStore and reads text files.
const UpdateStore := preload("res://updater/UpdateStore.gd")
const ARENA: String = "res://world/DebugArena.tscn"

## For tests: the result of the last boot ("built-in", "update vX", "rolled back vX").
static var last_boot: String = ""
static var running_version: String = ""


func _ready() -> void:
	running_version = UpdateStore.build_version()
	last_boot = "built-in"
	if OS.has_feature("editor"):
		# Played from the Godot editor: always this project, never an update installed by the real game.
		get_tree().change_scene_to_file.call_deferred(ARENA)
		return
	var st: Dictionary = UpdateStore.load_state()
	var bad: Array = st["bad"]
	# 1. A crash before the arena last time: don't try that version again.
	if String(st["trying"]) != "":
		var failed: String = st["trying"]
		if not bad.has(failed):
			bad.append(failed)
		st["bad"] = bad
		st["trying"] = ""
		if String(st["good"]) == failed:
			st["good"] = ""
		UpdateStore.save_state(st)
		last_boot = "rolled back " + failed
	# 2. Use an installed update if it's newer than the exe and passes the checks.
	var want: String = st["good"]
	var pending: String = String(st.get("pending", ""))
	if pending != "" and not bad.has(pending) and (want == "" or UpdateStore.compare(pending, want) > 0):
		want = pending
	if want != "" and not bad.has(want) and UpdateStore.compare(want, running_version) > 0:
		var pck: String = UpdateStore.verified_pack(want)
		if pck != "" and ProjectSettings.load_resource_pack(pck, true):
			st["trying"] = want # cleared by Updater.mark_running() once the arena is up
			UpdateStore.save_state(st)
			running_version = want
			if not last_boot.begins_with("rolled back"):
				last_boot = "update " + want
	get_tree().change_scene_to_file.call_deferred(ARENA)
