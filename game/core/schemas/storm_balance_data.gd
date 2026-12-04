## StormBalanceData - the ROYALE storm ladder as authored data (#182).
##
## `instance_contract.gd` carried `STORM_PHASES`: five rows of hold seconds,
## shrink seconds, radius ratio and damage per second. Those rows are POLICY
## and live in `data/balance/storm_balance.tres` now.
##
## The MECHANICS stay in the contract: `storm_plan`, `storm_radius_at`,
## `storm_damage_at`, the true-zero final circle (the NO QUARTER decision)
## and the `MIN_STORM_RADIUS_M` floor that keeps a tiny zone from closing to
## nothing before the last phase.
##
## No fallback ladder: an empty or malformed record makes the contract REFUSE
## the bout (`storm_plan` -> refused, `bout_rules` -> storm_refused), because
## a second ladder in code is exactly what this issue exists to delete.
##
## One rule is enforced rather than trusted: the LAST row must close to a
## radius ratio of 0.0. That is the locked NO QUARTER decision -- a ladder
## whose last circle is a safe point ends the argument differently, and a
## record that does it should fail here, loudly, not in a live bout.
extends Resource
class_name StormBalanceData

const DATA_ID: String = "storm_balance"

@export var id: String = DATA_ID

## Rows: {"hold": float, "shrink": float, "radius_ratio": float, "damage": float}
@export var phases: Array = []

static var _current: StormBalanceData = null


static func install(record: StormBalanceData) -> bool:
	if record == null or not record.is_valid():
		return false
	_current = record
	return true


static func current() -> StormBalanceData:
	return _current


func is_valid() -> bool:
	if phases.is_empty():
		return false
	for row in phases:
		if not (row is Dictionary):
			return false
		if float(row.get("hold", -1.0)) < 0.0:
			return false
		if float(row.get("shrink", -1.0)) <= 0.0:
			return false
		var ratio: float = float(row.get("radius_ratio", -1.0))
		if ratio < 0.0 or ratio > 1.0:
			return false
		if float(row.get("damage", -1.0)) <= 0.0:
			return false
	# NO QUARTER: the ladder must end at a true zero circle.
	return float(phases[-1].get("radius_ratio", -1.0)) == 0.0
