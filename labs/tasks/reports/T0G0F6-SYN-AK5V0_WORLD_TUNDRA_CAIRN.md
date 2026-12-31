# T0G0F6-SYN-AK5V0 -- world lane round 30: Pale Cairn hub, tundra cold and rendered hub frames

Task key: `T0G0F6-SYN-AK5V0`. Branch `freebuff/t0g0f6-syn-ak5v0` off `cairn`.
PR into `cairn`, merged when head checks are green.

## The gap the data pointed at

TUNDRA (`landmark_biome_tundra_cairn` / `zone_biome_tundra_cairn`, The Pale
Cairn) already had a zone, landmark, world-content lore row and one place voice
(the High Tarn Stair Keeper at node 3 of `highlands_stair_keeper_talk.tres`),
but no NPC of its own, no notice board, no mail post, no readable note and no
quest chain. The tundra biome also carried no environmental hazard; only the
BADLANDS heat law existed. This round brings the Pale Cairn to Causeway and
Emberreach parity, adds the second biome-gated hazard, and renders real
in-world frames of the two earlier biome hubs.

## What shipped

| Family | Change |
|---|---|
| zones | `zone_biome_tundra_cairn.tres` now lists `npcs = ["npc_tundra_cairn_keeper"]` |
| notice_boards | `notice_board_tundra_cairn.tres` ("Pale Cairn Notice Board", offset `(12, 0, -10)`) |
| lore_sources | `lore_tundra_cairn_note.tres` ("Note at the Pale Cairn", ties to Sela and the first quest, offset `(7, 0, -13)`) |
| mail_posts | `mail_post_pale_cairn.tres` ("Pale Cairn Letter Post", offset `(16, 0, -14)`) |
| npc | `npc_tundra_cairn_keeper.tres` ("Sela, the Cairn Keeper", zone `zone_biome_tundra_cairn`, spawn offset `(4, 0, 2)`, dialogue + 3 quest includes) |
| dialogues | `tundra_cairn_keeper_talk.tres` (9 nodes; node 1 place beat naming the stacked stone cairn, dark ribbon and waymark; offer/turn-in for all three steps) |
| quests | `quest_cairn_wolf_watch` (KILL `wolf` x2, 60 g / 150 xp), `quest_cairn_timber_brace` (COLLECT `res_timber` x2, 70 g / 170 xp), `quest_cairn_stela_word` (TALK `npc_taiga_stela_trapper`, 100 g / 250 xp, `potion_health_small`, Human Alliance +25) |
| world law | `game/core/world/biome_hazard.gd` now authors TUNDRA cold at 1.0 dps beside BADLANDS heat; the existing `PlayerBase.tick_biome_hazard` / `WorldHazard` ward path carries it |
| place stories | The Pale Cairn moves from one voice to two (High Tarn Stair Keeper and Sela), 28 -> 29 beats |

The chain hooks into the existing Frostpine Stela chain by ending at TALK
`npc_taiga_stela_trapper` (Torv, the Stela Trapper), matching the shape of the
Emberreach and Drowned Causeway chains (kill, collect, talk with a potion and
faction reward). No new zone, landmark, lore row or harvest node was needed:
the tundra landmark kind and its flora dress already existed, and the new
biome-gated mechanic is the cold hazard.

## Tests and receipts

- `test_biome_hazard.gd` updated: TUNDRA authors cold with positive dps, Pale
  Cairn seat resolves TUNDRA -> cold, cold accumulator pays 2 points over 2.5 s
  and clears on leaving, real `PlayerBase.tick_biome_hazard` lands cold damage
  through `take_damage`; heat and badlands-seam legs kept.
- `test_world_quests.gd`: `tundra_cairn` chain spec added; 33 -> 36 quests
  (eleven -> twelve chains).
- `test_world_boards_and_lore.gd`: boards/sources/posts 13 -> 14; Pale Cairn
  added to the chain-names-lore-source map.
