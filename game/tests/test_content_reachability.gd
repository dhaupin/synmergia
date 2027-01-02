## test_content_reachability.gd - T0G06T-SYN-7JY32.
##
## Dead content and honest reachability: every quest, item, recipe and gate
## reaches a runtime door that reads its own fields. The earlier gates cover
## pieces (test_quest_completability for prerequisites/rewards,
## test_gear_obtainable for the twelve gear items, test_offering_doors for the
## shelves, test_ward_gate_closed for the key legs). This file is the cross-
## family reachability sweep and states the missing legs:
##
##   A. QUESTS    both ends of every quest (giver and turn-in) are placed NPCs,
##                and each end has an authored door that reads the quest id:
##                the NPC's offering list, a GIVE_QUEST/COMPLETE_QUEST
##                dialogue action, or auto_complete for the turn-in.
##   B. ITEMS     every item record reaches an acquisition door that reads its
##                id or its item_category: a placed vendor's catalog or
##                category sweep, a live loot table (enemy, harvest node, black
##                market roll, opened consumable), a hosted recipe, a quest /
##                starter-kit / event / dialogue reward, a mail-post delivery,
##                a gate or gateway key, or a sigil sink row. The six ward
##                tablets that rode no door were wired to the Haven jeweler's
##                bench (vendor_haven_jewelry) in this round; the sweep pins them.
##   B2. SIDE     every authored cache row resolves its zone/item/table/gate,
##                every mail-post delivery resolves its parcel/quest, and every
##                event resolves its zones/rewards and carries a live effect.
##   C. RECIPES   every recipe names a hosted station (NONE = hand, an NPC
##                CraftingService offering, or a placeable furnishing whose
##                provides_function maps through HousingService.STATION_FUNCTIONS),
##                and every input, byproduct and output resolves (item or glider).
##   D. GATES     the ward gate's key mounts/items/embargo resolve, has a token
##                key, names what it opens, and WardGateService exposes the live
##                readers; every security gate rule's action is requested by a
##                runtime consumer; every gateway's source/destination zones and
##                activation requirement resolve, and a key item resolves.
##   E. TITLES    title ids are bare (filename title_<id>.tres), and every title
##                reaches a grant door (achievement title_reward, mystery
##                reward_title_id, sigil sink purchase, dialogue UNLOCK_TITLE,
##                quest reward or the named code-owned grants). Every title id
##                referenced by data resolves.
##   F. NEGATIVE  each checker is proven to refuse a fabricated broken record,
##      CONTROLS  so a green run cannot mean "the checker never fires".
##
## Run: godot --headless --path game --script res://tests/test_content_reachability.gd
extends SceneTree

const ItemScript = preload("res://core/schemas/item.gd")
const RecipeDataScript = preload("res://core/schemas/recipe_data.gd")
const QuestDataScript = preload("res://core/schemas/quest_data.gd")
const DialogueDataScript = preload("res://core/schemas/dialogue_data.gd")
const GatewayDataScript = preload("res://core/schemas/gateway_data.gd")
const WardGateDataScript = preload("res://core/schemas/ward_gate_data.gd")
const GateRuleDataScript = preload("res://core/schemas/gate_rule_data.gd")
const TitleDataScript = preload("res://core/schemas/title_data.gd")
const LoreSourceDataScript = preload("res://core/schemas/lore_source_data.gd")
const WorldHazardScript = preload("res://core/schemas/world_hazard.gd")
const MailPostDataScript = preload("res://core/schemas/mail_post_data.gd")
const EventDataScript = preload("res://core/schemas/event_data.gd")

const ITEM_DIRS := ["items", "weapons", "armors", "accessories", "consumables", "resources", "furnishings"]
## Code-owned title grants that no data record points at (the leaf manifest
## names the reader of each): guild_founder = GuildService.create_guild,
## veteran = TitleService._grant_level_titles at unlock_level 50.
## Round 16: the twelve faction rank titles are granted by
## FactionManager._grant_rank_titles on the standing path; their record still
## names the real faction and rank the gate checks below.
const CODE_GRANTED_TITLES := [
	"guild_founder", "veteran",
	"alliance_trusted", "alliance_honoured", "alliance_allied",
	"horde_cairn_sworn", "horde_gate_warden", "horde_hearth_bound",
	"nexus_acknowledged", "nexus_linked", "nexus_kin",
	"road_wayfarer", "road_road_kept", "road_freewalker",
]

var _pass: int = 0
var _fail: int = 0
var _dialogue_cache: Dictionary = {}
var _check_count: int = 0
var _completed: bool = false


func _initialize() -> void:
	await process_frame
	await process_frame
	await _run()
	if _fail == 0 and (not _completed or _check_count < 20):
		_fail += 1
		printerr("FAIL  the gate aborted before all legs ran (%d checks)" % _check_count)
	print("--- CONTENT REACHABILITY: %d passed, %d failed ---" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)


func _check(cond: bool, label: String, detail: String = "") -> void:
	_check_count += 1
	if cond:
		_pass += 1
		print("PASS  ", label, (" -- " + detail) if detail != "" else "")
	else:
		_fail += 1
		printerr("FAIL  ", label, (" -- " + detail) if detail != "" else "")


func _files(dir_path: String) -> Array:
	var out: Array = []
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return out
	dir.list_dir_begin()
	var file := dir.get_next()
	while file != "":
		if file.ends_with(".tres"):
			out.append(file)
		file = dir.get_next()
	dir.list_dir_end()
	out.sort()
	return out


func _load_all(dir_path: String) -> Array:
	var out: Array = []
	for f in _files(dir_path):
		var res = load(dir_path + "/" + f)
		if res != null:
			out.append(res)
	return out


func _walk_gd(dir_path: String, out: Dictionary) -> void:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return
	dir.list_dir_begin()
	var entry := dir.get_next()
	while entry != "":
		if entry.begins_with("."):
			entry = dir.get_next()
			continue
		var full := dir_path + "/" + entry
		if dir.current_is_dir():
			_walk_gd(full, out)
		elif entry.ends_with(".gd"):
			var fname := full.get_file()
			if fname != "gate_service.gd" and fname != "gate_keeper.gd" and fname != "gate_rule_data.gd":
				out[full] = FileAccess.get_file_as_string(full)
		entry = dir.get_next()
	dir.list_dir_end()


func _append_unique(arr: Array, value: Variant) -> void:
	if value == null or str(value) == "" or arr.has(value):
		return
	arr.append(value)


# --- shared catalog loaders ------------------------------------------------

func _collect_npcs(ds) -> Dictionary:
	var out: Dictionary = {}
	for npc in ds.get_all_npcs():
		if npc != null:
			out[str(npc.id)] = npc
	return out


func _collect_zones(ds) -> Dictionary:
	var out: Dictionary = {}
	for zone in ds.get_all_zones():
		if zone != null:
			out[str(zone.id)] = zone
	return out


func _npc_placed(npc, zones: Dictionary) -> bool:
	if npc == null:
		return false
	var zone := str(npc.zone_id)
	return zone != "" and zones.has(zone)


func _offering(ref_id: String):
	if ref_id == "":
		return null
	var path := "res://data/npc_offerings/%s.tres" % ref_id
	if not ResourceLoader.exists(path):
		return null
	return load(path)


