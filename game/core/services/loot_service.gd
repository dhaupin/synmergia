## LootService - Loot distribution and management
## Handles loot rolling, party loot sharing, auto-loot, and loot rules
extends Node
# QoSService uses static shim methods (AGENTS.md allowlist); the const is required.
const QoSService = preload("res://core/autoload/qos_service.gd")
const DictStore = preload("res://adapters/persistence/dict_store.gd")

const LootTable = preload("res://core/schemas/loot_table.gd")

## THE world's one reward chain. Every roll that can move a player's purse draws
## a scoped stream from it: the kill-money roll (KillRewards) and every loot
## table (this service, LootDrop). It is a CosmicRng -- the frame's master
## entropy chain -- so a SEEDED run replays exactly and a live run stays
## unpredictable. Measured before this (labs/mvp-status.md): the same slice
## ended on 1173 and then 1425 gold with no code change, because KillRewards
## used the global `randi_range` and each `roll_drop(null)` built its own
## randomized generator.
const CosmicRngScript = preload("res://core/frame/srv/cosmic_rng.gd")
var _reward_rng = null
var _reward_rolls: int = 0

# Active loot rolls (loot_id -> loot data)
var _active_loot: Dictionary = {}

# Player loot assignments (entity_id -> [items])
var _player_loot: Dictionary = {}

# Loot timers
var _loot_timeout_seconds: float = 300.0	# 5 minutes to loot

# Need/Greed rolls (loot_id -> {player_id -> roll})
var _need_greed_rolls: Dictionary = {}
const _kv_prefix := "loot:player:"

# Loot roll types
enum RollType {
				NEED,		 # Will use the item
				GREED,	 # Wants to sell/transmog
				PASS		 # Doesn't want
}

signal loot_dropped(source_id: String, loot_id: String, items: Array, currency: Dictionary)
signal loot_rolled(loot_id: String, player_id: String, roll_type: RollType, roll_value: int)
signal loot_assigned(loot_id: String, player_id: String, items: Array)
signal loot_expired(loot_id: String)
signal loot_picked_up(player_id: String, items: Array)
signal loot_passed(loot_id: String, player_id: String)
signal loot_need_before_greed_started(loot_id: String, eligible_players: Array)
signal loot_distributed(loot_id: String, distributions: Dictionary)

func _ready() -> void:
	_ensure_reward_rng()
	_load_player_loot()
	GameLog.info("LootService: Ready")


## The chain, built on first use: a script-mode LootService is never in a tree,
## so `_ready` may not have run before the first roll.
func _ensure_reward_rng() -> void:
	if _reward_rng == null:
		# A live session keeps real randomness: the chain is stirred at boot.
		_reward_rng = CosmicRngScript.new()


## ONE scoped stream per reward roll. The roll index is part of the scope, so
## two kills never share a sequence (a fixed scope would pay the same gold ten
## times) and the Nth roll of a run is the Nth roll of a replay.
func reward_rng(scope: String = "reward") -> RandomNumberGenerator:
	_ensure_reward_rng()
	_reward_rolls += 1
	return _reward_rng.stream_for("%s/%d" % [scope, _reward_rolls])


## Fix the chain. A test or the vertical slice calls this ONCE at boot, and the
## same seed then pays the same purse twice. A live session never calls it.
func use_deterministic_rewards(seed_value: int = 1) -> void:
	_reward_rng = CosmicRngScript.new(true)
	_reward_rng.stir("reward_seed", seed_value)
	_reward_rolls = 0


## Receipt: how many reward rolls this session has drawn.
func reward_roll_count() -> int:
	return _reward_rolls

## Create loot from enemy death
## The ward gate seam (labs/prd-ward-gate.md): embargoed items never
## materialize as drops, and pending loot dies at pickup. Handles both
## entry shapes ({item_id, quantity} dicts from roll_drop, raw ids).
func _filter_embargoed(items: Array) -> Array:
	if WardGateService == null or items.is_empty():
		return items
	var kept: Array = []
	for it in items:
		var item_id: String = str(it.get("item_id", "")) if it is Dictionary else str(it)
		if WardGateService.allow_drop(item_id):
			kept.append(it)
	return kept

