## ParentSky -- the home world hanging in an orbiting child's sky
## (S16.4, labs/prd-multiworld.md sec 4 "the destination planet IS the
## sky you approach", sec 2 "the moon as a clock you can read").
##
## NOT a skybox, NOT a simulation: the disc's direction is
## WorldRegistry.parent_sky_direction -- the closed-form synodic
## angle evaluated on the Concord epoch every frame. On a tidally
## locked child (spin_period_days <= 0, the moon's condition) the
## vector is CONSTANT: home hangs over one meridian forever, and
## where your base lands decides whether Earth ever rises. The disc
## keeps ONE size and brightness always -- a circular orbit keeps
## constant distance, so the sky keeps its promise.
##
## Angular size is exact: the disc radius is
##   sky_distance * tan(asin(parent_radius / orbit_radius))
## (our lattice: a 20 km Earth seen from a 90 km moon spans ~26
## degrees of sky -- real Luna's Earth gets 2; our universe is
## bigger-hearted).
##
## Consumed by the moon globe when it boots (S16.6 dev target);
## probes drive it directly. Tabs, no class_name, ASCII only.
extends Node3D

const WorldRegistry = preload("res://core/frame/srv/world_registry.gd")

## Which orbiting world's sky this is (the child; its parent renders).
@export var world_id: String = "moon"
## Render distance of the sky disc (meters). Far enough to sit behind
## every terrain LOD; the radius compensates exactly.
@export var sky_distance: float = 8000.0

var _disc: MeshInstance3D = null
var _disc_mat: ShaderMaterial = null
var _logged: bool = false
var _sun_logged: bool = false


func _ready() -> void:
	_build_disc()


func _process(_delta: float) -> void:
	var epoch: float = _epoch_days()
	var child = _child_data()
	if child == null:
		_disc.visible = false
		return
	var dir := WorldRegistry.parent_sky_direction(child, epoch)
	if dir == Vector3.ZERO:
		# Not an orbiting body: no parent in the sky at all.
		_disc.visible = false
		return
	_disc.visible = true
	_disc.position = dir * sky_distance
	_disc.look_at_from_position(_disc.position, Vector3.ZERO, Vector3.UP)
	_update_terminator(epoch)
	if not _logged:
		_logged = true
		var beat: float = WorldRegistry.parent_beat_period_days(child)
		if beat < 0.0:
			GameLog.info("ParentSky: %s is tidally locked -- home hangs over one meridian" % world_id)
		else:
			GameLog.info("ParentSky: %s sees home rise every %.2f sky days" % [world_id, beat])


## The Concord epoch (override-aware). Falls back to the same
## definition when SignService is absent (deep script mode).
func _epoch_days() -> float:
	var svc = get_node_or_null("/root/SignService")
	if svc != null and svc.has_method("sky_epoch_days"):
		return svc.sky_epoch_days()
	return float(Time.get_unix_time_from_system()) / 86400.0


func _child_data():
	var scope = get_node_or_null("/root/ScopeService")
	if scope != null and scope.has_method("world_data"):
		return scope.world_data(world_id)
	# Deep script mode: read the lattice directly.
	var reg = WorldRegistry.new()
	reg.load_worlds()
	return reg.get_world(world_id)


## The disc: the parent's silhouette at exact angular size.
func _build_disc() -> void:
	if get_node_or_null("ParentDisc") != null:
		_disc = get_node_or_null("ParentDisc") as MeshInstance3D
		return
	var child = _child_data()
	var parent = null
	if child != null:
		var scope = get_node_or_null("/root/ScopeService")
		var pid: String = str(child.parent_world)
		if scope != null and scope.has_method("world_data"):
			parent = scope.world_data(pid)
	var r_child: float = float(child.radius_m) if child != null else 1200.0
	var r_orbit: float = float(child.orbit_radius_m) if child != null else 90000.0
	var r_parent: float = float(parent.radius_m) if parent != null else 20000.0
	# Exact angular radius of the parent from the child's surface,
	# projected to the render distance.
	var ang: float = asin(clampf(r_parent / maxf(r_orbit, 0.001), 0.0, 0.9999))
	var disc_r: float = sky_distance * tan(ang)
	var mesh := SphereMesh.new()
	mesh.radius = disc_r
	mesh.height = disc_r * 2.0
	mesh.radial_segments = 48
	mesh.rings = 24
	var mat := ShaderMaterial.new()
	var shader := Shader.new()
	shader.code = _PLANET_GLSL
	mat.shader = shader
	mat.set_shader_parameter("ocean_color", Color(0.12, 0.30, 0.58, 1.0))
	mat.set_shader_parameter("land_color", Color(0.24, 0.44, 0.27, 1.0))
	mat.set_shader_parameter("dry_color", Color(0.62, 0.52, 0.34, 1.0))
	mat.set_shader_parameter("cloud_color", Color(0.93, 0.96, 1.0, 1.0))
	mat.set_shader_parameter("atmo_color", Color(0.42, 0.66, 1.0, 1.0))
	mat.set_shader_parameter("cloud_cover", 0.48)
	mat.set_shader_parameter("atmo_strength", 0.85)
	mat.set_shader_parameter("night_floor", 0.16)
	mat.set_shader_parameter("sun_dir", Vector3(1.0, 0.0, 0.0))
	_disc_mat = mat
	mesh.material = mat
	_disc = MeshInstance3D.new()
	_disc.name = "ParentDisc"
	_disc.mesh = mesh
	# Rendered as sky: no shadows, no collision.
	_disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_disc)
	_disc.visible = false


