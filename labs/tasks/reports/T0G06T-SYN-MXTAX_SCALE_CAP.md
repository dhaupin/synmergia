# T0G06T-SYN-MXTAX -- SCALE: the client cap is measured, not asserted

Row: `T0G06T-SYN-MXTAX` -- "SCALE: tick budget, client cap, soak and
cross-shard handoff -- measured, not asserted".

## What the row asked

The scale/servers lane's opening row: the per-client tick budget, a hard client
cap, the soak, and cross-shard routing -- each MEASURED, not asserted. The gap
was the cap: `HARNESS_MAX_SEATS = 512` was a round number nothing justified,
and the shard measured a `broadcast_cost` it never turned into a per-client
budget or a cap.

## What shipped

1. **The law** -- `game/core/mesh/client_capacity.gd` (pure, no class_name):
   - `per_client_us(total_us, clients)` -- the quotient.
   - `max_clients(budget_us, per_client_us)` -- how many clients fit one tick's
     budget (0 = "no budget bound"; never < 1 for a positive cost).
   - `fits(clients, per_client_us, budget_us)` -- the same law, inclusive.
   - `effective_cap(budget_us, per_client_us)` -- the quotient clamped to the
     transport's `HARD_CAP` (512), the number a shard honours.
   - `measure_us(iterations, work)` -- times a real unit of work.
2. **The shard measures and reports** -- `game/tests/support/mesh_shard.gd`:
   - Each tick at FULL load (`live_n >= expected`) adds the per-client cost
     (`bundle/live_n + broadcast/visited`, so a deferred slice projects honestly
     to the whole set) to `_bcast_us_per_client_max`. Join-ramp ticks are
     skipped -- a handful of clients divided into fixed overhead reads as a huge
     per-client cost that never recurs at the cap.
   - `SHARD RESULT` now carries `tick_us_per_client_max`, `cap_derived`
     (`effective_cap(50000, measured)`), and `cap_honest` (1 when
     `expected <= cap_derived`).
   - `HARNESS_MAX_SEATS` is `ClientCapacity.HARD_CAP` -- one source, not a 512
     literal beside a 512 literal.
3. **The soak asserts it** -- `scripts/mesh_soak_summary.py`: on every non-stall
   rung, each shard's `expected` client count must fit its OWN measured
   per-client cap, and the `[soak] measured client cap:` line prints the numbers.
4. **The test** -- `game/tests/test_shard_client_capacity.gd` (net set, 23 legs):
   the law arithmetic with negative controls, a REAL measurement of the
   per-client state-row unit, 100 clients fitting 50 ms at the measured cost,
   and a structural check that the shard measures/reports the cap.

## The measurement (2 shards x 100 clients, 200 guests, 10.8 s)

From `/tmp/r_scale_cap2` (`SHARDS=2 CLIENTS_PER_SHARD=100 EVENTS_PER_SEC=100
SECONDS=8 CHURN=1`):

```
SHARD RESULT shard_1 ... tick_p50_us=1700 tick_p99_us=4000 tick_max_us=4089
  tick_over_budget=0 ... tick_us_per_client_max=83 cap_derived=512 cap_honest=1
SHARD RESULT shard_2 ... tick_p50_us=1600 tick_p99_us=3900 tick_max_us=4055
  tick_over_budget=0 ... tick_us_per_client_max=100 cap_derived=500 cap_honest=1
```

Full-load per-client cost is **83-100 us/peer**; `cap_derived` is **500-512**
(the transport clamp) against 100 expected -- honest with headroom. Every tick
is far under the 50 ms budget (p99 4 ms, 0 over 412 ticks), 0 routed dropped,
0 join failures. The soak summary prints and PASSES:

```
[soak] measured client cap: cap_derived=512,500 tick_us_per_client_max=83.0,100.0 expected=100,100
PASS: every shard's client count fits its own measured per-client tick cap
```

The first cut sampled every tick and read 417 us/peer -- a join-ramp artifact
(a 1-client tick's fixed overhead / 1). Gating the sample to full load dropped
it to the real 83-100 us; the cap is only meaningful at its operating point.

## Cross-shard routing

`scripts/mesh_order_probe.sh` (round 12) still PASSES with the change: 2-shard
each receives the other's stream in order 0..N-1 (153/153, 0 dups/gaps), the
single-shard control is the same ordered stream (156/156), and a 500 ms freeze
keeps per-pair order on resume (177/177, 188/188).

## Gates

- `test_shard_client_capacity`: 23 passed, 0 failed (runner: 1 passed, 0 failed).
- `smoke`: 26 passed, 0 failed.
- `net`: 54 passed, 0 failed.
- 2x100 harness: PASS; soak summary: PASS (incl. the new cap leg).
- `mesh_order_probe.sh`: PASS (2-shard, control, 500 ms stall).
- `sh scripts/tasks_gate.sh`: PASS.

## Package finding (reported upstream)

`npx @creadev.org/tasks@0.5.0 <cmd>` runs nothing and exits 0: npm installs the
bin as a symlink named `creadev-tasks`, and `dist/cli.js` only runs when
`process.argv[1]` matches `/cli\.(js|ts)$/`, so the bin path never matches.
`scripts/tasks_gate.sh` resolves the real path and runs `node "$CLI" check`; the
same real-path call is used for `add`/`claim`/`close`/`log`. Filed upstream as `dhaupin/appstruct#133`
(open, `tasks: the npx/bin shim never runs the CLI`).

## Not claimed

The real-internet test stays PENDING; this is a local sandbox receipt. The
30-minute soak is the CI `soak_6x100` rung (T157), unchanged; this row adds the
per-client cap law the soak now asserts, not a new soak length.
