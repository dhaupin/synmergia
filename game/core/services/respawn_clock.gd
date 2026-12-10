## RespawnClock - the ONE clock every "the body comes back" family reads.
##
## Families (enemy wildlife, downed guards, a dead hero, a bout fighter) used
## to schedule themselves with `get_tree().create_timer(...)`, each in its own
## file. That is how one concept became four: nobody could say how long a body
## takes to return without reading four scripts, and no test could shorten a
## wait without patching a record's field from outside.
##
## WHAT a family is lives in data/balance/respawn_families.json: its label,
## where its seconds are authored (EnemyData.respawn_time, GuardData.respawn_delay,
## ZoneData.respawn_timer, the zone's timed_respawn_seconds), the floor and
## ceiling a record may use, and whether it has an interval at all. THIS file
## owns only WHEN: one time line, one pending list, one fire order.
##
## Two ways to advance the line, and only two:
##   - real time, through _process (the game);
##   - advance(seconds), which a test calls after take_control().
## A controlled clock never advances on real time, so "I advanced the clock and
## the body came back" cannot be a test that merely waited.
extends Node

const DATA_PATH := "res://data/balance/respawn_families.json"

## Emitted when a scheduled return fires, before its callback runs.
signal fired(family: String, key: String)

## One pending return.
class Pending:
	var handle: int
	var family: String
	var key: String
	var at: float
	var callback: Callable

var _families: Dictionary = {}
var _order: Array[String] = []
var _pending: Array[Pending] = []
var _next_handle: int = 1
var _now: float = 0.0
var _controlled: bool = false
var _load_error: String = ""
## The last refusal this clock gave, for a caller that wants the words rather
## than a pushed error. Empty when the last call succeeded.
var last_refusal: String = ""


func _ready() -> void:
	_load()


func _load() -> void:
	_families.clear()
	_order.clear()
	_load_error = ""
	if not FileAccess.file_exists(DATA_PATH):
		_load_error = "respawn family table missing at %s" % DATA_PATH
		GameLog.error("RespawnClock: %s -- no respawn can be scheduled" % _load_error)
		return
	var text := FileAccess.get_file_as_string(DATA_PATH)
	var parsed: Variant = JSON.parse_string(text)
	if not (parsed is Dictionary):
		_load_error = "respawn family table at %s is not an object" % DATA_PATH
		GameLog.error("RespawnClock: %s" % _load_error)
		return
	var rows: Variant = (parsed as Dictionary).get("families", {})
	if not (rows is Dictionary):
		_load_error = "respawn family table has no 'families' object"
		GameLog.error("RespawnClock: %s" % _load_error)
		return
	for id in (rows as Dictionary).keys():
		var row: Variant = (rows as Dictionary)[id]
		if not (row is Dictionary):
			continue
		var fam: Dictionary = (row as Dictionary).duplicate(true)
		fam["id"] = str(id)
		fam["label"] = str(fam.get("label", ""))
		fam["source"] = str(fam.get("source", ""))
		fam["default_seconds"] = float(fam.get("default_seconds", 0.0))
		fam["min_seconds"] = float(fam.get("min_seconds", 0.0))
		fam["max_seconds"] = float(fam.get("max_seconds", 0.0))
		fam["policy"] = str(fam.get("policy", "timed"))
		_families[str(id)] = fam
		_order.append(str(id))
	_order.sort()
	if _families.is_empty():
		_load_error = "respawn family table authored no families"
		GameLog.error("RespawnClock: %s" % _load_error)
	else:
		GameLog.info("RespawnClock: %d families, one clock" % _families.size())


## The table is loaded on FIRST USE, not only in _ready: a service that asks
## the clock for a family during the boot pass (before this node's _ready ran)
## used to get "unknown family" for a family the data file authors.
func _ensure_loaded() -> void:
	if _families.is_empty() and _load_error == "":
		_load()


## Every family id, sorted, so a report or a test can name them all.
func families() -> Array[String]:
	_ensure_loaded()
	var out: Array[String] = []
	for id in _order:
		out.append(id)
	return out


func has_family(family_id: String) -> bool:
	_ensure_loaded()
	return _families.has(family_id)


## One family record, or an empty dictionary (with `last_refusal` set).
func family(family_id: String) -> Dictionary:
	_ensure_loaded()
	last_refusal = ""
	if _load_error != "":
		last_refusal = _load_error
		GameLog.error("RespawnClock refuses %s: %s" % [family_id, _load_error])
		return {}
	if not _families.has(family_id):
		last_refusal = "unknown respawn family '%s' (known: %s)" % [family_id, ", ".join(families())]
		GameLog.error("RespawnClock refuses: %s" % last_refusal)
		return {}
	return (_families[family_id] as Dictionary).duplicate(true)


