## play_dungeon_run.gd - the two dungeon runs of the vertical slice.
##
## The beats that need a ROOM rather than a body: the loop's own hero joins a
## live room through the lobby door, kills its boss with its own hand, is paid
## once, and a cleared room refuses to re-arm; then a second authored dungeon
## does the same with its own warden and its own deposit.
##
## Split out of `play_world_loop.gd` when that file reached 130 s against a
## 180 s stall guard: physics body beats and room beats grow for different
## reasons, so each file states its own guard. DRESS and MOVE stayed behind.
##
## Shares `support/slice_harness.gd` with the other slices.
##
## Run:
##   godot --headless --path game --script res://tests/play_dungeon_run.gd
##
## Exit 0 = every beat passed. Any FAIL line exits 1; zero checks exits 2.
extends "res://tests/support/slice_harness.gd"


## A stall guard, not a performance target: two rooms, each waits on a boss to
## arm and on a death to settle, at 50-100 ms per physics frame under load.
## 130 s is ~2.2x the measured 59 s.
func watchdog_seconds() -> float:
	return 130.0


func title() -> String:
	return "DUNGEON RUN"


func stages() -> void:
	var pid := str(_player.entity_id)

	# The boot wave settles before a body or a room is read.
	await _wait(0.5)

	# The depths lobby is gated by its ZONE's authored level requirement, and a
	# fresh hero is level 1; earn it through the real XP door (one harness door,
	# so the level source is the zone record and not a literal here).
	var wl_gate: int = await _level_to_gate("zone_dungeon_forest_depths")

	# --- 22. DUNGEON -------------------------------------------------------
	# The loop's own hero runs a dungeon through the LOBBY door (beat 11 already
	# proves the authored gateway leads into the zone, so this beat is about the
	# room: is the hero seated, does the boss die to their own hand, and does the
	# cleared room refuse to pay or re-arm). No teleporting here: joining the
	# lobby is the player's own door and it works from wherever the body stands.
	_enter("dungeon_run")
	var dn_zone := "zone_dungeon_forest_depths"
	var dn_svc = root.get_node_or_null("InstanceService")
	# The join, the registry settle and the seating read are one door shared with
	# the vault beat (`_join_lobby`); the detail below reports what it answered.
	var dn_lobby: Dictionary = await _join_lobby(dn_zone)
	var dn_kind := str(dn_lobby.get("kind", ""))
	var dn_join: Dictionary = dn_lobby.get("join", {})
	var dn_tries := int(dn_lobby.get("tries", 0))
	var dn_room := str(dn_lobby.get("room", ""))
	var dn_seated := bool(dn_lobby.get("seated", false))
	var dn_roster: Array = dn_lobby.get("roster", [])
	_check("dungeon -- the lobby door seats the hero in a live room of the authored dungeon",
		dn_room != "" and bool(dn_join.get("capacity_ok", dn_room != "")) and dn_seated,
		"tries=%d join=%s room='%s' seated=%s roster=%s level=%d (zone needs %d) kind='%s' reason='%s'" % [dn_tries,
			str(dn_join.get("capacity_ok", false)), dn_room, str(dn_seated), str(dn_roster),
			int(_player.level), wl_gate, dn_kind, str(dn_join.get("reason", ""))])
	var dn_boss = _ss.get_instance_boss(dn_room) if dn_room != "" else null
	var dn_boss_wait := 0
	while (dn_boss == null or not is_instance_valid(dn_boss)) and dn_boss_wait < 30:
		await _wait(0.1)
		dn_boss = _ss.get_instance_boss(dn_room) if dn_room != "" else null
		dn_boss_wait += 1
	_check("dungeon -- the room the lobby opened is armed with its boss",
		dn_boss != null and is_instance_valid(dn_boss),
		"room='%s' boss=%s waited=%d" % [dn_room, str(dn_boss), dn_boss_wait])
	var dn_paid := 0
	if dn_boss != null and is_instance_valid(dn_boss):
		var dn_xp_pre := int(_player.experience)
		dn_boss.take_damage(999999999, _player)
		await _wait(0.4)
		dn_paid = int(_player.experience) - dn_xp_pre
	var dn_cleared := bool(_zm.is_instance_cleared(dn_room)) if dn_room != "" else false
	var dn_rec: Dictionary = _zm.get_instance(dn_room) if dn_room != "" else {}
	var dn_hand := str(dn_rec.get("cleared_by", ""))
	_check("dungeon -- the hero's own boss pays once and the room records whose hand cleared it",
		dn_paid > 0 and dn_cleared and dn_hand == pid,
		"paid=%d xp cleared=%s by='%s' (hero '%s')" % [dn_paid, str(dn_cleared), dn_hand, pid])
	var dn_party: Array[String] = []
	var dn_rejoin: Dictionary = dn_svc.join_dungeon(_player, dn_zone, dn_party) if dn_svc != null else {}
	var dn_boss_again = _ss.get_instance_boss(dn_room) if dn_room != "" else null
	var dn_arm := str(_ss.instance_boss_refusal(dn_room)) if dn_room != "" else ""
	_check("dungeon -- walking back in does not re-arm the cleared room's boss",
		dn_boss_again == null and dn_arm.contains("cleared"),
		"boss_now=%s rearm='%s' rejoin_room='%s'" % [str(dn_boss_again), dn_arm,
			str(dn_rejoin.get("instance_id", ""))])
	# A dead room's id must not be left in the hero's zone record: destroying
	# erases the zone's player list, and a later exit from that dead id indexes a
	# missing list (measured: `entity_exit_zone` raised on 'instance_0' while the
	# NEXT room's boss spawned). Exiting first is the honest order.
	_zm.entity_exit_zone(_player)
	var dn_torn: bool = _zm.destroy_instance(dn_room) if dn_room != "" else false
	_check("dungeon -- the cleared room tears down after the run",
		dn_torn and _ss.get_instance_boss(dn_room) == null,
		"torn=%s boss_left=%s" % [str(dn_torn), str(_ss.get_instance_boss(dn_room))])

	# --- 23. VAULT ---------------------------------------------------------
	# A SECOND dungeon, cleared by the same doors: the loop must not be a
	# one-room demo. The vault's entry gate is its ZONE's own authored level
	# requirement, so the hero earns it through the real XP door first.
	_enter("vault_run")
	var vt_zone := "zone_dungeon_sunken_vault"
	var vt_rec = _ds.get_zone(vt_zone)
	var vt_gate: int = await _level_to_gate(vt_zone)
	var vt_lobby: Dictionary = await _join_lobby(vt_zone)
	var vt_room := str(vt_lobby.get("room", ""))
	_check("vault -- the second dungeon is recognised and seats the hero in its own room",
		vt_rec != null and str(vt_lobby.get("kind", "")) == "dungeon"
			and vt_room != "" and bool(vt_lobby.get("seated", false)),
		"zone=%s kind='%s' room='%s' seated=%s level=%d (needs %d) tries=%d roster=%s" % [
			vt_zone, str(vt_lobby.get("kind", "")), vt_room,
			str(vt_lobby.get("seated", false)), int(_player.level), vt_gate,
			int(vt_lobby.get("tries", 0)), str(vt_lobby.get("roster", []))])
	var vt_boss = _ss.get_instance_boss(vt_room) if vt_room != "" else null
	var vt_wait := 0
	while (vt_boss == null or not is_instance_valid(vt_boss)) and vt_wait < 30:
		await _wait(0.1)
		vt_boss = _ss.get_instance_boss(vt_room) if vt_room != "" else null
		vt_wait += 1
	var vt_template := ""
	var vt_table := ""
	var vt_secondary := ""
	if vt_boss != null and is_instance_valid(vt_boss) and "enemy_data" in vt_boss and vt_boss.enemy_data != null:
		vt_template = str(vt_boss.enemy_data.id)
		vt_table = str(vt_boss.enemy_data.loot_table_id)
		vt_secondary = str(vt_boss.enemy_data.secondary_loot_table_id)
	_check("vault -- the room is armed with the vault's own warden and its own deposit",
		vt_boss != null and is_instance_valid(vt_boss) and vt_template == "vault_warden"
			and vt_table == "loot_sunken_vault",
		"room='%s' boss='%s' deposit='%s' waited=%d" % [vt_room, vt_template, vt_table, vt_wait])
	# The deposit is a GROUND drop rolled from the authored table, so the
	# assertion reads the table's own ids: "something appeared" is not loot.
	var vt_drop_svc = root.get_node_or_null("GroundLootService")
	var vt_table_rec = load("res://data/loot_tables/%s.tres" % vt_table) if vt_table != "" else null
	# BOTH authored tables. A template may author a second deposit seam
	# (`secondary_loot_table_id`), and the drop path rolls the primary then the
	# secondary on one rail -- so an id from the SECOND table is authored, not
	# foreign. This leg used to read the primary alone and called the warden's
	# own ore a stranger.
	var vt_secondary_rec = load("res://data/loot_tables/%s.tres" % vt_secondary) if vt_secondary != "" else null
	var vt_authored: Array = []
	for vt_seam in [vt_table_rec, vt_secondary_rec]:
		if vt_seam != null and "entries" in vt_seam:
			for vt_row in vt_seam.entries:
				var vt_iid := str(vt_row.get("item_id", ""))
				if vt_iid != "" and not vt_authored.has(vt_iid):
					vt_authored.append(vt_iid)
	var vt_min_items := 0
	for vt_seam2 in [vt_table_rec, vt_secondary_rec]:
		if vt_seam2 != null and vt_seam2.has_method("guaranteed_floor"):
			vt_min_items += int(vt_seam2.guaranteed_floor())
	var vt_drops_before := int(vt_drop_svc.get_drop_count()) if vt_drop_svc != null else 0
	var vt_boss_pos := Vector3.ZERO
	if vt_boss != null and is_instance_valid(vt_boss):
		vt_boss_pos = vt_boss.global_position
	var vt_xp_pre := int(_player.experience)
	if vt_boss != null and is_instance_valid(vt_boss):
		vt_boss.take_damage(999999999, _player)
		await _wait(0.5)
	var vt_paid := int(_player.experience) - vt_xp_pre
	var vt_cleared := bool(_zm.is_instance_cleared(vt_room)) if vt_room != "" else false
	var vt_hand := str(_zm.get_instance(vt_room).get("cleared_by", "")) if vt_room != "" else ""
	_check("vault -- the hero's own hand clears it once and the room records it",
		vt_paid > 0 and vt_cleared and vt_hand == pid,
		"paid=%d xp cleared=%s by='%s' (hero '%s') level=%d" % [
			vt_paid, str(vt_cleared), vt_hand, pid, int(_player.level)])
	var vt_ground: Array = vt_drop_svc.get_drops_in_radius(vt_boss_pos, 8.0) if vt_drop_svc != null else []
	var vt_foreign: Array = []
	var vt_drop_items := 0
	var vt_currency_rows := 0
	for vt_drop in vt_ground:
		for vt_item in vt_drop.get("items", []):
			vt_drop_items += 1
			var vt_id := str(vt_item.id) if vt_item != null and "id" in vt_item else ""
			if vt_id != "" and not vt_authored.has(vt_id):
				vt_foreign.append(vt_id)
		vt_currency_rows += (vt_drop.get("currency", {}) as Dictionary).size()
	# The deposit FLOORS at one thing now (both seams floored), so a warden kill
	# that leaves nothing on the ground is a failure, not bad luck -- and every
	# id it leaves must be drawn from one of the template's own tables.
	_check("vault -- the warden's kill leaves a drop drawn from its authored tables",
		vt_table_rec != null and not vt_authored.is_empty() and vt_foreign.is_empty()
			and not vt_ground.is_empty() and (vt_drop_items + vt_currency_rows) > 0,
		"tables='%s'+'%s' rows=%d drops=%d items=%d currency_rows=%d foreign=%s floor=%d total_drops=%d->%d" % [
			vt_table, vt_secondary, vt_authored.size(), vt_ground.size(), vt_drop_items, vt_currency_rows,
			str(vt_foreign), vt_min_items, vt_drops_before,
			int(vt_drop_svc.get_drop_count()) if vt_drop_svc != null else -1])
	# The table's own machine, seeded: every row resolves and the roll only ever
	# names authored ids. This is the part that cannot be unlucky.
	var vt_rng := RandomNumberGenerator.new()
	vt_rng.seed = 20261205
	var vt_roll: Dictionary = vt_table_rec.roll_drop(vt_rng, 1.0) if vt_table_rec != null else {}
	var vt_roll_rows: Array = vt_roll.get("items", [])
	var vt_roll_foreign: Array = []
	for vt_row2 in vt_roll_rows:
		var vt_rid := str(vt_row2.get("item_id", ""))
		if vt_rid != "" and not vt_authored.has(vt_rid):
			vt_roll_foreign.append(vt_rid)
	_check("vault -- the deposit table seats every roll in its own authored rows",
		vt_table_rec != null and not vt_authored.is_empty() and not vt_roll_rows.is_empty()
			and vt_roll_foreign.is_empty(),
		"seeded roll=%s foreign=%s" % [str(vt_roll_rows), str(vt_roll_foreign)])
	var vt_boss_again = _ss.get_instance_boss(vt_room) if vt_room != "" else null
	var vt_arm := str(_ss.instance_boss_refusal(vt_room)) if vt_room != "" else ""
	_check("vault -- walking back in does not re-arm the warden",
		vt_boss_again == null and vt_arm.contains("cleared"),
		"boss_now=%s rearm='%s'" % [str(vt_boss_again), vt_arm])
	_zm.entity_exit_zone(_player)
	var vt_torn: bool = _zm.destroy_instance(vt_room) if vt_room != "" else false
	_check("vault -- the vault room tears down after the run",
		vt_torn and _ss.get_instance_boss(vt_room) == null,
		"torn=%s boss_left=%s" % [str(vt_torn), str(_ss.get_instance_boss(vt_room))])


	_finish()
