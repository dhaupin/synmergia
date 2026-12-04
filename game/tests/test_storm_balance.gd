## test_storm_balance.gd - the ROYALE storm ladder is AUTHORED, and a
## missing ladder refuses the bout (#182).
##
## `instance_contract.gd` carried `STORM_PHASES`: five rows of hold, shrink,
## radius ratio and damage. Those rows are `data/balance/storm_balance.tres`
## now; the plan/radius/damage mechanics and the radius floor stay in the
## contract.
##
## Receipts (the issue's three):
##   1. the authored rows drive the plan -- a retuned `.tres` row changes the
##      bout with no code edit (and the contract carries no ladder literal);
##   2. a missing or malformed ladder REFUSES the bout (no second ladder);
##   3. the final circle still reaches true zero.
extends SceneTree

const Contract = preload("res://core/schemas/instance_contract.gd")
const StormBalanceData = preload("res://core/schemas/storm_balance_data.gd")

const RECORD_PATH: String = "res://data/balance/storm_balance.tres"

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


func _royale_zone():
	# Duck-typed: bout_rules only reads instance_mode / storm overrides.
	var zone = load("res://core/schemas/zone_data.gd").new()
	zone.instance_mode = Contract.InstanceMode.ROYALE
	zone.instance_storm_start = 45.0
	zone.instance_storm_scale = 1.0
	return zone


