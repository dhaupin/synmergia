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
##                starter-kit / event / dialogue reward, a gate or gateway key,
##                or a sigil sink row. The six ward tablets that rode no door
##                were wired to the Haven jeweler's bench (vendor_haven_jewelry)
##                in this round; the sweep now pins them.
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

const ITEM_DIRS := ["items", "weapons", "armors", "accessories", "consumables", "resources", "furnishings"]
## Code-owned title grants that no data record points at (the leaf manifest
## names the reader of each): guild_founder = GuildService.create_guild,
## veteran = TitleService._grant_level_titles at unlock_level 50.
const CODE_GRANTED_TITLES := ["guild_founder", "veteran"]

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
	return {"achievements": ach_map, "mysteries": mystery_map, "quests": quest_map,
		"sinks": sink_map, "dialogues": dialogue_map, "references": refs}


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

	_completed = true
	_check(_check_count >= 20, "the gate ran enough checks", str(_check_count))
