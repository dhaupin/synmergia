## test_account_settings_record.gd - the account defaults are ONE record.
##
## `player_config.gd` held `const DEFAULT_ACCOUNT_SETTINGS: Dictionary` with
## fifty-three literal rows: general, graphics, audio, gameplay, privacy and
## chat values plus a nested `channel_toggles` dict. Those values are content --
## a designer must retune a default without editing a service -- so they moved
## to `data/balance/account_settings_defaults.tres`, shape-checked by
## `core/schemas/account_settings_data.gd`, with PlayerConfig as the one reader.
##
## Receipts:
##   1. the authored record loads, validates, and equals the OLD literal ROW FOR
##      ROW -- every key, every value, and every value's TYPE (a float that came
##      back an int would pass a loose == and break a slider);
##   2. install(null) and a malformed record are REFUSED, and a refused install
##      leaves the previous record readable;
##   3. PlayerConfig seeds live account settings from the RECORD: mutate the
##      record, reset, and the changed row shows up -- proving the literal is
##      gone rather than merely living somewhere else.
##
##   sh ./scripts/godot_test_runner.sh test_account_settings_record -j 1
##
## Exit 0 = every check holds.
extends SceneTree

const AccountSettingsData = preload("res://core/schemas/account_settings_data.gd")
const RECORD_PATH: String = "res://data/balance/account_settings_defaults.tres"

## THE RECEIPT. The literal this record replaced, copied verbatim so the test
## can prove nothing was lost or retyped in the move. This is history, not a
## live catalog: nothing under `game/` reads it.
const OLD_LITERAL := {
	"show_tutorial_tooltips": true,
	"showtutorial": true,
	"auto_accept_party_invites": false,
	"auto_accept_guild_invites": false,
	"friend_on_whisper": false,
	"glider_deployment": "auto",
	"graphics_quality": 2,
	"vsync_enabled": true,
	"max_fps": 60,
	"show_fps_counter": false,
	"particle_effects": true,
	"show_other_players": true,
	"player_nameplates": true,
	"show_damage_numbers": true,
	"show_health_bars": true,
	"ui_scale": 1.0,
	"ambient_occlusion": true,
	"shadow_quality": 2,
	"master_volume": 1.0,
	"music_volume": 0.8,
	"sfx_volume": 1.0,
	"voice_volume": 1.0,
	"ambient_volume": 0.7,
	"ui_sounds": true,
	"enable_music": true,
	"enable_voice_chat": false,
	"auto_loot": false,
	"auto_attack": false,
	"show_minimap": true,
	"camera_distance": 10.0,
	"camera_rotation_speed": 1.0,
	"camera_smoothing": true,
	"camera_fov": 90,
	"camera_mode": 0,
	"invert_y_axis": false,
	"invert_x_axis": false,
	"enable_subtitles": true,
	"language": "en",
	"show_online_status": true,
	"allow_friend_requests": true,
	"allow_guild_invites": true,
	"receive_whispers": true,
	"receive_party_invites": true,
	"show_location_to_friends": true,
	"block_trade_requests": false,
	"profile_visibility": 0,
	"chat_font_size": 14,
	"chat_opacity": 0.9,
	"chat_timestamps": true,
	"chat_sounds": true,
	"show_chat_filters": true,
	"profanity_filter": true,
	"channel_toggles": {
		"global": true,
		"zone": true,
		"party": true,
		"guild": true,
		"whisper": true,
		"trade": true,
		"system": true,
	},
}

## The four Graphics-tab rows the shape did not carry until 2026-12-04. The
## panel authored them (resolution / window mode / bloom / anti-aliasing) and
## `set_account_setting` accepted them, but `AccountSettingsData.KEYS` rejected
## the key and no validator could see it. Kept SEPARATE from OLD_LITERAL so the
## historical receipt above stays verbatim -- the move of the original 53 rows
## is still proved row for row.
const ADDED_ROWS := {
	# Graphics (2026-12-04, the presets round).
	"resolution": 0,
	"window_mode": 0,
	"bloom_effects": true,
	# T096: MSAA off by default (the web Compatibility cost); the Graphics tab
	# still offers 2x/4x/8x through the aa_modes rows.
	"antialiasing": 0,
	# Accessibility: every row below existed as a panel control with no shape
	# entry, so a write could never be validated.
	"ui_text_scale": 1.0,
	"colorblind_mode": false,
	"colorblind_type": 0,
	"high_contrast": false,
	"reduce_motion": false,
	"screen_reader": true,
	"flash_effects": true,
	"damage_number_scale": true,
	"screen_shake": true,
	"touch_controls": true,
	"mouse_sensitivity": 1.0,
	"mute_on_focus_loss": false,
	# Social notification toggles (one per toast-producing event).
	"notify_friend_online": true,
	"notify_guild_online": true,
	"notify_party_invite": true,
	"notify_trade_request": true,
	"notify_quest_complete": true,
	"notify_achievement": true,
	# Keybinds: the authored defaults are KeybindLaw's, so the record is not a
	# second source for which key a row starts on.
	"key_move_forward": 87,
	"key_move_backward": 83,
	"key_move_left": 65,
	"key_move_right": 68,
	"key_jump": 32,
	"key_dodge": 81,
	"key_attack": 90,
	"key_interact": 69,
	"key_ability_1": 49,
	"key_ability_2": 50,
	"key_ability_3": 51,
	"key_ability_4": 52,
	"key_ability_5": 53,
	"key_ability_6": 54,
	"key_ultimate": 82,
	"key_inventory": 73,
	"key_character": 67,
	"key_skills": 75,
	"key_quest_log": 74,
	"key_map": 77,
	"key_social": 70,
	"key_settings": 79,
}

