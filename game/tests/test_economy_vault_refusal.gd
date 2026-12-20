## test_economy_vault_refusal - a vault that is full REFUSES by name.
##
## The defect class: `deposit_gold` CLAMPED the amount to the vault's
## remaining room. A caller asking to deposit 1,000 was told "yes" and the
## `gold_deposited` signal reported 400, so the player had no way to learn which
## number was real. That is the silent default this repo refuses: the vault is
## full, so the deposit is refused and `last_gold_refusal` says why.
##
## Order of the refusals is deliberate: CAPACITY is checked before the player's
## purse, because "the vault cannot take this" and "you do not have this" are
## different problems with different fixes (expand the vault vs earn gold), and
## a player holding enough gold must never be told a lie about capacity.
##
##   sh ./scripts/godot_test_runner.sh test_economy_vault_refusal -j 1
##
## The withdraw path is the symmetric gap: it had NO reasons at all, so a zero
## amount, a permission failure, an empty vault and an over-large ask were all a
## bare `false`. They are now five names on the same `last_gold_refusal`.
##
## The gold ceiling is no longer a literal in the service: it is authored in
## `vault_balance.tres` (`personal_gold_limit` / `guild_gold_limit`), and these
## legs read the record AND prove a retuned record reaches the service.
##
## Exit 0 = all checks pass. Failures print FAIL lines and exit 1.
extends SceneTree

## The enum and the gold cap are SCRIPT constants, not instance properties:
## reading them off the autoload instance aborts at runtime, and a SceneTree
## script that aborts before quit() hangs the runner until its timeout.
const VaultScript = preload("res://core/services/vault_service.gd")
const VaultBalanceData = preload("res://core/schemas/vault_balance_data.gd")
const InventoryComponent = preload("res://core/components/inventory_component.gd")
const PERSONAL: int = 0
const PLAYER_ID := "eco_vault_probe"

var _pass := 0
var _fail := 0
var _vault: Node = null
var _inv: Node = null


