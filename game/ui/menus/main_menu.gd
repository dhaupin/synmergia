## MainMenu - the title screen: login, character select entry and quit.
extends Control
const UIStyles = preload("res://ui/components/ui_styles.gd")
const Brand = preload("res://core/utils/branding.gd")

## Runtime autoload lookups (script-mode-safe; the bare identifiers
## fail compile when autoloads are absent -- script mode has no autoloads).
func _gamelog() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("GameLog")) if tree and tree.root else null

func _notificationservice() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("NotificationService")) if tree and tree.root else null

func _securityservice() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("SecurityService")) if tree and tree.root else null

func _gm() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("GameManager")) if tree and tree.root else null

func _a11y() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("A11yService")) if tree and tree.root else null

func _debugoverlay() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("DebugOverlay")) if tree and tree.root else null

## MainMenu - Main menu controller with UIStyles integration
## Round-6 simplification: ONE button, "Start" (the old Account flow:
## login / register / guest -> lobby -> play). The separate "Play"
## button and its direct-to-character-select flow are gone -- one
## button, one flow, no dead paths (play-test round 6, item 6).


@onready var start_button: Button = $MenuButtons/StartButton
@onready var quit_button: Button = $MenuButtons/QuitButton

func _ready() -> void:
	# Out-of-game surfaces (login, lobby, character select) hang off this
	# scene, so the theme lands here first and the Window carries it into
	# every scene the flow loads.
	UITheme.apply_root(get_tree().root)
	_apply_styles()
	_apply_branding()

	# Hide quit button on mobile/web
	if DisplayServer.get_name() == "Android" or OS.has_feature("web"):
		quit_button.visible = false

func _apply_branding() -> void:
	# The horizontal lockup (emblem + SYNMERGIA banner) replaces the
	# text title when the logo pack is present; text stays as fallback.
	var logo: Texture2D = Brand.lockup() if Brand else null
	if logo == null:
		return
	var title: Label = $Title
	var subtitle: Label = $Subtitle
	if title:
		title.visible = false
	if subtitle:
		subtitle.visible = false
	var banner := TextureRect.new()
	banner.name = "LogoBanner"
	banner.texture = logo
	banner.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	banner.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	banner.custom_minimum_size = Vector2(0, 220)
	banner.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# The logo, tagline and Start button are ONE centred column. The old
	# banner was pinned to the top of the screen, which left a large empty
	# gap between the wordmark and the only action.
	var menu := $MenuButtons as VBoxContainer
	if menu != null:
		menu.add_child(banner)
		menu.move_child(banner, 0)

func _apply_styles() -> void:
	# Start is THE primary action (play-test round 8, item 2): it used
	# to render as a ~200x30 default-theme button under a huge logo --
	# invisible CTA. Big green fill, generous font, dark text.
	var background := $Background as ColorRect
	if background != null:
		background.color = UIStyles.COLORS.background_dark
	start_button.custom_minimum_size = Vector2(380, 76)
	start_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	UIStyles.apply_cta_button(start_button)
	quit_button.custom_minimum_size = Vector2(380, 52)
	quit_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	UIStyles.ensure_theme(quit_button)
	quit_button.theme_type_variation = "GhostButton"

	var title: Label = $Title
	if title:
		title.add_theme_color_override("font_color", UIStyles.COLORS.accent_gold)

	var subtitle: Label = $Subtitle
	if subtitle:
		subtitle.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)

func _on_start_pressed() -> void:
	if _debugoverlay():
		_debugoverlay().log_click("StartButton", "goto_login", true)
	# One flow: login / register / guest -> lobby (per-account character
	# list) -> play. The old Account path -- the only wired flow since
	# round 3, so nothing is lost by dropping Play.
	if _gm():
		_gm().change_state(_gm().GameState.LOGIN)

func _on_quit_pressed() -> void:
	get_tree().quit()

func _open_settings_panel() -> void:
	# Lazily instantiate the shared settings panel over the menu.
	if _settings_panel != null and is_instance_valid(_settings_panel):
		_settings_panel.open()
		return
	var SettingsPanelScript = load("res://ui/components/settings_panel.gd")
	if SettingsPanelScript == null:
		return
	_settings_panel = SettingsPanelScript.new()
	add_child(_settings_panel)
	if _settings_panel.has_method("open"):
		_settings_panel.open()

func _on_settings_pressed() -> void:
	_open_settings_panel()

var _settings_panel: Control = null


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed:
		if event.keycode == KEY_TAB:
			# Focus cycling lives on _a11y() (one implementation for
			# every menu; prd-accessibility.md sec 8 disposition).
			# `shift_pressed`: the 3.x `shift` raised on every press, so
			# the ring never ran. A step the service made is consumed --
			# the engine's ui_focus_next runs after _input and would move
			# again; one it could not make (a list row shares its list's
			# node) falls through to the engine.
			var a11y := _a11y()
			if a11y == null:
				return
			var vp := get_viewport()
			var before := vp.gui_get_focus_owner()
			if event.shift_pressed:
				a11y.focus_prev()
			else:
				a11y.focus_next()
			if vp.gui_get_focus_owner() != before:
				vp.set_input_as_handled()
