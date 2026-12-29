## test_loot_floors.gd - a boss you can kill for nothing is a lie.
##
## Three separate defects hid behind one symptom (a Saint kill with no ground
## drop):
##
##   1. `clockwork_saint` (raid boss) and `mossbound_herald` authored only a
##      table with `min_items_dropped = 0` and a 5 percent opening chance, so
##      95 percent of kills legitimately deposited nothing.
##   2. `secondary_loot_table_id` is authored on 30 templates, and only
##      `EnemyData.roll_loot()` read it -- a function no live death path calls.
##      So every second table in the game paid nothing, `void_lord`'s included.
##   3. Nothing anywhere stated the law, so a new boss could ship the same lie
##      and every test would stay green.
##
## The law this gate enforces: a boss's reachable tables must FLOOR at one
## thing. The floor is `LootTable.guaranteed_floor()` -- the rolled table's
## `min_items_dropped` plus its guaranteed rows (items and currency) -- summed
## over the primary and the secondary seam, which is why the sweep reads the
## schema's own answer instead of re-deriving one here.
##
## Fails-first: drop the Saint's `secondary_loot_table_id` back out of data and
## the sweep reds naming `enemy_clockwork_saint`; the same happens to every
## other boss before its table was floored.
extends SceneTree

## A body the drop seam can read: the template fields `LootDrop` asks for, and
## a 3D position so the deposit lands somewhere real.
class StubBody:
	extends Node3D
	var loot_table_id: String = ""
	var enemy_data = null
	var level: int = 1
	var is_boss: bool = false
	var display_name: String = "Loot Floor Stub"

const LootTableResolver = preload("res://core/schemas/loot_table_resolver.gd")
const LootTableSchema = preload("res://core/schemas/loot_table.gd")
const LOOT_DROP_PATH := "res://core/combat/loot_drop.gd"

const ENEMY_DIR := "res://data/enemies"
const TABLE_DIR := "res://data/loot_tables"
const SAINT_TEMPLATE := "enemy_clockwork_saint"
const HERALD_TEMPLATE := "enemy_mossbound_herald"
const VOID_LORD_TEMPLATE := "enemy_void_lord"
const ORE_TABLE := "loot_elite_ore"
const SAINT_TABLE := "loot_skill_books"
const ROLLS := 8

var _pass: int = 0
var _fail: int = 0
var _done: bool = false


func _initialize() -> void:
	call_deferred("_run")


