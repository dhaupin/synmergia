## InputManager - Unified input handling for desktop, mobile, and controller
## Handles keyboard/mouse, touch, and gamepad input with automatic platform detection
extends Node

## Input modes
enum InputMode {
	AUTO,          # Auto-detect based on last input
	KEYBOARD_MOUSE,
	TOUCH,
	CONTROLLER
}

## Current input mode
var _input_mode: InputMode = InputMode.AUTO
var _last_input_type: String = ""

## Signals
signal input_mode_changed(mode: InputMode)
signal player_input(action: String, pressed: bool)
signal controller_connected()
signal controller_disconnected()
signal camera_move(relative: Vector2)

## Platform detection
var _is_mobile: bool = false
var _is_desktop: bool = false
var _is_web: bool = false

## Controller state
var _controller_id: int = -1
var _controller_deadzone: float = 0.15
var _controller_last_used: float = 0.0
var _controller_left_stick: Vector2 = Vector2.ZERO
var _controller_right_stick: Vector2 = Vector2.ZERO

## Touch state (legacy - now handled by VirtualJoystick)
var _joystick_active: bool = false
var _joystick_offset: Vector2 = Vector2.ZERO
var _joystick_max_radius: float = 60.0
var _camera_move: Vector2 = Vector2.ZERO

## TouchHud component (res://ui/components/virtual_joystick.gd).
## The identifier must never collide with Godot's native VirtualJoystick
## class, which the old script's class_name shadowed until parse.
## It is a touch-only UI screen (T097): loaded when the touch HUD mounts,
## not with the autoload compile.
const TOUCH_HUD_PATH := "res://ui/components/virtual_joystick.gd"
const PointerLaw = preload("res://core/input/pointer_law.gd")
## The ONE shape of the Settings > Controls keybind rows: setting key -> the
## InputMap action it drives + the authored default. Resolved by SCRIPT PATH so
## a tree whose class cache predates the file still parses.
const KeybindLaw = preload("res://core/input/keybind_law.gd")
var _virtual_joystick = null

## The touch HUD's mount override. `1` forces it, `0` refuses it, anything else
## is refused BY NAME (see parse_touch_hud_env) and the capability answer rules.
const TOUCH_HUD_ENV := "SYN_TOUCH_HUD"
## A live opt-in for THIS session (Settings > Controls, or a touch test). The
## gate must honour it afterwards, or the next gameplay state change hides the
## controls the player just asked for.
var _touch_hud_forced: bool = false

## The INTERNAL dispatch table: action -> key codes for what the player cannot
## rebind yet (sprint, crouch, targeting, chat, sit, emote) plus the two ability
## slots the Settings panel does not author.
##
## The twenty-two rows a player CAN rebind are NOT here: their defaults and
## action names live in `KeybindLaw.KEYBIND_SETTINGS`, and `apply_keybinds()`
## installs the resolved keycode into this table at boot. One table per
## concept -- the old literal carried its own copy of every rebindable default,
## which is how the panel's KEY_W and the engine's `move_forward` could drift
## apart without a single test noticing.
## action -> [keycode]. Seeded from KeybindLaw (the ONE table) by
## `_seed_keybindings`, then overwritten per row by `apply_keybind`. The old
## literal was a SECOND copy of the same defaults, which is how the panel's
## keycode and the engine's keycode could drift without a test noticing -- and
## how `toggle_pvp` kept claiming H while the HUD opened the blacksmith on it.
var _keybindings: Dictionary = {}

## Controller mappings (action -> joystick/button)
var _controller_mappings: Dictionary = {
	"move_axis_x": {"stick": 0, "axis": 0},  # Left stick X
	"move_axis_y": {"stick": 0, "axis": 1},  # Left stick Y
	"camera_x": {"stick": 1, "axis": 2},       # Right stick X
	"camera_y": {"stick": 1, "axis": 3},       # Right stick Y
	"interact": {"button": JOY_BUTTON_A},
	"jump": {"button": JOY_BUTTON_A},
	"dodge": {"button": JOY_BUTTON_B},
	"target_next": {"button": JOY_BUTTON_RIGHT_SHOULDER},
	"ability_1": {"button": JOY_BUTTON_DPAD_UP},
	"ability_2": {"button": JOY_BUTTON_DPAD_RIGHT},
	"ability_3": {"button": JOY_BUTTON_DPAD_DOWN},
	"ability_4": {"button": JOY_BUTTON_DPAD_LEFT},
	"open_inventory": {"button": JOY_BUTTON_Y},
	"open_character": {"button": JOY_BUTTON_X},
	"open_map": {"button": JOY_BUTTON_START},
	"pause": {"button": JOY_BUTTON_START}
}

