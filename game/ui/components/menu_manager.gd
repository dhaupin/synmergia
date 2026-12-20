## MenuManager - Central HUD manager for Synmergia
extends CanvasLayer
class_name MenuManager
const UIStyles = preload("res://ui/components/ui_styles.gd")
const NotifKind = preload("res://core/notifications/notification_kind.gd").NotifKind
const HudLayerScript = preload("res://ui/hud/hud_layer.gd")


## Singleton
static var instance: MenuManager = null

## Runtime autoload lookups (script-mode-safe; the bare identifiers
## fail compile when autoloads are absent -- test_ui_doors).
func _pmgr() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("PermissionManager")) if tree and tree.root else null

func _gmanager() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("GameManager")) if tree and tree.root else null

func _notif_svc() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("NotificationService")) if tree and tree.root else null

## UI references
var _action_bar: HBoxContainer
var _quick_access_bar: HBoxContainer
var _buff_bar: HBoxContainer
var _status_bar: HBoxContainer

## Panel references
var _inventory_panel: Control
var _chat_panel: Control
var _character_panel: Control
var _guild_panel: Control
var _party_panel: Control
var _friends_panel: Control
var _quest_panel: Control
var _settings_panel: Control
var _bank_panel: Control
var _blacksmith_panel: Control
var _dock_panel: Control
var _skill_academy_panel: Control
var _faction_panel: Control
var _achievement_panel: Control
var _title_panel: Control
var _dialog_panel: Control
var _mount_panel: Control
var _transfer_panel: Control
var _trade_panel: Control
var _container_panel: Control
var _ignore_panel: Control
var _channel_panel: Control
var _premium_panel: Control
var _agents_panel: Control
## Community voting and the player report dialog. Both shipped as "islands":
## registered, preloaded, tested -- and mounted by nothing, so no player could
## reach them. They are ordinary MenuManager panels now, which is the one
## door every other panel uses.
var _voting_panel: Control
var _report_panel: Control

var _admin_panel: Control
var _sky_almanac_panel: Control
var _chronicle_panel: Control
var _lobby_panel: Control
var _rooms_panel: Control
var _market_panel: Control
var _housing_panel: Control
## The session lobby (F4): the surface NetSession never had, so a player can
## host or join without writing code. It owns its own session, serviced while
## it lives.
var _session_panel: Control
var _debug_panel: Control

## State
var _is_hud_visible: bool = true
var _is_menu_open: bool = false
var _open_panels: Array = []

signal menu_toggled(menu_name: String, is_open: bool)
signal hud_visibility_changed(visible: bool)

func _ready() -> void:
	if instance == null:
		instance = self
	else:
		queue_free()
		return

	_setup_hud()
	_initialize_panels()
	_connect_signals()
	_install_web_back_bridge()

## The manager used to carry a `_setup_accessibility()` whose whole body was a
## loop over its children with an empty `if child is Control:` block -- it
## applied nothing, and it ran from `_ready` BEFORE `_initialize_panels()`, so
## there was not even a panel to tell. Deleted rather than filled: the one
## broadcast law is `broadcast_accessibility()` below, and it is driven by
## `_apply_saved_text_scale()` from `_connect_signals()`, which runs AFTER the
## panels exist.
## THE ACCESSIBILITY BROADCAST LAW -- one resolution, one loop, both roots.
##
## The three signals arrive at the HUD and at this manager, and every widget
## that takes them (minimap, chat, action bar, ~20 panels, UIPanel) declares
## update_accessibility_settings(high_contrast, text_scale, reduce_motion).
## Three of the five call sites used to pass NOTHING, which is a runtime
## "too few arguments" error -- so text scale, high contrast and reduce motion
## reached none of those widgets and the settings toggles were dead writes.
##
## The trio is resolved HERE, once, through UIStyles (the only reader of the
## account settings), and both roots loop through this one function.
##
## text_scale < 0 means "use the saved one": the reduce-motion and
## high-contrast signals do not carry a scale.
## Returns how many children took the call -- what the gate counts.
static func broadcast_accessibility(root: Node, text_scale: float = -1.0) -> int:
	if root == null:
		return 0
	var hc: bool = UIStyles.is_high_contrast_enabled()
	var scale: float = UIStyles.get_text_scale() if text_scale < 0.0 else text_scale
	var rm: bool = UIStyles.is_reduce_motion_enabled()
	var told: int = 0
	for child in root.get_children():
		if child.has_method("update_accessibility_settings"):
			child.update_accessibility_settings(hc, scale, rm)
			told += 1
	return told

func _on_text_scale_changed(scale: float) -> void:
	broadcast_accessibility(self, scale)

## Re-broadcast the SAVED text scale once at HUD install (the settings
## panel only emits when a slider moves; a saved 1.2x otherwise never
## reached the widgets).
func _apply_saved_text_scale() -> void:
	var pc = get_node_or_null("/root/PlayerConfig")
	var scale: float = pc.get_account_setting("ui_text_scale", 1.0) if pc else 1.0
	_on_text_scale_changed(scale)

func _on_reduce_motion_changed(_enabled: bool) -> void:
	broadcast_accessibility(self)

func _on_high_contrast_changed(_enabled: bool) -> void:
	broadcast_accessibility(self)

func _setup_hud() -> void:
	# Action bar (bottom center) - skills/actions
	# NOTE: this bar is INVISIBLE but its slot controls still sit at
	# bottom-center with MOUSE_FILTER_STOP, so on touch layouts they ate
	# every press aimed at the touch HUD's CRH/ACT buttons underneath
	# (CanvasLayer 20 > the touch HUD's layer). Made fully inert: the
	# touch HUD owns this screen region when active, and keyboard users
	# cast through keys 1-8, not these placeholder slots.
	_action_bar = HBoxContainer.new()
	_action_bar.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_action_bar.offset_top = -80
	_action_bar.offset_bottom = -10
	_action_bar.custom_minimum_size.y = 60
	_action_bar.z_index = 100
	_action_bar.visible = false
	_action_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_action_bar.focus_mode = Control.FOCUS_ALL
	_action_bar.add_theme_stylebox_override("focus", UIStyles.create_focus_style())
	add_child(_action_bar)

	# Quick access bar (bottom left) - consumables
	# THE PLACEHOLDER LAW (same reason _action_bar is inert): the real
	# QuickAccessBar + status readouts live in hud_layer.tscn. These
	# script-built placeholders DUPLICATED them -- faint empty slots and
	# HP/MP/XP readouts rendered behind the chat panel (the "stray panel
	# behind chat" report). Invisible below z 100, keyboard players cast
	# through keys 1-8; the real widgets own the screen regions.
	_quick_access_bar = HBoxContainer.new()
	_quick_access_bar.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_quick_access_bar.offset_right = 250
	_quick_access_bar.offset_bottom = 60
	_quick_access_bar.custom_minimum_size.y = 50
	_quick_access_bar.z_index = 100
	_quick_access_bar.visible = false
	_quick_access_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_quick_access_bar.focus_mode = Control.FOCUS_ALL
	_quick_access_bar.add_theme_stylebox_override("focus", UIStyles.create_focus_style())
	add_child(_quick_access_bar)

	# Buff bar (top right)
	# Inert placeholder: the real BuffBar lives in hud_layer.tscn. This empty
	# row sits over the map's close chip and the minimap's top edge, so it
	# must not swallow a pointer press (it covered the chip's upper half).
	_buff_bar = HBoxContainer.new()
	_buff_bar.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_buff_bar.offset_left = -200
	_buff_bar.offset_top = 50
	_buff_bar.custom_minimum_size.y = 40
	_buff_bar.z_index = 100
	_buff_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_buff_bar.focus_mode = Control.FOCUS_ALL
	_buff_bar.add_theme_stylebox_override("focus", UIStyles.create_focus_style())
	add_child(_buff_bar)

	# Status bar (top center) - HP, MP, XP (placeholder; inert, see the
	# placeholder law above).
	_status_bar = HBoxContainer.new()
	_status_bar.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_status_bar.offset_top = 10
	_status_bar.z_index = 100
	_status_bar.visible = false
	_status_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_status_bar.focus_mode = Control.FOCUS_ALL
	_status_bar.add_theme_stylebox_override("focus", UIStyles.create_focus_style())
	add_child(_status_bar)

	# Add placeholder slots
	_setup_action_slots()
	_setup_quick_slots()
	_setup_status_bar()

