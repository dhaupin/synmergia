# T0G06T-SYN-2MQPM -- world lane round 27: housing, mail, quests and title IDs

Task key: `T0G06T-SYN-2MQPM`. Branch `freebuff/t0g06t-syn-2mqpm` off `cairn`
after PR #487 (tasks slot store). PR into `cairn`, merged when head checks were
green.

This round gives each of the four named systems a real, tested world-content
surface.

## Mail posts -- new family, 11 hub postboxes

`game/core/schemas/mail_post_data.gd` (`MailPostData`: `id`, `display_name`,
`zone_id`, `world_offset`) and 11 records `game/data/mail_posts/mail_post_*.tres`
-- one per hub zone (Haven, Meadowhaven, Gloamwood, Dark Highlands, Root Camp,
Nexus Central, Gull Island, Sundered Sea, Verdant Shrine, Golden Veldt,
Frostpine Stela), each pointing at its real zone.

- `DataService` loads the family (`load_mail_posts`, `get_mail_post`,
  `get_all_mail_posts`).
- `GlobeWorld._build_hub_readables()` spawns a `mail_post` readable prop in
  every hub at the record's offset.
- `ReadableProp` shows `[E] Check <name>`, calls
  `MenuManager.open_mail(player_id)` and returns
  `{ok: true, reason: "mail_opened"}`; without a menu manager it fails soft
  with `no_mail_door`.
- `MenuManager.open_mail(player_id)` opens the existing `mail` panel through
  `open(player_id)` and restacks, so a world postbox is a second door into the
  same Mail pane (no send/claim door of its own).

## Quests -- Nexus Central's first 3-step chain

