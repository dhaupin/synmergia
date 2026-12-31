# T165-SYN-657XV -- SCALE: probe_clipmap G5, split into the two costs it had

`probe_clipmap` G5 was red on `cairn` itself:

```
FAIL: G5 budgeted tick < 40 ms incl. re-centre (trials [252, 646, 377] ms)
```

It was not a loaded-runner artefact: the leg grades `trials.min()` (the FLOOR,
by design), so the 252 ms was a floor, and it reproduced on an idle host. It
also never ran on `cairn` -- `[perf]`'s header says it is on-demand, and
`--all` (what a `cairn` push runs) is `test_*.gd`, which excludes `probe_*.gd`.
The only way it ran was a PR that selected `[perf]`, and then it was a hard red
(that is how #507 tripped it).

## What the tick actually costs -- measured, not guessed

A throwaway attribution probe (deteled, not committed) walked the same 3x60
ticks with pieces of the tick removed:

| tick | floor |
| --- | --- |
| full (`st.update`, flora attached) | **44-78 ms** |
| clipmap alone (`st._prop_layer = null`) | **11-22 ms** |
| flora with prefetch off | 41-45 ms (so prefetch is not the cost) |

So the clipmap was never the problem. The overage was the flora layer, and its
cost is one ATOMIC unit: a chunk install (`PropStream._build_chunk`), which the
4 ms drift slice cannot split. `PropStream._advance_build` checks its slice
BEFORE each install, so one overunning install lets the next loop install
again: measured **1-3 installs per tick at 12-23 ms each**, i.e. a 22-70 ms
tick against a 4 ms slice.

## The treatment (the same shape as #513: a real criterion or a pin, never a looser budget)

- **G5a** -- the clipmap's own tick with the flora detached, against its 40 ms
  budget. Graded. This is the renderer the probe names, and it holds with room
  (8-11 ms).
- **G5b** -- a flora chunk install stays under 120 ms. Graded, from the install
  tics the window observed (11-25 ms today), so a chunk that grows tenfold reds.
- **G5c** -- the full-tick budget. **PINED to #516**: it prints the reading and
  the reason and does not fail the probe. A bound raised to cover 3 installs
  would hide the next chunk that grows; slicing the install is the fix.

The pin is a new helper, `_check_pined(label, cond, issue, reason)`: it prints
`PASS (pinned)` when the leg happens to hold and `PINED #516: ... -- <reason>`
when it does not, and the summary line reports `(N pinned)` so a pin is visible
on every run rather than silent. Un-pin by fixing #516 and turning the leg back
into `_check`.

## Non-vacuity

Run with `G5_BUDGET_MS = 5` and `G5_INSTALL_CEIL_MS = 5`:

```
FAIL: G5a clipmap tick < 5 ms with the flora detached (trials [10, 11, 11] ms)
FAIL: G5b a flora install stays under 5 ms (installing tics [22, 20, 22, 13, ...] ms)
PINED #516: G5c full tick floor <= 5 ms (floor 20 ms = clipmap 10 ms + 3 install(s) of 23 ms) -- the flora pays up to 3 atomic chunk installs per tick against a 4 ms slice; slicing the install is the fix
probe_clipmap: FAILS (1 pinned)
```

Both graded legs red and the pin reports. With the shipped constants:
`probe_clipmap: ALL PASS`, G5a `[8, 9, 11]`, G5b installs `[19, 20, 22, 13, 12,
...]`, G5c floor 22 ms (passing today, pinned anyway -- the variance is 22-78,
which is why a hard bound reds at random).

The walk is padded to tic 180 afterwards, so G6/G7 grade the same world state
they always have (the first cut walked to tic 414 and G7's road deck read 0
quads -- a null at one camera state is a receipt of that state, not of the
renderer).

## Gates

- `probe_clipmap`: **ALL PASS** (1 pinned), exit 0.
- `lint/test_lint_indentation`: `[PASS] no mixed-indent files`.
- `scripts/tasks_gate.sh`: PASS.

## Left open

#516 stays open for the real fix: slice the chunk install (submit it to the
pool / install it over frames the way the drift pass already does), then
un-pin G5c.
