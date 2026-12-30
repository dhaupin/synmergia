# T140-SYN-KX3ND — Round 9 finishes the orphan tranche

Task key: `T140-SYN-KX3ND`. Branch cut from latest `cairn` at `f164fc35`
(including the World round 14 feature `07ffbb13` and doc fix `7f58566d`).

Round 9 audits the last 22 non-leaf orphans: 5 `calibration` tiers and 17
`roots/*` records. Every record was checked against its real runtime reader,
not its description. Result: **16 cut, 6 runtime-config leaves, 0 newly wired,
0 new edges**. Non-leaf orphans are now **0**; the 111 remaining orphans are
all documented leaves with a named reader. `baselines` stays `[]`.

## Per-record verdicts

| Record | Verdict | Reader or reason |
|---|---|---|
| `calibration/calibration_local.tres` | **cut** | Tier loader is `DataService.load_calibration` / `get_calibration_tier`; only callers are `game/tests/probe_calibration.gd` and `game/core/frame/srv/test_star_cells.gd`. No runtime service selects a tier. |
| `calibration/calibration_world.tres` | **cut** | Same test/probe-only selection (`probe_calibration.gd`). No runtime reader. |
| `calibration/calibration_system.tres` | **cut** | Same test/probe-only selection (`probe_calibration.gd`). No runtime reader. |
| `calibration/calibration_galaxy.tres` | **cut** | Selected only by `test_star_cells.gd` and `probe_calibration.gd`; `star_cells.gd` itself reads no tier resource. |
| `calibration/calibration_universe.tres` | **cut** | Selected only by `test_star_cells.gd` and `probe_calibration.gd`; the runtime clock is `SignService.sky_epoch_days()`, not this record. |
| `roots/world/parameters/disabled_content_packs.tres` | **leaf** | `ShardParameters.load_definitions` scans it at autoload `_ready`; `ContentPacks.disabled_set` reads it through `ShardParameters.get_param`; `/contentpack` writes it through `ContentPacks.write_disabled`. |
| `roots/world/parameters/level_cap_override.tres` | **leaf** | `ShardParameters.load_definitions` scans it; `ShardManager._apply_shard_tuning` calls `ShardTuning.apply`, which reads it into `LevelCurve`. |
| `roots/world/parameters/xp_ratio_override.tres` | **leaf** | `ShardParameters.load_definitions` scans it; `ShardManager._apply_shard_tuning` calls `ShardTuning.apply`, which reads it into `LevelCurve`. |
| `roots/world/parameters/boss_defeated.tres` | **cut** | No runtime code reads this name; only `test_critical_params.gd` used it as a sample definition. |
| `roots/world/parameters/respawn_rate_modifier.tres` | **cut** | No runtime code reads this name; only `test_critical_params.gd` used it as a non-critical sample. |
| `roots/world/parameters/season_active.tres` | **cut** | No runtime code reads this name; only `test_critical_params.gd` loaded it. |
| `roots/world/parameters/world_event_active.tres` | **cut** | No runtime code reads this name; only `test_critical_params.gd` used it as a non-critical sample. |
| `roots/world/instance_types/arena.tres` | **leaf** | `OpenSeedRegistry._load_instance_types` scans it into the TTL cache; `get_ttl_for_type("arena")` returns 180000 (used by the reconnect-window path). |
| `roots/world/instance_types/dungeon.tres` | **leaf** | `OpenSeedRegistry._load_instance_types` scans it; `LoginService.build_seed_receipt` registers and looks up instances with the default `"dungeon"` type, whose TTL is 300000. |
| `roots/world/instance_types/raid.tres` | **leaf** | `OpenSeedRegistry._load_instance_types` scans it into the TTL cache; `get_ttl_for_type("raid")` returns 300000. |
| `roots/world/seed.tres` | **cut** | Only schema tests loaded this sample; runtime uses `SeedSchema.new()` and `SeedChain.build_seed_tree`. |
| `roots/world/state.tres` | **cut** | Only schema tests loaded this sample; runtime uses `StateSchema.new()` in `StateTree`, `ProgressBridge` and `WorldStateProjection`. |
| `roots/world/scope_hierarchy.tres` | **cut** | Only `probe_hierarchy_roundtrip.gd` wrote/loaded it; `ScopeEngine.load_hierarchy` has no runtime caller. |
| `roots/instance/environment.tres` | **cut** | Only named as an `environment_path` in the unwired `scope_hierarchy.tres`; not loaded by any runtime code. |
| `roots/player/environment.tres` | **cut** | Same: only named by the unwired scope hierarchy; no runtime reader. |
| `roots/shard/environment.tres` | **cut** | Same: only named by the unwired scope hierarchy; no runtime reader. |
| `roots/world/environment.tres` | **cut** | Same: only named by the unwired scope hierarchy; no runtime reader. |

**Totals:** 22 audited = **16 cut + 6 leaves + 0 wired**. No gameplay was
invented. The 5 tier cuts remove the `calibration` family directory, so the
declaration drops from 59 to 58 families.

