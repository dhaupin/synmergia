extends SceneTree

# Autoload vs class_name audit.
#
# Rule: if a script is registered as an autoload AND has a class_name
# with the same name, you cannot call .new() on it (the autoload is a
# Node instance, not a Script). The fix is to either:
#   (a) Remove the autoload registration (if nothing uses it as a
#       singleton), OR
#   (b) Drop the class_name (if you need the autoload as a singleton).
#
# This test scans project.godot + the codebase and reports every
# autoload whose class_name is also defined.
#
# Allowlist: QoSService is an intentional exception. It has both a
# class_name and an autoload, but uses static methods that resolve
# the autoload at runtime via singleton(). Documented in AGENTS.md.
#
# Run with:
#   godot --headless --path . --script res://tests/test_autoload_audit.gd

var _passed: int = 0
var _failed: int = 0

# Autoloads that intentionally have a same-named class_name. Each
# entry should be documented in AGENTS.md with a clear reason.
const ALLOWLIST := {
	"QoSService": "intentional - class_name provides static shim methods "
			+ "that resolve the autoload at runtime. See "
			+ "game/core/autoload/qos_service.gd.",
}

# The autoload compile closure (T097): every .gd reachable from an autoload
# script through preload() or a global class_name reference in code compiles
# before the first frame. T097 moved UI screens, server-only stores and
# rare-path scripts to first-use load(), cutting the closure by ~19k lines.
# (split("\n") counts the trailing newline as one more line per file.)
#
# TWO legs guard it, and only the first one is the rule:
#   AUTOLOAD_CLOSURE_BANNED -- a UI screen may never sit in the closure.
#     Exact, and it is what this test is for.
#   AUTOLOAD_CLOSURE_LINE_CEILING -- a budget: the closure must not jump by a
#     tree's worth of lines in one change.
#
# Read the ceiling as a BUDGET, never as a target. It is one scalar compared
# against each branch's own measurement, so a feature that legitimately grows
# the boot path has to re-cut it: 9 of the last 40 PRs into cairn did, and the
# constant moved 16 times between 2026-12-28 and 2027-01-02 while the tree
# itself grew 118,622 -> 131,163 lines. The growth is diffuse (the largest
# file in the closure is 3.8% of it), so a re-cut is normal and the number is
# not the lesson. When the budget trips, the failure prints the measured value
# and the exact line to write; the per-file breakdown of the growth is in
# labs/tasks/log/2027-01-02/T0G354-SYN-271XY.md.
# T0G2W6-SYN-N631A re-cut it to 131,173 (+3): the blind-check warning is the
# only line the boot closure gained -- the refusal receipt itself loads on
# first refusal and stays out of it. Breakdown:
# labs/tasks/log/2027-01-03/T0G2W6-SYN-N631A.md
# Round 24 re-cuts it to 131,215 after merging cairn: measured 131,208 on
# this head (+35 from the quest_states hand-off field and resolver in
# DialogueData/DialogService over round 23's 131,163, plus cairn's own +10
# including the N631A blind-check warning). No new file and no UI screen
# entered the closure -- AUTOLOAD_CLOSURE_BANNED is clean.
# T187-SYN-NCKZQ re-cut it for the invitee's half of the party loop: PartyService
# gains `invites_for` (the rows addressed TO a player -- the reader the Party pane
# was missing, so an invitee could see their invite at all) and `_name_of` (an
# inviter named by the world's own display name, never a raw id). No new file and
# no UI screen entered the closure -- party_ui.gd, which draws it, is outside it.
# Round 37 re-cuts it to 131,290 after merging latest cairn: measured 131,290 on
# this head (+36 from the thread-local bypass window helpers and call-site
# rewrites in scenes/worlds/terrain_gen.gd; no new file and no UI screen
# entered the closure -- AUTOLOAD_CLOSURE_BANNED is clean).
# T0G35E-SYN-MSX0S re-cuts it to 131,545 after merging latest cairn: measured
# 131,545 on this head (+255). The seam read is boot-path by construction --
# core/services/seam_band.gd is a NEW file both autoloads use (CoordinatorService's
# read stage resolves the owner and forwards, TickService's caller asks for and
# merges the borrowed band) -- so it compiles before the first frame. No UI screen
# entered the closure -- AUTOLOAD_CLOSURE_BANNED is clean. Breakdown:
# labs/tasks/log/2027-01-02/T0G35E-SYN-MSX0S.md
# T0G392-SYN-PCQPF re-cuts it to 131,806 (+261) after merging cairn (whose own
# head was 131,545): the party invite BOOK lives on the boot path. PartyService
# gained the leader's reader (`party_invites`, the outcome of every invite it
# sent), the invitee's reader (`invites_for`), `invite_state_label` /
# `leave_refusal` and the ONE refusal ladder both the service and the pane ask,
# plus the settle-on-read sweep that stops the ledger leaking; agent_driver's
# party verbs read the same table and game_config carries the settle window. No
# new file and no UI screen entered the closure -- party_ui.gd, which draws all
# of it, is outside it. Breakdown:
# labs/tasks/log/2027-01-02/T0G392-SYN-PCQPF.md
# T0G3AM-SYN-C347A re-cuts it to 131,846 (+40 on that head): the box list is the
# SAME filed work one layer up --
# TickService._seam_merge records a client's box instead of sending one,
# _seam_pump sends ONE request for the whole list, and CoordinatorService counts
# the boxes a forwarded request carries. No NEW file entered the closure -- the
# +40 lines are caller code in two autoloads that are boot-path by construction,
# and seam_band.gd's own explanation was trimmed (-17 lines) so the re-cut
# carries the shortest form of the law. No UI screen entered the closure --
# AUTOLOAD_CLOSURE_BANNED is clean.
# labs/tasks/log/2027-01-02/T0G3AM-SYN-C347A.md
#
# T0G3X0-SYN-N13XZ (+16): the interact prompt law. NPCEntity is boot-path
# (SpawnService preloads it), so the two-shape include read and the words
# table are boot-path lines by construction. The guard fix cost nothing --
# guard.gd is spawned, not preloaded, so it never enters the closure.
# labs/tasks/log/2027-01-02/T0G3X0-SYN-N13XZ.md
#
# T0G3WH-SYN-SPM73 (+149 on that head): the log sink is a RESOURCE law, so its
# limits ride the boot path and its bulk does not. GameLog gained the lazy
# `_ensure_sink()` + `_write_to_file` rewrite, `flush_logs` / `prune_logs` /
# `get_sink_stats` / `close_log_file` (+48), DataService gained `get_log_budget`
# + `_install_log_budget` (+27), and the ONE new file that entered the closure
# is `log_budget_data.gd` (+73) because the getter names the type.
# `log_sink.gd` (376 lines) is deliberately OUTSIDE: GameLog loads it at
# runtime with `load()`, so the boot compile never pays for a law that only runs
# once file logging is switched on -- the alternative (a const preload) is +376
# for a path the boot does not take. No UI screen entered the closure --
# AUTOLOAD_CLOSURE_BANNED is clean.
# labs/tasks/log/2027-01-02/T0G3WH-SYN-SPM73.md
const AUTOLOAD_CLOSURE_LINE_CEILING := 132011
## UI screens that must never sit in the autoload compile closure: preloading
## one from an entity or service drags the whole HUD/menu tree into boot.
const AUTOLOAD_CLOSURE_BANNED := [
	"ui/components/menu_manager.gd",
	"ui/components/chat_ui.gd",
	"ui/hud/hud_layer.gd",
	"ui/components/shop_ui.gd",
	"ui/components/ui_panel.gd",
	"ui/components/combat_log.gd",
	"ui/components/skill_academy_ui.gd",
	"ui/components/blacksmith_ui.gd",
	"ui/components/virtual_joystick.gd",
]


