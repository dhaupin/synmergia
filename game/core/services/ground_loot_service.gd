## GroundLootService - World-space loot drops with pickup flow.
##
## The single source of truth for items lying on the ground. Every loot
## source funnels through create_drop():
##   - Enemy deaths (Enemy._on_died rolls its LootTable)
##   - Player deaths in PvP zones / duels (DeathFeatures drop rules)
##   - Chests/containers (create_container_drop)
##   - Quest/item rewards (create_reward_drop)
##
## Pickup: an interact action (E / F / gamepad A / the InteractLayer)
## finds the nearest drop in pickup range and moves the Items into the
## player's InventoryComponent (registered with InventoryService).
##
## Preload-only static-ish singleton pattern: registered as an autoload
## AFTER InventoryService/LootService (its _ready only touches EventHub).
extends Node

const GameTier = preload("res://core/schemas/game_tier.gd")

const Item = preload("res://core/schemas/item.gd")
const NotifKind = preload("res://core/notifications/notification_kind.gd").NotifKind

signal drop_spawned(drop_id: String, drop: Dictionary)
signal drop_picked_up(drop_id: String, player, items: Array)
signal drop_despawned(drop_id: String, reason: String)

## The loot wire door: a joined side asks the host instead of moving items
## itself (the drop and the credit belong to the host's world).
const LootIntentGate = preload("res://core/net/loot_intent_gate.gd")

## The pickup refusal vocabulary lives in the gate, so ONE file names every
## code both sides of the wire speak. Never a silent empty array.
const CODE_NO_DROP: String = LootIntentGate.CODE_NO_DROP
const CODE_OUT_OF_RANGE: String = LootIntentGate.CODE_OUT_OF_RANGE
const CODE_NOT_YOURS: String = LootIntentGate.CODE_NOT_YOURS
const CODE_FULL: String = LootIntentGate.CODE_FULL
const CODE_NO_INVENTORY: String = LootIntentGate.CODE_NO_INVENTORY
const CODE_NO_PLAYER: String = LootIntentGate.CODE_NO_PLAYER
const CODE_NO_SERVICE: String = LootIntentGate.CODE_NO_SERVICE

## How long a ground drop persists before despawning (seconds).
const DEFAULT_DESPAWN_SECONDS: float = 120.0
## Physical pickup range from the player.
const PICKUP_RADIUS: float = 2.5
## How far from a player's death spot their dropped items scatter.
const DROP_SCATTER_RADIUS: float = 1.5

## drop_id -> drop Dictionary (see create_drop for shape)
var _drops: Dictionary = {}
var _next_id: int = 1

## Autoload-safe logging: bare GameLog references abort at compile time
## in --script test mode (autoloads are not pre-loaded there).
func _log(level: String, msg: String) -> void:
	var gl := get_node_or_null("/root/GameLog")
	if gl != null and gl.has_method(level):
		gl.call(level, msg)

## Autoload-safe hub emit (same reason as _log): a bare EventHub
## identifier is a parse-time edge, which aborts --script-mode compiles
## of this file and every test that preloads it.
func _hub_emit(signal_name: String, args: Array) -> void:
	var hub := get_node_or_null("/root/EventHub")
	if hub != null and hub.has_signal(signal_name):
		hub.callv("emit_signal", [signal_name] + args)

## Autoload-safe player toast (NotificationService has the same parse-time
## edge as EventHub in --script test mode).
func _notify_player(entity_id: String, kind: int, message: String,
		source: String, dedupe_key: String, data: Dictionary) -> void:
	var ns := get_node_or_null("/root/NotificationService")
	if ns == null or not ns.has_method("notify"):
		return
	ns.notify(kind, message, source, dedupe_key, data, entity_id)

func _ready() -> void:
	# Persistence: drops are session-transient world state. Rehydrating
	# them across a server restart would need snapshot_store; for now
	# they live and die with the process (same tier as enemy AI memory).
	_log("info", "GroundLootService: ready")

