## FriendsList - the friends list panel (add, accept, block, ignore).
extends "res://ui/components/ui_panel.gd"
class_name FriendsListUI

const UIPanel = preload("res://ui/components/ui_panel.gd")
const CharacterData = preload("res://core/schemas/character_data.gd")
## Preload const (NOT the bare global class): the --script-mode global
## class cache can be stale for brand-new class_names, so probes
## compile this file before the editor ever rescans. The const name
## deliberately differs from class_name InteractionModal to avoid the
## shadow AGENTS.md warns about.
const InteractionModalLib = preload("res://ui/components/interaction_modal.gd")

## Runtime autoload lookups (script-mode-safe; the bare identifiers
## fail compile when autoloads are absent -- script mode has no autoloads).
func _friendsservice() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("FriendsService")) if tree and tree.root else null

## FriendsListUI - In-game friends management panel
## Migrated onto UIPanel base class.

## The section tabs are tap targets: the authored floor or the live tap floor,
## whichever is taller (the bank/guild tab law).
const TAB_MIN: float = 44.0

var _tab_row: HBoxContainer
var _page_boxes: Array = []
var _friends_list: ItemList
var _requests_list: ItemList
var _blocked_list: ItemList
var _friends_empty: CenterContainer
var _requests_empty: CenterContainer
var _blocked_empty: CenterContainer

signal closed()  # Alias of panel_closed for back-compat.

func _ready() -> void:
	super._ready()
	_setup_accessibility()
	panel_closed.connect(func() -> void: closed.emit())
	_bind_service_signals()


## The panel's own accessibility pass, run after UIPanel._ready built the
## section tabs. Three lists talked as "ItemList"; the section names live in the
## tab strip, so a screen reader read a list of names with no idea which one was
## friends, requests or blocked. Focus modes are reused, so no stop is added.
func _setup_accessibility() -> void:
	focus_mode = Control.FOCUS_ALL
	UIStyles.apply_accessibility(self, "Friends",
		"Friends, incoming requests and blocked players, in three sections.",
		focus_mode)
	if _tab_row != null:
		UIStyles.apply_accessibility(_tab_row, "Friend sections",
			"Tab reaches the Friends, Requests and Blocked sections.",
			_tab_row.focus_mode)
	if _friends_list != null:
		UIStyles.apply_accessibility(_friends_list, "Friends list",
			"One row per friend. Online friends show the zone they are in; offline rows are dimmed.",
			_friends_list.focus_mode)
	if _requests_list != null:
		UIStyles.apply_accessibility(_requests_list, "Pending friend requests",
			"Requests waiting for your answer. Selecting one and choosing Accept or Decline answers it.",
			_requests_list.focus_mode)
	if _blocked_list != null:
		UIStyles.apply_accessibility(_blocked_list, "Blocked players",
			"Players you have blocked. Selecting one and choosing Unblock restores them.",
			_blocked_list.focus_mode)

func _bind_service_signals() -> void:
	if not _friendsservice():
		return
	var sigs := {
		"friend_added": _on_friends_changed,
		"friend_removed": _on_friends_changed,
		"friend_request_received": _on_friends_changed,
		"friend_request_sent": _on_friends_changed,
		"friend_request_accepted": _on_friends_changed,
		"friend_request_declined": _on_friends_changed,
		"friend_request_expired": _on_friends_changed,
		"player_status_changed": _on_status_changed,
		"player_blocked": _on_friends_changed,
		"player_unblocked": _on_friends_changed,
		"player_ignored": _on_friends_changed,
		"player_unignored": _on_friends_changed,
	}
	for sig_name in sigs:
		if _friendsservice().has_signal(sig_name):
			var handler = sigs[sig_name]
			if not _friendsservice().get(sig_name).is_connected(handler):
				_friendsservice().get(sig_name).connect(handler)


func _on_friends_changed(_a = null, _b = null) -> void:
	if is_open():
		_refresh_all()


func _on_status_changed(_player_id: String, _online: bool) -> void:
	if is_open():
		_refresh_all()

