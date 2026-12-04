## CooldownBalanceData - the player-action cooldown ladder, authored.
##
## `cooldown_service.gd` owned nine rows as a `const COOLDOWNS` Dictionary plus a
## `const DEFAULT_COOLDOWN` fallback: how long a trade, a party invite, a whisper
## or a duel makes a rider wait. Those are numbers a designer retunes without
## changing behaviour, so the rows live in `data/balance/cooldown_balance.tres` and the
## service keeps the BEHAVIOUR: the cache key, the started/ended/tick signals,
## the notification, the iteration book.
##
## No fallback table. When the record is missing, `seconds_for()` answers -1.0
## (a refusal a caller can name) and `start_cooldown` refuses to start -- a data
## mistake costs the rate limit, it never invents a duration.
##
## `default_seconds` is authored, not a constant: an action the record does not
## name rides the record's own default, and a record that authors no positive
## default is refused at install rather than defaulting to 30 in code.
##
## Rows: {"action": "<action_type>", "seconds": <float > 0>}. The action keys are
## the vocabulary the callers already pass (`trade`, `party_invite`, ...); an
## unknown key is not an error, it takes `default_seconds`.
extends Resource
class_name CooldownBalanceData

const DATA_ID: String = "cooldown_balance"
const RECORD_PATH: String = "res://data/balance/cooldown_balance.tres"

@export var id: String = DATA_ID

## Applied to an action type the record does not name. Authored, so a project
## that wants every unknown action to wait 45 s changes one number here.
@export var default_seconds: float = 30.0

## One row per action type: {"action": String, "seconds": float}.
## Authored in data/balance/cooldown_balance.tres.
@export var cooldowns: Array = []

static var _current: CooldownBalanceData = null
static var _resolved: bool = false


## Install a validated record. A malformed record is refused and the previous
## record is kept -- half a cooldown ladder is worse than an old one.
static func install(record) -> bool:
	if record == null or not record.has_method("is_valid") or not record.is_valid():
		return false
	_current = record
	_resolved = true
	return true


## The authored record, resolved once from RECORD_PATH when nothing installed it
## (script-mode readers have no DataService autoload).
static func _resolve() -> CooldownBalanceData:
	if _current != null or _resolved:
		return _current
	_resolved = true
	if ResourceLoader.exists(RECORD_PATH):
		var record = ResourceLoader.load(RECORD_PATH)
		if record != null and record.has_method("is_valid") and record.is_valid():
			_current = record
	return _current


static func current() -> CooldownBalanceData:
	return _resolve()


## Every named problem with this record. Empty means it is installable.
func validate() -> Array:
	var problems: Array = []
	if cooldowns.is_empty():
		problems.append("no cooldown rows")
	if default_seconds <= 0.0:
		problems.append("default_seconds is not positive")
	var seen: Dictionary = {}
	for row in cooldowns:
		if not (row is Dictionary):
			problems.append("a row is not a Dictionary")
			continue
		var action := str(row.get("action", ""))
		if action.is_empty():
			problems.append("a row has no action")
			continue
		if seen.has(action):
			problems.append("duplicate action '%s'" % action)
		seen[action] = true
		if not _is_positive_number(row.get("seconds", null)):
			problems.append("'%s' is not a positive duration" % action)
	return problems


func is_valid() -> bool:
	return validate().is_empty()


static func _is_positive_number(value) -> bool:
	if value == null:
		return false
	if not (value is int or value is float):
		return false
	return float(value) > 0.0


## The authored seconds for an action type, else this record's own default.
## "No record at all" is the STATIC `seconds_or_refusal()` below: -1.0 is a
## refusal, not a duration, so a caller must never start a cooldown with it.
static func seconds_or_refusal(action: String) -> float:
	var record := _resolve()
	if record == null:
		return -1.0
	return record.seconds_for(action)


func seconds_for(action: String) -> float:
	for row in cooldowns:
		if row is Dictionary and str(row.get("action", "")) == action:
			return float(row.get("seconds", default_seconds))
	return default_seconds


## A copy of the rows, so a reader cannot mutate the installed ladder.
func rows() -> Array:
	return cooldowns.duplicate(true)


## The authored actions, in record order (for a panel or a report).
func actions() -> Array:
	var out: Array = []
	for row in cooldowns:
		if row is Dictionary:
			out.append(str(row.get("action", "")))
	return out
