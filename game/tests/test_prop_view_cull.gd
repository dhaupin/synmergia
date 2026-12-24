## test_prop_view_cull -- the DRAW-CALL CULL law (R3 of labs/OPTIMIZATION_NIGHT.md).
##
## The scatter batches what it can: grass, stones and the tree bands are one
## MultiMesh per chunk, so a blade of grass costs nothing extra. The per-instance
## builders (flower, bush, ore, boulder, a landmark sprig) are individual
## MeshInstance3D nodes at 3-5 draws each, so their cost is DRAW CALLS. A prop
## past its family's reach must not be drawn at all, and a MultiMesh batch must
## NOT be stamped -- one draw already covers every instance in it.
##   A  the family law: a flower stops before a rock, a rock before a trunk
##   B  place_detail stamps the cull on every mesh it built
##   C  negative control: the same record built WITHOUT the stamp reads 0.0
##   D  a MultiMeshInstance3D is never stamped (a batch is one draw already)
##   E  only the children a build ADDED are stamped (a pre-existing mesh keeps 0.0)
## Run: godot --headless --path . --script res://tests/test_prop_view_cull.gd
extends SceneTree

const PropLayer = preload("res://core/world/prop_layer.gd")

var _ok: bool = true


func _init() -> void:
	_section_a_family_law()
	_section_b_place_detail_stamps()
	_section_c_negative_control()
	_section_d_batch_untouched()
	_section_e_from_index()
	print("[test_prop_view_cull] " + ("PASSED" if _ok else "FAILED"))
	quit(0 if _ok else 1)


func _check(label: String, cond: bool, detail: String) -> void:
	if cond:
		print("PASS: " + label + " -- " + detail)
	else:
		push_error("FAIL: " + label + " -- " + detail)
		_ok = false


func _host() -> Node3D:
	var host := Node3D.new()
	get_root().add_child(host)
	return host


func _meshes_under(node: Node) -> Array:
	var out: Array = []
	var stack: Array[Node] = [node]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is MeshInstance3D:
			out.append(n)
		for c in n.get_children():
			stack.append(c)
	return out


## A -- the reach is a FAMILY property, and the order is the law: the smallest
## thing stops reading first, so a detail must cull before a stone, a stone
## before a trunk.
func _section_a_family_law() -> void:
	var d: float = PropLayer.cull_reach_m(PropLayer.FAMILY_DETAIL)
	var s: float = PropLayer.cull_reach_m(PropLayer.FAMILY_ROCK)
	var b: float = PropLayer.cull_reach_m(PropLayer.FAMILY_BOULDER)
	var t: float = PropLayer.cull_reach_m(PropLayer.FAMILY_TREE)
	var w: float = PropLayer.cull_reach_m(PropLayer.FAMILY_DEEP)
	_check("A1 a detail culls at DETAIL_CULL_M", d == PropLayer.DETAIL_CULL_M,
		"detail=%.1f" % d)
	_check("A2 both stone families share STONE_CULL_M", s == PropLayer.STONE_CULL_M and b == PropLayer.STONE_CULL_M,
		"rock=%.1f boulder=%.1f" % [s, b])
	_check("A3 a trunk culls at TREE_CULL_M", t == PropLayer.TREE_CULL_M, "tree=%.1f" % t)
	_check("A4 a deep bed culls at DEEP_CULL_M", w == PropLayer.DEEP_CULL_M, "deep=%.1f" % w)
	_check("A5 an unknown family is never stamped", PropLayer.cull_reach_m(-1) == 0.0,
		"unknown=%.1f" % PropLayer.cull_reach_m(-1))
	_check("A6 the order law: detail < stone < tree", d < s and s < t,
		"%.0f < %.0f < %.0f" % [d, s, t])


