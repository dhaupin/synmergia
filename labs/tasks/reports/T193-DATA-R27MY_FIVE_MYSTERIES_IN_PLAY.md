# T193-DATA-R27MY -- The five open mysteries in play

Round 27 DATA lane. PR #649 into `cairn`.

Base: started from `cairn` at `77bb72ab` (after #643), then merged latest
`cairn` heads through `6700e204` (after #651) into the lane. Branch
`freebuff/story-round27-mysteries`, implementation commit `a5c6c41a`.

This round places clue text for the five open mysteries at named regions,
landmarks and steps. It answers none of the five.

## 1. The five open mysteries

From `labs/prd-story.md` sec 9, named by `labs/story-spine.md`:

1. **What caused the Silence?** No war record; halls left mid-task.
2. **Who made the Convergence?** No maker ruins, no maker bodies. The
   Synthetics are evidence without an author.
3. **What is the Nexus Core?** The network's heart -- a machine, a council,
   a person? The HUD quest says reach it; it does not say what answers.
4. **Why one magenta eye?** The Clockwork Saint's split face and the half-lit
   mandalas imply things wake HALF. Why?
5. **What does the Bloom remember?** It tended the Convergence longer than
   anyone. The Collective thinks it can be spoken with.

## 2. Clue chains

Every row below is reachable in play now: a named region, a named landmark
and a quest, stone, seat line or place description that carries the clue.
"New" marks the four sentences added this round.

### Mystery 1 -- What caused the Silence?

| Region | Landmark | Step that reveals it | Clue in the world | What a careful player can work out |
| --- | --- | --- | --- | --- |
| Haven Shore | `landmark_haven_shore` | `quest_hook_haven_shore`, stone `lore_haven_shore_landing` | The hull did not fall here; it was set down whole as a landing for whoever the old network expected. The First Stone faces the water and the door was left unlocked. | No wreck or war mark at the landing. The old network prepared for arrivals and left the way open. |
| Nexus Central | `landmark_nexus_central` | stone `lore_nexus_central_ledger_stone`, `lore_nexus_central_gate_plaque` | Conduit lines still hum under the paving; the ledger line runs on beneath the stalls; the plaza kept accounts before any law. | The network still runs and keeps its record. It was not smashed or emptied. |
| Verdant Shrine | `landmark_biome_jungle_shrine` | `quest_hook_verdant_shrine`, stones `lore_jungle_shrine_foundation` and `lore_verdant_shrine_unfinished_stone` | The Convergence never finished the temple; the first setting stopped before the roof closed. Someone kept building after the old world went quiet. | Work halted mid-task, not in ruin, and later hands continued it. |
| Drowned Causeway | `landmark_biome_swamp_causeway` | `quest_hook_drowned_causeway`, stone `lore_drowned_causeway_crossing` | The fen cutters chose to leave the middle span broken; not every loss was an accident. | A gap in the record can be chosen, not only suffered. This does not say why the Silence came. |
| Sundered Strait | `landmark_sundered_strait` | `quest_hook_sundered_strait`, stone `lore_sundered_strait_tide_beacon` | The barque route outlived the people who ran it, yet its schedule is still posted and the run keeps its hour. The beacon lamp burns and the teal channel panel still turns. | A routine keeps running with no crew. No stop order reached this place. |
| Gull Island | `landmark_gull_island` | stone `lore_gull_island_waiting_boats_plaque` | The survey was care for boats that had not yet arrived, and the Concord still remembers who kept its marks. | Old work was left open for future arrivals; it did not end in violence. |
| High Tarn / Home Ring | `landmark_high_tarn`, `landmark_home_ring`, `landmark_biome_taiga_stela` | `quest_hook_high_tarn`, stones `lore_high_tarn_spill_weir` and `lore_high_tarn_water_tally_stone` | The weir still measures snowmelt and the count still runs downhill; the older cairn cuts tally water owed before the road. | The counted duty still runs after the old world went quiet. |
| Gloamwood Meadow | `landmark_gloamwood_meadow` | `quest_hook_gloamwood_meadow`, stone `lore_gloamwood_garden_stone` | The Bloom is a garden-tender with no gardener, still working; nothing has told it to stop. | No stop order reached even the garden-tender. |
| Deep Root | `landmark_deep_root` | `quest_listen_to_the_deep`, stones `lore_deep_root_first_root_stone`, `lore_deep_root_root_arch` | The hearth count runs on beneath the arch; the glow tide still breathes; the roots ask the stone whether there is room and the stone answers. | Old duties still count and answer below the surface. |

What a careful player can gather from the whole chain: the old network was
not destroyed in a recorded war and left many duties still running or stopped
mid-task, with no record of an order to stop. Why it went dark stays open.

### Mystery 2 -- Who made the Convergence?

| Region | Landmark | Step that reveals it | Clue in the world | What a careful player can work out |
| --- | --- | --- | --- | --- |
| Emberreach Arch | `landmark_biome_badlands_arch` | `quest_hook_emberreach_arch`, stone `lore_emberreach_arch_boundary` | The arch has no builder; wind cut it. People drew a line on a world they did not build, and the line still holds. | The old survey marks a world no local maker built; no builder is recorded. |
| Haven Shore | `landmark_haven_shore` | stone `lore_haven_shore_first_stone`, `quest_hook_haven_shore` | The First Stone's tablet names no owner, only the duty to mend what the old machine left broken. | The first readable names a keeper's duty, not a founder or maker. |
| Nexus Central | `landmark_nexus_central` | stones `lore_nexus_central_gate_plaque`, `lore_nexus_central_ledger_stone` | The city keeps accounts, not a throne; the ledger came before any law; the stone names no ruler. | The founding record is an account, not an author or a crown. |
| Golden Veldt | `landmark_biome_savanna_totem` | stone `lore_veldt_no_border_stone` | The Convergence drew no border here and set no flag over the totem; no clan was asked to own the rings. | No founding claim or flag names a maker or owner. |
| Verdant Shrine | `landmark_biome_jungle_shrine` | stones `lore_jungle_shrine_foundation`, `lore_verdant_shrine_unfinished_stone` | No single hand is credited with raising the shrine; the Convergence never finished it; each generation added Stones. | There is no named builder, only later keepers. |
| Gull Island | `landmark_gull_island` | stone `lore_gull_island_waiting_boats_plaque` | The survey was never a claim on the rock; nobody owns the island; the Concord remembers who kept its marks. | Records remember keepers, not owners or makers. |
| Pale Cairn | `landmark_biome_tundra_cairn` | stone `lore_tundra_cairn_open_waymark_stone` | The road is kept by everyone who walks it and owned by no one; the Horde holds the stones in trust, not by right. | No single owner or founder is named; keeping is shared. |
| Deep Root | `landmark_deep_root` | stones `lore_deep_root_root_arch`, `lore_deep_root_first_root_stone` | The old wardens carved no owner's mark on the rootstone; the first root broke the shell before the camp had a name. | The oldest site carries no owner's mark and no maker's name. |

What a careful player can gather: every old place records keepers, accounts
and duties, but no maker's name, body, ruin or founding claim. Who made the
Convergence stays open.

### Mystery 3 -- What is the Nexus Core?

| Region | Landmark | Step that reveals it | Clue in the world | What a careful player can work out |
| --- | --- | --- | --- | --- |
| Nexus Central | `landmark_nexus_central` | `quest_hook_nexus_central`, stones `lore_nexus_central_gate_plaque` (new) and `lore_nexus_central_ledger_stone` | The gate plaque calls the heart of the network the Nexus Core, but sets no name or image beside it; past the threshold the city keeps accounts, not a throne. The ledger stone says the plaza was built to write bargains down, not rule, and names no ruler. | The only seat named at the heart is the ledger/account. No entry says that a person, a council or a machine sits there. |
| Novo Concord | `landmark_novo_concord` | `quest_hook_novo_concord`, stones `lore_novo_concord_strand_ledger`, `lore_nexus_central_pillar` | The waterfront plaque repeats the ledger's first line: a record of stone outlasts a promise spoken over ale. The pillar asks the Herald what was recorded before you. | The network's authority habit is recording bargains, not crowning a ruler. |
| High Tarn / Home Ring | `landmark_high_tarn`, `landmark_home_ring` | stone `lore_high_tarn_water_tally_stone`, `lore_home_ring_saddle_stone` | The oldest tally counts snowmelt running down to the plains before anyone asked who the water belonged to; the oldest ring cuts are the same water debt, older than the road. | Counting came before ownership or law, the same habit as the Nexus ledger. |
| Gull Island | `landmark_gull_island` | stone `lore_gull_island_waiting_boats_plaque` | The survey keeps its marks as care for boats not yet arrived and makes no claim on the rock. | Keeping a record is care, not rule. |

What a careful player can gather: the Nexus Core is what the old records
call the network's heart, but those records describe an accounting seat,
not a named ruler, council or person. What answers there is not recorded.
The mystery stays open.

### Mystery 4 -- Why one magenta eye?

| Region | Landmark | Step that reveals it | Clue in the world | What a careful player can work out |
| --- | --- | --- | --- | --- |
| Gloamwood Meadow / Gloamwood Depths | `landmark_gloamwood_meadow` | `quest_hook_gloamwood_meadow`, stone `lore_gloamwood_meadow_stile` (new) | Edda's chalk mark on the boundary stone records a half-lit sentinel that walked out of the Depths with one eye burning magenta and the other socket hollow, still walking its old round. The Bloom had reached only half of it. | The Bloom's touch can be partial: one part wakes in the wrong color while another stays dark and keeps an old duty. Why only half is not said. |
| Gloamwood Meadow / Gloamwood Depths | `landmark_gloamwood_meadow` | `quest_study_the_bloom`, `quest_the_silent_stoop`, `quest_cull_the_warden` | The Bloom asks spiders to carry spores "in the only way it knows." A Shrike-Owl with a cracked clock-face core still keeps time: "That is all it was ever told to do." The Bloomwrought Warden still walks its patrol, never called off. | The Bloom takes things over and leaves old duties walking; waking wrongly is not the same as malice. The reason for one lit eye and one hollow socket stays open. |

What a careful player can gather: things taken by the Bloom can wake by
halves, one eye in the wrong color and the rest hollow or still on an old
round. The mystery asks why; no line answers it.

### Mystery 5 -- What does the Bloom remember?

| Region | Landmark | Step that reveals it | Clue in the world | What a careful player can work out |
| --- | --- | --- | --- | --- |
| Gloamwood Meadow | `landmark_gloamwood_meadow` | `quest_hook_gloamwood_meadow`, stone `lore_gloamwood_garden_stone` (new) | The oldest cut on the garden stone runs down toward the first root in the Deep Root. Hesper says the Bloom returns to it after warm rain, keeping a habit older than the halls. What it keeps from that garden, no keeper can say. | The Bloom carries a practice from a garden older than the Convergence. What it remembers from it is not said. |
| Deep Root | `landmark_deep_root` | `quest_listen_to_the_deep`, stones `lore_deep_root_first_root_stone`, `lore_deep_root_root_arch` (new) | The roots went into the ground before the old network ever ran, older than the conduits. The Deep Root is not the Bloom; it is the thing the Bloom kept. The roots ask the stone whether there is room and the stone answers honestly. The Synthetic Collective still sends down asking what the Bloom remembers; the keepers write the question into the arch's count and set no answer beside it. | The Bloom kept the first root before the network ran, it asks and answers, and the Collective tries to speak with it. What it remembers stays unanswered. |
| Deep Root | `landmark_deep_root` | seat line `deep_warden_greeting` | The Deep Warden says the Bloom learns faces slowly, and warns the traveller not to answer a voice that uses their own name. | The Bloom can learn and carry a voice; this shows memory in action, not what it holds. |

What a careful player can gather: the Bloom is older than the Convergence
and kept the first root; it learns, asks and answers; the Collective thinks
it can be spoken with. What it actually remembers is left open.

## 3. Added clue text

Four existing landmark readables gained one or two sentences. No new lore
source, record, edge, reward or objective was added.

- `game/data/lore_sources/lore_nexus_central_gate_plaque.tres`
  (`landmark_nexus_central`, read by `quest_hook_nexus_central`): added
  "The old cut names the heart of the network the Nexus Core, but sets no
  name or image beside it; past this threshold the city keeps accounts, not
  a throne."
- `game/data/lore_sources/lore_gloamwood_meadow_stile.tres`
  (`landmark_gloamwood_meadow`, read by `quest_hook_gloamwood_meadow`):
  added "Edda's chalk mark on the back records a half-lit sentinel that
  walked out of the Depths with one eye burning magenta and the other socket
  hollow, still walking its old round. The Bloom had reached only half of
  it."
- `game/data/lore_sources/lore_gloamwood_garden_stone.tres`
  (`landmark_gloamwood_meadow`, landmark readable): added "The oldest cut on
  its back runs down toward the first root in the Deep Root, and Hesper says
  the Bloom returns to it after warm rain, keeping a habit older than the
  halls. What it keeps from that garden, no keeper can say."
- `game/data/lore_sources/lore_deep_root_root_arch.tres`
  (`landmark_deep_root`, read by `quest_listen_to_the_deep`): added "The
  Synthetic Collective still sends down asking what the Bloom remembers; the
  keepers write the question into the arch's count and set no answer beside
  it."

Writer-rule check: no line answers or hints at an answer to the five
mysteries; no faction says a wrong fact twice; existing regional facts are
not repeated; every added sentence gives one clue (Core name with no image,
half-lit sentinel, older garden habit with no answer, Collective's open
question). The Bloom stays a patient and the waking verbs are kept. Each
edited source stays in the 3-8 sentence ASCII law.

## 4. Region and landmark coverage

All 12 story-spine regions now carry at least one reachable mystery clue at
their named landmark:

| Region | Named landmark(s) | Mysteries with a clue |
| --- | --- | --- |
| Haven Shore | `landmark_haven_shore` | 1, 2 |
| Nexus Central | `landmark_nexus_central` | 1, 2, 3 |
| Emberreach Arch | `landmark_biome_badlands_arch` | 2 |
| Golden Veldt | `landmark_biome_savanna_totem` | 2, 3 |
| Verdant Shrine | `landmark_biome_jungle_shrine` | 1, 2 |
| Drowned Causeway | `landmark_biome_swamp_causeway` | 1 |
| Sundered Strait | `landmark_sundered_strait` | 1 |
| Gull Island | `landmark_gull_island` | 1, 2, 3 |
| High Tarn / Home Ring | `landmark_high_tarn`, `landmark_home_ring`, `landmark_biome_taiga_stela` | 1, 3 |
| Pale Cairn | `landmark_biome_tundra_cairn` | 2 |
| Gloamwood Meadow | `landmark_gloamwood_meadow` | 1, 4, 5 |
| Deep Root | `landmark_deep_root` | 1, 2, 5 |

The thin mysteries were Mystery 3 (no readable named the Nexus Core), Mystery
4 (no landmark readable carried the magenta eye / half-lit clue) and Mystery
5 (no landmark readable carried the Collective's question or the older garden
habit). Those are the four added clues above.

## 5. Changed files

- `game/data/lore_sources/lore_nexus_central_gate_plaque.tres`
- `game/data/lore_sources/lore_gloamwood_meadow_stile.tres`
- `game/data/lore_sources/lore_gloamwood_garden_stone.tres`
- `game/data/lore_sources/lore_deep_root_root_arch.tres`
- `src/data/godot_data.json` (mirror refreshed)
- `labs/tasks/reports/T193-DATA-R27MY_FIVE_MYSTERIES_IN_PLAY.md`
- `labs/tasks/log/2027-01-02/T193-DATA-R27MY.md`
- `labs/tasks/DATA.md` (board row)
- generated task indexes: `labs/tasks/README.md`, `labs/tasks/log/2027-01-02.md`

Counts and pins: lore sources stay 42 (14 hub / 28 landmark); codex stays 62
families, 1822 records, 8524 edges, 100 orphans/leaves, family-count hash
`83bb71c7690f33421a102fabeed1d72628e6d812be324f22a688c1ab7a915616`.
No relation, leaf-manifest or icon change.

## 6. Checks

- `npm run sync:data` and `npm run check:data` -- PASS.
- `npm run test:codex-graph` -- 18/18 PASS.
- `npm run verify:codex` -- 19/19 PASS.
- `npm run check:docs-graph` -- PASS.
- `python3 scripts/gen_icons.py --check` -- PASS (868 referenced, 0 mints).
- Focused Godot tests (10 files) -- PASS:
  `test_world_boards_and_lore`, `test_landmark_catalog`,
  `test_dialogue_quest_states`, `test_world_lore_receipt`,
  `test_content_reachability`, `test_data_naming_lint`,
  `test_world_copy_receipt`, `test_world_quests`,
  `test_world_place_stories`, `test_world_factions`.
- `sh scripts/tasks_gate.sh` and `python3 scripts/tasks_log.py index --all` --
  PASS.
