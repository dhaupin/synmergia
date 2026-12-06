## play_world_loop.gd - the body half of the vertical slice.
##
## The three beats that need a WORLD (physics, input, a mounted skeleton, a live
## animation player), split out of `play_vertical_slice.gd` so each file keeps a
## meaningful stall guard and the core loop can grow without dragging 3D physics
## along with it:
##
##  20. DRESS   the six-piece authored set equips through the real door and the
##              BODY wears eight meshes on eight bones, pairs on both sides.
##  21. MOVE    the clip a player sees is chosen from SPEED by the rigstruct
##              contract: walk, run, a flinch that outranks the stride and hands
##              it back, then idle.
##  22. DUNGEON the hero joins the lobby's room, kills its boss with its own
##              hand, is paid once, and the cleared room refuses to re-arm.
##
## Both this file and `play_vertical_slice.gd` share `support/slice_harness.gd`.
##
## Run:
##   godot --headless --path game --script res://tests/play_world_loop.gd
##
## Exit 0 = every beat passed. Any FAIL line exits 1.
extends "res://tests/support/slice_harness.gd"


## A stall guard, not a performance target: these beats run real physics frames
## (50-100 ms each on a box running several lanes), read the animation player
## between them, and now clear TWO dungeons (each waits on a room to arm).
## 180 s is ~2x the measured 89 s.
func watchdog_seconds() -> float:
	return 180.0


func title() -> String:
	return "WORLD LOOP"


