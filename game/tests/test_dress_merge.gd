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
##   L  MATERIAL SHARE (MaterialShare.dedupe_under): identical static
##      StandardMaterial3D states share ONE instance (most-used wins), and a
##      differing colour / roughness / emission / texture never shares; a
##      ShaderMaterial and a dynamic owner (`Glow`) keep their own material;
##      a MultiMesh override joins the share; a second pass is a no-op
##   M  SHADOW TRIM (MaterialShare.trim_shadow_casters): transparent, unshaded
##      and near-black emitter draws stop casting; solid stone keeps casting
##   O  MULTIMESH BATCH MERGE (DressMerge.batch_multimeshes): static
##      MultiMeshInstance3D parts sharing mesh + material + visual state merge
##      into one batch under the root; instance world transforms and colours
##      are preserved, wrappers and their metas stay, hidden / custom-data /
##      2D / differing-state batches never merge, and a second call is a no-op
##   P  IMPORTED MODELS: merge_imported folds NAMED leaves sharing a material
##      (a mounted GLB prop's parts are named and nothing reads them after the
##      mount); P2 the default merge_under still leaves the same named leaves
##      untouched (the handle law); P3 a skinned or multi-surface named mesh is
##      not folded; P4 a lone named leaf stays
## Run: godot --headless --path . --script res://tests/test_dress_merge.gd
extends SceneTree

const DressMerge = preload("res://core/world/dress_merge.gd")
const MaterialShare = preload("res://core/world/material_share.gd")

var _ok: bool = true


func _init() -> void:
	_section_a_to_f()
	_section_g_geometry()
	_section_h_visual_state()
	_section_i_idempotent()
	_section_j_culled()
	_section_k_visual_group_root()
	_section_l_material_share()
	_section_m_shadow_trim()
	_section_n_fold_leaves()
	_section_o_batch_multimeshes()
	_section_p_imported_models()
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


## P -- IMPORTED MODELS: a mounted GLB prop's parts carry authored names
## (`top`, `leg_fl`), and nothing reads those names after the mount, so
## merge_imported folds them per (parent, material, state). The default
## procedural door (merge_under) still treats a name as a reference handle.
func _section_p_imported_models() -> void:
	# P: three NAMED leaves sharing one material fold under merge_imported.
	var mat := StandardMaterial3D.new()
	var root := Node3D.new()
	get_root().add_child(root)
	for i in 3:
		_leaf(root, mat, Vector3(float(i), 0.0, 0.0), true)
	var rep: Dictionary = DressMerge.merge_imported(root)
	var merged := root.get_node_or_null("MergedDress0") as MeshInstance3D
	_check("P merge_imported folds named leaves sharing a material",
		int(rep["groups"]) == 1 and merged != null and int(merged.get_meta("merged_from", 0)) == 3
		and _meshes_under(root) == 1,
		"groups=%d merged_from=%s meshes=%d" % [int(rep["groups"]),
			str(merged.get_meta("merged_from", 0) if merged != null else -1), _meshes_under(root)])
	# P2: the SAME named leaves under the default door stay untouched.
	var mat2 := StandardMaterial3D.new()
	var root2 := Node3D.new()
	get_root().add_child(root2)
	for i in 3:
		_leaf(root2, mat2, Vector3(float(i), 0.0, 0.0), true)
	var rep2: Dictionary = DressMerge.merge_under(root2)
	_check("P2 merge_under still leaves named leaves untouched (the handle law)",
		int(rep2["groups"]) == 0 and _meshes_under(root2) == 3,
		"groups=%d meshes=%d" % [int(rep2["groups"]), _meshes_under(root2)])
	# P3: a skinned named mesh and a multi-surface named mesh never fold.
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
	_check("P3 a skinned or multi-surface named mesh is not folded by merge_imported",
		int(rep3["groups"]) == 1 and is_instance_valid(skinned) and skinned.skin != null
		and is_instance_valid(multi) and multi.mesh != null and _meshes_under(root3) == 3,
		"groups=%d meshes=%d skinned=%s multi=%s" % [int(rep3["groups"]), _meshes_under(root3),
			str(is_instance_valid(skinned)), str(is_instance_valid(multi))])
	# P4: a lone named leaf is below MIN_GROUP and stays.
	var mat4 := StandardMaterial3D.new()
	var root4 := Node3D.new()
	get_root().add_child(root4)
	var lone := _leaf(root4, mat4, Vector3.ZERO, true)
	var rep4: Dictionary = DressMerge.merge_imported(root4)
	_check("P4 a lone named leaf stays under merge_imported",
		int(rep4["groups"]) == 0 and is_instance_valid(lone) and _meshes_under(root4) == 1,
		"groups=%d meshes=%d" % [int(rep4["groups"]), _meshes_under(root4)])


