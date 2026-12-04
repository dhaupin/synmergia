## AccountSettingsData - the AUTHORED account-settings defaults (one record).
##
## `player_config.gd` owned `const DEFAULT_ACCOUNT_SETTINGS: Dictionary` with
## fifty-three literal rows (general, graphics, audio, gameplay, privacy, chat
## plus a nested channel_toggles dict). Those values are CONTENT: a designer
## retunes a default without touching a service. The service keeps the
## BEHAVIOUR -- seeding a fresh account, merging a saved row over the defaults,
## saving, emitting, and the named refusal when the record is gone.
##
## THE SPLIT, and why the key list stays here rather than in the .tres:
##
##   * The KEYS are SHAPE. A caller writes `get_account_setting("auto_loot")`,
##     so a key is an API: renaming one is a code change, and the type a key
##     carries is the contract every panel and every consumer relies on. That
##     is `game/core/`'s job (the `@export` surface stays in core).
##   * The VALUES are DATA. They live in
##     `data/balance/account_settings_defaults.tres`, row for row.
##
## `KEYS` is therefore a shape table, not a catalog: it holds no tuning value,
## and the validator REFUSES a record that disagrees with it -- an unknown key,
## a missing key, an empty key, or a value whose type is not the key's type.
## The nested `channel_toggles` dict has its own channel list for the same
## reason (a mistyped channel used to be a silent extra chat tab).
##
## NO FALLBACK DICTIONARY. A missing or malformed record means `defaults_copy()`
## returns {} and `PlayerConfig` logs a named refusal -- a fresh account starts
## with no tuned rows rather than sixty rows quietly seeded from code, which is
## exactly the second catalog this record replaced.
extends Resource
class_name AccountSettingsData

const DATA_ID: String = "account_settings_defaults"
const RECORD_PATH: String = "res://data/balance/account_settings_defaults.tres"

