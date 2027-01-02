## DialogService - NPC dialogue loading and state management
## Loads DialogueData resources from data/dialogues/*.tres and drives DialogUI.
extends Node
# QoSService uses static shim methods (AGENTS.md allowlist); the const is required.
const QoSService = preload("res://core/autoload/qos_service.gd")

## The durable deed book the housing service writes (`housing:owned`).
## Dialogue reads the same store instead of keeping a copy or new state -- and
## it asks the SERVICE where that store lives, because a reader that spells the
## unnamed "default" store reads a different book the moment housing names one
## (T159-SYN-N168D: the Herald's deep answers stopped seeing a held deed).
const DictStore = preload("res://adapters/persistence/dict_store.gd")
const HousingSvc = preload("res://core/services/housing_service.gd")

## Tree-safe GameLog lookup (script-mode-safe; the bare identifier
## fails compile when autoloads are absent -- script mode has no autoloads).
func _glog() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("GameLog")) if tree and tree.root else null

## Tree-safe QuestService lookup (script-mode-safe).
func _quest_svc() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("QuestService")) if tree and tree.root else null

## Tree-safe FactionManager lookup (round 25: rank-gated choices and
## reputation source hand-ins).
func _faction_svc() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("FactionManager")) if tree and tree.root else null

## One law for choice visibility: a choice with no condition fields is
## visible (every existing tree unchanged). Optional fields:
##   faction_id + min_rank / max_rank : standing rung gate (0-based)
##   requires_rep_source              : visible only while that authored
##                                      source can be handed in right now
## Both filters apply when both are present. A missing service or faction
## refuses closed so a gate never leaks open.
func _choice_allowed(choice: Dictionary) -> bool:
	var player_id := get_local_player_id()
	var fsvc := _faction_svc()
	var rep_src: String = str(choice.get("requires_rep_source", ""))
	if rep_src != "":
		if fsvc == null or not fsvc.has_method("can_turn_in_source"):
			return false
		if not bool(fsvc.can_turn_in_source(player_id, rep_src)):
			return false
	var fid: String = str(choice.get("faction_id", ""))
	if fid != "":
		var min_rank: int = int(choice.get("min_rank", 0))
		var max_rank: int = int(choice.get("max_rank", -1))
		if fsvc == null or not fsvc.has_method("rank_index"):
			return false
		var rep: int = int(fsvc.get_reputation(player_id, fid))
		var rung: int = int(fsvc.rank_index(fid, rep))
		if rung < min_rank:
			return false
		if max_rank >= 0 and rung > max_rank:
			return false
	return true

## The choices a player may pick on a node right now, in authored order.
func _visible_choices(node_index: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if _current_dialogue == null:
		return out
	for choice in _current_dialogue.get_choices(node_index):
		if _choice_allowed(choice):
			out.append(choice)
	return out

## Tree-safe FollowService lookup (script-mode-safe).
func _follow_svc() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("FollowService")) if tree and tree.root else null

## Tree-safe WaypointService lookup (script-mode-safe).
func _waypoint_svc() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("WaypointService")) if tree and tree.root else null

## Tree-safe InventoryService lookup (script-mode-safe).
func _inv_svc() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("InventoryService")) if tree and tree.root else null

## Tree-safe TitleService lookup (script-mode-safe).
func _title_svc() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("TitleService")) if tree and tree.root else null

## Tree-safe SkillAcademyService lookup (script-mode-safe).
func _academy_svc() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("SkillAcademyService")) if tree and tree.root else null

## Tree-safe _pmgr() lookup (script-mode-safe).
func _pmgr() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("PlayerManager")) if tree and tree.root else null

## Resolve an Item resource by id through DataService (the static data
## catalog), late-loaded so script-mode receipts stay autoload-safe.
func _resolve_item(item_id: String):
	if item_id.is_empty():
		return null
	var ds = _data_svc()
	if ds != null and ds.has_method("get_item"):
		return ds.get_item(item_id)
	return null

func _data_svc() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("DataService")) if tree and tree.root else null

## Singleton instance (use singleton() to access)
static var _instance: Node = null
func _enter_tree() -> void:
	# Converge singleton() onto the autoload instance. Without this,
	# singleton() lazily created a SECOND DialogService and UI code
	# bound to its signals while npc_entity.gd emitted on the autoload
	# -- split brain, DialogUI never received dialogue_started.
	if _instance == null:
		_instance = self
static func singleton() -> Node:
	if _instance == null:
		_instance = load("res://core/services/dialog_service.gd").new()
		_instance._ready()
	return _instance

## BBCode XSS escape (AGENTS.md "Security: BBCode XSS").
## DialogUI renders user-supplied text in RichLabels; unescaped [ and ]
## let a player inject formatting/color/URL tags. We neutralize '[' to
## the [lb] literal-bracket tag; a bare ']' cannot open a tag, so it
## needs no escaping (escaping it corrupted the [lb] we had inserted).
static func _esc(text: String) -> String:
	return text.replace("[", "[lb]")

