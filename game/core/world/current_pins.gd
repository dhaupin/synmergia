## CurrentPins - the ONE projection from authored water currents to a pin.
##
## OceanVolume has carried `current_direction` + `current_strength` since
## S14 (data/oceans/*.tres: the haven shelf runs east at 0.4, the sundered
## sea at 0.5, the underglow lake at 0.35), OceanService pushes swimmers
## with `current_vector()`, and NOTHING has ever put a current on a map.
##
## The reason is honest and it is why this file adds a FIELD, not a guess:
## a current is a property of a water VOLUME, not a point. The sundered
## sea is a shell 19,400 m around the world's core; it has no center a disk
## could draw, and pinning "the sea" at (0,0,0) would put a current at the
## planet's core. So the volume authors `map_anchor` (its own map point, in
## the same local floating-origin frame as its floor_center) and this module
## reads that ONE field for placement.
##
## Sibling of sky_road_pins.gd, same laws:
##   - static and autoload-free at parse time, so a headless probe hands in
##     its own volume book and a HUD booted without OceanService gets [];
##   - the projection is shared, so every surface draws the same currents;
##   - a volume with no anchor (Vector3.ZERO) is NO pin -- and so is a
##     volume with no current to draw (strength <= 0, or a direction of
##     zero): a "current" map that marks still water is a lie.
extends RefCounted

## Pin ids start with this so a surface removes exactly its own set on the
## next sync and can never sweep a live entity marker.
const CURRENT_PREFIX: String = "CURRENT_"

## Pin kind. The surfaces own their marker numbering; this is the
## classification they agree on.
const KIND_CURRENT: String = "current"

## Five volumes are authored today; the cap is a bound, not a filter.
const MAX_PINS: int = 16


## Pins for the local client's water book.
static func pins_for_local_player() -> Array:
	return pins(_live_volumes())


## Every authored current with a place, as pins. `volumes` is the
## OceanService book (or stand-in data); an empty book is an empty layer,
## never an invented current.
static func pins(volumes: Array) -> Array:
	var out: Array = []
	for volume in volumes:
		var pin := pin_for(volume)
		if pin.is_empty():
			continue
		out.append(pin)
		if out.size() >= MAX_PINS:
			break
	return out


## One volume -> one pin ({} when it has no honest place or no current).
## Public so a probe can assert the law without a live map.
static func pin_for(volume) -> Dictionary:
	if volume == null:
		return {}
	if not ("id" in volume) or not ("map_anchor" in volume):
		return {}
	var id: String = str(volume.get("id"))
	if id == "":
		return {}
	var anchor_v: Variant = volume.get("map_anchor")
	if not (anchor_v is Vector3):
		return {}
	var anchor: Vector3 = anchor_v
	# (0,0,0) is the shipped default for a volume nobody has anchored yet
	# (and the honest value for the planet-wide radial sea, whose
	# floor_center IS the world's core): no anchor, no pin.
	if anchor.length_squared() < 0.000001:
		return {}
	var strength: float = 0.0
	if "current_strength" in volume:
		strength = float(volume.get("current_strength"))
	# Still water is not a current. The Deep Root's cistern is authored at
	# strength 0.0 on purpose; a marker there would advertise a push that
	# the physics never applies.
	if strength <= 0.0:
		return {}
	var direction: Vector3 = Vector3.ZERO
	if "current_direction" in volume:
		var dir_v: Variant = volume.get("current_direction")
		if dir_v is Vector3:
			direction = dir_v
	if direction.length_squared() < 0.000001:
		return {}
	var label: String = ""
	if "display_name" in volume:
		label = str(volume.get("display_name"))
	if label == "":
		label = id
	return {
		"id": CURRENT_PREFIX + id,
		"volume_id": id,
		"label": label,
		"position": anchor,
		"kind": KIND_CURRENT,
		# The push, exactly as OceanService.current_vector() composes it.
		"direction": direction.normalized(),
		"strength": strength,
	}


## OceanService owns the book; a probe (or a boot without the service) gets
## [] rather than an invented current.
static func _live_volumes() -> Array:
	var service := _service("OceanService")
	if service != null and service.has_method("all_volumes"):
		var book: Variant = service.call("all_volumes")
		if book is Array:
			return book
	return []


static func _service(autoload_name: String) -> Node:
	var ml := Engine.get_main_loop()
	if ml == null or not (ml is SceneTree):
		return null
	return (ml as SceneTree).root.get_node_or_null(NodePath(autoload_name))
