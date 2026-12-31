### Fixed

- **Twelve more player-owned rows survive the client closing
  (T0G0F9-SYN-GKV0M).** Quest progress, achievements, waypoints, learned
  skills, faction reputation, karma/revives, death stats and kill streaks, the
  vendor once-claimed ledger, the chat ignore list, the per-account transfer
  ledger, the Concord Chronicle and the sky-sign ledgers all built an UNNAMED
  `DictStore` -- the `"default"` store, which is plain memory on a memory
  backend, so each died with the process. Each service now declares a
  `STORE_NAME`, reaches its rows through one `_store()` door, and the name is
  listed in `DURABLE_STORES` + `STORE_MANIFEST`. Measured across two real engine
  runs (`test_owned_rows_restart`): all twelve rows written by one process read
  back by the next, through each service's own load door.

- **The sky-sign ledgers no longer erase themselves at boot.**
  `SignService._maybe_roll_day()` treated a first boot as a day flip, so it
  cleared `_insights`/`_revealed` and saved the empty ledgers one frame after
  `_load_state()` had loaded them -- a durable `sky_signs` row would have been a
  dead write. The row now carries its sky day (`signs:day`): a same-day reboot
  keeps the ledgers, a next-day reboot rolls them.

### Changed

- **The unnamed-store ratchet falls 46 files -> 34 (129 sites -> 93).**
  `test_durable_stores` pins the file count at 34, and the phantom manifest
  ceiling falls 59 -> 51 by measurement (nine names gained their first
  consumer). The 34 remaining files are classified in
  `labs/tasks/reports/T0G0F9-SYN-GKV0M_UNNAMED_STORES.md`: session/scratch
  rows, world/frame state, and the admin/money rows deferred to their own
  round.
