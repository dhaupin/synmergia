## test_repair_balance.gd - repair pricing is AUTHORED, and a missing record
## refuses the repair (#184, labs/data-engine-separation.md sec. 11).
##
## The blacksmith owned six @export pricing defaults plus a code rarity
## ladder. Both are `data/balance/repair_balance.tres` now, so a designer
## retunes repair costs without touching the service, and the service keeps
## only the eligibility gate and the arithmetic.
##
## Receipts (the issue's three):
##   1. cost for a given item at a given durability comes from the record;
##   2. the price is pinned for EVERY rarity tier x repairable class, so the
##      table is a claim the test holds (see the note below -- the class rung
##      never fired before this PR, so its prices DO move);
##   3. a missing record refuses the repair, it does not price at zero.
extends SceneTree

const RepairBalanceData = preload("res://core/schemas/repair_balance_data.gd")
const ItemSchema = preload("res://core/schemas/item.gd")
const BlacksmithScript = preload("res://core/services/blacksmith_service.gd")

const RECORD_PATH: String = "res://data/balance/repair_balance.tres"
const MISSING: int = 10

var _pass: int = 0
var _fail: int = 0


## A stand-in bag: the preview/afford paths only need these two reads.
class FakeBag:
	extends RefCounted
	var items: Array = []
	func get_all_equipped_items() -> Array:
		return items
	func get_gold() -> int:
		return 100


func _initialize() -> void:
	call_deferred("_run")


func _check(cond: bool, label: String) -> void:
	if cond:
		_pass += 1
		print("PASS  ", label)
	else:
		_fail += 1
		printerr("FAIL  ", label)


func _item(category: int, rarity: int) -> Resource:
	var item = ItemSchema.new()
	item.max_durability = 100
	item.current_durability = 100 - MISSING
	item.can_repair = true
	item.item_category = category
	item.rarity = rarity
	return item


func _run() -> void:
	await process_frame
	var svc = BlacksmithScript.new()

	# --- 1. the pricing is authored ---------------------------------------
	var record = load(RECORD_PATH)
	_check(record is RepairBalanceData, "repair balance record loads")
	if not (record is RepairBalanceData):
		_finish()
		return
	_check(record.id == "repair_balance", "record id is repair_balance")
	_check(record.is_valid(), "record passes the structural gate")
	_check(is_equal_approx(record.base_cost_per_durability, 1.0), "base is 1 gold per durability")
	_check(record.category_multipliers.size() == ItemSchema.ItemCategory.size(),
		"one class rung per Item.ItemCategory (%d)" % ItemSchema.ItemCategory.size())
	_check(record.rarity_multipliers.size() == ItemSchema.Rarity.size(),
		"one rarity rung per Item.Rarity (%d)" % ItemSchema.Rarity.size())

	# --- 2. the whole price matrix, pinned --------------------------------
	# Missing durability 10, base 1.0, class rung applied, THEN the rarity rung
	# (each step truncates, which is the service's documented arithmetic).
	var C = ItemSchema.ItemCategory
	var R = ItemSchema.Rarity
	var matrix := {
		"weapon":    [15, 18, 22, 30, 45],
		"armor":     [10, 12, 15, 20, 30],
		"accessory": [5, 6, 7, 10, 15],
	}
	var classes := {"weapon": C.WEAPON, "armor": C.ARMOR, "accessory": C.ACCESSORY}
	var rarities: Array = [R.COMMON, R.RARE, R.EPIC, R.LEGENDARY, R.MYTHIC]
	var rung_names: Array = ["common", "rare", "epic", "legendary", "mythic"]
	var cells := 0
	var cells_ok := 0
	for class_name_key in classes:
		for i in range(rarities.size()):
			cells += 1
			var want: int = int((matrix[class_name_key] as Array)[i])
			var got: int = svc.calculate_repair_cost(_item(int(classes[class_name_key]), int(rarities[i])))
			if got == want:
				cells_ok += 1
			else:
				printerr("  %s/%s: want %d, got %d" % [class_name_key, rung_names[i], want, got])
	_check(cells_ok == cells, "every class x rarity price matches the pinned table (%d/%d)" % [cells_ok, cells])

	# The class rung is LIVE (this is the part that MOVED): the old code
	# matched Strings against the int enum, so every class paid the same.
	_check(svc.calculate_repair_cost(_item(C.WEAPON, R.COMMON)) !=
		svc.calculate_repair_cost(_item(C.ARMOR, R.COMMON)),
		"the class rung actually applies (weapon != armor; the old String match never fired)")
	_check(svc.calculate_repair_cost(_item(C.WEAPON, R.MYTHIC)) ==
		int(int(MISSING * 1.5) * 3.0), "a mythic weapon pays the mythic rung, not common")

	# --- bulk discount comes from the record too --------------------------
	var five: Array = []
	for i in range(5):
		five.append(_item(C.ARMOR, R.COMMON))
	var four: Array = []
	for i in range(4):
		four.append(_item(C.ARMOR, R.COMMON))
	_check(svc.calculate_bulk_repair_cost(five) == 45, "five 10-gold repairs cost 45 (10% bulk off 50)")
	_check(svc.calculate_bulk_repair_cost(four) == 40, "four stay at 40 (under the 5-item threshold)")
	_check(svc.calculate_bulk_repair_cost(five, false) == 50, "the discount is optional")

	# A retuned record is FOLLOWED, so this cannot pass on hardcoded numbers.
	var tuned = load(RECORD_PATH).duplicate(true)
	tuned.base_cost_per_durability = 2.0
	RepairBalanceData.install(tuned)
	_check(svc.calculate_repair_cost(_item(C.ARMOR, R.COMMON)) == 20,
		"a retuned base (2.0) doubles the same repair")
	RepairBalanceData.install(record)

	# --- 3. a missing record refuses --------------------------------------
	var kept = RepairBalanceData.current()
	RepairBalanceData._current = null
	var bag := FakeBag.new()
	bag.items.append(_item(C.WEAPON, R.COMMON))
	_check(svc.calculate_repair_cost(_item(C.WEAPON, R.COMMON)) < 0,
		"with no record the single-item price refuses (-1)")
	_check(svc.calculate_bulk_repair_cost(five) < 0, "with no record the bulk price refuses (-1)")
	_check(int(svc.get_repair_preview(bag).get("total_cost", 0)) < 0,
		"with no record the preview refuses (negative total, never 0)")
	_check(not svc.can_afford_repair(bag), "with no record nothing is affordable (a refusal is not free)")
	RepairBalanceData.install(kept)

	# An unauthored class / rarity rung refuses rather than guessing 1.0.
	var blank = RepairBalanceData.new()
	_check(not blank.is_valid(), "an empty record is invalid")
	_check(blank.category_multiplier(0) < 0.0, "an empty record refuses every class")
	_check(blank.rarity_multiplier(0) < 0.0, "an empty record refuses every rarity")
	_check(not RepairBalanceData.install(blank), "install() refuses a malformed record")
	_check(RepairBalanceData.current() != null, "a refused install keeps the previous record")

	# Five rungs is the rarity law, so a short ladder is a hole, not a ladder.
	var short_ladder = RepairBalanceData.new()
	short_ladder.base_cost_per_durability = 1.0
	for i in range(ItemSchema.ItemCategory.size()):
		short_ladder.category_multipliers.append(1.0)
	short_ladder.rarity_multipliers.append(1.0)
	short_ladder.bulk_threshold = 5
	short_ladder.bulk_discount = 0.1
	_check(not short_ladder.is_valid(), "a one-rung rarity ladder is invalid")

	_finish()


func _finish() -> void:
	print("RepairBalance: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
