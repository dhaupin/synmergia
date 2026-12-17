## test_settings_panel_options - the Settings panel's authored surface, gated.
##
## The panel is built at runtime, so a row whose key is unknown, whose option
## list is a private literal, or whose key some other system reads can ship
## without a single compile error. That is how the Graphics tab accumulated
## twelve controls that saved a value and changed nothing, and how two sliders
## ended up labelled "UI Text Scale".
##
## Five legs, all measured on the REAL instantiated panel:
##   1. SHAPE -- every key the Graphics tab authors is in
##      AccountSettingsData.KEYS (a key outside the shape is not a setting; the
##      validator refuses it and the write lands nowhere).
##   2. RECORD -- every preset-backed dropdown's items are
##      GraphicsPresetsData.labels(list), in order, and no registered dropdown
##      is empty (an empty OptionButton reads like a broken control).
##   3. SCALES -- ui_scale (whole interface) and ui_text_scale (text inside it)
##      are both authored and do NOT share a label.
##   4. READERS -- every Graphics-tab key appears in at least one file outside
##      this panel that actually reads settings, with a synthetic-key negative
##      control so the gate cannot pass by accident.
##
## No row label may be reused anywhere in the panel (leg 3's general form).
##
##   sh ./scripts/godot_test_runner.sh test_settings_panel_options -j 1
##
## Exit 0 = all checks pass. Failures print FAIL lines and exit 1.
extends SceneTree

const PanelPath := "res://ui/components/settings_panel.gd"
const PresetsPath := "res://core/schemas/graphics_presets_data.gd"
const SettingsShape := preload("res://core/schemas/account_settings_data.gd")

## Files that mention a key without being its READER. The shape declares the
## key, PlayerConfig defines the accessor and holds a category table, and this
## panel authors the row -- none of them consume the value.
const NOT_READERS := [
	"ui/components/settings_panel.gd",
	"core/schemas/account_settings_data.gd",
	"core/services/player_config.gd",
]

## A group of keys whose reader is a PAIR of files rather than one: a keybind
## literal lives in the law table (which action it drives) while the reading
## happens in InputManager (which binds and rebinds the action), so neither
## file contains the literal AND the read. Naming the chain is honest; loosening
## the predicate to "mentions accounts somewhere" would not be.
const READER_CHAINS := {
	"key_": ["core/input/keybind_law.gd", "core/autoload/input_manager.gd"],
}

## Preset list -> the setting key its dropdown saves. This mapping is what the
## record is FOR, so the test names it: a row built from the wrong list would
## otherwise be indistinguishable from a row built from the right one.
const LIST_FOR_KEY := {
	"resolution": "resolutions",
	"graphics_quality": "quality_tiers",
	"window_mode": "window_modes",
	"shadow_quality": "shadow_tiers",
	"antialiasing": "aa_modes",
}

const GRAPHICS_CONTAINER := "Category_Graphics"

var _pass := 0
var _fail := 0
var _panel: Node = null
var _keys: Array = []
var _controls: Dictionary = {}
var _files: Array = []
var _source_cache: Dictionary = {}
var _reader_cache: Dictionary = {}


func _initialize() -> void:
	print("=== SETTINGS PANEL OPTIONS ===")
	await process_frame
	_panel = load(PanelPath).new()
	root.add_child(_panel)
	await process_frame
	await process_frame
	if _panel == null or not is_instance_valid(_panel):
		_ok("the SettingsPanel instantiates", false)
		_finish()
		return
	_keys = _panel.get("_setting_keys")
	_controls = _panel.get("_setting_controls")
	if _keys == null:
		_keys = []
	if _controls == null:
		_controls = {}
	_ok("the panel registers its settings", _keys.size() > 0, "%d keys" % _keys.size())
	if _keys.is_empty():
		_finish()
		return
	_test_preset_record()
	await _test_refusal_path()
	_test_shape()
	_test_scale_rows()
	_test_dead_write_gate()
	_test_unique_labels()
	_test_categories()
	_test_scroll_hint()
	_finish()


