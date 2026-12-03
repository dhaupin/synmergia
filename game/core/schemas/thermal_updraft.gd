## ThermalUpdraft - data-driven sky infrastructure (S12.5).
##
## Without engines, the sky needs roads. Three kinds:
##   THERMAL  - a standing updraft column: glide through it and the
##              sink bends toward float. The long-haul mechanic.
##   LAUNCHER - an ancient launch apparatus: dormant until awakened
##              (server effort / ritual -- the mystery beat), then
##              hurls anyone who steps in skyward so they can catch
##              a nearby thermal. The CODM totem, bent for Synmergia:
##              nobody places them; they wait in the lands.
##   VORTEX   - a standing SWIRL (prd-mounts: "gliders, launchers, and
##              vortex"): a column that lifts like a thermal AND carries
##              a body sideways as it climbs. The turn is the road --
##              climbing one is how you cross a valley without a wing.
##              Same volume, same samplers, one extra axis.
##
## Schema: filename == id, "thermal_" prefix. Placed in
## data/thermals/ and resolved by ThermalService.
extends Resource
class_name ThermalUpdraft

enum Kind {
	THERMAL,   ## standing updraft column
	LAUNCHER,  ## ancient launch apparatus
	VORTEX,    ## standing swirl: lift AND a sideways carry
}

enum Activation {
	ALWAYS,     ## active from boot
	RITUAL,     ## dormant until ThermalService.set_awake() flips it
}

@export var id: String = ""
@export var display_name: String = ""
@export var kind: Kind = Kind.THERMAL
@export var activation: Activation = Activation.ALWAYS
@export var zone_id: String = ""
## Which world owns the column ("" = the surface lands). Conjured
## globe realms hand out updrafts at world-local coordinates; the
## field keeps ownership explicit so a planar sampler and an
## underworld column can share one book without collision ambiguity.
@export var world_id: String = ""
## World-space center of the column/launch volume.
@export var position: Vector3 = Vector3.ZERO
## Radius of influence (m).
@export var radius: float = 12.0
## Top of the column above `position` (m) -- lift applies up to here.
@export var column_height: float = 120.0
## Strength 0..1: fraction of ThermalService.MAX_LIFT this updraft gives.
@export var strength: float = 0.6
## Launchers only: the upward speed they throw you at (m/s).
@export var launch_speed: float = 26.0
## Vortexes only: the sideways carry at the column's base (m/s),
## tangential (counter-clockwise about +Y), decaying up the column the
## way the launch burst does. 0.0 = no swirl, so every other kind reads
## a zero push and nothing has to special-case the axis.
@export var spin_speed: float = 0.0
## The thermal this launcher feeds (id) -- the intended hop.
@export var feeds_thermal_id: String = ""
## Flavor: what the ancients built this for.
@export var lore: String = ""


## Ritual launchers sleep until ThermalService.awaken_launcher flips
## this (the service owns the book + persistence; the schema holds
## the truth the sampler reads).
var awakened: bool = false

## Is this updraft currently giving lift? (A RITUAL column -- launcher
## or vortex -- sleeps until something wakes it; an ALWAYS column
## breathes. The schema does not care which kind the ritual gates: one
## law for the whole sky.)
func is_active() -> bool:
	if activation == Activation.RITUAL:
		return awakened
	return true


## Is this the swirling kind (lift + sideways carry)?
func is_vortex() -> bool:
	return kind == Kind.VORTEX


## The one gate every sampler shares: inside the column's volume, or not.
## Lift, launch burst and swirl must never disagree about the edge.
func inside_column(pos: Vector3) -> bool:
	var flat: Vector2 = Vector2(pos.x - position.x, pos.z - position.z)
	if flat.length() > radius:
		return false
	var height: float = pos.y - position.y
	return height >= -2.0 and height <= column_height


## Sample the vertical speed contribution at a world position
## (0 when outside the column). Launchers inject a full launch burst
## at the base instead of a gradient.
func sample_vertical_speed(pos: Vector3, max_lift: float) -> float:
	if not is_active():
		return 0.0
	if not inside_column(pos):
		return 0.0
	var height: float = pos.y - position.y
	if kind == Kind.LAUNCHER:
		# Launch burst: full throw at the base, decaying up the column.
		return launch_speed * maxf(0.25, 1.0 - height / maxf(column_height, 1.0))
	# THERMAL and VORTEX lift the same way: a vortex is a thermal with a
	# turn, not a second lift law.
	return max_lift * clampf(strength, 0.0, 1.0)


## The swirl's sideways push at a world position, the horizontal twin of
## sample_vertical_speed:
##   {"speed": m/s, "direction": tangential unit vector}
## GDScript has no out parameters, so the returned Dictionary IS the
## out_direction pair. Zero (and a zero vector) for every non-vortex kind,
## outside the column, and at the eye's dead center -- a body exactly on
## the axis has no tangential direction to be carried along, so it only
## rises. The carry decays up the column like the launch burst: full at
## the base, a quarter at the top, so climbing a swirl rides it.
func sample_horizontal_speed(pos: Vector3) -> Dictionary:
	var out: Dictionary = {"speed": 0.0, "direction": Vector3.ZERO}
	if not is_vortex() or not is_active():
		return out
	if not inside_column(pos):
		return out
	var radial: Vector3 = Vector3(pos.x - position.x, 0.0, pos.z - position.z)
	if radial.length_squared() < 0.000001:
		return out
	var height: float = clampf((pos.y - position.y) / maxf(column_height, 1.0), 0.0, 1.0)
	out["speed"] = maxf(spin_speed, 0.0) * maxf(0.25, 1.0 - height)
	# Counter-clockwise about +Y: (+x, +z) radial -> (-z, +x).
	out["direction"] = Vector3(-radial.z, 0.0, radial.x).normalized()
	return out
