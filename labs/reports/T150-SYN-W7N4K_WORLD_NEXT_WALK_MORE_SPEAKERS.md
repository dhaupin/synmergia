# T150-SYN-W7N4K -- world lane round 16: two more speakers say next, a callback, alternates, and a headland lamp

Task key: `T150-SYN-W7N4K`. Branch cut from the latest `cairn` at `cf217c8e`
(world look round 4 merge PR #458; the terrain rounds 18 and 19 and scale
round 6 at `27cab60f` are in its history). No terrain, shaders, sky or
atmosphere files touched. No
new leaves: the 9 new dialogue-variant rows are edge-carrying records and
`npm run check:data` stays green without a manifest entry (leaf manifest
104 manifest / 104 declared / 104 graph orphans).

## 1. Mag the Salvor and Haven Tidewright get the walk-next beat

Both follow the exact pattern of the three round 14 speakers and the two
round 15 speakers: a new opening choice `Where should I walk next?` that
leads to one small node, whose line is replaced by a `next_unwalked` variant
row reading `DataService.next_unwalked_hint()` over the shared `ZoneManager`
visit ledger, with a `some` branch, a `none` branch and a clean all-walked
line.

- **Mag the Salvor** -- `sundered_salvor_talk`, 9 -> 11 nodes, new hint node 9
  (opening choice added before Farewell). Mag works the wreck shoal and knows
  only what the tide gives back; asked for a dry road she hands off to the
  shared record in her own salvage voice. Rows: `variant_salvor_next_place`
  (`some`), `variant_salvor_next_place_done` (`none`), priority -1,
  `{next_unwalked}`.
- **Haven Tidewright** -- `tidewright_fenwick_intro`, 5 -> 6 nodes, new hint
  node 5 (opening choice added after the moor-bank question). Her whole trade
  is the yard and the moor bank and the fence between them; she names that
  reach plainly and sends the walker to the record. Rows:
  `variant_tidewright_next_place` (`some`),
  `variant_tidewright_next_place_done` (`none`), priority -1,
  `{next_unwalked}`.

## 2. A callback on both new speakers

The round 15 `hint_return = "arrived"` condition and `{hinted_place}`
placeholder carry the receipt with no code change: `DialogService` already
records a pending hint when a `next_unwalked = "some"` row is spoken and
consumes it when the callback is shown. Both new speakers took the beat, so
both are the strongest two of this round's pair and both get one callback on
node 0 at priority 3 (above weather 0/1 and deed 2):

- `variant_salvor_hint_back`: Mag trusts muddy boots over a dry promise.
- `variant_tidewright_hint_back`: the Tidewright has fitted a fence to less
  sure feet and asks what the road is like.

Each fires once per choice: the opening stays the authored greeting before
the hint and while the hinted place is unwalked, turns into the callback once
the hinted place is in the ledger, then returns to the greeting.

## 3. Alternate lines for the round 14 three

One more `next_unwalked = "some"` row at `visit_ordinal = 1` on each round 14
walk-next node, so a second ask on the same unwalked ledger gives a different
line naming the same next place:

- `variant_warden_next_place_b` (Deep Warden, node 11): the count only moves
  when boots walk it.
- `variant_elder_next_place_b` (Village Elder, node 9): still restless, read
  it plainly.
- `variant_herald_next_place_b` (Concord Herald, node 4): the pillar does not
  change its answer for a second asking.

The original T138 six rows stay untouched (priority -1, `visit_ordinal` 0).

## 4. One lore beat: the headland lamp (concept art target)

I picked **one small place beat on Mag's tree**: a new answer node 10,
reached from her `What do you sell?` node 2 by the choice `What is the lamp on
the headland?`:

> A lantern on a post with a strip of purple crystal lashed to the rail. The
> tide brings the crystal up out of the shoal, and I tie the best pieces where
> the waders can see them. It marks the ford when the fog is down, and it tells
> anyone who thinks the water is kind to think again.

Why this one: the concept art notes name two steady visual markers -- warm
lantern light against cool stone, and purple crystal growths on stone and
metal -- and the Sundered Sea headland is where the world's working people
already are (Mag marks crates, Old Brack reads the ford, the barquentine
sails the strait). A lamp post with salvaged purple crystal is a lived-in
answer to "how do waders find the ford in fog", it uses only words the
player knows, it stays in Mag's salvage voice (the tide gives the crystal
back, she ties it up), and it adds a place detail without changing terrain,
props or any existing line. The tree grows 10 -> 11 nodes.

