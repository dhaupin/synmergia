# T164-SYN-Q9KZD -- TERRAIN: the teleport tick's fall search rides the pool (T164)

A teleport re-centre ran the cliff/waterfall fall search **inline on the main
thread**. `GlobeClipmap._maybe_update_waterfall` called
`TerrainGen.cliff_fall_site` directly, and that derive is a 33x33 exact sweep
of `terrain_height` -- 1,089 samples -- so every re-centre paid it as a stall
before the chunk build had even started.

The fix is the shape the repo already uses for cold work: the search is
submitted to the pool and the answer is collected on a later frame. The
waterfall pass consumes the cached site; a frame that arrives before the task
finishes simply skips it, which is what the pass did on its first frame
anyway.

## The measurement

`test_clipmap_teleport_budget` leg T7b times the two halves on the same
clipmap, same seed, same centre:

| path | update tick |
|---|---|
| inline derive (the defect) | **386.7 ms** |
| submitted to the pool (the fix) | **0.67 ms** |

That is the whole receipt: the tick that used to stall the frame for ~0.4 s now
costs sub-millisecond, and the task id is observable in the same leg, so the
test fails if the work silently stays inline.

T7c re-checks 15/15 sampled points against the synchronous law, so the pool
answer is not a different answer -- it is the same site, later.

## Gates

- `test_clipmap_teleport_budget`: **16 passed / 0 failed**.
  - T1 re-centre ticks `[76.199, 23.024, 44.429] ms` (fastest 23.02 ms; bound
    250 ms / 1000 ms; the old synchronous path was ~4,200 ms).
  - T5 `async_shutdown` keeps an in-flight cold rebuild (2408.7 ms) and drains
    pending 8 -> 0; T5b proves the drain is idempotent.
  - T7a/T7b/T7c as above.
- `test_terrain_shape_t149`: exit 0.
- `test_lint_indentation`: 5 passed / 0 failed (the T7 block was renormalized
  to tabs -- 331 replacements -- before the commit).
- Full runner (`scripts/godot_test_runner.sh`, 4 jobs): 27 passed / 0 failed,
  wall 124 s.
- `scripts/tasks_gate.sh`: PASS.

## The knock-on it explains

`probe_clipmap` G5 ("budgeted tick < 40 ms incl. re-centre") read
`[252, 646, 377] ms` on `cairn` before this fix and `[56, 77, 102] ms` after
-- the same leg, same host, same seed, a 4-6x improvement on the floor. G5 is
still red, because the remaining cost is the chunk build inside the re-centre,
not the fall search; that residue is filed as its own finding (issue #516)
rather than widened into this row.

## Shipped

PR #512 into `cairn`, merged `9fcebef3`. Files: `game/scenes/worlds/globe_clipmap.gd`,
`game/scenes/worlds/terrain_gen.gd`, `game/tests/test_clipmap_teleport_budget.gd`,
`scripts/testsets.conf`.
