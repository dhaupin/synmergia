extends SceneTree

## Round 7+8+9 dead-content receipt (T133 / T137 / T140).
##
## Every row from the round 6 dead list is either WIRED to a real gameplay
## trigger (asserted here end to end) or CUT (record gone, no references).
## The list itself is closed: no row may stay "exists in data only".
##
## Run:
##   godot --headless --path . --script res://tests/test_dead_content_wiring.gd

const CombatSkill = preload("res://core/combat/skill.gd")

const STATUS_SKILLS := {
	"buff_aggro_horn": {"skill": "human_taunt", "side": "caster"},
	"dot_burn_fire": {"skill": "human_sorcerer_fireball", "side": "victim"},
	"buff_firewall_protect": {"skill": "synthetic_system_shield", "side": "caster"},
	"stealth_invisibility": {"skill": "synthetic_stealth_deep", "side": "caster"},
	"dot_poison_basic": {"skill": "akkan_stalker_venom_trap", "side": "victim"},
	"buff_regeneration": {"skill": "general_regen", "side": "caster"},
	"debuff_time_warp": {"skill": "human_time_warp", "side": "victim"},
	"debuff_void_curse": {"skill": "monster_void_bolt", "side": "victim"},
}

const CUT_IDS := ["movement_npc_ambient", "movement_lunar", "title_veteran_account",
	"container_inventory", "container_types"]

var _pass: int = 0
var _fail: int = 0


func _initialize() -> void:
	await process_frame
	await process_frame
	await _run()
	print("--- DEAD CONTENT WIRING: %d passed, %d failed ---" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)


func _check(cond: bool, label: String) -> void:
	if cond:
		_pass += 1
		print("PASS  ", label)
	else:
		_fail += 1
		printerr("FAIL  ", label)


func _entity() -> Node:
	var e: Node = load("res://core/entities/entity.gd").new()
	root.add_child(e)
	if "current_mana" in e:
		e.current_mana = 1000
	if "current_stamina" in e:
		e.current_stamina = 1000
	return e


func _has_fx(entity: Node, effect_id: String) -> bool:
	for fx in entity.status_effects:
		if str(fx.get("effect_id")) == effect_id:
			return true
	return false


func _run() -> void:
	var ds = root.get_node_or_null("DataService")
	_check(ds != null, "DataService present")
	if ds == null:
		return
	if not ds._loaded:
		ds.load_all_data()

	_check_status_effects(ds)
	await _check_haven_siege()
	_check_conduit_shard()
	_check_titles()
	_check_sink_namespace()
	_check_round8_wiring(ds)
	_check_round9_cuts_and_leaves(ds)
	_check_round10_cuts(ds)
	_check_cut_rows(ds)


func _check_status_effects(ds) -> void:
	for effect_id in STATUS_SKILLS.keys():
		var spec: Dictionary = STATUS_SKILLS[effect_id]
		var schema = ds.get_skill(str(spec["skill"]))
		_check(schema != null, "%s: source skill %s exists" % [effect_id, str(spec["skill"])])
		if schema == null:
			continue
		var sk = CombatSkill.from_schema(schema)
		var caster := _entity()
		var victim := _entity()
		var target = victim if str(spec["side"]) == "victim" else null
		var res: Dictionary = sk.execute(caster, target)
		var holder = victim if str(spec["side"]) == "victim" else caster
		_check(bool(res.get("success", false)) and _has_fx(holder, effect_id),
			"%s: %s cast applies %s to %s" % [effect_id, str(spec["skill"]), effect_id, str(spec["side"])])
		caster.queue_free()
		victim.queue_free()


