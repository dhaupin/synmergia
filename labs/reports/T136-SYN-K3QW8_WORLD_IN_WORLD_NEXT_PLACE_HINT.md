# T136-SYN-K3QW8 -- world lane round 13: the arrival readout speaks the next-unwalked hint

Task key: `T136-SYN-K3QW8`. Branch cut from `cairn` at `8f762930` (data round 7,
PR #436; world round 12 is `31007a8b`). No new panel, no map layer, no new art,
no new zones, no copied lore prose, no new data model field.

## 1. The world speaks the shared hint

The arrival readout (`game/ui/components/splash_banner.gd`) now adds a
`NextUnwalkedHint` label under the card's first-sight line on both the zone
card (`show_zone`) and the band card (`show_band`). The label reads one helper:

- `SplashBanner.next_unwalked_hint_line()` asks `DataService.next_unwalked_hint()`
  with the local player's `ZoneManager.visited_place_ids()` list -- the same
  helper, the same visit ledger (`synmergia.visitedPlaces`) and the same
  authored place order the Chronicle and the Codex use.
- The card never carries its own copy of the wording. The sentence is
  `Next unwalked: <title>` or `Every place here is walked.`, word for word the
  Codex block and the Chronicle `NextUnwalkedHint` label.
- Boss cards pass no hint, so the line stays hidden on a boss intro. A bare
  banner with no services also hides it.

The data model did not need a new condition: the arrival readout already knows
when a zone or band arrival happened, and the shared helper answers the next
place from the ledger at that moment. No new `.tres` rows and no relation
changes.

## 2. Fresh save and all-walked states

- Fresh save (empty ledger): the helper returns `Next unwalked: Meadowhaven`,
  and the readout shows the same sentence on the first arrival card.
- All walked: the helper returns `Every place here is walked.`, with no empty
  title and no colon, and the band card shows it cleanly.
- Partial ledgers: after Meadowhaven is walked the next card reads
  `Next unwalked: Haven`; after every main zone is walked the card names the
  first moon band, `Next unwalked: The Regolith`.

## 3. Receipts

New focused test `game/tests/test_world_next_place_hint.gd` (pinned in
`scripts/testsets.conf` under `[world]` and `[ui]`) drives the real
`DataService`, `ZoneManager`, `PlayerManager`, a real player body and the real
`SplashBanner`:

1. An empty ledger gives `Next unwalked: Meadowhaven` through both the helper
   and `banner.next_unwalked_hint_line()`, and the banner source calls the
   shared `ds.next_unwalked_hint(visited)` helper.
2. A real zone arrival (`ZoneManager.entity_enter_zone`) raises the zone card
   with `NextUnwalkedHint == DataService.next_unwalked_hint(ledger)` (Haven),
   visible on the card.
3. A second zone arrival keeps the card hint equal to the helper for the new
   ledger (still Haven while the village centre is unwalked).
4. A band arrival raises the band card with its own first-sight line and the
   shared hint equal to the helper.
5. After every main zone is walked the card names `Next unwalked: The Regolith`.
6. An all-walked ledger shows `Every place here is walked.` on the band card,
   visible, with no colon.

The existing Chronicle and Codex agreement stays pinned by
`test_world_band_reactions.gd` and `scripts/test_codex_graph.mjs`; the banner
calls the same `DataService.next_unwalked_hint()` they read, so the in-game
line cannot drift from them.

## 4. Frames viewed

1. `.tmp/round13_frames/01_zone_card_next_unwalked.png`: real `SplashBanner`
   zone card over the real Meadowhaven art. Kicker `ENTERING`, title
   `Meadowhaven`, the authored first-sight line, and directly below it the
   muted line `Next unwalked: Haven`.
2. `.tmp/round13_frames/02_band_card_all_walked.png`: real `SplashBanner` band
   card on the plain card surface. Kicker `ENTERING`, title `The Crater`, the
   authored first-sight line, and below it the muted line
   `Every place here is walked.`

## 5. Gates

- `godot --headless --path game --import`: exit 0, 0 errors.
- Smoke (`scripts/godot_test_runner.sh`): 25 passed, 0 failed.
- Focused batch (21 tests, 4 jobs): 21 passed, 0 failed --
  `test_world_next_place_hint`, `test_world_band_reactions`,
  `test_world_lore_speakers`, `test_world_lore_reader`,
  `test_world_lore_receipt`, `test_world_band_arrivals`,
  `test_world_copy_receipt`, `test_biome_bands`, `test_story_splash`,
  `test_chronicle_panel`, `test_dialogue_ui_flow`, `test_dialog_flow_live`,
  `test_dialog_modal_panel`, `test_dialogue_npc_attribution`,
  `test_dialogue_weather_variants`, `test_ui_theme`, `test_ui_type_scale`,
  `test_ui_buttons`, `test_data_graph_receipt`, `test_data_graph_walker`,
  `test_dead_content_wiring`.
- `scripts/godot_test_runner.sh --lint-sets`: OK, 822 names declared, 875
  runnable tests on disk, 53 pinned.
- `python3 scripts/check_docs_links.py`: Markdown links OK (356 files).
- `python3 scripts/task_ids.py check`: task keys ok (106 rows, max T136).
- `npm run sync:data`: exit 0 (59 categories, 115 dialogue variants);
  `npm run check:data`: the web mirror is current (59 categories). The sync
  only rewrote `lastSyncedAt`, so `src/data/godot_data.json` was restored to
  keep the diff free of timestamp noise.
- `npm run test:codex-graph`: 14 passed, 0 failed. `npm run verify:codex`: 18
  passed, 0 failed. `npx tsc --noEmit`: exit 0.
- tresridge lint: 59 families, 1449 records, 3548 edges, 0 violations, 0
  warnings. tresridge graph `--against`: 0 added, 0 removed, 0 changed, 1 not
  inferable.
- `git diff --check`: clean.
