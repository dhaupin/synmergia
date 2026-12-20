# T031-SYN-JQQZA -- Open the guild vault for guilds saved before the vault fix

Task key: T031-SYN-JQQZA

## What was wrong

The last UI pass made `GuildService.create_guild` create a guild vault. A guild
saved before that change had a guild row but no vault row. The Bank's Guild
tab called `VaultService.open_vault(..., GUILD)`, got an empty dictionary, and
showed "No vault is open on this tab."

## What I changed

`game/core/services/vault_service.gd`:

- Added `_ensure_guild_vault(guild_id)` and `_get_guild_leader_id(guild_id)`.
  When a guild has no vault row, the service builds the empty vault from the
  guild's own leader. It uses the same `init_guild_vault` call as a new guild.
- `open_vault` (GUILD) and `_get_vault` (GUILD) now call
  `_ensure_guild_vault` before they read the vault.
- `_has_guild_permission` calls `_ensure_guild_vault` too, so the guildmaster
  of a repaired vault gets the deposit and withdraw permissions the founder
  gets on a new guild.

No guild member or player without a guild gets a vault. A player with no
guild still gets `{}`.

`game/tests/test_economy_vault_refusal.gd`:

- Added a section 9 leg. It creates a guild, removes its vault row to simulate
  a saved legacy guild, then checks:
  - `open_vault` returns the empty vault with the authored 200 slots;
  - the guildmaster can deposit into the repaired vault.

## Checks

- `test_economy_vault_refusal`: 33 passed, 0 failed.
- `test_bank_pane`: 36 passed, 0 failed.
- `test_vault_balance`: passes.
- `test_crafting_trade_pass13`: 67 passed, 0 failed.
- `test_parse_check`: passes.
