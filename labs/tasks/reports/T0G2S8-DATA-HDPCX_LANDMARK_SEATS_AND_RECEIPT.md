# T0G2S8-DATA-HDPCX -- DATA round 20: landmark seats, High Tarn, rendered receipt, next data gap

Task key: `T0G2S8-DATA-HDPCX`. Branch `freebuff/data-r20` off `cairn` at `44c142be`,
merged with current `cairn` (`a49d7a65`) before merge. PR into `cairn`: **#568**.
Images are under the gitignored `game/captures/agent/landmark_r20/` tree and are
not in the repo.

## 1. The two dropped seats are closed

- **Deep Root world anchor.** `world_underworld.tres` now carries
  `landmark_anchor_id = "root_camp"`, `landmark_anchor_name = "The Root Camp"`,
  `landmark_anchor_dir = Vector3(0, 1, 0)` -- the north pole where the camp
  head stands (`CAMP_HEAD_POS = (0, 2000, 0)`). The underworld builds a
  `deep_root` root-arch and glowing heart at that world anchor (offset
  `(12, 0, 6)` tangent metres), and seats
  `lore_deep_root_root_arch.tres` on it (`anchor_id = "root_camp"`,
  `zone_id = "zone_deep_root_camp"`, `quest_listen_to_the_deep`,
  `npc_deep_warden`). Live probe base: `(-6.0, 1999.96, 12.0)`, live seat dir
  `(-0.003, 0.999977, 0.006)`.
- **Home Ring named anchors.** `landmark_home_ring.tres` stays a band
  (`dir = Vector3.ZERO`) and gains three named `anchor_points`, each with its
  own real `dir`; `place_landmarks` builds one `home_ring` structure per anchor
  under the composite keys `landmark_home_ring__<anchor_id>`:

  | Anchor | Label / kind | Seat dir (unit) | Clipmap seat height | Rim (0.02 rad) min/max/avg |
  | --- | --- | --- | ---: | --- |
  | `home_ring_saddle` | The Saddle / `saddle` | `(0.86981, 0.364583, 0.33243)` | 207.3 m | 27.9 / 490.0 / 236.1 m |
  | `home_ring_pass` | The Pass / `pass` | `(0.914436, -0.292083, 0.280169)` | 211.3 m | 113.0 / 418.5 / 241.0 m |
  | `home_ring_high_shoulder` | The High Shoulder / `high_shoulder` | `(0.868459, -0.341417, 0.359463)` | 560.0 m | 469.8 / 560.0 / 547.8 m |

  The saddle carries `lore_home_ring_saddle_stone.tres`
  (`landmark_anchor_id = "home_ring_saddle"`, `zone_dark_highlands`,
  `quest_highlands_cairn_count`, `npc_highlands_gateward`, offset `(3, 0, 2.5)`).
  `lore_sources` is now 29: 14 hub + 15 landmark.
- **Reachability stays honest.** `LandmarkData` now distinguishes `has_anchors()`
  / `anchor_by_id()` / `anchor_dir()`; `WorldData` carries
  `has_landmark_anchor()` / `landmark_anchor()`. `test_content_reachability`
  treats point landmarks, Home Ring band anchors and the Deep Root world anchor
  separately (no fake point dir for a band, no surface readable claim for a
  world row). `test_landmark_catalog`, `test_world_boards_and_lore`,
  `test_map_landmark_wiring` and `probe_biome_landmark` cover the new seats.

## 2. High Tarn: rewrote the record direction (no terrain pad)

Old record dir `(0.2811, 0.2610, 0.9235)` sat at **h = -6.48 m**, below the
4.6 m sea line. A current-terrain scan found **0 enclosed high basins** with a
rim above h + 2 m at h >= 60 m, so there is no honest high lake bowl to point
at on this terrain layer. I chose the **record rewrite** to the high Home Ring
shoulder/shelf at `(0.853926, 0.427417, 0.296859)`:

- clipmap seat **h = 560.0 m** (terrain cap)
- rim at 0.02 rad: min 220.4 / max 560.0 / avg 466.0 m
- nearest landmark (jungle) 0.25 rad; angle from spawn 0.55 rad

