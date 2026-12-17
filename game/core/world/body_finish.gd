## BodyFinish -- how every CHARACTER body is finished: one layer, one material.
##
## The third-person camera sits behind its body, so at noon it looks at the side
## the sun key does not reach. The hero and every guard read as black boxes in
## front of a bright sky (cloth sRGB 0.53/0.60/0.69 with only the sky ambient on
## it). Two halves, one law:
##
##   - MATERIAL FINISH (`finish`, `finish_mesh`, `lift_albedo`): albedo raised in
##     saturation and value (the GLB base colours sit near grey), plus a fresnel
##     rim so the silhouette keeps its shape on the shadow side. One finished
##     copy per source material: every body wears the same law.
##   - BODY LAYER (`BODY_LAYER`): every character mesh also rides visual layer 2,
##     which ONLY the sky law's shadowless character fill light includes
##     (`SkyLaw.configure_body_fill` / `SkyLaw.push_body_fill`). The sun still
##     lights the body through the default layer; terrain and props are never on
##     layer 2, so the fill cannot wash the world.
##
## Every body mount calls `finish()` once after instancing: player
## (`PlayerBodyModel.mount_record`), NPC (`NPCEntity._mount_model`), enemy
## (`Enemy._mount_base_model`, its LOD chain) and gear (`GearMount._mount_on`).
##
## Static reader (no autoload, no class_name) so script-mode probes preload it,
## the same shape as SkyLaw / QualityTier / ScopeBand.
extends RefCounted

## The visual layer (bit value) character meshes ride. SkyLaw's fill light uses
## it as its whole light_cull_mask, so the fill only ever touches bodies.
const BODY_LAYER: int = 2

## Albedo finish, on the stored sRGB albedo_color: saturation x SAT_LIFT and
## value x VALUE_LIFT (clamped at 1.0). Cloth s 0.24 -> 0.37, v 0.69 -> 0.76.
const SAT_LIFT: float = 1.55
const VALUE_LIFT: float = 1.10
## Fresnel rim: the silhouette picks up the light colour at grazing angles, so
## the shadow side still reads as a figure with edges instead of a slab.
const RIM: float = 0.55
const RIM_TINT: float = 0.35

## One finished copy per source material, keyed by what the source is (path,
## name, colour, metal, rough). A key, not an instance id: a freed id can be
## reused by a different material, and then a body would wear the wrong copy.
static var _finished_by_key: Dictionary = {}


## Finish every mesh under `root` (a mounted body or a gear instance). Returns
## the number of MeshInstance3D nodes that were given the body layer.
static func finish(root: Node) -> int:
	if root == null:
		return 0
	return _finish_walk(root)


static func _finish_walk(node: Node) -> int:
	var count: int = 0
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		count += finish_mesh(node as MeshInstance3D)
	for c in node.get_children():
		count += _finish_walk(c)
	return count


## Finish one MeshInstance3D: put it on the body layer and override every
## StandardMaterial3D surface with the finished copy. Other material types are
## left as authored (still on the body layer, so the fill light reaches them).
## Returns 1 when the node is a drawable mesh, 0 otherwise.
static func finish_mesh(mi: MeshInstance3D) -> int:
	if mi == null or mi.mesh == null:
		return 0
	mi.layers = mi.layers | BODY_LAYER
	var mesh: Mesh = mi.mesh
	for i in range(mesh.get_surface_count()):
		var src: Material = mi.get_active_material(i)
		if not (src is StandardMaterial3D):
			continue
		var mat: StandardMaterial3D = _finished(src as StandardMaterial3D)
		if mat != null:
			mi.set_surface_override_material(i, mat)
	return 1


## The finished copy of one source material, minted once and shared.
static func _finished(src: StandardMaterial3D) -> StandardMaterial3D:
	var key: String = _key_for(src)
	if _finished_by_key.has(key):
		return _finished_by_key[key]
	var mat: StandardMaterial3D = src.duplicate() as StandardMaterial3D
	if mat == null:
		return null
	mat.albedo_color = lift_albedo(src.albedo_color)
	mat.rim_enabled = true
	mat.rim = RIM
	mat.rim_tint = RIM_TINT
	_finished_by_key[key] = mat
	return mat


## The colour lift: HSV saturation and value on the stored albedo, hue kept.
## Pure greys stay grey (s = 0), so eyes and metal trim do not pick up a hue.
static func lift_albedo(c: Color) -> Color:
	var s: float = clampf(c.s * SAT_LIFT, 0.0, 1.0)
	var v: float = clampf(c.v * VALUE_LIFT, 0.0, 1.0)
	return Color.from_hsv(c.h, s, v, c.a)


static func _key_for(src: StandardMaterial3D) -> String:
	return "%s|%s|%s|%.3f|%.3f" % [src.resource_path, src.resource_name,
		str(src.albedo_color), src.metallic, src.roughness]
