## SkySignRenderer -- client-side Skyward Concord visuals
## (labs/prd-psy.md section 7). Draws the CURRENT window's Sign in the
## sky as a tinted constellation: a ring of emissive quads arranged in
## a per-sign pattern, hanging high above the shard. Everyone sees the
## same sky (the pick is deterministic server+client). Sealed windows
## render DIM and PATTERNLESS -- the sky withholds what the tribe has
## not yet shared; revealed windows render bright in the Sign's tint.
##
## Placement: instanced by world_playable as a child node. Purely
## visual -- zero gameplay authority lives here.
##
## T097 tiny draws: the pool is ONE MultiMeshInstance3D (`Stars`, 12 star
## quads in one mesh surface, one shared material) instead of 12
## MeshInstance3D nodes with 12 materials: one draw call for the whole
## constellation. Hidden stars are cut with `visible_instance_count`.
extends Node3D

const SignProfileScript = preload("res://core/schemas/sign_profile.gd")

## Sky height and pattern radius are authored for the 100 m PROTOTYPE globe.
## The shipped world is a 20 km planet, where 46 m is barely above the
## player's head: the constellation rendered as a cluster of mint squares
## hovering over the plain (and stayed behind once you walked away from
## spawn). Both scale with the planet, capped so the cluster stays inside a
## sane far plane, and the pool FOLLOWS the player so it always reads as sky.
const SKY_HEIGHT: float = 46.0
const PATTERN_RADIUS: float = 7.0
const PROTOTYPE_RADIUS: float = 100.0
## Cap on the planet/prototype scale: 40x puts the cluster ~1.8 km up with
## ~48 m stars at the shipped 20 km radius -- the same angular size as the
## prototype, still inside every camera far plane in the game.
const SKY_SCALE_MAX: float = 40.0
## Star scale grows once the community reveals the glyph.
const STAR_SCALE_SEALED: float = 0.35
const STAR_SCALE_REVEALED: float = 0.8
## Largest constellation (7 + absi(hash) % 4 = 7..10); the pool holds 12.
const STAR_POOL: int = 12

var _stars_mm: MultiMeshInstance3D = null
var _stars_mesh: QuadMesh = null
var _stars_mat: StandardMaterial3D = null
var _sky_height: float = SKY_HEIGHT
var _sky_back: float = 30.0
var _current_sign_id: String = ""
var _current_tint: Color = Color(0.7, 0.8, 1.0)
var _pulse: float = 0.0


func _ready() -> void:
	add_to_group("sky_signs")
	_build_star_pool()


## planet_radius / 100, capped. The renderer is instanced under the
## world root, so the scale is read from the setting, not the parent.
func _sky_scale() -> float:
	var r: float = PROTOTYPE_RADIUS
	for key in ["synmergia/world/planet_radius", "synmergia/planet_radius"]:
		if ProjectSettings.has_setting(key):
			r = float(ProjectSettings.get_setting(key))
			break
	return clampf(r / PROTOTYPE_RADIUS, 1.0, SKY_SCALE_MAX)


## Keep the constellation overhead and ahead of the player: on a globe
## the "up" is the radial, so a fixed world point is only sky at spawn.
func _follow_player() -> void:
	var p: Node3D = null
	for n in get_tree().get_nodes_in_group("player"):
		if n is Node3D:
			p = n
			break
	if p == null:
		return
	var up: Vector3 = p.global_position.normalized()
	var fwd: Vector3 = -p.global_transform.basis.z
	fwd = fwd - up * fwd.dot(up)
	fwd = fwd.normalized() if fwd.length() > 0.001 else Vector3.FORWARD
	global_position = p.global_position + up * _sky_height + fwd * _sky_back


func _process(delta: float) -> void:
	_pulse += delta
	_follow_player()
	if SignService == null:
		return
	var w: Dictionary = SignService.get_current_window()
	var sign_id := str(w.get("sign_id", ""))
	var revealed: bool = bool(w.get("revealed", false))
	if sign_id != _current_sign_id:
		_current_sign_id = sign_id
		_arrange(sign_id, revealed)
	# Slow breathing pulse; brighter when revealed. One shared material means
	# the whole constellation breathes together (one write, no per-star loop).
	var brightness := 1.6 if revealed else 0.45
	if _stars_mat != null:
		_stars_mat.emission_energy_multiplier = brightness * (0.85 + 0.15 * sin(_pulse * 1.4))


