# T151-SYN-16B6T -- net scale round 12: 10,000 clients reached, cross-shard order proven

Round 11 closed the coordinator over-tick on 4 cores and routed 5,000 packed
clients with 0 dropped. Round 12 pushes the same rig one rung further (100 x
100 = 10,000 clients) and proves the thing 5,000 clients only implies: that two
clients on different shards see the same ordered event stream, with nothing
duplicated, reordered or lost, and that the order survives a 500 ms shard stall.

All numbers below are measured on this 4-core / 15 GiB box. Nothing was re-tuned
or weakened to pass; where 10,000 does not clear a gate, that is reported as the
ceiling, not massaged.

## Headline

- **10,000 clients (100 shards x 100) is REACHED**: 10,000 seats, 0 join
  failures, up to 92,620 events routed with **0 dropped** (real cross-shard),
  1.44-1.98 GB total (144-198 KB per client). **Every coordinator and shard tick
  stays under 50 ms** at the packed SPP=20 layout (coordinator max 38.7 ms,
  shard max 30.3 ms, 0 over across 685 coordinator and 24,966 shard ticks).
- **But the full 10,000 events/s (1 event per seat per second) is NOT reachable
  on 4 cores in the packed profile.** The packed processes broadcast to their
  clients and emit route requests from the same 50 ms tick; at 10,000 clients
  the broadcast defers emit, so the sustained route rate is ~3,100-4,700
  events/s (31-47% of nominal). The rung therefore cannot also clear the
  "routed >= 40% of nominal" gate at the same time as the "0 ticks over 50 ms"
  gate. **The wall is CPU, not memory, sockets or fd** (1.44-1.98 GB of 15 GB;
  fd limit 1,048,576; the broker and shards open no extra sockets).
- **Largest rung that passes every gate on this box: 5,000 clients** (round 11's
  50 x 100 at 5,000 events/s). 10,000 is a manual diagnostic, wired but off by
  default (`RUN_SCALE100=0`), because on 4 cores it reports the ceiling.
- **Cross-shard correctness PASSES** at every size it was run: per-pair ordered,
  lossless, duplicate-free delivery across two shards, identical to the
  single-shard control, and order kept across a 500 ms coordinator + shard
  freeze.

The Cloudflare Pages check is red on this head; it is red on `cairn`'s own
mount-model commits (`0992e745`, `a242780`) too and belongs to the web-build
lane. It is out of scope here and untouched.

## 1. The 10,000-client (100 x 100) rung

Reproduce (logs kept; the run is ~2-3 min including the packed-shard boot):

```sh
TMPDIR=/tmp/r12_100x100 KEEP_LOGS=1 \
  SHARDS=100 SHARDS_PER_PROCESS=20 CLIENTS_PER_SHARD=100 \
  EVENTS_PER_SEC=100 SECONDS=15 CHURN=1 \
  sh scripts/mesh_scale_harness.sh
```

Packing matters more than the client count. Fewer shard processes means less
host-scheduling contention on the coordinator but more clients broadcast per
process (which starves route emission); more processes means a higher emit rate
but occasional host deschedules. Four runs, all 10,000 clients, 100 shards,
churn on, 0 join failures, `dropped=0`, `foreign == received` (real cross-shard):

| SPP | procs | routed | rate (of 10k/s) | coord tick p50 / p99 / max | coord over | shard p99 / max | shard over | RSS total | per client |
|-----|-------|--------|-----------------|----------------------------|------------|-----------------|------------|-----------|------------|
| 10  | 13    | 70,215 | 4,681/s (47%)   | 12.4 / 34.6 / 68.9 ms      | 1 / 409    | 23.6 / 57.0 ms  | 1 / 21,480 | 1.98 GB   | 198 KB     |
| 15  | 10    | 57,560 | 3,837/s (38%)   | 9.5 / 31.0 / 41.2 ms       | 0 / 393    | 20.5 / 50.8 ms  | 1 / 18,125 | 1.65 GB   | 165 KB     |
| 20  | 8     | 48,360 | 3,224/s (32%)   | 8.5 / 32.1 / 36.9 ms       | 0 / 392    | 17.5 / 33.9 ms  | 0 / 16,423 | 1.44 GB   | 144 KB     |
| 20  | 8     | 92,620 | 3,087/s (31%)   | 9.5 / 28.2 / 38.7 ms       | 0 / 685    | 17.1 / 30.3 ms  | 0 / 24,966 | 1.44 GB   | 144 KB     |

