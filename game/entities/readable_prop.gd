## ReadableProp -- a notice board or a lore source standing in the world.
##
## Round 24 world lane. One entity covers both physical kinds:
##   source_kind == "notice_board"  -> E opens the zone's NoticeBoardUI
##   source_kind == "lore"          -> E opens LoreUI on that source and
##                                     records it read through LoreService
##
## Joins the "readables" group so the player's E chain and HUD prompt resolve
## it like waystones and concord stones. No gameplay state lives here beyond
## identity; the panels and services own the rules.
extends Node3D

const MARKER_GROUP: String = "readables"

var source_kind: String = "notice_board"
var record_id: String = ""
var zone_id: String = ""
var display_name: String = "Notice Board"
var prop_kind: String = "board"


func _ready() -> void:
	add_to_group(MARKER_GROUP)
	_build_visuals()


func setup(p_kind: String, p_record_id: String, p_zone_id: String, p_name: String, p_prop_kind: String = "board") -> void:
	source_kind = p_kind
	record_id = p_record_id
	zone_id = p_zone_id
	display_name = p_name
	prop_kind = p_prop_kind


func get_interaction_prompt() -> String:
	if source_kind == "notice_board":
		return "[E] Read the notice board"
	if source_kind == "mail_post":
		return "[E] Check %s" % display_name
	return "[E] Read %s" % display_name


func try_interact(player) -> Dictionary:
	var mm = _menu_manager()
	if mm == null:
		return {"ok": false, "reason": "MenuManager missing", "message": "%s waits, but there is no UI to open." % display_name}
	var pid := ""
	if player != null:
		if "player_id" in player and str(player.player_id) != "":
			pid = str(player.player_id)
		elif "entity_id" in player:
			pid = str(player.entity_id)
	if source_kind == "notice_board":
		if mm.has_method("open_notice_board"):
			mm.open_notice_board(zone_id, pid)
			return {"ok": true, "reason": "board_opened", "message": "You read %s." % display_name}
		return {"ok": false, "reason": "no_board_door", "message": "The board is silent."}
	if source_kind == "mail_post":
		if mm.has_method("open_mail"):
			var delivery: Dictionary = {}
			if pid != "":
				var ms = _mail_service()
				if ms != null and ms.has_method("deliver_post"):
					delivery = ms.deliver_post(record_id, pid)
			mm.open_mail(pid)
			var result := {"ok": true, "reason": "mail_opened", "message": "You check %s." % display_name}
			if not delivery.is_empty():
				result["delivery"] = delivery
				if str(delivery.get("reason", "")) == "quest_required":
					result["message"] = str(delivery.get("sentence", result["message"]))
			return result
		return {"ok": false, "reason": "no_mail_door", "message": "The post is sealed."}
	if mm.has_method("open_lore_source"):
		mm.open_lore_source(record_id, pid, zone_id)
		return {"ok": true, "reason": "lore_opened", "message": "You read %s." % display_name}
	return {"ok": false, "reason": "no_lore_door", "message": "The page is silent."}


func _mail_service():
	var tree := get_tree()
	if tree == null or tree.root == null:
		return null
	return tree.root.get_node_or_null(NodePath("MailService"))


func _menu_manager():
	var tree := get_tree()
	if tree == null or tree.root == null:
		return null
	var root_node := tree.root.get_node_or_null("HudLayer")
	if root_node != null:
		var mm_node := root_node.find_child("MenuManager", true, false)
		if mm_node != null:
			return mm_node
	var script = load("res://ui/components/menu_manager.gd")
	if script != null and "instance" in script:
		return script.instance
	return null


