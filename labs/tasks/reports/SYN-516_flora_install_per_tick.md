# SYN #516 -- one flora chunk install per tick

Task lane: T165-SYN-657XV (probe_clipmap G5). Issue: #516.

## The defect

`PropStream._advance_build` measured its 4 ms slice BEFORE an atomic chunk
install, then fell through to the next loop. A chunk install is one call
(`_build_chunk`), 12-25 ms, so an install that overran the slice did not stop
the tick: the promotions loop and the build loop could each start another
install in the same tick. Measured (probe_clipmap G5c, 2026-12-31): **1-3
installs per tick, 22-70 ms full ticks against a 4 ms slice.**

## The fix

`_advance_build` now sets an `installed` flag after a chunk install and the
build loop is gated on it (`while not installed and ...`). A tick pays at most
ONE install; the rest of the queue waits for the next tick. The promotions
loop breaks on its install too, so a promotion and a build can never both land
in one tick.

`game/core/world/prop_stream.gd` only. G5's budget is untouched (the owner's
call: G5c stays pinned).

## Receipts

`probe_clipmap` (perf set, `JOBS=2 GODOT_BIN=~/tools/godot/godot sh
scripts/godot_test_runner.sh --set perf`, 7 passed / 0 failed, wall 107 s):

```
PASS: G5a clipmap tick < 40 ms with the flora detached (trials [17, 15, 21] ms)
PASS: G5b a flora install stays under 120 ms (installing ticks [25, 9, 10, 30, 9, 10, ...] ms)
PINED #516: G5c full tick floor <= 40 ms (floor 55 ms = clipmap 15 ms + 1 install(s) of 30 ms)
PASS: G5d a tick installs at most one chunk (measured 1 per tick)
probe_clipmap: ALL PASS (1 pinned)
```

- **G5d is the new graded leg** and it is a COUNT, not a timing: `most_per_tick
  <= 1`. It is the fix's own receipt and it cannot drift with box load.
- G5c stays PINED (owner's call). It now reads **1 install per tick** where it
  used to read 1-3, so the floor is the clipmap tick plus one install instead
  of up to three.
- G5a/G5b are unchanged; G5b's 120 ms ceiling is still the per-install bound.

## What is NOT done (and why)

The full step-slice -- a chunk installing over several ticks (partition, then
one family per step, node detached until the last step) -- was implemented,
measured green on G5a-G5e (install ticks fell to 7-10 ms, floor 21-34 ms), and
then **withdrawn**: with installs spanning ticks, `probe_clipmap`'s G10 cold
build (`st.pending_jobs()` > 0 at the cove) never drained, so G10c-f failed
with 0 core verts. The cold build stalled even with the flora detached during
the drain, so the interaction is between the longer-lived flora worker
pipeline and the clipmap's `WorkerThreadPool` cold tasks -- not a bug in the
slice itself, but not understood well enough to ship. Evidence: `[g10dbg]`
showed `pending=8` held for 9000 updates with `cold=true`.

Follow-up: re-attempt the step-slice with the cold build's task scheduling
pinned first (e.g. the flora submitting at most one job while an install is in
flight), and re-run G10.
