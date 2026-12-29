## WorldContentData - ONE world's authored placements (#192, slice 1).
##
## A world's spawn roster is content, not balance: which wolf stands where is a
## decision about a PLACE, and it used to live as `GLOBE_ENEMY_BATCH`, a literal
## Array in `scenes/worlds/globe_world.gd`. This is the record that replaces it,
## one per world, resolved through `DataService.get_world_content(world_id)`.
##
## FOUR CATEGORIES ARE MOVED (slice 3): enemy spawn batches, the town NPC
## rosters (village frame and capitol frame), the town watch, and the
## STRUCTURAL rows -- the transit gates, the dungeon portal and the demo
## housing plot. The structures were four constants in the scene, each naming
## a node, a label, a target world and a METRE reach; they are rows here now,
## authored as ANGLES like everything else the globe places. The arena gateway
## stays a scene build: it authors a raw direction on the east axis and no
## labelled target, so it is geometry with a trigger, not a placement row.
##
## WHY A `kind` COLUMN. A builder asks this record for ITS rows
## (`structures_for("gate")`), instead of matching on a node name -- which
## would be a second lookup of a fact the row already carries.
##
## WHY GUARDS ARE AN ANGLE NOW. Their row used to author `reach_m`, which is a
## length on ONE body: eleven metres is a different fraction of Synmergia than
## of the moon. The record keeps the angle the scene actually places with; the
## metre row it came from simply divides by the world's own radius.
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

## The town NPC rosters: one Dictionary per placed NPC.
##   {"npc_id": String, "bearing_deg": float, "reach_rad": float,
##    "frame": String}
## `frame` names WHICH authored tangent frame the bearing rides: `spawn` (the
## plaza the player boots on) or `capitol` (the strand frame across the
## strait). A bearing is a signed yaw in degrees on that frame, so negatives
## are legal and mean the same thing they always did.
@export var town_npcs: Array = []

## The town watch: one Dictionary per posted guard.
##   {"guard_id": String, "bearing_deg": float, "reach_rad": float}
## `guard_id` is a GuardData id from `data/guards/`.
@export var guards: Array = []

## The structural rows: one Dictionary per placed structure (a transit gate, a
## portal, a housing plot).
##   {"node": String, "label": String, "target_world": String,
##    "bearing_deg": float, "reach_rad": float, "kind": String,
##    "ref_id": String, "radius_m": float}
## `node` is the node name the scene gives the built structure, and it is the
## row's identity (two rows may not claim it). `label` is what the player reads;
## `target_world` is the world a gate leads to (`moon`, `underworld`) and empty
## on a row that leads nowhere. `kind` is one of `STRUCTURE_KINDS`. `ref_id` is
## the authored record a row places -- the gateway `.tres` id for a portal, the
## plot id for a plot -- and empty on a gate, whose identity is its own node and
## target world. `radius_m` is a plot's yard radius; it is absent on the other
## kinds (a gate with a yard is a row that cannot be honoured).
@export var structures: Array = []

## The biome surface table: one Dictionary per biome the world's ground law
## can return.
##   {"biome_id": int, "name": String, "detail_km2": float,
##    "grass_km2": float, "tree_km2": float, "stone_km2": float,
##    "ground_color": Color}
## `biome_id` is the provider's OWN local id for the biome (a namespace it
## documents and never renumbers), so a row is keyed by the id the law emits.
## `detail_km2` is scatter props, `grass_km2` blades, `tree_km2` trunks and
## `stone_km2` loose ground stones, all per square kilometre: AUTHORED
## densities, because how loud a band of stone is is a fact about a place.
## `ground_color` is the albedo the clipmap paints under the band, which is why
## it is not `BiomeBand.palette_*` (those paint the props standing on it).
##
## WHICH FIELDS ARE REQUIRED. `detail_km2` and `grass_km2` are -- every world
## that has a ground law scatters those two, and a missing row is a refusal.
## `tree_km2` and `stone_km2` are NOT: a world without a canopy (the moon, the
## underworld) authors neither, and the door that needs one refuses by name
## (`TerrainProvider.density_read`). An absent density reads -1.0 and -1.0 is
## refused as a value, so "this world grows no trees" (0.0, authored) can never
## be confused with "nobody filled this in". `ground_color` is optional too,
## and an unauthored colour reads MISSING-TEXTURE MAGENTA -- the scream, not a
## plausible grey. All three worlds author it now: the conjured worlds paint
## their ground straight from the row, and the main world PUBLISHES its rows as
## `TerrainGen`'s palette, because the albedo used to be a `match` table in the
## terrain law and retuning a band's paint meant editing code.
##
## The moon and the underworld carried these as `const` Dictionaries in their
## providers until this category existed, and the main world carried four
## (`TREE_DENSITY_KM2`, `DETAIL_DENSITY_KM2`, `STONE_DENSITY_KM2`,
## `GRASS_DENSITY_KM2`) in `terrain_provider.gd` while its own comment called
## them "deliberately data". `BiomeBand` could not be the home: the moon has no
## band declarations at all (its biomes are crater geometry, not radial bands),
## so a band-only family would have covered one world and left the other in
## code.
@export var biomes: Array = []