func _initialize_panels() -> void:
	# Chat panel - created from script
	_chat_panel = preload("res://ui/components/chat_ui.gd").new()
	_chat_panel.name = "ChatUI"
	# Play-test round 3/4 Z-STACK LAW (the one ordering, all readers):
	#   raw HUD widgets (action bar etc.) z 100
	#   < chat z 300 (a bottom-left DOCK: collapsed it is one slim bar,
	#     expanded it covers the HUD but still sits under menus)
	#   < expanded MENU z 350 (covers chat -- round 4: "menu still
	#     renders below chat"; the expanded panel lives on MainMenuBar,
	#     also a child of THIS layer, so one ordering governs)
	#   < panels z 500 (full cover)
	#   < loading overlay (CanvasLayer 100, whole other layer)
	_chat_panel.z_index = 300
	add_child(_chat_panel)

	# Inventory panel
	_inventory_panel = load("res://ui/components/inventory_ui.gd").new()
	_inventory_panel.name = "InventoryUI"
	_inventory_panel.z_index = 500
	add_child(_inventory_panel)

	# Character stats panel
	_character_panel = load("res://ui/components/character_panel.gd").new()
	_character_panel.name = "CharacterStatsUI"
	_character_panel.z_index = 500
	add_child(_character_panel)

	# Social panels
	_guild_panel = preload("res://ui/social/guild_ui.gd").new()
	_guild_panel.name = "GuildUI"
	_guild_panel.z_index = 500
	add_child(_guild_panel)

	_party_panel = preload("res://ui/social/party_ui.gd").new()
	_party_panel.name = "PartyUI"
	_party_panel.z_index = 500
	add_child(_party_panel)

	_friends_panel = preload("res://ui/social/friends_list.gd").new()

		# Quest panel
	_quest_panel = preload("res://ui/components/quest_ui.gd").new()
	_quest_panel.name = "QuestUI"
	_quest_panel.z_index = 500
	add_child(_quest_panel)

	# Bank/Vault panel
	_bank_panel = preload("res://ui/components/bank_ui.gd").new()
	_bank_panel.name = "BankUI"
	_bank_panel.z_index = 500
	add_child(_bank_panel)

	# Stable panel (R46): the mounts island gets a door -- same shape
	# as every other panel, announced through the one funnel.
	_mount_panel = preload("res://ui/components/mount_ui.gd").new()
	_mount_panel.name = "MountUI"
	_mount_panel.z_index = 500
	add_child(_mount_panel)

	# Blacksmith panel
	_blacksmith_panel = preload("res://ui/components/blacksmith_ui.gd").new()
	_blacksmith_panel.name = "BlacksmithUI"
	_blacksmith_panel.z_index = 500
	add_child(_blacksmith_panel)

	# Ferry dock panel (S16.10): the dock gets a door -- the sea
	# crossing front-end reads FerryService truth (schedule chart,
	# boarding window, the skiff's ticket law).
	_dock_panel = preload("res://ui/components/ferry_dock_ui.gd").new()
	_dock_panel.name = "FerryDockUI"
	_dock_panel.z_index = 500
	add_child(_dock_panel)

	# Skill Academy panel
	_skill_academy_panel = preload("res://ui/components/skill_academy_ui.gd").new()
	_skill_academy_panel.name = "SkillAcademyUI"
	_skill_academy_panel.z_index = 500
	add_child(_skill_academy_panel)

	_friends_panel.name = "FriendsUI"
	_friends_panel.z_index = 500
	add_child(_friends_panel)

	# Connect panel_closed signals
	_inventory_panel.panel_closed.connect(_on_panel_closed.bind("inventory"))
	_character_panel.panel_closed.connect(_on_panel_closed.bind("character"))
	_guild_panel.panel_closed.connect(_on_panel_closed.bind("guild"))
	_party_panel.panel_closed.connect(_on_panel_closed.bind("party"))
	_friends_panel.panel_closed.connect(_on_panel_closed.bind("friends"))
	_quest_panel.panel_closed.connect(_on_panel_closed.bind("quests"))
	_bank_panel.panel_closed.connect(_on_panel_closed.bind("bank"))
	_mount_panel.panel_closed.connect(_on_panel_closed.bind("mounts"))
	_blacksmith_panel.panel_closed.connect(_on_panel_closed.bind("blacksmith"))
	_dock_panel.panel_closed.connect(_on_panel_closed.bind("dock"))
	_skill_academy_panel.panel_closed.connect(_on_panel_closed.bind("skill_academy"))

	# Faction panel
	_faction_panel = preload("res://ui/social/faction_ui.gd").new()
	_faction_panel.name = "FactionUI"
	_faction_panel.z_index = 500
	add_child(_faction_panel)
	_faction_panel.panel_closed.connect(_on_panel_closed.bind("faction"))

	# Achievement panel
	_achievement_panel = preload("res://ui/social/achievement_ui.gd").new()
	_achievement_panel.name = "AchievementUI"
	_achievement_panel.z_index = 500
	add_child(_achievement_panel)
	_achievement_panel.panel_closed.connect(_on_panel_closed.bind("achievement"))

	# Transfer panel (character-to-character transfers)
	_transfer_panel = preload("res://ui/social/character_transfer_ui.gd").new()
	_transfer_panel.name = "CharacterTransferUI"
	_transfer_panel.z_index = 500
	add_child(_transfer_panel)
	_transfer_panel.panel_closed.connect(_on_panel_closed.bind("transfer"))

	# Trade panel (player-to-player trading; opens empty, populates when
	# a trade session starts via TradeService signals)
	_trade_panel = preload("res://ui/social/trade_ui.gd").new()
	_trade_panel.name = "TradeUI"
	_trade_panel.z_index = 500
	add_child(_trade_panel)
	_trade_panel.panel_closed.connect(_on_panel_closed.bind("trade"))

	# Container panel (storage surfaces; opens through the hud
	# well-signal path -- SlotService.container_opened opens storage
	# sessions and hud_integrator routes them here).
	_container_panel = preload("res://ui/components/container_ui.gd").new()
	_container_panel.name = "ContainerUI"
	_container_panel.z_index = 500
	add_child(_container_panel)
	_container_panel.panel_closed.connect(_on_panel_closed.bind("container"))

	# Ignore book panel (chat moderation; opens from the chat header
	# or /ignore through the funnel).
	_ignore_panel = preload("res://ui/components/ignore_book_ui.gd").new()
	_ignore_panel.name = "IgnoreBookUI"
	_ignore_panel.z_index = 500
	add_child(_ignore_panel)
	_ignore_panel.panel_closed.connect(_on_panel_closed.bind("ignore"))

	# Channel settings panel (the mute knob; opens from the chat
	# header or /channels through the funnel).
	_channel_panel = preload("res://ui/components/channel_settings_ui.gd").new()
	_channel_panel.name = "ChannelSettingsUI"
	_channel_panel.z_index = 500
	add_child(_channel_panel)
	_channel_panel.panel_closed.connect(_on_panel_closed.bind("channels"))

	# Premium vault panel (Concord Sigils; opens from the underdeck
	# fixer's premium-service offering or the service-gated funnel).
	_premium_panel = preload("res://ui/components/premium_shop_ui.gd").new()
	_premium_panel.name = "PremiumShopUI"
	_premium_panel.z_index = 500
	add_child(_premium_panel)
	_premium_panel.panel_closed.connect(_on_panel_closed.bind("premium"))

	# Agent roster panel (the human's agents + their bodies; opens from
	# the menu bar / a hotkey through the funnel -- ungated, it is the
	# human's own surface, not a place-bound NPC service).
	_agents_panel = preload("res://ui/components/agent_roster_ui.gd").new()
	_agents_panel.name = "AgentRosterUI"
	_agents_panel.z_index = 500
	add_child(_agents_panel)
	_agents_panel.panel_closed.connect(_on_panel_closed.bind("agents"))

	# Sky Almanac panel (Skyward Concord; V key)
	_sky_almanac_panel = load("res://ui/components/sky_almanac_ui.gd").new()
	_sky_almanac_panel.name = "SkyAlmanacUI"
	_sky_almanac_panel.z_index = 500
	add_child(_sky_almanac_panel)
	_sky_almanac_panel.panel_closed.connect(_on_panel_closed.bind("sky_almanac"))

	# Chronicle panel (Concord Chronicle reader; J key)
	_chronicle_panel = load("res://ui/components/chronicle_ui.gd").new()
	_chronicle_panel.name = "ChronicleUI"
	_chronicle_panel.z_index = 500
	add_child(_chronicle_panel)
	_chronicle_panel.panel_closed.connect(_on_panel_closed.bind("chronicle"))

	# Community voting (F9; J is the chronicle's). The service the tab reads
	# is CommunityGovernance, resolved at runtime by the panel itself.
	_voting_panel = preload("res://ui/community/voting_ui.gd").new()
	_voting_panel.name = "VotingUI"
	_voting_panel.z_index = 500
	add_child(_voting_panel)
	_voting_panel.panel_closed.connect(_on_panel_closed.bind("voting"))

	# The player report dialog: the targeting context menu's Report action
	# (TargetingManager returns action=open_report_dialog) lands here through
	# hud_integrator, and ESC closes it on the same back stack as every panel.
	_report_panel = preload("res://ui/player/report_dialog.gd").new()
	_report_panel.name = "ReportDialog"
	_report_panel.z_index = 500
	add_child(_report_panel)
	_report_panel.panel_closed.connect(_on_panel_closed.bind("report"))

	# Lobby panel (S11: matchmaking + duels + LFG; L key). The lobby is
	# canonical -- parties, bouts, and open-world crew ads all live here.
	_lobby_panel = load("res://ui/components/lobby_ui.gd").new()
	_lobby_panel.name = "LobbyUI"
	_lobby_panel.z_index = 500
	add_child(_lobby_panel)
	_lobby_panel.panel_closed.connect(_on_panel_closed.bind("lobby"))

	# Room board (S12 item 3): instances were a service with no board. The
	# panel reads InstanceService.list_rooms and joins through the same door
	# code calls, so a player can finally CHOOSE a dungeon.
	_rooms_panel = load("res://ui/components/room_board_ui.gd").new()
	_rooms_panel.name = "RoomBoardUI"
	_rooms_panel.z_index = 500
	add_child(_rooms_panel)
	_rooms_panel.panel_closed.connect(_on_panel_closed.bind("rooms"))

	# Player market (the PRD's "players set prices"): the vendor prices what a
	# designer chose and a trade window needs both bodies standing together;
	# the board is the door between them. It reads MarketService and buys /
	# lists / cancels through that service's own verbs.
	_market_panel = load("res://ui/components/market_ui.gd").new()
	_market_panel.name = "MarketUI"
	_market_panel.z_index = 500
	add_child(_market_panel)
	_market_panel.panel_closed.connect(_on_panel_closed.bind("market"))

	# Housing (the plot board): the catalog is the authored record
	# `data/balance/housing_catalog.tres`, and until this pane existed a deed
	# could be bought only by typing a chat verb on a ring a scene had made.
	_housing_panel = load("res://ui/components/housing_ui.gd").new()
	_housing_panel.name = "HousingUI"
	_housing_panel.z_index = 500
	add_child(_housing_panel)
	_housing_panel.panel_closed.connect(_on_panel_closed.bind("housing"))

	# Session lobby (F4): hosting and joining were a class nobody could reach.
	# The panel drives NetSession and services the wire while a session is live.
	_session_panel = load("res://ui/components/net_lobby_ui.gd").new()
	_session_panel.name = "NetLobbyUI"
	_session_panel.z_index = 500
	add_child(_session_panel)
	_session_panel.panel_closed.connect(_on_panel_closed.bind("session"))

	# Admin panel (requires MOD+)
	_admin_panel = preload("res://ui/admin/admin_dashboard.gd").new()
	_admin_panel.name = "AdminDashboard"
	_admin_panel.z_index = 600
	_admin_panel.visible = false
	add_child(_admin_panel)
	_admin_panel.panel_closed.connect(_on_panel_closed.bind("admin"))

	# Debug panel (requires ADMIN+ or dev mode)
	_debug_panel = _create_debug_panel()
	_debug_panel.name = "DebugPanel"
	_debug_panel.z_index = 600
	_debug_panel.visible = false
	add_child(_debug_panel)
	_debug_panel.panel_closed.connect(_on_panel_closed.bind("debug"))

	# Dialog panel
	_title_panel = preload("res://ui/components/title_ui.gd").new()
	_title_panel.name = "TitleUI"
	_title_panel.z_index = 500
	add_child(_title_panel)

	_dialog_panel = preload("res://ui/components/dialog_ui.gd").new()
	_dialog_panel.name = "DialogUI"
	_dialog_panel.z_index = 500
	add_child(_dialog_panel)

		# Shop panel: there is NO scene-placed shop here any more (round 76).
	# Two shop surfaces existed -- this child, which nothing ever opened, and
	# ShopUI.open_for_offering(), the one the vendor NPCs and DialogService
	# really use. The reachable one is the on-demand panel, so this arm was
	# deleted instead of routed: one surface, one owner. A caller that asks
	# for "shop" now gets nothing, which is the truth.
	# These two open through the same registry (T, open_menu), so their
	# own close (X) must leave the stack too -- the same re-arm law as the
	# panels above. Unwired, a ghost entry kept the Back button up, ate the
	# next ESC, and left the touch HUD disarmed.
	_title_panel.panel_closed.connect(_on_panel_closed.bind("titles"))
	_dialog_panel.panel_closed.connect(_on_panel_closed.bind("dialog"))

