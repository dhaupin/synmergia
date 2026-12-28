## test_dress_merge -- the static dress fold (R4 of labs/OPTIMIZATION_NIGHT.md).
##
## Measured on the boot seat: 4,110 of the globe's 5,189 unskinned meshes sit in
## 4,066 DISTINCT (mesh, material) groups, so a MultiMesh per prop would batch
## nothing -- the merge has to be GEOMETRY, one ArrayMesh per material. A ship's
## ~340 planks and the atoll dress's ~700 primitives become a handful of draws.
## The safety rules are the negative controls here, because a fold that eats a
## named handle, a collider host or a cull is a silent break:
##   A  auto-named leaves sharing a material fold into one mesh
##   B  a NAMED leaf survives (a name is a reference handle)
##   C  a leaf with a collider child survives (a collider host is not dress)
##   D  a skinned mesh survives (an animated body part is not dress)
##   E  a lone culled leaf survives (its cull state is its own group)
##   F  a lone leaf (a group smaller than MIN_GROUP = 2) survives; F2 a pair
##      sharing one material folds into one draw
##   G  the fold keeps the geometry: the merged AABB spans the members
##   H  VISUAL PARITY: the merged node keeps the members' layers (BODY_LAYER),
##      GI mode and shadow flag
##   H2 a mixed-layer group SPLITS by state: the aligned leaves fold, the odd
##      leaf survives untouched
##   I  a second fold is a no-op (idempotent)
##   J  culled leaves fold only with the SAME cull range, and the merged node
##      keeps the cull (end + margin)
##   K  a visual group root folds its own mesh into its parent's group and
##      stays as a root holding its children (mesh cleared)
##   L  IMPORTED MODELS: merge_imported folds NAMED leaves sharing a material
##      (a mounted GLB prop's parts are named and nothing reads them after the
##      mount); L2 the default merge_under still leaves the same named leaves
##      untouched (the handle law); L3 a skinned or multi-surface named mesh is
##      not folded; L4 a lone named leaf stays
## Run: godot --headless --path . --script res://tests/test_dress_merge.gd
extends SceneTree

const DressMerge = preload("res://core/world/dress_merge.gd")

var _ok: bool = true


func _init() -> void:
	_section_a_to_f()
	_section_g_geometry()
	_section_h_visual_state()
	_section_i_idempotent()
	_section_j_culled()
	_section_k_visual_group_root()
	_section_l_imported_models()
	print("[test_dress_merge] " + ("PASSED" if _ok else "FAILED"))
	quit(0 if _ok else 1)


func _check(label: String, cond: bool, detail: String) -> void:
	if cond:
		print("PASS: " + label + " -- " + detail)
	else:
		push_error("FAIL: " + label + " -- " + detail)
		_ok = false


func _leaf(parent: Node, mat: Material, pos: Vector3 = Vector3.ZERO, named: bool = false) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3.ONE
	mi.mesh = box
	mi.material_override = mat
	if named:
		mi.name = "AuthoredHandle%d" % parent.get_child_count()
	parent.add_child(mi)
	mi.position = pos
	return mi


func _meshes_under(root: Node) -> int:
	var n: int = 0
	var stack: Array = [root]
	while not stack.is_empty():
		var c: Node = stack.pop_back()
		if c is MeshInstance3D:
			n += 1
		for k in c.get_children():
			stack.append(k)
	return n


