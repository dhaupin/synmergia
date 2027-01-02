## DataService - Resource discovery and loading
## Scans data/ folder for .tres files and provides access by ID
extends Node


const SkillBook = preload("res://core/schemas/skill_book.gd")
const GameTier = preload("res://core/schemas/game_tier.gd")
const ActProfile = preload("res://core/schemas/act_profile.gd")
const MysteryData = preload("res://core/schemas/mystery_data.gd")
const Item = preload("res://core/schemas/item.gd")
const EnemyData = preload("res://core/schemas/enemy_data.gd")
const ModelData = preload("res://core/schemas/model_data.gd")
const BlackMarketData = preload("res://core/schemas/black_market_data.gd")
const StarterKitData = preload("res://core/schemas/starter_kit_data.gd")
const EquipmentCapacityData = preload("res://core/schemas/equipment_capacity_data.gd")
const EquipmentRuleData = preload("res://core/schemas/equipment_rule_data.gd")
const GateRuleData = preload("res://core/schemas/gate_rule_data.gd")
const AcademyBalanceData = preload("res://core/schemas/academy_balance_data.gd")
const HousingBalanceData = preload("res://core/schemas/housing_balance_data.gd")
const ErrandCatalogData = preload("res://core/schemas/errand_catalog_data.gd")
const MarketBalanceData = preload("res://core/schemas/market_balance_data.gd")
const BoutRewardsData = preload("res://core/schemas/bout_rewards_data.gd")
const BoutRatingData = preload("res://core/schemas/bout_rating_data.gd")
const CombatBalanceData = preload("res://core/schemas/combat_balance_data.gd")
const BlessingBalanceData = preload("res://core/schemas/blessing_balance_data.gd")
const AgentSlotBalanceData = preload("res://core/schemas/agent_slot_balance_data.gd")
const VendorBalanceData = preload("res://core/schemas/vendor_balance_data.gd")
const RepairBalanceData = preload("res://core/schemas/repair_balance_data.gd")
const VaultBalanceData = preload("res://core/schemas/vault_balance_data.gd")
const KillRewardBalanceData = preload("res://core/schemas/kill_reward_balance_data.gd")
const StormBalanceData = preload("res://core/schemas/storm_balance_data.gd")
const ContainerConfigData = preload("res://core/schemas/container_config_data.gd")
const AccountSettingsData = preload("res://core/schemas/account_settings_data.gd")
const CharacterClass = preload("res://core/schemas/character_class.gd")
const Species = preload("res://core/schemas/species.gd")
const Faction = preload("res://core/schemas/faction.gd")
const ZoneData = preload("res://core/schemas/zone_data.gd")
const TerritoryData = preload("res://core/schemas/territory_data.gd")
const EventData = preload("res://core/schemas/event_data.gd")
const FurnishingData = preload("res://core/schemas/furnishing_data.gd")
const NPCData = preload("res://core/schemas/npc_data.gd")
const StatusEffectData = preload("res://core/schemas/status_effect_data.gd")
const QuestData = preload("res://core/schemas/quest_data.gd")
const AchievementData = preload("res://core/schemas/achievement_data.gd")
const GatewayData = preload("res://core/schemas/gateway_data.gd")
const HordeData = preload("res://core/schemas/horde_data.gd")
const Skill = preload("res://core/combat/skill.gd")
var _skills: Dictionary = {}
## The shared-verb FAMILY (skills/general/), kept as its own scan. A skill
## with no required_class is not necessarily a player verb: an enemy skill
## has no class either (a monster is not a class), so "required_class == \"\""
## over the whole skills tree swept 15 monster kits into the starting
## skillbar. The directory is the family; this is that family, read once.
var _general_skills: Dictionary = {}
var _items: Dictionary = {}
## Wings' derived ownership rows, keyed by the record id (see get_glider_item).
var _glider_items: Dictionary = {}

# Item subcategories
var _weapons: Dictionary = {}
var _armors: Dictionary = {}
var _accessories: Dictionary = {}
var _consumables: Dictionary = {}
var _resources: Dictionary = {}
var _misc: Dictionary = {}

var _enemies: Dictionary = {}
var _models: Dictionary = {}
## id -> balance record (data/balance/, per-domain schemas).
var _balance: Dictionary = {}
## The authored gatherable rows (data/balance/harvest_nodes.tres). Published
## here; the WORLD BOOT hands them to HarvestService.install_catalog, the one
## registration door. Empty means the record was missing or malformed, and
## then no site is registered at all (a named warn, never a default).
var _harvest_nodes: Array = []
var _classes: Dictionary = {}
var _species: Dictionary = {}
var _factions: Dictionary = {}
var _zones: Dictionary = {}
var _territories: Dictionary = {}

var _currencies: Dictionary = {}
var _mounts: Dictionary = {}
var _vehicles: Dictionary = {}
var _movement_profiles: Dictionary = {}
var _hitbox_profiles: Dictionary = {}
## id -> LayerProfile (data/physics_layers/, named collision bits).
var _layer_profiles: Dictionary = {}
## id -> CalibrationTier (data/calibration/, the alignment substrate).
var _calibration: Dictionary = {}
var _signs: Dictionary = {}
var _lore_sources: Dictionary = {}
var _notice_boards: Dictionary = {}
var _mail_posts: Dictionary = {}
var _reputation_sources: Dictionary = {}
var _acts: Dictionary = {}
var _roads: Dictionary = {}
var _mysteries: Dictionary = {}
var _events: Dictionary = {}
var _furnishings: Dictionary = {}
## id -> HouseData (data/houses/, the plot STRUCTURE tiers).
var _houses: Dictionary = {}
## id -> QualityProfile (data/quality/, the density band a weak client runs)
var _quality: Dictionary = {}
## Named places (the atlas). Identity only -- travel law lives in
## GatewayData, player pins in WaypointService.
var _landmarks: Dictionary = {}
## id -> WardGateData (data/gates/, the hard gate registry).
var _gates: Dictionary = {}
## id -> GateRuleData (data/security/gates/, the generic second gate).
var _security_gates: Dictionary = {}
var _npcs: Dictionary = {}
var _status_effects: Dictionary = {}
var _quests: Dictionary = {}
var _achievements: Dictionary = {}
var _gateways: Dictionary = {}
var _recipes: Dictionary = {}
var _titles: Dictionary = {}
var _hordes: Dictionary = {}
var _weather_events: Dictionary = {}
var _dialogue_variants: Dictionary = {}
var _spawn_tables: Dictionary = {}
## World content (#192): one authored placement record per world, keyed by the
## world's own WorldData.id. No fallback roster -- see WorldContentData.
var _world_content: Dictionary = {}


var _data_path: String = "res://data/"
var _loaded: bool = false

## Categories load_all_data() loads at boot. The balance records, the container
## catalog, the quality bands and the layer profiles stay eager because their
## loaders push records into static caches other boot code reads at once
## (ScopeBand, NetAuthority, QualityTier, ContainerConfigData, colliders).
## Every other catalog reads on first use (T096): the catalog scans cost
## ~0.55 s cold on a desktop and most of them (quests, achievements, titles,
## status effects, NPCs, furnishings, ...) are not touched by boot.
const BOOT_CATEGORIES: Array = ["balance", "containers", "quality", "layer_profiles"]

## EXPORT-SAFE (S14-web): the exported pack converts .tres to .res +
## .tres.remap sidecars, so a by-extension scan finds NOTHING. ResourceScan
## handles all forms and dedupes them; only the id extraction stays local.
const ResourceScan = preload("res://core/frame/srv/resource_scan.gd")

## The declaration's generated family/category table (from data/relations.json).
## The loader scans declared families and derives every category from this
## table; a family or category that is not declared is refused by warning.
const RelationFamilies = preload("res://core/data/relation_families.gd")

## Categories already loaded (eager or lazy). A second read never rescans.
var _cat_loaded: Dictionary = {}

func _ready() -> void:
	load_all_data()

## Load the boot-critical data from data/. The rest of the catalog loads on
## its first read through `_ensure`; every getter calls it, so a caller never
## sees an empty catalog.
func load_all_data() -> void:
	if _loaded:
		return
	for cat in BOOT_CATEGORIES:
		_ensure([cat])
	_loaded = true
	GameLog.info("DataService: Loaded boot data (%d eager categories; %d lazy categories load on first read)" % [BOOT_CATEGORIES.size(), RelationFamilies.CATEGORIES.size() - BOOT_CATEGORIES.size()])

## Load the first catalog in `cats` that is not loaded yet. One gate for every
## lazy getter: a category scan runs at most once until reset.
func _ensure(cats: Array) -> void:
	for cat in cats:
		if _cat_loaded.has(cat):
			continue
		if not RelationFamilies.CATEGORIES.has(cat):
			GameLog.warn("DataService: unknown lazy category: " + str(cat))
			continue
		_load_category(str(cat))
		_cat_loaded[cat] = true

## One declared category's loader. Every category has a `load_<category>`
## method; items also pull furnishings (item-scripted records merge into
## _items), skills also pull recipes, as before.
func _load_category(cat: String) -> void:
	match cat:
		"items":
			load_items()
			load_furnishings()
			_cat_loaded["furnishings"] = true
		"skills":
			load_skills()
			_cat_loaded["recipes"] = true
		"containers":
			load_containers()
		"quality":
			load_quality()
		_:
			call("load_" + cat)

## True when `key` names a family the .tres declaration knows. Reads the
## generated table, never a local list.
func is_declared_family(key: String) -> bool:
	for row in RelationFamilies.FAMILIES:
		if str(row.get("key", "")) == key:
			return true
	return false