## Create a ground drop at a world position.
## items: Array of either Item instances or {item_id, quantity} dicts
## (dicts are resolved through DataService.get_item; unresolvable ids
## are skipped so a bad .tres cannot kill a death drop).
## position: Vector3 world position. options (all optional):
##   despawn_seconds: float  lifetime override (0 = never despawn)
##   owner_id: String        restrict pickup to one player until expiry
##                            fraction owner_lock_fraction (PvP drops)
##   source: String          "enemy"|"pvp_drop"|"duel_drop"|"chest"|"reward"
##   currency: Dictionary    coin id -> amount, carried through pickup
## Returns the drop id ("" when nothing usable was given).
func create_drop(position: Vector3, items: Array, options: Dictionary = {}) -> String:
	var resolved_items: Array = _resolve_items(items)
	if resolved_items.is_empty() and options.get("currency", {}).is_empty():
		return ""

	var drop_id := "drop_%d_%d" % [Time.get_unix_time_from_system(), _next_id]
	_next_id += 1

	# THE DEPOSIT'S FACTS TRAVEL WITH THE DROP. `build_enemy_drop_options` puts
	# `credit_player_id` on the options and `resolve_delegation` reads it off the
	# drop -- but this constructor copied only five keys, so the credit was
	# dropped on the floor and every party rule silently answered "free for all"
	# at the pickup gate. The share fields are the same class of fact: a drop can
	# belong to one member (a round-robin share) and the gate must be able to see
	# whose it is.
	var drop := {
		"id": drop_id,
		"position": position,
		"items": resolved_items,
		"currency": options.get("currency", {}),
		"source": str(options.get("source", "enemy")),
		"owner_id": str(options.get("owner_id", "")),
		"owner_lock_fraction": float(options.get("owner_lock_fraction", 0.0)),
		"credit_player_id": str(options.get("credit_player_id", "")),
		"party_id": str(options.get("party_id", "")),
		"share_for": str(options.get("share_for", "")),
		"share_index": int(options.get("share_index", -1)),
		"spawned_at": Time.get_unix_time_from_system(),
		"despawn_at": _despawn_at(options),
		"node": null,  # visual node, set by the owning scene if it wants one
	}

	_drops[drop_id] = drop
	_hub_emit("ground_loot_spawned", [drop_id, position, resolved_items])
	drop_spawned.emit(drop_id, drop)
	_attach_visual(drop_id, drop)
	_log("info", "GroundLootService: %s drop '%s' (%d items) at %s" % [
		drop["source"], drop_id, resolved_items.size(), position])
	return drop_id


## Attach the floating 3D drop visual when a live 3D scene is running.
## Skipped in headless/script tests (no current scene to parent to).
func _attach_visual(drop_id: String, drop: Dictionary) -> void:
	var ml := Engine.get_main_loop()
	if ml == null or not (ml is SceneTree):
		return
	var tree := ml as SceneTree
	var scene := tree.current_scene
	if scene == null or not scene.is_inside_tree():
		return
	var visual_script := load("res://ui/components/loot_drop_visual.gd")
	if visual_script == null:
		return
	var visual: Node3D = visual_script.new()
	visual.name = "LootDrop_%s" % drop_id
	var pos: Vector3 = drop["position"]
	visual.position = Vector3(pos.x, pos.y + 0.05, pos.z)
	scene.add_child(visual)
	if visual.has_method("setup"):
		visual.setup(drop)
	drop["node"] = visual

## Convenience: chest/container style drop (fixed contents).
func create_container_drop(container_id: String, position: Vector3, items: Array,
		currency: Dictionary = {}) -> String:
	return create_drop(position, items, {
		"source": "chest",
		"currency": currency,
		"despawn_seconds": DEFAULT_DESPAWN_SECONDS * 3.0,  # chests linger
		"owner_id": container_id,  # informational; chests are public
	})

## Convenience: quest/achievement reward bundles. These never despawn
## until picked up and are always owner-locked.
func create_reward_drop(player_id: String, position: Vector3, items: Array) -> String:
	return create_drop(position, items, {
		"source": "reward",
		"owner_id": player_id,
		"owner_lock_fraction": 1.0,  # only the owner, forever
		"despawn_seconds": 0.0,
	})

