# T0G311-SYN-WZFEF -- NET: the 100-peer ladder in the production row shape, and what the wire codec buys there

## Why this round exists

#587 put a tick's byte fields in wire form (base64) and taught the client leg to
decode them. The ladder that set the byte budget (#581, T0G2W3-SYN-SES4E)
measured a DIFFERENT row shape: its rows are `{op, path, state}`, which carry no
byte fields, so the codec cannot touch them. The numbers the repo quotes from
that round (160,847 B/tick flat, 61,933 at 25 m) therefore describe the
dict-row door, not the door the game's `TickService` uses.

This round makes the ladder run the shape that ships, and reports the codec on
the same payloads.

## The metric the gate reads

- One printed line, both forms of the SAME payloads (sampled every 5th tick):

  `[nmscale] tick wire: row_shape=tick value_bytes=200 samples=N encoded_avg=<B/tick> plain_avg=<B/tick> ratio=<e/p> encoded_mb_s=<x> plain_mb_s=<y> tick_send_p50_ms=<x> tick_send_p99_ms=<y>`

  from the host fields `tick_bytes_encoded_avg` and `tick_bytes_plain_avg`.
- The check: **the wire codec sends fewer bytes than the plain form on the same
  payloads** -- `0 < tick_bytes_encoded_avg < tick_bytes_plain_avg`.
- Tick cost: `[nmscale] host tick_ms: p50=.. p99=.. max=.. over_budget_ticks=N/ticks`
  against the 50 ms tick budget.

## The row shape, and how it is driven

`ROW_SHAPE=tick` (new) builds the state-tree diff ONCE per tick --
`[path, old_hash(32), new_hash(32), value_bytes(200)]`, one value blob and one
hash per row, as the server's T3 tree does -- then sends each peer its own
AOI/delta slice through `NetworkManager.send_to_peer`, the door `TickService`
uses. On a sampled tick the host serializes each peer's payload twice: once
through `encode_wire_payload` (what goes out now) and once bare (what went out
before #587). Same rows, same peers, same tick.

## Before/after at 100 peers, same tick shape

Rung A: AOI 25 m + delta on, 100 peers, 501 ticks.
Rung B: flat (AOI 0, delta off), 101 rows/peer, 380 ticks.

| rung | plain B/tick | encoded B/tick | ratio | plain MB/s | encoded MB/s | plain peak | encoded peak |
|---|---|---|---|---|---|---|---|
| A: aoi 25 m + delta | 679,268 | 226,535 | 0.333 | 12.96 | 4.32 | 783,866 | 258,422 |
| B: flat | 4,958,446 | 1,553,648 | 0.313 | 94.57 | 29.63 | 12,626,200 | 3,953,200 |

MB/s is bytes/tick x 20 Hz, the rate the harness drives. The peaks are the worst
sampled tick and they are the stable figure: the flat peak is 10,100 rows/tick
(101 rows x 100 peers) at 391 B/row encoded against 1,250 B/row plain. The
run-to-run spread in the AVERAGES comes from peers joining and leaving inside
the sample window (rung B lost 26 connections, below), not from the codec.

Tick cost (build + select + send):

| rung | p50 | p99 | max | over 50 ms |
|---|---|---|---|---|
| A: aoi 25 m + delta | 13.92 ms | 19.77 ms | 24.90 ms | 0/501 |
| B: flat | 1.01 ms | 108.22 ms | 116.59 ms | 147/380 (39%) |

Two findings worth keeping:

- **The codec is a third, on both rungs** (0.333 / 0.313). The ratio is a
  property of the row shape (base64 of 32-byte hashes and 200-byte blobs), not
  of the peer count, so a future rung can predict it instead of measuring it.
- **The flat door does not fit the budget at 100 peers; the AOI/delta door
  does.** Flat: p99 108 ms, 39% of ticks over 50 ms, 26 connect failures and
  joins p99 1,817 ms -- the host is too slow to admit the clients it is serving.
  AOI+delta: p99 19.77 ms, 0/501 over budget, 0 connect failures, joins p99
  203 ms. That is #581's conclusion, now measured on the row shape that ships.

## The 100%-of-the-bytes receipt

`WIRE COVERAGE rows=4 plain_byte_fields=13 encoded_byte_arrays=0`

A tick carries one root hash plus three byte slots per row (13 fields on a
4-row diff). After encode, a deep scan of the payload finds ZERO byte arrays;
after decode all 13 are bytes again and every row is byte-identical to what the
server sent. The denominator is counted off the payload itself, so a new byte
field added to the tick without the codec fails the leg instead of silently
costing ~3.5 chars per byte.

## A field that fails to decode: dropped AND counted

`WIRE REFUSAL refused_total=1 refused_by_this_payload=1 rows_offered=4`

- The decode drops the row, increments `_wire_rows_refused`, and logs
  `Client refused N wire row(s) whose bytes would not decode` -- so the count is
  in any client's run output, not only in a test.
- Nothing wrong is ever written: the root cannot reach the server's, and the
  existing divergence path (`_request_full_state_sync`) asks for a full
  snapshot. What a player sees: that entity's client copy stays at its last good
  value for the tick, then the full sync lands and it corrects. The cost is one
  stale row and one full sync, never a wrong value.

## Negative control (the gate can fail)

With `encode_wire_payload` stubbed to `return payload`, the same 2-client run
printed `encoded 1303 vs plain 1303 (ratio 1.000)` and the harness FAILED the
check by name. Restored, the same run passes. The gate reads a real difference,
not a constant.

## Second-host readiness (what is measurable alone)

- Join pacing at 100 peers, loopback: join p50 186 ms / p99 203 ms, ENet
  connect p50 70 ms, 0 failures. Where the host saturates (rung B): join p50
  420 ms / p99 1,817 ms and 26 connect failures -- a join is a function of host
  headroom, not of the network.
- RTT under full load: p50 24 ms / p99 81 ms / max 100 ms (rung A);
  153/400/500 ms on the saturated rung B. Loopback RTT here is the host's own
  queueing delay, not a wire figure.
- What moving guests to another machine needs: (1) the host already binds UDP on
  every interface (`_make_server_peer` -> `create_server(port)`), so only the
  port has to be reachable; (2) guests take `--host=<addr>` (the harness's
  `HOST_ADDR`); (3) the AppFirewall per-IP connection cap (3) must not be the
  limiter when many peers share one NAT address -- the harness lifts it, and
  production peers have distinct addresses; (4) the link must carry the figures
  above: 4.32 MB/s encoded on the AOI/delta rung, 29.63 MB/s flat at 100 peers;
  (5) no clock sync is needed -- the host drives every tick and a guest only
  receives.
- NOT measurable here: real loss and real latency (no second host in this
  sandbox, and `tc netem` needs root). The rung is one command:
  `HOST_ADDR=<ip> PORT=<port> CLIENTS=100 ROW_SHAPE=tick AOI_RADIUS=25 sh scripts/nm_scale_harness.sh`.

## A measurement fix the numbers depend on

`_pct` read the element at `size * fraction` of an UNSORTED time series -- "the
tick halfway through the run", not the median -- so every p50/p99 this harness
has printed was a positional sample. It now sorts a copy. The tick figures above
are real percentiles; older round files' p99s are positional samples and should
be re-measured before being compared against these.

Also: in tick mode the tick timer covers build + select + send (the production
tick), and `tick_send_*` is the send alone. The first cut timed only the send
loop and reported p50 0.21 ms on the flat rung -- it was measuring a queue, not
a tick.

## What this round does NOT claim

- No real-network number (see above).
- `enet_loss_pct_max` (163 on rung A, 5,499 on rung B) is an ENet loopback
  statistic that exceeds 100%, so it is not a loss percentage and no conclusion
  is drawn from it.
- The dict-row doors are unchanged by the codec by construction; #581's numbers
  stand for them.

## Files

- `scripts/nm_scale_harness.sh` -- `ROW_SHAPE` / `VALUE_BYTES` knobs, the
  tick-mode check and the `tick wire:` line.
- `game/tests/support/nm_scale_host.gd` -- `_run_tick_rows`, `_tick_row_table`,
  `_build_tick_payload_for`, `_row_value`, `_hash32`, `mode=tick`, sorted `_pct`.
- `game/tests/test_net_aoi_scope.gd` -- `_test_wire_coverage` (100% of the
  bytes) and the refusal print.
