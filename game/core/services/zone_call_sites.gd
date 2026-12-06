## zone_call_sites.gd - the one scanner for `get_zone(` call sites.
##
## WHY THIS FILE EXISTS
## `get_zone(id)` answers null for a ROOM id (`instance_1`). That null has
## shipped two bugs: a duplicate boss at the world origin (a room id reaching a
## zone lookup) and a body tracked by a zone nothing owned. A regex sweep judged
## the sites it could recognise; the rest needed a human reading each one. This
## file makes the human's judgement machine-checked instead of a comment:
##
##   `scripts/zone_call_sites.txt` lists every site as
##       path <TAB> function <TAB> argument <TAB> class <TAB> why
##   and `test_zone_call_sites` fails when
##       - a NEW call site exists that the list does not name,
##       - a listed site is gone, or its argument changed (a stale judgement),
##       - a site's occurrence count changed, or
##       - a site is classed `instance-aware` but does not route through the
##         room-aware door (`resolve_zone_or_room`, `boot_zone_id` or
##         `spawn_anchor`).
##
## CLASSES (one per site; there is no silent default):
##   zone-only       the argument cannot be a room id by construction: an
##                   authored zone id from data, a compiled-in constant, or a
##                   tracked zone id that ZoneManager only ever writes from a
##                   ZoneData record (`_entity_zones[...] = zone.id`).
##   instance-aware  the argument MAY be a room id and the site goes through the
##                   room-aware door.
##   display-only    the answer is a label; a room id simply has no label.
##   internal        ZoneManager resolving the ids its callers hand it.
##   not-a-call      a scanner false positive, kept visible instead of filtered.
##
## The scanner is deliberately dumb: single lines, no GDScript parser, and it
## skips comments and declarations. A site that spans lines is reported with the
## continuation joined, so it still has to be judged.
extends RefCounted

const SKIP_DIRS: Array[String] = ["tests", "tools", "addons"]

## This file contains the string it searches for. Not a call site.
const SELF_PATH: String = "core/services/zone_call_sites.gd"

const VOCABULARY: Array[String] = [
	"zone-only", "instance-aware", "display-only", "internal", "not-a-call",
]

## The doors a site may use to claim `instance-aware`.
const ROOM_DOORS: Array[String] = [
	"resolve_zone_or_room", "boot_zone_id", "spawn_anchor",
]


## Every .gd under `root` (res:// by default), recursively, minus SKIP_DIRS.
static func scan_files(root: String = "res://") -> Array[String]:
	var out: Array[String] = []
	_walk(root, out)
	out.sort()
	return out


static func _walk(dir_path: String, out: Array[String]) -> void:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return
	dir.list_dir_begin()
	var name := dir.get_next()
	while name != "":
		if name.begins_with("."):
			name = dir.get_next()
			continue
		var full := dir_path.path_join(name)
		if dir.current_is_dir():
			if not SKIP_DIRS.has(name):
				_walk(full, out)
		elif name.ends_with(".gd"):
			out.append(full)
		name = dir.get_next()
	dir.list_dir_end()


## All call sites: [{path, line, func, arg, receiver, call}].
static func scan(root: String = "res://") -> Array[Dictionary]:
	var sites: Array[Dictionary] = []
	for path in scan_files(root):
		_scan_file(path, sites)
	return sites


static func _scan_file(path: String, sites: Array[Dictionary]) -> void:
	if path.trim_prefix("res://") == SELF_PATH:
		return
	var text := FileAccess.get_file_as_string(path)
	if text == "":
		return
	var lines := text.split("\n")
	for i in lines.size():
		var code := _strip_comment(lines[i])
		var at := _call_at(code)
		if at < 0:
			continue
		var arg := _argument(lines, i, at)
		if arg == "":
			continue
		sites.append({
			"path": path.trim_prefix("res://"),
			"line": i + 1,
			"func": _enclosing_func(lines, i),
			"arg": _squash(arg),
			"receiver": _receiver(code, at),
			"call": _squash(code.strip_edges()),
		})


