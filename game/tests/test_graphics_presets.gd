## test_graphics_presets.gd - the graphics ladders are ONE record.
##
## The Graphics tab authored twelve settings nothing read; four of them were not
## even in `AccountSettingsData.KEYS`. The ladders those controls index into
## (resolutions, window modes, quality tiers, AA modes, shadow tiers) are
## content, so they live in `data/balance/graphics_presets.tres`, shape-checked
## by `core/schemas/graphics_presets_data.gd`.
##
## Receipts:
##   1. the authored record loads, validates and installs;
##   2. every ladder is non-empty, and `labels()` / `row()` round-trip each row
##      in authored order -- a saved index can never point at a label the
##      service does not agree with;
##   3. the ladders CLIMB: quality's render scale never falls and its mesh LOD
##      threshold strictly falls; the AA modes are the four MSAA rungs in order;
##      shadow atlases never shrink;
##   4. malformed rows are REFUSED by name (duplicate label, empty id, a render
##      scale of zero, an msaa / window mode that is not an engine value) and a
##      refused install leaves the previous record readable;
##   5. the four shape keys the panel was writing blind are declared, typed and
##      present in the authored defaults.
##
##   sh ./scripts/godot_test_runner.sh test_graphics_presets -j 1
##
## Exit 0 = every check holds.
extends SceneTree

const GraphicsPresetsData = preload("res://core/schemas/graphics_presets_data.gd")
const AccountSettingsData = preload("res://core/schemas/account_settings_data.gd")
const RECORD_PATH: String = "res://data/balance/graphics_presets.tres"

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


