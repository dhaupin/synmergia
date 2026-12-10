## test_audio_mixer -- a category volume is a mixer strip, and the world has music.
##
## The story this file replaces: the Audio tab's sliders wrote PlayerConfig and
## `AudioService` read them, but there was no bus layout -- so a "music volume"
## was a per-player dB sum, an ambience layer and the account volume were
## multiplied on one player, and `play_music` had one cue directory that did not
## exist. The account had three volumes and the game had no music at all.
##
## The law now:
##   * `game/default_bus_layout.tres` declares Master with Music, Ambience, SFX
##     and UI beneath it; every player is assigned the bus of its category once
##     (pools at creation, loops at start, music at play);
##   * a category the mix does not know is a NAMED refusal at play time, never a
##     silent drop onto Master;
##   * the gain lives on the strip, the authored offset stays on the player, so
##     a slider moves one place and nothing is multiplied twice;
##   * `ZoneData.music` is the world's cue, applied on the ONE door both entry
##     paths use, and a zone with no cue is a named silence.
##
## What this gate HOLDS:
##   1 BUSES    Master + the four category strips exist and every child sends to
##              Master (the layout loaded, not just the file being present);
##   2 RECORD   a volume written to the one settings record moves that strip,
##              and re-applying (the boot path) re-derives it from the record;
##   3 ROUTE    every authored cue resolves to a known category, ui_click is a UI
##              cue and hit_land a world cue, and an unknown category refuses by
##              name without playing anything;
##   4 CUE      both generated music files decode to their authored length, and
##              playing one sets the Music strip and the loop flag;
##   5 ZONE     entering a zone applies its cue through the announcement door,
##              a dungeon cue replaces it, and a zone that authors none is named
##              silence;
##   6 DOOR     the settings panel's audio controls are the record's keys and
##              moving the music slider moves the Music strip;
##   7 LOOP     every loop ends at its DECODED frame count (the cues import
##              QOA-compressed, so `data.size() / 2` put an 11.88 s track's
##              loop point at 2.4 s), and a stop NAMES the silence it leaves.
##   8 FADE     an ambience bed fades IN and OUT over the authored length (a
##              leaving bed drops out of the layer state at once but stays
##              audible until its ramp ends), a music stop fades instead of
##              cutting while `current_music()` names the silence from frame
##              one, and a player's mute toggle is silence NOW.
##
## Nothing here was listened to: every leg is a bus index, a dB, a frame count,
## a stream flag or a persisted number. Run:
##   sh ./scripts/godot_test_runner.sh test_audio_mixer -j 1
extends SceneTree

const HUD_SCENE_PATH := "res://ui/hud/hud_layer.tscn"
const MUSIC_DIR := "res://audio/music"
const CATEGORIES := ["music", "ambience", "sfx", "ui"]

var _passes: int = 0
var _fails: Array = []

var _audio: Node = null
var _pc: Node = null


func _init() -> void:
	_run()


func _check(label: String, ok: bool, detail: String = "") -> void:
	if ok:
		_passes += 1
		print("PASS: %s -- %s" % [label, detail])
	else:
		_fails.append(label)
		print("FAIL: %s -- %s" % [label, detail])


func _run() -> void:
	await process_frame
	await process_frame
	_audio = root.get_node_or_null("AudioService")
	_pc = root.get_node_or_null("PlayerConfig")
	if _audio == null or _pc == null:
		_check("the audio service and its settings record are up", false,
			"audio=%s player_config=%s" % [str(_audio), str(_pc)])
		_finish()
		return
	_buses()
	_record()
	_routes()
	_cues()
	_zone_music()
	_loop_truth()
	await _crossfade()
	await _ambience_fade()
	await _stop_fade()
	await _settings_door()
	_finish()


# --- 1. the mix exists ------------------------------------------------------

func _buses() -> void:
	var names: Array = []
	for i in AudioServer.bus_count:
		names.append(AudioServer.get_bus_name(i))
	_check("the mix has Master and a strip per category", names.size() >= 5
		and "Master" in names and "Music" in names and "Ambience" in names
		and "SFX" in names and "UI" in names, "buses=%s" % str(names))
	for category in CATEGORIES:
		var bus: String = str(_audio.BUS_BY_CATEGORY[category])
		var index: int = AudioServer.get_bus_index(bus)
		_check("%s is its own strip, sending to Master" % bus, index > 0
			and AudioServer.get_bus_send(index) == "Master",
			"index=%d send='%s'" % [index, AudioServer.get_bus_send(index) if index >= 0 else ""])


