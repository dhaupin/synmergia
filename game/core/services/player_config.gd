## PlayerConfig - Per-account and per-character settings management
##
## Manages player-specific settings including:
## - UI preferences (keybinds, graphics, audio)
## - Privacy settings
## - Gameplay preferences
## - Account-wide and character-specific settings
##
## Settings are persisted via AdapterRegistry (player_settings store)
extends Node
const PersistenceStore = preload("res://adapters/persistence/persistence_store.gd")
## The authored account defaults record. One reader: `_account_defaults()`.
const AccountSettingsData = preload("res://core/schemas/account_settings_data.gd")

## Player setting categories
enum SettingCategory {
	GENERAL,
	GRAPHICS,
	AUDIO,
	CONTROLS,
	GAMEPLAY,
	PRIVACY,
	KEYBINDINGS
}

## DictStore key prefix for player settings
const _kv_prefix := "player:"

## The account defaults are AUTHORED, not written here:
## data/balance/account_settings_defaults.tres (schema
## core/schemas/account_settings_data.gd) owns all ninety-seven rows and the
## shape they must match. The rows that used to sit below this comment were a
## SECOND copy of that concept, and `_account_defaults()` is now the one
## reader. A missing or malformed record is a NAMED refusal (see that
## function); it is never a quietly re-seeded default set.

## Character-specific default settings
const DEFAULT_CHARACTER_SETTINGS: Dictionary = {
	"last_zone_id": "",
	"last_position": Vector3.ZERO,
	"ui_layout": {},
	"quick_slots": [],
	"favorite_items": [],
	"macro_setups": {}
}

# Active settings
var _account_settings: Dictionary = {}
## The record refusal is logged once, not on every settings read.
var _defaults_refusal_logged: bool = false
var _character_settings: Dictionary = {}
var _global_settings: Dictionary = {}

# Current identifiers (set when loading)
var _current_account_id: String = ""
var _current_character_id: String = ""

# Persistence store
var _store: PersistenceStore = null

signal setting_changed(category: SettingCategory, key: String, value: Variant)
signal settings_loaded()
signal settings_saved()

func _ready() -> void:
	GameLog.info("PlayerConfig: Ready")
	_init_defaults()
	load_global_settings()

func _get_registry() -> Node:
	if get_tree() == null:
		return null
	return get_tree().root.get_node_or_null("AdapterRegistry")

## The authored account defaults (data/balance/account_settings_defaults.tres),
## as a fresh copy. A missing or malformed record is refused BY NAME and the
## account starts with no tuned rows -- the old literal fallback is gone, so a
## data mistake cannot masquerade as a shipped default set.
func _account_defaults() -> Dictionary:
	var rows: Dictionary = AccountSettingsData.defaults_copy()
	if rows.is_empty() and not _defaults_refusal_logged:
		_defaults_refusal_logged = true
		GameLog.error("PlayerConfig: account defaults REFUSED -- no valid record at %s (author it; there is no literal catalog)" % AccountSettingsData.RECORD_PATH)
	return rows


func _init_defaults() -> void:
	_account_settings = _account_defaults()
	_character_settings = DEFAULT_CHARACTER_SETTINGS.duplicate(true)
	_global_settings = {}
	var reg := _get_registry()
	if reg == null:
		GameLog.warn("PlayerConfig: AdapterRegistry not found, using memory fallback")
		_store = _get_memory_fallback()
		return
	_store = reg.get_persistence("player_settings")
	if _store == null:
		GameLog.warn("PlayerConfig: player_settings store not registered, using memory fallback")
		_store = _get_memory_fallback()

## Load global settings (applies to all accounts on this device)
func load_global_settings() -> bool:
	_global_settings = _load_settings("global", _global_settings)
	return not _global_settings.is_empty()

## Save global settings
func save_global_settings() -> bool:
	return _save_settings("global", _global_settings)

## Load account settings
func load_account_settings(account_id: String) -> bool:
	_current_account_id = account_id
	_account_settings = _load_settings("account:%s" % account_id, _account_defaults())
	if not _account_settings.is_empty():
		settings_loaded.emit()
		GameLog.info("PlayerConfig: Account settings loaded")
		return true
	return false

