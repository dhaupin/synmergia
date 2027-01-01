### Added

- **A cross-shard handoff is one law, and it is measured under load
  (T0G08A-SYN-P142B).** `CoordinatorService.handoff_player(player, from, to,
  reason)` moves a player's ownership between shards: it NAMES the source it
  expects (so a stale caller cannot move a player another shard now owns),
  refuses a target that is not online (a handoff into a dead shard strands the
  player), and returns every refusal by name -- `empty_ids`, `no_player`,
  `source_mismatch`, `same_shard`, `target_offline` -- with a counted ledger
  (`get_handoff_stats`). The move is one roster row, one count each way, and
  `player_shard_changed` + `player_handoff` + the HLC-stamped
  `player_migration` event; `assign_player_to_shard` routes its MOVE case
  through the same law so the two doors cannot disagree. `test_shard_handoff`
  (net set) pins the landing, all five refusals changing nothing, a stale
  replay refused, monotonic ids, and a route that follows the NEW owner (real
  delivery through the memory bus under two peer identities, with the
  before-handoff route as its control). The mesh harness grew
  `HANDOFF_EVERY_MS`: a rung now hands live roster players between shards
  while the load runs and gates that every move landed, none was refused, and
  the shards' counts still sum to the roster on every tick.

### Changed

- **A lane's run is bounded by measurement, not by hope
  (T0G08A-SYN-P142B).** Measured on the default 4-core/16 GiB/no-swap
  sandbox: a light full-game boot peaks at 267 MiB, the heavy playthrough at
  1901 MiB, and a 6x100-client mesh rung costs 927 MiB in total -- so
  concurrent boots, not the scale harness, are what fills a box, and a full
  sweep at the runner's old width asked for 8 x 1901 MiB = 14.9 GiB.
  `scripts/godot_test_runner.sh` now honours the `JOBS` environment variable
  (the lane rule `JOBS=2 sh ... --set <area>` used to run the 4-wide default
  because only `-j` was read), budgets `MEM_PER_JOB_MB` (2048, the measured
  peak plus headroom) with `MEM_RESERVE_MB` (3072) left for the agent server,
  and keeps the whole `/tmp/syn_*` log set under `LOG_BUDGET_MB` (512) instead
  of only capping each file. `scripts/lane_guard.sh` runs anything that is not
  the runner (harness, export, soak) under the same limits -- RSS wall, disk
  floor, 256 MB file cap, no core dumps, `setsid` group kill, prune/reap --
  and prints the numbers it used. AGENTS.md carries the table and commands.