# --- 2. the record is the one source ---------------------------------------

func _record() -> void:
	var music_index: int = AudioServer.get_bus_index("Music")
	var old: float = float(_pc.get_account_setting("music_volume", 0.8))
	_pc.set_account_setting("music_volume", 0.4, false)
	_check("the strip follows the setting", music_index >= 0
		and absf(AudioServer.get_bus_volume_db(music_index) - _audio._gain_db(0.4)) <= 0.01,
		"Music=%.2f dB, 0.4 wants %.2f" % [
			AudioServer.get_bus_volume_db(music_index) if music_index >= 0 else -999.0,
			_audio._gain_db(0.4)])
	# The boot path re-reads the record; if the two disagreed the saved value
	# would be honoured on the slider and ignored on the next launch.
	AudioServer.set_bus_volume_db(music_index, 0.0)
	_audio.refresh_audio_settings()
	_check("a refresh re-derives the strip from the record (the boot path)",
		absf(AudioServer.get_bus_volume_db(music_index) - _audio._gain_db(0.4)) <= 0.01,
		"record=%.2f Music=%.2f dB" % [float(_pc.get_account_setting("music_volume", -1.0)),
			AudioServer.get_bus_volume_db(music_index)])
	_pc.set_account_setting("music_volume", old, false)


# --- 3. every cue has a category, and a bad one is refused -----------------

func _routes() -> void:
	var unknown: Array = []
	for key in _audio.SOUNDS.keys():
		if not _audio.SOUND_CATEGORY.has(key):
			unknown.append(key)
	_check("every one-shot cue authors a category", unknown.is_empty(), "unknown=%s" % str(unknown))
	_check("ui_click is a UI cue and hit_land is a world cue",
		_audio._category_for("ui_click") == "ui" and _audio._category_for("hit_land") == "sfx",
		"ui_click=%s hit_land=%s" % [_audio._category_for("ui_click"), _audio._category_for("hit_land")])
	var before: int = _audio.recent_plays().size()
	_check("an unknown category refuses by name", _audio._category_for("hit_land", "muzak") == "",
		"known=%s" % str(_audio.BUS_BY_CATEGORY.keys()))
	_audio.play("hit_land", 0.0, "muzak")
	_check("a refused category plays nothing", _audio.recent_plays().size() == before,
		"plays before=%d after=%d" % [before, _audio.recent_plays().size()])


# --- 4. the cues decode -----------------------------------------------------

func _cues() -> void:
	for track in ["synmergia_theme", "vault_descent"]:
		var path: String = "%s/%s.wav" % [MUSIC_DIR, track]
		var stream = load(path)
		# DURATION, not `data.size()`: the wav importer's compression mode is a
		# per-machine import setting (QOA shrinks the payload and keeps the
		# length), so counting payload bytes would grade this machine's .import
		# file rather than the cue.
		var seconds: float = stream.get_length() if stream != null else 0.0
		_check("the %s cue decodes to more than ten seconds" % track, seconds > 10.0,
			"%.2f s (%s)" % [seconds, stream.get_class() if stream != null else "<unloaded>"])
	var music_index: int = AudioServer.get_bus_index("Music")
	_audio.play_music("vault_descent")
	var stream = _audio._music_player.stream
	_check("playing a cue puts the Music strip under it",
		_audio._music_player.bus == "Music" and music_index >= 0,
		"bus=%s strip=%s" % [_audio._music_player.bus, str(AudioServer.get_bus_name(music_index))])
	_check("the cue loops", stream is AudioStreamWAV
		and (stream as AudioStreamWAV).loop_mode == AudioStreamWAV.LOOP_FORWARD,
		"loop_mode=%d" % ((stream as AudioStreamWAV).loop_mode if stream is AudioStreamWAV else -1))


# --- 5. the world's music follows the zone ----------------------------------

