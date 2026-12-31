## VaultService - Player and Guild vault management
## Handles secure item and gold storage
extends Node

## Runtime autoload lookups (script-mode-safe; the bare identifiers
## fail compile when autoloads are absent -- script mode has no autoloads).
func _inv_svc() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("InventoryService")) if tree and tree.root else null

func _rollup() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("AccountRollup")) if tree and tree.root else null

func _gamelog() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("GameLog")) if tree and tree.root else null

func _eventhub() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("EventHub")) if tree and tree.root else null


## Singleton
static var instance: Node

const DictStore = preload("res://adapters/persistence/dict_store.gd")

const _kv_personal := "vault:personal:"
const _kv_guild := "vault:guild:"
const _kv_account := "vault:account:"

## The named store every vault row lives in (T159-SYN-N168D phase 2). The
## unnamed "default" store is plain memory on a memory backend, so a vault
## written there died with the client process.
const STORE_NAME: String = "vaults"

func _store() -> DictStore:
	return DictStore.new(STORE_NAME)

## Vault types
enum VaultType {
	PERSONAL,     # Individual player vault
	GUILD,        # Guild shared vault
	ACCOUNT       # Cross-character storage
}

## Vault permissions (for guild vaults)
enum Permission {
	VIEW = 1,
	DEPOSIT = 2,
	WITHDRAW = 4,
	MANAGE = 8  # Can modify permissions
}

## Player vaults: player_id -> vault_data
var _personal_vaults: Dictionary = {}

## Guild vaults: guild_id -> vault_data
var _guild_vaults: Dictionary = {}

## Account vaults: account_id -> vault_data
var _account_vaults: Dictionary = {}

## Vault sizes, caps and expansion prices are DATA now (#183):
## `data/balance/vault_balance.tres` owns the base sizes, the ceilings, the
## slots per step and the gold per slot. The 1.5x curve and its ceiling are
## ALGORITHM and stay here.
const VaultBalanceData = preload("res://core/schemas/vault_balance_data.gd")

func _balance():
	return VaultBalanceData.current()

func _base_size(vault_type: int) -> int:
	var b = _balance()
	return b.base_size(vault_type) if b != null else -1

## The gold ceilings are authored in `vault_balance.tres`
## (`personal_gold_limit`, `guild_gold_limit`). These two numbers are the
## FALLBACK for a tree with no usable record -- the vault then caps at exactly
## what it capped at before the move, because a missing record must not become
## an unbounded purse. A record that authors 0 counts as "not authored".
const FALLBACK_PERSONAL_GOLD_LIMIT: int = 999999999
const FALLBACK_GUILD_GOLD_LIMIT: int = 9999999999

## The authored gold ceiling for a vault kind, or the historic fallback when
## the record is absent or does not author one. Never 0: a 0 ceiling would
## refuse every deposit into a vault that worked yesterday.
func _gold_limit(vault_type: int) -> int:
	var b = _balance()
	var authored: int = b.gold_limit(vault_type) if b != null else 0
	if authored > 0:
		return authored
	return FALLBACK_GUILD_GOLD_LIMIT if vault_type == VaultType.GUILD else FALLBACK_PERSONAL_GOLD_LIMIT

func _max_size(vault_type: int) -> int:
	var b = _balance()
	return b.max_size(vault_type) if b != null else -1


## Why the last `deposit_gold` was refused ("" = it was accepted). A full
## vault used to CLAMP the amount and return true, so a caller asking to
## deposit 1,000 was told yes while the player's event said 400. Named
## refusals: "nothing_to_deposit", "vault_full", "not_enough_gold",
## "no_vault", "deposit_locked".
## `withdraw_gold` answers through the SAME field, with its own names:
## "nothing_to_withdraw", "withdraw_locked", "no_vault", "not_enough_in_vault",
## "no_purse" (the vault has it but the player cannot receive it).
var last_gold_refusal: String = ""

