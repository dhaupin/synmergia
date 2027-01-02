# T179-SYN-J4AN7 -- the anti-cheat detector's inputs: four doors wired, one check deleted

Task key: `T179-SYN-J4AN7`. Lane: Experiences (security branch). Link: #405.

## The gap, in one sentence

`AntiCheatService` had a full set of detectors and, for four of them, no input
at all: nothing ever marked an agent seat, nothing ever exempted a GM body,
nothing ever recorded a break, and the frame hook only trimmed buffers -- so a
clean anti-cheat gate meant "nothing was ever looked at", not "nothing
suspicious happened". A fifth check could not be fed by any shard, because the
thing it measured does not exist in this game.

## What this round changes, door by door

| door | before | now |
|---|---|---|
| **agent seats** | `register_player(pid, is_agent)` was called with the default `false` from telemetry, and nothing else | `GameManager.player_entered_world` marks the seat from `character_data.controller_type` -- the SAME input `FairnessService` reads -- and an implicit seat is UPGRADED, because movement telemetry registers a body before the world says what it is |
| **GM exemption** | `set_movement_exempt` had no caller; `is_exempt` had no reader | `register_player` asks `PermissionManager.is_admin` and exempts the seat where it is born; `validate_movement` reads the public predicate |
| **breaks** | `record_idle` had no caller, so the idle book was always empty | one telemetry heartbeat (`_touch`) records a silence of at least `IDLE_MIN_MS` (60 s) as a BREAK when the body speaks again -- the observable a shard actually has |
| **the pass** | analysis fired only every 50 actions inside `record_action` | `_process` runs the analysis pass: a profile is judged when it has taken telemetry since the last pass and `ANALYSIS_INTERVAL_MS` (30 s) has elapsed, so a body that goes quiet still has its last batch judged and a busy one is not re-analyzed 60x a second |
| **response-time variance** | `_check_response_variance` read `profile.response_times`, which only `record_action`'s `response_time_ms` parameter could fill -- and no caller ever passed it | DELETED, with the field, the parameter, the evidence key and `_calculate_avg_response_time` |

## The one correction this round did NOT need

The first cut of this round read `validate_movement`'s exemption line as
inverted (`if delta <= 0.0 or _exempt_players.has(player_id): return false`) and
"fixed" it to return `true`. `test_anticheat_limits` leg 7 failed at once --
"GM was flagged" -- because the contract is `true == VIOLATION`, so `false` is
the correct answer for an exempt body. The line is right; what it lacked was a
caller. The round keeps the documented semantics, uses the public predicate,
and the new gate asserts the contract in both directions.

## A crash the new gate found in the detection path

`_r_gamelog()` answers null in script mode and during early boot, and the
service called `.info()` / `.warn()` / `.error()` on it unguarded -- so the
VIOLATION path threw before it could return, which is why the new test's
negative control ("a plain body at 500 m/s is a violation") failed until it was
fixed. All nine log sites now go through one guarded writer (`_log(level,
message)`). A detection must never depend on the logger existing.

## And a defect this round inherited and repaired

`backend_factory.gd`'s `"parcel_trades"` manifest line (added by #577, this
lane's previous row) was indented with four SPACES inside a tab-indented
dictionary. The indentation lint calls a file that mixes leading tabs and spaces
a parse error, and `#577` only ran the `economy` set, so the smoke gate never
saw it. One tab fixes it; the lint is green again.

## Receipts

`game/tests/test_anticheat_inputs.gd`, filed beside `test_anticheat_limits`:

| leg | rule |
|---|---|
| 1 | an exempt body reports NO violation at 500 m/s; the same velocity on a plain body DOES (control), and clearing the exemption restores the limit |
| 2 | a seat `PermissionManager` calls admin is exempt at registration; a plain seat is not |
| 3 | the world's `controller_type` upgrades an implicit seat to AGENT; a human controller does not |
| 4 | a 2 min silence is recorded as ONE break; a 1 s gap is not |
| 5 | the pass runs THROUGH `_process`, judges telemetry, clears its counter, and skips a profile with no new telemetry |
| 6 | the response-time path is gone (source scan) and the feedable checks survive (positive control) |

**Fails-first, measured**: with the GM-at-birth wiring, the agent upgrade, the
`_touch` heartbeat and the `_run_periodic_analysis()` call each removed, the
suite goes **3 legs red, then leg 5 red** when the call alone is removed; every
file was restored byte-identical afterwards.

## Gates run here

- `test_anticheat_inputs` (new), `test_anticheat_limits` (its GM leg is the one
  that caught the wrong "fix"), `test_parse_check`, `test_autoload_audit`
  (ceiling 130,720, measured 130,714, with its receipt), the indentation lint.
- `--set combat --set smoke` (JOBS=2): 85 passed, 1 failed -- the indentation
  lint, which was the inherited `backend_factory.gd` defect above; green after
  the one-tab fix.
- `--lint-sets`, `scripts/tasks_gate.sh`.

## What is deliberately NOT here

- The statistical checks keep their current weights; this round makes them
  FED, it does not re-tune them. A weight change without a live data set to
  measure against is a guess with a receipt stapled to it.
- `FairnessService` still derives its own agent flag from the same signal. That
  is two readers of one signal, not two copies of a law; folding the two
  services is a different row.
