## test_quest_completability.gd - can a player actually FINISH every quest?
## Run headless:
##
##   cd game && godot --headless --path . --script res://tests/test_quest_completability.gd
##
## test_data_naming_lint already owns the leg "the objective target resolves
## against the catalog its credit bridge reads" (KILL/COLLECT/EXPLORE/TALK/
## CRAFT/RECORD_INSIGHT/SWIM/GLIDE), and the leg "giver/turn_in/next_quest_id/
## required_quests name a real id". Those are NOT repeated here. This file
## covers what a player hits AFTER acceptance:
##
##   1. the catalog loads as QuestData and its ids are the authored ones;
##   2. every giver (and turn_in, when authored) is an NPC that exists AND is
##      PLACED in a zone that exists -- an unplaced NPC is a quest nobody can
##      pick up;
##   3. the prerequisite graph has no cycle (nothing can gate itself, directly
##      or through a chain);
##   4. every reward resolves: item ids exist, gold/experience carry a positive
##      quantity, and an unknown reward type is refused;
##   5. a repeatable quest states how it resets -- a cooldown, or a named
##      exception that resets off the world clock;
##   6. the level band and timers are sane;
##   7. NEGATIVE CONTROL: the same checkers reject a fabricated broken quest,
##      so a green run cannot mean "the checkers never fire".
##
## Exit 0 = all pass.

extends SceneTree

const QUEST_DIR := "res://data/quests"
const NPC_DIR := "res://data/npc"
const ZONE_DIR := "res://data/zones"
## An item lives wherever its author put it: consumables, weapons, armors,
## accessories and resources all author `script_class="Item"`. Keying the
## catalog off a directory list is how a scan went blind last time, so this
## walks data/ and takes the class.

## A repeatable quest may reset by the world clock instead of a timer. Only a
## quest whose reset law lives OUTSIDE QuestData belongs here, with the reason.
const TIMERLESS_REPEATABLE := {
	"quest_watch_the_sky": "daily sky quest: resets off SignService.current_day_index(), not a timer",
}

var _pass := 0
var _fail := 0


func _initialize() -> void:
	await process_frame
	_run()
	quit(0 if _fail == 0 else 1)


