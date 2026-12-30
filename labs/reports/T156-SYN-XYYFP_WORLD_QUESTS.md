# T156-SYN-XYYFP -- World lane round 22: the first real quest chains

Task key: `T156-SYN-XYYFP`. Branch cut from the `cairn` merge commit of PR
#468 (`477e3ec68415a093b5f5fbef44b70a3e815214`). Three data-driven quest
chains, one per early hub: Haven, Meadowhaven and Gloamwood Meadow.

## 1. Quest machinery found (nothing rebuilt)

The tree already had the full quest stack, and all of it is reused:

- `game/core/schemas/quest_data.gd` (`QuestData`) with objective types,
  rewards, chain links and availability data.
- `game/core/services/quest_service.gd` (`QuestService`) with accept, real
  event bridges (KILL, COLLECT, EXPLORE, TALK, CRAFT, DELIVER, and the rest),
  COMPLETE/REWARDED states, rewards through the live wallet / inventory /
  faction ledger, and `DictStore` persistence under `quest:player:<id>`.
- `game/ui/components/quest_ui.gd` (`QuestUI`): journal with ACTIVE / COMPLETE
  / AVAILABLE tabs, a detail column, action law, and the corner tracker. The
  journal is opened by the existing `J` / MenuManager path.
- `game/core/services/dialog_service.gd`: `GIVE_QUEST` and `COMPLETE_QUEST`
  dialogue actions; `DataService` loads quests, NPCs and dialogue trees;
  `game/data/npc/*.tres` includes carry `quest_ids`.

Small additions were made where the existing data/model could not express the
new chains honestly:

1. **Canonical step record id.** New objectives author both `target` and
   `record_id` with the real catalog id. `QuestService` matches either field
   and the KILL/COLLECT bridges pass the enemy/item record id as an alternate
   key. Existing legacy quests keep their display-name targets unchanged.
2. **Per-step completion reaction.** `QuestData.completion_reaction` is folded
   into the completion toast (`Quest Complete: <name> - <reaction> - Return to
   quest giver!`), its notification data (`reaction`), and a `QuestReaction`
   label in the journal detail when the quest is COMPLETE or REWARDED.
3. **Stacked pickups credit COLLECT quests.** `InventoryComponent.add_item`
   now emits `EventHub.item_picked_up` once per successful add, including a
   stack top-up; before this only a new bag slot emitted, so a real COLLECT
   quest stopped at the first unit when the resource stacked.
4. **Legacy giver fixed.** `quest_main_awakening.tres` had an empty giver id;
   it now names its real placed giver `npc_village_elder`, so every quest
   record has a real giver.
5. **Lint and graph.** `test_data_naming_lint.gd` accepts enemy/item ids as
   well as display names and validates `record_id` against the objective's
   catalog. `scripts/gen-relations.mjs` declares the nested edge
   `quests.objectives.record_id` -> item families, enemies, zones, biomes,
   npc and recipes, giving the Codex graph a quest-step -> target edge.

No new quest service, quest record class or journal UI was added. No new
leaf was required: the manifest stays 104/104.

## 2. Haven chain -- Tamsin, the Hull Keeper

Giver / turn-in: `npc_haven_hull_keeper` ("Tamsin, the Hull Keeper") placed in
`zone_village_center`. Tree: `haven_hull_keeper_talk` (existing nodes 0-3
kept; nodes 4-10 appended). Files:
`game/data/quests/quest_haven_rib_line.tres`,
`quest_haven_rib_timber.tres`, `quest_haven_rib_watch.tres`,
`game/data/dialogues/haven_hull_keeper_talk.tres`,
`game/data/npc/npc_haven_hull_keeper.tres`.

