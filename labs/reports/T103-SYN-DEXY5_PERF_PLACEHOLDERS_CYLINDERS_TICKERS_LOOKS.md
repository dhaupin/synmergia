# T103-SYN-DEXY5 -- placeholder / portal / escort-post segment caps, bare 64x4 cylinder prop caps, idle actor component tickers, and rendered look frames

Task key: `T103-SYN-DEXY5` (allocated offline as `T100-SYN-MG846`; the
key was free when the work started, then `origin/cairn` merged the
`T100-SYN-T2B8J` gameplay lane and the `T101-SYN-MMETX` / `T102-SYN-PG07M`
art lanes -- the task-id check allows one key per `T<number>-<lane>` base,
so `task_ids.py next --lane SYN --offline` returned `T103-SYN-DEXY5` and the
report, PNGs, changelog, probe, comments and task section were renumbered,
as T099 did before). Continues
[`T099-SYN-81SST`](./T099-SYN-81SST_PERF_DRESS_TICKERS_LOOKS.md) and drains
the three items T099 left in its bill (placeholder primitives, the dungeon
portal torus, the bare 64x4 cylinder props) plus the 24 idle actor component
tickers T099 named.

Four workers ran in parallel in the shared tree (W1 placeholders / portal /
escort post, W2 cylinder props, W3 actor tickers, W4 look-frame probe); the
main thread extended the cylinder cap to the three NPC scene placeholders and
the defend-shrine footing, raised the escort-post head from 10x5 to 12x6
after viewing the crop, tightened the perf ceilings and added the static
mesh-triangle ceiling, viewed every rendered frame, ran the combined test
batch, and gated docs / changelog / task ids.

## 1. Where T103 started (HEAD `fabe1865`, headless globe boot 20 km, 3 frames)

```
nodes 3,632  meshes 910  mesh tris 611,474  distinct materials 307
MultiMesh 105 batches / 39,210 instances / 343,896 tris
  (clean-tree re-check in the same hour; the first run of the session read
   3,637 / 911 / 611,486 / 108 / 39,244 / 345,502 -- streamed-chunk variance)
lights 19 total / 12 omni fade (visible 13 at sky hour 06:xx, 19 at 00:xx)
active _process tickers 41 at boot, _physics_process tickers 42:
  24 actor components (health 9, combat 8, aggro 7), defend_site 1,
  16 world / sky / HUD tickers (moon_gate 2, ancient_door, blessed_mark,
  concord_stone, sky_moon, sky_sign_renderer, sky_sun, waystone,
  arena_gateway, globe_world, compass, minimap, splash_banner,
  hud_integrator, hud_layer)
default primitives still in the bill (probe3):
  GlobePlayer/BodyPlaceholder  SphereMesh 64x32 = 4,224 tris r=0.60
  Errand_escort_seed_carrier/Head  SphereMesh 64x32 = 4,224 r=0.22
  Errand_escort_seed_carrier/Torso  CapsuleMesh 64x8 = 3,456
  Errand_escort_seed_carrier/WayToken  TorusMesh 64x32 = 4,096
  DungeonPortal ring  TorusMesh 64x32 = 4,096; shimmer disc CylinderMesh 64x4 = 768
  4 guard <auto>/BodyPlaceholder  CapsuleMesh 64x8 = 3,456 each
  47 CylinderMesh MeshInstance3D in the tree / 29,249 tris, 37 of them at the
    64x4 default (768 tris) = 28,416 tris (plus the same cylinders copied
    into the T099 dress-merged ArrayMesh groups)
```

## 2. The batch

