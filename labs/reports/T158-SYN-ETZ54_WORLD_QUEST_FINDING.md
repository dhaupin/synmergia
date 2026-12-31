# T158-SYN-ETZ54 -- World lane round 23: quest finding (icons, markers, giver badge, faction standing)

Task key: `T158-SYN-ETZ54`. Branch `freebuff/t158-syn-round23`, cut from
`cairn` at `259637d1d7a75fd5e112704b63da7eb8c18627b3` (data lane round 11).
No new leaf was added: `game/data/leaf_manifest.json` stays at 104/104.

## 1. What changed

1. **`QuestData.icon_path` runtime reader (`game/ui/components/quest_ui.gd`).**
   `QuestUI.quest_icon_texture(path)` loads the authored icon, then the real
   default `res://icons/quests/waypoint.png`, then `IconResolver`'s shared
   placeholder; it never returns null. Journal row buttons draw the icon
   (`Button.icon`, 24 px max width) in ACTIVE and COMPLETE lists, and the
   detail header adds a direct `TextureRect` named `QuestIcon` (32 px) before
   `QuestTitle`.
2. **`QuestData.map_marker` runtime reader (`game/core/world/quest_map_pins.gd`,
   `game/ui/components/world_map.gd`, `game/ui/components/minimap.gd`).**
   `marker_for(quest, objective)` reads the authored `map_marker` when it is
   one of `kill / collect / explore / talk`, else derives it from the first
   objective type. `marker_color(marker)` maps kill->warning (gold),
   collect->info (blue), explore->success (green), talk->accent_gold. Both the
   minimap and the full WorldMap now pass that colour into the existing
   `MARKER_QUEST` pin (`add_marker`'s `color_override`). Existing collect /
   craft pin law is unchanged (the pin stays at the quest door per
   `test_quest_map_pins` P6).
3. **Plain-language place names (`quest_map_pins.gd`).** `quest_place_text()`
   resolves the zone display name where the active step happens (NPC zone for
   TALK/DELIVER, zone for EXPLORE, spawn-table zone for KILL, loot->enemy->
   spawn zone for COLLECT, preferring the giver's zone when a target spawns in
   several places; giver zone fallback). QuestUI adds a `QuestPlace` label
   ("Where: Gull Island") to the detail.
4. **Visible giver badge (`game/core/world/quest_giver_marker.gd`,
   `game/core/entities/npc_entity.gd`).** `QuestGiverMarker.refresh(host,
   player_id)` reads `QuestService.get_available_quests`, keeps a gold
   billboard `Label3D` named `QuestGiverMarker` with text `!` above the NPC
   nameplate (y = 3.5) while the NPC is the `giver_npc_id` of an available
   quest, and hides the same node otherwise. `NPCEntity` binds the existing
   `quest_accepted / quest_completed / quest_rewarded / quest_reset /
   quest_failed / quest_unlocked` signals and a slow poll, refreshing on
   accepts, turn-ins, unlocks and final completion.
5. **Codex graph edge (dialogue action -> quests).** The declaration now
   carries `dialogues.nodes.choices.action_data.quest_id -> quests` (nested,
   optional). Tresridge v1.2.0 lint refuses an edge field deeper than one
   dict level, so it lives in a third generated declaration list
   `deepEdges` beside the existing project extension `pathEdges`; the Godot
   data-graph walker, the web Codex (`src/lib/codex.ts`), the sync script and
   the docs generator read all three lists. All 35 authored quest ids resolve
   (0 dangling). `codex.ts` and the Godot walker now walk arbitrary-depth
   paths through arrays/dicts.
6. **Two new 3-step chains** on real records for zones with no round-22 chain:
   Gull Island (Nessa, `npc_gull_cairn_watcher`) and Sundered Sea (Corwin,
   `npc_sundered_wreck_diver`). Same shape as round 22: own-voice offer,
   reminder and turn-in lines appended to the existing trees (existing node
   indices 0-2 preserved, new root work choice -> offer node 3), catalog ids in
   `target` and `record_id`, one completion reaction per step, exact one-time
   rewards, `required_quests` + symmetric `previous/next_quest_id`, NPC quest
   includes. Both final steps pay `faction_human` reputation (+25 / +30).
7. **Visible faction standing.** No new panel was needed: the existing
   `FactionUI` (MenuManager panel id `faction`, which already listens to
   `FactionManager.reputation_changed` and shows `RowRank` + `RowRep`) updates
   live from 0 to 25 reputation when the Gull final step is turned in; framed
   before and after.

## 2. New quest records: icons, markers, places, targets, rewards

All six live in `game/data/quests/`. Every icon path is a real PNG under
`game/icons/quests/` (64x64). Marker and place are the runtime reader's
answers from the real `DataService`.

| Quest record | Giver / turn-in | Objective (real catalog target) | Icon (`icon_path`) | Marker | Place (plain language) | Reward at turn-in |
|---|---|---|---|---|---|---|
| `quest_gull_cliff_count` "Gulls on the Cliff Face" | `npc_gull_cairn_watcher` | KILL `coast_pecker` x3 (spawns `spawn_gull_island`) | `res://icons/quests/tide_salvage.png` | `kill` | Gull Island | 45 gold, 120 XP |
| `quest_gull_kelp_catch` "Kelp for the Cairn Rope" | `npc_gull_cairn_watcher` | COLLECT `res://data/resources/res_kelp_fiber.tres` x3 (gull loot tables) | `res://icons/quests/herb.png` | `collect` | Gull Island | 55 gold, 140 XP |
| `quest_gull_nest_break` "The Nest Above the Cairns" | `npc_gull_cairn_watcher` | KILL `gull_nestmaw` x1 (spawns `spawn_gull_island`) | `res://icons/quests/wolf_hunt.png` | `kill` | Gull Island | 80 gold, 220 XP, `potion_health_small` x1, `faction_human` +25 |
| `quest_sea_wreck_word` "Word for the Salvor" | `npc_sundered_wreck_diver` | TALK `npc_salvor_wreck` x1 | `res://icons/quests/wreck.png` | `talk` | Sundered Sea | 55 gold, 160 XP |
| `quest_sea_diver_count` "Divers Past the Squeeze Line" | `npc_sundered_wreck_diver` | KILL `tidecursed_diver` x2 (spawns `spawn_sundered_sea`) | `res://icons/quests/tide_salvage.png` | `kill` | Sundered Sea | 70 gold, 180 XP |
| `quest_sea_pearl_tally` "Pearls from the Wreck Ribs" | `npc_sundered_wreck_diver` | COLLECT `res://data/resources/res_abyss_pearl.tres` x2 (diver/custodian loot) | `res://icons/quests/deep_toll.png` | `collect` | Sundered Sea | 100 gold, 260 XP, `potion_health_small` x1, `faction_human` +30 |

Chain links: Gull `cliff_count -> kelp_catch -> nest_break`; Sea
`wreck_word -> diver_count -> pearl_tally`. `quest_gull_nest_break` and
`quest_sea_pearl_tally` name `faction_reward = "faction_human"` and amounts
25 / 30. All 58 quest records (not just the six) are covered by the receipt
test for a real icon file, a valid marker kind and a real zone place name.

## 3. Frames (1280x720, rendered through Vulkan llvmpipe under Xvfb)

`game/tests/probe_quest_finding_frames.gd` (pinned in `scripts/testsets.conf`
under `[untriaged]`, 31/0 assertions) writes to the gitignored
`game/captures/agent/round23_frames/`. I opened every frame listed here and
viewed it; notes say what each shows.

| Frame file | Viewed? | What I saw |
|---|---|---|
| `round23_journal_active_icons.png` | Yes | Real QuestUI journal, ACTIVE tab: "Gulls on the Cliff Face" row with its icon, detail header `QuestIcon` with the same icon, name, description, and blue "Where: Gull Island". |
| `round23_journal_complete_icons.png` | Yes | COMPLETE tab: three Gull chain rows each with an icon (tide_salvage/herb/wolf_hunt), "The Nest Above the Cairns" selected with detail icon and "Where: Gull Island"; the gold reaction line starts at the scroll edge. |
| `round23_giver_marker_on.png` | Yes | 3D probe world: real `QuestGiverMarker` gold "!" floating above the nameplate "Corwin, the Wreck Diver" over a stand-in capsule body; caption says marker ON. |
| `round23_giver_marker_off.png` | Yes | Same camera after accepting `quest_sea_wreck_word`: the "!" is gone, nameplate and body remain; caption says marker OFF. |
| `round23_map_active_marker.png` | Yes | Real WorldMap in Flat view (Gull Island's pin is on the globe's far side at the default orientation): active `quest_gull_kelp_catch` pin with label "Collect Kelp Fiber: 0/3" and blue collect-coloured quest marker over the atlas. |
| `round23_faction_before.png` | Yes | Real FactionUI over real FactionManager: Human Alliance row "Neutral", "0 reputation" before turn-in. |
| `round23_faction_after.png` | Yes | Same FactionUI after turning in `quest_gull_nest_break`: Human Alliance row "Neutral", "25 reputation". |

The 3D frames use a stand-in capsule body and plain `Label3D` nameplate with
the real NPCData and the production `QuestGiverMarker`; they are not a capture
of the full running client's NPC model/nameplate stack.

## 4. Receipt tests

- New sibling `game/tests/test_world_quest_finding.gd` (registered in
  `[world]`): all 58 quests' `icon_path` files exist and load as `Texture2D`;
  empty and missing icon paths degrade to the real waypoint default; every
  quest's `marker_for` is a valid kind and honours authored `map_marker`;
  every quest's `quest_place_text` is a real zone display name; the six new
  quests resolve their expected marker + Gull Island / Sundered Sea place;
  the giver badge is on while `quest_gull_cliff_count` is available, clears on
  accept, returns for each unlocked next step, clears on accept, and stays off
  after the final turn-in; `FactionUI` shows Human Alliance 0 -> 25 reputation
  after the final turn-in; the real quest book yields an active objective pin
  with marker/place only while held, a turn-in pin once COMPLETE, and no pin
  for the quest after turn-in.
- Existing `test_world_quests.gd` still passes unchanged (round-22 receipt);
  `test_quest_map_pins.gd`, `test_quest_ui_readout.gd`,
  `test_quest_availability.gd`, `test_faction_panel.gd` all pass. `minimap` /
  `world_map` marker colours and `_cap` now keep held-quest pins ahead of
  offer pins when the cap is exceeded (the two new givers pushed the real
  probe book past 12 pins).
- Graph pins: relations 58 families, **132 edges + 3 path edges + 1 deep edge
  (136 total)**, 0 baselines, 104 leaves. Codex graph: **1522 records, 4643
  edges**, 104 orphans/leaves, 0 dangling; family hash
  `ce04d119ee5eb6fa38e9ac20fa80f87c4fc37f9433ef648417d79f3081336662`.
  Data-graph receipt `EDGE_COUNT = 136`, edge hash
  `019793e8179ec7d219e5ddf93feae1d39497ef63a55ef502642afe20a58a00a1`;
  `test_data_graph_receipt` and `test_data_graph_walker` pass;
  `scripts/test_codex_graph.mjs` passes 17/0 with the new round-23 action-edge
  test and totals/hash pins; `verify_codex` 19/0 (new `deepEdges` embedded
  check).
- Leaf manifest: 104 declared / 104 manifest / 104 graph orphans; unchanged.

## 5. Gates run

- Godot import: ran clean (exit 0).
- Smoke set: 25 passed, 0 failed.
- Focused tests (8): `test_world_quests`, `test_world_quest_finding`,
  `test_quest_map_pins`, `test_quest_ui_readout`, `test_data_graph_walker`,
  `test_data_graph_receipt`, `test_quest_availability`, `test_faction_panel`
  all passed (8/0); after the `deepEdges` move, receipt/walker/world_quests/
  world_quest_finding re-ran green (4/0).
- `npm run check:data`: OK (web mirror current; leaf manifest 104/104, all
  readers reachable).
- `npm run sync:data`: OK (58 categories, `godot_data.json` current).
- `npm run test:codex-graph`: 17 passed, 0 failed.
- `npm run verify:codex`: 19 passed, 0 failed.
- Tresridge lint (v1.2.0, `game/data/relations.json`): 58 families, 1522
  records, 4591 edges, 0 violations, 0 warnings (exit 0).
- Tresridge graph `--against` base relations: 0 added, 0 removed, 0 changed,
  1 not inferable (exit 0).
- `npx tsc --noEmit`: clean (exit 0).
- Docs links: `Markdown links OK (419 files)`; `npm run check:docs-graph`: OK
  (58 families, 132 edges + 3 path + 1 deep edge, 0 baselines).
- Task ids: `python3 scripts/task_ids.py check` OK.
- Runner `--lint-sets`: OK (838 names declared, 893 runnable tests on disk,
  55 pinned untriaged).
- Web export pack: `[ DONE ] savepack`, 36.6 MB pck.

## 6. What a human should check in a running client

- Walk up to Nessa on Gull Island and Corwin in the Sundered Sea in the real
  client: confirm the gold `!` sits above their actual nameplates (the probe
  viewed the production marker node over a stand-in capsule), and that
  accepting their offer through the dialogue choice makes it disappear (the
  test calls `refresh` after each state change; `NPCEntity`'s signal wiring
  and 0.5 s poll were not exercised against a live spawned NPC in this round).
- Open the WorldMap in the live client: spin the globe or toggle Flat and
  confirm the active objective pin and label are visible and readable; the map
  frame used Flat view because Gull Island was on the far side at the default
  orientation. Offer pins now draw in marker colours too; check the layer
  filters and label declutter with a full quest book.
- Open the journal with a real themed HUD: confirm the 24 px row icons and
  32 px header icon are legible at 1280x720 and 800x450, and that the narrow
  detail column scroll still reaches `Objectives:`/rewards (the frame shows
  "Where: Gull Island" above the scroll edge; reaction text starts at the
  bottom edge in the complete frame).
- Open the Factions pane after turning in `quest_gull_nest_break` and
  `quest_sea_pearl_tally`: confirm Human Alliance rises 0 -> 25 and 25 -> 55
  and that the row stays readable (the frame shows the existing FactionUI row;
  "At peace" is clipped at the right edge by the pane's scrollbar, a
  pre-existing layout issue not changed this round).
- COLLECT quests keep the existing map-pin law: the pin sits at the quest
  door (Nessa/Corwin, in the same zone the Where line names), not at a
  resource node. Check that this reads clearly for the two collect steps; a
  future round could pin the harvest node itself.
- No sound was added or claimed.

Report: [`labs/reports/T158-SYN-ETZ54_WORLD_QUEST_FINDING.md`](./T158-SYN-ETZ54_WORLD_QUEST_FINDING.md) (this file).
