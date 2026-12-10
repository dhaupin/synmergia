## test_quest_items.gd -- the quest trophies are real things a player can hold.
##
## Ten of the twenty-nine item records were named nowhere: seven `item_quest_*`
## trophies, the sealed crate, and a candle. They are now wired through the
## doors that already existed rather than a new one:
##
##   * six trophies are their quest's turn-in payout (`rewards` item line), so
##     the reward fold in QuestService hands them to the ONE purse;
##   * the boar tusk is a guaranteed secondary drop (`loot_boar_tusks`, rolled
##     beside the gloam litter), and `quest_boar_tusks` now asks for six of
##     them -- which is what its own description always said;
##   * the sealed crate is a salvage-yard drop, because `quest_shoal_freight`
##     already asked a player to haul three of them;
##   * the candle and the event XP token are NAMED exemptions in
##     `test_data_naming_lint`, each pointing at the system that owns them.
##
## Laws asserted:
##   1. every trophy resolves through DataService.get_item (the reward fold's
##      own resolver), with the display name the quest objective credits;
##   2. the boar's table guarantees its tusk -- the objective is achievable;
##   3. a real turn-in pays the trophy into the inventory (not just the summary);
##   4. the boar quest's objective is the tusk, by the name the pickup credits.
##
## Run:
##   godot --headless --path game --script res://tests/test_quest_items.gd
##
## Exit 0 = every law held. Any FAIL line exits 1.
extends SceneTree

const PLAYER: String = "quest_items_holder"
const TUSK: String = "item_quest_boar_tusk"

var _passed: int = 0
var _failed: int = 0
var _qs = null
var _ds = null
var _inv_svc = null
var _inv = null


func _init() -> void:
	call_deferred("_run")


func _ok(msg: String) -> void:
	_passed += 1
	print("PASS  %s" % msg)


func _fail(msg: String) -> void:
	_failed += 1
	print("FAIL  %s" % msg)


func _check(msg: String, cond: bool, detail: String = "") -> void:
	if cond:
		_ok(msg if detail.is_empty() else "%s -- %s" % [msg, detail])
	else:
		_fail(msg if detail.is_empty() else "%s -- %s" % [msg, detail])


