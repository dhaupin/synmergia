# T0G3WJ-SYN-4CF3X -- the release door that cannot release

A `done` row whose reservation stays `held` fails `sh scripts/tasks_gate.sh`
with `stale-reservation`, and the message tells you to release it. There is no
door that will: `npx @creadev.org/tasks release <KEY>` answers `done unowned
(nobody held it)` and leaves `"state": "held"` in `labs/tasks/reserved.json`.

Measured on `@creadev.org/tasks@0.5.0` this round:

- `release` drops the OWNER only, and only when one is set; `set --status done`
  clears the owner first, so the command has nothing left to do.
- `claim` refuses a `done` row, so the workaround is reopen -> claim -> release
  -> done, which rewrites the row's status three times.
- `add` DOES consume a reservation (`consumeReservation()` in `dist/cli.js`):
  the key minted for the allocator fix flipped `held -> released` the moment
  `add` wrote its row. So the defect only bites a row that arrived any other
  way -- a `set`, a hand edit, or a lane file restored by a merge union, which
  is the common case after two branches add rows.

## What this round does about it

Documents the mechanism and the patch in `labs/prd-task-logs.md` (the doc that
owns the store's tooling and already tracks the appstruct work on #138). The
fix belongs in appstruct: `reserved.json` and its state machine are the CLI's,
and a repo-side rule ("always hand-flip `held`") would normalise the workaround
instead of the door. This round hand-flipped exactly one entry
(T0G3VD-SYN-DGZED) because no door would, and that is the receipt.

Nothing in synmergia changes here beyond the note -- deliberately: a second
implementation of the reservation state machine in this repo would be the
"one source per concept" defect the store exists to avoid.