## The SHAPE: every account setting key and the Variant type its value must be.
## A key that is not here is unknown; a key here that is missing from the record
## is a refusal. Order is the authoring order the record follows.
const KEYS: Dictionary = {
	# General
	"show_tutorial_tooltips": TYPE_BOOL,
	"showtutorial": TYPE_BOOL,
	"auto_accept_party_invites": TYPE_BOOL,
	"auto_accept_guild_invites": TYPE_BOOL,
	"friend_on_whisper": TYPE_BOOL,
	# Glider (S12): "auto" pops the wing above the height gate; "manual"
	# requires pressing jump again mid-fall (owner decision).
	"glider_deployment": TYPE_STRING,
	# Graphics
	"graphics_quality": TYPE_INT,
	"vsync_enabled": TYPE_BOOL,
	"max_fps": TYPE_INT,
	"show_fps_counter": TYPE_BOOL,
	"particle_effects": TYPE_BOOL,
	"show_other_players": TYPE_BOOL,
	"player_nameplates": TYPE_BOOL,
	"show_damage_numbers": TYPE_BOOL,
	"show_health_bars": TYPE_BOOL,
	"ui_scale": TYPE_FLOAT,
	"ambient_occlusion": TYPE_BOOL,
	"shadow_quality": TYPE_INT,
	# The four Graphics-tab rows the panel authored but the shape never
	# declared (2026-12-04): a `set_account_setting` on an unknown key was
	# accepted by PlayerConfig and then refused by every validator, so the
	# control saved a value no shape could carry. They are indices into
	# `data/balance/graphics_presets.tres`, not literals.
	"resolution": TYPE_INT,
	"window_mode": TYPE_INT,
	"bloom_effects": TYPE_BOOL,
	"antialiasing": TYPE_INT,
	# Accessibility. `ui_text_scale`, `reduce_motion` and `high_contrast` were
	# READ long before they were declared here (UIPanel, UIStyles, MenuManager),
	# so a write was honoured by a reader the shape could not see. Every one of
	# these rows had a panel control and no shape entry (2026-12-04 round).
	"ui_text_scale": TYPE_FLOAT,
	"colorblind_mode": TYPE_BOOL,
	"colorblind_type": TYPE_INT,
	"high_contrast": TYPE_BOOL,
	"reduce_motion": TYPE_BOOL,
	"screen_reader": TYPE_BOOL,
	"flash_effects": TYPE_BOOL,
	"damage_number_scale": TYPE_BOOL,
	"screen_shake": TYPE_BOOL,
	"touch_controls": TYPE_BOOL,
	# Controls / Audio rows the panel authored with no shape entry.
	"mouse_sensitivity": TYPE_FLOAT,
	"mute_on_focus_loss": TYPE_BOOL,
	# Social notifications: one toggle per event that can produce a toast.
	# NotificationService resolves the toggle at delivery time, in ONE place.
	"notify_friend_online": TYPE_BOOL,
	"notify_guild_online": TYPE_BOOL,
	"notify_party_invite": TYPE_BOOL,
	"notify_trade_request": TYPE_BOOL,
	"notify_quest_complete": TYPE_BOOL,
	"notify_achievement": TYPE_BOOL,
	# Audio
	"master_volume": TYPE_FLOAT,
	"music_volume": TYPE_FLOAT,
	"sfx_volume": TYPE_FLOAT,
	"voice_volume": TYPE_FLOAT,
	"ambient_volume": TYPE_FLOAT,
	"ui_sounds": TYPE_BOOL,
	"enable_music": TYPE_BOOL,
	"enable_voice_chat": TYPE_BOOL,
	# Gameplay
	"auto_loot": TYPE_BOOL,
	"auto_attack": TYPE_BOOL,
	"show_minimap": TYPE_BOOL,
	"camera_distance": TYPE_FLOAT,
	"camera_rotation_speed": TYPE_FLOAT,
	"camera_smoothing": TYPE_BOOL,
	"camera_fov": TYPE_INT,
	"camera_mode": TYPE_INT,
	"invert_y_axis": TYPE_BOOL,
	"invert_x_axis": TYPE_BOOL,
	"enable_subtitles": TYPE_BOOL,
	"language": TYPE_STRING,
	# Privacy
	"show_online_status": TYPE_BOOL,
	"allow_friend_requests": TYPE_BOOL,
	"allow_guild_invites": TYPE_BOOL,
	"receive_whispers": TYPE_BOOL,
	"receive_party_invites": TYPE_BOOL,
	"show_location_to_friends": TYPE_BOOL,
	"block_trade_requests": TYPE_BOOL,
	"profile_visibility": TYPE_INT,
	# Chat
	"chat_font_size": TYPE_INT,
	"chat_opacity": TYPE_FLOAT,
	"chat_timestamps": TYPE_INT,
	"chat_sounds": TYPE_BOOL,
	"show_chat_filters": TYPE_BOOL,
	"profanity_filter": TYPE_BOOL,
	"channel_toggles": TYPE_DICTIONARY,
	# Keybinds: a keycode per rebindable action. The KEY is the setting's API
	# (the panel writes it, PlayerConfig stores it); WHICH InputMap action it
	# drives and what the authored default is belong to
	# `core/input/keybind_law.gd`, which refuses a row it does not know. The
	# defaults here are that table's values, so the record is not a second
	# source -- `test_keybinds` fails the moment the two drift.
	"key_move_forward": TYPE_INT,
	"key_move_backward": TYPE_INT,
	"key_move_left": TYPE_INT,
	"key_move_right": TYPE_INT,
	"key_jump": TYPE_INT,
	"key_dodge": TYPE_INT,
	"key_attack": TYPE_INT,
	"key_interact": TYPE_INT,
	"key_ability_1": TYPE_INT,
	"key_ability_2": TYPE_INT,
	"key_ability_3": TYPE_INT,
	"key_ability_4": TYPE_INT,
	"key_ability_5": TYPE_INT,
	"key_ability_6": TYPE_INT,
	"key_ultimate": TYPE_INT,
	"key_inventory": TYPE_INT,
	"key_character": TYPE_INT,
	"key_skills": TYPE_INT,
	"key_quest_log": TYPE_INT,
	"key_map": TYPE_INT,
	"key_social": TYPE_INT,
	"key_settings": TYPE_INT,
}

