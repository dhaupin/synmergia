// Generate the family/prefix table (section 2) and cross-reference tables
// (section 4) of labs/data-authoring-baseline.md from game/data/relations.json,
// and check that the doc and the graph agree.
//
// Both sections used to be prose that drifted from the declaration. They are
// now build output: `scripts/gen-relations.mjs --write` rewrites them, and
// `scripts/check_data_graph_docs.mjs` (also called by verify_codex.mjs and
// docs-ci) fails when the two disagree.

import { readFileSync, writeFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const HERE = dirname(fileURLToPath(import.meta.url));
export const REPO = join(HERE, '..');
export const BASELINE_DOC = join(REPO, 'labs', 'data-authoring-baseline.md');
export const DECLARATION = join(REPO, 'game', 'data', 'relations.json');

export const SECTION2_HEADING = '## 2. The id / filename law';
export const SECTION2_NEXT = '## 3. Schemas';
export const SECTION_HEADING = '## 4. Cross-reference rules';
export const NEXT_HEADING = '## 5. The gate';

const cell = (v) => String(v ?? '').replace(/\|/g, '\\|').replace(/\s+/g, ' ').trim();
const code = (v) => `\`${cell(v)}\``;

function targetText(target) {
  if (Array.isArray(target)) return target.map(code).join(', ');
  return target ? code(target) : '';
}

export function renderBaselineSection2(decl) {
  const families = (decl.families || []).slice().sort((a, b) =>
    String(a.key || '').localeCompare(String(b.key || '')),
  );
  const lines = [];
  lines.push(SECTION2_HEADING);
  lines.push('');
  lines.push('> Generated from `game/data/relations.json` by `scripts/gen-relations.mjs`.');
  lines.push('> Do not edit by hand. Run `npm run gen:relations` to regenerate this section,');
  lines.push('> and `node scripts/check_data_graph_docs.mjs` to prove the doc matches the graph.');
  lines.push('');
  lines.push("The id in the file is the file's basename without `.tres`. Filename == id,");
  lines.push('always, for every prefixed family.');
  lines.push('');
  lines.push(`### 2.1 Declared families (${families.length})`);
  lines.push('');
  lines.push('| Family dir (`game/data/`) | id prefix | Schema |');
  lines.push('|---|---|---|');
  for (const f of families) {
    const key = String(f.key || '');
    const prefix = f.idPrefix ? code(f.idPrefix) : '(none)';
    const schema = f.schema ? code(f.schema) : '(see section 3)';
    lines.push(`| ${code(key)} | ${prefix} | ${schema} |`);
  }
  lines.push('');
  lines.push('A family with no id prefix uses bare or schema-prefixed ids. When in doubt,');
  lines.push('copy a neighbour in the same folder.');
  lines.push('');
  lines.push('Ids are unique across the whole repo. Grep before you name:');
  lines.push('');
  lines.push('```');
  lines.push("grep -rn 'id = \"your_new_id\"' game/data");
  lines.push('```');
  lines.push('');
  lines.push('');
  return lines.join('\n');
}

export function renderBaselineSection(decl) {
  const edges = [...(decl.edges || []), ...(decl.pathEdges || []), ...(decl.deepEdges || [])].slice().sort((a, b) =>
    `${a.family}.${a.field}`.localeCompare(`${b.family}.${b.field}`),
  );
  const refs = edges.filter((e) => e.kind !== 'literal');
  const literals = edges.filter((e) => e.kind === 'literal');
  const baselines = (decl.baselines || []).slice().sort((a, b) =>
    `${a.code}.${a.record}.${a.field}`.localeCompare(`${b.code}.${b.record}.${b.field}`),
  );

  const lines = [];
  lines.push(SECTION_HEADING);
  lines.push('');
  lines.push('> Generated from `game/data/relations.json` by `scripts/gen-relations.mjs`.');
  lines.push('> Do not edit by hand. Run `npm run gen:relations` to regenerate this section,');
  lines.push('> and `node scripts/check_data_graph_docs.mjs` to prove the doc matches the graph.');
  lines.push('');
  lines.push('Every column below comes from the declaration the runtime, the loader, the');
  lines.push('data-graph walker and the web Codex read. A reference edge must resolve in the');
  lines.push('tree; a `literal` field is explicitly not a reference.');
  lines.push('');
  lines.push(`### 4.1 Declared references (${refs.length})`);
  lines.push('');
  lines.push('| Family | Field | Kind | Target | Required |');
  lines.push('|---|---|---|---|---|');
  for (const e of refs) {
    lines.push(
      `| ${code(e.family)} | ${code(e.field)} | ${cell(e.kind)} | ${targetText(e.target)} | ${
        e.required === false ? 'no' : 'yes'
      } |`,
    );
  }
  lines.push('');
  lines.push(`### 4.2 Literal fields (not references) (${literals.length})`);
  lines.push('');
  lines.push('| Family | Field |');
  lines.push('|---|---|');
  for (const e of literals) {
    lines.push(`| ${code(e.family)} | ${code(e.field)} |`);
  }
  lines.push('');
  lines.push(`### 4.3 Acknowledged breaks (${baselines.length})`);
  lines.push('');
  lines.push('| Code | Record | Field | Expires | Reason |');
  lines.push('|---|---|---|---|---|');
  for (const b of baselines) {
    lines.push(
      `| ${cell(b.code)} | ${code(b.record)} | ${code(b.field)} | ${cell(b.expires)} | ${cell(
        b.reason,
      )} |`,
    );
  }
  lines.push('');
  lines.push('');
  return lines.join('\n');
}

function extractSection(doc, heading, next) {
  const start = doc.indexOf(heading);
  if (start < 0) return null;
  const end = doc.indexOf(next, start + heading.length);
  if (end < 0) return null;
  return doc.slice(start, end);
}

export function extractBaselineSection(doc) {
  return extractSection(doc, SECTION_HEADING, NEXT_HEADING);
}

function replaceSection(doc, heading, next, replacement) {
  const start = doc.indexOf(heading);
  if (start < 0) throw new Error(`baseline doc has no "${heading}" heading`);
  const end = doc.indexOf(next, start + heading.length);
  if (end < 0) throw new Error(`baseline doc has no "${next}" heading`);
  return doc.slice(0, start) + replacement + doc.slice(end);
}

export function updateBaselineDoc(doc, decl) {
  let next = replaceSection(doc, SECTION2_HEADING, SECTION2_NEXT, renderBaselineSection2(decl));
  next = replaceSection(next, SECTION_HEADING, NEXT_HEADING, renderBaselineSection(decl));
  return next;
}

function sectionDiff(doc, expected, heading, next) {
  const got = extractSection(doc, heading, next)?.split('\n') ?? [];
  const want = extractSection(expected, heading, next)?.split('\n') ?? [];
  const n = Math.max(got.length, want.length);
  for (let i = 0; i < n; i += 1) {
    if (got[i] !== want[i]) {
      return { line: i + 1, got: got[i] ?? '<missing>', want: want[i] ?? '<missing>' };
    }
  }
  return null;
}

export function docGraphDiff(doc, decl) {
  const expected = updateBaselineDoc(doc, decl);
  if (doc === expected) return null;
  const sections = [
    ['2', SECTION2_HEADING, SECTION2_NEXT],
    ['4', SECTION_HEADING, NEXT_HEADING],
  ];
  for (const [section, heading, next] of sections) {
    const diff = sectionDiff(doc, expected, heading, next);
    if (diff) return { section, ...diff };
  }
  return { section: '', line: 0, got: '<differs>', want: '<differs>' };
}

export function loadDeclaration(path = DECLARATION) {
  return JSON.parse(readFileSync(path, 'utf-8'));
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const decl = loadDeclaration();
  const doc = readFileSync(BASELINE_DOC, 'utf-8');
  if (process.argv.includes('--write')) {
    writeFileSync(BASELINE_DOC, updateBaselineDoc(doc, decl));
    console.log('[data-graph-docs] updated sections 2 and 4 of labs/data-authoring-baseline.md');
  } else {
    const diff = docGraphDiff(doc, decl);
    if (diff) {
      console.error(
        `[data-graph-docs] FAIL section ${diff.section || '2/4'} of labs/data-authoring-baseline.md disagrees with game/data/relations.json (first difference at section line ${diff.line}):`,
      );
      console.error(`  doc   : ${diff.got}`);
      console.error(`  graph : ${diff.want}`);
      console.error('[data-graph-docs] run `npm run gen:relations` and commit labs/data-authoring-baseline.md');
      process.exitCode = 1;
    } else {
      console.log('[data-graph-docs] sections 2 and 4 match game/data/relations.json');
    }
  }
}
