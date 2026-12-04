## test_absolute_path_lint.gd - no MACHINE-SPECIFIC absolute path in a
## tracked file (#190, from labs/OSS-AUDIT.md).
##
## A path like `/home/<someone>/project/game` only resolves on the machine
## that wrote it: a clone on another box, a CI runner, or a contributor's
## laptop gets a "file not found" (or worse, silently reads a stranger's
## tree). The audit scanned for these once by hand; nothing enforced it, so
## it drifted back. This is the gate.
##
## Two classes, because they are two different mistakes:
##
##   FATAL  a HOME path -- `/home/<name>/`, `/Users/<name>/`, `C:\Users\`.
##          Nobody's home directory belongs in a repository, ever. The only
##          legitimate hit is the CI runner's own home (/home/runner) written
##          by a workflow, and the append-only session archive that records
##          where a past session ran; both are allowlisted by PREFIX with a
##          reason below.
##
##   FATAL  `/tmp/` inside NON-TEST game code. A test or a doc may name
##          where the runner writes its logs; a shipped script must not
##          assume a temp path. (The kitchen-sink lint already reports these
##          as a warning; this is the ratchet that makes it stick.)
##
## Receipts required by the issue: this passes on the tree, and it FAILS on a
## fixture file holding `/home/<someone>/project` (a lint that cannot fail
## proves nothing), so the fixture legs below are the point, not decoration.
##
## Tracked files only (`git ls-files`), so untracked local scratch never
## fails the gate; when git is unavailable the tree is walked instead.
extends SceneTree

## Any home directory. The lookbehind keeps `foo/bar/home-parts/x/` out of it and
## keeps a URL's path segment (`example.com/home/about/`) from matching.
const HOME_RE_TEXT: String = "(?<![-A-Za-z0-9_.])/(?:home|Users)/[A-Za-z0-9_.-]+/"
const WIN_RE_TEXT: String = "[A-Za-z]:(?:\\\\+|/)+Users(?:\\\\+|/)[A-Za-z0-9_. -]+"
const TMP_RE_TEXT: String = "(?<![-A-Za-z0-9_.])/tmp/"

## Reads as text. Anything else (art, audio, models, packs) is skipped: a
## binary cannot carry a path a human would type, and decoding it is noise.
const TEXT_EXT: Array = [
	".gd", ".tscn", ".tres", ".godot", ".cfg", ".md", ".sh", ".bash",
	".yml", ".yaml", ".toml", ".json", ".js", ".cjs", ".mjs", ".ts",
	".py", ".txt", ".conf", ".ini", ".xml", ".html", ".css", ".editorconfig",
	".gitignore", ".gitattributes", ".dockerignore", ".env.example",
]

## Dirs that are never part of the repository's own text.
const SKIP_DIRS: Array = [".git", ".godot", "node_modules", "addons", "__pycache__", ".venv", ".import"]

## path prefix -> why this file is allowed to name a real machine's path.
## A prefix must end with "/" so a file name can never be a prefix.
const ALLOW: Array = [
	{
		"prefix": ".github/workflows/",
		"why": "the CI runner's own home is /home/runner and that is where the job installs Godot",
	},
	{
		"prefix": "labs/TASKS_ARCHIVE.md",
		"why": "append-only session history: it records where past sessions actually ran (rewriting it would falsify the log)",
	},
	{
		"prefix": "labs/AGENTS_LOG.md",
		"why": "append-only round log: same reason as TASKS_ARCHIVE.md",
	},
	{
		"prefix": "scripts/cairn_recover.sh",
		"why": "that script's job is to PROBE the conventional install locations (a fallback list, not an assumption)",
	},
]

## The fixtures are COMPOSED, never written out: this file is itself a
## tracked text file, so a literal sample path here would be the very hit
## the gate exists to catch (and it would fail on itself).

var _pass := 0
var _fail := 0
var _home_rx: RegEx = RegEx.create_from_string(HOME_RE_TEXT)
var _win_rx: RegEx = RegEx.create_from_string(WIN_RE_TEXT)
var _tmp_rx: RegEx = RegEx.create_from_string(TMP_RE_TEXT)


