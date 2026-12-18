## PartyUI - the party roster, invites, kick and leave controls.
extends "res://ui/components/ui_panel.gd"
class_name PartyUI

const UIPanel = preload("res://ui/components/ui_panel.gd")

## The authored board: wide enough for "name [class] - Leader", tall enough
## for the roster, the pending invites, the status line and the action row.
const PANEL_W: float = 360.0
const PANEL_H: float = 520.0
## Roster/pending floors. Both lists EXPAND to fill the authored board on the
## 1280x720 canvas; on the 800x450 floor they shrink to these and the board
## still fits inside the base 92% clamp.
const MEMBERS_MIN: float = 96.0
const PENDING_MIN: float = 44.0
## The status line's one-line floor (body rung).
const STATUS_MIN: float = 20.0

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
var _pending_empty: Label
var _status_label: Label
var _party_empty: CenterContainer
var _invite_btn: Button
var _leave_btn: Button
var _disband_btn: Button

## The last action's sentence, shown on the status line until the next open.
var _last_message: String = ""
var _last_ok: bool = true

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
			"One row per member with their class. The leader is named Leader.",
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
	# Close ONCE: disband_party emits this signal synchronously, so the press
	# handler and the signal both land here -- a second close() emitted
	# panel_closed twice and the back stack popped one panel too many.
	if is_open():
		close()

func _setup_panel() -> void:
	set_title("Party")
	set_panel_size(Vector2(PANEL_W, PANEL_H))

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
	seat_board(Vector2(PANEL_W, PANEL_H))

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
	title.name = "EmptyTitle"
	title.text = title_text
	UIStyles.apply_panel_title(title)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	var hint := Label.new()
	hint.name = "EmptyHint"
	hint.text = hint_text
	hint.theme_type_variation = "CaptionLabel"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(hint)
	return center

## THE ONE SECTION HEADING (the Settings pane's law): the gold accent at the
## body rung. "Members" and "Pending Invites" were muted labels with a private
## colour override, so a section title read like a caption above its own list.
func _add_section_heading(parent: VBoxContainer, text: String, line_name: String) -> Label:
	var section := Label.new()
	section.name = line_name
	section.text = text
	section.add_theme_color_override("font_color", UIStyles.COLORS.accent_gold)
	section.add_theme_font_size_override("font_size", UIStyles.font_rung("body"))
	parent.add_child(section)
	return section

## The tap floor for the action row. The button box alone draws 39 px at
## 1280x720, under the 44 px finger floor.
func _action_floor() -> float:
	return maxf(36.0, UIStyles.tap_floor())

