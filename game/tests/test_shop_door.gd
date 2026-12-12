# test_shop_door.gd - there is ONE shop, and the NPC door opens it.
#
# Round 76 found two shop surfaces: MenuManager built a ShopUI child that no
# code ever named (open_menu("shop") had zero callers), while the panel a
# player really sees is the one ShopUI.open_for_offering() builds on demand for
# a vendor NPC -- the path npc_entity.gd, globe_player.gd and DialogService
# all take. Two implementations of one screen means the unreachable one drifts
# and nobody notices.
#
#   A. no scene-placed shop: MenuManager carries no ShopUI child and names no
#      shop panel id, so the on-demand panel is the only surface.
#   B. the NPC door opens exactly ONE panel, through the dialogue facade
#      (open_shop) and through the vendor path (open_for_offering).
#   C. the shelf reads: a row carries its item's name, a price and stock.
#   D. the till moves gold and items by the authored amounts, both ways.
#   E. a refusal is spoken: a short purse cannot buy, a bogus id is refused by
#      name, and an empty row is not buyable (the law is not "always true").
#   F. closing frees the panel: no handle, no node.
#
# Run: godot --headless --path game --script res://tests/test_shop_door.gd
extends SceneTree

const InventoryComponent = preload("res://core/components/inventory_component.gd")
const SHOP_UI_PATH := "res://ui/components/shop_ui.gd"
const MENU_MANAGER_PATH := "res://ui/components/menu_manager.gd"
const SMITHY := "res://data/npc_offerings/vendor_smithy_iron.tres"
const SMITH_NPC := "res://data/npc/npc_blacksmith_village.tres"
const SMITHY_ID := "vendor_smithy_iron"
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

## Every live ShopUI node under the root. The law is that this stays 0 or 1.
func _shop_nodes() -> Array:
	var out: Array = []
	for child in root.get_children():
		var s = child.get_script()
		if s != null and String(s.resource_path).ends_with("shop_ui.gd"):
			out.append(child)
	return out

func _row_index(catalog: Array, item_id: String) -> int:
	for i in range(catalog.size()):
		var it = catalog[i].get("item")
		if it != null and String(it.id) == item_id:
			return i
	return -1

