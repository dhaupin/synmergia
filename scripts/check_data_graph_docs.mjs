// Gate: labs/data-authoring-baseline.md sections 2 and 4 must match
// game/data/relations.json.
//
// Usage: node scripts/check_data_graph_docs.mjs
// Exit 0 when the generated family/prefix table and cross-reference tables
// equal the declaration; exit 1 with the first differing line when they disagree.

import { readFileSync } from 'node:fs';
import { BASELINE_DOC, DECLARATION, docGraphDiff, loadDeclaration } from './data_graph_docs.mjs';

const decl = loadDeclaration(DECLARATION);
const doc = readFileSync(BASELINE_DOC, 'utf-8');
const diff = docGraphDiff(doc, decl);

if (diff) {
  console.error(
    `[data-graph-docs] FAIL section ${diff.section || '2/4'} of labs/data-authoring-baseline.md disagrees with game/data/relations.json (first difference at section line ${diff.line}):`,
  );
  console.error(`  doc   : ${diff.got}`);
  console.error(`  graph : ${diff.want}`);
  console.error('[data-graph-docs] run `npm run gen:relations` and commit labs/data-authoring-baseline.md');
  process.exit(1);
}
console.log(
  `[data-graph-docs] OK sections 2 and 4 match game/data/relations.json (${decl.families.length} families, ${decl.edges.length} edges + ${(decl.pathEdges || []).length} path edges + ${(decl.deepEdges || []).length} deep edges, ${(decl.baselines || []).length} baselines)`,
);