func _setup_content() -> void:
	var main := add_content_to_panel(get_panel())

	_members_label = _add_section_heading(main, "Members", "MembersHeading")

	_members_list = ItemList.new()
	_members_list.name = "MembersList"
	_members_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_members_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_members_list.custom_minimum_size = Vector2(0, MEMBERS_MIN)
	main.add_child(_members_list)

	_pending_label = _add_section_heading(main, "Pending Invites", "PendingHeading")

	_pending_list = ItemList.new()
	_pending_list.name = "PendingList"
	_pending_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_pending_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_pending_list.size_flags_stretch_ratio = 0.5
	_pending_list.custom_minimum_size = Vector2(0, PENDING_MIN)
	main.add_child(_pending_list)

	# One line under the heading while nobody is invited, instead of a blank
	# 100 px list box.
	_pending_empty = Label.new()
	_pending_empty.name = "PendingEmpty"
	_pending_empty.text = "No pending invites."
	_pending_empty.theme_type_variation = "CaptionLabel"
	_pending_empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pending_empty.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_pending_empty.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_pending_empty.custom_minimum_size = Vector2(0, PENDING_MIN)
	_pending_empty.visible = false
	main.add_child(_pending_empty)

	_party_empty = _make_empty_state("No party yet",
		"Invite a player to start a party.")
	_party_empty.visible = false
	main.add_child(_party_empty)

	# THE ONE STATUS LINE (the Bank pane's VaultStatus): what the party is
	# ("2 members - Loot: round robin.") or what the last action answered.
	# A live region, so a screen reader hears the answer too.
	_status_label = Label.new()
	_status_label.name = "PartyStatus"
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_status_label.clip_text = true
	_status_label.custom_minimum_size = Vector2(0, STATUS_MIN)
	_status_label.add_theme_font_size_override("font_size", UIStyles.font_rung("body"))
	_status_label.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	UIStyles.set_live_region(_status_label, UIStyles.LIVE_POLITE)
	main.add_child(_status_label)

	var btn_row := HBoxContainer.new()
	btn_row.name = "PartyActions"
	main.add_child(btn_row)

	# Three equal stops across the board: left as natural widths they bunched
	# at the left and left a third of the row empty.
	_invite_btn = Button.new()
	_invite_btn.name = "InviteButton"
	_invite_btn.text = "Invite"
	_invite_btn.theme_type_variation = "GoldButton"
	_invite_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_invite_btn.tooltip_text = "Invite a player to the party."
	UIStyles.apply_accessibility(_invite_btn, "Invite",
		"Invite a player to the party. Starts a party when you have none.")
	_invite_btn.pressed.connect(_on_invite)
	btn_row.add_child(_invite_btn)

	_leave_btn = Button.new()
	_leave_btn.name = "LeaveButton"
	_leave_btn.text = "Leave"
	_leave_btn.theme_type_variation = "DangerButton"
	_leave_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UIStyles.apply_accessibility(_leave_btn, "Leave", "Leave the party.")
	_leave_btn.pressed.connect(_on_leave)
	btn_row.add_child(_leave_btn)

	_disband_btn = Button.new()
	_disband_btn.name = "DisbandButton"
	_disband_btn.text = "Disband"
	_disband_btn.theme_type_variation = "DangerButton"
	_disband_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UIStyles.apply_accessibility(_disband_btn, "Disband",
		"Disband the party for every member. Only the party leader can do this.")
	_disband_btn.pressed.connect(_on_disband)
	btn_row.add_child(_disband_btn)

func _on_open() -> void:
	_seat_in_canvas()
	var vp := get_viewport()
	if vp != null and not vp.size_changed.is_connected(_on_viewport_resized):
		vp.size_changed.connect(_on_viewport_resized)
	_last_message = ""
	_last_ok = true
	_refresh_floor_sizes()
	_refresh_all()

## The pane is built while the world boots, often before the window has its
## final size, so the tap floor baked into the actions can be stale. Re-read
## it on every open and resize (the guild pane's law).
func _refresh_floor_sizes() -> void:
	var floor_h: float = _action_floor()
	for btn in [_invite_btn, _leave_btn, _disband_btn]:
		if btn != null and is_instance_valid(btn):
			(btn as Button).custom_minimum_size.y = floor_h

func _on_viewport_resized() -> void:
	if not visible:
		return
	_refresh_floor_sizes()

func refresh() -> void:
	_refresh_all()

func _in_party() -> bool:
	if not _partyservice():
		return false
	var party_data: Dictionary = _partyservice().get_player_party(_player_id)
	return not party_data.is_empty() and str(party_data.get("id", "")) != ""

## Only the leader may disband: the panel used to offer Disband to every
## member and let the press fail in the service.
func _is_leader() -> bool:
	if not _partyservice():
		return false
	var party_data: Dictionary = _partyservice().get_player_party(_player_id)
	return not party_data.is_empty() and str(party_data.get("leader_id", "")) == _player_id

func _refresh_all() -> void:
	var in_party: bool = _in_party()
	var leader: bool = _is_leader()
	_members_label.visible = in_party
	_members_list.visible = in_party
	_pending_label.visible = in_party
	_party_empty.visible = not in_party
	_refresh_members()
	_refresh_pending()
	_leave_btn.disabled = not in_party
	_disband_btn.disabled = not in_party or not leader
	_leave_btn.tooltip_text = "" if in_party else "Join or start a party first."
	if not in_party:
		_disband_btn.tooltip_text = "Join or start a party first."
	elif not leader:
		_disband_btn.tooltip_text = "Only the party leader can disband."
	else:
		_disband_btn.tooltip_text = ""
	# Invite is the way to START a party from this panel: it stays enabled
	# without a party and names that job in its tooltip.
	_invite_btn.disabled = false
	_invite_btn.tooltip_text = "" if in_party else "Invite a player to start a party."
	_refresh_status()