func _ok(label: String, suffix: String = "", count: String = "") -> void:
	_passed += 1
	print("  PASS: ", label, " ", count, " ", suffix)


func _fail(label: String, detail: String = "") -> void:
	_failed += 1
	printerr("  FAIL: ", label, " ", detail)


func _init() -> void:
	print("--- AUTOLOAD vs class_name AUDIT ---")

	var autoloads := _parse_autoloads("res://project.godot")
	if autoloads.is_empty():
		_fail("parse project.godot", "no autoloads found")
		_finish()
		return
	_ok("parsed project.godot (" + str(autoloads.size()) + " autoloads)")

	var class_names := _build_class_name_map()
	_ok("scanned class_name declarations (" + str(class_names.size()) + " classes)")

	# Autoload compile closure: files + lines reachable from the autoloads by
	# preload() or by a global class_name reference in code, and the UI
	# screens banned from it.
	var closure := _preload_closure(autoloads, class_names)
	var closure_lines := 0
	for rel in closure:
		closure_lines += int(closure[rel])
	_ok("autoload preload closure measured", str(closure.size()) + " files, " + str(closure_lines) + " lines")
	# The receipt a ceiling needs: the heaviest files in the closure, so a raise
	# names where the lines came from instead of absorbing a UI tree silently.
	var ranked := closure.keys()
	ranked.sort_custom(func(a, b): return int(closure[a]) > int(closure[b]))
	for i in range(min(10, ranked.size())):
		print("   closure %6d  %s" % [int(closure[ranked[i]]), ranked[i]])
	if closure.size() < 200:
		_fail("autoload preload closure looks truncated", str(closure.size()) + " files")
	if closure_lines <= AUTOLOAD_CLOSURE_LINE_CEILING:
		_ok("autoload preload closure under ceiling", str(closure_lines), "<= " + str(AUTOLOAD_CLOSURE_LINE_CEILING))
		var slack := AUTOLOAD_CLOSURE_LINE_CEILING - closure_lines
		if slack > 1000:
			print("   note: the ceiling sits ", slack, " lines above this tree -- lower it to ", closure_lines, " while you are here")
	else:
		var over := closure_lines - AUTOLOAD_CLOSURE_LINE_CEILING
		_fail("autoload preload closure over ceiling", str(closure_lines) + " > " + str(AUTOLOAD_CLOSURE_LINE_CEILING) + " (+" + str(over) + ")")
		print("   RE-PIN: const AUTOLOAD_CLOSURE_LINE_CEILING := ", closure_lines)
		print("   write that line in game/tests/test_autoload_audit.gd, then say in the commit where the +", over, " lines came from.")
	for rel in AUTOLOAD_CLOSURE_BANNED:
		if closure.has(rel):
			_fail("UI screen in autoload closure (load it at first use)", str(rel))
		else:
			_ok("not in autoload closure: " + str(rel))

	# For each autoload, check if the same name has a class_name.
	# If so, ensure it's in the allowlist.
	for autoload_name in autoloads:
		if not class_names.has(autoload_name):
			continue
		if ALLOWLIST.has(autoload_name):
			_ok(autoload_name + " (allowlisted: " + ALLOWLIST[autoload_name] + ")")
		else:
			_fail(autoload_name,
					"is BOTH an autoload AND a class_name. "
					+ "Either remove the autoload (if no singleton use) or "
					+ "drop the class_name (if singleton use is needed). "
					+ "Add to ALLOWLIST only with a documented reason.")

	# Bonus check: every class_name should be instantiable. If a class_name
	# shadows an autoload and someone calls .new() on it, that fails.
	# This is a static check; we cannot detect .new() calls here, but
	# we can report which class_names are in the danger zone.
	print("--- danger zone (class_name == autoload_name) ---")
	for autoload_name in autoloads:
		if class_names.has(autoload_name):
			print("  * ", autoload_name, " -> ", class_names[autoload_name])
	print("--- end danger zone ---")

	_finish()


