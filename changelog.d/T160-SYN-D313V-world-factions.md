# T160-SYN-D313V -- World lane round 25: faction ranks, quartermasters, gated chains and standing sources

- **Named ranks in data (0/100/250/500):** `Faction` gained `purpose`,
  `ranks`, `sorted_ranks()`, `rank_index_for()`, `rank_for()`,
  `next_rank_for()`, `rank_progress()` and `is_top_rank()`. Human
  Neutral/Trusted/Honoured/Allied (5% top discount), Akkan
  Neutral/Cairn-Sworn/Gate-Warden/Hearth-Bound (5%), Synthetic
  Neutral/Acknowledged/Linked/Kin (5%), Neutral
  Neutral/Wayfarer/Road-Kept/Freewalker (3%). `FactionManager` resolves ranks
  from the records, persists reputation on modify/set (`faction:rep:<player>`),
  and the Factions pane shows the rank name, the next rank with what is left in
  plain words (`Next rank: Honoured at 250 reputation (150 more).` /
  `Top rank reached (Allied).`) and the top-rank discount perk.
- **Four quartermasters in the existing hubs:** `npc_haven_quartermaster`
  (Maren, Haven), `npc_highlands_quartermaster` (Dagr, Dark Highlands),
  `npc_nexus_quartermaster` (Unit Seven, Nexus Central) and
  `npc_gloamwood_quartermaster` (Wynn, Gloamwood Meadow), each with their own
  dialogue tree and offering (`vendor_quartermaster_*`). Wares span rungs 0-3
  with real catalog ids, one-time and repeatable offers. `NPCOffering` gained
  `faction_id`; `VendorService` enforces `min_rank`, records one-time claims
  (`vendor:once:<player>`), applies the top-rank discount only at that
  faction's quartermaster, and returns `rank_name` / `rank_locked` /
  `one_time` / `purchased` / `offer_mode` / `discount_reason` to `ShopUI`,
  which shows the rank requirement, cadence and the refusal/reason lines.
- **Two gated quest chains (6 quests, 79 total):** Human at Tamsin
  (`npc_haven_hull_keeper`): `quest_haven_alliance_ore` (iron ore x2),
  `quest_haven_alliance_banker` (talk to the village banker),
  `quest_haven_alliance_oath` (talk to Maren). Akkan at Bran
  (`npc_highlands_gateward`): `quest_akkan_ash_oath_count` (wolves x2),
  `quest_akkan_ash_oath_forge` (iron ore x2),
  `quest_akkan_ash_oath_quartermaster` (talk to Dagr). All gate at rung 1
  (Trusted / Cairn-Sworn) via `required_faction` + `required_faction_rank`.
  Givers gained a sworn-work root choice, a hub node, an in-voice refusal node
  below rank and accept/turn-in choices filtered by `faction_id` + `min_rank` /
  `max_rank` in `DialogService`. `QuestService.faction_gate_refusal` enforces
  the gate in availability, roster and accept; the notice board shows gated
  offers greyed with the `Locked` badge and the exact reason
  (`Requires Human Alliance rank Trusted (you are Neutral)`), and the giver
  dialogue refuses below rank in voice.
- **Eight non-quest reputation sources:** new `ReputationSourceData` schema and
  `reputation_sources` family. Four repeatable 24 h hand-ins
  (`rep_haven_iron_offering`, `rep_highlands_iron_offering`,
  `rep_nexus_wire_offering`, `rep_meadow_coin_offering`: +15 standing for 2
  iron ore / 1 conduit wire / 1 ancient coin) and four one-time lost-coin
  deeds (`rep_*_ancient_coin_deed`: +40 for 1 ancient coin). `FactionManager`
  owns the ledger (`faction:source:<player>`), cadence enforcement and turn-in;
  quartermaster dialogue choices carry `requires_rep_source` and
  `DialogActionType.TURN_IN_REPUTATION` completes the hand-in.
- **Faction identity in dialogue and lore:** each faction's purpose sentence is
  in its quartermaster root, in both gated givers' hub text, and in a tied
  existing lore source (`lore_haven_hull_notice` Human,
  `lore_dark_highlands_gate_plaque` Akkan,
  `lore_nexus_central_pillar` Synthetic, `lore_gloamwood_woodcutter_log`
  Neutral; the last three had their `faction_id` set or corrected).
- **Prices and bonuses:** top-rank discount is 5% Human/Akkan/Synthetic and 3%
  Neutral, integer floor. Human Allied: potion 48 -> 45, epic manual 300 ->
  285, legendary manual 400 -> 380, shield 180 -> 171, sword 120 -> 114,
  small potion 20 -> 19. Synthetic Kin: mana potion 22 -> 20, clay tablet 50
  -> 47, wire 36 -> 34, cloak 90 -> 85. Neutral Freewalker: ring 60 -> 58,
  harness 60 -> 58, cloak 90 -> 87, skiff ticket 25 -> 24. Standing: gated
  chain steps +10/+10/+20, hand-ins +15, deeds +40.
- **Graph/data:** added `npc_offerings.faction_id -> factions` and
  `reputation_sources.{faction_id,npc_id,item_id,lore_source_id}`; removed the
  `faction_neutral` leaf entry since it now has incoming offering edges. No new
  leaf manifest entry is needed (sources have outgoing edges). After merging
  current `cairn` (mount-models lane, `9c71367f`): Relations 61 families, 142
  edges + 4 path + 1 deep (147), 0 baselines, 103 leaves. Codex graph: 1596
  records, 5760 edges, 103 orphans/leaves, 0 dangling; family hash
  `3c80ae5769a3b65d1ffde2ebe6aecfb64dd4c0bee9c5e29a047fc317ca1316fa`; edge
  hash `e46d7deb0565e47df6a3ebca0388336c18a4cd5b2fe816b6eb4e8ef09d1d5670`.
- **Pin follow-ups:** `test_npc_anim_roots.gd` (24/0) expects 35 NPCs;
  `test_item_catalog.gd` (13/0) passes with quartermaster `stock_qty = 99`;
  `test_world_place_stories.gd` (10/0) expects 34 placed offering NPCs and the
  Gloamwood quartermaster stood within the 40 m landing walk;
  `test_room_afk_damage.gd` (7/0, also under 4 CPU burners) pauses the
  service's 1 s sweep timer for the blow window so a loaded runner cannot
  return the hero before the measured hit.
- **Receipts and frames:** new `test_world_factions.gd` (64/0) and updated
  `test_faction_panel.gd` (47/0); `test_quest_availability.gd` (16/0) now picks
  an ungated level-1 quest since faction-gated quests exist. New `probe_faction_frames.gd` (20/0) saves 7
  frames in gitignored `game/captures/agent/round25_frames/`; all 7 were viewed
  (Factions pane before/after promotion, quartermaster with a rank-locked ware,
  giver refusal, post-promotion offer and accept ack, notice board with greyed
  gated rows).
