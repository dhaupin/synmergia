## TestReceipts -- the in-process half of the vacuous-pass guard.
##
## A run that asserted nothing has NOT passed: it has failed to run. A parse
## error in a game file once killed `_run` before the first check, the process
## exited 0, and the runner reported PASS in 7 s.
##
## Two halves, one rule:
##   - this helper, for a test that finishes by hand;
##   - `scripts/vacuous_check.sh`, for the runner (it reads the log, because a
##     crashed process cannot call anything).
## `test_vacuous_guard` proves both, and the runner and this file must agree.
extends RefCounted
class_name TestReceipts

const VACUOUS_EXIT: int = 2


## True when a run made no assertion at all.
static func is_vacuous(passes: int, fails: int) -> bool:
	return passes + fails == 0


## Finish a hand-rolled test. A vacuous run prints VACUOUS, names itself, and
## exits 2 (distinct from a failing assertion's 1, so a log reader can tell
## "nothing ran" from "something failed").
static func finish(passes: int, fails: int, label: String) -> void:
	if is_vacuous(passes, fails):
		print("VACUOUS: %s ran zero checks" % label)
		print("--- %s: VACUOUS (no assertion ran) ---" % label)
		_quit(VACUOUS_EXIT)
		return
	print("--- %s: %d passed, %d failed ---" % [label, passes, fails])
	_quit(0 if fails == 0 else 1)


## Quit from a static helper: the running SceneTree is the loop, and a static
## function cannot reach an instance `quit()`. Guarded so a helper can also be
## called from a non-SceneTree host (a unit test) without crashing.
static func _quit(code: int) -> void:
	var loop := Engine.get_main_loop()
	if loop is SceneTree:
		(loop as SceneTree).quit(code)
