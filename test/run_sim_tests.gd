## Standalone test runner (no GUT needed). From the project folder:
##   godot --headless --path . -s res://test/run_sim_tests.gd
## Exit code 0 = all passed, 1 = failures. Run before every commit.
extends SceneTree

const SimScenarios := preload("res://test/SimScenarios.gd")


func _init() -> void:
	var failed: int = 0
	var runner: RefCounted = SimScenarios.new()
	var names: Array[String] = SimScenarios.all_tests()
	# SIM_PART=k/n runs every n-th test from k (0..n-1), to spread them over several processes.
	var part: PackedStringArray = OS.get_environment("SIM_PART").split("/")
	if part.size() == 2:
		var mine: Array[String] = []
		for i: int in names.size():
			if i % int(part[1]) == int(part[0]):
				mine.append(names[i])
		names = mine
	for n: String in names:
		var err: String = runner.call(n)
		if err == "":
			print("  PASS  ", n)
		else:
			failed += 1
			print("  FAIL  ", n, "  ->  ", err)
	print("")
	print("%d / %d sim tests passed" % [names.size() - failed, names.size()])
	quit(1 if failed > 0 else 0)
