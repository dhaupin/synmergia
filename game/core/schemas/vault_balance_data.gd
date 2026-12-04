## VaultBalanceData - vault sizes, caps and expansion prices (#183, from
## labs/data-engine-separation.md sec. 11, candidate 5).
##
## `vault_service.gd` owned the base sizes (personal 100 / guild 200 /
## account 50), the expansion caps (200 / 500), the slots per expansion step
## and the gold per slot. Those are content: a designer retunes the vault's
## economy here, and the service keeps the ALGORITHM -- the 1.5x exponential
## curve and its 10M ceiling stay in code, because that is behavior, not a
## value.
##
## Vault types are mirrored as literals (PERSONAL/GUILD/ACCOUNT = 0/1/2)
## instead of importing the service enum, which would be a schema -> service
## dependency. `test_vault_balance` pins the mirror against
## `VaultService.VaultType`, so a reordered enum fails loudly.
##
## No fallback table: the fields start at 0 and `is_valid()` refuses the
## record, so a missing record makes the service REFUSE the expansion by name
## rather than guess a price.
extends Resource
class_name VaultBalanceData

const DATA_ID: String = "vault_balance"

const VAULT_PERSONAL: int = 0
const VAULT_GUILD: int = 1
const VAULT_ACCOUNT: int = 2

@export var id: String = DATA_ID

## Slots one expansion step hands out, and the gold one slot costs at step 0.
@export var slots_per_step: int = 0
@export var gold_per_slot: int = 0

## Starting sizes (a vault is created at this size).
@export var personal_base_size: int = 0
@export var guild_base_size: int = 0
@export var account_base_size: int = 0

## Expansion ceilings.
@export var personal_max_size: int = 0
@export var guild_max_size: int = 0

static var _current: VaultBalanceData = null


static func install(record: VaultBalanceData) -> bool:
	if record == null or not record.is_valid():
		return false
	_current = record
	return true


static func current() -> VaultBalanceData:
	return _current


## The starting size for a vault type, or -1 when the type is not authored.
func base_size(vault_type: int) -> int:
	match vault_type:
		VAULT_PERSONAL:
			return personal_base_size
		VAULT_GUILD:
			return guild_base_size
		VAULT_ACCOUNT:
			return account_base_size
	return -1


## The expansion ceiling for a vault type, or -1 when the type is not
## authored (ACCOUNT vaults have no expansion).
func max_size(vault_type: int) -> int:
	match vault_type:
		VAULT_PERSONAL:
			return personal_max_size
		VAULT_GUILD:
			return guild_max_size
	return -1


func is_valid() -> bool:
	if slots_per_step <= 0 or gold_per_slot <= 0:
		return false
	if personal_base_size <= 0 or guild_base_size <= 0 or account_base_size <= 0:
		return false
	if personal_max_size < personal_base_size:
		return false
	if guild_max_size < guild_base_size:
		return false
	return true