## Resolve the items array into real Item instances.
func _resolve_items(items: Array) -> Array:
	var resolved: Array = []
	for entry in items:
		if entry is Item:
			resolved.append(entry)
		elif entry is Dictionary and not entry.is_empty():
			var item_id := str(entry.get("item_id", ""))
			var quantity := int(entry.get("quantity", 1))
			if item_id == "" or quantity <= 0:
				continue
			var item: Item = null
			# Skill books are runtime-generated (no .tres files exist for
			# them): expand book_<skill>_<tier> ids through the academy
			# catalog. Unknown skills degrade to the warn below.
			if item_id.begins_with("book_"):
				item = _expand_skill_book(item_id)
			if item == null:
				# Runtime lookup: a bare DataService identifier aborts
				# --script-mode compiles (parse-time autoload edge).
				var ds := get_node_or_null("/root/DataService")
				if ds != null and ds.has_method("get_item"):
					item = ds.get_item(item_id)
			if item == null:
				_log("warn", "GroundLootService: unknown item id '%s', skipped" % item_id)
				continue
			# Give each drop its own instance so stacking/binding on one
			# player's pickup does not mutate a shared template resource.
			var inst: Item = item.duplicate(true)
			inst.current_stack = quantity
			resolved.append(inst)
	return resolved


## Expand a runtime skill-book id (book_<skill_id>_<tier>) into a
## SkillBook item via the SkillAcademyService catalog. Returns null for
## unknown skills/tiers -- the caller logs the skip.
func _expand_skill_book(item_id: String) -> Item:
	var body := item_id.trim_prefix("book_")
	var tier := "common"
	for t in GameTier.NAMES:
		if body.ends_with("_" + t):
			tier = t
			body = body.trim_suffix("_" + t)
			break
	var academy := get_node_or_null("/root/SkillAcademyService")
	if academy == null or not academy.has_method("create_book"):
		_log("warn", "GroundLootService: SkillAcademyService unavailable, cannot expand %s" % item_id)
		return null
	var book: Item = academy.create_book(body, tier)
	if book == null:
		_log("warn", "GroundLootService: unknown skill book '%s', skipped" % item_id)
		return null
	return book

func _despawn_at(options: Dictionary) -> float:
	var seconds := float(options.get("despawn_seconds", DEFAULT_DESPAWN_SECONDS))
	if seconds <= 0.0:
		return -1.0  # never
	return Time.get_unix_time_from_system() + seconds

## Nearest pickupable drop for a player, or null.
func find_nearest_pickup(player) -> Dictionary:
	var best: Dictionary = {}
	var best_dist := PICKUP_RADIUS
	for drop_id in _drops:
		var drop: Dictionary = _drops[drop_id]
		if not _can_pick_up(player, drop):
			continue
		var pos: Vector3 = drop["position"]
		var dist: float = player.global_position.distance_to(pos)
		if dist < best_dist:
			best_dist = dist
			best = drop
	return best

## Ownership/eligibility gate.
func _can_pick_up(player, drop: Dictionary) -> bool:
	var owner_id := str(drop.get("owner_id", ""))
	if owner_id == "":
		return true
	# Rewards: owner only, no expiry.
	if float(drop.get("owner_lock_fraction", 0.0)) >= 1.0:
		return _player_id_of(player) == owner_id
	# PvP drops: owner has first claim until a fraction of the lifetime
	# has passed; after that it is public (classic loot-window rule).
	var age := float(Time.get_unix_time_from_system() - int(drop.get("spawned_at", 0)))
	var lifetime := float(drop.get("despawn_at", 0)) - float(drop.get("spawned_at", 0))
	if lifetime <= 0.0:
		lifetime = DEFAULT_DESPAWN_SECONDS
	var lock_window := lifetime * float(drop.get("owner_lock_fraction", 0.0))
	if age < lock_window:
		return _player_id_of(player) == owner_id
	return true

func _player_id_of(player) -> String:
	if player == null:
		return ""
	if "entity_id" in player and str(player.entity_id) != "":
		return str(player.entity_id)
	if "player_id" in player:
		return str(player.player_id)
	return ""

