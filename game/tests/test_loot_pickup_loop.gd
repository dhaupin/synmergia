## test_loot_pickup_loop -- does a kill's loot reach the bag?
##
## The receipt for the whole ground-loot loop, one leg per step:
##   1. a real Enemy dies through its own `_on_died` and the shipped
##      `loot_wolf` table lands ONE drop at the death spot;
##   2. the hero walks on it and the bag grows by exactly one item, the
##      pickup signal fires once, and the world visual is freed;
##   3. a NAMED pickup (`pickup_target`, the world controller's menu row)
##      takes the drop it was asked for, not the nearest one;
##   4. a partial pickup leaves the remainder on the ground AND the
##      floating label stops listing what was taken;
##   5. a full bag refuses by name and keeps the drop;
##   6. an expired drop is announced to the player standing on it before
##      the world takes it away.
##
## Negative controls sit beside each leg, so a law that always answers
## "yes" fails here.
extends SceneTree

const GroundLootServiceScript = preload("res://core/services/ground_loot_service.gd")
const ItemScript = preload("res://core/schemas/item.gd")
const InventoryScript = preload("res://core/components/inventory_component.gd")
## `loot_drop.gd` and `loot_drop_visual.gd` name autoloads (GameLog, UIStyles)
## at their top level, so they are loaded at RUNTIME here -- a parse-time
## preload of either aborts this test's own compile.
const LOOT_DROP_PATH := "res://core/combat/loot_drop.gd"
const LOOT_VISUAL_PATH := "res://ui/components/loot_drop_visual.gd"

var _passed := 0
var _failed := 0


## A service double that records the toasts the real one would show.
class ProbeGLS extends "res://core/services/ground_loot_service.gd":
	var toasts: Array = []

	func _notify_player(entity_id: String, kind: int, message: String,
			source: String, dedupe_key: String, data: Dictionary) -> void:
		toasts.append({
			"player": entity_id, "kind": kind, "message": message,
			"source": source, "key": dedupe_key, "data": data,
		})

	func toasts_for(player_id: String) -> Array:
		var out: Array = []
		for t in toasts:
			if str(t["player"]) == player_id:
				out.append(t)
		return out