## Signals
signal vault_opened(player_id: String, vault_type: VaultType)
signal item_deposited(player_id: String, vault_type: VaultType, item_id: String, quantity: int)
signal item_withdrawn(player_id: String, vault_type: VaultType, item_id: String, quantity: int)
signal gold_deposited(player_id: String, vault_type: VaultType, amount: int)
signal gold_withdrawn(player_id: String, vault_type: VaultType, amount: int)
signal permission_changed(guild_id: String, member_id: String, new_permissions: int)

func _ready() -> void:
	instance = self
	_gamelog().info("VaultService: Ready")

	_load_vaults()

## ============================================================================
## VAULT INITIALIZATION
## ============================================================================

func init_personal_vault(player_id: String) -> void:
	if not _personal_vaults.has(player_id):
		var base: int = _base_size(VaultType.PERSONAL)
		if base < 0:
			_gamelog().warn("VaultService: no vault balance record; refusing to open a personal vault")
			return
		_personal_vaults[player_id] = {
			"type": VaultType.PERSONAL,
			"slots": [],
			"gold": 0,
			"size": base,
			"expanded": false
		}
		_persist_personal(player_id)
	_gamelog().debug("VaultService: Initialized personal vault for %s" % player_id)

func init_guild_vault(guild_id: String, founder_id: String) -> void:
	if not _guild_vaults.has(guild_id):
		var base: int = _base_size(VaultType.GUILD)
		if base < 0:
			_gamelog().warn("VaultService: no vault balance record; refusing to open a guild vault")
			return
		_guild_vaults[guild_id] = {
			"type": VaultType.GUILD,
			"slots": [],
			"gold": 0,
			"size": base,
			"permissions": {},  # member_id -> permissions
			"rank_permissions": {}  # rank -> default permissions
		}
		# Founder gets all permissions
		_grant_guild_permissions(guild_id, founder_id, Permission.VIEW | Permission.DEPOSIT | Permission.WITHDRAW | Permission.MANAGE)
		_persist_guild(guild_id)
	_gamelog().debug("VaultService: Initialized guild vault for %s" % guild_id)

func init_account_vault(account_id: String) -> void:
	if not _account_vaults.has(account_id):
		var base: int = _base_size(VaultType.ACCOUNT)
		if base < 0:
			_gamelog().warn("VaultService: no vault balance record; refusing to open an account vault")
			return
		_account_vaults[account_id] = {
			"type": VaultType.ACCOUNT,
			"slots": [],
			"gold": 0,
			"size": base
		}
		_persist_account(account_id)
	_gamelog().debug("VaultService: Initialized account vault for %s" % account_id)

## ============================================================================
## VAULT ACCESS
## ============================================================================

func open_vault(player_id: String, vault_type: VaultType) -> Dictionary:
	## vault_opened stays un-emitted on purpose: bank_ui opens vaults
	## directly (no vault_opened listener exists anywhere), so an emit
	## here would only convert DEAD to VOID -- recorded in labs/TASKS.md
	## as a designed-unconsumed contract instead.
	match vault_type:
		VaultType.PERSONAL:
			if not _personal_vaults.has(player_id):
				init_personal_vault(player_id)
			return _personal_vaults[player_id].duplicate(true)

		VaultType.GUILD:
			var guild_id := _get_player_guild_id(player_id)
			if not _ensure_guild_vault(guild_id):
				return {}
			return _guild_vaults[guild_id].duplicate(true)

		VaultType.ACCOUNT:
			var account_id := _get_player_account_id(player_id)
			if account_id.is_empty():
				return {}
			if not _account_vaults.has(account_id):
				init_account_vault(account_id)
			return _account_vaults[account_id].duplicate(true)

	return {}

func close_vault(player_id: String, vault_type: VaultType) -> void:
	# Close bookkeeping only: nothing tracks open vault sessions, and
	# the old code emitted vault_opened here (a false unlock signal).
	if _gamelog():
		_gamelog().debug("VaultService: %s closed %s vault" % [player_id, str(vault_type)])

