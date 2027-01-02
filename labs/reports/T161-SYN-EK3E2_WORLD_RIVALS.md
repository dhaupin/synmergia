# T161-SYN-EK3E2 -- world lane round 26: rival standing, rank reactions, rank-gated places

Task key: `T161-SYN-EK3E2`. Branch `freebuff/t161-syn-ek3e2` off `cairn`
`7d584189` (round 25). PR into `cairn` (not a draft), merged when head checks were green.

Standing now has teeth beyond a discount: gaining with one faction costs standing
with its rival, rank changes how quartermasters greet you, and each faction keeps
one door that only opens at rank 2.

## Rival table and rule

| Faction | Rival | Why this pair | Gain rule | Floor |
|---|---|---|---|---|
| Human Alliance | Akkan Horde | The oldest quarrel: the Alliance wakes the old network and repairs what the old machine left broken; the Horde guards the Convergence gates and does not trust the network's waking. The two already stand apart in the world's politics. | Every positive gain lowers Akkan standing by half, rounded down | 0 (Neutral) |
| Akkan Horde | Human Alliance | Same quarrel from the other side: Horde hands keep the old gates, Alliance hands wake the network behind them. | Every positive gain lowers Human standing by half, rounded down | 0 (Neutral) |
| Synthetic Collective | Neutral Freefolk | The Collective tends the machines and the kin that wake with them; the unclaimed paths refuse all banners, including the Collective's, and the two compete over who speaks for the unaligned ground. | Every positive gain lowers Neutral standing by half, rounded down | 0 (Neutral) |
| Neutral Freefolk | Synthetic Collective | The free roads keep their own counsel; a hall that claims every thinking machine has no claim on the open meadow. | Every positive gain lowers Synthetic standing by half, rounded down | 0 (Neutral) |

The rule is authored on the faction records (`rival_faction_id`,
`rival_loss_fraction = 0.5`, `rival_floor = 0`) and applied in
`FactionManager`. Only a positive gain triggers it (`modify_reputation` calls
`_apply_rival_loss` with the actual delta). Direct sets, losses and seed/debug
writes do not trigger rivalry, and the rival write is direct so it never
cascades into a second loss. Nobody is locked out of the map by rivalry: the
rival can fall to 0 but never below it.

Applied numbers, identical in every place they are stated:

| Actual gain | Rival loss (floor applied) |
|---|---|
| 15 (repeatable hand-in) | 7 |
| 40 (one-time lost-coin deed) | 20 |
| 10 (gated chain step) | 5 |
| 20 (gated chain step) | 10 |

### Pane wording before a turn-in

The Factions pane Human card now carries a wrapped `RowRival` line sourced from
`FactionManager.rival_line(fid, player_id)`:

> Rival: Akkan Horde. Gains here lower Akkan Horde by half, rounded down, never
> below 0: a 15-point hand-in lowers it by 7, a 40-point deed by 20 (a 10-point
> task step by 5, a 20-point step by 10). Akkan Horde standing now: 40.

The same 7/20 numbers are in each quartermaster hand-in page (node 2) before the
player commits to a turn-in; the gated giver hubs state the same 5/10 rule for
their chain steps. Discount math from round 25 is untouched.

## Rank reactions and concrete consequences

Each faction's existing quartermaster root carries `reaction_faction`,
`friendly_rank = 2`, `friendly_text`, `cold_rank = 0`, `cold_text`; no new
dialogue variant records were added. `DialogService._rank_reaction_text()`
resolves the rank through `FactionManager` when the node is served, so the
played line matches the player's current rank.

| Faction | Rank 2+ greeting (friendly) | Below rank 1 greeting (cold) | Concrete consequence |
|---|---|---|---|
| Human Alliance | "You have stood with the Alliance long enough that the bench knows your name. The stores are open to you gladly, and the old archive gate knows your standing." | "A stranger at the bench. You may buy a plain potion and nothing more: the rank wares stay locked, and the Alliance archive gate stays barred until you stand Honoured with us." | Rank wares stay locked at the bench; the Alliance Archive Gate will not open. |
| Akkan Horde | Horde quartermaster names the player as one who has kept the gateward's watch; the rank wares and the Pale Cairn gate are open. | Horde quartermaster calls the player an unblooded stranger at the gateward's fire; rank wares stay locked and the Pale Cairn gate stays barred until Gate-Warden. | Rank wares stay locked; Pale Cairn gate refuses. |
| Synthetic Collective | Collective quartermaster greets the player as Linked kin; the rank wares and the Frostpine relay gate are open. | Collective quartermaster greets the player as an unlinked presence; rank wares stay locked and the relay gate stays shut until Linked. | Rank wares stay locked; Frostpine Relay gate refuses. |
| Neutral Freefolk | Free quartermaster names the player Road-Kept; the pack and the free totem gate answer the player's step. | Free quartermaster calls the player a stranger with no road-name; rank wares stay tied and the free totem gate stays shut until Road-Kept. | Rank wares stay locked; Free Totem gate refuses. |

