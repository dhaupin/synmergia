## test_character_stats_ui.gd - the character sheet's three claims, as a gate.
##
## The panel is a real UIPanel now (test_panel_open_law owns that), but three
## things about WHAT it shows were never gated:
##
##   1. The six rows are `StatId.PRIMARY`, not a second hand-written copy of
##      the six names. The list used to be spelled twice in this panel; a stat
##      added to the vocabulary would have to be remembered in both places.
##   2. The focal indicator MARKS the class's focal stats. Its assignment was
##      `text = "" if is_focal else ""` -- both branches empty -- so the [*]
##      column could never light for any character.
##   3. A sheet that cannot name a primary shows "-" and NAMES the gap. It used
##      to read `all_stats.get(stat_name, 0)`, so a malformed sheet painted a
##      confident 0 -- a real strength of 10 reading as 0 is worse than a
##      missing number.
##
## A negative control un-focals the class and proves the mark disappears, so
## leg 2 cannot pass on a label that is always "*".
##
## Run headless:
##
##   godot --headless --path game --script res://tests/test_character_stats_ui.gd
##
## Exit 0 = all pass.
extends SceneTree

const PANEL := "res://ui/menus/character_stats_ui.gd"
const PLAYER := "res://entities/globe_player.gd"
const MENU := "res://ui/components/menu_manager.gd"
const STAT_ID := "res://core/schemas/stat_id.gd"
const CHARACTER_DATA := "res://core/schemas/character_data.gd"
const CHARACTER_CLASS := "res://core/schemas/character_class.gd"

var _pass := 0
var _fail := 0