## ============================================================================
## ITEM OPERATIONS
## ============================================================================

func deposit_item(player_id: String, vault_type: VaultType, item_data: Dictionary, quantity: int = 1) -> bool:
	if not _can_deposit(player_id, vault_type):
		_gamelog().warn("VaultService: Player %s cannot deposit to vault type %d" % [player_id, vault_type])
		return false

	var vault: Dictionary = _get_vault(player_id, vault_type)
	if vault.is_empty():
		return false

	# Find existing stack or empty slot
	var item_id: String = item_data.get("id", "")
	var slot_index := _find_stackable_slot(vault, item_id, item_data.get("stack_size", 1))

	if slot_index >= 0:
		# Add to existing stack
		var slot: Dictionary = vault.slots[slot_index]
		slot.quantity = mini(slot.quantity + quantity, item_data.get("stack_size", 1))
	else:
		# Find empty slot
		slot_index = _find_empty_slot(vault)
		if slot_index < 0:
			_gamelog().warn("VaultService: Vault is full")
			return false

		# Create new slot
		vault.slots[slot_index] = {
			"id": item_id,
			"quantity": quantity,
			"data": item_data
		}

	# Sync back to storage
	_persist_vault(player_id, vault_type)

	item_deposited.emit(player_id, vault_type, item_id, quantity)
	_gamelog().debug("VaultService: %s deposited %d x %s" % [player_id, quantity, item_id])
	return true

func withdraw_item(player_id: String, vault_type: VaultType, slot_index: int, quantity: int = 1) -> Dictionary:
	if not _can_withdraw(player_id, vault_type):
		_gamelog().warn("VaultService: Player %s cannot withdraw from vault type %d" % [player_id, vault_type])
		return {}

	var vault: Dictionary = _get_vault(player_id, vault_type)
	if vault.is_empty() or slot_index < 0 or slot_index >= vault.slots.size():
		return {}

	var slot: Dictionary = vault.slots[slot_index]
	if slot.is_empty():
		return {}

	var item_id: String = slot.get("id", "")
	var available: int = slot.get("quantity", 1)
	var to_withdraw := mini(quantity, available)

	if to_withdraw >= available:
		# Full stack
		vault.slots[slot_index] = {}
	else:
		# Partial
		slot.quantity -= to_withdraw

	# Sync back
	_persist_vault(player_id, vault_type)

	item_withdrawn.emit(player_id, vault_type, item_id, to_withdraw)
	_gamelog().debug("VaultService: %s withdrew %d x %s" % [player_id, to_withdraw, item_id])

	return {
		"id": item_id,
		"quantity": to_withdraw,
		"data": slot.get("data", {})
	}

func move_item(from_vault: VaultType, to_vault: VaultType, player_id: String, from_slot: int, to_slot: int, quantity: int = 1) -> bool:
	# Withdraw from source
	var item := withdraw_item(player_id, from_vault, from_slot, quantity)
	if item.is_empty():
		return false

	# Deposit to destination
	if not deposit_item(player_id, to_vault, item, item.get("quantity", 1)):
		# Rollback - deposit back to source
		deposit_item(player_id, from_vault, item, item.get("quantity", 1))
		return false

	return true

## ============================================================================
## GOLD OPERATIONS
## ============================================================================