func _run() -> void:
	var ctx := _load_context()
	_section("1. the catalog resolves")
	# The pin is DERIVED, not hand-kept: every quest_*.tres on disk must load as
	# QuestData, so a record that fails to load cannot hide behind a number.
	# The floor keeps the other failure mode honest (a mass deletion is not a
	# green run either), and it names the count the catalog shipped with.
	var quest_files := _tres_paths(QUEST_DIR)
	_assert(not quest_files.is_empty() and ctx["quests"].size() == quest_files.size(),
		"%d quest files all load as QuestData (got %d)" % [quest_files.size(), ctx["quests"].size()])
	_assert(ctx["quests"].size() >= 29,
		"the catalog still holds at least the 29 quests it shipped with (%d)" % ctx["quests"].size())
	var id_problems: Array = []
	for q in ctx["quests"]:
		var quest = q
		if quest.id == "" or not quest.id.begins_with("quest_"):
			id_problems.append("'%s' has no quest_ id" % quest.display_name)
		if quest.resource_path.get_file().get_basename() != quest.id:
			id_problems.append("%s: filename != id" % quest.id)
	_assert(id_problems.is_empty(), "every quest id is a quest_ id equal to its filename (%s)" % _join(id_problems))

	_section("2. givers and turn-in NPCs are placed")
	var unplaced: Array = []
	for q in ctx["quests"]:
		var quest = q
		for npc_id in _npc_refs(quest):
			if not ctx["npcs"].has(npc_id):
				unplaced.append("%s: %s does not exist" % [quest.id, npc_id])
				continue
			var zone := str((ctx["npcs"][npc_id] as Dictionary)["zone_id"])
			if zone == "":
				unplaced.append("%s: %s has no zone_id" % [quest.id, npc_id])
			elif not ctx["zones"].has(zone):
				unplaced.append("%s: %s is placed in unknown zone '%s'" % [quest.id, npc_id, zone])
	_assert(unplaced.is_empty(), "every giver/turn_in NPC is placed in a real zone (%s)" % _join(unplaced))
	var placed := 0
	for q in ctx["quests"]:
		if not _npc_refs(q).is_empty():
			placed += 1
	_assert(placed == ctx["quests"].size(), "all %d quests name a placed giver" % placed)

	_section("3. the prerequisite graph is acyclic")
	var cycles := _find_cycles(ctx["quests"])
	_assert(cycles.is_empty(), "no quest gates itself directly or through a chain (%s)" % _join(cycles))

	_section("4. every reward resolves")
	var bad_rewards: Array = []
	for q in ctx["quests"]:
		bad_rewards.append_array(_reward_problems(q, ctx))
	_assert(bad_rewards.is_empty(), "rewards resolve and carry a positive quantity (%s)" % _join(bad_rewards))
	var paid := 0
	for q in ctx["quests"]:
		if not (q.rewards as Array).is_empty() or int(q.gold_reward) > 0 or int(q.xp_reward) > 0:
			paid += 1
	_assert(paid == ctx["quests"].size(), "all %d quests pay something (%d paid)" % [ctx["quests"].size(), paid])

	_section("5. a repeatable quest says how it resets")
	var reset_problems: Array = []
	for q in ctx["quests"]:
		if not q.is_repeatable:
			continue
		if float(q.cooldown) > 0.0:
			continue
		if TIMERLESS_REPEATABLE.has(q.id):
			continue
		reset_problems.append("%s is repeatable with no cooldown" % q.id)
	_assert(reset_problems.is_empty(), "every repeatable quest has a cooldown or a named exception (%s)" % _join(reset_problems))
	for exc_id in TIMERLESS_REPEATABLE.keys():
		var found := false
		for q in ctx["quests"]:
			if q.id == exc_id and q.is_repeatable:
				found = true
		_assert(found, "the timer-less exception '%s' is still a repeatable quest" % exc_id)

	_section("6. level bands and timers are sane")
	var band_problems: Array = []
	for q in ctx["quests"]:
		if int(q.min_level) < 1:
			band_problems.append("%s: min_level %d < 1" % [q.id, int(q.min_level)])
		if int(q.max_level) < int(q.min_level):
			band_problems.append("%s: max_level %d < min_level %d" % [q.id, int(q.max_level), int(q.min_level)])
		if float(q.time_limit) < 0.0:
			band_problems.append("%s: negative time_limit" % q.id)
		if float(q.cooldown) < 0.0:
			band_problems.append("%s: negative cooldown" % q.id)
	_assert(band_problems.is_empty(), "level bands and timers are sane (%s)" % _join(band_problems))

	_section("7. negative control: the checkers can refuse")
	var bad := QuestData.new()
	bad.id = "quest_fabricated_broken"
	bad.display_name = "Fabricated Broken"
	bad.giver_npc_id = "npc_does_not_exist"
	bad.required_quests = ["quest_fabricated_broken"]
	bad.is_repeatable = true
	bad.cooldown = 0.0
	bad.rewards = [{"type": "item", "id": "item_nothing_here", "quantity": 1}]
	var ctl_unplaced: Array = []
	for npc_id in _npc_refs(bad):
		if not ctx["npcs"].has(npc_id):
			ctl_unplaced.append(npc_id)
	_assert(not ctl_unplaced.is_empty(), "the placement checker refuses an unknown giver")
	var ctl_cycles := _find_cycles([bad])
	_assert(not ctl_cycles.is_empty(), "the cycle checker refuses a self-gate")
	var ctl_rewards := _reward_problems(bad, ctx)
	_assert(not ctl_rewards.is_empty(), "the reward checker refuses a dangling item id")
	var ctl_reset: Array = []
	if bad.is_repeatable and float(bad.cooldown) <= 0.0 and not TIMERLESS_REPEATABLE.has(bad.id):
		ctl_reset.append(bad.id)
	_assert(not ctl_reset.is_empty(), "the reset checker refuses a repeatable with no cooldown")

	print("\nQuestCompletability: %d passed, %d failed" % [_pass, _fail])


## Load every quest, every NPC (id -> {zone_id}) and the zone id set.
func _load_context() -> Dictionary:
	var quests: Array = []
	for path in _tres_paths(QUEST_DIR):
		var res = ResourceLoader.load(path)
		if res is QuestData:
			quests.append(res)
	var npcs: Dictionary = {}
	for path in _tres_paths(NPC_DIR):
		var n = ResourceLoader.load(path)
		if n != null and n.get("id") != null:
			npcs[str(n.get("id"))] = {"zone_id": str(n.get("zone_id"))}
	var zones: Dictionary = {}
	for path in _tres_paths(ZONE_DIR):
		var z = ResourceLoader.load(path)
		if z != null and z.get("id") != null:
			zones[str(z.get("id"))] = true
	var item_ids := _ids_with_script_class("res://data", "Item")
	return {"quests": quests, "npcs": npcs, "zones": zones, "items": item_ids}


