## test_pane_empty_word.gd - one state, one word, in every pane that shows it.
##
## Round 105 left this open: the character sheet's Titles tab read `[Empty]`
## for an unequipped title part while the standalone Titles pane read `[None]`
## for the same absence, and the two panes composed the SAME name preview onto
## different bases (`PlayerName` in the sheet, `YourName` in the pane). Two
## panes, two words, for one state is a vocabulary defect: a player has to
## learn both, and a screen reader reads out whichever pane it landed in.
##
## The fix is one owner -- `UIStyles.EMPTY_TEXT` and
## `UIStyles.PREVIEW_BASE_NAME` -- and every pane reads it. The gate pins that.
##
## Receipts:
##   1. OWNER   -- the two consts exist and carry the shipped words.
##   2. SCANNER -- the scan law can FAIL: a staged `[None]` line is found, a
##                 comment that mentions it is not, and a bare word is not.
##   3. SCAN    -- under `res://ui` no pane assigns `[None]` at all, and the
##                 `[Empty]` / `PlayerName` literals live ONLY in the owner.
##   4. WIRING  -- both title surfaces read the consts; neither keeps a copy.
##   5. LIVE    -- a mounted Titles pane with nothing equipped reads the one
##                 word in BOTH slots, and its preview uses the one base name.
##
##   sh ./scripts/godot_test_runner.sh test_pane_empty_word
##
## Exit 0 = every check holds.
extends SceneTree

const UIStyles = preload("res://ui/components/ui_styles.gd")
const TITLE_PANE := "res://ui/components/title_ui.gd"
const SHEET := "res://ui/components/character_panel.gd"
const OWNER := "res://ui/components/ui_styles.gd"
const UI_ROOT := "res://ui"
const MIN_CHECKS: int = 14

var _pass := 0
var _fail := 0


func _initialize() -> void:
	await process_frame
	_leg_owner()
	_leg_scanner_control()
	await _leg_scan()
	_leg_wiring()
	await _leg_live()
	print("PANE_EMPTY_WORD: %d passed, %d failed" % [_pass, _fail])
	if _pass < MIN_CHECKS and _fail == 0:
		print("FAIL: only %d checks ran, the gate needs at least %d (a leg died silently)"
			% [_pass, MIN_CHECKS])
		quit(2)
		return
	quit(0 if _fail == 0 else 1)


func _check(cond: bool, what: String) -> void:
	if cond:
		_pass += 1
		print("PASS: %s" % what)
	else:
		_fail += 1
		print("FAIL: %s" % what)


## THE SCAN LAW. A hit is a CODE line that carries the literal in quotes: a
## comment that names the word is documentation (and is how the fix explains
## itself), and a bare word with no quotes is not a literal at all.
static func code_literal_hits(src: String, literal: String) -> int:
	var needle := "\"%s\"" % literal
	var hits := 0
	for line in src.split("\n"):
		if line.strip_edges().begins_with("#"):
			continue
		if line.find(needle) != -1:
			hits += 1
	return hits


## 1. The owner carries the shipped words.
func _leg_owner() -> void:
	_check(UIStyles.EMPTY_TEXT == "[Empty]", "UIStyles.EMPTY_TEXT is %s" % UIStyles.EMPTY_TEXT)
	_check(UIStyles.PREVIEW_BASE_NAME == "PlayerName",
		"UIStyles.PREVIEW_BASE_NAME is %s" % UIStyles.PREVIEW_BASE_NAME)


## 2. The scan law can fail, and it distinguishes a comment from a literal.
func _leg_scanner_control() -> void:
	_check(code_literal_hits("\tlabel.text = \"[None]\"\n", "[None]") == 1,
		"the scanner finds a hand-typed [None]")
	_check(code_literal_hits("\tlabel.text = \"[Empty]\"\n", "[Empty]") == 1,
		"the scanner finds a hand-typed [Empty]")
	_check(code_literal_hits("## a pane used to say \"[None]\" here\n", "[None]") == 0,
		"a comment that names the word is not a literal")
	_check(code_literal_hits("\tlabel.text = [None]\n", "[None]") == 0,
		"an unquoted word is not a literal")


