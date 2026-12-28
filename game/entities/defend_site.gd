## DefendSite -- the waking stone a DEFEND objective holds (round 108).
##
## One node per `defend` row in `data/balance/errands.tres`, placed by
## `VillageProps.build_errand_sites` at the row's seat on the spawn frame.
## Press E in reach -> `ErrandService.wake_site(player_id, errand_id)`: the
## stone wakes, and every whole second the player stays inside the row's
## `radius_m` steadies it. The light climbs from cold blue to gold as the hold
## advances; when ErrandService marks the stone defended the light holds gold.
## The site only OWNS its look and its prompt; the hold law is ErrandService's.
extends Node3D

@export var errand_id: String = ""
@export var display_name: String = "the waking stone"

var _waking: bool = false
var _crystal_mat: StandardMaterial3D = null
var _light: OmniLight3D = null
var _pulse: float = 0.0

const COLD: Color = Color(0.45, 0.68, 0.95)
const GOLD: Color = Color(0.95, 0.78, 0.30)


func _ready() -> void:
	add_to_group("defend_sites")
	_build_visuals()
	# T103 idle ticker: the pulse / light loop only runs once the stone wakes.
	set_process(false)


func _build_visuals() -> void:
	var stone := StandardMaterial3D.new()
	stone.albedo_color = Color(0.50, 0.50, 0.52)
	stone.roughness = 0.9
	# The standing stone: a tapered column on a round footing.
	var pillar := MeshInstance3D.new()
	pillar.name = "Pillar"
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.42
	cyl.bottom_radius = 0.70
	cyl.height = 2.10
	cyl.radial_segments = 7
	pillar.mesh = cyl
	pillar.material_override = stone
	pillar.position = Vector3(0, 1.05, 0)
	add_child(pillar)
	var foot := MeshInstance3D.new()
	foot.name = "Footing"
	var foot_mesh := CylinderMesh.new()
	foot_mesh.top_radius = 0.95
	foot_mesh.bottom_radius = 1.15
	foot_mesh.height = 0.22
	# T103: a 1.15 m footing: 14x1 = 84 tris, was the 64x4 default at 768.
	foot_mesh.radial_segments = 14
	foot_mesh.rings = 1
	foot.mesh = foot_mesh
	foot.material_override = stone
	foot.position = Vector3(0, 0.11, 0)
	add_child(foot)
	# Three crystals around the crown; they carry the cold-to-gold light.
	_crystal_mat = StandardMaterial3D.new()
	_crystal_mat.albedo_color = COLD
	_crystal_mat.emission_enabled = true
	_crystal_mat.emission = COLD
	_crystal_mat.emission_energy_multiplier = 1.1
	for k in range(3):
		var a: float = TAU * float(k) / 3.0
		var crystal := MeshInstance3D.new()
		crystal.name = "Crystal%d" % k
		var cone := CylinderMesh.new()
		cone.top_radius = 0.0
		cone.bottom_radius = 0.16
		cone.height = 0.72
		cone.radial_segments = 5
		crystal.mesh = cone
		crystal.material_override = _crystal_mat
		crystal.position = Vector3(cos(a) * 0.46, 2.42, sin(a) * 0.46)
		add_child(crystal)
	_light = OmniLight3D.new()
	_light.name = "StoneLight"
	_light.light_color = COLD
	_light.light_energy = 0.5
	_light.omni_range = 7.5
	_light.position = Vector3(0, 2.4, 0)
	add_child(_light)


func _process(delta: float) -> void:
	if _light == null:
		return
	_pulse += delta
	if not _waking:
		return
	var es = get_node_or_null("/root/ErrandService") if is_inside_tree() else null
	if es == null or not es.has_method("is_defended"):
		return
	if bool(es.is_defended(errand_id)):
		_apply_fraction(1.0)
		return
	var row: Dictionary = es.errand(errand_id) if es.has_method("errand") else {}
	var required: float = maxf(1.0, float(row.get("hold_seconds", 1)))
	var progress: float = float(es.defend_progress(errand_id))
	_apply_fraction(clampf(progress / required, 0.0, 1.0))


func _apply_fraction(frac: float) -> void:
	var tint: Color = COLD.lerp(GOLD, frac)
	_crystal_mat.albedo_color = tint
	_crystal_mat.emission = tint
	_crystal_mat.emission_energy_multiplier = 0.9 + 0.8 * frac
	_light.light_color = tint
	_light.light_energy = 0.5 + 0.6 * frac + 0.08 * sin(_pulse * 2.2)


## Player pressed E at this stone: ask ErrandService to wake it.
func try_interact(player) -> Dictionary:
	var es = get_node_or_null("/root/ErrandService") if is_inside_tree() else null
	if es == null or not es.has_method("wake_site"):
		return {"ok": false, "reason": "ErrandService missing",
			"message": "The stone is cold and will not wake."}
	if player == null or not ("entity_id" in player):
		return {"ok": false, "reason": "no_player", "message": ""}
	var result: Dictionary = es.wake_site(str(player.entity_id), errand_id)
	if bool(result.get("ok", false)):
		_waking = true
		set_process(true)
	return result


## Prompt shown by the globe body's proximity read.
func get_interaction_prompt() -> String:
	if display_name.is_empty():
		return "[E] Wake the stone"
	return "[E] Wake %s" % display_name


## True once the stone was woken this session (observable for receipts).
func is_waking() -> bool:
	return _waking
