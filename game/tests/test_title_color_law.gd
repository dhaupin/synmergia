## test_title_color_law.gd - the title colour is a saved PALETTE KEY that the
## world shows.
##
## Round 113 named this lie and left it: the Titles pane kept the colour in a
## pane-local `_selected_color` seeded from a private table of eight raw
## `Color()` literals, the character sheet offered a free `ColorPickerButton`,
## and `TitleService` had no field any reader used. So a pick repainted one pane,
## was gone on reopen, and the world never showed it -- no player nameplate was
## ever stamped at all.
##
## The fix is one owner on each side, and this gate pins all of them:
##   1. OWNER   -- `UIStyles.title_color(key)` is the ONE reader; every offered
##                 key resolves, "" and an unknown key fall back to the default
##                 ink instead of throwing (a missing palette key is an error).
##   2. FIELD   -- `TitleService` stores the key per player, and a second player
##                 is not touched.
##   3. SAVED   -- the key is in the DictStore after the set, so a reopen AND a
##                 restart read it back (the old API saved nothing).
##   4. PANE    -- a mounted Titles pane draws the SAVED colour, keeps no local
##                 copy, and a re-read (what a reopen does) shows the same ink.
##   5. PLATE   -- `FloatingName.ensure_player` tints a player plate with the
##                 saved colour, restamps ONE node, and the body stamps it.
##   6. SCAN    -- no `TITLE_COLORS` table and no `ColorPickerButton` is left
##                 anywhere under res://ui, and the palette literals are gone.
##
##   sh ./scripts/godot_test_runner.sh test_title_color_law
##
## Exit 0 = every check holds.
extends SceneTree

const UIStyles = preload("res://ui/components/ui_styles.gd")
## NOT preloaded: a service script reads the `GameLog` autoload, which script
## mode does not mount, so a parse-time preload fails the whole gate. The
## service is an autoload here -- read the mounted node.
const DictStore = preload("res://adapters/persistence/dict_store.gd")
const TITLE_PANE := "res://ui/components/title_ui.gd"
const SHEET := "res://ui/components/character_panel.gd"
const NAMEPLATE := "res://entities/floating_name.gd"
const BACKEND := "res://adapters/backend_factory.gd"
const TITLE_SERVICE := "res://core/services/title_service.gd"
## The store a title colour must be saved through. "default" is plain memory
## on a memory backend, which is why a restart read the colour back as nothing.
const DURABLE_STORE := "player_titles"
const BODY := "res://entities/globe_player.gd"
const UI_ROOT := "res://ui"
const GATE_PLAYER := "gate_title_color_law"
const GATE_OTHER := "gate_title_color_law_other"
const MIN_CHECKS: int = 18

## A body's shape, not a bare Node3D: the plate law reads `display_name` and
## `entity_id` with `in`, so a stub with no such PROPERTIES falls back to the
## node name and reads no colour -- a false failure that graded nothing.
class PlateBody extends Node3D:
	var display_name: String = ""
	var entity_id: String = ""

var _pass := 0
var _fail := 0
var _svc: Node = null


func _initialize() -> void:
	await process_frame
	_svc = root.get_node_or_null(NodePath("TitleService"))
	_check(_svc != null, "TitleService is mounted (the pane and the plate read it)")
	if _svc == null:
		_finish()
		return
	_leg_owner()
	_leg_field()
	_leg_saved()
	await _leg_pane()
	await _leg_plate()
	await _leg_sheet_preview()
	_leg_scan()
	_leg_wiring()
	_cleanup()
	_finish()


func _finish() -> void:
	print("TITLE_COLOR_LAW: %d passed, %d failed" % [_pass, _fail])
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


## 1. The one reader, and every key it offers.
func _leg_owner() -> void:
	_check(UIStyles.TITLE_COLOR_KEYS.size() >= 4,
		"the palette offers %d title colours" % UIStyles.TITLE_COLOR_KEYS.size())
	_check(UIStyles.title_color("") == UIStyles.COLORS[UIStyles.TITLE_COLOR_DEFAULT],
		"no choice reads the default ink %s" % UIStyles.TITLE_COLOR_DEFAULT)
	var dead: Array = []
	for key in UIStyles.TITLE_COLOR_KEYS:
		if not UIStyles.COLORS.has(key):
			dead.append(key)
	_check(dead.is_empty(), "every offered key is a palette entry (dead: %s)" % str(dead))
	var gold: Color = UIStyles.title_color("text_gold")
	_check(gold == UIStyles.COLORS["text_gold"] and gold != UIStyles.title_color(""),
		"a known key reads its own palette colour")
	_check(UIStyles.title_color("not_a_palette_key") == UIStyles.COLORS[UIStyles.TITLE_COLOR_DEFAULT],
		"an unknown saved key falls back to the default ink instead of throwing")


