# T089-SYN-X60TF (R4/R1, cont.) -- named-leaf cleanup, DressMerge v2 rules, and the web pack trim

Task key: `T089-SYN-X60TF`. Continues
[`T088-SYN-63H04`](./T088-SYN-63H04_DRESS_FOLD_REMAINING_WEB_RECEIPT.md) and
takes the "what is left" levers from its section 7.

## 1. Where the remaining levers stood (three read-only probes on the boot globe)

After T088 the default boot globe drew 1,944 `MeshInstance3D` meshes. Three
probes censused what the rules left unfolded:

- **Named leaves (name rule).** 1,056 authored named leaves pass every other
  rule and fail only because a name is a reference handle. 652 are REAL
  HANDLES read by name in tests or runtime (`Quoin` 64, `Reed` 60, `Shard` 60,
  `ShingleCourse` 40, `EaveBracket` 32, `GlyphBar` 32, `SunRay` 32, ...).
  404 are BUILDER-ONLY (set by a builder, read by nothing):
  - `biome_landmark.gd` 195 (five landmarks, no name reader, no count gate);
  - `pans_monolith.gd` 108 (`PillarDrum`, `StakePost`, `PlaqueStep`, ...);
  - `starter_village.gd` 36 (T088 handles; look gates count TorusMesh /
    PrismMesh children by shape -- load-bearing, left alone);
  - `guard.gd` WatchGear 28 (`test_town_watch_round12` asserts the child count
    equals the plan size -- load-bearing, left alone);
  - `capitol_monolith.gd` 9 (`AtticFrame` 8, `PierLampBracket` 1);
  - `blessed_mark.gd` 9 (`Mote` 8 orbit in `_breathe()`, `Halo` 1 -- animated,
    not dress);
  - `water_kit.gd` + `globe_world.gd` 13 (`WaterCorridor_river_*` each carry
    their own material, so a fold would batch nothing; `WaterShell` is a probe
    handle);
  - `tools/gen_marker_models.gd` 5 (`Body` on the five marker GLBs).
- **Multi-surface: 10 meshes, 0 joinable.** 3 Clipmap terrain meshes, 6
  `WaterFalls_river_*` (2 surfaces each, 4-12 verts), 1
  `enemy_training_dummy` (3 surfaces). All 10 are named handles and no surface
  has a same-parent same-material sibling group -- splitting per surface would
  fold nothing today. No code change.
- **With children: 30 nodes**, all single-surface, 218 children, all
  `MeshInstance3D` (0 colliders/Area3D). 22 are auto-named VISUAL group roots
  (19 have >= 2 same-parent same-material siblings); 8 are named (`SunDisc`,
  `LintelFragment0`, six `CapitolPierPlank*`).
- **Culled: 90 meshes, all with the same cull** (`begin 0`, `end 120`,
  `margin_end 15`), 66 auto + 24 named. By (parent, material) there are
  6 groups / 28 leaves at >= 3 with identical cull (4 `PlazaSkirt/Fern*`
  groups, `BiomeLandmarkDress/Fern8`, `Cactus0`) -> 6 merged culled draws.
  These leaves are built by `PropLayer.place_detail` (fern fronds, cactus
  trunk + arms), which had no fold call at all.
- **Mixed state: 6 bout-stone gateway groups.** Each arch's `mat` material had
  3 leaves on layers 1 (2 legs + lintel) and 1 `_box` leaf on layers 2; T088's
  parity rule refused the whole group.
- **Leftover auto groups (not asked, found): 8 groups / 51 meshes.** They are
  built after the T088 fold or outside its root: `ConcordSinkShrine` 19
  (2 groups), `CapitolMoonGate` 16 (3), `VillageMoonGate` 16 (3).
- **wasm trim.** No Godot 4.7.2 export templates exist in this sandbox
  (`~/.local/share/godot/export_templates/` is empty); the official web builds
  already use `optimize=size` and there is no smaller official template.
  Trimming modules/GDExtensions needs a custom template build (engine source +
  Emscripten SDK), out of reach here. Live wire receipt (measured now):
  `game.wasm` 38,820,072 B raw, **9,812,567 B br** at the Cloudflare edge
  (25.3%), already streaming-compiled. The R1 wasm leg stays blocked.
