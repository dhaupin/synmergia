## NetDropView - the DRAWN half of a joined client's drop mirror.
##
## THE DEFECT THIS CLOSES (round 85): `NetSession` learned to publish the host's
## ground drops and to rebuild a read-only mirror from every state packet, so a
## joined client could NAME the nearest drop and ask the host to lift it. It drew
## nothing: the mirror carries the id, the position and the row count, and no
## node ever read them, so a player could press a prompt for something that was
## not on the ground.
##
## THE LAW. One view owns one marker per mirrored row, and the marker is the
## OFFLINE look -- `GroundLootService._attach_visual` builds the same
## `LootDropVisual`, names it `LootDrop_<id>` and lifts it 0.05 m over the
## published point. This node repeats that shape and nothing else: a second look
## would be a second source.
##
## IT IS READ-ONLY. It never calls `GroundLootService`, so it cannot create,
## lift, expire or credit a drop; the pickup is still the host's call through
## `LootIntentGate` (round 83). A HOST draws its own drops through the service
## and this view stays empty for it -- the client is the side that needed eyes.
##
## A row that leaves the mirror (lifted, expired, out of the published radius)
## loses its marker on the next state, because the mirror IS the truth: there is
## no removal message to miss.
##
## Mounted on the tree ROOT, not on the current scene: a client that joins in
## the lobby and then enters the world would otherwise lose its view to a scene
## change with no second mount.
extends Node3D
class_name NetDropView

## The visual law this view reuses. Loaded at RUNTIME, never preloaded: that
## script names autoloads (UIStyles) at its top level, and a parse-time preload
## aborts a `--script` test's own compile.
const VISUAL_PATH: String = "res://ui/components/loot_drop_visual.gd"
## The same lift the offline service gives its pile, so a client's marker stands
## where the host's pile stands.
const MARKER_LIFT_M: float = 0.05
const VIEW_NAME: String = "NetDropView"

var _session = null
var _views: Dictionary = {}   # drop id -> the drawn marker


## Mount (or re-bind) the one view on `host`, else the tree root. Answers the
## node so a caller can read it; null when there is no tree to hang it on.
static func mount(session, host: Node = null) -> Node3D:
	var parent: Node = _presentation_parent(host)
	if parent == null:
		return null
	var existing := parent.get_node_or_null(VIEW_NAME)
	if existing is Node3D and existing.has_method("bind"):
		existing.bind(session)
		return existing
	var view := NetDropView.new()
	view.name = VIEW_NAME
	parent.add_child(view)
	view.bind(session)
	return view


## Drop the view and every marker it drew (a session that ends leaves nothing
## standing in the world, the same rule `NetProxyLayer` follows).
static func unmount(host: Node = null) -> void:
	var parent: Node = _presentation_parent(host)
	if parent == null:
		return
	var existing := parent.get_node_or_null(VIEW_NAME)
	if existing == null:
		return
	if existing.has_method("bind"):
		existing.bind(null)
	existing.queue_free()


static func _presentation_parent(host: Node) -> Node:
	if host != null and host.is_inside_tree():
		return host
	var ml := Engine.get_main_loop()
	if not (ml is SceneTree):
		return null
	return (ml as SceneTree).root


## Follow `session` (any object with `status()` and `known_drops()`), or none.
func bind(session) -> void:
	if _session != null and is_instance_valid(_session):
		var sig = _session.get("drops_updated")
		if sig is Signal and (sig as Signal).is_connected(_on_drops_updated):
			(sig as Signal).disconnect(_on_drops_updated)
	_session = session
	_clear_markers()
	if _session == null or not is_instance_valid(_session):
		return
	var live = _session.get("drops_updated")
	if live is Signal:
		(live as Signal).connect(_on_drops_updated)
	_rebuild(_mirror())


## True while this side is the one that ASKS (a joined client). A host draws its
## own ground through the service, and an offline side has no host to draw.
func draws_the_mirror() -> bool:
	if _session == null or not is_instance_valid(_session):
		return false
	if not _session.has_method("status"):
		return false
	return str(_session.status().get("role", "")) == "joined"


func drawn_count() -> int:
	return _views.size()


func drawn_ids() -> Array:
	var ids: Array = _views.keys()
	ids.sort()
	return ids


## Where the marker for one drop stands (its global seat), or Vector3.ZERO when
## this view did not draw that drop.
func marker_position(drop_id: String) -> Vector3:
	var marker = _views.get(drop_id, null)
	if marker == null or not is_instance_valid(marker):
		return Vector3.ZERO
	return (marker as Node3D).global_position


## The marker node itself, so a gate can read the same node a player sees.
func marker_for(drop_id: String) -> Node:
	var marker = _views.get(drop_id, null)
	return marker if marker != null and is_instance_valid(marker) else null


func _mirror() -> Dictionary:
	if not draws_the_mirror():
		return {}
	if not _session.has_method("known_drops"):
		return {}
	var rows: Variant = _session.known_drops()
	return rows if rows is Dictionary else {}


func _on_drops_updated(_drops: Dictionary, _tick: int) -> void:
	_rebuild(_mirror())


## One marker per row, and none for a row that is gone. A rebuild is cheap: the
## host caps a packet at 64 rows and a client sees only what it was told.
func _rebuild(rows: Dictionary) -> void:
	for id in _views.keys():
		if not rows.has(id):
			_remove_marker(String(id))
	for id in rows:
		var row: Variant = rows[id]
		if not (row is Dictionary):
			continue
		var at: Vector3 = (row as Dictionary).get("position", Vector3.ZERO)
		var count := int((row as Dictionary).get("items", 0))
		_place_marker(String(id), at, count)


func _place_marker(drop_id: String, at: Vector3, item_rows: int) -> void:
	var marker = _views.get(drop_id, null)
	if marker == null or not is_instance_valid(marker):
		var script: Variant = load(VISUAL_PATH)
		if script == null:
			return
		var visual: Node3D = script.new()
		visual.name = "LootDrop_%s" % drop_id
		add_child(visual)
		if visual.has_method("setup"):
			visual.setup({"items": [], "currency": {}})
		marker = visual
		_views[drop_id] = visual
	var node := marker as Node3D
	node.position = at + Vector3(0.0, MARKER_LIFT_M, 0.0)
	if marker.has_method("show_item_count"):
		marker.show_item_count(item_rows)


func _remove_marker(drop_id: String) -> void:
	var marker = _views.get(drop_id, null)
	_views.erase(drop_id)
	if marker != null and is_instance_valid(marker):
		marker.queue_free()


func _clear_markers() -> void:
	for id in _views.keys():
		_remove_marker(String(id))
	_views.clear()
