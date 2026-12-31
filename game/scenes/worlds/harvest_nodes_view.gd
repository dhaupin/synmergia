## HarvestNodesView -- the drawn face of the authored gatherable nodes.
##
## HarvestService owns WHERE a node is and WHETHER it is ready: its record's
## `pos` already carries the planar->surface law (radius + terrain height + the
## authored sit-up), but NOT the renderer's draw lift. The renderer owns that
## lift and pushes it into the prop layer as `ground_lift` (AGENTS: the
## ground-seat contract -- a prop adds ground_lift at every seat and never
## guesses one). This builder reads the same value the trees and rocks ride and
## seats one cheap mesh per live node on the surface the clipmap actually DRAWS.
##
## THE LIFE (round 27): a mesh follows the node's state instead of a snapshot.
##   - harvest() emits `node_state_changed(id, true)` -> the mesh HIDES (it is
##     not freed: its name and seat stay findable, and the respawn has an
##     object to reveal).
##   - the service's own respawn timer, and its clock hand force_ready(), emit
##     `node_state_changed(id, false)` -> the mesh returns.
##   - a node installed after this build emits `node_installed(id)` -> the
##     view sync()s, so a world that registers a node late still draws it
##     without a reboot.
## The view is a Node3D (not a RefCounted) precisely so it can own those
## connections and die with the tree.
##
## Each child is named exactly the node id, so a headless probe can find every
## node with no pixels: count, names, seats, lifts and visibility are all
## measurable.
extends Node3D

const ROOT_NAME := "HarvestNodes"

## The cheap material palette: a seam reads as ore, a yard as scrap. Plain
## colours, no textures -- the terrain owns the vertex-colour budget.
static var _COPPER: StandardMaterial3D = _make_mat(Color(0.58, 0.40, 0.24))
static var _STEEL: StandardMaterial3D = _make_mat(Color(0.47, 0.50, 0.53))
static var _STONE: StandardMaterial3D = _make_mat(Color(0.52, 0.50, 0.47))
static var _CACHE: StandardMaterial3D = _make_mat(Color(0.55, 0.36, 0.18))

var _hs = null
var _lift := 0.0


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
	var ViewScript = load("res://scenes/worlds/harvest_nodes_view.gd")
	if ViewScript == null:
		return null
	var view: Node3D = ViewScript.new()
	view.name = ROOT_NAME
	view._hs = hs
	view._lift = maxf(0.0, ground_lift)
	parent.add_child(view)
	view._seat_all()
	view._bind()
	return view


## Re-read the service and re-seat every node (the explicit door a world calls
## after it installs new nodes; the service's own signal usually gets there
## first, and both are idempotent).
func sync() -> void:
	_seat_all()


func _bind() -> void:
	if _hs == null:
		return
	if _hs.has_signal("node_state_changed") \
			and not _hs.is_connected("node_state_changed", Callable(self, "_on_node_state_changed")):
		_hs.connect("node_state_changed", Callable(self, "_on_node_state_changed"))
	if _hs.has_signal("node_installed") \
			and not _hs.is_connected("node_installed", Callable(self, "_on_node_installed")):
		_hs.connect("node_installed", Callable(self, "_on_node_installed"))


func _exit_tree() -> void:
	if _hs == null or not is_instance_valid(_hs):
		return
	if _hs.has_signal("node_state_changed") \
			and _hs.is_connected("node_state_changed", Callable(self, "_on_node_state_changed")):
		_hs.disconnect("node_state_changed", Callable(self, "_on_node_state_changed"))
	if _hs.has_signal("node_installed") \
			and _hs.is_connected("node_installed", Callable(self, "_on_node_installed")):
		_hs.disconnect("node_installed", Callable(self, "_on_node_installed"))


func _on_node_state_changed(node_id: String, depleted: bool) -> void:
	var child := get_node_or_null(node_id) as Node3D
	if child == null:
		# A node that was never seated here (installed after the build): the
		# state change is also the signal that the view is stale.
		sync()
		return
	child.visible = not depleted


func _on_node_installed(_node_id: String) -> void:
	sync()


func _seat_all() -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	if _hs == null or not _hs.has_method("node_ids"):
		return
	var ids: Array = _hs.node_ids()
	ids.sort()
	for raw_id in ids:
		var node_id := str(raw_id)
		var rec: Dictionary = _hs.node_record(node_id)
		if rec.is_empty():
			continue
		var pos_v: Variant = rec.get("pos", null)
		if not (pos_v is Vector3):
			continue
		var pos: Vector3 = pos_v
		if pos.length_squared() < 0.000001:
			continue
		var dir: Vector3 = pos.normalized()
		var seat: Vector3 = dir * (pos.length() + _lift)
		var mi := MeshInstance3D.new()
		mi.name = node_id
		var kind := str(rec.get("kind", "node"))
		mi.mesh = _mesh_for(str(rec.get("item_id", "")), kind)
		mi.material_override = _material_for(str(rec.get("item_id", "")), kind)
		mi.transform = Transform3D(_tangent_basis(dir), seat)
		# A depleted node is DRAWN but hidden: the child stays findable by
		# name and seat, so the respawn can reveal the same object.
		mi.visible = not _is_depleted(node_id)
		add_child(mi)


func _is_depleted(node_id: String) -> bool:
	if _hs == null or not _hs.has_method("is_depleted"):
		return false
	return bool(_hs.is_depleted(node_id))


## A tangent frame whose Y is the surface normal, so the mesh stands radially
## out of the ground at every planet scale (the village structures' rule).
static func _tangent_basis(up: Vector3) -> Basis:
	var hint := Vector3(0, 1, 0)
	if absf(up.dot(hint)) > 0.999:
		hint = Vector3(1, 0, 0)
	var east: Vector3 = (hint - up * hint.dot(up)).normalized()
	return Basis(east, up, east.cross(up))


static func _mesh_for(item_id: String, kind: String = "node") -> Mesh:
	var box := BoxMesh.new()
	if kind == "cache":
		box.size = Vector3(1.4, 0.9, 1.0)
		return box
	# Half the block sits under the drawn surface: a seam reads as a seam, and
	# the mesh's own centre is exactly the seat the probe measures.
	if item_id.begins_with("res_salvage"):
		box.size = Vector3(1.2, 0.8, 0.9)
	else:
		box.size = Vector3(0.9, 1.2, 0.9)
	return box


static func _material_for(item_id: String, kind: String = "node") -> StandardMaterial3D:
	if kind == "cache":
		return _CACHE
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
