## Receipt: Round 25 faction reputation consequences (T160 world lane).
##
## Proves with the real DataService, FactionManager, QuestService,
## DialogService, VendorService, NoticeBoardLaw/UI and InventoryService:
##   * every faction record has a named rank ladder, every threshold resolves
##     to the named rank, and the Factions pane's next-rank arithmetic is right;
##   * every rank-locked quartermaster ware refuses below its rank and sells at
##     it; a one-time ware is claimed once per player; a repeatable ware stays
##     buyable; the top-rank discount applies ONLY at that rank and ONLY at
##     that faction's quartermaster stores;
##   * both gated chains refuse below the required rank in the real giver
##     dialogue (in-voice line), appear greyed on the notice board with the
##     reason, and accept after promotion;
##   * every reputation source is one-time or rate limited as declared, takes
##     its real item, adds standing, and refuses a repeat by cadence;
##   * each faction's quartermaster and giver dialogue and its tied lore source
##     state the faction's own reason to exist.
##
## Run: godot --headless --path . --script res://tests/test_world_factions.gd
extends SceneTree

const QuestData = preload("res://core/schemas/quest_data.gd")
const DialogueData = preload("res://core/schemas/dialogue_data.gd")
const NoticeBoardLaw = preload("res://core/world/notice_board_law.gd")
const NoticeBoardUI = preload("res://ui/components/notice_board_ui.gd")
const InventoryComponent = preload("res://core/components/inventory_component.gd")

const PLAYER := "r25_factions_probe"
const NOW := 1800000000
const DAY := 86400

## The two gated chains: one per faction where it fits (Human, Akkan).
const GATED := [
	{
		"key": "human", "faction": "faction_human", "rank": 1, "rank_name": "Trusted",
		"giver": "npc_haven_hull_keeper", "tree": "haven_hull_keeper_talk",
		"zone": "zone_village_center", "quartermaster": "npc_haven_quartermaster",
		"root_text": "What sworn work has the Alliance for me?",
		"quests": ["quest_haven_alliance_ore", "quest_haven_alliance_banker", "quest_haven_alliance_oath"],
	},
	{
		"key": "akkan", "faction": "faction_akkan", "rank": 1, "rank_name": "Cairn-Sworn",
		"giver": "npc_highlands_gateward", "tree": "highlands_gateward_talk",
		"zone": "zone_dark_highlands", "quartermaster": "npc_highlands_quartermaster",
		"root_text": "What sworn work has the Horde for me?",
		"quests": ["quest_akkan_ash_oath_count", "quest_akkan_ash_oath_forge", "quest_akkan_ash_oath_quartermaster"],
	},
]

const QUARTERMASTERS := {
	"faction_human": {"offering": "vendor_quartermaster_human", "npc": "npc_haven_quartermaster", "tree": "human_quartermaster_talk", "lore": "lore_haven_hull_notice"},
	"faction_akkan": {"offering": "vendor_quartermaster_akkan", "npc": "npc_highlands_quartermaster", "tree": "akkan_quartermaster_talk", "lore": "lore_dark_highlands_gate_plaque"},
	"faction_synthetic": {"offering": "vendor_quartermaster_synthetic", "npc": "npc_nexus_quartermaster", "tree": "synthetic_quartermaster_talk", "lore": "lore_nexus_central_pillar"},
	"faction_neutral": {"offering": "vendor_quartermaster_neutral", "npc": "npc_gloamwood_quartermaster", "tree": "neutral_quartermaster_talk", "lore": "lore_gloamwood_woodcutter_log"},
}

## Round 26 rival ring and rank-2 doors, one place per faction.
const RIVAL_PAIRS := {
	"faction_human": {"rival": "faction_akkan", "faction_name": "Human Alliance", "rival_name": "Akkan Horde"},
	"faction_akkan": {"rival": "faction_human", "faction_name": "Akkan Horde", "rival_name": "Human Alliance"},
	"faction_synthetic": {"rival": "faction_neutral", "faction_name": "Synthetic Collective", "rival_name": "Neutral"},
	"faction_neutral": {"rival": "faction_synthetic", "faction_name": "Neutral", "rival_name": "Synthetic Collective"},
}
## Round 16: one title per earned rank (rank 1, 2, 3) per faction.
const RANK_TITLES := {
	"faction_human": ["alliance_trusted", "alliance_honoured", "alliance_allied"],
	"faction_akkan": ["horde_cairn_sworn", "horde_gate_warden", "horde_hearth_bound"],
	"faction_synthetic": ["nexus_acknowledged", "nexus_linked", "nexus_kin"],
	"faction_neutral": ["road_wayfarer", "road_road_kept", "road_freewalker"],
}
const DOORS := [
	{"faction": "faction_human", "id": "gate_human_archive", "rank_name": "Honoured", "below_name": "Trusted",
		"source": "zone_village_center", "dest": "zone_nexus_central"},
	{"faction": "faction_akkan", "id": "gate_akkan_pale_cairn", "rank_name": "Gate-Warden", "below_name": "Cairn-Sworn",
		"source": "zone_dark_highlands", "dest": "zone_biome_tundra_cairn"},
	{"faction": "faction_synthetic", "id": "gate_synthetic_frostpine_relay", "rank_name": "Linked", "below_name": "Acknowledged",
		"source": "zone_nexus_central", "dest": "zone_biome_taiga_stela"},
	{"faction": "faction_neutral", "id": "gate_neutral_free_totem", "rank_name": "Road-Kept", "below_name": "Wayfarer",
		"source": "zone_forest_meadow", "dest": "zone_biome_savanna_totem"},
]

var _pass: int = 0
var _fail: int = 0
var _body = null
var _comp = null
var _board_ui = null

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

func _frames(n: int = 1) -> void:
	for i in range(n):
		await process_frame

func _reset_limit() -> void:
	var qos = root.get_node_or_null("QoSService")
	if qos != null and "_rate_limit_buckets" in qos:
		qos._rate_limit_buckets.erase(PLAYER)
	var gate = root.get_node_or_null("GateService")
	if gate != null and gate.has_method("reset"):
		gate.reset(PLAYER, "qos", "dialogue")

func _reset_player_limits(pid: String) -> void:
	var qos = root.get_node_or_null("QoSService")
	if qos != null and "_rate_limit_buckets" in qos:
		qos._rate_limit_buckets.erase(pid)
	var gate = root.get_node_or_null("GateService")
	if gate != null and gate.has_method("reset"):
		gate.reset(pid)

func _count_item(id: String) -> int:
	return int(_comp.count_item(id)) if _comp != null else 0

func _find_entry(catalog: Array, item_id: String) -> Dictionary:
	for e in catalog:
		if e is Dictionary:
			var it = e.get("item")
			if it != null and str(it.id) == item_id:
				return e
	return {}

func _visible_choice_texts(dlg) -> Array:
	var node: Dictionary = dlg._present_current_node()
	var out: Array = []
	for c in node.get("choices", []):
		if c is Dictionary:
			out.append(str(c.get("text", "")))
	return out

func _choose_visible(dlg, text_part: String) -> bool:
	var node: Dictionary = dlg._present_current_node()
	var choices: Array = node.get("choices", [])
	for i in range(choices.size()):
		if choices[i] is Dictionary and str(choices[i].get("text", "")).contains(text_part):
			dlg.select_choice(i)
			return true
	return false

func _choose_action(dlg, action_type: int, quest_id: String = "", source_id: String = "") -> bool:
	var raw: Array = dlg._visible_choices(int(dlg._current_node))
	for i in range(raw.size()):
		var c: Dictionary = raw[i]
		if int(c.get("action_type", 0)) != action_type:
			continue
		var ad: Dictionary = c.get("action_data", {})
		if quest_id != "" and str(ad.get("quest_id", "")) != quest_id:
			continue
		if source_id != "" and str(ad.get("source_id", "")) != source_id:
			continue
		dlg.select_choice(i)
		return true
	return false

