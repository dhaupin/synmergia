# T126-SYN-YHC3P -- world lane round 9: band arrivals, one copy of band prose, and lore-aware speakers

Task key: `T126-SYN-YHC3P` (`task_ids.py next --lane SYN --offline`; absent
from latest `cairn` at `22bbbc9d` before the push). Branch cut from `cairn` at
`22bbbc9d` (round 8, PR #427). No new art, no new HUD element, no layout
redesign, no new zones, no gameplay numbers.

## 1. Band arrivals in the visit ledger and arrival card

- **One place ledger.** `ZoneManager._session_zone_visits` now holds every
  standable place id (zone ids and band ids). New `note_place_visit` and
  `visited_place_ids`; `note_zone_visit` and `visited_zone_ids` remain as
  back-compat aliases. New signal `player_first_entered_band(player, band_id)`
  fires on a band's first arrival for a player this session.
- **Band law read from the real world.** `MoonProvider.band_id(dir)` names
  `biome_moon_<name>` from the moon's own biome row (`regolith`/`crater`/`rim`);
  `GlobeMoon.band_id_at(global_pos)` reads it by direction.
  `GlobeUnderworld` records every placed band seat in `_band_seats`,
  `band_id_at(global_pos)` names the band whose placed seat is within
  `BAND_REACH_M` (9 m), and `band_seat_positions(band_id)` exposes seats to
  tests and probes. The camp itself claims no band.
- **Guards.** `ZoneManager.band_id_under` only answers for a player body that
  is off-world per `ScopeService`, inside the matching `world_root_<world>`
  group node, not in a room/spectate scope, and whose `world_id` (when
  present) agrees with the scope. `_poll_band_arrivals` additionally skips
  while a loading cover is up (boot overlay or `LoadingUI.instance`), so a band
  crossed only in a loading step or a tunnel/transit never fires.
- **Arrival card.** `SplashBanner.show_band(band_id)` raises the same card
  from the band's own `world_content` lore row (`title` + `first_sight`),
  kind `"band"`, once per place per session (`_seen_zone` shared by zones and
  bands). Bands have no painted splash render, so the band card stands on the
  plain palette card surface (`Panel` with the standard gold-bordered panel
  style) instead of borrowing another place's art.
- **Chronicle.** `ChronicleUI._add_places_section()` reads
  `visited_place_ids` and `get_lore_for_place`, so a walked moon or underworld
  band appears in "Places You Have Walked" with its own lore text, in visit
  order with zones.

## 2. One copy of band prose

- Removed the `@export_multiline var lore` field from
  `game/core/schemas/biome_band.gd` and the `lore = "..."` line from all 8
  band records (`biome_moon_{regolith,crater,rim}.tres`,
  `biome_underworld_{crag_ring,dead_grove,mycelium_field,stalagmite_runs,odd_grasses}.tres`).
  The schema carries a migration note pointing at the `world_content` lore rows.
- Folded the player-facing facts from the old underworld band strings into
  their existing `world_content_underworld.tres` rows (12 slabs and the
  one-in-three veins plus the two-gate swerve in the Crag Ring; seven trunks,
  no light feeding leaves and the Warden's bare-fork preference in the Dead
  Grove; nine cap clumps and walk-over paint in the Mycelium Field; fourteen
  sheltered spikes and the climber's wall in the Stalagmite Runs; the
  needle-thin, walk-through meadow in the Dark Meadow). No developer-facing
  meta ("PropCollider law", "band identity record") was copied into player
  prose. The moon band strings were identity notes whose player-facing facts
  were already stated in their moon lore rows.
- No code or test read `BiomeBand.lore`; no reader was left behind.

## 3. Lore-aware speakers

Four existing speakers, one per chosen zone, gained one conditional variant
row each:

| Zone | Speaker | Dialogue tree / node | Detail drawn from overview |
|---|---|---|---|
| `zone_village_center` | Village Elder | `village_elder_greeting` node 4 | "a village built inside the colossal fallen limb of an old machine" |
| `zone_deep_root_camp` | Deep Warden | `deep_warden_greeting` node 4 | "a strata-lit shelf deep in the underworld" |
| `zone_nexus_central` | Concord Herald | `concord_herald_intro` node 3 | "the dormant machine capital" |
| `zone_sundered_sea` | Mag | `sundered_salvor_talk` node 3 | "the strait the sundered world remembers" |

- `DialogueVariantData` gains an optional `lore_zone` condition and
  `resolved_text(lore_detail)`. Rows carry `{lore_detail}` in `text`; they do
  not contain the detail itself.
- `DataService.get_lore_detail(place_id)` takes the first clause of the
  place's own `overview` (cut at the first sentence/comma/semicolon/dash at
  20+ chars, trailing period trimmed, first letter lowercased).
- `DialogService._local_place_id()` reads the local player's zone from
  `ZoneManager` (with `set_local_place_override` as the test/tool seam), and
  `_weather_variant_text` passes it into `applies_to` and fills the chosen
  lore row's placeholder from that zone's row at runtime. Lore rows sit at
  priority 0, below the existing weather/deed rows, so weather still wins
  where both match. Outside the zone the authored base line returns.
- New curated graph edge `dialogue_variants.lore_zone -> zones` (ref,
  optional); `relations.json`, `relation_families.gd`, baseline doc and web
  mirror regenerated: 59 families, 127 edges + 3 path edges, 1,436 records,
  3,507 walked edge values, 146 orphans, 2 check-first, 55 leaves; tresridge
  lint sees 3,490 edges (17 path values walked only by the walker/Codex).

