# T0G3AM-SYN-C347A -- the seam box list: one message per PAIR per tick

Branch `net/pair-band-batch` off `cairn` at `43875f09`. Second hop of the 50x100
network design, filed straight onto the first (`T0G35E-SYN-MSX0S`, PR #614):
the first hop made a boundary client's foreign half READABLE; this one makes
that read scale with the clients on the seam instead of with the messages.

## What changed

A seam request now carries a BOX LIST -- every crossing client's box -- plus the
UNION of them:

    {"kind": "band_request", "chunk_box": [0,3,0,2],
     "boxes": [["client_a",[0,2,0,2]], ["client_b",[0,3,0,2]], ["client_c",[0,1,0,2]]], ...}

* `SeamBand.union_boxes` / `box_of` / `client_of` -- one reader for a box list.
* `SeamBand.Reader.request(bus, from, owner, scope, boxes, pair)` -- ONE message
  per pair per tick, whatever the client count.
* `SeamBand.Owner.serve` -- ONE tree diff, ONE selection against the union, ONE
  encode, ONE answer; `bytes_per_box` counts what a per-box answer would have
  re-sent (boxes on a seam overlap, so it is always more).
* `SeamBand.Reader.rows_for_box(pair, box, chunk_m)` -- the seat's half: the
  union band split per client box in memory (no message, no tree read).
* `TickService` -- `_seam_merge` records the client's box instead of sending;
  `_seam_pump` flushes the whole list as ONE request per tick
  (`get_seam_stats()` grows `batches` and `boxes_sent`).
* `CoordinatorService` -- `band_boxes` / `band_boxes_max` count the boxes a
  forwarded request carries, beside the message counters.

## Two holes the batch exposed (both closed here)

1. **The seat REPLACED its band on a delta.** Apply-a-delta is "these rows
   changed"; replacing threw the unchanged rows away, so the band went empty on
   the first quiet tick. `Reader.apply` now merges by path (a `new_hash == null`
   row is a tombstone and leaves the band).
2. **A DELETED row carries no position**, so the box test could not place it and
   a deletion could never leave the seat's band. `Owner.serve` keeps the rows it
   last SENT per requester and places a tombstone by where that band said it was
   (`tombstone_rows` counts them).

And the delta law itself was unsound under N per-client requests: the owner keeps
ONE baseline root per REQUESTER, so the 2nd..Nth client of a tick were answered
as deltas against the 1st client's borrow -- rows they never received. The
harness measures exactly that on the old protocol: **1 of 8 clients kept a band**.

## Fails-first (proven by reverting each law, one at a time)

| reverted | legs red |
|---|---|
| the batch (per-client requests in `_seam_pump`) | 8 (all B6: 3 messages instead of 1, and all three clients' bands empty) |
| the delta merge (`_replace` on a delta) | 3 (B3 merge, B3 tombstone, B5 dropped-rows counted) |
| the tombstone placement in the owner | 2 (B3 tombstone, B5 dropped-rows counted) |

## Cost, measured (two-process harness, real TCP broker, real coordinator)

Leg `on` at `COORD_ROUTE_READ_MAX_US=6000`, 8 s seat hold, 242 ticks:

| clients | requests | ticks | clients with a band | boxes/request | band_us_max |
|---|---|---|---|---|---|
| 8 | 81 | 242 | 8/8 | 8 | 152 us |
| 32 | 81 | 242 | 32/32 | 32 | 302 us |
| 128 | 81 | 242 | 128/128 | 128 | 507 us |

* **The message count does not move with the client count** (81 at 8, 32 and 128
  clients): requests follow ROUND TRIPS (one per pair per tick), never clients.
* Marginal cost of a box: (507 - 152) / 120 = **2.96 us**; intercept ~128 us.
  Inside the 6000 us cap that is `(6000 - 128) / 2.96` = **~1,984 boundary
  clients in ONE request** -- up from the first hop's **56 messages at the cap**
  (6000 / 107 us). That is the "56 toward thousands" number.
* The union answer is also cheaper on the wire: 3 clients inside a 250 m AOI
  share rows, so ONE union band carried 4 rows where per-box would have sent 9
  (`bytes_per_box > bytes`, leg B2).

Leg `control` (the OLD protocol, same 8 clients, `--per-client`): **367 messages
for 8 clients and 1 client with a band** -- the defect, measured on the same
stage. Leg `off` (cap 0) is unchanged: refused by name (`read_budget_spent`),
zero foreign rows, counted on both sides.

## Deliberately NOT in this hop

* the narrow first-borrow snapshot (the owner still reads the whole scope and
  filters: `scope` stays `""`);
* the second stream to the client (the seat still merges into the AOI diff);
* routing a box list to more than one owner (a fleet is not a pair).

## Gates

* `test_seam_band` -- **73 passed, 0 failed** (was 32 legs, now the box list, the
  union, the split, the delta merge, the tombstone, the per-client CONTROL, the
  budget door and the production caller's one-batch-per-tick).
* `[net]` -- **59 passed, 0 failed**. `smoke` -- **28 passed, 0 failed** (the
  `test_autoload_audit` budget is re-cut to **131,846**, +40 on cairn's 131,806
  for T0G392: caller code in `tick_service.gd` / `coordinator_service.gd`, reason
  in the test comment). Both sets were re-run after the rebase onto `e4cb5ffb`.
* `--lint-sets` -- OK (892 names declared, 941 runnable, 49 pinned).
* `sh scripts/shard_seam_harness.sh` -- **PASS** on all three legs (8 clients).
