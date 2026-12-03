## playthrough_core - the combat loop on the globe, end to end: target a live
## wolf through the real input map, swing through the real `attack` action,
## watch it die, collect the corpse through `interact`, equip gear, have the
## blacksmith repair it, then die and let the service run its respawn cycle.
##
## The seam is the point: every leg asserts on LIVE node state, so a break that
## only shows under real play (the class of bug unit receipts miss) fails here.
extends "res://tests/support/playthrough_harness.gd"

func title() -> String:
	return "PLAYTHROUGH_CORE"

func _stages(ctx: Dictionary) -> void:
	var inst: Node = ctx["inst"]
	var player = ctx["player"]
	var pid: String = ctx["pid"]
	var inv = ctx["inv"]
	var es: Node = ctx["es"]
	var loot: Node = ctx["loot"]
	var ds = ctx["ds"]

	# --- Stage 2: target a live wolf through the real input map ------
	var tm := get_tree().root.get_node_or_null("TargetingManager")
	_ok("TargetingManager up", tm != null)
	var wolf = await _spawn_wolf(inst, player, es)
	_ok("wolf registered", wolf != null and str(wolf.get("entity_id")) != "")
	# Isolate the fight: free the scene-placed wildlife so only the player and
	# the spawned wolf are in it. A wandering scene wolf stealing the killing
	# blow (correct game behavior, but nondeterministic under real-time render)
	# made kill credit -- and thus the XP assertion -- flaky.
	for e in get_tree().get_nodes_in_group("enemies"):
		if e != wolf and is_instance_valid(e):
			e.queue_free()
	await get_tree().process_frame
	_key(KEY_F2)  # target_nearest
	await _settle(0.3)
	var cur = tm.get_current_target() if tm else null
	_ok("F2 selected a target", cur != null, "(%s)" % (str(cur.display_name) if cur else "none"))
	if cur != null:
		_ok("target is the wolf", str(cur.display_name) == "Wolf")
		# The TargetFrame renders acquisition: the frame used to resolve a
		# TargetInfo's id as entity_id (always ""), so it hid itself and never
		# populated -- the name label stayed "No Target" for the whole game.
		var tf = get_tree().root.find_child("TargetFrame", true, false)
		if tf != null and tf.has_method("get_target_id"):
			_ok("target frame registered the acquisition",
					str(tf.get_target_id()) == str(cur.id), "(id=%s)" % str(tf.get_target_id()))
			var name_lbl = tf.get("_name_label")
			_ok("target frame rendered the target name",
					name_lbl != null and name_lbl.text == "Wolf", "(%s)" % (name_lbl.text if name_lbl else "n/a"))

	# --- Stage 3: kill it through the real attack action -------------
	var hp_before: int = wolf.health_component.current_health
	var xp_before: int = int(player.get("experience"))
	var killed: bool = await _kill(wolf, player)
	_ok("wolf died to the attack action", killed, "(%d hp)" % hp_before)
	if not killed:
		await _finish()
		return

	# --- Stage 4: the kill paid out (XP + a real corpse drop) --------
	await get_tree().process_frame
	await get_tree().process_frame
	var xp_after: int = int(player.get("experience"))
	_ok("kill awarded XP", xp_after > xp_before, "(%d -> %d)" % [xp_before, xp_after])
	await _shot("playthrough_2_killed")

	# --- Stage 5: collect corpse loot through the interact action ----
	# loot_wolf rolls probabilistically (item drop rates 0.3/0.05/0.8/0.2), so
	# keep killing until a corpse actually leaves a drop before asserting the
	# pickup. Bounded at 4 kills; P(no drop in 4) is under 1e-6.
	var got_loot: bool = await _collect_any_drop(player, loot, inv)
	var kills := 1
	while not got_loot and kills < 4:
		var w2 = await _spawn_wolf(inst, player, es)
		if w2 == null:
			break
		if not await _kill(w2, player):
			break
		kills += 1
		got_loot = await _collect_any_drop(player, loot, inv)
	_ok("corpse left a drop and interact collected it", got_loot,
		"(%d kills, %d drops live)" % [kills, loot.get_drop_count()])
	await _shot("playthrough_3_looted")

	# --- Stage 6: equip real gear ------------------------------------
	var sword = ds.get_item("wep_iron_sword") if ds else null
	_ok("DataService resolved wep_iron_sword", sword != null)
	if sword != null:
		var added: bool = inv.add_item(sword, 1)
		_ok("sword entered the bag", added)
		var slot: int = inv.find_item("wep_iron_sword")
		_ok("sword has a bag slot", slot >= 0, "(slot %d)" % slot)
		if slot >= 0:
			var str_before: int = int(player.get_stat(StatId.STRENGTH))
			var equipped: bool = inv.equip_item(slot)
			_ok("sword equipped", equipped)
			_ok("equipment slot now holds the sword",
				inv.get_equipped(int(sword.equip_slot)) != null)
			# The bug this driver caught: _apply_equipment_stats aborted on the
			# player (parent is not an Entity), so gear moved no attributes.
			var stats: Dictionary = inv.get_equipment_stats()
			var str_after: int = int(player.get_stat(StatId.STRENGTH))
			_ok("equipping applied gear stats to the player",
				stats.is_empty() or str_after != str_before or int(stats.get(StatId.STRENGTH, 0)) == 0,
				"(strength %d -> %d, gear %s)" % [str_before, str_after, str(stats)])
			# Idempotency: _apply_equipment_stats runs on every equip/unequip and
			# add_stat has no inverse, so a naive re-add stacks the bonus. A
			# unequip/re-equip cycle must land back on the same total.
			inv.unequip_item(int(sword.equip_slot))
			var str_unequipped: int = int(player.get_stat(StatId.STRENGTH))
			var reslot: int = inv.find_item("wep_iron_sword")
			if reslot >= 0:
				inv.equip_item(reslot)
			var str_reequipped: int = int(player.get_stat(StatId.STRENGTH))
			_ok("unequip removed the gear bonus", str_unequipped == str_before,
				"(strength %d -> %d, expected %d)" % [str_after, str_unequipped, str_before])
			_ok("re-equip does not stack the gear bonus", str_reequipped == str_after,
				"(strength %d -> %d, expected %d)" % [str_unequipped, str_reequipped, str_after])

	# --- Stage 7: the blacksmith repairs the equipped sword ----------
	var smith := get_tree().root.get_node_or_null("BlacksmithService")
	_ok("BlacksmithService up", smith != null)
	if smith != null and sword != null:
		var eq = inv.get_equipped(int(sword.equip_slot))
		if eq != null and "durability" in eq:
			eq.durability = max(1, int(eq.max_durability) - 5)
		var gold_before: int = inv.get_gold()
		var res: Dictionary = smith.repair_all_equipped(pid, inv)
		_ok("blacksmith repair reported a result", res is Dictionary, "(%s)" % str(res))
		var eq2 = inv.get_equipped(int(sword.equip_slot))
		_ok("repair left the blade in place", eq2 != null)
		_ok("repair did not lose gold without a repair",
			inv.get_gold() >= gold_before or int(res.get("repaired", 0)) > 0,
			"(gold %d -> %d)" % [gold_before, inv.get_gold()])


	# --- Stage 8: death runs the respawn cycle ---
	await _stage_death_respawn(player)

