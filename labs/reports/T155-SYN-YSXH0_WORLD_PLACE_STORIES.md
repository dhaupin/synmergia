# T155-SYN-YSXH0 -- world lane round 21: the last eight lore places get own-voice place stories

Task key: `T155-SYN-YSXH0`. Branch `freebuff/t155-syn-round21` cut from the
latest `cairn` at `b9927770d2c7b6e417d833bdc2c40e5b766ce5b7` (round 20 merge,
PR #467). No terrain, props, shaders, speech panel or other UI files were
touched. `src/data/godot_data.json` was resynced via `npm run sync:data`
(31 NPC records, 31 dialogue trees, 170 dialogue variants; up from 27, 27 and
155).

## 1. Four new local residents

Four local residents were added for the local places. Each reuses an existing
model, model icon and scene, and each is named in its zone's `npcs` list:

| Zone | NPC record | Display name | Model / icon / scene | Tree | Beat nodes |
| --- | --- | --- | --- | --- | --- |
| `zone_village_center` | `npc_haven_hull_keeper` | Tamsin, the Hull Keeper | `npc_jeweler_haven` / `jeweler_haven.png` / `merchant_general.tscn` | `haven_hull_keeper_talk` | node 1 (Haven), node 3 (Haven Sandpit) |
| `zone_starter_plains` | `npc_meadowhaven_fieldward` | Maren, the Fieldward | `npc_merchant_general` / `merchant_general.png` / `merchant_general.tscn` | `meadowhaven_fieldward_talk` | node 1 |
| `zone_forest_meadow` | `npc_gloamwood_woodcutter` | Edda, the Woodcutter | `npc_tidewright_fenwick` / `tidewright_fenwick.png` / `merchant_general.tscn` | `gloamwood_woodcutter_talk` | node 1 |
| `zone_sundered_sea` | `npc_sundered_wreck_diver` | Corwin, the Wreck Diver | `npc_salvor_wreck` / `salvor_wreck.png` / `merchant_general.tscn` | `sundered_wreck_diver_talk` | node 1 |

`zone_sundered_sea.npcs` now names the wreck diver, Old Brack and Mag the
Salvor, so every speaker in that zone is booked there. Every new resident
has a greeting on node 0, its place story beat(s), and the full walk-next
pattern: `Where should I walk next?` -> node 2, own-voice `some` / `none`
rows on node 2, and a `hint_return = "arrived"` callback on node 0 at
priority 3 naming `{hinted_place}` and `{hinted_detail}`. The callback fires
once per choice.

The Veldt Herder (Sefa, already standing in `zone_biome_savanna_totem`) also
gained the same hint pattern on her tree (`savanna_veldt_herder_talk` node 2,
callback on node 0), so her tree now carries both the Golden Veldt Totem and
the Emberreach Arch stories plus the full hint beat.

## 2. Far-place speakers and why

| Place | Speaker chosen | Why this speaker |
| --- | --- | --- |
| `zone_biome_badlands_arch` The Emberreach Arch | Veldt Herder (`savanna_veldt_herder_talk` node 3) | Sefa stands in the Golden Veldt Totem savanna, the belt between the jungle and the desert and the herders' road toward the pans and the red country. She is the nearest resident speaker to the badlands arch; the arch's lore says scavengers and travellers pass under it on their way to the pans. |
| `zone_sun_pans` The Sun Pans | Old Brack (`sundered_ferry_talk` node 10) | The pans are far country reached by boat and then by stubbornness. Old Brack is the ferryman who stands at Sundered Sea (now named in its `npcs` list) and knows the boat leg every far-country survey and salt-cutter takes. |
| `zone_nexus_central` Nexus Central | Concord Herald (`concord_herald_intro` node 6) | The Herald already stands in Nexus Central (named in its `npcs` list) and keeps the Concord's record of the capital. The story matches his ledger voice and the recorded lore: the dormant machine capital, the Convergence's own city before the Silence, and the Long Sleep survivors' workshop. |
| `zone_arena_sandpit` Haven Sandpit | Haven Hull Keeper (`haven_hull_keeper_talk` node 3) | The sandpit is an arena room beside Haven with no seat-frame NPC of its own. Tamsin is the new Haven local resident, stands in `zone_village_center` (named in its `npcs` list), and is the nearest suitable Haven speaker for the Coliseum's practice pit. |

With these choices, all eight remaining lore places have an own-voice
story, and every speaker for a new beat stands in a zone whose `npcs` list
names its NPC record:
- local residents: Tamsin (Haven), Maren (Meadowhaven), Edda (Gloamwood
  Meadow), Corwin (Sundered Sea);
- far places: Sefa (savanna), Old Brack (Sundered Sea), the Concord Herald
  (Nexus Central), Tamsin (Haven for the sandpit).

## 3. Per-place table (all story-bearing lore places, 19 places, 26 beats)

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
| `zone_starter_plains` | Meadowhaven Fieldward | `meadowhaven_fieldward_talk` 1 | Grass runs from the village fence to the Home Ring; old roads crossed before the fence; wolf tracks and boar rootings lie in the grass. |
| `zone_village_center` | Haven Hull Keeper | `haven_hull_keeper_talk` 1 | Built inside the colossal fallen limb of an old machine; first settlers cut doors into the ribs; moss, wooden shutters, amber windows and two Aether-Conduits. |
| `zone_forest_meadow` | Gloamwood Woodcutter | `gloamwood_woodcutter_talk` 1 | Misty meadow pressed against Gloamwood Forest; cleared by hand generations ago; Bloom moves the treeline faster than an axe; grey wolves hunt at dusk. |
| `zone_sundered_sea` | Wreck Diver | `sundered_wreck_diver_talk` 1 | Strait between two headlands; four lengths of wall went into the sea; wreck shoal across the channel; wreck ribs break the surface under a ferry bell. |
| `zone_nexus_central` | Concord Herald | `concord_herald_intro` 6 | Dormant machine capital; Convergence's city before the Silence; Long Sleep survivors stayed; synthetic salvagers and human crafters share the plaza. |
| `zone_sun_pans` | Old Brack | `sundered_ferry_talk` 10 | Desert atoll far across the sea; salt-pan core inside red badlands and volcanic walls; far country reached by boat and stubbornness; salt-cutters and chart-makers camp at the edge. |
| `zone_biome_badlands_arch` | Veldt Herder | `savanna_veldt_herder_talk` 3 | Worn sandstone span in the broken red badlands beyond the Home Ring; arch marks the boundary of the far country; far side shows Sun Pans salt; scavengers pass under it. |
| `zone_arena_sandpit` | Haven Hull Keeper | `haven_hull_keeper_talk` 3 | Training pit beside the Coliseum, widened into a bout ground with rock cover; marshals run it and keep its shield; fighters test new parties before the Coliseum sand. |

All 19 lore places with a zone story row are now story-bearing: 7 two-voice
places (14 beats) and 12 single-voice places (12 beats), 26 beats in total.
Every beat carries `place_id` naming its ZoneData record, resolves from node
0 at runtime through `DialogService`, has 2-4 sentences, names the place,
uses no forbidden voice words, and its `DataService.get_place_detail()`
clause is a true trimmed part of the `world_content` overview.

## 4. Receipts and pins

`game/tests/test_world_place_stories.gd` (`[world]`) now proves:

- all 26 beats resolve and name their place; the 7 two-voice places still
  have two different trees/nodes while the 12 new single-voice places have
  one each;
- all 16 hint callbacks fire once per choice and name a true place detail;
  the four new local residents and the Veldt Herder speak `some` and `none`
  hint rows equal to `DataService.next_unwalked_hint()`;
- all 30 main-world offering NPC records sit inside their own zone disc,
  stay within a 40 m walk of the landing, have a live body at that seat in
  the authored zone, and are reachable by a real player body walked from the
  landing;
- each resident story speaker resolves in its zone's `npcs` list, opens its
  tree through the real `NPCEntity.on_interact`, and tells its exact place
  beat. The eight new beats are all covered this way: the four new local
  residents, Veldt Herder for the Emberreach Arch, Old Brack for the Sun
  Pans, Concord Herald for Nexus Central, and Haven Hull Keeper for the
  Haven Sandpit. The test resets the dialogue QoS bucket before each
  interaction so the real interaction door is used for every speaker.

Updated pins: `test_world_next_place_speech.gd` (16 speakers, 37 next rows),
`test_world_next_place_return.gd` (16 speakers, 18 hint_return rows),
`test_world_copy_receipt.gd` (170 variants, 29 speakers, 24 new speakers,
68 opening / 102 non-opening rows), `test_dialogue_weather_variants.gd`
(15 new row texts), `test_npc_anim_roots.gd` (31 authored NPCs), and
`scripts/test_codex_graph.mjs` (26 place links; 1507 records / 4113 edges;
hash `89327856170a0a4d8d5f114fb0cab15e4c3d398e1d8ed0f9168039fce142d671`).

## 5. Relations, graph and mirror

Relations were regenerated with the same shape: 58 families, 130 edges +
3 path edges, 0 baselines, 104 leaves, 0 dangling. No new leaf was needed:
the four new NPCs link through `zones.npcs` and dialogue includes, and the
four new trees link through `nodes.place_id` and `npc_id`; the leaf manifest
stays 104/104.

Codex graph grew from 1484 records / 3942 edges to 1507 records / 4113 edges
(four new NPCs, four new dialogue trees, 15 new variant rows and their
links, plus eight new place links). New family hash:
`89327856170a0a4d8d5f114fb0cab15e4c3d398e1d8ed0f9168039fce142d671`.
`src/data/godot_data.json` resynced to 31 NPCs, 31 dialogue trees and 170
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
58 families, 1507 records, 4096 edges, 0 violations / 0 warnings; tresridge
graph `--against` 0 added, 0 removed, 0 changed, 1 not inferable;
`tsc --noEmit` clean; docs links OK (409 files); task IDs OK (114 rows, max T155);
`--lint-sets` OK; web export pack `DONE`.

## 7. What could not be verified

- No rendered frames were viewed. No dialogue UI or splat was touched, but a
  human should still check in a running client that the four new residents
  stand on the ground at Haven, Meadowhaven, Gloamwood Meadow and the
  Sundered Sea, and that Old Brack, Sefa, the Concord Herald and Tamsin offer
  their new choices and read cleanly in the dialogue panel.
- No interactive UI or audio session was run; the speech panel and audio
  were not changed. Dialogues, callbacks and interaction were exercised
  through the real `DialogService`, `SpawnService` and `NPCEntity.on_interact`
  in headless mode.
- The Haven Sandpit is an arena room with no seat frame, so its speaker
  stands in Haven (Tidewright's vendor door opens a shop first, so Tamsin's
  dialogue-first tree carries the sandpit beat and the on_interact receipt).
