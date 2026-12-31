# T143-SYN-JJCNW -- scale round 4 item 2: join queue / seat reservation and 30-minute 100-client scoped soak

Task key: `T143-SYN-JJCNW`. Branch `freebuff/t143-syn-jjcnw-scale-round4-item2`
off `cairn` at `96e6762f`.

Round 3 (T129-SYN-FYY5V) removed the join tail with join pacing, but a guest
that arrived while the 100-seat session was stationary full was still refused
at once. Round 3's report ("What scale round 4 should be", item 2) asked for a
bounded wait queue with the named refusal on timeout, and a 30-60 minute
100-client soak with an RSS growth assertion to prove that the ~600 s +3-4 MiB
step was a one-time allocator event and never drifts. Round 4 item 1
(T142-SYN-2MWMJ) added per-peer AOI/delta scoping. This round adds the join
queue / seat reservation and runs the 30-minute scoped soak.

## Machine

| Item | Value |
|---|---|
| CPU | 2 cores, AMD Ryzen 7 3800X (virtual) |
| RAM | 3.9 GiB |
| Engine | Godot 4.7.2.stable.official.ed1daf0bf, `--headless` |
| Network | loopback ENet (UDP) on 127.0.0.1 |
| Processes | 1 host + 4 guest processes (25 peers each, so 4 guests at 100) + 1 over-cap guest |
| Date | 2026-12-30 |

Round 3 ran on 4 cores / 15 GiB. Absolute tick, CPU and RSS values are not
directly comparable with round 3. The round 3 RSS comparison below is about
the shape of the curve (one step near 600 s, then flat), not exact bytes.

## What changed

### NetworkManager (`game/core/autoload/network_manager.gd`)

New state at the hard cap:

- `join_queue_timeout_ms` (default `DEFAULT_JOIN_QUEUE_TIMEOUT_MS = 2000`)
- `max_join_queue` (default `REFUSAL_SLOTS = 8`, so the queue is bounded)
- `_join_queue` (FIFO list of waiting peer ids, oldest first) and
  `_waiting_peers` (`peer_id -> {since, deadline, ip}`)
- Signals: `peer_queued(peer_id)`, `peer_queue_promoted(peer_id)`,
  `peer_queue_refused(peer_id, reason, timed_out)`
- Methods: `_server_full_reason()` (returns `"server full (%d players)"`),
  `get_join_queue_size()`, `get_join_queue_position(peer_id)` (1-based, -1
  when not queued), `_admit_peer(id, ip)` (the one admission door used by direct
  admission and by queue promotion), `_refuse_queued_peer(id, timed_out)`,
  `_expire_join_queue()`, `_drain_join_queue()`, `_remove_waiting_peer(id)`.

Behavior:

| Event | Before | Now |
|---|---|---|
| Guest arrives at `MAX_PLAYERS` | Named refusal at once | Queued (FIFO, up to `max_join_queue`), `peer_queued` |
| Seat frees while guests wait | n/a | Oldest waiter promoted through `_admit_peer`, `peer_queue_promoted` + `peer_connected` |
| Waiter reaches `join_queue_timeout_ms` | n/a | Leaves queue, `peer_queue_refused(id, reason, true)`, named RPC `_receive_maintenance_disconnect`, disconnect after 0.2 s |
| Guest arrives with queue full | n/a | Same named refusal at once, `peer_queue_refused(id, reason, false)` |
| Waiter closes before admission | n/a | Leaves queue quietly (no `peer_disconnected`, no firewall/TickService cleanup) |
| Refused guest disconnects on the 0.2 s timer | n/a | Logged as refused; never emits `peer_disconnected`, never touches firewall/TickService |

A queued guest is not in `connected_peers`, is not registered with the
firewall or `TickService`, does not emit `peer_connected`, and receives no
world state. The firewall check still runs first and is unchanged. The named
refusal phrase is exactly `server full (N players)`. `_on_server_peer_disconnected`
drains the queue after freeing a seat. `stop_server`, `disconnect_all_peers`
and `_force_close_all_peers` send the maintenance refusal to queued guests and
clear the queue; `get_connection_info()` adds `join_queue`.

### Test (`game/tests/test_net_join_queue.gd`)

New real-ENet test registered under `[net]` in `scripts/testsets.conf`: 43
passed / 0 failed. It lowers `MAX_PLAYERS` to 2 and the queue timeout to
250 ms, then proves: a third peer queues without admission; a fourth peer meets
the full queue and gets the named refusal at once; closing an admitted peer
promotes the oldest waiter into the freed seat; a waiter is refused by name
after the timeout and is disconnected without ever emitting `peer_connected`
or `peer_disconnected`; a waiter that closes before admission leaves quietly;
`stop_server` clears the queue; `_server_full_reason()` names the cap.

### Harness (`game/tests/support/nm_scale_host.gd`, `nm_scale_client.gd`, `scripts/nm_scale_harness.sh`)

- Host connects the three queue signals (guarded) and reports new `HOST RESULT`
  keys: `queue_queued`, `queue_promoted`, `queue_refused_timeout`,
  `queue_refused_full`, `queue_peak`, `queue_max`, `join_queue_timeout_ms`.