func _section_a_to_f() -> void:
	var mat := StandardMaterial3D.new()
	var root := Node3D.new()
	get_root().add_child(root)
	for i in 5:
		_leaf(root, mat, Vector3(float(i), 0.0, 0.0))
	var named := _leaf(root, mat, Vector3(9.0, 0.0, 0.0), true)
	var with_child := _leaf(root, mat, Vector3(0.0, 5.0, 0.0))
	with_child.add_child(StaticBody3D.new())
	var skinned := _leaf(root, mat, Vector3(0.0, 9.0, 0.0))
	skinned.skin = Skin.new()
	var culled := _leaf(root, mat, Vector3(0.0, 0.0, 9.0))
	culled.visibility_range_end = 120.0
	var rep: Dictionary = DressMerge.merge_under(root)
	_check("A auto-named leaves sharing a material fold into one mesh",
		int(rep["groups"]) == 1 and int(rep["meshes_before"]) == 5,
		"groups=%d folded=%d" % [int(rep["groups"]), int(rep["meshes_before"])])
	var merged: Node = root.get_node_or_null("MergedDress0")
	_check("A2 the fold reports how many it ate", merged != null and int(merged.get_meta("merged_from", 0)) == 5,
		"merged_from=%s" % str(merged.get_meta("merged_from", 0) if merged != null else -1))
	_check("B a NAMED leaf survives (a name is a reference handle)",
		is_instance_valid(named) and named.get_parent() == root, "named parent=" + str(named.get_parent()))
	_check("C a leaf with a child (a collider host) survives",
		is_instance_valid(with_child) and with_child.get_child_count() == 1, "children=%d" % with_child.get_child_count())
	_check("D a skinned mesh survives", is_instance_valid(skinned) and skinned.skin != null, "skin=" + str(skinned.skin))
	_check("E a lone culled leaf survives (its cull state is its own group)",
		is_instance_valid(culled) and culled.visibility_range_end == 120.0,
		"end=%.1f" % culled.visibility_range_end)
	# F: a lone leaf is below MIN_GROUP (2) and must stay its own draw
	var mat2 := StandardMaterial3D.new()
	var root2 := Node3D.new()
	get_root().add_child(root2)
	var a := _leaf(root2, mat2)
	var rep2: Dictionary = DressMerge.merge_under(root2)
	_check("F a lone leaf (a group below MIN_GROUP) is left alone",
		int(rep2["groups"]) == 0 and is_instance_valid(a) and _meshes_under(root2) == 1,
		"groups=%d meshes=%d" % [int(rep2["groups"]), _meshes_under(root2)])
	# F2: a PAIR folds too (MIN_GROUP = 2): two draws become one
	var mat3 := StandardMaterial3D.new()
	var root3 := Node3D.new()
	get_root().add_child(root3)
	_leaf(root3, mat3)
	_leaf(root3, mat3, Vector3(2.0, 0.0, 0.0))
	var rep3: Dictionary = DressMerge.merge_under(root3)
	var m3 := root3.get_node_or_null("MergedDress0") as MeshInstance3D
	_check("F2 a pair of leaves sharing one material folds into one draw (MIN_GROUP = 2)",
		int(rep3["groups"]) == 1 and m3 != null and int(m3.get_meta("merged_from", 0)) == 2
		and _meshes_under(root3) == 1,
		"groups=%d merged_from=%s meshes=%d" % [int(rep3["groups"]),
			str(m3.get_meta("merged_from", 0) if m3 != null else -1), _meshes_under(root3)])


## G -- the fold must carry each member's transform. Five unit boxes laid along
## X from 0..4 are one 5 m box; a fold that forgot the transforms would leave a
## 1 m box at the origin and look like a working draw-call win.
func _section_g_geometry() -> void:
	var mat := StandardMaterial3D.new()
	var root := Node3D.new()
	get_root().add_child(root)
	for i in 5:
		_leaf(root, mat, Vector3(float(i), 0.0, 0.0))
	var rep: Dictionary = DressMerge.merge_under(root)
	var merged := root.get_node_or_null("MergedDress0") as MeshInstance3D
	var size: Vector3 = merged.mesh.get_aabb().size if merged != null else Vector3.ZERO
	_check("G the fold keeps the geometry (the merged AABB spans the members)",
		merged != null and absf(size.x - 5.0) < 0.01 and absf(size.y - 1.0) < 0.01,
		"aabb=%s" % str(size))


