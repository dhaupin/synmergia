## DurableRestart - a REAL second process for a durability receipt
## (T159-SYN-N168D).
##
## A "restart" that builds a second service instance in the same process is not
## a restart: the store it reads is still the same RAM. This helper runs the
## engine again with a test script in child mode, so a receipt can prove a row
## crossed a PROCESS boundary -- which is what closing a client does.
##
## The child IS the test: a test whose `_init()` sees `--durable-child` runs one
## scenario, writes its answer, and quits. The child inherits `SYN_DURABLE=1`
## and a per-run `SYN_SNAPSHOT_ROOT` from this process, so its autoloads boot
## with snapshotting stores pointed at a directory no other run shares.
##
## The child runs `--quiet` and writes its answer to a FILE: a child's console
## output would otherwise land in the parent's log (both share the shell's
## redirect), and a 130-line boot log spliced into a test's [OK]/[FAIL] lines
## makes a red run unreadable.
##
## Not a SceneTree script on purpose: the set-coverage lint counts runnable
## tests, and this file is machinery a test preloads, not a suite.
extends RefCounted

const ENV_DURABLE := "SYN_DURABLE"
const ENV_ROOT := "SYN_SNAPSHOT_ROOT"
const CHILD_FLAG := "--durable-child"
const ANSWER_FLAG := "--answer-file"

## Run `script_path` in a child process with `--durable-child <scenario...>`.
## Returns {ok, code, pid, result, lines}: `result` is the JSON the child wrote
## ({} when it wrote none), `pid` is the CHILD's process id.
static func run(script_path: String, scenario: Array, snapshot_root: String) -> Dictionary:
	var tag := str(scenario[0]) if not scenario.is_empty() else "child"
	var answer_path := "%s/answer_%s.json" % [snapshot_root, tag]
	DirAccess.make_dir_recursive_absolute(snapshot_root)
	if FileAccess.file_exists(answer_path):
		DirAccess.remove_absolute(answer_path)
	var args := PackedStringArray([
		"--headless",
		"--quiet",
		"--path", ProjectSettings.globalize_path("res://"),
		"--script", script_path,
		"--", CHILD_FLAG,
	])
	for part in scenario:
		args.append(str(part))
	args.append(ANSWER_FLAG)
	args.append(answer_path)
	var prev_durable := OS.get_environment(ENV_DURABLE)
	var prev_root := OS.get_environment(ENV_ROOT)
	OS.set_environment(ENV_DURABLE, "1")
	OS.set_environment(ENV_ROOT, snapshot_root)
	var out: Array = []
	var code := OS.execute(OS.get_executable_path(), args, out, true)
	OS.set_environment(ENV_DURABLE, prev_durable)
	OS.set_environment(ENV_ROOT, prev_root)
	var result: Dictionary = {}
	if FileAccess.file_exists(answer_path):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(answer_path))
		if parsed is Dictionary:
			result = parsed
	# Only what a reader needs when the leg goes red: engine errors, not the boot.
	var lines: Array = []
	for raw in out:
		for part in str(raw).split("\n"):
			var line := part.strip_edges()
			if line != "" and (line.contains("ERROR") or line.contains("[FAIL]")):
				lines.append(line)
	return {
		"ok": code == 0 and not result.is_empty(),
		"code": code,
		"pid": int(result.get("pid", -1)),
		"result": result,
		"lines": lines,
	}

## Did THIS process ride the snapshotting store (not plain memory)? A receipt
## that only proves a second service INSTANCE read a row proves nothing -- same
## RAM. A store that cannot snapshot is the reason a row dies with the process.
static func snapshots_on(store_name: String, root: Node) -> Dictionary:
	var reg = root.get_node_or_null("AdapterRegistry")
	var store = reg.get_persistence(store_name) if reg != null else null
	if store == null:
		return {"store": false, "enabled": false}
	return {
		"store": true,
		"enabled": bool(store.snapshots_enabled()) if store.has_method("snapshots_enabled") else false,
		"reason": str(store.snapshot_reason()) if store.has_method("snapshot_reason") else "",
	}

## The scenario words a child was started with (after `--durable-child`), or []
## in a normal run. A test calls this from `_init()` before anything else.
static func child_scenario() -> Array:
	var args := OS.get_cmdline_user_args()
	var at := args.find(CHILD_FLAG)
	if at < 0:
		return []
	var out: Array = []
	for i in range(at + 1, args.size()):
		if args[i] == ANSWER_FLAG:
			break
		out.append(args[i])
	return out

## Write the child's answer where the parent will read it.
static func child_answer(extra: Dictionary) -> void:
	var payload: Dictionary = extra.duplicate(true)
	payload["pid"] = OS.get_process_id()
	var text := JSON.stringify(payload)
	var args := OS.get_cmdline_user_args()
	var at := args.find(ANSWER_FLAG)
	if at >= 0 and at + 1 < args.size():
		var path := str(args[at + 1])
		DirAccess.make_dir_recursive_absolute(path.get_base_dir())
		var f := FileAccess.open(path, FileAccess.WRITE)
		if f != null:
			f.store_string(text)
			f.close()
	print("DURABLE_RESULT " + text)
