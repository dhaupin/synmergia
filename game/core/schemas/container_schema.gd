## ContainerSchema - container BEHAVIOUR: slots-at-tier, expansion steps, grid.
##
## This file used to carry two more copies of the catalog (`BASE_CONFIG`) and
## of the tier ladder (`EXPANSION_COSTS`) beside data/containers/container_configs.tres
## and ContainerConfigData's own defaults (#181). Both copies are gone: the
## RECORD owns the rows and the ladder, this schema owns the behaviour
## (summing tiers, clamping at max_slots, grid derivation).
##
## A missing record is a NAMED REFUSAL, never a guessed default: the config
## getters return {} and `get_total_slots()` returns -1.
##
## THE CEILING IS WHAT THE LADDER CAN REACH. The tier ladder is shared by every
## row, so a row's `max_tier` cannot exceed the ladder's length and its
## `max_slots` cannot exceed base + the ladder's slots for that many tiers.
## ContainerConfigData refuses a record that breaks the law (`validation_error()`
## names it), and the behaviour here refuses to SELL past the ladder even if a
## bad record got in: `can_expand()` is bounded by the ladder, because a tier
## with no price is not a tier (get_expansion_info() returns {} past it).
##
## Usage:
##   var schema := ContainerSchema.new()
##   schema.init(ContainerType.INVENTORY, 2)
##   var slots = schema.get_total_slots()

extends Resource
class_name ContainerSchema

const ContainerConfigData = preload("res://core/schemas/container_config_data.gd")

## Container types
enum ContainerType {
	INVENTORY,
	BANK,
	GUILD_VAULT,
	HOUSE_STORAGE,
	MOUNT_INVENTORY,
	EQUIPMENT_SLOTS
}



## ============================================================================
## INSTANCE DATA
## ============================================================================

## Current container type. Plain int: the authored catalog carries its own
## mirror of the enum (ContainerConfigData.ContainerType), and Godot will not
## accept one named enum where the other is annotated. The VALUES are the
## contract; the row lookup is by int, so both spellings resolve.
var container_type: int = ContainerType.INVENTORY

## Expansion tier purchased
var expansion_tier: int = 0

## Instance ID (for multi-instance containers like houses)
var instance_id: String = ""

## ============================================================================
## INITIALIZATION
## ============================================================================

## Initialize from container type
func init(container_type: int, expansion_tier: int = 0, instance_id: String = "") -> void:
	self.container_type = container_type
	self.expansion_tier = expansion_tier
	self.instance_id = instance_id

## Initialize from player data (for inventory)
static func from_player_data(data: Dictionary) -> ContainerSchema:
	var schema := ContainerSchema.new()
	schema.init(ContainerType.INVENTORY, data.get("inventory_expansion_tier", 0))
	return schema

## Initialize from guild data
static func from_guild_data(data: Dictionary, guild_id: String) -> ContainerSchema:
	var schema := ContainerSchema.new()
	schema.init(ContainerType.GUILD_VAULT, data.get("vault_expansion_tier", 0), guild_id)
	return schema

## ============================================================================
## CONFIGURATION ACCESS
## ============================================================================

## The authored row for a container type, or {} when the record is silent.
static func get_base_config(container_type: int) -> Dictionary:
	return ContainerConfigData.get_container(int(container_type))

## Get current configuration
func get_config() -> Dictionary:
	return get_base_config(container_type)

## Get base slots (-1 refusal when the record declares nothing)
func get_base_slots() -> int:
	var config := get_config()
	return int(config.get("base_slots", -1)) if not config.is_empty() else -1

## Get maximum slots (-1 refusal)
func get_max_slots() -> int:
	var config := get_config()
	return int(config.get("max_slots", -1)) if not config.is_empty() else -1

## Get total slots (base + every tier up to the purchased one, clamped at the
## row's own ceiling). -1 when there is no record.
func get_total_slots() -> int:
	var base := get_base_slots()
	var top := get_max_slots()
	if base < 0 or top < 0:
		return -1
	var ladder: Array = ContainerConfigData.get_ladder()
	for i in range(mini(maxi(0, expansion_tier), ladder.size())):
		base += int(ladder[i].get("slots", 0))
	return mini(base, top)

