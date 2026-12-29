## DressMerge -- fold a static dress tree's primitives into one mesh per material.
##
## The world dress (a vessel's hull and rigging, the atoll's crystals and braziers,
## a beacon, a landmark) is built from many small primitives: a ship is ~340
## boxes and cylinders, the atoll dress ~700. Each is its own MeshInstance3D, so
## the cost is DRAW CALLS -- and measured on the boot seat, 4,110 of the globe's
## 5,189 unskinned meshes sit in 4,066 DISTINCT (mesh, material) groups, i.e. a
## MultiMesh per prop would batch nothing (only 51 meshes share a mesh+material).
## The merge is therefore GEOMETRY, not instancing: every leaf that shares a
## material is appended into one ArrayMesh, so a ship becomes one draw per
## material instead of one per plank.
##
## The rules that keep it safe, each a gate in `test_dress_merge`:
##   - a NAMED node is a reference handle (`RunnerAwning`, `BrazierProng2`,
##     `RingStoneCap5` are found by name in tests and by dress code), so only
##     auto-named leaves (`@MeshInstance3D@N`) are folded; an IMPORTED static
##     model tree (a mounted GLB prop or house body) is the one exception:
##     its parts carry authored names (`top`, `leg_fl`) that nothing reads
##     after the mount, so `merge_imported` folds named leaves too. The two
##     doors share one fold body; every other rule below is the same for both;
##   - a skinned mesh is an animated body part -- not dress;
##   - a multi-surface mesh (not a dress primitive) stays alone;
##   - a node with children: when it is an auto-named MeshInstance3D whose
##     children are ALL MeshInstance3D it is a VISUAL group root -- its own mesh
##     folds like a leaf and the node stays as an empty root holding its
##     children. A node with any other child (a collider host, an Area3D, a
##     script host) is left untouched;
##   - VISUAL STATE IS PART OF THE GROUP KEY: layers (BODY_LAYER is the camera
##     fill light), GI mode, visible, shadow flag and the visibility range
##     (begin/end + margins + fade mode). A mesh with its own draw-call cull
##     (`visibility_range_end`) therefore folds only with members carrying the
##     SAME cull range, and a mixed-layer group splits into one merged draw per
##     state instead of refusing the whole group or losing a member's state.
##     The merged node copies the host's state.
##
## The fold threshold is 2: a PAIR of same-material leaves is two draws for the
## same geometry, so it folds into one; only a lone leaf (a group of 1) stays.
extends RefCounted

const MIN_GROUP: int = 2


## Fold every auto-named static leaf under `root` into one mesh per
## (parent, material, visual state). Returns
## {"groups", "meshes_before", "meshes_after", "draws_saved", "refused", "stripped"}.
## Procedural dress door: a NAMED leaf is a reference handle and stays.
static func merge_under(root: Node, min_group: int = MIN_GROUP) -> Dictionary:
	return _merge_tree(root, min_group, false)


## Fold an IMPORTED static model tree (a mounted GLB prop or house body) into
## one mesh per (parent, material, visual state). Imported parts carry real
## names (`top`, `leg_fl`, ...) and nothing reads them after the mount, so
## named leaves fold here -- the opposite of `merge_under`, where a name is a
## reference handle. Skinned meshes, multi-surface meshes, collider hosts and
## visual state keep the same law as `merge_under`.
static func merge_imported(root: Node, min_group: int = MIN_GROUP) -> Dictionary:
	return _merge_tree(root, min_group, true)


