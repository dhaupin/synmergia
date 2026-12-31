## ModelData - the canonical model record.
## The .glb is the runtime asset; this record is the only place that names it.
##
## This record also owns the LOD chain (#196): which variants exist and the
## camera distance each one takes over at. A renderer CALLS the selection law
## below; it never keeps distance literals of its own.
extends Resource
class_name ModelData

enum Kind {
	ACTOR,
	PROP,
	BLOCK
}

@export var id: String = ""
@export var display_name: String = ""
@export var description: String = ""
@export var kind: Kind = Kind.ACTOR
@export_file("*.glb") var asset_path: String = ""
@export var scale: float = 1.0
@export var animation_clips: Dictionary = {}
@export var source_path: String = ""
@export var generator: String = ""
@export var license: String = ""
@export var attachment_points: Dictionary = {}

## The saddle width of a MOUNT model, in metres: the lateral span of the barrel
## where a rider's knees straddle it, measured off the mesh at the seat line
## (game/tests/probe_mount_seat_width.gd prints the table). `SeatSplay` reads it
## to widen or narrow the rider's stance; 0.0 means "not authored", which leaves
## the shipped `ride_sit` pose exactly as baked. A mount WITH a model must
## author it -- test_ride_seat fails the record that does not.
@export var seat_width_m: float = 0.0

## The LOD chain (#196). Level 0 IS asset_path; these are levels 1..N in
## ascending cost order, and lod_distances[i] is the camera distance (metres)
## at which level i+1 takes over. Both arrays are empty for a model that
## ships one mesh, and such a record renders exactly as it did before LOD
## existed -- that is the no-regression case, not an error.
@export var lod_asset_paths: PackedStringArray = PackedStringArray()
@export var lod_distances: PackedFloat32Array = PackedFloat32Array()


## Levels in the chain. A plain model is 1 (its own asset_path).
func lod_level_count() -> int:
	return 1 + lod_asset_paths.size()


func has_lod() -> bool:
	return not lod_asset_paths.is_empty()


## The asset for a level. Level 0 is the authored asset; an out-of-range
## level clamps to the LAST authored level -- the cheapest mesh -- never
## back to full detail, because drawing every triangle at 2 km is the cost
## this chain exists to avoid.
func lod_asset_for(level: int) -> String:
	if level <= 0 or lod_asset_paths.is_empty():
		return asset_path
	return lod_asset_paths[clampi(level - 1, 0, lod_asset_paths.size() - 1)]


## THE LOD selection law. Pure: a camera distance in, a level out. A record
## with no chain is always level 0.
func lod_for_distance(distance_m: float) -> int:
	if lod_asset_paths.is_empty() or lod_distances.is_empty():
		return 0
	var level := 0
	var pair_count: int = mini(lod_distances.size(), lod_asset_paths.size())
	while level < pair_count and distance_m >= lod_distances[level]:
		level += 1
	return level


## Retune the far end of the chain without editing this file. A designer
## edits the record; this exists so a test can prove the reader honours it.
func install_lod(asset_paths: PackedStringArray, distances: PackedFloat32Array) -> void:
	lod_asset_paths = asset_paths
	lod_distances = distances


## Named refusals. Empty means the record is installable, and this is the
## ONE validator -- DataService, the lint and a mount site read it instead
## of each re-deriving the rules. Every message names the field and the
## value, because "invalid model" is not a diagnosis.
func validate() -> PackedStringArray:
	var errs := PackedStringArray()
	if id.strip_edges().is_empty():
		errs.append("id is empty")
	if license.strip_edges().is_empty():
		errs.append("license is empty (provenance is mandatory, prd-models sec 8)")
	if scale <= 0.0:
		errs.append("scale must be > 0 (got %f)" % scale)
	if seat_width_m < 0.0:
		errs.append("seat_width_m must be >= 0 (got %f)" % seat_width_m)
	elif seat_width_m > 0.0 and (seat_width_m < 0.20 or seat_width_m > 1.20):
		errs.append("seat_width_m %f is outside a saddle (0.20 .. 1.20 m)" % seat_width_m)
	if asset_path.strip_edges().is_empty():
		errs.append("asset_path is empty")
	else:
		errs.append_array(_asset_errors(asset_path, "asset_path"))
	var prev := 0.0
	if lod_asset_paths.size() != lod_distances.size():
		errs.append("LOD chain is ragged: %d lod_asset_paths vs %d lod_distances (one distance per extra level)" % [lod_asset_paths.size(), lod_distances.size()])
	for i in lod_distances.size():
		var d: float = lod_distances[i]
		if d <= 0.0:
			errs.append("lod_distances[%d] must be > 0 (got %f)" % [i, d])
		elif i > 0 and d <= prev:
			errs.append("lod_distances must strictly ascend (lod_distances[%d] = %f <= %f)" % [i, d, prev])
		prev = d
	for i in lod_asset_paths.size():
		errs.append_array(_asset_errors(lod_asset_paths[i], "lod_asset_paths[%d]" % i))
	return errs


## A model asset lives under res://data/models/ and exists on disk. A path
## that points anywhere else is the "asset path in the wrong tree" drift the
## registry law refuses (prd-models sec 2.4), so it is a named error here.
func _asset_errors(path: String, label: String) -> PackedStringArray:
	var errs := PackedStringArray()
	if path.strip_edges().is_empty():
		errs.append("%s is empty" % label)
		return errs
	if not path.begins_with("res://data/models/"):
		errs.append("%s must live under res://data/models/ (got %s)" % [label, path])
	elif not ResourceLoader.exists(path):
		errs.append("%s does not exist: %s" % [label, path])
	return errs