## Get remaining expandable slots
func get_remaining_expansion() -> int:
	return get_max_slots() - get_total_slots()

## Get grid dimensions
func get_grid_cols() -> int:
	return get_config().get("grid_cols", 6)

func get_grid_rows() -> int:
	var total = get_total_slots()
	if total < 0:
		return 0
	var cols = get_grid_cols()
	return ceili(float(total) / float(cols))

## ============================================================================
## EXPANSION
## ============================================================================

## Get expansion tier info ({} = no record or no such tier)
func get_expansion_info(tier: int) -> Dictionary:
	var ladder: Array = ContainerConfigData.get_ladder()
	if tier < 0 or tier >= ladder.size():
		return {}
	return ladder[tier]

## Get next expansion cost
func get_next_expansion_cost() -> Dictionary:
	return get_expansion_info(expansion_tier)

## Get expansion tier count (-1 refusal)
func get_max_expansion_tier() -> int:
	var config := get_config()
	return int(config.get("max_tier", -1)) if not config.is_empty() else -1

## Check if can expand (a missing record never grants an expansion). Bounded by
## the ladder as well as by the row: a tier the ladder does not price cannot be
## bought, or the panel offers a purchase whose cost is -1.
func can_expand() -> bool:
	var top := get_max_expansion_tier()
	if top <= 0:
		return false
	var ladder: Array = ContainerConfigData.get_ladder()
	if ladder.is_empty():
		return false
	return expansion_tier < mini(top, ladder.size())


## Why a container TYPE's row cannot be honoured, by name ("" = it is fine).
## This is the behaviour-level twin of ContainerConfigData.validation_error(),
## for a consumer that wants to say what is wrong with the row it was handed
## instead of only refusing it.
static func row_refusal(container_type: int) -> String:
	var config := get_config_for(container_type)
	if config.is_empty():
		return "no container row for type %d" % container_type
	var base: int = int(config.get("base_slots", -1))
	var top: int = int(config.get("max_slots", -1))
	if base < 0 or top < base:
		return "container row %d: max_slots below base_slots" % container_type
	var ladder: Array = ContainerConfigData.get_ladder()
	if ladder.is_empty():
		return "no expansion ladder"
	var max_tier: int = maxi(0, int(config.get("max_tier", 0)))
	if max_tier > ladder.size():
		return "container row %d: max_tier %d exceeds the %d-tier ladder" % [container_type, max_tier, ladder.size()]
	var reachable: int = base
	for i in range(mini(max_tier, ladder.size())):
		reachable += int(ladder[i].get("slots", 0))
	if top > reachable:
		return "container row %d: max_slots %d is unreachable (ceil %d)" % [container_type, top, reachable]
	return ""


## Row lookup for the helpers above (same one get_config() uses).
static func get_config_for(container_type: int) -> Dictionary:
	return ContainerConfigData.get_container(int(container_type))

## Check if stacking allowed
func allows_stacking() -> bool:
	return get_config().get("allow_stack", false)

## Get max stack size
func get_max_stack() -> int:
	return get_config().get("max_stack", 1)

## ============================================================================
## SERIALIZATION
## ============================================================================

## Serialize to dictionary
func to_dict() -> Dictionary:
	return {
		"container_type": container_type,
		"expansion_tier": expansion_tier,
		"instance_id": instance_id
	}

## Deserialize from dictionary
static func from_dict(data: Dictionary) -> ContainerSchema:
	var schema := ContainerSchema.new()
	schema.container_type = data.get("container_type", ContainerType.INVENTORY)
	schema.expansion_tier = data.get("expansion_tier", 0)
	schema.instance_id = data.get("instance_id", "")
	return schema

## ============================================================================
## UI HELPERS
## ============================================================================

## Get display name
func get_display_name() -> String:
	return get_config().get("name", "Container")

## Get icon path
func get_icon_path() -> String:
	return get_config().get("icon", "")

## Get sort order
func get_sort_order() -> int:
	return get_config().get("sort_order", 99)
