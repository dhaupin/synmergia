## test_settings_take_effect.gd - a setting that saves must be a setting that ACTS.
##
## The repo's worst settings defect class is a value that is WRITTEN and read by
## nobody: `reduce_motion`, `high_contrast` and `ui_text_scale` all shipped that
## way once. Round 76 measured the same class one step further in: the key has a
## reader, but no LIVE path, so the write reaches the record and nothing on screen
## changes until the thing is rebuilt (`player_nameplates` was the last one).
##
## Receipts:
##   1. CENSUS -- every key the Settings panel registers is declared by the shape
##      (`AccountSettingsData.KEYS`) AND named by at least one file outside the
##      panel, the shape, the defaults record and the tests. A key with no reader
##      is a dead write; a key with no shape entry is a value no validator takes.
##   2. EFFECT -- for the keys that can be measured on this host, a write changes
##      the real reader: mute, reduce motion, high contrast, UI text scale, the
##      graphics UI scale, and a nameplate that was already drawn.
##   3. NEGATIVE CONTROLS -- a key outside the shape stays outside it, and the
##      nameplate apply puts the plate back when the toggle returns.
##
## Every value is restored at the end, so a later test sees the shipped record.
##
##   sh ./scripts/godot_test_runner.sh test_settings_take_effect
##
## Exit 0 = every check holds.
extends SceneTree

const AccountSettingsData = preload("res://core/schemas/account_settings_data.gd")
const PANEL_PATH: String = "res://ui/components/settings_panel.gd"

## Where a reader can live. The panel, the shape, the defaults record and the
## tests are NOT readers -- they name a key for another reason.
const SCAN_ROOTS: Array = [
	"res://core", "res://ui", "res://entities", "res://scenes", "res://adapters",
]
const EXCLUDED: Array = [
	"res://ui/components/settings_panel.gd",
	"res://core/schemas/account_settings_data.gd",
	"res://data/balance/account_settings_defaults.tres",
]

var _pass: int = 0
var _fail: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _check(cond: bool, label: String) -> void:
	if cond:
		_pass += 1
		print("PASS  ", label)
	else:
		_fail += 1
		printerr("FAIL  ", label)


## The setting keys the panel registers as CONTROLS. Read from the shipped
## source, so a new row that is never registered is not counted and a key the
## panel writes by hand is.
func _panel_keys() -> Array:
	var src := FileAccess.get_file_as_string(PANEL_PATH)
	if src == "":
		return []
	var found: Dictionary = {}
	var re := RegEx.new()
	# _create_toggle_row("key", ... / _create_slider_row("key", ... /
	# _create_dropdown_row("key", ... / _create_keybind_row("key", ...
	re.compile("_create_(?:toggle|slider|dropdown|keybind)_row\\(\\s*\"([a-z0-9_]+)\"")
	for m in re.search_all(src):
		found[m.get_string(1)] = true
	# _add_preset_dropdown(content, "list", "key", ...)
	re.compile("_add_preset_dropdown\\([^,]+,\\s*\"[a-z0-9_]+\",\\s*\"([a-z0-9_]+)\"")
	for m in re.search_all(src):
		found[m.get_string(1)] = true
	var keys: Array = found.keys()
	keys.sort()
	return keys


## Every text file under the scan roots, path -> contents.
func _scan() -> Dictionary:
	var out: Dictionary = {}
	for root_path in SCAN_ROOTS:
		_walk(root_path, out)
	return out


func _walk(dir_path: String, out: Dictionary) -> void:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return
	for file_name in dir.get_files():
		if not (file_name.ends_with(".gd") or file_name.ends_with(".tres")):
			continue
		var path := "%s/%s" % [dir_path, file_name]
		if EXCLUDED.has(path):
			continue
		out[path] = FileAccess.get_file_as_string(path)
	for sub in dir.get_directories():
		_walk("%s/%s" % [dir_path, sub], out)


