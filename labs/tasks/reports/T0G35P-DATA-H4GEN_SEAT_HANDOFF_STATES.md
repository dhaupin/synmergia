# T0G35P-DATA-H4GEN -- Seven remaining mainland seat NPCs and state-aware hand-off lines

Round 24 DATA lane. PR #612 into `cairn`.

## 1. Seat, NPC and hand-off table

Each NPC stands in its seat zone through the existing zone roster and
`spawn_offset` placement law. Each talks through the existing `DialogueData`
shape: node 0 greeting, node 1 why the place matters (with `place_id`), node 2
one askable branch, node 3 the hand-off line. Each offers its local readable
quest as giver and turn-in.

| Seat (region) | NPC name | Role / faction label | Dialogue id | Quest id | Hand-off line back to the quest (before) |
| --- | --- | --- | --- | --- | --- |
| Gull Island (island) | Rill, the Cairn Surveyor | Cairn Surveyor / `faction_human` | `gull_cairn_surveyor_talk` | `quest_hook_gull_island` | "Climb the plateau and read the survey cairn plaque on Gull Island, then come back and tell me the survey line still faces the strait." |
| The High Tarn (Home Ring / highlands) | Eir, the Tarn Warden | Tarn Warden / `faction_akkan` | `high_tarn_warden_talk` | `quest_hook_high_tarn` | "Climb the stair to the High Tarn and read the spill weir plaque, then come back and tell me the weir still holds." |
| The Frostpine Stela (taiga) | Anya, the Stela Warden | Stela Warden / `faction_human` | `taiga_stela_warden_talk` | `quest_hook_taiga_stela` | "Read the rune plaque at the Frostpine Stela, then come back and tell me the old marks still face the boundary road." |
| The Pale Cairn (tundra) | Dain, the Cairn Wayman | Cairn Wayman / `faction_neutral` | `pale_cairn_wayman_talk` | `quest_hook_pale_cairn` | "Read the traveller's plaque at the Pale Cairn, then come back and tell me the waymark stands clear above the treeline." |
| Gloamwood Meadow (forest) | Hesper, the Meadow Warden | Meadow Warden / `faction_human` | `gloamwood_meadow_warden_talk` | `quest_hook_gloamwood_meadow` | "Read the boundary stone at Gloamwood Meadow, then come back and tell me where the axe line still holds." |
| Novo Concord (capital strand) | Cael, the Strand Clerk | Strand Clerk / `faction_neutral` | `novo_concord_strand_clerk_talk` | `quest_hook_novo_concord` | "Read the Concord waterfront plaque at Novo Concord, then come back and tell me the ledger line still holds." |
| The Sundered Strait (strait) | Tobin, the Tide Keeper | Tide Keeper / `faction_human` | `sundered_tide_keeper_talk` | `quest_hook_sundered_strait` | "Read the tide beacon chart at the Sundered Strait, then come back and tell me the channel still shows clean." |

The four existing hooks (Gull Island, High Tarn, Novo Concord, Sundered Strait)
moved giver and turn-in to the new speaker; the old NPC records and trees drop
the moved offer. The three taiga, tundra and Gloamwood seats gained new local
hooks (`quest_hook_taiga_stela`, `quest_hook_pale_cairn`,
`quest_hook_gloamwood_meadow`) aimed at their own readable, so existing
cross-seat chains and their residents stay intact. Faction labels reuse the
existing factions (`faction_human`, `faction_neutral`, `faction_akkan`); no new
faction was created.

## 2. State-aware hand-off lines

One field was added to a dialogue node, not a new system:

```
quest_states: {quest_id, before, read, done}
```

`DialogService._node_to_dict` calls `_quest_state_text` after the weather
variant and before the rank reaction. It reads
`QuestService.get_quest_progress(player_id, quest_id)`:

- no record, AVAILABLE/LOCKED or IN_PROGRESS -> `before`
- COMPLETE (stone read, turn-in pending) -> `read`
- REWARDED (turned in) -> `done`
- missing or empty variant -> the node's own `text`