## H -- VISUAL PARITY: a folded mesh replaces the members it ate, so it must
## draw on the same visual layers (BODY_LAYER = 2 is the camera fill light), with
## the same GI mode and shadow flag. A group whose members disagree on that
## state is refused instead of picking one member's state for all.
func _section_h_visual_state() -> void:
	var mat := StandardMaterial3D.new()
	var root := Node3D.new()
	get_root().add_child(root)
	for i in 4:
		var mi := _leaf(root, mat, Vector3(float(i), 0.0, 0.0))
		mi.layers = 2
		mi.gi_mode = GeometryInstance3D.GI_MODE_STATIC
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var rep: Dictionary = DressMerge.merge_under(root)
	var merged := root.get_node_or_null("MergedDress0") as MeshInstance3D
	_check("H the merged node keeps the members' layers, GI mode and shadow flag",
		merged != null and merged.layers == 2
		and merged.gi_mode == GeometryInstance3D.GI_MODE_STATIC
		and merged.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		and int(rep["refused"]) == 0,
		"layers=%d gi=%d shadow=%d refused=%d" % [merged.layers if merged != null else -1,
			merged.gi_mode if merged != null else -1,
			merged.cast_shadow if merged != null else -1, int(rep["refused"])])
	# Mixed layers: one merged draw cannot sit on two layer sets, so the group
	# splits by state. The three aligned leaves fold; the odd leaf stays as it
	# was -- nothing is dropped and nothing changes layers.
	var mat2 := StandardMaterial3D.new()
	var root2 := Node3D.new()
	get_root().add_child(root2)
	var odd := _leaf(root2, mat2, Vector3(0.0, 0.0, 0.0))
	odd.layers = 1
	for i in 3:
		var b := _leaf(root2, mat2, Vector3(float(i + 1), 0.0, 0.0))
		b.layers = 2
	var rep2: Dictionary = DressMerge.merge_under(root2)
	var merged2 := root2.get_node_or_null("MergedDress0") as MeshInstance3D
	_check("H2 a mixed-layer group splits by state (3 fold on their own layers, the odd leaf survives)",
		int(rep2["groups"]) == 1 and merged2 != null and merged2.layers == 2
		and int(merged2.get_meta("merged_from", 0)) == 3
		and is_instance_valid(odd) and odd.layers == 1 and odd.get_parent() == root2
		and _meshes_under(root2) == 2,
		"groups=%d merged_layers=%d merged_from=%s odd=%s meshes=%d" % [int(rep2["groups"]),
			merged2.layers if merged2 != null else -1,
			str(merged2.get_meta("merged_from", 0) if merged2 != null else -1),
			str(is_instance_valid(odd)), _meshes_under(root2)])


## I -- IDEMPOTENT: the merged node is named MergedDressN, not an auto-named
## leaf, so a second pass (a re-mount, an extra wiring point) folds nothing.
func _section_i_idempotent() -> void:
	var mat := StandardMaterial3D.new()
	var root := Node3D.new()
	get_root().add_child(root)
	for i in 4:
		_leaf(root, mat, Vector3(float(i), 0.0, 0.0))
	var rep: Dictionary = DressMerge.merge_under(root)
	var rep2: Dictionary = DressMerge.merge_under(root)
	_check("I a second fold is a no-op (idempotent)",
		int(rep["groups"]) == 1 and int(rep2["groups"]) == 0 and _meshes_under(root) == 1,
		"first=%d second=%d meshes=%d" % [int(rep["groups"]), int(rep2["groups"]), _meshes_under(root)])