## THE declared-family scan. Every catalog scan goes through here: the family
## key must be declared, and its directory comes from the declaration name.
## `subdir` reads a declared sub-folder inside the family (skills/general).
func _scan_family(key: String, subdir: String = "") -> Dictionary:
	if not is_declared_family(key):
		GameLog.warn("DataService: scanning undeclared data family: " + key)
	var path: String = _data_path + key
	if subdir != "":
		path += "/" + subdir
	var results := ResourceScan.load_dir(path, func(res: Resource, p: String):
		return _get_resource_id(res, p.get_file()))
	if results.is_empty() and DirAccess.open(path) == null:
		GameLog.warn("DataService: Cannot open directory: " + path)
	return results

## Scan every declared family of one category (the declaration owns the list).
func _scan_category(cat: String) -> Dictionary:
	var out: Dictionary = {}
	for fam in RelationFamilies.CATEGORY_FAMILIES.get(cat, []):
		out.merge(_scan_family(str(fam)))
	return out

## Load a single resource
func load_resource(path: String) -> Resource:
	var resource = load(path)
	if resource == null:
		GameLog.warn("DataService: Failed to load: " + path)
	return resource

## Extract ID from resource or filename
func _get_resource_id(resource: Resource, filename: String) -> String:
	if resource and resource.get("id") != null:
		return str(resource.get("id"))
	# Explicit if/else, NOT a ternary: GDScript binds
	# `base.length() - 5 if cond else 4` as `(base.length() - 5) if cond
	# else 4`, which silently returns literal 4 on the .res branch.
	var base: String = ResourceScan.resource_base(filename)
	return base.to_lower()

## Load skills + recipes (data/skills/, data/recipes/)
func load_skills() -> void:
	_skills = _scan_category("skills")
	# The shared verbs are their own folder under the declared skills family,
	# read by the same declared-family scan.
	_general_skills = _scan_family("skills", "general")
	_recipes = _scan_category("recipes")
	GameLog.info("DataService: Loaded %d skills" % _skills.size())

## Load items from every declared family in the items category.
func load_items() -> void:
	_items.clear()
	_weapons.clear()
	_armors.clear()
	_consumables.clear()
	_resources.clear()
	_misc.clear()

	for fam in RelationFamilies.CATEGORY_FAMILIES.get("items", []):
		var recs := _scan_family(str(fam))
		_items.merge(recs)
		match str(fam):
			"weapons":
				_weapons = recs
			"armors":
				_armors = recs
			"consumables":
				_consumables = recs
			"resources":
				_resources = recs
			"items":
				_misc = recs

	GameLog.info("DataService: Loaded %d items" % _items.size())

## Load enemies from data/enemies/
func load_enemies() -> void:
	_enemies = _scan_category("enemies")
	GameLog.info("DataService: Loaded %d enemies" % _enemies.size())

## Load model records from data/models/. ResourceScan is recursive, so
## the family directories are one registry; the .glb assets are not resources.
func load_models() -> void:
	_models = _scan_category("models")
	GameLog.info("DataService: Loaded %d models" % _models.size())

## Load balance records from data/balance/. Each record carries its own
## domain schema; the service consumes the record by id.
func load_balance() -> void:
	_balance = _scan_category("balance")
	GameLog.info("DataService: Loaded %d balance records" % _balance.size())
	_install_scope_bands()
	_install_intent_bounds()
	_install_vendor_balance()
	_install_repair_balance()
	_install_vault_balance()
	_install_kill_reward_balance()
	_install_storm_balance()
	_install_water_features()
	_install_sigil_sink_catalog()
	_install_cooldown_balance()
	_install_audio_mix()
	_install_player_lock_config()
	_install_log_budget()
	_install_account_settings()
	_install_harvest_nodes()
	_install_village_frames()
	_install_capitol_quarters()

## The container catalog (#181) is a data/containers record, not balance, and
## it is read STATICALLY by SlotService, ContainerSchema and the mounted
## InventoryComponent. One install point; a missing or malformed record fails
## CLOSED (no second catalog in code): SlotService refuses to open a type
## whose config is empty, the schema reports -1 slots, and the component
## reports a refusal instead of a guessed 20/24/98.
func load_containers() -> void:
	var path := _data_path + "containers/container_configs.tres"
	if not ResourceLoader.exists(path):
		GameLog.warn("DataService: no container catalog at %s; containers refuse" % path)
		return
	var record = load_resource(path)
	if record is ContainerConfigData and ContainerConfigData.install(record):
		GameLog.info("DataService: Installed container catalog (%d types, %d tiers)" % [
			record.containers.size(), record.expansion_costs.size()])
	else:
		GameLog.warn("DataService: container catalog malformed; containers refuse")

## The authored gatherable catalog (#round 25): two loot tables named no enemy
## and no harvest node, so their rows never rolled. The catalog is content and
## this loader only PUBLISHES it -- registration stays the world boot's call to
## HarvestService.install_catalog, so a headless boot that never builds a world
## cannot quietly half-install one. A malformed record publishes NOTHING (the
## whole record is refused, never a partial catalog).
func _install_harvest_nodes() -> void:
	var record = _balance.get(HarvestCatalogData.DATA_ID)
	if not (record is HarvestCatalogData):
		_harvest_nodes = []
		GameLog.warn("DataService: harvest catalog missing; the world registers no gatherable nodes")
		return
	var problems: Array[String] = record.validate()
	if not problems.is_empty():
		_harvest_nodes = []
		GameLog.warn("DataService: harvest catalog malformed (%s); the world registers no gatherable nodes" % "; ".join(problems))
		return
	_harvest_nodes = record.rows.duplicate(true)
	GameLog.info("DataService: Installed harvest catalog (%d nodes)" % _harvest_nodes.size())


## The published gatherable rows (a copy: a caller cannot edit the catalog).
func get_harvest_nodes() -> Array:
	return _harvest_nodes.duplicate(true)


## The plaza frame is content (round 26): where the village's four structures
## stand, in METRES from the spawn centre. A missing or malformed record leaves
## the cache EMPTY, so `StarterVillage.build` refuses every plaza structure by
## name -- a village whose frame is not authored is not placed from a
## remembered 340 m ring.
func _install_village_frames() -> void:
	var record = _balance.get(VillageFrameData.DATA_ID)
	if record is VillageFrameData and VillageFrameData.install(record):
		GameLog.info("DataService: Installed village frame (%d structures)" % VillageFrameData.PROPS.size())
	else:
		VillageFrameData.uninstall()
		GameLog.warn("DataService: village frame record missing or malformed; the plaza structures refuse by name")


## The capitol quarters are content (round 28): where the city's four houses
## stand, in METRES from the capitol plaza. A missing or malformed record
## leaves the cache EMPTY, so `CapitolMonolith.build` refuses every house by
## name -- a capitol whose houses are not authored is not placed from a
## remembered 0.010 rad tangent offset.
func _install_capitol_quarters() -> void:
	var record = _balance.get(CapitolQuarterData.DATA_ID)
	if record is CapitolQuarterData and CapitolQuarterData.install(record):
		GameLog.info("DataService: Installed capitol quarters (%d houses)" % CapitolQuarterData.PROPS.size())
	else:
		CapitolQuarterData.uninstall()
		GameLog.warn("DataService: capitol quarters record missing or malformed; the quarters refuse by name")


## The installed capitol quarter record, or null (the builder refuses by name).
func get_capitol_quarters():
	return CapitolQuarterData.current()


## The authored account defaults (data/balance/account_settings_defaults.tres):
## PlayerConfig seeds a fresh account from them and falls back to one for a key
## a saved row does not carry. One install point; a missing or malformed record
## leaves `defaults_copy()` EMPTY, which PlayerConfig refuses by name -- there is
## no literal catalog in the service to quietly stand in for it.
func _install_account_settings() -> void:
	var record = _balance.get(AccountSettingsData.DATA_ID)
	if record is AccountSettingsData and AccountSettingsData.install(record):
		GameLog.info("DataService: Installed account settings defaults (%d rows)" % record.row_count())
	else:
		GameLog.warn("DataService: account settings defaults missing or malformed; account defaults REFUSE")

func get_account_settings() -> AccountSettingsData:
	var record = AccountSettingsData.current()
	if record != null and record.is_valid():
		return record
	return null

## The authored container catalog (data/containers/container_configs.tres).
func get_container_config() -> ContainerConfigData:
	var record = ContainerConfigData.current()
	if record != null and record.is_valid():
		return record
	GameLog.warn("DataService: Container catalog not found or invalid")
	return null

## Scope bands are read STATICALLY by combat (`ScopeBand` is autoload-free on
## purpose so script-mode probes resolve it), so the loader pushes the record
## into that cache here -- one install point. A missing or malformed record
## leaves the documented refusal band (single target, no sweep), never a
## partial ladder.
func _install_scope_bands() -> void:
	var record = _balance.get(ScopeBand.DATA_ID)
	if record is ScopeBandData and ScopeBand.install(record):
		GameLog.info("DataService: Installed scope band ladder (%d verbs)" % ScopeBandData.VERBS.size())
	else:
		GameLog.warn("DataService: scope band record missing or malformed; combat uses the single-target default band")

