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
## Three rules keep it safe, and each is a gate in `test_dress_merge`:
##   - a NAMED node is a reference handle (`RunnerAwning`, `BrazierProng2`,
##     `RingStoneCap5` are found by name in tests and by dress code), so only
##     auto-named leaves (`@MeshInstance3D@N`) are folded;
##   - a node with children is a group root, and a skinned mesh is an animated
##     body part -- neither is dress;
##   - a mesh with its own draw-call cull (`visibility_range_end`) is left alone,
##     because folding it into a batch would take the cull with it.
extends RefCounted

const MIN_GROUP: int = 3


## Fold every auto-named static leaf under `root` into one mesh per material.
## Returns {"groups", "meshes_before", "meshes_after", "draws_saved", "refused"}.
static func merge_under(root: Node, min_group: int = MIN_GROUP) -> Dictionary:
	var report: Dictionary = {"groups": 0, "meshes_before": 0, "meshes_after": 0, "draws_saved": 0, "refused": 0}
	if root == null:
		return report
	var by_material: Dictionary = {}
	var stack: Array = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for c in n.get_children():
			stack.append(c)
		if not (n is MeshInstance3D):
			continue
		var mi := n as MeshInstance3D
		if not _is_mergeable(mi):
			continue
		var mat: Material = _material_of(mi)
		# Key on (parent, material), not material alone: one material is used all
		# over a vessel, so a material-wide fold would move `Hull`'s planks under
		# whichever group happened to be first and leave `Hull` empty -- a named
		# group a reader is entitled to find populated.
		var parent: Node = mi.get_parent()
		var key: String = "%d|%d" % [parent.get_instance_id() if parent != null else 0, mat.get_instance_id()]
		if not by_material.has(key):
			by_material[key] = {"material": mat, "members": [], "anchor": parent}
		(by_material[key]["members"] as Array).append(mi)
	for key in by_material.keys():
		var group: Dictionary = by_material[key]
		var members: Array = group["members"]
		if members.size() < min_group:
			continue
		report["meshes_before"] = int(report["meshes_before"]) + members.size()
		# Fold IN PLACE: the merged node joins the group's own parent, so the dress
		# tree keeps its shape (a `HullDetail` still holds its hull, as one mesh).
		# Parenting every fold at the merge root emptied the named groups, which a
		# reader -- and a test -- is entitled to find populated.
		var anchor: Node = group.get("anchor")
		if anchor == null or not is_instance_valid(anchor):
			anchor = root
		# VISUAL PARITY: the merged node replaces every member, so it must draw
		# on the same visual layers (BODY_LAYER is the camera fill light), with
		# the same shadow, visibility and GI mode. A group whose members DISAGREE
		# on any of those is refused instead of picking one member's state for all.
		var host: MeshInstance3D = members[0] as MeshInstance3D
		var same_state: bool = true
		for m in members:
			var mi := m as MeshInstance3D
			if mi.layers != host.layers or mi.gi_mode != host.gi_mode \
					or mi.visible != host.visible or mi.cast_shadow != host.cast_shadow:
				same_state = false
				break
		if not same_state:
			report["refused"] = int(report["refused"]) + 1
			report["meshes_before"] = int(report["meshes_before"]) - members.size()
			continue
		var merged: ArrayMesh = _merge(members, anchor)
		if merged == null:
			report["meshes_before"] = int(report["meshes_before"]) - members.size()
			continue
		var out := MeshInstance3D.new()
		out.name = "MergedDress%d" % int(report["groups"])
		out.mesh = merged
		out.material_override = group["material"]
		out.layers = host.layers
		out.gi_mode = host.gi_mode
		out.visible = host.visible
		out.cast_shadow = host.cast_shadow
		out.visibility_range_begin = host.visibility_range_begin
		out.visibility_range_begin_margin = host.visibility_range_begin_margin
		out.visibility_range_end = host.visibility_range_end
		out.visibility_range_end_margin = host.visibility_range_end_margin
		out.set_meta("merged_from", members.size())
		anchor.add_child(out)
		for m in members:
			if is_instance_valid(m):
				m.free()
		report["groups"] = int(report["groups"]) + 1
		report["meshes_after"] = int(report["meshes_after"]) + 1
	report["draws_saved"] = int(report["meshes_before"]) - int(report["meshes_after"])
	return report


static func _is_mergeable(mi: MeshInstance3D) -> bool:
	if mi.skin != null or mi.mesh == null:
		return false
	if mi.mesh.get_surface_count() != 1:
		return false
	if mi.get_child_count() > 0:
		return false
	if mi.visibility_range_end > 0.0:
		return false
	if not String(mi.name).begins_with("@"):
		return false
	return _material_of(mi) != null


static func _material_of(mi: MeshInstance3D) -> Material:
	if mi.material_override != null:
		return mi.material_override
	if mi.mesh != null and mi.mesh.get_surface_count() == 1:
		return mi.mesh.surface_get_material(0)
	return null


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


static func _rel_to(node: Node3D, root: Node) -> Transform3D:
	var t := Transform3D.IDENTITY
	var cur: Node = node
	while cur != null and cur != root:
		if cur is Node3D:
			t = (cur as Node3D).transform * t
		cur = cur.get_parent()
	return t