## Every id authored by a .tres whose header declares `class_name`, anywhere
## under `root`. Recursive, so a new content directory cannot hide from it.
func _ids_with_script_class(root: String, class_name_wanted: String) -> Dictionary:
	var out: Dictionary = {}
	var stack: Array = [root]
	while not stack.is_empty():
		var dir_path := str(stack.pop_back())
		var d := DirAccess.open(dir_path)
		if d == null:
			continue
		d.list_dir_begin()
		var f := d.get_next()
		while f != "":
			if d.current_is_dir():
				if not f.begins_with("."):
					stack.append(dir_path + "/" + f)
			elif f.ends_with(".tres"):
				var text := FileAccess.get_file_as_string(dir_path + "/" + f)
				if text.begins_with("[gd_resource") and text.contains("script_class=\"%s\"" % class_name_wanted):
					for line in text.split("\n"):
						var t := line.strip_edges()
						if t.begins_with("id = \""):
							var id := t.trim_prefix("id = \"").trim_suffix("\"")
							if id != "":
								out[id] = true
							break
			f = d.get_next()
	return out


func _tres_paths(dir_path: String) -> Array:
	var out: Array = []
	var d := DirAccess.open(dir_path)
	if d == null:
		return out
	d.list_dir_begin()
	var f := d.get_next()
	while f != "":
		if f.ends_with(".tres"):
			out.append(dir_path + "/" + f)
		f = d.get_next()
	return out


## The NPC ids a quest needs placed. turn_in empty means "the giver".
func _npc_refs(quest) -> Array:
	var refs: Array = []
	var giver := str(quest.giver_npc_id)
	var turn_in := str(quest.turn_in_npc_id)
	if giver != "":
		refs.append(giver)
	if turn_in != "" and turn_in != giver:
		refs.append(turn_in)
	return refs


## Every reward entry must name a real id for its type and a positive quantity.
func _reward_problems(quest, ctx: Dictionary) -> Array:
	var problems: Array = []
	var rewards: Array = quest.rewards
	for i in range(rewards.size()):
		var r = rewards[i]
		if not (r is Dictionary):
			problems.append("%s: reward %d is not a Dictionary" % [quest.id, i])
			continue
		var kind := str(r.get("type", ""))
		var rid := str(r.get("id", ""))
		var qty := int(r.get("quantity", 0))
		match kind:
			"gold", "experience":
				if qty <= 0:
					problems.append("%s: %s reward carries no quantity" % [quest.id, kind])
			"item":
				if rid == "":
					problems.append("%s: item reward names no id" % quest.id)
				elif not ctx["items"].has(rid):
					problems.append("%s: item reward '%s' does not resolve" % [quest.id, rid])
				if qty <= 0:
					problems.append("%s: item reward '%s' carries no quantity" % [quest.id, rid])
			_:
				problems.append("%s: unknown reward type '%s'" % [quest.id, kind])
		if float(r.get("chance", 1.0)) < 0.0 or float(r.get("chance", 1.0)) > 1.0:
			problems.append("%s: reward %d chance outside 0..1" % [quest.id, i])
	return problems


## Depth-first cycle detection over required_quests + previous_quest_id.
## Self-gating and longer loops both come out here, named.
func _find_cycles(quests: Array) -> Array:
	var edges: Dictionary = {}
	for q in quests:
		var out: Array = []
		out.append_array(q.required_quests as Array)
		if str(q.previous_quest_id) != "":
			out.append(str(q.previous_quest_id))
		edges[str(q.id)] = out
	# Iterative DFS: a self-referential lambda cannot recurse in GDScript (it
	# resolves to a Nil base at definition time), so the stack is explicit.
	var colour: Dictionary = {}
	for id in edges:
		colour[str(id)] = 0  # 0 white, 1 grey on the current path, 2 done
	var cycles: Array = []
	for id in edges:
		var start := str(id)
		if int(colour[start]) != 0:
			continue
		colour[start] = 1
		var stack: Array = [[start, 0, [start]]]
		while not stack.is_empty():
			var frame: Array = stack[stack.size() - 1]
			var node := str(frame[0])
			var kids: Array = edges.get(node, [])
			if int(frame[1]) >= kids.size():
				colour[node] = 2
				stack.pop_back()
				continue
			var idx := int(frame[1])
			frame[1] = idx + 1
			var nxt := str(kids[idx])
			if not edges.has(nxt):
				continue  # a phantom id is test_data_naming_lint's leg, not this one
			var c := int(colour.get(nxt, 0))
			if c == 1:
				var path: Array = (frame[2] as Array).duplicate()
				path.append(nxt)
				cycles.append(" -> ".join(PackedStringArray(path)))
			elif c == 0:
				colour[nxt] = 1
				var next_path: Array = (frame[2] as Array).duplicate()
				next_path.append(nxt)
				stack.append([nxt, 0, next_path])
	return cycles


func _section(title: String) -> void:
	print("\n-- " + title)


func _join(items: Array) -> String:
	return "none" if items.is_empty() else "; ".join(PackedStringArray(items))


func _assert(condition: bool, label: String) -> void:
	if condition:
		_pass += 1
		print("  [OK] " + label)
	else:
		_fail += 1
		print("  [FAIL] " + label)
