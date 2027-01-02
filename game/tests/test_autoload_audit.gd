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
# rare-path scripts to first-use load(), cutting the closure by ~19k lines;
# this scanner then read 303 files / 118,604 lines (split("\n") counts the
# trailing newline as one more line per file). The ceiling leaves room for
# growth but catches a UI tree slipping back in.
# T162-SYN-8KHHK added core/admin/ban_authority.gd and the ban-ledger doors
# to AppFirewall/NetworkManager, and T0G2JW added core/admin/admin_rank.gd,
# which AdminCommands preloads -- both reach the autoloads at boot. Measured
# on this branch over the newest cairn: 129,811 lines (129,728 before the
# named-landmark builders). The margin stays small on purpose: the ceiling
# exists to catch a UI tree slipping back into boot, not to absorb it.
# T172-SYN-G1C90 raised it by 20, measured at 129,870: the moderation ledger
# lives in the ALREADY-autoloaded AutoResponseService (a detection must count
# and alert with the switch off, so `_observe`/`_alert_moderators`/
# `_confirmations_required` sit in the boot closure), and the four lines in
# BackendFactory name the store it rides. No new file entered the closure and
# no UI screen did -- AUTOLOAD_CLOSURE_BANNED is clean.
# T177-SYN-F7N1Y raised it by 770, measured at 130,638: ParcelTradeService is
# a NEW autoload (a held trade must be reachable from chat, so the service
# is boot-registered), and the escrow doors it composes are four thin
# wrappers on MailService. No UI screen entered the closure.
# T0G2S8-DATA-HDPCX raised it by 20, measured at 130,658: WorldData is in the
# boot closure and gained the per-world landmark anchor fields and their two
# accessors, with no new file and no UI screen -- AUTOLOAD_CLOSURE_BANNED is
# clean.
# T179-SYN-J4AN7 raised it to 130,740, measured at 130,734 once rebased onto
# T0G2S8 (130,678 baseline + 56): AntiCheatService grew the telemetry
# heartbeat, the seat signal, the periodic pass and one guarded log writer,
# and DELETED the response-time check with its field. No UI screen entered
# the closure.
# T0G2YX-SYN-7KPCZ raised it to 131,100, measured at 131,093 on the rebased
# tree (+148 over cairn's 130,945): the tick's wire codec
# (encode/decode_wire_payload and the two byte helpers) lives in
# NetworkManager, which is an autoload, so it is in the boot closure by
# construction. No new file and no UI screen entered the closure --
# AUTOLOAD_CLOSURE_BANNED is clean.
# T184-SYN-E43R5 raised it to 131,159, measured at 131,159 on this head
# (+62 over cairn's 131,097): the away-note half of the parcel trade is a
# REAL feature in two autoloads, not drift. MailService gains `system_note`
# (a service writes a letter into a mailbox -- the only note that survives a
# logout, committed with the row set) and ParcelTradeService's ONE `_notify`
# helper now answers an absent player with that letter instead of dropping
# the toast on the floor. No new file and no UI screen entered the closure.
# T0G32C-DATA-1YXAR raised it to 131,170, measured at 131,163 after merging
# that head: NPCData is in the boot closure and gained the role_title and
# faction_id fields for the six named quest-seat NPCs (+4 lines). No new file
# and no UI screen entered the closure -- AUTOLOAD_CLOSURE_BANNED is clean.
# T186-SYN-NCKZQ raised it to 131,209 (+39 over 131,170): the invitee's half
# of the party loop is a real feature in an autoload, not drift. PartyService
# gains `invites_for` (the rows addressed TO a player -- the reader the Party
# pane was missing, so an invitee could see their invite at all) and `_name_of`
# (an inviter named by the world's own display name, never a raw id). No new
# file and no UI screen entered the closure -- party_ui.gd, which draws it,
# is outside it.
const AUTOLOAD_CLOSURE_LINE_CEILING := 131209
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
	else:
		_fail("autoload preload closure over ceiling", str(closure_lines) + " > " + str(AUTOLOAD_CLOSURE_LINE_CEILING))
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