const DialogueData = preload("res://core/schemas/dialogue_data.gd")
const QuestDataSchema = preload("res://core/schemas/quest_data.gd")
# ShopUI and UIStyles are not autoloads (class_name only).
# MenuManager is NOT preloaded here: it pulls in dialog_ui.gd at
# parse time, which preloads dialog_service.gd (this file), forming
# a 3-node cyclic preload that 4.7.2 rejects. MenuManager exposes a
# static open_menu() facade, so the call site below resolves it
# lazily via the class_name registered when menu_manager.gd loads.
# ShopUI is a UI screen (T097): loaded on first OPEN_SHOP, not with
# the autoload compile.
const UIStyles = preload("res://ui/components/ui_styles.gd")

var _dialogues: Dictionary = {}
var _current_dialogue: DialogueData = null
var _current_node: int = 0
## The NPC entity id the CURRENT conversation was opened with. The tree's
## own `npc_id` is the AUTHORING id (who the copy was written for); when two
## NPCs share one tree (the capital instances reuse the village trees) it is
## not the NPC the player is standing in front of. TALK quest credit keys off
## the NPCData id, so dialogue_ended must carry THIS, not the tree's.
var _current_npc_id: String = ""
var _dialogue_seen: Dictionary = {}  # dialogue_id -> max node index reached (per-player memory, prd-dialogue sec.3)
## Per-visit repeat-talk memory: "tree|node|speaker" -> the last few variant
## row ids shown at that node, oldest first. In-memory beside _dialogue_seen;
## never persisted or sent over the wire.
var _talk_memory: Dictionary = {}
const TALK_MEMORY_DEPTH := 3
## Pending next-unwalked hint per dialogue tree (T142): tree_id ->
## {"place_id": String, "title": String}, recorded when a next_unwalked
## "some" row is spoken and cleared when its callback row is shown or the
## talk memory resets. In-memory; never persisted or sent over the wire.
var _hint_choices: Dictionary = {}
var _shown_node: Dictionary = {}  # the node view presented for the current step

signal dialogue_started(npc_id: String, dialogue_id: String)
signal dialogue_ended(npc_id: String, dialogue_id: String)
signal node_changed(node_index: int, node_data: Dictionary)
signal action_executed(action_type: int, action_data: Dictionary)

func _ready() -> void:
	_load_dialogues()
	var _gl := _glog()
	if _gl:
		_gl.info("DialogService: Loaded %d dialogues" % _dialogues.size())

const ResourceScan = preload("res://core/frame/srv/resource_scan.gd")

func _load_dialogues() -> void:
	# Export-safe scan: the pack stores .tres as .res + .tres.remap.
	var paths := ResourceScan.list_resources("res://data/dialogues")
	if paths.is_empty() and DirAccess.open("res://data/dialogues") == null:
		var _gl := _glog()
		if _gl:
			_gl.warn("DialogService: No data/dialogues/ directory")
		return
	for p in paths:
		var dialogue: DialogueData = load(p)
		if dialogue and dialogue.id != "":
			_dialogues[dialogue.id] = dialogue

func get_dialogue(dialogue_id: String) -> DialogueData:
	return _dialogues.get(dialogue_id)

## Test/debug override for the weather band. Empty = read the live band from
## the world's AmbienceDriver (the node that resolves weather.gd).
var weather_band_override: String = ""
## Test/debug override for the named weather event (a weather_events id).
## Empty = read the active events from the live AmbienceDriver.
var weather_event_override: String = ""

func set_weather_band_override(band: String) -> void:
	weather_band_override = band

func set_weather_event_override(event_id: String) -> void:
	weather_event_override = event_id.to_lower()

## The weather band the player is under right now: the resolved state name
## (clear / cloudy / rain / storm / aurora) from the world's AmbienceDriver.
## Empty before the first resolve (no driver, lobby, headless script).
func current_weather_band() -> String:
	if weather_band_override != "":
		return weather_band_override.to_lower()
	var drv := _ambience_driver()
	if drv != null and drv.has_method("current_band"):
		return str(drv.current_band()).to_lower()
	return ""

## The active named weather event ids right now (storm_pack, fog_mystery,
## aurora_window, kp_gate, bloom_stir), read from the AmbienceDriver.
func current_weather_events() -> Array:
	if weather_event_override != "":
		return [weather_event_override.to_lower()]
	var drv := _ambience_driver()
	if drv != null and drv.has_method("current_sky_events"):
		return drv.current_sky_events()
	return []

## The primary named weather event, or "" when the sky names none.
func current_weather_event() -> String:
	var evs := current_weather_events()
	return str(evs[0]) if not evs.is_empty() else ""

func _ambience_driver() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return null
	var drv: Node = tree.root.find_child("AmbienceDriver", true, false)
	if drv == null and tree.current_scene != null:
		drv = tree.current_scene.find_child("AmbienceDriver", true, false)
	return drv