func _initialize() -> void:
	await process_frame
	await _test_kill_lands_one_drop()
	await _test_pickup_into_bag()
	_test_named_pickup_takes_the_named_drop()
	_test_partial_pickup_refreshes_the_label()
	_test_full_bag_refuses()
	await _test_expiry_is_announced()
	print("LootPickupLoop tests: %d passed, %d failed" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


# --- helpers ---------------------------------------------------------------

func _ok(label: String, cond: bool, detail: String = "") -> void:
	if cond:
		_passed += 1
	else:
		_failed += 1
		print("    FAIL: %s%s" % [label, (" (" + detail + ")") if detail != "" else ""])


func _mk_service() -> Node:
	var svc = GroundLootServiceScript.new()
	root.add_child(svc)
	return svc


func _mk_probe_service() -> Node:
	var svc = ProbeGLS.new()
	root.add_child(svc)
	return svc


func _mk_player(id: String):
	var p = load("res://tests/support/reward_player_stub.gd").new()
	p.entity_id = id
	p.display_name = id
	root.add_child(p)
	return p


func _mk_item(item_id: String) -> Item:
	var item: Item = ItemScript.new()
	item.id = item_id
	item.display_name = item_id
	item.stack_size = 10
	return item


func _unregister_bag(player_id: String) -> void:
	var isvc = root.get_node_or_null("InventoryService")
	if isvc == null:
		return
	if isvc.has_method("unregister_inventory"):
		isvc.unregister_inventory(player_id)
	elif isvc.has_method("register_inventory"):
		isvc.register_inventory(player_id, null)


## A real InventoryComponent with a stated slot count: capacity is the bag's
## own law, so a "full bag" here is the same refusal a player meets.
func _mk_bag(player_id: String, slots: int) -> Node:
	var inv = InventoryScript.new()
	inv.max_inventory_slots = slots
	inv.set_owner_id(player_id)
	root.add_child(inv)
	var isvc = root.get_node_or_null("InventoryService")
	if isvc != null and isvc.has_method("register_inventory"):
		isvc.register_inventory(player_id, inv)
	return inv


func _mk_visual(drop: Dictionary) -> Node3D:
	var script = load(LOOT_VISUAL_PATH)
	if script == null:
		return null
	var visual: Node3D = script.new()
	visual.name = "ProbeVisual"
	root.add_child(visual)
	if visual.has_method("setup"):
		visual.setup(drop)
	return visual


func _label_text(visual: Node3D) -> String:
	var label = visual.get_node_or_null("ItemsLabel")
	return "" if label == null else str(label.text)


# --- 1. the kill lands one drop --------------------------------------------

func _test_kill_lands_one_drop() -> void:
	var gls = root.get_node_or_null("GroundLootService")
	if gls == null:
		_ok("GroundLootService autoload present", false)
		return
	var before: int = int(gls.get_drop_count())

	# Make the CACHED wolf table pay for certain (in memory only).
	var table = load("res://data/loot_tables/loot_wolf.tres")
	if table != null:
		if table.entries.size() > 0:
			table.entries[0]["is_guaranteed"] = true
		if table.currency_drops.size() > 0:
			table.currency_drops[0]["is_guaranteed"] = true

	var hero = _mk_player("loot_hero")
	hero.global_position = Vector3(0, 0, 0)

	var wolf = load("res://entities/enemy.gd").new()
	wolf.entity_id = "loot_wolf_probe"
	wolf.display_name = "Wolf"
	wolf.loot_table_id = "loot_wolf"
	root.add_child(wolf)
	wolf.global_position = Vector3(4, 0, 4)
	await process_frame

	var death_pos: Vector3 = wolf.global_position
	wolf.take_damage(99999, hero)
	await process_frame
	await process_frame

	var made: int = int(gls.get_drop_count()) - before
	_ok("a killed wolf lands exactly one ground drop", made == 1, "got %d" % made)

	var drop: Dictionary = {}
	for did in gls._drops.keys():
		var d: Dictionary = gls.get_drop(str(did))
		if str(d.get("source", "")) == "enemy":
			drop = d
			break
	_ok("the drop exists in the registry", not drop.is_empty())
	if drop.is_empty():
		hero.free()
		return

	var pos: Vector3 = drop["position"]
	_ok("the drop sits at the death spot",
			pos.distance_to(death_pos) <= 1.0, "%.2f m" % pos.distance_to(death_pos))
	var items: Array = drop.get("items", [])
	_ok("the drop carries resolved Item instances", items.size() >= 1
			and items[0] is Item, "%d items" % items.size())

	# Negative control: the same seam on a body with no table drops nothing.
	var bare = _mk_player("loot_bare_body")
	bare.entity_id = "loot_bare_probe"
	bare.global_position = Vector3(9, 0, 9)
	var count_before: int = int(gls.get_drop_count())
	var loot_drop = load(LOOT_DROP_PATH)
	var roll: Dictionary = loot_drop.roll_and_drop(bare, "loot_hero")
	_ok("a body with no loot table pays nothing (negative control)",
			str(roll.get("drop_id", "")) == ""
			and int(gls.get_drop_count()) == count_before,
			"reason: %s" % str(roll.get("reason", "")))

	# The wolf freed itself through its own death path; never free it here.
	_ok("the killed body left the world", not is_instance_valid(wolf)
			or wolf.is_queued_for_deletion())
	hero.free()
	bare.free()
	gls.clear_all()


# --- 2. the pickup reaches the bag -----------------------------------------

func _test_pickup_into_bag() -> void:
	var svc = _mk_service()
	var bag = _mk_bag("loot_picker", 6)
	var hero = _mk_player("loot_picker")
	hero.global_position = Vector3(0.5, 0, 0.5)

	var drop_id: String = svc.create_drop(Vector3.ZERO, [
		{"item_id": "potion_health_small", "quantity": 3},
	], {"source": "enemy"})
	_ok("a drop made for the pickup exists", drop_id != "")

	var visual = _mk_visual(svc.get_drop(drop_id))
	svc.get_drop(drop_id)["node"] = visual

	var hub = root.get_node_or_null("EventHub")
	var picks := [0]
	var handler := func(_p, _id, _items): picks[0] += 1
	if hub != null and hub.has_signal("ground_loot_picked_up"):
		hub.connect("ground_loot_picked_up", handler)

	var picked: Array = svc.try_pickup(hero)
	if hub != null and hub.is_connected("ground_loot_picked_up", handler):
		hub.disconnect("ground_loot_picked_up", handler)

	_ok("the pickup hands the item to the caller", picked.size() == 1,
			"got %d" % picked.size())
	_ok("the bag grew by exactly one item", bag.get_all_items().size() == 1,
			"got %d" % bag.get_all_items().size())
	_ok("the stack quantity survived the pickup",
			bag.get_all_items().size() == 1
			and int(bag.get_all_items()[0].current_stack) == 3)
	_ok("the pickup signal fired exactly once", int(picks[0]) == 1,
			"got %d" % int(picks[0]))
	_ok("the drop left the ground", svc.get_drop_count() == 0)
	await process_frame  # queue_free lands at the end of the frame
	_ok("the world visual was freed with the drop",
			not is_instance_valid(visual))

	_unregister_bag("loot_picker")
	hero.free()
	bag.free()
	svc.clear_all()


# --- 3. a named pickup takes the named drop --------------------------------

func _test_named_pickup_takes_the_named_drop() -> void:
	var svc = _mk_service()
	var bag = _mk_bag("loot_chooser", 6)
	var hero = _mk_player("loot_chooser")
	hero.global_position = Vector3.ZERO

	var near_id: String = svc.create_drop(Vector3(1, 0, 0), [_mk_item("item_near_probe")])
	var far_id: String = svc.create_drop(Vector3(-1, 0, 0), [_mk_item("item_far_probe")])
	_ok("two drops exist side by side", near_id != "" and far_id != "")

	var nearest: Dictionary = svc.find_nearest_pickup(hero)
	_ok("the nearest drop is the near one (precondition)",
			str(nearest.get("id", "")) == near_id)

	var picked: Array = svc.pickup_target(far_id, hero)
	_ok("a named pickup hands back the named drop's item",
			picked.size() == 1 and str(picked[0].id) == "item_far_probe",
			"got %d item(s)" % picked.size())
	_ok("the named drop left the ground", svc.get_drop(far_id).is_empty())
	_ok("the other drop is untouched (negative control)",
			not svc.get_drop(near_id).is_empty())

	# A name that is not on the ground still refuses by code.
	var missing: Array = svc.pickup_target("drop_does_not_exist", hero)
	_ok("an unknown drop id picks up nothing", missing.is_empty())

	_unregister_bag("loot_chooser")
	hero.free()
	bag.free()
	svc.clear_all()


# --- 4. a partial pickup refreshes the label -------------------------------

func _test_partial_pickup_refreshes_the_label() -> void:
	var svc = _mk_service()
	var bag = _mk_bag("loot_partial", 1)  # one item fits, the second is refused
	var hero = _mk_player("loot_partial")
	hero.global_position = Vector3.ZERO

	var drop_id: String = svc.create_drop(Vector3.ZERO, [
		_mk_item("item_one_probe"), _mk_item("item_two_probe"),
	], {"source": "enemy"})
	var drop: Dictionary = svc.get_drop(drop_id)
	var visual = _mk_visual(drop)
	drop["node"] = visual

	var label_before: String = _label_text(visual)
	_ok("the label lists both items before the pickup",
			label_before.contains("item_one_probe") and label_before.contains("item_two_probe"),
			label_before)

	var picked: Array = svc.pickup_target(drop_id, hero)
	_ok("a partial pickup takes only what fits", picked.size() == 1,
			"got %d" % picked.size())
	var left: Dictionary = svc.get_drop(drop_id)
	_ok("the remainder stays on the ground",
			not left.is_empty() and left.get("items", []).size() == 1)

	var label_after: String = _label_text(visual)
	_ok("the label drops the item that was taken",
			not label_after.contains(str(picked[0].id)) and label_after.contains("item_two_probe"),
			label_after)
	_ok("the drop visual is still alive for the remainder",
			is_instance_valid(visual))

	_unregister_bag("loot_partial")
	hero.free()
	bag.free()
	svc.clear_all()


# --- 5. a full bag refuses by name -----------------------------------------

func _test_full_bag_refuses() -> void:
	var svc = _mk_probe_service()
	# A one-slot bag with its one slot already taken: a real full bag.
	var bag = _mk_bag("loot_full", 1)
	bag.add_item(_mk_item("item_already_carried"))
	var hero = _mk_player("loot_full")
	hero.global_position = Vector3.ZERO
	_ok("the probe bag starts full (precondition)", bag.get_free_slot_count() == 0,
			"free slots: %d" % bag.get_free_slot_count())

	var drop_id: String = svc.create_drop(Vector3.ZERO, [_mk_item("item_full_probe")])
	var result: Dictionary = svc.pickup_for(hero, drop_id)
	_ok("a full bag answers the named refusal code",
			str(result.get("code", "")) == svc.CODE_FULL,
			"code: %s" % str(result.get("code", "")))
	_ok("the drop stays on the ground", not svc.get_drop(drop_id).is_empty())
	_ok("the bag kept only what it already carried",
			bag.get_all_items().size() == 1 and bag.get_free_slot_count() == 0,
			"items: %d" % bag.get_all_items().size())
	var toasts: Array = svc.toasts_for("loot_full")
	var said_full := false
	for t in toasts:
		if str(t["message"]).to_lower().contains("bag"):
			said_full = true
	_ok("the player is told the bags are full", said_full,
			str(toasts))

	_unregister_bag("loot_full")
	hero.free()
	bag.free()
	svc.clear_all()


# --- 6. an expired drop is announced ---------------------------------------

func _test_expiry_is_announced() -> void:
	var svc = _mk_probe_service()
	var standing = _mk_player("loot_stander")
	standing.global_position = Vector3.ZERO
	if not standing.is_in_group("players"):
		standing.add_to_group("players")

	var drop_id: String = svc.create_drop(Vector3(0.4, 0, 0), [_mk_item("item_expire_probe")],
			{"source": "enemy"})
	var drop: Dictionary = svc.get_drop(drop_id)
	var visual = _mk_visual(drop)
	drop["node"] = visual
	drop["despawn_at"] = Time.get_unix_time_from_system() - 1.0

	svc._process(0.016)
	_ok("the expired drop left the ground", svc.get_drop(drop_id).is_empty())
	await process_frame
	_ok("the expired visual was freed", not is_instance_valid(visual))

	var heard := ""
	for t in svc.toasts_for("loot_stander"):
		heard = str(t["message"])
	_ok("the player standing on the drop is told it went",
			heard.to_lower().contains("loot"), "heard: '%s'" % heard)

	# Negative control: a drop nobody is near expires in silence.
	var far_id: String = svc.create_drop(Vector3(60, 0, 60), [_mk_item("item_far_expire_probe")])
	svc.get_drop(far_id)["despawn_at"] = Time.get_unix_time_from_system() - 1.0
	var toasts_before: int = svc.toasts.size()
	svc._process(0.016)
	_ok("a distant drop expires with no toast (negative control)",
			svc.get_drop(far_id).is_empty() and svc.toasts.size() == toasts_before,
			"%d new toasts" % (svc.toasts.size() - toasts_before))

	standing.free()
	svc.clear_all()
