# T0G2JW-SYN-HAZST -- EXPERIENCES: the admin model (three ranks, body first)

**Lane:** SYN (Experiences) · **Branch:** `cairn`
**Date:** 2027-01-01 · **Row:** `labs/tasks/SYN.md`

## The ask

Three ranks, and every privileged power behind a logged-in GM-class body.

The old model had one key: the account LEVEL. `AdminCommands` asked
`PermissionManager.get_player_level(caller_id)` and stopped there, so anything
that could name an id at `ADMIN_LEVEL` could `/shutdown` the server. The second
key existed in DATA (`data/gates/gate_warden_keys.tres`: role 0 + the
Skywarden token) and had **no caller in the game** -- the gate was written, and
nothing asked it.

## The ladder

`game/core/admin/admin_rank.gd` (new, static, no autoload):

| rank | keys |
|---|---|
| `NONE` | nothing |
| `GUIDE` | a logged-in **GM-class body** (role 0, session book) |
| `GM` | + the **Skywarden** in the ride ledger (the keyring's token mounts) |
| `ADMIN` | + an **OWNER-level account** |

- `of_player(pid, account_level)` reads the keys through
  `WardGateService.keys_held(pid, gate)` -- the same per-leg reader that
  service already used for `role` / `mounts` / `items`. The rung is a property
  of the BODY, never of a claim the client sends.
- `required_for_level(level)`: `PLAYER -> NONE`, `MOD -> GUIDE`,
  `ADMIN -> GM`, `OWNER -> ADMIN`.
- `rank_from_keys(keys, level)` is the pure rule, so the combinations are
  testable without a world.
- `GameConfig.Security.OWNER_LEVEL = 200` is now a constant: the
  `PermissionManager.Level` enum's own comment claimed it matched
  `GameConfig.Security` while `OWNER` had no counterpart there.

A GM-class body is keyed at entry (`RideService` grants the Skywarden to a
warden), so the live floor is `GM`; `GUIDE` is what a REVOKED keyring leaves --
the suspension the rung exists for. Pinned live: revoke, the rung drops; grant
back, it returns.

## The door law

`AdminCommands.admit(cmd_name, caller_level, rank)` is the ONE place both keys
are checked, and it returns `{ok, reason, message, needed_rank}` with a reason
(`unknown` / `level` / `no_admin_body`) so a refusal can say which key failed.
`execute_command` calls it and audits the reason.

The top rung now owns the server-level acts: `shutdown` and
`invalidate_sessions` moved from `ADMIN_LEVEL` to `OWNER_LEVEL`, so
`Admin` has a real door instead of being an unreachable rung.

## The keyring gets its caller

`WardGateData.opens` names DOORS. Until now the list was decorative.

- `WardGateService.gate_for_door(door)` resolves the gate whose `opens`
  contains the name; `can_enter(pid, door)` is its verdict, and an unknown door
  is CLOSED (never defaulted open).
- `AdminToolbar._open_dashboard()` asks `can_enter(admin_id, "admin_shell")`
  before it builds the panel.
- `_get_admin_id()` used to invent `"admin_test"` when nobody was logged in --
  a client claim with a body behind it. It returns `""` now, and the door
  refuses.

## Tests

`game/tests/test_admin_rank.gd` (45 legs, filed in the `ui` set beside
`test_ward_gate_closed`):

1. the ladder: order, labels, `at_least`, an unknown rank reads `none`;
2. `required_for_level` + parity with `PermissionManager.Level` (OWNER
   included);
3. `rank_from_keys` in every combination, including the two failures that
   matter: no body is `NONE` at any level, and a body without the mount is
   `GUIDE` even at OWNER;
4. the LIVE rung through `GameManager.notify_player_entered_world` and
   `RideService` (plain body at OWNER -> `NONE`; GM body -> `GM`; OWNER ->
   `ADMIN`; revoke -> `GUIDE`; re-grant -> `GM`);
5. the door law at each rung, with the server acts refused to a GM and
   admitted to an Admin;
6. the consumer: the keyring names `admin_shell`, the gate resolves it, a
   normal body is sealed, and the toolbar source asks `can_enter`.

**Negative control:** making `rank_from_keys` answer `ADMIN` for a body-less
key set fails 4 legs (a normal body is NONE, the Guide/Admin rungs, and the
door's `no_admin_body`). Reverted.

Two harnesses had to seat a real keyed body, which is what the door now
requires: `test_gm_teleport` (it set `local_player` but never fired
`player_entered_world`, so the session book was empty) and
`test_net_lobby_admin_panel` (its toolbar leg had no player at all).

## Receipts

- `test_admin_rank` 45/45 PASS (negative control: 4 FAIL).
- `test_gm_teleport`, `test_net_lobby_admin_panel`, `test_ward_gate_closed`,
  `test_admin_data_census`, `test_admin_catalog`, `test_gate_service`,
  `test_roster_and_dispatch`, `test_gm_indicator` PASS.
- `--set smoke` 27/27 PASS, `--set ui` 262/262 PASS.
- `sh scripts/tasks_gate.sh` PASS (40 rows, 3 open, 0 errors).
- The autoload closure budget moved 129000 -> 129500 for
  `core/admin/admin_rank.gd` (~140 lines, `AdminCommands` preloads it).

## Follow-ups

- `labs/reports/` (pre-adoption receipts) still holds keys no lane lists; the
  gate grades `labs/tasks/reports` only, which is the documented split.
- A GM body is auto-keyed at entry, so `GUIDE` is only reachable by revoking
  the Skywarden. If a "Guide without a mount" is wanted as a normal state, the
  auto-grant is the line to change.