func create_loot(source_id: String, loot_table: LootTable, player_level: int = 1, context: Dictionary = {}) -> String:
	var loot_id := "loot_%s_%d" % [source_id, Time.get_ticks_msec()]

	var result := loot_table.roll_drop(reward_rng("loot/%s" % source_id))
	result["items"] = _filter_embargoed(result["items"])
	var dropped: bool = bool(result["got_any"]) \
		and (not result["items"].is_empty() or not result["currency"].is_empty())

	var loot_data := {
	"id": loot_id,
	"source_id": source_id,
	"table_id": loot_table.id,
	"items": result["items"],
	"currency": result["currency"],
	"has_loot": dropped,
	"auto_loot": loot_table.auto_loot,
	"need_before_greed": loot_table.need_before_greed,
	"created_at": Time.get_unix_time_from_system(),
	"expires_at": Time.get_unix_time_from_system() + _loot_timeout_seconds,
	"eligible_players": [],
	"assigned_to": ""
	}

	_active_loot[loot_id] = loot_data

	if dropped:
		loot_dropped.emit(source_id, loot_id, result["items"], result["currency"])
		GameLog.info("LootService: Created loot %s with %d items" % [loot_id, result["items"].size()])

	return loot_id

## Create loot from container (chest, crate, etc.)
func create_container_loot(container_id: String, items: Array, currency: Dictionary = {},
		auto_loot: bool = false) -> String:
	var loot_id := "loot_%s_%d" % [container_id, Time.get_ticks_msec()]
	items = _filter_embargoed(items)

	var loot_data := {
	"id": loot_id,
	"source_id": container_id,
	"table_id": "",
	"items": items,
	"currency": currency,
	"has_loot": not items.is_empty() or not currency.is_empty(),
	"auto_loot": auto_loot,
	"need_before_greed": false,
	"created_at": Time.get_unix_time_from_system(),
	"expires_at": Time.get_unix_time_from_system() + _loot_timeout_seconds,
	"eligible_players": [],
	"assigned_to": ""
	}

	_active_loot[loot_id] = loot_data

	if loot_data["has_loot"]:
		loot_dropped.emit(container_id, loot_id, items, currency)

	return loot_id

## Set eligible players for loot (for parties)
func set_eligible_players(loot_id: String, player_ids: Array) -> void:
	var loot: Dictionary = _active_loot.get(loot_id)
	if loot:
		loot["eligible_players"] = player_ids
		GameLog.debug("LootService: Set %d eligible players for loot %s" % [player_ids.size(), loot_id])

## Start Need/Greed rolling
func start_need_greed_roll(loot_id: String, initiator_id: String) -> bool:
	var loot: Dictionary = _active_loot.get(loot_id)
	if not loot or loot["assigned_to"] != "":
		return false

	if not loot["need_before_greed"]:
								# Auto-assign to initiator
		return assign_loot(loot_id, initiator_id)

					# Get party members if initiator is in a party
	var party := PartyService.get_player_party(initiator_id)
	if party.is_empty() or not party		.has("id"):
		loot["eligible_players"] = [initiator_id]
		GameLog.debug("LootService: No party found, loot %s eligible for %s only" % [loot_id, initiator_id])
	else:
		loot["eligible_players"] = PartyService.get_party_members(party["id"])
		GameLog.debug("LootService: Party found, loot %s eligible for %d members" % [loot_id, loot["eligible_players"].size()])
	_need_greed_rolls[loot_id] = {}

	loot_need_before_greed_started.emit(loot_id, loot["eligible_players"])
	GameLog.info("LootService: Started NBG for loot %s" % loot_id)

	return true

