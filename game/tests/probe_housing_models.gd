## probe_housing_models.gd -- authored housing models receipt (T101).
##
## The three house tiers carry authored sculta models in HouseData.model_path
## and the eleven furnishing props carry sculta models in their ModelData
## records; HousingService mounts them folded per material
## (DressMerge.merge_imported). This probe holds those laws:
##   A. Each tier: HouseData.model_path resolves to a PROP ModelData record
##      whose GLB loads, is static (no Skeleton3D/AnimationPlayer), sits on
##      y = 0 and covers the record's footprint.
##   B. The built house node mounts the model folded: one mesh per material,
##      merged_from sums to the source part count, and the collision stays
##      procedural: the doorway is OPEN at chest height, the front wall beside
##      it is SOLID, and both roof slabs exist.
##   C. Each functional station: the placed node mounts its furnishing model
##      folded, its collider box matches the folded mesh AABB, and the old
##      1x1x1 placeholder box is kept only when no model resolves.
##   D. The whole furnishing wave (11 props) folds to one mesh per material.
##
## Run: godot --headless --path game --script res://tests/probe_housing_models.gd
## Exit 0 = all legs pass.
extends SceneTree

const DressMerge = preload("res://core/world/dress_merge.gd")

const TIERS := ["house_claim", "house_cottage", "house_hall"]
const STATIONS := [
	{"id": "furn_anvil_iron", "fn": "blacksmith"},
	{"id": "furn_forge_coal", "fn": "crafting_forge"},
	{"id": "furn_workbench_oak", "fn": "crafting_workbench"},
	{"id": "furn_cauldron_brew", "fn": "crafting_alchemy"},
]
const FURNISHINGS := [
	"furn_anvil_iron", "furn_bookshelf", "furn_cauldron_brew", "furn_coat_rack",
	"furn_fireplace_stone", "furn_forge_coal", "furn_lantern_post",
	"furn_plank_bed", "furn_potted_megaseed", "furn_wooden_chair",
	"furn_workbench_oak",
]

var _passed: int = 0
var _failed: int = 0