## A plain static StandardMaterial3D for the share legs.
func _std_mat(col: Color, rough: float = 0.8) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	return m


## L -- MATERIAL SHARE: static draws holding identical-state copies of a
## StandardMaterial3D end up pointing at ONE live instance. The most-used
## instance is the representative; every differing property (colour,
## roughness, emission, texture identity) is a negative control; ShaderMaterial
## and dynamic owners (`Glow`) are refused.
func _section_l_material_share() -> void:
	# Two identical copies -> one instance; the first seen wins the tie.
	var root := Node3D.new()
	get_root().add_child(root)
	var m1 := _std_mat(Color(0.5, 0.2, 0.1))
	var m2 := _std_mat(Color(0.5, 0.2, 0.1))
	var a := _leaf(root, m1, Vector3(0.0, 0.0, 0.0))
	var b := _leaf(root, m2, Vector3(1.0, 0.0, 0.0))
	var rep: Dictionary = MaterialShare.dedupe_under(root)
	_check("L two identical static materials share one instance",
		int(rep["groups"]) == 1 and int(rep["replaced"]) == 1
		and int(rep["materials_before"]) == 2 and int(rep["materials_after"]) == 1
		and a.material_override == b.material_override
		and (a.material_override == m1 or a.material_override == m2),
		"groups=%d replaced=%d before=%d after=%d shared=%s rep=%s" % [int(rep["groups"]), int(rep["replaced"]),
			int(rep["materials_before"]), int(rep["materials_after"]),
			str(a.material_override == b.material_override),
			"m1" if a.material_override == m1 else "m2"])
	var rep2: Dictionary = MaterialShare.dedupe_under(root)
	_check("L2 a second share pass is a no-op (idempotent)",
		int(rep2["groups"]) == 0 and int(rep2["replaced"]) == 0,
		"groups=%d replaced=%d" % [int(rep2["groups"]), int(rep2["replaced"])])

	# Most-used rule: three draws with ONE copy beat one draw with another.
	var root_mu := Node3D.new()
	get_root().add_child(root_mu)
	var single := _std_mat(Color(0.3, 0.6, 0.9), 0.3)
	var popular := _std_mat(Color(0.3, 0.6, 0.9), 0.3)
	var one := _leaf(root_mu, single, Vector3.ZERO)
	for i in 3:
		_leaf(root_mu, popular, Vector3(float(i + 1), 0.0, 0.0))
	var rep_mu: Dictionary = MaterialShare.dedupe_under(root_mu)
	_check("L3 the most-used instance is the representative (a builder static stays itself)",
		int(rep_mu["groups"]) == 1 and int(rep_mu["replaced"]) == 1 and one.material_override == popular,
		"groups=%d replaced=%d single_now_popular=%s" % [int(rep_mu["groups"]), int(rep_mu["replaced"]),
			str(one.material_override == popular)])

	# Negative controls: every differing field keeps its own instance.
	var root_nc := Node3D.new()
	get_root().add_child(root_nc)
	var base := _std_mat(Color(0.4, 0.4, 0.4), 0.7)
	var diff_col := _std_mat(Color(0.41, 0.4, 0.4), 0.7)
	var diff_rough := _std_mat(Color(0.4, 0.4, 0.4), 0.71)
	var diff_em := _std_mat(Color(0.4, 0.4, 0.4), 0.7)
	diff_em.emission_enabled = true
	diff_em.emission = Color(0.9, 0.5, 0.2)
	var tex_a := GradientTexture1D.new()
	var tex_b := GradientTexture1D.new()
	var with_tex := _std_mat(Color(0.4, 0.4, 0.4), 0.7)
	with_tex.albedo_texture = tex_a
	var with_same_tex := _std_mat(Color(0.4, 0.4, 0.4), 0.7)
	with_same_tex.albedo_texture = tex_a
	var with_other_tex := _std_mat(Color(0.4, 0.4, 0.4), 0.7)
	with_other_tex.albedo_texture = tex_b
	var nc_a := _leaf(root_nc, base)
	var nc_col := _leaf(root_nc, diff_col, Vector3(1.0, 0.0, 0.0))
	var nc_rough := _leaf(root_nc, diff_rough, Vector3(2.0, 0.0, 0.0))
	var nc_em := _leaf(root_nc, diff_em, Vector3(3.0, 0.0, 0.0))
	var nc_tex := _leaf(root_nc, with_tex, Vector3(4.0, 0.0, 0.0))
	var nc_tex2 := _leaf(root_nc, with_same_tex, Vector3(5.0, 0.0, 0.0))
	var nc_tex3 := _leaf(root_nc, with_other_tex, Vector3(6.0, 0.0, 0.0))
	var rep_nc: Dictionary = MaterialShare.dedupe_under(root_nc)
	_check("L4 a differing colour / roughness / emission / texture never shares",
		int(rep_nc["groups"]) == 1 and int(rep_nc["replaced"]) == 1
		and nc_a.material_override == base and nc_col.material_override == diff_col
		and nc_rough.material_override == diff_rough and nc_em.material_override == diff_em
		and nc_tex.material_override == nc_tex2.material_override
		and (nc_tex.material_override == with_tex or nc_tex.material_override == with_same_tex)
		and nc_tex3.material_override == with_other_tex,
		"groups=%d replaced=%d col=%s rough=%s em=%s same_tex_shared=%s tex3_kept=%s" % [int(rep_nc["groups"]),
			int(rep_nc["replaced"]), str(nc_col.material_override == diff_col),
			str(nc_rough.material_override == diff_rough), str(nc_em.material_override == diff_em),
			str(nc_tex.material_override == nc_tex2.material_override),
			str(nc_tex3.material_override == with_other_tex)])

	# Non-Standard and dynamic owners keep their own materials.
	var root_dyn := Node3D.new()
	get_root().add_child(root_dyn)
	var shared := _std_mat(Color(0.2, 0.7, 0.3))
	var shared_copy := _std_mat(Color(0.2, 0.7, 0.3))
	var glow := _leaf(root_dyn, shared_copy, Vector3(1.0, 0.0, 0.0))
	glow.name = "Glow"
	_leaf(root_dyn, shared, Vector3(0.0, 0.0, 0.0))
	var sh1 := ShaderMaterial.new()
	var sh2 := ShaderMaterial.new()
	var sh_leaf := _leaf(root_dyn, sh1, Vector3(2.0, 0.0, 0.0))
	_leaf(root_dyn, sh2, Vector3(3.0, 0.0, 0.0))
	var rep_dyn: Dictionary = MaterialShare.dedupe_under(root_dyn)
	_check("L5 a dynamic owner (`Glow`) and ShaderMaterials keep their own materials",
		int(rep_dyn["replaced"]) == 0 and glow.material_override == shared_copy
		and int(rep_dyn["skipped_dynamic"]) == 1 and int(rep_dyn["skipped_nonstd"]) == 2
		and sh_leaf.material_override == sh1,
		"replaced=%d dynamic=%d nonstd=%d glow_kept=%s" % [int(rep_dyn["replaced"]),
			int(rep_dyn["skipped_dynamic"]), int(rep_dyn["skipped_nonstd"]),
			str(glow.material_override == shared_copy)])

	# A MultiMeshInstance3D override joins the share; a mesh-surface material is
	# replaced per node through a surface override (the shared Mesh is untouched).
	var root_mm := Node3D.new()
	get_root().add_child(root_mm)
	var mm_mat := _std_mat(Color(0.6, 0.3, 0.8))
	var mm_copy := _std_mat(Color(0.6, 0.3, 0.8))
	_leaf(root_mm, mm_mat, Vector3.ZERO)
	var mmi := MultiMeshInstance3D.new()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = BoxMesh.new()
	mm.instance_count = 2
	mmi.multimesh = mm
	mmi.material_override = mm_copy
	root_mm.add_child(mmi)
	var surf_mesh := BoxMesh.new()
	var surf_mat := _std_mat(Color(0.6, 0.3, 0.8))
	surf_mesh.surface_set_material(0, surf_mat)
	var surf_mi := MeshInstance3D.new()
	surf_mi.mesh = surf_mesh
	root_mm.add_child(surf_mi)
	var rep_mm: Dictionary = MaterialShare.dedupe_under(root_mm)
	_check("L6 a MultiMesh override and a mesh-surface material share the representative",
		int(rep_mm["groups"]) == 1 and int(rep_mm["replaced"]) == 2
		and mmi.material_override == surf_mi.get_active_material(0)
		and (mmi.material_override == mm_mat or mmi.material_override == mm_copy or mmi.material_override == surf_mat)
		and surf_mesh.surface_get_material(0) == surf_mat,
		"groups=%d replaced=%d shared=%s mesh_untouched=%s" % [int(rep_mm["groups"]),
			int(rep_mm["replaced"]),
			str(mmi.material_override == surf_mi.get_active_material(0)),
			str(surf_mesh.surface_get_material(0) == surf_mat)])


