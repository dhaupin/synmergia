## AdminDashboard - In-game admin UI panel
## Uses UIStyles for consistent theming
## Provides visual interface for admin commands and player management
extends "res://ui/components/ui_panel.gd"
class_name AdminDashboard

## Runtime autoload lookup (script-mode-safe; the bare
## identifier fails compile when autoloads are absent -- script mode has no autoloads).
func ars() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("AutoResponseService")) if tree and tree.root else null

## Runtime autoload lookup (script-mode-safe; the bare
## identifier fails compile when autoloads are absent -- script mode has no autoloads).
func pmgr() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("PermissionManager")) if tree and tree.root else null

func glog() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("GameLog")) if tree and tree.root else null
const AdminShell = preload("res://core/admin/admin_shell.gd")
const AdminCatalogScript = preload("res://core/admin/admin_catalog.gd")
const DragScroll = preload("res://ui/components/drag_scroll.gd")

## The toolbar's F12 toggle listens for this; the call site connected it
## long before the signal existed, so every open errored.
signal closed


## The dashboard's tabs: the shared TabBar row (TabButton stops, one ButtonGroup)
## over a page host. `Tabs` is the holder the door tests find; `TabBar` and
## `Pages` live inside it, and only the chosen page is visible.
var _tab_bar: HBoxContainer
var _pages: VBoxContainer
var _current_tab: int = 0
var _terminal_output: RichTextLabel
var _command_input: LineEdit
var _history_index: int = -1

## Player list
var _player_list: ItemList
var _selected_player: String = ""

## Admin shell reference
var _shell: AdminShell
var _admin_id: String = ""


## Escape [ and ] for BBCode safety
static func _esc(text: String) -> String:
	return text.replace("[", "[lb]")


## One palette ink for a BBCode tag: the hex of the UIStyles.COLORS entry.
static func _ink(key: String) -> String:
	return UIStyles.COLORS[key].to_html()


## The tap floor of the live glass: every button, field and toggle takes it.
func _floor() -> float:
	return maxf(36.0, UIStyles.tap_floor())


## One admin action: the base factory's accessible button, a theme variation
## and the tap floor, so no tab builds a bare engine-styled Button.
func _action_button(text: String, variation: String, tooltip: String) -> Button:
	var btn := create_accessible_button(text, tooltip)
	btn.theme_type_variation = variation
	btn.custom_minimum_size.y = _floor()
	return btn


func _ready() -> void:
	# The base pass boots hidden, builds Panel/Main and runs the standard header
	# (title + close X) BEFORE _setup_content(), so the dashboard is one box with
	# every other panel instead of a hand-rolled full-rect VBox beside the base's.
	super._ready()
	# Get or create admin shell
	_shell = AdminShell.new()
	add_child(_shell)
	_shell.command_executed.connect(_on_command_executed)

	# _refresh_player_list clears _player_list, which _setup_content built.
	_refresh_player_list()
	_bind_admin_signals()

	# Auto-refresh player list
	var timer := Timer.new()
	timer.wait_time = 5.0
	timer.timeout.connect(_refresh_player_list)
	add_child(timer)
	timer.start()

func _on_close() -> void:
	closed.emit()

func _setup_panel() -> void:
	# Runs BEFORE the base builds Panel, so set_panel_size is remembered and
	# applied by _setup_base_panel; _clamp_panel_to_viewport keeps it on screen.
	set_title("Admin Dashboard")
	set_panel_size(Vector2(1100, 700))

