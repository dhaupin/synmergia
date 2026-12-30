# T159-SYN-T12QY -- World lane round 24: hub notice boards, readable lore and five more chains

Task key: `T159-SYN-T12QY`. Branch `freebuff/t159-syn-round24`, cut from
`cairn` at `6f1e60d6` (PR #471, round 23 merged).

One goal: a player arriving in a hub can see all the work available there in
one place, and the world tells its own story without a wiki.

## 1. What changed

### Notice boards (11 hubs)

- New schema `game/core/schemas/notice_board_data.gd` (`NoticeBoardData`:
  `id`, `display_name`, `zone_id`, `intro`, `mount_kind`, `world_offset`) and
  11 records in `game/data/notice_boards/*.tres`.
- New pure law `game/core/world/notice_board_law.gd`:
  - `entries_for(zone_id, player_id)` lists every quest `QuestService`
    reports as available whose giver stands in that zone (kind `offer`) and
    every held quest in state `COMPLETE` whose turn-in NPC stands there
    (kind `turn_in`), with quest title, giver display name, one short line
    (first sentence, capped at 118 chars) and a reward line built from the
    real gold/xp/item/faction reward fields.
  - `board_for_zone` resolves the record; `is_empty` names the empty state.
- New readable entity `game/entities/readable_prop.gd`: one `Node3D` kind
  for both notice boards and lore sources. Joins the `readables` group,
  exposes `get_interaction_prompt()` and `try_interact(player)`, and opens
  the right panel through `MenuManager.open_notice_board` /
  `open_lore_source`. Objects are built from primitives (timber board, or a
  stone plinth with a colour-keyed slab/book/log/plaque and a billboard
  title).
- New lazy panel `game/ui/components/notice_board_ui.gd` (`NoticeBoardUI`,
  registered in `MenuManager.LAZY_PANELS` as `notice_board`). It listens to
  `quest_accepted`, `quest_updated`, `quest_completed`, `quest_rewarded`,
  `quest_failed`, `quest_reset` and `quest_unlocked` and rebuilds its rows
  live while open. Rows carry `Available` / `Turn in` badges. The board does
  not accept or complete anything: the hint line says to ask the named giver,
  and accepting is still through the giver's dialogue.
- `GlobeWorld.CONTENT_MANIFEST` gains one family, `hub_readables`, built by
  `_build_hub_readables`; every surface board/lore record is mounted near
  its zone seat/bind point plus its authored `world_offset` using the
  existing `ZoneSpawner.planar_to_surface` seat law. `GlobeUnderworld` adds
  `_build_camp_readables`, mounting the Root Camp board and hearth note
  beside the Deep Warden on the camp shelf. `GlobePlayer` adds `readables`
  to the nearest-interact prompt group scan and a `_activate_nearby_readable`
  leg in the E chain before errands.

### Readable lore sources (11, one per hub)

- New schema `game/core/schemas/lore_source_data.gd` (`LoreSourceData`:
  `id`, `display_name`, `kind`, `zone_id`, `quest_id`, `npc_id`,
  `faction_id`, `body`, `world_offset`) and 11 records in
  `game/data/lore_sources/*.tres`: 3 plaques, 2 books, 2 logs, 2 notices/
  notes, plus one note and one book (see table in section 4).
- Every body is 5-6 sentences of in-world prose (3-8 required), 300-600
  characters, names real records, and has no placeholder or filler text.
  Ten tie to an existing quest via `quest_id`; Haven and Nexus tie to
  `faction_human` as well, and every record names its hub NPC. At least two
  (in fact all five round-24 chains) name their hub lore source in the
  giver's own dialogue, so board, reading and quest line up:
  - Bran's reminder names **Gateward's Cairn Plaque**.
  - The Deep Warden's offer names **A Note by the Camp Hearth**.
  - Oren's reminder names **Note Left at the Verdant Shrine**.
  - Sefa's offer names **Carving at the Golden Veldt Totem**.
  - Torv's reminder names **Torv's Winter Book**.
- New autoload `LoreService` (`game/core/services/lore_service.gd`, in
  `[autoload]` in `game/project.godot`) owns two things:
  - `_load_records()` at boot reads `DataService.get_all_notice_boards()`
    and `get_all_lore_sources()` (boot-reachable reader for both families);
  - per-player read state persisted through `DictStore` under `lore:read`
    as `{player_id: {source_id: true}}` (`is_read`, `mark_read`,
    `read_ids`, `read_count`, `reload_state`, `clear_read` for tests).
- New lazy panel `game/ui/components/lore_ui.gd` (`LoreUI`, registered as
  `lore`). Two views in one panel: the read view (`open_source` sets the
  title, kind, zone, full body and a green "Read. Recorded in your lore
  shelf (n of 11)." status; opening records read) and the shelf view
  (`show_shelf`) listing every source as `[READ]` or `[UNREAD]`, sorted by
  zone, with green read rows and a status count. Pressing a row opens that
  source; a button in the read view returns to the shelf.
- `MainMenuBar` gains a `Lore` row (no new hotkey, so the input-law pins stay
  untouched); `MenuManager` gains `open_notice_board`, `open_lore_source`
  and `open_lore_shelf` helpers plus panel storage/getters.

### Five more three-step chains (15 quests; 73 quests total, 10 chains)

All five follow the round-22/23 shape: giver-owned offer, reminder, and
turn-in nodes appended to the existing tree (old indices preserved), real
catalog-id objective targets, one reaction line per step, exact one-time
rewards, and `faction_human +25` on the final step plus a potion. Each chain's
giver is the placed NPC in that zone and lists the new quests in its quest
include.

| Zone | Giver (tree) | Step 1 | Step 2 | Step 3 (faction reward) |
|---|---|---|---|---|
| Dark Highlands (`zone_dark_highlands`) | Bran, the Gateward (`npc_highlands_gateward`, `highlands_gateward_talk`) | `quest_highlands_cairn_count`: KILL `wolf` x3, 60g/140xp | `quest_highlands_ember_iron`: COLLECT `res_iron_ore` x3, 70g/170xp | `quest_highlands_gate_oath`: TALK `npc_highlands_stair_keeper` x1, 95g/230xp + potion + `faction_human` +25 |
| Root Camp (`zone_deep_root_camp`) | Deep Warden (`npc_deep_warden`, `deep_warden_greeting`) | `quest_root_moss_light`: COLLECT `res_gloam_spore` x2, 65g/150xp | `quest_root_crab_count`: KILL `rust_root_crab` x2, 75g/175xp | `quest_root_thornhide_lip`: KILL `depths_thornhide` x1, 110g/260xp + potion + `faction_human` +25 |
| Verdant Shrine (`zone_biome_jungle_shrine`) | Oren, the Shrine Keeper (`npc_jungle_shrine_keeper`, `jungle_shrine_keeper_talk`) | `quest_shrine_outer_briars`: KILL `blight_lizard` x3, 60g/150xp | `quest_shrine_old_stone_moss`: COLLECT `res_mooncap` x2, 70g/170xp | `quest_shrine_pilgrim_word`: TALK `npc_meadowhaven_fieldward` x1, 100g/250xp + potion + `faction_human` +25 |
| Golden Veldt (`zone_biome_savanna_totem`) | Sefa, the Veldt Herder (`npc_savanna_veldt_herder`, `savanna_veldt_herder_talk`) | `quest_veldt_herd_guards`: KILL `mirage_hound` x3, 65g/150xp | `quest_veldt_cord_and_sinew`: COLLECT `res_kelp_fiber` x2, 75g/175xp | `quest_veldt_totem_watch`: KILL `tusker_sow` x1, 105g/255xp + potion + `faction_human` +25 |
| Frostpine Stela (`zone_biome_taiga_stela`) | Torv, the Stela Trapper (`npc_taiga_stela_trapper`, `taiga_stela_trapper_talk`) | `quest_stela_owl_count`: KILL `shrike_owl` x3, 70g/160xp | `quest_stela_trap_timber`: COLLECT `res_timber` x2, 80g/185xp | `quest_stela_snowline_word`: TALK `npc_gloamwood_woodcutter` x1, 115g/270xp + potion + `faction_human` +25 |

Objective targets were checked against the real catalog before authoring:
`wolf` (starter plains spawn table / `loot_wolf`), `res_iron_ore`
(`loot_gloam_litter`/`loot_pan_dust`/`loot_slime`), `npc_highlands_stair_keeper`,
`res_gloam_spore` (`loot_bloom_corruption`), `rust_root_crab`
(`spawn_bloom_touched`/`spawn_sunken_vault`), `depths_thornhide`
(`spawn_forest_depths`), `blight_lizard` (`spawn_bloom_touched`),
`res_mooncap` (`loot_bloom_corruption`/`loot_gloam_litter`/...),
`npc_meadowhaven_fieldward`, `mirage_hound` (`spawn_sun_pans`),
`res_kelp_fiber` (`loot_coast_bounty`/`loot_sunken_salvage`), `tusker_sow`
(`spawn_starter_plains`), `shrike_owl` (`spawn_bloom_touched`), `res_timber`
(`loot_meadow_litter`), `npc_gloamwood_woodcutter`. Earlier draft targets
without a real spawn table or loot source (bandit, rootmaw brute,
sporebound matriarch, troll elite, hemp cord, sinew thread) were rewritten
to real catalog ids, and the generated lore prose was updated to match.

### Data graph, pins, generated data

- `scripts/gen-relations.mjs`: declared `notice_boards.zone_id -> zones` and
  `lore_sources.zone_id/quest_id/npc_id/faction_id`; no new `LEAVES` entries
  were needed (see section 6).
- Relations: **60 families, 137 edges + 3 path edges + 1 deep edge = 141
  edges**, 0 baselines, **104 declared leaves** (unchanged).
- Generated: `game/data/relations.json`, `game/data/leaf_manifest.json`
  (104 leaves unchanged), `game/core/data/relation_families.gd`,
  `labs/data-authoring-baseline.md` sections 2 and 4, and
  `src/data/godot_data.json` via `npm run sync:data`.
- Pins updated: `test_data_graph_receipt.gd` (FAMILY_COUNT 60, EDGE_COUNT
  141, family hash `efae8e4e...`, edge hash `d2ea2845...`);
  `test_data_graph_walker.gd` (60 families, 141 edges);
  `scripts/test_codex_graph.mjs` (totals 60 / 1559 / 5213 / 104, family hash
  `d4084775...`, wolf panel hash and incoming quest list, baseline doc family
  count 60).
- Codex graph: **60 families, 1559 records, 5213 edges, 104 orphans /
  104 leaves, 0 check-first, 0 dangling, 0 baselines**. `verify:codex`
  19/0. `check:data` OK (104/104 leaves reachable from boot).

## 2. Real counts

| Count | Value |
|---|---|
| Zones with a notice board | **11** (every zone with NPCs; all 11 have a read dialog panel) |
| Lore sources | **11** (one per board hub; 10 quest-tied, 2 faction-tied, all NPC-tied) |
| Board entries for a fresh player | **29** across 10 hubs (Haven 18, Root Camp 2, Sundered Sea 2, seven hubs 1 each, Nexus Central 0 = empty state) |
| Three-step chains | **10** total: 5 existing (rounds 22-23) + **5 new** (round 24) |
| Quest records | **73** total (15 added this round; 30 of the 73 are chain steps) |
| Graph families | **60** (2 new: `notice_boards`, `lore_sources`) |
| Graph records | **1559** (1522 + 11 boards + 11 lore sources + 15 quests) |
| Graph edges | **5213 Codex edges** (141 declaration rows: 137 edges + 3 path + 1 deep) |
| Leaf manifest | **104** (unchanged; no new orphan leaves) |

## 3. Frames

Probe: `game/tests/probe_boards_lore_frames.gd` (31 ok, 0 failed), mounted the
real `NoticeBoardUI`, `LoreUI` and `DialogUI` over the real `DataService`,
`QuestService`, `LoreService` and `DialogService` on a 1280x720 Xvfb +
lavapipe Vulkan render. Frames are written to the gitignored
`game/captures/agent/round24_frames/` (not committed). I opened every frame
listed below in the image reader:

| Frame file | Viewed | What it shows |
|---|---|---|
| `round24_board_haven.png` | Yes | Haven Notice Board, 18 offers; header, intro, first rows: "A Fitting for the Still" (General Merchant, 35 gold/45 xp), "The Missing Ledger Line", "Drink and Stand", "Herb Gathering", "The Mooncap Beds" partially cut by the scroll edge; scrollbar present; hint line at foot. |
| `round24_board_meadowhaven.png` | Yes | Meadowhaven Notice Board, 1 offer: "Walk the Treeline", Giver Maren, the Fieldward, line and "Reward: 25 gold, 40 xp". |
| `round24_board_gloamwood.png` | Yes | Gloamwood Meadow Notice Board, 1 offer: "Tusks at the Treeline", Giver Edda, the Woodcutter, 40 gold/120 xp. |
| `round24_board_gull_island.png` | Yes | Gull Island Notice Board, 1 offer: "Gulls on the Cliff Face", Giver Nessa, the Cairn Watcher, 45 gold/120 xp. |
| `round24_board_sundered_sea.png` | Yes | Sundered Sea Notice Board, 2 offers: "Word for the Salvor" (Corwin, the Wreck Diver, 55 gold/160 xp) and "Freight from the Wreck" (Mag the Salvor, 120 gold/150 xp). |
| `round24_board_nexus_central.png` | Yes | **Empty-board confirmation:** Nexus Central Notice Board with intro and "No work is posted here right now.", no rows. |
| `round24_board_dark_highlands.png` | Yes | Dark Highlands Notice Board, 1 offer: "Wolves at the Ash Cairns", Giver Bran, the Gateward, 60 gold/140 xp. |
| `round24_board_verdant_shrine.png` | Yes | Verdant Shrine Notice Board, 1 offer: "Briars in the Outer Court", Giver Oren, the Shrine Keeper, 60 gold/150 xp. |
| `round24_board_golden_veldt.png` | Yes | Golden Veldt Notice Board, 1 offer: "Hounds at the Grass Edge", Giver Sefa, the Veldt Herder, 65 gold/150 xp. |
| `round24_board_frostpine_stela.png` | Yes | Frostpine Stela Notice Board, 1 offer: "Shrikes Over the Lower Stands", Giver Torv, the Stela Trapper, 70 gold/160 xp. |
| `round24_board_root_camp.png` | Yes | Root Camp Notice Board, 2 offers: "Glow for the Hearth" and "Listen to the Deep", both Giver Deep Warden. |
| `round24_lore_panel.png` | Yes | Lore panel open on "Notice from the Hull Keeper" (Notice - Haven), full prose paragraph, green "Read. Recorded in your lore shelf (1 of 11).", and the "Open Lore Shelf (read and unread)" button. |
| `round24_lore_shelf.png` | Yes | Lore Shelf: "Lore sources read: 3 of 11.", scrollable rows each prefixed `[UNREAD]` or `[READ]`; green read rows: Gateward's Cairn Plaque (Dark Highlands), Maren's Field Notes (Meadowhaven), Notice from the Hull Keeper (Haven); all others grey `[UNREAD]`. |
| `round24_highlands_offer.png` | Yes | Real DialogUI, Highlands Gateward: offer text "Wolves are pulling down the ash cairns..." with choices "I will drive the wolves off the cairn road.", "The road is clear.", "Back." |
| `round24_highlands_turnin.png` | Yes | Same DialogUI after step 1 is COMPLETE and the turn-in choice selected: reaction text "The road is quiet again. The cairns stand where the clans left them. The old gate bars have rusted thin..." and the next offer choices "I will gather the iron ore." / "I have the iron." / "Back." |

## 4. Boards by zone

Board rules: rows are every quest on offer in the zone plus any held quest
whose objectives are COMPLETE and whose turn-in NPC is in the zone. A fresh
player sees the offers below; the Haven frame's scroll shows only the first
five rows of its 18.

| Hub (zone) | Board record / title | Offers fresh | Listed work (giver - title - reward) |
|---|---|---|---|
| Haven (`zone_village_center`) | `notice_board_haven` / Haven Notice Board | 18 | General Merchant - A Fitting for the Still (35g/45xp), The Missing Ledger Line (80g/90xp); Herbalist - Drink and Stand (35g/50xp), Herb Gathering (50g/80xp), The Mooncap Beds (40g/90xp); Tamsin, the Hull Keeper - A Word at the Forge (25g/40xp); Village Elder - A Steadier Hand, Hold the Waking Stone, Marked by the Concord, Prove Yourself, The Awakening, The Seed-Carrier's Road, Watch the Sky, Wings Over Haven, Wolf Hunt; Village Smithy - Meet the People Doing the Work, The Copper Seam; Warden Trainer - The Drill Yard |
| Meadowhaven (`zone_starter_plains`) | `notice_board_meadowhaven` / Meadowhaven Notice Board | 1 | Maren, the Fieldward - Walk the Treeline (25g/40xp) |
| Gloamwood Meadow (`zone_forest_meadow`) | `notice_board_gloamwood` / Gloamwood Meadow Notice Board | 1 | Edda, the Woodcutter - Tusks at the Treeline (40g/120xp) |
| Gull Island (`zone_gull_island`) | `notice_board_gull_island` / Gull Island Notice Board | 1 | Nessa, the Cairn Watcher - Gulls on the Cliff Face (45g/120xp) |
| Sundered Sea (`zone_sundered_sea`) | `notice_board_sundered_sea` / Sundered Sea Notice Board | 2 | Corwin, the Wreck Diver - Word for the Salvor (55g/160xp); Mag the Salvor - Freight from the Wreck (120g/150xp) |
| Nexus Central (`zone_nexus_central`) | `notice_board_nexus_central` / Nexus Central Notice Board | **0** | None; empty-board state confirmed in frame |
| Dark Highlands (`zone_dark_highlands`) | `notice_board_dark_highlands` / Dark Highlands Notice Board | 1 | Bran, the Gateward - Wolves at the Ash Cairns (60g/140xp) |
| Verdant Shrine (`zone_biome_jungle_shrine`) | `notice_board_jungle_shrine` / Verdant Shrine Notice Board | 1 | Oren, the Shrine Keeper - Briars in the Outer Court (60g/150xp) |
| Golden Veldt (`zone_biome_savanna_totem`) | `notice_board_savanna_totem` / Golden Veldt Notice Board | 1 | Sefa, the Veldt Herder - Hounds at the Grass Edge (65g/150xp) |
| Frostpine Stela (`zone_biome_taiga_stela`) | `notice_board_taiga_stela` / Frostpine Stela Notice Board | 1 | Torv, the Stela Trapper - Shrikes Over the Lower Stands (70g/160xp) |
| Root Camp (`zone_deep_root_camp`) | `notice_board_root_camp` / Root Camp Notice Board | 2 | Deep Warden - Glow for the Hearth (65g/150xp), Listen to the Deep (60g/120xp) |

## 5. Lore sources by hub

| Hub (zone) | Source record / title | Kind | Names in the prose | Tie |
|---|---|---|---|---|
| Haven (`zone_village_center`) | `lore_haven_hull_notice` / Notice from the Hull Keeper | notice | Tamsin, the Hull Keeper; Haven; the old hull; Human Alliance; Smithy forge; wolf pack | `quest_haven_rib_line` + `faction_human` |
| Meadowhaven (`zone_starter_plains`) | `lore_meadowhaven_field_notes` / Maren's Field Notes | book | Maren, the Fieldward; Meadowhaven; moonpetal beds; Herbalist in Haven; field hoppers; Gloamwood mist | `quest_meadow_moonpetal` |
| Gloamwood Meadow (`zone_forest_meadow`) | `lore_gloamwood_woodcutter_log` / Edda's Cutting Log | log | Edda, the Woodcutter; Gloamwood ferns; thistle boars; iron seam | `quest_gloam_boar_cull` |
| Gull Island (`zone_gull_island`) | `lore_gull_island_cairn_plaque` / The Highest Cairn Plaque | plaque | Skyward Concord; Gull Island; Nessa, the Cairn Watcher; nestmaw | `quest_gull_nest_break` |
| Sundered Sea (`zone_sundered_sea`) | `lore_sundered_sea_wreck_log` / Log of the Broken Keel | log | Broken Keel; Sundered Sea; Mag the Salvor; Corwin, the Wreck Diver; tidecursed swimmers | `quest_sea_wreck_word` |
| Nexus Central (`zone_nexus_central`) | `lore_nexus_central_pillar` / Concord Pillar Inscription | plaque | Concord Herald; Nexus Central; old Convergence; Human Alliance crafters; Synthetic salvagers | `faction_human` (no quest tie) |
| Dark Highlands (`zone_dark_highlands`) | `lore_dark_highlands_gate_plaque` / Gateward's Cairn Plaque | plaque | Bran, the Gateward; old Convergence gate; cairn road; Akkan clans; ash cairns; Ysolde, the Stair Keeper; High Tarn; wolves | `quest_highlands_cairn_count` |
| Verdant Shrine (`zone_biome_jungle_shrine`) | `lore_jungle_shrine_note` / Note Left at the Verdant Shrine | note | Oren, the Shrine Keeper; Verdant Shrine; blight lizards; outer court; mooncap; old wall | `quest_shrine_outer_briars` |
| Golden Veldt (`zone_biome_savanna_totem`) | `lore_savanna_totem_carving` / Carving at the Golden Veldt Totem | plaque | Golden Veldt Totem; Sefa, the Veldt Herder; mirage hounds; Sundered Sea kelp fiber; Concord | `quest_veldt_herd_guards` |
| Frostpine Stela (`zone_biome_taiga_stela`) | `lore_taiga_stela_book` / Torv's Winter Book | book | Torv, the Stela Trapper; Frostpine Stela; shrike owls; trap timber; Home Ring | `quest_stela_owl_count` |
| Root Camp (`zone_deep_root_camp`) | `lore_root_camp_hearth_note` / A Note by the Camp Hearth | note | Deep Warden; The Root Camp; Deep Root; the Bloom; glow spores; the Ascent | `quest_listen_to_the_deep` |

## 6. Leaves and manifest

`scripts/check_leaf_manifest.mjs` defines a leaf as a runtime-config record
with **no graph edge** and a named code reader. The 22 new records all carry
outgoing edges (`notice_boards.zone_id -> zones`; `lore_sources.zone_id ->
zones`, optional `quest_id -> quests`, `npc_id -> npc`, `faction_id ->
factions`), so they are linked records, not graph orphans/leaves. They need
no manifest entry; `leaf_manifest.json` and `LEAVES` stay at 104 (the guard
passes: 104 manifest leaves, 104 declared leaves, 104 graph orphans, every
reader file/symbol boot-reachable). `LoreService._load_records` is still the
boot reader for both new catalog families.

## 7. Tests and gates

Receipts:

- **New `game/tests/test_world_boards_and_lore.gd`** (in `[world]` in
  `scripts/testsets.conf`): all 11 boards exist for all 11 NPC zones; every
  board entry resolves to a real quest, a real giver standing in that zone,
  a short line and a reward line; every available quest in a zone is listed
  (completeness); Nexus Central is empty; opening a board shows rows and no
  empty label; accepting, completing through the real blacksmith dialogue,
  and turning in update the open board live; every lore source has 3-8
  sentences / 80+ chars / no filler and names a referenced real
  NPC/quest/faction record; at least two sources and all five new chain
  giver trees name their hub lore source; opening a source marks it read,
  survives `reload_state()` and a fresh `LoreService` instance; the shelf
  shows 1 read / 10 unread, pressing an unread row reads it and updates the
  shelf to 2 READ; readable props join `readables`, give `[E]` prompts and
  fail soft without the UI door.
- **`game/tests/test_world_quests.gd`** extended from 3 chains / 9 quests to
  **8 chains / 24 quests**. Its generic receipt now cards all 15 new quest
  records (dialogue GIVE/COMPLETE nodes, real targets, rewards, faction) and
  drives all 8 chains live: accept via dialogue, partial progress, reload,
  completion reaction notification, pay once, faction + item, refusal of a
  second turn-in. The XP assertion was made level-up aware (round 24 pushes
  the probe across level boundaries; it now checks the exact expected level
  and folded experience through `LevelCurve` instead of a raw difference).
  The loot-table scan was extended to real tables for the new collection
  items (`loot_bloom_corruption`, `loot_coast_bounty`,
  `loot_sunken_salvage`). No assertion was removed or skipped.
- **`game/tests/test_world_quest_finding.gd`**: one setup change — the probe
  body is moved to the Sea giver's position before checking the map's Sea
  offer pin, because the map caps pins nearest-first (`MAX_PINS = 12`) and
  the world now has five more hub givers with offers. All original
  assertions stay.
- **`test_data_graph_receipt.gd` / `test_data_graph_walker.gd`** pins
  updated to 60 families / 141 edges with the new hashes;
  `scripts/test_codex_graph.mjs` pins updated for 60 / 1559 / 5213 / 104 and
  the wolf panel's new incoming quest.

Gate results (run before the PR):

- `godot --headless --path game --import`: exit 0.
- `sh scripts/godot_test_runner.sh --set smoke -j 4`: 25 passed, 0 failed.
- Focused tests (`test_world_quests`, `test_world_boards_and_lore`,
  `test_world_quest_finding`, `test_data_graph_receipt`,
  `test_data_graph_walker`, `test_panel_openers`, `-j 4`): 6 passed, 0 failed.
- `npm run check:data`: OK (104 manifest / 104 declared / 104 graph
  orphans, readers reachable; web mirror current, 60 categories read).
- `npm run sync:data`: OK (60 categories, includes `lore_sources: 11`,
  `notice_boards: 11`, `quests: 73`).
- `npm run test:codex-graph`: 17 passed, 0 failed.
- `npm run verify:codex`: 19 passed, 0 failed.
- `tresridge lint game/data --decl game/data/relations.json`: 60 families,
  1559 records, 5131 edges, 0 violations, 0 warnings.
- `tresridge graph game/data --against /tmp/relations_base_r23.json`:
  5 added (`notice_boards.zone_id`, four `lore_sources.*`), 0 removed,
  0 changed, 1 not inferable.
- `npx tsc --noEmit`: clean.
- `npm run check:docs-graph`: OK (60 families, 137 edges + 3 path + 1 deep).
- `python3 scripts/check_docs_links.py`: Markdown links OK (423 files).
- `python3 scripts/task_ids.py check`: task keys ok (114 rows, max T159).
- `sh scripts/godot_test_runner.sh --lint-sets`: OK (839 names declared,
  895 runnable tests on disk, 56 pinned untriaged; new
  `probe_boards_lore_frames` pinned as a pixel receipt).
- Web export pack (`--export-pack "Web Default"`): DONE (pack removed after).
- CI shard guards followed up: the 15 new quests use `max_level = 10` (the
  level-curve content gate), the board row gap uses `UIStyles.space("xs")`,
  the two new `get_zone` call sites are judged in `scripts/zone_call_sites.txt`,
  the new panels are surveyed in `test_panel_a11y.gd`, and
  `test_world_copy_receipt.gd` pins the Deep Warden tree at 21 nodes. The
  focused guard rerun (`test_level_curve`, `test_ui_theme`,
  `test_zone_call_sites`, `test_world_copy_receipt`, `test_panel_a11y`,
  `test_room_afk_damage`) passed 6/0, and `test_room_afk_damage` passed six
  consecutive standalone reruns.

## 8. Honest limits and what a human should check

What was **not** verified here:

- **In-world readable props were not viewed in a running globe.** Frames
  above are UI panels and dialogue overlays on a stand-in backdrop. The
  `ReadableProp` primitive model, its prompt/HUD text, its distance, and its
  placement relative to zone bind points/roads/structures (surface) and the
  Root Camp shelf (underworld) have not been looked at in the live client.
  The E-chain hook is compiled and covered only by the prop unit assertions,
  not by walking to a prop in a live scene.
- **No audio** was added or heard this round.
- **The Main Menu `Lore` row** and the `LoreUI`/`NoticeBoardUI` panels were
  rendered standalone through the real panel scripts, not inside a booted
  HUD/MenuManager; the `open_notice_board`/`open_lore_source`/`open_lore_shelf`
  helpers and their menu stack/back-button interplay were not exercised in a
  running client.
- **Touch/controller** navigation of the new panels was not tested.
- **Nexus Central is intentionally empty** (no NPC there offers work); its
  board shows "No work is posted here right now." Confirm that is the hub
  you want as the empty-board example rather than adding a quest there.
- **Board entries are offers only for a fresh player**: deeper chain steps
  appear only as they unlock; the frame table lists fresh-player offers.
- **`test_world_quest_finding.gd`** needed the Sea-giver positioning helper
  because the map pin cap is nearest-first; no quest pin logic or cap was
  changed.

What dhaupin should check in a running client:

1. Walk up to the Haven board (near the plaza) and confirm the prompt appears
   and E opens the board; accept "A Word at the Forge" from Tamsin and watch
   the board drop the row; finish the talk step and confirm it becomes a
   "Turn in" row; turn in and watch it disappear.
2. Check the other hubs' boards in place (Meadowhaven, Gloamwood, Gull Island,
   Sundered Sea, Dark Highlands, Verdant Shrine, Golden Veldt, Frostpine
   Stela, Root Camp) and confirm each prop stands clear of the bind point,
   road and nearby NPCs; confirm Nexus Central's board reads empty.
3. Read a lore notice/plaque/book/log/note in each hub; confirm the panel
   text is legible at desktop and phone sizes, close it, reopen the Lore row
   from the main menu and confirm `[READ]`/`[UNREAD]` survives a relog.
4. Run the five new chains start to finish: Bran (Dark Highlands), Deep
   Warden (Root Camp), Oren (Verdant Shrine), Sefa (Golden Veldt), Torv
   (Frostpine Stela); confirm offer/reminder/turn-in lines play in the
   giver's voice, the lore source is named in dialogue, each final step pays
   the potion and `faction_human +25`, and the second turn-in is refused.
5. Sanity-check the root camp readable props in the underworld and the
   surface prop primitive look (board posts, plinth/slab): they are new
   placeholder-quality geometry and may need art polish later.
