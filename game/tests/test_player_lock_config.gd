## test_player_lock_config.gd - the lock policy is AUTHORED, and a reason with no
## row is refused by name instead of locking a rider with no effect.
##
## `player_lock_service.gd` owned the policy as a `const LOCK_CONFIG` Dictionary:
## per reason, what it blocks, whether it survives death or a teleport, and its
## priority. Those are design decisions, so they live in
## `data/balance/player_lock_config.tres` and the service keeps the behaviour.
##
## Receipts:
##   1. the move: every authored row is the code's row (`FORMER_ROWS` below, the
##      values as `LOCK_CONFIG` carried them);
##   2. the REASON vocabulary stays in the service: the record covers exactly the
##      `LockReason` bits parsed out of the service source, so the enum is not
##      re-declared here and a new reason cannot ship unauthored;
##   3. the flags a lock raises come from the record (trade blocks movement,
##      skills and combat but not items; a mount blocks skills and items only);
##   4. a RETUNED record reaches the service -- the leg a code copy fails;
##   5. an UNAUTHORED reason is refused (`lock_player` false, nothing locked), and
##      `cancel_on_death` respects the record (a cinematic survives a death);
##   6. the service keeps no literal policy table.
##
## Run headless (the runner takes the name without `.gd`):
##
##   sh ./scripts/godot_test_runner.sh test_player_lock_config -j 1
##
## Exit 0 = the policy is authored, the service reads it, and absence refuses.
extends SceneTree

const Catalog = preload("res://core/schemas/player_lock_config_data.gd")
const SERVICE_PATH := "res://core/services/player_lock_service.gd"
const RECORD_PATH := "res://data/balance/player_lock_config.tres"

const PROBE := "lockprobe_player"

## The seven rows as `LOCK_CONFIG` carried them before the extraction, keyed by
## the LockReason bit. A difference here is a retune.
const FORMER_ROWS := {
	1: {"blocks_movement": true, "blocks_skills": true, "blocks_combat": true,
		"blocks_items": false, "cancel_on_death": true, "cancel_on_teleport": true, "priority": 10},
	2: {"blocks_movement": false, "blocks_skills": true, "blocks_combat": false,
		"blocks_items": true, "cancel_on_death": true, "cancel_on_teleport": true, "priority": 5},
	4: {"blocks_movement": true, "blocks_skills": false, "blocks_combat": true,
		"blocks_items": false, "cancel_on_death": true, "cancel_on_teleport": true, "priority": 8},
	8: {"blocks_movement": true, "blocks_skills": true, "blocks_combat": true,
		"blocks_items": true, "cancel_on_death": false, "cancel_on_teleport": false, "priority": 20},
	16: {"blocks_movement": true, "blocks_skills": true, "blocks_combat": true,
		"blocks_items": true, "cancel_on_death": true, "cancel_on_teleport": true, "priority": 15},
	32: {"blocks_movement": true, "blocks_skills": true, "blocks_combat": true,
		"blocks_items": true, "cancel_on_death": true, "cancel_on_teleport": true, "priority": 25},
	64: {"blocks_movement": true, "blocks_skills": true, "blocks_combat": true,
		"blocks_items": true, "cancel_on_death": false, "cancel_on_teleport": false, "priority": 30},
}

var _pass := 0
var _fail := 0


func _initialize() -> void:
	await process_frame
	await _run()