## Script-mode-safe PlayerConfig lookup (the bare autoload identifier does not
## resolve in --script mode, where this service is loaded without autoloads).
func _player_config() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("PlayerConfig")) if tree and tree.root else null


func _ready() -> void:
	_detect_platform()
	_check_controller()
	# Seed BEFORE the actions are created: `_setup_input_actions` walks this
	# table to decide which actions must exist even with no event bound.
	_seed_keybindings()
	_setup_input_actions()
	# Install the saved keycodes into InputMap BEFORE anything polls an action.
	# A rebind that only lives in a dictionary is the dead write this lane
	# exists to kill: the panel saved a keycode and no action ever moved.
	apply_keybinds()
	_bind_internal_actions()
	_connect_setting_changes()
	camera_move.connect(_on_camera_move)
	# Engine-level joypad plug/drop: controller_disconnected had zero
	# emitters for the whole scaffolding era (the boot check only
	# connected), so HUD could never drop the pad's soft state. One
	# engine signal, both legs honest.
	if not Input.joy_connection_changed.is_connected(_on_joy_connection_changed):
		Input.joy_connection_changed.connect(_on_joy_connection_changed)

	# The touch HUD is BUILT only where it can be wanted (see the gate below).
	# It used to be created on every platform "so desktop players can toggle it
	# on", and the authored `touch_controls` default is TRUE, so the preference
	# never decided anything: a desktop with no touchscreen mounted eleven
	# buttons over its world and listed every one of them to a screen reader.
	# Capability now decides the mount; the preference only narrows it among
	# capable devices; the environment names an override. It still mounts
	# HIDDEN: gameplay gating (feedback #1) owns visibility, and
	# _on_gameplay_state_changed re-reveals it the moment the game is playable.
	if should_mount_touch_hud():
		_create_virtual_joystick()
	else:
		GameLog.info("InputManager: touch HUD not mounted (no touchscreen; %s=1 forces it)" % TOUCH_HUD_ENV)
	if GameManager:
		if not GameManager.game_state_changed.is_connected(_on_gameplay_state_changed):
			GameManager.game_state_changed.connect(_on_gameplay_state_changed)
		if not GameManager.paused.is_connected(_on_gameplay_state_changed):
			GameManager.paused.connect(_on_gameplay_state_changed)
		if not GameManager.resumed.is_connected(_on_gameplay_state_changed):
			GameManager.resumed.connect(_on_gameplay_state_changed)
		_on_gameplay_state_changed()
	else:
		GameLog.warn("InputManager: GameManager absent; touch HUD stays hidden")

	GameLog.info("InputManager: Mode=%s Mobile=%s Desktop=%s" % [_input_mode, _is_mobile, _is_desktop])


## Touch-HUD gameplay gate (feedback #1 + #5): the touch controls are
## part of the cohesive playable-HUD system, so they may only render in
## a playable state (PLAYING, or PAUSED where the HUD keeps context).
## Menus, character select, and any non-playable scene never see them.
## The per-platform PREFERENCE (PlayerConfig "touch_controls") decides
## WHETHER the controls appear in gameplay, not the state gate itself.
func _on_gameplay_state_changed(_state: int = 0) -> void:
	var gameplay: bool = false
	if GameManager:
		var st := GameManager.get_state()
		gameplay = (st == GameManager.GameState.PLAYING or st == GameManager.GameState.PAUSED)
	if not gameplay:
		if _virtual_joystick == null:
			return
		# hide_joystick, not just visible=false: CanvasLayer._input still
		# receives events while invisible, so an "enabled but hidden" HUD
		# would keep capturing touches in menus.
		_virtual_joystick.hide_joystick()
		_virtual_joystick.set_panels_open(false)
		return
	# The mount gate comes FIRST: a device that cannot use touch controls must
	# not build them just because the authored preference says true. The
	# preference still turns them OFF on a phone (get_account_setting default
	# true, so only a stored false changes anything).
	var want: bool = should_mount_touch_hud()
	if want and PlayerConfig:
		want = bool(PlayerConfig.get_account_setting("touch_controls", true))
	if want:
		set_touch_ui_visible(true)
		# A panel opened while we were hidden (or the boot race) must not
		# leave the touch HUD armed over it.
		_virtual_joystick.set_panels_open(false)
		var mm = get_node_or_null("/root/MenuManager")
		if mm != null and mm.get("_is_menu_open"):
			_virtual_joystick.set_panels_open(true)
	elif _virtual_joystick != null:
		# A device whose gate is closed never mounted a HUD, so there is
		# nothing to hide -- and calling through the null fired a SCRIPT
		# ERROR on every desktop that entered PLAYING (`Invalid call.
		# Nonexistent function 'hide_joystick' in base 'Nil'`). The same
		# guard already stood on the not-gameplay branch above; this is the
		# gameplay half of one law, not a second one.
		_virtual_joystick.hide_joystick()


