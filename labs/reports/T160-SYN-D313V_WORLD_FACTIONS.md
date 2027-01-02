# T160-SYN-D313V -- World lane round 25: faction ranks, quartermasters, gated chains and standing sources

Task key: `T160-SYN-D313V`. Branch `freebuff/t160-syn-d313v` off `cairn` at
`9fd066d2` (PR #472, round 24 merged).

Round 25 gives faction reputation a consequence. Every faction now has a named
rank ladder in data, a quartermaster in its existing hub who opens wares by
rank, two gated quest chains that refuse below the required rank in the giver's
own voice, a small top-rank quartermaster discount, and eight non-quest ways
to earn standing (four repeatable daily hand-ins and four one-time lost-coin
deeds). The Factions pane names the current rank, the next rank and what is
left to reach it.

## 1. Rank tables (all in `game/data/factions/*.tres`)

`Faction` (`game/core/schemas/faction.gd`) now exports `ranks: Array[Dictionary]`
(each `{name, threshold}`), `purpose: String`, and keeps `shop_discount` as the
top-rank quartermaster discount fraction. Helpers: `sorted_ranks()`,
`rank_index_for()`, `rank_for()`, `next_rank_for()`, `rank_progress()`,
`is_top_rank()`. `FactionManager` resolves ranks from the record
(`rank_index`, `get_reputation_rank(rep, faction_id)`, `get_rank_progress`,
`is_top_rank`) and now persists reputation on `modify_reputation` and
`set_reputation` through DictStore (`faction:rep:<player>`), which it did not
do before.

| Faction (`id`) | Rank 0 | Rank 1 | Rank 2 | Rank 3 (top) | Top-rank discount |
|---|---|---|---|---|---|
| Human Alliance (`faction_human`) | Neutral (0) | Trusted (100) | Honoured (250) | Allied (500) | 5% (`shop_discount = 0.05`) |
| Akkan Horde (`faction_akkan`) | Neutral (0) | Cairn-Sworn (100) | Gate-Warden (250) | Hearth-Bound (500) | 5% (`shop_discount = 0.05`) |
| Synthetic Collective (`faction_synthetic`) | Neutral (0) | Acknowledged (100) | Linked (250) | Kin (500) | 5% (`shop_discount = 0.05`) |
| Neutral / unclaimed paths (`faction_neutral`) | Neutral (0) | Wayfarer (100) | Road-Kept (250) | Freewalker (500) | 3% (`shop_discount = 0.03`) |

Pane wording (`game/ui/social/faction_ui.gd`):
- `RowRank` = the current rank name from the faction's own ladder.
- `RowProgress` = `Next rank: <name> at <threshold> reputation (<remaining> more).`
  or `Top rank reached (<name>).`
- `RowPerks` = `<n>% quartermaster discount at <top rank name> rank.`

## 2. Quartermasters (one in each faction's existing hub)

| Faction | NPC (hub zone) | Offering | Dialogue tree | Wares rungs |
|---|---|---|---|---|
| Human | `npc_haven_quartermaster` -- Maren, the Haven Quartermaster (`zone_village_center`) | `vendor_quartermaster_human` | `human_quartermaster_talk` | 0, 1, 2, 3 |
| Akkan | `npc_highlands_quartermaster` -- Dagr, the Highlands Quartermaster (`zone_dark_highlands`) | `vendor_quartermaster_akkan` | `akkan_quartermaster_talk` | 0, 1, 2, 3 |
| Synthetic | `npc_nexus_quartermaster` -- Unit Seven, the Nexus Quartermaster (`zone_nexus_central`) | `vendor_quartermaster_synthetic` | `synthetic_quartermaster_talk` | 0, 1, 2, 3 |
| Neutral | `npc_gloamwood_quartermaster` -- Wynn, the Free Quartermaster (`zone_forest_meadow`) | `vendor_quartermaster_neutral` | `neutral_quartermaster_talk` | 0, 1, 2, 3 |

All four are added to their zone's `npcs` list, carry `location_type = 0`
(TOWN, standard pricing), and open their offering from the dialogue's
`OPEN_SHOP` choice (`action_type = 6`). `NPCOffering` gained
`faction_id: String`; catalog entries may carry `min_rank` (0-based rung),
`one_time` (bool) and `qty`. `VendorService` refuses below-rank wares, records
one-time claims per player in DictStore (`vendor:once:<player>`), and the
catalog carries `rank_locked`, `rank_name`, `min_rank`, `one_time`, `purchased`,
`offer_mode` (`one_time` / `repeatable`) and `discount_reason`. `ShopUI` shows
the rank requirement and `One-time offering.` / `Repeatable.` in the info line,
puts the refusal on `RefusalLabel`, and shows the discount reason as its note.

### Prices and unlocks (base = TOWN price; top = after the rank discount, integer floor)

| Faction | Item (`item_id`) | Min rank | Mode | Base gold | Top-rank gold |
|---|---|---|---|---|---|
| Human | `potion_health_small` | 0 Neutral | repeatable | 20 | 19 |
| Human | `potion_health_medium` | 0 Neutral | repeatable | 48 | 45 |
| Human | `item_skill_book_human_battle_cry_epic` | 1 Trusted | one-time | 300 | 285 |
| Human | `item_gear_shield_canon` | 2 Honoured | repeatable | 180 | 171 |
| Human | `item_skill_book_human_battle_cry_legendary` | 3 Allied | one-time | 400 | 380 |
| Human | `item_gear_sword_canon` | 3 Allied | repeatable | 120 | 114 |
| Akkan | `potion_health_small` | 0 Neutral | repeatable | 20 | 19 |
| Akkan | `potion_health_medium` | 0 Neutral | repeatable | 48 | 45 |
| Akkan | `item_skill_book_akkan_rune_chain_epic` | 1 Cairn-Sworn | one-time | 300 | 285 |
| Akkan | `item_gear_shield_canon` | 2 Gate-Warden | repeatable | 180 | 171 |
| Akkan | `item_skill_book_akkan_rune_chain_legendary` | 3 Hearth-Bound | one-time | 400 | 380 |
| Akkan | `item_gear_sword_canon` | 3 Hearth-Bound | repeatable | 120 | 114 |
| Synthetic | `potion_mana_small` | 0 Neutral | repeatable | 22 | 20 |
| Synthetic | `acc_tablet_clay` | 1 Acknowledged | repeatable | 50 | 47 |
| Synthetic | `res_conduit_wire` | 2 Linked | repeatable | 36 | 34 |
| Synthetic | `acc_cloak_wanderer` | 3 Kin | repeatable | 90 | 85 |
| Synthetic | `item_skill_book_synthetic_packet_flood_epic` | 3 Kin | one-time | 300 | 285 |
| Neutral | `potion_health_small` | 0 Neutral | repeatable | 20 | 19 |
| Neutral | `item_skiff_ticket` | 1 Wayfarer | one-time | 25 | 24 |
| Neutral | `acc_ring_first_light` | 2 Road-Kept | repeatable | 60 | 58 |
| Neutral | `item_gear_harness_canon` | 3 Freewalker | repeatable | 60 | 58 |
| Neutral | `acc_cloak_wanderer` | 3 Freewalker | repeatable | 90 | 87 |

Discount rule: only at the faction's TOP rank, only at that faction's
quartermaster offering (`offering.faction_id`), applied once to the computed
price with `int(total)` (floor). `discount_reason` reads e.g.
`Allied rank: 5% quartermaster discount` or
`Freewalker rank: 3% quartermaster discount`. No other vendor and no other
faction's quartermaster discounts the buyer. Numbers are pinned in
`game/tests/test_world_factions.gd`: Honoured 48/400 -> Allied 45/380, and
Neutral Freewalker 60 -> 58.

## 3. Gated quest chains (2 chains, 6 quests; 73 -> 79 quests total)

`QuestService` now enforces `required_faction` + `required_faction_rank`
(0-based rung index; 1 = the second rung). `faction_gate_refusal()` returns
`Requires <Faction> rank <Rank> (you are <current>)`; `check_quest_availability`
sets `faction_gated = true` with that reason, `accept_refusal` / `accept_quest`
refuse, and `get_available_quests` / `_get_available_quest_ids` keep gated
offers out of the acceptable roster. `DialogActionType.TURN_IN_REPUTATION` is
appended (value 18).

| Chain | Faction / gate | Giver (hub) | Quest id | Objective | Reward |
|---|---|---|---|---|---|
| Human Alliance oath | `faction_human` Trusted (rung 1, 100 rep) | Tamsin, `npc_haven_hull_keeper` (`haven_hull_keeper_talk`, `zone_village_center`) | `quest_haven_alliance_ore` | COLLECT `res_iron_ore` x2 | 40 gold, 80 xp, `faction_human` +10 |
| | | | `quest_haven_alliance_banker` | TALK `npc_banker_village` x1 | 45 gold, 90 xp, `faction_human` +10 |
| | | | `quest_haven_alliance_oath` | TALK `npc_haven_quartermaster` x1 | 60 gold, 130 xp, `faction_human` +20, `potion_health_small` x1 |
| Akkan ash oath | `faction_akkan` Cairn-Sworn (rung 1, 100 rep) | Bran, `npc_highlands_gateward` (`highlands_gateward_talk`, `zone_dark_highlands`) | `quest_akkan_ash_oath_count` | KILL `wolf` x2 | 45 gold, 90 xp, `faction_akkan` +10 |
| | | | `quest_akkan_ash_oath_forge` | COLLECT `res_iron_ore` x2 | 50 gold, 100 xp, `faction_akkan` +10 |
| | | | `quest_akkan_ash_oath_quartermaster` | TALK `npc_highlands_quartermaster` x1 | 65 gold, 140 xp, `faction_akkan` +20, `potion_health_small` x1 |

Each of the three quests in both chains carries the same faction gate, so all
three show greyed on the notice board below rank. Synthetic and Neutral have a
quartermaster, rank ladder, sources and identity, but no gated chain in this
round (minimum was two; the two fit Human and Akkan). Each giver tree gained
one root choice to the hub node, the refusal node, the accept ack node and the
turn-in node; accept/turn-in choices carry `faction_id` + `min_rank: 1`, and
the refusal choice carries `max_rank: 0`, so `DialogService` filters them in
`_node_to_dict` and `select_choice` with one law (`_choice_allowed`). Existing
trees with no condition fields are unchanged.

Notice board: `NoticeBoardLaw.entries_for` adds a gated offer when the giver
stands in that zone, the quest is not in the acceptable roster, and
`check_quest_availability` reports `faction_gated = true`; entries carry
`gated: true, reason`. `NoticeBoardUI` dims the row, draws the title in the
disabled ink, badges `Locked`, and adds a `BoardReason` label with the exact
reason. Normal `Available` / `Turn in` rows and the empty Nexus Central board
(fresh player) are unchanged.

## 4. Reputation sources beyond quests (8 records)

New schema `ReputationSourceData` (`game/core/schemas/reputation_source_data.gd`)
and family `reputation_sources` (`game/data/reputation_sources/*.tres`).
`FactionManager` reads them from `DataService` (`get_all_reputation_sources`),
keeps a per-player ledger in DictStore (`faction:source:<player>`), and owns
`source_refusal`, `can_turn_in_source`, `source_status` and
`turn_in_reputation_source`. A source must name a real faction, NPC, item and
positive reward, and must declare exactly one cadence: `once = true` (one-time)
or `cooldown_hours > 0` (rate limited). The turn-in takes the item, adds the
standing, persists the receipt, and refuses cadence repeats with a plain line.
Quartermaster dialogue choices carry `requires_rep_source`, so a hand-in or
deed choice is visible only while that source can be turned in now.

| Source id | Faction | NPC | Item (qty) | Standing | Cadence |
|---|---|---|---|---|---|
| `rep_haven_iron_offering` | Human | `npc_haven_quartermaster` | `res_iron_ore` x2 | +15 | repeatable, once per day (24 h) |
| `rep_highlands_iron_offering` | Akkan | `npc_highlands_quartermaster` | `res_iron_ore` x2 | +15 | repeatable, once per day (24 h) |
| `rep_nexus_wire_offering` | Synthetic | `npc_nexus_quartermaster` | `res_conduit_wire` x1 | +15 | repeatable, once per day (24 h) |
| `rep_meadow_coin_offering` | Neutral | `npc_gloamwood_quartermaster` | `item_ancient_coin` x1 | +15 | repeatable, once per day (24 h) |
| `rep_human_ancient_coin_deed` | Human | `npc_haven_quartermaster` | `item_ancient_coin` x1 | +40 | one-time deed |
| `rep_akkan_ancient_coin_deed` | Akkan | `npc_highlands_quartermaster` | `item_ancient_coin` x1 | +40 | one-time deed |
| `rep_synthetic_ancient_coin_deed` | Synthetic | `npc_nexus_quartermaster` | `item_ancient_coin` x1 | +40 | one-time deed |
| `rep_neutral_ancient_coin_deed` | Neutral | `npc_gloamwood_quartermaster` | `item_ancient_coin` x1 | +40 | one-time deed |

All source items are real world drops: `res_iron_ore` from `loot_pan_dust`,
`loot_slime`, `loot_gloam_litter`; `res_conduit_wire` from `loot_salvage_yard`;
`item_ancient_coin` from `loot_wolf`, `loot_bandit`, `loot_slime`, the
black-market tables, `loot_coast_bounty` and `loot_sky_crate_daily`.
Each source also names its faction's tied lore source (`lore_source_id`).

## 5. Faction identity in dialogue and lore

Each faction record now carries `purpose`, stated verbatim in:
- **Quartermasters** (all four): root node text opens with the purpose, then
  the wares page lists rank unlocks, cadence and the top-rank discount, and the
  hand-in page states the two source cadences.
- **Givers** (both gated chains): Tamsin's and Bran's appended hub node opens
  with the purpose before naming the sworn work.
- **Lore data** (existing sources tied and updated):
  - Human: `lore_haven_hull_notice` (`faction_id = faction_human`) body now
    opens with the Alliance purpose.
  - Akkan: `lore_dark_highlands_gate_plaque` now `faction_id = faction_akkan`
    and opens with the Horde purpose.
  - Synthetic: `lore_nexus_central_pillar` now `faction_id = faction_synthetic`
    (was `faction_human`) and opens with the Collective purpose.
  - Neutral: `lore_gloamwood_woodcutter_log` now
    `faction_id = faction_neutral` and opens with the unclaimed-paths purpose.

## 6. Frames (saved in gitignored `game/captures/agent/round25_frames/`)

Probe: `game/tests/probe_faction_frames.gd` (pinned in `testsets.conf`
`[untriaged]`), run under Xvfb + Vulkan llvmpipe at 1280x720. Result:
**20 ok, 0 failed**. Every frame below was opened and viewed in the image
reader.

| Frame file | What it shows | Viewed |
|---|---|---|
| `round25_factions_before.png` | Factions pane, Human Alliance at 100 rep: `Trusted`, `Next rank: Honoured at 250 reputation (150 more).` | Yes |
| `round25_factions_after.png` | Same pane after promotion to 250: `Honoured`, `Next rank: Allied at 500 reputation (250 more).` | Yes |
| `round25_quartermaster_rank_locked.png` | Haven quartermaster shop at Trusted; Canon Shield selected with `Locked` chip; info line `Canon Shield -- 180 gold each (total: 180)  Rank required: Honoured.  Repeatable.`; refusal `Requires Human Alliance rank Honoured (you are Trusted)`. | Yes |
| `round25_giver_refused.png` | Tamsin's refusal node: `Not yet. The Alliance does not hand its sworn work to a stranger. Stand Trusted with the Human Alliance first, and then ask me again.` | Yes |
| `round25_giver_offer_after_promotion.png` | Tamsin's hub after promotion to Trusted: purpose line, sworn work and the visible accept choices (`Accept: Iron for the Alliance Oath`, etc.). | Yes |
| `round25_giver_accepted.png` | Ack node after selecting the accept choice: `Then it is sworn. Do what the task asks and bring the proof back to me.` (probe also asserts the quest is `IN_PROGRESS`). | Yes |
| `round25_notice_board_locked.png` | Dark Highlands notice board with a normal `Available` row and three greyed rows badged `Locked`, each with `Requires Akkan Horde rank Cairn-Sworn (you are Neutral)`; first gated rows fully visible. | Yes |

Honest frame notes: in the two Factions frames, the scroll body clips the
bottom of the first card (the start of `RowPerks` is visible but the full
perks line needs a scroll); the rank and progress lines are fully visible. In
the board frame the third gated row is at the bottom edge and needs a scroll.
The shop frame shows `Gold: 0` because the probe did not fund the bag (the
catalog and refusal do not depend on gold).

## 7. Receipt tests and pins

- New `game/tests/test_world_factions.gd` (registered in `testsets.conf`
  `[world]`): **64 passed, 0 failed**. Covers rank tables at every threshold
  for all four factions, rank ladder names, every quartermaster offering
  spanning rungs 1-3 with one-time and repeatable wares, below-rank refusal
  for every faction's rank-locked wares (no gold or item moved), buy at rank,
  one-time second-buy refusal and claimed shelf state, repeatable second buy,
  discount only at top rank (48/400 -> 45/380, 60 -> 58 for Neutral 3%),
  no discount for another faction or ordinary vendor, both gated chains
  (availability reason, roster exclusion, accept refusal below rank, board
  gated entry + real `NoticeBoardUI` row `Locked`/reason, giver refusal line,
  normal offer and dialogue accept above rank, quest `IN_PROGRESS`), all eight
  sources declared and exercised once plus cadence refusal (one-time refuses
  far future; repeatable refuses inside 24 h, succeeds after 24 h), dialogue
  source-choice visibility before/after hand-in, and purpose in all four
  quartermaster trees, both giver hub texts and each tied lore source.
- Updated `test_faction_panel.gd` expectations to the authored rank names,
  progress line and top-rank discount wording; adds progress/top-rank
  assertions (47 passed, 0 failed).
- `test_quest_availability.gd` (16/0): its "level-1 quest" picker used the
  first level-1 quest in catalog order, which is now the faction-gated
  `quest_akkan_ash_oath_count`; the picker now excludes `required_faction`
  quests (the gated-chain law is asserted in `test_world_factions.gd`), and
  the rest of the availability/QuestUI contract is unchanged.
- World/asset pins updated for the new quartermaster records:
  `test_npc_anim_roots.gd` (24/0) now expects 35 NPC records;
  `test_item_catalog.gd` (13/0) passes after the four quartermaster offerings
  set `stock_qty = 99` (unlimited stock law); `test_world_place_stories.gd`
  (10/0) expects 34 placed offering NPC records and the Gloamwood quartermaster
  `spawn_offset` moved to `Vector3(10, 0, -4)` so it stands inside the zone
  disc within the 40 m landing walk.
- CI timing fix in `test_room_afk_damage.gd` (7/0, also 7/0 under 4 CPU
  burners): the service's 1 s sweep timer is paused for the D blow window so a
  loaded runner cannot return the hero (121 m home, boss freed) before the
  Clockwork Saint lands the measured blow. The E/F manual sweeps and every
  assertion are unchanged.
- Other affected tests verified on the existing behavior: `test_world_quests`,
  `test_world_boards_and_lore`, `test_vendor_shop`, `test_vendor_levels`,
  `test_vendor_purchase`, `test_vendor_balance`, `test_quest_accept_law`,
  `test_quest_chain`, `test_dialog_flow_live`, `test_dialogue_ui_flow`,
  `test_dialogue_quest_reward`, `test_dialogue_npc_attribution`,
  `test_world_copy_receipt`, `test_ui_theme`, `test_zone_call_sites`,
  `test_panel_a11y`, `test_level_curve`, `test_world_lore_reader`,
  `test_world_lore_receipt`, `test_world_lore_speakers`,
  `test_data_graph_receipt`, `test_data_graph_walker` all pass unchanged.

## 8. Graph, generated data and pins

- `scripts/gen-relations.mjs`: added curated `npc_offerings.faction_id ->
  factions` (optional) and `reputation_sources.{faction_id -> factions, npc_id
  -> npc, item_id -> items, lore_source_id -> lore_sources}`; removed the
  `factions/faction_neutral.tres` leaf entry because new offerings now point at
  it (the graph says it is no longer a leaf). No new leaf is declared: the
  eight reputation sources have outgoing edges, so they are linked records, not
  orphans/leaves. `leaf_manifest.json` now has 103 leaves (104 - 1).
- `relations.json`: **61 families, 142 edges + 4 path edges + 1 deep edge =
  147**, 0 baselines, 103 declared leaves. `relation_families.gd` regenerated.
  (The branch merged current `cairn` at `9c71367f` before the final pins: the
  mount-models lane added 11 records and the `mounts.model_path` path edge, so
  the merged graph is 61 families / 1596 records / 5760 Codex edges.)
- `test_data_graph_receipt.gd`: FAMILY_COUNT 61, EDGE_COUNT 147, LEAF_COUNT
  103; family hash
  `78e578e6c7c51c165c8c548cd8ea2522ffb09edc6addc71292b6e8219f0f939c`; edge
  hash `e46d7deb0565e47df6a3ebca0388336c18a4cd5b2fe816b6eb4e8ef09d1d5670`.
- `test_data_graph_walker.gd`: 61 families / 147 edges (4 path edges + 1 deep).
- Codex graph: **61 families, 1596 records, 5760 edges, 103 orphans / 103
  leaves, 0 check-first, 0 dangling, 0 baselines**; family hash
  `3c80ae5769a3b65d1ffde2ebe6aecfb64dd4c0bee9c5e29a047fc317ca1316fa`; orphan
  hash `c1fc326b9df37282fbac90e795dd32e5afb3a59717f2e6095f019dbb5c1bd88e`;
  leaf hash `00d87655f52dff00d855f34c102e06eb57a3e77329f097dbfd24cb02e06956d6`.
  Updated `scripts/test_codex_graph.mjs` totals/leaf counts/hashes, the
  banker and wolf relationship pins (new TALK/KILL objective edges), and the
  path-edge assertion (4: three props patterns from before plus the mounts
  virtual path from `cairn`); `scripts/verify_codex.mjs` embedded-leaf count
  103.
- `npm run sync:data` updated `src/data/godot_data.json` (new
  `reputation_sources` category of 8, 4 quartermaster NPCs/offerings/dialogues,
  6 quests, changed factions/lore/zones/dialogues; quests 73 -> 79).
- `data-authoring-baseline.md` sections 2 and 4 regenerated (61 families).

## 9. Gates

- godot import: PASS (`--headless --import`, exit 0).
- smoke set: PASS 26/0.
- focused tests: PASS 25/25 names (24 passed in one run; the one failure,
  `test_quest_availability`, was fixed as described in section 7 and then
  passed 16/0).
- `npm run check:data`: PASS -- web mirror current (61 categories), leaf
  manifest 103/103/103 reachable from boot (115 autoloads + main scene).
- `npm run sync:data`: PASS.
- `npm run test:codex-graph`: PASS 17/0.
- `npm run verify:codex`: PASS 19/0.
- tresridge lint `game/data --decl game/data/relations.json`: **61 families,
  1596 records, 5655 edges, 0 violations, 0 warnings**.
- tresridge graph `--against` round-24 base: **5 added, 1 removed, 0 changed,
  1 not inferable** (the known `achievements.required_achievements` rule; the
  removed edge is `gates.key_mounts -> mounts`, replaced by the mounts lane
  from `cairn`).
- `tsc --noEmit`: PASS.
- docs links (`scripts/check_docs_links.py`): PASS (431 files); docs graph
  (`npm run check:docs-graph`): PASS (61 families, 142 edges + 3 path + 1
  deep, 0 baselines).
- `python3 scripts/task_ids.py check`: PASS (114 rows, max T160).
- runner `--lint-sets`: PASS (843 names declared, 901 runnable tests on disk,
  58 pinned untriaged).
- web export: PASS (`Web Default` pack written, 37,096,220 bytes; deleted after
  the check).

CI note (PR #479): on head `2747b2d3`, `links`, `check`, `plan`, Cloudflare
Pages, `Validate & Export Web PCK`, godot g1, g3 and g4 passed; `mesh soak
(6x100 + wide)` failed on that run (it also failed on `cairn` `9c71367f` and
another open branch in the same window) and then passed on retry at head
`c6ce3d4e`. `godot (g2)` failed on `test_room_afk_damage` under CI load; the
sweep-timer pause described above fixes it and still passes under CPU load.

## 10. What a human should check in a running client

1. Walk Haven and open the Factions pane (J or the menu row) at low standing:
   confirm every faction shows a named rank, the next rank and "what is left"
   in plain words, and the Perks line names the top-rank discount. Scroll the
   first card to see the full perks line at 1280x720.
2. Talk to Maren in Haven (`npc_haven_quartermaster`) at Neutral: choose the
   wares page, open the stores, select the Manual of Battle Cry III and the
   Canon Shield; confirm both show `Locked` with a clear "Requires Human
   Alliance rank ..." reason. Earn Trusted (complete Tamsin's gated chain or
   hand in iron ore / the ancient coin), reopen the shop and buy the manual;
   confirm the one-time manual refuses a second buy, the potion stays
   repeatable, and at Allied the Health Potion costs 45 instead of 48 with the
   `Allied rank: 5% quartermaster discount` reason visible.
3. Talk to Tamsin below Trusted and pick the new sworn-work choice: confirm the
   refusal line is in her voice and names Trusted. Promote to Trusted and pick
   the same choice: confirm the accept choices appear and accepting puts
   `Iron for the Alliance Oath` in the journal. Check the Haven notice board
   below Trusted: the three Alliance oath rows must be greyed with `Locked` and
   the reason, then become a normal `Available` offer after promotion.
4. Do the same check with Bran in Dark Highlands for the Akkan Cairn-Sworn
   chain and the Akkan quartermaster Dagr; confirm the Akkan stores do NOT
   discount a Human Allied buyer.
5. Check the three non-Human quartermasters (Unit Seven in Nexus Central, Wynn
   in Gloamwood Meadow) and their stores/dialogues: rank gates, one-time vs
   repeatable labels, the Neutral 3% discount at Freewalker (Ring of First
   Light 60 -> 58), and purpose lines in their opening text.
6. Gather `res_iron_ore` (meadow/hills) and `item_ancient_coin` (wolves/bandits)
   and use the quartermaster hand-in page: confirm the daily hand-in choice
   appears only with 2 ore (or 1 wire / 1 coin for the other factions), pays
   +15, disappears until 24 h pass, and the one-time coin deed pays +40 once
   and never reappears. Confirm reputation survives a relog.
7. Read the four tied lore sources in the world (`lore_haven_hull_notice`,
   `lore_dark_highlands_gate_plaque`, `lore_nexus_central_pillar`,
   `lore_gloamwood_woodcutter_log`): each should open with its faction's
   purpose sentence and the lore shelf should still list read/unread state.
8. Not verified by me in a live client: a full real-time 24 h cooldown across
   a restart (the receipt test drives the clock with explicit timestamps), the
   actual world placement/collision of the four new quartermaster bodies, and
   the visual look of all three gated rows at once without scrolling the
   notice board. All four new NPCs use existing haven/capital model ids and
   authored spawn offsets; a human should confirm none overlaps another body
   or a prop in the running world.
