## MarkerMaterial -- the NIGHT FLOOR every marker prop's BODY shares.
##
## A marker is a prop whose whole job is to be SEEN and walked into: a gate,
## a door, a stone. Its strip is emissive, so the strip reads at night. Its
## BODY was not. Measured 2026-12-11 in a shipped frame at 21:04 UTC (the sky
## clock follows real time, so that is deep night): the nexus moon gate's
## 4.4 m slab (albedo 0.42, 0.44, 0.5) rendered at (4, 11, 28) while its own
## strip read (89, 102, 137) -- a black slab under a floating light bar.
## That is a body with no night read, not a dark design choice.
##
## The law: a marker body carries an emission floor that is a TINT OF ITS OWN
## ALBEDO, driven by SkyLaw.night_factor. Zero by day (nothing changes),
## NIGHT_FLOOR_GAIN at deep night (the stone reads as moonlit stone, never as
## a lamp). One floor for every marker, so a new gate cannot ship without it.
##
## The floor is NOT a second palette: the emission colour is the body's own
## albedo, so a stone that is grey in daylight is grey at night.
extends RefCounted
class_name MarkerMaterial

const SkyLawScript = preload("res://core/world/sky_law.gd")

## How much of the body's own albedo returns as light at deep night. Chosen so
## a slab sits above the night background and well under its own glow strip.
const NIGHT_FLOOR_GAIN: float = 0.16
## A body albedo below this has no night read at any phase, so the gate
## refuses it. A black prop stays black whatever the emission floor is.
const NIGHT_FLOOR_MIN_ALBEDO: float = 0.05
## A marker body is STONE. A metal-dielectric body needs a reflection source,
## and this world has no reflection probe or SSR: the nexus moon gate was
## authored at metallic 0.35 (the door at 0.2), so its 4.4 m slab rendered
## (4, 11, 28) at night AND stayed navy in a daylight frame at the same seat
## (measured 2026-12-11, frames round65/hud_in_world_60s and
## round67/night_after). Metal with nothing to reflect is black in any light,
## so the body clamps to a stone's sheen instead of trusting the authored
## value. One clamp, every marker.
const MAX_METALLIC: float = 0.05

## THE STONE GRAIN (round 90): a carved marker body is stone, not a painted
## box. One seamless grain pair (scripts/gen_stone_grain.py) is triplanar-
## mapped over every marker body, and the mesh's own vertex colours carry the
## carved shading (recesses dark, raised edges light). The grain is neutral
## (mean ~0.93), so the authored albedo and the night floor stay the truth.
const STONE_GRAIN_ALBEDO: String = "res://data/textures/stone_grain.png"
const STONE_GRAIN_NORMAL: String = "res://data/textures/stone_grain_n.png"
## Triplanar UV scale: one grain tile spans ~2.4 m of stone.
const STONE_GRAIN_SCALE: float = 0.42
const STONE_NORMAL_SCALE: float = 0.55

static var _grain_cache: Dictionary = {}


## The body material of a marker. Emission is ENABLED and the tint is the
## albedo, but the energy starts at 0.0: a day frame is untouched, and the
## per-frame push raises it only as the sky darkens.
static func build(albedo: Color, roughness: float, metallic: float = 0.0) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = albedo
	mat.roughness = roughness
	mat.metallic = clampf(metallic, 0.0, MAX_METALLIC)
	mat.emission_enabled = true
	mat.emission = Color(albedo.r, albedo.g, albedo.b)
	mat.emission_energy_multiplier = 0.0
	# Carved shading rides the mesh's vertex colours (the generator writes
	# them); the grain rides the shared seamless pair. Both are optional: a
	# headless run without the import still builds a valid stone material.
	mat.vertex_color_use_as_albedo = true
	var grain: Texture2D = _grain_texture(STONE_GRAIN_ALBEDO)
	if grain != null:
		mat.albedo_texture = grain
		mat.uv1_triplanar = true
		mat.uv1_scale = Vector3.ONE * STONE_GRAIN_SCALE
	var nrm: Texture2D = _grain_texture(STONE_GRAIN_NORMAL)
	if nrm != null:
		mat.normal_enabled = true
		mat.normal_texture = nrm
		mat.normal_scale = STONE_NORMAL_SCALE
	mat.set_meta("marker_body", true)
	return mat


## Load one grain texture once; a missing import answers null (never a crash).
static func _grain_texture(path: String) -> Texture2D:
	if _grain_cache.has(path):
		return _grain_cache[path]
	var tex: Texture2D = null
	if ResourceLoader.exists(path):
		tex = load(path) as Texture2D
	_grain_cache[path] = tex
	return tex


## Adopt a scene-authored body (a .tscn door carries its own Slab). Returns
## null when the surface has no StandardMaterial3D, so a caller can skip it.
static func adopt(mesh: MeshInstance3D) -> StandardMaterial3D:
	if mesh == null or mesh.mesh == null or mesh.mesh.get_surface_count() == 0:
		return null
	return mesh.mesh.surface_get_material(0) as StandardMaterial3D


## The emission energy at a sky phase. This is the ONE definition of the
## floor's strength; a caller reads it, never re-derives it.
static func night_energy(phase: float) -> float:
	return maxf(0.0, NIGHT_FLOOR_GAIN * float(SkyLawScript.night_factor(phase)))


## Push the floor onto a marker body for this phase. A null body is a no-op:
## a marker that had no authored surface keeps its authored look.
static func push_night(mat: StandardMaterial3D, phase: float) -> void:
	if mat == null or not mat.emission_enabled:
		return
	mat.emission_energy_multiplier = night_energy(phase)


## Does this material carry a night read at all? The gate asks this of every
## marker body, and its negative control is a plain StandardMaterial3D.
static func has_night_floor(mat: StandardMaterial3D) -> bool:
	if mat == null or not mat.emission_enabled:
		return false
	var tint: Color = mat.emission
	return maxf(tint.r, maxf(tint.g, tint.b)) >= NIGHT_FLOOR_MIN_ALBEDO


## The sky phase the world draws at: the SAME epoch SkySun, SkyMoon and
## SignService read. One implementation, so the atmosphere and every marker
## cannot drift onto a second clock.
static func sky_phase() -> float:
	var epoch: float = float(Time.get_unix_time_from_system()) / 86400.0
	var loop := Engine.get_main_loop()
	if loop is SceneTree:
		var svc: Node = (loop as SceneTree).root.get_node_or_null("SignService")
		if svc != null and svc.has_method("sky_epoch_days"):
			epoch = float(svc.sky_epoch_days())
	return fposmod(epoch, 1.0)
