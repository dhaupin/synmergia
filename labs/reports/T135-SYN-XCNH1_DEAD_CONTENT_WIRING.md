# T135-SYN-XCNH1 — Round 7 dead-content wiring and cuts

Task key: `T135-SYN-XCNH1`.

Every row from the round 6 dead-content list is either wired to a real gameplay
trigger or cut. Receipt: `game/tests/test_dead_content_wiring.gd` (47 checks,
0 failed) proves every wired row from its real trigger and proves every cut
record is absent and unreferenced. Existing focused tests cover the retuned
consumers and the sink namespace change.

| Row | Wired or cut | Trigger | Evidence |
|-----|--------------|---------|----------|
| `buff_aggro_horn` | Wired | `human_taunt` skill (`data/skills/tank/human_taunt.tres`) authors a buff entry; cast through `CombatSkill.from_schema` -> `execute` -> `apply_buff_entries` -> `StatusEffectFactory` on the caster. | `test_dead_content_wiring.gd` casts `human_taunt` and asserts `buff_aggro_horn` lands; `test_status_effect_tres.gd` 50/0. |
| `dot_burn_fire` | Wired | `human_sorcerer_fireball` (`data/skills/mage/human_sorcerer_fireball.tres`) authors a debuff entry; cast applies it to the target. | `test_dead_content_wiring.gd` casts the fireball skill and asserts the target carries `dot_burn_fire`. |
| `buff_firewall_protect` | Wired | `synthetic_system_shield` (`data/skills/tank/synthetic_system_shield.tres`) authors a buff entry; cast applies it to the caster. | `test_dead_content_wiring.gd` casts the shield skill and asserts the caster carries `buff_firewall_protect`. Data-graph Related panel links `status_effects:buff_firewall_protect` to `skills:synthetic_system_shield`. |
| `stealth_invisibility` | Wired | `synthetic_stealth_deep` (`data/skills/ranger/synthetic_stealth_deep.tres`) authors a buff entry; cast applies it to the caster. | `test_dead_content_wiring.gd` casts the deep-stealth skill and asserts `stealth_invisibility` lands. |
| `dot_poison_basic` | Wired | `akkan_stalker_venom_trap` (`data/skills/ranger/akkan_stalker_venom_trap.tres`) authors a debuff entry; cast applies it to the target. | `test_dead_content_wiring.gd` casts the venom-trap skill and asserts the target carries `dot_poison_basic`. |
| `buff_regeneration` | Wired | `general_regen` (`data/skills/general/general_regen.tres`) authors a buff entry; cast applies it to the caster. | `test_dead_content_wiring.gd` casts `general_regen` and asserts `buff_regeneration` lands. |
| `debuff_time_warp` | Wired | `human_time_warp` (`data/skills/bender/human_time_warp.tres`) authors a debuff entry; cast applies it to the target. | `test_dead_content_wiring.gd` casts the time-warp skill and asserts the target carries `debuff_time_warp`. |
| `debuff_void_curse` | Wired | `monster_void_bolt` (`data/skills/monster/monster_void_bolt.tres`) authors a debuff entry; cast applies it to the target. | `test_dead_content_wiring.gd` casts the monster skill and asserts the target carries `debuff_void_curse`. |
| `currency_conduit_shard` | Wired | `data/loot_tables/loot_elite_ore.tres` names `currency_conduit_shard` with shard drops; `LootTable.roll_drop` -> `GroundLootService.try_pickup` -> `InventoryComponent.add_currency`; spent at `SkillAcademyService.purchase_mythic_book_with_shards` (`mythic_book_shard_price = 5` in `data/balance/academy_balance.tres`) via the Books-tab `BuyMythicButton`. `EnemyData.roll_loot` now carries non-gold currencies in `currencies`. | `test_dead_content_wiring.gd` rolls the elite table, picks the drop up into a real inventory, buys `book_human_charge_mythic`, and checks the exact debit and bag item; `test_ground_loot` 49/0, `test_loot_tables_live` 33/0, `test_loot_floors` 19/0, `test_skill_academy_live` 32/0, `test_skill_academy_panel` 79/0, `test_content_ref_integrity` 17/0. |
| `haven_siege` | Wired | `data/weather_events/weather_kp_gate.tres` sets `stir_horde_config = "haven_siege"`; `WeatherEventService.force_fire("kp_gate")` -> `_stir_pack` -> `HordeEventService.start_horde_from_config` (wave cap 2, no boss). | `test_dead_content_wiring.gd` forces `kp_gate` and asserts a live wave-capped, boss-less horde; `test_weather_events` 39/0, `test_horde_configs` 72/0. |
| `movement_npc_ambient` | Cut | No real unit selects it: `NPCEntity` is stationary and guards use `GuardData.move_speed`; the profile only existed for a test probe. | Record deleted; `test_dead_content_wiring.gd` asserts the file is absent, not loaded, and unreferenced in `game/data`; `test_movement_profiles.gd` now uses `movement_quadruped` for the override probe. |
| `movement_lunar` | Cut | No moon zone, enemy or mount uses it; `DataService.get_mount_movement_profile` deliberately derives `MountKind.SPACE` to `movement_leviathan`. | Record deleted; `test_dead_content_wiring.gd` asserts absence, not loaded, and no data references; graph leaf removed. |
| `title_guild_founder` | Wired | `GuildService.create_guild` grants `guild_founder` to the leader through `TitleService._do_unlock` after the real guild is committed. | `test_dead_content_wiring.gd` creates a guild and asserts the founder owns `guild_founder`; `test_guild_roster` 38/0. Leaf reason is now code-owned. |
| `title_veteran` | Wired | `TitleData.UnlockMethod.LEVEL = 8`, `unlock_level = 50` on `data/titles/title_veteran.tres`; `PlayerManager.level_up` -> `TitleService._grant_level_titles` grants it at level 50. | `test_dead_content_wiring.gd` drives `PlayerManager.add_experience` past level 50 for the bound local player and asserts `veteran` unlocks; `test_title_grant_parity` 7/0. Leaf reason is now code-owned. |
| `title_veteran_account` | Cut | No account-wide title scope exists: `TitleService` state is per character, `is_account_title` has no reader, and there is no playtime/account-age tracker. | Record deleted; `test_dead_content_wiring.gd` asserts the file is absent, not loaded, and unreferenced in `game/data`; `test_data_naming_lint` 68/0, `test_titles_panel` 62/0. |
| `title_*` sink id mismatch | Fixed (namespace unified) | `data/balance/sigil_sink_catalog.tres` title rows now use bare TitleData ids `pillarsworn` / `deepseabaron`; `SigilSinkService._title_data_id` removed and `sink_id` is used directly for ownership, buy validation and grant. File convention stays `data/titles/title_<bare id>.tres`. | `test_dead_content_wiring.gd` asserts both title rows are bare and resolve through `TitleService.get_title`; `test_sigil_sink_catalog` passes through the real buy/refund/equip path, `test_sigil_sinks` 35/0 checks the new canonical rows; both titles are now linked in the graph (check-first 2 -> 0). |

