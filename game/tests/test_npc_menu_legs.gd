## test_npc_menu_legs -- the three NPC menu legs that opened nothing now have a
## door, and the smithy really forges.
##
## Round 92 made an unknown menu id refuse by name, which turned three dead legs
## into three honest refusals: `reforge`, `enchant` and `tavern` are real
## service ids in `npc_entity._dispatch_service`, and each one called
## `MenuManager.open_menu(<id>)` for a panel the registry never built. So the
## press answered `No panel named 'reforge'.` and the player still could not
## reforge.
##
## The answer per leg, from `npc_menu_doors.door_for` (the table that lives in
## its own file: `npc_entity.gd` names autoloads, and compiling it here dies
## with "Identifier not found: DataService" -- see probe_starter_village.gd:41):
##   - ReforgeService -> the SMITHY. `BlacksmithService.attempt_upgrade` is the
##     forge verb and the panel now carries the target / sacrifice / ore picker,
##     so the leg takes the same door the smith does.
##   - EnchantService -> a sentence. No enchant service exists in the tree.
##   - TavernService  -> a sentence. No tavern service exists in the tree.
##
## Legs:
##   1. the smithy carries a forge door and its pickers list the bag
##   2. the forge door reaches the REAL service (the answer carries the roll)
##   3. the sacrifice and one ore really leave the bag
##   4. the attempt either raises the level or reports `forge_ate_it`, and the
##      panel says which in words
##   5. a same-stat sacrifice is refused by the service, in the service's words
##   6. a bag with no ore is refused `ore_not_in_bag`
##   7. the reforge leg names the smithy, and that id is one the registry builds
##   8. enchant and tavern speak their own sentence and open no panel
##   9. an unknown service id has no door at all, and the three dead menu ids
##      are gone from the dispatch (a source law, since the match has no table)
##  10. the dispatch opens the door the table NAMES, so the table is the one
##      owner (a source law: npc_entity cannot be compiled here)
##
## Run:
##   godot --headless --path game --script res://tests/test_npc_menu_legs.gd
extends SceneTree

const BlacksmithUI = preload("res://ui/components/blacksmith_ui.gd")
const InventoryComponent = preload("res://core/components/inventory_component.gd")
const ItemSchema = preload("res://core/schemas/item.gd")
const NPC_ENTITY_PATH := "res://core/entities/npc_entity.gd"
const MENU_MANAGER_PATH := "res://ui/components/menu_manager.gd"
const MenuDoors = preload("res://core/entities/npc_menu_doors.gd")
## A crash inside `_run()` used to leave the tree running until the runner's
## 240 s timeout. The watchdog turns that into a named failure.
const WATCHDOG_S := 75.0

var _pass: int = 0
var _fail: int = 0
var _panels: Array = []
var _done: bool = false


func _initialize() -> void:
	create_timer(WATCHDOG_S).timeout.connect(_on_watchdog)
	call_deferred("_run")


func _on_watchdog() -> void:
	if _done:
		return
	_fail += 1
	printerr("FAIL  the run did not reach its own end (%.0f s watchdog)" % WATCHDOG_S)
	print("NpcMenuLegs: %d passed, %d failed" % [_pass, _fail])
	quit(1)


func _check(cond: bool, label: String, detail: String = "") -> bool:
	var line := label + (("  (" + detail + ")") if detail != "" else "")
	if cond:
		_pass += 1
		print("PASS  " + line)
	else:
		_fail += 1
		printerr("FAIL  " + line)
	return cond


## A gear item shaped for the forge: kind is 0 (weapon) or 1 (armor), rarity is
## the forge's tier, `power` is the primary stat the transfer law compares.
func _gear(item_id: String, kind: int, rarity: int, power: int):
	var item = ItemSchema.new()
	item.id = item_id
	item.display_name = item_id
	item.item_category = kind
	item.rarity = rarity
	if kind == 0:
		item.weapon_damage_min = maxi(1, power - 1)
		item.weapon_damage_max = power
	else:
		item.armor_value = power
	return item