## Feed the planet shader the sky clock's sun arc (dawn east at phase 0,
## tilted 28 deg south -- the same convention SkySun and SkyMoon use), so the
## parent's terminator follows the child's day.
func _update_terminator(epoch: float) -> void:
	if _disc_mat == null:
		return
	var ang: float = TAU * fposmod(epoch, 1.0)
	var dir := Vector3(cos(ang), sin(ang), 0.0)
	var tilt := Basis(Vector3(0, 0, 1), deg_to_rad(-28.0))
	_disc_mat.set_shader_parameter("sun_dir", (tilt * dir).normalized())


## The parent planet's surface: procedural oceans, continents, dry uplands and
## drifting cloud bands from object-space normals (no textures, no samplers),
## shaded by the sun arc with a limb-darkened terminator and an atmospheric rim.
const _PLANET_GLSL: String = "
shader_type spatial;
render_mode unshaded, cull_disabled;
uniform vec3 sun_dir = vec3(1.0, 0.0, 0.0);
uniform vec4 ocean_color : source_color = vec4(0.12, 0.30, 0.58, 1.0);
uniform vec4 land_color : source_color = vec4(0.24, 0.44, 0.27, 1.0);
uniform vec4 dry_color : source_color = vec4(0.62, 0.52, 0.34, 1.0);
uniform vec4 cloud_color : source_color = vec4(0.93, 0.96, 1.0, 1.0);
uniform vec4 atmo_color : source_color = vec4(0.42, 0.66, 1.0, 1.0);
uniform float cloud_cover = 0.48;
uniform float atmo_strength = 0.85;
uniform float night_floor = 0.16;
varying vec3 world_normal;
varying vec3 world_pos;
varying vec3 obj_n;
float _h3(vec3 p) {
\treturn fract(sin(dot(p, vec3(127.1, 311.7, 74.7))) * 43758.5453);
}
float _n3(vec3 p) {
\tvec3 i = floor(p);
\tvec3 f = fract(p);
\tf = f * f * (3.0 - 2.0 * f);
\tfloat a = _h3(i);
\tfloat b = _h3(i + vec3(1.0, 0.0, 0.0));
\tfloat c = _h3(i + vec3(0.0, 1.0, 0.0));
\tfloat d = _h3(i + vec3(1.0, 1.0, 0.0));
\tfloat e = _h3(i + vec3(0.0, 0.0, 1.0));
\tfloat g = _h3(i + vec3(1.0, 0.0, 1.0));
\tfloat h = _h3(i + vec3(0.0, 1.0, 1.0));
\tfloat k = _h3(i + vec3(1.0, 1.0, 1.0));
\treturn mix(mix(mix(a, b, f.x), mix(c, d, f.x), f.y), mix(mix(e, g, f.x), mix(h, k, f.x), f.y), f.z);
}
void vertex() {
\tworld_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
\tworld_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
\tobj_n = normalize(NORMAL);
}
void fragment() {
\tvec3 n = normalize(obj_n);
\tfloat cont = _n3(n * 2.4 + vec3(1.7, 4.2, 0.6)) * 0.62 + _n3(n * 5.3 + vec3(8.1, 2.3, 5.9)) * 0.38;
\tfloat land = smoothstep(0.52, 0.60, cont);
\tfloat dry = smoothstep(0.62, 0.78, cont);
\tvec3 surf = mix(ocean_color.rgb, land_color.rgb, land);
\tsurf = mix(surf, dry_color.rgb, dry * 0.7);
\tfloat cl = _n3(n * 4.0 + vec3(TIME * 0.004, 2.0, 7.0));
\tfloat cloud = smoothstep(0.55 - cloud_cover * 0.10, 0.74, cl);
\tsurf = mix(surf, cloud_color.rgb, cloud * 0.72);
\tvec3 wn = normalize(world_normal);
\tvec3 vdir = normalize(CAMERA_POSITION_WORLD - world_pos);
\tfloat mu = clamp(dot(wn, vdir), 0.0, 1.0);
\tfloat limb = pow(1.0 - mu, 2.2);
\tfloat day = clamp(dot(wn, normalize(sun_dir)) * 0.5 + 0.55, 0.0, 1.0);
\tvec3 col = surf * (night_floor + (1.0 - night_floor) * day);
\tcol *= mix(0.72, 1.0, pow(mu, 0.5));
\tcol += atmo_color.rgb * limb * atmo_strength * (0.28 + 0.72 * day);
\tALBEDO = col;
}
"
