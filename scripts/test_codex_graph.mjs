// Receipt: the web Codex "Related" panel is driven by the embedded relation
// declaration, and labs/data-authoring-baseline.md section 4 is generated from
// the same graph.
//
// Pins the panel contents for a known many-edge record (Village Elder, 32
// links) and a leaf (sign_the_awakening, 0 links), checks the new world-lane
// weather_event edge, proves every link resolves to a real Codex entry, and
// gates the doc/graph agreement with negative controls.
//
// Run: node --import tsx --test scripts/test_codex_graph.mjs

import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';

import { buildCodex, graphReport, graphReportFor, relatedForEntry, relatedIndex } from '../src/lib/codex.ts';
import {
  BASELINE_DOC,
  DECLARATION,
  docGraphDiff,
  loadDeclaration,
  updateBaselineDoc,
} from './data_graph_docs.mjs';

const sha256 = (value) => createHash('sha256').update(JSON.stringify(value)).digest('hex');

test('many-edge record: Village Elder panel contents are pinned', () => {
  const related = relatedForEntry('npcs:npc_village_elder');
  assert.deepEqual(
    related.outgoing.map((g) => [g.family, g.links.length]),
    [
      ['dialogues', 1],
      ['models', 1],
      ['quests', 13],
      ['zones', 1],
    ],
  );
  assert.deepEqual(
    related.incoming.map((g) => [g.family, g.links.length]),
    [
      ['balance', 1],
      ['dialogues', 1],
      ['quests', 13],
      ['world_content', 1],
    ],
  );
  const total =
    related.outgoing.reduce((n, g) => n + g.links.length, 0) +
    related.incoming.reduce((n, g) => n + g.links.length, 0);
  assert.equal(total, 32);
  // Full contents, so any link, field, name or ordering drift fails.
  assert.equal(sha256(related), '01ee9855870a1bc82d3db8744e26b6f3c01404b5902cb66924b60cad0e72fcf2');

  const byId = (groups, entryId) => groups.flatMap((g) => g.links).find((l) => l.entryId === entryId);
  assert.deepEqual(byId(related.outgoing, 'quests:quest_wolves_hunt'), {
    entryId: 'quests:quest_wolves_hunt',
    categoryKey: 'quests',
    recordId: 'quest_wolves_hunt',
    name: 'Wolf Hunt',
    fields: ['includes.quest_ids'],
  });
  assert.deepEqual(byId(related.incoming, 'quests:quest_wolves_hunt')?.fields, [
    'giver_npc_id',
    'turn_in_npc_id',
  ]);
  assert.deepEqual(byId(related.incoming, 'world_content:main')?.fields, ['town_npcs.npc_id']);
});

test('leaf record: sign_the_awakening has no links and renders the plain empty state', () => {
  const related = relatedForEntry('signs:sign_the_awakening');
  assert.deepEqual(related, { outgoing: [], incoming: [] });
  const total =
    related.outgoing.reduce((n, g) => n + g.links.length, 0) +
    related.incoming.reduce((n, g) => n + g.links.length, 0);
  assert.equal(total, 0);
  const entry = buildCodex()
    .flatMap((c) => c.entries)
    .find((e) => e.id === 'signs:sign_the_awakening');
  assert.ok(entry, 'leaf entry exists in the Codex');
  assert.equal(entry.categoryKey, 'signs');
});

test('banker and wolf panels pin both directions', () => {
  const banker = relatedForEntry('npcs:npc_banker_village');
  assert.equal(sha256(banker), 'c395cfbd43dd948590763ab22a68954cedae36b8aee3fbbc6a3c0b8ab49b2afe');
  const wolf = relatedForEntry('enemies:wolf');
  assert.equal(sha256(wolf), '9ab38be1fd810b9393bdea240813e36501e8a2561589b0e2eddef3699b5fb4ea');
  assert.deepEqual(
    wolf.outgoing.flatMap((g) => g.links.map((l) => l.entryId)),
    [
      'hitbox_profiles:hitbox_beast_medium',
      'loot_tables:loot_wolf',
      'models:enemy_wolf',
      'movement_profiles:movement_quadruped',
      'skills:monster_bite',
    ],
  );
  assert.deepEqual(
    wolf.incoming.flatMap((g) => g.links.map((l) => l.entryId)),
    ['spawn_tables:spawn_starter_plains', 'world_content:main'],
  );
});