# Returns { rel_path: lines } for every .gd reachable from an autoload script
# through preload() OR a global class_name reference in code (both make the
# compiler load that script before the first frame). Comments and string
# literals are stripped first, so a node name like "ChatUI" or a comment that
# names a class does not count.
func _preload_closure(autoloads: Dictionary, class_names: Dictionary) -> Dictionary:
	var re := RegEx.new()
	re.compile("preload\\(\\s*\"res://([^\"]+\\.gd)\"\\s*\\)")
	var alt := ""
	for n in class_names.keys():
		if alt != "":
			alt += "|"
		alt += str(n)
	var cn_re := RegEx.new()
	cn_re.compile("\\b(" + alt + ")\\b")
	var seen: Dictionary = {}
	var stack: Array = []
	for k in autoloads:
		var p: String = str(autoloads[k])
		if p.begins_with("*"):
			p = p.substr(1)
		stack.append(p.trim_prefix("res://"))
	while not stack.is_empty():
		var rel: String = str(stack.pop_back())
		if seen.has(rel):
			continue
		var txt := FileAccess.get_file_as_string("res://" + rel)
		if txt.is_empty() and not FileAccess.file_exists("res://" + rel):
			continue
		seen[rel] = txt.split("\n").size()
		for m in re.search_all(txt):
			var dep: String = m.get_string(1)
			if not seen.has(dep):
				stack.append(dep)
		var code := _code_only(txt)
		for m in cn_re.search_all(code):
			var cls: String = m.get_string(1)
			var cpath: String = str(class_names.get(cls, ""))
			if cpath == "":
				continue
			var crel: String = cpath.trim_prefix("res://")
			if crel != rel and not seen.has(crel):
				stack.append(crel)
	return seen