## Roll for loot (Need/Greed)
func roll_for_loot(loot_id: String, player_id: String, roll_type: RollType, roll_value: int) -> bool:
	# QoS: Rate limit loot rolls
	if not QoSService.rate_limit(player_id, "loot_roll"):
		GameLog.debug("LootService: Rate limited roll for %s" % player_id)
		return false

	if not _active_loot		.has(loot_id):
		return false

	if not _need_greed_rolls		.has(loot_id):
		return false

	var rolls: Dictionary = _need_greed_rolls[loot_id]
	if rolls		.has(player_id):
		return false	# Already rolled

	rolls[player_id] = {"type": roll_type, "value": roll_value, "timestamp": Time.get_unix_time_from_system()}
	_need_greed_rolls[loot_id] = rolls

	loot_rolled.emit(loot_id, player_id, roll_type, roll_value)
	GameLog.debug("LootService: Player %s rolled %s: %d" % [player_id, RollType.keys()[roll_type], roll_value])

			# Check if all eligible have rolled
	var loot: Dictionary = _active_loot[loot_id]
	if rolls.size() >= loot["eligible_players"].size():
		_resolve_need_greed(loot_id)

	return true

## Resolve Need/Greed
func _resolve_need_greed(loot_id: String) -> void:
	var loot: Dictionary = _active_loot.get(loot_id)
	if not loot:
		return

	var rolls: Dictionary = _need_greed_rolls[loot_id]

	var best_roller := ""
	var best_type := RollType.PASS
	var best_value := 0

	for player_id in rolls:
		var roll: Dictionary = rolls[player_id]
		if roll["type"] == RollType.NEED:
			if best_type != RollType.NEED or roll["value"] > best_value:
				best_roller = player_id
				best_type = RollType.NEED
				best_value = roll["value"]
		elif roll["type"] == RollType.GREED:
			if best_type == RollType.PASS or roll["value"] > best_value:
				best_roller = player_id
				best_type = RollType.GREED
				best_value = roll["value"]

	if best_roller != "":
		assign_loot(loot_id, best_roller)

## Assign loot to a player
func assign_loot(loot_id: String, player_id: String) -> bool:
	var loot: Dictionary = _active_loot.get(loot_id)
	if not loot or loot["assigned_to"] != "":
		return false

	loot["assigned_to"] = player_id

	var items: Dictionary = loot["items"]
	var currency: int = loot["currency"]

			# Store for player pickup
	if not _player_loot		.has(player_id):
		_player_loot[player_id] = []

	_player_loot[player_id].append({
	"loot_id": loot_id,
	"items": items,
	"currency": currency,
	"auto_loot": loot["auto_loot"]
	})

	_persist_player_loot(player_id)

	loot_assigned.emit(loot_id, player_id, items)
	GameLog.info("LootService: Assigned loot %s to %s" % [loot_id, player_id])

	return true

## Pick up loot for a player
func pickup_loot(player_id: String, loot_id: String = "") -> Array:
	# QoS: Rate limit loot pickups
	if not QoSService.rate_limit(player_id, "loot_pickup"):
		GameLog.debug("LootService: Rate limited pickup for %s" % player_id)
		return []

	var items_received: Array = []

	if loot_id != "":
		# Pick up specific loot
		var found := false
		for i in range(_player_loot.get(player_id, []).size()):
			var loot: Dictionary = _player_loot[player_id][i]
			if loot["loot_id"] == loot_id:
				items_received = loot["items"]
				_player_loot[player_id].remove_at(i)
				found = true
				break
		if not found:
			return []
	else:
		# Pick up all available loot
		for loot_data in _player_loot.get(player_id, []):
			items_received.append_array(loot_data["items"])
		_player_loot[player_id] = []

	var allowed := _filter_embargoed(items_received)
	if allowed.size() != items_received.size():
		GameLog.warn("LootService: ward gate destroyed %d embargoed item(s) at pickup for %s" % [items_received.size() - allowed.size(), player_id])
	items_received = allowed

	if not items_received.is_empty():
		loot_picked_up.emit(player_id, items_received)
		GameLog.info("LootService: %s picked up %d items" % [player_id, items_received.size()])

	return items_received

