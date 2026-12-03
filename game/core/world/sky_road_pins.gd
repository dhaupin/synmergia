## SkyRoadPins - the ONE projection from the sky roads to a world pin.
##
## The sky has roads (S12.5): standing updraft columns and the ancient
## launchers that throw you into them. Both are authored places with a
## real world position, ThermalService samples them every physics tick,
## and NOTHING has ever put them on a map -- the one system whose whole
## point is "fly from here to there" had no "here" on the disk, the full
## map, or the compass. This module is the sender for a sky layer.
##
## Sibling of quest_map_pins.gd and world_anchor_pins.gd, same laws:
##   - static and autoload-free at parse time, so a headless probe hands
##     in its own updraft book and a HUD booted without ThermalService
##     simply gets [];
##   - the projection is shared, so the disk and the full map can never
##     disagree about where the sky road starts;
##   - a place with no placement is NO pin. (0,0,0) is the authored
##     default for an updraft nobody has placed yet, and the minimap hides
##     a marker at the origin -- the empty-layer defect this round refuses
##     by construction. Shipped data already has one such column
##     (thermal_coliseum_bowl), so the refusal is the difference between
##     seven honest pins and a pin at the planet's core.
##
## TWO facts come out of the data, not out of this file:
##   WORLD   A column declares which world owns it ("" = the surface
##           lands, per the schema). Sampling ignores that field, so a
##           2 km-deep vent would otherwise draw on the surface chart.
##           The viewer's own world decides, and "" and "main" are the
##           same world (globe_player.gd's own law).
##   STATE   A ritual launcher sleeps until the shard awakens it. Its pin
##           still exists -- finding a dormant apparatus is the mystery
##           beat -- but its LABEL says so, computed here once so both
##           surfaces read the same words.
extends RefCounted

const ThermalUpdraft = preload("res://core/schemas/thermal_updraft.gd")

## Pin ids start with this so a surface removes exactly its own set on the
## next sync and can never sweep a live entity marker.
const SKY_PREFIX: String = "SKY_"

## Pin kinds. The surfaces own their marker numbering; this is the
## classification both agree on.
const KIND_THERMAL: String = "thermal"
const KIND_LAUNCHER: String = "launcher"
## The third kind (schema Kind.VORTEX): a column that lifts AND carries
## sideways. It rides the same S layer, but the pin says which road it is.
const KIND_VORTEX: String = "vortex"

## "" and "main" are the same world (the surface lands). Canonicalizing
## here keeps the equivalence in one place instead of a second copy at
## every caller.
const SURFACE_WORLD: String = "main"

## A map readout does not need forty updrafts. Ten are authored today;
## the cap is a bound, not a filter.
const MAX_PINS: int = 24


## Pins for the local body's world (the only one a HUD draws for).
static func pins_for_local_player() -> Array:
	return pins(_live_updrafts(), local_world_id())


## Every placed updraft in `world_id`, as pins. `updrafts` is the
## ThermalService book (or stand-in data); an empty book is an empty layer,
## never an invented pin.
static func pins(updrafts: Array, world_id: String = SURFACE_WORLD) -> Array:
	var world := normalize_world(world_id)
	var out: Array = []
	for updraft in updrafts:
		var pin := pin_for(updraft, world)
		if pin.is_empty():
			continue
		out.append(pin)
		if out.size() >= MAX_PINS:
			break
	return out


## One updraft -> one pin ({} when it has no honest place).
## Public so a probe can assert the law without a live map.
static func pin_for(updraft, world_id: String = SURFACE_WORLD) -> Dictionary:
	if updraft == null:
		return {}
	if not ("id" in updraft) or not ("position" in updraft):
		return {}
	var id: String = str(updraft.get("id"))
	if id == "":
		return {}
	var owner: String = ""
	if "world_id" in updraft:
		owner = str(updraft.get("world_id"))
	if normalize_world(owner) != normalize_world(world_id):
		return {}
	var pos_v: Variant = updraft.get("position")
	if not (pos_v is Vector3):
		return {}
	var placed: Vector3 = pos_v
	# (0,0,0) is the authored default for a column nobody has placed yet.
	if placed.length_squared() < 0.000001:
		return {}
	var kind: int = int(updraft.get("kind")) if "kind" in updraft else ThermalUpdraft.Kind.THERMAL
	var is_launcher: bool = kind == ThermalUpdraft.Kind.LAUNCHER
	var is_vortex: bool = kind == ThermalUpdraft.Kind.VORTEX
	var pin_kind: String = KIND_THERMAL
	if is_launcher:
		pin_kind = KIND_LAUNCHER
	elif is_vortex:
		pin_kind = KIND_VORTEX
	var active: bool = true
	# A stand-in for the book may be a plain Dictionary (the probe's case);
	# only a real object owns the ritual-awake answer.
	if updraft is Object and (updraft as Object).has_method("is_active"):
		active = bool(updraft.call("is_active"))
	var label: String = str(updraft.get("display_name")) if "display_name" in updraft else ""
	if label == "":
		label = id
	# A swirl is a different road from a straight column (it carries you
	# sideways), so its ONE label says which -- the S layer draws one glyph
	# for the whole sky and the words are what tell them apart.
	if is_vortex:
		label = "Vortex: %s" % label
	# A dormant column is a place you walk to and find asleep: shown, and
	# named as such, rather than hidden (which would read as "no road").
	if not active:
		label = "%s (dormant)" % label
	return {
		"id": SKY_PREFIX + id,
		"updraft_id": id,
		"label": label,
		"position": placed,
		"kind": pin_kind,
		"active": active,
		"world_id": normalize_world(owner),
	}


## One spelling for a world id. "" is the surface lands; "main" names the
## same world (globe_player.gd normalizes the two when it resolves a
## planet), so both collapse to SURFACE_WORLD.
static func normalize_world(world_id: String) -> String:
	var key := world_id.strip_edges().to_lower()
	if key == "":
		return SURFACE_WORLD
	return key


## The world the local body stands in, as the pin law spells it. No body
## (a HUD booted headless) reads as the surface: the one world every
## client has.
static func local_world_id() -> String:
	var pm := _service("PlayerManager")
	if pm != null:
		var body: Variant = pm.get("local_player")
		if body != null and is_instance_valid(body) and body is Node and "world_id" in body:
			return normalize_world(str((body as Node).get("world_id")))
	return SURFACE_WORLD


## ThermalService owns the book; a probe (or a boot without the service)
## gets [] rather than an invented road.
static func _live_updrafts() -> Array:
	var service := _service("ThermalService")
	if service != null and service.has_method("get_updrafts"):
		var book: Variant = service.call("get_updrafts")
		if book is Array:
			return book
	return []


static func _service(autoload_name: String) -> Node:
	var ml := Engine.get_main_loop()
	if ml == null or not (ml is SceneTree):
		return null
	return (ml as SceneTree).root.get_node_or_null(NodePath(autoload_name))