## The arena cover patterns: one Dictionary per INSTANCE MODE the room runs in.
##   {"mode": int, "layout": Array, "rock_size": Vector3}
## `mode` is an `InstanceContract.InstanceMode` value (`0` ELIMINATION, `1`
## TEAM_DEATHMATCH). The schema keeps the NUMBERS rather than preloading the
## enum: this record is data and the contract is a scene class, so a mode the
## contract renumbers is refused here by name instead of placed by a stale
## integer. `layout` is the fair, symmetric pattern as `[x, z]` OFFSETS of the
## room's half-extent (so -1..1 is the wall), and `rock_size` is the metre box
## each cover piece draws.
##
## WHY THE PATTERN IS PER MODE, NOT PER ZONE. The sandpit's midfield slabs and
## the coliseum's perimeter colonnade were always two decisions about two game
## modes -- `arena_instance.gd` carried them as `COVER_LAYOUT` and
## `ELIM_COVER_LAYOUT`, and its own comment says a TDM room gets the slabs. A
## third TDM room inheriting the TDM pattern is the authored intent, so a row
## names the mode it dresses and the room scales it by its own half-extent.
## ROYALE rooms stay bare on purpose (terrain cover belongs to the valley), so
## a royale row is refused as a layout nothing draws.
##
## WHY A RECORD ID IS A ZONE ID HERE. Every other category fills a world and
## keys on `WorldData.id`. An arena's covers belong to a ROOM, and the room is
## what `zone_data` hands the instance controller -- so an arena zone's record
## carries the ZONE id (`zone_arena_sandpit`), lives at
## `record_path("zone_arena_sandpit")`, and resolves through the same
## `get_world_content` door. A record is content for the place it names: for a
## world that place is the world, for an arena it is the zone.
@export var arena_covers: Array = []

## The authored place lore: one Dictionary per place a player can stand in
## (T123 zones, T125 bands). A place gets prose a person would read -- not a
## spec -- covering what the place is, who lives and works there, what a
## traveller notices first, what happened here before, and one hook that makes
## a person want to walk further.
##   {"id": String, "zone_id": String, "band_id": String, "title": String,
##    "overview": String, "people": String, "first_sight": String,
##    "history": String, "hook": String}
## A row is scoped by exactly ONE of `zone_id` or `band_id`: `id` is `lore_`
## plus that scope id (`lore_zone_starter_plains`, `lore_biome_moon_regolith`).
## A zone row's `zone_id` must name a real data/zones record (the graph edge
## `world_content.lore.zone_id -> zones` walks it). A band row's `band_id` must
## name a real BiomeBand record under data/biomes/ (the graph edge
## `world_content.lore.band_id -> biomes` walks it). Rows sit on the record for
## the world or room they belong to: the main world record carries its own
## zones, an arena room carries its own, the moon carries its three bands, the
## underworld carries the Root Camp and its five outer bands. A row is not a
## placement; it is what the place says about itself.
@export var lore: Array = []

## The frames a town row may ride. A typo here used to mean a whole roster
## stood on the wrong plaza with no error; it is a named refusal now.
const NPC_FRAMES := ["spawn", "capitol"]

## The structure kinds this record can place. A typo here would mean a row that
## no builder ever asks for -- a gate that silently does not stand -- so it is a
## named refusal.
const STRUCTURE_KINDS := ["gate", "portal", "plot"]

## The categories this record can place, in the order the scene places them.
const CATEGORIES := ["enemy_batches", "town_npcs", "guards", "structures", "biomes", "arena_covers", "lore"]