## 2. The service field, per player.
func _leg_field() -> void:
	_check(String(_svc.get("_player_titles").get(GATE_PLAYER, {}).get("title_color_key", "")) == "",
		"a player nobody coloured reads no key")
	_check(bool(_svc.set_title_color_key(GATE_PLAYER, "text_gold")), "the service accepts a key")
	_check(String(_svc.get_title_color_key(GATE_PLAYER)) == "text_gold",
		"the service reads the key back (got %s)" % _svc.get_title_color_key(GATE_PLAYER))
	_check(String(_svc.get_title_color_key(GATE_OTHER)) == "",
		"another player's title colour is untouched")
	# A pick must be reversible: "" is the default ink, and the row leads with it.
	_check(UIStyles.swatch_name("") == StringName("Swatch_default"),
		"the default choice has its own swatch name")
	_check(UIStyles.create_swatch_row("", Callable()).get_child_count() == UIStyles.TITLE_COLOR_KEYS.size() + 1,
		"the row offers DEFAULT plus every palette key")


## 3. SAVED, not just held in memory: the value is in the store.
func _leg_saved() -> void:
	var store := DictStore.new(DURABLE_STORE)
	var saved: Variant = store.get_value("title:player:" + GATE_PLAYER)
	var key := ""
	if saved is Dictionary:
		key = String((saved as Dictionary).get("title_color_key", ""))
	_check(key == "text_gold", "the key is written to the store (found '%s')" % key)
	# A store that never snapshots is not saved. The name must be a DURABLE one,
	# and the service must be the one asking for it.
	var backend_src := FileAccess.get_file_as_string(BACKEND)
	var durable_block := backend_src.find("const DURABLE_STORES")
	# The block is a long list plus its comments: read to the closing bracket.
	var durable_end := backend_src.find("]", durable_block) if durable_block != -1 else -1
	var durable_list := backend_src.substr(durable_block, durable_end - durable_block) if durable_end > durable_block else ""
	_check(durable_list.find("\"%s\"" % DURABLE_STORE) != -1,
		"the title store is named in BackendFactory.DURABLE_STORES")
	var svc_src := FileAccess.get_file_as_string(TITLE_SERVICE)
	_check(svc_src.find("const STORE_NAME := \"%s\"" % DURABLE_STORE) != -1,
		"TitleService saves through the durable store name")
	_check(svc_src.find("DictStore.new()") == -1,
		"TitleService no longer falls back to the unnamed memory store")


## 4. A mounted pane draws the SAVED colour and keeps no copy of its own.
func _leg_pane() -> void:
	var script: Script = load(TITLE_PANE)
	_check(script != null, "the Titles pane script loads")
	if script == null:
		return
	var pane: Node = script.new()
	root.add_child(pane)
	await process_frame
	await process_frame
	_check(pane.get("_selected_color") == null,
		"the pane keeps no local colour variable any more")
	pane.set("_player_id", GATE_PLAYER)
	pane.call("_refresh")
	var preview: Label = pane.get("_preview_label")
	_check(preview != null, "the pane built its preview label")
	if preview != null:
		var ink: Color = preview.get_theme_color("font_color")
		_check(ink == UIStyles.COLORS["text_gold"],
			"the preview draws the SAVED colour (%s)" % ink.to_html(false))
	# What a reopen does: read again from the service, with no pane state.
	_svc.set_title_color_key(GATE_PLAYER, "info")
	pane.call("_refresh")
	if preview != null:
		_check(preview.get_theme_color("font_color") == UIStyles.COLORS["info"],
			"a re-read draws the new key (a reopen is not a stale pane)")
	pane.queue_free()
	await process_frame


## 5. The world: a player plate exists, is tinted by the saved key, and restamps.
func _leg_plate() -> void:
	var plate_script: Script = load(NAMEPLATE)
	_check(plate_script != null, "the nameplate law loads")
	if plate_script == null:
		return
	var body := PlateBody.new()
	body.name = "GatePlateBody"
	body.display_name = "GateHero"
	body.entity_id = GATE_PLAYER
	root.add_child(body)
	await process_frame
	var plate: Label3D = plate_script.ensure_player(body)
	_check(plate != null, "ensure_player stamps a plate on a player body")
	if plate == null:
		body.queue_free()
		return
	_check(plate.modulate == UIStyles.COLORS["info"],
		"the plate wears the SAVED colour (%s)" % plate.modulate.to_html(false))
	_check(plate.text.contains("GateHero"), "the plate reads the body's name (got %s)" % plate.text)
	_svc.set_title_color_key(GATE_PLAYER, "")
	_check(plate_script.ensure_player(body).modulate == UIStyles.COLORS[UIStyles.TITLE_COLOR_DEFAULT],
		"clearing the key returns the plate to the default ink")
	_svc.set_title_color_key(GATE_PLAYER, "caution")
	var again: Label3D = plate_script.ensure_player(body)
	var plates: int = 0
	for child in body.get_children():
		if String(child.name).begins_with("NameLabel"):
			plates += 1
	_check(again == plate and plates == 1, "a restamp reuses the one plate node (%d found)" % plates)
	_check(plate.modulate == UIStyles.COLORS["caution"],
		"the restamp wears the new colour (%s)" % plate.modulate.to_html(false))
	body.queue_free()
	await process_frame


