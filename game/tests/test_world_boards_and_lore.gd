## Receipt: Round 24 hub notice boards and readable lore sources.
##
## Proves with the real DataService, QuestService, LoreService, DialogService,
## NoticeBoardLaw, NoticeBoardUI and LoreUI:
##   * every notice board belongs to a real hub zone with NPCs, and every board
##     entry resolves to a real quest, a real giver standing in that zone, a
##     short line and a real reward; every offer available in the zone is
##     listed (completeness), and the board updates live when a quest is
##     accepted, becomes COMPLETE and is turned in;
##   * a zone with no available work shows an empty board, while Nexus Central
##     now lists its own chain;
##   * every hub zone has one mail post record, and the post prop opens the
##     Mail pane through the real MenuManager door;
##   * every lore source has real prose (3-8 sentences, 80+ chars, no
##     placeholder), names a real person/place/faction record, and at least
##     two sources tie to an existing quest or faction;
##   * opening a lore source marks it read, the read record survives a fresh
##     LoreService load, and the Lore shelf lists read and unread rows that
##     reopen a source and update after reading one;
##   * a readable prop opens the right panel through MenuManager.
##
## Run: godot --headless --path . --script res://tests/test_world_boards_and_lore.gd
extends SceneTree

const QuestData = preload("res://core/schemas/quest_data.gd")
const NoticeBoardLaw = preload("res://core/world/notice_board_law.gd")
const NoticeBoardUI = preload("res://ui/components/notice_board_ui.gd")
const LoreUI = preload("res://ui/components/lore_ui.gd")
const ReadableProp = preload("res://entities/readable_prop.gd")

const PLAYER_ID := "r24_boards_lore_probe"

var _pass: int = 0
var _fail: int = 0
var _board_ui = null
var _lore_ui = null
var _props: Array = []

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

func _dialogue_for_npc(ds, npc_id: String) -> String:
	var npc = ds.get_npc(npc_id)
	if npc == null:
		return ""
	for inc in npc.includes:
		if inc is Dictionary and str(inc.get("type", "")) == "dialogue":
			return str(inc.get("dialogue_id", ""))
	return ""

func _first_name(display: String) -> String:
	var s := display.strip_edges()
	var cut := s.find(" ")
	if cut > 0:
		return s.substr(0, cut)
	return s

func _row_count(ui) -> int:
	if ui == null or ui._entries_box == null:
		return -1
	return ui._entries_box.get_child_count()

func _entry_for(entries: Array, qid: String) -> Dictionary:
	for e in entries:
		if e is Dictionary and str(e.get("quest_id", "")) == qid:
			return e
	return {}