func _run() -> void:
	await _frames(2)
	var ds = root.get_node_or_null("DataService")
	var qs = root.get_node_or_null("QuestService")
	var dlg = root.get_node_or_null("DialogService")
	var fsvc = root.get_node_or_null("FactionManager")
	var inv_svc = root.get_node_or_null("InventoryService")
	var pm = root.get_node_or_null("PlayerManager")
	if ds == null or qs == null or dlg == null or fsvc == null or inv_svc == null or pm == null:
		_bad("required autoloads present")
		_finish()
		return
	_ok("required services present")

	# Clean probe state, then mount a real local player + bag.
	qs._player_quests.erase(PLAYER)
	if qs.has_method("_persist_player_quests"):
		qs._persist_player_quests(PLAYER)
	fsvc._player_reputations.erase(PLAYER)
	fsvc._source_states.erase(PLAYER)
	fsvc._persist_source_states(PLAYER)
	# FactionManager names its store (T0G0F9-SYN-GKV0M), so this cleanup has to
	# clear the SAME book the service reads -- an unnamed erase would be a no-op.
	var store = load("res://adapters/persistence/dict_store.gd").new("factions")
	store.erase("faction:rep:" + PLAYER)
	store.erase("vendor:once:" + PLAYER)
	var vendor = load("res://core/services/vendor_service.gd").singleton()
	vendor._once_claimed.erase(PLAYER)
	vendor._persist_once(PLAYER)

	_comp = InventoryComponent.new()
	_comp.name = "InventoryComponent"
	_comp.set_owner_id(PLAYER)
	var es = root.get_node_or_null("EntityService")
	var entity_script = load("res://core/entities/entity.gd")
	_body = entity_script.new()
	_body.entity_id = PLAYER
	_body.display_name = "Factions Probe"
	_body.entity_type = entity_script.EntityType.PLAYER
	_body.level = 10
	_body.name = "FactionsProbeBody"
	_body.add_child(_comp)
	root.add_child(_body)
	await _frames(1)
	if es != null and es.has_method("register_entity"):
		es.register_entity(_body, null, PLAYER)
	pm.set_local_player(_body)
	inv_svc.register_inventory(PLAYER, _comp)
	_comp.add_gold(100000)
	_ok("probe player and inventory mounted")

	# --- A. RANK THRESHOLDS RESOLVE FOR EVERY FACTION ------------------------
	var faction_ids: Array = ["faction_human", "faction_akkan", "faction_synthetic", "faction_neutral"]
	var rank_bad: Array = []
	for fid in faction_ids:
		var fres = ds.get_faction(fid)
		if fres == null:
			rank_bad.append("%s missing" % fid)
			continue
		var rs: Array = fres.sorted_ranks()
		if rs.size() < 3:
			rank_bad.append("%s has %d ranks" % [fid, rs.size()])
			continue
		if int(rs[0].get("threshold", -1)) != 0:
			rank_bad.append("%s first threshold is not 0" % fid)
		var seen_names := {}
		for i in range(rs.size()):
			var nm := str(rs[i].get("name", ""))
			var th := int(rs[i].get("threshold", 0))
			if nm == "" or th < 0:
				rank_bad.append("%s bad rung %d" % [fid, i])
			if seen_names.has(nm):
				rank_bad.append("%s duplicate rank name %s" % [fid, nm])
			seen_names[nm] = true
			if i > 0 and th <= int(rs[i - 1].get("threshold", 0)):
				rank_bad.append("%s thresholds not ascending" % fid)
			if str(fres.rank_for(th)) != nm:
				rank_bad.append("%s at threshold %d gave %s not %s" % [fid, th, str(fres.rank_for(th)), nm])
			if int(fres.rank_index_for(th)) != i:
				rank_bad.append("%s rank index at %d wrong" % [fid, th])
			if i > 0:
				if str(fres.rank_for(th - 1)) != str(rs[i - 1].get("name", "")):
					rank_bad.append("%s at %d did not stay on %s" % [fid, th - 1, str(rs[i - 1].get("name", ""))])
				var prog: Dictionary = fres.rank_progress(th - 1)
				if str(prog.get("next_name", "")) != nm or int(prog.get("remaining", -1)) != 1:
					rank_bad.append("%s progress one short of %s wrong: %s" % [fid, nm, str(prog)])
		var top: Dictionary = fres.rank_progress(int(rs[rs.size() - 1].get("threshold", 0)))
		if not bool(top.get("is_top", false)):
			rank_bad.append("%s top threshold did not resolve as top" % fid)
		if float(fres.shop_discount) <= 0.0:
			rank_bad.append("%s has no top-rank discount authored" % fid)
	_check(rank_bad.is_empty(), "rank tables resolve every faction at every threshold", "; ".join(rank_bad))
	var expected := {
		"faction_human": ["Neutral", "Trusted", "Honoured", "Allied"],
		"faction_akkan": ["Neutral", "Cairn-Sworn", "Gate-Warden", "Hearth-Bound"],
		"faction_synthetic": ["Neutral", "Acknowledged", "Linked", "Kin"],
		"faction_neutral": ["Neutral", "Wayfarer", "Road-Kept", "Freewalker"],
	}
	for fid in faction_ids:
		var fres = ds.get_faction(fid)
		var names: Array = []
		for r in fres.sorted_ranks():
			names.append(str(r.get("name", "")))
		_check(names == expected[fid], "%s rank ladder is the authored names" % fid, str(names))

	# --- B. QUARTERMASTER RANK GATES, ONE-TIME WARES, DISCOUNT ---------------
	# 1. Every offering spans rank rungs 1, 2 and 3, with one-time and repeatable wares.
	var shelf_bad: Array = []
	for fid in faction_ids:
		var cfg: Dictionary = QUARTERMASTERS[fid]
		var offering = load("res://data/npc_offerings/%s.tres" % str(cfg["offering"]))
		if offering == null:
			shelf_bad.append("%s offering missing" % fid)
			continue
		if str(offering.faction_id) != fid:
			shelf_bad.append("%s offering faction_id %s" % [fid, str(offering.faction_id)])
		var ranks_hit := {}
		var has_once := false
		var has_repeat := false
		for entry: Dictionary in offering.catalog_items:
			var mr := int(entry.get("min_rank", 0))
			ranks_hit[mr] = true
			if bool(entry.get("one_time", false)):
				has_once = true
			else:
				has_repeat = true
		for rung in [1, 2, 3]:
			if not ranks_hit.has(rung):
				shelf_bad.append("%s no ware unlocks at rank rung %d" % [fid, rung])
		if not has_once:
			shelf_bad.append("%s has no one-time ware" % fid)
		if not has_repeat:
			shelf_bad.append("%s has no repeatable ware" % fid)
	_check(shelf_bad.is_empty(), "every quartermaster unlocks wares at ranks 1-3 and declares one-time and repeatable offers", "; ".join(shelf_bad))

	# 2. Below-rank purchase is refused for EVERY faction's rank-locked wares.
	var gate_bad: Array = []
	for fid in faction_ids:
		var cfg: Dictionary = QUARTERMASTERS[fid]
		var offering = load("res://data/npc_offerings/%s.tres" % str(cfg["offering"]))
		var npc = load("res://data/npc/%s.tres" % str(cfg["npc"]))
		fsvc.set_reputation(PLAYER, fid, 0)
		var catalog: Array = vendor.get_catalog(offering, npc, PLAYER)
		for entry: Dictionary in catalog:
			if int(entry.get("min_rank", 0)) <= 0:
				continue
			var item = entry.get("item")
			if not bool(entry.get("rank_locked", false)) or not bool(entry.get("locked", false)):
				gate_bad.append("%s %s not marked rank_locked at rank 0" % [fid, str(item.id)])
				continue
			if str(entry.get("refusal", "")) == "":
				gate_bad.append("%s %s has no refusal text" % [fid, str(item.id)])
			var before := _count_item(str(item.id))
			var res: Dictionary = vendor.buy_item(PLAYER, offering, npc, str(item.id), 1)
			if bool(res.get("success", true)) or _count_item(str(item.id)) != before:
				gate_bad.append("%s sold %s below its rank" % [fid, str(item.id)])
			if not str(res.get("message", "")).contains("Requires "):
				gate_bad.append("%s refusal did not name the rank: %s" % [fid, str(res.get("message", ""))])
	_check(gate_bad.is_empty(), "no player can buy a rank-locked ware below its rank (all four factions)", "; ".join(gate_bad))

	# 3. Human receipt: buy at the rank, one-time lock, repeatable stays open.
	var human_off = load("res://data/npc_offerings/vendor_quartermaster_human.tres")
	var human_npc = load("res://data/npc/npc_haven_quartermaster.tres")
	fsvc.set_reputation(PLAYER, "faction_human", 0)
	var cat0: Array = vendor.get_catalog(human_off, human_npc, PLAYER)
	var epic0 := _find_entry(cat0, "item_skill_book_human_battle_cry_epic")
	_check(int(epic0.get("min_rank", -1)) == 1 and str(epic0.get("rank_name", "")) == "Trusted"
		and bool(epic0.get("one_time", false)) and str(epic0.get("offer_mode", "")) == "one_time",
		"Human rank-locked skill book is Trusted, one-time", str(epic0.keys()))
	_check(str(epic0.get("refusal", "")) == "Requires Human Alliance rank Trusted (you are Neutral)"
		and int(epic0.get("price", 0)) == 300 and str(epic0.get("discount_reason", "")) == "",
		"below Trusted the book is refused at 300 gold with no discount", str(epic0.get("refusal", "")))
	var gold0: int = _comp.get_gold()
	var r_below: Dictionary = vendor.buy_item(PLAYER, human_off, human_npc, "item_skill_book_human_battle_cry_epic", 1)
	_check(not bool(r_below.get("success", true)) and _comp.get_gold() == gold0
		and _count_item("item_skill_book_human_battle_cry_epic") == 0,
		"below Trusted the till refuses and moves no gold or item", str(r_below.get("message", "")))
	fsvc.set_reputation(PLAYER, "faction_human", 100)
	var cat1: Array = vendor.get_catalog(human_off, human_npc, PLAYER)
	var epic1 := _find_entry(cat1, "item_skill_book_human_battle_cry_epic")
	_check(not bool(epic1.get("rank_locked", true)) and int(epic1.get("price", 0)) == 300
		and str(epic1.get("discount_reason", "")) == "",
		"at Trusted (not top) the one-time book opens at 300 gold with no discount", str(epic1.get("price", "")))
	var r_ok: Dictionary = vendor.buy_item(PLAYER, human_off, human_npc, "item_skill_book_human_battle_cry_epic", 1)
	_check(bool(r_ok.get("success", false)) and _comp.get_gold() == gold0 - 300
		and _count_item("item_skill_book_human_battle_cry_epic") == 1,
		"at Trusted the one-time book sells once for 300 gold", str(r_ok.get("message", "")))
	var gold1: int = _comp.get_gold()
	var r_once: Dictionary = vendor.buy_item(PLAYER, human_off, human_npc, "item_skill_book_human_battle_cry_epic", 1)
	_check(not bool(r_once.get("success", true)) and _comp.get_gold() == gold1
		and _count_item("item_skill_book_human_battle_cry_epic") == 1
		and str(r_once.get("message", "")).contains("already been claimed"),
		"the one-time book refuses a second buy and shows the claimed state", str(r_once.get("message", "")))
	var cat1b: Array = vendor.get_catalog(human_off, human_npc, PLAYER)
	var epic1b := _find_entry(cat1b, "item_skill_book_human_battle_cry_epic")
	_check(bool(epic1b.get("purchased", false)) and bool(epic1b.get("locked", false)),
		"the shelf marks the claimed one-time book as purchased and locked")
	var r_pot1: Dictionary = vendor.buy_item(PLAYER, human_off, human_npc, "potion_health_medium", 1)
	var r_pot2: Dictionary = vendor.buy_item(PLAYER, human_off, human_npc, "potion_health_medium", 1)
	_check(bool(r_pot1.get("success", false)) and bool(r_pot2.get("success", false))
		and _comp.get_gold() == gold1 - 48 - 48,
		"the repeatable Health Potion can be bought twice at 48 gold each", str(r_pot2.get("message", "")))

	# 4. Top-rank discount: only at top rank, only at that faction's stores.
	fsvc.set_reputation(PLAYER, "faction_human", 250)
	var cat2: Array = vendor.get_catalog(human_off, human_npc, PLAYER)
	var pot2 := _find_entry(cat2, "potion_health_medium")
	var leg2 := _find_entry(cat2, "item_skill_book_human_battle_cry_legendary")
	_check(int(pot2.get("price", 0)) == 48 and int(leg2.get("price", 0)) == 400
		and str(pot2.get("discount_reason", "")) == "" and str(leg2.get("discount_reason", "")) == "",
		"at Honoured the top-rank discount is not applied", "pot=%s leg=%s" % [str(pot2.get("price", "")), str(leg2.get("price", ""))])
	fsvc.set_reputation(PLAYER, "faction_human", 500)
	var cat3: Array = vendor.get_catalog(human_off, human_npc, PLAYER)
	var pot3 := _find_entry(cat3, "potion_health_medium")
	var leg3 := _find_entry(cat3, "item_skill_book_human_battle_cry_legendary")
	_check(int(pot3.get("price", 0)) == 45 and int(leg3.get("price", 0)) == 380
		and str(pot3.get("discount_reason", "")) == "Allied rank: 5% quartermaster discount",
		"at Allied the 5% top-rank discount gives 45 and 380 gold and names its reason",
		"pot=%s leg=%s reason=%s" % [str(pot3.get("price", "")), str(leg3.get("price", "")), str(pot3.get("discount_reason", ""))])
	var gold2: int = _comp.get_gold()
	var r_disc: Dictionary = vendor.buy_item(PLAYER, human_off, human_npc, "potion_health_medium", 1)
	_check(bool(r_disc.get("success", false)) and _comp.get_gold() == gold2 - 45,
		"at Allied the till charges the discounted 45 gold", "gold %d -> %d" % [gold2, _comp.get_gold()])
	# The Akkan stores do NOT discount a Human Allied buyer.
	var akk_off = load("res://data/npc_offerings/vendor_quartermaster_akkan.tres")
	var akk_npc = load("res://data/npc/npc_highlands_quartermaster.tres")
	var akk_cat: Array = vendor.get_catalog(akk_off, akk_npc, PLAYER)
	var akk_pot := _find_entry(akk_cat, "potion_health_small")
	_check(int(akk_pot.get("price", 0)) == 20 and str(akk_pot.get("discount_reason", "")) == "",
		"another faction's quartermaster gives no discount from Human Allied standing", str(akk_pot.get("price", "")))
	# An ordinary vendor never carries the quartermaster discount.
	var ord_off = load("res://data/npc_offerings/vendor_haven_jewelry.tres")
	var ord_npc = load("res://data/npc/npc_jeweler_haven.tres")
	var ord_cat: Array = vendor.get_catalog(ord_off, ord_npc, PLAYER)
	var ord_any := {}
	for oe in ord_cat:
		if oe is Dictionary and str(oe.get("discount_reason", "")) != "":
			ord_any = oe
	_check(ord_any.is_empty(), "ordinary vendors carry no rank discount")
	# Neutral faction top rank uses its smaller 3% authored discount.
	fsvc.set_reputation(PLAYER, "faction_neutral", 500)
	var neu_off = load("res://data/npc_offerings/vendor_quartermaster_neutral.tres")
	var neu_npc = load("res://data/npc/npc_gloamwood_quartermaster.tres")
	var neu_cat: Array = vendor.get_catalog(neu_off, neu_npc, PLAYER)
	var neu_ring := _find_entry(neu_cat, "acc_ring_first_light")
	_check(int(neu_ring.get("price", 0)) == 58
		and str(neu_ring.get("discount_reason", "")) == "Freewalker rank: 3% quartermaster discount",
		"Neutral Freewalker gets its smaller authored 3% discount (60 -> 58)",
		"price=%s reason=%s" % [str(neu_ring.get("price", "")), str(neu_ring.get("discount_reason", ""))])

	# --- C. GATED QUEST CHAINS: DIALOGUE REFUSAL, BOARD GREYING, ACCEPT ------
	for chain in GATED:
		await _check_gated_chain(ds, qs, dlg, fsvc, chain)

	# --- D. REPUTATION SOURCES BEYOND QUESTS ---------------------------------
	var all_sources: Array = fsvc.get_all_reputation_sources()
	_check(all_sources.size() == 8, "eight reputation sources are authored (got %d)" % all_sources.size())
	var src_bad: Array = []
	for src in all_sources:
		var sid := str(src.id)
		if not src.is_valid():
			src_bad.append("%s invalid" % sid)
			continue
		if ds.get_faction(str(src.faction_id)) == null:
			src_bad.append("%s bad faction" % sid)
		if ds.get_npc(str(src.npc_id)) == null:
			src_bad.append("%s bad npc" % sid)
		if ds.get_item(str(src.item_id)) == null:
			src_bad.append("%s bad item" % sid)
		if bool(src.once):
			if float(src.cooldown_hours) > 0.0:
				src_bad.append("%s once with cooldown" % sid)
		elif float(src.cooldown_hours) <= 0.0:
			src_bad.append("%s repeatable without cooldown" % sid)
		var declared_label := str(src.cadence_label())
		if declared_label == "":
			src_bad.append("%s no cadence label" % sid)
	_check(src_bad.is_empty(), "every reputation source has valid owner, real item, and one declared cadence", "; ".join(src_bad))
	var repeat_count := 0
	var once_count := 0
	for src in all_sources:
		if bool(src.once):
			once_count += 1
		else:
			repeat_count += 1
	_check(repeat_count == 4 and once_count == 4,
		"four repeatable hand-ins and four one-time deeds are declared", "repeat=%d once=%d" % [repeat_count, once_count])

	# One-time deed and repeatable hand-in behaviour for real.
	var deed_sid := "rep_human_ancient_coin_deed"
	var repeat_sid := "rep_haven_iron_offering"
	fsvc.set_reputation(PLAYER, "faction_human", 0)
	fsvc._source_states.erase(PLAYER)
	_comp.add_item(ds.get_item("item_ancient_coin"), 2)
	var deed1: Dictionary = fsvc.turn_in_reputation_source(PLAYER, deed_sid, NOW)
	_check(bool(deed1.get("success", false)) and fsvc.get_reputation(PLAYER, "faction_human") == 40
		and _count_item("item_ancient_coin") == 1,
		"one-time deed takes one ancient coin and adds 40 standing", str(deed1))
	var deed2: Dictionary = fsvc.turn_in_reputation_source(PLAYER, deed_sid, NOW + 400 * DAY)
	_check(not bool(deed2.get("success", true)) and fsvc.get_reputation(PLAYER, "faction_human") == 40
		and _count_item("item_ancient_coin") == 1 and str(deed2.get("message", "")).contains("already claimed"),
		"one-time deed refuses a repeat even far in the future and takes no item", str(deed2))
	_comp.add_item(ds.get_item("res_iron_ore"), 4)
	var rep1: Dictionary = fsvc.turn_in_reputation_source(PLAYER, repeat_sid, NOW)
	_check(bool(rep1.get("success", false)) and fsvc.get_reputation(PLAYER, "faction_human") == 55
		and _count_item("res_iron_ore") == 2,
		"repeatable hand-in takes two iron ore and adds 15 standing", str(rep1))
	var rep2: Dictionary = fsvc.turn_in_reputation_source(PLAYER, repeat_sid, NOW + 3600)
	_check(not bool(rep2.get("success", true)) and fsvc.get_reputation(PLAYER, "faction_human") == 55
		and _count_item("res_iron_ore") == 2 and str(rep2.get("message", "")).contains("another offering"),
		"repeatable hand-in refuses inside its declared 24 h cooldown", str(rep2))
	var rep3: Dictionary = fsvc.turn_in_reputation_source(PLAYER, repeat_sid, NOW + DAY + 1)
	_check(bool(rep3.get("success", false)) and fsvc.get_reputation(PLAYER, "faction_human") == 70
		and _count_item("res_iron_ore") == 0,
		"repeatable hand-in succeeds again after 24 h", str(rep3))

	# Every declared source completes once and then honours its declared cadence.
	var every_bad: Array = []
	for src in all_sources:
		var sid := str(src.id)
		var fid := str(src.faction_id)
		fsvc._source_states.erase(PLAYER)
		fsvc.set_reputation(PLAYER, fid, 0)
		var qty_needed: int = int(src.item_qty)
		_comp.add_item(ds.get_item(str(src.item_id)), qty_needed + 1)
		var before_count := _count_item(str(src.item_id))
		var first: Dictionary = fsvc.turn_in_reputation_source(PLAYER, sid, NOW)
		if not bool(first.get("success", false)):
			every_bad.append("%s first turn-in failed: %s" % [sid, str(first)])
			continue
		if fsvc.get_reputation(PLAYER, fid) != int(src.reputation):
			every_bad.append("%s added wrong standing" % sid)
		if _count_item(str(src.item_id)) != before_count - qty_needed:
			every_bad.append("%s took wrong item count" % sid)
		var second: Dictionary = fsvc.turn_in_reputation_source(PLAYER, sid, NOW + 60)
		if bool(second.get("success", true)):
			every_bad.append("%s allowed an early repeat" % sid)
		if fsvc.get_reputation(PLAYER, fid) != int(src.reputation):
			every_bad.append("%s early repeat changed standing" % sid)
		var later: int = NOW + int(float(src.cooldown_hours) * 3600.0) + 3600
		if bool(src.once):
			later = NOW + 400 * DAY
		if not bool(src.once):
			_comp.add_item(ds.get_item(str(src.item_id)), qty_needed)
		var third: Dictionary = fsvc.turn_in_reputation_source(PLAYER, sid, later)
		if bool(src.once):
			if bool(third.get("success", true)):
				every_bad.append("%s one-time allowed a later repeat" % sid)
		else:
			if not bool(third.get("success", false)):
				every_bad.append("%s repeatable refused after its cooldown: %s" % [sid, str(third)])
			elif fsvc.get_reputation(PLAYER, fid) != int(src.reputation) * 2:
				every_bad.append("%s repeat added wrong standing" % sid)
	_check(every_bad.is_empty(), "every reputation source completes once and then obeys its declared one-time or rate limit", "; ".join(every_bad))

	# Dialogue source choices appear only when the source is ready.
	fsvc._source_states.erase(PLAYER)
	fsvc.set_reputation(PLAYER, "faction_human", 0)
	var inv_iron_before := _count_item("res_iron_ore")
	var inv_coin_before := _count_item("item_ancient_coin")
	# clear bag of those items for a clean visibility read
	for i in range(_comp.get_total_slots()):
		var it = _comp.get_item(i)
		if it != null and str(it.id) in ["res_iron_ore", "item_ancient_coin"]:
			_comp.remove_item(i, -1)
	_reset_limit()
	_check(dlg.start_dialogue("npc_haven_quartermaster", "human_quartermaster_talk"), "quartermaster dialogue opens")
	_check(_choose_visible(dlg, "I have goods for the faction."), "quartermaster hand-in page opens")
	var texts_empty := _visible_choice_texts(dlg)
	_check(not str(texts_empty).contains("Hand in gathered goods") and not str(texts_empty).contains("Return the ancient coin"),
		"with no goods the hand-in and deed choices are hidden", str(texts_empty))
	dlg.end_dialogue()
	_comp.add_item(ds.get_item("res_iron_ore"), 2)
	_reset_limit()
	dlg.start_dialogue("npc_haven_quartermaster", "human_quartermaster_talk")
	_choose_visible(dlg, "I have goods for the faction.")
	var texts_iron := _visible_choice_texts(dlg)
	_check(str(texts_iron).contains("Hand in gathered goods") and not str(texts_iron).contains("Return the ancient coin"),
		"with iron ore the daily hand-in choice appears and the coin deed stays hidden", str(texts_iron))
	var turned: bool = _choose_action(dlg, DialogueData.DialogActionType.TURN_IN_REPUTATION, "", repeat_sid)
	_check(turned and fsvc.get_reputation(PLAYER, "faction_human") == 15,
		"the real dialogue action hands in the iron source and adds 15 standing")
	dlg.end_dialogue()
	_reset_limit()
	dlg.start_dialogue("npc_haven_quartermaster", "human_quartermaster_talk")
	_choose_visible(dlg, "I have goods for the faction.")
	var texts_after := _visible_choice_texts(dlg)
	_check(not str(texts_after).contains("Hand in gathered goods"),
		"after the hand-in the daily choice hides until its cooldown ends", str(texts_after))
	dlg.end_dialogue()
	_comp.add_item(ds.get_item("item_ancient_coin"), 1)
	_reset_limit()
	dlg.start_dialogue("npc_haven_quartermaster", "human_quartermaster_talk")
	_choose_visible(dlg, "I have goods for the faction.")
	var texts_coin := _visible_choice_texts(dlg)
	_check(str(texts_coin).contains("Return the ancient coin"), "with an ancient coin the one-time deed choice appears", str(texts_coin))
	dlg.end_dialogue()
	# clean up leftover items
	for i in range(_comp.get_total_slots()):
		var it2 = _comp.get_item(i)
		if it2 != null and str(it2.id) in ["res_iron_ore", "item_ancient_coin"]:
			_comp.remove_item(i, -1)

	# --- E. FACTION IDENTITY IN QUARTERMASTER AND GIVER DIALOGUE + LORE -------
	var identity_bad: Array = []
	for fid in faction_ids:
		var fres = ds.get_faction(fid)
		var purpose := str(fres.purpose).strip_edges()
		if purpose == "":
			identity_bad.append("%s has no purpose" % fid)
			continue
		var cfg: Dictionary = QUARTERMASTERS[fid]
		var qtree = dlg.get_dialogue(str(cfg["tree"]))
		if qtree == null:
			identity_bad.append("%s quartermaster tree missing" % fid)
		else:
			var qroot := str(qtree.get_node(0).get("text", ""))
			if not qroot.contains(purpose):
				identity_bad.append("%s quartermaster root does not state purpose" % fid)
		var lore = ds.get_lore_source(str(cfg["lore"])) if ds.has_method("get_lore_source") else null
		if lore == null:
			identity_bad.append("%s tied lore source missing" % fid)
		else:
			if str(lore.faction_id) != fid:
				identity_bad.append("%s lore faction_id %s" % [fid, str(lore.faction_id)])
			if not str(lore.body).contains(purpose):
				identity_bad.append("%s lore body does not state purpose" % fid)
		if ds.get_npc(str(cfg["npc"])) == null:
			identity_bad.append("%s quartermaster npc missing" % fid)
	for chain in GATED:
		var fres = ds.get_faction(str(chain["faction"]))
		var purpose := str(fres.purpose).strip_edges()
		var tree = dlg.get_dialogue(str(chain["tree"]))
		var found := false
		if tree != null:
			for ni in range(tree.nodes.size()):
				if str(tree.get_node(ni).get("text", "")).contains(purpose):
					found = true
					break
		if not found:
			identity_bad.append("%s giver tree does not state purpose" % str(chain["key"]))
	_check(identity_bad.is_empty(), "quartermaster and giver dialogue and tied lore all state the faction's purpose", "; ".join(identity_bad))

	# --- G. RIVAL STANDING: TABLE, RULE, FLOOR, TURN-IN, COPY ---------------
	var pair_bad: Array = []
	for fid in faction_ids:
		var fres = ds.get_faction(fid)
		var want_rival := str(RIVAL_PAIRS[fid]["rival"])
		if fres == null or str(fres.rival_faction_id) != want_rival:
			pair_bad.append("%s rival=%s want=%s" % [fid, str(fres.rival_faction_id) if fres != null else "null", want_rival])
			continue
		if absf(float(fres.rival_loss_fraction) - 0.5) > 0.0001:
			pair_bad.append("%s fraction=%s" % [fid, str(fres.rival_loss_fraction)])
		if int(fres.rival_floor) != 0:
			pair_bad.append("%s floor=%d" % [fid, int(fres.rival_floor)])
		var back = ds.get_faction(want_rival)
		if back == null or str(back.rival_faction_id) != fid:
			pair_bad.append("%s rival pair is not mutual" % fid)
	_check(pair_bad.is_empty(), "rival table is the reciprocal ring Human<->Akkan and Synthetic<->Neutral, half rounded down, floor 0", "; ".join(pair_bad))

	var rule_bad: Array = []
	fsvc.set_reputation(PLAYER, "faction_human", 100)
	fsvc.set_reputation(PLAYER, "faction_akkan", 40)
	fsvc.modify_reputation(PLAYER, "faction_human", 15)
	if fsvc.get_reputation(PLAYER, "faction_human") != 115 or fsvc.get_reputation(PLAYER, "faction_akkan") != 33:
		rule_bad.append("Human +15 gave %d/%d (want 115/33)" % [fsvc.get_reputation(PLAYER, "faction_human"), fsvc.get_reputation(PLAYER, "faction_akkan")])
	if fsvc.rival_loss("faction_human", 15) != 7:
		rule_bad.append("rival_loss(15)=%d want 7" % fsvc.rival_loss("faction_human", 15))
	fsvc.set_reputation(PLAYER, "faction_akkan", 5)
	fsvc.modify_reputation(PLAYER, "faction_human", 40)
	if fsvc.get_reputation(PLAYER, "faction_akkan") != 0:
		rule_bad.append("floor did not hold at 5-20: %d" % fsvc.get_reputation(PLAYER, "faction_akkan"))
	if fsvc.rival_loss("faction_human", 40) != 20:
		rule_bad.append("rival_loss(40)=%d want 20" % fsvc.rival_loss("faction_human", 40))
	fsvc.modify_reputation(PLAYER, "faction_human", 40)
	if fsvc.get_reputation(PLAYER, "faction_akkan") != 0:
		rule_bad.append("floor did not stay at 0: %d" % fsvc.get_reputation(PLAYER, "faction_akkan"))
	fsvc.set_reputation(PLAYER, "faction_akkan", 25)
	fsvc.modify_reputation(PLAYER, "faction_human", -10)
	if fsvc.get_reputation(PLAYER, "faction_akkan") != 25:
		rule_bad.append("a Human loss changed Akkan to %d" % fsvc.get_reputation(PLAYER, "faction_akkan"))
	fsvc.set_reputation(PLAYER, "faction_synthetic", 0)
	fsvc.set_reputation(PLAYER, "faction_neutral", 36)
	fsvc.modify_reputation(PLAYER, "faction_synthetic", 40)
	if fsvc.get_reputation(PLAYER, "faction_neutral") != 16:
		rule_bad.append("Synthetic +40 left Neutral %d (want 16)" % fsvc.get_reputation(PLAYER, "faction_neutral"))
	fsvc.set_reputation(PLAYER, "faction_neutral", 3)
	fsvc.modify_reputation(PLAYER, "faction_synthetic", 10)
	if fsvc.get_reputation(PLAYER, "faction_neutral") != 0:
		rule_bad.append("Synthetic +10 left Neutral %d (floor want 0)" % fsvc.get_reputation(PLAYER, "faction_neutral"))
	_check(rule_bad.is_empty(), "a gain lowers its rival by half rounded down and never past floor 0 (both rival pairs)", "; ".join(rule_bad))
	# The real turn-in path (the ledger quartermasters call) applies the same rule.
	fsvc._source_states.erase(PLAYER)
	fsvc.set_reputation(PLAYER, "faction_human", 0)
	fsvc.set_reputation(PLAYER, "faction_akkan", 40)
	_comp.add_item(ds.get_item("item_ancient_coin"), 1)
	var deed_rival: Dictionary = fsvc.turn_in_reputation_source(PLAYER, "rep_human_ancient_coin_deed", NOW)
	_check(bool(deed_rival.get("success", false)) and fsvc.get_reputation(PLAYER, "faction_human") == 40
		and fsvc.get_reputation(PLAYER, "faction_akkan") == 20
		and str(deed_rival.get("rival_faction_id", "")) == "faction_akkan"
		and int(deed_rival.get("rival_loss", -1)) == 20 and int(deed_rival.get("rival_after", -1)) == 20,
		"the real ancient-coin deed (+40 Human) lowers Akkan Horde by 20 to 20", str(deed_rival))
	# Pane words and quartermaster/giver copy state the same numbers.
	var copy_bad: Array = []
	for fid in faction_ids:
		var cfg: Dictionary = QUARTERMASTERS[fid]
		var line := str(fsvc.rival_line(fid, PLAYER))
		var rival_name := str(RIVAL_PAIRS[fid]["rival_name"])
		if not line.contains("Rival: %s" % rival_name) or not line.contains("half, rounded down, never below 0"):
			copy_bad.append("%s rival_line rule missing: %s" % [fid, line])
		if not line.contains("a 15-point hand-in lowers it by %d" % fsvc.rival_loss(fid, 15)) \
				or not line.contains("a 40-point deed by %d" % fsvc.rival_loss(fid, 40)):
			copy_bad.append("%s rival_line numbers wrong: %s" % [fid, line])
		var qtree = dlg.get_dialogue(str(cfg["tree"]))
		var handin_text := str(qtree.get_node(2).get("text", "")) if qtree != null else ""
		var h15: int = int(fsvc.rival_loss(fid, 15))
		var h40: int = int(fsvc.rival_loss(fid, 40))
		var has15 := handin_text.contains("lowers them %d" % h15) or handin_text.contains("lowers it %d" % h15)
		var has40 := handin_text.contains("lowers them %d" % h40) or handin_text.contains("lowers it %d" % h40)
		if not handin_text.contains("lowers") or not has15 or not has40:
			copy_bad.append("%s quartermaster hand-in copy does not carry %d/%d: %s" % [fid, h15, h40, handin_text])
	for chain in GATED:
		var fid := str(chain["faction"])
		var gtree = dlg.get_dialogue(str(chain["tree"]))
		var hub := ""
		if gtree != null:
			for n in gtree.nodes:
				if str(n.get("text", "")).contains("Sworn work waits"):
					hub = str(n.get("text", ""))
					break
		if not hub.contains("lowers the %s by half, rounded down, never below 0" % str(RIVAL_PAIRS[fid]["rival_name"])) \
				or not hub.contains("step lowers them %d" % fsvc.rival_loss(fid, 10)) \
				or not hub.contains("step lowers them %d" % fsvc.rival_loss(fid, 20)):
			copy_bad.append("%s gated giver copy does not carry %d/%d" % [fid, fsvc.rival_loss(fid, 10), fsvc.rival_loss(fid, 20)])
	_check(copy_bad.is_empty(), "pane rival line, quartermaster hand-in and gated giver copy all state the applied 7/20 and 5/10 numbers", "; ".join(copy_bad))

	# --- H. RANK-KEYED REACTIONS IN THE QUARTERMASTER DIALOGUE ----------------
	var react_bad: Array = []
	for fid in faction_ids:
		var cfg: Dictionary = QUARTERMASTERS[fid]
		var tree = dlg.get_dialogue(str(cfg["tree"]))
		if tree == null:
			react_bad.append("%s tree missing" % fid)
			continue
		var root: Dictionary = tree.get_node(0)
		if str(root.get("reaction_faction", "")) != fid:
			react_bad.append("%s root has no rank reaction" % fid)
			continue
		var friendly := str(root.get("friendly_text", ""))
		var cold := str(root.get("cold_text", ""))
		var base := str(root.get("text", ""))
		if friendly == "" or cold == "" or friendly == base or cold == base:
			react_bad.append("%s friendly/cold lines missing or equal to base" % fid)
			continue
		for probe in [[0, cold, "cold"], [100, base, "base"], [250, friendly, "friendly rank 2"], [500, friendly, "friendly top"]]:
			fsvc.set_reputation(PLAYER, fid, int(probe[0]))
			_reset_limit()
			if not dlg.start_dialogue(str(cfg["npc"]), str(cfg["tree"])):
				react_bad.append("%s dialogue did not open at %d" % [fid, int(probe[0])])
				continue
			var shown := str(dlg._present_current_node().get("text", ""))
			dlg.end_dialogue()
			if shown != str(probe[1]):
				react_bad.append("%s at %d showed %s (%s)" % [fid, int(probe[0]), probe[2], shown.left(60)])
	_check(react_bad.is_empty(), "every faction greets friendly at rank 2+, cold below rank 1, and base in between", "; ".join(react_bad))

	# --- I. RANK-2 GATED DOORS: REFUSE BELOW, OPEN AT RANK --------------------
	var zm = root.get_node_or_null("ZoneManager")
	var ws = root.get_node_or_null("WorldService")
	var door_bad: Array = []
	if zm == null or ws == null:
		door_bad.append("ZoneManager/WorldService missing")
	else:
		zm.load_zones()
		var refused_calls: Array = []
		var on_refused := func(gid: String, _e, why: String) -> void:
			refused_calls.append([gid, why])
		ws.gateway_refused.connect(on_refused)
		for d in DOORS:
			var fid := str(d["faction"])
			var did := str(d["id"])
			var source := str(d["source"])
			var dest := str(d["dest"])
			var rank_name := str(d["rank_name"])
			var below_name := str(d["below_name"])
			var fres = ds.get_faction(fid)
			var rec = ws.get_gateway(did)
			if rec == null or rec.authored == null:
				door_bad.append("%s is not registered from data/gateways" % did)
				continue
			if int(rec.authored.activation_requirement) != 3 or str(rec.authored.requirement_value) != fid \
					or int(rec.authored.requirement_value_int) != 2 or str(rec.authored.refusal_text) == "":
				door_bad.append("%s is not authored as a rank-2 FACTION_RANK lock" % did)
				continue
			var src_zone = zm.get_zone(source)
			if src_zone == null:
				door_bad.append("%s source zone %s missing" % [did, source])
				continue
			fsvc.set_reputation(PLAYER, fid, 100)
			zm.entity_exit_zone(_body)
			_body.global_position = src_zone.bind_point
			zm.entity_enter_zone(_body, src_zone)
			if str(zm.get_entity_zone_id(_body)) != source:
				door_bad.append("%s body did not stand in %s" % [did, source])
				continue
			var want_reason := str(rec.authored.refusal_text).replace("{rank}", rank_name).replace("{faction}", str(fres.display_name)).replace("{current}", below_name)
			var before_calls := refused_calls.size()
			var shut: Dictionary = ws.use_gateway(did, _body)
			var why := str(shut.get("reason", ""))
			if not bool(shut.get("refused", false)):
				door_bad.append("%s did not refuse at rank 1" % did)
			if why != want_reason or not why.contains(rank_name) or not why.contains(below_name):
				door_bad.append("%s refusal is not the in-voice reason with ranks: %s" % [did, why])
			if str(zm.get_entity_zone_id(_body)) != source:
				door_bad.append("%s moved the body while shut" % did)
			if refused_calls.size() != before_calls + 1 or str(refused_calls[-1][1]) != why:
				door_bad.append("%s refusal signal did not carry the visible reason" % did)
			var summary: Dictionary = rec.authored.get_activation_summary()
			var want_summary := "%s rank %s" % [str(fres.display_name), rank_name]
			if str(summary.get("requirement", "")) != want_summary:
				door_bad.append("%s summary %s want %s" % [did, str(summary.get("requirement", "")), want_summary])
			fsvc.set_reputation(PLAYER, fid, 250)
			var opened: Dictionary = ws.use_gateway(did, _body)
			if bool(opened.get("refused", false)) or str(opened.get("zone_id", "")) != dest:
				door_bad.append("%s did not open at rank 2: %s" % [did, str(opened)])
			elif str(zm.get_entity_zone_id(_body)) != dest:
				door_bad.append("%s body did not arrive in %s" % [did, dest])
		if ws.gateway_refused.is_connected(on_refused):
			ws.gateway_refused.disconnect(on_refused)
		if zm.get_entity_zone_id(_body) != "":
			zm.entity_exit_zone(_body)
	_check(door_bad.is_empty(), "all four rank-2 doors refuse below rank with in-voice reason and open at rank 2", "; ".join(door_bad))

	# --- J. FACTION RANK TITLES -----------------------------------------------
	var title_svc = root.get_node_or_null("TitleService")
	var title_bad: Array = []
	if title_svc == null:
		title_bad.append("TitleService missing")
	else:
		if title_svc._title_defs.is_empty():
			title_svc._load_title_definitions()
		var title_player := "r16_factions_titles_probe"
		var title_store = load("res://adapters/persistence/dict_store.gd").new("player_titles")
		var title_defs := {}
		for td in ds.get_all_titles():
			if td != null:
				title_defs[str(td.id)] = td
		for fid in faction_ids:
			var want: Array = RANK_TITLES[fid]
			var fres = ds.get_faction(fid)
			var rs: Array = fres.sorted_ranks()
			fsvc._player_reputations.erase(title_player)
			title_svc._player_titles.erase(title_player)
			for ti in range(want.size()):
				var tid := str(want[ti])
				if not title_defs.has(tid):
					title_bad.append("%s missing title record %s" % [fid, tid])
					continue
				var td = title_defs[tid]
				if int(td.unlock_method) != 9 or str(td.unlock_faction) != fid or int(td.unlock_rank) != ti + 1:
					title_bad.append("%s title %s wrong gate (method=%d faction=%s rank=%d)" % [fid, tid, int(td.unlock_method), str(td.unlock_faction), int(td.unlock_rank)])
			fsvc.set_reputation(title_player, fid, 0)
			for ti in range(want.size()):
				if title_svc._has_title(title_player, str(want[ti])):
					title_bad.append("%s unlocked rank %d title at rank 0" % [fid, ti + 1])
			for ri in range(1, rs.size()):
				var th := int(rs[ri].get("threshold", 0))
				var prev_th := int(rs[ri - 1].get("threshold", 0))
				_reset_player_limits(title_player)
				fsvc.modify_reputation(title_player, fid, th - prev_th)
				if int(fres.rank_index_for(fsvc.get_reputation(title_player, fid))) != ri:
					title_bad.append("%s did not reach rank %d at %d" % [fid, ri, th])
				if ri - 1 < want.size() and not title_svc._has_title(title_player, str(want[ri - 1])):
					title_bad.append("%s rank %d did not grant title %s" % [fid, ri, str(want[ri - 1])])
				if ri < want.size() and title_svc._has_title(title_player, str(want[ri])):
					title_bad.append("%s rank %d granted next rank title %s early" % [fid, ri, str(want[ri])])
			var unlocked_n := 0
			for tid in title_svc._player_titles.get(title_player, {}).get("unlocked_titles", []):
				if want.has(str(tid)):
					unlocked_n += 1
			if unlocked_n != want.size():
				title_bad.append("%s unlocked %d rank titles, want %d" % [fid, unlocked_n, want.size()])
		# A loss never grants a title, and a repeated gain never duplicates one.
		fsvc._player_reputations.erase(title_player)
		title_svc._player_titles.erase(title_player)
		_reset_player_limits(title_player)
		fsvc.modify_reputation(title_player, "faction_human", -500)
		for tid in RANK_TITLES["faction_human"]:
			if title_svc._has_title(title_player, str(tid)):
				title_bad.append("a Human loss granted %s" % str(tid))
		_reset_player_limits(title_player)
		fsvc.modify_reputation(title_player, "faction_human", 500)
		_reset_player_limits(title_player)
		fsvc.modify_reputation(title_player, "faction_human", 100)
		var again: Array = title_svc._player_titles.get(title_player, {}).get("unlocked_titles", [])
		var seen_again := {}
		for tid in again:
			if seen_again.has(str(tid)):
				title_bad.append("duplicate unlocked title %s" % str(tid))
			seen_again[str(tid)] = true
		# Clean both the title probe and the earlier PLAYER probes.
		for pid in [title_player, PLAYER]:
			title_svc._player_titles.erase(pid)
			title_store.erase("title:player:" + pid)
			fsvc._player_reputations.erase(pid)
			store.erase("faction:rep:" + pid)
		fsvc._source_states.erase(title_player)
		fsvc._persist_source_states(title_player)
	_check(title_bad.is_empty(), "every faction grants its rank title at each rank 1-3 through the standing path, and a loss never grants one", "; ".join(title_bad))

	# --- F. CLEANUP -----------------------------------------------------------
	qs._player_quests.erase(PLAYER)
	if qs.has_method("_persist_player_quests"):
		qs._persist_player_quests(PLAYER)
	fsvc._player_reputations.erase(PLAYER)
	fsvc._source_states.erase(PLAYER)
	fsvc._persist_source_states(PLAYER)
	store.erase("faction:rep:" + PLAYER)
	store.erase("vendor:once:" + PLAYER)
	vendor._once_claimed.erase(PLAYER)
	vendor._persist_once(PLAYER)
	if _board_ui != null and is_instance_valid(_board_ui):
		_board_ui.queue_free()
	if _body != null and is_instance_valid(_body):
		_body.queue_free()
	await _frames(1)
	_finish()

