## playthrough_progress - the progression loop: talk to a blacksmith NPC, accept
## its quest through the dialogue tree, earn and turn in the objective, take the
## rewards, accept a second quest from the journal panel, then create a waypoint
## and watch the HUD compass lock onto it.
extends "res://tests/support/playthrough_harness.gd"

func title() -> String:
	return "PLAYTHROUGH_PROGRESS"

func _stages(ctx: Dictionary) -> void:
	var inst: Node = ctx["inst"]
	var player = ctx["player"]
	var pid: String = ctx["pid"]
	var inv = ctx["inv"]

	await _stage_dialogue_quest(inst, player, inv, pid)
	await _stage_journal_accept(player, pid)
	await _stage_waypoint_route(player)

## Stage 13: the dialogue -> quest -> reward lane, driven end to end. Walks
## up to the blacksmith, opens its dialogue through the action menu, follows
## the branch that carries the GIVE_QUEST action, and proves the reward
## machinery pays on turn-in. This is the loop that had NO receipt: before
## round 2, turn_in_quest marked the quest REWARDED but granted nothing
## (QuestService._apply_rewards folded the reward summary and threw it away).
func _stage_dialogue_quest(inst: Node, player, inv, pid: String) -> void:
	var dsvc := get_tree().root.get_node_or_null("DialogService")
	var qsvc := get_tree().root.get_node_or_null("QuestService")
	var pman := get_tree().root.get_node_or_null("PlayerManager")
	_ok("DialogService + QuestService up", dsvc != null and qsvc != null)
	if dsvc == null or qsvc == null:
		return
	# _grant_rewards pays the PlayerManager mirror only when the local player
	# matches the quest earner; the playable world registers the player as
	# local (player_controller._ready -> PlayerManager.set_local_player).
	if pman != null and pman.get_local_player() != player:
		pman.set_local_player(player)

	# Spawn the blacksmith with its shipped data (dialogue + quest giver).
	var npc = load("res://core/entities/npc_entity.gd").new()
	npc.display_name = "Playthrough Blacksmith"
	npc.npc_data = load("res://data/npc/npc_blacksmith_village.tres")
	npc.global_position = player.global_position + _forward(player) * 2.0
	inst.add_child(npc)
	await get_tree().process_frame
	var es := get_tree().root.get_node_or_null("EntityService")
	var tm := get_tree().root.get_node_or_null("TargetingManager")
	# SpawnService registers an NPC under its NPCData id (entity_id ==
	# npc_data.id), which is what the dialogue -> TALK bridge matches on. A
	# manual registration without the override would get an "entity_N" id and
	# the TALK objective would never credit -- register the real way.
	var npc_id := str(npc.npc_data.id)
	if es and str(npc.get("entity_id")) == "":
		es.register_entity(npc, null, npc_id)
	if tm and str(npc.get("entity_id")) != "":
		tm.register_targetable(str(npc.get("entity_id")), "npc", npc,
			npc.display_name, npc.global_position, npc.entity_type)
	await get_tree().process_frame

	# E opens the action menu (proving the press resolves a live NPC). Drive
	# the "talk" action with the blacksmith's id pinned -- the same
	# _on_context_action seam the menu emits through, but immune to the
	# nearest-target scan picking a leftover NPC from an earlier stage.
	_key(KEY_E)
	await _settle(0.6)
	var menu = player.get("_action_menu")
	_ok("E opened the blacksmith action menu", menu != null and menu.visible)
	if menu == null or not menu.visible:
		return
	var started := [false]
	dsvc.dialogue_started.connect(func(_n, _d): started[0] = true)
	player._on_context_action("talk", str(npc.get("entity_id")))
	await _settle(0.4)
	# Some legs race the signal connect; the current dialogue is the truth.
	_ok("dialogue started with the blacksmith",
		started[0] or dsvc.get_current_node() != {})
	await _shot("playthrough_10_dialogue")

	# Walk the tree: node 0 -> choice 0 -> node 1 -> choice 0 -> node 3
	# (the GIVE_QUEST choice) -> node 4 -> auto-end.
	var gold_before: int = int(inv.get_gold())
	var pm_gold_before: int = int(pman.gold) if pman else 0
	var guard := 0
	while dsvc.get_current_node() != {} and guard < 12:
		guard += 1
		var node: Dictionary = dsvc.get_current_node()
		var choices: Array = node.get("choices", [])
		if choices.is_empty():
			dsvc.advance()
		else:
			dsvc.select_choice(0)
		await get_tree().process_frame
	# The choice fired GIVE_QUEST; accept_quest is the observable result.
	var accepted: Dictionary = qsvc.get_quest_progress(pid, "quest_intro_core_npcs")
	_ok("dialogue GIVE_QUEST accepted quest_intro_core_npcs",
		not accepted.is_empty(), "(state=%s)" % str(accepted.get("state")))
	if accepted.is_empty():
		return

	# Complete the required TALK objective by speaking to the blacksmith -- the
	# real dialogue_ended bridge credits it (target == the npc_ id).
	dsvc.start_dialogue(str(npc.npc_data.id), "blacksmith_village_intro")
	dsvc.end_dialogue()
	await get_tree().process_frame
	var prog: Dictionary = qsvc.get_quest_progress(pid, "quest_intro_core_npcs")
	# auto_complete = true: completion pays on the spot, so the quest lands in
	# REWARDED (4) without a trip back to the giver.
	_ok("the TALK bridge completed + auto-paid the quest",
		int(prog.get("state", -1)) == 4, "(state=%s)" % str(prog.get("state")))
	# quest_intro_core_npcs authors gold_reward=25, xp_reward=250, rewards=[].
	# The reward must land exactly once even though dialogue_ended fires twice
	# (the walk ended the dialogue once, then the explicit pass again).
	_ok("quest auto-pay granted the gold reward exactly once (25)",
		int(inv.get_gold()) == gold_before + 25,
		"(%d -> %d)" % [gold_before, inv.get_gold()])
	_ok("quest auto-pay mirrored the gold into PlayerManager",
		int(pman.gold) == pm_gold_before + 25 if pman else true,
		"(%d -> %d)" % [pm_gold_before, int(pman.gold) if pman else 0])
	await _shot("playthrough_11_quest_reward")

	# The blacksmith's tree also carries an OPEN_SHOP choice ("I'll start with
	# the forge." -> shop_id blacksmith_service). Drive it and assert the real
	# ShopUI opens bound to that offering -- the authored dialogue -> shop seam
	# had no live receipt. (blacksmith_service is a type="service" offering, so
	# the panel is intentionally empty of goods; the seam is what is under test.)
	dsvc.start_dialogue(str(npc.npc_data.id), "blacksmith_village_intro")
	await get_tree().process_frame
	dsvc.select_choice(0)   # node 0 -> 1
	await get_tree().process_frame
	dsvc.select_choice(0)   # node 1 -> 3
	await get_tree().process_frame
	dsvc.select_choice(1)   # node 3 -> OPEN_SHOP(blacksmith_service), ends dialogue
	await _settle(0.5)
	var ShopUIScript := load("res://ui/components/shop_ui.gd")
	var shop = ShopUIScript.singleton() if ShopUIScript else null
	_ok("the dialogue OPEN_SHOP choice opened the shop panel",
			shop != null and shop.visible, "(shop=%s)" % str(shop))
	if shop != null:
		var bound: String = str(shop._offering.display_name) if shop._offering else ""
		_ok("the shop panel is bound to the authored offering",
				bound == "Equipment Repair", "(offering=%s)" % bound)
		shop.close()
	await _shot("playthrough_12_dialogue_shop")

	# --- The Awakening, the game's first quest, completes on the real data ---
	# Regression: its TALK objective used to target the display name
	# "Village Elder", but the TALK bridge credits by the npc_ id verbatim
	# with no display-name fallback, so the first quest could never finish.
	var awake = load("res://data/quests/quest_main_awakening.tres")
	var awake_target := ""
	if awake != null and awake.objectives.size() > 0:
		awake_target = str(awake.objectives[0].get("target", ""))
	_ok("The Awakening TALK objective targets the npc_ id",
		awake_target == "npc_village_elder", "(target=%s)" % awake_target)
	qsvc.accept_quest(pid, "quest_main_awakening")
	var awake_before: Dictionary = qsvc.get_quest_progress(pid, "quest_main_awakening")
	_ok("The Awakening accepted into progress",
		int(awake_before.get("state", -1)) == 2, "(state=%s)" % str(awake_before.get("state")))
	# Speaking with the elder is the real credit path (dialogue_ended carries
	# the NPCData id; quest_service bridges it into the TALK objective).
	dsvc.start_dialogue("npc_village_elder", "village_elder_greeting")
	dsvc.end_dialogue()
	await get_tree().process_frame
	var awake_obj: Array = qsvc.get_quest_progress(pid, "quest_main_awakening").get("objectives", [])
	var awake_done := awake_obj.size() > 0 and bool(awake_obj[0].get("completed", false))
	_ok("talking to the elder completes The Awakening objective", awake_done,
		"(%s)" % str(awake_obj))