func _initialize() -> void:
	print("=== VAULT REFUSAL ===")
	await process_frame
	_vault = root.get_node_or_null("VaultService")
	_inv = root.get_node_or_null("InventoryService")
	_ok("VaultService autoload present", _vault != null)
	_ok("InventoryService autoload present", _inv != null)
	if _vault == null or _inv == null:
		_finish()
		return

	_vault.init_personal_vault(PLAYER_ID)
	var vault: Dictionary = _vault.call("_get_vault", PLAYER_ID, PERSONAL)
	_ok("the personal vault opens (the balance record is installed)", not vault.is_empty())
	if vault.is_empty():
		_finish()
		return

	# The ceiling is AUTHORED, not a literal: read it off the record the service
	# reads, and prove the service enforces THAT number (not a copy of it).
	var record = VaultBalanceData.current()
	_ok("the balance record authors a personal gold ceiling",
		record != null and int(record.personal_gold_limit) > 0,
		"%s" % (str(record.personal_gold_limit) if record != null else "no record"))
	var limit: int = int(_vault.call("_gold_limit", PERSONAL))
	_ok("the service enforces the authored ceiling", record != null
		and limit == int(record.personal_gold_limit), "%d vs %s" % [limit,
			(str(record.personal_gold_limit) if record != null else "-")])
	if record != null:
		# A retuned record must reach the service without a code change: lower
		# the authored cap in memory, ask again, put it back.
		var authored: int = int(record.personal_gold_limit)
		record.personal_gold_limit = 50
		_ok("retuning the record retunes the cap", int(_vault.call("_gold_limit", PERSONAL)) == 50,
			"%d" % int(_vault.call("_gold_limit", PERSONAL)))
		record.personal_gold_limit = authored
		_ok("and restoring it restores the cap",
			int(_vault.call("_gold_limit", PERSONAL)) == authored)
	var gold_before: int = int(vault.get("gold", 0))
	# A purse exists only once the player has an inventory: modify_gold refuses
	# for an unregistered id, which is the right answer and not a test bug.
	if not _inv.has_inventory(PLAYER_ID):
		_inv.register_inventory(PLAYER_ID, InventoryComponent.new())
	var funded: bool = bool(_inv.modify_gold(PLAYER_ID, 500))
	_ok("the probe player can be funded", funded)

	# 1. An overflow deposit is REFUSED (not clamped), named, and leaves the
	#    vault untouched. Capacity is the reason even though this player is also
	#    short: the vault cannot take it at any price.
	var refused: bool = _vault.deposit_gold(PLAYER_ID, PERSONAL, limit + 1)
	_ok("an overflow deposit is refused", refused == false)
	_ok("and the refusal is NAMED", str(_vault.last_gold_refusal) == "vault_full",
		"'%s'" % str(_vault.last_gold_refusal))
	var vault_after: Dictionary = _vault.call("_get_vault", PLAYER_ID, PERSONAL)
	_ok("and the vault's gold did not move", int(vault_after.get("gold", 0)) == gold_before,
		"%d -> %d" % [gold_before, int(vault_after.get("gold", 0))])

	# 2. A zero deposit is refused with its own name (it used to reach the same
	#    bare `amount <= 0` return as a full vault, with no reason at all).
	var zero: bool = _vault.deposit_gold(PLAYER_ID, PERSONAL, 0)
	_ok("a zero deposit is refused", zero == false)
	_ok("and that refusal is named", str(_vault.last_gold_refusal) == "nothing_to_deposit",
		"'%s'" % str(_vault.last_gold_refusal))

	# 3. A deposit that fits still works, lands WHOLE, and clears the reason.
	if funded:
		var ok: bool = _vault.deposit_gold(PLAYER_ID, PERSONAL, 500)
		_ok("a deposit that fits is accepted", ok)
		_ok("and it clears the previous refusal", str(_vault.last_gold_refusal) == "",
			"'%s'" % str(_vault.last_gold_refusal))
		var filled: Dictionary = _vault.call("_get_vault", PLAYER_ID, PERSONAL)
		_ok("the whole amount lands (no clamp)",
			int(filled.get("gold", 0)) == gold_before + 500, "%d" % int(filled.get("gold", 0)))

	# 4. A player with no gold is told exactly that, not "vault_full".
	var broke: String = "eco_vault_broke"
	_vault.init_personal_vault(broke)
	if not _inv.has_inventory(broke):
		_inv.register_inventory(broke, InventoryComponent.new())
	_vault.deposit_gold(broke, PERSONAL, 10)
	_ok("an unfunded deposit is refused for the purse, not the vault",
		str(_vault.last_gold_refusal) == "not_enough_gold", "'%s'" % str(_vault.last_gold_refusal))

	# 5. WITHDRAW refuses by name too. It used to return a bare false for a zero
	#    amount, a permission failure, an empty vault and a too-large ask -- four
	#    different problems with four different fixes, one answer.
	_vault.withdraw_gold(PLAYER_ID, PERSONAL, 0)
	_ok("a zero withdrawal is refused", str(_vault.last_gold_refusal) == "nothing_to_withdraw",
		"'%s'" % str(_vault.last_gold_refusal))

	var holding: Dictionary = _vault.call("_get_vault", PLAYER_ID, PERSONAL)
	var in_vault: int = int(holding.get("gold", 0))
	_ok("the vault holds what the deposit put there", in_vault > 0, "%d" % in_vault)

	# 6. Asking for more than the vault holds is REFUSED, named, and moves
	#    nothing -- the partial-withdraw-that-says-success the deposit fix killed.
	var over: bool = _vault.withdraw_gold(PLAYER_ID, PERSONAL, in_vault + 1)
	_ok("an over-large withdrawal is refused", over == false)
	_ok("and it names the vault, not a permission",
		str(_vault.last_gold_refusal) == "not_enough_in_vault",
		"'%s'" % str(_vault.last_gold_refusal))
	var still: Dictionary = _vault.call("_get_vault", PLAYER_ID, PERSONAL)
	_ok("and the vault's gold did not move (no partial withdrawal)",
		int(still.get("gold", 0)) == in_vault, "%d -> %d" % [in_vault, int(still.get("gold", 0))])

	# 7. A withdrawal that fits lands whole, on both sides, and clears the reason.
	var gold_player_before: int = int(_inv.get_gold(PLAYER_ID))
	var took: int = 100
	if in_vault >= took:
		var ok_w: bool = _vault.withdraw_gold(PLAYER_ID, PERSONAL, took)
		_ok("a withdrawal that fits is accepted", ok_w)
		_ok("and it clears the previous refusal", str(_vault.last_gold_refusal) == "",
			"'%s'" % str(_vault.last_gold_refusal))
		var after: Dictionary = _vault.call("_get_vault", PLAYER_ID, PERSONAL)
		_ok("the vault gave up exactly what was asked",
			int(after.get("gold", 0)) == in_vault - took, "%d" % int(after.get("gold", 0)))
		_ok("and the player received exactly that",
			int(_inv.get_gold(PLAYER_ID)) == gold_player_before + took,
			"%d -> %d" % [gold_player_before, int(_inv.get_gold(PLAYER_ID))])

	# 8. The other two names are reachable: a guild vault the player has no
	#    permission in, and a personal vault that does not exist.
	_vault.withdraw_gold(PLAYER_ID, 1, 10)
	_ok("a guild vault without WITHDRAW is withdrawn_locked",
		str(_vault.last_gold_refusal) == "withdraw_locked", "'%s'" % str(_vault.last_gold_refusal))
	_vault.withdraw_gold("eco_vault_nobody", PERSONAL, 10)
	_ok("a vault that does not exist is no_vault",
		str(_vault.last_gold_refusal) == "no_vault", "'%s'" % str(_vault.last_gold_refusal))

	# 9. A guild saved before guild vaults were created with the guild has no
	#    vault row. The Bank's Guild tab must still open the empty vault, not
	#    "No vault is open on this tab": the vault is built on first use from
	#    the guild's own leader, and the guildmaster can deposit into it.
	var gs = root.get_node_or_null("GuildService")
	_ok("GuildService autoload present", gs != null)
	if gs != null and gs.has_method("create_guild"):
		var leader := "eco_vault_gm"
		var gid: String = str(gs.create_guild("Eco Vault Probe", "EVP", leader))
		_ok("the probe guild is created", not gid.is_empty(), gid)
		if not gid.is_empty():
			# Simulate a legacy row: the guild exists, its vault row does not.
			var live: Dictionary = _vault._guild_vaults
			live.erase(gid)
			var opened: Dictionary = _vault.open_vault(leader, 1)
			_ok("a legacy guild opens an empty vault on first use", not opened.is_empty(),
				"size=%s" % str(opened.get("size", 0)))
			var want_size: int = int(record.base_size(1)) if record != null else -1
			_ok("and the vault has the authored guild size",
				want_size > 0 and int(opened.get("size", 0)) == want_size,
				"%d vs %d" % [int(opened.get("size", 0)), want_size])
			_ok("the guildmaster can deposit into the repaired vault",
				bool(_vault.call("_can_deposit", leader, 1)))

	_finish()


func _ok(label: String, cond: bool, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("  ok    %s  %s" % [label, detail])
	else:
		_fail += 1
		print("  FAIL  %s  %s" % [label, detail])


func _finish() -> void:
	print("=== VAULT REFUSAL SUMMARY: %d passed, %d failed ===" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
