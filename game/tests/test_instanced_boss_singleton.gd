## test_instanced_boss_singleton.gd - one room, one boss, and never a copy at
## the world origin.
##
## The measured defect (vault lane, round 13): creating a Sunken Vault room
## logged `WORLD BOSS: Vault Warden has appeared in instance_1` and a second
## warden body stood at (0, 0, 0) beside the shelf-seated instance boss.
##
## The laws under test:
##   * an instanced zone's boss record is refused for the globe
##     (`world_boss_schedule_refusal`), so no globe timer may own it;
##   * a room arms exactly ONE boss, at the point `instance_boss_position`
##     derives from the zone's own shelf;
##   * a non-instanced world boss still schedules -- the refusal is about the
##     zone being instanced, not about world bosses.
extends SceneTree

const ZONE: String = "zone_dungeon_sunken_vault"
const OPEN_ZONE: String = "zone_starter_plains"
const OWNER: String = "wbcopy_owner"
const ZERO_TOLERANCE_M: float = 0.5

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


func _on_cleared(instance_id: String, _data: Dictionary) -> void:
	_cleared.append(instance_id)


## Every live body whose template or display name is the warden. Read through
## the registry, not through SpawnService's own map: the defect is a body that
## exists while the map knows only one.
func _warden_bodies() -> Array:
	var out: Array = []
	var es = root.get_node_or_null("EntityService")
	if es == null:
		return out
	for body in es.get_all_entities():
		if body == null or not is_instance_valid(body):
			continue
		var tpl := ""
		if "template_id" in body:
			tpl = str(body.template_id)
		var shown := str(body.display_name) if "display_name" in body else ""
		if tpl == "vault_warden" or shown.to_lower().contains("vault warden"):
			out.append(body)
	return out


