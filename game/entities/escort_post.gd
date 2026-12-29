## EscortPost -- the waiting carrier an ESCORT objective walks (round 108).
##
## One node per `escort` row in `data/balance/errands.tres`, placed by
## `VillageProps.build_errand_sites` at the row's seat on the spawn frame.
## Press E in reach -> `ErrandService.begin_escort(player_id, errand_id)` starts
## the real walk: the carrier's own body is the node that follows the player,
## and arriving at the row's destination with the carrier in tow completes the
## ESCORT objective. The post only OWNS its look and its prompt; the walk and
## the credit law live in ErrandService / QuestService.
extends Node3D

const NotifKind = preload("res://core/notifications/notification_kind.gd").NotifKind

## The errand row this post stands for (set by the builder before add_child).
@export var errand_id: String = ""
## Player-facing name from the catalog row ("the seed-carrier to Haven").
@export var display_name: String = "the waiting carrier"
## Where the walk ends ("the field road"); shown in the prompt.
@export var destination_name: String = "the marker"

var _delivered: bool = false
var _token_mat: StandardMaterial3D = null
var _light: OmniLight3D = null


func _ready() -> void:
	add_to_group("escort_posts")
	_build_visuals()


func _build_visuals() -> void:
	var cloth := StandardMaterial3D.new()
	cloth.albedo_color = Color(0.42, 0.34, 0.26)
	cloth.roughness = 0.85
	var skin := StandardMaterial3D.new()
	skin.albedo_color = Color(0.80, 0.66, 0.54)
	skin.roughness = 0.8
	var pack_mat := StandardMaterial3D.new()
	pack_mat.albedo_color = Color(0.50, 0.40, 0.24)
	pack_mat.roughness = 0.9
	# Torso (capsule) + head (sphere) + seed satchel on the back.
	var torso := MeshInstance3D.new()
	torso.name = "Torso"
	var cap := CapsuleMesh.new()
	cap.radius = 0.32
	cap.height = 1.15
	# T103: a 1.15 m torso stand-in: 10x5 = 360 tris, was the 64x8 default at 3,456.
	cap.radial_segments = 10
	cap.rings = 5
	torso.mesh = cap
	torso.material_override = cloth
	torso.position = Vector3(0, 0.62, 0)
	add_child(torso)
	var head := MeshInstance3D.new()
	head.name = "Head"
	var sph := SphereMesh.new()
	sph.radius = 0.22
	sph.height = 0.44
	# T103: a 0.22 m head on a real visible prop: 12x6 = 168 tris, was the 64x32 default at 4,224.
	# T106: raised to 14x7 = 224 tris -- the T103 3x crop showed faint faceting on
	# the silhouette; 14x7 reads round at crop magnification for +56 tris.
	sph.radial_segments = 14
	sph.rings = 7
	head.mesh = sph
	head.material_override = skin
	head.position = Vector3(0, 1.38, 0)
	add_child(head)
	var satchel := MeshInstance3D.new()
	satchel.name = "Satchel"
	var box := BoxMesh.new()
	box.size = Vector3(0.42, 0.44, 0.24)
	satchel.mesh = box
	satchel.material_override = pack_mat
	satchel.position = Vector3(0, 0.95, -0.34)
	add_child(satchel)
	# Gold way-token above the head so the post reads at a distance.
	_token_mat = StandardMaterial3D.new()
	_token_mat.albedo_color = Color(0.92, 0.76, 0.30)
	_token_mat.emission_enabled = true
	_token_mat.emission = Color(0.95, 0.78, 0.30)
	_token_mat.emission_energy_multiplier = 1.2
	var token := MeshInstance3D.new()
	token.name = "WayToken"
	var torus := TorusMesh.new()
	torus.inner_radius = 0.20
	torus.outer_radius = 0.32
	# T103: a 0.32 m way-token ring: 24x10 = 480 tris, was 64x32 = 4,096.
	torus.rings = 24
	torus.ring_segments = 10
	token.mesh = torus
	token.material_override = _token_mat
	token.position = Vector3(0, 1.95, 0)
	add_child(token)
	_light = OmniLight3D.new()
	_light.name = "TokenLight"
	_light.light_color = Color(0.95, 0.80, 0.42)
	_light.light_energy = 0.7
	_light.omni_range = 4.0
	_light.position = Vector3(0, 2.0, 0)
	add_child(_light)


## Player pressed E at this post: ask ErrandService to start the walk.
func try_interact(player) -> Dictionary:
	var es = get_node_or_null("/root/ErrandService") if is_inside_tree() else null
	if es == null or not es.has_method("begin_escort"):
		return {"ok": false, "reason": "ErrandService missing",
			"message": "No one can walk with you right now."}
	if player == null or not ("entity_id" in player):
		return {"ok": false, "reason": "no_player", "message": ""}
	return es.begin_escort(str(player.entity_id), errand_id)


## Prompt shown by the globe body's proximity read ("[E] Escort ...").
func get_interaction_prompt() -> String:
	if display_name.is_empty():
		return "[E] Escort"
	return "[E] Escort %s" % display_name


## The walk arrived: the token dims and the post reads as waiting again, so a
## repeatable quest can be walked a second time.
func mark_delivered() -> void:
	_delivered = true
	if _token_mat != null:
		_token_mat.emission_energy_multiplier = 0.15
	if _light != null:
		_light.light_energy = 0.15


## True after a completed walk (observable for receipts).
func is_delivered() -> bool:
	return _delivered