## M -- SHADOW TRIM: transparent, unshaded and near-black emitter draws stop
## casting; solid shaded stone and a bright emissive crystal keep casting;
## a ShaderMaterial draw and an already-OFF draw are left as authored.
func _section_m_shadow_trim() -> void:
	var root := Node3D.new()
	get_root().add_child(root)
	var clear := _std_mat(Color(0.8, 0.9, 0.95, 0.5))
	clear.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	clear.emission_enabled = true
	clear.emission = Color(0.8, 0.9, 0.95)
	var unshaded := _std_mat(Color(0.85, 0.9, 1.0))
	unshaded.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	unshaded.emission_enabled = true
	unshaded.emission = Color(0.85, 0.9, 1.0)
	var dark_emitter := _std_mat(Color(0.02, 0.02, 0.03))
	dark_emitter.emission_enabled = true
	dark_emitter.emission = Color(1.0, 0.7, 0.3)
	var stone := _std_mat(Color(0.5, 0.5, 0.48), 0.9)
	var crystal := _std_mat(Color(0.55, 0.95, 0.65), 1.0)
	crystal.emission_enabled = true
	crystal.emission = Color(0.55, 0.95, 0.65)
	crystal.emission_energy_multiplier = 1.4
	var m_clear := _leaf(root, clear)
	var m_unshaded := _leaf(root, unshaded, Vector3(1.0, 0.0, 0.0))
	var m_dark := _leaf(root, dark_emitter, Vector3(2.0, 0.0, 0.0))
	var m_stone := _leaf(root, stone, Vector3(3.0, 0.0, 0.0))
	var m_crystal := _leaf(root, crystal, Vector3(4.0, 0.0, 0.0))
	var m_shader := _leaf(root, ShaderMaterial.new(), Vector3(5.0, 0.0, 0.0))
	var m_already := _leaf(root, clear, Vector3(6.0, 0.0, 0.0))
	m_already.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# A glow strip handle (`Glow`) is light: it stops casting even though its
	# material is an opaque shaded bright emissive.
	var glow_mat := _std_mat(Color(0.8, 0.84, 0.95))
	glow_mat.emission_enabled = true
	glow_mat.emission = Color(0.8, 0.84, 0.95)
	glow_mat.emission_energy_multiplier = 0.4
	var m_glow := _leaf(root, glow_mat, Vector3(7.0, 0.0, 0.0))
	m_glow.name = "Glow"
	var mmi := MultiMeshInstance3D.new()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = BoxMesh.new()
	mm.instance_count = 1
	mmi.multimesh = mm
	mmi.material_override = clear
	root.add_child(mmi)
	var rep: Dictionary = MaterialShare.trim_shadow_casters(root)
	_check("M transparent, unshaded and near-black emitter draws stop casting shadows",
		m_clear.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		and m_unshaded.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		and m_dark.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		and mmi.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		and m_glow.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		and int(rep["turned_off"]) == 5,
		"turned_off=%d clear=%d unshaded=%d dark=%d multimesh=%d glow=%d" % [int(rep["turned_off"]),
			m_clear.cast_shadow, m_unshaded.cast_shadow, m_dark.cast_shadow, mmi.cast_shadow, m_glow.cast_shadow])
	_check("M2 solid stone, a bright emissive crystal and a ShaderMaterial draw keep casting",
		m_stone.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		and m_crystal.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		and m_shader.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		and int(rep["kept"]) == 3 and int(rep["already_off"]) == 1,
		"kept=%d already_off=%d stone=%d crystal=%d shader=%d" % [int(rep["kept"]),
			int(rep["already_off"]), m_stone.cast_shadow, m_crystal.cast_shadow, m_shader.cast_shadow])
	var rep2: Dictionary = MaterialShare.trim_shadow_casters(root)
	_check("M3 a second trim is a no-op (idempotent)",
		int(rep2["turned_off"]) == 0 and int(rep2["already_off"]) == 6,
		"turned_off=%d already_off=%d" % [int(rep2["turned_off"]), int(rep2["already_off"])])