static func _merge_tree(root: Node, min_group: int, include_named: bool) -> Dictionary:
	var report: Dictionary = {"groups": 0, "meshes_before": 0, "meshes_after": 0, "draws_saved": 0, "refused": 0, "stripped": 0}
	if root == null:
		return report
	var by_key: Dictionary = {}
	var stack: Array = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for c in n.get_children():
			stack.append(c)
		if n == root or not (n is MeshInstance3D):
			continue
		var mi := n as MeshInstance3D
		if not _is_mergeable_mesh(mi):
			continue
		var strip: bool = false
		if mi.get_child_count() > 0:
			if not _is_visual_group(mi):
				continue
			strip = true
		if not include_named and not String(mi.name).begins_with("@"):
			continue
		var mat: Material = _material_of(mi)
		var parent: Node = mi.get_parent()
		if parent == null:
			continue
		# Key on (parent, material, visual state), not material alone: one
		# material is used all over a vessel, so a material-wide fold would move
		# `Hull`'s planks under whichever group happened to be first and leave
		# `Hull` empty -- a named group a reader is entitled to find populated.
		# The state in the key keeps a cull or a layer set with its own members.
		var key: String = "%d|%d|%s" % [parent.get_instance_id(), mat.get_instance_id(), _state_key(mi)]
		if not by_key.has(key):
			by_key[key] = {"material": mat, "members": [], "strip": [], "anchor": parent}
		(by_key[key]["members"] as Array).append(mi)
		if strip:
			(by_key[key]["strip"] as Array).append(mi)
	for key in by_key.keys():
		var group: Dictionary = by_key[key]
		var members: Array = group["members"]
		if members.size() < min_group:
			continue
		# Fold IN PLACE: the merged node joins the group's own parent, so the dress
		# tree keeps its shape (a `HullDetail` still holds its hull, as one mesh).
		# Parenting every fold at the merge root emptied the named groups, which a
		# reader -- and a test -- is entitled to find populated.
		var anchor: Node = group.get("anchor")
		if anchor == null or not is_instance_valid(anchor):
			anchor = root
		var host: MeshInstance3D = members[0] as MeshInstance3D
		var merged: ArrayMesh = _merge(members, anchor)
		if merged == null:
			report["refused"] = int(report["refused"]) + 1
			continue
		var out := MeshInstance3D.new()
		out.name = "MergedDress%d" % int(report["groups"])
		out.mesh = merged
		out.material_override = group["material"]
		_copy_state(host, out)
		out.set_meta("merged_from", members.size())
		anchor.add_child(out)
		var strip_list: Array = group["strip"]
		for m in members:
			if not is_instance_valid(m):
				continue
			if strip_list.has(m):
				# A visual group root keeps its children; only its own dress
				# mesh joins the fold (a second pass skips it: mesh == null).
				(m as MeshInstance3D).mesh = null
				(m as MeshInstance3D).material_override = null
				report["stripped"] = int(report["stripped"]) + 1
			else:
				m.free()
		report["groups"] = int(report["groups"]) + 1
		report["meshes_before"] = int(report["meshes_before"]) + members.size()
		report["meshes_after"] = int(report["meshes_after"]) + 1
	report["draws_saved"] = int(report["meshes_before"]) - int(report["meshes_after"])
	return report


## Fold auto-named static leaves ACROSS their wrapper parents, under one root.
##
## A placed-detail tree (`PlazaSkirt`, `BiomeLandmarkDress`, `ShoreTideline`)
## holds one named wrapper per placed kind (`Flower42`, `Mushroom37`, ...; the
## `dress_kind` / `dress_source` meta carrier), and each wrapper holds one or
## two auto-named leaves of its own material (a bloom and a stem), so the
## per-parent fold in `merge_under()` never fires: every (parent, material)
## group has one member. This pass groups every auto-named leaf under `root`
## by (material, visual state) regardless of which wrapper holds it, folds
## each group into one mesh, and adds the merged node to the FIRST member's
## parent: that wrapper keeps its place, name, meta and children. The merged
## node's transform is re-based onto the anchor through the common `root`, so
## leaves taken from OTHER wrappers land where they were. The leaf rules are
## the same as `merge_under()`: auto-named single-surface static mesh only,
## skinned and collider-host leaves never fold, and the visual state (layers,
## GI mode, visible, shadow flag, visibility range) splits the groups.
## Returns {"groups", "meshes_before", "meshes_after", "draws_saved",
## "refused", "stripped"}.
static func fold_leaves(root: Node, min_group: int = MIN_GROUP) -> Dictionary:
	var report: Dictionary = {"groups": 0, "meshes_before": 0, "meshes_after": 0, "draws_saved": 0, "refused": 0, "stripped": 0}
	if root == null:
		return report
	var by_key: Dictionary = {}
	var stack: Array = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for c in n.get_children():
			stack.append(c)
		if n == root or not (n is MeshInstance3D):
			continue
		var mi := n as MeshInstance3D
		if not _is_mergeable_mesh(mi):
			continue
		var strip: bool = false
		if mi.get_child_count() > 0:
			if not _is_visual_group(mi):
				continue
			strip = true
		if not String(mi.name).begins_with("@"):
			continue
		var mat: Material = _material_of(mi)
		if mat == null or mi.get_parent() == null:
			continue
		# Key on (material, visual state) only: the wrapper parent is what
		# this pass folds ACROSS, so it must not split the group.
		var key: String = "%d|%s" % [mat.get_instance_id(), _state_key(mi)]
		if not by_key.has(key):
			by_key[key] = {"material": mat, "members": [], "strip": []}
		(by_key[key]["members"] as Array).append(mi)
		if strip:
			(by_key[key]["strip"] as Array).append(mi)
	for key in by_key.keys():
		var group: Dictionary = by_key[key]
		var members: Array = group["members"]
		if members.size() < min_group:
			continue
		var host: MeshInstance3D = members[0] as MeshInstance3D
		var anchor: Node = host.get_parent()
		if anchor == null or not is_instance_valid(anchor):
			anchor = root
		var merged: ArrayMesh = _merge_in(members, anchor, root)
		if merged == null:
			report["refused"] = int(report["refused"]) + 1
			continue
		var out := MeshInstance3D.new()
		out.name = "MergedDress%d" % int(report["groups"])
		out.mesh = merged
		out.material_override = group["material"]
		_copy_state(host, out)
		out.set_meta("merged_from", members.size())
		anchor.add_child(out)
		var strip_list: Array = group["strip"]
		for m in members:
			if not is_instance_valid(m):
				continue
			if strip_list.has(m):
				(m as MeshInstance3D).mesh = null
				(m as MeshInstance3D).material_override = null
				report["stripped"] = int(report["stripped"]) + 1
			else:
				m.free()
		report["groups"] = int(report["groups"]) + 1
		report["meshes_before"] = int(report["meshes_before"]) + members.size()
		report["meshes_after"] = int(report["meshes_after"]) + 1
	report["draws_saved"] = int(report["meshes_before"]) - int(report["meshes_after"])
	return report


