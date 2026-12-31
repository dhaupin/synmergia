# T0G06T-SYN-2MQPM -- world lane round 27: mail posts, Nexus Central's first quest chain, a quest-granted title, and a fourth housing plot

- **Mail posts (new family):** added `MailPostData` (`id`, `display_name`,
  `zone_id`, `world_offset`) and 11 hub-zone records under
  `game/data/mail_posts/`. `DataService` loads them
  (`get_mail_post` / `get_all_mail_posts`); `GlobeWorld._build_hub_readables()`
  places one mailbox prop per hub zone; `ReadableProp` shows
  `[E] Check <name>`, calls `MenuManager.open_mail(player_id)` and answers
  `{ok: true, reason: "mail_opened"}` (fail-soft `no_mail_door` when no menu
  manager is present). Each record links to its real zone.
- **Nexus Central's first chain:** fixed the empty hub board by authoring
  `concord_herald_intro` nodes 7-13 (offer/turn-in/reminder/thanks) and three
  linked quests:
  - `quest_nexus_relay_tally` (TALK `npc_nexus_quartermaster`, 45 g / 100 xp /
    `potion_mana_small`, Synthetic +10)
  - `quest_nexus_relay_wire` (COLLECT `res_conduit_wire` x2 from the Salvage
    Yard harvest loot table, 60 g / 130 xp, Synthetic +15)
  - `quest_nexus_gantry_lease` (TALK `npc_banker_capital`, 80 g / 170 xp /
    `potion_mana_small`, Synthetic +15, grants `relay_kin`)
  Giver `npc_concord_herald` now includes all three; the chain fields
  (`next_quest_id` / `previous_quest_id` / `required_quests`) bind it.
- **First quest-granted title:** `title_relay_kin.tres` ("Relay-Kin",
  QUEST method, `unlock_source = quest_nexus_gantry_lease`, icon
  `res://icons/titles/relay_kin.png`) with a new 64x64 PNG.
  `test_title_grant_parity.gd` leg 3 pins every QUEST-method title with a real
  quest source against that quest's `title_reward`, and the live chain grants
  `relay_kin` through `TitleService`.
- **Fourth housing plot:** appended `plot_nexus_gantry` ("Nexus Gantry Shelf",
  `zone_nexus_central`, 4,500 gold, 45 upkeep) to
  `game/data/balance/housing_catalog.tres`; the housing list cap grew to 300 px
  so all four authored rows stay inside the scroll viewport.
- **Receipt follow-ups:** `test_world_copy_receipt.gd` pins the Concord Herald
tree at 14 nodes; `test_globe_concord_loop.gd` parks the body clear of every
readable for its cleared-prompt leg (the seat can sit beside a hub board).
- **Data graph:** curated `mail_posts.zone_id -> zones`,
  `quests.title_reward -> titles` (optional) and added `quests` to the
  `titles.unlock_source` target union. Graph after regen: 62 families, 1,615
  records, 5,894 Codex edges, 103 orphans, 103 leaves; declaration 62 families,
  145 edges + 4 path + 1 deep (150); tresridge lint 62 families / 1,615 records
  / 5,783 edges, 0 violations. Re-pinned receipt/walker/codex counts and hashes.
