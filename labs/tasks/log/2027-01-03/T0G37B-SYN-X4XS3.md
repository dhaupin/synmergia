# T0G37B-SYN-X4XS3 -- a refusal receipt quotes the window that fired

The dupe block landed (#578) and was fired on a live headless server: a hero walked in through the real doors (`Start playing` -> `Continue offline` -> `Create New` -> `Choose Human` -> `Play Warrior` -> `Enter World`), 130 same-item `grant` calls went through the agent door, and 100 landed while 30 were refused. The block held, the caller refused (`InventoryComponent: Item duplication detected`), and the admin receipt appeared in the same run.

The receipt was wrong. Every line read:

    ADMIN: Item duplication refused: offline_209484 -> item_brass_fitting x1 (0 in 60s)

Zero, while 130 creations had been refused. The gate branch passed a literal `0` for a per-item count the cross-id gate never measured, so the one signal an admin gets understated the event to nothing.

`security_receipt.refusal` now takes `per_minute = -1` plus a `gate_code` for that branch and prints `(gate: gate_denied)`; the per-item meter branch keeps passing its real count. The same live run, after the fix:

    ADMIN: Item duplication refused: offline_168333 -> item_brass_fitting x1 (gate: gate_denied)
    ADMIN: Item duplication refused: offline_168333 -> item_brass_fitting x1 (101 in 60s)

Both shapes now quote the window that fired and nothing else.

## The GM exemption, proved through the chain rather than a flag

#578 left the exemption reading `AntiCheatService.is_exempt`, which is populated by `register_player` from `PermissionManager.is_admin`, which for a live seat is the GM class. The old leg set the exemption flag directly, so it proved the reader and not the chain. L7b now registers a GM-class body in `EntityService` (the door `PermissionManager._character_class_id` reads), asserts the seat is a GM, an admin, and exempt after its own `register_player`, and then asserts its 105 creations answer `exempt` with NOT ONE receipt.

## Receipts

- `test_security_check_polarity` (12 legs, 38 checks) -- L2c 3 checks, L7b 5 checks.
- `test_autoload_audit` 131,295 <= 131,295. The +5 is the gate-branch comment; the receipt file stays out of the closure (loaded on first refusal).
- Live, before the fix: 130 grants, 30 refused, receipt `(0 in 60s)`. Live, after: receipt `(gate: gate_denied)` and `(101 in 60s)`.

## What #578 and #579 close (one page for the round file)

**#578 (T0G2W6-SYN-N631A) -- a check that fires is the violation, not a clean read.**
`SecurityService` registered `teleport_check`, `speed_hack_check`,
`item_duplication_check` and `input_anomaly_check` as `TOP_WINS, default_allow =
false`, and every door then read `if result.allow == true: report a violation`.
Two inversions that could never agree: the engine answered "deny" by default, and
the door turned "allow" into "cheat". The result was a detector that answered
CLEAN for every input -- including a genuine 100+/minute item flood -- with a
live caller on the pickup path (`InventoryComponent.add_item`), so the blind
door was in front of every item in the game. #578 closed it by making the rule
answer the engine's own question (the predicate measures, a fired check DENIES)
and by replacing the two-valued return with a three-state verdict --
`cheat` / `clean` / `unevaluated` -- so "the check could not run" can never read
as clean again. A check that cannot run now says so loudly and lets an honest
pickup through; the three dead doors were deleted rather than kept as aliases.
The refusal also leaves ONE admin-facing receipt (durable `ADMIN:` log line plus
one `ADMIN_ALERT` per admin from the single role gate), so a blocked dupe is
visible to a human, not only to a log file.

**#579 (T184-SYN-E43R5) -- an incoming parcel reaches the other side.**
A trade mailed to another player landed in the sender's own inbox because the
delivery path keyed off the local seat instead of the parcel's recipient. #579
replaced the toast-shaped `_notify` with a durable notice predicate: the parcel
row records its recipient, the notice is written for the recipient, and the
predicate -- not a transient UI call -- decides who is told. A restart keeps the
row, so the notice survives the process.

**Together they close the same class of defect:** a security (or delivery)
decision that was taken from the wrong source -- a rule read backwards, a
verdict that folded "unknown" into "clean", a recipient read from the local
seat. In both cases the fix was to make the decision read its own record and to
leave a receipt that a human can see.

**What is still open, and was measured this round:** the receipt's *content* --
it read `(0 in 60s)` while 130 creations had been refused (fixed here), and the
GM exemption is pinned through the role-gate chain rather than a flag.
`SecurityService.get_player_permission_level` remains a stub that returns the
default player level for every id, so today the ONLY admin is a GM-class
character; that is documented in `permission_manager.gd` and is the next
structural finding in this lane, not a regression.

## Mop-up: the three red PRs

### #633 / #634 -- the two `check` jobs were a malformed board row, not a test

Both `Task Keys` runs end with `sh scripts/tasks_gate.sh`, and that step exits
**2** when a row is out of the store's vocabulary or out of its sorted seat.
Reproduced with the workflow's own command on the branch:

```
tasks: labs/tasks/SYN.md#L106: "in review" is not one of todo, in progress, blocked, cancelled, done [bad-status]
tasks: labs/tasks/SYN.md#L106: T0G37C-SYN-K7P2M is out of order; run creadev-tasks fmt [row-order]
```

`in review` is not a status the store knows; the row also sat at the end of the
file instead of its sorted seat. Both rows are now `in progress` and seated by
the pinned CLI's writer, and the gate answers `PASS (107 task(s), 7 open, 0
error(s))`. The ~15 s before the exit is `npm exec` resolving the pinned CLI --
which is why the annotation carried only the Node 20 warning and no test name.

### #624 -- `test_room_party_clear` on g8: not a clean-cairn failure

Same runner, same command CI uses, measured today:

| tree | what ran | result |
|---|---|---|
| clean `origin/cairn` @ `40f931a3` | the test alone, after a fresh `--import` | 3/3 green |
| clean `origin/cairn` @ `40f931a3` | the test in a 6-boot load (`JOBS=6`), 3 rounds | 18/18 green |
| clean `origin/cairn` @ `43875f09` | the whole g8 selection, `JOBS=4` | 109/109 green |
| the branch, rebased onto `893f55ae` | the test in the same 6-boot load, 5 rounds | 30/30 green |

Wall time 31 s against `PER_TIMEOUT=240`, so not a timeout either. The diff
touches no party, room or combat code.

**The trap that fakes this red.** A fresh worktree has no `.godot` class cache,
and the first run there fails the test 5/5 with `Identifier "SeamBand" not
declared` / `"A11yExposureData" not declared` -- an engine cascade that reads
exactly like a test failure. After `godot --headless --path game --import` the
same tree is 3/3 green. Import before believing a red.

**What was changed instead of a blind fix.** Legs E and F now print the fight's
wall seconds against its 180 s cap beside the sim seconds and frame count
(`wall 10.2 s of the 180 s cap`). No assertion reads the numbers; the pass
conditions are untouched. The next red names its own cause -- a loaded runner or
a stalled cast door -- instead of leaving "a test group did not pass" as the only
evidence. The party lane still owns the flake.

### Housekeeping

- #624 rebased onto `893f55ae`; the ceiling conflict resolved at the **measured**
  closure (`RE-PIN` says `131851`), audit green.
- The first resolution had taken the branch's copy of `labs/tasks/SYN.md`, which
  dropped the seven rows cairn gained (108 -> 101 tasks, ten
  `unknown-report-key` errors). Cairn's board is restored with this row seated
  on it: `PASS (109 task(s), 7 open, 0 error(s))`.
- `test_security_check_polarity`, `test_room_party_clear` and
  `test_autoload_audit` re-run green on the rebased head.
