## IntentBoundsData - the authored bounds a host judges a client intent with.
##
## `NetAuthority` used to hold its damage and reach ceilings as constants, which
## meant a bow was judged with a sword's 6 m reach and there was no way for a
## designer to widen a band without an engine change. The bounds are content:
## one row per reach BAND, each carrying the band's `reach_m` and its
## `max_damage` ceiling. A damage intent names its band (`melee` / `ranged`);
## an intent that names none is judged as melee, the conservative band, never as
## "no bound".
##
## Consumed by `NetAuthority.install()`, which refuses the WHOLE record when any
## row is malformed -- a half-read bound table would judge a bow with a sword's
## reach while looking like data took effect.
extends Resource
class_name IntentBoundsData

const DATA_ID: String = "intent_bounds"

## The bands a damage intent may name. A new band is authored here AND in the
## record; the law refuses a band it has no row for, by name.
const BANDS: Array[String] = ["melee", "ranged"]

@export var id: String = "intent_bounds"
## One row per band: {"band": String, "reach_m": float, "max_damage": float}.
@export var rows: Array[Dictionary] = []


## The row for `band`, or {} when the record does not author it. No fallback.
func row_for(band: String) -> Dictionary:
	for row in rows:
		if row is Dictionary and str(row.get("band", "")) == band:
			return row
	return {}


## Every problem with this record; empty means usable.
func validate() -> Array[String]:
	var problems: Array[String] = []
	if id != DATA_ID:
		problems.append("id is '%s', expected '%s'" % [id, DATA_ID])
	var seen := {}
	for index in rows.size():
		var row = rows[index]
		var where := "rows[%d]" % index
		if not (row is Dictionary):
			problems.append("%s is not a row" % where)
			continue
		var band := str(row.get("band", ""))
		if not BANDS.has(band):
			problems.append("%s.band is '%s', expected one of %s" % [where, band, str(BANDS)])
			continue
		if seen.has(band):
			problems.append("%s.band '%s' is authored twice" % [where, band])
			continue
		seen[band] = true
		problems.append_array(_check_positive(where, row, "reach_m"))
		problems.append_array(_check_positive(where, row, "max_damage"))
	for band in BANDS:
		if not seen.has(band):
			problems.append("band '%s' has no row" % band)
	return problems


func _check_positive(where: String, row: Dictionary, key: String) -> Array[String]:
	var value = row.get(key)
	if not (value is float or value is int):
		return ["%s.%s is not a number" % [where, key]]
	if float(value) <= 0.0:
		return ["%s.%s is %s, expected > 0" % [where, key, value]]
	return []
