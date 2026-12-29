# T114-SYN-0YKS1 -- world lane round 3: more speakers, named weather events, aurora sky event

Task key: `T114-SYN-0YKS1` (`task_ids.py next --lane SYN --offline`; absent
from `origin/cairn` at `93857696` before the push). Branch off latest `cairn`
after T112/T113; the regenerated relation tables and declaration-driven loader
were pulled in first. Scope: world dialogue volume, named weather-event
variants, and the aurora as a named sky event. No gameplay numbers, no stat
changes, no id breaks.

## 1. Seams extended

- **DialogueVariantData** (`game/core/schemas/dialogue_variant_data.gd`) gained
  `weather_event` (a `data/weather_events` id, optional; empty = band-only).
  `applies_to()` now takes the active named event ids and requires both the
  band (when set) and the event (when set) to match. A row with neither never
  applies. Relation declaration gained the optional edge
  `dialogue_variants.weather_event -> weather_events` (ref, `required: false`)
  in `scripts/gen-relations.mjs`; `relations.json` and
  `relation_families.gd` were regenerated: **59 families, 121 edges**.
- **AmbienceDriver** (`game/entities/ambience_driver.gd`) now publishes named
  sky events from the resolved state via the weather-event catalog:
  `storm_pack` on rain/storm, `fog_mystery` on cloudy, `aurora_window` on the
  aurora band, and `kp_gate` beside it at full aurora (`aurora >= 1.0`). It
  exposes `current_sky_event()`, `current_sky_events()`, and the
  `sky_event_changed` signal. The aurora hook announces the aurora as a named
  sky event the moment the band turns, so dialogue can speak about it.
- **DialogService** (`game/core/services/dialog_service.gd`) reads both band
  and active sky events from the live driver (or a test override via
  `set_weather_event_override()`), and variant selection matches both.
- **Data graph receipts**: `test_data_graph_receipt.gd` pins 121 edges and
  the optional `weather_event` edge; `test_data_graph_walker.gd` pins 121
  edges. tresridge 1.2.0 lint and graph `--against` both clean.

## 2. Authored lines (54 rows, 20 speakers)

Round 2 had 10 rows and 5 speakers. This round adds **44 rows** and **15 new
speakers**; 25 rows are on opening nodes and 29 rows are on non-opening nodes
(node_index > 0, reached after a choice). All 20 authored dialogue speakers now
have at least one weather-aware line. The 10 round-2 texts are unchanged;
their rows now carry the matching named weather event (the clear row stays
band-only because clear has no named event).

- **New speakers (15):** Royal Armorer, Village Smithy, Concord Banker,
  Concord Smithy, Deep Warden, Haven Jeweler, Master Trainer, Strand
  Apothecary, Strand Keeper, Strand Merchant, Mag, Haven Tidewright,
  Underdeck Fixer, Village Banker, Warden Trainer.
- **Landmark coverage:** Emberreach Arch, Verdant Shrine, Golden Veldt Totem,
  Frostpine Stela, Pale Cairn, Deep Root, Gloamwood Meadow, Gull Island,
  Haven Shore, High Tarn, Home Ring, Nexus Central, Novo Concord, Sundered
  Strait.
- **Faction coverage:** Human Alliance, Akkan Horde, Synthetic Collective,
  Neutral.
- **Voice:** same Concord register, no-technology voice, five mysteries stay
  open, all texts ASCII, no round-1 descriptions changed.

### Counts pinned by the world copy receipt

| weather band | rows |
|---|---:|
| clear | 1 |
| cloudy | 17 |
| rain | 2 |
| storm | 23 |
| aurora | 11 |

| named weather / sky event | rows |
|---|---:|
| storm_pack | 25 |
| fog_mystery | 17 |
| aurora_window | 9 |
| kp_gate | 2 |
| (none: band-only clear) | 1 |

## 3. Receipt tests

- `game/tests/test_world_copy_receipt.gd` (31/0) now pins: variant total 54,
  20 distinct speakers, 15 new named speakers, line counts per weather band
  and per named sky event, every row complete, and the AmbienceDriver aurora
  hook (aurora band publishes `aurora_window`; full aurora adds `kp_gate`;
  rain publishes `storm_pack`; `sky_event_changed` fires).
- `game/tests/test_dialogue_weather_variants.gd` (25/0) pins all 54 texts;
  checks every row's band/event/tree/node/speaker/voice/ASCII; drives the real
  DialogService to each row's node (BFS choice path, including non-opening
  nodes) and verifies the swap keeps speaker and choices; checks mismatched
  band and mismatched named event both keep the authored line; checks the
  band-only clear row; checks the live driver read for rain/storm_pack and
  the aurora event list.

## 4. Gates

- `godot --headless --path game --import` rc=0.
- smoke set: 25 passed, 0 failed.
- `test_dialogue_weather_variants` 25/0; `test_world_copy_receipt` 31/0;
  `test_data_family_parity`, `test_data_naming_lint`, `test_data_graph_walker`,
  `test_data_graph_receipt`, `test_dialog_flow_live`, `test_ambience_driver`
  pass.
- `scripts/godot_test_runner.sh --lint-sets` OK (811 names, 864 runnable,
  53 untriaged).
- `python3 scripts/check_docs_links.py` OK; `python3 scripts/task_ids.py
  check` OK (max T114).
- `npm run sync:data` (dialogue_variants: 54) and `npm run check:data` OK
  (59 categories current).
- `tresridge@1.2.0` lint: 59 families, 1388 records, 0 violations; graph
  `--against`: 0 added, 0 removed, 0 changed, 0 not inferable.
- Frames viewed: none (data/seam only, no UI layout or pixel change; the
  aurora hook and variant swaps are pinned by receipts).

## 5. Left for round 4

- Let the driver also read events that only fire on a cosmic spark
  (`bloom_stir`, `kp_gate` at the event layer) so those lines appear without
  a test override, and add `bloom_stir` lines to the table once they have a
  live route.
- A visible weather-band / sky-event HUD cue (belongs to the UX lane).
- Per-visit or per-quest dialogue memory so repeat talks can vary beyond the
  sky, and more non-opening nodes in the long trees (herbalist, deep warden).
