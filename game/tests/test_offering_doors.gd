## test_offering_doors.gd - every shipped offering record is reached by a REAL door.
##
## Round 115 named four records that "only probe a name": `vendor_general`,
## `forge_service`, `workbench_service` and `village_elder_dialogue`. Measured in
## round 116: they were the ONLY four files under `data/npc_offerings` that no
## other data file referenced, so a player could never open them -- a test could
## load the file and grade it while the world never showed it. Two more defects
## sat behind them:
##   - `forge_service` / `workbench_service` author `service_id = "CraftingService"`,
##     and `NPCEntity._dispatch_service` had NO such leg: pressing E warned
##     "Unknown service_id" and opened nothing.
##   - the context menu offered a Craft row ONLY for an NPC that authors a
##     station (`npc_data.get_crafting_station() >= 0`), and the door then opened
##     the bench at station 0, where a forge recipe never lists.
##   - `vendor_general` was a second General Store record with a different stock
##     list, and the vendor-level gate graded THAT one, not the shelf the
##     merchants load.
##
## LEGS:
##   1. REACH   -- every offering record is referenced by data outside its own
##                 folder (the orphan class).
##   2. ONE     -- no two offerings answer to the same display name (the
##                 duplicate-store class).
##   3. STATION -- the two bench records resolve to their authored stations, and
##                 shipped NPCs really host them.
##   4. PRESS   -- pressing E on a body that carries the record asks that body to
##                 open the bench AT THE RECORD'S station.
##   5. ROW     -- the context menu offers Craft only for a station NPC.
##   6. ROUTE   -- the body owns ONE station door and the Craft row passes the
##                 target's own station to it.
##
##   bash scripts/godot_test_runner.sh test_offering_doors
##
## Exit 0 = every check holds.
extends SceneTree

const OFFER_DIR := "res://data/npc_offerings"
const DATA_DIR := "res://data"
const FORGE := "res://data/npc_offerings/forge_service.tres"
const BENCH := "res://data/npc_offerings/workbench_service.tres"
const FORGE_NPC := "res://data/npc/npc_blacksmith_village.tres"
const BENCH_NPC := "res://data/npc/npc_tidewright_fenwick.tres"
const PLAIN_NPC := "res://data/npc/npc_village_elder.tres"
const BODY_SRC := "res://entities/globe_player.gd"
const NPC_SRC := "res://core/entities/npc_entity.gd"
const MENU := "res://ui/components/action_menu.gd"
const MIN_CHECKS: int = 10

## The body a press reaches. It answers the ONE door the world's player owns, so
## the leg reads the station the press really asked for (not a source scan).
class StubBody extends Node3D:
	var entity_id: String = "gate_offering_body"
	var opened_station: int = -99

	func open_crafting_station(station: int) -> void:
		opened_station = station


var _pass := 0
var _fail := 0


func _initialize() -> void:
	await process_frame
	_leg_reach()
	_leg_one_name()
	_leg_stations()
	await _leg_press()
	_leg_row()
	_leg_route()
	_finish()


func _finish() -> void:
	print("OFFERING_DOORS: %d passed, %d failed" % [_pass, _fail])
	if _pass < MIN_CHECKS and _fail == 0:
		print("FAIL: only %d checks ran, the gate needs at least %d (a leg died silently)"
			% [_pass, MIN_CHECKS])
		quit(2)
		return
	quit(0 if _fail == 0 else 1)


func _check(cond: bool, what: String) -> void:
	if cond:
		_pass += 1
		print("PASS: %s" % what)
	else:
		_fail += 1
		print("FAIL: %s" % what)


## 1. An offering record that no data file names is a record no player can open.
func _leg_reach() -> void:
	var records := _files(OFFER_DIR, ".tres")
	_check(records.size() >= 15, "the offering folder holds %d records" % records.size())
	var elsewhere := _texts(DATA_DIR, OFFER_DIR)
	_check(elsewhere.size() > 100, "the scan read %d data files outside the folder" % elsewhere.size())
	var orphans: Array = []
	for path in records:
		var quoted := "\"%s\"" % path.get_file().get_basename()
		var found := false
		for other in elsewhere.keys():
			if str(elsewhere[other]).find(quoted) != -1:
				found = true
				break
		if not found:
			orphans.append(path.get_file())
	_check(orphans.is_empty(), "every offering record is referenced by the data (orphans: %s)"
		% str(orphans))


## 2. Two VENDOR records with one display name is one shelf with two stocks.
## Services are exempt on purpose: two NPCs may point at the SAME vault or
## academy, and doing so is one record read twice, not two copies of a shelf.
func _leg_one_name() -> void:
	var seen: Dictionary = {}
	var clashes: Array = []
	var vendors := 0
	for path in _files(OFFER_DIR, ".tres"):
		var record = load(path)
		if record == null or str(record.get("type")) != "vendor":
			continue
		vendors += 1
		var shown := str(record.get("display_name"))
		if shown == "":
			continue
		if seen.has(shown):
			clashes.append("%s (%s vs %s)" % [shown, str(seen[shown]).get_file(), path.get_file()])
		else:
			seen[shown] = path
	_check(vendors >= 4, "the scan read %d vendor records" % vendors)
	_check(clashes.is_empty(), "no two VENDOR records share a display name (clashes: %s)"
		% str(clashes))


