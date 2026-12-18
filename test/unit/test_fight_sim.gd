## GUT wrapper around the shared sim scenarios. Run from the GUT panel (directory res://test/unit).
extends GutTest

const SimScenarios := preload("res://test/SimScenarios.gd")


func test_all_sim_scenarios() -> void:
	var runner: RefCounted = SimScenarios.new()
	for n: String in SimScenarios.all_tests():
		var err: String = runner.call(n)
		assert_eq(err, "", n)
