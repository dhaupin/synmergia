# T0G2W3-SYN-SES4E -- NET: per-peer AOI/diff scoping for the tick, and the ladder re-measured

Row taken from dhaupin's old chats, on the board as
`T0G2W3-SYN-SES4E`. The brief is the row's title; this file is the recon, so
the round starts from what the tree already does instead of rebuilding it.


Row taken from dhaupin's old chats. The brief: one row per client reaches every
client (952 KB/tick, 19 MB/s at 100 peers) -- scope each peer's updates to what
it can see, diff against what it was last sent, and re-run the ladder so the
budget is measured again.

## The number was real, and it was the flat configuration

A 100-peer ladder run on this tree reproduces it almost exactly:

| config (1 shard, 100 peers, 20 Hz, full pass) | bytes/tick | bytes/peer/tick | MB/s |
|---|---|---|---|
| flat: no AOI, no delta | **936,996** | 9,369 | **18.7** |
| AOI 25 m + delta | 16,880 | 168 | 0.34 |
| AOI 25 m + delta, every row moving | 121,888 | 1,218 | 2.4 |

952 KB/tick and 19 MB/s is the flat row: 101 rows x 100 peers x 93 B. So the
figure was never wrong -- it was the configuration the ladder published, because
**the ladder measured time and never bytes**. Nothing in the soak reported or
gated wire cost, so a tick that shipped 936 KB per tick read as healthy.

## The five measurements, in order

**1. Radius vs density** (delta off, so only the cut varies): 160,847 B/tick
flat -> 61,933 at 25 m (38%) -> 149,873 at 200 m (93%). At 12 m grid spacing a
25 m radius sees ~13% of rows per peer. The cut is the STRUCTURAL win: it holds
when rows move (below), where delta does not.

**2. Payload shape**: 93.0 B/row on the wire (936,343 B/tick / 10,069 rows). The
JSON row is 73 B; chunk framing and separators add the rest. At 100 peers the
bill is `visible rows x peers x 93 B` -- the row, not the frame, is the unit.

**3. Delta elision**: still-ish world 936 KB -> 16.3 KB (57x). Every row moving
every tick: 928,706 -> 119,931 with AOI, and only 4% saved by delta itself
(124,837 without it). **Delta is a still-world optimization**; a world where
everything moves pays AOI radius and row bytes.

**4. Bundle lifetime**: the bundle phase is 530-710 us in every config (5-10% of
the tick) and is rebuilt each tick. Delta does not change it. Not the problem.

**5. The flat door**: production's tick sends the state-tree DIFF (already
incremental) per client, scoped by `_compute_aoi_diff`; the only flat callers are
`send_full_scope_sync` / `request_full_state_sync`, which SHOULD be full. But
production's `DEFAULT_AOI_RADIUS` is **500 m** against a `CHUNK_SIZE` of 100 m --
a 1,100 m square per client, i.e. a whole town. At radius 200 the measured cut
is 93% of flat, so the authored radius is the loose end, and it is a gameplay
reach decision, not a silent one: it is named here with the curve rather than
changed under the round.

## What landed

- **The byte metric is named and reported**: `SHARD BYTES` from both harnesses
  (`bytes_total`, `bytes_per_tick`, `bytes_per_peer_tick`, `peer_bytes_max`,
  `rows_total`, `rows_full_max`, `skipped_total`, `bytes_per_sec`).
- **The soak summary reports and GATES it**: `[soak] wire: ...` plus
  `--max-bytes-per-peer-tick` (default 2048, between the measured 1,218 worst
  case and the 9,369 flat case). A rung can no longer publish a time-only budget.
- **`--move=1`** on both harnesses: every row changes every tick, so a delta leg
  cannot pass by measuring a still world (the default jitters each row every 10
  ticks, which is a mix).
- **`test_net_aoi_scope` pins the row cost**: a wire row under 100 B, with a
  fatter row (150 B) as the negative control.

## The receipt, at the same 100 peers

| run | bytes/tick | bytes/peer/tick | MB/s | gate |
|---|---|---|---|---|
| flat (radius 0, delta 0) | 936,996 | 9,369 | 18.7 | **FAIL** |
| scoped + delta, still-ish | 16,880 | 168 | 0.34 | PASS |
| scoped + delta, every row moves | 121,888 | 1,218 | 2.4 | PASS |

The FAIL is the point: the same gate that passes the scoped tick reds the flat
one, so the ceiling can actually refuse something.

## Next lever, with its number

Rows are 93 B and the path string is ~20 of them. At 1,000 peers the scoped
tick is ~1.2 MB/tick under movement; a path-interning scheme (first tick sends
the path table, later ticks reference an index) is the next structural cut, and
it changes the wire contract, so it needs its own round and its own client leg.
