## Regression test: the errand credit bridges (round 108).
##
## The last three objective types had NO event to count, so a quest that used
## one could not be offered at all. Each now rides a REAL door in the tree that
## ErrandService owns (`core/services/errand_service.gd`), and this receipt
## names the gate for each type:
##
##   DELIVER  GATE: the NPC hand-over door. `NPCEntity.on_interact(player)` on
##            npc_herbalist_village calls `ErrandService.try_deliver`, which
##            takes the authored parcel ("item_id": "item_brass_fitting") out of
##            the player's bag and emits `delivery_made` -> QuestService
##            credits DELIVER for the target npc id.
##   ESCORT   GATE: the EscortPost E-press + the frame walk. A live EscortPost
##            placed from the errands catalog answers `try_interact(player)`
##            (the E door) with `ErrandService.begin_escort`; each `tick` the
##            carrier follows the player and reaching the catalog destination
##            emits `escort_completed` -> QuestService credits ESCORT.
##   DEFEND   GATE: the DefendSite wake + the hold tick. A live DefendSite
##            placed from the same catalog answers `try_interact(player)` with
##            `ErrandService.wake_site`; every whole second inside the row's
##            radius emits `defend_ticked` -> QuestService credits DEFEND;
##            stepping out pauses the hold, the last second completes it, and
##            a second wake is refused "already_stabilized".
##
## Data contracts under test (authored in game/data):
##   data/balance/errands.tres          the errand rows (valid, zones resolve)
##   quest_bridge_deliver.tres          DELIVER target npc_herbalist_village + item_id
##   quest_bridge_escort.tres           ESCORT  target errand_escort_seed_carrier
##   quest_bridge_defend.tres           DEFEND  target errand_defend_haven_stone x15
##
## Run: godot --headless --path . --script res://tests/test_quest_errand_bridges.gd

extends SceneTree

const PLANET_RADIUS: float = 20000.0

var _passed: int = 0
var _failed: int = 0


class Body extends Node3D:
	var entity_id: String = ""


func _init() -> void:
	call_deferred("_run")


func _ok(msg: String) -> void:
	_passed += 1
	print("  [OK] ", msg)


func _fail(msg: String) -> void:
	_failed += 1
	print("  [FAIL] ", msg)


func _check(cond: bool, ok_msg: String, fail_msg: String) -> void:
	if cond:
		_ok(ok_msg)
	else:
		_fail(fail_msg)


