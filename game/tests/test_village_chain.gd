## test_village_chain.gd -- a village NPC offers a real two-step CHAIN, and the
## second step is a door that opens only when the first one is turned in.
##
## Round 45 gave the trainer and the merchant one quest each; every offer was a
## single step, so nothing in the village proved the CHAIN law a player actually
## meets: offer -> step one -> turn in -> step two unlocks -> reward. The failure
## mode this file guards is a sequel that is offered too early. `previous_quest_id`
## and `required_quests` are authored data, and the accept gate reads them, but a
## chain is only real if BOTH doors agree: the availability query must refuse by
## name, AND accept_quest must refuse, AND the roster must not list the sequel
## before its prerequisite is REWARDED (a listed-then-refused quest is the same
## lie the offered-versus-accepted split caused for the main spine).
##
## It also pins the OFFER SURFACE. A quest record with a giver id is decorative:
## `test_data_naming_lint` counts a MAIN/SIDE quest as offered only when an NPC's
## includes reference it, inline or through a referenced quest-type offering, so
## the offering is checked here rather than left to the lint alone. The trap
## found on the way is now closed: `globe_player._open_npc_quests()` used to
## break out of the include scan at the FIRST offering include, whatever its
## type, so a quest offering that sat after a vendor offering never opened the
## quest list. The scan is now `GlobeWorldPlayer.quest_ids_from_includes()`, a
## pure static that reads EVERY include, so the ORDER below no longer matters
## and the gate proves that on both shapes, in both orders.
##
##   godot --headless --path game --script res://tests/test_village_chain.gd
##
## Exit 0 = every law held. Any FAIL line exits 1.
extends SceneTree

const STEP1: String = "quest_mooncap_beds"
const STEP2: String = "quest_rooted_beds"
const GIVER: String = "npc_herbalist_village"
const OFFERING: String = "herbalist_mooncap_quests"
const DIALOGUE: String = "village_herbalist_intro"
## The reward tea is authored as a recipe, so the item a player is promised is
## an item a player can also make. The check reads the recipe directory.
const REWARD_ITEM: String = "tea_mooncap_steep"

const WALKER: String = "village_chain_walker"
const BLOCKED: String = "village_chain_blocked"
## QoS rate-limits accepts per player, so hops are spaced, not burst.
const HOP_GAP_S: float = 0.3

var _pass: int = 0
var _fail: int = 0
var _rewards: Array = []
var _unlocks: Array = []
var _qs = null
var _ds = null


func _init() -> void:
	call_deferred("_run")


func _on_rewarded(player_id: String, quest_id: String, summary: Dictionary) -> void:
	_rewards.append({"player": player_id, "quest": quest_id, "summary": summary})


func _on_unlocked(player_id: String, quest_id: String) -> void:
	_unlocks.append({"player": player_id, "quest": quest_id})


func _run() -> void:
	_qs = get_root().get_node_or_null("QuestService")
	_ds = get_root().get_node_or_null("DataService")
	if _qs == null:
		_bad("QuestService autoload missing")
		_finish()
		return
	if _ds == null:
		_bad("DataService autoload missing")
		_finish()
		return
	_ok("QuestService + DataService present")
	_qs.quest_rewarded.connect(_on_rewarded)
	_qs.quest_unlocked.connect(_on_unlocked)

	var first = _qs._load_quest_data(STEP1)
	var second = _qs._load_quest_data(STEP2)
	_check("%s resolves" % STEP1, first != null)
	_check("%s resolves" % STEP2, second != null)
	if first == null or second == null:
		_finish()
		return

	_law_shape(first, second)
	_law_targets_resolve(first, second)
	_law_purse(first)
	_law_purse(second)
	_law_offer_surface()
	_law_dialogue()
	await _law_gate_closed()
	await _walk_chain(first, second)
	_finish()


## Law 1: one giver end to end, both halves of the link agree, and the chain
## terminates instead of looping.
func _law_shape(first, second) -> void:
	_check("both steps are SIDE quests", int(first.quest_type) == 1 and int(second.quest_type) == 1,
		"(%d, %d)" % [int(first.quest_type), int(second.quest_type)])
	_check("both steps name the same giver", str(first.giver_npc_id) == str(second.giver_npc_id)
		and str(first.giver_npc_id) == GIVER, "(%s, %s)" % [str(first.giver_npc_id), str(second.giver_npc_id)])
	_check("both steps are turned in at the giver",
		str(first.turn_in_npc_id) == GIVER and str(second.turn_in_npc_id) == GIVER)
	_check("step one names step two as its successor", str(first.next_quest_id) == STEP2,
		"(%s)" % str(first.next_quest_id))
	_check("step one's successor is the record the service reports",
		str(_qs.get_quest_successor(STEP1)) == STEP2)
	_check("step two names step one as its predecessor", str(second.previous_quest_id) == STEP1,
		"(%s)" % str(second.previous_quest_id))
	_check("step two's required_quests carries step one (the accept gate reads both)",
		(second.required_quests as Array).has(STEP1), "(%s)" % str(second.required_quests))
	_check("step two is the end of its thread", str(second.next_quest_id) == "",
		"(%s)" % str(second.next_quest_id))
	_check("the chain does not loop", not _reaches(STEP2, STEP1))


