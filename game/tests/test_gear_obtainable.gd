## test_gear_obtainable.gd - a sword you can never get is scenery.
##
## Every gear asset in `data/models/gear` has an item record, and the survey
## that opened this lane measured the consequence of not saying where items
## come from: TEN of the twelve gear items were named by no `.tres` and no
## non-test code. They were still buyable -- the village general store stocks
## `by_category` over every category -- so the claim "unobtainable" was a
## reference count, not a player symptom. The real defect is the one this gate
## now states: an item that no door NAMES rides on a category sweep nobody
## authored, so changing one `item_category` or one vendor's category list
## silently removes a set piece from the game and every test stays green.
##
## The law: every gear item is named by an AUTHORED door -- a vendor's own
## catalog, a loot table row whose table a real body can drop, or a quest
## reward -- and that door DELIVERS through the live services, not through a
## second roll written here.
##
## Fails-first: take `item_gear_sword_canon` out of the smithy's catalog and
## the sweep reds naming it.
extends SceneTree

const Item = preload("res://core/schemas/item.gd")
const InventoryComponent = preload("res://core/components/inventory_component.gd")
const LootTableSchema = preload("res://core/schemas/loot_table.gd")

const ITEM_DIR := "res://data/items"
const TABLE_DIR := "res://data/loot_tables"
const QUEST_DIR := "res://data/quests"
const OFFER_DIR := "res://data/npc_offerings"
const ENEMY_DIR := "res://data/enemies"
const GEAR_ASSET := "res://data/models/gear/%s.tres"

const SWORD := "item_gear_sword_canon"
const CLOAK := "item_gear_cloak_canon"
const SMITHY_SHELF := "vendor_smithy_iron"
const HUMAN_SHELF := "vendor_quartermaster_human"
const HUMAN_NPC := "npc_haven_quartermaster"
const ARMOR_CHEST := "arm_guardian_chest"
const AKKAN_SHELF := "vendor_quartermaster_akkan"
const AKKAN_NPC := "npc_highlands_quartermaster"
const ARMOR_PAULDRONS := "arm_bulwark_pauldrons"
const HUNT := "quest_wolves_hunt"
## Six pieces ride the dungeon tables; 400 rolls at their authored rates make a
## miss astronomically unlikely (the worst is 0.08 -> p(no hit) ~ 1e-15).
const ROLLS := 400
const LOOT_PIECES := [
	"item_gear_helm_canon", "item_gear_pauldrons_canon", "item_gear_girdle_canon",
	"item_gear_breastplate_canon", "item_gear_staff_canon", "item_gear_boots_canon",
]

var _pass: int = 0
var _fail: int = 0
var _done: bool = false


func _initialize() -> void:
	call_deferred("_run")


