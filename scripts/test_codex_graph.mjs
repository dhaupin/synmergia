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

import {
  buildCodex,
  graphReport,
  graphReportFor,
  lorePlaces,
  placeMark,
  placeRows,
  readVisitedPlaces,
  nextUnwalkedPlace,
  nextUnwalkedHint,
  relatedForEntry,
  relatedIndex,
  VISITED_PLACES_KEY,
} from '../src/lib/codex.ts';
import {
  BASELINE_DOC,
  DECLARATION,
  docGraphDiff,
  loadDeclaration,
  updateBaselineDoc,
} from './data_graph_docs.mjs';
import { unlistedOrphanFailures } from './leaf_manifest_rule.mjs';

const sha256 = (value) => createHash('sha256').update(JSON.stringify(value)).digest('hex');

test('many-edge record: Village Elder panel contents are pinned', () => {
  const related = relatedForEntry('npcs:npc_village_elder');
  assert.deepEqual(
    related.outgoing.map((g) => [g.family, g.links.length]),
    [
      ['dialogues', 1],
      ['models', 1],
      ['quests', 14],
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
  assert.equal(total, 33);
  // Full contents, so any link, field, name or ordering drift fails.
  assert.equal(sha256(related), '8a133e2789fa9a2c71e19dbefdec7fc520b74f55cf4885a2cc139953fd504c52');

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
  assert.equal(sha256(banker), '51d519c31a56bab2db6fe70f9a0888f75cf27bcc314b028a58a032a1bd3f5d76');
  const wolf = relatedForEntry('enemies:wolf');
  assert.equal(sha256(wolf), 'a4e67ad88368892e7db3f4a05bd2f99e45139aacaf393e81a23c51ac1226ceb1');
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
    ['quests:quest_haven_rib_watch', 'quests:quest_highlands_cairn_count', 'quests:quest_cairn_wolf_watch', 'quests:quest_akkan_ash_oath_count', 'spawn_tables:spawn_starter_plains', 'world_content:main'],
  );
});

test('round 22 world quest chains link giver npcs and objective target records', () => {
  const quests = {
    'quests:quest_haven_rib_line': ['npc', 'npcs:npc_blacksmith_village'],
    'quests:quest_haven_rib_timber': ['resources', 'resources:res_timber'],
    'quests:quest_haven_rib_watch': ['enemies', 'enemies:wolf'],
    'quests:quest_meadow_walk_edge': ['zones', 'zones:zone_forest_meadow'],
    'quests:quest_meadow_thin_hoppers': ['enemies', 'enemies:field_hopper'],
    'quests:quest_meadow_moonpetal': ['resources', 'resources:res_moonpetal'],
    'quests:quest_gloam_boar_cull': ['enemies', 'enemies:thistle_boar'],
    'quests:quest_gloam_iron_seam': ['resources', 'resources:res_iron_ore'],
    'quests:quest_gloam_warn_lane': ['npc', 'npcs:npc_meadowhaven_fieldward'],
  };
  for (const [questId, [targetFamily, targetId]] of Object.entries(quests)) {
    const related = relatedForEntry(questId);
    const giver = related.outgoing
      .flatMap((g) => g.links)
      .find((l) => l.fields.includes('giver_npc_id') && l.fields.includes('turn_in_npc_id'));
    assert.ok(giver, `${questId} has a giver/turn-in NPC link`);
    assert.ok(giver.entryId.startsWith('npcs:npc_'), `${questId} giver is an NPC record`);
    const target = related.outgoing.find((g) => g.family === targetFamily);
    assert.ok(target, `${questId} links its objective target family ${targetFamily}`);
    const step = target.links.find((l) => l.entryId === targetId);
    assert.ok(step, `${questId} objective step links to ${targetId}`);
    assert.ok(step.fields.includes('objectives.record_id'), `${questId} step carries objectives.record_id`);
    const npcBack = related.incoming.find((g) => g.family === 'npc');
    assert.ok(
      npcBack?.links.some((l) => l.fields.includes('includes.quest_ids')),
      `${questId} is offered by its NPC include`,
    );
  }
  // T157: the two quests that pay Alliance reputation name the faction through
  // the declared faction_reward edge, not an unchecked string.
  for (const questId of ['quests:quest_haven_rib_watch', 'quests:quest_meadow_moonpetal']) {
    const faction = relatedForEntry(questId).outgoing.find((g) => g.family === 'factions');
    assert.ok(faction, `${questId} links its faction reward`);
    assert.equal(faction.links[0].entryId, 'factions:faction_human');
    assert.deepEqual(faction.links[0].fields, ['faction_reward']);
  }
});

test('round 23 dialogue actions link their quests through action_data.quest_id', () => {
  const actionDialogueQuests = [
    ['dialogues:gull_cairn_watcher_talk', 'quests:quest_gull_cliff_count'],
    ['dialogues:gull_cairn_watcher_talk', 'quests:quest_gull_nest_break'],
    ['dialogues:sundered_wreck_diver_talk', 'quests:quest_sea_wreck_word'],
    ['dialogues:sundered_wreck_diver_talk', 'quests:quest_sea_pearl_tally'],
    ['dialogues:haven_hull_keeper_talk', 'quests:quest_haven_rib_watch'],
  ];
  for (const [dialogueId, questId] of actionDialogueQuests) {
    const group = relatedForEntry(dialogueId).outgoing.find((g) => g.family === 'quests');
    const link = group?.links.find((l) => l.entryId === questId);
    assert.ok(link, `${dialogueId} action links ${questId}`);
    assert.ok(link.fields.includes('nodes.choices.action_data.quest_id'), `${dialogueId} -> ${questId} uses the action edge`);
  }
  for (const questId of [
    'quests:quest_gull_cliff_count',
    'quests:quest_gull_kelp_catch',
    'quests:quest_gull_nest_break',
    'quests:quest_sea_wreck_word',
    'quests:quest_sea_diver_count',
    'quests:quest_sea_pearl_tally',
  ]) {
    const related = relatedForEntry(questId);
    const giver = related.outgoing.flatMap((g) => g.links).find((l) => l.fields.includes('giver_npc_id'));
    assert.ok(giver, `${questId} has a giver NPC link`);
    const dialogue = related.incoming.find((g) => g.family === 'dialogues');
    assert.ok(
      dialogue?.links.some((l) => l.fields.includes('nodes.choices.action_data.quest_id')),
      `${questId} is referenced by its dialogue action`,
    );
  }
  for (const questId of ['quests:quest_gull_nest_break', 'quests:quest_sea_pearl_tally']) {
    const faction = relatedForEntry(questId).outgoing.find((g) => g.family === 'factions');
    assert.ok(faction, `${questId} links its faction reward`);
    assert.equal(faction.links[0].entryId, 'factions:faction_human');
    assert.deepEqual(faction.links[0].fields, ['faction_reward']);
  }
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

test('place story beats: dialogue trees link to their real place records', () => {
  const beats = [
    ['dialogues:deep_warden_greeting', 'zones:zone_dungeon_forest_depths', 'Gloamwood Depths'],
    ['dialogues:village_herbalist_intro', 'zones:zone_dungeon_forest_depths', 'Gloamwood Depths'],
    ['dialogues:village_elder_greeting', 'zones:zone_arena_coliseum', 'Haven Coliseum'],
    ['dialogues:strand_keeper_greeting', 'zones:zone_arena_coliseum', 'Haven Coliseum'],
    ['dialogues:concord_herald_intro', 'zones:zone_royale_valley', 'The Sundered Valley'],
    ['dialogues:strand_keeper_greeting', 'zones:zone_royale_valley', 'The Sundered Valley'],
    ['dialogues:sundered_salvor_talk', 'zones:zone_dungeon_sunken_vault', 'The Sunken Vault'],
    ['dialogues:village_banker_intro', 'zones:zone_dungeon_sunken_vault', 'The Sunken Vault'],
    ['dialogues:deep_warden_greeting', 'zones:zone_deep_root_camp', 'The Root Camp'],
    ['dialogues:village_herbalist_intro', 'zones:zone_deep_root_camp', 'The Root Camp'],
    ['dialogues:gull_moor_keeper_talk', 'zones:zone_gull_island', 'Gull Island'],
    ['dialogues:gull_cairn_watcher_talk', 'zones:zone_gull_island', 'Gull Island'],
    ['dialogues:highlands_gateward_talk', 'zones:zone_dark_highlands', 'Dark Highlands'],
    ['dialogues:highlands_stair_keeper_talk', 'zones:zone_dark_highlands', 'Dark Highlands'],
    ['dialogues:jungle_shrine_keeper_talk', 'zones:zone_biome_jungle_shrine', 'The Verdant Shrine'],
    ['dialogues:savanna_veldt_herder_talk', 'zones:zone_biome_savanna_totem', 'The Golden Veldt Totem'],
    ['dialogues:taiga_stela_trapper_talk', 'zones:zone_biome_taiga_stela', 'The Frostpine Stela'],
    ['dialogues:highlands_stair_keeper_talk', 'zones:zone_biome_tundra_cairn', 'The Pale Cairn'],
    ['dialogues:meadowhaven_fieldward_talk', 'zones:zone_starter_plains', 'Meadowhaven'],
    ['dialogues:haven_hull_keeper_talk', 'zones:zone_village_center', 'Haven'],
    ['dialogues:gloamwood_woodcutter_talk', 'zones:zone_forest_meadow', 'Gloamwood Meadow'],
    ['dialogues:sundered_wreck_diver_talk', 'zones:zone_sundered_sea', 'Sundered Sea'],
    ['dialogues:concord_herald_intro', 'zones:zone_nexus_central', 'Nexus Central'],
    ['dialogues:sundered_ferry_talk', 'zones:zone_sun_pans', 'The Sun Pans'],
    ['dialogues:savanna_veldt_herder_talk', 'zones:zone_biome_badlands_arch', 'The Emberreach Arch'],
    ['dialogues:emberreach_archward_talk', 'zones:zone_biome_badlands_arch', 'The Emberreach Arch'],
    ['dialogues:haven_hull_keeper_talk', 'zones:zone_arena_sandpit', 'Haven Sandpit'],
    ['dialogues:tundra_cairn_keeper_talk', 'zones:zone_biome_tundra_cairn', 'The Pale Cairn'],
  ];
  for (const [dialogueId, placeId, placeName] of beats) {
    const related = relatedForEntry(dialogueId);
    const zoneGroup = related.outgoing.find((g) => g.family === 'zones');
    const link = zoneGroup?.links.find((l) => l.entryId === placeId);
    assert.ok(link, `${dialogueId} links to ${placeId}`);
    assert.deepEqual(link.fields, ['nodes.place_id']);
    assert.equal(link.name, placeName);
  }
});

test('graph report totals and family counts match the generated declaration', () => {
  const report = graphReport();
  const decl = loadDeclaration(DECLARATION);
  assert.deepEqual(report.totals, {
    families: 62,
    records: 1736,
    edges: 7185,
    orphans: 101,
    checkFirst: 0,
    leaves: 101,
    dangling: 0,
    baselined: 0,
    unbaselined: 0,
    baselines: 0,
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
    '0a75a72f04e4c52aec35b61f084ae1ef2b26b008a2772b0904b4c8b60a76a9cb',
  );
});

test('graph report orphan list is pinned and isolated in both directions', () => {
  const report = graphReport();
  assert.equal(report.orphans.length, 101);
  assert.equal(report.orphans.filter((o) => o.checkFirst).length, 0);
  assert.equal(report.orphans.filter((o) => o.leaf !== null).length, 101);
  assert.equal(sha256(report.orphans.map((o) => o.entryId)), 'eb9fb3a375d7c9d79bcdce2d7e14cc7260b47a0da6cd46e93e1c1f40954cc242');
  assert.equal(
    sha256(report.orphans.filter((o) => o.checkFirst).map((o) => o.entryId)),
    '4f53cda18c2baa0c0354bb5f9a3ecbe5ed12ab4d8e11ba873c2f11161202b945',
  );
  assert.deepEqual(report.orphans.filter((o) => o.checkFirst).map((o) => o.entryId), []);
  assert.equal(
    sha256(report.orphans.filter((o) => o.leaf !== null).map((o) => [o.entryId, o.leaf])),
    'bf33c91c2e07c4dfe2c83092bb6d04191b5f51f66ee8db8504e5d49d1a4ab4cf',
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
  // Round 7: a wired status effect is linked, not an unused leaf.
  const wall = report.orphans.find((o) => o.entryId === 'status_effects:buff_firewall_protect');
  assert.equal(wall, undefined, 'Firewall Protected is linked by a skill, not an orphan');
  assert.deepEqual(relatedForEntry('status_effects:buff_firewall_protect').incoming.map((g) => [g.family, g.links.map((l) => l.entryId)]), [
    ['skills', ['skills:synthetic_system_shield']],
  ]);
  const vet = report.orphans.find((o) => o.entryId === 'titles:veteran');
  assert.ok(vet, 'the code-granted veteran title is an explained leaf');
  assert.match(vet.leaf || '', /^code-owned: PlayerManager\.level_up/);
  const combatBalance = report.orphans.find((o) => o.entryId === 'balance:combat_balance');
  assert.ok(combatBalance, 'combat_balance is a declared leaf');
  assert.match(combatBalance.leaf || '', /CombatMath/);
  const qosChat = report.orphans.find((o) => o.entryId === 'security:gate_qos_chat');
  assert.ok(qosChat, 'gate_qos_chat is a declared leaf');
  assert.match(qosChat.leaf || '', /QoS\._rate_limit_impl/);
  const decl = loadDeclaration(DECLARATION);
  // Round 9/10: the four remaining runtime-config roots leaves name their readers.
  for (const [id, reader] of [
    ['roots:parameters/disabled_content_packs', 'ContentPacks.disabled_set'],
    ['roots:parameters/level_cap_override', 'ShardTuning.apply'],
    ['roots:parameters/xp_ratio_override', 'ShardTuning.apply'],
    ['roots:instance_types/dungeon', 'OpenSeedRegistry.register'],
  ]) {
    const row = report.orphans.find((o) => o.entryId === id);
    assert.ok(row && row.leaf, `${id} is a declared leaf`);
    assert.match(row.leaf, new RegExp(reader.replace('.', '\\.')));
  }
  // Round 10 cuts: the seven dead leaves are gone from the graph and manifest.
  for (const id of [
    'items:item_tallow_candle',
    'models:block_ref_cube',
    'targets:target_dwelling',
    'security:gate_qos_item_action',
    'security:gate_qos_trade',
    'roots:instance_types/arena',
    'roots:instance_types/raid',
  ]) {
    assert.equal(report.orphans.find((o) => o.entryId === id), undefined, `${id} is cut`);
  }
  const cutRecords = [
    'items/item_tallow_candle.tres',
    'models/blocks/block_ref_cube.tres',
    'targets/target_dwelling.tres',
    'security/gates/gate_qos_item_action.tres',
    'security/gates/gate_qos_trade.tres',
    'roots/world/instance_types/arena.tres',
    'roots/world/instance_types/raid.tres',
  ];
  for (const record of cutRecords) {
    assert.ok(!decl.leaves.some((l) => l.record === record), `${record} is not declared`);
  }
  const manifest = JSON.parse(readFileSync(new URL('../game/data/leaf_manifest.json', import.meta.url), 'utf-8'));
  assert.equal(manifest.leaves.length, 101, 'leaf manifest carries all 101 leaves');
  assert.equal(decl.leaves.length, 101);
  for (const record of cutRecords) {
    assert.ok(!manifest.leaves.some((l) => l.path === `game/data/${record}`), `${record} is absent from the manifest`);
  }
  for (const leaf of manifest.leaves) {
    assert.ok(decl.leaves.some((d) => `game/data/${d.record}` === leaf.path && d.reason === leaf.reason), `${leaf.path} matches relations.json`);
    assert.ok(leaf.reader && leaf.reader.file && leaf.reader.symbol, `${leaf.path} names its reader`);
    assert.ok(Number.isInteger(leaf.round) && leaf.round >= 5, `${leaf.path} names its round`);
  }
  // Round 11: the DEV_ONLY bench leaf names its real runtime scanner reader,
  // not the test-only GlobeBoot helper that merely uses it in probes.
  const benchLeaf = manifest.leaves.find((l) => l.path === 'game/data/worlds/world_bench.tres');
  assert.deepEqual(benchLeaf?.reader, {
    file: 'game/core/frame/srv/world_registry.gd',
    symbol: 'load_worlds',
  });
  assert.match(benchLeaf?.reason || '', /WorldRegistry\.load_worlds/);
  // Every declared leaf is an orphan, so no leaf is silently ignored.
  assert.equal(decl.leaves.length, 101);
  for (const leaf of decl.leaves) {
    const rel = (o) => String(o.source || '').replace(/^game\/data\//, '');
    assert.ok(report.orphans.some((o) => o.leaf === leaf.reason && rel(o) === leaf.record), `${leaf.record} is an orphan leaf`);
  }
});

test('leaf manifest gate lists every orphan and refuses an unlisted new orphan (negative control)', () => {
  const manifest = JSON.parse(readFileSync(new URL('../game/data/leaf_manifest.json', import.meta.url), 'utf-8'));
  const report = graphReport();
  assert.deepEqual(unlistedOrphanFailures(manifest.leaves, report.orphans), []);
  const unlisted = {
    source: 'game/data/models/props/probe_unlisted.tres',
    entryId: 'models:probe_unlisted',
    checkFirst: true,
  };
  const failures = unlistedOrphanFailures(manifest.leaves, [...report.orphans, unlisted]);
  assert.equal(failures.length, 1);
  assert.match(failures[0], /probe_unlisted.*check-first/);
});

test('new declared edges close monster skills, model paths, houses, achievements and worlds', () => {
  const report = graphReport();
  const decl = loadDeclaration(DECLARATION);
  assert.ok(decl.edges.some((e) => e.family === 'enemies' && e.field === 'skills' && e.kind === 'refs' && e.target === 'skills'));
  assert.ok(decl.edges.some((e) => e.family === 'achievements' && e.field === 'required_achievements' && e.kind === 'refs' && e.target === 'achievements'));
  assert.ok(decl.edges.some((e) => e.family === 'world_content' && e.field === 'structures.target_world' && e.kind === 'nested' && e.target === 'worlds'));
  assert.ok(!decl.edges.some((e) => e.family === 'worlds' && (e.field === 'parent_world' || e.field === 'content_world')));
  for (const id of ['achievements:ob_wake', 'achievements:ob_first_skill', 'achievements:ob_first_kill', 'achievements:ob_loot', 'achievements:ob_explorer', 'achievements:ob_graduation', 'achievements:waymaker_10', 'achievements:kill_streak_3', 'worlds:moon']) {
    assert.ok(!report.orphans.some((o) => o.entryId === id), `${id} is linked, not an orphan`);
  }
  assert.equal(report.orphans.find((o) => o.entryId === 'consumables:tea_kelp_broth'), undefined, 'tea_kelp_broth is linked by the Causeway Reliquary loot table, not a leaf');
  const bench = report.orphans.find((o) => o.entryId === 'worlds:bench');
  assert.ok(bench, 'the DEV_ONLY bench world is an orphan leaf');
  assert.equal(bench.checkFirst, false);
  assert.match(bench.leaf || '', /DEV_ONLY 100 m test bench/);
  assert.deepEqual(relatedForEntry('worlds:moon').incoming.map((g) => [g.family, g.links.map((l) => [l.entryId, l.fields])]), [
    ['biomes', [
      ['biomes:biome_moon_crater', ['world_id']],
      ['biomes:biome_moon_regolith', ['world_id']],
      ['biomes:biome_moon_rim', ['world_id']],
    ]],
    ['world_content', [['world_content:main', ['structures.target_world']]]],
  ]);
  assert.deepEqual(relatedForEntry('achievements:ob_first_skill').incoming.map((g) => [g.family, g.links.map((l) => l.entryId)]), [
    ['achievements', ['achievements:ob_first_kill']],
  ]);
  assert.equal(decl.pathEdges.length, 5);
  assert.ok(decl.pathEdges.filter((e) => e.family !== 'mounts' && e.family !== 'gliders').every((e) => e.kind === 'virtual' && e.pattern === 'res://data/models/props/<model>.glb'));
  assert.ok(decl.pathEdges.some((e) => e.family === 'mounts' && e.field === 'model_path' && e.target === 'models' && e.kind === 'virtual' && e.pattern === 'res://data/models/mounts/<model>.glb'));
  assert.ok(decl.pathEdges.some((e) => e.family === 'gliders' && e.field === 'model_path' && e.target === 'models' && e.kind === 'virtual' && e.pattern === 'res://data/models/gliders/<model>.glb'));
  for (const id of ['models:glider_drift_kite', 'models:glider_weaver_kite', 'oceans:ocean_deep_root_pool']) {
    assert.ok(!report.orphans.some((o) => o.entryId === id), `${id} is linked, not an orphan`);
  }
  assert.deepEqual(decl.deepEdges, [
    {
      family: 'dialogues',
      field: 'nodes.choices.action_data.quest_id',
      target: 'quests',
      kind: 'nested',
      required: false,
    },
  ]);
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
  assert.equal(rEnemies.totals.orphans, report.totals.orphans + 10);
  assert.equal(rEnemies.totals.checkFirst, report.totals.checkFirst + 10);
  assert.ok(rEnemies.orphans.some((o) => o.entryId === 'skills:monster_bite'));
  const droppedPath = {
    ...decl,
    pathEdges: decl.pathEdges.filter((e) => !(e.family === 'furnishings' && e.field === 'model_path')),
  };
  const rPath = graphReportFor(droppedPath);
  assert.equal(rPath.totals.orphans, report.totals.orphans + 11);
  assert.equal(rPath.totals.checkFirst, report.totals.checkFirst + 11);
  assert.ok(rPath.orphans.some((o) => o.entryId === 'models:furn_anvil_iron'));
  const droppedAchievements = { ...decl, edges: decl.edges.filter((e) => !(e.family === 'achievements' && e.field === 'required_achievements')) };
  const rAchievements = graphReportFor(droppedAchievements);
  assert.equal(rAchievements.totals.orphans, report.totals.orphans + 8);
  assert.equal(rAchievements.totals.checkFirst, report.totals.checkFirst + 8);
  const wake = rAchievements.orphans.find((o) => o.entryId === 'achievements:ob_wake');
  assert.ok(wake && wake.checkFirst, 'ob_wake returns to check-first when required_achievements is dropped');
  // T125: the moon world content record is held in the graph by its lore band
  // edges (the moon has band records, no zone rows). Dropping them orphans it.
  const droppedLoreBands = { ...decl, edges: decl.edges.filter((e) => !(e.family === 'world_content' && e.field === 'lore.band_id')) };
  const rLoreBands = graphReportFor(droppedLoreBands);
  assert.equal(rLoreBands.totals.orphans, report.totals.orphans + 1);
  assert.equal(rLoreBands.totals.checkFirst, report.totals.checkFirst);
  assert.ok(rLoreBands.orphans.some((o) => o.entryId === 'world_content:moon' && !o.checkFirst));
});

test('graph report carries no dangling values and no baselines', () => {
  const report = graphReport();
  assert.equal(report.dangling.length, 0);
  assert.equal(report.baselines.length, 0);
  assert.equal(report.totals.unbaselined, 0);
  assert.equal(report.totals.baselined, 0);
  assert.equal(
    sha256(report.dangling.map((d) => [d.sourceRel, d.field, d.value, d.baseline?.expires || null])),
    '4f53cda18c2baa0c0354bb5f9a3ecbe5ed12ab4d8e11ba873c2f11161202b945',
  );
  assert.equal(
    sha256(report.baselines.map((b) => [b.record, b.field, b.expires])),
    '4f53cda18c2baa0c0354bb5f9a3ecbe5ed12ab4d8e11ba873c2f11161202b945',
  );
  const decl = loadDeclaration(DECLARATION);
  assert.deepEqual(decl.baselines, []);
});


test('baseline sections 2 and 4 agree with the graph and the check fails on drift', () => {
  const doc = readFileSync(BASELINE_DOC, 'utf-8');
  const decl = loadDeclaration(DECLARATION);
  assert.equal(docGraphDiff(doc, decl), null, 'current doc matches game/data/relations.json');
  assert.match(doc, /\| `achievements` \| `required_achievements` \| refs \| `achievements` \| yes \|/);
  assert.match(doc, /\| `world_content` \| `structures\.target_world` \| nested \| `worlds` \| yes \|/);
  assert.match(doc, /### 2\.1 Declared families \(62\)/);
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

test('Codex place rows mark seen once and only for walked places', () => {
  const places = lorePlaces();
  assert.equal(places.length, 28);
  assert.equal(new Set(places.map((p) => p.placeId)).size, 28);
  assert.ok(places.some((p) => p.placeId === 'zone_starter_plains' && p.title === 'Meadowhaven'));
  assert.ok(places.some((p) => p.placeId === 'biome_moon_rim' && p.title === 'The Rim'));
  const store = (raw) => ({ getItem: (key) => (key === VISITED_PLACES_KEY ? raw : null) });
  const walked = readVisitedPlaces(
    store(JSON.stringify(['zone_starter_plains', 'biome_moon_rim', 'zone_not_real'])),
  );
  const rows = placeRows(walked);
  assert.equal(rows.length, places.length);
  assert.deepEqual(
    rows.filter((r) => r.seen).map((r) => r.placeId),
    ['zone_starter_plains', 'biome_moon_rim'],
  );
  assert.equal(rows.filter((r) => r.seen).length, 2);
  assert.equal(placeMark(true), 'seen');
  assert.equal(placeMark(false), 'not seen');
  assert.ok(rows.every((r) => typeof r.seen === 'boolean' && placeMark(r.seen).length > 0));
  // Negative controls: no store, empty list, bad JSON, wrong shape mark nothing.
  for (const raw of [null, '[]', 'not json', '{"zone_starter_plains": true}', '"zone_starter_plains"']) {
    const none = placeRows(readVisitedPlaces(store(raw)));
    assert.equal(none.filter((r) => r.seen).length, 0, `raw ${String(raw)} marks nothing`);
  }
  // The storage key is the same constant the game's visit ledger writes.
  const zoneSrc = readFileSync(
    new URL('../game/core/services/zone_manager.gd', import.meta.url),
    'utf-8',
  );
  assert.match(zoneSrc, /const VISITED_STORAGE_KEY := "synmergia\.visitedPlaces"/);
  assert.equal(VISITED_PLACES_KEY, 'synmergia.visitedPlaces');
});

test('Codex next unwalked hint moves to the next place after a walk', () => {
  const store = (raw) => ({ getItem: (key) => (key === VISITED_PLACES_KEY ? raw : null) });
  const mainPlaces = (raw) => placeRows(readVisitedPlaces(store(raw))).filter((p) => p.world === 'main');
  const before = mainPlaces(null);
  assert.equal(nextUnwalkedPlace(before)?.placeId, 'zone_starter_plains');
  assert.equal(nextUnwalkedHint(before), 'Next unwalked: Meadowhaven');
  const afterWalk = mainPlaces(JSON.stringify(['zone_starter_plains']));
  assert.equal(nextUnwalkedPlace(afterWalk)?.placeId, 'zone_village_center');
  assert.equal(nextUnwalkedHint(afterWalk), 'Next unwalked: Haven');
  const afterTwo = mainPlaces(JSON.stringify(['zone_starter_plains', 'zone_village_center']));
  assert.equal(nextUnwalkedPlace(afterTwo)?.placeId, 'zone_forest_meadow');
  assert.equal(nextUnwalkedHint(afterTwo), 'Next unwalked: Gloamwood Meadow');
  const allIds = JSON.stringify(before.map((p) => p.placeId));
  const allWalked = mainPlaces(allIds);
  assert.equal(nextUnwalkedPlace(allWalked), null);
  assert.equal(nextUnwalkedHint(allWalked), 'Every place here is walked.');
  const junk = mainPlaces(JSON.stringify(['zone_not_real']));
  assert.equal(nextUnwalkedPlace(junk)?.placeId, 'zone_starter_plains');
});

test('Codex and Chronicle next unwalked hint read one ledger and name the same place', () => {
  const store = (raw) => ({ getItem: (key) => (key === VISITED_PLACES_KEY ? raw : null) });
  const rowsFor = (ids) => placeRows(readVisitedPlaces(store(JSON.stringify(ids))));
  const all = placeRows(readVisitedPlaces(store(null)));
  assert.equal(all.length, 28);
  // Same ledger, same global place order the Chronicle reads from the game.
  assert.equal(nextUnwalkedHint(all), 'Next unwalked: Meadowhaven');
  const mainIds = all.filter((p) => p.world === 'main').map((p) => p.placeId);
  assert.equal(nextUnwalkedHint(rowsFor(mainIds)), 'Next unwalked: The Regolith');
  assert.equal(nextUnwalkedHint(rowsFor(mainIds.concat(['biome_moon_regolith', 'biome_moon_crater', 'biome_moon_rim']))), 'Next unwalked: The Root Camp');
  assert.equal(nextUnwalkedHint(rowsFor(all.slice(0, -1).map((p) => p.placeId))), 'Next unwalked: Haven Sandpit');
  assert.equal(nextUnwalkedHint(rowsFor(all.map((p) => p.placeId))), 'Every place here is walked.');
  // Both sides name one storage key, one wording, and one all-place ledger.
  const codexSrc = readFileSync(new URL('../src/lib/codex.ts', import.meta.url), 'utf-8');
  const pageSrc = readFileSync(new URL('../src/pages/CodexPage.tsx', import.meta.url), 'utf-8');
  const dataSrc = readFileSync(new URL('../game/core/services/data_service.gd', import.meta.url), 'utf-8');
  const chronicleSrc = readFileSync(new URL('../game/ui/components/chronicle_ui.gd', import.meta.url), 'utf-8');
  const zoneSrc = readFileSync(new URL('../game/core/services/zone_manager.gd', import.meta.url), 'utf-8');
  assert.match(codexSrc, /VISITED_PLACES_KEY = 'synmergia\.visitedPlaces'/);
  assert.match(zoneSrc, /const VISITED_STORAGE_KEY := "synmergia\.visitedPlaces"/);
  assert.match(dataSrc, /func next_unwalked_hint\(visited_ids: Array\) -> String/);
  assert.match(dataSrc, /"Next unwalked: %s" % str\(next\.get\("title", ""\)\)/);
  assert.ok(dataSrc.includes('Every place here is walked.'));
  assert.match(chronicleSrc, /ds\.next_unwalked_hint\(visited\)/);
  assert.match(pageSrc, /nextUnwalkedPlace\(allPlaces\)/);
  assert.match(pageSrc, /nextUnwalkedHint\(allPlaces\)/);
  assert.match(pageSrc, /<PlacesBlock places=\{entryPlaces\} allPlaces=\{places\} \/>/);
});