## Rows whose TYPE moved after the move, with the reason and the authored value.
## `chat_timestamps` was a bool in the literal, but the panel offers Off / 12h /
## 24h, so the setting is an INDEX; the shape and the record moved to int
## together. Kept explicit so a future retype has to be named here too.
const RETYPED_ROWS := {
	"chat_timestamps": [TYPE_BOOL, TYPE_INT, 2],
}

var _pass: int = 0
var _fail: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _check(cond: bool, label: String) -> void:
	if cond:
		_pass += 1
		print("PASS  ", label)
	else:
		_fail += 1
		printerr("FAIL  ", label)


func _run() -> void:
	await process_frame
	# The full expected set: the historical literal plus the four rows the shape
	# gained. Every count and every comparison in this test runs against it.
	var expected: Dictionary = OLD_LITERAL.duplicate(true)
	expected.merge(ADDED_ROWS, true)
	# The one retyped row compares against its authored value, not the
	# historical bool (see RETYPED_ROWS).
	expected["chat_timestamps"] = RETYPED_ROWS["chat_timestamps"][2]

	# --- 1. the record loads, validates and installs ----------------------
	var record = load(RECORD_PATH)
	_check(record is AccountSettingsData, "account defaults record loads")
	if not (record is AccountSettingsData):
		_finish()
		return
	_check(record.is_valid(), "record passes the shape gate (%s)" % record.validation_error())
	_check(record.id == AccountSettingsData.DATA_ID, "record id is %s" % AccountSettingsData.DATA_ID)
	_check(AccountSettingsData.install(record), "the record installs into the static cache")
	_check(record.row_count() == expected.size(), "the record authors %d rows" % record.row_count())
	_check(AccountSettingsData.KEYS.size() == expected.size(),
		"the shape declares %d keys" % AccountSettingsData.KEYS.size())

	# --- 2. ROW FOR ROW against the literal it replaced -------------------
	var missing: Array = []
	var changed: Array = []
	var retyped: Array = []
	for key in expected.keys():
		if not record.defaults.has(key):
			missing.append(key)
			continue
		var want = expected[key]
		var got = record.defaults[key]
		if typeof(want) != typeof(got):
			retyped.append("%s: %s -> %s" % [key, type_string(typeof(want)), type_string(typeof(got))])
			continue
		if want != got:
			changed.append("%s: %s -> %s" % [key, str(want), str(got)])
	_check(missing.is_empty(), "no row was dropped in the move (%s)" % str(missing))
	_check(retyped.is_empty(), "no row changed TYPE in the move (%s)" % str(retyped))
	_check(changed.is_empty(), "no row changed VALUE in the move (%s)" % str(changed))
	var extra: Array = []
	for key in record.defaults.keys():
		if not expected.has(key):
			extra.append(key)
	_check(extra.is_empty(), "the record adds no row the literal did not have (%s)" % str(extra))

	# The nested dict, both directions: seven channels, all bool.
	var toggles = record.defaults.get("channel_toggles", null)
	_check(typeof(record.defaults.get("chat_timestamps")) == RETYPED_ROWS["chat_timestamps"][1]
		and int(record.defaults.get("chat_timestamps")) == int(RETYPED_ROWS["chat_timestamps"][2]),
		"chat_timestamps is the authored index %d (see RETYPED_ROWS)" % int(RETYPED_ROWS["chat_timestamps"][2]))
	_check(toggles is Dictionary, "channel_toggles is a dictionary")
	if toggles is Dictionary:
		var bools := true
		for name in toggles.keys():
			if typeof(toggles[name]) != TYPE_BOOL:
				bools = false
		_check(toggles.size() == AccountSettingsData.CHANNEL_TOGGLES.size(),
			"channel_toggles authors %d channels" % toggles.size())
		_check(bools, "every channel toggle is a bool")

	# A reader gets a COPY: mutating it must not edit the record.
	var copy := AccountSettingsData.defaults_copy()
	_check(copy.size() == record.row_count(), "defaults_copy() returns every row")
	copy["camera_fov"] = 1
	_check(int(AccountSettingsData.get_default("camera_fov")) == 90,
		"mutating the copy leaves the record's camera_fov at 90")

	# --- 3. refusals, by name, leaving the good record in force ----------
	var empty = load(RECORD_PATH).duplicate(true)
	empty.defaults = {}
	_check(not empty.is_valid(), "an empty default set is invalid")
	_check(empty.validation_error().find("no default rows") != -1,
		"the refusal names the empty set (%s)" % empty.validation_error())
	_check(not AccountSettingsData.install(empty), "install() refuses an empty default set")
	_check(AccountSettingsData.get_default("ui_scale") != null,
		"a refused install leaves the previous record readable")

	var unknown_key = load(RECORD_PATH).duplicate(true)
	unknown_key.defaults["quiet_hours"] = true
	_check(not unknown_key.is_valid(), "an unknown key is invalid")
	_check(unknown_key.validation_error().find("quiet_hours") != -1,
		"the refusal names the unknown key (%s)" % unknown_key.validation_error())
	_check(not AccountSettingsData.install(unknown_key), "install() refuses an unknown key")

	var wrong_type = load(RECORD_PATH).duplicate(true)
	wrong_type.defaults["auto_loot"] = "yes"
	_check(not wrong_type.is_valid(), "a value of the wrong type is invalid")
	_check(wrong_type.validation_error().find("auto_loot") != -1,
		"the refusal names the retyped key and both types (%s)" % wrong_type.validation_error())
	_check(wrong_type.validation_error().find("bool") != -1, "the refusal names the expected type")

	var missing_key = load(RECORD_PATH).duplicate(true)
	missing_key.defaults.erase("chat_opacity")
	_check(not missing_key.is_valid(), "a missing key is invalid")
	_check(missing_key.validation_error().find("chat_opacity") != -1,
		"the refusal names the missing key (%s)" % missing_key.validation_error())

	var bad_channel = load(RECORD_PATH).duplicate(true)
	bad_channel.defaults["channel_toggles"]["global"] = 1
	_check(not bad_channel.is_valid(), "a non-bool channel toggle is invalid")
	_check(bad_channel.validation_error().find("global") != -1,
		"the refusal names the bad channel (%s)" % bad_channel.validation_error())

	var extra_channel = load(RECORD_PATH).duplicate(true)
	extra_channel.defaults["channel_toggles"]["local"] = true
	_check(not extra_channel.is_valid(), "an unknown channel is invalid")
	_check(extra_channel.validation_error().find("local") != -1,
		"the refusal names the unknown channel (%s)" % extra_channel.validation_error())

	_check(not AccountSettingsData.install(null), "install(null) is refused")
	_check(AccountSettingsData.get_default("auto_loot") != null,
		"install(null) leaves the previous record readable")

	# --- 4. PlayerConfig reads the RECORD --------------------------------
	var pc = root.get_node_or_null("PlayerConfig")
	_check(pc != null, "PlayerConfig autoload present")
	if pc == null:
		_finish()
		return
	_check(pc.get_account_setting("auto_loot") == false, "a fresh account's auto_loot comes from the record")
	_check(pc.get_account_setting("camera_fov") == 90, "a fresh account's camera_fov comes from the record")
	_check(pc.get_account_setting("language") == "en", "a fresh account's language comes from the record")
	_check(pc._account_settings.size() == expected.size(),
		"the seeded account carries %d rows" % pc._account_settings.size())

	# The literal is GONE from the service, not merely shadowed by the record.
	var src := FileAccess.get_file_as_string("res://core/services/player_config.gd")
	_check(src.find("DEFAULT_ACCOUNT_SETTINGS") == -1,
		"player_config.gd no longer declares an account-defaults literal")
	_check(src.find("AccountSettingsData.defaults_copy()") != -1,
		"player_config.gd reads the record through defaults_copy()")

	# Mutate the record, reset, and watch the changed row arrive.
	var tuned = load(RECORD_PATH).duplicate(true)
	tuned.defaults["camera_fov"] = 105
	_check(AccountSettingsData.install(tuned), "a TUNED record installs")
	pc.reset_account_settings()
	_check(int(pc.get_account_setting("camera_fov")) == 105,
		"PlayerConfig re-seeds from the record (a retuned row reaches the live settings)")

	# Restore the shipped record so nothing downstream sees the tuned one.
	_check(AccountSettingsData.install(load(RECORD_PATH)), "the shipped record reinstalls")
	pc.reset_account_settings()
	_check(int(pc.get_account_setting("camera_fov")) == 90, "the shipped camera_fov is back at 90")

	_finish()


func _finish() -> void:
	print("AccountSettingsRecord: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