| # | Win | Status | Receipt |
|---|---|---|---|
| 1 | Placeholder / portal / escort-post primitive caps (W1) | BUILT | 8 sites in 3 files: guards 12x6 (504), portal ring 24x10 (480), disc 24x1 (144), player ball 10x5 (120), escort Torso 10x5 (360), Head 12x6 (168), WayToken 24x10 (480), agent ball 10x5 (120); -30,920 tris in the boot bill, -4,104 per spawned agent body |
| 2 | Bare 64x4 cylinder prop caps (W2 + main) | BUILT | 23 sites in 5 files + 3 NPC scene placeholders + defend footing: cylinder instances 47 / 29,249 -> 47 / 3,725 tris (-25,524); whole-globe mesh tris 611,474 -> 376,938 (-234,536, -38.4%), because the capped cylinders also feed the T099 dress-merged groups |
| 3 | Idle actor component tickers (W3) | BUILT | health / combat / aggro `_process` sleeps at rest and wakes from its state writers; defend_site sleeps until woken; active `_process` tickers 41 -> 16 (-25); physics 42 unchanged; wake probe 16/16 |
| 4 | Rendered look frames (W4) | BUILT | `game/tests/probe_t103_look_frames.gd` (pinned `[untriaged]`): 58 legs OK, 6 PNGs in `labs/reports/T103-SYN-DEXY5-*.png`; all viewed |
| 5 | Perf ceilings (main) | BUILT | section H re-pinned + new H7 static mesh triangles <= 410,000 (measured 376,974 at the seat); `test_perf_receipt` 15 passed, 0 failed |

## 3. What changed

**W1: placeholders, portal, escort post (`game/scenes/worlds/globe_world.gd`,
`game/entities/escort_post.gd`, `game/core/services/agent_body_service.gd`).**
Every radius, height, position, rotation, material and node name is
unchanged; only segment counts were added:

| site | before | after | instances | tris removed (boot bill) |
|---|---|---|---|---|
| guard `BodyPlaceholder` capsule (`_build_guard_visuals`) | 64x8 = 3,456 | 12x6 = 504 | 4 | 11,808 |
| player `BodyPlaceholder` ball (`_build_player`) | 64x32 = 4,224 | 10x5 = 120 | 1 | 4,104 |
| `DungeonPortal` ring (`_build_portal_visuals`) | 64x32 = 4,096 | 24x10 = 480 | 1 | 3,616 |
| `DungeonPortal` shimmer disc cylinder | 64x4 = 768 | 24x1 = 144 | 1 | 624 |
| escort post `Torso` capsule | 64x8 = 3,456 | 10x5 = 360 | 1 | 3,096 |
| escort post `Head` sphere | 64x32 = 4,224 | 12x6 = 168 | 1 | 4,056 |
| escort post `WayToken` torus | 64x32 = 4,096 | 24x10 = 480 | 1 | 3,616 |
| **boot bill total** | | | **10** | **30,920** |
| `agent_body_service._mesh` agent ball (per spawned agent) | 64x32 = 4,224 | 10x5 = 120 | per agent | 4,104 per agent |

The escort post is a real visible prop, so the main thread raised its Head
from the worker's 10x5 (120) to 12x6 (168) after viewing the 3x crop: escort
post total 960 -> 1,008 tris (was 11,776). The player and agent balls are
hidden fallback placeholders and stay at 10x5.

**W2 + main: cylinder props (`game/entities/village_props.gd`,
`pans_monolith.gd`, `ferry_vessel.gd`, `starter_village.gd`,
`capitol_monolith.gd`, `game/entities/defend_site.gd`,
`game/scenes/npcs/merchant_general.tscn`, `village_elder.tscn`,
`deep_warden.tscn`).** Every bare `CylinderMesh.new()` (64 radial x 4 rings =
768 tris; cylinder tris = 2 x radial x (rings + 2)) gets explicit
`radial_segments` / `rings` sized to the prop; radii, heights, positions,
materials and names are unchanged; `harbor_lights.gd` needed no edit (its one
cylinder was already 12x1):