## Save account settings
func save_account_settings() -> bool:
	if _current_account_id.is_empty():
		GameLog.warn("PlayerConfig: No account ID set, cannot save")
		return false
	var ok := _save_settings("account:%s" % _current_account_id, _account_settings)
	if ok:
		settings_saved.emit()
		GameLog.info("PlayerConfig: Account settings saved")
	return ok

## Load character-specific settings
func load_character_settings(character_id: String) -> bool:
	_current_character_id = character_id
	_character_settings = _load_settings("char:%s" % character_id, DEFAULT_CHARACTER_SETTINGS)
	if not _character_settings.is_empty():
		settings_loaded.emit()
		GameLog.info("PlayerConfig: Character settings loaded for %s" % character_id)
		return true
	return false

## Save character settings
func save_character_settings() -> bool:
	if _current_character_id.is_empty():
		GameLog.warn("PlayerConfig: No character ID set, cannot save")
		return false
	var ok := _save_settings("char:%s" % _current_character_id, _character_settings)
	if ok:
		settings_saved.emit()
		GameLog.info("PlayerConfig: Character settings saved")
	return ok

## Get account setting
func get_account_setting(key: String, default: Variant = null) -> Variant:
	if _account_settings.has(key):
		return _account_settings[key]
	return default if default != null else AccountSettingsData.get_default(key)

## Set account setting
func set_account_setting(key: String, value: Variant, save: bool = true) -> void:
	var old_value = _account_settings.get(key)
	_account_settings[key] = value

	# Variant compare: setting dropdowns store indices while some defaults
	# (e.g. "language": "en") are strings. String != int is a hard error in
	# GDScript, so guard the comparison by type instead of letting the
	# panel's first dropdown change crash.
	var changed := false
	if old_value != null and value != null:
		var old_is_num := old_value is float or old_value is int
		var new_is_num := value is float or value is int
		if old_is_num and new_is_num:
			changed = float(old_value) != float(value)
		elif typeof(old_value) == typeof(value):
			changed = old_value != value
		else:
			changed = true
	else:
		changed = old_value != value

	if changed:
		setting_changed.emit(SettingCategory.GENERAL, key, value)

	if save:
		save_account_settings()

## Get character setting
func get_character_setting(key: String, default: Variant = null) -> Variant:
	if _character_settings.has(key):
		return _character_settings[key]
	return default if default != null else DEFAULT_CHARACTER_SETTINGS.get(key)

## Set character setting
func set_character_setting(key: String, value: Variant, save: bool = true) -> void:
	var old_value = _character_settings.get(key)
	_character_settings[key] = value

	if old_value != value:
		setting_changed.emit(SettingCategory.GENERAL, key, value)

	if save:
		save_character_settings()

## Get global setting
func get_global_setting(key: String, default: Variant = null) -> Variant:
	return _global_settings.get(key, default)

## Set global setting
func set_global_setting(key: String, value: Variant, save: bool = true) -> void:
	_global_settings[key] = value
	if save:
		save_global_settings()

## Reset account settings to defaults
func reset_account_settings() -> void:
	_account_settings = _account_defaults()
	save_account_settings()
	setting_changed.emit(SettingCategory.GENERAL, "reset", true)

## Reset character settings to defaults
func reset_character_settings() -> void:
	_character_settings = DEFAULT_CHARACTER_SETTINGS.duplicate(true)
	save_character_settings()
	setting_changed.emit(SettingCategory.GENERAL, "reset", true)

## Export settings for UI
func export_all_settings() -> Dictionary:
	return {
		"account": _account_settings.duplicate(true),
		"character": _character_settings.duplicate(true),
		"global": _global_settings.duplicate(true)
	}

## Import settings from dictionary
func import_settings(data: Dictionary) -> void:
	if data.has("account"):
		for key in data["account"]:
			set_account_setting(key, data["account"][key], false)
		save_account_settings()

	if data.has("character"):
		for key in data["character"]:
			set_character_setting(key, data["character"][key], false)
		save_character_settings()

	settings_loaded.emit()