func pass_loot(loot_id: String, player_id: String) -> bool:
	if not _active_loot		.has(loot_id):
		return false

	if _need_greed_rolls		.has(loot_id):
		var rolls: Dictionary = _need_greed_rolls[loot_id]
		if not rolls		.has(player_id):
			rolls[player_id] = {"type": RollType.PASS, "value": 0, "timestamp": Time.get_unix_time_from_system()}
			loot_passed.emit(loot_id, player_id)
			return true

	return false

## Get player's pending loot
func get_pending_loot(player_id: String) -> Array:
	return _player_loot.get(player_id, [])

## Get active loot at position
func get_loot_at_position(position: Vector3, radius: float = 5.0) -> Array:
				# This would be implemented with spatial queries
				# For now, return all active loot
	return _active_loot.values()

## Expire old loot
func expire_loot(loot_id: String) -> void:
	if _active_loot		.has(loot_id):
		var loot: Dictionary = _active_loot[loot_id]

								# Clean up assignments
		for player_id in _player_loot:
			var loot_list: Array = _player_loot[player_id]
			for i in range(loot_list.size()):
				if loot_list[i]["loot_id"] == loot_id:
					loot_list.remove_at(i)

		_active_loot.erase(loot_id)
		_need_greed_rolls.erase(loot_id)

		loot_expired.emit(loot_id)
		GameLog.info("LootService: Loot %s expired" % loot_id)

## Check and expire old loot
func _process(delta: float) -> void:
	var now := Time.get_unix_time_from_system()
	var expired: Array = []

	for loot_id in _active_loot:
		var loot: Dictionary = _active_loot[loot_id]
		if now > loot["expires_at"]:
			expired.append(loot_id)

	for loot_id in expired:
		expire_loot(loot_id)

## Distribute loot to party (share_loot)
func distribute_party_loot(party_id: String, loot_id: String, items: Array) -> Dictionary:
	var distributions: Dictionary = {}

					# Get party members from PartyService
	var party_members := PartyService.get_party_members(party_id)
	if party_members.is_empty():
		GameLog.warn("LootService: No party members found for party %s" % party_id)
		return distributions

	GameLog.debug("LootService: Distributing loot to %d party members" % party_members.size())

	loot_distributed.emit(loot_id, distributions)
	return distributions

## Get loot info
func get_loot_info(loot_id: String) -> Dictionary:
	return _active_loot.get(loot_id, {})

## Check if player has pending loot
func has_pending_loot(player_id: String) -> bool:
	return not _player_loot.get(player_id, []).is_empty()

## Abandon loot (player walks away)
func abandon_loot(player_id: String, loot_id: String) -> bool:
	# QoS: Rate limit loot abandonment
	if not QoSService.rate_limit(player_id, "loot_abandon"):
		GameLog.debug("LootService: Rate limited abandon for %s" % player_id)
		return false

	if _player_loot		.has(player_id):
		var loot_list: Array = _player_loot[player_id]
		for i in range(loot_list.size()):
			if loot_list[i]["loot_id"] == loot_id:
				loot_list.remove_at(i)
				GameLog.info("LootService: %s abandoned loot %s" % [player_id, loot_id])
				return true
	return false

## Persistence
func _load_player_loot() -> void:
	var store := DictStore.new()
	_player_loot.clear()
	for key in store.all_keys():
		if key.begins_with("loot:player:"):
			var player_id: String = key.substr(12)
			var data = store.get_value(key)
			if data:
				_player_loot[player_id] = data

func _persist_player_loot(player_id: String) -> void:
	var store := DictStore.new()
	if _player_loot.has(player_id):
		store.set_value("loot:player:" + player_id, _player_loot[player_id])
	else:
		store.erase("loot:player:" + player_id)