The hand-off node's base `text` is its `before` line. Greetings carry a
persistent "What do you need of me?" branch to the hand-off node, and the
accept and complete choices also land there, so all three lines are reachable
in play.

Three states of Eir, the Tarn Warden (`high_tarn_warden_talk`, node 3,
`quest_hook_high_tarn`):

- **Before** (no record / IN_PROGRESS): "Climb the stair to the High Tarn and read the spill weir plaque, then come back and tell me the weir still holds."
- **Read** (COMPLETE): "You have read the spill weir plaque at the High Tarn. Tell me what the water left on the stone, and I will mark the stair."
- **Done** (REWARDED): "The weir plaque is read and the stair keeps its count. The melt can run low now, and you have done your climb."

## 3. Drift gate

`test_landmark_catalog.gd` section G keeps the round 23 general law (every
readable landmark with a quest has a speaker naming it and handing off a seat
quest) and gains the round 24 seat gate (G2). For each of the seven new seats
it requires:

- a landmark, seat zone and quest that resolve; the quest's giver and turn-in
  are one speaker in that seat zone, listed in the zone `npcs` roster, with a
  named display name, `role_title`, and a resolving `faction_id`;
- the quest is offered by the speaker and has an EXPLORE objective whose
  `target` or `record_id` is one of that landmark's readable ids;
- the speaker's dialogue tree is the four-node seat shape, node 1 names the
  seat zone in `place_id`, and node 0 has accept and complete choices that
  both land on hand-off node 3;
- node 3 carries `quest_states` for that quest with non-empty, pairwise
  distinct `before`, `read` and `done` lines, and its base `text` is `before`.

`test_dialogue_quest_states.gd` is the runtime receipt: it drives all seven
speakers through the real `DialogService` and `QuestService` (no record and
IN_PROGRESS -> before; after the readable's EXPLORE credit -> COMPLETE and
read; after turn-in -> REWARDED and done; a later visit still speaks done),
106 checks PASS.

The Codex graph declares `dialogues.nodes.quest_states.quest_id -> quests` as
a second deep edge, alongside `nodes.choices.action_data.quest_id`.

## 4. Checks

- Focused Godot tests PASS (16): `test_dialogue_quest_states`,
  `test_landmark_catalog`, `test_data_naming_lint`,
  `test_content_reachability`, `test_world_place_stories`,
  `test_world_quests`, `test_world_boards_and_lore`,
  `test_dialogue_weather_variants`, `test_world_factions`,
  `test_quest_completability`, `test_world_quest_finding`,
  `test_data_graph_receipt`, `test_data_graph_walker`,
  `test_npc_anim_roots` (NPC registry 49 -> 56), `test_world_copy_receipt`,
  `test_autoload_audit` (closure measured 131,208 after merging cairn;
  ceiling re-pinned at 131,215 from 131,173, the DialogService resolver and
  DialogueData docs add 35 lines over round 23's 131,163 and the merged cairn
  heads add 10).
- `npm run test:codex-graph`: 18/18 PASS. Totals updated: 62 families, 1795
  records after merging cairn's two new gear models (1795 before those merges),
  8183 edges, 100 orphans/leaves; family-count hash updated.
- `npm run verify:codex`: 19/19 PASS.
- `npm run check:data`: PASS (mirror current; leaf manifest 100/100).
- `npm run check:docs-graph`: PASS.
- `python3 scripts/gen_icons.py --check`: PASS.
- `sh scripts/tasks_gate.sh`, `python3 scripts/tasks_log.py index --all`: PASS.

## 5. Notes and limits

- The offering sweep places 55 main-world offering NPC records (48 -> 55) at
  their seats (`test_world_place_stories`).
- No rendered frames were captured this round; none were requested.
- The last four seats (Home Ring x3 and Deep Root x4) remain for the next
  round and are not in the round 24 seat map.
