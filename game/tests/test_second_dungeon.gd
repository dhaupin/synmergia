## test_second_dungeon.gd - a second place to descend, with its own floor, boss
## and deposit.
##
## The first dungeon (`zone_dungeon_forest_depths`) proved the shape: an
## instanced zone whose boss is authored as a world-boss record, whose floor is
## DERIVED from the zone's own spawn shelf, and whose room clears exactly once.
## This gate asserts the second dungeon is a RECORD obeying those same laws --
## not a copy of the first one's numbers:
##   - the zone declares itself instanced (capacity/limit from data)
##   - its shelf rows resolve to real enemy templates
##   - its boss template resolves with authored stats and points at its deposit
##   - that deposit names only real item ids (with a negative control)
##   - the floor is the shelf centroid, equal to the authored bind point
##   - the door is authored in a zone that has a seat, and leads here
##   - a room arms, clears once with the hand that did it, and refuses to re-arm
extends SceneTree

const ZONE: String = "zone_dungeon_sunken_vault"
const TABLE: String = "spawn_sunken_vault"
const BOSS: String = "vault_warden"
const LOOT: String = "loot_sunken_vault"
const DOOR: String = "dungeon_sunken_vault_entrance"
const OWNER: String = "vault_gate_owner"
const KILLER_ID: String = "vault_gate_killer"

var _pass: int = 0
var _fail: int = 0
var _cleared: Array = []


func _initialize() -> void:
	call_deferred("_run")


func _check(cond: bool, label: String) -> void:
	if cond:
		_pass += 1
		print("PASS  ", label)
	else:
		_fail += 1
		printerr("FAIL  ", label)


## A member method, not a lambda: `instance_cleared` lives on an autoload that
## outlives this SceneTree.
func _on_cleared(instance_id: String, _data: Dictionary) -> void:
	_cleared.append(instance_id)