## The local player's housing deed plot id, read fresh from the durable deed
## book the housing service writes (`housing:owned`). Empty when the player
## holds no deed, when the deed is gone, or when it moved to another plot;
## a deed row then stops matching and the authored greeting returns.
func _local_deed_plot() -> String:
	var pid := get_local_player_id()
	if pid == "":
		return ""
	var raw: Variant = DictStore.new(str(HousingSvc.STORE_NAME)).get_kv("housing:owned")
	if not (raw is Dictionary):
		return ""
	var plots: Array = (raw as Dictionary).keys()
	plots.sort()
	for plot_id in plots:
		var deed: Variant = (raw as Dictionary)[plot_id]
		if deed is Dictionary and str((deed as Dictionary).get("owner_id", "")) == pid:
			return str(plot_id)
	return ""

## Test / script seam: pin the local place id without a live ZoneManager.
## Empty clears the override and restores the live zone lookup.
var _local_place_override: String = ""
## Test / script seam: pin the last walked place id without a live ledger.
## Empty clears the override and restores the live ZoneManager lookup.
var _last_band_override: String = ""


func set_local_place_override(place_id: String) -> void:
	_local_place_override = place_id.strip_edges()


func set_last_band_override(place_id: String) -> void:
	_last_band_override = place_id.strip_edges()


## The zone the local player stands in, or "" outside every zone.
func _local_place_id() -> String:
	if _local_place_override != "":
		return _local_place_override
	var pm := _pmgr()
	var player = pm.get_local_player() if pm != null and pm.has_method("get_local_player") else null
	if player == null or not is_instance_valid(player):
		return ""
	var tree := Engine.get_main_loop() as SceneTree
	var zm = tree.root.get_node_or_null("ZoneManager") if tree and tree.root else null
	if zm != null and zm.has_method("get_entity_zone_id"):
		return str(zm.get_entity_zone_id(player))
	return ""


## The last place the local player walked this session, from the shared
## ZoneManager visit ledger (T131). A band id when the last walked place was
## a band; a zone id when it was a zone; "" with no walk yet.
func _local_last_band_id() -> String:
	if _last_band_override != "":
		return _last_band_override
	var pm := _pmgr()
	var player = pm.get_local_player() if pm != null and pm.has_method("get_local_player") else null
	if player == null or not is_instance_valid(player):
		return ""
	var tree := Engine.get_main_loop() as SceneTree
	var zm = tree.root.get_node_or_null("ZoneManager") if tree and tree.root else null
	if zm != null and zm.has_method("last_visited_place_id"):
		var eid := str(player.entity_id) if "entity_id" in player else ""
		return str(zm.last_visited_place_id(eid))
	return ""


## The places the local player has walked this session, from the shared
## ZoneManager visit ledger (T138). Empty when no local player is set.
func _local_visited_place_ids() -> Array:
	var pm := _pmgr()
	var player = pm.get_local_player() if pm != null and pm.has_method("get_local_player") else null
	if player == null or not is_instance_valid(player):
		return []
	var tree := Engine.get_main_loop() as SceneTree
	var zm = tree.root.get_node_or_null("ZoneManager") if tree and tree.root else null
	if zm != null and zm.has_method("visited_place_ids"):
		var eid := str(player.entity_id) if "entity_id" in player else ""
		return zm.visited_place_ids(eid)
	return []