## Does this device want a touch HUD? The capability answer is the hardware:
## a device that reports a touchscreen can use the touch controls, whatever OS
## it runs. It used to be `touchscreen AND (web OR mobile)`, and that AND was
## the defect: a Windows or Linux 2-in-1 has a real touchscreen and was classed
## incapable, so the stick and the buttons never mounted and the Settings
## toggle was the only way in. A desktop WITHOUT a touchscreen still draws no
## touch controls.
##
## The answer is also read by UIStyles.get_text_scale() and
## TooltipManager.pointer_is_mouse(), so one question keeps one answer.
func touch_hud_capable() -> bool:
	return _has_touchscreen()

## Test seam: a headless `--script` run has no touchscreen, so the OS probe
## cannot answer in a gate. -1 reads the OS; 0 and 1 name the answer. This is
## the same kind of seam `PointerLaw.reset()` gives the pointer law.
static var _touchscreen_probe: int = -1

static func set_touchscreen_probe_for_test(answer: int) -> void:
	_touchscreen_probe = clampi(answer, -1, 1)

func _has_touchscreen() -> bool:
	if _touchscreen_probe >= 0:
		return _touchscreen_probe == 1
	return DisplayServer.is_touchscreen_available()

## Parse the override: 1 mounts, 0 refuses, -1 means "not set" (the capability
## answer rules), -2 means "set to something that is not 1|0" -- refused BY NAME
## by the caller, never read as either answer.
static func parse_touch_hud_env(value: String) -> int:
	var v := value.strip_edges().to_lower()
	if v == "":
		return -1
	if v == "1" or v == "true" or v == "on":
		return 1
	if v == "0" or v == "false" or v == "off":
		return 0
	return -2

## The mount gate, asked once at boot (and again on every gameplay state
## change). Not the preference: its authored default is true, so it can never
## serve as an opt-in signal on a device that cannot use the controls. A
## desktop player who wants them says so in Settings (live for that session,
## and named as a live override in the log) or sets SYN_TOUCH_HUD=1.
func should_mount_touch_hud() -> bool:
	var raw := OS.get_environment(TOUCH_HUD_ENV)
	var override := parse_touch_hud_env(raw)
	if override == 1:
		return true
	if override == 0:
		return false
	if override == -2:
		GameLog.warn("InputManager: %s='%s' is not 1|0; the capability answer decides" % [TOUCH_HUD_ENV, raw])
	if _touch_hud_forced:
		return true
	return touch_hud_capable()

## What the gate decided, in words an agent or a test can read.
func touch_hud_gate() -> Dictionary:
	var override := parse_touch_hud_env(OS.get_environment(TOUCH_HUD_ENV))
	var mounted := _virtual_joystick != null
	var reason := "touch-capable device"
	if _touch_hud_forced and override != 0:
		reason = "a live opt-in asked for it on this device"
	if override == 1:
		reason = "%s=1 forced it" % TOUCH_HUD_ENV
	elif override == 0:
		reason = "%s=0 refused it" % TOUCH_HUD_ENV
	elif override == -2:
		reason = "%s is not 1|0 (refused by name); no touchscreen" % TOUCH_HUD_ENV
	elif not touch_hud_capable():
		reason = "no touchscreen reported on this device; set %s=1 or toggle it in Settings" % TOUCH_HUD_ENV
	return {
		"capable": touch_hud_capable(),
		"override": override,
		"mounted": mounted,
		"visible": mounted and _virtual_joystick.visible,
		"reason": reason,
	}