## Graph and mirror

After rebasing over `cairn` at `31007a8b` (T132/T134 included) and regenerating
`game/data/relations.json` with tresridge 1.2.0:

- records 1452 -> 1449 (three cut records removed)
- walked Codex edges 3555 -> 3565 (+8 `skills.effects.effect_id` status links,
  +1 `loot_tables.currency_id` shard link, +1 `weather_events.stir_horde_config`
  siege link)
- orphans 146 -> 130, check-first 2 -> 0, declared leaves 55 -> 41
- dangling 13 -> 11 (two `title_*` sink ids no longer dangling; the two respawn
  catalog rows and six skill-book loot rows and three title `unlock_source`
  route labels remain baselined)
- tresridge lint: 59 families, 1449 records, 3548 edges, 0 violations/0 warnings
- `graph --against`: 0 added, 0 removed, 0 changed, 1 not inferable
- `npm run sync:data` + `check:data`: mirror current
- `test:codex-graph` 14/0; `verify:codex` 18/0

## Gates

- import: exit 0, 0 errors
- smoke: 25/0
- focused batch: 20/20 tests passed (`test_dead_content_wiring`,
  `test_status_effect_tres`, `test_movement_profiles`, `test_ground_loot`,
  `test_loot_floors`, `test_loot_tables_live`, `test_skill_academy_live`,
  `test_skill_academy_panel`, `test_sigil_sink_catalog`, `test_sigil_sinks`,
  `test_guild_roster`, `test_titles_panel`, `test_title_grant_parity`,
  `test_weather_events`, `test_horde_configs`, `test_content_ref_integrity`,
  `test_data_naming_lint`, `test_data_family_parity`,
  `test_data_graph_walker`, `test_data_graph_receipt`)
- `--lint-sets`: OK
- `check_docs_links.py`: OK
- `task_ids.py check`: OK
- `npm run sync:data` + `check:data`: OK
- `test:codex-graph`: 14/0
- `verify:codex`: 18/0
- tresridge lint + graph check: clean as above

## What round 8 should be

Round 7 closes every row from the round 6 dead-content list, so round 8 should
pick up the remaining graph and content-quality work rather than another dead
list: resolve the two baselined respawn catalog rows (`respawn_soulbind_ticket`
and `respawn_soulbind_eight` are sink ids, not records), decide whether the
six skill-book loot strings and the three title `unlock_source` route labels
should become declared edges or stay baselined, and audit the remaining 130
orphans for the next tier of authored-but-unused content (using the same
wire-or-cut rule with real triggers and cut receipts).