| Step | Quest record | Objective (real target) | Real event | Pay at turn-in | Reaction on completion |
|---|---|---|---|---|---|
| 1 | `quest_haven_rib_line` "A Word at the Forge" | TALK `npc_blacksmith_village` x1 (`blacksmith_village_intro`) | `DialogService.dialogue_ended` after speaking to the Smithy | 25 gold, 40 XP | "The smithy's answer is plain enough. Now the rib seam needs timber." |
| 2 | `quest_haven_rib_timber` "Timber for the Rib Seam" | COLLECT `res_timber` x4 (drops in `loot_meadow_litter`, carried by `field_hopper` / `tusker_sow` in `spawn_starter_plains`) | real `InventoryComponent.add_item` pickup -> `EventHub.item_picked_up` | 35 gold, 65 XP | "That timber will hold. One more thing is chewing at the lower rib." |
| 3 | `quest_haven_rib_watch` "Teeth at the Lower Rib" | KILL `wolf` x3 (in `spawn_starter_plains`) | `EventHub.kill_rewarded` with the real wolf `EnemyData` | 50 gold, 100 XP, `potion_health_small` x1, `faction_human` +25 reputation | "That will keep the teeth off the rib line. Haven owes you a warm window." |

## 3. Meadowhaven chain -- Maren, the Fieldward

Giver / turn-in: `npc_meadowhaven_fieldward` ("Maren, the Fieldward") placed in
`zone_starter_plains`. Tree: `meadowhaven_fieldward_talk` (existing nodes
0-2 kept; nodes 3-9 appended). Files:
`game/data/quests/quest_meadow_walk_edge.tres`,
`quest_meadow_thin_hoppers.tres`, `quest_meadow_moonpetal.tres`,
`game/data/dialogues/meadowhaven_fieldward_talk.tres`,
`game/data/npc/npc_meadowhaven_fieldward.tres`.

| Step | Quest record | Objective (real target) | Real event | Pay at turn-in | Reaction on completion |
|---|---|---|---|---|---|
| 1 | `quest_meadow_walk_edge` "Walk the Treeline" | EXPLORE `zone_forest_meadow` x1 | `ZoneManager.player_entered_zone` | 25 gold, 40 XP | "So the mist is at the treeline. The hoppers will be down in the lane by now." |
| 2 | `quest_meadow_thin_hoppers` "Hoppers in the Lane" | KILL `field_hopper` x4 (in `spawn_starter_plains`) | `EventHub.kill_rewarded` with the real field hopper `EnemyData` | 35 gold, 65 XP | "The lane will hold for a day. The watch still needs a poultice for its walk." |
| 3 | `quest_meadow_moonpetal` "Petals for the Watch" | COLLECT `res_moonpetal` x2 (drops in `loot_meadow_litter`, carried by `field_hopper` / `tusker_sow`) | real `InventoryComponent.add_item` pickup -> `EventHub.item_picked_up` | 50 gold, 100 XP, `potion_health_small` x1, `faction_human` +25 reputation | "Fresh petals, by the look of them. The watch will walk easier tonight." |

## 4. Gloamwood Meadow chain -- Edda, the Woodcutter

Giver / turn-in: `npc_gloamwood_woodcutter` ("Edda, the Woodcutter") placed in
`zone_forest_meadow`. Tree: `gloamwood_woodcutter_talk` (existing nodes 0-2
kept; nodes 3-9 appended). Files:
`game/data/quests/quest_gloam_boar_cull.tres`,
`quest_gloam_iron_seam.tres`, `quest_gloam_warn_lane.tres`,
`game/data/dialogues/gloamwood_woodcutter_talk.tres`,
`game/data/npc/npc_gloamwood_woodcutter.tres`.

| Step | Quest record | Objective (real target) | Real event | Pay at turn-in | Reaction on completion |
|---|---|---|---|---|---|
| 1 | `quest_gloam_boar_cull` "Tusks at the Treeline" | KILL `thistle_boar` x2 (in `spawn_forest_meadow`) | `EventHub.kill_rewarded` with the real boar `EnemyData` | 40 gold, 120 XP | "Two fewer snouts in the thistle. The roots are still carrying iron up with them." |
| 2 | `quest_gloam_iron_seam` "What the Roots Bite" | COLLECT `res_iron_ore` x3 (drops in `loot_gloam_litter`, carried by `thistle_boar` / `gloam_whisp_moth` in `spawn_forest_meadow`) | real `InventoryComponent.add_item` pickup -> `EventHub.item_picked_up` | 50 gold, 120 XP | "That is seam iron, sure enough. Maren should hear the treeline is moving." |
| 3 | `quest_gloam_warn_lane` "Word to the Fieldward" | TALK `npc_meadowhaven_fieldward` x1 (`meadowhaven_fieldward_talk`) | `DialogService.dialogue_ended` after speaking to Maren | 60 gold, 140 XP, `potion_health_small` x1 | "Maren has the word now. Keep to the lane when the mist comes down." |