## 3. Every pane under res://ui reads the owner; the literals live in one file.
func _leg_scan() -> void:
	var files := _ui_sources()
	_check(files.size() > 30, "the scan read %d UI sources" % files.size())

	var none_files: Array = []
	var empty_files: Array = []
	var your_files: Array = []
	var player_files: Array = []
	for path in files.keys():
		var src: String = files[path]
		if code_literal_hits(src, "[None]") > 0:
			none_files.append(path)
		if code_literal_hits(src, "[Empty]") > 0:
			empty_files.append(path)
		if code_literal_hits(src, "YourName") > 0:
			your_files.append(path)
		if code_literal_hits(src, "PlayerName") > 0:
			player_files.append(path)

	_check(none_files.is_empty(), "no pane writes [None] any more (%s)" % str(none_files))
	_check(empty_files.size() == 1 and empty_files[0] == OWNER,
		"the empty word is authored once, in the owner (%s)" % str(empty_files))
	_check(your_files.is_empty(), "no pane authors the YourName base (%s)" % str(your_files))
	_check(player_files.size() == 1 and player_files[0] == OWNER,
		"the preview base is authored once, in the owner (%s)" % str(player_files))


## 4. Both title surfaces READ the consts, and the sheet has no copy of its own.
func _leg_wiring() -> void:
	var pane_src := FileAccess.get_file_as_string(TITLE_PANE)
	var sheet_src := FileAccess.get_file_as_string(SHEET)
	_check(pane_src.find("UIStyles.EMPTY_TEXT") != -1,
		"the Titles pane reads the one empty word")
	_check(sheet_src.find("UIStyles.EMPTY_TEXT") != -1,
		"the character sheet reads the one empty word")
	_check(sheet_src.find("const EMPTY_TEXT: String = UIStyles.EMPTY_TEXT") != -1,
		"the sheet's EMPTY_TEXT IS the owner's word, not a copy")
	_check(pane_src.find("UIStyles.PREVIEW_BASE_NAME") != -1,
		"the Titles pane previews onto the one base name")
	_check(sheet_src.find("UIStyles.PREVIEW_BASE_NAME") != -1,
		"the sheet previews onto the one base name")


## 5. A mounted pane, with nothing equipped, says the one word in both slots.
func _leg_live() -> void:
	var script: Script = load(TITLE_PANE)
	_check(script != null, "the Titles pane script loads")
	if script == null:
		return
	var pane: Node = script.new()
	root.add_child(pane)
	await process_frame
	await process_frame

	var prefix_label: Label = pane.get("_equipped_prefix_label")
	var suffix_label: Label = pane.get("_equipped_suffix_label")
	_check(prefix_label != null and suffix_label != null,
		"the pane built its prefix and suffix readouts")
	if prefix_label == null or suffix_label == null:
		pane.queue_free()
		return

	# A player the service has never seen: the pane must still speak its word
	# rather than drawing nothing or a stale one.
	pane.set("_player_id", "gate_pane_empty_word")
	pane.call("_update_equipped_display")
	_check(prefix_label.text == UIStyles.EMPTY_TEXT,
		"an unequipped prefix reads %s (got %s)" % [UIStyles.EMPTY_TEXT, prefix_label.text])
	_check(suffix_label.text == UIStyles.EMPTY_TEXT,
		"an unequipped suffix reads the same word (got %s)" % suffix_label.text)
	_check(prefix_label.text != "[None]", "the retired word is gone from the pane")

	pane.call("_update_preview")
	var preview: Label = pane.get("_preview_label")
	_check(preview != null and preview.text == UIStyles.PREVIEW_BASE_NAME,
		"an untitled preview is the one base name (got %s)"
			% (preview.text if preview != null else "<no label>"))

	pane.queue_free()


## Every `.gd` file under res://ui, path -> contents.
func _ui_sources() -> Dictionary:
	var out: Dictionary = {}
	_walk(UI_ROOT, out)
	return out


func _walk(dir_path: String, out: Dictionary) -> void:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return
	for file_name in dir.get_files():
		if not file_name.ends_with(".gd"):
			continue
		var path := "%s/%s" % [dir_path, file_name]
		out[path] = FileAccess.get_file_as_string(path)
	for sub in dir.get_directories():
		_walk("%s/%s" % [dir_path, sub], out)