## 5. Rows added (9)

- Mag hint node 9: `variant_salvor_next_place` (some),
  `variant_salvor_next_place_done` (none).
- Mag callback node 0: `variant_salvor_hint_back` (`hint_return =
  "arrived"`, priority 3).
- Tidewright hint node 5: `variant_tidewright_next_place` (some),
  `variant_tidewright_next_place_done` (none).
- Tidewright callback node 0: `variant_tidewright_hint_back` (`hint_return =
  "arrived"`, priority 3).
- Round 14 three alternates: `variant_warden_next_place_b`,
  `variant_elder_next_place_b`, `variant_herald_next_place_b`
  (`visit_ordinal = 1`, priority -1).

Variant table: 134 -> 143 rows, 20 speakers unchanged, opening/non-opening
57/77 -> 59/84, band `""` 48 -> 57, event `""` 49 -> 58.

## 6. Receipts

New focused test `game/tests/test_world_next_place_more_speakers.gd` (pinned
in `scripts/testsets.conf` under `[world]` and `[ui]`) drives the real
`DataService`, `DialogService`, `ZoneManager` visit ledger and local player
body:

1. Row shape and wiring: all 9 T150 rows load; ASCII and voice-safe;
   `some`/`none` rows on nodes 9/5 at priority -1 with `{next_unwalked}`;
   callbacks on node 0 at priority 3 with `hint_return = "arrived"` and
   `{hinted_place}`; both trees offer the choice and reach their hint node.
2. Empty, partial and all-walked ledger: Mag and Tidewright each speak the
   row that matches the ledger and name the same next-unwalked sentence from
   `DataService.next_unwalked_hint()` (Meadowhaven, Haven, the clean all-walked
   sentence).
3. The three alternates: a first ask gives the round 14 line, a second ask on
   the same ledger gives the new alternate line (different, same place).
4. Callback once: for Mag and Tidewright the opening is the greeting before
   the hint, stays the greeting while the place is unwalked, becomes the
   callback naming the hinted place once it is walked, and returns to the
   greeting on the next talk; the pending hint is consumed.
5. The lore beat: Mag has 11 nodes, node 2 offers `What is the lamp on the
   headland?` leading to node 10, whose Mag line names the lantern and the
   purple crystal and stays ASCII and voice-safe.

Updated receipts for the new rows/nodes: `test_world_next_place_speech.gd`
(19 `next_unwalked` rows, 7 speakers), `test_world_next_place_return.gd`
(9 callbacks, 7 speakers), `test_world_copy_receipt.gd` (143 rows, 59/84
split, band/event empty counts, Mag 11 nodes, new Tidewright 6-node pin),
`test_dialogue_weather_variants.gd` (9 text pins), and
`scripts/test_codex_graph.mjs` (1458 records, 3661 edges, new family hash).
Web mirror `src/data/godot_data.json` re-synced (143 dialogue variants).

## 7. Gates

All gates green on the final tree:

- import 0 script errors.
- smoke set 25/0.
- focused batch 8/8: `test_world_next_place_more_speakers`,
  `test_world_next_place_return`, `test_world_next_place_speech`,
  `test_world_copy_receipt`, `test_dialogue_weather_variants`,
  `test_world_lore_speakers`, `test_dialog_flow_live`,
  `test_world_next_place_hint`.
- `--lint-sets` OK (834 names declared, 887 runnable, 53 pinned).
- `check_docs_links.py` OK (392 files); `task_ids.py check` OK (112 rows,
  max T150).
- `npm run sync:data` + `npm run check:data` OK (58 categories, 143 dialogue
  variants; leaf manifest 104 manifest / 104 declared / 104 graph orphans).
- `npm run test:codex-graph` 14/0; `npm run verify:codex` 18/0.
- tresridge lint: 58 families, 1458 records, 3644 edges, 0 violations,
  0 warnings; tresridge graph `--against`: 0 added, 0 removed, 0 changed,
  1 not inferable.
- `npx tsc --noEmit` clean.

No rendered frames were viewed this round: the new nodes and callback
sequence were checked through the real `DialogService` and visit ledger in
`test_world_next_place_more_speakers.gd`, not through a screenshot of
`DialogUI`.
