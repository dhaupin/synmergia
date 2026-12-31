# T153-SYN-GW0H4 -- world lane round 19: resident speakers for Gull Island and Dark Highlands, and a second story for every single-story place

Task key: `T153-SYN-GW0H4`. Branch cut from the latest `cairn` at
`e49be7d90e21838111a35d812882b151be096544` (round 18 merge PR #462).
No terrain, props, shaders, speech panel or other UI files touched. The web
mirror `src/data/godot_data.json` was resynced via `npm run sync:data`
(24 NPC records and 24 dialogue trees, up from 20 and 20).

## 1. Resident NPCs for Gull Island and Dark Highlands

The tree already had a data-driven placement path for zone-placed NPCs:
`ZoneData.npcs` lists the resident ids, each `NPCData` record names
`zone_id` and `spawn_offset`, and `SpawnService.spawn_all_offering_npcs()`
spawns every NPC record that has `includes` at `bind_point + spawn_offset`.
The older placed NPCs (Old Brack, Mag the Salvor) anchored that point on the
zone's atlas landmark. For Gull Island and Dark Highlands the atlas landmark
direction is 10.4 km / 25.7 km from the zone's own `zone_seat_dir`, which is
where waypoints land and where `ZoneData.contains_surface` claims bodies.
Anchoring the new residents on the landmark would have stood them outside
their own zone disc and far from any arrival point.

So `NPCData` gained one optional field, `zone_anchor`, default `""` (the old
landmark anchor, unchanged for every existing NPC). When it is `"zone"` and
the zone authors a `zone_seat_dir`, `spawn_all_offering_npcs()` anchors at
`zone_seat_dir * world_radius` and converts `bind_point + spawn_offset`
through the same `ZoneSpawner.planar_to_surface` law a gateway lands with.
No existing NPC record changed, so Old Brack and Mag the Salvor keep their
current seats.

Four new resident NPC records and four new dialogue trees (existing models,
icons and scene reused; no new assets):

| Zone | NPC record | Display name | Tree | Spawn offset | Beat |
| --- | --- | --- | --- | --- | --- |
| `zone_gull_island` | `npc_gull_moor_keeper` | Corin, the Moor Keeper | `gull_moor_keeper_talk` | `(-4, 0, 2)` | Gull Island (node 1) |
| `zone_gull_island` | `npc_gull_cairn_watcher` | Nessa, the Cairn Watcher | `gull_cairn_watcher_talk` | `(5, 0, -3)` | Gull Island (node 1) |
| `zone_dark_highlands` | `npc_highlands_gateward` | Bran, the Gateward | `highlands_gateward_talk` | `(-5, 0, 3)` | Dark Highlands (node 1) |
| `zone_dark_highlands` | `npc_highlands_stair_keeper` | Ysolde, the Stair Keeper | `highlands_stair_keeper_talk` | `(6, 0, -4)` | Dark Highlands (node 1) |

Both zone records list their two resident ids in `npcs`:

- `zone_gull_island`: `["npc_gull_moor_keeper", "npc_gull_cairn_watcher"]`
- `zone_dark_highlands`: `["npc_highlands_gateward", "npc_highlands_stair_keeper"]`

The round 18 Gull Island and Dark Highlands beats were moved, not duplicated:
Old Brack (`sundered_ferry_talk` node 10), Haven Tidewright
(`tidewright_fenwick_intro` node 6), Concord Herald
(`concord_herald_intro` node 6) and Strand Keeper (the old node 8 Dark
Highlands beat) no longer carry those beats. Each place is still told by two
voices, now both standing in the zone. The newer residents reuse the round 18
facts from the `ZoneData` and `world_content` lore rows:

- `npc_gull_moor_keeper` -> Gull Island (`zone_gull_island`), 3 lines:
  volcanic plateau offshore of the spawn shore, black basalt ring, gulls hold
  every ledge, nobody farms it, Concord charting markers and a moor pin, black
  sand landing under old lava, old survey cairns on the plateau.
- `npc_gull_cairn_watcher` -> Gull Island, 3 lines: gulls rise in a white
  storm from the cliff face, the landing lava wall still looks warm, charted
  by the Concord after the strait settled, the old survey cairns, climb to the
  highest cairn to see the strait and smoke on the far shore.
- `npc_highlands_gateward` -> Dark Highlands (`zone_dark_highlands`), 3 lines:
  cold wind-scoured upland, black rock, cairn-marked roads, ember-lit clan
  holds, the High Tarn stair, Akkan clans guard the old Convergence gates
  with suspicion, stacked cairns dusted with ash, a forgotten gate half ajar
  past the last hold.
- `npc_highlands_stair_keeper` -> Dark Highlands, 3 lines: the highlands were
  the Horde's shield before the Silence, the old blood keeps the gates, Akkan
  clans tend hearths under the High Tarn stair with firelight in doorways cut
  into the black stone, the cairn road and the old Convergence gate half ajar.

## 2. Second story for every place that had only one

The seven places that now carry place stories are the "standable places"
audited by the receipt (the seven zone ids in `STANDABLE_PLACES`). Each has
exactly two beats on different trees and nodes. The four places that had one
story after round 18 each got a second beat from a different speaker, on a new
appended node reached from a new choice on node 0, using a different fact from
the same `ZoneData` and `world_content` lore rows:

### Gloamwood Depths (`zone_dungeon_forest_depths`)

Existing voice: Deep Warden (`deep_warden_greeting` node 12) -- roots in the
cavern walls, cold wet air, looters and cultists, what the forest swallowed.
Second voice: Herbalist (`village_herbalist_intro` node 14, choice
`What grows beneath the Gloamwood?`), new facts: old roots hollowed the
caverns long ago, pale fungus shows the path, looters pry at a vault door
sealed by people who meant it to stay shut, sealed chamber keepers at their
post.

> The Gloamwood Depths are the dark heart of the forest, where the old roots
> hollowed out the caverns long ago. Pale fungus shows the path down a
> root-lined throat of stone, and the vault door the looters pry at was sealed
> by people who meant it to stay shut. Follow the roots deeper to the sealed
> chamber, where the vault's keepers are still at their post.

### Haven Coliseum (`zone_arena_coliseum`)

Existing voice: Village Elder (`village_elder_greeting` node 10) -- ring of old
stone and new timber, six species settling old wars, marshals call bouts and
keep the shield. Second voice: Strand Keeper (same tree
`strand_keeper_greeting` node 9, choice `What does the ledger say of the
Haven Coliseum?`), new facts: the reclaimed arena at Haven's edge, six
species fought wars here once, duels under one unbroken sky, twelve fighters
to a bout in six-a-side parties. The Village Smithy tree was left untouched
because its two opening replies are pinned by the dialogue UI receipts.

> The Haven Coliseum is the reclaimed arena at Haven's edge, where six
> species fought their wars once and now duel under one unbroken sky. The
> marshals call the bouts and keep the shield; a bout takes twelve fighters,
> six to a side. The Concord keeps the page on every one of them, and the
> sand is the one ground at Haven's edge I never have to write a claim
> against.

### The Sundered Valley (`zone_royale_valley`)

Existing voice: Concord Herald (`concord_herald_intro` node 5) -- rift-scarred
valley sealed since the last war, old wounds in the floor, fog at the edges,
marshals walk the bounds and keep the tally. Second voice: Strand Keeper
(`strand_keeper_greeting` node 8, choice `What does the ledger say of the
Sundered Valley?`), new facts: valley closed when the last war ended, marshals
kept it empty, their dream of a bout where thirty enter and one walks out, the
bounds closing in, rules carved on the boundary stones before the bout is
called.

> The Sundered Valley was closed when the last war ended, and the marshals
> have kept it empty ever since. They dream of a bout where thirty enter and
> one walks out, and the bounds themselves will close in -- but the contest
> has not been called. Read the boundary stones at the seal; the rules are
> carved there already.

### The Sunken Vault (`zone_dungeon_sunken_vault`)

Existing voice: Mag the Salvor (`sundered_salvor_talk` node 11) -- flooded
strongroom under the old coast road, ledger nailed to a drowned door, the
water seam, the things left to guard the deposit. Second voice: Village Banker
(`village_banker_intro` node 8, choice `What lies under the old coast road?`),
new facts: water line at a traveller's chest, ledger ink run but readable,
drowned clerks as the only record of who signed, read the ledger before the
door, look for the clerk's mark beside the one deposit never collected.

> The Sunken Vault is a flooded strongroom under the old coast road, and the
> water line rings the stone at a traveller's chest. The ledger still hangs
> nailed to the drowned door, ink run but still readable, and the vault's
> drowned clerks are the only record of who signed for the store. Read it
> before the door, and look for the clerk's mark beside the one deposit that
> was never collected.

Root Camp keeps its two voices (Deep Warden node 13, Herbalist node 13) and
all four round 17 beats stay on their original trees and nodes. Total: 14
beats across 7 places, 2 per place.

## 3. Reachability and the receipt test

Extended `game/tests/test_world_place_stories.gd` (pinned under `[world]` in
`scripts/testsets.conf`; no new test name):

- A. 14 beats resolve from node 0 at runtime through real `DialogService`,
  are ASCII, clean of forbidden voice tokens, have 2 to 4 sentences, name the
  place title and recorded facts, resolve their `ZoneData` with the same title,
  and carry a `place_id` whose `DataService.get_place_detail()` clause is a
  shorter true part of the lore overview. Every one of the seven standable
  places has exactly two beats on different trees and nodes, and the story
  place set equals `STANDABLE_PLACES`.
- B. `relations.json` still declares the optional nested
  `dialogues.nodes.place_id -> zones/biomes` edge, 0 baselines, and all 14
  beats resolve to real zones.
- C/D. The seven hint callbacks, round 16 alternates and T138 rows stay
  untouched.
- E. Resident reachability: the test loads the real zones through
  `ZoneManager.load_zones()`, calls real `SpawnService.spawn_all_offering_npcs()`,
  and for each of the four new residents proves: the NPC record resolves with
  `zone_id`, `zone_anchor == "zone"` and a dialogue include for its tree; the
  zone's `npcs` list names it; its computed seat is inside the zone disc via
  `contains_surface`; the waypoint landing from `bind_point` is within a 40 m
  walk; a live body exists after the sweep at the seat and is booked in the
  authored zone; a real player body is walked step by step from the landing
  to within 1.5 m of the speaker (inside the 12 m interaction reach); and
  `NPCEntity.on_interact(player)` opens the resident tree, then the beat
  choice returns the expected speaker and exact place-story text.

## 4. Relations, graph and mirror

Relations were regenerated with the round 17 edge family unchanged: 58
families, 130 edges + 3 path edges, 0 baselines, 104 leaves (leaf manifest
104/104 unchanged). `zones.npcs` now resolves the four new zone roster rows
with 0 dangling. The codex graph grew from 1458 to 1466 records and from 3755
to 3830 edges (four new NPCs, four new dialogue trees and their includes,
models and zone links); new family hash
`5b711e0d5dc55a583a4032f2fe9eac4d638eb18b96e0a81b1c878214663a1f7d`.
`scripts/test_codex_graph.mjs` pins the new totals and the 14 dialogue-to-zone
links. `src/data/godot_data.json` was resynced (24 NPCs, 24 dialogues, 143
dialogue variants unchanged).

Updated pins: `test_world_copy_receipt.gd` (Herbalist 15, Old Brack 10,
Haven Tidewright 6, Concord Herald 6, Village Banker 9, Strand Keeper 10;
Deep Warden 14, Village Elder 11, Mag 12, Haven Jeweler 6, Concord Banker 8,
Armory 8, Master Trainer 8, Village Smithy 10 unchanged),
`test_world_lore_receipt.gd` (Strand Keeper 10), `test_npc_anim_roots.gd`
(authored NPC registry 24), and the old remote Gull Island / Dark Highlands
beat assertions were replaced in `test_world_place_stories.gd` and
`scripts/test_codex_graph.mjs`.

## 5. Gates

- import: 0 errors
- smoke (`scripts/godot_test_runner.sh --set smoke -j 4`): 25 passed, 0 failed
- focused batch: 21 passed, 0 failed, followed by a 9-test re-run (9 passed,
  0 failed) after moving the Haven Coliseum beat off the UI-pinned Village
  Smithy tree to Strand Keeper (`test_world_place_stories`,
  `test_dialogue_weather_variants`, `test_world_copy_receipt`,
  `test_world_next_place_return`, `test_world_next_place_more_speakers`,
  `test_world_next_place_speech`, `test_data_graph_receipt`,
  `test_data_graph_walker`, `test_data_family_parity`,
  `test_world_lore_receipt`, `test_dialog_flow_live`,
  `test_world_lore_speakers`, `test_world_band_reactions`,
  `test_village_chain`, `test_dead_content_wiring`, `test_npc_seats`,
  `test_seat_frame`, `test_zone_containment_arc`, `test_quest_completability`,
  `test_first_hour`, `test_agent_go_to`, plus the CI-caught batch
  `test_npc_anim_roots`, `test_dialogue_ui_flow`, `test_dialog_modal_panel`)
- `--lint-sets`: OK (835 declared, 888 runnable, 53 pinned)
- docs links: OK (405 files)
- task IDs: OK (114 rows, max T152 before this row; T153 added)
- `npm run sync:data` + `npm run check:data`: OK, web mirror current, leaf
  manifest 104/104
- `npm run test:codex-graph`: 15 passed, 0 failed
- `npm run verify:codex`: 18 passed, 0 failed
- tresridge lint: 58 families, 1466 records, 3813 edges, 0 violations, 0
  warnings; graph `--against`: 0 added, 0 removed, 0 changed, 1 not inferable
- `tsc --noEmit`: clean
- web export: `godot --headless --path game --export-pack "Web Default"`
  completed (exit 0)

## 6. What could not be verified

- No rendered frames were captured or viewed. The new residents reuse existing
  NPC models and icons and stand in Gull Island and Dark Highlands, so the look
  near them changes; this was verified through real spawned bodies, zone
  claims and a walked player body in headless script mode, not through drawn
  frames. A visual check in the running client is still wanted for their
  footing and spacing beside the existing landing geometry.
- No UI interaction run and no audio run: the dialogue panel, speech audio,
  terrain, props and shaders were not touched. Interaction was exercised
  through `NPCEntity.on_interact` and real `DialogService` in script mode.
- Full godot regression suite (`g1`-`g4`) runs on the PR checks, not in this
  local shell; local gates were smoke plus the focused batch above.
- The 12 other zones with lore rows but no place-story speakers were not
  audited as "standable places" for this round; the receipt's standable set is
  the seven zones that carry place stories. All seven have two stories.
