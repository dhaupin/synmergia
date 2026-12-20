## KeybindLaw - the ONE table of every keyboard binding this game consumes.
##
## Two halves, one source:
##
##   * `KEYBIND_SETTINGS` -- the 22 rows the Settings > Controls panel authors.
##     A `key_*` account setting is an API, not a tuning value: the panel
##     authors the row, PlayerConfig stores the keycode, and this table says
##     WHICH InputMap action that keycode drives and what the authored default
##     is. With three copies (a panel default, a panel action name, an
##     InputManager default) none of them agreed, so a rebind saved a number
##     nothing could consume:
##       - the panel passed action names that do not exist ("inventory",
##         "quest_log", "social"), while the engine actions are
##         `open_inventory`, `open_quests`, `open_friends`;
##       - the old table called the backward-walk action `move_backward`, but
##         project.godot binds `move_back` and the body polls
##         `Input.get_vector("move_left", "move_right", "move_forward",
##         "move_back")`, so `move_backward` was an empty phantom action that
##         polled false forever.
##
##   * `OTHER_BINDINGS` -- every binding the panel does NOT author: movement
##     modifiers, targeting, the ninth and tenth ability slots, the HUD panel
##     stops, the back stack and chat. They are not rebindable on purpose (a
##     player who unbinds ESC or TAB can lock themselves out of the back stack),
##     but they are declared HERE, once, so `InputManager` owns no keycode
##     literal and `ui/hud/hud_hotkeys.gd` keeps no second key table.
##
## NO_KEY means "no key": the action stays mouse- or pad-bound only. No row
## uses it today. `attack` USED to, and the comment here was wrong about why:
## project.godot's `attack` action carried NO event at all (`events: []`), and
## the only press came from the InputManager's left-click edge
## (`Input.action_press("attack")` after the PointerLaw ghost filter). So a
## keyboard player could cast 1-8 and the ultimate but could not SWING. The
## body polls `Input.is_action_just_pressed("attack")`, and `apply_keybind`
## installs this row's key into that action, so Z now swings and the click
## edge still works. Z is the last free letter in the table (`sit` held it
## before it was deleted for having no consumer).
##
## ONE KEY, ONE JOB. Before this table the two tables disagreed on four keys:
## Q was dodge AND quests, J was quests AND the chronicle, O was settings AND
## friends, and ESC was settings AND the back stack. Each clash is resolved
## below toward the reading a body in combat needs (see SHARED_KEYS for the two
## keys that still share a gesture by design).
##
## `NO_CONSUMER_ACTIONS` NAMES the rows whose action exists and is bound but is
## not polled by any gameplay path. It is a refusal, not a fallback: a named gap
## beats a row that pretends to cast. It is empty today -- `ultimate` now
## reaches the action bar's signature slot (game/ui/components/action_bar.gd).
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
	# Combat. Z: the one letter this table leaves free (every other letter and
	# every digit 1-8 is a verb, a panel or a modifier), so a keyboard player
	# can swing without a mouse.
	"key_attack": {"action": "attack", "default": KEY_Z},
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
	# Q is dodge (a body in combat must be able to dodge on Q); the quest log
	# takes J, which is where the HUD already put it and where the old law put
	# `open_quests` -- so this row never had to move, the chronicle did.
	"key_quest_log": {"action": "open_quests", "default": KEY_J},
	"key_map": {"action": "open_map", "default": KEY_M},
	# F is friends (the HUD's own key, unchanged for years); O is settings, so
	# the old `open_friends` default of O was the collision, not the HUD.
	"key_social": {"action": "open_friends", "default": KEY_F},
	# O is settings. ESC is the back stack (`close_ui` below): one gesture, and
	# a rebindable row must not steal it from the player who rebinds it.
	"key_settings": {"action": "open_settings", "default": KEY_O},
}

