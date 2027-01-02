# T152-SYN-DN9CY -- world lane round 18: two voices for the last unnamed places, and detail on every hint callback

Task key: `T152-SYN-DN9CY`. Branch cut from the latest `cairn` at
`0d4761e2ff641559ebfa063428a3fd75a1a1a75a` (round 17 merge PR #460). No
terrain, props, shaders, speech panel or other UI files touched, so no frames
or audio were verified. The web mirror `src/data/godot_data.json` was resynced
via `npm run sync:data` (143 dialogue variants unchanged in count, six new
dialogue beat nodes and four updated callback texts).

## 1. Place stories for Root Camp, Gull Island and Dark Highlands

Each place record was read through `DataService` (`get_zone`,
`get_lore_for_place`, `get_place_detail`). Each beat is 2 to 4 lines in the
speaker's own voice, sits on a new appended node reached from a new choice on
node 0 of an existing tree, carries the `place_id` node key, and states only
facts held by the `ZoneData` record and its `world_content` lore row (title,
overview, people, first_sight, history, hook). Each of the three places now
has two voices, on different trees and different nodes.

### Root Camp (`zone_deep_root_camp`) -- The Root Camp

Record facts used: strata-lit shelf deep in the underworld; Warden keeps a
hearth for travellers the sun never finds; camp cut on the first shelf the
old keepers could warm; Warden tends the fire and counts the tides along the
wall; travellers rest on the shelf between crossings.

- **Deep Warden** -- `deep_warden_greeting`, node 12 -> 13 (choice on node 0:
  `What is the Root Camp?`):

  > The Root Camp. A strata-lit shelf deep in the underworld, and the one warm
  > circle the sun never finds. The camp was cut on the first shelf the old
  > keepers could warm, and I have kept that hearth alive through every
  > passing down here since. Travelers rest on the shelf between crossings; I
  > count the tides along the wall, and the wall does the rest.

- **Herbalist** -- `village_herbalist_intro`, node 12 -> 13 (choice on node 0:
  `What do you know of the Root Camp?`):

  > The Root Camp? A strata-lit shelf deep in the underworld, where the Warden
  > keeps a hearth for travellers the sun never finds. The old keepers cut
  > the camp on the first shelf they could warm, and the hearth has stayed
  > lit through every passing since. I have never taken that road myself --
  > the roots I know end at the Gloamwood fence -- but I know the Warden's
  > name, and I would trust a fire he keeps.

### Gull Island (`zone_gull_island`)

Record facts used: volcanic plateau offshore of the spawn shore, ringed by
black basalt; gulls treat every ledge as their own; no one farms it; Concord
charting parties left a few markers and a moor pin; landing is black sand
under a wall of old lava; old survey cairns on the plateau.

- **Old Brack** -- `sundered_ferry_talk`, node 9 -> 10 (choice on node 0:
  `What is Gull Island?`):

  > Gull Island. A volcanic plateau offshore of the spawn shore, ringed by
  > black basalt and loud with gulls that treat every ledge as their own.
  > Nobody farms it -- the gulls hold the rock, and the Concord's charting
  > parties left only a few markers and a moor pin. The barque brings you in
  > on black sand under a wall of old lava, and the old survey cairns on the
  > plateau are the only sign anyone meant to stay.

- **Haven Tidewright** -- `tidewright_fenwick_intro`, node 5 -> 6 (choice on
  node 0: `What do you know of Gull Island?`):

  > Gull Island? A volcanic plateau offshore of the spawn shore, ringed by
  > black basalt and loud with gulls that treat every ledge as their own. No
  > one farms it -- the Concord's charting parties left only a few markers and
  > a moor pin, and a moor pin is the one thing on that rock a plankwright
  > would call work. The landing is black sand under a wall of old lava that
  > still looks warm.

### Dark Highlands (`zone_dark_highlands`)

Record facts used: cold, wind-scoured upland of black rock and cairn-marked
roads; ember-lit clan holds cut into the cliffs; long stair of the High Tarn;
road climbs between stacked cairns dusted with ash; Akkan clans hold the
cliffs and guard the old Convergence gates; highlands were the Horde's shield
before the Silence; cairn road past the last hold ends at a gate half ajar.

- **Concord Herald** -- `concord_herald_intro`, node 5 -> 6 (choice on node 0:
  `What does the Concord keep of the Dark Highlands?`):

  > Dark Highlands. A cold, wind-scoured upland of black rock and cairn-marked
  > roads, cut by ember-lit clan holds and the long stair of the High Tarn.
  > The road climbs between stacked cairns dusted with ash, while firelight
  > leaks from doorways cut straight into the black stone. The Akkan clans
  > hold those cliffs and guard the old Convergence gates with a suspicion
  > that does not soften for strangers; the Concord keeps the page, not the
  > peace.

- **Strand Keeper** -- `strand_keeper_greeting`, node 7 -> 8 (choice on node 0:
  `What does the ledger say of the Dark Highlands?`):

  > The Dark Highlands. A cold, wind-scoured upland of black rock and
  > cairn-marked roads, cut by ember-lit clan holds and the long stair of the
  > High Tarn. The highlands were the Horde's shield before the Silence, and
  > the Akkan clans still keep the old Convergence gates their ancestors
  > swore to watch. Take the cairn road past the last hold and the gate waits
  > in the rock with its door half ajar.

Note on "two voices that live there": Root Camp has one resident NPC (the
Deep Warden), and Gull Island and Dark Highlands have no resident NPC records
in the data. The second voices are existing speakers who know those places
through their trade or records (the Herbalist who names the Deep Warden, the
ferryman Old Brack who runs the Gull Island crossing, the Haven Tidewright who
knows the moor pin, the Concord Herald and the Strand Keeper who keep the
written record). All six beats are new nodes on different trees and nodes.

## 2. Place link in the graph

The round 17 edge family `dialogues.nodes.place_id -> zones/biomes` (optional
nested, curated in `scripts/gen-relations.mjs`) was reused. Relations were
regenerated: 58 families, 130 edges + 3 path edges, 0 baselines, 104 leaves
(unchanged; no new leaf, leaf manifest 104/104). All ten place beats
(`place_id` values on dialogue nodes) resolve to real zone records, and the
codex graph now resolves ten dialogue-to-zone links, including:

- `dialogues:deep_warden_greeting` -> `zones:zone_deep_root_camp`
- `dialogues:village_herbalist_intro` -> `zones:zone_deep_root_camp`
- `dialogues:sundered_ferry_talk` -> `zones:zone_gull_island`
- `dialogues:tidewright_fenwick_intro` -> `zones:zone_gull_island`
- `dialogues:concord_herald_intro` -> `zones:zone_dark_highlands`
- `dialogues:strand_keeper_greeting` -> `zones:zone_dark_highlands`

## 3. Every hint callback names a true place detail

`DataService.get_place_detail()` and `resolved_text()` already carried the
`{hinted_detail}` mechanism from round 17. The two untouched speakers now use
it too, for both their first-walk and second-walk callbacks:

- `variant_ferryman_hint_back` (Old Brack): `Back at the moor pin already? You walked to {hinted_place}, then -- {hinted_detail}. Good. The tide keeps its word for those who keep theirs.`
- `variant_ferryman_hint_back_b` (Old Brack, visit_ordinal 1): `You took the road I named -- {hinted_place} -- {hinted_detail}. Dry ground under your boots and a story for the crossing. I will take that trade.`
- `variant_jeweler_hint_back` (Haven Jeweler): `You went to {hinted_place} -- {hinted_detail}? Good. A road walked is worth more than a road talked about, and I do not say that to everyone who leans on this bench.`
- `variant_jeweler_hint_back_b` (Haven Jeweler, visit_ordinal 1): `Back from {hinted_place} -- {hinted_detail}, dear? Then you have seen something worth the walking. Do not drip on the pearl.`

The other five callback rows (Deep Warden, Village Elder, Concord Herald, Mag,
Haven Tidewright) were not changed. All seven walk-next speakers now name the
arrived place title and one true detail trimmed from that place's own lore
`overview` by `get_place_detail()` (for Meadowhaven, the detail clause is
`A wide, quiet meadow on Haven's doorstep`).

## 4. Receipt test

Extended `game/tests/test_world_place_stories.gd` (pinned under `[world]` in
`scripts/testsets.conf`) with real `DataService`, `DialogService`,
`ZoneManager` visit ledger and player body, no stub data:

- A. all ten beats (four from round 17, six new) exist at the stated node,
  carry the exact `place_id`, resolve from node 0 at runtime, are ASCII, have
  no forbidden voice token, no `!`, 2 to 4 sentences, name the place title and
  record facts, resolve their `ZoneData` with the same title, have a real lore
  row, and `get_place_detail()` is a shorter true substring of that overview.
  Each of the three new places has exactly two beats on different trees and
  nodes.
- B. `relations.json` declares `dialogues.nodes.place_id` as optional nested
  targeting `zones` and `biomes`, has 0 baselines, and all ten beats resolve
  to real zones.
- C. all seven hint callbacks fire once per choice and then greet again; all
  seven name the place title and the true detail clause.
- D. the round 16 alternates (`variant_*_next_place_b`) and six T138 hint rows
  keep their priority, visit ordinal, node, state and placeholder; every hint
  choice and node stays in place.

Updated pins: `test_dialogue_weather_variants.gd` (four callback text pins),
`test_world_next_place_return.gd` (callback resolved text with detail),
`test_world_copy_receipt.gd` (Herbalist 14, Deep Warden 14, Old Brack 11,
Haven Tidewright 7, Concord Herald 7, Strand Keeper 9 nodes),
`test_world_lore_receipt.gd` (Strand Keeper 9 nodes),
`scripts/test_codex_graph.mjs` (1458 records, 3755 edges, new family hash,
extended place-link assertions), and `src/data/godot_data.json`.

## 5. Gates

- import: 0 errors
- smoke (`scripts/godot_test_runner.sh --set smoke -j 4`): 25 passed, 0 failed
- focused batch: 14 passed, 0 failed (`test_world_place_stories`,
  `test_dialogue_weather_variants`, `test_world_copy_receipt`,
  `test_world_next_place_return`, `test_world_next_place_more_speakers`,
  `test_world_next_place_speech`, `test_data_graph_receipt`,
  `test_data_graph_walker`, `test_data_family_parity`,
  `test_world_lore_receipt`, `test_dialog_flow_live`,
  `test_world_lore_speakers`, `test_world_band_reactions`,
  `test_village_chain`)
- `--lint-sets`: OK (835 declared, 888 runnable, 53 pinned)
- docs links: OK
- task IDs: OK
- `npm run sync:data` + `npm run check:data`: OK, web mirror current, leaf
  manifest 104/104
- `npm run test:codex-graph`: 15 passed, 0 failed
- `npm run verify:codex`: 18 passed, 0 failed
- tresridge lint: 58 families, 1458 records, 3738 edges, 0 violations, 0
  warnings; graph `--against`: 0 added, 0 removed, 0 changed, 1 not inferable
- `tsc --noEmit`: clean
- web export: `godot --headless --path game --export-pack "Web Default"`
  completed (exit 0)

## 6. What could not be verified

- No rendered frames: no visible panel changed (dialogue trees and variant
  rows only), so frames were not viewed.
- No UI interaction run, no audio run: the speech panel and audio were not
  touched. Behavior was verified through real services in script mode only.
- Full godot regression suite (`g1`-`g4`) runs on the PR checks, not in this
  local shell; local gates were smoke plus the focused batch above.
- The two new voices for Gull Island and Dark Highlands are not new resident
  NPCs; no new NPC record or placement was added. If round 19 wants physical
  speakers standing on those zones, that needs NPC placement work.
