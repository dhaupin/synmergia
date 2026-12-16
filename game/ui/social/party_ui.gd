## PartyUI - the party roster, invites, kick and leave controls.
extends "res://ui/components/ui_panel.gd"
class_name PartyUI

const UIPanel = preload("res://ui/components/ui_panel.gd")

## Runtime autoload lookups (script-mode-safe; the bare identifiers
## fail compile when autoloads are absent -- script mode has no autoloads).
func _partyservice() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("PartyService")) if tree and tree.root else null

## PartyUI - Party management panel
## Migrated onto UIPanel base class.

var _members_list: ItemList
var _pending_list: ItemList
var _members_label: Label
var _pending_label: Label
var _party_empty: CenterContainer
var _invite_btn: Button
var _leave_btn: Button
var _disband_btn: Button

signal closed()  # Alias of panel_closed for back-compat.

func _ready() -> void:
	super._ready()
	_setup_accessibility()
	panel_closed.connect(func() -> void: closed.emit())
	_bind_service_signals()


## The panel's own accessibility pass, run after UIPanel._ready built "Panel"
## and its "Main" body. Both lists carried only their node names, so a screen
## reader announced "ItemList" twice with no way to tell members from invites;
## the buttons already say words. Every control keeps its own focus mode, so
## naming them adds no Tab stop.
func _setup_accessibility() -> void:
	focus_mode = Control.FOCUS_ALL
	UIStyles.apply_accessibility(self, "Party",
		"Party members and pending invites, with invite, leave and disband.",
		focus_mode)
	if _members_list != null:
		UIStyles.apply_accessibility(_members_list, "Party members",
			"One row per member with their class. The leader is marked with a star.",
			_members_list.focus_mode)
	if _pending_list != null:
		UIStyles.apply_accessibility(_pending_list, "Pending party invites",
			"Players invited to this party who have not answered yet.",
			_pending_list.focus_mode)

func _bind_service_signals() -> void:
	if not _partyservice():
		return
	var sigs := {
		"party_member_updated": _on_party_updated,
		"player_joined_party": _on_party_updated,
		"player_left_party": _on_party_updated,
		"party_disbanded": _on_party_disbanded,
		"party_invite_sent": _on_party_updated,
		"party_invite_accepted": _on_party_updated,
		"party_invite_declined": _on_party_updated,
		"party_invite_expired": _on_party_updated,
		"leader_changed": _on_party_updated,
		"loot_rule_changed": _on_party_updated,
	}
	for sig_name in sigs:
		if _partyservice().has_signal(sig_name):
			var handler = sigs[sig_name]
			if not _partyservice().get(sig_name).is_connected(handler):
				_partyservice().get(sig_name).connect(handler)


func _on_party_updated(_party_id: String = "", _pid: String = "", _reason: String = "") -> void:
	if is_open():
		_refresh_all()


func _on_party_disbanded(_party_id: String) -> void:
	close()

func _setup_panel() -> void:
	set_title("Party")
	set_panel_size(Vector2(350, 450))

## The sheet is one shade darker than the base; re-style the base box
## rather than building a second one.
func _setup_base_panel() -> PanelContainer:
	var panel := super()
	panel.add_theme_stylebox_override("panel",
		UIStyles.create_panel_style(UIStyles.COLORS.background_dark))
	return panel

## Centre the board in the canvas. Without this the pane sat flush in the
## top-left corner over the HUD.
func _seat_in_canvas() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	seat_board(Vector2(350, 450))

## A centered empty card instead of a lone line at the top of a blank list.
func _make_empty_state(title_text: String, hint_text: String) -> CenterContainer:
	var center := CenterContainer.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var card := PanelContainer.new()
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
	box.add_child(title)
	var hint := Label.new()
	hint.text = hint_text
	hint.theme_type_variation = "CaptionLabel"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	box.add_child(hint)
	return center

