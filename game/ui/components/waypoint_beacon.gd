## WaypointBeacon - Visual indicator for waypoints in game world
## Creates a pillar of light / marker that can be seen from a distance
extends Node3D
# NOTE: WaypointService is an autoload; reference it directly.


# Beacon components -- the pillar draws through an ImmediateMesh on
# a MeshInstance3D (ImmediateMeshInstance3D is not a Godot class; the
# original orphan used a name that never compiled).
var _pillar: MeshInstance3D
var _pillar_mesh: ImmediateMesh
var _base: MeshInstance3D
var _base_disc: MeshInstance3D
var _icon_label: Label3D
var _particles: GPUParticles3D

## The base is a rune circle, not a filled puddle: a flat ring plus a faint
## inner disc. The alphas are the authored look and survive `setup()` recolours.
const BASE_RING_ALPHA: float = 0.85
const BASE_DISC_ALPHA: float = 0.18

## The Graphics tab's "Particle Effects" switch hides this group rather than
## walking the tree; the beacon joins it so the service can find it.
const PARTICLE_GROUP := "world_particles"

# State
var _waypoint_id: String = ""
var _is_visible: bool = false
var _color: Color = UIStyles.COLORS.info
var _height_offset: float = 50.0

func _ready() -> void:
	_setup_beacon()
	visible = false

func _setup_beacon() -> void:
	# Base ring: a flat torus (a rune circle) instead of a filled cylinder.
	_base = MeshInstance3D.new()
	_base.name = "Base"
	var torus := TorusMesh.new()
	torus.inner_radius = 1.85
	torus.outer_radius = 2.1
	torus.rings = 40
	torus.ring_segments = 8
	_base.mesh = torus
	_base.position = Vector3(0, 0.06, 0)
	_base.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(_color.r, _color.g, _color.b, BASE_RING_ALPHA)
	mat.emission_enabled = true
	mat.emission = _color
	mat.emission_energy_multiplier = 1.6
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_base.material_override = mat
	add_child(_base)

	# Inner disc: a thin, faint glow inside the ring (never a solid puddle).
	_base_disc = MeshInstance3D.new()
	_base_disc.name = "BaseDisc"
	var disc := CylinderMesh.new()
	disc.top_radius = 1.78
	disc.bottom_radius = 1.78
	disc.height = 0.03
	_base_disc.mesh = disc
	_base_disc.position = Vector3(0, 0.03, 0)
	_base_disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var disc_mat := StandardMaterial3D.new()
	disc_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	disc_mat.albedo_color = Color(_color.r, _color.g, _color.b, BASE_DISC_ALPHA)
	disc_mat.emission_enabled = true
	disc_mat.emission = _color
	disc_mat.emission_energy_multiplier = 0.8
	disc_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_base_disc.material_override = disc_mat
	add_child(_base_disc)

	# Pillar (cone)
	_pillar = MeshInstance3D.new()
	_pillar.name = "Pillar"
	_pillar_mesh = ImmediateMesh.new()
	_pillar.mesh = _pillar_mesh
	var pillar_mat := StandardMaterial3D.new()
	pillar_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	pillar_mat.albedo_color = _color
	pillar_mat.emission_enabled = true
	pillar_mat.emission = _color
	pillar_mat.emission_energy_multiplier = 2.0
	pillar_mat.vertex_color_use_as_albedo = true
	pillar_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_pillar.material_override = pillar_mat
	add_child(_pillar)

	# 3D Label
	_icon_label = Label3D.new()
	_icon_label.name = "IconLabel"
	_icon_label.text = ""
	_icon_label.font_size = 48
	_icon_label.pixel_size = 0.01
	_icon_label.modulate = Color(1, 1, 0.8)
	_icon_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_icon_label.position = Vector3(0, 5, 0)
	add_child(_icon_label)

	# Particles (floating light)
	_particles = GPUParticles3D.new()
	_particles.name = "Particles"
	var sphere := SphereMesh.new()
	sphere.radius = 0.5
	sphere.height = 1.0
	_particles.draw_pass_1 = sphere
	_particles.amount = 50
	_particles.lifetime = 3.0
	_particles.explosiveness = 0.8
	_particles.randomness = 0.5

	var particle_mat := ParticleProcessMaterial.new()
	particle_mat.direction = Vector3(0, 1, 0)
	particle_mat.spread = 30.0
	particle_mat.initial_velocity_min = 10.0
	particle_mat.initial_velocity_max = 20.0
	particle_mat.gravity = Vector3(0, -2, 0)
	particle_mat.color = _color
	_particles.process_material = particle_mat
	_particles.position = Vector3(0, 2, 0)
	add_child(_particles)
	# Join the world's particle layer and honour the CURRENT switch: a beacon
	# built after the player turned particles off must not pop them back on.
	_particles.add_to_group(PARTICLE_GROUP)
	_particles.visible = _particles_enabled_in_settings()