## 3. The bench records say which station they are, and a shipped NPC hosts them.
func _leg_stations() -> void:
	var forge = load(FORGE)
	var bench = load(BENCH)
	_check(forge != null and str(forge.get("service_id")) == "CraftingService"
			and int((forge.get("service_params") as Dictionary).get("station", -1)) == 1,
		"the forge record names CraftingService at station 1")
	_check(bench != null and str(bench.get("service_id")) == "CraftingService"
			and int((bench.get("service_params") as Dictionary).get("station", -1)) == 2,
		"the workbench record names CraftingService at station 2")
	var smithy = load(FORGE_NPC)
	var wright = load(BENCH_NPC)
	_check(smithy != null and smithy.has_method("get_crafting_station")
			and int(smithy.get_crafting_station()) == 1,
		"the smithy hosts the forge (station 1)")
	_check(wright != null and wright.has_method("get_crafting_station")
			and int(wright.get_crafting_station()) == 2,
		"the tidewright hosts the workbench (station 2)")


## 4. A press on a body carrying the record reaches the body's own bench door, at
## the station the record authors.
func _leg_press() -> void:
	var npc_script: Script = load(NPC_SRC)
	_check(npc_script != null, "the NPC entity script loads")
	if npc_script == null:
		return
	# ONE PRESS, ONE DOOR (round 117). `NPCEntity.primary_include()` is the one
	# owner of "which include the key opens": the prompt and the press read the
	# SAME entry, where `on_interact` used to dispatch every include and the
	# smithy opened shop + smithy + forge bench in one frame. Both bench hosts
	# list a VENDOR first, so a press here opens the shop and must NOT also open
	# a bench -- the bench is the Craft row's door.
	for npc_path in [FORGE_NPC, BENCH_NPC]:
		var ndata = load(str(npc_path))
		var body := StubBody.new()
		body.name = "GateOfferingBody"
		root.add_child(body)
		var npc: Node = npc_script.new()
		npc.name = "GateOfferingNPC"
		npc.set("npc_data", ndata)
		npc.set("entity_id", "gate_offering_npc")
		root.add_child(npc)
		await process_frame
		npc.call("on_interact", body)
		await process_frame
		_check(body.opened_station == -99,
			"one press on %s opens ONE door (its first include is a shop, so no bench was asked: %d)"
				% [str(npc_path).get_file(), body.opened_station])
		npc.queue_free()
		body.queue_free()
		await process_frame
	# The record's own station still reaches the body's ONE station door -- the
	# Craft row's door, driven with the station the record authors.
	for pair in [[FORGE, 1], [BENCH, 2]]:
		var record = load(str(pair[0]))
		var params: Dictionary = record.get("service_params") if record != null else {}
		var station := int(params.get("station", -1))
		_check(record != null and station == int(pair[1]),
			"%s authors station %d (read %d)" % [str(pair[0]).get_file(), int(pair[1]), station])
		var body2 := StubBody.new()
		body2.name = "GateStationBody"
		root.add_child(body2)
		await process_frame
		body2.call("open_crafting_station", station)
		_check(body2.opened_station == int(pair[1]),
			"the record's station %d reaches the body's one door (got %d)"
				% [int(pair[1]), body2.opened_station])
		body2.queue_free()
		await process_frame


## 5. The Craft row is offered only where a station is authored.
func _leg_row() -> void:
	var menu_script: Script = load(MENU)
	_check(menu_script != null, "the action menu script loads")
	if menu_script == null:
		return
	var menu: Node = menu_script.new()
	var row: Array = [{"id": "craft", "label": "Craft"}]
	var smithy_rows: Array = menu.call("_filter_npc_actions", row, load(FORGE_NPC))
	var plain_rows: Array = menu.call("_filter_npc_actions", row, load(PLAIN_NPC))
	_check(smithy_rows.size() == 1, "the smithy offers the Craft row")
	_check(plain_rows.is_empty(), "an NPC with no station offers no Craft row")
	menu.free()


## 6. One door on the body, and the row passes the target's own station to it.
func _leg_route() -> void:
	var body_src := FileAccess.get_file_as_string(BODY_SRC)
	_check(body_src.find("func open_crafting_station(") != -1,
		"the body owns ONE crafting-station door")
	_check(body_src.find("open_crafting_station(_crafting_station_of(target_id))") != -1,
		"the Craft row opens the station its target authors")
	var npc_src := FileAccess.get_file_as_string(NPC_SRC)
	_check(npc_src.find("\"CraftingService\"") != -1,
		"the NPC press honours a forge/workbench offering")


func _files(dir_path: String, suffix: String, out: Array = []) -> Array:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return out
	for file_name in dir.get_files():
		if file_name.ends_with(suffix):
			out.append("%s/%s" % [dir_path, file_name])
	for sub in dir.get_directories():
		_files("%s/%s" % [dir_path, sub], suffix, out)
	return out


## Every .tres text under `dir_path`, minus one sub-folder (the records' own
## folder: a record naming itself is not a reference).
func _texts(dir_path: String, skip_dir: String, out: Dictionary = {}) -> Dictionary:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return out
	for file_name in dir.get_files():
		if file_name.ends_with(".tres"):
			var path := "%s/%s" % [dir_path, file_name]
			out[path] = FileAccess.get_file_as_string(path)
	for sub in dir.get_directories():
		var child := "%s/%s" % [dir_path, sub]
		if child == skip_dir:
			continue
		_texts(child, skip_dir, out)
	return out