func _check_haven_siege() -> void:
	var we_script = load("res://core/services/weather_event_service.gd")
	var we = Node3D.new()
	we.set_script(we_script)
	root.add_child(we)
	var horde = root.get_node_or_null("HordeEventService")
	_check(horde != null, "HordeEventService present")
	if horde == null:
		we.queue_free()
		return
	if horde.has_method("ensure_initialized"):
		horde.ensure_initialized()
	var gate_cfg: Dictionary = {}
	for cfg in we.list_configs():
		if str(cfg.get("id", "")) == "kp_gate":
			gate_cfg = cfg
	_check(str(gate_cfg.get("stir_horde_config", "")) == "haven_siege",
		"kp_gate weather event carries stir_horde_config = haven_siege")
	var fired: Array = []
	we.storm_event_started.connect(func(zid, hid): fired.append({"zone": zid, "horde": hid}))
	_check(we.force_fire("kp_gate") == "kp_gate", "kp_gate force_fire runs the real event actions")
	_check(fired.size() >= 1, "kp_gate started a real horde event")
	if fired.size() >= 1:
		var hid := str(fired[0]["horde"])
		var status: Dictionary = horde.get_horde_status(hid)
		_check(not status.is_empty(), "haven_siege horde is live in HordeEventService")
		_check(int(status.get("waves", status.get("total_waves", 0))) <= 2
				and str(status.get("boss_id", "")) == "",
			"haven_siege stirs a wave-capped pack with no boss")
		horde.stop_horde(hid, "test cleanup")
	we.queue_free()
	await process_frame


func _check_conduit_shard() -> void:
	var ds = root.get_node_or_null("DataService")
	var shard = ds.get_currency("currency_conduit_shard") if ds != null else null
	_check(shard != null, "currency_conduit_shard data record exists")

	var table = load("res://core/schemas/loot_table_resolver.gd").load_table("loot_elite_ore")
	_check(table != null and str(table.currency_id) == "currency_conduit_shard"
			and table.currency_drops.size() >= 1,
		"elite loot table authors currency_conduit_shard drops")

	var inv_svc = root.get_node_or_null("InventoryService")
	var sac = root.get_node_or_null("SkillAcademyService")
	_check(inv_svc != null and sac != null, "InventoryService and SkillAcademyService present")
	if table == null or inv_svc == null or sac == null:
		return
	if sac.get_catalog_skill_ids().is_empty():
		sac._generate_catalog()

	var rng := RandomNumberGenerator.new()
	rng.seed = 1337
	var rolled_currency: Dictionary = {}
	for i in range(100):
		var roll: Dictionary = table.roll_drop(rng)
		if not roll.get("currency", {}).is_empty():
			rolled_currency = roll["currency"]
			break
	_check(rolled_currency.has("currency_conduit_shard"),
		"elite loot roll produces currency_conduit_shard currency")

	var price: int = int(sac.get_mythic_book_shard_price())
	_check(price > 0, "academy balance authors a positive mythic shard price")

	var pid := "dead_content_shard_probe"
	var inv = load("res://core/components/inventory_component.gd").new()
	root.add_child(inv)
	inv_svc.call("register_inventory", pid, inv)
	var player = load("res://tests/support/reward_player_stub.gd").new()
	player.entity_id = pid
	player.display_name = pid
	root.add_child(player)
	player.global_position = Vector3(0.5, 0, 0.5)

	var drop_currency: Dictionary = rolled_currency.duplicate()
	drop_currency["currency_conduit_shard"] = maxi(price, int(drop_currency.get("currency_conduit_shard", 0)))
	var gl = load("res://core/services/ground_loot_service.gd").new()
	root.add_child(gl)
	var drop_id: String = gl.create_drop(Vector3.ZERO, [], {"source": "enemy", "currency": drop_currency})
	_check(drop_id != "", "ground loot drop created from the elite currency roll")
	gl.try_pickup(player)
	var held: int = int(inv.get_currency_amount("currency_conduit_shard"))
	_check(held >= price, "GroundLoot pickup paid shards into the inventory ledger (%d)" % held)

	var result: Dictionary = sac.purchase_mythic_book_with_shards(pid, "human_charge", inv)
	_check(bool(result.get("success", false)), "academy sells a mythic book for shards")
	_check(int(inv.get_currency_amount("currency_conduit_shard")) == held - price,
		"mythic purchase debited exactly the authored shard price")
	var has_mythic := false
	for item in inv.get_all_items():
		if item != null and str(item.id) == "book_human_charge_mythic":
			has_mythic = true
	_check(has_mythic, "mythic book landed in the real inventory")

	player.queue_free()
	gl.queue_free()
	inv.queue_free()


