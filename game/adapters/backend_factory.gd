extends Node

# BackendFactory -- wires concrete adapters into the registry
# based on env-driven backend selection.
#
# Called once at boot by AdapterRegistry or by the game's main
# scene. Reads:
#   STORAGE_BACKEND = "memory" | "postgres"   (default: memory)
#   CACHE_BACKEND   = "memory" | "redis"     (default: memory)
#   PG_BRIDGE_URL   = http://pg-bridge:8080
#   REDIS_BRIDGE_URL = http://redis-bridge:8080
#
# Until the pg-bridge / redis-bridge sidecars exist, only the
# memory backends will successfully connect. The Postgres and
# Redis adapters are real and complete -- they just need a
# running sidecar to talk to.
#
# Manifest: which store names get registered and with what
# backing service. Add new entries here when wiring a new store.
#
# See prd-db.md sec.5, sec.8.


# Concrete adapter impls. Each subclass uses
# `extends "res://adapters/.../base.gd"` (string-path extends), which
# loads the base at parse time and registers its class_name globally.
# The bare PersistenceStore.new() / CacheStore.new() / MemoryStore.new()
# calls and type annotations below resolve against those globals.
const MemoryStore = preload("res://adapters/memory_layer/memory_store.gd")
const PersistenceStore = preload("res://adapters/persistence/persistence_store.gd")
const CacheStore = preload("res://adapters/cache/cache_store.gd")

const MemoryCacheStore = preload("res://adapters/cache/memory_cache_store.gd")
const MigrationRunner = preload("res://adapters/migrations/migration_runner.gd")

const MemoryPersistenceStore = preload("res://adapters/persistence/memory_persistence_store.gd")
# PostgresStore and RedisStore are server-only backends: loaded on demand
# when that backend is selected (T097), not with every client boot.
## KV view helpers. Their static registry hook must be pointed at the
## AdapterRegistry at boot, or every DictStore/CacheWrapper falls through
## to a process-local memory fallback (see boot_defaults).
const DictStore = preload("res://adapters/persistence/dict_store.gd")
const CacheWrapper = preload("res://adapters/cache/cache_wrapper.gd")
## The reload-durable store (R48): memory semantics + a user:// JSON
## snapshot on every write. Web builds: user:// is IndexedDB, so the
## snapshot survives a page reload. Registered ONLY for the store
## names a browser guest needs to come back with (identity, chars,
## wallets, settings) -- heavy session stores stay on plain memory.
const DurableStore = preload("res://adapters/persistence/durable_store.gd")
## The store names that must survive a browser reload. Everything
## else in the manifest registers the chosen backend unchanged.
const DURABLE_STORES := [
	"accounts", "characters", "inventories", "vaults",
	"player_settings", "sessions", "durable_mounts",
	# T0G06V-SYN-2MJ1T: a player's bag and vault are the two rows a client close
	# erases first, and both services still built an UNNAMED DictStore -- so
	# "inventories" and "vaults" were declared here with no consumer at all (the
	# round-4 pin list). Both services now name their store. The old
	# "equipment" name is retired: equipment is a FIELD of the inventory row
	# (InventoryComponent.to_dict writes "equipment"), so a separate store could
	# only ever hold a second copy of it.
	# Round 115: a picked title colour is a player setting by any other name.
	# It was saved through the "default" store, which is plain memory on a
	# memory backend -- so the colour was gone on the next launch (measured: the
	# pane read its default ink after a restart of the same offline character).
	"player_titles",
	# T116-SYN-KPH7M: guild rows (roster, ranks, bank, settings, invites,
	# applications, audit) live in the named "guilds" store so a browser or
	# player-session restart snapshots them; "default" was plain memory there.
	"guilds",
	# T159-SYN-N168D: player mail and housing deeds are player-owned rows. Both
	# wrote through the unnamed "default" store -- plain memory on the memory
	# backend -- so a mailbox and a deed died with the client process while
	# their in-process "restart" receipts passed. Measured across two
	# processes: "default" reads back null, a named durable store reads back.
	"mail",
	"housing",
	# T0G0F9-SYN-GKV0M: the player's PROGRESS ledger. Quest progress,
	# achievements, discovered waypoints, learned skills and reputation were all
	# read and written through the unnamed "default" store -- plain memory on the
	# memory backend -- while the manifest already named a store for each one
	# (four of them were declared-but-unconsumed names). Every one of these rows
	# is something a player would notice losing, so each service now declares its
	# own STORE_NAME and reaches it through ONE _store().
	"player_quests",
	"player_achievements",
	"player_waypoints",
	"player_skills",
	"factions",
	# T0G0F9-SYN-GKV0M, second half: the same defect in the death, vendor, chat
	# and transfer ledgers. A karma count, a once-claimed vendor row, an ignore
	# list and the per-account transfer limits are all rows a player (or an
	# exploit) notices on the other side of a restart; every one of these names
	# was already in the manifest with no consumer.
	"respawn_points",
	"death_log",
	"trade_history",
	"transfers",
	# The sky and the Chronicle: the two rows this lane is named for.
	"chronicle",
	"sky_signs",
	# T167-SYN-12TKW: the ECONOMIC rows a player owns. An open checkout, a
	# completed trade and a guild's land claim are records of what the player
	# (or their guild) already did -- the client is their owner, so a snapshot
	# is the right home. "trade_history" was ALREADY named here (the manifest
	# listed TradeService as a consumer) while every write went through
	# "default"; the other two are new names for rows that had none.
	"premium_orders",
	"territories",
	# T162-SYN-8KHHK: a ban is the one row that MUST outlive the process.
	# Bans rode the unnamed "default" store (plain memory on a memory
	# backend) while AnticheatService kept a second, KV-shaped book; a
	# restart forgot both. One ledger, named, durable.
	"bans",
	# T172-SYN-G1C90: the moderation ledger. AutoResponse wrote its exploit
	# counts through the UNNAMED store, so a confirmed cheat left no row that
	# survived the process -- the same shape as the title colour and the deed.
	"auto_responses",
	# T177-SYN-F7N1Y: an escrow trade holds BOTH players' goods until both
	# confirm, so the row is the record of who is owed what -- a trade that died
	# with the process would strand two deposits.
	"parcel_trades",
]