func _on_panel_closed(panel_name: String) -> void:
	# ONE CLOSE, ONE ANNOUNCEMENT (round 106). `_close_panel` erases the name and
	# THEN calls the panel's own `close()`, which emits `panel_closed` and lands
	# here again -- so every X press and every ESC told a listener `false` TWICE
	# for one close. Only the path that really takes the panel off the stack
	# announces it.
	var was_open: bool = _open_panels.has(panel_name)
	if was_open:
		_open_panels.erase(panel_name)
	_panel_seq.erase(panel_name)
	_restack_panels()
	# Play-day feedback #7: the panel's own close (X) button routes
	# through panel_closed -- not _close_panel -- so without this the
	# touch HUD stayed disarmed (dead buttons) after closing a panel
	# with the X on mobile. Same re-arm law as _close_panel.
	if _open_panels.is_empty() and _is_menu_open:
		_is_menu_open = false
		if not any_ui_open():
			var im = get_node_or_null("/root/InputManager")
			if im != null and im.has_method("set_touch_hud_panels_open"):
				im.set_touch_hud_panels_open(false)
	if was_open:
		menu_toggled.emit(panel_name, false)
	# Same as _close_panel: a Back button left up over an empty stack sent
	# its next tap straight to "Leave the world?".
	_update_back_button()

func _setup_action_slots() -> void:
	for i in range(8):
		var slot := _create_action_slot(i)
		_action_bar.add_child(slot)

func _setup_quick_slots() -> void:
	for i in range(4):
		var slot := _create_quick_slot(i)
		_quick_access_bar.add_child(slot)

func _setup_status_bar() -> void:
	# Health bar
	var hp_container := VBoxContainer.new()
	hp_container.custom_minimum_size.x = 150

	var hp_label := Label.new()
	hp_label.text = "HP"
	hp_label.add_theme_font_size_override("font_size", UIStyles.font_rung("caption"))
	hp_label.add_theme_color_override("font_color", UIStyles.COLORS.error)
	hp_container.add_child(hp_label)

	var hp_bar := _create_progress_bar(UIStyles.COLORS.error)
	hp_bar.name = "HPBar"
	hp_container.add_child(hp_bar)

	_status_bar.add_child(hp_container)

	# Mana bar
	var mp_container := VBoxContainer.new()
	mp_container.custom_minimum_size.x = 150

	var mp_label := Label.new()
	mp_label.text = "MP"
	mp_label.add_theme_font_size_override("font_size", UIStyles.font_rung("caption"))
	mp_label.add_theme_color_override("font_color", UIStyles.COLORS.info)
	mp_container.add_child(mp_label)

	var mp_bar := _create_progress_bar(UIStyles.COLORS.info)
	mp_bar.name = "MPBar"
	mp_container.add_child(mp_bar)

	_status_bar.add_child(mp_container)

	# XP bar
	var xp_container := VBoxContainer.new()
	xp_container.custom_minimum_size.x = 150

	var xp_label := Label.new()
	xp_label.text = "XP"
	xp_label.add_theme_font_size_override("font_size", UIStyles.font_rung("caption"))
	xp_label.add_theme_color_override("font_color", UIStyles.COLORS.accent_gold)
	xp_container.add_child(xp_label)

	var xp_bar := _create_progress_bar(UIStyles.COLORS.accent_gold)
	xp_bar.name = "XPBar"
	xp_container.add_child(xp_bar)

	_status_bar.add_child(xp_container)

func _create_action_slot(index: int) -> PanelContainer:
	var slot := PanelContainer.new()
	slot.custom_minimum_size = Vector2(50, 50)
	slot.name = "ActionSlot%d" % index
	slot.focus_mode = Control.FOCUS_ALL
	slot.add_theme_stylebox_override("focus", UIStyles.create_focus_style())

	slot.add_theme_stylebox_override("panel", UIStyles.create_panel_style(
		UIStyles.COLORS.background_dark, UIStyles.COLORS.border, 1, "sm", "xs"))

	# Keybind label
	var keybind := Label.new()
	keybind.text = str(index + 1)
	keybind.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	keybind.add_theme_font_size_override("font_size", UIStyles.font_rung("caption"))
	keybind.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	keybind.offset_left = -15
	keybind.offset_right = -3
	keybind.offset_top = -12
	keybind.offset_bottom = -2
	slot.add_child(keybind)

	return slot

func _create_quick_slot(index: int) -> PanelContainer:
	var slot := PanelContainer.new()
	slot.custom_minimum_size = Vector2(40, 40)
	slot.name = "QuickSlot%d" % index
	slot.focus_mode = Control.FOCUS_ALL
	slot.add_theme_stylebox_override("focus", UIStyles.create_focus_style())

	slot.add_theme_stylebox_override("panel", UIStyles.create_panel_style(
		UIStyles.COLORS.background_dark, UIStyles.COLORS.border, 0, "sm", "xs"))

	return slot

func _create_progress_bar(color: Color) -> PanelContainer:
	var bar := PanelContainer.new()
	bar.custom_minimum_size = Vector2(150, 12)

	bar.add_theme_stylebox_override("panel",
		UIStyles.create_solid_style(UIStyles.COLORS.background_dark, "sm"))

	# Fill
	var fill := Panel.new()
	fill.custom_minimum_size = Vector2(150, 12)
	fill.name = "Fill"

	fill.add_theme_stylebox_override("panel", UIStyles.create_solid_style(color, "sm"))
	bar.add_child(fill)

	return bar

