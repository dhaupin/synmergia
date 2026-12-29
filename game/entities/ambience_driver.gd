## AmbienceDriver -- the scene-side seam between the sky and its sound.
##
## Resolves weather for the PLAYER'S position once per AMBIENCE_TICK_SEC
## and hands the audio_layers() contract to AudioService. The sky you
## see and the sky you hear can never disagree: both key off the same
## weather.gd resolve() (cosmic primary, trad fallback) and the same
## SignService sky clock.
##
## Placement: instanced by world_playable._setup_ambience() as a child
## node (the SkySun/SkySigns pattern). Reads the scene's Player node;
## without one it idles silently (headless/lobby-safe).
##
## Player position law, both worlds: on the GLOBE (the player carries
## planet_radius / planet_center -- the globe entities do) the lat/lon
## is the real cartesian read, so band/season weather follows the
## sphere's cells. On the flat shard the player's (x, z) maps to
## latitude/lon via the 20 km planet scale -- position on the ground
## stands in for position on the globe. One driver, one law, both
## worlds; nothing else changes.
##
## Purely a driver: zero gameplay authority. All actual audio lives in
## AudioService (tests pin its contract; this node only feeds it).
##
## Named sky events: the resolved band also names the weather event the sky
## is carrying (data/weather_events: storm_pack on rain/storm, fog_mystery on
## cloudy, aurora_window on aurora, plus kp_gate when the aurora is full).
## Dialogue variants key off these ids; the aurora window hook announces the
## aurora as a named sky event the moment the band turns.
extends Node3D

signal sky_event_changed(event_id: String)

## Fallback mapping when DataService is absent (headless script probes).
const FALLBACK_BAND_EVENTS := {
	"cloudy": ["fog_mystery"],
	"rain": ["storm_pack"],
	"storm": ["storm_pack"],
	"aurora": ["aurora_window"],
}

const WeatherScript = preload("res://core/frame/srv/weather.gd")
const SphericalScript = preload("res://core/frame/math/spherical.gd")
const CosmicEntropyScript = preload("res://core/frame/srv/cosmic_entropy.gd")

## Weather doesn't change fast enough to justify per-frame resolve;
## 2 seconds keeps transitions responsive and costs ~nothing.
const AMBIENCE_TICK_SEC: float = 2.0
## Seconds a cosmic Kp reading may drive weather before the resolve
## law itself decides fresh-vs-stale (has_fresh_kp needs "now").
## The driver trusts the frame's own staleness law -- this is only the
## clock it evaluates against (the sky clock, one clock for all).

var _timer: Timer = null
var _layers: Dictionary = {}
var _state: Dictionary = {}
var _last_source: String = ""
var _last_state_name: String = ""
## The active named weather event ids the current sky carries (sorted), and
## the primary one ("" when the sky names none).
var _sky_events: Array = []
var _sky_event: String = ""
## The cosmic flywheel instance (created lazily on first tick; when
## the server feeds real NOAA Kp, this object receives feed_kp()).
var _cosmic = null


func _ready() -> void:
	# Best-effort audio: headless/script-mode boots may lack the
	# autoload; a missing AudioService means this node idles quietly.
	if root_or_null("AudioService") == null:
		GameLog.warn("AmbienceDriver: no AudioService, idling")
		return
	_timer = Timer.new()
	_timer.wait_time = AMBIENCE_TICK_SEC
	_timer.timeout.connect(_tick)
	add_child(_timer)
	_tick()
	if is_inside_tree():
		_timer.start()
	GameLog.info("AmbienceDriver: watching the sky every %.0fs (%s)" % [
		AMBIENCE_TICK_SEC, _describe_source(_last_source)])


func root_or_null(node_name: String) -> Node:
	var tree := get_tree()
	if tree == null or tree.root == null:
		return null
	return tree.root.get_node_or_null("AudioService")


## Resolve current weather at the player and apply it. Public so tests
## and the debug overlay can force a re-resolve without waiting a tick.
func _tick() -> void:
	var audio = get_tree().root.get_node_or_null("AudioService")
	if audio == null:
		return
	var player := get_parent().get_node_or_null("Player") if get_parent() != null else null
	if player == null and get_parent() != null:
		player = get_parent().get_node_or_null("GlobePlayer")
	if player == null:
		return
	var day: float = float(SignService.current_day_index()) if SignService != null else 0.0
	var ll: Vector2 = _player_latlon(player)
	if _cosmic == null:
		# Consolidation seam (this session): the driver no longer builds
		# a private wheel. CosmicService owns the ONE live cosmic wheel
		# fed by real NOAA Kp; the driver borrows it so seen sky, heard
		# sky, and spark events all share one flywheel. Falls back to a
		# local instance only when the autoload is absent (headless
		# script tests).
		var cosmic_svc = get_tree().root.get_node_or_null("CosmicService")
		if cosmic_svc != null and cosmic_svc.cosmic != null:
			_cosmic = cosmic_svc.cosmic
		else:
			_cosmic = CosmicEntropyScript.new()
	# The moon-shield seam: resolve reads the SHIELDED aurora at the
	# current sky epoch (the moon standing in the solar stream trims
	# the aurora the world sees). The epoch is the Concord clock, the
	# one the moon orbits on.
	var epoch: float = SignService.sky_epoch_days() if SignService != null and SignService.has_method("sky_epoch_days") else -1.0
	var state: Dictionary = WeatherScript.resolve(ll.x, ll.y, day, _cosmic, epoch)
	_state = state.duplicate(true)
	_publish_sky_event(state)
	var layers: Dictionary = WeatherScript.audio_layers(state)
	audio.apply_weather(layers)
	_layers = layers

	# The world reacts to band changes too, not just the sound: the
	# WeatherEventService sibling gets a push whenever the resolved
	# STATE name changes (storm rolls in / clears). Zero new law — the
	# driver only reports what resolve() already decided.
	var st_name: String = str(state.get("name", ""))
	if st_name != _last_state_name:
		_last_state_name = st_name
		if _last_state_name != "":  # skip the first resolve (boot)
			var we = get_parent().get_node_or_null("WeatherEvents")
			if we != null and we.has_method("on_weather_band_changed"):
				we.on_weather_band_changed(state)

	if state.get("source", "") != _last_source:
		_last_source = str(state.get("source", ""))
		GameLog.info("AmbienceDriver: weather source -> %s (%s)" % [
			_last_source, str(state.get("name", "?"))])