# Store name -> which service consumes it. Just a comment map for now;
# the real wiring happens when each service calls AdapterRegistry at runtime.
const STORE_MANIFEST := {
	# Persistence stores (durable)
	"accounts": "AccountService, LoginService",
	"sessions": "LoginService",
	"characters": "PlayerManager, character_select, lobby",
	"inventories": "InventoryService, SlotService",
	"vaults": "VaultService, SlotService",
	"guilds": "GuildService",
	"guild_roster": "GuildService",
	"friends": "FriendsService",
	"blocks": "FriendsService",
	"parties": "PartyService",
	"loot_history": "LootService",
	"loot_tables": "LootService",
	"chat_log": "ChatService",
	"votes": "CommunityGovernance",
	"proposals": "CommunityGovernance",
	"player_quests": "QuestService",
	"chronicle": "ActsService",
	"sky_signs": "SignService",
	"factions": "FactionManager",
	"player_waypoints": "WaypointService",
	"zones": "ZoneManager",
	"spawn_definitions": "SpawnService",
	"trade_history": "TradeService, VendorService",
	"premium_orders": "PremiumShopService",
	"territories": "TerritoryService",
	"crafting_recipes": "BlacksmithService",
	"skills": "SkillAcademyService",
	"player_skills": "SkillAcademyService",
	"achievements": "AchievementService",
	"player_achievements": "AchievementService",
	"titles": "TitleService",
	"player_titles": "TitleService",
	"mail": "MailService",
	"housing": "HousingService",
	"bans": "SecurityService",
	"mutes": "SecurityService",
	"security_log": "SecurityService",
	"anticheat_events": "AntiCheatService",
	"auto_responses": "AutoResponseService",
    "parcel_trades": "ParcelTradeService (the escrow row: who is owed what)",
	"transfers": "SameAccountTransferService",
	"respawn_points": "RespawnService",
	"death_log": "DeathFeatures",
	"fairness_metrics": "FairnessService",
	"entities": "EntityService",
	"world_state": "WorldService",
	"world_events": "WorldService",
	"world_event_instances": "WorldService",
	"shards": "ShardManager",
	"servers": "ServerManager",
	"game_data": "DataService (templates)",
	# Dormant QoS label. Live bout queues are session-only in
	# LobbyService; this is not a queue store.
	"matchmaking_queue": "MatchmakingQoS",
	"dialogues": "DialogService",
	"player_settings": "PlayerConfig",
	"durable_mounts": "RideService owned-mount ledger (R48: survives the web reload)",
	"npc_offerings": "VendorService",
	"container_configs": "SlotService",
	"target_schemas": "TargetingManager",
	"species": "DataService",
	# Cache stores (ephemeral, TTL)
	"online_status": "FriendsService, ShardManager",
	"rate_limits": "LoginService, QoSService",
	"cooldowns": "CooldownService",
	"session_cache": "LoginService",
	"item_cache": "InventoryService",
	"guild_cache": "GuildService",
	"zone_cache": "ZoneManager",
	"event_subscriptions": "EventHub",
	# Memory stores (process-local, no cross-process)
	"active_loot": "LootService",
	"active_follows": "FollowService",
	"active_wars": "FactionManager",
	"active_revives": "RespawnService",
	"active_waypoints": "WaypointService",
	"active_trades": "TradeService",
	"active_locks": "PlayerLockService",
	"active_dialogue": "DialogService",
	"anti_cheat_profiles": "AntiCheatService",
}