- **Adjacent R1 finding (the real load-bill win).** `game/export_presets.cfg`
  preset.0 "Web" had lost the `captures/*, tests/*` exclude filter that
  preset.1 still carried: the shipped pack baked the whole `game/tests/` tree
  (1,618 entries). The live `game.pck` is 39,785,376 B raw, uncompressed
  (octet-stream is not compressed by CF; the `.br` pck path was tried and
  reverted after #336).

## 2. The change

### 2.1 DressMerge v2 (`game/core/world/dress_merge.gd`)

- **Group key = (parent, material, visual state).** The state is `layers`,
  `gi_mode`, `visible`, `cast_shadow` and the visibility range
  (`begin`, `begin_margin`, `end`, `end_margin`, `fade_mode`). A mixed group
  now SPLITS into one merged draw per state instead of refusing the whole
  group; the merged node copies all of those fields from the host.
- **Culled meshes fold with their own cull.** The `visibility_range_end > 0`
  refusal is gone; the cull is in the key, so a culled leaf joins only members
  with the SAME range and the merged node keeps `end` + `margin` + fade mode.
- **Visual group roots.** An auto-named `MeshInstance3D` whose children are
  ALL `MeshInstance3D` contributes its own mesh to its parent's group and
  stays as a root holding its children (`mesh = null`). A node with any other
  child (a collider, an `Area3D`, a script host) is still left untouched, and
  a second pass skips a stripped root (`mesh == null`). The report adds a
  `stripped` counter.
- Named leaves, skinned meshes, multi-surface meshes and groups below
  `MIN_GROUP` keep their existing rules.

### 2.2 Named-leaf cleanup at the three safe builders

- `game/entities/biome_landmark.gd`: the four primitive helpers no longer name
  their leaves (the label argument is documentation only), and `build()` folds
  the landmark after `PropCollider.attach` (the root name `BiomeLandmark_<kind>`
  and the `place_landmarks` id rename stay). 195 leaves -> 24 merged draws
  (5 taiga_stela, 6 jungle_shrine, 5 savanna_totem, 4 badlands_arch,
  4 tundra_cairn) + 6 leaves below `MIN_GROUP` = 30 nodes.
- `game/entities/pans_monolith.gd`: 16 decorative `.name =` lines removed
  (`PillarBase/Step/Drum/Abacus`, `StakePost/Base/Cap/Collar`, `BannerRod`,
  `PlaqueStep/Stand/Cap`, `BrazierBase/Column/Rim`, `LintelInlay`). Every
  handle the round-12 look gate reads keeps its name (`PlaqueFace/Frame`,
  `BrazierBowl/Ember/Prong*`, `GlyphBar*`, `Streamer*`, `Reed*`, `Shard*`,
  `FallenDrum*`, `LintelFragment*`, `PillarCapital/Breach`, ...). The broken
  pillars fold their SAND courses into 5 merged draws (weight 26 -> 5).
- `game/entities/capitol_monolith.gd`: `AtticFrame` (8) and `PierLampBracket`
  (1) lose their decorative names; both join their house/head material group.

### 2.3 Leftover owners (`game/entities/village_props.gd`)

- `_moongate` folds the 16-block stone approach after `_gate_approach`
  (dark/stone/rune -> 3 draws) before the gate enters the tree; the gate's
  own slab and glow are built later in `_ready`.
- `_concord_shrine` folds before the deferred collider attach; the sigil band
  and the pillar collar keep named torus handles (`SigilBand`, `PillarCollar`)
  so `test_village_look_round10` R6 still pins both tori by shape. 19 leaves ->
  2 merged (stone 14, rune 4) + 2 named tori.

### 2.4 Detail props (`game/core/world/prop_layer.gd`)

- `place_detail` calls `DressMerge.merge_under(built)` AFTER `_cull_since`,
  so the cull is already in each leaf's state: a fern's 5 fronds and a
  cactus's trunk+arms fold into one culled draw; the wrapper node (`Fern35`,
  `Cactus0`, ...) stays as the returned node. 90 culled meshes -> 6 merged
  groups (weight 28) + 62 single = 68 nodes.

### 2.5 Perf bill (`game/core/utils/perf_receipt.gd`)

- `draw_bill` no longer counts a `MeshInstance3D` with `mesh == null` as a
  mesh: a stripped visual group root draws nothing. It still counts as a node.

### 2.6 Web pack trim (`game/export_presets.cfg`, `game/tests/test_export_texture_quality.gd`)

- Both Web presets now exclude `captures/*, tests/*, data/art/*` (plus the
  existing terrain/audio/GLB excludes). `data/art/` already carries a
  `.gdignore` and never entered the pack (0 entries before); the pattern and
  the new gate lock that in. `test_export_texture_quality` gains one leg:
  every Web preset excludes `tests/*`, `captures/*` and `data/art/*`.

### 2.7 Tests re-authored to count weight, not nodes

- `test_dress_merge`: legs E (lone culled leaf survives), H2 (mixed-layer
  group splits by state: 3 fold on their layers, the odd leaf survives),
  new J (culled leaves fold only with the SAME cull; merged node keeps end +
  margin), J2 (different cull ranges never fold together), K (visual group
  root folds its own mesh and stays with its children), K2 (second fold after
  a strip is a no-op).
- `test_village_look_round10` R6: Moon Gate and sink shrine gates count dress
  WEIGHT (`_weight`, already `merged_from`-aware) instead of node count; the
  torus counts still read the named handles.
- `test_pans_atoll_round12` `_dress_signature`: auto-named leaves are skipped
  in the name list (they carry instance ids); handle names, `MergedDressN`
  outputs, vertex totals and the position sum stay compared.
- `probe_biome_landmark` B1: counted ">= 8 named mesh parts" and "every part
  is named" (the pre-fold builder dialect). It now counts dress WEIGHT
  (`merged_from`, >= 8 pieces), pins the root name `BiomeLandmark_<kind>`
  and the fold law: at least one `MergedDressN` output that ate more than one
  piece, and only fold outputs carry names (leaves below the fold threshold
  stay auto-named).