func _connect_signals() -> void:
	# ChatService messages are displayed by ChatUI's own listener. A second
	# listener here added the same line twice to the same transcript.
	# Text-scale broadcast (round 9): the settings panel emits this and
	# the HUD widgets refresh live. It was emitted with zero listeners
	# before -- the broadcast went nowhere.
	var hub = get_node_or_null("/root/EventHub")
	if hub != null and hub.has_signal("accessibility_text_scale_changed"):
		hub.accessibility_text_scale_changed.connect(_on_text_scale_changed)
	_ensure_back_button()
	_apply_saved_text_scale()

## ============================================================================
## PUBLIC API
## ============================================================================

static func singleton() -> MenuManager:
	return instance

static func toggle_menu(menu_name: String) -> void:
	if instance:
		instance._toggle_menu_internal(menu_name)

static func open_menu(menu_name: String, npc_pos: Vector3 = Vector3.ZERO) -> void:
	if instance:
		instance._open_menu_internal(menu_name, npc_pos)

static func close_menu(menu_name: String) -> void:
	if instance:
		instance._close_menu_internal(menu_name)

static func get_open_panels() -> Array:
	if instance:
		return instance._open_panels.duplicate()
	return []

static func get_panel_node(panel_name: String) -> Control:
	if instance:
		return instance._get_panel(panel_name)
	return null

static func close_top_menu() -> void:
	if instance:
		instance._close_top_menu_internal()

## The back gesture (play-test round 8, item 13): Android system back,
## the web browser back bridge, and ESC all funnel here. One stack:
## close the top panel, then collapse the expanded menu bar, then ask
## before leaving the world for character select.
static func request_back() -> void:
	if instance:
		instance.request_back_internal()

static func close_all_menus() -> void:
	if instance:
		instance._close_all_menus_internal()

static func set_hud_visible(visible: bool) -> void:
	if instance:
		instance._set_hud_visible_internal(visible)

static func update_hp(current: int, maximum: int) -> void:
	if instance:
		instance._update_hp_internal(current, maximum)

static func update_mp(current: int, maximum: int) -> void:
	if instance:
		instance._update_mp_internal(current, maximum)

static func update_xp(current: int, maximum: int) -> void:
	if instance:
		instance._update_xp_internal(current, maximum)

## ============================================================================
## INTERNAL
## ============================================================================

## A KEY OR A ROW BOUND TO A PANEL THAT IS NOT REGISTERED USED TO DO NOTHING.
## Three NPC menu legs (`reforge`, `enchant`, `tavern`) name panels this
## manager never builds, and a mistyped id in a hotkey table has the same
## shape: `_get_panel` answered null and the press returned, so a player
## pressed a key or clicked a row and the game said nothing at all. The
## refusal rides the SAME funnel the banker and service gates use
## (`NotificationService.notify` with a CUSTOM kind and a coalescing key), so
## it is one sentence in the one toast stack. A toast IS the screen-reader
## announcement (#140), so no second speak path is added here.
func _refuse_menu(menu_name: String) -> void:
	var label := menu_name.strip_edges()
	if label == "":
		label = "<empty>"
	var ns := _notif_svc()
	if ns == null:
		return
	var NotifKind = load("res://core/notifications/notification_kind.gd").NotifKind
	ns.notify(NotifKind.CUSTOM, "No panel named '%s'." % label,
		"MenuManager", "menu_unavail_%s" % label, {}, _local_player_id())

func _toggle_menu_internal(menu_name: String) -> void:
	var panel := _get_panel(menu_name)
	if not panel:
		_refuse_menu(menu_name)
		return

	if panel.visible:
		_close_panel(menu_name, panel)
	else:
		_open_panel(menu_name, panel)

func _open_menu_internal(menu_name: String, npc_pos: Vector3 = Vector3.ZERO) -> void:
	var panel := _get_panel(menu_name)
	if not panel:
		_refuse_menu(menu_name)
		return
	# The banker gate: the vault opens ONLY near a banker NPC. Every
	# bank entry (hotkey, context menu, NPC interact) passes here.
	if menu_name == "bank" and not _banker_gate(npc_pos):
		return
	# THE SERVICE GATES (same law as the vault): the smithy opens only
	# near a blacksmith NPC, the skill academy only near a trainer NPC.
	# Every entry (hotkey, action menu, NPC interact) passes _open_panel.
	if menu_name == "blacksmith" and not _service_gate(npc_pos, "BlacksmithService", "blacksmith"):
		return
	if menu_name == "skill_academy" and not _service_gate(npc_pos, "SkillAcademyService", "skill academy"):
		return
	if menu_name == "premium" and not _service_gate(npc_pos, "PremiumShopService", "sigil vault"):
		return
	# Attach the walk-away close when opened from an NPC's action menu
	# (the blacksmith/academy law; MENU-panel flavor for the vault).
	if menu_name == "bank" and npc_pos != Vector3.ZERO \
			and "set_npc_proximity" in panel:
		panel.call("set_npc_proximity", npc_pos)
	# The blacksmith/academy law (staging note): the walk-away close
	# also owns the smithy and the trainer when opened from their NPC's
	# action menu.
	if npc_pos != Vector3.ZERO and (menu_name == "blacksmith" or menu_name == "skill_academy" or menu_name == "premium") \
			and "set_npc_proximity" in panel:
		panel.call("set_npc_proximity", npc_pos)

	if not _open_panels.has(menu_name):
		_open_panels.append(menu_name)
		_note_panel_opened(menu_name)
	_is_menu_open = true
	# Same funnel sweep as _open_panel: the static open_menu() entry
	# (scripts, hotkeys) must yield the touch HUD too, or a panel opened
	# this way drew over the joystick while it kept capturing input.
	var im_open = get_node_or_null("/root/InputManager")
	if im_open != null and im_open.has_method("set_touch_hud_panels_open"):
		im_open.set_touch_hud_panels_open(true)
	# Route through the panel's own open() (the UIPanel law): a lazily-built
	# panel renders its content in _on_open(), so the static facade must build
	# it too -- flipping visible alone left an empty shell (the shell law the
	# agent roster panel caught; the ignore/channels/premium panels ride the
	# same fix).
	if "open" in panel:
		panel.open(_local_player_id())
	panel.visible = true
	_restack_panels()
	menu_toggled.emit(menu_name, true)
	_update_back_button()

func _close_menu_internal(menu_name: String) -> void:
	var panel := _get_panel(menu_name)
	if not panel:
		return

	_close_panel(menu_name, panel)

func _close_panel(menu_name: String, panel: Control) -> void:
	if _open_panels.has(menu_name):
		_open_panels.erase(menu_name)
	_panel_seq.erase(menu_name)
	_restack_panels()
	if _open_panels.is_empty():
		_is_menu_open = false
	# The close door is the panel's, exactly as the open door is. The base
	# records `_is_open`, runs `_on_close()` (the bank closes its vault, the
	# stats sheet drops its cached character) and re-arms the touch HUD through
	# the same any_ui_open() predicate. Flipping `visible` here instead left
	# `_is_open` true forever, so a panel hidden this way still answered
	# "open" -- and a caller that trusted it skipped the reopen.
	if panel != null and "close" in panel:
		panel.close()
	elif panel != null:
		panel.visible = false
		_rearm_touch_hud()
	menu_toggled.emit(menu_name, false)
	_update_back_button()

## The fallback re-arm for a menu entry that is not a UIPanel (a plain
## Control). A UIPanel re-arms itself inside close(); doing it here as well
## would ask the same predicate twice.
func _rearm_touch_hud() -> void:
	if not any_ui_open():
		var im = get_node_or_null("/root/InputManager")
		if im != null and im.has_method("set_touch_hud_panels_open"):
			im.set_touch_hud_panels_open(false)


func _open_panel(menu_name: String, panel: Control) -> void:
	# The banker gate also owns the main-menu route (L key, HUD bar):
	# the vault opens ONLY near a banker NPC.
	if menu_name == "bank" and not _banker_gate(Vector3.ZERO):
		return
	if not _open_panels.has(menu_name):
		_open_panels.append(menu_name)
		_note_panel_opened(menu_name)
	_is_menu_open = true
	# Play-day feedback #3: the touch HUD must not capture input or
	# draw over panels. One funnel call covers every panel opener.
	var im_open = get_node_or_null("/root/InputManager")
	if im_open != null and im_open.has_method("set_touch_hud_panels_open"):
		im_open.set_touch_hud_panels_open(true)
	# Give UIPanel-derived panels their player context, and ALWAYS route
	# through open(): open() fires _on_open(), which is where most panels
	# refresh their content (faction list, achievement ledger, quest
	# log). The old pid != "" guard skipped open() in the guest/offline
	# flow (no PlayerManager character) -- panels then showed their
	# empty ready-time skeleton (play-day feedback #6). Panels already
	# defend against empty ids.
	var pid := _local_player_id()
	if "open" in panel:
		panel.open(pid)
	# Panels whose data source is the player's InventoryComponent fetch
	# it by id here; BlacksmithUI otherwise renders an empty repair list
	# (its _inventory is only set via the NPC-interaction path).
	if pid != "" and "set_inventory" in panel and panel.get("_inventory") == null:
		var inv_svc = get_node_or_null("/root/InventoryService")
		var comp = inv_svc.get_inventory(pid) if inv_svc and inv_svc.has_method("get_inventory") else null
		if comp:
			panel.set_inventory(comp)
	panel.visible = true
	_restack_panels()
	menu_toggled.emit(menu_name, true)
	_update_back_button()