## The weather-, deed- or lore-aware line for this node, or the node's own
## text. Reads the data/dialogue_variants table through DataService: a row
## applies when its weather_band (and weather_event, when set) matches the
## current sky, its deed_plot (when set) matches the local player's deed from
## the durable housing store, its lore_zone (when set) matches the zone the
## local player stands in, its last_band (when set) matches the last place in
## the shared visit ledger, and its dialogue_id / node_index / speaker narrow
## to this line. A row's `{lore_detail}` is filled from its lore source (the
## walked band, else the standing zone) world_content overview. Candidate rows sort by priority (high wins),
## visit_ordinal (low first), then id. Among the rows that match, the first
## one not used in the last TALK_MEMORY_DEPTH talks at this node wins; when all
## were used, the one used longest ago wins. With one matching row the pick is
## unchanged, so repeat memory never blanks a line.
func _weather_variant_text(node: Dictionary, base_text: String, remember := true) -> String:
	var band := current_weather_band()
	var events := current_weather_events()
	if _current_dialogue == null:
		return base_text
	var ds = _data_svc()
	if ds == null or not ds.has_method("get_all_dialogue_variants"):
		return base_text
	var tree_id := str(_current_dialogue.id)
	var spk := str(node.get("speaker", ""))
	var deed_plot := _local_deed_plot()
	var current_place := _local_place_id()
	var last_band_walked := _local_last_band_id()
	# T138: whether an unwalked place exists, and the shared hint sentence,
	# both from the same helper and ledger the card, Chronicle and Codex read.
	var next_visited := _local_visited_place_ids()
	var next_state := ""
	var next_hint := ""
	if ds.has_method("next_unwalked_place") and ds.has_method("next_unwalked_hint"):
		next_state = "none" if ds.next_unwalked_place(next_visited).is_empty() else "some"
		next_hint = str(ds.next_unwalked_hint(next_visited))
	# T142: the callback state for this tree's pending hint. "arrived" when the
	# place this tree hinted is now in the visited ledger; the title fills the
	# callback line's `{hinted_place}`.
	var hint_state := ""
	var hinted_title := ""
	var hinted_detail := ""
	var pending_hint: Dictionary = _hint_choices.get(tree_id, {})
	if not pending_hint.is_empty():
		var hinted_id := str(pending_hint.get("place_id", ""))
		if hinted_id != "" and next_visited.has(hinted_id):
			hint_state = "arrived"
			hinted_title = str(pending_hint.get("title", hinted_id))
			if ds.has_method("get_place_detail"):
				hinted_detail = str(ds.get_place_detail(hinted_id))
	var candidates: Array = []
	for row in ds.get_all_dialogue_variants():
		if row == null or not row.has_method("applies_to"):
			continue
		if row.applies_to(band, events, tree_id, _current_node, spk, deed_plot, current_place, last_band_walked, next_state, hint_state):
			candidates.append(row)
	if candidates.is_empty():
		return base_text
	candidates.sort_custom(func(a, b): return _variant_better(_variant_rank(a), _variant_rank(b)))
	var mem_key := "%s|%d|%s" % [tree_id, _current_node, spk]
	var recent: Array = _talk_memory.get(mem_key, [])
	var chosen = candidates[0]
	var fresh := false
	for row in candidates:
		if not recent.has(str(row.get("id"))):
			chosen = row
			fresh = true
			break
	if not fresh:
		# Every candidate was used recently: take the one used longest ago.
		var oldest_pos := 9999
		for row in candidates:
			var pos := recent.find(str(row.get("id")))
			if pos >= 0 and pos < oldest_pos:
				oldest_pos = pos
				chosen = row
	if remember:
		var used: Array = recent.duplicate()
		used.append(str(chosen.get("id")))
		while used.size() > TALK_MEMORY_DEPTH:
			used.pop_front()
		_talk_memory[mem_key] = used
		# T142: a spoken next-unwalked hint becomes this tree's pending hint;
		# a spoken callback consumes it, so the receipt fires once per choice.
		if str(chosen.get("next_unwalked")) == "some" and ds.has_method("next_unwalked_place"):
			var nxt: Dictionary = ds.next_unwalked_place(next_visited)
			if not nxt.is_empty():
				note_hint_choice(tree_id, str(nxt.get("place_id", "")), str(nxt.get("title", "")))
		elif str(chosen.get("hint_return")) == "arrived":
			_hint_choices.erase(tree_id)
	var lore_source := str(chosen.lore_source_id()) if chosen.has_method("lore_source_id") else ""
	if lore_source == "":
		lore_source = str(chosen.get("lore_zone")) if chosen.get("lore_zone") != null else ""
	var lore_detail := ""
	if lore_source != "" and ds.has_method("get_lore_detail"):
		lore_detail = str(ds.get_lore_detail(lore_source))
	if chosen.has_method("resolved_text"):
		return str(chosen.resolved_text(lore_detail, next_hint, hinted_title, hinted_detail))
	return str(chosen.get("text"))

func _variant_rank(row) -> Array:
	return [int(row.get("priority")), int(row.get("visit_ordinal")), str(row.get("id"))]

func _variant_better(a: Array, b: Array) -> bool:
	if int(a[0]) != int(b[0]):
		return int(a[0]) > int(b[0])
	if int(a[1]) != int(b[1]):
		return int(a[1]) < int(b[1])
	return str(a[2]) < str(b[2])

## Record the next-unwalked hint a tree just gave, so its opening node can
## acknowledge the walk when the local player arrives (T142). Also a test
## seam for rows that need a pending hint without walking the tree.
func note_hint_choice(tree_id: String, place_id: String, title: String) -> void:
	if tree_id == "" or place_id == "":
		return
	_hint_choices[tree_id] = {"place_id": place_id, "title": title if title != "" else place_id}

## The pending next-unwalked hint for a tree, or {} when none is pending.
func pending_hint_choice(tree_id: String) -> Dictionary:
	return (_hint_choices.get(tree_id, {}) as Dictionary).duplicate()

## Clear the per-visit repeat-talk memory and pending hint receipts (tests
## and a fresh session).
func reset_talk_memory() -> void:
	_talk_memory.clear()
	_hint_choices.clear()

func recent_talk_rows(tree_id: String, node_index: int, speaker: String) -> Array:
	var mem_key := "%s|%d|%s" % [tree_id, node_index, speaker]
	return (_talk_memory.get(mem_key, []) as Array).duplicate()