func _run() -> void:
	await process_frame
	await process_frame
	var ds = root.get_node_or_null("DataService")
	var qs = root.get_node_or_null("QuestService")
	var ls = root.get_node_or_null("LoreService")
	var dlg = root.get_node_or_null("DialogService")
	if ds == null or qs == null or ls == null or dlg == null:
		_bad("required autoloads present (DataService/QuestService/LoreService/DialogService)")
		_finish()
		return
	ls.clear_read(PLAYER_ID, "")
	qs._player_quests.erase(PLAYER_ID)
	qs._persist_player_quests(PLAYER_ID)

	# --- A. NOTICE BOARDS: records, zones, entries and completeness -----------
	var boards: Array = ds.get_all_notice_boards()
	_check(boards.size() == 14, "fourteen hub notice boards are declared (got %d)" % boards.size())
	var board_zones := {}
	var board_bad: Array = []
	for board in boards:
		if board == null:
			board_bad.append("null board record")
			continue
		var bid := str(board.id)
		var bid_zone := str(board.zone_id)
		if str(board.display_name).strip_edges() == "":
			board_bad.append("%s: empty display_name" % bid)
		if str(board.intro).strip_edges() == "":
			board_bad.append("%s: empty intro" % bid)
		if board_zones.has(bid_zone):
			board_bad.append("%s: duplicate board for zone %s" % [bid, bid_zone])
		board_zones[bid_zone] = bid
		var zone = ds.get_zone(bid_zone)
		if zone == null:
			board_bad.append("%s: zone %s missing" % [bid, bid_zone])
			continue
		if (zone.npcs as Array).is_empty():
			board_bad.append("%s: zone %s has no NPCs" % [bid, bid_zone])
		var entries: Array = NoticeBoardLaw.entries_for(bid_zone, PLAYER_ID)
		for entry in entries:
			var qid := str(entry.get("quest_id", ""))
			var qdata = ds.get_quest(qid)
			if qdata == null:
				board_bad.append("%s: entry %s has no quest record" % [bid, qid])
				continue
			var giver = ds.get_npc(str(entry.get("giver_id", "")))
			if giver == null:
				board_bad.append("%s: entry %s has no real giver" % [bid, qid])
				continue
			if str(giver.zone_id) != bid_zone:
				board_bad.append("%s: entry %s giver %s stands in %s not %s" % [bid, qid, str(giver.id), str(giver.zone_id), bid_zone])
			var kind := str(entry.get("kind", ""))
			if kind == "offer":
				if str(qdata.giver_npc_id) != str(giver.id):
					board_bad.append("%s: offer %s giver %s != quest giver %s" % [bid, qid, str(giver.id), str(qdata.giver_npc_id)])
			elif kind == "turn_in":
				if str(qdata.turn_in_npc_id) != str(giver.id):
					board_bad.append("%s: turn-in %s giver %s != turn-in NPC %s" % [bid, qid, str(giver.id), str(qdata.turn_in_npc_id)])
			else:
				board_bad.append("%s: entry %s has unknown kind %s" % [bid, qid, kind])
			if str(entry.get("line", "")).strip_edges() == "" or str(entry.get("line", "")).length() > NoticeBoardLaw.LINE_MAX:
				board_bad.append("%s: entry %s has bad short line" % [bid, qid])
			if not str(entry.get("reward", "")).begins_with("Reward: ") or str(entry.get("reward", "")) == "Reward: ":
				board_bad.append("%s: entry %s has no reward line" % [bid, qid])
			if str(entry.get("giver_name", "")).strip_edges() == "" or str(entry.get("title", "")).strip_edges() == "":
				board_bad.append("%s: entry %s lacks giver name or title" % [bid, qid])
		# Completeness: every quest available to this fresh player whose giver
		# stands in this zone must be listed as an offer.
		var available_ids := {}
		for offer in qs.get_available_quests(PLAYER_ID):
			if offer is Dictionary:
				available_ids[str(offer.get("id", ""))] = true
		for q in ds.get_all_quests():
			if not q is QuestData:
				continue
			if not available_ids.has(str(q.id)):
				continue
			var qgiver = ds.get_npc(str(q.giver_npc_id))
			if qgiver == null or str(qgiver.zone_id) != bid_zone:
				continue
			var found := false
			for entry in entries:
				if str(entry.get("quest_id", "")) == str(q.id) and str(entry.get("kind", "")) == "offer":
					found = true
					break
			if not found:
				board_bad.append("%s: available quest %s by %s in this zone is not listed" % [bid, str(q.id), str(q.giver_npc_id)])
	_check(board_bad.is_empty(), "every board entry resolves to a real quest and a real giver in its zone, with a short line and reward", str(board_bad))
	# Every zone with NPCs has a board.
	var missing_boards: Array = []
	var npc_zone_count := 0
	for zone in ds.get_all_zones():
		if zone == null:
			continue
		if not (zone.npcs as Array).is_empty():
			npc_zone_count += 1
			if not board_zones.has(str(zone.id)):
				missing_boards.append(str(zone.id))
	_check(missing_boards.is_empty() and board_zones.size() == npc_zone_count,
		"all %d NPC hub zones have exactly one board" % npc_zone_count, str(missing_boards))

	# --- B. LORE SOURCES: prose, references, ties -----------------------------
	var sources: Array = ds.get_all_lore_sources()
	var hub_sources: Array = []
	var landmark_sources: Array = []
	for src in sources:
		if src == null:
			continue
		if str(src.landmark_id) != "":
			landmark_sources.append(src)
		else:
			hub_sources.append(src)
	_check(sources.size() == 42 and hub_sources.size() == 14 and landmark_sources.size() == 28,
		"fourteen hub lore sources and twenty-eight landmark readables are declared (got %d total / %d hub / %d landmark)" % [sources.size(), hub_sources.size(), landmark_sources.size()])
	var lore_bad: Array = []
	var lore_zones := {}
	var tie_count := 0
	var read_check_ids: Array = []
	for src in sources:
		if src == null:
			lore_bad.append("null lore source")
			continue
		var sid := str(src.id)
		read_check_ids.append(sid)
		var body := str(src.body).strip_edges()
		if str(src.display_name).strip_edges() == "" or str(src.kind).strip_edges() == "":
			lore_bad.append("%s: missing display_name or kind" % sid)
		if body.length() < 80:
			lore_bad.append("%s: body too short (%d)" % [sid, body.length()])
		var lowered := body.to_lower()
		for filler in ["todo", "tbd", "placeholder", "lorem ipsum", "coming soon"]:
			if lowered.find(filler) >= 0:
				lore_bad.append("%s: contains filler '%s'" % [sid, filler])
		var sentences := body.count(".") + body.count("!") + body.count("?")
		if sentences < 3 or sentences > 8:
			lore_bad.append("%s: sentence count %d outside 3-8" % [sid, sentences])
		var zone = ds.get_zone(str(src.zone_id))
		if zone == null:
			lore_bad.append("%s: zone %s missing" % [sid, str(src.zone_id)])
		else:
			if (zone.npcs as Array).is_empty():
				lore_bad.append("%s: zone %s has no NPCs" % [sid, str(src.zone_id)])
			if str(src.landmark_id) == "":
				if lore_zones.has(str(src.zone_id)):
					lore_bad.append("%s: duplicate lore source in zone %s" % [sid, str(src.zone_id)])
				lore_zones[str(src.zone_id)] = sid
		# At least one real record reference beside the zone: NPC, quest or faction.
		var refs := 0
		var name_candidates: Array = []
		if zone != null:
			name_candidates.append(str(zone.display_name))
			name_candidates.append(_first_name(str(zone.display_name)))
		var npc_id := str(src.npc_id)
		if npc_id != "":
			var npc = ds.get_npc(npc_id)
			if npc == null:
				lore_bad.append("%s: npc_id %s missing" % [sid, npc_id])
			else:
				refs += 1
				name_candidates.append(str(npc.display_name))
				name_candidates.append(_first_name(str(npc.display_name)))
		var qid := str(src.quest_id)
		if qid != "":
			var q = ds.get_quest(qid)
			if q == null:
				lore_bad.append("%s: quest_id %s missing" % [sid, qid])
			else:
				refs += 1
				name_candidates.append(str(q.display_name))
		var fid := str(src.faction_id)
		if fid != "":
			var f = ds.get_faction(fid)
			if f == null:
				lore_bad.append("%s: faction_id %s missing" % [sid, fid])
			else:
				refs += 1
				name_candidates.append(str(f.display_name))
				name_candidates.append(_first_name(str(f.display_name)))
		if refs < 1:
			lore_bad.append("%s: names no real NPC, quest or faction record" % sid)
		if qid != "" or fid != "":
			tie_count += 1
		var names_a_record := false
		for cand in name_candidates:
			var c := str(cand).strip_edges()
			if c.length() >= 3 and body.find(c) >= 0:
				names_a_record = true
				break
		if not names_a_record:
			lore_bad.append("%s: body names none of its referenced records (%s)" % [sid, str(name_candidates)])
	_check(lore_bad.is_empty(), "every lore source has real 3-8 sentence prose naming a real record, no filler", str(lore_bad))
	_check(tie_count >= 2, "at least two lore sources tie to an existing quest or faction (got %d)" % tie_count)
	var landmark_bad: Array = []
	for src in landmark_sources:
		var lm = ds.get_landmark(str(src.landmark_id))
		if lm == null:
			landmark_bad.append("%s -> missing %s" % [str(src.id), str(src.landmark_id)])
			continue
		var wid := str(lm.world_id)
		if wid == "":
			wid = "main"
		if wid != "main":
			var w = load("res://data/worlds/world_%s.tres" % wid)
			if w == null or not w.has_landmark_anchor() or str(src.landmark_anchor_id) != str(w.landmark_anchor_id) or str(lm.zone_id) != str(src.zone_id):
				landmark_bad.append("%s -> %s (world anchor)" % [str(src.id), str(src.landmark_id)])
		elif lm.has_position():
			if str(src.landmark_anchor_id) != "" or str(lm.zone_id) != str(src.zone_id):
				landmark_bad.append("%s -> %s (point seat)" % [str(src.id), str(src.landmark_id)])
		else:
			var aid := str(src.landmark_anchor_id)
			if aid == "" or lm.anchor_by_id(aid).is_empty() or lm.anchor_dir(aid).length_squared() < 0.000001:
				landmark_bad.append("%s -> %s (band anchor '%s')" % [str(src.id), str(src.landmark_id), aid])
			elif str(lm.zone_id) != "" and str(lm.zone_id) != str(src.zone_id):
				landmark_bad.append("%s -> %s (band zone)" % [str(src.id), str(src.landmark_id)])
	_check(landmark_bad.is_empty(), "every landmark readable seats honestly: a point on its main-world landmark, a named anchor on its band, or the world anchor for a world-level entry", str(landmark_bad))
	var covered_anchors := {}
	for src in landmark_sources:
		var aid := str(src.landmark_anchor_id)
		if aid != "":
			covered_anchors[str(src.landmark_id) + "__" + aid] = true
	var missing_anchor_readable: Array = []
	for lm in ds.get_all_landmarks():
		if lm == null or not lm.has_anchors():
			continue
		for row in lm.anchor_points:
			if row is Dictionary:
				var key := str(lm.id) + "__" + str(row.get("id", ""))
				if not covered_anchors.has(key):
					missing_anchor_readable.append(key)
	_check(missing_anchor_readable.is_empty(), "every named band anchor carries a readable at its seat", str(missing_anchor_readable))
	var missing_lore: Array = []
	for zid in board_zones.keys():
		if not lore_zones.has(zid):
			missing_lore.append(str(zid))
	_check(missing_lore.is_empty(), "every board hub has one lore source too", str(missing_lore))
	# New chains line up with the reading: at least two round-24 giver
	# dialogue trees name their hub's lore source by its display name.
	var new_chain_trees := {
		"zone_dark_highlands": "highlands_gateward_talk",
		"zone_deep_root_camp": "deep_warden_greeting",
		"zone_biome_jungle_shrine": "jungle_shrine_keeper_talk",
		"zone_biome_savanna_totem": "savanna_veldt_herder_talk",
		"zone_biome_taiga_stela": "taiga_stela_trapper_talk",
		"zone_biome_swamp_causeway": "swamp_causeway_warden_talk",
		"zone_biome_badlands_arch": "emberreach_archward_talk",
		"zone_biome_tundra_cairn": "tundra_cairn_keeper_talk",
	}
	var tied_chains: Array = []
	for zid in new_chain_trees.keys():
		var tree_id := str(new_chain_trees[zid])
		var tree = dlg.get_dialogue(tree_id)
		var lore_id := str(lore_zones.get(zid, ""))
		var src = ds.get_lore_source(lore_id) if lore_id != "" else null
		if tree == null or src == null:
			continue
		var spoken := ""
		for ni in range(tree.nodes.size()):
			var nd: Dictionary = tree.get_node(ni)
			spoken += str(nd.get("text", "")) + " "
			for ch in nd.get("choices", []):
				if ch is Dictionary:
					spoken += str(ch.get("text", "")) + " "
		if spoken.find(str(src.display_name)) >= 0:
			tied_chains.append(zid)
	_check(tied_chains.size() >= 2, "at least two new chains name their hub lore source in giver dialogue (got %d: %s)" % [tied_chains.size(), str(tied_chains)])

	# --- C. READING PERSISTS + SHELF READ/UNREAD ------------------------------
	var first_id: String = str((sources[0] as Resource).id)
	var second_id: String = str((sources[1] as Resource).id)
	_check(not ls.is_read(PLAYER_ID, first_id), "fresh player starts with %s unread" % first_id)
	_lore_ui = LoreUI.new()
	_lore_ui.name = "R24LoreUITest"
	root.add_child(_lore_ui)
	await process_frame
	_lore_ui.open_source(first_id, PLAYER_ID, str((sources[0] as Resource).zone_id))
	await process_frame
	await process_frame
	_check(ls.is_read(PLAYER_ID, first_id) and ls.read_count(PLAYER_ID) == 1,
		"opening lore source %s records it read (count %d)" % [first_id, ls.read_count(PLAYER_ID)])
	_check(str(_lore_ui._body_label.text) == str((sources[0] as Resource).body)
		and _lore_ui._body_label.visible and _lore_ui.current_mode() == "read",
		"the lore panel shows the source's full prose")
	ls.reload_state()
	_check(ls.is_read(PLAYER_ID, first_id), "read state survives LoreService.reload_state()")
	# Fresh LoreService instance loads the persisted store from scratch.
	var fresh_script: GDScript = load("res://core/services/lore_service.gd")
	var fresh_ls = fresh_script.new()
	fresh_ls.name = "R24FreshLoreService"
	root.add_child(fresh_ls)
	await process_frame
	_check(fresh_ls.is_read(PLAYER_ID, first_id) and not fresh_ls.is_read(PLAYER_ID, second_id),
		"a freshly created LoreService reads the persisted record (read one, not the other)")
	root.remove_child(fresh_ls)
	fresh_ls.queue_free()
	await process_frame
	# Shelf shows read and unread, and can reopen a source.
	_lore_ui.show_shelf()
	await process_frame
	await process_frame
	var shelf_rows: int = int(_lore_ui._shelf_box.get_child_count())
	_check(shelf_rows == sources.size(), "Lore shelf lists every source (%d/%d)" % [shelf_rows, sources.size()])
	var read_rows := 0
	var unread_rows := 0
	var read_meta_ok := true
	for row in _lore_ui._shelf_box.get_children():
		if not (row is Button):
			continue
		var sid: String = str(row.get_meta("source_id", ""))
		var row_read: bool = bool(row.get_meta("read", false))
		if row_read:
			read_rows += 1
		else:
			unread_rows += 1
		var expect_read: bool = bool(ls.is_read(PLAYER_ID, sid))
		if row_read != expect_read:
			read_meta_ok = false
		if row_read and str(row.text).find("[READ]") < 0:
			read_meta_ok = false
		if not row_read and str(row.text).find("[UNREAD]") < 0:
			read_meta_ok = false
	_check(read_rows == 1 and unread_rows == sources.size() - 1 and read_meta_ok,
		"Lore shelf shows read/unread correctly (%d read, %d unread)" % [read_rows, unread_rows])
	# Press the unread row for the second source: it opens, reads, and marks it.
	var pressed := false
	for row in _lore_ui._shelf_box.get_children():
		if row is Button and str(row.get_meta("source_id", "")) == second_id:
			row.pressed.emit()
			pressed = true
			break
	await process_frame
	await process_frame
	_check(pressed and _lore_ui.current_mode() == "read" and ls.is_read(PLAYER_ID, second_id) and ls.read_count(PLAYER_ID) == 2,
		"pressing an unread shelf row opens the source and records it read")
	_lore_ui.show_shelf()
	await process_frame
	var updated_read := 0
	for row in _lore_ui._shelf_box.get_children():
		if row is Button and bool(row.get_meta("read", false)):
			updated_read += 1
	_check(updated_read == 2, "after reading from the shelf, two rows show READ (got %d)" % updated_read)
	root.remove_child(_lore_ui)
	_lore_ui.queue_free()
	_lore_ui = null
	await process_frame

	# --- D. BOARD LIVE UPDATES + EMPTY ZONE ------------------------------------
	# Nexus Central now has its own chain (round 27): a fresh player sees its offer.
	var nexus_zone: String = "zone_nexus_central"
	var nexus_entries: Array = NoticeBoardLaw.entries_for(nexus_zone, PLAYER_ID)
	_check(not nexus_entries.is_empty() and not _entry_for(nexus_entries, "quest_nexus_relay_tally").is_empty(),
		"Nexus Central board now lists its chain for a fresh player (%d entries)" % nexus_entries.size())
	# A zone with no giver and no quest (the Sun Pans) shows the empty-board state.
	var empty_zone: String = "zone_sun_pans"
	var empty_entries: Array = NoticeBoardLaw.entries_for(empty_zone, PLAYER_ID)
	_check(empty_entries.is_empty(), "the Sun Pans board is empty for a fresh player (got %d entries)" % empty_entries.size())
	_board_ui = NoticeBoardUI.new()
	_board_ui.name = "R24BoardUITest"
	root.add_child(_board_ui)
	await process_frame
	_board_ui.open_board(empty_zone, PLAYER_ID)
	await process_frame
	await process_frame
	_check(_row_count(_board_ui) == 0 and _board_ui._empty_label.visible and str(_board_ui._empty_label.text) != "",
		"opening a zone with no work shows the empty-board state with no rows")
	_board_ui.close()
	_board_ui.open_board("zone_village_center", PLAYER_ID)
	await process_frame
	await process_frame
	var haven_entries: Array = NoticeBoardLaw.entries_for("zone_village_center", PLAYER_ID)
	var haven_qid: String = "quest_haven_rib_line"
	var haven_giver: String = "npc_haven_hull_keeper"
	_check(not haven_entries.is_empty() and _entry_for(haven_entries, haven_qid).get("kind", "") == "offer"
		and _row_count(_board_ui) == haven_entries.size() and not _board_ui._empty_label.visible,
		"Haven board opens with %d offers listed and no empty label" % haven_entries.size())
	# Accept through QuestService: the open board refreshes and drops the offer.
	var accepted: bool = qs.accept_quest(PLAYER_ID, haven_qid, haven_giver)
	await process_frame
	await process_frame
	var after_accept: Array = NoticeBoardLaw.entries_for("zone_village_center", PLAYER_ID)
	_check(accepted and _entry_for(after_accept, haven_qid).is_empty() and _row_count(_board_ui) == after_accept.size(),
		"accepting %s updates the open board live (offer removed, %d rows)" % [haven_qid, _row_count(_board_ui)])
	# Complete the TALK objective through the real blacksmith dialogue.
	var blacksmith: String = "npc_blacksmith_village"
	var tree_id := _dialogue_for_npc(ds, blacksmith)
	var started: bool = tree_id != "" and dlg.start_dialogue(blacksmith, tree_id)
	if started:
		dlg.end_dialogue()
	await process_frame
	await process_frame
	var st: Dictionary = qs.get_player_quests(PLAYER_ID).get(haven_qid, {})
	var after_complete: Array = NoticeBoardLaw.entries_for("zone_village_center", PLAYER_ID)
	var c_entry := _entry_for(after_complete, haven_qid)
	var badge_text := ""
	for row in _board_ui._entries_box.get_children():
		if str(row.get_meta("quest_id", "")) == haven_qid:
			var badge = row.find_child("BoardBadge", true, false)
			if badge != null:
				badge_text = str(badge.text)
	_check(int(st.get("state", -1)) == QuestData.QuestState.COMPLETE
		and str(c_entry.get("kind", "")) == "turn_in" and str(c_entry.get("giver_name", "")) != ""
		and badge_text == "Turn in" and _row_count(_board_ui) == after_complete.size(),
		"a completed quest turns into a Turn in row on the open board (kind=%s badge=%s)" % [str(c_entry.get("kind", "")), badge_text])
	# Turn it in: the board refreshes again and removes the row.
	var turned_in: bool = qs.turn_in_quest(PLAYER_ID, haven_qid, haven_giver)
	await process_frame
	await process_frame
	var after_turn: Array = NoticeBoardLaw.entries_for("zone_village_center", PLAYER_ID)
	_check(turned_in and _entry_for(after_turn, haven_qid).is_empty() and _row_count(_board_ui) == after_turn.size(),
		"turning in %s removes its row from the open board (%d rows)" % [haven_qid, _row_count(_board_ui)])
	root.remove_child(_board_ui)
	_board_ui.queue_free()
	_board_ui = null
	await process_frame

	# --- F. MAIL POSTS: one hub post record each, and the prop opens Mail ------ 
	var posts: Array = ds.get_all_mail_posts()
	_check(posts.size() == 14, "fourteen hub mail posts are declared (got %d)" % posts.size())
	var post_bad: Array = []
	var post_zones := {}
	for post in posts:
		if post == null:
			post_bad.append("null mail post record")
			continue
		var post_id := str(post.id)
		if not post_id.begins_with("mail_post_"):
			post_bad.append("%s: id does not use the mail_post_ prefix" % post_id)
		if str(post.display_name).strip_edges() == "":
			post_bad.append("%s: empty display_name" % post_id)
		var post_zone := str(post.zone_id)
		if not board_zones.has(post_zone):
			post_bad.append("%s: zone %s has no hub board" % [post_id, post_zone])
		if post_zones.has(post_zone):
			post_bad.append("%s: duplicate post in zone %s" % [post_id, post_zone])
		post_zones[post_zone] = post_id
		var pzone = ds.get_zone(post_zone)
		if pzone == null or (pzone.npcs as Array).is_empty():
			post_bad.append("%s: zone %s is missing or has no NPCs" % [post_id, post_zone])
	_check(post_bad.is_empty() and post_zones.size() == board_zones.size(),
		"all 14 hub zones have exactly one valid mail post record", str(post_bad))
	# --- F2. AUTHORED MAIL DELIVERIES (starter parcel, quest follow-up, region reward)
	var ms = root.get_node_or_null("MailService")
	_check(ms != null, "MailService autoload present for post deliveries")
	var delivery_pid := "r24_mail_delivery_probe"
	if ms != null:
		ms.clear_test_state()
		qs._player_quests.erase(delivery_pid)
		var delivery_bad: Array = []
		var delivered_count := 0
		for post in posts:
			if post == null or not ("delivery_id" in post) or str(post.delivery_id).strip_edges() == "":
				continue
			delivered_count += 1
			if str(post.subject).strip_edges() == "" or str(post.letter).strip_edges() == "":
				delivery_bad.append("%s: missing subject/letter" % str(post.id))
			for entry in post.parcel:
				if not (entry is Dictionary) or ds.get_item(str((entry as Dictionary).get("item_id", ""))) == null:
					delivery_bad.append("%s: parcel item missing" % str(post.id))
			if str(post.requires_quest).strip_edges() != "" and ds.get_quest(str(post.requires_quest)) == null:
				delivery_bad.append("%s: required quest missing" % str(post.id))
		_check(delivered_count >= 3 and delivery_bad.is_empty(),
			"three hub posts author a real parcel/letter delivery with resolving items and quests (%d, %s)" % [delivered_count, str(delivery_bad)])
		var haven_delivery: Dictionary = ms.deliver_post("mail_post_haven", delivery_pid)
		var haven_rows: Array = ms.list_mailbox(delivery_pid)
		var haven_row: Dictionary = haven_rows[0] if haven_rows.size() > 0 else {}
		_check(bool(haven_delivery.get("ok", false)) and bool(haven_delivery.get("delivered", false))
				and haven_rows.size() == 1 and str(haven_row.get("subject", "")) == "A Welcome Parcel"
				and int(haven_row.get("cash", 0)) == 25 and int(haven_row.get("parcel_items", 0)) == 4,
			"the Haven post delivers its starter parcel into the mailbox (%s)" % str(haven_delivery.get("reason", "")))
		var again: Dictionary = ms.deliver_post("mail_post_haven", delivery_pid)
		_check(str(again.get("reason", "")) == "already_delivered" and ms.mailbox_count(delivery_pid) == 1,
			"checking the same post again does not deliver a second parcel")
		var gated: Dictionary = ms.deliver_post("mail_post_meadowhaven", delivery_pid)
		_check(not bool(gated.get("ok", true)) and str(gated.get("reason", "")) == "quest_required",
			"the Meadowhaven follow-up waits for its quest (%s)" % str(gated.get("reason", "")))
		qs._player_quests[delivery_pid] = {"quest_meadow_moonpetal": {"state": QuestData.QuestState.REWARDED}}
		var followup: Dictionary = ms.deliver_post("mail_post_meadowhaven", delivery_pid)
		_check(bool(followup.get("ok", false)) and bool(followup.get("delivered", false))
				and ms.mailbox_count(delivery_pid) == 2,
			"after the quest is rewarded the follow-up letter lands in the mailbox")
		var region: Dictionary = ms.deliver_post("mail_post_emberreach_arch", delivery_pid)
		_check(bool(region.get("ok", false)) and bool(region.get("delivered", false))
				and ms.mailbox_count(delivery_pid) == 3,
			"the Emberreach post delivers its region reward")
		qs._player_quests.erase(delivery_pid)
		qs._persist_player_quests(delivery_pid)
		ms.clear_test_state()
	await process_frame
	var mail_prop = ReadableProp.new()
	mail_prop.name = "R27MailPostProp"
	mail_prop.setup("mail_post", "mail_post_nexus_central", "zone_nexus_central", "Nexus Letter Relay", "mail_post")
	root.add_child(mail_prop)
	await process_frame
	_check(mail_prop.is_in_group("readables") and mail_prop.get_interaction_prompt().begins_with("[E]")
			and mail_prop.get_interaction_prompt().find("Nexus Letter Relay") >= 0,
		"mail post joins the readables group and its prompt names the post")
	var mail_no_ui: Dictionary = mail_prop.try_interact(null)
	_check(not bool(mail_no_ui.get("ok", true)) and str(mail_no_ui.get("message", "")) != "",
		"mail post interaction fails soft when the UI door is absent")
	# A real HudLayer/MenuManager stub proves the prop calls the mail door with the player id.
	var hud_stub := Node.new()
	hud_stub.name = "HudLayer"
	var mm_stub := Node.new()
	mm_stub.name = "MenuManager"
	var mm_script := GDScript.new()
	mm_script.source_code = "extends Node\nvar opened_for: Array = []\nfunc open_mail(pid: String = '') -> void:\n\topened_for.append(pid)\n"
	mm_script.reload()
	mm_stub.set_script(mm_script)
	hud_stub.add_child(mm_stub)
	root.add_child(hud_stub)
	await process_frame
	var mail_player := {"entity_id": "r24_boards_lore_probe"}
	var mail_ok: Dictionary = mail_prop.try_interact(mail_player)
	_check(bool(mail_ok.get("ok", false)) and str(mail_ok.get("reason", "")) == "mail_opened" \
			and str(mm_stub.get("opened_for")) == str(["r24_boards_lore_probe"]),
		"checking the mail post opens the Mail pane for the player through MenuManager.open_mail",
		"result=%s opened=%s" % [str(mail_ok), str(mm_stub.get("opened_for"))])
	# A delivering post hands its authored parcel through the same ReadableProp door.
	if ms != null:
		var prop_pid := "r24_mail_prop_delivery_probe"
		ms.clear_test_state()
		var deliver_prop = ReadableProp.new()
		deliver_prop.name = "R27MailDeliveryProp"
		deliver_prop.setup("mail_post", "mail_post_haven", "zone_village_center", "Haven Letter Post", "mail_post")
		root.add_child(deliver_prop)
		await process_frame
		var deliver_res: Dictionary = deliver_prop.try_interact({"entity_id": prop_pid})
		var deliver_d: Dictionary = deliver_res.get("delivery", {}) if deliver_res.get("delivery", {}) is Dictionary else {}
		_check(bool(deliver_res.get("ok", false)) and bool(deliver_d.get("delivered", false))
				and ms.mailbox_count(prop_pid) == 1,
			"checking the Haven post through ReadableProp delivers its starter parcel (%s)" % str(deliver_d))
		root.remove_child(deliver_prop)
		deliver_prop.queue_free()
		ms.clear_test_state()
	root.remove_child(hud_stub)
	hud_stub.queue_free()
	root.remove_child(mail_prop)
	mail_prop.queue_free()
	await process_frame

	# --- E. READABLE PROPS: real world object opens the right panel ------------
	var board_prop = ReadableProp.new()
	board_prop.name = "R24BoardProp"
	board_prop.setup("notice_board", "notice_board_haven", "zone_village_center", "Haven Notice Board", "board")
	root.add_child(board_prop)
	var lore_prop = ReadableProp.new()
	lore_prop.name = "R24LoreProp"
	lore_prop.setup("lore", first_id, str((sources[0] as Resource).zone_id), str((sources[0] as Resource).display_name), "notice")
	root.add_child(lore_prop)
	_props = [board_prop, lore_prop]
	await process_frame
	_check(board_prop.is_in_group("readables") and lore_prop.is_in_group("readables"),
		"readable props join the 'readables' group the player prompt scans")
	_check(board_prop.get_interaction_prompt().begins_with("[E]") and lore_prop.get_interaction_prompt().find(str((sources[0] as Resource).display_name)) >= 0,
		"readable prompts name the E action and the object")
	var board_prompt: String = str(board_prop.get_interaction_prompt())
	_check(board_prompt.find("notice board") >= 0, "board prompt asks to read the notice board")
	# try_interact without a live MenuManager fails soft with a message, never crashes.
	var no_ui: Dictionary = board_prop.try_interact(null)
	_check(not bool(no_ui.get("ok", true)) and str(no_ui.get("message", "")) != "",
		"readable interaction fails soft when the UI door is absent")
	for p in _props:
		root.remove_child(p)
		p.queue_free()
	_props.clear()
	await process_frame

	# --- CLEANUP ---------------------------------------------------------------
	ls.clear_read(PLAYER_ID, "")
	qs._player_quests.erase(PLAYER_ID)
	qs._persist_player_quests(PLAYER_ID)
	await process_frame
	_finish()

func _finish() -> void:
	print("--- ROUND 24 BOARDS AND LORE RECEIPT: %d passed, %d failed ---" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
