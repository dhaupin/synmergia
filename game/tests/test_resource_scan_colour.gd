extends SceneTree

# test_resource_scan_colour - THE DATA RECORD'S COMMENT LAW.
#
# Run: godot --headless --path game --script res://tests/test_resource_scan_colour.gd
#
# WHY THIS EXISTS: every boot printed
#     ERROR: Invalid color code: #.
#        at: html (core/math/color.cpp:361)
#        [0] load_dir (res://core/frame/srv/resource_scan.gd:42)
#        [1] _scan_directory (res://core/services/data_service.gd:198)
#        [2] load_world_content (res://core/services/data_service.gd:1009)
# Two rounds of lanes called it "pre-existing and unrelated", so nobody read it.
#
# THE CAUSE, MEASURED on 2026-12-12 (Godot 4.7.2, `godot --headless --quit`):
# a comment line inside a text `.tres` that ENDS with an equals sign. The
# Variant parser reads it as an unfinished assignment, prints the colour error,
# and can lose the record. The measured pairs, each one file loaded alone:
#     "# a ="                        -> ERROR + load() returns null
#     "# a = 1"                      -> silent, loads
#     "# 11/20000 = 0.00055 rad, and 15/20000 ="  -> ERROR + null
#     the same line without the last "="          -> silent, loads
# A comment line before the first `[section]` header also errors (the parser
# has no section to attach it to). No other comment shape failed: a lone "#",
# a "#192" in the text, backticks, and a comment between two properties are all
# silent.
#
# THE SHIPPED RECORD (`data/world_content/world_content_main.tres`) carried one
# such line (a wrapped arithmetic note, "and 15/20000 ="), so the whole tree
# reported it on every boot -- and that is the noise that hides the next real
# error. The note now reads "gives 0.00075 rad" and the boot is clean:
# `godot --headless --path game --quit` -> 0 "Invalid color code" lines.
#
# The scanner in resource_scan.gd was NOT at fault: it only calls load(). This
# gate pins both halves -- the comment law over every shipped `.tres`, and a
# real load sweep of the same records through the ONE frame scanner.

const ResourceScan = preload("res://core/frame/srv/resource_scan.gd")
const DATA_ROOT := "res://data"

var _ok := 0
var _fail := 0

func _init() -> void:
	print("--- RESOURCE SCAN COLOUR (a data record's comment lines) ---")
	_test_comment_law()
	_test_text_controls()
	_test_load_sweep()
	_test_colour_values()
	print("--- RESULTS: %d passed, %d failed ---" % [_ok, _fail])
	quit(0 if _fail == 0 else 1)

func _check(cond: bool, label: String) -> void:
	if cond:
		_ok += 1
		print("  ok  %s" % label)
	else:
		_fail += 1
		print("  FAIL %s" % label)

## Every fault in one `.tres` TEXT: a comment before the first section header,
## or a comment line whose last non-space character is "=".
func _faults_in_text(path: String, text: String) -> Array[String]:
	var faults: Array[String] = []
	var saw_section := false
	var lines := text.split("\n")
	for i in range(lines.size()):
		var raw := lines[i]
		if raw.begins_with("["):
			saw_section = true
			continue
		var stripped := raw.strip_edges()
		if not stripped.begins_with("#"):
			continue
		if not saw_section:
			faults.append("%s:%d a comment line before the first [section] header" % [path, i + 1])
			continue
		if stripped.ends_with("="):
			faults.append("%s:%d a comment line ends with '='" % [path, i + 1])
	return faults

func _tres_paths() -> Array[String]:
	var out: Array[String] = []
	for path in ResourceScan.list_resources(DATA_ROOT):
		if path.ends_with(".tres"):
			out.append(path)
	return out