## Stage 14: the JOURNAL cannot bypass the quest giver. Round 75 made a quest
## with an authored giver be taken AT that body (the dialogue door refuses
## anyone else), so the AVAILABLE detail names the giver and has no Accept
## button. This stage proves the whole law on live node state: the offer row is
## the record's own words, the button is gone, a stand-in body is refused by
## name, and the authored giver still accepts. (Before round 75 this stage
## pressed the journal's Accept button; that path is now the giverless one.)
func _stage_journal_accept(player, pid: String) -> void:
	var mm := get_tree().root.get_node_or_null("MenuManager")
	if mm == null and get_tree().current_scene != null:
		var hud = get_tree().current_scene.get_node_or_null("HudLayer")
		mm = hud.get_node_or_null("MenuManager") if hud else null
	_ok("MenuManager resolved for the journal stage", mm != null)
	if mm == null:
		return
	mm.open_menu("quests")
	await _settle(0.5)
	var panel: Control = mm.get_panel_node("quests")
	_ok("the quest journal opened", panel != null and panel.visible)
	if panel == null:
		return
	panel._current_tab = panel.Tab.AVAILABLE
	panel.refresh_quest_list()
	await get_tree().process_frame
	var qsvc := get_tree().root.get_node_or_null("QuestService")
	var avail: Array = qsvc.get_available_quests(pid)
	var pick_id := str(avail[0].get("id", "")) if not avail.is_empty() and avail[0] is Dictionary else ""
	_ok("the journal lists an available quest to accept", not pick_id.is_empty(),
			"(id=%s, %d listed)" % [pick_id, avail.size()])
	if pick_id.is_empty():
		return
	var dsvc_data := get_tree().root.get_node_or_null("DataService")
	var qdata: QuestData = dsvc_data.get_quest(pick_id) if dsvc_data != null else null
	var giver_id := str(qdata.giver_npc_id) if qdata != null else ""
	var giver_name := ""
	if dsvc_data != null and giver_id != "":
		var giver = dsvc_data.get_npc(giver_id)
		if giver != null:
			giver_name = str(giver.display_name)
	# The law applies only to a givered quest; say so instead of failing silently.
	_ok("the journal's next available quest carries an authored giver",
		giver_id != "", "(id=%s giver=%s)" % [pick_id, giver_id])

	panel._show_quest_detail(pick_id)
	await get_tree().process_frame
	var accept: Button = null
	var giver_row: Label = null
	var stack: Array = [panel._quest_detail]
	while not stack.is_empty():
		var n = stack.pop_back()
		for c in n.get_children():
			stack.append(c)
			if c is Button and str(c.text) == "Accept Quest":
				accept = c
			if c is Label and str(c.name) == "QuestGiverRow":
				giver_row = c
	_ok("a givered quest offers NO Accept button in the journal", accept == null,
		"(button=%s)" % (str(accept.text) if accept != null else "<none>"))
	_ok("the journal says WHO offers the quest, in the record's own name",
		giver_row != null and giver_name != "" and str(giver_row.text).contains(giver_name)
			and str(giver_row.text).begins_with("Offered by ")
			and str(giver_row.text).ends_with("Talk to them to accept."),
		"(name=%s row='%s')" % [giver_name, str(giver_row.text) if giver_row != null else "<no row>"])
	# One law: the row the panel drew is what `journal_action` answers.
	var action := QuestUI.journal_action(qdata, 1)  # QuestState.AVAILABLE == 1
	_ok("the offer row comes from the one journal law",
		action == "giver:%s" % giver_name, "(action=%s)" % action)
	# The giverless branch still keeps its button, so the journal is not dead for
	# the world-granted quests. Synthetic record: no shipped quest is giverless.
	var free_quest := QuestData.new()
	free_quest.id = "quest_playthrough_giverless"
	_ok("a giverless quest keeps the journal's Accept branch",
		QuestUI.journal_action(free_quest, 1) == "accept",
		"(action=%s)" % QuestUI.journal_action(free_quest, 1))

	# A stand-in body is refused BY NAME and leaves no progress row.
	await _settle(1.2)
	var wrong: bool = qsvc.accept_quest(pid, pick_id, "npc_not_the_giver")
	_ok("a stand-in body cannot take the quest",
		wrong == false and str(qsvc.last_refusal) == "This quest is not offered here.",
		"(refusal='%s')" % str(qsvc.last_refusal))
	_ok("the refused accept created no progress row",
		qsvc.get_quest_progress(pid, pick_id).is_empty(),
		"(progress=%s)" % str(qsvc.get_quest_progress(pid, pick_id)))
	# The authored giver still accepts (the dialogue door passes this same id).
	await _settle(1.2)
	var right: bool = qsvc.accept_quest(pid, pick_id, giver_id)
	var prog: Dictionary = qsvc.get_quest_progress(pid, pick_id)
	# QuestState.IN_PROGRESS == 2 (the runner uses literals, no QuestData import).
	_ok("the authored giver accepts the quest",
		right == true and not prog.is_empty() and int(prog.get("state", -1)) == 2,
		"(accepted=%s state=%s refusal='%s')" % [str(right), str(prog.get("state")), str(qsvc.last_refusal)])
	await _shot("playthrough_12_journal_giver")
	if panel.has_method("close"):
		panel.close()

