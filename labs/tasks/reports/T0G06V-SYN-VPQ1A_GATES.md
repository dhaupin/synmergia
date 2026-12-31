# Engineering: the gates nobody ran (T0G06V-SYN-VPQ1A)

Written 2026-12-30. Everything below was measured on this sandbox
(4 cores, Godot 4.7.2 at `~/tools/godot/godot`), except where a line says
otherwise.

## 0. The short version

- **59 tests were pinned as `[untriaged]`.** Fourteen of them were a bare list
  with **no reason at all** -- the ratchet's own header says "every line below
  has been RUN and carries the reason it cannot be a normal set member", and
  these fourteen had never been run. That is a gate that is not a gate: a pin
  is invisible, and `--lint-sets` only asks that the name resolve.
- **Running them found three reds**, and none of them was "the box":
  - `test_prop_module_split` -- the prop facade had drifted: four module
    functions (`_grass_band_has_node`, `_grass_lattice_ground`,
    `_kelp_tone_color`, `_ripple_instances`) and one constant
    (`REED_RIPPLE_SHADER_PATH`) had no `PropLayer` facade entry. **Fixed**
    (four one-line wrappers + one re-export, the file's existing pattern).
  - `play_vertical_slice` -- its door leg compared the hero's **room** id to
    the destination **zone** id, so an instanced dungeon could never satisfy
    it. **Fixed** (resolve the room's `base_zone_id`); it now reads
    `zone=instance_0 (base=zone_dungeon_forest_depths)`.
  - `test_clipmap_teleport_budget` -- **RED, and left red**: the fastest of
    three 1,300 m teleport ticks is **401.8 ms** against a 250 ms bound, while
    the same log measures a *synchronous* cold derive at 360 ms. The teleport
    tick is doing about one whole cold derive on the main thread. Filed as
    issue **#489** for the terrain lane; the bound was **not** loosened (a
    perf bound exists to catch exactly this).
- **14 promoted, 59 pins -> 45, no new pins**: `[smoke]` +1, `[world]` +5,
  `[data]` +4, `[world-slow]` +4.
- **The playthrough driver was not removed.** `AGENTS.md` said it was; it was
  not. Three slices exist, all run headless, all now in a set.
- **The heal-on-write leg is green** (`test_combat_feedback_bridge`), fixed in
  #478; the receipt is `rows=1 ["heal you 5"]` with no regen rows beside it.

## 1. Item 1 -- "the full 831-test run"

The 831 is stale: the tree now carries **910 runnable tests**, **865** of them
named by a set, **45** pinned. The full sweep is `--set all` (every area set,
deduped); `--all` is *every* `test_*.gd` on disk and therefore includes the
pins, which cannot pass by definition (a pixel receipt needs a GL stack), so
`--all` is not the honest full run -- `--set all` is.

The sweep itself is **not** this lane's local job: `AGENTS.md` carries the
owner's standing instruction (2026-12-02) to leave the full run to
`godot-ci.yml` (which runs it on every push to `staging`), because four
concurrent Godot boots is the heaviest thing the sandbox does. I started
`--set all` at JOBS=2 to see its shape, measured ~17 s of CPU per test
(~2 h at JOBS=2 on this box), stopped it, and ran the areas this change can
actually move instead: `[smoke]` (27/0), the five promoted `[world]` members
(5/0), the four promoted `[data]` members (4/0), the three playthrough slices
(3/0), `test_combat_feedback_bridge` (1/0) and the 29 prop/terrain tests that
touch `PropLayer` or the clipmap (29/29 green).

**And then the full sweep really ran, on CI.** `workflow_dispatch` of `sets: all`
on the PR head ([run 52918905893](https://github.com/dhaupin/synmergia/actions/runs/52918905893))
is **green: 850 passed, 0 failed** across eight groups (107/107/106x6) plus the
mesh soak, in ~6 minutes. That is the row's "full 831-test run" -- the count is
850 now, and every one of them ran on the tree this PR ships.

## 2. Item 2 -- the playthrough driver

`play_vertical_slice` (917 lines), `play_world_loop` (288) and
`play_dungeon_run` (223) are the vertical slice, split so each file keeps a
meaningful stall guard. All three were pinned with no reason; all three run
**headless**:

| test | covers | wall |
|---|---|---|
| `play_vertical_slice` | hero in a zone, quest given/accepted/killed/paid, reload, level, shop, craft, a level-gated door, an instance boss, death + respawn, a class skill, an emote | 59 s |
| `play_world_loop` | the body half: physics, input, a mounted skeleton, a live animation player | ~25 s |
| `play_dungeon_run` | two live rooms, two wardens, one payment, a cleared room refusing to re-arm | ~25 s |

They boot a real world or a real room, so they belong in `[world-slow]`
(nightly / on demand), not the PR gate -- the same split this lane made for the
100 s+ probes in T162. `test_crash_gate` (the crash half of the runner's
verdict law, 16 s, boots the real runner twice) joins them there;
`test_vacuous_guard` (the zero-checks half, 5 s) went to `[smoke]` so the
verdict law runs on every PR.

`AGENTS.md` is corrected in the same PR: the four *old* slices
(`playthrough_{core,shop,progress,social}`) are gone, but the vertical slice is
alive and now gated.

## 3. Item 3 -- the terrain probes

The T107/T108 block was one undifferentiated pin list of nine names. Triaged:

| test | law | verdict |
|---|---|---|
| `test_terrain_texture_import` | tracked `.import` policy: BC3/RGTC + mipmaps, clipmap binds compressed arrays | headless, clock-free -> **`[world]`** |
| `test_grain_texture_import` | model/prop grain texture import policy | headless, clock-free -> **`[world]`** |
| `test_terrain_module_split` | `terrain_layout.gd` facade parity | headless, clock-free -> **`[world]`** |
| `test_prop_module_split` | `prop_layout`/`stream`/`builders` facade parity | headless, clock-free -> **`[world]`** (was RED) |
| `test_detail_install_budget` | staged smooth/install steps **< 60 ms** | green here (23/0), but a wall-clock leg -> **stays pinned** |
| `test_prop_async_derive` | WorkerThreadPool derive parity + budget info | green here, wall-clock bounds -> **stays pinned** |
| `test_clipmap_teleport_budget` | fastest teleport tick **< 250 ms** | **RED** (401-494 ms) -> stays pinned, **issue #489** |
| `probe_t107_terrain_skin_frames`, `probe_t108_grain_texture_frames` | rendered frames + VRAM counters | needs a GL stack -> **stays pinned** |

The four that moved are the ones a 4-job PR runner can promise: they read data
or script metadata and never look at a clock.

The teleport finding, in full, because it is the interesting one:

```
[info] cold synchronous derive of the spawn chunk on the main thread: 360.4 ms
[info] teleport update() call: 493.60 ms   (the old synchronous build_all tick ~4,193 ms)
FAIL: T1 teleport ticks [493.6, 404.439, 401.829] ms (fastest 401.83, bound 250 ms)
```

Every trial is over the bound, which is the test's own discriminator ("one
descheduled tick is the machine; a regression moves ALL trials"). A box that
derives a chunk in 360 ms cannot spend 400 ms submitting a derive, so the
teleport tick still runs one derive itself -- `update()` calls
`_start_cold_build()` *and* `_advance_build()`, and then
`_prop_layer.update(player_pos)` for the same jump. #489 hands the clipmap and
the prop teleport path to the lane that owns them, with these numbers.

## 4. Item 4 -- the heal on write

`test_combat_feedback_bridge` (in `[smoke]`), leg "the hero's own heal writes
one log row":

```
PASS  another body's heal writes NO hero log row  (rows=0 [])
PASS  the hero's own heal writes one log row      (rows=1 ["heal you 5"])
```

The defect was that the regen tick writes a `heal you 1` row per tick, so a
test that healed and then counted rows saw its own heal plus the tick's. Fixed
in #478 by topping the hero up before the window; the leg is green and it is
the reason the row keeps the "heal on write" in its title.

## 5. The 45 that stay pinned

Unchanged in kind, now each with a measured reason: 17 pixel receipts (need a
GL stack), 8 benchmarks (a number for a human, not a pass/fail), 5
diagnostics (assert nothing), 3 wall-clock budget gates (above), 2 two-peer
harnesses, `lint/lint_helpers` (not a SceneTree), `probe_abort_fixture` (the
crash-gate specimen), `play_session` and `globe_driver` (need a display, with
the xvfb recipe in the comment).

## 6. Gates run

| gate | result |
|---|---|
| `scripts/godot_test_runner.sh --lint-sets` | OK -- 865 names, 910 runnable, 45 pinned (was 59) |
| `--set smoke` | 27/0, 116 s on this 4-core box (budget 90 s is a CI-runner number; it was already ~111 s here) |
| promoted `[world]` members | 5/0 |
| promoted `[data]` members | 4/0 |
| `[world-slow]` playthrough slices | 3/0 (59 s + ~25 s + ~25 s) |
| `test_combat_feedback_bridge` | 1/0 |
| `node scripts/gen_fleet_packs.mjs` | regenerated, 685 unfiled |
| `scripts/tasks_gate.sh` | PASS (10 tasks, 8 open, 0 errors) |
| full sweep, CI (`sets: all`) | **850/0** in 8 groups + mesh soak, 6 min |

## 7. What the full CI run found -- a CI bug, not a test bug

The PR's diff selects `all` (`scripts/testsets.conf` is an `all` path), so
`godot-ci.yml` ran the **whole sweep in eight groups** on the PR. Seven groups
were green; `godot (g3)` was red on exactly one test -- `test_grain_texture_import`,
the one this round had just promoted:

```
FAILED: G1 every grain .import is VRAM compressed (compress/mode=2):
        bad=["plaster","plaster_n","roof","roof_n","stone","stone_n","wood","wood_n","stone_grain","stone_grain_n"]
FAILED: G1 every grain .import generates mipmaps (mipmaps/generate=true): bad=[... all 10 ...]
FAILED: G1 grain normals are normal maps (normal_map=1 => RGTC_RG): bad=[... the 5 normals ...]
```

It is green locally, in a fresh worktree, after a clean `--import`. So the test
was right and **CI was lying**:

- `godot-ci.yml` caches `game/**/*.import` as a "sidecar" alongside
  `game/.godot`, with `restore-keys: godot-import-4.7.2-` -- a **prefix** match.
- 25 of those `.import` files are **tracked and carry policy** (15 terrain
  skins from R4, 10 grain tiles from T108): `compress/mode=2`, mipmaps on, the
  normals as `normal_map=1`.
- The exact key is `hashFiles('game/**')`, which any game change busts, so the
  near-miss path is the common one -- and it hands back a cache made **before**
  the grain policy landed. The checkout's files were silently replaced by
  lossless ones, and `godot --headless --path game --import` then saw them as
  valid and left them alone. (Terrain passed only because its policy is older
  than the cache entry.)

Reproduced by hand in a throwaway worktree -- clobber the 10 grain `.import`
with the pre-policy settings and the test fails with **the same three lines and
the same `bad` lists**; `git checkout -- '*.import'` restores them and the same
test goes **13/0**.

The fix is two steps in `godot-ci.yml` (the test matrix AND the mesh soak job):
after the cache restore, `git checkout -- '*.import' '*.uid'` -- the **checkout
is authoritative**, and the cache may only fill in the untracked sidecars.

This is the round's real lesson: a gate is honest only if the tree the gate
reads is the tree in git. A cache that shadows tracked files turns a green local
run and a red CI run into a coin toss, and the test that catches it is worth
more than the speed the cache buys.

**The fix is proven in CI, not just by hand.** The first run
([52915392361](https://github.com/dhaupin/synmergia/actions/runs/52915392361))
was red on `g3` with 107/1; a `workflow_dispatch` of `sets: world` on the fixed
commit ([52917298984](https://github.com/dhaupin/synmergia/actions/runs/52917298984))
is **green**: `PASS test_grain_texture_import`, `72 passed, 0 failed` in `g3`,
and all four groups plus the mesh soak green. A re-import is what makes it
work: flipping the policy rewrites the `.import`'s `dest_files` from the two
VRAM variants (`*.s3tc.ctex`, `*.etc2.ctex`) to a single plain `.ctex`, so the
restored `.import` names a dest the stale cache does not contain and Godot
re-imports (measured in a throwaway worktree).
