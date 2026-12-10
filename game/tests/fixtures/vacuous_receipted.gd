## FIXTURE, not a test: the control for `fixtures/vacuous_silent`. It asserts
## nothing either, but it STATES a verdict, which is all the runner demands --
## so the runner must report PASS. Together the two fixtures prove the rule is
## about a missing verdict, not about a missing assertion helper.
##
## Run it directly: sh scripts/godot_test_runner.sh fixtures/vacuous_receipted
extends SceneTree


func _initialize() -> void:
	print("PASS: fixture receipt")
	quit(0)