func _run() -> void:
	await process_frame
	var pc = root.get_node_or_null("PlayerConfig")
	_check(pc != null, "PlayerConfig autoload present")
	if pc == null:
		_finish()
		return

	# --- 1. CENSUS: shape + reader --------------------------------------
	var keys := _panel_keys()
	_check(keys.size() >= 60, "the panel registers its controls by key (%d keys)" % keys.size())

	var files := _scan()
	_check(files.size() > 100, "the reader scan read %d source files" % files.size())

	var not_in_shape: Array = []
	var no_reader: Array = []
	for key in keys:
		if not AccountSettingsData.KEYS.has(key):
			not_in_shape.append(key)
			continue
		var needle := "\"%s\"" % key
		var found := false
		for path in files.keys():
			if String(files[path]).find(needle) != -1:
				found = true
				break
		if not found:
			no_reader.append(key)
	_check(not_in_shape.is_empty(),
		"every panel key is declared by the shape (%s)" % str(not_in_shape))
	_check(no_reader.is_empty(),
		"every panel key has a reader outside the panel (%s)" % str(no_reader))

	# The negative control: the census CAN fail. This key is stored by
	# PlayerConfig like any other (set_account_setting has no shape check), and
	# it names nothing -- which is exactly what a dead write looks like.
	_check(not AccountSettingsData.KEYS.has("quiet_hours"),
		"a key outside the shape is refused by the census (quiet_hours)")
	_check(not AccountSettingsData.KEYS.has("chat_channel_global"),
		"the retired per-channel key is not a setting any more")

	# --- 2. EFFECT: the write changes the real reader --------------------
	# AudioService: mute is a CALL decision, never a volume the driver hides.
	var audio = root.get_node_or_null("AudioService")
	if audio == null:
		for child in root.get_children():
			if child.name.begins_with("AudioService"):
				audio = child
	var before_master = pc.get_account_setting("master_volume")
	if audio != null and audio.has_method("_audible"):
		pc.set_account_setting("master_volume", 0.0, false)
		_check(not bool(audio.call("_audible", "sfx")), "master 0 silences the sfx strip (measured by call)")
		_check(not bool(audio.call("_audible", "ui")), "master 0 silences the ui strip too")
		pc.set_account_setting("master_volume", 1.0, false)
		_check(bool(audio.call("_audible", "sfx")), "master 1.0 lets the sfx strip play again")
	else:
		_check(false, "AudioService exposes the audible law (missing: cannot measure a mute)")
	pc.set_account_setting("master_volume", before_master, false)

	# UIStyles: reduce motion, high contrast, text scale.
	var before_motion = pc.get_account_setting("reduce_motion")
	pc.set_account_setting("reduce_motion", false, false)
	var still := UIStyles.get_animation_duration(0.3)
	pc.set_account_setting("reduce_motion", true, false)
	var collapsed := UIStyles.get_animation_duration(0.3)
	_check(still > 0.0 and collapsed == 0.0,
		"reduce motion changes a tween's duration (%.2f s -> %.2f s)" % [still, collapsed])
	_check(UIStyles.is_reduce_motion_enabled(), "reduce motion is read back by the animation law")
	pc.set_account_setting("reduce_motion", before_motion, false)

	var before_contrast = pc.get_account_setting("high_contrast")
	pc.set_account_setting("high_contrast", true, false)
	_check(UIStyles.is_high_contrast_enabled(), "high contrast is read back by the palette law")
	pc.set_account_setting("high_contrast", false, false)
	_check(not UIStyles.is_high_contrast_enabled(), "high contrast off is read back too")
	pc.set_account_setting("high_contrast", before_contrast, false)

	var before_text = pc.get_account_setting("ui_text_scale")
	pc.set_account_setting("ui_text_scale", 1.5, false)
	var big := UIStyles.get_text_scale()
	pc.set_account_setting("ui_text_scale", 1.0, false)
	var normal := UIStyles.get_text_scale()
	_check(absf(big - normal) > 0.1,
		"UI text scale changes the scale every panel reads (%.2f -> %.2f)" % [normal, big])
	pc.set_account_setting("ui_text_scale", before_text, false)

	# GraphicsService: the interface scale is an ENGINE write, owned by one
	# service; the panel is not a second applier.
	var gfx = root.get_node_or_null("GraphicsService")
	if gfx != null and gfx.has_method("applied_state"):
		var before_scale = pc.get_account_setting("ui_scale")
		pc.set_account_setting("ui_scale", 1.3, false)
		if gfx.has_method("refresh_graphics_settings"):
			gfx.call("refresh_graphics_settings")
		var applied: Dictionary = gfx.call("applied_state")
		_check(absf(float(applied.get("ui_scale", 0.0)) - 1.3) < 0.001,
			"ui_scale reaches the engine write (applied %.2f)" % float(applied.get("ui_scale", 0.0)))
		pc.set_account_setting("ui_scale", before_scale, false)
		if gfx.has_method("refresh_graphics_settings"):
			gfx.call("refresh_graphics_settings")
	else:
		_check(false, "GraphicsService exposes applied_state (missing: cannot measure ui_scale)")

	# --- 3. EFFECT: a plate that was already DRAWN ----------------------
	var PanelScript = load(PANEL_PATH)
	var host := Node3D.new()
	host.name = "SettingsGateHost"
	root.add_child(host)
	var plate := Label3D.new()
	plate.name = "NameLabel"
	plate.text = "Wrathful Wolf [3]"
	host.add_child(plate)
	_check(plate.visible, "the gate's plate starts visible")

	var before_plates = pc.get_account_setting("player_nameplates")
	pc.set_account_setting("player_nameplates", false, false)
	var hid := 0
	if PanelScript != null and PanelScript.has_method("apply_nameplates"):
		hid = int(PanelScript.call("apply_nameplates", self, false))
	else:
		_check(false, "SettingsPanel owns the nameplate apply law (missing)")
	_check(not plate.visible, "the toggle hides a plate that was already drawn")
	_check(hid >= 1, "the apply pass names the plates it touched (%d)" % hid)
	# The negative control: the same pass puts it back.
	pc.set_account_setting("player_nameplates", true, false)
	if PanelScript != null and PanelScript.has_method("apply_nameplates"):
		PanelScript.call("apply_nameplates", self, true)
	_check(plate.visible, "turning the toggle back on shows the same plate (not a second one)")
	_check(host.get_child_count() == 1, "the apply pass adds no node (host children %d)" % host.get_child_count())
	pc.set_account_setting("player_nameplates", before_plates, false)
	host.queue_free()

	# --- 4. the source really carries the live path ---------------------
	var panel_src := FileAccess.get_file_as_string(PANEL_PATH)
	_check(panel_src.find("apply_nameplates(get_tree(), value)") != -1,
		"the toggle handler calls the apply pass (live path, not a boot-only read)")
	var plate_src := FileAccess.get_file_as_string("res://entities/floating_name.gd")
	_check(plate_src.find("plates_enabled()") != -1 and plate_src.find("get_account_setting(\"player_nameplates\"") != -1,
		"FloatingName still owns what a plate IS (the setting is read where it stamps)")

	_finish()


func _finish() -> void:
	print("SettingsTakeEffect: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
