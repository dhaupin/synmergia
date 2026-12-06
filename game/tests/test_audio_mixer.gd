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
##              moving the music slider moves the Music strip.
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
		zm._announce_player_zone(null, empty)
		_check("a zone with no cue is named silence, not the last track",
			_audio.current_music().begins_with("silent") and not _audio._music_player.playing,
			"music='%s' playing=%s" % [_audio.current_music(), str(_audio._music_player.playing)])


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


func _finish() -> void:
	print("")
	if _passes == 0 and _fails.is_empty():
		print("VACUOUS: test_audio_mixer ran zero checks")
		quit(2)
		return
	print("[audio_mixer] %d passed, %d failed%s" % [_passes, _fails.size(),
		"" if _fails.is_empty() else ": " + str(_fails)])
	quit(0 if _fails.is_empty() else 1)
