## Regression test: housing durability (T104-SYN-5NR9H).
##
##   A. THE DEED KEEPS EVERY PLACED OBJECT -- placed functional stations
##      (furnishing id, slot, node id), the house guard (id + name) and the
##      personal ankh (id) are written onto the deed under `housing:owned`
##      beside `house_tier` and the furnishing layout.
##   B. A RESTART REBUILDS THEM -- a new service instance reading the same
##      store rebuilds the house, the interior, every station at its yard
##      seat, the guard (same id/name/owner scope, registered) and the ankh
##      (same id/zone/access). The ankh sits at the plot centre (the old code
##      double-offset it by the world centre).
##   C. THE RESTORED OBJECTS STILL ANSWER THEIR DOORS -- remove_station frees
##      the restored node and refunds the item; /dismissguard clears the
##      restored guard and its deed slot; a freed guard slot can be placed
##      again.
##   D. A SCENE-REGISTERED PLOT READS ITS DEED -- re-registering a purchased
##      scene plot on a fresh service stamps the deed's owner back on it.
##
## Run: godot --headless --path . --script res://tests/test_housing_persistence.gd

extends SceneTree

const StoreProbe = preload("res://tests/store_probe.gd")
const HOUSING_SVC := "res://core/services/housing_service.gd"

const DictStore = preload("res://adapters/persistence/dict_store.gd")
const InvComp = preload("res://core/components/inventory_component.gd")
const SVC_PATH := "res://core/services/housing_service.gd"
const PLOT_ID := "plot_hearthstone_meadow"
const SCENE_PLOT := "plot_scene_probe_t103"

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