## Rebuild the constellation for a sign id. Sealed windows show the
## star COUNT but scatter them in a boring uniform ring -- no pattern
## to read until the reveal.
func _arrange(sign_id: String, revealed: bool) -> void:
	var sign = null
	if SignService != null:
		sign = SignService._signs.get(sign_id)
	var count: int = 7
	var tint: Color = Color(0.7, 0.8, 1.0)
	var seed_hash: int = 0
	if sign != null:
		count = 7 + (absi(hash(str(sign.id))) % 4)
		tint = sign.sky_tint
		seed_hash = hash(str(sign.id) + "arrange")
	_current_tint = tint
	if _stars_mat != null:
		_stars_mat.albedo_color = tint
		_stars_mat.emission = tint
	if _stars_mm == null or _stars_mm.multimesh == null:
		return
	var mm: MultiMesh = _stars_mm.multimesh
	var n: int = mini(count, mm.instance_count)
	var sc := STAR_SCALE_REVEALED if revealed else STAR_SCALE_SEALED
	var basis := Basis().scaled(Vector3(sc, sc, sc))
	for i in n:
		mm.set_instance_transform(i, Transform3D(basis, _star_position(i, count, seed_hash, revealed)))
	mm.visible_instance_count = n


func _star_position(i: int, count: int, seed_hash: int, revealed: bool) -> Vector3:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_hash + i
	if revealed:
		# Revealed: deterministic per-sign scatter across two rings --
		# reads as a deliberate figure (each sign gets its own shape).
		var ring := PATTERN_RADIUS * (1.0 if i % 2 == 0 else 0.55)
		var ang := TAU * float(i) / float(count) + rng.randf_range(-0.25, 0.25)
		return Vector3(cos(ang) * ring, rng.randf_range(-1.2, 1.2), sin(ang) * ring)
	# Sealed: flat uniform ring, no figure.
	var ang2 := TAU * float(i) / float(count)
	return Vector3(cos(ang2) * PATTERN_RADIUS, 0.0, sin(ang2) * PATTERN_RADIUS)


## Pool of emissive quads, big enough for the largest constellation.
## One-shot shard moment (labs/prd-psy.md section 9, the door-open
## payoff): tint every VISIBLE star amber and over-bright for ~3s, so
## even players who cannot see the door feel the sky acknowledge the
## payoff. Lerps from the CURRENT sign tint and back, so the flash
## leaves no residue. Safe no-op headless / off-window.
func flash_payoff(duration: float = 3.0) -> void:
	var flash_tween := create_tween()
	flash_tween.tween_method(_set_flash_energy, 0.0, 2.2, duration * 0.25)
	flash_tween.tween_interval(duration * 0.35)
	flash_tween.tween_method(_set_flash_energy, 2.2, 0.0, duration * 0.4)


func _set_flash_energy(extra: float) -> void:
	if _stars_mat == null:
		return
	# Amber wash over the sign's own tint; extra = 0 restores it.
	_stars_mat.albedo_color = _current_tint.lerp(Color(1.0, 0.72, 0.3), clampf(extra / 2.2, 0.0, 1.0))
	_stars_mat.emission = _stars_mat.albedo_color


func _build_star_pool() -> void:
	var sky_scale: float = _sky_scale()
	_stars_mesh = QuadMesh.new()
	_stars_mesh.size = Vector2(1.2, 1.2) * sky_scale
	_sky_height = SKY_HEIGHT * sky_scale
	_sky_back = 30.0 * sky_scale
	_stars_mat = StandardMaterial3D.new()
	_stars_mat.resource_name = "sky_sign_stars"
	_stars_mat.albedo_color = Color(0.7, 0.8, 1.0)
	_stars_mat.emission_enabled = true
	_stars_mat.emission = Color(0.7, 0.8, 1.0)
	_stars_mat.emission_energy_multiplier = 0.5
	_stars_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_stars_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	_stars_mesh.material = _stars_mat
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = _stars_mesh
	mm.instance_count = STAR_POOL
	mm.visible_instance_count = 0
	_stars_mm = MultiMeshInstance3D.new()
	_stars_mm.name = "Stars"
	_stars_mm.multimesh = mm
	# Emissive sky cards ~1.8 km up: their silhouette shadow is invisible and
	# only feeds the sun shadow pass (T096 shadow trim; T097 one-draw MultiMesh).
	_stars_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Billboards turn toward the camera in the vertex shader; a generous local
	# box keeps the constellation from being culled at the screen edge.
	var half: float = PATTERN_RADIUS + 3.0 + 0.6 * sky_scale
	_stars_mm.custom_aabb = AABB(Vector3(-half, -half, -half), Vector3(half * 2.0, half * 2.0, half * 2.0))
	add_child(_stars_mm)
	# The whole constellation rides high on the +Y, tilted toward town.
	position = Vector3(0, _sky_height, -_sky_back)
