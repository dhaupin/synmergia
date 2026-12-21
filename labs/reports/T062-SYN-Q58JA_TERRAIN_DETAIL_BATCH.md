# T062-SYN-Q58JA: terrain boot fix + issue #341 (detail builders wired, near-chunk families batched)

Task key: T062-SYN-Q58JA

Base: `origin/cairn` at b5f0ed50 (with the round-7 commits 7ada90f1..d6771ec0
cherry-picked onto the branch because PR #334 merged cairn without them).
Scope: solve the terrain-lane test failures on latest cairn, then do top-10 win 1
(issue #341): give the 23 dead per-instance detail builders a live caller and
batch the near-chunk families. Checked with a live web frame.

## 1. Terrain-lane failure on cairn: threaded `load_dir` boot race

- `game/core/frame/srv/resource_scan.gd` `load_dir`: T047 made the data scan
  threaded and drained it with `load_threaded_get()`, which blocks on the main
  thread AND pumps the message queue. That flushed every `call_deferred("_run")`
  from the ~305 `SceneTree` tests during `DataService._ready`, so the tests ran
  against a busy root and a half-loaded data set (`TerrainProvider: world_content:
  no record for world 'main'`).
- Fix: poll `ResourceLoader.load_threaded_get_status(path)` with a short
  `OS.delay_usec(200)` wait and call `load_threaded_get(path)` only when the
  status is `THREAD_LOAD_LOADED`; anything else falls back to `load(path)`. The
  get no longer waits, so it no longer pumps deferred calls during boot.
- Merge note (2026-12-21, T050-SYN-P2TVS on cairn): the threaded `load_dir`
  measured a 10% regression (598 ms vs 546 ms for 810 resources) and cairn
  reverted it to the synchronous loop; PR #344 takes cairn's
  `resource_scan.gd`, so this polling drain is not in the merged tree.
- Terrain-lane tests now pass on the new base: `test_prop_batch` (ALL PASS),
  `test_sundered_sea_swim` (57 checks / 0 failed), `test_prop_flora_round10`,
  `test_prop_flora_round12`, `test_prop_flora_aaa`, `test_prop_ground_agreement`,
  `probe_deep_garden`, `probe_prop_port_laws`, `probe_prop_layer`,
  `probe_terrain_planet`, `probe_prop_density`, `probe_world_perf`,
  `test_harvest_nodes`, `test_globe_gates_guards`.
- `test_parse_check`: 1372 compiled, 1 baselined, 0 BROKEN (its `--script` mode
  prints the documented autoload-identifier noise). `probe_data_boot` is
  print-only (0 checks), so the runner calls it vacuous; it is not a gate.

## 2. Issue #341: the 23 per-instance detail builders get a live caller

- `game/core/world/prop_layer.gd`:
  - New `place_detail(spec, parent)` builds ONE detail through the per-instance
    law (`_build_detail` -> `_build_flower` .. `_build_pinesapling`) and returns
    the built node; bad specs (missing kind, zero dir, null parent) return null.
  - New static `detail_record(kind, dir, h, overrides)` fills the per-kind
    defaults (the same fields `_derive_details` / `_append_flora_record` read),
    so a hand-placed garnish reads like a scattered one. It carries no `site_id`,
    so `_register_land_harvest` stays silent for paint-only placements.
- `game/scenes/worlds/globe_world.gd`: `_build_biome_landmarks` now calls
  `_dress_biome_landmarks`: every biome landmark (badlands arch, jungle shrine,
  taiga stela, savanna totem, tundra cairn) gets three authored sprigs placed
  through `place_detail` on deterministic bearings, seated on `walk_surface_h`.
  This is the live game caller outside the chunk scatter. `probe_prop_density`
  boots the globe and measures 15 sprigs (34 drawn parts) over the landmarks.

## 3. Issue #341: near-chunk families batched

- Boulders (`FAMILY_BOULDER`, near and far chunks) now go through
  `_build_boulder_batch`: bodies as MultiMeshes (`Boulders`, grouped per lump
  seed, per-site tint through `_boulder_batch_material` + `_boulder_color`),
  moss caps as one coloured MultiMesh (`MossCaps`, `_moss_batch_material`), rim
  collars as one MultiMesh (`BoulderCollars`). Each boulder keeps one invisible
  `BoulderBody` mesh with `PropCollider.attach` (climbable), the near-tree
  pattern. `_build_boulder` stays as the single-builder law and test fixture.
- Deep beds (`_build_deep_bed`) are MultiMesh batches inside the grove node:
  `Kelp<plant_k>` (unit tapered cylinder scaled along the strand), `Spire<plant_k>`
  for trench vents, `Reef`, `TrenchStone`, and one-instance hidden `Stump<k>`
  batches. The rng draw order is the old one, so bed layout is unchanged; spires,
  reef and stones now ride `_tangent_basis` (upright along their own radial).
  `game/entities/deep_garden_binder.gd` walks `GeometryInstance3D`, so
  MultiMesh batches keep their `visible` + `plant_k` meta toggling.
- Near trees (`_build_near_tree_batch`) regain their vine hangs as a `NearVines`
  MultiMesh (shared `_vine_material()` now also used by `_build_tree`): batched
  jungle canopies keep hanging threads, and the old `probe_prop_port_laws` A3
  leg is green again (plus A11 counts the `BoulderCollars` batch).

## 4. Tests updated and added

- `game/tests/test_prop_batch.gd` new legs: B7a-d `place_detail` builds a node
  for all 22 detail kinds, places into the caller's parent, refuses bad specs,
  and `detail_record` fills defaults / honours overrides; B8a-c a boulder chunk
  batches its bodies, keeps one climbable `PropBody` per boulder, and leaves no
  loose per-boulder mesh; B9 the globe dresses landmarks through `place_detail`.
- `game/tests/test_sundered_sea_swim.gd`, `game/tests/probe_deep_garden.gd`:
  count painted instances (MultiMesh instance_count) and `GeometryInstance3D`.
- `game/tests/probe_prop_port_laws.gd` A3 (NearVines instances), A11
  (BoulderCollars batch); `game/tests/probe_terrain_planet.gd` D skips
  MultiMeshInstance3D paint and counts `BoulderBody` bodies;
  `game/tests/probe_prop_density.gd` counts the `Boulders` batch and checks the
  landmark dress; `game/tests/test_prop_ground_agreement.gd` A9 follows the
  batched strand source.

## 5. Live web frame

- Re-exported the web content pack (`Web Default` preset): `web/game.pck`
  17,502,332 bytes, `web/game.pck.hash` 22a845e29737d452fdfdbeba6db2d7d5f5a92e2370f6f08307ec86f3528ca304.
- Served `web/` on port 3001 and loaded it in the cloud browser
  (`game.pck?v=22a845e2...` confirmed in the network log). Walked the real flow:
  Start -> Continue offline -> Create New -> Human -> Warrior -> Enter World.
- Saved frame: `game/captures/agent/web_t050_world.png` (gitignored): the spawn
  plaza with the Concord gate, textured green ground, HUD and combat log; no
  script or shader errors in the console (only the expected offline probe
  `ERR_CONNECTION_REFUSED` for localhost:8090 and 127.0.0.1:8082).
- First web boot after Enter World takes ~2 minutes while the world scene loads;
  the page is unresponsive during that load and then reaches the world.

## Follow-ups (not in this round)

- Issue #342 client half still open (globe_clipmap `_bind_skin_array` async
  clipmap + web-ci R2 serving; needs R2 credentials and export exclusion).
- `_wildflower_palette` stays (read by `test_prop_flora_round12`); `_lichen_col`
  is still an unused helper.
- Boulders draw from a unit `_rock_mesh` (the `r` argument only keys the cache);
  the batch keeps that parity. Sizing boulders to `BoulderSpec.radius` (3.5-6.5 m)
  is a separate visual decision.
