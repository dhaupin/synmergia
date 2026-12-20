# T008-SYN-NTYW4 -- deterministic data sync ordering

Task key: T008-SYN-NTYW4

`bun scripts/sync_godot_data.ts --check` failed on a clean `cairn` tree: 54
categories reported ordering-only drift and `vocab` differed, because
`fs.readdirSync` returns entries in filesystem-dependent order while the
mirror stores records in insertion order. The same script could therefore
write a different file on two machines with the same data.

## What changed

- `scripts/sync_godot_data.ts`
  - `buildVocab()` sorts the schema `.gd` files before reading them, so
    `vocab.enums`, `vocab.byClass` and `vocab.fieldEnums` have one order.
  - `scanDir()` sorts directory entries before walking them, so every
    category's records are inserted in one order (recursively).
  - Category discovery was already sorted.
- The regenerated mirror is byte-identical to the checked-in
  `src/data/godot_data.json` except `lastSyncedAt` (which the check ignores),
  so no mirror content changed and the timestamp stays at HEAD.

## Checks

- Before: `bun scripts/sync_godot_data.ts --check` exited 1 with
  `FAIL 54 drifting categories`.
- After: `bun scripts/sync_godot_data.ts --check` exits 0 with
  `[sync:check] the web mirror is current (58 categories read from game/data/**/*.tres)`.
- Ran the sync in two temporary trees where `fs.readdirSync` returned normal
  and reversed entry order: the two outputs are byte-identical except
  `lastSyncedAt`.
- `python3 scripts/task_ids.py check`: task keys ok.

Not run: full web build and TypeScript lint (no `node_modules` installed in
this sandbox).
