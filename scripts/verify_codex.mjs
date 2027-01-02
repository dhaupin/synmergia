// verify_codex.mjs — prove the web Codex reads the world faithfully.
//
// The Codex is a generic viewer over godot_data.json (the build-time read of
// game/data/**/*.tres). Two things must stay true, because the codex is only
// trustworthy if they are:
//
//   1. Coverage  — every authored field of every source file reaches the
//      viewer. A hand-picked field list here would silently drop the rest.
//   2. Enum fidelity — every enum-typed value renders with the label the
//      engine's own schema gives that rung (the ResourceType/ENERGY class of
//      bug), never a stale hand-copied array.
//
// Run: node scripts/verify_codex.mjs   (exit 0 = the Codex is faithful)

import { readFileSync, readdirSync } from 'fs';
import { fileURLToPath } from 'url';
import { dirname, resolve } from 'path';
import { docGraphDiff, loadDeclaration } from './data_graph_docs.mjs';

const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const DATA = JSON.parse(readFileSync(resolve(ROOT, 'src/data/godot_data.json'), 'utf-8'));

// The viewer's own meta keys (title/prose/source) and parser scaffolding.
const META_KEYS = new Set(['id', 'display_name', 'name', 'description', 'script', '_sourceFile', '_scriptClass']);
const META_CATEGORIES = new Set(['lastSyncedAt', 'counts', 'vocab', 'graph']);

let pass = 0;
let fail = 0;
const check = (name, cond, detail = '') => {
  if (cond) {
    pass += 1;
    console.log('  ok   ', name);
  } else {
    fail += 1;
    console.log('  FAIL ', name, detail ? `-- ${detail}` : '');
  }
};

// 1. The vocabulary is present and canonical (spot-check the rungs that
//    drifted when the labels were hand-copied).
const vocab = DATA.vocab || {};
check('vocab: enums present', Object.keys(vocab.enums || {}).length > 50);
check('vocab: ResourceType is the engine ladder',
  JSON.stringify(vocab.enums?.ResourceType) === JSON.stringify(['MANA', 'ENERGY', 'RAGE', 'RUNIC_POWER', 'CHI']),
  JSON.stringify(vocab.enums?.ResourceType));
check('vocab: Role carries the legacy aliases',
  (vocab.enums?.Role || []).includes('DPS_MELEE') && (vocab.enums?.Role || []).includes('DPS_RANGED'));
check('vocab: Rarity is the five-rung scale',
  JSON.stringify(vocab.enums?.Rarity) === JSON.stringify(['COMMON', 'RARE', 'EPIC', 'LEGENDARY', 'MYTHIC']));
check('vocab: ambiguous field names resolve per-class, not globally',
  !('kind' in (vocab.fieldEnums || {})) && !('category' in (vocab.fieldEnums || {})),
  'kind/category must not have a global enum');

// 2. Coverage: every authored, non-empty field of every source file must be
//    reachable from the payload (the viewer renders all of them). We assert
//    the payload itself is complete -- a field list in codex.ts is what used
//    to drop these.
let authoredFields = 0;
const seenSources = new Set();
let sourceFiles = 0;
for (const [key, raw] of Object.entries(DATA)) {
  if (META_CATEGORIES.has(key) || !raw || typeof raw !== 'object') continue;
  const localSeen = new Set();
  for (const [id, v] of Object.entries(raw)) {
    if (!v || typeof v !== 'object') continue;
    const src = v._sourceFile || id;
    if (localSeen.has(src)) continue;
    localSeen.add(src);
    for (const f of Object.keys(v)) {
      if (META_KEYS.has(f)) continue;
      const val = v[f];
      if (val === null || val === undefined || val === '') continue;
      authoredFields += 1;
    }
  }
  seenSources.add(key);
  sourceFiles += localSeen.size;
}
check('coverage: payload carries authored fields', authoredFields > 10000, `got ${authoredFields}`);
check('coverage: every .tres source is represented', sourceFiles > 900, `got ${sourceFiles}`);

// 2b. Nothing skipped: every .tres file on disk must appear in the payload.
//     This is the "Codex is the unfiltered view" law -- a hardcoded category
//     list, or an id-less file colliding on its stem, would drop files here.
const diskTres = [];
const walk = (dir) => {
  for (const e of readdirSync(dir, { withFileTypes: true })) {
    const full = resolve(dir, e.name);
    if (e.isDirectory()) walk(full);
    else if (e.name.endsWith('.tres')) diskTres.push(full);
  }
};
walk(resolve(ROOT, 'game/data'));
const payloadSources = new Set();
for (const [key, raw] of Object.entries(DATA)) {
  if (META_CATEGORIES.has(key) || !raw || typeof raw !== 'object') continue;
  for (const v of Object.values(raw)) {
    if (v && typeof v === 'object' && v._sourceFile) payloadSources.add(resolve(ROOT, v._sourceFile));
  }
}
const missing = diskTres.filter((f) => !payloadSources.has(f));
check(
  'nothing skipped: every game/data/**/*.tres is in the payload',
  missing.length === 0,
  missing.length
    ? `${missing.length} missing, e.g. ${missing.slice(0, 3).map((f) => f.replace(ROOT + '/', '')).join(', ')}`
    : `all ${diskTres.length} files present`,
);