## The prose fields every lore row must fill. A row without one of these is a
## place that forgot to say what it is, so the record refuses it by name.
const LORE_FIELDS := ["title", "overview", "people", "first_sight", "history", "hook"]

## The instance modes an arena cover row may name. ELIMINATION (0) and
## TEAM_DEATHMATCH (1) draw cover; ROYALE (2) keeps bare terrain, so a row for
## it would be a layout nothing places.
const ARENA_MODES := [0, 1]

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


## The town roster as normalized copies, in authored order. Never the stored
## Dictionaries: a caller that mutates what it gets must not edit the record.
func town_npc_plan() -> Array:
	var out: Array = []
	for entry in town_npcs:
		if entry is not Dictionary:
			continue
		var row: Dictionary = entry
		out.append({
			"npc_id": str(row.get("npc_id", "")),
			"bearing_deg": float(row.get("bearing_deg", 0.0)),
			"reach_rad": float(row.get("reach_rad", 0.0)),
			"frame": str(row.get("frame", "")),
		})
	return out


## The town watch as normalized copies, in authored order.
func guard_plan() -> Array:
	var out: Array = []
	for entry in guards:
		if entry is not Dictionary:
			continue
		var row: Dictionary = entry
		out.append({
			"guard_id": str(row.get("guard_id", "")),
			"bearing_deg": float(row.get("bearing_deg", 0.0)),
			"reach_rad": float(row.get("reach_rad", 0.0)),
		})
	return out


## The structural plan as normalized copies, in authored order. Never the
## stored Dictionaries: a caller that mutates what it gets must not edit the
## record.
func structure_plan() -> Array:
	var out: Array = []
	for entry in structures:
		if entry is not Dictionary:
			continue
		var row: Dictionary = entry
		out.append({
			"node": str(row.get("node", "")),
			"label": str(row.get("label", "")),
			"target_world": str(row.get("target_world", "")),
			"bearing_deg": float(row.get("bearing_deg", 0.0)),
			"reach_rad": float(row.get("reach_rad", 0.0)),
			"kind": str(row.get("kind", "")),
			"ref_id": str(row.get("ref_id", "")),
			"radius_m": float(row.get("radius_m", 0.0)),
		})
	return out


## The rows of ONE kind, for the builder that places that kind. An unknown kind
## is no rows, and `kind_refusal` says so by name.
func structures_for(kind: String) -> Array:
	var out: Array = []
	for row in structure_plan():
		if str(row["kind"]) == kind:
			out.append(row)
	return out


func structure_count() -> int:
	return structures.size()


## The biome surface table as normalized copies, in authored order.
func biome_plan() -> Array:
	var out: Array = []
	for entry in biomes:
		if entry is not Dictionary:
			continue
		var row: Dictionary = entry
		out.append({
			"biome_id": int(row.get("biome_id", -1)),
			"name": str(row.get("name", "")),
							"detail_km2": float(row.get("detail_km2", 0.0)),
				"grass_km2": float(row.get("grass_km2", 0.0)),
				# -1.0 is UNAUTHORED, not zero: see the field comment on `biomes`.
				"tree_km2": float(row.get("tree_km2", -1.0)),
				"stone_km2": float(row.get("stone_km2", -1.0)),
				"ground_color": row.get("ground_color", Color.MAGENTA),
		})
	return out


## The one row for a biome id, or an empty Dictionary when this record places
## none. Empty is NOT a neutral default: `biome_refusal` names what is missing
## and a ground law that gets it paints magenta, never a plausible grey.
func biome_row(biome_id: int) -> Dictionary:
	for row in biome_plan():
		if int(row["biome_id"]) == biome_id:
			return row
	return {}


func biome_count() -> int:
	return biomes.size()


## The reason this record carries no row for a biome, or "" when it does. A
## world may honestly paint no props on a biome (a zero-density row is a row);
## what it may not do is leave the biome out and let a code literal fill the gap.
func biome_refusal(biome_id: int) -> String:
	if biome_row(biome_id).is_empty():
		return "world_content '%s': no row for biome %d (author one in %s)" % [id, biome_id, record_path(id)]
	return ""


## Where a world's record is expected. One source for the path every refusal
## and every test names.
static func record_path(world_id: String) -> String:
	return "data/world_content/world_content_%s.tres" % world_id


## The one message for a world with no record at all, so DataService and the
## two conjured ground laws refuse in the same words instead of three near
## copies.
static func missing_refusal(world_id: String) -> String:
	return "world_content: no record for world '%s' (author %s)" % [world_id, record_path(world_id)]


