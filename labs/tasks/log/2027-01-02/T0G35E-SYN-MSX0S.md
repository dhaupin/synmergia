# T0G35E-SYN-MSX0S -- the first hop: the seam read and the handoff cap

Asked for: exactly two deliverables, both fails-first (prove the failure
before the change). The design row (T0G33P-SYN-8ZKNJ, #604) scoped the hop;
this row builds it and nothing more.

Full report: `labs/tasks/reports/T0G35E-SYN-MSX0S_SEAM_FIRST_HOP.md`.

## 1. A client on a seam reads the foreign band

`game/core/services/seam_band.gd` is the whole read law in one file: the seam
is a PAIR (lower id west, higher east), `foreign_box` names the half the seat
does not own, the owner answers a FULL band first and a DELTA after
(`tree.diff` against the root it last answered), and every row keeps the
four-slot wire shape through NetworkManager's ONE codec. `CoordinatorService`
carries it as a THIRD stage inside the existing 50 ms budget under its own cap
(`COORD_ROUTE_READ_MAX_US`); `TickService` drains once per tick and merges the
band into the client's AOI diff under its own chunk keys.

The fails-first door: a ZERO read budget refuses by name
(`read_budget_spent`), DROPS the band the seat held, and is counted on both
sides -- so the foreign half is ABSENT and COUNTED, never stale.

Receipts:
* `scripts/shard_seam_harness.sh` -- TWO shard processes + broker + coordinator
  on the real TCP bus. Leg on: seat holds 3 rows that exist only in shard_2's
  tree, owner served 3, coordinator carried 3, 0 refusals. Leg off
  (`COORD_ROUTE_READ_MAX_US=0`): 0 foreign rows, 121 refusals counted by the
  coordinator, 120 by the seat, `last_refusal=read_budget_spent`.
* Fails-first proven: with `_read_band_stage` removed, the ON leg fails on the
  three lines that matter (no foreign rows, nothing served, nothing carried)
  while the seat still asked 23 times.
* `test_seam_band.gd` 32/32 (three bus identities in one process); with the
  budget gate removed the zero-budget legs go red and the run aborts at the
  missing refusal.

## 2. The roster refuses what the socket refuses

`handoff_player` now refuses at the SAME number `ShardManager.player_connected`
does -- the target's registered `max_players`, default
`GameConfig.Network.MAX_PLAYERS` -- by name: **`target_full`**, counted like
every other refusal and changing nothing. A handoff can no longer book
ownership onto a shard that will refuse the seat.

`test_handoff_cap.gd` 20/20; fails-first proven at `10 passed, 10 failed` with
the cap check removed (the control leg stays green, so the red is the cap).

## What the read COSTS (the number the design asked for)

Measured on the two-process receipt, against `COORD_ROUTE_READ_MAX_US`:

| leg | cap | worst stage tick (`band_us_max`) | share of cap | share of the 50 ms tick |
|---|---|---|---|---|
| on  | 6000 us | 109 us | 1.8% | 0.22% |
| off | 0 us    | 107 us | -- | 0.21% |

The pair is the finding: with the cap at ZERO the stage still spends 107 us a
tick to refuse, so the door's fixed per-tick overhead is ~107 us and the rows it
carried (3 rows / 348 B) cost ~2 us on top. **The cap prices REQUESTS, not
bytes** -- 6000 us buys ~56 boundary clients asking in one tick, not the 500 a
50 x 100 fleet puts on one seam. Coordinator tick stayed p99 300 us / max 437 us,
0 of 599 ticks over the 50 ms budget. Owner: `fulls=1, deltas=79` for 80 asks.

Next hop (scoped, not started): one message per PAIR per tick carrying a BOX
LIST, so one request pays for many clients at the same cap.

## Gates

`[net]` 59/59, `[smoke]` 28/28, `--lint-sets` OK, fleet packs regenerated, and
the two-process harness both legs PASS. The autoload closure was re-cut to
131,545 (+255, measured on the rebased head) under cairn's new budget law
(T0G354): the gate printed the measured value, the reason is in the test's own
comment, and `seam_band.gd` is a new file both autoloads use -- boot-path by
construction. One harness defect found and fixed rather than re-run: both legs
reused ONE broker port, so the second leg died on EADDRINUSE ("broker never
became ready") -- the port is now allocated per leg.

## Not this round

No fleet routing (a seam is a pair), no client-transport change (the seat
still holds one socket), no chunk-scoped owner snapshot yet (`scope=""` rides
the wire, so narrowing it later is not a wire change). `assign_player_to_shard`
stays uncapped on purpose: a shard must take its own players at login, and the
cap is a law of the HANDOFF door.
