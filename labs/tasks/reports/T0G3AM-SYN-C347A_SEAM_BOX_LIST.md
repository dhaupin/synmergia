# T0G3AM-SYN-C347A -- the seam BOX LIST (second hop of 50x100)

Status: implemented, gated, measured. Branch `net/pair-band-batch`, base
`cairn` @ `43875f09`. Predecessor: `T0G35E-SYN-MSX0S` (PR #614, merged
`e3a5674d`) -- the first hop closed the *hole* (a boundary client's foreign
half now arrives); this hop closes the *scaling* (one boundary client cost one
message, so 100 clients on a seam cost 100 messages per tick).

Scope asked for, and delivered: **one message per PAIR per tick carrying a box
list; the owner answers a band per box OR one band for the union.** The owner
answers ONE band for the UNION -- and `bytes_per_box` on every answer measures
what the per-box alternative would have cost, which is what makes that choice a
receipt instead of a preference.

Out of scope on purpose (unchanged in this PR): the narrow first-borrow
snapshot (`scope` stays `""`, the owner still reads its whole scope and filters
to the union) and the second stream to the client (the seat still merges the
borrowed rows into its AOI diff).

---

## 1. The law

```
seat  _seam_merge(player)      -> records this client's FOREIGN box, merges
                                  the rows the pair already holds (split to it)
seat  _seam_pump()             -> ONE band_request per pair per tick:
                                  {chunk_box: UNION, boxes: [[client, box], ...]}
coord _read_band_stage()       -> resolves the owner, forwards ONE message
owner Owner.serve()            -> ONE hash_subtree, ONE diff/full read,
                                  ONE selection against the UNION, ONE encode,
                                  ONE band_reply (echoes the box list)
seat  Reader.apply()           -> FULL replaces the held band, DELTA merges by path
seat  Reader.rows_for_box()    -> the union band split per client box (free)
```

Files: `game/core/services/seam_band.gd` (the law), `coordinator_service.gd`
(the stage + box counters), `tick_service.gd` (the production caller: the
per-tick box list, the one flush, the split).

### Why the union and not a band per box
Boxes on a seam overlap by construction: clients standing at the plane with a
250 m AOI have boxes that differ by a few chunks at most, so a per-box answer
re-sends the shared rows N times. Measured in-process (leg B2): three clients
whose union covers chunks 0..3 -> one band of 4 rows where a per-box answer
would have sent 3 + 4 + 2 = 9. The harness control measures the same thing in
messages: 367 vs 81 for the same 8 clients.

## 2. Two defects the batch EXPOSED, both closed here

**(a) The seat replaced its band on a delta.** A delta means "these rows
changed"; `apply` assigned the decoded rows to the held set, so on the first
quiet tick the whole borrowed band went empty. The first hop shipped this: the
harness only reported `best_foreign` (a MAX), so the band could go empty and the
receipt still read 3. Now: FULL replaces, DELTA merges by path, and a row whose
`new_hash` is null (a T3 tombstone) leaves the band.

**(b) A DELETED row carries no position.** `rows_in_box` reads the row's value
bytes; a tombstone has none, so a deletion could never be attributed to a box
and would linger in the seat's band forever. The owner now keeps the rows it
last SENT per requester (`_last_sent`) and places a tombstone by where that band
said it was. With one band per pair, the delta is the only update path, so this
is not a corner: it is the difference between a band that tracks the world and
one that drifts.

**(c) The delta baseline itself.** `Owner._last_root` is keyed by REQUESTER. Under
the old per-client protocol, the 2nd..Nth client of a tick were answered as
deltas against the 1st client's borrow -- rows they had never received. The
harness control leg measures the consequence on 8 real clients on a real TCP
bus: **1 client held a band; 7 held none.**

## 3. Fails-first (each law reverted alone, then restored)

