## HousingCatalogData - the plot catalog, as authored data.
##
## The gap this closes: HousingService could sell a plot only if a SCENE had
## called `register_plot` first, so outside that one demo ring a player had no
## plot to buy, nothing survived a restart, and there was no surface that listed
## a plot at all. The catalog is data now: ONE record lists every plot with its
## zone, its seat on the globe, its price and its upkeep.
##
## `HousingService` reads this through `DataService.get_housing_catalog()`: the
## service owns the purchase gates and the persistence, the record owns the
## numbers (AGENTS.md: define from schema + data). Adding a plot is an edit to
## `data/balance/housing_catalog.tres`, never a code change.
##
## A record is REFUSED, never defaulted: `problems()` names every fault (a plot
## with no zone, a price below 1, a bearing outside 0..360, a reach that is not
## positive, a duplicate id, a negative upkeep), and `is_valid()` is the one
## read of that list. There is no second catalog in code.
##
## Each entry is a Dictionary with these keys (all authored, none inferred):
##   id            "plot_<place>"   the plot's own id (naming law)
##   display_name  the words a player reads in the panel
##   zone_id       the zone the plot stands in (must resolve in data/zones)
##   bearing_deg   0..360 on the boot frame (the same frame village_props uses)
##   reach_rad     a short walk from the spawn centre, in radians on the globe
##   price         gold to buy the deed (>= 1)
##   upkeep_gold   gold a cycle to keep it (>= 0; 0 means no upkeep)
##   description   one sentence the panel shows under the name
extends Resource
class_name HousingCatalogData

const DATA_ID: String = "housing_catalog"

## Every balance record carries its own id, and `DataService` keys the record by
## it (`test_data_naming_lint` fails a .tres that authors a field its schema does
## not declare, so this field must exist here).
@export var id: String = DATA_ID

## The catalog itself. Typed so a malformed row is caught on load, not at read.
@export var plots: Array[Dictionary] = []


## The row for `plot_id`, or {} when the catalog has none. The one lookup, so a
## caller never walks the array itself.
func find(plot_id: String) -> Dictionary:
	for row in plots:
		if str(row.get("id", "")) == plot_id:
			return row
	return {}


## Every plot id, in authored order.
func ids() -> Array:
	var out: Array = []
	for row in plots:
		out.append(str(row.get("id", "")))
	return out


## Every fault in the record, as a sentence, so a boot log or a gate can print
## the reason instead of a bare false.
func problems() -> Array:
	var out: Array = []
	if plots.is_empty():
		out.append("the catalog lists no plots")
	var seen: Dictionary = {}
	for i in plots.size():
		var row: Dictionary = plots[i]
		var rid := str(row.get("id", "")).strip_edges()
		var where := "row %d" % i
		if rid == "":
			out.append("%s has no id" % where)
			continue
		where = rid
		if not rid.begins_with("plot_"):
			out.append("%s does not use the plot_ id prefix" % where)
		if seen.has(rid):
			out.append("%s is listed twice" % where)
		seen[rid] = true
		if str(row.get("display_name", "")).strip_edges() == "":
			out.append("%s has no display_name" % where)
		if str(row.get("zone_id", "")).strip_edges() == "":
			out.append("%s has no zone_id" % where)
		var bearing := float(row.get("bearing_deg", -1.0))
		if bearing < 0.0 or bearing >= 360.0:
			out.append("%s has a bearing outside 0..360 (%s)" % [where, str(bearing)])
		var reach := float(row.get("reach_rad", 0.0))
		if reach <= 0.0:
			out.append("%s has a reach that is not positive" % where)
		var price := int(row.get("price", 0))
		if price < 1:
			out.append("%s has a price below 1 gold" % where)
		if int(row.get("upkeep_gold", 0)) < 0:
			out.append("%s has a negative upkeep" % where)
	return out


func is_valid() -> bool:
	return problems().is_empty()