func _setup_panel() -> void:
	set_title("Friends")
	set_panel_size(Vector2(360, 500))

## One shade darker: re-style the base box rather than building a second one.
## The seat is the base's (a Control under a CanvasLayer has no parent rect,
## so a CENTER_RIGHT preset resolved against zero and parked the board at
## (0,0) over the menu bar).
func _setup_base_panel() -> PanelContainer:
	var panel := super()
	panel.add_theme_stylebox_override("panel",
		UIStyles.create_panel_style(UIStyles.COLORS.background_dark))
	return panel

func _setup_content() -> void:
	var main := add_content_to_panel(get_panel())

	# One tab row: the shared TabButton stops and ButtonGroup, like every other
	# pane. This section strip was a stock TabContainer, so its tabs drew as
	# small stock labels beside the gold tab law the rest of the game wears.
	_tab_row = UIStyles.create_tab_row([
		{"id": 0, "name": "Friends"},
		{"id": 1, "name": "Requests"},
		{"id": 2, "name": "Blocked"}
	], _on_section_selected)
	_tab_row.custom_minimum_size.y = maxf(TAB_MIN, UIStyles.tap_floor())
	main.add_child(_tab_row)

	var pages := VBoxContainer.new()
	pages.name = "Sections"
	pages.size_flags_vertical = Control.SIZE_EXPAND_FILL
	main.add_child(pages)

	var friends_tab := _make_page("Friends")
	pages.add_child(friends_tab)
	_setup_friends_tab(friends_tab)

	var requests_tab := _make_page("Requests")
	pages.add_child(requests_tab)
	_setup_requests_tab(requests_tab)

	var blocked_tab := _make_page("Blocked")
	pages.add_child(blocked_tab)
	_setup_blocked_tab(blocked_tab)

	_on_section_selected(0)

func _make_page(page_name: String) -> Control:
	var page := Control.new()
	page.name = page_name
	page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_page_boxes.append(page)
	return page

func _on_section_selected(index: int) -> void:
	for i in range(_page_boxes.size()):
		var page: Control = _page_boxes[i]
		if page != null and is_instance_valid(page):
			page.visible = i == index

func _on_open() -> void:
	seat_board(Vector2(360, 500))
	var vp := get_viewport()
	if vp != null and not vp.size_changed.is_connected(_on_viewport_resized):
		vp.size_changed.connect(_on_viewport_resized)
	_refresh_floor_sizes()
	_refresh_all()

## Re-read the live tap floor: a pane built while the window was phone-sized
## keeps a giant tab row after the window grows back to 1280x720.
func _refresh_floor_sizes() -> void:
	if _tab_row == null or not is_instance_valid(_tab_row):
		return
	_tab_row.custom_minimum_size.y = maxf(TAB_MIN, UIStyles.tap_floor())

func _on_viewport_resized() -> void:
	if not visible:
		return
	_refresh_floor_sizes()

## A list with no rows says so: an empty dark box reads as a broken panel.
## The card takes the list's place (the list is hidden while empty), so it
## centres in the page and the action row stays at the bottom. One shape for
## all three tabs, the same titled card Market, Container, Party and Guild use.
func _empty_state(title_text: String, hint_text: String) -> CenterContainer:
	var center := CenterContainer.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var card := PanelContainer.new()
	card.name = "EmptyState"
	card.theme_type_variation = "CardPanel"
	card.custom_minimum_size.x = 260.0
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.add_child(card)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", int(UIStyles.space("xs")))
	card.add_child(box)
	var title := Label.new()
	title.text = title_text
	UIStyles.apply_panel_title(title)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(title)
	var hint := Label.new()
	hint.text = hint_text
	hint.theme_type_variation = "CaptionLabel"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	box.add_child(hint)
	center.visible = false
	return center

