# test_vendor_shop.gd - a locked ware says WHY, in the till's own words.
#
# Round 20 gave VendorService.purchase_refusal a level/class gate, and
# get_catalog stamped a `locked` flag -- but it asked the law with an EMPTY
# buyer id, so `buyer_level("")` fell to the level-1 rung and every gated ware
# was locked for a level-10 hero too. The reason string existed and no surface
# ever read it: the shop grid drew a locked ware exactly like a buyable one,
# left the Buy button enabled, and the info row printed the price. A dead row.
#
#   A. the shelf is per-BUYER: the same ware is open to a level-10 hero and
#      locked to a level-1 one, asked through the one catalog read.
#   B. the row's reason is the TILL's reason, byte for byte, for the level gate
#      and for the purse -- one door, two readers.
#   C. an ungated, affordable ware carries no reason and is not locked.
#   D. the panel: a locked row shows the lock chip and carries the reason as
#      its tooltip, the Buy button is disabled on that row and enabled on a
#      buyable one, the price line keeps the price and total, and the refusal
#      line names the reason.
extends SceneTree

const InventoryComponent = preload("res://core/components/inventory_component.gd")
const SMITHY := "res://data/npc_offerings/vendor_smithy_iron.tres"
const SMITH_NPC := "res://data/npc/npc_blacksmith_village.tres"
const AXE := "item_gear_axe_canon"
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

func _frames(n: int) -> void:
	for i in range(n):
		await process_frame

