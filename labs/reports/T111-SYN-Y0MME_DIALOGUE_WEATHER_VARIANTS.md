# T111-SYN-Y0MME -- world lane round 2: weather-aware NPC dialogue variants

Task key: `T111-SYN-Y0MME` (`task_ids.py next --lane SYN --offline`; absent
from `origin/cairn` at `e67d507a` before the push). Second World-lane round:
NPC dialogue that changes with the current weather band instead of one flat
line. Data-driven through a new variant table; writers add lines by adding a
`.tres`, no code change.

## 1. What exists and what was added

- **Weather side.** `core/frame/srv/weather.gd` resolves the sky into one of
  five states/bands (`clear`, `cloudy`, `rain`, `storm`, `aurora`) from the
  cosmic Kp band (fallback: latitude band via `band_for_latitude` + season +
  cell noise). The scene-side `entities/ambience_driver.gd` is the one node
  that resolves it for the player every 2s; it kept the state private
  (`_last_state_name`). **Seam added:** it now stores the last resolved state
  and exposes `current_band()` and `current_state()`.
- **Dialogue side.** `core/services/dialog_service.gd` builds every spoken
  node in `_node_to_dict()` from `DialogueData.nodes`. It had no variant
  seam. **Seam added:** `_node_to_dict()` asks `_weather_variant_text()` for
  the current band's line; the node's own text, speaker, choices and actions
  stay the fallback/unchanged. `current_weather_band()` reads the live
  `AmbienceDriver` (or a test override via `set_weather_band_override()`).
- **Variant table (new data family).** `core/schemas/dialogue_variant_data.gd`
  (`DialogueVariantData`) and `game/data/dialogue_variants/*.tres`, loaded by
  `DataService.load_dialogue_variants()` (`get_all_dialogue_variants()`).
  One row is keyed by `weather_band` plus the line it belongs to:
  `dialogue_id`, `node_index` (-1 = any), `speaker` ("" = any), `priority`
  (highest wins, ties by lowest id), and `text`. Family declared in
  `game/data/relations.json` + `game/core/data/relation_families.gd`
  (`dialogue_variants`, schema `DialogueVariantData`, prefix `variant_`).
  Web mirror picks the family up automatically (`src/data/godot_data.json`,
  now 59 categories).

## 2. Authored lines (10 rows, 5 speakers, all 5 bands)

| id | band | line (dialogue node 0) |
|---|---|---|
| `variant_elder_storm` | storm | Village Elder: storm on the ridge, stay out of the Gloamwood, the treeline is listening |
| `variant_elder_rain` | rain | Village Elder: come in out of the wet, Haven's roofs keep score, the Gloamwood drinks deep |
| `variant_elder_cloudy` | cloudy | Village Elder: fog low on the Gloamwood, shapes watch, the sky listens closest |
| `variant_elder_aurora` | aurora | Village Elder: look up before you speak, when the sky writes stand still and read it |
| `variant_herbalist_rain` | rain | Herbalist: wet weather brings the spores up, mind your breathing |
| `variant_herbalist_storm` | storm | Herbalist: the Bloom stirs when the sky turns loud, salves ready |
| `variant_ferryman_storm` | storm | Old Brack: strait in a mood, barque stays inside the buoy |
| `variant_ferryman_cloudy` | cloudy | Old Brack: fog on the shoal, keep to the moor pin |
| `variant_herald_aurora` | aurora | Concord Herald: the sky is writing, look up first, then speak |
| `variant_merchant_clear` | clear | Merchant: sky clear and roads dry, good day to trade |

Voice: Concord register from `labs/story-voice-concord.md` (observational,
practical, score-keeping); no-technology voice (`labs/data-authoring-baseline.md`);
five mysteries stay open; no new canon that contradicts `labs/prd-story.md`.
Round 1 descriptions were not touched. No ids, stats or behavior outside this
seam changed; a band with no matching row keeps the authored line.

## 3. Receipt test

New `game/tests/test_dialogue_weather_variants.gd` (19 checks, 0 failed), in
`[world]`:

- pins all 10 variant texts by id; every row names a band from weather.gd
  STATES, a real dialogue tree, an in-range node, that node's own speaker,
  and passes the no-technology voice + ASCII check;
- drives the real `DialogService`: each row swaps the spoken line for its
  band and keeps speaker and choices; a band with no row, another node, or
  another tree keeps the authored line; storm on node 0 does not leak to node 1;
- drives the live-read leg: a fresh `AmbienceDriver` has no band, the driver
  returns its resolved state name, `current_state()` returns a copy, and a
  parked driver named `AmbienceDriver` makes `DialogService` show the rain row
  with no override set.

## 4. Gates

- `godot --headless --path game --import` rc=0.
- smoke set: 25 passed, 0 failed.
- `test_dialogue_weather_variants` 19/0; `test_data_family_parity`,
  `test_data_naming_lint`, `test_dialog_flow_live`, `test_ambience_driver`,
  `test_dialogue_npc_attribution` pass.
- `scripts/godot_test_runner.sh --lint-sets` OK.
- `python3 scripts/check_docs_links.py` OK.
- `python3 scripts/task_ids.py check` OK.
- `npm run sync:data` regenerated the mirror (dialogue_variants: 10);
  `npm run check:data` OK (59 categories).

Frames: none viewed -- no UI layout or pixel code changed; the variant is a
text swap in the existing DialogUI label, pinned by the receipt test.
Left for round 3: more speakers/bands and non-opening nodes (the schema
already supports any node, wildcard speaker/dialogue and priority); a
weather-band HUD cue is out of this lane; fog/aurora event-window coupling
is a later round.
