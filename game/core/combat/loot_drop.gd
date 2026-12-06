## LootDrop -- the ONE body-to-ground roll.
##
## `Enemy._on_died` and any boss `SpawnService.spawn_boss` creates both come
## through here. That second caller is the reason this file exists: `spawn_boss`
## builds a base `Entity` (not an `Enemy`), so an instance or world boss had NO
## drop path at all -- two full vault runs left zero ground drops, and the
## vault's authored `deposit` (loot_table_id) was read by nobody. Rather than
## give bosses second implementation of the roll, the roll moved here and the
## Enemy path delegates to it.
##
## What it guarantees: the table is read from the body's own template (node id
## wins, then `enemy_data.loot_table_id`), the event drop multiplier is applied
## once, an empty roll creates no drop, and the credited hand rides along so
## party rules can route the drop.
extends RefCounted


static func _root() -> Node:
	var ml := Engine.get_main_loop()
	if ml is SceneTree:
		return (ml as SceneTree).root
	return null


static func _svc(service_name: String) -> Node:
	var r := _root()
	if r == null:
		return null
	return r.get_node_or_null(service_name)


## Node-level id wins; then the template, so a scene-placed body whose spawn
## path set only `enemy_data` still rolls its authored table.
static func table_id_for(body) -> String:
	if body == null:
		return ""
	var id := ""
	if "loot_table_id" in body:
		id = str(body.loot_table_id)
	if id == "" and "enemy_data" in body and body.enemy_data != null:
		id = str(body.enemy_data.loot_table_id)
	return id


## Returns {table_id, items, currency, drop_id, reason}; a non-empty reason means
## nothing landed, and it says why (never a silent nothing).
static func roll_and_drop(body, credit_id: String = "") -> Dictionary:
	var out := {"table_id": "", "items": 0, "currency": 0, "drop_id": "", "reason": ""}
	if body == null:
		out["reason"] = "no body to drop for"
		return out
	var table_id := table_id_for(body)
	out["table_id"] = table_id
	if table_id.is_empty():
		out["reason"] = "the body carries no loot_table_id"
		return out
	var table = load("res://data/loot_tables/%s.tres" % table_id)
	if table == null:
		out["reason"] = "loot table '%s' does not resolve" % table_id
		return out

	var gls = _svc("GroundLootService")
	if gls == null:
		out["reason"] = "no GroundLootService"
		return out

	# Global event drop bonus (data/events drop_rate_multiplier): 1.0 with none.
	var drop_mult := 1.0
	var events = _svc("EventService")
	if events != null and events.has_method("drop_multiplier"):
		drop_mult = float(events.drop_multiplier(int(body.level) if "level" in body else 0))
	var result: Dictionary = table.roll_drop(null, drop_mult)
	var rolled_items: Array = result.get("items", [])
	var rolled_currency: Dictionary = result.get("currency", {})
	out["items"] = rolled_items.size()
	out["currency"] = rolled_currency.size()
	for item in rolled_items:
		GameLog.info("  loot: %s x%d" % [item.get("item_id", ""), item.get("quantity", 1)])
	for cid in rolled_currency:
		GameLog.info("  currency: %s %d" % [cid, rolled_currency[cid]])
	# The gate matches create_drop's own emptiness law (items OR currency): a
	# currency-only roll used to be thrown away by a items-only check.
	if rolled_items.is_empty() and rolled_currency.is_empty():
		out["reason"] = "the roll produced nothing (table '%s')" % table_id
		return out

	var drop_pos: Vector3 = body.global_position + Vector3(0.0, -0.5, 0.0)
	var options := {
		"source": "enemy",
		"currency": rolled_currency,
		"despawn_seconds": gls.DEFAULT_DESPAWN_SECONDS,
	}
	var rules = _svc("LootRulesService")
	if rules != null and rules.has_method("build_enemy_drop_options"):
		options = rules.build_enemy_drop_options(credit_id, options)
	out["drop_id"] = str(gls.create_drop(drop_pos, rolled_items, options))
	return out