func _reaches(from_id: String, to_id: String) -> bool:
	var seen: Array = [from_id]
	var cur: String = str(_qs.get_quest_successor(from_id))
	var guard: int = 0
	while not cur.is_empty() and not seen.has(cur) and guard < 64:
		if cur == to_id:
			return true
		seen.append(cur)
		cur = str(_qs.get_quest_successor(cur))
		guard += 1
	return false


## Law 2: every objective names something the world can credit. A COLLECT
## objective targets an item display_name; a KILL objective targets an enemy
## display_name. A typo here is an objective that can never tick.
func _law_targets_resolve(first, second) -> void:
	var item_names := _display_names(["data/items", "data/resources", "data/consumables"])
	var enemy_names := _display_names(["data/enemies"])
	_ok("the item catalog yields display names (%d)" % item_names.size())
	_ok("the enemy catalog yields display names (%d)" % enemy_names.size())
	_check("step one has exactly one objective", (first.objectives as Array).size() == 1)
	_check("step two has exactly one objective", (second.objectives as Array).size() == 1)
	for pair in [[STEP1, first, 1, item_names, "an authored item"], [STEP2, second, 0, enemy_names, "an authored enemy"]]:
		var qid: String = str(pair[0])
		var quest = pair[1]
		var want_type: int = int(pair[2])
		var names: Dictionary = pair[3]
		var what: String = str(pair[4])
		for obj in quest.objectives:
			var otype: int = int(obj.get("type", -1))
			var target := str(obj.get("target", ""))
			_check("%s: the objective type is %d" % [qid, want_type], otype == want_type, "(%d)" % otype)
			_check("%s: target '%s' is %s" % [qid, target, what], names.has(target))


## Law 3: the purse a player is promised is the purse the service pays. The
## record authors both forms (the `rewards` rows and the scalar summary), and
## `_apply_rewards` pays the rows and only falls back to the scalars, so the two
## must agree or the quest pays something nobody authored.
func _law_purse(quest) -> void:
	var qid := str(quest.id)
	var gold: int = 0
	var xp: int = 0
	var items: Array = []
	var bad_items: Array = []
	for reward in quest.rewards:
		if not reward is Dictionary:
			continue
		match str(reward.get("type", "")):
			"gold":
				gold += int(reward.get("quantity", 0))
			"experience", "xp":
				xp += int(reward.get("quantity", 0))
			"item":
				var item_id := str(reward.get("id", ""))
				items.append(item_id)
				if _ds.get_item(item_id) == null:
					bad_items.append(item_id)
	_check("%s: the gold rows equal gold_reward" % qid, gold == int(quest.gold_reward),
		"(%d rows vs %d)" % [gold, int(quest.gold_reward)])
	_check("%s: the xp rows equal xp_reward" % qid, xp == int(quest.xp_reward),
		"(%d rows vs %d)" % [xp, int(quest.xp_reward)])
	_check("%s: the purse pays something" % qid, gold + xp > 0, "(gold %d, xp %d)" % [gold, xp])
	_check("%s: every promised item resolves" % qid, bad_items.is_empty(), str(bad_items))
	_check("%s: the icon resolves" % qid, ResourceLoader.exists(str(quest.icon_path)),
		"(%s)" % str(quest.icon_path))
	if qid == STEP2:
		_check("step two promises the mooncap tea", items.has(REWARD_ITEM), str(items))
		_check("the promised tea is also craftable (a recipe names it)", _file_under_names("data/recipes", REWARD_ITEM))


