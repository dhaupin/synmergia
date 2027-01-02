## Receipt: Round 22 world quest chains.
##
## One data-driven chain per starting hub: Haven (Tamsin, the Hull Keeper),
## Meadowhaven (Maren, the Fieldward) and Gloamwood Meadow (Edda, the
## Woodcutter). This test uses the real DataService, DialogService,
## QuestService, NotificationService, EventHub, ZoneManager, FactionManager,
## InventoryService and a real InventoryComponent mounted on the local player.
##
## It proves: every quest record has a placed giver with offer/turn-in dialogue
## actions, every step resolves to a real record (enemy in a spawn table, item
## in a loot table, npc with a tree, zone), accepting works, steps advance on
## the real world event through the real service, completion reaction lines
## surface in the notification, turn-in pays exactly once (second turn-in
## refused), and a reload keeps progress before and after completion.
##
## Run: godot --headless --path . --script res://tests/test_world_quests.gd

extends SceneTree

const QuestData = preload("res://core/schemas/quest_data.gd")
const DialogueData = preload("res://core/schemas/dialogue_data.gd")
const LevelCurve = preload("res://core/progression/level_curve.gd")

const PLAYER_ID := "r22_world_quests_probe"
const CHAINS := [
	{
		"key": "haven",
		"zone": "zone_village_center",
		"giver": "npc_haven_hull_keeper",
		"tree": "haven_hull_keeper_talk",
		"quests": [
			{"id": "quest_haven_rib_line", "type": "TALK", "target": "npc_blacksmith_village", "count": 1, "gold": 25, "xp": 40, "item": "", "faction": ""},
			{"id": "quest_haven_rib_timber", "type": "COLLECT", "target": "res_timber", "count": 4, "gold": 35, "xp": 65, "item": "", "faction": ""},
			{"id": "quest_haven_rib_watch", "type": "KILL", "target": "wolf", "count": 3, "gold": 50, "xp": 100, "item": "potion_health_small", "faction": "faction_human"},
		],
	},
	{
		"key": "meadowhaven",
		"zone": "zone_starter_plains",
		"giver": "npc_meadowhaven_fieldward",
		"tree": "meadowhaven_fieldward_talk",
		"quests": [
			{"id": "quest_meadow_walk_edge", "type": "EXPLORE", "target": "zone_forest_meadow", "count": 1, "gold": 25, "xp": 40, "item": "", "faction": ""},
			{"id": "quest_meadow_thin_hoppers", "type": "KILL", "target": "field_hopper", "count": 4, "gold": 35, "xp": 65, "item": "", "faction": ""},
			{"id": "quest_meadow_moonpetal", "type": "COLLECT", "target": "res_moonpetal", "count": 2, "gold": 50, "xp": 100, "item": "potion_health_small", "faction": "faction_human"},
		],
	},
	{
		"key": "gloamwood",
		"zone": "zone_forest_meadow",
		"giver": "npc_gloamwood_woodcutter",
		"tree": "gloamwood_woodcutter_talk",
		"quests": [
			{"id": "quest_gloam_boar_cull", "type": "KILL", "target": "thistle_boar", "count": 2, "gold": 40, "xp": 120, "item": "", "faction": ""},
			{"id": "quest_gloam_iron_seam", "type": "COLLECT", "target": "res_iron_ore", "count": 3, "gold": 50, "xp": 120, "item": "", "faction": ""},
			{"id": "quest_gloam_warn_lane", "type": "TALK", "target": "npc_meadowhaven_fieldward", "count": 1, "gold": 60, "xp": 140, "item": "potion_health_small", "faction": ""},
		],
	},
	# --- Round 24: five more three-step chains in zones that had none ---
	{
		"key": "dark_highlands",
		"zone": "zone_dark_highlands",
		"giver": "npc_highlands_gateward",
		"tree": "highlands_gateward_talk",
		"quests": [
			{"id": "quest_highlands_cairn_count", "type": "KILL", "target": "wolf", "count": 3, "gold": 60, "xp": 140, "item": "", "faction": ""},
			{"id": "quest_highlands_ember_iron", "type": "COLLECT", "target": "res_iron_ore", "count": 3, "gold": 70, "xp": 170, "item": "", "faction": ""},
			{"id": "quest_highlands_gate_oath", "type": "TALK", "target": "npc_highlands_stair_keeper", "count": 1, "gold": 95, "xp": 230, "item": "potion_health_small", "faction": "faction_human"},
		],
	},
	{
		"key": "root_camp",
		"zone": "zone_deep_root_camp",
		"giver": "npc_deep_warden",
		"tree": "deep_warden_greeting",
		"quests": [
			{"id": "quest_root_moss_light", "type": "COLLECT", "target": "res_gloam_spore", "count": 2, "gold": 65, "xp": 150, "item": "", "faction": ""},
			{"id": "quest_root_crab_count", "type": "KILL", "target": "rust_root_crab", "count": 2, "gold": 75, "xp": 175, "item": "", "faction": ""},
			{"id": "quest_root_thornhide_lip", "type": "KILL", "target": "depths_thornhide", "count": 1, "gold": 110, "xp": 260, "item": "potion_health_small", "faction": "faction_human"},
		],
	},
	{
		"key": "verdant_shrine",
		"zone": "zone_biome_jungle_shrine",
		"giver": "npc_jungle_shrine_keeper",
		"tree": "jungle_shrine_keeper_talk",
		"quests": [
			{"id": "quest_shrine_outer_briars", "type": "KILL", "target": "blight_lizard", "count": 3, "gold": 60, "xp": 150, "item": "", "faction": ""},
			{"id": "quest_shrine_old_stone_moss", "type": "COLLECT", "target": "res_mooncap", "count": 2, "gold": 70, "xp": 170, "item": "", "faction": ""},
			{"id": "quest_shrine_pilgrim_word", "type": "TALK", "target": "npc_meadowhaven_fieldward", "count": 1, "gold": 100, "xp": 250, "item": "potion_health_small", "faction": "faction_human"},
		],
	},
	{
		"key": "golden_veldt",
		"zone": "zone_biome_savanna_totem",
		"giver": "npc_savanna_veldt_herder",
		"tree": "savanna_veldt_herder_talk",
		"quests": [
			{"id": "quest_veldt_herd_guards", "type": "KILL", "target": "mirage_hound", "count": 3, "gold": 65, "xp": 150, "item": "", "faction": ""},
			{"id": "quest_veldt_cord_and_sinew", "type": "COLLECT", "target": "res_kelp_fiber", "count": 2, "gold": 75, "xp": 175, "item": "", "faction": ""},
			{"id": "quest_veldt_totem_watch", "type": "KILL", "target": "tusker_sow", "count": 1, "gold": 105, "xp": 255, "item": "potion_health_small", "faction": "faction_human"},
		],
	},
	{
		"key": "frostpine_stela",
		"zone": "zone_biome_taiga_stela",
		"giver": "npc_taiga_stela_trapper",
		"tree": "taiga_stela_trapper_talk",
		"quests": [
			{"id": "quest_stela_owl_count", "type": "KILL", "target": "shrike_owl", "count": 3, "gold": 70, "xp": 160, "item": "", "faction": ""},
			{"id": "quest_stela_trap_timber", "type": "COLLECT", "target": "res_timber", "count": 2, "gold": 80, "xp": 185, "item": "", "faction": ""},
			{"id": "quest_stela_snowline_word", "type": "TALK", "target": "npc_gloamwood_woodcutter", "count": 1, "gold": 115, "xp": 270, "item": "potion_health_small", "faction": "faction_human"},
		],
	},
	# --- Round 27: Nexus Central's first chain, with the first quest-granted title ---
	{
		"key": "drowned_causeway",
		"zone": "zone_biome_swamp_causeway",
		"giver": "npc_swamp_causeway_warden",
		"tree": "swamp_causeway_warden_talk",
		"quests": [
			{"id": "quest_mire_polyp_clearing", "type": "KILL", "target": "gloam_polyp", "count": 2, "gold": 60, "xp": 150, "item": "", "faction": ""},
			{"id": "quest_mire_caps_shade", "type": "COLLECT", "target": "res_mooncap", "count": 2, "gold": 70, "xp": 170, "item": "", "faction": ""},
			{"id": "quest_mire_word_fieldward", "type": "TALK", "target": "npc_meadowhaven_fieldward", "count": 1, "gold": 100, "xp": 250, "item": "potion_health_small", "faction": "faction_human"},
		],
	},
	# --- Round 29: the Emberreach Arch chain, hooking into Halim's salt chain ---
	{
		"key": "emberreach_arch",
		"zone": "zone_biome_badlands_arch",
		"giver": "npc_emberreach_archward",
		"tree": "emberreach_archward_talk",
		"quests": [
			{"id": "quest_arch_hound_clearing", "type": "KILL", "target": "mirage_hound", "count": 2, "gold": 60, "xp": 150, "item": "", "faction": ""},
			{"id": "quest_arch_red_seam", "type": "COLLECT", "target": "res_iron_ore", "count": 2, "gold": 70, "xp": 170, "item": "", "faction": ""},
			{"id": "quest_arch_salt_word", "type": "TALK", "target": "npc_sun_pans_saltwright", "count": 1, "gold": 100, "xp": 250, "item": "potion_health_small", "faction": "faction_human"},
		],
	},
	# --- Round 30: the Pale Cairn chain, hooking into Torv's Stela chain ---
	{
		"key": "tundra_cairn",
		"zone": "zone_biome_tundra_cairn",
		"giver": "npc_tundra_cairn_keeper",
		"tree": "tundra_cairn_keeper_talk",
		"quests": [
			{"id": "quest_cairn_wolf_watch", "type": "KILL", "target": "wolf", "count": 2, "gold": 60, "xp": 150, "item": "", "faction": ""},
			{"id": "quest_cairn_timber_brace", "type": "COLLECT", "target": "res_timber", "count": 2, "gold": 70, "xp": 170, "item": "", "faction": ""},
			{"id": "quest_cairn_stela_word", "type": "TALK", "target": "npc_taiga_stela_trapper", "count": 1, "gold": 100, "xp": 250, "item": "potion_health_small", "faction": "faction_human"},
		],
	},
	# --- Round 13: local vendor chains on EXPLORE and USE_ITEM objectives ---
	{
		"key": "pale_cairn",
		"zone": "zone_biome_tundra_cairn",
		"giver": "npc_pale_cairn_factor",
		"tree": "pale_cairn_factor_talk",
		"quests": [
			{"id": "quest_cairn_boundary_walk", "type": "EXPLORE", "target": "zone_biome_taiga_stela", "count": 1, "gold": 55, "xp": 130, "item": "", "faction": ""},
			{"id": "quest_cairn_hearth_dose", "type": "USE_ITEM", "target": "Pale Cairn Hearth Tea", "record_id": "tea_pale_cairn", "count": 1, "gold": 65, "xp": 150, "item": "", "faction": ""},
			{"id": "quest_cairn_cairn_shadow", "type": "EXPLORE", "target": "zone_dark_highlands", "count": 1, "gold": 90, "xp": 210, "item": "tea_pale_cairn", "faction": ""},
		],
	},
	{
		"key": "stela_provisioner",
		"zone": "zone_biome_taiga_stela",
		"giver": "npc_stela_provisioner",
		"tree": "stela_provisioner_talk",
		"quests": [
			{"id": "quest_stela_tar_sample", "type": "USE_ITEM", "target": "Stela Pine Salve", "record_id": "salve_stela_pine", "count": 1, "gold": 60, "xp": 140, "item": "", "faction": ""},
			{"id": "quest_stela_boundary_walk", "type": "EXPLORE", "target": "zone_biome_tundra_cairn", "count": 1, "gold": 70, "xp": 160, "item": "", "faction": ""},
			{"id": "quest_stela_tea_check", "type": "USE_ITEM", "target": "Stela Pine Tea", "record_id": "tea_stela_pine", "count": 1, "gold": 85, "xp": 195, "item": "res_frostpine_resin", "faction": ""},
		],
	},
	{
		"key": "nexus_central",
		"zone": "zone_nexus_central",
		"giver": "npc_concord_herald",
		"tree": "concord_herald_intro",
		"quests": [
			{"id": "quest_nexus_relay_tally", "type": "TALK", "target": "npc_nexus_quartermaster", "count": 1, "gold": 45, "xp": 100, "item": "potion_mana_small", "faction": "faction_synthetic"},
			{"id": "quest_nexus_relay_wire", "type": "COLLECT", "target": "res_conduit_wire", "count": 2, "gold": 60, "xp": 130, "item": "", "faction": "faction_synthetic"},
			{"id": "quest_nexus_gantry_lease", "type": "TALK", "target": "npc_banker_capital", "count": 1, "gold": 80, "xp": 170, "item": "potion_mana_small", "faction": "faction_synthetic", "title": "relay_kin"},
		],
	},
]

