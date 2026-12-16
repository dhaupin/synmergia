## GuildUI - Guild management panel
## Migrated onto UIPanel base class.
extends "res://ui/components/ui_panel.gd"
class_name GuildUI

const UIPanel = preload("res://ui/components/ui_panel.gd")

## Runtime autoload lookup (script-mode-safe; the bare identifier
## fails compile when autoloads are absent -- script mode has no autoloads).
func _guild_svc() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("GuildService")) if tree and tree.root else null

## The board's authored box, and the tab row's authored height. The tab row is
## a thing a finger presses, so its drawn height is the tap floor when that is
## taller (round 108: 36 units drew 23 px on an 800x450 glass).
const PANEL_W: float = 450.0
const PANEL_H: float = 550.0
const TAB_MIN: float = 36.0

var _tab_row: HBoxContainer
var _pages: VBoxContainer
var _page_boxes: Array = []
var _members_list: ItemList
var _pending_list: ItemList

signal closed()  # Alias of panel_closed for back-compat.

func _ready() -> void:
	super._ready()
	_setup_accessibility()
	panel_closed.connect(func() -> void: closed.emit())
	_bind_service_signals()


## The panel's own accessibility pass, run after UIPanel._ready built the
## section tab container. The tabs, the two lists and the panel itself were
## silent; the buttons already say words. Focus modes are reused, so no stop is
## added to the Tab ring.
func _setup_accessibility() -> void:
	focus_mode = Control.FOCUS_ALL
	UIStyles.apply_accessibility(self, "Guild Management",
		"Guild members, invites and settings, in three sections.", focus_mode)
	if _tab_row != null:
		UIStyles.apply_accessibility(_tab_row, "Guild sections",
			"Tab reaches the Members, Invites and Settings sections.",
			_tab_row.focus_mode)
	if _members_list != null:
		UIStyles.apply_accessibility(_members_list, "Guild members",
			"One row per member with their rank.", _members_list.focus_mode)
	if _pending_list != null:
		UIStyles.apply_accessibility(_pending_list, "Pending guild invites",
			"Players invited to this guild who have not answered yet.",
			_pending_list.focus_mode)

func _bind_service_signals() -> void:
	if not _guild_svc():
		return
	var sigs := {
		"guild_info_updated": _on_guild_updated,
		"player_joined_guild": _on_guild_updated,
		"player_left_guild": _on_guild_updated,
		"player_kicked": _on_player_kicked,
		"guild_disbanded": _on_guild_disbanded,
		"rank_changed": _on_guild_updated,
		"leader_changed": _on_guild_updated,
		"guildMOTD_updated": _on_guild_updated,
		"guild_notice_updated": _on_guild_updated,
		"guild_invite_sent": _on_guild_updated,
		"guild_invite_accepted": _on_guild_updated,
		"guild_invite_declined": _on_guild_updated,
		"alliance_created": _on_guild_updated,
		"alliance_disbanded": _on_guild_updated,
		"alliance_guild_joined": _on_guild_updated,
		"alliance_guild_left": _on_guild_updated,
	}
	for sig_name in sigs:
		if _guild_svc().has_signal(sig_name):
			var handler = sigs[sig_name]
			if not _guild_svc().get(sig_name).is_connected(handler):
				_guild_svc().get(sig_name).connect(handler)


## One refresh for every guild notice, so it must take every notice's shape:
## guild_info_updated passes one arg, rank_changed four. With one optional
## param, the twelve multi-arg notices (join/leave, rank, leader, MOTD,
## invites, alliances) never reached it and an open guild panel went stale.
func _on_guild_updated(_guild_id: String = "", _a = null, _b = null, _c = null) -> void:
	if is_open():
		_refresh_all()


func _on_player_kicked(_guild_id: String, player_id: String, _kicker_id: String) -> void:
	if player_id == _player_id:
		close()


func _on_guild_disbanded(_guild_id: String) -> void:
	close()

func _setup_panel() -> void:
	set_title("Guild Management")
	set_panel_size(Vector2(PANEL_W, PANEL_H))

## The guild sheet is one shade darker than the base sheet. Re-style the base
## box; do not build a second one -- that copy is how eighteen panels drifted
## from the base (see the own-Panel backlog in labs/ui-inventory.md).
func _setup_base_panel() -> PanelContainer:
	var panel := super()
	panel.add_theme_stylebox_override("panel",
		UIStyles.create_panel_style(UIStyles.COLORS.background_dark))
	return panel

## THE ONE SEAT (round 108). The board drew FLUSH at the glass corner -- its
## top border ON row 0 and its left border ON column 0 -- because a plain
## Control child of `MenuManager`'s CanvasLayer has no box of its own, so the
## CENTER-anchored `Panel` centred on 0x0 and the clamp parked it at (0,0).
## Anchoring the pane to the canvas gives the board a box to centre in and the
## `Overlay` scrim a rect to dim (the frame showed the world undimmed behind
## it). The seat itself is the base's one implementation.
func _seat_in_canvas() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	seat_board(Vector2(PANEL_W, PANEL_H))

func _setup_content() -> void:
	var main := add_content_to_panel(get_panel())
	# ONE TAB ROW: the project's `TabButton` stops, one ButtonGroup and the
	# active paint all come from `UIStyles.create_tab_row`. This pane used a
	# `TabContainer`, whose tabs drew as 12 px stock text with a 2 px underline
	# beside Settings' 30 px accent boxes -- two tab laws in one window.
	_tab_row = UIStyles.create_tab_row([
		{"id": 0, "name": "Members"},
		{"id": 1, "name": "Invites"},
		{"id": 2, "name": "Settings"}
	], _on_section_selected)
	_tab_row.custom_minimum_size.y = maxf(TAB_MIN, UIStyles.tap_floor())
	main.add_child(_tab_row)

	_pages = VBoxContainer.new()
	_pages.name = "Sections"
	_pages.size_flags_vertical = Control.SIZE_EXPAND_FILL
	main.add_child(_pages)

	_setup_members_tab()
	_setup_invites_tab()
	_setup_settings_tab()
	_on_section_selected(0)