func _setup_content() -> void:
	var main := add_content_to_panel(get_panel())

	_members_label = Label.new()
	_members_label.text = "Members"
	_members_label.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	main.add_child(_members_label)

	_members_list = ItemList.new()
	_members_list.custom_minimum_size.y = 200
	main.add_child(_members_list)

	_pending_label = Label.new()
	_pending_label.text = "Pending Invites"
	_pending_label.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	main.add_child(_pending_label)

	_pending_list = ItemList.new()
	_pending_list.custom_minimum_size.y = 100
	main.add_child(_pending_list)

	_party_empty = _make_empty_state("No party yet",
		"Invite a player to start a party.")
	_party_empty.visible = false
	main.add_child(_party_empty)

	var btn_row := HBoxContainer.new()
	main.add_child(btn_row)

	# Three equal stops across the board: left as natural widths they bunched
	# at the left and left a third of the row empty.
	_invite_btn = Button.new()
	_invite_btn.text = "Invite"
	_invite_btn.theme_type_variation = "GoldButton"
	_invite_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_invite_btn.pressed.connect(_on_invite)
	btn_row.add_child(_invite_btn)

	_leave_btn = Button.new()
	_leave_btn.text = "Leave"
	_leave_btn.theme_type_variation = "DangerButton"
	_leave_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_leave_btn.pressed.connect(_on_leave)
	btn_row.add_child(_leave_btn)

	_disband_btn = Button.new()
	_disband_btn.text = "Disband"
	_disband_btn.theme_type_variation = "DangerButton"
	_disband_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_disband_btn.pressed.connect(_on_disband)
	btn_row.add_child(_disband_btn)

func _on_open() -> void:
	_seat_in_canvas()
	_refresh_all()

func refresh() -> void:
	_refresh_all()

func _in_party() -> bool:
	if not _partyservice():
		return false
	var party_data: Dictionary = _partyservice().get_player_party(_player_id)
	return not party_data.is_empty() and str(party_data.get("id", "")) != ""

func _refresh_all() -> void:
	var in_party: bool = _in_party()
	_members_label.visible = in_party
	_members_list.visible = in_party
	_pending_label.visible = in_party
	_pending_list.visible = in_party
	_party_empty.visible = not in_party
	_refresh_members()
	_refresh_pending()
	_leave_btn.disabled = not in_party
	_disband_btn.disabled = not in_party
	# Invite is the way to START a party from this panel: it stays enabled
	# without a party and names that job in its tooltip.
	_invite_btn.disabled = false
	_invite_btn.tooltip_text = "" if in_party else "Invite a player to start a party."
	var no_party_hint := "" if in_party else "Join or start a party first."
	_leave_btn.tooltip_text = no_party_hint
	_disband_btn.tooltip_text = no_party_hint

func _refresh_members() -> void:
	if not _members_list:
		return
	_members_list.clear()
	if not _in_party():
		return

	var party_data: Dictionary = _partyservice().get_player_party(_player_id)
	var party_id: String = str(party_data.get("id", ""))
	var members: Array = _partyservice().get_party_member_details(party_id)
	for member in members:
		var member_data: Dictionary = member
		var member_name: String = member_data.get("name", "?")
		var member_class: String = member_data.get("class", "?")
		var is_gm: bool = member_data.get("is_gm", false)
		var is_leader: bool = member_data.get("is_leader", false)
		var leader_icon: String = "*" if is_leader else ""
		var gm_icon: String = "" if is_gm else ""
		_members_list.add_item("%s %s%s [%s]" % [leader_icon, gm_icon, member_name, member_class])

func _refresh_pending() -> void:
	if not _pending_list:
		return
	_pending_list.clear()
	if not _in_party():
		return

	var party_data: Dictionary = _partyservice().get_player_party(_player_id)
	var party_id: String = str(party_data.get("id", ""))
	var pending: Array = _partyservice().get_pending_invites(party_id)
	for p in pending:
		var pending_data: Dictionary = p
		_pending_list.add_item("Invite: %s" % pending_data.get("player_name", "?"))

func _on_invite() -> void:
	InteractionModal.show_modal(self, "Invite to Party", "Enter player name:",
		"Invite", true, _invite_named)


func _invite_named(target_name: String) -> void:
	if target_name == "" or not _partyservice():
		return
	var ps := _partyservice()
	# No party yet: the first invite creates one with you as leader. Before
	# this, Invite opened a dialog and invite_player always refused with
	# "not in a party", while the panel offered no way to start one.
	if not _in_party():
		var started: String = str(ps.create_party(_player_id))
		if started == "":
			show_notification("Could not start a party.", false)
			_refresh_all()
			return
	var ok: bool = ps.invite_player(_player_id, target_name)
	show_notification("Invite sent." if ok else "Failed to send invite.", ok)
	_refresh_all()

func _on_leave() -> void:
	if _partyservice():
		var ok: bool = _partyservice().leave_party(_player_id)
		show_notification("Left the party." if ok else "Failed to leave the party.", ok)
		# Full refresh, not just the roster rows: leaving swaps the whole body
		# to the "No party yet" card even if no signal arrives.
		_refresh_all()

func _on_disband() -> void:
	if not _partyservice():
		return
	var party_data: Dictionary = _partyservice().get_player_party(_player_id)
	var party_id: String = party_data.get("id", "")
	if party_id != "":
		var ok: bool = _partyservice().disband_party(party_id)
		if ok:
			close()
