## test_boss_body.gd - a boss is the SAME BODY an enemy is.
##
## `SpawnService.spawn_boss` used to build a bare `Entity`, which meant every
## shared behaviour had to be bolted on one at a time: kill rewards by one
## hook, the authored deposit roll by a second, no AI, no aggro table, no
## combat component stack, no model. The vault round measured the cost -- two
## boss kills dropped nothing and the hook that was supposed to pay was a
## duplicate waiting to happen.
##
## This gate drives the REAL spawn path (`ZoneManager.create_instance` ->
## `SpawnService.spawn_instance_boss` -> `spawn_boss`) and asserts the body
## shape, the authored numbers, and that one death pays exactly once: one
## `kill_rewarded`, one ground drop, one clear with the killer's hand, and the
## node freed by the shared death chain rather than lingering.
##
## The VAULT warden is the subject on purpose: its deposit floors at one item
## (`loot_sunken_vault`), so "a boss deposits" is a property the table cannot
## legally skip. The depths Saint still authors `loot_skill_books` with no
## floor, and a roll against it can be legitimately empty.
##
## The non-boss control matters as much as the boss legs: if turning a boss
## into an Enemy had introduced a second roll or a second award, an ordinary
## enemy would show it too.
extends SceneTree

## KillRewards resolves credit through PlayerManager/inventory, so a bare
## unattached Entity is not a killer -- it is a name with nothing behind it.
class KillerBody:
	extends Node3D
	var entity_id: String = ""
	var display_name: String = "Boss Body Killer"
	var entity_type: int = 0
	var health_component = null

const ZONE: String = "zone_dungeon_sunken_vault"
const BOSS_TEMPLATE: String = "vault_warden"
const KILLER_ID: String = "boss_body_killer"
const CONTROL_TEMPLATE: String = "bandit"

var _pass: int = 0
var _fail: int = 0
var _done: bool = false
var _rewards: Array = []
var _deaths: Array = []


func _initialize() -> void:
	call_deferred("_run")


