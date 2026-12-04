## KeybindLaw - the ONE shape of the Settings > Controls keybind rows.
##
## A `key_*` account setting is an API, not a tuning value: the panel authors
## the row, PlayerConfig stores the keycode, and this table says WHICH InputMap
## action that keycode drives and what the authored default is. With three
## copies (a panel default, a panel action name, an InputManager default) none
## of them agreed, so a rebind saved a number nothing could consume:
##
##   * the panel passed action names that do not exist ("inventory",
##     "quest_log", "social"), while the engine actions are `open_inventory`,
##     `open_quests`, `open_friends`;
##   * the old table called the backward-walk action `move_backward`, but
##     project.godot binds `move_back` and the body polls
##     Input.get_vector("move_left", "move_right", "move_forward", "move_back"),
##     so `move_backward` was an empty phantom action that polled false forever.
##
## Core owns this shape (the action vocabulary + the defaults). The player's
## saved keycode is the value, and it lives in PlayerConfig.
##
## NO_KEY means "no key": the action stays mouse- or pad-bound only. `attack`
## ships that way on purpose -- project.godot binds it to the left mouse button,
## and the InputManager click path re-injects the edge for pointer input.
##
## `NO_CONSUMER_ACTIONS` NAMES the rows whose action exists and is bound but is
## not polled by any gameplay path yet. It is a refusal, not a fallback: a named
## gap beats a row that pretends to cast.
extends RefCounted

const NO_KEY: int = -1

## setting key -> {action, default}. Order is the panel's authoring order.
const KEYBIND_SETTINGS: Dictionary = {
	# Movement
	"key_move_forward": {"action": "move_forward", "default": KEY_W},
	"key_move_backward": {"action": "move_back", "default": KEY_S},
	"key_move_left": {"action": "move_left", "default": KEY_A},
	"key_move_right": {"action": "move_right", "default": KEY_D},
	"key_jump": {"action": "jump", "default": KEY_SPACE},
	"key_dodge": {"action": "dodge", "default": KEY_Q},
	# Combat
	"key_attack": {"action": "attack", "default": NO_KEY},
	"key_interact": {"action": "interact", "default": KEY_E},
	"key_ability_1": {"action": "ability_1", "default": KEY_1},
	"key_ability_2": {"action": "ability_2", "default": KEY_2},
	"key_ability_3": {"action": "ability_3", "default": KEY_3},
	"key_ability_4": {"action": "ability_4", "default": KEY_4},
	"key_ability_5": {"action": "ability_5", "default": KEY_5},
	"key_ability_6": {"action": "ability_6", "default": KEY_6},
	"key_ultimate": {"action": "ultimate", "default": KEY_R},
	# UI & Menus
	"key_inventory": {"action": "open_inventory", "default": KEY_I},
	"key_character": {"action": "open_character", "default": KEY_C},
	"key_skills": {"action": "open_skills", "default": KEY_K},
	"key_quest_log": {"action": "open_quests", "default": KEY_J},
	"key_map": {"action": "open_map", "default": KEY_M},
	"key_social": {"action": "open_friends", "default": KEY_O},
	"key_settings": {"action": "open_settings", "default": KEY_ESCAPE},
}

## Actions this table binds that no gameplay path polls yet. Named here so
## test_keybinds can assert the list is deliberate and small; the moment a
## consumer appears, the row comes out of this list.
const NO_CONSUMER_ACTIONS: Array = ["ultimate"]


## Every setting key the panel may author, in the table's order.
static func setting_keys() -> Array:
	return KEYBIND_SETTINGS.keys()


## The InputMap action a setting row drives, or "" for an unknown row.
static func action_for(setting_key: String) -> String:
	var row: Dictionary = KEYBIND_SETTINGS.get(setting_key, {})
	return String(row.get("action", ""))


## The authored default keycode for a setting row, or NO_KEY.
static func default_for(setting_key: String) -> int:
	var row: Dictionary = KEYBIND_SETTINGS.get(setting_key, {})
	return int(row.get("default", NO_KEY))


## The one setting row that owns an action, or "" when the action is not a
## player-rebindable one (sprint, crouch, targeting, chat -- those stay internal
## dispatch keys).
static func setting_for(action: String) -> String:
	for setting_key in KEYBIND_SETTINGS:
		var row: Dictionary = KEYBIND_SETTINGS[setting_key]
		if String(row.get("action", "")) == action:
			return String(setting_key)
	return ""


## False for an action the table binds but nothing polls (see
## NO_CONSUMER_ACTIONS). A caller that wants to claim "this rebind changes the
## game" must ask this first.
static func has_consumer(action: String) -> bool:
	if action == "":
		return false
	return not NO_CONSUMER_ACTIONS.has(action)
