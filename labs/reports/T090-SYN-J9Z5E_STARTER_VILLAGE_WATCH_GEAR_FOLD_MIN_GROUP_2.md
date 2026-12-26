# T090-SYN-J9Z5E (R4, cont.) -- StarterVillage and WatchGear fold, MIN_GROUP 2, the gap census

Task key: `T090-SYN-J9Z5E`. Continues
[`T089-SYN-X60TF`](./T089-SYN-X60TF_NAMED_LEAVES_RULE_EXTENSIONS_PCK_TRIM.md) and
takes the two named owners T089 left ("re-author the StarterVillage and
WatchGear gates to count dress weight, drop their decorative names so those
named leaves fold"), then the gap census of what is still unfolded.

## 1. Where the two owners stood (boot census)

- **StarterVillage: 36 handle names, 104 mesh nodes.** `_iron_ring` named its
  torus (`IronRing118` hall, `IronRing61..63` forge, `IronRing97` store),
  `_rope_coil` named 21 tori (`RopeCoil271..279`, `330..341`),
  `_wheel` named the davit sheave (`Sheave285`), and the store's nine awning
  valance drops were named `ValanceDrop0..8`. Weights: hall 149, forge 79,
  signpost 20, store 124, harbor 354 (total 726). They stayed unfolded only
  because a name is a reference handle; `test_village_look_round10` pinned
  them as TorusMesh / 45-deg PrismMesh counts and `test_village_look` counted
  harbor tori (>= 4).
- **WatchGear: 4 guards on the boot watch, 112 named mesh nodes.** Each guard
  wears a 27-part (spear) or 29-part (halberd) plan built as named
  `MeshInstance3D` children under `WatchGear`. Materials were keyed
  colour+finish (19 distinct per gear), so even without names only one group
  (wood, 3 parts) reached the fold. `test_town_watch_round12` pinned
  "one MeshInstance3D per plan part", built part names (`PauldronL`,
  `ShieldBoss`, ...) and "materials shared per colour+finish".

## 2. The change

### 2.1 StarterVillage (`game/entities/starter_village.gd`)

- The four helpers no longer name their leaves: `_wheel`, `_rope_coil`,
  `_iron_ring`, and the store's valance drops. The `build()` fold comment now
  says the rings, coils, sheave and drops fold into their material's draw.
- Result: the five structures go from **104 mesh nodes to 68** at the old
  threshold (hall 18 -> 17, forge 15 -> 12, signpost 6 -> 6, store 31 -> 21,
  harbor 34 -> 12) and to **63** at MIN_GROUP 2 (16 / 11 / 5 / 19 / 12).
  Dress weight is unchanged: 149 / 79 / 20 / 124 / 354 = 726; per-colour
  weight unchanged (iron 10 hall, 20 forge, 11 store, 54 harbor; canvas 10,
  stripe 11; rope 41).

### 2.2 WatchGear (`game/entities/guard.gd`)

- `build_watch_gear` no longer names the part nodes (the plan names stay as
  pure plan labels). It folds the gear with `DressMerge.merge_under(root)`
  before returning.
- **One finish per fixed colour** (`WATCH_FINISH`): the gear now shares ONE
  material per colour instead of one per colour+finish -- iron 0.40/0.52,
  steel 0.68/0.34, brass 0.70/0.34, leather 0/0.90, leather_dark 0/0.88,
  wood 0/0.80, lamp 0/0.40. Palette colours (stripe, trim, cloth, cloth_dark)
  take the finish of the first plan part that wears them. The material key
  is colour+emission.
- Result per guard: 27 or 29 parts fold to **12 nodes** at the old threshold
  (11 at MIN_GROUP 2: iron 6, steel 6, wood 3, trim 3, stripe 3, brass 2 fold;
  cloth, cloth_dark, leather, leather_dark, lamp stay single), weight exactly
  27 / 29, materials **19 -> 11**. Across the four guards on the boot watch:
  112 -> 48 -> **44 nodes**, 76 -> 44 materials.

### 2.3 Gates re-authored to dress weight

- `test_town_watch_round12.gd`: helpers `_weight`, `_names_sig` (auto leaves
  normalised), `_colour_weight`, `_plan_colour_weight`, `_plan_has`, and
  `_vertex_total` now counts folded `ArrayMesh` surfaces. W3a: weight 27 ==
  plan 27 across 12 nodes (fewer than parts). W3d: 11 resources for 27 parts
  (8..12). W3e: same fold names and vertex total (854 verts). W4b: mounted
  weight 27 across 12 nodes. W4d: the built gear's colour-weight map equals
  the plan's part-for-part (pauldrons, tabard, cloak, belt kit, shield,
  polearm + ferrule all present by weight). W4g, W5a, W6 weight-based.