func _npc_offerings(npc) -> Array:
	var out: Array = []
	if npc == null:
		return out
	for inc in npc.includes:
		if not inc is Dictionary:
			continue
		var t := str(inc.get("type", ""))
		if t == "offering" or t == "vendor":
			var off = _offering(str(inc.get("ref_id", "")))
			if off != null:
				out.append(off)
	return out


func _included_dialogue_ids(npc) -> Array:
	var out: Array = []
	if npc == null:
		return out
	for inc in npc.includes:
		if not inc is Dictionary:
			continue
		var t := str(inc.get("type", ""))
		if t == "dialogue":
			_append_unique(out, str(inc.get("dialogue_id", "")))
		elif t == "offering" or t == "vendor":
			var off = _offering(str(inc.get("ref_id", "")))
			if off != null and str(off.get("type")) == "dialogue":
				_append_unique(out, str(off.get("dialogue_id")))
	return out


func _dialogue(dlg_id: String):
	if _dialogue_cache.has(dlg_id):
		return _dialogue_cache[dlg_id]
	var path := "res://data/dialogues/%s.tres" % dlg_id
	var res = load(path) if ResourceLoader.exists(path) else null
	_dialogue_cache[dlg_id] = res
	return res


func _collect_dialogue_action(action_type: Variant, action_data: Variant, out: Dictionary) -> void:
	if not action_data is Dictionary:
		return
	var t := int(action_type)
	if t == DialogueDataScript.DialogActionType.GIVE_QUEST:
		_append_unique(out["give"], str(action_data.get("quest_id", "")))
	elif t == DialogueDataScript.DialogActionType.COMPLETE_QUEST:
		_append_unique(out["complete"], str(action_data.get("quest_id", "")))
	elif t == DialogueDataScript.DialogActionType.GIVE_ITEM:
		_append_unique(out["items"], str(action_data.get("item_id", "")))
	elif t == DialogueDataScript.DialogActionType.UNLOCK_TITLE:
		_append_unique(out["titles"], str(action_data.get("title_id", "")))


func _dialogue_actions(dlg) -> Dictionary:
	var out := {"give": [], "complete": [], "items": [], "titles": []}
	if dlg == null or not ("nodes" in dlg):
		return out
	for node in dlg.nodes:
		if not node is Dictionary:
			continue
		_collect_dialogue_action(node.get("action_type", -1), node.get("action_data", {}), out)
		var choices: Variant = node.get("choices", [])
		if choices is Array:
			for choice in choices:
				if choice is Dictionary:
					_collect_dialogue_action(choice.get("action_type", -1), choice.get("action_data", {}), out)
	return out


