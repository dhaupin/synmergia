# T092-SYN-W8DJA -- Capitol, Pans and ferry named-leaf fold; draw bill; web export receipt

Continues T090-SYN-J9Z5E (PR #379, `4e9411a1`). Takes the next lever T090
listed: the remaining look-gate handle buckets on the capitol, the Sun Pans
and the ferry sails. Also records the Godot install outside `/tmp` and the
web export that the export templates now unblock.

## 1. Census (from T090, boot globe)

855 named `MeshInstance3D` nodes after T090. The look-gate buckets:

| owner | named leaves | where |
|---|---|---|
| houses (4 quarters) | 145 | Quoin 64, ShingleCourse 40, EaveBracket 32, FlowerBox 8, HallCupola 1 |
| capitol monolith dress | 38 | LampStandard 4, HangingBanner 2, ShaftWreath 2, ReliefTablet 4, EdgeBand 16, SunRayFin 8, CrownMedallion 2 |
| capitol pier planks | 6 | CapitolPierPlank0..5 (kept: probe + look gate handle) |
| PansMonolith round-10 dress | 80 | OfferingBowl 2, Waystone 4, EdgeBand 12, SunRay 32, CrownFrieze 20, HaloFin 8, CapstoneDisc 2 |
| SaltCrystal clusters | 60 | Shard 0..5 x 12 clusters |
| ReedClump | 60 | Reed 0..5 x 10 clumps |
| TatteredBanner | 24 | Streamer 0..2 x 8 banners |
| GlyphPlaque | 48 | GlyphBar 32, PlaqueFace 8, PlaqueFrame 8 |
| BrazierPoint | 15 | BrazierBowl 3, BrazierEmber 3, BrazierProng 9 |
| ferry vessels (runner + barque) | 12 | ReefBand 6, SailPatch 6 |

## 2. Change

The T090 pattern: a leaf that carries no reader is left auto-named, so
`DressMerge.merge_under` folds it into its (parent, material, visual state)
group; the look gates then count dress WEIGHT (`merged_from` aware) per
material instead of node names.

### 2.1 Capitol (`game/entities/capitol_monolith.gd`)

- `_quarter`: drops the names `Quoin%d_%d`, `ShingleCourse%d_%d`,
  `EaveBracket%d_%d`, `FlowerBox%d`, `HallCupola` (the dead counters `qc`,
  finial locals become plain `_box` calls).
- `_monolith_detail`: drops `LampStandard%d`, `HangingBanner%d`,
  `ShaftWreath%d`, `ReliefTablet%d` (both loops), `EdgeBand%d`,
  `SunRayFin%d`, `CrownMedallion%d` (dead counters `tab_i`, `edge_i` gone).
- Names the three structural tiers so the gates can read each tier's dress:
  `CapitolPlinth`, `CapitolShaft`, `CapitolCapstone` (their own meshes stay;
  children fold inside them; costs 3 draws, buys per-tier census + geometry).
- Kept named: `CapitolMonolith`, `CapitolPierHead`, `CapitolPierPlank0..5`,
  the four quarters, `PropBody`. Fold comments updated.
- Result per quarter: ConcordHall 54 -> 18 nodes (16 named meshes), the
  three country houses 52 -> 17 nodes (15 named meshes). Dress weight
  unchanged: ConcordHall 144, houses 125 each; capitol whole tree 319 -> 140
  mesh nodes, weight 1,004, per-material map identical before/after.
- `test_capitol_pans_look.gd` re-authored:
  - M2: per-tier material census == authored look (plinth 126: stone 32,
    gold 4, bronze 34, iron 40, window 4, dark 4, glow 8; shaft 171: mono 7,
    gold 38, glow 88, stone 11, banner 4, bronze 23; capstone 26: stone 5,
    gold 10, bronze 11); banners hang on the approach faces (shaft-local
    `_BANNER` group AABB |z| 1.39, y 2.55..4.08, |x| 0.45, merged_from 4);
    lamp standards stand on the apron ring (plinth-local `_IRON` group AABB
    |x| 4.16, |z| 1.91, y 0.70..1.83, merged_from 40).
  - M3: per-quarter census (16 quoins; shingle 14 = 10 courses + 4 ridge
    caps; blooms 8 = R 3 + Y 3 + V 2; leaf 2; full weight map == authored
    look; pennant banner 1 only in ConcordHall).
  - M4: no house-only material (quoin/shingle/leaf/bloom) lands on the
    capitol root; the roof-box bounds leg unchanged.
  - New helpers `_weight`, `_mat_weight`, `_census`, `_mat_mesh` (skip
    stripped roots with `mesh == null`).

### 2.2 Sun Pans (`game/entities/pans_monolith.gd`)

- `build()`: names `PansPlinth`, `PansShaft`, `PansCapstone` (+3 draws).
- Drops round-10 leaf names: `OfferingBowl%d`, `Waystone%d`, `EdgeBand%d`,
  `SunRay%d` (both loops), `CrownFrieze%d` (both loops), `HaloFin%d`,
  `CapstoneDisc%d`.
- Drops round-12 atoll-dress leaf names: `Shard%d` (`_crystal_shard` takes
  no name), `Streamer%d`, `Reed%d`, `PlaqueFrame`, `PlaqueFace`, `GlyphBar%d`,
  `BrazierBowl`, `BrazierEmber`, `BrazierProng%d` (dead counters `peb_i`,
  `pray_i`, `pfr_i` gone).
- Kept named: `PansMonolith`, `PansPlinth/Shaft/Capstone`, `PansMoor`,
  `MoorBollard`, `MoorRing`, `PansAtollDress`, the six dress group roots, all
  per-item group nodes (`SaltCrystal%02d`, `BrokenPillar%02d`, `FallenDrum%02d`,
  `LintelFragment0/1`, `BoundaryStake%02d`, `TatteredBanner`, `ReedClump%02d`,
  `GlyphPlaque%02d`, `BrazierPoint%d`), `PillarCapital`, `PillarBreach`.
- Measured on the isolated builder (same probe, base vs change): all mesh
  nodes 426 -> 214; draw-bearing mesh nodes 417 -> 206 (-211); pans dress
  weight 702 unchanged; `PansAtollDress` mesh nodes 287 -> 155 (-132);
  weight 328. Weight maps after: plinth 80 {sand 9, sandcut 18, scorch 12,
  bronze 21, glow 18, gilt 2}, shaft 199 {sandcut 1, scorch 4, bronze 6,
  glow 108, gilt 80}, capstone 26 {sandcut 5, scorch 4, bronze 6, glow 1,
  gilt 10}, moor 19, pans whole 702. Dress groups: SaltCrystals 60 (mint 40
  / amber 20), ColonnadeRuins 48, WindStakes 64, DryReeds 60,
  GlyphPlaques 72, BrazierPoints 24.
- `test_pans_atoll_round12.gd` re-authored to weight: A2 shard counts per
  cluster by material weight (4..6, total 60, mint 40/amber 20) and the
  outward-winding check now reads one shard from `PansMonolith._shard_mesh`;
  A4 per banner scorch 2 + timber 2 (16/16); A5 per clump `_REED` 6 (total
  60) with the low check from the folded mesh AABB (y -0.06..1.16); A6 per
  plaque glow 4, bronze 1, gilt 1; A7 per brazier glow 1, bronze 1, iron 3,
  gilt 1, sandcut 2 (ember emissive via the brazier's `_GLOW` mesh); A8
  exact tier census consts `PLAN_PLINTH`/`PLAN_SHAFT`/`PLAN_CAPSTONE`, dress
  weight >= 280 (328), pans weight >= 650 (702), determinism unchanged
  (155/155 meshes, 27,317 verts).
- `test_capitol_pans_look.gd` M5/M6 re-authored: per-tier census (plinth 80,
  shaft 199, capstone 26), moor weight 19 with bollard + ring names; M6
  waystone seating from geometry: the plinth `_SAND` children group
  (merged_from 8 = 4 corner blocks + 4 waystone bodies) has AABB
  |x| 5.56, |z| 5.51, top y 0.68 (pans-local).

### 2.3 Ferry sails (`game/entities/ferry_vessel.gd`)

- `_sail_detail`: drops `ReefBand%d` (3) and `SailPatch2/3/4` (3); the boxes
  are plain `_box` calls. `SailDetail` per vessel: 14 leaves -> 3 nodes
  (`_CANVAS_SHADE` merged_from 3, `_ROPE` 8, `_PATCH` 3), weight 14.
- `test_harbor_vessel_round10.gd`: R1/R2 name lists lose the reef bands and
  patches; new weight legs on `SailDetail` of both vessels
  (`_CANVAS_SHADE` == 3, `_PATCH` == 3) with `_meshes(sail) >= 14` kept.

## 3. Receipts

### 3.1 Headless draw bill (`test_perf_receipt`, back-to-back, base `4e9411a1` vs T092)

| bill | base | T092 | delta |
|---|---|---|---|
| nodes | 5,992 | 5,587 | -405 |
| meshes | 1,475 | 1,079 | **-396 (-26.8%)** |
| multimeshes | 189 | 185 | -4 (stream noise) |
| instances | 39,370 | 39,319 | -51 (stream noise) |
| materials | 482 | 482 | 0 |

Attribution: houses -141 (ConcordHall -36, houses -35 each), capitol round-10
dress -38 (+3 named tier meshes = -35), pans round-10 + atoll -211 (isolated
builder probe), ferry sails -8 (4 per vessel). Sum -395; the last -1 is a
capitol-root group change (tier own meshes leaving the root material groups).
Memory line in the same runs: static 396.87 -> 390.92 MB, objects 30,866 ->
29,859 (informational, same drift class as the bill).

### 3.2 Web export receipt (templates now installed)

Godot 4.7.2 now lives outside `/tmp`:

- engine: `~/tools/godot/godot` (4.7.2.stable.official.ed1daf0bf), symlinked
  as `~/.local/bin/godot`;
- export templates: `~/.local/share/godot/export_templates/4.7.2.stable/`
  (35 files, 2.0 GB, from `Godot_v4.7.2-stable_export_templates.tpz`).

A fresh `godot --headless --path game --export-release "Web" <tmp>/game.html`
exits 0 and writes:

- `game.wasm` **38,820,072 B** -- the same byte count as the live wire
  (`web/` fetches it from R2): the official template is what ships, already
  built with `optimize=size`; no smaller official build exists, so the wasm
  trim still needs a custom engine build. The R1 wasm leg is unblocked only
  in the sense that the templates are present; there is no free win in them.
- `game.pck` **34,092,516 B** vs the live wire's 39,785,376 B (T089 report)
  -> **-5,692,860 B (-14.3%)**. The T089 pack trim (tests / captures /
  data/art excluded) reaches the wire on the next deploy; the T090/T092
  folds shrink the same pack only marginally (no new data).

### 3.3 Gates

- `scripts/godot_test_runner.sh` 18-test set (`test_dress_merge`,
  `test_village_look_round10`, `test_village_look`, `test_capitol_pans_look`,
  `test_pans_atoll_round12`, `test_harbor_vessel_round10`,
  `test_sundered_ferry_barque`, `test_prop_ground_agreement`,
  `test_skin_merge`, `test_export_texture_quality`, `test_prop_batch`,
  `test_biome_sites`, `test_perf_receipt`, `test_town_watch_round12`,
  `test_village_frames`, `test_bench_boot_law`, `test_capitol_reach`,
  `test_globe_concord_loop`): 18 passed, 0 failed.
- `test_capitol_pans_look` 41/0, `test_pans_atoll_round12` 36/0,
  `test_harbor_vessel_round10` 51/0.
- Smoke set (`--set smoke`): 25 passed, 0 failed. `probe_starter_village`: ALL
  PASS. `probe_biome_landmark`: 89 passed, 0 failed.
- Visual note: no rendered frame was viewed for the capitol, the pans or the
  vessels; the look gates are weight/AABB gates plus the headless draw bill.

## 4. What remains / next levers

- Skeleton3D GLB model parts (~192 named mesh nodes): imported model data,
  not dress.
- Pier planks (6) stay named for `probe_starter_village` and the look gate.
- Atoll group / item nodes stay named (SaltCrystalXX, BoundaryStakeXX,
  TatteredBanner, ReedClumpXX, GlyphPlaqueXX, BrazierPointX, BrokenPillarXX,
  FallenDrumXX, LintelFragment0/1, PillarCapital/PillarBreach) -- they hold
  the folded draws and the placement laws read their positions.
- wasm trim: needs a custom emsdk/Godot build (`optimize=size` already the
  official default; live wire 38,820,072 B raw -> 9,812,567 B br, 25.3%).
- pck: fresh export 34,092,516 B (-5,692,860 B vs live wire); the wire
  updates on the next deploy of the trimmed preset.
