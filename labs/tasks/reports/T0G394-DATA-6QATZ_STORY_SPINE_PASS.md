# T0G394-DATA-6QATZ -- Story spine passes 1 and 2, writer-rule sweep, and Haven Wall Plate source

Round 25 DATA lane. PR #622 into `cairn`.

Base: #608 was open when checked, so the branch started from
`story/spine-2027-01-02` (`bd42d805`), the commit that carries
`labs/story-spine.md` and `labs/story-pass-quests.md`, and merged
`origin/cairn` (`3c1afd37`). While this round ran, #608 merged into `cairn`
at `f101630c`; that head was merged into the branch at `95883c67`, so the
PR is on the latest `cairn` and does not merge #608 itself.

- Implementation commit: `38981cfe939b6ed843afd1b94c3b9b705d6deee0`
- Latest `cairn` merge on branch: `95883c67` (`origin/cairn` at `f101630c`)

## 1. Pass 1 -- 43 missing `completion_reaction` lines

All 43 quests listed in Pass 1 now have a `completion_reaction`. Before:
43 quest files had no `completion_reaction` field. After: 0 missing, 0
empty. For 40 rows the proposed line was copied exactly. Three lines
contradicted their own quest description and were corrected:

| Quest id | Proposed line | Shipped line | Why the proposed line contradicted the description |
| --- | --- | --- | --- |
| `quest_boar_tusks` | Six tusks on the elder's table. The boars came down when the mast crop failed, and the old survey marked this meadow as good grain ground. The hedge is the elder's side of that line. | Six tusks on the elder's table. The boar came down when the mast crop failed, and the old survey marked this meadow as good grain ground. The hedge is the elder's side of that line. | The description names one thistle boar ("A thistle boar has been through the elder's hedges twice this season"), not several. |
| `quest_cull_the_warden` | The sentinel's log stops at the vault that never answered. It walked its patrol without an order for centuries. Fenwick writes the number down. "It did not fail. It was never called off." | The sentinel's log stops at the vault that stopped answering. It walked its patrol without an order for centuries. Fenwick writes the number down. "It did not fail. It was never called off." | The description says the vault "stopped answering centuries ago", not that it never answered. |
| `quest_mooncap_beds` | Four whole caps and a mended fence. The herbalist smells each one. "Something rooted them out, not an animal. Watch the beds. They answer the tide now." | Four whole caps and a mended fence. The herbalist smells each one. "Something rooted them out from under the fence. Watch the beds. They answer the tide now." | The description says "something has been rooting under the fence"; the proposed line denied the animal/fence reading the description gives. |

## 2. Pass 2 -- repeated turn-ins

- **"is read" (8):** all 8 proposed lines copied exactly.

| Quest id | Before | After |
| --- | --- | --- |
| `quest_deep_root_arch_walk` | The Root Arch plaque is read, and the rootway is clear for the count. | You stood under the Root Arch. The rootstone is warm even with the tide asleep, and the hearth count has one more day on it. |
| `quest_deep_root_cistern_walk` | The cistern rim marker is read, and the glow tide is logged. | The rim is swept and the glow tide is written against the stone. The rim carries no owner's name, only the count of fills. |
| `quest_deep_root_hearth_walk` | The hearth note is read, and the camp shelf knows what to mend. | The hearth note is read. The glow tide is the Deep Root breathing, and someone is still counting the answers. |
| `quest_deep_root_lake_walk` | The lake bank plaque is read, and the Underglow Lake keeps its curb. | The high marks on the curb say the lake held this line before the camp was built. The bank path stays open. |
| `quest_home_ring_high_shoulder_walk` | The high shoulder waymark is read, and Bran has the full count of the ring road. | The high shoulder waymark is counted and Bran has the whole ring road. Ysolde will hear the ridge stones still stand true. |
| `quest_hook_nexus_central` | The gate plaque is read and the old-world record has its line. | The gate plaque is read. The lamps flicker teal and amber, and the old-world record has a new line in it. |
| `quest_hook_novo_concord` | The waterfront plaque is read, and the city strand is written down. | A ledger of stone outlasts a promise spoken over ale. The city strand is written down. |
| `quest_hook_sundered_strait` | The tide beacon chart is read, and the channel watch has its answer. | The channel watch has its answer. The barque schedule still holds at the ford, fog or no fog. |

