# test_vendor_levels.gd - a shop may show a ware a hero cannot use; it must not sell it.
#
# `Item.required_level` was authored on every item and read by nothing at the
# till: the village smithy sold the whole Concord set, breastplate included, to
# a level-1 hero for a flat 120 gold, so the level gate was decoration and the
# "endgame" set was a starter purchase.
#
#   A. the authored curve: a level-1 hero can arm itself, the dungeon and quest
#      pieces sit behind levels, and every price/level is printed so an inflate
#      is visible.
#   B. the till refuses BY NAME, moves no gold, no item and no stock.
#   C. the shelf shows the ware and says it is locked (a shop can display it).
#   D. the gate is ONE door: a category-sweep vendor refuses the same item.
#   E. at the required level the same buy succeeds -- the gate is a gate, not a
#      wall -- and ungated materials still sell.
extends SceneTree

const Item = preload("res://core/schemas/item.gd")
const InventoryComponent = preload("res://core/components/inventory_component.gd")
const GEAR_DIR := "res://data/items"
const SMITHY := "res://data/npc_offerings/vendor_smithy_iron.tres"
## The record the shipped merchants really load. This leg used to grade
## `vendor_general.tres`, a second General Store that NO NPC referenced: the
## gate was green against a shelf no player could open (round 116).
const GENERAL := "res://data/npc_offerings/general_store.tres"
const SMITH_NPC := "res://data/npc/npc_blacksmith_village.tres"
const AXE := "item_gear_axe_canon"
const BREASTPLATE := "item_gear_breastplate_canon"
const DAGGER := "item_gear_dagger_canon"
const SWORD := "item_gear_sword_canon"
const MATERIAL := "res_iron_ingot"

var _checks: int = 0
var _fails: int = 0

func _init() -> void:
	call_deferred("_run")

func _check(label: String, cond: bool, detail: String = "") -> void:
	_checks += 1
	if cond:
		print("  PASS " + label + (" -- " + detail if detail != "" else ""))
	else:
		_fails += 1
		print("  FAIL " + label + (" -- " + detail if detail != "" else ""))

func _count(inv, id: String) -> int:
	var n := 0
	for i in range(inv.get_total_slots()):
		var it = inv.get_item(i)
		if it != null and it.id == id:
			n += maxi(1, int(it.current_stack))
	return n

func _gear_ids() -> Array:
	var ids: Array = []
	var d := DirAccess.open(GEAR_DIR)
	if d == null:
		return ids
	d.list_dir_begin()
	var f := d.get_next()
	while f != "":
		if f.begins_with("item_gear_") and f.ends_with(".tres"):
			var it = load(GEAR_DIR + "/" + f)
			if it != null:
				ids.append(it)
		f = d.get_next()
	d.list_dir_end()
	return ids

func _stock_of(vendor, offering, item_id: String) -> int:
	# The offering is the authored shelf; stock is tracked in the service.
	if offering.unlimited_stock:
		return -1
	return int(vendor._get_stock_remaining(offering, item_id))

func _register_hero(es, pid: String, level: int):
	var E: GDScript = load("res://core/entities/entity.gd")
	var e = E.new()
	e.entity_id = pid
	e.display_name = pid
	e.level = level
	e.entity_type = E.EntityType.PLAYER
	root.add_child(e)
	if es != null and es.has_method("register_entity"):
		es.register_entity(e, null, pid)
	else:
		es._entities[pid] = e
	return e

