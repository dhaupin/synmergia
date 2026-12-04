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
## Exit 0 = all checks pass. Failures print FAIL lines and exit 1.
extends SceneTree

## The enum and the gold cap are SCRIPT constants, not instance properties:
## reading them off the autoload instance aborts at runtime, and a SceneTree
## script that aborts before quit() hangs the runner until its timeout.
const VaultScript = preload("res://core/services/vault_service.gd")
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

	var limit: int = int(VaultScript.PERSONAL_GOLD_LIMIT)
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