## Runtime proof and test updates

- `game/tests/test_dead_content_wiring.gd` gains round 9 legs: all 16 cut
  records absent, no calibration tier loads, the four cut parameters are not
  in `ShardParameters`, the three live parameters load as critical
  definitions, `ContentPacks` reads `disabled_content_packs`, and
  `OpenSeedRegistry.get_ttl_for_type` returns the authored dungeon/arena/raid
  TTLs. No runtime data record names a cut tier or parameter id.
- `game/tests/probe_calibration.gd` now proves the five tiers are cut and keeps
  the two real clock/horizon runtime laws measured live.
- `game/core/frame/srv/test_star_cells.gd` keeps star-cell and folded-shell
  coverage; its galaxy anchor uses the NSC-9 constant and asserts the two old
  tier records are cut.
- `game/tests/test_critical_params.gd` tests the three live critical
  definitions and uses synthetic in-memory definitions for the non-critical
  queue/coalesce path (no test-only file kept).
- `test_seed_schema.gd`, `test_state_schema.gd`,
  `core/frame/kv/test_frame_seed_schema.gd` and
  `test_frame_state_schema.gd` assert the two sample records are cut;
  `probe_hierarchy_roundtrip.gd` writes its roundtrip file under `user://`.
- The `SkillBook` loot rows and sigil sink offer-id relations from round 8 are
  untouched; their dead-content wiring checks and graph pins still pass.

## Graph before/after

Regenerated with tresridge 1.2.0 (`TRESRIDGE=/tmp/tres112/node_modules/tresridge/bin/cli.mjs node scripts/gen-relations.mjs --write`) and mirrored with `npm run sync:data`.

| Measure | Before (round 8, current cairn) | After (round 9) |
|---|---:|---:|
| Families | 59 | 58 |
| Records | 1459 | 1443 |
| Walked Codex edges | 3597 | 3597 |
| Orphans | 127 | 111 |
| Check-first | 0 | 0 |
| Declared leaves | 105 | 111 |
| Non-leaf orphans | 22 | 0 |
| Dangling values | 0 | 0 |
| Baselined dangling | 0 | 0 |
| Baseline entries | 0 | 0 |

All 111 remaining orphans are declared leaves with a reader/reason. The six
new round 9 leaves live in `scripts/gen-relations.mjs`; the Codex graph receipt
checks every leaf is a real orphan with a non-empty reason and pins the two
round 8 inferred relations (`items.book_skill_id -> skills`,
`balance.sinks.offer_id` literal + `balance.sinks.sink_id` union).

Pins updated: `game/data/relations.json` (including `baselines: []`),
`game/core/data/relation_families.gd`, `labs/data-authoring-baseline.md`,
`scripts/test_codex_graph.mjs` (58 families, 1443 records, 3597 edges, 111
orphans/leaves, new hashes and six root-leaf assertions),
`scripts/verify_codex.mjs`, `game/tests/test_data_graph_receipt.gd`
(58/111 and family hash), `game/tests/test_data_graph_walker.gd`, and
`src/data/godot_data.json`.

## Gates

- import: exit 0, 0 script/parse errors (only the benign host fontconfig notice)
- smoke set: 25/25 passed
- `--lint-sets`: OK (825 names declared, 878 runnable tests, 53 pinned)
- `check_docs_links.py`: OK (365 files)
- `task_ids.py check`: OK (106 rows, max T140 after this row)
- `npm run sync:data` + `npm run check:data`: mirror current (58 categories)
- `npm run test:codex-graph`: 14 passed, 0 failed
- `npm run verify:codex`: 18 passed, 0 failed
- tresridge lint: 58 families, 1443 records, 3580 edges, 0 violations / 0 warnings
- tresridge graph `--against` previous `cairn` declaration: 0 added, 0 removed,
  0 changed, 1 not inferable (`achievements.required_achievements`, declared
  and still in the tree)
- `npx tsc --noEmit`: clean
- focused Godot receipts: `test_dead_content_wiring` 71/0, `probe_calibration`
  7/0, `test_critical_params`, `test_open_seed_ttl`, `test_shard_tuning`,
  `test_shard_tuning_admin`, `test_seed_schema`, `test_state_schema`,
  `probe_hierarchy_roundtrip`, `test_star_cells`, both frame schema tests,
  `test_data_graph_receipt` 46/0, `test_data_graph_walker` 14/0,
  `test_data_family_parity`, `test_data_naming_lint`,
  `test_content_ref_integrity` all exit 0

## What the next data round should be

No non-leaf orphan work remains, so the next data round should shift from
orphan cleanup to guarding the closed state: pin the new `SkillBook` records
and respawn sink offers against drift, add a regression check that new
`roots/*` or runtime-config records must either gain a named reader or a
declared leaf reason, and review the remaining 111 leaf reasons for readers
that may have moved. The 5 cut calibration tiers and 16 cut test-only records
need no replacement unless a real runtime consumer is designed.