## Panels opened/closed (MenuManager funnel). Forwards to the touch HUD
## so it yields while any panel is up (feedback #3: panels over touch).
func set_touch_hud_panels_open(open_now: bool) -> void:
	var vj = get_virtual_joystick()
	if vj != null and vj.has_method("set_panels_open"):
		vj.set_panels_open(open_now)


func _detect_platform() -> void:
	_is_web = OS.has_feature("web")
	_is_mobile = (
		DisplayServer.get_name() == "Android" or
		DisplayServer.get_name() == "iOS" or
		OS.has_feature("mobile")
	)
	# S14-web: the web export IS touch-capable hardware whenever the
	# browser reports a coarse pointer (phones/tablets). Without this,
	# a phone browser was classed desktop: no touch HUD, no stick, no
	# buttons -- the world rendered but had no controls at all. The
	# PlayerConfig "touch_controls" setting still overrides in either
	# direction.
	if _is_web and _has_touchscreen():
		_is_mobile = true
	_is_desktop = (
		DisplayServer.get_name() == "Windows" or
		DisplayServer.get_name() == "Linux" or
		DisplayServer.get_name() == "macOS"
	)

	# Default mode based on platform
	if _is_mobile:
		_input_mode = InputMode.TOUCH
	elif _is_web:
		_input_mode = InputMode.AUTO
	else:
		_input_mode = InputMode.KEYBOARD_MOUSE

## Fill the dispatch table from the law. One entry per non-panel binding; the
## panel rows are filled by `apply_keybind` (they read PlayerConfig). Zero
## keycode literals live in this file: if a key is not in KeybindLaw, this
## manager does not know it.
func _seed_keybindings() -> void:
	_keybindings.clear()
	for action in KeybindLaw.other_actions():
		var key: int = KeybindLaw.other_key(String(action))
		_keybindings[String(action)] = [] if key <= 0 else [key]


## Install the INTERNAL rows (the ones the Settings panel does not author) into
## the InputMap from the SAME law the dispatch table is seeded from.
##
## Before this, only the rebindable rows were installed as InputMap events. The
## internal rows existed as ACTIONS with no event, so the dispatch scan cast
## them while the InputMap - the door a player's own rebind lands in, and the
## door `HudSkillBar.slot_has_key` reads - said "no key". The bar therefore
## printed no number on slots 7 and 8, two slots a press really does cast
## (measured round 82: physical keycodes 49..54 for ability_1..6, none for 7
## and 8). One pressable-key source now answers both readers.
func _bind_internal_actions() -> void:
	for action in KeybindLaw.other_actions():
		var name := String(action)
		var code: int = KeybindLaw.other_key(name)
		if code <= 0:
			# NO_KEY means "mouse or pad only": a key event here would be a lie.
			continue
		if not InputMap.has_action(name):
			InputMap.add_action(name)
		_bind_action(name, code)


func _setup_input_actions() -> void:
	# Every dispatched action must EXIST even when it owns no event yet: polling
	# a missing action is a silent false, which is how the phantom
	# `move_backward` name polled green for a whole scaffold era while the body
	# really walked on a hardcoded Input.is_key_pressed(KEY_S). The set is the
	# union of the internal dispatch table and the player-rebindable rows.
	var actions: Array = []
	for action in _keybindings:
		actions.append(String(action))
	for setting_key in KeybindLaw.setting_keys():
		var action := KeybindLaw.action_for(String(setting_key))
		if action != "" and not actions.has(action):
			actions.append(action)
	for action in actions:
		if not InputMap.has_action(action):
			InputMap.add_action(action)


## One hook for every keybind row: PlayerConfig already fans each settings
## write out on setting_changed, so a rebind applies the moment the panel saves
## it. No second writer, no per-frame poll.
func _connect_setting_changes() -> void:
	var pc := _player_config()
	if pc == null or not pc.has_signal("setting_changed"):
		return
	if not pc.setting_changed.is_connected(_on_account_setting_changed):
		pc.setting_changed.connect(_on_account_setting_changed)
	# PlayerConfig seeds the DEFAULTS at boot and swaps in the account's saved
	# rows on login, which replaces the whole dictionary without one
	# setting_changed per key. Without this hook the boot apply would keep the
	# authored defaults and quietly drop the player's rebinds until they
	# reopened Settings -- the same class as the lost ui_scale.
	if pc.has_signal("settings_loaded") and not pc.settings_loaded.is_connected(_on_settings_loaded):
		pc.settings_loaded.connect(_on_settings_loaded)