func _zone_music() -> void:
	var ds = root.get_node_or_null("DataService")
	var zm = root.get_node_or_null("ZoneManager")
	var plains = ds.get_zone("zone_starter_plains") if ds != null else null
	var vault = ds.get_zone("zone_dungeon_sunken_vault") if ds != null else null
	var empty = ds.get_zone("zone_nexus_central") if ds != null else null
	_check("the meadow authors a cue and the vault another",
		plains != null and str(plains.music) == "synmergia_theme"
		and vault != null and str(vault.music) == "vault_descent",
		"plains='%s' vault='%s'" % [str(plains.music) if plains else "", str(vault.music) if vault else ""])
	_check("a zone with no cue is authored silent", empty != null and str(empty.music) == "",
		"nexus='%s'" % (str(empty.music) if empty else "<no zone>"))
	if zm == null or plains == null:
		_check("the zone announcement door exists", false, "ZoneManager=%s" % str(zm))
		return
	# The REAL door both entry paths use: emit through it, never call the audio
	# service behind its back.
	zm._announce_player_zone(null, plains)
	_check("entering the meadow starts its cue through the announcement door",
		_audio.current_music() == "synmergia_theme" and _audio._music_player.playing,
		"music='%s' playing=%s" % [_audio.current_music(), str(_audio._music_player.playing)])
	zm._announce_player_zone(null, vault)
	_check("a different room replaces the cue",
		_audio.current_music() == "vault_descent",
		"music='%s'" % _audio.current_music())
	if empty != null:
		# This leg judges the NAME of a zone with no cue. The stop it triggers now
		# rides the authored fade, so the cut is pinned here; the fade itself has
		# its own legs in _stop_fade().
		_audio.set_crossfade_sec(0.0)
		zm._announce_player_zone(null, empty)
		_check("a zone with no cue is named silence, not the last track",
			_audio.current_music().begins_with("silent") and not _audio._music_player.playing,
			"music='%s' playing=%s" % [_audio.current_music(), str(_audio._music_player.playing)])
		_audio.set_crossfade_sec(AudioMixData.crossfade_seconds())


