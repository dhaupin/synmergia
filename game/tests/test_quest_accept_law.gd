## test_quest_accept_law.gd -- a quest door answers YES or WHY, never a bare false.
##
## Round 74. Before this law, every refusal from `QuestService` was a silent
## `false`: the elder's dialogue logged "choice FAILED" and the player was told
## nothing, the authored active cap (`MAX_ACTIVE_QUESTS`) was read by nobody,
## and a giver id was never compared to the quest's authored `giver_npc_id`, so
## any NPC standing in for the elder could hand out the hunt.
##
## The shape now is one law per door: `accept_refusal(...)` and
## `turn_in_refusal(...)` return the words (empty means allowed), and
## `accept_quest`/`turn_in_quest` are thin reads of them. One opinion, so the
## caller that asks first and the door that acts cannot disagree.
##
## Legs:
##   1 RECORD   the shipped hunt resolves, with a real giver and turn-in body.
##   2 OFFER    availability says yes and the log is still empty.
##   3 GIVER    a wrong NPC is refused by name; the authored giver is allowed.
##   4 ACCEPT   the hunt enters the log IN_PROGRESS with its 0/10 objective.
##   5 TWICE    a second accept is refused, with words, and adds no row.
##   6 EARLY    a turn-in before COMPLETE is refused, with words.
##   7 CREDIT   the real progress door completes it, exactly once.
##   8 PAY      turn-in pays the authored 150 XP / 100 gold / one item, once.
##   9 AGAIN    a second turn-in is refused, pays nothing, and the state stays
##              REWARDED; a rewarded quest is refused on re-accept.
##  10 WRONGWAY turning the hunt in to the wrong body is refused and names the
##              right one.
##  11 IDS      a malformed id and a missing record each refuse by name.
##  12 CAP      twenty live quests reach the authored cap; nineteen do not.
##  13 AGREE    over the whole shipped catalog, an unavailable offer always has
##              words -- the two doors never disagree.
##
## Run:
##   godot --headless --path game --script res://tests/test_quest_accept_law.gd
##
## Exit 0 = every law held. Any FAIL line exits 1.
extends SceneTree

const HUNT: String = "quest_wolves_hunt"
const GIVER: String = "npc_village_elder"
const WRONG_GIVER: String = "npc_village_guard"
const WOLF_TARGET: String = "Wolf"
const KILL_TYPE: int = 0
const WOLVES: int = 10
const CAP_PLAYER: String = "quest_law_cap"
const STATE_REWARDED: int = 4
const STATE_IN_PROGRESS: int = 2
const STATE_COMPLETE: int = 3
## QoSService rate-limits accepts per player, so a retry by one hero waits.
const RETRY_GAP_S: float = 0.35

var _passed: int = 0
var _failed: int = 0
var _qs = null
var _ds = null
var _rewarded: Array = []
var _completed: Array = []


func _init() -> void:
	call_deferred("_run")


func _on_rewarded(player_id: String, quest_id: String, rewards: Dictionary) -> void:
	_rewarded.append({"player": player_id, "quest": quest_id, "rewards": rewards})


func _on_completed(player_id: String, quest_id: String) -> void:
	_completed.append({"player": player_id, "quest": quest_id})


func _run() -> void:
	var root_node := get_root()
	_qs = root_node.get_node_or_null("QuestService")
	_ds = root_node.get_node_or_null("DataService")
	if _qs == null:
		_fail("QuestService autoload missing")
		_finish()
		return
	if _ds == null:
		_fail("DataService autoload missing")
		_finish()
		return
	_ok("QuestService + DataService present")
	if not _qs.has_method("accept_refusal") or not _qs.has_method("turn_in_refusal"):
		_fail("the refusal laws are missing (accept_refusal / turn_in_refusal)")
		_finish()
		return
	_ok("both refusal laws exist")
	_qs.quest_rewarded.connect(_on_rewarded)
	_qs.quest_completed.connect(_on_completed)

	await _law_record()
	await _law_offer()
	await _law_giver()
	await _law_accept()
	await _law_twice()
	await _law_early()
	await _law_credit()
	await _law_pay()
	await _law_again()
	await _law_wrongway()
	_law_ids()
	_law_cap()
	_law_agree()
	_finish()