## 4. Receipt

- New `test_world_band_arrivals` (27 checks) boots the real `globe_moon.tscn`
  and `globe_underworld.tscn`: the real provider/globes resolve all 3 moon and
  5 underworld bands and the camp claims none; entering the moon landing Rim
  band raises the real `SplashBanner` with "The Rim" and its first-sight line
  on the plain card surface; a second poll does not re-raise; a band crossed
  under a visible loading cover raises nothing and enters no ledger; stale
  moon coordinates back on the main world raise nothing; the crater and
  regolith moon bands and all five underworld bands each raise their own card
  once; the ledger holds all 8 bands once in visit order; the real
  `ChronicleUI` lists all 8 band titles and the lore text under "Places You
  Have Walked".
- New `test_world_lore_speakers` (6 checks) pins the 4 lore rows, one per
  zone, proves each detail is drawn from the zone's overview and absent from
  the row template, walks each speaker's real dialogue node with the local
  player claimed by the real `ZoneManager`, checks the resolved line carries
  the zone detail in the speaker's voice, and checks the authored base line
  returns outside the zone.
- Updated `test_dialogue_weather_variants` (PINS for 4 new rows, lore_zone
  validation and condition legs), `test_world_copy_receipt` (99 rows, new
  band/event/split counts), `test_data_graph_receipt` (130 rules, new edge
  hash), `test_data_graph_walker` (130), `scripts/test_codex_graph.mjs`
  (1,436 records / 3,507 edges, new family hash); `test_world_lore_receipt`,
  `test_world_lore_reader`, `test_biome_bands`, `test_story_splash` and the
  dialogue/housing/chronicle set were run green.
- `scripts/testsets.conf` adds both new tests to the `world` and `ui` sets.

## 5. Frames viewed

Rendered with Godot 4.7.2 under Xvfb + llvmpipe Vulkan at 1280x720 (the real
`SplashBanner`, `ChronicleUI` and `DialogUI` components on the palette
background; the 3D world was not loaded behind them). Probe removed before
commit.

1. **Moon band arrival card.** A gold-bordered dark card centred on the
   canvas, kicker "ENTERING" in gold, large white title "The Rim", short gold
   rule, then the first-sight line "The ground brightens underfoot as you
   climb, pale stone scattered loose and shining, and the dark bowl opens
   below you all at once." on one line. No painted render: the plain card
   surface is clearly a card, not a blank screen.
2. **Chronicle with band entries.** The "The Concord Chronicle" panel scrolled
   to "Places You Have Walked": gold heading, then gold "The Rim" with its
   five paragraphs (overview, people, first sight, history, hook) and the gold
   next title "The Crag Ring" with its new overview beginning "A ring of
   twelve leaning stone slabs dropped around the Root Camp...". The scrollbar
   thumb shows more below.
3. **Lore-aware speaker in the dialogue panel.** The bottom-anchored gold
   dialog panel with the Village Elder's icon and name, and the line "The
   record of this village says it plainly: a village built inside the
   colossal fallen limb of an old machine. We only keep it standing." with
   the usual two choices below.

## 6. Gates

- Godot import rc=0; smoke 25/0; focused batch 19/19
  (`test_world_lore_receipt`, `test_world_lore_reader`,
  `test_world_band_arrivals`, `test_world_lore_speakers`,
  `test_world_copy_receipt`, `test_biome_bands`, `test_story_splash`,
  `test_chronicle_panel`, `test_dialogue_ui_flow`, `test_dialog_flow_live`,
  `test_dialog_modal_panel`, `test_dialogue_npc_attribution`,
  `test_dialogue_weather_variants`, `test_housing_plot`,
  `test_housing_persistence`, `test_housing_gaps`,
  `test_housing_door_furnishings`, `test_data_graph_receipt`,
  `test_data_graph_walker`).
- `--lint-sets` OK (817 names declared, 870 runnable tests, 53 untriaged).
- `check_docs_links.py` OK (346 files before this report);
  `task_ids.py check` OK (104 rows, max T126 after this row).
- `npm run sync:data` + `check:data` OK (59 categories);
  `test:codex-graph` 11/0; `verify:codex` 18/0; `check:docs-graph` OK
  (sections 2 and 4 match).
- tresridge 1.2.0 lint: 59 families, 1,436 records, 3,490 edges, 0 violations,
  0 warnings. `graph --against game/data/relations.json`: 0 added, 0 removed,
  0 changed, 1 not inferable, exit 0. `gen-relations` reproduces
  `relations.json` (diff 0).

## 7. What world round 10 should be

**Let the lore answer a walk further: band-aware conversation and Codex
discovery.** Round 9 makes four fixed zone speakers quote their own row. Round
10 should make the world notice where the player has just been: a speaker's
conditional line can also key on the last band in the shared visit ledger
(e.g. a Deep Warden line after the player has walked the Crag Ring, a Haven
elder line after the moon Rim), with the same runtime `{lore_detail}` reader
and no copied text. Pair it with a small "seen" mark on walked band/zone lore
rows in the Codex/Chronicle so discovery and reading share one ledger, and add
the matching receipt (line present only after the band visit, absent before;
seen mark appears once and survives a repeat walk). Keep it to a handful of
reactive lines and one discovery mark, no new panel or map layer.
