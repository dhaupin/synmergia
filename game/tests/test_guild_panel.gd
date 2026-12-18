## test_guild_panel - the Guild pane tells the truth in every state.
##
## Pass 6's AAA sweep of the social panes found the Guild Management board
## carrying five defects a player meets on the first open:
##
##   * the Settings tab was a heading over two buttons: an officer could not
##     see the guild's name, tag, leader or message of the day in the pane;
##   * the Invites tab told a player in NO guild to "Invite a player to this
##     guild to see them here" while Invite Player was locked;
##   * a locked Invite / Create / Leave button said why only in a hover
##     tooltip, so touch and keyboard players saw a dead button;
##   * the section headings ("Pending Invites", "Guild settings") were muted
##     body-rung labels instead of the gold heading the Settings pane uses,
##     and the member count painted its own colour instead of the CaptionLabel
##     variation;
##   * the Invites action row had no tap-floor height of its own.
##
## The gate builds the REAL pane, drives the REAL GuildService, and reads the
## labels, the disabled states and the tooltips the player actually gets.
## Run: bash scripts/godot_test_runner.sh test_guild_panel
extends SceneTree

const GUILD_UI := "res://ui/social/guild_ui.gd"
const UIStyles := preload("res://ui/components/ui_styles.gd")

const LEAD := "gpanel_lead"
const RECRUIT := "gpanel_recruit"

var _pass: int = 0
var _fail: int = 0
var _ui: Node = null
var _gs: Node = null


func _initialize() -> void:
	await process_frame
	await _run()
	print("GUILD_PANEL: %d passed, %d failed" % [_pass, _fail])
	if _pass == 0:
		print("FAIL: no assertions ran (the pane did not build)")
		quit(1)
		return
	quit(1 if _fail > 0 else 0)


func _run() -> void:
	_gs = root.get_node_or_null("GuildService")
	_check("GuildService autoload is present", _gs != null)
	if _gs == null:
		return
	# A clean slate for the probe leader (a previous killed run may have left one).
	if _gs.is_in_guild(LEAD):
		_gs.disband_guild(LEAD)
	var script: Script = load(GUILD_UI)
	_check("the Guild pane script loads", script != null)
	if script == null:
		return
	_ui = script.new()
	root.add_child(_ui)
	await process_frame
	_ui.open(LEAD)
	await _frames(3)
	_ui._refresh_all()
	await _frames(2)

	await _leg_no_guild()
	await _leg_in_guild()
	await _leg_invite_pending()

	# Cleanup: disband the probe guild so the gate leaves no roster behind.
	if _gs.is_in_guild(LEAD):
		_gs.disband_guild(LEAD)
	_ui.queue_free()
	await process_frame


func _frames(n: int) -> void:
	for i in range(n):
		await process_frame


func _label_with_text(page: Node, text: String) -> Label:
	for child in page.find_children("*", "Label", true, false):
		var label := child as Label
		if label != null and label.text == text and String(label.theme_type_variation) == "":
			return label
	return null


func _empty_title(center: CenterContainer) -> String:
	var label := center.find_child("EmptyTitle", true, false) as Label
	return label.text if label != null else ""


func _empty_hint(center: CenterContainer) -> String:
	var label := center.find_child("EmptyHint", true, false) as Label
	return label.text if label != null else ""


func _leg_no_guild() -> void:
	# --- Members tab, in no guild -------------------------------------------
	_check("Members: the empty card replaces the blank list",
		_ui._members_empty.visible and not _ui._members_list.visible)
	_check("Members: the card says there is no guild yet",
		_empty_title(_ui._members_empty) == "No guild yet",
		_empty_title(_ui._members_empty))

	# --- Invites tab, in no guild -------------------------------------------
	var invites_page: Node = _ui._pages.get_child(1)
	var invite_heading := _label_with_text(invites_page, "Pending Invites")
	_check("Invites: the section heading exists", invite_heading != null)
	if invite_heading != null:
		_check("Invites: the heading wears the gold accent (not muted text_secondary)",
			invite_heading.get_theme_color("font_color").is_equal_approx(UIStyles.COLORS.accent_gold),
			str(invite_heading.get_theme_color("font_color")))
		_check("Invites: the heading sits on the body rung",
			invite_heading.get_theme_font_size("font_size") == UIStyles.font_rung("body"),
			str(invite_heading.get_theme_font_size("font_size")))
	_check("Invites: the empty card speaks for a player in no guild",
		_ui._pending_empty.visible and _empty_title(_ui._pending_empty) == "No guild yet",
		_empty_title(_ui._pending_empty))
	_check("Invites: the card does NOT tell a guildless player to invite 'this guild'",
		not _empty_hint(_ui._pending_empty).contains("this guild"),
		_empty_hint(_ui._pending_empty))
	_check("Invites: the hint line is empty while the card carries the copy",
		_ui._invite_hint.text == "", _ui._invite_hint.text)
	_check("Invites: Invite Player is locked with a reason in its tooltip",
		_ui._invite_btn.disabled and _ui._invite_btn.tooltip_text == "Join a guild first.",
		_ui._invite_btn.tooltip_text)

	# --- Settings tab, in no guild ------------------------------------------
	var settings_page: Node = _ui._pages.get_child(2)
	var settings_heading := _label_with_text(settings_page, "Guild settings")
	_check("Settings: the heading exists and wears the gold accent",
		settings_heading != null
			and settings_heading.get_theme_color("font_color").is_equal_approx(UIStyles.COLORS.accent_gold))
	var floor_h: float = maxf(_ui.TAB_MIN, UIStyles.tap_floor())
	_check("Settings: Create Guild and Leave Guild each carry the tap floor",
		_ui._create_btn.custom_minimum_size.y >= floor_h - 0.01
			and _ui._leave_btn.custom_minimum_size.y >= floor_h - 0.01,
		"create=%.1f leave=%.1f floor=%.1f" % [
			_ui._create_btn.custom_minimum_size.y, _ui._leave_btn.custom_minimum_size.y, floor_h])
	_check("Settings: the summary card says 'Not in a guild'",
		_ui._guild_card.visible and _ui._guild_title.text == "Not in a guild",
		_ui._guild_title.text)
	_check("Settings: the summary card says what to do instead",
		_ui._guild_detail.text.contains("Create a guild") or _ui._guild_detail.text.contains("ask a leader"),
		_ui._guild_detail.text)
	_check("Settings: the MOTD line is hidden in no guild", not _ui._guild_motd.visible)
	_check("Settings: Create Guild is the live action",
		not _ui._create_btn.disabled)
	_check("Settings: Leave Guild is locked with a reason",
		_ui._leave_btn.disabled and _ui._leave_btn.tooltip_text == "You are not in a guild.",
		_ui._leave_btn.tooltip_text)


