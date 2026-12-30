## MarkerBody -- the ONE mount law for a marker's BODY.
##
## A marker (ancient door, moon gate, concord stone) used to build its own
## BoxMesh in `_build_visuals()`. That drew fine and broke the registry law
## (labs/prd-models.md 2.2): no ModelData record named the body, so a designer
## could not retune it, and no consumer could resolve it through DataService.
##
## The body now resolves exactly like an actor's: `model_id` -> DataService ->
## `asset_path` -> the mesh. `MarkerMaterial` stays the ONE material law: the
## mounted surface takes the marker body material as its override, so a new
## gate still cannot ship a metal slab with no night read.
##
## A missing record is a NAMED refusal, not a crash and not a silent box: the
## marker keeps a clearly named fallback body so the world still blocks.
extends RefCounted
class_name MarkerBody

const MarkerMaterial = preload("res://core/world/marker_material.gd")
const BodyFinish = preload("res://core/world/body_finish.gd")

## Every marker model lives in the registry tree (prd-models 2.4).
const MODEL_ROOT := "res://data/models/"
## Meta key that carries the mounted LOD chain (#196) on the marker node.
const LOD_META := "marker_body_lod"


## Resolve a marker's record through the live DataService. A bare identifier
## is not used on purpose: a `--script` run has no autoloads, and this returns
## null instead of failing to parse.
static func resolve_model(model_id: String) -> ModelData:
	if model_id.strip_edges().is_empty():
		return null
	var loop := Engine.get_main_loop()
	if loop is SceneTree:
		var ds: Node = (loop as SceneTree).root.get_node_or_null("DataService")
		if ds != null and ds.has_method("get_model"):
			return ds.get_model(model_id)
	return null


## Mount a marker body under `parent` and return
## {mesh: MeshInstance3D, material: StandardMaterial3D, source: String,
##  model_id: String, refusal: String}.
##
## `look` carries what only the marker knows (its authored albedo, its fallback
## box size and its seat); everything else comes from the record.
##   albedo: Color, roughness: float, metallic: float,
##   size: Vector3 (fallback box only), seat: Vector3, node_name: String.
static func mount(parent: Node3D, model_id: String, look: Dictionary) -> Dictionary:
	var albedo: Color = look.get("albedo", Color(0.3, 0.3, 0.34, 1))
	var roughness: float = float(look.get("roughness", 0.85))
	var metallic: float = float(look.get("metallic", 0.0))
	var size: Vector3 = look.get("size", Vector3.ONE)
	var seat: Vector3 = look.get("seat", Vector3.ZERO)
	var mat: StandardMaterial3D = MarkerMaterial.build(albedo, roughness, metallic)
	var out := {
		"mesh": null,
		"material": mat,
		"source": "fallback",
		"model_id": model_id,
		"refusal": "",
	}
	var model: ModelData = resolve_model(model_id)
	if model == null:
		out["refusal"] = "model_id '%s' resolves no ModelData record" % model_id
	elif not model.asset_path.begins_with(MODEL_ROOT):
		out["refusal"] = "model '%s' asset_path must live under %s (got %s)" % [model.id, MODEL_ROOT, model.asset_path]
	elif not ResourceLoader.exists(model.asset_path):
		out["refusal"] = "model '%s' asset is missing: %s" % [model.id, model.asset_path]
	elif not (load(model.asset_path) is PackedScene):
		out["refusal"] = "model '%s' asset is not a PackedScene: %s" % [model.id, model.asset_path]
	if not str(out["refusal"]).is_empty():
		out["mesh"] = _fallback(parent, size, seat, mat)
		return out

	var packed: PackedScene = load(model.asset_path)
	var inst: Node = packed.instantiate()
	if inst == null:
		out["refusal"] = "model '%s' asset would not instantiate: %s" % [model.id, model.asset_path]
		out["mesh"] = _fallback(parent, size, seat, mat)
		return out
	var root_node := Node3D.new()
	root_node.name = "ModelRoot"
	parent.add_child(root_node)
	inst.name = model.id
	root_node.add_child(inst)
	root_node.scale = Vector3.ONE * maxf(model.scale, 0.001)
	var mesh: MeshInstance3D = _first_mesh(inst)
	if mesh == null:
		out["refusal"] = "model '%s' asset carries no MeshInstance3D: %s" % [model.id, model.asset_path]
		root_node.queue_free()
		out["mesh"] = _fallback(parent, size, seat, mat)
		return out
	# The marker's body material REPLACES whatever the asset carried: one
	# floor for every marker, whichever mesh arrives.
	mesh.material_override = mat
	mesh.position = seat
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	# THE CAMERA-FRAME FILL (round 90): a marker stands in the world like a
	# character and is read from the camera side, so its body rides the same
	# body light layer the hero and NPCs use. The sun still lights it (its
	# cull mask covers every layer); the shadowless camera fill lifts the
	# camera-facing side out of the ambient-only navy it used to sit in.
	mesh.layers = BodyFinish.BODY_LAYER
	out["mesh"] = mesh
	out["source"] = "model"
	_mount_lod(parent, model, mat, seat)
	return out