func _check(cond: bool, label: String, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("PASS  ", label, (" -- " + detail) if detail != "" else "")
	else:
		_fail += 1
		printerr("FAIL  ", label, (" -- " + detail) if detail != "" else "")


func _on_kill_rewarded(entity, killer, rewards: Dictionary) -> void:
	_rewards.append({
		"entity": (str(entity.entity_id) if entity != null and is_instance_valid(entity) else ""),
		"display": (str(entity.display_name) if entity != null and is_instance_valid(entity) else ""),
		"killer": (str(killer.entity_id) if killer != null and is_instance_valid(killer) else ""),
		"xp": int(rewards.get("xp", 0)),
		"gold": int(rewards.get("gold", 0)),
	})


func _on_entity_died(entity, killer, _metadata) -> void:
	_deaths.append({
		"display": (str(entity.display_name) if entity != null and is_instance_valid(entity) else ""),
		"killer": (str(killer.entity_id) if killer != null and is_instance_valid(killer) else ""),
	})


func _run() -> void:
	await process_frame
	var svc = root.get_node_or_null("SpawnService")
	var zm = root.get_node_or_null("ZoneManager")
	var ds = root.get_node_or_null("DataService")
	var hub = root.get_node_or_null("EventHub")
	var gls = root.get_node_or_null("GroundLootService")
	_check(svc != null and zm != null and ds != null and hub != null and gls != null,
		"the spawn, zone, data, event and ground-loot services are up",
		"%s %s %s %s %s" % [svc != null, zm != null, ds != null, hub != null, gls != null])
	if svc == null or zm == null or ds == null or hub == null or gls == null:
		_finish()
		return

	hub.kill_rewarded.connect(_on_kill_rewarded)
	hub.entity_died.connect(_on_entity_died)

	# The zone must be loaded before create_instance can name it (a bare
	# SceneTree boots services but not the zone catalog order the globe uses).
	if zm.has_method("load_zones"):
		zm.load_zones()
	await process_frame

	# --- A. the body shape ------------------------------------------------
	var boss_data = ds.get_enemy(BOSS_TEMPLATE)
	_check(boss_data != null, "the boss template '%s' resolves" % BOSS_TEMPLATE)
	var iid: String = str(zm.create_instance(ZONE, "boss_body_owner"))
	await process_frame
	await process_frame
	var boss = svc.get_instance_boss(iid) if iid != "" else null
	_check(boss != null, "the room armed its boss", "room=%s" % iid)
	if boss == null:
		_finish()
		return

	# Compared by script path, not `is Enemy`: a global class_name in a
	# --script receipt can pull a compile dependency the runner does not need,
	# and the path is the exact claim anyway.
	var boss_script: String = str(boss.get_script().resource_path)
	_check(boss_script == "res://entities/enemy.gd",
		"the boss is the shared Enemy body, not a bare Entity",
		"script=%s" % boss_script.get_file())
	_check(boss.enemy_data == boss_data, "it carries its template on the node")
	_check(boss.entity_type == Entity.EntityType.ENEMY, "it is an ENEMY body")
	_check(int(boss.level) == int(boss_data.level),
		"its level is the authored one", "%d" % int(boss.level))
	_check(int(boss.max_health) == int(boss_data.health),
		"its pool is the authored health, not scaled by its own level again",
		"%d (authored %d)" % [int(boss.max_health), int(boss_data.health)])
	_check(boss.health_component != null and boss.health_component.max_health == int(boss_data.health),
		"the health component binds the same pool",
		"%s" % (str(boss.health_component.max_health) if boss.health_component != null else "<null>"))
	_check(boss.aggro_component != null,
		"it has an aggro table (a bare Entity could never hold threat)")
	_check(boss.get("_ai") != null,
		"it has the shared AI brain attached",
		"%s" % str(boss.get("_ai").get_class() if boss.get("_ai") != null else "<null>"))

	# A BOSS HOLDS ITS POST. It became a real Enemy this round, so it inherited
	# patrol -- and drifted 0.35 m off the room's asserted floor between spawn
	# and read. The seat is a claim the game makes, so the brain must not wander
	# it; aggro still starts the chase. A normal body keeps its patrol ring.
	var ai = boss.get("_ai")
	_check(is_equal_approx(float(ai.patrol_speed), 0.0),
		"the armed boss holds its post (patrol_speed 0)", "%.2f" % float(ai.patrol_speed))
	var held_from: Vector3 = boss.global_position
	await _wait(0.6)
	_check(boss.global_position.is_equal_approx(held_from),
		"the boss does not wander off its seat while idle",
		"moved %.3f m in 600 ms" % held_from.distance_to(boss.global_position))

	# --- B. one death pays once ------------------------------------------
	var boss_pos: Vector3 = boss.global_position
	var drops_before: int = gls.get_drop_count()
	var xp_before: int = int(boss.experience) if "experience" in boss else 0
	var inv_svc = root.get_node_or_null("InventoryService")
	var killer = KillerBody.new()
	killer.entity_id = KILLER_ID
	killer.name = "BossBodyKiller"
	killer.global_position = boss_pos
	root.add_child(killer)
	if inv_svc != null:
		var InvComp = load("res://core/components/inventory_component.gd")
		var bag = InvComp.new()
		bag.set_owner_id(KILLER_ID)
		inv_svc.register_inventory(KILLER_ID, bag)
	_check(not boss.is_queued_for_deletion(), "the boss is alive before the blow")

	boss.take_damage(999999999, killer)
	await _wait(0.4)

	var clear_rec: Dictionary = zm.get_instance(iid)
	_check(zm.is_instance_cleared(iid) and str(clear_rec.get("cleared_by", "")) == KILLER_ID,
		"one blow clears the room and names the hand that dealt it",
		"cleared=%s by='%s'" % [str(zm.is_instance_cleared(iid)), str(clear_rec.get("cleared_by", ""))])
	_check(_rewards.size() == 1,
		"exactly ONE kill reward for the boss (no double pay)",
		"rewards=%s" % str(_rewards))
	_check(_rewards.size() == 1 and str(_rewards[0].get("killer", "")) == KILLER_ID,
		"and the reward credits the killer", "killer='%s'" % (str(_rewards[0].get("killer", "")) if _rewards.size() == 1 else "<none>"))
	var drops_after: int = gls.get_drop_count()
	_check(drops_after == drops_before + 1,
		"exactly ONE ground drop for the boss",
		"drops %d -> %d" % [drops_before, drops_after])
	var near: Array = gls.get_drops_in_radius(boss_pos, 8.0)
	_check(not near.is_empty() and not (near[0].get("items", []) as Array).is_empty(),
		"the drop landed where the boss stood and floors at one item",
		"rows=%d" % ((near[0].get("items", []) as Array).size() if not near.is_empty() else 0))
	_check(_deaths.size() == 1 and str(_deaths[0].get("display", "")) == str(boss_data.display_name),
		"one entity_died for the boss", "deaths=%s" % str(_deaths))
	_check(not is_instance_valid(boss),
		"the shared death chain freed the node (a boss is not a lingering stub)")
	_check(xp_before == 0, "the boss body itself carries no XP pool of its own",
		"%d" % xp_before)

	# --- C. the control: an ordinary enemy pays once too ------------------
	var drops_before_control: int = gls.get_drop_count()
	_rewards.clear()
	_deaths.clear()
	var mob = svc.spawn_enemy_direct(CONTROL_TEMPLATE, Vector3(30, 0, 30), "zone_starter_plains", 0, -1, false)
	_check(mob != null, "the control enemy spawned through the direct door")
	if mob != null:
		var mob_killer = KillerBody.new()
		mob_killer.entity_id = KILLER_ID
		mob_killer.name = "BossBodyMobKiller"
		mob_killer.global_position = Vector3(30, 0, 30)
		root.add_child(mob_killer)
		mob.take_damage(999999, mob_killer)
		await _wait(0.3)
		_check(_rewards.size() == 1, "an ordinary enemy still pays exactly once",
			"rewards=%s" % str(_rewards))
		_check(gls.get_drop_count() == drops_before_control + 1,
			"and drops exactly once", "drops %d -> %d" % [drops_before_control, gls.get_drop_count()])
		if is_instance_valid(mob_killer):
			mob_killer.queue_free()

	gls.clear_all()
	if iid != "":
		zm.destroy_instance(iid)
	if is_instance_valid(killer):
		killer.queue_free()
	_done = true
	_finish()


func _wait(seconds: float) -> void:
	var deadline := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < deadline:
		await process_frame


func _finish() -> void:
	if root.get_node_or_null("EventHub") != null:
		var hub = root.get_node_or_null("EventHub")
		if hub.kill_rewarded.is_connected(_on_kill_rewarded):
			hub.kill_rewarded.disconnect(_on_kill_rewarded)
		if hub.entity_died.is_connected(_on_entity_died):
			hub.entity_died.disconnect(_on_entity_died)
	print("")
	if _pass + _fail == 0 or not _done:
		printerr("VACUOUS: the run did not finish (%d checks, done=%s) -- an abort is not a pass" % [
			_pass + _fail, str(_done)])
		quit(2)
		return
	print("--- BOSS BODY: %d passed, %d failed ---" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
