# T0G30N-DATA-1FR26 -- Quest hooks for every readable landmark, and the Home Ring and underworld seat walks

Round 22 DATA lane. PR #592 into `cairn`.

## 1. Quest hooks per readable landmark

Each of the 15 landmarks with a readable is now sent to by at least one
`EXPLORE` quest. The existing quest shape and local reward rows are used
(`QuestData` with one `EXPLORE` objective, scalar `gold_reward` / `xp_reward`,
and the matching `rewards` row). No new quest format was added.

New hooks were added for the ten landmarks that had no `EXPLORE` quest leading
to them: Emberreach Arch, Verdant Shrine, Golden Veldt Totem, Drowned Causeway,
Gull Island, Haven Shore, High Tarn, Nexus Central, Novo Concord and Sundered
Strait. The other five landmarks keep their existing `EXPLORE` quests (Taiga
Stela, Pale Cairn, Gloamwood Meadow) or gain the seat-walk steps below (Home
Ring, Deep Root).

`EXPLORE` objectives now accept a readable lore-source id as the target as
well as a zone id. The quest map pins resolve that readable to its own zone,
and `QuestService._target_display` shows the readable's display name.

## 2. Seat-walk chains

Two linked chains now visit real seats with a readable firing on arrival:

- **Home Ring (3 steps):** `quest_home_ring_saddle_walk` ->
  `quest_home_ring_pass_walk` -> `quest_home_ring_high_shoulder_walk`, giver
  Bran, the Gateward.
- **Underworld (4 steps):** `quest_deep_root_hearth_walk` ->
  `quest_deep_root_arch_walk` -> `quest_deep_root_cistern_walk` ->
  `quest_deep_root_lake_walk`, giver Deep Warden.

Two new Deep Root landmark readables stand at the cistern rim and the
Underglow Lake bank (`lore_deep_root_cistern_rim`,
`lore_deep_root_lake_bank`), placed through the world anchor's tangent frame.
Lore sources are now 33 total: 14 hub + 19 landmark.

Arrival detection was added to `GlobeWorld` and `GlobeUnderworld`: when a
player stands within 12 m of a readable whose `record_id` is the target of an
active `EXPLORE` objective, the objective credits (throttled to 0.25 s). The
Home Ring seats are placed by `GlobeWorld._spawn_landmark_lore_prop`; the
underworld seats are placed by `GlobeUnderworld._spawn_camp_landmark_lore`.

## 3. Landmark, quest and destination table

| Landmark / seat | Quest id | Where the player is told to go |
| --- | --- | --- |
| Emberreach Arch | `quest_hook_emberreach_arch` | Read the boundary stone at the Emberreach Arch |
| Verdant Shrine | `quest_hook_verdant_shrine` | Read the foundation plaque at the Verdant Shrine |
| Golden Veldt Totem | `quest_hook_veldt_totem` | Read the painted plaque at the Golden Veldt Totem |
| Drowned Causeway | `quest_hook_drowned_causeway` | Read the fen marker at the Drowned Causeway |
| Taiga Stela | `quest_cairn_boundary_walk` | Walk the old boundary path to the Frostpine Stela |
| Pale Cairn (Tundra) | `quest_stela_boundary_walk` | Climb the boundary road to the Pale Cairn |
| Gloamwood Meadow | `quest_meadow_walk_edge` | Walk the Gloamwood Meadow treeline |
| Gull Island | `quest_hook_gull_island` | Read the survey cairn plaque on Gull Island |
| Haven Shore | `quest_hook_haven_shore` | Read the First Stone of Haven on the shore |
| High Tarn | `quest_hook_high_tarn` | Read the spill weir plaque at the High Tarn |
| Home Ring -- Saddle | `quest_home_ring_saddle_walk` | Read the Saddle Stone at the Home Ring saddle |
| Home Ring -- Pass | `quest_home_ring_pass_walk` | Read the Pass Cairn at the Home Ring pass |
| Home Ring -- High Shoulder | `quest_home_ring_high_shoulder_walk` | Read the High Shoulder Waymark on the Home Ring |
| Nexus Central | `quest_hook_nexus_central` | Read the gate plaque at Nexus Central |
| Novo Concord | `quest_hook_novo_concord` | Read the Concord waterfront plaque at Novo Concord |
| Sundered Strait | `quest_hook_sundered_strait` | Read the tide beacon chart at the Sundered Strait |
| Deep Root -- Root Camp hearth | `quest_deep_root_hearth_walk` | Read the traveller note by the Root Camp hearth |
| Deep Root -- Root Arch | `quest_deep_root_arch_walk` | Read the plaque at the Root Arch of the Deep Root |
| Deep Root -- Glow Cistern | `quest_deep_root_cistern_walk` | Read the rim marker at the Glow Cistern |
| Deep Root -- Underglow Lake | `quest_deep_root_lake_walk` | Read the bank plaque at the Underglow Lake |

## 4. Drift gate

`test_landmark_catalog.gd` section F fails if:

- a landmark with any readable has no `EXPLORE` quest whose target is that
  readable's id or its zone;
- the Home Ring or underworld chain does not have 3-4 linked steps;
- a chain step is not at a real readable seat (or, for the Root Camp hearth,
  a hub readable in the landmark's own zone);
- chain `previous_quest_id` / `next_quest_id` links do not match the order.

`test_data_naming_lint.gd` now accepts a readable id as an `EXPLORE` target or
`record_id`, and the relations graph declares `quests.objectives.record_id` ->
`lore_sources`.

## 5. Checks

- Focused Godot set (10 tests): PASS -- `test_landmark_catalog`,
  `test_world_quest_finding`, `test_data_naming_lint`,
  `test_data_graph_receipt`, `test_data_graph_walker`,
  `test_content_reachability`, `test_world_quests`,
  `test_quest_completability`, `test_world_boards_and_lore`,
  `test_quest_lore_bridges`. Earlier run also passed `test_autoload_audit`.
- `npm run test:codex-graph`: 18/18 PASS (totals updated: 62 families, 1765
  records, 7611 edges, 100 orphans/leaves; family-count hash updated).
- `npm run verify:codex`: 19/19 PASS.
- `npm run check:data`: PASS (mirror current; leaf manifest 100/100).
- `npm run check:docs-graph`: PASS.
- `python3 scripts/gen_icons.py --check`: PASS (868 referenced, 0 residue).
- `sh scripts/tasks_gate.sh`, `python3 scripts/tasks_log.py index --all` and
  `python3 scripts/task_ids.py check --legacy` checked.

## 6. Round 20 frames

The round 20 captures stay in the gitignored
`game/captures/agent/landmark_r20/` folder: `round20_high_tarn.png`,
`round20_home_ring_saddle.png`, `round20_home_ring_pass.png`,
`round20_home_ring_high_shoulder.png`, `round20_deep_root_arch.png`. They are
ignored by `.gitignore:69 game/captures/`. The merged PR #568 cannot receive
new uploaded files through the available tooling, so the frames stay where the
probe script put them and are linked from the round 20 report:
`labs/tasks/reports/T0G2S8-DATA-HDPCX_LANDMARK_SEATS_AND_RECEIPT.md`.