func _leg_in_guild() -> void:
	var gid: String = str(_gs.create_guild("Panel Probe", "PP", LEAD))
	_check("the probe guild is created", gid != "")
	if gid == "":
		return
	_ui._refresh_all()
	await _frames(2)

	# --- Members tab, in a guild --------------------------------------------
	_check("Members: the roster replaces the empty card",
		_ui._members_list.visible and not _ui._members_empty.visible)
	_check("Members: the leader row reads 'name [Guildmaster]'",
		_ui._members_list.item_count == 1 and _ui._members_list.get_item_text(0) == "%s [Guildmaster]" % LEAD,
		_ui._members_list.get_item_text(0) if _ui._members_list.item_count > 0 else "<no rows>")
	_check("Members: the count is on the CaptionLabel variation, not a private colour",
		String(_ui._members_info.theme_type_variation) == "CaptionLabel"
			and not _ui._members_info.has_theme_color_override("font_color"),
		String(_ui._members_info.theme_type_variation))
	_check("Members: the count says one member", _ui._members_info.text == "1 member", _ui._members_info.text)

	# --- Invites tab, in a guild --------------------------------------------
	_check("Invites: Invite Player is live in a guild", not _ui._invite_btn.disabled)
	_check("Invites: the empty card is back to 'No pending invites'",
		_ui._pending_empty.visible and _empty_title(_ui._pending_empty) == "No pending invites",
		_empty_title(_ui._pending_empty))
	_check("Invites: the card hints how to fill the list",
		_empty_hint(_ui._pending_empty) == "Invite a player to this guild to see them here.",
		_empty_hint(_ui._pending_empty))
	_check("Invites: the hint line stays empty while the list is empty",
		_ui._invite_hint.text == "", _ui._invite_hint.text)
	var floor_h: float = maxf(_ui.TAB_MIN, UIStyles.tap_floor())
	_check("Invites: Invite Player carries the tap floor",
		_ui._invite_btn.custom_minimum_size.y >= floor_h - 0.01,
		"invite=%.1f floor=%.1f" % [_ui._invite_btn.custom_minimum_size.y, floor_h])
	# Drawn height once the tab is on screen: the floor is a pixel law, not a request.
	_ui._on_section_selected(1)
	await _frames(3)
	_check("Invites: the DRAWN Invite Player button is at least the tap floor tall",
		_ui._invite_btn.size.y >= floor_h - 0.01,
		"drawn=%.1f floor=%.1f" % [_ui._invite_btn.size.y, floor_h])
	_ui._on_section_selected(0)
	await _frames(2)

	# --- Settings tab, in a guild -------------------------------------------
	_check("Settings: the summary names the guild and its tag",
		_ui._guild_title.text == "Panel Probe [PP]", _ui._guild_title.text)
	_check("Settings: the summary gives member count and leader",
		_ui._guild_detail.text == "1 member - Leader: %s" % LEAD, _ui._guild_detail.text)
	_check("Settings: the summary shows the message of the day",
		_ui._guild_motd.visible and _ui._guild_motd.text == "Message of the day: Welcome to the guild!",
		_ui._guild_motd.text)
	_check("Settings: Create Guild is locked in a guild with a reason",
		_ui._create_btn.disabled and _ui._create_btn.tooltip_text == "You are already in a guild.",
		_ui._create_btn.tooltip_text)
	_check("Settings: Leave Guild is live in a guild", not _ui._leave_btn.disabled)


func _leg_invite_pending() -> void:
	var ok: bool = bool(_gs.invite_player(LEAD, RECRUIT))
	_check("the probe leader invites a player", ok)
	_ui._refresh_all()
	await _frames(2)
	_check("Invites: a pending invite shows in the list",
		_ui._pending_list.visible and not _ui._pending_empty.visible
			and _ui._pending_list.item_count == 1
			and _ui._pending_list.get_item_text(0) == "Invite: %s" % RECRUIT,
		_ui._pending_list.get_item_text(0) if _ui._pending_list.item_count > 0 else "<no rows>")
	_check("Invites: the hint line explains the list once it has rows",
		_ui._invite_hint.text == "Invited players stay listed here until they answer.",
		_ui._invite_hint.text)
	_check("Invites: the hint line's tooltip carries the same words",
		_ui._invite_hint.tooltip_text == _ui._invite_hint.text)


func _check(label: String, cond: bool, detail: String = "") -> void:
	_checks(label, cond, detail)


func _checks(label: String, cond: bool, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("  ok   %s" % label)
	else:
		_fail += 1
		print("  FAIL %s%s" % [label, (" (%s)" % detail) if detail != "" else ""])
