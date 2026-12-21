## test_parse_gate_contract.gd -- #338 regression.
##
## The structural parse gate (test_parse_check) must tolerate a reload() that
## answers "identifier not found" (a bare autoload absent in --script mode) and
## fail ONLY on ERR_PARSE_ERROR (43). Without that discriminator a perf
## micro-cache that names an autoload false-reds the gate -- the exact #338
## trap. Scratch files live in user:// so a CONCURRENT parse_check never sees a
## scratch break file in res://.
extends SceneTree

func _init() -> void:
	var ok := true
	var ref_code := _reload_scratch("extends Node\n\nfunc _probe() -> void:\n\tvar _a = PlayerConfig\n", ok)
	ok = _check("a scratch script loads from user://", ref_code != -2) and ok
	ok = _check("a bare autoload ref is NOT ERR_PARSE_ERROR (got %d)" % ref_code, ref_code != ERR_PARSE_ERROR) and ok
	var brk_code := _reload_scratch("extends Node\nfunc dup():\n\tpass\nfunc dup():\n\tpass\n", ok)
	ok = _check("a duplicate member IS ERR_PARSE_ERROR (got %d)" % brk_code, brk_code == ERR_PARSE_ERROR) and ok
	print("--- RESULTS: %s" % ("PASSED" if ok else "FAILED"))
	quit(0 if ok else 1)

## Write a scratch script body to user://, load() + reload() it, delete it, and
## return the reload code (-2 if it did not load as a Script at all).
func _reload_scratch(body: String, _ok: bool) -> int:
	var p := "user://_tmp_gate_%d.gd" % randi()
	var f := FileAccess.open(p, FileAccess.WRITE)
	if f == null:
		return -2
	f.store_string(body)
	f.close()
	var s = load(p)
	var code := -2 if not (s is Script) else (s as Script).reload()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	return code

func _check(label: String, cond: bool) -> bool:
	if cond:
		print("PASSED: ", label)
	else:
		print("FAILED: ", label)
	return cond
