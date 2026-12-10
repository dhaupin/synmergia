## test_instance_completion.gd - a cleared room stops paying, and says so.
##
## The measured defect: ZoneManager had create/destroy and nothing else, so two
## rooms of the same dungeon could stand for the same owner at once and each
## boss death paid its reward, and a room whose boss was dead looked live to
## every reader (`get_instance` still returned the record).
##
## Two halves of the law, both driven through the REAL doors:
##   ZoneManager.mark_instance_cleared  -- the room is done, once, on record
##   SpawnService.instance_boss_refusal -- a cleared room does not re-arm
## and create_instance refuses a second room for the same (owner, base zone)
## BEFORE it spends a QoS token, so a refusal is the law's, not the limiter's.
##
## Scope: the clear lives with the room. Destroying a cleared room frees the
## owner and a deliberate rerun may mint a fresh one -- there is no lockout
## table here, because a lockout duration is a design decision, not a defect
## fix. `instance_cleared` is emitted once per room, ever.
extends SceneTree

const ZONE: String = "zone_dungeon_forest_depths"
const OWNER: String = "slice_instance_owner"
const OTHER_OWNER: String = "slice_instance_owner_other"
const KILLER_ID: String = "slice_instance_killer"
## Instance creation is rate limited per owner (one token per 20 s), so each
## room this gate mints uses its own owner: a reused id would be refused by the
## LIMITER and the laws under test would never speak.
const RERUN_OWNER: String = "slice_instance_owner_rerun"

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
## outlives this SceneTree, and a lambda connected to it is the crash pattern
## two rounds of tests have already paid for.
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
	var zone = ds.get_zone(ZONE)
	var spec: Dictionary = svc.world_boss_spec_for_zone(ZONE)
	_check(zone != null and not spec.is_empty(),
		"the depths zone and its boss record are authored")
	# ZoneManager registers zones from its persisted store, which a --script
	# boot does not have; the live game has the base zone registered because the
	# party travelled there. Register the authored record the same way
	# test_instance_boss does, or create_instance refuses for the wrong reason.
	var record: Resource = load("res://data/zones/%s.tres" % ZONE)
	zm.register_zone(record)
	if not zm.instance_cleared.is_connected(_on_cleared):
		zm.instance_cleared.connect(_on_cleared)

	# --- A. one live room per (owner, base zone) ----------------------------
	var iid: String = zm.create_instance(ZONE, OWNER)
	_check(iid != "", "the owner gets a depths room (%s)" % iid)
	var split: String = zm.instance_refusal(ZONE, OWNER)
	_check(split != "" and split.contains(iid),
		"a second room is refused BY NAME, naming the live one: '%s'" % split)
	var second: String = zm.create_instance(ZONE, OWNER)
	_check(second == "" and zm.find_instance(ZONE, OWNER) == iid,
		"creating it anyway returns no id and leaves exactly one room (got '%s')" % second)
	_check(zm.instance_refusal(ZONE, OTHER_OWNER) == "",
		"another owner is not blocked by this one's room")
	await process_frame
	await process_frame
	var boss = svc.get_instance_boss(iid)
	_check(boss != null and not zm.is_instance_cleared(iid),
		"the room starts live, with its boss standing")

	# --- B. the boss's death is the ONE clear ------------------------------
	if boss != null:
		var killer = load("res://core/entities/entity.gd").new()
		killer.entity_id = KILLER_ID
		boss.take_damage(999999999, killer)
	await process_frame
	await process_frame
	var rec: Dictionary = zm.get_instance(iid)
	_check(_cleared.size() == 1 and str(_cleared[0]) == iid,
		"one boss death emits instance_cleared exactly once (%d)" % _cleared.size())
	_check(bool(rec.get("cleared", false)) and zm.is_instance_cleared(iid),
		"and the room reports cleared through the one door")
	_check(str(rec.get("cleared_by", "")) == KILLER_ID,
		"naming the hand that cleared it ('%s')" % str(rec.get("cleared_by", "")))
	_check(int(rec.get("cleared_at", 0)) > 0, "with the moment it cleared")

	# --- C. a cleared room does not re-arm, and the clear does not repeat --
	var rearm: String = svc.instance_boss_refusal(iid)
	_check(rearm != "" and rearm.contains("cleared"),
		"re-arming the room's boss refuses BY NAME: '%s'" % rearm)
	var again = svc.spawn_instance_boss(iid, zone, spec)
	_check(again == null and svc.get_instance_boss(iid) == null,
		"the spawn door refuses too, so nothing can pay twice in this room")
	_check(not zm.mark_instance_cleared(iid, "someone_else"),
		"a second clear is refused by the record")
	_check(_cleared.size() == 1
			and str(zm.get_instance(iid).get("cleared_by", "")) == KILLER_ID,
		"and the first hand keeps both the record and the single emit")

	# --- D. destroying frees the owner; a rerun is a deliberate new room ---
	_check(zm.destroy_instance(iid), "the room tears down")
	_check(zm.get_instance(iid).is_empty() and not zm.is_instance_cleared(iid),
		"and its cleared record goes with it (the clear is session-scoped)")
	_check(zm.instance_refusal(ZONE, OWNER) == "",
		"the owner's slot is free again")
	var rerun: String = zm.create_instance(ZONE, RERUN_OWNER)
	_check(rerun != "", "so a deliberate rerun may mint a fresh room (%s)" % rerun)
	if rerun != "":
		await process_frame
		await process_frame
		_check(not zm.is_instance_cleared(rerun) and svc.get_instance_boss(rerun) != null,
			"and the fresh room is live, with its own boss")
		zm.destroy_instance(rerun)

	# --- E. the system path stays open -------------------------------------
	var sys_room: String = zm.create_instance(ZONE)
	_check(sys_room != "",
		"a room with no owner is never blocked by the split law (%s)" % sys_room)
	if sys_room != "":
		zm.destroy_instance(sys_room)

	_finish()


func _finish() -> void:
	var zm = root.get_node_or_null("ZoneManager")
	if zm != null and zm.instance_cleared.is_connected(_on_cleared):
		zm.instance_cleared.disconnect(_on_cleared)
	print("---")
	if _fail == 0:
		print("PASS: instance completion (%d checks)" % _pass)
	else:
		printerr("FAIL: %d of %d checks failed" % [_fail, _pass + _fail])
	quit(1 if _fail > 0 else 0)
