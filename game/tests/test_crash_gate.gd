## test_crash_gate -- a run that dies in the middle of its body must not read
## as a pass.
##
## The defect this gate exists for: a lane's run hit
## `SCRIPT ERROR: Invalid type in function '_surface_scripts' ... previously
## freed`, printed one PASS before dying, exited 0, and
## `scripts/godot_test_runner.sh` reported `1 passed, 0 failed`. The receipt
## rule in `scripts/vacuous_check.sh` accepted the one PASS and never asked
## whether the run finished.
##
## The law now: a receipt does not survive an engine error that lands AFTER the
## last verdict when the run never reached a footer. A crash BEFORE the receipt
## is a negative-control leg asserting error handling, and a crash AFTER a
## footer is engine teardown on a run that finished -- both still pass.
##
## Two halves, one rule, as everywhere in this repo:
##   - the rule's own cases, driven through the SAME helper the runner calls;
##   - a live run of `probe_abort_fixture` through the REAL runner, once
##     crashing and once not, so the verdict is proven on an exit code.
extends SceneTree

const RUNNER: String = "scripts/godot_test_runner.sh"
const HELPER: String = "scripts/vacuous_check.sh"
const FIXTURE: String = "probe_abort_fixture"
const ENV_ABORT: String = "SYN_ABORT_FIXTURE"

var _passes: int = 0
var _fails: Array = []
var _tmp: Array = []


func _initialize() -> void:
	_run()


func _run() -> void:
	var root := _repo_root()
	_rule_cases(root)
	_runner_reports_it(root)
	_cleanup()
	print("")
	print("=== CRASH GATE: %d passed, %d failed ===" % [_passes, _fails.size()])
	quit(0 if _fails.is_empty() else 1)


func _check(label: String, ok: bool, detail: String = "") -> void:
	if ok:
		_passes += 1
		print("PASS: %s -- %s" % [label, detail])
	else:
		_fails.append(label)
		print("FAIL: %s -- %s" % [label, detail])


## The rule's cases, driven through `scripts/vacuous_check.sh` -- the exact
## program the runner shells out to for every zero exit, so a change to the
## runner's verdict path that skipped the helper would fail the live legs.
func _rule_cases(root: String) -> void:
	var helper := root.path_join(HELPER)
	var cases: Array = [
		{
			"name": "receipt then crash, no footer",
			"log": "PASS: the only leg that ran\nSCRIPT ERROR: Invalid type in function _x ... previously freed\n",
			"want": 1,
			"reason": "died after its last verdict",
		},
		{
			"name": "crash then receipt then footer (negative-control leg)",
			"log": "SCRIPT ERROR: expected refusal\nPASS: the refusal was named\n--- THING: 2 passed, 0 failed ---\n",
			"want": 0,
			"reason": "receipt",
		},
		{
			"name": "receipt then crash then footer (finished, teardown noise)",
			"log": "PASS: a leg\nSCRIPT ERROR: teardown noise\n--- THING: 3 passed, 0 failed ---\n",
			"want": 0,
			"reason": "receipt",
		},
		{
			"name": "crash and nothing else",
			"log": "SCRIPT ERROR: Parse Error: line 9\n",
			"want": 1,
			"reason": "before any check",
		},
	]
	for i in cases.size():
		var case: Dictionary = cases[i]
		var path := "/tmp/syn_crash_gate_%d.log" % i
		var f := FileAccess.open(path, FileAccess.WRITE)
		f.store_string(str(case["log"]))
		f.close()
		_tmp.append(path)
		var out: Array = []
		var code := OS.execute("sh", [helper, path, "test_case_%d" % i], out, true)
		var text := "\n".join(out)
		_check("the rule: %s -> %s" % [case["name"], "FAIL" if int(case["want"]) == 1 else "PASS"],
			code == int(case["want"]) and text.contains(str(case["reason"])),
			"exit=%d want=%d said='%s'" % [code, int(case["want"]), text.strip_edges()])


## The live half: the specimen through the real runner. A crashing run must be
## FAILED and NAMED; the same file without the crash must PASS.
func _runner_reports_it(root: String) -> void:
	var runner := root.path_join(RUNNER)
	_check("the abort specimen is shipped",
		FileAccess.file_exists(root.path_join("game").path_join("tests").path_join(FIXTURE + ".gd")),
		FIXTURE + ".gd")

	OS.set_environment(ENV_ABORT, "1")
	var out_abort: Array = []
	var code_abort := OS.execute("sh", [runner, FIXTURE, "-j", "1"], out_abort, true)
	var text_abort := "\n".join(out_abort)
	OS.set_environment(ENV_ABORT, "0")

	_check("the runner FAILS a test that crashed after its last verdict",
		code_abort != 0, "exit=%d" % code_abort)
	_check("it names the test it failed",
		text_abort.contains("FAIL " + FIXTURE), _tail(text_abort))
	_check("it says why: the run died after its last verdict",
		text_abort.contains("died after its last verdict"), _tail(text_abort))
	_check("the crash really happened in the specimen's log (not a timeout)",
		_read("/tmp/syn_" + FIXTURE + ".log").contains("SCRIPT ERROR"), "specimen log")

	var out_ok: Array = []
	var code_ok := OS.execute("sh", [runner, FIXTURE, "-j", "1"], out_ok, true)
	var text_ok := "\n".join(out_ok)
	_check("the SAME specimen passes when it does not crash",
		code_ok == 0 and text_ok.contains("PASS " + FIXTURE), "exit=%d" % code_ok)
	_check("a clean one-leg run is still not vacuous (the receipt rule kept it)",
		code_ok == 0 and not text_ok.contains("VACUOUS"), _tail(text_ok))


func _tail(text: String) -> String:
	var lines := text.split("\n")
	var start := maxi(0, lines.size() - 4)
	var out: Array = []
	for i in range(start, lines.size()):
		if str(lines[i]).strip_edges() != "":
			out.append(str(lines[i]).strip_edges())
	return " | ".join(out)


func _read(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	return f.get_as_text()


func _cleanup() -> void:
	for p in _tmp:
		DirAccess.remove_absolute(str(p))
	_tmp.clear()


func _repo_root() -> String:
	var game_dir := ProjectSettings.globalize_path("res://")
	return game_dir.trim_suffix("/").get_base_dir()
