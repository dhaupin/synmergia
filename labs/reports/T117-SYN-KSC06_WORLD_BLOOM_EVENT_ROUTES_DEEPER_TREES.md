# T117-SYN-KSC06 -- world lane round 4: live bloom_stir / kp_gate routes, bloom lines, deeper trees

Task key: `T117-SYN-KSC06` (`task_ids.py next --lane SYN --offline`; absent
from `origin/cairn` at `53bce769` before the push). Branch cut from latest
`cairn`; the scale and experiences rounds (T115/T116) were pulled in first.
Scope: live routes for the two spark-only events, `bloom_stir` dialogue,
deeper Herbalist and Deep Warden trees. No gameplay numbers, no stat changes,
no id churn, no relation-table changes.

## 1. Live event routes

- **`bloom_stir` from conditions the world already tracks.** The driver now
  keeps the last resolved player latitude and day. `_bloom_condition()` is
  true when the resolved band is `rain` or `storm` AND `weather.gd`
  `season_factor(lat, day) > 0` (the warm half of the year at that latitude).
  The authored `weather_bloom_stir.tres` stays untouched: its `active` band
  now resolves through that warm-season rain/storm condition. Cold-season
  rain/storm does not publish it. A `day_override` clock seam on the driver
  lets receipts drive both halves of the year through the real `_tick`.
- **`kp_gate` at the event layer.** `AURORA_BAND` (trigger kind 2) configs now
  match any resolved state whose `aurora` reaches their authored
  `aurora_min`, not only states literally named `aurora`. A tempest therefore
  maps to the storm band with aurora 1.0 and still names `kp_gate` (and
  `aurora_window`). The driver hands each newly active named sky event to the
  sibling `WeatherEvents` service through the new
  `WeatherEventService.on_sky_event()` door, which uses the same cooldown and
  `_actions` pipeline as every other trigger. `_try_fire()` now returns bool;
  `on_sky_event()` logs `WeatherEventService: named weather event -> <id>`.
- **Named log lines.** Every newly active sky event logs
  `AmbienceDriver: named sky event -> <id> (...)`; `bloom_stir` logs
  `... -> bloom_stir (the Bloom stirs in warm rain)` and `kp_gate` logs
  `... -> kp_gate (the tempest gate is open)`. `last_announced_lines()` and
  `sky_event_log_line()` are read by the receipts.

## 2. Dialogue: bloom_stir lines and deeper trees

- **12 new `bloom_stir` rows** (6 opening nodes, 6 non-opening nodes), all on
  rain or storm, in the round-3 voice. Seven named speakers: Herbalist, Deep
  Warden, Strand Apothecary, Concord Herald, Warden Trainer, Haven Tidewright,
  and Village Elder; each knows the Bloom from their own trade (beds, strata,
  sea-glass, ledger, drill, fence, fence-line warning). Where a warm storm
  also carries `storm_pack`, the new row has `priority = 1` so the Bloom line
  wins while both events are active; the existing `storm_pack` rows still swap
  alone.
- **Deeper trees.** `village_herbalist_intro` grows from 9 to **13 nodes**
  and `deep_warden_greeting` from 7 to **11 nodes**. Eight new non-opening
  nodes are reached after choices (Herbalist 9-12, Deep Warden 7-10), with new
  questions: what the Bloom is, how the beds read it, what to carry, what the
  watchers say; what the strata say, whether it reaches the deep, what it is
  made of, what to do when it stirs. Old nodes and choices are unchanged; only
  new choices and nodes were added.

### Counts pinned by the world copy receipt

| weather band | rows |
|---|---:|
| clear | 1 |
| cloudy | 17 |
| rain | 8 |
| storm | 29 |
| aurora | 11 |
| **total** | **66** |

| named weather / sky event | rows |
|---|---:|
| storm_pack | 25 |
| fog_mystery | 17 |
| aurora_window | 9 |
| kp_gate | 2 |
| bloom_stir | 12 |
| (none: band-only clear) | 1 |

20 named speakers (15 new in round 3), 31 opening rows and 35 non-opening rows.

## 3. Receipts

- `test_dialogue_weather_variants.gd` **35/0**: pins all 66 texts and drives
  every row through the real DialogService (BFS choice path, including the
  new deeper nodes); adds section D, which drives the real `_tick` resolve
  path: warm-season tempest (Kp 7, day 90, lat 45) publishes `bloom_stir` and
  `kp_gate` with named log lines and hands both to `WeatherEvents`; winter
  storm drops `bloom_stir`; warm-season rain publishes `bloom_stir` without
  `kp_gate`; `WeatherEventService.on_sky_event("kp_gate")` fires for real and
  obeys cooldown.
- `test_world_copy_receipt.gd` **41/0**: pins 66 rows, 20 speakers, band/event
  counts (including `bloom_stir` 12), the 31/35 opening/non-opening split,
  Herbalist 13 / Deep Warden 11 nodes, the `bloom_stir` warm/cold and `kp_gate`
  full-aurora routes, both named log lines, and the `on_sky_event` event-layer
  door.
- Relation tables unchanged (121 edges); data graph receipts still green.

## 4. Gates

- `godot --headless --path game --import` rc=0.
- smoke set: 25 passed, 0 failed.
- `test_dialogue_weather_variants` 35/0; `test_world_copy_receipt` 41/0;
  `test_weather_events`, `test_ambience_driver`, `test_data_family_parity`,
  `test_data_naming_lint`, `test_data_graph_walker`, `test_data_graph_receipt`
  all pass (runner 8/0); `test_village_chain` passes after the deeper tree.
- `--lint-sets` OK (813 names, 866 runnable, 53 untriaged).
- `npm run sync:data` (dialogue_variants: 66) and `check:data` OK (59 categories).
- tresridge 1.2.0 lint: 59 families, 1400 records, 2955 edges, 0 violations,
  0 warnings; graph `--against`: 0 added, 0 removed, 0 changed, 0 not
  inferable.
- Frames viewed: none (data/seam only, no UI layout or pixel change).

## 5. Left for round 5

- Per-visit or per-quest dialogue memory so repeat talks can vary beyond the
  sky, and second-tier deeper trees for the shorter trees (elder, Mag, Brack).
- Let the event layer route `kp_gate`/`bloom_stir` also through the ambient
  HUD cue (belongs to the UX lane).
- More `kp_gate` lines: only two rows name it today, both on current trees; a
  full-aurora line on the elder and the Deep Warden would fill the event.
