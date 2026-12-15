## test_giver_id_speech.gd -- the speaking body is the giver check's ONE input.
##
## Round 74 taught QuestService to refuse a quest offered by the wrong body
## (`accept_refusal(..., from_npc_id)` / `turn_in_refusal(..., by_npc_id)`), but
## every real door still called the two-argument form, so the law was inert in
## play: any NPC whose tree offered the hunt could hand it out.
##
## Round 75 wires the only door that KNOWS the body -- the dialogue action -- to
## pass the id the conversation was opened with, and this receipt proves it
## through the real DialogService and the real QuestService:
##   1 RECORD   services present, the shipped hunt resolves with its giver.
##   2 STANDIN  a stand-in NPC reusing the elder's tree is REFUSED, with words,
##              and no quest row is created.
##   3 RIGHT    the authored giver accepts it; the row is IN_PROGRESS at 0/10.
##   4 TURNWRONG a stand-in body cannot take the finished hunt back; the words
##              name the right body, and nothing is paid.
##   5 TURNRIGHT the authored turn-in body pays it exactly once.
##   6 NOGIVER  a quest with no authored giver is accepted from anybody (the
##              law must not invent a giver).
##   7 NOBODY   an action fired with NO conversation open passes nothing, so the
##              pre-round-75 door still works (negative control).
##
## Run: godot --headless --path game --script res://tests/test_giver_id_speech.gd
## Exit 0 = every leg held.

extends SceneTree

const QuestData = preload("res://core/schemas/quest_data.gd")

const HUNT: String = "quest_wolves_hunt"
const GIVER: String = "npc_village_elder"
const STANDIN: String = "npc_village_guard"
const GREETING: String = "village_elder_greeting"
const GIVE_QUEST: int = 1
const COMPLETE_QUEST: int = 2
const KILL: int = 0
const WOLF: String = "Wolf"
const WOLVES: int = 10
const STATE_IN_PROGRESS: int = 2
const STATE_COMPLETE: int = 3
const STATE_REWARDED: int = 4
## QoSService rate-limits accepts per player, so each leg takes its own hero.
const GAP_S: float = 0.4

var _pass: int = 0
var _fail: int = 0
var _qs: Node = null
var _ds: Node = null
var _dialog: Node = null
var _rewards: Array = []


func _init() -> void:
	call_deferred("_run")


