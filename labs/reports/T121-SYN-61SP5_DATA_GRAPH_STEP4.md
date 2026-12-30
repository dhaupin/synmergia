# T121-SYN-61SP5 - Data graph step 4: public graph report and generated section 2

Task key: `T121-SYN-61SP5` (`task_ids.py next --lane SYN --offline`; absent
from latest `cairn` at `62f73098` before the push). Branch cut from latest
`cairn` after fetching `62f73098` (world round 6, PR #422). Scope: publish the
graph at `/codex/graph`, generate baseline section 2 from `relations.json`, and
flag real orphan authoring gaps plainly. No record, id, field or gameplay value
changed.

## 1. Regenerate and sync

- `TRESRIDGE=/tmp/tres112/node_modules/tresridge/bin/cli.mjs node
  scripts/gen-relations.mjs --write` regenerated `game/data/relations.json`,
  `game/core/data/relation_families.gd`, and baseline sections 2 and 4 from the
  post-world-round-6 tree: 59 families, 121 declared edge rules, 5 baselines.
- `npm run sync:data` refreshed `src/data/godot_data.json` (59 categories,
  1,423 canonical records). The embedded `graph` now also carries the 5
  baselines so the page can show them.
- **Sync parser fix (needed for honest graph counts).** `parseTresFile` used to
  stop a multiline value at the first line that ended with `]`/`}`, which
  truncated nested arrays and dicts (`loot_tables.entries`, `dialogue.nodes`,
  and `Array[Dictionary]([...])` balance tables). It now tracks bracket depth
  outside quoted strings. The related panel resolves more real links (2,209
  resolved link rows after the fix) and the graph page's edge-value count
  matches the tresridge lint total of 3,262. Only the web mirror changed; no
  `.tres` file changed.

## 2. `/codex/graph`

- `src/lib/codex.ts` exports `graphReport()`, built once from the embedded
  `graph` declaration and the same payload records the Related panel reads:
  - totals: 59 families, 1,423 records, 3,262 edge values, 190 orphans,
    13 dangling references (all covered by 5 baselines).
  - family table: record count and edge-value count per family (all 59), with
    schema, id prefix and Codex category in the expanded row.
  - orphans: entries with zero outgoing and zero incoming links. Grouped by
    family; orphans in a family that some declared edge targets are marked
    "check first" (97 of 190). The page says plainly that the list is not a
    bug list, and that "check first" records are the likely missing links.
  - dangling references: every unresolved reference value grouped by record and
    field, with its baseline expiry and reason. Unbaselined breaks would show
    a red warning; currently none. All 5 acknowledged baselines are listed with
    their matching dangling-value counts.
- `src/pages/CodexGraphPage.tsx` renders the page; `App.tsx` adds the route,
  `routeMeta.ts` + `ssr.config.js` add the title/description, and the Codex
  header links "Data graph". No count or list is hand-written: adding a family,
  record or edge changes the page on the next sync.

## 3. Generated baseline section 2

- `scripts/data_graph_docs.mjs` renders section 2 (`2.1 Declared families (59)`)
  from `relations.json`: family directory, id prefix (or `(none)`), and schema
  (or `(see section 3)`). `updateBaselineDoc` rewrites sections 2 and 4;
  `docGraphDiff` reports the section (`2` or `4`) and first differing line.
- `scripts/check_data_graph_docs.mjs`, `scripts/gen-relations.mjs`,
  `scripts/verify_codex.mjs` and `docs-ci.yml` now cover both sections.

## 4. Receipt

- `scripts/test_codex_graph.mjs` (`npm run test:codex-graph`, 9/0) now pins:
  - graph totals and all 59 family record/edge counts (hash), against the
    generated declaration;
  - the 190-entry orphan list and 97 "check first" list (hashes), proves each
    orphan exists and has no links, and pins `consumables:elixir_gloamward` as
    a targeted orphan;
  - the 13 dangling values with their 5 baselines (hashes + per-baseline
    counts), and that every dangling value is baselined;
  - baseline section 2 and 4 agreement plus negative controls for a stale
    section-4 row, a stale section-2 family row, and a changed graph.
- `verify:codex` 16/0 adds the embedded-baseline check and checks both doc
  sections.

## 5. Frames viewed

Dev server on the reserved preview port 3007, preview browser at
`/codex/graph`:
- at rest: header, 5 total cards (59 / 1,423 / 3,262 / 190 / 13) and family
  list (`game/captures/agent/codex_step4_at_rest.png`);
- one family expanded: `npc` NPCs row open with Schema `NPCData`, id prefix
  `(none)`, Codex category `npcs`, 20 records / 125 edge values
  (`game/captures/agent/codex_step4_family_expanded.png`);
- dangling section: all 13 values covered by baselines, `sigil_sink_catalog`
  (4 values) and `loot_skill_books` (6 values) with baseline expiry and reason
  shown (`game/captures/agent/codex_step4_dangling.png`).

Screenshots are gitignored under `game/captures/agent/`.

## 6. Gates

- Godot import rc=0; smoke 25/0.
- `test_data_naming_lint` 68/0; `test_data_family_parity` 22/0;
  `test_data_graph_walker` 14/0; `test_data_graph_receipt` 39/0;
  `--lint-sets` OK (813 names, 866 runnable, 53 untriaged).
- `npm run test:codex-graph` 9/0; `npm run verify:codex` 16/0;
  `tsc --noEmit` rc=0; `npm run check:docs-graph` OK (59 families, 121 edges,
  5 baselines); `check_docs_links.py` OK (341 files); `task_ids.py check` OK
  (104 rows, max T121); `npm run sync:data` + `check:data` OK (59 categories).
- tresridge 1.2.0 lint: 59 families, 1,423 records, 3,262 edges, 0 violations,
  0 warnings. `graph --against game/data/relations.json`: 0 added, 0 removed,
  0 changed, 0 not inferable.

## 7. What data round 5 should be

Use the new public report as the worklist: close the 97 "check first" orphan
records by adding the missing declared edges/links, not by loosening the graph.
Start with the clear gaps the page names: 6 consumables (potions/elixirs),
2 items, 15 skills and 8 status effects that no declared edge reaches, plus
25 models that furnishings/markers only point at through undeclared paths
(`model_path`, code-owned placements). Declare the missing edges where a real
reference exists, add the missing references where an author forgot one, and
regenerate the graph so the page's orphan count drops with a pinned receipt.
