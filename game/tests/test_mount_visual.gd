extends SceneTree

## Gate: a mount's authored MODEL reaches the rider (art/models round 1).
##
## MountData.model_path existed with ZERO readers and no `models/mounts` family,
## so eleven mounts resolved, moved and cost stamina while rendering nothing
## under the rider. This gate pins the whole chain, not one link:
##   1. every mount record names a model, and that model resolves through the
##      registry to a record whose GLB exists on disk
##   2. the shipped mesh MEASURES as a mount: its base sits on the ground plane
##      (y = 0) and its saddle pad top is the seat the record authors
##   3. the seat law: the record's `attachment_points.seat_driver` is what MountVisual
##      reads, and a record with no seat keeps the catalog fallback
##   4. the DOOR: MountVisual wears the model, and a real body's saddle_lift()
##      is that seat (so the pad lands under the soles), then clears on dismount
##   5. the wiring is static-checked: the summon wears, the dismount clears, and
##      the lift the snap adds is the LIVE law, never the flat constant
##   6. the declaration keeps the field honest: relations.json declares
##      mounts.model_path as a required path edge into the models family
##
## No GPU: everything here is decoded geometry and numbers.

const MOUNT_DIR := "res://data/mounts"
const MODEL_DIR := "res://data/models/mounts"
const SEAT_TOLERANCE_M := 0.02
const BASE_TOLERANCE_M := 0.02

var _passed := 0
var _failed := 0
var _ds = null


