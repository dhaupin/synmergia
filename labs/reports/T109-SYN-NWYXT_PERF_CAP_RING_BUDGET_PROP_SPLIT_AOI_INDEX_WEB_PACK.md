# T109-SYN-NWYXT -- perf round 2: cap/ring install budget, prop_layer streaming/builders split, Phase 4 AOI index, web pack re-export

Task key: `T109-SYN-NWYXT` (`task_ids.py next --lane SYN --offline`; absent
from `origin/cairn` at `438927fa` before the push). Picks up the performance
lane after
[`T108-SYN-PMQH4`](./T108-SYN-PMQH4_PERF_MODEL_PROP_TEXTURES_DETAIL_INSTALL_BUDGET_PROP_SPLIT.md)
and closes its follow-ups in order: the cap/ring one-shot installs, the
`prop_layer.gd` streaming/builders split, and a scale hunt for 10k players
(measured first, then the biggest reasonable win in one batch); then
re-exports the web pack because the tree changed what it contains.

## 1. Where this batch started

- **Cap/ring installs** (`globe_clipmap.gd`): `_commit_cap` and `_commit_ring`
  called `_install_mesh` inline (one-shot). Measured headless before the
  change: sync install cap 3.50 ms, rings 5.87-7.40 ms; cold rebuild cap tick
  6.04 ms, ring ticks `{0: 8.88, 1: 15.65, 2: 6.02, 3: 12.52, 4: 12.77}` ms;
  incremental re-centre ring ticks 9.71-17.35 ms.
- **`prop_layer.gd`**: 5,130 lines after T108; only the layout law moved to
  `prop_layout.gd`, streaming and builders stayed inline.
- **Scale at 10k players** (scratch probe, headless, 10,000 entities, 50
  clients, 5,200-entry tick diff): Phase 2 warm 52.98 / 55.48 ms per tick
  (4.97 us/entity; regen 35.8 ms, decay 6.5-6.7 ms, step 3.9-4.2 ms);
  Phase 4 AOI 392.52 / 391.08 ms for 50 clients = **7.850 / 7.822 ms per
  client**, single `_compute_aoi_diff` 7.17-7.97 ms/client. At 2,000 clients
  that is ~15.7 s per tick; at 10,000 clients ~78 s. Root cause:
  `_compute_aoi_diff` rescanned the whole diff and called `bytes_to_var` per
  entry for EVERY client. Picked as the biggest reasonable win for this
  batch (Phase 2 is documented as a measured follow-up, not touched).
- **Web pack**: `web/game.pck` 35,713,012 B, sha256 `01a8be17...e33c`
  (`web/game.pck.hash`) was exported before T108/T109 changed scripts and
  texture imports, so the preview pack was stale.

## 2. The batch

| # | Follow-up | Status | Receipt |
|---|---|---|---|
| 1 | Cap and ring installs on a tick budget | BUILT | `_commit_cap`/`_commit_ring` produce `_install_begin` states drained by `_advance_build`; cold rebuild stages all job kinds. Cold cap tick **6.04 -> 2.81 ms**, ring ticks **8.88-15.65 -> 3.95-7.48 ms**, incremental re-centre ring ticks **2.97-9.00 ms** (was 9.71-17.35); staged == sync mesh; `test_detail_install_budget` 23/0 |
| 2 | Split `prop_layer.gd` streaming + builders | BUILT | `prop_stream.gd` (1,931 lines) + `prop_builders.gd` (3,220 lines) hold static modules; `prop_layer.gd` is a 958-line facade; behaviour batches 8/0 and 6/0; `test_prop_module_split` 25/0 |
| 3 | 10k-player scale win | BUILT | Phase 4 per-tick AOI index + linear merge + LOD tier reuse: **7.85 -> 1.24 ms/client** warm (**-84 %**), single `_compute_aoi_diff` **7.97 -> 0.91 ms/client**, routing level with pre-T109 on mixed + 5,200-entry diffs; `test_aoi_scale_index` 11/0, `test_phase4_zone_aoi` 32/0 |
| 4 | Re-export web pack | BUILT | `web/game.pck` 35,713,012 -> 35,919,036 B (+206,024 B), sha256 `a7d5825f...d1da`; `web/game.pck.hash` left to CI (T107 precedent) |

