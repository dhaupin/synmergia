## AudioService -- the shard's sound
##
## Three buses of sound, one service:
##
## 1. ONE-SHOTS (the original batch-14 contract): generated WAVs
##    (scripts/gen_door_open_audio.py) through a round-robin pool of
##    non-positional players. The door bell is communal -- no 3D
##    panning.
## 2. AMBIENCE + WEATHER: seamless generated loops (wind, rain,
##    aurora pad; scripts/gen_ambience_audio.py) on dedicated players,
##    with apply_weather(layers) as the consumer of the frame's
##    weather.gd audio_layers() contract. The sky you see and the sky
##    you hear can never disagree: both key off the same resolved
##    state. Thunder and whistlers are stochastic one-shot accents,
##    fired from storm state via a timer tick.
## 3. POSITIONAL + MUSIC: an AudioStreamPlayer3D pool for world
##    noises (enemies, mounts, vehicles, props) and a music player
##    for static tracks (play_music/stop_music with crossfade-ish
##    volume ramp).
##
## Autoload (after SignService/ActsService so their _ready order is
## untouched; nothing here runs at boot beyond building the pools).
## Headless-safe: every call no-ops without a scene tree, and all
## loops/timers are created lazily on first use.
extends Node

## The core-loop cue table a gate reads: loop event -> the cue it must make.
## One row per event, so a lane that adds an event adds its cue here and not in
## a second place. `game/tests/test_loop_audio_cues.gd` walks it.
const LOOP_CUES := {
	"hit": "hit_land",
	"crit": "hit_crit",
	"kill": "kill_land",
	"level_up": "level_up",
	"loot_pickup": "loot_pickup",
	"quest_complete": "quest_complete",
	"cast_refused": "ui_refuse",
}

## One-shot name (in game/audio/) -> stream. Preloaded once;
## AudioStreamWAV resources are shareable across players.
const SOUNDS := {
	"ancient_door_open": "res://audio/ancient_door_open.wav",
	"mystery_solved": "res://audio/mystery_solved.wav",
	"ui_click": "res://audio/ui_click.wav",
	# The two sounds a landed blow makes (scripts/gen_combat_audio.py).
	# play_at() them at the body that took the hit, never at the camera.
	"hit_land": "res://audio/hit_land.wav",
	"hit_crit": "res://audio/hit_crit.wav",
	# The four core-loop cues the MVP was missing (scripts/gen_loop_audio.py):
	# a body dying, a level, a pickup, a closed chapter -- plus the sound of a
	# refused press, because a button that answers nothing feels broken.
	"kill_land": "res://audio/kill_land.wav",
	"level_up": "res://audio/level_up.wav",
	"loot_pickup": "res://audio/loot_pickup.wav",
	"quest_complete": "res://audio/quest_complete.wav",
	"ui_refuse": "res://audio/ui_refuse.wav",
}

## Ambience loop name -> stream path. Played on LOOP players (their
## own AudioStreamPlayer per layer, looping forever at a gain).
const LOOPS := {
	"wind": "res://audio/ambience/wind_loop.wav",
	"rain": "res://audio/ambience/rain_loop.wav",
	"aurora": "res://audio/ambience/aurora_pad.wav",
}

## Weather accent one-shots (stochastic, storm-driven).
const ACCENTS := {
	"thunder": "res://audio/ambience/thunder.wav",
	"whistler": "res://audio/ambience/whistler.wav",
}

## Ambient bird one-shots (stochastic, chorus-driven). Not ACCENTS:
## accents are storm behavior, birds are the clear-sky day voice --
## separate registry so storm randomness never picks a birds_*.wav.
const BIRDS := {
	"birds_1": "res://audio/ambience/birds_1.wav",
	"birds_2": "res://audio/ambience/birds_2.wav",
	"birds_3": "res://audio/ambience/birds_3.wav",
}

## Music tracks (game/audio/music/). Prefetched on web so a zone cue can play
## the moment it is requested; a name outside this table is fetched lazily.
const MUSIC := {
	"synmergia_theme": "res://audio/music/synmergia_theme.wav",
	"vault_descent": "res://audio/music/vault_descent.wav",
}

const POOL_SIZE: int = 6
const POSITIONAL_POOL_SIZE: int = 8
## Ambience tick: how often storm accents (thunder rolls, whistlers)
## get a chance to fire.
const ACCENT_TICK_SEC: float = 4.0

var _streams: Dictionary = {}
var _pool: Array = []
var _next: int = 0

var _loop_players: Dictionary = {}      # loop name -> AudioStreamPlayer
var _accent_streams: Dictionary = {}    # accent name -> AudioStreamWAV
var _accent_pool: Array = []            # round-robin one-shot players
var _accent_next: int = 0
var _accent_timer: Timer = null
## Authoritative "accents should fire" flag. The Timer alone can't be
## the source of truth in headless/--script mode (outside the scene
## tree, start() no-ops), so _on_accent_tick gates on this flag and
## tests assert it directly.
var _accents_armed: bool = false
## The birds share the same 4 s tick but obey their own law:
## _birds_enabled comes from audio_layers(birds_enabled), and the
## interval between chirps shrinks with chorus_density (a loud dawn
## chorus calls fast; a single bird calls slow). Headless-safe like
## _accents_armed -- the flag, not the Timer, is the source of truth.
var _birds_armed: bool = false
var _chorus_density: float = 0.0
var _ms_since_bird: float = 0.0
var _bird_streams: Dictionary = {}       # bird variant -> AudioStreamWAV
var _layers: Dictionary = {}            # last applied audio_layers()
## Web audio streaming (#336): the WAVs are excluded from the web pack and
## fetched from /game/audio (functions/game/audio.js -> R2). Native still
## loads them synchronously, so these caches are only populated on web.
var _loop_streams: Dictionary = {}      # loop name -> stream (web)
var _music_streams: Dictionary = {}     # music track -> stream (web)
var _pending_music: Dictionary = {}     # music track -> a web fetch in flight