func _setup_friends_tab(tab: Control) -> void:
	var vbox := VBoxContainer.new()
	vbox.set_anchors_preset(Control.PRESET_FULL_RECT)
	tab.add_child(vbox)

	_friends_empty = _empty_state("No friends yet",
		"Use + Add Friend to add someone.")
	vbox.add_child(_friends_empty)

	_friends_list = ItemList.new()
	_friends_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_friends_list.item_selected.connect(_on_friend_selected)
	vbox.add_child(_friends_list)

	var btn_row := HBoxContainer.new()
	vbox.add_child(btn_row)

	var add_btn := Button.new()
	add_btn.text = "+ Add Friend"
	add_btn.theme_type_variation = "PrimaryButton"
	add_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_btn.pressed.connect(_on_add_friend)
	btn_row.add_child(add_btn)

func _setup_requests_tab(tab: Control) -> void:
	var vbox := VBoxContainer.new()
	vbox.set_anchors_preset(Control.PRESET_FULL_RECT)
	tab.add_child(vbox)

	var received_label := Label.new()
	received_label.text = "Received:"
	received_label.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	vbox.add_child(received_label)

	_requests_empty = _empty_state("No pending requests",
		"Friend requests you receive will appear here.")
	vbox.add_child(_requests_empty)

	_requests_list = ItemList.new()
	_requests_list.custom_minimum_size.y = 150
	vbox.add_child(_requests_list)

	var btn_row := HBoxContainer.new()
	vbox.add_child(btn_row)

	var accept_btn := Button.new()
	accept_btn.text = "Accept"
	accept_btn.theme_type_variation = "PrimaryButton"
	accept_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	accept_btn.pressed.connect(_on_accept_request)
	btn_row.add_child(accept_btn)

	var decline_btn := Button.new()
	decline_btn.text = "Decline"
	decline_btn.theme_type_variation = "GhostButton"
	decline_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	decline_btn.pressed.connect(_on_decline_request)
	btn_row.add_child(decline_btn)

func _setup_blocked_tab(tab: Control) -> void:
	var vbox := VBoxContainer.new()
	vbox.set_anchors_preset(Control.PRESET_FULL_RECT)
	tab.add_child(vbox)

	_blocked_empty = _empty_state("No blocked players",
		"Players you block will appear here.")
	vbox.add_child(_blocked_empty)

	_blocked_list = ItemList.new()
	_blocked_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(_blocked_list)

	var btn_row := HBoxContainer.new()
	vbox.add_child(btn_row)

	var unblock_btn := Button.new()
	unblock_btn.text = "Unblock"
	unblock_btn.theme_type_variation = "GoldButton"
	unblock_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	unblock_btn.pressed.connect(_on_unblock)
	btn_row.add_child(unblock_btn)

func _refresh_all() -> void:
	_refresh_friends()
	_refresh_requests()
	_refresh_blocked()

func _refresh_friends() -> void:
	if not _friends_list:
		return
	_friends_list.clear()
	var friends: Array = []
	if _friendsservice():
		friends = _friendsservice().get_friends(_player_id)
	if _friends_empty != null:
		_friends_empty.visible = friends.is_empty()
	_friends_list.visible = not friends.is_empty()
	for friend in friends:
		var friend_data: Dictionary = friend
		var friend_name: String = friend_data.get("player_name", "Unknown")
		var online: bool = friend_data.get("online", false)
		var zone: String = friend_data.get("zone", "")
		var class_id: String = friend_data.get("class_id", "")
		var is_gm: bool = CharacterData.is_gm_class(class_id) if class_id else false

		var display: String = friend_name
		if is_gm:
			display = "[GM] " + display
		if online and zone != "":
			display += " (%s)" % zone

		_friends_list.add_item(display)

		if not online:
			_friends_list.set_item_custom_fg_color(
				_friends_list.item_count - 1, UIStyles.COLORS.text_disabled
			)

func _refresh_requests() -> void:
	if not _requests_list:
		return
	_requests_list.clear()
	var requests: Array = []
	if _friendsservice():
		requests = _friendsservice().get_pending_requests_received(_player_id)
	if _requests_empty != null:
		_requests_empty.visible = requests.is_empty()
	_requests_list.visible = not requests.is_empty()
	for req in requests:
		var req_data: Dictionary = req
		var from_name: String = req_data.get("from_player_name", "Unknown")
		_requests_list.add_item("From: %s" % from_name)