var _pass: int = 0
var _fail: int = 0
var _notifications: Array = []
var _reward_log: Array = []
var _body = null
var _comp = null

func _init() -> void:
	call_deferred("_run")

func _ok(msg: String) -> void:
	_pass += 1
	print("  PASS ", msg)

func _bad(msg: String) -> void:
	_fail += 1
	print("  FAIL ", msg)

func _check(cond: bool, msg: String, detail: String = "") -> void:
	if cond:
		_ok(msg)
	else:
		_bad(msg + ((" | " + detail) if detail != "" else ""))

func _on_notification(entity_id: String, notification: Dictionary) -> void:
	_notifications.append({"entity": entity_id, "notification": notification})

func _on_rewarded(player_id: String, quest_id: String, _summary: Dictionary) -> void:
	if player_id == PLAYER_ID:
		_reward_log.append(quest_id)

func _reset_limit() -> void:
	var qos = root.get_node_or_null("QoSService")
	if qos != null and "_rate_limit_buckets" in qos:
		qos._rate_limit_buckets.erase(PLAYER_ID)
	var gate = root.get_node_or_null("GateService")
	if gate != null and gate.has_method("reset"):
		gate.reset(PLAYER_ID, "qos", "dialogue")

func _quest_type_const(name: String) -> int:
	match name:
		"TALK": return QuestData.ObjectiveType.TALK
		"KILL": return QuestData.ObjectiveType.KILL
		"COLLECT": return QuestData.ObjectiveType.COLLECT
		"EXPLORE": return QuestData.ObjectiveType.EXPLORE
		"USE_ITEM": return QuestData.ObjectiveType.USE_ITEM
	return -1