func _run() -> void:
	await process_frame
	var inv_svc: Node = root.get_node_or_null("InventoryService")
	var ds: Node = root.get_node_or_null("DataService")
	var es: Node = root.get_node_or_null("EntityService")
	_check("InventoryService + DataService + EntityService present",
		inv_svc != null and ds != null and es != null)
	if inv_svc == null or ds == null or es == null:
		_finish()
		return
	var vendor = load("res://core/services/vendor_service.gd").singleton()
	var inventory_component: Resource = Item
	var shelf = load(SMITHY)
	var general = load(GENERAL)
	var smith = load(SMITH_NPC)
	_check("the smithy shelf, the general store and the smith resolve",
		shelf != null and general != null and smith != null)
	if shelf == null or general == null:
		_finish()
		return

	# --- A. the authored curve.
	var gear := _gear_ids()
	_check("the gear family resolves", gear.size() == 12, "count=%d" % gear.size())
	var shop_ids := []
	for entry: Dictionary in shelf.catalog_items:
		shop_ids.append(str(entry.get("item_id", "")))
	var low := 0
	var high := 0
	var zero_level: Array = []
	for it in gear:
		var lvl := int(it.required_level)
		if lvl < 1:
			zero_level.append(it.id)
		if lvl >= 1 and lvl <= 3 and shop_ids.has(it.id):
			low += 1
		if lvl >= 4 and not shop_ids.has(it.id):
			high += 1
		print("  curve  %-32s level %2d  buy %4d  door=%s" % [
			it.id, lvl, int(it.buy_price),
			"shelf" if shop_ids.has(it.id) else "loot/quest"])
	_check("every gear item authors a level", zero_level.is_empty(), str(zero_level))
	_check("a level-1 hero can buy arms from the smithy", low >= 3, "shop wares at level<=3: %d" % low)
	_check("the pieces a shop should not sell sit behind level 4+", high >= 5,
		"loot/quest pieces at level>=4: %d" % high)
	_check("the starter sword and dagger are level 1",
		int((load("res://data/items/%s.tres" % SWORD)).required_level) == 1
			and int((load("res://data/items/%s.tres" % DAGGER)).required_level) == 1)

	# A hero with a bag, still level 1: no entity is registered for this id.
	var pid := "vendor_levels_low"
	var bag := InventoryComponent.new()
	bag.set_owner_id(pid)
	root.add_child(bag)
	inv_svc.register_inventory(pid, bag)
	bag.add_gold(5000)

	# --- B. the till refuses by name and moves nothing.
	var gold_pre: int = bag.get_gold()
	var stock_pre := _stock_of(vendor, shelf, AXE)
	var r: Dictionary = vendor.buy_item(pid, shelf, smith, AXE, 1)
	var msg := str(r.get("message", ""))
	_check("a level-1 hero is refused the axe", not bool(r.get("success", true)), msg)
	var axe_name := str((load("res://data/items/%s.tres" % AXE)).display_name)
	_check("the refusal names the item, the level and the hero", msg.contains("requires level 3")
		and msg.contains("hero is 1") and msg.contains(axe_name), msg)
	_check("the refusal moved no gold", bag.get_gold() == gold_pre,
		"%d -> %d" % [gold_pre, bag.get_gold()])
	_check("the refusal delivered no item", _count(bag, AXE) == 0, "count=%d" % _count(bag, AXE))
	_check("the refusal left the shelf's stock alone", _stock_of(vendor, shelf, AXE) == stock_pre,
		"%d -> %d" % [stock_pre, _stock_of(vendor, shelf, AXE)])
	_check("the law answers without touching the till",
		vendor.purchase_refusal(pid, load("res://data/items/%s.tres" % AXE)) != ""
			and vendor.purchase_refusal(pid, load("res://data/items/%s.tres" % SWORD)) == "")

	# --- C. the shelf shows the ware and says why it is locked.
	var catalog: Array = vendor.get_catalog(shelf, smith)
	var axe_entry := {}
	var dagger_entry := {}
	for e: Dictionary in catalog:
		var it = e.get("item")
		if it != null and it.id == AXE:
			axe_entry = e
		elif it != null and it.id == DAGGER:
			dagger_entry = e
	_check("the locked ware is still on the shelf", not axe_entry.is_empty(),
		"catalog=%d" % catalog.size())
	_check("the shelf marks it locked at its level",
		bool(axe_entry.get("locked", false)) and int(axe_entry.get("required_level", 0)) == 3,
		"locked=%s level=%s" % [str(axe_entry.get("locked", false)),
			str(axe_entry.get("required_level", 0))])
	_check("an ungated ware is not locked",
		not dagger_entry.is_empty() and not bool(dagger_entry.get("locked", true)))

	# --- D. one door: the category-sweep store refuses the same piece.
	var r2: Dictionary = vendor.buy_item(pid, general, smith, BREASTPLATE, 1)
	_check("the general store's category sweep cannot sell a gated piece",
		not bool(r2.get("success", true)) and str(r2.get("message", "")).contains("requires level 10"),
		str(r2.get("message", "")))
	_check("a material is still sold at level 1",
		bool(vendor.buy_item(pid, shelf, smith, MATERIAL, 1).get("success", false)))

	# --- E. at the required level the same buy succeeds.
	var pid_hi := "vendor_levels_high"
	var bag_hi := InventoryComponent.new()
	bag_hi.set_owner_id(pid_hi)
	root.add_child(bag_hi)
	inv_svc.register_inventory(pid_hi, bag_hi)
	bag_hi.add_gold(5000)
	_register_hero(es, pid_hi, 10)
	_check("the buyer's level reads from the live body", vendor.buyer_level(pid_hi) == 10,
		"level=%d" % vendor.buyer_level(pid_hi))
	var gold_hi: int = bag_hi.get_gold()
	var r3: Dictionary = vendor.buy_item(pid_hi, shelf, smith, AXE, 1)
	_check("at level 10 the same axe is sold",
		bool(r3.get("success", false)) and _count(bag_hi, AXE) == 1, str(r3.get("message", "")))
	_check("and it charged the authored price", bag_hi.get_gold() < gold_hi,
		"%d -> %d" % [gold_hi, bag_hi.get_gold()])
	var r4: Dictionary = vendor.buy_item(pid_hi, general, smith, BREASTPLATE, 1)
	_check("at level 10 the breastplate sells through the sweep too",
		bool(r4.get("success", false)) and _count(bag_hi, BREASTPLATE) == 1,
		str(r4.get("message", "")))

	_finish()

func _finish() -> void:
	print("--- VENDOR LEVELS: %d passed, %d failed ---" % [_checks - _fails, _fails])
	quit(0 if _fails == 0 else 1)