func start_dialogue(npc_id: String, dialogue_id: String) -> bool:
	# QoS: Rate limit dialogue starts
	var player_id := get_local_player_id()
	if QoSService and player_id and not QoSService.rate_limit(player_id, "dialogue"):
		return false

	var dialogue: DialogueData = get_dialogue(dialogue_id)
	if dialogue == null:
		var _gl := _glog()
		if _gl:
			_gl.warn("DialogService: Dialogue not found: %s" % _esc(dialogue_id))
		return false
	_current_dialogue = dialogue
	_current_npc_id = _esc(npc_id)
	_current_node = 0
	_mark_seen(dialogue_id, 0)
	dialogue_started.emit(_current_npc_id, _esc(dialogue_id))
	node_changed.emit(_current_node, _present_current_node())
	return true

func advance() -> Dictionary:
	if _current_dialogue == null or _current_dialogue.nodes.is_empty():
		end_dialogue()
		return {}
	var node := _current_dialogue.get_node(_current_node)
	if not _has_choices(node):
		var leaving: Dictionary = node
		_current_node += 1
		# Node action fires on advance-out of auto-advance nodes (prd-dialogue sec.5:
		# choice actions fire in select_choice; node actions fire when leaving).
		_execute_node_action(leaving)
	if _current_node < 0 or _current_node >= _current_dialogue.nodes.size():
		end_dialogue()
		return {}
	var node_dict := _present_current_node()
	node_changed.emit(_current_node, node_dict)
	return node_dict

func select_choice(choice_index: int) -> Dictionary:
	if _current_dialogue == null:
		return {}
	var choices: Array[Dictionary] = _visible_choices(_current_node)
	if choice_index < 0 or choice_index >= choices.size():
		return {}
	var next: int = choices[choice_index].get("next_node", -1)
	# Choice action fires BEFORE navigation (prd-dialogue sec. 5). The
	# outgoing choice may mutate state (GIVE_QUEST, GIVE_ITEM) that the
	# destination node's condition layer then reads.
	var chosen: Dictionary = choices[choice_index]
	var action_type: int = int(chosen.get("action_type", 0))
	_execute_choice_action(chosen)
	# A choice that opens a full panel (vault, shop, trade) ends the
	# conversation: leaving the dialog up painted its wide box over the
	# newly opened panel and hid the panel's own content.
	var DialogActionType = DialogueData.DialogActionType
	if action_type in [DialogActionType.OPEN_SHOP, DialogActionType.OPEN_VAULT, DialogActionType.OPEN_TRADE]:
		end_dialogue()
		return {}
	if next < 0:
		end_dialogue()
		return {}
	_current_node = next
	_mark_seen(_current_dialogue.id, _current_node)
	if _current_node < 0 or _current_node >= _current_dialogue.nodes.size():
		end_dialogue()
		return {}
	var node_dict := _present_current_node()
	node_changed.emit(_current_node, node_dict)
	return node_dict

func get_current_node() -> Dictionary:
	if _current_dialogue == null:
		return {}
	if _current_node < 0 or _current_node >= _current_dialogue.nodes.size():
		return {}
	if not _shown_node.is_empty():
		return _shown_node.duplicate(true)
	return _node_to_dict(_current_dialogue.get_node(_current_node), false)

## Resolve the current node ONCE for display, so a later getter read never
## consumes another repeat-talk line.
func _present_current_node() -> Dictionary:
	_shown_node = _node_to_dict(_current_dialogue.get_node(_current_node))
	return _shown_node.duplicate(true)

func _has_choices(node: Dictionary) -> bool:
	if not node.has("choices"):
		return false
	var choices: Array = node["choices"]
	return not choices.is_empty()

func _node_to_dict(node: Dictionary, remember := true) -> Dictionary:
	var choices: Array[Dictionary] = []
	if node.has("choices"):
		for choice: Dictionary in node["choices"]:
			if not choice is Dictionary:
				continue
			# Conditional choices (round 25): hidden while the standing
			# or source cadence refuses. Unconditional choices pass as before.
			if not _choice_allowed(choice):
				continue
			choices.append({
				"text": choice.get("text", ""),
				"next": choice.get("next_node", -1)
			})
	var speaker: String = str(node.get("speaker", ""))
	var text: String = _weather_variant_text(node, str(node.get("text", "")), remember)
	text = _quest_state_text(node, text)
	text = _rank_reaction_text(node, text)
	return {
		"speaker": speaker,
		"text": text,
		"choices": choices
	}

## Quest-state-aware hand-off line (round 24). A node may carry
## `quest_states` = {quest_id, before, read, done}. COMPLETE (the stone is
## read, turn-in pending) speaks `read`; REWARDED (turned in) speaks `done`;
## every other state and a missing record speak `before`. A missing or empty
## variant falls back to the node's own text.
func _quest_state_text(node: Dictionary, base_text: String) -> String:
	var spec: Variant = node.get("quest_states", {})
	if not (spec is Dictionary):
		return base_text
	var qid := str((spec as Dictionary).get("quest_id", ""))
	if qid == "":
		return base_text
	var qs = _quest_svc()
	if qs == null or not qs.has_method("get_quest_progress"):
		return base_text
	var pid := get_local_player_id()
	if pid == "":
		return base_text
	var progress: Dictionary = qs.get_quest_progress(pid, qid)
	var key := "before"
	if not progress.is_empty():
		var state := int(progress.get("state", -1))
		if state == QuestDataSchema.QuestState.COMPLETE:
			key = "read"
		elif state == QuestDataSchema.QuestState.REWARDED:
			key = "done"
	var variant := str((spec as Dictionary).get(key, ""))
	return variant if variant != "" else base_text