func _run() -> void:
	var record = load(RECORD_PATH)
	_check(record is Catalog, "the lock policy record loads as PlayerLockConfigData")
	if not (record is Catalog):
		_finish()
		return
	_check(str(record.get("id")) == Catalog.DATA_ID, "record id is '%s'" % Catalog.DATA_ID)
	_check(record.is_valid(), "record passes the structural gate")

	# --- 1. the move --------------------------------------------------------
	_check(record.locks.size() == FORMER_ROWS.size(),
		"the record carries %d rows, the code carried %d" % [record.locks.size(), FORMER_ROWS.size()])
	var moved := 0
	for row in record.rows():
		var bit := int(row.get("reason", -1))
		if not FORMER_ROWS.has(bit):
			continue
		var former: Dictionary = FORMER_ROWS[bit]
		var same := true
		for key in Catalog.POLICY_KEYS:
			if bool(row.get(key, false)) != bool(former.get(key, false)):
				same = false
		if int(row.get("priority", -1)) != int(former.get("priority", -2)):
			same = false
		if same:
			moved += 1
	_check(moved == FORMER_ROWS.size(), "every authored row is the code's row (%d of %d)" % [moved, FORMER_ROWS.size()])

	# --- 2. the vocabulary stays in the service ----------------------------
	var enum_bits := _lock_reason_bits()
	_check(enum_bits.size() == 9, "the service's LockReason enum parses (9 names incl. NONE, found %d)" % enum_bits.size())
	var authored_bits: Array = record.reasons()
	var covered := 0
	for bit in enum_bits:
		var value := int(enum_bits[bit])
		if value != 0 and authored_bits.has(value):
			covered += 1
	_check(covered == 7, "the record covers every reason bit except NONE (7 of 8 bits, got %d)" % covered)
	_check(not authored_bits.has(0), "the record authors no row for NONE")

	# --- 3. the flags a lock raises come from the record -------------------
	var svc = root.get_node_or_null("PlayerLockService")
	_check(svc != null, "PlayerLockService is up (autoload)")
	if svc == null:
		_finish()
		return
	svc.force_unlock_all(PROBE)
	_check(svc.lock_player(PROBE, 1), "a trade lock is accepted")
	_check(svc.is_movement_blocked(PROBE), "trade blocks movement (record)")
	_check(svc.are_skills_blocked(PROBE), "trade blocks skills (record)")
	_check(svc.is_combat_blocked(PROBE), "trade blocks combat (record)")
	_check(not svc.are_items_blocked(PROBE), "trade does not block items (record)")
	svc.unlock_player(PROBE, 1)
	_check(svc.lock_player(PROBE, 2), "a mount lock is accepted")
	_check(not svc.is_movement_blocked(PROBE), "a mount leaves movement alone (record)")
	_check(svc.are_items_blocked(PROBE), "a mount blocks items (record)")
	svc.force_unlock_all(PROBE)

	# --- 4. a retune reaches the service ----------------------------------
	var good = Catalog.current()
	var retuned = load(RECORD_PATH).duplicate(true)
	retuned.locks = [
		{"reason": 1, "blocks_movement": false, "blocks_skills": false, "blocks_combat": false,
			"blocks_items": true, "cancel_on_death": false, "cancel_on_teleport": false, "priority": 1},
	]
	_check(retuned.is_valid(), "the retuned fixture validates")
	_check(Catalog.install(retuned), "the retuned policy installs")
	svc.lock_player(PROBE, 1)
	_check(not svc.is_movement_blocked(PROBE), "a retuned trade no longer blocks movement")
	_check(svc.are_items_blocked(PROBE), "a retuned trade now blocks items")
	_check(not svc.lock_player(PROBE, 2), "a reason the retune dropped is refused by name")
	svc.cancel_on_death(PROBE)
	_check(svc.has_lock_reason(PROBE, 1),
		"a retuned cancel_on_death false SURVIVES a death (the flag is the record's)")
	svc.force_unlock_all(PROBE)
	Catalog.install(good)

	# --- 5. an unauthored reason is refused, and death respects the record -
	_check(not svc.lock_player(PROBE, 128), "an unauthored reason (CUSTOM 128) is refused by name")
	_check(not svc.is_locked(PROBE), "the refused lock left the rider unlocked")
	svc.force_unlock_all(PROBE)
	_check(svc.lock_player(PROBE, 8), "a cinematic lock is accepted")
	_check(svc.lock_player(PROBE, 1), "a trade lock is accepted alongside it")
	svc.cancel_on_death(PROBE)
	_check(svc.has_lock_reason(PROBE, 8), "a cinematic survives a death (record says cancel_on_death false)")
	_check(not svc.has_lock_reason(PROBE, 1), "a trade is released on death (record says true)")
	svc.force_unlock_all(PROBE)

	# --- 6. no literal policy table left in the service -------------------
	var source := FileAccess.get_file_as_string(SERVICE_PATH)
	_check(not source.contains("\"blocks_movement\": true"), "the service keeps no policy row literal")
	_check(not source.contains("LOCK_CONFIG"), "the retired LOCK_CONFIG name is gone")
	_check(source.contains("PlayerLockConfigData"), "the service reads the authored record")

	_finish()


## `enum LockReason { NAME = N, ... }` -> {NAME: N}, parsed from the service so
## the vocabulary has one owner (the enum) and the record is not a second copy.
func _lock_reason_bits() -> Dictionary:
	var source := FileAccess.get_file_as_string(SERVICE_PATH)
	var out: Dictionary = {}
	var start := source.find("enum LockReason")
	if start < 0:
		return out
	var end := source.find("}", start)
	if end < 0:
		return out
	var block := source.substr(start, end - start)
	for line in block.split("\n"):
		var trimmed := line.strip_edges()
		var eq := trimmed.find("=")
		if eq < 0:
			continue
		var name := trimmed.substr(0, eq).strip_edges()
		var value := trimmed.substr(eq + 1).strip_edges().trim_suffix(",")
		if name.is_valid_identifier() and value.is_valid_int():
			out[name] = int(value)
	return out


func _check(condition: bool, label: String) -> void:
	if condition:
		_pass += 1
		print("  [ok] %s" % label)
	else:
		_fail += 1
		print("  [FAIL] %s" % label)


func _finish() -> void:
	print("")
	print("PlayerLockConfig: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