func _setup_content() -> void:
	var main := add_content_to_panel(get_panel())
	main.add_theme_constant_override("separation", UIStyles.space("sm"))

	# Tab host: the shared row over a page host, no stock TabContainer.
	var tab_holder := VBoxContainer.new()
	tab_holder.name = "Tabs"
	tab_holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tab_holder.add_theme_constant_override("separation", UIStyles.space("sm"))
	main.add_child(tab_holder)
	_tab_bar = UIStyles.create_tab_row([
		{"id": 0, "name": "Shell"},
		{"id": 1, "name": "Catalog"},
		{"id": 2, "name": "Players"},
		{"id": 3, "name": "Restrictions"},
		{"id": 4, "name": "Stats"},
		{"id": 5, "name": "Settings"},
	], _on_tab_changed)
	_tab_bar.custom_minimum_size.y = _floor()
	tab_holder.add_child(_tab_bar)
	_pages = VBoxContainer.new()
	_pages.name = "Pages"
	_pages.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tab_holder.add_child(_pages)

	# Create tabs
	_create_shell_tab()
	_create_catalog_tab()
	_create_players_tab()
	_create_restrictions_tab()
	_create_stats_tab()
	_create_settings_tab()

	# Status bar
	var status_bar := HBoxContainer.new()
	status_bar.name = "StatusBar"
	status_bar.custom_minimum_size.y = float(UIStyles.space("xl"))
	var status := Label.new()
	status.name = "StatusLabel"
	status.text = "Admin Shell Ready"
	status.theme_type_variation = "CaptionLabel"
	status_bar.add_child(status)
	main.add_child(status_bar)

## Add one page and show only the first. The stop labels come from the tab row;
## each page keeps its own name so `_on_tab_changed` can match it.
func _add_page(page: Control) -> void:
	# Each page fills the host the way a TabContainer page filled its content
	# rect: without EXPAND_FILL a VBox child only takes its minimum height, so
	# the terminal and catalog had no room to scroll inside themselves.
	page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_pages.add_child(page)
	page.visible = _pages.get_child_count() == 1

func _create_shell_tab() -> void:
	var tab := VBoxContainer.new()
	tab.name = "Shell"
	_add_page(tab)

	# Terminal output
	_terminal_output = RichTextLabel.new()
	_terminal_output.name = "TerminalOutput"
	_terminal_output.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_terminal_output.bbcode_enabled = true
	_terminal_output.scroll_following = true
	_terminal_output.add_theme_color_override("default_color", UIStyles.COLORS.text_primary)
	_terminal_output.add_theme_color_override("selection_color", UIStyles.COLORS.accent_green_deep)
	_terminal_output.add_theme_constant_override("line_separation", UIStyles.space("xs"))
	UIStyles.apply_accessibility(_terminal_output, "Admin terminal",
		"Output of the admin commands. Type help for the command list.", Control.FOCUS_NONE)
	tab.add_child(_terminal_output)

	# Initial message
	_terminal_output.append_text("[color=%s]Welcome to Admin Shell[/color]\n" % _ink("info"))
	_terminal_output.append_text("[color=%s]Type 'help' for commands, 'toggles' for settings[/color]\n\n" % _ink("text_secondary"))

	# Command input
	var input_container := HBoxContainer.new()
	input_container.name = "InputRow"
	input_container.custom_minimum_size.y = _floor()

	var prompt := Label.new()
	prompt.name = "Prompt"
	prompt.text = "> "
	prompt.add_theme_color_override("font_color", UIStyles.COLORS.success)
	input_container.add_child(prompt)

	_command_input = LineEdit.new()
	_command_input.name = "CommandInput"
	_command_input.placeholder_text = "Type a command..."
	_command_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_command_input.custom_minimum_size.y = _floor()
	_command_input.tooltip_text = "Type an admin command and press Enter"
	UIStyles.apply_accessibility(_command_input, "Admin command",
		"Type an admin command and press Enter", Control.FOCUS_ALL)
	_command_input.text_submitted.connect(_on_command_submitted)
	_command_input.gui_input.connect(_on_input_gui_input)
	input_container.add_child(_command_input)

	tab.add_child(input_container)

## The spawn/manage catalog: browse the live data and spawn through the
## owning service (SpawnService / inventory / ZoneManager / QuestService /
## SkillAcademyService). The panel is the AdminCatalog Control.
func _create_catalog_tab() -> void:
	var tab := VBoxContainer.new()
	tab.name = "Catalog"
	_add_page(tab)
	var catalog = AdminCatalogScript.new()
	catalog.name = "AdminCatalog"
	catalog.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tab.add_child(catalog)