func _on_account_setting_changed(_category: int, key: String, _value: Variant) -> void:
	if KeybindLaw.action_for(key) != "":
		apply_keybind(key)


func _on_settings_loaded() -> void:
	apply_keybinds()

func _check_controller() -> void:
	for i in Input.get_connected_joypads():
		_controller_id = i
		controller_connected.emit()
		break

## Engine hook: the plug/drop law. A drop only counts when it is THE
## pad we were tracking; a plug re-checks and re-emits connected.
func _on_joy_connection_changed(device: int, connected: bool) -> void:
	if connected:
		_check_controller()
		GameLog.info("InputManager: Joypad %d connected" % device)
		return
	if _controller_id == device:
		_controller_id = -1
		controller_disconnected.emit()
		GameLog.info("InputManager: Joypad %d disconnected" % device)

func _create_virtual_joystick() -> void:
	if _virtual_joystick:
		return
	var touch_hud: Script = load(TOUCH_HUD_PATH)
	if touch_hud == null:
		return

	_virtual_joystick = touch_hud.new()
	add_child(_virtual_joystick)
	_virtual_joystick.joystick_moved.connect(_on_virtual_joystick_moved)
	_virtual_joystick.joystick_released.connect(_on_virtual_joystick_released)
	_virtual_joystick.button_pressed.connect(_on_virtual_button_pressed)
	_virtual_joystick.button_released.connect(_on_virtual_button_released)
	# Camera-look drags from the touch HUD feed the same camera_move
	# pipeline the controller right stick uses.
	_virtual_joystick.camera_look.connect(_on_virtual_camera_look)
	# COD auto-sprint: full-stick hold engages sprint like the Shift key.
	_virtual_joystick.sprint_override.connect(_on_virtual_sprint_override)

func _on_virtual_joystick_moved(_offset: Vector2, normalized: Vector2) -> void:
	_joystick_active = true
	_joystick_offset = normalized * _joystick_max_radius

func _on_virtual_joystick_released() -> void:
	_joystick_active = false
	_joystick_offset = Vector2.ZERO

func _on_virtual_camera_look(delta: Vector2) -> void:
	_camera_move = delta
	camera_move.emit(delta)

func _on_virtual_sprint_override(active: bool) -> void:
	player_input.emit("sprint", active)

func _on_virtual_button_pressed(action: String) -> void:
	player_input.emit(action, true)

func _on_virtual_button_released(action: String) -> void:
	player_input.emit(action, false)

func _input(event: InputEvent) -> void:
	_detect_input_type(event)
	_handle_event(event)

func _process(_delta: float) -> void:
	# Poll controller periodically
	if _input_mode == InputMode.CONTROLLER or _input_mode == InputMode.AUTO:
		_update_controller()

func _detect_input_type(event: InputEvent) -> void:
	var new_type := ""
	if event is InputEventKey:
		new_type = "keyboard"
	elif event is InputEventMouseButton or event is InputEventMouseMotion:
		new_type = "mouse"
	elif event is InputEventScreenTouch or event is InputEventScreenDrag:
		new_type = "touch"
	elif event is InputEventJoypadButton or event is InputEventJoypadMotion:
		new_type = "controller"

	# GHOSTS NEVER NAME THE DEVICE. `emulate_mouse_from_touch` forges a mouse
	# event for every finger and `emulate_touch_from_mouse` forges a touch for
	# every click; both carry device == DEVICE_ID_EMULATION, which is exactly
	# what PointerLaw answers. The old rule here was "a mouse event never counts
	# while the mode is TOUCH", which did stop the ghost (it used to downgrade
	# TOUCH mid-drag and kill the stick) but also swallowed a REAL mouse: a
	# desktop that had once seen a finger could never go back to the keyboard,
	# and a 2-in-1 with a touchscreen and a mouse stayed on touch controls.
	# Only a real event names the hardware now, and `_last_input_type` keeps it
	# to one change per switch.
	if (new_type == "mouse" or new_type == "touch") and PointerLaw.is_ghost(event):
		return

	if new_type != _last_input_type and new_type != "":
		_last_input_type = new_type
		_update_input_mode(new_type)