## The reason a structure KIND places nothing, or "" when it has rows. A world
## may honestly place no portal; what it may not do is place none silently.
func kind_refusal(kind: String) -> String:
	if not STRUCTURE_KINDS.has(kind):
		return "world_content '%s': unknown structure kind '%s' (known: %s)" % [id, kind, ", ".join(STRUCTURE_KINDS)]
	if structures_for(kind).is_empty():
		return "world_content '%s': no structures of kind '%s'" % [id, kind]
	return ""


func town_npc_count() -> int:
	return town_npcs.size()


func guard_count() -> int:
	return guards.size()


## How many rows one category places. An unknown category is 0 and
## `category_refusal` says so by name.
func category_count(category: String) -> int:
	match category:
		"enemy_batches":
			return enemy_batches.size()
		"town_npcs":
			return town_npcs.size()
		"guards":
			return guards.size()
		"structures":
			return structures.size()
		"biomes":
			return biomes.size()
		"arena_covers":
			return arena_covers.size()
		"lore":
			return lore.size()
	return 0


## The reason a category places nothing, or "" when it has rows. This is a
## NAMED refusal for the scene to log, not an invalid record: a world may
## honestly place no guards. What it may not do is place none silently.
func category_refusal(category: String) -> String:
	if not CATEGORIES.has(category):
		return "world_content '%s': unknown category '%s' (known: %s)" % [id, category, ", ".join(CATEGORIES)]
	if category_count(category) == 0:
		return "world_content '%s': no %s rows (this record places none of that content)" % [id, category]
	return ""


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
	if _places_nothing():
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
		var placed := _batch_placement_refusal("batch", i, template_id, row)
		if placed != "":
			return placed
		var bearing := float(row.get("bearing_deg", 0.0))
		var reach := float(row.get("reach_rad", 0.0))
		var key := "%s@%.1f/%.4f" % [template_id, bearing, reach]
		if seen.has(key):
			return "world_content '%s': batch %d ('%s') duplicates batch %d (same template, bearing and reach)" % [id, i, template_id, int(seen[key])]
		seen[key] = i
	var npc_refusal := _roster_refusal("town_npcs", town_npcs, "npc_id", true)
	if npc_refusal != "":
		return npc_refusal
	var guard_refusal := _roster_refusal("guards", guards, "guard_id", false)
	if guard_refusal != "":
		return guard_refusal
	var structure_refusal := _structures_refusal()
	if structure_refusal != "":
		return structure_refusal
	var biome_refusal := _biomes_refusal()
	if biome_refusal != "":
		return biome_refusal
	var cover_refusal := _arena_covers_refusal()
	if cover_refusal != "":
		return cover_refusal
	return _lore_refusal()


## A record that places nothing at all -- no roster, no structure, no biome --
## is the "empty world, no error" this record exists to prevent, and it keeps
## the message the spawn receipt pins. A record may honestly place ONE
## category: the moon authors biomes and no wildlife, and an arena zone authors
## cover and nothing else -- those are a world and a room, not empty rosters.
func _places_nothing() -> bool:
	return enemy_batches.is_empty() and biomes.is_empty() and town_npcs.is_empty() \
		and guards.is_empty() and structures.is_empty() and arena_covers.is_empty() \
		and lore.is_empty()


