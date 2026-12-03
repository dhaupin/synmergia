## TrackedDestination - the ONE per-player "where am I heading" book.
##
## The compass has always followed WaypointService's active waypoint and
## only that: a quest giver, a sky road, your house or a boss you tapped on
## the map could be SEEN but never FOLLOWED. This is the one idea of "the
## target", so the tape and the maps cannot disagree about what the arrow
## points at.
##
## A static book, not an autoload: a headless probe clears and tracks
## without a scene, and every caller (the compass, both maps, the HUD)
## reads the same two fields -- `position` (the frame its surface already
## draws in) and `id` (so a synced pin can be recognised again).
##
## Tracking is NOT navigation: it stores a point and emits nothing. The
## compass polls it, the HUD clears it on arrival, and tapping another pin
## replaces it. A pin with no place -- Vector3.ZERO, the honest "unplaced"
## value this codebase refuses everywhere -- is NEVER tracked: the compass
## must not point at the planet's core.
##
## TWO FRAMES, and the KIND says which: a TERRITORY is a planet-chart point
## (`dir * PLANET_RADIUS_METERS`, the atlas's own frame), every other pin is a
## local body position. `is_globe_kind` is the one place that answers, because
## a consumer that subtracts one frame from the other is off by a planet radius
## -- which is exactly how a tapped territory made the compass disappear.
extends RefCounted

## How close counts as arrived. The compass's own WAYPOINT_MIN_DISTANCE is
## a display rule (do not draw a pin on top of yourself), not arrival.
const REACHED_METERS: float = 12.0

## Pin kind -> WaypointIcon value (ui/components/waypoint_icon.gd). The
## compass DRAWS these: the ASCII purge emptied the font glyphs, so a
## character here would be a blank space.
const KIND_ICONS: Dictionary = {
	"waypoint": 0,   ## FLAG
	"poi": 1,        ## STAR
	"boss": 3,       ## SKULL
	"current": 8,    ## COMPASS
	"quest": 6,      ## QUEST
	"offer": 6,      ## QUEST (a giver's door is a quest pin)
	"house": 4,      ## HOUSE
	"sky": 1,        ## STAR
	"vortex": 8,     ## COMPASS (a swirl carries, it does not stand)
	"territory": 1,  ## STAR
	"player": 7,     ## PLAYER
}
const DEFAULT_ICON: int = 0

## The kinds whose `position` is a planet-chart point rather than a local body
## position. One entry today (RegionPins draws territories on the globe).
const GLOBE_KINDS: Dictionary = {"territory": true}

## player_id -> {id, label, kind, position, color}
static var _tracked: Dictionary = {}


## Track a pin. False (and no change) when there is nothing honest to
## follow: no player, no id, no place, or a place at the origin.
static func track(player_id: String, pin: Dictionary) -> bool:
	if player_id == "" or pin.is_empty():
		return false
	var pin_id := str(pin.get("id", ""))
	var pos_v: Variant = pin.get("position")
	if pin_id == "" or not (pos_v is Vector3):
		return false
	var pos: Vector3 = pos_v
	if not pos.is_finite() or pos.length_squared() < 0.000001:
		return false
	_tracked[player_id] = {
		"id": pin_id,
		"label": str(pin.get("label", "")),
		"kind": str(pin.get("kind", "")),
		"position": pos,
		"color": int(pin.get("color", 4)),
	}
	return true


static func track_for_local_player(pin: Dictionary) -> bool:
	return track(local_player_id(), pin)


static func clear(player_id: String) -> void:
	_tracked.erase(player_id)


static func clear_local() -> void:
	clear(local_player_id())


## A copy: callers must not be able to mutate the book through the getter.
static func get_tracked(player_id: String) -> Dictionary:
	var entry: Variant = _tracked.get(player_id, {})
	if entry is Dictionary:
		return (entry as Dictionary).duplicate()
	return {}


static func position_for(player_id: String) -> Variant:
	var entry: Variant = _tracked.get(player_id, {})
	if not (entry is Dictionary):
		return null
	var pos: Variant = (entry as Dictionary).get("position")
	return pos if pos is Vector3 else null


static func is_tracked(player_id: String, pin_id: String) -> bool:
	if pin_id == "":
		return false
	var entry: Variant = _tracked.get(player_id, {})
	if not (entry is Dictionary):
		return false
	return str((entry as Dictionary).get("id", "")) == pin_id


## True once the body is inside REACHED_METERS of the tracked point. The HUD
## asks this on its 1 Hz slot; a probe asks it with its own numbers.
static func reached(player_id: String, body_position: Vector3) -> bool:
	var pos: Variant = position_for(player_id)
	if not (pos is Vector3):
		return false
	return body_position.distance_to(pos as Vector3) <= REACHED_METERS


## Does this kind ride the planet chart? The frame is asked for, never assumed.
static func is_globe_kind(kind: String) -> bool:
	return GLOBE_KINDS.has(kind)


## Ground distance to a globe-frame pin: the ARC between the body's own planet
## up and the pin's direction. The compass prints it and reached_globe compares
## it, so "12 m" means the same thing on the tape and in the arrival check.
## INF (never "arrived", never drawn) when either end is unplaced.
static func globe_arc_meters(pin_position: Vector3, planet_up: Vector3) -> float:
	if pin_position.length_squared() < 0.000001 or planet_up.length_squared() < 0.000001:
		return INF
	return planet_up.normalized().angle_to(pin_position.normalized()) * Spherical.PLANET_RADIUS_METERS


## Arrival at a globe-frame pin, measured from the body's radial rather than
## its local position (plain `reached` stays the local law).
static func reached_globe(player_id: String, planet_up: Vector3) -> bool:
	var pinned: Variant = position_for(player_id)
	if not (pinned is Vector3):
		return false
	return globe_arc_meters(pinned as Vector3, planet_up) <= REACHED_METERS


static func icon_for(kind: String) -> int:
	return int(KIND_ICONS.get(kind, DEFAULT_ICON))


## The viewer, resolved at call time (this module is autoload-free on
## purpose: a probe hands in its own player id).
static func local_player_id() -> String:
	var ml := Engine.get_main_loop()
	if ml == null or not (ml is SceneTree):
		return ""
	var pm: Node = (ml as SceneTree).root.get_node_or_null(NodePath("PlayerManager"))
	if pm == null:
		return ""
	if pm.has_method("get_local_player_id"):
		return str(pm.call("get_local_player_id"))
	return ""
