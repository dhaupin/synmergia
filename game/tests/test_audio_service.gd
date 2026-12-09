extends SceneTree

## AudioService smoke test: the generated WAVs load, the round-robin
## pools cycle, unknown names are rejected loudly, repeated plays never
## crash the pool, and the weather hookup obeys the audio_layers()
## contract (loops start/stop with gains, accents arm with storms,
## clear weather silences everything). Headless Godot has no audio
## device -- the API is exercised structurally (no assertion on actual
## sound output); the AudioServer BUS state IS observable headless (the
## bus layout exists without a device), which is what the account-settings
## legs below assert on, alongside the players those settings move. Run:
##   godot --headless --path . --script res://tests/test_audio_service.gd

var _audio = null


func _initialize() -> void:
	_audio = root.get_node_or_null("AudioService")
	if _audio == null:
		push_error("FAIL: AudioService autoload missing")
		quit(1)
		return
	# Script-mode guard: the autoload's _ready may not have fired yet.
	if _audio.has_method("ensure_initialized"):
		_audio.ensure_initialized()

	var ok := true
	ok = _test_streams_loaded() and ok
	ok = _test_pool_ready() and ok
	ok = _test_unknown_rejected() and ok
	ok = _test_play_all() and ok
	ok = _test_weather_clear_is_silent() and ok
	ok = _test_weather_storm_layers() and ok
	ok = _test_weather_gains_bounded() and ok
	ok = _test_birds_loaded() and ok
	ok = _test_birds_band_contract() and ok
	ok = _test_birds_armed_law() and ok
	ok = _test_bird_fire_law() and ok
	ok = _test_positional_and_music() and ok
	ok = _test_audio_settings_boot_apply() and ok
	ok = _test_audio_settings_live() and ok
	ok = _test_ui_sounds_gate() and ok
	ok = _test_music_gate() and ok

	print("--- AUDIO SERVICE: ok=%s ---" % str(ok))
	quit(0 if ok else 1)


func _test_streams_loaded() -> bool:
	if _audio._streams.size() != _audio.SOUNDS.size():
		push_error("FAIL: %d of %d sounds loaded" % [_audio._streams.size(), _audio.SOUNDS.size()])
		return false
	for key in ["ancient_door_open", "mystery_solved", "ui_click"]:
		if not _audio._streams.has(key):
			push_error("FAIL: missing stream %s" % key)
			return false
	print("[OK] %d generated WAVs loaded" % _audio._streams.size())
	return true


func _test_pool_ready() -> bool:
	if _audio._pool.size() != _audio.POOL_SIZE:
		push_error("FAIL: pool size %d != %d" % [_audio._pool.size(), _audio.POOL_SIZE])
		return false
	for p in _audio._pool:
		if p == null or not is_instance_valid(p):
			push_error("FAIL: invalid pool player")
			return false
	print("[OK] player pool of %d ready" % _audio._pool.size())
	return true


func _test_unknown_rejected() -> bool:
	# Unknown names must not crash or play -- just warn.
	_audio.play("not_a_real_sound", 0.0)
	_audio.play_ui("nope", -6.0)
	print("[OK] unknown sound names rejected without error")
	return true


func _test_play_all() -> bool:
	# Every sound plays; round-robin walks the whole pool; overlap is
	# safe (multiple plays in a row).
	var before: int = _audio._next
	var plays: int = 0
	for key in _audio.SOUNDS.keys():
		_audio.play(str(key), 0.0)
		_audio.play_world(str(key), -3.0)
		_audio.play_ui(str(key) if key == "ui_click" else "ui_click", -6.0)
		plays += 3
	var expected: int = (before + plays) % _audio._pool.size()
	if _audio._next != expected:
		push_error("FAIL: round-robin at %d, expected %d (%d + %d plays mod %d)" % [
			_audio._next, expected, before, plays, _audio._pool.size()])
		return false
	print("[OK] all sounds play across the pool; round-robin advances %d -> %d" % [before, _audio._next])
	return true


func _test_positional_and_music() -> bool:
	# Positional pool exists and accepts both one-shot and accent names.
	if _audio._positional_pool.size() != _audio.POSITIONAL_POOL_SIZE:
		push_error("FAIL: positional pool size %d" % _audio._positional_pool.size())
		return false
	for p in _audio._positional_pool:
		if p == null or not is_instance_valid(p):
			push_error("FAIL: invalid positional pool player")
			return false
	_audio.play_at("ancient_door_open", Vector3.ZERO, 0.0)
	_audio.play_at("thunder", Vector3(10, 0, 10), -4.0)
	_audio.play_at("not_a_real_sound", Vector3.ZERO)  # warns, no-op
	# Music contract: missing track warns; stop_music is idempotent.
	_audio.play_music("no_such_track")
	_audio.stop_music()
	print("[OK] positional pool of %d ready; play_at + music contract exercised" % _audio._positional_pool.size())
	return true