func _run() -> void:
	await process_frame

	var record = load(RECORD_PATH)
	_check(record is StormBalanceData, "storm ladder record loads")
	if not (record is StormBalanceData):
		_finish()
		return
	_check(record.is_valid(), "record passes the structural gate")
	_check(record.id == "storm_balance", "record id is storm_balance")
	_check(record.phases.size() == 5, "the ladder is five rows (%d)" % record.phases.size())
	var holds: Array = []
	var ratios: Array = []
	var damage: Array = []
	for row in record.phases:
		holds.append(float(row.get("hold", -1.0)))
		ratios.append(float(row.get("radius_ratio", -1.0)))
		damage.append(float(row.get("damage", -1.0)))
	_check(holds == [60.0, 45.0, 30.0, 30.0, 20.0], "the holds are unchanged %s" % str(holds))
	_check(ratios == [0.65, 0.4, 0.22, 0.1, 0.0], "the radius ratios are unchanged %s" % str(ratios))
	_check(damage == [1.0, 2.0, 4.0, 7.0, 10.0], "the damage rows are unchanged %s" % str(damage))

	# --- the contract carries no ladder literal ---------------------------
	var src := FileAccess.get_file_as_string("res://core/schemas/instance_contract.gd")
	_check(src.find("0.65") == -1 and src.find("0.22") == -1,
		"instance_contract.gd carries none of the authored ratios")
	_check(src.find("STORM_PHASES") == -1, "the STORM_PHASES table is gone")
	_check(src.find("StormBalanceData") != -1, "the contract resolves the record")

	# --- 3. the plan, and the final circle at TRUE ZERO -------------------
	var plan: Dictionary = Contract.storm_plan(100.0)
	var phases: Array = plan.get("phases", [])
	_check(phases.size() == 5, "the plan has five phases")
	_check(not bool(plan.get("refused", false)), "an authored ladder is not refused")
	if phases.size() == 5:
		_check(is_equal_approx(float(phases[0].get("radius", -1.0)), 65.0), "phase 0 closes to 0.65 of the room")
		_check(is_equal_approx(float(phases[-1].get("radius", -1.0)), 0.0), "the last phase closes to TRUE ZERO")
	_check(is_equal_approx(Contract.storm_radius_at(plan, float(plan.get("total", 0.0)) + 5.0, 100.0), 0.0),
		"past the ladder the safe radius is zero, not a cosy circle")
	_check(is_equal_approx(Contract.storm_total_seconds(), 350.0),
		"the bout is 350 s long (%s)" % str(Contract.storm_total_seconds()))

	# The radius floor still guards small zones, and never resurrects the
	# final circle: a 10 m room floors the positive ratios at 5 m, and the
	# zero row stays zero.
	var small: Dictionary = Contract.storm_plan(10.0)
	var small_phases: Array = small.get("phases", [])
	if small_phases.size() == 5:
		_check(is_equal_approx(float(small_phases[1].get("radius", 0.0)), Contract.MIN_STORM_RADIUS_M),
			"a tiny room floors a positive ratio at the minimum radius")
		_check(is_equal_approx(float(small_phases[-1].get("radius", -1.0)), 0.0),
			"the floor does not apply to the true-zero row")

	# --- 1. a retuned row changes the bout, no code edit ------------------
	var tuned = load(RECORD_PATH).duplicate(true)
	tuned.phases[1]["damage"] = 9.0
	tuned.phases[1]["hold"] = 100.0
	StormBalanceData.install(tuned)
	var tuned_plan: Dictionary = Contract.storm_plan(100.0)
	_check(is_equal_approx(float(tuned_plan["phases"][1].get("damage", 0.0)), 9.0),
		"a retuned damage row reaches the plan (9 dps)")
	_check(is_equal_approx(Contract.storm_total_seconds(), 405.0),
		"a retuned hold changes the bout length (405 s)")
	_check(Contract.storm_damage_at(tuned_plan, 100.0) == 9.0,
		"and the damage-at-time reads the same row")
	StormBalanceData.install(record)

	# --- 2. a missing ladder REFUSES the bout -----------------------------
	var kept = StormBalanceData.current()
	StormBalanceData._current = null
	_check(Contract.storm_phases().is_empty(), "with no record there are no phases")
	_check(Contract.storm_total_seconds() < 0.0, "with no record the total is a refusal (-1)")
	var refused_plan: Dictionary = Contract.storm_plan(100.0)
	_check(bool(refused_plan.get("refused", false)) and refused_plan.get("phases", [1]).is_empty(),
		"with no record the plan is refused and carries no rows")
	var rules: Dictionary = Contract.bout_rules(_royale_zone())
	_check(bool(rules.get("storm_refused", false)), "the ROYALE bout rules report the refusal")
	_check(rules.get("storm_phases", [1]).is_empty(), "and carry no ladder to run")
	StormBalanceData.install(kept)
	var ok_rules: Dictionary = Contract.bout_rules(_royale_zone())
	_check(not bool(ok_rules.get("storm_refused", true)), "with the record back the bout is not refused")
	_check(ok_rules.get("storm_phases", []).size() == 5, "and carries the authored ladder")

	# --- the structural gate ----------------------------------------------
	var blank = StormBalanceData.new()
	_check(not blank.is_valid(), "an empty ladder is invalid")
	_check(not StormBalanceData.install(blank), "install() refuses it")
	_check(StormBalanceData.current() != null, "a refused install keeps the previous record")
	var cosy = load(RECORD_PATH).duplicate(true)
	cosy.phases[-1]["radius_ratio"] = 0.05
	_check(not cosy.is_valid(), "a cosy final circle (0.05) is invalid -- NO QUARTER is enforced")
	var bad_damage = load(RECORD_PATH).duplicate(true)
	bad_damage.phases[0]["damage"] = 0.0
	_check(not bad_damage.is_valid(), "a zero-damage row is invalid")
	var bad_shrink = load(RECORD_PATH).duplicate(true)
	bad_shrink.phases[2]["shrink"] = 0.0
	_check(not bad_shrink.is_valid(), "a zero-shrink row is invalid")
	var bad_ratio = load(RECORD_PATH).duplicate(true)
	bad_ratio.phases[0]["radius_ratio"] = 1.4
	_check(not bad_ratio.is_valid(), "a ratio above the room is invalid")

	_finish()


func _finish() -> void:
	print("StormBalance: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