# --- 5b. the crossfade law --------------------------------------------------
##
## A zone change used to replace the cue in one frame: the old stream stopped and
## the new one opened at full level, so every boundary was a cut. The authored
## length lives in `data/balance/audio_mix.tres`; two players carry it out, and
## `_music_player` is the ACTIVE cue from the moment it is requested.
##
## The gate pins a 0.2 s fade so it measures the two-player handover instead of
## a wall clock: both cues live at t0, the levels moving in opposite directions
## at t+0.1, and only the new cue playing with the old one released at t+0.3.
func _crossfade() -> void:
	# A guard, not a formality: a missing method throws inside the coroutine and
	# Godot still exits 0, so the legs below would be SKIPPED and the runner would
	# print PASS. Name the absence instead, and never let a test vanish quietly.
	for method in ["set_crossfade_sec", "crossfade_sec"]:
		if not _audio.has_method(method):
			_check("the audio service exposes the crossfade law ('%s')" % method, false,
				"set_crossfade_sec=%s crossfade_sec=%s" % [str(_audio.has_method("set_crossfade_sec")),
					str(_audio.has_method("crossfade_sec"))])
			return
	var ds = root.get_node_or_null("DataService")
	var plains = ds.get_zone("zone_starter_plains") if ds != null else null
	var vault = ds.get_zone("zone_dungeon_sunken_vault") if ds != null else null
	if plains == null or vault == null:
		_check("the crossfade needs two cues to trade", false, "plains=%s vault=%s" % [str(plains), str(vault)])
		return
	var authored: float = AudioMixData.crossfade_seconds()
	_check("the crossfade length is authored in the mix record",
		authored > 0.0 and authored <= AudioMixData.MAX_CROSSFADE_SEC,
		"authored=%.2f s" % authored)
	_audio.set_crossfade_sec(0.2)
	_check("the service takes a pinned fade for the gate",
		is_equal_approx(_audio.crossfade_sec(), 0.2), "live=%.2f s" % _audio.crossfade_sec())
	_audio.set_crossfade_sec(0.0)
	_audio.play_zone_music(plains)
	_check("a cue with nothing playing CUTS in",
		_audio._music_player.playing and not _audio._music_alt_player.playing,
		"music='%s'" % _audio.current_music())
	_audio.set_crossfade_sec(0.2)
	_audio.play_zone_music(vault)
	var incoming: AudioStreamPlayer = _audio._music_player
	var outgoing: AudioStreamPlayer = _audio._music_alt_player
	_check("a zone change starts a fade: both cues are live",
		incoming != outgoing and incoming.playing and outgoing.playing
		and incoming.stream != null and outgoing.stream != null,
		"in='%s' out='%s'" % [str(incoming.stream), str(outgoing.stream)])
	var in0: float = incoming.volume_db
	var out0: float = outgoing.volume_db
	await create_timer(0.1).timeout
	_check("the fade moves the two levels in opposite directions",
		incoming.volume_db > in0 and outgoing.volume_db < out0,
		"in %.1f -> %.1f dB, out %.1f -> %.1f dB" % [in0, incoming.volume_db, out0, outgoing.volume_db])
	await create_timer(0.3).timeout
	_check("at the end only the new cue plays",
		incoming.playing and not outgoing.playing,
		"in=%s out=%s music='%s'" % [str(incoming.playing), str(outgoing.playing), _audio.current_music()])
	_check("the faded-out cue is RELEASED, not left holding a stream",
		outgoing.stream == null and absf(incoming.volume_db - _audio._music_track_db) <= 0.01,
		"out stream=%s in=%.1f dB (track %.1f)" % [str(outgoing.stream), incoming.volume_db, _audio._music_track_db])
	# The authored zero is a legal CUT, not a missing value.
	_audio.set_crossfade_sec(0.0)
	_audio.play_zone_music(plains)
	_check("a zero-length fade CUTS on the same frame",
		_audio._music_player.playing and not _audio._music_alt_player.playing,
		"music='%s'" % _audio.current_music())
	# Audio off stops BOTH players: a track that starts and is then muted would be
	# a second behaviour behind one toggle.
	_audio.set_crossfade_sec(0.2)
	_audio.play_zone_music(vault)
	_audio.apply_audio_settings({"enable_music": false})
	_check("disabling music stops both players, not only the active one",
		not _audio._music_player.playing and not _audio._music_alt_player.playing
		and _audio.current_music().begins_with("silent"),
		"music='%s'" % _audio.current_music())
	_audio.apply_audio_settings({"enable_music": true})
	_audio.set_crossfade_sec(authored)


# --- 6. the settings door ---------------------------------------------------

func _settings_door() -> void:
	var packed: PackedScene = load(HUD_SCENE_PATH)
	if packed == null:
		_check("the HUD scene loads", false, HUD_SCENE_PATH)
		return
	var hud: Node = packed.instantiate()
	root.add_child(hud)
	await process_frame
	await process_frame
	var panel: Node = null
	if hud.has_method("_resolve_settings_panel"):
		panel = hud._resolve_settings_panel()
	_check("the settings panel has a door from the HUD", panel != null,
		"panel=%s" % str(panel))
	if panel == null:
		root.remove_child(hud)
		hud.free()
		return
	var controls: Dictionary = panel._setting_controls
	var wanted: Array = []
	for key in ["master_volume", "music_volume", "sfx_volume", "ambient_volume", "ui_sounds"]:
		if controls.has(key):
			wanted.append(key)
	_check("the audio controls are the record's keys", wanted.size() == 5,
		"controls=%s" % str(wanted))
	# The voice rows are NAMED REFUSALS, not stored preferences: this tree has no
	# voice path, so a slider that writes `voice_volume` would save a value no
	# reader can honour. Both rows must say WHY on screen.
	var voice_keys: Array = []
	for key in ["voice_volume", "enable_voice_chat"]:
		if controls.has(key):
			voice_keys.append(key)
	_check("the audio tab stores no voice setting that nothing can honour",
		voice_keys.is_empty(), "voice controls=%s" % str(voice_keys))
	var unavailable := _count_unavailable(panel, "no voice path in this build")
	_check("both voice rows name WHY they are unavailable", unavailable >= 2,
		"rows=%d" % unavailable)
	if controls.has("music_volume"):
		var old: float = float(_pc.get_account_setting("music_volume", 0.8))
		var slider: HSlider = controls["music_volume"]["control"]
		slider.value = 0.4
		var music_index: int = AudioServer.get_bus_index("Music")
		_check("moving the music slider moves the Music strip",
			is_equal_approx(float(_pc.get_account_setting("music_volume", -1.0)), 0.4)
			and absf(AudioServer.get_bus_volume_db(music_index) - _audio._gain_db(0.4)) <= 0.01,
			"record=%.2f strip=%.2f dB" % [float(_pc.get_account_setting("music_volume", -1.0)),
				AudioServer.get_bus_volume_db(music_index)])
		slider.value = old
	root.remove_child(hud)
	hud.free()


