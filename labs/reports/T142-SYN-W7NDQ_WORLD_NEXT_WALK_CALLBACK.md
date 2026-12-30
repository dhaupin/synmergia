# T142-SYN-W7NDQ -- world lane round 15: the next-walk choice gets a receipt and a second voice

Task key: `T142-SYN-W7NDQ`. Branch cut from `cairn` at `3b91b9a5` (round 14
merge `07ffbb13`, doc fix `7f58566d`, Data lane round 10 `3b91b9a5` with the
leaf manifest guard). No terrain, shaders, sky or atmosphere files touched.
No new leaves: the 13 new dialogue-variant rows are edge-carrying records and
`npm run check:data` (leaf manifest 104 manifest / 104 declared / 104 graph
orphans) stays green without a manifest entry.

## 1. Reading "the depth-2 and depth-3 tree" and picking the speakers

I read "depth-2 and depth-3 tree" as the dialogue trees whose longest choice
walk ends two or three choices down from the opening node (the same tier as
the round 14 speakers: Village Elder and Concord Herald at depth 2, Deep
Warden at depth 3). I landed the beat on two more speakers, one from each
depth tier:

- **Old Brack, the Ferryman** -- `sundered_ferry_talk`, 9 -> 10 nodes, tree
  depth 2, zone `zone_sundered_sea`. He is the one speaker whose whole trade
  is the crossing: he reads the tide, the ford, the moor pin and the seaward
  buoy for travellers. A traveller asking *where should I walk next?* reads
  as a real question at his moor pin, and his answer can name exactly what
  he does not know (land roads) and hand off to the shared record. New
  opening choice `Where should I walk next?` -> node 9.
- **Haven Jeweler** -- `jeweler_haven_intro`, 5 -> 6 nodes, tree depth 3,
  zone `zone_village_center`. Her opening already sizes up a traveller
  ("You look like you know where the money is"), and she is the sharpest
  short back-and-forth in the depth-3 tier: a jeweler who knows what the sea
  pays and what the bench pays, asked for a dry road, gives a different
  voice from the ferryman and from the round 14 speakers. New opening
  choice `Where should I walk next?` -> node 5.

Both speak the same helper (`DataService.next_unwalked_hint()` over the
shared `ZoneManager` visit ledger) through the round 14 `next_unwalked`
condition and `{next_unwalked}` placeholder, at priority -1 so weather and
deed lines still win on their own nodes. The round 14 six rows on Deep
Warden, Village Elder and Concord Herald are untouched (priority -1,
`visit_ordinal` 0).

## 2. The receipt: a callback that fires once per choice

`DialogueVariantData` gains one condition, `hint_return: String = ""` (value
`"arrived"`), and `resolved_text()` gains `{hinted_place}`. `DialogService`:

- keeps `_hint_choices` (tree id -> `{place_id, title}`), in memory beside
  `_talk_memory`, never persisted or sent;
- records a pending hint when the chosen variant row is a `next_unwalked =
  "some"` row (with `remember`), using `DataService.next_unwalked_place()`
  for the id and title;
- computes `hint_return_state = "arrived"` when this tree has a pending hint
  and the hinted place id is now in the local player's visited ledger;
- consumes the pending hint when the callback row is actually chosen
  (`remember`), so the receipt shows once and the next talk returns the
  authored greeting -- a getter read (`get_current_node()`) does not consume
  it;
- clears `_hint_choices` in `reset_talk_memory()`. Public seams
  `note_hint_choice()` / `pending_hint_choice()` exist for tests.

Callback rows sit on node 0 of all five speakers that carry the beat at
priority 3 (above weather 0/1 and deed 2), each in the speaker's own voice
with `{hinted_place}`: Deep Warden (count of walked ground), Village Elder
(fence), Concord Herald (page), Old Brack (moor pin and tide), Haven Jeweler
(bench and pearl). They are not generic greetings: each one names the place
the player walked and ties it back to the speaker's trade. With no pending
hint the opening node is unchanged; weather still wins when no callback is
pending, and the weather line returns once the callback is consumed.

## 3. Second walk: one alternate line per touched beat

`visit_ordinal` rotation (existing `_talk_memory`) is used on the two new
speakers' strongest beats:

- Old Brack: `variant_ferryman_next_place` -> `variant_ferryman_next_place_b`
  (asking twice gives a different hint line), and
  `variant_ferryman_hint_back` -> `variant_ferryman_hint_back_b` (walking a
  second hinted place gives a different callback line).
- Haven Jeweler: `variant_jeweler_next_place` ->
  `variant_jeweler_next_place_b`, and `variant_jeweler_hint_back` ->
  `variant_jeweler_hint_back_b`.