func _check_gated_chain(ds, qs, dlg, fsvc, chain: Dictionary) -> void:
	var fid := str(chain["faction"])
	var qid0 := str((chain["quests"] as Array)[0])
	var giver := str(chain["giver"])
	var tree_id := str(chain["tree"])
	var zone_id := str(chain["zone"])
	var rank_name := str(chain["rank_name"])
	# Data integrity of the three quests.
	var qbad: Array = []
	var ids: Array = chain["quests"]
	for qi in range(ids.size()):
		var qid := str(ids[qi])
		var q = ds.get_quest(qid)
		if q == null:
			qbad.append("%s missing" % qid)
			continue
		if str(q.giver_npc_id) != giver:
			qbad.append("%s wrong giver" % qid)
		if str(q.required_faction) != fid or int(q.required_faction_rank) != int(chain["rank"]):
			qbad.append("%s wrong faction gate" % qid)
		if qi == 0 and str(q.previous_quest_id) != "":
			qbad.append("%s first quest has a previous" % qid)
		if qi > 0:
			if str(q.previous_quest_id) != str(ids[qi - 1]):
				qbad.append("%s previous_quest_id wrong" % qid)
			if not (q.required_quests as Array).has(str(ids[qi - 1])):
				qbad.append("%s required_quests wrong" % qid)
		if str(q.next_quest_id) != (str(ids[qi + 1]) if qi + 1 < ids.size() else ""):
			qbad.append("%s next_quest_id wrong" % qid)
		if str(q.turn_in_npc_id) != giver:
			qbad.append("%s wrong turn-in NPC" % qid)
		if int(q.faction_amount) <= 0 or str(q.faction_reward) != fid:
			qbad.append("%s pays no faction standing" % qid)
	_check(qbad.is_empty(), "%s chain has three linked quests gated at %s rank %s" % [str(chain["key"]), fid, rank_name], "; ".join(qbad))

	# Below rank: QuestService refuses, roster hides, notice board greys.
	fsvc.set_reputation(PLAYER, fid, 0)
	qs._player_quests.erase(PLAYER)
	var chk: Dictionary = qs.check_quest_availability(PLAYER, qid0)
	var expect_reason := "Requires %s rank %s (you are Neutral)" % [str(ds.get_faction(fid).display_name), rank_name]
	_check(not bool(chk.get("available", true)) and bool(chk.get("faction_gated", false))
		and str(chk.get("reason", "")) == expect_reason,
		"%s: availability below rank names the required rank" % str(chain["key"]),
		"available=%s gated=%s reason=%s" % [str(chk.get("available", "")), str(chk.get("faction_gated", "")), str(chk.get("reason", ""))])
	var roster: Array = qs.get_available_quests(PLAYER)
	var in_roster := false
	for r in roster:
		if r is Dictionary and str(r.get("id", "")) == qid0:
			in_roster = true
	_check(not in_roster, "%s: gated quest is not in the acceptable roster below rank" % str(chain["key"]))
	_reset_limit()
	var accept_below: bool = qs.accept_quest(PLAYER, qid0, giver)
	_check(not accept_below and not (qs.get_player_quests(PLAYER) as Dictionary).has(qid0),
		"%s: gated quest cannot be accepted below rank" % str(chain["key"]))

	# Notice board: greyed entry with the same reason, and real UI row.
	var entries: Array = NoticeBoardLaw.entries_for(zone_id, PLAYER)
	var entry := {}
	for e in entries:
		if e is Dictionary and str(e.get("quest_id", "")) == qid0:
			entry = e
			break
	_check(not entry.is_empty() and bool(entry.get("gated", false)) and str(entry.get("reason", "")) == expect_reason,
		"%s: notice board lists the gated quest greyed with the reason" % str(chain["key"]), str(entry))
	if _board_ui == null or not is_instance_valid(_board_ui):
		_board_ui = NoticeBoardUI.new()
		_board_ui.name = "R25BoardUITest"
		root.add_child(_board_ui)
		await _frames(1)
	_board_ui.open_board(zone_id, PLAYER)
	await _frames(2)
	var row := _board_ui._entries_box.get_node_or_null("NoticeBoardRow") as Control
	if row == null:
		for ch in _board_ui._entries_box.get_children():
			if ch is Control and str(ch.get_meta("quest_id", "")) == qid0:
				row = ch
				break
	else:
		for ch in _board_ui._entries_box.get_children():
			if ch is Control and str(ch.get_meta("quest_id", "")) == qid0:
				row = ch
				break
	_check(row != null and bool(row.get_meta("gated", false))
		and row.find_child("BoardBadge", true, false) != null
		and (row.find_child("BoardBadge", true, false) as Label).text == "Locked"
		and row.find_child("BoardReason", true, false) != null
		and (row.find_child("BoardReason", true, false) as Label).text == expect_reason,
		"%s: notice board row draws Locked with its reason label" % str(chain["key"]),
		str(row.get_meta("gated", "no row")) if row != null else "no row")
	_board_ui.close()

	# Giver dialogue: offer page shows only the in-voice refusal below rank.
	_reset_limit()
	var started: bool = dlg.start_dialogue(giver, tree_id)
	var root_choices: Array = dlg._present_current_node().get("choices", [])
	var root_idx := -1
	for i in range(root_choices.size()):
		if root_choices[i] is Dictionary and str(root_choices[i].get("text", "")) == str(chain["root_text"]):
			root_idx = i
			break
	_check(started and root_idx >= 0, "%s: giver root has the sworn-work choice" % str(chain["key"]))
	var hub_texts: Array = []
	if root_idx >= 0:
		dlg.select_choice(root_idx)
		hub_texts = _visible_choice_texts(dlg)
	_check(not str(hub_texts).contains("(Accept:") and str(hub_texts).contains("I am not yet sworn to you."),
		"%s: below rank the giver dialogue hides accept choices and shows the refusal choice" % str(chain["key"]), str(hub_texts))
	var chose_refuse: bool = _choose_visible(dlg, "I am not yet sworn to you.")
	var refusal_text := ""
	if chose_refuse:
		refusal_text = str(dlg._present_current_node().get("text", ""))
	_check(chose_refuse and refusal_text.contains("Not yet") and refusal_text.contains(rank_name),
		"%s: choosing refusal gives a clear in-voice line naming the rank" % str(chain["key"]), refusal_text)
	dlg.end_dialogue()

	# Promote: now the board is normal, the dialogue offers accept, and accept works.
	fsvc.set_reputation(PLAYER, fid, 100)
	var entries2: Array = NoticeBoardLaw.entries_for(zone_id, PLAYER)
	var entry2 := {}
	for e in entries2:
		if e is Dictionary and str(e.get("quest_id", "")) == qid0:
			entry2 = e
			break
	_check(not entry2.is_empty() and not bool(entry2.get("gated", true)) and str(entry2.get("kind", "")) == "offer",
		"%s: after promotion the board lists the quest as a normal offer" % str(chain["key"]), str(entry2))
	_reset_limit()
	dlg.start_dialogue(giver, tree_id)
	root_choices = dlg._present_current_node().get("choices", [])
	root_idx = -1
	for i in range(root_choices.size()):
		if root_choices[i] is Dictionary and str(root_choices[i].get("text", "")) == str(chain["root_text"]):
			root_idx = i
			break
	if root_idx >= 0:
		dlg.select_choice(root_idx)
	var hub_after: Array = _visible_choice_texts(dlg)
	_check(str(hub_after).contains("(Accept:") and not str(hub_after).contains("I am not yet sworn to you."),
		"%s: after promotion the giver dialogue shows the accept choices and hides refusal" % str(chain["key"]), str(hub_after))
	_reset_limit()
	var accepted_by_dialogue: bool = _choose_action(dlg, DialogueData.DialogActionType.GIVE_QUEST, qid0)
	dlg.end_dialogue()
	var pstate: Dictionary = qs.get_player_quests(PLAYER).get(qid0, {})
	_check(accepted_by_dialogue and int(pstate.get("state", -1)) == QuestData.QuestState.IN_PROGRESS,
		"%s: same quest is accepted above the rank through the real dialogue action" % str(chain["key"]), str(pstate))
	qs._player_quests.erase(PLAYER)

func _finish() -> void:
	print("--- ROUND 25 FACTIONS RECEIPT: %d passed, %d failed ---" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
