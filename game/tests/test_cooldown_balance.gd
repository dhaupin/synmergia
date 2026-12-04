## test_cooldown_balance.gd - the player-action cooldown ladder is AUTHORED, and
## a missing record refuses to start a cooldown by name.
##
## `cooldown_service.gd` owned nine rows as a `const COOLDOWNS` Dictionary plus a
## `const DEFAULT_COOLDOWN` fallback. Those are numbers a designer retunes, so
## they live in `data/balance/cooldown_balance.tres` and this test proves the service
## reads THEM, not a copy.
##
## Receipts:
##   1. the move: the nine rows are the code's rows (`FORMER_ROWS` below, the
##      values as the service carried them before this extraction);
##   2. the record answers a named action with its authored seconds, and an
##      unnamed action with the record's own `default_seconds` (also authored);
##   3. a RETUNED record reaches the autoload -- that is the leg that fails if a
##      code copy creeps back;
##   4. a missing record is a REFUSAL: the duration is -1.0 (never a duration) and
##      `start_cooldown` refuses to start, so a data mistake leaks no spam;
##   5. the service keeps no literal ladder (source grep, with the schema literal
##      leg left to test_record_install_contract).
##
## Run headless (the runner takes the name without `.gd`):
##
##   sh ./scripts/godot_test_runner.sh test_cooldown_balance -j 1
##
## Exit 0 = the ladder is authored, the service reads it, and absence refuses.
extends SceneTree

const Catalog = preload("res://core/schemas/cooldown_balance_data.gd")
const SERVICE_PATH := "res://core/services/cooldown_service.gd"
const RECORD_PATH := "res://data/balance/cooldown_balance.tres"

## The nine rows as `const COOLDOWNS` carried them before the extraction, plus
## the retired `DEFAULT_COOLDOWN`. A difference here is a retune, and this change
## is a move.
const FORMER_ROWS := {
	"party_invite": 30.0,
	"guild_invite": 30.0,
	"friend_request": 30.0,
	"follow_request": 10.0,
	"trade": 30.0,
	"whisper": 5.0,
	"duel": 60.0,
	"trade_request": 30.0,
	"party_join_request": 30.0,
}
const FORMER_DEFAULT := 30.0

var _pass := 0
var _fail := 0


func _initialize() -> void:
	await process_frame
	await _run()


func _run() -> void:
	var record = load(RECORD_PATH)
	_check(record is Catalog, "the cooldown record loads as CooldownBalanceData")
	if not (record is Catalog):
		_finish()
		return
	_check(str(record.get("id")) == Catalog.DATA_ID, "record id is '%s'" % Catalog.DATA_ID)
	_check(record.is_valid(), "record passes the structural gate")

	# --- 1. the move --------------------------------------------------------
	_check(record.cooldowns.size() == FORMER_ROWS.size(),
		"the record carries %d rows, the code carried %d" % [record.cooldowns.size(), FORMER_ROWS.size()])
	_check(is_equal_approx(float(record.default_seconds), FORMER_DEFAULT),
		"default_seconds is the retired DEFAULT_COOLDOWN (%.1fs)" % FORMER_DEFAULT)
	var moved := 0
	for row in record.rows():
		var action := str(row.get("action", ""))
		if FORMER_ROWS.has(action) and is_equal_approx(float(row.get("seconds", -1.0)), float(FORMER_ROWS[action])):
			moved += 1
	_check(moved == FORMER_ROWS.size(), "every authored row is the code's row (%d of %d)" % [moved, FORMER_ROWS.size()])

	# --- 2. the record answers, and answers for the unnamed -----------------
	_check(is_equal_approx(record.seconds_for("duel"), 60.0), "the record answers a named action (duel 60s)")
	_check(is_equal_approx(record.seconds_for("no_such_action"), FORMER_DEFAULT),
		"an unnamed action takes the record's default, not a code constant")

	# --- 3. the autoload reads the record ----------------------------------
	var svc = root.get_node_or_null("CooldownService")
	_check(svc != null, "CooldownService is up (autoload)")
	if svc == null:
		_finish()
		return
	_check(is_equal_approx(svc.get_cooldown_duration("whisper"), 5.0),
		"the service answers with the authored seconds (whisper 5s)")
	_check(is_equal_approx(svc.get_cooldown_duration("duel"), 60.0),
		"the service answers with the authored seconds (duel 60s)")
	_check(is_equal_approx(svc.get_cooldown_duration("not_an_action"), FORMER_DEFAULT),
		"the service answers an unknown action from the record's default")

	# A RETUNE must reach the service -- the leg a code copy would fail.
	var good = Catalog.current()
	var retuned = load(RECORD_PATH).duplicate(true)
	retuned.cooldowns = [
		{"action": "duel", "seconds": 12.0},
		{"action": "whisper", "seconds": 2.5},
	]
	retuned.default_seconds = 45.0
	_check(retuned.is_valid(), "the retuned fixture validates")
	_check(Catalog.install(retuned), "the retuned record installs")
	_check(is_equal_approx(svc.get_cooldown_duration("duel"), 12.0),
		"a retuned duel cooldown reaches the service (12s)")
	_check(is_equal_approx(svc.get_cooldown_duration("whisper"), 2.5),
		"a retuned whisper cooldown reaches the service (2.5s)")
	_check(is_equal_approx(svc.get_cooldown_duration("party_invite"), 45.0),
		"a row dropped by the retune falls to the record's NEW default (45s)")
	Catalog.install(good)

	# --- 4. absence is a refusal, never a duration -------------------------
	_check(not Catalog.install(null), "install(null) is refused")
	Catalog._current = null
	Catalog._resolved = true
	var refused: float = svc.get_cooldown_duration("trade")
	_check(refused < 0.0, "with no record the duration is a refusal (-1.0), not a guess")
	svc.cancel_all("cooldown_probe")
	svc.start_cooldown("cooldown_probe", "trade")
	_check(not svc.is_on_cooldown("cooldown_probe", "trade"),
		"with no record start_cooldown refuses to start (the action is not silently rate limited)")
	svc.cancel_all("cooldown_probe")
	Catalog.install(good)
	_check(svc.get_cooldown_duration("trade") > 0.0, "the record comes back after the refusal leg")

	# --- 5. no literal ladder left in the service --------------------------
	var source := FileAccess.get_file_as_string(SERVICE_PATH)
	_check(not source.contains("\"party_invite\":"), "the service keeps no action->seconds literal")
	_check(source.contains("CooldownBalanceData"), "the service reads the authored record")

	_finish()


func _check(condition: bool, label: String) -> void:
	if condition:
		_pass += 1
		print("  [ok] %s" % label)
	else:
		_fail += 1
		print("  [FAIL] %s" % label)


func _finish() -> void:
	print("")
	print("CooldownBalance: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
