# T118-SYN-GZ67R -- data graph step 3: Codex Related panel, generated baseline cross-reference tables

Task key: `T118-SYN-GZ67R` (`task_ids.py next --lane SYN --offline`; absent
from `origin/cairn` at `57a1c034` before the push). Branch off latest `cairn`
after pulling T114-T117 (scale, experiences, world rounds and the new
`dialogue_variants.weather_event` edge). Scope: publish the declaration to the
web Codex and to `labs/data-authoring-baseline.md` section 4, and let
`sync_godot_data.ts` read the generated category table. No record, id, field
or gameplay value changed.

## 1. Regenerate the declaration

- `TRESRIDGE=/tmp/tres112/node_modules/tresridge/bin/cli.mjs node
  scripts/gen-relations.mjs --write` regenerated `game/data/relations.json`,
  `game/core/data/relation_families.gd` and baseline section 4.
- The tree declares **59 families, 121 edges** (110 references + 11 literal
  rows), **5 baselines**. `dialogue_variants.weather_event -> weather_events`
  (ref, optional) is present and now flows into the Codex panel.
- Regeneration also dropped 11 stale `note` keys on literal rows (the
  generator has not written them since the pinned standard refused unread
  keys); no family or edge changed. The receipt's pinned hashes still match.

## 2. Codex "Related" panel

- **Generated data.** `scripts/sync_godot_data.ts` now reads
  `game/data/relations.json` directly. It embeds `graph: { families, edges }`
  in `src/data/godot_data.json` and takes its category list from the family
  rows' generated `codexCategory` (`npc -> npcs`), replacing its own directory
  override list. `src/data/godot_data.json` gained only `graph` and
  `lastSyncedAt`; a full diff against HEAD shows zero record changes.
- **Graph walk in the viewer.** `src/lib/codex.ts` builds the related index
  from the embedded declaration and each record's own authored fields. It
  mirrors the Godot walker's edge extraction (`ref`, `refs`, `nested`,
  two-part paths, arrays and dictionaries), resolves unions across item
  families, maps aliases to the canonical Codex entry, and ignores `literal`
  rows. No edge or family list lives in the Codex code, so a new family in
  `relations.json` appears with no UI edit.
- **Panel.** Every `CodexPage` entry shows a **Related** section with
  "Points to" (outgoing, grouped by target family) and "Pointed to by"
  (incoming, grouped by source family), each link a button showing the target
  record name and its edge field(s). Clicking a link switches category and
  selects that entry. A record with no edges says "No declared links to or
  from this record." — no empty box.
- **Counts.** 1400 entries; 1194 entries have links; 206 are leaves; 3932
  directed links; 0 broken links (every target entry exists).

## 3. Generated baseline section 4

- `scripts/data_graph_docs.mjs` renders section 4 from `relations.json`:
  4.1 declared references (110 rows: family, field, kind, target, required),
  4.2 literal fields not references (11 rows), 4.3 acknowledged breaks
  (5 baseline rows with expiry and reason). `scripts/gen-relations.mjs
  --write` rewrites the section on every regeneration.
- `scripts/check_data_graph_docs.mjs` compares the doc section to the graph and
  fails with the first differing line. It runs in `npm run verify:codex`
  (part of `npm run build`) and in `docs-ci.yml` on relevant path changes.
- The old prose in section 4 is gone; section 2's id-prefix table is still
  hand-written (left for a later round).

## 4. Receipt

- `scripts/test_codex_graph.mjs` (`npm run test:codex-graph`, 6/6):
  - pins the full Village Elder panel (32 links: 16 outgoing, 16 incoming,
    groups/counts and a content hash);
  - pins the leaf `signs:sign_the_awakening` (0 links, entry exists);
  - pins banker and wolf panels in both directions;
  - pins the world-lane `dialogue_variants.weather_event` edge
    (`variant_apothecary_bloom -> weather_events:bloom_stir`);
  - proves every panel link resolves to a real Codex entry and groups are
    non-empty;
  - proves the doc/graph check passes now and fails on a stale doc row or a
    removed graph edge, and that regeneration restores the doc exactly.
- `scripts/verify_codex.mjs` 15/0 adds graph-presence, per-family
  `codexCategory`, and doc/graph agreement checks.

## 5. Frames viewed (web dev server on the reserved preview port)

Screenshots saved for review (gitignored under `game/captures/agent/`):

- `codex_step3_before.png` -- Codex default view with the category rail.
- `codex_step3_elder.png` -- NPCs > Village Elder, **Related** outgoing
  ("Points to": Dialogues 1, Models 1, Quests 13, Zones 1) each with its edge
  field caption.
- `codex_step3_elder_reverse.png` -- the same record scrolled to "Pointed to
  by": Balance 1, Dialogues 1, Quests 13, World Content 1, with reverse fields
  (`giver_npc_id, turn_in_npc_id`, `town_npcs.npc_id`, ...).
- `codex_step3_leaf.png` -- Signs > The Awakening with the plain line "No
  declared links to or from this record."
- Clicked "Village Elder Greeting" in the panel: the page switched to the
  Dialogues category and selected that entry, confirming cross-category link
  navigation.

## 6. Checks

- `godot --headless --path game --import` rc=0.
- `test_data_naming_lint` 68/0; `test_data_family_parity` 22/0;
  `test_data_graph_walker` 14/0; `test_data_graph_receipt` 39/0.
- Smoke set: 25 passed, 0 failed.
- `sh scripts/godot_test_runner.sh --lint-sets` OK (813 names, 866 runnable,
  53 untriaged).
- `npm run test:codex-graph` 6/0; `npm run verify:codex` 15/0;
  `node scripts/check_data_graph_docs.mjs` OK; `npx tsc --noEmit` rc=0.
- `npm run sync:data` + `npm run check:data` OK (59 categories, mirror
  current).
- `python3 scripts/check_docs_links.py` OK (338 files);
  `python3 scripts/task_ids.py check` OK (102 rows, max T118).
- `tresridge@1.2.0` lint: 59 families, 1400 records, 2955 edges, 0 violations,
  0 warnings. Graph `--against`: 0 added, 0 removed, 0 changed, 0 not
  inferable.

Left for data round 4: make the graph itself public -- the Step 3
orphan/dangling/baseline report at `/codex/graph` from the same embedded
declaration, plus generating section 2's family/prefix table from
`relations.json` so the whole baseline is generated.
