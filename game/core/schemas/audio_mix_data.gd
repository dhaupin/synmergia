## AudioMixData - the authored mix law: how long one cue takes to replace another.
##
## `AudioService` used to replace a zone cue in one assignment: the old stream
## stopped and the new one started at full volume in the same frame, so every
## zone boundary was a cut. The LENGTH of a crossfade is tuning, not behaviour
## (a designer may want a 0.4 s snap into a dungeon and a 3 s swell into a
## valley), so it lives in `data/balance/audio_mix.tres` and the service keeps
## the behaviour: two players, one tween, one active track.
##
## No fallback number. A missing or malformed record answers -1.0 from
## `crossfade_seconds()` -- a REFUSAL a caller can name -- and `AudioService`
## falls back to a hard cut (0.0) with a warning, because a cut is always honest
## while an invented 1.5 s fade would be a second authoring site.
##
## The zero is authored, not a sentinel: `crossfade_sec = 0.0` is a legal,
## gated value meaning "cut".
extends Resource
class_name AudioMixData

const DATA_ID: String = "audio_mix"
const RECORD_PATH: String = "res://data/balance/audio_mix.tres"

## The longest fade the mix accepts. A record past this is refused whole rather
## than tweened for a minute: a cue that takes longer than a zone visit to
## arrive is a data mistake, not a mood.
const MAX_CROSSFADE_SEC: float = 10.0

@export var id: String = DATA_ID

## Seconds for one cue to fade out while the next fades in. 0.0 cuts.
@export var crossfade_sec: float = 1.5

static var _current: AudioMixData = null
static var _resolved: bool = false


## Install a validated record. A malformed record is refused and the previous
## record is kept -- half a mix law is worse than an old one.
static func install(record) -> bool:
	if record == null or not record.has_method("is_valid") or not record.is_valid():
		return false
	_current = record
	_resolved = true
	return true


## The authored record, resolved once from RECORD_PATH when nothing installed it
## (script-mode readers have no DataService autoload).
static func _resolve() -> AudioMixData:
	if _current != null or _resolved:
		return _current
	_resolved = true
	if ResourceLoader.exists(RECORD_PATH):
		var record = ResourceLoader.load(RECORD_PATH)
		if record != null and record.has_method("is_valid") and record.is_valid():
			_current = record
	return _current


static func current() -> AudioMixData:
	return _resolve()


## The authored fade length, or -1.0 when no record can be resolved. A caller
## must treat -1.0 as a refusal, never as a duration.
static func crossfade_seconds() -> float:
	var record := _resolve()
	if record == null:
		return -1.0
	return record.crossfade_sec


## Every named problem with this record. Empty means it is installable.
func validate() -> Array:
	var problems: Array = []
	if crossfade_sec < 0.0:
		problems.append("crossfade_sec is negative (0.0 is the authored cut)")
	elif float(crossfade_sec) > MAX_CROSSFADE_SEC:
		problems.append("crossfade_sec is past the mix ceiling of %.2f s" % MAX_CROSSFADE_SEC)
	return problems


func is_valid() -> bool:
	return validate().is_empty()