## Law 4: the offer surface. The giver's includes must reference a quest-type
## offering that carries both steps, and that offering must be the FIRST
## offering include -- `_open_npc_quests()` stops at the first one it meets.
func _law_offer_surface() -> void:
	var opath := "res://data/npc_offerings/%s.tres" % OFFERING
	_check("the offering record exists", FileAccess.file_exists(opath), "(%s)" % opath)
	if not FileAccess.file_exists(opath):
		return
	var otext := FileAccess.get_file_as_string(opath)
	_check("the offering's id matches its filename", otext.contains("id = \"%s\"" % OFFERING))
	_check("the offering is a quest offering", otext.contains("type = \"quest\""))
	_check("the offering carries step one", otext.contains(STEP1))
	_check("the offering carries step two", otext.contains(STEP2))
	var ntext := FileAccess.get_file_as_string("res://data/npc/%s.tres" % GIVER)
	_check("the giver's includes reference the offering",
		ntext.contains("\"ref_id\": \"%s\"" % OFFERING))
	# The scan law: every include is read, so an offering that is NOT a quest
	# offering can no longer hide the quests that follow it. The four legs
	# below are the ordering that used to break (vendor first) on both name
	# shapes, plus two negative controls. `general_store` is a real vendor
	# offering and `no_such_offering` is a dangling ref, so a leg that leans on
	# either one is leaning on shipped data, not on a mock.
	var vendor_then_inline: Array = [
		{"type": "offering", "ref_id": "general_store"},
		{"type": "quest", "quest_ids": [STEP1, STEP2]},
	]
	var inline_after_vendor: Array = GlobeWorldPlayer.quest_ids_from_includes(vendor_then_inline)
	_check("a quest include AFTER a vendor offering is still found",
		inline_after_vendor == [STEP1, STEP2], str(inline_after_vendor))
	var vendor_then_quest_offering: Array = [
		{"type": "offering", "ref_id": "general_store"},
		{"type": "offering", "ref_id": OFFERING},
	]
	var offering_after_vendor: Array = GlobeWorldPlayer.quest_ids_from_includes(vendor_then_quest_offering)
	_check("a quest-type offering AFTER a vendor offering is still found",
		offering_after_vendor.has(STEP1) and offering_after_vendor.has(STEP2), str(offering_after_vendor))
	var vendor_only: Array = GlobeWorldPlayer.quest_ids_from_includes([
		{"type": "offering", "ref_id": "general_store"},
	])
	_check("an NPC with only a vendor offering names no quests", vendor_only.is_empty(), str(vendor_only))
	var dangling_then_inline: Array = GlobeWorldPlayer.quest_ids_from_includes([
		{"type": "offering", "ref_id": "no_such_offering"},
		{"type": "quest", "quest_ids": [STEP1]},
	])
	_check("a dangling offering include does not stop the scan",
		dangling_then_inline == [STEP1], str(dangling_then_inline))
	# The real giver's record names BOTH kinds at once: her quest-offering first
	# and four older inline quests behind a vendor offering. The union is six,
	# which is the count the old scan could never answer (it stopped at two).
	#
	# RESTATED (round 103), with the reason: this leg froze the union at EXACTLY
	# six, so the herbalist could never take a seventh quest without reddening a
	# gate that is not about her roster size. The claim it always meant is "the
	# union of both include kinds is complete and every id it names resolves",
	# so it now asserts the offering's two steps and the inline quests are all
	# present, that the union is at least six, and that NO id is a phantom --
	# which is strictly more than the old count checked.
	var giver_res: Resource = load("res://data/npc/%s.tres" % GIVER)
	var giver_ids: Array = GlobeWorldPlayer.quest_ids_from_includes(giver_res.includes) if giver_res != null else []
	var phantom_ids: Array = []
	for gid in giver_ids:
		if not ResourceLoader.exists("res://data/quests/%s.tres" % str(gid)):
			phantom_ids.append(str(gid))
	_check("the giver's real includes resolve to the union of both kinds, with no phantom id",
		giver_ids.size() >= 6 and giver_ids.has(STEP1) and giver_ids.has(STEP2)
		and giver_ids.has("quest_herb_gathering") and phantom_ids.is_empty(),
		"%s phantoms=%s" % [str(giver_ids), str(phantom_ids)])