var _positional_pool: Array = []        # AudioStreamPlayer3D pool
var _positional_next: int = 0

var _music_player: AudioStreamPlayer = null
## The second music player a crossfade needs: `_music_player` is always the
## ACTIVE cue, and a replacement fades in on this one while the old fades out.
var _music_alt_player: AudioStreamPlayer = null
## The authored crossfade length (data/balance/audio_mix.tres), read once at
## boot and overridable by `set_crossfade_sec` for a gate. 0.0 is a legal cut.
var _crossfade_sec: float = 0.0
var _crossfade_tween: Tween = null
var _music_path: String = ""
## The last zone cue requested and its state ("silent (no cue authored)" is a
## real answer, not a missing one).
var _music_track_name: String = ""
var _music_zone_state: String = ""
## Bounded record of what this service was asked to play -- the read door a
## gate needs to prove a sound was requested (the same shape the toast face
## exposes for a queued message). Headless-safe: the players no-op, the record
## still tells the truth about the CALL.
const PLAY_LOG_SIZE: int = 64
var _play_log: Array = []

## --- Account audio settings (the Audio tab's live settings) ---
##
## The settings panel writes these into PlayerConfig; this service is what
## reads them. A category volume is a MIXER STRIP: `game/default_bus_layout.tres`
## declares Master with Music, Ambience, SFX and UI beneath it, every player is
## assigned the bus of its category once, and a slider moves the bus. Players
## therefore carry only the authored offset (a UI click at -6 dB, a track at
## -8 dB); the gain lives in one place per category. A category no bus knows is
## a NAMED refusal at play time, never a silent drop onto Master.
## `voice_volume` and `enable_voice_chat` stay UNWIRED for the honest reason
## that no voice path exists in this tree.
const AUDIO_SETTING_KEYS := [
	"master_volume", "music_volume", "sfx_volume", "ambient_volume",
	"ui_sounds", "enable_music",
]

## Category -> mixer bus. The layout is `game/default_bus_layout.tres`; a bus
## that is missing (a driverless run that never loaded the layout) is reported
## once and leaves the players audible rather than silently muting the game.
const BUS_BY_CATEGORY := {
	"music": "Music",
	"ambience": "Ambience",
	"sfx": "SFX",
	"ui": "UI",
}

## Who a named cue belongs to. A cue with no row is a world noise (sfx): the
## default is stated here, once, rather than inside every call site.
const SOUND_CATEGORY := {
	"ancient_door_open": "sfx",
	"mystery_solved": "sfx",
	"ui_click": "ui",
	"hit_land": "sfx",
	"hit_crit": "sfx",
	"kill_land": "sfx",
	"level_up": "sfx",
	"loot_pickup": "sfx",
	"quest_complete": "sfx",
	"ui_refuse": "ui",
	"thunder": "ambience",
	"whistler": "ambience",
}

## The silence floor. linear_to_db(0.0) is -inf and Godot clamps volume_db at
## -80 anyway, so a zero volume is authored as that finite floor and a test
## never has to assert on a NaN.
const SILENCE_DB: float = -80.0

var _master_volume: float = 1.0
var _music_volume: float = 0.8
var _sfx_volume: float = 1.0
var _ambient_volume: float = 0.7
var _ui_sounds: bool = true
var _music_enabled: bool = true
## The weather's own linear gain per loop, so a settings refresh can re-derive
## a loop's dB without forgetting which layer asked for it.
var _loop_gains: Dictionary = {}
## A loop STARTING or LEAVING is a cue change, so it rides the same authored
## crossfade as music: the player opens at the silence floor and ramps to its
## layer gain, and a leaving loop ramps down to the floor before it is stopped
## and released. A gain change on a loop that already runs stays DIRECT (that
## is a mixer move -- the weather drifting -- not a cue change; tweening every
## tick would be a per-tick animation of a bed that never restarts).
## Retiring players are no longer claimed by `_loop_players` (the truth about
## what is PLAYING now), which is why they live in their own map.
var _loop_fades: Dictionary = {}     # fading-out player -> its Tween
var _loop_ramps: Dictionary = {}     # fading-in player -> its Tween
## The music stop's own fade. Kept separate from `_crossfade_tween` so a new
## cue can finish a pending stop before it starts (see play_music).
var _stop_tween: Tween = null
## One warning per run for a fade that cannot exist (no tree, or a 0 s cut):
## a fade that silently becomes a cut is a behaviour nobody can name.
var _fade_cut_warned: bool = false
## play_music's authored track offset, kept so a volume change re-derives the
## player volume instead of resetting the track's own level.
var _music_track_db: float = -8.0
var _settings_hooked: bool = false

## _ready may lag the first script-mode probes (autoload attach order)
## -- every entry point funnels through the idempotent boot.
var _initialized: bool = false


func _ready() -> void:
	ensure_initialized()
	# THE ATTACH-ORDER TRAP: a script-mode probe can call ensure_initialized()
	# before this node is in the tree, where an absolute get_node_or_null
	# resolves to null -- the boot read then keeps the shipped values and the
	# hook never connects, both silently. _ready is the first moment the tree
	# is real, so the attach and the read are re-attempted here.
	_hook_player_config()
	refresh_audio_settings()