# --- 7. a loop ends where the CUE ends, and silence is named ---------------
##
## `loop_end` is in FRAMES. The cues import with `compress/mode=2` (QOA), so
## `data.size()` is the COMPRESSED payload: `data.size() / 2` -- the old
## formula -- lands at a fraction of the real length and the track restarts
## early. The decoded length (`get_length() * mix_rate`) is the only honest
## frame count. A second lie lived beside it: `stop_music()` cleared the track
## name but left the zone state naming the stopped track, so `current_music()`
## reported a cue that was not playing.
func _loop_truth() -> void:
	_audio.play_music("vault_descent")
	var stream = _audio._music_player.stream
	var frames: int = 0
	var payload_frames: int = 0
	var seconds: float = 0.0
	var rate: int = 0
	if stream is AudioStreamWAV:
		seconds = stream.get_length()
		rate = stream.mix_rate
		frames = int(round(seconds * rate))
		payload_frames = stream.data.size() / 2
	_check("the music cue's loop end is its DECODED frame count",
		stream is AudioStreamWAV and absi(stream.loop_end - frames) <= 1,
		"loop_end=%d decoded=%d payload/2=%d length=%.2fs rate=%d" % [
			(stream as AudioStreamWAV).loop_end if stream is AudioStreamWAV else -1,
			frames, payload_frames, seconds, rate])
	_check("the payload IS compressed, so data.size()/2 would loop early",
		payload_frames > 0 and payload_frames * 2 < frames,
		"payload/2=%d decoded=%d (ratio %.2f)" % [payload_frames, frames,
			float(payload_frames) / maxf(1.0, float(frames))])
	_audio.apply_weather({"wind_loop": 1.0})
	var wind = _audio._loop_players.get("wind", null)
	var wind_stream = wind.stream if wind != null else null
	var wind_frames: int = 0
	if wind_stream is AudioStreamWAV:
		wind_frames = int(round(wind_stream.get_length() * wind_stream.mix_rate))
	_check("an ambience loop ends at its decoded frame count too",
		wind_stream is AudioStreamWAV and absi(wind_stream.loop_end - wind_frames) <= 1,
		"wind loop_end=%d decoded=%d" % [
			(wind_stream as AudioStreamWAV).loop_end if wind_stream is AudioStreamWAV else -1,
			wind_frames])
	_audio.apply_weather({})
	# A zone cue FIRST, so the state names a track before the stop: asserting
	# silence straight after a request that was already silent would pass on
	# the stale state rather than on the stop.
	var ds = root.get_node_or_null("DataService")
	var plains = ds.get_zone("zone_starter_plains") if ds != null else null
	if plains != null:
		_audio.play_zone_music(plains)
	_check("a zone cue is named in the state before the stop",
		plains != null and _audio.music_zone_state() == "synmergia_theme",
		"state='%s'" % _audio.music_zone_state())
	# This leg judges the NAME, not the ramp: a cut pins the same-frame stop.
	# The authored stop FADE has its own legs in _stop_fade().
	_audio.set_crossfade_sec(0.0)
	_audio.stop_music()
	_audio.set_crossfade_sec(AudioMixData.crossfade_seconds())
	_check("stop_music leaves a NAMED silence, not the stopped track's name",
		not _audio._music_player.playing and _audio.current_music().begins_with("silent")
		and _audio.music_zone_state() != "synmergia_theme",
		"music='%s' state='%s'" % [_audio.current_music(), _audio.music_zone_state()])
	_audio.play_music("vault_descent")
	_audio.apply_audio_settings({"enable_music": false})
	_check("disabling music names WHY it is silent",
		_audio.current_music().begins_with("silent")
		and _audio.music_zone_state().contains("disabled"),
		"music='%s' state='%s'" % [_audio.current_music(), _audio.music_zone_state()])
	_audio.apply_audio_settings({"enable_music": true})


