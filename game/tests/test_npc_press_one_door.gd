## test_npc_press_one_door.gd - ONE press on an NPC opens ONE door, and it is
## the door the prompt names.
##
## Measured before this gate: `on_interact` dispatched EVERY include in turn, so
## a single press on `npc_blacksmith_village.tres` opened the shop, the smithy
## panel, the forge bench, a dialogue and the quest log -- five panels behind one
## key, each covering the last. The prompt had already picked one door
## (`includes[0]`), so the key and the prompt disagreed.
##
## THE LAW: `primary_include()` is the ONE include the press opens, and both
## `get_interaction_prompt()` and `on_interact()` read it, so a prompt cannot
## promise one door while the key opens another. Every other offering on the
## body stays reachable as a context-menu row (Trade / Craft / Talk / Quests).
##
##   bash scripts/godot_test_runner.sh test_npc_press_one_door
##
## Exit 0 = every check holds.
extends SceneTree

const NPCData = preload("res://core/schemas/npc_data.gd")
const NPC_SRC := "res://core/entities/npc_entity.gd"
const SMITHY := "res://data/npc/npc_blacksmith_village.tres"
const MENU := "res://ui/components/action_menu.gd"
const MIN_CHECKS: int = 10

## A body's shape as `on_interact` reads it: an id, and the crafting-station
## door. It RECORDS the station it was asked for, so a press that opens the
## bench is observable without a HUD.
class StubBody extends Node:
	var entity_id: String = "gate_press_body"
	var opened_station: int = -1
	var station_calls: int = 0

	func open_crafting_station(station: int) -> void:
		opened_station = station
		station_calls += 1

var _pass := 0
var _fail := 0


func _initialize() -> void:
	await process_frame
	_leg_owner()
	await _leg_smithy_press()
	await _leg_bench_first()
	_leg_source()
	_leg_menu_rows()
	_finish()


func _finish() -> void:
	print("NPC_PRESS_ONE_DOOR: %d passed, %d failed" % [_pass, _fail])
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


## 1. The ONE include is `includes[0]`, and the prompt is built from it.
func _leg_owner() -> void:
	var script: Script = load(NPC_SRC)
	_check(script != null, "the NPC entity script loads")
	if script == null:
		return
	var npc: Node = script.new()
	var smithy = load(SMITHY)
	_check(smithy != null, "the village smithy record loads")
	npc.set("npc_data", smithy)
	npc.set("entity_id", "gate_press_smithy")
	var primary: Dictionary = npc.call("primary_include")
	var includes: Array = smithy.includes
	_check(not primary.is_empty() and primary == includes[0],
		"the press opens includes[0] (got %s)" % str(primary.get("ref_id", "")))
	_check(str(primary.get("ref_id", "")) == "vendor_smithy_iron",
		"the smithy's one door is its shop (%s)" % str(primary.get("ref_id", "")))
	_check(str(npc.call("get_interaction_prompt")) == "[E] Open Shop",
		"the prompt names the SAME door (got '%s')" % str(npc.call("get_interaction_prompt")))
	npc.free()


## 2. The press on the smithy opens the shop, NOT the bench: exactly one door.
func _leg_smithy_press() -> void:
	var script: Script = load(NPC_SRC)
	if script == null:
		return
	var body := StubBody.new()
	body.name = "GatePressBody"
	root.add_child(body)
	var npc: Node = script.new()
	npc.name = "GatePressSmithy"
	npc.set("npc_data", load(SMITHY))
	npc.set("entity_id", "gate_press_smithy")
	root.add_child(npc)
	await process_frame
	npc.call("on_interact", body)
	await process_frame
	_check(body.station_calls == 0 and body.opened_station == -1,
		"one press does not open the bench (calls %d)" % body.station_calls)
	_check(str(npc.call("get_interaction_prompt")).contains("Shop"),
		"the door it does name is the shop")
	npc.queue_free()
	body.queue_free()
	await process_frame


## 3. The negative control: when the bench IS the door the prompt names, the
## press opens it -- at the station the record authors.
func _leg_bench_first() -> void:
	var script: Script = load(NPC_SRC)
	if script == null:
		return
	var data: Resource = NPCData.new()
	data.id = "gate_bench_first"
	data.display_name = "Gate Bench First"
	var incs: Array[Dictionary] = [{"type": "offering", "ref_id": "forge_service"}]
	data.set("includes", incs)
	var body := StubBody.new()
	body.name = "GateBenchBody"
	root.add_child(body)
	var npc: Node = script.new()
	npc.name = "GateBenchNPC"
	npc.set("npc_data", data)
	npc.set("entity_id", "gate_bench_first")
	root.add_child(npc)
	await process_frame
	_check(str(npc.call("get_interaction_prompt")) == "[E] Use the Bench",
		"the bench-first body's prompt names the bench (got '%s')"
			% str(npc.call("get_interaction_prompt")))
	npc.call("on_interact", body)
	await process_frame
	_check(body.opened_station == 1 and body.station_calls == 1,
		"its one press opens the bench once, at station 1 (calls %d, station %d)"
			% [body.station_calls, body.opened_station])
	npc.queue_free()
	body.queue_free()
	await process_frame


## 4. The source: ONE dispatch, and both readers go through the one owner.
func _leg_source() -> void:
	var src := FileAccess.get_file_as_string(NPC_SRC)
	_check(src.find("func primary_include") != -1, "the entity owns `primary_include`")
	var press := _body_of(src, "func on_interact")
	_check(press.find("for inc") == -1,
		"the press does not loop over every include any more")
	_check(press.count("_dispatch") == 1,
		"the press dispatches exactly once (%d calls)" % press.count("_dispatch"))
	_check(press.find("primary_include()") != -1,
		"the press asks the one owner which include to open")
	var prompt := _body_of(src, "func get_interaction_prompt")
	_check(prompt.find("primary_include()") != -1,
		"the prompt asks the SAME owner (a prompt cannot name a second door)")


## 5. The other offerings are still doors: the menu publishes them.
func _leg_menu_rows() -> void:
	var menu_script: Script = load(MENU)
	_check(menu_script != null, "the action menu script loads")
	if menu_script == null:
		return
	var menu: Node = menu_script.new()
	var base_rows: Array = [
		{"id": "talk"}, {"id": "trade"}, {"id": "craft"}, {"id": "quest"},
	]
	var rows: Array = menu.call("_filter_npc_actions", base_rows, load(SMITHY))
	var ids: Array = []
	for row: Dictionary in rows:
		ids.append(str(row.get("id", "")))
	for wanted in ["trade", "craft", "talk", "quest"]:
		_check(ids.has(wanted),
			"the smithy still offers the '%s' row (rows: %s)" % [wanted, str(ids)])
	menu.free()


## The text of one function: from its `func` line to the next top-level `func`.
func _body_of(src: String, header: String) -> String:
	var start := src.find(header)
	if start == -1:
		return ""
	var next := src.find("\nfunc ", start + 1)
	if next == -1:
		return src.substr(start)
	return src.substr(start, next - start)