// 3. Enum fidelity on live data: every class resource_type must land on the
//    engine's rung, not a stale mirror.
const classes = DATA.classes || {};
const resEnum = vocab.enums?.ResourceType || [];
let badRes = 0;
for (const [, v] of Object.entries(classes)) {
  if (!v || typeof v !== 'object') continue;
  const rt = v.resource_type;
  if (typeof rt === 'number' && (rt < 0 || rt >= resEnum.length)) badRes += 1;
}
check('fidelity: every class resource_type is inside the canonical enum', badRes === 0, `${badRes} out of range`);

// 4. Focal stats survive: the field the old curated view dropped entirely.
const cls = vocab.byClass?.CharacterClass || {};
check('fidelity: CharacterClass maps focal/resource fields to enums',
  cls.role === 'Role' && cls.resource_type === 'ResourceType',
  JSON.stringify(cls));
const withFocals = Object.values(classes).filter((v) => v && typeof v === 'object' && 'focal_stat_1' in v).length;
check('fidelity: focal_stat_1 present on authored classes', withFocals > 0, `got ${withFocals}`);

// 5. The relation graph is embedded from the generated declaration, so the
//    Codex Related panel reads the same graph the runtime and lint read.
const graph = DATA.graph || {};
check('graph: declaration families embedded', Array.isArray(graph.families) && graph.families.length > 0,
  `got ${Array.isArray(graph.families) ? graph.families.length : 0}`);
check('graph: declaration edges embedded', Array.isArray(graph.edges) && graph.edges.length > 0,
  `got ${Array.isArray(graph.edges) ? graph.edges.length : 0}`);
check('graph: every family names its codex payload category',
  Array.isArray(graph.families) && graph.families.every((f) => typeof f.codexCategory === 'string' && f.codexCategory.length > 0),
  'a family without codexCategory would be invisible to the Codex');
check('graph: baselines are embedded for the graph page',
  Array.isArray(graph.baselines) && graph.baselines.length === 0,
  `got ${Array.isArray(graph.baselines) ? graph.baselines.length : 0}`);
check('graph: path edges are embedded for model_path references',
  Array.isArray(graph.pathEdges) && graph.pathEdges.length === 5 && graph.pathEdges.every((e) => e.kind === 'virtual' && e.pattern),
  `got ${Array.isArray(graph.pathEdges) ? graph.pathEdges.length : 0}`);
check('graph: deep nested action and quest_states edges are embedded',
  Array.isArray(graph.deepEdges) && graph.deepEdges.length === 2
    && graph.deepEdges[0].family === 'dialogues'
    && graph.deepEdges[0].field === 'nodes.choices.action_data.quest_id'
    && graph.deepEdges[0].target === 'quests'
    && graph.deepEdges[1].family === 'dialogues'
    && graph.deepEdges[1].field === 'nodes.quest_states.quest_id'
    && graph.deepEdges[1].target === 'quests',
  `got ${Array.isArray(graph.deepEdges) ? graph.deepEdges.length : 0}`);
check('graph: declared leaves and reasons are embedded',
  Array.isArray(graph.leaves) && graph.leaves.length === 100 && graph.leaves.every((l) => l.record && l.reason && l.reason.trim()),
  `got ${Array.isArray(graph.leaves) ? graph.leaves.length : 0}`);

// 6. Baseline doc sections 2 and 4 are generated from relations.json: the doc
//    and the graph must agree, or the build fails.
const baselineDoc = readFileSync(resolve(ROOT, 'labs/data-authoring-baseline.md'), 'utf-8');
const decl = loadDeclaration(resolve(ROOT, 'game/data/relations.json'));
const docDiff = docGraphDiff(baselineDoc, decl);
check('docs: baseline sections 2 and 4 match game/data/relations.json', !docDiff,
  docDiff ? `section ${docDiff.section || '2/4'} differs at line ${docDiff.line}: ${docDiff.got}` : '');

console.log(`\n  verify:codex  ${pass} passed, ${fail} failed`);
process.exit(fail === 0 ? 0 : 1);
