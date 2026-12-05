## test_ui_service_calls.gd - every autoload method a ui script calls EXISTS.
##
## The stats sheet asked `GameManager.get_player_entity(id)` for as long as it
## has existed. No service ever had that method: every lookup raised "Invalid
## call", returned null, and the sheet could never leave its empty state. The
## defect is invisible to every other gate -- the file parses, the panel opens,
## nothing throws where a test looks -- because a missing method on an autoload
## is a RUNTIME error inside a handler, not a compile error.
##
## This is the mechanical check: read every bare `<Autoload>.<method>(` call in
## `res://ui`, and ask the live autoload instance whether it has that method.
## The instance answers for its whole chain (base classes and static shims), so
## there is no hand-kept allowlist to drift.
extends SceneTree

const ROOTS := ["res://ui", "res://core", "res://entities"]
const PROJECT_FILE := "res://project.godot"

var _pass := 0
var _fail := 0


func _initialize() -> void:
	await process_frame
	await process_frame
	_run()
	print("ui_service_calls: %d passed, %d failed" % [_pass, _fail])
	if _pass == 0:
		print("FAIL: no assertions ran (the scan found no autoload calls at all)")
		quit(1)
		return
	quit(0 if _fail == 0 else 1)


func _check(cond: bool, what: String, detail: String = "") -> void:
	var tail := ("  (" + detail + ")") if detail != "" else ""
	if cond:
		_pass += 1
		print("PASS: %s%s" % [what, tail])
	else:
		_fail += 1
		print("FAIL: %s%s" % [what, tail])


func _run() -> void:
	var names := _autoload_names()
	_check(names.size() >= 20, "the autoload list is read from project.godot",
		"%d names" % names.size())

	var live: Dictionary = {}
	for n in names:
		var node := root.get_node_or_null(NodePath(n))
		if node != null:
			live[n] = _method_set(node)
	_check(live.size() >= 20, "the live autoloads are resolvable at test time",
		"%d of %d" % [live.size(), names.size()])

	var offenders: Array[String] = []
	var calls := 0
	for path in _all_files():
		var text := _strip_comments(FileAccess.get_file_as_string(path))
		for n in live:
			var rx := RegEx.new()
			rx.compile("\\b%s\\.([A-Za-z_][A-Za-z0-9_]*)\\s*\\(" % n)
			for m in rx.search_all(text):
				var method := m.get_string(1)
				calls += 1
				var methods: Dictionary = live[n]
				if methods.has(method):
					continue
				# A guarded call is the documented defensive idiom: the site
				# names the method it cannot find and degrades instead of
				# raising. That is a decision, not a typo -- the guard is the
				# thing this gate asks for. An UNGUARDED missing method is the
				# bug (the stats sheet's GameManager.get_player_entity()).
				var before := text.substr(maxi(0, m.get_start() - 400), mini(400, m.get_start()))
				if before.contains("has_method(\"%s\")" % method):
					continue
				offenders.append("%s -> %s.%s()" % [path.get_file(), n, method])
	_check(calls >= 200, "the scan sees the ui lane's autoload calls", "%d calls" % calls)
	_check(offenders.is_empty(), "every autoload method a ui script calls exists",
		", ".join(offenders.slice(0, 10)) if not offenders.is_empty() else "%d calls" % calls)


## Comments describe the bug they fixed -- `PlayerManager.has_player()` appears
## in the blacksmith's explanation of a call that no longer exists, and a scan
## that reads comments reports the FIX as the defect.
func _strip_comments(text: String) -> String:
	var out := ""
	for line in text.split("\n"):
		var kept := ""
		var in_string := false
		var quote := ""
		for i in range(line.length()):
			var c := line[i]
			if in_string:
				kept += c
				if c == quote:
					in_string = false
				continue
			if c == "\"" or c == "'":
				in_string = true
				quote = c
				kept += c
				continue
			if c == "#":
				break
			kept += c
		out += kept + "\n"
	return out


## Name -> {method: true}, from the LIVE node, so base-class methods and static
## shims answer for themselves.
func _method_set(node: Node) -> Dictionary:
	var out: Dictionary = {}
	for m in node.get_method_list():
		var name := str(m.get("name", ""))
		if name != "":
			out[name] = true
	for s in node.get_signal_list():
		var sname := str(s.get("name", ""))
		if sname != "":
			out[sname] = true
	return out


func _autoload_names() -> Array[String]:
	var out: Array[String] = []
	var text := FileAccess.get_file_as_string(PROJECT_FILE)
	var in_section := false
	for line in text.split("\n"):
		var trimmed := line.strip_edges()
		if trimmed.begins_with("["):
			in_section = trimmed == "[autoload]"
			continue
		if not in_section or trimmed.is_empty() or trimmed.begins_with(";"):
			continue
		var eq := trimmed.find("=")
		if eq <= 0:
			continue
		out.append(trimmed.substr(0, eq).strip_edges())
	return out


func _all_files() -> Array[String]:
	var out: Array[String] = []
	for root_path in ROOTS:
		out.append_array(_gd_files(root_path))
	return out


func _gd_files(dir_path: String) -> Array[String]:
	var out: Array[String] = []
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return out
	dir.list_dir_begin()
	var entry := dir.get_next()
	while entry != "":
		var full := dir_path.path_join(entry)
		if dir.current_is_dir():
			if not entry.begins_with("."):
				out.append_array(_gd_files(full))
		elif entry.ends_with(".gd"):
			out.append(full)
		entry = dir.get_next()
	dir.list_dir_end()
	return out