Each tree keeps every existing node index and text. A new root choice leads
to step 1's offer node; accepting goes to that step's reminder node; the
turn-in choice pays through `COMPLETE_QUEST` and opens the next step's offer
node. Steps 2 and 3 are also gated by `required_quests` /
`previous_quest_id` / `next_quest_id`.

## 5. Journal frames

The existing `QuestUI` journal was mounted at 1280x720 through
`game/tests/probe_quest_log_frames.gd` and the real Haven chain was driven
through `QuestService`. Frames are written to the gitignored
`game/captures/agent/round22_frames/` (not committed):

- `round22_quest_log_active.png` -- ACTIVE tab, "Timber for the Rib Seam"
  selected, detail showing `[Side]`, the description, `Objectives: - Collect
  Timber: 2/4` and `Reward: 65 XP, 35 Gold` at the scroll edge. The action row
  sits below the panel's 450 px scroll and is not visible in this frame.
- `round22_quest_log_completed.png` -- COMPLETE tab, the finished three-quest
  Haven chain listed, "Teeth at the Lower Rib" selected, the gold reaction
  line "That will keep the teeth off the rib line. Haven owes you a warm
  window.", and `- Kill Wolf: 3/3` in green.

Both frames were opened and viewed with the image reader. Re-run with:

```
R=/workspace/homes/365a72827d10ba6293947495/tools/world-run.sh
SYN_QUEST_FRAME_DIR=$PWD/game/captures/agent/round22_frames \
  $R xvfb-run -a -s "-screen 0 1280x720x24" \
  env SYN_QUEST_FRAME_DIR=$PWD/game/captures/agent/round22_frames \
  godot --path game --rendering-driver vulkan --resolution 1280x720 \
  --script res://tests/probe_quest_log_frames.gd
```

The probe asserts 20 checks including the ACTIVE/COMPLETE tab state, live
progress text, reaction label and final quest name; it passed 20/0.

## 6. Receipt tests and Codex graph

`game/tests/test_world_quests.gd` (new, in the `[world]` set) passes 125/0. It
uses the real services and proves for every chain:

- every quest record resolves, has a placed giver in its zone, a giver NPC
  include naming it, both `GIVE_QUEST` and `COMPLETE_QUEST` choices on the
  same offer node, a root/previous turn-in path into the offer, a spoken offer
  text, a non-empty reaction line, and real gold/XP/item/faction rewards;
- every objective's `target` and `record_id` match the authored spec and
  resolve against the right catalog: TALK NPC has a dialogue tree, EXPLORE
  zone exists, KILL enemy appears in a real spawn table, COLLECT item appears
  in a real loot table;
- the next step is refused before the previous one is rewarded;
- accepting through the giver's dialogue choice works and survives a reload
  with `record_id` intact;
- multi-count KILL/COLLECT steps take partial progress through real events,
  keep that partial progress across a reload, and reach COMPLETE on the last
  real event (TALK through `DialogService`, EXPLORE through
  `ZoneManager.player_entered_zone`, KILL through `EventHub.kill_rewarded`,
  COLLECT through a real parented `InventoryComponent.add_item`);
- the completion notification carries the reaction line and `reaction` data;
- COMPLETE survives a reload; turn-in through the giver's dialogue pays the
  exact gold/XP/item/faction reward once and emits `quest_rewarded` once; a
  second turn-in is refused with "already paid" and pays nothing; REWARDED
  survives a reload.

`test_data_naming_lint.gd` was extended, not weakened: KILL targets accept a
real enemy id or display name, COLLECT targets accept a real item id or
display name, and `record_id` must resolve to the objective's expected
family. Smoke set 25/0 includes it.