func _dialogue_for_npc(ds, npc_id: String) -> String:
	var npc = ds.get_npc(npc_id)
	if npc == null:
		return ""
	for inc in npc.includes:
		if inc is Dictionary and str(inc.get("type", "")) == "dialogue":
			return str(inc.get("dialogue_id", ""))
	return ""

func _npc_has_quest_include(npc, qid: String) -> bool:
	if npc == null:
		return false
	for inc in npc.includes:
		if inc is Dictionary and str(inc.get("type", "")) == "quest":
			if (inc.get("quest_ids", []) as Array).has(qid):
				return true
	return false

func _find_action_node(tree, action_type: int, qid: String) -> int:
	for ni in range(tree.nodes.size()):
		var node: Dictionary = tree.get_node(ni)
		for choice in node.get("choices", []):
			if int(choice.get("action_type", 0)) == action_type \
					and str((choice.get("action_data", {}) as Dictionary).get("quest_id", "")) == qid:
				return ni
	return -1

func _find_action_choice(tree, node_index: int, action_type: int, qid: String) -> int:
	if node_index < 0:
		return -1
	var node: Dictionary = tree.get_node(node_index)
	var choices: Array = node.get("choices", [])
	for ci in range(choices.size()):
		var choice: Dictionary = choices[ci]
		if int(choice.get("action_type", 0)) == action_type \
				and str((choice.get("action_data", {}) as Dictionary).get("quest_id", "")) == qid:
			return ci
	return -1

