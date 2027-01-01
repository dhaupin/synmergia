# T0G08A-SYN-P142B -- SCALE: cross-shard handoff and a real long 100-client soak

Row: `T0G08A-SYN-P142B` -- "SCALE: cross-shard handoff and a real long
100-client soak".

## What the row asked

Two things the scale lane had never done together: a player's ownership moving
between shards as a LAW (not a test-only map write), and a 100-client rung held
long enough that a leak or a drift would show. The round that took the row also
lost three sandboxes, so the first half of the work was proving what a box
actually costs -- the budgets are in `AGENTS.md` ("Lane budgets").

## What shipped

1. **The handoff law** -- `CoordinatorService.handoff_player(player, from, to,
   reason)` in `game/core/services/coordinator_service.gd`:
   - The caller NAMES the source it expects. A stale caller (a shard that
     thinks it still owns the player) is refused by name, so a move can never
     apply twice.
   - The target must be online: a handoff into a dead shard would strand the
     player on a shard that will never accept them.
   - Refusals are named and counted (`empty_ids`, `no_player`,
     `source_mismatch`, `same_shard`, `target_offline`), read back through
     `get_handoff_stats()`.
   - The move itself is `_handoff_move`: ONE roster row, one count each way,
     `player_shard_changed` + `player_handoff` + the HLC-stamped
     `player_migration` event, with monotonic handoff ids.
   - `assign_player_to_shard` routes its MOVE case through the same law, so the
     two doors cannot disagree about the counts or the events (the second door
     is the defect this removes).