func _row(catalog: Array, item_id: String) -> Dictionary:
	for entry in catalog:
		var it = entry.get("item")
		if it != null and it.id == item_id:
			return entry
	return {}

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
	var shelf = load(SMITHY)
	var smith = load(SMITH_NPC)
	_check("the smithy shelf and the smith resolve", shelf != null and smith != null)
	if shelf == null or smith == null:
		_finish()
		return
	_check("the service answers a per-buyer shelf read",
		vendor.has_method("shelf_refusal"),
		"vendor.shelf_refusal: %s" % str(vendor.has_method("shelf_refusal")))

	# A level-1 hero with an empty purse, then the same hero rich: the purse
	# leg must be separate from the level leg or the reason is ambiguous.
	var pid_low := "shop_probe_low"
	var bag_low := InventoryComponent.new()
	bag_low.set_owner_id(pid_low)
	root.add_child(bag_low)
	inv_svc.register_inventory(pid_low, bag_low)

	# --- A + B: the level gate, asked for both buyers.
	var low_catalog: Array = vendor.get_catalog(shelf, smith, pid_low) if vendor.has_method("shelf_refusal") \
		else vendor.get_catalog(shelf, smith)
	var low_axe := _row(low_catalog, AXE)
	_check("the locked ware is still on the shelf", not low_axe.is_empty(),
		"rows=%d" % low_catalog.size())
	_check("a level-1 buyer sees the axe locked", bool(low_axe.get("locked", false)),
		"locked=%s" % str(low_axe.get("locked", false)))
	_check("the row carries a reason", str(low_axe.get("refusal", "")) != "",
		"'%s'" % str(low_axe.get("refusal", "")))
	var low_till := str(vendor.buy_item(pid_low, shelf, smith, AXE, 1).get("message", ""))
	_check("the row's reason IS the till's reason",
		str(low_axe.get("refusal", "")) == low_till,
		"row='%s' till='%s'" % [str(low_axe.get("refusal", "")), low_till])
	_check("the reason names the ware, the level and the hero",
		low_till.contains("requires level") and low_till.contains("hero is 1"), low_till)

	var pid_hi := "shop_probe_high"
	var bag_hi := InventoryComponent.new()
	bag_hi.set_owner_id(pid_hi)
	root.add_child(bag_hi)
	inv_svc.register_inventory(pid_hi, bag_hi)
	bag_hi.add_gold(5000)
	_register_hero(es, pid_hi, 10)
	var hi_catalog: Array = vendor.get_catalog(shelf, smith, pid_hi) if vendor.has_method("shelf_refusal") \
		else vendor.get_catalog(shelf, smith)
	var hi_axe := _row(hi_catalog, AXE)
	_check("a level-10 buyer sees the same axe OPEN",
		not hi_axe.is_empty() and not bool(hi_axe.get("locked", true))
			and str(hi_axe.get("refusal", "")) == "",
		"locked=%s reason='%s'" % [str(hi_axe.get("locked", true)), str(hi_axe.get("refusal", ""))])

	# --- B2: the purse is the same door. A level-1 hero with no gold cannot
	# afford the material, and the shelf says exactly what the till would.
	var mat_low := _row(low_catalog, MATERIAL)
	_check("a material is on the shelf and not level-locked",
		not mat_low.is_empty() and not bool(mat_low.get("locked", true)))
	var mat_till := str(vendor.buy_item(pid_low, shelf, smith, MATERIAL, 1).get("message", ""))
	_check("an empty purse is refused at the till by name",
		mat_till.contains("Not enough gold"), mat_till)
	_check("and the shelf row carries that same message",
		str(mat_low.get("refusal", "")) == mat_till,
		"row='%s' till='%s'" % [str(mat_low.get("refusal", "")), mat_till])

	# --- C: money in the purse makes the same ware open.
	bag_low.add_gold(5000)
	var rich_low: Array = vendor.get_catalog(shelf, smith, pid_low) if vendor.has_method("shelf_refusal") \
		else vendor.get_catalog(shelf, smith)
	var sword := _row(rich_low, MATERIAL)
	_check("a funded level-1 hero sees the material open",
		not sword.is_empty() and bool(str(sword.get("refusal", "")).is_empty()),
		"reason='%s'" % str(sword.get("refusal", "")))
	_check("every row stamps its price, stock and required_level",
		not low_axe.is_empty() and low_axe.has("price") and low_axe.has("stock")
			and int(low_axe.get("required_level", 0)) == 3,
		"price=%s stock=%s level=%s" % [str(low_axe.get("price", "?")),
			str(low_axe.get("stock", "?")), str(low_axe.get("required_level", "?"))])

	# --- D: the panel shows the reason instead of a dead row.
	ShopUI.open_for_offering(pid_low, shelf, smith, Vector3.ZERO)
	await _frames(3)
	var shop = ShopUI.singleton()
	_check("the shop panel opens for the probe hero", shop != null)
	if shop == null:
		_finish()
		return
	shop._load_catalog()
	shop._refresh_grid()
	var axe_index := -1
	for i in range(shop._catalog.size()):
		var it = shop._catalog[i].get("item")
		if it != null and it.id == AXE:
			axe_index = i
			break
	_check("the panel's catalog holds the locked ware", axe_index >= 0, "index=%d" % axe_index)
	if axe_index >= 0:
		var slot: PanelContainer = shop._item_grid.get_child(axe_index)
		var chip: Label = slot.get_node_or_null("Lock") as Label
		_check("a locked slot shows the lock chip", chip != null and chip.visible,
			"chip=%s visible=%s" % [str(chip != null), str(chip.visible if chip else false)])
		_check("a locked slot carries the reason as its tooltip",
			slot.tooltip_text.contains("requires level"), "'%s'" % slot.tooltip_text)
		shop._select_slot(axe_index, ShopUI.Tab.BUY)
		_check("the Buy button is disabled on a locked row", shop._buy_btn.disabled,
			"disabled=%s" % str(shop._buy_btn.disabled))
		_check("the info line still names the price and the total",
			shop._info_label.text.contains("198") and shop._info_label.text.contains("total"),
			"'%s'" % shop._info_label.text)
		_check("the refusal line names the reason and is visible",
			shop._note_label.text.contains("requires level") and shop._note_label.visible,
			"note='%s' visible=%s" % [shop._note_label.text, str(shop._note_label.visible)])
	var mat_index := -1
	for i in range(shop._catalog.size()):
		var it = shop._catalog[i].get("item")
		if it != null and it.id == MATERIAL:
			mat_index = i
			break
	if mat_index >= 0:
		var slot2: PanelContainer = shop._item_grid.get_child(mat_index)
		var chip2: Label = slot2.get_node_or_null("Lock") as Label
		_check("an affordable ware shows no lock chip",
			chip2 == null or not chip2.visible)
		shop._select_slot(mat_index, ShopUI.Tab.BUY)
		_check("the Buy button is enabled on a buyable row", not shop._buy_btn.disabled,
			"disabled=%s" % str(shop._buy_btn.disabled))
	shop.close()
	await _frames(2)
	_finish()

func _finish() -> void:
	print("--- VENDOR SHOP: %d passed, %d failed ---" % [_checks - _fails, _fails])
	quit(0 if _fails == 0 else 1)
