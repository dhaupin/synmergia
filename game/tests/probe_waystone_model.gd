extends SceneTree

## Probe: the waystone prop .glb (built with sculta 0.4.7) loads as a real
## static multi-part mesh and waystone.tres resolves through DataService.
##
## Asserts:
##   - res://data/models/props/waystone.glb loads and instantiates
##   - all seven named parts (plinth, step, shaft, crown, finial, rune_ring,
##     rune_bar) are MeshInstance3D nodes with a mesh, surface(s) and an
##     assigned material; the three PBR materials survive the GLB import
##   - combined bounds: base sits at y ~ 0, height ~ 2.66 m, footprint ~ 0.98 m
##   - static: no Skeleton3D, no AnimationPlayer
##   - DataService.get_model("waystone") is a PROP record pointing at the GLB,
##     with source/generator/license provenance, and ModelData.validate() is
##     clean (the one validator).
## Exit 0 = all good.
##
## _initialize(), not _init(): the data-wiring section resolves the
## DataService autoload, which attaches after _init.

const GLB_PATH := "res://data/models/props/waystone.glb"
const PART_NAMES := ["plinth", "step", "shaft", "crown", "finial", "rune_ring", "rune_bar"]

var _passed: int = 0
var _failed: int = 0


func _ok(msg: String) -> void:
	_passed += 1
	print("  [OK] ", msg)


func _fail(msg: String) -> void:
	_failed += 1
	push_error("  [FAIL] " + msg)
	print("  [FAIL] ", msg)


func _initialize() -> void:
	var scene: PackedScene = load(GLB_PATH)
	if scene == null:
		_fail("waystone glb did not load: %s" % GLB_PATH)
		_finish()
		return
	var inst := scene.instantiate()
	inst.name = "waystone"
	root.add_child(inst)

	# Every part is a real mesh with surfaces and a material.
	var meshes: Array = []
	var mesh_names: Array = []
	_collect_meshes(inst, meshes, mesh_names)
	_ok("glb instantiated: %d MeshInstance3D node(s)" % meshes.size())
	var missing: Array = []
	for part in PART_NAMES:
		if not mesh_names.has(part):
			missing.append(part)
	if missing.is_empty():
		_ok("all 7 named parts present: %s" % ", ".join(PART_NAMES))
	else:
		_fail("missing part mesh(es): %s (found: %s)" % [", ".join(missing), ", ".join(mesh_names)])

	var bad_mesh: Array = []
	var mat_names: Dictionary = {}
	for mi in meshes:
		var m: MeshInstance3D = mi
		if m.mesh == null or m.mesh.get_surface_count() < 1:
			bad_mesh.append(str(m.name) + " (no surface)")
			continue
		for s in m.mesh.get_surface_count():
			var mat: Material = m.mesh.surface_get_material(s)
			if mat == null:
				bad_mesh.append("%s surface %d (no material)" % [str(m.name), s])
			else:
				mat_names[str(mat.resource_name)] = true
	if bad_mesh.is_empty():
		_ok("every mesh has surface(s) with an assigned material: %s" % ", ".join(mat_names.keys()))
	else:
		_fail("mesh/material problems: %s" % ", ".join(bad_mesh))
	for want_mat in ["waystone_stone", "waystone_dark", "waystone_rune"]:
		if mat_names.has(want_mat):
			_ok("material present: %s" % want_mat)
		else:
			_fail("material missing after import: %s (got %s)" % [want_mat, ", ".join(mat_names.keys())])

	# Combined bounds in the prop's own space (parts are child nodes).
	var bounds := _combined_bounds(inst, meshes)
	var size: Vector3 = bounds.size
	if size.x > 0.0 and size.y > 0.0 and size.z > 0.0:
		_ok("combined bounds: min=%s size=%s" % [str(bounds.position), str(size)])
	else:
		_fail("combined bounds have zero extent: %s" % str(size))
	if absf(bounds.position.y) <= 0.01:
		_ok("pivot at base: lowest point y = %.4f m" % bounds.position.y)
	else:
		_fail("base is not on y = 0 (min y = %.4f m)" % bounds.position.y)
	if absf(size.y - 2.66) <= 0.02:
		_ok("height = %.3f m (expected 2.66 m)" % size.y)
	else:
		_fail("height = %.3f m, expected 2.66 m" % size.y)
	if absf(size.x - 0.98) <= 0.02 and absf(size.z - 0.98) <= 0.02:
		_ok("footprint = %.3f x %.3f m (expected 0.98 x 0.98 m)" % [size.x, size.z])
	else:
		_fail("footprint = %.3f x %.3f m, expected 0.98 x 0.98 m" % [size.x, size.z])

	# Static prop: no skeleton, no animation clips.
	if _find_type(inst, "Skeleton3D") == null:
		_ok("static mesh (no Skeleton3D)")
	else:
		_fail("waystone should not carry a skeleton")
	if _find_type(inst, "AnimationPlayer") == null:
		_ok("no AnimationPlayer")
	else:
		_fail("waystone should not carry an AnimationPlayer")

	# Registry: DataService resolves the record and its one validator is clean.
	var ds = root.get_node_or_null("DataService")
	if ds == null:
		_fail("no DataService")
		_finish()
		return
	if not ds._loaded:
		ds.load_all_data()
	var model = ds.get_model("waystone")
	if model == null:
		_fail("DataService.get_model(\"waystone\") returned null")
		_finish()
		return
	if model.asset_path == GLB_PATH:
		_ok("ModelData waystone -> %s" % model.asset_path)
	else:
		_fail("ModelData asset_path is %s, expected %s" % [model.asset_path, GLB_PATH])
	if model.kind == ModelData.Kind.PROP:
		_ok("ModelData kind = PROP")
	else:
		_fail("ModelData kind = %d, expected PROP (%d)" % [model.kind, ModelData.Kind.PROP])
	if not str(model.source_path).is_empty() and not str(model.generator).is_empty() and not str(model.license).is_empty():
		_ok("provenance: source=%s generator=%s license=%s" % [model.source_path, model.generator, model.license])
	else:
		_fail("provenance incomplete: source='%s' generator='%s' license='%s'" % [model.source_path, model.generator, model.license])
	var errs: PackedStringArray = model.validate()
	if errs.is_empty():
		_ok("ModelData.validate() clean")
	else:
		_fail("ModelData.validate(): %s" % "; ".join(errs))

	inst.free()
	_finish()