- `test_village_look_round10.gd`: R1 iron weight 10 (hall door ring + straps),
  R2 iron weight 20 (forge + three tool rings), R4 canvas 10 + stripe 11
  (valance drops), R4 iron 11 (store ring + ironwork), R5 rope 41 + iron 54
  (wraps, coils, davit sheave). No TorusMesh / PrismMesh node counts remain
  for the village structures (the R6 prop legs keep theirs: those tori are
  still named handles).
- `test_village_look.gd` 4c: harbor rope weight 41 and iron weight 54
  instead of counting TorusMesh nodes.

### 2.4 MIN_GROUP 3 -> 2 (`game/core/world/dress_merge.gd`)

- The gap probe ran a second fold pass with threshold 2 on a booted globe
  (pre-change tree): **87 groups, 174 leaves -> 87 draws** (`draws_saved` 87,
  `stripped` 6, `refused` 0), meshes 1,556 -> 1,469, nodes 5,979 -> 5,898
  (-81: 6 stripped visual group roots stay as nodes), materials 476 -> 476.
  A pair of same-material leaves is two draws for the same geometry, so the
  constant is now 2; only a lone leaf stays.
- `test_dress_merge.gd`: F is a lone leaf (below MIN_GROUP 2); new F2 pins a
  pair folding into one draw (`merged_from` 2); J2 negative control is one
  culled leaf at 120 m and one at 60 m (different culls never fold); K's two
  kids use distinct materials so the leg stays about the root strip.

## 3. Receipts

### 3.1 Headless draw bill (`test_perf_receipt`, back-to-back, same machine)

Base = clean worktree at `6c24596d` (T089 merged) vs this tree:

| | nodes | meshes | multimeshes | instances | materials |
|---|---|---|---|---|---|
| base `6c24596d` | 6,167 | 1,662 | 185 | 39,312 | 516 |
| **T090** | **5,986** | **1,475** | 185 | 39,320 | **482** |
| delta | **-181** | **-187 (-11.2%)** | 0 | +8 | **-34 (-6.6%)** |

Attribution (adds up exactly):
- meshes -187 = StarterVillage **-41** (36 handles + 5 pair folds) +
  WatchGear **-68** (64 parts folded per colour + 4 pair folds) + other
  owners **-78** (MIN_GROUP 2 pairs) ;
- nodes -181 = -41 - 68 - 72 (the 87 second-pass folds save 87 meshes but 6
  stripped roots remain nodes, so -81 nodes across all owners);
- materials -34 = -32 from the gear (4 guards x 8) and -2 streamed noise.

Boot category probe (1 frame after boot, base vs T090): Village 104 -> 63,
WatchGear 112 -> 44, GlobePlayer 31 -> 31, WorldRoot 1,410 -> 1,334
(streaming noise), materials 512 -> 482. Named `MeshInstance3D` nodes on the
boot globe: **1,004 -> 855** (-36 village, -112 gear, -1 stream noise).

**Note on bill drift:** the boot bill is not perfectly repeatable on one tree
(async prop streaming + sky clock): observed today on the same tree -- meshes
1,662..1,666, multimeshes 185..206, materials 512..516, instances 39,312..
39,476. The A/B pair above was taken within one minute and the delta
attributes exactly to the changed owners; do not compare bills from different
minutes as an A/B.