## J -- CULL: a mesh with its own visibility range (`visibility_range_end`) is a
## draw-call cull. Four culled leaves sharing parent, material and cull range
## fold into ONE culled mesh that keeps the range; a leaf whose cull differs
## never joins that group, and the merged node's own cull still drops it at the
## same distance.
func _section_j_culled() -> void:
	var mat := StandardMaterial3D.new()
	var root := Node3D.new()
	get_root().add_child(root)
	for i in 4:
		var mi := _leaf(root, mat, Vector3(float(i), 0.0, 0.0))
		mi.visibility_range_end = 120.0
		mi.visibility_range_end_margin = 15.0
	var rep: Dictionary = DressMerge.merge_under(root)
	var merged := root.get_node_or_null("MergedDress0") as MeshInstance3D
	_check("J four leaves with the SAME cull fold into one culled mesh that keeps the cull",
		int(rep["groups"]) == 1 and int(rep["refused"]) == 0 and merged != null
		and int(merged.get_meta("merged_from", 0)) == 4
		and is_equal_approx(merged.visibility_range_end, 120.0)
		and is_equal_approx(merged.visibility_range_end_margin, 15.0),
		"groups=%d refused=%d end=%.1f margin=%.1f" % [int(rep["groups"]), int(rep["refused"]),
			merged.visibility_range_end if merged != null else -1.0,
			merged.visibility_range_end_margin if merged != null else -1.0])
	# Negative control: one culled leaf at 120 m and one at 60 m share material
	# and parent; neither state reaches MIN_GROUP, so both stay as authored.
	var mat2 := StandardMaterial3D.new()
	var root2 := Node3D.new()
	get_root().add_child(root2)
	var a2 := _leaf(root2, mat2, Vector3(0.0, 0.0, 0.0))
	a2.visibility_range_end = 120.0
	var b2 := _leaf(root2, mat2, Vector3(1.0, 0.0, 0.0))
	b2.visibility_range_end = 60.0
	var rep2: Dictionary = DressMerge.merge_under(root2)
	_check("J2 leaves with DIFFERENT cull ranges never fold together",
		int(rep2["groups"]) == 0 and _meshes_under(root2) == 2,
		"groups=%d meshes=%d" % [int(rep2["groups"]), _meshes_under(root2)])


## K -- VISUAL GROUP ROOT: an auto-named MeshInstance3D whose children are all
## MeshInstance3D is a group of visuals. Its own mesh is one more dress piece:
## it joins its parent's (parent, material) group and the node stays as a root
## holding its children (mesh cleared). A second pass skips it (mesh == null).
func _section_k_visual_group_root() -> void:
	var mat := StandardMaterial3D.new()
	var root := Node3D.new()
	get_root().add_child(root)
	_leaf(root, mat, Vector3(-1.0, 0.0, 0.0))
	_leaf(root, mat, Vector3(1.0, 0.0, 0.0))
	var group_root := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3.ONE
	group_root.mesh = box
	group_root.material_override = mat
	group_root.position = Vector3(0.0, 2.0, 0.0)
	root.add_child(group_root)
	# Distinct kid materials: the two kids stay two leaves (they are not what
	# this leg measures; the root's own mesh is).
	var kid_mat := StandardMaterial3D.new()
	var kid_mat2 := StandardMaterial3D.new()
	var kid_a := _leaf(group_root, kid_mat, Vector3(0.0, 0.5, 0.0))
	var kid_b := _leaf(group_root, kid_mat2, Vector3(0.0, -0.5, 0.0))
	var rep: Dictionary = DressMerge.merge_under(root)
	var merged := root.get_node_or_null("MergedDress0") as MeshInstance3D
	var size: Vector3 = merged.mesh.get_aabb().size if merged != null else Vector3.ZERO
	_check("K a visual group root folds its own mesh and stays as a root holding its children",
		int(rep["groups"]) == 1 and int(rep["stripped"]) == 1 and int(rep["refused"]) == 0
		and merged != null and int(merged.get_meta("merged_from", 0)) == 3
		and absf(size.y - 3.0) < 0.01
		and is_instance_valid(group_root) and group_root.get_parent() == root
		and group_root.get_child_count() == 2 and group_root.mesh == null
		and is_instance_valid(kid_a) and is_instance_valid(kid_b),
		"groups=%d stripped=%d refused=%d merged_from=%s aabb_y=%.2f root_kids=%d root_mesh=%s" % [
			int(rep["groups"]), int(rep["stripped"]), int(rep["refused"]),
			str(merged.get_meta("merged_from", 0) if merged != null else -1), size.y,
			group_root.get_child_count() if is_instance_valid(group_root) else -1,
			str(group_root.mesh) if is_instance_valid(group_root) else "freed"])
	var rep2: Dictionary = DressMerge.merge_under(root)
	_check("K2 a second fold after a root strip is a no-op",
		int(rep2["groups"]) == 0 and int(rep2["stripped"]) == 0 and is_instance_valid(group_root)
		and group_root.get_child_count() == 2,
		"groups=%d stripped=%d" % [int(rep2["groups"]), int(rep2["stripped"])])


