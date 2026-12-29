# T113-SYN-ZRCJV -- data graph step 2: loader reads the declaration, generic walker replaces bespoke lint scanners

Task key: `T113-SYN-ZRCJV` (`task_ids.py next --lane SYN --offline`; absent
from `origin/cairn` at `d6f9caae` before the push). Branch off latest `cairn`
after T112 (PR #414). Scope: (1) make `DataService` read family/category
metadata from the declaration with one declared-family scan, and (2) replace
`test_data_naming_lint.gd`'s bespoke cross-reference scanners with one generic
walker over `relations.json`. No record, id, field, stat or gameplay value
changed.

## 1. Declaration-driven loader

- `scripts/gen-relations.mjs` gained `FAMILY_CATEGORY` (41 categories). Each
  family row in `game/data/relations.json` and generated
  `game/core/data/relation_families.gd` now carries `category`, and the
  generated table exports `CATEGORIES` and `CATEGORY_FAMILIES`.
- `game/core/services/data_service.gd`: removed `CATEGORY_LOADERS` and all
  hand `_scan_directory` calls. One `_scan_family(key, subdir)` door scans a
  declared family; `_scan_category(category)` loops the generated
  `CATEGORY_FAMILIES`; `_ensure` validates against `RelationFamilies.CATEGORIES`;
  `_load_category` derives `load_<category>` (with items -> furnishings and
  skills -> recipes as before).
- **Behavior proof:** loader snapshot (`47` resource dicts with record counts
  and content hashes) taken before and after the loader change is
  byte-identical (`diff` rc=0). Examples: `_items 320`, `_skills 259`,
  `_models 104`, `_enemies 32`, `_quests 43`, `_recipes 40`, `_npcs 20`,
  `_zones 19`, `_mounts 17`, `_security_gates 15`, `_furnishings 11`,
  `_gateways 11`; admin census 27/0 including 41/41 categories.
- `test_data_family_parity.gd` updated: 22/0 (no `_scan_directory`, no
  `CATEGORY_LOADERS`, every literal scan target declared, category metadata
  matches JSON/GD, every category has a loader).

## 2. Generic data-graph walker

- New `game/tests/support/data_graph_walker.gd`: loads the declaration, indexes
  every declared family's records once, extracts each declared edge value, and
  reports:
  - **dangling refs** (hard vs baselined)
  - **orphans** (edge-targeted family records named by no declared edge, code
    site or display-name door; named exemptions supported)
  - **cycles** (same-field relation chains)
  - **schema-field coverage** (edge fields declared on schema, record fields
    declared on schema, every record `_id`/`_ids` field has an edge)
- New `game/tests/test_data_graph_walker.gd` (`[data]`): 14/0, including
  negative controls for a bogus edge field, an invented orphan record and a
  closed relation loop.
- `game/tests/test_data_naming_lint.gd`: 2611 -> 2214 lines, 68/0. Its
  bespoke cross-ref scanners (NPC zones, quest refs, offerings/dialogue refs,
  zone rosters, gateway refs, quest-item refs, hitbox refs, skill effect refs,
  achievement title/chain refs, phantom fields, species zone, orphan
  dialogues/items, loot rows/orphans) are replaced by walker assertions; canon,
  naming style, domain laws, quest reachability/symmetry and dialog/skill
  semantics stay.

## 3. Walkers findings

- 59 families, 120 edges, 0 load errors; 1344 records walked.
- Dangling refs: **0 hard**, 13 baselined (4 baseline rows: `sigil_sink_catalog`
  sinks, `loot_skill_books` book ids, two title route labels).
- Cycles: **0**.
- Schema-field coverage: **0** bad edges, **0** uncovered `_id` fields,
  **0** phantom fields (10 declared edges have no current non-empty value,
  informational only).
- Orphans: **0** in declaration-gated scopes (dialogues, loot tables, items,
  class-owned skills). Other edge-less records are code/test-owned content in
  families owned by other gates; no data fix was needed and none was made.

## 4. Gates

- `godot --headless --path game --import` rc=0.
- `test_data_graph_walker` 14/0; `test_data_naming_lint` 68/0;
  `test_data_family_parity` 22/0; `test_admin_data_census` 27/0;
  `test_data_graph_receipt` 38/0.
- Smoke set: 25 passed, 0 failed.
- `sh scripts/godot_test_runner.sh --lint-sets` OK.
- `npm run sync:data` + `npm run check:data` OK.
- `python3 scripts/check_docs_links.py` OK; `python3 scripts/task_ids.py check` OK.
- `tresridge@1.2.0` lint and graph `--against` check OK.
- Frames viewed: none (data/loader/lint only, no rendered change).

Left for data graph step 3: publish the declaration to the Codex (a "Related"
panel per record driven by the graph) and turn `data-authoring-baseline.md`
section 4's prose cross-reference tables into generated tables; optionally let
`sync_godot_data.ts` read the same generated category table.
