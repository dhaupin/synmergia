## ContainerConfigData - the AUTHORED container catalog (#181).
##
## OWNERSHIP DECISION (settled here, because the issue left it open):
##
##   * This record is the ONE owner of every container row -- name, base and
##     max slots, grid, stacking, permissions, extras -- AND of the expansion
##     tier ladder (slots added, currency, base cost per tier).
##   * The LIVE capacity owner is the mounted `InventoryComponent` for the
##     player's slots, and `SlotService` for slot containers generally. BOTH
##     read this record now, so `InventoryComponent.get_total_slots()` and the
##     size `SlotService.open_container` reports equal what the record
##     declares. That equality is the bug #181 closed.
##   * `GameConfig.Inventory`'s 20 / 12 / 98 were a FOURTH copy, and its
##     `BANK_SLOTS` had no reader at all while the component hardcoded 98
##     beside it. The component reads the record's rows instead.
##
## Before this, the rows existed THREE times (ContainerSchema.BASE_CONFIG, a
## default dictionary here, and data/containers/container_configs.tres) and
## the ladder TWICE (ContainerSchema.EXPANSION_COSTS and this file's
## DEFAULT_EXPANSION_COSTS) -- while the .tres said, in its own header, that
## expansion costs were "fixed in container_config_data.gd". Three owners for
## one table.
##
## NOTES THAT USED TO LIVE IN THE .tres (they cannot live there: Godot 4.7's
## .tres parser reads a trailing '#' block as Variant content and refuses the
## file -- `Parse Error: Unexpected identifier` -- and a '#' line immediately
## BEFORE a multi-line value silently swallows that value instead):
##
##   * A '#' line above a multi-line value makes the property load EMPTY with
##     no error. That is how this record's rows never reached the game while
##     the code fallback was the live catalog.
##   * The ceilings shrank (bank 400 -> 220, guild vault 800 -> 320, house
##     200 -> 170) because the ladder is SHARED and has ten tiers of 12 slots:
##     120 extra slots is the most any row can buy. The old numbers were
##     authored as if each row had its own ladder (bank max_tier 25 implied
##     300 slots), advertising capacity nobody could unlock and a tier nobody
##     could price. Nothing a player could actually do changed.
##   * The law: max_tier <= the ladder's length, and max_slots <= base_slots +
##     the ladder's slots for max_tier tiers. `validation_error()` names the
##     breach and install() refuses the record, so it cannot drift back.
##
## NO FALLBACK CATALOG. A missing or malformed record means:
##   * `load_config()` / `current()` return null,
##   * `get_container()` returns {} (SlotService.open_container already
##     refuses a type with no config, by name),
##   * `get_expansion_cost()` / `get_slots_for_tier()` return -1.
## A default dictionary "just in case" is exactly what this issue deleted.
##
## Usage:
##   var data := ContainerConfigData.load_config()   # null when absent
##   var config: Dictionary = ContainerConfigData.get_container(ContainerType.INVENTORY)

extends Resource
class_name ContainerConfigData

const DATA_ID: String = "container_configs"

## Container types. Mirrors ContainerSchema.ContainerType's order; kept here
## so this record can be read with no dependency on the behaviour schema.
enum ContainerType {
	INVENTORY = 0,
	BANK = 1,
	GUILD_VAULT = 2,
	HOUSE_STORAGE = 3,
	MOUNT_INVENTORY = 4,
	EQUIPMENT_SLOTS = 5,
	LOOT = 6,
	SHOP = 7,
	TRADE = 8,
}

@export var id: String = DATA_ID

## type -> row. Authored in data/containers/container_configs.tres.
## A row reads: name, base_slots, max_slots, max_tier, allow_stack, max_stack,
## grid_cols, grid_rows, sort_order, icon, expandable, tradable,
## requires_permission (+ per-type extras: permission_levels, owner_only,
## temporary, auto_close_distance, is_vendor, two_sided).
@export var containers: Dictionary = {}

## The tier ladder, in purchase order. Each row: slots added, currency, cost.
@export var expansion_costs: Array = []

const RECORD_PATH: String = "res://data/containers/container_configs.tres"

static var _current: ContainerConfigData = null
## One resolution attempt, ever. This is NOT a fallback catalog: the only
## thing it can ever resolve is the authored .tres, so a script-mode reader
## (SlotService in a probe, a tool without DataService) sees the same rows a
## booted game does. A missing or malformed file still refuses, and an
## explicit `install()` marks the record resolved so a later clear stays
## cleared.
static var _resolved: bool = false


## Install a validated record. A malformed record is refused and the previous
## record is kept -- a half-loaded catalog is worse than an old one.
static func install(record: ContainerConfigData) -> bool:
	if record == null or not record.is_valid():
		return false
	_current = record
	_resolved = true
	return true


## The authored record, resolved once from data/containers/container_configs.tres
## when nothing installed it (script-mode readers).
static func _resolve() -> ContainerConfigData:
	if _current != null or _resolved:
		return _current
	_resolved = true
	if ResourceLoader.exists(RECORD_PATH):
		var record = ResourceLoader.load(RECORD_PATH)
		if record != null and record.has_method("is_valid") and record.is_valid():
			_current = record
	return _current


static func current() -> ContainerConfigData:
	return _resolve()


## Back-compat name (callers used `load_config()`); now it reads the authored
## record instead of returning a built-in copy, and null is a real refusal.
static func load_config() -> ContainerConfigData:
	return _resolve()