## N -- CROSS-WRAPPER FOLD: a placed-detail tree holds one named wrapper per
## placed kind (`Flower42`, each carrying `dress_kind` / `dress_source`), and
## each wrapper holds one or two auto-named leaves of its own material (a
## bloom and a stem), so the per-parent fold in merge_under() sees a group of
## one per parent and never fires. fold_leaves() groups auto-named leaves
## ACROSS wrappers by (material, visual state), adds the merged node to the
## first member's wrapper (which keeps its name, meta and children) and
## re-bases the other wrappers' leaves through the common root.
func _section_n_fold_leaves() -> void:
	# N1: why fold_leaves exists -- two wrappers, one leaf each of the same
	# material: merge_under() folds nothing (the parent splits the group).
	var bloom := StandardMaterial3D.new()
	var stem := StandardMaterial3D.new()
	var root := Node3D.new()
	get_root().add_child(root)
	for nm in ["Flower0", "Flower1"]:
		var w := Node3D.new()
		w.name = nm
		w.set_meta("dress_kind", 1)
		w.set_meta("dress_source", "hub")
		root.add_child(w)
		_leaf(w, bloom)
	var per_parent: Dictionary = DressMerge.merge_under(root)
	_check("N1 the per-parent fold cannot fire when each wrapper holds one leaf",
		int(per_parent["groups"]) == 0 and _meshes_under(root) == 2,
		"groups=%d meshes=%d" % [int(per_parent["groups"]), _meshes_under(root)])
	# N2: the cross-wrapper fold: four leaves in two wrappers, two materials ->
	# two merged nodes under ONE wrapper; both wrappers keep their name + meta;
	# no new direct child of root appears.
	var root2 := Node3D.new()
	get_root().add_child(root2)
	var w0 := Node3D.new()
	w0.name = "Flower0"
	w0.position = Vector3(0.0, 0.0, 0.0)
	w0.set_meta("dress_kind", 1)
	w0.set_meta("dress_source", "hub")
	root2.add_child(w0)
	var w1 := Node3D.new()
	w1.name = "Flower1"
	w1.position = Vector3(10.0, 0.0, 0.0)
	w1.set_meta("dress_kind", 1)
	w1.set_meta("dress_source", "hub")
	root2.add_child(w1)
	_leaf(w0, bloom, Vector3.ZERO)
	_leaf(w0, stem, Vector3(0.0, 1.0, 0.0))
	_leaf(w1, bloom, Vector3(2.0, 0.0, 0.0))
	_leaf(w1, stem, Vector3(2.0, 1.0, 0.0))
	var rep: Dictionary = DressMerge.fold_leaves(root2)
	var merged_nodes: Array = []
	for wp in [w0, w1]:
		for c in wp.get_children():
			if c is MeshInstance3D and str(c.name).begins_with("MergedDress"):
				merged_nodes.append(c)
	var bloom_span := 0.0
	var stem_span := 0.0
	for mn in merged_nodes:
		var mi := mn as MeshInstance3D
		var sz: Vector3 = mi.mesh.get_aabb().size
		if mi.material_override == bloom:
			bloom_span = sz.x
		elif mi.material_override == stem:
			stem_span = sz.y
	_check("N2 four cross-wrapper leaves fold into two merged nodes in one wrapper, wrappers keep name + meta",
		int(rep["groups"]) == 2 and int(rep["meshes_before"]) == 4 and int(rep["meshes_after"]) == 2
		and int(rep["draws_saved"]) == 2 and int(rep["stripped"]) == 0 and int(rep["refused"]) == 0
		and merged_nodes.size() == 2 and _meshes_under(root2) == 2
		and root2.get_child_count() == 2
		and is_instance_valid(w0) and is_instance_valid(w1)
		and w0.get_parent() == root2 and w1.get_parent() == root2
		and int(w0.get_meta("dress_kind", -1)) == 1 and int(w1.get_meta("dress_kind", -1)) == 1
		and str(w0.get_meta("dress_source", "")) == "hub",
		"groups=%d before=%d after=%d saved=%d merged=%d meshes=%d root_kids=%d w0_meta=%s w1_meta=%s" % [
			int(rep["groups"]), int(rep["meshes_before"]), int(rep["meshes_after"]), int(rep["draws_saved"]),
			merged_nodes.size(), _meshes_under(root2), root2.get_child_count(),
			str(w0.get_meta("dress_kind", -1)), str(w1.get_meta("dress_kind", -1))])
	# N3: geometry parity -- the leaf from the far wrapper is re-based onto the
	# anchor wrapper: two 1 m boxes 12 m apart span 13 m in X (and stay 1 m in Y).
	_check("N3 cross-wrapper members keep their world offsets (bloom spans 12 m, stem stays 1 m tall)",
		absf(bloom_span - 13.0) < 0.01 and absf(stem_span - 1.0) < 0.01,
		"bloom_span_x=%.2f stem_span_y=%.2f" % [bloom_span, stem_span])
	# N4: idempotent + a named leaf never joins a group.
	var rep2: Dictionary = DressMerge.fold_leaves(root2)
	_check("N4 a second cross-wrapper fold is a no-op",
		int(rep2["groups"]) == 0 and int(rep2["draws_saved"]) == 0 and _meshes_under(root2) == 2,
		"groups=%d saved=%d meshes=%d" % [int(rep2["groups"]), int(rep2["draws_saved"]), _meshes_under(root2)])
	var root3 := Node3D.new()
	get_root().add_child(root3)
	var named_mat := StandardMaterial3D.new()
	var wn0 := Node3D.new()
	wn0.name = "Bush0"
	root3.add_child(wn0)
	var named_leaf := _leaf(wn0, named_mat, Vector3.ZERO, true)
	var wn1 := Node3D.new()
	wn1.name = "Bush1"
	root3.add_child(wn1)
	_leaf(wn1, named_mat, Vector3.ZERO)
	var rep3: Dictionary = DressMerge.fold_leaves(root3)
	_check("N5 a NAMED leaf is a handle and never joins a cross-wrapper group",
		int(rep3["groups"]) == 0 and is_instance_valid(named_leaf) and named_leaf.get_parent() == wn0
		and _meshes_under(root3) == 2,
		"groups=%d named_parent=%s meshes=%d" % [int(rep3["groups"]),
			str(named_leaf.get_parent() == wn0) if is_instance_valid(named_leaf) else "freed", _meshes_under(root3)])
	# N6: the visual state still splits the groups across wrappers: two culled
	# leaves (120 m) fold into one culled mesh that keeps the cull; a 60 m leaf
	# in another wrapper stays alone; a skinned leaf never folds.
	var root4 := Node3D.new()
	get_root().add_child(root4)
	var cull_mat := StandardMaterial3D.new()
	var wa := Node3D.new()
	wa.name = "Fern0"
	root4.add_child(wa)
	var wb := Node3D.new()
	wb.name = "Fern1"
	root4.add_child(wb)
	var wc := Node3D.new()
	wc.name = "Fern2"
	root4.add_child(wc)
	var fa := _leaf(wa, cull_mat, Vector3.ZERO)
	fa.visibility_range_end = 120.0
	var fb := _leaf(wb, cull_mat, Vector3(1.0, 0.0, 0.0))
	fb.visibility_range_end = 120.0
	var fc := _leaf(wc, cull_mat, Vector3(2.0, 0.0, 0.0))
	fc.visibility_range_end = 60.0
	var fake_skin := _leaf(wc, cull_mat, Vector3(3.0, 0.0, 0.0))
	fake_skin.skin = Skin.new()
	var rep4: Dictionary = DressMerge.fold_leaves(root4)
	var culled_merged: MeshInstance3D = null
	for c in root4.get_children():
		for k in c.get_children():
			if k is MeshInstance3D and str(k.name).begins_with("MergedDress"):
				culled_merged = k as MeshInstance3D
	_check("N6 cull state splits cross-wrapper groups; the skinned and the odd-cull leaves survive",
		int(rep4["groups"]) == 1 and int(rep4["meshes_before"]) == 2
		and culled_merged != null and is_equal_approx(culled_merged.visibility_range_end, 120.0)
		and int(culled_merged.get_meta("merged_from", 0)) == 2
		and is_instance_valid(fc) and fc.get_parent() == wc and is_equal_approx(fc.visibility_range_end, 60.0)
		and is_instance_valid(fake_skin) and fake_skin.skin != null
		and _meshes_under(root4) == 3,
		"groups=%d before=%d merged_from=%s end=%.0f odd=%s skin=%s meshes=%d" % [int(rep4["groups"]),
			int(rep4["meshes_before"]), str(culled_merged.get_meta("merged_from", 0) if culled_merged != null else -1),
			culled_merged.visibility_range_end if culled_merged != null else -1.0,
			str(is_instance_valid(fc)), str(is_instance_valid(fake_skin)), _meshes_under(root4)])


