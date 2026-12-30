// Guard the checked-in leaf manifest against the data tree and the id graph.
//
// A leaf is a runtime-config record with no data edge and a named code reader.
// This check fails when the manifest and the tree disagree:
//   - a new orphan/leaf has no manifest entry;
//   - a manifest entry's record file is gone;
//   - a manifest entry's reader file or symbol no longer exists;
//   - a manifest entry's reader file is not reachable from runtime boot
//     (autoloads, main scene, and scripts/scenes they reach);
//   - a manifest entry's reader symbol has no callsite in boot-reachable code;
//   - a manifest entry's record picked up a graph edge (is no longer a leaf);
//   - the manifest, relations.json and the graph orphan list disagree.
//
// Run: node --import tsx scripts/check_leaf_manifest.mjs

import { existsSync, readFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { graphReportForData } from '../src/lib/codex.ts';
import { buildGodotDataPayload } from './sync_godot_data.ts';
import { buildBootReachability, checkReaderReachability, hasSymbolDefinition } from './leaf_reachability.mjs';

const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const MANIFEST_PATH = join(ROOT, 'game', 'data', 'leaf_manifest.json');
const DECLARATION_PATH = join(ROOT, 'game', 'data', 'relations.json');

const failures = [];
const fail = (message) => failures.push(message);
const normalize = (p) => String(p || '').replace(/\\/g, '/');

const boot = buildBootReachability(ROOT);

let manifest;
try {
  manifest = JSON.parse(readFileSync(MANIFEST_PATH, 'utf-8'));
} catch (err) {
  console.error(`[leaf-manifest] FAIL cannot read ${normalize(MANIFEST_PATH)}: ${err.message}`);
  process.exit(1);
}

let decl;
try {
  decl = JSON.parse(readFileSync(DECLARATION_PATH, 'utf-8'));
} catch (err) {
  console.error(`[leaf-manifest] FAIL cannot read ${normalize(DECLARATION_PATH)}: ${err.message}`);
  process.exit(1);
}

if (manifest.schemaVersion !== 1) {
  fail(`manifest schemaVersion must be 1 (got ${JSON.stringify(manifest.schemaVersion)})`);
}
if (!Array.isArray(manifest.leaves)) {
  fail('manifest leaves must be an array');
}

const leaves = Array.isArray(manifest.leaves) ? manifest.leaves : [];
const byPath = new Map();
for (const [index, leaf] of leaves.entries()) {
  const where = leaf && typeof leaf.path === 'string' ? leaf.path : `leaves[${index}]`;
  if (!leaf || typeof leaf !== 'object') {
    fail(`manifest entry ${where} is not an object`);
    continue;
  }
  if (typeof leaf.path !== 'string' || !leaf.path.startsWith('game/data/') || !leaf.path.endsWith('.tres')) {
    fail(`manifest entry ${where} has an invalid record path`);
  }
  if (byPath.has(leaf.path)) {
    fail(`duplicate manifest entry for ${leaf.path}`);
  } else {
    byPath.set(leaf.path, leaf);
  }
  if (!leaf.reader || typeof leaf.reader.file !== 'string' || !leaf.reader.file) {
    fail(`${where}: reader.file is required`);
  }
  if (!leaf.reader || typeof leaf.reader.symbol !== 'string' || !leaf.reader.symbol) {
    fail(`${where}: reader.symbol is required`);
  }
  if (typeof leaf.reason !== 'string' || !leaf.reason.trim()) {
    fail(`${where}: reason is required`);
  }
  if (!Number.isInteger(leaf.round) || leaf.round < 1) {
    fail(`${where}: round must be a positive integer`);
  }
}

const declLeaves = Array.isArray(decl.leaves) ? decl.leaves : [];
const declByPath = new Map(declLeaves.map((l) => [`game/data/${normalize(l.record)}`, l]));
const payload = buildGodotDataPayload();
const report = graphReportForData(payload.graph, payload);
const orphanByPath = new Map(report.orphans.map((o) => [normalize(o.source), o]));

// 1. Every manifest entry must exist, name a real reader, still be an orphan
//    (no graph edge), and agree with relations.json.
for (const leaf of leaves) {
  const path = normalize(leaf.path);
  const full = join(ROOT, path);
  if (!existsSync(full)) {
    fail(`entry whose record is gone: ${path}`);
  }
  if (leaf.reader && typeof leaf.reader.file === 'string' && leaf.reader.file) {
    const readerPath = normalize(leaf.reader.file);
    const readerFull = join(ROOT, readerPath);
    if (!existsSync(readerFull)) {
      fail(`${path}: reader file no longer exists: ${readerPath}`);
    } else if (typeof leaf.reader.symbol === 'string' && leaf.reader.symbol) {
      const source = readFileSync(readerFull, 'utf-8');
      if (!hasSymbolDefinition(source, leaf.reader.symbol)) {
        fail(`${path}: reader symbol no longer exists: ${readerPath}#${leaf.reader.symbol}`);
      } else {
        const reach = checkReaderReachability(boot, leaf.reader);
        if (!reach.ok) {
          fail(`${path}: ${reach.reason}`);
        }
      }
    }
  }
  if (existsSync(full) && !orphanByPath.has(path)) {
    fail(`entry whose record is no longer a leaf (it has a graph edge): ${path}`);
  }
  const declared = declByPath.get(path);
  if (!declared) {
    fail(`${path}: manifest entry has no declared leaf in game/data/relations.json`);
  } else if (declared.reason !== leaf.reason) {
    fail(`${path}: manifest reason differs from game/data/relations.json`);
  }
}

// 2. Every graph orphan (including a brand-new check-first leaf) needs an
//    entry, and every declared leaf must be in the manifest.
for (const orphan of report.orphans) {
  const path = normalize(orphan.source);
  if (!byPath.has(path)) {
    fail(`new leaf with no manifest entry: ${path}${orphan.checkFirst ? ' (check-first orphan)' : ''}`);
  }
}
for (const declared of declLeaves) {
  const path = `game/data/${normalize(declared.record)}`;
  if (!byPath.has(path)) {
    fail(`declared leaf missing from the manifest: ${path}`);
  }
}

if (failures.length > 0) {
  console.error(`[leaf-manifest] FAIL ${failures.length} manifest/tree disagreement(s):`);
  for (const message of failures) console.error(`  - ${message}`);
  console.error('[leaf-manifest] declare the leaf in scripts/gen-relations.mjs (reader + round), run `npm run gen:relations`, and commit game/data/leaf_manifest.json');
  process.exit(1);
}

console.log(
  `[leaf-manifest] ok: ${leaves.length} manifest leaves, ${declLeaves.length} declared leaves, ${report.orphans.length} graph orphans; every reader file and symbol resolves and is reachable from runtime boot (${boot.autoloads.length} autoloads + main scene ${boot.mainScene}), every record exists and stays edge-free`,
);