## The biome table. Every row needs the law's own id, a name a refusal can
## print, both densities (zero is legal, absent is not) and a colour; an id
## claimed twice is one biome painted in two places.
func _biomes_refusal() -> String:
	var seen: Dictionary = {}
	for i in biomes.size():
		var entry = biomes[i]
		if entry is not Dictionary:
			return "world_content '%s': biome %d is not a dictionary" % [id, i]
		var row: Dictionary = entry
		if not row.has("biome_id"):
			return "world_content '%s': biome %d names no biome_id" % [id, i]
		var bid: int = int(row.get("biome_id", -1))
		if bid < 0:
			return "world_content '%s': biome %d has biome_id %d (a biome id is the provider's own non-negative id)" % [id, i, bid]
		if str(row.get("name", "")).strip_edges() == "":
			return "world_content '%s': biome %d ('%d') names no name" % [id, i, bid]
		for key in ["detail_km2", "grass_km2"]:
			if not row.has(key):
				return "world_content '%s': biome %d ('%d') needs %s (zero is legal, absent is not)" % [id, i, bid, key]
			if float(row.get(key, 0.0)) < 0.0:
				return "world_content '%s': biome %d ('%d') %s is negative" % [id, i, bid, key]
			# The optional densities. A row that authors none has no key at all;
			# a row that authors a negative one is refused (see the field comment).
			for dkey in ["tree_km2", "stone_km2"]:
				if row.has(dkey) and float(row.get(dkey, 0.0)) < 0.0:
					return "world_content '%s': biome %d ('%d') %s is negative (an unauthored density is ABSENT, never -1)" % [id, i, bid, dkey]
			# A ground colour is authored by a world that paints its ground from
			# this table. The main world paints through `TerrainGen`'s splat law, so
			# absence is legal and `biome_plan` answers magenta for it.
			if row.has("ground_color") and not (row.get("ground_color") is Color):
				return "world_content '%s': biome %d ('%d') ground_color is not a Color" % [id, i, bid]
		if seen.has(bid):
			return "world_content '%s': biome %d ('%d') duplicates biome %d (same biome id)" % [id, i, bid, int(seen[bid])]
		seen[bid] = i
	return ""


## Shared placement check for one row: the bearing and reach legs every
## category needs. `label` names the row kind in the message.
func _batch_placement_refusal(label: String, i: int, name: String, row: Dictionary) -> String:
	if not row.has("bearing_deg") or not row.has("reach_rad"):
		return "world_content '%s': %s %d ('%s') needs bearing_deg and reach_rad" % [id, label, i, name]
	var bearing := float(row.get("bearing_deg", 0.0))
	if absf(bearing) >= 360.0:
		return "world_content '%s': %s %d ('%s') bearing %.1f is outside one turn (-360, 360)" % [id, label, i, name, bearing]
	var reach := float(row.get("reach_rad", 0.0))
	if reach <= 0.0 or reach >= PI:
		return "world_content '%s': %s %d ('%s') reach %.4f rad is outside (0, PI)" % [id, label, i, name, reach]
	return ""


## The legs a whole roster shares (town NPCs, the town watch): an optional
## category (empty is legal -- the scene logs `category_refusal`), but every
## ROW it does carry must be placeable, and `with_frame` adds the frame leg a
## town roster needs. Duplicate keys are the same body twice on one spot.
func _roster_refusal(category: String, rows: Array, id_key: String, with_frame: bool) -> String:
	var seen: Dictionary = {}
	for i in rows.size():
		var entry = rows[i]
		if entry is not Dictionary:
			return "world_content '%s': %s %d is not a dictionary" % [id, category, i]
		var row: Dictionary = entry
		var row_id := str(row.get(id_key, "")).strip_edges()
		if row_id == "":
			return "world_content '%s': %s %d names no %s" % [id, category, i, id_key]
		var placed := _batch_placement_refusal(category.trim_suffix("s"), i, row_id, row)
		if placed != "":
			return placed
		var key := "%s@%.1f" % [row_id, float(row.get("bearing_deg", 0.0))]
		if with_frame:
			var frame := str(row.get("frame", "")).strip_edges()
			if not NPC_FRAMES.has(frame):
				return "world_content '%s': %s %d ('%s') frame '%s' is not one of %s" % [id, category, i, row_id, frame, ", ".join(NPC_FRAMES)]
			key = "%s@%s@%.1f" % [row_id, frame, float(row.get("bearing_deg", 0.0))]
		if seen.has(key):
			return "world_content '%s': %s %d ('%s') duplicates row %d (same id and bearing)" % [id, category, i, row_id, int(seen[key])]
		seen[key] = i
	return ""