## Stage 15: the waypoint -> compass loop. Creates a real waypoint at the
## player's position, activates it through WaypointService, and asserts the
## HUD Compass actually opened for the local player -- the compass had zero
## driver coverage, and its activation arm gates on the local player id.
func _stage_waypoint_route(player) -> void:
	var wsvc := get_tree().root.get_node_or_null("WaypointService")
	_ok("WaypointService up", wsvc != null)
	if wsvc == null:
		return
	var pid := str(player.get("entity_id"))
	var comp = _find_compass()
	_ok("the HUD Compass is in the tree", comp != null)
	if comp != null:
		comp.hide_compass()

	var res: Dictionary = wsvc.create_waypoint_here(pid, "Playthrough Marker")
	_ok("create_waypoint_here succeeded", bool(res.get("success", false)), "(%s)" % str(res.get("message", "")))
	var wp: Dictionary = res.get("waypoint", {})
	var wp_id := str(wp.get("id", ""))
	_ok("the waypoint got an id", wp_id != "", "(%s)" % wp_id)
	if wp_id == "":
		return

	var act: Dictionary = wsvc.activate_waypoint(pid, wp_id)
	_ok("activate_waypoint succeeded", bool(act.get("success", false)), "(%s)" % str(act.get("message", "")))
	if comp != null:
		_ok("the compass opened for the activated waypoint", comp.visible,
			"(local=%s pid=%s)" % [str(_local_pid()), pid])
	_ok("WaypointService reports the active waypoint",
		str(wsvc.get_active_waypoint(pid).get("id", "")) == wp_id)

	# Bounds validation refuses an out-of-world position (anti-teleport).
	var far: Dictionary = wsvc.create_waypoint(pid, "Far Marker", Vector3(9999999.0, 0.0, 0.0), "zone_starter_plains")
	_ok("create_waypoint refuses an out-of-bounds position",
		not bool(far.get("success", false)), "(%s)" % str(far.get("message", "")))

	wsvc.deactivate_waypoint(pid)
	# queue_free() is deferred, so let the pin's children leave first.
	await get_tree().process_frame
	if comp != null:
		# The tape is a heading instrument and stays up (test_compass_always_on);
		# the waypoint pin is the optional part.
		_ok("the compass tape stays up when the waypoint deactivates", comp.visible)
		_ok("the waypoint pin cleared when it deactivated",
				comp.waypoint_container == null or comp.waypoint_container.get_child_count() == 0)
	await _shot("playthrough_13_waypoint")