## The status line's one sentence: the last action's answer in its ink, else
## the party's own summary (size and loot rule) in the muted ink.
func _refresh_status() -> void:
	if _status_label == null:
		return
	var text: String = _last_message
	var ink: Color = UIStyles.COLORS.text_secondary
	if text == "" and _in_party():
		text = _party_summary()
	elif text != "":
		ink = UIStyles.COLORS.accent_green if _last_ok else UIStyles.COLORS.error
	_status_label.text = text
	_status_label.tooltip_text = text
	_status_label.add_theme_color_override("font_color", ink)

func _party_summary() -> String:
	if not _partyservice() or not _in_party():
		return ""
	var party_data: Dictionary = _partyservice().get_player_party(_player_id)
	var count: int = _partyservice().get_party_size(str(party_data.get("id", "")))
	var rule: int = int(_partyservice().get_loot_rule(_player_id))
	var rule_name: String = str(_partyservice().loot_rule_label(rule))
	return "%d member%s - Loot: %s." % [count, "" if count == 1 else "s", rule_name]

## One status line, one sentence: the words and the tooltip never disagree.
func _set_status(text: String, ok: bool) -> void:
	_last_message = text
	_last_ok = ok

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
		var member_name: String = str(member_data.get("name", "?"))
		var member_class: String = str(member_data.get("class", "?"))
		# The leader and a GM are named in WORDS at the row's end: a lone
		# asterisk glyph read as punctuation and its meaning lived only in a
		# screen-reader hint.
		var tags: Array[String] = []
		if bool(member_data.get("is_leader", false)):
			tags.append("Leader")
		if bool(member_data.get("is_gm", false)):
			tags.append("GM")
		var row_text: String = "%s [%s]" % [member_name, member_class]
		if not tags.is_empty():
			row_text += " - " + " - ".join(tags)
		_members_list.add_item(row_text)

func _refresh_pending() -> void:
	if not _pending_list:
		return
	_pending_list.clear()
	if not _in_party():
		_pending_list.visible = false
		if _pending_empty != null:
			_pending_empty.visible = false
		return

	var party_data: Dictionary = _partyservice().get_player_party(_player_id)
	var party_id: String = str(party_data.get("id", ""))
	var pending: Array = _partyservice().get_pending_invites(party_id)
	for p in pending:
		var pending_data: Dictionary = p
		_pending_list.add_item("Invite: %s" % pending_data.get("player_name", "?"))
	var has_rows: bool = not pending.is_empty()
	_pending_list.visible = has_rows
	if _pending_empty != null:
		_pending_empty.visible = not has_rows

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
			_set_status("Could not start a party.", false)
			show_notification("Could not start a party.", false)
			_refresh_all()
			return
	var ok: bool = ps.invite_player(_player_id, target_name)
	_set_status(("Invite sent to %s." % target_name) if ok else ("Could not invite %s." % target_name), ok)
	show_notification("Invite sent." if ok else "Failed to send invite.", ok)
	_refresh_all()

func _on_leave() -> void:
	if _partyservice():
		var ok: bool = _partyservice().leave_party(_player_id)
		_set_status("Left the party." if ok else "Could not leave the party.", ok)
		show_notification("Left the party." if ok else "Failed to leave the party.", ok)
		# Full refresh, not just the roster rows: leaving swaps the whole body
		# to the "No party yet" card even if no signal arrives.
		_refresh_all()

func _on_disband() -> void:
	if not _partyservice():
		return
	if not _is_leader():
		_set_status("Only the party leader can disband.", false)
		show_notification("Only the party leader can disband.", false)
		_refresh_all()
		return
	var party_data: Dictionary = _partyservice().get_player_party(_player_id)
	var party_id: String = str(party_data.get("id", ""))
	if party_id != "":
		if _partyservice().disband_party(party_id):
			if is_open():
				close()
		else:
			_set_status("Could not disband the party.", false)
			_refresh_all()