func _update_input_mode(new_type: String) -> void:
	var old_mode := _input_mode
	var new_mode := _input_mode

	match new_type:
		"keyboard", "mouse":
			if _input_mode != InputMode.KEYBOARD_MOUSE:
				new_mode = InputMode.KEYBOARD_MOUSE
		"touch":
			new_mode = InputMode.TOUCH
		"controller":
			new_mode = InputMode.CONTROLLER
			_controller_last_used = Time.get_ticks_msec()

	if new_mode != old_mode and _input_mode != InputMode.AUTO:
		_input_mode = new_mode
		input_mode_changed.emit(new_mode)
	elif new_mode != old_mode:
		_input_mode = new_mode

func _handle_event(event: InputEvent) -> void:
	match _input_mode:
		InputMode.KEYBOARD_MOUSE:
			_handle_keyboard_mouse(event)
		InputMode.TOUCH:
			# Touch input is fully owned by the VirtualJoystick HUD: floating
			# stick (left half), camera look (right half), buttons via GUI.
			pass
		InputMode.CONTROLLER:
			_handle_controller(event)

func _handle_keyboard_mouse(event: InputEvent) -> void:
	# Text entry guard: while the user is typing in a chat LineEdit or
	# any text field, gameplay keys must be inert (typing WASD in chat
	# must not walk the character). _input runs BEFORE GUI focus
	# consumes the event, so this check is the only thing standing
	# between the keyboard and the player.
	if _is_text_entry_focused():
		return
	# Keyboard actions
	if event is InputEventKey and event.pressed:
		var action := _get_keyboard_action(event)
		if action != "":
			player_input.emit(action, true)

	if event is InputEventKey and not event.pressed:
		var action := _get_keyboard_action(event)
		if action != "":
			player_input.emit(action, false)

	# Mouse click for interact. Ghosts (PointerLaw.is_ghost: the echo mouse
	# events Godot synthesizes from parsed touches, device=-1) are excluded:
	# without this, every touch tap ALSO forged an interact press.
	if event is InputEventMouseButton and event.pressed and not PointerLaw.is_ghost(event):
		if event.button_index == MOUSE_BUTTON_LEFT:
			player_input.emit("interact", true)
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			player_input.emit("target_next", true)

	# Left click - attack. The InputMap mouse binding was removed because
	# emulate_mouse_from_touch synthesized a left click for EVERY touch
	# (stick drags, camera swipes, button taps), forging attack
	# just_pressed edges on mobile. Keyboard/mouse mode re-injects the
	# action edge here so PC click-to-attack still works and touch mode
	# stays clean. PointerLaw.is_ghost is the deterministic synthesized-event
	# filter (probed: parsed touches synthesize mouse events with device=-1;
	# real pointer events carry device=32 under X11): the synthetic click for
	# the FIRST touch can arrive before the touch itself, so mode-based guards
	# alone cannot catch it.
	if event is InputEventMouseButton and not PointerLaw.is_ghost(event) \
			and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			Input.action_press("attack")
		else:
			Input.action_release("attack")

func _handle_controller(event: InputEvent) -> void:
	if event is InputEventJoypadButton and event.pressed:
		var action := _get_controller_action(event.button_index)
		if action != "":
			player_input.emit(action, true)

	if event is InputEventJoypadButton and not event.pressed:
		var action := _get_controller_action(event.button_index)
		if action != "":
			player_input.emit(action, false)

func _update_controller() -> void:
	if _controller_id < 0:
		return

	# Left stick - movement
	var lx := Input.get_joy_axis(_controller_id, JOY_AXIS_LEFT_X)
	var ly := Input.get_joy_axis(_controller_id, JOY_AXIS_LEFT_Y)
	_controller_left_stick = _apply_deadzone(Vector2(lx, ly))

	# Right stick - camera
	var rx := Input.get_joy_axis(_controller_id, JOY_AXIS_RIGHT_X)
	var ry := Input.get_joy_axis(_controller_id, JOY_AXIS_RIGHT_Y)
	_controller_right_stick = _apply_deadzone(Vector2(rx, ry))

	# Check if controller is in use
	if _controller_left_stick.length() > 0.1 or _controller_right_stick.length() > 0.1:
		_controller_last_used = Time.get_ticks_msec()
		if _input_mode != InputMode.CONTROLLER:
			_input_mode = InputMode.CONTROLLER
			input_mode_changed.emit(InputMode.CONTROLLER)