func _local_player_id() -> String:
	var pm := get_node_or_null("/root/PlayerManager")
	if pm == null:
		return ""
	var local = pm.get("local_player")
	if local == null or not is_instance_valid(local):
		return ""
	var eid = local.get("entity_id")
	return String(eid) if eid != null else ""

## ============================================================================
## THE BANKER GATE: the vault opens ONLY near a banker NPC
## ============================================================================

## Search radius for a banker when opening the vault. Generous one
## step past the UIPanel canonical 12m close law so the walk-away close
## does not feel like a trap.
const BANKER_RADIUS: float = 14.0

## True when the local player stands within BANKER_RADIUS of any NPC
## whose npc_data services include "bank". When npc_pos is supplied
## (context-menu open) that banker's position is trusted directly --
## the action menu itself proved proximity -- while the radius check
## guards hotkey/main-menu opens. No local player or no EntityService
## (tests/offline) degrades to allowed so probes keep flowing.
func _banker_gate(npc_pos: Vector3) -> bool:
	if npc_pos != Vector3.ZERO:
		# Proven by the action menu; the walk-away close owns the rest.
		return true
	var pm := get_node_or_null("/root/PlayerManager")
	var player = pm.get_local_player() if pm != null and pm.has_method("get_local_player") else null
	if player == null or not is_instance_valid(player):
		return true
	if is_valid_banker_near(player):
		return true
	var ns := get_node_or_null("/root/NotificationService")
	if ns != null:
		var NotifKind = load("res://core/notifications/notification_kind.gd").NotifKind
		ns.notify(NotifKind.CUSTOM, "Find a banker to access the vault.",
			"MenuManager", "banker_gate", {}, _local_player_id())
	return false

## Nearest banker NPC within BANKER_RADIUS. The banker is identified
## the same way the action menu is (NPCData.has_offering("bank")), so
## the gate and the menu never disagree about who can bank.
func is_valid_banker_near(player) -> bool:
	return _npc_offering_near(player, "bank")

## THE SERVICE GATE: true when the local player stands within
## BANKER_RADIUS (the same generous walk-law) of any NPC whose
## NPC offering with the given service_id is a "service" -- a smith NPC
## carries the BlacksmithService service, the academy NPC the
## SkillAcademyService service. No EntityService or no local player
## (tests/offline) degrades to allowed so probes keep flowing.
## Otherwise the action menu for a missing NPC shows the gate toast.
func _service_gate(npc_pos: Vector3, service_id: String, label: String) -> bool:
	if npc_pos != Vector3.ZERO:
		return true  # proven by the action menu
	var pm := get_node_or_null("/root/PlayerManager")
	var player = pm.get_local_player() if pm != null and pm.has_method("get_local_player") else null
	if player == null or not is_instance_valid(player):
		return true
	if _npc_service_near(player, service_id):
		return true
	var ns := get_node_or_null("/root/NotificationService")
	if ns != null:
		var NotifKind = load("res://core/notifications/notification_kind.gd").NotifKind
		ns.notify(NotifKind.CUSTOM, "Find a %s to use the %s." % [label, label],
			"MenuManager", "service_gate_%s" % service_id, {}, _local_player_id())
	return false

func _npc_service_near(player, service_id: String) -> bool:
	var es := get_node_or_null("/root/EntityService")
	if es == null or not es.has_method("get_entities_in_radius"):
		return true
	var origin: Vector3 = player.global_position if player is Node3D else Vector3.ZERO
	for npc in es.get_entities_in_radius(origin, BANKER_RADIUS):
		if npc == null or not is_instance_valid(npc):
			continue
		if not ("npc_data" in npc) or npc.npc_data == null:
			continue
		if npc.npc_data.has_method("has_service_offering") \
				and npc.npc_data.has_service_offering(service_id):
			return true
	return false

## Shared radius scan for one offering shape (used by the banker and
## service gates). Degrades to allowed without EntityService.
func _npc_offering_near(player, offering_type: String) -> bool:
	var es := get_node_or_null("/root/EntityService")
	if es == null or not es.has_method("get_entities_in_radius"):
		return true
	var origin: Vector3 = player.global_position if player is Node3D else Vector3.ZERO
	for npc in es.get_entities_in_radius(origin, BANKER_RADIUS):
		if npc == null or not is_instance_valid(npc):
			continue
		if not ("npc_data" in npc) or npc.npc_data == null:
			continue
		if npc.npc_data.has_method("has_offering") \
				and npc.npc_data.has_offering(offering_type):
			return true
	return false
## ---------- THE STACK DRAWS IN STACK ORDER (round 81) ----------
## Two panels at once is a DESIGNED stack: `_back_target_exists` shows the Back
## chip one level down and ESC peels the topmost only (`test_menu_back_stack`
## pins both). But every panel is a centred modal at z 500, so which one the
## player SEES was decided by child order -- fixed at build time, not by the
## stack. Measured at 1280x720: opening the journal (child 9) and then the
## character panel (child 6) drew the character panel UNDER the journal, so the
## stack called character the newest while the screen showed the journal, and
## ESC closed a panel the player could not see. One law now states the order
## the stack already means: depth in `_open_panels` is depth in the z order.
const PANEL_Z: int = 500
## The admin and debug dashboards are authored above every panel (z 600) and
## are not part of the stack order; the cap also keeps a deep stack below them.
const PANEL_Z_STEPS: int = 8
## THE BACK CHIP IS TOPMOST WHILE IT IS SHOWN (round 82). The chip is the only
## way out of a nested stack on touch and on web, and it sits at the bottom
## centre -- inside a centred modal's plate, on purpose. At z 0 the plate covered
## it whole and ate the press: measured at 1280x720, the chip's rect (570,570)
## 140x56 lay inside the settings plate (337.5,170) 700x550, and a real press at
## its centre (640,598) left the stack unchanged. TWO laws are needed, because
## Godot obeys one for each:
##   * DRAWING follows z_index, so the chip takes `top of stack + 1` (never
##     below BACK_CHIP_Z) while it is shown.
##   * PICKING follows TREE ORDER between siblings of one CanvasLayer, not z:
##     measured, the chip at z 700 still lost to a panel's inner HBox, and only
##     `move_to_front()` made it the hovered and pressed Control.
## Both are stated on every show, so draw and pick always agree -- a chip that
## draws under a plate while taking the press above it is the same defect class
## with a friendlier face.
const BACK_CHIP_Z: int = PANEL_Z + PANEL_Z_STEPS + 1

func _restack_panels() -> void:
	for i in range(_open_panels.size()):
		var panel: Control = _get_panel(String(_open_panels[i]))
		if panel == null:
			continue
		if panel.z_index > PANEL_Z + PANEL_Z_STEPS:
			continue
		panel.z_index = PANEL_Z + mini(i, PANEL_Z_STEPS)


func _close_top_menu_internal() -> void:
	if _open_panels.is_empty():
		return
	var top: String = _open_panels[-1]
	var panel: Control = _get_panel(top)
	if panel:
		_close_panel(top, panel)


## ---------- BACK STACK (play-test round 8, item 13) ----------
## One gesture, one law, three entry points: ESC (HudHotkeys), Android
## system back (NOTIFICATION_WM_GO_BACK_REQUEST below), and the web
## browser back bridge (installed in _ready, web builds only).
## Stack: topmost panel -> expanded menu bar -> exit confirm.

## JS callback object for the web popstate bridge (untyped: the
## JavaScriptObject type does not exist on non-web builds and a typed
## declaration would break desktop parsing).
var _web_back_cb = null
## INTERACTION STACK (play-test round 9): in-canvas modals (Add Friend,
## exit confirm, future dialogs) register here. The back gesture pops
## the topmost interaction BEFORE touching panels, and the permanent
## Back button is visible while the stack (or a panel) is active.
var _interactions: Array = []
## The permanent Back button (round 9, item 7): visible whenever a
## panel or interaction is open -- the phone back gesture collides
## with "exit fullscreen" (browser-owned), so an always-present,
## always-tappable back lives on the HUD itself.
var _back_button: Button = null
## Layer order: each surface takes the next sequence number when it registers
## (a panel opens, an interaction is pushed), so the manager knows which one
## is TOPMOST. `_back_target_exists` used to ask only whether ANY interaction
## was up, so the Back chip drew over the Ignore Book and the Channel Settings
## opened from the expanded chat, and over the Dialogue bar's own X.
var _surface_seq: int = 0
var _panel_seq: Dictionary = {}
var _interaction_seq: Dictionary = {}

func push_interaction(node: Node) -> void:
	if node == null or not is_instance_valid(node):
		return
	if not _interactions.has(node):
		_interactions.append(node)
	_surface_seq += 1
	_interaction_seq[node.get_instance_id()] = _surface_seq
	_update_back_button()

func pop_interaction(node: Node) -> void:
	_interactions.erase(node)
	if node != null and is_instance_valid(node):
		_interaction_seq.erase(node.get_instance_id())
	_update_back_button()

## A menu panel that joins `_open_panels` takes the newest layer number, so a
## panel opened over the expanded chat is the topmost surface, not the chat.
func _note_panel_opened(menu_name: String) -> void:
	_surface_seq += 1
	_panel_seq[menu_name] = _surface_seq