## 3. What changed

**1. Cap and ring installs on the same tick budget (`game/scenes/worlds/globe_clipmap.gd`).**
`_commit_cap(job, st, stw)` and `_commit_ring(job, level, st, stw)` no longer
call the synchronous `_install_mesh`; they set `job["install"] = _install_begin(kind, level, arrays, water)`
exactly like the detail install. `_advance_build` drains any pending
`job["install"]` through `_install_step` inside the tick budget and appends
`_installed_name(kind, level)` to `loaded` only when the mesh lands.
`_advance_cold_build` now stages every job kind (removed the `if k == "detail"`
special case). `_install_mesh` stays the synchronous wrapper, pinned by
tests. New data check in `test_detail_install_budget` (D6) proves an
incremental re-centre stages ring/cap installs, and D5 proves the staged
cap/ring mesh is identical to the sync mesh.

| measure (headless, before -> after) | before | after |
|---|---|---|
| sync install cap (unchanged, reference) | 3.50 ms | 3.08 ms |
| sync install rings (unchanged, reference) | 5.87-7.40 ms | 5.79-6.08 ms |
| cold rebuild cap tick | 6.04 ms | 2.81 ms |
| cold rebuild ring ticks 0..4 | 8.88 / 15.65 / 6.02 / 12.52 / 12.77 ms | 3.95 / 4.48 / 3.97 / 7.48 / 6.89 ms |
| incremental re-centre ring ticks | 9.71-17.35 ms | 2.97-9.00 ms |
| cold rebuild tick p50 / p99 / max | 2.46 / 41.41 / 147.13 ms | 2.77 / 50.66 / 107.77 ms |
| staged cap at 1 ms budget (test D5) | one 3.08 ms step | 2 steps, max 1.39 ms |
| staged ring at 1 ms budget (test D5) | one 5.79 ms step | 6 steps, p50 1.01 / max 1.25 ms |

The wall-clock p50/p99/max numbers move run to run with host load; the
measured change is the install ticks. `test_detail_install_budget` 23/0
(D4 detail ticks 5.31 / 12.75 ms, max tick 115.11 ms).
`test_perf_receipt` E (asserted draw bill) now waits for the clipmap build
lane to settle (`mesh_pending()==0` plus 3 frames with an unchanged bill)
before measuring: with staged cold installs, a cap/ring install could land
between the D and E bills and move meshes by +4 on a loaded host (seen on
the first CI run; 4/4 local runs 15/0 after the settle loop).

**2. `prop_layer.gd` split (`game/core/world/prop_stream.gd`,
`game/core/world/prop_builders.gd` new, `prop_layer.gd`, six source-pin
tests, `test_prop_module_split.gd`).** `prop_layer.gd` went from 5,130 lines
to **958**; the code moved verbatim (mechanical transform, behaviour
unchanged) into two stateless modules that take `layer` as the first
parameter:

- `prop_stream.gd` -- 1,931 lines: streaming, async derive, prefetch, chunk
  merge, register/unregister, harvest hooks.
- `prop_builders.gd` -- 3,220 lines: mesh/array builders for the prop
  families, details, groves, rock/boulder/tree builders and their caches.

`prop_layer.gd` keeps the state variables, the layout const re-exports and
the facade: every moved method has a thin wrapper with the original
signature (callers and subclasses unchanged), plus the kept functions
(`built_count`, `pending_build`, `cached_count`, `derive_fresh`). Six tests
that pinned source text of `prop_layer.gd` now read the concatenation
`prop_layer.gd + prop_stream.gd + prop_builders.gd` and match the
transformed call text. `test_prop_module_split` extended with T109 legs
(modules exist and are distinct, every module method has a facade method,
line counts, every module constant re-exported by `PropLayer` with the same
value, facade == module parity for the static and instance laws): 25/0. The
first CI run caught five constants that moved with their functions
(`WATER_MARGIN`, `TREE_CLEAR_M`, `DETAIL_CLEAR_M`, `STONE_CLEAR_M`,
`ROCK_DETAIL_SHADER_PATH`; `probe_scatter_ground_law.gd` reads
`PropLayer.WATER_MARGIN`); the facade now re-exports them and the new test
leg pins every module constant, and `test_parse_check` is 1,440 compiled /
0 broken. Behaviour batches: 8/0 (`test_prop_module_split`, `test_prop_batch`,
`test_prop_biome_dress`, `test_prop_ground_agreement`, `test_prop_flora_read`,
`test_prop_flora_round12`, `test_foliage_look`, `test_prop_view_cull`) and
6/0 (`test_prop_async_derive`, `test_chunk_prefetch`, `test_prop_chunk_near`,
`test_grass_carpet_settles`, `test_prop_flora_aaa`,
`test_prop_flora_round10`). `probe_world_perf` after the split: cold derive
53.5 ms/chunk, warm 27.80 ms/chunk, same node/batch/instance counts.

