## test_craft_flow.gd -- the blacksmith's chain, end to end.
##
## `test_crafting_loop` already proves the gate's arithmetic (partial consumes,
## bill naming, a full bag, the mount ledger, the citizen law). This gate asks
## the question a player asks: can a body standing in the starter town actually
## turn ore into gear?
##
##   1. every recipe resolves: every input, output and byproduct is real data;
##   2. every INPUT is named by an AUTHORED door -- a vendor shelf row, a loot
##      row on a table a real body drops, or another recipe's output. A category
##      sweep is printed as `inherited` and is NOT an authored door (the same
##      law `test_gear_obtainable` holds for gear);
##   3. the level gate speaks: an item's `required_level` is the law, and a
##      crafter under it is refused by name with required/have;
##   4. the station gate speaks: a FORGE recipe handed to a WORKBENCH is
##      refused by name, and a hand-craft recipe is legal anywhere;
##   5. the CHAIN crafts: copper ore -> copper ingot -> copper cleaver through
##      the one gate, consuming exactly the authored bill, with the authored
##      failure posture (0.1) retried rather than assumed away.
##
## Fails-first (measured before the data fix): six inputs and eleven input rows
## had no authored door -- `res_copper_ore`, `res_hemp_cord`, `res_scale_plate`,
## `res_salvage_plate`, `res_shoal_pearl`, `res_sinew_thread` -- so the tier-1
## copper cleaver was craftable only because two vendors sweep category 4.
extends SceneTree

const Item = preload("res://core/schemas/item.gd")
const LootTableSchema = preload("res://core/schemas/loot_table.gd")
const InventoryComponent = preload("res://core/components/inventory_component.gd")
const RecipeData = preload("res://core/schemas/recipe_data.gd")

const RECIPE_DIR := "res://data/recipes"
const ITEM_DIRS := ["res://data/items", "res://data/resources", "res://data/consumables",
	"res://data/accessories", "res://data/armors", "res://data/weapons"]
const OFFER_DIR := "res://data/npc_offerings"
const TABLE_DIR := "res://data/loot_tables"
const ENEMY_DIR := "res://data/enemies"
const QUEST_DIR := "res://data/quests"

const SHELF := "vendor_craft_shelf"
const SHELF_NPC := "res://data/npc/npc_merchant_general.tres"
const CLEAVER := "recipe_copper_cleaver"
const INGOT := "recipe_copper_ingot"
const MYTHRIL_BLADE := "recipe_mythril_shortblade"
const HAND_RECIPE := "recipe_reed_breather"
const CHAIN := ["res_copper_ore", "res_copper_ingot", "res_hemp_cord", "wep_copper_cleaver"]

var _pass: int = 0
var _fail: int = 0
var _done: bool = false
var _bodies: Array = []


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
	for body in _bodies:
		var es = root.get_node_or_null("EntityService")
		if es != null and is_instance_valid(body):
			es.unregister_entity(body, "test_craft_flow")
		if is_instance_valid(body):
			body.queue_free()
	var receipts = load("res://tests/support/test_receipts.gd")
	receipts.finish(_pass, _fail, "test_craft_flow")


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


# --- the catalogs ----------------------------------------------------------

## id -> item_category, over every item-shaped data dir. The RECORD is the join
## every door below reads, so a missing record is itself a finding.
func _items() -> Dictionary:
	var out := {}
	for dir_path in ITEM_DIRS:
		for file in _files(dir_path):
			var item = load(dir_path + "/" + file)
			if item == null or not item is Item:
				continue
			out[str(item.id)] = int(item.item_category)
	return out


func _recipes() -> Dictionary:
	var out := {}
	for file in _files(RECIPE_DIR):
		var recipe = load(RECIPE_DIR + "/" + file)
		if recipe == null or not recipe is RecipeData:
			continue
		out[str(recipe.id)] = recipe
	return out


## Loot tables a real body can reach: whatever an enemy template names. A table
## only a test (or nobody) loads pays no player.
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