func _ensure_back_button() -> void:
	if _back_button != null and is_instance_valid(_back_button):
		return
	var btn := Button.new()
	# A NAMED node: round 59's fold read this control as `@Button@3792`, which
	# no agent can address and no reader can place. Name it for what it is.
	btn.name = "BackButton"
	btn.text = "< Back"
	UIStyles.apply_accessibility(btn, "Back", "Closes the open panel or dialog", Control.FOCUS_NONE)
	btn.custom_minimum_size = Vector2(140, 56)
	btn.z_index = BACK_CHIP_Z
	btn.add_theme_font_size_override("font_size", UIStyles.font_rung("title"))
	btn.focus_mode = Control.FOCUS_NONE
	btn.visible = false
	# Bottom-center: clear of the chat (bottom-left) and the touch
	# action buttons (bottom-right).
	btn.anchor_left = 0.5
	btn.anchor_right = 0.5
	btn.anchor_top = 1.0
	btn.anchor_bottom = 1.0
	btn.offset_left = -70.0
	btn.offset_right = 70.0
	btn.offset_top = -150.0
	btn.offset_bottom = -94.0
	btn.grow_horizontal = Control.GROW_DIRECTION_BOTH
	btn.grow_vertical = Control.GROW_DIRECTION_BEGIN
	btn.pressed.connect(request_back_internal)
	add_child(btn)
	_back_button = btn

## Anything the player still has to dismiss: a panel on the menu stack, or a
## live interaction (the world map, a modal). The Back button shows while
## either is up, and the touch HUD stays yielded while either is up -- ONE
## predicate, because a second copy of "is anything open" is how the world map
## lost its touch yield the moment a panel closed underneath it.
## Stale entries are pruned here, not assumed away: a modal freed by its own
## close path never popped its registration, so `any_ui_open()` stayed true for
## the rest of the session and the Back button drew over the world with nothing
## to go back to (round 59's unnamed `< Back` chip). Invalid nodes are not UI.
func any_ui_open() -> bool:
	_prune_stale(_open_panels)
	_prune_stale(_interactions)
	return not _open_panels.is_empty() or not _interactions.is_empty()


## Drop freed Nodes from a UI stack. `_interactions` holds nodes; a node freed
## by its own close path is gone. `_open_panels` holds NAMES, and only a name
## this class owns a member for can be proven stale -- an unknown name (a panel
## opened through another door) is KEPT, because hiding the Back button under a
## live panel is worse than one stale chip.
func _prune_stale(stack: Array) -> void:
	var keep: Array = []
	for entry in stack:
		if entry is Node:
			if is_instance_valid(entry):
				keep.append(entry)
			continue
		var panel: Control = _get_panel(String(entry))
		if panel == null or is_instance_valid(panel):
			keep.append(entry)
	stack.assign(keep)


## The TOPMOST registered surface: the one with the newest layer number. A
## panel is a candidate only while `_open_panels` holds it; an interaction only
## while it is alive on `_interactions`. Returns {kind, node} (kind "" = none).
func _topmost_surface() -> Dictionary:
	_prune_stale(_open_panels)
	_prune_stale(_interactions)
	var best_kind: String = ""
	var best_node: Node = null
	var best_seq: int = -1
	for entry in _open_panels:
		var panel_name := String(entry)
		var seq: int = int(_panel_seq.get(panel_name, 0))
		if seq >= best_seq:
			best_kind = "panel"
			best_node = _get_panel(panel_name)
			best_seq = seq
	for node in _interactions:
		if not (node is Node):
			continue
		var seq: int = int(_interaction_seq.get((node as Node).get_instance_id(), 0))
		if seq >= best_seq:
			best_kind = "interaction"
			best_node = node as Node
			best_seq = seq
	return {"kind": best_kind, "node": best_node}

## True when the surface carries its own visible, enabled close door: the X a
## panel, the Dialogue bar and the interaction modal all name CloseButton. The
## Back chip on that surface was a second door drawn over the first.
func _owns_close_door(node: Node) -> bool:
	if node == null or not is_instance_valid(node):
		return false
	if node is CanvasItem and not (node as CanvasItem).is_visible_in_tree():
		return false
	for child in node.find_children("CloseButton", "Button", true, false):
		var btn := child as Button
		if btn != null and btn.is_visible_in_tree() and not btn.disabled:
			return true
	return false

## The Back chip is for NESTED UI (round 78). With ONE panel open its own X is
## the door, and a lone `< Back` stood in the middle of the world with nothing
## behind it (seen in the round-77 pixel pass). It shows when the back gesture
## has something BEHIND the topmost thing -- a second panel on the stack, or an
## interaction on TOP that carries no X of its own on touch (the expanded chat
## dock), so Back is its only door. The surface UNDER the topmost one never
## raises the chip: a panel opened from the expanded chat (the Ignore Book, the
## Channel Settings) is closed by its own X, and the Dialogue bar owns its X.
func _back_target_exists() -> bool:
	var top := _topmost_surface()
	var kind := String(top.get("kind", ""))
	if kind == "panel":
		return _open_panels.size() >= 2
	if kind == "interaction":
		return not _owns_close_door(top.get("node"))
	return false

## The full-screen world map carries its own X close stop and its own bottom
## bar; the Back chip is a MenuManager layer-20 control that would draw over
## the map (layer 10) and cover the globe. Hide it while the map is open.
func _world_map_fullscreen() -> bool:
	var host := get_parent()
	var wm: Node = host.get_node_or_null("WorldMap") if host != null else null
	# No `visible` test: expand_to_fullscreen() registers with the menu stack
	# BEFORE show(), so the registration-refresh saw a hidden map and left the
	# Back chip on top of it. `is_minimap() == false` is the full-screen state.
	return wm != null and wm is CanvasItem and wm.has_method("is_minimap") \
		and not bool(wm.call("is_minimap"))

func _update_back_button() -> void:
	if _back_button == null or not is_instance_valid(_back_button):
		return
	_back_button.visible = _back_target_exists() and not _world_map_fullscreen()
	if not _back_button.visible:
		return
	# Shown: top of the stack, in DRAW order (z, above every panel on it -- the
	# admin/debug dashboards included, because a chip that draws under the thing
	# it is drawn for is a lie) and in PICK order (last child, the engine's rule).
	var top_z: int = PANEL_Z
	for entry in _open_panels:
		var panel: Control = _get_panel(String(entry))
		if panel != null:
			top_z = maxi(top_z, panel.z_index)
	_back_button.z_index = maxi(BACK_CHIP_Z, top_z + 1)
	if _back_button.get_index() != get_child_count() - 1:
		move_child(_back_button, get_child_count() - 1)

func request_back_internal() -> void:
	# 0) Topmost interaction modal (Add Friend, exit confirm, ...)
	# closes first -- its close() pops it from the stack itself.
	if not _interactions.is_empty():
		var top = _interactions[-1]
		_interactions.erase(top)
		_update_back_button()
		if top != null and is_instance_valid(top):
			if top.has_method("close_modal"):
				top.close_modal()
			else:
				top.queue_free()
		return
	# 1) Topmost open panel closes first.
	if not _open_panels.is_empty():
		_close_top_menu_internal()
		return
	# 1b) The expanded chat dock is a HUD overlay, not a panel. It may not be on
	# the interaction stack yet (or at all in a bare HUD), so the back gesture
	# folds it here instead of dropping through to the exit question.
	var chat := _expanded_chat()
	if chat != null:
		if chat.has_method("collapse_dock"):
			chat.call("collapse_dock")
		return
	# 2) The expanded menu bar collapses before the exit question.
	var bar := _find_menu_bar()
	if bar != null and bar.get("_is_expanded") == true:
		if bar.has_method("hide_expanded"):
			bar.hide_expanded()
		return
	# 3) Nothing left to close: ask before leaving the world.
	_show_exit_confirm()

func _find_menu_bar() -> Node:
	var bar := get_node_or_null("MainMenuBar")
	if bar != null:
		return bar
	return find_child("MainMenuBar", true, false)

## The expanded chat dock, or null when chat is collapsed or absent. ChatUI lives
## under this manager in the HUD layer but can be mounted elsewhere in a probe
## (hud_layer.tscn vs a world scene), so fall back to a tree search.
func _expanded_chat() -> Node:
	var chat := find_child("ChatUI", true, false)
	if chat == null:
		var tree := get_tree()
		if tree != null and tree.root != null:
			chat = tree.root.find_child("ChatUI", true, false)
	if chat == null or not is_instance_valid(chat) or not chat.has_method("is_collapsed"):
		return null
	return chat if not bool(chat.is_collapsed()) else null

func _show_exit_confirm() -> void:
	# The exit question used to be a hand-built copy of the modal (its own dim,
	# centre, box, title, buttons) -- no X, no focus, no announcement, and not
	# on the back-gesture stack. It IS the modal: one veil, one door, one law.
	for i in _interactions:
		if is_instance_valid(i) and i.name == "ExitConfirm":
			return
	var modal = load("res://ui/components/interaction_modal.gd").show_modal(
		self, "Leave the world?",
		"Exit to the character select screen? Your progress stays saved.",
		"Exit", false, Callable(_exit_to_character_select), true)
	if modal == null:
		return
	# Named so a second back press (or a double tap) cannot stack a second one;
	# _register already pushed it and refreshed the Back button.
	modal.name = "ExitConfirm"