## Rank-keyed greeting reactions (round 26). A node may carry
## reaction_faction, friendly_rank (default 2), friendly_text, cold_rank
## (default 0) and cold_text. At or above friendly_rank the friend line is
## spoken; at or below cold_rank the cold line is spoken; between them the
## node's own text stays. The rank comes from the one FactionManager ladder.
func _rank_reaction_text(node: Dictionary, base_text: String) -> String:
	var fid := str(node.get("reaction_faction", ""))
	if fid == "":
		return base_text
	var fsvc := _faction_svc()
	if fsvc == null or not fsvc.has_method("rank_index"):
		return base_text
	var pid := get_local_player_id()
	var rep: int = int(fsvc.get_reputation(pid, fid)) if pid != "" else 0
	var idx: int = int(fsvc.rank_index(fid, rep))
	if idx >= int(node.get("friendly_rank", 2)) and str(node.get("friendly_text", "")) != "":
		return str(node.get("friendly_text", ""))
	if idx <= int(node.get("cold_rank", 0)) and str(node.get("cold_text", "")) != "":
		return str(node.get("cold_text", ""))
	return base_text

func end_dialogue() -> void:
	var npc_id: String = _current_npc_id
	var dialogue_id: String = _current_dialogue.id if _current_dialogue else ""
	_current_dialogue = null
	_current_npc_id = ""
	_current_node = 0
	_shown_node = {}
	dialogue_ended.emit(npc_id, dialogue_id)

## Per-player conversation memory (prd-dialogue sec.3): records the
## furthest node reached per dialogue_id. In-memory this cut; persists
## through the existing player-state path when the state-schema
## extension lands. Never stores transcript text.
func _mark_seen(dialogue_id: String, node_index: int) -> void:
	if dialogue_id.is_empty():
		return
	var prev: int = _dialogue_seen.get(dialogue_id, -1)
	if node_index > prev:
		_dialogue_seen[dialogue_id] = node_index

func get_seen_node(dialogue_id: String) -> int:
	return _dialogue_seen.get(dialogue_id, -1)

func has_seen_dialogue(dialogue_id: String) -> bool:
	return _dialogue_seen.has(dialogue_id)

func has_dialogue(dialogue_id: String) -> bool:
	return _dialogues.has(dialogue_id)

## Fire a choice's action (before navigation). Non-NONE only; failures
## log but never block the tree (prd-dialogue sec. 5: actions are
## best-effort mutations the destination conditions then read).
## The words a service refusal added during one action call, so a failed
## action names its reason instead of a bare "FAILED" (round 75). Reads the
## service's own last-refusal field, and only when it CHANGED -- a stale
## refusal from an earlier action must not be blamed on this one.
func _fresh_refusal(before: String) -> String:
	var qs = _quest_svc()
	if qs == null:
		return ""
	var now := ""
	if "last_refusal" in qs:
		now = str(qs.last_refusal)
	if now == "" and "last_reset_refusal" in qs:
		now = str(qs.last_reset_refusal)
	return now if now != before else ""

func _quest_refusal_now() -> String:
	var qs = _quest_svc()
	if qs == null:
		return ""
	if "last_refusal" in qs:
		return str(qs.last_refusal)
	return ""

func _execute_choice_action(choice: Dictionary) -> void:
	var at: int = choice.get("action_type", 0)
	if at == 0:
		return
	var ad: Dictionary = choice.get("action_data", {})
	var player_id := get_local_player_id()
	var before := _quest_refusal_now()
	var ok := execute_action(at, ad, player_id)
	var _gl := _glog()
	if _gl:
		if ok:
			_gl.info("DialogAction: choice fired type=%d dialogue=%s" % [at, _current_dialogue.id if _current_dialogue else "?"])
		else:
			_gl.warn("DialogAction: choice FAILED type=%d dialogue=%s (%s)" % [at, _current_dialogue.id if _current_dialogue else "?", _fresh_refusal(before)])

## Fire a node's action on advance-out of an auto-advance (choicesless)
## node. Closing nodes consolidate rewards this way (prd-dialogue sec. 5).
func _execute_node_action(node: Dictionary) -> void:
	var at: int = node.get("action_type", 0)
	if at == 0:
		return
	var ad: Dictionary = node.get("action_data", {})
	var player_id := get_local_player_id()
	var before := _quest_refusal_now()
	var ok := execute_action(at, ad, player_id)
	var _gl := _glog()
	if _gl:
		if ok:
			_gl.info("DialogAction: node fired type=%d dialogue=%s" % [at, _current_dialogue.id if _current_dialogue else "?"])
		else:
			_gl.warn("DialogAction: node FAILED type=%d dialogue=%s (%s)" % [at, _current_dialogue.id if _current_dialogue else "?", _fresh_refusal(before)])

