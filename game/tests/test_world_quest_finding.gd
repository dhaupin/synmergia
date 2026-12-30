## Receipt: Round 23 quest finding (icons, map markers, giver badge, faction).
##
## Proves with the real DataService, QuestService, FactionManager, FactionUI
## and a mounted player body:
##   * every quest's icon_path is a real Texture2D file and a missing/bad path
##     degrades to the safe quest default without breaking QuestUI;
##   * every quest's map_marker derives a valid kind and every quest names a
##     real zone in plain language;
##   * the giver "!" badge is on only while the NPC offers an available quest
##     and clears on accept / final turn-in (and returns for the unlocked step);
##   * an active objective yields a quest map pin (with marker and place) only
##     while held, then a turn-in pin, then none after turn-in;
##   * turning in the final Gull/Sea chain raises Human Alliance reputation and
##     the real FactionUI row updates live before/after.
##
## Run: godot --headless --path . --script res://tests/test_world_quest_finding.gd
extends SceneTree

const QuestData = preload("res://core/schemas/quest_data.gd")
const PLAYER_ID := "r23_world_quest_finding_probe"

const NEW_CHAINS := {
	"quest_gull_cliff_count": {"marker": "kill", "zone": "zone_gull_island"},
	"quest_gull_kelp_catch": {"marker": "collect", "zone": "zone_gull_island"},
	"quest_gull_nest_break": {"marker": "kill", "zone": "zone_gull_island"},
	"quest_sea_wreck_word": {"marker": "talk", "zone": "zone_sundered_sea"},
	"quest_sea_diver_count": {"marker": "kill", "zone": "zone_sundered_sea"},
	"quest_sea_pearl_tally": {"marker": "collect", "zone": "zone_sundered_sea"},
}

var _pass: int = 0
var _fail: int = 0
var _body: Node3D = null
var _comp: Node = null
var _holder: Node3D = null
var _layer: CanvasLayer = null
var _faction_ui: Node = null
var _marker_script: GDScript = null
var _pins: GDScript = null
var _saved_factions: Dictionary = {}
var _saved_reps: Dictionary = {}
var _saved_wars: Dictionary = {}
var _saved_cooldowns: Dictionary = {}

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

func _quest_state(qs, pid: String, qid: String) -> Dictionary:
	return qs.get_player_quests(pid).get(qid, {})

func _marker_host(npc_id: String, ds) -> Node3D:
	var script := GDScript.new()
	script.source_code = "extends Node3D\nvar npc_data = null\nvar entity_id: String = ''\n"
	script.reload()
	var host: Node3D = script.new()
	host.name = "FindingMarkerHost_" + npc_id
	host.npc_data = ds.get_npc(npc_id)
	host.entity_id = npc_id
	root.add_child(host)
	return host

func _row_named(ui: Node, name_text: String) -> PanelContainer:
	if ui == null:
		return null
	for row in ui.find_children("FactionRow", "PanelContainer", true, false):
		var nm := row.find_child("RowName", true, false) as Label
		if nm != null and nm.text == name_text:
			return row as PanelContainer
	return null

func _row_text(ui: Node, faction_name: String, node_name: String) -> String:
	var row := _row_named(ui, faction_name)
	if row == null:
		return "<no row>"
	var lbl := row.find_child(node_name, true, false) as Label
	return lbl.text if lbl != null else "<no label>"

