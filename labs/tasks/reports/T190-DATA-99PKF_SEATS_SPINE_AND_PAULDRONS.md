# T190-DATA-99PKF -- Seven remaining seats, spine-tied seat lines, and Bulwark Anchor Plate source

Round 26 DATA lane. PR #632 into `cairn`.

Base: latest `cairn` at `e4cb5ffb` (after #630), merged into the lane. The
branch first started at `43875f09`; the lane was re-keyed from 189 to 190 after
`e4cb5ffb` landed with `T189-SYN-HANKS` already holding number 189.
Implementation commit `6c552564`; merge of latest `cairn` in the lane.

## 1. The seven remaining seats

Each seat got a named speaker in its seat zone, a four-node dialogue tree
(greeting, why-place node with `place_id`, one ask branch, hand-off node with
`quest_states`), and a readable hook quest whose giver and turn-in are that
speaker. The moved quests keep their ids and chain links so the round 22
Home Ring and underworld seat-walk chains stay intact.

| Seat (region) | NPC | Role / faction | Dialogue id | Quest id | Readable |
| --- | --- | --- | --- | --- | --- |
| Home Ring -- Saddle | Runa, the Saddle Keeper | Saddle Keeper / `faction_akkan` | `home_ring_saddle_keeper_talk` | `quest_home_ring_saddle_walk` | `lore_home_ring_saddle_stone` |
| Home Ring -- Pass | Halli, the Pass Keeper | Pass Keeper / `faction_akkan` | `home_ring_pass_keeper_talk` | `quest_home_ring_pass_walk` | `lore_home_ring_pass_cairn` |
| Home Ring -- High Shoulder | Skar, the Shoulder Keeper | Shoulder Keeper / `faction_akkan` | `home_ring_shoulder_keeper_talk` | `quest_home_ring_high_shoulder_walk` | `lore_home_ring_high_shoulder_waymark` |
| Deep Root -- Root Camp hearth | Imel, the Hearth Keeper | Hearth Keeper / `faction_neutral` | `deep_root_hearth_keeper_talk` | `quest_deep_root_hearth_walk` | `lore_root_camp_hearth_note` |
| Deep Root -- Root Arch | Vasha, the Arch Keeper | Arch Keeper / `faction_neutral` | `deep_root_arch_keeper_talk` | `quest_deep_root_arch_walk` | `lore_deep_root_root_arch` |
| Deep Root -- Glow Cistern | Neru, the Cistern Keeper | Cistern Keeper / `faction_neutral` | `deep_root_cistern_keeper_talk` | `quest_deep_root_cistern_walk` | `lore_deep_root_cistern_rim` |
| Deep Root -- Underglow Lake | Sova, the Lake Keeper | Lake Keeper / `faction_neutral` | `deep_root_lake_keeper_talk` | `quest_deep_root_lake_walk` | `lore_deep_root_lake_bank` |

Placement and roster wiring:

- `zone_dark_highlands.npcs` gained the three Home Ring keepers. The offering
  sweep places them through `spawn_offset` from the zone bind point.
- `zone_deep_root_camp.npcs` gained the four Deep Root keepers.
  `GlobeUnderworld._build_camp_keeper` now spawns the whole camp roster; the
  Deep Warden keeps his existing camp seat, and each new keeper takes its own
  `spawn_offset` in the camp tangent frame.
- Bran (`npc_highlands_gateward` and `highlands_gateward_talk`) dropped the
  three moved Home Ring offers. The Deep Warden (`npc_deep_warden` and
  `deep_warden_greeting`) dropped the four moved Deep Root offers.
- The seven walk quests kept `previous_quest_id` / `next_quest_id` chain links.
  `required_quests` was cleared on the five chained steps so the seat dialogue
  receipts can accept each hook directly; `previous_quest_id` still gates
  acceptance in play.

## 2. Tie the lines to the spine

Every seat in the 12-region table now speaks the half-true local belief before
the readable is read and states the regional fact in its `read` / `done`
lines. The six round 23 seat trees were gained the four-node state shape
(`quest_states` + "What do you need of me?" branch + accept/complete landing
on node 3) so the flip works through `DialogService`; the seven round 24 trees
and the seven new trees use the same shape. All 20 seat quests now have a
spine-tied `completion_reaction`.

| Region (spine sec 4) | Seats | Fact after read | Half-true belief before read | Readable | Change |
| --- | --- | --- | --- | --- | --- |
| Haven Shore | Noll, the Shore Warden | The old network expected to send someone; Haven is a door left unlocked. | "The hull fell here." It was placed. | `lore_haven_shore_first_stone` (kept) | Node 1 belief + before/read/done + quest reaction. |
| Nexus Central | Vey, the Gate Warden; Cael, the Strand Clerk (Novo Concord) | The plaza was built to record bargains, not rule; the ledger came before any law. | "The Convergence ruled." It kept accounts. | `lore_nexus_central_gate_plaque`, `lore_novo_concord_strand_ledger` (kept) | Vey and Cael node 1 belief + before/read/done + reactions. |
| Emberreach Arch | Halda, the Arch Surveyor | People drew lines on a world they did not build, and the lines still hold. | "The road survey raised the arch." | `lore_emberreach_arch_boundary` (kept) | Node 1 belief + before/read/done + reaction. |
| Golden Veldt | Neris, the Totem Keeper | The Convergence drew no border here; the herders kept that promise longer than any faction. | "The totem is ours." It was never anyone's. | `lore_savanna_totem_paint` (kept) | Node 1 belief + before/read/done + reaction. |
| Verdant Shrine | Ilyra, the Shrine Warden | The Convergence never finished a temple; someone kept building after the Silence. | "The old stones are sacred." They are new work. | `lore_jungle_shrine_foundation` (kept) | Node 1 belief + before/read/done + reaction. |
| Drowned Causeway | Bram, the Fen Surveyor | The fen cutters chose to leave the middle span broken; not every loss was an accident. | "The flood took it." | `lore_drowned_causeway_crossing` (kept) | Node 1 belief + before/read/done + reaction. |
| Sundered Strait | Tobin, the Tide Keeper | The route outlived the people who ran it; the schedule still holds. | "The boats stopped coming." The schedule is still posted. | `lore_sundered_strait_tide_beacon` (kept) | Node 1 belief + before/read/done. |
| Gull Island | Rill, the Cairn Surveyor | The survey was an act of care for boats that had not yet arrived; the Concord remembers who kept its marks. | "Nobody owns the island." | `lore_gull_island_survey_cairn` (kept) | Node 1 belief + before/read/done + reaction. |
| High Tarn (Home Ring) | Eir, the Tarn Warden; Runa (Saddle); Halli (Pass); Skar (High Shoulder); Anya, the Stela Warden (Frostpine Stela, taiga shoulder of the Home Ring) | The water was counted before anyone asked who it belonged to; the cairns mark a debt of water. | "The cairns mark the road." They mark a debt of water. | `lore_high_tarn_spill_weir`, `lore_home_ring_saddle_stone`, `lore_home_ring_pass_cairn`, `lore_home_ring_high_shoulder_waymark`, `lore_taiga_stela_rune` (all kept) | Eir and Anya node 1 belief + before/read/done + reactions; three new Home Ring seats written with the road belief and water-debt correction. |
| Pale Cairn | Dain, the Cairn Wayman | The road is kept by everyone who walks it and by no one who owns it. | "The Horde keeps the road." Every traveller does. | `lore_tundra_cairn_traveller` (kept) | Node 1 belief + before/read/done + reaction. |
| Gloamwood Meadow | Hesper, the Meadow Warden | The Bloom is a garden-tender with no gardener; it is still working. | "The forest is sick." It is unmanaged. | `lore_gloamwood_meadow_stile` (kept) | Node 1 belief + before/read/done + reaction. |
| Deep Root | Imel (hearth), Vasha (arch), Neru (cistern), Sova (lake) | The network grew into the ground before it ever ran; the roots are older than the conduits. The Deep Root is the thing the Bloom kept. | "The Deep Root is the Bloom." It is the thing the Bloom kept. | `lore_root_camp_hearth_note`, `lore_deep_root_root_arch`, `lore_deep_root_cistern_rim`, `lore_deep_root_lake_bank` (all kept) | Four new seats written with the "Deep Root is the Bloom" belief and the roots-before-conduits correction. |

### Readable choice for the seven new hook quests

No seat needed a different readable to fit the spine. Each kept the readable
it already targeted:

- Home Ring -- Saddle: `lore_home_ring_saddle_stone`
- Home Ring -- Pass: `lore_home_ring_pass_cairn`
- Home Ring -- High Shoulder: `lore_home_ring_high_shoulder_waymark`
- Deep Root -- Hearth: `lore_root_camp_hearth_note` (hub readable in the seat zone; allowed by section F for the Root Camp hearth)
- Deep Root -- Arch: `lore_deep_root_root_arch`
- Deep Root -- Cistern: `lore_deep_root_cistern_rim`
- Deep Root -- Lake: `lore_deep_root_lake_bank`

Why: the three Home Ring anchor plaques fill the "cairns mark the road"
half-truth and do not contradict the water-count fact; the Deep Root root arch
plaque already states the first root broke the shell before the camp, and the
hearth, cistern and lake plaques carry no claim that contradicts roots-before-
conduits. The quest state lines carry the correction to the regional fact.

## 3. Section G gate and runtime receipts

- `game/tests/test_landmark_catalog.gd` section G2 now covers 20 seats (13
  round 23-24 seats + the 7 new ones). Each spec names its landmark, seat
  zone, quest and readable; the gate requires the readable to belong to the
  landmark (or be the hub readable in the landmark's own zone), the quest to
  target it, the speaker to sit in the zone roster with role/faction labels,
  the four-node tree, and distinct state lines with accept/complete choices
  landing on the hand-off node.
- `game/tests/test_dialogue_quest_states.gd` drives all 20 seats through the
  real `DialogService` / `QuestService` (before, accept, read, complete, later
  visit), seeding earlier chain links as turned in so chained seats are tested
  where a player reaches them.
- `game/tests/test_npc_anim_roots.gd` NPC registry count 56 -> 63.
- `game/tests/test_world_place_stories.gd` main-world placed offering NPCs
  55 -> 58.

## 4. Bulwark Anchor Plate source

Chosen id: **`arm_bulwark_pauldrons`** (display name "Bulwark Anchor Plate").

- Source: `game/data/npc_offerings/vendor_quartermaster_akkan.tres`
  ("Highlands Horde Stores"), NPC `npc_highlands_quartermaster` (Dagr, the
  Highlands Quartermaster).
- New shelf row: `{"item_id": "arm_bulwark_pauldrons", "qty": 1, "min_rank": 2}`
  inserted after the shield row. `min_rank` 2 is Gate-Warden (reputation 250
  with `faction_akkan`).
- Receipt: section I in `game/tests/test_gear_obtainable.gd` checks the row
  on the shelf, then has a Gate-Warden level-10 hero buy the plate through
  `VendorService.buy_item(pid, "vendor_quartermaster_akkan",
  "npc_highlands_quartermaster", "arm_bulwark_pauldrons", 1)`, checks the item
  is in the bag, and checks gold is charged.

Receipt lines from `test_gear_obtainable`:

```
PASS  the Bulwark Anchor Plate is named on the Highlands Horde Stores shelf at Gate-Warden -- row=true rank=2
PASS  a Gate-Warden level-10 hero buys the Bulwark Anchor Plate from Dagr -- Purchased Bulwark Anchor Plate
PASS  the purchased Bulwark Anchor Plate is in the bag -- count=1
PASS  the pauldron purchase charged gold -- 5000 -> 4240
```

## 5. Checks

Focused Godot tests: 19 files, 1479 checks passed, 0 failed:

| Test | Result |
| --- | --- |
| `test_world_quests` | 568 passed |
| `test_gear_obtainable` | 23 passed |
| `test_dialogue_quest_states` | 301 passed |
| `test_content_reachability` | 51 passed |
| `test_world_factions` | 71 passed |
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
| `test_npc_anim_roots` | 24 passed |
| `test_underworld_seat` | 25 passed |
| `test_dialogue_weather_variants` | 53 passed |
| `test_autoload_audit` | 13 passed |

Data gates:

- `npm run sync:data`: PASS; web mirror refreshed (`src/data/godot_data.json`).
- `npm run gen:relations --write` with `TRESRIDGE`: PASS; no declaration
  change (62 families, 154 edges + 5 path + 2 deep, 100 leaves).
- `npm run check:data`: PASS (mirror current; leaf manifest 100/100).
- `npm run check:docs-graph`: PASS.
- `npm run test:codex-graph`: 18/18 PASS; totals updated to 62 families,
  1812 records, 8496 edges, 100 orphans/leaves; family-count hash updated to
  `e307dce9bd46b03b12777d3238504ac2a2a04117f63abd05b05e52bee11a79b8`.
- `npm run verify:codex`: 19/19 PASS.
- `python3 scripts/gen_icons.py --check`: PASS (868 referenced, 0 mints,
  868 kept, residue 0).
- `sh scripts/tasks_gate.sh`, `python3 scripts/tasks_log.py index --all`:
  PASS.
- `python3 scripts/task_ids.py check --legacy`: checked.
- Task Keys CI: the first pull_request run on `7f5357e9` failed the store step
  because the older base (`43875f09`) let this lane claim 189, while current
  `cairn` (`e4cb5ffb`) already holds `T189-SYN-HANKS`. The lane merged
  `e4cb5ffb`, re-keyed to `T190-DATA-99PKF` (next serial after 189), and the
  store gate passes on the merged tree.

## 6. Notes and limits

- New content: 7 NPC records, 7 dialogue trees, 7 zone-roster entries, one
  roster-spawn loop in `GlobeUnderworld._build_camp_keeper`, one vendor shelf
  row. No schema field or relation declaration changed.
- The six round 23 seat trees were reshaped to the state-aware four-node
  shape this round so the spine belief-to-fact flip holds under `DialogService`
  at every seat in the 12 regions.
- No rendered frames were captured this round; none were requested.
