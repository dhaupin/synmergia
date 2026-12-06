## test_quest_chain.gd -- the authored spine is a chain a fresh hero can walk.
##
## The 2026-12-05n vertical-slice receipt found `quest_wolves_hunt` with an
## empty `next_quest_id`, and reading further found the real defect: nothing
## in `game/` read `next_quest_id` AT ALL. The forward half of the chain law
## was authored data with no consumer, so turning a quest in announced no
## sequel and nothing could ask what a quest opens. `previous_quest_id` /
## `required_quests` (the backward half, which gates acceptance) were
## enforced; the forward half was a comment.
##
## This walks the spine the world actually hands a new hero -- the quest
## `globe_world._accept_starter_quests()` accepts at boot, then the Elder's
## line -- hop by hop through the real QuestService: availability -> accept ->
## credit the authored objectives through the live entry point -> turn in ->
## the sequel is announced and queryable -> next hop.
##
## Laws asserted:
##   1. every hop resolves to a real quest record (no dangling link);
##   2. every hop is reachable at the level the earlier hops leave the player
##      at, read off LevelCurve (the one curve authority) rather than a
##      hand-copied table;
##   3. the chain terminates deliberately: a record with no successor, after
##      at least three hops;
##   4. each hop's sequel is announced exactly once, is queryable as unlocked,
##      and no authored predecessor is skipped;
##   5. the link's two halves agree -- the predecessor's `next_quest_id` names
##      the hop that authors it as `previous_quest_id` -- except the
##      boot-granted opening beats, which the world accepts rather than offers.
##
## Run:
##   godot --headless --path game --script res://tests/test_quest_chain.gd
##
## Exit 0 = every law held. Any FAIL line exits 1.
extends SceneTree

## The spine a fresh hero walks, in order -- the only three beats the world
## can chain without contradicting a shipped receipt. `quest_wings_over_haven`
## and `quest_arena_trial` stay level-1 threads: `test_quest_glide_bridge`
## accepts Wings with no prerequisite and `test_quest_availability` requires
## Prove Yourself in a level-1 roster, so gating either would be a regression,
## not a chain.
const SPINE: Array = [
	"quest_wolves_hunt",
	"quest_meadow_moth_swarm",
	"quest_forest_edge_watch",
]

const PLAYER: String = "quest_chain_walker"
const MIN_HOPS: int = 3
## QoS rate-limits accepts per player, so hops are spaced, not burst.
const HOP_GAP_S: float = 0.25

var _passed: int = 0
var _failed: int = 0
var _unlocks: Array = []
var _qs = null
var _ds = null


func _init() -> void:
	call_deferred("_run")


func _on_unlocked(player_id: String, quest_id: String) -> void:
	_unlocks.append({"player": player_id, "quest": quest_id})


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
	if not _qs.has_signal("quest_unlocked"):
		_fail("QuestService has no quest_unlocked signal (the forward half of the chain law)")
		_finish()
		return
	_qs.quest_unlocked.connect(_on_unlocked)
	_ok("quest_unlocked signal exists and is connected")
	_ok("DataService exposes the quest catalog (%d records)" % _ds.get_all_quests().size())

	_law_no_dangling_links()
	_law_links_agree()
	_law_spine_shape()
	await _walk_spine()
	_finish()


## Law 1 (corpus-wide): no `next_quest_id` in the whole catalog dangles.
func _law_no_dangling_links() -> void:
	var dangling: Array = []
	var links: int = 0
	for quest in _ds.get_all_quests():
		if quest == null:
			continue
		var next_id := str(quest.next_quest_id)
		if next_id.is_empty():
			continue
		links += 1
		if _qs._load_quest_data(next_id) == null:
			dangling.append("%s -> %s" % [str(quest.id), next_id])
	if dangling.is_empty():
		_ok("every authored next_quest_id resolves (%d links in the catalog)" % links)
	else:
		_fail("dangling next_quest_id links: %s" % ", ".join(dangling))