func _run() -> void:
	await process_frame
	await process_frame
	var qs = root.get_node_or_null("QuestService")
	var ds = root.get_node_or_null("DataService")
	var pm = root.get_node_or_null("PlayerManager")
	var fsvc = root.get_node_or_null("FactionManager")
	var inv_svc = root.get_node_or_null("InventoryService")
	var eh = root.get_node_or_null("EventHub")
	if qs == null or ds == null or pm == null or fsvc == null or inv_svc == null or eh == null:
		_bad("required autoloads present")
		_finish()
		return
	_ok("required services present")
	_pins = load("res://core/world/quest_map_pins.gd")
	_marker_script = load("res://core/world/quest_giver_marker.gd")
	var ui_script = load("res://ui/components/quest_ui.gd")
	_check(_pins != null and _marker_script != null and ui_script != null,
		"quest finding scripts load (pins, giver marker, QuestUI)")

	# --- Mount the real local player body + real InventoryComponent ----------
	_comp = load("res://core/components/inventory_component.gd").new()
	_comp.name = "InventoryComponent"
	_comp.set_owner_id(PLAYER_ID)
	var player_script := GDScript.new()
	player_script.source_code = "extends Node3D\nvar entity_id: String = 'r23_world_quest_finding_probe'\nvar entity_type: int = 1\nvar display_name: String = 'Quartermaster'\nvar player_id: String = 'r23_world_quest_finding_probe'\nvar seed: int = 0\nvar gold: int = 0\nvar experience: int = 0\nvar level: int = 10\nvar inventory_component = null\nfunc add_gold(a: int) -> void:\n\tgold += a\nfunc add_experience(a: int) -> void:\n\texperience += a\n"
	player_script.reload()
	_body = player_script.new()
	_body.name = "WorldQuestFindingProbeBody"
	_body.add_child(_comp)
	root.add_child(_body)
	await process_frame
	pm.set_local_player(_body)
	inv_svc.register_inventory(PLAYER_ID, _comp)
	pm.gold = 0
	pm.experience = 0
	qs._player_quests.erase(PLAYER_ID)

	# The real FactionManager needs the four faction records registered so the
	# FactionUI roster has a Human Alliance row to draw (same setup as
	# test_faction_panel). Save and restore the service state at cleanup.
	_saved_factions = fsvc._factions.duplicate()
	_saved_reps = fsvc._player_reputations.duplicate(true)
	_saved_wars = fsvc._active_wars.duplicate(true)
	_saved_cooldowns = fsvc._war_cooldowns.duplicate()
	fsvc._factions.clear()
	fsvc._player_reputations.clear()
	fsvc._active_wars.clear()
	fsvc._war_cooldowns.clear()
	for path in ["res://data/factions/faction_human.tres", "res://data/factions/faction_akkan.tres", "res://data/factions/faction_neutral.tres", "res://data/factions/faction_synthetic.tres"]:
		var fres = load(path)
		if fres != null:
			fsvc.register_faction(fres)

	# --- A. EVERY QUEST: icon file, marker kind, real place ------------------
	var zone_names := {}
	for z in ds.get_all_zones():
		if z != null:
			zone_names[str(z.display_name)] = true
	var bad_icons: Array = []
	var bad_markers: Array = []
	var bad_places: Array = []
	var quest_count := 0
	for q in ds.get_all_quests():
		if q == null:
			continue
		quest_count += 1
		var qid := str(q.id)
		var icon_path := str(q.icon_path)
		if icon_path.strip_edges() == "" or not FileAccess.file_exists(icon_path):
			bad_icons.append("%s: icon path missing (%s)" % [qid, icon_path])
		else:
			var tex: Variant = load(icon_path)
			if not (tex is Texture2D):
				bad_icons.append("%s: icon is not a Texture2D (%s)" % [qid, icon_path])
		var marker := str(_pins.marker_for(q))
		if not (_pins.MARKER_KEYS as Array).has(marker):
			bad_markers.append("%s: marker %s not valid" % [qid, marker])
		var authored := str(q.map_marker).strip_edges().to_lower()
		if authored != "" and authored != marker:
			bad_markers.append("%s: authored marker %s != read %s" % [qid, authored, marker])
		var place := str(_pins.quest_place_text(q, ds))
		if place == "" or not zone_names.has(place):
			bad_places.append("%s: place '%s' is not a real zone name" % [qid, place])
	_check(quest_count >= 58 and bad_icons.is_empty(),
		"every quest (%d) has a real icon file that loads as Texture2D" % quest_count, str(bad_icons.slice(0, 4)))
	_check(bad_markers.is_empty(), "every quest's map_marker reads a valid kind (kill/collect/explore/talk)", str(bad_markers.slice(0, 4)))
	_check(bad_places.is_empty(), "every quest names a real zone in plain language", str(bad_places.slice(0, 4)))

	var default_tex: Texture2D = ui_script.quest_icon_texture("")
	var bad_tex: Texture2D = ui_script.quest_icon_texture("res://icons/quests/__missing_quest_icon__.png")
	var good_tex: Texture2D = ui_script.quest_icon_texture("res://icons/quests/waypoint.png")
	_check(default_tex != null and bad_tex != null,
		"QuestUI.quest_icon_texture degrades an empty and a bad icon_path to a safe non-null default")
	_check(good_tex != null and default_tex == good_tex,
		"the safe default is the real waypoint quest icon")
	var sample_q = ds.get_quest("quest_gull_cliff_count")
	_check(sample_q != null and str(sample_q.icon_path) == "res://icons/quests/tide_salvage.png",
		"QuestUI icon reader points at the authored quest icon_path")

	for qid in NEW_CHAINS:
		var spec: Dictionary = NEW_CHAINS[qid]
		var q = ds.get_quest(qid)
		if q == null:
			_bad("new quest %s exists" % qid)
			continue
		var marker := str(_pins.marker_for(q))
		var place := str(_pins.quest_place_text(q, ds))
		var zone = ds.get_zone(str(spec["zone"]))
		var want_place := str(zone.display_name) if zone != null else ""
		_check(marker == str(spec["marker"]) and place == want_place and want_place != "",
			"%s marker=%s place=%s" % [qid, marker, place])

	# --- B. GIVER BADGE: on only while the giver offers work ----------------
	var gull_giver := "npc_gull_cairn_watcher"
	_holder = _marker_host(gull_giver, ds)
	_check(_holder != null and _holder.npc_data != null, "giver host carries the real Gull cairn watcher NPCData")
	var label = _marker_script.refresh(_holder, PLAYER_ID)
	_check(label != null and label.visible and label.text == "!",
		"giver badge is ON over Nessa while quest_gull_cliff_count is available")
	_check(bool(qs.accept_quest(PLAYER_ID, "quest_gull_cliff_count", gull_giver)) \
		and int(_quest_state(qs, PLAYER_ID, "quest_gull_cliff_count").get("state", -1)) == QuestData.QuestState.IN_PROGRESS,
		"accept_quest takes the Gull chain's first step")
	label = _marker_script.refresh(_holder, PLAYER_ID)
	_check(label == null or not label.visible,
		"giver badge clears the moment the available chain is accepted")
	qs.update_quest_progress(PLAYER_ID, QuestData.ObjectiveType.KILL, "coast_pecker", 3)
	_check(int(_quest_state(qs, PLAYER_ID, "quest_gull_cliff_count").get("state", -1)) == QuestData.QuestState.COMPLETE,
		"Gull step 1 completes on coastal pecker progress")
	_check(bool(qs.turn_in_quest(PLAYER_ID, "quest_gull_cliff_count", gull_giver)),
		"Gull step 1 turns in at Nessa")
	label = _marker_script.refresh(_holder, PLAYER_ID)
	_check(label != null and label.visible, "giver badge returns when the unlocked second step becomes available")
	qs.accept_quest(PLAYER_ID, "quest_gull_kelp_catch", gull_giver)
	label = _marker_script.refresh(_holder, PLAYER_ID)
	_check(label == null or not label.visible, "giver badge clears when step 2 is accepted")
	qs.update_quest_progress(PLAYER_ID, QuestData.ObjectiveType.COLLECT, "res_kelp_fiber", 3)
	qs.turn_in_quest(PLAYER_ID, "quest_gull_kelp_catch", gull_giver)
	qs.accept_quest(PLAYER_ID, "quest_gull_nest_break", gull_giver)
	label = _marker_script.refresh(_holder, PLAYER_ID)
	_check(label == null or not label.visible, "giver badge stays off on the accepted final step")
	check_reward_state(qs, "quest_gull_nest_break")

	# --- C. FACTION STANDING: FactionUI before and after final turn-in -------
	fsvc.modify_reputation(PLAYER_ID, "faction_human", 0)
	_layer = CanvasLayer.new()
	_layer.name = "QuestFindingFactionLayer"
	root.add_child(_layer)
	_faction_ui = load("res://ui/social/faction_ui.gd").new()
	_layer.add_child(_faction_ui)
	await process_frame
	await process_frame
	_faction_ui.open(PLAYER_ID)
	await process_frame
	await process_frame
	var rep_before_text := _row_text(_faction_ui, "Human Alliance", "RowRep")
	var rank_before_text := _row_text(_faction_ui, "Human Alliance", "RowRank")
	_check(rep_before_text == "0 reputation",
		"FactionUI shows Human Alliance at 0 reputation before the chain turn-in (%s)" % rep_before_text)
	var rep_before: int = int(fsvc.get_reputation(PLAYER_ID, "faction_human"))
	_check(bool(qs.turn_in_quest(PLAYER_ID, "quest_gull_nest_break", gull_giver)),
		"the final Gull step turns in at Nessa")
	await process_frame
	await process_frame
	var rep_after: int = int(fsvc.get_reputation(PLAYER_ID, "faction_human"))
	var rep_after_text := _row_text(_faction_ui, "Human Alliance", "RowRep")
	_check(rep_after - rep_before == 25 and rep_after_text == "25 reputation",
		"FactionUI updates live to 25 reputation after turn-in (%s -> %s)" % [rep_before_text, rep_after_text])
	_check(rank_before_text == _row_text(_faction_ui, "Human Alliance", "RowRank"),
		"standing word stays a real phrase either side of the turn-in (%s)" % rank_before_text)
	label = _marker_script.refresh(_holder, PLAYER_ID)
	_check(label == null or not label.visible,
		"giver badge stays OFF after the final chain turn-in (no further work offered)")

	# --- D. MAP MARKER: offered -> active objective -> turn-in -> cleared ----
	var sea_q := "quest_sea_wreck_word"
	var sea_giver := "npc_sundered_wreck_diver"
	# The map caps pins nearest-first (MAX_PINS) and round 24 adds five more
	# hub givers with offers, so stand the player at the Sea giver before
	# asking the map for the Sea offer pin (the map is a local picture).
	for op in _pins.offer_pins(PLAYER_ID):
		if str(op.get("npc_id", "")) == sea_giver and op.get("position") is Vector3:
			_body.global_position = op.get("position")
			break
	await process_frame
	var offer_before := false
	for p in _pins.pins_for(PLAYER_ID):
		if str(p.get("kind", "")) == "offer" and str(p.get("npc_id", "")) == sea_giver:
			offer_before = true
	_check(offer_before, "the real quest book offers the Sea chain with a giver pin before accept")
	_check(bool(qs.accept_quest(PLAYER_ID, sea_q, sea_giver)), "Sea chain step 1 accepts")
	var active_pin: Dictionary = {}
	for p in _pins.pins_for(PLAYER_ID):
		if str(p.get("quest_id", "")) == sea_q and str(p.get("kind", "")) == "objective":
			active_pin = p
			break
	_check(not active_pin.is_empty() and str(active_pin.get("marker", "")) == "talk" \
			and str(active_pin.get("place", "")) == "Sundered Sea" and active_pin.get("position") is Vector3,
		"an active Sea quest shows a map pin with marker=talk and place=Sundered Sea")
	qs.update_quest_progress(PLAYER_ID, QuestData.ObjectiveType.TALK, "npc_salvor_wreck", 1)
	var still_objective := false
	var turn_in_pin: Dictionary = {}
	for p in _pins.pins_for(PLAYER_ID):
		if str(p.get("quest_id", "")) == sea_q:
			if str(p.get("kind", "")) == "objective":
				still_objective = true
			if str(p.get("kind", "")) == "turn_in":
				turn_in_pin = p
	_check(not still_objective and not turn_in_pin.is_empty() and str(turn_in_pin.get("marker", "")) == "talk",
		"once COMPLETE, the objective pin is replaced by one talk turn-in pin")
	_check(bool(qs.turn_in_quest(PLAYER_ID, sea_q, sea_giver)), "Sea chain step 1 turns in")
	var stale := false
	for p in _pins.pins_for(PLAYER_ID):
		if str(p.get("quest_id", "")) == sea_q:
			stale = true
	_check(not stale, "turning in clears every map pin for that quest")

	# --- E. CLEANUP ----------------------------------------------------------
	if _holder != null and is_instance_valid(_holder):
		root.remove_child(_holder)
		_holder.queue_free()
	if _faction_ui != null and is_instance_valid(_faction_ui):
		_faction_ui.queue_free()
	if _layer != null and is_instance_valid(_layer):
		_layer.queue_free()
	qs._player_quests.erase(PLAYER_ID)
	qs._persist_player_quests(PLAYER_ID)
	if "_factions" in fsvc:
		fsvc._factions = _saved_factions
	fsvc._player_reputations = _saved_reps
	if "_active_wars" in fsvc:
		fsvc._active_wars = _saved_wars
	if "_war_cooldowns" in fsvc:
		fsvc._war_cooldowns = _saved_cooldowns
	inv_svc.unregister_inventory(PLAYER_ID)
	pm.set_local_player(null)
	root.remove_child(_body)
	_body.queue_free()
	await process_frame
	await process_frame
	_finish()

func check_reward_state(qs, qid: String) -> void:
	var st := _quest_state(qs, PLAYER_ID, qid)
	_check(int(st.get("state", -1)) == QuestData.QuestState.IN_PROGRESS,
		"%s is active before its final objective is credited" % qid)
	var objs: Array = st.get("objectives", [])
	if not objs.is_empty():
		var obj: Dictionary = objs[0]
		qs.update_quest_progress(PLAYER_ID, int(obj.get("type", 0)), str(obj.get("target", "")), int(obj.get("required", 1)), str(obj.get("record_id", "")))
	var complete: bool = int(_quest_state(qs, PLAYER_ID, qid).get("state", -1)) == QuestData.QuestState.COMPLETE
	_check(complete, "%s reaches COMPLETE on its real objective target" % qid)

func _finish() -> void:
	print("--- WORLD QUEST FINDING RECEIPT: %d passed, %d failed ---" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