## The host's intent bounds are content, one row per reach band. A missing or
## malformed record leaves `NetAuthority` UNINSTALLED, and an uninstalled law
## refuses every damage intent by name (`no-bounds`) -- a hosted fight stops
## rather than judging a bow with a remembered 6 m sword reach.
func _install_intent_bounds() -> void:
	var record = _balance.get(IntentBoundsData.DATA_ID)
	if record is IntentBoundsData and NetAuthority.install(record):
		GameLog.info("DataService: Installed intent bounds (%d bands)" % IntentBoundsData.BANDS.size())
	else:
		NetAuthority.clear_installed()
		GameLog.warn("DataService: intent bounds record missing or malformed; the host refuses damage intents by name")

## The vendor location ladder is read STATICALLY too (NPCData is a Resource
## and script-mode probes have no tree), so the loader pushes the record into
## that cache here. A missing or malformed record leaves the cache EMPTY on
## purpose: vendoring then refuses rather than selling a dungeon at town
## prices (#185).
func _install_vendor_balance() -> void:
	var record = _balance.get(VendorBalanceData.DATA_ID)
	if record is VendorBalanceData and VendorBalanceData.install(record):
		GameLog.info("DataService: Installed vendor location ladder (%d locations)" % record.location_multipliers.size())
	else:
		GameLog.warn("DataService: vendor balance record missing or malformed; vendors refuse to price")

## The blacksmith's repair pricing is static too (#184): the service is a
## Node, but the pricing is read from anywhere (UI previews, script-mode
## probes), so the loader pushes the record into one cache. Missing or
## malformed means the blacksmith REFUSES the repair.
func _install_repair_balance() -> void:
	var record = _balance.get(RepairBalanceData.DATA_ID)
	if record is RepairBalanceData and RepairBalanceData.install(record):
		GameLog.info("DataService: Installed repair pricing ladder")
	else:
		GameLog.warn("DataService: repair balance record missing or malformed; the blacksmith refuses to price")

## The ROYALE storm ladder (#182) is static too: instance_contract.gd is a
## preload-only RefCounted, and the contract refuses the bout without it.
func _install_storm_balance() -> void:
	var record = _balance.get(StormBalanceData.DATA_ID)
	if record is StormBalanceData and StormBalanceData.install(record):
		GameLog.info("DataService: Installed royale storm ladder")
	else:
		GameLog.warn("DataService: storm ladder record missing or malformed; ROYALE refuses the wall")

## The Concord SINK catalog (#186) is static too: SigilSinkService is a lazily
## built singleton that resolves it through SigilSinkCatalogData, so a missing
## or malformed record refuses every purchase by name instead of pricing from a
## table in code.
func _install_sigil_sink_catalog() -> void:
	var record = _balance.get(SigilSinkCatalogData.DATA_ID)
	if record is SigilSinkCatalogData and SigilSinkCatalogData.install(record):
		GameLog.info("DataService: Installed Concord sink catalog (%d sinks)" % record.sinks.size())
	else:
		GameLog.warn("DataService: sink catalog record missing or malformed; SINKS refuse the purchase")

## The cooldown ladder (data/balance/cooldown_balance.tres): how long each player action
## makes a rider wait. One install point; with no record the service refuses to
## start a cooldown rather than inventing a duration in code.
func _install_cooldown_balance() -> void:
	var record = _balance.get(CooldownBalanceData.DATA_ID)
	if record is CooldownBalanceData and CooldownBalanceData.install(record):
		GameLog.info("DataService: Installed cooldown ladder (%d rows, default %.1fs)" % [
			record.cooldowns.size(), record.default_seconds])
	else:
		GameLog.warn("DataService: cooldown record missing or malformed; cooldowns REFUSE to start")

func get_cooldown_balance() -> CooldownBalanceData:
	var record = _balance.get(CooldownBalanceData.DATA_ID)
	if record is CooldownBalanceData and record.is_valid():
		return record
	return null

## The mix law (data/balance/audio_mix.tres): how long one cue takes to replace
## another. One install point; a missing record leaves the static reader at -1.0
## and AudioService CUTS the cue with a warning -- a cut is honest, an invented
## fade would be a second authoring site.
func _install_audio_mix() -> void:
	var record = _balance.get(AudioMixData.DATA_ID)
	if record is AudioMixData and AudioMixData.install(record):
		GameLog.info("DataService: Installed audio mix (crossfade %.2fs)" % record.crossfade_sec)
	else:
		GameLog.warn("DataService: audio mix record missing or malformed; a cue change CUTS")

func get_audio_mix() -> AudioMixData:
	var record = _balance.get(AudioMixData.DATA_ID)
	if record is AudioMixData and record.is_valid():
		return record
	return null

## The lock policy (data/balance/player_lock_config.tres): per lock reason, what it
## blocks, whether it survives death or a teleport, and its priority. One install
## point; a reason with no row is refused by name when a lock is requested.
func _install_player_lock_config() -> void:
	var record = _balance.get(PlayerLockConfigData.DATA_ID)
	if record is PlayerLockConfigData and PlayerLockConfigData.install(record):
		GameLog.info("DataService: Installed lock policy (%d reasons)" % record.locks.size())
	else:
		GameLog.warn("DataService: lock policy record missing or malformed; locks REFUSE")

func get_player_lock_config() -> PlayerLockConfigData:
	var record = _balance.get(PlayerLockConfigData.DATA_ID)
	if record is PlayerLockConfigData and record.is_valid():
		return record
	return null

## The RIVER LOOK (#187, #188) is static too: WaterKit is a preload-only
## RefCounted built by the globe, and the river renderer reads this record.
## A missing or malformed record refuses WHOLE (no fan, no falls) instead of
## painting a second catalog's numbers.
func _install_water_features() -> void:
	var record = _balance.get(WaterFeatureData.DATA_ID)
	if record is WaterFeatureData and WaterFeatureData.install(record):
		GameLog.info("DataService: Installed river features (flare %.2f, foam %.2f)" % [
			record.mouth_flare, record.foam_width_k])
	else:
		WaterFeatureData.clear()
		GameLog.warn("DataService: river features record missing or malformed; deltas draw flat and waterfalls are off")

## The authored river look (data/balance/water_features.tres).
func get_water_features() -> WaterFeatureData:
	var record = _balance.get(WaterFeatureData.DATA_ID)
	if record is WaterFeatureData and record.is_valid():
		return record
	return null

## The authored storm ladder (data/balance/storm_balance.tres).
func get_storm_balance() -> StormBalanceData:
	var record = _balance.get(StormBalanceData.DATA_ID)
	if record is StormBalanceData and record.is_valid():
		return record
	GameLog.warn("DataService: Storm ladder record not found or invalid")
	return null

## The kill reward curve (#180) is static as well: kill_rewards.gd is a
## preload-only RefCounted that reads it from anywhere.
func _install_kill_reward_balance() -> void:
	var record = _balance.get(KillRewardBalanceData.DATA_ID)
	if record is KillRewardBalanceData and KillRewardBalanceData.install(record):
		GameLog.info("DataService: Installed kill reward curve")
	else:
		GameLog.warn("DataService: kill reward record missing or malformed; kill rewards refuse")

## The authored kill reward curve (data/balance/kill_reward_balance.tres).
func get_kill_reward_balance() -> KillRewardBalanceData:
	var record = _balance.get(KillRewardBalanceData.DATA_ID)
	if record is KillRewardBalanceData and record.is_valid():
		return record
	GameLog.warn("DataService: Kill reward record not found or invalid")
	return null

## Vault sizes, caps and expansion prices are static too (#183): the service
## reads them from anywhere, so the loader pushes the record into one cache.
## Missing or malformed means the vault REFUSES to expand.
func _install_vault_balance() -> void:
	var record = _balance.get(VaultBalanceData.DATA_ID)
	if record is VaultBalanceData and VaultBalanceData.install(record):
		GameLog.info("DataService: Installed vault balance table")
	else:
		GameLog.warn("DataService: vault balance record missing or malformed; vault expansion refuses")

## The authored vault sizes/caps/expansion table (data/balance/vault_balance.tres).
func get_vault_balance() -> VaultBalanceData:
	var record = _balance.get(VaultBalanceData.DATA_ID)
	if record is VaultBalanceData and record.is_valid():
		return record
	GameLog.warn("DataService: Vault balance record not found or invalid")
	return null

## The authored repair pricing table (data/balance/repair_balance.tres).
func get_repair_balance() -> RepairBalanceData:
	var record = _balance.get(RepairBalanceData.DATA_ID)
	if record is RepairBalanceData and record.is_valid():
		return record
	GameLog.warn("DataService: Repair balance record not found or invalid")
	return null

## How far the accessibility/agent world lane reaches (data/balance/a11y_exposure.tres).
## A missing or malformed record returns the schema default, never null: the
## bridge must keep working with its documented fallback reach.
func get_a11y_exposure() -> A11yExposureData:
	var record = _balance.get(A11yExposureData.DATA_ID)
	if record is A11yExposureData and record.is_valid():
		return record
	GameLog.warn("DataService: A11y exposure record missing or invalid; using the default reach")
	return A11yExposureData.new()

## The authored skill reach ladder (six verbs x six tiers).
func get_scope_bands() -> ScopeBandData:
	var record = _balance.get(ScopeBand.DATA_ID)
	if record is ScopeBandData:
		return record
	GameLog.warn("DataService: Scope band record not found")
	return null

## The log sink's resource budget: the ONE place a busy server's log limits
## live (line size, file size, file count, total bytes, age, ingest rate, burst,
## pending ceiling). A missing record is not fatal -- the sink keeps the schema
## defaults, which are still a bound -- and a malformed one is logged so a
## designer's typo is visible instead of silently ignored.
func get_log_budget() -> LogBudgetData:
	var record = _balance.get(LogBudgetData.DATA_ID)
	if record is LogBudgetData:
		var problems: PackedStringArray = record.validate()
		if problems.is_empty():
			return record
		GameLog.warn("DataService: log budget refused (%s); the sink uses schema defaults" % ", ".join(problems))
		return LogBudgetData.new()
	GameLog.warn("DataService: log budget record not found; the sink uses schema defaults")
	return LogBudgetData.new()

