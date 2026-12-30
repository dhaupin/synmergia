# T151-SYN-ZJT98 -- world lane round 17: place stories, wired place links, and hinted detail callbacks

Task key: `T151-SYN-ZJT98`. Branch cut from the latest `cairn` at
`108081435e558ad9b3b6f7e7785afd45779c586f` (round 16 merge PR #459). No
terrain, prop, shader, sky or atmosphere files touched. No UI files touched;
the speech panel is unchanged, so no rendered frames were requested or viewed.

## 1. Four landmark stories, each about a real place no speaker named yet

Each beat is one appended talk node in an existing speaker tree, reached from
a new choice on node 0, in that speaker's own voice, 2 to 4 lines, and carries
a new optional node key `place_id` that names the place record it speaks about.
No existing row was rewritten or removed.

### Deep Warden -> Gloamwood Depths (`zone_dungeon_forest_depths`)

Tree `deep_warden_greeting`, node 12 (12 -> 13 nodes), choice on node 0:
`What grows under the Gloamwood?`

> The Gloamwood Depths. Ancient roots come down from the green world above and
> twist through the cavern walls, and the air stays cold and wet. Looters and
> cultists have made a lair among them, drawn by what the forest swallowed and
> never gave back. The roots ask the stone whether there is room, and the
> stone answers honestly -- I count them on my rounds.

### Village Elder -> Haven Coliseum (`zone_arena_coliseum`)

Tree `village_elder_greeting`, node 10 (10 -> 11 nodes), choice on node 0:
`What is the ring of stone at Haven's edge?`

> The Haven Coliseum, young one -- a ring of old stone and new timber where the
> six species settle old wars in small, honest groups. The marshals call the
> bouts and keep the shield. It is the one place at Haven's edge where nobody
> asks which side you were born to.

### Concord Herald -> The Sundered Valley (`zone_royale_valley`)

Tree `concord_herald_intro`, node 5 (5 -> 6 nodes), choice on node 0:
`What does the Concord keep of the Sundered Valley?`

> The Sundered Valley. A rift-scarred valley kept sealed since the last war,
> its floor cut by old wounds in the land and its far edges lost in fog. No
> one lives there -- the marshals walk the bounds between seasons and keep the
> tally of those who may enter, and the Concord writes both down.

### Mag the Salvor -> The Sunken Vault (`zone_dungeon_sunken_vault`)

Tree `sundered_salvor_talk`, node 11 (11 -> 12 nodes), choice on node 0:
`What lies under the old coast road?`

> The Sunken Vault. A flooded strongroom under the old coast road, its ledger
> still nailed to a drowned door. The water came in through a seam nobody
> signed off on, and the things left to guard the deposit kept their orders. I
> have not been down to check the fee -- and I do NOT lie about the fee.

Why these places: each is a real `ZoneData` record with its own
`world_content` lore row (same title, overview and people row), each had zero
mentions in any dialogue tree or dialogue variant before this round, and each
fits the speaker who tells it: the Warden counts what grows in the deep, the
Elder remembers Haven's fence and its arena, the Herald keeps the Concord's
sealed ground, and Mag works the flooded coast road's salvage.

## 2. Place link in the graph

`scripts/gen-relations.mjs` curates one new optional nested edge, following
the `dialogue_variants.lore_zone` pattern:

```js
'dialogues.nodes.place_id': { target: ['zones', 'biomes'], kind: 'nested', required: false },
```

Regenerated `game/data/relations.json` (58 families, 130 edges + 3 path edges,
104 leaves unchanged, 0 baselines), `game/data/leaf_manifest.json` (104/104,
no new leaves) and the generated tables/docs. The codex graph resolves the
four new links:

- `dialogues:deep_warden_greeting` -> `zones:zone_dungeon_forest_depths` (`nodes.place_id`)
- `dialogues:village_elder_greeting` -> `zones:zone_arena_coliseum` (`nodes.place_id`)
- `dialogues:concord_herald_intro` -> `zones:zone_royale_valley` (`nodes.place_id`)
- `dialogues:sundered_salvor_talk` -> `zones:zone_dungeon_sunken_vault` (`nodes.place_id`)

## 3. Hint callbacks that know the place

`DataService.get_place_detail(place_id)` derives a short true clause from
the arrived place's own lore `overview` (trimmed at a natural boundary, never
longer than the row). `DialogueVariantData.resolved_text()` gains a fourth
argument and the `{hinted_detail}` placeholder, and `DialogService` fills it
when the `hint_return = "arrived"` callback fires. The five single-row
callbacks now name that detail (Old Brack and the Haven Jeweler keep their
round 16 rows without it):