# Script text with comments and string literals blanked out (so identifiers
# that only appear in prose or in a node-name string are not dependencies).
func _code_only(txt: String) -> String:
	var out := ""
	for line in txt.split("\n"):
		var in_str := false
		var kept := ""
		var i := 0
		while i < line.length():
			var ch := line[i]
			if in_str:
				if ch == "\\":
					i += 1
				elif ch == "\"":
					in_str = false
			elif ch == "\"":
				in_str = true
			elif ch == "#":
				break
			else:
				kept += ch
			i += 1
		out += kept + "\n"
	return out


# Returns { autoload_name: script_path }.
func _parse_autoloads(path: String) -> Dictionary:
	var out: Dictionary = {}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return out
	var in_section := false
	while not f.eof_reached():
		var line := f.get_line().strip_edges()
		if line.begins_with("[") and line.ends_with("]"):
			in_section = (line == "[autoload]")
			continue
		if not in_section or line.is_empty() or line.begins_with("#"):
			continue
		# Format: Name="*res://path.gd"  (the * marks a singleton)
		var eq := line.find("=")
		if eq < 0:
			continue
		var name := line.substr(0, eq).strip_edges()
		var val := line.substr(eq + 1).strip_edges()
		# Strip quotes
		if val.begins_with("\"") and val.ends_with("\""):
			val = val.substr(1, val.length() - 2)
		out[name] = val
	f.close()
	return out


# Returns { class_name: script_path } by scanning every .gd under res://.
func _build_class_name_map() -> Dictionary:
	var out: Dictionary = {}
	var dir := DirAccess.open("res://")
	if dir == null:
		return out
	_scan_dir(dir, out)
	return out


func _scan_dir(dir: DirAccess, out: Dictionary) -> void:
	dir.list_dir_begin()
	var entry := dir.get_next()
	while entry != "":
		if entry.begins_with("."):
			entry = dir.get_next()
			continue
		var path := dir.get_current_dir().path_join(entry)
		if dir.current_is_dir():
			var sub := DirAccess.open(path)
			if sub != null:
				_scan_dir(sub, out)
		elif entry.ends_with(".gd"):
			_extract_class_name(path, out)
		entry = dir.get_next()
	dir.list_dir_end()


func _extract_class_name(path: String, out: Dictionary) -> void:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return
	# First 20 lines should be enough to find the class_name.
	var lines_read := 0
	while not f.eof_reached() and lines_read < 20:
		var line := f.get_line().strip_edges()
		lines_read += 1
		if line.begins_with("class_name "):
			# class_name Foo
			# class_name Foo extends Bar
			var parts := line.split(" ", false)
			if parts.size() >= 2:
				out[parts[1]] = path
			break
	f.close()


func _finish() -> void:
	print("--- RESULTS: ", _passed, " passed, ", _failed, " failed ---")
	if _failed > 0:
		quit(1)
	else:
		quit(0)