func ensure_initialized() -> void:
	if _initialized:
		return
	_initialized = true
	for key in SOUNDS.keys():
		_install_stream(_streams, key, str(SOUNDS[key]), false)
	for key in ACCENTS.keys():
		_install_stream(_accent_streams, key, str(ACCENTS[key]), false)
	for key in BIRDS.keys():
		_install_stream(_bird_streams, key, str(BIRDS[key]), false)
	if OS.has_feature("web"):
		for key in LOOPS.keys():
			_install_stream(_loop_streams, key, str(LOOPS[key]), true)
		for key in MUSIC.keys():
			_install_stream(_music_streams, key, str(MUSIC[key]), true)
	for i in POOL_SIZE:
		var p := AudioStreamPlayer.new()
		p.bus = BUS_BY_CATEGORY["sfx"]
		add_child(p)
		_pool.append(p)
	for i in POSITIONAL_POOL_SIZE:
		var p3 := AudioStreamPlayer3D.new()
		p3.bus = BUS_BY_CATEGORY["sfx"]
		# Tuned to the playable scene's village scale (the starter map is
		# ~30 m across; entities are 1-2 m). unit_size 4.0 = audible
		# falloff starts ~4 m out and a sound is quiet by ~40 m: world
		# noises localize across the square without vanishing at the gate.
		p3.unit_size = 4.0
		add_child(p3)
		_positional_pool.append(p3)
	# Accent round-robin: reuse the one-shot pool shape, accents are
	# short one-shots like any other.
	for i in 4:
		var pa := AudioStreamPlayer.new()
		pa.bus = BUS_BY_CATEGORY["ambience"]
		add_child(pa)
		_accent_pool.append(pa)
	_music_player = AudioStreamPlayer.new()
	_music_player.bus = BUS_BY_CATEGORY["music"]
	add_child(_music_player)
	_music_alt_player = AudioStreamPlayer.new()
	_music_alt_player.bus = BUS_BY_CATEGORY["music"]
	_music_alt_player.volume_db = SILENCE_DB
	add_child(_music_alt_player)
	_apply_audio_mix()
	GameLog.info("AudioService: ready (%d sounds, %d accents, %d birds, pools %d/%d)" % [
		_streams.size(), _accent_streams.size(), _bird_streams.size(), _pool.size(), _positional_pool.size()])
	# A saved volume is honoured on the FIRST sound, not the first time the
	# player opens the Audio tab, and a slider takes effect live afterwards.
	_install_audio_settings(_read_audio_settings())
	_hook_player_config()


## -- web audio streaming (#336) ---------------------------------------
## The WAVs (~3.1 MB) are excluded from the web pack and fetched from
## /game/audio (functions/game/audio.js -> R2 -> bundled dist/game/audio).
## Native keeps the synchronous load(). A play() before a fetch lands is a
## by-name miss (the existing no-op), never a crash.
## Install one named stream: native loads synchronously, web starts an async
## fetch into the same cache. The fetch is fire-and-forget; the sync play path
## only ever reads the cache.
func _install_stream(cache: Dictionary, key: String, path: String, loop: bool) -> void:
	if OS.has_feature("web"):
		_fetch_stream(cache, key, path, loop)
		return
	var stream = load(path)
	if stream == null:
		return
	if loop and stream is AudioStreamWAV:
		stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
		stream.loop_end = _loop_end_frames(stream)
	cache[key] = stream

func _fetch_stream(cache: Dictionary, key: String, path: String, loop: bool) -> void:
	if not is_inside_tree():
		return
	var http := HTTPRequest.new()
	# NO TIMEOUT + ABSOLUTE URL: like the terrain and model streams, a bare
	# path is refused on web (ERR_INVALID_PARAMETER 31) and a wall timeout
	# expires under slow software WebGL before the engine polls the response.
	http.timeout = 0.0
	add_child(http)
	if http.request(AudioStreamLaw.web_url_for(path, WebStreamUrl.page_origin())) != OK:
		http.queue_free()
		return
	var resp: Array = await http.request_completed
	http.queue_free()
	if int(resp[0]) != HTTPRequest.RESULT_SUCCESS or int(resp[1]) != 200:
		GameLog.warn("AudioService: stream fetch failed for '%s' (%d/%d)" % [key, int(resp[0]), int(resp[1])])
		return
	var bytes = resp[3]
	if not (bytes is PackedByteArray):
		return
	var stream := AudioStreamLaw.decode_wav(bytes)
	if stream == null:
		return
	if loop and stream is AudioStreamWAV:
		stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
		stream.loop_end = _loop_end_frames(stream)
	cache[key] = stream

## Music is requested on demand, so its fetch replays the request when it lands.
func _fetch_music(track_name: String, path: String, volume_db: float) -> void:
	if _pending_music.has(track_name) or not is_inside_tree():
		return
	_pending_music[track_name] = true
	var http := HTTPRequest.new()
	# NO TIMEOUT + ABSOLUTE URL: like the terrain and model streams, a bare
	# path is refused on web (ERR_INVALID_PARAMETER 31) and a wall timeout
	# expires under slow software WebGL before the engine polls the response.
	http.timeout = 0.0
	add_child(http)
	if http.request(AudioStreamLaw.web_url_for(path, WebStreamUrl.page_origin())) != OK:
		http.queue_free()
		_pending_music.erase(track_name)
		return
	var resp: Array = await http.request_completed
	http.queue_free()
	_pending_music.erase(track_name)
	if int(resp[0]) != HTTPRequest.RESULT_SUCCESS or int(resp[1]) != 200:
		return
	var bytes = resp[3]
	if not (bytes is PackedByteArray):
		return
	var stream := AudioStreamLaw.decode_wav(bytes)
	if stream == null:
		return
	stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	stream.loop_end = _loop_end_frames(stream)
	_music_streams[track_name] = stream
	# Only replay if the world still asks for this track.
	if _music_path == path:
		play_music(track_name, volume_db)