## Install-time visibility for the same record, so a boot log says which budget
## the sink runs under (or that the data did not load at all).
func _install_log_budget() -> void:
	var record = _balance.get(LogBudgetData.DATA_ID)
	if record is LogBudgetData and record.validate().is_empty():
		GameLog.info("DataService: Installed log budget (%d lines/s, %d KiB/file, %d files)" % [
			record.lines_per_sec, record.max_bytes_per_file / 1024, record.max_files])
		return
	GameLog.warn("DataService: log budget record missing or malformed; the sink keeps the schema defaults")

## The in-game UI token set: type scale, spacing, radii, motion, font paths.
## A missing record is not an error -- the UI falls back to the schema
## defaults rather than rendering nothing -- but a malformed one is logged so
## a designer's typo is visible instead of silently ignored.
func get_ui_theme() -> UIThemeData:
	var record = _balance.get(UIThemeData.DATA_ID)
	if record is UIThemeData:
		var problems: PackedStringArray = record.validate()
		if not problems.is_empty():
			GameLog.warn("DataService: ui_theme record refused (%s); UI uses schema defaults" % ", ".join(problems))
			return UIThemeData.new()
		return record
	GameLog.warn("DataService: ui_theme record not found; UI uses schema defaults")
	return UIThemeData.new()

## The Fixer's roll board. The service owns the draw; this record owns tiers.
func get_black_market() -> BlackMarketData:
	var record = _balance.get("black_market")
	if record is BlackMarketData:
		return record
	GameLog.warn("DataService: Black market board not found")
	return null

## The role-keyed new-character grant tables.
func get_starter_kits() -> StarterKitData:
	var record = _balance.get("starter_kits")
	if record is StarterKitData:
		return record
	GameLog.warn("DataService: Starter kit tables not found")
	return null

## The data-authored accessory capacity table.
func get_equipment_capacity() -> EquipmentCapacityData:
	var record = _balance.get("equipment_capacity")
	if record is EquipmentCapacityData and record.is_valid():
		return record
	GameLog.warn("DataService: Equipment capacity record missing or invalid")
	return null

## The stateful equip gate's hotswap/report tuning. Structural identity
## remains code law; a missing record falls back to EquipmentRuleData defaults.
func get_equipment_rules() -> EquipmentRuleData:
	var record = _balance.get("equipment_rules")
	if record is EquipmentRuleData and record.is_valid():
		return record
	GameLog.warn("DataService: Equipment rules record missing or invalid; using defaults")
	return EquipmentRuleData.new()

## The Skill Academy price tables.
func get_academy_balance() -> AcademyBalanceData:
	var record = _balance.get("academy_balance")
	if record is AcademyBalanceData:
		return record
	GameLog.warn("DataService: Academy balance record not found")
	return null

## The housing economy price tables.
func get_housing_balance() -> HousingBalanceData:
	var record = _balance.get("housing_balance")
	if record is HousingBalanceData:
		return record
	GameLog.warn("DataService: Housing balance record not found")
	return null

## The housing plot catalog (data/balance/housing_catalog.tres).
## A missing or malformed record means NO plot is for sale: HousingService
## refuses by name rather than inventing a plot in code.
func get_housing_catalog() -> HousingCatalogData:
	var record = _balance.get(HousingCatalogData.DATA_ID)
	if record is HousingCatalogData and record.is_valid():
		return record
	GameLog.warn("DataService: Housing catalog record not found or invalid")
	return null

## The world errand catalog (data/balance/errands.tres): the escort posts and
## defend stones ESCORT and DEFEND objectives count. A missing or malformed
## record means NO errand exists: ErrandService refuses by name.
func get_errand_catalog() -> ErrandCatalogData:
	var record = _balance.get(ErrandCatalogData.DATA_ID)
	if record is ErrandCatalogData and record.is_valid():
		return record
	GameLog.warn("DataService: errand catalog record not found or invalid")
	return null

## One errand row by id, {} when the catalog has none.
func get_errand(errand_id: String) -> Dictionary:
	var catalog := get_errand_catalog()
	if catalog == null:
		return {}
	return catalog.find(errand_id)

## The market balance record (data/balance/market_balance.tres): the listing
## clock MarketService expires stale listings on.
func get_market_balance() -> MarketBalanceData:
	var record = _balance.get(MarketBalanceData.DATA_ID)
	if record is MarketBalanceData and record.is_valid():
		return record
	GameLog.warn("DataService: market balance record not found or invalid")
	return null

## The bout/trial/royale payout table.
func get_bout_rewards() -> BoutRewardsData:
	var record = _balance.get("bout_rewards")
	if record is BoutRewardsData:
		return record
	GameLog.warn("DataService: Bout rewards record not found")
	return null

## The ranked ladder's numbers (data/balance/bout_ratings.tres). A missing or
## malformed record means the bout host REFUSES to rate -- there is no second
## ladder in code.
func get_bout_ratings() -> BoutRatingData:
	var record = _balance.get(BoutRatingData.DATA_ID)
	if record is BoutRatingData and record.is_valid():
		return record
	GameLog.warn("DataService: Bout ratings record not found or invalid")
	return null

## The hit-table and baseline regen tuning.
func get_combat_balance() -> CombatBalanceData:
	var record = _balance.get("combat_balance")
	if record is CombatBalanceData and record.is_valid():
		return record
	GameLog.warn("DataService: Combat balance record not found or invalid")
	return null

## The vendor location price ladder (data/balance/vendor_balance.tres).
## Null means vendoring REFUSES -- there is no in-code fallback ladder.
func get_vendor_balance() -> VendorBalanceData:
	var record = _balance.get(VendorBalanceData.DATA_ID)
	if record is VendorBalanceData and record.is_valid():
		return record
	GameLog.warn("DataService: Vendor balance record not found or invalid")
	return null

## The Daily Class Blessing multipliers and effective-level bonus.
func get_blessing_balance() -> BlessingBalanceData:
	var record = _balance.get("blessing_balance")
	if record is BlessingBalanceData and record.is_valid():
		return record
	GameLog.warn("DataService: Blessing balance record not found or invalid")
	return null

## The agent slot sigil ladder.
func get_agent_slot_balance() -> AgentSlotBalanceData:
	var record = _balance.get("agent_slots")
	if record is AgentSlotBalanceData:
		return record
	GameLog.warn("DataService: Agent slot balance record not found")
	return null

## The shared payment provider SKU board.
func get_payment_sku_catalog() -> PaymentSkuCatalogData:
	var record = _balance.get("payment_skus")
	if record is PaymentSkuCatalogData:
		return record
	GameLog.warn("DataService: Payment SKU catalog not found")
	return null

## Load classes from data/classes/
func load_classes() -> void:
	_classes = _scan_category("classes")
	GameLog.info("DataService: Loaded %d classes" % _classes.size())

## Load species from data/species/
func load_species() -> void:
	_species = _scan_category("species")
	GameLog.info("DataService: Loaded %d species" % _species.size())

## Load factions from data/factions/
func load_factions() -> void:
	_factions = _scan_category("factions")
	GameLog.info("DataService: Loaded %d factions" % _factions.size())

## Load zones from data/zones/
func load_zones() -> void:
	_zones = _scan_category("zones")
	GameLog.info("DataService: Loaded %d zones" % _zones.size())

## Load territories from data/territories/. A territory groups zones and
## owns faction/guild control; ZoneData stays geography-only.
func load_territories() -> void:
	_territories = _scan_category("territories")
	GameLog.info("DataService: Loaded %d territories" % _territories.size())

## Load events from data/events/
func load_events() -> void:
	_events = _scan_category("events")
	GameLog.info("DataService: Loaded %d events" % _events.size())

## Load furnishings from data/furnishings/. Item-scripted furnishings (the
## placeable furniture: chairs, fireplaces, craft stations) MERGE into
## _items like accessories do -- the purse carries them as plain
## Items, so placeable stations are bought/held/crafted goods. Pure
## FurnishingData entries stay furnishing-only.
func load_furnishings() -> void:
	var furnishing_paths := _scan_category("furnishings")
	_furnishings = furnishing_paths
	var furnishing_items := 0
	for id in furnishing_paths:
		var furn = furnishing_paths[id]
		if furn != null and furn.get_script() != null and furn is Item:
			_items.merge({str(id): furn})
			furnishing_items += 1
	GameLog.info("DataService: Loaded %d furnishings (%d purse-carried items)" % [_furnishings.size(), furnishing_items])

## Load house STRUCTURE tiers from data/houses/ (the plot buildings
## HousingService.build_house raises). Unlike furnishings these are pure
## HouseData resources, never merged into _items.
func load_houses() -> void:
	_houses = _scan_category("houses")
	GameLog.info("DataService: Loaded %d house tiers" % _houses.size())