func _exit_to_character_select() -> void:
	# The modal that called this closes itself right after the callback
	# (InteractionModal._confirm), so there is nothing to dismiss here.
	# THE EXIT LAW: leaving the world stops every sound the world left
	# playing -- ambience loops, accents, one-shots, positional noises,
	# music. Runtime lookup (script-mode safe): a bare AudioService
	# identifier fails compile when the autoload is absent.
	var tree := Engine.get_main_loop() as SceneTree
	var audio: Node = tree.root.get_node_or_null(NodePath("AudioService")) if tree and tree.root else null
	if audio != null and audio.has_method("stop_all"):
		audio.call("stop_all")
	var gm = get_node_or_null("/root/GameManager")
	if gm != null and gm.has_method("change_state"):
		gm.change_state(gm.GameState.CHARACTER_SELECT)

func _notification(what: int) -> void:
	# Android system back (native builds): same stack as ESC/web back.
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		request_back_internal()

## Install the web back bridge: browser back pops history and would
## LEAVE the game. Push a sentinel history entry at HUD install; every
## popstate re-pushes it and fires request_back_internal() instead.
## Web-only and defensive: JavaScriptBridge is absent on other builds,
## so this resolves it through Engine (never a bare identifier -- that
## broke script-mode parsing before).
func _install_web_back_bridge() -> void:
	if _web_back_cb != null:
		return
	if not Engine.has_singleton("JavaScriptBridge"):
		return
	var js = Engine.get_singleton("JavaScriptBridge")
	if js == null or not js.has_method("create_callback"):
		return
	_web_back_cb = js.create_callback(_on_web_back)
	var win = js.get_interface("window")
	if win == null:
		_web_back_cb = null
		return
	win.synmergiaBackCallback = _web_back_cb
	js.eval("""
		if (!window.synmergiaBackInstalled) {
			window.synmergiaBackInstalled = true;
			history.pushState({synmergia: 1}, '');
			window.addEventListener('popstate', function () {
				history.pushState({synmergia: 1}, '');
				if (window.synmergiaBackCallback) {
					window.synmergiaBackCallback();
				}
			});
		}
	""", true)

func _on_web_back(_args: Array) -> void:
	request_back_internal()

## ---------- END BACK STACK ----------

func _close_all_menus_internal() -> void:
	# One door: every entry closes through _close_panel, so the state flag, the
	# panel's _on_close() hook and the touch-HUD re-arm happen once per panel.
	# duplicate(): _close_panel erases from _open_panels as it goes.
	for panel_name in _open_panels.duplicate():
		_close_panel(panel_name, _get_panel(panel_name))

## The settings screen registers with the one panel registry. Settings
## adopts INTO MenuManager after ready (z-stack law), so the node set
## is delegated: HudLayer.open/close route through open_menu/close_menu
## and ESC / back gestures see settings as a regular closable panel.
func register_settings_panel(panel: Control) -> void:
	_settings_panel = panel
	# Its own close (X, Save, Cancel) leaves the stack like every panel's.
	if panel != null and panel.has_signal("panel_closed"):
		var on_closed := _on_panel_closed.bind("settings")
		if not panel.panel_closed.is_connected(on_closed):
			panel.panel_closed.connect(on_closed)

func _get_panel(menu_name: String) -> Control:
	match menu_name:
		"inventory": return _inventory_panel
		"character": return _character_panel
		"guild": return _guild_panel
		"party": return _party_panel
		"friends": return _friends_panel
		"chat": return _chat_panel
		"quests": return _quest_panel
		"bank": return _bank_panel
		"mounts": return _mount_panel
		"blacksmith": return _blacksmith_panel
		"dock": return _dock_panel
		"skill_academy": return _skill_academy_panel
		"faction": return _faction_panel
		"achievement": return _achievement_panel
		"titles": return _title_panel
		"transfer": return _transfer_panel
		"trade": return _trade_panel
		"container": return _container_panel
		"ignore": return _ignore_panel
		"channels": return _channel_panel
		"premium": return _premium_panel
		"agents": return _agents_panel
		"sky_almanac": return _sky_almanac_panel
		"chronicle": return _chronicle_panel
		"voting": return _voting_panel
		"report": return _report_panel
		"lobby": return _lobby_panel
		"rooms": return _rooms_panel
		"market": return _market_panel
		"housing": return _housing_panel
		"session": return _session_panel
		"dialog": return _dialog_panel
		"admin": return _admin_panel
		"debug": return _debug_panel
		# The settings screen rides the SAME registry so the back stack
		# (ESC / Android back / web back) closes it BEFORE the exit
		# confirm: with it unregistered, ESC-while-settings-open fell
		# through to "Leave the world?" with the panel still up.
		"settings": return _settings_panel
		_: return null

func _set_hud_visible_internal(visible: bool) -> void:
	_is_hud_visible = visible
	# Placeholder law: the script-built bars are inert duplicates of the
	# real hud_layer widgets. The old blanket `visible = visible` RE-
	# SHOWED them on every HUD visibility change (the stray panel read
	# returns on the next state flip). Written without ternaries per
	# the repo parse-safety law.
	_action_bar.visible = false
	_quick_access_bar.visible = false
	_status_bar.visible = false
	var real_buff_bar := get_node_or_null("/root/HudLayer/BuffBar")
	if real_buff_bar != null:
		_buff_bar.visible = false
	else:
		_buff_bar.visible = visible
	hud_visibility_changed.emit(visible)

func _update_hp_internal(current: int, maximum: int) -> void:
	_update_bar("HPBar", current, maximum, UIStyles.COLORS.error)

func _update_mp_internal(current: int, maximum: int) -> void:
	_update_bar("MPBar", current, maximum, UIStyles.COLORS.info)

func _update_xp_internal(current: int, maximum: int) -> void:
	_update_bar("XPBar", current, maximum, UIStyles.COLORS.accent_gold)

func _update_bar(bar_name: String, current: int, maximum: int, color: Color) -> void:
	var bar: PanelContainer = _status_bar.get_node_or_null(bar_name)
	if not bar:
		return

	var fill: Panel = bar.get_node_or_null("Fill")
	if not fill:
		return

	var ratio := float(current) / float(maximum) if maximum > 0 else 0.0
	var bar_width := 150.0 * ratio

	fill.custom_minimum_size.x = bar_width

	var style := fill.get_theme_stylebox("panel")
	if style:
		style.bg_color = color

func _on_main_menu_panel_requested(panel_id: String) -> void:
	# Map main menu panel IDs to internal panel names
	var panel_map := {
		"inventory": "inventory",
		"character": "character",
		"skills": "skill_academy",
		"guild": "guild",
		"party": "party",
		"friends": "friends",
		"quests": "quests",
		"bank": "bank",
		"blacksmith": "blacksmith",
		"world_map": "world_map",
		"faction": "faction",
		"achievements": "achievement",
		"titles": "titles",
		"trade": "trade",
		"transfer": "transfer",
		"settings": "settings",
		"admin": "admin",
		"debug": "debug",
	}

	var internal_name: String = panel_map.get(panel_id, panel_id)

	# Special handling for settings (handled by HudLayer)
	if internal_name == "settings":
		if HudLayerScript.instance and HudLayerScript.instance.has_method("open_settings"):
			HudLayerScript.instance.open_settings()
		return

	# Special handling for world_map (handled by HudLayer)
	if internal_name == "world_map":
		if HudLayerScript.instance and HudLayerScript.instance.has_method("_toggle_world_map"):
			HudLayerScript.instance._toggle_world_map()
		return

	# Trade panel: the menu-item and R hotkey both route here now. With
	# no active session the panel shows its idle state ("no trade in
	# progress"); HudServices populates it when TradeService starts one.
	# (The old code silently no-oped here.)

	# Permission check for admin panel
	if internal_name == "admin":
		if not _pmgr():
			_notif_svc().notify(NotifKind.SECURITY_WARNING, "Admin panel unavailable", "MenuManager", "admin_unavail", {})
			return
		var player_id := ""
		if _gmanager() and _gmanager().selected_character_data:
			player_id = _gmanager().selected_character_data.id
		var pm := _pmgr()
		if not pm.has_permission(player_id, pm.Level.MOD):
			_notif_svc().notify(NotifKind.SECURITY_WARNING, "Insufficient permissions for Admin Panel", "MenuManager", "admin_perm", {}, player_id)
			return

	# Permission check for debug panel
	if internal_name == "debug":
		if not _pmgr():
			_notif_svc().notify(NotifKind.SECURITY_WARNING, "Debug panel unavailable", "MenuManager", "debug_unavail", {})
			return
		var player_id := ""
		if _gmanager() and _gmanager().selected_character_data:
			player_id = _gmanager().selected_character_data.id
		var pm2 := _pmgr()
		var is_admin: bool = pm2.has_permission(player_id, pm2.Level.ADMIN)
		var cfg := Engine.get_main_loop() as SceneTree
		var game_config := cfg.root.get_node_or_null(NodePath("GameConfig")) if cfg and cfg.root else null
		var is_dev: bool = game_config and game_config.get("Debug") and game_config.Debug.ALLOW_CHEATS
		if not is_admin and not is_dev:
			_notif_svc().notify(NotifKind.SECURITY_WARNING, "Insufficient permissions for Debug Panel", "MenuManager", "debug_perm", {}, player_id)
			return

	_toggle_menu_internal(internal_name)