## The NAMED pickup door: every gate answers with a code, so the host's loot
## resolver can put a refusal on the wire instead of an empty array. Returns
## {ok, picked, items, code, reason, drop_id}: `picked` holds the Item
## instances that landed, `items` their {item_id, quantity} rows.
func pickup_for(player, drop_id: String = "") -> Dictionary:
	if player == null or not is_instance_valid(player):
		return _pickup_refusal(CODE_NO_PLAYER, "no live body carries the pickup", drop_id)

	var drop: Dictionary = {}
	if drop_id != "":
		drop = _drops.get(drop_id, {})
	else:
		drop = find_nearest_pickup(player)
	var drop_ident := str(drop.get("id", drop_id))
	if drop.is_empty():
		return _pickup_refusal(CODE_NO_DROP,
			"no drop '%s' is on the ground (taken, expired, or never made)" % drop_id, drop_ident)

	var player_id := _player_id_of(player)
	if player_id == "":
		_log("warn", "GroundLootService: pickup blocked, no player id")
		return _pickup_refusal(CODE_NO_PLAYER, "the body carries no player id", drop_ident)

	# Range check (specific-id pickup still requires being in range).
	if not "global_position" in player:
		return _pickup_refusal(CODE_NO_PLAYER, "the body has no world position", drop_ident)
	var pos: Vector3 = drop["position"]
	var dist: float = player.global_position.distance_to(pos)
	if dist > PICKUP_RADIUS:
		return _pickup_refusal(CODE_OUT_OF_RANGE,
			"the drop is %.2f m away (reach %.2f m)" % [dist, PICKUP_RADIUS], drop_ident)

	if not _can_pick_up(player, drop):
		# Toast: item belongs to someone else's loot window.
		_notify_player(player_id, NotifKind.ITEM_TRANSFERRED,
			"This loot belongs to someone else for now.",
			"GroundLootService",
			"loot_lock:%s:%s" % [player_id, drop_ident],
			{"drop_id": drop_ident})
		return _pickup_refusal(CODE_NOT_YOURS,
			"another hand owns the drop's window", drop_ident)

	# Delegation gate (LootRulesService): party rules, smart class
	# routing, guild locks, karma gates. "" = candidate may loot;
	# otherwise the drop is reserved for another player. Lazy /root
	# resolution: LootRulesService is registered after this service, and
	# a bare forward identifier would poison script-mode compilation.
	var loot_rules = get_node_or_null(NodePath("/root/LootRulesService"))
	if loot_rules != null and loot_rules.has_method("resolve_delegation"):
		var reserved_for := str(loot_rules.resolve_delegation(drop, player_id))
		if reserved_for != "" and reserved_for != "?":
				var why := ""
				if loot_rules.has_method("describe_reservation"):
					why = str(loot_rules.describe_reservation(drop))
				_notify_player(player_id, NotifKind.ITEM_TRANSFERRED,
					"This loot is not yours%s." % (" %s" % why if why != "" else ""),
					"GroundLootService",
					"delegated:%s:%s" % [player_id, drop_ident],
					{"drop_id": drop_ident})
				return _pickup_refusal(CODE_NOT_YOURS,
					why if why != "" else "the drop is reserved for another hand", drop_ident)

	# Route items through InventoryService so persistence, the
	# InventoryComponent signal chain, and full-bag handling all fire.
	# Runtime lookup (parse-time autoload edge in --script mode).
	var inventory: Node = null
	var inv_svc := get_node_or_null("/root/InventoryService")
	if inv_svc != null and inv_svc.has_method("get_inventory"):
		inventory = inv_svc.get_inventory(player_id)
	if inventory == null:
		_log("warn", "GroundLootService: no inventory for %s" % player_id)
		return _pickup_refusal(CODE_NO_INVENTORY,
			"no inventory is registered for '%s'" % player_id, drop_ident)

	var picked: Array = []
	var failed: Array = []
	for item in drop["items"]:
		if inventory.has_method("add_item") and inventory.add_item(item):
			picked.append(item)
		else:
			failed.append(item)

	# Currency: gold rides the player's add_gold door; every other currency
	# (elite Conduit Shards, scrip, sigils) lands in the ONE ledger
	# (InventoryComponent.add_currency). Each coin is consumed the moment it is
	# paid -- even when items remain (bag full) -- so a re-press of E cannot
	# collect the same coin twice.
	var currency: Dictionary = drop.get("currency", {})
	if not currency.is_empty():
		var gold_total: int = 0
		var can_gold: bool = "add_gold" in player and player.has_method("add_gold")
		var remaining: Dictionary = {}
		for coin_id in currency:
			var amount: int = int(currency[coin_id])
			if amount <= 0:
				continue
			var cid := str(coin_id)
			if cid == "" or cid == "gold" or cid == "currency_gold":
				if can_gold:
					gold_total += amount
				else:
					remaining[cid] = int(remaining.get(cid, 0)) + amount
			elif inventory.has_method("add_currency") and inventory.add_currency(cid, amount):
				pass
			else:
				remaining[cid] = int(remaining.get(cid, 0)) + amount
		if gold_total > 0:
			player.add_gold(gold_total)
		drop["currency"] = remaining
		_refresh_visual(drop)

	if picked.is_empty():
		if not failed.is_empty():
			_notify_player(player_id, NotifKind.ITEM_FULL,
				"Your bags are full.",
				"GroundLootService",
				"bags_full:%s" % player_id,
				{})
			return _pickup_refusal(CODE_FULL,
				"the bags cannot take the drop's items", drop_ident)
		if not drop.get("currency", {}).is_empty():
			return _pickup_refusal(CODE_FULL, "the purse refused part of the drop's currency", drop_ident)
		# Currency-only drop: the coins were paid above and the drop is now
		# empty, so consume it. Returning without removing it let the player
		# re-press E and farm the same gold forever -- an infinite-gold exploit
		# the moment a currency-only roll (which the shipped wolf table
		# produces on ~half of kills) reaches the ground.
		var coin_id_removed := str(drop["id"])
		_remove_drop(coin_id_removed, "picked_up")
		_hub_emit("ground_loot_picked_up", [player, coin_id_removed, []])
		drop_picked_up.emit(coin_id_removed, player, [])
		_log("info", "GroundLootService: %s picked up currency from %s" % [player_id, coin_id_removed])
		return {"ok": true, "picked": [], "items": [], "code": "",
			"reason": "currency only", "drop_id": coin_id_removed}

	# Partial pickup keeps the remainder on the ground.
	var final_drop_id := str(drop["id"])
	if not failed.is_empty():
		drop["items"] = failed
		_refresh_visual(drop)
	else:
		_remove_drop(final_drop_id, "picked_up")

	_hub_emit("ground_loot_picked_up", [player, final_drop_id, picked])
	drop_picked_up.emit(final_drop_id, player, picked)
	_log("info", "GroundLootService: %s picked up %d item(s) from %s" % [
		player_id, picked.size(), str(drop.get("source", "drop"))])
	return {"ok": true, "picked": picked, "items": _serialize_picked(picked),
		"code": "", "reason": "", "drop_id": final_drop_id}


