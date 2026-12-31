# T161-SYN-EK3E2 -- world lane round 26: rival standing, rank reactions, rank-gated places

- **Rival standing:** added `rival_faction_id`, `rival_loss_fraction = 0.5` and
  `rival_floor = 0` to `FactionData` and the four `faction_*.tres` records.
  Rival ring: Human Alliance <-> Akkan Horde (the old quarrel over waking the
  network versus guarding the Convergence gates) and Synthetic Collective <->
  Neutral Freefolk (machines/kin versus the unclaimed open road). Every positive
  gain lowers the rival by `floor(gain * 0.5)`, never below 0; +15/-7, +40/-20,
  +10/-5, +20/-10. Sets and losses do not trigger rivalry, and the rival write
  does not cascade. `FactionManager.turn_in_reputation_source` reports
  `rival_faction_id`, `rival_before`, `rival_after`, `rival_loss`.
- **Pane:** the Factions pane Human card shows a wrapped `RowRival` line from
  `FactionManager.rival_line()` with the rival, half/down/floor rule, 15 -> 7
  and 40 -> 20 examples, 10 -> 5 and 20 -> 10 chain steps, and current rival
  standing, so the effect is visible before a turn-in.
- **Rank reactions:** each quartermaster root in the existing dialogue trees
  carries `reaction_faction`, `friendly_rank = 2`, `friendly_text`,
  `cold_rank = 0`, `cold_text`; `DialogService._rank_reaction_text()` resolves
  the line from current rank when served. No new dialogue variant records.
  Cold text says rank wares stay locked and the faction's rank-2 gate stays
  barred/shut; friendly text at rank 2+ opens the welcome.
- **Rank-gated places:** four new gateway records reuse
  `GatewayData.activation_requirement = FACTION_RANK` with
  `requirement_value_int = 2` and add `refusal_text` with `{rank}`, `{faction}`
  and `{current}` placeholders; the refusal reason is shown in a warning toast
  through `WorldService` -> `NotificationService`:
  - `gate_human_archive`: Haven village center -> Nexus Central, Honoured
    (Human Alliance).
  - `gate_akkan_pale_cairn`: dark highlands -> tundra cairn, Gate-Warden
    (Akkan Horde).
  - `gate_synthetic_frostpine_relay`: Nexus Central -> Stela taiga, Linked
    (Synthetic Collective).
  - `gate_neutral_free_totem`: forest meadow -> savanna totem, Road-Kept
    (Neutral Freefolk).
  Each refuses below rank 2 in voice with required and current rank, and opens
  at rank 2. Discount math is unchanged.
- **Rival copy in chains and quartermasters:** quartermaster hand-in pages state
  the 7/20 rival fractions; both gated giver hub texts state the 5/10 chain step
  fractions; same numbers as the pane. Purpose substrings and existing gating
  text preserved.
- **Receipts:** `test_world_factions.gd` extended with sections G (rival
  table/rule/floor/turn-in/pane/chains copy), H (rank reactions cold/base/
  friendly/top) and I (all four doors refuse at rank 1 with in-voice signal
  reason, open at rank 2, and arrive). `test_faction_panel.gd` asserts
  `RowRival` and that pane 7/20 numbers match applied Akkan drop 40 -> 33 and
  floor 0. `probe_rival_frames.gd` added and pinned (10 ok, 0 failed) and wrote
  four 1280x720 frames: `round26_factions_rival.png`,
  `round26_cold_greeting.png`, `round26_door_closed.png`,
  `round26_door_open.png`.
- **Graph/data:** curated `factions.rival_faction_id` as a literal (mutual
  rival ring is not a DAG edge); four new gateway records bring gateways to 15.
  Ran `gen-relations.mjs --write` and `sync:data`. Declaration: 61 families,
  143 edges + 4 path + 1 deep (148), 0 baselines, 103 leaves. Codex graph:
  1600 records, 5772 edges, 103 orphans/leaves, 0 dangling; family hash
  `b3fff881450360a5348553ab56b5ca3402ab82d43a627925c5a4d23efc448476`; edge hash
  `521cde944f2dce08b73e2c4b0d136532ddbb100277abd8bdd70760f330fd0791`.
  Updated pins in `test_data_graph_receipt.gd`, `test_data_graph_walker.gd`,
  `scripts/test_codex_graph.mjs` and baseline doc sections 2 and 4.
- **Gate set:** import, smoke 26/0, focused tests, check:data, sync:data,
  test:codex-graph 17/0, verify:codex 19/0, tresridge lint (61 families, 1600
  records, 5667 edges, 0/0), graph --against (1 added, 1 removed, 1 changed,
  1 not inferable), tsc, docs links, docs graph, task IDs, lint-sets and web
  export all pass. Report:
  `labs/reports/T161-SYN-EK3E2_WORLD_RIVALS.md`.
