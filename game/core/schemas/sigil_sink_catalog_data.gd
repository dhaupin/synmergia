## SigilSinkCatalogData - the Concord SINK catalog, authored (#186, from
## labs/data-engine-separation.md sec. 11, candidate 4).
##
## `sigil_sink_service.gd` owned nine rows as a `const SINKS` Array: sink ids,
## prices in Concord Sigils, grant quantities and the shop's flavour copy. Those
## are content -- a designer retunes the Concord's mirror door here -- so the
## rows live in `data/balance/sigil_sink_catalog.tres` and the service keeps the
## BEHAVIOUR: the gate-before-books order, the debit, the grant, the refund on a
## failed grant, the QoS line and the audit emit are all still code.
##
## No fallback table. A missing or malformed record refuses the sink action by
## name (`no sink catalog record`), and `install()` only ever replaces the
## previous record on success, so a data mistake costs a purchase, never grants
## a wrong price.
##
## OPEN AMBIGUITY (#186, deliberately NOT resolved here): the catalog prices
## five mounts, and four of those mount records declare `source =
## MountSource.DROP` (plains_runner, reef_glider, trench_wyrm, storm_lancer)
## while this catalog's own comment says only VENDOR mounts are sold here. The
## rows below are the code's rows, byte for byte, because the disagreement is a
## design decision (re-source the mounts, or accept that DROP mounts are sold at
## the Concord) and copying a resolution that nobody made would hide it.
## `test_sigil_sinks` REPORTS the split on every run instead of asserting either
## side of it.
##
## Kinds: `SinkKind` is the vocabulary of grant legs. A row whose kind is not one
## of them is refused at install -- a sink ships WITH its grant leg or not at
## all (no fake sinks).
extends Resource
class_name SigilSinkCatalogData

const DATA_ID: String = "sigil_sink_catalog"
const RECORD_PATH: String = "res://data/balance/sigil_sink_catalog.tres"

## The kinds a catalog row can ride. MOUNT and TITLE resolve through
## RideService's ownership book and TitleService's register; RESPAWN stamps
## `item_soulbind_ticket` copies into the rider's bag. Order matters: the
## numeric value is what the authored rows carry.
enum SinkKind { MOUNT, TITLE, RESPAWN }

## The shop's row label for a kind (the panel shows this, not the number).
static func kind_name(kind: int) -> String:
	match kind:
		SinkKind.MOUNT:
			return "mount"
		SinkKind.TITLE:
			return "title"
		SinkKind.RESPAWN:
			return "respawn"
	return ""


@export var id: String = DATA_ID

## One row per sink: sink_id, kind (SinkKind), sigils, quantity (RESPAWN only),
## display_name, detail. Authored in data/balance/sigil_sink_catalog.tres.
@export var sinks: Array = []

static var _current: SigilSinkCatalogData = null
static var _resolved: bool = false


## Install a validated record. A malformed record is refused and the previous
## record is kept -- a half-loaded shop is worse than an old one.
static func install(record) -> bool:
	if record == null or not record.has_method("is_valid") or not record.is_valid():
		return false
	_current = record
	_resolved = true
	return true


## The authored record, resolved once from RECORD_PATH when nothing installed it
## (script-mode readers have no DataService autoload).
static func _resolve() -> SigilSinkCatalogData:
	if _current != null or _resolved:
		return _current
	_resolved = true
	if ResourceLoader.exists(RECORD_PATH):
		var record = ResourceLoader.load(RECORD_PATH)
		if record != null and record.has_method("is_valid") and record.is_valid():
			_current = record
	return _current


static func current() -> SigilSinkCatalogData:
	return _resolve()


## Every named problem with this record. Empty means it is installable.
func validate() -> Array:
	var problems: Array = []
	if sinks.is_empty():
		problems.append("no sink rows")
		return problems
	var seen: Dictionary = {}
	for row in sinks:
		if not (row is Dictionary):
			problems.append("a row is not a Dictionary")
			continue
		var sink_id := str(row.get("sink_id", ""))
		if sink_id.is_empty():
			problems.append("a row has no sink_id")
			continue
		if seen.has(sink_id):
			problems.append("duplicate sink_id '%s'" % sink_id)
		seen[sink_id] = true
		var kind = row.get("kind", -1)
		if not (kind is int or kind is float):
			problems.append("'%s' kind is not a number" % sink_id)
		elif int(kind) < int(SinkKind.MOUNT) or int(kind) > int(SinkKind.RESPAWN):
			problems.append("'%s' kind %d has no grant leg" % [sink_id, int(kind)])
		if int(row.get("sigils", 0)) <= 0:
			problems.append("'%s' carries no positive price" % sink_id)
		if str(row.get("display_name", "")).is_empty():
			problems.append("'%s' has no display name" % sink_id)
		if int(row.get("quantity", 1)) <= 0:
			problems.append("'%s' grants no quantity" % sink_id)
	return problems


func is_valid() -> bool:
	return validate().is_empty()


## The row for a sink id, or {} -- the caller names the refusal.
func get_sink(sink_id: String) -> Dictionary:
	if sink_id.is_empty():
		return {}
	for row in sinks:
		if row is Dictionary and str(row.get("sink_id", "")) == sink_id:
			return row
	return {}


## A copy of the rows, so a reader cannot mutate the installed catalog.
func rows() -> Array:
	return sinks.duplicate(true)