func deposit_gold(player_id: String, vault_type: VaultType, amount: int) -> bool:
	last_gold_refusal = ""
	if amount <= 0:
		last_gold_refusal = "nothing_to_deposit"
		return false
	if not _can_deposit(player_id, vault_type):
		last_gold_refusal = "deposit_locked"
		return false

	var limit: int = _gold_limit(vault_type)
	var vault: Dictionary = _get_vault(player_id, vault_type)
	if vault.is_empty():
		last_gold_refusal = "no_vault"
		return false

	# CAPACITY before the purse: "the vault cannot take this" (expand it) and
	# "you do not have this" (earn it) are different answers, and the old code
	# answered NEITHER -- it clamped the request and reported success.
	if int(vault.gold) + amount > limit:
		last_gold_refusal = "vault_full"
		return false

	if amount > 0 and not _player_can_afford(player_id, amount):
		last_gold_refusal = "not_enough_gold"
		return false

	# Deduct from player
	if not _deduct_player_gold(player_id, amount):
		return false

	vault.gold += amount
	_persist_vault(player_id, vault_type)

	gold_deposited.emit(player_id, vault_type, amount)
	_gamelog().debug("VaultService: %s deposited %d gold" % [player_id, amount])
	return true

func withdraw_gold(player_id: String, vault_type: VaultType, amount: int) -> bool:
	last_gold_refusal = ""
	if amount <= 0:
		last_gold_refusal = "nothing_to_withdraw"
		return false
	if not _can_withdraw(player_id, vault_type):
		last_gold_refusal = "withdraw_locked"
		return false

	var vault: Dictionary = _get_vault(player_id, vault_type)
	if vault.is_empty():
		last_gold_refusal = "no_vault"
		return false

	# The vault's purse first, then the player's: "the vault does not hold this"
	# and "the player cannot receive it" are different answers with different
	# fixes, and the old body answered neither -- it returned false with no
	# reason at all, which is indistinguishable from a permission failure.
	if int(vault.gold) < amount:
		last_gold_refusal = "not_enough_in_vault"
		return false
	if not _inv_svc() or not _inv_svc().has_method("modify_gold"):
		last_gold_refusal = "no_purse"
		return false

	# Add to player
	if not _add_player_gold(player_id, amount):
		last_gold_refusal = "no_purse"
		return false

	vault.gold -= amount
	_persist_vault(player_id, vault_type)

	gold_withdrawn.emit(player_id, vault_type, amount)
	_gamelog().debug("VaultService: %s withdrew %d gold" % [player_id, amount])
	return true

## ============================================================================
## GUILD VAULT PERMISSIONS
## ============================================================================

func _grant_guild_permissions(guild_id: String, member_id: String, permissions: int) -> void:
	if not _guild_vaults.has(guild_id):
		return
	_guild_vaults[guild_id].permissions[member_id] = permissions
	_persist_guild(guild_id)

func set_member_permission(guild_id: String, manager_id: String, member_id: String, permissions: int) -> bool:
	# Check if manager has MANAGE permission
	if not _has_guild_permission(guild_id, manager_id, Permission.MANAGE):
		return false

	_grant_guild_permissions(guild_id, member_id, permissions)
	permission_changed.emit(guild_id, member_id, permissions)
	return true

func _has_guild_permission(guild_id: String, member_id: String, permission: int) -> bool:
	if not _ensure_guild_vault(guild_id):
		return false

	var perms: int = _guild_vaults[guild_id].permissions.get(member_id, 0)
	return (perms & permission) == permission

func _can_deposit(player_id: String, vault_type: VaultType) -> bool:
	match vault_type:
		VaultType.PERSONAL:
			return true
		VaultType.GUILD:
			return _has_guild_permission(_get_player_guild_id(player_id), player_id, Permission.DEPOSIT)
		VaultType.ACCOUNT:
			return true
	return false

func _can_withdraw(player_id: String, vault_type: VaultType) -> bool:
	match vault_type:
		VaultType.PERSONAL:
			return true
		VaultType.GUILD:
			return _has_guild_permission(_get_player_guild_id(player_id), player_id, Permission.WITHDRAW)
		VaultType.ACCOUNT:
			return true
	return false

## ============================================================================
## VAULT EXPANSION
## ============================================================================

## The expansion LAW, not content: each step costs 50% more than the last,
## and no step ever asks for more than ten million gold. The base price and
## the step size are the record's (`gold_per_slot`, `slots_per_step`).
const EXPANSION_GROWTH: float = 1.5
const EXPANSION_GOLD_CEILING: int = 10000000

