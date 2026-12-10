## FIXTURE, not a test: a run that asserts nothing, prints nothing, and exits
## 0 -- the shape that reported PASS for 7 s after a parse error killed a real
## test's `_run`. `scripts/godot_test_runner.sh` must report this as FAILED.
##
## Run it directly: sh scripts/godot_test_runner.sh fixtures/vacuous_silent
extends SceneTree


func _initialize() -> void:
	quit(0)
