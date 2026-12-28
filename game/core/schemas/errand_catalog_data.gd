## ErrandCatalogData - the world errand rows (escort + defend) as authored data.
##
## The gap this closes (round 108): ESCORT and DEFEND quest objectives had no
## event in the tree to count. An errand is a real place a player walks to (a
## waiting escort post, a waking stone), so its seat, its walk distance and its
## hold time live in DATA (`data/balance/errands.tres`), read through
## `DataService.get_errand_catalog()`. Adding an errand is an edit to the
## record, never a code change.
##
## Each row is a Dictionary with these keys (all authored, none inferred):
##   id                       "errand_..."  the errand's own id (naming law)
##   kind                     "escort" or "defend"
##   display_name             the words a player reads in the objective row
##   description              one sentence the world can show on wake/start
##   zone_id                  the zone the errand stands in (resolves in data/zones)
##   bearing_deg              0..360 on the boot spawn frame (village_props frame)
##   reach_m                  metres of arc from the spawn plaza seat (>= 1)
##   destination_name         escort only: where the walk ends ("Haven")
##   destination_bearing_deg  escort only: 0..360 on the same frame
##   destination_reach_m      escort only: metres of arc from the spawn plaza
##   hold_seconds             defend only: whole seconds the ground must be held
##   radius_m                 defend only: metres from the stone a holder may stand
##
## A record is REFUSED, never defaulted: `problems()` names every fault and
## `is_valid()` is the one read of that list.
extends Resource
class_name ErrandCatalogData

const DATA_ID: String = "errands"
const KIND_ESCORT: String = "escort"
const KIND_DEFEND: String = "defend"

## Every balance record carries its own id (`DataService` keys the record by
## it, and `test_data_naming_lint` fails a .tres that authors a field its
## schema does not declare).
@export var id: String = DATA_ID

@export var rows: Array[Dictionary] = []


## The row for `errand_id`, or {} when the catalog has none.
func find(errand_id: String) -> Dictionary:
	for row in rows:
		if str(row.get("id", "")) == errand_id:
			return row
	return {}


## Every errand id, in authored order.
func ids() -> Array:
	var out: Array = []
	for row in rows:
		out.append(str(row.get("id", "")))
	return out


## Every fault in the record, as a sentence.
func problems() -> Array:
	var out: Array = []
	if rows.is_empty():
		out.append("the errand catalog lists no errands")
	var seen: Dictionary = {}
	for i in rows.size():
		var row: Dictionary = rows[i]
		var rid := str(row.get("id", "")).strip_edges()
		var where := "row %d" % i
		if rid == "":
			out.append("%s has no id" % where)
			continue
		where = rid
		if not rid.begins_with("errand_"):
			out.append("%s does not use the errand_ id prefix" % where)
		if seen.has(rid):
			out.append("%s is listed twice" % where)
		seen[rid] = true
		if str(row.get("display_name", "")).strip_edges() == "":
			out.append("%s has no display_name" % where)
		if str(row.get("zone_id", "")).strip_edges() == "":
			out.append("%s has no zone_id" % where)
		var kind := str(row.get("kind", ""))
		if kind != KIND_ESCORT and kind != KIND_DEFEND:
			out.append("%s has an unknown kind '%s'" % [where, kind])
			continue
		var bearing := float(row.get("bearing_deg", -1.0))
		if bearing < 0.0 or bearing >= 360.0:
			out.append("%s has a bearing outside 0..360 (%s)" % [where, str(bearing)])
		if float(row.get("reach_m", 0.0)) < 1.0:
			out.append("%s has a reach below 1 metre" % where)
		if kind == KIND_ESCORT:
			if str(row.get("destination_name", "")).strip_edges() == "":
				out.append("%s has no destination_name" % where)
			var dest_bearing := float(row.get("destination_bearing_deg", -1.0))
			if dest_bearing < 0.0 or dest_bearing >= 360.0:
				out.append("%s has a destination bearing outside 0..360 (%s)" % [where, str(dest_bearing)])
			if float(row.get("destination_reach_m", 0.0)) < 1.0:
				out.append("%s has a destination reach below 1 metre" % where)
		else:
			if int(row.get("hold_seconds", 0)) < 1:
				out.append("%s has a hold shorter than one second" % where)
			if float(row.get("radius_m", 0.0)) <= 0.0:
				out.append("%s has a hold radius that is not positive" % where)
	return out


func is_valid() -> bool:
	return problems().is_empty()