## Load the density bands from data/quality/ and install the one this client
## should run. The tier is picked from the draw surface (pixels + the OS
## mobile hint), not from a hardcoded default, so a phone browser gets the
## authored world at a third of the ground cover and a desktop keeps 1.0.
## A headless run (tests, server) installs HIGH: nothing is drawn, so the
## authored band is the honest answer.
func load_quality() -> void:
	_quality = _scan_category("quality")
	var tier: String = QualityTier.HIGH
	var reason: String = "headless"
	if DisplayServer.get_name() != "headless":
		var sz: Vector2i = DisplayServer.window_get_size()
		var mobile: bool = OS.has_feature("mobile") or OS.has_feature("web_android") or OS.has_feature("web_ios")
		tier = QualityTier.auto_select(sz.x, sz.y, mobile)
		reason = "%dx%d%s" % [sz.x, sz.y, " mobile" if mobile else ""]
	# The records ship as q_low / q_medium / q_high while the bands are named
	# low / medium / high: read the key through QualityTier.catalog_key, or
	# every non-HIGH pick silently fell back to HIGH (T097 fix).
	var rec = _quality.get(QualityTier.catalog_key(_quality, tier))
	if rec == null:
		# A missing band is a data mistake: run the authored world, never a
		# half-installed one.
		tier = QualityTier.HIGH
		rec = _quality.get(QualityTier.catalog_key(_quality, tier))
	var mults := {}
	if rec != null:
		mults = {
			"grass": rec.grass_density_mult,
			"detail": rec.detail_density_mult,
			"tree": rec.tree_density_mult,
			"stone": rec.stone_density_mult,
		}
	QualityTier.install(tier, mults, reason)
	GameLog.info("DataService: Loaded %d quality bands; running '%s' (%s)" % [_quality.size(), QualityTier.id(), reason])


func get_quality_profiles() -> Dictionary:
	return _quality


func get_quality_profile(id: String) -> Resource:
	if _quality.has(id):
		return _quality.get(id)
	return null

## Load named places from data/landmarks/.
## A landmark is identity (name, direction, kind, zone); it is never travel
## and never a player pin. A travel-capable landmark names its gateway.
func load_landmarks() -> void:
	_landmarks = _scan_category("landmarks")
	GameLog.info("DataService: Loaded %d landmarks" % _landmarks.size())

## Load NPCs from data/npc/
func load_npcs() -> void:
	_npcs = _scan_category("npcs")
	GameLog.info("DataService: Loaded %d NPCs" % _npcs.size())

## Load currencies from data/currencies/
func load_currencies() -> void:
	_currencies = _scan_category("currencies")
	GameLog.info("DataService: Loaded %d currencies" % _currencies.size())

## Load mounts from data/mounts/ + data/gliders/ (S12.4: a sewn
## glider is a mount -- MountKind.GLIDER, movement_glider -- and the
## craft/ride/ledger paths resolve it through the same get_mount
## door; no second registry to drift).
func load_mounts() -> void:
	_mounts = _scan_category("mounts")
	# A record can change between loads (a data edit, a test reseed); the
	# derived rows are a cache of it, never a source.
	_glider_items.clear()
	GameLog.info("DataService: Loaded %d mounts (incl. gliders)" % _mounts.size())

## Load ward gates from data/gates/ (the hard gate registry).
func load_gates() -> void:
	_gates = _scan_category("gates")
	GameLog.info("DataService: Loaded %d ward gates" % _gates.size())

## Load generic security gates from data/security/gates/. This is a
## different registry from the WardGateData hard gates above; keeping the
## two families separate prevents an admin-keying record from ever being
## interpreted as a flood rule (or the reverse).
func load_security_gates() -> void:
	_security_gates = _scan_category("security_gates")
	GameLog.info("DataService: Loaded %d security gate rules" % _security_gates.size())

## Load vehicles from data/vehicles/
func load_vehicles() -> void:
	_vehicles = _scan_category("vehicles")
	GameLog.info("DataService: Loaded %d vehicles" % _vehicles.size())

## Load accessories (rings, necklaces, cloaks, belts) from data/accessories/.
## Merged into _items so inventory/equip paths see them as plain Items.
func load_accessories() -> void:
	var acc_paths := _scan_family("accessories")
	_items.merge(acc_paths)
	GameLog.info("DataService: Loaded %d accessories" % acc_paths.size())

## Load movement profiles from data/movement_profiles/.
func load_movement_profiles() -> void:
	_movement_profiles = _scan_category("movement_profiles")
	GameLog.info("DataService: Loaded %d movement profiles" % _movement_profiles.size())

## Load hitbox profiles from data/hitbox_profiles/.
func load_hitbox_profiles() -> void:
	_hitbox_profiles = _scan_category("hitbox_profiles")
	GameLog.info("DataService: Loaded %d hitbox profiles" % _hitbox_profiles.size())

## Load layer profiles from data/physics_layers/ (named collision bits).
func load_layer_profiles() -> void:
	_layer_profiles = _scan_category("layer_profiles")
	GameLog.info("DataService: Loaded %d layer profiles" % _layer_profiles.size())

func get_layer_profile(id: String) -> Resource:
	if _layer_profiles.has(id):
		return _layer_profiles.get(id)
	GameLog.warn("DataService: Layer profile not found: " + id)
	return null

func get_layer_profiles() -> Dictionary:
	return _layer_profiles

## Load calibration tiers from data/calibration/ (the alignment
## substrate, prd-industry-labs.md: time/space/state aligned to the
## Linux epoch, declared as data for the OSS frame).
func load_calibration() -> void:
	_calibration = _scan_category("calibration")
	GameLog.info("DataService: Loaded %d calibration tiers" % _calibration.size())

func get_calibration_tier(id: String) -> Resource:
	_ensure(["calibration"])
	if _calibration.has(id):
		return _calibration.get(id)
	GameLog.warn("DataService: Calibration tier not found: " + id)
	return null

func get_calibration_tiers() -> Dictionary:
	_ensure(["calibration"])
	return _calibration.duplicate()

## Load Sky Signs from data/signs/.
func load_signs() -> void:
	_signs = _scan_category("signs")
	GameLog.info("DataService: Loaded %d signs" % _signs.size())

## Load the cartway records from data/roads/. These were DECLARED in
## data/relations.json and in relation_families (so the relation lint blessed
## them) while nothing ever scanned the directory: two authored road records
## whose speed, tint, clearance and bridge laws reached no consumer. A declared
## family with no loader is a record that reads as data and behaves as a
## comment.
func load_roads() -> void:
	_roads = _scan_category("roads")
	GameLog.info("DataService: Loaded %d roads" % _roads.size())


## One authored road record by id, or null.
func get_road(id: String) -> Resource:
	_ensure(["roads"])
	return _roads.get(id)


func get_roads() -> Dictionary:
	_ensure(["roads"])
	return _roads

## Load Acts of the Concord Chronicle from data/acts/.
func load_acts() -> void:
	_acts = _scan_category("acts")
	GameLog.info("DataService: Loaded %d acts" % _acts.size())

## Load Chronicle mysteries from data/mysteries/.
func load_mysteries() -> void:
	_mysteries = _scan_category("mysteries")
	GameLog.info("DataService: Loaded %d mysteries" % _mysteries.size())

## Load status effects from data/status_effects/
func load_status_effects() -> void:
	_status_effects = _scan_category("status_effects")
	GameLog.info("DataService: Loaded %d status effects" % _status_effects.size())

## Load quests from data/quests/
func load_quests() -> void:
	_quests = _scan_category("quests")
	GameLog.info("DataService: Loaded %d quests" % _quests.size())

## Load titles from data/titles/
func load_titles() -> void:
	_titles = _scan_category("titles")
	GameLog.info("DataService: Loaded %d titles" % _titles.size())

## Load achievements from data/achievements/
func load_achievements() -> void:
	_achievements = _scan_category("achievements")
	GameLog.info("DataService: Loaded %d achievements" % _achievements.size())

## Load gateways from data/gateways/
func load_recipes() -> void:
	_recipes = _scan_category("recipes")
	GameLog.info("DataService: Loaded %d recipes" % _recipes.size())

## One recipe by id (data/recipes/*.tres, the catalog law). Typed
## loosely (the class_name registration is editor-side; script mode
## parses before globals register -- the RecipeData preloads fine).
func get_recipe(id: String):
	_ensure(["recipes"])
	if _recipes.has(id):
		return _recipes.get(id)
	GameLog.warn("DataService: Recipe not found: " + id)
	return null

func get_all_recipes() -> Array:
	_ensure(["recipes"])
	return _recipes.values()

func load_gateways() -> void:
	_gateways = _scan_category("gateways")
	GameLog.info("DataService: Loaded %d gateways" % _gateways.size())

## Load horde event configs from data/hordes/
func load_hordes() -> void:
	_hordes = _scan_category("hordes")
	GameLog.info("DataService: Loaded %d horde configs" % _hordes.size())

## Load weather-triggered event configs from data/weather_events/
## (the WeatherEventData content pipeline — designers author the
## sun->sword law as .tres, not code). Catalog keys on the resource's
## id field, callers may pass the file-stem form (weather_<id>), same
## normalization as get_horde.
func load_weather_events() -> void:
	_weather_events = _scan_category("weather_events")
	GameLog.info("DataService: Loaded %d weather event configs" % _weather_events.size())

## Load weather-aware dialogue variants from data/dialogue_variants/
## (DialogueVariantData rows; DialogService picks one per spoken node from
## the current weather band). Adding a line is a new .tres, no code.
func load_dialogue_variants() -> void:
	_dialogue_variants = _scan_category("dialogue_variants")
	GameLog.info("DataService: Loaded %d dialogue variants" % _dialogue_variants.size())

## Load zone spawn tables from data/spawn_tables/ (the zone spawn rung:
## the authored enemy ladder's in-world placement). Keyed on the
## resource's id field, callers may pass the file-stem form
## (spawn_<id>), same normalization as get_horde.
func load_spawn_tables() -> void:
	_spawn_tables = _scan_category("spawn_tables")
	GameLog.info("DataService: Loaded %d spawn tables" % _spawn_tables.size())