## Read the Graphics tab's switch through the one owner (GraphicsService). A
## missing service leaves the beacon's particles on -- the authored default.
func _particles_enabled_in_settings() -> bool:
	var gfx := get_node_or_null("/root/GraphicsService")
	if gfx != null and gfx.has_method("particles_enabled"):
		return bool(gfx.particles_enabled())
	return true

func setup(waypoint_id: String, position: Vector3, color: Color, icon: int) -> void:
	_waypoint_id = waypoint_id
	global_position = position
	_color = color
	_icon_label.text = WaypointService.get_icon_string(icon) if WaypointService else ""

	# Update colors (ring and inner disc keep their own authored alphas)
	if _base and _base.material_override:
		var mat := _base.material_override as StandardMaterial3D
		mat.albedo_color = Color(_color.r, _color.g, _color.b, BASE_RING_ALPHA)
		mat.emission = _color
	if _base_disc and _base_disc.material_override:
		var dmat := _base_disc.material_override as StandardMaterial3D
		dmat.albedo_color = Color(_color.r, _color.g, _color.b, BASE_DISC_ALPHA)
		dmat.emission = _color

	if _particles and _particles.process_material:
		var p_mat := _particles.process_material as ParticleProcessMaterial
		p_mat.color = _color

func _process(delta: float) -> void:
	if not visible:
		return

	# Animate pillar (ImmediateMesh surface, not the instance node)
	_pillar_mesh.clear_surfaces()
	_pillar_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)

	# Pulsing effect
	var pulse := 0.8 + 0.2 * sin(Time.get_ticks_msec() / 500.0)
	var alpha := 0.3 * pulse

	# Draw cone shape
	var segments := 16
	var height := _height_offset
	var base_radius := 3.0

	for i in range(segments + 1):
		var t := float(i) / float(segments)
		var angle := t * TAU
		var x := cos(angle) * base_radius * (1.0 - t * 0.3)
		var z := sin(angle) * base_radius * (1.0 - t * 0.3)

		# Bottom vertex
		_pillar_mesh.surface_set_color(Color(_color.r, _color.g, _color.b, alpha * 0.5))
		_pillar_mesh.surface_add_vertex(Vector3(x, 0.5, z))

		# Top vertex
		_pillar_mesh.surface_set_color(Color(_color.r, _color.g, _color.b, alpha * 0.2))
		_pillar_mesh.surface_add_vertex(Vector3(x * 0.3, height, z * 0.3))

	_pillar_mesh.surface_end()

	# Rotate label to face camera
	_icon_label.rotate_y(delta * 0.5)

func show_beacon() -> void:
	visible = true
	_is_visible = true

func hide_beacon() -> void:
	visible = false
	_is_visible = false

func toggle_beacon() -> void:
	visible = not visible
	_is_visible = visible

func beam_is_visible() -> bool:
	# Node3D.is_visible() is a native method; overlapping its signature
	# parses fine until warnings-as-errors and then hard-fails. The
	# orphan's copy never surfaced because nothing loaded this script
	# until the WaypointService beacon law preloaded it.
	return _is_visible

func get_waypoint_id() -> String:
	return _waypoint_id