- Host with `--settle_ms > 0` now ends exactly `SETTLE_MS` after the last peer
  leaves (`empty_since_ms`), instead of waiting until `deadline + settle`; the
  settle window still shows `live=0` memory samples.
- Over-cap guest (`--overcap=1`) meets the queue. Admission is proven only by a
  world-state packet (`>= 128 B`; tiny SceneMultiplayer control frames are not
  state); refusal is a server disconnect before any state. It reports
  `overcap_wait_ms_max` beside `overcap_connected`, `overcap_refused`,
  `overcap_admitted_attempts`. It no longer infers admission from connect time.
- Runner: env `RSS_MAX_GROWTH_MB` (default 8), `RSS_TAIL_SPAN_MB` (default 2),
  `RSS_MIN_SOAK_S` (default 600). New summary lines `[nmscale] join queue:` and
  `[nmscale] overcap:`.
- Over-cap checks: stationary full (`CHURN=0`) requires a timeout refusal, 0
  admissions, `queue_refused_timeout >= 1`, wait within `timeout - 500` ..
  `timeout + 3000` ms, and the named line `server full (N players)` in the host
  log. Churn (`CHURN=1`) requires `overcap_admitted_attempts >= 1` and
  `queue_promoted >= 1`; `peak_peers == clients` still proves the over-cap peer
  never raised the live count above the cap.
- Soak RSS assertion (`SECONDS >= RSS_MIN_SOAK_S`): at least 30 `HOST MEM`
  samples; growth since t=60 s `<= 8 MiB`; largest single step `<= 8 MiB`; tail
  window span (last 10 minutes after the step) `<= 2 MiB`; tail drift (last
  half minus first half) `<= 1.5 MiB`. Prints one `[nmscale] rss:` line.
- Header documents the 30-minute command
  `AOI_RADIUS=25 SECONDS=1800 PEERS_PER_PROC=25 MEM_EVERY_MS=5000 SETTLE_MS=20000 sh scripts/nm_scale_harness.sh`
  and the stationary-full check `CHURN=0 SECONDS=15 AOI_RADIUS=25`.

## Short proofs: stationary full vs churn (100 clients, 10 s, AOI_RADIUS=25)

Both runs passed (`NM SCALE HARNESS: PASS`, exit 0), peak live peers 100,
0 connect failures.

| Measure | Stationary full (`CHURN=0`) | Churn (`CHURN=1`) |
|---|---:|---:|
| Joins / leaves | 100 / 100 | 202 / 204 |
| Queue queued / promoted | 3 / 0 | 2 / 1 |
| Queue refused_timeout / refused_full | 2 / 0 | 1 / 0 |
| Queue peak / max / timeout_ms | 1 / 8 / 2000 | 1 / 8 / 2000 |
| Over-cap connected / refused | 1 / 1 | 1 / 1 |
| Over-cap admitted_attempts | 0 | 13 |
| Over-cap wait_ms_max | 2,266 | 2,249 |
| Bytes/tick peak / avg (full 864,000) | 54,396 / 14,487 | 52,615 / 15,732 |
| Join p50 / p99 ms | 96 / 157 | -- / 188 |

At a stationary full session the over-cap guest stays connected in the queue
and is refused by name after the 2,000 ms timeout (measured 2,266 ms including
the 0.2 s refusal disconnect delay), never admitted. Under churn the waiting
guest is promoted into a freed seat (proved by receiving world state), and
the host log still names `server full (100 players)` when a timeout occurs.
The churn queue events include the over-cap guest: it met the timeout once
and was admitted 13 times across its retries.

## 30-minute 100-client scoped soak

Command: `AOI_RADIUS=25 SECONDS=1800 PEERS_PER_PROC=25 MEM_EVERY_MS=5000 SETTLE_MS=20000 sh scripts/nm_scale_harness.sh`
(scoped AOI + delta, churn on, 100 clients + 1 over-cap guest, 5 s memory
cadence, 20 s settle at `live=0`). Requested 1,800 s; wall 1,848,134 ms
(30.8 min including join ramp, drain and settle). Result:
`NM SCALE HARNESS: PASS`, `SOAK_EXIT=0`.

Operational note: one earlier attempt was cut at about 11 minutes by a cloud
runner restart and is not used. The soak was restarted from zero with the host
log inside the workspace; the complete 1,800 s run below is the one reported.

### Host and wire

| Measure | Value |
|---|---:|
| Peak live peers | 100 |
| Joins / leaves | 31,870 / 31,870 |
| Ticks | 35,910 |
| Host tick p50 / p99 / max | 8.54 / 34.76 / 278.59 ms |
| Ticks over 50 ms budget | 105 / 35,910 (0.29%) |
| Max tick gap | 398.12 ms |
| Host CPU / wall | 631,380 ms / 1,848,134 ms |
| Host RSS (final / peak) | 289,176 KB / 289,176 KB (282.4 MiB) |
| Scoped bytes/tick peak | 55,989 |
| Scoped bytes/tick average | 17,880 |
| Full broadcast baseline | 864,200 bytes/tick (15.4x peak, 48.3x average lower) |
| Bytes sent in 30 min | 642,099,920 (~642 MB) |

