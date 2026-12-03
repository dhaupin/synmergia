## test_a11y_target_despawn - a freed body is not a target (issue #209).
##
## TargetingManager kept an id after its body was freed without a despawn event
## (queue_free, a scene reload, a test that frees its dummy), so
## get_entity_by_id handed the freed instance back. A11yService then ran
## `node == player` / `node is Node3D` / `node.entity_type` on it, and in 4.7.2
## an `is` test on a freed instance RAISES instead of answering false -- two
## SCRIPT ERRORs per stale entity, on every listing pass, inside a suite that
## still exits 0.
##
## Both halves are pinned here: the store drops the id (eagerly on queue_free,
## on the next read for any other free), and the reader skips a freed body
## instead of aborting the whole listing. The asymmetry is the point: a
## targetable with NO body is legitimate (a loot drop carries a position only)
## and must still be offered.
##
## Run: cd game && godot --headless --path . --script res://tests/test_a11y_target_despawn.gd
extends SceneTree

const A11Y_SERVICE := "res://core/services/a11y_service.gd"
const TARGETING_MANAGER := "res://core/targeting/targeting_manager.gd"

var _pass := 0
var _fail := 0


## Stands in for /root/TargetingManager so the reader can be handed a stale
## entry directly: the store's own guards would otherwise prune it first and
## the reader's guard would never be exercised.
class StaleStore extends Node:
	var dead_node = null

	func get_targets_in_radius(_origin: Vector3, _radius: float, _entity_type: int = 0) -> Array:
		return ["stale_1", "loot_1"]

	func get_targetable(entity_id: String) -> Dictionary:
		if entity_id == "stale_1":
			return {"node": dead_node, "schema_id": "enemy", "name": "Ghost", "position": Vector3.ZERO, "entity_type": 2}
		return {"node": null, "schema_id": "loot", "name": "Coin", "position": Vector3(2, 0, 0), "entity_type": 0}

	func get_available_actions_for(_entity_id: String) -> Array:
		return ["inspect"]


func _initialize() -> void:
	await process_frame
	await _run()
	print("a11y_target_despawn: %d passed, %d failed" % [_pass, _fail])
	if _pass == 0:
		print("FAIL: no assertions ran (script did not load or every check was skipped)")
		quit(1)
		return
	quit(0 if _fail == 0 else 1)


func _check(cond: bool, what: String, detail: String = "") -> void:
	var tail := ("  (" + detail + ")") if detail != "" else ""
	if cond:
		_pass += 1
		print("PASS: %s%s" % [what, tail])
	else:
		_fail += 1
		print("FAIL: %s%s" % [what, tail])


func _run() -> void:
	var tm = load(TARGETING_MANAGER).new()
	# Deliberately NOT added to the tree: _ready connects EventHub, which
	# --script mode has no autoload for. Registration and lookup need no tree.

	var live := Node3D.new()
	live.name = "LiveBody"
	root.add_child(live)
	tm.register_targetable("live_1", "enemy", live, "Wolf", Vector3(1, 0, 0), 2)
	_check(tm.get_entity_by_id("live_1") == live, "a live body still resolves")

	# --- store: queue_free (the despawn path) drops the id at the source -----
	var queued := Node3D.new()
	root.add_child(queued)
	tm.register_targetable("queued_1", "enemy", queued, "Wolf", Vector3(2, 0, 0), 2)
	queued.queue_free()
	await process_frame
	await process_frame
	# Every read prunes, so only the raw table can prove the eager drop.
	_check(not tm._targetables.has("queued_1"), "a queued-free body drops its id at the source")

	# --- store: any other free is dropped on the next read -------------------
	# Each read path is checked against its OWN stale id, because the first
	# reader to touch an id already drops it.
	var freed := Node3D.new()
	root.add_child(freed)
	tm.register_targetable("freed_1", "enemy", freed, "Wolf", Vector3(3, 0, 0), 2)
	freed.free()
	_check(not tm.get_targets_in_radius(Vector3.ZERO, 50.0).has("freed_1"), "a freed body is not listed in radius")

	var freed_2 := Node3D.new()
	root.add_child(freed_2)
	tm.register_targetable("freed_2", "enemy", freed_2, "Wolf", Vector3(3, 0, 0), 2)
	freed_2.free()
	_check(tm.get_targetable("freed_2").is_empty(), "a freed body has no targetable data")

	var freed_3 := Node3D.new()
	root.add_child(freed_3)
	tm.register_targetable("freed_3", "enemy", freed_3, "Wolf", Vector3(3, 0, 0), 2)
	freed_3.free()
	_check(typeof(tm.get_entity_by_id("freed_3")) == TYPE_NIL, "a freed body resolves to null, not a freed instance")
	_check(not tm._targetables.has("freed_3"), "and its id is gone")

	# --- store: a bodyless targetable is NOT stale ---------------------------
	tm.register_targetable("loot_1", "loot", null, "Coin", Vector3(4, 0, 0), 0)
	_check(not tm.get_targetable("loot_1").is_empty(), "a bodyless targetable keeps its entry")
	_check(tm.get_targets_in_radius(Vector3.ZERO, 50.0).has("loot_1"), "a bodyless targetable is listed")
	_check(typeof(tm.get_entity_by_id("loot_1")) == TYPE_NIL, "a bodyless targetable has no node to hand back")

	# --- reader: a stale entry must not abort the listing --------------------
	var dead := Node3D.new()
	root.add_child(dead)
	dead.free()
	# The autoload occupies /root/TargetingManager; rename it so the stub can
	# take the name the reader resolves. (Autoloads DO load under --script.)
	var real_tm := root.get_node_or_null("TargetingManager")
	if real_tm != null:
		real_tm.name = "RealTargetingManager"
	var store := StaleStore.new()
	store.name = "TargetingManager"
	store.dead_node = dead
	root.add_child(store)
	_check(root.get_node_or_null("TargetingManager") == store, "the stub answers /root/TargetingManager")

	var svc = load(A11Y_SERVICE).new()
	root.add_child(svc)
	await process_frame
	var entries: Array = []
	var seen := {}
	var player := Node3D.new()
	player.name = "Player"
	root.add_child(player)
	svc._append_targetables(entries, player, null, Vector3.ZERO, seen, 50.0)
	_check(entries.size() == 1, "a freed body does not stop the world listing", str(entries.size()))
	_check(not seen.has("stale_1"), "a freed body is not offered as a target")
	_check(seen.has("loot_1"), "a bodyless targetable is still offered to the reader")
