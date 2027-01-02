## GliderVisual - the ONE door that puts a glider's authored model OVER a body.
##
## A glider is a sewn wing (MountData kind GLIDER), not a ridden mount: the
## body hangs from its grip bar, so the model rides ABOVE the shoulders
## instead of under the soles. Everything else is MountVisual's law:
## MountData.model_path names the glider's ModelData record (a res:// path
## whose basename is the registry id), the record names the one GLB, and this
## node resolves both through DataService -- a GLB path is never loaded behind
## the registry's back.
##
## The record authors `attachment_points.grip` (metres above the model's base,
## where the hands hold). That ONE number places the wing: the body lifts the
## model so the grip lands at `GRIP_ABOVE_FEET_M`, and the skin therefore sits
## a fixed distance over the head by construction -- the same shape the saddle
## law has on a mount, pointed the other way.
##
## A glider with no model (model_path "") draws NOTHING and keeps the body
## exactly as it glided before models existed.
extends Node3D
class_name GliderVisual

## Where the grip bar rides, in metres above the body's feet. A hang-glider
## bar is held with the arms UP, so the bar rides at the crown of a 1.70 m
## body and the rails climb from it; the skin then clears the skull.
const GRIP_ABOVE_FEET_M: float = 1.70

## The attachment point a glider authors its grip at (labs/prd-models.md sec 6:
## a model pivots its wearer at a named socket).
const GRIP_POINT: String = "grip"

## The wing lift used when a record authors no grip point: the shipped models
## all pivot at the grip bar (base = the bar), so the bar IS the base and the
## skin rides its authored height above it.
const DEFAULT_GRIP_M: float = 0.0

var glider_id: String = ""
var model = null  # ModelData (null: nothing resolved)
var _mesh: Node3D = null


## The registry id a glider's model_path names: the basename without .glb, or
## the value itself when it is already an id. "" when the glider has no model.
static func model_id_for(glider) -> String:
	if glider == null:
		return ""
	var path := ""
	if "model_path" in glider:
		path = str(glider.get("model_path"))
	if path.is_empty():
		return ""
	if not path.begins_with("res://"):
		return path
	return path.get_file().get_basename()


## The ModelData record a glider names, resolved through DataService.
static func model_for(glider, ds = null):
	var id := model_id_for(glider)
	if id.is_empty():
		return null
	var service = ds if ds != null else data_service()
	if service == null or not service.has_method("get_model"):
		return null
	return service.get_model(id)


## The grip a record authors, in metres above the model's base.
static func grip_height_of(record) -> float:
	if record == null or not ("attachment_points" in record):
		return DEFAULT_GRIP_M
	var points = record.get("attachment_points")
	if not (points is Dictionary):
		return DEFAULT_GRIP_M
	var grip = points.get(GRIP_POINT)
	if grip == null:
		return DEFAULT_GRIP_M
	if grip is Vector3:
		return maxf(float(grip.y), 0.0)
	if grip is float or grip is int:
		return maxf(float(grip), 0.0)
	return DEFAULT_GRIP_M


## The SceneTree's DataService, resolved by name so a --script test (no
## autoloads) and a live boot take the same path.
static func data_service():
	var loop := Engine.get_main_loop()
	if loop is SceneTree and loop.root != null:
		return loop.root.get_node_or_null("DataService")
	return null


## Wear a glider's authored model. Idempotent: re-wearing the same glider is a
## no-op, and a glider that authors no model clears whatever was worn.
func wear(glider, ds = null) -> bool:
	var id := model_id_for(glider)
	if id == glider_id and _mesh != null:
		return true
	clear()
	glider_id = id
	if id.is_empty():
		return false
	var record = model_for(glider, ds)
	if record == null:
		return false
	var path := str(record.get("asset_path"))
	if path.is_empty() or not ResourceLoader.exists(path):
		return false
	var packed := load(path) as PackedScene
	if packed == null:
		return false
	var node := packed.instantiate()
	if node == null:
		return false
	_mesh = node as Node3D
	if _mesh == null:
		node.queue_free()
		return false
	model = record
	add_child(_mesh)
	var s := float(record.get("scale"))
	if s > 0.0 and not is_equal_approx(s, 1.0):
		_mesh.scale = Vector3(s, s, s)
	return true


## Stow the wing. The body keeps gliding on the state machine's own numbers;
## only the drawn mesh goes away.
func clear() -> void:
	if _mesh != null and is_instance_valid(_mesh):
		_mesh.queue_free()
	_mesh = null
	model = null
	glider_id = ""


## True while a mesh is drawn.
func is_worn() -> bool:
	return _mesh != null and is_instance_valid(_mesh)


## The grip the worn record authors, in metres above the model's base.
func grip_height() -> float:
	return grip_height_of(model)


## The model's own origin, in metres above the body's feet: the grip rides at
## the shoulder line, so the model's base is that line minus its authored grip.
## This is the STAGED law -- a body whose node origin IS its feet, which is what
## probe_glider_worn's stand-in is. A real body's origin is wherever its model
## was authored around: the hero's sits at the waist (feet -1.00, crown +0.675),
## so a worn wing is seated by seat_on_body, never by this constant.
func origin_lift() -> float:
	return maxf(GRIP_ABOVE_FEET_M - grip_height(), 0.0)


## The crown of the body this wing is worn by, in the BODY's own frame. A body
## that carries a model knows where its head is; the constant above only knows
## where a 1.70 m stand-in's head is. Measured, not assumed: applying the
## constant to the hero left the wing floating 1.65 m over its head.
##
## Only the BODY's model counts. A hero also carries meshes that are not its
## body (SkySigns sits ~2.2 km up the node tree), so a union over every mesh
## under the body measured the sky and put the wing out of frame entirely.
static func body_top_of(body: Node3D, model_root: Node = null) -> float:
	var root_node: Node = model_root
	if root_node == null:
		root_node = body.get_node_or_null("ModelRoot")
	if root_node == null:
		root_node = body
	var box := AABB()
	var first := true
	for m in root_node.find_children("*", "MeshInstance3D", true, false):
		var mi := m as MeshInstance3D
		if mi.mesh == null or _under_worn_wing(mi, body):
			continue
		# Composed by hand, in the BODY's frame: a node added this frame has no
		# propagated global transform yet, so reading global_transform here would
		# measure a model mounted a moment ago as if it sat at the body's origin.
		var here: AABB = _in_body_frame(mi, body) * mi.get_aabb()
		if first:
			box = here
			first = false
		else:
			box = box.merge(here)
	if first:
		return GRIP_ABOVE_FEET_M
	return box.end.y


## True when `node` sits under a worn wing (this visual, or a sibling one): the
## wing must never be measured as part of the body it is being seated on.
static func _under_worn_wing(node: Node, body: Node) -> bool:
	var cur: Node = node
	while cur != null and cur != body:
		if cur.name == "GliderVisual":
			return true
		cur = cur.get_parent()
	return false


## Seat this wing on the body that wears it: the grip bar lands on that body's
## own crown, so the skin rides a fixed distance over its head.
func seat_on_body(body: Node3D, model_root: Node = null) -> void:
	var crown := body_top_of(body, model_root) if body != null else GRIP_ABOVE_FEET_M
	position = Vector3(0.0, maxf(crown - grip_height(), 0.0), 0.0)


## A node's transform relative to `root_node`, walked up the parent chain.
static func _in_body_frame(node: Node, root_node: Node) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var cur: Node = node
	while cur != null and cur != root_node:
		if cur is Node3D:
			xf = (cur as Node3D).transform * xf
		cur = cur.get_parent()
	return xf