### 3.2 Gates

- 16-test set (`test_dress_merge`, `test_village_look_round10`,
  `test_village_look`, `test_capitol_pans_look`, `test_pans_atoll_round12`,
  `test_harbor_vessel_round10`, `test_sundered_ferry_barque`,
  `test_prop_ground_agreement`, `test_skin_merge`, `test_export_texture_quality`,
  `test_prop_batch`, `test_biome_sites`, `test_perf_receipt`,
  `test_town_watch_round12`, `test_village_frames`, `test_bench_boot_law`):
  16 passed, 0 failed. (First run failed `test_dress_merge` K because its two
  same-material kids now fold under MIN_GROUP 2; the leg now gives the kids
  distinct materials.)
- Smoke set (`--set smoke`, 25 tests incl. lint charset / indentation /
  general / syntax / autoload): 25 passed, 0 failed.
- `probe_starter_village`: ALL PASS. `probe_biome_landmark`: 89 passed, 0
  failed.

## 4. Gap census: what is still unfolded on the boot globe

After T090 the boot globe still carries **855 named `MeshInstance3D` nodes**.
By bucket:

- **Skeleton3D GLB model parts, ~192:** imported model meshes parented under
  `Skeleton3D` (`torso_merged` 15, `wrist_cuff_r_merged` 18, ...). Model
  import data, not procedural dress.
- **Houses, 145:** `ConcordHall` 37, `EastHouse` 36, `SouthHouse` 36,
  `WestHouse` 36 -- `Quoin` 64, `ShingleCourse` 40, `EaveBracket` 32,
  `FlowerBox` 8, `HallCupola` 1. All pinned by `_find_prefix` in
  `test_capitol_pans_look.gd`.
- **PansMonolith, 80:** `CrownFrieze` 20, `EdgeBand` 12, `HaloFin` 8,
  `SunRay` 32, `Waystone` 4, `CapstoneDisc` 2, `OfferingBowl` 2. Pinned by
  `test_capitol_pans_look.gd` and `test_pans_atoll_round12.gd`.
- **CapitolMonolith, 46:** `EdgeBand` 16, `SunRayFin` 8, `CapitolPierPlank` 6,
  `LampStandard` 4, `ReliefTablet` 4, `CrownMedallion` 2, `HangingBanner` 2,
  `ShaftWreath` 2 (+ 2 `BodyMesh`). Pinned by `test_capitol_pans_look.gd`;
  the six pier planks also by `probe_starter_village.gd`.
- **SaltCrystal clusters, 60 `Shard`** and **ReedClump, 60 `Reed`** (12 + 10
  props): pinned by `test_pans_atoll_round12.gd`.
- **TatteredBanner `Streamer` 24** and **GlyphPlaque `GlyphBar` 32 +
  `PlaqueFace`/`PlaqueFrame` 16**: pinned by `test_pans_atoll_round12.gd`.
- **Vessels:** `ReefBand` 6, `SailPatch` 6 (+ other handles) pinned by name in
  `test_harbor_vessel_round10.gd`.
- **Singles / not foldable:** `SkySigns` Star 12, `SkySun`/`SkyMoon` discs 3,
  `WaterCorridor*` 12 (each has its own material), `WaterFalls*` 6
  (multi-surface), `WaterShell` 1 (probe handle), `BlessedMark` 9 (animated
  motes), marker GLB bodies 6, `enemy_training_dummy` 1, `BodyMesh`
  placeholders, `BiomeLandmarkDress` 9 (leftovers below threshold).

**Next lever (T091 candidate):** re-author those look gates to dress weight
per material (the T090 pattern) and drop the names. Rough fold potential:
houses -128, Pans ~-72, Capitol ~-36 (incl. pier planks once the probe counts
weight), crystals ~-48, reeds ~-50, banners -16, glyph plaques -24, vessel
sails ~-10 -> **~-380 draws**. wasm trim stays blocked (no export templates
here; wire already br 9.81 MB).
