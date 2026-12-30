## LootTable - Drop tables for enemies and containers
## Defines what items/currency can drop and their probabilities
## entries and currency_drops are exported arrays -- .tres files define them declaratively
extends Resource
class_name LootTable

# Loot table metadata
@export var id: String = ""
@export var name: String = ""
@export var description: String = ""

# Drop configuration -- serializable arrays for .tres files
@export var entries: Array[Dictionary] = []
## The CurrencyData record this table's currency rows pay ("" = the default
## wallet). The currency identity lives once on the record; each row in
## `currency_drops` carries only amounts and rates.
@export var currency_id: String = ""
@export var currency_drops: Array[Dictionary] = []

# Drop rate modifiers
@export var base_drop_chance: float = 1.0
@export var bonus_drop_per_level: float = 0.01
@export var max_bonus_drop: float = 0.5

# Loot rules
@export var auto_loot: bool = false
@export var share_loot: bool = true
@export var need_before_greed: bool = false

# Table-level constraints
@export var min_items_dropped: int = 0
@export var max_items_dropped: int = 10
@export var level: int = 1

# Rarity weights
@export var rarity_weights: Dictionary = {
	"COMMON": 1.0,
	"RARE": 0.2,
	"EPIC": 0.05,
	"LEGENDARY": 0.01,
	"MYTHIC": 0.002
}

func _init() -> void:
	if id == "":
		id = name.to_lower().replace(" ", "_")

## Get guaranteed drops only
func get_guaranteed_drops() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for d in entries:
		if d.get("is_guaranteed", false):
			result.append(d)
	return result

## Get conditional drops for a context
func get_conditional_drops(context: Dictionary = {}) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for d in entries:
		var conditions: Array = d.get("conditions", [])
		if conditions.is_empty():
			continue
		var meets_all := true
		for c in conditions:
			if not context.get(c, false):
				meets_all = false
				break
		if meets_all:
			result.append(d)
	return result

## The fewest things this table can legally pay.
##
## The floor is the authored `min_items_dropped` plus every row authored
## `is_guaranteed` -- items and currency both count, because either one is
## something the player can pick up. The roll cannot land below this: the
## opening chance decides whether the table rolls ABOVE its floor, a forced
## pick ignores its row rate, and a guaranteed row ignores the opening roll.
##
## A floor of 0 means "may legitimately pay nothing", which is honest for
## chaff and a lie for a boss. `test_loot_floors` reads this one answer
## instead of re-deriving the floor from the entries, so the law and the roll
## cannot drift apart.
func guaranteed_floor() -> int:
	var count := maxi(0, min_items_dropped)
	for d in entries:
		if d.get("is_guaranteed", false):
			count += 1
	for c in currency_drops:
		if c.get("is_guaranteed", false):
			count += 1
	return count


## Calculate drop chance with level scaling
func calculate_drop_chance(player_level: int) -> float:
	var bonus := mini((player_level - level) * bonus_drop_per_level, max_bonus_drop)
	return mini(base_drop_chance + bonus, 1.0)

## Roll for drops. `drop_multiplier` is the global event drop bonus
## (data/events drop_rate_multiplier, 1.0 by default): it scales the base
## drop chance AND each per-entry drop rate, each clamped to 1.0 so a
## 2x weekend can never exceed certainty. Guaranteed entries ignore it.
func roll_drop(rng: RandomNumberGenerator = null, drop_multiplier: float = 1.0) -> Dictionary:
	if rng == null:
		rng = RandomNumberGenerator.new()
		rng.randomize()

	var result := {
		"items": [],
		"currency": {},
		"rolled": false,
		"got_any": false
	}

	var chance := minf(base_drop_chance * drop_multiplier, 1.0)
	# `min_items_dropped` is a FLOOR, so it cannot sit behind the table's base
	# chance OR behind a row's own drop_rate. It used to do both, and the two
	# failures looked exactly like bad luck: a table authored at min 1 still paid
	# nothing when the chance did not open, and the one pick the floor granted
	# could fail its row's 0.10 rate. Two full vault boss kills produced zero
	# items that way, which hid a deposit path behind an empty roll. The opening
	# roll now decides whether the table rolls ABOVE its floor; the floor is
	# unconditional, and its first `floor_items` picks ignore the row rate.
	var floor_items := maxi(0, min_items_dropped)
	var opened := rng.randf() <= chance
	if opened or floor_items > 0:
		result.rolled = true

		for d in entries:
			if d.get("is_guaranteed", false):
				var qty := rng.randi_range(d.get("min_quantity", 1), d.get("max_quantity", 1))
				result.items.append({"item_id": d.get("item_id", ""), "quantity": qty})
				result.got_any = true

		if not entries.is_empty():
			var picks := rng.randi_range(min_items_dropped, max_items_dropped) if opened else floor_items
			var n := mini(entries.size(), maxi(floor_items, picks))
			for i in range(n):
				var d: Dictionary = entries[rng.randi() % entries.size()]
				var forced := i < floor_items
				if forced or rng.randf() <= minf(float(d.get("drop_rate", 1.0)) * drop_multiplier, 1.0):
					var qty := rng.randi_range(d.get("min_quantity", 1), d.get("max_quantity", 1))
					result.items.append({"item_id": d.get("item_id", ""), "quantity": qty})
					result.got_any = true

	for d in currency_drops:
		if d.get("is_guaranteed", false) or rng.randf() <= minf(float(d.get("drop_rate", 1.0)) * drop_multiplier, 1.0):
			var amount := rng.randi_range(d.get("min_amount", 0), d.get("max_amount", 0))
			# The table names its currency once (`currency_id`); the drop rows
			# carry only amounts and rates. Gold has one canonical result key:
			# the consumers (enemy_data.roll_loot, GroundLootService) read gold
			# as "gold", so normalize the record id at the source.
			var cid: String = currency_id
			if cid.is_empty() or cid == "currency_gold":
				cid = "gold"
			result.currency[cid] = result.currency.get(cid, 0) + amount
			result.got_any = true

	return result

## Get all possible items from this table
func get_all_possible_items() -> Array[String]:
	var items: Array[String] = []
	for d in entries:
		var iid: String = d.get("item_id", "")
		if not iid.is_empty() and not items.has(iid):
			items.append(iid)
	return items

## Get total drop weight
func get_total_drop_weight() -> float:
	var total := 0.0
	for d in entries:
		total += d.get("drop_rate", 1.0) * d.get("rarity_weight", 1.0)
	return total
