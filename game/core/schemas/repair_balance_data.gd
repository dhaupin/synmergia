## RepairBalanceData - the blacksmith's REPAIR PRICING (#184, from
## labs/data-engine-separation.md sec. 11).
##
## `blacksmith_service.gd` used to own this table as six `@export` defaults
## plus a matched rarity ladder in code. The forge record
## (`forge_balance.tres`) owns the UPGRADE gamble, not pricing, so this is its
## own record: a designer tunes repair costs here without touching the
## service, and the service keeps the eligibility gate and the arithmetic.
##
## Two ladders, both indexed by the item's own enum so the vocabulary stays in
## the schema and only the numbers live here:
##   category_multipliers[Item.ItemCategory] -- weapons cost more to fix,
##     accessories less; the three repairable classes are the ones that matter
##     and the rest are authored at 1.0 so no category is a hole.
##   rarity_multipliers[Item.Rarity] -- a mythic blade is not repaired at
##     common prices.
##
## There is no in-code fallback table: the arrays start EMPTY and `is_valid()`
## refuses a record that does not cover every rung, so a missing record means
## the blacksmith REFUSES the repair instead of silently pricing at zero.
extends Resource
class_name RepairBalanceData

const DATA_ID: String = "repair_balance"

@export var id: String = DATA_ID

## Gold per point of missing durability, before the class and rarity rungs.
@export var base_cost_per_durability: float = 0.0

## Index == Item.ItemCategory (WEAPON, ARMOR, ACCESSORY, ... TABLET).
@export var category_multipliers: Array[float] = []

## Index == Item.Rarity (COMMON, RARE, EPIC, LEGENDARY, MYTHIC).
@export var rarity_multipliers: Array[float] = []

## Bulk repair: this many items earns `bulk_discount` off the total.
@export var bulk_threshold: int = 0
@export var bulk_discount: float = 0.0

## The installed record (the ScopeBand pattern): a static install point so
## script-mode callers read the SAME table the service prices with. Pushed by
## DataService.load_balance().
static var _current: RepairBalanceData = null


static func install(record: RepairBalanceData) -> bool:
	if record == null or not record.is_valid():
		return false
	_current = record
	return true


static func current() -> RepairBalanceData:
	return _current


## The class multiplier, or -1.0 when the category is not authored.
func category_multiplier(category: int) -> float:
	return _rung(category_multipliers, category)


## The rarity multiplier, or -1.0 when the rung is not authored.
func rarity_multiplier(rarity: int) -> float:
	return _rung(rarity_multipliers, rarity)


func _rung(ladder: Array[float], index: int) -> float:
	if index < 0 or index >= ladder.size():
		return -1.0
	var m: float = float(ladder[index])
	return m if m > 0.0 else -1.0


## Structural gate: a positive base, every category and rarity rung authored,
## a real bulk threshold, and a discount that is a discount.
func is_valid() -> bool:
	if base_cost_per_durability <= 0.0:
		return false
	if category_multipliers.size() != ITEM_CATEGORY_RUNGS:
		return false
	if rarity_multipliers.size() != ITEM_RARITY_RUNGS:
		return false
	for m in category_multipliers:
		if float(m) <= 0.0:
			return false
	for m in rarity_multipliers:
		if float(m) <= 0.0:
			return false
	if bulk_threshold < 1:
		return false
	if bulk_discount < 0.0 or bulk_discount >= 1.0:
		return false
	return true


## Item.ItemCategory rungs (WEAPON .. TABLET) and Item.Rarity rungs
## (COMMON .. MYTHIC). A test pins both counts against the item schema, so
## adding an enum rung fails loudly instead of leaving an unpriced class.
const ITEM_CATEGORY_RUNGS: int = 11
const ITEM_RARITY_RUNGS: int = 5