## O -- MULTIMESH BATCH MERGE: the placed-detail wrappers hold one or two
## static MultiMeshInstance3D parts each (a log cylinder and a moss sphere, a
## grass blade and its plume), one instance apiece, so a 30-wrapper skirt is
## 30-48 tiny batches that share two or three meshes. batch_multimeshes()
## merges the parts that draw the same mesh with the same material and state
## into one batch under the root; the wrapper keeps its name and meta.
func _mmi_leaf(parent: Node, mesh: Mesh, mat: Material, positions: Array,
		colors: Array = [], box_scale: Vector3 = Vector3.ONE) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = not colors.is_empty()
	mm.mesh = mesh
	mm.instance_count = positions.size()
	for i in range(positions.size()):
		mm.set_instance_transform(i, Transform3D(Basis().scaled(box_scale), positions[i] as Vector3))
		if mm.use_colors:
			mm.set_instance_color(i, colors[i] as Color)
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = mat
	parent.add_child(mmi)
	return mmi


func _mmis_under(root: Node) -> Array:
	var out: Array = []
	var stack: Array = [root]
	while not stack.is_empty():
		var c: Node = stack.pop_back()
		if c is MultiMeshInstance3D:
			out.append(c)
		for k in c.get_children():
			stack.append(k)
	return out


