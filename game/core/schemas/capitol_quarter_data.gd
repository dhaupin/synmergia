## CapitolQuarterData - the authored capitol city quarters: where the four
## houses of the capitol stand, in METRES from the capitol plaza.
##
## The quarters used to be four tangent offsets in
## `entities/capitol_monolith.gd` (0.010 / 0.011 rad on the 20 km planet =
## 200-220 m from the plaza), so the nine NPCs round 27 ringed at 34 m had
## their houses two minutes' walk outside the city. A capitol district is a
## walk: one row per house, each carrying the BEARING the plaza tangent frame
## uses and the DISTANCE IN METRES from the capitol plaza. A metre row is
## scale-honest -- the builder divides by `planet_radius`, so the same record
## places the same metres on the 20 km planet and on a 100 m bench.
##
## Consumed by `CapitolMonolith.build()`, which refuses a row by NAME when the
## record is absent, when a house has no row, when a row sits past the layout
## budget, when its seat falls below the base shell, or when two house
## footprints overlap.
extends Resource
class_name CapitolQuarterData

const DATA_ID: String = "capitol_quarters"

## The houses the capitol builds, in build order. A new house is named here AND
## authored as a row; the builder refuses a prop with no row.
const PROPS: Array[String] = ["ConcordHall", "WestHouse", "EastHouse", "SouthHouse"]

## The layout budget in metres. The floor keeps the houses outside the NPC ring
## (round 27: 34 m, 12 m between seats); the ceiling keeps a capitol district a
## walk on the plaza's own flat rather than an orbit of the whole strand.
const MIN_QUARTER_M: float = 40.0
const MAX_QUARTER_M: float = 90.0

@export var id: String = "capitol_quarters"
## One row per house: {"prop_name": String, "bearing_deg": float,
## "distance_m": float, "footprint_m": float}. `footprint_m` is the house's
## authored HALF-EXTENT in metres (the largest horizontal reach of its roof):
## two houses whose centres stand closer than the sum of their footprints
## overlap, which the builder refuses by name.
@export var rows: Array[Dictionary] = []

## The cached validated record (`DataService.load_balance()` is the one
## installer). A static cache keeps this schema autoload-free so a script-mode
## probe can install a record and prove the refusal path.
static var _installed = null


## The row for `prop_name`, or {} when the record does not author it. No
## fallback: a missing row is a refusal the builder names.
func row_for(prop_name: String) -> Dictionary:
	for row in rows:
		if row is Dictionary and str(row.get("prop_name", "")) == prop_name:
			return row
	return {}


func row_count() -> int:
	return rows.size()


## Every problem with this record; empty means usable.
func validate() -> Array[String]:
	var problems: Array[String] = []
	if id != DATA_ID:
		problems.append("id is '%s', expected '%s'" % [id, DATA_ID])
	if rows.size() != PROPS.size():
		problems.append("rows holds %d, expected %d (one per PROPS entry)" % [rows.size(), PROPS.size()])
	var seen := {}
	for index in rows.size():
		var row = rows[index]
		var where := "rows[%d]" % index
		if not (row is Dictionary):
			problems.append("%s is not a row" % where)
			continue
		var prop := str(row.get("prop_name", ""))
		if not PROPS.has(prop):
			problems.append("%s.prop_name is '%s', expected one of %s" % [where, prop, str(PROPS)])
			continue
		if seen.has(prop):
			problems.append("%s.prop_name '%s' is authored twice" % [where, prop])
			continue
		seen[prop] = true
		problems.append_array(_check_number(where, row, "bearing_deg"))
		problems.append_array(_check_positive(where, row, "distance_m"))
		problems.append_array(_check_positive(where, row, "footprint_m"))
		var d = row.get("distance_m", 0.0)
		if (d is float or d is int) and is_finite(float(d)):
			if float(d) < MIN_QUARTER_M:
				problems.append("%s.distance_m is %.1f m, inside the %.0f m floor (the NPC ring)" % [
					where, float(d), MIN_QUARTER_M])
			elif float(d) > MAX_QUARTER_M:
				problems.append("%s.distance_m is %.1f m, past the %.0f m ceiling" % [
					where, float(d), MAX_QUARTER_M])
	for prop in PROPS:
		if not seen.has(prop):
			problems.append("house '%s' has no row" % prop)
	return problems


func _check_number(where: String, row: Dictionary, key: String) -> Array[String]:
	var value = row.get(key)
	if not (value is float or value is int):
		return ["%s.%s is not a number" % [where, key]]
	if not is_finite(float(value)):
		return ["%s.%s is not finite" % [where, key]]
	return []


func _check_positive(where: String, row: Dictionary, key: String) -> Array[String]:
	var value = row.get(key)
	if not (value is float or value is int):
		return ["%s.%s is not a number" % [where, key]]
	if not is_finite(float(value)) or float(value) <= 0.0:
		return ["%s.%s is %s, expected a positive metre" % [where, key, str(value)]]
	return []


## Install the authored quarters. Refuses the WHOLE record when any row is
## malformed -- a half-installed city would place some houses from data and
## others from a remembered tangent offset while looking like data took effect.
static func install(record) -> bool:
	if record == null:
		return false
	var problems: Array = record.validate() if record.has_method("validate") else ["no validate()"]
	if not problems.is_empty():
		for problem in problems:
			push_warning("CapitolQuarterData: refusing quarter record: %s" % problem)
		_installed = null
		return false
	_installed = record
	return true


## True once a validated record is installed. A probe that asserts authored
## metres must check this rather than trusting a default.
static func is_installed() -> bool:
	return _installed != null


## The installed record, or null. There is no built-in ring to fall back to.
static func current():
	return _installed


## Drop the installed quarters (tests do this to prove the refusal path).
static func uninstall() -> void:
	_installed = null