(`SPP=20` rows differ only in run length: 15 s vs 30 s. The rate is a fraction of
nominal, so a longer run does not lift it; the 30 s run confirms the 31% is
steady, not a join-ramp artefact.)

Also measured: `SPP=10` at 50 events/shard/s (5,000 events/s nominal) gives
coordinator p99 29.3 ms / max 50.31 ms with **1** over-tick and shard max
44.9 ms / 0 over — i.e. even halving the event rate, the coordinator still takes
one ~57 ms host-scheduling gap per run.

**What the table says.** The 50 ms per-shard tick budget is a per-process
budget: each packed process must broadcast to its clients AND emit its shards'
route requests inside 50 ms. At 10,000 clients those two jobs together do not
fit 4 cores at full rate:

- At `SPP=20` (2,000 clients/process) broadcast dominates and emit is deferred,
  so every tick stays well under 50 ms (max 38.7 / 30.3 ms) but the sustained
  route rate is ~31% of nominal (below the 40% floor the rate gate enforces).
- At `SPP=10` (1,000 clients/process) emit keeps up (47%) but 13 processes on 4
  cores get descheduled by the OS for 57-72 ms once per run, so exactly one
  coordinator tick and one shard tick exceed 50 ms.

No packing achieves rate >= 40% AND 0 ticks over 50 ms at 10,000 clients on this
box. That is the honest ceiling, and it is CPU (broadcast-vs-emit within the
tick budget, plus occasional host deschedules under load), not memory (1.44-1.98
GB used of 15 GB), not sockets, not fd (limit 1,048,576).

## 2. Cross-shard correctness -- the point of the round

Round 11 proved the mesh routes 5,000 clients' events with 0 dropped (counts).
That implies, but does not prove, that each client sees the events in order with
no duplicates. This probe proves it directly, on the real mesh (broker +
coordinator + real ENet shards + the real TcpShardBus routing), with a
deterministic sequencer:

- `ORDER_PROBE=1` makes each shard emit a fixed rate of sequenced route requests
  (alternating a `move` and a `chat` per tick) and record, **per source shard**,
  whether the seqs arrived strictly increasing with no duplicates or gaps
  (`game/tests/support/mesh_shard.gd` `_record_order`, printed as
  `ORDER-EMIT`/`ORDER-PROBE` lines).
- `scripts/mesh_order_verify.py` reads those lines and fails on the first lost,
  duplicated or reordered event: per `(receiver, source)` it requires
  `ordered=1`, `dups=0`, `gaps=0`, `unordered=0`, `first=0`, `received=last+1`,
  and `received == source emitted`.

Three cases (`scripts/mesh_order_probe.sh`), each a small deterministic run:

| case | layout | result |
|------|--------|--------|
| `order_2shard` | 2 shards x 1 client | shard_1 <- shard_2: 153 events, ordered, 0 dups, 0 gaps; shard_2 <- shard_1: 154 events, ordered. Delivery == emit both ways. |
| `order_control` | 1 shard x 2 clients (self-routed) | shard_1 <- shard_1: 156 events, ordered -- the same canonical ordered stream as the 2-shard run. |
| `order_stall` | 2 shards x 1 client, 500 ms freeze of coordinator + shard_2 | shard_1 <- shard_2: 176 events, ordered; shard_2 <- shard_1: 190 events, ordered; 0 dups, 0 gaps after recovery. |

So: every peer on every shard sees the same ordered sequence for a given pair,
the delivery count matches the emit count, nothing is duplicated or reordered,
and the cross-shard stream is identical to the single-shard control. A 500 ms
stall of the coordinator and a shard does not break per-pair order -- the events
buffer on the bus and drain in order on resume.