## The half the panel does not author. `panel` is the MenuManager id the HUD
## dispatcher opens for that action -- "" for the actions that are not a panel
## stop (see `hud_special_for` for the three HUD children and the back stack).
const OTHER_BINDINGS: Dictionary = {
	# Gameplay keys with no Settings row.
	"sprint": {"key": KEY_SHIFT, "panel": ""},
	"crouch": {"key": KEY_CTRL, "panel": ""},
	"target_self": {"key": KEY_F1, "panel": ""},
	"target_nearest": {"key": KEY_F2, "panel": ""},
	"target_previous": {"key": KEY_TAB, "panel": ""},
	"target_next": {"key": KEY_TAB, "panel": ""},
	"ability_7": {"key": KEY_7, "panel": ""},
	"ability_8": {"key": KEY_8, "panel": ""},
	# HUD panel stops.
	"open_party": {"key": KEY_P, "panel": "party"},
	"open_guild": {"key": KEY_G, "panel": "guild"},
	"open_bank": {"key": KEY_B, "panel": "bank"},
	"open_blacksmith": {"key": KEY_H, "panel": "blacksmith"},
	# N belongs to the Notification Center (notification_toast.gd), so the
	# faction pane takes Home: one key, one job. Both used to open on N, and
	# the center stayed behind the faction pane after it closed.
	"open_faction": {"key": KEY_HOME, "panel": "faction"},
	"open_achievements": {"key": KEY_Y, "panel": "achievement"},
	"open_transfer": {"key": KEY_X, "panel": "transfer"},
	# R is the ultimate (the panel authors it, and the action bar prints R on
	# the signature slot), so the trade window takes the next free function key.
	"open_trade": {"key": KEY_F6, "panel": "trade"},
	"open_titles": {"key": KEY_T, "panel": "titles"},
	"open_sky_almanac": {"key": KEY_V, "panel": "sky_almanac"},
	# The chronicle moves off J (the quest log's key) to the next free function
	# key beside the combat log and the vote board.
	"open_chronicle": {"key": KEY_F7, "panel": "chronicle"},
	"open_lobby": {"key": KEY_L, "panel": "lobby"},
	# F5 is the room board: the dungeon/arena list a player can CHOOSE from.
	# It sits beside the lobby's L because LFG posts are not rooms.
	"open_rooms": {"key": KEY_F5, "panel": "rooms"},
	# F4 is the SESSION lobby: host or join a loopback session. NetSession had
	# a transport and no surface, so nobody could host; it sits one key before
	# the room board because a session is the wider door.
	"open_session": {"key": KEY_F4, "panel": "session"},
	"open_mounts": {"key": KEY_U, "panel": "mounts"},
	# F3 is the waypoint list. It shipped as a HUD child with a `toggle_panel()`
	# and NO caller at all: a panel a player could never open (round 75). F3 is
	# the next free function key -- F1/F2 are targeting, F4..F9 are taken.
	"open_waypoints": {"key": KEY_F3, "panel": ""},
	"open_voting": {"key": KEY_F9, "panel": "voting"},
	# Not a MenuManager panel: the HUD children and the back stack. `open_map`
	# and `open_settings` are NOT listed here -- their key comes from the
	# rebindable rows (key_map, key_settings), so listing them twice would be
	# two sources for one binding.
	"open_combat_log": {"key": KEY_F8, "panel": ""},
	# F10 and F11 are the last two function keys the table had left. `agents`
	# was REGISTERED in MenuManager with no door at all (no key, no row, no
	# caller), so a pane that exists could never be opened; `report` is a player
	# verb whose only opener was a chip in the targeting menu.
	# The market board takes the apostrophe: every LETTER, every digit 1-9, `/`
	# (the tests keep it free) and F1-F11 are already a verb, a panel or a
	# modifier, and F12 belongs to the admin toolbar. The row is a panel stop,
	# so tapping the menu bar's Market row opens the same pane on a phone.
	"open_market": {"key": KEY_APOSTROPHE, "panel": "market"},
	"open_agents": {"key": KEY_F10, "panel": "agents"},
	"open_report": {"key": KEY_F11, "panel": "report"},
	# The housing board: 0 is the last free number (1-8 are the skill slots, and
	# every letter, `/` and F1-F11 are already a verb, a panel or a modifier). It
	# sits beside Z (attack) as a home key; the bar's Housing row is the touch door.
	"open_housing": {"key": KEY_0, "panel": "housing"},
	"close_ui": {"key": KEY_ESCAPE, "panel": ""},
	"open_chat": {"key": KEY_ENTER, "panel": ""},
	# `sit` (Z) and `emote` (/) lived here and NOTHING read either one: the
	# body has no sit mechanic, and the emote vocabulary is a TYPED chat
	# command (ChatService parses "emote"/"me"/"e"). A key bound to an action
	# no one polls is a promise the game does not keep, so they are gone
	# rather than carried as decoration (test_input_consumers is the gate).
}

