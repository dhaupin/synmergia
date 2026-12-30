## probe_model_lod_switch.gd -- #196 receipt: the shipped LOD chains switch the
## marker bodies at the declared distances, and what that saves.
##
## The three largest shipped models (`marker_moon_gate` 4116 tris,
## `marker_ancient_door` 2652, `marker_concord_stone` 1476) carry a
## `_lod<n>.glb` variant built by `scripts/gen_model_lod.py` and a chain in
## their ModelData record. This probe mounts each marker through the real
## `MarkerBody.mount`, drives a Camera3D across the record's declared distance
## and reads:
##   - `MarkerBody.current_lod_level(host)`: 0 below, 1 at and above
##   - visible MeshInstance3D nodes (draw calls) before and after: 1 -> 1
##   - visible triangles before and after
## It prints the bill for all three markers and the before/after delta.
## A record with no chain (`waystone`, a prop; the actor records all gained
## chains in T097) is the no-regression control.
extends SceneTree

const MarkerBody = preload("res://core/world/marker_body.gd")

const RECORDS := [
	"res://data/models/markers/marker_moon_gate.tres",
	"res://data/models/markers/marker_ancient_door.tres",
	"res://data/models/markers/marker_concord_stone.tres",
]
const NO_CHAIN := "res://data/models/props/waystone.tres"

var _pass := 0
var _fail := 0


func _initialize() -> void:
	await process_frame
	await _run()
	print("ModelLodSwitch: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)


func _assert(cond: bool, msg: String) -> void:
	if cond:
		_pass += 1
		print("  [OK] %s" % msg)
	else:
		_fail += 1
		print("  [FAIL] %s" % msg)


## Every MeshInstance3D that is visible in the tree (one per draw call).
func _visible_meshes(node: Node) -> Array:
	var out: Array = []
	if node is MeshInstance3D and (node as MeshInstance3D).is_visible_in_tree():
		out.append(node)
	for c in node.get_children():
		out.append_array(_visible_meshes(c))
	return out


func _tris(meshes: Array) -> int:
	var t := 0
	for mi in meshes:
		var mesh: Mesh = (mi as MeshInstance3D).mesh
		if mesh != null:
			t += mesh.get_faces().size() / 3
	return t


func _run() -> void:
	var cam := Camera3D.new()
	root.add_child(cam)
	cam.current = true
	var before_draws := 0
	var before_tris := 0
	var after_draws := 0
	var after_tris := 0
	for path in RECORDS:
		var rec: ModelData = load(path)
		_assert(rec != null and rec.has_lod(), "%s carries a LOD chain" % path.get_file())
		if rec == null or not rec.has_lod():
			continue
		var d: float = rec.lod_distances[0]
		var holder := Node3D.new()
		holder.name = "MarkerProbe_" + rec.id
		root.add_child(holder)
		holder.global_position = Vector3(200, 0, 0)
		var mounted: Dictionary = MarkerBody.mount(holder, rec.id, {
			"albedo": Color(0.4, 0.42, 0.47, 1), "size": Vector3.ONE, "seat": Vector3(0, 1, 0),
		})
		_assert(str(mounted.get("source", "")) == "model", "%s mounts its model body" % rec.id)
		_assert(holder.get_node_or_null("ModelRoot") != null, "%s has ModelRoot" % rec.id)
		_assert(holder.get_node_or_null("ModelRootLOD1") != null, "%s mounted ModelRootLOD1" % rec.id)
		var lod1: Node3D = holder.get_node_or_null("ModelRootLOD1") as Node3D
		_assert(lod1 != null and not lod1.visible, "%s LOD1 root starts hidden" % rec.id)
		# Below the declared distance: level 0, full detail.
		cam.global_position = holder.global_position + Vector3(d - 0.5, 0, 0)
		var lv_below: int = MarkerBody.apply_lod(holder)
		var vis_below: Array = _visible_meshes(holder)
		var t0: int = _tris(vis_below)
		_assert(lv_below == 0, "%s at %.1f m (below %.1f m): level 0" % [rec.id, d - 0.5, d])
		_assert(vis_below.size() == 1, "%s at %.1f m: 1 visible mesh" % [rec.id, d - 0.5])
		# At the declared distance: level 1, the decimated variant.
		cam.global_position = holder.global_position + Vector3(d, 0, 0)
		var lv_at: int = MarkerBody.apply_lod(holder)
		var vis_at: Array = _visible_meshes(holder)
		var t1: int = _tris(vis_at)
		_assert(lv_at == 1, "%s at %.1f m (the declared distance): level 1" % [rec.id, d])
		_assert(vis_at.size() == 1, "%s at %.1f m: still 1 visible mesh" % [rec.id, d])
		_assert(t1 > 0 and t1 < t0, "%s: visible triangles drop %d -> %d" % [rec.id, t0, t1])
		# Past the distance: stays level 1.
		cam.global_position = holder.global_position + Vector3(d * 3.0, 0, 0)
		_assert(MarkerBody.apply_lod(holder) == 1, "%s at %.1f m: still level 1" % [rec.id, d * 3.0])
		# Walking back in restores full detail.
		cam.global_position = holder.global_position + Vector3(d - 0.5, 0, 0)
		_assert(MarkerBody.apply_lod(holder) == 0, "%s back at %.1f m: level 0 again" % [rec.id, d - 0.5])
		print("    %s: LOD1 at %.0f m, %d -> %d tris (-%.1f%%), 1 -> 1 draw" % [
			rec.id, d, t0, t1, 100.0 * (t0 - t1) / maxf(float(t0), 1.0)])
		before_draws += vis_below.size()
		before_tris += t0
		after_draws += 1
		after_tris += t1
		holder.queue_free()
	print("  BILL before (every marker at level 0): %d draws, %d triangles" % [before_draws, before_tris])
	print("  BILL after  (all beyond their declared distance): %d draws, %d triangles" % [after_draws, after_tris])
	print("  DELTA draws %+d, triangles %+d (-%.1f%%)" % [
		after_draws - before_draws, after_tris - before_tris,
		100.0 * (before_tris - after_tris) / maxf(float(before_tris), 1.0)])
	_assert(after_draws == before_draws, "draw calls are unchanged (%d -> %d)" % [before_draws, after_draws])
	_assert(after_tris < before_tris, "triangles fall (%d -> %d)" % [before_tris, after_tris])

	# No-regression control: a record with no chain mounts no LOD root and
	# stays level 0 at any distance.
	var plain: ModelData = load(NO_CHAIN)
	var holder2 := Node3D.new()
	root.add_child(holder2)
	holder2.global_position = Vector3(-200, 0, 0)
	var m2: Dictionary = MarkerBody.mount(holder2, plain.id, {
		"albedo": Color(0.4, 0.42, 0.47, 1), "size": Vector3.ONE, "seat": Vector3.ZERO,
	})
	_assert(str(m2.get("source", "")) == "model", "no-chain control mounts its model body")
	_assert(holder2.get_node_or_null("ModelRootLOD1") == null, "no-chain control mounts no ModelRootLOD1")
	cam.global_position = holder2.global_position + Vector3(2000, 0, 0)
	_assert(MarkerBody.apply_lod(holder2) == 0, "no-chain control stays level 0 at 2 km")
	_assert(MarkerBody.current_lod_level(holder2) == 0, "no-chain control reports level 0")
	holder2.queue_free()