2. **The unit gate** -- `game/tests/test_shard_handoff.gd` (net set, 28 legs)
   on the real coordinator: the landing, all five refusals changing nothing, a
   stale replay refused, monotonic ids, and a route that FOLLOWS the new owner.
   The route legs are real deliveries: two `MemoryShardBus` peer identities
   (self ids `shard_a` / `shard_b`, the coordinator's own id is `shard_1`)
   share the process store, so `publish` fans out for real -- the memory bus
   skips the PUBLISHER, which is exactly why a single-identity test saw nothing.
3. **The load gate** -- `HANDOFF_EVERY_MS` on `scripts/mesh_scale_harness.sh`
   drives `--handoff_every_ms` in `game/tests/support/mesh_coordinator.gd`: the
   coordinator hands one live roster player to another online shard every N ms
   while the rung runs. New gates: every move landed, none refused, ids
   monotonic, and the shards' `player_count` sum equals the roster's own size on
   EVERY tick (a per-tick invariant, not an end-of-run reading -- the shards
   unregister before the coordinator prints RESULT, so the end sum is 0 and the
   first version of this gate passed vacuously).
4. **The cross-shard traffic gate learned the handoff case.** It used to demand
   `foreign == received`; a handed player can legitimately be owned by the shard
   that emits for them, so on a handoff rung it now demands the stream be fully
   accounted for (`foreign + same_source == received`), real cross-shard traffic
   (`foreign > 0`), and traffic on every shard. The strict law still holds on
   rungs that do not hand off.

## The receipt (2027-01-01, default cloud sandbox: 4 cores, 15.99 GiB, no swap)

**Rung 1 -- the handoff rung, 100 real clients, 30 s, a move every second**

```
[meshscale] config: shards=2 clients_per_shard=50 total_real_clients=100
                    seconds=30 churn=0 handoff_every_ms=1000
PASS: the coordinator handed live players between shards at load (handoff_ok=30)
PASS: no handoff was refused at load (handoff_refused=0)
PASS: handoff ids are monotonic across the run (last_id=30)
PASS: every player stayed counted exactly once across the shards on every tick
      (mismatch_ticks=0 sum_peak=100 roster_peak=100)
PASS: the routed stream stayed fully accounted for under live handoffs
      (foreign=5975 same_source=15 received=5990 per-shard=2980,3010)
MESH SCALE HARNESS: PASS          wall 35 s, peak RSS 453 MiB
```

**Rung 2 -- the long soak: 100 real clients held for 600 s, a handoff every 2 s**

```
[meshscale] target: total_real_clients=100 events_per_sec_per_shard=100
                    events_target_for_run=120000 handoff_every_ms=2000
[meshscale] handoff: enabled=on every_ms=2000 ok=300 refused=0 last_id=300
                     roster_sum_peak=100 mismatch_ticks=0
[meshscale] seats/routing: client_joins=100 client_failures=0 shards_seen=2
                    roster_peak=100 emitted=119990 coordinator_routed=119990
                    dropped=0 by_player=59996 by_shard=59994 received=119990
                    foreign=119690 same_source=300 batch_max=105
[meshscale] coordinator tick_us: p50=500 p99=800 max=1269 over_budget=0/12054
[meshscale] coordinator route-tick_us: p50=500 p99=800 max=1158
                    over_budget=0/12000 budget_us=50000
[meshscale] coordinator phase_max_us: ingest=899 poll=88 route=403 publish=682
[meshscale] shards tick_us: p50_max=2500 p99_max=3700 max=6683
                    over_budget_total=0/24090
[meshscale] guests: joins=100 leaves=100 failures=0 join_p99_ms_max=120.0
[meshscale] memory: coordinator_rss_kb=114392 shards_rss_kb_sum=228912
                    guests_rss_kb_sum=103744 total_rss_kb=447048
                    per_client_kb=4470.5 broker_rss_kb=12720
[meshscale] engine_noise: invalid_target_peer=0 unable_to_send_packet=0 total=0
MESH SCALE HARNESS: PASS
```

**Re-run on the shipped build** (after the autoload-closure trim, which
rewrote the refusal ladder): the same two rungs were run again, not assumed --
rung 1 `handoff_ok=30 refused=0 PASS` (35 s, 452 MiB), rung 2 `handoff_ok=300
refused=0 mismatch_ticks=0 PASS`, 119,990 routed / 0 dropped, coordinator tick
p99 800 us (max 2,052 us, 0/12,054 over budget), shard p99 3.6 ms (0/24,089
over), memory 447,320 KB total / 4,473 KB per client. The numbers barely moved,
which is the point of quoting both.

**The rung that does NOT hand off still enforces the strict law**: 6 shards x
100 clients, `HANDOFF_EVERY_MS=0`, `foreign=17920 received=17920` across
`2985,2985,2985,2990,2990,2985` -- PASS in 36 s (920 MiB).

**Drift over the ten minutes** (sampled `COORDINATOR MEM` / `SHARD MEM` lines,
first sample at t=0, last at t=315155 ms and again at the end):

| process | t=0 | t=315 s | end | drift |
|---|---|---|---|---|
| coordinator | 114,328 KB | 114,392 KB | 114,392 KB | **+64 KB** |
| shard 1 (50 live) | 114,172 KB | 114,300 KB | flat | **+128 KB** |
| shard 2 (50 live) | 114,484 KB | 114,612 KB | flat | **+128 KB** |

300 handoffs, 119,990 routed events, 0 dropped, 0 engine noise, and the tick
p99 never left the microsecond range (coordinator 800 us against a 50 ms
budget; shards 3.7 ms against the same). Memory is flat because nothing
accumulates: the roster is 100 rows before and after, and a handoff is a move
between two shards' counts, not a second row.

## The lane budgets this round needed (measured, not guessed)

| thing | measured peak RSS |
|---|---|
| light full-game boot (`test_ui_theme`) | 267 MiB |
| heavy playthrough (`play_vertical_slice`) | 1901 MiB |
| this 100-client soak (5 processes) | 447 MiB total |
| a full `--all` sweep at the runner's old width | 8 x 1901 MiB = **14.9 GiB** on a 15.99 GiB box |

The scale harness was never the killer. `scripts/godot_test_runner.sh` ignored
`JOBS` in the environment (only `-j` was read), so the lane rule "`JOBS=2 sh
scripts/godot_test_runner.sh --set <area>`" silently ran 4-wide, and its
per-worker figure (1536 MiB) was BELOW the measured 1901 MiB peak. Both are
fixed, the log set has an aggregate budget (`LOG_BUDGET_MB`, 512 MiB), and
`scripts/lane_guard.sh` runs everything that is not the runner under an RSS
wall, a disk floor, a 256 MB file cap, no core dumps and a group kill.

## The autoload compile-closure ceiling (a budget this law had to fit)

`test_autoload_audit` pins the autoload preload closure (every line the engine
compiles before the first frame). The handoff law first pushed it to
**129,044** against a 129,000 ceiling and `--set smoke` went red. The gate was
right, and the first fix was to FIT: one-line returns, compact ledger dicts, and
the "why" in this report and in AGENTS.md rather than in the source, landing at
**128,998**. The ceiling then moved to 129,100 with its reason written beside
it (#548, another lane, on cairn), so the closure now has 102 lines of margin.
Both halves are correct: the ceiling may follow a real feature's measured cost,
but never by enough to swallow a screen -- T097's lever for a rare-path script
is `load()` at first use, not a bigger number.

## Gates run

- `test_shard_handoff` -- 28/0. Fails-first proven: disabling the source and
  target-online checks reds six legs, including the stale-replay leg.
- `test_autoload_audit` -- 13/0, closure 128,998 <= 129,000.
- `--set smoke` at `JOBS=2` -- 27/27 PASS, 156 s.
- `--set net` at `JOBS=2` -- 55/55 PASS, 173 s on the shipped build (180 s
  before the trim); the runner printed `55 tests, 2 jobs`, so the knob is live.
- `--lint-sets` -- 875 names declared, 924 runnable, 49 pinned, OK.
- `SHARDS=2 CLIENTS_PER_SHARD=50 HANDOFF_EVERY_MS=1000 SECONDS=30` -- PASS.
- `SHARDS=2 CLIENTS_PER_SHARD=50 HANDOFF_EVERY_MS=2000 SECONDS=600` -- PASS.

## What is still not proven

A handoff moves ROSTER ownership; it does not move a client's socket. The
player's connection still belongs to the shard they joined, so the routed
stream follows the new owner while the session does not. That is the next
row's question (a real seat migration needs the transport to hand over a peer),
and the harness says so rather than implying otherwise: `same_source=300`
events in the soak are exactly the handed players' traffic returning to the
shard that still holds their socket.