This is a correctness proof, not a throughput one: it fails loudly on the first
out-of-order, duplicated or dropped event, so a future regression cannot pass it
silently.

## 3. Unpacked oversubscription is now a refusal, not a bad measurement

Round 11 documented that 50 unpacked shard processes do not fit 4 cores (the
coordinator is starved: route-tick p99 136.6 ms). The harness now refuses such a
rung before spawning anything, with the reason, instead of running a broken
measurement:

```
REFUSED: oversubscribed rung refused: it would spawn 53 concurrent worker
processes (1 broker + 1 coordinator + 50 shard + 1 guest) on 4 cores, over the
32 budget (8 per core). Oversubscription starves the coordinator and yields a
broken measurement. Pack more logical shards per process (raise
SHARDS_PER_PROCESS), shrink the rung, run on a host with more cores, or raise
MAX_PROC_PER_CORE to override.
```

The guard counts broker + coordinator + shard processes + guest processes and
compares against `MAX_PROC_PER_CORE * cores` (default 8). Every existing CI rung
(packed) stays under it; only the unpacked wide profile is refused. The profile
itself is unchanged.

## 4. CI budget

The `mesh-soak` job has `timeout-minutes: 20`; the existing soak is 5m34s. The
new cross-shard ordering probe runs three small rungs and takes ~3 min, so the
job lands at ~9 min -- comfortably inside the limit. It is wired as item 10 of
`scripts/mesh_soak_ci.sh` (`RUN_ORDER=1`, the default) and validated end to end:

```
[ci-soak] === cross-shard ordering probe (2-shard + single-shard control + 500 ms stall) ===
MESH ORDER PROBE: PASS (2shard)
MESH ORDER PROBE: PASS (control_1shard)
MESH ORDER PROBE: PASS (2shard_stall_500ms)
```

The 100 x 100 = 10,000 rung is **manual** (`RUN_SCALE100=0` by default): on a
4-core runner it reports the ceiling above (the rate gate flags it), so it must
not gate CI. `RUN_SCALE100=1` runs it on a bigger host or to read the ceiling.

## 5. What a human should look at

1. **`SPP=20` row of the table.** This is the cleanest 10,000-client result:
   every tick under 50 ms (coordinator max 38.7 ms, shard max 30.3 ms over 25,651
   ticks), 1.44 GB, 0 dropped, 0 join failures. It proves 10,000 clients fit the
   box and the tick budget; the only miss is the event-rate gate (31% < 40%).
2. **The correctness table.** The 2-shard run delivering 153/154 events in order
   with 0 dups/gaps, matching the single-shard control, is the round's proof.
3. **The `order_stall` row.** 500 ms freeze of the coordinator and a shard, and
   the per-pair order still holds (0 dups, 0 gaps) on resume.
4. **The refusal text.** A rung that would starve the coordinator is now refused
   with the process count and the fix, not silently mis-measured.

## 6. What is left before 10,000 over a real network

This round proves the mesh is *correct* (ordered, lossless, dup-free, stall-safe)
and that 10,000 clients *fit* a single 4-core box's tick budget at ~3,200
events/s. Before claiming "10,000 clients over a real network" the remaining work
is:

- **A real-network (non-loopback) run** of the same rig -- still PENDING /
  NOT CLAIMED, as in round 11
  ([`T145-SYN-4BFK9_REAL_INTERNET_PENDING_RECEIPT.md`](./T145-SYN-4BFK9_REAL_INTERNET_PENDING_RECEIPT.md)).
  Loopback removes real RTT, loss and reordering; the order probe should be run
  across a WAN to prove order under real loss.
- **Sustained 10,000 events/s on 4 cores** is not reachable in the packed
  profile; it needs either more cores or a lighter per-tick broadcast (a bigger
  machine, or batching the world-state bundle further so emit is not deferred).
  This round measures the gap honestly rather than closing it.
- **Guest fan-in**: one guest process holds all 10,000 ENet peers (471 MB); on a
  real deployment clients are distributed, so this is a harness artefact, but a
  multi-guest layout would be a fairer real-network proxy.
