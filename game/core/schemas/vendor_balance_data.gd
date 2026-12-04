## VendorBalanceData - the vendor location price ladder (#185, from
## labs/data-engine-separation.md sec. 11).
##
## A vendor's price is `base * npc multiplier * offering multiplier *
## location multiplier`, and the LOCATION multiplier is the only piece of
## that which was code: `vendor_service._get_location_multiplier` and
## `npc_data.get_location_cost_modifier` carried the same five-rung match,
## and both ended in a silent `return 1.0`. A silent town price for a
## dungeon is a balance bug nobody sees, so the ladder is a record now and
## an unknown location REFUSES (-1.0) instead of guessing.
##
## One row per `NPCData.LocationType`; the index IS the enum value, so the
## vocabulary stays in the schema and only the numbers live here.
##
## The default is EMPTY on purpose: a default ladder in code would be the
## second data table this change exists to delete. Until
## `data/balance/vendor_balance.tres` installs a valid record, vendoring
## refuses (receipt 3 of #185).
extends Resource
class_name VendorBalanceData

const DATA_ID: String = "vendor_balance"

@export var id: String = DATA_ID

## Index == NPCData.LocationType (TOWN, OUTPOST, VILLAGE, DUNGEON, CAPITAL).
@export var location_multipliers: Array[float] = []

## The installed record. Static (like ScopeBand) so an autoload-free caller --
## NPCData is a Resource, and the script-mode probes load schemas without a
## tree -- can read the SAME table the service prices with. One install
## point: DataService.load_balance().
static var _current: VendorBalanceData = null


## Install a validated record. A malformed one is refused whole (never a
## partial ladder), leaving the previous install or nothing at all.
static func install(record: VendorBalanceData) -> bool:
	if record == null or not record.is_valid():
		return false
	_current = record
	return true


static func current() -> VendorBalanceData:
	return _current


## The price multiplier for a location, or -1.0 when the location is not
## authored. Callers must refuse at -1.0; there is no 1.0 fallback.
func multiplier_for(location_type: int) -> float:
	if location_type < 0 or location_type >= location_multipliers.size():
		return -1.0
	var m: float = float(location_multipliers[location_type])
	return m if m > 0.0 else -1.0


## Structural gate: one positive multiplier for every location rung.
func is_valid() -> bool:
	if location_multipliers.size() < LOCATION_RUNGS:
		return false
	for m in location_multipliers:
		if float(m) <= 0.0:
			return false
	return true


## NPCData.LocationType.TOWN .. .CAPITAL.
const LOCATION_RUNGS: int = 5