## Get setting metadata (for UI generation)
func get_setting_metadata(key: String) -> Dictionary:
	var metadata: Dictionary = {
		"type": typeof(_account_settings.get(key, null)),
		"category": _get_setting_category(key)
	}

	# Add type-specific metadata
	match key:
		"graphics_quality":
			metadata["options"] = ["Low", "Medium", "High", "Ultra"]
			metadata["type"] = TYPE_INT
		"ui_scale":
			# The panel's band (0.9..1.4), not a second, wider one: a caller that
			# built a control from this metadata used to offer a scale the panel
			# would clamp away.
			metadata["min"] = 0.9
			metadata["max"] = 1.4
			metadata["step"] = 0.05
		"master_volume", "music_volume", "sfx_volume", "voice_volume", "ambient_volume":
			metadata["min"] = 0.0
			metadata["max"] = 1.0
			metadata["step"] = 0.05
		"max_fps":
			metadata["min"] = 30
			metadata["max"] = 240
			metadata["step"] = 30
		"camera_distance":
			metadata["min"] = 5.0
			metadata["max"] = 30.0
			metadata["step"] = 1.0
		"chat_font_size":
			metadata["min"] = 10
			metadata["max"] = 24
			metadata["step"] = 1
		"chat_opacity":
			metadata["min"] = 0.3
			metadata["max"] = 1.0
			metadata["step"] = 0.1

	return metadata

func _get_setting_category(key: String) -> SettingCategory:
	if key in ["show_tutorial_tooltips", "showtutorial", "auto_accept_party_invites",
			"auto_accept_guild_invites", "friend_on_whisper"]:
		return SettingCategory.GENERAL
	elif key in ["graphics_quality", "vsync_enabled", "max_fps", "show_fps_counter",
			"particle_effects", "show_other_players", "player_nameplates", "show_damage_numbers",
			"show_health_bars", "ui_scale", "ambient_occlusion", "shadow_quality",
			"resolution", "window_mode", "bloom_effects", "antialiasing"]:
		return SettingCategory.GRAPHICS
	elif key in ["master_volume", "music_volume", "sfx_volume", "voice_volume",
			"ambient_volume", "ui_sounds", "enable_music", "enable_voice_chat",
			"mute_on_focus_loss"]:
		return SettingCategory.AUDIO
	elif key in ["auto_loot", "auto_attack", "show_minimap", "camera_distance",
			"camera_rotation_speed", "camera_smoothing", "invert_y_axis", "invert_x_axis",
			"enable_subtitles", "language", "mouse_sensitivity", "ui_text_scale",
			"colorblind_mode", "colorblind_type", "high_contrast", "reduce_motion",
			"screen_reader", "flash_effects", "damage_number_scale", "screen_shake",
			"touch_controls"]:
		return SettingCategory.GAMEPLAY
	elif key.begins_with("key_"):
		return SettingCategory.KEYBINDINGS
	elif key.begins_with("notify_"):
		return SettingCategory.GENERAL
	elif key in ["show_online_status", "allow_friend_requests", "allow_guild_invites",
			"receive_whispers", "receive_party_invites", "show_location_to_friends",
			"block_trade_requests", "profile_visibility"]:
		return SettingCategory.PRIVACY
	return SettingCategory.GENERAL

func _load_settings(scope: String, defaults: Dictionary) -> Dictionary:
	if _store == null:
		return defaults.duplicate(true)
	var key := _kv_prefix + scope
	var rows = _store.query("SELECT value FROM kv WHERE key = $1", [key])
	if rows.is_empty():
		return defaults.duplicate(true)
	var raw = rows[0].get("value", "")
	if raw == "":
		return defaults.duplicate(true)
	var parsed = JSON.parse_string(raw)
	if parsed is Dictionary:
		var merged: Dictionary = defaults.duplicate(true)
		for k in parsed.keys():
			merged[k] = parsed[k]
		return merged
	return defaults.duplicate(true)

func _save_settings(scope: String, source: Dictionary) -> bool:
	if _store == null:
		return false
	var key := _kv_prefix + scope
	var json = JSON.stringify(source)
	_store.execute("DELETE FROM kv WHERE key = $1", [key])
	_store.execute("INSERT INTO kv (key, value) VALUES ($1, $2)", [key, json])
	return true

func _get_memory_fallback() -> PersistenceStore:
	const MemoryPersistenceStore = preload("res://adapters/persistence/memory_persistence_store.gd")
	var store = MemoryPersistenceStore.new()
	store.open({})
	# Ensure kv table exists
	store.execute("CREATE TABLE IF NOT EXISTS kv (key TEXT PRIMARY KEY, value TEXT)", [])
	return store