## The authored world placements (#192). This registry is the ROSTER: a world
## with no record here places no authored wildlife, and the scene says so by
## name rather than falling back to a literal table in code.
func load_world_content() -> void:
	_world_content = _scan_category("world_content")
	var malformed: Array = []
	for key in _world_content.keys():
		var record = _world_content[key]
		if not (record is WorldContentData):
			malformed.append("%s (not a WorldContentData)" % key)
			continue
		var why: String = (record as WorldContentData).refusal()
		if why != "":
			malformed.append(why)
	for why in malformed:
		GameLog.warn("DataService: world content refused: " + str(why))
	GameLog.info("DataService: Loaded %d world content records" % _world_content.size())

## Get methods. Returns SkillSchema (the .tres class); the return type
## must be SkillSchema -- the global class_name Skill (combat) shadowed
## the intended annotation here, which made every actual load a
## runtime type error once this path was finally exercised.
func get_skill(id: String) -> SkillSchema:
	_ensure(["skills"])
	if _skills.has(id):
		return _skills.get(id)
	GameLog.warn("DataService: Skill not found: " + id)
	return null

func get_item(id: String) -> Item:
	_ensure(["items"])
	if _items.has(id):
		return _items.get(id)
	# A wing has ONE record (its GliderData); the ownership row the equipment
	# lane holds is DERIVED from it here, so a glider is never authored twice.
	var wing := get_glider_item(id)
	if wing != null:
		return wing
	# Handle dynamically-generated SkillBook IDs (book_<skill_id>_<tier>)
	if id.begins_with("book_"):
		return _create_skill_book_from_id(id)
	GameLog.warn("DataService: Item not found: " + id)
	return null

func get_enemy(id: String) -> EnemyData:
	_ensure(["enemies"])
	if _enemies.has(id):
		return _enemies.get(id)
	GameLog.warn("DataService: Enemy not found: " + id)
	return null

func get_model(id: String) -> ModelData:
	_ensure(["models"])
	if _models.has(id):
		return _models.get(id)
	GameLog.warn("DataService: Model not found: " + id)
	return null

func get_all_models() -> Dictionary:
	_ensure(["models"])
	return _models.duplicate()

func get_character_class(id: String) -> CharacterClass:
	_ensure(["classes"])
	if _classes.has(id):
		return _classes.get(id)
	GameLog.warn("DataService: CharacterClass not found: " + id)
	return null

func get_species(id: String) -> Species:
	_ensure(["species"])
	if _species.has(id):
		return _species.get(id)
	GameLog.warn("DataService: Species not found: " + id)
	return null

func get_faction(id: String) -> Faction:
	_ensure(["factions"])
	if _factions.has(id):
		return _factions.get(id)
	GameLog.warn("DataService: Faction not found: " + id)
	return null

func get_currency(id: String) -> CurrencyData:
	_ensure(["currencies"])
	if _currencies.has(id):
		return _currencies.get(id)
	GameLog.warn("DataService: Currency not found: " + id)
	return null

func get_all_currencies() -> Array:
	_ensure(["currencies"])
	return _currencies.values()

## The OWNERSHIP row for a wing: the item a player buys, carries and wears in
## the GLIDER slot, built from the wing's own record. Cached, because it is a
## catalog resource like any other -- callers duplicate it, as they do every
## item. A non-glider id answers null (this is not a second item catalog).
func get_glider_item(id: String) -> Item:
	if _glider_items.has(id):
		return _glider_items.get(id)
	_ensure(["mounts"])
	# Read the catalog directly: get_mount WARNs on a miss, and every ordinary
	# item lookup that is not a wing would become a warning.
	if not _mounts.has(id):
		return null
	var record = _mounts.get(id)
	if record == null or not record.has_method("is_glider") or not record.is_glider():
		return null
	var wing: Item = Item.new()
	wing.id = str(record.id)
	wing.display_name = str(record.display_name)
	wing.description = str(record.description)
	wing.icon_path = str(record.icon_path)
	wing.item_category = Item.ItemCategory.MISC
	wing.equip_slot = Item.EquipSlot.GLIDER
	wing.glider_id = str(record.id)
	wing.required_level = int(record.required_level)
	wing.soulbound = bool(record.soulbound)
	wing.stack_size = 1
	wing.unique = true
	wing.buy_price = int(record.cost)
	wing.sell_price = int(record.cost * 0.5)
	_glider_items[id] = wing
	return wing


func get_mount(id: String) -> MountData:
	_ensure(["mounts"])
	if _mounts.has(id):
		return _mounts.get(id)
	GameLog.warn("DataService: Mount not found: " + id)
	return null

func get_gate(id: String) -> WardGateData:
	_ensure(["gates"])
	if _gates.has(id):
		return _gates.get(id)
	GameLog.warn("DataService: Ward gate not found: " + id)
	return null

func get_all_gates() -> Dictionary:
	_ensure(["gates"])
	return _gates

func get_security_gate_rule(id: String) -> GateRuleData:
	_ensure(["security_gates"])
	if _security_gates.has(id):
		return _security_gates.get(id)
	GameLog.warn("DataService: Security gate rule not found: " + id)
	return null

func get_security_gate_rules() -> Dictionary:
	_ensure(["security_gates"])
	return _security_gates

func get_all_mounts() -> Dictionary:
	_ensure(["mounts"])
	return _mounts

func get_vehicle(id: String) -> VehicleData:
	_ensure(["vehicles"])
	if _vehicles.has(id):
		return _vehicles.get(id)
	GameLog.warn("DataService: Vehicle not found: " + id)
	return null

## All scheduled vehicles (the walk-up dock seam iterates ROUTES, not
## ids: a pin resolves to the boat whose route_gateways names it --
## no pin-to-boat lookup table to drift). S16.10.
func get_all_vehicles() -> Array:
	_ensure(["vehicles"])
	return _vehicles.values()

func get_movement_profile(id: String) -> MovementProfile:
	_ensure(["movement_profiles"])
	if _movement_profiles.has(id):
		return _movement_profiles.get(id)
	GameLog.warn("DataService: Movement profile not found: " + id)
	return null

func get_hitbox_profile(id: String) -> HitboxProfile:
	_ensure(["hitbox_profiles"])
	if _hitbox_profiles.has(id):
		return _hitbox_profiles.get(id)
	GameLog.warn("DataService: Hitbox profile not found: " + id)
	return null

func get_hitbox_profiles() -> Dictionary:
	_ensure(["hitbox_profiles"])
	return _hitbox_profiles

func get_sign(id: String) -> SignProfile:
	_ensure(["signs"])
	if _signs.has(id):
		return _signs.get(id)
	GameLog.warn("DataService: Sign not found: " + id)
	return null

func get_signs() -> Dictionary:
	_ensure(["signs"])
	return _signs


## Load notice boards from data/notice_boards/ (round 24 world lane).
func load_notice_boards() -> void:
	_notice_boards = _scan_category("notice_boards")
	GameLog.info("DataService: Loaded %d notice boards" % _notice_boards.size())

func get_notice_board(id: String) -> Resource:
	_ensure(["notice_boards"])
	if _notice_boards.has(id):
		return _notice_boards.get(id)
	GameLog.warn("DataService: Notice board not found: " + id)
	return null

func get_all_notice_boards() -> Array:
	_ensure(["notice_boards"])
	return _notice_boards.values()

## Load hub letter posts from data/mail_posts/ (round 27 world lane).
func load_mail_posts() -> void:
	_mail_posts = _scan_category("mail_posts")
	GameLog.info("DataService: Loaded %d mail posts" % _mail_posts.size())

func get_mail_post(id: String) -> Resource:
	_ensure(["mail_posts"])
	if _mail_posts.has(id):
		return _mail_posts.get(id)
	return null

func get_all_mail_posts() -> Array:
	_ensure(["mail_posts"])
	return _mail_posts.values()

## Load readable lore sources from data/lore_sources/ (round 24 world lane).
func load_lore_sources() -> void:
	_lore_sources = _scan_category("lore_sources")
	GameLog.info("DataService: Loaded %d lore sources" % _lore_sources.size())

func get_lore_source(id: String) -> Resource:
	_ensure(["lore_sources"])
	if _lore_sources.has(id):
		return _lore_sources.get(id)
	GameLog.warn("DataService: Lore source not found: " + id)
	return null

func get_all_lore_sources() -> Array:
	_ensure(["lore_sources"])
	return _lore_sources.values()

## Load reputation sources from data/reputation_sources/ (round 25 world lane).
func load_reputation_sources() -> void:
	_reputation_sources = _scan_category("reputation_sources")
	GameLog.info("DataService: Loaded %d reputation sources" % _reputation_sources.size())

func get_reputation_source(id: String) -> Resource:
	_ensure(["reputation_sources"])
	if _reputation_sources.has(id):
		return _reputation_sources.get(id)
	GameLog.warn("DataService: Reputation source not found: " + id)
	return null

func get_all_reputation_sources() -> Array:
	_ensure(["reputation_sources"])
	return _reputation_sources.values()

func get_act(id: String) -> ActProfile:
	_ensure(["acts"])
	if _acts.has(id):
		return _acts.get(id)
	GameLog.warn("DataService: Act not found: " + id)
	return null

## All authored acts sorted by id (act_1... -> act_2... -> act_3...):
## stable order for the almanac's Chronicle block.
func get_acts() -> Dictionary:
	_ensure(["acts"])
	return _acts