## One page at a time: the row says which, the pages only follow. The first
## tab is already pressed by the row's own law, so this runs once at build too.
##
## CLOSED (round 109). The round-108 frame showed a gold FOCUS ring on a tab
## beside the LIT old one -- two stops looked chosen. The owner was NOT this
## handler and not the page-hide focus release: a tab is a TOGGLE, and a press
## that arrives as an emitted `pressed` (the door's a11y activate, a script)
## changed the section while `button_pressed` stayed on the old tab. The shared
## tab row now owns the chosen state (`UIStyles.create_tab_row` sets
## `button_pressed` on the pressed stop), so the lit box and the focus ring are
## never two different stops. `test_tab_focus_law` is the gate.
func _on_section_selected(index: int) -> void:
	for i in range(_page_boxes.size()):
		var page: Control = _page_boxes[i]
		if page != null and is_instance_valid(page):
			page.visible = i == index

func _on_open() -> void:
	_seat_in_canvas()
	_refresh_all()

func _setup_members_tab() -> void:
	var tab := Control.new()
	tab.name = "Members"
	tab.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_pages.add_child(tab)
	_page_boxes.append(tab)

	var vbox := VBoxContainer.new()
	vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tab.add_child(vbox)

	_members_list = ItemList.new()
	_members_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(_members_list)

	var info_label := Label.new()
	info_label.text = "Guild members will appear here"
	info_label.add_theme_color_override("font_color", UIStyles.COLORS.text_disabled)
	vbox.add_child(info_label)

func _setup_invites_tab() -> void:
	var tab := Control.new()
	tab.name = "Invites"
	tab.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_pages.add_child(tab)
	_page_boxes.append(tab)

	var vbox := VBoxContainer.new()
	tab.add_child(vbox)

	var label := Label.new()
	label.text = "Pending Invites"
	label.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	vbox.add_child(label)

	_pending_list = ItemList.new()
	_pending_list.custom_minimum_size.y = 150
	vbox.add_child(_pending_list)

	var btn_row := HBoxContainer.new()
	vbox.add_child(btn_row)

	var invite_btn := Button.new()
	invite_btn.text = "Invite Player"
	invite_btn.theme_type_variation = "PrimaryButton"
	invite_btn.pressed.connect(_on_invite_player)
	btn_row.add_child(invite_btn)

func _setup_settings_tab() -> void:
	var tab := Control.new()
	tab.name = "Settings"
	tab.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_pages.add_child(tab)
	_page_boxes.append(tab)

	var vbox := VBoxContainer.new()
	tab.add_child(vbox)

	var label := Label.new()
	label.text = "Guild settings"
	label.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	vbox.add_child(label)

	var leave_btn := Button.new()
	leave_btn.text = "Leave Guild"
	leave_btn.theme_type_variation = "DangerButton"
	leave_btn.pressed.connect(_on_leave_guild)
	vbox.add_child(leave_btn)

func _refresh_all() -> void:
	_refresh_members()
	_refresh_invites()

func _refresh_members() -> void:
	if not _members_list:
		return
	_members_list.clear()
	if not _guild_svc():
		return

	var guild_data: Dictionary = _guild_svc().get_player_guild(_player_id)
	if guild_data.is_empty():
		_members_list.add_item("Not in a guild")
		return

	var guild_id: String = guild_data.get("id", "")
	if guild_id == "":
		_members_list.add_item("Not in a guild")
		return

	var members: Array = _guild_svc().get_guild_members(guild_id)
	for member in members:
		var member_data: Dictionary = member
		var member_name: String = member_data.get("name", "?")
		var rank: String = member_data.get("rank", "?")
		_members_list.add_item("%s [%s]" % [member_name, rank])

func _refresh_invites() -> void:
	if not _pending_list:
		return
	_pending_list.clear()
	if not _guild_svc():
		return

	var guild_data: Dictionary = _guild_svc().get_player_guild(_player_id)
	if guild_data.is_empty():
		return

	var guild_id: String = guild_data.get("id", "")
	if guild_id == "":
		return

	var invites: Array = _guild_svc().get_pending_invites(guild_id)
	for invite in invites:
		var invite_data: Dictionary = invite
		var player_name: String = invite_data.get("player_name", "?")
		_pending_list.add_item("Invite: %s" % player_name)

func _on_invite_player() -> void:
	InteractionModal.show_modal(self, "Invite to Guild", "Enter player name:",
		"Invite", true, _invite_named)


func _invite_named(target_name: String) -> void:
	if target_name != "" and _guild_svc():
		var ok: bool = _guild_svc().invite_player(_player_id, target_name)
		show_notification("Invite sent." if ok else "Failed to send invite.", ok)

func _on_leave_guild() -> void:
	InteractionModal.show_modal(self, "Leave Guild",
		"Are you sure you want to leave the guild?", "Leave", false,
		func(_text: String) -> void: _leave_guild_confirmed(), true)


func _leave_guild_confirmed() -> void:
	if _guild_svc():
		var ok: bool = _guild_svc().leave_guild(_player_id)
		if ok:
			show_notification("Left the guild.")
			close()
		else:
			show_notification("Failed to leave the guild.", false)