class NotifyStub extends Node:
	var last: String = ""
	func notify(_kind, message, _source, _key, _data, _player) -> void:
		last = str(message)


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
	print("--- HOUSING PERSISTENCE: %d passed, %d failed ---" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


func _body(root_node: Node, pid: String, shown: String, gold: int = 0) -> Body:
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
	StoreProbe.of(HOUSING_SVC).set_kv("housing:owned", {})
	StoreProbe.of(HOUSING_SVC).set_kv("housing:visitors", {})
	var stub := EntityStub.new()
	var svc = Svc.new()
	svc.name = "HousingPersistSvc"
	svc.set_service_override("EntityService", stub)
	root_node.add_child(svc)
	await process_frame
	await process_frame
	svc.clear_test_state()
	svc.set_service_override("EntityService", stub)
	svc.set_test_now(1700000000)
	svc._ensure_catalog()
	_ok("housing service instance up (catalog read from data/balance)")

	var owner_id := "persist_owner"
	var owner := _body(root_node, owner_id, "Owner Persist", 2000000)
	stub.bodies[owner_id] = owner
	var bag := _bag(owner_id, inv_svc)
	var anvil = ds.get_item("furn_anvil_iron")
	var workbench = ds.get_item("furn_workbench_oak")
	if anvil == null or workbench == null:
		_fail("fixture station items missing from the catalog")
		_finish()
		return
	bag.add_item(anvil, 2)
	bag.add_item(workbench, 2)

	# --- A. buy, build and place every object ---------------------------------
	var bought: Dictionary = svc.buy_plot(owner, PLOT_ID)
	var built: Dictionary = svc.build_house(owner, PLOT_ID, "house_cottage")
	_check(bool(bought.get("ok", false)) and bool(built.get("ok", false)),
		"buy_plot + build_house raise a cottage on %s" % PLOT_ID,
		"buy=%s build=%s" % [str(bought), str(built)])
	var plot: Dictionary = svc.get_plot(PLOT_ID)
	var centre: Vector3 = plot["center"]

	var s1: Dictionary = svc.place_station(owner, PLOT_ID, "furn_anvil_iron")
	var s2: Dictionary = svc.place_station(owner, PLOT_ID, "furn_workbench_oak")
	var entry_anvil: Dictionary = s1.get("station", {})
	var entry_bench: Dictionary = s2.get("station", {})
	var anvil_node_id := str(entry_anvil.get("node_id", ""))
	var bench_node_id := str(entry_bench.get("node_id", ""))
	_check(bool(s1.get("ok", false)) and bool(s2.get("ok", false))
			and int(entry_anvil.get("slot", -1)) == 0 and int(entry_bench.get("slot", -1)) == 1
			and int(bag.count_item("furn_anvil_iron")) == 1 and int(bag.count_item("furn_workbench_oak")) == 1,
		"two stations placed in yard slots 0 and 1; the bag lost one of each item",
		"s1=%s s2=%s bag anvil=%d bench=%d" % [str(s1), str(s2),
			int(bag.count_item("furn_anvil_iron")), int(bag.count_item("furn_workbench_oak"))])
	var anvil_at_start = svc._find_placed_node(anvil_node_id)
	var bench_at_start = svc._find_placed_node(bench_node_id)
	_check(anvil_at_start != null and bench_at_start != null
			and anvil_at_start.is_in_group("placed_stations") and bench_at_start.is_in_group("placed_stations")
			and anvil_at_start.global_position.distance_to(centre + svc._station_yard_seat(plot, 0)) < 0.05
			and bench_at_start.global_position.distance_to(centre + svc._station_yard_seat(plot, 1)) < 0.05,
		"both station nodes stand in the yard row at their slot seats",
		"anvil=%s bench=%s" % [str(anvil_at_start), str(bench_at_start)])

	var gold_before_guard := int(owner.gold)
	var guard = svc.place_house_guard(owner, PLOT_ID, "Ivy Guard")
	var guard_id := str(guard.entity_id) if guard != null else ""
	var guard_cost: int = svc.get_house_guard_cost()
	_check(guard != null and guard_id != "" and int(owner.gold) == gold_before_guard - guard_cost
			and str(plot.get("guard_id", "")) == guard_id and str(plot.get("guard_name", "")) == "Ivy Guard"
			and stub.bodies.get(guard_id, null) == guard,
		"the house guard is placed, charged %d gold, named Ivy Guard and registered" % guard_cost,
		"guard=%s gold=%d guard_id=%s" % [str(guard != null), int(owner.gold), guard_id])

	var gold_before_ankh := int(owner.gold)
	var ankh = svc.place_personal_ankh(owner, PLOT_ID)
	var ankh_id := str(ankh.ankh_id) if ankh != null else ""
	var ankh_cost: int = svc.get_personal_ankh_cost()
	_check(ankh != null and ankh_id != "" and int(owner.gold) == gold_before_ankh - ankh_cost
			and str(plot.get("ankh_id", "")) == ankh_id,
		"the personal ankh is placed and charged %d gold" % ankh_cost,
		"ankh=%s gold=%d ankh_id=%s" % [str(ankh != null), int(owner.gold), ankh_id])
	_check(ankh != null and ankh.global_position.distance_to(centre) < 0.05,
		"the personal ankh sits at the plot centre (not double-offset by the world centre)",
		"ankh at %s, plot centre %s" % [str(ankh.global_position) if ankh != null else "<null>", str(centre)])

	var raw_deed: Dictionary = StoreProbe.of(HOUSING_SVC).get_kv("housing:owned")
	var saved_deed: Dictionary = (raw_deed as Dictionary).get(PLOT_ID, {}) if raw_deed is Dictionary else {}
	var saved_stations: Dictionary = saved_deed.get("stations", {})
	var saved_guard: Dictionary = saved_deed.get("guard", {})
	var saved_ankh: Dictionary = saved_deed.get("ankh", {})
	_check(str(saved_deed.get("house_tier", "")) == "house_cottage"
			and saved_stations.has("blacksmith") and saved_stations.has("crafting_workbench")
			and str((saved_stations.get("blacksmith", {}) as Dictionary).get("furnishing_id", "")) == "furn_anvil_iron"
			and str((saved_stations.get("crafting_workbench", {}) as Dictionary).get("furnishing_id", "")) == "furn_workbench_oak"
			and str(saved_guard.get("id", "")) == guard_id and str(saved_guard.get("name", "")) == "Ivy Guard"
			and str(saved_ankh.get("id", "")) == ankh_id,
		"the persisted deed stores house_tier, both stations, the guard id/name and the ankh id",
		"stored deed: %s" % str(saved_deed))

	# --- B. release and restart on the same store -----------------------------
	svc.clear_test_state()
	await process_frame
	await process_frame
	var leftover_names := []
	for n in _nodes_in_group("placed_stations"):
		leftover_names.append(str(n.name))
	_check(anvil_node_id != "" and not leftover_names.has(anvil_node_id) and not leftover_names.has(bench_node_id)
			and not _nodes_in_group("ankhs").has(ankh)
			and (guard == null or not is_instance_valid(guard)),
		"releasing the service freed its station, guard and ankh nodes",
		"leftover stations=%s ankh_live=%s" % [str(leftover_names), str(ankh != null and is_instance_valid(ankh))])

	var stub2 := EntityStub.new()
	var restart = Svc.new()
	restart.name = "HousingPersistRestart"
	restart.set_service_override("EntityService", stub2)
	stub2.bodies[owner_id] = owner
	root_node.add_child(restart)
	await process_frame
	await process_frame
	await process_frame
	await process_frame
	var r_plot: Dictionary = restart.get_plot(PLOT_ID)
	var r_stations: Dictionary = r_plot.get("stations", {})
	var r_guard_id := str(r_plot.get("guard_id", ""))
	var r_ankh_id := str(r_plot.get("ankh_id", ""))
	_check(str(r_plot.get("owner_id", "")) == owner_id and str(r_plot.get("house_tier", "")) == "house_cottage"
			and r_stations.has("blacksmith") and r_stations.has("crafting_workbench")
			and str((r_stations.get("crafting_workbench", {}) as Dictionary).get("furnishing_id", "")) == "furn_workbench_oak"
			and int((r_stations.get("crafting_workbench", {}) as Dictionary).get("slot", -1)) == 1
			and r_guard_id == guard_id and str(r_plot.get("guard_name", "")) == "Ivy Guard"
			and r_ankh_id == ankh_id,
		"a restarted service reads the deed: house tier, both stations, guard and ankh slots survive",
		"restart plot=%s" % str(r_plot))

	var r_anvil_id := str((r_stations.get("blacksmith", {}) as Dictionary).get("node_id", ""))
	var r_bench_id := str((r_stations.get("crafting_workbench", {}) as Dictionary).get("node_id", ""))
	var r_anvil = restart._find_placed_node(r_anvil_id)
	var r_bench = restart._find_placed_node(r_bench_id)
	_check(r_anvil != null and r_bench != null
			and r_anvil.is_in_group("placed_stations") and r_bench.is_in_group("placed_stations")
			and str(r_anvil.get_meta("furnishing_id", "")) == "furn_anvil_iron"
			and str(r_bench.get_meta("furnishing_id", "")) == "furn_workbench_oak"
			and str(r_anvil.get_meta("provides_function", "")) == "blacksmith"
			and str(r_bench.get_meta("provides_function", "")) == "crafting_workbench"
			and r_anvil.global_position.distance_to(centre + restart._station_yard_seat(r_plot, 0)) < 0.05
			and r_bench.global_position.distance_to(centre + restart._station_yard_seat(r_plot, 1)) < 0.05,
		"the restart rebuilt both station nodes at their yard seats with their furnishing and function",
		"anvil=%s bench=%s" % [str(r_anvil != null), str(r_bench != null)])

	var r_guard = stub2.bodies.get(guard_id, null)
	var r_guard_data = r_guard.guard_data if r_guard != null and "guard_data" in r_guard else null
	_check(r_guard != null and is_instance_valid(r_guard) and str(r_guard.entity_id) == guard_id
			and str(r_guard.display_name) == "Ivy Guard" and r_guard_data != null
			and str(r_guard_data.owner_id) == owner_id and r_guard_data.access != null
			and bool(r_guard_data.access.evaluate(owner)),
		"the restart rebuilt and registered the guard with the same id, name and owner access scope",
		"guard=%s registered=%s" % [str(r_guard != null), str(stub2.bodies.has(guard_id))])

	var r_ankh = restart._find_placed_node(r_ankh_id)
	# The ankh node is named by its id, so it is found by name; fall back to the
	# group when the engine renamed it.
	if r_ankh == null:
		for n in _nodes_in_group("ankhs"):
			if str(n.get("ankh_id")) == ankh_id:
				r_ankh = n
				break
	var r_ankh_ok: bool = r_ankh != null and is_instance_valid(r_ankh) \
		and str(r_ankh.ankh_id) == ankh_id and str(r_ankh.zone_id) == str(r_plot.get("zone_id", "")) \
		and r_ankh.access != null and bool(r_ankh.access.evaluate(owner)) \
		and r_ankh.global_position.distance_to(centre) < 0.05
	_check(r_ankh_ok,
		"the restart rebuilt the personal ankh with the same id, zone, owner scope and plot-centre seat",
		"ankh=%s at %s" % [str(r_ankh != null), str(r_ankh.global_position) if r_ankh != null else "<null>"])

	# --- C. the restored objects still answer their doors ---------------------
	var removed: Dictionary = restart.remove_station(owner, PLOT_ID, "crafting_workbench")
	await process_frame
	await process_frame
	var r_bench_after = restart._find_placed_node(r_bench_id)
	var deed_after_remove: Dictionary = StoreProbe.of(HOUSING_SVC).get_kv("housing:owned")
	var stations_after: Dictionary = ((deed_after_remove as Dictionary).get(PLOT_ID, {}) as Dictionary).get("stations", {})
	_check(bool(removed.get("ok", false)) and r_bench_after == null
			and int(bag.count_item("furn_workbench_oak")) == 2
			and not stations_after.has("crafting_workbench") and stations_after.has("blacksmith")
			and not restart.get_plot(PLOT_ID).get("stations", {}).has("crafting_workbench"),
		"remove_station after a restart frees the rebuilt node, refunds the item and updates the deed",
		"remove=%s node=%s bench=%d stations=%s" % [str(removed), str(r_bench_after != null),
			int(bag.count_item("furn_workbench_oak")), str(stations_after)])

	var notify_stub := NotifyStub.new()
	restart.set_service_override("NotificationService", notify_stub)
	owner.global_position = centre
	var dismissed_ok: bool = restart.handle_housing_command(owner_id, "dismissguard", [])
	await process_frame
	var deed_after_dismiss: Dictionary = StoreProbe.of(HOUSING_SVC).get_kv("housing:owned")
	var guard_after: Dictionary = ((deed_after_dismiss as Dictionary).get(PLOT_ID, {}) as Dictionary).get("guard", {})
	var r_guard_after = restart._find_placed_node(guard_id)
	_check(dismissed_ok and str(restart.get_plot(PLOT_ID).get("guard_id", "")) == ""
			and guard_after.is_empty() and r_guard_after == null and not stub2.bodies.has(guard_id)
			and stub2.unregistered.has("%s:dismissed" % guard_id),
		"/dismissguard after a restart clears the restored guard, unregisters it and empties the deed slot",
		"handled=%s guard_id=%s deed_guard=%s registered=%s unregistered=%s" % [str(dismissed_ok),
			str(restart.get_plot(PLOT_ID).get("guard_id", "")), str(guard_after),
			str(stub2.bodies.has(guard_id)), str(stub2.unregistered)])
	var gold_before_second := int(owner.gold)
	var second_guard = restart.place_house_guard(owner, PLOT_ID, "Second Guard")
	var second_guard_id := str(second_guard.entity_id) if second_guard != null else ""
	_check(second_guard != null and second_guard_id != "" and second_guard_id != guard_id
			and int(owner.gold) == gold_before_second - guard_cost
			and str(restart.get_plot(PLOT_ID).get("guard_id", "")) == second_guard_id,
		"the freed guard slot can be placed again after the restart",
		"second=%s guard_id=%s" % [str(second_guard != null), second_guard_id])

	# --- D. a scene-registered plot reads its deed ---------------------------
	# Drop the meadow deed first so the fresh service restores only the probe.
	var owned_probe: Dictionary = StoreProbe.of(HOUSING_SVC).get_kv("housing:owned")
	owned_probe.erase(PLOT_ID)
	StoreProbe.of(HOUSING_SVC).set_kv("housing:owned", owned_probe)
	var buyer_id := "persist_scene_buyer"
	var buyer := _body(root_node, buyer_id, "Scene Buyer", 1000)
	svc.register_plot(SCENE_PLOT, "zone_village_center", Vector3(200, 0, 0), 12.0, 500)
	var scene_buy: Dictionary = svc.purchase_plot(buyer, SCENE_PLOT)
	var bought_deed: Dictionary = StoreProbe.of(HOUSING_SVC).get_kv("housing:owned")
	bought_deed.erase(PLOT_ID)
	StoreProbe.of(HOUSING_SVC).set_kv("housing:owned", bought_deed)
	svc.clear_test_state()
	await process_frame
	await process_frame
	var restart2 = Svc.new()
	restart2.name = "HousingPersistRestartScene"
	root_node.add_child(restart2)
	await process_frame
	await process_frame
	var scene_registered: Dictionary = restart2.register_plot(SCENE_PLOT, "zone_village_center", Vector3(200, 0, 0), 12.0, 500)
	await process_frame
	await process_frame
	var scene_owned: Dictionary = restart2.get_nearest_plot(Vector3(200, 0, 0), "owned")
	_check(bool(scene_buy.get("ok", false)) and str(scene_registered.get("owner_id", "")) == buyer_id
			and str(scene_registered.get("owner_id", "")) == buyer_id
			and str(scene_owned.get("id", "")) == SCENE_PLOT and str(scene_owned.get("owner_id", "")) == buyer_id,
		"a scene-registered plot re-registered on a fresh service reads its persisted owner from the deed",
		"buy=%s registered=%s owned=%s" % [str(scene_buy.get("ok", false)),
			str(scene_registered.get("owner_id", "")), str(scene_owned.get("owner_id", ""))])

	# --- clean up -------------------------------------------------------------
	restart.clear_test_state()
	restart2.clear_test_state()
	await process_frame
	await process_frame
	root_node.remove_child(restart)
	restart.free()
	root_node.remove_child(restart2)
	restart2.free()
	inv_svc.unregister_inventory(owner_id)
	for n in [owner, buyer]:
		if n != null and is_instance_valid(n):
			if n.get_parent() != null:
				n.get_parent().remove_child(n)
			n.free()
	StoreProbe.of(HOUSING_SVC).set_kv("housing:owned", {})
	StoreProbe.of(HOUSING_SVC).set_kv("housing:visitors", {})
	_finish()