## Merge static MultiMeshInstance3D leaves that draw the SAME mesh with the
## SAME material into ONE batch per (mesh, material, state).
##
## The placed-detail dress trees (`PlazaSkirt`, `BiomeLandmarkDress`,
## `ShoreTideline`) hold one named wrapper per placed kind and each wrapper
## holds one or two MultiMeshInstance3D parts of its own mesh (a `Log` cylinder
## and a `LogMoss` sphere, a `DryGrass` blade and a `DryGrassPlume`), one
## instance each: so a 30-wrapper skirt is 30-48 tiny batches that all share
## two or three meshes. This pass groups every mergeable MultiMeshInstance3D
## under `root` by (mesh instance id, material ids, visual state), builds ONE
## `DressBatch<n>` MultiMeshInstance3D under `root` per group of at least
## `min_group` members, re-expresses every instance transform in the new
## node's space through the common `root` (so instances land where they were),
## copies instance colours and the host's visual state, and frees the source
## MMI nodes. Wrapper nodes STAY with their name and `dress_kind` /
## `dress_source` metas -- only their MultiMeshInstance3D children move.
##
## The key is conservative: hidden nodes, non-3D transform formats,
## custom-data instances, nodes with different meshes / materials / layers /
## shadow flag / visibility range / cull flags never share a batch, and
## coloured vs uncoloured batches stay apart. A node already carrying the
## `dress_batched` meta is left alone, so a second call merges nothing.
## Returns {"before", "after", "draws_saved", "merged_groups", "batched",
## "skipped"} where `before` counts the eligible source batches and `after`
## the batches left (singletons + merged ones).
static func batch_multimeshes(root: Node, min_group: int = MIN_GROUP) -> Dictionary:
	var report: Dictionary = {"before": 0, "after": 0, "draws_saved": 0, "merged_groups": 0, "batched": 0, "skipped": 0}
	if root == null:
		return report
	var groups: Dictionary = {}
	var stack: Array = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for c in n.get_children():
			stack.append(c)
		if n == root or not (n is MultiMeshInstance3D):
			continue
		var mmi := n as MultiMeshInstance3D
		if mmi.has_meta("dress_batched"):
			continue
		var key: String = _batch_key(mmi)
		if key.is_empty():
			report["skipped"] = int(report["skipped"]) + 1
			continue
		report["before"] = int(report["before"]) + 1
		if not groups.has(key):
			groups[key] = {"members": [], "host": mmi}
		(groups[key]["members"] as Array).append(mmi)
	for key in groups.keys():
		var members: Array = groups[key]["members"]
		if members.size() < min_group:
			continue
		var host: MultiMeshInstance3D = groups[key]["host"]
		var host_mm: MultiMesh = host.multimesh
		var mesh: Mesh = host_mm.mesh
		var total: int = 0
		for m in members:
			total += _batch_count((m as MultiMeshInstance3D).multimesh)
		if total <= 0:
			report["skipped"] = int(report["skipped"]) + members.size()
			continue
		var out := MultiMeshInstance3D.new()
		out.name = "DressBatch%d" % int(report["merged_groups"])
		root.add_child(out)
		var inv: Transform3D = _rel_to(out, root).affine_inverse()
		var merged_mm := MultiMesh.new()
		merged_mm.transform_format = MultiMesh.TRANSFORM_3D
		merged_mm.use_colors = host_mm.use_colors
		merged_mm.mesh = mesh
		merged_mm.instance_count = total
		var write: int = 0
		var union_aabb := AABB()
		var has_aabb: bool = false
		for m in members:
			var src := m as MultiMeshInstance3D
			var smm: MultiMesh = src.multimesh
			var src_rel: Transform3D = inv * _rel_to(src, root)
			var count: int = _batch_count(smm)
			for i in range(count):
				var xf: Transform3D = src_rel * smm.get_instance_transform(i)
				merged_mm.set_instance_transform(write, xf)
				if merged_mm.use_colors:
					merged_mm.set_instance_color(write, smm.get_instance_color(i))
				var box: AABB = xf * mesh.get_aabb()
				if not has_aabb:
					union_aabb = box
					has_aabb = true
				else:
					union_aabb = union_aabb.merge(box)
				write += 1
		merged_mm.visible_instance_count = total
		out.multimesh = merged_mm
		_copy_batch_state(host, out)
		if has_aabb:
			out.custom_aabb = union_aabb.grow(0.05)
		out.set_meta("dress_batched", total)
		out.set_meta("batched_from", members.size())
		for m in members:
			if is_instance_valid(m):
				m.free()
		report["merged_groups"] = int(report["merged_groups"]) + 1
		report["batched"] = int(report["batched"]) + members.size()
	report["after"] = int(report["before"]) - int(report["batched"]) + int(report["merged_groups"])
	report["draws_saved"] = int(report["before"]) - int(report["after"])
	return report