## 5b. The SHEET draws the saved ink too. A rig frame showed its preview in the
## default ink after a pick, so this leg mounts the real panel and reads the
## label -- a claim about a pane needs the pane, not a frame I might misread.
func _leg_sheet_preview() -> void:
	var panel_script: Script = load(SHEET)
	_check(panel_script != null, "the character sheet script loads")
	if panel_script == null:
		return
	var pm: Node = root.get_node_or_null(NodePath("PlayerManager"))
	var stub := PlateBody.new()
	stub.name = "GateLocalBody"
	stub.display_name = "GateHero"
	stub.entity_id = GATE_PLAYER
	root.add_child(stub)
	if pm != null and pm.has_method("set_local_player"):
		pm.set_local_player(stub)
	var panel: Control = panel_script.new()
	root.add_child(panel)
	await process_frame
	panel.call("open", "")
	await process_frame
	await process_frame
	# A player reaches this tab by pressing its stop; the panel builds the page
	# on that press, so the leg must press it too.
	var tabs: Array = panel.get("_tab_buttons")
	if tabs.size() >= 5:
		(tabs[4] as Button).emit_signal("pressed")
		await process_frame
	_svc.set_title_color_key(GATE_PLAYER, "accent_green")
	panel.call("refresh_titles")
	var preview := _find_named(panel, "PreviewLabel")
	_check(preview != null, "the sheet built its title preview label")
	if preview != null:
		_check(preview.get_theme_color("font_color") == UIStyles.COLORS["accent_green"],
			"the sheet's preview draws the SAVED ink (%s)"
				% preview.get_theme_color("font_color").to_html(false))
	var row := _find_named(panel, "ColorSwatches")
	_check(row != null and row is HFlowContainer,
		"the sheet's swatch row wraps instead of running past the pane")
	panel.queue_free()
	stub.queue_free()
	await process_frame


func _find_named(node: Node, wanted: String) -> Node:
	if node.name == StringName(wanted):
		return node
	for child in node.get_children():
		var hit := _find_named(child, wanted)
		if hit != null:
			return hit
	return null


## 6. No private palette and no free picker anywhere under res://ui.
func _leg_scan() -> void:
	var files := _sources(UI_ROOT)
	_check(files.size() > 30, "the scan read %d UI sources" % files.size())
	var table_files: Array = []
	var picker_files: Array = []
	for path in files.keys():
		var src: String = files[path]
		if src.find("TITLE_COLORS") != -1:
			table_files.append(path)
		if src.find("ColorPickerButton.new()") != -1:
			picker_files.append(path)
	_check(table_files.is_empty(), "no private title colour table is left (%s)" % str(table_files))
	_check(picker_files.is_empty(), "no free colour picker is left in a pane (%s)" % str(picker_files))
	var pane_src := FileAccess.get_file_as_string(TITLE_PANE)
	_check(pane_src.find("create_swatch_row") != -1,
		"the Titles pane offers the ONE swatch row")
	var sheet_src := FileAccess.get_file_as_string(SHEET)
	_check(sheet_src.find("create_swatch_row") != -1,
		"the character sheet offers the SAME swatch row")


## 7. The wiring that puts it in the world, by source (the rig proves the pixels).
func _leg_wiring() -> void:
	var body_src := FileAccess.get_file_as_string(BODY)
	_check(body_src.find("FloatingName.ensure_player(self)") != -1,
		"the player body stamps its own plate")
	_check(body_src.find("title_color_changed") != -1,
		"the body listens for a colour change and restamps")


func _cleanup() -> void:
	if _svc == null:
		return
	var store := DictStore.new(DURABLE_STORE)
	for pid in [GATE_PLAYER, GATE_OTHER]:
		_svc.get("_player_titles").erase(pid)
		store.erase("title:player:" + pid)


func _sources(dir_path: String, out: Dictionary = {}) -> Dictionary:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return out
	for file_name in dir.get_files():
		if file_name.ends_with(".gd"):
			var path := "%s/%s" % [dir_path, file_name]
			out[path] = FileAccess.get_file_as_string(path)
	for sub in dir.get_directories():
		_sources("%s/%s" % [dir_path, sub], out)
	return out