## The three committed bird one-shots load into the bird registry.
## Birds are one-shots, not loops: the chorus law fires them
## stochastically, so each variant is shareable across the pool.
func _test_birds_loaded() -> bool:
	if _audio._bird_streams.size() != _audio.BIRDS.size():
		push_error("FAIL: %d of %d bird variants loaded" % [_audio._bird_streams.size(), _audio.BIRDS.size()])
		return false
	for key in ["birds_1", "birds_2", "birds_3"]:
		if not _audio._bird_streams.has(key):
			push_error("FAIL: missing bird variant %s" % key)
			return false
	print("[OK] %d bird chirp variants loaded" % _audio._bird_streams.size())
	return true


## The chorus obeys the sky contract across every weather state:
## birds_enabled true exactly when the sky is clear or cloudy. Rain,
## storm, and aurora mute the chorus -- the heard sky and the seen
## sky stand or fall together.
func _test_birds_band_contract() -> bool:
	var WeatherScript = load("res://core/frame/srv/weather.gd")
	for state in WeatherScript.STATES:
		var name: String = str(state.get("name", "?"))
		var want: bool = name == "clear" or name == "cloudy"
		var got: bool = bool(WeatherScript.audio_layers(state).get("birds_enabled", true))
		if got != want:
			push_error("FAIL: state '%s' birds_enabled=%s, sky wants %s" % [name, str(got), str(want)])
			return false
	print("[OK] birds_enabled matches the sky in every weather state (clear/cloudy only)")
	return true


## Arming law: clear sky arms the chorus and stores the density;
## rain and storm mute it. Density zero never arms, whatever the sky
## says.
func _test_birds_armed_law() -> bool:
	var WeatherScript = load("res://core/frame/srv/weather.gd")
	# Clear: armed with the contracted density.
	var clear_layers: Dictionary = WeatherScript.audio_layers(WeatherScript.STATES[0])
	_audio.apply_weather(clear_layers)
	if not _audio._birds_armed:
		push_error("FAIL: clear sky did not arm the chorus")
		return false
	if _audio._chorus_density != float(clear_layers.get("chorus_density", -1)):
		push_error("FAIL: chorus_density not carried through")
		return false
	if _audio._accents_armed:
		push_error("FAIL: clear sky accidentally armed storm accents")
		return false
	# Rain keeps the accent timer (whistlers) but mutes the birds.
	_audio.apply_weather(WeatherScript.audio_layers(WeatherScript.STATES[2]))
	if _audio._birds_armed:
		push_error("FAIL: rain armed the chorus")
		return false
	# Density zero mutes even a singing sky.
	var silent_layers: Dictionary = WeatherScript.audio_layers(WeatherScript.STATES[0]).duplicate()
	silent_layers["chorus_density"] = 0.0
	_audio.apply_weather(silent_layers)
	if _audio._birds_armed:
		push_error("FAIL: density zero armed the chorus")
		return false
	print("[OK] chorus arming: clear arms, rain/storm mute, density zero mutes")
	return true


## Fire law: an armed chorus with an elapsed interval fires a chirp
## into the accent pool; a muted chorus never fires. And the interval
## shrinks as the chorus densifies.
func _test_bird_fire_law() -> bool:
	# Armed + long wait -> a chirp plays on a pool player.
	_audio._birds_armed = true
	_audio._chorus_density = 8.0
	_audio._ms_since_bird = _audio._bird_interval()
	var had_birds: int = 0
	var before: int = 0
	for p in _audio._accent_pool:
		if p.stream != null and str(p.stream.resource_path).contains("birds_"):
			before += 1
	_audio._on_accent_tick()
	for p in _audio._accent_pool:
		if p.stream != null and str(p.stream.resource_path).contains("birds_"):
			had_birds += 1
	if had_birds <= before:
		push_error("FAIL: armed chorus with elapsed interval fired no chirp")
		return false
	if _audio._ms_since_bird != 0.0:
		push_error("FAIL: chorus clock not reset after the fire")
		return false
	# Muted -> tick is a no-op.
	_audio._birds_armed = false
	var before_next: int = _audio._accent_next
	_audio._on_accent_tick()
	if _audio._accent_next != before_next:
		push_error("FAIL: muted chorus advanced the pool")
		return false
	# Interval law: denser chorus, faster calls.
	_audio._chorus_density = 2.0
	var slow: float = _audio._bird_interval()
	_audio._chorus_density = 14.0
	var fast: float = _audio._bird_interval()
	if not (slow > fast):
		push_error("FAIL: interval %f did not shrink with density (fast %f)" % [slow, fast])
		return false
	print("[OK] bird fire law: armed fires, muted no-ops, interval shrinks with density (%f -> %f)" % [slow, fast])
	return true