func _unhandled_input(event: InputEvent) -> void:
	# NOTE: Panel hotkeys (I, C, P, G, F, Q, ESC) are handled by HudHotkeys.
	# This only handles chat-specific input. UNHANDLED phase: a focused text
	# field submits on Enter; only an Enter nobody used opens the chat. (From
	# _input it ran before the GUI, moved focus to the chat input, and the
	# admin console's command never ran.) A focused button / list activates
	# on Enter's RELEASE without marking the press handled, so it is skipped
	# by focus too -- moving focus on the press ate the activation. A
	# button / list only keeps Enter while its focus is keyboard-visible: a
	# mouse click hands a FOCUS_ALL button (action-bar pages, the menu bar)
	# HIDDEN focus, and that click must not turn the next Enter into a
	# second press instead of opening chat. A text field always keeps it.
	if event is InputEventKey and event.pressed and event.keycode == KEY_ENTER:
		var focus := get_viewport().gui_get_focus_owner()
		if focus is LineEdit or focus is TextEdit:
			return
		if (focus is BaseButton or focus is ItemList or focus is Tree) \
				and focus.has_focus(true):
			return
		if _chat_panel and _chat_panel.has_method("focus_input"):
			_chat_panel.focus_input()
			get_viewport().set_input_as_handled()

func _create_debug_panel() -> Control:
	"""Create a debug panel with developer tools."""
	var DebugPanelScript := preload("res://ui/components/ui_panel.gd")
	var panel: Control = DebugPanelScript.new()
	panel.set_panel_title("Debug Panel")
	panel.custom_minimum_size = Vector2(600, 400)

	# Build the debug UI after the panel is in the scene tree.
	# NOTE: the builder lives on MenuManager and must receive the panel
	# explicitly -- it used to be deferred onto the panel itself, which
	# has no such method ("Error calling deferred method ... Method not
	# found" at full boot).
	call_deferred("_debug_build_panel_ui", panel, self)

	return panel

func _debug_build_panel_ui(panel: Control, menu_manager: MenuManager) -> void:
	# The UIPanel creates a "Panel" child in _setup_overlay().
	# Resolve it on the panel, not on self (MenuManager).
	var panel_container: PanelContainer = panel.get_node_or_null("Panel")
	if not panel_container:
		return

	var vbox := VBoxContainer.new()
	vbox.set_anchors_preset(Control.PRESET_FULL_RECT)
	vbox.add_theme_constant_override("separation", UIStyles.space("sm"))
	panel_container.add_child(vbox)

	# ONE TAB LAW: the shared TabButton row over a page host (no stock TabContainer).
	var tab_holder := VBoxContainer.new()
	tab_holder.name = "Tabs"
	tab_holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tab_holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tab_holder.add_theme_constant_override("separation", UIStyles.space("sm"))
	vbox.add_child(tab_holder)

	var pages := VBoxContainer.new()
	pages.name = "Pages"
	pages.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var show_page := func(index: int) -> void:
		for i in range(pages.get_child_count()):
			(pages.get_child(i) as Control).visible = i == index

	var tab_row := UIStyles.create_tab_row([
		{"id": 0, "name": "System"},
		{"id": 1, "name": "Network"},
		{"id": 2, "name": "Performance"},
		{"id": 3, "name": "Entities"},
	], show_page)
	tab_row.custom_minimum_size.y = maxf(36.0, UIStyles.tap_floor())
	tab_holder.add_child(tab_row)
	tab_holder.add_child(pages)

	var floor_h: float = maxf(36.0, UIStyles.tap_floor())
	var make_refresh := func(text: String, spoken_name: String, action: Callable) -> Button:
		var btn := Button.new()
		btn.text = text
		btn.theme_type_variation = "GhostButton"
		btn.custom_minimum_size.y = floor_h
		btn.focus_mode = Control.FOCUS_ALL
		btn.pressed.connect(action)
		UIStyles.apply_accessibility(btn, spoken_name, spoken_name)
		return btn

	# System Info tab
	var sys_tab := VBoxContainer.new()
	sys_tab.name = "System"
	sys_tab.add_theme_constant_override("separation", UIStyles.space("sm"))
	pages.add_child(sys_tab)

	var sys_info := Label.new()
	sys_info.name = "sys_info_label"
	menu_manager._update_debug_sys_info(sys_info)
	sys_info.add_theme_font_size_override("font_size", UIStyles.font_rung("small"))
	sys_info.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	sys_info.autowrap_mode = TextServer.AUTOWRAP_WORD
	sys_info.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sys_tab.add_child(sys_info)

	var refresh_btn: Button = make_refresh.call("Refresh System Info", "Refresh system information",
		func(): menu_manager._update_debug_sys_info(sys_info))
	sys_tab.add_child(refresh_btn)

	# Network tab
	var net_tab := VBoxContainer.new()
	net_tab.name = "Network"
	net_tab.add_theme_constant_override("separation", UIStyles.space("sm"))
	pages.add_child(net_tab)

	var net_info := Label.new()
	net_info.name = "net_info_label"
	menu_manager._update_debug_net_info(net_info)
	net_info.add_theme_font_size_override("font_size", UIStyles.font_rung("small"))
	net_info.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	net_info.autowrap_mode = TextServer.AUTOWRAP_WORD
	net_info.size_flags_vertical = Control.SIZE_EXPAND_FILL
	net_tab.add_child(net_info)

	var net_refresh_btn: Button = make_refresh.call("Refresh Network Info", "Refresh network information",
		func(): menu_manager._update_debug_net_info(net_info))
	net_tab.add_child(net_refresh_btn)

	# Performance tab
	var perf_tab := VBoxContainer.new()
	perf_tab.name = "Performance"
	perf_tab.add_theme_constant_override("separation", UIStyles.space("sm"))
	pages.add_child(perf_tab)

	var perf_info := Label.new()
	perf_info.name = "perf_info_label"
	menu_manager._update_debug_perf_info(perf_info)
	perf_info.add_theme_font_size_override("font_size", UIStyles.font_rung("small"))
	perf_info.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	perf_info.autowrap_mode = TextServer.AUTOWRAP_WORD
	perf_info.size_flags_vertical = Control.SIZE_EXPAND_FILL
	perf_tab.add_child(perf_info)

	var perf_refresh_btn: Button = make_refresh.call("Refresh Performance", "Refresh performance information",
		func(): menu_manager._update_debug_perf_info(perf_info))
	perf_tab.add_child(perf_refresh_btn)

	# Entity Debug tab
	var entity_tab := VBoxContainer.new()
	entity_tab.name = "Entities"
	entity_tab.add_theme_constant_override("separation", UIStyles.space("sm"))
	pages.add_child(entity_tab)

	var entity_info := Label.new()
	entity_info.name = "entity_info_label"
	menu_manager._update_debug_entity_info(entity_info)
	entity_info.add_theme_font_size_override("font_size", UIStyles.font_rung("small"))
	entity_info.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	entity_info.autowrap_mode = TextServer.AUTOWRAP_WORD
	entity_info.size_flags_vertical = Control.SIZE_EXPAND_FILL
	entity_tab.add_child(entity_info)

	var entity_refresh_btn: Button = make_refresh.call("Refresh Entity Info", "Refresh entity information",
		func(): menu_manager._update_debug_entity_info(entity_info))
	entity_tab.add_child(entity_refresh_btn)

	show_page.call(0)

func _update_debug_sys_info(label: Label) -> void:
	var fps: float = Performance.get_monitor(Performance.TIME_FPS)
	label.text = "Godot Version: %s\nFPS: %d\nFrame Time: %.2f ms\nObjects: %d" % [
		Engine.get_version_info()["string"],
		fps,
		Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
		Engine.get_physics_frames()
	]

func _update_debug_net_info(label: Label) -> void:
	var net_tree := Engine.get_main_loop() as SceneTree
	var net_manager := net_tree.root.get_node_or_null(NodePath("NetworkManager")) if net_tree and net_tree.root else null
	label.text = "NetworkManager: %s\nQoSService: %s\nPeers: %d" % [
		"Loaded" if net_manager else "Not Loaded",
		"Loaded" if get_tree().root.get_node_or_null("QoSService") else "Not Loaded",
		net_manager.get_peer_count() if net_manager and net_manager.has_method("get_peer_count") else 0
	]

func _update_debug_perf_info(label: Label) -> void:
	label.text = "Use Profiler for detailed metrics\n\nFrame Time: %.2f ms\nPhysics Time: %.2f ms\nScript Time: %.2f ms" % [
		Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
		Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
		Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
	]

func _update_debug_entity_info(label: Label) -> void:
	var ent_tree := Engine.get_main_loop() as SceneTree
	var entity_service := ent_tree.root.get_node_or_null(NodePath("EntityService")) if ent_tree and ent_tree.root else null
	label.text = "EntityService: %s\nEntities: %d" % [
		"Loaded" if entity_service else "Not Loaded",
		entity_service.get_entity_count() if entity_service and entity_service.has_method("get_entity_count") else 0
	]