test('the world-lane weather_event edge appears in the Related panel', () => {
  const variant = relatedForEntry('dialogue_variants:variant_apothecary_bloom');
  assert.deepEqual(
    variant.outgoing.map((g) => [g.family, g.links.map((l) => l.entryId)]),
    [
      ['dialogues', ['dialogues:strand_apothecary_intro']],
      ['weather_events', ['weather_events:bloom_stir']],
    ],
  );
  assert.deepEqual(variant.incoming, []);
  assert.deepEqual(variant.outgoing[1].links[0].fields, ['weather_event']);
});

test('every panel link resolves to a real Codex entry and groups are non-empty', () => {
  const entries = new Set(buildCodex().flatMap((c) => c.entries.map((e) => e.id)));
  const index = relatedIndex();
  let links = 0;
  for (const [entryId, related] of Object.entries(index)) {
    assert.ok(entries.has(entryId), `related owner ${entryId} is a Codex entry`);
    for (const groups of [related.outgoing, related.incoming]) {
      for (const group of groups) {
        assert.ok(group.links.length > 0, `${entryId} ${group.family} group is not empty`);
        for (const link of group.links) {
          links += 1;
          assert.ok(entries.has(link.entryId), `${entryId} -> ${link.entryId} exists in the Codex`);
          assert.ok(link.fields.length > 0, `${link.entryId} carries its edge field`);
        }
      }
    }
  }
  assert.ok(links > 3000, `expected the full graph, got ${links} links`);
});

test('graph report totals and family counts match the generated declaration', () => {
  const report = graphReport();
  const decl = loadDeclaration(DECLARATION);
  assert.deepEqual(report.totals, {
    families: 59,
    records: 1429,
    edges: 3473,
    orphans: 156,
    checkFirst: 46,
    leaves: 20,
    dangling: 13,
    baselined: 13,
    unbaselined: 0,
    baselines: 5,
  });
  assert.equal(report.families.length, decl.families.length);
  assert.deepEqual(
    report.families.map((f) => f.key),
    decl.families.map((f) => f.key),
    'every declared family is listed, in declaration order',
  );
  assert.equal(report.families.reduce((n, f) => n + f.records, 0), report.totals.records);
  assert.equal(report.families.reduce((n, f) => n + f.edges, 0), report.totals.edges);
  assert.equal(report.totals.records, buildCodex().flatMap((c) => c.entries).length);
  assert.equal(report.baselines.length, decl.baselines.length);
  // Full family record/edge table, so any count drift fails.
  assert.equal(
    sha256(report.families.map((f) => [f.key, f.records, f.edges])),
    '3e251a39860d25bbb582a96952571e72df2589dea8ddc97429dc05c9ef364348',
  );
});