func _player_config():
	return root.get_node_or_null("PlayerConfig")


## The Audio tab writes these into PlayerConfig and, until this round, nothing
## read them. The BOOT leg: the values AudioService holds are the values the
## record/PlayerConfig holds -- not a hardcoded copy -- and the Master bus
## (the one strip the engine has) carries the master gain.
func _test_audio_settings_boot_apply() -> bool:
	var pc = _player_config()
	if pc == null:
		push_error("FAIL: PlayerConfig missing -- the audio settings have no source")
		return false
	if not _audio._settings_hooked:
		push_error("FAIL: AudioService never connected to PlayerConfig.setting_changed")
		return false
	# NO default argument: get_account_setting(key, default) returns the default
	# verbatim when the key is absent, so passing one would compare the test's
	# own value back to itself and prove nothing about the record.
	for key in ["master_volume", "music_volume", "sfx_volume", "ambient_volume"]:
		var want: float = float(pc.get_account_setting(key))
		var got: float = float(_audio.get("_" + key))
		if not is_equal_approx(got, want):
			push_error("FAIL: boot %s = %f, PlayerConfig says %f" % [key, got, want])
			return false
	if _audio._ui_sounds != bool(pc.get_account_setting("ui_sounds")):
		push_error("FAIL: boot ui_sounds did not follow PlayerConfig")
		return false
	if _audio._music_enabled != bool(pc.get_account_setting("enable_music")):
		push_error("FAIL: boot enable_music did not follow PlayerConfig")
		return false
	var master_index: int = AudioServer.get_bus_index("Master")
	if master_index < 0:
		print("[OK] audio settings boot from PlayerConfig (no Master bus in this run: master gain not observable)")
		return true
	var want_db: float = _audio._gain_db(_audio._master_volume)
	var got_db: float = AudioServer.get_bus_volume_db(master_index)
	if absf(got_db - want_db) > 0.01:
		push_error("FAIL: Master bus %f dB, master_volume kit wants %f dB" % [got_db, want_db])
		return false
	print("[OK] audio settings boot from PlayerConfig; Master bus at %.2f dB" % got_db)
	return true