func execute_action(action_type: int, action_data: Dictionary, player_id: String = "") -> bool:
	var DialogActionType = DialogueData.DialogActionType
	match action_type:
		DialogActionType.NONE:
			return true
		DialogActionType.GIVE_QUEST:
			var quest_id: String = action_data.get("quest_id", "")
			if _quest_svc() and quest_id:
				# The speaking body is the giver check's ONE input (round 75). A
				# stand-in NPC that reuses this tree is not the authored giver,
				# and an action fired outside a conversation passes nothing.
				return _quest_svc().accept_quest(player_id, quest_id, _current_npc_id)
		DialogActionType.COMPLETE_QUEST:
			var quest_id: String = action_data.get("quest_id", "")
			if _quest_svc() and quest_id:
				return _quest_svc().turn_in_quest(player_id, quest_id, _current_npc_id)
		DialogActionType.ABANDON_QUEST:
			var quest_id: String = action_data.get("quest_id", "")
			if _quest_svc() and quest_id:
				_quest_svc().abandon_quest(player_id, quest_id)
				return true
		DialogActionType.START_FOLLOW:
			var target_id: String = action_data.get("target_id", "")
			if _follow_svc() and target_id:
				return _follow_svc().request_follow(player_id, target_id)
		DialogActionType.STOP_FOLLOW:
			if _follow_svc():
				# FollowService exposes stop_follow, not cancel_follow --
				# the old call was a nonexistent method (silent no-op).
				# Return the real result (false when not following).
				return _follow_svc().stop_follow(player_id, "dialogue")
		DialogActionType.OPEN_SHOP:
			var shop_id: String = action_data.get("shop_id", "")
			var shop_ui: Script = load("res://ui/components/shop_ui.gd")
			if shop_ui:
				shop_ui.open_shop(shop_id)
				return true
		DialogActionType.OPEN_VAULT:
			# The vault panel is registered as "bank" in MenuManager
			# (BankUI). There is no VaultUI class -- the old reference
			# was a dangling identifier that also made this branch
			# return a Node from a String-returning function.
			# MenuManager is NOT preloaded here (it would form a
			# cyclic preload: dialog_service -> menu_manager ->
			# dialog_ui -> dialog_service). Load it lazily at the
			# call site instead.
			var menu_script = load("res://ui/components/menu_manager.gd")
			if menu_script:
				menu_script.open_menu("bank")
				return true
		DialogActionType.SET_WAYPOINT:
			# Actually create the waypoint at the player's position. The old
			# branch only logged and returned true, so an authored SET_WAYPOINT
			# action reported success while creating nothing.
			var wp_name: String = action_data.get("name", "Marker")
			var wsvc := _waypoint_svc()
			if wsvc != null and wsvc.has_method("create_waypoint_here"):
				var wp_res: Dictionary = wsvc.create_waypoint_here(player_id, wp_name)
				return bool(wp_res.get("success", false))
			return false
		DialogActionType.GIVE_ITEM:
			var item_id: String = action_data.get("item_id", "")
			var quantity: int = action_data.get("quantity", 1)
			if _inv_svc() and item_id:
				# InventoryService has no add_item(player, item, qty): the
				# ONE purse is the mounted component. Resolve the item
				# through DataService and grant it there.
				var inv = _inv_svc().get_inventory(player_id) if _inv_svc().has_method("get_inventory") else null
				var item = _resolve_item(item_id)
				if inv != null and item != null and inv.has_method("add_item"):
					inv.add_item(item, quantity)
					return true
		DialogActionType.GIVE_CURRENCY:
			var amount: int = action_data.get("amount", 0)
			var currency: String = action_data.get("currency", "gold")
			if amount != 0:
				var inv = _inv_svc().get_inventory(player_id) if _inv_svc() and _inv_svc().has_method("get_inventory") else null
				if inv != null:
					if currency == "" or currency == "gold":
						if amount > 0:
							inv.add_gold(amount)
						else:
							inv.remove_gold(-amount)
						return true
					if amount > 0:
						inv.add_currency(currency, amount)
					else:
						inv.remove_currency(currency, -amount)
					return true
		DialogActionType.REMOVE_ITEM:
			var item_id: String = action_data.get("item_id", "")
			var quantity: int = action_data.get("quantity", 1)
			var inv = _inv_svc().get_inventory(player_id) if _inv_svc() and _inv_svc().has_method("get_inventory") else null
			if inv != null and item_id and inv.has_method("remove_item_by_id"):
				return inv.remove_item_by_id(item_id, quantity)
		DialogActionType.REMOVE_CURRENCY:
			var amount: int = action_data.get("amount", 0)
			var currency: String = action_data.get("currency", "gold")
			var inv = _inv_svc().get_inventory(player_id) if _inv_svc() and _inv_svc().has_method("get_inventory") else null
			if inv != null and amount > 0:
				if currency == "" or currency == "gold":
					return inv.remove_gold(amount)
				return inv.remove_currency(currency, amount)
		DialogActionType.UNLOCK_TITLE:
			# Resource.get(key, default) was removed in 4.7.2; the
			# guard already exists, so drop the default arg.
			var title_id: String = action_data.get("title_id")
			if _title_svc() and title_id:
				# TitleService's public grant is unlock() (a static shim);
				# unlock_title() never existed.
				_title_svc().unlock(player_id, title_id)
				return true
		DialogActionType.TEACH_SKILL:
			var skill_id: String = action_data.get("skill_id")
			if _academy_svc() and skill_id:
				# Skills are learned by consuming a SkillBook item; the
				# academy grants one through the ONE purse. unlock_skill()
				# never existed.
				var book = _academy_svc().create_book(skill_id, "common")
				var inv = _inv_svc().get_inventory(player_id) if _inv_svc() and _inv_svc().has_method("get_inventory") else null
				if book != null and inv != null and inv.has_method("add_item"):
					inv.add_item(book, 1)
					return true
		DialogActionType.TELEPORT:
			# Two forms: {waypoint_id} moves to an owned waypoint's world
			# position; {position: Vector3} moves to a literal point. The enum
			# case had no handler, so an authored teleport hit the default
			# "Unknown action type" branch and did nothing.
			var wp_id: String = action_data.get("waypoint_id", "")
			if wp_id != "" and _waypoint_svc() and _waypoint_svc().has_method("get_waypoint"):
				var wp: Dictionary = _waypoint_svc().get_waypoint(player_id, wp_id)
				if not wp.is_empty():
					var wp_pos := Vector3(float(wp.get("position_x", 0.0)), float(wp.get("position_y", 0.0)), float(wp.get("position_z", 0.0)))
					return _teleport_player(player_id, wp_pos)
			var raw = action_data.get("position", null)
			if raw is Vector3:
				return _teleport_player(player_id, raw)
			var _gl := _glog()
			if _gl:
				_gl.warn("DialogAction: TELEPORT needs a waypoint_id or position")
			return false
		DialogActionType.EQUIP_ITEM:
			# Equips the first bag copy of the named item through the mounted
			# purse (the enum case had no handler).
			var item_id: String = action_data.get("item_id", "")
			var inv = _get_mounted_inventory(player_id)
			if inv != null and item_id and inv.has_method("find_item") and inv.has_method("equip_item"):
				var slot: int = inv.find_item(item_id)
				if slot >= 0:
					return inv.equip_item(slot)
			return false
		DialogActionType.OPEN_TRADE:
			# Opens the trade panel; its own flow selects the partner (the enum
			# case had no handler). MenuManager is loaded lazily to avoid the
			# cyclic preload (see OPEN_VAULT above).
			var TradeMenu = load("res://ui/components/menu_manager.gd")
			if TradeMenu:
				TradeMenu.open_menu("trade")
				return true
			return false
		DialogActionType.TURN_IN_REPUTATION:
			# Hand in an authored reputation source (round 25). The ledger
			# refuses a used one-time deed, a cooling repeatable offering or a
			# missing item; only a real success adds standing.
			var source_id: String = str(action_data.get("source_id", ""))
			var fsvc := _faction_svc()
			if fsvc != null and source_id != "" and fsvc.has_method("turn_in_reputation_source"):
				var res: Dictionary = fsvc.turn_in_reputation_source(player_id, source_id)
				return bool(res.get("success", false))
			return false
		_:
			var _gl := _glog()
			if _gl:
				_gl.warn("DialogAction: Unknown action type %d" % action_type)
			return false
	return false

func get_local_player_id() -> String:
	if _pmgr():
		var player = _pmgr().get_local_player()
		if player and "entity_id" in player:
			return player.entity_id
	return ""

## The ONE purse: the InventoryComponent mounted on the player's entity,
## resolved the same way the GIVE_ITEM / GIVE_CURRENCY legs do.
func _get_mounted_inventory(player_id: String):
	var inv_svc := _inv_svc()
	if inv_svc == null or not inv_svc.has_method("get_inventory"):
		return null
	return inv_svc.get_inventory(player_id)

## Move the local player to a world position (the TELEPORT dialog action).
## Guarded: only the owning player's body moves, and the target must be a
## finite point.
func _teleport_player(player_id: String, position: Vector3) -> bool:
	if player_id.is_empty() or not position.is_finite():
		return false
	if _pmgr() == null or not _pmgr().has_method("get_local_player"):
		return false
	var node = _pmgr().get_local_player()
	if node == null or not ("global_position" in node):
		return false
	if not ("entity_id" in node) or str(node.entity_id) != player_id:
		return false
	node.global_position = position
	return true