## Visual stand-in built from primitives so every board and lore source reads
## as its own physical thing in the world: a timber notice board, or a stone
## plinth / reading stand carrying a book, plaque, log or note.
func _build_visuals() -> void:
	var wood := StandardMaterial3D.new()
	wood.albedo_color = Color(0.31, 0.21, 0.13)
	wood.roughness = 0.85
	var parchment := StandardMaterial3D.new()
	parchment.albedo_color = Color(0.86, 0.8, 0.64)
	parchment.roughness = 0.9
	var stone := StandardMaterial3D.new()
	stone.albedo_color = Color(0.42, 0.44, 0.47)
	stone.roughness = 0.95
	var gold := StandardMaterial3D.new()
	gold.albedo_color = Color(0.84, 0.68, 0.28)
	gold.roughness = 0.5
	if source_kind == "notice_board":
		_add_box("PostLeft", Vector3(0.14, 1.5, 0.14), Vector3(-0.62, 0.75, 0), wood)
		_add_box("PostRight", Vector3(0.14, 1.5, 0.14), Vector3(0.62, 0.75, 0), wood)
		_add_box("BoardBack", Vector3(1.7, 0.95, 0.1), Vector3(0, 1.55, 0), wood)
		_add_box("BoardFace", Vector3(1.5, 0.78, 0.04), Vector3(0, 1.55, 0.07), parchment)
		_add_box("BoardRoof", Vector3(1.9, 0.1, 0.24), Vector3(0, 2.08, 0), wood)
		_add_label(Vector3(0, 2.42, 0), display_name, Color(0.96, 0.88, 0.66))
		return
	if source_kind == "mail_post":
		# A letter post: a timber stake, a sealed dispatch box with a brass band,
		# a slot plate and a small gold flag so it reads as mail from a distance.
		_add_box("PostStake", Vector3(0.18, 1.35, 0.18), Vector3(0, 0.67, 0), wood)
		_add_box("PostBase", Vector3(0.5, 0.12, 0.5), Vector3(0, 0.06, 0), stone)
		_add_box("MailBox", Vector3(0.72, 0.5, 0.52), Vector3(0, 1.55, 0), wood)
		_add_box("MailBoxLid", Vector3(0.8, 0.08, 0.6), Vector3(0, 1.84, 0), stone)
		_add_box("BrassBand", Vector3(0.74, 0.06, 0.54), Vector3(0, 1.5, 0), gold)
		_add_box("SlotPlate", Vector3(0.34, 0.05, 0.03), Vector3(0, 1.66, 0.27), gold)
		_add_box("PostFlag", Vector3(0.06, 0.3, 0.06), Vector3(0.42, 1.9, 0), gold)
		_add_label(Vector3(0, 2.35, 0), display_name, Color(0.96, 0.88, 0.66))
		return
	# Lore source: a plinth with a readable slab/cover on top, colour-keyed by kind.
	var slab := parchment
	var slab_size := Vector3(0.7, 0.5, 0.12)
	match prop_kind:
		"plaque":
			slab = stone
			slab_size = Vector3(0.9, 0.6, 0.12)
		"book":
			slab = parchment
			slab_size = Vector3(0.62, 0.18, 0.46)
		"log":
			slab = wood
			slab_size = Vector3(0.8, 0.2, 0.5)
		"notice", "note":
			slab = parchment
			slab_size = Vector3(0.5, 0.36, 0.06)
	_add_box("Plinth", Vector3(0.85, 0.85, 0.85), Vector3(0, 0.42, 0), stone)
	_add_box("ReadingSlab", slab_size, Vector3(0, 1.05, 0), slab)
	if prop_kind == "plaque":
		_add_box("PlaqueTrim", Vector3(1.0, 0.08, 0.18), Vector3(0, 1.38, 0), gold)
	if prop_kind in ["book", "log"]:
		_add_box("Spine", Vector3(0.08, slab_size.y + 0.04, slab_size.z + 0.03), Vector3(-slab_size.x * 0.5, 1.05, 0), gold)
	_add_label(Vector3(0, 1.85, 0), display_name, Color(0.96, 0.88, 0.66))


func _add_box(node_name: String, size: Vector3, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mesh := MeshInstance3D.new()
	mesh.name = node_name
	var box := BoxMesh.new()
	box.size = size
	mesh.mesh = box
	mesh.position = pos
	mesh.material_override = mat
	add_child(mesh)
	return mesh


## The world-space marker text is SHORT: the full display_name stays on the
## prompt and the read panel. Long proper names ("Drowned Causeway Notice
## Board") overlapped their neighbours and clipped at frame edges at hub
## reading distance (round-30 frames).
func _world_label() -> String:
	if source_kind == "notice_board":
		return "Notice Board"
	if source_kind == "mail_post":
		return "Letter Post"
	match prop_kind:
		"plaque":
			return "Plaque"
		"book":
			return "Book"
		"log":
			return "Log"
	return "Note"


func _add_label(pos: Vector3, _text: String, color: Color) -> void:
	var label := Label3D.new()
	label.name = "TitleLabel"
	label.text = _world_label()
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.font_size = 26
	label.outline_size = 6
	label.pixel_size = 0.0065
	label.position = pos
	label.modulate = color
	label.visibility_range_end = 90.0
	label.visibility_range_end_margin = 4.0
	label.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	add_child(label)