signal vault_expanded(player_id: String, vault_type: VaultType, new_size: int)

func expand_vault(player_id: String, vault_type: VaultType, slots: int) -> bool:
	var vault: Dictionary = _get_vault(player_id, vault_type)
	if vault.is_empty():
		return false

	# Calculate cost
	var cost: Dictionary = get_expansion_cost(vault_type, vault.get("size", 0))
	var gold_cost: int = cost.get("gold") if cost.has("gold") else 0
	if gold_cost < 0:
		# No record (or no authored ceiling for this type): REFUSE by name
		# rather than expand at a guessed price (#183).
		_gamelog().warn("VaultService: refusing %s expansion for %s (no vault balance record)" % [VaultType.keys()[vault_type], player_id])
		return false

	# Check if player can afford it
	if gold_cost > 0:
		var player_gold: int = _inv_svc().get_gold(player_id) if _inv_svc() else 0
		if player_gold < gold_cost:
			_gamelog().warn("VaultService: Player %s cannot afford expansion (%d gold needed, %d owned)" % [player_id, gold_cost, player_gold])
			return false

		# Deduct gold
		if _inv_svc() and not _inv_svc().modify_gold(player_id, -gold_cost):
			_gamelog().warn("VaultService: Failed to deduct gold from player %s" % player_id)
			return false

	# Maximum expansion limits (the record's ceiling for this vault type)
	var max_size: int = _max_size(vault_type)
	var current_size: int = int(vault.get("size", _base_size(vault_type)))
	if max_size < 0:
		if gold_cost > 0 and _inv_svc():
			_inv_svc().modify_gold(player_id, gold_cost)
		_gamelog().warn("VaultService: refusing %s expansion for %s (no authored ceiling)" % [VaultType.keys()[vault_type], player_id])
		return false

	if current_size + slots > max_size:
		# Refund if can't expand to requested amount
		if gold_cost > 0 and _inv_svc():
			_inv_svc().modify_gold(player_id, gold_cost)
		return false

	# Expand vault
	vault.size = current_size + slots
	vault.expanded = true
	_persist_vault(player_id, vault_type)

	vault_expanded.emit(player_id, vault_type, vault.size)
	_gamelog().info("VaultService: Player %s expanded vault to %d slots for %d gold" % [player_id, vault.size, gold_cost])
	return true

func get_expansion_cost(vault_type: VaultType, current_size: int) -> Dictionary:
	var b = _balance()
	if b == null:
		# A missing record is a NAMED REFUSAL, never a guessed price.
		return {"gold": -1, "premium": 0, "slots_offered": 0, "next_size": current_size, "refused": true}
	var base_size: int = b.base_size(vault_type)
	var max_size: int = b.max_size(vault_type)
	var step: int = int(b.slots_per_step)
	if base_size < 0 or max_size < 0 or step <= 0:
		return {"gold": -1, "premium": 0, "slots_offered": 0, "next_size": current_size, "refused": true}

	# Each expansion step adds `step` slots and costs
	# base * (1.5 ^ steps taken so far); the ceiling is absolute.
	var expansion_count: int = maxi(0, (current_size - base_size) / step)
	var base_gold_cost: int = int(b.gold_per_slot) * step
	var gold_cost: float = base_gold_cost * pow(EXPANSION_GROWTH, expansion_count)
	gold_cost = mini(gold_cost, float(EXPANSION_GOLD_CEILING))

	return {
		"gold": int(gold_cost),
		"premium": 0,
		"slots_offered": step,
		"next_size": mini(current_size + step, max_size)
	}

## ============================================================================
## HELPERS
## ============================================================================

