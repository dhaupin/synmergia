## test_loot_verb_handle -- a published loot row must LOOT the drop it names.
##
## Round 72 found the id shape by reading: a ground drop is a registry fact,
## not an EntityService body, so its handle is the DROP id (`drop_...`). The
## world verb table, however, resolved a `world:` handle that was not in this
## frame's snapshot through the ENTITY registry first and the TARGETABLE
## registry second -- neither of which knows a drop id. So a loot row that
## streamed in and out of the snapshot left a handle nobody could use.
##
## The receipt is behavioural, one leg per step:
##   1. both drops publish exactly one loot row each, and the row id names the
##      DROP (not an entity, not a targetable);
##   2. acting on the NEAR row through the real driver picks up THAT drop, the
##      far one stays on the ground, and the bag grows by exactly one;
##   3. acting on a drop that is NOT in this frame's snapshot (created after
##      the read) still picks it up -- the by-id door must reach the drop;
##   4. an unknown drop id refuses BY NAME and takes nothing;
##   5. a row for a despawned drop is gone from the next snapshot.
##
## Negative controls sit beside each leg, so a law that always answers "yes"
## fails here.
##
## Run: godot --headless --path . --script res://tests/test_loot_verb_handle.gd
## Exit 0 = the handle acts; a failed leg prints [FAIL] and exits 1.
extends SceneTree

const ItemScript = preload("res://core/schemas/item.gd")
const InventoryScript = preload("res://core/components/inventory_component.gd")

## A body with the player's own loot door but nothing behind it: the door
## answers void, so a caller that trusts it cannot tell a pickup from a miss.
class IdlePickupBody extends "res://tests/support/reward_player_stub.gd":
	func _pickup_loot_target(_id: String) -> void:
		pass

var _pass := 0
var _fail := 0

var _gls: Node = null
var _a11y: Node = null
var _driver: Node = null
var _hero = null
var _near_id: String = ""
var _far_id: String = ""


func _initialize() -> void:
	print("=== LOOT VERB HANDLE: a published loot row must loot its drop ===")
	_build.call_deferred()