## The LIVE leg: a slider emits setting_changed, so the value must follow in
## the same frame -- including on an already-playing ambience loop and the
## one-shot pool's next sound, not just on the next boot.
func _test_audio_settings_live() -> bool:
	var pc = _player_config()
	if pc == null:
		push_error("FAIL: PlayerConfig missing")
		return false
	var old_master: float = float(pc.get_account_setting("master_volume", 1.0))
	var old_sfx: float = float(pc.get_account_setting("sfx_volume", 1.0))
	var old_ambient: float = float(pc.get_account_setting("ambient_volume", 0.7))
	# Master follows the signal and lands on the bus.
	pc.set_account_setting("master_volume", 0.5, false)
	if not is_equal_approx(_audio._master_volume, 0.5):
		push_error("FAIL: live master_volume = %f, expected 0.5" % _audio._master_volume)
		return false
	var master_index: int = AudioServer.get_bus_index("Master")
	if master_index >= 0 and absf(AudioServer.get_bus_volume_db(master_index) - _audio._gain_db(0.5)) > 0.01:
		push_error("FAIL: live master did not reach the bus")
		return false
	# SFX follows to its OWN strip; the player keeps only the authored offset.
	pc.set_account_setting("sfx_volume", 0.5, false)
	var before: int = _audio._next
	_audio.play("hit_land", 0.0)
	var played: AudioStreamPlayer = _audio._pool[before]
	var sfx_index: int = AudioServer.get_bus_index("SFX")
	if sfx_index < 0:
		push_error("FAIL: no SFX bus -- the mix did not load")
		return false
	if absf(AudioServer.get_bus_volume_db(sfx_index) - _audio._gain_db(0.5)) > 0.01:
		push_error("FAIL: SFX bus %f dB, sfx_volume 0.5 wants %f" % [
			AudioServer.get_bus_volume_db(sfx_index), _audio._gain_db(0.5)])
		return false
	if played.bus != "SFX" or absf(played.volume_db) > 0.01:
		push_error("FAIL: one-shot on bus '%s' at %f dB, expected SFX at the authored 0 dB" % [
			played.bus, played.volume_db])
		return false
	# Ambient follows to an ALREADY-RUNNING loop (the live case that matters).
	# Ambience entries and exits now RIDE the authored fade (round 35), so this
	# leg pins a CUT: the level it judges is the layer gain on the same frame,
	# which is the law (the entry ramp itself is proven in test_audio_mixer).
	var WeatherScript = load("res://core/frame/srv/weather.gd")
	var storm: Dictionary = WeatherScript.audio_layers(WeatherScript.STATES[3])
	_audio.set_crossfade_sec(0.0)
	_audio.apply_weather(storm)
	pc.set_account_setting("ambient_volume", 0.25, false)
	if not _audio._loop_players.has("rain"):
		push_error("FAIL: storm rain loop missing, cannot judge ambient gain")
		return false
	var rain: AudioStreamPlayer = _audio._loop_players["rain"]
	# The loop carries the weather layer's gain; the Ambience bus carries the
	# account's ambient_volume, so the two are not multiplied twice.
	var want_rain: float = _audio._gain_db(float(storm["rain_loop"]))
	var amb_index: int = AudioServer.get_bus_index("Ambience")
	if amb_index < 0 or absf(AudioServer.get_bus_volume_db(amb_index) - _audio._gain_db(0.25)) > 0.01:
		push_error("FAIL: Ambience bus %f dB, ambient_volume 0.25 wants %f" % [
			AudioServer.get_bus_volume_db(amb_index) if amb_index >= 0 else -999.0, _audio._gain_db(0.25)])
		return false
	if rain.bus != "Ambience" or absf(rain.volume_db - want_rain) > 0.01:
		push_error("FAIL: rain loop '%s' %f dB, layer gain wants %f" % [rain.bus, rain.volume_db, want_rain])
		return false
	# Restore so the legs after this one judge the shipped values.
	pc.set_account_setting("master_volume", old_master, false)
	pc.set_account_setting("sfx_volume", old_sfx, false)
	pc.set_account_setting("ambient_volume", old_ambient, false)
	_audio.stop_ambience()
	_audio._apply_audio_mix()
	print("[OK] live settings: master -> bus, sfx -> next one-shot, ambient -> running loop")
	return true


## `ui_sounds` off silences the UI path specifically -- and only that path.
func _test_ui_sounds_gate() -> bool:
	var pc = _player_config()
	if pc == null:
		push_error("FAIL: PlayerConfig missing")
		return false
	var old: bool = bool(pc.get_account_setting("ui_sounds", true))
	pc.set_account_setting("ui_sounds", false, false)
	if _audio._ui_sounds:
		push_error("FAIL: ui_sounds false did not reach AudioService")
		return false
	var before: int = _audio._next
	_audio.play_ui("ui_click")
	if _audio._next != before:
		push_error("FAIL: ui_sounds false still played a UI sound")
		return false
	# The non-UI path is not the toggle's business.
	_audio.play("hit_land", 0.0)
	if _audio._next == before:
		push_error("FAIL: ui_sounds false silenced a general one-shot too")
		return false
	pc.set_account_setting("ui_sounds", old, false)
	print("[OK] ui_sounds gate: UI path silent when off, general one-shots unaffected")
	return true