func _check(cond: bool, what: String, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("PASS: %s" % what)
	else:
		_fail += 1
		print("FAIL: %s %s" % [what, detail])


func _on_rewarded(player_id: String, quest_id: String, rewards: Dictionary) -> void:
	_rewards.append({"player": player_id, "quest": quest_id})


func _state(pid: String, quest_id: String) -> int:
	var rows: Dictionary = _qs.get_player_quests(pid)
	if not rows.has(quest_id):
		return -1
	return int(rows[quest_id].get("state", -1))


func _quest_row(pid: String, quest_id: String) -> Dictionary:
	return _qs.get_player_quests(pid).get(quest_id, {})


func _run() -> void:
	await process_frame
	_qs = root.get_node_or_null("QuestService")
	_ds = root.get_node_or_null("DataService")
	_dialog = root.get_node_or_null("DialogService")
	_check(_qs != null and _ds != null, "QuestService + DataService present")
	_check(_dialog != null, "DialogService present")
	if _qs == null or _ds == null or _dialog == null:
		_finish()
		return
	if not _qs.has_method("accept_refusal") or not _qs.has_method("turn_in_refusal"):
		_check(false, "the refusal laws exist (round 74)")
		_finish()
		return
	_qs.quest_rewarded.connect(_on_rewarded)

	var hunt = _qs._load_quest_data(HUNT)
	_check(hunt != null and str(hunt.giver_npc_id) == GIVER,
		"RECORD the shipped hunt resolves with its authored giver",
		"giver=%s" % (str(hunt.giver_npc_id) if hunt else "<no record>"))

	await _leg_standin()
	await _leg_right()
	await _leg_turn_wrong()
	await _leg_turn_right()
	await _leg_no_giver()
	await _leg_nobody()
	_leg_journal(hunt)
	_finish()


## The door's own handle on the conversation: start, act, read.
func _open(npc_id: String) -> bool:
	return bool(_dialog.start_dialogue(npc_id, GREETING))


func _act(action_type: int, quest_id: String, pid: String) -> bool:
	return bool(_dialog.execute_action(action_type, {"quest_id": quest_id}, pid))


func _leg_standin() -> void:
	var pid := "giver_standin"
	_check(_open(STANDIN), "STANDIN a dialogue can be opened with the stand-in body")
	_check(str(_dialog._current_npc_id) == STANDIN,
		"STANDIN the service remembers who is speaking",
		"current=%s" % str(_dialog._current_npc_id))
	var accepted: bool = _act(GIVE_QUEST, HUNT, pid)
	var words := str(_qs.last_refusal)
	_check(not accepted, "STANDIN a stand-in NPC cannot hand out the elder's hunt")
	_check(words.contains("not offered here"),
		"STANDIN the refusal says it is not offered here", "words='%s'" % words)
	_check(_state(pid, HUNT) == -1, "STANDIN no quest row was created")
	_check(not _quest_row(pid, HUNT).has("objectives"), "STANDIN the log holds no hunt for this hero")
	_dialog.end_dialogue()
	_check(str(_dialog._current_npc_id) == "",
		"STANDIN ending the conversation forgets the speaker")
	await create_timer(GAP_S).timeout


func _leg_right() -> void:
	var pid := "giver_right"
	_check(_open(GIVER), "RIGHT the authored giver opens a dialogue")
	var accepted: bool = _act(GIVE_QUEST, HUNT, pid)
	_check(accepted, "RIGHT the authored giver hands the hunt over",
		"words='%s'" % str(_qs.last_refusal))
	_check(_state(pid, HUNT) == STATE_IN_PROGRESS,
		"RIGHT the hunt is IN_PROGRESS", "state=%d" % _state(pid, HUNT))
	var objectives: Array = _quest_row(pid, HUNT).get("objectives", [])
	_check(objectives.size() > 0 and int(objectives[0].get("current", -1)) == 0,
		"RIGHT its first objective starts at 0")
	_dialog.end_dialogue()
	# Finish the work through the real progress door.
	for i in range(WOLVES):
		_qs.update_quest_progress(pid, KILL, WOLF, 1)
	_check(_state(pid, HUNT) == STATE_COMPLETE,
		"RIGHT ten wolves complete it", "state=%d" % _state(pid, HUNT))
	await create_timer(GAP_S).timeout


func _leg_turn_wrong() -> void:
	var pid := "giver_right"
	var before := _rewards.size()
	_check(_open(STANDIN), "TURNWRONG a stand-in body opens the same tree")
	var turned: bool = _act(COMPLETE_QUEST, HUNT, pid)
	var words := str(_qs.last_refusal)
	_check(not turned, "TURNWRONG a stand-in body cannot take the hunt back")
	_check(words.contains("Take this back to"),
		"TURNWRONG the refusal names the right body", "words='%s'" % words)
	_check(words.contains("Village Elder") or words.contains("Elder"),
		"TURNWRONG the right body is named in words a player can read",
		"words='%s'" % words)
	_check(_state(pid, HUNT) == STATE_COMPLETE,
		"TURNWRONG the quest stays COMPLETE, unpaid", "state=%d" % _state(pid, HUNT))
	_check(_rewards.size() == before, "TURNWRONG a refused turn-in pays nothing")
	_dialog.end_dialogue()
	await create_timer(GAP_S).timeout


func _leg_turn_right() -> void:
	var pid := "giver_right"
	var before := _rewards.size()
	_check(_open(GIVER), "TURNRIGHT the authored body opens its tree")
	var turned: bool = _act(COMPLETE_QUEST, HUNT, pid)
	_check(turned, "TURNRIGHT the authored body takes the hunt back",
		"words='%s'" % str(_qs.last_refusal))
	await process_frame
	_check(_state(pid, HUNT) == STATE_REWARDED,
		"TURNRIGHT the hunt is paid", "state=%d" % _state(pid, HUNT))
	_check(_rewards.size() == before + 1,
		"TURNRIGHT exactly one reward event", "events=%d" % (_rewards.size() - before))
	_dialog.end_dialogue()
	await create_timer(GAP_S).timeout


## A quest that authors no giver must stay acceptable from any body: the law
## checks the giver only when the record has one.
func _leg_no_giver() -> void:
	var quest := QuestData.new()
	quest.id = "quest_giver_probe_free"
	quest.display_name = "Free Standing Errand"
	quest.quest_type = QuestData.QuestType.SIDE
	quest.giver_npc_id = ""
	quest.turn_in_npc_id = ""
	quest.objectives = [{"id": "o1", "type": QuestData.ObjectiveType.KILL, "target": "Probe Wolf", "count": 1}]
	_ds._quests[quest.id] = quest
	var pid := "giver_free"
	_check(_open(STANDIN), "NOGIVER a stand-in body opens a tree")
	var accepted: bool = _act(GIVE_QUEST, quest.id, pid)
	_check(accepted, "NOGIVER a giverless quest is accepted from any body",
		"words='%s'" % str(_qs.last_refusal))
	_check(_state(pid, quest.id) == STATE_IN_PROGRESS,
		"NOGIVER its row is IN_PROGRESS", "state=%d" % _state(pid, quest.id))
	_dialog.end_dialogue()
	await create_timer(GAP_S).timeout


## The negative control: an action fired with no conversation open passes no
## giver, exactly as every door did before round 75.
func _leg_nobody() -> void:
	var pid := "giver_nobody"
	var accepted: bool = _act(GIVE_QUEST, HUNT, pid)
	_check(accepted, "NOBODY an action with no speaker passes nothing and still works",
		"words='%s'" % str(_qs.last_refusal))
	_check(_state(pid, HUNT) == STATE_IN_PROGRESS,
		"NOBODY the hunt is accepted", "state=%d" % _state(pid, HUNT))


## The journal is a list, not a shop: it must not accept a quest that names a
## giver, or the dialogue door's law is bypassed from a menu.
func _leg_journal(hunt) -> void:
	var Journal = load("res://ui/components/quest_ui.gd")
	_check(Journal != null, "JOURNAL the journal script resolves")
	if Journal == null or hunt == null:
		return
	var available := int(QuestData.QuestState.AVAILABLE)
	var complete := int(QuestData.QuestState.COMPLETE)
	var in_progress := int(QuestData.QuestState.IN_PROGRESS)
	var hunt_action: String = Journal.journal_action(hunt, available)
	_check(hunt_action.begins_with("giver:"),
		"JOURNAL the hunt names its giver instead of offering a button",
		"action='%s'" % hunt_action)
	_check(hunt_action.contains("Elder"),
		"JOURNAL the giver is named in words", "action='%s'" % hunt_action)
	_check(Journal.journal_action(hunt, complete).begins_with("turn_in:"),
		"JOURNAL a finished hunt says who takes it back")
	_check(Journal.journal_action(hunt, in_progress) == "abandon",
		"JOURNAL a quest in progress can still be abandoned")
	var free = _ds._quests.get("quest_giver_probe_free")
	_check(free != null and Journal.journal_action(free, available) == "accept",
		"JOURNAL a giverless quest keeps its button")
	_check(free != null and Journal.journal_action(free, complete) == "turn_in",
		"JOURNAL a giverless finished quest can be turned in from the journal")
	_check(Journal.journal_action(null, available) == "",
		"JOURNAL a missing record asks for nothing")


func _finish() -> void:
	print("--- GIVER ID SPEECH: %d passed, %d failed ---" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