func _finish() -> void:
	print("--- QUEST ERRAND BRIDGES: %d passed, %d failed ---" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


func _objective_current(qs, pid: String, quest_id: String, objective_id: String) -> int:
	var prog: Dictionary = qs.get_quest_progress(pid, quest_id)
	for o in (prog.get("objectives", []) as Array):
		if str(o.get("id", "")) == objective_id:
			return int(o.get("current", -1))
	return -1


func _quest_state(qs, pid: String, quest_id: String) -> int:
	var prog: Dictionary = qs.get_quest_progress(pid, quest_id)
	return int(prog.get("state", -1))


func _make_body(root_node: Node, pid: String) -> Body:
	var body := Body.new()
	body.entity_id = pid
	body.add_to_group("players")
	root_node.add_child(body)
	return body


## A point `meters` of arc away from `from` along the shell (radially, so it is
## never near the escort destination unless that is where we aim).
func _arc_step(from: Vector3, toward: Vector3, meters: float) -> Vector3:
	# slerp's weight is a FRACTION of the arc between the two directions.
	var a: Vector3 = from.normalized()
	var b: Vector3 = toward.normalized()
	var arc: float = a.angle_to(b) * PLANET_RADIUS
	if arc <= 0.001:
		return b * PLANET_RADIUS
	return a.slerp(b, clampf(meters / arc, 0.0, 1.0)) * PLANET_RADIUS


func _run() -> void:
	var root_node := get_root()
	var qs = root_node.get_node_or_null("QuestService")
	var es = root_node.get_node_or_null("ErrandService")
	var inv_svc = root_node.get_node_or_null("InventoryService")
	var ds = root_node.get_node_or_null("DataService")
	if qs == null or es == null or inv_svc == null or ds == null:
		_fail("an autoload is missing (QuestService=%s ErrandService=%s InventoryService=%s DataService=%s)" % [
			str(qs != null), str(es != null), str(inv_svc != null), str(ds != null)])
		_finish()
		return
	_ok("autoloads present (QuestService, ErrandService, InventoryService, DataService)")

	# --- The catalog is authored data, not code -----------------------------
	var catalog = ds.get_errand_catalog()
	if catalog == null:
		_fail("data/balance/errands.tres did not load as a valid ErrandCatalogData")
		_finish()
		return
	_ok("errand catalog loads (%d row(s))" % catalog.rows.size())
	var bad_zones: Array = []
	for rid in catalog.ids():
		var row: Dictionary = catalog.find(str(rid))
		if ds.get_zone(str(row.get("zone_id", ""))) == null:
			bad_zones.append(str(rid))
	_check(bad_zones.is_empty(),
		"every errand row's zone_id resolves in data/zones",
		"errand rows naming a phantom zone: %s" % ", ".join(bad_zones))
	var escort_row: Dictionary = ds.get_errand("errand_escort_seed_carrier")
	var defend_row: Dictionary = ds.get_errand("errand_defend_haven_stone")
	_check(str(escort_row.get("kind", "")) == "escort" and str(defend_row.get("kind", "")) == "defend",
		"catalog carries the escort row and the defend row",
		"catalog rows missing: escort=%s defend=%s" % [str(escort_row), str(defend_row)])

	# --- Deferred connects (ErrandService is a later autoload) --------------
	await process_frame
	_check(es.delivery_made.is_connected(qs._on_delivery_made_for_quest),
		"DELIVER bridge connected (ErrandService.delivery_made)",
		"DELIVER bridge NOT connected")
	_check(es.escort_completed.is_connected(qs._on_escort_completed_for_quest),
		"ESCORT bridge connected (ErrandService.escort_completed)",
		"ESCORT bridge NOT connected")
	_check(es.defend_ticked.is_connected(qs._on_defend_ticked_for_quest),
		"DEFEND bridge connected (ErrandService.defend_ticked)",
		"DEFEND bridge NOT connected")
	for t in [qs.QuestData.ObjectiveType.ESCORT, qs.QuestData.ObjectiveType.DEFEND,
			qs.QuestData.ObjectiveType.DELIVER]:
		_check(qs.is_objective_type_bridged(int(t)) and qs.objective_type_refusal(int(t)) == "",
			"%s is declared bridged and not refused" % qs.objective_type_name(int(t)),
			"%s is NOT bridged" % qs.objective_type_name(int(t)))
	var enum_members := 0
	for key in qs.QuestData.ObjectiveType:
		enum_members += 1
	_check(qs.BRIDGED_OBJECTIVE_TYPES.size() == enum_members,
		"all %d enum objective types are bridged" % enum_members,
		"bridged list has %d entries, enum has %d" % [qs.BRIDGED_OBJECTIVE_TYPES.size(), enum_members])

	# Freeze the frame clock: this receipt drives tick() by hand.
	es.reset_for_test()

	# --- E-press in reach uses the globe body's own 4 m law ------------------
	var VP = load("res://entities/village_props.gd")
	var holder := Node3D.new()
	holder.name = "ErrandWorldFixture"
	root_node.add_child(holder)
	VP.build_errand_sites(holder, PLANET_RADIUS, 0.0, func(_d): return 0.0, catalog.rows)
	var post: Node3D = holder.get_node_or_null("Errand_escort_seed_carrier")
	var site: Node3D = holder.get_node_or_null("Errand_defend_haven_stone")
	_check(post != null and post.is_in_group("escort_posts"),
		"the escort row builds a live EscortPost in group \"escort_posts\"",
		"escort post did not build from the catalog row")
	_check(site != null and site.is_in_group("defend_sites"),
		"the defend row builds a live DefendSite in group \"defend_sites\"",
		"defend site did not build from the catalog row")
	_check(not root_node.get_tree().get_nodes_in_group("errand_destinations").is_empty(),
		"the escort row marks its destination with a ring",
		"escort destination ring did not build")
	if post == null or site == null:
		_finish()
		return
	_check(post.global_position.distance_to(es.site_point("errand_escort_seed_carrier")) <= 1.0,
		"the live EscortPost stands on the seat ErrandService measures from",
		"EscortPost at %s, ErrandService seat at %s" % [
			str(post.global_position), str(es.site_point("errand_escort_seed_carrier"))])
	_check(site.global_position.distance_to(es.site_point("errand_defend_haven_stone")) <= 1.0,
		"the live DefendSite stands on the seat ErrandService measures from",
		"DefendSite at %s, ErrandService seat at %s" % [
			str(site.global_position), str(es.site_point("errand_defend_haven_stone"))])

	# ========================================================================
	# DELIVER -- GATE: the NPC hand-over door (NPCEntity.on_interact)
	# ========================================================================
	print("  --- DELIVER gate: NPC hand-over door ---")
	var dpid := "errand_deliver_tester"
	qs.load_player_quests(dpid)
	var InvComp = load("res://core/components/inventory_component.gd")
	var dbag = InvComp.new()
	dbag.set_owner_id(dpid)
	inv_svc.register_inventory(dpid, dbag)
	var dbody := _make_body(root_node, dpid)
	_check(qs.accept_quest(dpid, "quest_bridge_deliver"),
		"quest_bridge_deliver is offered and accepts (DELIVER gate is open)",
		"quest_bridge_deliver did not accept: %s" % str(qs.last_refusal))
	var pending: Dictionary = qs.pending_delivery(dpid, "npc_herbalist_village")
	_check(str(pending.get("item_id", "")) == "item_brass_fitting"
			and str(pending.get("quest_id", "")) == "quest_bridge_deliver",
		"pending_delivery names the authored parcel item_brass_fitting for the receiving NPC",
		"pending_delivery returned %s" % str(pending))
	_check(qs.pending_delivery(dpid, "npc_village_elder").is_empty(),
		"pending_delivery is empty for a different NPC",
		"pending_delivery matched the wrong NPC")

	# The live NPC entity for the receiving NPC (the same door a press opens).
	var npc_script: GDScript = load("res://core/entities/npc_entity.gd")
	var herbalist = npc_script.new()
	herbalist.name = "ErrandFixtureHerbalist"
	herbalist.set("entity_id", "npc_herbalist_village")
	herbalist.set("npc_data", ds.get_npc("npc_herbalist_village"))
	root_node.add_child(herbalist)
	herbalist.set_physics_process(false)
	herbalist.set_process(false)
	herbalist.set_process_unhandled_input(false)

	# Empty bag: the door refuses and NOTHING is credited.
	var refused: Dictionary = es.try_deliver(dpid, "npc_herbalist_village")
	_check(not bool(refused.get("ok", false)) and str(refused.get("reason", "")) == "missing_item",
		"hand-over without the parcel is refused \"missing_item\"",
		"hand-over without the parcel: %s" % str(refused))
	herbalist.on_interact(dbody)
	_check(_objective_current(qs, dpid, "quest_bridge_deliver", "hand_the_fitting") == 0,
		"a press on the NPC with an empty bag does not tick the DELIVER objective",
		"DELIVER ticked without the parcel")

	# With the parcel: the REAL press door (NPCEntity.on_interact) hands it over.
	dbag.add_item(ds.get_item("item_brass_fitting"), 1)
	herbalist.on_interact(dbody)
	_check(_objective_current(qs, dpid, "quest_bridge_deliver", "hand_the_fitting") == 1,
		"NPCEntity.on_interact handed the parcel over and ticked DELIVER 1/1",
		"DELIVER objective after the hand-over: %d" % _objective_current(qs, dpid, "quest_bridge_deliver", "hand_the_fitting"))
	_check(int(dbag.count_item("item_brass_fitting")) == 0,
		"the handed-over parcel left the bag (count 0)",
		"the parcel is still in the bag (count %d)" % int(dbag.count_item("item_brass_fitting")))
	_check(_quest_state(qs, dpid, "quest_bridge_deliver") == qs.QuestData.QuestState.COMPLETE,
		"quest_bridge_deliver reaches COMPLETE on the hand-over",
		"quest_bridge_deliver state=%d, expected COMPLETE" % _quest_state(qs, dpid, "quest_bridge_deliver"))
	_check(qs.pending_delivery(dpid, "npc_herbalist_village").is_empty(),
		"pending_delivery is empty after the parcel is handed over",
		"pending_delivery still holds the finished objective")
	var again: Dictionary = es.try_deliver(dpid, "npc_herbalist_village")
	_check(str(again.get("reason", "")) == "nothing_to_deliver",
		"a second hand-over with nothing pending is refused \"nothing_to_deliver\"",
		"a second hand-over returned %s" % str(again))

	# ========================================================================
	# ESCORT -- GATE: the EscortPost E-press + the frame walk
	# ========================================================================
	print("  --- ESCORT gate: EscortPost E-press + walk ---")
	es.reset_for_test()
	var epid := "errand_escort_tester"
	qs.load_player_quests(epid)
	var ebody := _make_body(root_node, epid)
	ebody.global_position = es.site_point("errand_escort_seed_carrier")
	_check(qs.accept_quest(epid, "quest_bridge_escort"),
		"quest_bridge_escort is offered and accepts (ESCORT gate is open)",
		"quest_bridge_escort did not accept: %s" % str(qs.last_refusal))
	_check(_quest_state(qs, epid, "quest_bridge_escort") == qs.QuestData.QuestState.IN_PROGRESS,
		"quest_bridge_escort is IN_PROGRESS after accept",
		"quest_bridge_escort is not IN_PROGRESS (%d)" % _quest_state(qs, epid, "quest_bridge_escort"))

	# Too far from the post: the E door refuses, nothing starts, nothing ticks.
	var post_pos: Vector3 = post.global_position
	var far_spot: Vector3 = _arc_step(post_pos, Vector3(0, 1, 0), 40.0)
	ebody.global_position = far_spot
	var far_press: Dictionary = post.try_interact(ebody)
	_check(not bool(far_press.get("ok", false)) and str(far_press.get("reason", "")) == "too_far",
		"an E-press on the post from 40 m away is refused \"too_far\"",
		"far E-press on the post returned %s" % str(far_press))
	_check(es.active_escort(epid).is_empty() and _objective_current(qs, epid, "quest_bridge_escort", "walk_the_carrier") == 0,
		"no walk starts and ESCORT stays 0/1 on a refused press",
		"a refused press started a walk or ticked ESCORT")

	# In reach: the live post's E-press (try_interact) starts the walk.
	ebody.global_position = post_pos
	var start_press: Dictionary = post.try_interact(ebody)
	_check(bool(start_press.get("ok", false)) and not es.active_escort(epid).is_empty(),
		"the live EscortPost E-press started the walk (active_escort set)",
		"in-reach E-press on the post returned %s" % str(start_press))
	_check(_objective_current(qs, epid, "quest_bridge_escort", "walk_the_carrier") == 0,
		"starting the walk alone does not tick ESCORT (the arrival is the credit)",
		"ESCORT ticked before the carrier arrived")

	# Walk to the destination: each tick the player leads ~3 m of arc and the
	# carrier body follows at its own speed (6 m/s * 0.5 s = 3 m).
	var dest: Vector3 = es.escort_destination("errand_escort_seed_carrier")
	_check(dest.distance_to(es.site_point("errand_escort_seed_carrier")) > 20.0,
		"the escort destination is a real walk from the post (%.1f m)" % dest.distance_to(post_pos),
		"escort destination is on top of the post")
	_check(dest.distance_to(holder.get_node("Errand_escort_seed_carrier_Destination").global_position) <= 1.0,
		"the destination ring stands on the seat ErrandService completes at",
		"destination ring at %s, ErrandService destination at %s" % [
			str(holder.get_node("Errand_escort_seed_carrier_Destination").global_position), str(dest)])
	var steps := 0
	while not es.active_escort(epid).is_empty() and steps < 400:
		steps += 1
		var cur_post: Vector3 = post.global_position
		ebody.global_position = _arc_step(cur_post, dest, 3.0)
		es.tick(0.5)
	_check(es.active_escort(epid).is_empty() and steps < 400,
		"the walk reaches the destination in %d tick(s)" % steps,
		"the walk never completed (still active after %d ticks)" % steps)
	_check(_objective_current(qs, epid, "quest_bridge_escort", "walk_the_carrier") == 1,
		"arriving with the carrier ticked ESCORT 1/1",
		"ESCORT objective after the walk: %d" % _objective_current(qs, epid, "quest_bridge_escort", "walk_the_carrier"))
	_check(_quest_state(qs, epid, "quest_bridge_escort") == qs.QuestData.QuestState.COMPLETE,
		"quest_bridge_escort reaches COMPLETE on the arrival",
		"quest_bridge_escort state=%d, expected COMPLETE" % _quest_state(qs, epid, "quest_bridge_escort"))
	_check(bool(post.call("is_delivered")),
		"the EscortPost marks itself delivered after the walk",
		"the EscortPost did not mark itself delivered")

	# Leaving the carrier behind breaks the walk and credits nothing.
	var lpid := "errand_leash_tester"
	qs.load_player_quests(lpid)
	var lbody := _make_body(root_node, lpid)
	lbody.global_position = post.global_position
	qs.accept_quest(lpid, "quest_bridge_escort")
	var leash_press: Dictionary = post.try_interact(lbody)
	_check(bool(leash_press.get("ok", false)), "a second walker can start the same post (repeatable)",
		"the delivered post refused a new walk: %s" % str(leash_press))
	# GDScript lambdas capture locals by value: collect the reason in an Array.
	var failed_box: Array = []
	var on_fail := func(_p, _e, reason): failed_box.append(str(reason))
	es.escort_failed.connect(on_fail)
	# Away from BOTH the carrier and the destination (the carrier now waits at
	# the destination, so stepping toward the destination would complete it).
	lbody.global_position = _arc_step(dest, Vector3(0, 1, 0), 30.0)
	es.tick(0.5)
	if es.escort_failed.is_connected(on_fail):
		es.escort_failed.disconnect(on_fail)
	_check(es.active_escort(lpid).is_empty() and failed_box == ["left_behind"],
		"leaving the carrier behind breaks the walk (escort_failed \"left_behind\")",
		"leash leg: active=%s reasons=%s" % [str(not es.active_escort(lpid).is_empty()), str(failed_box)])
	_check(_objective_current(qs, lpid, "quest_bridge_escort", "walk_the_carrier") == 0,
		"a broken walk does not tick ESCORT (stays 0/1)",
		"ESCORT ticked on a broken walk")

	# ========================================================================
	# DEFEND -- GATE: the DefendSite wake + the hold tick
	# ========================================================================
	print("  --- DEFEND gate: DefendSite wake + hold tick ---")
	es.reset_for_test()
	var fpid := "errand_defend_tester"
	qs.load_player_quests(fpid)
	var fbody := _make_body(root_node, fpid)
	var stone: Vector3 = es.site_point("errand_defend_haven_stone")
	var radius: float = float(defend_row.get("radius_m", 0.0))
	var hold_seconds: int = int(defend_row.get("hold_seconds", 0))
	_check(qs.accept_quest(fpid, "quest_bridge_defend"),
		"quest_bridge_defend is offered and accepts (DEFEND gate is open)",
		"quest_bridge_defend did not accept: %s" % str(qs.last_refusal))

	# Outside the radius: the E door refuses, nothing wakes, nothing ticks.
	fbody.global_position = _arc_step(stone, Vector3(0, 1, 0), radius + 20.0)
	var far_wake: Dictionary = site.try_interact(fbody)
	_check(not bool(far_wake.get("ok", false)) and str(far_wake.get("reason", "")) == "too_far",
		"an E-press on the stone from %d m away is refused \"too_far\"" % int(radius + 20.0),
		"far E-press on the stone returned %s" % str(far_wake))
	_check(not bool(site.call("is_waking")) and _objective_current(qs, fpid, "quest_bridge_defend", "hold_the_stone") == 0,
		"no hold starts and DEFEND stays 0 on a refused press",
		"a refused press woke the stone or ticked DEFEND")

	# In radius: the live stone's E-press wakes it and the hold begins at 0.
	fbody.global_position = stone
	var wake: Dictionary = site.try_interact(fbody)
	_check(bool(wake.get("ok", false)) and bool(site.call("is_waking")),
		"the live DefendSite E-press woke the stone",
		"in-radius E-press on the stone returned %s" % str(wake))
	var ticked: Array = []
	var on_tick := func(_p, _e, seconds, required): ticked.append(int(seconds))
	es.defend_ticked.connect(on_tick)
	es.tick(3.0)
	_check(_objective_current(qs, fpid, "quest_bridge_defend", "hold_the_stone") == 3,
		"3 s held inside the radius ticked DEFEND to 3/%d" % hold_seconds,
		"DEFEND after 3 s: %d" % _objective_current(qs, fpid, "quest_bridge_defend", "hold_the_stone"))
	_check(ticked == [1, 2, 3],
		"defend_ticked fired once per whole second ([1, 2, 3])",
		"defend_ticked seconds were %s" % str(ticked))

	# Step out of the radius: the hold pauses (no progress, no ticks).
	fbody.global_position = _arc_step(stone, Vector3(0, 1, 0), radius + 12.0)
	es.tick(2.5)
	_check(_objective_current(qs, fpid, "quest_bridge_defend", "hold_the_stone") == 3
			and absf(es.defend_progress("errand_defend_haven_stone") - 3.0) < 0.01,
		"stepping outside the radius pauses the hold (stays 3, progress 3.0 s)",
		"outside the radius DEFEND moved: current=%d progress=%.2f" % [
			_objective_current(qs, fpid, "quest_bridge_defend", "hold_the_stone"),
			es.defend_progress("errand_defend_haven_stone")])
	_check(_quest_state(qs, fpid, "quest_bridge_defend") == qs.QuestData.QuestState.IN_PROGRESS,
		"the quest is still IN_PROGRESS while the hold is paused",
		"quest_bridge_defend finished while the player stood outside the radius")

	# Step back and finish the hold: the last second completes it.
	fbody.global_position = stone
	es.tick(float(hold_seconds - 3))
	_check(_objective_current(qs, fpid, "quest_bridge_defend", "hold_the_stone") == hold_seconds,
		"holding the full %d s ticked DEFEND %d/%d" % [hold_seconds, hold_seconds, hold_seconds],
		"DEFEND after the full hold: %d/%d" % [
			_objective_current(qs, fpid, "quest_bridge_defend", "hold_the_stone"), hold_seconds])
	_check(_quest_state(qs, fpid, "quest_bridge_defend") == qs.QuestData.QuestState.COMPLETE,
		"quest_bridge_defend reaches COMPLETE on the last second",
		"quest_bridge_defend state=%d, expected COMPLETE" % _quest_state(qs, fpid, "quest_bridge_defend"))
	_check(es.is_defended("errand_defend_haven_stone"),
		"ErrandService marks the stone defended (light holds gold)",
		"ErrandService does not mark the stone defended")
	if es.defend_ticked.is_connected(on_tick):
		es.defend_ticked.disconnect(on_tick)
	es.tick(2.0)
	_check(_objective_current(qs, fpid, "quest_bridge_defend", "hold_the_stone") == hold_seconds,
		"extra time after the hold does not over-tick DEFEND",
		"DEFEND over-ticked after completion")

	# A second wake of a steadied stone is refused by name.
	var rewake: Dictionary = site.try_interact(fbody)
	_check(not bool(rewake.get("ok", false)) and str(rewake.get("reason", "")) == "already_stabilized",
		"a second wake of the steadied stone is refused \"already_stabilized\"",
		"second wake returned %s" % str(rewake))

	# ========================================================================
	# The journal says what each errand type ASKS
	# ========================================================================
	print("  --- objective_text rows ---")
	var escort_row_text: String = qs.objective_text(qs.QuestData.ObjectiveType.ESCORT, "errand_escort_seed_carrier", 0, 1)
	_check(escort_row_text == "Escort the seed-carrier to Haven: 0/1",
		"ESCORT row reads \"%s\" (the errand's own display words)" % escort_row_text,
		"ESCORT row reads \"%s\", expected the errand's display words" % escort_row_text)
	var defend_row_text: String = qs.objective_text(qs.QuestData.ObjectiveType.DEFEND, "errand_defend_haven_stone", 0, hold_seconds)
	_check(defend_row_text == "Defend the waking stone: 0/%d" % hold_seconds,
		"DEFEND row reads \"%s\" (the errand's own display words)" % defend_row_text,
		"DEFEND row reads \"%s\", expected the errand's display words" % defend_row_text)
	var herbalist_data = ds.get_npc("npc_herbalist_village")
	var herbalist_name: String = str(herbalist_data.display_name) if herbalist_data != null else "?"
	var deliver_row_text: String = qs.objective_text(qs.QuestData.ObjectiveType.DELIVER, "npc_herbalist_village", 0, 1)
	_check(deliver_row_text == "Deliver to %s: 0/1" % herbalist_name,
		"DELIVER row reads \"%s\" (the receiving NPC's display name)" % deliver_row_text,
		"DELIVER row reads \"%s\", expected \"Deliver to %s: 0/1\"" % [deliver_row_text, herbalist_name])
	# The live catalog path resolves the errand row's own display words (not the raw id).
	var rows_escort: Array = qs.get_quest_objectives_text("", "quest_bridge_escort")
	var first_escort := str(rows_escort[0]) if not rows_escort.is_empty() else ""
	_check(first_escort.contains("the seed-carrier to Haven") and not first_escort.contains("errand_"),
		"the catalog journal row for quest_bridge_escort resolves the errand's display words",
		"quest_bridge_escort journal row: \"%s\"" % first_escort)
	var rows_deliver: Array = qs.get_quest_objectives_text("", "quest_bridge_deliver")
	var first_deliver := str(rows_deliver[0]) if not rows_deliver.is_empty() else ""
	_check(first_deliver.contains("Deliver to %s" % herbalist_name) and not first_deliver.contains("npc_"),
		"the catalog journal row for quest_bridge_deliver resolves the NPC's display name",
		"quest_bridge_deliver journal row: \"%s\"" % first_deliver)

	# --- Clean up the fixture state -----------------------------------------
	inv_svc.unregister_inventory(dpid)
	for pid in [dpid, epid, lpid, fpid]:
		qs._player_quests.erase(pid)
	es.reset_for_test()
	es.set_test_frozen(false)
	root_node.remove_child(holder)
	holder.free()
	for n in [herbalist, dbody, ebody, lbody, fbody]:
		if n != null and is_instance_valid(n):
			if n.get_parent() != null:
				n.get_parent().remove_child(n)
			n.free()
	_finish()