- **"the Alliance will hear" (7 rows):** 4 endings replaced, keeping the
  first sentence; 3 `keep` rows skipped untouched.

| Quest id | Before | After |
| --- | --- | --- |
| `quest_arch_salt_word` | The salt road will hear the Emberreach Arch is kept. The Human Alliance will remember the hand. | The salt road will hear the Emberreach Arch is kept. The Alliance pays its debts, and yours is written. |
| `quest_cairn_stela_word` | The Pale Cairn road will hear the plateau is kept. The Human Alliance will remember the hand. | The Pale Cairn road will hear the plateau is kept. The Alliance has long arms, and it remembers who walked them. |
| `quest_mire_word_fieldward` | The drovers will know the marsh road is open. The Human Alliance will hear the Drowned Causeway was kept. | The drovers will know the marsh road is open. Word of the causeway reaches the Alliance by nightfall. |
| `quest_root_thornhide_lip` | The Deep Root is quiet again, and the hearth is safe. The Alliance will hear that someone kept the camp shelf whole. | The Deep Root is quiet again, and the hearth is safe. Someone kept the camp shelf whole, and the Alliance will hear of it. |

Skipped `keep` rows: `quest_haven_alliance_oath`,
`quest_highlands_gate_oath`, `quest_shrine_pilgrim_word`. They are not in
the diff.

Totals: 43 Pass 1 inserts + 12 Pass 2 replacements + 4 sweep changes =
59 text edits on 55 unique quest files (3 Pass 1 description fixes are
inside the 43 inserts; the 4 sweep edits are inside files already changed
by Pass 1).

## 3. Own writer-rule sweep (`labs/story-spine.md` sec 6)

Corpus read: 126 quest `.tres` files (descriptions, objectives and
reactions), 33 lore sources, 56 dialogue trees and 170 dialogue variants
(940 unique dialogue lines).

| Rule | Finding | Change |
| --- | --- | --- |
| One fact per region / place naming | No quest, lore source or dialogue contradicts the sec 4 table. Place names align with their regional facts; the new Pass 1 lines use the same place facts. | None. |
| Bloom is a patient, never evil | 0 hits for "evil" in quests, lore sources and dialogues. Existing Bloom lines describe a patient, a garden-tender, or something sick, not an evil. `quest_study_the_bloom` keeps its existing "corruption" wording, which describes the condition, not a moral judgment. | None. |
| Verb is woke / answered / remembered; never powered on, built, manufactured | No "powered on" or "manufactured" in the corpus; existing "built" uses are people-built objects or approved old-world facts. One new proposed line used "built to haul"; three further lines either implied the Silence did something specific to a machine or described boats as no longer coming against the Gull Island / Sundered Strait facts. | 4 lines changed (below). |
| Five open mysteries stay open | No line answers or hints at an answer to one of the five mysteries. | None. |
| Round 23 wardens' three-state lines | Not rewritten; no dialogue or lore file was edited this round. | None. |

Sweep changes:

| Quest id | Before | After | Rule |
| --- | --- | --- | --- |
| `quest_bridge_defend` | The waystone steadies, its lamp settling from teal to gold. It woke ahead of its hour because the Silence left it half-awake. It is not broken, only slow. | The waystone steadies, its lamp settling from teal to gold. It woke ahead of its hour, and it is not broken, only slow. | Rule 3: nobody knows what the Silence did; the line no longer states a cause or hints at one. |
| `quest_watch_the_sky` | You open the almanac and the window answers with its four words. The Chronicle takes its entry. The Concord keeps time by the sky because the sky was the one old machine that never fell silent. | You open the almanac and the window answers with its four words. The Chronicle takes its entry. The Concord keeps time by the sky because the sky kept its round when the old machines went quiet. | Rule 3 / rule 4: keeps the sky fact without making it an exception that explains the Silence. |
| `quest_tide_salvage` | The tithe is hauled off the drag and the tide lets go of the fibers. Fenwick marks the deck repaired. "What the sea keeps standing near, it gives back. It kept hauling because it was built to haul." | The tithe is hauled off the drag and the tide lets go of the fibers. Fenwick marks the deck repaired. "What the sea keeps standing near, it gives back. It kept hauling because hauling is what it woke to do." | Rule 4: replaces "built" with "woke". |
| `quest_tideline_kelp` | Six clean threads cut at the holdfast. The braiding bench keeps its week. "The deep shelf stocked itself every season for boats that no longer come. The shelf does not know." | Six clean threads cut at the holdfast. The braiding bench keeps its week. "The deep shelf stocked itself every season for boats that had not yet arrived. The shelf does not know." | Rule 1: matches the Gull Island fact (care for boats that had not yet arrived) and the Sundered Strait fact (schedule still posted). |