`game/data/dialogues/concord_herald_intro.tres` gained a root branch ("Have
you work for the pillar?", node 7) and nodes 7-13:

| Quest | Step | Reward | Standing |
|---|---|---|---|
| `quest_nexus_relay_tally` | TALK `npc_nexus_quartermaster` | 45 g, 100 xp, `potion_mana_small` | Synthetic +10 |
| `quest_nexus_relay_wire` | COLLECT `res_conduit_wire` x2 (Salvage Yard harvest loot table) | 60 g, 130 xp | Synthetic +15 |
| `quest_nexus_gantry_lease` | TALK `npc_banker_capital` | 80 g, 170 xp, `potion_mana_small`, `relay_kin` title | Synthetic +15 |

`npc_concord_herald.tres` includes all three; chain fields
(`next_quest_id` / `previous_quest_id` / `required_quests`) bind the steps and
the offer/turn-in choices stay on the same node per step. The Nexus Central
notice board now lists the first offer (the empty-board greeting leg moved to
`zone_sun_pans`, which is still empty).

## Title -- first quest-granted title

`game/data/titles/title_relay_kin.tres` ("Relay-Kin", category QUEST, rarity 1,
`unlock_method = 1` QUEST, `unlock_source = quest_nexus_gantry_lease`, icon
`res://icons/titles/relay_kin.png`, sort order 70) plus a new 64x64 PNG at
`game/icons/titles/relay_kin.png`. `QuestService` routes `title_reward`
through `TitleService.unlock`; `test_title_grant_parity.gd` leg 3 checks every
QUEST-method title with a real source against its quest's `title_reward` and
pins `quest_nexus_gantry_lease` -> `relay_kin`.

## Housing -- fourth authored plot

`game/data/balance/housing_catalog.tres` gains `plot_nexus_gantry` ("Nexus
Gantry Shelf", `zone_nexus_central`, bearing 122.0, reach 0.0011, 4,500 gold,
45 upkeep). `HousingUI.LIST_MAX_H` rose from 260 to 300 px so all four rows fit
inside the list viewport without cutting the last row.

## Data graph and docs

- `scripts/gen-relations.mjs`: curated `mail_posts.zone_id -> zones`,
  `quests.title_reward -> titles` (required false), and added `quests` to the
  `titles.unlock_source` target union.
- Regenerated `game/data/relations.json`, `game/data/leaf_manifest.json`,
  `game/core/data/relation_families.gd`, `labs/data-authoring-baseline.md`, and
  `src/data/godot_data.json`.
- Graph: 62 families, 1,615 records, 5,894 Codex edges, 103 orphans, 103
  leaves, 0 dangling, 0 baselines; declaration 62 families, 145 edges + 4 path
  + 1 deep (150). Family table hash `6c1c43c0...`, edge table hash
  `02b611fd...`, codex family hash `c0e52fdd...`; orphan hashes unchanged.
- Tresridge lint: 62 families, 1,615 records, 5,783 edges, 0 violations,
  0 warnings. `graph --against` previous declaration: 0 added, 0 removed,
  2 changed (both pre-existing residue entries), 1 not inferable.
- Re-pinned `game/tests/test_data_graph_receipt.gd`,
  `test_data_graph_walker.gd`, `scripts/test_codex_graph.mjs`; updated
  `labs/prd-quests.md`, `labs/prd-mail.md`, `labs/prd-housing.md`,
  `labs/prd-codex.md`, `labs/prd-data-graph.md`, `labs/prd-tres.md`.

## Tests (receipts)

- `test_world_boards_and_lore.gd`: Nexus Central board assertion flipped to
  expect the chain, empty-board leg moved to `zone_sun_pans`, new section F
  pins 11 mail posts (prefix, one per hub zone, real zone with NPCs, prompt,
  fail-soft, and a stub `HudLayer`/`MenuManager` proving `open_mail` is called
  with the player id).
- `test_world_quests.gd`: `nexus_central` chain added; quest count 24 -> 27;
  title grant checked through `TitleService`; COLLECT whitelist includes
  `loot_salvage_yard`; bag count checks the actual reward potion id.
- `test_housing_plot.gd`: 3 -> 4 plot counts across catalog, service, panel,
  authored list and frame panel.
- `test_title_grant_parity.gd`: leg 3 quest-title parity.
- `test_data_graph_receipt.gd` / `test_data_graph_walker.gd`: new counts and
  hashes.
- `test_world_copy_receipt.gd`: Concord Herald tree node pin 7 -> 14 (seven
  original nodes plus the seven new chain nodes).
- `test_globe_concord_loop.gd`: the cleared-prompt leg now parks the body clear
  of every readable before checking the prompt, because the spawn seat can sit
  beside a hub notice board or lore prop.

## Gate set

- Godot import: pass.
- Focused tests: `test_data_naming_lint`, `test_world_quests`,
  `test_world_boards_and_lore`, `test_housing_plot`,
  `test_title_grant_parity`, `test_data_graph_receipt`,
  `test_data_graph_walker`, `test_world_copy_receipt`,
  `test_globe_concord_loop` -- pass.
- `npm run check:data`: mirror current, 103 manifest / declared / graph leaves.
- `npm run test:codex-graph`: 17 passed, 0 failed.
- `npm run verify:codex`: 19 passed, 0 failed.
- `npm run check:docs-graph`: pass.
- `npx tsc --noEmit`: pass.
- `python3 scripts/check_docs_links.py`: pass.
- `python3 scripts/task_ids.py check`: pass.
- Tresridge lint: 62 families / 1,615 records / 5,783 edges, 0 violations,
  0 warnings.
- `sh scripts/tasks_gate.sh`: pass.
- `scripts/godot_test_runner.sh --lint-sets`: pass.

## What a player should check in a live client

Not run live this round (focused headless gates only); to verify:

1. Walk to the Nexus Central notice board: the Concord Herald's first offer
   appears; ask the Herald "Have you work for the pillar?" and accept
   `quest_nexus_relay_tally`, turn it in at the quartermaster.
2. Continue to `quest_nexus_relay_wire` (collect 2 conduit wire from the
   Gloamwood Salvage Yard harvest node), then `quest_nexus_gantry_lease` at
   the capital banker; confirm `Relay-Kin` unlocks and appears in the title
   picker with its icon.
3. Press E on a hub postbox in any of the 11 hubs: the Mail pane opens for the
   player and the post names its hub.
4. Open the Housing pane: four rows (including Nexus Gantry Shelf at 4,500 g),
   all readable and none cut by the list viewport.