| file | site (builder) | before | after |
|---|---|---|---|
| `village_props.gd` | `_concord_shrine` dais (r 2.4-3.0), sigil step (r 3.05-3.3) | 64x4 = 768 | 16x1 = 96 |
| `village_props.gd` | `_concord_shrine` pillar, cap; `_glow_column` ankh pedestal | 64x4 = 768 | 12x1 = 72 |
| `village_props.gd` | `_glow_column` ankh step | 64x4 = 768 | 14x1 = 84 |
| `pans_monolith.gd` | `_cyl` (bollard, 5 fallen drums, 3 brazier collars, banner discs) | 64x4 = 768 | 14x1 = 84 |
| `pans_monolith.gd` | `_pole` | 64x4 = 768 | 8x1 = 48 |
| `ferry_vessel.gd` | `_cyl` (2 bedrolls, 2 deck casks) | 64x4 = 768 | 12x1 = 72 |
| `starter_village.gd` | grindstone, barrel body, iron hoop, lying log | 64x4 = 768 | 12x1 = 72 |
| `starter_village.gd` | sack, bollard, pot | 64x4 = 768 | 10x1 = 60 |
| `starter_village.gd` | `_pole_at`, `_pole` | 64x4 = 768 | 8x1 = 48 |
| `capitol_monolith.gd` | `_cyl` (banner discs, house banners, posts, casks) | 64x4 = 768 | 12x1 = 72 |
| `capitol_monolith.gd` | `_pole` flagpole, `_pier_head` mooring post | 64x4 = 768 | 8x1 = 48 |
| `merchant_general.tscn` (2 placed), `village_elder.tscn` (3), `deep_warden.tscn` (3) | `BodyMesh` placeholder `Body` / `Robe` cylinder | 64x4 = 768 | 12x1 = 72 |
| `defend_site.gd` | `Footing` cylinder (r 0.95-1.15) | 64x4 = 768 | 14x1 = 84 |

Measured on the real node tree: the 47 `CylinderMesh` `MeshInstance3D` drop
from 29,249 to 3,725 tris (-25,524; 0 instances left at >= 200 tris). The
whole-globe drop is far larger: T099's dress merge (`DressMerge.merge_under`)
folds dress props into one ArrayMesh per material group, so every capped
cylinder also shrinks its `WorldRoot/...` merged group by 684-720 tris. The
owner-keyed bill diff (clean tree vs after, same probe; the dump ran while
escort Head was 10x5, its row is corrected here to the final 12x6) shows 53
depth-3 owners, all smaller, none larger:

| owner | before tris | after tris | delta | nodes |
|---|---|---|---|---|
| `WorldRoot/PansMonolith/PansAtollDress` | 33,316 | 10,060 | -23,256 | 155 |
| `WorldRoot/StarterVillage/HarborDock` | 27,808 | 10,168 | -17,640 | 12 |
| `WorldRoot/<auto>/BodyPlaceholder` (guards, W1) | 13,824 | 2,016 | -11,808 | 4 |
| `WorldRoot/CapitolMonolith/CapitolPlinth` | 14,840 | 3,704 | -11,136 | 8 |
| `WorldRoot/CapitolMonolith/CapitolShaft` | 13,868 | 4,124 | -9,744 | 7 |
| `WorldRoot/CapitolMonolith/<auto>` | 18,112 | 9,760 | -8,352 | 34 |
| `WorldRoot/PansRunner/RigDetail`, `SunderedBarque/RigDetail` | 8,052 each | 1,092 each | -6,960 each | 5 |
| `WorldRoot/PansRunner/DeckDetail`, `SunderedBarque/DeckDetail` | 9,416 each | 2,456 each | -6,960 each | 12 |
| `WorldRoot/StarterVillage/GeneralStore` | 8,428 | 2,092 | -6,336 | 19 |
| `WorldRoot/CapitolMonolith/CapitolPierHead` | 9,168 | 2,856 | -6,312 | 5 |
| `WorldRoot/PansRunner/LateenYard`, `SunderedBarque/LateenYard` | 8,100 each | 1,836 each | -6,264 each | 9 |
| `WorldRoot/PansRunner/HelmDetail`, `SunderedBarque/HelmDetail` | 6,584 each | 1,016 each | -5,568 each | 5 |
| `WorldRoot/PansMonolith/PansShaft` / `<auto>` / `PansPlinth` | 8,436 / 8,744 / 9,184 | 2,964 / 3,272 / 3,712 | -5,472 each | 5 / 18 / 7 |
| `WorldRoot/StarterVillage/ForgeStall` | 6,772 | 1,900 | -4,872 | 11 |
| `WorldRoot/DungeonPortal/<auto>` (ring + disc + band, W1) | 4,876 | 636 | -4,240 | 3 |
| `WorldRoot/PansRunner/HullDetail`, `SunderedBarque/HullDetail` | 6,932 each | 2,756 each | -4,176 each | 7 |
| `GlobePlayer/BodyPlaceholder` (player ball, W1) | 4,224 | 120 | -4,104 | 1 |
| `WorldRoot/Errand_escort_seed_carrier/Head` (W1, final 12x6) | 4,224 | 168 | -4,056 | 1 |
| `WorldRoot/Errand_escort_seed_carrier/WayToken` (W1) | 4,096 | 480 | -3,616 | 1 |
| `WorldRoot/Errand_escort_seed_carrier/Torso` (W1) | 3,456 | 360 | -3,096 | 1 |
| `WorldRoot/PansMonolith/PansMoor` | 5,876 | 3,068 | -2,808 | 12 |
| `WorldRoot/StarterVillage/VillageHall` | 4,984 | 2,188 | -2,796 | 16 |
| `WorldRoot/CapitolMonolith/CapitolCapstone` | 3,780 | 996 | -2,784 | 4 |
| `WorldRoot/PansMonolith/PansCapstone` | 3,780 | 1,044 | -2,736 | 6 |
| `WorldRoot/CapitolMonolith/ConcordSinkShrine` | 4,200 | 1,464 | -2,736 | 4 |
| `WorldRoot/PansRunner/TentDetail`, `SunderedBarque/TentDetail` | 4,400 each | 2,312 each | -2,088 each | 6 |
| `WorldRoot/CapitolMonolith/ConcordHall` | 5,860 | 3,772 | -2,088 | 18 |
| `WorldRoot/PansMonolith/MergedDress89` / `CapitolMonolith/MergedDress0` | 1,536 / 1,680 | 96 / 240 | -1,440 each | 1 |
| `WorldRoot/PansRunner/RunnerDetail` / `SunderedBarque/BarqueDetail` | 2,008 / 2,032 | 616 / 640 | -1,392 each | 8 / 7 |
| `WorldRoot/CapitolMonolith/EastHouse` / `SouthHouse` / `WestHouse` | 4,568 each | 3,176 each | -1,392 each | 17 |
| `WorldRoot/StarterVillage/<auto>` | 6,770 | 5,378 | -1,392 | 12 |
| `WorldRoot/CapitolMonolith/CapitolAnkh`, `StarterVillage/VillageAnkh` | 2,064 each | 684 each | -1,380 each | 7 |
| `WorldRoot/StarterVillage/WaySignpost` | 996 | 276 | -720 | 5 |
| NPC placeholders (`CapitolMonolith/VillageElder`, `CapitolMonolith/MerchantGeneral`, `StarterVillage/VillageElder`, `StarterVillage/MerchantGeneral`) | 1,664 / 1,718 / 1,848 / 2,120 | 968 / 1,022 / 1,152 / 1,424 | -696 each | 3 each |
| `WorldRoot/PansRunner/BowDetail`, `SunderedBarque/BowDetail` | 1,780 each | 1,084 each | -696 each | 10 |
| `WorldRoot/Errand_defend_haven_stone/Footing` | 768 | 84 | -684 | 1 |
| **whole-globe mesh tris** | **611,474** | **376,938** | **-234,536** | 3,632 -> 3,632 |

Of the -234,536: -30,920 is W1's own primitives and -203,616 comes from the
cylinder cap (23 prop sites + 8 NPC placeholder cylinders + 1 footing; -25,524
on live cylinder instances and the rest inside the merged dress groups they
feed). The dress merge itself keeps every triangle: it repeats whatever the
capped cylinders contain.

**W3: idle actor component tickers
(`game/core/components/health_component.gd`, `combat_component.gd`,
`aggro_component.gd`, and the gameplay-lane `game/entities/defend_site.gd`).**
Each component keeps its old `_process` body and adds a `_sync_process()`
helper called at `_ready`, at every state writer and at the end of
`_process`:

- `health_component`: `_needs_tick()` = `(_is_dead and not _death_hold and
  not _service_respawn) or _self_rez_cooldown > 0`. Wakes in `die` (both
  exits: service-held and legacy timer), `_do_respawn_at`, `begin_service_respawn`,
  `service_respawn`, `_do_respawn`, `revive_in_place`, `use_self_rez_item`;
  sleeps again when the tick ends with both idle. Regen is event-driven
  (`TickService`) and was never in `_process`.
- `combat_component`: `set_process(in_combat)`; wakes in `_enter_combat`,
  sleeps in `_exit_combat`. `_physics_process` (GCD decay, cast / channel
  timers, combat state) stays always-on -- it is the state machine and would
  need many wake points; physics tickers stay 42.
- `aggro_component`: `_needs_tick()` = `_taunt_source != null or
  _is_in_combat`; wakes in `taunt`, `_enter_combat` (so `add_threat` /
  `add_damage_threat` wake it), pauses in `clear_all_threat`, `_end_combat`,
  and on both exits of `_process` (taunt expiry, end of combat).
- `defend_site.gd` (gameplay-lane file, trivial reversible gate):
  `set_process(false)` in `_ready`, `set_process(true)` where
  `try_interact` sets `_waking = true`; `_process` only works once waking.

No public method, signal or state math changed. Wake probe
(`/tmp/perf/t100_w3_wake.gd`): 16 passed, 0 failed -- each component sleeps
at rest, wakes on its state setter, and sleeps again after settling (health:
legacy respawn tick, service hold stays asleep, service respawn stays asleep,
self-rez cooldown; combat: damage wakes, `force_exit_combat` sleeps; aggro:
threat wakes, `_end_combat` sleeps, taunt wakes and expires; defend site
sleeps at rest). Caveats: `test_ground_loot.gd:285` and
`test_damage_return.gd:125` poke `health_component._is_dead` directly (they
expect no tick; both pass); `respawn_service._apply_ui_choice` writes
`_respawn_timer` while the service holds the death (the clock drives the
respawn; the ticker stays asleep on purpose).

**W4: look frames (`game/tests/probe_t103_look_frames.gd`).** New probe,
pinned in `scripts/testsets.conf` `[untriaged]` beside
`probe_perf_look_frames`. Headless run prints a note and exits 0; with a
renderer it asserts each look and saves PNGs into `SYN_LOOK_FRAMES_DIR`.
Ran under Xvfb 1280x720 + Vulkan lavapipe (Forward+, llvmpipe) with the
staged `/tmp/t096gl/root` + `/tmp/lookgl` shim (same recipe as T099 section
5): 58 legs passed, 0 failed. Everything is built from the real code:
`globe_world._build_portal_visuals(portal)` on an un-added `globe_world`
instance (so the world does not boot), the real `CylinderMesh` builders of
`village_props`, `starter_village`, `pans_monolith`, `ferry_vessel` and
`capitol_monolith`, the real `globe_world._build_guard_visuals`, a real
`entities/escort_post.gd` (`_ready` builds its parts) and
`agent_body_service._mesh`; the player fallback ball reads its segment
counts back from `globe_world.gd` source with a regex and asserts them
(10x5, 120 tris).