func _refresh_blocked() -> void:
	if not _blocked_list:
		return
	_blocked_list.clear()
	var blocked: Array = []
	if _friendsservice():
		blocked = _friendsservice().get_blocked_players(_player_id)
	if _blocked_empty != null:
		_blocked_empty.visible = blocked.is_empty()
	_blocked_list.visible = not blocked.is_empty()
	for player_id in blocked:
		_blocked_list.add_item(str(player_id))

func _on_friend_selected(index: int) -> void:
	if not _friendsservice():
		return
	var friends: Array = _friendsservice().get_friends(_player_id)
	if index < friends.size():
		var friend: Dictionary = friends[index]
		var friend_id: String = friend.get("player_id", "")
		_show_friend_options(friend_id, friend.get("player_name", ""))

func _show_friend_options(friend_id: String, friend_name: String) -> void:
	# Round 9: native ConfirmationDialog's close button never receives
	# touches in the embedded web canvas (unclosable dialogs). The
	# in-canvas InteractionModal registers with the back-gesture stack,
	# so back/ESC/< Back all close it too.
	var friend_id_ref := friend_id
	InteractionModalLib.show_modal(self, "Remove Friend",
		"Remove %s from friends?" % friend_name, "Remove", false,
		func(_text: String) -> void: _remove_friend(friend_id_ref), true)

func _remove_friend(friend_id: String) -> void:
	if _friendsservice():
		_friendsservice().remove_friend(_player_id, friend_id)
		_refresh_friends()

func _on_add_friend() -> void:
	# Round 9, two bugs in one: the native AcceptDialog had NO input
	# field (the old code read the PROMPT TEXT as the player name and
	# sent a friend request to "Enter player name to add:"), and its
	# close button never received touches in the embedded web canvas.
	# InteractionModal carries a real LineEdit, a working X, and
	# registers with the back-gesture stack.
	InteractionModalLib.show_modal(self, "Add Friend",
		"Enter the player name to add:", "Add", true,
		func(player_name: String) -> void:
			if player_name != "" and _friendsservice():
				# NOTE: signature is send_friend_request(from_id, from_name, to_id).
				# Pre-existing call passes _player_id twice; preserved here until Phase C
				# passes the real from_name via the player's CharacterData.
				var result: Dictionary = _friendsservice().send_friend_request(_player_id, _player_id, player_name)
				show_notification(result.get("message", "Request sent")))

func _on_accept_request() -> void:
	if not _requests_list or not _friendsservice():
		return
	var selected: PackedInt32Array = _requests_list.get_selected_items()
	if selected.is_empty():
		return

	var requests: Array = _friendsservice().get_pending_requests_received(_player_id)
	if selected[0] < requests.size():
		var request: Dictionary = requests[selected[0]]
		_friendsservice().accept_friend_request(_player_id, request.get("id", ""))
		_refresh_all()

func _on_decline_request() -> void:
	if not _requests_list or not _friendsservice():
		return
	var selected: PackedInt32Array = _requests_list.get_selected_items()
	if selected.is_empty():
		return

	var requests: Array = _friendsservice().get_pending_requests_received(_player_id)
	if selected[0] < requests.size():
		var request: Dictionary = requests[selected[0]]
		_friendsservice().decline_friend_request(_player_id, request.get("id", ""))
		_refresh_all()

func _on_unblock() -> void:
	if not _blocked_list or not _friendsservice():
		return
	var selected: PackedInt32Array = _blocked_list.get_selected_items()
	if selected.is_empty():
		return

	var blocked: Array = _friendsservice().get_blocked_players(_player_id)
	if selected[0] < blocked.size():
		_friendsservice().unblock_player(_player_id, str(blocked[selected[0]]))
		_refresh_blocked()
