## RoomBoardUI - the front door for INSTANCE rooms (S12 item 3's missing half).
##
## Instances existed as a service only: `InstanceService.join_*` was called by
## code, a refusal named a door that would work, and the one in-world surface
## listed bouts, duels and LFG posts -- never the dungeons a player can enter.
## A room nobody can see is a room nobody can choose.
##
## This panel invents nothing. Every row is `InstanceService.list_rooms`, which
## is the service's own read (zone name, level, live room state, clear record,
## the join verdict worded by the zone's entry law). A press calls the same
## `join_dungeon`/`join_instance` door code calls; a locked row never calls it
## at all, and shows the service's refusal instead of a button that would fail.
##
## Opening context: `open(player_id)` from the HUD (the `rooms` panel id), or
## `RoomBoardUI.open_board(pid)` for a scripted opener.
extends "res://ui/components/ui_panel.gd"

class_name RoomBoardUI

var _list: VBoxContainer
var _status: Label
var _empty: Label
var _rows: Array = []


## Runtime autoload lookups (script-mode-safe: a bare identifier fails to
## compile when autoloads are absent, and tests boot the service set by hand).
func _svc() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("InstanceService")) if tree and tree.root else null


func _entity_service() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("EntityService")) if tree and tree.root else null


func _local_player_id() -> String:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return ""
	var pm = tree.root.get_node_or_null("PlayerManager")
	if pm != null and pm.has_method("get_local_player_id"):
		return str(pm.get_local_player_id())
	return ""


## The body a row is judged for: the caller's id when it resolves, else the
## local player. No body means the service words the refusal (it needs a
## level), which is honest -- the board does not pretend a hero exists.
func _player_body(player_id: String) -> Node:
	var es := _entity_service()
	if es == null:
		return null
	var pid := player_id if player_id != "" else _local_player_id()
	if pid == "":
		return null
	return es.get_entity(pid) if es.has_method("get_entity") else null


func _ready() -> void:
	super._ready()
	set_title("Rooms")
	set_panel_size(Vector2(520, 420))


func _setup_content() -> void:
	var panel := get_panel()
	if panel == null:
		return
	var main: VBoxContainer = panel.get_node_or_null("Main")
	if main == null:
		return
	var hint := Label.new()
	hint.name = "BoardHint"
	hint.text = "A room is opened for whoever walks in. Cleared rooms do not re-arm."
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	main.add_child(hint)

	_empty = Label.new()
	_empty.name = "EmptyRow"
	_empty.text = "No instanced zone is authored in this world."
	_empty.visible = false
	main.add_child(_empty)

	var scroll := ScrollContainer.new()
	scroll.name = "RoomScroll"
	scroll.custom_minimum_size = Vector2(0, 260)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	main.add_child(scroll)
	_list = VBoxContainer.new()
	_list.name = "RoomList"
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_list)

	_status = Label.new()
	_status.name = "StatusRow"
	_status.text = "Choose a room."
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	main.add_child(_status)


## UIPanel's open funnel calls this after `_is_open`; the board re-reads every
## time, because a room's state is live (armed -> cleared -> torn down).
func _on_open() -> void:
	refresh()


func open_board(player_id: String) -> void:
	if not _is_open:
		open(player_id)
	else:
		_player_id = player_id
		refresh()


## One read of the service, one row per room. `row_count()` and `status_line()`
## are the test's read path -- they are what the panel renders, not a second
## bookkeeping copy.
func refresh() -> void:
	if _list == null:
		return
	for child in _list.get_children():
		child.queue_free()
		_list.remove_child(child)
	_rows = []
	var svc := _svc()
	if svc == null or not svc.has_method("list_rooms"):
		_show_empty("No instance service, so no rooms can be listed.")
		return
	var body := _player_body(_player_id)
	var rows: Array = svc.list_rooms(body)
	if rows.is_empty():
		_show_empty("No instanced zone is authored in this world.")
		return
	_empty.visible = false
	for row in rows:
		var r: Dictionary = row
		_rows.append(r)
		_list.add_child(_build_row(r))


func _show_empty(text: String) -> void:
	_rows = []
	_empty.text = text
	_empty.visible = true
	if _status != null:
		_status.text = text


func _build_row(r: Dictionary) -> Control:
	var zone_id: String = str(r.get("zone_id", ""))
	var box := VBoxContainer.new()
	box.name = "RoomRow_%s" % zone_id
	var head := HBoxContainer.new()
	head.name = "RoomHead"
	box.add_child(head)

	var name_label := Label.new()
	name_label.name = "RoomName"
	name_label.text = "%s (L%d)" % [str(r.get("name", zone_id)), int(r.get("level_requirement", 1))]
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(name_label)

	var state := Label.new()
	state.name = "RoomState"
	state.text = "%s%s" % [str(r.get("state", "CLOSED")), " / cleared" if bool(r.get("cleared", false)) else ""]
	head.add_child(state)

	var btn := create_accessible_button("Enter", "Join %s" % str(r.get("name", zone_id)))
	btn.name = "JoinButton"
	var refusal: String = str(r.get("refusal", ""))
	var in_room: bool = bool(r.get("in_room", false))
	if in_room:
		btn.text = "You are here"
		btn.disabled = true
	elif refusal != "":
		# A locked row shows no working button: pressing it could only fail,
		# and the law's own words are on screen instead.
		btn.text = "Locked"
		btn.disabled = true
		var why := Label.new()
		why.name = "RoomRefusal"
		why.text = refusal
		why.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		box.add_child(why)
	else:
		btn.pressed.connect(_on_join.bind(zone_id))
	head.add_child(btn)
	return box


func _on_join(zone_id: String) -> void:
	var svc := _svc()
	if svc == null or not svc.has_method("join_refusal_for"):
		_set_status("No instance service to join '%s'." % zone_id)
		return
	var body := _player_body(_player_id)
	# The row's verdict is the service's; ask it again at press time so a room
	# that filled between the read and the press refuses by name.
	var refusal: String = str(svc.join_refusal_for(zone_id, body))
	if refusal != "":
		_set_status(refusal)
		refresh()
		return
	var kind: String = str(svc.zone_kind(zone_id)) if svc.has_method("zone_kind") else "open"
	var result: Dictionary = {}
	if kind == "dungeon":
		result = svc.join_dungeon(body, zone_id)
	else:
		result = svc.join_instance(body, zone_id)
	if bool(result.get("capacity_ok", false)):
		_set_status("Entering %s (instance %s)." % [zone_id, str(result.get("instance_id", ""))])
	else:
		var reason: String = str(result.get("reason", ""))
		_set_status(reason if reason != "" else "'%s' took no one" % zone_id)
	refresh()


func _set_status(text: String) -> void:
	if _status != null:
		_status.text = text


## ---- the read path a test grades -----------------------------------------
func row_count() -> int:
	return _rows.size()


func row(zone_id: String) -> Dictionary:
	for r in _rows:
		if str(r.get("zone_id", "")) == zone_id:
			return r
	return {}


func status_line() -> String:
	return _status.text if _status != null else ""


func empty_line() -> String:
	return _empty.text if _empty != null and _empty.visible else ""
