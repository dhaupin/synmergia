## PlayerLockConfigData - the lock policy, authored.
##
## `player_lock_service.gd` owned the policy table as a `const LOCK_CONFIG`
## Dictionary: per lock reason, which of movement / skills / combat / items are
## blocked, whether the lock survives death or a teleport, and its priority when
## several locks overlap. Those are design decisions a designer retunes, so the
## rows live in `data/balance/player_lock_config.tres` and the service keeps the
## BEHAVIOUR: acquiring, releasing, flag folding, the signals, persistence.
##
## The REASON vocabulary stays in the service (`enum LockReason`, a bitmask).
## The record authors the row for a reason by its bit value; it does not re-declare
## the enum. A reason with no row is REFUSED by name at lock time rather than
## silently blocking nothing -- today `CUSTOM` has no row and no caller, so an
## unauthored reason can only appear by mistake.
##
## Every row carries all seven keys (validate refuses a row that does not), which
## is what lets the service read them without an inline default per flag: the
## defaults moved into the record as values, not into code as `get(k, false)`.
##
## Rows: {"reason": <bit>, "blocks_movement": bool, "blocks_skills": bool,
## "blocks_combat": bool, "blocks_items": bool, "cancel_on_death": bool,
## "cancel_on_teleport": bool, "priority": int >= 0}
extends Resource
class_name PlayerLockConfigData

const DATA_ID: String = "player_lock_config"
const RECORD_PATH: String = "res://data/balance/player_lock_config.tres"

## The highest reason bit the bitmask vocabulary can hold (LockReason.CUSTOM).
const MAX_REASON_BIT: int = 128

## The seven policy keys a row must carry. Named here so `validate()` and the
## service agree on one list instead of two literal loops.
const POLICY_KEYS: Array = [
	"blocks_movement",
	"blocks_skills",
	"blocks_combat",
	"blocks_items",
	"cancel_on_death",
	"cancel_on_teleport",
]

@export var id: String = DATA_ID

## One row per lock reason: {"reason": int, ...POLICY_KEYS..., "priority": int}.
## Authored in data/balance/player_lock_config.tres.
@export var locks: Array = []

static var _current: PlayerLockConfigData = null
static var _resolved: bool = false


## Install a validated record. A malformed record is refused and the previous
## record is kept -- a half-authored lock table is worse than an old one.
static func install(record) -> bool:
	if record == null or not record.has_method("is_valid") or not record.is_valid():
		return false
	_current = record
	_resolved = true
	return true


## The authored record, resolved once from RECORD_PATH when nothing installed it
## (script-mode readers have no DataService autoload).
static func _resolve() -> PlayerLockConfigData:
	if _current != null or _resolved:
		return _current
	_resolved = true
	if ResourceLoader.exists(RECORD_PATH):
		var record = ResourceLoader.load(RECORD_PATH)
		if record != null and record.has_method("is_valid") and record.is_valid():
			_current = record
	return _current


static func current() -> PlayerLockConfigData:
	return _resolve()


## Every named problem with this record. Empty means it is installable.
func validate() -> Array:
	var problems: Array = []
	if locks.is_empty():
		problems.append("no lock rows")
		return problems
	var seen: Dictionary = {}
	for row in locks:
		if not (row is Dictionary):
			problems.append("a row is not a Dictionary")
			continue
		var reason = row.get("reason", null)
		if not (reason is int or reason is float):
			problems.append("a row has no numeric reason")
			continue
		var bit := int(reason)
		if bit <= 0 or bit > MAX_REASON_BIT or (bit & (bit - 1)) != 0:
			problems.append("reason %d is not one lock bit" % bit)
			continue
		if seen.has(bit):
			problems.append("duplicate reason %d" % bit)
		seen[bit] = true
		for key in POLICY_KEYS:
			if not row.has(key):
				problems.append("reason %d has no %s" % [bit, key])
			elif not (row[key] is bool):
				problems.append("reason %d %s is not a bool" % [bit, key])
		if not row.has("priority"):
			problems.append("reason %d has no priority" % bit)
		elif not (row["priority"] is int or row["priority"] is float):
			problems.append("reason %d priority is not a number" % bit)
		elif int(row["priority"]) < 0:
			problems.append("reason %d has a negative priority" % bit)
	return problems


func is_valid() -> bool:
	return validate().is_empty()


## The policy row for a reason, or {} -- the caller names that refusal. A caller
## must NOT fall back to per-flag defaults: an empty row means "not authored".
func for_reason(reason: int) -> Dictionary:
	for row in locks:
		if row is Dictionary and int(row.get("reason", -1)) == reason:
			return row
	return {}


## A copy of the rows, so a reader cannot mutate the installed policy.
func rows() -> Array:
	return locks.duplicate(true)


## The authored reason bits, in record order (for a report).
func reasons() -> Array:
	var out: Array = []
	for row in locks:
		if row is Dictionary:
			out.append(int(row.get("reason", -1)))
	return out