func _bag(target, sacrifice, ore_count: int) -> InventoryComponent:
	var bag := InventoryComponent.new()
	if target != null:
		bag.add_item(target, 1)
	if sacrifice != null:
		bag.add_item(sacrifice, 1)
	if ore_count > 0:
		var ds = root.get_node_or_null("DataService")
		var ore = ds.get_item("res_iron_ore") if ds != null and ds.has_method("get_item") else null
		if ore != null:
			bag.add_item(ore, ore_count)
	return bag


func _source(path: String) -> String:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return ""
	var text := file.get_as_text()
	file.close()
	return text


func _run() -> void:
	var ds = root.get_node_or_null("DataService")
	var ore = ds.get_item("res_iron_ore") if ds != null and ds.has_method("get_item") else null
	_check(ore != null, "the forge's ore resolves through the data law", "res_iron_ore")

	# --- 1. the smithy carries the forge door ------------------------------
	var target = _gear("wep_legs_target", 0, 0, 6)
	var sacrifice = _gear("wep_legs_feed", 0, 0, 7)  # same tier, strictly superior
	var bag := _bag(target, sacrifice, 3)
	var panel = BlacksmithUI.new()
	root.add_child(panel)
	_panels.append(panel)
	panel.set_inventory(bag)
	panel.open_for_player("legs_citizen")
	await process_frame
	await process_frame
	_check(panel.has_method("forge_selected"),
		"the smithy carries a forge door", "forge_selected=%s" % str(panel.has_method("forge_selected")))
	var target_pick: OptionButton = panel.get("_target_pick")
	var ore_pick: OptionButton = panel.get("_ore_pick")
	_check(target_pick != null and target_pick.item_count == 2,
		"the target picker lists the bag's gear", "items=%d" % (target_pick.item_count if target_pick != null else -1))
	_check(ore_pick != null and ore_pick.item_count == 1,
		"the ore picker lists the bag's raw stock", "items=%d" % (ore_pick.item_count if ore_pick != null else -1))

	# --- 2. the forge door reaches the real service ------------------------
	var ore_before: int = bag.count_item("res_iron_ore") if ore != null else 0
	seed(4242)
	var answer: Dictionary = panel.forge_selected(target, sacrifice, ore)
	_check(answer.has("chance"),
		"the forge door reaches the REAL service", "answer=%s" % str(answer))
	# --- 3. the materials really leave the bag ----------------------------
	var ore_after: int = bag.count_item("res_iron_ore") if ore != null else 0
	_check(ore != null and ore_after == ore_before - 1,
		"one ore leaves the bag whether the gamble wins or not",
		"ore %d -> %d" % [ore_before, ore_after])
	_check(bag.count_item("wep_legs_feed") == 0,
		"the sacrifice burns whether the gamble wins or not",
		"sacrifice left=%d" % bag.count_item("wep_legs_feed"))
	# --- 4. the outcome is one of the two real ones, said in words --------
	var ok := bool(answer.get("ok", false))
	var reason := str(answer.get("reason", ""))
	var answer_label: Label = panel.get("_forge_answer")
	_check(ok and int(answer.get("new_level", 0)) == 1
			or (not ok and reason == "forge_ate_it" and int(answer.get("level", -1)) <= 0),
		"the attempt either raises the level or reports the forge ate it",
		"ok=%s new_level=%s reason=%s" % [str(ok), str(answer.get("new_level", "-")), reason])
	_check(answer_label != null and not answer_label.text.strip_edges().is_empty()
			and (("level 1") in answer_label.text if ok else ("ate" in answer_label.text)),
		"the panel says which happened, in words",
		"label='%s'" % (answer_label.text if answer_label != null else "<null>"))

	# --- 5. a same-stat sacrifice is refused, in the service's words ------
	var flat_target = _gear("wep_legs_flat", 0, 0, 6)
	var flat_sacrifice = _gear("wep_legs_flat_feed", 0, 0, 6)  # equal: white, not green
	var flat_bag := _bag(flat_target, flat_sacrifice, 2)
	panel.set_inventory(flat_bag)
	await process_frame
	var refused: Dictionary = panel.forge_selected(flat_target, flat_sacrifice, ore)
	_check(not bool(refused.get("ok", true)) and str(refused.get("reason", "")) == "sacrifice_not_superior",
		"a same-stat sacrifice is refused by the service", "answer=%s" % str(refused))
	_check(answer_label != null and "stronger" in answer_label.text,
		"the refusal reaches the player as the forge's own sentence",
		"label='%s'" % (answer_label.text if answer_label != null else "<null>"))

	# --- 6. a bag with no ore is refused ---------------------------------
	var dry_target = _gear("wep_legs_dry", 0, 0, 6)
	var dry_sacrifice = _gear("wep_legs_dry_feed", 0, 0, 9)
	var dry_bag := _bag(dry_target, dry_sacrifice, 0)
	panel.set_inventory(dry_bag)
	await process_frame
	var dry: Dictionary = panel.forge_selected(dry_target, dry_sacrifice, ore)
	_check(str(dry.get("reason", "")) == "ore_not_in_bag",
		"a bag with no ore is refused ore_not_in_bag", "answer=%s" % str(dry))

	# --- 7. the reforge leg names the smithy ------------------------------
	var reforge: Dictionary = MenuDoors.door_for("ReforgeService")
	var panel_id := str(reforge.get("panel_id", ""))
	_check(panel_id == "blacksmith",
		"the reforge leg names the smithy", "door=%s" % str(reforge))
	var registry_src := _source(MENU_MANAGER_PATH)
	_check(registry_src.find("\"%s\": return _blacksmith_panel" % panel_id) >= 0,
		"that id is one the MenuManager registry really builds", "id='%s'" % panel_id)

	# --- 8. enchant and tavern speak their own sentence -------------------
	for kind in ["EnchantService", "TavernService"]:
		var door: Dictionary = MenuDoors.door_for(kind)
		var words := str(door.get("words", ""))
		_check(not words.is_empty() and str(door.get("panel_id", "")).is_empty(),
			"%s speaks a sentence and opens no panel" % kind,
			"words='%s' panel='%s'" % [words, str(door.get("panel_id", ""))])
	_check(MenuDoors.door_for("EnchantService").get("words", "") != MenuDoors.door_for("TavernService").get("words", ""),
		"enchant and tavern do not share one copy of words",
		"enchant='%s' tavern='%s'" % [str(MenuDoors.door_for("EnchantService").get("words", "")),
			str(MenuDoors.door_for("TavernService").get("words", ""))])

	# --- 9. an unknown id has no door, and the dead ids are gone ----------
	_check(MenuDoors.door_for("NothingService").is_empty(),
		"an unknown service id has no door",
		"door=%s" % str(MenuDoors.door_for("NothingService")))
	var npc_src := _source(NPC_ENTITY_PATH)
	var dead := []
	for dead_id in ["reforge", "enchant", "tavern"]:
		if npc_src.find("open_menu(\"%s\")" % dead_id) >= 0:
			dead.append(dead_id)
	_check(dead.is_empty(),
		"the dispatch no longer opens a menu id nobody registered", "dead=%s" % str(dead))

	# --- 10. the dispatch opens the door the TABLE names ------------------
	_check(npc_src.find("_open_service_door(\"ReforgeService\")") >= 0
			and npc_src.find("_open_service_door(\"EnchantService\")") >= 0
			and npc_src.find("_open_service_door(\"TavernService\")") >= 0,
		"every service leg goes through the one door opener",
		"reforge=%s enchant=%s tavern=%s" % [
			str(npc_src.find("_open_service_door(\"ReforgeService\")") >= 0),
			str(npc_src.find("_open_service_door(\"EnchantService\")") >= 0),
			str(npc_src.find("_open_service_door(\"TavernService\")") >= 0)])
	_check(npc_src.find("MenuDoors.door_for") >= 0,
		"the opener reads the table instead of a second copy of the answer",
		"table read=%s" % str(npc_src.find("MenuDoors.door_for") >= 0))
	var every_door_ok := true
	var bad_door := ""
	for sid in MenuDoors.door_ids():
		var d: Dictionary = MenuDoors.door_for(sid)
		if str(d.get("panel_id", "")).is_empty() and str(d.get("words", "")).is_empty():
			every_door_ok = false
			bad_door = sid
	_check(every_door_ok,
		"every door in the table either names a panel or says a sentence",
		"ids=%s empty='%s'" % [str(MenuDoors.door_ids()), bad_door])

	for node in _panels:
		if is_instance_valid(node):
			node.queue_free()
	_done = true
	print("NpcMenuLegs: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