## Why a record is REFUSED, by name ("" means it is valid). `is_valid()` is
## the boolean face of this query; install() goes through both.
func validation_error() -> String:
	if containers.is_empty():
		return "no container rows"
	var ladder_size: int = expansion_costs.size()
	for ct in containers.keys():
		if not (ct is int) or int(ct) < 0 or int(ct) >= ContainerType.size():
			return "container type out of range: %s" % str(ct)
		var row = containers[ct]
		if not (row is Dictionary):
			return "container row %s is not a dictionary" % str(ct)
		if str(row.get("name", "")).is_empty():
			return "container row %s has no name" % str(ct)
		var base: int = int(row.get("base_slots", -1))
		var top: int = int(row.get("max_slots", -1))
		if base < 0 or top < base:
			return "container row %s: max_slots %d is below base_slots %d" % [str(ct), top, base]
		if int(row.get("grid_cols", 0)) <= 0:
			return "container row %s has no grid columns" % str(ct)
		# THE CEILING LAW. The ladder is SHARED, so a row can neither advertise
		# a tier the ladder does not author nor a slot ceiling the ladder cannot
		# reach. Bank max_tier 25 / max_slots 400 beside a ten-tier ladder was
		# exactly that: nine tiers nobody could buy and 180 slots nobody could
		# unlock, which the expansion panel was free to offer at a price of -1.
		var max_tier: int = maxi(0, int(row.get("max_tier", 0)))
		if max_tier > ladder_size:
			return "container row %s: max_tier %d exceeds the %d-tier ladder" % [str(ct), max_tier, ladder_size]
		var reachable: int = base
		var buyable: int = mini(max_tier, ladder_size)
		for i in range(buyable):
			reachable += int(expansion_costs[i].get("slots", 0))
		if top > reachable:
			return "container row %s: max_slots %d is unreachable (base %d + %d tiers = %d)" % [str(ct), top, base, buyable, reachable]
	if expansion_costs.is_empty():
		return "no expansion tier ladder"
	for i in range(expansion_costs.size()):
		var tier = expansion_costs[i]
		if not (tier is Dictionary):
			return "expansion tier %d is not a dictionary" % i
		if int(tier.get("slots", 0)) <= 0:
			return "expansion tier %d adds no slots" % i
		if int(tier.get("base_cost", 0)) <= 0:
			return "expansion tier %d has no cost" % i
	return ""


func is_valid() -> bool:
	return validation_error().is_empty()


## ============================================================================
## STATIC ACCESSORS
## ============================================================================

## One container row, or {} when there is no record (or no such type): the
## callers that read config refuse on an empty row rather than invent one.
static func get_container(container_type: int) -> Dictionary:
	var data := _resolve()
	if data == null:
		return {}
	return data.containers.get(container_type, {})


## Gold (or the row's currency) for one expansion tier, or -1 for a refusal
## (no record, or a tier the ladder does not author).
static func get_expansion_cost(container_type: int, tier: int) -> int:
	var data := _resolve()
	if data == null or tier < 0 or tier >= data.expansion_costs.size():
		return -1
	return int(data.expansion_costs[tier].get("base_cost", -1))


## Slots for a container at an expansion tier (base + every tier up to it),
## or -1 when there is no record.
static func get_slots_for_tier(container_type: int, tier: int) -> int:
	var config := get_container(container_type)
	if config.is_empty():
		return -1
	var data := _resolve()
	var base: int = int(config.get("base_slots", 0))
	var top: int = int(config.get("max_slots", base))
	var steps: int = maxi(0, tier)
	for i in range(mini(steps, data.expansion_costs.size())):
		base += int(data.expansion_costs[i].get("slots", 0))
	return mini(base, top)


static func is_expandable(container_type: int) -> bool:
	var config := get_container(container_type)
	return config.is_empty() == false and bool(config.get("expandable", false))


static func allows_stacking(container_type: int) -> bool:
	var config := get_container(container_type)
	return config.is_empty() == false and bool(config.get("allow_stack", false))


static func get_max_stack(container_type: int) -> int:
	var config := get_container(container_type)
	return int(config.get("max_stack", 1)) if not config.is_empty() else 0


## The declared capacity of a container type, or -1 when the record is silent.
static func get_base_slots(container_type: int) -> int:
	var config := get_container(container_type)
	return int(config.get("base_slots", -1)) if not config.is_empty() else -1


## The ladder itself (rows of {slots, currency, base_cost}); [] with no record.
static func get_ladder() -> Array:
	var data := _resolve()
	return data.expansion_costs.duplicate(true) if data != null else []


## ============================================================================
## INSTANCE METHODS
## ============================================================================

## Get all container types
func get_all_types() -> Array:
	return containers.keys()

## Get containers sorted by sort_order
func get_sorted_containers() -> Array:
	var sorted: Array = []
	for ct in containers:
		sorted.append({"type": ct, "config": containers[ct]})
	sorted.sort_custom(func(a, b):
		return a["config"].get("sort_order", 99) < b["config"].get("sort_order", 99)
	)
	return sorted

## Validate container type
func is_valid_type(container_type: int) -> bool:
	return containers.has(container_type)

## Get display name
func get_display_name(container_type: int) -> String:
	var config: Dictionary = containers.get(container_type, {})
	return str(config.get("name", "Unknown"))
