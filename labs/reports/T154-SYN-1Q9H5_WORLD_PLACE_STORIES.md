# T154-SYN-1Q9H5 -- world lane round 20: walk-next hints for the residents, one seat law for every placed NPC, and four more place stories

Task key: `T154-SYN-1Q9H5`. Branch `freebuff/t154-syn-1q9h5` cut from the
latest `cairn` at `733d6bc973084a03814f44c86fd34a8c611c7987` (round 19 merge,
PR #464). No terrain, props, shaders, speech panel or other UI files were
touched. `src/data/godot_data.json` was resynced via `npm run sync:data`
(27 NPC records, 27 dialogue trees, 155 dialogue variants; up from 24, 24 and
143).

## 1. Walk-next hints for the four round 19 residents

Corin the Moor Keeper, Nessa the Cairn Watcher, Bran the Gateward and Ysolde
the Stair Keeper now have the same walk-next beat as the round 16 speakers:

- node 0 gains `Where should I walk next?` -> node 2.
- each tree's node 2 has a quiet base line and Back/Farewell choices.
- 12 new variant rows (3 per resident) carry their own voice:
  - `variant_<speaker>_next_place` (`next_unwalked = "some"`, priority -1),
    `variant_<speaker>_next_place_done` (`next_unwalked = "none"`, priority
    -1), both on node 2 and using `{next_unwalked}`.
  - `variant_<speaker>_hint_back` (`hint_return = "arrived"`, priority 3) on
    node 0 with `{hinted_place}` and `{hinted_detail}`, so the callback names
    the walked place and a true detail of it, fires once per choice, and is
    consumed on show.
- the spoken lines are pinned to `DataService.next_unwalked_hint()` for an
  empty ledger (`Next unwalked: Meadowhaven`) and an all-walked ledger
  (`Every place here is walked.`), so they agree with the arrival card,
  Chronicle and Codex.

New row ids: `variant_moor_keeper_*`, `variant_cairn_watcher_*`,
`variant_gateward_*`, `variant_stair_keeper_*` (some, done, hint_back each).

## 2. One seat law for every placed offering NPC

Round 19 gave only the four new residents `NPCData.zone_anchor = "zone"`.
The older placed NPCs (Old Brack, Mag the Salvor, the Haven and Nexus
offering NPCs) still used the atlas landmark anchor. For example, the
Sundered Sea / Gull Island landmark directions do not match the zone's own
seat direction, so those bodies could stand outside their zone disc or too
far from the landing point.

Fix: `SpawnService.spawn_all_offering_npcs()` now anchors every main-world
zone body with a seat frame at `zone_seat_dir * world_radius` and converts
`bind_point + spawn_offset` through `ZoneSpawner.planar_to_surface()`, the
same law a gateway lands with. The optional `zone_anchor` field was removed
from `NPCData` and the four resident records because it is no longer needed;
all 26 main-world offering NPC records now use the one law. The atlas
landmark remains only as a fallback for a zone with no seat frame, and a
zone with neither keeps the planar frame with a log line. The Deep Warden is
still not placed by this planar sweep (his scene, `globe_underworld`, spawns
him in the underworld frame).

No zone's landmark was kept as a stand point for the main-world offering
NPCs: every one of those zones authors a `zone_seat_dir`, and the seat frame
is the only frame that agrees with the waypoint landing and
`ZoneData.contains_surface()`.

The receipt now checks all 26 main-world offering NPC records: each has a
seat frame, its computed seat is inside its authored zone disc, its landing
walk is at most 40 m, the live body after the sweep sits at that seat and is
booked in that zone, and a real player body walked from the landing reaches
it within 1.5 m.

## 3. Four more place stories (11 story-bearing places, 18 beats)

Four zones with the strongest remaining lore rows got a real spoken place
story. Three can reasonably have a resident, so they got new resident NPCs
placed by the zone-anchor sweep (existing models, icons and scene reused, no
new assets). The Pale Cairn says no one stays on the plateau, so its story
is told by the High Tarn Stair Keeper in Dark Highlands, the speaker who
already stands nearest that highland road.

New resident records and trees:

| Zone | NPC record | Display name | Tree | Node 0 choice | Beat |
| --- | --- | --- | --- | --- | --- |
| `zone_biome_jungle_shrine` | `npc_jungle_shrine_keeper` | Oren, the Shrine Keeper | `jungle_shrine_keeper_talk` | `What is the Verdant Shrine?` | node 1 |
| `zone_biome_savanna_totem` | `npc_savanna_veldt_herder` | Sefa, the Veldt Herder | `savanna_veldt_herder_talk` | `What is the Golden Veldt Totem?` | node 1 |
| `zone_biome_taiga_stela` | `npc_taiga_stela_trapper` | Torv, the Stela Trapper | `taiga_stela_trapper_talk` | `What is the Frostpine Stela?` | node 1 |

Each zone's `npcs` list names its one resident. Ysolde's existing tree
`highlands_stair_keeper_talk` gained `What is the Pale Cairn?` on node 0 ->
new node 3 (`place_id = "zone_biome_tundra_cairn"`).

### Per-place table (place id, speaker, node, recorded fact)

| Place id | Speaker | Tree / node | Recorded fact |
| --- | --- | --- | --- |
| `zone_dungeon_forest_depths` | Deep Warden | `deep_warden_greeting` 12 | Old roots hollow the caverns; pale fungus marks the path; the vault door is sealed. |
| `zone_dungeon_forest_depths` | Herbalist | `village_herbalist_intro` 14 | Roots hollowed the caverns long ago; sealed chamber keepers still hold their post. |
| `zone_arena_coliseum` | Village Elder | `village_elder_greeting` 10 | Old stone and new timber ring where six species settle wars; marshals keep the shield. |
| `zone_arena_coliseum` | Strand Keeper | `strand_keeper_greeting` 9 | Reclaimed arena; twelve fighters; bouts under an unbroken sky. |
| `zone_royale_valley` | Concord Herald | `concord_herald_intro` 5 | The valley holds sealed boundary stones and marshals after the last war. |
| `zone_royale_valley` | Strand Keeper | `strand_keeper_greeting` 8 | Thirty boundary stones mark the valley from Haven's ledger. |
| `zone_dungeon_sunken_vault` | Mag | `sundered_salvor_talk` 11 | A flooded vault holds a ledger the tide never collected. |
| `zone_dungeon_sunken_vault` | Village Banker | `village_banker_intro` 8 | The ledger lists drowned clerks and debts never collected. |
| `zone_deep_root_camp` | Deep Warden | `deep_warden_greeting` 13 | The camp sits in strata-lit caverns around a hearth, keeping the tide count. |
| `zone_deep_root_camp` | Herbalist | `village_herbalist_intro` 13 | Strata-lit hearth and the Warden's count keep the Root Camp. |
| `zone_gull_island` | Moor Keeper | `gull_moor_keeper_talk` 1 | Volcanic plateau, black basalt, gulls, Concord markers, moor pin, old lava and survey cairns. |
| `zone_gull_island` | Cairn Watcher | `gull_cairn_watcher_talk` 1 | Gulls rise from the cliff; black-sand landing under warm-looking lava; highest cairn sees the strait. |
| `zone_dark_highlands` | Highlands Gateward | `highlands_gateward_talk` 1 | Cold cairn-marked upland, ember-lit Akkan holds, High Tarn stair, old Convergence gate half ajar. |
| `zone_dark_highlands` | High Tarn Stair Keeper | `highlands_stair_keeper_talk` 1 | The Horde's shield before the Silence; Akkan hearths under the High Tarn stair; the old gate. |
| `zone_biome_jungle_shrine` | Shrine Keeper | `jungle_shrine_keeper_talk` 1 | Raised when the belt was young, never abandoned; each generation adds cut stones; caretakers clear the outer court. |
| `zone_biome_savanna_totem` | Veldt Herder | `savanna_veldt_herder_talk` 1 | Carved before the Concord's first rate book; rings mark years the grass did not fail; herders tend its base. |
| `zone_biome_taiga_stela` | Stela Trapper | `taiga_stela_trapper_talk` 1 | Raised when the snowline was lower; marks the old taiga/tundra boundary; its foot is ringed with pebbles. |
| `zone_biome_tundra_cairn` | High Tarn Stair Keeper | `highlands_stair_keeper_talk` 3 | Stacked stone waymark on the old Home Ring road; every traveller adds one stone; its shadow points to the Akkan holds. |

All 11 places are story-bearing (7 two-voice places, 4 single-voice places).
Every beat carries `place_id` naming its ZoneData record, resolves from node 0
at runtime through `DialogService`, has 2-4 sentences, names the place, uses
no forbidden voice words, and its `DataService.get_place_detail()` clause is
a true trimmed part of the `world_content` overview.

## 4. Receipts and pins

`game/tests/test_world_place_stories.gd` (`[world]`) now proves:

- all 18 beats resolve, name their place, and the 7 two-voice places still
  have two different trees/nodes while the 4 new places have one;
- all 11 hint callbacks fire once per choice and name a true place detail,
  and the four round 19 residents speak their `some` and `none` hint rows
  equal to `DataService.next_unwalked_hint()`;
- all 26 main-world offering NPCs sit inside their own zone disc, stay
  within a 40 m walk of the landing, have a live body at that seat in the
  authored zone, and are reachable by a real player body walked from the
  landing;
- each of the 7 resident story speakers opens its tree through
  `NPCEntity.on_interact` and tells its exact place beat (Ysolde covers both
  Dark Highlands and The Pale Cairn).

Updated pins: `test_world_next_place_speech.gd` (11 speakers, 27 next rows),
`test_world_next_place_return.gd` (11 speakers, 13 hint_return rows),
`test_world_copy_receipt.gd` (155 variants, 24 speakers, 19 new speakers,
63 opening / 92 non-opening rows), `test_dialogue_weather_variants.gd`
(12 new row texts), `test_npc_anim_roots.gd` (27 authored NPCs), and
`scripts/test_codex_graph.mjs` (18 place links).

## 5. Relations, graph and mirror

Relations were regenerated with the same shape: 58 families, 130 edges +
3 path edges, 0 baselines, 104 leaves, 0 dangling. No new leaf was needed:
the three new NPCs link through `zones.npcs` and dialogue includes, and the
three new trees link through `nodes.place_id` and `npc_id`; the leaf manifest
stays 104/104.

Codex graph grew from 1466 records / 3830 edges to 1484 records / 3942 edges
(three new NPCs, three new dialogue trees and their links, plus four new
place links). New family hash:
`e3e2bb7fdf142458f77f08efa47f080b9549329cc00cc3d0e8a0ab0732d68cd7`.
`src/data/godot_data.json` resynced to 27 NPCs, 27 dialogue trees and 155
dialogue variants.

## 6. Gates

Passed on the change: Godot import 0 errors; smoke set 25/0; focused batch
12/12 (`test_world_place_stories`, `test_world_next_place_speech`,
`test_world_next_place_return`, `test_world_next_place_more_speakers`,
`test_dialogue_weather_variants`, `test_world_copy_receipt`,
`test_world_lore_receipt`, `test_npc_anim_roots`, `test_dialogue_ui_flow`,
`test_dialog_modal_panel`, `test_dialog_flow_live`, `test_seat_frame`);
`npm run check:data` OK (mirror current, leaf manifest 104/104);
`npm run test:codex-graph` 15/0; `npm run verify:codex` 18/0; tresridge lint
58 families, 1484 records, 3925 edges, 0 violations / 0 warnings; tresridge
graph `--against` 0 added, 0 removed, 0 changed, 1 not inferable;
`tsc --noEmit` clean; docs links OK (407 files); task IDs OK (114 rows,
max T154); `--lint-sets` OK (835 declared, 888 runnable, 53 pinned); web
export pack `DONE`.

## 7. What could not be verified

- No rendered frames were viewed. No dialogue UI or splat was touched, but a
  human should still check in a running client that the three new biome
  residents stand on the ground at their shrine, totem and stela, that the
  four round 19 residents still stand in Gull Island and Dark Highlands, and
  that Old Brack, Mag and the Haven/Nexus offering NPCs still read at their
  new zone-seat positions near the waypoint landing.
- No interactive UI or audio session was run; the speech panel and audio
  were not changed. Dialogues, callbacks and interaction were exercised
  through the real `DialogService`, `SpawnService` and `NPCEntity.on_interact`
  in headless mode.