The refused service is not only spoken: the quartermaster rank wares stay gated
below rank, and the four new rank-2 doors below refuse passage in voice and
show their reason in a warning toast.

## One rank-2 gated place per faction

All four reuse `GatewayData.activation_requirement = FACTION_RANK`,
`requirement_value` (faction id), `requirement_value_int` (rank index 2) and the
existing lock/requirement check; no second locking system. Each record adds a
`refusal_text` with `{rank}`, `{faction}` and `{current}` placeholders. The
`GatewayData.check_requirements` reason is announced by `WorldService` through
`NotificationService` as a visible toast.

| Gateway id | Faction (rank 2 name) | From -> to | Refusal text |
|---|---|---|---|
| `gate_human_archive` | Human Alliance (Honoured) | `zone_village_center` -> `zone_nexus_central` | "The Alliance wardens bar the archive gate: only Honoured rank in the Human Alliance may pass (you are Neutral)." |
| `gate_akkan_pale_cairn` | Akkan Horde (Gate-Warden) | `zone_dark_highlands` -> `zone_biome_tundra_cairn` | "The Horde gatewards bar the Pale Cairn: only Gate-Warden rank in the Akkan Horde may walk it (you are <current>)." |
| `gate_synthetic_frostpine_relay` | Synthetic Collective (Linked) | `zone_nexus_central` -> `zone_biome_taiga_stela` | "The Collective seal holds the relay shut: only Linked rank in the Synthetic Collective may enter (you are <current>)." |
| `gate_neutral_free_totem` | Neutral Freefolk (Road-Kept) | `zone_forest_meadow` -> `zone_biome_savanna_totem` | "The free road keeps its own counsel: only Road-Kept rank among the Neutral Freefolk may pass the totem (you are <current>)." |

At rank 2 the same door opens and lands the hero in the destination zone.

## Receipts

Existing paths extended, no parallel path and no weakened assertions:

- `game/tests/test_world_factions.gd`:
  - G -- rival table is the reciprocal ring Human<->Akkan and
    Synthetic<->Neutral, half rounded down, floor 0; raising one faction lowers
    its rival by the stated rule on both pairs, a 40-point deed raises Human 40
    and drops Akkan, and the rival never passes 0; pane line, quartermaster
    hand-in copy and gated giver copy all state the applied 7/20 and 5/10
    numbers; turn-in result carries `rival_faction_id`, `rival_before`,
    `rival_after` and `rival_loss`.
  - H -- every faction greets friendly at rank 2 or above, cold below rank 1,
    and base in between.
  - I -- all four rank-2 doors refuse at rank 1 with the in-voice reason in the
    gateway signal and summary, open at rank 2, and arrive in the destination
    zone.
- `game/tests/test_faction_panel.gd`: `RowRival` exists on the Human card,
  carries the rival wording, and `_leg_rival_line()` checks that the pane's
  7/20 numbers match the applied Akkan drop (40 -> 33) and floor (0).
- `game/tests/test_data_graph_receipt.gd`, `game/tests/test_data_graph_walker.gd`
  and `scripts/test_codex_graph.mjs`: updated graph pins for the new gateway
  records and the curated `factions.rival_faction_id` literal field.

## Frames opened

The probe `game/tests/probe_rival_frames.gd` (pinned in `scripts/testsets.conf`)
wrote four 1280x720 frames to `game/captures/agent/round26_frames/`. I opened and
checked all four after the last probe run:

1. `round26_factions_rival.png` -- Factions pane Human card with the rival line
   and current Akkan standing.
2. `round26_cold_greeting.png` -- real `DialogUI` cold Human quartermaster
   greeting.