func _run() -> void:
	await process_frame
	var svc = root.get_node_or_null("SpawnService")
	var zm = root.get_node_or_null("ZoneManager")
	var ds = root.get_node_or_null("DataService")
	_check(svc != null and zm != null and ds != null,
		"SpawnService + ZoneManager + DataService are up")
	if svc == null or zm == null or ds == null:
		_finish()
		return

	# --- A. the zone is authored, and says it is instanced ------------------
	var zone = ds.get_zone(ZONE)
	_check(zone != null, "the vault zone record resolves ('%s')" % ZONE)
	if zone == null:
		_finish()
		return
	_check(bool(zone.is_instanced) and int(zone.instance_capacity) > 0
			and float(zone.instance_time_limit) > 0.0,
		"it declares itself instanced (capacity %d, %ds)" % [
			int(zone.instance_capacity), int(float(zone.instance_time_limit))])
	# ZoneManager registers zones from its persisted store, which a --script
	# boot does not have; register the authored record the way the live game
	# would have it.
	var record: Resource = load("res://data/zones/%s.tres" % ZONE)
	zm.register_zone(record)
	if not zm.instance_cleared.is_connected(_on_cleared):
		zm.instance_cleared.connect(_on_cleared)

	# --- B. its shelf is real ----------------------------------------------
	var table = ds.get_spawn_table(TABLE)
	_check(table != null and str(table.zone_id) == ZONE,
		"the vault shelf resolves and belongs to this zone ('%s')" % TABLE)
	var rows: Array = table.entries if table != null else []
	var templates: Array = []
	var phantom: Array = []
	for row in rows:
		if not (row is Dictionary):
			continue
		var tid := str((row as Dictionary).get("template_id", ""))
		if tid == "":
			continue
		if not templates.has(tid):
			templates.append(tid)
		if ds.get_enemy(tid) == null:
			phantom.append(tid)
	_check(rows.size() >= 3 and not templates.is_empty() and phantom.is_empty(),
		"shelf rows=%d templates=%s phantom=%s" % [rows.size(), str(templates), str(phantom)])

	# --- C. the boss is a real template with a real deposit ------------------
	var boss_rec = ds.get_enemy(BOSS)
	_check(boss_rec != null and bool(boss_rec.is_boss) and int(boss_rec.level) > 0
			and int(boss_rec.health) > 0,
		"the boss template resolves with authored stats ('%s', L%d, %d hp)" % [
			BOSS, int(boss_rec.level) if boss_rec != null else -1,
			int(boss_rec.health) if boss_rec != null else -1])
	_check(boss_rec != null and str(boss_rec.loot_table_id) == LOOT,
		"and it points at its own deposit ('%s')" % (str(boss_rec.loot_table_id) if boss_rec != null else "<null>"))
	# Static, preload-only utility: no class_name in this repo's convention.
	var Resolver := load("res://core/schemas/loot_table_resolver.gd")
	var loot = Resolver.load_table(LOOT)
	var entries: Array = loot.entries if loot != null else []
	var bad_items: Array = []
	for entry in entries:
		if not (entry is Dictionary):
			continue
		var iid := str((entry as Dictionary).get("item_id", ""))
		if iid == "" or ds.get_item(iid) == null:
			bad_items.append(iid)
	_check(entries.size() >= 3 and bad_items.is_empty(),
		"every deposit row names a real item (%d rows, bad=%s)" % [entries.size(), str(bad_items)])
	# Negative control: the same reader must reject an id nobody authored.
	_check(ds.get_item("item_vault_does_not_exist") == null,
		"the item reader is not answering yes to everything (negative control)")

	# --- D. the floor is derived from the shelf, not typed -------------------
	var spec: Dictionary = svc.world_boss_spec_for_zone(ZONE)
	_check(not spec.is_empty() and str(spec.get("boss_template_id", "")) == BOSS,
		"the zone owns a boss record naming this template (spec '%s')" % str(spec.get("spec_id", "")))
	var schedule: String = str(svc.world_boss_schedule_refusal(spec))
	_check(schedule != "" and schedule.contains("instanced"),
		"and the record is instance-only BY NAME: '%s'" % schedule)
	var placed: Dictionary = svc.instance_boss_position(zone)
	var pos: Vector3 = placed.get("position", Vector3.ZERO)
	var shelf := _shelf_centroid(table, float(zone.zone_radius))
	_check(str(placed.get("refusal", "")) == "" and not pos.is_zero_approx(),
		"the boss has a floor point that is not the origin (%s)" % str(pos))
	_check(pos.distance_to(shelf) < 0.001,
		"and it is the shelf centroid: derived %s vs authored %s" % [str(shelf), str(pos)])
	_check(pos.distance_to(zone.bind_point) < 0.001 and pos.length() < float(zone.zone_radius),
		"the zone's bind point agrees, and the floor is inside the radius")
	_check(is_equal_approx(pos.y, 0.0), "and it stands on the room's floor plane (y=0)")

	# --- E. the door is authored where someone can stand --------------------
	var door = ds.get_gateway(DOOR)
	_check(door != null and str(door.destination_zone_id) == ZONE,
		"the stair leads here ('%s' -> '%s')" % [
			str(door.source_zone_id) if door != null else "<null>", ZONE])
	var source_zone = ds.get_zone(str(door.source_zone_id)) if door != null else null
	_check(source_zone != null and not (source_zone.bind_point as Vector3).is_zero_approx(),
		"and its source zone has a seat, so the place law can seat the stair (%s)" % (
			str(source_zone.bind_point) if source_zone != null else "<null>"))

	# --- F. the room arms, clears once, and refuses to re-arm ---------------
	var iid: String = zm.create_instance(ZONE, OWNER)
	_check(iid != "", "the owner gets a vault room (%s)" % iid)
	await process_frame
	await process_frame
	var boss = svc.get_instance_boss(iid) if iid != "" else null
	_check(boss != null and zm.is_instance_cleared(iid) == false,
		"the room starts live, with its warden standing")
	if boss != null:
		var killer = load("res://core/entities/entity.gd").new()
		killer.entity_id = KILLER_ID
		boss.take_damage(999999999, killer)
	await process_frame
	await process_frame
	var rec: Dictionary = zm.get_instance(iid) if iid != "" else {}
	_check(_cleared.size() == 1 and str(_cleared[0]) == iid,
		"one warden death clears the room exactly once (%d)" % _cleared.size())
	_check(bool(rec.get("cleared", false)) and str(rec.get("cleared_by", "")) == KILLER_ID,
		"and it names the hand that did it ('%s')" % str(rec.get("cleared_by", "")))
	var rearm: String = svc.instance_boss_refusal(iid) if iid != "" else ""
	_check(rearm != "" and rearm.contains("cleared"),
		"re-arming refuses BY NAME: '%s'" % rearm)
	var second: String = zm.create_instance(ZONE, OWNER)
	_check(second == "", "a second live room for the same owner is refused (got '%s')" % second)
	if iid != "":
		_check(zm.destroy_instance(iid) and zm.get_instance(iid).is_empty(),
			"the room tears down and its record goes with it")

	_finish()


## The shelf law's arithmetic, repeated here as the test's own expectation: a
## row's reach is an angle out from the pole and its bearing is a yaw, so the
## seat is (sin(bearing) * reach/PI * radius, 0, cos(bearing) * reach/PI * radius)
## and the floor is their centroid.
func _shelf_centroid(table, radius: float) -> Vector3:
	var sum := Vector3.ZERO
	var seats := 0
	for row in (table.entries if table != null else []):
		if not (row is Dictionary):
			continue
		var reach := float((row as Dictionary).get("reach_rad", 0.0))
		if reach <= 0.0:
			continue
		var bearing := deg_to_rad(float((row as Dictionary).get("bearing_deg", 0.0)))
		var r := reach / PI * radius
		sum += Vector3(sin(bearing) * r, 0.0, cos(bearing) * r)
		seats += 1
	if seats == 0:
		return Vector3.ZERO
	var point: Vector3 = sum / float(seats)
	point.y = 0.0
	return point


func _finish() -> void:
	var zm = root.get_node_or_null("ZoneManager")
	if zm != null and zm.instance_cleared.is_connected(_on_cleared):
		zm.instance_cleared.disconnect(_on_cleared)
	print("---")
	if _fail == 0:
		print("PASS: second dungeon (%d checks)" % _pass)
	else:
		printerr("FAIL: %d of %d checks failed" % [_fail, _pass + _fail])
	quit(1 if _fail > 0 else 0)