func _check(label: String, cond: bool) -> void:
	if cond:
		_passed += 1
		print("  PASS ", label)
	else:
		_failed += 1
		print("  FAIL ", label)


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	await process_frame
	await process_frame
	var ds = root.get_node_or_null("DataService")
	var svc = root.get_node_or_null("HousingService")
	_check("autoloads present (DataService/HousingService)", ds != null and svc != null)
	if ds == null or svc == null:
		_finish()
		return
	if not ds._loaded:
		ds.load_all_data()

	# ---- A + B: the three tiers ---------------------------------------
	for tier in TIERS:
		var hdata = ds.get_house(tier)
		var model = ds.get_model(tier)
		_check("%s: HouseData + ModelData resolve" % tier, hdata != null and model != null)
		if hdata == null or model == null:
			continue
		var glb_path: String = "res://data/models/props/%s.glb" % tier
		_check("%s: HouseData.model_path names the prop GLB" % tier,
			str(hdata.model_path) == glb_path)
		_check("%s: ModelData is a PROP pointing at the same GLB" % tier,
			model.kind == ModelData.Kind.PROP and str(model.asset_path) == glb_path
			and ResourceLoader.exists(glb_path))
		_check("%s: ModelData.validate() clean" % tier, model.validate().is_empty())
		var src_path: String = str(model.source_path)
		var src_full: String = ProjectSettings.globalize_path("res://").path_join("../").path_join(src_path).simplify_path()
		_check("%s: provenance source/generator/license present" % tier,
			not src_path.is_empty() and not str(model.generator).is_empty()
			and not str(model.license).is_empty() and FileAccess.file_exists(src_full))

		var scene := load(glb_path) as PackedScene
		_check("%s: GLB loads as PackedScene" % tier, scene != null)
		if scene == null:
			continue
		var raw := scene.instantiate() as Node3D
		root.add_child(raw)
		var raw_meshes: Array = []
		_collect_meshes(raw, raw_meshes)
		var raw_mats := _material_count(raw_meshes)
		var bounds := _combined_bounds(raw, raw_meshes)
		_check("%s: raw model static (no Skeleton3D/AnimationPlayer)" % tier,
			_find_type(raw, "Skeleton3D") == null and _find_type(raw, "AnimationPlayer") == null)
		_check("%s: base sits on y = 0 (min y %.4f)" % [tier, bounds.position.y],
			absf(bounds.position.y) <= 0.05)
		_check("%s: covers the record footprint %.1f x %.1f (model %.2f x %.2f)"
			% [tier, hdata.footprint.x, hdata.footprint.z, bounds.size.x, bounds.size.z],
			bounds.size.x >= float(hdata.footprint.x) - 0.05
			and bounds.size.z >= float(hdata.footprint.z) - 0.05 and bounds.size.y >= float(hdata.wall_height))
		raw.queue_free()

		var built: StaticBody3D = svc._build_house_node("probe_%s" % tier, Vector3.ZERO, hdata)
		root.add_child(built)
		var model_root := built.get_node_or_null("ModelRoot")
		# Count the FOLDED MODEL's meshes, not the house's other children: the
		# plot door (HouseDoor.Panel, round 109) is a separate gameplay node with
		# its own mesh and material and is not part of the folded imported model.
		var built_meshes: Array = []
		if model_root != null:
			_collect_meshes(model_root, built_meshes)
		var folded_mats := _material_count(built_meshes)
		var merged_total := _merged_from_total(built_meshes)
		_check("%s: built house mounts ModelRoot with one mesh per material (%d parts -> %d meshes, %d materials)"
			% [tier, raw_meshes.size(), built_meshes.size(), folded_mats],
			model_root != null and built_meshes.size() == raw_mats and folded_mats == raw_mats
			and built_meshes.size() < raw_meshes.size() and merged_total == raw_meshes.size())
		var half_d: float = float(hdata.footprint.z) / 2.0
		var half_w: float = float(hdata.footprint.x) / 2.0
		var door_pt := Vector3(0.0, 1.0, half_d - 0.1)
		var wall_pt := Vector3(half_w - 0.5, 1.0, half_d - 0.1)
		_check("%s: doorway is open at chest height" % tier, not _point_in_collision(built, door_pt))
		_check("%s: front wall beside the door is solid" % tier, _point_in_collision(built, wall_pt))
		_check("%s: two roof collision slabs present" % tier,
			built.get_node_or_null("roof_neg") != null and built.get_node_or_null("roof_pos") != null)
		var want_pieces: int = 7 if float(hdata.wall_height) > 2.2 else 6
		var pieces := 0
		for c in built.get_children():
			if str(c.name).begins_with("piece_"):
				pieces += 1
		_check("%s: collision bodies = %d wall/floor pieces + 2 roofs (got %d + 2)"
			% [tier, want_pieces, pieces], pieces == want_pieces)
		built.queue_free()

	# ---- C: the four functional stations ------------------------------
	for st in STATIONS:
		var sid: String = str(st["id"])
		var fn: String = str(st["fn"])
		var model = ds.get_model(sid)
		_check("%s: ModelData resolves" % sid, model != null)
		if model == null:
			continue
		var scene := load(str(model.asset_path)) as PackedScene
		_check("%s: GLB loads" % sid, scene != null)
		if scene == null:
			continue
		var raw := scene.instantiate() as Node3D
		root.add_child(raw)
		var raw_meshes: Array = []
		_collect_meshes(raw, raw_meshes)
		var raw_mats := _material_count(raw_meshes)
		var raw_part_count := raw_meshes.size()
		raw.queue_free()

		var node: StaticBody3D = svc._build_station_node(sid, fn, 0)
		root.add_child(node)
		var meshes: Array = []
		_collect_meshes(node, meshes)
		var merged_total := _merged_from_total(meshes)
		_check("%s: placed station mounts folded model (%d parts -> %d meshes, %d materials)"
			% [sid, raw_part_count, meshes.size(), raw_mats],
			node.get_node_or_null("ModelRoot") != null and meshes.size() == raw_mats
			and meshes.size() < raw_part_count and merged_total == raw_part_count)
		_check("%s: metadata + placed_stations group kept" % sid,
			node.is_in_group("placed_stations") and str(node.get_meta("furnishing_id", "")) == sid
			and str(node.get_meta("provides_function", "")) == fn)
		var mesh_box := _combined_bounds(node, meshes)
		var col_box := _collider_box(node)
		_check("%s: collider box matches folded mesh AABB (mesh %s, box %s)"
			% [sid, str(mesh_box.size.snapped(Vector3(0.01, 0.01, 0.01))), str(col_box.size.snapped(Vector3(0.01, 0.01, 0.01)))],
			_size_close(col_box.size, mesh_box.size, 0.05)
			and _size_close(col_box.get_center(), mesh_box.get_center(), 0.05))
		node.queue_free()

	# Fallback: an id with no model keeps the 1x1x1 placeholder box.
	var fallback: StaticBody3D = svc._build_station_node("furn_no_such_model", "blacksmith", 1)
	root.add_child(fallback)
	var fb_meshes: Array = []
	_collect_meshes(fallback, fb_meshes)
	var fb_box := _collider_box(fallback)
	_check("fallback: no model -> one 1x1x1 placeholder BoxMesh at slot 1 (x 1.5)",
		fallback.get_node_or_null("ModelRoot") == null and fb_meshes.size() == 1
		and (fb_meshes[0] as MeshInstance3D).mesh is BoxMesh
		and is_equal_approx(fallback.position.x, 1.5)
		and _size_close(fb_box.size, Vector3(1, 1, 1), 0.001)
		and _size_close(fb_box.get_center(), Vector3.ZERO, 0.001))
	fallback.queue_free()

	# ---- D: the whole furnishing wave folds per material ---------------
	var wave_ok := true
	var parts_total := 0
	var draws_total := 0
	for fid in FURNISHINGS:
		var fm = ds.get_model(fid)
		if fm == null or not ResourceLoader.exists(str(fm.asset_path)):
			wave_ok = false
			continue
		var fsc := load(str(fm.asset_path)) as PackedScene
		if fsc == null:
			wave_ok = false
			continue
		var holder := Node3D.new()
		root.add_child(holder)
		var inst := fsc.instantiate() as Node3D
		holder.add_child(inst)
		var before_meshes: Array = []
		_collect_meshes(holder, before_meshes)
		var metrics := DressMerge.merge_imported(holder)
		var after_meshes: Array = []
		_collect_meshes(holder, after_meshes)
		var mats := _material_count(after_meshes)
		var ok: bool = (after_meshes.size() == mats and after_meshes.size() <= before_meshes.size()
			and _merged_from_total(after_meshes) == before_meshes.size()
			and int(metrics["meshes_before"]) - int(metrics["meshes_after"]) == int(metrics["draws_saved"]))
		if not ok:
			wave_ok = false
			print("    %s: %d parts -> %d meshes, %d materials" % [fid, before_meshes.size(), after_meshes.size(), mats])
		parts_total += before_meshes.size()
		draws_total += after_meshes.size()
		holder.queue_free()
	_check("11 furnishing props fold to one mesh per material (%d parts -> %d draws)" % [parts_total, draws_total],
		wave_ok and parts_total > 0)

	_finish()