func get_mystery(id: String) -> MysteryData:
	_ensure(["mysteries"])
	if _mysteries.has(id):
		return _mysteries.get(id)
	GameLog.warn("DataService: Mystery not found: " + id)
	return null

func get_mysteries() -> Dictionary:
	_ensure(["mysteries"])
	return _mysteries


## Resolve the hitbox profile id for a playable character species.
## FAIRNESS RULE (species PvP): every playable species resolves to ONE
## shared profile so no species spawns with a bigger hitbox than
## another. Set `fair_ids` (ids already known to be fair, e.g. all
## species agreeing on hitbox_player) to assert consistency; a species
## deviating from the group logs a fairness error and falls back to the
## group's profile.
func resolve_player_hitbox_profile(species_id: String, fair_ids: Dictionary = {}) -> HitboxProfile:
	_ensure(["species", "hitbox_profiles"])
	var profile_id := "hitbox_player"
	if fair_ids.has("__profile_id"):
		profile_id = str(fair_ids["__profile_id"])
	var sp = get_species(species_id)
	if sp != null:
		var requested = sp.get("hitbox_profile_id")
		if requested != null and not str(requested).is_empty():
			if not fair_ids.is_empty() and str(requested) != profile_id:
				GameLog.error("DataService: SPECIES HITBOX FAIRNESS VIOLATION: species '%s' requests '%s' but playable species share '%s' -- forcing shared profile" % [species_id, str(requested), profile_id])
			else:
				profile_id = str(requested)
	return get_hitbox_profile(profile_id)


## Single resolution path for creature hitboxes: an explicit
## hitbox_profile_id on the data wins; otherwise EnemyData.animation_set
## hints the body plan (wolf -> quadruped beasts, slime -> spheres,
## dummies -> their own tiny profile) and humanoids fall back to
## hitbox_humanoid. No per-consumer fallback code anywhere else.
func get_creature_hitbox_profile(data) -> HitboxProfile:
	_ensure(["hitbox_profiles"])
	var explicit = data.get("hitbox_profile_id") if data != null else null
	if explicit != null and not str(explicit).is_empty():
		return get_hitbox_profile(str(explicit))
	var anim_set = data.get("animation_set") if data != null else null
	match str(anim_set):
		"wolf", "beast", "quadruped":
			return get_hitbox_profile("hitbox_beast_medium")
		"slime":
			return get_hitbox_profile("hitbox_blob")
		_:
			return get_hitbox_profile("hitbox_humanoid")

func get_movement_profiles() -> Dictionary:
	_ensure(["movement_profiles"])
	return _movement_profiles


## Single resolution path for rideable/driveable movement: an explicit
## movement_profile_id on the MountData/VehicleData wins; otherwise the
## mount's kind derives it (GROUND->quadruped, FLYING->aerial,
## AQUATIC->aquatic, GLIDER->glider) and vehicles fall back to
## movement_mechanical. No per-consumer fallback code anywhere else.
func get_mount_movement_profile(mount) -> MovementProfile:
	_ensure(["movement_profiles"])
	var explicit = mount.get("movement_profile_id") if mount != null else null
	if explicit != null and not str(explicit).is_empty():
		return get_movement_profile(str(explicit))
	if mount != null and mount.get("script") != null and str(mount.get("script").resource_path).ends_with("mount_data.gd"):
		var kind = mount.get("kind")
		var derived: String = "movement_quadruped"
		match int(kind):
			1: derived = "movement_aerial"    # MountKind.FLYING
			2: derived = "movement_aquatic"   # MountKind.AQUATIC
			3: derived = "movement_leviathan" # MountKind.SPACE (R44; movement_lunar is S16.4's Lunar Settler)
			4: derived = "movement_glider"    # MountKind.GLIDER (sewn wing)
			_: derived = "movement_quadruped" # MountKind.GROUND
		return get_movement_profile(derived)
	return get_movement_profile("movement_mechanical")

func get_zone(id: String) -> ZoneData:
	_ensure(["zones"])
	if _zones.has(id):
		return _zones.get(id)
	GameLog.warn("DataService: Zone not found: " + id)
	return null

func get_event(id: String) -> EventData:
	_ensure(["events"])
	if _events.has(id):
		return _events.get(id)
	GameLog.warn("DataService: Event not found: " + id)
	return null

func get_furnishing(id: String) -> Resource:
	_ensure(["furnishings"])
	if _furnishings.has(id):
		return _furnishings.get(id)
	GameLog.warn("DataService: Furnishing not found: " + id)
	return null

func get_house(id: String) -> Resource:
	_ensure(["houses"])
	if _houses.has(id):
		return _houses.get(id)
	GameLog.warn("DataService: House not found: " + id)
	return null

func get_all_houses() -> Array:
	_ensure(["houses"])
	return _houses.values()

func get_landmark(id: String) -> Resource:
	_ensure(["landmarks"])
	if _landmarks.has(id):
		return _landmarks.get(id)
	GameLog.warn("DataService: Landmark not found: " + id)
	return null

func get_all_landmarks() -> Array:
	_ensure(["landmarks"])
	return _landmarks.values()

func get_npc(id: String) -> NPCData:
	_ensure(["npcs"])
	if _npcs.has(id):
		return _npcs.get(id)
	GameLog.warn("DataService: NPC not found: " + id)
	return null

func get_status_effect(id: String) -> StatusEffectData:
	_ensure(["status_effects"])
	if _status_effects.has(id):
		return _status_effects.get(id)
	GameLog.warn("DataService: StatusEffect not found: " + id)
	return null

func get_quest(id: String) -> QuestData:
	_ensure(["quests"])
	if _quests.has(id):
		return _quests.get(id)
	GameLog.warn("DataService: Quest not found: " + id)
	return null

func get_gateway(id: String) -> GatewayData:
	_ensure(["gateways"])
	if _gateways.has(id):
		return _gateways.get(id)
	GameLog.warn("DataService: Gateway not found: " + id)
	return null

## Horde event config lookup (data/hordes/*.tres). The HordeDataResolver
## probes for this hook after its convention paths, so catalog-driven
## consumers (and the /horde trigger command's listing) share one source.
## The catalog keys on the resource's id field ("vault_seal"), but
## callers may pass the file-stem form ("horde_vault_seal") -- the
## prefix is normalized away so both naming styles resolve.
func get_horde(id: String):
	_ensure(["hordes"])
	var cid := id.strip_edges().trim_prefix("horde_")
	if _hordes.has(cid):
		return _hordes.get(cid)
	if _hordes.has("horde_" + cid):
		return _hordes.get("horde_" + cid)
	GameLog.warn("DataService: Horde config not found: " + id)
	return null

func get_all_hordes() -> Array:
	_ensure(["hordes"])
	return _hordes.values()

func get_weather_event(id: String):
	_ensure(["weather_events"])
	var cid := id.strip_edges().trim_prefix("weather_")
	if _weather_events.has(cid):
		return _weather_events.get(cid)
	if _weather_events.has("weather_" + cid):
		return _weather_events.get("weather_" + cid)
	GameLog.warn("DataService: Weather event config not found: " + id)
	return null

func get_all_weather_events() -> Array:
	_ensure(["weather_events"])
	return _weather_events.values()

func get_dialogue_variant(id: String):
	_ensure(["dialogue_variants"])
	return _dialogue_variants.get(id)

func get_all_dialogue_variants() -> Array:
	_ensure(["dialogue_variants"])
	return _dialogue_variants.values()

func get_spawn_table(id: String):
	_ensure(["spawn_tables"])
	var sid := id.strip_edges().trim_prefix("spawn_")
	if _spawn_tables.has(sid):
		return _spawn_tables.get(sid)
	if _spawn_tables.has("spawn_" + sid):
		return _spawn_tables.get("spawn_" + sid)
	GameLog.warn("DataService: Spawn table not found: " + id)
	return null

## A world's authored placements (#192). Null when the world has no record or
## the record does not validate -- the caller must refuse by name, never invent
## a roster.
func get_world_content(world_id: String) -> WorldContentData:
	_ensure(["world_content"])
	var wid := world_id.strip_edges()
	if _world_content.has(wid):
		var record = _world_content[wid]
		if record is WorldContentData and (record as WorldContentData).is_valid():
			return record
		GameLog.warn("DataService: world content for '%s' is malformed" % wid)
		return null
	GameLog.warn("DataService: no world content record for '%s'" % wid)
	return null

func get_all_world_content() -> Array:
	_ensure(["world_content"])
	return _world_content.values()

## The authored lore row for one zone, searched across every world_content
## record (T125). One reader for the arrival readout and the Chronicle reader,
## so the two can never show different words for the same place.
func get_lore_for_zone(zone_id: String) -> Dictionary:
	_ensure(["world_content"])
	var zid := zone_id.strip_edges()
	if zid == "":
		return {}
	for rec in _world_content.values():
		if rec == null or not (rec is WorldContentData):
			continue
		var row: Dictionary = (rec as WorldContentData).lore_for_zone(zid)
		if not row.is_empty():
			return row
	return {}

## The authored lore row for one BiomeBand record, searched across every
## world_content record (T125).
func get_lore_for_band(band_id: String) -> Dictionary:
	_ensure(["world_content"])
	var bid := band_id.strip_edges()
	if bid == "":
		return {}
	for rec in _world_content.values():
		if rec == null or not (rec is WorldContentData):
			continue
		var row: Dictionary = (rec as WorldContentData).lore_for_band(bid)
		if not row.is_empty():
			return row
	return {}