func _test_comment_law() -> void:
	print("  -- the comment law over every shipped .tres --")
	var paths := _tres_paths()
	var faults: Array[String] = []
	var comment_lines := 0
	for path in paths:
		var text := FileAccess.get_file_as_string(path)
		if text == "":
			continue
		for line in text.split("\n"):
			if line.strip_edges().begins_with("#"):
				comment_lines += 1
		faults.append_array(_faults_in_text(path, text))
	_check(paths.size() > 100, "the sweep found %d .tres records under %s" % [paths.size(), DATA_ROOT])
	_check(comment_lines > 0, "the records carry %d comment lines (the law has something to judge)" % comment_lines)
	for fault in faults:
		print("  [FAULT] %s" % fault)
	_check(faults.is_empty(), "no data record carries a comment line the parser chokes on")

	# The record that carried the fault really is in the sweep: a gate that
	# silently stopped scanning the family would pass for the wrong reason.
	var main_path := "res://data/world_content/world_content_main.tres"
	var swept := false
	for path in paths:
		if path == main_path:
			swept = true
	_check(swept, "the sweep includes %s (the record the boot error named)" % main_path)

func _test_text_controls() -> void:
	print("  -- negative controls (a law that never fires is not a law) --")
	var bad := "[gd_resource type=\"Resource\" format=3]\n\n[resource]\nid = \"ctrl\"\n# a note =\n"
	var good := "[gd_resource type=\"Resource\" format=3]\n\n[resource]\nid = \"ctrl\"\n# a note = 1\n"
	var lone := "[gd_resource type=\"Resource\" format=3]\n\n[resource]\nid = \"ctrl\"\n#\n"
	var header_bad := "# a note\n[gd_resource type=\"Resource\" format=3]\n\n[resource]\nid = \"ctrl\"\n"
	var bad_faults := _faults_in_text("ctrl_bad.tres", bad)
	var good_faults := _faults_in_text("ctrl_good.tres", good)
	var lone_faults := _faults_in_text("ctrl_lone.tres", lone)
	var header_faults := _faults_in_text("ctrl_header.tres", header_bad)
	_check(bad_faults.size() == 1, "a comment ending with '=' is flagged once (got %d)" % bad_faults.size())
	_check(bad_faults.size() == 1 and bad_faults[0].contains("ends with '='"), "the flag names the '=' shape")
	_check(good_faults.is_empty(), "a comment with a value after '=' is not flagged")
	_check(lone_faults.is_empty(), "a lone '#' comment is not flagged (measured silent)")
	_check(header_faults.size() == 1, "a comment before the first section is flagged once (got %d)" % header_faults.size())

func _test_load_sweep() -> void:
	print("  -- a real load of every data record --")
	var broken: Array[String] = []
	var loaded := 0
	for path in _tres_paths():
		var res: Resource = load(path)
		if res == null:
			broken.append(path)
		else:
			loaded += 1
	for path in broken:
		print("  [BROKEN] %s (load() returned null)" % path)
	_check(loaded > 100, "load() resolved %d data records" % loaded)
	_check(broken.is_empty(), "every data record loads (a failing one loses its rows silently)")

func _test_colour_values() -> void:
	print("  -- the record that carries colours --")
	var main_path := "res://data/world_content/world_content_main.tres"
	var res: Resource = load(main_path)
	_check(res != null, "world_content_main loads")
	if res == null:
		return
	_check(str(res.get("id")) == "main", "it is the main world's record (id 'main')")
	var rows: Array = res.get("biomes")
	var with_colour := 0
	for row in rows:
		if row is Dictionary and (row as Dictionary).has("ground_color"):
			var col = (row as Dictionary)["ground_color"]
			if col is Color:
				with_colour += 1
	_check(rows.size() == 17, "all 17 biome rows survived the load (got %d)" % rows.size())
	_check(with_colour == rows.size(), "every biome row keeps a Color ground_color (%d of %d)" % [with_colour, rows.size()])
	var enemies: Array = res.get("enemy_batches")
	var structures: Array = res.get("structures")
	_check(enemies.size() == 4, "the enemy roster keeps its 4 rows (got %d)" % enemies.size())
	_check(structures.size() == 4, "the structure roster keeps its 4 rows (got %d)" % structures.size())