func _finish() -> void:
	print("--- HOUSING MODELS PROBE: %d passed, %d failed ---" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


func _collect_meshes(n: Node, out: Array) -> void:
	if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
		out.append(n)
	for c in n.get_children():
		_collect_meshes(c, out)


func _material_count(meshes: Array) -> int:
	var seen: Dictionary = {}
	for mi in meshes:
		var m := mi as MeshInstance3D
		if m.material_override != null:
			seen[m.material_override.get_instance_id()] = true
			continue
		for s in m.mesh.get_surface_count():
			var mat: Material = m.mesh.surface_get_material(s)
			if mat != null:
				seen[mat.get_instance_id()] = true
	return seen.size()


func _merged_from_total(meshes: Array) -> int:
	var total := 0
	for mi in meshes:
		var v = (mi as MeshInstance3D).get_meta("merged_from", 1)
		total += int(v)
	return total


func _size_close(a: Vector3, b: Vector3, tol: float) -> bool:
	return absf(a.x - b.x) <= tol and absf(a.y - b.y) <= tol and absf(a.z - b.z) <= tol


func _find_type(n: Node, type_name: String) -> Node:
	if n.is_class(type_name):
		return n
	for c in n.get_children():
		var hit := _find_type(c, type_name)
		if hit != null:
			return hit
	return null


func _combined_bounds(root_node: Node3D, meshes: Array) -> AABB:
	var have := false
	var combined := AABB()
	for mi in meshes:
		var m := mi as MeshInstance3D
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


## The first BoxShape3D collider that is a direct child of `node`, in
## node-local space (the station collider).
func _collider_box(node: Node3D) -> AABB:
	for c in node.get_children():
		if c is CollisionShape3D and (c as CollisionShape3D).shape is BoxShape3D:
			var cs := c as CollisionShape3D
			var b := cs.shape as BoxShape3D
			return AABB(cs.position - b.size / 2.0, b.size)
	return AABB()


## True when `pt` (node-local space) sits inside any BoxShape3D collider
## under `node`.
func _point_in_collision(node: Node3D, pt: Vector3) -> bool:
	var stack: Array = [[node, Transform3D.IDENTITY]]
	while not stack.is_empty():
		var item: Array = stack.pop_back()
		var n: Node = item[0]
		var xf: Transform3D = item[1]
		if n is CollisionShape3D and (n as CollisionShape3D).shape is BoxShape3D:
			var b := (n as CollisionShape3D).shape as BoxShape3D
			var local_box := AABB(-b.size / 2.0, b.size)
			if local_box.has_point(xf.affine_inverse() * pt):
				return true
		for c in n.get_children():
			var cxf: Transform3D = xf
			if c is Node3D:
				cxf = xf * (c as Node3D).transform
			stack.append([c, cxf])
	return false