func _mmi_world_keys(mmis: Array) -> Array:
	var out: Array = []
	for m in mmis:
		var mmi := m as MultiMeshInstance3D
		var mm: MultiMesh = mmi.multimesh
		for i in range(mm.instance_count):
			var w: Vector3 = (mmi.global_transform * mm.get_instance_transform(i)).origin
			var c: Color = mm.get_instance_color(i) if mm.use_colors else Color.WHITE
			out.append("%.3f,%.3f,%.3f|%.3f,%.3f,%.3f" % [w.x, w.y, w.z, c.r, c.g, c.b])
	out.sort()
	return out


func _section_o_batch_multimeshes() -> void:
	# O1: two wrappers x two shared parts -> two merged batches under the root.
	var log_mesh := BoxMesh.new()
	var moss_mesh := BoxMesh.new()
	var log_mat := StandardMaterial3D.new()
	var root := Node3D.new()
	root.position = Vector3(5.0, 2.0, -3.0)
	root.rotation_degrees = Vector3(0.0, 30.0, 0.0)
	get_root().add_child(root)
	var w0 := Node3D.new()
	w0.name = "Log0"
	w0.set_meta("dress_kind", 11)
	w0.set_meta("dress_source", "hub")
	root.add_child(w0)
	var w1 := Node3D.new()
	w1.name = "Log1"
	w1.position = Vector3(10.0, 0.0, 0.0)
	w1.set_meta("dress_kind", 11)
	w1.set_meta("dress_source", "hub")
	root.add_child(w1)
	var col_a := Color(0.30, 0.22, 0.14)
	var col_b := Color(0.22, 0.34, 0.15)
	_mmi_leaf(w0, log_mesh, log_mat, [Vector3(0.5, 0.0, 0.0)], [col_a], Vector3(1.0, 1.0, 2.0))
	_mmi_leaf(w0, moss_mesh, log_mat, [Vector3(0.0, 1.0, 0.0)], [col_b])
	_mmi_leaf(w1, log_mesh, log_mat, [Vector3(0.5, 0.0, 0.0)], [col_a], Vector3(1.0, 1.0, 2.0))
	_mmi_leaf(w1, moss_mesh, log_mat, [Vector3(0.0, 1.0, 0.0)], [col_b])
	var before_keys: Array = _mmi_world_keys(_mmis_under(root))
	var rep: Dictionary = DressMerge.batch_multimeshes(root)
	var mmis: Array = _mmis_under(root)
	var after_keys: Array = _mmi_world_keys(mmis)
	_check("O1 two wrappers x two shared MMI parts merge into two batches under the root (receipt)",
		int(rep["before"]) == 4 and int(rep["after"]) == 2 and int(rep["draws_saved"]) == 2
		and int(rep["merged_groups"]) == 2 and int(rep["batched"]) == 4 and int(rep["skipped"]) == 0
		and mmis.size() == 2,
		"before=%d after=%d saved=%d groups=%d batched=%d skipped=%d mmis=%d" % [int(rep["before"]),
			int(rep["after"]), int(rep["draws_saved"]), int(rep["merged_groups"]), int(rep["batched"]),
			int(rep["skipped"]), mmis.size()])
	var all_direct: bool = true
	var counts_ok: bool = true
	var meta_ok: bool = true
	for m in mmis:
		var mmi := m as MultiMeshInstance3D
		if mmi.get_parent() != root:
			all_direct = false
		if mmi.multimesh == null or mmi.multimesh.instance_count != 2:
			counts_ok = false
		if not mmi.has_meta("dress_batched") or not mmi.has_meta("batched_from") or mmi.custom_aabb.size == Vector3.ZERO:
			meta_ok = false
	_check("O2 merged batches sit under the root with 2 instances each, metas and a custom AABB",
		all_direct and counts_ok and meta_ok,
		"direct=%s counts=%s meta=%s" % [str(all_direct), str(counts_ok), str(meta_ok)])
	_check("O3 every instance keeps its world transform and colour (root + wrappers non-identity)",
		before_keys == after_keys,
		"before=%s after=%s" % [str(before_keys), str(after_keys)])
	_check("O4 wrappers keep their names and metas (only the MMI children moved)",
		is_instance_valid(w0) and is_instance_valid(w1) and w0.get_parent() == root and w1.get_parent() == root
		and w0.get_child_count() == 0 and w1.get_child_count() == 0
		and int(w0.get_meta("dress_kind", -1)) == 11 and str(w1.get_meta("dress_source", "")) == "hub",
		"w0_kids=%d w1_kids=%d w0_meta=%s w1_meta=%s" % [
			w0.get_child_count() if is_instance_valid(w0) else -1,
			w1.get_child_count() if is_instance_valid(w1) else -1,
			str(w0.get_meta("dress_kind", -1) if is_instance_valid(w0) else -1),
			str(w1.get_meta("dress_source", "") if is_instance_valid(w1) else "")])
	# O5: idempotent -- the merged batches carry dress_batched and are left
	# alone; the singletons stay singletons; nothing is saved the second time.
	var rep2: Dictionary = DressMerge.batch_multimeshes(root)
	_check("O5 a second batch pass merges nothing (idempotent)",
		int(rep2["merged_groups"]) == 0 and int(rep2["draws_saved"]) == 0 and _mmis_under(root).size() == 2,
		"groups=%d saved=%d mmis=%d" % [int(rep2["merged_groups"]), int(rep2["draws_saved"]), _mmis_under(root).size()])

	# O6: negative controls -- state, colours, visibility and format split groups.
	var root2 := Node3D.new()
	get_root().add_child(root2)
	var box2 := BoxMesh.new()
	var m2 := StandardMaterial3D.new()
	var m_layer := StandardMaterial3D.new()
	var m_shadow := StandardMaterial3D.new()
	# Two plain uncoloured batches merge into one; two coloured ones into
	# another; a coloured and a plain one never share (use_colors is in the key).
	_mmi_leaf(root2, box2, m2, [Vector3(0.0, 0.0, 0.0)])
	_mmi_leaf(root2, box2, m2, [Vector3(1.0, 0.0, 0.0)])
	_mmi_leaf(root2, box2, m2, [Vector3(2.0, 0.0, 0.0)], [Color(0.9, 0.1, 0.1)])
	_mmi_leaf(root2, box2, m2, [Vector3(3.0, 0.0, 0.0)], [Color(0.1, 0.9, 0.1)])
	# Differing layers and shadow flags: never merged (each own material, so
	# the two negative pairs cannot pair with each other).
	var layer_a := _mmi_leaf(root2, box2, m_layer, [Vector3(4.0, 0.0, 0.0)])
	layer_a.layers = 1
	var layer_b := _mmi_leaf(root2, box2, m_layer, [Vector3(5.0, 0.0, 0.0)])
	layer_b.layers = 2
	var sh_a := _mmi_leaf(root2, box2, m_shadow, [Vector3(6.0, 0.0, 0.0)])
	sh_a.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	var sh_b := _mmi_leaf(root2, box2, m_shadow, [Vector3(7.0, 0.0, 0.0)])
	sh_b.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Hidden, custom-data and 2D formats are skipped (not merged, not freed).
	var hidden := _mmi_leaf(root2, box2, m2, [Vector3(8.0, 0.0, 0.0)])
	hidden.visible = false
	var custom := MultiMeshInstance3D.new()
	var cmm := MultiMesh.new()
	cmm.transform_format = MultiMesh.TRANSFORM_3D
	cmm.use_custom_data = true
	cmm.mesh = box2
	cmm.instance_count = 1
	cmm.set_instance_transform(0, Transform3D.IDENTITY)
	custom.multimesh = cmm
	custom.material_override = m2
	root2.add_child(custom)
	var flat := MultiMeshInstance3D.new()
	var fmm := MultiMesh.new()
	fmm.transform_format = MultiMesh.TRANSFORM_2D
	fmm.mesh = box2
	fmm.instance_count = 1
	fmm.set_instance_transform_2d(0, Transform2D.IDENTITY)
	flat.multimesh = fmm
	flat.material_override = m2
	root2.add_child(flat)
	var rep3: Dictionary = DressMerge.batch_multimeshes(root2)
	var plain_mm: MultiMesh = null
	var tint_mm: MultiMesh = null
	for m in _mmis_under(root2):
		var mmi := m as MultiMeshInstance3D
		if not mmi.has_meta("dress_batched"):
			continue
		if mmi.multimesh.use_colors:
			tint_mm = mmi.multimesh
		else:
			plain_mm = mmi.multimesh
	_check("O6 coloured and uncoloured batches never share; differing state / material never merges",
		int(rep3["merged_groups"]) == 2 and int(rep3["batched"]) == 4 and plain_mm != null and tint_mm != null
		and not plain_mm.use_colors and tint_mm.use_colors
		and plain_mm.instance_count == 2 and tint_mm.instance_count == 2
		and is_instance_valid(layer_a) and is_instance_valid(layer_b)
		and is_instance_valid(sh_a) and is_instance_valid(sh_b),
		"groups=%d batched=%d plain=%s tint=%s" % [int(rep3["merged_groups"]), int(rep3["batched"]),
			str(plain_mm != null), str(tint_mm != null)])
	_check("O7 hidden / custom-data / 2D-format batches are skipped and stay in place",
		int(rep3["skipped"]) == 3 and is_instance_valid(hidden) and not hidden.visible
		and is_instance_valid(custom) and custom.multimesh.use_custom_data
		and is_instance_valid(flat) and flat.multimesh.transform_format == MultiMesh.TRANSFORM_2D,
		"skipped=%d hidden=%s custom=%s flat=%s" % [int(rep3["skipped"]), str(is_instance_valid(hidden)),
			str(is_instance_valid(custom)), str(is_instance_valid(flat))])
	_check("O8 receipt: before 8 eligible batches (4 merged + 4 singletons) -> 6 after, 2 draws saved",
		int(rep3["before"]) == 8 and int(rep3["after"]) == 6 and int(rep3["draws_saved"]) == 2,
		"before=%d after=%d saved=%d" % [int(rep3["before"]), int(rep3["after"]), int(rep3["draws_saved"])])
