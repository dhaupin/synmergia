# T0G2RP-SYN-7GJ4B -- the journey probe waits on the world, not on a clock

Row: ENGINEERING: the journey probe waits on the world, not on a clock --
cairn's g8 red was a 12 s wall bound, not a broken flow.

## The two reds, and what each one actually was

Cairn run 53222053689 (head `11ce3a67`, the T0G2JW admin-model merge) reddened
two groups:

| group | test | what the log says |
| --- | --- | --- |
| g5 | `test_autoload_audit` | `autoload preload closure over ceiling 129811 > 129800` |
| g8 | `play_full_flow` | `FAIL: world loaded via lobby play (globe)` / `FAIL: the journey entered the world from both flows (1 entry)` |

Both are real, and neither is a broken feature.

## g5 -- the closure ceiling was one merge behind

Measured on the merge: **129,811** lines in the autoload compile closure, 11
over the 129,800 ceiling. The closure was diffed against the commit that set
that ceiling (`a16e4697`, the ladder) with a mirror of the test's own scanner:

- **no new file** entered the closure,
- **no banned UI screen** entered it (all nine `AUTOLOAD_CLOSURE_BANNED` legs
  pass),
- the whole +88 is `core/services/login_service.gd` (+47) and
  `core/services/coordinator_service.gd` (+41) -- T0G2MM's session-handoff work,
  in files that were already boot autoloads.

So nothing was registered wrongly and nothing needed an allowlist entry: the
ratchet was simply stale. The other lane ratcheted it to the measured number
(`c0c3769b`, "lift the boot closure ceiling to the measured 129,811") and then
to 129,850 for the named-landmark builders (`#562`), and this branch's
independent measurement agreed to the line. **This branch carries no audit
change**: taking the incoming ceiling is the honest fix, and the audit stays as
tight as it was (its own number, not a slack budget).

## g8 -- a wall-clock bound, reproduced 4-of-4

`play_full_flow` passed 3-of-3 alone locally, so it was reproduced the way CI
runs it: **four journeys at once** on a four-core host (a CI group boots four
Godot games in parallel).

- **Before**: 4-of-4 failed, always the same two legs --
  `world loaded via lobby play (globe)` (the 12 s `_await_scene` bound) and
  `the journey entered the world from both flows (1 entry)`. One run also
  failed `world loaded via character select (globe)`, the fixed `t=7.5 s`
  schedule step.
- **Attribution**: the same 4-way stress on the pre-merge parent (`f769cc44`)
  failed **4-of-4 with the identical legs**. The race predates the admin-model
  merge; the merge is the run it happened to redden.

The defect is the one this repo already names: *a bound that a slow host can
beat is a race with a clock for a judge*. The probe waited on a clock for the
world, and the globe boot from the lobby auto-play outlasts 12 s when four
games share four cores.

### The fix -- every wait is on STATE, with a ceiling

| wait | before | after |
| --- | --- | --- |
| leg 1 world entry | fixed schedule step `t=7.5 s` | coroutine: `await _await_scene("GlobeWorld", 60)` |
| leg 1 Play press | assumed armed 0.3 s after the class pick | polls until `not play.disabled` (30 s ceiling) |
| `_await_scene` default | 8 s | 30 s |
| leg 2 armed Play | 6 s | 30 s |
| leg 2 lobby auto-play | 12 s | 60 s |
| leg 2 world | 12 s | 60 s |

No assertion moved: the same 31 legs run, in the same order, and the journey
still has to enter the world from **both** flows. Only the bound that judges a
slow host changed.

## Receipts

- `play_full_flow` alone: PASS (34 s), 3-of-3 before the change.
- Four concurrent journeys, **before**: 4-of-4 failed, `28-29 passed, 2-3
  failed`.
- Four concurrent journeys, **after**: **4-of-4 passed**, each `31 passed, 0
  failed`, 78 s wall.
- `test_autoload_audit` + `play_full_flow` on the rebased tree (cairn
  `f0c540dd`): 2 passed, 0 failed.
- `sh scripts/tasks_gate.sh`: PASS.