## Play a named sound (SOUNDS key) at a volume offset in dB (0 = full).
## Unknown names warn via GameLog and do nothing. Round-robin pool so
## overlapping one-shots never cut each other off. Missing streams
## (fresh .wav before an editor import pass) warn once and no-op.
func play(sound_name: String, volume_db: float = 0.0, category: String = "") -> void:
	ensure_initialized()
	if not _streams.has(sound_name):
		# A known name still in flight on web is a silent miss, not an unknown
		# sound; only a name no table owns warns.
		if not SOUNDS.has(sound_name):
			GameLog.warn("AudioService: unknown sound '%s'" % sound_name)
		return
	var cat: String = _category_for(sound_name, category)
	if cat == "":
		return
	if not _audible(cat):
		return
	if _pool.is_empty():
		return
	var player: AudioStreamPlayer = _pool[_next]
	_next = (_next + 1) % _pool.size()
	player.stream = _streams[sound_name]
	player.bus = BUS_BY_CATEGORY[cat]
	# The category gain lives on the bus; this is only the authored offset.
	player.volume_db = volume_db
	player.play()
	_record_play(sound_name, null, false)


## Resolve the bus a cue plays through. An explicit category must be one the
## mix knows; an unnamed cue takes its authored row, or sfx. The refusal names
## the cue, the category and the known categories -- it never falls back to
## Master, because a wrong bus is a mix bug that should be loud.
func _category_for(sound_name: String, category: String = "") -> String:
	var cat: String = category
	if cat == "":
		cat = str(SOUND_CATEGORY.get(sound_name, "sfx"))
	if not BUS_BY_CATEGORY.has(cat):
		GameLog.warn("AudioService: '%s' asked for unknown audio category '%s' (known: %s)" % [
			sound_name, cat, ", ".join(BUS_BY_CATEGORY.keys())])
		return ""
	return cat


## Is this category audible at all? A mix that has been taken to zero (the
## master slider, an sfx slider, the UI toggle) is SILENT NOW: the cue is
## refused before a pool player is claimed and before the play log records it.
## A bus mute alone still ran the sample and still logged the play, so "muted"
## and "not played" were two different states and only the mixer knew which.
func _audible(category: String) -> bool:
	return _master_volume > 0.0 and _category_gain(category) > 0.0


## Convenience wrappers (call sites read as intent, not volumes).
func play_world(sound_name: String, volume_db: float = 0.0) -> void:
	play(sound_name, volume_db)


func play_ui(sound_name: String, volume_db: float = -6.0) -> void:
	# `ui_sounds` off makes the UI path silent, not merely quieter -- and the
	# UI bus is silenced too, so a missed call site cannot leak a click.
	if not _ui_sounds:
		return
	play(sound_name, volume_db, "ui")


## --- Weather ambience (the audio_layers consumer) ---

## Apply a weather.gd audio_layers() dict to the loop players. Missing
## layers default to silence; gains are clamped to [0,1] before the dB
## conversion (linear_to_db(0) is -inf, so floors at -60 dB when the
## gain is nonzero and mutes at zero). Safe to call every tick: gains
## are set directly (no tween), the loops never restart.
##
## Layers consumed (from weather.gd audio_layers()):
##   wind_loop, rain_loop, aurora_pad  -> loop gains in [0,1]
##   thunder_chance, whistler_enabled  -> accent behavior
##   chorus_density                    -> hint; music layer consumes it
##   birds_enabled                     -> ambient chirps (clear/cloudy)
func apply_weather(layers: Dictionary) -> void:
	ensure_initialized()
	_layers = layers.duplicate()
	_set_loop_gain("wind", float(layers.get("wind_loop", 0.0)))
	_set_loop_gain("rain", float(layers.get("rain_loop", 0.0)))
	_set_loop_gain("aurora", float(layers.get("aurora_pad", 0.0)))
	# The chorus law: birds sing iff the sky says so (clear/cloudy) and
	# the chorus has members; density only modulates the call interval.
	# A rain/storm/aurora sky mutes the chorus -- heard sky, seen sky,
	# one law.
	_chorus_density = float(layers.get("chorus_density", 0.0))
	_birds_armed = bool(layers.get("birds_enabled", false)) and _chorus_density > 0.0 \
		and not _bird_streams.is_empty()
	_ms_since_bird = 0.0
	var want_accents: bool = float(layers.get("thunder_chance", 0.0)) > 0.0 \
		or bool(layers.get("whistler_enabled", false))
	_ensure_accent_timer(want_accents, _birds_armed)


## Last applied layers (tests / HUD read this without re-resolving).
func current_layers() -> Dictionary:
	return _layers.duplicate()


func _play_accent(accent_name: String, volume_db: float) -> void:
	if not _accent_streams.has(accent_name):
		return
	if _accent_pool.is_empty():
		return
	var player: AudioStreamPlayer = _accent_pool[_accent_next]
	_accent_next = (_accent_next + 1) % _accent_pool.size()
	player.stream = _accent_streams[accent_name]
	player.bus = BUS_BY_CATEGORY["ambience"]
	player.volume_db = volume_db
	player.play()


func _ensure_accent_timer(accents: bool, birds: bool = false) -> void:
	_accents_armed = accents
	if birds:
		_birds_armed = birds
	if accents or _birds_armed:
		if _accent_timer == null:
			_accent_timer = Timer.new()
			_accent_timer.wait_time = ACCENT_TICK_SEC
			_accent_timer.timeout.connect(_on_accent_tick)
			add_child(_accent_timer)
		if not is_inside_tree() or not _accent_timer.is_stopped():
			return
		_accent_timer.start()
	elif _accent_timer != null:
		_birds_armed = birds
		_accent_timer.stop()


func _on_accent_tick() -> void:
	if not (_accents_armed or _birds_armed):
		return
	# The bird law: the chorus clock accumulates real seconds and fires
	# a chirp whenever the density-driven interval has elapsed -- denser
	# chorus, faster calls. Runs alongside the (storm) accent law on
	# the same tick without sharing state with it.
	if _birds_armed:
		_ms_since_bird += ACCENT_TICK_SEC
		if _ms_since_bird >= _bird_interval():
			_ms_since_bird = 0.0
			_play_bird()