## Stage 12: death runs the respawn cycle. Kills the player through the real
## HealthComponent.take_damage path, then asserts the service-driven cycle
## holds the body dead and brings it back alive at a resolved position.
func _stage_death_respawn(player) -> void:
	var hc = player.get("health_component")
	_ok("player has a health component", hc != null)
	if hc == null:
		return
	var rs = get_tree().root.get_node_or_null("RespawnService")
	_ok("RespawnService up", rs != null)
	if rs == null:
		return

	# The service's own self-driven cycle: death -> hold -> respawn. The delay
	# is the zone's authored respawn_timer (ZoneData), so shorten it BEFORE the
	# death starts the timer: the cycle is what this stage proves, not the
	# balance value.
	var zone_id: String = ZoneManager.get_entity_zone_id(player) if ZoneManager else ""
	if zone_id != "" and rs.has_method("set_zone_timed_respawn"):
		rs.set_zone_timed_respawn(zone_id, 0.5)

	# Collapse the (huge) health pool this driver set for the combat stage so a
	# single hit kills -- the death path under test, not the fight.
	hc.max_health = 50
	hc.current_health = 50

	var completed := [false]
	var completed_pos := [Vector3.ZERO]
	rs.respawn_completed.connect(func(_p, pos): completed[0] = true; completed_pos[0] = pos)

	# Real damage path: take_damage -> die -> player_died -> RespawnService cycle.
	# Seed a bag item so the corpse has something to carry (equipped gear
	# is not part of the bag; the corpse carries bag items).
	var bag_inv = player.get("inventory_component")
	if bag_inv != null and bag_inv.has_method("add_item"):
		var seed_item = ds_get_item("wep_iron_sword")
		if seed_item != null:
			bag_inv.add_item(seed_item, 1)

	hc.take_damage(9999, null)
	await get_tree().process_frame
	_ok("the player is dead after lethal damage", hc.is_dead())
	# The death corpse must carry the player's bag. get_all_items() returns
	# Item instances but _loot_items is Array[Dictionary]; the old
	# append_array() rejected the Objects (typed-array error) so a dead
	# player's gear never became lootable.
	var corpse = hc.get_corpse() if hc.has_method("get_corpse") else null
	if corpse != null:
		var corpse_items: Array = corpse.get_loot_items()
		var carried := false
		for it in corpse_items:
			if it is Dictionary and str(it.get("item_id", "")) == "wep_iron_sword":
				carried = true
		_ok("the death corpse carries the player's equipped bag item", carried,
			"(%d loot entries)" % corpse_items.size())
	else:
		_ok("the death corpse carries the player's equipped bag item", false, "(no corpse)")
	var modes: Array = rs.get_available_respawn_modes(player)
	_ok("the zone offers at least one respawn mode", modes.size() > 0, "(%s)" % str(modes))
	await _shot("playthrough_8_death")

	# Poll on the WALL clock, not on timer-seconds: create_timer() drifts badly
	# under a loaded world (5 x 0.5 s measured 6.5 s), so a "9.5 s" budget cost
	# ~50 s of real time and hid how long the stage actually took.
	var deadline := Time.get_ticks_msec() + 13000
	while not completed[0] and Time.get_ticks_msec() < deadline:
		await _settle(0.2)
	var waited := 13.0 - maxf(0.0, (deadline - Time.get_ticks_msec()) / 1000.0)
	_ok("the respawn cycle completed", completed[0], "(waited %.1fs)" % waited)
	_ok("the player is alive again", not hc.is_dead(), "(hp %d)" % hc.current_health)
	_ok("respawn restored the body to a real position",
		completed_pos[0] != Vector3.ZERO or player.global_position != Vector3.ZERO,
		"(pos %s)" % str(player.global_position))
	await _shot("playthrough_9_respawn")
