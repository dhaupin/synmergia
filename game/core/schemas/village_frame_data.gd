## VillageFrameData - the authored plaza frame: where the village's four
## structures stand, in METRES from the spawn centre.
##
## The frame used to be four angular constants in
## `entities/starter_village.gd` (HALL_REACH 0.017 rad = ~340 m on the 20 km
## planet, FORGE 0.019 = ~380 m, SIGN 0.013 = ~260 m, STORE 0.020 = ~400 m),
## which put the hall 340 m from the elder who lives in it while the round-25
## seat edit put that elder 24 m from spawn. The ring is content: one row per
## prop, each carrying the BEARING the tangent frame uses and the DISTANCE IN
## METRES from the spawn plaza. A metre row is scale-honest: the builder
## divides by `planet_radius`, so the same record places the same metres on the
## 20 km planet and on a 100 m bench.
##
## HarborDock is NOT a row. It rides its own anchor law
## (`StarterVillage.harbor_frame`) on the authored cove strand outside the
## plaza flat, because the harbor is a shoreline feature, not a plaza bearing.
## (`TerrainGen.village_harbor_dir` is a different place: the mainland ferry
## landing on the strait the cart road crosses to.)
##
## Consumed by `StarterVillage.build()`, which refuses a row by NAME when the
## record is absent, when a prop has no row, or when a row's distance is past
## the radius's layout budget -- never a remembered 340 m ring.
extends Resource
class_name VillageFrameData

const DATA_ID: String = "village_frames"

## The plaza structures the frame authors, in build order. A new structure is
## named here AND authored as a row; the builder refuses a prop with no row.
const PROPS: Array[String] = ["VillageHall", "ForgeStall", "WaySignpost", "GeneralStore"]

## The one plaza prop that is deliberately NOT a frame row (its own anchor law).
const HARBOR_PROP: String = "HarborDock"

## The layout budget in radians. A row whose `distance_m / planet_radius`
## exceeds this asks a small globe to carry a planet-scale ring: at 20 km every
## authored row is ~0.002 rad, at a 100 m bench the store is 0.60 rad (inside
## this budget), and a 30 m globe would need 2.0 rad -- refused by name. This
## replaces the old `reach_floor` pad, which existed only because the ring was
## authored in angles; a metre row needs no floor, only a law that says no.
const MAX_LAYOUT_REACH_RAD: float = 0.75

@export var id: String = "village_frames"
## One row per prop: {"prop_name": String, "bearing_deg": float,
## "distance_m": float, "footprint_m": float, "seat_npc_id": String}.
## `footprint_m` is the prop's authored HALF-EXTENT in metres (the largest
## horizontal reach of its walls): two props whose centres stand closer than
## the sum of their footprints overlap, which the builder refuses by name.
## `seat_npc_id` may be empty (the way-sign is a plaza landmark, not a door);
## when named it must resolve to an NPCData, which the world-content record
## resolves at boot.
@export var rows: Array[Dictionary] = []

## The cached validated record (`DataService.load_balance()` is the one
## installer). A static cache keeps this schema autoload-free so script-mode
## probes can install a record and prove the refusal path.
static var _installed = null


## The row for `prop_name`, or {} when the record does not author it. No
## fallback: a missing row is a refusal the builder names.
func row_for(prop_name: String) -> Dictionary:
	for row in rows:
		if row is Dictionary and str(row.get("prop_name", "")) == prop_name:
			return row
	return {}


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
		var seat = row.get("seat_npc_id", "")
		if not (seat is String):
			problems.append("%s.seat_npc_id is not a String" % where)
	for prop in PROPS:
		if not seen.has(prop):
			problems.append("prop '%s' has no row" % prop)
	if seen.has(HARBOR_PROP):
		problems.append("row '%s' is refused: the harbor rides its own anchor law" % HARBOR_PROP)
	return problems


## The authored half-extent for `prop_name` (0.0 when the record authors none;
## a record without it cannot install, so the builder never sees that case).
func footprint_for(prop_name: String) -> float:
	return float(row_for(prop_name).get("footprint_m", 0.0))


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


## Install the authored frame. Refuses the WHOLE record when any row is
## malformed -- a half-installed ring would place some structures from data and
## others from a remembered constant while looking like data took effect.
static func install(record) -> bool:
	if record == null:
		return false
	var problems: Array = record.validate() if record.has_method("validate") else ["no validate()"]
	if not problems.is_empty():
		for problem in problems:
			push_warning("VillageFrameData: refusing frame record: %s" % problem)
		_installed = null
		return false
	_installed = record
	return true


## True once a validated record is installed. A probe that asserts authored
## metres must check this (or install first) rather than trusting a default.
static func is_installed() -> bool:
	return _installed != null


## The installed record, or null. There is no built-in ring to fall back to.
static func current():
	return _installed


## Drop the installed frame (tests do this to prove the refusal path).
static func uninstall() -> void:
	_installed = null
