## test_vacuous_guard -- a test that runs zero checks must not report PASS.
##
## The craft round measured the defect: a parse error in a game file killed
## `_run` before any check ran, the process exited 0, and the runner reported
## PASS in 7 s. The fix has two halves and ONE rule:
##
##   - `scripts/vacuous_check.sh` -- the runner's verdict, read off the log;
##   - `game/tests/support/test_receipts.gd` -- the in-process finish guard.
##
## This gate proves the rule's own cases, proves the runner actually applies it,
## and sweeps the registered catalog so a NEW silent test cannot ship unnoticed
## and a stale exemption cannot linger.
extends SceneTree

const RUNNER: String = "scripts/godot_test_runner.sh"
const HELPER: String = "scripts/vacuous_check.sh"
const SETS: String = "scripts/testsets.conf"

## Dialects a test may use to say it reached a verdict. The helper reads the
## same set from its own RECEIPT expression; keep the two in step (the corpus
## leg below fails if a registered test matches neither the helper's list nor
## this one's, which is how drift surfaces).
## Kept byte-identical to the helper's own RECEIPT line (a leg below compares
## them): the count dialect matters -- four shipped tests print
## "--- CRIT SYSTEM: 36 passed, 0 failed ---" and none of them says PASS.
const RECEIPT: String = "(^|[^A-Za-z])(PASS|FAIL)(ED)?([^A-Za-z]|$)|\\[OK\\]|ok=|VACUOUS|[1-9][0-9]* (passed|compiled)"
## A source that delegates its verdict to a helper has no receipt LITERAL of its
## own -- it calls one of these, and the helper prints. Both are real: a test
## that asserts through a shared _check is not silent (test_first_hour does).
const DELEGATED: String = "TestReceipts|_check\\(|_assert\\("

var _passes: int = 0
var _fails: Array = []


func _initialize() -> void:
	_run()


func _run() -> void:
	var root := _repo_root()
	_self_test(root)
	_runner_applies_it(root)
	_catalog_sweep(root)
	_shared_guard()
	print("")
	print("=== VACUOUS GUARD: %d passed, %d failed ===" % [_passes, _fails.size()])
	quit(0 if _fails.is_empty() else 1)


func _check(label: String, ok: bool, detail: String = "") -> void:
	if ok:
		_passes += 1
		print("PASS: %s -- %s" % [label, detail])
	else:
		_fails.append(label)
		print("FAIL: %s -- %s" % [label, detail])


## The repo root, from the Godot project dir (game/).
func _repo_root() -> String:
	var game_dir := ProjectSettings.globalize_path("res://")
	return game_dir.trim_suffix("/").get_base_dir()