## The authored lore row for any standable place id -- a zone id or a band id.
func get_lore_for_place(place_id: String) -> Dictionary:
	var row := get_lore_for_zone(place_id)
	if not row.is_empty():
		return row
	return get_lore_for_band(place_id)


## A short spoken detail taken from a place's own lore row (T126): the first
## clause of `overview`, trimmed and lowercased at the head so a speaker can
## name it in a line without copying the prose into the variant table.
func get_lore_detail(place_id: String) -> String:
	var row: Dictionary = get_lore_for_place(place_id)
	var text := str(row.get("overview", "")).strip_edges()
	if text == "":
		return ""
	var dot := text.find(". ")
	if dot > 0:
		text = text.substr(0, dot)
	text = text.trim_suffix(".")
	for sep in [", ", "; ", " -- "]:
		var cut := text.find(sep)
		if cut >= 20:
			text = text.substr(0, cut)
			break
	text = text.strip_edges()
	if text == "":
		return ""
	return text.substr(0, 1).to_lower() + text.substr(1)

## A short spoken clause naming one true detail of a place for a callback line
## (T151): the place's own lore overview, trimmed so a speaker can name it
## beside the place title without quoting the whole row. Empty when the place
## has no lore row.
func get_place_detail(place_id: String) -> String:
	var detail := get_lore_detail(place_id)
	if detail == "":
		return ""
	var best := -1
	for sep in [", where ", " where ", ", cut ", ", its ", ", fed ", ", widened ", ", kept ", ", held ", ", loud ", " that ", " and ", ", "]:
		var cut := detail.find(sep)
		if cut >= 18 and (best < 0 or cut < best):
			best = cut
	if best > 0:
		detail = detail.substr(0, best)
	return detail.strip_edges().trim_suffix(",").trim_suffix(".").strip_edges()

## Every authored lore row in authored record order, as normalized copies.
func get_all_lore() -> Array:
	_ensure(["world_content"])
	var out: Array = []
	for rec in _world_content.values():
		if rec == null or not (rec is WorldContentData):
			continue
		out.append_array((rec as WorldContentData).lore_plan())
	return out

## The first authored lore place not in the walked set, or {} when every
## place is walked (T134). Same order as the Codex lorePlaces(): world_content
## records in authored order, then each record's lore rows.
func next_unwalked_place(visited_ids: Array) -> Dictionary:
	var walked: Dictionary = {}
	for pid in visited_ids:
		walked[str(pid)] = true
	for row in get_all_lore():
		var place_id := str(row.get("zone_id", ""))
		if place_id == "":
			place_id = str(row.get("band_id", ""))
		if place_id == "" or walked.has(place_id):
			continue
		return {"place_id": place_id, "title": str(row.get("title", place_id))}
	return {}

## The one-line next-place hint (T134), word for word the Codex hint.
func next_unwalked_hint(visited_ids: Array) -> String:
	var next: Dictionary = next_unwalked_place(visited_ids)
	if next.is_empty():
		return "Every place here is walked."
	return "Next unwalked: %s" % str(next.get("title", ""))

func get_all_spawn_tables() -> Array:
	_ensure(["spawn_tables"])
	return _spawn_tables.values()

## Get all of a type
func get_all_skills() -> Array:
	_ensure(["skills"])
	return _skills.values()

## Every shared verb -- a skill authored under data/skills/general/ with no
## required_class -- id-sorted for a deterministic skillbar. These are the
## verbs every class starts with, ahead of its own kit.
##
## Two filters, and both are needed: the FAMILY (the directory) keeps enemy
## and zone kits out, and required_class == "" keeps a general skill that
## was given a class tag from becoming a verb the other classes can never
## cast. test_general_skills pins both directions.
func get_general_skills() -> Array:
	_ensure(["skills"])
	var out: Array = []
	for sk in _general_skills.values():
		if str(sk.required_class) == "":
			out.append(sk)
	out.sort_custom(func(a, b): return str(a.id) < str(b.id))
	return out

func get_all_items() -> Array:
	_ensure(["items"])
	return _items.values()

func get_all_enemies() -> Array:
	_ensure(["enemies"])
	return _enemies.values()

func get_all_classes() -> Array:
	_ensure(["classes"])
	return _classes.values()

func get_all_species() -> Array:
	_ensure(["species"])
	return _species.values()

func get_all_factions() -> Array:
	_ensure(["factions"])
	return _factions.values()

func get_all_zones() -> Array:
	_ensure(["zones"])
	return _zones.values()

func get_territory(id: String) -> Resource:
	_ensure(["territories"])
	if _territories.has(id):
		return _territories.get(id)
	GameLog.warn("DataService: Territory not found: " + id)
	return null

func get_all_territories() -> Array:
	_ensure(["territories"])
	return _territories.values()

func get_all_events() -> Array:
	_ensure(["events"])
	return _events.values()

func get_all_furnishings() -> Array:
	_ensure(["furnishings"])
	return _furnishings.values()

func get_all_npcs() -> Array:
	_ensure(["npcs"])
	return _npcs.values()

func get_all_status_effects() -> Array:
	_ensure(["status_effects"])
	return _status_effects.values()

func get_all_quests() -> Array:
	_ensure(["quests"])
	return _quests.values()

func get_achievement(id: String) -> AchievementData:
	_ensure(["achievements"])
	if _achievements.has(id):
		return _achievements.get(id)
	GameLog.warn("DataService: Achievement not found: " + id)
	return null

func get_all_titles() -> Array:
	_ensure(["titles"])
	return _titles.values()


func get_all_achievements() -> Array:
	_ensure(["achievements"])
	return _achievements.values()

func get_all_gateways() -> Array:
	_ensure(["gateways"])
	return _gateways.values()

## Reload data (for development)
func reload_all() -> void:
	_loaded = false
	_cat_loaded.clear()
	_skills.clear()
	_general_skills.clear()
	_items.clear()
	_weapons.clear()
	_armors.clear()
	_consumables.clear()
	_resources.clear()
	_misc.clear()
	_enemies.clear()
	_models.clear()
	_balance.clear()
	_classes.clear()
	_species.clear()
	_factions.clear()
	_zones.clear()
	_territories.clear()
	_events.clear()
	_furnishings.clear()
	_npcs.clear()
	_status_effects.clear()
	_quests.clear()
	_achievements.clear()
	_gateways.clear()
	_titles.clear()
	_security_gates.clear()
	_dialogue_variants.clear()
	load_all_data()

## Reload specific category
func reload_category(category: String) -> void:
	match category:
		"skills":
			_skills.clear()
			load_skills()
		"items":
			_items.clear()
			_weapons.clear()
			_armors.clear()
			_consumables.clear()
			_resources.clear()
			_misc.clear()
			load_items()
		"enemies":
			_enemies.clear()
			load_enemies()
		"models":
			_models.clear()
			load_models()
		"balance":
			_balance.clear()
			load_balance()
		"classes":
			_classes.clear()
			load_classes()
		"species":
			_species.clear()
			load_species()
		"factions":
			_factions.clear()
			load_factions()
		"currencies":
			_currencies.clear()
			load_currencies()
		"mounts":
			_mounts.clear()
			load_mounts()
		"vehicles":
			_vehicles.clear()
			load_vehicles()
		"zones":
			_zones.clear()
			load_zones()
		"territories":
			_territories.clear()
			load_territories()
		"npcs":
			_npcs.clear()
			load_npcs()
		"status_effects":
			_status_effects.clear()
			load_status_effects()
		"quests":
			_quests.clear()
			load_quests()
		"achievements":
			_achievements.clear()
			load_achievements()
		"gateways":
			_gateways.clear()
			load_gateways()
		"security_gates":
			_security_gates.clear()
			load_security_gates()
		_:
			GameLog.warn("DataService: Unknown category: " + category)
			return
	_cat_loaded[category] = true

## Get counts
func get_counts() -> Dictionary:
	_ensure(RelationFamilies.CATEGORIES)
	return {
		"skills": _skills.size(),
		"items": _items.size(),
		"enemies": _enemies.size(),
		"models": _models.size(),
		"balance": _balance.size(),
		"classes": _classes.size(),
		"species": _species.size(),
		"factions": _factions.size(),
		"zones": _zones.size(),
		"npcs": _npcs.size(),
		"currencies": _currencies.size(),
		"mounts": _mounts.size(),
		"vehicles": _vehicles.size(),
		"status_effects": _status_effects.size(),
		"quests": _quests.size(),
		"achievements": _achievements.size(),
		"gateways": _gateways.size(),
		"security_gates": _security_gates.size(),
		"dialogue_variants": _dialogue_variants.size()
	}

## Construct a SkillBook from a loot-table item_id string (book_<skill_id>_<tier>).
## tier names: common/rare/epic/legendary/mythic -> upgrade_level 1..5.
func _create_skill_book_from_id(item_id: String) -> Item:
	_ensure(["skills"])
	var parts := item_id.split("_")
	if parts.size() < 3:
		return null
	var tier_str := parts[parts.size() - 1]
	var skill_id := "_".join(parts.slice(1, parts.size() - 1))
	if not GameTier.is_valid(tier_str):
		return null
	var upgrade_level: int = GameTier.level_of(tier_str)

	# Mirror SkillAcademyService's catalog gate: a book only exists for an
	# UPGRADABLE skill, so a signature id resolves to no item at all.
	var skill: SkillSchema = _skills.get(skill_id)
	if skill == null or not skill.upgradable:
		return null
	var display_name: String = skill.display_name

	return SkillBook.create(skill_id, upgrade_level, display_name)