## The authored doors, one map per kind: shelf row, reachable loot row, recipe
## output, quest reward. `inherited` is separate because a category sweep is
## not an authored naming.
func _doors(ids: Array, recipes: Dictionary) -> Dictionary:
	var shelf := {}
	var loot := {}
	var loot_dead := {}
	var produced := {}
	var quest := {}
	var inherited := {}
	var by_item_category := {}

	for r_id in recipes.keys():
		var recipe = recipes[r_id]
		var out_id := str(recipe.output.get("item_id", ""))
		if not out_id.is_empty():
			produced[out_id] = produced.get(out_id, []) + ["recipe:%s" % r_id]

	for file in _files(OFFER_DIR):
		var off = load(OFFER_DIR + "/" + file)
		if off == null or not ("type" in off) or str(off.type) != "vendor":
			continue
		for entry in off.catalog_items:
			if not (entry is Dictionary):
				continue
			var iid := str(entry.get("item_id", ""))
			if ids.has(iid):
				shelf[iid] = shelf.get(iid, []) + ["shelf:%s" % str(off.id)]
		if str(off.stock_mode) == "by_category" or str(off.stock_mode) == "mixed":
			for cat in off.sell_categories:
				by_item_category[int(cat)] = by_item_category.get(int(cat), []) + ["category:%s" % str(off.id)]

	var reachable := _reachable_tables()
	for file in _files(TABLE_DIR):
		var table = load(TABLE_DIR + "/" + file)
		if table == null or not table is LootTableSchema:
			continue
		var tid := str(table.id)
		for entry in table.entries:
			if not (entry is Dictionary):
				continue
			var iid := str(entry.get("item_id", ""))
			if not ids.has(iid):
				continue
			if reachable.has(tid):
				loot[iid] = loot.get(iid, []) + ["loot:%s" % tid]
			else:
				loot_dead[iid] = loot_dead.get(iid, []) + ["loot:%s (no body drops this table)" % tid]

	for file in _files(QUEST_DIR):
		var q = load(QUEST_DIR + "/" + file)
		if q == null or not ("rewards" in q):
			continue
		for reward in q.rewards:
			if not (reward is Dictionary) or str(reward.get("type", "")) != "item":
				continue
			var iid := str(reward.get("id", ""))
			if ids.has(iid):
				quest[iid] = quest.get(iid, []) + ["quest:%s" % str(q.id)]

	return {
		"shelf": shelf, "loot": loot, "loot_dead": loot_dead,
		"produced": produced, "quest": quest, "inherited": inherited,
		"by_item_category": by_item_category,
	}


func _authored_doors(iid: String, doors: Dictionary) -> Array:
	var out: Array = []
	for kind in ["shelf", "loot", "produced", "quest"]:
		out += doors.get(kind, {}).get(iid, [])
	return out


## A door a player can reach but that nobody authored (a category sweep). Printed
## so a reader can tell "inherited" from "nothing at all".
func _inherited_doors(iid: String, doors: Dictionary, items: Dictionary) -> Array:
	var out: Array = []
	var cat = items.get(iid)
	if cat != null:
		out += doors.get("by_item_category", {}).get(int(cat), [])
	out += doors.get("loot_dead", {}).get(iid, [])
	return out


# --- the run ---------------------------------------------------------------

func _count(inv, id: String) -> int:
	var n := 0
	if inv == null:
		return n
	for i in range(inv.get_total_slots()):
		var it = inv.get_item(i)
		if it != null and str(it.id) == id:
			n += maxi(1, int(it.current_stack))
	return n


func _bag(pid: String, inv_svc) -> Node:
	var bag = InventoryComponent.new()
	bag.set_owner_id(pid)
	root.add_child(bag)
	inv_svc.register_inventory(pid, bag)
	return bag


func _hero(pid: String, level: int) -> Node:
	var PlayerScript = load("res://entities/player/player_base.gd")
	var body = PlayerScript.new()
	body.display_name = pid
	body.entity_id = pid
	body.level = level
	root.add_child(body)
	_bodies.append(body)
	var es = root.get_node_or_null("EntityService")
	if es != null:
		es.register_entity(body, null, pid)
	return body