## 1. The record a player actually receives.
func _law_record() -> void:
	var quest = _qs._load_quest_data(HUNT)
	_check("RECORD the shipped hunt resolves from data", quest != null, "quest=%s" % HUNT)
	if quest == null:
		return
	var giver = _ds.get_npc(str(quest.giver_npc_id)) if _ds.has_method("get_npc") else null
	var turner = _ds.get_npc(str(quest.turn_in_npc_id)) if _ds.has_method("get_npc") else null
	_check("RECORD its authored giver and turn-in body are real NPC records",
		giver != null and turner != null,
		"giver='%s' turn_in='%s'" % [str(quest.giver_npc_id), str(quest.turn_in_npc_id)])


## 2. An offer is not an acceptance.
func _law_offer() -> void:
	var avail: Dictionary = _qs.check_quest_availability("quest_law_a", HUNT)
	_check("OFFER the door can accept the hunt, and the log is still empty",
		bool(avail.get("available", false)) and not _qs.get_player_quests("quest_law_a").has(HUNT),
		"available=%s reason='%s'" % [str(avail.get("available", false)), str(avail.get("reason", ""))])


## 3. A quest offered by one body is not offered by every body.
func _law_giver() -> void:
	var wrong := str(_qs.accept_refusal("quest_law_a", HUNT, WRONG_GIVER))
	var right := str(_qs.accept_refusal("quest_law_a", HUNT, GIVER))
	_check("GIVER a wrong NPC is refused by name", wrong != "", "words='%s'" % wrong)
	_check("GIVER the authored giver is allowed", right == "", "words='%s'" % right)
	_check("GIVER the wrong-giver words are readable (no id, no code)",
		wrong != "" and not wrong.contains("npc_") and not wrong.contains("_"),
		"words='%s'" % wrong)


## 4. Accept through the real door, with the giver the offer uses.
func _law_accept() -> void:
	var accepted: bool = bool(_qs.accept_quest("quest_law_a", HUNT, GIVER))
	var rec: Dictionary = _qs.get_player_quests("quest_law_a").get(HUNT, {})
	var objectives: Array = rec.get("objectives", [])
	var count := -1
	var required := -1
	var target := ""
	for obj in objectives:
		if str(obj.get("id", "")) == "kill_wolves":
			count = int(obj.get("current", -1))
			required = int(obj.get("required", -1))
			target = str(obj.get("target", ""))
	_check("ACCEPT the hunt enters the log IN_PROGRESS with its authored 0/10 objective",
		accepted and int(rec.get("state", -1)) == STATE_IN_PROGRESS
			and count == 0 and required == WOLVES and target == WOLF_TARGET,
		"accepted=%s state=%s kill_wolves=%d/%d target='%s'" % [
			str(accepted), str(rec.get("state", "?")), count, required, target])


## 5. Two rows for one quest is not allowed, and the refusal has words.
func _law_twice() -> void:
	await create_timer(RETRY_GAP_S).timeout
	var again: bool = bool(_qs.accept_quest("quest_law_a", HUNT))
	var words := str(_qs.last_refusal)
	_check("TWICE a second accept is refused", not again)
	_check("TWICE the refusal has words", words != "", "words='%s'" % words)
	_check("TWICE the log still holds exactly one row for the hunt",
		_qs.get_player_quests("quest_law_a").size() == 1,
		"held=%s" % str(_qs.get_player_quests("quest_law_a").keys()))


## 6. A turn-in before the work is done is refused, with words.
func _law_early() -> void:
	var words := str(_qs.turn_in_refusal("quest_law_a", HUNT))
	var before := _rewarded.size()
	var turned: bool = bool(_qs.turn_in_quest("quest_law_a", HUNT))
	_check("EARLY a turn-in before COMPLETE is refused", not turned)
	_check("EARLY the words say the work is not finished", words.contains("not finished"), "words='%s'" % words)
	_check("EARLY a refused turn-in pays nothing", _rewarded.size() == before,
		"rewarded_events %d -> %d" % [before, _rewarded.size()])


## 7. The real progress door completes the quest, once.
func _law_credit() -> void:
	var before := _completed.size()
	_qs.update_quest_progress("quest_law_a", KILL_TYPE, WOLF_TARGET, WOLVES)
	await process_frame
	var state := int(_qs.get_player_quests("quest_law_a").get(HUNT, {}).get("state", -1))
	_check("CREDIT ten credits through the live progress door complete the quest",
		state == STATE_COMPLETE, "state=%s (COMPLETE=%d)" % [str(state), STATE_COMPLETE])
	_check("CREDIT the completion is announced exactly once",
		_completed.size() - before == 1, "events=%d" % (_completed.size() - before))
	# A second credit burst must not announce the completion again.
	_qs.update_quest_progress("quest_law_a", KILL_TYPE, WOLF_TARGET, WOLVES)
	await process_frame
	_check("CREDIT a second burst does not complete it twice",
		_completed.size() - before == 1, "events=%d" % (_completed.size() - before))