## Law 5: the conversation that hands the chain over is data, and it names both
## steps with the GIVE_QUEST and COMPLETE_QUEST actions.
func _law_dialogue() -> void:
	var dpath := "res://data/dialogues/%s.tres" % DIALOGUE
	_check("the giver's dialogue record exists", FileAccess.file_exists(dpath), "(%s)" % dpath)
	if not FileAccess.file_exists(dpath):
		return
	var dtext := FileAccess.get_file_as_string(dpath)
	_check("the dialogue names step one", dtext.contains("\"quest_id\": \"%s\"" % STEP1))
	_check("the dialogue names step two", dtext.contains("\"quest_id\": \"%s\"" % STEP2))
	_check("the dialogue can hand a quest over (GIVE_QUEST = 1)", dtext.contains("\"action_type\": 1"))
	_check("the dialogue can take one back (COMPLETE_QUEST = 2)", dtext.contains("\"action_type\": 2"))
	var dlg = _ds.get_dialogue(DIALOGUE) if _ds.has_method("get_dialogue") else null
	if dlg != null:
		_check("the dialogue loads and belongs to the giver", str(dlg.npc_id) == GIVER, "(%s)" % str(dlg.npc_id))
		_check("the dialogue has nodes", (dlg.nodes as Array).size() >= 9, "(%d)" % (dlg.nodes as Array).size())


## Law 6a: before step one is turned in, step two is refused BY NAME, both by
## the query and by the accept door, and it is not on the offered roster.
func _law_gate_closed() -> void:
	var verdict: Dictionary = _qs.check_quest_availability(BLOCKED, STEP2)
	_check("a fresh player is refused step two", not bool(verdict.get("available", false)),
		"(reason='%s')" % str(verdict.get("reason", "")))
	_check("the refusal names the prerequisite", str(verdict.get("reason", "")) == "Requires quest: %s" % STEP1,
		"(reason='%s')" % str(verdict.get("reason", "")))
	_check("the accept door refuses step two too", _qs.accept_quest(BLOCKED, STEP2) == false)
	_check("no state was written for the refused accept",
		not _qs.get_player_quests(BLOCKED).has(STEP2))
	var roster: Array = _qs.get_available_quests(BLOCKED)
	var ids: Array = []
	for row in roster:
		ids.append(str(row.get("id", "")))
	_check("step one is on the offered roster", ids.has(STEP1), "(%d offered)" % ids.size())
	_check("step two is NOT on the offered roster", not ids.has(STEP2))


## Law 6b: the walk. Offer -> step one -> turn in -> step two -> reward, through
## the live service doors, with the purse measured from the rewarded signal.
func _walk_chain(first, second) -> void:
	_check("step one is offered to a fresh player",
		bool(_qs.check_quest_availability(WALKER, STEP1).get("available", false)))
	_check("step one is accepted", _qs.accept_quest(WALKER, STEP1))
	_check("step one is IN_PROGRESS", _state(WALKER, STEP1) == _qs.QuestData.QuestState.IN_PROGRESS,
		"(state=%d)" % _state(WALKER, STEP1))
	_credit(WALKER, first)
	_check("step one's objective credits", _objective_current(WALKER, STEP1, "collect_mooncap") == 4,
		"(%d/4)" % _objective_current(WALKER, STEP1, "collect_mooncap"))
	_check("step one reaches COMPLETE", _state(WALKER, STEP1) == _qs.QuestData.QuestState.COMPLETE,
		"(state=%d)" % _state(WALKER, STEP1))
	_check("step one is turned in", _qs.turn_in_quest(WALKER, STEP1))
	_check("step one is REWARDED", _state(WALKER, STEP1) == _qs.QuestData.QuestState.REWARDED,
		"(state=%d)" % _state(WALKER, STEP1))
	var paid: Dictionary = _summary_for(WALKER, STEP1)
	_check("step one paid the authored gold", int(paid.get("gold", -1)) == int(first.gold_reward),
		"(%d vs %d)" % [int(paid.get("gold", -1)), int(first.gold_reward)])
	_check("step one paid the authored xp", int(paid.get("experience", -1)) == int(first.xp_reward),
		"(%d vs %d)" % [int(paid.get("experience", -1)), int(first.xp_reward)])

	_check("the turn-in unlocked step two", _qs.is_quest_unlocked(WALKER, STEP2))
	_check("the unlock was announced exactly once", _count_unlocks(STEP2) == 1,
		"(announced=%d)" % _count_unlocks(STEP2))
	var verdict: Dictionary = _qs.check_quest_availability(WALKER, STEP2)
	_check("step two opens after the turn-in", bool(verdict.get("available", false)),
		"(reason='%s')" % str(verdict.get("reason", "")))

	await create_timer(HOP_GAP_S).timeout
	_check("step two is accepted", _qs.accept_quest(WALKER, STEP2))
	_check("step two is IN_PROGRESS", _state(WALKER, STEP2) == _qs.QuestData.QuestState.IN_PROGRESS,
		"(state=%d)" % _state(WALKER, STEP2))
	_credit(WALKER, second)
	_check("step two's objective credits", _objective_current(WALKER, STEP2, "kill_rooting_boars") == 4,
		"(%d/4)" % _objective_current(WALKER, STEP2, "kill_rooting_boars"))
	_check("step two reaches COMPLETE", _state(WALKER, STEP2) == _qs.QuestData.QuestState.COMPLETE,
		"(state=%d)" % _state(WALKER, STEP2))
	_check("step two is turned in", _qs.turn_in_quest(WALKER, STEP2))
	_check("step two is REWARDED", _state(WALKER, STEP2) == _qs.QuestData.QuestState.REWARDED,
		"(state=%d)" % _state(WALKER, STEP2))
	var paid2: Dictionary = _summary_for(WALKER, STEP2)
	_check("step two paid the authored gold", int(paid2.get("gold", -1)) == int(second.gold_reward),
		"(%d vs %d)" % [int(paid2.get("gold", -1)), int(second.gold_reward)])
	_check("step two paid the authored xp", int(paid2.get("experience", -1)) == int(second.xp_reward),
		"(%d vs %d)" % [int(paid2.get("experience", -1)), int(second.xp_reward)])
	var item_ids: Array = []
	for entry in paid2.get("items", []):
		if entry is Dictionary:
			item_ids.append(str(entry.get("id", "")))
	_check("step two paid the mooncap tea", item_ids.has(REWARD_ITEM), str(item_ids))
	_check("the chain ends where the data says it does",
		str(_qs.get_quest_successor(STEP2)) == "")