func _get_vault(player_id: String, vault_type: VaultType) -> Dictionary:
	match vault_type:
		VaultType.PERSONAL:
			return _personal_vaults.get(player_id, {})
		VaultType.GUILD:
			var guild_id := _get_player_guild_id(player_id)
			if not _ensure_guild_vault(guild_id):
				return {}
			return _guild_vaults.get(guild_id, {})
		VaultType.ACCOUNT:
			var account_id := _get_player_account_id(player_id)
			return _account_vaults.get(account_id, {})
	return {}

func _sync_vault(player_id: String, vault_type: VaultType, vault: Dictionary) -> void:
	_persist_vault(player_id, vault_type)

func _persist_vault(player_id: String, vault_type: VaultType) -> void:
	match vault_type:
		VaultType.PERSONAL:
			_persist_personal(player_id)
		VaultType.GUILD:
			var guild_id := _get_player_guild_id(player_id)
			if not guild_id.is_empty():
				_persist_guild(guild_id)
		VaultType.ACCOUNT:
			var account_id := _get_player_account_id(player_id)
			if not account_id.is_empty():
				_persist_account(account_id)

func _persist_personal(player_id: String) -> void:
	var store := _store()
	var key := _kv_personal + player_id
	if _personal_vaults.has(player_id) and not _personal_vaults[player_id].is_empty():
		store.set_value(key, _personal_vaults[player_id])
	else:
		store.erase(key)

func _persist_guild(guild_id: String) -> void:
	var store := _store()
	var key := _kv_guild + guild_id
	if _guild_vaults.has(guild_id) and not _guild_vaults[guild_id].is_empty():
		store.set_value(key, _guild_vaults[guild_id])
	else:
		store.erase(key)

func _persist_account(account_id: String) -> void:
	var store := _store()
	var key := _kv_account + account_id
	if _account_vaults.has(account_id) and not _account_vaults[account_id].is_empty():
		store.set_value(key, _account_vaults[account_id])
	else:
		store.erase(key)
	if _rollup():
		_rollup().on_account_vault_changed(account_id)

func _load_vaults() -> void:
	var store := _store()
	var keys := store.all_keys()
	var personal_keys: Array = []
	var guild_keys: Array = []
	var account_keys: Array = []
	for key in keys:
		if key.begins_with(_kv_personal):
			personal_keys.append(key)
		elif key.begins_with(_kv_guild):
			guild_keys.append(key)
		elif key.begins_with(_kv_account):
			account_keys.append(key)

	if not personal_keys.is_empty():
		var personal_results: Dictionary = store.get_many(personal_keys)
		for key in personal_keys:
			var player_id: String = key.substr(_kv_personal.length())
			var data = personal_results.get(key)
			if data:
				_personal_vaults[player_id] = data

	if not guild_keys.is_empty():
		var guild_results: Dictionary = store.get_many(guild_keys)
		for key in guild_keys:
			var guild_id: String = key.substr(_kv_guild.length())
			var data: Dictionary = guild_results.get(key, {})
			if data:
				_guild_vaults[guild_id] = data

	if not account_keys.is_empty():
		var account_results: Dictionary = store.get_many(account_keys)
		for key in account_keys:
			var account_id: String = key.substr(_kv_account.length())
			var data: Dictionary = account_results.get(key, {})
			if data:
				_account_vaults[account_id] = data

func _find_empty_slot(vault: Dictionary) -> int:
	var slots: Array = vault.get("slots", [])
	for i in range(slots.size()):
		if slots[i].is_empty():
			return i
	if slots.size() < vault.get("size", 100):
		slots.append({})
		return slots.size() - 1
	return -1

func _find_stackable_slot(vault: Dictionary, item_id: String, max_stack: int) -> int:
	var slots: Array = vault.get("slots", [])
	for i in range(slots.size()):
		var slot: Dictionary = slots[i]
		if not slot.is_empty() and slot.get("id") == item_id:
			if slot.get("quantity", 1) < max_stack:
				return i
	return -1

## A sibling autoload, resolved off the tree: the bare identifiers below
## fail to COMPILE in --script tests (the trap vendor_service documents),
## found by test_vault_balance.
func _sibling(autoload_name: String) -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath(autoload_name)) if tree and tree.root else null

