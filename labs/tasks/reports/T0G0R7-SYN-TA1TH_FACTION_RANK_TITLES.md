# T0G0R7-SYN-TA1TH -- DATA round 16: faction rank titles on standing

Task key: `T0G0R7-SYN-TA1TH`. Branch `freebuff/data-r16` off `cairn`.
PR into `cairn`: **#532**.

## What the check found first

All four factions could already move a player's standing and show it in the
world before this round; no faction needed a new standing path.

- **Human Alliance (`faction_human`):** Haven Quartermaster
  (`npc_haven_quartermaster`, `human_quartermaster_talk.tres`) accepts
  `rep_haven_iron_offering` (2x `res_iron_ore` daily, +15 Human / -7 Akkan) and
  `rep_human_ancient_coin_deed` (1x `item_ancient_coin` once, +40 Human / -20
  Akkan), and 15 quests carry `faction_reward = "faction_human"`. The dialogue
  has rank-keyed friendly and cold lines and the Factions pane shows standing.
- **Akkan Horde (`faction_akkan`):** Highlands Quartermaster accepts
  `rep_highlands_iron_offering` (+15 Akkan / -7 Human) and
  `rep_akkan_ancient_coin_deed` (+40 Akkan / -20 Human), plus three Ash Oath
  quests and the same rank-keyed quartermaster lines and pane display.
- **Synthetic Collective (`faction_synthetic`):** Nexus Quartermaster accepts
  `rep_nexus_wire_offering` (1x `res_conduit_wire` daily, +15 Synthetic / -7
  Neutral) and `rep_synthetic_ancient_coin_deed` (+40 Synthetic / -20 Neutral),
  plus three Nexus quests and rank-keyed quartermaster lines and pane display.
- **Neutral (`faction_neutral`):** Gloamwood Quartermaster accepts
  `rep_meadow_coin_offering` (1x `item_ancient_coin` daily, +15 Neutral / -7
  Synthetic) and `rep_neutral_ancient_coin_deed` (+40 Neutral / -20 Synthetic),
  plus two salt-road quests and rank-keyed quartermaster lines and pane display.

The real gap was that reaching a rank granted no title at all. The rank ladders
named Trusted/Honoured/Allied, Cairn-Sworn/Gate-Warden/Hearth-Bound,
Acknowledged/Linked/Kin and Wayfarer/Road-Kept/Freewalker, but no title record
existed to show that standing on the player.

## What shipped

- `TitleData` now has `FACTION_RANK` (unlock method 9), `unlock_faction` and
  `unlock_rank` (1-based earned rank).
- Twelve new `game/data/titles/title_*.tres` social titles, three per faction:
  - Human: `alliance_trusted`, `alliance_honoured`, `alliance_allied`
  - Akkan: `horde_cairn_sworn`, `horde_gate_warden`, `horde_hearth_bound`
  - Synthetic: `nexus_acknowledged`, `nexus_linked`, `nexus_kin`
  - Neutral: `road_wayfarer`, `road_road_kept`, `road_freewalker`
- `FactionManager._grant_rank_titles` runs on a rank index gain in
  `modify_reputation` and `set_reputation`, finds the matching
  `FACTION_RANK` titles and grants each not-yet-unlocked title through
  `TitleService._do_unlock`. A loss never grants a title, and a repeated gain
  never duplicates one.
- Existing rival trade-off numbers are unchanged: half rounded down, floor 0
  (`7/20` for 15/40-point hand-ins, `5/10` for the 15/20-point gated quests).
  That remains stated in the pane rival line, quartermaster hand-in copy and
  gated giver copy, all still asserted by `test_world_factions`.
- Graph: added optional `titles.unlock_faction -> factions` relation in
  `scripts/gen-relations.mjs`; regenerated `relations.json` (62 families,
  150 edges + 4 path + 1 deep), `relation_families.gd`, baseline sections 2/4
  and the web mirror (`src/data/godot_data.json`). Leaf manifest stays 108.
- Tests: `test_world_factions` now proves each faction grants all three rank
  titles only at ranks 1/2/3, not at rank 0, not on a loss, and without
  duplicate grants. `test_content_reachability` checks the faction/rank gate
  and refuses a missing faction and rank 0 in two negative controls. Graph pins
  updated in `test_data_graph_receipt.gd` and `scripts/test_codex_graph.mjs`.

## Gates

- Focused Godot: `test_world_factions`, `test_content_reachability`,
  `test_data_naming_lint`, `test_data_graph_receipt`,
  `test_title_grant_parity`, `test_dead_content_wiring`, `test_data_graph_walker`
  PASS (7/7).
- Node: `node --import tsx --test scripts/test_codex_graph.mjs` 17/17 PASS,
  `npm run check:docs-graph` OK, `npm run verify:codex` 19/19 PASS,
  `npm run check:data` OK, `npm run build` PASS.
- `scripts/tasks_gate.sh`: PASS.
- Interactive live client was skipped; receipts are headless tests only.
