# T0G3WJ-SYN-Y3ZCV -- one allocation door, and it is the store's

`python3 scripts/task_ids.py next --lane SYN` answered `T163` on every call,
so a lane that followed `CONTRIBUTING.md` minted a number the board already
spent and the number gate refused the row. The cause was a second allocator:
`next_key()` computed `max(T### in labs/TASKS.md) + 1` and drew a nonce itself.
`labs/TASKS.md` stopped being the board on 2026-12-31, so that max was the
retired pointer's, not the store's -- the same gap T167, T178, T181, T182 and
T183 each recorded from the other side.

## The fix

`next` no longer allocates. It ASKS the sanctioned door and prints the answer:

```
npx --yes @creadev.org/tasks mint --lane <LANE>
```

- `mint_key(lane, root, runner)` runs the door in the repo root, takes the last
  non-empty stdout line and refuses anything that is not a task key
  (`MINTED_KEY`: `T<number>-<lane-path>-<nonce>`), so a CLI that printed a
  warning or an error line cannot masquerade as a key.
- `_run_mint` maps "no npx", a non-zero exit and a timeout to one `MintError`
  with the command and the door's own last line -- `next` then exits 2 and
  allocates NOTHING.
- `key_already_claimed(key, mention_text)` is the guard the user asked for: the
  board plus the store is scanned for the exact key, and `next` fails rather
  than print an id the board already spends.
- Deleted: `next_key`, `_new_nonce` and the `secrets` import (no caller), and
  the `--offline` flag, which only ever governed the two local scans the door
  replaced.
- `CONTRIBUTING.md` and `labs/subagent-tasks.md` now say the number belongs to
  the store and name the door.

## Receipts

- `python3 -m pytest tests/test_task_ids.py -q` -> **24 passed** (6 of them
  new: the door is called with the sanctioned argv, its answer is printed, a
  board that still holds `T900` does not steer allocation, a key the store
  already spends is refused with exit 2, a non-key answer is refused, and a
  missing `npx` is reported rather than crashing).
- Live proof on this checkout: `next --lane SYN` printed
  `T0G3WJ-SYN-Y3ZCV` (a v2 key minted by the CLI, not a `T###` from the old
  board), and `--json` answered the same key with its base and nonce.
- `python3 scripts/task_ids.py check` -> `task keys ok (0 rows, max T162)`.

## What this does NOT fix (the CLI's own defect, reported next door)

`npx @creadev.org/tasks release <KEY>` does not release the key's reservation:
`labs/tasks/reserved.json` keeps `"state": "held"` and the gate answers
`stale-reservation` for a row that is `done`. What DOES consume a reservation
is `add` (`consumeReservation` in the CLI). Measured here: `next` twice left
two `held` entries; `add --key T0G3WJ-SYN-Y3ZCV` flipped that one to
`released` and left the other alone. That is appstruct's state machine, not
this repo's -- the note that names the mechanism and the patch lands in
`labs/prd-task-logs.md` in the next PR of this round.
