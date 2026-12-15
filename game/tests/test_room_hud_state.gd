## test_room_hud_state -- the minimap in a room shows the ROOM, not the village.
##
## Measured live (round 137, frame see_rv137_001.png): a hero in Gloamwood
## Depths stood on the room's dark floor with "Gloamwood Depths" on the minimap
## plaque, while the disk still painted the VILLAGE: the world terrain bake,
## the village's markers (NPC dots, the ankh, the gate) and the village map.
## The room's floor line is authored in the room's own frame and lies on the
## village's surface in world coordinates, so the radar bake may not paint the
## world there and a world marker is not on the room's plate.
##
## Legs, on a real room and a real world zone:
##   A  the minimap, ZoneManager and EntityService load
##   B  the control: a world zone asks for the terrain bake (no zone texture)
##   C  a room paints the room's own plate, never the terrain bake
##   D  the room's landmarks are cleared (no world pins on the plate)
##   E  the plaque resolves the room's own name from its id
##   F  a marker of a body in another zone is hidden in the room, the room's own shows
##   G  fails-first: outside a room every body's marker is shown, and the layer toggles still rule
##
## Run: godot --headless --path game --script res://tests/test_room_hud_state.gd
extends SceneTree

const ZONE: String = "zone_dungeon_forest_depths"
const HOME_ZONE: String = "zone_village_center"
const MINIMAP_SCRIPT: String = "res://ui/components/minimap.gd"
const BODY_SCRIPT: String = "res://core/entities/entity.gd"

var _pass: int = 0
var _fail: int = 0


func _init() -> void:
	call_deferred("_run")


func _check(label: String, ok: bool, detail: String = "") -> void:
	if ok:
		_pass += 1
		print("PASS: %s%s" % [label, (" -- " + detail) if detail != "" else ""])
	else:
		_fail += 1
		print("FAIL: %s%s" % [label, (" -- " + detail) if detail != "" else ""])