func _ready() -> void:
	boot_defaults()


# Look up the AdapterRegistry autoload by path. We don't use the bare
# `AdapterRegistry` identifier so the file parses cleanly in --script
# mode (where autoloads are not pre-loaded). At runtime the autoload
# is mounted at /root/AdapterRegistry by project.godot.
func _registry() -> Node:
	if get_tree() == null:
		return null
	return get_tree().root.get_node_or_null("AdapterRegistry")


# Same indirection pattern for GameLog. Bare-identifier autoload
# references fail to compile when the script is load()ed in --script
# mode (no autoload registration), so fall back to a silent no-op.
func _log_info(msg: String) -> void:
	var gl = get_tree().root.get_node_or_null("GameLog") if get_tree() else null
	if gl and gl.has_method("info"):
		gl.info(msg)
	else:
		print("[INFO] %s" % msg)


# Wire up the default set of stores. Services that need their
# own store (e.g. login_rate_limit) can call register_cache()
# directly with a MemoryCacheStore.
func boot_defaults() -> void:
	var storage_backend := OS.get_environment("STORAGE_BACKEND")
	if storage_backend == "":
		storage_backend = "memory"

	var snapshot_root := OS.get_environment("SYN_SNAPSHOT_ROOT")
	var cache_backend := OS.get_environment("CACHE_BACKEND")
	if cache_backend == "":
		cache_backend = "memory"

	# Persistence stores
	var persistence_store = _make_persistence(storage_backend)
	if persistence_store == null:
		push_error("BackendFactory: STORAGE_BACKEND=%s not supported, falling back to memory" % storage_backend)
		persistence_store = _make_persistence("memory")

	var reg := _registry()
	if reg == null:
		push_error("BackendFactory: AdapterRegistry autoload not found")
		return

	# Point the static KV views at this registry. Without this, DictStore and
	# CacheWrapper never resolve a store and silently fall back to per-process
	# memory -- which breaks every shared-state consumer (shard/coordinator
	# registries) the moment more than one process is running.
	DictStore.set_adapter_registry(reg)
	CacheWrapper.set_adapter_registry(reg)

	# Register all persistence store names with the same backing.
	for store_name in STORE_MANIFEST:
		# Skip cache-only and memory-only entries.
		if _is_cache_only(store_name) or _is_memory_only(store_name):
			continue
		# Reload-durable names get the snapshotting store regardless of
		# the chosen backend (web memory backend is the whole point; a
		# Postgres deployment has a real DB and does not need it).
		if storage_backend == "memory" and DURABLE_STORES.has(store_name):
			var durable: PersistenceStore = DurableStore.new()
			var durable_cfg: Dictionary = {"store_name": store_name}
			# T159-SYN-N168D: a test receipt that restarts the process needs its
			# own snapshot directory, or one run's ledger leaks into the next
			# (the same reason snapshots are off for a --script run).
			if snapshot_root != "":
				durable_cfg["snapshot_root"] = snapshot_root
			if durable.open(durable_cfg) == 0:
				reg.register_persistence(store_name, durable)
				continue
		reg.register_persistence(store_name, persistence_store)

	# "default" is the store name DictStore uses when a caller does not
	# name its own. It is not in STORE_MANIFEST, so without this leg every
	# DictStore fell through to a process-local memory fallback -- shard and
	# coordinator registries stayed per-process even under postgres. Register
	# it with the chosen backend so a shard mesh shares one store.
	reg.register_persistence("default", persistence_store)

	# Run schema migrations against the persistence backend (blocking
	# at boot per prd-db.md sec.9.2). Memory backend: migrations are
	# applied in-memory (harmless, and lets dev boot exercise the runner).
	# Postgres backend: creates tables in the real DB.
	var runner := MigrationRunner.new()
	var mig_rc := runner.run(persistence_store, null)
	if mig_rc != 0:
		push_error("BackendFactory: migration runner failed (rc=%d)" % mig_rc)

	# Cache stores
	var cache_store = _make_cache(cache_backend)
	if cache_store == null:
		push_error("BackendFactory: CACHE_BACKEND=%s not supported, falling back to memory" % cache_backend)
		cache_store = _make_cache("memory")

	for store_name in STORE_MANIFEST:
		if not _is_cache_only(store_name):
			continue
		reg.register_cache(store_name, cache_store)

	# Memory stores -- always in-memory, no backend choice.
	for store_name in STORE_MANIFEST:
		if not _is_memory_only(store_name):
			continue
		var mem := MemoryStore.new()
		reg.register_memory(store_name, mem)

	_log_info("BackendFactory: persistence=%s cache=%s" % [storage_backend, cache_backend])


