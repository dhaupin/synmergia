## test_container_capacity.gd - the container catalog is ONE record, and the
## mounted component reports what it declares (#181).
##
## Before this, the container rows lived three times (ContainerSchema.BASE_CONFIG,
## a default dictionary in ContainerConfigData, data/containers/container_configs.tres)
## and the tier ladder twice (ContainerSchema.EXPANSION_COSTS,
## ContainerConfigData.DEFAULT_EXPANSION_COSTS) -- while the .tres itself said
## expansion costs were "fixed in code". `load_config()` also fell back to the
## built-in copy when the record was missing: a second catalogue, silently.
##
## Receipts (the issue's three):
##   1. every container type reads the same authored rows and tier ladder;
##   2. a missing or malformed record FAILS CLOSED (no second catalogue);
##   3. the capacity the mounted InventoryComponent reports EQUALS the capacity
##      the record declares -- the equality that was the bug.
extends SceneTree

const ContainerConfigData = preload("res://core/schemas/container_config_data.gd")
const ContainerSchemaScript = preload("res://core/schemas/container_schema.gd")
## SlotService is taken from the AUTOLOAD, not preloaded: slot_service.gd still
## uses the bare `GameLog` identifier, which fails to COMPILE in --script mode
## (the trap vendor_service documents). That is a follow-up in slot_service.gd,
## not this test's to fix.
const InventoryComponentScript = preload("res://core/components/inventory_component.gd")

const RECORD_PATH: String = "res://data/containers/container_configs.tres"

var _pass: int = 0
var _fail: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _check(cond: bool, label: String) -> void:
	if cond:
		_pass += 1
		print("PASS  ", label)
	else:
		_fail += 1
		printerr("FAIL  ", label)


