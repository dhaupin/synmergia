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
	# The shared ladder has ten tiers, so a 25-tier row (bank, max 400) tops out
	# at 100 + 10*12 = 220: the ceiling is NOT the limit the row advertises.
	# Pinned as-is -- retuning that is a balance decision, not this extraction.
	fresh.init(T.BANK, 99)
	_check(fresh.get_total_slots() == 220, "a row's advertised max_tier does not exceed the ladder (%d)" % fresh.get_total_slots())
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
	var tuned = load(RECORD_PATH).duplicate(true)
	tuned.containers[T.INVENTORY]["base_slots"] = 30
	tuned.containers[T.BANK]["base_slots"] = 140
	tuned.expansion_costs[0]["slots"] = 6
	_check(ContainerConfigData.install(tuned), "a retuned catalog installs")
	var tuned_comp = InventoryComponentScript.new()
	_check(tuned_comp.inventory_capacity() == 30, "a retuned 30 reaches the component (%d)" % tuned_comp.inventory_capacity())
	var tuned_schema = ContainerSchemaScript.new()
	tuned_schema.init(T.INVENTORY, 1)
	_check(tuned_schema.get_total_slots() == 36, "a retuned ladder step reaches the schema (%d)" % tuned_schema.get_total_slots())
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

	_finish()


func _finish() -> void:
	print("ContainerCapacity: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