func _check_titles() -> void:
	var ts = root.get_node_or_null("TitleService")
	var gs = root.get_node_or_null("GuildService")
	var pm = root.get_node_or_null("PlayerManager")
	_check(ts != null and gs != null and pm != null, "TitleService, GuildService and PlayerManager present")
	if ts == null or gs == null or pm == null:
		return

	var founder := "dead_content_founder"
	var gid: String = str(gs.create_guild("DeadContentGuild", "DCG", founder))
	_check(gid != "", "GuildService.create_guild created a guild")
	_check(bool(ts.call("_has_title", founder, "guild_founder")),
		"guild founder receives the guild_founder title from create_guild")

	var vet := "dead_content_veteran"
	var stub = load("res://tests/support/reward_player_stub.gd").new()
	stub.entity_id = vet
	root.add_child(stub)
	var old_player = pm.local_player
	pm.local_player = stub
	pm.add_experience(100000000)
	_check(int(pm.level) >= 50, "PlayerManager.add_experience reached level 50")
	_check(bool(ts.call("_has_title", vet, "veteran")),
		"level-50 level_up granted the veteran title to the local player")
	pm.local_player = old_player
	stub.queue_free()


func _check_sink_namespace() -> void:
	var ts = root.get_node_or_null("TitleService")
	var record = load("res://data/balance/sigil_sink_catalog.tres")
	_check(record != null and ts != null, "sink catalog and TitleService load")
	if record == null or ts == null:
		return
	var title_rows := 0
	var bare_ok := true
	for row in record.rows():
		if int(row.get("kind", -1)) != 1:
			continue
		title_rows += 1
		var sid := str(row.get("sink_id", ""))
		if sid.begins_with("title_") or ts.get_title(sid) == null:
			bare_ok = false
	_check(title_rows == 2 and bare_ok,
		"every title sink row uses the bare TitleData id and resolves (%d rows)" % title_rows)
	var respawn_rows: Array = []
	for row in record.rows():
		if int(row.get("kind", -1)) == 2:
			respawn_rows.append(row)
	var ticket_ok := respawn_rows.size() == 2
	var offers: Array = []
	for row in respawn_rows:
		ticket_ok = ticket_ok and str(row.get("sink_id", "")) == "item_soulbind_ticket"
		offers.append(str(row.get("offer_id", "")))
	_check(ticket_ok and offers == ["respawn_soulbind_ticket", "respawn_soulbind_eight"],
		"both respawn sink rows grant item_soulbind_ticket under distinct offer ids")
	_check(ds_has_ticket(), "item_soulbind_ticket resolves as a real item datum")


func ds_has_ticket() -> bool:
	var ds = root.get_node_or_null("DataService")
	return ds != null and ds.get_item("item_soulbind_ticket") != null


func _check_round8_wiring(ds) -> void:
	# Titles: route labels are gone; the purchase path is the real grant door.
	for title_id in ["pillarsworn", "deepseabaron", "guild_founder"]:
		var title = ds.call("get_title", title_id)
		_check(title != null and str(title.get("unlock_source")) == "",
			"%s title cuts its documentation-only route label" % title_id)
	var inv_svc = root.get_node_or_null("InventoryService")
	var sinks = load("res://core/services/sigil_sink_service.gd").singleton()
	var ts = root.get_node_or_null("TitleService")
	_check(inv_svc != null and sinks != null and ts != null, "round 8 title purchase doors present")
	if inv_svc != null and sinks != null and ts != null:
		var pid := "round8_title_buyer"
		var inv = load("res://core/components/inventory_component.gd").new()
		root.add_child(inv)
		inv_svc.call("register_inventory", pid, inv)
		inv.add_currency("currency_concord_sigil", 800)
		var r1: Dictionary = sinks.buy_sink(pid, "pillarsworn")
		var r2: Dictionary = sinks.buy_sink(pid, "deepseabaron")
		_check(bool(r1.get("success", false)) and bool(r2.get("success", false))
				and bool(ts.call("_has_title", pid, "pillarsworn"))
				and bool(ts.call("_has_title", pid, "deepseabaron")),
			"pillarsworn and deepseabaron unlock through SigilSinkService purchases")
		inv_svc.call("unregister_inventory", pid)
		inv.queue_free()

	# Skill books: every loot row names a real authored SkillBook item and the
	# loot drop path resolves it with the authored skill and tier intact.
	var table = load("res://core/schemas/loot_table_resolver.gd").load_table("loot_skill_books")
	var gls = root.get_node_or_null("GroundLootService")
	_check(table != null and gls != null, "loot_skill_books and GroundLootService load")
	if table != null and gls != null:
		_check(table.entries.size() == 6,
			"loot_skill_books keeps its 6 real item rows (%d)" % table.entries.size())
		for entry in table.entries:
			var iid := str(entry.get("item_id", ""))
			var item = ds.call("get_item", iid)
			var is_book: bool = item != null and item.has_method("get") and item.get("book_skill_id") != null
			var skill_id := str(item.get("book_skill_id")) if is_book else ""
			var level := int(item.get("book_upgrade_level")) if is_book else 0
			var tier := "epic" if level == 3 else ("legendary" if level == 4 else "")
			var skill = ds.call("get_skill", skill_id) if skill_id != "" else null
			_check(is_book and str(iid).begins_with("item_skill_book_")
					and tier != "" and str(iid).ends_with("_" + tier)
					and skill != null and bool(skill.get("upgradable")),
				"%s is a real upgradable SkillBook record (%s tier %s)" % [iid, skill_id, tier])
			var drop_id: String = gls.create_drop(Vector3(120, 1, 120),
				[{"item_id": iid, "quantity": 1}], {"source": "round8_test"})
			var drop: Dictionary = gls.get_drop(drop_id)
			var items: Array = drop.get("items", [])
			_check(items.size() == 1 and items[0] != null
					and str(items[0].get("id")) == iid
					and str(items[0].get("book_skill_id")) == skill_id,
				"%s resolves through the real GroundLootService drop path" % iid)
			if not drop_id.is_empty() and gls.has_method("_remove_drop"):
				gls._remove_drop(drop_id, "round8_cleanup")


