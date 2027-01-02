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

## Gates

`[net]` 58/58, `[smoke]` 28/28, `--lint-sets` OK, fleet packs regenerated. The
autoload closure ceiling moved to 131,418 (+248) with its reason in the test's
own comment: `seam_band.gd` is a new file both autoloads use, so it is
boot-path by construction.

## Not this round

No fleet routing (a seam is a pair), no client-transport change (the seat
still holds one socket), no chunk-scoped owner snapshot yet (`scope=""` rides
the wire, so narrowing it later is not a wire change). `assign_player_to_shard`
stays uncapped on purpose: a shard must take its own players at login, and the
cap is a law of the HANDOFF door.