## The structural rows. A row that names no node, an unknown kind, a gate with
## no target world, a portal or a plot with no `ref_id`, a plot with no yard
## radius, a yard authored on a kind that has none, a bearing outside one turn
## or a reach outside (0, PI) is refused; and one node claimed twice is one
## structure standing in two places, which is never what a designer meant.
func _structures_refusal() -> String:
	var seen: Dictionary = {}
	for i in structures.size():
		var entry = structures[i]
		if entry is not Dictionary:
			return "world_content '%s': structures %d is not a dictionary" % [id, i]
		var row: Dictionary = entry
		var node := str(row.get("node", "")).strip_edges()
		if node == "":
			return "world_content '%s': structures %d names no node" % [id, i]
		var kind := str(row.get("kind", "")).strip_edges()
		if not STRUCTURE_KINDS.has(kind):
			return "world_content '%s': structures %d ('%s') kind '%s' is not one of %s" % [id, i, node, kind, ", ".join(STRUCTURE_KINDS)]
		var placed := _batch_placement_refusal("structure", i, node, row)
		if placed != "":
			return placed
		if kind == "plot":
			if float(row.get("radius_m", 0.0)) <= 0.0:
				return "world_content '%s': structure %d ('%s') is a plot with no radius_m" % [id, i, node]
		elif row.has("radius_m") and float(row.get("radius_m", 0.0)) != 0.0:
			return "world_content '%s': structure %d ('%s') authors radius_m but is a %s (only a plot has a yard)" % [id, i, node, kind]
		if kind == "gate" and str(row.get("target_world", "")).strip_edges() == "":
			return "world_content '%s': structure %d ('%s') is a gate and names no target_world" % [id, i, node]
		# ref_id is the record a PORTAL leads to. A gate carries target_world and a
		# plot carries its own node name plus a yard, so neither has an id to
		# point at: requiring one on a plot made it echo `node` and turned a node
		# name into a dangling record reference.
		if kind == "portal" and str(row.get("ref_id", "")).strip_edges() == "":
			return "world_content '%s': structure %d ('%s') is a portal and names no gateway ref_id" % [id, i, node]
		if seen.has(node):
			return "world_content '%s': structure %d ('%s') duplicates structure %d (same node)" % [id, i, node, int(seen[node])]
		seen[node] = i
	return ""


## The cover pattern for one mode: `{"layout": Array[Vector2], "rock_size":
## Vector3}`, or `{}` when this record authors none (`arena_cover_refusal` says
## why). The layout is COPIED into Vector2s -- a caller that moves a spot must
## not edit the record, and a Vector2 is what the room multiplies by its own
## half-extent.
func arena_cover(mode: int) -> Dictionary:
	for entry in arena_covers:
		if not (entry is Dictionary):
			continue
		var row: Dictionary = entry
		if int(row.get("mode", -1)) != mode:
			continue
		var layout: Array = []
		for spot in row.get("layout", []):
			if spot is Vector2:
				layout.append(spot)
			elif spot is Array and (spot as Array).size() >= 2:
				layout.append(Vector2(float(spot[0]), float(spot[1])))
		return {"layout": layout, "rock_size": row.get("rock_size", Vector3.ZERO)}
	return {}


## The lore rows as normalized copies, in authored order. Never the stored
## Dictionaries: a caller that mutates what it gets must not edit the record.
func lore_plan() -> Array:
	var out: Array = []
	for entry in lore:
		if not (entry is Dictionary):
			continue
		var row: Dictionary = entry
		var copy: Dictionary = {
			"id": str(row.get("id", "")),
			"zone_id": str(row.get("zone_id", "")),
			"band_id": str(row.get("band_id", "")),
		}
		for field in LORE_FIELDS:
			copy[field] = str(row.get(field, ""))
		out.append(copy)
	return out


func lore_count() -> int:
	return lore.size()


## The lore row wired to one zone, or {} when this record carries none.
func lore_for_zone(zone_id: String) -> Dictionary:
	for row in lore_plan():
		if str(row["zone_id"]) == zone_id:
			return row
	return {}


## The lore row wired to one band, or {} when this record carries none.
func lore_for_band(band_id: String) -> Dictionary:
	for row in lore_plan():
		if str(row["band_id"]) == band_id:
			return row
	return {}


## The lore row for any standable place id -- a zone id or a band id.
func lore_for_place(place_id: String) -> Dictionary:
	var row := lore_for_zone(place_id)
	if not row.is_empty():
		return row
	return lore_for_band(place_id)