| reverted | result |
|---|---|
| the batch -- `_seam_pump` sends one request per client | `test_seam_band`: **65 passed, 8 failed** (B6: "the pump sends ONE request" red, "carrying all three boxes" red, all three clients' rows red) |
| the delta merge -- `_replace` on a delta | **70 passed, 3 failed** (B3 merge: "the seat still holds all 4 (replacing would leave 1)", B3 tombstone, B5 dropped-rows) |
| the tombstone placement in the owner | **71 passed, 2 failed** (B3 tombstone, B5 dropped-rows) |

Restored: **73 passed, 0 failed**.

The per-client CONTROL is not a revert -- it is a pinned leg (B4) and a harness
leg (`--per-client`) that assert the OLD protocol's defect, so the win cannot
silently become vacuous:

```
B4 control: one request PER CLIENT costs two messages              PASS
B4 control: the SECOND client is answered as a DELTA against the first's baseline PASS
B4 control: ... so its band is EMPTY on an unchanged world (the defect) PASS
```

## 4. Cost, measured against `COORD_ROUTE_READ_MAX_US` (6000 us)

Two-process harness (`scripts/shard_seam_harness.sh`): Python broker, real TCP
shard bus, a real coordinator process, two real shard processes, 4 east rows on
the owner + 1 west row on the seat, 8 s seat hold (242 ticks).

| clients | requests | clients with a band | boxes/request | `band_us_max` |
|---|---|---|---|---|
| 8 | 81 | 8 / 8 | 8 | 152 us |
| 32 | 81 | 32 / 32 | 32 | 302 us |
| 128 | 81 | 128 / 128 | 128 | 507 us |

Read it in two directions:

* **Horizontal:** `requests` is 81 at every size. Messages follow ROUND TRIPS
  (one per pair per tick, ~100 ms through broker + coordinator), never clients.
  The per-client protocol on the same stage: 367 messages for 8 clients.
* **Vertical:** `band_us_max` grows with the box list at **2.96 us/box**
  ((507 - 152) / 120) over a ~128 us intercept. That is the whole cost of a
  client on the seam: a box in a list, one diff, one encode.

### The "56 toward thousands" number

The first hop's reading was 6000 / 107 us = **56 messages per tick** -- 56
boundary clients, because a message was a client. This hop:

```
(6000 us - 128 us intercept) / 2.96 us per box = 1,984 boxes in ONE message
```

so **~1,984 boundary clients inside the same 6000 us cap** -- the 56 scales with
the box list instead of being the ceiling. (The extrapolation is linear and
stated as such: the sweep measures 8 / 32 / 128, the fit is the honest
three-point line through them; the row count is constant at 3, so the growth is
purely union + split + wire bookkeeping.)

Union vs per-box on the wire (in-process leg B2): 4 rows vs 9 for the same three
clients; `bytes_per_box > bytes` on every answer.

### What this hop does NOT bound: the request PAYLOAD

The union keeps the ANSWER small, but the REQUEST still carries every client's
box (~40 bytes each with its id), so at the 1,984-client fit the message is
~80 KB of box list and the answer is still 3 rows. That is the next constraint,
and it is the same lever the next hop already has: the owner needs only the
UNION box (it answers one band) -- the id->box mapping is the seat's, for the
split -- so an id-free box list, or a union plus a count, shrinks the request to
bytes. Not done here because `bytes_per_box` (the receipt that makes the union
choice measurable) and a future per-box answer both need the boxes, and this hop
was scoped to the message count, not the payload.

## 5. Receipts to reproduce

```bash
# in-process law (73 legs, ~2 s)
~/.local/bin/godot --headless --path game --script res://tests/test_seam_band.gd

# two-process receipt, three legs (on / off / control), 8 clients
GODOT_BIN=~/.local/bin/godot sh scripts/shard_seam_harness.sh
GODOT_BIN=~/.local/bin/godot sh scripts/shard_seam_harness.sh --leg=control --clients=8
GODOT_BIN=~/.local/bin/godot sh scripts/shard_seam_harness.sh --leg=on --clients=128

# the sets this diff can move
GODOT_BIN=~/.local/bin/godot JOBS=2 sh scripts/godot_test_runner.sh --set net
GODOT_BIN=~/.local/bin/godot JOBS=2 sh scripts/godot_test_runner.sh
```

Harness output (leg on, 8 clients):

```
[seam] leg=on clients=8 crossing=8 ticks=242 clients_with_band=8 boxes_carried=648
       seat_foreign=3 owner_rows_served=3 coord_band_rows=3 coord_band_forwarded=81
       coord_band_refused=0 seat_requests=81 seat_refusals=0 last_refusal=-
[seam] cost leg=on band_us_max=152 band_budget_us=6000 boxes_per_request=8.0
       messages_at_cap=39 clients_at_cap=312
SEAM HARNESS PASS leg=on
```

```
[seam] leg=off ... clients_with_band=0 ... coord_band_refused=161
       seat_refusals=160 last_refusal=read_budget_spent
SEAM HARNESS PASS leg=off
```

```
[seam] leg=control clients=8 crossing=8 ticks=242 clients_with_band=1
       boxes_carried=367 coord_band_forwarded=367 seat_requests=367
SEAM CONTROL OK leg=control 367 messages for 8 clients over 242 tick(s),
       1 client(s) with a band -- the per-client protocol loses the rest
```

## 6. Gates

| gate | result |
|---|---|
| `test_seam_band` (in `[net]` + `DEFAULT_SET`) | 73 passed, 0 failed |
| `[net]` set | 59 passed, 0 failed |
| `smoke` set | 28 passed, 0 failed; `test_autoload_audit` re-cut cairn's 131,806 -> **131,846** (+40 for this hop, both reasons in the test comment) |
| `--lint-sets` | OK (892 declared, 941 runnable, 49 pinned `[untriaged]`) |
| `shard_seam_harness.sh` | PASS on `on`, `off` and `control` |

The boot-budget re-cut is the only bound touched, it is a budget with a
documented re-cut history, and the +40 lines are the caller half of this hop
(`tick_service.gd` box list + flush + split, `coordinator_service.gd` box
counters). No new file, no UI screen (`AUTOLOAD_CLOSURE_BANNED` clean). The
branch was rebased onto `e4cb5ffb` (cairn moved to T0G392 mid-round); every set
above was re-run on the rebased tree, and the budget comment keeps both rounds'
reasons in order.

## 7. Next hop, scoped but NOT built here

1. **The narrow first-borrow snapshot** -- the owner reads its whole scope and
   filters to the union today; `scope` is already a field on the request, so the
   hop is to make the OWNER derive a per-union scope prefix (the subtree that
   can contain the box) and diff only that. Needs its own fails-first: the same
   union must answer the same rows from the narrower read.
2. **The second stream** -- a seat that pushes band changes to the client every
   tick instead of merging them into the AOI diff (the AOI diff is a full-box
   rebuild today). Needs a per-client sequence and a client-side apply.
3. **The fleet** -- `seam_partner` answers `""` with three shards, and a box list
   can straddle two seams; the union would have to be split per owner.
