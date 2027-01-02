# T0G32C-DATA-1YXAR -- Named NPCs at six quest seats, one per region

Round 23 DATA lane. PR #596 into `cairn`.

## 1. Seat, NPC and hand-off table

Each NPC stands at its seat through the existing zone roster and
`spawn_offset` placement law. Each talks through the existing `DialogueData`
shape: node 0 greeting, node 1 the reason the place matters (with `place_id`),
node 2 one ask branch, node 3 the hand-off line. Each takes over its local
hook quest as giver and turn-in; the old NPCs and trees drop the moved offers.

| Seat (region) | NPC name | Role / faction label | Dialogue id | Quest id | Hand-off line back to the quest |
| --- | --- | --- | --- | --- | --- |
| The Emberreach Arch (badlands) | Halda, the Arch Surveyor | Arch Surveyor / `faction_human` | `emberreach_surveyor_talk` | `quest_hook_emberreach_arch` | "Read the boundary stone at the Emberreach Arch, then come back and tell me the red road still knows its edge." |
| The Verdant Shrine (jungle) | Ilyra, the Shrine Warden | Shrine Warden / `faction_human` | `verdant_shrine_warden_talk` | `quest_hook_verdant_shrine` | "Read the foundation plaque at the Verdant Shrine, then come back and tell me the old cut stones are counted." |
| The Golden Veldt Totem (savanna) | Neris, the Totem Keeper | Totem Keeper / `faction_neutral` | `veldt_totem_keeper_talk` | `quest_hook_veldt_totem` | "Read the painted plaque at the Golden Veldt Totem, then come back and tell me who renewed the paint." |
| The Drowned Causeway (swamp) | Bram, the Fen Surveyor | Fen Surveyor / `faction_human` | `drowned_causeway_surveyor_talk` | `quest_hook_drowned_causeway` | "Read the fen marker at the Drowned Causeway, then come back and tell me it still stands clear of the reeds." |
| Haven Shore (starter / Haven) | Noll, the Shore Warden | Shore Warden / `faction_human` | `haven_shore_warden_talk` | `quest_hook_haven_shore` | "Read the First Stone on Haven Shore, then come back and tell me its words still face the water." |
| Nexus Central (capital) | Vey, the Gate Warden | Gate Warden / `faction_synthetic` | `nexus_gate_warden_talk` | `quest_hook_nexus_central` | "Read the gate plaque at Nexus Central, then come back and tell me the old world's line is whole." |

The faction labels reuse the four existing factions (`faction_human`,
`faction_neutral`, `faction_synthetic`); no new faction was created. `NPCData`
gains `role_title` and `faction_id`, and `scripts/gen-relations.mjs` declares
`npc.faction_id -> factions` as an optional ref edge.

## 2. Drift gate

`test_landmark_catalog.gd` section G now fails when a readable landmark with a
quest has no NPC speaker tied to it. For each readable landmark that has at
least one quest targeting a readable id or its zone, it requires an NPC whose
dialogue node or choice text names the landmark's display name or one of its
readables, AND whose quest offers or dialogue quest actions include a quest
targeting that landmark/readable/zone. This keeps people and places from
drifting apart without restricting the speaker to one zone (the existing
taiga/tundra/gloamwood/Novo speakers are cross-zone).

## 3. Rendered receipt

Headless Xvfb + lavapipe probe `game/captures/agent/landmark_r23/probe.gd`
(ignored tree, not committed) booted the real main-world globe, ran the
offering NPC sweep, seated each target NPC under `world_root`, parked the
player at the seat so the clipmap built the island patch, and photographed the
seat from a standing eye at 1.65 m. Result: `SeatNpcFrames: 21 passed, 0 failed`.

Saved frames (960x540, ignored):

- `game/captures/agent/landmark_r23/round23_emberreach_arch.png` -- Halda at
  the Emberreach Arch.
- `game/captures/agent/landmark_r23/round23_verdant_shrine.png` -- Ilyra at
  the Verdant Shrine.
- `game/captures/agent/landmark_r23/round23_drowned_causeway.png` -- Bram at
  the Drowned Causeway.

Each frame shows the named NPC, its nameplate and the landmark behind it.

## 4. Checks

- Focused Godot tests PASS (13): `test_landmark_catalog`,
  `test_data_naming_lint`, `test_content_reachability`,
  `test_world_place_stories`, `test_world_quests`,
  `test_world_boards_and_lore`, `test_dialogue_weather_variants`,
  `test_world_factions`, `test_quest_completability`,
  `test_world_quest_finding`, `test_data_graph_receipt`,
  `test_data_graph_walker`, `test_npc_anim_roots` (NPC registry
  count updated from 43 to 49), `test_autoload_audit` (closure
  ceiling re-pinned at 131,170, measured 131,163 after merging
  cairn's 131,159; the NPCData fields add 4 lines).
- `npm run test:codex-graph`: 18/18 PASS. Totals updated: 62 families, 1777
  records, 7833 edges, 100 orphans/leaves; family-count hash updated.
- `npm run verify:codex`: 19/19 PASS.
- `npm run check:data`: PASS (mirror current; leaf manifest 100/100).
- `npm run check:docs-graph`: PASS.
- `python3 scripts/gen_icons.py --check`: PASS (868 referenced, 0 residue).
- `sh scripts/tasks_gate.sh`, `python3 scripts/tasks_log.py index --all` PASS.

## 5. Notes and limits

- New NPCs are present in their zone rosters and the offering sweep places all
  48 main-world offering NPCs at their seats (`test_world_place_stories`).
- The headless probe seats the target NPC under `world_root` explicitly
  because it spawns the offering sweep from a script-mode scene run; the
  game's own globe roster does not yet place zone-roster NPCs outside the
  village/capital `town_npcs` roster.
- Frames are not committed; they stay in the ignored `game/captures/` tree.