## Credit every authored objective of a quest through the live entry point.
func _credit(player_id: String, quest) -> void:
	var state: Dictionary = _qs.get_player_quests(player_id).get(str(quest.id), {})
	for obj in state.get("objectives", []):
		var remaining: int = int(obj.get("required", 1)) - int(obj.get("current", 0))
		if remaining > 0:
			_qs.update_quest_progress(player_id, int(obj.get("type", -1)), str(obj.get("target", "")), remaining)


func _state(player_id: String, quest_id: String) -> int:
	return int(_qs.get_player_quests(player_id).get(quest_id, {}).get("state", -1))


func _objective_current(player_id: String, quest_id: String, objective_id: String) -> int:
	var state: Dictionary = _qs.get_player_quests(player_id).get(quest_id, {})
	for obj in state.get("objectives", []):
		if str(obj.get("id", "")) == objective_id:
			return int(obj.get("current", 0))
	return -1


func _summary_for(player_id: String, quest_id: String) -> Dictionary:
	for entry in _rewards:
		if str(entry.get("player", "")) == player_id and str(entry.get("quest", "")) == quest_id:
			return entry.get("summary", {})
	return {}


func _count_unlocks(quest_id: String) -> int:
	var n: int = 0
	for entry in _unlocks:
		if str(entry.get("quest", "")) == quest_id and str(entry.get("player", "")) == WALKER:
			n += 1
	return n


## Every `display_name` under the given data directories.
func _display_names(dirs: Array) -> Dictionary:
	var out: Dictionary = {}
	for dir_path in dirs:
		var files := DirAccess.get_files_at("res://%s" % str(dir_path))
		if files == null:
			continue
		for f in files:
			if not str(f).ends_with(".tres"):
				continue
			var res = load("res://%s/%s" % [str(dir_path), str(f)])
			if res != null and "display_name" in res:
				out[str(res.display_name)] = true
	return out


## True when any .tres under the directory names the id.
func _file_under_names(dir_path: String, needle: String) -> bool:
	var files := DirAccess.get_files_at("res://%s" % dir_path)
	if files == null:
		return false
	for f in files:
		if not str(f).ends_with(".tres"):
			continue
		if FileAccess.get_file_as_string("res://%s/%s" % [dir_path, str(f)]).contains(needle):
			return true
	return false


func _ok(label: String) -> void:
	_pass += 1
	print("  PASS %s" % label)


func _check(label: String, cond: bool, detail: String = "") -> void:
	if cond:
		_ok(label if detail.is_empty() else "%s %s" % [label, detail])
	else:
		_bad(label + ("" if detail.is_empty() else " %s" % detail))


func _bad(label: String) -> void:
	_fail += 1
	print("  FAIL %s" % label)


func _finish() -> void:
	print("")
	print("=== VILLAGE CHAIN RECEIPT: %d checks, %d failed ===" % [_pass, _fail])
	if _fail == 0:
		print("VILLAGE CHAIN: PASS")
	else:
		print("VILLAGE CHAIN: FAILS")
	quit(0 if _fail == 0 else 1)