func _create_players_tab() -> void:
	var tab := VBoxContainer.new()
	tab.name = "Players"
	_add_page(tab)

	# Toolbar
	var toolbar := HBoxContainer.new()
	toolbar.name = "PlayersToolbar"
	toolbar.custom_minimum_size.y = _floor()
	toolbar.add_theme_constant_override("separation", UIStyles.space("sm"))

	var refresh_btn := _action_button("Refresh", "GhostButton", "Reload the player list")
	refresh_btn.name = "RefreshPlayers"
	refresh_btn.pressed.connect(_refresh_player_list)
	toolbar.add_child(refresh_btn)

	var search_input := LineEdit.new()
	search_input.name = "PlayerSearch"
	search_input.placeholder_text = "Search players..."
	search_input.custom_minimum_size.y = _floor()
	search_input.tooltip_text = "Filter the player list by name"
	UIStyles.apply_accessibility(search_input, "Search players",
		"Filter the player list by name", Control.FOCUS_ALL)
	search_input.text_changed.connect(_on_player_search)
	search_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	toolbar.add_child(search_input)

	tab.add_child(toolbar)

	# Player list
	_player_list = ItemList.new()
	_player_list.name = "PlayerList"
	_player_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	UIStyles.apply_accessibility(_player_list, "Players",
		"Select a player, then use the action buttons below", Control.FOCUS_ALL)
	_player_list.item_selected.connect(_on_player_selected)
	tab.add_child(_player_list)

	# Actions for selected player
	var actions := HBoxContainer.new()
	actions.name = "PlayerActions"
	actions.custom_minimum_size.y = _floor()
	actions.add_theme_constant_override("separation", UIStyles.space("sm"))

	var lookup_btn := _action_button("Lookup", "GhostButton", "Show the selected player's records in the shell")
	lookup_btn.name = "LookupButton"
	lookup_btn.pressed.connect(_lookup_selected_player)
	actions.add_child(lookup_btn)

	var mute_btn := _action_button("Mute", "GhostButton", "Mute the selected player for 5 minutes")
	mute_btn.name = "MuteButton"
	mute_btn.pressed.connect(_mute_selected_player)
	actions.add_child(mute_btn)

	var kick_btn := _action_button("Kick", "DangerButton", "Kick the selected player")
	kick_btn.name = "KickButton"
	kick_btn.pressed.connect(_kick_selected_player)
	actions.add_child(kick_btn)

	var restrict_btn := _action_button("Restrict", "DangerButton", "Restrict the selected player for 10 minutes")
	restrict_btn.name = "RestrictButton"
	restrict_btn.pressed.connect(_restrict_selected_player)
	actions.add_child(restrict_btn)

	tab.add_child(actions)

func _create_restrictions_tab() -> void:
	var tab := VBoxContainer.new()
	tab.name = "Restrictions"
	_add_page(tab)

	# Toolbar
	var toolbar := HBoxContainer.new()
	toolbar.name = "RestrictionsToolbar"
	toolbar.custom_minimum_size.y = _floor()

	var view_all_btn := _action_button("View All Restrictions", "GhostButton", "Run the restrictions report in the shell")
	view_all_btn.name = "ViewAllRestrictions"
	view_all_btn.pressed.connect(func(): _shell.execute("restrictions", _admin_id))
	toolbar.add_child(view_all_btn)

	toolbar.add_child(Control.new())  # Spacer

	tab.add_child(toolbar)

	# Restrictions display (rich text)
	var restrictions_output := RichTextLabel.new()
	restrictions_output.size_flags_vertical = Control.SIZE_EXPAND_FILL
	restrictions_output.bbcode_enabled = true
	restrictions_output.add_theme_color_override("default_color", UIStyles.COLORS.text_primary)
	restrictions_output.name = "RestrictionsOutput"
	UIStyles.apply_accessibility(restrictions_output, "Restrictions report",
		"Muted and restricted players", Control.FOCUS_NONE)
	tab.add_child(restrictions_output)

	# Quick actions
	var quick_actions := HBoxContainer.new()
	quick_actions.name = "RestrictionsActions"
	quick_actions.custom_minimum_size.y = _floor()

	var unmute_all_btn := _action_button("Unmute All", "GhostButton", "Unmute every muted player")
	unmute_all_btn.name = "UnmuteAllButton"
	unmute_all_btn.pressed.connect(_unmute_all_players)
	quick_actions.add_child(unmute_all_btn)

	tab.add_child(quick_actions)

