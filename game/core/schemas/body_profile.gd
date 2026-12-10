## BodyProfile - one playable body's proportions (species x presentation).
##
## WHY THIS EXISTS: a body is the canon rig at different RATIOS, not a
## different rig (owner ruling, 2026-12-05). scripts/gen_player_models.py
## builds the mesh from these records, and the gear-fit law reads the SAME
## ratios to scale one authored weapon or armour piece to whichever body wears
## it -- so gear is authored once per item, never once per body type.
##
## ONE SOURCE, TWO READERS: the proportions live in
## res://data/body/profiles.json. The Blender generator parses that file with
## python (it cannot read a .tres) and this class reads it with FileAccess.
## A .tres family was rejected because the proportions are a BUILD INPUT, not
## a reference-graph node: adding a family would force the relations graph to
## grow one for a proportion table.
##
## A refusal is named. A body with no profile, or a gear piece whose attach
## bone the profile cannot size, refuses rather than guessing 1.0.

extends RefCounted
class_name BodyProfile

const PROFILES_PATH: String = "res://data/body/profiles.json"
const CANON_HEIGHT_M: float = 1.86

var id: String = ""
var species_id: String = ""
## The presentation this profile dresses: "male" or "female". CharacterData
## .body_type carries it into the body resolution.
var body_type: String = ""
## Standing height the build reaches; the gate measures it.
var height_m: float = CANON_HEIGHT_M
## Uniform multiplier on every canon bone length (1.0 = canon).
var scale: float = 1.0
## Per-bone multiplier ON TOP of `scale`; a bone not named is canon.
var bone_ratios: Dictionary = {}
## Width multipliers per region: shoulder, chest, waist, hip.
var girth: Dictionary = {}

## The multiplier a bone's length carries, scale included.
func bone_scale(bone: String) -> float:
	return scale * float(bone_ratios.get(bone, 1.0))


## The width multiplier for a body region. A region the profile does not name
## is canon width -- a body does not have to itemise every region to differ.
func girth_of(region: String) -> float:
	return float(girth.get(region, 1.0))


## The gear-fit ratio for a bone: how long this body's bone is relative to
## the canon rig the gear was authored against. THIS is the whole gear-scaling
## law -- a weapon authored at canon size mounts at this ratio, so the same
## .glb fits every body type.
func fit_ratio_for_bone(bone: String) -> float:
	return bone_scale(bone)


## The gear-fit ratio for a whole-body fit (armour sized by height).
func fit_ratio_height() -> float:
	if height_m <= 0.0:
		return scale
	return height_m / CANON_HEIGHT_M


## A named refusal when this profile is unusable, "" when it is fine.
func refusal() -> String:
	if id.is_empty():
		return "body profile has no id"
	if species_id.is_empty():
		return "body profile '%s' names no species" % id
	if body_type.is_empty():
		return "body profile '%s' names no body_type" % id
	if height_m <= 0.0:
		return "body profile '%s' authors no height" % id
	if scale <= 0.0:
		return "body profile '%s' authors a non-positive scale" % id
	for bone in bone_ratios.keys():
		if float(bone_ratios[bone]) <= 0.0:
			return "body profile '%s' authors a non-positive ratio for '%s'" % [id, bone]
	return ""


static func _from_row(row: Dictionary) -> BodyProfile:
	var p := BodyProfile.new()
	p.id = str(row.get("id", ""))
	p.species_id = str(row.get("species_id", ""))
	p.body_type = str(row.get("body_type", ""))
	p.height_m = float(row.get("height_m", CANON_HEIGHT_M))
	p.scale = float(row.get("scale", 1.0))
	p.bone_ratios = row.get("bone_ratios", {}) if row.get("bone_ratios", {}) is Dictionary else {}
	p.girth = row.get("girth", {}) if row.get("girth", {}) is Dictionary else {}
	return p


## Every authored profile, keyed by id. Empty when the spec is missing --
## callers refuse by name rather than proceeding with an empty table.
static func all() -> Dictionary:
	var out := {}
	if not FileAccess.file_exists(PROFILES_PATH):
		return out
	var f := FileAccess.open(PROFILES_PATH, FileAccess.READ)
	if f == null:
		return out
	var parsed = JSON.parse_string(f.get_as_text())
	if not (parsed is Dictionary):
		return out
	for row in parsed.get("profiles", []):
		if not (row is Dictionary):
			continue
		var p := _from_row(row)
		if not p.id.is_empty():
			out[p.id] = p
	return out


## One profile by id, or null (the caller names the miss).
static func get_profile(profile_id: String) -> BodyProfile:
	return all().get(profile_id, null)


## The profile for a (species, presentation) pair. An EMPTY body_type means
## the caller has no presentation yet -- that is the only case allowed to
## answer with the species' default, and it still has to name a real profile.
static func for_body(species_id: String, body_type: String) -> BodyProfile:
	var wanted := body_type.strip_edges()
	if wanted.is_empty():
		wanted = "male"
	for p in all().values():
		if p.species_id == species_id and p.body_type == wanted:
			return p
	return null


## The model id a body resolves for (species, presentation).
static func model_id_for(species_id: String, body_type: String) -> String:
	var wanted := body_type.strip_edges()
	if wanted.is_empty():
		wanted = "male"
	return "player_%s_%s" % [species_id, wanted]