## The strict batch key of one static MultiMeshInstance3D: empty string when
## the node is not a merge candidate (hidden, no mesh, not 3D transforms,
## custom-data instances). Everything the merged node must reproduce
## (mesh, material ids, colour use, visual state) is part of the key.
static func _batch_key(mmi: MultiMeshInstance3D) -> String:
	var mm: MultiMesh = mmi.multimesh
	if mm == null or mm.mesh == null:
		return ""
	if not mmi.visible:
		return ""
	if mm.transform_format != MultiMesh.TRANSFORM_3D or mm.use_custom_data:
		return ""
	if _batch_count(mm) <= 0:
		return ""
	var mesh: Mesh = mm.mesh
	var mat_key: String = "-"
	if mmi.material_override != null:
		mat_key = "o%d" % mmi.material_override.get_instance_id()
	else:
		var parts: Array = []
		for i in mesh.get_surface_count():
			var m: Material = mesh.surface_get_material(i)
			parts.append(str(m.get_instance_id()) if m != null else "-")
		mat_key = "s" + ",".join(parts)
	return "%d|%s|%d|%d|%d|%d|%d|%.4f|%.4f|%.4f|%.4f|%.4f|%d|%d" % [
		mesh.get_instance_id(), mat_key, int(mm.use_colors),
		mmi.cast_shadow, mmi.layers, mmi.gi_mode,
		int(mmi.ignore_occlusion_culling), mmi.extra_cull_margin,
		mmi.visibility_range_begin, mmi.visibility_range_begin_margin,
		mmi.visibility_range_end, mmi.visibility_range_end_margin,
		mmi.visibility_range_fade_mode, int(mmi.visible)]


## How many instances of one source batch are visible (a negative
## `visible_instance_count` means all of them).
static func _batch_count(mm: MultiMesh) -> int:
	if mm == null:
		return 0
	var all_n: int = mm.instance_count
	var vis: int = mm.visible_instance_count
	if vis < 0 or vis > all_n:
		return all_n
	return vis


