## test_boss_drop_path.gd -- a killed body leaves loot you can pick up.
##
## The vault lane measured two full dungeon runs with ZERO ground drops and
## could not tell an unlucky roll from a dead path: `loot_sunken_vault`
## authored `min_items_dropped = 0` and no currency row, so a legal roll of
## nothing was indistinguishable from `_on_died` never reaching
## `GroundLootService.create_drop`. A boss that can legally pay nothing hides
## a broken deposit behind its own silence.
##
## What this gate holds:
##   1. a kill rolls its authored table and leaves exactly ONE ground drop;
##   2. the drop's items resolve as real data and sit where the body fell;
##   3. the hero can pick it up through `try_pickup` and the bag grows;
##   4. the same death spawns no second drop (a re-read is not a re-roll);
##   5. a room's boss deposits the same way, so the two paths agree;
##   6. the vault's deposit floors at one item, so a boss is never empty.
extends SceneTree

const WORLD_ZONE: String = "zone_starter_plains"
const VAULT_ZONE: String = "zone_dungeon_sunken_vault"
## `loot_bandit` authors `min_items_dropped = 1`, so it cannot legally roll
## nothing -- that is the point of using it as the control body.
const CONTROL_TEMPLATE: String = "bandit"
const HERO_ID: String = "boss_drop_hero"


## A body with just enough surface for the pickup door: an id and a position.
class StubBody:
	extends Node3D
	var entity_id: String = ""
	var display_name: String = "DropHero"
	var entity_type: int = 0
	var health_component = null


var _checks: int = 0
var _fails: int = 0
## A run that aborts mid-way has a partial check count, so "zero checks" alone
## cannot catch it: this flag is set only when `_run` reaches its end.
var _done: bool = false


func _initialize() -> void:
	await process_frame
	await process_frame
	await _run()
	if _checks == 0 or not _done:
		print("FAIL: the run did not finish (%d checks, done=%s) -- an abort is not a pass" % [
			_checks, str(_done)])
		quit(2)
		return
	quit(0 if _fails == 0 else 1)


func _check(label: String, cond: bool, detail: String = "") -> void:
	_checks += 1
	if cond:
		print("PASS: %s -- %s" % [label, detail])
	else:
		_fails += 1
		print("FAIL: %s -- %s" % [label, detail])


func _wait(seconds: float) -> void:
	var deadline := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < deadline:
		await process_frame


func _count(bag, item_id: String) -> int:
	var total := 0
	for slot in bag._inventory:
		if slot != null and str(slot.id) == item_id:
			total += maxi(1, int(slot.current_stack))
	return total


