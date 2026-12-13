## test_starter_kit_live.gd - a fresh hero walks out of creation ARMED.
##
## The defect (measured 2026-12-13 on a live door run of the real journey
## `Start playing` -> `Continue offline` -> `Create New` -> `Choose Human` ->
## `Play Warrior` -> `Enter World`): the kit DID grant -- the log read
## `Granted 2 items to offline_31363 (role=2, class=human_warrior)` and
## `Gave 150 gold` -- but the hero carried its only weapon in the BAG while
## the equipment tab read `[Empty]` on all ten rows. A level-1 player's first
## minute was "open the bag and equip this". The class row, not the role row,
## is the authority for a class's weapon (`starter_kits.tres`), and the kit
## now arms what it grants, into an EMPTY slot only.
##
## What is pinned here:
##   1 ARMED      the class row's own weapon is EQUIPPED in MAIN_HAND, and it is
##                that class's flavour, not the role row's generic sword.
##   2 TABLET     the guaranteed soulbound tablet is equipped, not bagged.
##   3 GOLD       the authored role purse lands once (role 2 -> 150).
##   4 ONCE       a second grant adds nothing and pays nothing twice.
##   5 OWN CHOICE a hero already wearing a weapon keeps it (the kit never
##                overrides worn gear).
##   6 AUTHORED   every granted id comes from the kit record, never a list in
##                code, and the record resolves for every playable class.
##
## Run:
##   godot --headless --path game --script res://tests/test_starter_kit_live.gd
##
## Exit 0 = every leg passed. Any FAIL exits 1; zero checks exits 2.
extends SceneTree

const INVENTORY_SCRIPT := "res://core/components/inventory_component.gd"
const CHAR_DATA_SCRIPT := "res://core/schemas/character_data.gd"
const ITEM_SCRIPT := "res://core/schemas/item.gd"

var _checks: int = 0
var _fails: int = 0


func _initialize() -> void:
	# Autoload lag law: the autoload set is live on the first idle frame.
	_run.call_deferred()


func _check(label: String, cond: bool, detail: String = "") -> void:
	_checks += 1
	if cond:
		print("  PASS " + label)
	else:
		_fails += 1
		print("  FAIL " + label + ((" -- " + detail) if detail != "" else ""))


func _slot_of(item: Item) -> int:
	return int(item.equip_slot) if item != null else -1