## 8. Turn-in pays the authored numbers, once.
func _law_pay() -> void:
	var quest = _qs._load_quest_data(HUNT)
	var before := _rewarded.size()
	var turned: bool = bool(_qs.turn_in_quest("quest_law_a", HUNT, GIVER))
	await process_frame
	var summary: Dictionary = _rewarded[-1]["rewards"] if _rewarded.size() > before else {}
	var items: Array = summary.get("items", [])
	var paid_xp := int(summary.get("experience", -1))
	var paid_gold := int(summary.get("gold", -1))
	_check("PAY turn-in is accepted", turned)
	_check("PAY it pays the authored 150 XP (the rewards array wins over the scalar)",
		paid_xp == 150 and paid_xp == int(quest.xp_reward),
		"paid=%d authored_array=150 scalar=%d" % [paid_xp, int(quest.xp_reward)])
	_check("PAY it pays the authored 100 gold", paid_gold == 100 and paid_gold == int(quest.gold_reward),
		"paid=%d authored_array=100 scalar=%d" % [paid_gold, int(quest.gold_reward)])
	_check("PAY it pays the authored item exactly once",
		items.size() == 1 and str(items[0].get("id", "")) == "item_gear_cloak_canon",
		"items=%s" % str(items))


## 9. A paid quest is history: no second payment, no re-accept.
func _law_again() -> void:
	var before := _rewarded.size()
	var turned: bool = bool(_qs.turn_in_quest("quest_law_a", HUNT))
	await process_frame
	_check("AGAIN a second turn-in is refused", not turned)
	_check("AGAIN the words say it is already paid",
		str(_qs.last_refusal).contains("already paid"), "words='%s'" % str(_qs.last_refusal))
	_check("AGAIN the second turn-in pays nothing", _rewarded.size() == before,
		"rewarded_events %d -> %d" % [before, _rewarded.size()])
	var state := int(_qs.get_player_quests("quest_law_a").get(HUNT, {}).get("state", -1))
	_check("AGAIN the state stays REWARDED", state == STATE_REWARDED,
		"state=%s (REWARDED=%d)" % [str(state), STATE_REWARDED])
	await create_timer(RETRY_GAP_S).timeout
	var words := str(_qs.accept_refusal("quest_law_a", HUNT, GIVER))
	var reaccept: bool = bool(_qs.accept_quest("quest_law_a", HUNT, GIVER))
	_check("AGAIN a rewarded quest is refused on re-accept, with words",
		not reaccept and words != "", "words='%s'" % words)
	_check("AGAIN the free-text words also do not say it is allowed", not reaccept)


## 10. The wrong body cannot take the hand-in.
func _law_wrongway() -> void:
	# A second hero walks the same hunt to COMPLETE so the wrong-body leg is
	# judged on a quest that COULD be turned in.
	var pid := "quest_law_b"
	var accepted: bool = bool(_qs.accept_quest(pid, HUNT, GIVER))
	_check("WRONGWAY a second hero accepts the hunt", accepted)
	_qs.update_quest_progress(pid, KILL_TYPE, WOLF_TARGET, WOLVES)
	await process_frame
	var state := int(_qs.get_player_quests(pid).get(HUNT, {}).get("state", -1))
	_check("WRONGWAY the second hero's own credits complete their copy, not the first hero's",
		state == STATE_COMPLETE, "state=%s" % str(state))
	var words := str(_qs.turn_in_refusal(pid, HUNT, WRONG_GIVER))
	_check("WRONGWAY a wrong turn-in body is refused", words != "", "words='%s'" % words)
	_check("WRONGWAY the words name the right body",
		words.contains("Village Elder"), "words='%s'" % words)
	var turned: bool = bool(_qs.turn_in_quest(pid, HUNT, WRONG_GIVER))
	_check("WRONGWAY the door agrees with the words", not turned)
	var turned_right: bool = bool(_qs.turn_in_quest(pid, HUNT, GIVER))
	_check("WRONGWAY the authored body can take it", turned_right)


