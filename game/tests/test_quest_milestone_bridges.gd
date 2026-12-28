## Regression test: the milestone credit bridges (round 103).
##
## Three objective types had NO bridge, so a designer could author a row no
## player could ever tick: REACH_LEVEL, USE_ITEM and ACHIEVE_STEP. Each now
## reads an event the game ALREADY emits:
##
##   REACH_LEVEL  <- PlayerManager.level_up        (the local body's level change)
##   USE_ITEM     <- InventoryService.item_used    (the consume door's own signal)
##   ACHIEVE_STEP <- AchievementService.achievement_unlocked (a completed step)
##
## Data contracts under test (authored in the fixture quests):
##   quest_bridge_reach_level  target "2"                    (the level, decimal)
##   quest_bridge_use_item     target "Health Potion"         (display_name)
##   quest_bridge_achieve_step target "first_blood"             (achievement id)
##
## The three drivers are the REAL doors where the door is cheap to drive:
## `PlayerManager.add_experience` levels the body (which emits `level_up`), and
## `AchievementService._increment_progress` reaches a real unlock (which emits
## `achievement_unlocked`). USE_ITEM is driven by EMITTING the door's own
## signal with a real Item resource: `InventoryService.use_item` needs a live
## body, a bag ledger and a prepared consumable, and that door is already gated
## by `test_inventory_readout`. Emitting the signal the bridge listens to is the
## honest seam here -- it proves the bridge and its id contract, not the door.
##
## An unwired type must be refused BY NAME at the accept door, so a dead
## objective cannot ship: `QuestService.objective_type_refusal` is the one read
## of the bridged list, and the accept door calls it.
##
## Run: godot --headless --path . --script res://tests/test_quest_milestone_bridges.gd

extends SceneTree

var _passed: int = 0
var _failed: int = 0


func _init() -> void:
	call_deferred("_run")


func _ok(msg: String) -> void:
	_passed += 1
	print("  [OK] ", msg)


func _fail(msg: String) -> void:
	_failed += 1
	print("  [FAIL] ", msg)