# --- 8. ambience and stop ride the fade -----------------------------------
##
## A weather bed that APPEARS or LEAVES is a cue change, so it rides the same
## authored length as music. Two traps the legs below pin: a leaving bed must
## drop out of `_loop_players` at once (that map answers what is PLAYING, and
## the weather layer is gone) while it stays audible until its ramp ends; and a
## gain change on a bed that already runs stays DIRECT (the weather drifting is
## a mixer move, not a cue) -- a per-tick tween would animate a bed that is
## supposed to never restart.
func _ambience_fade() -> void:
	_audio.stop_ambience()
	_audio.set_crossfade_sec(0.2)
	_audio.apply_weather({"wind_loop": 1.0})
	var wind = _audio._loop_players.get("wind", null)
	_check("an ambience bed opens at the silence floor",
		wind != null and is_instance_valid(wind) and wind.playing
		and absf(wind.volume_db - _audio.SILENCE_DB) <= 0.01,
		"wind=%s dB floor=%.1f" % [str(wind.volume_db) if wind != null else "none", _audio.SILENCE_DB])
	if wind == null:
		_audio.stop_ambience()
		_audio.set_crossfade_sec(AudioMixData.crossfade_seconds())
		return
	var target: float = _audio._gain_db(1.0)
	await create_timer(0.1).timeout
	var rising: float = wind.volume_db
	_check("the entry ramp is rising toward the layer gain",
		rising > _audio.SILENCE_DB + 1.0 and rising < target,
		"%.1f dB -> %.1f dB (target %.1f)" % [_audio.SILENCE_DB, rising, target])
	await create_timer(0.25).timeout
	_check("the bed settles at the layer gain, not before it",
		absf(wind.volume_db - target) <= 0.5,
		"%.2f dB vs %.2f dB" % [wind.volume_db, target])
	# A weather drift on a RUNNING bed is direct: the level is the new gain on
	# the same frame, with no tween to advance.
	_audio.apply_weather({"wind_loop": 0.5})
	_check("a running bed follows a gain change directly",
		absf(wind.volume_db - _audio._gain_db(0.5)) <= 0.01,
		"%.2f dB vs %.2f dB" % [wind.volume_db, _audio._gain_db(0.5)])
	# The bed leaves: state first, sound second.
	var before_exit: float = wind.volume_db
	_audio.apply_weather({})
	_check("a leaving bed drops out of the layer state at once",
		not _audio._loop_players.has("wind") and _audio.current_layers().is_empty(),
		"loops=%s layers=%s" % [str(_audio._loop_players.keys()), str(_audio.current_layers())])
	_check("the leaving bed is still audible on its first frame",
		wind.playing and wind.stream != null, "playing=%s" % str(wind.playing))
	await create_timer(0.1).timeout
	var falling: float = wind.volume_db
	_check("the exit ramp is falling",
		wind.playing and falling < before_exit,
		"%.1f dB -> %.1f dB" % [before_exit, falling])
	await create_timer(0.3).timeout
	_check("the leaving bed is stopped and RELEASED at the end",
		not wind.playing and wind.stream == null,
		"playing=%s stream=%s" % [str(wind.playing), str(wind.stream)])
	# The authored zero is a legal CUT for a bed too.
	_audio.set_crossfade_sec(0.0)
	_audio.apply_weather({"wind_loop": 0.5})
	var cut_wind = _audio._loop_players.get("wind", null)
	_check("a zero fade CUTS a bed in on the same frame",
		cut_wind != null and cut_wind.playing
		and absf(cut_wind.volume_db - _audio._gain_db(0.5)) <= 0.01,
		"wind=%s dB gain=%.2f" % [str(cut_wind.volume_db) if cut_wind != null else "none", _audio._gain_db(0.5)])
	_audio.apply_weather({})
	_check("a zero fade CUTS a bed out on the same frame",
		cut_wind == null or not cut_wind.playing,
		"playing=%s" % (str(cut_wind.playing) if cut_wind != null else "none"))
	_audio.stop_ambience()
	_audio.set_crossfade_sec(AudioMixData.crossfade_seconds())


