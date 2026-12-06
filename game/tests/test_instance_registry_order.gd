## test_instance_registry_order.gd - a dungeon answers "dungeon" even when the
## zones landed after the registry was first built.
##
## The measured defect: `InstanceService._arena_zones` was built ONCE in
## `_ready`, before `ZoneManager` had any zones. The lobby then answered
## `'zone_dungeon_forest_depths' (open) is not a dungeon` for the whole
## session. The core slice only passed because an earlier beat created and
## destroyed a room, which rebuilt the registry as a side effect -- a gate
## passing for a reason nobody wrote down.
##
## The law under test has two halves, and this gate drives both:
##   the zone count the last build could SEE (zones that arrive without a
##   signal), and the registration door (`zone_loaded`, a zone that lands
##   after we connected).
extends SceneTree

## The deepest zone the game actually instances.
const DUNGEON: String = "zone_dungeon_forest_depths"
## An open zone: it must keep answering "not instanced", or the law is just
## "everything is a dungeon".
const OPEN_ZONE: String = "zone_starter_plains"
## A synthetic zone registered at runtime, to prove the SIGNAL half.
const LATE_ZONE: String = "zone_registry_order_late"


## A body the zone's own entry law accepts (level only; no faction), so a join
## refusal cannot be attributed to the body.
class StubBody:
	extends RefCounted
	var entity_id: String = "registry_order_probe"
	var display_name: String = "Registry Probe"
	var level: int = 99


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


func _finish() -> void:
	print("")
	if _fail == 0:
		print("=== INSTANCE REGISTRY ORDER: %d/%d ===" % [_pass, _pass])
		quit(0)
	else:
		print("=== INSTANCE REGISTRY ORDER: %d passed, %d failed ===" % [_pass, _fail])
		quit(1)


func _run() -> void:
	await process_frame
	var isvc = root.get_node_or_null("InstanceService")
	var zm = root.get_node_or_null("ZoneManager")
	var ds = root.get_node_or_null("DataService")
	_check(isvc != null and zm != null and ds != null,
		"InstanceService + ZoneManager + DataService are up")
	if isvc == null or zm == null or ds == null:
		_finish()
		return

	# A --script boot registers no zones from the persisted store, so put the
	# authored catalog in the table the same way the live game does.
	var authored: Array = ds.get_all_zones()
	for zone in authored:
		if zone != null and not zm._zones.has(zone.id):
			zm.register_zone(zone)
	_check(zm._zones.size() > 0, "the authored zone catalog is registered (%d zones)" % zm._zones.size())

	# 1. The right answer when everything is in place.
	isvc.refresh_registry()
	_check(bool(isvc.is_instanced_zone(DUNGEON)),
		"a declared instanced zone is an instanced zone")
	_check(str(isvc.zone_kind(DUNGEON)) == "dungeon",
		"the depths zone kind is 'dungeon' (got '%s')" % str(isvc.zone_kind(DUNGEON)))
	_check(not bool(isvc.is_instanced_zone(OPEN_ZONE)),
		"an open zone is not instanced")
	_check(str(isvc.zone_kind(OPEN_ZONE)) == "open",
		"an open zone kind is 'open' (got '%s')" % str(isvc.zone_kind(OPEN_ZONE)))

	# 2. Simulate the real boot: the registry is built while the zone table is
	# EMPTY. The wrong answer is reproduced first, so the fix is proven, not
	# assumed.
	var saved: Dictionary = zm._zones.duplicate()
	zm._zones.clear()
	isvc.refresh_registry()
	_check(not bool(isvc.is_instanced_zone(DUNGEON)),
		"a build with no zones answers 'not instanced' (the defect's premise)")

	# 3. The zones arrive WITHOUT a signal (straight into the table, the way a
	# restored KV table lands): the next read must see them.
	zm._zones = saved.duplicate()
	_check(bool(isvc.is_instanced_zone(DUNGEON)),
		"zones that arrived without a signal are seen on the next read")

	# 4. The registration door: a zone registered at runtime is instanced with
	# no manual refresh, because `zone_loaded` invalidates the map.
	var late: ZoneData = ZoneData.new()
	late.id = LATE_ZONE
	late.display_name = "Registry Order Late"
	late.is_instanced = true
	_check(zm.register_zone(late), "a late instanced zone registers")
	_check(bool(isvc.is_instanced_zone(LATE_ZONE)),
		"a zone that lands after boot is instanced on the next read")

	# 5. Idempotent: reading twice changes nothing, and an explicit refresh is
	# stable. (A registry that rebuilt per read would still pass a value test,
	# so the size is compared.)
	var before: int = isvc._arena_zones.size()
	isvc.is_instanced_zone(DUNGEON)
	isvc.is_instanced_zone(DUNGEON)
	var after: int = isvc._arena_zones.size()
	_check(before == after and before > 0,
		"repeated reads do not grow the registry (%d -> %d)" % [before, after])
	isvc.refresh_registry()
	_check(isvc._arena_zones.size() == after
		and bool(isvc.is_instanced_zone(DUNGEON)),
		"an explicit refresh is idempotent and keeps the dungeon")

	# 6. The door itself. A body the zone admits either enters or is refused
	# for a reason that is NOT the registry's; an open zone is still refused
	# with the authored "not a dungeon".
	var body := StubBody.new()
	var joined: Dictionary = isvc.join_instance(body, DUNGEON)
	var reason := str(joined.get("reason", ""))
	_check(reason != "" or str(joined.get("instance_id", "")) != "",
		"joining the dungeon answers with a reason or a room (reason='%s')" % reason)
	_check(not reason.contains("is not an instanced zone"),
		"the dungeon is never refused as 'not an instanced zone' (reason='%s')" % reason)
	var room := str(joined.get("instance_id", ""))
	if room != "":
		zm.destroy_instance(room)
	var open_join: Dictionary = isvc.join_dungeon(body, OPEN_ZONE)
	_check(str(open_join.get("reason", "")).contains("is not a dungeon"),
		"an open zone is still refused as 'not a dungeon' (reason='%s')" % str(open_join.get("reason", "")))

	# Leave the table as we found it.
	zm._zones.erase(LATE_ZONE)
	isvc.refresh_registry()
	_finish()