func _apply_deadzone(value: Vector2) -> Vector2:
	var result := value
	if result.length() < _controller_deadzone:
		result = Vector2.ZERO
	return result

func _get_keyboard_action(event: InputEventKey) -> String:
	# Physical keycode, so a rebind means the same PHYSICAL key on every layout.
	# Tie-break: when two actions share a keycode (ESC is both `open_settings`
	# and `close_ui`), the row the player can rebind wins -- the table they
	# edited is the authority, not an internal dispatch alias.
	var code := event.physical_keycode
	var internal_match := ""
	for action in _keybindings:
		if code in _keybindings[action]:
			if KeybindLaw.setting_for(String(action)) != "":
				return String(action)
			if internal_match == "":
				internal_match = String(action)
	return internal_match


## True while the user is typing into a text control (chat input,
## admin shell, settings fields). Guards both the event pipeline and
## the raw-key movement poll.
func _is_text_entry_focused() -> bool:
	var loop := Engine.get_main_loop()
	if loop == null or not (loop is SceneTree):
		return false
	var focus: Control = (loop as SceneTree).root.gui_get_focus_owner()
	if focus == null:
		return false
	return focus is LineEdit or focus is TextEdit or focus is CodeEdit

func _get_controller_action(button: int) -> String:
	for action in _controller_mappings:
		var mapping: Dictionary = _controller_mappings[action]
		if mapping.has("button") and mapping["button"] == button:
			return action
	return ""

func _on_camera_move(relative: Vector2) -> void:
	_camera_move = relative

## ============================================================================
## PUBLIC API
## ============================================================================

static func singleton() -> InputManager:
	return Engine.get_main_loop().root.find_child("InputManager", true, false)

func get_input_mode() -> InputMode:
	return _input_mode

func set_input_mode(mode: InputMode) -> void:
	_input_mode = mode
	input_mode_changed.emit(mode)

func is_mobile() -> bool:
	return _is_mobile

func is_desktop() -> bool:
	return _is_desktop

func is_controller_connected() -> bool:
	return _controller_id >= 0

func get_movement_input() -> Vector2:
	# Text entry guard: raw-key polling ignores GUI focus, so chat
	# typing would otherwise keep driving movement.
	if _is_text_entry_focused():
		return Vector2.ZERO
	# Priority: Controller > Touch joystick > Keyboard
	if _input_mode == InputMode.CONTROLLER and _controller_left_stick.length() > 0:
		return _controller_left_stick

	# The touch HUD is a live source whenever it is MOUNTED AND VISIBLE, not
	# only when the device's default mode happens to be TOUCH. A desktop player
	# who turns the controls on in Settings (or a test that does the same)
	# mounted a stick whose drag moved nothing, because the mode was still
	# KEYBOARD_MOUSE. The priority stays Controller > touch > keyboard.
	if _joystick_active and _touch_hud_live():
		return _joystick_offset / _joystick_max_radius

	# Keyboard: the InputMap actions are the ONLY source. The old legs OR-ed in
	# Input.is_key_pressed(KEY_W) and friends, so the hardcoded key won even
	# after a rebind was saved and applied -- and `move_backward` was a name no
	# action ever had. Apply-resolved events are what the player actually bound.
	var input := Vector2.ZERO
	if Input.is_action_pressed("move_forward"):
		input.y -= 1
	if Input.is_action_pressed("move_back"):
		input.y += 1
	if Input.is_action_pressed("move_left"):
		input.x -= 1
	if Input.is_action_pressed("move_right"):
		input.x += 1

	return input.normalized()

func get_camera_input() -> Vector2:
	if _input_mode == InputMode.CONTROLLER:
		return _controller_right_stick

	if _touch_hud_live():
		var move := _camera_move
		_camera_move = Vector2.ZERO
		return move

	return Vector2.ZERO

## Is the touch HUD mounted AND on screen? A hidden HUD keeps `CanvasLayer`
## input alive (see hide_joystick's note), so visibility is the honest test of
## "this HUD is capturing touches right now" -- the same test a player reads.
func _touch_hud_live() -> bool:
	return _virtual_joystick != null and _virtual_joystick.visible

