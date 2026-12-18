## Standalone test runner (no GUT needed). From the project folder:
##   godot --headless --path . -s res://test/run_sim_tests.gd
## Exit code 0 = all passed, 1 = failures. Run before every commit.
extends SceneTree

const SimScenarios := preload("res://test/SimScenarios.gd")


func _init() -> void:
	var failed: int = 0
	var runner: RefCounted = SimScenarios.new()
	var names: Array[String] = SimScenarios.all_tests()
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