## Interval between chirps, driven by chorus density: a loud chorus
## calls fast, a single bird calls slow. Denser sky -> shorter wait.
func _bird_interval() -> float:
	return clampf(12.0 / maxf(1.0, _chorus_density), 1.0, 6.0)


## Fire one ambient bird chirp at a soft volume, round-robin through
## the shared accent pool (storms mute birds, so the pools never
## fight over the same speakers). No-op without loaded streams.
func _play_bird() -> void:
	if _bird_streams.is_empty() or _accent_pool.is_empty():
		return
	var keys := _bird_streams.keys()
	var player: AudioStreamPlayer = _accent_pool[_accent_next]
	_accent_next = (_accent_next + 1) % _accent_pool.size()
	player.stream = _bird_streams[keys[randi() % keys.size()]]
	player.bus = BUS_BY_CATEGORY["ambience"]
	player.volume_db = -10.0
	player.play()


func _set_loop_gain(loop_name: String, gain: float) -> void:
	var clamped: float = clampf(gain, 0.0, 1.0)
	_loop_gains[loop_name] = clamped
	if clamped <= 0.0:
		if _loop_players.has(loop_name):
			var leaving = _loop_players[loop_name]
			_loop_players.erase(loop_name)
			_retire_loop(leaving)
		return
	var player: AudioStreamPlayer
	var starting: bool = false
	if _loop_players.has(loop_name) and is_instance_valid(_loop_players[loop_name]):
		player = _loop_players[loop_name]
	else:
		var stream = _loop_streams.get(loop_name)
		if stream == null and not OS.has_feature("web"):
			stream = load(str(LOOPS.get(loop_name, "")))
		if stream == null:
			if not (OS.has_feature("web") and LOOPS.has(loop_name)):
				GameLog.warn("AudioService: missing ambience loop '%s'" % loop_name)
			return
		# AudioStreamWAV looping is set on a per-stream basis; enable
		# loop mode on the shared resource once (idempotent).
		if stream is AudioStreamWAV:
			stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
			stream.loop_end = _loop_end_frames(stream)
		player = AudioStreamPlayer.new()
		player.bus = BUS_BY_CATEGORY["ambience"]
		player.stream = stream
		player.volume_db = SILENCE_DB
		add_child(player)
		_loop_players[loop_name] = player
		player.play()
		starting = true
	# The layer's weather gain is the player's; the Ambience bus carries the
	# account's ambient_volume, so the two are not multiplied twice.
	player.bus = BUS_BY_CATEGORY["ambience"]
	var target: float = _gain_db(clamped)
	if starting:
		_ramp_loop(player, target)
	else:
		# A running bed follows the mix directly: this is the weather moving,
		# not a cue arriving, and a per-tick tween would animate the bed.
		_kill_loop_ramp(player)
		player.volume_db = target


## Can a fade run at all? A record that resolves to 0.0 is a legal CUT, and a
## service outside a tree has no tween to advance -- both answer false, and
## the caller cuts instead of starting a fade nobody will finish.
func _fade_available() -> bool:
	return _crossfade_sec > 0.0 and is_inside_tree()


## Say ONCE why a fade became a cut. A silent downgrade is the defect class
## this whole lane is about.
func _warn_fade_cut(what: String) -> void:
	if _fade_cut_warned:
		return
	_fade_cut_warned = true
	GameLog.info("AudioService: no running fade (no tree or an authored 0 s); %s CUTS" % what)


## A loop that has just appeared: open at the floor and ramp to its layer gain
## over the authored length. Its TARGET is the gain dict, so a settings refresh
## re-derives the same number while the ramp runs.
func _ramp_loop(player: AudioStreamPlayer, target_db: float) -> void:
	_kill_loop_ramp(player)
	if not _fade_available():
		player.volume_db = target_db
		_warn_fade_cut("an ambience loop's entry")
		return
	var t := create_tween()
	t.tween_property(player, "volume_db", target_db, _crossfade_sec)
	t.finished.connect(_end_loop_ramp.bind(player))
	_loop_ramps[player] = t


## An entry ramp that is replaced (a gain arrives while the bed is still coming
## up) or killed must not keep driving the player: the tween writes the
## property every frame, so a live one would undo the direct level.
func _kill_loop_ramp(player) -> void:
	if not _loop_ramps.has(player):
		return
	var t: Tween = _loop_ramps[player]
	_loop_ramps.erase(player)
	if t != null and t.is_valid():
		t.kill()


func _end_loop_ramp(player) -> void:
	_loop_ramps.erase(player)


## A loop that is leaving: stop claiming it now (`_loop_players` answers what
## is PLAYING, and a leaving bed is no longer a layer), ramp it to the floor,
## and release it when the ramp ends. A second retire of the same player is a
## no-op, so stop_ambience followed by apply_weather cannot double-free it.
func _retire_loop(player) -> void:
	if player == null or not is_instance_valid(player):
		return
	if _loop_fades.has(player):
		return
	# A bed that leaves while still coming up stops its entry ramp first, or the
	# ramp would write a rising level over the fade-out every frame.
	_kill_loop_ramp(player)
	if not _fade_available():
		_release_loop(player)
		_warn_fade_cut("an ambience loop's exit")
		return
	var t := create_tween()
	t.tween_property(player, "volume_db", SILENCE_DB, _crossfade_sec)
	t.finished.connect(_release_loop.bind(player))
	_loop_fades[player] = t


func _release_loop(player) -> void:
	_loop_fades.erase(player)
	if player == null or not is_instance_valid(player):
		return
	player.stop()
	player.stream = null
	player.volume_db = SILENCE_DB