func _run() -> void:
	var starter: Node = root.get_node_or_null(NodePath("StarterKitService"))
	var invs: Node = root.get_node_or_null(NodePath("InventoryService"))
	var ds: Node = root.get_node_or_null(NodePath("DataService"))
	_check("the real StarterKitService is present", starter != null)
	_check("the real InventoryService is present", invs != null)
	_check("the real DataService is present", ds != null)
	if starter == null or invs == null or ds == null:
		_finish()
		return

	var kit = ds.call("get_starter_kits")
	_check("the starter kit record resolves", kit != null and kit.is_valid())
	if kit == null or not kit.is_valid():
		_finish()
		return

	var ItemClass: Script = load(ITEM_SCRIPT)
	var main_hand: int = int(ItemClass.EquipSlot.MAIN_HAND)
	var class_row: Array = kit.items_for_class(2, "human_warrior")
	var role_row: Array = kit.items_for(2)
	var authored_weapon := str(class_row[0]) if class_row.size() > 0 else ""
	_check("the Warrior class row authors a weapon", authored_weapon != "",
		"class_row=%s role_row=%s" % [str(class_row), str(role_row)])
	_check("the class row SUPERSEDES the role row for the Warrior",
		authored_weapon != "" and not role_row.has(authored_weapon),
		"class=%s role=%s" % [authored_weapon, str(role_row)])

	# --- 1..3 ARMED, TABLET, GOLD ---------------------------------------
	print("-- grant")
	var InvScript: Script = load(INVENTORY_SCRIPT)
	var CharScript: Script = load(CHAR_DATA_SCRIPT)
	var pid := "starter_kit_live_probe"
	var inv = InvScript.new()
	root.add_child(inv)
	invs.call("register_inventory", pid, inv)
	var data = CharScript.new("human", "human_warrior", "Probe")
	# The production path carries the loaded class record, and the service reads
	# the ROLE off it. Build the same state a created hero has, or the purse leg
	# grades a role-0 fallback instead of the Warrior's own row.
	data.class_data = CharScript.load_class("human_warrior")
	_check("the Warrior class record loads for the probe hero",
		data.class_data != null, "class_data=<null>")
	var probe_role: int = int(data.class_data.get("role")) if data.class_data != null else 0
	var class_id := ""
	if "class_id" in data:
		class_id = str(data.class_id)
	var gold_before: int = inv.get_gold() if inv.has_method("get_gold") else int(inv.get("_gold"))
	starter.call("grant_starter_kit", pid, data)
	await process_frame
	await process_frame

	var worn = inv.get_equipped(main_hand)
	_check("the granted weapon is EQUIPPED in main hand",
		worn != null and str(worn.id) == authored_weapon,
		"worn=%s authored=%s class_id=%s" % [
			(str(worn.id) if worn != null else "<none>"), authored_weapon, class_id])
	_check("the granted weapon is NOT left sitting in the bag",
		inv.find_item(authored_weapon) < 0,
		"bag slot=%d" % int(inv.find_item(authored_weapon)))
	var equipped_tablet = inv.get_equipped_tablet() if inv.has_method("get_equipped_tablet") else null
	_check("the guaranteed soulbound tablet is equipped",
		bool(inv.has_tablet()) and equipped_tablet != null,
		"has_tablet=%s slot=%d" % [str(inv.has_tablet()),
			int(inv.find_tablet_slot()) if inv.has_method("find_tablet_slot") else -1])
	var gold_after: int = inv.get_gold() if inv.has_method("get_gold") else int(inv.get("_gold"))
	var authored_gold: int = int(kit.gold_for(probe_role))
	_check("the authored role purse lands (role 2)",
		gold_after - gold_before == authored_gold and authored_gold > 0,
		"gold %d->%d (authored %d)" % [gold_before, gold_after, authored_gold])

	# --- 4 ONCE ---------------------------------------------------------
	print("-- once")
	starter.call("grant_starter_kit", pid, data)
	await process_frame
	var gold_again: int = inv.get_gold() if inv.has_method("get_gold") else int(inv.get("_gold"))
	var worn_again = inv.get_equipped(main_hand)
	var owned: int = int(inv.count_item(authored_weapon)) \
		+ (1 if worn_again != null and str(worn_again.id) == authored_weapon else 0)
	_check("a second grant adds nothing and pays nothing twice",
		gold_again == gold_after and owned == 1,
		"gold %d (was %d), owned %d" % [gold_again, gold_after, owned])

	# --- 5 OWN CHOICE ---------------------------------------------------
	print("-- own choice")
	var other_id := "wep_iron_sword"
	var other_res = load("res://data/weapons/%s.tres" % other_id)
	var other_item = null
	if other_res != null:
		other_item = ItemClass.from_dict(other_res.to_dict())
	var pid2 := "starter_kit_live_probe_2"
	var inv2 = InvScript.new()
	root.add_child(inv2)
	invs.call("register_inventory", pid2, inv2)
	var pre_worn: bool = inv2.equip_direct(other_item, main_hand) if other_item != null else false
	await process_frame
	var data2 = CharScript.new("human", "human_warrior", "Probe2")
	starter.call("grant_starter_kit", pid2, data2)
	await process_frame
	await process_frame
	var worn2 = inv2.get_equipped(main_hand)
	_check("a hero already wearing a weapon keeps it",
		pre_worn and worn2 != null and str(worn2.id) == other_id,
		"pre_worn=%s worn=%s" % [str(pre_worn),
			(str(worn2.id) if worn2 != null else "<none>")])

	# --- 6 AUTHORED -----------------------------------------------------
	print("-- authored")
	var guaranteed: Array = kit.guaranteed_for_all()
	var every_id_known := true
	for item_id in (class_row + guaranteed):
		var found := false
		for directory in ["items", "weapons", "armors", "accessories", "consumables"]:
			if ResourceLoader.exists("res://data/%s/%s.tres" % [directory, str(item_id)]):
				found = true
				break
		if not found:
			every_id_known = false
			print("    unknown starter id: %s" % str(item_id))
	_check("every Warrior row id resolves to a real item record", every_id_known,
		"ids=%s" % str(class_row + guaranteed))
	var missing_classes: Array = []
	for class_record in ds.call("get_all_classes"):
		if class_record == null:
			continue
		# Resource.get takes ONE argument in 4.7.2 (a default is a parse-time trap
		# AGENTS.md names); read the property directly.
		var cid := str(class_record.get("id"))
		if cid.is_empty():
			continue
		var crow := int(class_record.get("role"))
		if kit.items_for_class(crow, cid).is_empty():
			missing_classes.append(cid)
	_check("every playable class resolves at least one starter item",
		missing_classes.is_empty(), "missing=%s" % str(missing_classes))

	_finish()


func _finish() -> void:
	print("StarterKitLive: %d passed, %d failed" % [_checks - _fails, _fails])
	if _checks == 0:
		quit(2)
		return
	quit(0 if _fails == 0 else 1)
