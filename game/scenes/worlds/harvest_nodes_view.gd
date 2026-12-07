## HarvestNodesView -- the drawn face of the authored gatherable nodes.
##
## HarvestService owns WHERE a node is: its record's `pos` already carries the
## planar->surface law (radius + terrain height + the authored sit-up), but NOT
## the renderer's draw lift. The renderer owns that lift and pushes it into the
## prop layer as `ground_lift` (AGENTS: the ground-seat contract -- a prop adds
## ground_lift at every seat and never guesses one). This builder reads the
## same value the trees and rocks ride and seats one cheap mesh per live node on
## the surface the clipmap actually DRAWS.
##
## Each child is named exactly the node id, so a headless probe can find every
## node with no pixels: count, names, seats and the lift are all measurable.
##
## RefCounted builder (static build()), no autoload, no class_name.
extends RefCounted

const ROOT_NAME := "HarvestNodes"

## The cheap material palette: a seam reads as ore, a yard as scrap. Plain
## colours, no textures -- the terrain owns the vertex-colour budget.
static var _COPPER: StandardMaterial3D = _make_mat(Color(0.58, 0.40, 0.24))
static var _STEEL: StandardMaterial3D = _make_mat(Color(0.47, 0.50, 0.53))
static var _STONE: StandardMaterial3D = _make_mat(Color(0.52, 0.50, 0.47))


## Rebuild the view under `parent`. Idempotent: an earlier HarvestNodes root is
## detached and freed first, so a world re-boot cannot stack a second copy.
## `ground_lift` is the renderer's draw lift (the clipmap's, via the prop
## layer); 0 is correct for a renderer that draws on the base shell.
## Returns the root, or null when there is nothing to seat.
static func build(parent: Node3D, hs, ground_lift: float) -> Node3D:
	if parent == null or hs == null or not hs.has_method("node_ids"):
		return null
	if not hs.has_method("node_record"):
		return null
	var old := parent.get_node_or_null(ROOT_NAME)
	if old != null:
		# Detach before freeing: a queued node keeps its name until the frame
		# ends, and a re-boot would otherwise rename the fresh root.
		parent.remove_child(old)
		old.queue_free()
	var root := Node3D.new()
	root.name = ROOT_NAME
	parent.add_child(root)
	var lift: float = maxf(0.0, ground_lift)
	var ids: Array = hs.node_ids()
	ids.sort()
	for raw_id in ids:
		var node_id := str(raw_id)
		var rec: Dictionary = hs.node_record(node_id)
		if rec.is_empty():
			continue
		var pos_v: Variant = rec.get("pos", null)
		if not (pos_v is Vector3):
			continue
		var pos: Vector3 = pos_v
		if pos.length_squared() < 0.000001:
			continue
		var dir: Vector3 = pos.normalized()
		var seat: Vector3 = dir * (pos.length() + lift)
		var mi := MeshInstance3D.new()
		mi.name = node_id
		mi.mesh = _mesh_for(str(rec.get("item_id", "")))
		mi.material_override = _material_for(str(rec.get("item_id", "")))
		mi.transform = Transform3D(_tangent_basis(dir), seat)
		root.add_child(mi)
	return root


## A tangent frame whose Y is the surface normal, so the mesh stands radially
## out of the ground at every planet scale (the village structures' rule).
static func _tangent_basis(up: Vector3) -> Basis:
	var hint := Vector3(0, 1, 0)
	if absf(up.dot(hint)) > 0.999:
		hint = Vector3(1, 0, 0)
	var east: Vector3 = (hint - up * hint.dot(up)).normalized()
	return Basis(east, up, east.cross(up))


static func _mesh_for(item_id: String) -> Mesh:
	var box := BoxMesh.new()
	# Half the block sits under the drawn surface: a seam reads as a seam, and
	# the mesh's own centre is exactly the seat the probe measures.
	if item_id.begins_with("res_salvage"):
		box.size = Vector3(1.2, 0.8, 0.9)
	else:
		box.size = Vector3(0.9, 1.2, 0.9)
	return box


static func _material_for(item_id: String) -> StandardMaterial3D:
	if item_id == "res_copper_ore":
		return _COPPER
	if item_id.begins_with("res_salvage"):
		return _STEEL
	return _STONE


static func _make_mat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.9
	return m