## The identifier position of a `get_zone(` call on this line, or -1.
## Skips the declaration (`func get_zone(`), `has_method("get_zone")`, and any
## name that merely ends in get_zone (`_test_insert_get_zone(`).
static func _call_at(code: String) -> int:
	var needle := "get_zone("
	var from := 0
	while true:
		var at := code.find(needle, from)
		if at < 0:
			return -1
		var before := code.substr(0, at)
		var boundary_ok := before == "" or (
			not _is_word_char(before.substr(before.length() - 1, 1))
		)
		var declared := before.strip_edges().ends_with("func")
		if boundary_ok and not declared:
			return at
		from = at + needle.length()
	return -1


static func _is_word_char(ch: String) -> bool:
	if ch == "":
		return false
	var code := ch.unicode_at(0)
	var digit := code >= 48 and code <= 57
	var upper := code >= 65 and code <= 90
	var lower := code >= 97 and code <= 122
	return digit or upper or lower or code == 95


static func _receiver(code: String, at: int) -> String:
	var before := code.substr(0, at).rstrip(" \t.")
	if before == "":
		return ""
	var cut := before.length()
	while cut > 0:
		var ch := before.substr(cut - 1, 1)
		if _is_word_char(ch) or ch == ".":
			cut -= 1
		else:
			break
	var word := before.substr(cut)
	return word.trim_suffix(".")


static func _enclosing_func(lines: PackedStringArray, index: int) -> String:
	for i in range(index, -1, -1):
		var l := lines[i].strip_edges()
		if l.begins_with("func "):
			var head := l.substr(5)
			var paren := head.find("(")
			if paren > 0:
				head = head.substr(0, paren)
			return head.strip_edges()
	return "<top level>"


## The call's argument text, parens stripped. A call split over lines is joined
## (up to four lines) so it still has to be judged rather than silently skipped.
static func _argument(lines: PackedStringArray, index: int, at: int) -> String:
	var joined := ""
	var depth := 0
	var i := index
	var start := at + "get_zone".length()
	while i < lines.size() and i < index + 4:
		var line := _strip_comment(lines[i])
		var from := start if i == index else 0
		for c in range(from, line.length()):
			var ch := line.substr(c, 1)
			if ch == "(":
				depth += 1
				if depth == 1:
					continue
			elif ch == ")":
				depth -= 1
				if depth == 0:
					return joined.strip_edges()
			if depth >= 1:
				joined += ch
		joined += " "
		i += 1
	return joined.strip_edges()


static func _strip_comment(line: String) -> String:
	var quote := ""
	for i in line.length():
		var ch := line.substr(i, 1)
		if quote != "":
			if ch == quote:
				quote = ""
		elif ch == "\"" or ch == "'":
			quote = ch
		elif ch == "#":
			return line.substr(0, i)
	return line


static func _squash(text: String) -> String:
	var out := ""
	var space := false
	for i in text.length():
		var ch := text.substr(i, 1)
		if ch == " " or ch == "\t":
			space = true
			continue
		if space and out != "":
			out += " "
		space = false
		out += ch
	return out.strip_edges()


## `path<TAB>func<TAB>arg` -- the judgement key. Line numbers are deliberately
## absent: a line shift must not force a re-judgement, but an argument change
## must, because that is where a room id can appear.
static func key(site: Dictionary) -> String:
	return "%s\t%s\t%s" % [site["path"], site["func"], site["arg"]]


## The rows the judgement file would need for `sites`, unjudged.
static func render_rows(sites: Array[Dictionary]) -> String:
	var seen := {}
	var out := ""
	for site in sites:
		var k := key(site)
		if seen.has(k):
			continue
		seen[k] = true
		out += "%s\tUNJUDGED\t(a new site: judge it before it ships)\n" % k
	return out