func _create_stats_tab() -> void:
	var tab := VBoxContainer.new()
	tab.name = "Stats"
	_add_page(tab)

	# Stats output
	var stats_output := RichTextLabel.new()
	stats_output.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stats_output.bbcode_enabled = true
	stats_output.add_theme_color_override("default_color", UIStyles.COLORS.text_primary)
	stats_output.name = "StatsOutput"
	UIStyles.apply_accessibility(stats_output, "Server stats report",
		"Live server statistics", Control.FOCUS_NONE)
	tab.add_child(stats_output)

	# Refresh button
	var refresh_btn := _action_button("Refresh Stats", "GhostButton", "Run the stats report in the shell")
	refresh_btn.name = "RefreshStats"
	# A page action hugs its label like the other tabs' buttons; only the
	# report above fills the page.
	refresh_btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	refresh_btn.pressed.connect(func(): _shell.execute("stats", _admin_id))
	tab.add_child(refresh_btn)

func _create_settings_tab() -> void:
	var tab: ScrollContainer = DragScroll.new()
	tab.name = "Settings"
	_add_page(tab)

	var content := VBoxContainer.new()
	content.name = "SettingsBody"
	content.add_theme_constant_override("separation", UIStyles.space("sm"))
	tab.set_content(content)

	# Section: Security Alerts
	var section1 := _create_settings_section("Security/QoS Alerts")
	section1.name = "SecuritySection"
	content.add_child(section1)

	var alerts_on := _settings_checkbox("AlertsToggle", "Enable Security Alerts to Players",
		GameConfig.Security.ENABLE_SECURITY_ALERTS, "Tell players when a security alert fires")
	section1.add_child(alerts_on)

	var rate_alerts := _settings_checkbox("RateLimitToggle", "Alert on Rate Limit",
		GameConfig.Security.ALERT_ON_RATE_LIMIT, "Tell players when they hit a rate limit")
	section1.add_child(rate_alerts)

	var restrict_alerts := _settings_checkbox("RestrictionAlertToggle", "Alert on Restriction",
		GameConfig.Security.ALERT_ON_RESTRICTION, "Tell players when a restriction lands")
	section1.add_child(restrict_alerts)

	var exploit_alerts := _settings_checkbox("ExploitAlertToggle", "Alert on Exploit Detected (NOT RECOMMENDED)",
		GameConfig.Security.ALERT_ON_EXPLOIT_DETECTED, "Tell players when an exploit is detected")
	section1.add_child(exploit_alerts)

	# Section: Debug
	var section2 := _create_settings_section("Debug")
	section2.name = "DebugSection"
	content.add_child(section2)

	var debug_logging := _settings_checkbox("DebugLoggingToggle", "Enable Debug Logging",
		GameConfig.Debug.ENABLE_DEBUG_LOGGING, "Turn verbose debug logging on or off")
	section2.add_child(debug_logging)

## One admin settings switch: the tap floor, the label as the spoken name.
func _settings_checkbox(node_name: String, label: String, pressed: bool, spoken: String) -> CheckBox:
	var box := CheckBox.new()
	box.name = node_name
	box.text = label
	box.button_pressed = pressed
	box.custom_minimum_size.y = _floor()
	UIStyles.apply_accessibility(box, label, spoken, Control.FOCUS_ALL)
	return box

func _create_settings_section(title: String) -> VBoxContainer:
	var section := VBoxContainer.new()
	var label := Label.new()
	label.text = title
	label.theme_type_variation = "CaptionLabel"
	label.add_theme_color_override("font_color", UIStyles.COLORS.accent_gold)
	section.add_child(label)

	var separator := HSeparator.new()
	section.add_child(separator)

	return section

## ============================================================================
## EVENT HANDLERS
## ============================================================================

func _on_command_submitted(text: String) -> void:
	if text.strip_edges() == "":
		return

	_terminal_output.append_text("[color=%s]>[/color] %s\n" % [_ink("success"), _esc(text)])
	_command_input.clear()

	var result := _shell.execute(text, _admin_id)

	if result.output != "":
		_terminal_output.append_text(_esc(result.output) + "\n")
	if result.error != "":
		_terminal_output.append_text("[color=%s]Error:[/color] %s\n" % [_ink("error"), _esc(result.error)])
	if result.success:
		_terminal_output.append_text("\n")

