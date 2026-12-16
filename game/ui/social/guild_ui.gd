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
var _members_empty: CenterContainer
var _members_info: Label
var _pending_empty: Label
var _invite_btn: Button
var _create_btn: Button
var _leave_btn: Button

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
	var vp := get_viewport()
	if vp != null and not vp.size_changed.is_connected(_on_viewport_resized):
		vp.size_changed.connect(_on_viewport_resized)
	_refresh_floor_sizes()
	_refresh_all()

## The pane is built while the world boots, often before the window has its
## final size, so the tap floor baked into the tab row can be larger than the
## glass needs. Re-read it on every open and resize (the bank's law).
func _refresh_floor_sizes() -> void:
	if _tab_row == null or not is_instance_valid(_tab_row):
		return
	_tab_row.custom_minimum_size.y = maxf(TAB_MIN, UIStyles.tap_floor())

func _on_viewport_resized() -> void:
	if not visible:
		return
	_refresh_floor_sizes()

## A centered empty card instead of a lone line at the top of a blank list.
func _make_empty_state(title_text: String, hint_text: String) -> CenterContainer:
	var center := CenterContainer.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var card := PanelContainer.new()
	card.theme_type_variation = "CardPanel"
	card.custom_minimum_size.x = 280.0
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.add_child(card)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", int(UIStyles.space("xs")))
	card.add_child(box)
	var title := Label.new()
	title.text = title_text
	UIStyles.apply_panel_title(title)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	var hint := Label.new()
	hint.text = hint_text
	hint.theme_type_variation = "CaptionLabel"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	box.add_child(hint)
	return center

func _setup_members_tab() -> void:
	var tab := Control.new()
	tab.name = "Members"
	tab.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_pages.add_child(tab)
	_page_boxes.append(tab)

	var vbox := VBoxContainer.new()
	vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tab.add_child(vbox)
	vbox.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	_members_list = ItemList.new()
	_members_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(_members_list)

	_members_empty = _make_empty_state("No guild yet",
		"Create a guild in Settings, or ask a leader for an invite.")
	_members_empty.visible = false
	vbox.add_child(_members_empty)

	_members_info = Label.new()
	_members_info.text = ""
	_members_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_members_info.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	vbox.add_child(_members_info)

func _setup_invites_tab() -> void:
	var tab := Control.new()
	tab.name = "Invites"
	tab.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_pages.add_child(tab)
	_page_boxes.append(tab)

	var vbox := VBoxContainer.new()
	tab.add_child(vbox)
	vbox.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var label := Label.new()
	label.text = "Pending Invites"
	label.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	vbox.add_child(label)

	_pending_list = ItemList.new()
	_pending_list.custom_minimum_size.y = 150
	vbox.add_child(_pending_list)

	_pending_empty = Label.new()
	_pending_empty.text = "No pending invites."
	_pending_empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	# text_secondary, not text_disabled: this is an empty-state sentence to read,
	# not a disabled control (the dim disabled ink read as a broken row).
	_pending_empty.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	vbox.add_child(_pending_empty)

	var btn_row := HBoxContainer.new()
	vbox.add_child(btn_row)

	_invite_btn = Button.new()
	_invite_btn.text = "Invite Player"
	_invite_btn.theme_type_variation = "PrimaryButton"
	_invite_btn.pressed.connect(_on_invite_player)
	btn_row.add_child(_invite_btn)

func _setup_settings_tab() -> void:
	var tab := Control.new()
	tab.name = "Settings"
	tab.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_pages.add_child(tab)
	_page_boxes.append(tab)

	var vbox := VBoxContainer.new()
	tab.add_child(vbox)
	vbox.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var label := Label.new()
	label.text = "Guild settings"
	label.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	vbox.add_child(label)

	_create_btn = Button.new()
	_create_btn.text = "Create Guild"
	_create_btn.theme_type_variation = "PrimaryButton"
	_create_btn.pressed.connect(_on_create_guild)
	vbox.add_child(_create_btn)

	_leave_btn = Button.new()
	_leave_btn.text = "Leave Guild"
	_leave_btn.theme_type_variation = "DangerButton"
	_leave_btn.pressed.connect(_on_leave_guild)
	vbox.add_child(_leave_btn)