## `enable_music` off refuses a track AND silences the Music bus; back on
## restores the gain. The strip is the observable (the track's own level stays
## on the player, which is what the mixer law put there).
func _test_music_gate() -> bool:
	var pc = _player_config()
	if pc == null:
		push_error("FAIL: PlayerConfig missing")
		return false
	var old_enable: bool = bool(pc.get_account_setting("enable_music", true))
	var old_volume: float = float(pc.get_account_setting("music_volume", 0.8))
	pc.set_account_setting("enable_music", false, false)
	if _audio._music_enabled:
		push_error("FAIL: enable_music false did not reach AudioService")
		return false
	var music_index: int = AudioServer.get_bus_index("Music")
	if music_index < 0 or absf(AudioServer.get_bus_volume_db(music_index) - _audio.SILENCE_DB) > 0.01:
		push_error("FAIL: Music bus %f dB with music disabled, expected silence floor %f" % [
			AudioServer.get_bus_volume_db(music_index) if music_index >= 0 else -999.0, _audio.SILENCE_DB])
		return false
	_audio.play_music("no_such_track")
	if _audio._music_path != "":
		push_error("FAIL: play_music ran while enable_music was false")
		return false
	pc.set_account_setting("enable_music", true, false)
	pc.set_account_setting("music_volume", 1.0, false)
	if absf(AudioServer.get_bus_volume_db(music_index) - _audio._gain_db(1.0)) > 0.01:
		push_error("FAIL: Music bus %f dB re-enabled, expected %f" % [
			AudioServer.get_bus_volume_db(music_index), _audio._gain_db(1.0)])
		return false
	pc.set_account_setting("music_volume", 0.0, false)
	if absf(AudioServer.get_bus_volume_db(music_index) - _audio.SILENCE_DB) > 0.01:
		push_error("FAIL: music_volume 0 is not the silence floor (%f dB)" % AudioServer.get_bus_volume_db(music_index))
		return false
	pc.set_account_setting("enable_music", old_enable, false)
	pc.set_account_setting("music_volume", old_volume, false)
	print("[OK] enable_music gate: disabled refuses + mutes, enabled restores level, volume 0 is silence")
	return true


## audio_layers() contract: clear weather = soft wind bed ONLY (wind
## 0.1 -> one quiet loop), no rain/aurora, accents unarmed.
func _test_weather_clear_is_silent() -> bool:
	var WeatherScript = load("res://core/frame/srv/weather.gd")
	var layers: Dictionary = WeatherScript.audio_layers(WeatherScript.STATES[0])
	_audio.apply_weather(layers)
	if _audio._loop_players.size() != 1 or not _audio._loop_players.has("wind"):
		push_error("FAIL: clear weather loops = %s, expected just soft wind" % str(_audio._loop_players.keys()))
		return false
	var got: Dictionary = _audio.current_layers()
	if got.get("wind_loop", -1.0) != layers["wind_loop"]:
		push_error("FAIL: current_layers() round-trip mismatch")
		return false
	if _audio._accents_armed:
		push_error("FAIL: clear weather armed accents")
		return false
	print("[OK] clear weather: soft wind bed only, layers round-trip, accents unarmed")
	return true


## audio_layers() contract: storm = wind+rain loops running, accents
## armed (timer alive).
func _test_weather_storm_layers() -> bool:
	var WeatherScript = load("res://core/frame/srv/weather.gd")
	var layers: Dictionary = WeatherScript.audio_layers(WeatherScript.STATES[3])
	_audio.apply_weather(layers)
	if not _audio._loop_players.has("wind") or not _audio._loop_players.has("rain"):
		push_error("FAIL: storm did not start wind+rain loops")
		return false
	for key in ["wind", "rain"]:
		var p: AudioStreamPlayer = _audio._loop_players[key]
		if not is_instance_valid(p):
			push_error("FAIL: storm loop '%s' invalid" % key)
			return false
	if not _audio._accents_armed:
		push_error("FAIL: storm did not arm the accents")
		return false
	print("[OK] storm weather: wind+rain loops live, accents armed")
	return true


## All weather states apply without error and gains stay in [0,1]
## (clamped before the dB conversion; volume_db finite).
func _test_weather_gains_bounded() -> bool:
	var WeatherScript = load("res://core/frame/srv/weather.gd")
	for state in WeatherScript.STATES:
		var layers: Dictionary = WeatherScript.audio_layers(state)
		_audio.apply_weather(layers)
		for loop_name in _audio._loop_players.keys():
			var p = _audio._loop_players[loop_name]
			if not is_instance_valid(p):
				push_error("FAIL: loop '%s' invalid for state %s" % [loop_name, state.get("name", "?")])
				return false
			if is_nan(p.volume_db) or is_inf(p.volume_db):
				push_error("FAIL: non-finite volume_db for '%s'" % loop_name)
				return false
		# Accents armed iff thunder or whistlers present.
		var want: bool = float(layers.get("thunder_chance", 0.0)) > 0.0 \
			or bool(layers.get("whistler_enabled", false))
		if _audio._accents_armed != want:
			push_error("FAIL: accents armed=%s, contract wants %s (state %s)" % [str(_audio._accents_armed), str(want), state.get("name", "?")])
			return false
	_audio.stop_ambience()
	if _audio._loop_players.size() != 0:
		push_error("FAIL: stop_ambience left loops running")
		return false
	print("[OK] all weather states apply; gains finite; accents track the contract")
	return true
