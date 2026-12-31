### Fixed

- **A player's bag and vault now survive the client closing
  (T0G06V-SYN-2MJ1T).** `InventoryService` and `VaultService` both built an
  UNNAMED `DictStore`, and the unnamed store is `"default"` -- plain memory on
  a memory backend. So every bag row and every vault row died with the process
  while `BackendFactory.DURABLE_STORES` listed `"inventories"` and `"vaults"`
  as durable names that nothing ever asked for (the round-4 pin list). Both
  services declare a `STORE_NAME` and reach it through one `_store()` door, so
  a memory backend snapshots them and a restart finds them. Measured across two
  real engine runs: gold 4321 and vault 777 read back in the second process;
  the same two rows on `"default"` read back null.

- **The `"equipment"` store name is retired.** Equipment is a FIELD of the
  inventory row (`InventoryComponent.to_dict()` writes `"equipment"`), so a
  store of its own could only ever hold a second copy of it.

### Changed

- **`test_durable_stores` counts the work left.** The durable list's pin shrinks
  from four names to the one legacy door (`"sessions"`), the phantom manifest
  ceiling falls 62 -> 59, and a new leg counts every file under `game/` that
  still builds an unnamed `DictStore` (46 today, 129 sites): the count may fall
  and may not grow. `test_owned_rows_restart` is the two-process receipt.
