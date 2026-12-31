## play_world_loop.gd - the body half of the vertical slice.
##
## The two beats that need a WORLD (physics, input, a mounted skeleton, a live
## animation player), split out of `play_vertical_slice.gd` so each file keeps a
## meaningful stall guard and the core loop can grow without dragging 3D physics
## along with it:
##
##  20. DRESS   the six-piece authored set equips through the real door and the
##              BODY wears eight meshes on eight bones, pairs on both sides.
##  21. MOVE    the clip a player sees is chosen from SPEED by the rigstruct
##              contract: walk, run, a flinch that outranks the stride and hands
##              it back, then idle.
##
## The two dungeon runs moved to `play_dungeon_run.gd` when this file reached
## 130 s: rooms and bodies grow for different reasons. All slices share
## `support/slice_harness.gd`.
##
## Run:
##   godot --headless --path game --script res://tests/play_world_loop.gd
##
## Exit 0 = every beat passed. Any FAIL line exits 1; zero checks exits 2.
extends "res://tests/support/slice_harness.gd"


## A stall guard, not a performance target: these beats run real physics frames
## (50-100 ms each on a box running several lanes) and read the animation player
## between them. 90 s is ~2x the measured time once the dungeon runs left.
func watchdog_seconds() -> float:
	return 90.0


func title() -> String:
	return "WORLD LOOP"


func stages() -> void:
	var pid := str(_player.entity_id)

	# The harness boots the world and arms the services; these beats need the
	# boot wave settled before the body is read (a hero mid-spawn reports no
	# mounted skeleton).
	await _wait(0.5)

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
	# The set is AUTHORED WITH LEVEL FLOORS (breastplate 10, pauldrons 8, girdle 6,
	# helm 5, cloak/boots 4), and Item.wear_refusal rightly refuses every piece on
	# the level-1 boot hero -- a level-1 body wearing the level-10 breastplate is
	# the defect the wear gate closed. Stage the hero at the set's OWN highest
	# floor through the real XP door, then ask whether the six pieces mount.
	var dr_need_level := 1
	for dr_id in dr_pieces:
		var dr_rec_lvl = load("res://data/items/%s.tres" % dr_id)
		if dr_rec_lvl != null:
			dr_need_level = maxi(dr_need_level, int(dr_rec_lvl.required_level))
	var dr_lvl_guard := 0
	while int(_player.level) < dr_need_level and dr_lvl_guard < 60:
		_player.add_experience(int(_player.experience_to_next_level))
		await _wait(0.02)
		dr_lvl_guard += 1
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
	# body resumes the stride rather than snapping to idle. The flinch stops the
	# body, so the recovery runs back UP through the walk band -- refill the tank
	# the sprint leg spent, or the run band is unreachable for a reason that is
	# not the clip law.
	_player.current_stamina = float(_player.max_stamina)
	_player.take_damage(1, null, "physical", false)
	var mv_hurt := _body_clip()
	var mv_os := str(_rig().get("one_shot_state")) if _rig() != null else ""
	_check("move -- a landed blow flinches a running body",
		mv_hurt == "hurt" and mv_os == "hurt",
		"clip='%s' one_shot='%s'" % [mv_hurt, mv_os])
	var mv_back := ""
	# THE HURT ONE-SHOT IS LONG, and the frame that ends it is not a fixed
	# distance away: measured at 169-171 physics frames on this host, so a
	# 120-frame window expired while the flinch was STILL playing and graded
	# clip='' -- the leg never saw the one-shot end at all.
	for mv_i in range(400):
		await physics_frame
		var mv_rig_now = _rig()
		if mv_rig_now != null and not bool(mv_rig_now.call("is_playing_one_shot")):
			# The rig clears its one-shot at the END of the physics step, the clip
			# follows on the next frame, and a flinch STOPS the body -- so the
			# recovery climbs from rest back through the walk band into the run
			# band (measured: run at settle frame 230). Poll a bounded window for
			# the STRIDE and still fail if it never returns; an empty clip is the
			# one-frame gap before the stride is re-applied, not a stride.
			for mv_settle in range(600):
				await physics_frame
				var mv_now := _body_clip()
				if mv_now != "":
					mv_back = mv_now
				if mv_back == "run":
					break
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


	_finish()