func _initialize() -> void:
	_ds = root.get_node_or_null("DataService")
	if _ds == null:
		push_error("FAIL: no DataService autoload")
		quit(1)
		return
	if not _ds._loaded:
		_ds.load_all_data()

	_leg_data()
	_leg_mesh()
	_leg_seat_law()
	_leg_door()
	_leg_body()
	_leg_wiring()

	print("")
	print("== %d passed, %d failed" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


func _ok(msg: String) -> void:
	_passed += 1
	print("   PASS  %s" % msg)


func _bad(msg: String) -> void:
	_failed += 1
	push_error("   FAIL  %s" % msg)
	print("   FAIL  %s" % msg)


func _check(cond: bool, msg: String) -> void:
	if cond:
		_ok(msg)
	else:
		_bad(msg)


## Every mount record, read off disk so a record the registry forgot still
## shows up as a failure rather than a silent skip.
func _mount_ids() -> Array:
	var out := []
	var dir := DirAccess.open(MOUNT_DIR)
	if dir == null:
		return out
	for f in dir.get_files():
		if f.ends_with(".tres"):
			out.append(f.get_basename())
	out.sort()
	return out


# --- 1. data ---------------------------------------------------------------
func _leg_data() -> void:
	print("-- 1. every mount names a model that resolves")
	var ids := _mount_ids()
	_check(ids.size() == 11, "the mount catalog holds 11 records (got %d)" % ids.size())
	var missing := []
	var unresolved := []
	var no_asset := []
	var no_record := []
	for id in ids:
		var mount = load("%s/%s.tres" % [MOUNT_DIR, id])
		if mount == null:
			no_record.append(id)
			continue
		var path := str(mount.model_path)
		if path.is_empty():
			missing.append(id)
			continue
		var model = _ds.get_model(str(mount.model_path).get_file().get_basename())
		if model == null:
			unresolved.append("%s -> %s" % [id, path])
			continue
		if not FileAccess.file_exists(str(model.asset_path)):
			no_asset.append("%s -> %s" % [id, str(model.asset_path)])
	_check(no_record.is_empty(), "every mount record loads %s" % str(no_record))
	_check(missing.is_empty(), "every mount authors model_path %s" % str(missing))
	_check(unresolved.is_empty(), "every model_path resolves to a ModelData %s" % str(unresolved))
	_check(no_asset.is_empty(), "every mount GLB exists on disk %s" % str(no_asset))


# --- 2. mesh ---------------------------------------------------------------
func _leg_mesh() -> void:
	print("-- 2. the shipped mesh measures as a mount")
	var ids := _mount_ids()
	var not_scene := []
	var no_mesh := []
	var bad_base := []
	var no_pad := []
	var bad_pad := []
	for id in ids:
		var mount = load("%s/%s.tres" % [MOUNT_DIR, id])
		var model = _ds.get_model(str(mount.model_path).get_file().get_basename())
		var packed = load(str(model.asset_path))
		if not (packed is PackedScene):
			not_scene.append(id)
			continue
		var inst = (packed as PackedScene).instantiate()
		var meshes := _mesh_instances(inst)
		if meshes.is_empty():
			no_mesh.append(id)
		var base_y := _lowest_y(inst, meshes)
		if absf(base_y) > BASE_TOLERANCE_M:
			bad_base.append("%s base y %.3f" % [id, base_y])
		var pad = _find_node(inst, "seat")
		if pad == null:
			no_pad.append(id)
		else:
			var pad_top := _highest_y(inst, [pad])
			var seat := MountVisual.seat_height_of(model)
			if absf(pad_top - seat) > SEAT_TOLERANCE_M:
				bad_pad.append("%s pad %.3f vs record %.3f" % [id, pad_top, seat])
		inst.queue_free()
	_check(not_scene.is_empty(), "every mount asset is a PackedScene %s" % str(not_scene))
	_check(no_mesh.is_empty(), "every mount mesh carries geometry %s" % str(no_mesh))
	_check(bad_base.is_empty(), "every mount's base sits on the ground plane (y = 0) %s" % str(bad_base))
	_check(no_pad.is_empty(), "every mount names its saddle pad node 'seat' %s" % str(no_pad))
	_check(bad_pad.is_empty(), "the mesh's pad top IS the seat the record authors %s" % str(bad_pad))


# --- 3. the seat law -------------------------------------------------------
func _leg_seat_law() -> void:
	print("-- 3. the seat law")
	var runner = _ds.get_mount("mount_plains_runner")
	var model = _ds.get_model(str(runner.model_path).get_file().get_basename())
	_check(absf(MountVisual.seat_height_of(model) - 1.35) < 0.001,
			"the record's seat reads 1.35 m (got %.3f)" % MountVisual.seat_height_of(model))
	var bare = load("res://core/schemas/model_data.gd").new()
	bare.id = "no_seat_probe"
	_check(absf(MountVisual.seat_height_of(bare) - MountVisual.DEFAULT_SEAT_M) < 0.001,
			"a record with no seat falls back to the catalog default (%.2f m)" % MountVisual.DEFAULT_SEAT_M)
	var half = load("res://core/schemas/model_data.gd").new()
	half.attachment_points = {"grip": Vector3(0, 0.5, 0)}
	_check(absf(MountVisual.seat_height_of(half) - MountVisual.DEFAULT_SEAT_M) < 0.001,
			"a seat-less attachment table is not a seat (negative control)")


# --- 4. the door -----------------------------------------------------------
func _leg_door() -> void:
	print("-- 4. MountVisual wears the model")
	var runner = _ds.get_mount("mount_plains_runner")
	var visual = MountVisual.new()
	_check(not visual.is_wearing(), "a fresh visual wears nothing")
	_check(visual.wear(runner), "wear() draws the runner's model")
	_check(visual.is_wearing(), "is_wearing() reports the model")
	_check(visual.get_child_count() == 1, "exactly one model node is added (got %d)" % visual.get_child_count())
	_check(absf(visual.seat_height() - 1.35) < 0.001, "the worn visual reports the record's seat")
	visual.clear()
	_check(not visual.is_wearing(), "clear() drops the model")
	var empty = load("res://data/mounts/mount_plains_runner.tres").duplicate()
	empty.model_path = ""
	var blank = MountVisual.new()
	_check(not blank.wear(empty), "a mount with no model wears nothing (negative control)")
	_check(absf(blank.seat_height() - MountVisual.DEFAULT_SEAT_M) < 0.001,
			"an unmodelled mount keeps the fallback seat")
	visual.free()
	blank.free()


# --- 5. the body -----------------------------------------------------------
func _leg_body() -> void:
	print("-- 5. a real body rides at the mount's seat")
	var PlayerScript = load("res://entities/globe_player.gd")
	var body = PlayerScript.new()
	body.entity_id = "mount_gate_body"
	var runner = _ds.get_mount("mount_plains_runner")
	body._mount_profile = load("res://data/movement_profiles/movement_quadruped.tres")
	body.mounted_mount_id = "mount_plains_runner"
	body._wear_mount(runner)
	_check(body.mount_visual != null and body.mount_visual.is_wearing(),
			"the summon puts the mount's model on the body")
	_check(absf(body.saddle_lift() - 1.35) < 0.001,
			"the body's saddle lift IS the mount's seat (got %.3f)" % body.saddle_lift())
	var want_y: float = -(body.SKIN + 1.35)
	_check(absf(body.mount_visual.position.y - want_y) < 0.001,
			"the model's base rides at the body's ground point (y %.3f, want %.3f)" % [body.mount_visual.position.y, want_y])
	body._on_mount_dismounted("mount_gate_body", "mount_plains_runner")
	_check(not body.is_mounted(), "the dismount hands back the humanoid laws")
	_check(not body.mount_visual.is_wearing(), "the dismount drops the model")
	_check(absf(body.saddle_lift() - 0.0) < 0.001, "an unmounted body has no saddle lift")

	var old = load("res://data/mounts/mount_plains_runner.tres").duplicate()
	old.model_path = ""
	body._mount_profile = load("res://data/movement_profiles/movement_quadruped.tres")
	body.mounted_mount_id = "mount_unmodelled_probe"
	body._wear_mount(old)
	_check(not body.mount_visual.is_wearing(), "an unmodelled mount draws nothing")
	_check(absf(body.saddle_lift() - body.SADDLE_LIFT) < 0.001,
			"an unmodelled mount keeps the flat %.2f m lift (the pre-model law)" % body.SADDLE_LIFT)
	body.free()


# --- 6. the wiring ---------------------------------------------------------
func _leg_wiring() -> void:
	print("-- 6. the wiring, statically")
	var src := FileAccess.get_file_as_string("res://entities/globe_player.gd")
	_check(src.contains("_wear_mount(mount)"), "the summon wears the mount")
	_check(src.contains("_clear_mount()"), "the dismount clears it")
	_check(src.contains("lift += saddle_lift()"), "the snap adds the LIVE seat, not the constant")
	_check(not src.contains("lift += SADDLE_LIFT"), "no snap path still adds the flat constant")
	_check(src.contains("mount_visual.seat_height()"), "the lift reads the worn model's seat")
	var decl := FileAccess.get_file_as_string("res://data/relations.json")
	var edge := '"family": "mounts"'
	_check(decl.contains(edge) and decl.contains("res://data/models/mounts/<model>.glb"),
			"relations.json declares the mounts model_path path edge")
	_check(decl.contains('"field": "model_path"'), "the edge names the field it reads")


# --- helpers ---------------------------------------------------------------
func _mesh_instances(node: Node) -> Array:
	var out := []
	var stack: Array = [node]
	while not stack.is_empty():
		var n = stack.pop_back()
		if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
			out.append(n)
		for c in n.get_children():
			stack.append(c)
	return out


func _find_node(node: Node, wanted: String) -> Node:
	var stack: Array = [node]
	while not stack.is_empty():
		var n = stack.pop_back()
		if str(n.name).to_lower() == wanted:
			return n
		for c in n.get_children():
			stack.append(c)
	return null


## Lowest / highest mesh point in the instance's own space (the instance is in
## the tree, so its global transform is the frame the numbers are read in).
func _lowest_y(inst: Node3D, meshes: Array) -> float:
	var lowest := INF
	for mi in meshes:
		var ab: AABB = (mi as MeshInstance3D).get_aabb()
		var xform: Transform3D = _rel_transform(inst, mi)
		for xi in [ab.position.x, ab.end.x]:
			for yi in [ab.position.y, ab.end.y]:
				for zi in [ab.position.z, ab.end.z]:
					lowest = minf(lowest, (xform * Vector3(xi, yi, zi)).y)
	return lowest if lowest != INF else 0.0


func _highest_y(inst: Node3D, nodes: Array) -> float:
	var highest := -INF
	for node in nodes:
		var mi := node as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		var ab: AABB = mi.get_aabb()
		var xform: Transform3D = _rel_transform(inst, mi)
		for xi in [ab.position.x, ab.end.x]:
			for yi in [ab.position.y, ab.end.y]:
				for zi in [ab.position.z, ab.end.z]:
					highest = maxf(highest, (xform * Vector3(xi, yi, zi)).y)
	return highest if highest != -INF else 0.0


## The transform from `ancestor` down to `node`, walked by hand: an instance
## that is not in the tree has no global transform yet, and the numbers this
## gate reads must not depend on a frame having passed.
func _rel_transform(ancestor: Node, node: Node) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var n := node
	while n != null and n != ancestor:
		if n is Node3D:
			xf = (n as Node3D).transform * xf
		n = n.get_parent()
	return xf
