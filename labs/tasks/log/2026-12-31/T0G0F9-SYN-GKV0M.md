# T0G0F9-SYN-GKV0M -- EXPERIENCES: the remaining unnamed DictStore sites

**The rule.** Take the sites that own PLAYER state -- a row a player would
notice losing across a restart -- and leave the ones that do not, each with a
reason, so the ratchet number is understood rather than merely lowered.

**Named (12 files / 36 sites).** `player_quests`, `player_achievements`,
`player_waypoints`, `player_skills`, `factions`, `respawn_points`, `death_log`,
`trade_history` (the vendor once-claimed ledger), `player_settings` (the chat
ignore list), `transfers`, `chronicle` (ActsService), `sky_signs`
(SignService). Each declares `STORE_NAME`, reaches its rows through ONE
`_store()` door, and is listed in `DURABLE_STORES` + `STORE_MANIFEST`.

**The defect the naming found.** `SignService._maybe_roll_day()` treated a
first boot as a day flip and cleared + saved the rumor ledgers one frame after
`_load_state()` had loaded them, so a durable `sky_signs` row could never be
read. The row now carries its sky day (`signs:day`); only a DIFFERENT day
clears. Both halves are pinned.

**The receipt.** `test_owned_rows_restart` grows a progress-ledger leg: two
real engine runs (`DurableRestart`, `SYN_DURABLE=1`, a per-run snapshot root),
twelve rows written by process 1 through each service's own persist door and
read back by process 2 through each service's own LOAD door. The bag/vault
negative control still runs in the same test. Fails-first proven by reverting
`quest_service._store()` and `vendor_service._store()` (red), and by reverting
the sky-day condition (red).

**The ratchet.** 46 files / 129 sites -> 34 / 93. `PHANTOM_MANIFEST_MAX` fell
59 -> 51 by measurement. The 34 remaining files are classified in
`labs/tasks/reports/T0G0F9-SYN-GKV0M_UNNAMED_STORES.md`: session/scratch rows
(party, follow, loot, notification, recent players, bout, ferry, thermal, QoS,
`player_lock` -- which MUST NOT be durable), world/frame state (world, zone,
entity, coordinator, cosmic, flywheel, shard, server, market, account rollup),
and the admin/money rows deferred to their own round (ward gate, anticheat,
firewall, security, permissions, auto-response, fairness, premium shop, webhook
payments, trade history, territories).

**Gates.** `smoke` 27/27; `test_durable_stores`, `test_owned_rows_restart`,
`test_world_factions` (its cleanup now erases through the named `factions`
book), plus the quest / achievement / skill-academy / waypoint / faction /
vendor / shop / respawn / death / chat / transfer / premium / acts / mysteries /
daily-quest / sign suites.