## The seconds a return waits, clamped to the family's floor and ceiling.
## `authored` is the record's own number (-1 means "the record authored none,
## use the family default"). Returns -1.0 for an unknown family.
func interval_for(family_id: String, authored: float = -1.0) -> float:
	var fam := family(family_id)
	if fam.is_empty():
		return -1.0
	var value := authored
	if value < 0.0:
		value = float(fam["default_seconds"])
	var lo := float(fam["min_seconds"])
	var hi := float(fam["max_seconds"])
	var clamped := clampf(value, lo, hi)
	if not is_equal_approx(clamped, value):
		GameLog.warn("RespawnClock: %s authored %.2fs, clamped to %.2fs [%.2f..%.2f]"
			% [family_id, value, clamped, lo, hi])
	return clamped


## Schedule a return. Returns a handle (>= 1) that `cancel` accepts, or -1
## when the clock refused (unknown family, a 'never' family, no callback).
## A zero-second return fires as soon as the line is next read, which is
## immediately for a game frame and on the next `advance` for a test.
func schedule(family_id: String, seconds: float, callback: Callable, key: String = "") -> int:
	last_refusal = ""
	if not callback.is_valid():
		last_refusal = "family '%s' was scheduled with no callable" % family_id
		GameLog.error("RespawnClock refuses: %s" % last_refusal)
		return -1
	var fam := family(family_id)
	if fam.is_empty():
		return -1
	if str(fam["policy"]) != "timed":
		last_refusal = "family '%s' has no interval (policy '%s'): %s" % [
			family_id, str(fam["policy"]), str(fam["source"])]
		GameLog.error("RespawnClock refuses: %s" % last_refusal)
		return -1
	var wait := interval_for(family_id, seconds)
	if wait < 0.0:
		return -1
	var p := Pending.new()
	p.handle = _next_handle
	_next_handle += 1
	p.family = family_id
	p.key = key
	p.at = _now + wait
	p.callback = callback
	_pending.append(p)
	return p.handle


## Drop a scheduled return. False when the handle is unknown (already fired,
## already cancelled, or never this clock's).
func cancel(handle: int) -> bool:
	for i in _pending.size():
		if _pending[i].handle == handle:
			_pending.remove_at(i)
			return true
	return false


## How many returns are waiting, in total or for one family.
func pending(family_id: String = "") -> int:
	if family_id == "":
		return _pending.size()
	var count := 0
	for p in _pending:
		if p.family == family_id:
			count += 1
	return count


## The clock's own time line, in seconds since boot (real seconds unless a test
## advanced it).
func now() -> float:
	return _now


## Take the clock away from real time. Every test that drives a respawn calls
## this first; `release` hands it back.
func take_control() -> void:
	if _controlled:
		return
	_controlled = true
	GameLog.info("RespawnClock: a test owns the clock; real time no longer advances a return")


func release() -> void:
	if not _controlled:
		return
	_controlled = false
	GameLog.info("RespawnClock: real time owns the clock again (%d pending)" % _pending.size())


func is_controlled() -> bool:
	return _controlled


## Move the line forward and run every return that came due, oldest first.
## Returns how many fired. Re-entrant: a callback may schedule another return,
## which this same call will fire if its time has already come.
func advance(seconds: float) -> int:
	if seconds < 0.0:
		return 0
	_now += seconds
	var fired_count := 0
	while true:
		var idx := _next_due()
		if idx < 0:
			break
		var p: Pending = _pending[idx]
		_pending.remove_at(idx)
		fired_count += 1
		fired.emit(p.family, p.key)
		if p.callback.is_valid():
			p.callback.call()
	return fired_count


func _next_due() -> int:
	var best := -1
	for i in _pending.size():
		var p: Pending = _pending[i]
		if p.at > _now:
			continue
		if best < 0 or p.at < _pending[best].at:
			best = i
	return best


func _process(delta: float) -> void:
	if _controlled:
		return
	advance(delta)


## A printable picture of every family: id, where its seconds are authored,
## its default and its bounds. Used by the gate and by a status line.
func describe() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for id in families():
		var fam: Dictionary = _families[id]
		out.append({
			"id": id,
			"label": fam["label"],
			"source": fam["source"],
			"default_seconds": fam["default_seconds"],
			"min_seconds": fam["min_seconds"],
			"max_seconds": fam["max_seconds"],
			"policy": fam["policy"],
		})
	return out