func _run() -> void:
	await process_frame

	# --script mode has NO autoloads, so this installs the record exactly where
	# DataService.load_containers() does at boot: one install point either way.
	var record = load(RECORD_PATH)
	_check(record is ContainerConfigData, "container catalog loads")
	if not (record is ContainerConfigData):
		_finish()
		return
	_check(record.is_valid(), "record passes the structural gate")
	_check(ContainerConfigData.install(record), "the record installs into the static cache")
	_check(record.id == "container_configs", "record id is container_configs")
	_check(record.containers.size() == ContainerConfigData.ContainerType.size(),
		"the catalog authors every container type (%d)" % record.containers.size())
	_check(record.expansion_costs.size() == 10, "the ladder is ten tiers (%d)" % record.expansion_costs.size())

	# --- 1. the authored rows, and every reader agreeing on them ----------
	var T := ContainerConfigData.ContainerType
	_check(ContainerConfigData.get_base_slots(T.INVENTORY) == 24, "inventory declares 24 slots")
	_check(ContainerConfigData.get_base_slots(T.BANK) == 100, "bank declares 100 slots")
	_check(ContainerConfigData.get_base_slots(T.EQUIPMENT_SLOTS) == 16, "equipment declares 16 slots")
	_check(ContainerConfigData.get_base_slots(T.GUILD_VAULT) == 200, "guild vault declares 200 slots")

	# The schema is behaviour only: it reads the SAME rows, no private copy.
	_check(ContainerSchemaScript.get_base_config(T.INVENTORY).get("base_slots", -1) == 24,
		"the schema reads the record's inventory row")
	var fresh = ContainerSchemaScript.new()
	fresh.init(T.INVENTORY, 0)
	_check(fresh.get_total_slots() == 24, "a fresh inventory schema totals 24 (was a copy of 24 in code)")
	fresh.init(T.INVENTORY, 3)
	_check(fresh.get_total_slots() == 24 + 36, "three tiers add three ladder steps (%d)" % fresh.get_total_slots())
	fresh.init(T.BANK, 1)
	_check(fresh.get_total_slots() == 112, "one bank tier adds one ladder step (%d)" % fresh.get_total_slots())
	fresh.init(T.MOUNT_INVENTORY, 99)
	_check(fresh.get_total_slots() == 36, "the ladder clamps at the row's ceiling (%d)" % fresh.get_total_slots())
	# --- the ceiling law: what a row claims must be what the ladder can reach --
	# Bank used to advertise max_tier 25 / max_slots 400 beside a ten-tier
	# ladder: nine tiers nobody could buy and 180 slots nobody could unlock.
	# The rows are reconciled and the record REFUSES the old shape, so it cannot
	# drift back.
	fresh.init(T.BANK, 99)
	_check(fresh.get_total_slots() == 220, "a bank at any tier tops out at base + the whole ladder (%d)" % fresh.get_total_slots())
	_check(int(record.containers[T.BANK].get("max_slots", 0)) == 220, "the bank's declared ceiling is its reachable ceiling")
	_check(int(record.containers[T.BANK].get("max_tier", 0)) == 10, "the bank's max_tier is the ladder's ten tiers")
	_check(int(record.containers[T.GUILD_VAULT].get("max_tier", 0)) == 10, "the guild vault declares ten tiers")
	_check(int(record.containers[T.HOUSE_STORAGE].get("max_tier", 0)) == 10, "house storage declares ten tiers")
	var ladder_len: int = record.expansion_costs.size()
	var over_rows: Array = []
	var over_ceilings: Array = []
	for ct in record.containers.keys():
		var r: Dictionary = record.containers[ct]
		var r_base: int = int(r.get("base_slots", 0))
		var r_tier: int = maxi(0, int(r.get("max_tier", 0)))
		if r_tier > ladder_len:
			over_rows.append(ct)
		var r_reach: int = r_base
		for i in range(mini(r_tier, ladder_len)):
			r_reach += int(record.expansion_costs[i].get("slots", 0))
		if int(r.get("max_slots", 0)) > r_reach:
			over_ceilings.append(ct)
	_check(over_rows.is_empty(), "no row advertises more tiers than the ladder authors %s" % str(over_rows))
	_check(over_ceilings.is_empty(), "no row advertises a ceiling the ladder cannot reach %s" % str(over_ceilings))
	for ct in record.containers.keys():
		_check(ContainerSchemaScript.row_refusal(ct) == "", "row %d honours the ceiling law (%s)" % [ct, ContainerSchemaScript.row_refusal(ct)])
	# Selling past the ladder is refused even if a bad record got in: a tier with
	# no price is not a tier.
	var top_bank = ContainerSchemaScript.new()
	top_bank.init(T.BANK, 10)
	_check(not top_bank.can_expand(), "a bank at the top of the ladder cannot expand further")
	var mid_bank = ContainerSchemaScript.new()
	mid_bank.init(T.BANK, 9)
	_check(mid_bank.can_expand(), "a bank one tier below the top can (control)")
	_check(ContainerSchemaScript.row_refusal(99) == "no container row for type 99", "an unknown type is refused by name")
	_check(ContainerConfigData.get_expansion_cost(T.BANK, 0) == 1000, "tier 1 costs 1000")
	_check(ContainerConfigData.get_expansion_cost(T.BANK, 9) == 1000000, "tier 10 costs 1000000")
	_check(ContainerConfigData.get_expansion_cost(T.BANK, 10) == -1, "a tier past the ladder refuses (-1)")

	# SlotService (the other live capacity owner) reads the same record. It is
	# checked by SOURCE, not by execution: slot_service.gd still uses the bare
	# `GameLog` identifier, which fails to compile in --script mode, and there
	# are no autoloads here to take the live instance from. The two legs that
	# matter are that it resolves rows through the record and keeps no catalog
	# or ladder literal of its own.
	var slot_src := FileAccess.get_file_as_string("res://core/services/slot_service.gd")
	_check(slot_src.find("ContainerConfigData.get_container") != -1, "SlotService resolves rows through the record")
	_check(slot_src.find("ContainerConfigData.get_slots_for_tier") != -1, "SlotService sizes containers through the record")
	_check(slot_src.find("\"base_slots\"") == -1, "SlotService carries no base_slots literal")
	_check(slot_src.find("1000,    # Tier 1") == -1, "SlotService carries no tier ladder")

	# --- 3. the mounted component reports the record's capacity -----------
	var comp = InventoryComponentScript.new()
	_check(comp.inventory_capacity() == 24, "the component reports 24 inventory slots (%d)" % comp.inventory_capacity())
	_check(comp.equipment_capacity() == 16, "the component reports 16 equipment slots (%d)" % comp.equipment_capacity())
	_check(comp.get_total_slots() == 24, "the component's total equals the record at tier 0 (%d)" % comp.get_total_slots())
	comp.init_bank()
	_check(comp.get_bank_size() == 100, "the component's bank equals the record's 100 (%d)" % comp.get_bank_size())
	_check(comp.inventory_capacity() == ContainerConfigData.get_base_slots(T.INVENTORY),
		"component capacity == record capacity (the equality #181 was missing)")
	# An explicit per-instance override still wins (tests, loot bags, previews).
	comp.max_inventory_slots = 7
	_check(comp.inventory_capacity() == 7, "an explicit max_inventory_slots override still wins")
	comp.max_inventory_slots = 0
	_check(comp.inventory_capacity() == 24, "0 means 'the record decides'")

	# --- the numbers are READ, not carried --------------------------------
	# The retune GROWS a ladder step on purpose: shrinking it would lower every
	# row's reachable ceiling and the ceiling law (correctly) refuses that record.
	var tuned = load(RECORD_PATH).duplicate(true)
	tuned.containers[T.INVENTORY]["base_slots"] = 30
	tuned.containers[T.BANK]["base_slots"] = 140
	tuned.expansion_costs[0]["slots"] = 20
	_check(ContainerConfigData.install(tuned), "a retuned catalog installs")
	var tuned_comp = InventoryComponentScript.new()
	_check(tuned_comp.inventory_capacity() == 30, "a retuned 30 reaches the component (%d)" % tuned_comp.inventory_capacity())
	var tuned_schema = ContainerSchemaScript.new()
	tuned_schema.init(T.INVENTORY, 1)
	_check(tuned_schema.get_total_slots() == 50, "a retuned ladder step reaches the schema (%d)" % tuned_schema.get_total_slots())
	_check(ContainerConfigData.install(record), "the shipped catalog installs back")

	# --- 2. a missing record FAILS CLOSED ---------------------------------
	var kept = ContainerConfigData.current()
	ContainerConfigData._current = null
	_check(ContainerConfigData.current() == null, "with no record current() is null")
	_check(ContainerConfigData.load_config() == null, "load_config() no longer falls back to a built-in copy")
	_check(ContainerConfigData.get_container(T.INVENTORY).is_empty(), "with no record a row is empty")
	_check(ContainerConfigData.get_base_slots(T.INVENTORY) == -1, "with no record the declared slots are -1")
	_check(ContainerConfigData.get_slots_for_tier(T.INVENTORY, 0) == -1, "with no record the tier slots are -1")
	_check(ContainerConfigData.get_expansion_cost(T.INVENTORY, 0) == -1, "with no record a tier cost is -1")
	_check(ContainerSchemaScript.get_base_config(T.INVENTORY).is_empty(), "the schema carries no fallback row")
	var refused_schema = ContainerSchemaScript.new()
	refused_schema.init(T.INVENTORY, 0)
	_check(refused_schema.get_total_slots() == -1, "the schema's total is a refusal (-1), not a guessed 24")
	_check(not refused_schema.can_expand(), "a missing record never grants an expansion")
	# SlotService's refusal is in its open_container: an empty row is refused by
	# name. Asserted on the source because the service cannot compile in --script
	# mode (bare GameLog), and the empty-row contract it reads is proven above.
	_check(slot_src.find("has no config") != -1, "SlotService names the no-config refusal it now hits")
	var refused_comp = InventoryComponentScript.new()
	_check(refused_comp.inventory_capacity() == 0, "the component refuses the capacity (0), never a guessed 20/24")
	refused_comp.init_bank()
	_check(refused_comp.get_bank_size() == 0, "the bank refuses too (0), never a guessed 98")

	ContainerConfigData.install(kept)
	_check(ContainerConfigData.get_base_slots(T.INVENTORY) == 24, "installing the record back restores 24")

	# --- the structural gate ----------------------------------------------
	var blank = ContainerConfigData.new()
	_check(not blank.is_valid(), "an empty catalog is invalid")
	_check(not ContainerConfigData.install(blank), "install() refuses it")
	_check(ContainerConfigData.current() != null, "a refused install keeps the previous record")
	var no_ladder = load(RECORD_PATH).duplicate(true)
	no_ladder.expansion_costs = []
	_check(not no_ladder.is_valid(), "a catalog with no tier ladder is invalid")
	var bad_row = load(RECORD_PATH).duplicate(true)
	bad_row.containers[T.INVENTORY]["max_slots"] = 10
	_check(not bad_row.is_valid(), "a max below the base is invalid")
	var free_tier = load(RECORD_PATH).duplicate(true)
	free_tier.expansion_costs[0]["base_cost"] = 0
	_check(not free_tier.is_valid(), "a zero-cost tier is invalid")
	# The old bank shape -- a 25-tier row beside a ten-tier ladder -- is refused
	# BY NAME now, and the install keeps the record that was already in force.
	var over_tier = load(RECORD_PATH).duplicate(true)
	over_tier.containers[T.BANK]["max_tier"] = 25
	over_tier.containers[T.BANK]["max_slots"] = 400
	_check(not over_tier.is_valid(), "a row above the ladder's tier count is invalid")
	_check(over_tier.validation_error().find("max_tier") != -1,
		"the refusal names max_tier (%s)" % over_tier.validation_error())
	_check(not ContainerConfigData.install(over_tier), "install() refuses a row above the ladder")
	_check(int(ContainerConfigData.get_container(T.BANK).get("max_tier", 0)) == 10,
		"a refused install leaves the previous bank row in force")
	var over_ceiling = load(RECORD_PATH).duplicate(true)
	over_ceiling.containers[T.BANK]["max_slots"] = 400
	_check(not over_ceiling.is_valid(), "a ceiling the ladder cannot reach is invalid")
	_check(over_ceiling.validation_error().find("unreachable") != -1,
		"the refusal says unreachable (%s)" % over_ceiling.validation_error())

	_finish()


func _finish() -> void:
	print("ContainerCapacity: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