test('graph report orphan list is pinned and isolated in both directions', () => {
  const report = graphReport();
  assert.equal(report.orphans.length, 156);
  assert.equal(report.orphans.filter((o) => o.checkFirst).length, 46);
  assert.equal(report.orphans.filter((o) => o.leaf !== null).length, 20);
  assert.equal(sha256(report.orphans.map((o) => o.entryId)), '9da2ef85ace8940ab71fdbd036f34a4c27cc90e6766e6e0ee29cb527dc269481');
  assert.equal(
    sha256(report.orphans.filter((o) => o.checkFirst).map((o) => o.entryId)),
    '2c6e6b7986fbd722f7a8828d89bf86acccdac360d6de582901dbcf1b09c75d00',
  );
  assert.equal(
    sha256(report.orphans.filter((o) => o.leaf !== null).map((o) => [o.entryId, o.leaf])),
    'c9c070bce71ef67cfa0952dc6465fa3215d9453c6a40038250d28f9d45839d49',
  );
  const entries = new Set(buildCodex().flatMap((c) => c.entries.map((e) => e.id)));
  const index = relatedIndex();
  for (const orphan of report.orphans) {
    assert.ok(entries.has(orphan.entryId), `${orphan.entryId} exists in the Codex`);
    const related = index[orphan.entryId];
    assert.ok(!related || (related.outgoing.length === 0 && related.incoming.length === 0), `${orphan.entryId} has no links`);
    if (orphan.leaf !== null) {
      assert.ok(orphan.leaf.trim().length > 0, `${orphan.entryId} carries a leaf reason`);
      assert.equal(orphan.checkFirst, false, `${orphan.entryId} is not check-first`);
    }
  }
  // A known category-stock consumable is a declared leaf, not a likely gap.
  const elixir = report.orphans.find((o) => o.entryId === 'consumables:elixir_gloamward');
  assert.ok(elixir, 'Gloamward Elixir is listed as an orphan');
  assert.equal(elixir.targeted, true);
  assert.equal(elixir.checkFirst, false);
  assert.match(elixir.leaf || '', /category stock/);
  assert.equal(elixir.family, 'consumables');
  // Every declared leaf is an orphan, so no leaf is silently ignored.
  const decl = loadDeclaration(DECLARATION);
  assert.equal(decl.leaves.length, 20);
  for (const leaf of decl.leaves) {
    const id = leaf.record.replace(/\.tres$/, '').replace(/^.*?\/([^/]+)$/, (m, stem) => stem);
    assert.ok(report.orphans.some((o) => o.leaf === leaf.reason && o.recordId === id), `${leaf.record} is an orphan leaf`);
  }
});

test('new declared edges close monster skills, model paths, and houses', () => {
  const report = graphReport();
  const decl = loadDeclaration(DECLARATION);
  assert.ok(decl.edges.some((e) => e.family === 'enemies' && e.field === 'skills' && e.kind === 'refs' && e.target === 'skills'));
  assert.equal(decl.pathEdges.length, 3);
  assert.ok(decl.pathEdges.every((e) => e.kind === 'virtual' && e.pattern === 'res://data/models/props/<model>.glb'));
  for (const id of ['skills:monster_bite', 'skills:monster_void_bolt', 'models:furn_anvil_iron', 'models:house_claim', 'models:interior_hall', 'houses:house_claim']) {
    assert.ok(!report.orphans.some((o) => o.entryId === id), `${id} is linked, not an orphan`);
  }
  const furn = relatedForEntry('models:furn_anvil_iron');
  assert.deepEqual(furn.incoming.map((g) => [g.family, g.links.map((l) => [l.entryId, l.fields])]), [
    ['furnishings', [['furnishings:furn_anvil_iron', ['model_path']]]],
  ]);
  const house = relatedForEntry('houses:house_claim');
  assert.deepEqual(house.outgoing.map((g) => [g.family, g.links.map((l) => l.entryId)]), [
    ['models', ['models:interior_claim', 'models:house_claim']],
  ]);
});

test('negative control: dropping an edge changes the orphan count and fails the pin', () => {
  const report = graphReport();
  const decl = loadDeclaration(DECLARATION);
  const droppedEnemies = { ...decl, edges: decl.edges.filter((e) => !(e.family === 'enemies' && e.field === 'skills')) };
  const rEnemies = graphReportFor(droppedEnemies);
  assert.equal(rEnemies.totals.orphans, report.totals.orphans + 11);
  assert.equal(rEnemies.totals.checkFirst, report.totals.checkFirst + 11);
  assert.ok(rEnemies.orphans.some((o) => o.entryId === 'skills:monster_bite'));
  const droppedPath = {
    ...decl,
    pathEdges: decl.pathEdges.filter((e) => !(e.family === 'furnishings' && e.field === 'model_path')),
  };
  const rPath = graphReportFor(droppedPath);
  assert.equal(rPath.totals.orphans, report.totals.orphans + 11);
  assert.equal(rPath.totals.checkFirst, report.totals.checkFirst + 11);
  assert.ok(rPath.orphans.some((o) => o.entryId === 'models:furn_anvil_iron'));
});