func _root_choice_to(tree, target_node: int) -> int:
	var choices: Array = tree.get_choices(0)
	for ci in range(choices.size()):
		if int((choices[ci] as Dictionary).get("next_node", -1)) == target_node:
			return ci
	return -1

## Walk from the dialogue root to the target quest's offer node using the real
## choice chain (root -> first offer, earlier turn-in choices -> next offer),
## then select the requested GIVE_QUEST / COMPLETE_QUEST action.
func _dialogue_quest_action(dlg, npc_id: String, tree_id: String, first_quest: String, qid: String, action_type: int) -> bool:
	_reset_limit()
	var tree = dlg.get_dialogue(tree_id)
	if tree == null:
		return false
	var target_node := _find_action_node(tree, action_type, qid)
	var target_choice := _find_action_choice(tree, target_node, action_type, qid)
	if target_node < 0 or target_choice < 0:
		return false
	var first_node := _find_action_node(tree, DialogueData.DialogActionType.GIVE_QUEST, first_quest)
	var root_ci := _root_choice_to(tree, first_node)
	if root_ci < 0:
		return false
	if not dlg.start_dialogue(npc_id, tree_id):
		return false
	dlg.select_choice(root_ci)
	var guard := 0
	while int(dlg._current_node) < target_node and guard < 8:
		guard += 1
		var cur_tree = dlg.get_dialogue(tree_id)
		var cur := int(dlg._current_node)
		var advance_ci := -1
		var cur_choices: Array = cur_tree.get_node(cur).get("choices", [])
		for ci in range(cur_choices.size()):
			if int((cur_choices[ci] as Dictionary).get("action_type", 0)) == DialogueData.DialogActionType.COMPLETE_QUEST:
				advance_ci = ci
				break
		if advance_ci < 0:
			break
		dlg.select_choice(advance_ci)
	var at_target := int(dlg._current_node) == target_node
	if at_target:
		dlg.select_choice(target_choice)
	dlg.end_dialogue()
	return at_target

## Fire one real world event of the quest's objective type through its service.
func _fire_event(qs, dlg, ds, eh, zm, q: Dictionary) -> bool:
	var target := str(q["target"])
	match str(q["type"]):
		"TALK":
			var tree_id := _dialogue_for_npc(ds, target)
			if tree_id == "":
				return false
			_reset_limit()
			if not dlg.start_dialogue(target, tree_id):
				return false
			dlg.end_dialogue()
			return true
		"EXPLORE":
			var zone = ds.get_zone(target)
			if zone == null:
				return false
			zm.player_entered_zone.emit(_body, zone)
			return true
		"KILL":
			var enemy = ds.get_enemy(target)
			if enemy == null:
				return false
			var script := GDScript.new()
			script.source_code = "extends Node\nvar display_name: String = ''\nvar enemy_data = null\nvar entity_id: String = ''\n"
			script.reload()
			var entity = script.new()
			entity.display_name = str(enemy.display_name)
			entity.enemy_data = enemy
			entity.entity_id = "r22_fake_enemy"
			eh.kill_rewarded.emit(entity, _body, {"player_id": PLAYER_ID, "xp": 1, "gold": 1})
			entity.free()
			return true
		"COLLECT":
			var item = ds.get_item(target)
			if item == null:
				return false
			return _comp.add_item(item, 1)
		"USE_ITEM":
			var use_item = ds.get_item(str(q.get("record_id", "")))
			if use_item == null:
				use_item = ds.get_item(str(q.get("target", "")))
			var inv_svc = root.get_node_or_null("InventoryService")
			if use_item == null or inv_svc == null or not inv_svc.has_signal("item_used"):
				return false
			inv_svc.item_used.emit(PLAYER_ID, use_item, [])
			return true
	return false