- `test_world_place_stories.gd`: new Cairn Keeper beat (node 1, 2-4 lines,
  place detail), resident speaker entry, Pale Cairn moves to two-voice places,
  offering NPC pin -> 40 on merged cairn (`#509` added two, this round one),
  beats 28 -> 29.
- `test_npc_anim_roots.gd`: NPC registry pin updated to 41 on merged cairn
  (38 before round 30, `#509` added two, this round added Sela).
- `scripts/test_codex_graph.mjs`: totals 1,688 records / 6,808 edges / 109
  orphans / 109 leaves on merged cairn, new family hash `e1957e86...`, new
  place beat link and the new wolf incoming quest.
- New `game/tests/probe_biome_hub_frames.gd` (pinned in `[untriaged]` in
  `scripts/testsets.conf`); data leg runs headless, frames need Xvfb + Vulkan
  lavapipe.
- Docs: `labs/prd-terrain-aaa.md`, `labs/prd-codex.md`,
  `labs/prd-data-graph.md`, `labs/prd-tres.md`, plus changelog fragment
  `changelog.d/T0G0F6-SYN-AK5V0-world-tundra-cairn.md`.

## Visual receipt: Drowned Causeway and Emberreach Arch in world

Method: `probe_biome_hub_frames.gd` boots the real
`res://scenes/worlds/globe_world.tscn`, waits for content build, teleports the
local body 40 m in front of each landmark, lets the clipmap cold-build around
the new seat, then places a receipt camera on the walk surface and saves three
1280x720 frames per site (wide, player eye, rear). Run under Xvfb + Vulkan
lavapipe: **26 passed, 0 failed**; all six frames are non-blank (luma spread
140-156). The frames are saved beside this report in
`T0G0F6-SYN-AK5V0_frames/`.

### The Drowned Causeway

![Drowned Causeway wide](T0G0F6-SYN-AK5V0_frames/round30_drowned_causeway_wide.png)
![Drowned Causeway eye](T0G0F6-SYN-AK5V0_frames/round30_drowned_causeway_eye.png)
![Drowned Causeway rear](T0G0F6-SYN-AK5V0_frames/round30_drowned_causeway_rear.png)

### The Emberreach Arch

![Emberreach Arch wide](T0G0F6-SYN-AK5V0_frames/round30_emberreach_arch_wide.png)
![Emberreach Arch eye](T0G0F6-SYN-AK5V0_frames/round30_emberreach_arch_eye.png)
![Emberreach Arch rear](T0G0F6-SYN-AK5V0_frames/round30_emberreach_arch_rear.png)

### What the frames show that needs fixing

1. **The Drowned Causeway is not in a marsh.** It stands on dry rolling green
   meadow with the same temperate grass skin as the starter plains; there is no
   standing water, no wet mud and no reed bed around the abutment (the site sits
   at 8 m against a 4.6 m sea line, so no water sheet reaches it). The causeway
   reads as a timber scaffold propped on a hard grey plinth in a field, not a
   broken crossing over water. It needs a local marsh water/mud sheet, a wet
   ground splat and a dense reed belt around the abutment, plus an approach
   ramp/landing at deck height.
2. **The Emberreach Arch does not sit in its ground.** The columns are stacked
   flat-coloured boxes with hard horizontal colour bands (no wind-cut strata,
   normal detail or weathering), the base is a dark rectangular ledge slab with
   a hard pasted edge that visibly fails to follow the slope at the rear corner,
   and the fallen slab/rubble pieces intersect or float off the surface. No
   contact shadow or ambient occlusion grounds either landmark: both look
   dropped on top of the terrain. It needs a terrain-conforming rock skirt or
   plinth, textured strata material, and ground-contact shadow/AO.
3. **Terrain banding and scatter specks.** On the Emberreach hills the albedo
   shows streaky, contour-like bands, a sharp dark-brown to pale band near the
   horizon, and sparse light scatter (flowers/stones) that reads as floating
   specks on steep slopes. The causeway side has isolated oversized primitives
   (a single broadleaf tree, sparse cone reeds, an odd blue rounded rock). Needs
   slope splat/normal tuning, less repetitive streak, and scatter scale/density
   work; the marsh biome needs its own ground tint.