## Stop every ambience loop and accents (zone transitions, menus). The state is
## dropped on THIS frame (nothing claims to be playing), and the beds themselves
## ramp out over the authored length; a second call finishes the ramps at once
## because a player asking twice means "silent now".
func stop_ambience() -> void:
	for loop_name in _loop_players.keys():
		_retire_loop(_loop_players[loop_name])
	_loop_players.clear()
	_loop_gains.clear()
	for player in _loop_fades.keys():
		_release_loop(player)
	_loop_fades.clear()
	_loop_ramps.clear()
	_birds_armed = false
	_chorus_density = 0.0
	_ensure_accent_timer(false)
	_layers = {}


## --- Positional world noises (enemies, mounts, vehicles, props) ---

## Play a one-shot at a world position. sound_name is a SOUNDS or
## ACCENTS key; unknown names warn and no-op like play(). Uses the 3D
## pool (AudioStreamPlayer3D under the service node -- add_child keeps
## it in-tree so it emits and attenuates from its global_position).
func play_at(sound_name: String, position: Vector3, volume_db: float = 0.0) -> void:
	ensure_initialized()
	var stream = _streams.get(sound_name, _accent_streams.get(sound_name))
	if stream == null:
		GameLog.warn("AudioService: unknown positional sound '%s'" % sound_name)
		return
	if not _audible("sfx"):
		return
	if _positional_pool.is_empty():
		return
	var player: AudioStreamPlayer3D = _positional_pool[_positional_next]
	_positional_next = (_positional_next + 1) % _positional_pool.size()
	player.stream = stream
	player.global_position = position
	player.bus = BUS_BY_CATEGORY["sfx"]
	player.volume_db = volume_db
	player.play()
	_record_play(sound_name, position, true)


## What was played, oldest first, at most PLAY_LOG_SIZE entries. Entries are
## `{sound, position, positional, msec}`; `position` is null for a 2D one-shot.
## A gate reads this instead of reaching into the pools.
func recent_plays() -> Array:
	return _play_log.duplicate()


func _record_play(sound_name: String, position: Variant, positional: bool) -> void:
	_play_log.append({
		"sound": sound_name,
		"position": position,
		"positional": positional,
		"msec": Time.get_ticks_msec(),
	})
	while _play_log.size() > PLAY_LOG_SIZE:
		_play_log.pop_front()


## Music: static track playback (studio renders -- almanac suite,
## atmosphere). Tracks live in game/audio/music/ as .wav. Crossfade
## is a volume ramp; a different track replaces the current one.
func play_music(track_name: String, volume_db: float = -8.0) -> void:
	ensure_initialized()
	if _music_player == null or _music_alt_player == null:
		return
	# A new cue during a stop's fade finishes that stop NOW: the pending fade's
	# callback releases both players, and it must never release the cue the
	# player just asked for.
	_finish_stop_now()
	# `enable_music` off refuses the request: a track that starts and is then
	# muted would be a second behaviour behind one toggle.
	if not _music_enabled:
		return
	var path: String = "res://audio/music/%s.wav" % track_name
	if _music_path == path and _music_player.playing:
		return
	var stream = _music_streams.get(track_name)
	if stream == null and not OS.has_feature("web"):
		stream = load(path)
	if stream == null:
		if OS.has_feature("web"):
			# Claim the track, then fetch it and replay on arrival.
			_music_path = path
			_music_track_name = track_name
			_fetch_music(track_name, path, volume_db)
			return
		GameLog.warn("AudioService: missing music track '%s'" % track_name)
		return
	_music_path = path
	_music_track_name = track_name
	if stream is AudioStreamWAV:
		stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
		stream.loop_end = _loop_end_frames(stream)
	_music_track_db = volume_db
	# The Music bus carries music_volume; the player carries the track's own level.
	var from: AudioStreamPlayer = _music_player
	var to: AudioStreamPlayer = _music_alt_player
	to.stream = stream
	to.bus = BUS_BY_CATEGORY["music"]
	# The incoming cue starts silent when it fades in; a CUT opens at full level
	# in the same frame (its first audible frame should be the track's level).
	to.volume_db = SILENCE_DB
	# Active cue first, so `current_music()` / `_music_player.stream` name the new
	# track from the moment it is requested while the old one is still fading out.
	_music_player = to
	_music_alt_player = from
	_start_crossfade(from, to)


## Read the authored crossfade length. A record that cannot be resolved is a
## NAMED refusal and the mix CUTS: a cut is always honest, an invented fade
## would be a second place the length is authored.
func _apply_audio_mix() -> void:
	var authored: float = AudioMixData.crossfade_seconds()
	if authored < 0.0:
		_crossfade_sec = 0.0
		GameLog.warn("AudioService: no audio mix record; a cue change CUTS")
		return
	_crossfade_sec = clampf(authored, 0.0, AudioMixData.MAX_CROSSFADE_SEC)


## The live crossfade length in seconds (0.0 = a cut).
func crossfade_sec() -> float:
	return _crossfade_sec


## Take a fade length for this run. Production reads the record; a gate pins a
## short one so a fade is measurable in a fraction of a second. Clamped to the
## mix's own ceiling, so a test cannot author a value the record would refuse.
func set_crossfade_sec(sec: float) -> void:
	_crossfade_sec = clampf(sec, 0.0, AudioMixData.MAX_CROSSFADE_SEC)


func _crossfade_running() -> bool:
	return _crossfade_tween != null and _crossfade_tween.is_valid() and _crossfade_tween.is_running()


## Fade `from` out and `to` in over the authored length. A stop/cut is the same
## two-player shape with no tween: `from` stops, `to` opens at the track level.
## Without a running tree (a script-mode probe) the tween cannot process, so the
## cue CUTS rather than starting a fade nobody will advance.
func _start_crossfade(from: AudioStreamPlayer, to: AudioStreamPlayer) -> void:
	if _crossfade_tween != null and _crossfade_tween.is_valid():
		_crossfade_tween.kill()
	_crossfade_tween = null
	var dur: float = _crossfade_sec
	var fading: bool = dur > 0.0 and is_inside_tree() \
		and from != null and is_instance_valid(from) and from.playing and from.stream != null
	if not fading:
		if from != null and is_instance_valid(from):
			from.stop()
			from.stream = null
		to.volume_db = _music_track_db
		to.play()
		return
	to.play()
	var t := create_tween()
	t.set_parallel(true)
	t.tween_property(from, "volume_db", SILENCE_DB, dur)
	t.tween_property(to, "volume_db", _music_track_db, dur)
	t.finished.connect(_on_crossfade_finished.bind(from))
	_crossfade_tween = t