func _in_guild() -> bool:
	if not _guild_svc():
		return false
	var guild_data: Dictionary = _guild_svc().get_player_guild(_player_id)
	return not guild_data.is_empty() and str(guild_data.get("id", "")) != ""

func _refresh_all() -> void:
	_refresh_members()
	_refresh_invites()
	var in_guild: bool = _in_guild()
	if _create_btn:
		_create_btn.disabled = in_guild
		_create_btn.tooltip_text = "You are already in a guild." if in_guild else "Start a new guild as its guildmaster."
	if _invite_btn:
		_invite_btn.disabled = not in_guild
		_invite_btn.tooltip_text = "" if in_guild else "Join a guild first."
	if _leave_btn:
		_leave_btn.disabled = not in_guild
		_leave_btn.tooltip_text = "" if in_guild else "You are not in a guild."

func _show_members_empty() -> void:
	_members_list.visible = false
	_members_empty.visible = true
	_members_info.visible = false

func _refresh_members() -> void:
	if not _members_list:
		return
	_members_list.clear()
	if not _in_guild():
		_show_members_empty()
		return

	_members_list.visible = true
	_members_empty.visible = false
	_members_info.visible = true
	var guild_data: Dictionary = _guild_svc().get_player_guild(_player_id)
	var guild_id: String = str(guild_data.get("id", ""))
	var members: Array = _guild_svc().get_guild_members(guild_id)
	for member in members:
		var member_data: Dictionary = member
		var member_name: String = member_data.get("name", "?")
		var rank: String = member_data.get("rank", "?")
		_members_list.add_item("%s [%s]" % [member_name, rank])
	_members_info.text = "%d member%s" % [members.size(), "" if members.size() == 1 else "s"]

func _refresh_invites() -> void:
	if not _pending_list:
		return
	_pending_list.clear()
	if not _in_guild():
		_pending_list.visible = false
		_pending_empty.visible = true
		return

	var guild_data: Dictionary = _guild_svc().get_player_guild(_player_id)
	var guild_id: String = str(guild_data.get("id", ""))
	var invites: Array = _guild_svc().get_pending_invites(guild_id)
	for invite in invites:
		var invite_data: Dictionary = invite
		var player_name: String = invite_data.get("player_name", "?")
		_pending_list.add_item("Invite: %s" % player_name)
	_pending_list.visible = not invites.is_empty()
	_pending_empty.visible = invites.is_empty()

## Name and tag in one modal: the panel had no way to start a guild at all,
## so a new player saw a locked Invite button and an empty roster.
func _on_create_guild() -> void:
	var fields := {"name": null, "tag": null}
	var builder := func(content: VBoxContainer, _modal) -> void:
		for spec in [["name", "Guild name", "3 or more characters", 32], ["tag", "Tag", "2 to 5 letters", 5]]:
			var key: String = spec[0]
			var label := Label.new()
			label.text = str(spec[1])
			content.add_child(label)
			var edit := LineEdit.new()
			edit.placeholder_text = str(spec[2])
			edit.max_length = int(spec[3])
			edit.custom_minimum_size = Vector2(0, 52)
			edit.add_theme_font_size_override("font_size", UIStyles.font_rung("title"))
			UIStyles.apply_accessibility(edit, str(spec[1]), str(spec[2]))
			content.add_child(edit)
			fields[key] = edit
	var on_confirm := func(_text: String) -> void:
		var name_edit = fields.get("name")
		var tag_edit = fields.get("tag")
		var gname: String = name_edit.text.strip_edges() if name_edit != null and is_instance_valid(name_edit) else ""
		var gtag: String = tag_edit.text.strip_edges() if tag_edit != null and is_instance_valid(tag_edit) else ""
		if not _guild_svc():
			return
		var gid: String = str(_guild_svc().create_guild(gname, gtag, _player_id))
		if gid != "":
			show_notification("Guild created.")
		else:
			show_notification("Could not create guild. Use 3 or more letters or numbers, and a tag of 2 to 5 letters.", false)
		_refresh_all()
	InteractionModal.show_content(self, "Create Guild", "Choose a name and a tag for your new guild.",
		builder, "Create", true, false, on_confirm, false)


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
