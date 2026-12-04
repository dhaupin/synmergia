## WaterFeatureData - the authored LOOK of a river's two edge features: the
## delta's foam (#188) and the waterfall's face and spray (#187).
##
## LAW vs PAINT, and the line is deliberate. The laws stay where they are:
## the fall threshold is `TerrainGen.WATERFALL_MIN_DROP` (the constant the
## seam mask already uses) and the per-segment falls are `RiverSpec.drops`,
## carried to the renderer on the volume as `corridor_drops`. This record owns
## only what a designer retunes to change how a fall or a mouth READS --
## colours, alphas, and how wide the foam band and the spray cards are.
##
## EVERY WIDTH HERE IS A RATIO, never meters. A river's drawn width scales with
## the planet radius, so a meter literal would read differently on the moon
## than on Synmergia. `foam_width_k` multiplies the EXTRA half width the mouth
## flare added at that node (so the foam is derived from the same number the
## geometry fans with -- no second delta), and `fall_spray_radius_k` multiplies
## the river's own half width.
##
## No fallback record: missing or malformed, `install()` refuses and
## `current()` stays null, and the callers then draw no fan and no falls at
## all. A data mistake costs paint, never law -- it cannot move water, widen a
## swimmable band, or decide where a fall is.
extends Resource
class_name WaterFeatureData

const DATA_ID: String = "water_features"

@export var id: String = DATA_ID
@export var display_name: String = "River features"

## THE DELTA: the corridor's half width multiplies by `mouth_flare` over the
## last `1 - mouth_flare_from_t` of its path, quadratically (the fan the
## geometry draws). 1.0 means "no delta" and is lawful.
@export var mouth_flare: float = 2.6
@export var mouth_flare_from_t: float = 0.8

## THE FOAM BAND (#188): its half width is this multiple of the EXTRA half
## width the flare added at that node. Zero before the flare starts, widest at
## the mouth.
@export var foam_width_k: float = 0.9
@export var foam_color: Color = Color(0.86, 0.92, 0.94)
@export var foam_alpha: float = 0.55

## THE FALL FACE (#187): the vertical sheet a river plunges down at a drop.
## `fall_face_depth_k` is how far below the drop's top the sheet reaches, as a
## multiple of the drop itself -- a tall fall shows more face than a low one.
@export var fall_face_color: Color = Color(0.80, 0.90, 0.95)
@export var fall_face_alpha: float = 0.80
@export var fall_face_depth_k: float = 1.15

## THE SPRAY at the landing: a card this multiple of the river's half width,
## sitting `fall_spray_depth_k` x the drop below the landing so a tall fall
## throws its spray further.
@export var fall_spray_color: Color = Color(0.90, 0.95, 0.97)
@export var fall_spray_alpha: float = 0.45
@export var fall_spray_radius_k: float = 1.6
@export var fall_spray_depth_k: float = 0.25

static var _current: WaterFeatureData = null


static func install(record: WaterFeatureData) -> bool:
	if record == null or not record.is_valid():
		return false
	_current = record
	return true


static func current() -> WaterFeatureData:
	return _current


## Clear a previously installed record (a reload's first half: install refuses
## a bad record, so the caller must not keep the old one looking current).
static func clear() -> void:
	_current = null


## Named refusals. An empty id, a flare below 1.0 (which would NARROW the
## river at its mouth), a flare start outside the path, a foam band wider than
## the flare it rides, an alpha outside (0, 1], or a spray card with no reach
## are all values a designer can type and none of them can be honoured as
## written -- so each one is refused by name rather than clamped silently.
func is_valid() -> bool:
	return refusal() == ""


func refusal() -> String:
	if id.strip_edges() == "":
		return "water_features: no id"
	if mouth_flare < 1.0:
		return "water_features: mouth_flare %.2f narrows the river (must be >= 1.0)" % mouth_flare
	if mouth_flare_from_t <= 0.0 or mouth_flare_from_t >= 1.0:
		return "water_features: mouth_flare_from_t %.2f is not inside the path (0, 1)" % mouth_flare_from_t
	if foam_width_k <= 0.0 or foam_width_k > 2.0:
		return "water_features: foam_width_k %.2f is outside (0, 2]" % foam_width_k
	if fall_face_depth_k <= 0.0 or fall_face_depth_k > 6.0:
		return "water_features: fall_face_depth_k %.2f is outside (0, 6]" % fall_face_depth_k
	if fall_spray_radius_k <= 0.0 or fall_spray_radius_k > 8.0:
		return "water_features: fall_spray_radius_k %.2f is outside (0, 8]" % fall_spray_radius_k
	if fall_spray_depth_k < 0.0 or fall_spray_depth_k > 2.0:
		return "water_features: fall_spray_depth_k %.2f is outside [0, 2]" % fall_spray_depth_k
	if foam_alpha <= 0.0 or foam_alpha > 1.0:
		return "water_features: foam_alpha %.2f is outside (0, 1]" % foam_alpha
	if fall_face_alpha <= 0.0 or fall_face_alpha > 1.0:
		return "water_features: fall_face_alpha %.2f is outside (0, 1]" % fall_face_alpha
	if fall_spray_alpha <= 0.0 or fall_spray_alpha > 1.0:
		return "water_features: fall_spray_alpha %.2f is outside (0, 1]" % fall_spray_alpha
	return ""