## Actions whose NAME begins with `open_` but which are NOT a panel stop. The
## chat field takes focus rather than opening a window, so a MenuManager id
## would be a lie; test_input_law reads this list instead of special-casing a
## name it would then have to keep in step by hand.
const NOT_A_PANEL: Array = ["open_chat"]

## The three actions that toggle a HUD CHILD rather than a MenuManager panel,
## plus the back stack. `hud_hotkeys.gd` owns no names: it asks this table.
const HUD_SPECIAL_ACTIONS: Dictionary = {
	"open_map": "world_map",
	"open_settings": "settings",
	"open_combat_log": "combat_log",
	"open_waypoints": "waypoints",
	"close_ui": "back",
}

## Keys two bindings share ON PURPOSE, with the tie-break named. Every other
## key in the table is unique; `test_input_law` gates that, so a future row
## cannot quietly retake a key that already means something.
const SHARED_KEYS: Dictionary = {
	KEY_TAB: "targeting (polled) and the HUD's panel ring (only while a panel is open)",
	KEY_U: "dismount while mounted (project.godot's `dismount`, polled by the body) and the stable while walking (this table's `open_mounts`)",
	# ESC was two bindings in two sources with the tie-break written by hand in
	# game_manager._input and now here as well: while a panel is open ESC closes
	# the top panel and NO pause happens; with nothing open it pauses the game.
	KEY_ESCAPE: "the back stack (this table's `close_ui`, dispatched by HudHotkeys) and project.godot's `pause` (GameManager): a panel open means ESC closes it and does not pause",
}

## Actions this table binds that no gameplay path polls yet. Named here so
## test_keybinds can assert the list is deliberate and small; the moment a
## consumer appears, the row comes out of this list.
const NO_CONSUMER_ACTIONS: Array = []


## Every setting key the panel may author, in the table's order.
static func setting_keys() -> Array:
	return KEYBIND_SETTINGS.keys()


## Every non-panel binding, in the table's order.
static func other_actions() -> Array:
	return OTHER_BINDINGS.keys()


## The InputMap action a setting row drives, or "" for an unknown row.
static func action_for(setting_key: String) -> String:
	var row: Dictionary = KEYBIND_SETTINGS.get(setting_key, {})
	return String(row.get("action", ""))


## The authored default keycode for a setting row, or NO_KEY.
static func default_for(setting_key: String) -> int:
	var row: Dictionary = KEYBIND_SETTINGS.get(setting_key, {})
	return int(row.get("default", NO_KEY))


## The authored keycode for a non-panel action, or NO_KEY.
static func other_key(action: String) -> int:
	var row: Dictionary = OTHER_BINDINGS.get(action, {})
	return int(row.get("key", NO_KEY))


## True when this action belongs to the non-panel half of the table.
static func is_other_action(action: String) -> bool:
	return OTHER_BINDINGS.has(action)


## The MenuManager panel id this action opens, or "" when it opens a HUD child
## (see `hud_special_for`) or is not a panel stop at all.
static func panel_for(action: String) -> String:
	if OTHER_BINDINGS.has(action):
		return String(OTHER_BINDINGS[action].get("panel", ""))
	for setting_key in KEYBIND_SETTINGS:
		if action_for(String(setting_key)) == action:
			return String(PANEL_IDS.get(action, ""))
	return ""