func _run() -> void:
	await process_frame
	var svc = root.get_node_or_null("SpawnService")
	var zm = root.get_node_or_null("ZoneManager")
	var ds = root.get_node_or_null("DataService")
	var es = root.get_node_or_null("EntityService")
	var ins = root.get_node_or_null("InstanceService")
	_check(svc != null and zm != null and ds != null and es != null and ins != null,
		"SpawnService + ZoneManager + DataService + EntityService + InstanceService are up")
	if svc == null or zm == null or ds == null or es == null or ins == null:
		_finish()
		return

	var zone = ds.get_zone(ZONE)
	var zone_record: Resource = load("res://data/zones/%s.tres" % ZONE)
	if zone_record != null:
		zm.register_zone(zone_record)
	_check(zone != null and bool(ins.is_instanced_zone(ZONE)),
		"the vault zone resolves and is recognised as instanced")
	if not zm.instance_cleared.is_connected(_on_cleared):
		zm.instance_cleared.connect(_on_cleared)

	# --- A. the globe refuses the record ------------------------------------
	var spec: Dictionary = svc.world_boss_spec_for_zone(ZONE)
	var globe_refusal := str(svc.world_boss_schedule_refusal(spec)) if not spec.is_empty() else ""
	_check(not spec.is_empty() and globe_refusal.contains("instanced"),
		"the vault's owner record is refused for the globe by name: '%s'" % globe_refusal)

	# --- B. one room, one boss, at the shelf point --------------------------
	var iid: String = zm.create_instance(ZONE, OWNER)
	_check(iid != "", "the vault mints a room (%s)" % iid)
	await process_frame
	await process_frame
	var placed: Dictionary = svc.instance_boss_position(zone)
	var shelf: Vector3 = placed.get("position", Vector3.ZERO)
	# A room stands in its OWN space now: the record's own depth
	# (`ZoneData.instance_room_depth`) drops the shelf floor, so the boss the room
	# arms stands on the room's floor, not on the world's. The depth is DATA, not
	# a count of live rooms, so the same dungeon answers the same floor line on
	# every visit. Read duck-typed, so a record without the field answers 0.
	var room_frame: Dictionary = zm.resolve_zone_or_room(iid) if iid != "" else {}
	var expected: Vector3 = room_frame.get("boss_seat", room_frame.get("seat", Vector3.ZERO))
	var authored_depth: float = 0.0
	if zone != null and "instance_room_depth" in zone:
		authored_depth = float(zone.instance_room_depth)
	var boss = svc.get_instance_boss(iid) if iid != "" else null
	var census: Array = _warden_bodies()
	print("  census: %d warden bodies at %s" % [census.size(), str(census.map(
		func(b): return "%s@%s(%s)" % [str(b.name), str(b.global_position),
			str(zm.get_entity_zone_id(b))]))])
	_check(boss != null and is_instance_valid(boss),
		"the room armed its boss (%s)" % (str(boss.entity_id) if boss != null else "<null>"))
	_check(census.size() == 1,
		"exactly one warden body exists for the room (got %d)" % census.size())
	var at_origin: Array = census.filter(func(b): return b.global_position.length() < ZERO_TOLERANCE_M)
	_check(at_origin.is_empty(),
		"no warden body stands at the world origin (%d do)" % at_origin.size())
	_check(authored_depth > 0.0 and absf((shelf.y - expected.y) - authored_depth) < 0.01,
		"the room's own floor is the record's %.1f m below the shelf (shelf y %.2f -> room y %.2f)" % [
			authored_depth, shelf.y, expected.y])
	_check(not expected.is_zero_approx() and boss != null
			and boss.global_position.is_equal_approx(expected),
		"the one boss stands on the room's own floor %s (shelf %s, boss %s)" % [
			str(expected), str(shelf), str(boss.global_position) if boss != null else "<null>"])

	# --- C. a non-instanced world boss still schedules ----------------------
	var open_zone = ds.get_zone(OPEN_ZONE)
	_check(open_zone != null, "the open zone record resolves ('%s')" % OPEN_ZONE)
	var open_refusal := str(svc.world_boss_schedule_refusal({
		"zone_id": OPEN_ZONE, "boss_template_id": "vault_warden",
	}))
	_check(open_refusal == "",
		"a boss record aimed at an OPEN zone is not refused for the globe: '%s'" % open_refusal)

	# --- D. the shared warden record is one room's, not two -----------------
	var second: String = zm.create_instance(ZONE, OWNER + "_b")
	_check(second != "" and second != iid, "a second owner gets its own room (%s)" % second)
	await process_frame
	await process_frame
	var second_boss = svc.get_instance_boss(second) if second != "" else null
	var census2: Array = _warden_bodies()
	_check(second_boss != null and second_boss != boss,
		"each room owns its own boss body")
	_check(census2.size() == 2,
		"two rooms, two warden bodies, nothing extra (got %d)" % census2.size())
	# Two live rooms own ONE floor line (the record's height), so their bosses
	# must stand on their own LATERAL slots, never on one point.
	var second_frame: Dictionary = zm.resolve_zone_or_room(second) if second != "" else {}
	var second_expected: Vector3 = second_frame.get("boss_seat", Vector3.ZERO)
	_check(second_boss != null and is_instance_valid(second_boss) \
			and (second_boss as Node3D).global_position.is_equal_approx(second_expected) \
			and absf(second_expected.y - expected.y) < 0.01 \
			and Vector2(second_expected.x - expected.x, second_expected.z - expected.z).length() > 4.0,
		"the second room's boss stands on its OWN slot at the SAME floor height (%s vs %s)" % [
			str(second_expected), str(expected)])

	# --- B2. a room's horde adopts the room's boss, never a second body -----
	# This is the measured defect: the horde's wave champion spawned the boss
	# record AGAIN at (0,0,0), because an instance id has no zone record and
	# the ring fell back to the world origin.
	var horde = root.get_node_or_null("HordeEventService")
	_check(horde != null, "HordeEventService is up")
	var hid := ""
	if horde != null and iid != "":
		hid = str(horde.start_horde(iid, {
			"template_id": "rust_root_crab",
			"boss_template_id": "vault_warden",
			"boss_name": "The Vault Warden",
			"waves": 1,
			"mobs_per_wave": 1,
			"inter_wave_delay": 0.01,
		}))
		# A wave only yields to its boss when the wave is dead, so kill the
		# wave's own bodies the way a player would (the warden is never touched:
		# it is the body this gate is counting).
		var waited := 0
		while hid != "" and waited < 480:
			var st: Dictionary = horde.get_horde_status(hid)
			if str(st.get("state", "")) == "boss":
				break
			for body in es.get_all_entities():
				if body == null or not is_instance_valid(body):
					continue
				var shown := str(body.display_name) if "display_name" in body else ""
				if shown.to_lower().contains("vault warden"):
					continue
				if shown.to_lower().contains("crab") and body.has_method("take_damage"):
					if int(body.current_health) if "current_health" in body else 1 > 0:
						body.take_damage(999999, null)
			await process_frame
			waited += 1
	var horde_status: Dictionary = horde.get_horde_status(hid) if (horde != null and hid != "") else {}
	var census_horde: Array = _warden_bodies()
	_check(hid != "" and str(horde_status.get("state", "")) == "boss",
		"the room's horde reaches its boss state (horde=%s state=%s)" % [
			hid, str(horde_status.get("state", ""))])
	var room_wardens: Array = census_horde.filter(
		func(b): return str(zm.get_entity_zone_id(b)) == iid)
	_check(room_wardens.size() == 1,
		"the horde adds no second warden body to the room (got %d of %d)" % [
			room_wardens.size(), census_horde.size()])
	_check(boss != null and str(horde_status.get("boss_id", "")) == str(boss.entity_id),
		"the horde adopts the room's own boss (%s)" % str(horde_status.get("boss_id", "")))
	var horde_at_origin: Array = room_wardens.filter(
		func(b): return b.global_position.length() < ZERO_TOLERANCE_M)
	_check(horde_at_origin.is_empty(), "the horde leaves nothing at the world origin")
	if horde != null and hid != "":
		horde.stop_horde(hid, "test done")

	if iid != "":
		zm.destroy_instance(iid)
	if second != "":
		zm.destroy_instance(second)
	_finish()


func _finish() -> void:
	var zm = root.get_node_or_null("ZoneManager")
	if zm != null and zm.instance_cleared.is_connected(_on_cleared):
		zm.instance_cleared.disconnect(_on_cleared)
	print("")
	if _pass + _fail == 0:
		printerr("=== INSTANCED BOSS SINGLETON: zero checks ran ===")
		quit(2)
		return
	if _fail == 0:
		print("=== INSTANCED BOSS SINGLETON: %d/%d checks passed ===" % [_pass, _pass])
		quit(0)
	else:
		print("=== INSTANCED BOSS SINGLETON: %d passed, %d failed ===" % [_pass, _fail])
		quit(1)
