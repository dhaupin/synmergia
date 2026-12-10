## probe_abort_fixture -- the crash gate's SPECIMEN, not a test of the game.
##
## It prints one verdict and exits 0, which is what a test looks like after its
## body aborted: one leg ran, the statement the run was in raised a SCRIPT
## ERROR, and the process still exited 0 with no footer ever printed. That shape
## once read as PASS in `scripts/godot_test_runner.sh` (a lane's run hit
## "Invalid type in function '_surface_scripts' ... previously freed" and the
## runner printed `1 passed, 0 failed`).
##
## Run plain, it is an honest one-leg pass. With SYN_ABORT_FIXTURE=1 it raises a
## real engine error between its verdict and its exit. `test_crash_gate` drives
## it through the REAL runner both ways, so the verdict rule is proven on a live
## exit code and not only on a hand-written log.
##
## Pinned in [untriaged]: it is a specimen, and a set that ran it would be
## asserting that the runner can see a crash, not that the game works.
extends SceneTree


func _initialize() -> void:
	print("PASS: the abort fixture ran its only leg")
	if OS.get_environment("SYN_ABORT_FIXTURE") == "1":
		_boom()
	quit(0)


## A null call: the engine prints SCRIPT ERROR, aborts this function, and the
## caller carries on to its `quit(0)` -- exactly the defect's exit code.
func _boom() -> void:
	var nothing: Variant = null
	nothing.anything_at_all()