func _potion_count(item_id: String = "potion_health_small") -> int:
	var n := 0
	for it in _comp.get_all_items():
		if it != null and str(it.id) == item_id:
			n += int(it.current_stack)
	return n

func _state(qs, qid: String) -> Dictionary:
	return qs.get_player_quests(PLAYER_ID).get(qid, {})

func _obj_current(qs, qid: String) -> int:
	var st := _state(qs, qid)
	var objs: Array = st.get("objectives", [])
	return int(objs[0].get("current", -1)) if not objs.is_empty() else -1

func _run() -> void:
	await process_frame
	await process_frame
	var qs = root.get_node_or_null("QuestService")
	var ds = root.get_node_or_null("DataService")
	var dlg = root.get_node_or_null("DialogService")
	var eh = root.get_node_or_null("EventHub")
	var zm = root.get_node_or_null("ZoneManager")
	var ns = root.get_node_or_null("NotificationService")
	var fsvc = root.get_node_or_null("FactionManager")
	var inv_svc = root.get_node_or_null("InventoryService")
	var pm = root.get_node_or_null("PlayerManager")
	if qs == null or ds == null or dlg == null or eh == null or zm == null or ns == null or fsvc == null or inv_svc == null or pm == null:
		_bad("required autoloads present (QuestService/DataService/DialogService/EventHub/ZoneManager/NotificationService/FactionManager/InventoryService/PlayerManager)")
		_finish()
		return
	_ok("required services present")

	# --- Mount a real local player with a real parented InventoryComponent ----
	_comp = load("res://core/components/inventory_component.gd").new()
	_comp.name = "InventoryComponent"
	_comp.set_owner_id(PLAYER_ID)
	var player_script := GDScript.new()
	player_script.source_code = "extends Node3D\nvar entity_id: String = 'r22_world_quests_probe'\nvar entity_type: int = 1\nvar display_name: String = 'World Quests Probe'\nvar player_id: String = 'r22_world_quests_probe'\nvar seed: int = 0\nvar gold: int = 0\nvar experience: int = 0\nvar level: int = 1\nvar inventory_component = null\nfunc add_gold(a: int) -> void:\n\tgold += a\nfunc add_experience(a: int) -> void:\n\texperience += a\n"
	player_script.reload()
	_body = player_script.new()
	_body.name = "WorldQuestsProbeBody"
	_body.add_child(_comp)
	root.add_child(_body)
	await process_frame
	pm.set_local_player(_body)
	inv_svc.register_inventory(PLAYER_ID, _comp)
	pm.gold = 0
	pm.experience = 0
	ns.notification_sent.connect(_on_notification)
	qs.quest_rewarded.connect(_on_rewarded)

	# --- A. DATA INTEGRITY: every quest, giver, step, reward resolves ----------
	var bad: Array = []
	var total_quests := 0
	for chain in CHAINS:
		var giver := str(chain["giver"])
		var npc = ds.get_npc(giver)
		var zone = ds.get_zone(str(chain["zone"]))
		var tree = dlg.get_dialogue(str(chain["tree"]))
		if npc == null:
			bad.append("%s: giver %s missing" % [str(chain["key"]), giver])
			continue
		if zone == null or not (zone.npcs as Array).has(giver):
			bad.append("%s: giver %s not placed in %s" % [str(chain["key"]), giver, str(chain["zone"])])
		if str(npc.zone_id) != str(chain["zone"]):
			bad.append("%s: giver zone_id %s != %s" % [str(chain["key"]), str(npc.zone_id), str(chain["zone"])])
		if tree == null:
			bad.append("%s: dialogue tree %s missing" % [str(chain["key"]), str(chain["tree"])])
			continue
		var prev_offer := -1
		var prev_complete := -1
		var first_q := str((chain["quests"][0] as Dictionary)["id"])
		for qi in range((chain["quests"] as Array).size()):
			var spec: Dictionary = chain["quests"][qi]
			var qid := str(spec["id"])
			total_quests += 1
			var qdata = ds.get_quest(qid)
			if qdata == null:
				bad.append("%s: quest %s missing" % [str(chain["key"]), qid])
				continue
			if str(qdata.giver_npc_id) != giver:
				bad.append("%s: giver_npc_id %s != %s" % [qid, str(qdata.giver_npc_id), giver])
			if str(qdata.turn_in_npc_id) != giver:
				bad.append("%s: turn_in_npc_id %s != %s" % [qid, str(qdata.turn_in_npc_id), giver])
			if str(qdata.completion_reaction).strip_edges() == "":
				bad.append("%s: empty completion_reaction" % qid)
			if not _npc_has_quest_include(npc, qid):
				bad.append("%s: giver NPC include names no quest %s" % [giver, qid])
			if (qdata.objectives as Array).size() != 1:
				bad.append("%s: expected one objective, got %d" % [qid, (qdata.objectives as Array).size()])
				continue
			var obj: Dictionary = qdata.objectives[0]
			var otype := int(obj.get("type", -1))
			var target := str(obj.get("target", ""))
			var record_id := str(obj.get("record_id", ""))
			if otype != _quest_type_const(str(spec["type"])) or target != str(spec["target"]):
				bad.append("%s: objective %d/%s does not match authored spec" % [qid, otype, target])
			if int(obj.get("count", 0)) != int(spec["count"]):
				bad.append("%s: count %d != spec %d" % [qid, int(obj.get("count", 0)), int(spec["count"])])
			var expected_record := str(spec.get("record_id", target))
			if record_id != expected_record:
				bad.append("%s: record_id %s != expected %s" % [qid, record_id, expected_record])
			match otype:
				QuestData.ObjectiveType.USE_ITEM:
					var use_item = ds.get_item(record_id)
					if use_item == null:
						bad.append("%s: USE_ITEM item %s missing" % [qid, record_id])
					elif str(use_item.display_name) != target:
						bad.append("%s: USE_ITEM target %s != item display_name %s" % [qid, target, str(use_item.display_name)])
				QuestData.ObjectiveType.TALK:
					if ds.get_npc(target) == null:
						bad.append("%s: TALK npc %s missing" % [qid, target])
					elif _dialogue_for_npc(ds, target) == "":
						bad.append("%s: TALK npc %s has no dialogue tree" % [qid, target])
				QuestData.ObjectiveType.EXPLORE:
					if ds.get_zone(target) == null:
						bad.append("%s: EXPLORE zone %s missing" % [qid, target])
				QuestData.ObjectiveType.KILL:
					var enemy = ds.get_enemy(target)
					if enemy == null:
						bad.append("%s: KILL enemy %s missing" % [qid, target])
					else:
						var spawned := false
						for st in ds.get_all_spawn_tables():
							if st == null:
								continue
							for entry in st.entries:
								if entry is Dictionary and str(entry.get("template_id", "")) == target and ds.get_zone(str(st.zone_id)) != null:
									spawned = true
						if not spawned:
							bad.append("%s: KILL enemy %s is in no real spawn table" % [qid, target])
				QuestData.ObjectiveType.COLLECT:
					if ds.get_item(target) == null:
						bad.append("%s: COLLECT item %s missing" % [qid, target])
					else:
						var dropped := false
						for loot_id in ["loot_meadow_litter", "loot_gloam_litter", "loot_wolf", "loot_boar_tusks", "loot_bloom_corruption", "loot_coast_bounty", "loot_sunken_salvage", "loot_salvage_yard"]:
							var loot_path := "res://data/loot_tables/%s.tres" % str(loot_id)
							if not ResourceLoader.exists(loot_path):
								continue
							var loot = load(loot_path)
							if loot == null or not ("entries" in loot):
								continue
							for entry in loot.entries:
								if entry is Dictionary and str(entry.get("item_id", "")) == target:
									dropped = true
						if not dropped:
							bad.append("%s: COLLECT item %s drops from no real loot table" % [qid, target])
			var give_node := _find_action_node(tree, DialogueData.DialogActionType.GIVE_QUEST, qid)
			var give_ci := _find_action_choice(tree, give_node, DialogueData.DialogActionType.GIVE_QUEST, qid)
			var done_node := _find_action_node(tree, DialogueData.DialogActionType.COMPLETE_QUEST, qid)
			var done_ci := _find_action_choice(tree, done_node, DialogueData.DialogActionType.COMPLETE_QUEST, qid)
			if give_node < 0 or give_ci < 0 or done_node < 0 or done_ci < 0:
				bad.append("%s: giver tree lacks GIVE_QUEST/COMPLETE_QUEST choices" % qid)
			elif give_node != done_node:
				bad.append("%s: offer and turn-in choices live on different nodes" % qid)
			else:
				if qi == 0:
					if _root_choice_to(tree, give_node) < 0:
						bad.append("%s: root has no choice into the first offer node" % qid)
				else:
					if prev_complete < 0 or int((tree.get_choices(prev_offer)[prev_complete] as Dictionary).get("next_node", -1)) != give_node:
						bad.append("%s: previous quest turn-in does not open this offer" % qid)
				var accept_next := int((tree.get_choices(give_node)[give_ci] as Dictionary).get("next_node", -1))
				var done_next := int((tree.get_choices(give_node)[done_ci] as Dictionary).get("next_node", -1))
				if accept_next < 0 or accept_next >= tree.nodes.size():
					bad.append("%s: accept choice has no reminder node" % qid)
				if done_next < 0 or done_next >= tree.nodes.size():
					bad.append("%s: turn-in choice has no destination node" % qid)
				if str((tree.get_node(give_node) as Dictionary).get("text", "")).strip_edges() == "":
					bad.append("%s: offer node has no spoken text" % qid)
				prev_offer = give_node
				prev_complete = done_ci
			if int(qdata.gold_reward) != int(spec["gold"]) or int(qdata.xp_reward) != int(spec["xp"]):
				bad.append("%s: gold/xp reward %d/%d != spec" % [qid, int(qdata.gold_reward), int(qdata.xp_reward)])
			var reward_item := str(spec["item"])
			var reward_faction := str(spec["faction"])
			var has_item := false
			for rw in qdata.rewards:
				if rw is Dictionary and str(rw.get("type", "")) == "item":
					if str(rw.get("id", "")) == reward_item and ds.get_item(reward_item) != null:
						has_item = true
				if rw is Dictionary and str(rw.get("type", "")) == "gold" and int(rw.get("quantity", 0)) != int(spec["gold"]):
					bad.append("%s: gold reward array disagrees with spec" % qid)
				if rw is Dictionary and str(rw.get("type", "")) == "experience" and int(rw.get("quantity", 0)) != int(spec["xp"]):
					bad.append("%s: xp reward array disagrees with spec" % qid)
			if reward_item != "" and not has_item:
				bad.append("%s: item reward %s does not resolve in rewards" % [qid, reward_item])
			if reward_faction != "":
				if str(qdata.faction_reward) != reward_faction or int(qdata.faction_amount) <= 0 or ds.get_faction(reward_faction) == null:
					bad.append("%s: faction reward %s does not resolve" % [qid, reward_faction])
	_check(bad.is_empty(), "all %d quest records have placed givers, resolving steps, offer/turn-in dialogue and real rewards" % total_quests, str(bad))
	_check(total_quests == 42, "fourteen chains of three quests are authored (got %d)" % total_quests)

	# --- B. LIVE FLOW PER CHAIN: accept via dialogue, real event, reload, pay once
	for chain in CHAINS:
		var key := str(chain["key"])
		var giver := str(chain["giver"])
		var tree_id := str(chain["tree"])
		var quests: Array = chain["quests"]
		var first_id := str((quests[0] as Dictionary)["id"])
		var second_id := str((quests[1] as Dictionary)["id"])
		var gate_why: String = qs.accept_refusal(PLAYER_ID, second_id, giver)
		_check(gate_why.begins_with("Requires quest:"), "%s: step 2 gated before step 1 is rewarded (%s)" % [key, gate_why])
		var attempted_gate: bool = _dialogue_quest_action(dlg, giver, tree_id, first_id, second_id, DialogueData.DialogActionType.GIVE_QUEST)
		_check(attempted_gate and _state(qs, second_id).is_empty(), "%s: dialogue offer of step 2 is refused before step 1" % key)

		for qi in range(quests.size()):
			var spec: Dictionary = quests[qi]
			var qid := str(spec["id"])
			var qdata = ds.get_quest(qid)
			var otype := _quest_type_const(str(spec["type"]))
			var count := int(spec["count"])
			var offered: bool = _dialogue_quest_action(dlg, giver, tree_id, first_id, qid, DialogueData.DialogActionType.GIVE_QUEST)
			var st := _state(qs, qid)
			_check(offered and int(st.get("state", -1)) == QuestData.QuestState.IN_PROGRESS,
				"%s: %s accepted through the giver's GIVE_QUEST dialogue choice" % [key, qid])
			qs._load_player_quests()
			st = _state(qs, qid)
			var objs: Array = st.get("objectives", [])
			var expected_record := str(spec.get("record_id", spec["target"]))
			_check(int(st.get("state", -1)) == QuestData.QuestState.IN_PROGRESS and not objs.is_empty() \
				and str(objs[0].get("record_id", "")) == expected_record,
				"%s: %s survives a reload after accept with record_id %s" % [key, qid, expected_record])

			var fired := 0
			if count > 1 and otype in [QuestData.ObjectiveType.KILL, QuestData.ObjectiveType.COLLECT]:
				for i in range(count - 1):
					if _fire_event(qs, dlg, ds, eh, zm, spec):
						fired += 1
				_check(fired == count - 1 and int(_state(qs, qid).get("state", -1)) == QuestData.QuestState.IN_PROGRESS \
					and _obj_current(qs, qid) == count - 1,
					"%s: %s advances on real %s events (partial %d/%d)" % [key, qid, str(spec["type"]), fired, count])
				qs._load_player_quests()
				_check(_obj_current(qs, qid) == count - 1, "%s: %s keeps partial progress %d after reload" % [key, qid, count - 1])
			var last_ok := _fire_event(qs, dlg, ds, eh, zm, spec)
			st = _state(qs, qid)
			_check(last_ok and int(st.get("state", -1)) == QuestData.QuestState.COMPLETE and _obj_current(qs, qid) == count,
				"%s: %s reaches COMPLETE on the real %s event" % [key, qid, str(spec["type"])])
			await process_frame
			var reaction := str(qdata.completion_reaction)
			var found_reaction := false
			for rec in _notifications:
				var notif: Dictionary = rec["notification"]
				var msg := str(notif.get("message", ""))
				var data: Dictionary = notif.get("data", {})
				if str(rec["entity"]) == PLAYER_ID and msg.find("Quest Complete: %s" % str(qdata.display_name)) >= 0 \
						and msg.find(reaction) >= 0 and str(data.get("reaction", "")) == reaction:
					found_reaction = true
			_check(found_reaction, "%s: %s completion notification carries reaction line" % [key, qid])
			qs._load_player_quests()
			_check(int(_state(qs, qid).get("state", -1)) == QuestData.QuestState.COMPLETE, "%s: %s survives reload as COMPLETE" % [key, qid])

			var gold_before: int = int(pm.gold)
			var xp_before: int = int(pm.experience)
			var level_before: int = int(pm.level)
			var xp_cost_before: int = int(pm.experience_to_next_level)
			var potions_before := _potion_count(str(spec["item"]))
			var resp_before: int = fsvc.get_reputation(PLAYER_ID, str(spec["faction"])) if str(spec["faction"]) != "" else 0
			var reward_count_before := _reward_log.count(qid)
			var turned_in: bool = _dialogue_quest_action(dlg, giver, tree_id, first_id, qid, DialogueData.DialogActionType.COMPLETE_QUEST)
			st = _state(qs, qid)
			_check(turned_in and int(st.get("state", -1)) == QuestData.QuestState.REWARDED, "%s: %s turned in through the giver's COMPLETE_QUEST choice" % [key, qid])
			_check(int(pm.gold) - gold_before == int(spec["gold"]) and int(_body.gold) >= int(spec["gold"]),
				"%s: %s pays gold once (+%d, got +%d)" % [key, qid, int(spec["gold"]), int(pm.gold) - gold_before])
			# The reward pays exactly spec["xp"]. A level-up subtracts the level
			# cost from the experience field (PlayerManager.level_up_function),
			# so the expected field is the award folded through the real curve.
			var xp_expect: int = xp_before + int(spec["xp"])
			var level_expect: int = level_before
			var cost_cur: int = xp_cost_before
			while xp_expect >= cost_cur and level_expect < LevelCurve.max_level():
				xp_expect -= cost_cur
				level_expect += 1
				cost_cur = int(LevelCurve.level_cost(level_expect))
			_check(int(pm.level) == level_expect and int(pm.experience) == xp_expect,
				"%s: %s pays xp once (+%d, level %d -> %d, exp %d -> %d)" % [key, qid, int(spec["xp"]), level_before, int(pm.level), xp_before, int(pm.experience)])
			var reward_item := str(spec["item"])
			if reward_item != "":
				_check(_potion_count(reward_item) - potions_before == 1, "%s: %s pays %s into the real bag (+1)" % [key, qid, reward_item])
			var reward_faction := str(spec["faction"])
			if reward_faction != "":
				_check(fsvc.get_reputation(PLAYER_ID, reward_faction) - resp_before == int(qdata.faction_amount),
					"%s: %s pays %s reputation +%d" % [key, qid, reward_faction, int(qdata.faction_amount)])
			var reward_title := str(spec.get("title", ""))
			if reward_title != "":
				var tsvc = root.get_node_or_null("TitleService")
				_check(tsvc != null and bool(tsvc.call("_has_title", PLAYER_ID, reward_title)),
					"%s: %s grants the %s title through TitleService" % [key, qid, reward_title])
			_check(_reward_log.count(qid) == reward_count_before + 1, "%s: %s emits quest_rewarded once" % [key, qid])

			var gold_after: int = int(pm.gold)
			var xp_after: int = int(pm.experience)
			var second_try: bool = _dialogue_quest_action(dlg, giver, tree_id, first_id, qid, DialogueData.DialogActionType.COMPLETE_QUEST)
			_check(second_try and int(_state(qs, qid).get("state", -1)) == QuestData.QuestState.REWARDED \
				and int(pm.gold) == gold_after and int(pm.experience) == xp_after \
				and _reward_log.count(qid) == reward_count_before + 1 and str(qs.last_refusal).find("already paid") >= 0,
				"%s: %s refuses a second turn-in and pays nothing" % [key, qid])
			qs._load_player_quests()
			_check(int(_state(qs, qid).get("state", -1)) == QuestData.QuestState.REWARDED, "%s: %s survives reload as REWARDED" % [key, qid])

	# --- C. CLEANUP -----------------------------------------------------------
	ns.notification_sent.disconnect(_on_notification)
	qs.quest_rewarded.disconnect(_on_rewarded)
	qs._player_quests.erase(PLAYER_ID)
	qs._persist_player_quests(PLAYER_ID)
	if "_player_reputations" in fsvc:
		fsvc._player_reputations.erase(PLAYER_ID)
	var tsvc_clean = root.get_node_or_null("TitleService")
	if tsvc_clean != null and "_player_titles" in tsvc_clean:
		tsvc_clean._player_titles.erase(PLAYER_ID)
		if tsvc_clean.has_method("_persist_player_titles"):
			tsvc_clean._persist_player_titles(PLAYER_ID)
	inv_svc.unregister_inventory(PLAYER_ID)
	pm.set_local_player(null)
	root.remove_child(_body)
	_body.queue_free()
	await process_frame
	await process_frame
	_finish()

func _finish() -> void:
	print("--- WORLD QUESTS RECEIPT: %d passed, %d failed ---" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