## LOD chain (#196): a record that names variants (`lod_asset_paths` /
## `lod_distances`) mounts them HIDDEN beside the base body, one
## `ModelRootLOD<n>` root each, with the same marker material, seat, layers
## and scale. `apply_lod(host)` flips visibility by the record's distance law.
## The base body stays the marker's first mesh; a record with no chain mounts
## nothing and reads exactly as before.
static func _mount_lod(parent: Node3D, model: ModelData, mat: StandardMaterial3D, seat: Vector3) -> void:
	if model == null or not model.has_lod():
		return
	var roots: Dictionary = {}
	for level in range(1, model.lod_level_count()):
		var path: String = model.lod_asset_for(level)
		if not ResourceLoader.exists(path):
			push_warning("MarkerBody: LOD %d asset missing for %s: %s" % [level, model.id, path])
			continue
		var packed: PackedScene = load(path) as PackedScene
		if packed == null:
			push_warning("MarkerBody: LOD %d failed to load for %s: %s" % [level, model.id, path])
			continue
		var root_node := Node3D.new()
		root_node.name = "ModelRootLOD%d" % level
		parent.add_child(root_node)
		var inst: Node = packed.instantiate()
		if inst == null:
			root_node.queue_free()
			continue
		inst.name = "%s_lod%d" % [model.id, level]
		root_node.add_child(inst)
		root_node.scale = Vector3.ONE * maxf(model.scale, 0.001)
		var lod_mesh: MeshInstance3D = _first_mesh(inst)
		if lod_mesh == null:
			root_node.queue_free()
			continue
		lod_mesh.material_override = mat
		lod_mesh.position = seat
		lod_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		lod_mesh.layers = BodyFinish.BODY_LAYER
		root_node.visible = false
		roots[level] = root_node
	if roots.is_empty():
		return
	parent.set_meta(LOD_META, {"model": model, "roots": roots, "level": 0})


## Show the level the camera distance earns (ModelData.lod_for_distance).
## Returns the level now shown; a host with no chain stays 0.
static func apply_lod(host: Node3D) -> int:
	if host == null or not host.has_meta(LOD_META):
		return 0
	var state: Dictionary = host.get_meta(LOD_META)
	var want: int = int(state["level"])
	if host.is_inside_tree():
		var cam: Camera3D = host.get_viewport().get_camera_3d()
		if cam != null:
			var model: ModelData = state["model"]
			var roots: Dictionary = state["roots"]
			want = model.lod_for_distance(host.global_position.distance_to(cam.global_position))
			# A level whose asset did not mount falls back to the nearest one
			# that did, so a missing variant never leaves full detail at 2 km.
			while want > 0 and not roots.has(want):
				want -= 1
	if want == int(state["level"]):
		return want
	state["level"] = want
	host.set_meta(LOD_META, state)
	var base: Node = host.get_node_or_null("ModelRoot")
	if base is Node3D:
		(base as Node3D).visible = want == 0
	var roots2: Dictionary = state["roots"]
	for key in roots2.keys():
		var root: Node = roots2[key]
		if root is Node3D:
			(root as Node3D).visible = int(key) == want
	return want


## The level the marker currently shows (0 = full detail). A host with no
## chain answers 0.
static func current_lod_level(host: Node3D) -> int:
	if host == null or not host.has_meta(LOD_META):
		return 0
	return int((host.get_meta(LOD_META) as Dictionary).get("level", 0))


## The fallback body: a named box at the authored size, so a marker with no
## record still blocks and still reads. It is NOT called "placeholder" on
## purpose -- the world's model-hide pass hides nodes by that name, and this
## body is the marker's real body until a record lands.
static func _fallback(parent: Node3D, size: Vector3, seat: Vector3, mat: StandardMaterial3D) -> MeshInstance3D:
	var box := BoxMesh.new()
	box.size = size
	var mesh := MeshInstance3D.new()
	mesh.name = "MarkerFallback"
	mesh.mesh = box
	mesh.material_override = mat
	mesh.position = seat
	mesh.layers = BodyFinish.BODY_LAYER
	parent.add_child(mesh)
	return mesh


static func _first_mesh(node: Node) -> MeshInstance3D:
	if node is MeshInstance3D:
		return node as MeshInstance3D
	for child in node.get_children():
		var found: MeshInstance3D = _first_mesh(child)
		if found != null:
			return found
	return null
