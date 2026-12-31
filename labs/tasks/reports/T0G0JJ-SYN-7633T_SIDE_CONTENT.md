# T0G0JJ-SYN-7633T -- DATA round 14: chests, mail rewards and biome events

Task key: `T0G0JJ-SYN-7633T`. Branch `freebuff/data-r14` off `cairn`.
PR into `cairn`: **#523**.

The hubs already carry people and chains. This round fills the small things a
player meets every session using only the existing `harvest_nodes`,
`loot_tables`, `mail_posts` and `events` families. No new data family was added.

## What shipped

### 7 authored caches (existing harvest-node family)

Seven rows in `game/data/balance/harvest_nodes.tres` with `kind = "cache"`,
a display name, a real loot table and regional gating:

| cache id | display name | gate | loot table |
|---|---|---|---|
| `cache_emberreach_warden` | Emberreach Ward-Cache | `requires_hazard = "heat"` | `loot_cache_emberreach` |
| `cache_pale_cairn_offering` | Pale Cairn Offering Cache | `requires_hazard = "cold"` | `loot_cache_pale_cairn` |
| `cache_highlands_ash_oath` | Ash Oath Stores | `requires_faction = "faction_akkan"`, `min_faction_rank = 1` | `loot_cache_highlands` |
| `cache_verdant_shrine` | Shrine Keeper's Cache | open | `loot_cache_verdant_shrine` |
| `cache_veldt_totem_trove` | Veldt Totem Trove | open | `loot_cache_veldt_totem` |
| `cache_drowned_causeway_reliquary` | Causeway Reliquary | open | `loot_cache_drowned_causeway` |
| `cache_frostpine_stela_pack` | Frostpine Trapper's Cache | open | `loot_cache_frostpine_stela` |

Each cache table holds four existing region-appropriate items (resources,
teas, salves, elixirs); no new item records were invented. `HarvestService`
validates kind/hazard/faction/rank at install and enforces the gates in
`harvest()`; refusals return `hazard_ward_required` / `faction_rank_required`
with toasts in `GlobePlayer`. `HarvestNodesView` draws caches with their own
mesh/material. Every table item is reachable through the existing reachability
ladder (harvest node -> loot table -> item).

### 3 mail-post deliveries (existing mail_posts family)

`MailPostData` gained `delivery_id`, `sender_name`, `subject`, `letter`,
`parcel`, `cash` and `requires_quest`. `MailService.deliver_post(post_id,
player_id)` writes one durable `mail:post_deliveries` once-only book and hands
over cash plus parcel items; `ReadableProp` delivers before opening the Mail
pane, so the same E door serves both.

| post | delivery id | gate | contents |
|---|---|---|---|
| `mail_post_haven` | `post_haven_starter` | none | 2x `potion_health_small`, 2x `res_timber`, 25 gold |
| `mail_post_meadowhaven` | `post_meadow_followup` | `quest_meadow_moonpetal` complete | 1x `tea_mooncap_steep`, 15 gold |
| `mail_post_emberreach_arch` | `post_emberreach_reward` | none | 1x `tea_pans_clear`, 2x `res_iron_grit`, 30 gold |

Re-opening a post does not re-deliver; a quest-gated post refuses until the
quest is COMPLETE/REWARDED.

### 6 ambient biome events (existing events family)

One always-open event scoped to a single biome zone via `affected_zones`, no
rewards, reusing the existing XP/gold/drop multipliers:

| event | zone | effect |
|---|---|---|
| `event_emberreach_emberdrift` | `zone_biome_badlands_arch` | drop 1.15x |
| `event_verdant_shrine_bloom` | `zone_biome_jungle_shrine` | xp 1.1x |
| `event_golden_veldt_harvest` | `zone_biome_savanna_totem` | gold 1.1x |
| `event_drowned_causeway_mist` | `zone_biome_swamp_causeway` | drop 1.15x |
| `event_frostpine_stela_quiet` | `zone_biome_taiga_stela` | xp 1.1x |
| `event_pale_cairn_thaw` | `zone_biome_tundra_cairn` | gold 1.1x |

`EventService._product` skips zone-scoped events for unscoped global queries;
`KillRewards` and `LootDrop` resolve the body's zone (explicit `zone_id` or
`ZoneManager.get_entity_zone_id`) so the multiplier applies only in its zone.

## Graph, docs and gates

- Declaration: `mail_posts.delivery_id` (literal), `mail_posts.parcel.item_id`
  (nested item families), `mail_posts.requires_quest` -> `quests`, and
  `events.affected_zones` -> `zones` refs. That is 154 declared edges (149 +
  4 path + 1 deep); declared references 141, literal fields 13.
- `tea_kelp_broth` is now linked by the Causeway Reliquary loot table, so it
  left the leaf manifest: 108 orphans / 108 leaves (was 109).
- Codex graph on merged `cairn` (with #519's content): 62 families, 1,718
  records, 7,148 edges, 108 orphans, 0 check-first, 0 dangling, 0 baselines.
  Family hash
  `a812aecedeea5ffb4ff675d724549544a9daf865a9094ea69f0e8431c2db5260`, orphan
  hash `8b2cb3aa78a2d4b6f7252d19506e2a4216658d32c53c131a00bfa0843d1e2287`,
  leaf hash `9f00202618c12cadea0d081da6e18cb6f3614dbccecefdfff1232c76b29bd576`.
- Updated: `game/data/relations.json`, `game/data/leaf_manifest.json`,
  `scripts/gen-relations.mjs`, `scripts/test_codex_graph.mjs`,
  `game/tests/test_data_graph_receipt.gd`, `labs/data-authoring-baseline.md`,
  `src/data/godot_data.json`.
- Node gates: `bun run test:codex-graph` 17/17 PASS, `bun run check:docs-graph`
  OK, `bun run check:data` OK (web mirror current, 108/108/108 leaves).
- Focused Godot gates: `test_data_naming_lint`, `test_data_graph_receipt`,
  `test_loot_floors`, `test_world_copy_receipt`, `test_dead_content_wiring`,
  `test_world_boards_and_lore`, `test_harvest_nodes`, `test_event_service`,
  `test_content_reachability`, `test_biome_hazard`, `test_kill_rewards`,
  `test_data_graph_walker` all PASS.
- Web build: `npm run build` PASS (`verify:codex` 19/19 after its leaf pin moved 109 -> 108).
- `scripts/tasks_gate.sh`: PASS.
- Interactive live client was skipped; receipts are headless tests only.