func _make_persistence(backend: String) -> PersistenceStore:
	match backend:
		"memory":
			var s: MemoryPersistenceStore = MemoryPersistenceStore.new()
			s.open({})
			return s
		"postgres":
			var pg_script: Script = load("res://adapters/persistence/postgres_store.gd")
			if pg_script == null:
				return null
			var s: PersistenceStore = pg_script.new()
			var url := OS.get_environment("PG_BRIDGE_URL")
			if url == "":
				url = "http://localhost:8080"
			var rc: int = s.open({"bridge_url": url})
			if rc != 0:
				return null
			return s
	return null


func _make_cache(backend: String) -> CacheStore:
	match backend:
		"memory":
			var s: MemoryCacheStore = MemoryCacheStore.new()
			s.open({})
			return s
		"redis":
			var redis_script: Script = load("res://adapters/cache/redis_store.gd")
			if redis_script == null:
				return null
			var s: CacheStore = redis_script.new()
			var url := OS.get_environment("REDIS_BRIDGE_URL")
			if url == "":
				url = "http://localhost:8081"
			var rc: int = s.open({"bridge_url": url})
			if rc != 0:
				return null
			return s
	return null


func _is_cache_only(name: String) -> bool:
	return name in [
		"online_status", "rate_limits", "cooldowns", "session_cache",
		"item_cache", "guild_cache", "zone_cache", "event_subscriptions",
	]


func _is_memory_only(name: String) -> bool:
	return name in [
		"active_loot", "active_follows", "active_wars", "active_revives",
		"active_waypoints", "active_trades", "active_locks", "active_dialogue",
		"anti_cheat_profiles",
	]