func _on_input_gui_input(event: InputEvent) -> void:
	if event is InputEventKey:
		if event.pressed:
			match event.keycode:
				KEY_UP:
					_navigate_history(-1)
				KEY_DOWN:
					_navigate_history(1)
				KEY_TAB:
					_autocomplete()

func _on_tab_changed(tab_index: int) -> void:
	if _pages == null or _pages.get_child_count() == 0:
		return
	_current_tab = clampi(tab_index, 0, _pages.get_child_count() - 1)
	for i in range(_pages.get_child_count()):
		(_pages.get_child(i) as Control).visible = i == _current_tab
	var tab_name := _pages.get_child(_current_tab).name

	match tab_name:
		"Restrictions":
			_shell.execute("restrictions", _admin_id)
		"Stats":
			_shell.execute("stats", _admin_id)


## Switch tabs from code (a lookup lands back on the shell): light the stop and
## show the page through the same handler a press uses.
func _select_tab(tab_index: int) -> void:
	if _tab_bar != null and tab_index >= 0 and tab_index < _tab_bar.get_child_count():
		var stop := _tab_bar.get_child(tab_index) as Button
		if stop != null:
			stop.button_pressed = true
	_on_tab_changed(tab_index)

func _on_command_executed(cmd: String, result, executor_id: String) -> void:
	# Update relevant tabs based on command output
	if _pages == null or _current_tab < 0 or _current_tab >= _pages.get_child_count():
		return
	var current_tab := _pages.get_child(_current_tab)

	if current_tab.has_node("RestrictionsOutput"):
		var output: RichTextLabel = current_tab.get_node("RestrictionsOutput")
		if result.output != "":
			output.clear()
			output.append_text(result.output)

	if current_tab.has_node("StatsOutput"):
		var output: RichTextLabel = current_tab.get_node("StatsOutput")
		if result.output != "":
			output.clear()
			output.append_text(result.output)

func _on_player_selected(index: int) -> void:
	if index >= 0 and index < _player_list.get_item_count():
		_selected_player = _player_list.get_item_text(index)

func _on_player_search(text: String) -> void:
	_refresh_player_list(text)

## ============================================================================
## ACTIONS
## ============================================================================


func _bind_admin_signals() -> void:
	if ars():
		if ars().has_signal("action_taken") and not ars().action_taken.is_connected(_on_auto_response_action):
			ars().action_taken.connect(_on_auto_response_action)
		if ars().has_signal("player_warned") and not ars().player_warned.is_connected(_on_auto_response_warn):
			ars().player_warned.connect(_on_auto_response_warn)


func _on_auto_response_action(player_id: String, action: int, exploit_type: String, reason: String) -> void:
	if not _terminal_output:
		return
	var action_names := ["WARN", "MUTE", "RESTRICT", "KICK", "BAN"]
	var action_name: String = action_names[action] if action < action_names.size() else "UNKNOWN"
	_terminal_output.append_text("[color=%s]>[/color] Auto-action: %s %s (reason: %s)\n" % [_ink("error"), action_name, _esc(player_id), _esc(exploit_type)])


func _on_auto_response_warn(player_id: String, exploit_type: String, message: String) -> void:
	if not _terminal_output:
		return
	_terminal_output.append_text("[color=%s]>[/color] Auto-warn: %s -- %s\n" % [_ink("caution"), _esc(player_id), _esc(exploit_type)])


func _refresh_player_list(filter: String = "") -> void:
	_player_list.clear()

	var players := _shell.execute("players " + filter, _admin_id)
	var lines := players.output.split("\n")

	for line in lines:
		if line.begins_with("  ") and not line.contains("Total:"):
			# Extract player ID
			var clean := line.strip_edges()
			# Remove color codes and restrictions
			clean = clean.replace("[color=red](MUTED)[/color]", "").strip_edges()
			if clean != "":
				_player_list.add_item(clean)

func _lookup_selected_player() -> void:
	if _selected_player == "":
		return
	_select_tab(0)  # Switch to shell tab
	# ONE execution: the lookup ran twice (once for nothing, once for the
	# text), and the second call's output was appended without escaping.
	var result := _shell.execute("lookup " + _selected_player, _admin_id)
	if result.output != "":
		_terminal_output.append_text(_esc(result.output) + "\n")
	if result.error != "":
		_terminal_output.append_text("[color=%s]Error:[/color] %s\n" % [_ink("error"), _esc(result.error)])

