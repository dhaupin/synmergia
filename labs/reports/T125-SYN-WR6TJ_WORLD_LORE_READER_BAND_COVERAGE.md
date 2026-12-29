# T125-SYN-WR6TJ -- world lane round 8: show place lore to the player and cover the standable bands

Task key: `T125-SYN-WR6TJ` (`task_ids.py next --lane SYN --offline`; absent
from latest `cairn` at `e2b588ee` before the push). Branch cut from `cairn` at
`e2b588ee` (data graph step 6, PR #426). No new art, no layout redesign, no new
HUD elements over the world, no gameplay numbers, no new zones.

## 1. The lore is now in front of the player

The authored `world_content.lore` rows from round 7 were only in the data and
Codex. Two existing surfaces now read the same records through DataService, so
the game and the Codex can never disagree:

- **Arrival readout (first arrival in a zone per session).**
  `SplashBanner` (the existing HUD zone card, already in `hud_layer.tscn`) now
  takes its title and line from `DataService.get_lore_for_zone`: the zone's
  `title` and its `first_sight` sentence over the existing splash render. The
  hardcoded `ZONE_LINES` map is gone. The card is raised once per zone per
  session (`_seen_zone`) instead of on an 8-second repeat guard; a second
  arrival in the same zone stays quiet, a new zone shows its own text.
- **Visit ledger.** `ZoneManager` keeps the session's walked-zone list per
  entity (`_session_zone_visits`, `note_zone_visit`, `visited_zone_ids`,
  `clear_session_visits`) and emits `player_first_entered_zone(player, zone)`
  on a zone's first arrival this session. The existing `player_entered_zone`
  signal is unchanged.
- **On-demand reader (Chronicle).** `ChronicleUI._add_places_section()`
  appends a "Places You Have Walked" section to the existing scroll: one
  `_add_section()` per visited zone in visit order, headed by its lore
  `title` with the five prose fields (`overview`, `people`, `first_sight`,
  `history`, `hook`) in full. It uses the existing section/label helpers
  (plain text, existing style); no new panel, tab or layout.
- **Data API.** `DataService.get_lore_for_zone`, `get_lore_for_band`,
  `get_lore_for_place` and `get_all_lore` all read the same `world_content`
  records the Codex mirror is built from.

## 2. Coverage: every standable region now resolves

`WorldContentData` lore rows gain `band_id`. A row is scoped to exactly one
place: a `zone_id` or a `band_id` (the other is empty), and its id is
`lore_<place_id>`. `lore_for_band()` resolves a band row; `_lore_refusal()`
refuses a row with both scopes set.

- **Moon (3 rows).** The moon had no `BiomeBand` records, so three band
  identity records were added: `game/data/biomes/biome_moon_regolith.tres`,
  `biome_moon_crater.tres`, `biome_moon_rim.tres` (`world_id = "moon"`). The
  three lore rows (`lore_biome_moon_regolith` "The Regolith",
  `lore_biome_moon_crater` "The Crater", `lore_biome_moon_rim` "The Rim") live
  on `world_content_moon.tres`. The surface table there still owns paint and
  scatter; the new records are the place identity the lore and graph wire to.
- **Underworld outer bands (5 rows).** `world_content_underworld.tres` already
  held the Root Camp zone row; it now also carries rows for the five outer
  bands: `biome_underworld_crag_ring` "The Crag Ring",
  `biome_underworld_dead_grove` "The Dead Grove",
  `biome_underworld_mycelium_field` "The Mycelium Field",
  `biome_underworld_stalagmite_runs` "The Stalagmite Runs" and
  `biome_underworld_odd_grasses` "The Dark Meadow". Each fills the same six
  prose fields; no band was left to share a parent's text or given filler.
- **Totals.** 19 existing zone rows untouched + 3 moon + 5 underworld outer =
  **27 lore rows**, one per standable region (16 `main`, 3 `moon`, 6
  `underworld`, 1 each arena record). `world_content_moon` goes 0 -> 3 rows.
- **Graph.** New curated edge `world_content.lore.band_id -> biomes` (nested,
  required) beside the round-7 `lore.zone_id -> zones`. Regenerated
  `relations.json`, `relation_families.gd`, baseline doc and the web mirror:
  59 families, 126 edges + 3 path edges = 129 rules, 1,432 records, 3,499
  walked edge values, 146 orphans (the new lore rows link `world_content:moon`
  out; `worlds:moon` gains the three moon band in-links), 2 check-first,
  55 leaves unchanged. tresridge lint sees 3,482 edges (17 path values walked
  only by the walker/Codex).

## 3. Receipt

- `test_world_lore_receipt.gd` now pins **27 rows** with per-record counts
  (`main` 16, `moon` 3, `underworld` 6, both arenas 1), zone pins plus 8 band
  pins, scope exclusivity, band wiring both ways (record resolves and
  `lore_for_band` returns the row), prose fields and voice, with negative
  controls for an invented zone and an invented band.
- New `test_world_lore_reader.gd` is the reader receipt:
  - every standable region resolves: all 19 zones + 3 moon bands + 5
    underworld bands = 27 unique rows, and an invented place resolves to none;
  - the real `SplashBanner` raises on first arrival in `zone_starter_plains`
    with that zone's lore title and first-sight line, does not raise again on
    a second arrival in the same zone this session, then raises for
    `zone_forest_meadow` with its own title and line;
  - the real `ChronicleUI`, opened after walking those two zones, lists
    "Places You Have Walked" with both titles and every prose string equal to
    the Codex mirror (`src/data/godot_data.json`) for both zones; an unwalked
    zone is not listed.
- Updated pinned receipts for the coverage/graph delta:
  `test_biome_bands` (8 bands), `test_story_splash` (lore-driven card),
  `test_data_graph_receipt` (129 rules, new edge hash), `test_data_graph_walker`
  (129), `scripts/test_codex_graph.mjs` (1,432 records / 3,499 edges / 146
  orphans / 2 check-first, new family and orphan hashes, moon incoming links,
  band-edge negative control).

## 4. Frames viewed

Rendered with Godot 4.7.2 under Xvfb + llvmpipe Vulkan at 1280x720 (the real
`SplashBanner` and `ChronicleUI` components against the default clear colour;
the world scene was not loaded behind them). Frame probe removed before
commit.

1. **Arrival readout** (`zone_starter_plains`): a dark veil over the zone
   splash render; gold kicker "ENTERING", the large white title "Meadowhaven",
   a short gold rule, then the first-sight line "The first thing a traveller
   sees is the grass bending all one way under the ridge wind, with wolf tracks
   and boar rootings written through it like a ledger." wrapped on two lines.
   It is the existing card; no new HUD element, no layout change.
2. **Almanac list**: the "The Concord Chronicle" panel (560x560) centred on
   screen, gold heading "Places You Have Walked", then the first entry:
   gold "Meadowhaven" followed by its five prose paragraphs; the scrollbar
   thumb sits near the top with more entries below (second visited zone).
3. **One full entry**: the same panel scrolled to start at "Meadowhaven":
   title, five paragraphs (overview, people, first sight, history, hook), rule,
   then the next section "The Skyward Concord". The full entry fits the scroll
   viewport (title top y=150, last line bottom y=562, view bottom y=624) and
   was completely visible in one frame.

## 5. Gates

- Godot import rc=0; smoke set 25/0; focused batch 16/16
  (`test_world_lore_receipt`, `test_world_lore_reader`, `test_story_splash`,
  `test_chronicle_panel`, `test_dialogue_ui_flow`, `test_dialog_flow_live`,
  `test_dialog_modal_panel`, `test_dialogue_npc_attribution`,
  `test_housing_plot`, `test_housing_persistence`, `test_housing_gaps`,
  `test_housing_door_furnishings`, `test_biome_bands`,
  `test_data_graph_receipt`, `test_data_graph_walker`,
  `test_world_copy_receipt`).
- `--lint-sets` OK (815 names, 868 runnable tests, 53 untriaged).
- `check_docs_links.py` OK (345 files); `task_ids.py check` OK (104 rows, max
  T125); `npm run sync:data` + `check:data` OK (59 categories, 1,432 records).
- tresridge 1.2.0 lint: 59 families, 1,432 records, 3,482 edges, 0 violations,
  0 warnings. `graph --against game/data/relations.json`: 0 added, 0 removed,
  0 changed, 1 not inferable, exit 0.
- `test:codex-graph` 11/0; `verify:codex` 18/0; `check:docs-graph` OK
  (59 families, 126 edges + 3 path edges, 5 baselines).

## 6. What world round 9 should be

1. **Band arrivals in the same readout.** The 27 rows resolve and are
   Codex-linked, but the arrival card and the "Places You Have Walked" ledger
   still key on zones only (the moon and the underworld outer bands are
   `BiomeBand` places, not `ZoneData`). Extend the visit ledger to standable
   band regions so a moon or underworld band arrival raises its own title and
   first-sight line and lands in the Chronicle list.
2. **Band lore prose pass.** The five underworld outer-band rows and three
   moon rows are this round's new copy; the old `BiomeBand.lore` strings on the
   underworld records still coexist as a second copy. Fold or point them at
   `world_content` so the Codex entry and the band record cannot disagree.