func _run() -> void:
	await process_frame
	var zm = root.get_node_or_null("ZoneManager")
	var es = root.get_node_or_null("EntityService")
	var svc = root.get_node_or_null("SpawnService")
	var mm_script: GDScript = load(MINIMAP_SCRIPT)
	var body_script: GDScript = load(BODY_SCRIPT)
	var ready_ok: bool = zm != null and es != null and svc != null and mm_script != null and body_script != null
	_check("A the minimap, ZoneManager, EntityService and the body script load", ready_ok,
		"minimap=%s zones=%s entities=%s spawn=%s body=%s" % [str(mm_script != null),
			str(zm != null), str(es != null), str(svc != null), str(body_script != null)])
	if not ready_ok:
		_finish()
		return
	if zm._zones.is_empty() and zm.has_method("load_zones"):
		zm.load_zones()
	var room: String = str(zm.create_instance(ZONE, "hud_room_owner"))
	_check("A2 a real dungeon room opens", room != "" and zm.is_room_id(room), "room='%s'" % room)
	if room == "":
		_finish()
		return
	var room_zone = zm.get_zone(room)
	var world_zone = zm.get_zone(HOME_ZONE)
	var mm = mm_script.new()
	root.add_child(mm)
	await process_frame
	var consts: Dictionary = mm_script.get_script_constant_map()
	var mm_map: TextureRect = mm.get("_map_texture")

	# -- B the control: a world zone asks for the terrain bake -------------
	mm.call("_apply_zone_backdrop", world_zone)
	_check("B a world zone asks the minimap for the terrain bake (no authored backdrop)",
		world_zone != null and mm.get("_zone_texture") == null and bool(mm.get("_bake_busy")),
		"zone_texture=%s bake_busy=%s" % [str(mm.get("_zone_texture")),
			str(mm.get("_bake_busy"))])

	# -- C the room paints its own plate, never the terrain bake -----------
	mm.call("_apply_zone_backdrop", room_zone)
	var tex = mm.get("_zone_texture")
	var tex_img: Image = (tex as Texture2D).get_image() if tex is Texture2D else null
	_check("C a room paints the room's own plate and never the world terrain",
		room_zone != null and tex != null and not bool(mm.get("_bake_busy"))
			and not bool(mm.get("_bake_ready"))
			and mm_map != null and mm_map.texture == tex
			and tex_img != null and tex_img.get_width() == 64 and tex_img.get_height() == 64,
		"zone_texture=%s bake_busy=%s bake_ready=%s map texture set=%s size=%s" % [
			str(tex != null), str(mm.get("_bake_busy")), str(mm.get("_bake_ready")),
			str(mm_map != null and mm_map.texture == tex),
			("%dx%d" % [tex_img.get_width(), tex_img.get_height()]) if tex_img != null else "none"])

	# -- D the room clears the world's static landmarks --------------------
	var landmark_type: int = int(consts.get("MARKER_ANKH", 11))
	mm.call("add_marker", "LANDMARK_room_probe", Vector3(0.0, 0.0, 0.0), landmark_type, "Village Ankh")
	var landmarks: Array = mm.get("_static_landmarks")
	landmarks.append("LANDMARK_room_probe")
	mm.call("_apply_zone_backdrop", room_zone)
	var markers: Dictionary = mm.get("_entity_markers")
	_check("D a room's backdrop clears the world's static landmarks (no village pin on the plate)",
		not markers.has("LANDMARK_room_probe") and (mm.get("_static_landmarks") as Array).is_empty(),
		"landmark kept=%s static list=%d" % [str(markers.has("LANDMARK_room_probe")),
			(mm.get("_static_landmarks") as Array).size()])

	# -- E the plaque names the room from its room id ----------------------
	mm.call("set_zone_id", room)
	_check("E the plaque resolves the room's own name from the room id",
		str(mm.call("zone_text_now")) == "Gloamwood Depths",
		"plaque '%s' for room '%s'" % [str(mm.call("zone_text_now")), room])

	# -- F a world body's marker is hidden in the room, the room's own shows
	var world_body = body_script.new()
	world_body.entity_id = "hud_world_body"
	world_body.display_name = "hud_world_body"
	world_body.level = 60
	world_body.entity_type = body_script.EntityType.PLAYER
	root.add_child(world_body)
	es.register_entity(world_body, null, "hud_world_body")
	if world_zone != null:
		zm.entity_enter_zone(world_body, world_zone)
	var room_body = body_script.new()
	room_body.entity_id = "hud_room_body"
	room_body.display_name = "hud_room_body"
	room_body.level = 60
	room_body.entity_type = body_script.EntityType.PLAYER
	root.add_child(room_body)
	es.register_entity(room_body, null, "hud_room_body")
	var entered_room: bool = zm.entity_enter_zone(room_body, room_zone) if room_zone != null else false
	var world_in_room: bool = bool(mm.call("_marker_shown_in_room", "hud_world_body", room))
	var own_in_room: bool = bool(mm.call("_marker_shown_in_room", "hud_room_body", room))
	_check("F a room hides a marker of a body in another zone and shows the room's own",
		entered_room and not world_in_room and own_in_room,
		"world body entered the room: %s -> shown in room %s; room body entered: %s -> shown in room %s" % [
			str(zm.get_entity_zone_id(world_body)), str(world_in_room),
			str(zm.get_entity_zone_id(room_body)), str(own_in_room)])

	# -- G fails-first: outside a room every body's marker is shown --------
	var world_shown_global: bool = bool(mm.call("_marker_shown_in_room", "hud_world_body", ""))
	var npc_type: int = int(consts.get("MARKER_NPC", 2))
	mm.set("_show_npcs", false)
	var npc_off: bool = not bool(mm.call("_layer_shows", npc_type))
	mm.set("_show_npcs", true)
	var npc_on: bool = bool(mm.call("_layer_shows", npc_type))
	_check("G fails-first: outside a room a world body's marker is shown, and the layer toggles still rule",
		world_shown_global and npc_off and npc_on,
		"shown on the globe=%s, layer shows NPC off/on=%s/%s" % [str(world_shown_global),
			str(npc_off), str(npc_on)])

	# -- H the death screen in a room offers no world ankh --------------------
	# Measured live (round 136): the death screen in Gloamwood listed
	# `[NEAREST ANKH] Village Ankh`; picking it would have left the room. One
	# ankh stands in the tree, so the world body's screen MUST offer it: the
	# room screen offers no ankh row, and the world screen still does. The
	# screen reads a REAL player body (health, respawn fields), so the two
	# bodies here are player bodies, not bare entities.
	var GP: GDScript = load("res://entities/globe_player.gd")
	var ui_mgr = root.get_node_or_null("RespawnUIManager")
	var ankh = null
	var ankh_script: GDScript = load("res://core/schemas/ankh.gd")
	if ankh_script != null:
		ankh = ankh_script.new()
		ankh.ankh_id = "hud_village_ankh"
		ankh.display_name = "Village Ankh"
		ankh.zone_id = HOME_ZONE
		root.add_child(ankh)
		if ankh is Node3D:
			(ankh as Node3D).global_position = Vector3(1.0, 0.0, 0.0)
		ankh.add_to_group("ankhs")
	var room_modes: Array = []
	var world_modes: Array = []
	var wbody = null
	var rbody = null
	if ui_mgr != null and GP != null:
		wbody = GP.new()
		wbody.entity_id = "hud_ankh_world"
		wbody.level = 60
		root.add_child(wbody)
		es.register_entity(wbody, null, "hud_ankh_world")
		if world_zone != null:
			zm.entity_enter_zone(wbody, world_zone)
		rbody = GP.new()
		rbody.entity_id = "hud_ankh_room"
		rbody.level = 60
		root.add_child(rbody)
		es.register_entity(rbody, null, "hud_ankh_room")
		if room_zone != null:
			zm.entity_enter_zone(rbody, room_zone)
		await process_frame
		for o in ui_mgr.call("_get_respawn_options", rbody):
			if o is Dictionary:
				room_modes.append(str(o.get("mode", "")))
		for o in ui_mgr.call("_get_respawn_options", wbody):
			if o is Dictionary:
				world_modes.append(str(o.get("mode", "")))
	var room_has_ankh: bool = room_modes.has("ankh") or room_modes.has("nearest_ankh")
	var world_has_ankh: bool = world_modes.has("nearest_ankh") or world_modes.has("ankh")
	_check("H the death screen in a room offers no world ankh (the world screen still does)",
		ui_mgr != null and ankh != null and not room_has_ankh and world_has_ankh,
		"room options %s, world options %s, ankh '%s'" % [str(room_modes), str(world_modes),
			str(ankh.display_name) if ankh != null else "none"])
	if ankh != null:
		ankh.queue_free()
	for b in [wbody, rbody]:
		if b != null:
			zm.entity_exit_zone(b)
			es.unregister_entity(b)
			b.queue_free()

	zm.entity_exit_zone(world_body)
	zm.entity_exit_zone(room_body)
	es.unregister_entity(world_body)
	es.unregister_entity(room_body)
	world_body.queue_free()
	room_body.queue_free()
	mm.queue_free()
	zm.destroy_instance(room)
	_finish()


func _finish() -> void:
	print("ROOM HUD STATE: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 and _pass > 0 else 1)