func _pickup_refusal(code: String, reason: String, drop_id: String) -> Dictionary:
	return {"ok": false, "picked": [], "items": [], "code": code,
		"reason": reason, "drop_id": drop_id}


## The wire carries ids and quantities, never Item instances.
static func _serialize_picked(picked: Array) -> Array:
	var out: Array = []
	for item in picked:
		out.append({"item_id": str(item.id), "quantity": int(item.current_stack)})
	return out


## The NAMED pickup door the world controller calls when a player chooses a
## drop on purpose (an action-menu row, an agent's loot verb). The controller
## already asked for `pickup_target(id, body)`; without this method Godot
## answered "nonexistent function" and the caller fell back to `try_pickup`,
## which takes the NEAREST drop -- so choosing one pile took another.
## Returns the Item instances that landed (empty on any refusal).
func pickup_target(drop_id: String, player) -> Array:
	if drop_id == "":
		return []
	return pickup_for(player, drop_id).get("picked", [])


## Keep the floating world label true after the registry changed: a partial
## pickup left the taken item's name on the label, so the ground said the pile
## still held what the bag had just swallowed.
func _refresh_visual(drop: Dictionary) -> void:
	var node = drop.get("node", null)
	if node == null or not is_instance_valid(node):
		return
	if node.has_method("setup"):
		node.setup(drop)