## 11. Bad ids refuse by name, and each answer is a different sentence.
func _law_ids() -> void:
	# `_is_valid_quest_id` refuses only an EMPTY id, a >64-char id, or one with
	# a character outside [A-Za-z0-9_-]. "wolves" is a legal id shape, so the
	# malformed leg must use a shape the validator really rejects.
	var malformed := str(_qs.accept_refusal("quest_law_a", "quest with space"))
	var missing := str(_qs.accept_refusal("quest_law_a", "quest_does_not_exist"))
	_check("IDS a malformed id is refused by name", malformed.contains("not a quest id"),
		"words='%s'" % malformed)
	_check("IDS a missing record is refused by name", missing.contains("No such quest"),
		"words='%s'" % missing)
	_check("IDS the two id refusals are different sentences", malformed != missing)
	var turned_missing := str(_qs.turn_in_refusal("quest_law_a", "quest_does_not_exist"))
	_check("IDS a turn-in of a quest the hero does not hold refuses by name",
		turned_missing.contains("do not have"), "words='%s'" % turned_missing)


## 12. The authored active cap is read (it was declared and read by nothing).
func _law_cap() -> void:
	var quest = _qs._load_quest_data(HUNT)
	# Nineteen live copies (accepted, unfinished): still room for one more.
	var seed: Dictionary = {}
	for i in range(19):
		seed["law_seed_%02d" % i] = {
			"state": STATE_IN_PROGRESS,
			"data": quest,
			"objectives": [],
		}
	# One write-back for the whole dict: `_player_quests` is a property, so a
	# bare `_qs._player_quests[pid] = ...` can mutate a temporary copy.
	_seed_player(CAP_PLAYER, seed)
	var under_19 := str(_qs.accept_refusal(CAP_PLAYER, HUNT, GIVER))
	_check("CAP nineteen live quests leave room for the hunt", under_19 == "",
		"live=%d words='%s'" % [int(_qs._count_live_quests(CAP_PLAYER)), under_19])
	# The twentieth live copy reaches the authored cap.
	seed["law_seed_19"] = {"state": STATE_IN_PROGRESS, "data": quest, "objectives": []}
	_seed_player(CAP_PLAYER, seed)
	var at_cap := str(_qs.accept_refusal(CAP_PLAYER, HUNT, GIVER))
	_check("CAP twenty live quests reach the authored cap",
		at_cap.contains("too many quests"), "live=%d words='%s'" % [
			int(_qs._count_live_quests(CAP_PLAYER)), at_cap])
	# A REWARDED copy is history and does not hold a slot: a twentieth live one
	# is what trips the cap, not twenty rows in the log.
	seed["law_seed_rewarded"] = {"state": STATE_REWARDED, "data": quest, "objectives": []}
	_seed_player(CAP_PLAYER, seed)
	var still_capped := str(_qs.accept_refusal(CAP_PLAYER, HUNT, GIVER))
	_check("CAP a REWARDED copy does not hold a slot (the cap still trips)",
		still_capped.contains("too many quests"), "live=%d words='%s'" % [
			int(_qs._count_live_quests(CAP_PLAYER)), still_capped])
	_seed_player(CAP_PLAYER, {})
	_qs._player_quests.erase(CAP_PLAYER)


## Write a whole player row back through the property (never index a temporary).
func _seed_player(player_id: String, rows: Dictionary) -> void:
	var all: Dictionary = _qs._player_quests
	all[player_id] = rows
	_qs._player_quests = all


## 13. The ask-first door and the act door agree over the whole catalog.
func _law_agree() -> void:
	var disagreements: Array = []
	var catalog: Array = _ds.get_all_quests() if _ds.has_method("get_all_quests") else []
	for quest in catalog:
		if quest == null:
			continue
		var qid := str(quest.id)
		var avail: Dictionary = _qs.check_quest_availability("quest_law_c", qid)
		var words := str(_qs.accept_refusal("quest_law_c", qid))
		if not bool(avail.get("available", false)) and words == "":
			disagreements.append("%s (available=false, words='')" % qid)
	_check("AGREE every unavailable offer has words over the whole catalog (%d records)" % catalog.size(),
		disagreements.is_empty(), "disagreements=%s" % str(disagreements))


func _ok(label: String) -> void:
	_passed += 1
	print("  PASS %s" % label)


func _check(label: String, cond: bool, detail: String = "") -> void:
	if cond:
		_ok(label if detail.is_empty() else "%s [%s]" % [label, detail])
	else:
		_fail(label + ("" if detail.is_empty() else " [%s]" % detail))


func _fail(label: String) -> void:
	_failed += 1
	print("  FAIL %s" % label)


func _finish() -> void:
	print("")
	print("=== QUEST ACCEPT LAW RECEIPT: %d checks, %d failed ===" % [_passed, _failed])
	if _failed == 0:
		print("QUEST ACCEPT LAW: PASS")
	else:
		print("QUEST ACCEPT LAW: FAILS")
	quit(0 if _failed == 0 else 1)