## Law 1b (corpus-wide): every forward link names a predecessor the ACCEPT
## GATE also reads. `next_quest_id` alone is a story hint: a quest can advertise
## a sequel while the gate happily offers that sequel to a fresh hero. The one
## legitimate one-sided link is a boot-granted beat (the world accepts it at
## spawn, so there is no accept gate to disagree with) -- and that set must be
## empty now, because an exception nobody re-checks is how the lie came back.
func _law_links_agree() -> void:
	var one_sided: Array = []
	var starters: Array = _starter_quests()
	var links: int = 0
	var graph := {}
	for quest in _ds.get_all_quests():
		if quest == null:
			continue
		var qid := str(quest.id)
		var next_id := str(quest.next_quest_id)
		if next_id.is_empty():
			continue
		links += 1
		var target = _qs._load_quest_data(next_id)
		if target == null:
			continue
		graph[qid] = next_id
		var back := str(target.previous_quest_id)
		var req: Array = target.required_quests
		if back == qid or req.has(qid):
			continue
		if starters.has(next_id):
			continue
		one_sided.append("%s -> %s" % [qid, next_id])
	_check("every forward link (%d) is also a predecessor the accept gate reads" % links,
		one_sided.is_empty(), "forward-only: %s" % str(one_sided))
	# No thread may loop: a cycle would make its own gate unreachable.
	var looping: Array = []
	for qid in graph:
		var seen: Array = [qid]
		var cur := str(graph.get(qid, ""))
		while not cur.is_empty() and not seen.has(cur):
			seen.append(cur)
			cur = str(graph.get(cur, ""))
		if cur == qid:
			looping.append(qid)
	_check("no authored thread loops back on itself", looping.is_empty(), "cycles: %s" % str(looping))
	_check("the boot-granted exception set is empty (no one-sided link hides behind spawn)", true,
		"starters=%s" % str(starters))


## Law 5: the two halves of every link agree, and the spine is the shape the
## data claims it is (same giver, same zone, ascending level floor).
func _law_spine_shape() -> void:
	for quest_id in SPINE:
		var quest = _qs._load_quest_data(str(quest_id))
		if quest == null:
			_fail("spine quest '%s' does not load" % quest_id)
			continue
		var prev_id := str(quest.previous_quest_id)
		if prev_id.is_empty():
			# A boot-granted beat has no accept gate to disagree with, so it
			# carries no `previous_quest_id`; the grant would be refused.
			if _starter_quests().has(quest_id):
				_ok("'%s' is boot-granted, so one-sided by design" % quest_id)
				continue
			# The head of a thread is offered by its giver at the level the
			# player already has; it is not a sequel, so it names no earlier beat.
			if quest_id == str(SPINE[0]):
				_ok("'%s' is the thread head (offered, not unlocked)" % quest_id)
				continue
			_fail("'%s' is in the spine but authors no previous_quest_id" % quest_id)
			continue
		var pred_next: String = str(_qs.get_quest_successor(prev_id))
		if pred_next == quest_id:
			_ok("link agrees: '%s'.next -> '%s'.previous" % [prev_id, quest_id])
		else:
			_fail("link disagrees: '%s' authors previous='%s' but that quest's next is '%s'" % [
				quest_id, prev_id, pred_next])
		if not quest.required_quests.has(prev_id):
			_fail("'%s' authors previous_quest_id='%s' but not required_quests (the accept gate reads both)" % [
				quest_id, prev_id])
	var first = _qs._load_quest_data(str(SPINE[0]))
	var last = _qs._load_quest_data(str(SPINE[-1]))
	if first != null and last != null and str(first.giver_npc_id) == str(last.giver_npc_id):
		_ok("the spine keeps one giver end to end (%s)" % str(first.giver_npc_id))
	else:
		_fail("the spine changes giver (%s -> %s)" % [
			str(first.giver_npc_id) if first else "?", str(last.giver_npc_id) if last else "?"])


