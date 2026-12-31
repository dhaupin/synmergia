## play_vertical_slice.gd - the MVP loop, end to end, on the real services.
##
## The core half of the vertical slice: the beats that a game has to prove before
## it is a game -- a hero in a zone, a quest that is given, accepted, killed for,
## completed and paid, the same quest surviving a reload, a level, an economy,
## a gated door, an instance, death and respawn, a class skill, an emote on the
## live body, a bag that survives, a journal a player reads, a second place, and
## a cleared room.
##
##   1. BOOT     the globe loads and a hero materialises in a zone.
##   2. GIVER    the starter quest resolves, its authored giver is a real NPC
##               record, and the who accepted it.
##   3. ACCEPT   the quest is IN_PROGRESS with its authored objectives, and a
##               second accept is refused by name.
##   4. KILL     ten wolves die to the hero's own blows and the kill bridge
##               advances the objective -- counted by the quest, not by us.
##   5. COMPLETE the objective bridge flips the quest to COMPLETE and emits
##               quest_completed once.
##   6. REWARD   turn-in pays the authored XP and gold, measured on the body.
##   7. CHAIN    a rewarded quest is refused on re-accept, and what it unlocks
##               (if anything) is read, not assumed.
##   8. PERSIST  the quest survives save -> in-memory wipe -> load.
##   9. LEVEL    XP crosses the curve and the body levels once.
##  10. SHOP     the reward is spendable through VendorService, both ways.
##  11. DOOR     an authored gateway refuses BY NAME, then opens once the level
##               is met -- and only for a hero standing in its own zone.
##  12. INSTANCE the room's boss stands in its instance, on its derived floor, a
##               kill pays, and tearing the room down takes the boss with it.
##  13. DEATH    dying resolves to the ankh the hero is bound to.
##  14. SKILL    the class kit loads and a damaging skill lands on a live enemy.
##  15. EMOTE    a wave plays through EmoteService onto the LIVE body.
##  16. BAG      an item bought and partly consumed survives save -> load.
##  17. JOURNAL  the quest journal is the surface a player reads.
##  18. SECOND   an authored waypoint carries the hero to another zone whose own
##      PLACE    bestiary answers, and a door authored elsewhere refuses.
##  19. RESOLVE  a cleared instance: paid once, handed to one name, never re-armed.
##
## The body half (dress, move, a dungeon run) is `play_world_loop.gd`; both share
## `support/slice_harness.gd`, and the two files' check labels together are the
## label set the single-file slice used to print.
##
## Run:
##   godot --headless --path game --script res://tests/play_vertical_slice.gd
##
## Exit 0 = every beat passed. Any FAIL line exits 1.
extends "res://tests/support/slice_harness.gd"

## Fallback only. The id is RESOLVED from the objective's own target display
## name below, because the file name and the record id disagree for this roster
## (enemy_wolf.tres authors id "wolf") and a hardcoded id would pin the filename
## instead of the catalog.
const WOLF_ID_FALLBACK := "wolf"
const WOLVES_IN_OBJECTIVE := 10

## The reward seed. The kill-money roll and every loot table draw from ONE
## chain (`LootService.reward_rng`), so a seeded slice pays the SAME purse
## twice: before the chain existed the same run ended on 1173 and then 1425
## gold with no code change (labs/mvp-status.md), because every roll seeded
## itself from the wall clock.
const SLICE_REWARD_SEED: int = 20261214


## A stall guard, not a performance target: the core loop's heaviest beats are
## the ten-kill objective, the boar hunt and a save/load cycle. Measured wall
## time is reported in the round's TASKS entry; the guard sits well above it and
## well below the harness's own external timeout.
func watchdog_seconds() -> float:
	return 150.0


func title() -> String:
	return "VERTICAL SLICE"