func _ok(label: String, cond: bool, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("  ok    %s  %s" % [label, detail])
	else:
		_fail += 1
		print("  FAIL  %s  %s" % [label, detail])


## --- the panel's own bookkeeping -------------------------------------------

## Keys the panel authors in the Graphics tab, derived from WHERE the control
## lives (not from a list this test keeps): the category container is the
## authority for which tab a row belongs to.
func _graphics_keys() -> Array:
	var out: Array = []
	for key in _keys:
		if _category_of(str(key)) == GRAPHICS_CONTAINER:
			out.append(str(key))
	return out


func _category_of(key: String) -> String:
	var info: Dictionary = _controls.get(key, {})
	var ctrl = info.get("control")
	if ctrl == null or not is_instance_valid(ctrl):
		return ""
	var node: Node = ctrl
	while node != null:
		var n := String(node.name)
		if n.begins_with("Category_"):
			return n
		node = node.get_parent()
	return ""


## The text of the row's first Label (the setting's name). Value readouts are
## additional Labels, so the first one is the authored name.
func _row_label(key: String) -> String:
	var info: Dictionary = _controls.get(key, {})
	var ctrl = info.get("control")
	if ctrl == null or not is_instance_valid(ctrl):
		return ""
	var row: Node = ctrl.get_parent()
	if row == null:
		return ""
	for child in row.get_children():
		if child is Label:
			return String((child as Label).text)
	return ""


## --- leg 1 / 2: the record the dropdowns are built from ---------------------

func _preset_labels(list_name: String) -> PackedStringArray:
	if not ResourceLoader.exists(PresetsPath):
		return PackedStringArray()
	var script = load(PresetsPath)
	if script == null:
		return PackedStringArray()
	return script.labels(list_name)


func _test_preset_record() -> void:
	print("--- the graphics preset record is the option lists' ONE source ---")
	for list_name in LIST_FOR_KEY.values():
		var labels := _preset_labels(String(list_name))
		_ok("preset list '%s' resolves" % str(list_name), labels.size() > 0,
			"%d option(s)" % labels.size())

	# A refusal row is NOT registered, so an unresolved record would silently
	# shrink the Graphics tab. Name the missing rows instead.
	var unregistered: Array = []
	for key in LIST_FOR_KEY:
		if not _controls.has(key):
			unregistered.append(str(key))
	_ok("all five preset-backed rows are registered", unregistered.is_empty(),
		"missing: %s" % ", ".join(unregistered))

	for key in LIST_FOR_KEY:
		var list_name: String = str(LIST_FOR_KEY[key])
		var labels := _preset_labels(list_name)
		if labels.is_empty():
			continue
		var info: Dictionary = _controls.get(key, {})
		var ctrl = info.get("control")
		if ctrl == null or not (ctrl is OptionButton):
			_ok("%s is a dropdown" % key, false, "control=%s" % str(ctrl))
			continue
		var dropdown: OptionButton = ctrl
		_ok("%s has one item per '%s' label" % [key, list_name],
			dropdown.item_count == labels.size(),
			"%d items, %d labels" % [dropdown.item_count, labels.size()])
		var mismatched: Array = []
		for i in range(mini(dropdown.item_count, labels.size())):
			if dropdown.get_item_text(i) != labels[i]:
				mismatched.append("%d:'%s'!='%s'" % [i, dropdown.get_item_text(i), labels[i]])
		_ok("%s reads its labels from the record, in order" % key, mismatched.is_empty(),
			", ".join(mismatched))

	# An empty dropdown is a control with no choices; nothing may ship one.
	var empty: Array = []
	for key in _controls:
		var c = _controls[key].get("control")
		if c is OptionButton and (c as OptionButton).item_count == 0:
			empty.append(str(key))
	_ok("no registered dropdown is empty", empty.is_empty(), ", ".join(empty))


## The record EXISTS today, so the refusal path can only be proved by asking
## for a list it does not have. A missing record must never leave an empty
## OptionButton on screen, and a refused row must not register a setting that
## then reads a default nobody authored.
func _test_refusal_path() -> void:
	print("--- an unresolved preset list refuses the row, by name ---")
	var scratch := VBoxContainer.new()
	_panel.add_child(scratch)
	var keys_before: int = _keys.size()
	_panel._add_preset_dropdown(scratch, "zzz_no_such_list", "zzz_refused_setting", "Bogus:", 0)
	await process_frame
	var refusal: Label = scratch.find_child("PresetRefusal", true, false) as Label
	_ok("a missing preset list refuses the row", refusal != null)
	_ok("the refusal names the list it could not read",
		refusal != null and refusal.text.contains("zzz_no_such_list"),
		refusal.text if refusal != null else "<no refusal label>")
	_ok("a refused row registers no setting", _keys.size() == keys_before,
		"%d -> %d keys" % [keys_before, _keys.size()])
	var empty: Array = []
	for child in scratch.get_children():
		if child is OptionButton and (child as OptionButton).item_count == 0:
			empty.append(String(child.name))
	_ok("no empty dropdown is built for a refused list", empty.is_empty(), ", ".join(empty))
	scratch.queue_free()
	await process_frame


## --- leg 1: every Graphics key is a real setting ---------------------------

func _test_shape() -> void:
	print("--- every key the panel authors is a real setting ---")
	var graphics_keys := _graphics_keys()
	_ok("the Graphics tab is attributed", graphics_keys.size() > 0,
		"%d key(s)" % graphics_keys.size())

	# The whole panel, not one tab: a key outside the shape is not a setting at
	# all -- PlayerConfig stores it, and the record validator refuses it, so the
	# value lands nowhere a reader can be given.
	var outside: Array = []
	for key in _keys:
		if not SettingsShape.KEYS.has(str(key)):
			outside.append(str(key))
	_ok("every panel key is in AccountSettingsData.KEYS", outside.is_empty(),
		"outside the shape (%d of %d): %s" % [outside.size(), _keys.size(), ", ".join(outside)])


## --- leg 3: two scale concepts, two names ----------------------------------

func _test_scale_rows() -> void:
	print("--- interface scale and text scale are two names ---")
	_ok("both scale settings are authored",
		_controls.has("ui_scale") and _controls.has("ui_text_scale"))
	var interface_label := _row_label("ui_scale")
	var text_label := _row_label("ui_text_scale")
	_ok("the two scale rows do not share a label", interface_label != text_label,
		"'%s' vs '%s'" % [interface_label, text_label])
	_ok("the interface scale says what it scales",
		interface_label.to_lower().contains("interface"), interface_label)
	_ok("the text scale says what it scales",
		text_label.to_lower().contains("text"), text_label)
	_ok("the interface scale lives in the Graphics tab",
		_category_of("ui_scale") == GRAPHICS_CONTAINER, _category_of("ui_scale"))


## --- leg 4: the dead-write gate -------------------------------------------

## A key has a reader when some file outside this panel mentions it AND does
## the reading (calls get_account_setting or listens to setting_changed). That
## second half is what keeps a category table or a schema from counting as a
## consumer.
func _has_reader(key: String) -> bool:
	if _reader_cache.has(key):
		return bool(_reader_cache[key])
	for prefix in READER_CHAINS:
		if key.begins_with(String(prefix)):
			var read := false
			for path in READER_CHAINS[prefix]:
				var chain_text := _source("res://" + String(path))
				if chain_text.contains("get_account_setting(") or chain_text.contains("setting_changed"):
					read = true
					break
			_reader_cache[key] = read
			return read
	var needle := "\"%s\"" % key
	var found := false
	for path in _gd_files():
		var rel: String = String(path).replace("res://", "")
		if NOT_READERS.has(rel) or rel.begins_with("tests/"):
			continue
		var text := _source(String(path))
		if not text.contains(needle):
			continue
		if text.contains("get_account_setting(") or text.contains("setting_changed"):
			found = true
			break
	_reader_cache[key] = found
	return found


func _test_dead_write_gate() -> void:
	print("--- every panel key reaches a reader ---")
	var dead: Array = []
	for key in _keys:
		if not _has_reader(str(key)):
			dead.append(str(key))
	_ok("every panel key has a reader outside this panel", dead.is_empty(),
		"no reader: %s" % ", ".join(dead))
	# The negative control: if this passed, the predicate is matching nothing.
	_ok("the gate refuses a key no one reads (negative control)",
		not _has_reader("zzz_no_such_setting"))


## --- every row label is unique --------------------------------------------

func _test_unique_labels() -> void:
	print("--- no setting is offered under a name another setting uses ---")
	var seen: Dictionary = {}
	var duplicates: Array = []
	for key in _keys:
		var text := _row_label(str(key))
		if text.is_empty():
			continue
		if seen.has(text):
			duplicates.append(text)
		seen[text] = true
	_ok("no row label is reused across the panel", duplicates.is_empty(),
		"%d label(s), duplicated: %s" % [seen.size(), ", ".join(duplicates)])


## --- filesystem helpers ---------------------------------------------------

func _gd_files() -> Array:
	if not _files.is_empty():
		return _files
	_files = []
	_walk("res://")
	return _files


func _walk(dir_path: String) -> void:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return
	dir.list_dir_begin()
	var entry := dir.get_next()
	while entry != "":
		if entry.begins_with("."):
			entry = dir.get_next()
			continue
		var full: String = dir_path + entry if dir_path.ends_with("/") else dir_path + "/" + entry
		if dir.current_is_dir():
			_walk(full)
		elif entry.ends_with(".gd"):
			_files.append(full)
		entry = dir.get_next()
	dir.list_dir_end()


func _source(path: String) -> String:
	if _source_cache.has(path):
		return String(_source_cache[path])
	var text := ""
	var f := FileAccess.open(path, FileAccess.READ)
	if f != null:
		text = f.get_as_text()
	_source_cache[path] = text
	return text


## 6. CATEGORIES -- every Category in the enum has a tab, a container, and
## content in it. The tab bar, the containers and the population used to be
## three separate lists; a category added to one and not the others opened a
## tab onto nothing, and nothing failed.
func _test_categories() -> void:
	var cats: Dictionary = _panel.get("Category")
	var expected: int = cats.size() if cats is Dictionary else 0
	_ok("the panel declares its Category enum", expected > 0, str(expected))
	var containers: Dictionary = _panel.get("_category_containers")
	_ok("one container per Category", containers.size() == expected,
		"%d containers, %d categories" % [containers.size(), expected])
	var tab_bar: Node = _panel.get_node_or_null("Panel/Main/TabBar/TabBar")
	_ok("the tab row exists", tab_bar != null)
	if tab_bar == null:
		return
	_ok("one tab per Category", tab_bar.get_child_count() == expected,
		"%d tabs, %d categories" % [tab_bar.get_child_count(), expected])
	for id in containers:
		var container: Node = containers[id]
		_ok("Category %s has content" % str(cats.find_key(id)),
			container != null and container.get_child_count() > 0,
			"%d children" % (container.get_child_count() if container != null else -1))


## 7. SCROLL HINT -- the overflow arrow is a compact centred chip, not a
## full-width bar. A full-width Button with one letter in the middle read as a
## broken dropdown across the bottom of Settings (1280x720 frame).
func _test_scroll_hint() -> void:
	print("--- the scroll hint is a compact centred chip ---")
	var frame: Node = _panel.find_child("CategoryScroll", true, false)
	_ok("the settings body rides a ScrollFrame", frame != null)
	if frame == null:
		return
	var down: Button = null
	for child in frame.get_children():
		if child is Button and String((child as Button).text) == "v":
			down = child as Button
			break
	_ok("the down hint exists", down != null)
	if down == null:
		return
	_ok("the down hint is bounded in width (not a full-width bar)",
		down.custom_minimum_size.x > 0.0 and down.custom_minimum_size.x <= 96.0,
		"min width %.0f" % down.custom_minimum_size.x)
	_ok("the down hint is centred, not stretched",
		down.size_flags_horizontal == Control.SIZE_SHRINK_CENTER,
		"flags %d" % down.size_flags_horizontal)
	_ok("the down hint is a quiet ghost chip",
		down.theme_type_variation == "GhostButton", down.theme_type_variation)


func _finish() -> void:
	if _panel != null and is_instance_valid(_panel):
		_panel.queue_free()
	print("=== SETTINGS PANEL OPTIONS SUMMARY: %d passed, %d failed ===" % [_pass, _fail])
	if _pass == 0:
		print("FAIL: no assertions ran")
		quit(1)
		return
	quit(0 if _fail == 0 else 1)