**W5: perf ceilings (`game/tests/test_perf_receipt.gd`).** Section H
re-pinned to the T103 seat, and a new H7 pins the static mesh triangle bill
(the T103 win T099's ceilings could not see); the T103 header notes and an
info-only active-ticker line (sky clock and timers move it, so it is not
asserted):

| ceiling | T097 | T099 | T103 | measured at the T103 seat |
|---|---|---|---|---|
| nodes | 4,100 | 3,900 | 3,850 | 3,650 |
| meshes | 1,000 | 960 | 950 | 913 |
| MultiMesh batches | 230 | 140 | 128 | 116 |
| MultiMesh instances | 44,000 | 43,000 | 42,000 | 39,308 (39,301 on a second run) |
| distinct materials | 350 | 340 | 338 | 320 |
| batched triangles | 480,000 | 400,000 | 385,000 | 349,850 (349,752) |
| static mesh triangles | -- | -- | 410,000 | 376,974 (376,938 at the boot probe) |

`test_perf_receipt`: 15 passed, 0 failed (H1-H7 all pass; `[info] active
process tickers: 15`). Seat bill: nodes=3,650 meshes=913 multimeshes=116
instances=39,308 materials=320 batch tris=349,850 mesh tris=376,974.

## 4. Re-measured: headless globe boot A/B (same probe, 3 frames)

| metric | clean `fabe1865` (same hour) | T103 after | delta |
|---|---|---|---|
| nodes | 3,632 | 3,632 | 0 |
| meshes | 910 | 910 | 0 |
| mesh triangles | 611,474 | 376,938 | -234,536 (-38.4%) |
| distinct materials | 307 | 307 | 0 |
| MultiMesh batches | 105 | 105 | 0 |
| MultiMesh instances | 39,210 | 39,215 | +5 (streamed-chunk variance: after runs read 39,214-39,219) |
| MultiMesh triangles | 343,896 | 343,966 | +70 (run variance 343,952-344,022) |
| lights total / omni fade | 19 / 12 | 19 / 12 | 0 |
| lights visible in tree | 13 | 13 | 0 (same sky hour; the first session run at another hour read 19) |
| active `_process` tickers (boot) | 41 | 16 | -25 |
| `_physics_process` tickers (boot) | 42 | 42 | 0 |

The boot probe has two streamed-chunk modes in the same hour: the light one
(3,632 nodes / 910 meshes / 105 batches) and the loaded one (3,637 / 911 /
108). Both sides were measured in both modes: clean 611,474 (light) and
611,486 (loaded, session start) vs after 376,938 (light, re-run twice with
the escort Head at 12x6) and 376,950 (loaded); the delta is -234,536 in every
pair. (The three 376,890 reads earlier in the session were the same light
mode before the escort Head went 10x5 -> 12x6, +48 tris.) Tickers after
(16): moon_gate 2, ancient_door, blessed_mark, concord_stone, sky_moon,
sky_sign_renderer, sky_sun, waystone, arena_gateway, globe_world, compass,
minimap, splash_banner, hud_integrator, hud_layer. Probe3 after: default
64x32 spheres 6 -> 4 (`SPH_TOTAL` 167,792 -> 159,344; the two 4,224-tri
spheres are now 168 and 120), and no T103-capped mesh remains in the >= 2,500
tri list (DungeonPortal ring, escort WayToken / Torso, 4 guard capsules all
below the line). Null check: whole-globe cylinders 47 / 29,249 -> 47 / 3,725.

## 5. Look check: rendered frames (all viewed)

The images sit in `labs/reports/` beside this report.

**Dungeon portal (ring 24x10 = 480 tris, disc 24x1 = 144 tris), real
`globe_world._build_portal_visuals`, dusk stage:**

- [`T103-SYN-DEXY5-portal.png`](./T103-SYN-DEXY5-portal.png) (1280x720):
  a stone post-and-lintel arch (two pillars with caps and a lintel folded to
  one 60-tri mesh), a glowing teal rune bar on the lintel, the upright teal
  torus ring at y=1.6 with the lighter translucent shimmer disc inside, and
  the lamp shadow on dark grass. The ring reads round at 5 m, no visible
  faceting, no gaps between the ring and the arch.
- [`T103-SYN-DEXY5-portal-crop.png`](./T103-SYN-DEXY5-portal-crop.png)
  (688x480, 4x nearest crop of the ring's right tube edge against the
  pillar): clean curved outer silhouette and the dark inner arc where the
  disc edge sits just inside the ring wall (r 1.08 vs 1.1, the authored
  look). Verdict: pass.

**Cylinder props (10 builders, 15 `CylinderMesh` instances, 996 tris vs the
old 64x4 bill of 11,520; max 14x1), real builders on a daylight stage:**

- [`T103-SYN-DEXY5-cylinders.png`](./T103-SYN-DEXY5-cylinders.png)
  (1280x720): left to right on grass with shadows -- glow column (stone
  step, pedestal, cyan torus + 4 rune blocks), oak barrel with iron hoops,
  burlap sack, dark bollard, terracotta pot, pole, lying log, sand drum with
  pole, brown drum with pole, grey stone drum with tall pole. All read round
  at 1:1; no missing parts, no holes.
- [`T103-SYN-DEXY5-cylinders-crop.png`](./T103-SYN-DEXY5-cylinders-crop.png)
  (1360x640, 4x nearest crop of the log end, sand drum, brown cask, grey
  drum and poles): at 4x the 14-sided sand drum and the two 12-sided drums
  show slight straight segments on the shoulders and silhouettes; the poles
  read as thin 8-sided posts. At 1:1 they read as round cylinders. Verdict:
  pass; the faceting is only visible under 4x magnification.

**Fallback placeholders + escort post (player ball 10x5 = 120, guard
capsule 12x6 = 504, escort post 1,008 = Torso 360 + Head 168 + WayToken 480 +
Satchel box, agent ball 10x5 = 120), daylight stage:**

- [`T103-SYN-DEXY5-placeholders.png`](./T103-SYN-DEXY5-placeholders.png)
  (1280x720): left to right -- gold player fallback ball, blue guard capsule,
  the escort post (brown capsule torso, pale head, gold way-token ring
  floating above, satchel box behind), violet agent fallback ball, all with
  shadows. The guard capsule reads smooth; the two 10x5 fallback balls show
  clear low-poly facets (kite-shaped silhouette) at 1:1, and the escort head
  (12x6) reads as a small round head.
- [`T103-SYN-DEXY5-placeholders-crop.png`](./T103-SYN-DEXY5-placeholders-crop.png)
  (1230x948, 3x nearest crop of the guard capsule and escort post): the
  capsule and torso are smooth; the escort head's 12x6 silhouette is faintly
  polygonal at 3x, round at 1:1. Verdict: pass -- the visible props (guard
  capsule, escort post) hold up at play distance; the faceted balls are
  hidden fallback bodies (player ball, agent ball) shown only before or
  without a mounted model. Caveat: the player ball and agent ball would look
  faceted if a model ever fails to mount at close range.

## 6. Verification

- One runner batch of 141 tests (the 115-name T099 batch plus 26 tests for
  the T103-touched areas: actor components, escort post, guard / globe, NPC
  bodies, village / pans / ferry / capitol looks, housing gaps): **138
  passed, 3 failed**. The 3 red lines are the known stale-log permission
  artifacts (`test_housing_mount_pass12`, `test_housing_plot`,
  `test_model_lod`: `/tmp/syn_test_*.log` owned by another uid, the runner
  cannot overwrite them); direct runs pass: `test_housing_plot` 50/50,
  `test_housing_mount_pass12` 20 passed / 0 failed, `test_model_lod` 401
  passed / 0 failed.
- Merged-tree runner batch of 26 tests after merging `origin/cairn` (PR #396
  gameplay `T100-SYN-T2B8J` + PR #394 art lane `T101-SYN-MMETX` /
  `T102-SYN-PG07M`; only `labs/TASKS.md` conflicted, both appended sections
  kept; renumbered `T100-SYN-MG846` -> `T103-SYN-DEXY5`): **26 passed, 0
  failed** (`test_perf_receipt`, `test_housing_door_furnishings`,
  `test_market_bidding`, `test_quest_errand_bridges`, `test_guard_system`,
  `test_village_look`, `test_village_look_round10`, `test_capitol_pans_look`,
  `test_pans_atoll_round12`, `test_sundered_ferry_barque`,
  `test_harbor_vessel_round10`, `test_housing_gaps`, `test_globe_concord_loop`,
  `test_globe_gates_guards`, `test_dungeon_portal`, `test_aggro_system`,
  `test_combat_loop`, `test_death_respawn_loop`, `test_npc_stand`,
  `test_hero_body_mount`, `test_target_ring`, `test_world_placement`,
  `test_hero_framing`, `test_data_naming_lint`, `test_dress_merge`,
  `test_prop_batch`). Merged-tree boot probe: mesh tris 376,950 (loaded-chunk
  mode, same as the pre-merge loaded mode 376,950), active `_process` tickers
  16, physics 42. The renamed `probe_t103_look_frames.gd` was rendered again
  on the merged tree: 58 passed, 0 failed, the 6 PNGs rewritten with the
  `T103-SYN-DEXY5-` prefix (same byte sizes as the frames viewed above).
- `test_perf_receipt` with the T103 ceilings: 15 passed, 0 failed.
- `probe_t103_look_frames`: 58 passed, 0 failed under Xvfb + Vulkan lavapipe.
- Worker batches: W1 9/9, W2 8/8, W3 18/18 (direct runs, already inside the
  141-name batch).
- Wake probe `/tmp/perf/t100_w3_wake.gd`: 16 passed, 0 failed.
- `sh scripts/godot_test_runner.sh --lint-sets`: OK (845 runnable tests, 41
  pinned after the merge; 839 / 39 on the pre-merge tree).
- Gates after the merge: `python3 scripts/task_ids.py check` OK (87 rows, max
  T103), `python3 scripts/check_docs_links.py` OK (317 files),
  `--lint-sets` OK.

## 7. Not verified / caveats

- No GPU fps number: the look frames ran under the software Vulkan renderer
  (lavapipe), which is a pixel receipt, not a timing receipt.
- The look frames are staged close-ups built from the real builders; no
  full-world frame was captured, and the merged dress groups that carry most
  of the cylinder saving were measured by triangles (owner-keyed bill), not
  rendered.
- The cylinder saving is large because T099's dress merge copies the capped
  cylinders into merged ArrayMesh groups; a future edit that changes the
  merge grouping will move the same triangles between owners.
- Boot-probe bill variance: nodes / meshes / MultiMesh batches / instances /
  triangles and lights visible move a few units between boots (streamed
  chunks, sky clock unix/7200: visible 13 by day, 19 at night). Compare
  `omni_fade` (12), total lights (19) and `mesh_tris` (376,938 light mode /
  376,950 loaded mode; the delta to the clean tree is -234,536 in both).
- The 16 remaining active boot tickers are world / sky / HUD nodes from T099
  (`moon_gate` 2 and 14 single-ticker scripts); `combat_component`'s
  `_physics_process` stays always-on.
- The player and agent fallback balls (10x5) are visibly faceted in a
  close-up; they are hidden once a model mounts. Escort post head sits at
  12x6 (168 tris); raise to 14x7-16x8 if a closer look is ever needed.
- Tests that poke `health_component._is_dead` directly (ground_loot,
  damage_return) or write `_respawn_timer` under the respawn service do not
  wake the ticker; they pass and expected no tick.
- Still open after T103: the gameplay-lane follow-ups in `labs/TASKS.md`; the
  unbuilt perf rounds in `labs/OPTIMIZATION_NIGHT.md` (R4 VRAM / `.import`
  compression, R5 WorkerThreadPool threaded chunk generation, R6 monolith
  split, R7 CI velocity).

## 8. Combined test batch and CI

Runner batch of 141 tests: 138 passed, 3 failed (the three stale-log
artifacts above, all pass on direct runs: 20/0, 50/50, 401/0). Merged-tree
runner batch of 26 tests: 26 passed, 0 failed. Gates after the merge:
`task_ids check` ok (87 rows, max T103), `check_docs_links` ok (317 files),
`--lint-sets` ok (845 runnable tests, 41 pinned).

CI on `7bfaff9c` (run 52246906195): all green on the first attempt -- Godot
Tests plan + g1, g2, g3, g4 success, Docs Link Gate (links) success, Task
Keys (check) success, Web PCK & Validation CI (Validate & Export Web PCK)
success, Cloudflare Pages success. 10 check runs, 0 failures, no re-run
needed.
