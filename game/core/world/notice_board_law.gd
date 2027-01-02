## NoticeBoardLaw -- what a settlement notice board lists (round 24).
##
## Pure, read-only law: a board belongs to one zone and lists every quest
## offered by a giver standing in that zone, plus every held quest whose
## objectives are complete and whose turn-in NPC stands in that zone.
## Accepting is still the giver's dialogue door; the board only points.
##
## The UI (`NoticeBoardUI`) refreshes from this law whenever QuestService
## emits a quest signal, so the list follows accept / finish / unlock live.
extends RefCounted

const QuestData = preload("res://core/schemas/quest_data.gd")
const LINE_MAX: int = 118


static func _svc(node_name: String) -> Node:
	var loop = Engine.get_main_loop()
	if loop is SceneTree:
		return loop.root.get_node_or_null(NodePath(node_name))
	return null


## One short line for a board row: the first sentence of the quest text,
## trimmed to LINE_MAX characters with an ellipsis when longer.
static func short_line(text: String) -> String:
	var clean := text.strip_edges().replace("\n", " ").replace("\r", " ")
	var cut := clean.find(". ")
	if cut > 0:
		clean = clean.substr(0, cut + 1)
	if clean.length() > LINE_MAX:
		clean = clean.substr(0, LINE_MAX - 3).strip_edges() + "..."
	return clean


## The reward line shown under the quest line: gold, xp, item and faction
## when authored. Reads the same fields QuestService pays on turn-in.
static func reward_line(q, ds) -> String:
	if q == null:
		return ""
	var parts: Array = []
	if int(q.gold_reward) > 0:
		parts.append("%d gold" % int(q.gold_reward))
	if int(q.xp_reward) > 0:
		parts.append("%d xp" % int(q.xp_reward))
	for reward in q.rewards:
		if not reward is Dictionary:
			continue
		if str(reward.get("type", "")) == "item":
			var item_id := str(reward.get("id", ""))
			var item_name := item_id
			if ds != null and item_id != "":
				var item = ds.get_item(item_id)
				if item != null and str(item.get("display_name")) != "":
					item_name = str(item.get("display_name"))
			parts.append(item_name)
	var faction_id := str(q.faction_reward)
	if faction_id != "" and int(q.faction_amount) != 0:
		var fname := faction_id
		if ds != null:
			var fres = ds.get_faction(faction_id)
			if fres != null and str(fres.get("display_name")) != "":
				fname = str(fres.get("display_name"))
		parts.append("%s +%d" % [fname, int(q.faction_amount)])
	if parts.is_empty():
		return ""
	return "Reward: " + ", ".join(parts)


## Every entry a board in `zone_id` shows for `player_id`.
## Each entry: {quest_id, title, line, reward, giver_id, giver_name,
## turn_in_id, kind ("offer" | "turn_in"), gated, reason}. A gated entry is
## a faction-rank-locked offer shown greyed with its reason (round 25).
static func entries_for(zone_id: String, player_id: String) -> Array:
	var out: Array = []
	if zone_id == "":
		return out
	var ds = _svc("DataService")
	var qs = _svc("QuestService")
	if ds == null or qs == null:
		return out
	if not ds.has_method("get_all_quests") or not ds.has_method("get_npc"):
		return out
	var avail_ids := {}
	for offer in qs.get_available_quests(player_id):
		if offer is Dictionary:
			avail_ids[str(offer.get("id", ""))] = true
	var player_state: Dictionary = qs.get_player_quests(player_id)
	for quest in ds.get_all_quests():
		if not quest is QuestData:
			continue
		var qid := str(quest.id)
		if qid == "":
			continue
		var giver = ds.get_npc(str(quest.giver_npc_id)) if str(quest.giver_npc_id) != "" else null
		var turn_id := str(quest.turn_in_npc_id)
		if turn_id == "":
			turn_id = str(quest.giver_npc_id)
		var turn_giver = ds.get_npc(turn_id) if turn_id != "" else null
		var giver_here: bool = giver != null and str(giver.zone_id) == zone_id
		var offer_here: bool = avail_ids.has(qid) and giver_here
		var turn_here := false
		# A gated offer (round 25): the giver stands here, the roster
		# refuses the quest for THIS player, and the reason is the faction
		# rank gate. The row stays on the board greyed, never as available.
		var gated_here := false
		var gate_reason := ""
		if not offer_here and giver_here and not player_state.has(qid) and qs.has_method("check_quest_availability"):
			var chk: Dictionary = qs.check_quest_availability(player_id, qid)
			if bool(chk.get("faction_gated", false)):
				gated_here = true
				gate_reason = str(chk.get("reason", ""))
		if player_state.has(qid):
			var st: Dictionary = player_state[qid]
			var state_val: int = int(st.get("state", -1))
			turn_here = state_val == QuestData.QuestState.COMPLETE \
				and turn_giver != null and str(turn_giver.zone_id) == zone_id
		if not offer_here and not turn_here and not gated_here:
			continue
		var shown_giver = turn_giver if turn_here else giver
		var gname := str(shown_giver.display_name) if shown_giver != null else str(quest.giver_npc_id)
		out.append({
			"quest_id": qid,
			"title": str(quest.display_name),
			"line": short_line(str(quest.description)),
			"reward": reward_line(quest, ds),
			"giver_id": str(shown_giver.id) if shown_giver != null else "",
			"giver_name": gname,
			"turn_in_id": turn_id,
			"kind": "turn_in" if turn_here else "offer",
			"gated": gated_here,
			"reason": gate_reason,
		})
	out.sort_custom(func(a, b):
		var ga0 := 1 if bool(a.get("gated", false)) else 0
		var gb0 := 1 if bool(b.get("gated", false)) else 0
		if ga0 != gb0:
			return ga0 < gb0
		var ka := 0 if str(a.get("kind", "")) == "turn_in" else 1
		var kb := 0 if str(b.get("kind", "")) == "turn_in" else 1
		if ka != kb:
			return ka < kb
		var ga := str(a.get("giver_name", ""))
		var gb := str(b.get("giver_name", ""))
		if ga != gb:
			return ga < gb
		return str(a.get("title", "")) < str(b.get("title", ""))
	)
	return out


## The board record for a zone, or null when the zone has no board.
static func board_for_zone(zone_id: String) -> Resource:
	var ds = _svc("DataService")
	if ds == null or not ds.has_method("get_all_notice_boards"):
		return null
	for board in ds.get_all_notice_boards():
		if board != null and str(board.get("zone_id")) == zone_id:
			return board
	return null


## True when a polish of `entries` is empty (the empty-board state).
static func is_empty(entries: Array) -> bool:
	return entries.is_empty()