4. **HUD and label clutter in the player view.** Every frame carries an empty
   dark rounded bar across the top centre and the chat prompt bottom-left. The
   notice board, mail post and lore note labels overlap each other
   (`Drowned Causeway Letter Post` / `Notice Board` / `Note Left at the ...`)
   and clip at the frame edge (`Note Le`, `Emberre...`). The hub readables are
   also clustered as two or three tiny flat props on bare ground. Needs the
   empty top bar hidden or filled, distance-aware label fade/declutter, spacer
   placement for the three readables, and proper board/post/plinth shapes.
5. **Sky and horizon finish.** Clouds are large soft blobs; on the moonlit rear
   views the horizon haze forms a hard pale band and the sunlit/shadow-side
   exposure change is abrupt. Needs horizon haze and cloud-detail tuning.

Probe caveat: frames were captured after the clipmap cold build and a fixed
36-tick settle while scatter chunks were still streaming (`prop_pending`
69/72 at capture), so near-field flora sparseness may partly be stream-in
latency. The dry-marsh absence, plinth/ledge fit, geometry, terrain banding,
HUD bar and overlapping labels are independent of that streaming state.

## Graph regen (tresridge 1.2.0)

Declaration unchanged: 62 families, 145 edges + 4 path + 1 deep = 150, 0
baselines, 109 declared leaves. The branch merged `origin/cairn` (`#509` data
relief and `#512` teleport fall search) before the PR. Codex graph after regen
on merged cairn: 62 families, **1,688 records** (round 30 added 8: 3 quests, 1
dialogue, 1 NPC, 1 notice board, 1 lore source, 1 mail post; `#509` supplied
the R12 data rows), **6,808 Codex edges**, 109 orphans, 109 leaves, 0
dangling. Family table hash
`e1957e866478fd2f33322f12e7c9e411fe410ecbe74c24ee030596fc93bea029`.
`sync_godot_data.ts`: mirror current (notice boards 14, lore sources 14, mail
posts 14, npcs 41, quests 100, dialogues 41, zones 20; R12's extra items,
consumables, recipes and resources included). Leaf manifest 109/109/109.
Tresridge lint: 62 families, 1,688 records, 6,661 edges, 0 violations, 0
warnings. Graph `--against` origin/cairn: 0 added, 0 removed, 2 changed
(pre-existing residue entries), 1 not inferable.

## Gates run

- Godot import: pass.
- Focused Godot tests (all pass): `test_biome_hazard`, `test_world_quests`,
  `test_world_boards_and_lore`, `test_world_place_stories`,
  `test_npc_anim_roots`, `test_world_quest_finding`; plus
  `test_world_copy_receipt`, `test_world_lore_receipt`,
  `test_world_lore_reader`, `test_biome_sites`, `test_harvest_nodes`,
  `test_data_naming_lint`, `test_content_ref_integrity`,
  `test_data_graph_receipt`, `test_world_lore_speakers`.
- Node gates: `test:codex-graph` 17 passed / 0 failed; `verify:codex` 19/0;
  `sync_godot_data.ts --check` current; `check_leaf_manifest.mjs` ok
  (109/109/109); `check_data_graph_docs.mjs` OK; `tsc --noEmit` 0;
  `check_docs_links.py` OK; `task_ids.py check` ok.
- `scripts/godot_test_runner.sh --lint-sets`: OK.
- Tresridge lint: 62 families / 1,664 records / 6,348 edges, 0 violations,
  0 warnings.
- `sh scripts/tasks_gate.sh`: PASS after closing the row with the PR link.

Note: `test_story_splash` keeps its pre-existing `ZONE_LINES` script error
reported in earlier rounds; no splash asset or `ZONE_KEYS` entry changed here.

## What was not checked

Static in-world frames were rendered, but not a live interactive walkthrough:
no manual client session, no NPC dialogue click-through, no terrain streaming
walk across the marsh, and no browser build. The frames are still frames from
the real globe world, not a reconstructed mock.