## The chat channels `channel_toggles` must carry, all bool. The old literal's
## seven keys, authored once so a record cannot add a channel no panel shows
## or drop one a filter reads.
const CHANNEL_TOGGLES: Array = [
	"global", "zone", "party", "guild", "whisper", "trade", "system",
]

@export var id: String = DATA_ID

## key -> value. Authored in data/balance/account_settings_defaults.tres.
@export var defaults: Dictionary = {}

static var _current: AccountSettingsData = null
## One resolution attempt, ever. This is NOT a fallback catalog: the only thing
## it can resolve is the authored .tres, so a reader with no DataService (a
## script-mode probe, a tool) sees the same rows a booted game does.
static var _resolved: bool = false


## Install a validated record. A malformed record is refused and the previous
## record is kept -- a half-loaded default set is worse than an old one.
static func install(record: AccountSettingsData) -> bool:
	if record == null or not record.is_valid():
		return false
	_current = record
	_resolved = true
	return true


static func _resolve() -> AccountSettingsData:
	if _current != null or _resolved:
		return _current
	_resolved = true
	if ResourceLoader.exists(RECORD_PATH):
		var record = ResourceLoader.load(RECORD_PATH)
		if record != null and record.has_method("is_valid") and record.is_valid():
			_current = record
	return _current


static func current() -> AccountSettingsData:
	return _resolve()


## The authored defaults as a fresh copy, or {} with no record. A caller that
## mutates what it gets must never edit the shared record.
static func defaults_copy() -> Dictionary:
	var record := _resolve()
	if record == null:
		return {}
	return record.defaults.duplicate(true)


## One authored default, or null when there is no record (or no such key).
static func get_default(key: String) -> Variant:
	var record := _resolve()
	if record == null:
		return null
	return record.defaults.get(key)


## Why a record is REFUSED, by name ("" means it is valid).
func validation_error() -> String:
	if defaults.is_empty():
		return "no default rows (an empty default set is not a record)"
	for key in defaults.keys():
		if not (key is String):
			return "a default key is not a string (%s)" % str(key)
		var name := str(key)
		if name.strip_edges().is_empty():
			return "a default key is empty"
		if not KEYS.has(name):
			return "unknown account setting '%s' (the shape has %d keys)" % [name, KEYS.size()]
		var want: int = int(KEYS[name])
		var got: int = typeof(defaults[key])
		if got != want:
			return "account setting '%s' is a %s, the shape says %s" % [name, type_string(got), type_string(want)]
	for name in KEYS.keys():
		if not defaults.has(name):
			return "account setting '%s' is missing (the shape requires all %d keys)" % [str(name), KEYS.size()]
	var channels = defaults.get("channel_toggles", null)
	if not (channels is Dictionary):
		return "channel_toggles is not a dictionary"
	var toggles: Dictionary = channels
	for name in CHANNEL_TOGGLES:
		if not toggles.has(name):
			return "channel_toggles is missing '%s'" % str(name)
		if typeof(toggles[name]) != TYPE_BOOL:
			return "channel_toggles.'%s' is a %s, it must be a bool" % [str(name), type_string(typeof(toggles[name]))]
	for name in toggles.keys():
		if not CHANNEL_TOGGLES.has(str(name)):
			return "channel_toggles has unknown channel '%s' (known: %s)" % [str(name), ", ".join(CHANNEL_TOGGLES)]
	return ""


func is_valid() -> bool:
	return validation_error().is_empty()


func row_count() -> int:
	return defaults.size()