func _get_player_guild_id(player_id: String) -> String:
	var gs = _sibling("GuildService")
	if gs != null and gs.has_method("get_player_guild"):
		var guild: Dictionary = gs.get_player_guild(player_id)
		return str(guild.get("id", ""))
	return ""

## A guild saved before guild vaults were created with the guild has no vault
## row. Build the empty vault on first use from the guild's own leader, so the
## Bank's Guild tab opens it instead of "No vault is open on this tab".
func _ensure_guild_vault(guild_id: String) -> bool:
	if guild_id.is_empty():
		return false
	if _guild_vaults.has(guild_id):
		return true
	var founder_id := _get_guild_leader_id(guild_id)
	if founder_id.is_empty():
		return false
	init_guild_vault(guild_id, founder_id)
	return _guild_vaults.has(guild_id)

func _get_guild_leader_id(guild_id: String) -> String:
	var gs = _sibling("GuildService")
	if gs == null or not gs.has_method("get_guild"):
		return ""
	var guild: Dictionary = gs.get_guild(guild_id)
	if guild.is_empty():
		return ""
	var leader_id := str(guild.get("leader_id", ""))
	if not leader_id.is_empty():
		return leader_id
	var members = guild.get("members", [])
	if members is Array and not members.is_empty() and members[0] is Dictionary:
		return str((members[0] as Dictionary).get("id", ""))
	return ""

func _get_player_account_id(player_id: String) -> String:
	var acct = _sibling("AccountService")
	if acct != null and acct.has_method("get_account_by_character"):
		var account: Dictionary = acct.get_account_by_character(player_id)
		return str(account.get("id", ""))
	return ""

## True when the player's purse covers `amount`. A service that cannot see the
## inventory refuses rather than guessing (the deposit then fails as
## `not_enough_gold`, which is still a named answer).
func _player_can_afford(player_id: String, amount: int) -> bool:
	if not _inv_svc():
		return false
	if not _inv_svc().has_method("get_gold"):
		return true
	return int(_inv_svc().get_gold(player_id)) >= amount


func _deduct_player_gold(player_id: String, amount: int) -> bool:
	if not _inv_svc():
		_gamelog().warn("VaultService: _inv_svc() not available for gold deduction")
		return false
	return _inv_svc().modify_gold(player_id, -amount)
func _add_player_gold(player_id: String, amount: int) -> bool:
	if not _inv_svc():
		_gamelog().warn("VaultService: _inv_svc() not available for gold addition")
		return false
	return _inv_svc().modify_gold(player_id, amount)


func persist_all() -> void:
	var store := _store()
	var entries: Dictionary = {}
	for player_id in _personal_vaults.keys():
		if _personal_vaults[player_id]:
			entries[_kv_personal + player_id] = _personal_vaults[player_id]
	for guild_id in _guild_vaults.keys():
		if _guild_vaults[guild_id] and not _guild_vaults[guild_id].is_empty():
			entries[_kv_guild + guild_id] = _guild_vaults[guild_id]
	for account_id in _account_vaults.keys():
		if _account_vaults[account_id] and not _account_vaults[account_id].is_empty():
			entries[_kv_account + account_id] = _account_vaults[account_id]
	if not entries.is_empty():
		store.set_batch(entries)


## ============================================================================
## PUBLIC API
## ============================================================================

static func singleton() -> VaultService:
	return instance

func get_vault_info(player_id: String, vault_type: VaultType) -> Dictionary:
	var vault := _get_vault(player_id, vault_type)
	if vault.is_empty():
		return {}
	return {
		"size": vault.get("size", 0),
		"used_slots": _count_used_slots(vault),
		"gold": vault.get("gold", 0)
	}

func _count_used_slots(vault: Dictionary) -> int:
	var count := 0
	for slot in vault.get("slots", []):
		if not slot.is_empty():
			count += 1
	return count