## 3. Receipts

### 3.1 Headless structural bill (`test_perf_receipt`, same machine, back-to-back)

Base = clean worktree at `98d6297e` (T088 merged) vs the T089 tree:

| | nodes | meshes | multimeshes | instances | materials |
|---|---|---|---|---|---|
| base `98d6297e` | 6,439 | 1,944 | 187 | 39,336 | 516 |
| **T089** | **6,170** | **1,662** | **187** | **39,337** | **516** |
| delta | **-269** | **-282 (-14.5%)** | 0 | +1 | 0 |

The -282 draws = 269 fewer mesh nodes + 13 visual group roots that stay as
empty nodes (0 draws). Per lever (boot probe):
- five biome landmarks: 195 leaves -> 24 merged groups (weight 189) + 6 single
  = 30 nodes (-165 draws);
- `PansAtollDress` broken pillars: 5 merged groups (weight 26 -> 5, -21);
- `VillageMoonGate` 16 -> 3, `CapitolMoonGate` 16 -> 3, `ConcordSinkShrine`
  19 -> 2 merged + 2 named tori (-42);
- `CapitolMonolith` `AtticFrame` 8 + `PierLampBracket` 1 (-9);
- bout gateways: 3 leaves on layers 1 fold per arch, the layer-2 leaf stays
  (-12 across 6 arches);
- culled detail props: 28 leaves -> 6 culled merged draws (-22);
- visual group roots stripped: 13 (-13).

### 3.2 Web pack (`--export-pack "Web"`, headless, same machine)

| pack | bytes | delta |
|---|---|---|
| base worktree `98d6297e` (no captures) | 39,827,632 | -- |
| **T089 tree** (no captures) | **34,094,500** | **-5,733,132 (-14.4%)** |
| developer checkout with local captures (not committed) | 45,839,368 -> 34,094,036 | -11,745,332 |

The clean delta is the whole `game/tests/` tree (8,524,214 B on disk, 1,618
entries) leaving the client pack; `captures/*` removal is the extra 6 MB on a
developer checkout (8,404,695 B local).

### 3.3 Browser boot check with the trimmed pack (Freebuff cloud preview)

The T089 pack (34,094,500 B, hash `d629e5ac...`) was served locally on port
3003 behind COOP/COEP with the checkout `web/` shell and the live
`game.wasm` (38,820,072 B, `/game/models|audio|terrain` proxied to the
deployed site). Full browser tab, journey via `window.SynmergiaAgent`:
`crossOriginIsolated: true`, boot to `MainMenu`, `Start playing` -> `Continue
offline` -> `Create New` -> `Choose Human` -> `Play Warrior` -> `Enter World`
-> scene `GlobeWorld`, `in_world: true`, hero at the spawn seat
`(0.0, -0.9997, -0.2532)`. So the trimmed pack (no `tests/`) boots the shipped
client to the world.

`perf()` read twice in world (LIVE sky clock, NOT noon-pinned):
`draw_calls 917`, `primitives 6,125,513`, `nodes 7,088 / 7,092`,
`objects 31,447 / 31,630`, `video_mem_mb 84.92`, `fps 1` (software GL; not a
claim). This is NOT comparable with T088's noon-pinned 1,071-draw pair -- the
sky clock moves the shadow passes (T088's live-clock samples were 1,386-1,559
at night). The A/B receipt for T089 is the headless bill in 3.1.

Screenshot: [web spawn, T089 trimmed pack](./T089-SYN-X60TF-web-spawn.png)
(viewed: 375x667 night frame; HUD, minimap, "Haven" splash card, hero standing
at the spawn plaza, a moon gate slab behind).

## 4. Gates (final tree)

- 13-test set: `test_dress_merge`, `test_village_look_round10`,
  `test_village_look`, `test_capitol_pans_look`, `test_pans_atoll_round12`,
  `test_harbor_vessel_round10`, `test_sundered_ferry_barque`,
  `test_prop_ground_agreement`, `test_skin_merge`, `test_export_texture_quality`,
  `test_prop_batch`, `test_biome_sites`, `test_perf_receipt`: 13 passed,
  0 failed.
- Smoke set (`scripts/godot_test_runner.sh -j 4 --set smoke`, 25 tests incl.
  lint charset / indentation / general / syntax / autoload): 25 passed, 0 failed.
- `python3 scripts/task_ids.py check`: ok.

## 5. What is still left

- **Named leaves that cannot fold as-is:** 652 real handles (must stay named);
  `StarterVillage` 36 (shape-gated torus/prism counts) and WatchGear 28
  (child-count gate) -- folding them would need those look gates re-authored
  to count weight; `BlessedMark` motes (animated); `WaterCorridor` strips
  (unique material each); marker GLB `Body` nodes.
- **Multi-surface static meshes:** 10, all named, 0 joinable today.
- **Below `MIN_GROUP` / unscattered:** 220 auto leaves in 161 groups of 2 and
  62 culled single leaves stay unfolded by rule.
- **wasm trim:** still needs export templates / a custom template build; the
  wire is already br 9.81 MB (25.3% of raw).