## Attempt pickup of the nearest (or a specific) drop. Returns the
## items that actually landed in the inventory (empty on failure).
##
## A JOINED side moves NOTHING locally: the drop and the credit are the host's,
## so the call asks the host through `LootIntentGate` and the verdict arrives on
## the session. Offline and hosting keep the local door unchanged.
func try_pickup(player, drop_id: String = "") -> Array:
	if LootIntentGate.is_joined():
		var target_id := drop_id
		if target_id == "" and player != null and is_instance_valid(player) \
				and "global_position" in player:
			var near: Dictionary = find_nearest_pickup(player)
			target_id = str(near.get("id", ""))
		if target_id == "":
			return []
		LootIntentGate.request_pickup(target_id)
		return []
	return pickup_for(player, drop_id).get("picked", [])

func _remove_drop(drop_id: String, reason: String) -> void:
	var drop: Dictionary = _drops.get(drop_id, {})
	if drop.is_empty():
		return
	var node = drop.get("node", null)
	if node != null and is_instance_valid(node):
		node.queue_free()
	_drops.erase(drop_id)
	_hub_emit("ground_loot_despawned", [drop_id, reason])
	drop_despawned.emit(drop_id, reason)

## Expire old drops.
func _process(_delta: float) -> void:
	var now := Time.get_unix_time_from_system()
	var expired: Array = []
	for drop_id in _drops:
		var despawn_at: float = float(_drops[drop_id].get("despawn_at", -1.0))
		if despawn_at > 0.0 and now > despawn_at:
			expired.append(drop_id)
	for drop_id in expired:
		_announce_expiry(drop_id)
		_remove_drop(drop_id, "expired")


## A drop that vanishes under a player's feet must say so. Only a body close
## enough to have been picking it up hears it -- a pile expiring across the
## map is not news, and a toast per drop would be noise.
func _announce_expiry(drop_id: String) -> void:
	var drop: Dictionary = _drops.get(drop_id, {})
	if drop.is_empty():
		return
	var pos: Vector3 = drop.get("position", Vector3.ZERO)
	for body in _bodies_near(pos, PICKUP_RADIUS):
		var player_id := _player_id_of(body)
		if player_id == "":
			continue
		_notify_player(player_id, NotifKind.ITEM_REMOVED,
			"The loot on the ground has gone.",
			"GroundLootService",
			"loot_expired:%s:%s" % [player_id, drop_id],
			{"drop_id": drop_id})


## Bodies inside `radius` of a world point. The live roster is the "players"
## group the globe keeps; no group means no one can hear, which is honest.
func _bodies_near(pos: Vector3, radius: float) -> Array:
	var out: Array = []
	var ml := Engine.get_main_loop()
	if not (ml is SceneTree):
		return out
	var tree := ml as SceneTree
	if tree.root == null:
		return out
	for body in tree.get_nodes_in_group("players"):
		if body == null or not is_instance_valid(body) or not ("global_position" in body):
			continue
		if body.global_position.distance_to(pos) <= radius:
			out.append(body)
	return out

func get_drop_count() -> int:
	return _drops.size()

func get_drop(drop_id: String) -> Dictionary:
	return _drops.get(drop_id, {})

## Drops near a world position, for the a11y/agent snapshot. Returns plain
## copies with the stable drop id and position; items are summarized by the
## caller, never mutated here.
func get_drops_in_radius(origin: Vector3, radius: float = 40.0) -> Array:
	var out: Array = []
	for drop_id in _drops:
		var drop: Dictionary = _drops[drop_id]
		var pos: Vector3 = drop.get("position", origin)
		if pos.distance_to(origin) > radius:
			continue
		out.append({
			"id": String(drop_id),
			"position": pos,
			"items": drop.get("items", []),
			"source": String(drop.get("source", "drop")),
		})
	return out

## Debug/admin helper.
func clear_all() -> void:
	var ids := _drops.keys()
	for id in ids:
		_remove_drop(str(id), "cleared")