func _mute_selected_player() -> void:
	if _selected_player == "":
		return
	_shell.execute("mute " + _selected_player + " 300", _admin_id)
	_refresh_player_list()

func _kick_selected_player() -> void:
	if _selected_player == "":
		return
	_shell.execute("kick " + _selected_player + " Kicked by admin", _admin_id)
	_refresh_player_list()

func _restrict_selected_player() -> void:
	if _selected_player == "":
		return
	_shell.execute("restrict " + _selected_player + " all 600", _admin_id)
	_refresh_player_list()

func _unmute_all_players() -> void:
	var result := _shell.execute("restrictions", _admin_id)
	# Parse and unmute all muted players
	var lines := result.output.split("\n")
	for line in lines:
		if "(MUTED)" in line:
			var player := line.strip_edges().replace("(MUTED)", "").strip_edges()
			_shell.execute("unmute " + player, _admin_id)
	_refresh_player_list()

## ============================================================================
## SHELL HELPERS
## ============================================================================

func _navigate_history(direction: int) -> void:
	if _shell.history.is_empty():
		return

	_history_index += direction
	_history_index = clampi(_history_index, -1, _shell.history.size() - 1)

	if _history_index == -1:
		_command_input.clear()
	else:
		_command_input.text = _shell.history[_history_index]
		_command_input.caret_position = _command_input.text.length()

func _autocomplete() -> void:
	var partial := _command_input.text
	var suggestions := _shell.get_suggestions(partial, _admin_id)

	if suggestions.size() == 1:
		_command_input.text = suggestions[0] + " "
		_command_input.caret_position = _command_input.text.length()
	elif suggestions.size() > 1:
		_terminal_output.append_text("[color=%s]Completions:[/color] " % _ink("info") + ", ".join(suggestions) + "\n")

## ============================================================================
## PUBLIC API
## ============================================================================

func set_admin_id(admin_id: String) -> void:
	# Validate admin has proper permissions
	if pmgr():
		if not pmgr().has_permission(admin_id, pmgr().Level.MOD):
			var gl1 := glog()
			if gl1:
				gl1.warn("AdminDashboard: Access denied for %s - insufficient permissions" % admin_id)
			_admin_id = ""
			return
		if not pmgr().has_permission(admin_id, pmgr().Level.ADMIN):
			# Show MOD-level warning in UI
			_show_permission_warning()

	_admin_id = admin_id
	var gl2 := glog()
	if gl2:
		gl2.info("AdminDashboard: Admin %s connected" % admin_id)

	# Connect to pmgr() signals for real-time updates (once: a second
	# set_admin_id call must not double-log every action)
	if pmgr() and not pmgr().admin_action.is_connected(_on_admin_action):
		pmgr().admin_action.connect(_on_admin_action)

func execute_command(cmd: String) -> void:
	_on_command_submitted(cmd)

func _show_permission_warning() -> void:
	if _terminal_output:
		_terminal_output.append_text("\n[color=%s]WARNING: MOD-LEVEL ACCESS[/color]\n" % _ink("caution"))
		_terminal_output.append_text("Some features are restricted. ADMIN level required for:\n")
		_terminal_output.append_text("  - ban, restrict (non-chat), config changes\n")
		_terminal_output.append_text("  - View audit log\n\n")

func _on_admin_action(entry) -> void:
	# Log admin actions in real-time
	if _terminal_output and entry.admin_id == _admin_id:
		_terminal_output.append_text("[color=%s]>[/color] Your action: %s\n" % [_ink("info"), _esc(str(entry.action))])

## Check if user has permission level
func has_permission(required_level: int) -> bool:
	if _admin_id == "":
		return false
	if pmgr():
		return pmgr().has_permission(_admin_id, required_level)
	return false

## Check if user is admin level
func is_admin() -> bool:
	return has_permission(pmgr().Level.ADMIN if pmgr() else 50)

## Check if user is moderator level
func is_moderator() -> bool:
	return has_permission(pmgr().Level.MOD if pmgr() else 10)