func _finish() -> void:
	print("--- WAYSTONE MODEL PROBE: %d passed, %d failed ---" % [_passed, _failed])
	if _failed == 0:
		print("--- WAYSTONE MODEL PROBE: ok=true ---")
	quit(0 if _failed == 0 else 1)


func _collect_meshes(n: Node, out: Array, names: Array) -> void:
	if n is MeshInstance3D and n.mesh != null:
		out.append(n)
		names.append(str(n.name))
	for c in n.get_children():
		_collect_meshes(c, out, names)


func _find_type(n: Node, type_name: String) -> Node:
	if n.is_class(type_name):
		return n
	for c in n.get_children():
		var hit := _find_type(c, type_name)
		if hit != null:
			return hit
	return null


## Combined AABB of every part mesh in the prop root's space (each part's
## mesh bounds transformed by its node transform relative to the root).
func _combined_bounds(root_node: Node3D, meshes: Array) -> AABB:
	var have := false
	var combined := AABB()
	for mi in meshes:
		var m: MeshInstance3D = mi
		if m.mesh == null:
			continue
		var rel: Transform3D = _relative_xform(m, root_node)
		var box: AABB = rel * m.mesh.get_aabb()
		if not have:
			combined = box
			have = true
		else:
			combined = combined.merge(box)
	return combined


func _relative_xform(n: Node3D, ancestor: Node3D) -> Transform3D:
	var t := Transform3D.IDENTITY
	var cur: Node = n
	while cur != null and cur != ancestor:
		if cur is Node3D:
			t = (cur as Node3D).transform * t
		cur = cur.get_parent()
	return t