func _initialize() -> void:
	print("=== ABSOLUTE PATH LINT (#190) ===")
	var repo: String = _repo_root()
	print("repo: ", repo)

	# --- the gate can fail (the receipt that matters) ----------------------
	var fixture: String = "user://abs_path_probe/probe.gd"
	DirAccess.make_dir_recursive_absolute("user://abs_path_probe")
	var f := FileAccess.open(fixture, FileAccess.WRITE)
	if f == null:
		_fail_leg("write the fixture %s" % fixture)
	else:
		f.store_line("\tvar p := \"" + _fixture("home") + "\"")
		f.close()
		var on_disk: String = _scan_file_abs(ProjectSettings.globalize_path(fixture), "probe.gd")
		_assert(on_disk != "",
			"FAILS on a temp file holding %s (got: %s)" % [_fixture("home"), on_disk])
	DirAccess.remove_absolute(ProjectSettings.globalize_path(fixture))

	# --- the other shapes, as lines (cheap and exact) ----------------------
	_assert(_scan_file_line("game/core/x.gd", _fixture("macos")) != "",
		"catches a macOS home path")
	_assert(_scan_file_line("scripts/x.sh", _fixture("windows")) != "",
		"catches a Windows user path")
	_assert(_scan_file_line("game/core/x.gd", "\tvar dir := \"/tmp/syn_probe\"") != "",
		"catches /tmp in shipped game code")
	_assert(_scan_file_line("game/tests/test_x.gd", "\tvar dir := \"/tmp/syn_probe\"") == "",
		"/tmp is legal in a test (that is where the runner writes logs)")
	_assert(_scan_file_line("labs/prd-x.md", "logs land in `/tmp/syn_*.log`") == "",
		"/tmp is legal in docs")
	_assert(_scan_file_line("game/core/x.gd", "\tvar u := \"https://example.com/home/about/\"") == "",
		"a URL path segment is not a home directory")

	# --- the real tree -----------------------------------------------------
	var files: Array = _tracked_files(repo)
	_assert(files.size() > 500, "the scan saw the repository (%d tracked files)" % files.size())
	var hits: Array = []
	for rel in files:
		var abs_path: String = repo.path_join(str(rel)).simplify_path()
		if not _is_text(str(rel)):
			continue
		if _allowed(str(rel)):
			continue
		var hit: String = _scan_file_abs(abs_path, str(rel))
		if hit != "":
			hits.append(hit)
	for i in range(mini(10, hits.size())):
		print("  ", hits[i])
	_assert(hits.is_empty(), "no machine-specific absolute path in %d tracked text files" % files.size())

	# --- the allowlist is a claim, so test it ------------------------------
	# A prefix that no longer covers a real hit is dead weight: it would
	# silently excuse a NEW path in that file. Every entry must still be
	# covering something today.
	var live := {}
	for a in ALLOW:
		live[str(a["prefix"])] = false
	for rel in files:
		if not _is_text(str(rel)) or not _allowed(str(rel)):
			continue
		var hit: String = _scan_file_abs(repo.path_join(str(rel)).simplify_path(), str(rel))
		if hit == "":
			continue
		for a in ALLOW:
			if str(rel).begins_with(str(a["prefix"])):
				live[str(a["prefix"])] = true
	var dead: Array = []
	for prefix in live:
		if not bool(live[prefix]):
			dead.append(str(prefix))
	_assert(dead.is_empty(), "every allowlist entry still covers a real hit (%d entries, dead: %s)" % [ALLOW.size(), str(dead)])

	print("AbsolutePathLint: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)


## One file on disk, scanned line by line. Returns "" or "path:line: match".
func _scan_file_abs(abs_path: String, rel: String) -> String:
	var f := FileAccess.open(abs_path, FileAccess.READ)
	if f == null:
		return ""
	var n: int = 0
	while not f.eof_reached():
		var line: String = f.get_line()
		n += 1
		var hit: String = _scan_file_line(rel, line)
		if hit != "":
			f.close()
			return "%s:%d: %s" % [rel, n, hit]
	f.close()
	return ""


## The rule, on one line of one file. Returns "" when the line is clean.
func _scan_file_line(rel: String, line: String) -> String:
	if line.strip_edges() == "":
		return ""
	var home := _home_rx.search(line)
	if home != null:
		return home.get_string(0)
	var win := _win_rx.search(line)
	if win != null:
		return win.get_string(0)
	if _is_game_code(rel):
		var tmp := _tmp_rx.search(line)
		if tmp != null:
			return tmp.get_string(0)
	return ""


## A sample machine path, assembled at runtime (see the note on ALLOW).
func _fixture(kind: String) -> String:
	match kind:
		"home":
			return "/" + "home" + "/" + "someone" + "/project/game"
		"macos":
			return "\tload(\"/" + "Users" + "/" + "someone" + "/work/a.tres\")"
		"windows":
			return "GODOT=\"C:" + "\\" + "Users" + "\\" + "someone" + "\\Godot\\godot.exe\""
	return ""


## Shipped game code = a .gd under game/ that is not a test.
func _is_game_code(rel: String) -> bool:
	return rel.begins_with("game/") and rel.ends_with(".gd") and not rel.begins_with("game/tests/")


func _is_text(rel: String) -> bool:
	var low: String = rel.to_lower()
	for ext in TEXT_EXT:
		if low.ends_with(str(ext)):
			return true
	var base: String = low.get_file()
	return base == "dockerfile" or base == "makefile" or base == ".gitignore"


func _allowed(rel: String) -> bool:
	for a in ALLOW:
		if rel.begins_with(str(a["prefix"])):
			return true
	return false


func _repo_root() -> String:
	return ProjectSettings.globalize_path("res://").path_join("..").simplify_path()


## `git ls-files` -- the tracked set, which is what the issue means. When git
## is missing (a stripped sandbox) the tree is walked: slower, and it can see
## untracked scratch, but it still catches a path that would be committed.
func _tracked_files(repo: String) -> Array:
	var raw: Array = []
	var code: int = OS.execute("git", ["-C", repo, "ls-files"], raw, true)
	if code == 0 and not raw.is_empty():
		var files: Array = []
		for entry in raw:
			for piece in str(entry).split("\n", false):
				var t: String = str(piece).strip_edges()
				if t != "":
					files.append(t)
		if files.size() > 0:
			return files
	var walked: Array = []
	_walk(repo, "", walked)
	return walked


func _walk(repo: String, rel_dir: String, out: Array) -> void:
	var abs_dir: String = repo.path_join(rel_dir) if rel_dir != "" else repo
	var d := DirAccess.open(abs_dir)
	if d == null:
		return
	d.list_dir_begin()
	var name: String = d.get_next()
	while name != "":
		if name in SKIP_DIRS:
			name = d.get_next()
			continue
		var rel: String = name if rel_dir == "" else rel_dir.path_join(name)
		if d.current_is_dir():
			_walk(repo, rel, out)
		else:
			out.append(rel)
		name = d.get_next()
	d.list_dir_end()


func _assert(cond: bool, label: String) -> void:
	if cond:
		_pass += 1
		print("PASS: ", label)
	else:
		_fail += 1
		print("FAIL: ", label)


func _fail_leg(label: String) -> void:
	_fail += 1
	print("FAIL: ", label)