## 4. Extra item -- one level-10 plate gets a real source

Chosen id: **`arm_guardian_chest`** (display name "Haven Wall Plate").

- Source: `game/data/npc_offerings/vendor_quartermaster_human.tres`
  ("Haven Alliance Stores"), NPC `npc_haven_quartermaster` (Maren).
- New shelf row: `{"item_id": "arm_guardian_chest", "qty": 1, "min_rank": 2}`
  inserted after the shield row. `min_rank` 2 is Honoured (reputation 250
  with `faction_human`).
- Receipt: section H in `game/tests/test_gear_obtainable.gd` checks the
  row on the shelf, then has an Honoured level-10 hero buy the plate
  through `VendorService.buy_item(pid, "vendor_quartermaster_human",
  "npc_haven_quartermaster", "arm_guardian_chest", 1)`, checks the item is
  in the bag, and checks gold is charged.

Receipt lines from `test_gear_obtainable`:

```
PASS  the Haven Wall Plate is named on the Haven Alliance Stores shelf at Honoured -- row=true rank=2
PASS  an Honoured level-10 hero buys the Haven Wall Plate from Maren -- Purchased Haven Wall Plate
PASS  the purchased Haven Wall Plate is in the bag -- count=1
PASS  the plate purchase charged gold -- 5000 -> 4240
```

`arm_bulwark_pauldrons` was not given a source this round; it remains the
Art-side follow-up.

## 5. Checks

Focused Godot tests: 15 files, 1165 checks passed, 0 failed:

| Test | Result |
| --- | --- |
| `test_world_quests` | 568 passed |
| `test_gear_obtainable` | 19 passed |
| `test_content_reachability` | 51 passed |
| `test_world_factions` | 71 passed |
| `test_dialogue_quest_states` | 106 passed |
| `test_landmark_catalog` | 28 passed |
| `test_data_naming_lint` | 68 passed |
| `test_data_graph_receipt` | 58 passed |
| `test_data_graph_walker` | 14 passed |
| `test_world_lore_receipt` | 20 passed |
| `test_world_boards_and_lore` | 43 passed |
| `test_quest_completability` | 15 passed |
| `test_world_quest_finding` | 36 passed |
| `test_world_place_stories` | 10 passed |
| `test_world_copy_receipt` | 58 passed |

Data gates:

- `npm run sync:data`: PASS; web mirror refreshed (`src/data/godot_data.json`).
- `npm run gen:relations --write` with `TRESRIDGE`: PASS; no declaration
  change (62 families, 154 edges + 5 path + 2 deep, 100 leaves).
- `npm run check:data`: PASS (mirror current; leaf manifest 100/100).
- `npm run check:docs-graph`: PASS (sections 2 and 4 match the graph).
- `npm run test:codex-graph`: 18/18 PASS; totals updated to 62 families,
  1797 records, 8184 edges, 100 orphans/leaves; family-count hash updated
  to `430cf0ff7778710158d36062da88b641d13f8c079e4625304c084da13a07bb29`
  (the new vendor shelf row adds one `npc_offerings` edge).
- `npm run verify:codex`: 19/19 PASS.
- `python3 scripts/gen_icons.py --check`: PASS (868 referenced, 0 mints,
  868 kept, residue 0).
- `sh scripts/tasks_gate.sh`: PASS (99 tasks, 7 open, 0 errors).
- `python3 scripts/tasks_log.py index --all`: PASS (43 day indexes
  current).

## 6. Notes and limits

- Text-only for quests; no quest id, schema field, reward or objective
  changed.
- No lore source or dialogue file changed this round, so the wardens'
  three-state lines from round 24 are untouched.
- `arm_bulwark_pauldrons` still has no source.