## Player (lat, lon) in degrees, by which world the player belongs to.
## Globe entities carry planet_radius/planet_center (globe_player.gd):
## their cartesian read is the real sphere position, planet-relative
## (immune to floating origin). Flat players don't carry those, so the
## (x, z) -> lat/lon shard mapping stays. ~55 km weather cells
## (CELL_DEG 0.5) span either world the same way.
func _player_latlon(player: Node3D) -> Vector2:
	if "planet_radius" in player:
		var center: Vector3 = player.planet_center if "planet_center" in player else Vector3.ZERO
		return SphericalScript.cartesian_to_spherical(
			player.global_position - center, float(player.planet_radius))
	var p: Vector3 = player.global_position
	var lat: float = p.z / SphericalScript.PLANET_RADIUS_METERS * 57.2957795
	var lon: float = p.x / SphericalScript.PLANET_RADIUS_METERS * 57.2957795
	return Vector2(lat, lon)


## Last resolved layers (HUD/debug read without re-resolving).
func current_layers() -> Dictionary:
	return _layers.duplicate()

## Last resolved weather state (weather.gd resolve() output: name, wind,
## aurora, source). Dialogue variants read `current_band()` off this.
func current_state() -> Dictionary:
	return _state.duplicate(true)


## The resolved weather band name the player is under right now
## ("clear", "cloudy", "rain", "storm", "aurora"), or "" before the
## first resolve.
func current_band() -> String:
	return str(_state.get("name", ""))


## The active named weather event ids for the last resolved sky, sorted.
## Empty for clear skies and before the first resolve.
func current_sky_events() -> Array:
	if not _sky_events.is_empty():
		return _sky_events.duplicate()
	return _named_events_for(_state)


## The primary named weather event for the current sky (aurora_window on the
## aurora band, storm_pack on rain/storm, fog_mystery on cloudy), or "".
func current_sky_event() -> String:
	var evs := current_sky_events()
	return str(evs[0]) if not evs.is_empty() else ""


## True when a weather event config is carried by this resolved state:
## BAND_STATE / SPARK_BAND events match their named bands, AURORA_BAND events
## match an aurora state at or above their aurora threshold.
func _event_matches_state(cfg: Dictionary, state: Dictionary) -> bool:
	var band := str(state.get("name", "")).to_lower()
	var kinds: Array = cfg.get("trigger_kinds", [])
	var bands: Array = cfg.get("band_names", [])
	if (kinds.has(0) or kinds.has(1)) and bands.has(band):
		return true
	if kinds.has(2) and band == "aurora":
		return float(state.get("aurora", 0.0)) >= float(cfg.get("aurora_min", 0.5))
	return false


## Named event ids for a state, read from data/weather_events through
## DataService. Falls back to the band map when the catalog is absent.
func _named_events_for(state: Dictionary) -> Array:
	var out: Array = []
	var tree := get_tree() if is_inside_tree() else null
	var ds = tree.root.get_node_or_null("DataService") if tree != null and tree.root != null else null
	if ds != null and ds.has_method("get_all_weather_events"):
		for rec in ds.get_all_weather_events():
			if rec == null:
				continue
			var cfg: Dictionary = rec.to_config() if rec.has_method("to_config") else {}
			if not cfg.is_empty() and _event_matches_state(cfg, state):
				out.append(str(cfg.get("id", "")))
	if out.is_empty():
		var band := str(state.get("name", "")).to_lower()
		for ev in FALLBACK_BAND_EVENTS.get(band, []):
			out.append(ev)
		if band == "aurora" and float(state.get("aurora", 0.0)) >= 1.0:
			out.append("kp_gate")
	out.sort()
	return out


## The aurora hook: publish the named sky events when the resolved state
## changes. The aurora band announces aurora_window (and kp_gate at full
## aurora) so dialogue variants can speak about the named sky event.
func _publish_sky_event(state: Dictionary) -> void:
	var events := _named_events_for(state)
	if events == _sky_events:
		return
	_sky_events = events
	var primary := str(events[0]) if not events.is_empty() else ""
	if primary == _sky_event:
		return
	_sky_event = primary
	sky_event_changed.emit(_sky_event)
	if _sky_event == "aurora_window" or _sky_event == "kp_gate":
		GameLog.info("AmbienceDriver: named sky event -> %s (the sky is writing)" % _sky_event)


func _describe_source(source: String) -> String:
	return source if source != "" else "unresolved"