func _run() -> void:
	await process_frame

	# --- 1. the record loads, validates and installs ----------------------
	var record = load(RECORD_PATH)
	_check(record is GraphicsPresetsData, "graphics presets record loads")
	if not (record is GraphicsPresetsData):
		_finish()
		return
	_check(record.is_valid(), "record passes the shape gate (%s)" % record.validation_error())
	_check(record.id == GraphicsPresetsData.DATA_ID, "record id is %s" % GraphicsPresetsData.DATA_ID)
	_check(GraphicsPresetsData.install(record), "the record installs into the static cache")

	# --- 2. every ladder is authored, and labels round-trip ---------------
	for list_name in GraphicsPresetsData.LISTS:
		var rows: Array = record.list_rows(list_name)
		_check(rows.size() > 0, "%s authors %d rows" % [list_name, rows.size()])
		var labels := GraphicsPresetsData.labels(list_name)
		_check(labels.size() == rows.size(), "%s labels one per row" % list_name)
		var same := true
		for i in rows.size():
			if str(rows[i].get("label", "")) != labels[i]:
				same = false
		_check(same, "%s labels round-trip in authored order" % list_name)

	_check(record.list_rows("nonsense").is_empty(), "an unknown ladder name answers []")
	_check(GraphicsPresetsData.row("nonsense", 0).is_empty(), "row() refuses an unknown ladder")
	_check(GraphicsPresetsData.row("quality_tiers", 99).is_empty(), "row() refuses an out-of-range index")
	_check(GraphicsPresetsData.row("quality_tiers", -1).is_empty(), "row() refuses a negative index")
	_check(not GraphicsPresetsData.row("quality_tiers", 0).is_empty(), "row() answers a real index")

	# --- 3. the ladders climb --------------------------------------------
	var quality: Array = record.list_rows("quality_tiers")
	var scales_ok := true
	var lod_falls := true
	for i in range(1, quality.size()):
		if float(quality[i]["render_scale"]) < float(quality[i - 1]["render_scale"]):
			scales_ok = false
		if float(quality[i]["mesh_lod_threshold"]) >= float(quality[i - 1]["mesh_lod_threshold"]):
			lod_falls = false
	_check(scales_ok, "quality render_scale never falls up the ladder")
	_check(lod_falls, "quality mesh_lod_threshold falls every rung")
	_check(float(quality[quality.size() - 1]["render_scale"]) == 1.0,
		"the top quality tier renders at full scale")

	var aa: Array = record.list_rows("aa_modes")
	var aa_ok := aa.size() == GraphicsPresetsData.MSAA_RUNGS.size()
	if aa_ok:
		for i in aa.size():
			if int(aa[i]["msaa"]) != GraphicsPresetsData.MSAA_RUNGS[i]:
				aa_ok = false
	_check(aa_ok, "aa_modes are the four Viewport.MSAA_* rungs in order")
	_check(int(aa[0]["msaa"]) == Viewport.MSAA_DISABLED, "the first AA row is Off")

	var shadow: Array = record.list_rows("shadow_tiers")
	var atlas_ok := true
	for i in range(1, shadow.size()):
		if int(shadow[i]["atlas_size"]) < int(shadow[i - 1]["atlas_size"]):
			atlas_ok = false
	_check(atlas_ok, "shadow atlas_size never shrinks up the ladder")
	_check(int(shadow[shadow.size() - 1]["atlas_size"]) > int(shadow[0]["atlas_size"]),
		"the top shadow tier is a larger atlas than the lowest")

	var modes: Array = record.list_rows("window_modes")
	var modes_ok := true
	for row in modes:
		if not GraphicsPresetsData.WINDOW_MODES.has(int(row["mode"])):
			modes_ok = false
	_check(modes_ok, "every window mode is a DisplayServer.WINDOW_MODE_* value")
	_check(int(modes[0]["mode"]) == DisplayServer.WINDOW_MODE_FULLSCREEN,
		"the first window mode is Fullscreen (the authored default index 0)")

	# --- 4. refusals, by name, leaving the good record in force ----------
	var dup_label = load(RECORD_PATH).duplicate(true)
	dup_label.quality_tiers[1] = dup_label.quality_tiers[1].duplicate(true)
	dup_label.quality_tiers[1]["label"] = dup_label.quality_tiers[0]["label"]
	_check(not dup_label.is_valid(), "a duplicate label is invalid")
	_check(dup_label.validation_error().find("repeats") != -1,
		"the refusal names the repeated label (%s)" % dup_label.validation_error())
	_check(not GraphicsPresetsData.install(dup_label), "install() refuses a duplicate label")

	var empty_id = load(RECORD_PATH).duplicate(true)
	empty_id.resolutions[0] = empty_id.resolutions[0].duplicate(true)
	empty_id.resolutions[0]["id"] = ""
	_check(not empty_id.is_valid(), "a row with no id is invalid")
	_check(empty_id.validation_error().find("resolutions[0]") != -1,
		"the refusal names the row (%s)" % empty_id.validation_error())

	var zero_scale = load(RECORD_PATH).duplicate(true)
	zero_scale.quality_tiers[0] = zero_scale.quality_tiers[0].duplicate(true)
	zero_scale.quality_tiers[0]["render_scale"] = 0.0
	_check(not zero_scale.is_valid(), "a render scale of zero is invalid")
	_check(zero_scale.validation_error().find("render_scale") != -1,
		"the refusal names render_scale (%s)" % zero_scale.validation_error())

	var bad_aa = load(RECORD_PATH).duplicate(true)
	bad_aa.aa_modes[0] = bad_aa.aa_modes[0].duplicate(true)
	bad_aa.aa_modes[0]["msaa"] = 9
	_check(not bad_aa.is_valid(), "an msaa value the Viewport does not have is invalid")
	_check(bad_aa.validation_error().find("msaa") != -1,
		"the refusal names msaa (%s)" % bad_aa.validation_error())

	var bad_mode = load(RECORD_PATH).duplicate(true)
	bad_mode.window_modes[0] = bad_mode.window_modes[0].duplicate(true)
	bad_mode.window_modes[0]["mode"] = 77
	_check(not bad_mode.is_valid(), "a window mode the DisplayServer does not have is invalid")
	_check(bad_mode.validation_error().find("WINDOW_MODE") != -1,
		"the refusal names the expected enum (%s)" % bad_mode.validation_error())

	var no_shadows = load(RECORD_PATH).duplicate(true)
	# The property is a typed Array[Dictionary]: an untyped [] is refused at
	# assignment, so the empty ladder is built typed.
	var empty_ladder: Array[Dictionary] = []
	no_shadows.shadow_tiers = empty_ladder
	_check(not no_shadows.is_valid(), "an empty ladder is invalid")
	_check(no_shadows.validation_error().find("shadow_tiers") != -1,
		"the refusal names the empty ladder (%s)" % no_shadows.validation_error())

	_check(not GraphicsPresetsData.install(null), "install(null) is refused")
	_check(GraphicsPresetsData.labels("quality_tiers").size() > 0,
		"a refused install leaves the previous record readable")

	# --- 5. the four blind keys are in the shape now ---------------------
	var want_types := {
		"resolution": TYPE_INT,
		"window_mode": TYPE_INT,
		"bloom_effects": TYPE_BOOL,
		"antialiasing": TYPE_INT,
	}
	for key in want_types.keys():
		_check(AccountSettingsData.KEYS.has(key), "the shape declares '%s'" % key)
		if AccountSettingsData.KEYS.has(key):
			_check(int(AccountSettingsData.KEYS[key]) == int(want_types[key]),
				"'%s' is a %s" % [key, type_string(int(want_types[key]))])
		var authored = AccountSettingsData.get_default(key)
		_check(authored != null, "the authored defaults carry '%s'" % key)
		if authored != null:
			_check(typeof(authored) == int(want_types[key]),
				"'%s' default is the declared type" % key)

	# The panel's default indices point at real rows (a stale index is a
	# control that shows one label and applies another).
	for pair in [["resolution", "resolutions"], ["window_mode", "window_modes"],
			["graphics_quality", "quality_tiers"], ["antialiasing", "aa_modes"],
			["shadow_quality", "shadow_tiers"]]:
		var key: String = pair[0]
		var ladder: String = pair[1]
		var idx := int(AccountSettingsData.get_default(key))
		_check(not GraphicsPresetsData.row(ladder, idx).is_empty(),
			"'%s' default index %d points at a real %s row" % [key, idx, ladder])

	# Restore the shipped record.
	_check(GraphicsPresetsData.install(load(RECORD_PATH)), "the shipped record reinstalls")

	_finish()


func _finish() -> void:
	print("GraphicsPresets: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