## Every lore row this record carries is scoped to exactly one real place id
## (`zone_id` or `band_id`), with an id, a title and all five prose fields. A
## missing id, empty scope, both scopes set, read-as-empty field, or an id
## claimed twice is a place nobody can look up or read.
func _lore_refusal() -> String:
	var seen: Dictionary = {}
	for i in lore.size():
		var entry = lore[i]
		if not (entry is Dictionary):
			return "world_content '%s': lore %d is not a dictionary" % [id, i]
		var row: Dictionary = entry
		var row_id := str(row.get("id", "")).strip_edges()
		if row_id == "":
			return "world_content '%s': lore %d names no id" % [id, i]
		if not row_id.begins_with("lore_"):
			return "world_content '%s': lore %d id '%s' must start with lore_" % [id, i, row_id]
		var zone_id := str(row.get("zone_id", "")).strip_edges()
		var band_id := str(row.get("band_id", "")).strip_edges()
		if zone_id == "" and band_id == "":
			return "world_content '%s': lore '%s' names no zone_id or band_id" % [id, row_id]
		if zone_id != "" and band_id != "":
			return "world_content '%s': lore '%s' names both zone_id and band_id (one place per row)" % [id, row_id]
		var scope_id := zone_id if zone_id != "" else band_id
		if row_id != "lore_" + scope_id:
			return "world_content '%s': lore '%s' id must be lore_%s (the place it is wired to)" % [id, row_id, scope_id]
		for field in LORE_FIELDS:
			if str(row.get(field, "")).strip_edges() == "":
				return "world_content '%s': lore '%s' has no %s" % [id, row_id, field]
		if seen.has(row_id):
			return "world_content '%s': lore '%s' duplicates lore %d" % [id, row_id, int(seen[row_id])]
		seen[row_id] = i
	return ""


## The reason this record cannot dress a room in `mode`, or "" when it can. A
## ROYALE room is not a refusal the record can fix -- that mode draws no cover
## at all -- so the message says so instead of pretending a row is missing.
func arena_cover_refusal(mode: int) -> String:
	if not ARENA_MODES.has(mode):
		return "world_content '%s': mode %d draws no arena cover (0 ELIMINATION and 1 TEAM_DEATHMATCH do; ROYALE keeps the valley's own terrain cover)" % [id, mode]
	if arena_cover(mode).is_empty():
		return "world_content '%s': no arena cover row for mode %d (author one in %s)" % [id, mode, record_path(id)]
	return ""


## The arena cover rows. A row that names no mode, an unknown mode, an empty
## layout, a spot that is not an [x, z] pair, a spot outside the room (offsets
## are fractions of the half-extent), a rock size that is not a positive box,
## or one mode claimed twice is refused: each of those builds a room that is
## bare or lopsided with no error.
func _arena_covers_refusal() -> String:
	var seen: Dictionary = {}
	for i in arena_covers.size():
		var entry = arena_covers[i]
		if entry is not Dictionary:
			return "world_content '%s': arena cover %d is not a dictionary" % [id, i]
		var row: Dictionary = entry
		if not row.has("mode"):
			return "world_content '%s': arena cover %d names no mode" % [id, i]
		var mode: int = int(row.get("mode", -1))
		if not ARENA_MODES.has(mode):
			return "world_content '%s': arena cover %d mode %d draws no cover (0 ELIMINATION and 1 TEAM_DEATHMATCH do; ROYALE keeps the valley's own terrain cover)" % [id, i, mode]
		var layout: Variant = row.get("layout", null)
		if not (layout is Array) or (layout as Array).is_empty():
			return "world_content '%s': arena cover %d (mode %d) authors no layout" % [id, i, mode]
		var spots: Array = layout
		for j in spots.size():
			var spot: Variant = spots[j]
			if spot is Vector2:
				spot = [(spot as Vector2).x, (spot as Vector2).y]
			if not (spot is Array) or (spot as Array).size() < 2:
				return "world_content '%s': arena cover %d (mode %d) spot %d is not an [x, z] pair" % [id, i, mode, j]
			var pair: Array = spot
			var x := float(pair[0])
			var z := float(pair[1])
			if absf(x) > 1.0 or absf(z) > 1.0:
				return "world_content '%s': arena cover %d (mode %d) spot %d ([%.3f, %.3f]) is outside the room (offsets are fractions of the half-extent, -1..1)" % [id, i, mode, j, x, z]
		var size: Variant = row.get("rock_size", null)
		if not (size is Vector3):
			return "world_content '%s': arena cover %d (mode %d) rock_size is not a Vector3 box" % [id, i, mode]
		var box: Vector3 = size
		if box.x <= 0.0 or box.y <= 0.0 or box.z <= 0.0:
			return "world_content '%s': arena cover %d (mode %d) rock_size (%.2f, %.2f, %.2f) must be positive on every axis" % [id, i, mode, box.x, box.y, box.z]
		if seen.has(mode):
			return "world_content '%s': arena cover %d (mode %d) duplicates arena cover %d (one pattern per mode)" % [id, i, mode, int(seen[mode])]
		seen[mode] = i
	return ""