The existing data-graph pins were updated for the new declared edge, not
loosened: `test_data_graph_receipt.gd` now pins 58 families, 131 edges + 3
path edges (134 total), edge hash
`ef24b750f15ac4869fe4769f683b8ad49326ea0330bb4147df84e5bbdf9cf236`, and a
check that `quests.objectives.record_id` resolves to the twelve target
families; `test_data_graph_walker.gd` pins the same 134 edges. Both pass 2/0.

Codex graph and relations:

- `game/data/relations.json` / `game/core/data/relation_families.gd`: 58
  families, 131 edges + 3 path edges, 0 baselines, 104 leaves (unchanged).
- Codex graph: 1516 records (+9 quests), 4408 edges (+295 including new quest
  links and step `record_id` edges), 104 orphans/leaves, 0 dangling, 0
  baselines; family hash
  `036165e02c200b60ab6400a3d4921e64b938aa78331c958afdfc78c026991498`.
- `scripts/test_codex_graph.mjs` pins updated (Village Elder, wolf panel now
  includes `quests:quest_haven_rib_watch`, totals/family hash) and adds a
  round-22 test that every one of the nine quests links its giver NPC with
  `giver_npc_id` + `turn_in_npc_id`, its objective target with
  `objectives.record_id`, and the NPC include back-reference
  `includes.quest_ids`. 16/0.
- Leaf manifest stays 104/104; `check:leaf-manifest` green with no new leaf
  declarations.

## 7. Gates (all passed on this change)

- Godot import: 0 errors.
- Smoke set: 25 passed / 0 failed.
- Focused batch: 16 passed / 0 failed (`test_world_quests`,
  `test_data_naming_lint`, `test_quest_chain`, `test_village_chain`,
  `test_quest_accept_law`, `test_quest_reload`, `test_quest_ui_readout`,
  `test_dialogue_quest_reward`, `test_quest_availability`,
  `test_quest_completability`, `test_giver_id_speech`,
  `test_quest_lore_bridges`, `test_quest_explore_bridge`,
  `test_world_place_stories`, `test_world_copy_receipt`,
  `test_inventory_readout`), plus 5/0 focused extras (`test_daily_quest`,
  `test_inventory_stack_weight`, `test_quest_bridge_coverage`,
  `test_quest_items`, `test_notif_migration_quest`, `test_data_graph_walker`,
  `test_data_graph_receipt`).
- `npm run check:data`: mirror current, leaf manifest 104/104.
- `npm run sync:data`: OK (quests 52).
- `npm run test:codex-graph`: 16 passed / 0 failed.
- `npm run verify:codex`: 18 passed / 0 failed.
- Tresridge lint: 58 families, 1516 records, 4391 edges, 0 violations / 0
  warnings.
- Tresridge graph `--against`: 0 added, 0 removed, 0 changed, 1 not
  inferable.
- `tsc --noEmit`: clean.
- Docs links: OK (413 files); `npm run check:docs-graph`: OK.
- Task IDs check: OK after this report and `labs/TASKS.md` row were added.
- `--lint-sets`: OK (836 names declared, 890 runnable tests, 54 pinned).
- Web export pack: `DONE` (`Web Default`, 36,526,168 bytes).

## 8. What a human should check in a running client

- Start a new character in Haven and talk to Tamsin at the rib line
  (`npc_haven_hull_keeper`): choose "Have you work for a traveller?", accept
  step 1, talk to the Village Smithy, return and turn in, then accept and
  follow steps 2 and 3. The journal (J) should move each quest from ACTIVE to
  COMPLETE to the COMPLETE tab, show the reaction line, and pay gold, XP, the
  small health potion on step 3 and +25 Alliance reputation on step 3.
- Do the same with Maren at Meadowhaven and Edda at the Gloamwood treeline.
  Check the quest log tracker line and the ACTIVE/COMPLETE detail in a live
  window, including the reward row and action row below the scroll.
- Confirm in-world that the placed NPCs are reachable and that their new root
  choices read naturally beside the round-21 dialogue. Only headless service
  events and the standalone 1280x720 journal frames were exercised here; no
  live client walk, dialogue panel click-through, audio or network session
  was run.
