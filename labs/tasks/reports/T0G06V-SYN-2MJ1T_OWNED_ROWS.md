# T0G06V-SYN-2MJ1T -- the rows a player owns survive a close

Experiences round 5: housing and mail already had their named stores (round 4, T159); the two rows a player notices first were still on the
unnamed store, and the round-4 board recorded that as the open half.

## The bug, measured

`DictStore.new()` with no name is the `"default"` store, and `BackendFactory`
registers `"default"` with the chosen backend -- for `STORAGE_BACKEND=memory`
that is plain memory. A memory store does not cross a process boundary, which
is what closing a browser tab is.

- `InventoryService` built `DictStore.new()` at three persistence doors
  (`_load_inventories`, `_persist_inventory`, `persist_all_inventories`).
- `VaultService` built it at five (`_persist_personal`, `_persist_guild`,
  `_persist_account`, `_load_vaults`, `persist_all`).
- `DURABLE_STORES` listed `"inventories"`, `"vaults"` and `"equipment"`, and
  none of the three had a consumer -- they were three of the four names the
  round-4 gate pinned as "declared durable, nothing asks for them".

## What changed

1. `InventoryService.STORE_NAME = "inventories"` and
   `VaultService.STORE_NAME = "vaults"`, each reached through ONE
   `_store() -> DictStore` (the shape `MailService` and `HousingService`
   already use). Every door now goes through it; neither file builds an
   unnamed store any more.
2. `"equipment"` is retired from `DURABLE_STORES` and from `STORE_MANIFEST`.
   Equipment is a field of the inventory row (`InventoryComponent.to_dict()`
   writes `"equipment"`), so the store name promised a second, empty book.
3. The gate grew a ratchet: files under `game/` that still build an unnamed
   `DictStore` are counted (46 files, 129 sites today). The count may fall and
   may not grow, so the remaining services are visible work instead of an
   invisible default.

## The receipt (`test_owned_rows_restart.gd`)

Two real engine runs, `SYN_DURABLE=1` and a per-run `SYN_SNAPSHOT_ROOT`:

| leg | process | answer |
| --- | --- | --- |
| write | 11707 | bag 4321 gold, personal vault 777 gold, both snapshots on |
| read | 11727 | bag found, 4321 gold; vault found, 777 gold |
| control write | child | `"default"` snapshots off |
| control read | child | both rows absent |

Fails-first, proven: reverting `InventoryService._store()` to
`DictStore.new()` turns the read leg red (and the two source legs with it);
the file was restored and the suite re-run green.

## Gates run

- `test_owned_rows_restart` PASS (both processes, control included).
- `test_durable_stores` PASS -- 11 durable names, 70 manifest keys, one pinned
  unconsumed name (`"sessions"`), 59 phantoms, 46 unnamed-store files.
- `--set smoke --set economy` PASS: 78 tests, 0 failed (mail, housing,
  durable stores, inventory, vault, black market).
- `test_account_rollup`, `test_economy_vault_refusal`, `test_offline_persistence`
  PASS.
- `--lint-sets` PASS (852 names declared, 911 runnable tests, 59 pinned).
- `sh scripts/tasks_gate.sh` PASS.

## Not this round

The other 46 files with an unnamed store (chat history, loot, follow, vendor,
faction rows, ...) are counted by the new ratchet; naming each one is a
decision about whether its rows are reload-durable, so they stay separate rows
rather than a drive-by sweep. On a `STORAGE_BACKEND=postgres` deployment the
rename starts a fresh key namespace (`inventories:` / `vaults:` instead of the
shared `default`); the project is pre-launch, so no migration shim ships with
this change.