func _on_crossfade_finished(from: AudioStreamPlayer) -> void:
	_crossfade_tween = null
	if from != null and is_instance_valid(from):
		from.stop()
		from.stream = null
		from.volume_db = SILENCE_DB


## Stop the track AND name the silence it leaves. The old body cleared the
## track name but kept `_music_zone_state`, so `current_music()` reported the
## stopped cue as the world's music. A caller that knows why passes the reason
## (a toggle, an exit); the default is the plain stop.
## A stop is a cue change too: the track ramps to the floor over the authored
## length and is released at the end, while `current_music()` names the silence
## from the FIRST frame (the name is dropped here, not when the fade ends).
## `fade = false` is for a player's own toggle (mute means now), never for a
## world transition.
func stop_music(reason: String = "stopped", fade: bool = true) -> void:
	_finish_stop_now()
	if _crossfade_tween != null and _crossfade_tween.is_valid():
		_crossfade_tween.kill()
	_crossfade_tween = null
	var living: Array = []
	for p in [_music_player, _music_alt_player]:
		if p != null and is_instance_valid(p) and p.playing:
			living.append(p)
	_music_path = ""
	_music_track_name = ""
	_music_zone_state = "silent (%s)" % reason
	if living.is_empty():
		_release_music_players()
		return
	if not fade or not _fade_available():
		_release_music_players()
		if fade:
			_warn_fade_cut("a music stop")
		return
	var t := create_tween()
	t.set_parallel(true)
	for p in living:
		t.tween_property(p, "volume_db", SILENCE_DB, _crossfade_sec)
	t.chain().tween_callback(_release_music_players)
	_stop_tween = t


## End a pending stop's ramp immediately (a new cue, or a second stop).
func _finish_stop_now() -> void:
	if _stop_tween == null:
		return
	if _stop_tween.is_valid():
		_stop_tween.kill()
	_stop_tween = null
	_release_music_players()


func _release_music_players() -> void:
	_stop_tween = null
	for p in [_music_player, _music_alt_player]:
		if p != null and is_instance_valid(p):
			p.stop()
			p.stream = null
			p.volume_db = SILENCE_DB


## The world's music door: a zone's authored cue (`ZoneData.music`) starts when
## a player enters it, and a zone that authors none stops whatever was playing.
## Silence is named here rather than left as "the last track is still going".
func play_zone_music(zone) -> void:
	ensure_initialized()
	var track: String = ""
	if zone != null and "music" in zone:
		track = str(zone.music)
	if track == "":
		stop_music()
		_music_zone_state = "silent (no cue authored)"
		return
	if not _music_enabled:
		_music_zone_state = "silent (music disabled)"
		return
	play_music(track)
	_music_zone_state = track


## What the world's music is doing right now: the track name, or a named
## silent state. A gate reads this instead of inferring from a player.
func current_music() -> String:
	# An empty track name is the honest answer while a stop's ramp still plays:
	# no cue is CLAIMED, so the state names the silence. Reading `playing` first
	# would have named a track the stop already gave up on.
	if _music_track_name == "" or _music_player == null or not _music_player.playing:
		return _music_zone_state if _music_zone_state != "" else "silent (nothing requested)"
	return _music_track_name


## The last cue a zone asked for, and why it is or is not sounding.
func music_zone_state() -> String:
	return _music_zone_state


## --- Account audio settings: the resolve / install / refresh law ---

## Apply an audio-settings dictionary (any subset of AUDIO_SETTING_KEYS).
## Public so a caller that already resolved the settings can push them
## straight through; `refresh_audio_settings()` is the PlayerConfig path.
func apply_audio_settings(settings: Dictionary) -> void:
	ensure_initialized()
	_install_audio_settings(settings)


## Re-resolve every audio setting from PlayerConfig and apply it. The boot
## path and the setting_changed path are the SAME path, so a value cannot be
## honoured in one and ignored in the other.
func refresh_audio_settings() -> void:
	_install_audio_settings(_read_audio_settings())


func _install_audio_settings(settings: Dictionary) -> void:
	_master_volume = clampf(float(settings.get("master_volume", _master_volume)), 0.0, 1.0)
	_music_volume = clampf(float(settings.get("music_volume", _music_volume)), 0.0, 1.0)
	_sfx_volume = clampf(float(settings.get("sfx_volume", _sfx_volume)), 0.0, 1.0)
	_ambient_volume = clampf(float(settings.get("ambient_volume", _ambient_volume)), 0.0, 1.0)
	_ui_sounds = bool(settings.get("ui_sounds", _ui_sounds))
	_music_enabled = bool(settings.get("enable_music", _music_enabled))
	# The mix: Master plus one strip per category, each from its own setting.
	# A run that never loaded the layout reports none of them; that is worth a
	# named warning, because every slider would then move nothing.
	var master_index: int = AudioServer.get_bus_index("Master")
	if master_index >= 0:
		AudioServer.set_bus_volume_db(master_index, _gain_db(_master_volume))
	var applied: int = 0
	for category in BUS_BY_CATEGORY.keys():
		var index: int = AudioServer.get_bus_index(str(BUS_BY_CATEGORY[category]))
		if index < 0:
			continue
		AudioServer.set_bus_volume_db(index, _gain_db(_category_gain(str(category))))
		applied += 1
	if applied < BUS_BY_CATEGORY.size():
		GameLog.warn("AudioService: %d of %d category buses present; the mix is incomplete (default_bus_layout.tres not loaded)" % [
			applied, BUS_BY_CATEGORY.size()])
	_refresh_live_volumes()
	if not _music_enabled:
		# The player asked for silence NOW; a muted track that plays on for the
		# fade would be a second behaviour behind one toggle.
		stop_music("music disabled", false)