func _check_round9_cuts_and_leaves(ds) -> void:
	# Round 9 cuts: 5 test-only calibration tiers, 4 test-only shard parameter
	# samples, 2 schema sample records and the unwired scope hierarchy plus its
	# 4 environment resources. None is loaded or referenced by runtime data.
	var cut_paths := [
		"calibration/calibration_local.tres", "calibration/calibration_world.tres",
		"calibration/calibration_system.tres", "calibration/calibration_galaxy.tres",
		"calibration/calibration_universe.tres",
		"roots/world/parameters/boss_defeated.tres",
		"roots/world/parameters/respawn_rate_modifier.tres",
		"roots/world/parameters/season_active.tres",
		"roots/world/parameters/world_event_active.tres",
		"roots/world/seed.tres", "roots/world/state.tres",
		"roots/world/scope_hierarchy.tres",
		"roots/instance/environment.tres", "roots/player/environment.tres",
		"roots/shard/environment.tres", "roots/world/environment.tres",
	]
	var still_there: Array = []
	for rel in cut_paths:
		if ResourceLoader.exists("res://data/" + str(rel)):
			still_there.append(rel)
	_check(still_there.is_empty(), "all 16 round 9 cut records are absent (%s)" % str(still_there))
	_check(ds.get_calibration_tiers().is_empty(), "no calibration tier loads at runtime")
	for tier_id in ["calibration_local", "calibration_world", "calibration_system", "calibration_galaxy", "calibration_universe"]:
		_check(ds.get_calibration_tier(tier_id) == null, "%s is not loaded" % tier_id)
	var sp = root.get_node_or_null("ShardParameters")
	var osr = root.get_node_or_null("OpenSeedRegistry")
	_check(sp != null and osr != null, "ShardParameters and OpenSeedRegistry present")
	if sp != null:
		for cut_param in ["boss_defeated", "respawn_rate_modifier", "season_active", "world_event_active"]:
			_check(sp.get_definition(cut_param) == null, "parameter %s is not loaded" % cut_param)
		# The four remaining roots records are pure runtime-config leaves with
		# named readers; assert their real reader sees them.
		for live_param in ["disabled_content_packs", "level_cap_override", "xp_ratio_override"]:
			var d = sp.get_definition(live_param)
			_check(d != null and bool(d.critical), "parameter %s is loaded by ShardParameters as a runtime leaf" % live_param)
		var cp = load("res://core/mesh/content_packs.gd")
		_check(cp != null and cp.DISABLED_PARAM == "disabled_content_packs", "ContentPacks reads the disabled_content_packs leaf")
	if osr != null:
		_check(osr.get_ttl_for_type("dungeon") == 300000, "OpenSeedRegistry reads dungeon TTL 300000 from its leaf")
	# No runtime data record names a cut calibration or parameter id.
	var refs: Array = []
	_scan_data("res://data", ["calibration_local", "calibration_world", "calibration_system", "calibration_galaxy", "calibration_universe", "boss_defeated", "respawn_rate_modifier", "season_active", "world_event_active"], refs)
	_check(refs.is_empty(), "no data record references a cut round 9 id (%s)" % str(refs))


