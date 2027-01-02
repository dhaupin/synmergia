# T0G0PM-SYN-QFHZ0 -- DATA round 15: hazard cache seals require a focused ward

Task key: `T0G0PM-SYN-QFHZ0`. Branch `freebuff/data-r15` off `cairn`.
PR into `cairn`: **#530**.

## Why this row replaced the proposed Akkan/ward row

The round-15 request asked for Akkan rank 1 and heat/cold wards if players
could not earn them. Checked from data and code: both are already earnable.

- **Akkan rank 1 (`Cairn-Sworn`, 100):** Dagr the Highlands Quartermaster
  (`npc_highlands_quartermaster`, `akkan_quartermaster_talk.tres`) accepts
  `rep_highlands_iron_offering` (2x `res_iron_ore` per day, +15 Akkan / -7
  Human) and `rep_akkan_ancient_coin_deed` (1x `item_ancient_coin` once, +40
  Akkan / -20 Human) through `FactionManager.turn_in_reputation_source`. Four
  iron hand-ins plus the coin deed reach 100 (60 + 40); seven daily iron
  hand-ins also reach it. Iron ore drops from `node_emberreach_iron_seam` and
  is sold by vendors; `item_ancient_coin` drops from wolves, slimes, bandits
  and other loot tables. Rank 1 opens the quartermaster rank wares, the Gateward
  sworn quest chain (+10/+10/+20 Akkan) and the Ash Oath cache.
- **Heat and cold wards:** Haven Jeweler (`npc_jeweler_haven`,
  `jeweler_haven_intro.tres`, `vendor_haven_jewelry.tres`) sells
  `acc_tablet_ember` for 180 gold (level 6, +0.10 focused heat, 0.14 total)
  and `acc_tablet_rime` for 240 gold (level 7, +0.10 focused cold, 0.14
  total). The starter `acc_tablet_wayfarer` gives 0.05 general ward against
  every hazard.

The real gap was the hazard gate itself: `HarvestService` only required
`WorldHazard.ward_for(body, hazard) > 0.0`, so the free starter tablet's 0.05
general ward opened both the heat and cold caches. The seals did not mean
anything and the focused tablets were optional.

## What shipped

- `HarvestCatalogData` now accepts optional `min_hazard_ward` on a row, and
  validates it is in `(0, 0.9]` with a matching `requires_hazard`.
- `HarvestService.install_catalog()` accepts/refuses that field by name and
  `harvest()` requires `ward >= min_hazard_ward`. Default `0.0` keeps the old
  behavior for rows that do not author a threshold.
- `game/data/balance/harvest_nodes.tres`: `cache_emberreach_warden` (heat) and
  `cache_pale_cairn_offering` (cold) now author `min_hazard_ward = 0.10`.
  Focused Ember/Rime tablets clear it (0.14); the starter Wayfarer (0.05), a
  cross-domain tablet (0.04), and broken/unwarded bodies do not.
- `GlobePlayer` refusal toast now tells the player to carry a focused tablet
  attuned to the hazard (Ember for heat, Rime for cold).
- Tests: `test_harvest_nodes` covers real tablet values, general/cross-domain
  refusals, focused heat and cold opens, and install refusals for bad
  thresholds; `test_content_reachability` validates `min_hazard_ward` rows and
  adds a negative control for a threshold without a hazard seal.
- Web mirror regenerated: `src/data/godot_data.json`.

## Gates

- Focused Godot: `test_harvest_nodes`, `test_content_reachability`,
  `test_worn_trails` PASS (3/3).
- Node: `bun run check:data` OK (mirror current, 108/108/108 leaves),
  `bun run test:codex-graph` 17/17 PASS, `bun run check:docs-graph` OK.
- Web build: `npm run build` PASS.
- `scripts/tasks_gate.sh`: PASS.
- Interactive live client was skipped; receipts are headless tests only.