func _check(cond: bool, label: String, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("PASS  ", label, (" -- " + detail) if detail != "" else "")
	else:
		_fail += 1
		printerr("FAIL  ", label, (" -- " + detail) if detail != "" else "")


func _finish() -> void:
	if _done:
		return
	_done = true
	var receipts = load("res://tests/support/test_receipts.gd")
	receipts.finish(_pass, _fail, "test_gear_obtainable")


func _files(dir_path: String) -> Array:
	var out: Array = []
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return out
	dir.list_dir_begin()
	var file := dir.get_next()
	while file != "":
		if file.ends_with(".tres"):
			out.append(file)
		file = dir.get_next()
	dir.list_dir_end()
	out.sort()
	return out


# --- the catalog -----------------------------------------------------------

## Every item record that draws a gear asset. The asset is the join: an item
## with `gear_model_id` set is gear, whatever else it calls itself.
func _gear_items() -> Array:
	var out: Array = []
	for file in _files(ITEM_DIR):
		var item = load(ITEM_DIR + "/" + file)
		if item == null or not item is Item:
			continue
		if str(item.gear_model_id).is_empty():
			continue
		out.append(item)
	return out


## Loot tables a real body can reach: whatever an enemy template names as its
## primary or secondary table. A table only a test loads pays nobody.
func _reachable_tables() -> Array:
	var out: Array = []
	for file in _files(ENEMY_DIR):
		var template = load(ENEMY_DIR + "/" + file)
		if template == null:
			continue
		for field in ["loot_table_id", "secondary_loot_table_id"]:
			if field in template:
				var tid := str(template.get(field))
				if not tid.is_empty() and not out.has(tid):
					out.append(tid)
	return out


## Every door that NAMES one of these ids, split by whether the door is
## authored for the item (`explicit`) or inherited from a vendor's category
## sweep (`implicit`). One function, so the sweep and the negative control ask
## the same question.
func _doors(gear_ids: Array) -> Dictionary:
	var explicit := {}
	var implicit := {}
	var by_id := {}
	for file in _files(ITEM_DIR):
		var item = load(ITEM_DIR + "/" + file)
		if item != null and item is Item:
			by_id[str(item.id)] = item

	for file in _files(OFFER_DIR):
		var off = load(OFFER_DIR + "/" + file)
		if off == null or not ("type" in off) or str(off.type) != "vendor":
			continue
		for entry in off.catalog_items:
			if not entry is Dictionary:
				continue
			var iid := str(entry.get("item_id", ""))
			if iid.is_empty() or not gear_ids.has(iid):
				continue
			explicit[iid] = explicit.get(iid, []) + ["shelf:%s" % str(off.id)]
		if str(off.stock_mode) == "by_category" or str(off.stock_mode) == "mixed":
			for iid in gear_ids:
				var item = by_id.get(iid)
				if item != null and off.sell_categories.has(int(item.item_category)):
					implicit[iid] = implicit.get(iid, []) + ["category:%s" % str(off.id)]

	var reachable := _reachable_tables()
	for file in _files(TABLE_DIR):
		var table = load(TABLE_DIR + "/" + file)
		if table == null or not table is LootTableSchema:
			continue
		var tid := str(table.id)
		for entry in table.entries:
			if not entry is Dictionary:
				continue
			var iid := str(entry.get("item_id", ""))
			if iid.is_empty() or not gear_ids.has(iid):
				continue
			var door := "loot:%s" % tid
			if not reachable.has(tid):
				door += " (no body drops this table)"
			explicit[iid] = explicit.get(iid, []) + [door]

	for file in _files(QUEST_DIR):
		var quest = load(QUEST_DIR + "/" + file)
		if quest == null or not ("rewards" in quest):
			continue
		for reward in quest.rewards:
			if not reward is Dictionary or str(reward.get("type", "")) != "item":
				continue
			var iid := str(reward.get("id", ""))
			if iid.is_empty() or not gear_ids.has(iid):
				continue
			explicit[iid] = explicit.get(iid, []) + ["quest:%s" % str(quest.id)]
	return {"explicit": explicit, "implicit": implicit}


## Ids with no authored door, named with what they DO have so the reader can
## tell "inherited from a category sweep" from "nothing at all".
func _unauthored(ids: Array, doors: Dictionary) -> Array:
	var explicit: Dictionary = doors.get("explicit", {})
	var implicit: Dictionary = doors.get("implicit", {})
	var offenders: Array = []
	for iid in ids:
		if explicit.has(iid):
			continue
		var inherited: Array = implicit.get(iid, [])
		offenders.append("%s (only %s)" % [iid, str(inherited)] if not inherited.is_empty() else str(iid))
	return offenders


func _count(inv, id: String) -> int:
	var n := 0
	if inv == null:
		return n
	for i in range(inv.get_total_slots()):
		var it = inv.get_item(i)
		if it != null and str(it.id) == id:
			n += maxi(1, int(it.current_stack))
	return n


# --- the run ---------------------------------------------------------------

func _run() -> void:
	await process_frame
	var ds: Node = root.get_node_or_null("DataService")
	var inv_svc: Node = root.get_node_or_null("InventoryService")
	var qs: Node = root.get_node_or_null("QuestService")
	_check(ds != null and inv_svc != null and qs != null,
		"DataService, InventoryService and QuestService are up",
		"ds=%s inv=%s quests=%s" % [str(ds != null), str(inv_svc != null), str(qs != null)])
	if ds == null or inv_svc == null or qs == null:
		_finish()
		return

	# --- A. the catalog: every gear item resolves and draws a real asset.
	var gear := _gear_items()
	var ids: Array = []
	var missing_assets: Array = []
	for item in gear:
		ids.append(str(item.id))
		if not ResourceLoader.exists(GEAR_ASSET % str(item.gear_model_id)):
			missing_assets.append("%s -> %s" % [str(item.id), str(item.gear_model_id)])
	_check(gear.size() == 12, "every gear item record is read", "%d items" % gear.size())
	_check(missing_assets.is_empty(), "every gear item draws an asset that exists", str(missing_assets))

	# --- B. the law: one authored door per item.
	var doors := _doors(ids)
	var offenders := _unauthored(ids, doors)
	_check(offenders.is_empty(), "every gear item is NAMED by an authored door (not a category sweep)",
		str(offenders))
	var explicit_map: Dictionary = doors.get("explicit", {})
	for iid in ids:
		print("  door  %s <- %s" % [iid, str(explicit_map.get(iid, []))])

	# --- C. a loot row only pays if a body can drop the table.
	var unreachable: Array = []
	for iid in ids:
		for door in explicit_map.get(iid, []):
			var text := str(door)
			if text.begins_with("loot:") and text.contains("no body drops this table"):
				unreachable.append("%s <- %s" % [iid, text])
	_check(unreachable.is_empty(), "every looted gear piece rides a table a real body drops", str(unreachable))

	# --- D. the vendor door delivers: the smithy sells the sword, for gold.
	var shelf = load("res://data/npc_offerings/%s.tres" % SMITHY_SHELF)
	var smith = load("res://data/npc/npc_blacksmith_village.tres")
	_check(shelf != null and smith != null, "the village smithy and its shelf resolve")
	if shelf != null and smith != null:
		var pid := "gear_obtainable_buyer"
		var bag := InventoryComponent.new()
		bag.set_owner_id(pid)
		root.add_child(bag)
		inv_svc.register_inventory(pid, bag)
		bag.add_gold(5000)
		var before: int = bag.get_gold()
		var vendor = load("res://core/services/vendor_service.gd").singleton()
		var r: Dictionary = vendor.buy_item(pid, shelf, smith, SWORD, 1)
		_check(bool(r.get("success", false)), "the smithy sells the Concord Longsword",
			str(r.get("message", "")))
		_check(_count(bag, SWORD) == 1, "the purchased sword is in the bag", "count=%d" % _count(bag, SWORD))
		_check(bag.get_gold() < before, "the purchase charged gold", "%d -> %d" % [before, bag.get_gold()])

		# --- E. the quest door delivers: the hunt pays the cloak.
		var accepted: bool = bool(qs.accept_quest(pid, HUNT))
		_check(accepted, "the wolf hunt can be accepted", "")
		for i in range(10):
			qs.update_quest_progress(pid, 0, "Wolf", 1)
		var turned: bool = bool(qs.turn_in_quest(pid, HUNT))
		_check(turned, "the wolf hunt turns in", "")
		_check(_count(bag, CLOAK) == 1, "the hunt's reward lands the cloak in the bag",
			"count=%d" % _count(bag, CLOAK))

		inv_svc.unregister_inventory(pid)
		inv_svc.persist_inventory(pid)
		bag.queue_free()

	# --- F. the loot door delivers: the authored rows actually roll.
	var seen := {}
	var tables_rolled: Array = []
	for file in _files(TABLE_DIR):
		var table = load(TABLE_DIR + "/" + file)
		if table == null or not table is LootTableSchema:
			continue
		var names := false
		for entry in table.entries:
			if entry is Dictionary and LOOT_PIECES.has(str(entry.get("item_id", ""))):
				names = true
		if not names:
			continue
		tables_rolled.append(str(table.id))
		for i in range(ROLLS):
			var roll: Dictionary = table.roll_drop(null, 1.0)
			for picked in roll.get("items", []):
				var iid := str(picked.get("item_id", "")) if picked is Dictionary else str(picked)
				if not iid.is_empty():
					seen[iid] = int(seen.get(iid, 0)) + 1
	var never: Array = []
	for iid in LOOT_PIECES:
		if int(seen.get(iid, 0)) == 0:
			never.append(iid)
	_check(tables_rolled.size() >= 3, "the dungeon tables that carry gear are read",
		"%d tables: %s" % [tables_rolled.size(), str(tables_rolled)])
	print("  rolled %s over %d x %d" % [str(seen), tables_rolled.size(), ROLLS])
	_check(never.is_empty(), "every looted gear piece rolls out of its table", str(never))

	# --- G. the control: an id no door names is named by the sweep.
	var control_ids: Array = ids.duplicate()
	control_ids.append("item_gear_probe_orphan")
	var named := _unauthored(control_ids, doors)
	_check(named.size() == 1 and str(named[0]) == "item_gear_probe_orphan",
		"the sweep names an item that no door names", str(named))

	# --- H. the Haven Wall Plate has a named shelf door, and the till delivers it.
	var human_shelf = load("res://data/npc_offerings/%s.tres" % HUMAN_SHELF)
	var human_npc = load("res://data/npc/%s.tres" % HUMAN_NPC)
	var has_row := false
	var row_rank := -1
	if human_shelf != null:
		for entry in human_shelf.catalog_items:
			if entry is Dictionary and str(entry.get("item_id", "")) == ARMOR_CHEST:
				has_row = true
				row_rank = int(entry.get("min_rank", 0))
	_check(human_shelf != null and human_npc != null and has_row and row_rank == 2,
		"the Haven Wall Plate is named on the Haven Alliance Stores shelf at Honoured",
		"row=%s rank=%d" % [str(has_row), row_rank])
	if has_row and human_shelf != null and human_npc != null:
		var pid := "arm_guardian_source_buyer"
		var bag := InventoryComponent.new()
		bag.set_owner_id(pid)
		root.add_child(bag)
		inv_svc.register_inventory(pid, bag)
		bag.add_gold(5000)
		var es: Node = root.get_node_or_null("EntityService")
		var E: GDScript = load("res://core/entities/entity.gd")
		var hero = E.new()
		hero.entity_id = pid
		hero.display_name = pid
		hero.level = 10
		hero.entity_type = E.EntityType.PLAYER
		root.add_child(hero)
		if es != null and es.has_method("register_entity"):
			es.register_entity(hero, null, pid)
		elif es != null:
			es._entities[pid] = hero
		var fsvc: Node = root.get_node_or_null("FactionManager")
		if fsvc != null:
			fsvc.set_reputation(pid, "faction_human", 250)
		var vendor = load("res://core/services/vendor_service.gd").singleton()
		var gold_before: int = bag.get_gold()
		var r: Dictionary = vendor.buy_item(pid, human_shelf, human_npc, ARMOR_CHEST, 1)
		_check(bool(r.get("success", false)), "an Honoured level-10 hero buys the Haven Wall Plate from Maren",
			str(r.get("message", "")))
		_check(_count(bag, ARMOR_CHEST) == 1, "the purchased Haven Wall Plate is in the bag",
			"count=%d" % _count(bag, ARMOR_CHEST))
		_check(bag.get_gold() < gold_before, "the plate purchase charged gold",
			"%d -> %d" % [gold_before, bag.get_gold()])
		inv_svc.unregister_inventory(pid)
		inv_svc.persist_inventory(pid)
		bag.queue_free()

	# --- I. the Bulwark Anchor Plate has a named shelf door, and the till delivers it.
	var akkan_shelf = load("res://data/npc_offerings/%s.tres" % AKKAN_SHELF)
	var akkan_npc = load("res://data/npc/%s.tres" % AKKAN_NPC)
	var has_pauldron_row := false
	var pauldron_rank := -1
	if akkan_shelf != null:
		for entry in akkan_shelf.catalog_items:
			if entry is Dictionary and str(entry.get("item_id", "")) == ARMOR_PAULDRONS:
				has_pauldron_row = true
				pauldron_rank = int(entry.get("min_rank", 0))
	_check(akkan_shelf != null and akkan_npc != null and has_pauldron_row and pauldron_rank == 2,
		"the Bulwark Anchor Plate is named on the Highlands Horde Stores shelf at Gate-Warden",
		"row=%s rank=%d" % [str(has_pauldron_row), pauldron_rank])
	if has_pauldron_row and akkan_shelf != null and akkan_npc != null:
		var ppid := "arm_bulwark_source_buyer"
		var pbag := InventoryComponent.new()
		pbag.set_owner_id(ppid)
		root.add_child(pbag)
		inv_svc.register_inventory(ppid, pbag)
		pbag.add_gold(5000)
		var pes: Node = root.get_node_or_null("EntityService")
		var PE: GDScript = load("res://core/entities/entity.gd")
		var phero = PE.new()
		phero.entity_id = ppid
		phero.display_name = ppid
		phero.level = 10
		phero.entity_type = PE.EntityType.PLAYER
		root.add_child(phero)
		if pes != null and pes.has_method("register_entity"):
			pes.register_entity(phero, null, ppid)
		elif pes != null:
			pes._entities[ppid] = phero
		var pfsvc: Node = root.get_node_or_null("FactionManager")
		if pfsvc != null:
			pfsvc.set_reputation(ppid, "faction_akkan", 250)
		var pvendor = load("res://core/services/vendor_service.gd").singleton()
		var pgold_before: int = pbag.get_gold()
		var pr: Dictionary = pvendor.buy_item(ppid, akkan_shelf, akkan_npc, ARMOR_PAULDRONS, 1)
		_check(bool(pr.get("success", false)), "a Gate-Warden level-10 hero buys the Bulwark Anchor Plate from Dagr",
			str(pr.get("message", "")))
		_check(_count(pbag, ARMOR_PAULDRONS) == 1, "the purchased Bulwark Anchor Plate is in the bag",
			"count=%d" % _count(pbag, ARMOR_PAULDRONS))
		_check(pbag.get_gold() < pgold_before, "the pauldron purchase charged gold",
			"%d -> %d" % [pgold_before, pbag.get_gold()])
		inv_svc.unregister_inventory(ppid)
		inv_svc.persist_inventory(ppid)
		pbag.queue_free()

	_finish()