- Deep Warden: `You asked where to walk, and you went to {hinted_place} -- {hinted_detail}. I keep the count of walked ground, and the count has moved since you stood here. That is how it should be.`
- Village Elder: `You went out to {hinted_place} -- {hinted_detail} -- and came back, young one? The fence looks different after a walk like that. Come in and tell me what you saw.`
- Concord Herald: `You asked the pillar where to walk, and {hinted_place} is on your page now -- {hinted_detail}. The Concord writes a walked place the same as any other, but I remember who asked first.`
- Mag: `You asked where to walk and you went to {hinted_place} -- {hinted_detail}. Good. I trust a pair of boots that come back muddy more than a promise that stays dry.`
- Haven Tidewright: `You asked where to walk and came back from {hinted_place} -- {hinted_detail}. Good. I have fitted a fence to less sure feet than yours. Sit by the tar bucket and tell me what the road is like.`

Two new public surface points: `DataService.get_place_detail()` and the
fourth `resolved_text()` argument (default empty, so existing callers keep
their old text).

## 4. Receipts

New pinned test `game/tests/test_world_place_stories.gd` (pinned under
`[world]`; no UI changed so not added to `[ui]`):

- A. each beat node exists at the stated index, carries the exact `place_id`,
  is reached from node 0 at runtime through the real `DialogService`, is
  ASCII, clean of forbidden voice tokens, has no exclamation mark, is 2 to 4
  sentences, names the place title and true lore facts; the `ZoneData` record
  resolves with the same title, the lore row exists, and the callback detail
  clause is a shorter true substring of that overview.
- B. `relations.json` declares `dialogues.nodes.place_id` as optional nested
  targeting `zones` + `biomes`, has 0 baselines, and all four beat ids resolve
  to real zones.
- C. all seven hint callbacks (including the two unchanged ones) fire once per
  choice and then greet again; the five changed rows contain `{hinted_detail}`
  and their spoken callback contains the place title and the true detail;
  Old Brack and Haven Jeweler do not gain the placeholder.
- D. round 16 alternates (`variant_*_next_place_b`) and the six T138 hint
  rows keep their priority, visit ordinal, node, state and placeholder;
  every hint choice and hint node stays in place.

Updated pins: `test_dialogue_weather_variants.gd` (5 callback text pins, seam
expectation with the detail argument, placeholder validation),
`test_world_next_place_return.gd` and `test_world_next_place_more_speakers.gd`
(resolved callback text with the detail argument; Mag tree count 12),
`test_world_copy_receipt.gd` (Deep Warden 13, Village Elder 11, Mag 12,
Concord Herald 6 nodes), `test_data_graph_receipt.gd` (133 edges, new edge
hash, new edge check), `test_data_graph_walker.gd` (133 declared edges),
`test_dialog_flow_live.gd` (seven Village Elder replies including the new
place beat choice, farewell at child 6), `scripts/test_codex_graph.mjs` (1458
records, 3698 edges, new family hash, new four-place-links test), and the
synced web mirror `src/data/godot_data.json` (143 dialogue variants, 4
`place_id` values).

## 5. Gates

- import: 0 errors
- smoke: 25 passed, 0 failed
- focused batch: 10 passed, 0 failed (`test_world_place_stories`,
  `test_dialogue_weather_variants`, `test_world_copy_receipt`,
  `test_world_next_place_return`, `test_world_next_place_more_speakers`,
  `test_world_next_place_speech`, `test_data_graph_receipt`,
  `test_data_family_parity`, plus the two CI follow-ups
  `test_dialog_flow_live` and `test_data_graph_walker`)
- `--lint-sets`: OK, 835 declared / 888 runnable / 53 pinned
- docs links: OK (394 files)
- task IDs: OK (112 rows, max T151)
- `sync:data` + `check:data`: OK, web mirror current, leaf manifest 104/104
- `test:codex-graph`: 15 passed, 0 failed
- `verify:codex`: 18 passed, 0 failed
- tresridge lint: 58 families, 1458 records, 3681 edges, 0 violations, 0
  warnings; graph `--against`: 0 added, 0 removed, 0 changed, 1 not inferable
- `tsc --noEmit`: clean
- web export: `godot --headless --path game --export-pack "Web Default"`
  completed (`DONE savepack`, exit 0)

## 6. What could not be done

- No rendered frames or panel views: the speech panel, dialogue bar and UI
  were not changed, so frames were not required. All behavior was proven
  through the real `DialogService`, `DataService`, `ZoneManager` visit ledger
  and player body in script-mode tests.
- No new biome-band place beats: the four chosen places are `ZoneData`
  records. BiomeBand linking works through the same edge target list, but no
  band beat was added this round.
- Task key note: `task_ids.py next` now yields `T151-SYN-ZJT98` (the earlier
  reserved key was below the current max T150), so this round's report,
  changelog, TASKS row and commits use `T151-SYN-ZJT98`.