## B -- the door a hand-placed prop goes through stamps the cull.
func _section_b_place_detail_stamps() -> void:
	var layer = PropLayer.new()
	var host := _host()
	var node: Node3D = layer.place_detail({"kind": PropLayer.KIND_FLOWER, "dir": Vector3.UP}, host)
	_check("B1 place_detail built the detail", node != null, "node=" + str(node))
	var meshes: Array = _meshes_under(host) if node != null else []
	_check("B2 the detail is real geometry (a stamp on nothing proves nothing)", meshes.size() >= 2,
		"meshes=%d" % meshes.size())
	var stamped: int = 0
	for m in meshes:
		if (m as MeshInstance3D).visibility_range_end == PropLayer.DETAIL_CULL_M:
			stamped += 1
	_check("B3 every mesh of the detail carries the detail reach", stamped == meshes.size() and meshes.size() > 0,
		"stamped=%d of %d" % [stamped, meshes.size()])
	var margin_ok: bool = meshes.size() > 0
	for m in meshes:
		if absf((m as MeshInstance3D).visibility_range_end_margin - PropLayer.CULL_END_MARGIN_M) > 0.001:
			margin_ok = false
	_check("B4 the boundary carries hysteresis, so it cannot flicker", margin_ok,
		"margin=%.1f" % PropLayer.CULL_END_MARGIN_M)
	# END-only. Godot's visibility range is measured from the CAMERA, so a
	# `visibility_range_begin` would punch a hole around the player -- the one
	# shape of this law that would hide a prop you are standing next to.
	var begin_zero: bool = meshes.size() > 0
	for m in meshes:
		if (m as MeshInstance3D).visibility_range_begin != 0.0:
			begin_zero = false
	_check("B5 the cull is END-only: nothing near the camera is ever hidden", begin_zero,
		"begin=0.0 on %d meshes" % meshes.size())


## C -- fails-first: the SAME record built around the stamp reads 0.0 ("no end"),
## which is what the renderer drew before this law existed.
func _section_c_negative_control() -> void:
	var layer = PropLayer.new()
	var host := _host()
	var rec: Dictionary = PropLayer.detail_record(PropLayer.KIND_FLOWER, Vector3.UP, 0.0, {})
	layer._build_detail(rec, host)
	var meshes: Array = _meshes_under(host)
	var stamped: int = 0
	for m in meshes:
		if (m as MeshInstance3D).visibility_range_end != 0.0:
			stamped += 1
	_check("C1 without the stamp the detail is drawn at any distance", meshes.size() >= 2 and stamped == 0,
		"meshes=%d stamped=%d" % [meshes.size(), stamped])


## D -- a batch is ONE draw for every instance, so culling it would cost
## instances and save nothing. The helper must leave it alone.
func _section_d_batch_untouched() -> void:
	var layer = PropLayer.new()
	var host := _host()
	var batch := MultiMeshInstance3D.new()
	batch.multimesh = MultiMesh.new()
	host.add_child(batch)
	layer._cull_since(host, 0, PropLayer.DETAIL_CULL_M)
	_check("D1 a MultiMeshInstance3D is never stamped", batch.visibility_range_end == 0.0,
		"end=%.1f" % batch.visibility_range_end)


## E -- the stamp is bounded by `from_index`: a prop built earlier in the same
## chunk keeps its own (absent) reach, so a builder cannot re-stamp the world.
func _section_e_from_index() -> void:
	var layer = PropLayer.new()
	var host := _host()
	var earlier := MeshInstance3D.new()
	host.add_child(earlier)
	layer.place_detail({"kind": PropLayer.KIND_FLOWER, "dir": Vector3.UP}, host)
	var later: int = 0
	for i in range(1, host.get_child_count()):
		for m in _meshes_under(host.get_child(i)):
			if (m as MeshInstance3D).visibility_range_end == PropLayer.DETAIL_CULL_M:
				later += 1
	_check("E1 the mesh that was already there keeps its own reach", earlier.visibility_range_end == 0.0,
		"earlier=%.1f" % earlier.visibility_range_end)
	_check("E2 the prop added after it is stamped", later > 0, "stamped=%d" % later)
