## Regression test: housing ownership policy on the durable deed (T127-SYN-1RD7A).
##
##   A. SETUP. A seller owns plot_hearthstone_meadow with a house, a placed
##      station, a decorative furnishing, a house guard and a personal ankh.
##   B. LIST + CLEAN REFUSALS. Listing names a price; a self-sale, a short
##      purse and a listing by a non-owner are refused with a receipt and leave
##      the deed, the gold and the stored things byte-for-byte unchanged.
##   C. SALE. Buyer pays 1234 gold; seller receives it in the same call; the
##      WHOLE deed moves (house, furnishings, stations, guard, ankh); guard and
##      ankh access follow the buyer; one receipt is readable by both parties.
##   D. RELOCATE. Moving someone else's building is refused clean; the owner
##      moves their own building to (2, 2) and the deed stores the new seat.
##   E. RESTART. A fresh service on the same store reads the new owner, every
##      stored thing, the new building seat and both parties' receipt.
##   F. MULTI-PLOT DEED. A one-plot demolish of a two-plot deed is refused
##      whole; demolishing the whole deed removes both plots and their objects.
##   G. RECEIPTS. Refusal words are the service's own, carry a code and a
##      sentence, and every refusal wrote one durable receipt.
##
## Run: godot --headless --path . --script res://tests/test_housing_ownership.gd

extends SceneTree

const DictStore = preload("res://adapters/persistence/dict_store.gd")
const InvComp = preload("res://core/components/inventory_component.gd")
const SVC_PATH := "res://core/services/housing_service.gd"
const PLOT_ID := "plot_hearthstone_meadow"
const OTHER_PLOT := "plot_saltwind_shelf"
const MULTI_A := "plot_multi_alpha"
const MULTI_B := "plot_multi_beta"
const MULTI_DEED := "deed_multi_probe"
const SALE_PRICE := 1234

var _passed: int = 0
var _failed: int = 0


class Body extends Node3D:
	signal gold_changed(new_gold: int)
	var entity_id: String = ""
	var display_name: String = ""
	var gold: int = 0
	var velocity: Vector3 = Vector3.ZERO
	var planar_seat: bool = false


class EntityStub extends Node:
	var bodies: Dictionary = {}
	var unregistered: Array = []
	func get_entity(id: String):
		return bodies.get(id, null)
	func register_entity(entity, _metadata = null) -> void:
		if entity != null and "entity_id" in entity:
			bodies[str(entity.entity_id)] = entity
	func unregister_by_id(id: String, reason: String = "") -> void:
		bodies.erase(id)
		unregistered.append("%s:%s" % [id, reason])


func _init() -> void:
	call_deferred("_run")


func _ok(msg: String) -> void:
	_passed += 1
	print("  [OK] ", msg)


func _fail(msg: String) -> void:
	_failed += 1
	print("  [FAIL] ", msg)


func _check(cond: bool, ok_msg: String, fail_msg: String) -> void:
	if cond:
		_ok(ok_msg)
	else:
		_fail(fail_msg)