## A stop is a cue change: the cue ramps to the floor and is released at the
## end, while the NAME is dropped on the first frame (a stop that keeps naming
## its track for the length of the fade is the round-30 lie again). Mute is the
## exception: a player who turns music off means silence NOW.
func _stop_fade() -> void:
	_audio.stop_music("gate", false)
	_audio.set_crossfade_sec(0.2)
	_audio.play_music("vault_descent")
	var active: AudioStreamPlayer = _audio._music_player
	var level: float = active.volume_db
	_check("a cue is playing before the stop",
		active.playing and level > _audio.SILENCE_DB,
		"%.1f dB" % level)
	_audio.stop_music("gate")
	_check("the stop NAMES its silence on the same frame",
		_audio.current_music().begins_with("silent") and active.playing,
		"music='%s' playing=%s" % [_audio.current_music(), str(active.playing)])
	await create_timer(0.1).timeout
	var fading: float = active.volume_db
	_check("the stop ramp is falling",
		active.playing and fading < level,
		"%.1f dB -> %.1f dB" % [level, fading])
	await create_timer(0.3).timeout
	_check("at the end the cue is stopped and released",
		not active.playing and active.stream == null,
		"playing=%s stream=%s" % [str(active.playing), str(active.stream)])
	# A second stop means "silent now": the pending ramp is finished, not doubled.
	_audio.play_music("vault_descent")
	var twice: AudioStreamPlayer = _audio._music_player
	_audio.stop_music("gate")
	_audio.stop_music("gate")
	_check("a second stop finishes the pending ramp at once",
		not twice.playing and twice.stream == null,
		"playing=%s stream=%s" % [str(twice.playing), str(twice.stream)])
	# A new cue during a stop's ramp must not be released by that ramp.
	_audio.play_music("vault_descent")
	_audio.stop_music("gate")
	_audio.play_music("synmergia_theme")
	var fresh: AudioStreamPlayer = _audio._music_player
	_check("a new cue during a stop's ramp survives it",
		fresh.playing and fresh.stream != null and _audio.current_music() == "synmergia_theme",
		"music='%s' playing=%s" % [_audio.current_music(), str(fresh.playing)])
	_audio.stop_music("gate", false)
	# The authored zero is a legal CUT for a stop.
	_audio.set_crossfade_sec(0.0)
	_audio.play_music("vault_descent")
	var cut: AudioStreamPlayer = _audio._music_player
	_audio.stop_music("gate")
	_check("a zero fade stops on the same frame",
		not cut.playing and cut.stream == null,
		"playing=%s stream=%s" % [str(cut.playing), str(cut.stream)])
	# Mute is NOW, not a fade: one toggle, one behaviour.
	_audio.set_crossfade_sec(0.2)
	_audio.play_music("vault_descent")
	var muted: AudioStreamPlayer = _audio._music_player
	_audio.apply_audio_settings({"enable_music": false})
	_check("the mute toggle is silence NOW, not a fade",
		not muted.playing and muted.stream == null and _audio.current_music().contains("disabled"),
		"music='%s' playing=%s" % [_audio.current_music(), str(muted.playing)])
	_audio.apply_audio_settings({"enable_music": true})
	_audio.set_crossfade_sec(AudioMixData.crossfade_seconds())


## How many rows on screen say they are unavailable for `reason`. A row is the
## `Unavailable` note `_create_unavailable_row` builds, so the gate reads the
## text a player would rather than a private flag.
func _count_unavailable(node: Node, reason: String) -> int:
	var found: int = 0
	if node is Label and str(node.name) == "Unavailable" and str((node as Label).text).contains(reason):
		found += 1
	for child in node.get_children():
		found += _count_unavailable(child, reason)
	return found


func _finish() -> void:
	print("")
	if _passes == 0 and _fails.is_empty():
		print("VACUOUS: test_audio_mixer ran zero checks")
		quit(2)
		return
	print("[audio_mixer] %d passed, %d failed%s" % [_passes, _fails.size(),
		"" if _fails.is_empty() else ": " + str(_fails)])
	quit(0 if _fails.is_empty() else 1)
