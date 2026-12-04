## test_vault_balance.gd - vault sizes, caps and expansion prices are
## AUTHORED, and a missing record refuses the expansion (#183).
##
## `vault_service.gd` owned the base sizes, the caps, the slots per step and
## the gold per slot. The NUMBERS are `data/balance/vault_balance.tres` now;
## the 1.5x curve and its ten-million ceiling stay in the service, because
## that is algorithm, not content.
##
## Receipts (the issue's three):
##   1. the service computes costs from the record (a retuned record moves it);
##   2. a missing record REFUSES the expansion by name;
##   3. the computed cost curve is unchanged for steps 1..N -- pinned against
##      the numbers the code used to carry (10,000 base, x1.5 per step).
extends SceneTree

const VaultBalanceData = preload("res://core/schemas/vault_balance_data.gd")
const VaultServiceScript = preload("res://core/services/vault_service.gd")

const RECORD_PATH: String = "res://data/balance/vault_balance.tres"
## The curve the code carried before this extraction.
const OLD_BASE_GOLD: int = 10000
const OLD_GROWTH: float = 1.5
const OLD_CEILING: int = 10000000

var _pass: int = 0
var _fail: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _check(cond: bool, label: String) -> void:
	if cond:
		_pass += 1
		print("PASS  ", label)
	else:
		_fail += 1
		printerr("FAIL  ", label)


func _run() -> void:
	await process_frame

	var record = load(RECORD_PATH)
	_check(record is VaultBalanceData, "vault balance record loads")
	if not (record is VaultBalanceData):
		_finish()
		return
	_check(record.id == "vault_balance", "record id is vault_balance")
	_check(record.is_valid(), "record passes the structural gate")
	_check(record.slots_per_step == 10, "a step is 10 slots")
	_check(record.gold_per_slot == 1000, "a slot is 1000 gold")
	_check(record.base_size(VaultBalanceData.VAULT_PERSONAL) == 100, "personal vault starts at 100")
	_check(record.base_size(VaultBalanceData.VAULT_GUILD) == 200, "guild vault starts at 200")
	_check(record.base_size(VaultBalanceData.VAULT_ACCOUNT) == 50, "account vault starts at 50")
	_check(record.max_size(VaultBalanceData.VAULT_PERSONAL) == 200, "personal ceiling is 200")
	_check(record.max_size(VaultBalanceData.VAULT_GUILD) == 500, "guild ceiling is 500")

	# The record's vault-type literals must MIRROR the service enum.
	var Vt = VaultServiceScript.VaultType
	_check(int(Vt.PERSONAL) == VaultBalanceData.VAULT_PERSONAL and
		int(Vt.GUILD) == VaultBalanceData.VAULT_GUILD and
		int(Vt.ACCOUNT) == VaultBalanceData.VAULT_ACCOUNT,
		"the record's vault-type literals mirror VaultService.VaultType")

	var svc = VaultServiceScript.new()

	# --- 3. the curve, pinned step by step --------------------------------
	# The numbers the code carried: 10,000 * 1.5^step, capped at 10M.
	var curve_ok := 0
	var steps := 0
	for n in range(0, 7):
		steps += 1
		var want: int = int(minf(OLD_BASE_GOLD * pow(OLD_GROWTH, n), float(OLD_CEILING)))
		var got: int = int(svc.get_expansion_cost(Vt.PERSONAL, 100 + n * 10).get("gold", -2))
		if got == want:
			curve_ok += 1
		else:
			printerr("  step %d: want %d, got %d" % [n, want, got])
	_check(curve_ok == steps, "the cost curve is unchanged for steps 0..%d (%d/%d)" % [steps - 1, curve_ok, steps])

	# The 1.5x growth and the 10M ceiling are ALGORITHM and still live.
	var deep: int = int(svc.get_expansion_cost(Vt.PERSONAL, 900).get("gold", -2))
	_check(deep == OLD_CEILING, "the ten-million ceiling still binds (%d)" % deep)
	var s1: int = int(svc.get_expansion_cost(Vt.PERSONAL, 110).get("gold", -2))
	var s2: int = int(svc.get_expansion_cost(Vt.PERSONAL, 120).get("gold", -2))
	_check(s2 > s1 and is_equal_approx(float(s2) / float(s1), 1.5), "each step costs 1.5x the last (%d -> %d)" % [s1, s2])

	# --- the caps and step size come from the record ----------------------
	var first: Dictionary = svc.get_expansion_cost(Vt.GUILD, 400)
	_check(int(first.get("slots_offered", 0)) == 10, "the step size is the record's (10)")
	_check(int(first.get("next_size", 0)) == 410, "next size follows the step")
	var clamped: Dictionary = svc.get_expansion_cost(Vt.PERSONAL, 190)
	_check(int(clamped.get("next_size", 0)) == 200, "a personal vault never plans past its ceiling")
	var guild_end: Dictionary = svc.get_expansion_cost(Vt.GUILD, 495)
	_check(int(guild_end.get("next_size", 0)) == 500, "a guild vault never plans past its ceiling")

	# --- 1. the numbers are read, not carried -----------------------------
	var tuned = load(RECORD_PATH).duplicate(true)
	tuned.gold_per_slot = 2000
	VaultBalanceData.install(tuned)
	_check(int(svc.get_expansion_cost(Vt.PERSONAL, 100).get("gold", -2)) == 20000,
		"a retuned gold_per_slot (2000) doubles the first step")
	tuned.gold_per_slot = 1000
	tuned.personal_base_size = 150
	VaultBalanceData.install(tuned)
	_check(int(svc.get_expansion_cost(Vt.PERSONAL, 150).get("gold", -2)) == 10000,
		"a retuned base size re-anchors the curve (no step at 150 costs the base)")
	VaultBalanceData.install(record)

	# --- a vault opens at the record's size -------------------------------
	svc.init_personal_vault("ladder_probe")
	_check(svc._personal_vaults.has("ladder_probe"), "a personal vault opens")
	_check(int(svc._personal_vaults.get("ladder_probe", {}).get("size", 0)) == 100,
		"it opens at the record's base size (100)")

	# --- 2. a missing record REFUSES --------------------------------------
	var kept = VaultBalanceData.current()
	VaultBalanceData._current = null
	var refused: Dictionary = svc.get_expansion_cost(Vt.PERSONAL, 100)
	_check(int(refused.get("gold", 0)) < 0 and bool(refused.get("refused", false)),
		"with no record the price is a refusal, not a guess (gold < 0)")
	_check(svc._max_size(Vt.PERSONAL) < 0, "with no record there is no authored ceiling either")
	_check(not svc.expand_vault("ladder_probe", Vt.PERSONAL, 10),
		"with no record the expansion is refused")
	_check(int(svc._personal_vaults.get("ladder_probe", {}).get("size", 0)) == 100,
		"a refused expansion leaves the vault at its size")
	VaultBalanceData.install(kept)

	# An empty / malformed record refuses too, and install() keeps the old one.
	var blank = VaultBalanceData.new()
	_check(not blank.is_valid(), "an empty record is invalid")
	_check(blank.base_size(VaultBalanceData.VAULT_PERSONAL) == 0 and not blank.is_valid(),
		"an empty record authors no size")
	_check(not VaultBalanceData.install(blank), "install() refuses a malformed record")
	_check(VaultBalanceData.current() != null, "a refused install keeps the previous record")

	_finish()


func _finish() -> void:
	print("VaultBalance: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