**3. 10k-player scale win: Phase 4 AOI per-tick index
(`game/core/services/tick_service.gd`, `test_aoi_scale_index.gd` new).**
`_build_aoi_index(diff)` runs ONCE per tick and classifies every diff entry
once: zone entries into `zones[zone_id] = {box, items}`, instance entries
into `instances[scope]`, spatial entries (payload decoded once with
`bytes_to_var`) into `spatial["cx_cz"]`, and all other non-empty-payload
entries into one `nonspatial` list; every list keeps `[diff_index, entry]`
pairs in diff order. `_compute_aoi_diff` then only selects per client: its
zone (or overlapping zone boxes), its pinned instance (one override lookup
per client), the non-spatial entries, and the spatial buckets of the AOI
chunks; the lists are MERGED linearly (`_aoi_merge_sorted`) to reproduce the
exact pre-T109 diff order -- a per-client `sort_custom` of a 2,000-entry
center bucket was still ~3 ms/client and was replaced by the merge. The
whole delivery law is unchanged (including "non-spatial entries reach every
client"). The index is cached by diff epoch (`_last_tick_diff` now has a
setter that bumps `_aoi_diff_epoch`, so assignments from tests and probes
invalidate it) or, for direct Phase 4 entry with no Phase 3 stash, by the
hash pair. `_phase4_diff_emit` resolves `_get_client_lod_level(client_id)`
once per client and passes it to `_apply_lod(client_id, diff, lod_level)`
(optional arg, default -1 keeps the old signature) and the payload.

| measure (probe `_scratch_t109_scale`, 10k entities, 50 clients, 5,200-entry diff) | before | after |
|---|---|---|
| Phase 4, 50 clients | 392.52 / 391.08 ms (7.850 / 7.822 ms/client) | 62.92 / 61.76 ms (1.258 / 1.235 ms/client) |
| `_compute_aoi_diff` single client | 7.17-7.97 ms | 0.912 ms |
| `test_aoi_scale_index` A6, 30 calls warm | -- | 1.071 ms/client |
| projected 2,000 clients / tick (linear) | ~15.7 s | ~2.5 s |
| projected 10,000 clients / tick (linear) | ~78 s | ~12.4 s |
| one index build for the 5,200-entry diff (once per tick) | -- | ~10-11 ms (amortized across clients) |
| Phase 2 warm (unchanged; follow-up) | 52.98 / 55.48 ms | 49.70 / 48.44 ms |

The probe numbers are headless GDScript wall clock on this host and include
the A2/A4 test reruns' jitter (single call measured 0.91 ms in the probe and
1.07 ms inside the test runner). `test_aoi_scale_index` 11/0 pins: exact
Dictionary equality with a verbatim copy of the pre-T109 routing on a mixed
diff (near/far zone, spatial in/out of AOI, non-spatial, unpinned instance,
empty payload, malformed entry) and on a 5,200-entry diff; index reuse
(`is_same`) and rebuild on `_last_tick_diff` reassignment; hash-pair
fallback reuse; source pins (`_compute_aoi_diff` never calls `bytes_to_var`
and routes through `_build_aoi_index`; phase 4 resolves LOD once). The
existing `test_phase4_zone_aoi` gate is 32/0.

