## WorldContentData - ONE world's authored placements (#192, slice 1).
##
## A world's spawn roster is content, not balance: which wolf stands where is a
## decision about a PLACE, and it used to live as `GLOBE_ENEMY_BATCH`, a literal
## Array in `scenes/worlds/globe_world.gd`. This is the record that replaces it,
## one per world, resolved through `DataService.get_world_content(world_id)`.
##
## SLICE 1 IS ONE CATEGORY: enemy spawn batches. Guards, NPC batches, gates,
## plots and arena covers still live in code and want their own issues. Guards
## in particular are NOT this shape: their roster authors `reach_m` (metres)
## where an enemy batch authors `reach_rad` (an angle), and folding two units
## into one field is how a placement silently moves when the planet radius
## changes.
##
## WHY REACH IS AN ANGLE. The globe places a batch on the world's own spawn
## tangent frame: `bearing_deg` around that frame's up axis, `reach_rad` out
## along the surface. An angle is the only length that means the same thing on
## Synmergia and on the moon; a metre literal would place the same wolf at a
## different fraction of the planet on each body.
##
## NO FALLBACK ROSTER. This record is the roster. A world with no record spawns
## no authored wildlife and SAYS SO by name (`GlobeWorld` logs the refusal and
## the world is simply empty of that content) - the old behaviour was a literal
## table in the scene, which is a second catalog wearing a default's clothes.
extends Resource
class_name WorldContentData

## The world this record places content for. It MUST equal the world's own
## `WorldData.id` (`main`, `moon`, ... -- the file keeps the `world_` prefix,
## the id does not): the scene resolves its
## content by the world it is actually booting, so a mismatched id is a world
## that boots with no wildlife and no error.
@export var id: String = ""
@export var display_name: String = ""

## The enemy roster: one Dictionary per placed body.
##   {"template_id": String, "bearing_deg": float, "reach_rad": float}
## `template_id` is an enemy id from `data/enemies/` (the file keeps the
## `enemy_` prefix; the id is bare, e.g. `wolf`).
@export var enemy_batches: Array = []

## The one readable form of the roster: normalized copies, never the stored
## Dictionaries (a caller that mutates what it gets must not edit the record).
func batch_plan() -> Array:
	var out: Array = []
	for entry in enemy_batches:
		if entry is not Dictionary:
			continue
		var row: Dictionary = entry
		out.append({
			"template_id": str(row.get("template_id", "")),
			"bearing_deg": float(row.get("bearing_deg", 0.0)),
			"reach_rad": float(row.get("reach_rad", 0.0)),
		})
	return out


func batch_count() -> int:
	return enemy_batches.size()


## The template ids in roster order, for a consumer that wants to resolve
## templates before placing anything.
func template_ids() -> Array:
	var out: Array = []
	for row in batch_plan():
		out.append(str(row["template_id"]))
	return out


func is_valid() -> bool:
	return refusal() == ""


## Named refusals. Every one of these is a value a designer can author and that
## CANNOT be honoured as written: an empty id places content for no world, an
## empty roster is the "empty world, no error" this record exists to prevent, a
## batch naming no template places nothing, and a bearing outside one turn or a
## reach of zero is not a place on a sphere.
func refusal() -> String:
	if id.strip_edges() == "":
		return "world_content: no id (it must be the world's own WorldData.id)"
	if enemy_batches.is_empty():
		return "world_content '%s': no enemy batches (an empty roster is not a world)" % id
	var seen: Dictionary = {}
	for i in enemy_batches.size():
		var entry = enemy_batches[i]
		if entry is not Dictionary:
			return "world_content '%s': batch %d is not a dictionary" % [id, i]
		var row: Dictionary = entry
		var template_id := str(row.get("template_id", "")).strip_edges()
		if template_id == "":
			return "world_content '%s': batch %d names no template_id" % [id, i]
		if not row.has("bearing_deg") or not row.has("reach_rad"):
			return "world_content '%s': batch %d ('%s') needs bearing_deg and reach_rad" % [id, i, template_id]
		var bearing := float(row.get("bearing_deg", 0.0))
		if bearing < 0.0 or bearing >= 360.0:
			return "world_content '%s': batch %d ('%s') bearing %.1f is outside one turn [0, 360)" % [id, i, template_id, bearing]
		var reach := float(row.get("reach_rad", 0.0))
		if reach <= 0.0 or reach >= PI:
			return "world_content '%s': batch %d ('%s') reach %.4f rad is outside (0, PI)" % [id, i, template_id, reach]
		var key := "%s@%.1f/%.4f" % [template_id, bearing, reach]
		if seen.has(key):
			return "world_content '%s': batch %d ('%s') duplicates batch %d (same template, bearing and reach)" % [id, i, template_id, int(seen[key])]
		seen[key] = i
	return ""
