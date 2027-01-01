// Generate Synmergia's `relations.json` from the tree, plus the human curation.
//
// The graph is DERIVED (tresridge's resolution rule seeds it); the curation below
// is the part no rule can infer - which residue field is a real edge, which is a
// host-owned literal, and which targets are unions. This is the whole adoption
// step: run `graph`, correct the residue, commit the result.
//
// Usage:  TRESRIDGE=/path/to/tresridge/bin/cli.mjs node scripts/gen-relations.mjs [--write]
// Without --write it prints the declaration to stdout for review.

import { execFileSync } from 'node:child_process';
import { mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { BASELINE_DOC, updateBaselineDoc } from './data_graph_docs.mjs';

const HERE = dirname(fileURLToPath(import.meta.url));
const REPO = join(HERE, '..');
const DATA = join(REPO, 'game', 'data');
const OUT = join(DATA, 'relations.json');
// The engine's copy: a generated GDScript table, because whether a `.json` is
// inside an export pack is an export-filter decision, and a law should not
// depend on one. `relations.json` remains the source (ruling 3 in
// labs/prd-tres.md); the lane diffs BOTH files, so the table cannot rot between
// the gate and the build.
const GD_OUT = join(REPO, 'game', 'core', 'data', 'relation_families.gd');
// The checked-in leaf manifest: every declared leaf's path, its runtime reader
// (file + symbol), the reason, and the round that declared it.
const LEAF_MANIFEST = join(DATA, 'leaf_manifest.json');
// Invoke the sibling's PUBLIC CLI, never its internals - the interop law is
// "no host imports a sibling to check a sibling; it invokes the sibling's CLI".
// The standard is public on npm (`tresridge@1.2.0`, the version CI pins), but
// the path still comes from the environment rather than a package name: an
// unset TRESRIDGE is a named refusal here, not a module-resolution stack.
const CLI = process.env.TRESRIDGE;
if (!CLI) {
  console.error('gen-relations: TRESRIDGE is unset - point it at the standard\'s CLI.');
  console.error('  TRESRIDGE=/path/to/tresridge/bin/cli.mjs node scripts/gen-relations.mjs [--write]');
  process.exit(2);
}

// ---------------------------------------------------------------------------
// The curation. Every entry is a decision the resolution rule could not make.
// ---------------------------------------------------------------------------

// An item id lives across several directories - `wep_iron_sword` (weapons),
// `arm_leather_chest` (armors), `res_ore_silver` (resources), ... - so the target
// is a UNION family, not one directory.
const ITEM_FAMILIES = ['weapons', 'armors', 'accessories', 'resources', 'items', 'consumables', 'gliders'];

// Residue fields: the rule could not name a target, so a human does.
// `target` names a family (or union); `literal` means a host-owned id that is not
// a reference at all (a service class, a visual stem, an empty slot).
const CURATED = {
  'enemies.equipment_ids': { target: ['weapons', 'armors'], kind: 'refs' },
  'hordes.boss_template_id': { target: ['enemies', 'world_bosses'], kind: 'ref' },
  'world_bosses.boss_template_id': { target: ['enemies', 'world_bosses'], kind: 'ref' },
  'hordes.waves.boss_template_id': { target: ['enemies', 'world_bosses'], kind: 'nested' },
  'spawn_tables.entries.template_id': { target: 'enemies', kind: 'nested' },
  'skills.effects.effect_id': { target: 'status_effects', kind: 'nested' },
  'enemies.skills': { target: 'skills', kind: 'refs' },
  'territories.controller_id': { target: 'factions', kind: 'ref' },
  // Optional named weather event a dialogue variant is tied to (empty = band only).
  'dialogue_variants.weather_event': { target: 'weather_events', kind: 'ref', required: false },
  // Optional zone whose lore row a dialogue variant draws on (T126; empty = no lore line).
  'dialogue_variants.lore_zone': { target: 'zones', kind: 'ref', required: false },
  // Optional band the local player walked most recently for a reactive line (T131).
  'dialogue_variants.last_band': { target: 'biomes', kind: 'ref', required: false },
  // Optional place a dialogue beat speaks about (T151): a ZoneData or a
  // BiomeBand id held on the node dict; empty/absent = no place beat.
  'dialogues.nodes.place_id': { target: ['zones', 'biomes'], kind: 'nested', required: false },
  // Host-owned, not references:
  // T161 (round 26): the rival pair is deliberately symmetric (Human<->Akkan,
  // Synthetic<->Neutral), so it is a standing lookup, not a DAG graph edge.
  'factions.rival_faction_id': { literal: true, required: false, note: 'a mutual rival pair id (symmetric ring, not a DAG edge)' },
  'npc_offerings.service_id': { literal: true, note: 'a service class name (PremiumShopService), not a record id' },
  // T160 (round 25): a quartermaster offering names the faction whose rank
  // gates its wares (optional; ordinary vendors leave it empty).
  'npc_offerings.faction_id': { target: 'factions', kind: 'ref', required: false },
  // T160: a reputation source names its faction, NPC, item and optional lore tie.
  'reputation_sources.faction_id': { target: 'factions', kind: 'ref' },
  'reputation_sources.npc_id': { target: 'npc', kind: 'ref' },
  'reputation_sources.item_id': { target: ITEM_FAMILIES, kind: 'nested' },
  'reputation_sources.lore_source_id': { target: 'lore_sources', kind: 'ref', required: false },
  'worlds.terrain_backend_id': { literal: true, note: 'a terrain backend key (sundered), not a content record' },
  'territories.active_war_id': { literal: true, note: 'empty until a war is declared' },
  'territories.boss_ids': { literal: true, note: 'empty; bosses are named on the horde, not the territory' },
  'balance.rolls.roll_id': { literal: true, note: 'a pull label (tide/depths), not a record id' },
  'balance.skus.sku_id': { literal: true, note: 'a store SKU (sigil_100), not a content record' },
  'balance.sinks.offer_id': { literal: true, note: 'a shop offer key (respawn_soulbind_ticket), not a content record; sink_id is the grant target' },
  'achievements.target_type': { literal: true, note: 'not a reference: enum/display text, judged by hand' },
  'dialogues.nodes.choices': { literal: true, note: 'not a reference: enum/display text, judged by hand' },
  'hordes.instance_scope': { literal: true, note: 'not a reference: enum/display text, judged by hand' },
  'quests.objectives.target': { literal: true, note: 'not a reference: enum/display text, judged by hand' },
  // T156: canonical record/place reference for a quest step (enemy, item,
  // zone, biome, NPC or recipe id); optional for legacy authored steps.
  'quests.objectives.record_id': { target: [...ITEM_FAMILIES, 'enemies', 'zones', 'biomes', 'npc', 'recipes'], kind: 'nested', required: false },
  // T157: the scalar reputation reward names a faction record; legacy quests
  // leave it empty, so the edge stays optional.
  'quests.faction_reward': { target: 'factions', kind: 'ref', required: false },
  // T159 (round 24): hub notice boards name their zone; lore sources name
  // their hub, and optionally the quest / NPC / faction their prose ties to.
  'notice_boards.zone_id': { target: 'zones', kind: 'ref' },
  // T0G06T (round 27): a hub letter post names the zone it stands in.
  'mail_posts.zone_id': { target: 'zones', kind: 'ref' },
  // Round 14: an authored post delivery is keyed once-only and may gate on a
  // completed quest and carry a parcel of real items.
  'mail_posts.delivery_id': { literal: true, required: false, note: 'once-only delivery key for a world post, not a record id' },
  'mail_posts.requires_quest': { target: 'quests', kind: 'ref', required: false },
  'mail_posts.parcel.item_id': { target: ITEM_FAMILIES, kind: 'nested', required: false },
  // T0G06T: a quest may grant a title by id (optional; most quests leave it empty).
  'quests.title_reward': { target: 'titles', kind: 'ref', required: false },
  'lore_sources.zone_id': { target: 'zones', kind: 'ref' },
  // Round 17: a landmark readable names the landmark it stands at (optional;
  // hub readables leave it empty and stand at the zone bind point).
  'lore_sources.landmark_id': { target: 'landmarks', kind: 'ref', required: false },
  'lore_sources.quest_id': { target: 'quests', kind: 'ref', required: false },
  'lore_sources.npc_id': { target: 'npc', kind: 'ref', required: false },
  'lore_sources.faction_id': { target: 'factions', kind: 'ref', required: false },

  // Residue the rule could not name a target for. Each is a real reference the
  // human resolves; a `literal` row above is the opposite decision.
  'achievements.title_reward': { target: 'titles', kind: 'ref' },
  // Prerequisite chain among achievements (ob_first_skill requires ob_wake, ...).
  'achievements.required_achievements': { target: 'achievements', kind: 'refs' },
  'armors.required_class': { target: 'classes', kind: 'ref' },
  'balance.items_by_role': { target: 'weapons', kind: 'nested' },
  'classes.skill_tree_unlocks': { target: 'skills', kind: 'nested' },
  'classes.starting_skills': { target: 'skills', kind: 'nested' },
  'events.rewards.id': { target: 'items', kind: 'nested' },
  // Round 14: a zone-scoped ambient event names the hub zone whose kills/loot
  // it modifies; empty means every zone (the shipped weekend event).
  'events.affected_zones': { target: 'zones', kind: 'refs', required: false },
  'furnishings.dismantle_returns.id': { target: 'resources', kind: 'nested' },
  'gates.key_mount_ids': { target: 'mounts', kind: 'refs' },
  'mounts.source_ref': { target: 'loot_tables', kind: 'ref' },
  'npc.includes.ref_id': { target: 'npc_offerings', kind: 'nested' },
  // A quest reward names any item id (`item_gear_cloak_canon`,
  // `item_quest_sealed_writ`), so the union is the item family set, not a
  // hand-written triple that drifts from ITEM_FAMILIES the next time a family
  // is added.
  'quests.rewards.id': { target: ITEM_FAMILIES, kind: 'nested' },
  'quests.zone_restriction': { target: 'zones', kind: 'ref' },
  'skills.required_class': { target: 'classes', kind: 'ref' },
  'species.home_faction': { target: 'factions', kind: 'ref' },
  'species.home_zone': { target: 'zones', kind: 'ref' },
  'territories.claimants.id': { target: 'factions', kind: 'nested' },
  // Achievement/quest source ids. Purchase and level titles leave the field
  // empty; their real grants are the sigil sink rows and TitleService level hook.
  // T0G06T: a QUEST-method title names the quest whose title_reward grants it.
  'titles.unlock_source': { target: ['achievements', 'mysteries', 'quests'], kind: 'ref' },
  // Round 16: a faction rank title names the faction whose rank grants it;
  // every other title leaves the field empty.
  'titles.unlock_faction': { target: 'factions', kind: 'ref', required: false },
  'vehicles.route_gateways': { target: 'gateways', kind: 'nested' },
  'weapons.required_class': { target: 'classes', kind: 'ref' },
  'weather_events.stir_horde_config': { target: 'hordes', kind: 'ref' },
  'zones.npcs': { target: ['models', 'npc'], kind: 'nested' },
  // #192 world content: a roster row names another record, one level down, so
  // the rule sees `_id`/`_ids` residue it cannot resolve to a family by name.
  // The portal's ref_id is a gateway; a gate and a plot carry no id at all.
  'world_content.enemy_batches.template_id': { target: 'enemies', kind: 'nested' },
  'world_content.town_npcs.npc_id': { target: 'npc', kind: 'nested' },
  'world_content.guards.guard_id': { target: 'guards', kind: 'nested' },
  'world_content.structures.ref_id': { target: 'gateways', kind: 'nested' },
  // Zone lore (T123): each prose entry names the real zone it speaks about.
  'world_content.lore.zone_id': { target: 'zones', kind: 'nested' },
  // Band lore (T125): an outer band's prose entry names its BiomeBand record.
  'world_content.lore.band_id': { target: 'biomes', kind: 'nested' },
  // A gate structure names the world it leads to (`moon`, `underworld`).
  'world_content.structures.target_world': { target: 'worlds', kind: 'nested' },
  // A sigil sink names the record it grants: a mount, a title or the
  // Soulbinder's Ticket item. Respawn rows share the item id and keep distinct
  // offer_id product keys for the single ticket and the x8 slice.
  'balance.sinks.sink_id': { target: ['mounts', 'titles', 'items'], kind: 'nested' },
};

// Edges the rule guessed at one family, but which are really a union.
const RETARGET = {
  'loot_tables.entries.item_id': ITEM_FAMILIES,
  'npc_offerings.catalog_items.item_id': ITEM_FAMILIES,
  // Recipe slots hold any item id, so the inferred single family (`items`) would
  // refuse every weapon/armor/resource id a recipe actually names.
  'recipes.byproducts.item_id': ITEM_FAMILIES,
  'recipes.inputs.item_id': ITEM_FAMILIES,
  'recipes.output.item_id': ITEM_FAMILIES,
  // A balance row's item id is a harvest yield or a frame row: `res_copper_ore`
  // and `res_salvage_plate` live in `resources/`, an `item_` id in `items/`.
  // The rule guessed one family (`items`) and refused every resource id.
  'balance.rows.item_id': ITEM_FAMILIES,
};

// A family's id prefix, when the derivation cannot see one. A family with a
// single record has no sibling to compare against, so `graph` reports no prefix
// and the record's id would then have to BE the filename stem. `world_content` is
// one record per world whose id is the world's own `WorldData.id` (`main`), and
// the file keeps the `world_content_` prefix; this restores what the one-file
// family cannot show.
const FAMILY_ID_PREFIX = { world_content: 'world_content_' };

// Which payload category the web Codex scans for a family (scripts/sync_godot_data.ts
// reads this generated table instead of its own directory list). The npc
// directory is exposed as the plural `npcs` key; every other family keeps its
// directory key.
const CODEX_CATEGORY = { npc: 'npcs' };

// Which DataService category loads a family. The loader reads this table, so a
// family is scanned because the declaration says so, never a hand list in code.
// A family owned by a consumer outside DataService carries an empty category.
// Any family not named here is its own category (`key`).
const FAMILY_CATEGORY = {
  accessories: 'items',
  armors: 'items',
  consumables: 'items',
  items: 'items',
  resources: 'items',
  weapons: 'items',
  gliders: 'mounts',
  npc: 'npcs',
  physics_layers: 'layer_profiles',
  security: 'security_gates',
  // Consumer-owned families: not DataService catalogs.
  biomes: '',
  content_packs: '',
  dialogues: '',
  guards: '',
  loot_tables: '',
  npc_offerings: '',
  oceans: '',
  roots: '',
  targets: '',
  thermals: '',
  world_bosses: '',
  worlds: '',
};

// Records that are leaves of the id graph by design: no data record points at
// them, and the reason says why that is not a missing link. This list never
// changes the edge set or the orphan count; it keeps a known leaf out of the
// "check first" likely-gap flag. A missing consumer is NOT a leaf by design and
// stays on the check-first list as a follow-up.
const LEAVES = [
  {
    record: "consumables/elixir_gloamward.tres",
    reason: "sold by the Potions & Supplies vendor through category stock (sell_categories [3]); no per-item id field exists",
    reader: { file: "game/core/services/vendor_service.gd", symbol: "_get_items_by_categories" },
    round: 5,
  },
  {
    record: "consumables/elixir_silver_tongue.tres",
    reason: "sold by the Potions & Supplies vendor through category stock (sell_categories [3]); no per-item id field exists",
    reader: { file: "game/core/services/vendor_service.gd", symbol: "_get_items_by_categories" },
    round: 5,
  },
  {
    record: "consumables/elixir_swiftstep.tres",
    reason: "sold by the Potions & Supplies vendor through category stock (sell_categories [3]); no per-item id field exists",
    reader: { file: "game/core/services/vendor_service.gd", symbol: "_get_items_by_categories" },
    round: 5,
  },
  {
    record: "consumables/potion_health_large.tres",
    reason: "sold by the Potions & Supplies vendor through category stock (sell_categories [3]); no per-item id field exists",
    reader: { file: "game/core/services/vendor_service.gd", symbol: "_get_items_by_categories" },
    round: 5,
  },
  {
    record: "consumables/potion_mana_large.tres",
    reason: "sold by the Potions & Supplies vendor through category stock (sell_categories [3]); no per-item id field exists",
    reader: { file: "game/core/services/vendor_service.gd", symbol: "_get_items_by_categories" },
    round: 5,
  },
  {
    record: "skills/general/general_purge.tres",
    reason: "class-agnostic shared verb: DataService.get_general_skills grants it to every class by code; no class record lists it",
    reader: { file: "game/core/services/data_service.gd", symbol: "get_general_skills" },
    round: 5,
  },
  {
    record: "skills/general/general_recover.tres",
    reason: "class-agnostic shared verb: DataService.get_general_skills grants it to every class by code; no class record lists it",
    reader: { file: "game/core/services/data_service.gd", symbol: "get_general_skills" },
    round: 5,
  },
  {
    record: "skills/general/general_shield.tres",
    reason: "class-agnostic shared verb: DataService.get_general_skills grants it to every class by code; no class record lists it",
    reader: { file: "game/core/services/data_service.gd", symbol: "get_general_skills" },
    round: 5,
  },
  {
    record: "models/markers/marker_ancient_door.tres",
    reason: "code-only: entities/ancient_door.gd mounts it through its exported model_id; no data record names it",
    reader: { file: "game/entities/ancient_door.gd", symbol: "_build_visuals" },
    round: 5,
  },
  {
    record: "models/markers/marker_concord_stone.tres",
    reason: "code-only: entities/concord_stone.gd mounts it through its exported model_id; no data record names it",
    reader: { file: "game/entities/concord_stone.gd", symbol: "_build_visuals" },
    round: 5,
  },
  {
    record: "models/markers/marker_moon_gate.tres",
    reason: "code-only: entities/moon_gate.gd mounts it through its exported model_id; no data record names it",
    reader: { file: "game/entities/moon_gate.gd", symbol: "_build_visuals" },
    round: 5,
  },
  {
    record: "models/players/player_akkan_female.tres",
    reason: "code-only: BodyProfile.model_id_for selects the female presentation; no data record names it",
    reader: { file: "game/core/entities/player_body_model.gd", symbol: "record_for_body" },
    round: 5,
  },
  {
    record: "models/players/player_human_female.tres",
    reason: "code-only: BodyProfile.model_id_for selects the female presentation; no data record names it",
    reader: { file: "game/core/entities/player_body_model.gd", symbol: "record_for_body" },
    round: 5,
  },
  {
    record: "models/players/player_synthetic_female.tres",
    reason: "code-only: BodyProfile.model_id_for selects the female presentation; no data record names it",
    reader: { file: "game/core/entities/player_body_model.gd", symbol: "record_for_body" },
    round: 5,
  },
  {
    record: "models/props/waystone.tres",
    reason: "code-only: entities/waystone.gd mounts it through its exported model_id; no data record names it",
    reader: { file: "game/entities/waystone.gd", symbol: "_build_visuals" },
    round: 5,
  },
  {
    record: "models/gliders/glider_drift_kite.tres",
    reason: "code-only: GliderVisual.model_for resolves the ModelData record named by a glider MountData model_path; no data record points at the model row",
    reader: { file: "game/entities/glider_visual.gd", symbol: "model_for" },
    round: 16,
  },
  {
    record: "models/gliders/glider_gullwing_shade.tres",
    reason: "code-only: GliderVisual.model_for resolves the ModelData record named by a glider MountData model_path; no data record points at the model row",
    reader: { file: "game/entities/glider_visual.gd", symbol: "model_for" },
    round: 16,
  },
  {
    record: "models/gliders/glider_reclaimer_ribs.tres",
    reason: "code-only: GliderVisual.model_for resolves the ModelData record named by a glider MountData model_path; no data record points at the model row",
    reader: { file: "game/entities/glider_visual.gd", symbol: "model_for" },
    round: 16,
  },
  {
    record: "models/gliders/glider_sewn_swallow.tres",
    reason: "code-only: GliderVisual.model_for resolves the ModelData record named by a glider MountData model_path; no data record points at the model row",
    reader: { file: "game/entities/glider_visual.gd", symbol: "model_for" },
    round: 16,
  },
  {
    record: "models/gliders/glider_storm_spine.tres",
    reason: "code-only: GliderVisual.model_for resolves the ModelData record named by a glider MountData model_path; no data record points at the model row",
    reader: { file: "game/entities/glider_visual.gd", symbol: "model_for" },
    round: 16,
  },
  {
    record: "models/gliders/glider_weaver_kite.tres",
    reason: "code-only: GliderVisual.model_for resolves the ModelData record named by a glider MountData model_path; no data record points at the model row",
    reader: { file: "game/entities/glider_visual.gd", symbol: "model_for" },
    round: 16,
  },
  {
    record: "achievements/achievement_first_chat.tres",
    reason: "code-owned: AchievementListeners._on_chat_message tracks target_type 'chat' (achievement_listeners.gd:214); no data record points at it",
    reader: { file: "game/core/services/achievement_listeners.gd", symbol: "_on_chat_message" },
    round: 6,
  },
  {
    record: "achievements/achievement_high_alts_100.tres",
    reason: "code-owned: thermal_service.gd tracks target_type 'glide_altitude' (line 216); no data record points at it",
    reader: { file: "game/core/services/thermal_service.gd", symbol: "push_glide_achievements" },
    round: 6,
  },
  {
    record: "achievements/achievement_elite_hunter_10.tres",
    reason: "code-owned: AchievementListeners._on_kill_rewarded tracks target_type 'elite' (achievement_listeners.gd:131); no data record points at it",
    reader: { file: "game/core/services/achievement_listeners.gd", symbol: "_on_kill_rewarded" },
    round: 6,
  },
  {
    record: "achievements/achievement_first_pvp_kill.tres",
    reason: "code-owned: AchievementListeners._on_entity_killed tracks target_type 'player_kill' (achievement_listeners.gd:145); no data record points at it",
    reader: { file: "game/core/services/achievement_listeners.gd", symbol: "_on_entity_killed" },
    round: 6,
  },
  {
    record: "achievements/achievement_royale_streak_5.tres",
    reason: "code-owned: BoutHostService tracks target_type 'royale_kill' (bout_host_service.gd:387); no data record points at it",
    reader: { file: "game/core/services/bout_host_service.gd", symbol: "_pay_royale" },
    round: 6,
  },
  {
    record: "achievements/achievement_royale_survivor_10.tres",
    reason: "code-owned: BoutHostService tracks target_type 'royale_survival' (bout_host_service.gd:385); no data record points at it",
    reader: { file: "game/core/services/bout_host_service.gd", symbol: "_pay_royale" },
    round: 6,
  },
  {
    record: "achievements/achievement_first_boss.tres",
    reason: "code-owned: AchievementListeners._on_kill_rewarded tracks target_type 'boss' (achievement_listeners.gd:129); no data record points at it",
    reader: { file: "game/core/services/achievement_listeners.gd", symbol: "_on_kill_rewarded" },
    round: 6,
  },
  {
    record: "achievements/achievement_guild_member.tres",
    reason: "code-owned: AchievementListeners._on_guild_joined unlocks target_type 'guild' (achievement_listeners.gd:189); no data record points at it",
    reader: { file: "game/core/services/achievement_listeners.gd", symbol: "_on_guild_joined" },
    round: 6,
  },
  {
    record: "achievements/achievement_sky_trail_500.tres",
    reason: "code-owned: thermal_service.gd tracks target_type 'glide_distance' (line 214); no data record points at it",
    reader: { file: "game/core/services/thermal_service.gd", symbol: "push_glide_achievements" },
    round: 6,
  },
  {
    record: "achievements/achievement_trial_by_fire.tres",
    reason: "code-owned: BoutHostService tracks target_type 'bout_win' (bout_host_service.gd:717); no data record points at it",
    reader: { file: "game/core/services/bout_host_service.gd", symbol: "_credit_trial_win" },
    round: 6,
  },
  {
    record: "classes/class_gm_akkan.tres",
    reason: "code-owned: admin class chosen by the login contract (character_class gm_akkan) and gated by CharacterData.is_gm_class (role 0, core/schemas/character_data.gd:126); no data record lists it",
    reader: { file: "game/core/schemas/character_data.gd", symbol: "is_gm_class" },
    round: 6,
  },
  {
    record: "classes/class_gm_human.tres",
    reason: "code-owned: admin class chosen by the login contract (character_class gm_human) and gated by CharacterData.is_gm_class (role 0, core/schemas/character_data.gd:126); no data record lists it",
    reader: { file: "game/core/schemas/character_data.gd", symbol: "is_gm_class" },
    round: 6,
  },
  {
    record: "classes/class_gm_synthetic.tres",
    reason: "code-owned: admin class chosen by the login contract (character_class gm_synthetic) and gated by CharacterData.is_gm_class (role 0, core/schemas/character_data.gd:126); no data record lists it",
    reader: { file: "game/core/schemas/character_data.gd", symbol: "is_gm_class" },
    round: 6,
  },
  {
    record: "hitbox_profiles/hitbox_npc.tres",
    reason: "code-owned default: NPC bodies resolve profile_id 'hitbox_npc' in core/entities/npc_entity.gd:100; no data record names it",
    reader: { file: "game/core/entities/npc_entity.gd", symbol: "_apply_hitbox_profile" },
    round: 6,
  },
  {
    record: "hitbox_profiles/hitbox_player.tres",
    reason: "code-owned default: playable species resolve 'hitbox_player' through DataService.resolve_player_hitbox_profile (core/services/data_service.gd:1270); no data record names it",
    reader: { file: "game/core/services/data_service.gd", symbol: "resolve_player_hitbox_profile" },
    round: 6,
  },
  {
    record: "movement_profiles/movement_aquatic.tres",
    reason: "code-owned: DataService.get_mount_movement_profile derives MountKind.AQUATIC to movement_aquatic (core/services/data_service.gd:1323); no data record names it",
    reader: { file: "game/core/services/data_service.gd", symbol: "get_mount_movement_profile" },
    round: 6,
  },
  {
    record: "movement_profiles/movement_mechanical.tres",
    reason: "code-owned default: DataService.get_mount_movement_profile falls back to movement_mechanical (core/services/data_service.gd:1328); no data record names it",
    reader: { file: "game/core/services/data_service.gd", symbol: "get_mount_movement_profile" },
    round: 6,
  },
  {
    record: "movement_profiles/movement_standard.tres",
    reason: "code-owned default: enemy.gd:715, globe_player.gd:740, anticheat_service.gd:316 and ride_service.gd resolve movement_standard when no profile id is set; no data record names it",
    reader: { file: "game/entities/enemy.gd", symbol: "_movement_profile" },
    round: 6,
  },
  {
    record: "worlds/world_bench.tres",
    reason: "DEV_ONLY 100 m test bench: WorldService._bind_registry_seed calls WorldRegistry.load_worlds, which scans data/worlds at boot; GlobeWorld._world_data reads it when a test boots world id 'bench' (content_world points at main and no data record targets it)",
    reader: { file: "game/core/frame/srv/world_registry.gd", symbol: "load_worlds" },
    round: 6,
  },
  {
    record: "titles/title_guild_founder.tres",
    reason: "code-owned: GuildService.create_guild grants it to the leader through TitleService._do_unlock ('guild_founder', core/services/guild_service.gd); no data record points at it",
    reader: { file: "game/core/services/guild_service.gd", symbol: "create_guild" },
    round: 6,
  },
  {
    record: "titles/title_veteran.tres",
    reason: "code-owned: PlayerManager.level_up -> TitleService._grant_level_titles grants LEVEL-method titles at unlock_level 50 (core/services/title_service.gd); no data record points at it",
    reader: { file: "game/core/services/title_service.gd", symbol: "_grant_level_titles" },
    round: 6,
  },
  {
    record: "containers/container_configs.tres",
    reason: "code-owned: DataService.load_containers installs ContainerConfigData.current(); SlotService and InventoryComponent read it by ContainerType, no data record names it",
    reader: { file: "game/core/services/data_service.gd", symbol: "load_containers" },
    round: 8,
  },
  {
    record: "oceans/lava_underglow_lake.tres",
    reason: "code-owned: OceanService scans data/oceans and resolves volumes by id; no data record names it",
    reader: { file: "game/core/services/ocean_service.gd", symbol: "ensure_loaded" },
    round: 8,
  },
  {
    record: "oceans/ocean_deep_root_pool.tres",
    reason: "code-owned: OceanService scans data/oceans and resolves volumes by id; no data record names it",
    reader: { file: "game/core/services/ocean_service.gd", symbol: "ensure_loaded" },
    round: 8,
  },
  {
    record: "oceans/ocean_haven_shelf.tres",
    reason: "code-owned: OceanService scans data/oceans and resolves volumes by id; no data record names it",
    reader: { file: "game/core/services/ocean_service.gd", symbol: "ensure_loaded" },
    round: 8,
  },
  {
    record: "oceans/ocean_lunar_crater.tres",
    reason: "code-owned: OceanService scans data/oceans and resolves volumes by id; no data record names it",
    reader: { file: "game/core/services/ocean_service.gd", symbol: "ensure_loaded" },
    round: 8,
  },
  {
    record: "oceans/ocean_sundered_sea.tres",
    reason: "code-owned: OceanService scans data/oceans and resolves volumes by id; no data record names it",
    reader: { file: "game/core/services/ocean_service.gd", symbol: "ensure_loaded" },
    round: 8,
  },
  {
    record: "quality/q_high.tres",
    reason: "code-owned: DataService installs the selected QualityProfile by catalog key (q_high); no data record names it",
    reader: { file: "game/core/services/data_service.gd", symbol: "load_quality" },
    round: 8,
  },
  {
    record: "quality/q_low.tres",
    reason: "code-owned: DataService installs the selected QualityProfile by catalog key (q_low); no data record names it",
    reader: { file: "game/core/services/data_service.gd", symbol: "load_quality" },
    round: 8,
  },
  {
    record: "quality/q_medium.tres",
    reason: "code-owned: DataService installs the selected QualityProfile by catalog key (q_medium); no data record names it",
    reader: { file: "game/core/services/data_service.gd", symbol: "load_quality" },
    round: 8,
  },
  {
    record: "roads/road_cobblestone.tres",
    reason: "code-owned: DataService loads data/roads and RoadSurface.record_for_kind resolves by world_kind; no data record names it",
    reader: { file: "game/core/world/road_surface.gd", symbol: "record_for_kind" },
    round: 8,
  },
  {
    record: "roads/road_trail_dirt.tres",
    reason: "code-owned: DataService loads data/roads and RoadSurface.record_for_kind resolves by world_kind; no data record names it",
    reader: { file: "game/core/world/road_surface.gd", symbol: "record_for_kind" },
    round: 8,
  },
  {
    record: "signs/sign_the_awakening.tres",
    reason: "code-owned: SignService loads DataService.get_signs() from data/signs and selects by calendar window; no data record names it",
    reader: { file: "game/core/services/sign_service.gd", symbol: "sign_for_window" },
    round: 8,
  },
  {
    record: "signs/sign_the_sunken_choir.tres",
    reason: "code-owned: SignService loads DataService.get_signs() from data/signs and selects by calendar window; no data record names it",
    reader: { file: "game/core/services/sign_service.gd", symbol: "sign_for_window" },
    round: 8,
  },
  {
    record: "signs/sign_the_wandering_grove.tres",
    reason: "code-owned: SignService loads DataService.get_signs() from data/signs and selects by calendar window; no data record names it",
    reader: { file: "game/core/services/sign_service.gd", symbol: "sign_for_window" },
    round: 8,
  },
  {
    record: "targets/target_ankh.tres",
    reason: "code-owned: TargetingManager._load_schemas scans data/targets and selects schema by entity type/schema id; no data record names it",
    reader: { file: "game/core/schemas/ankh.gd", symbol: "_register_targetable" },
    round: 8,
  },
  {
    record: "targets/target_bout_stone.tres",
    reason: "code-owned: TargetingManager._load_schemas scans data/targets and selects schema by entity type/schema id; no data record names it",
    reader: { file: "game/scenes/worlds/arena_gateway.gd", symbol: "_register_targetable" },
    round: 8,
  },
  {
    record: "targets/target_enemy.tres",
    reason: "code-owned: TargetingManager._load_schemas scans data/targets and selects schema by entity type/schema id; no data record names it",
    reader: { file: "game/core/services/spawn_service.gd", symbol: "spawn_enemy" },
    round: 8,
  },
  {
    record: "targets/target_gateway.tres",
    reason: "code-owned: TargetingManager._load_schemas scans data/targets and selects schema by entity type/schema id; no data record names it",
    reader: { file: "game/scenes/worlds/globe_world.gd", symbol: "_build_globe_portal" },
    round: 8,
  },
  {
    record: "targets/target_loot.tres",
    reason: "code-owned: A11y loot targets use schema_id 'loot' and ActionMenu._published_action_ids reads the schema (entity_type 64, 5 m, loot action); no data record names it",
    reader: { file: "game/ui/components/action_menu.gd", symbol: "_published_action_ids" },
    round: 8,
  },
  {
    record: "targets/target_npc.tres",
    reason: "code-owned: TargetingManager._load_schemas scans data/targets and selects schema by entity type/schema id; no data record names it",
    reader: { file: "game/core/services/spawn_service.gd", symbol: "spawn_npc_entity" },
    round: 8,
  },
  {
    record: "targets/target_player.tres",
    reason: "code-owned: TargetingManager._load_schemas scans data/targets and selects schema by entity type/schema id; no data record names it",
    reader: { file: "game/scenes/worlds/globe_world.gd", symbol: "_register_player" },
    round: 8,
  },
  {
    record: "balance/a11y_exposure.tres",
    reason: "code-owned: DataService.get_a11y_exposure reads it; A11yService consumes the authored reach",
    reader: { file: "game/core/services/a11y_service.gd", symbol: "world_radius" },
    round: 8,
  },
  {
    record: "balance/academy_balance.tres",
    reason: "code-owned: DataService.load_balance installs it and SkillAcademyService reads get_academy_balance",
    reader: { file: "game/core/services/skill_academy_service.gd", symbol: "_balance_data" },
    round: 8,
  },
  {
    record: "balance/account_settings_defaults.tres",
    reason: "code-owned: DataService installs AccountSettingsData; PlayerConfig and TargetingManager read its defaults",
    reader: { file: "game/core/services/player_config.gd", symbol: "_account_defaults" },
    round: 8,
  },
  {
    record: "balance/agent_slots.tres",
    reason: "code-owned: DataService.get_agent_slot_balance reads it; AgentRoster consumes the slot ladder",
    reader: { file: "game/core/services/agent_roster.gd", symbol: "_balance_data" },
    round: 8,
  },
  {
    record: "balance/audio_mix.tres",
    reason: "code-owned: DataService installs AudioMixData; AudioService reads its crossfade and mix law",
    reader: { file: "game/core/autoload/audio_service.gd", symbol: "_apply_audio_mix" },
    round: 8,
  },
  {
    record: "balance/ui_theme.tres",
    reason: "code-owned: DataService.get_ui_theme reads it; UITheme and UI styles consume the token set",
    reader: { file: "game/core/ui/ui_theme.gd", symbol: "resolve_data" },
    round: 8,
  },
  {
    record: "balance/blessing_balance.tres",
    reason: "code-owned: DataService.get_blessing_balance reads it; SignService consumes the blessing multipliers",
    reader: { file: "game/core/services/sign_service.gd", symbol: "get_blessing_balance" },
    round: 8,
  },
  {
    record: "balance/bout_ratings.tres",
    reason: "code-owned: DataService.get_bout_ratings reads it; BoutHostService consumes the ranked ladder",
    reader: { file: "game/core/services/bout_host_service.gd", symbol: "_rating_data" },
    round: 8,
  },
  {
    record: "balance/bout_rewards.tres",
    reason: "code-owned: DataService.get_bout_rewards reads it; BoutHostService consumes the payout table",
    reader: { file: "game/core/services/bout_host_service.gd", symbol: "_rewards_data" },
    round: 8,
  },
  {
    record: "balance/capitol_quarters.tres",
    reason: "code-owned: DataService installs CapitolQuarterData; CapitolMonolith and get_capitol_quarters read it",
    reader: { file: "game/entities/capitol_monolith.gd", symbol: "quarter_rows" },
    round: 8,
  },
  {
    record: "balance/combat_balance.tres",
    reason: "code-owned: DataService.get_combat_balance reads it; CombatMath and TickService consume the tuning",
    reader: { file: "game/core/services/combat_math.gd", symbol: "_balance" },
    round: 8,
  },
  {
    record: "balance/cooldown_balance.tres",
    reason: "code-owned: DataService and CooldownService read the cooldown ladder via CooldownBalanceData",
    reader: { file: "game/core/services/cooldown_service.gd", symbol: "get_cooldown_duration" },
    round: 8,
  },
  {
    record: "balance/equipment_capacity.tres",
    reason: "code-owned: DataService.get_equipment_capacity reads it; InventoryComponent consumes the capacity table",
    reader: { file: "game/core/components/inventory_component.gd", symbol: "get_equipment_capacity" },
    round: 8,
  },
  {
    record: "balance/equipment_rules.tres",
    reason: "code-owned: DataService.get_equipment_rules reads it; InventoryComponent consumes the equip rules",
    reader: { file: "game/core/components/inventory_component.gd", symbol: "get_equipment_rules" },
    round: 8,
  },
  {
    record: "balance/forge_balance.tres",
    reason: "code-owned: BlacksmithService loads data/balance/forge_balance.tres directly for the forge gamble",
    reader: { file: "game/core/services/blacksmith_service.gd", symbol: "_balance" },
    round: 8,
  },
  {
    record: "balance/graphics_presets.tres",
    reason: "code-owned: GraphicsPresetsData.current reads it; GraphicsService and SettingsPanel consume the quality ladders",
    reader: { file: "game/core/services/graphics_service.gd", symbol: "presets_record" },
    round: 8,
  },
  {
    record: "balance/intent_bounds.tres",
    reason: "code-owned: DataService._install_intent_bounds installs it into NetAuthority; NetAuthority reads the bands",
    reader: { file: "game/core/services/data_service.gd", symbol: "_install_intent_bounds" },
    round: 8,
  },
  {
    record: "balance/kill_reward_balance.tres",
    reason: "code-owned: DataService installs KillRewardBalanceData; KillRewards reads the kill reward curve",
    reader: { file: "game/core/services/kill_rewards.gd", symbol: "_balance" },
    round: 8,
  },
  {
    record: "balance/market_balance.tres",
    reason: "code-owned: DataService.get_market_balance reads it; MarketService consumes the listing clock",
    reader: { file: "game/core/services/market_service.gd", symbol: "_market_balance" },
    round: 8,
  },
  {
    record: "balance/payment_skus.tres",
    reason: "code-owned: DataService.get_payment_sku_catalog reads it; PaymentProvider and PremiumShopService consume the SKU board",
    reader: { file: "game/core/economy/payment_provider.gd", symbol: "_sku_catalog" },
    round: 8,
  },
  {
    record: "balance/player_lock_config.tres",
    reason: "code-owned: DataService.get_player_lock_config reads it; PlayerLockService consumes the lock policy",
    reader: { file: "game/core/services/player_lock_service.gd", symbol: "_policy" },
    round: 8,
  },
  {
    record: "balance/repair_balance.tres",
    reason: "code-owned: DataService installs RepairBalanceData; BlacksmithService reads the pricing table",
    reader: { file: "game/core/services/blacksmith_service.gd", symbol: "_pricing" },
    round: 8,
  },
  {
    record: "balance/scope_bands.tres",
    reason: "code-owned: DataService.get_scope_bands reads it; ScopeBand and combat skills consume the reach ladder",
    reader: { file: "game/core/combat/scope_band.gd", symbol: "install" },
    round: 8,
  },
  {
    record: "balance/storm_balance.tres",
    reason: "code-owned: DataService installs StormBalanceData; get_storm_balance and InstanceContract read the storm ladder",
    reader: { file: "game/core/schemas/instance_contract.gd", symbol: "storm_phases" },
    round: 8,
  },
  {
    record: "balance/vault_balance.tres",
    reason: "code-owned: DataService and VaultService read VaultBalanceData.current for the vault table",
    reader: { file: "game/core/services/vault_service.gd", symbol: "_balance" },
    round: 8,
  },
  {
    record: "balance/vendor_balance.tres",
    reason: "code-owned: DataService and VendorService read VendorBalanceData.current for the price ladder",
    reader: { file: "game/core/services/vendor_service.gd", symbol: "_get_location_multiplier" },
    round: 8,
  },
  {
    record: "balance/water_features.tres",
    reason: "code-owned: DataService installs WaterFeatureData.current; WaterKit consumes the river look law",
    reader: { file: "game/scenes/worlds/globe_world.gd", symbol: "_build_rivers" },
    round: 8,
  },
  {
    record: "security/gates/gate_admin_command.tres",
    reason: "code-owned: GateService loads every GateRuleData by scope/action; PermissionManager asks admin/command",
    reader: { file: "game/core/admin/permission_manager.gd", symbol: "_check_generic_gate" },
    round: 8,
  },
  {
    record: "security/gates/gate_global_default.tres",
    reason: "code-owned: GateService.reload_from_data loads it as the */* fallback rule",
    reader: { file: "game/core/services/gate_service.gd", symbol: "get_rule" },
    round: 8,
  },
  {
    record: "security/gates/gate_qos_chat.tres",
    reason: "code-owned: GateService loads it by scope/action; QoS._rate_limit_impl asks qos/chat",
    reader: { file: "game/core/services/chat_service.gd", symbol: "send_message" },
    round: 8,
  },
  {
    record: "security/gates/gate_qos_combat.tres",
    reason: "code-owned: GateService loads it by scope/action; QoS._rate_limit_impl asks qos/combat",
    reader: { file: "game/core/components/combat_component.gd", symbol: "execute_skill" },
    round: 8,
  },
  {
    record: "security/gates/gate_qos_default.tres",
    reason: "code-owned: GateService.get_rule loads it as the qos/* fallback rule",
    reader: { file: "game/core/autoload/qos_service.gd", symbol: "_rate_limit_impl" },
    round: 8,
  },
  {
    record: "security/gates/gate_qos_gold_transfer.tres",
    reason: "code-owned: GateService loads it by scope/action; QoS._rate_limit_impl asks qos/gold_transfer",
    reader: { file: "game/core/services/inventory_service.gd", symbol: "transfer_gold" },
    round: 8,
  },
  {
    record: "security/gates/gate_qos_guild.tres",
    reason: "code-owned: GateService loads it by scope/action; QoS._rate_limit_impl asks qos/guild",
    reader: { file: "game/core/services/guild_service.gd", symbol: "create_guild" },
    round: 8,
  },
  {
    record: "security/gates/gate_qos_inventory_trade.tres",
    reason: "code-owned: GateService loads it by scope/action; QoS._rate_limit_impl asks qos/inventory_trade",
    reader: { file: "game/core/services/inventory_service.gd", symbol: "execute_trade" },
    round: 8,
  },
  {
    record: "security/gates/gate_qos_inventory_transfer.tres",
    reason: "code-owned: GateService loads it by scope/action; QoS._rate_limit_impl asks qos/inventory_transfer",
    reader: { file: "game/core/services/inventory_service.gd", symbol: "transfer_item" },
    round: 8,
  },
  {
    record: "security/gates/gate_qos_party.tres",
    reason: "code-owned: GateService loads it by scope/action; QoS._rate_limit_impl asks qos/party",
    reader: { file: "game/core/services/party_service.gd", symbol: "create_party" },
    round: 8,
  },
  {
    record: "security/gates/gate_security_equipment_transition.tres",
    reason: "code-owned: GateService loads it by scope/action; InventoryComponent asks security/equipment_transition",
    reader: { file: "game/core/components/inventory_component.gd", symbol: "_gate_equipment_transition" },
    round: 8,
  },
  {
    record: "security/gates/gate_security_failed_attempt.tres",
    reason: "code-owned: GateService loads it by scope/action; AppFirewall asks security/failed_attempt",
    reader: { file: "game/core/utils/app_firewall.gd", symbol: "record_failed_attempt" },
    round: 8,
  },
  {
    record: "security/gates/gate_security_item_creation.tres",
    reason: "code-owned: GateService loads it by scope/action; SecurityService asks security/item_creation",
    reader: { file: "game/core/services/security_service.gd", symbol: "check_item_duplication" },
    round: 8,
  },
  {
    record: "physics_layers/physics_layers_main.tres",
    reason: "code-owned: LayerProfile.get_profile reads physics_layers_main via DataService; layer_bit/group_mask and the admin layer census consume it",
    reader: { file: "game/core/schemas/layer_profile.gd", symbol: "get_profile" },
    round: 8,
  },
  {
    record: "roots/world/parameters/disabled_content_packs.tres",
    reason: "runtime-config leaf: ShardParameters.load_definitions loads it and ContentPacks.disabled_set reads it through get_param",
    reader: { file: "game/core/mesh/content_packs.gd", symbol: "disabled_set" },
    round: 9,
  },
  {
    record: "roots/world/parameters/level_cap_override.tres",
    reason: "runtime-config leaf: ShardParameters.load_definitions loads it and ShardManager/ShardTuning.apply reads it into LevelCurve",
    reader: { file: "game/core/progression/shard_tuning.gd", symbol: "apply" },
    round: 9,
  },
  {
    record: "roots/world/parameters/xp_ratio_override.tres",
    reason: "runtime-config leaf: ShardParameters.load_definitions loads it and ShardManager/ShardTuning.apply reads it into LevelCurve",
    reader: { file: "game/core/progression/shard_tuning.gd", symbol: "apply" },
    round: 9,
  },
  {
    record: "roots/world/instance_types/dungeon.tres",
    reason: "runtime-config leaf: OpenSeedRegistry._load_instance_types loads it into the TTL cache; OpenSeedRegistry.register defaults instance type to dungeon for LoginService",
    reader: { file: "game/core/services/open_seed_registry.gd", symbol: "register" },
    round: 9,
  },
];

// Path-valued references: the value is a resource path whose basename stem is
// a record id, not an id-shaped value, so tresridge's id/virtual edges cannot
// carry it (v1.2.0 refuses non-id-shaped values on every non-literal kind).
// They live in their own declaration list; the graph walker and the web Codex
// read both lists, and the pattern's <stem> maps through virtualFamilies.
const PATH_EDGES = [
  {
    family: 'furnishings',
    field: 'model_path',
    target: 'models',
    kind: 'virtual',
    pattern: 'res://data/models/props/<model>.glb',
    required: true,
  },
  {
    family: 'houses',
    field: 'model_path',
    target: 'models',
    kind: 'virtual',
    pattern: 'res://data/models/props/<model>.glb',
    required: true,
  },
  {
    family: 'houses',
    field: 'interior_model_path',
    target: 'models',
    kind: 'virtual',
    pattern: 'res://data/models/props/<model>.glb',
    required: true,
  },
  {
    // A mount's ridden body (art/models round 1). Required: the field existed
    // with ZERO readers and every record left it empty, so no mount rendered a
    // model at all. The pattern keeps the mount family's own model directory,
    // because a mount is not a prop.
    family: 'mounts',
    field: 'model_path',
    target: 'models',
    kind: 'virtual',
    pattern: 'res://data/models/mounts/<model>.glb',
    required: true,
  },
];

// A path edge pattern's <stem> maps to a declared family.
const VIRTUAL_FAMILIES = { model: 'models' };

// Deep nested-path references: tresridge v1.2.0 lint only accepts a top-level
// field or ONE dict level, so a path through two list-of-dict layers lives in
// its own declaration list (same pattern as PATH_EDGES). The graph walker and
// the web Codex read all three lists; the runtime and docs checks read the
// generated declaration. T158: a dialogue choice action can offer or turn in
// a quest through action_data.quest_id; every authored quest_id resolves.
const DEEP_EDGES = [
  {
    family: 'dialogues',
    field: 'nodes.choices.action_data.quest_id',
    target: 'quests',
    kind: 'nested',
    required: false,
  },
];

// The acknowledged breaks. A baseline names the code, the record, a non-empty
// reason, and an expiry - there is no `--ignore` (SPEC section 9).
const BASELINES = [];

const raw = execFileSync(process.execPath, [CLI, 'graph', DATA, '--json'], { encoding: 'utf8' });
const { declaration } = JSON.parse(raw);

for (const f of declaration.families) {
  if (FAMILY_ID_PREFIX[f.key]) f.idPrefix = FAMILY_ID_PREFIX[f.key];
  f.category = Object.prototype.hasOwnProperty.call(FAMILY_CATEGORY, f.key) ? FAMILY_CATEGORY[f.key] : f.key;
  f.codexCategory = CODEX_CATEGORY[f.key] || f.key;
}

// Apply the retargets.
for (const e of declaration.edges) {
  const key = `${e.family}.${e.field}`;
  if (RETARGET[key]) e.target = RETARGET[key];
}

// Apply the residue curation: promote to a real edge, or drop to literal.
for (const [key, rule] of Object.entries(CURATED)) {
  const i = key.indexOf('.');
  const family = key.slice(0, i);
  const field = key.slice(i + 1);
  const existing = declaration.edges.find((e) => e.family === family && e.field === field);
  if (rule.literal) {
    // The decision's prose stays in `CURATED` and is not written into the
    // declaration: tresridge refuses a key its matcher does not read (an ignored
    // key is a silent suppression), so a `note` in the output is a refusal on
    // the next minor rather than documentation.
    if (existing) {
      existing.kind = 'literal';
      delete existing.target;
      if (rule.required !== undefined) existing.required = rule.required;
    } else {
      const row = { family, field, kind: 'literal' };
      // A literal the rule stopped reporting still keeps its curated
      // optionality: `required: false` is the declaration, not a residue
      // accident of whether an inferred edge happened to exist this run.
      if (rule.required !== undefined) row.required = rule.required;
      declaration.edges.push(row);
    }
    continue;
  }
  if (existing) {
    existing.target = rule.target;
    existing.kind = rule.kind;
    if (rule.pattern) existing.pattern = rule.pattern;
    if (rule.required !== undefined) existing.required = rule.required;
  } else {
    const row = { family, field, target: rule.target, kind: rule.kind };
    if (rule.pattern) row.pattern = rule.pattern;
    row.required = rule.required !== false;
    declaration.edges.push(row);
  }
}

const seenLeafRecords = new Set();
for (const leaf of LEAVES) {
  if (!leaf.record || !leaf.reason || !leaf.reason.trim()) {
    throw new Error(`gen-relations: leaf entry needs record and reason: ${JSON.stringify(leaf)}`);
  }
  if (!leaf.reader || !leaf.reader.file || !leaf.reader.symbol) {
    throw new Error(`gen-relations: leaf ${leaf.record} needs reader.file and reader.symbol`);
  }
  if (!Number.isInteger(leaf.round) || leaf.round < 1) {
    throw new Error(`gen-relations: leaf ${leaf.record} needs an integer round`);
  }
  if (seenLeafRecords.has(leaf.record)) {
    throw new Error(`gen-relations: duplicate leaf record ${leaf.record}`);
  }
  seenLeafRecords.add(leaf.record);
}

// The graph declaration keeps only the record and reason (the shape the
// runtime, Codex and graph walker already read). The manifest carries the
// full reader/round record and is written beside it.
declaration.baselines = BASELINES;
declaration.leaves = LEAVES.slice()
  .sort((a, b) => a.record.localeCompare(b.record))
  .map(({ record, reason }) => ({ record, reason }));
declaration.virtualFamilies = VIRTUAL_FAMILIES;
declaration.pathEdges = PATH_EDGES.slice().sort((a, b) => `${a.family}.${a.field}`.localeCompare(`${b.family}.${b.field}`));
declaration.deepEdges = DEEP_EDGES.slice().sort((a, b) => `${a.family}.${a.field}`.localeCompare(`${b.family}.${b.field}`));
declaration.edges.sort((a, b) => `${a.family}.${a.field}`.localeCompare(`${b.family}.${b.field}`));

const json = JSON.stringify(declaration, null, 2) + '\n';

function gdTable(decl) {
  const sorted = decl.families.slice().sort((a, b) => a.key.localeCompare(b.key));
  const rows = sorted.map((f) => `\t{"key": ${JSON.stringify(f.key)}, "schema": ${JSON.stringify(f.schema || '')}, "id_prefix": ${JSON.stringify(f.idPrefix || '')}, "category": ${JSON.stringify(f.category || '')}},`);
  const categories = [...new Set(sorted.map((f) => f.category).filter(Boolean))].sort();
  const byCat = {};
  for (const key of categories) {
    byCat[key] = sorted.filter((f) => f.category === key).map((f) => f.key).sort();
  }
  const byCatRows = categories.map((key) => `\t${JSON.stringify(key)}: ${JSON.stringify(byCat[key])},`);
  return [
    '## Generated by scripts/gen-relations.mjs from game/data/relations.json.',
    '## DO NOT EDIT; run `npm run gen:relations` and commit both files.',
    '##',
    '## The engine reads this table so the loader and the declaration cannot',
    '## drift: DataService scans declared families (one row per family) and',
    '## derives its categories from this table, never a hand list in code.',
    '## The JSON stays the source of truth; this is build output',
    '## (labs/prd-tres.md, ruling 3).',
    'extends RefCounted',
    '',
    `const FAMILY_COUNT: int = ${decl.families.length}`,
    '',
    'const FAMILIES: Array = [',
    ...rows,
    ']',
    '',
    '## Every DataService category, derived from the non-empty family categories.',
    `const CATEGORIES: Array = ${JSON.stringify(categories)}`,
    '',
    '## category -> the declared families it scans.',
    'const CATEGORY_FAMILIES: Dictionary = {',
    ...byCatRows,
    '}',
    '',
  ].join('\n');
}

function leafManifest(leaves) {
  const rows = leaves
    .slice()
    .sort((a, b) => a.record.localeCompare(b.record))
    .map((leaf) => ({
      path: `game/data/${leaf.record}`,
      reader: { file: leaf.reader.file, symbol: leaf.reader.symbol },
      reason: leaf.reason,
      round: leaf.round,
    }));
  return JSON.stringify({ schemaVersion: 1, leaves: rows }, null, 2) + '\n';
}

if (process.argv.includes('--write')) {
  writeFileSync(OUT, json);
  writeFileSync(LEAF_MANIFEST, leafManifest(LEAVES));
  mkdirSync(dirname(GD_OUT), { recursive: true });
  writeFileSync(GD_OUT, gdTable(declaration));
  try {
    const doc = readFileSync(BASELINE_DOC, 'utf-8');
    writeFileSync(BASELINE_DOC, updateBaselineDoc(doc, declaration));
  } catch (err) {
    console.error(`gen-relations: could not update ${BASELINE_DOC}: ${err.message}`);
    process.exitCode = 1;
  }
  console.error(`wrote ${OUT}, ${LEAF_MANIFEST}, ${GD_OUT} and the sections 2 and 4 tables of the baseline doc: ${declaration.families.length} families, ${declaration.edges.length} edges + ${declaration.pathEdges.length} path edges + ${declaration.deepEdges.length} deep edges, ${declaration.leaves.length} declared leaves`);
} else {
  process.stdout.write(json);
}
