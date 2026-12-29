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

import { buildCodex, relatedForEntry, relatedIndex } from '../src/lib/codex.ts';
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
  assert.equal(sha256(wolf), 'be17a221dfbcea4f7ce7f85cf5db13f3c253e53a810de854589119901d0e71ce');
  assert.deepEqual(
    wolf.outgoing.flatMap((g) => g.links.map((l) => l.entryId)),
    [
      'hitbox_profiles:hitbox_beast_medium',
      'loot_tables:loot_wolf',
      'models:enemy_wolf',
      'movement_profiles:movement_quadruped',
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

test('baseline section 4 agrees with the graph and the check fails when they disagree', () => {
  const doc = readFileSync(BASELINE_DOC, 'utf-8');
  const decl = loadDeclaration(DECLARATION);
  assert.equal(docGraphDiff(doc, decl), null, 'current doc matches game/data/relations.json');
  assert.match(doc, /\| `dialogue_variants` \| `weather_event` \| ref \| `weather_events` \| no \|/);
  assert.match(doc, /\| `recipes` \| `inputs\.item_id` \| nested \|/);

  // Negative control 1: the doc loses a generated row -> the check fails.
  const editedDoc = doc.replace(/^\| `recipes` \| `inputs\.item_id` \|.*$/m, '');
  assert.notEqual(editedDoc, doc);
  const docDiff = docGraphDiff(editedDoc, decl);
  assert.ok(docDiff, 'a stale doc must be refused');
  assert.ok(docDiff.line > 0);

  // Negative control 2: the graph changes (an edge is removed) while the doc
  // stays -> the check fails, and regenerating restores the exact section.
  const editedDecl = {
    ...decl,
    edges: decl.edges.filter((e) => !(e.family === 'dialogue_variants' && e.field === 'weather_event')),
  };
  const declDiff = docGraphDiff(doc, editedDecl);
  assert.ok(declDiff, 'a doc that still names a removed edge must be refused');
  assert.equal(updateBaselineDoc(editedDoc, decl), doc, 'regeneration restores the doc exactly');
});