## The MenuManager ids for the panel actions that live in the rebindable half.
const PANEL_IDS: Dictionary = {
	"open_inventory": "inventory",
	"open_character": "character",
	"open_skills": "skill_academy",
	"open_quests": "quests",
	"open_friends": "friends",
}


## "world_map" | "settings" | "combat_log" | "back" for the four actions the
## HUD dispatches itself, else "".
static func hud_special_for(action: String) -> String:
	return String(HUD_SPECIAL_ACTIONS.get(action, ""))


## The one setting row that owns an action, or "" when the action is not a
## player-rebindable one (sprint, crouch, targeting, chat -- those stay internal
## dispatch keys).
static func setting_for(action: String) -> String:
	for setting_key in KEYBIND_SETTINGS:
		var row: Dictionary = KEYBIND_SETTINGS[setting_key]
		if String(row.get("action", "")) == action:
			return String(setting_key)
	return ""


## The action bound to a key in the NON-panel half, or "". The rebindable rows
## are resolved by the caller through InputManager.matches_setting (they read
## PlayerConfig); this answers the rows that have no setting to read.
static func other_action_for_key(code: int) -> String:
	if code <= 0:
		return ""
	for action in OTHER_BINDINGS:
		if int(OTHER_BINDINGS[action].get("key", NO_KEY)) == code:
			return String(action)
	return ""


## The action that already owns `code`, or "" when the key is free.
##
## This is the ONE door a rebind asks before it writes. `skip` is the setting
## row being rebound (a row never conflicts with itself); `saved` maps
## setting_key -> keycode for the rows the player has edited, and a row missing
## from it answers its authored default. The Settings panel used to compare
## only its own rows and then SAVE anyway, so a rebind onto a body action
## (dodge on W) or onto a HUD stop saved cleanly and then did nothing -- or
## stole the key from the body. A taken key is refused, never saved.
static func owner_of_key(code: int, skip: String, saved: Dictionary = {}) -> String:
	if code <= 0:
		return ""
	for setting_key in KEYBIND_SETTINGS:
		var k := String(setting_key)
		if k == skip:
			continue
		var bound: int = int(saved[k]) if saved.has(k) else default_for(k)
		if bound == code:
			return action_for(k)
	for action in OTHER_BINDINGS:
		if other_key(String(action)) == code:
			return String(action)
	return ""


## action -> authored keycode, for the whole table. InputManager seeds its
## dispatch scan from this instead of keeping a second copy of the defaults.
static func all_defaults() -> Dictionary:
	var out: Dictionary = {}
	for action in OTHER_BINDINGS:
		out[String(action)] = int(OTHER_BINDINGS[action].get("key", NO_KEY))
	for setting_key in KEYBIND_SETTINGS:
		out[action_for(String(setting_key))] = default_for(String(setting_key))
	return out


## Every key two DIFFERENT bindings claim, ignoring the deliberate shares in
## SHARED_KEYS. Empty is the healthy answer; test_input_law asserts it.
static func duplicate_keys() -> Array:
	var owners: Dictionary = {}
	var clashes: Array = []
	for setting_key in KEYBIND_SETTINGS:
		var code: int = default_for(String(setting_key))
		if code <= 0:
			continue
		var action: String = action_for(String(setting_key))
		if owners.has(code) and String(owners[code]) != action:
			clashes.append({"key": code, "actions": [String(owners[code]), action]})
		else:
			owners[code] = action
	for action in OTHER_BINDINGS:
		var code: int = other_key(String(action))
		if code <= 0:
			continue
		if owners.has(code) and String(owners[code]) != String(action):
			clashes.append({"key": code, "actions": [String(owners[code]), String(action)]})
		elif not owners.has(code):
			owners[code] = String(action)
	var kept: Array = []
	for clash in clashes:
		if not SHARED_KEYS.has(int(clash["key"])):
			kept.append(clash)
	return kept


## False for an action the table binds but nothing polls (see
## NO_CONSUMER_ACTIONS). A caller that wants to claim "this rebind changes the
## game" must ask this first.
static func has_consumer(action: String) -> bool:
	if action == "":
		return false
	return not NO_CONSUMER_ACTIONS.has(action)