## The gain a category strip should carry. Every category has a setting except
## UI, whose one control is the on/off toggle -- so UI is full or silent, and a
## missing number can never make the UI quietly quieter.
func _category_gain(category: String) -> float:
	match category:
		"music":
			return 0.0 if not _music_enabled else _music_volume
		"sfx":
			return _sfx_volume
		"ambience":
			return _ambient_volume
		"ui":
			return 1.0 if _ui_sounds else 0.0
	return 0.0


## The frame a loop restarts at. `loop_end` is in FRAMES, and the cues import
## with `compress/mode=2` (QOA), so `data.size()` is the COMPRESSED payload:
## dividing it by two put an 11.88 s cue's loop point at 2.4 s. The decoded
## length is the only honest source; a stream that cannot report one keeps its
## own loop_end.
func _loop_end_frames(stream) -> int:
	if not (stream is AudioStreamWAV):
		return 0
	var wav: AudioStreamWAV = stream
	if wav.mix_rate <= 0:
		return wav.loop_end
	var frames: int = int(round(wav.get_length() * float(wav.mix_rate)))
	return frames if frames > 0 else wav.loop_end


## A linear gain as dB. Zero is the silence floor, never -inf.
func _gain_db(gain: float) -> float:
	var clamped: float = clampf(gain, 0.0, 1.0)
	return SILENCE_DB if clamped <= 0.0 else linear_to_db(clamped)


## Re-derive every live player's volume from the current gains, so the loops
## and the music player follow a slider without a restart.
func _refresh_live_volumes() -> void:
	# Buses carry the account's gains, so a live player only needs its authored
	# level re-derived (the weather gain for loops, the track offset for music).
	for loop_name in _loop_players.keys():
		var p = _loop_players[loop_name]
		if is_instance_valid(p):
			p.volume_db = _gain_db(float(_loop_gains.get(loop_name, 0.0)))
	# A live fade owns the player's volume until it finishes; snapping the track
	# level here would cut the fade short on every settings write.
	if _music_player != null and is_instance_valid(_music_player) and not _crossfade_running():
		_music_player.volume_db = _music_track_db


## PlayerConfig is autoload #12 and this service is #96, so the authored
## defaults exist before the pools do. A missing PlayerConfig (a bare
## script-mode probe) leaves the shipped values standing, never a guess.
func _read_audio_settings() -> Dictionary:
	var out: Dictionary = {}
	var pc = _player_config_node()
	if pc == null or not pc.has_method("get_account_setting"):
		return out
	for key in AUDIO_SETTING_KEYS:
		var value = pc.get_account_setting(key, null)
		if value != null:
			out[key] = value
	return out


func _hook_player_config() -> void:
	if _settings_hooked:
		return
	var pc = _player_config_node()
	if pc == null or not pc.has_signal("setting_changed"):
		return
	pc.setting_changed.connect(_on_player_setting_changed)
	_settings_hooked = true


## Resolve the PlayerConfig autoload from the MAIN LOOP's root, not from this
## node's own position: a probe can hold the service before it is parented, and
## an absolute path off an unparented node resolves to null without an error.
func _player_config_node() -> Node:
	var tree: SceneTree = null
	if is_inside_tree() and get_tree() != null:
		tree = get_tree()
	else:
		var loop = Engine.get_main_loop()
		if loop is SceneTree:
			tree = loop
	if tree == null or tree.root == null:
		return null
	return tree.root.get_node_or_null("PlayerConfig")


## A settings reset re-applies everything, which is why `reset` is not a key
## and is not filtered out by the key check.
func _on_player_setting_changed(_category: int, key: String, _value: Variant) -> void:
	if key != "reset" and not AUDIO_SETTING_KEYS.has(key):
		return
	refresh_audio_settings()


## THE EXIT LAW: leaving the world (character select, logout) stops
## EVERYTHING the world left playing -- ambience loops, storm/bird
## accents, one-shots, positional world noises, music -- not just the
## ambience affinity (stop_ambience). A menu screen must be silent.
func stop_all() -> void:
	stop_ambience()
	stop_music()
	for p in _pool:
		if is_instance_valid(p):
			p.stop()
	for p in _accent_pool:
		if is_instance_valid(p):
			p.stop()
	for p in _positional_pool:
		if is_instance_valid(p):
			p.stop()

## --- Mute on focus loss ---
##
## The Audio tab's `mute_on_focus_loss` row wrote a value nothing read: alt-tab
## kept the shard's sound playing with no way to stop it. The setting gates the
## ONE bus mute, applied on the engine's focus notification. Read at the moment
## of the event (not cached at boot), so flipping the toggle takes effect on the
## very next alt-tab. Headless has no bus to mute and no window to lose.
var _mute_on_focus_loss: bool = false


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_mute_on_focus_loss = bool(_account_setting("mute_on_focus_loss", false))
		if _mute_on_focus_loss:
			_set_master_bus_muted(true)
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN:
		_set_master_bus_muted(false)


func _set_master_bus_muted(muted: bool) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var bus: int = AudioServer.get_bus_index("Master")
	if bus < 0:
		return
	AudioServer.set_bus_mute(bus, muted)


## Tree-safe PlayerConfig read (script-mode probes have no autoloads).
func _account_setting(key: String, fallback: Variant) -> Variant:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return fallback
	var pc := tree.root.get_node_or_null(NodePath("PlayerConfig"))
	if pc == null or not pc.has_method("get_account_setting"):
		return fallback
	var value = pc.get_account_setting(key, fallback)
	return value if value != null else fallback