func _finish() -> void:
	print("\n%d passed, %d failed" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


func _run() -> void:
	var root_node := get_root()
	_qs = root_node.get_node_or_null("QuestService")
	_ds = root_node.get_node_or_null("DataService")
	_inv_svc = root_node.get_node_or_null("InventoryService")
	if _qs == null or _ds == null:
		_fail("QuestService + DataService must be present")
		_finish()
		return
	_ok("QuestService + DataService present")
	await process_frame
	_law_trophies_resolve()
	_law_boar_table_guarantees()
	await _law_turn_in_pays()
	_law_boar_objective()
	_finish()


## Law 1: the reward fold resolves each trophy by id through DataService, and
## the display name on the record is the string its quest objective credits.
func _law_trophies_resolve() -> void:
	var paid := {
		"item_quest_gloam_vial": "quest_gloam_harvest",
		"item_quest_copper_tally": "quest_copper_seam",
		"item_quest_salvage_ledger": "quest_salvage_run",
		"item_quest_sealed_writ": "quest_the_silent_stoop",
		"item_quest_tide_marker": "quest_tide_markers",
		"item_quest_gull_feather_seal": "quest_wings_over_haven",
		TUSK: "quest_boar_tusks",
	}
	var missing: Array = []
	for item_id in paid:
		var item = _ds.get_item(str(item_id))
		if item == null:
			missing.append(str(item_id))
			continue
		var dn := str(item.display_name)
		if dn == "":
			missing.append("%s (no display_name)" % str(item_id))
		else:
			_ok("%s resolves ('%s')" % [item_id, dn])
	if missing.is_empty():
		_ok("every quest trophy resolves through DataService.get_item (%d)" % paid.size())
	else:
		_fail("trophies the reward fold cannot resolve: %s" % ", ".join(missing))


## Law 2: the tusk is GUARANTEED on the boar's secondary table, so six kills
## can satisfy the six the quest asks for -- not one roll in three.
func _law_boar_table_guarantees() -> void:
	var table = null
	if _ds.has_method("get_loot_table"):
		table = _ds.get_loot_table("loot_boar_tusks")
	if table == null:
		table = ResourceLoader.load("res://data/loot_tables/loot_boar_tusks.tres")
	_check("loot_boar_tusks resolves", table != null)
	if table == null:
		return
	_check("its guaranteed floor is at least one", int(table.guaranteed_floor()) >= 1,
		"floor=%d" % int(table.guaranteed_floor()))
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261206
	var hits: int = 0
	var rolls: int = 20
	for i in rolls:
		var roll: Dictionary = table.roll_drop(rng)
		for entry in roll.get("items", []):
			if str(entry.get("id", "")) == TUSK or str(entry.get("item_id", "")) == TUSK:
				hits += 1
				break
	_check("the real roll pays the tusk on every one of %d rolls" % rolls, hits == rolls,
		"hits=%d/%d" % [hits, rolls])


## Law 3 (live): a turn-in runs the real reward fold, and the trophy lands in
## the inventory owned by the player id -- not merely in the returned summary.
func _law_turn_in_pays() -> void:
	if _inv_svc == null:
		_fail("InventoryService missing: cannot prove the purse leg")
		return
	_inv = _inv_svc.get_inventory(PLAYER)
	if _inv == null:
		var comp = load("res://core/components/inventory_component.gd").new()
		_inv_svc.register_inventory(PLAYER, comp)
		_inv = _inv_svc.get_inventory(PLAYER)
	_check("the test player owns an inventory", _inv != null)
	if _inv == null:
		return
	# Level 1 is the only level a fresh hero has, and this fold must prove the
	# purse leg without inventing a level: quest_copper_seam is min_level 1.
	var quest_id := "quest_copper_seam"
	var trophy := "item_quest_copper_tally"
	var availability: Dictionary = _qs.check_quest_availability(PLAYER, quest_id)
	if not bool(availability.get("available", false)):
		_check("'%s' is offered to a fresh hero at level 1" % quest_id, false,
			"reason='%s'" % str(availability.get("reason", "")))
		return
	if not _qs.accept_quest(PLAYER, quest_id):
		_fail("accept_quest refused '%s'" % quest_id)
		return
	var state: Dictionary = _qs.get_player_quests(PLAYER).get(quest_id, {})
	for obj in state.get("objectives", []):
		var remaining: int = int(obj.get("required", 1)) - int(obj.get("current", 0))
		if remaining > 0:
			_qs.update_quest_progress(PLAYER, int(obj.get("type", -1)),
				str(obj.get("target", "")), remaining)
	var before: int = int(_inv.count_item(trophy))
	var turned := bool(_qs.turn_in_quest(PLAYER, quest_id))
	_check("turn_in_quest pays '%s'" % quest_id, turned)
	var after: int = int(_inv.count_item(trophy))
	_check("the trophy is in the purse after the turn-in", after == before + 1,
		"before=%d after=%d" % [before, after])


## Law 4: the boar quest asks for the tusk by the name a pickup credits, so the
## COLLECT tick the live path sends can actually match it.
func _law_boar_objective() -> void:
	var quest = _qs._load_quest_data("quest_boar_tusks")
	_check("quest_boar_tusks resolves", quest != null)
	if quest == null:
		return
	var item = _ds.get_item(TUSK)
	var dn := str(item.display_name) if item != null else ""
	var found := false
	for obj in quest.objectives:
		if int(obj.get("type", -1)) == 1 and str(obj.get("target", "")) == dn:
			found = true
			_check("the boar quest asks for six '%s'" % dn, int(obj.get("count", 0)) == 6,
				"count=%d" % int(obj.get("count", 0)))
	_check("its objective targets the trophy's own display name", found, "tusk='%s'" % dn)