func stages() -> void:
	var pid := str(_player.entity_id)

	# The harness boots the world and arms the services; these beats need the
	# boot wave settled before the body is read (a hero mid-spawn reports no
	# mounted skeleton).
	await _wait(0.5)

	# The dungeon's LOBBY door is gated by its zone's authored level requirement
	# (10), and this file boots a level-1 hero while the core slice levels before
	# it ever reaches a door. Level through the real XP door here so this file
	# stands alone; the level reached is reported in the dungeon beat's detail
	# rather than in a new check, because the split's label set has to stay
	# exactly the set the single-file slice printed.
	var wl_zone_rec = _ds.get_zone("zone_dungeon_forest_depths") if _ds.has_method("get_zone") else null
	var wl_gate := int(wl_zone_rec.level_requirement) if wl_zone_rec != null else 1
	var wl_guard := 0
	while int(_player.level) < wl_gate and wl_guard < 30:
		_player.add_experience(int(_player.experience_to_next_level))
		await _wait(0.02)
		wl_guard += 1

	# --- 20. DRESS ---------------------------------------------------------
	# The gear law has its own gates. This beat asks the loop's question: does
	# the hero a player actually controls wear the authored set, counted off the
	# BODY (not off GearMount's return value), and does unequipping take exactly
	# that piece off?
	_enter("dress")
	var dr_bag = _player.get("inventory_component")
	var dr_pieces: Array = []
	var dr_set_name := ""
	var dr_json_file := FileAccess.open("res://data/models/gear/gear_parts.json", FileAccess.READ)
	if dr_json_file != null:
		var dr_json: Variant = JSON.parse_string(dr_json_file.get_as_text())
		if dr_json is Dictionary:
			for dr_set in (dr_json.get("sets", []) as Array):
				if str(dr_set.get("id", "")) == "set_concord_vanguard":
					dr_set_name = str(dr_set.get("display_name", ""))
					for dr_piece in (dr_set.get("pieces", []) as Array):
						dr_pieces.append(str(dr_piece))
	_check("dress -- the authored set lists its six pieces",
		dr_bag != null and dr_pieces.size() == 6,
		"set='%s' pieces=%d %s bag=%s" % [dr_set_name, dr_pieces.size(),
			str(dr_pieces), str(dr_bag != null)])
	var dr_rig := RigStruct.get_instance()
	var dr_slot_nodes := {}
	var dr_slot_bones := {}
	var dr_refusals: Array = []
	var dr_pair_bad: Array = []
	var dr_scale_bad: Array = []
	if dr_bag != null:
		for dr_id in dr_pieces:
			var dr_rec = load("res://data/items/%s.tres" % dr_id)
			if dr_rec == null:
				dr_refusals.append("%s: no item record" % dr_id)
				continue
			var dr_added: bool = dr_bag.add_item(dr_rec, 1)
			var dr_inv_slot: int = _find_slot(dr_bag, str(dr_rec.id))
			var dr_eq_slot: int = int(dr_rec.equip_slot)
			if not dr_added or dr_inv_slot < 0 or not bool(dr_bag.equip_item(dr_inv_slot, dr_eq_slot)):
				dr_refusals.append("%s: equip refused (added=%s inv_slot=%d)" % [dr_id, str(dr_added), dr_inv_slot])
				continue
			var dr_nodes: Array = dr_bag.get_gear_nodes(dr_eq_slot)
			dr_slot_nodes[dr_id] = dr_nodes.size()
			var dr_bones: Array = []
			var dr_scales: Array = []
			for dr_node in dr_nodes:
				var dr_att = dr_node.get_parent()
				var dr_bone := str(dr_att.bone_name) if dr_att != null and "bone_name" in dr_att else ""
				dr_bones.append(dr_bone)
				dr_scales.append(float(dr_node.scale.x))
				if dr_bone == "" or not dr_bone == str(dr_rec.attach_bone):
					if not dr_bone == str(dr_rig.mirror_bone(str(dr_rec.attach_bone))):
						dr_pair_bad.append("%s on '%s'" % [dr_id, dr_bone])
				if float(dr_node.scale.x) <= 0.0:
					dr_scale_bad.append("%s scale %.3f" % [dr_id, float(dr_node.scale.x)])
			dr_slot_bones[dr_id] = dr_bones
			var dr_want: int = 2 if bool(dr_rec.gear_pair) else 1
			if dr_nodes.size() != dr_want:
				dr_pair_bad.append("%s mounted %d (want %d)" % [dr_id, dr_nodes.size(), dr_want])
			if dr_scales.size() == 2 and not is_equal_approx(float(dr_scales[0]), float(dr_scales[1])):
				dr_pair_bad.append("%s sides scale %.3f/%.3f" % [dr_id, float(dr_scales[0]), float(dr_scales[1])])
	var dr_all_bones: Dictionary = {}
	for dr_bone_list in dr_slot_bones.values():
		for dr_b in (dr_bone_list as Array):
			dr_all_bones[str(dr_b)] = true
	var dr_skel: Skeleton3D = null
	var dr_root = _player.get("body_model")
	if dr_root != null:
		# The skeleton is somewhere under the mounted body, not necessarily a
		# direct child -- walk the subtree (the same thing GearMount does).
		var dr_pending: Array = [(dr_root as Node)]
		while not dr_pending.is_empty() and dr_skel == null:
			var dr_n: Node = dr_pending.pop_front()
			if dr_n is Skeleton3D:
				dr_skel = dr_n
				break
			dr_pending.append_array(dr_n.get_children())
	var dr_real_bones := 0
	for dr_bone_name in dr_all_bones.keys():
		if dr_skel != null and dr_skel.find_bone(str(dr_bone_name)) >= 0:
			dr_real_bones += 1
	_check("dress -- all six pieces equip through the real door and the body wears eight meshes",
		dr_refusals.is_empty() and dr_slot_nodes.size() == 6 and int(dr_all_bones.size()) == 8
			and dr_real_bones == 8,
		"equipped=%d refused=%s nodes=%s bones=%d on-skeleton=%d" % [
			dr_slot_nodes.size(), str(dr_refusals), str(dr_slot_nodes),
			int(dr_all_bones.size()), dr_real_bones])
	_check("dress -- the two paired pieces mount both sides at one profile scale",
		dr_pair_bad.is_empty() and dr_scale_bad.is_empty(),
		"pair/problems=%s scales=%s bones=%s" % [str(dr_pair_bad), str(dr_scale_bad), str(dr_slot_bones)])
	var dr_boots_slot: int = int(load("res://data/items/item_gear_boots_canon.tres").equip_slot)
	var dr_before_un = dr_bag.get_gear_nodes(dr_boots_slot).size() if dr_bag != null else -1
	var dr_un = bool(dr_bag.unequip_item(dr_boots_slot)) if dr_bag != null else false
	await process_frame
	var dr_after_un = dr_bag.get_gear_nodes(dr_boots_slot).size() if dr_bag != null else -1
	var dr_still := 0
	for dr_slot in dr_slot_nodes.keys():
		var dr_keep_slot: int = int(load("res://data/items/%s.tres" % str(dr_slot)).equip_slot)
		if dr_keep_slot != dr_boots_slot:
			dr_still += dr_bag.get_gear_nodes(dr_keep_slot).size() if dr_bag != null else 0
	_check("dress -- unequipping the boots frees exactly its two sides and nothing else",
		dr_un and dr_before_un == 2 and dr_after_un == 0 and dr_still == 6,
		"unequip=%s boots %d->%d, other pieces still mounted=%d" % [
			str(dr_un), dr_before_un, dr_after_un, dr_still])

	# --- 21. MOVE ----------------------------------------------------------
	# The clip a player sees is chosen from SPEED by the rigstruct contract.
	# Drive the hero through the touch-HUD's own input door (the same
	# `_virtual_move` the joystick writes) and read the body's AnimationPlayer.
	# The ground is cleared of hostiles first: an ambient wolf killing the hero
	# mid-read respawns the body and remounts the player, which the beat then
	# graded as "no clip" (measured, not hypothetical).
	_enter("move")
	var mv_zone := "zone_starter_plains"
	var mv_stand_tries := 0
	while str(_zm.get_entity_zone_id(_player)) != mv_zone and mv_stand_tries < 3:
		_zm.entity_exit_zone(_player)
		_zm.entity_enter_zone(_player, _zm.get_zone(mv_zone))
		# ZoneManager locks EVERY entry for 2 s after any denial (keyed per
		# entity), so a refused stand needs to outlast that window.
		await _wait(2.2 if mv_stand_tries > 0 or str(_zm.get_entity_zone_id(_player)) != mv_zone else 0.2)
		mv_stand_tries += 1
	await _wait(0.2)
	_player.health_component.heal(int(_player.health_component.max_health))
	var mv_cleared := 0
	if _es != null:
		for mv_mob in _es.get_entities_in_radius(_player.global_position, 45.0, Entity.EntityType.ENEMY):
			if mv_mob != null and is_instance_valid(mv_mob):
				mv_mob.queue_free()
				mv_cleared += 1
	await process_frame
	await process_frame
	var mv_anim: AnimationPlayer = PlayerBodyModel.find_animation_player(_player)
	_check("move -- the hero's body carries one animation player and one animator",
		mv_anim != null and _rig() != null and not bool(_player.health_component.is_dead()),
		"anim=%s animator=%s hostiles_cleared=%d hp=%d" % [str(mv_anim), str(_rig()),
			mv_cleared, int(_player.health_component.current_health)])
	# Four camera-relative directions; keep the one the ground actually lets the
	# hero walk, so the beat measures the clip law and not a wall.
	var mv_dirs: Array = [Vector2(0.0, 1.0), Vector2(1.0, 0.0), Vector2(0.0, -1.0), Vector2(-1.0, 0.0)]
	var mv_best := Vector2(0.0, 1.0)
	var mv_best_speed := -1.0
	_player.set("_virtual_input_on", true)
	for mv_dir in mv_dirs:
		_player.set("_virtual_move", mv_dir)
		var mv_try := 0.0
		for mv_i in range(14):
			await physics_frame
			mv_try = maxf(mv_try, _hspd())
		if mv_try > mv_best_speed:
			mv_best_speed = mv_try
			mv_best = mv_dir
	_player.set("_virtual_move", mv_best)
	var mv_walk := ""
	for mv_i in range(45):
		await physics_frame
		mv_walk = _body_clip()
		if mv_walk == "walk":
			break
	var mv_walk_speed := _hspd()
	_check("move -- holding forward puts the live body in the walk clip",
		mv_walk == "walk" and mv_walk_speed > 0.5,
		"clip='%s' speed=%.2f m/s dir=%s (best of four %.2f)" % [mv_walk, mv_walk_speed,
			str(mv_best), mv_best_speed])
	# The sprint band is only reachable while the stamina tank lasts, and the
	# four-direction probe above already spent some of it. Fill it.
	_player.current_stamina = float(_player.max_stamina)
	_player.set("_virtual_sprint", true)
	var mv_run := ""
	var mv_run_speed := 0.0
	for mv_i in range(180):
		await physics_frame
		mv_run = _body_clip()
		# Sample the MAX across frames: the frame a clip flips can be a
		# collision frame whose velocity reads zero, and a single sample there
		# graded a real run as 0.00 m/s (measured).
		mv_run_speed = maxf(mv_run_speed, _hspd())
		if mv_run == "run" and mv_run_speed > mv_walk_speed:
			break
	_check("move -- sprinting crosses the authored run band and the body runs",
		mv_run == "run" and mv_run_speed > mv_walk_speed,
		"clip='%s' speed=%.2f m/s (walk was %.2f), sprinting=%s" % [
			mv_run, mv_run_speed, mv_walk_speed, str(_player.get("is_sprinting"))])
	# A blow while running: the flinch outranks the stride, and when it ends the
	# body resumes the stride rather than snapping to idle.
	_player.take_damage(1, null, "physical", false)
	var mv_hurt := _body_clip()
	var mv_os := str(_rig().get("one_shot_state")) if _rig() != null else ""
	_check("move -- a landed blow flinches a running body",
		mv_hurt == "hurt" and mv_os == "hurt",
		"clip='%s' one_shot='%s'" % [mv_hurt, mv_os])
	var mv_back := ""
	for mv_i in range(120):
		await physics_frame
		var mv_rig_now = _rig()
		if mv_rig_now != null and not bool(mv_rig_now.call("is_playing_one_shot")):
			mv_back = _body_clip()
			break
	_check("move -- when the flinch ends the body goes back to the stride it was in",
		mv_back == "run",
		"clip='%s' (expected run) speed=%.2f m/s" % [mv_back, _hspd()])
	_player.set("_virtual_move", Vector2.ZERO)
	_player.set("_virtual_sprint", false)
	_player.set("_virtual_input_on", false)
	var mv_idle := ""
	for mv_i in range(120):
		await physics_frame
		mv_idle = _body_clip()
		if mv_idle == "idle" and _hspd() < 0.5:
			break
	_check("move -- releasing the stick settles the body back to idle",
		mv_idle == "idle" and _hspd() < 0.5,
		"clip='%s' speed=%.2f m/s" % [mv_idle, _hspd()])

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
	var vt_gate := int(vt_rec.level_requirement) if vt_rec != null else 1
	var vt_guard := 0
	while int(_player.level) < vt_gate and vt_guard < 60:
		_player.add_experience(int(_player.experience_to_next_level))
		await _wait(0.02)
		vt_guard += 1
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
	if vt_boss != null and is_instance_valid(vt_boss) and "enemy_data" in vt_boss and vt_boss.enemy_data != null:
		vt_template = str(vt_boss.enemy_data.id)
		vt_table = str(vt_boss.enemy_data.loot_table_id)
	_check("vault -- the room is armed with the vault's own warden and its own deposit",
		vt_boss != null and is_instance_valid(vt_boss) and vt_template == "vault_warden"
			and vt_table == "loot_sunken_vault",
		"room='%s' boss='%s' deposit='%s' waited=%d" % [vt_room, vt_template, vt_table, vt_wait])
	# The deposit is a GROUND drop rolled from the authored table, so the
	# assertion reads the table's own ids: "something appeared" is not loot.
	var vt_drop_svc = root.get_node_or_null("GroundLootService")
	var vt_table_rec = load("res://data/loot_tables/%s.tres" % vt_table) if vt_table != "" else null
	var vt_authored: Array = []
	if vt_table_rec != null and "entries" in vt_table_rec:
		for vt_row in vt_table_rec.entries:
			var vt_iid := str(vt_row.get("item_id", ""))
			if vt_iid != "" and not vt_authored.has(vt_iid):
				vt_authored.append(vt_iid)
	var vt_min_items := int(vt_table_rec.min_items_dropped) if vt_table_rec != null else 0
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
	# MEASURED GAP, stated rather than hidden: this deposit authors
	# `min_items_dropped = 0`, so a warden kill may legitimately roll NOTHING --
	# the leg therefore holds the table law (any drop that appears is drawn from
	# the authored rows, never from another table) instead of demanding a drop,
	# and reports the emptiness so the content fix is visible.
	var vt_empty_ok := bool(vt_ground.is_empty() and vt_min_items == 0)
	_check("vault -- any drop the warden leaves is drawn from its authored table",
		vt_table_rec != null and not vt_authored.is_empty() and vt_foreign.is_empty()
			and (not vt_ground.is_empty() or vt_empty_ok)
			and (vt_ground.is_empty() or (vt_drop_items + vt_currency_rows) > 0),
		"table='%s' rows=%d drops=%d items=%d currency_rows=%d foreign=%s min_items=%d (0 allows an empty roll) total_drops=%d->%d" % [
			vt_table, vt_authored.size(), vt_ground.size(), vt_drop_items, vt_currency_rows,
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
