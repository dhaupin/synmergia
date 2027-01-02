# T0G35E-SYN-MSX0S -- the first hop of 50 x 100: the seam read, and the cap

Two doors, both proven fails-first. The design row (T0G33P-SYN-8ZKNJ, #604)
settled the shape; this row builds the first hop it scoped and nothing more.

## Deliverable 1 -- a client on a seam READS the foreign band

The hole, measured before any code: `TickService._compute_aoi_diff` boxes the
LOCAL tree only, so a client whose AOI box spans a shard seam got NOTHING for
the foreign chunks. Not a cost -- a hard edge at every seam.

The read is `game/core/services/seam_band.gd`, and it is one file because the
law, the row selection and both mesh doors are the same contract:

* **The seam is a PAIR.** The lower shard id stands west, the higher east, and
  `foreign_box` answers which half of an AOI box the seat does not own. A mesh
  with no neighbour, or with two or more, has no single partner
  (`CoordinatorService.seam_partner` returns `""`), so a seat asks for nothing.
  A fleet needs routing and this is not it.
* **The owner answers a DELTA after the first borrow.** First ask: the rows in
  the box from its own T3 (`get_full_scope_snapshot`). After that: `tree.diff`
  against the root it last answered, so a static band costs an empty delta.
* **The rows are the four-slot shape the wire already carries**
  (`[path, old_hash, new_hash, value_bytes]`, a T3 diff row) encoded through
  NetworkManager's ONE codec (`encode_wire_payload`), so a borrowed row and a
  tick row cannot drift apart.
* **One request in flight per peer.** A refresh issued before the last one
  answered only queues mail the seat cannot use, so it coalesces (250 ms).

`CoordinatorService` carries it as a THIRD stage inside its existing 50 ms
budget: `_read_band_stage` resolves the owner, forwards to that shard's topic,
and forwards the answer back, all under the tick's own deadline and under its
own cap `COORD_ROUTE_READ_MAX_US` (6000 us, env-overridable). A tick never
waits on another shard -- the stage defers and counts, exactly like the route
stage. `TickService` is the caller: one drain per tick (`_seam_pump`) and one
merge per client whose box crosses (`_seam_merge`).

**The fails-first door.** A ZERO read budget refuses every request BY NAME
(`read_budget_spent`), the seat DROPS the band it held (a stale band would make
the leg vacuous), and the refusal is counted on BOTH sides.

### Receipt 1a -- two shard processes, one client on the seam

`sh scripts/shard_seam_harness.sh` boots the Python mesh broker, a coordinator
process and TWO shard processes on the real TCP bus. `shard_1` (seat) holds a
client 2 m west of the seam with a 250 m AOI, so its box spans chunks -3..2 and
half of it is `shard_2`'s; `shard_2` (owner) holds four rows east of the seam.
The client is MODELLED (a position and a box); everything else is real -- the
ENet transport is already receipted by `scripts/mesh_scale_harness.sh`.

```
LEG on  (COORD_ROUTE_READ_MAX_US=6000)
[seam] leg=on seat_foreign=3 owner_rows_served=3 coord_band_rows=3
       coord_band_forwarded=53 coord_band_refused=0 seat_requests=53
       seat_refusals=0 last_refusal=-
SEAM HARNESS PASS leg=on

LEG off (COORD_ROUTE_READ_MAX_US=0 -- the fails-first door)
[seam] leg=off seat_foreign=0 owner_rows_served=0 coord_band_rows=0
       coord_band_forwarded=0 coord_band_refused=121 seat_requests=121
       seat_refusals=120 last_refusal=read_budget_spent
SEAM HARNESS PASS leg=off
```

Read the numbers: at a zero budget the seat asked 121 times, held ZERO foreign
rows, and both sides counted the refusal. 53 forwarded requests carried only 3
rows because the world was static after the first borrow -- 50 of them were
empty deltas, which is the delta law working.

**Proven before the change.** With `_read_band_stage` removed from
`coordinator_tick` (a pre-change coordinator), the ON leg fails on exactly the
three lines that matter:

```
SEAM HARNESS FAIL leg=on the seat holds NO foreign rows (the read did not land)
SEAM HARNESS FAIL leg=on the owner served no rows
SEAM HARNESS FAIL leg=on the coordinator carried no rows
[seam] leg=on seat_foreign=0 owner_rows_served=0 coord_band_rows=0
       coord_band_forwarded=0 coord_band_refused=0 seat_requests=23
```

### Receipt 1b -- the in-process law (`test_seam_band.gd`, 32 legs)

Three real bus identities on the memory bus (coordinator, shard_1, shard_2)
pin the law, the delta, the stage's counters, the refusal, the stale drop, the
production caller (`TickService._seam_merge` lands rows under their OWN chunk
keys) and the pair law. Fails-first: with the budget gate removed the zero
budget legs go red (`S5 a zero read budget answers with a REFUSAL, not a
band`) and the run aborts at the missing refusal -- 23 passed, 1 failed.

## Deliverable 2 -- the roster refuses what the socket refuses

`ShardManager.player_connected()` turns a body away at the cap it advertised,
but `CoordinatorService._handoff_move` bumped `player_count` with no cap check:
a handoff could book OWNERSHIP onto a shard that then refused the SEAT, and
neither door had said no. `handoff_player` now refuses at the SAME number the
socket enforces -- the target's registered `max_players`, defaulting to
`GameConfig.Network.MAX_PLAYERS` -- by name: **`target_full`**. The refusal is
counted in `get_handoff_stats().refusals` like every other refusal code, and it
changes NOTHING (owner, presence, both counts, no signal).

`test_handoff_cap.gd` (20 legs) pins the refusal, its count, the control (the
same handoff with one seat free LANDS and both counts move by one), that the
default cap IS `GameConfig.Network.MAX_PLAYERS` and the socket's `MAX_PLAYERS`,
and the exact boundary (2/2 refuses, and `same_shard` is still refused by its
own name first).

**Proven before the change:** with the cap check removed the same file reads
`10 passed, 10 failed` -- C1/C2/C5 all red, C3 (the control) still green.

## Gates

* `[net]` 58/58 (both new tests filed there), `[smoke]` 28/28.
* `test_autoload_audit` raised its closure ceiling to 131,418 (+248), with the
  reason in its own comment: `seam_band.gd` is a NEW file BOTH autoloads use,
  so it is boot-path by construction. No UI screen entered the closure.
* `--lint-sets` OK; `gen_fleet_packs.mjs` regenerated (the unfiled pack moved
  with the two new tests).

## What this round does NOT do

* No routing for a fleet (a seam is a PAIR, by law and by name).
* No client-transport change: the seat still holds ONE socket; the borrow is
  pulled through the coordinator, not pushed as a second stream.
* No chunk-scoped owner snapshot yet: the first borrow filters the owner's
  whole tree (`scope=""` on the wire, so narrowing it later is not a wire
  change). Measured cost of that first borrow is the next lever.
* `assign_player_to_shard` (the raw placement door) is still uncapped on
  purpose: a shard must be able to take its own players at login. The cap is a
  law of the HANDOFF door.