func _npc_dialogue_actions(npcs: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for nid in npcs:
		var agg := {"give": [], "complete": [], "items": [], "titles": []}
		for dlg_id in _included_dialogue_ids(npcs[nid]):
			var acts := _dialogue_actions(_dialogue(str(dlg_id)))
			for key in agg:
				for value in acts[key]:
					_append_unique(agg[key], value)
		out[nid] = agg
	return out


func _quest_offers(npcs: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for nid in npcs:
		var npc = npcs[nid]
		var ids: Array = []
		if npc != null and npc.has_method("get_quest_offer_ids"):
			for qid in npc.get_quest_offer_ids():
				_append_unique(ids, str(qid))
		out[nid] = ids
	return out


func _collect_items() -> Dictionary:
	var out: Dictionary = {}
	for dir in ITEM_DIRS:
		for res in _load_all("res://data/" + dir):
			if res is ItemScript and str(res.id) != "":
				out[str(res.id)] = res
	return out


# --- A. quests -------------------------------------------------------------

func _quest_door_problems(quests: Array, npcs: Dictionary, zones: Dictionary,
		offers: Dictionary, actions: Dictionary) -> Array:
	var out: Array = []
	for quest in quests:
		if not quest is QuestDataScript:
			continue
		var qid := str(quest.id)
		var gid := str(quest.giver_npc_id)
		var tid := str(quest.turn_in_npc_id)
		if tid == "":
			tid = gid
		if not npcs.has(gid) or not _npc_placed(npcs[gid], zones):
			out.append("%s: giver '%s' is missing or unplaced" % [qid, gid])
		if not npcs.has(tid) or not _npc_placed(npcs[tid], zones):
			out.append("%s: turn-in '%s' is missing or unplaced" % [qid, tid])
		var give_ids: Array = actions.get(gid, {}).get("give", [])
		var complete_ids: Array = actions.get(tid, {}).get("complete", [])
		var offer_ids: Array = offers.get(gid, [])
		var turn_offer_ids: Array = offers.get(tid, [])
		if not offer_ids.has(qid) and not give_ids.has(qid):
			out.append("%s: no offer door on giver %s (offering/dialogue names no such quest)" % [qid, gid])
		if not bool(quest.auto_complete) and not turn_offer_ids.has(qid) and not complete_ids.has(qid):
			out.append("%s: no turn-in door on %s (offering/dialogue names no such quest)" % [qid, tid])
	return out


# --- B. items --------------------------------------------------------------

func _add_door(doors: Dictionary, item_id: String, label: String) -> void:
	if not doors.has(item_id):
		doors[item_id] = []
	if not doors[item_id].has(label):
		doors[item_id].append(label)


func _door_has_non_recipe(doors: Dictionary, item_id: String) -> bool:
	for label in doors.get(item_id, []):
		if not str(label).begins_with("recipe:"):
			return true
	return false


func _live_loot_tables(ds, items: Dictionary, doors: Dictionary) -> Dictionary:
	var live: Dictionary = {}
	for enemy in ds.get_all_enemies():
		if enemy == null:
			continue
		for field in ["loot_table_id", "secondary_loot_table_id"]:
			if field in enemy:
				var tid := str(enemy.get(field))
				if tid != "":
					live[tid] = "enemy:" + str(enemy.id)
	var harvest = load("res://data/balance/harvest_nodes.tres")
	if harvest != null and "rows" in harvest:
		for row in harvest.rows:
			if row is Dictionary:
				var hid := str(row.get("loot_table_id", ""))
				if hid != "":
					live[hid] = "harvest:" + str(row.get("id", ""))
	var bm = load("res://data/balance/black_market.tres")
	if bm != null and "rolls" in bm:
		for roll in bm.rolls:
			if roll is Dictionary:
				var path := str(roll.get("table", ""))
				if path != "":
					live[path.get_file().get_basename()] = "black_market:" + str(roll.get("roll_id", ""))
	for iid in items:
		var it = items[iid]
		if "opens_loot_table_id" in it:
			var table_id := str(it.opens_loot_table_id)
			if table_id != "" and not doors.get(iid, []).is_empty():
				live[table_id] = "consumable:" + str(iid)
	return live


func _station_hosts(npcs: Dictionary, zones: Dictionary, items: Dictionary, doors: Dictionary) -> Dictionary:
	var hosts: Dictionary = {}
	for nid in npcs:
		var npc = npcs[nid]
		if not _npc_placed(npc, zones):
			continue
		for off in _npc_offerings(npc):
			if str(off.get("type")) != "service" or str(off.get("service_id")) != "CraftingService":
				continue
			var params: Variant = off.get("service_params")
			if params is Dictionary and params.has("station"):
				var st := int(params["station"])
				if not hosts.has(st):
					hosts[st] = []
				_append_unique(hosts[st], "npc:%s:%s" % [nid, str(off.id)])
	var hs = load("res://core/services/housing_service.gd")
	var fn_map: Dictionary = {}
	if hs != null and hs.has_method("get_script_constant_map"):
		fn_map = hs.get_script_constant_map().get("STATION_FUNCTIONS", {})
	for iid in items:
		var it = items[iid]
		if not ("provides_function" in it) or not ("is_placeable" in it):
			continue
		if not bool(it.is_placeable):
			continue
		var fn := str(it.provides_function)
		if fn == "" or not fn_map.has(fn):
			continue
		if not _door_has_non_recipe(doors, iid):
			continue
		var st2 := int(fn_map[fn])
		if not hosts.has(st2):
			hosts[st2] = []
		_append_unique(hosts[st2], "furnishing:%s" % iid)
	return hosts


func _build_item_doors(ds, items: Dictionary, npcs: Dictionary, zones: Dictionary,
		quests: Array, npc_actions: Dictionary) -> Dictionary:
	var doors: Dictionary = {}
	# Placed vendors: explicit catalog rows and category sweeps.
	for nid in npcs:
		var npc = npcs[nid]
		if not _npc_placed(npc, zones):
			continue
		for off in _npc_offerings(npc):
			if str(off.get("type")) != "vendor":
				continue
			for entry in off.catalog_items:
				if entry is Dictionary:
					var iid := str(entry.get("item_id", ""))
					if items.has(iid):
						_add_door(doors, iid, "vendor:%s:%s" % [nid, str(off.id)])
			var mode := str(off.get("stock_mode"))
			if mode == "by_category" or mode == "mixed":
				var cats: Array = off.sell_categories
				for iid in items:
					if cats.has(int(items[iid].item_category)):
						_add_door(doors, iid, "category:%s:%s" % [nid, str(off.id)])
	# Quest rewards.
	for quest in quests:
		if not quest is QuestDataScript:
			continue
		for reward in quest.rewards:
			if reward is Dictionary and str(reward.get("type", "")) == "item":
				_add_door(doors, str(reward.get("id", "")), "quest:" + str(quest.id))
	# Starter kit.
	var kit = load("res://data/balance/starter_kits.tres")
	if kit != null:
		for field in ["items_by_class", "items_by_role"]:
			if field in kit:
				var table: Variant = kit.get(field)
				if table is Dictionary:
					for key in table:
						var row: Variant = table[key]
						if row is Array:
							for iid in row:
								_add_door(doors, str(iid), "starter:" + str(field))
		if "guaranteed_items" in kit:
			for iid in kit.guaranteed_items:
				_add_door(doors, str(iid), "starter:guaranteed")
	# Event rewards.
	for ev in ds.get_all_events():
		if ev == null or not ("rewards" in ev):
			continue
		for reward in ev.rewards:
			if reward is Dictionary and str(reward.get("type", "")) == "item":
				_add_door(doors, str(reward.get("id", "")), "event:" + str(ev.id))
	# Authored mail-post deliveries.
	if ds.has_method("get_all_mail_posts"):
		for post in ds.get_all_mail_posts():
			if post == null or not ("delivery_id" in post) or str(post.delivery_id).strip_edges() == "":
				continue
			if not ("parcel" in post):
				continue
			for entry in post.parcel:
				if entry is Dictionary:
					var piid := str((entry as Dictionary).get("item_id", ""))
					if items.has(piid):
						_add_door(doors, piid, "mail_post:%s" % str(post.id))
	# Gate and gateway keys.
	for gid in ds.get_all_gates():
		var gate = ds.get_all_gates()[gid]
		if gate != null:
			for iid in gate.key_items:
				_add_door(doors, str(iid), "gate:" + str(gid))
	for gw in ds.get_all_gateways():
		if gw != null and str(gw.key_item_id) != "":
			_add_door(doors, str(gw.key_item_id), "gateway:" + str(gw.id))
	# Sigil sink item rows.
	var sink_cat = load("res://data/balance/sigil_sink_catalog.tres")
	if sink_cat != null and "sinks" in sink_cat:
		for row in sink_cat.sinks:
			if row is Dictionary:
				var sid := str(row.get("sink_id", ""))
				if items.has(sid):
					_add_door(doors, sid, "sink:" + str(row.get("offer_id", sid)))
	# Dialogue GIVE_ITEM actions on placed NPC trees.
	for nid in npc_actions:
		if not _npc_placed(npcs.get(nid, null), zones):
			continue
		for iid in npc_actions[nid].get("items", []):
			if items.has(str(iid)):
				_add_door(doors, str(iid), "dialogue:" + nid)
	# Live loot tables (enemy / harvest / black market / opened consumable).
	var live := _live_loot_tables(ds, items, doors)
	for tid in live:
		var path := "res://data/loot_tables/%s.tres" % tid
		if not ResourceLoader.exists(path):
			continue
		var table = load(path)
		if table == null or not ("entries" in table):
			continue
		for entry in table.entries:
			if entry is Dictionary:
				var iid2 := str(entry.get("item_id", ""))
				if items.has(iid2):
					_add_door(doors, iid2, "loot:%s" % tid)
	var hosts := _station_hosts(npcs, zones, items, doors)
	# Recipes whose station has a host door.
	for recipe in ds.get_all_recipes():
		if not recipe is RecipeDataScript:
			continue
		var station := int(recipe.station)
		if station != 0 and not hosts.has(station):
			continue
		if recipe.output is Dictionary:
			var oid := str(recipe.output.get("item_id", ""))
			if items.has(oid):
				_add_door(doors, oid, "recipe:%s" % str(recipe.id))
	return {"doors": doors, "hosts": hosts, "live": live}


func _item_door_misses(items: Dictionary, doors: Dictionary) -> Array:
	var out: Array = []
	for iid in items:
		if doors.get(iid, []).is_empty():
			out.append("%s (category %d)" % [iid, int(items[iid].item_category)])
	return out


# --- B2. side content: caches, mail deliveries, events ---------------------

func _cache_row_problems(rows: Array, items: Dictionary, zones: Dictionary, factions: Dictionary) -> Array:
	var out: Array = []
	for raw in rows:
		if not (raw is Dictionary):
			out.append("cache row is not a Dictionary")
			continue
		var row: Dictionary = raw
		if str(row.get("kind", "node")) != "cache":
			continue
		var cid := str(row.get("id", "?"))
		if str(row.get("display_name", "")).strip_edges() == "":
			out.append("%s: cache has no display_name" % cid)
		var zid := str(row.get("zone_id", ""))
		if zid == "" or not zones.has(zid):
			out.append("%s: zone '%s' missing" % [cid, zid])
		if not items.has(str(row.get("item_id", ""))):
			out.append("%s: item '%s' missing" % [cid, str(row.get("item_id", ""))])
		var lt := str(row.get("loot_table_id", ""))
		if lt == "" or not ResourceLoader.exists("res://data/loot_tables/%s.tres" % lt):
			out.append("%s: loot table '%s' missing" % [cid, lt])
		var hazard := str(row.get("requires_hazard", ""))
		if hazard != "" and not WorldHazardScript.is_hazard(hazard):
			out.append("%s: hazard '%s' not in WorldHazard" % [cid, hazard])
		var fid := str(row.get("requires_faction", ""))
		if fid != "" and not factions.has(fid):
			out.append("%s: faction '%s' missing" % [cid, fid])
		if int(row.get("min_faction_rank", 0)) > 0 and fid == "":
			out.append("%s: min_faction_rank has no faction" % cid)
		if row.has("min_hazard_ward"):
			var ward_v = row.get("min_hazard_ward")
			if not (ward_v is int or ward_v is float) or float(ward_v) <= 0.0 or float(ward_v) > 0.9:
				out.append("%s: min_hazard_ward %s is not in (0, 0.9]" % [cid, str(ward_v)])
			elif hazard == "":
				out.append("%s: min_hazard_ward has no requires_hazard" % cid)
	return out


func _mail_delivery_problems(posts: Array, items: Dictionary, quests: Dictionary) -> Array:
	var out: Array = []
	for post in posts:
		if post == null or not ("delivery_id" in post):
			continue
		var did := str(post.delivery_id).strip_edges()
		if did == "":
			continue
		var pid := "mail_post:" + str(post.id)
		if str(post.subject).strip_edges() == "":
			out.append("%s: delivery has no subject" % pid)
		if str(post.letter).strip_edges() == "":
			out.append("%s: delivery has no letter" % pid)
		var req := str(post.requires_quest).strip_edges() if "requires_quest" in post else ""
		if req != "" and not quests.has(req):
			out.append("%s: required quest '%s' missing" % [pid, req])
		var parcel_v: Variant = post.parcel if "parcel" in post else []
		if not (parcel_v is Array):
			out.append("%s: parcel is not an array" % pid)
		else:
			for entry in (parcel_v as Array):
				if not (entry is Dictionary):
					out.append("%s: malformed parcel row" % pid)
					continue
				var iid := str((entry as Dictionary).get("item_id", ""))
				if not items.has(iid):
					out.append("%s: parcel item '%s' missing" % [pid, iid])
	return out


func _event_problems(events: Array, items: Dictionary, zones: Dictionary) -> Array:
	var out: Array = []
	for ev in events:
		if ev == null:
			continue
		var eid := str(ev.get("id", "?"))
		if not eid.begins_with("event_"):
			out.append("%s: id has no event_ prefix" % eid)
		var az_v: Variant = ev.get("affected_zones")
		if az_v is Array:
			for zid in (az_v as Array):
				if not zones.has(str(zid)):
					out.append("%s: affected zone '%s' missing" % [eid, str(zid)])
		for reward in ev.get("rewards"):
			if reward is Dictionary and str((reward as Dictionary).get("type", "")) == "item":
				var iid := str((reward as Dictionary).get("id", ""))
				if not items.has(iid):
					out.append("%s: reward item '%s' missing" % [eid, iid])
		var has_effect := absf(float(ev.get("xp_multiplier")) - 1.0) > 0.0001 \
				or absf(float(ev.get("gold_multiplier")) - 1.0) > 0.0001 \
				or absf(float(ev.get("drop_rate_multiplier")) - 1.0) > 0.0001 \
				or absf(float(ev.get("reputation_multiplier")) - 1.0) > 0.0001 \
				or absf(float(ev.get("pvp_honor_multiplier")) - 1.0) > 0.0001 \
				or float(ev.get("crafting_cost_reduction")) > 0.0001 \
				or not (ev.get("rewards") as Array).is_empty() \
				or not (ev.get("event_quests") as Array).is_empty()
		if not has_effect:
			out.append("%s: event carries no live modifier, reward or quest" % eid)
	return out


func _side_content_problems(ds, items: Dictionary, zones: Dictionary, factions: Dictionary, quests: Dictionary) -> Array:
	var out: Array = []
	var harvest = load("res://data/balance/harvest_nodes.tres")
	var rows: Array = harvest.rows if harvest != null and "rows" in harvest else []
	var cache_count := 0
	for raw in rows:
		if raw is Dictionary and str((raw as Dictionary).get("kind", "node")) == "cache":
			cache_count += 1
	if cache_count < 1:
		out.append("no authored cache rows in the harvest catalog")
	out.append_array(_cache_row_problems(rows, items, zones, factions))
	var posts: Array = ds.get_all_mail_posts() if ds.has_method("get_all_mail_posts") else []
	var delivery_count := 0
	for post in posts:
		if post != null and "delivery_id" in post and str(post.delivery_id).strip_edges() != "":
			delivery_count += 1
	if delivery_count < 1:
		out.append("no authored mail-post deliveries")
	out.append_array(_mail_delivery_problems(posts, items, quests))
	var events: Array = ds.get_all_events() if ds.has_method("get_all_events") else []
	out.append_array(_event_problems(events, items, zones))
	return out


# --- C. recipes ------------------------------------------------------------

func _recipe_problems(recipes: Array, items: Dictionary, hosts: Dictionary) -> Array:
	var out: Array = []
	for recipe in recipes:
		if not recipe is RecipeDataScript:
			continue
		var rid := str(recipe.id)
		var station := int(recipe.station)
		if station != 0 and not hosts.has(station):
			out.append("%s: station %d has no host door" % [rid, station])
		var oid := ""
		if recipe.output is Dictionary:
			oid = str(recipe.output.get("item_id", ""))
		if oid == "":
			out.append("%s: empty output" % rid)
		elif not items.has(oid) and not ResourceLoader.exists("res://data/gliders/%s.tres" % oid):
			out.append("%s: output '%s' resolves to no item or glider" % [rid, oid])
		for entry in recipe.inputs:
			if entry is Dictionary:
				var iid := str(entry.get("item_id", ""))
				if iid != "" and not items.has(iid):
					out.append("%s: input '%s' missing" % [rid, iid])
		for entry in recipe.byproducts:
			if entry is Dictionary:
				var bid := str(entry.get("item_id", ""))
				if bid != "" and not items.has(bid):
					out.append("%s: byproduct '%s' missing" % [rid, bid])
	return out


# --- D. gates --------------------------------------------------------------

func _ward_gate_problems(gates: Dictionary, mounts: Dictionary, items: Dictionary, wgs: Node) -> Array:
	var out: Array = []
	for gid in gates:
		var gate = gates[gid]
		if gate == null:
			out.append("%s: null record" % gid)
			continue
		if str(gate.id) == "" or str(gate.id) != str(gid):
			out.append("%s: id '%s' does not match its key" % [gid, str(gate.id)])
		for mid in gate.key_mount_ids:
			if not mounts.has(str(mid)):
				out.append("%s: key mount '%s' missing" % [gid, str(mid)])
		for iid in gate.key_items:
			if not items.has(str(iid)):
				out.append("%s: key item '%s' missing" % [gid, str(iid)])
		for eid in gate.embargoed_items:
			if not items.has(str(eid)):
				out.append("%s: embargoed item '%s' missing" % [gid, str(eid)])
		if (gate.key_mount_ids as Array).is_empty() and (gate.key_items as Array).is_empty():
			out.append("%s: no token key (role-only gate)" % gid)
		if (gate.opens as Array).is_empty():
			out.append("%s: opens names nothing" % gid)
	if wgs == null:
		out.append("WardGateService is not running")
	else:
		for method in ["can_open", "gate_open_for", "allow_drop", "is_embargoed"]:
			if not wgs.has_method(method):
				out.append("WardGateService lacks %s()" % method)
	return out


func _action_consumed(action: String, files_text: Dictionary) -> bool:
	var dq := "\"%s\"" % action
	var sq := "'%s'" % action
	for path in files_text:
		var text := str(files_text[path])
		if text.find(dq) != -1 or text.find(sq) != -1:
			return true
	return false


func _security_rule_problems(rules: Dictionary, files_text: Dictionary) -> Array:
	var out: Array = []
	var seen: Dictionary = {}
	for rid in rules:
		var rule = rules[rid]
		if rule == null:
			out.append("%s: null record" % rid)
			continue
		if str(rule.id) != str(rid):
			out.append("%s: id '%s' does not match its key" % [rid, str(rule.id)])
		var scope := str(rule.scope)
		var action := str(rule.action)
		if scope == "" or action == "":
			out.append("%s: empty scope/action" % rid)
		if not ["*", "qos", "security", "admin"].has(scope):
			out.append("%s: unknown scope '%s'" % [rid, scope])
		var key := "%s|%s" % [scope, action]
		if seen.has(key):
			out.append("%s: duplicate (scope, action) pair %s" % [rid, key])
		seen[key] = true
		if action != "*" and not _action_consumed(action, files_text):
			out.append("%s: action '%s' is requested by no runtime consumer" % [rid, action])
	return out


func _gateway_problems(gateways: Array, zones: Dictionary, factions: Dictionary,
		items: Dictionary, quests: Dictionary) -> Array:
	var out: Array = []
	for gw in gateways:
		if not gw is GatewayDataScript:
			continue
		var gid := str(gw.id)
		var src := str(gw.source_zone_id)
		var dst := str(gw.destination_zone_id)
		if src == "" or not zones.has(src):
			out.append("%s: source zone '%s' missing" % [gid, src])
		if dst == "" or not zones.has(dst):
			out.append("%s: destination zone '%s' missing" % [gid, dst])
		if bool(gw.is_anchor) and src != dst:
			out.append("%s: anchor source != destination" % gid)
		var gtype := int(gw.gateway_type)
		if gtype < 0 or gtype > 5:
			out.append("%s: gateway_type %d out of range" % [gid, gtype])
		var req := int(gw.activation_requirement)
		if req != 0:
			var value := str(gw.requirement_value)
			match req:
				GatewayDataScript.ActivationRequirement.QUEST_COMPLETE:
					if not quests.has(value):
						out.append("%s: requirement quest '%s' missing" % [gid, value])
				GatewayDataScript.ActivationRequirement.LEVEL_REACH:
					if int(gw.requirement_value_int) <= 0:
						out.append("%s: LEVEL_REACH has no positive level" % gid)
				GatewayDataScript.ActivationRequirement.FACTION_RANK:
					if not factions.has(value):
						out.append("%s: requirement faction '%s' missing" % [gid, value])
				GatewayDataScript.ActivationRequirement.ITEM_HOLD:
					if not items.has(value):
						out.append("%s: requirement item '%s' missing" % [gid, value])
				GatewayDataScript.ActivationRequirement.ZONE_VISITED:
					if not zones.has(value):
						out.append("%s: requirement zone '%s' missing" % [gid, value])
				GatewayDataScript.ActivationRequirement.GUILD_RANK:
					pass
				GatewayDataScript.ActivationRequirement.DAILY:
					pass
				_:
					out.append("%s: unknown activation requirement %d" % [gid, req])
		var key_item := str(gw.key_item_id)
		if key_item != "" and not items.has(key_item):
			out.append("%s: key item '%s' missing" % [gid, key_item])
		if bool(gw.requires_key) and key_item == "":
			out.append("%s: requires_key with no key_item_id" % gid)
	return out


# --- E2. readables ----------------------------------------------------------

func _collect_landmarks(ds) -> Dictionary:
	var out: Dictionary = {}
	if ds == null or not ds.has_method("get_all_landmarks"):
		return out
	for lm in ds.get_all_landmarks():
		if lm != null:
			out[str(lm.id)] = lm
	return out


func _collect_worlds() -> Dictionary:
	var out: Dictionary = {}
	for w in _load_all("res://data/worlds"):
		if w != null:
			out[str(w.id)] = w
	return out


## A readable's seat must be honest about what its landmark is:
##   point (has_position): the landmark's own dir; no anchor id.
##   band (anchor_points): a named anchor point on the band; no single dir.
##   world-level (world_id != main): the world's own declared anchor.
## Every seat also needs a real world structure builder.
func _lore_problems(sources: Array, zones: Dictionary, landmarks: Dictionary, bl,
		worlds: Dictionary = {}) -> Array:
	var out: Array = []
	for src in sources:
		if src == null:
			out.append("null lore source")
			continue
		var sid := str(src.get("id"))
		if sid == "":
			out.append("lore source with empty id")
			continue
		if not ResourceLoader.exists("res://data/lore_sources/%s.tres" % sid):
			out.append("%s: record file missing" % sid)
		var zid := str(src.get("zone_id"))
		var zone = zones.get(zid, null)
		if zid == "" or zone == null:
			out.append("%s: zone '%s' missing" % [sid, zid])
		if str(src.get("display_name")).strip_edges() == "" or str(src.get("kind")).strip_edges() == "":
			out.append("%s: missing display_name or kind" % sid)
		if str(src.get("body")).strip_edges() == "":
			out.append("%s: empty body" % sid)
		var lid := str(src.get("landmark_id"))
		if lid != "":
			var lm = landmarks.get(lid, null)
			if lm == null:
				out.append("%s: landmark '%s' missing" % [sid, lid])
				continue
			var anchor_id: String = str(src.get("landmark_anchor_id")) if "landmark_anchor_id" in src else ""
			var wid: String = str(lm.get("world_id"))
			if wid == "":
				wid = "main"
			var lzone: String = str(lm.get("zone_id"))
			if wid != "main":
				if lm.has_position() or lm.has_anchors():
					out.append("%s: world-level landmark '%s' must have no dir or anchor points" % [sid, lid])
				var w = worlds.get(wid, null)
				if w == null:
					out.append("%s: landmark '%s' names missing world '%s'" % [sid, lid, wid])
				elif not w.has_landmark_anchor():
					out.append("%s: world '%s' declares no landmark anchor for '%s'" % [sid, wid, lid])
				elif anchor_id != str(w.landmark_anchor_id):
					out.append("%s: world-level landmark '%s' must name world anchor '%s' (got '%s')" % [sid, lid, str(w.landmark_anchor_id), anchor_id])
				if lzone != zid:
					out.append("%s: landmark '%s' stands in zone '%s', not '%s'" % [sid, lid, lzone, zid])
			elif lm.has_position():
				if lm.has_anchors():
					out.append("%s: point landmark '%s' must not carry anchor_points" % [sid, lid])
				if anchor_id != "":
					out.append("%s: point landmark '%s' takes no anchor id (got '%s')" % [sid, lid, anchor_id])
				if lzone != zid:
					out.append("%s: landmark '%s' stands in zone '%s', not '%s'" % [sid, lid, lzone, zid])
			else:
				if not lm.has_anchors():
					out.append("%s: band landmark '%s' has no anchor points to seat a readable" % [sid, lid])
				elif anchor_id == "":
					out.append("%s: band landmark '%s' is a band, not a point: readable must name an anchor point" % [sid, lid])
				elif lm.anchor_by_id(anchor_id).is_empty():
					out.append("%s: band landmark '%s' has no anchor '%s'" % [sid, lid, anchor_id])
				elif lm.anchor_dir(anchor_id).length_squared() < 0.000001:
					out.append("%s: band landmark '%s' anchor '%s' has no dir" % [sid, lid, anchor_id])
				if lzone != "" and lzone != zid:
					out.append("%s: band landmark '%s' stands in zone '%s', not '%s'" % [sid, lid, lzone, zid])
			if bl == null or str(bl.kind_for_landmark(lid)) == "":
				out.append("%s: landmark '%s' has no world structure builder" % [sid, lid])
	return out


# --- E. titles -------------------------------------------------------------

func _title_context(ds) -> Dictionary:
	var ach_map: Dictionary = {}
	for ach in ds.get_all_achievements():
		if ach != null and str(ach.get("title_reward")) != "":
			ach_map[str(ach.get("title_reward"))] = str(ach.id)
	var mystery_map: Dictionary = {}
	for mystery in _load_all("res://data/mysteries"):
		var tid: String = str(mystery.get("reward_title_id")) if "reward_title_id" in mystery else ""
		if tid != "":
			mystery_map[tid] = str(mystery.id)
	var quest_map: Dictionary = {}
	for quest in ds.get_all_quests():
		if quest == null:
			continue
		if str(quest.get("title_reward")) != "":
			quest_map[str(quest.get("title_reward"))] = str(quest.id)
		for reward in quest.rewards:
			if reward is Dictionary and str(reward.get("type", "")) == "title" and str(reward.get("id", "")) != "":
				quest_map[str(reward.get("id"))] = str(quest.id)
	var sink_map: Dictionary = {}
	var sink_cat = load("res://data/balance/sigil_sink_catalog.tres")
	if sink_cat != null and "sinks" in sink_cat:
		for row in sink_cat.sinks:
			if row is Dictionary and int(row.get("kind", -1)) == 1:
				sink_map[str(row.get("sink_id", ""))] = str(row.get("offer_id", row.get("sink_id", "")))
	var dialogue_map: Dictionary = {}
	var dialogue_refs: Array = []
	for dlg in _load_all("res://data/dialogues"):
		var acts := _dialogue_actions(dlg)
		for tid2 in acts["titles"]:
			dialogue_refs.append(str(tid2))
			if not dialogue_map.has(str(tid2)):
				dialogue_map[str(tid2)] = str(dlg.get("id"))
	var refs: Array = []
	for tid3 in ach_map:
		refs.append(tid3)
	for tid4 in mystery_map:
		refs.append(tid4)
	for tid5 in quest_map:
		refs.append(tid5)
	for tid6 in sink_map:
		refs.append(tid6)
	for tid7 in dialogue_refs:
		refs.append(tid7)
	var faction_ranks: Dictionary = {}
	for f in ds.get_all_factions():
		if f != null and f.has_method("sorted_ranks"):
			faction_ranks[str(f.id)] = maxi(0, (f.sorted_ranks() as Array).size() - 1)
	return {"achievements": ach_map, "mysteries": mystery_map, "quests": quest_map,
		"sinks": sink_map, "dialogues": dialogue_map, "references": refs,
		"faction_ranks": faction_ranks}


func _title_problems(titles: Array, ctx: Dictionary) -> Array:
	var out: Array = []
	var ids: Dictionary = {}
	for title in titles:
		if title == null:
			continue
		var tid := str(title.id)
		if tid == "":
			out.append("title record with empty id")
			continue
		if ids.has(tid):
			out.append("%s: duplicate title id" % tid)
		ids[tid] = true
		var base: String = title.resource_path.get_file().get_basename() if title.resource_path != "" else ""
		if tid.begins_with("title_"):
			out.append("%s: title id carries the 'title_' file prefix" % tid)
		if base != "title_" + tid:
			out.append("%s: filename '%s.tres' != 'title_%s.tres'" % [tid, base, tid])
	var code_ok := {}
	for cid in CODE_GRANTED_TITLES:
		code_ok[cid] = true
	for title in titles:
		if title == null:
			continue
		var tid2 := str(title.id)
		var method := int(title.unlock_method)
		var door := false
		match method:
			TitleDataScript.UnlockMethod.ACHIEVEMENT:
				door = ctx["achievements"].has(tid2)
			TitleDataScript.UnlockMethod.QUEST:
				door = ctx["mysteries"].has(tid2) or ctx["quests"].has(tid2) \
					or ctx["dialogues"].has(tid2) or code_ok.has(tid2)
			TitleDataScript.UnlockMethod.PURCHASE:
				door = ctx["sinks"].has(tid2)
			TitleDataScript.UnlockMethod.LEVEL:
				door = int(title.unlock_level) > 0 and code_ok.has(tid2)
			TitleDataScript.UnlockMethod.FACTION_RANK:
				var uf := str(title.unlock_faction)
				var ur := int(title.unlock_rank)
				var ranks: Dictionary = ctx.get("faction_ranks", {})
				door = code_ok.has(tid2) and ranks.has(uf) and ur >= 1 and ur <= int(ranks[uf])
			_:
				door = code_ok.has(tid2)
		if not door:
			out.append("%s: no grant door for unlock_method %d" % [tid2, method])
	for ref in ctx["references"]:
		if not ids.has(str(ref)):
			out.append("unknown title reference '%s'" % str(ref))
	return out


# --- the run ---------------------------------------------------------------

func _run() -> void:
	var ds = root.get_node_or_null("DataService")
	_check(ds != null, "DataService present")
	if ds == null:
		return
	if not ds._loaded:
		ds.load_all_data()
	var zones := _collect_zones(ds)
	var npcs := _collect_npcs(ds)
	var quests: Array = []
	for q in ds.get_all_quests():
		if q is QuestDataScript:
			quests.append(q)
	var items := _collect_items()
	_check(zones.size() >= 19, "zones load", str(zones.size()))
	_check(npcs.size() >= 35, "NPCs load", str(npcs.size()))
	_check(quests.size() >= 70, "quests load", str(quests.size()))
	_check(items.size() >= 300, "items load", str(items.size()))

	var offers := _quest_offers(npcs)
	var npc_actions := _npc_dialogue_actions(npcs)

	# --- A. quests
	var qmisses := _quest_door_problems(quests, npcs, zones, offers, npc_actions)
	_check(qmisses.is_empty(), "every quest has a placed giver/turn-in with an offer and a turn-in door", str(qmisses))
	var fake_quest = QuestDataScript.new()
	fake_quest.id = "quest_control_unreachable"
	fake_quest.giver_npc_id = "npc_village_elder"
	fake_quest.turn_in_npc_id = "npc_village_elder"
	var qctl := _quest_door_problems([fake_quest], npcs, zones, offers, npc_actions)
	_check(not qctl.is_empty(), "NEGATIVE quest: an unwired quest is refused", str(qctl))

	# --- B. items
	var built: Dictionary = _build_item_doors(ds, items, npcs, zones, quests, npc_actions)
	var doors: Dictionary = built["doors"]
	var hosts: Dictionary = built["hosts"]
	var imisses := _item_door_misses(items, doors)
	_check(imisses.is_empty(), "every item reaches an acquisition door that reads its id or category", str(imisses))
	var door_counts: Dictionary = {}
	for iid in items:
		for label in doors.get(iid, []):
			var kind := str(label).split(":")[0]
			door_counts[kind] = int(door_counts.get(kind, 0)) + 1
	print("  item doors by kind: ", str(door_counts))
	var fake_item = ItemScript.new()
	fake_item.id = "item_control_unreachable"
	fake_item.item_category = 10
	var fake_items: Dictionary = {str(fake_item.id): fake_item}
	var ictl := _item_door_misses(fake_items, doors)
	_check(not ictl.is_empty(), "NEGATIVE item: an item with no vendor, loot, recipe, quest or reward door is refused", str(ictl))
	for tablet in ["acc_tablet_clay", "acc_tablet_ember", "acc_tablet_rime",
			"acc_tablet_tide", "acc_tablet_storm", "acc_tablet_mycel", "acc_tablet_void"]:
		_check(items.has(tablet) and not doors.get(tablet, []).is_empty(),
			"ward tablet '%s' is wired to a door" % tablet, str(doors.get(tablet, [])))

	# --- C. recipes
	var recipes: Array = []
	for r in ds.get_all_recipes():
		if r is RecipeDataScript:
			recipes.append(r)
	_check(recipes.size() >= 30, "recipes load", str(recipes.size()))
	var rmisses := _recipe_problems(recipes, items, hosts)
	_check(rmisses.is_empty(), "every recipe reaches a hosted station and resolves its inputs, byproducts and output", str(rmisses))
	_check(hosts.has(3), "the alchemy station (station 3) has a live host door", str(hosts.get(3, [])))
	var fake_recipe = RecipeDataScript.new()
	fake_recipe.id = "recipe_control_unreachable"
	fake_recipe.station = 9
	var fake_inputs: Array[Dictionary] = [{"item_id": "res_missing_control", "qty": 1}]
	fake_recipe.inputs = fake_inputs
	var fake_output: Dictionary = {"item_id": "item_missing_control", "qty": 1}
	fake_recipe.output = fake_output
	var fake_byproducts: Array[Dictionary] = []
	fake_recipe.byproducts = fake_byproducts
	var rctl := _recipe_problems([fake_recipe], items, hosts)
	_check(not rctl.is_empty(), "NEGATIVE recipe: unhosted station and dangling items are refused", str(rctl))

	# --- D. gates
	var gates: Dictionary = ds.get_all_gates()
	var mounts: Dictionary = ds.get_all_mounts()
	var wgs = root.get_node_or_null("WardGateService")
	_check(gates.size() >= 1, "ward gates load", str(gates.size()))
	var wmisses := _ward_gate_problems(gates, mounts, items, wgs)
	_check(wmisses.is_empty(), "every ward gate key resolves, names what it opens and reaches WardGateService's readers", str(wmisses))
	var fake_gate = WardGateDataScript.new()
	fake_gate.id = "gate_control_unreachable"
	var fake_mounts: Array[String] = ["mount_missing_control"]
	fake_gate.key_mount_ids = fake_mounts
	fake_gate.opens = [] as Array[String]
	var wctl := _ward_gate_problems({"gate_control_unreachable": fake_gate}, mounts, items, wgs)
	_check(not wctl.is_empty(), "NEGATIVE ward gate: a missing key mount and empty opens are refused", str(wctl))

	var rules: Dictionary = ds.get_security_gate_rules()
	var runtime_texts: Dictionary = {}
	for dir in ["res://core", "res://ui", "res://scenes"]:
		_walk_gd(dir, runtime_texts)
	_check(rules.size() >= 10, "security gate rules load", str(rules.size()))
	var smisses := _security_rule_problems(rules, runtime_texts)
	_check(smisses.is_empty(), "every security gate action is requested by a runtime consumer", str(smisses))
	var fake_rule = GateRuleDataScript.new()
	fake_rule.id = "gate_control_unreachable"
	fake_rule.scope = "security"
	fake_rule.action = "not_a_real_action"
	var sctl := _security_rule_problems({"gate_control_unreachable": fake_rule}, runtime_texts)
	_check(not sctl.is_empty(), "NEGATIVE security gate: an action no consumer requests is refused", str(sctl))

	var gateway_list: Array = []
	for gw in ds.get_all_gateways():
		gateway_list.append(gw)
	var factions: Dictionary = {}
	for f in ds.get_all_factions():
		if f != null:
			factions[str(f.id)] = f
	var qids: Dictionary = {}
	for q in quests:
		qids[str(q.id)] = true
	_check(gateway_list.size() >= 15, "gateways load", str(gateway_list.size()))
	var gmisses := _gateway_problems(gateway_list, zones, factions, items, qids)
	_check(gmisses.is_empty(), "every gateway's zones, requirement and key item resolve", str(gmisses))
	var side_misses := _side_content_problems(ds, items, zones, factions, qids)
	_check(side_misses.is_empty(), "every cache, mail delivery and event resolves its zone, item, table, gate and quest", str(side_misses))
	var fake_cache: Dictionary = {"kind": "cache", "id": "cache_control_unreachable", "display_name": "", "zone_id": "zone_nowhere", "item_id": "item_missing_control", "loot_table_id": "loot_missing_control", "requires_hazard": "not_a_hazard", "requires_faction": "faction_missing_control"}
	var fake_ward_cache: Dictionary = {"kind": "cache", "id": "cache_control_ward_gate", "display_name": "Control", "zone_id": "zone_starter_plains", "item_id": "res_iron_grit", "loot_table_id": "loot_cache_emberreach", "min_hazard_ward": 0.10}
	var fake_post := MailPostDataScript.new()
	fake_post.id = "mail_post_control_unreachable"
	fake_post.delivery_id = "control_delivery"
	fake_post.subject = "control"
	fake_post.letter = "control"
	fake_post.requires_quest = "quest_missing_control"
	var fake_parcel: Array[Dictionary] = [{"item_id": "item_missing_control", "quantity": 1}]
	fake_post.parcel = fake_parcel
	var fake_event = EventDataScript.new()
	fake_event.id = "control_missing_prefix"
	var fake_zones: Array[String] = ["zone_nowhere"]
	fake_event.affected_zones = fake_zones
	var side_ctl: Array = []
	side_ctl.append_array(_cache_row_problems([fake_cache], items, zones, factions))
	side_ctl.append_array(_cache_row_problems([fake_ward_cache], items, zones, factions))
	side_ctl.append_array(_mail_delivery_problems([fake_post], items, qids))
	side_ctl.append_array(_event_problems([fake_event], items, zones))
	_check(not side_ctl.is_empty(), "NEGATIVE side content: dangling cache, mail delivery and inert event are refused", str(side_ctl))
	var ward_ctl: Array = _cache_row_problems([fake_ward_cache], items, zones, factions)
	_check(not ward_ctl.is_empty() and str(ward_ctl).contains("min_hazard_ward"), "NEGATIVE cache ward gate: a threshold without a hazard seal is refused", str(ward_ctl))
	var fake_gw = GatewayDataScript.new()
	fake_gw.id = "gateway_control_unreachable"
	fake_gw.source_zone_id = "zone_nowhere"
	fake_gw.destination_zone_id = "zone_nowhere"
	var gctl := _gateway_problems([fake_gw], zones, factions, items, qids)
	_check(not gctl.is_empty(), "NEGATIVE gateway: an unknown source/destination zone is refused", str(gctl))

	# --- E. titles
	var titles: Array = []
	for t in ds.get_all_titles():
		if t != null:
			titles.append(t)
	var tctx := _title_context(ds)
	_check(titles.size() >= 20, "titles load", str(titles.size()))
	var tmisses := _title_problems(titles, tctx)
	_check(tmisses.is_empty(), "every title id is bare, every reference resolves and every title reaches a grant door", str(tmisses))
	var fake_title = TitleDataScript.new()
	fake_title.id = "title_control_unreachable"
	fake_title.unlock_method = TitleDataScript.UnlockMethod.ACHIEVEMENT
	var bad_ctx: Dictionary = tctx.duplicate()
	bad_ctx["references"] = (tctx["references"] as Array).duplicate()
	bad_ctx["references"].append("title_missing_control")
	var ctl_titles: Array = titles.duplicate()
	ctl_titles.append(fake_title)
	var tctl := _title_problems(ctl_titles, bad_ctx)
	_check(not tctl.is_empty(), "NEGATIVE title: a prefixed id and a dangling reference are refused", str(tctl))
	var fake_rank = TitleDataScript.new()
	fake_rank.id = "title_control_rank_unreachable"
	fake_rank.unlock_method = TitleDataScript.UnlockMethod.FACTION_RANK
	fake_rank.unlock_faction = "faction_nowhere"
	fake_rank.unlock_rank = 1
	var rank_titles: Array = titles.duplicate()
	rank_titles.append(fake_rank)
	var trctl := _title_problems(rank_titles, tctx)
	_check(not trctl.is_empty(), "NEGATIVE title: a FACTION_RANK title with a missing faction is refused", str(trctl))
	fake_rank.unlock_faction = "faction_human"
	fake_rank.unlock_rank = 0
	var trctl0 := _title_problems(rank_titles, tctx)
	_check(not trctl0.is_empty(), "NEGATIVE title: a FACTION_RANK title with rank 0 is refused", str(trctl0))

	# --- E2. readables: every lore source reaches a readable door -------------
	var lore_sources: Array = ds.get_all_lore_sources() if ds.has_method("get_all_lore_sources") else []
	var landmarks := _collect_landmarks(ds)
	var worlds := _collect_worlds()
	var bl = load("res://entities/biome_landmark.gd")
	_check(lore_sources.size() >= 14, "lore sources load", str(lore_sources.size()))
	var lmisses := _lore_problems(lore_sources, zones, landmarks, bl, worlds)
	_check(lmisses.is_empty(), "every lore source reaches a readable door at its zone, landmark point, band anchor or world anchor", str(lmisses))
	var ring = landmarks.get("landmark_home_ring", null)
	_check(ring != null and ring.has_anchors() and (ring.anchor_points as Array).size() == 3,
		"Home Ring carries its three named anchor points (saddle, pass, high shoulder)", str(ring.anchor_points if ring != null else []))
	var deep = landmarks.get("landmark_deep_root", null)
	var uw = worlds.get("underworld", null)
	_check(deep != null and uw != null and uw.has_landmark_anchor()
			and str(uw.landmark_anchor_id) == "root_camp" and not deep.has_position(),
		"Deep Root is seated by the underworld's own root_camp world anchor")
	var named_landmarks := ["landmark_haven_shore", "landmark_gloamwood_meadow", "landmark_gull_island", "landmark_high_tarn", "landmark_sundered_strait", "landmark_novo_concord", "landmark_nexus_central", "landmark_home_ring", "landmark_deep_root"]
	var no_builder: Array = []
	for nid in named_landmarks:
		if bl == null or str(bl.kind_for_landmark(str(nid))) == "":
			no_builder.append(str(nid))
	_check(no_builder.is_empty(), "the nine named landmarks (seven placed, Home Ring band anchors, Deep Root world anchor) each have a world structure builder", str(no_builder))
	_check(bl != null and str(bl.kind_for_landmark("landmark_home_ring__home_ring_saddle")) == "home_ring",
		"a Home Ring anchor key resolves to the home_ring structure kind")
	var globe_src := FileAccess.get_file_as_string("res://scenes/worlds/globe_world.gd")
	_check(globe_src.contains("_spawn_landmark_lore_prop") and globe_src.contains("src.landmark_id") and globe_src.contains("landmark_anchor_id"),
		"the globe's readable door seats a landmark lore source at its landmark point or band anchor")
	var globe_uw_src := FileAccess.get_file_as_string("res://scenes/worlds/globe_underworld.gd")
	_check(globe_uw_src.contains("_build_camp_landmark") and globe_uw_src.contains("landmark_anchor") and globe_uw_src.contains("_spawn_camp_landmark_lore"),
		"the underworld globe builds the Deep Root at the world anchor and seats its readable there")
	var fake_lore = LoreSourceDataScript.new()
	fake_lore.id = "lore_control_unreachable"
	fake_lore.zone_id = "zone_nowhere"
	fake_lore.landmark_id = "landmark_nowhere"
	fake_lore.display_name = "Control"
	fake_lore.kind = "note"
	fake_lore.body = "Control text."
	var lctl := _lore_problems([fake_lore], zones, landmarks, bl, worlds)
	_check(not lctl.is_empty(), "NEGATIVE lore: an unknown zone and landmark are refused", str(lctl))
	var wrong_kind = LoreSourceDataScript.new()
	wrong_kind.id = "lore_control_band_without_anchor"
	wrong_kind.zone_id = "zone_gull_island"
	wrong_kind.landmark_id = "landmark_home_ring"
	wrong_kind.display_name = "Control"
	wrong_kind.kind = "note"
	wrong_kind.body = "Control text."
	var lctl2 := _lore_problems([wrong_kind], zones, landmarks, bl, worlds)
	_check(not lctl2.is_empty() and str(lctl2).contains("is a band, not a point"),
		"NEGATIVE lore: a band landmark readable with no anchor point is refused", str(lctl2))
	var bad_anchor = LoreSourceDataScript.new()
	bad_anchor.id = "lore_control_unknown_band_anchor"
	bad_anchor.zone_id = "zone_dark_highlands"
	bad_anchor.landmark_id = "landmark_home_ring"
	bad_anchor.landmark_anchor_id = "home_ring_nowhere"
	bad_anchor.display_name = "Control"
	bad_anchor.kind = "note"
	bad_anchor.body = "Control text."
	var lctl_bad_anchor := _lore_problems([bad_anchor], zones, landmarks, bl, worlds)
	_check(not lctl_bad_anchor.is_empty() and str(lctl_bad_anchor).contains("has no anchor") and str(lctl_bad_anchor).contains("home_ring_nowhere"),
		"NEGATIVE lore: a band readable naming an unknown anchor is refused", str(lctl_bad_anchor))
	var point_anchor = LoreSourceDataScript.new()
	point_anchor.id = "lore_control_point_with_anchor"
	point_anchor.zone_id = "zone_village_center"
	point_anchor.landmark_id = "landmark_haven_shore"
	point_anchor.landmark_anchor_id = "home_ring_saddle"
	point_anchor.display_name = "Control"
	point_anchor.kind = "note"
	point_anchor.body = "Control text."
	var lctl_point_anchor := _lore_problems([point_anchor], zones, landmarks, bl, worlds)
	_check(not lctl_point_anchor.is_empty() and str(lctl_point_anchor).contains("takes no anchor id"),
		"NEGATIVE lore: a point landmark readable with a band anchor id is refused", str(lctl_point_anchor))
	var world_level = LoreSourceDataScript.new()
	world_level.id = "lore_control_world_level"
	world_level.zone_id = "zone_deep_root_camp"
	world_level.landmark_id = "landmark_deep_root"
	world_level.display_name = "Control"
	world_level.kind = "note"
	world_level.body = "Control text."
	var lctl3 := _lore_problems([world_level], zones, landmarks, bl, worlds)
	_check(not lctl3.is_empty() and str(lctl3).contains("must name world anchor") and str(lctl3).contains("root_camp"),
		"NEGATIVE lore: the world-level Deep Root readable must name the world anchor", str(lctl3))

	_completed = true
	_check(_check_count >= 20, "the gate ran enough checks", str(_check_count))
