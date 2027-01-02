## test_stage_law.gd - A TEST'S STAGE IS NAMED, AND CONTENT IS STAGED WHERE A
## PLAYER PLAYS (T179-SYN, the last of the 100 m "bench").
##
## `globe_boot.boot(tree)` used to default to a 100 m shell with NO world record.
## Eighteen tests then graded their law on a stage no player ever boots: a
## "content" test measured bodies, loot and respawn on an unnamed prototype
## shell, and nothing said so in the call. The old DEV_ONLY `world_bench.tres`
## is gone (T171-SYN-GR90X, #550); this is the half that outlived the record.
##
## The law, in one place (`game/tests/support/globe_boot.gd`):
##   - `boot(tree, radius, world_id)` has NO defaults, so every call site says
##     which stage it stands on;
##   - `boot_shipped(tree)` is the shipped world -- `SHIPPED_RADIUS` 20000 on
##     `SHIPPED_WORLD` "main", the record the game boots;
##   - `HERO_STAGE_M` (100) is the natural shell, legal for a law about the
##     BODY (seat, camera, door) and never for content (AGENTS.md).
##
## Legs: the helper's signature and constants, the shipped record, every call
## site's arity, the content tests on the shipped stage, and two negative
## controls that prove the arity checker can fail.
extends SceneTree

const BOOT_SCRIPT := "res://tests/support/globe_boot.gd"
const WORLD_RECORD := "res://data/worlds/world_main.tres"
const TEST_DIR := "res://tests"

## The tests whose law is about CONTENT, so their stage is the shipped world.
const CONTENT_TESTS: Array = [
	"test_combat_live",
	"test_loot_tables_live",
	"test_onboarding_live",
	"test_respawn_live",
	"test_scene_enemy_respawn",
]

var _pass := 0
var _fail := 0


func _initialize() -> void:
	print("=== STAGE LAW (T179-SYN) ===")

	# --- S1/S2: the helper's shape ------------------------------------------
	var src: String = _read(BOOT_SCRIPT)
	_ok(src != "", "the boot helper is readable")
	var sig_line := ""
	for line in src.split("\n"):
		if line.begins_with("static func boot("):
			sig_line = line
	_ok(sig_line != "", "globe_boot.boot is declared")
	_ok(not sig_line.contains("="),
		"boot has NO default radius or world (the stage is named at every call): %s" % sig_line.strip_edges())
	_ok(src.contains("static func boot_shipped("), "boot_shipped exists")
	_ok(src.contains("const SHIPPED_RADIUS: float = 20000.0"), "SHIPPED_RADIUS is the 20 km planet")
	_ok(src.contains("const SHIPPED_WORLD: String = \"main\""), "SHIPPED_WORLD is world_main")
	_ok(src.contains("const HERO_STAGE_M: float = 100.0"), "HERO_STAGE_M is the 100 m natural shell")

	# --- S3: the shipped record is the one the helper names -----------------
	var rec = load(WORLD_RECORD)
	_ok(rec != null, "world_main.tres loads")
	if rec != null:
		_ok(float(rec.radius_m) == 20000.0,
			"world_main's radius_m is 20000 (got %s)" % str(rec.radius_m))

	# --- S4: every call site names its stage --------------------------------
	var sites: Array = []
	var bad: Array = []
	for path in _gd_files(TEST_DIR):
		if path.get_file() == "test_stage_law.gd":
			continue  # this file's own doc examples name the shapes it refuses
		var text: String = _read(path)
		text = _strip_comments(text)
		var i: int = text.find(".boot(")
		while i >= 0:
			var open_paren: int = text.find("(", i)
			var close_paren: int = _matching(text, open_paren)
			if close_paren < 0:
				bad.append("%s: unbalanced .boot( call" % path)
			else:
				var args: String = text.substr(open_paren + 1, close_paren - open_paren - 1)
				var arity: int = _arity(args)
				sites.append("%s (%d)" % [path.get_file(), arity])
				if arity != 3:
					bad.append("%s: .boot(%s) takes %d argument(s), not 3" % [path.get_file(), args.strip_edges(), arity])
			i = text.find(".boot(", i + 1)
	_ok(sites.size() >= 30, "the scan saw the boot call sites (%d)" % sites.size())
	for b in bad:
		print("  ", b)
	_ok(bad.is_empty(), "every boot call site passes (tree, radius, world)")

	# --- S5: content tests stand on the shipped world -----------------------
	for name in CONTENT_TESTS:
		var t: String = _read(TEST_DIR.path_join(str(name) + ".gd"))
		_ok(t.contains(".boot_shipped(self)"),
			"%s stages on the SHIPPED world (boot_shipped)" % name)
		_ok(not t.contains(".boot(self, "),
			"%s does not hand-pick a radius (content is not a fixture)" % name)

	# --- S6: the arity checker can fail (the receipt that matters) ----------
	_ok(_arity("self") == 1, "control: .boot(self) reads as 1 argument")
	_ok(_arity("self, 100.0") == 2, "control: .boot(self, 100.0) reads as 2")
	_ok(_arity("self, HERO_STAGE_M, \"\"") == 3, "control: the named stage reads as 3")
	_ok(_arity("self, f(a, b), \"main\"") == 3, "control: a nested call's commas are not separators")

	print("=== %d passed, %d failed ===" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)


## Top-level commas + 1. A nested call's commas are inside a bracket depth and
## do not count (the stage law is about arguments, not about the text).
func _arity(args: String) -> int:
	var text: String = args.strip_edges()
	if text == "":
		return 0
	var depth: int = 0
	var n: int = 1
	var in_str: bool = false
	var quote: String = ""
	for i in range(text.length()):
		var c: String = text[i]
		if in_str:
			if c == quote:
				in_str = false
			continue
		match c:
			"\"":
				in_str = true
				quote = c
			"'":
				in_str = true
				quote = c
			"(", "[", "{":
				depth += 1
			")", "]", "}":
				depth -= 1
			",":
				if depth == 0:
					n += 1
	return n


func _matching(text: String, open_at: int) -> int:
	var depth: int = 0
	var in_str: bool = false
	var quote: String = ""
	for i in range(open_at, text.length()):
		var c: String = text[i]
		if in_str:
			if c == quote:
				in_str = false
			continue
		match c:
			"\"":
				in_str = true
				quote = c
			"'":
				in_str = true
				quote = c
			"(":
				depth += 1
			")":
				depth -= 1
				if depth == 0:
					return i
	return -1


## A doc comment may write `.boot(self)` as an example; only CODE is scanned.
## GDScript's `#` runs to end of line, so a line-wise strip is exact here.
func _strip_comments(text: String) -> String:
	var out: PackedStringArray = []
	for line in text.split("\n"):
		var hash_at: int = line.find("#")
		out.append(line if hash_at < 0 else line.substr(0, hash_at))
	return "\n".join(out)


func _gd_files(dir_path: String) -> Array:
	var out: Array = []
	var d := DirAccess.open(dir_path)
	if d == null:
		return out
	for f in d.get_files():
		if f.ends_with(".gd"):
			out.append(dir_path.path_join(f))
	for sub in d.get_directories():
		out.append_array(_gd_files(dir_path.path_join(sub)))
	return out


func _read(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	var text: String = f.get_as_text()
	f.close()
	return text


func _ok(cond: bool, what: String) -> void:
	if cond:
		_pass += 1
		print("  PASS  ", what)
	else:
		_fail += 1
		print("  FAIL  ", what)