func _check(cond: bool, label: String, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("PASS  ", label, (" -- " + detail) if detail != "" else "")
	else:
		_fail += 1
		printerr("FAIL  ", label, (" -- " + detail) if detail != "" else "")


func _svc(service_name: String) -> Node:
	return root.get_node_or_null(service_name)


func _finish() -> void:
	if _done:
		return
	_done = true
	var receipts = load("res://tests/support/test_receipts.gd")
	receipts.finish(_pass, _fail, "test_loot_floors")


# --- the law ---------------------------------------------------------------

## The floor of one table by bare id. -1 means the id does not resolve, which
## is also a defect a boss template must not carry.
func _floor_of_id(table_id: String) -> int:
	if table_id.is_empty():
		return 0
	var table = LootTableResolver.load_table(table_id)
	if table == null or not table.has_method("guaranteed_floor"):
		return -1
	return int(table.guaranteed_floor())


## Every boss template on disk, with the floor its own tables compute. Records
## are plain dictionaries so the negative control can inject a fixture without
## pretending to be a resource.
func _boss_records() -> Array:
	var records: Array = []
	var dir := DirAccess.open(ENEMY_DIR)
	if dir == null:
		return records
	dir.list_dir_begin()
	var file := dir.get_next()
	while file != "":
		if file.ends_with(".tres"):
			var template = load(ENEMY_DIR + "/" + file)
			if template != null and "is_boss_type" in template and bool(template.is_boss_type()):
				var primary := str(template.loot_table_id)
				var secondary := str(template.secondary_loot_table_id)
				records.append({
					"id": file.get_basename(),
					"primary": primary,
					"secondary": secondary,
					"floor": _floor_of_id(primary) + _floor_of_id(secondary),
					"detail": "%s(%d) + %s(%d)" % [
						primary, _floor_of_id(primary),
						(secondary if not secondary.is_empty() else "-"), _floor_of_id(secondary),
					],
				})
		file = dir.get_next()
	dir.list_dir_end()
	return records


## The sweep. Names every record whose tables cannot guarantee anything -- the
## one function the negative control and the real catalog both go through.
func _unfloored(records: Array) -> Array[String]:
	var offenders: Array[String] = []
	for record in records:
		if int(record.get("floor", 0)) < 1:
			offenders.append("%s [%s]" % [str(record.get("id", "?")), str(record.get("detail", ""))])
	return offenders


# --- the live seam ---------------------------------------------------------

## One loot row in the schema's own shape. Typed by the caller: `entries` is
## `Array[Dictionary]` on the resource, so a bare literal assignment is refused.
func _row(item_id: String, drop_rate: float, guaranteed: bool) -> Dictionary:
	return {
		"item_id": item_id,
		"min_quantity": 1,
		"max_quantity": 1,
		"drop_rate": drop_rate,
		"rarity_weight": 1.0,
		"is_guaranteed": guaranteed,
		"conditions": [],
	}

func _stub(template_id: String, boss: bool) -> StubBody:
	var body := StubBody.new()
	var template = load(ENEMY_DIR + "/" + template_id + ".tres")
	body.enemy_data = template
	body.loot_table_id = str(template.loot_table_id) if template != null else ""
	body.level = int(template.level) if template != null else 1
	body.is_boss = boss
	body.display_name = str(template.display_name) if template != null else template_id
	body.position = Vector3(0.0, 1.0, 0.0)
	root.add_child(body)
	return body


## Roll the REAL drop seam and read what actually landed on the ground.
func _drop_ids_of(table_items: Array) -> Array[String]:
	var ids: Array[String] = []
	for item in table_items:
		ids.append(str(item.get("item_id", "")))
	return ids


func _run() -> void:
	# Loaded, not preloaded: the drop seam logs through an autoload, so a
	# preload compiles it before the tree has one and the script arrives dead
	# (a GDScript with no statics). Runtime load resolves the autoload first.
	var LootDrop = load(LOOT_DROP_PATH)
	_check(LootDrop != null and LootDrop.has_method("roll_and_drop"),
		"the drop seam loads and answers on its own rail")
	var gls = _svc("GroundLootService")
	var ds = _svc("DataService")
	_check(gls != null, "GroundLootService is up (the deposit seam exists)")
	_check(ds != null, "DataService is up (the item catalog exists)")

	var records := _boss_records()
	# Six: three BOSS/WORLD_BOSS templates plus three more the sweep sees; a
	# CHAMPION (bloomwrought_warden authors `enemy_type = 2`, `is_boss = false`)
	# is deliberately NOT a boss, and the next leg pins that boundary so the
	# sweep cannot quietly grow to cover chaff.
	_check(records.size() >= 6, "every boss template on disk is swept", "%d bosses" % records.size())
	var champion = load(ENEMY_DIR + "/enemy_bloomwrought_warden.tres")
	_check(champion != null and not bool(champion.is_boss_type()),
		"a champion is not swept as a boss (the boundary is the schema's own)")
	for record in records:
		print("    boss ", record["id"], "  floor=", record["floor"], "  ", record["detail"])
	var offenders := _unfloored(records)
	_check(offenders.is_empty(), "every boss's reachable tables floor at one thing", str(offenders))

	var saint = load(ENEMY_DIR + "/" + SAINT_TEMPLATE + ".tres")
	var herald = load(ENEMY_DIR + "/" + HERALD_TEMPLATE + ".tres")
	var void_lord = load(ENEMY_DIR + "/" + VOID_LORD_TEMPLATE + ".tres")
	_check(saint != null and herald != null and void_lord != null,
		"the three bosses that used to floor at zero resolve")
	if saint != null and herald != null and void_lord != null:
		_check(str(saint.secondary_loot_table_id) == ORE_TABLE,
			"the Saint authors the ore seam", str(saint.secondary_loot_table_id))
		_check(str(herald.secondary_loot_table_id) == ORE_TABLE,
			"the Herald authors the ore seam", str(herald.secondary_loot_table_id))
		_check(str(void_lord.secondary_loot_table_id) == ORE_TABLE,
			"the Void Lord's authored seam is reachable", str(void_lord.secondary_loot_table_id))
		_check(_floor_of_id(SAINT_TABLE) == 0,
			"the skill-book table itself stays rare (its floor is 0, it is not inflated)",
			"floor=%d" % _floor_of_id(SAINT_TABLE))

	# The Saint through the real path: the floor is a property of the ROLL, not
	# of a lucky seed, so every one of ROLLS kills must deposit something.
	var ore_table = LootTableResolver.load_table(ORE_TABLE)
	var ore_rows: Array = []
	if ore_table != null:
		for ore_id in ore_table.get_all_possible_items():
			ore_rows.append({"item_id": ore_id})
	var ore_items := _drop_ids_of(ore_rows)
	var saint_body := _stub(SAINT_TEMPLATE, true)
	var empty := 0
	var seam_hits := 0
	var becomes := 0
	for i in range(ROLLS):
		var before: int = gls.get_drop_count() if gls != null else 0
		var out: Dictionary = LootDrop.roll_and_drop(saint_body, "loot_floor_killer")
		var drop: Dictionary = gls.get_drop(str(out.get("drop_id", ""))) if gls != null else {}
		if int(out.get("items", 0)) < 1 or str(out.get("drop_id", "")).is_empty() or drop.is_empty():
			empty += 1
		if gls != null and gls.get_drop_count() <= before:
			becomes += 1
		# `create_drop` resolves each landed entry into an Item resource, so the
		# item's own id is the field (a Dictionary read here panics on a Resource).
		for item in drop.get("items", []):
			if item != null and "id" in item and ore_items.has(str(item.id)):
				seam_hits += 1
				break
	_check(empty == 0, "a Saint kill deposits on every roll", "%d/%d empty" % [empty, ROLLS])
	_check(becomes == 0, "every one of those rolls created a ground drop", "%d missed" % becomes)
	_check(seam_hits == ROLLS, "the secondary seam is what pays (an ore item in every roll)",
		"%d/%d carried ore" % [seam_hits, ROLLS])

	# The Void Lord's seam was authored two rounds ago and paid nothing until
	# the seam was rolled; prove the same rail on a template nobody edited.
	var void_body := _stub(VOID_LORD_TEMPLATE, true)
	var void_empty := 0
	for i in range(ROLLS):
		var out: Dictionary = LootDrop.roll_and_drop(void_body, "loot_floor_killer")
		if int(out.get("items", 0)) < 1:
			void_empty += 1
	_check(void_empty == 0, "the Void Lord's long-authored seam now pays too",
		"%d/%d empty" % [void_empty, ROLLS])

	# An empty NON-boss roll stays an ordinary answer, not a data bug: the same
	# seam must not start crying boss over a wolf that rolled nothing.
	var wolf = load(ENEMY_DIR + "/enemy_wolf.tres")
	if wolf != null:
		var quiet_table = LootTableSchema.new()
		quiet_table.min_items_dropped = 0
		quiet_table.base_drop_chance = 0.0
		var quiet_rows: Array[Dictionary] = [_row("res_ore_silver", 0.0, false)]
		quiet_table.entries = quiet_rows
		var quiet_roll: Dictionary = quiet_table.roll_drop(null, 1.0)
		_check(quiet_roll.get("items", []).is_empty() and int(quiet_table.guaranteed_floor()) == 0,
			"a floor-0 table can still roll nothing (floor 0 means exactly that)")

	# Negative control: the sweep must name a boss whose tables floor at zero.
	# The fixture is the schema's own shape, so this leg fails if `grader` ever
	# quietly starts counting something else.
	var fixture := LootTableSchema.new()
	fixture.id = "fixture_zero_floor"
	fixture.min_items_dropped = 0
	var fixture_rows: Array[Dictionary] = [_row("res_ore_silver", 0.5, false)]
	fixture.entries = fixture_rows
	fixture.currency_drops = []
	var control := [{"id": "fixture_boss", "primary": fixture.id, "secondary": "",
		"floor": int(fixture.guaranteed_floor()), "detail": "fixture(0)"}]
	var named := _unfloored(control)
	_check(named.size() == 1 and str(named[0]).begins_with("fixture_boss"),
		"the sweep names a boss whose tables floor at zero", str(named))

	# Data hygiene next door to the same lie: an entry naming an item or a
	# currency the catalog cannot resolve pays a phantom (GroundLootService
	# silently drops it). Book ids are exempt: they are expanded at runtime.
	var phantom: Array[String] = []
	var tables := 0
	var ids := DirAccess.open(TABLE_DIR)
	if ids != null and ds != null:
		ids.list_dir_begin()
		var table_file := ids.get_next()
		while table_file != "":
			if table_file.ends_with(".tres"):
				var table = load(TABLE_DIR + "/" + table_file)
				if table != null and table is LootTableSchema:
					tables += 1
					for entry in table.entries:
						var iid := str(entry.get("item_id", ""))
						if not iid.is_empty() and ds.get_item(iid) == null:
							phantom.append("%s: %s" % [table_file, iid])
					var cid := str(table.currency_id)
					if not table.currency_drops.is_empty() and cid.is_empty():
						phantom.append("%s: currency_drops with no table currency_id" % table_file)
					if not cid.is_empty() and ds.get_currency(cid) == null:
						phantom.append("%s: currency %s" % [table_file, cid])
			table_file = ids.get_next()
		ids.list_dir_end()
	_check(tables >= 20, "every loot table on disk is read", "%d tables" % tables)
	_check(phantom.is_empty(), "no loot entry names an item or currency the catalog cannot resolve",
		str(phantom))

	if saint_body != null:
		saint_body.queue_free()
	if void_body != null:
		void_body.queue_free()
	_finish()