func get_joystick_position() -> Vector2:
	return _joystick_offset

func is_joystick_active() -> bool:
	return _joystick_active

func set_touch_ui_visible(visible: bool) -> void:
	if visible and _virtual_joystick == null:
		# The honest opt-in: a desktop player (or a touch test) asked for the
		# controls, so build them now. Nothing else mounts them on a device that
		# cannot use them, and the request is named in the log because it does not
		# survive a restart on a device whose gate is closed.
		if not touch_hud_capable():
			GameLog.info("InputManager: touch HUD shown as a live override on this device")
		# Remembered for the session: the next gameplay state change must not
		# hide the controls the player just asked for.
		_touch_hud_forced = true
		_create_virtual_joystick()
	if not visible:
		_touch_hud_forced = false
	if _virtual_joystick:
		if visible:
			_virtual_joystick.show_joystick()
		else:
			_virtual_joystick.hide_joystick()
	if PlayerConfig and visible != bool(PlayerConfig.get_account_setting("touch_controls", not visible)):
		PlayerConfig.set_account_setting("touch_controls", visible)

## Direct access for scenes that bridge touch-HUD signals (world_playable
## connects camera_look into the player's ThirdPersonCamera). Untyped on
## purpose: naming TouchHud here made the compiler load the touch HUD with
## the autoloads (T097); the script loads only when the touch HUD mounts.
func get_virtual_joystick():
	return _virtual_joystick

## Install every saved keycode into InputMap. Returns how many rows applied.
func apply_keybinds() -> int:
	var applied := 0
	for setting_key in KeybindLaw.setting_keys():
		if apply_keybind(String(setting_key)):
			applied += 1
	return applied


## Resolve ONE row (the saved keycode, else the authored default) and bind it
## into InputMap and the dispatch table. False for a key that is not a keybind
## row: a named refusal, so a typo cannot silently create an action nobody
## owns.
func apply_keybind(setting_key: String) -> bool:
	var action := KeybindLaw.action_for(setting_key)
	if action == "":
		return false
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	var code := KeybindLaw.default_for(setting_key)
	var pc := _player_config()
	if pc != null:
		code = int(pc.get_account_setting(setting_key, code))
	_bind_action(action, code)
	# The dispatch scan reads this table, so the signal path (soft input, the
	# action bar, targeting) honours the same keycode the InputMap poll does.
	_keybindings[action] = [] if code <= 0 else [code]
	return true


## Bind one action to one keycode WITHOUT erasing what it already owns: the
## joypad axes project.godot binds to the move actions are not this table's to
## throw away, and a blanket action_erase_events() would kill the controller
## the first time a player rebinds W.
func _bind_action(action: String, code: int) -> void:
	var keep: Array = []
	for ev in InputMap.action_get_events(action):
		if not (ev is InputEventKey):
			keep.append(ev)
	InputMap.action_erase_events(action)
	for ev in keep:
		InputMap.action_add_event(action, ev)
	if code <= 0:
		return
	var key := InputEventKey.new()
	key.physical_keycode = code
	InputMap.action_add_event(action, key)


func rebind_key(action: String, key_code: int) -> bool:
	# A row the Settings panel owns records the keycode in its one settings key,
	# so the choice survives a restart; an internal action only moves the
	# runtime table (there is no row to save it in).
	var setting_key := KeybindLaw.setting_for(action)
	if setting_key != "":
		var pc := _player_config()
		if pc != null:
			pc.set_account_setting(setting_key, key_code)
		return apply_keybind(setting_key)
	if not _keybindings.has(action):
		return false
	_keybindings[action] = [key_code]
	_bind_action(action, key_code)
	return true

func get_keybind(action: String) -> Array:
	return _keybindings.get(action, [])


## True when `event` is the key currently bound to a settings row. ui/hud/
## hud_hotkeys.gd owns the HUD panel hotkeys and reads raw keycodes today, so
## this is the seam it needs to honour a rebind without growing a second key
## table of its own.
func matches_setting(event: InputEvent, setting_key: String) -> bool:
	if not (event is InputEventKey):
		return false
	var want := KeybindLaw.default_for(setting_key)
	var pc := _player_config()
	if pc != null:
		want = int(pc.get_account_setting(setting_key, want))
	if want <= 0:
		return false
	return (event as InputEventKey).physical_keycode == want