Round 14's six hint rows and the three round-14 callback rows stay
single-line, where a repeated callback reads naturally. All new texts are
ASCII, in-world, no tutorial/quest language, no exclamation marks, and pass
the voice-token check.

## 4. Rows added (13)

- Old Brack hint node 9: `variant_ferryman_next_place` (some),
  `variant_ferryman_next_place_b` (some, `visit_ordinal = 1`),
  `variant_ferryman_next_place_done` (none).
- Haven Jeweler hint node 5: `variant_jeweler_next_place` (some),
  `variant_jeweler_next_place_b` (some, `visit_ordinal = 1`),
  `variant_jeweler_next_place_done` (none).
- Callbacks node 0, `hint_return = "arrived"`, priority 3:
  `variant_warden_hint_back`, `variant_elder_hint_back`,
  `variant_herald_hint_back`, `variant_ferryman_hint_back` (+
  `_hint_back_b` alternate), `variant_jeweler_hint_back` (+ `_hint_back_b`
  alternate).

Variant table: 121 -> 134 rows, 20 speakers unchanged, opening/non-opening
50/71 -> 57/77, band `""` 35 -> 48, event `""` 36 -> 49.

## 5. Receipts

New focused test `game/tests/test_world_next_place_return.gd` (pinned in
`scripts/testsets.conf` under `[world]` and `[ui]`) drives the real
`DataService`, `DialogService`, `ZoneManager` visit ledger and local player
body:

1. Row shape and wiring: all 13 rows load; seven `hint_return` rows are on
   node 0 at priority 3 with `{hinted_place}`; the six new hint rows are on
   nodes 9/5 at priority -1 with `{next_unwalked}`; alternates carry
   `visit_ordinal = 1`; ASCII and voice-safe; the T138 six rows stay
   priority -1 / `visit_ordinal` 0; all five trees offer the choice and
   reach their hint node with the right speaker.
2. Receipt once: for all five speakers the opening is the authored greeting
   before the hint, stays the greeting after the hint while unwalked, turns
   into that speaker's callback naming the hinted place after the place is
   walked, and returns to the greeting on the next talk. The pending hint is
   consumed, and `reset_talk_memory()` clears a pending hint.
3. Second walk: Old Brack and the Jeweler give the alternate hint line on a
   second ask (naming the second unwalked place) and the alternate callback
   line after walking it, both different from the first lines.
4. Weather: with no pending hint a weather line speaks on Old Brack's
   opening node; with an arrived callback the callback speaks first, then the
   weather line returns after consumption.

Updated receipts for the new rows/nodes: `test_world_next_place_speech.gd`
(twelve `next_unwalked` rows, five speakers, two new `some` wiring specs),
`test_world_copy_receipt.gd` (134 rows, 57/77 split, band/event empty counts,
Old Brack 10 nodes, new Haven Jeweler 6-node pin),
`test_dialogue_weather_variants.gd` (13 text pins, `hint_return` /
`{hinted_place}` validation, seam setup for callback rows), and
`scripts/test_codex_graph.mjs` (1449 records, 3625 edges, new family hash).
Web mirror `src/data/godot_data.json` re-synced (134 dialogue variants).

## 6. Gates

All gates green on the final tree:

- import 0 script errors.
- smoke set 25/0.
- focused batch 8/8: `test_world_next_place_return`,
  `test_world_next_place_speech`, `test_world_copy_receipt`,
  `test_dialogue_weather_variants`, `test_dialog_flow_live`,
  `test_world_next_place_hint`, `test_data_graph_receipt`,
  `test_data_graph_walker`.
- `--lint-sets` OK (827 names declared, 880 runnable, 53 pinned after
  merging `cairn` at `8424c4d1`).
- `check_docs_links.py` OK (373 files); `task_ids.py check` OK (106 rows,
  max T142).
- `npm run sync:data` + `npm run check:data` OK (58 categories, 134 dialogue
  variants; leaf manifest 104 manifest / 104 declared / 104 graph orphans).
- `npm run test:codex-graph` 14/0; `npm run verify:codex` 18/0.
- tresridge lint: 58 families, 1449 records, 3608 edges, 0 violations,
  0 warnings; tresridge graph `--against`: 0 added, 0 removed, 0 changed,
  1 not inferable.
- `npx tsc --noEmit` clean.

No rendered frames were viewed this round: the new lines and callback
sequence were checked through the real `DialogService` and visit ledger in
`test_world_next_place_return.gd` and the `test_dialogue_weather_variants.gd`
seam, not through a screenshot of `DialogUI`.
