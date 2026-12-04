## test_vendor_balance.gd - the vendor location ladder is AUTHORED, and an
## unauthored location refuses (#185, labs/data-engine-separation.md sec. 11).
##
## The ladder used to exist twice in code -- `vendor_service.
## _get_location_multiplier` and `npc_data.get_location_cost_modifier` carried
## the same five-rung match -- and both fell back to `1.0`. That fallback is
## the bug: a dungeon whose location did not resolve sold at town prices and
## nothing said so.
##
## Receipts (the issue's three):
##   1. the ladder is authored (record loads, values are the record's);
##   2. every LocationType resolves, and an unknown one REFUSES (-1.0);
##   3. a missing/malformed record refuses rather than defaulting.
extends SceneTree

const VendorBalanceData = preload("res://core/schemas/vendor_balance_data.gd")
const NPCDataSchema = preload("res://core/schemas/npc_data.gd")
const VendorServiceScript = preload("res://core/services/vendor_service.gd")

const RECORD_PATH: String = "res://data/balance/vendor_balance.tres"

## A stand-in vendor NPC: the service only reads `location_type` off it.
class FakeNPC:
	extends RefCounted
	var location_type: int = 0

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

	# --- 1. the ladder is authored -----------------------------------------
	var record = load(RECORD_PATH)
	_check(record is VendorBalanceData, "vendor balance record loads")
	if not (record is VendorBalanceData):
		_finish()
		return
	_check(record.id == "vendor_balance", "record id is vendor_balance")
	_check(record.is_valid(), "record passes the structural gate")
	var L = NPCDataSchema.LocationType
	_check(is_equal_approx(record.multiplier_for(L.TOWN), 1.0), "TOWN is 1.0")
	_check(is_equal_approx(record.multiplier_for(L.OUTPOST), 1.25), "OUTPOST is 1.25")
	_check(is_equal_approx(record.multiplier_for(L.VILLAGE), 0.9), "VILLAGE is 0.9")
	_check(is_equal_approx(record.multiplier_for(L.DUNGEON), 2.0), "DUNGEON is 2.0")
	_check(is_equal_approx(record.multiplier_for(L.CAPITAL), 1.5), "CAPITAL is 1.5")

	# The service reads a NON-default value off the record, so this leg cannot
	# pass on a hardcoded 1.0: retune the DUNGEON rung and vendor pricing
	# follows it.
	var tuned = load(RECORD_PATH).duplicate(true)
	tuned.location_multipliers[L.DUNGEON] = 3.25
	VendorBalanceData.install(tuned)
	var svc = VendorServiceScript.new()
	var dungeon_npc := FakeNPC.new()
	dungeon_npc.location_type = L.DUNGEON
	_check(is_equal_approx(svc._get_location_multiplier(dungeon_npc), 3.25),
		"vendor pricing follows the authored DUNGEON rung (3.25)")
	var no_loc_npc := FakeNPC.new()
	no_loc_npc.location_type = L.TOWN
	_check(is_equal_approx(svc._get_location_multiplier(no_loc_npc), 1.0),
		"a vendor with no location data prices at the authored TOWN rung")
	# Put the shipped record back before the refusal legs.
	VendorBalanceData.install(record)

	# --- 2. every location resolves; unknown REFUSES ------------------------
	var resolved: int = 0
	for loc in [L.TOWN, L.OUTPOST, L.VILLAGE, L.DUNGEON, L.CAPITAL]:
		if record.multiplier_for(int(loc)) > 0.0:
			resolved += 1
	_check(resolved == 5, "every LocationType resolves to a multiplier (%d/5)" % resolved)
	_check(record.multiplier_for(99) < 0.0, "an unknown location refuses (-1.0), not 1.0")
	_check(record.multiplier_for(-1) < 0.0, "a negative location refuses (-1.0)")
	var bogus := FakeNPC.new()
	bogus.location_type = 99
	_check(svc._get_location_multiplier(bogus) < 0.0,
		"the service refuses an unknown location")

	# --- 3. a missing / malformed record refuses vendoring ------------------
	var blank = VendorBalanceData.new()
	_check(not blank.is_valid(), "an empty record is invalid")
	_check(blank.multiplier_for(L.TOWN) < 0.0, "an empty record refuses every location")
	_check(not VendorBalanceData.install(blank), "a malformed record is refused by install")
	_check(VendorBalanceData.current() != null,
		"a refused install keeps the previous record (no partial ladder)")
	var two_rungs = VendorBalanceData.new()
	two_rungs.location_multipliers.append(1.0)
	two_rungs.location_multipliers.append(1.25)
	_check(not two_rungs.is_valid(), "a two-rung ladder is invalid (five rungs is the law)")

	# And the service refuses when NOTHING is installed.
	var installed = VendorBalanceData.current()
	VendorBalanceData._current = null
	_check(svc._get_location_multiplier(dungeon_npc) < 0.0,
		"the service refuses to price when no ladder is installed")
	VendorBalanceData.install(installed)

	# --- the ladder is not inlined anywhere any more ------------------------
	var src_service: String = _read("res://core/services/vendor_service.gd")
	var src_npc: String = _read("res://core/schemas/npc_data.gd")
	_check(not src_service.contains("1.25") and not src_service.contains("return 2.0"),
		"vendor_service.gd carries no ladder literals")
	_check(not src_npc.contains("1.25") and not src_npc.contains("return 2.0"),
		"npc_data.gd carries no ladder literals")

	_finish()


func _read(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	var text: String = f.get_as_text()
	f.close()
	return text


func _finish() -> void:
	print("VendorBalance: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