func _check_round10_cuts(ds) -> void:
	# Round 10 dead-reader cuts: a light source with no light system, a
	# calibration block record no runtime places, a target schema entity type
	# 8 never reaches, two QoS gates no action string calls, and two instance
	# TTL leaves no runtime register() selects.
	var cut_paths := [
		"items/item_tallow_candle.tres", "models/blocks/block_ref_cube.tres",
		"targets/target_dwelling.tres",
		"security/gates/gate_qos_trade.tres", "security/gates/gate_qos_item_action.tres",
		"roots/world/instance_types/arena.tres", "roots/world/instance_types/raid.tres",
	]
	var still_there: Array = []
	for rel in cut_paths:
		if ResourceLoader.exists("res://data/" + str(rel)):
			still_there.append(rel)
	_check(still_there.is_empty(), "all 7 round 10 cut records are absent (%s)" % str(still_there))
	_check(ds.get_item("item_tallow_candle") == null, "item_tallow_candle is not loaded")
	_check(ds.get_model("block_ref_cube") == null, "block_ref_cube record is not loaded")
	var tm = root.get_node_or_null("TargetingManager")
	_check(tm != null, "TargetingManager present")
	if tm != null:
		_check(tm.get_schema("dwelling") == null, "target_dwelling schema is gone")
	var gate = root.get_node_or_null("GateService")
	_check(gate != null, "GateService present")
	if gate != null:
		var rules: Dictionary = gate.get_all_rules()
		_check(not rules.has("qos|trade"), "gate_qos_trade is not loaded")
		_check(not rules.has("qos|item_action"), "gate_qos_item_action is not loaded")
		_check(rules.size() == 13, "13 live security gate rules load (%d)" % rules.size())
	var osr = root.get_node_or_null("OpenSeedRegistry")
	_check(osr != null, "OpenSeedRegistry present")
	if osr != null:
		_check(osr.get_ttl_for_type("arena") == 300000, "arena TTL falls back to the 300000 default after its leaf cut")
		_check(osr.get_ttl_for_type("raid") == 300000, "raid TTL falls back to the 300000 default after its leaf cut")


func _check_cut_rows(ds) -> void:
	var expected_absent := {
		"movement_npc_ambient": "res://data/movement_profiles/movement_npc_ambient.tres",
		"movement_lunar": "res://data/movement_profiles/movement_lunar.tres",
		"title_veteran_account": "res://data/titles/title_veteran_account.tres",
		"container_inventory": "res://data/containers/container_inventory.tres",
		"container_types": "res://data/containers/container_types.tres",
	}
	for id in CUT_IDS:
		_check(not ResourceLoader.exists(str(expected_absent[id])),
			"%s: record file was cut" % id)
	_check(ds.get_movement_profile("movement_npc_ambient") == null, "movement_npc_ambient is not loaded")
	_check(ds.get_movement_profile("movement_lunar") == null, "movement_lunar is not loaded")
	_check(not ds.get_all_titles().any(func(t): return str(t.id) == "veteran_account"),
		"title_veteran_account is not loaded")
	var refs: Array = []
	_scan_data("res://data", CUT_IDS, refs)
	_check(refs.is_empty(), "no data record references a cut dead id (%s)" % str(refs))


func _scan_data(dir_path: String, tokens: Array, out: Array) -> void:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return
	dir.list_dir_begin()
	var name := dir.get_next()
	while name != "":
		if name.begins_with("."):
			name = dir.get_next()
			continue
		var full := dir_path + "/" + name
		if dir.current_is_dir():
			_scan_data(full, tokens, out)
		elif name.ends_with(".tres"):
			var txt := FileAccess.get_file_as_string(full)
			for token in tokens:
				if txt.contains(str(token)):
					out.append("%s:%s" % [full, str(token)])
		name = dir.get_next()
	dir.list_dir_end()