## L -- IMPORTED MODELS: a mounted GLB prop's parts carry authored names
## (`top`, `leg_fl`), and nothing reads those names after the mount, so
## merge_imported folds them per (parent, material, state). The default
## procedural door (merge_under) still treats a name as a reference handle.
func _section_l_imported_models() -> void:
	# L: three NAMED leaves sharing one material fold under merge_imported.
	var mat := StandardMaterial3D.new()
	var root := Node3D.new()
	get_root().add_child(root)
	for i in 3:
		_leaf(root, mat, Vector3(float(i), 0.0, 0.0), true)
	var rep: Dictionary = DressMerge.merge_imported(root)
	var merged := root.get_node_or_null("MergedDress0") as MeshInstance3D
	_check("L merge_imported folds named leaves sharing a material",
		int(rep["groups"]) == 1 and merged != null and int(merged.get_meta("merged_from", 0)) == 3
		and _meshes_under(root) == 1,
		"groups=%d merged_from=%s meshes=%d" % [int(rep["groups"]),
			str(merged.get_meta("merged_from", 0) if merged != null else -1), _meshes_under(root)])
	# L2: the SAME named leaves under the default door stay untouched.
	var mat2 := StandardMaterial3D.new()
	var root2 := Node3D.new()
	get_root().add_child(root2)
	for i in 3:
		_leaf(root2, mat2, Vector3(float(i), 0.0, 0.0), true)
	var rep2: Dictionary = DressMerge.merge_under(root2)
	_check("L2 merge_under still leaves named leaves untouched (the handle law)",
		int(rep2["groups"]) == 0 and _meshes_under(root2) == 3,
		"groups=%d meshes=%d" % [int(rep2["groups"]), _meshes_under(root2)])
	# L3: a skinned named mesh and a multi-surface named mesh never fold.
	var mat3 := StandardMaterial3D.new()
	var root3 := Node3D.new()
	get_root().add_child(root3)
	for i in 2:
		_leaf(root3, mat3, Vector3(float(i), 0.0, 0.0), true)
	var skinned := _leaf(root3, mat3, Vector3(0.0, 3.0, 0.0), true)
	skinned.skin = Skin.new()
	var multi := MeshInstance3D.new()
	multi.name = "AuthoredMultiSurface"
	var am := ArrayMesh.new()
	for s in 2:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		st.add_vertex(Vector3.ZERO)
		st.add_vertex(Vector3.RIGHT)
		st.add_vertex(Vector3.UP)
		st.commit(am)
		am.surface_set_material(s, mat3)
	multi.mesh = am
	root3.add_child(multi)
	var rep3: Dictionary = DressMerge.merge_imported(root3)
	_check("L3 a skinned or multi-surface named mesh is not folded by merge_imported",
		int(rep3["groups"]) == 1 and is_instance_valid(skinned) and skinned.skin != null
		and is_instance_valid(multi) and multi.mesh != null and _meshes_under(root3) == 3,
		"groups=%d meshes=%d skinned=%s multi=%s" % [int(rep3["groups"]), _meshes_under(root3),
			str(is_instance_valid(skinned)), str(is_instance_valid(multi))])
	# L4: a lone named leaf is below MIN_GROUP and stays.
	var mat4 := StandardMaterial3D.new()
	var root4 := Node3D.new()
	get_root().add_child(root4)
	var lone := _leaf(root4, mat4, Vector3.ZERO, true)
	var rep4: Dictionary = DressMerge.merge_imported(root4)
	_check("L4 a lone named leaf stays under merge_imported",
		int(rep4["groups"]) == 0 and is_instance_valid(lone) and _meshes_under(root4) == 1,
		"groups=%d meshes=%d" % [int(rep4["groups"]), _meshes_under(root4)])