Why rewrite: it needs no terrain pad, stays fully inside the current terrain
layer, and avoids depending on the unmerged authored-flats/pad list
(`probe_ground_riding.gd` PADS) from another lane.

## 3. Rendered receipt (Xvfb + lavapipe, real scene, low quality, 960x540)

Probe run: `LandmarkFrames: 29 passed, 0 failed`, `EXIT:0`. The real
`globe_world.tscn` and `globe_underworld.tscn` were booted; the camera
photographed the live built landmark nodes. Frames were captured at the repo's
pinned sky phase `SYN_SKY_PHASE=0.4375`; the probe player was parked to avoid
falling through the still-cold clipmap. The probe and frames live only under
the gitignored `game/captures/agent/landmark_r20/` folder.

| Landmark / seat | Frame |
| --- | --- |
| High Tarn `(0.853926, 0.427417, 0.296859)` h=560.0 | ![High Tarn](../../game/captures/agent/landmark_r20/round20_high_tarn.png) |
| Home Ring `home_ring_saddle` h=207.3 | ![Home Ring Saddle](../../game/captures/agent/landmark_r20/round20_home_ring_saddle.png) |
| Home Ring `home_ring_pass` h=211.3 | ![Home Ring Pass](../../game/captures/agent/landmark_r20/round20_home_ring_pass.png) |
| Home Ring `home_ring_high_shoulder` h=560.0 | ![Home Ring High Shoulder](../../game/captures/agent/landmark_r20/round20_home_ring_high_shoulder.png) |
| Deep Root world anchor `root_camp` (underworld) | ![Deep Root Arch](../../game/captures/agent/landmark_r20/round20_deep_root_arch.png) |

## 4. Next data gap audit (item 4)

Audited the board's order -- quests and world data, then dead content
wiring/removal, then title ID mismatches -- with the existing focused gates.
No concrete new gap was found, so this round makes no speculative content
changes:

- `test_quest_completability`, `test_world_quests`, `test_world_content_builder`,
  `test_content_ref_integrity`: PASS.
- `test_content_reachability`: PASS (reports quests 106, items 348, recipes 48,
  gates 15, titles 40; no dangling quest/world reference found).
- `test_dead_content_wiring`: PASS; no dead-content row needed wiring or
  removal with a reason.
- `test_title_grant_parity`: PASS; no title ID mismatch found.

## 5. Gates

- Focused Godot set (16/16 PASS on the merged tree): `test_content_reachability`,
  `test_world_boards_and_lore`, `test_landmark_catalog`,
  `test_map_landmark_wiring`, `probe_biome_landmark`, `test_data_naming_lint`,
  `test_data_graph_receipt`, `test_data_graph_walker` (edge pin moved 157 -> 159
  for the two new anchor relations), `test_world_copy_receipt`,
  `test_quest_completability`, `test_content_ref_integrity`,
  `test_dead_content_wiring`, `test_title_grant_parity`,
  `test_world_content_builder`, `test_world_quests`, `test_autoload_audit`.
- `test_autoload_audit`: the boot closure gained 20 lines in `WorldData` (the
  per-world landmark anchor fields and accessors). On top of T177's 130,638
  measured lines, the combined tree reads 130,658, so the receipt ceiling is
  130,660 with both reasons documented. No new file or UI screen in the
  closure.
- Data graph: `game/data/relations.json` 153 edges + 5 path + 1 deep = 159;
  `test_data_graph_receipt` PASS; `check:docs-graph` OK.
- Codex: `test:codex-graph` 18/18; `verify:codex` 19/19; `check:data` sync
  mirror current; `check:leaf-manifest` 100/100.
- Rendered receipt probe: `LandmarkFrames: 29 passed, 0 failed`.
- `scripts/tasks_gate.sh`: PASS (64 tasks, 2 open; row `T0G2S8-DATA-HDPCX`
  closed with `#568`); `scripts/task_ids.py check --legacy` OK.

Board format note: the one-log-per-round board format landed on `cairn`
mid-round (#563, merged as `10c64c8d`). This round's note was migrated to
`labs/tasks/log/2027-01-02/T0G2S8-DATA-HDPCX.md` with the generated day index;
the per-round format is in use. The pinned CLI (0.5.0) accepted the minted old
lane key `T0G2S8-DATA-HDPCX`; no `appstruct` issue was needed.