func _ok(label: String, cond: bool, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("  ok   %s" % label)
	else:
		_fail += 1
		print("  FAIL %s%s" % [label, (" (" + detail + ")") if detail != "" else ""])


func _mk_item(item_id: String) -> Item:
	var item: Item = ItemScript.new()
	item.id = item_id
	item.display_name = item_id
	item.stack_size = 10
	return item


func _mk_bag(player_id: String, slots: int) -> Node:
	var inv = InventoryScript.new()
	inv.max_inventory_slots = slots
	inv.set_owner_id(player_id)
	root.add_child(inv)
	var isvc = root.get_node_or_null("InventoryService")
	if isvc != null and isvc.has_method("register_inventory"):
		isvc.register_inventory(player_id, inv)
	return inv


func _bag_ids(player_id: String) -> Array:
	var out: Array = []
	var isvc = root.get_node_or_null("InventoryService")
	if isvc == null or not isvc.has_method("get_inventory"):
		return out
	var inv = isvc.get_inventory(player_id)
	if inv == null:
		return out
	var items: Array = []
	if inv.has_method("get_all_items"):
		items = inv.get_all_items()
	for it in items:
		if it == null:
			continue
		var id := String(it.get("id")) if typeof(it) == TYPE_OBJECT and "id" in it else str(it)
		if id != "":
			out.append(id)
	return out


func _loot_rows(actor) -> Array:
	var out: Array = []
	var snap: Array = _a11y.snapshot(actor)
	for e in snap:
		if e is Dictionary and String(e.get("kind", "")) == "loot":
			out.append(e)
	return out


func _row_for(actor, drop_id: String) -> Dictionary:
	for e in _loot_rows(actor):
		if String(e.get("id", "")).ends_with(drop_id):
			return e
	return {}


func _build() -> void:
	await process_frame
	_gls = root.get_node_or_null("GroundLootService")
	_a11y = root.get_node_or_null("A11yService")
	_driver = root.get_node_or_null("AgentDriver")
	_ok("GroundLootService, A11yService and AgentDriver are present",
		_gls != null and _a11y != null and _driver != null)
	if _gls == null or _a11y == null or _driver == null:
		_finish()
		return

	# A real body: the pickup law reads entity_id + global_position off it, and
	# the bag is registered under the same id.
	_hero = load("res://tests/support/reward_player_stub.gd").new()
	_hero.entity_id = "loot_verb_hero"
	_hero.display_name = "LootVerbHero"
	root.add_child(_hero)
	_hero.global_position = Vector3(0, 0, 0)
	_mk_bag("loot_verb_hero", 10)
	# The driver acts for the LOCAL seat when the caller names no principal.
	var pm = root.get_node_or_null("PlayerManager")
	if pm != null:
		pm.local_player = _hero
	_driver.set_enabled(true)
	await process_frame

	# `create_drop` answers the DROP ID itself (a String), not a record: the id
	# is the handle every reader below must use.
	_near_id = str(_gls.create_drop(Vector3(0, 0, 2), [_mk_item("item_near_probe")], {"source": "enemy"}))
	_far_id = str(_gls.create_drop(Vector3(0, 0, 9), [_mk_item("item_far_probe")], {"source": "enemy"}))
	_ok("two drops exist in the registry",
		_near_id != "" and _far_id != "" and _near_id != _far_id,
		"near=%s far=%s" % [_near_id, _far_id])
	await process_frame

	# --- 1. the published id IS the drop id -------------------------------
	var rows: Array = _loot_rows(_hero)
	print("  rows: %s" % str(rows.map(func(r): return {"id": r.get("id", ""), "path": r.get("path", ""), "action": r.get("action", "")})))
	_ok("each drop publishes exactly one loot row", rows.size() == 2, "got %d" % rows.size())
	var near_row: Dictionary = _row_for(_hero, _near_id)
	var far_row: Dictionary = _row_for(_hero, _far_id)
	_ok("the near drop has a row", not near_row.is_empty())
	_ok("the far drop has a row", not far_row.is_empty())
	if not near_row.is_empty():
		_ok("the row id names the DROP id, not an entity or targetable",
			String(near_row.get("id", "")) == "world:%s" % _near_id,
			"id=%s" % String(near_row.get("id", "")))
		_ok("the row path names the loot lane",
			String(near_row.get("path", "")) == "world/loot:%s" % _near_id,
			"path=%s" % String(near_row.get("path", "")))

	# Negative control: a made-up drop id is never a row.
	_ok("a made-up drop id is not published (negative control)",
		_row_for(_hero, "drop_does_not_exist").is_empty())

	# --- 2. the row acts, and it acts on ITS drop --------------------------
	if not near_row.is_empty():
		var res: Dictionary = _driver.act(String(near_row.get("id", "")), {})
		print("  act(%s) -> %s" % [String(near_row.get("id", "")), str(res)])
		_ok("acting on the near row succeeds", bool(res.get("ok", false)), str(res))
		var bag: Array = _bag_ids("loot_verb_hero")
		_ok("the bag holds the near drop's item", bag.has("item_near_probe"), str(bag))
		_ok("the bag does NOT hold the far drop's item (negative control)",
			not bag.has("item_far_probe"), str(bag))
		_ok("the near drop left the ground", _gls.get_drop(_near_id).is_empty())
		_ok("the far drop is still on the ground", not _gls.get_drop(_far_id).is_empty())

	# --- 3. a drop outside this frame's snapshot still acts by id ---------
	# Inside the 2.5 m pickup reach: this leg is about the ID door, not range.
	var late_id := str(_gls.create_drop(Vector3(0, 0, 1.5), [_mk_item("item_late_probe")], {"source": "enemy"}))
	_ok("a third drop is made", late_id != "")
	# The snapshot above was read BEFORE this drop existed, so the id is not in
	# any row this frame: this is the by-id door, not the row door.
	var late_res: Dictionary = _driver.act("world:%s" % late_id, {})
	print("  act(world:%s) with no row -> %s" % [late_id, str(late_res)])
	_ok("a drop that is not in the snapshot still acts by id",
		bool(late_res.get("ok", false)), str(late_res))
	var bag2: Array = _bag_ids("loot_verb_hero")
	_ok("the late drop's item reached the bag", bag2.has("item_late_probe"), str(bag2))

	# --- 4. an unknown id refuses by name ----------------------------------
	var junk: Dictionary = _driver.act("world:drop_nope_123", {})
	print("  act(world:drop_nope_123) -> %s" % str(junk))
	_ok("an unknown drop id is refused", not bool(junk.get("ok", true)), str(junk))
	var why := String(junk.get("reason", ""))
	_ok("the refusal NAMES the id", why.contains("drop_nope_123"), why)
	_ok("the refusal names what is missing (a body, a targetable or a drop)",
		why.to_lower().contains("drop") or why.to_lower().contains("body"), why)

	# --- 5. the by-id door reaches the DROP registry ------------------------
	# A handle can arrive with no row to read (a streamed-out drop, a queued
	# act). The id's namespace says which registry owns it, and a `drop_` id is
	# GroundLootService's.
	var by_id := str(_gls.create_drop(Vector3(0, 0, 2), [_mk_item("item_by_id_probe")], {"source": "enemy"}))
	var by_id_ok := false
	if _a11y.has_method("activate_world_id"):
		by_id_ok = bool(_a11y.activate_world_id(by_id, _hero))
	print("  activate_world_id(%s) -> %s" % [by_id, str(by_id_ok)])
	_ok("the by-id door acts on a drop id", by_id_ok)
	_ok("the by-id door took that drop", _gls.get_drop(by_id).is_empty())
	_ok("the by-id door put its item in the bag", _bag_ids("loot_verb_hero").has("item_by_id_probe"))
	# Negative control: the same door refuses an id no drop answers to.
	_ok("the by-id door refuses a drop id that names nothing",
		not bool(_a11y.activate_world_id("drop_ghost_probe", _hero)))

	# --- 6. a loot verb whose id is NOT a drop is a miss -------------------
	# A loot row carries the drop id. An id from another namespace (here the
	# body's own entity id) must refuse: the old branch handed it to the pickup
	# with no drop name, and an empty name means "take the nearest drop", so a
	# stale handle answered success while taking nothing -- or a neighbour.
	var guard := str(_gls.create_drop(Vector3(0, 0, 2), [_mk_item("item_guard_probe")], {"source": "enemy"}))
	var wrong_entry := {
		"id": "world:loot_verb_hero",
		"path": "world/loot:loot_verb_hero",
		"kind": "loot",
		"action": "Loot 1 item",
		"target_action": "loot",
		"disabled": false,
	}
	var wrong_ok: bool = _a11y._activate_world(wrong_entry, _hero)
	print("  loot act with the body's entity id -> %s" % str(wrong_ok))
	_ok("a loot act naming a non-drop id refuses", not wrong_ok)
	_ok("a refused loot act takes no drop (negative control)",
		not _gls.get_drop(guard).is_empty())
	_ok("a refused loot act adds nothing to the bag",
		not _bag_ids("loot_verb_hero").has("item_guard_probe"))
	_gls._remove_drop(guard, "test_cleanup")

	# The same shape on a body that ALSO carries the player's own loot door. The
	# door answers nothing, so the act must ask the registry, not the caller.
	# Two cases: an id from another namespace, and a live drop the body cannot
	# take (no bag registered under this id).
	var idle = IdlePickupBody.new()
	idle.entity_id = "loot_idle_body"
	idle.display_name = "IdleBody"
	root.add_child(idle)
	idle.global_position = Vector3(0, 0, 0)
	await process_frame
	var live_drop := str(_gls.create_drop(Vector3(0, 0, 2), [_mk_item("item_idle_probe")], {"source": "enemy"}))
	var idle_wrong := {
		"id": "world:loot_idle_body",
		"path": "world/loot:loot_idle_body",
		"kind": "loot",
		"action": "Loot 1 item",
		"target_action": "loot",
		"disabled": false,
	}
	_ok("a body with its own loot door still refuses a non-drop id",
		not bool(_a11y._activate_world(idle_wrong, idle)))
	var idle_live := idle_wrong.duplicate(true)
	idle_live["id"] = "world:%s" % live_drop
	idle_live["path"] = "world/loot:%s" % live_drop
	_ok("a loot that did not happen is not reported as success",
		not bool(_a11y._activate_world(idle_live, idle)))
	_ok("the drop the body could not take is still on the ground",
		not _gls.get_drop(live_drop).is_empty())
	_gls._remove_drop(live_drop, "test_cleanup")

	# --- 7. a despawned drop has no row ------------------------------------
	_gls._remove_drop(_far_id, "test")
	await process_frame
	_ok("a despawned drop is gone from the registry", _gls.get_drop(_far_id).is_empty())
	_ok("a despawned drop has no row in the next snapshot",
		_row_for(_hero, _far_id).is_empty())
	var far_act: Dictionary = _driver.act("world:%s" % _far_id, {})
	_ok("acting on the despawned drop refuses and takes nothing",
		not bool(far_act.get("ok", true)), str(far_act))

	_finish()


func _finish() -> void:
	print("LootVerbHandle tests: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