3. `round26_door_closed.png` -- real `NotificationToast` warning card for the
   Alliance Archive Gate with the in-voice refusal and required/current rank.
4. `round26_door_open.png` -- clean green success toast: "The Alliance Archive
   Gate opens: you step through to Nexus Central." (fresh toast layer; no stale
   closed toast).

(These frames live under the gitignored captures directory.)

## Data graph and pins

- `game/core/schemas/faction.gd` and the four `game/data/factions/*.tres`
  records carry the rival ring; `game/core/schemas/gateway_data.gd` carries
  `refusal_text` and the `FACTION_RANK` branch; `dialogues.nodes` reaction
  fields are documented in `dialogue_data.gd`.
- Four new gateway records: gateways 11 -> 15 records. The mutual rival field
  is a symmetric lookup, not a DAG edge, so `scripts/gen-relations.mjs` curates
  `factions.rival_faction_id` as a literal; the curated declaration is 61
  families, 143 edges + 4 path + 1 deep (148), 0 baselines, 103 leaves.
  Merged with the other lanes on `cairn` (`22f974ee`), keeping the
  `gates.key_mount_ids` rename (generator curation aligned); merged edge hash
  is `521cde944f2dce08b73e2c4b0d136532ddbb100277abd8bdd70760f330fd0791`.
- Tresridge lint: 61 families, 1600 records, 5667 edges, 0 violations,
  0 warnings. `graph --against` previous declaration: 1 added, 1 removed,
  1 changed, 1 not inferable (all four expected residue changes; the new field
  is curated literal so there is no cycle).
- Codex graph report: 61 families, 1600 records, 5772 edges, 103 orphans,
  103 leaves, 0 check-first, 0 dangling, 0 baselines. Family hash
  `b3fff881450360a5348553ab56b5ca3402ab82d43a627925c5a4d23efc448476`; edge hash
  `521cde944f2dce08b73e2c4b0d136532ddbb100277abd8bdd70760f330fd0791`.
- `npm run sync:data` updated `src/data/godot_data.json` (gateways 15).
  `check:data`: mirror current, 103 manifest leaves, 103 declared leaves,
  103 graph orphans, 103 readers reachable (115 autoloads). `verify:codex`
  19/0; `test:codex-graph` 17/0; `check:docs-graph` OK.

## Gate set

Run for this round (same set as round 25):

- Godot import: pass.
- Smoke set: 26 passed, 0 failed.
- Focused tests: `test_world_factions`, `test_faction_panel`,
  `test_gateway_requirements`, `test_refusal_next_step`,
  `test_dialogue_weather_variants`, `test_data_graph_receipt`,
  `test_data_graph_walker`, plus the graph/data checks: pass.
- `npm run check:data`: pass (103/103/103 leaves, 115 autoloads).
- `npm run sync:data`: pass.
- `npm run test:codex-graph`: 17 passed, 0 failed.
- `npm run verify:codex`: 19 passed, 0 failed.
- Tresridge lint: 61 families, 1600 records, 5667 edges, 0 violations,
  0 warnings.
- Tresridge graph `--against` previous declaration: 1 added, 1 removed,
  1 changed, 1 not inferable.
- `npx tsc --noEmit`: pass.
- `python3 scripts/check_docs_links.py`: pass.
- `npm run check:docs-graph`: pass.
- `python3 scripts/task_ids.py check`: pass.
- `scripts/godot_test_runner.sh --lint-sets`: pass.
- Web export (`Web Default` pack): pass.

## What a player should check in a live client

1. Open the Factions pane on the Human card before handing anything in: read the
   `Rival:` line and note the current Akkan standing.
2. Hand in a 15-point offering or 40-point deed at the Haven quartermaster:
   Human rises by the full amount and Akkan drops by 7 or 20 (never below 0);
   the pane line updates its current standing.
3. Visit a faction quartermaster below rank 1: hear the cold greeting and see
   that rank wares stay locked; reach rank 2 and hear the friendly greeting.
4. Walk to the Alliance Archive Gate at Neutral standing and try to pass: the
   refusal toast names Honoured and current rank. Reach Honoured and pass: the
   gate opens and you arrive in Nexus Central.
5. Repeat the cold/refusal and rank-2 open check at the Pale Cairn gate, the
   Frostpine Relay gate and the Free Totem gate.