## Copy the host batch's draw state onto the merged node (the same fields the
## key compared).
static func _copy_batch_state(host: MultiMeshInstance3D, out: MultiMeshInstance3D) -> void:
	out.visible = host.visible
	out.material_override = host.material_override
	out.cast_shadow = host.cast_shadow
	out.layers = host.layers
	out.gi_mode = host.gi_mode
	out.ignore_occlusion_culling = host.ignore_occlusion_culling
	out.extra_cull_margin = host.extra_cull_margin
	out.visibility_range_begin = host.visibility_range_begin
	out.visibility_range_begin_margin = host.visibility_range_begin_margin
	out.visibility_range_end = host.visibility_range_end
	out.visibility_range_end_margin = host.visibility_range_end_margin
	out.visibility_range_fade_mode = host.visibility_range_fade_mode


## A static single-surface mesh with a material. Cull range and child count are
## NOT judged here: the cull lives in `_state_key`, and the child count is
## judged by `_is_visual_group` (a collider host is not dress).
static func _is_mergeable_mesh(mi: MeshInstance3D) -> bool:
	if mi.skin != null or mi.mesh == null:
		return false
	if mi.mesh.get_surface_count() != 1:
		return false
	return _material_of(mi) != null


## A node with children may still contribute its own mesh when it is a pure
## visual group: every child is a MeshInstance3D (the children themselves fold
## in their own parent group or stay). Anything else -- a collider, an Area3D,
## a script host -- keeps its host mesh untouched.
static func _is_visual_group(mi: MeshInstance3D) -> bool:
	if mi.get_child_count() == 0:
		return false
	for c in mi.get_children():
		if not (c is MeshInstance3D):
			return false
	return true


static func _material_of(mi: MeshInstance3D) -> Material:
	if mi.material_override != null:
		return mi.material_override
	if mi.mesh != null and mi.mesh.get_surface_count() == 1:
		return mi.mesh.surface_get_material(0)
	return null


## The visual state a merged node must reproduce exactly. Two meshes fold
## together only when every field here is equal.
static func _state_key(mi: MeshInstance3D) -> String:
	return "%d|%d|%d|%d|%.4f|%.4f|%.4f|%.4f|%d" % [
		mi.layers, mi.gi_mode, int(mi.visible), mi.cast_shadow,
		mi.visibility_range_begin, mi.visibility_range_begin_margin,
		mi.visibility_range_end, mi.visibility_range_end_margin,
		mi.visibility_range_fade_mode]


static func _copy_state(host: MeshInstance3D, out: MeshInstance3D) -> void:
	out.layers = host.layers
	out.gi_mode = host.gi_mode
	out.visible = host.visible
	out.cast_shadow = host.cast_shadow
	out.visibility_range_begin = host.visibility_range_begin
	out.visibility_range_begin_margin = host.visibility_range_begin_margin
	out.visibility_range_end = host.visibility_range_end
	out.visibility_range_end_margin = host.visibility_range_end_margin
	out.visibility_range_fade_mode = host.visibility_range_fade_mode


## Compose each member's transform up to `root` (the builders may run before the
## tree is entered, so global_transform is not available), then append the
## geometry into one surface.
static func _merge(members: Array, root: Node) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var appended: int = 0
	for m in members:
		var mi := m as MeshInstance3D
		if mi.mesh == null or mi.mesh.get_surface_count() != 1:
			continue
		st.append_from(mi.mesh, 0, _rel_to(mi, root))
		appended += 1
	if appended == 0:
		return null
	return st.commit()


## Like `_merge()`, but the members may hang under DIFFERENT parents: each
## member's transform is composed up to the common `root`, then re-based onto
## `anchor` (the merged node's parent).
static func _merge_in(members: Array, anchor: Node, root: Node) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var anchor_rel := Transform3D.IDENTITY
	if anchor is Node3D:
		anchor_rel = _rel_to(anchor as Node3D, root)
	var inv: Transform3D = anchor_rel.affine_inverse()
	var appended: int = 0
	for m in members:
		var mi := m as MeshInstance3D
		if mi.mesh == null or mi.mesh.get_surface_count() != 1:
			continue
		st.append_from(mi.mesh, 0, inv * _rel_to(mi, root))
		appended += 1
	if appended == 0:
		return null
	return st.commit()


static func _rel_to(node: Node3D, root: Node) -> Transform3D:
	var t := Transform3D.IDENTITY
	var cur: Node = node
	while cur != null and cur != root:
		if cur is Node3D:
			t = (cur as Node3D).transform * t
		cur = cur.get_parent()
	return t
