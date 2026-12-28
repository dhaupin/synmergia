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
##     auto-named leaves (`@MeshInstance3D@N`) are folded;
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
static func merge_under(root: Node, min_group: int = MIN_GROUP) -> Dictionary:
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
