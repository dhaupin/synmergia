# T0G2FQ-SYN-ZBSQH -- DATA round 17: graph drift closes and the re-dressed places get lore

Task key: `T0G2FQ-SYN-ZBSQH`. Branch `freebuff/data-r17` off `cairn`.
PR into `cairn`: **#537**.

## Graph drift

`gen-relations.mjs` with pinned `tresridge@1.2.0` now runs clean against the
tree after #525 and #533:

- `gliders` is declared as `GliderData`, not `MountData` (#525 made the family
  a `MountData` subclass). The record truth is kept, not reverted.
- `mail_posts.delivery_id` stays `kind: literal`, `required: false`. tresridge
  no longer reports it as residue, and the generator's literal branch used to
  drop the curated optionality when it created a new edge row. That branch now
  carries `required` from `CURATED` in both the update and create paths.
- `tests/support/data_graph_walker.gd` now follows the schema `extends` chain
  when it collects exported fields, so `GliderData` inherits `MountData`'s
  `id`, `currency_id`, `faction_id`, `movement_profile_id` and the rest. The
  naming lint and walker schema checks stay green without aliasing the family
  back to its parent.

Regenerated `relations.json` (62 families, 151 edges + 4 path + 1 deep),
`relation_families.gd`, `labs/data-authoring-baseline.md`, leaf manifest
(stays 108) and `src/data/godot_data.json`.

## Landmark lore

Two new readable `lore_sources` records stand at the re-dressed biome
landmarks, each with its own plaque text in the world voice:

- `lore_emberreach_arch_boundary` -- "Boundary Stone at the Emberreach Arch"
  (`landmark_biome_badlands_arch`): who set the survey stone, that no builder
  raised the arch, how wind cut the span and left the hoodoo spines and fallen
  slabs.
- `lore_drowned_causeway_crossing` -- "Fen Marker at the Drowned Causeway"
  (`landmark_biome_swamp_causeway`): the fen cutters laid the causeway, the
  middle span gave way, the fen kept the ends and waymarker, and why the deck
  is split and the reeds have closed in.

`LoreSourceData` gained optional `landmark_id`. `GlobeWorld._build_hub_readables`
routes a landmark source to `_spawn_landmark_lore_prop`, which seats it on the
drawn ground in that landmark's own tangent frame (`world_offset` is local
there) and only on a landmark the world built. Hub lore sources still stand at
the zone bind point.

- Graph: optional `lore_sources.landmark_id -> landmarks` edge in
  `scripts/gen-relations.mjs`.
- `test_content_reachability` gained the readables leg: every lore source must
  resolve its zone, its landmark (placed main-world, built by the biome
  landmark builder, in the source's own zone) and the globe's landmark readable
  door; two negative controls prove unknown zones/landmarks and a landmark the
  world does not build are refused.
- `test_world_boards_and_lore` now pins 14 hub sources plus 2 landmark
  readables, and proves each landmark readable names a placed main-world
  landmark in its own zone; hub lore checks (one per hub zone) are unchanged.
- Graph pins updated in `test_data_graph_receipt.gd`,
  `test_data_graph_walker.gd` and `scripts/test_codex_graph.mjs` (62 families,
  1732 records, 7166 codex edges, 156 declared edges, 108 leaves/orphans).

## Day-rollover gate fix

CI on 2027-01-01 went red in `test_meadow_rocks_t146` (g3: spawn-lake kelp
count 0) and `probe_scatter_ground_law` (g4). Both tests were green on the
2026-12-31 base and fail on the base clean checkout after the UTC day
boundary: `PropLayer` salts its grass RNG with the UTC day number
(`_decor_salt = int(Time.get_unix_time_from_system()) / 86400`), and the two
tests did not pin it (unlike `test_grass_receipt_t160.gd`). Both now set
`_decor_salt = 0` after `configure`, so the rolls are day-independent.

- Verified on a clean base worktree (no `.godot`, fresh import): before the
  pin both tests fail with the CI message; with the pin
  `test_meadow_rocks_t146` PASS (24 s) and `probe_scatter_ground_law` PASS
  (92 s).

## Gates

- Focused Godot (JOBS=2): `test_content_reachability`,
  `test_world_boards_and_lore`, `test_data_graph_receipt`,
  `test_data_graph_walker`, `test_data_naming_lint`, `test_world_place_stories`,
  `test_world_quests`, `test_world_factions`, `test_dead_content_wiring`
  PASS (9/9).
- Node: `npm run test:codex-graph` 17/17 PASS, `npm run check:docs-graph` OK,
  `npm run check:data` OK, `npm run verify:codex` 19/19 PASS,
  `npm run build` PASS.
- `scripts/tasks_gate.sh`: PASS.
- Interactive live client was skipped; receipts are headless only.
