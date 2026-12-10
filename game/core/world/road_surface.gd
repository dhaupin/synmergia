extends RefCounted
class_name RoadSurfaceLaw

## RoadSurfaceLaw -- what the ground under your feet is made of, answered from the
## authored records instead of a literal.
##
## The carve and the data were two different stories. `TerrainGen` owns the road
## GEOMETRY: it builds a meander corridor of a `RoadKind` (TRAIL, COBBLE) and
## reports the corridor weight at a direction. `game/data/roads/*.tres` owns the
## TRAVEL story: speed multiplier, tint, beast clearance, bridge allowance,
## quest followability. For two rounds the records were declared in
## data/relations.json and blessed by the relation lint while NOTHING scanned
## the directory and no code read them -- and the walk applied a hardcoded
## `speed *= 1.05` whenever it stood on any corridor, so the capitol's cobble
## highway carried exactly the dirt trail's pace and `tint`, `clearance_m`,
## `allow_bridges` and `quest_followable` reached no consumer at all.
##
## The seam is `<RoadData>.world_kind`: the record says which carved kind it
## dresses (data owns what), this door is the only reader of that seam (core
## owns how), and a kind no record claims is the neutral ground -- 1.0x, the
## grass -- rather than a refusal, because a surface is always something.
##
## Read this from anything that needs to know the surface: the walk speed
## (`GlobeWorldPlayer`), a future beast-aggression belt (`clearance_m`), the
## deck builder (`allow_bridges` / `deck_visual_id`), a pathing quest
## (`quest_followable`), the vertex paint (`tint`, with the law's built-in
## palette as the fallback it already has).

const TerrainGenRef = preload("res://scenes/worlds/terrain_gen.gd")

## The corridor weight at which the body counts as standing ON the road. One
## constant, shared by the walk and by any other consumer, so "on the road" can
## never mean 0.4 at the walk and 0.5 at the spawn belt.
const ON_ROAD_WEIGHT: float = 0.4

## No benefit: the speed of the ground that is not a road, and the answer for a
## kind no record dresses.
const NEUTRAL_SPEED: float = 1.0

## A missing record for a carved kind is worth saying once (a data bug), not
## once per physics frame.
static var _warned_kinds: Dictionary = {}


## The data catalog, resolved without a bare autoload dependency (this file is
## compiled by tests that may boot before DataService or without it at all).
static func _catalog():
	var loop := Engine.get_main_loop()
	if loop is SceneTree:
		return (loop as SceneTree).root.get_node_or_null("DataService")
	return null


## The record that dresses a carved kind, or null when no record claims it.
static func record_for_kind(kind: int) -> Resource:
	if kind < 0:
		return null
	var ds = _catalog()
	if ds == null or not ds.has_method("get_roads"):
		return null
	var roads: Dictionary = ds.get_roads()
	var found: Resource = null
	for id in roads.keys():
		var rec = roads[id]
		if rec == null or not ("world_kind" in rec):
			continue
		if int(rec.world_kind) != kind:
			continue
		if found != null:
			# TWO RECORDS, ONE KIND. Say it by name and keep the first, so a
			# duplicate cannot silently pick a winner per frame.
			if not _warned_kinds.has("dup_%d" % kind):
				_warned_kinds["dup_%d" % kind] = true
				push_warning("RoadSurfaceLaw: two records dress world_kind %d ('%s' and '%s'); keeping the first"
					% [kind, str(found.get("id")), str(rec.get("id"))])
			continue
		found = rec
	return found


## The record underfoot at a direction on the globe (null off the corridor, or
## when the kind has no record). This is the call a consumer makes: the
## geometry answers where the road is, the data answers what it is.
static func record_underfoot(dir: Vector3, world_seed: PackedByteArray) -> Resource:
	var state: Vector3 = TerrainGenRef.road_state_at(dir, world_seed)
	if state.x <= ON_ROAD_WEIGHT:
		return null
	var kind: int = TerrainGenRef.road_kind_at(dir, world_seed)
	var rec: Resource = record_for_kind(kind)
	if rec == null and not _warned_kinds.has(kind):
		_warned_kinds[kind] = true
		push_warning("RoadSurfaceLaw: carved kind %d has no road record; the ground walks at %.2fx"
			% [kind, NEUTRAL_SPEED])
	return rec


## The walk/ride multiplier on a surface, from the record. A kind with no record
## is the neutral ground.
static func speed_multiplier_for(kind: int) -> float:
	var rec: Resource = record_for_kind(kind)
	if rec == null or not ("speed_multiplier" in rec):
		return NEUTRAL_SPEED
	return float(rec.speed_multiplier)


## Beast clearance in metres for a kind: the record's authored belt, or
## `fallback_m` (the law's built-in ROAD_CLEAR_ANG belt) when no record claims
## the kind. One door for both sides of the respect law.
static func clearance_for(kind: int, fallback_m: float) -> float:
	var rec: Resource = record_for_kind(kind)
	if rec == null or not ("clearance_m" in rec):
		return fallback_m
	return float(rec.clearance_m)
