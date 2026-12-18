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


## ============================================================================
## NPC DRESS ACCENT (round 10): dye ONE mounted body's CLOTH family from the
## NPC's own deterministic palette accent, so a town reads as dressed people
## instead of one pale mannequin repeated.
##
## Generic `finish()` is untouched: it mints and SHARES the lifted copy.
## `dress()` builds ONE extra copy per (finished copy, cloth name, accent) pair
## in its OWN cache, so two NPCs with the same accent share a material and two
## with different accents never do. Skin, hair, leather, metal, wood and
## props keep the plain finished copy.
## ============================================================================
## Garment material-name stems the NPC builders author. A name containing any
## of these is clothing; skin/hair/beard/leather are always refused.
const DRESS_NAME_KEYS: Array[String] = ["cloth", "robe", "jerkin", "coat", "tabard",
	"linen", "wool", "canvas", "cloak", "trouser", "hood"]
## `_dark` garments keep a deeper value of the same dye so the suit reads as
## two tones of one cloth rather than two unrelated colours.
const DRESS_DARK_GAIN: float = 0.72

## One dressed copy per (finished material, garment name, accent).
static var _dress_by_key: Dictionary = {}


## Is this authored material part of the garment cloth family?
static func is_dress_cloth(src: StandardMaterial3D) -> bool:
	if src == null:
		return false
	var n: String = src.resource_name.to_lower()
	if n.contains("leather") or n.contains("skin") or n.contains("hair") or n.contains("beard"):
		return false
	for k in DRESS_NAME_KEYS:
		if n.contains(k):
			return true
	return false


## The dyed cloth albedo: the accent owns hue and saturation (modulated by the
## garment's own saturation), while the finished garment's value keeps the
## cloth's light/dark character. `_dark` pieces sit a step lower.
static func dress_albedo(finished_col: Color, accent: Color, dark: bool) -> Color:
	var s: float = clampf(accent.s * (0.80 + 0.35 * finished_col.s), 0.12, 0.9)
	var v: float = clampf(finished_col.v * (0.50 + 0.85 * accent.v) * (DRESS_DARK_GAIN if dark else 1.0), 0.06, 0.95)
	return Color.from_hsv(accent.h, s, v, finished_col.a)


## Dress every cloth surface under `root` (a mounted body already finished by
## `finish()`). Returns the number of surfaces recoloured. `accent` alpha <= 0
## is a no-op.
static func dress(root: Node, accent: Color) -> int:
	if root == null or accent.a <= 0.0:
		return 0
	return _dress_walk(root, accent)


static func _dress_walk(node: Node, accent: Color) -> int:
	var count: int = 0
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		count += dress_mesh(node as MeshInstance3D, accent)
	for c in node.get_children():
		count += _dress_walk(c, accent)
	return count


## Dress one MeshInstance3D: the cloth surfaces take the accent, every other
## surface keeps the material it already wears.
static func dress_mesh(mi: MeshInstance3D, accent: Color) -> int:
	if mi == null or mi.mesh == null or accent.a <= 0.0:
		return 0
	var changed: int = 0
	var mesh: Mesh = mi.mesh
	for i in range(mesh.get_surface_count()):
		var orig: Material = mesh.surface_get_material(i)
		if orig == null:
			orig = mi.get_active_material(i)
		if not (orig is StandardMaterial3D):
			continue
		var orig_mat: StandardMaterial3D = orig as StandardMaterial3D
		if not is_dress_cloth(orig_mat):
			continue
		var base: Material = mi.get_active_material(i)
		if not (base is StandardMaterial3D):
			continue
		var mat: StandardMaterial3D = _dressed(base as StandardMaterial3D, orig_mat.resource_name, accent)
		if mat != null:
			mi.set_surface_override_material(i, mat)
			changed += 1
	return changed


## The dressed copy of one finished material for one garment name + accent.
static func _dressed(fin: StandardMaterial3D, orig_name: String, accent: Color) -> StandardMaterial3D:
	var dark: bool = orig_name.to_lower().contains("dark")
	var key: String = "dress|%s|%s|%.3f|%.3f|%.3f|%s" % [orig_name, str(fin.albedo_color),
		fin.metallic, fin.roughness, fin.rim, str(accent)]
	if _dress_by_key.has(key):
		return _dress_by_key[key]
	var mat: StandardMaterial3D = fin.duplicate() as StandardMaterial3D
	if mat == null:
		return null
	mat.albedo_color = dress_albedo(fin.albedo_color, accent, dark)
	_dress_by_key[key] = mat
	return mat