### Join queue and over-cap guest

| Measure | Value |
|---|---:|
| Queue queued / promoted | 3 / 2 |
| Queue refused_timeout / refused_full | 1 / 0 |
| Queue peak / max / timeout_ms | 1 / 8 / 2000 |
| Over-cap connected / refused | 1 / 1 |
| Over-cap admitted_attempts | 16 |
| Over-cap wait_ms_max | 2,250 ms |
| Named refusal in host log | `server full (100 players)` |

The over-cap guest ran for its own short window at the start of the soak: it
met the 2 s timeout refusal once, then was admitted 16 times into momentary
churn seats (each admission proved by a world-state packet, each dropped again
after a short hold), and never raised the live count above 100. The host
promoted 2 queued guests from the queue into freed seats.

### Guest churn

| Measure | Value |
|---|---:|
| Guest joins / leaves | 31,851 / 31,854 |
| Connect failures | 0 |
| Join p50 / p99 / max | 99 / 151 / 691 ms |
| ENet connect p50 / p99 / max | 33 / 65 / 550 ms |
| Guest CPU total | 585,710 ms (146,240 / 146,610 / 146,450 / 146,410 ms) |
| Guest RSS range | 286,852 .. 287,140 KB |

The guest join latency waits for the first world-state packet, so a server
queue wait shows up in the measured join latency. Even with the queue and
32,000 joins in 30 minutes, join p99 was 151 ms.

### RSS assertion (371 samples, 5 s cadence)

| Assertion | Value | Limit | Result |
|---|---:|---:|---|
| Samples | 371 | >= 30 | PASS |
| Base at t=60 s | 279.90 MiB | -- | -- |
| Max / last | 282.40 / 282.40 MiB | -- | -- |
| Growth since t=60 s | +2.50 MiB | <= 8.0 MiB | PASS |
| Largest single step | +0.75 MiB at t=601 s | <= 8.0 MiB | PASS |
| Tail window (t >= 1200 s, 131 samples) span | 0.29 MiB | <= 2.0 MiB | PASS |
| Tail drift (last half minus first half) | +0.15 MiB (282.18 -> 282.33) | <= 1.5 MiB | PASS |

The host kept 20 s of `live=0` settle samples flat at 282.4 MiB.

Shape of the curve: the curve is flat around 279.9-280 MiB for the first 10
minutes, then takes a +0.75 MiB step at t=601 s, followed by two smaller
+0.4-0.5 MiB rises around t=901-941 s, then small +0.1-0.2 MiB steps and is
effectively flat from about 17 minutes to the end (282.3-282.4 MiB). The
largest single step is the one-time allocator event: it lands at the same
~600 s mark as round 3 (+3.4 MiB at 600-616 s under full broadcast on 4
cores / 15 GiB; here +0.75 MiB at 601 s under scoped AOI+delta), and after it
the last 10 minutes span only 0.29 MiB with +0.15 MiB drift. Total growth
over 30 minutes is 2.50 MiB. Conclusion: the ~600 s step is one-time and RSS
does not keep growing.

## Receipts

- `test_net_join_queue`: 43 passed / 0 failed (new, `[net]`).
- `test_net_limits`: 52 passed / 0 failed. `test_net_aoi_scope`: 50 passed / 0
  failed. Runner batch of 4 named net tests (`test_net_join_queue`,
  `test_net_aoi_scope`, `test_net_limits`, `test_net_two_clients`): 4 passed,
  0 failed (25 s wall).
- `--lint-sets`: OK (829 names declared, 882 runnable tests on disk, 53 pinned
  untriaged).
- `python3 scripts/check_docs_links.py`: OK (375 files).
  `python3 scripts/task_ids.py check --legacy`: OK (108 rows, max T143).
- `sh -n scripts/nm_scale_harness.sh`: OK. `git diff --check`: clean. No
  non-ASCII in the changed `.gd` files. `sync_godot_data.ts --check`: see PR
  CI.
- Scale harness on final code: stationary-full 100-client 10 s run PASS; churn
  100-client 10 s run PASS; 30-minute scoped soak PASS (exit 0).
- CI runs on the PR; its result is reported on the PR, not in this file.

## Limits and what is still open

- Round 4 item 2 only. Open from the round 3 "what scale round 4 should be"
  list: item 3 the 50 shards x 100 mesh receipt (real cross-shard routing and a
  Coordinator tick budget); item 4 real network (second host, RTT, ENet
  retransmits, join pacing over a real link).
- Every number is loopback with 4 guest processes on 2 cores. The over-cap
  guest is one raw ENet peer that retries; it is not a real player client.
- RSS is the Linux host process `VmRSS` on this runner; the +0.75 MiB step at
  ~600 s is consistent with a one-time allocator arena/peak event, not a
  per-tick leak (the last 10 minutes are flat and the 20 s settle is flat).
- The queue bounds are defaults (`max_join_queue = 8`,
  `join_queue_timeout_ms = 2000`), not tuned game values.