test('graph report dangling list carries every baseline', () => {
  const report = graphReport();
  assert.equal(report.dangling.length, 13);
  assert.equal(report.totals.unbaselined, 0);
  assert.ok(report.dangling.every((d) => d.baseline !== null), 'every dangling value has a baseline');
  assert.equal(
    sha256(report.dangling.map((d) => [d.sourceRel, d.field, d.value, d.baseline?.expires || null])),
    'd0c1f97941bd66c77fcff6cfb1b965d2f3e9bee15456668cfc7cc3b9c23fbee3',
  );
  assert.equal(
    sha256(report.baselines.map((b) => [b.record, b.field, b.expires])),
    'ce161ad7ef59be1917a36d450189e9bcafd84eb3c58582e82c53d9f6af17271b',
  );
  const matched = new Map();
  for (const d of report.dangling) {
    const key = `${d.baseline.record}|${d.baseline.field}`;
    matched.set(key, (matched.get(key) || 0) + 1);
  }
  assert.deepEqual(Object.fromEntries(matched), {
    'balance/sigil_sink_catalog.tres|sinks.sink_id': 4,
    'loot_tables/loot_skill_books.tres|entries.item_id': 6,
    'titles/title_deepseabaron.tres|unlock_source': 1,
    'titles/title_guild_founder.tres|unlock_source': 1,
    'titles/title_pillarsworn.tres|unlock_source': 1,
  });
  // Negative control: an unbaselined dangling value stays visible as a break.
  assert.ok(report.dangling.every((d) => d.targets.length > 0));
});

test('baseline sections 2 and 4 agree with the graph and the check fails on drift', () => {
  const doc = readFileSync(BASELINE_DOC, 'utf-8');
  const decl = loadDeclaration(DECLARATION);
  assert.equal(docGraphDiff(doc, decl), null, 'current doc matches game/data/relations.json');
  assert.match(doc, /### 2\.1 Declared families \(59\)/);
  assert.match(doc, /\| `weather_events` \| `weather_` \| `WeatherEventData` \|/);
  assert.match(doc, /\| `dialogue_variants` \| `weather_event` \| ref \| `weather_events` \| no \|/);
  assert.match(doc, /\| `recipes` \| `inputs\.item_id` \| nested \|/);
  assert.match(doc, /\| `furnishings` \| `model_path` \| virtual \| `models` \| yes \|/);

  // Negative control 1: the doc loses a generated section-4 row -> the check fails.
  const editedDoc = doc.replace(/^\| `recipes` \| `inputs\.item_id` \|.*$/m, '');
  assert.notEqual(editedDoc, doc);
  const docDiff = docGraphDiff(editedDoc, decl);
  assert.ok(docDiff, 'a stale section 4 doc must be refused');
  assert.equal(docDiff.section, '4');
  assert.ok(docDiff.line > 0);

  // Negative control 2: the doc loses a generated section-2 family row -> the
  // check fails against section 2, not silently passes.
  const editedSection2 = doc.replace(/^\| `weather_events` \| `weather_` \|.*$/m, '');
  assert.notEqual(editedSection2, doc);
  const docDiff2 = docGraphDiff(editedSection2, decl);
  assert.ok(docDiff2, 'a stale section 2 doc must be refused');
  assert.equal(docDiff2.section, '2');

  // Negative control 3: the graph changes (an edge is removed) while the doc
  // stays -> the check fails, and regenerating restores the exact doc.
  const editedDecl = {
    ...decl,
    edges: decl.edges.filter((e) => !(e.family === 'dialogue_variants' && e.field === 'weather_event')),
  };
  const declDiff = docGraphDiff(doc, editedDecl);
  assert.ok(declDiff, 'a doc that still names a removed edge must be refused');
  assert.equal(updateBaselineDoc(editedDoc, decl), doc, 'regeneration restores the doc exactly');
});
