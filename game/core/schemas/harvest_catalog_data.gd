## HarvestCatalogData - the gatherable sites a world registers.
##
## `HarvestService.register_node` existed but nothing in a shipped world ever
## called it: nodes only ever came from probes. Two authored loot tables
## (`loot_copper_seam`, `loot_salvage_yard`) named no enemy and no node, so
## their rows never rolled and a vendor shelf was the only door to copper ore.
##
## The sites are content: one row per gatherable place. `HarvestService
## .install_catalog` turns a row into a live node -- the row's `zone_id` names
## the ANCHOR through the region pin's landmark direction (the same anchor the
## world places its zones on) and `offset_m` is planar metres from it (+x east,
## +z north), converted by `ZoneSpawner.planar_to_surface`. No world position is
## authored, so the 100 m prototype planet and the 20 km shipped one place the
## same seam: the conversion reads the walk law and the project radius.
##
## Consumed by `DataService._install_harvest_nodes`, which publishes the rows
## only when the whole record validates -- a half-read catalog would register a
## node with another node's yield.
extends Resource
class_name HarvestCatalogData

const DATA_ID: String = "harvest_nodes"

## Every key a row must author. A missing key is a refusal at install, never a
## default: an invented offset, yield or respawn is a site nobody authored.
const REQUIRED_KEYS: Array[String] = [
	"id",
	"zone_id",
	"item_id",
	"loot_table_id",
	"offset_m",
	"quantity",
	"respawn_sec",
]

@export var id: String = "harvest_nodes"
## One row per gatherable site. See REQUIRED_KEYS; `offset_m` is planar metres
## from the zone's region pin and `min_depth_m`/`max_depth_m` (optional) carry
## the water band a deep site may author.
@export var rows: Array[Dictionary] = []


## The row for `node_id`, or {} when the record does not author it. No fallback.
func row_for(node_id: String) -> Dictionary:
	for row in rows:
		if row is Dictionary and str(row.get("id", "")) == node_id:
			return row
	return {}


## Every problem with this record; empty means usable.
func validate() -> Array[String]:
	var problems: Array[String] = []
	if id != DATA_ID:
		problems.append("id is '%s', expected '%s'" % [id, DATA_ID])
	if rows.is_empty():
		problems.append("no rows: a catalog that installs nothing is a data mistake")
	var seen := {}
	for index in rows.size():
		var row = rows[index]
		var where := "rows[%d]" % index
		if not (row is Dictionary):
			problems.append("%s is not a row" % where)
			continue
		for key in REQUIRED_KEYS:
			if not row.has(key):
				problems.append("%s has no '%s'" % [where, key])
		var nid := str(row.get("id", "")).strip_edges()
		if nid.is_empty():
			problems.append("%s.id is empty" % where)
		elif seen.has(nid):
			problems.append("%s.id '%s' is authored twice" % [where, nid])
		seen[nid] = true
		if str(row.get("zone_id", "")).strip_edges().is_empty():
			problems.append("%s.zone_id is empty" % where)
		if str(row.get("item_id", "")).strip_edges().is_empty():
			problems.append("%s.item_id is empty" % where)
		if str(row.get("loot_table_id", "")).strip_edges().is_empty():
			problems.append("%s.loot_table_id is empty" % where)
		if not (row.get("offset_m") is Vector3):
			problems.append("%s.offset_m is not planar metres (Vector3)" % where)
		problems.append_array(_check_number(where, row, "quantity", true))
		problems.append_array(_check_number(where, row, "respawn_sec", false))
	return problems


func _check_number(where: String, row: Dictionary, key: String, whole: bool) -> Array[String]:
	var value = row.get(key)
	if not (value is float or value is int):
		return ["%s.%s is not a number" % [where, key]]
	if whole and int(value) < 1:
		return ["%s.%s is %s, expected >= 1" % [where, key, value]]
	if not whole and float(value) <= 0.0:
		return ["%s.%s is %s, expected > 0" % [where, key, value]]
	return []