**4. Web pack re-export.** `sh scripts/export_clients.sh --web-only` with the
pinned Godot 4 binary wrote `web/game.pck`: **35,713,012 -> 35,919,036 B**
(+206,024 B), sha256 `a7d5825ff417367c268cb28b1614a44d2a3e080d285e260a4e14317f5f75d1da`.
The pack now carries the split prop modules, the tick_service and clipmap
changes and the T108 grain `.import` policy. `web/game.pck.hash` is still
`01a8be17...e33c` and is left for CI to refresh (T107 precedent); the pack
file itself is ignored by git.

## 4. Frames viewed

None. None of the four items changes a pixel: the cap/ring and prop split
changes install the same meshes (staged == sync, gated by digest checks),
the AOI index changes only which code does the routing (exact parity pinned
by test), and the web pack contains the same scenes/assets with updated
script code. No frame probe was run or viewed.

## 5. Checks

- `test_detail_install_budget` 23/0, `test_prop_module_split` 25/0,
  `test_aoi_scale_index` 11/0 (new), `test_phase4_zone_aoi` 32/0,
  `test_tick_phase2_systems` PASS, `test_tick_n017_cleanup` PASS.
- `test_perf_receipt` 15/0 (4 direct runs; E settles the clipmap build lane
  before the asserted bill).
- `test_parse_check`: 1,440 compiled, 1 baselined, 0 broken.
- Behaviour batch: `test_prop_batch`, `test_prop_biome_dress`,
  `test_prop_ground_agreement`, `test_prop_flora_read`,
  `test_prop_flora_round12`, `test_foliage_look`, `test_prop_view_cull` 8/0
  (with `test_prop_module_split`); `test_prop_async_derive`,
  `test_chunk_prefetch`, `test_prop_chunk_near`, `test_grass_carpet_settles`,
  `test_prop_flora_aaa`, `test_prop_flora_round10` 6/0.
- `test_perf_receipt`, `test_clipmap_teleport_budget`,
  `test_terrain_splat_skin`, `test_prop_view_cull`, `test_prop_async_derive`,
  `test_phase4_zone_aoi` 6/0.
- `probe_world_perf` after the split: cold derive 53.5 ms/chunk, warm
  27.80 ms/chunk, near chunk 35 nodes / 21 MultiMesh / 9,686 instances /
  8 unique materials.
- Web export: `sh scripts/export_clients.sh --web-only` exit 0;
  `web/game.pck` 35,919,036 B, sha256 `a7d5825f...d1da`.
- Gates: `python3 scripts/task_ids.py check` -> `task keys ok (92 rows, max
  T108)`; `python3 scripts/check_docs_links.py` -> Markdown links OK (327
  files); `sh scripts/godot_test_runner.sh --lint-sets` -> set lint OK
  (807 names declared, 860 runnable tests on disk, 53 pinned untriaged).
- GitHub Actions on the PR head: see the PR checks.

## 6. What was not verified / follow-ups

- No GPU frame or GPU timing: all T109 numbers are headless GDScript wall
  clock; no rendered frame was captured (nothing visual changed).
- **Phase 4 at 10k players is better, not solved:** the projected 10,000
  clients figure (~12 s/tick) is linear from the 50-client probe; the
  remaining cost is the inherent output size (every non-spatial entry is
  delivered to every client under the current law), array copying and the
  network send that the probe does not exercise (`NetworkManager.is_server`
  is false headless). A real 10k benchmark and a look at whether non-spatial
  entries should be owner-only are the next scale steps, but that changes
  delivery semantics and needs its own batch.
- **Phase 2 regen at 10k entities** measured 35.8 ms/tick warm (49.7 ms
  total for 10,000 entities, 4.84 us/entity); not changed in this batch.
- Cap/ring cold ticks still reach ~7 ms for the larger ring levels (ring
  level 3/4: 7.48 / 6.89 ms) and the ring install step at a 1 ms budget
  takes 6 steps; a smaller step chunk would lower the worst tick further.
- `prop_layer.gd` is now a 958-line facade; `prop_stream.gd` and
  `prop_builders.gd` are still 1.9k / 3.2k lines and use `layer.` access
  through the facade, so a future cleanup could narrow the state they touch.
- `web/game.pck.hash` was not refreshed locally; CI owns that file. The
  exported pack was not opened in a browser/preview this run.
- UI icons, class portraits and map textures remain lossless (2D art, out
  of scope since T108).