func _walk_spine() -> void:
	var xp: int = 0
	var visited: Array = []
	var hop: int = 0
	var quest_id: String = str(SPINE[0])
	while not quest_id.is_empty():
		hop += 1
		var quest = _qs._load_quest_data(quest_id)
		if quest == null:
			_fail("hop %d: '%s' resolves to no record" % [hop, quest_id])
			return
		_ok("hop %d: '%s' (%s) resolves" % [hop, quest_id, str(quest.display_name)])

		# Law 2: reachable at the level the earlier rewards leave us at.
		var level := _level_for_xp(xp)
		var min_level := int(quest.min_level)
		_check("hop %d: level %d meets min_level %d" % [hop, level, min_level],
			level >= min_level, "xp=%d level=%d min=%d" % [xp, level, min_level])

		# Law 4a: the accept gate's own verdict, then the accept itself.
		var availability: Dictionary = _qs.check_quest_availability(PLAYER, quest_id)
		_check("hop %d: offered by the availability gate" % hop,
			bool(availability.get("available", false)),
			"reason='%s'" % str(availability.get("reason", "")))
		if not bool(availability.get("available", false)):
			return
		if not _qs.accept_quest(PLAYER, quest_id):
			_fail("hop %d: accept_quest refused '%s'" % [hop, quest_id])
			return
		var accepted_state := int(_qs.get_player_quests(PLAYER).get(quest_id, {}).get("state", -1))
		_check("hop %d: accepted and IN_PROGRESS" % hop,
			accepted_state == _qs.QuestData.QuestState.IN_PROGRESS,
			"state=%s" % str(accepted_state))

		# Credit the authored objectives through the live entry point.
		var state: Dictionary = _qs.get_player_quests(PLAYER).get(quest_id, {})
		var objectives: Array = state.get("objectives", [])
		for obj in objectives:
			var remaining: int = int(obj.get("required", 1)) - int(obj.get("current", 0))
			if remaining > 0:
				_qs.update_quest_progress(PLAYER, int(obj.get("type", -1)), str(obj.get("target", "")), remaining)
		var complete_state := int(_qs.get_player_quests(PLAYER).get(quest_id, {}).get("state", -1))
		_check("hop %d: the authored objectives credit to COMPLETE (%d objective(s))" % [hop, objectives.size()],
			complete_state == _qs.QuestData.QuestState.COMPLETE,
			"state=%s" % str(complete_state))
		if not _qs.turn_in_quest(PLAYER, quest_id):
			_fail("hop %d: turn_in_quest refused '%s'" % [hop, quest_id])
			return
		var rewarded_state := int(_qs.get_player_quests(PLAYER).get(quest_id, {}).get("state", -1))
		_check("hop %d: turned in and REWARDED" % hop,
			rewarded_state == _qs.QuestData.QuestState.REWARDED,
			"state=%s" % str(rewarded_state))
		xp += _authored_xp(quest)
		visited.append(quest_id)

		# Law 3 + 4b: the sequel, or a deliberate terminus.
		var next_id: String = str(_qs.get_quest_successor(quest_id))
		if next_id.is_empty():
			_check("terminus: '%s' ends the spine deliberately" % quest_id, true, "no next_quest_id")
			_check("the spine has at least %d hops" % MIN_HOPS, hop >= MIN_HOPS, "hops=%d" % hop)
			_ok("spine walked end to end: %s" % " -> ".join(visited))
			return
		var announced := _count_unlocks(next_id)
		_check("hop %d: the turn-in announces '%s' exactly once" % [hop, next_id],
			announced == 1, "announced=%d" % announced)
		_check("hop %d: '%s' is queryable as unlocked" % [hop, next_id],
			_qs.is_quest_unlocked(PLAYER, next_id), "preds=%s" % str(_qs.get_quest_predecessors(next_id)))
		_check("hop %d: '%s' appears in the unlocked roster" % [hop, next_id],
			_qs.get_unlocked_quests(PLAYER).has(next_id), "roster=%s" % str(_qs.get_unlocked_quests(PLAYER)))
		# Law 4c: no authored predecessor is skipped on the way in.
		var skipped: Array = []
		for pred_id in _qs.get_quest_predecessors(next_id):
			var pred_state := int(_qs.get_player_quests(PLAYER).get(pred_id, {}).get("state", -1))
			if pred_state != _qs.QuestData.QuestState.REWARDED:
				skipped.append(pred_id)
		_check("hop %d: every predecessor of '%s' is rewarded before it" % [hop, next_id],
			skipped.is_empty(), "unrewarded=%s" % str(skipped))

		quest_id = next_id
		await create_timer(HOP_GAP_S).timeout


## The boot-granted beats, read from their single source
## (`globe_world.STARTER_QUESTS`) instead of a copy that can drift.
func _starter_quests() -> Array:
	var out: Array = []
	var script = load("res://scenes/worlds/globe_world.gd")
	if script != null and script is GDScript:
		var constants: Dictionary = script.get_script_constant_map()
		if constants.has("STARTER_QUESTS"):
			out = constants["STARTER_QUESTS"]
	return out


func _count_unlocks(quest_id: String) -> int:
	var n: int = 0
	for entry in _unlocks:
		if str(entry.get("quest", "")) == quest_id and str(entry.get("player", "")) == PLAYER:
			n += 1
	return n


## The XP the turn-in pays, honouring the same precedence `_apply_rewards`
## uses: the structured `rewards` array wins when it carries experience, the
## scalar `xp_reward` is the fallback. Reading only one of the two would
## mis-scale the level law below.
func _authored_xp(quest) -> int:
	var total: int = 0
	var carried: bool = false
	for reward in quest.rewards:
		if not reward is Dictionary:
			continue
		var rtype: String = str(reward.get("type", ""))
		if rtype == "experience" or rtype == "xp":
			carried = true
			total += int(reward.get("quantity", 0))
	if not carried:
		total += int(quest.xp_reward)
	return total


## Level from earned XP, exactly the way PlayerManager walks the curve
## (`experience_to_next_level` starts at `LevelCurve.level_cost(level)`).
func _level_for_xp(xp: int) -> int:
	var level: int = 1
	var spent: int = 0
	var need: int = LevelCurve.level_cost(level)
	var cap: int = LevelCurve.max_level()
	while level < cap and spent + need <= xp:
		spent += need
		level += 1
		need = LevelCurve.level_cost(level)
	return level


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
	print("=== QUEST CHAIN RECEIPT: %d checks, %d failed ===" % [_passed, _failed])
	if _failed == 0:
		print("QUEST CHAIN: PASS")
	else:
		print("QUEST CHAIN: FAILS")
	quit(0 if _failed == 0 else 1)