func _run() -> void:
	await process_frame
	await process_frame
	var ds: Node = root.get_node_or_null("DataService")
	var inv_svc: Node = root.get_node_or_null("InventoryService")
	var cs: Node = root.get_node_or_null("CraftingService")
	_check(ds != null and inv_svc != null and cs != null,
		"the catalog, the purse and the forge are up",
		"ds=%s inv=%s craft=%s" % [str(ds != null), str(inv_svc != null), str(cs != null)])
	if ds == null or inv_svc == null or cs == null:
		_finish()
		return

	var recipes := _recipes()
	var items := _items()
	_check(recipes.size() >= 40, "every recipe is read", "%d recipes" % recipes.size())

	# --- A. every id a recipe names resolves -----------------------------
	var all_ids := {}
	var unresolved: Array = []
	var unresolved_out: Array = []
	var unresolved_by: Array = []
	for r_id in recipes.keys():
		var recipe = recipes[r_id]
		for entry in recipe.inputs:
			var iid := str(entry.get("item_id", "")) if (entry is Dictionary) else ""
			all_ids[iid] = true
			if iid.is_empty() or not items.has(iid):
				unresolved.append("%s -> input %s" % [r_id, iid])
		var out_id := str(recipe.output.get("item_id", ""))
		if not out_id.is_empty():
			all_ids[out_id] = true
		if out_id.is_empty() or (not items.has(out_id) and ds.get_mount(out_id) == null):
			unresolved_out.append("%s -> %s" % [r_id, out_id])
		for by in recipe.byproducts:
			var bid := str(by.get("item_id", "")) if (by is Dictionary) else ""
			if bid.is_empty() or not items.has(bid):
				unresolved_by.append("%s -> byproduct %s" % [r_id, bid])
	_check(unresolved.is_empty(), "every recipe input is real data", str(unresolved))
	_check(unresolved_out.is_empty(), "every recipe output resolves (an item or a mount)", str(unresolved_out))
	_check(unresolved_by.is_empty(), "every recipe byproduct is real data", str(unresolved_by))

	# --- B. every input is named by an AUTHORED door --------------------
	var doors := _doors(all_ids.keys(), recipes)
	var unauthored: Array = []
	for r_id in recipes.keys():
		var recipe = recipes[r_id]
		for entry in recipe.inputs:
			var iid := str(entry.get("item_id", "")) if (entry is Dictionary) else ""
			if not _authored_doors(iid, doors).is_empty():
				continue
			var inherited := _inherited_doors(iid, doors, items)
			var note := "%s (only %s)" % [iid, str(inherited)] if not inherited.is_empty() else str(iid)
			unauthored.append("%s needs %s" % [r_id, note])
	_check(unauthored.is_empty(), "every recipe input is NAMED by an authored door", str(unauthored))
	for iid in CHAIN:
		print("  door  %s <- authored %s | inherited %s" % [
			iid, str(_authored_doors(iid, doors)), str(_inherited_doors(iid, doors, items))])

	# --- C. the salvage shelf stocks the chain's raw goods ---------------
	var shelf = load("res://data/npc_offerings/%s.tres" % SHELF)
	var shelf_npc = load(SHELF_NPC)
	_check(shelf != null and shelf_npc != null, "the salvage shelf and the merchant who offers it resolve",
		"%s / %s" % [SHELF, SHELF_NPC])
	if shelf != null and shelf_npc != null:
		var buyer := "craft_flow_vendor"
		var bbag := _bag(buyer, inv_svc)
		bbag.add_gold(400)
		var vendor = load("res://core/services/vendor_service.gd").singleton()
		var bought: Dictionary = vendor.buy_item(buyer, shelf, shelf_npc, "res_copper_ore", 4)
		var bought_cord: Dictionary = vendor.buy_item(buyer, shelf, shelf_npc, "res_hemp_cord", 1)
		_check(bool(bought.get("success", false)) and _count(bbag, "res_copper_ore") == 4,
			"the shelf sells copper ore", str(bought.get("message", "")))
		_check(bool(bought_cord.get("success", false)) and _count(bbag, "res_hemp_cord") == 1,
			"the shelf sells hemp cord", str(bought_cord.get("message", "")))
		inv_svc.unregister_inventory(buyer)
		bbag.queue_free()

	# --- D. the level gate speaks ---------------------------------------
	var low_pid := "craft_flow_low"
	var low_bag := _bag(low_pid, inv_svc)
	low_bag.add_item(ds.get_item("res_mythril_shard"), 3)
	low_bag.add_item(ds.get_item("res_sinew_thread"), 2)
	_hero(low_pid, 1)
	await process_frame
	var low: Dictionary = cs.craft(low_pid, MYTHRIL_BLADE)
	_check(str(low.get("reason", "")) == "level_too_low",
		"a level-1 crafter is refused a level-11 recipe BY NAME",
		"reason='%s' required=%s have=%s" % [str(low.get("reason", "")),
			str(low.get("required_level", "?")), str(low.get("have_level", "?"))])
	_check(int(low.get("required_level", -1)) == 11 and int(low.get("have_level", -1)) == 1,
		"the level refusal carries required and have", "%s" % str(low))
	_check(_count(low_bag, "res_mythril_shard") == 3 and _count(low_bag, "res_sinew_thread") == 2,
		"the level refusal eats nothing",
		"shard=%d sinew=%d" % [_count(low_bag, "res_mythril_shard"), _count(low_bag, "res_sinew_thread")])
	var es = root.get_node_or_null("EntityService")
	var hero = es.get_entity(low_pid) if es != null else null
	if hero != null:
		hero.level = 11
	var raised: Dictionary = cs.craft(low_pid, MYTHRIL_BLADE)
	_check(str(raised.get("reason", "")) != "level_too_low",
		"the same crafter at level 11 passes the level gate",
		"reason='%s' level_gate=%s" % [str(raised.get("reason", "")), str(raised.get("level_gate", "?"))])
	inv_svc.unregister_inventory(low_pid)
	low_bag.queue_free()

	# --- D2. an unresolved body cannot carry a level-2+ recipe ----------
	# `level_gate: unresolved` used to be a PASS: a script-mode bag (no
	# registered body) crafted anything, which is how the level-8 abyssal
	# breather still crafted in test_sundered_deep_economy. The level-1
	# hand-craft rung stays legal without a body; everything above it
	# needs a body the service can actually read.
	var faceless_pid := "craft_flow_faceless"
	var faceless_bag := _bag(faceless_pid, inv_svc)
	faceless_bag.add_item(ds.get_item("res_timber"), 1)
	var faceless: Dictionary = cs.craft(faceless_pid, HAND_RECIPE)
	_check(str(faceless.get("reason", "")) == "level_unresolved",
		"a bodyless crafter is refused a level-2 recipe BY NAME",
		"reason='%s' required=%s level_gate=%s" % [str(faceless.get("reason", "")),
			str(faceless.get("required_level", "?")), str(faceless.get("level_gate", "?"))])
	_check(int(faceless.get("required_level", -1)) == 2
			and str(faceless.get("level_gate", "")) == "unresolved",
		"the unresolved refusal reports the gate it could not speak",
		"required=%s level_gate=%s" % [str(faceless.get("required_level", "?")),
			str(faceless.get("level_gate", "?"))])
	_check(_count(faceless_bag, "res_timber") == 1,
		"the unresolved refusal eats nothing", "timber=%d" % _count(faceless_bag, "res_timber"))
	# The legal bodyless rung: a level-1 recipe is the hand-craft door.
	var faceless_low_pid := "craft_flow_faceless_low"
	var faceless_low_bag := _bag(faceless_low_pid, inv_svc)
	faceless_low_bag.add_item(ds.get_item("res_copper_ore"), 2)
	var faceless_low: Dictionary = cs.craft(faceless_low_pid, INGOT)
	_check(str(faceless_low.get("reason", "")) != "level_unresolved",
		"a level-1 recipe still crafts without a registered body",
		"reason='%s' level_gate=%s" % [str(faceless_low.get("reason", "")),
			str(faceless_low.get("level_gate", "?"))])
	inv_svc.unregister_inventory(faceless_pid)
	faceless_bag.queue_free()
	inv_svc.unregister_inventory(faceless_low_pid)
	faceless_low_bag.queue_free()

	# --- E. the station gate speaks -------------------------------------
	var st_pid := "craft_flow_station"
	var st_bag := _bag(st_pid, inv_svc)
	st_bag.add_item(ds.get_item("res_copper_ingot"), 2)
	st_bag.add_item(ds.get_item("res_hemp_cord"), 1)
	# The hand recipe authors required_level 2, so the station leg needs a
	# body for the same reason a real player has one: the gate must reach
	# the STATION check, not stop at an unresolved level.
	_hero(st_pid, 2)
	await process_frame
	var wrong: Dictionary = cs.craft(st_pid, CLEAVER, 1, RecipeData.Station.WORKBENCH)
	_check(str(wrong.get("reason", "")) == "wrong_station",
		"a FORGE recipe handed to a WORKBENCH is refused BY NAME",
		"reason='%s' required=%s at=%s" % [str(wrong.get("reason", "")),
			str(wrong.get("required_station", "?")), str(wrong.get("at_station", "?"))])
	_check(_count(st_bag, "res_copper_ingot") == 2,
		"the station refusal eats nothing", "ingots=%d" % _count(st_bag, "res_copper_ingot"))
	var hand: Dictionary = cs.craft(st_pid, HAND_RECIPE, 1, RecipeData.Station.WORKBENCH)
	_check(str(hand.get("reason", "")) != "wrong_station",
		"a hand-craft recipe is legal at any station", "reason='%s'" % str(hand.get("reason", "")))
	inv_svc.unregister_inventory(st_pid)
	st_bag.queue_free()

	# --- F. the chain crafts --------------------------------------------
	var chain_pid := "craft_flow_chain"
	var chain := _bag(chain_pid, inv_svc)
	chain.add_item(ds.get_item("res_copper_ore"), 40)
	chain.add_item(ds.get_item("res_hemp_cord"), 4)
	var ingot_attempts := 0
	while _count(chain, "res_copper_ingot") < 2 and ingot_attempts < 30:
		var ore_before := _count(chain, "res_copper_ore")
		var ingots_before := _count(chain, "res_copper_ingot")
		var attempt: Dictionary = cs.craft(chain_pid, INGOT, 1, RecipeData.Station.FORGE)
		ingot_attempts += 1
		if bool(attempt.get("ok", false)):
			_check(ore_before - _count(chain, "res_copper_ore") == 2
					and _count(chain, "res_copper_ingot") - ingots_before == 1,
				"one smelt consumes exactly two ore and lands one ingot",
				"%d -> %d ore, %d -> %d ingot" % [ore_before, _count(chain, "res_copper_ore"),
					ingots_before, _count(chain, "res_copper_ingot")])
	_check(_count(chain, "res_copper_ingot") >= 2,
		"the copper seam smelts into ingots through the one gate",
		"%d ingots in %d attempts (authored failure_rate 0.1)" % [_count(chain, "res_copper_ingot"), ingot_attempts])

	var cleaver_attempts := 0
	while _count(chain, "wep_copper_cleaver") < 1 and cleaver_attempts < 20:
		var attempt2: Dictionary = cs.craft(chain_pid, CLEAVER, 1, RecipeData.Station.FORGE)
		cleaver_attempts += 1
		if bool(attempt2.get("ok", false)):
			break
		# A failed cleaver eats the bill, so re-smelt what it took.
		while _count(chain, "res_copper_ingot") < 2:
			var refill: Dictionary = cs.craft(chain_pid, INGOT, 1, RecipeData.Station.FORGE)
			if not bool(refill.get("ok", false)) and _count(chain, "res_copper_ore") < 2:
				break
	_check(_count(chain, "wep_copper_cleaver") == 1,
		"two ingots and a cord become a copper cleaver",
		"cleaver=%d ingots=%d cord=%d in %d attempts" % [_count(chain, "wep_copper_cleaver"),
			_count(chain, "res_copper_ingot"), _count(chain, "res_hemp_cord"), cleaver_attempts])
	_check(_count(chain, "res_slag") > 0,
		"the forge's slag byproduct reaches the bag", "slag=%d" % _count(chain, "res_slag"))
	inv_svc.unregister_inventory(chain_pid)
	chain.queue_free()

	# --- G. the control: an id no door names is named by the sweep ------
	var control_ids: Array = all_ids.keys()
	control_ids.append("res_probe_orphan")
	var control_doors := _doors(control_ids, recipes)
	_check(_authored_doors("res_probe_orphan", control_doors).is_empty()
			and _inherited_doors("res_probe_orphan", control_doors, items).is_empty(),
		"the sweep names an input that no door names", "res_probe_orphan")

	_finish()