func _read(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	return f.get_as_text()


func _run_shell(script_abs: String, args: Array) -> int:
	var full: Array = [script_abs] + args
	return OS.execute("sh", full, [], true)


## The helper's own cases: a receipt passes, silence fails, a script error
## before any check fails even for an exempt probe, an exempt probe's silence
## passes, and a negative-control leg that prints SCRIPT ERROR *and* a receipt
## still passes (it is asserting error handling).
func _self_test(root: String) -> void:
	var helper := root.path_join(HELPER)
	_check("the verdict helper is shipped and executable",
		FileAccess.file_exists(helper), helper)
	var code := _run_shell(helper, ["--self-test"])
	_check("the helper's own twenty-one cases agree with the rule", code == 0, "exit=%d" % code)


## The runner must route every zero exit through the helper, or the gate is
## theatre.
func _runner_applies_it(root: String) -> void:
	var src := _read(root.path_join(RUNNER))
	var script_src := _read(root.path_join(HELPER))
	var script_rec := ""
	for line in script_src.split("\n"):
		if line.begins_with("RECEIPT="):
			script_rec = line.trim_prefix("RECEIPT=").trim_prefix("'").trim_suffix("'")
	_check("the guard's receipt rule is the helper's own rule (no drift)",
		script_rec != "" and script_rec == RECEIPT.replace("\\\\", "\\"),
		"script='%s'" % script_rec)
	_check("the runner reads the log through the one verdict helper",
		src.contains("vacuous_check.sh") and src.contains("vacuous_out="),
		"runner=%d bytes" % src.length())
	_check("a zero exit is not treated as a verdict",
		not src.contains('then\ndur=$(( $(date +%s) - t0 ))\necho "[runner]    PASS'),
		"the PASS line sits behind the helper")
	# A slice prints the harness's own footer, so the helper must read a slice's
	# log in strict mode or a stage that died on a script error still looks like
	# "asserted, then finished" (measured defect, round 79).
	_check("the runner reads a slice's log in strict mode",
		src.contains("slice_harness") and src.contains("--strict-errors"),
		"strict flag wired for slices")


## Every registered test either prints a receipt or is an explicitly exempt
## observational probe -- and every exemption is real (no stale entries).
func _catalog_sweep(root: String) -> void:
	var helper_src := _read(root.path_join(HELPER))
	var exempt := _exempt_names(helper_src)
	_check("the exemption list was found in the helper",
		not exempt.is_empty(), "%d exempt" % exempt.size())

	var names := _registered_tests(root.path_join(SETS))
	_check("the registered catalog was read", names.size() > 400,
		"%d registered tests" % names.size())

	var silent: Array = []
	var stale: Array = []
	var receipted := 0
	for n in names:
		var src := _read(root.path_join("game").path_join("tests").path_join(str(n) + ".gd"))
		if src == "":
			src = _read(root.path_join("game").path_join(str(n).trim_prefix("lint/") + ".gd"))
		var has_receipt := _matches(src)
		if has_receipt:
			receipted += 1
			if exempt.has(n):
				stale.append(n)
		elif not exempt.has(n):
			silent.append(n)
	_check("every registered test states a verdict or is an exempt probe",
		silent.is_empty(),
		"%d with a receipt, %d exempt, silent=%s" % [receipted, exempt.size(), str(silent)])
	_check("no exemption is stale (an exempt test must still be verdict-free)",
		stale.is_empty(), "stale=%s" % str(stale))


## The in-process half: a helper test can tell "nothing ran" from "something
## failed", and the slice harness carries the same guard.
func _shared_guard() -> void:
	_check("the shared guard calls an empty run vacuous",
		TestReceipts.is_vacuous(0, 0), "vacuous(0,0)=true")
	_check("the shared guard calls a run with a pass or a fail a verdict",
		not TestReceipts.is_vacuous(1, 0) and not TestReceipts.is_vacuous(0, 1),
		"vacuous(1,0)=false vacuous(0,1)=false")
	_check("a vacuous finish exits 2, not 1",
		TestReceipts.VACUOUS_EXIT == 2, "exit=%d" % TestReceipts.VACUOUS_EXIT)


func _matches(src: String) -> bool:
	var re := RegEx.new()
	re.compile(RECEIPT)
	if re.search(src) != null:
		return true
	var delegated := RegEx.new()
	delegated.compile(DELEGATED)
	return delegated.search(src) != null


## The helper's EXEMPT="..." list, split the way its shell loop reads it.
func _exempt_names(src: String) -> Array:
	var out: Array = []
	var start := src.find("EXEMPT=\"")
	if start < 0:
		return out
	start += 8
	var end := src.find("\"", start)
	if end < 0:
		return out
	for n in src.substr(start, end - start).split(" ", false):
		out.append(str(n).strip_edges())
	return out


## Test names from scripts/testsets.conf (set rows are whitespace lists).
func _registered_tests(path: String) -> Array:
	var out: Array = []
	for raw in _read(path).split("\n"):
		var line := raw.strip_edges()
		if line == "" or line.begins_with("#"):
			continue
		for tok in line.split(" ", false):
			var t := str(tok).strip_edges()
			if t.begins_with("test_") or t.begins_with("probe_") or t.begins_with("lint/"):
				if not out.has(t):
					out.append(t)
	return out