func _run() -> void:
	var svc = root.get_node_or_null("SpawnService")
	var gls = root.get_node_or_null("GroundLootService")
	var ds = root.get_node_or_null("DataService")
	var inv_svc = root.get_node_or_null("InventoryService")
	var zm = root.get_node_or_null("ZoneManager")
	_check("the spawn door, the ground, the catalog, the bag and zones are up",
		svc != null and gls != null and ds != null and inv_svc != null and zm != null,
		"spawn=%s ground=%s data=%s inv=%s zm=%s" % [str(svc != null),
			str(gls != null), str(ds != null), str(inv_svc != null), str(zm != null)])
	if svc == null or gls == null or ds == null or inv_svc == null or zm == null:
		return
	if zm.get_zone(VAULT_ZONE) == null:
		zm.load_zones()
		await _wait(0.2)
	_check("the vault zone record is loaded (the room needs a base zone)", zm.get_zone(VAULT_ZONE) != null,
		"zone=%s" % str(zm.get_zone(VAULT_ZONE) != null))

	# ---- 1. the control body's table cannot roll nothing ----------------
	var bandit = ds.get_enemy(CONTROL_TEMPLATE)
	var table = load("res://data/loot_tables/%s.tres" % str(bandit.loot_table_id)) if bandit != null else null
	var floor: int = int(table.min_items_dropped) if table != null else -1
	_check("the control body's authored table floors at one item (so it cannot legally roll nothing)",
		bandit != null and table != null and floor >= 1,
		"template=%s table=%s min_items_dropped=%d" % [CONTROL_TEMPLATE,
			(str(table.id) if table != null else "<none>"), floor])

	# ---- 1b. the floor is a floor, not a suggestion ----------------------
	var LootTable = load("res://core/schemas/loot_table.gd")
	var closed = LootTable.new()
	closed.base_drop_chance = 0.0
	closed.min_items_dropped = 1
	closed.max_items_dropped = 1
	# `entries` is a typed Array[Dictionary]: an untyped literal is a runtime
	# assignment error, and that abort made this gate exit 0 after 3 checks --
	# the vacuous-pass shape the craft lane hit. `_done` guards it below.
	var row: Dictionary = {"item_id": "item_ancient_coin", "min_quantity": 1,
		"max_quantity": 1, "drop_rate": 0.0, "is_guaranteed": false}
	var rows: Array[Dictionary] = [row]
	closed.entries = rows
	var floor_hits := 0
	var floor_runs := 40
	for i in floor_runs:
		if (closed.roll_drop()["items"] as Array).size() >= 1:
			floor_hits += 1
	_check("a table authored at min 1 pays an item even when its chance is 0 and its row rate is 0",
		floor_hits == floor_runs, "floor paid %d/%d rolls" % [floor_hits, floor_runs])
	var open_floor = LootTable.new()
	open_floor.base_drop_chance = 0.0
	open_floor.min_items_dropped = 0
	open_floor.entries = rows
	var nought := 0
	for i in floor_runs:
		if (open_floor.roll_drop()["items"] as Array).is_empty():
			nought += 1
	_check("the same table at min 0 still pays nothing when the chance does not open",
		nought == floor_runs, "empty %d/%d rolls" % [nought, floor_runs])

	# ---- 2. a kill leaves exactly one drop where the body fell ---------
	gls.clear_all()
	var kid = StubBody.new()
	kid.entity_id = HERO_ID
	kid.name = "DropKiller"
	root.add_child(kid)
	var InvComp = load("res://core/components/inventory_component.gd")
	var bag = InvComp.new()
	bag.set_owner_id(HERO_ID)
	inv_svc.register_inventory(HERO_ID, bag)
	var at := Vector3(37.0, 2.0, 41.0)
	kid.global_position = at
	var victim = svc.spawn_enemy_direct(CONTROL_TEMPLATE, at, WORLD_ZONE)
	_check("the control body spawns in the open world", victim != null,
		"template=%s at=%s zone=%s" % [CONTROL_TEMPLATE, str(at), WORLD_ZONE])
	if victim == null:
		gls.clear_all()
		return
	await _wait(0.1)
	var before: int = gls.get_drop_count()
	victim.take_damage(999999, kid)
	await _wait(0.2)
	var after: int = gls.get_drop_count()
	_check("a kill leaves exactly one ground drop", after == before + 1,
		"drops %d -> %d" % [before, after])
	var drops: Array = gls.get_drops_in_radius(at, 6.0)
	var drop: Dictionary = drops[0] if not drops.is_empty() else {}
	var drop_items: Array = drop.get("items", [])
	var resolved := 0
	var phantom: Array = []
	for it in drop_items:
		if it != null and str(it.id) != "":
			resolved += 1
		else:
			phantom.append(it)
	var drop_currency: Dictionary = drop.get("currency", {})
	_check("the drop carries what the roll produced (items or coin) and every row resolves",
		(not drop_items.is_empty() or not drop_currency.is_empty()) and phantom.is_empty(),
		"rows=%d resolved=%d currency=%s phantom=%s" % [drop_items.size(), resolved,
			str(drop_currency), str(phantom)])
	var drop_pos: Vector3 = drop.get("position", Vector3.ZERO)
	_check("the drop sits where the body fell, not at the origin",
		drop_pos.distance_to(at) < 3.0,
		"drop=%s kill=%s dist=%.2f" % [str(drop_pos), str(at), drop_pos.distance_to(at)])

	# ---- 3. the hero can pick it up ------------------------------------
	var first_id: String = str(drop_items[0].id) if not drop_items.is_empty() else ""
	var had: int = _count(bag, first_id)
	var taken: Array = gls.try_pickup(kid, str(drop.get("id", "")))
	var now: int = _count(bag, first_id)
	_check("the pickup door lands the item in the bag", not taken.is_empty() and now > had,
		"item=%s taken=%d bag %d -> %d" % [first_id, taken.size(), had, now])

	# ---- 4. the same death is not a second roll ------------------------
	var count_now: int = gls.get_drop_count()
	await _wait(0.35)
	_check("a consumed death never re-spawns its drop",
		gls.get_drop_count() == 0 and count_now <= 1,
		"drops right after pickup %d -> %d" % [count_now, gls.get_drop_count()])

	# ---- 5. a room's boss deposits the same way ------------------------
	gls.clear_all()
	var room: String = str(zm.create_instance(VAULT_ZONE, "boss_drop_owner"))
	var boss = svc.get_instance_boss(room) if room != "" else null
	if boss == null and room != "":
		boss = svc.spawn_instance_boss(room, zm.get_zone(VAULT_ZONE), svc.world_boss_spec_for_zone(VAULT_ZONE))
	_check("the vault arms its own warden", boss != null,
		"room=%s boss=%s" % [room, (str(boss.display_name) if boss != null else "<none>")])
	if boss != null:
		# The boss is an Enemy body now: its death chain frees the node, so
		# where it stood has to be read BEFORE the blow lands.
		var boss_pos: Vector3 = boss.global_position
		var room_before: int = gls.get_drop_count()
		boss.take_damage(999999, kid)
		await _wait(0.3)
		var room_after: int = gls.get_drop_count()
		_check("the room's boss also deposits exactly one drop", room_after == room_before + 1,
			"drops %d -> %d room=%s" % [room_before, room_after, room])
		var vdrops: Array = gls.get_drops_in_radius(boss_pos, 8.0)
		_check("the vault deposit floors at one item (a boss is never empty)",
			not vdrops.is_empty() and not (vdrops[0].get("items", []) as Array).is_empty(),
			"rows=%d" % ((vdrops[0].get("items", []) as Array).size() if not vdrops.is_empty() else 0))

	# ---- 6. the kill credit rides the drop -----------------------------
	var rules = root.get_node_or_null("LootRulesService")
	var opts: Dictionary = {}
	if rules != null and rules.has_method("build_enemy_drop_options"):
		opts = rules.build_enemy_drop_options(HERO_ID, {"source": "enemy"})
	_check("the drop options carry the credited player (party rules can route it)",
		str(opts.get("credit_player_id", "")) == HERO_ID,
		"credit='%s'" % str(opts.get("credit_player_id", "")))

	gls.clear_all()
	if room != "":
		zm.destroy_instance(room)
	kid.queue_free()
	_done = true