func _initialize() -> void:
	await process_frame
	await _run()
	print("character_stats_ui: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)

func _assert(cond: bool, what: String) -> void:
	if cond:
		_pass += 1
	else:
		_fail += 1
		print("  FAIL: %s" % what)

func _run() -> void:
	var StatId = load(STAT_ID)
	var primary: Array = StatId.PRIMARY
	_assert(primary.size() == 6, "the vocabulary still names six primaries (%d)" % primary.size())

	# --- 1. the panel builds the canonical six ------------------------------
	var panel_script := load(PANEL)
	_assert(panel_script != null, "the character stats panel loads")
	if panel_script == null:
		return
	var stats: Control = panel_script.new()
	root.add_child(stats)
	await process_frame

	_assert(str(stats.get("_panel_title")) == "Character Stats",
		"the authored title is the title (%s)" % str(stats.get("_panel_title")))
	var title_lbl := stats.get_node_or_null("Panel/Main/Header/Title") as Label
	_assert(title_lbl != null and title_lbl.text == "Character Stats",
		"the header renders the authored title, not the node-name fallback")
	var rows: Dictionary = stats.get("_stat_rows")
	_assert(rows.has("strength") and rows.has("wisdom"),
		"the panel builds a row per primary (%d rows)" % rows.size())
	var built: Array = rows.keys().slice(0, primary.size())
	_assert(built == primary,
		"the six rows are StatId.PRIMARY in order [built %s / canonical %s]" % [str(built), str(primary)])
	# A missing property is the GAP, not an abort: a typed local here stops the
	# whole run and still exits 0 (the vacuous pass), so read it untyped.
	var panel_order: Variant = stats.get("STAT_ORDER")
	_assert(panel_order is Array and panel_order == primary,
		"the panel reads the canonical order, not a private copy [%s]" % str(panel_order))

	# --- 2. a live body paints, and its focal stats are MARKED --------------
	var es := root.get_node_or_null("EntityService")
	_assert(es != null, "EntityService is live for the sheet")
	if es == null:
		return
	var cd = load(CHARACTER_DATA).new()
	var cls = load(CHARACTER_CLASS).new()
	cls.focal_stat_1 = "strength"
	cls.focal_stat_2 = "wisdom"
	cd.class_data = cls
	cd.allocated_stats = {"strength": 0, "agility": 0, "intelligence": 0,
		"vitality": 0, "endurance": 0, "wisdom": 0}
	var body = load("res://core/entities/entity.gd").new()
	body.entity_id = "probe_sheet"
	body.character_data = cd
	root.add_child(body)
	await process_frame
	_assert(str(es.register_entity(body, null, "probe_sheet")) == "probe_sheet",
		"the probe body registers under its entity_id")

	stats.call("open", "probe_sheet")
	await process_frame
	var live: Dictionary = stats.get("_stat_rows")
	var strength_total: int = int(cd.get_all_stats_with_allocated().get("strength", -1))
	_assert(strength_total >= 0, "the sheet resolves a strength total (%d)" % strength_total)
	_assert(str(live["strength"]["value_lbl"].text) == str(strength_total),
		"the strength row shows the sheet's own total (%s vs %d)" % [str(live["strength"]["value_lbl"].text), strength_total])
	_assert(str(live["agility"]["value_lbl"].text) != "-" and str(live["agility"]["value_lbl"].text) != "--",
		"a live primary paints a number, not the empty state (%s)" % str(live["agility"]["value_lbl"].text))
	_assert(str(live["max_health"]["value_lbl"].text) == str(body.max_health),
		"the derived health row reads the live body (%s vs %d)" % [str(live["max_health"]["value_lbl"].text), body.max_health])

	_assert(str(live["strength"]["focal_lbl"].text) == "*",
		"the focal strength row is MARKED (was '%s')" % str(live["strength"]["focal_lbl"].text))
	_assert(str(live["wisdom"]["focal_lbl"].text) == "*",
		"the second focal row is marked too")
	_assert(str(live["intelligence"]["focal_lbl"].text) == "",
		"a non-focal row carries no mark (controls the leg above)")

	# Negative control: un-focal the class and the mark must vanish.
	cls.focal_stat_1 = ""
	cls.focal_stat_2 = ""
	stats.call("refresh")
	await process_frame
	_assert(str(live["strength"]["focal_lbl"].text) == "",
		"a class with no focal stats marks nothing (the mark is not always '*')")
	cls.focal_stat_1 = "strength"
	cls.focal_stat_2 = "wisdom"

	# --- 3. a sheet missing a primary NAMES the gap -------------------------
	cd.allocated_stats = {"strength": 0, "agility": 0}
	stats.call("refresh")
	await process_frame
	_assert(str(live["strength"]["value_lbl"].text) != "-",
		"the rows the sheet does carry still paint")
	_assert(str(live["wisdom"]["value_lbl"].text) == "-",
		"a primary the sheet cannot name shows '-' (was a confident 0)")
	_assert(stats.has_method("get_missing_stats"), "the panel exposes the names it could not paint")
	var missing_raw: Variant = stats.call("get_missing_stats") if stats.has_method("get_missing_stats") else null
	var missing: Array = missing_raw if missing_raw is Array else []
	_assert(missing.size() == 4 and missing.has("wisdom") and missing.has("vitality"),
		"the panel names the missing primaries [%s]" % str(missing))

	# Closing clears the name list with the sheet.
	stats.call("close")
	await process_frame
	var after_close: Variant = stats.call("get_missing_stats") if stats.has_method("get_missing_stats") else null
	_assert(after_close is Array and (after_close as Array).is_empty(),
		"close() clears the missing list (no carry-over)")
	_assert(str(live["strength"]["focal_lbl"].text) == "",
		"close() clears the focal marks")

	# --- 4. the door: the panel is reached by name from the live HUD --------
	var player_src := FileAccess.get_file_as_string(PLAYER)
	_assert(player_src.contains("_open_character_stats_ui") and player_src.contains("res://ui/menus/character_stats_ui.gd"),
		"the NPC menu's Character Stats leg instantiates this panel")
	var menu_src := FileAccess.get_file_as_string(MENU)
	_assert(menu_src.contains("\"CharacterStatsUI\""),
		"MenuManager names the panel CharacterStatsUI")

	body.queue_free()
	stats.queue_free()
	await process_frame
