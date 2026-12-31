## MountVisual - the ONE door that puts a mount's authored model under a rider.
##
## MountData.model_path names the mount's ModelData record (the props' spelling:
## a res:// path whose basename is the registry id). This node resolves it
## through DataService, instances the GLB, and reports the SEAT the record
## authors (`attachment_points.seat_driver`, metres above the model's base).
##
## The seat is the ONE number that places the rider: GlobeWorldPlayer lifts the
## body by `saddle_lift()`, so the saddle pad lands under the rider's soles by
## construction. A mount with no model (or a record with no seat point) keeps
## DEFAULT_SEAT_M - the flat 0.4 m lift every mount had before models existed,
## so an unmodelled mount behaves exactly as it did.
##
## Every mount model pivots at its base with +Y up and the head at -Z (the
## export convention in labs/prd-models.md), so the instanced mesh needs no
## extra yaw or lift of its own: the node sits at the body's ground point.
extends Node3D
class_name MountVisual

## The seat used when a mount authors no model, or a record authors no seat.
const DEFAULT_SEAT_M: float = 0.4

## The saddle width used when a mount authors no model, or a record authors
## no width: the width the shipped `ride_sit` pose was authored for (its own
## knee span, measured by test_ride_seat), so an unmodelled mount reads exactly
## as it did before widths existed.
const DEFAULT_SEAT_WIDTH_M: float = 0.44

## The attachment point a mount authors its rider socket at (labs/prd-models.md
## sec 6: a model pivots riders at seat_driver).
const SEAT_POINT: String = "seat_driver"

var mount_id: String = ""
var model = null  # ModelData (null: nothing resolved)
var _mesh: Node3D = null


## The registry id a mount's model_path names: the basename without .glb, or
## the value itself when it is already an id. "" when the mount has no model.
static func model_id_for(mount) -> String:
	if mount == null:
		return ""
	var path := ""
	if "model_path" in mount:
		path = str(mount.get("model_path"))
	if path.is_empty():
		return ""
	if not path.begins_with("res://"):
		return path
	return path.get_file().get_basename()


## The ModelData record a mount names, resolved through DataService (the
## registry is the reader; a GLB path is never loaded behind its back).
static func model_for(mount, ds = null):
	var id := model_id_for(mount)
	if id.is_empty():
		return null
	var service = ds if ds != null else data_service()
	if service == null or not service.has_method("get_model"):
		return null
	return service.get_model(id)


## The seat a record authors, in metres above the model's base.
static func seat_height_of(record) -> float:
	if record == null or not ("attachment_points" in record):
		return DEFAULT_SEAT_M
	var points = record.get("attachment_points")
	if not (points is Dictionary):
		return DEFAULT_SEAT_M
	var seat = points.get(SEAT_POINT)
	if seat == null:
		return DEFAULT_SEAT_M
	if seat is Vector3:
		return maxf(float(seat.y), 0.0)
	if seat is float or seat is int:
		return maxf(float(seat), 0.0)
	return DEFAULT_SEAT_M


## The saddle width a record authors, in metres across the barrel. A record
## with no width (0.0) answers DEFAULT_SEAT_WIDTH_M -- never 0, which would
## pinch the rider's knees together.
static func seat_width_of(record) -> float:
	if record == null or not ("seat_width_m" in record):
		return DEFAULT_SEAT_WIDTH_M
	var w := float(record.get("seat_width_m"))
	return w if w > 0.0 else DEFAULT_SEAT_WIDTH_M


## The SceneTree's DataService, resolved by name so a --script test (no
## autoloads) and a live boot take the same path.
static func data_service():
	var loop := Engine.get_main_loop()
	if not (loop is SceneTree):
		return null
	return (loop as SceneTree).root.get_node_or_null("DataService")


## True when a model was drawn for this mount.
func is_wearing() -> bool:
	return _mesh != null


## The seat height this mount rides at: the record's authored seat when it
## resolves, DEFAULT_SEAT_M otherwise.
func seat_height() -> float:
	return seat_height_of(model)


## The saddle width this mount's rider must straddle.
func seat_width() -> float:
	return seat_width_of(model)


## Put the mount's model on this node. Returns true when a mesh was drawn;
## false (with nothing added) for a mount that authors no model.
func wear(mount) -> bool:
	clear()
	if mount == null:
		return false
	mount_id = str(mount.get("id"))
	model = model_for(mount)
	if model == null:
		return false
	var asset := str(model.get("asset_path"))
	if asset.is_empty():
		return false
	var packed = load(asset)
	if not (packed is PackedScene):
		return false
	var root = (packed as PackedScene).instantiate()
	if not (root is Node3D):
		if root != null:
			root.free()
		return false
	var node := root as Node3D
	node.scale = Vector3.ONE * float(model.get("scale"))
	_mesh = node
	add_child(node)
	return true


## Drop the model (dismount, or before a different mount is worn).
func clear() -> void:
	if _mesh != null and is_instance_valid(_mesh):
		_mesh.queue_free()
	_mesh = null
	model = null
	mount_id = ""