func _finish() -> void:
	print("--- HOUSING OWNERSHIP: %d passed, %d failed ---" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


func _body(root_node: Node, pid: String, shown: String, gold: int) -> Body:
	var body := Body.new()
	body.entity_id = pid
	body.display_name = shown
	body.gold = gold
	body.name = "Body_" + pid
	root_node.add_child(body)
	return body


func _bag(pid: String, inv_svc: Node) -> InventoryComponent:
	var bag := InvComp.new()
	bag.set_owner_id(pid)
	inv_svc.register_inventory(pid, bag)
	return bag


func _nodes_in_group(group: String) -> Array:
	var out: Array = []
	for n in get_nodes_in_group(group):
		if n != null and is_instance_valid(n):
			out.append(n)
	return out


func _deed_snapshot() -> Dictionary:
	return (DictStore.new().get_kv("housing:owned", {}) as Dictionary).duplicate(true)


func _receipts_snapshot() -> Array:
	return (DictStore.new().get_kv("housing:receipts", []) as Array).duplicate(true)


func _same(a: Variant, b: Variant) -> bool:
	return str(a) == str(b)


func _run() -> void:
	var root_node := get_root()
	var ds = root_node.get_node_or_null("DataService")
	var inv_svc = root_node.get_node_or_null("InventoryService")
	if ds == null or inv_svc == null:
		_fail("DataService or InventoryService autoload missing")
		_finish()
		return
	var Svc = load(SVC_PATH)
	if Svc == null:
		_fail("housing_service.gd did not load")
		_finish()
		return
	DictStore.new().set_kv("housing:owned", {})
	DictStore.new().set_kv("housing:visitors", {})
	DictStore.new().set_kv("housing:receipts", [])
	var stub := EntityStub.new()
	var svc = Svc.new()
	svc.name = "HousingOwnershipSvc"
	svc.set_service_override("EntityService", stub)
	root_node.add_child(svc)
	await process_frame
	await process_frame
	svc.clear_test_state()
	svc.set_service_override("EntityService", stub)
	svc.set_test_now(1700000000)
	svc._ensure_catalog()
	_ok("housing service instance up (catalog read from data/balance)")

	# --- A. setup: seller owns a dressed plot --------------------------------
	var seller_id := "own_seller"
	var buyer_id := "own_buyer"
	var pauper_id := "own_pauper"
	var seller := _body(root_node, seller_id, "Seller One", 2000000)
	var buyer := _body(root_node, buyer_id, "Buyer Two", 5000)
	var pauper := _body(root_node, pauper_id, "Pauper Three", 10)
	stub.bodies[seller_id] = seller
	stub.bodies[buyer_id] = buyer
	stub.bodies[pauper_id] = pauper
	var bag := _bag(seller_id, inv_svc)
	var anvil = ds.get_item("furn_anvil_iron")
	var bed = ds.get_item("furn_plank_bed")
	if anvil == null or bed == null:
		_fail("fixture items missing from the catalog")
		_finish()
		return
	bag.add_item(anvil, 1)
	bag.add_item(bed, 1)
	var bought: Dictionary = svc.buy_plot(seller, PLOT_ID)
	var built: Dictionary = svc.build_house(seller, PLOT_ID, "house_cottage")
	var placed_station: Dictionary = svc.place_station(seller, PLOT_ID, "furn_anvil_iron")
	var placed_furn: Dictionary = svc.place_furnishing(seller, PLOT_ID, "furn_plank_bed", Vector2(0.5, 0.5))
	var guard = svc.place_house_guard(seller, PLOT_ID, "Ivy Guard")
	var ankh = svc.place_personal_ankh(seller, PLOT_ID)
	var guard_id := str(guard.entity_id) if guard != null else ""
	var ankh_id := str(ankh.ankh_id) if ankh != null else ""
	_check(bool(bought.get("ok", false)) and bool(built.get("ok", false)) \
			and bool(placed_station.get("ok", false)) and bool(placed_furn.get("ok", false)) \
			and guard != null and ankh != null,
		"seller owns %s with house_cottage, an anvil station, a bed furnishing, a guard and an ankh" % PLOT_ID,
		"buy=%s build=%s station=%s furn=%s guard=%s ankh=%s" % [str(bought.get("ok")), str(built.get("ok")),
			str(placed_station.get("ok")), str(placed_furn.get("ok")), str(guard != null), str(ankh != null)])
	var plot: Dictionary = svc.get_plot(PLOT_ID)
	var centre: Vector3 = plot["center"]
	var house_node = svc._house_nodes.get(PLOT_ID, null)
	_check(house_node != null and house_node.global_position.distance_to(centre) < 0.05,
		"the house starts at the plot centre", "house=%s" % str(house_node != null))

	# --- B. list + clean refusals ---------------------------------------------
	var seller_gold_before_list := int(seller.gold)
	var listed: Dictionary = svc.list_plot_for_sale(seller, PLOT_ID, SALE_PRICE)
	_check(bool(listed.get("ok", false)) and str(listed.get("reason", "")) == "" \
			and int(svc.owned_record(PLOT_ID).get("sale_price", 0)) == SALE_PRICE \
			and bool(svc.owned_record(PLOT_ID).get("for_sale", false)) \
			and int(seller.gold) == seller_gold_before_list,
		"list_plot_for_sale lists the deed at %d gold and takes no gold" % SALE_PRICE,
		"listed=%s" % str(listed))
	var list_receipt: Dictionary = listed.get("receipt", {})
	_check(not list_receipt.is_empty() and int(list_receipt.get("id", 0)) > 0 \
			and bool(list_receipt.get("ok", false)) and str(list_receipt.get("kind", "")) == "list",
		"listing writes receipt #%d" % int(list_receipt.get("id", 0)),
		"receipt=%s" % str(list_receipt))

	var deed_before_refusals := _deed_snapshot()
	var receipts_before := _receipts_snapshot()
	var seller_gold_ref := int(seller.gold)
	var buyer_gold_ref := int(buyer.gold)
	# Refusal 1: seller cannot buy their own deed.
	var self_sale: Dictionary = svc.buy_listed_plot(seller, PLOT_ID)
	var self_ok: bool = str(self_sale.get("reason", "")) == "self_sale" \
		and not bool(self_sale.get("ok", true)) \
		and bool(self_sale.get("receipt", {}).get("ok", true)) == false \
		and str(self_sale.get("receipt", {}).get("reason", "")) == "self_sale"
	_check(self_ok and int(seller.gold) == seller_gold_ref and _same(_deed_snapshot(), deed_before_refusals),
		"a sale to themselves is refused (self_sale) with a receipt; gold and deed unchanged",
		"answer=%s gold=%d" % [str(self_sale), int(seller.gold)])
	# Refusal 2: a listing by someone who does not own the plot.
	var not_owner_list: Dictionary = svc.list_plot_for_sale(pauper, PLOT_ID, 5)
	var not_owner_unowned: Dictionary = svc.list_plot_for_sale(seller, OTHER_PLOT, 5)
	_check(str(not_owner_list.get("reason", "")) == "not_owner" \
			and str(not_owner_unowned.get("reason", "")) == "not_owner" \
			and _same(_deed_snapshot(), deed_before_refusals),
		"listing a deed you do not own is refused (not_owner) and writes nothing to the deed",
		"other=%s unowned=%s" % [str(not_owner_list), str(not_owner_unowned)])
	# Refusal 3: a buyer who cannot afford the deed.
	var poor_buy: Dictionary = svc.buy_listed_plot(pauper, PLOT_ID)
	var poor_ok: bool = str(poor_buy.get("reason", "")) == "insufficient_gold" \
		and int(pauper.gold) == 10 and int(seller.gold) == seller_gold_ref \
		and _same(_deed_snapshot(), deed_before_refusals)
	_check(poor_ok,
		"a sale refused for lack of gold leaves the buyer's gold, the seller's gold and the deed unchanged",
		"answer=%s pauper_gold=%d seller_gold=%d" % [str(poor_buy), int(pauper.gold), int(seller.gold)])
	# Refusal 4: buying a deed that is not listed.
	var unlisted: Dictionary = svc.unlist_plot(seller, PLOT_ID)
	var buy_unlisted: Dictionary = svc.buy_listed_plot(buyer, PLOT_ID)
	_check(bool(unlisted.get("ok", false)) and str(buy_unlisted.get("reason", "")) == "not_for_sale" \
			and int(buyer.gold) == buyer_gold_ref and int(seller.gold) == seller_gold_ref,
		"buying a deed that is not listed is refused (not_for_sale) and moves no gold",
		"unlist=%s buy=%s" % [str(unlisted.get("ok")), str(buy_unlisted.get("reason"))])
	var listed_again: Dictionary = svc.list_plot_for_sale(seller, PLOT_ID, SALE_PRICE)
	_check(bool(listed_again.get("ok", false)), "the seller lists the deed again for the sale leg",
		"listed_again=%s" % str(listed_again))
	var new_receipts := _receipts_snapshot()
	_check(new_receipts.size() >= receipts_before.size() + 5,
		"every refused action wrote its own durable receipt (%d -> %d)" % [receipts_before.size(), new_receipts.size()],
		"receipts=%s" % str(new_receipts))

	# --- C. the sale moves gold and deed together -----------------------------
	var deed_before_sale := _deed_snapshot()
	var seller_gold_before := int(seller.gold)
	var buyer_gold_before := int(buyer.gold)
	var paup_before := int(pauper.gold)
	var sale: Dictionary = svc.buy_listed_plot(buyer, PLOT_ID)
	var sold_receipt: Dictionary = sale.get("receipt", {})
	var move_ok: bool = bool(sale.get("ok", false)) \
		and int(buyer.gold) == buyer_gold_before - SALE_PRICE \
		and int(seller.gold) == seller_gold_before + SALE_PRICE \
		and int(pauper.gold) == paup_before \
		and int(buyer.gold) + int(seller.gold) == buyer_gold_before + seller_gold_before
	_check(move_ok,
		"the sale debits the buyer (%d -> %d) and credits the seller (%d -> %d) in one step; no gold is minted" % [
			buyer_gold_before, int(buyer.gold), seller_gold_before, int(seller.gold)],
		"sale=%s buyer=%d seller=%d" % [str(sale.get("ok")), int(buyer.gold), int(seller.gold)])
	var new_deed: Dictionary = svc.owned_record(PLOT_ID)
	_check(str(new_deed.get("owner_id", "")) == buyer_id \
			and str(svc.get_plot(PLOT_ID).get("owner_id", "")) == buyer_id \
			and not bool(new_deed.get("for_sale", true)) \
			and int(new_deed.get("sale_price", -1)) == 0 \
			and str(new_deed.get("previous_owner_id", "")) == seller_id,
		"the deed now names the buyer; it is off the sale board and remembers the seller",
		"deed=%s" % str(new_deed))
	var stored_ok: bool = str(new_deed.get("house_tier", "")) == "house_cottage" \
		and (new_deed.get("furnishings", []) as Array).size() == 1 \
		and str((new_deed.get("furnishings", []) as Array)[0].get("furnishing_id", "")) == "furn_plank_bed" \
		and (new_deed.get("stations", {}) as Dictionary).has("blacksmith") \
		and str((new_deed.get("guard", {}) as Dictionary).get("id", "")) == guard_id \
		and str((new_deed.get("ankh", {}) as Dictionary).get("id", "")) == ankh_id
	_check(stored_ok,
		"the whole deed moved: house_tier, the furnishing, the station, the guard id and the ankh id",
		"moved=%s" % str(sale.get("moved", {})))
	var guard_live = stub.bodies.get(guard_id, null)
	var guard_owner_ok: bool = guard_live != null and guard_live.guard_data != null \
		and str(guard_live.guard_data.owner_id) == buyer_id \
		and guard_live.guard_data.access != null and bool(guard_live.guard_data.access.evaluate(buyer)) \
		and not bool(guard_live.guard_data.access.evaluate(seller))
	var ankh_live = svc._find_placed_node(ankh_id)
	var ankh_owner_ok: bool = ankh_live != null and ankh_live.access != null \
		and bool(ankh_live.access.evaluate(buyer)) and not bool(ankh_live.access.evaluate(seller))
	_check(guard_owner_ok and ankh_owner_ok,
		"the live house guard and personal ankh now answer to the buyer, not the seller",
		"guard=%s ankh=%s" % [str(guard_owner_ok), str(ankh_owner_ok)])
	var rid := int(sale.get("receipt_id", 0))
	var sale_receipt: Dictionary = svc.get_receipt(rid)
	var seller_sees: bool = svc.receipts_for(seller_id).any(func(r): return int(r.get("id", -1)) == rid)
	var buyer_sees: bool = svc.receipts_for(buyer_id).any(func(r): return int(r.get("id", -1)) == rid)
	var receipt_text: String = svc.format_receipt(sale_receipt)
	_check(rid > 0 and seller_sees and buyer_sees \
			and bool(sale_receipt.get("ok", false)) and str(sale_receipt.get("seller_id", "")) == seller_id \
			and str(sale_receipt.get("buyer_id", "")) == buyer_id \
			and int(sale_receipt.get("price", 0)) == SALE_PRICE \
			and receipt_text.contains("Seller: %s" % seller_id) \
			and receipt_text.contains("Buyer: %s" % buyer_id) \
			and receipt_text.contains("Price: %d gold" % SALE_PRICE) \
			and receipt_text.contains("Moved:") and receipt_text.contains("house: house_cottage") \
			and receipt_text.contains("house guard") and receipt_text.contains("personal ankh"),
		"one transfer receipt #%d is readable by both seller and buyer and names gold + every moved thing" % rid,
		"rid=%d seller=%s buyer=%s text=%s" % [rid, str(seller_sees), str(buyer_sees), receipt_text])

	# --- D. relocate: wrong owner refused clean, owner succeeds --------------
	var deed_before_relocate := _deed_snapshot()
	var house_before: Vector3 = (svc._house_nodes.get(PLOT_ID, null) as Node3D).global_position
	var wrong_relocate: Dictionary = svc.relocate_building(seller, PLOT_ID, Vector3(2.0, 0.0, 2.0))
	_check(str(wrong_relocate.get("reason", "")) == "not_owner" \
			and not bool(wrong_relocate.get("receipt", {}).get("ok", true)) \
			and _same(_deed_snapshot(), deed_before_relocate) \
			and (svc._house_nodes.get(PLOT_ID, null) as Node3D).global_position.distance_to(house_before) < 0.001,
		"relocating someone else's building is refused (not_owner); the deed and the house did not move",
		"answer=%s" % str(wrong_relocate))
	var bad_spot: Dictionary = svc.relocate_building(buyer, PLOT_ID, Vector3(99.0, 0.0, 0.0))
	_check(str(bad_spot.get("reason", "")) == "invalid_spot" and _same(_deed_snapshot(), deed_before_relocate),
		"relocating outside the plot is refused (invalid_spot) and changes nothing",
		"answer=%s" % str(bad_spot))
	var own_relocate: Dictionary = svc.relocate_building(buyer, PLOT_ID, Vector3(2.0, 0.0, 2.0))
	var house_after = svc._house_nodes.get(PLOT_ID, null)
	var moved_ok: bool = bool(own_relocate.get("ok", false)) and house_after != null \
		and house_after.global_position.distance_to(centre + Vector3(2.0, 0.0, 2.0)) < 0.05 \
		and str(svc.owned_record(PLOT_ID).get("building_offset", "")) != ""
	_check(moved_ok,
		"the owner relocates the building to (2, 2) on the plot; the deed stores the seat",
		"answer=%s pos=%s" % [str(own_relocate), str(house_after.global_position if house_after != null else Vector3.ZERO)])

	# --- E. restart keeps the new owner, stored things and receipts -----------
	svc.clear_test_state()
	await process_frame
	await process_frame
	var stub2 := EntityStub.new()
	stub2.bodies[buyer_id] = buyer
	var restart = Svc.new()
	restart.name = "HousingOwnershipRestart"
	restart.set_service_override("EntityService", stub2)
	var buyer_bag := _bag(buyer_id, inv_svc)
	buyer_bag.set_owner_id(buyer_id)
	root_node.add_child(restart)
	await process_frame
	await process_frame
	await process_frame
	await process_frame
	var r_deed: Dictionary = restart.owned_record(PLOT_ID)
	var r_plot: Dictionary = restart.get_plot(PLOT_ID)
	var r_restart_ok: bool = str(r_deed.get("owner_id", "")) == buyer_id \
		and str(r_plot.get("owner_id", "")) == buyer_id \
		and str(r_deed.get("house_tier", "")) == "house_cottage" \
		and (r_deed.get("furnishings", []) as Array).size() == 1 \
		and (r_deed.get("stations", {}) as Dictionary).has("blacksmith") \
		and str((r_deed.get("guard", {}) as Dictionary).get("id", "")) == guard_id \
		and str((r_deed.get("ankh", {}) as Dictionary).get("id", "")) == ankh_id
	_check(r_restart_ok,
		"a restarted service reads the deed: new owner, house tier, furnishing, station, guard and ankh",
		"deed=%s" % str(r_deed))
	var r_house = restart._house_nodes.get(PLOT_ID, null)
	var r_moved_ok: bool = r_house != null \
		and r_house.global_position.distance_to(centre + Vector3(2.0, 0.0, 2.0)) < 0.05 \
		and restart._find_placed_node(ankh_id) != null \
		and stub2.bodies.has(guard_id) \
		and str(stub2.bodies[guard_id].guard_data.owner_id) == buyer_id
	_check(r_moved_ok,
		"the restart rebuilds the house at the relocated seat, the ankh and the guard (owned by the buyer)",
		"house=%s guard=%s ankh=%s" % [str(r_house != null), str(stub2.bodies.has(guard_id)),
			str(restart._find_placed_node(ankh_id) != null)])
	var r_receipt: Dictionary = restart.get_receipt(rid)
	var r_seller_sees: bool = restart.receipts_for(seller_id).any(func(r): return int(r.get("id", -1)) == rid)
	var r_buyer_sees: bool = restart.receipts_for(buyer_id).any(func(r): return int(r.get("id", -1)) == rid)
	_check(not r_receipt.is_empty() and r_seller_sees and r_buyer_sees \
			and str(r_receipt.get("seller_id", "")) == seller_id and str(r_receipt.get("buyer_id", "")) == buyer_id,
		"the transfer receipt #%d survives the restart and both parties can still read it" % rid,
		"receipt=%s seller=%s buyer=%s" % [str(r_receipt), str(r_seller_sees), str(r_buyer_sees)])

	# --- F. a one-plot demolish of a multi-plot deed is refused ---------------
	var multi_owner_id := "own_multi"
	var multi_owner := _body(root_node, multi_owner_id, "Multi Owner", 1000000)
	stub2.bodies[multi_owner_id] = multi_owner
	multi_owner.global_position = Vector3(200, 0, 0)
	restart._write_deed(MULTI_A, multi_owner_id, 0, "zone_village_center", 0, MULTI_DEED)
	restart._write_deed(MULTI_B, multi_owner_id, 0, "zone_village_center", 0, MULTI_DEED)
	restart._save_owned()
	restart.register_plot(MULTI_A, "zone_village_center", Vector3(200, 0, 0), 12.0, 500)
	restart.register_plot(MULTI_B, "zone_village_center", Vector3(260, 0, 0), 12.0, 500)
	var multi_built: Dictionary = restart.build_house(multi_owner, MULTI_A, "house_claim")
	_check(restart.deed_plot_ids(MULTI_DEED).size() == 2 and bool(multi_built.get("ok", false)),
		"a two-plot deed covers %s and %s with a house on the first" % [MULTI_A, MULTI_B],
		"ids=%s built=%s" % [str(restart.deed_plot_ids(MULTI_DEED)), str(multi_built)])
	var multi_deed_before := _deed_snapshot()
	var multi_gold_before := int(multi_owner.gold)
	var partial_demo: Dictionary = restart.demolish_plot(multi_owner, MULTI_A)
	_check(str(partial_demo.get("reason", "")) == "partial_deed" \
			and not bool(partial_demo.get("receipt", {}).get("ok", true)) \
			and str(restart.owned_record(MULTI_A).get("owner_id", "")) == multi_owner_id \
			and str(restart.owned_record(MULTI_B).get("owner_id", "")) == multi_owner_id \
			and restart._house_nodes.has(MULTI_A) and int(multi_owner.gold) == multi_gold_before \
			and _same(_deed_snapshot(), multi_deed_before),
		"demolishing one plot of a multi-plot deed is refused (partial_deed); both plots and the gold stay",
		"answer=%s" % str(partial_demo))
	var whole_demo: Dictionary = restart.demolish_deed(multi_owner, MULTI_DEED)
	var whole_ok: bool = bool(whole_demo.get("ok", false)) \
		and str(restart.owned_record(MULTI_A).get("owner_id", "")) == "" \
		and str(restart.owned_record(MULTI_B).get("owner_id", "")) == "" \
		and str(restart.get_plot(MULTI_A).get("owner_id", "")) == "" \
		and str(restart.get_plot(MULTI_B).get("owner_id", "")) == "" \
		and not restart._house_nodes.has(MULTI_A) \
		and int(whole_demo.get("plot_ids", []).size()) == 2 \
		and str(restart.get_receipt(int(whole_demo.get("receipt_id", 0))).get("kind", "")) == "demolish"
	_check(whole_ok,
		"demolishing the whole deed removes both plots, the house and writes one demolish receipt",
		"answer=%s ownedA=%s ownedB=%s" % [str(whole_demo), str(restart.owned_record(MULTI_A)),
			str(restart.owned_record(MULTI_B))])

	# --- clean up -------------------------------------------------------------
	restart.clear_test_state()
	await process_frame
	await process_frame
	root_node.remove_child(restart)
	restart.free()
	inv_svc.unregister_inventory(seller_id)
	inv_svc.unregister_inventory(buyer_id)
	for n in [seller, buyer, pauper, multi_owner]:
		if n != null and is_instance_valid(n):
			if n.get_parent() != null:
				n.get_parent().remove_child(n)
			n.free()
	DictStore.new().set_kv("housing:owned", {})
	DictStore.new().set_kv("housing:visitors", {})
	DictStore.new().set_kv("housing:receipts", [])
	_finish()