func _bag_count(bag) -> int:
	var all: Array = bag.get_all_items() if bag.has_method("get_all_items") else []
	var n := 0
	for entry in all:
		if entry is Dictionary:
			n += int(entry.get("quantity", 1))
		else:
			n += 1
	return n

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
	elif es != null:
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

	# --- A: one surface. No scene-placed shop anywhere at rest.
	_check("no ShopUI node exists before a vendor is visited",
		_shop_nodes().size() == 0, "nodes=%d" % _shop_nodes().size())
	var mm_src := _source(MENU_MANAGER_PATH)
	# The FULL path, not the bare file name: premium_shop_ui.gd contains
	# "shop_ui.gd" too, and that panel is a different screen.
	var shop_preload := "res://ui/components/shop_ui.gd"
	_check("MenuManager builds no shop panel (no shop_ui preload)",
		mm_src.find(shop_preload) < 0, "found=%s" % str(mm_src.find(shop_preload) >= 0))
	_check("MenuManager registers no 'shop' arm",
		mm_src.find("\"shop\":") < 0, "found=%s" % str(mm_src.find("\"shop\":") >= 0))

	# --- The two heroes: a rich level-10 and a level-1 with no gold.
	var pid_hi := "shop_door_hi"
	var bag_hi := InventoryComponent.new()
	bag_hi.set_owner_id(pid_hi)
	root.add_child(bag_hi)
	inv_svc.register_inventory(pid_hi, bag_hi)
	bag_hi.add_gold(5000)
	_register_hero(es, pid_hi, 10)

	var pid_poor := "shop_door_poor"
	var bag_poor := InventoryComponent.new()
	bag_poor.set_owner_id(pid_poor)
	root.add_child(bag_poor)
	inv_svc.register_inventory(pid_poor, bag_poor)
	_register_hero(es, pid_poor, 10)

	# --- B: the dialogue facade (open_shop) is the door DialogService uses.
	ShopUI.open_shop(SMITHY_ID, pid_hi)
	await _frames(3)
	var shop = ShopUI.singleton()
	_check("the NPC shop door opens one panel", shop != null and _shop_nodes().size() == 1,
		"singleton=%s nodes=%d" % [str(shop != null), _shop_nodes().size()])
	if shop == null:
		_finish()
		return
	_check("the panel is visible and titled", shop.visible, "visible=%s" % str(shop.visible))
	var title := ""
	if shop.has_method("get_title"):
		title = String(shop.call("get_title"))
	elif "_panel_title" in shop:
		title = String(shop._panel_title)
	_check("the panel says what it is", title.to_lower().contains("shop"), "title='%s'" % title)

	# The vendor path opens the SAME panel, not a second one.
	ShopUI.open_for_offering(pid_hi, shelf, smith, Vector3.ZERO)
	await _frames(3)
	shop = ShopUI.singleton()
	_check("a second vendor visit reuses the one panel",
		shop != null and _shop_nodes().size() == 1,
		"nodes=%d" % _shop_nodes().size())
	if shop == null:
		_finish()
		return

	# --- C: the shelf reads.
	shop._current_tab = ShopUI.Tab.BUY
	shop._load_catalog()
	shop._refresh_grid()
	_check("the shelf holds rows", shop._catalog.size() > 0, "rows=%d" % shop._catalog.size())
	var mat := _row_index(shop._catalog, MATERIAL)
	_check("the material is on the shelf", mat >= 0, "index=%d" % mat)
	if mat < 0:
		shop.close()
		await _frames(2)
		_finish()
		return
	var mat_entry: Dictionary = shop._catalog[mat]
	var mat_item = mat_entry.get("item")
	var mat_name := String(mat_item.display_name) if mat_item != null else ""
	var mat_price := int(mat_entry.get("price", -1))
	_check("the row carries the item's own name", mat_name != "", "name='%s'" % mat_name)
	_check("the row carries a price", mat_price > 0, "price=%d" % mat_price)
	_check("the row carries stock", mat_entry.has("stock"), "stock=%s" % str(mat_entry.get("stock", "?")))

	# --- D: the till, both ways. Gold in, item out, then back.
	var gold_before := int(bag_hi.get_gold())
	var count_before := _bag_count(bag_hi)
	shop._select_slot(mat, ShopUI.Tab.BUY)
	_check("a buyable row enables the Buy button", not shop._buy_btn.disabled,
		"disabled=%s" % str(shop._buy_btn.disabled))
	shop._on_buy_pressed()
	await _frames(2)
	var gold_after := int(bag_hi.get_gold())
	var count_after := _bag_count(bag_hi)
	_check("buying costs exactly the quoted price", gold_before - gold_after == mat_price,
		"%d -> %d (price %d)" % [gold_before, gold_after, mat_price])
	_check("buying puts the ware in the bag", count_after == count_before + 1,
		"%d -> %d" % [count_before, count_after])

	shop._current_tab = ShopUI.Tab.SELL
	shop._load_sellable()
	shop._refresh_grid()
	var sell := _row_index(shop._sellable, MATERIAL)
	_check("the bought ware is offerable back", sell >= 0, "rows=%d" % shop._sellable.size())
	if sell >= 0:
		shop._select_slot(sell, ShopUI.Tab.SELL)
		shop._on_sell_pressed()
		await _frames(2)
		_check("selling pays gold back", int(bag_hi.get_gold()) > gold_after,
			"%d -> %d" % [gold_after, int(bag_hi.get_gold())])
		_check("selling takes the ware out", _bag_count(bag_hi) == count_before,
			"%d -> %d" % [count_after, _bag_count(bag_hi)])

	# --- E: refusals are spoken.
	var poor_rows: Array = vendor.get_catalog(shelf, smith, pid_poor)
	var poor_mat := {}
	for entry in poor_rows:
		var it = entry.get("item")
		if it != null and String(it.id) == MATERIAL:
			poor_mat = entry
			break
	_check("a short purse sees the ware as not buyable",
		not poor_mat.is_empty() and not shop.can_buy(poor_mat),
		"refusal='%s'" % str(poor_mat.get("refusal", "")))
	_check("the refusal is the till's own sentence",
		str(poor_mat.get("refusal", "")).contains("gold"),
		"'%s'" % str(poor_mat.get("refusal", "")))
	var bogus: Dictionary = vendor.buy_item(pid_hi, shelf, smith, "item_does_not_exist", 1)
	_check("a bogus id is refused by name",
		not bool(bogus.get("success", true)) and String(bogus.get("message", "")) != "",
		"message='%s'" % String(bogus.get("message", "")))
	_check("an empty row is not buyable (the law is not always true)",
		not shop.can_buy({}), "can_buy({}) = %s" % str(shop.can_buy({})))

	# --- F: closing leaves nothing behind.
	ShopUI.close_shop()
	await _frames(3)
	_check("closing drops the handle", ShopUI.singleton() == null)
	_check("closing frees the panel", _shop_nodes().size() == 0,
		"nodes=%d" % _shop_nodes().size())
	_finish()

func _source(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	var text := f.get_as_text()
	f.close()
	return text

func _finish() -> void:
	print("--- SHOP DOOR: %d passed, %d failed ---" % [_checks - _fails, _fails])
	quit(0 if _fails == 0 else 1)
