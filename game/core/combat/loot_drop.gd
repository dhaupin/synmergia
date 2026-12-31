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

const LootTableResolver = preload("res://core/schemas/loot_table_resolver.gd")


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


## True for a body whose template says boss (or that a spawn path flagged).
## The drop seam uses it only to name an empty boss roll as the data bug it is.
static func _is_boss_body(body) -> bool:
	if body == null:
		return false
	if "is_boss" in body and bool(body.is_boss):
		return true
	if "enemy_data" in body and body.enemy_data != null and body.enemy_data.has_method("is_boss_type"):
		return bool(body.enemy_data.is_boss_type())
	return false


## Node-level id wins; then the template, so a scene-placed body whose spawn
## path set only `enemy_data` still rolls its authored table.
## The zone a body stands in for zone-scoped events: an explicit property wins,
## then ZoneManager's tracked roster ("" when the body is untracked).
static func _zone_id_for(body) -> String:
	if body == null:
		return ""
	if "zone_id" in body:
		var direct := str(body.zone_id).strip_edges()
		if direct != "":
			return direct
	var zm = _svc("ZoneManager")
	if zm != null and zm.has_method("get_entity_zone_id") and "entity_id" in body:
		return str(zm.get_entity_zone_id(body))
	return ""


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
	# Zone-scoped events receive the body's zone; an untracked body is "".
	var body_zone_id := _zone_id_for(body)
	var drop_mult := 1.0
	var events = _svc("EventService")
	if events != null and events.has_method("drop_multiplier"):
		drop_mult = float(events.drop_multiplier(int(body.level) if "level" in body else 0, body_zone_id))
	# THE reward stream (LootService owns the chain): a loot roll that seeds
	# itself (`roll_drop(null)`) is why the same slice paid two different
	# purses. One stream per drop, shared by the primary and the secondary
	# table so the pair replays exactly.
	var loot_svc = _svc("LootService")
	var reward_rng = null
	if loot_svc != null and loot_svc.has_method("reward_rng"):
		reward_rng = loot_svc.reward_rng("loot_drop/%s" % table_id)
	var result: Dictionary = table.roll_drop(reward_rng, drop_mult)
	var rolled_items: Array = result.get("items", [])
	var rolled_currency: Dictionary = result.get("currency", {})
	# THE SECONDARY SEAM. Elite and boss templates author a second table
	# (`secondary_loot_table_id`), and until now only `EnemyData.roll_loot()`
	# read it -- a function no live death path calls. So every authored second
	# table in the game paid nothing: `void_lord` (a raid boss) carried
	# `loot_elite_ore` and never rolled it. One rail, both tables: the primary
	# then the secondary, appended and merged like the schema's own seam
	# describes.
	var secondary_id := ""
	if "enemy_data" in body and body.enemy_data != null and "secondary_loot_table_id" in body.enemy_data:
		secondary_id = str(body.enemy_data.secondary_loot_table_id)
	out["secondary_table_id"] = secondary_id
	if not secondary_id.is_empty():
		var seam = LootTableResolver.load_table(secondary_id)
		if seam == null:
			out["reason"] = "secondary loot table '%s' does not resolve" % secondary_id
			return out
		var seam_roll: Dictionary = seam.roll_drop(reward_rng, drop_mult)
		for it in seam_roll.get("items", []):
			rolled_items.append(it)
		var seam_currency: Dictionary = seam_roll.get("currency", {})
		for cid in seam_currency:
			rolled_currency[cid] = int(rolled_currency.get(cid, 0)) + int(seam_currency[cid])
	out["items"] = rolled_items.size()
	out["currency"] = rolled_currency.size()
	for item in rolled_items:
		GameLog.info("  loot: %s x%d" % [item.get("item_id", ""), item.get("quantity", 1)])
	for cid in rolled_currency:
		GameLog.info("  currency: %s %d" % [cid, rolled_currency[cid]])
	# The gate matches create_drop's own emptiness law (items OR currency): a
	# currency-only roll used to be thrown away by a items-only check.
	if rolled_items.is_empty() and rolled_currency.is_empty():
		# A BOSS THAT PAYS NOTHING IS A DATA BUG, NOT BAD LUCK. Its tables are
		# supposed to floor at one thing (`LootTable.guaranteed_floor`), which
		# `test_loot_floors` sweeps for every boss template. Say which it was.
		if _is_boss_body(body):
			out["reason"] = "a boss rolled nothing: its tables ('%s') have no floor, which is a data bug" % table_id
		else:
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
	# THE PARTY SPLIT. One bag for a party kill was one bag for whoever walked
	# over first: a round-robin reservation on a shared pile is not a split. The
	# plan (LootRulesService.party_share_plan) deals the ITEMS across the
	# members present in this room from the party's turn marker, and the
	# currency stays with the killer. A solo kill, a party of one present, or
	# FREE_FOR_ALL plans nothing and lands exactly the bag it always did.
	var zone_id := body_zone_id
	var plan: Dictionary = {}
	if rules != null and rules.has_method("party_share_plan"):
		plan = rules.party_share_plan(credit_id, rolled_items, zone_id)
	out["split_reason"] = str(plan.get("reason", ""))
	var shares: Array = plan.get("shares", [])
	if shares.size() >= 2:
		var drop_ids: Array = []
		var assignment: Array = []
		for i in shares.size():
			var share: Dictionary = shares[i]
			var recipient := str(share.get("recipient", ""))
			var share_items: Array = share.get("items", [])
			var share_options := {
				"source": "enemy",
				"despawn_seconds": gls.DEFAULT_DESPAWN_SECONDS,
				"credit_player_id": recipient,
				"party_id": str(plan.get("party_id", "")),
				"share_for": recipient,
				"share_index": i,
			}
			# The killer keeps the coin, in whichever bag is theirs.
			if recipient == credit_id:
				share_options["currency"] = rolled_currency
			var did := str(gls.create_drop(drop_pos, share_items, share_options))
			if did != "":
				drop_ids.append(did)
			for item in share_items:
				var item_id := str(item.get("item_id", ""))
				var qty := int(item.get("quantity", 1))
				assignment.append({"recipient": recipient, "item_id": item_id, "quantity": qty, "drop_id": did})
				GameLog.info("  share: %s x%d -> %s" % [item_id, qty, recipient])
				if rules.has_method("announce_share"):
					rules.announce_share(credit_id, recipient, item_id, qty)
		# A killer who draws no item share still keeps the coin.
		var killer_share := false
		for share in shares:
			if str(share.get("recipient", "")) == credit_id:
				killer_share = true
		if not killer_share and not rolled_currency.is_empty():
			var coin_options := {
				"source": "enemy",
				"currency": rolled_currency,
				"despawn_seconds": gls.DEFAULT_DESPAWN_SECONDS,
				"credit_player_id": credit_id,
				"party_id": str(plan.get("party_id", "")),
			}
			drop_ids.append(str(gls.create_drop(drop_pos, [], coin_options)))
		out["drop_id"] = str(drop_ids[0]) if not drop_ids.is_empty() else ""
		out["drop_ids"] = drop_ids
		out["assignment"] = assignment
		return out
	out["drop_id"] = str(gls.create_drop(drop_pos, rolled_items, options))
	var single: Array = []
	for item in rolled_items:
		single.append({"recipient": credit_id, "item_id": str(item.get("item_id", "")),
			"quantity": int(item.get("quantity", 1)), "drop_id": out["drop_id"]})
	out["assignment"] = single
	return out