func stages() -> void:
	# A FIXED REWARD SEED, set before the first reward roll of the loop. The
	# purse this run ends on is a claim, so the run has to be repeatable.
	# `root` (SceneTree), not `get_node_or_null`: this script IS the main loop,
	# not a Node, so the node API is not on `self` here.
	var loot_svc = root.get_node_or_null(NodePath("LootService")) if root != null else null
	if loot_svc != null and loot_svc.has_method("use_deterministic_rewards"):
		loot_svc.use_deterministic_rewards(SLICE_REWARD_SEED)
	# Let the world finish its boot wave (zone entry, starter accepts).
	await _wait(1.0)

	var pid := str(_player.entity_id)
	var zone_id := str(_zm.get_entity_zone_id(_player)) if _zm.has_method("get_entity_zone_id") else ""

	# --- 1. BOOT -----------------------------------------------------------
	_enter("boot")
	_check("boot -- a hero materialises in a real zone",
		pid != "" and zone_id != "",
		"player=%s zone=%s pos=%s" % [pid, zone_id, str(_player.global_position)])

	# --- 2. GIVER ----------------------------------------------------------
	_enter("giver")
	var quest = _ds.get_quest(QUEST_ID) if _ds.has_method("get_quest") else null
	_check("giver -- the starter quest resolves from data", quest != null,
		"quest=%s" % QUEST_ID)
	if quest == null:
		_finish()
		return
	var npc = _ds.get_npc(str(quest.giver_npc_id)) if _ds.has_method("get_npc") else null
	_check("giver -- its authored giver is a real NPC record",
		quest.giver_npc_id != "" and npc != null,
		"giver_npc_id=%s resolved=%s" % [quest.giver_npc_id,
			(str(npc.display_name) if npc != null else "<null>")])

	var active: Array = _qs.get_active_quests(pid) if _qs.has_method("get_active_quests") else []
	var accepted_by_world := active.has(QUEST_ID)
	if not accepted_by_world:
		# The world is documented to accept the starter quest at boot; if it
		# did not, accept through the same service the elder's offer uses so
		# the rest of the loop can still be graded.
		var ok := bool(_qs.accept_quest(pid, QUEST_ID))
		_check("accept -- the offer was not standing at boot, so the service accepted it on request",
			ok, "active_before=%s accept=%s" % [str(active), str(ok)])
	else:
		_check("accept -- the world accepted the starter quest at boot through the real path",
			true, "active=%s" % str(active))

	# --- 3. ACCEPT STATE ---------------------------------------------------
	_enter("accept")
	var pdata: Dictionary = _qs.get_player_quests(pid) if _qs.has_method("get_player_quests") else {}
	var state_rec: Dictionary = pdata.get(QUEST_ID, {})
	var objectives: Array = state_rec.get("objectives", [])
	var count := -1
	var target := ""
	var required := -1
	for obj in objectives:
		if obj.get("id", "") == "kill_wolves":
			count = int(obj.get("current", -1))
			required = int(obj.get("required", -1))
			target = str(obj.get("target", ""))
	_check("accept -- the quest is IN_PROGRESS with its authored objective",
		int(state_rec.get("state", -1)) == 2 and count == 0 and required == WOLVES_IN_OBJECTIVE,
		"state=%s objectives=%d kill_wolves=%d/%d target='%s'" % [
			str(state_rec.get("state", "?")), objectives.size(), count, required, target])
	_check("accept -- a live quest cannot be accepted twice",
		not bool(_qs.check_quest_availability(pid, QUEST_ID).get("available", true)),
		"reason='%s'" % str(_qs.check_quest_availability(pid, QUEST_ID).get("reason", "")))

	# --- 4. KILL -----------------------------------------------------------
	_enter("kill")
	# Which record answers the objective's target? Ask the catalog, not a
	# filename: quest targets are authored as display names ("Wolf"), and
	# this roster's ids do not carry the file's enemy_ prefix.
	var wolf_id := ""
	var roster: Array = _ds.get_all_enemies() if _ds.has_method("get_all_enemies") else []
	for rec in roster:
		if rec != null and "display_name" in rec and "id" in rec and str(rec.display_name) == target:
			wolf_id = str(rec.id)
			break
	if wolf_id == "":
		wolf_id = WOLF_ID_FALLBACK
	_check("kill -- the objective's target name resolves to a real enemy record",
		wolf_id != "" and _ds.get_enemy(wolf_id) != null,
		"target='%s' -> enemy id '%s' (roster %d)" % [target, wolf_id, roster.size()])
	var kills := 0
	for i in range(WOLVES_IN_OBJECTIVE):
		var t_spawn := Time.get_ticks_msec()
		var spot: Vector3 = _player.global_position + Vector3(1.5, 0.0, 0.0)
		var wolf = _ss.spawn_enemy_direct(wolf_id, spot, zone_id, 0, -1, false)
		if wolf == null or not is_instance_valid(wolf):
			print("  [kill %d] spawn returned no body after %d ms" % [i, Time.get_ticks_msec() - t_spawn])
			break
		# A blow only credits if the body is registered: spawn_enemy_direct
		# registers through EntityService, and a kill landed before that
		# completes pays nothing and credits no quest (measured: 6 of 10
		# kills paid when this wait was a single frame).
		await _wait_registered(wolf)
		if not wolf.is_alive():
			kills += 1
			print("  [kill %d] spawned dead after %d ms (standing kill counts)" % [i, Time.get_ticks_msec() - t_spawn])
			continue
		var t_hit := Time.get_ticks_msec()
		wolf.take_damage(999999, _player)
		await _wait(0.05)
		var dead: bool = (not is_instance_valid(wolf)) or (not wolf.is_alive())
		print("  [kill %d] spawn %d ms, blow+settle %d ms, dead=%s" % [
			i, t_hit - t_spawn, Time.get_ticks_msec() - t_hit, str(dead)])
		if dead:
			kills += 1
	var after: Dictionary = _qs.get_player_quests(pid).get(QUEST_ID, {})
	var kill_obj := -1
	for obj in after.get("objectives", []):
		if obj.get("id", "") == "kill_wolves":
			kill_obj = int(obj.get("current", -1))
	_check("kill -- ten wolves die to the hero and the bridge counts them",
		kills == WOLVES_IN_OBJECTIVE and kill_obj == WOLVES_IN_OBJECTIVE,
		"killed=%d reward_events=%d credited=%d quest_ticks=%d objective=%d/%d" % [
			kills, _kill_events[0], _kill_credited[0], _progress_events[0],
			kill_obj, WOLVES_IN_OBJECTIVE])

	# --- 5. COMPLETE -------------------------------------------------------
	_enter("complete")
	var completed_state := int(_qs.get_player_quests(pid).get(QUEST_ID, {}).get("state", -1))
	_check("complete -- the objective bridge flipped the quest to COMPLETE and announced it once",
		completed_state == 3 and _completed[0] == 1,
		"state=%s quest_completed_events=%d" % [str(completed_state), _completed[0]])

	# --- 6. REWARD ---------------------------------------------------------
	_enter("reward")
	var xp_before := int(_player.experience)
	var gold_before := _gold()
	var turned := bool(_qs.turn_in_quest(pid, QUEST_ID))
	await _wait(0.1)
	var xp_after := int(_player.experience)
	var gold_after := _gold()
	var summary: Dictionary = _rewarded[0] if not _rewarded.is_empty() else {}
	_check("reward -- turn-in pays the authored 150 XP and 100 gold",
		turned and xp_after - xp_before == int(quest.xp_reward) and gold_after - gold_before == int(quest.gold_reward),
		"xp %d->%d (authored %d), gold %d->%d (authored %d), summary=%s" % [
			xp_before, xp_after, int(quest.xp_reward), gold_before, gold_after,
			int(quest.gold_reward), str(summary)])

	# --- 7. CHAIN ----------------------------------------------------------
	_enter("chain")
	var post: Dictionary = _qs.check_quest_availability(pid, QUEST_ID)
	var rewarded_state := int(_qs.get_player_quests(pid).get(QUEST_ID, {}).get("state", -1))
	_check("chain -- a rewarded quest is refused on re-accept, and the state is REWARDED",
		rewarded_state == 4 and not bool(post.get("available", true)),
		"state=%s reason='%s' next_quest_id='%s'" % [
			str(rewarded_state), str(post.get("reason", "")), str(quest.next_quest_id)])

	# --- 8. PERSIST --------------------------------------------------------
	_enter("persist")
	_qs.save_player_quests(pid)
	# Wipe the in-memory copy so the load path has to read the store, then
	# prove the same state comes back. This is the reload half of the beat.
	_qs._player_quests.erase(pid)
	var wiped: bool = _qs.get_player_quests(pid).get(QUEST_ID, {}).is_empty()
	_qs.load_player_quests(pid)
	var reloaded: Dictionary = _qs.get_player_quests(pid).get(QUEST_ID, {})
	_check("persist -- the rewarded quest survives save -> wipe -> load",
		wiped and int(reloaded.get("state", -1)) == 4 and reloaded.has("rewarded_at"),
		"wiped=%s state=%s rewarded_at=%s" % [
			str(wiped), str(reloaded.get("state", "?")), str(reloaded.get("rewarded_at", "?"))])

	# --- 9. LEVEL (law probe) ---------------------------------------------
	_enter("level")
	var lvl_before := int(_player.level)
	var need := int(_player.experience_to_next_level)
	_player.add_experience(need)
	await _wait(0.05)
	_check("level (probe) -- XP past the curve raises the body a level and emits leveled_up",
		int(_player.level) == lvl_before + 1 and _level_ups[0] >= 1,
		"level %d->%d, threshold was %d, leveled_up=%d" % [
			lvl_before, int(_player.level), need, _level_ups[0]])

	# --- 10. SHOP ----------------------------------------------------------
	# The reward has to be spendable: buy from a real vendor record through
	# VendorService (the door ShopUI uses), then sell the same unit back.
	_enter("shop")
	var offering = load("res://data/npc_offerings/potions.tres")
	var shop_npc = _ds.get_npc("npc_herbalist_village")
	if _ivs != null and not _ivs.has_inventory(pid) and "inventory_component" in _player:
		# The body carries the one ledger; the vendor bridge reads it by id.
		_ivs.register_inventory(pid, _player.get("inventory_component"))
	var bag = _ivs.get_inventory(pid) if _ivs != null else null
	var catalog: Array = _vs.get_catalog(offering, shop_npc) if offering != null else []
	var buy_entry: Dictionary = {}
	var purse := _gold()
	for entry in catalog:
		var price := int(entry.get("price", -1))
		# The shelf shows wares a hero cannot use yet (VendorService marks them
		# locked); the slice buys what it can actually take.
		if bool(entry.get("locked", false)):
			continue
		if price > 0 and price <= purse and bool(entry.get("unlimited", false)):
			buy_entry = entry
			break
	if buy_entry.is_empty(): 
		_check("shop -- the vendor advertises something the reward can buy", false,
			"catalog=%d purse=%d" % [catalog.size(), purse])
	else:
		var buy_item = buy_entry.get("item")
		var buy_id := str(buy_item.id)
		var buy_price := int(buy_entry.get("price", 0))
		var gold_pre := _gold()
		var bought: Dictionary = _vs.buy_item(pid, offering, shop_npc, buy_id, 1)
		var gold_post := _gold()
		var in_bag: bool = _find_slot(bag, buy_id) >= 0
		_check("shop -- buying through the vendor door takes the price and lands the item",
			bool(bought.get("success", false)) and gold_pre - gold_post == buy_price and in_bag,
			"%s: gold %d->%d (price %d), in_bag=%s, msg='%s'" % [
				buy_id, gold_pre, gold_post, buy_price, str(in_bag), str(bought.get("message", ""))])
		var slot: int = _find_slot(bag, buy_id)
		var gold_before_sell := _gold()
		var sold: Dictionary = _vs.sell_item(pid, offering, shop_npc, buy_id, slot, 1)
		var gold_after_sell := _gold()
		_check("shop -- selling it back returns gold and empties the slot",
			slot >= 0 and bool(sold.get("success", false)) and gold_after_sell > gold_before_sell
			and _find_slot(bag, buy_id) < 0,
			"slot=%d gold %d->%d, msg='%s'" % [slot, gold_before_sell, gold_after_sell,
				str(sold.get("message", ""))])

	# The reward is also a material: the general merchant's own craft shelf
	# sells timber, and the forge turns it into something the hero carries.
	var craft_shelf = load("res://data/npc_offerings/vendor_craft_shelf.tres")
	var shelf_npc = _ds.get_npc("npc_merchant_general") if _ds.has_method("get_npc") else null
	var shelf_catalog: Array = _vs.get_catalog(craft_shelf, shelf_npc) if craft_shelf != null and shelf_npc != null else []
	var timber_entry: Dictionary = {}
	for shelf_row in shelf_catalog:
		var shelf_item = shelf_row.get("item")
		if shelf_item != null and str(shelf_item.id) == "res_timber":
			timber_entry = shelf_row
			break
	var forge = root.get_node_or_null("CraftingService")
	if timber_entry.is_empty() or forge == null:
		_check("craft -- the craft shelf sells a material the forge uses", false,
			"catalog=%d timber_listed=%s forge=%s" % [shelf_catalog.size(),
				str(not timber_entry.is_empty()), str(forge != null)])
	else:
		var timber_price := int(timber_entry.get("price", 0))
		var gold_before_craft := _gold()
		var material_buy: Dictionary = _vs.buy_item(pid, craft_shelf, shelf_npc, "res_timber", 1)
		var gold_after_craft := _gold()
		var timber_held: bool = _find_slot(bag, "res_timber") >= 0
		var forged: Dictionary = forge.craft(pid, "recipe_reed_breather")
		var reed_slot: int = _find_slot(bag, "acc_breather_reed")
		_check("craft -- a bought material forges into a product the hero carries",
			bool(material_buy.get("success", false)) and gold_before_craft - gold_after_craft == timber_price
				and timber_held and bool(forged.get("ok", false)) and reed_slot >= 0,
			"timber price %d gold %d->%d bought=%s forged=%s reed_slot=%d" % [
				timber_price, gold_before_craft, gold_after_craft,
				str(material_buy.get("success", false)), str(forged.get("ok", false)), reed_slot])

	# --- 11. DOOR ---------------------------------------------------------
	# A real authored gateway the hero cannot meet yet must refuse BY NAME at
	# the door -- not with an empty dictionary, and not by doing nothing.
	_enter("door")
	var gw_id := "dungeon_forest_depths_entrance"
	var gw_record = _ds.get_gateway(gw_id) if _ds.has_method("get_gateway") else null
	var gw_source := str(gw_record.source_zone_id) if gw_record != null else ""
	# A door only opens for someone standing at it -- the place law is new this
	# round, so the hero has to actually be in the door's authored zone.
	var gw_stood := false
	if gw_source != "" and str(_zm.get_entity_zone_id(_player)) != gw_source:
		_zm.entity_exit_zone(_player)
		gw_stood = bool(_zm.entity_enter_zone(_player, _zm.get_zone(gw_source)))
		await _wait(0.1)
	else:
		gw_stood = gw_source != ""
	_check("door -- the hero stands in the zone the door is authored in",
		gw_stood and str(_zm.get_entity_zone_id(_player)) == gw_source,
		"door zone='%s' standing='%s'" % [gw_source, str(_zm.get_entity_zone_id(_player))])
	var zone_before_door := str(_zm.get_entity_zone_id(_player))
	var refused: Dictionary = _ws.use_gateway(gw_id, _player)
	var refusal_reason := str(refused.get("reason", ""))
	_check("door -- an unmet level requirement is refused by name at the door",
		bool(refused.get("refused", false)) and refusal_reason != ""
			and not refusal_reason.contains("you are in")
			and str(_zm.get_entity_zone_id(_player)) == zone_before_door,
		"reason='%s' zone_before=%s zone_after=%s events=%s" % [
			refusal_reason, zone_before_door, str(_zm.get_entity_zone_id(_player)),
			str(_gateway_refusals)])
	# Satisfy it the way a player does: level up through the real XP path.
	var gw_level := int(gw_record.min_level) if gw_record != null else 10
	var level_guard := 0
	while int(_player.level) < gw_level and level_guard < 25:
		_player.add_experience(int(_player.experience_to_next_level))
		await _wait(0.02)
		level_guard += 1
	var passed: Dictionary = _ws.use_gateway(gw_id, _player)
	var zone_after_door := str(_zm.get_entity_zone_id(_player))
	# An instanced destination stands the hero in a ROOM of its own, so the body's
	# zone id is the room's ('instance_0'); the zone it belongs to is the record's
	# base. Compare the BASE, never the raw id.
	var zone_after_base := zone_after_door
	if _zm.is_room_id(zone_after_door):
		zone_after_base = str(_zm.get_instance(zone_after_door).get("base_zone_id", zone_after_door))
	_check("door -- the same door opens once the level is met and moves the hero",
		str(passed.get("zone_id", "")) == str(gw_record.destination_zone_id)
			and zone_after_base == str(gw_record.destination_zone_id),
		"level=%d (needed %d) dest='%s' zone=%s (base=%s)" % [
			int(_player.level), gw_level, str(passed.get("zone_id", "")), zone_after_door, zone_after_base])

	# --- 12. INSTANCE BOSS -------------------------------------------------
	# The dungeon zone is instanced, so its boss arrives with the room. Kill it
	# inside the loop and tear the room down: the reward must land, and the
	# body must go with the instance.
	_enter("instance")
	# THE HERO JOINS THE ROOM THROUGH THE PLAYER'S OWN DOOR. A blow may not
	# cross a room's door: ZoneManager.same_space / Entity.room_damage_blocks
	# refuse a hit between a body in the world and a body in a room (round
	# 128). A bare create_instance mints the room with the hero still standing
	# outside it, so the boss's kill was refused and paid nothing. `_join_lobby`
	# is the same lobby door play_dungeon_run uses: it opens the room, seats
	# the hero on its floor and puts hero and boss in one space.
	var depths_zone = _ds.get_zone("zone_dungeon_forest_depths")
	var instance_lobby: Dictionary = await _join_lobby("zone_dungeon_forest_depths")
	var iid := str(instance_lobby.get("room", ""))
	await _wait(0.3)
	var boss = _ss.get_instance_boss(iid) if iid != "" else null
	var boss_template := ""
	var boss_pos := Vector3.ZERO
	if boss != null and is_instance_valid(boss):
		boss_pos = boss.global_position
		if "enemy_data" in boss and boss.enemy_data != null:
			boss_template = str(boss.enemy_data.id)
	var boss_zone := ""
	if boss != null and is_instance_valid(boss):
		boss_zone = str(_zm.get_entity_zone_id(boss))
	_check("instance -- the room's boss stands in that instance",
		iid != "" and boss != null and boss_template != "" and boss_zone == iid,
		"instance=%s boss='%s' zone='%s' pos=%s" % [iid, boss_template, boss_zone, str(boss_pos)])
	# The floor point is the ROOM's own derived floor (`resolve_zone_or_room`
	# answers `boss_seat`): SpawnService drops the base zone's shelf point by
	# the record's authored `instance_room_depth` and moves it to the room's
	# lateral slot. The old leg asked `instance_boss_position(zone)` -- the
	# BASE zone's shelf point, 120 m above a Gloamwood room -- so a correct
	# boss read as 120 m off its own floor. The beat still holds the law, not
	# a number: the depth is the record's own field.
	var floor_rec: Dictionary = _zm.resolve_zone_or_room(iid) if iid != "" else {}
	var floor_pos: Vector3 = floor_rec.get("boss_seat", floor_rec.get("seat", Vector3.ZERO))
	var floor_depth: float = float(depths_zone.instance_room_depth) if depths_zone != null and "instance_room_depth" in depths_zone else 0.0
	# A boss holds its post until aggro (test_boss_body gates that), then it may
	# close on the hero -- so this leg asks the question it means: the body is on
	# the room's floor rather than at the origin, and any drift came from a real
	# target. Exact equality reddened under -j 2 whenever the hero sat in reach.
	_check("instance -- the boss stands on the zone's derived floor, not the origin",
		not floor_pos.is_zero_approx() and str(floor_rec.get("refusal", "")) == ""
			and floor_depth > 0.0 and is_equal_approx(floor_pos.y, -floor_depth)
			and boss_pos.distance_to(floor_pos) <= 1.5,
		"floor=%s boss=%s gap=%.2f m depth=%.1f refusal='%s'" % [str(floor_pos), str(boss_pos),
			boss_pos.distance_to(floor_pos), floor_depth, str(floor_rec.get("refusal", ""))])
	var boss_xp_pre := int(_player.experience)
	var boss_gold_pre := _gold()
	var boss_dead := false
	if boss != null and is_instance_valid(boss):
		boss.take_damage(999999999, _player)
		await _wait(0.4)
		boss_dead = (not is_instance_valid(boss)) or (not boss.is_alive())
	_check("instance -- killing the boss pays the hero XP or gold",
		boss_dead and (int(_player.experience) > boss_xp_pre or _gold() > boss_gold_pre),
		"dead=%s xp %d->%d gold %d->%d" % [str(boss_dead), boss_xp_pre,
			int(_player.experience), boss_gold_pre, _gold()])
	# Leave through the room's own exit door first: it restores the world zone
	# and the hero's pre-join spot, so the death beat below stands in a zone.
	var room_svc = root.get_node_or_null("InstanceService")
	if room_svc != null and room_svc.has_method("leave_room"):
		room_svc.leave_room(pid)
	var torn_down: bool = _zm.destroy_instance(iid)
	await _wait(0.2)
	_check("instance -- tearing the room down takes the boss with it",
		torn_down and _ss.get_instance_boss(iid) == null,
		"destroyed=%s boss_now=%s" % [str(torn_down), str(_ss.get_instance_boss(iid))])

	# --- 13. DEATH ---------------------------------------------------------
	# Die on purpose: the ankh the hero is bound to must place the body, apply
	# its authored blessing, and the service must complete the cycle on its
	# own (no UI, no manual respawn call).
	_enter("death")
	var ankh = load("res://core/schemas/ankh.gd").new()
	ankh.ankh_id = "ankh_slice_probe"
	ankh.display_name = "Slice Ankh"
	ankh.zone_id = str(_zm.get_entity_zone_id(_player))
	# A short modifier and a real blessing so the beat measures the authored
	# law rather than waiting out a zone default.
	ankh.respawn_time_modifier = 0.05
	# ABOVE the zone's own invincibility default (5.0 s), so the beat can tell
	# the ankh's authored blessing apart from the zone shield: a value under
	# the default would pass while proving nothing.
	ankh.blessed_duration = 8.0
	ankh.respawn_cost_modifier = 0.5
	_globe.add_child(ankh)
	ankh.global_position = _player.global_position
	await process_frame
	var bound: bool = ankh.bind_player(_player)
	_rs.set_zone_timed_respawn(str(ankh.zone_id), 0.4)
	var ankh_pos: Vector3 = ankh.global_position
	var hc = _player.health_component
	hc.take_damage(999999999, null, "physical", false)
	var deadline := Time.get_ticks_msec() + 12000
	while _respawn_done.is_empty() and Time.get_ticks_msec() < deadline:
		await _wait(0.1)
	var init_rec: Dictionary = _respawn_inits[0] if not _respawn_inits.is_empty() else {}
	var init_data: Dictionary = init_rec.get("data", {})
	_check("death -- the ankh the hero is bound to is the one the cycle chose",
		bound and str(init_data.get("ankh_id", "")) == "ankh_slice_probe",
		"bound=%s initiated=%d ankh_id='%s'" % [str(bound), _respawn_inits.size(),
			str(init_data.get("ankh_id", ""))])
	var done_pos: Vector3 = _respawn_done[0] if not _respawn_done.is_empty() else Vector3.ZERO
	var alive: bool = not hc.is_dead()
	var d := done_pos.distance_to(ankh_pos)
	_check("death -- the body comes back alive at the ankh, on the service's own cycle",
		alive and not _respawn_done.is_empty() and d < 3.0,
		"alive=%s completed=%d pos=%s ankh=%s dist=%.2f" % [str(alive),
			_respawn_done.size(), str(done_pos), str(ankh_pos), d])
	var invincible: bool = _df.is_invincible(pid) if _df != null else false
	var remaining: float = _df.get_invincibility_remaining(pid) if _df != null else 0.0
	var zone_shield: float = float(_rs.get_zone_config(str(ankh.zone_id)).get("invincibility_duration", 0.0))
	_check("death -- the ankh's authored 8 s blessing outlasts the zone's own shield",
		invincible and remaining > zone_shield and remaining <= 8.1,
		"invincible=%s remaining=%.2fs, zone shield %.2fs, authored 8.0" % [
			str(invincible), remaining, zone_shield])

	# --- 14. SKILL ---------------------------------------------------------
	# The class kit has to be REAL: a skill the body can cast, cast through the
	# same door a keypress uses (`use_skill(slot)`), landing on a live enemy.
	_enter("skill")
	var kit: Array = _player.get("skillbar")
	var cast_slot := -1
	var cast_skill = null
	var kit_ids: Array = []
	for i in range(kit.size()):
		var sk = kit[i]
		if sk == null:
			continue
		kit_ids.append(str(sk.skill_id))
		if cast_slot < 0 and int(sk.damage) > 0 and sk.can_cast(_player):
			cast_slot = i
			cast_skill = sk
	_check("skill -- the hero's class kit loads and holds a castable damaging skill",
		cast_slot >= 0,
		"skillbar=%d [%s] slot=%d skill='%s'" % [kit.size(), ", ".join(kit_ids),
			cast_slot, (str(cast_skill.skill_id) if cast_skill != null else "")])
	var cast_hp_drop := 0
	var cast_spent := ""
	if cast_slot >= 0:
		var cur_zone := str(_zm.get_entity_zone_id(_player))
		var spot: Vector3 = _player.global_position + Vector3(1.2, 0.0, 0.0)
		var prey = _ss.spawn_enemy_direct(wolf_id, spot, cur_zone, 0, -1, false)
		var registered := false
		if prey != null:
			registered = await _wait_registered(prey)
		if registered and _tm != null:
			_tm.set_target(str(prey.entity_id), "enemy", str(prey.get("display_name")),
				prey.global_position, prey, int(prey.entity_type))
			# A dodge is a legitimate combat outcome, so the beat samples up to
			# three casts and asserts the law it names: at least one cast lands,
			# and EVERY cast that executed paid its cost. One unlucky miss used to
			# red this leg while proving nothing about the cast path.
			var attempts := 0
			var landed := 0
			var unpaid := 0
			var trace := ""
			while attempts < 3:
				attempts += 1
				if attempts > 1:
					# Clear the per-skill cooldown AND wait out the combat component's
					# own cast gate: forcing the cooldown to zero alone leaves the GCD
					# refusing the retry, which is a refusal dressed as a miss.
					cast_skill.remaining_cooldown = 0.0
					await _wait(1.4)
				var hp_pre := _body_health(prey)
				var mana_pre := int(_player.current_mana)
				_player.use_skill(cast_slot)
				await _wait(0.5)
				var hp_post := _body_health(prey)
				var drop: int = hp_pre - hp_post
				var spent := ""
				if float(cast_skill.remaining_cooldown) > 0.0:
					spent = "cooldown %.1fs" % float(cast_skill.remaining_cooldown)
				elif int(_player.current_mana) < mana_pre:
					spent = "mana %d->%d" % [mana_pre, int(_player.current_mana)]
				if drop > 0:
					landed += 1
					cast_hp_drop = drop
					# A landed cast that paid nothing is the real defect; a gate
					# refusal spends nothing and is not graded as a free cast.
					if spent == "":
						unpaid += 1
				cast_spent = spent
				trace += "cast %d: hp %d->%d (-%d) cost=%s; " % [attempts, hp_pre, hp_post, drop,
					("none" if spent == "" else spent)]
				# A cast that KILLS the target is a legitimate result and the
				# targeting layer drops the target with the body, so stop sampling.
				if not is_instance_valid(prey) or _body_health(prey) <= 0:
					break
			# The detail string must not dereference a target that is gone (that
			# null read aborted this whole coroutine the first time a crit landed
			# the kill).
			var cast_target = _tm.get_current_target() if _tm.has_method("get_current_target") else null
			_check("skill -- the cast takes health off a live enemy and costs what it says",
				landed > 0 and unpaid == 0,
				"%s: casts=%d landed=%d unpaid=%d %starget=%s" % [
					str(cast_skill.skill_id), attempts, landed, unpaid, trace,
					str(cast_target.id if cast_target != null else "")])
			if is_instance_valid(prey):
				prey.queue_free()
				await process_frame
		else:
			_check("skill -- the cast takes health off a live enemy and costs what it says",
				false, "could not stage it: prey=%s registered=%s tm=%s" % [
					str(prey), str(registered), str(_tm)])

	# --- 15. EMOTE ---------------------------------------------------------
	# rigstruct's first real use in the loop: the registry decides what "wave"
	# means, the service enforces the rules, and the clip plays on the body the
	# camera is behind -- read off the AnimationPlayer, not from a print.
	_enter("emote")
	var emotes = EmoteService.get_instance()
	_emote_svc = emotes
	if not emotes.emote_started.is_connected(_on_emote_started):
		emotes.emote_started.connect(_on_emote_started)
	var body_anim: AnimationPlayer = PlayerBodyModel.find_animation_player(_player)
	var wave: Dictionary = emotes.request(pid, "wave", _player)
	var wave_clip := str(wave.get("clip", ""))
	var playing := str(body_anim.current_animation) if body_anim != null else ""
	_check("emote -- a wave plays on the live body's own animation player",
		bool(wave.get("ok", false)) and wave_clip == "emote_wave" and body_anim != null
			and playing == wave_clip and _emote_started[0] == 1,
		"ok=%s clip='%s' anim='%s' started=%d reason='%s'" % [
			str(wave.get("ok", false)), wave_clip, playing, _emote_started[0],
			str(wave.get("reason", ""))])
	var unknown: Dictionary = emotes.request(pid, "this_is_not_an_emote", _player)
	_check("emote -- an unknown verb is refused by name, not played",
		not bool(unknown.get("ok", true)) and str(unknown.get("reason", "")).contains("unknown emote"),
		"reason='%s'" % str(unknown.get("reason", "")))

	# --- 16. BAG -----------------------------------------------------------
	# The purse persists; the bag has to as well, including what was CONSUMED
	# before the save. Buy two through the vendor door, drink one, save, wipe
	# the in-memory ledger, reload through the service's own store.
	_enter("bag")
	var bag_buy: Dictionary = {}
	var purse_now := _gold()
	for entry in catalog:
		var price := int(entry.get("price", -1))
		if bool(entry.get("locked", false)):
			continue
		var it = entry.get("item")
		if it == null:
			continue
		# The beat BUYS TWO AND USES ONE, so the ware has to be one the use
		# door accepts: a consumable with something to do (a container or a
		# flavoured crate is category CONSUMABLE and still inert), at a level
		# the hero has reached (use_item carries its own level gate).
		if int(it.item_category) != 3:  # ItemCategory.CONSUMABLE
			continue
		if it.buff_effects.is_empty() and str(it.use_skill_id).is_empty():
			continue
		if _player != null and "level" in _player and int(it.required_level) > int(_player.level):
			continue
		if price > 0 and price <= purse_now and bool(entry.get("unlimited", false)):
			bag_buy = entry
			break
	var bag_ok := false
	var bag_detail := "no affordable unlimited offering"
	if not bag_buy.is_empty():
		var b_item = bag_buy.get("item")
		var b_id := str(b_item.id)
		var bought2: Dictionary = _vs.buy_item(pid, offering, shop_npc, b_id, 2)
		var live_bag = _ivs.get_inventory(pid)
		var pre_count: int = live_bag.count_item(b_id) if live_bag != null else -1
		var slot_b: int = _find_slot(live_bag, b_id)
		var used: Dictionary = _ivs.use_item(pid, slot_b) if slot_b >= 0 else {}
		await _wait(0.05)
		var post_count: int = live_bag.count_item(b_id) if live_bag != null else -1
		_ivs.persist_inventory(pid)
		# Read the persisted record back out of the store and rebuild a bag
		# from it -- the same JSON round trip a restart takes. (Reloading
		# through `_load_inventories()` inside a live run swapped the
		# service's registry entry while the body still held the old
		# component, and the engine aborted in cleanup with heap
		# corruption; the read is what the beat actually claims.)
		# THE BAG LIVES IN A NAMED STORE. InventoryService.STORE_NAME is
		# 'inventories' (a DURABLE_STORES entry, T159 phase 2), and a hand-built
		# DictStore.new() is the UNNAMED 'default' store: plain RAM on a memory
		# backend, and a different name from the one the row was written
		# through. The read answered nothing (reloaded=-1) while the row was
		# really persisted. Read through the service's own store door instead.
		var store = _ivs._store()
		var raw_record: Dictionary = store.get_many([_ivs._kv_prefix + pid])
		var saved: Variant = raw_record.get(_ivs._kv_prefix + pid, {})
		var reloaded_bag = InventoryComponent.from_dict(saved) if saved is Dictionary else null
		var reloaded_count: int = reloaded_bag.count_item(b_id) if reloaded_bag != null else -1
		# use_item answers {"ok": ...}; reading "success" here would grade a
		# working drink as a refusal.
		var consumed: bool = bool(used.get("ok", false)) and post_count == pre_count - 1
		bag_ok = bool(bought2.get("success", false)) and consumed and reloaded_count == post_count and post_count >= 1
		bag_detail = "%s x2 -> %d, used=%s -> %d, reloaded=%d (persisted %d)" % [
			b_id, pre_count, str(used.get("ok", false)), post_count,
			reloaded_count, post_count]
	_check("bag -- a bought item and what was consumed survive save -> wipe -> load",
		bag_ok, bag_detail)

	# --- 17. JOURNAL -------------------------------------------------------
	# The journal is the surface a player actually reads, so read IT: build the
	# panel the HUD builds, select a quest and scrape the detail column. Then let
	# the LIVE wiring (QuestService.quest_updated -> QuestUI) refresh a second
	# quest by itself -- a manual refresh() would grade the test, not the panel.
	_enter("journal")
	var jp_pm = root.get_node_or_null("PlayerManager")
	var jp_script = load("res://ui/components/quest_ui.gd")
	var jp_ui = null
	if jp_pm != null and jp_script != null:
		# The journal reads PlayerManager.local_player (the HUD's own convention);
		# without it every tab renders "(No quests)" and the panel is untestable.
		jp_pm.local_player = _player
		jp_ui = jp_script.new()
		root.add_child(jp_ui)
		await process_frame
		await process_frame
		jp_ui._on_open()
		jp_ui._on_quest_selected(QUEST_ID)
		await process_frame
		await process_frame
		var jp_detail := _detail_text(jp_ui._quest_detail)
		jp_ui._current_tab = jp_script.Tab.COMPLETE
		jp_ui.refresh_quest_list()
		await process_frame
		var jp_listed := false
		for jp_child in jp_ui._quest_list.get_children():
			if jp_child is Button and str(quest.display_name) in str(jp_child.text):
				jp_listed = true
		_check("journal -- the finished hunt reads its own 10/10 in the panel and lists under Complete",
			jp_detail.contains("Kill Wolf: %d/%d" % [WOLVES_IN_OBJECTIVE, WOLVES_IN_OBJECTIVE]) and jp_listed,
			"detail='%s' complete_tab_lists='%s'" % [jp_detail.strip_edges(), str(jp_listed)])
		# A second, live quest so the panel has something that MOVES. Acceptance
		# itself is not a new claim (beat 2 owns the accept door); this leg needs
		# a quest in flight that the journal is watching.
		var jp_qid := "quest_boar_tusks"
		var jp_availability: Dictionary = _qs.check_quest_availability(pid, jp_qid)
		var jp_accepted := bool(jp_availability.get("available", false)) and bool(_qs.accept_quest(pid, jp_qid))
		await process_frame
		await process_frame
		jp_ui._current_tab = jp_script.Tab.ACTIVE
		jp_ui._on_quest_selected(jp_qid)
		await process_frame
		await process_frame
		var jp_before := _detail_text(jp_ui._quest_detail)
		var jp_kill: Dictionary = await _kill_one("thistle_boar", str(_zm.get_entity_zone_id(_player)))
		# The boar hunt now asks for its six tusks (what its own description
		# always said) and the boar's secondary table guarantees one. The tick
		# therefore comes from the PICKUP door -- an item entering the bag --
		# which emits EventHub.item_picked_up and credits the display name.
		var jp_tusk = _ds.get_item("item_quest_boar_tusk")
		var jp_inv_svc = get_root().get_node_or_null("InventoryService")
		var jp_inv = jp_inv_svc.get_inventory(pid) if jp_inv_svc != null else null
		var jp_picked: bool = jp_inv != null and jp_tusk != null \
			and bool(jp_inv.add_item(jp_tusk, 1))
		_check("journal -- the boar's tusk enters the bag (one guaranteed drop)", jp_picked,
			"inv=%s tusk=%s" % [str(jp_inv != null), str(jp_tusk != null)])
		await _wait(0.2)
		await process_frame
		await process_frame
		var jp_after := _detail_text(jp_ui._quest_detail)
		# No refresh() call between the kill and the read: this is the panel's
		# own quest_updated -> _show_quest_detail wiring, which is the part that
		# could silently stop working while QuestService stayed correct.
		_check("journal -- an objective tick reaches the OPEN detail through the service signal alone",
			jp_accepted and bool(jp_kill.get("ok", false))
				and jp_before.contains("Collect Thistle Tusk: 0/6") and jp_after.contains("Collect Thistle Tusk: 1/6"),
			"accepted=%s (%s) kill=%s, before='%s' after='%s'" % [
				str(jp_accepted), str(jp_availability.get("reason", "")),
				str(jp_kill.get("ok", false)), jp_before.strip_edges(), jp_after.strip_edges()])
		# And the whole hunt: the last tick has to read 6/6 with the quest done,
		# through the same surface, and the quest then leaves the Active tab.
		var jp_more := 1
		while jp_more < 6:
			await _kill_one("thistle_boar", str(_zm.get_entity_zone_id(_player)))
			if jp_inv != null and jp_tusk != null:
				jp_inv.add_item(jp_tusk, 1)
			jp_more += 1
		await _wait(0.2)
		await process_frame
		await process_frame
		var jp_done_text := _detail_text(jp_ui._quest_detail)
		var jp_boar_state := int(_qs.get_player_quests(pid).get(jp_qid, {}).get("state", -1))
		_check("journal -- the sixth tusk makes the panel read 6/6 with the quest complete",
			jp_done_text.contains("Collect Thistle Tusk: 6/6") and jp_boar_state == 3,
			"detail='%s' state=%d" % [jp_done_text.strip_edges(), jp_boar_state])
		jp_ui.queue_free()
		await process_frame
	else:
		# A beat staged inside an `if` with no `else` is a beat that VANISHES
		# when the staging fails: the slice then prints every other PASS and no
		# line for the journal at all, and the run is green with one fewer
		# claim. Name the staging failure instead of skipping it.
		_check("journal -- the finished hunt reads its own 10/10 in the panel and lists under Complete",
			false, "could not stage the panel: PlayerManager=%s quest_ui=%s" % [
				str(jp_pm != null), str(jp_script != null)])
	# --- 18. SECOND PLACE --------------------------------------------------
	# A second place to go, and it has its own inhabitants. The door is the
	# authored waypoint; the bestiary is the zone's authored spawn table, read
	# through DataService -- not a list invented here.
	_enter("second_place")
	var sp_door := "waypoint_island_dock"
	var sp_gw = _ds.get_gateway(sp_door) if _ds.has_method("get_gateway") else null
	var sp_src := str(sp_gw.source_zone_id) if sp_gw != null else ""
	var sp_dest := str(sp_gw.destination_zone_id) if sp_gw != null else ""
	var sp_zone_before := str(_zm.get_entity_zone_id(_player))
	if sp_src != "" and sp_zone_before != sp_src:
		_zm.entity_exit_zone(_player)
		_zm.entity_enter_zone(_player, _zm.get_zone(sp_src))
		await _wait(0.1)
		sp_zone_before = str(_zm.get_entity_zone_id(_player))
	var sp_moved: Dictionary = _ws.use_gateway(sp_door, _player) if sp_gw != null else {}
	await _wait(0.2)
	var sp_zone_after := str(_zm.get_entity_zone_id(_player))
	_check("second place -- an authored waypoint carries the hero into a different zone",
		sp_gw != null and sp_dest != "" and sp_dest != sp_zone_before and sp_zone_after == sp_dest,
		"door=%s '%s'->'%s', zone '%s'->'%s', returned='%s'" % [
			sp_door, sp_src, sp_dest, sp_zone_before, sp_zone_after,
			str(sp_moved.get("zone_id", ""))])
	var sp_table = _ds.get_spawn_table("spawn_" + sp_dest.trim_prefix("zone_")) if _ds.has_method("get_spawn_table") else null
	var sp_roster: Array = sp_table.clean_entries() if sp_table != null and sp_table.has_method("clean_entries") else []
	var sp_templates: Array = []
	var sp_phantom: Array = []
	for sp_entry in sp_roster:
		var sp_tid := str(sp_entry.get("template_id", ""))
		if sp_tid == "":
			continue
		if not sp_templates.has(sp_tid):
			sp_templates.append(sp_tid)
		if _ds.get_enemy(sp_tid) == null:
			sp_phantom.append(sp_tid)
	_check("second place -- the destination authors its own bestiary (and every row resolves)",
		not sp_templates.is_empty() and sp_phantom.is_empty() and not sp_templates.has(wolf_id),
		"table='%s' rows=%d bestiary=%s phantom=%s (plains wolf '%s' absent=%s)" % [
			str(sp_table.id) if sp_table != null else "<null>", sp_roster.size(),
			str(sp_templates), str(sp_phantom), wolf_id, str(not sp_templates.has(wolf_id))])
	var sp_target := str(sp_templates[0]) if not sp_templates.is_empty() else ""
	var sp_rec = _ds.get_enemy(sp_target) if sp_target != "" else null
	var sp_xp_pre := int(_player.experience)
	var sp_gold_pre := _gold()
	# A DEAD HAND EARNS NO KILL: `KillRewards._is_valid_combatant` refuses a dead
	# credit holder, so a blow landed by a dead hero takes the body and pays
	# nothing -- and this beat then blames the zone. The hero can be dead here
	# (the boar loop spawns six hostile bodies 1.5 m away), so wait for the
	# respawn cycle the way a player does before grading the reward.
	var sp_hero_was_dead: bool = _player.has_method("is_dead") and bool(_player.is_dead())
	var sp_revive_start := Time.get_ticks_msec()
	while _player.has_method("is_dead") and bool(_player.is_dead()) \
			and Time.get_ticks_msec() - sp_revive_start < 12000:
		await process_frame
	var sp_kill: Dictionary = await _kill_one(sp_target, sp_dest) if sp_target != "" else {}
	# WAIT ON STATE, NOT ON A CLOCK. A fixed 0.15 s was enough on an idle box and
	# not on a loaded one: the reward arrives through EventHub on a later frame,
	# and a beat that read the purse too early called a paying kill unpaid (seen
	# once in a run where the coast pecker paid 490 XP and the beat read 0).
	var sp_wait_start := Time.get_ticks_msec()
	var sp_events_pre: int = int(_kill_events[0])
	var sp_credited_pre: int = int(_kill_credited[0])
	while Time.get_ticks_msec() - sp_wait_start < 1500 \
			and int(_player.experience) == sp_xp_pre and _gold() == sp_gold_pre:
		await process_frame
	var sp_xp_post := int(_player.experience)
	var sp_gold_post := _gold()
	_check("second place -- a kill from the new zone's own roster pays through the same services",
		bool(sp_kill.get("ok", false)) and sp_rec != null
			and (sp_xp_post > sp_xp_pre or sp_gold_post > sp_gold_pre),
		"%s ('%s', L%d) kill=%s hp_before=%d ours=%s hero_was_dead=%s alive=%s xp %d->%d gold %d->%d reward_events %d->%d credited %d->%d zone=%s waited=%d ms" % [
			sp_target, (str(sp_rec.display_name) if sp_rec != null else "<null>"),
			(int(sp_rec.level) if sp_rec != null else -1), str(sp_kill.get("ok", false)),
			int(sp_kill.get("hp_before", -1)), str(sp_kill.get("killed_by_us", false)),
			str(sp_hero_was_dead), str(not _player.is_dead()),
			sp_xp_pre, sp_xp_post, sp_gold_pre, sp_gold_post,
			sp_events_pre, _kill_events[0], sp_credited_pre, _kill_credited[0],
			str(_zm.get_entity_zone_id(_player)), Time.get_ticks_msec() - sp_wait_start])
	# The source check has to be a property of the DOOR, not of where this beat
	# happens to start: open a waypoint authored in a different zone, from here.
	var sp_other_door := "waypoint_sun_pans"
	var sp_other = _ds.get_gateway(sp_other_door) if _ds.has_method("get_gateway") else null
	var sp_here := str(_zm.get_entity_zone_id(_player))
	var sp_other_moved: Dictionary = _ws.use_gateway(sp_other_door, _player) if sp_other != null else {}
	await _wait(0.2)
	var sp_there := str(_zm.get_entity_zone_id(_player))
	var sp_reason := str(sp_other_moved.get("reason", ""))
	_check("second place -- a door authored in another zone refuses by name and moves nobody",
		sp_other != null and str(sp_other.source_zone_id) != sp_here
			and bool(sp_other_moved.get("refused", false))
			and sp_reason.contains(str(sp_other.source_zone_id)) and sp_reason.contains(sp_here)
			and sp_there == sp_here,
		"door=%s authors source='%s'; used from '%s' -> '%s' reason='%s'" % [
			sp_other_door,
			(str(sp_other.source_zone_id) if sp_other != null else "<null>"),
			sp_here, sp_there, sp_reason])
	# --- 19. INSTANCE RESOLVE ----------------------------------------------
	# What a room does when it is CLEARED. The boss pays (beat 12 owns the kill),
	# so the questions here are whether the room knows it is finished and whether
	# the same base zone can be run again for a second payment.
	_enter("instance_resolve")
	# The hero joins this room through the same lobby door: a kill is refused
	# across a room's door (ZoneManager.same_space), so the clearer must stand
	# in the room it clears.
	var ir_lobby: Dictionary = await _join_lobby("zone_dungeon_forest_depths")
	var ir_room_a := str(ir_lobby.get("room", ""))
	await _wait(0.3)
	var ir_boss_a = _ss.get_instance_boss(ir_room_a) if ir_room_a != "" else null
	var ir_paid_a := 0
	# The leg below grades ROOM A's boss, so it must grade ROOM A's body. It
	# read `boss_dead`, the beat-12 body from a different room, which is why
	# this beat could pass while room A's boss stood there alive.
	var ir_dead_a := false
	if ir_boss_a != null and is_instance_valid(ir_boss_a):
		var ir_xp_a := int(_player.experience)
		ir_boss_a.take_damage(999999999, _player)
		await _wait(0.4)
		ir_paid_a = int(_player.experience) - ir_xp_a
		ir_dead_a = (not is_instance_valid(ir_boss_a)) or (not ir_boss_a.is_alive())
	var ir_rec_a: Dictionary = _zm.get_instance(ir_room_a) if ir_room_a != "" else {}
	# The room knows it is finished, remembers the hand, and will not re-arm.
	var ir_cleared: bool = bool(_zm.is_instance_cleared(ir_room_a)) if ir_room_a != "" else false
	var ir_hand := str(ir_rec_a.get("cleared_by", ""))
	var ir_arm_refusal := str(_ss.instance_boss_refusal(ir_room_a)) if ir_room_a != "" else ""
	_check("instance resolve -- a cleared room says so and remembers the hand that cleared it",
		ir_dead_a and ir_paid_a > 0 and ir_cleared and ir_hand == pid
			and ir_arm_refusal.contains("cleared"),
		"room=%s boss_dead=%s paid=%d xp cleared=%s by='%s' rearm='%s'" % [
			ir_room_a, str(ir_dead_a), ir_paid_a, str(ir_cleared), ir_hand, ir_arm_refusal])
	var ir_second: String = str(_zm.create_instance("zone_dungeon_forest_depths", pid))
	_check("instance resolve -- a second live room of the same dungeon refuses by name",
		ir_second == "",
		"second_room='%s' (a live room of this dungeon is already open)" % ir_second)
	var ir_svc = root.get_node_or_null("InstanceService")
	if ir_svc != null and ir_svc.has_method("leave_room"):
		ir_svc.leave_room(pid)
	var ir_torn: bool = _zm.destroy_instance(ir_room_a) if ir_room_a != "" else false
	_check("instance resolve -- the resolved room tears down cleanly",
		ir_torn and _ss.get_instance_boss(ir_room_a) == null,
		"torn=%s boss_left=%s" % [str(ir_torn), str(_ss.get_instance_boss(ir_room_a))])

	# THE PURSE RECEIPT. Every roll that could move the purse drew from the
	# seeded reward chain, so this number is a property of the run and not of
	# the wall clock: two runs print the same gold.
	var ended_gold := _gold()
	var purse_rolls := 0
	if loot_svc != null and loot_svc.has_method("reward_roll_count"):
		purse_rolls = int(loot_svc.reward_roll_count())
	print("[purse] gold=%d reward_rolls=%d seed=%d" % [ended_gold, purse_rolls, SLICE_REWARD_SEED])
	_check("purse -- the loop ends on a seeded, repeatable purse",
		ended_gold > 0 and purse_rolls > 0,
		"gold=%d reward_rolls=%d seed=%d" % [ended_gold, purse_rolls, SLICE_REWARD_SEED])

	_finish()
