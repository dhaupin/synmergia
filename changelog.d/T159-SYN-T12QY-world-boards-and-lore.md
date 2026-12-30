# T159-SYN-T12QY -- World lane round 24: hub notice boards, readable lore and five more chains

- **Notice boards in every NPC hub (11):** new `NoticeBoardData` schema and
  `game/data/notice_boards/*.tres`; new `NoticeBoardLaw` lists every quest
  on offer (and every held quest ready to turn in) in the board's zone by
  giver name, one short line and reward. New readable `ReadableProp` joins
  the `readables` group; E opens the new `NoticeBoardUI`, which refreshes
  live from QuestService signals (accept, complete, reward, unlock, fail,
  reset). Accepting stays with the giver's dialogue. Nexus Central has no
  offered work and shows the empty-board state.
- **Eleven readable lore sources (one per hub):** new `LoreSourceData` schema
  and `game/data/lore_sources/*.tres` (notice, book, plaque, log, note;
  5-6 sentences each, real NPC/place/faction names, quest or faction ties).
  New autoload `LoreService` persists per-player read state through
  DictStore (`lore:read`) and loads both new families at boot. New
  `LoreUI` opens a source (marks read) or the Lore shelf with `[READ]` /
  `[UNREAD]` rows that reopen each source; the shelf is reachable from the
  Main Menu `Lore` row, the in-panel button and every readable prop.
- **Five more three-step chains (15 quests, 73 total):** Dark Highlands
  (Bran, `npc_highlands_gateward`), Root Camp (Deep Warden,
  `npc_deep_warden`), Verdant Shrine (Oren, `npc_jungle_shrine_keeper`),
  Golden Veldt (Sefa, `npc_savanna_veldt_herder`) and Frostpine Stela (Torv,
  `npc_taiga_stela_trapper`). Own-voice offer/reminder/turn-in nodes appended
  to the giver trees, real catalog-id targets, one reaction per step, exact
  one-time rewards, faction_human +25 on each final step. Each new giver's
  dialogue names its hub lore source, and the lore prose was aligned with
  the new objectives.
- **World placement:** `GlobeWorld` declares new `hub_readables` content
  family and mounts a `ReadableProp` for every surface hub record (zone seat
  law + authored `world_offset`); `GlobeUnderworld` mounts the Root Camp
  board and hearth note beside the Deep Warden. `GlobePlayer` includes
  `readables` in its nearest-interact prompt scan and E chain.
- **Graph/data:** `notice_boards.zone_id -> zones` and
  `lore_sources.{zone_id,quest_id,npc_id,faction_id}` edges declared.
  Relations: 60 families, 137 edges + 3 path edges + 1 deep edge (141),
  0 baselines, 104 leaves unchanged (the 22 new records have outgoing
  edges, so they are not graph orphans/leaves and need no manifest entry).
  Codex graph: 1559 records, 5213 edges, 104 orphans/leaves, 0 dangling;
  family hash `d4084775c7da514f8147e62b4efeff1b5b62b66c61850ee54c15690bdddf56d0`.
- **Receipts and frames:** new `test_world_boards_and_lore.gd` (boards,
  completeness, live updates, empty hub, lore prose/references/ties,
  read-state persistence across a fresh LoreService, shelf read/unread,
  readable props); `test_world_quests.gd` extends to all 8 chains / 24 quests
  and makes the XP assertion level-up aware; `test_world_quest_finding.gd`
  stands at the Sea giver before the nearest-first map pin cap check.
  New `probe_boards_lore_frames.gd` (31/0) saves 15 frames in gitignored
  `game/captures/agent/round24_frames/`; all 15 were viewed.