func _finish() -> void:
	print("--- QUEST MILESTONE BRIDGES: %d passed, %d failed ---" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


## The objective's current count, or -1 when the quest is not held.
func _objective_current(qs, pid: String, quest_id: String, objective_id: String) -> int:
	var prog: Dictionary = qs.get_quest_progress(pid, quest_id)
	for o in (prog.get("objectives", []) as Array):
		if str(o.get("id", "")) == objective_id:
			return int(o.get("current", -1))
	return -1


func _quest_state(qs, pid: String, quest_id: String) -> int:
	var prog: Dictionary = qs.get_quest_progress(pid, quest_id)
	return int(prog.get("state", -1))


func _run() -> void:
	var root_node := get_root()
	var qs = root_node.get_node_or_null("QuestService")
	var pm = root_node.get_node_or_null("PlayerManager")
	var inv = root_node.get_node_or_null("InventoryService")
	var ach = root_node.get_node_or_null("AchievementService")
	if qs == null or pm == null or inv == null or ach == null:
		_fail("an autoload is missing (QuestService=%s PlayerManager=%s InventoryService=%s AchievementService=%s)" % [
			str(qs != null), str(pm != null), str(inv != null), str(ach != null)])
		_finish()
		return
	_ok("autoloads present (QuestService, PlayerManager, InventoryService, AchievementService)")

	# The connects are DEFERRED (each service is a later autoload than
	# QuestService, the insight/swim/glide/craft pattern) -- one flush first.
	await process_frame
	if pm.level_up.is_connected(qs._on_level_up_for_quest):
		_ok("REACH_LEVEL bridge connected (PlayerManager.level_up)")
	else:
		_fail("REACH_LEVEL bridge NOT connected")
	if inv.item_used.is_connected(qs._on_item_used_for_quest):
		_ok("USE_ITEM bridge connected (InventoryService.item_used)")
	else:
		_fail("USE_ITEM bridge NOT connected")
	if ach.achievement_unlocked.is_connected(qs._on_achievement_unlocked_for_quest):
		_ok("ACHIEVE_STEP bridge connected (AchievementService.achievement_unlocked)")
	else:
		_fail("ACHIEVE_STEP bridge NOT connected")

	# --- The bridged list is the code's own claim --------------------------
	for t in [qs.QuestData.ObjectiveType.REACH_LEVEL, qs.QuestData.ObjectiveType.USE_ITEM,
			qs.QuestData.ObjectiveType.ACHIEVE_STEP]:
		if qs.is_objective_type_bridged(int(t)):
			_ok("%s is declared bridged" % qs.objective_type_name(int(t)))
		else:
			_fail("%s is NOT declared bridged" % qs.objective_type_name(int(t)))

	# --- An unwired type is refused by NAME --------------------------------
	# Round 108 bridged the last enum member (ESCORT/DEFEND/DELIVER), so the
	# refusal is exercised with a type outside the enum: the door still refuses
	# an uncounted objective by name rather than silently tracking it.
	var unknown_refusal: String = qs.objective_type_refusal(999)
	if unknown_refusal.contains("type 999") and not qs.is_objective_type_bridged(999):
		_ok("an unwired type is refused by name: \"%s\"" % unknown_refusal)
	else:
		_fail("type 999 is not refused by name (got \"%s\")" % unknown_refusal)
	if qs.objective_type_refusal(qs.QuestData.ObjectiveType.KILL) == "":
		_ok("a bridged type is not refused")
	else:
		_fail("KILL was refused by objective_type_refusal")
	# The accept door must CALL that one law (a helper nobody reads is dead).
	var qsrc := FileAccess.get_file_as_string("res://core/services/quest_service.gd")
	var accept_start := qsrc.find("func accept_refusal(")
	var accept_end := qsrc.find("func turn_in_refusal(")
	var accept_body := qsrc.substr(accept_start, accept_end - accept_start) if accept_start >= 0 and accept_end > accept_start else ""
	if accept_body.contains("objective_type_refusal("):
		_ok("accept_refusal refuses an unwired objective through the one law")
	else:
		_fail("accept_refusal does not read objective_type_refusal -- a dead objective could ship")

	# --- REACH_LEVEL: the real level door ---------------------------------
	var rpid := "bridge_reach_tester"
	qs.load_player_quests(rpid)
	if not qs.accept_quest(rpid, "quest_bridge_reach_level"):
		_fail("quest_bridge_reach_level did not accept: %s" % str(qs.last_refusal))
	else:
		_ok("quest_bridge_reach_level accepts")
		var before_level := int(pm.level)
		pm.add_experience(int(pm.experience_to_next_level) + 1)
		var reached := int(pm.level)
		var current := _objective_current(qs, rpid, "quest_bridge_reach_level", "reach_level_2")
		if reached >= 2 and current == 1:
			_ok("one real level-up (%d -> %d) ticked the REACH_LEVEL objective 1/1" % [before_level, reached])
		else:
			_fail("REACH_LEVEL after level-up %d -> %d: current=%d" % [before_level, reached, current])
		if _quest_state(qs, rpid, "quest_bridge_reach_level") == qs.QuestData.QuestState.COMPLETE:
			_ok("the reach-level quest COMPLETEs on the milestone")
		else:
			_fail("reach-level quest state=%d, expected COMPLETE" % _quest_state(qs, rpid, "quest_bridge_reach_level"))
		# A second level, and a second identical event, must not double-count.
		pm.add_experience(int(pm.experience_to_next_level) + 1)
		pm.level_up.emit(int(pm.level))
		var steady := _objective_current(qs, rpid, "quest_bridge_reach_level", "reach_level_2")
		if steady == 1:
			_ok("a second level-up does not double-count REACH_LEVEL (stays 1)")
		else:
			_fail("REACH_LEVEL over-counted: current=%d" % steady)

	# --- USE_ITEM: the consume door's own signal --------------------------
	var ipid := "bridge_item_tester"
	qs.load_player_quests(ipid)
	var potion = load("res://data/consumables/potion_health_medium.tres")
	if potion == null:
		_fail("potion_health_medium.tres did not load")
	elif not qs.accept_quest(ipid, "quest_bridge_use_item"):
		_fail("quest_bridge_use_item did not accept: %s" % str(qs.last_refusal))
	else:
		_ok("quest_bridge_use_item accepts (target is the item's display_name)")
		inv.item_used.emit(ipid, potion, [])
		var use_current := _objective_current(qs, ipid, "quest_bridge_use_item", "use_health_potion")
		if use_current == 1:
			_ok("one item_used event ticked USE_ITEM 1/1")
		else:
			_fail("USE_ITEM after one use: current=%d" % use_current)
		inv.item_used.emit(ipid, potion, [])
		var use_steady := _objective_current(qs, ipid, "quest_bridge_use_item", "use_health_potion")
		if use_steady == 1:
			_ok("a second use of the same item does not double-count (stays 1)")
		else:
			_fail("USE_ITEM over-counted: current=%d" % use_steady)

	# --- ACHIEVE_STEP: a real achievement unlock --------------------------
	var apid := "bridge_achieve_tester"
	qs.load_player_quests(apid)
	if not qs.accept_quest(apid, "quest_bridge_achieve_step"):
		_fail("quest_bridge_achieve_step did not accept: %s" % str(qs.last_refusal))
	else:
		_ok("quest_bridge_achieve_step accepts (target is the achievement id)")
		ach.load_player_achievements(apid)
		ach._increment_progress(apid, "first_blood", 9999)
		var ach_current := _objective_current(qs, apid, "quest_bridge_achieve_step", "achieve_first_blood")
		if ach_current == 1:
			_ok("a real achievement unlock ticked ACHIEVE_STEP 1/1")
		else:
			_fail("ACHIEVE_STEP after an unlock: current=%d (unlocked=%s)" % [
				ach_current, str(ach.has_unlocked(apid, "first_blood"))])
		# A second unlock of the same step is impossible by the service's own
		# guard, and a re-emit must not over-count the objective either.
		ach.achievement_unlocked.emit(apid, "first_blood")
		var ach_steady := _objective_current(qs, apid, "quest_bridge_achieve_step", "achieve_first_blood")
		if ach_steady == 1:
			_ok("a repeated unlock does not double-count ACHIEVE_STEP (stays 1)")
		else:
			_fail("ACHIEVE_STEP over-counted: current=%d" % ach_steady)

	# --- The journal says what a bridged type ASKS ------------------------
	# A bridge is only half the promise: the row a player reads is
	# `objective_text`, and the three types round 103 wired fell through to its
	# generic fallback. The catalog row for the elder's own "A Steadier Hand"
	# read "2: 0/1" -- a bare number where the verb belongs -- and a screen
	# reader (which reads the same function with spoken=true) said "2: 0 of 1".
	# These rows are read off the LIVE .tres records, not a hand-built fixture.
	var text_rows := {
		"quest_bridge_reach_level": "Reach level 2",
		"quest_bridge_use_item": "Use Health Potion: 0/1",
		"quest_bridge_achieve_step": "Unlock First Blood: 0/1",
	}
	for quest_id in text_rows:
		var want: String = str(text_rows[quest_id])
		var got: String = _first_objective_row(qs, "text_probe_" + quest_id, str(quest_id))
		if got == want:
			_ok("%s row reads \"%s\"" % [quest_id, got])
		else:
			_fail("%s row reads \"%s\", expected \"%s\"" % [quest_id, got, want])
	# The spoken form of the same row (the a11y announcer's read) names the
	# verb too, and a count reads as words.
	var spoken_use: String = qs.objective_text(qs.QuestData.ObjectiveType.USE_ITEM, "Health Potion", 0, 1, true)
	if spoken_use == "Use Health Potion: 0 of 1":
		_ok("the spoken USE_ITEM row reads \"%s\"" % spoken_use)
	else:
		_fail("the spoken USE_ITEM row reads \"%s\"" % spoken_use)
	var spoken_reach: String = qs.objective_text(qs.QuestData.ObjectiveType.REACH_LEVEL, "2", 0, 1, true)
	if spoken_reach == "Reach level 2":
		_ok("the spoken REACH_LEVEL row reads \"%s\"" % spoken_reach)
	else:
		_fail("the spoken REACH_LEVEL row reads \"%s\"" % spoken_reach)
	# Negative control: the OLD fallback shape must never be the reach-level
	# row again -- a target that is a decimal is not a name.
	if not spoken_reach.begins_with("2"):
		_ok("a REACH_LEVEL row never opens on the bare level number")
	else:
		_fail("a REACH_LEVEL row still opens on the bare level number: \"%s\"" % spoken_reach)

	# Leave no test state behind in the durable store.
	for pid in [rpid, ipid, apid]:
		qs._player_quests.erase(pid)
	_finish()


## The first journal row of a quest the player does NOT hold: the catalog path
## (`get_quest_objectives_text` formats the authored objectives), with the
## colour tag the journal paints stripped off so the sentence can be read.
func _first_objective_row(qs, player_id: String, quest_id: String) -> String:
	var rows: Array = qs.get_quest_objectives_text(player_id, quest_id)
	if rows.is_empty():
		return ""
	var raw := str(rows[0])
	var close: int = raw.find("]")
	if raw.begins_with("[color=") and close >= 0:
		raw = raw.substr(close + 1)
	return raw.trim_suffix("[/color]")
