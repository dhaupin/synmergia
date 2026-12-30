# T157-SYN-757ME — Round 11: leaf reader reachability guard

Task key: `T157-SYN-757ME`. Branch cut from `cairn` head `b7c3e9e0`
(PR #469, world lane round 22; carries terrain round 20 #465 and world
round 21 #468).

Round 10 checked that every declared leaf's reader *file* and *symbol* existed.
Round 11 raises the bar: the reader must be reachable from runtime boot, and
the named symbol must have a callsite in boot-reachable code. The guard is part
of `npm run check:data`. Five leaves were caught by the stricter rule: four
were wired onto explicit runtime callsites and one test-only reader was
re-declared onto the runtime scanner that actually loads its record. The
world-round-22 quest records were audited and one real graph gap
(`quests.faction_reward`) was closed.

## 1. Reachability method

The analysis lives in `scripts/leaf_reachability.mjs` and is called by
`scripts/check_leaf_manifest.mjs` on every `npm run check:data` run.

What is built:

1. **Roots.** All 114 autoload scripts parsed from `game/project.godot`, plus
   the main scene `res://ui/menus/main_menu.tscn`.
2. **Nodes.** Every `.gd` script and `.tscn` scene under `game/` (tests are
   present in the map but are not roots).
3. **Edges.**
   - Every literal `res://...` path in a script that names a known script or
     scene (`preload`, `load`, resource strings).
   - Every `class_name` identifier mentioned in stripped script code.
   - Every autoload identifier mentioned in stripped script code.
   - Every `ext_resource` path in a reachable `.tscn` (scripts, sub-scenes and
     linked resources).
4. **Reachable set.** Breadth-first from the roots. Current run: 515 reachable
   scripts and 11 reachable scenes.
5. **Reader proof.** For each `game/data/leaf_manifest.json` entry:
   - `reader.file` must be in the reachable set;
   - `reader.symbol` must be defined in that file (`func`, `var`, `const` or
     `signal`);
   - at least one boot-reachable script must contain a callsite: an identifier
     occurrence of `symbol` other than the definition itself (same-file calls
     and signal callbacks count), or an explicit dynamic call
     `call("symbol")` / `call_deferred("symbol")` / `callv("symbol")`.

Result on the current tree: **104/104 manifest leaves pass**, across 78
distinct reader files.

### What this method cannot see (limits)

- It is a static file-and-symbol graph, not a runtime trace or a full function
  call graph. A symbol referenced only from a dead helper inside a reachable
  file would pass. Every manifest symbol is called from code referenced by its
  own file or another reachable file, but the check cannot prove the branch
  runs for a specific player state.
- Dynamic dispatch is recognised only when the symbol appears as an exact
  string literal in `call`, `call_deferred` or `callv`. Names assembled by
  concatenation (`call("load_" + cat)`) are not evidence; those were made
  explicit for the caught loaders. Other reflection patterns (`Callable`,
  `get_method_list`, signals connected by name, scene method calls via
  `get_node`) are not resolved.
- Scripts and scenes are followed only when referenced as literal `res://`
  paths, `class_name` or autoload names. A script loaded from a path built at
  runtime, or a scene referenced only inside a `.tres` resource path, is
  invisible to this graph.
- Tests and probes are intentionally not boot roots. A manifest leaf whose
  only consumer is a test or probe therefore fails the "not reachable" rule.
  If a runtime script ever loads a test helper directly, that helper becomes
  reachable because it is then a real runtime dependency.
- The symbol proof does not prove the record's *fields* are read at the
  callsite. The call may query the catalog and select a different record; the
  guard proves the reader is reachable and the symbol is exercised.
- It does not execute Godot and does not replace the runtime/receipt tests; it
  reads the live tree, so it catches drift before `sync:data`.

## 2. What the new rule caught (5 records)

| Record | Old reader / why it failed | Verdict and action |
|---|---|---|
| `containers/container_configs.tres` | `data_service.gd#load_containers`: the symbol existed, but the only caller was `call("load_" + cat)` in `DataService._load_category` — a concatenated dynamic name, not a static callsite. | **Keep; wired explicit callsite.** Added an explicit `"containers": load_containers()` match branch in `game/core/services/data_service.gd`. |
| `quality/q_high.tres` | `data_service.gd#load_quality`: same concatenated dynamic call, no static callsite. | **Keep; wired explicit callsite.** Added an explicit `"quality": load_quality()` match branch in `_load_category`. |
| `quality/q_low.tres` | Same as `q_high`. | **Keep; wired explicit callsite.** Same code change. |
| `quality/q_medium.tres` | Same as `q_high`. | **Keep; wired explicit callsite.** Same code change. |
| `worlds/world_bench.tres` | Reader was `game/tests/support/globe_boot.gd#boot`, a test helper. No autoload, scene or runtime script reaches tests, so the reader failed boot reachability. | **Re-declared.** Runtime reader is now `game/core/frame/srv/world_registry.gd#load_worlds`, called by `WorldService._bind_registry_seed` from the `WorldService` autoload; the boot scan loads every `data/worlds` record. Reason names that path and keeps the DEV_ONLY test-fixture role. Named follow-up: move the bench fixture out of runtime data into test fixtures if it stays test-only. |

The other **99 leaves passed unchanged**: their reader file is reachable from
an autoload or the main scene, and their symbol has a boot-reachable callsite.

## 3. Per-record verdict table (104 leaves)

`Boot path` is the shortest boot-graph chain to the reader file (shortened for
display; `-` means the reader file is itself an autoload root).
`Callsite` lists boot-reachable files that reference the reader symbol
(`dynamic call` means an explicit literal `call("symbol")`).

| Record | Reader | Boot path | Callsite evidence | Verdict | Reason |
|---|---|---|---|---|---|
| achievements/achievement_elite_hunter_10.tres | core/services/achievement_listeners.gd#_on_kill_rewarded | achievement_listeners.gd | core/services/player_progress.gd; core/services/horde_event_service.gd; core/services/achievement_listeners.gd +1 more | keep | code-owned: AchievementListeners._on_kill_rewarded tracks target_type 'elite' (achievement_listeners.gd:131); no data record points at it |
| achievements/achievement_first_boss.tres | core/services/achievement_listeners.gd#_on_kill_rewarded | achievement_listeners.gd | core/services/player_progress.gd; core/services/horde_event_service.gd; core/services/achievement_listeners.gd +1 more | keep | code-owned: AchievementListeners._on_kill_rewarded tracks target_type 'boss' (achievement_listeners.gd:129); no data record points at it |
| achievements/achievement_first_chat.tres | core/services/achievement_listeners.gd#_on_chat_message | achievement_listeners.gd | core/services/achievement_listeners.gd; ui/components/chat_ui.gd | keep | code-owned: AchievementListeners._on_chat_message tracks target_type 'chat' (achievement_listeners.gd:214); no data record points at it |
| achievements/achievement_first_pvp_kill.tres | core/services/achievement_listeners.gd#_on_entity_killed | achievement_listeners.gd | core/services/death_features.gd; core/services/achievement_listeners.gd | keep | code-owned: AchievementListeners._on_entity_killed tracks target_type 'player_kill' (achievement_listeners.gd:145); no data record points at it |
| achievements/achievement_guild_member.tres | core/services/achievement_listeners.gd#_on_guild_joined | achievement_listeners.gd | core/services/achievement_listeners.gd | keep | code-owned: AchievementListeners._on_guild_joined unlocks target_type 'guild' (achievement_listeners.gd:189); no data record points at it |
| achievements/achievement_high_alts_100.tres | core/services/thermal_service.gd#push_glide_achievements | thermal_service.gd | entities/globe_player.gd | keep | code-owned: thermal_service.gd tracks target_type 'glide_altitude' (line 216); no data record points at it |
| achievements/achievement_royale_streak_5.tres | core/services/bout_host_service.gd#_pay_royale | bout_host_service.gd | core/services/bout_host_service.gd | keep | code-owned: BoutHostService tracks target_type 'royale_kill' (bout_host_service.gd:387); no data record points at it |
| achievements/achievement_royale_survivor_10.tres | core/services/bout_host_service.gd#_pay_royale | bout_host_service.gd | core/services/bout_host_service.gd | keep | code-owned: BoutHostService tracks target_type 'royale_survival' (bout_host_service.gd:385); no data record points at it |
| achievements/achievement_sky_trail_500.tres | core/services/thermal_service.gd#push_glide_achievements | thermal_service.gd | entities/globe_player.gd | keep | code-owned: thermal_service.gd tracks target_type 'glide_distance' (line 214); no data record points at it |
| achievements/achievement_trial_by_fire.tres | core/services/bout_host_service.gd#_credit_trial_win | bout_host_service.gd | core/services/bout_host_service.gd | keep | code-owned: BoutHostService tracks target_type 'bout_win' (bout_host_service.gd:717); no data record points at it |
| balance/a11y_exposure.tres | core/services/a11y_service.gd#world_radius | a11y_service.gd | core/services/a11y_service.gd; core/services/zone_manager.gd; core/services/spawn_service.gd +7 more | keep | code-owned: DataService.get_a11y_exposure reads it; A11yService consumes the authored reach |
| balance/academy_balance.tres | core/services/skill_academy_service.gd#_balance_data | skill_academy_service.gd | core/services/housing_service.gd; core/services/skill_academy_service.gd; core/services/agent_roster.gd | keep | code-owned: DataService.load_balance installs it and SkillAcademyService reads get_academy_balance |
| balance/account_settings_defaults.tres | core/services/player_config.gd#_account_defaults | player_config.gd | core/services/player_config.gd | keep | code-owned: DataService installs AccountSettingsData; PlayerConfig and TargetingManager read its defaults |
| balance/agent_slots.tres | core/services/agent_roster.gd#_balance_data | agent_roster.gd | core/services/housing_service.gd; core/services/skill_academy_service.gd; core/services/agent_roster.gd | keep | code-owned: DataService.get_agent_slot_balance reads it; AgentRoster consumes the slot ladder |
| balance/audio_mix.tres | core/autoload/audio_service.gd#_apply_audio_mix | audio_service.gd | core/autoload/audio_service.gd | keep | code-owned: DataService installs AudioMixData; AudioService reads its crossfade and mix law |
| balance/blessing_balance.tres | core/services/sign_service.gd#get_blessing_balance | sign_service.gd | core/services/data_service.gd; core/services/sign_service.gd | keep | code-owned: DataService.get_blessing_balance reads it; SignService consumes the blessing multipliers |
| balance/bout_ratings.tres | core/services/bout_host_service.gd#_rating_data | bout_host_service.gd | core/services/bout_host_service.gd | keep | code-owned: DataService.get_bout_ratings reads it; BoutHostService consumes the ranked ladder |
| balance/bout_rewards.tres | core/services/bout_host_service.gd#_rewards_data | bout_host_service.gd | core/services/bout_host_service.gd | keep | code-owned: DataService.get_bout_rewards reads it; BoutHostService consumes the payout table |
| balance/capitol_quarters.tres | entities/capitol_monolith.gd#quarter_rows | game_manager.gd -> scenes/worlds/globe_world.tscn -> scenes/worlds/globe_world.gd -> entities/capitol_monolith.gd | entities/capitol_monolith.gd | keep | code-owned: DataService installs CapitolQuarterData; CapitolMonolith and get_capitol_quarters read it |
| balance/combat_balance.tres | core/services/combat_math.gd#_balance | combat/combat_system.gd -> combat_math.gd | core/services/data_service.gd; core/services/blacksmith_service.gd; core/services/vault_service.gd +2 more | keep | code-owned: DataService.get_combat_balance reads it; CombatMath and TickService consume the tuning |
| balance/cooldown_balance.tres | core/services/cooldown_service.gd#get_cooldown_duration | cooldown_service.gd | core/services/cooldown_service.gd | keep | code-owned: DataService and CooldownService read the cooldown ladder via CooldownBalanceData |
| balance/equipment_capacity.tres | core/components/inventory_component.gd#get_equipment_capacity | trade_service.gd -> components/inventory_component.gd | core/services/data_service.gd; core/components/inventory_component.gd | keep | code-owned: DataService.get_equipment_capacity reads it; InventoryComponent consumes the capacity table |
| balance/equipment_rules.tres | core/components/inventory_component.gd#get_equipment_rules | trade_service.gd -> components/inventory_component.gd | core/services/data_service.gd; core/components/inventory_component.gd | keep | code-owned: DataService.get_equipment_rules reads it; InventoryComponent consumes the equip rules |
| balance/forge_balance.tres | core/services/blacksmith_service.gd#_balance | blacksmith_service.gd | core/services/data_service.gd; core/services/blacksmith_service.gd; core/services/vault_service.gd +2 more | keep | code-owned: BlacksmithService loads data/balance/forge_balance.tres directly for the forge gamble |
| balance/graphics_presets.tres | core/services/graphics_service.gd#presets_record | graphics_service.gd | core/services/graphics_service.gd | keep | code-owned: GraphicsPresetsData.current reads it; GraphicsService and SettingsPanel consume the quality ladders |
| balance/intent_bounds.tres | core/services/data_service.gd#_install_intent_bounds | data_service.gd | core/services/data_service.gd | keep | code-owned: DataService._install_intent_bounds installs it into NetAuthority; NetAuthority reads the bands |
| balance/kill_reward_balance.tres | core/services/kill_rewards.gd#_balance | acts_service.gd -> kill_rewards.gd | core/services/data_service.gd; core/services/blacksmith_service.gd; core/services/vault_service.gd +2 more | keep | code-owned: DataService installs KillRewardBalanceData; KillRewards reads the kill reward curve |
| balance/market_balance.tres | core/services/market_service.gd#_market_balance | market_service.gd | core/services/market_service.gd | keep | code-owned: DataService.get_market_balance reads it; MarketService consumes the listing clock |
| balance/payment_skus.tres | core/economy/payment_provider.gd#_sku_catalog | network_manager.gd -> economy/webhook_transport.gd -> premium_shop_service.gd -> economy/payment_provider_registry.gd -> economy/manual_payment_provider.gd -> economy/payment_provider.gd | core/economy/payment_provider.gd | keep | code-owned: DataService.get_payment_sku_catalog reads it; PaymentProvider and PremiumShopService consume the SKU board |
| balance/player_lock_config.tres | core/services/player_lock_service.gd#_policy | player_lock_service.gd | core/services/player_lock_service.gd | keep | code-owned: DataService.get_player_lock_config reads it; PlayerLockService consumes the lock policy |
| balance/repair_balance.tres | core/services/blacksmith_service.gd#_pricing | blacksmith_service.gd | core/services/blacksmith_service.gd | keep | code-owned: DataService installs RepairBalanceData; BlacksmithService reads the pricing table |
| balance/scope_bands.tres | core/combat/scope_band.gd#install | data_service.gd -> combat/scope_band.gd | core/services/a11y_service.gd; core/services/data_service.gd; core/ui/colorblind_filter.gd +21 more | keep | code-owned: DataService.get_scope_bands reads it; ScopeBand and combat skills consume the reach ladder |
| balance/storm_balance.tres | core/schemas/instance_contract.gd#storm_phases | instance_service.gd -> instance_contract.gd | core/schemas/instance_contract.gd | keep | code-owned: DataService installs StormBalanceData; get_storm_balance and InstanceContract read the storm ladder |
| balance/ui_theme.tres | core/ui/ui_theme.gd#resolve_data | a11y_service.gd -> components/ui_styles.gd -> ui_theme.gd | core/ui/ui_theme.gd | keep | code-owned: DataService.get_ui_theme reads it; UITheme and UI styles consume the token set |
| balance/vault_balance.tres | core/services/vault_service.gd#_balance | vault_service.gd | core/services/data_service.gd; core/services/blacksmith_service.gd; core/services/vault_service.gd +2 more | keep | code-owned: DataService and VaultService read VaultBalanceData.current for the vault table |
| balance/vendor_balance.tres | core/services/vendor_service.gd#_get_location_multiplier | dialog_service.gd -> components/shop_ui.gd -> vendor_service.gd | core/services/vendor_service.gd | keep | code-owned: DataService and VendorService read VendorBalanceData.current for the price ladder |
| balance/water_features.tres | scenes/worlds/globe_world.gd#_build_rivers | game_manager.gd -> scenes/worlds/globe_world.tscn -> scenes/worlds/globe_world.gd | scenes/worlds/globe_world.gd | keep | code-owned: DataService installs WaterFeatureData.current; WaterKit consumes the river look law |
| classes/class_gm_akkan.tres | core/schemas/character_data.gd#is_gm_class | game_manager.gd -> character_data.gd | core/admin/permission_manager.gd; core/services/chat_service.gd; core/services/party_service.gd +5 more | keep | code-owned: admin class chosen by the login contract (character_class gm_akkan) and gated by CharacterData.is_gm_class (role 0, core/schemas/character_data.gd:126); no data record lists it |
| classes/class_gm_human.tres | core/schemas/character_data.gd#is_gm_class | game_manager.gd -> character_data.gd | core/admin/permission_manager.gd; core/services/chat_service.gd; core/services/party_service.gd +5 more | keep | code-owned: admin class chosen by the login contract (character_class gm_human) and gated by CharacterData.is_gm_class (role 0, core/schemas/character_data.gd:126); no data record lists it |
| classes/class_gm_synthetic.tres | core/schemas/character_data.gd#is_gm_class | game_manager.gd -> character_data.gd | core/admin/permission_manager.gd; core/services/chat_service.gd; core/services/party_service.gd +5 more | keep | code-owned: admin class chosen by the login contract (character_class gm_synthetic) and gated by CharacterData.is_gm_class (role 0, core/schemas/character_data.gd:126); no data record lists it |
| consumables/elixir_gloamward.tres | core/services/vendor_service.gd#_get_items_by_categories | dialog_service.gd -> components/shop_ui.gd -> vendor_service.gd | core/services/vendor_service.gd | keep | sold by the Potions & Supplies vendor through category stock (sell_categories [3]); no per-item id field exists |
| consumables/elixir_silver_tongue.tres | core/services/vendor_service.gd#_get_items_by_categories | dialog_service.gd -> components/shop_ui.gd -> vendor_service.gd | core/services/vendor_service.gd | keep | sold by the Potions & Supplies vendor through category stock (sell_categories [3]); no per-item id field exists |
| consumables/elixir_swiftstep.tres | core/services/vendor_service.gd#_get_items_by_categories | dialog_service.gd -> components/shop_ui.gd -> vendor_service.gd | core/services/vendor_service.gd | keep | sold by the Potions & Supplies vendor through category stock (sell_categories [3]); no per-item id field exists |
| consumables/potion_health_large.tres | core/services/vendor_service.gd#_get_items_by_categories | dialog_service.gd -> components/shop_ui.gd -> vendor_service.gd | core/services/vendor_service.gd | keep | sold by the Potions & Supplies vendor through category stock (sell_categories [3]); no per-item id field exists |
| consumables/potion_mana_large.tres | core/services/vendor_service.gd#_get_items_by_categories | dialog_service.gd -> components/shop_ui.gd -> vendor_service.gd | core/services/vendor_service.gd | keep | sold by the Potions & Supplies vendor through category stock (sell_categories [3]); no per-item id field exists |
| consumables/tea_kelp_broth.tres | core/services/vendor_service.gd#_get_items_by_categories | dialog_service.gd -> components/shop_ui.gd -> vendor_service.gd | core/services/vendor_service.gd | keep | sold by the Potions & Supplies vendor through category stock (sell_categories [3]); no per-item id field exists |
| containers/container_configs.tres | core/services/data_service.gd#load_containers | data_service.gd | core/services/data_service.gd | keep; explicit callsite added | code-owned: DataService.load_containers installs ContainerConfigData.current(); SlotService and InventoryComponent read it by ContainerType, no data record names it |
| factions/faction_neutral.tres | ui/social/faction_ui.gd#_refresh_factions | dialog_service.gd -> components/menu_manager.gd -> social/faction_ui.gd | ui/social/faction_ui.gd | keep | referenced as a map key in other factions' relations and shown by FactionUI._refresh_factions via FactionManager.get_all_factions; no data record points at it |
| hitbox_profiles/hitbox_npc.tres | core/entities/npc_entity.gd#_apply_hitbox_profile | spawn_service.gd -> entities/npc_entity.gd | core/entities/npc_entity.gd; entities/enemy.gd; entities/player/player_base.gd +1 more | keep | code-owned default: NPC bodies resolve profile_id 'hitbox_npc' in core/entities/npc_entity.gd:100; no data record names it |
| hitbox_profiles/hitbox_player.tres | core/services/data_service.gd#resolve_player_hitbox_profile | data_service.gd | entities/player/player_base.gd | keep | code-owned default: playable species resolve 'hitbox_player' through DataService.resolve_player_hitbox_profile (core/services/data_service.gd:1270); no data record names it |
| models/markers/marker_ancient_door.tres | entities/ancient_door.gd#_build_visuals | game_manager.gd -> scenes/worlds/globe_world.tscn -> scenes/worlds/globe_world.gd -> entities/village_props.gd -> entities/ancient_door.gd | entities/blessed_mark.gd; entities/moon_gate.gd; entities/ancient_door.gd +4 more | keep | code-only: entities/ancient_door.gd mounts it through its exported model_id; no data record names it |
| models/markers/marker_concord_stone.tres | entities/concord_stone.gd#_build_visuals | game_manager.gd -> scenes/worlds/globe_world.tscn -> scenes/worlds/globe_world.gd -> entities/village_props.gd -> entities/concord_stone.gd | entities/blessed_mark.gd; entities/moon_gate.gd; entities/ancient_door.gd +4 more | keep | code-only: entities/concord_stone.gd mounts it through its exported model_id; no data record names it |
| models/markers/marker_moon_gate.tres | entities/moon_gate.gd#_build_visuals | game_manager.gd -> scenes/worlds/globe_world.tscn -> scenes/worlds/globe_world.gd -> entities/moon_gate.gd | entities/blessed_mark.gd; entities/moon_gate.gd; entities/ancient_door.gd +4 more | keep | code-only: entities/moon_gate.gd mounts it through its exported model_id; no data record names it |
| models/players/player_akkan_female.tres | core/entities/player_body_model.gd#record_for_body | targeting/targeting_manager.gd -> entities/player/player_base.gd -> entities/player_body_model.gd | core/entities/player_body_model.gd | keep | code-only: BodyProfile.model_id_for selects the female presentation; no data record names it |
| models/players/player_human_female.tres | core/entities/player_body_model.gd#record_for_body | targeting/targeting_manager.gd -> entities/player/player_base.gd -> entities/player_body_model.gd | core/entities/player_body_model.gd | keep | code-only: BodyProfile.model_id_for selects the female presentation; no data record names it |
| models/players/player_synthetic_female.tres | core/entities/player_body_model.gd#record_for_body | targeting/targeting_manager.gd -> entities/player/player_base.gd -> entities/player_body_model.gd | core/entities/player_body_model.gd | keep | code-only: BodyProfile.model_id_for selects the female presentation; no data record names it |
| models/props/waystone.tres | entities/waystone.gd#_build_visuals | game_manager.gd -> scenes/worlds/globe_world.tscn -> scenes/worlds/globe_world.gd -> entities/village_props.gd -> entities/waystone.gd | entities/blessed_mark.gd; entities/moon_gate.gd; entities/ancient_door.gd +4 more | keep | code-only: entities/waystone.gd mounts it through its exported model_id; no data record names it |
| movement_profiles/movement_aquatic.tres | core/services/data_service.gd#get_mount_movement_profile | data_service.gd | core/services/ride_service.gd; entities/globe_player.gd | keep | code-owned: DataService.get_mount_movement_profile derives MountKind.AQUATIC to movement_aquatic (core/services/data_service.gd:1323); no data record names it |
| movement_profiles/movement_mechanical.tres | core/services/data_service.gd#get_mount_movement_profile | data_service.gd | core/services/ride_service.gd; entities/globe_player.gd | keep | code-owned default: DataService.get_mount_movement_profile falls back to movement_mechanical (core/services/data_service.gd:1328); no data record names it |
| movement_profiles/movement_standard.tres | entities/enemy.gd#_movement_profile | spawn_service.gd -> entities/enemy.gd | entities/enemy.gd | keep | code-owned default: enemy.gd:715, globe_player.gd:740, anticheat_service.gd:316 and ride_service.gd resolve movement_standard when no profile id is set; no data record names it |
| oceans/lava_underglow_lake.tres | core/services/ocean_service.gd#ensure_loaded | ocean_service.gd | core/services/crafting_service.gd; core/services/ocean_service.gd; core/services/ferry_service.gd | keep | code-owned: OceanService scans data/oceans and resolves volumes by id; no data record names it |
| oceans/ocean_deep_root_pool.tres | core/services/ocean_service.gd#ensure_loaded | ocean_service.gd | core/services/crafting_service.gd; core/services/ocean_service.gd; core/services/ferry_service.gd | keep | code-owned: OceanService scans data/oceans and resolves volumes by id; no data record names it |
| oceans/ocean_haven_shelf.tres | core/services/ocean_service.gd#ensure_loaded | ocean_service.gd | core/services/crafting_service.gd; core/services/ocean_service.gd; core/services/ferry_service.gd | keep | code-owned: OceanService scans data/oceans and resolves volumes by id; no data record names it |
| oceans/ocean_lunar_crater.tres | core/services/ocean_service.gd#ensure_loaded | ocean_service.gd | core/services/crafting_service.gd; core/services/ocean_service.gd; core/services/ferry_service.gd | keep | code-owned: OceanService scans data/oceans and resolves volumes by id; no data record names it |
| oceans/ocean_sundered_sea.tres | core/services/ocean_service.gd#ensure_loaded | ocean_service.gd | core/services/crafting_service.gd; core/services/ocean_service.gd; core/services/ferry_service.gd | keep | code-owned: OceanService scans data/oceans and resolves volumes by id; no data record names it |
| physics_layers/physics_layers_main.tres | core/schemas/layer_profile.gd#get_profile | utils/admin_commands.gd -> layer_profile.gd | core/schemas/layer_profile.gd; core/schemas/body_profile.gd | keep | code-owned: LayerProfile.get_profile reads physics_layers_main via DataService; layer_bit/group_mask and the admin layer census consume it |
| quality/q_high.tres | core/services/data_service.gd#load_quality | data_service.gd | core/services/data_service.gd | keep; explicit callsite added | code-owned: DataService installs the selected QualityProfile by catalog key (q_high); no data record names it |
| quality/q_low.tres | core/services/data_service.gd#load_quality | data_service.gd | core/services/data_service.gd | keep; explicit callsite added | code-owned: DataService installs the selected QualityProfile by catalog key (q_low); no data record names it |
| quality/q_medium.tres | core/services/data_service.gd#load_quality | data_service.gd | core/services/data_service.gd | keep; explicit callsite added | code-owned: DataService installs the selected QualityProfile by catalog key (q_medium); no data record names it |
| roads/road_cobblestone.tres | core/world/road_surface.gd#record_for_kind | agent_body_service.gd -> entities/globe_player.gd -> world/road_surface.gd | entities/globe_player.gd; core/world/road_surface.gd | keep | code-owned: DataService loads data/roads and RoadSurface.record_for_kind resolves by world_kind; no data record names it |
| roads/road_trail_dirt.tres | core/world/road_surface.gd#record_for_kind | agent_body_service.gd -> entities/globe_player.gd -> world/road_surface.gd | entities/globe_player.gd; core/world/road_surface.gd | keep | code-owned: DataService loads data/roads and RoadSurface.record_for_kind resolves by world_kind; no data record names it |
| roots/world/instance_types/dungeon.tres | core/services/open_seed_registry.gd#register | open_seed_registry.gd | core/services/coordinator_service.gd; core/services/login_service.gd; core/services/agent_driver.gd +4 more | keep | runtime-config leaf: OpenSeedRegistry._load_instance_types loads it into the TTL cache; OpenSeedRegistry.register defaults instance type to dungeon for LoginService |
| roots/world/parameters/disabled_content_packs.tres | core/mesh/content_packs.gd#disabled_set | spawn_service.gd -> mesh/content_packs.gd | core/services/chat_service.gd; core/mesh/content_packs.gd | keep | runtime-config leaf: ShardParameters.load_definitions loads it and ContentPacks.disabled_set reads it through get_param |
| roots/world/parameters/level_cap_override.tres | core/progression/shard_tuning.gd#apply | shard_manager.gd -> progression/shard_tuning.gd | core/services/shard_manager.gd; core/entities/entity.gd; core/entities/status_effect.gd +10 more | keep | runtime-config leaf: ShardParameters.load_definitions loads it and ShardManager/ShardTuning.apply reads it into LevelCurve |
| roots/world/parameters/xp_ratio_override.tres | core/progression/shard_tuning.gd#apply | shard_manager.gd -> progression/shard_tuning.gd | core/services/shard_manager.gd; core/entities/entity.gd; core/entities/status_effect.gd +10 more | keep | runtime-config leaf: ShardParameters.load_definitions loads it and ShardManager/ShardTuning.apply reads it into LevelCurve |
| security/gates/gate_admin_command.tres | core/admin/permission_manager.gd#_check_generic_gate | admin/permission_manager.gd | core/admin/permission_manager.gd | keep | code-owned: GateService loads every GateRuleData by scope/action; PermissionManager asks admin/command |
| security/gates/gate_global_default.tres | core/services/gate_service.gd#get_rule | gate_service.gd | core/services/gate_service.gd; core/frame/srv/rules_engine.gd | keep | code-owned: GateService.reload_from_data loads it as the */* fallback rule |
| security/gates/gate_qos_chat.tres | core/services/chat_service.gd#send_message | chat_service.gd | core/autoload/network_manager.gd; core/services/chat_service.gd; core/services/agent_driver.gd +1 more | keep | code-owned: GateService loads it by scope/action; QoS._rate_limit_impl asks qos/chat |
| security/gates/gate_qos_combat.tres | core/components/combat_component.gd#execute_skill | type_registry.gd -> entities/entity.gd -> components/combat_component.gd | core/combat/combat_system.gd; core/ai/enemy_ai.gd; entities/player/player_base.gd +1 more | keep | code-owned: GateService loads it by scope/action; QoS._rate_limit_impl asks qos/combat |
| security/gates/gate_qos_default.tres | core/autoload/qos_service.gd#_rate_limit_impl | qos_service.gd | core/autoload/qos_service.gd (dynamic call); core/services/sigil_sink_service.gd (dynamic call) | keep | code-owned: GateService.get_rule loads it as the qos/* fallback rule |
| security/gates/gate_qos_gold_transfer.tres | core/services/inventory_service.gd#transfer_gold | inventory_service.gd | core/services/inventory_service.gd | keep | code-owned: GateService loads it by scope/action; QoS._rate_limit_impl asks qos/gold_transfer |
| security/gates/gate_qos_guild.tres | core/services/guild_service.gd#create_guild | guild_service.gd | ui/social/guild_ui.gd | keep | code-owned: GateService loads it by scope/action; QoS._rate_limit_impl asks qos/guild |
| security/gates/gate_qos_inventory_trade.tres | core/services/inventory_service.gd#execute_trade | inventory_service.gd | core/services/trade_service.gd | keep | code-owned: GateService loads it by scope/action; QoS._rate_limit_impl asks qos/inventory_trade |
| security/gates/gate_qos_inventory_transfer.tres | core/services/inventory_service.gd#transfer_item | inventory_service.gd | core/services/inventory_service.gd | keep | code-owned: GateService loads it by scope/action; QoS._rate_limit_impl asks qos/inventory_transfer |
| security/gates/gate_qos_party.tres | core/services/party_service.gd#create_party | party_service.gd | core/services/lobby_service.gd; core/services/agent_driver.gd; core/services/agent_roster.gd +1 more | keep | code-owned: GateService loads it by scope/action; QoS._rate_limit_impl asks qos/party |
| security/gates/gate_security_equipment_transition.tres | core/components/inventory_component.gd#_gate_equipment_transition | trade_service.gd -> components/inventory_component.gd | core/components/inventory_component.gd | keep | code-owned: GateService loads it by scope/action; InventoryComponent asks security/equipment_transition |
| security/gates/gate_security_failed_attempt.tres | core/utils/app_firewall.gd#record_failed_attempt | utils/app_firewall.gd | core/utils/app_firewall.gd | keep | code-owned: GateService loads it by scope/action; AppFirewall asks security/failed_attempt |
| security/gates/gate_security_item_creation.tres | core/services/security_service.gd#check_item_duplication | security_service.gd | core/components/inventory_component.gd | keep | code-owned: GateService loads it by scope/action; SecurityService asks security/item_creation |
| signs/sign_the_awakening.tres | core/services/sign_service.gd#sign_for_window | sign_service.gd | core/services/sign_service.gd; ui/components/sky_almanac_ui.gd | keep | code-owned: SignService loads DataService.get_signs() from data/signs and selects by calendar window; no data record names it |
| signs/sign_the_sunken_choir.tres | core/services/sign_service.gd#sign_for_window | sign_service.gd | core/services/sign_service.gd; ui/components/sky_almanac_ui.gd | keep | code-owned: SignService loads DataService.get_signs() from data/signs and selects by calendar window; no data record names it |
| signs/sign_the_wandering_grove.tres | core/services/sign_service.gd#sign_for_window | sign_service.gd | core/services/sign_service.gd; ui/components/sky_almanac_ui.gd | keep | code-owned: SignService loads DataService.get_signs() from data/signs and selects by calendar window; no data record names it |
| skills/general/general_purge.tres | core/services/data_service.gd#get_general_skills | data_service.gd | entities/player/player_base.gd | keep | class-agnostic shared verb: DataService.get_general_skills grants it to every class by code; no class record lists it |
| skills/general/general_recover.tres | core/services/data_service.gd#get_general_skills | data_service.gd | entities/player/player_base.gd | keep | class-agnostic shared verb: DataService.get_general_skills grants it to every class by code; no class record lists it |
| skills/general/general_shield.tres | core/services/data_service.gd#get_general_skills | data_service.gd | entities/player/player_base.gd | keep | class-agnostic shared verb: DataService.get_general_skills grants it to every class by code; no class record lists it |
| targets/target_ankh.tres | core/schemas/ankh.gd#_register_targetable | housing_service.gd -> ankh.gd | core/schemas/ankh.gd (dynamic call); scenes/worlds/arena_gateway.gd | keep | code-owned: TargetingManager._load_schemas scans data/targets and selects schema by entity type/schema id; no data record names it |
| targets/target_bout_stone.tres | scenes/worlds/arena_gateway.gd#_register_targetable | game_manager.gd -> scenes/worlds/globe_world.tscn -> scenes/worlds/globe_world.gd -> scenes/worlds/arena_gateway.gd | core/schemas/ankh.gd; scenes/worlds/arena_gateway.gd | keep | code-owned: TargetingManager._load_schemas scans data/targets and selects schema by entity type/schema id; no data record names it |
| targets/target_enemy.tres | core/services/spawn_service.gd#spawn_enemy | spawn_service.gd | core/services/spawn_service.gd | keep | code-owned: TargetingManager._load_schemas scans data/targets and selects schema by entity type/schema id; no data record names it |
| targets/target_gateway.tres | scenes/worlds/globe_world.gd#_build_globe_portal | game_manager.gd -> scenes/worlds/globe_world.tscn -> scenes/worlds/globe_world.gd | scenes/worlds/globe_world.gd | keep | code-owned: TargetingManager._load_schemas scans data/targets and selects schema by entity type/schema id; no data record names it |
| targets/target_loot.tres | ui/components/action_menu.gd#_published_action_ids | agent_body_service.gd -> entities/globe_player.gd -> components/action_menu.gd | ui/components/action_menu.gd | keep | code-owned: A11y loot targets use schema_id 'loot' and ActionMenu._published_action_ids reads the schema (entity_type 64, 5 m, loot action); no data record names it |
| targets/target_npc.tres | core/services/spawn_service.gd#spawn_npc_entity | spawn_service.gd | core/services/spawn_service.gd; scenes/worlds/globe_world.gd; core/admin/admin_catalog.gd | keep | code-owned: TargetingManager._load_schemas scans data/targets and selects schema by entity type/schema id; no data record names it |
| targets/target_player.tres | scenes/worlds/globe_world.gd#_register_player | game_manager.gd -> scenes/worlds/globe_world.tscn -> scenes/worlds/globe_world.gd | scenes/worlds/globe_world.gd | keep | code-owned: TargetingManager._load_schemas scans data/targets and selects schema by entity type/schema id; no data record names it |
| titles/title_guild_founder.tres | core/services/guild_service.gd#create_guild | guild_service.gd | ui/social/guild_ui.gd | keep | code-owned: GuildService.create_guild grants it to the leader through TitleService._do_unlock ('guild_founder', core/services/guild_service.gd); no data record points at it |
| titles/title_veteran.tres | core/services/title_service.gd#_grant_level_titles | title_service.gd | core/services/title_service.gd | keep | code-owned: PlayerManager.level_up -> TitleService._grant_level_titles grants LEVEL-method titles at unlock_level 50 (core/services/title_service.gd); no data record points at it |
| worlds/world_bench.tres | core/frame/srv/world_registry.gd#load_worlds | world_service.gd -> world_registry.gd | core/services/world_service.gd; core/services/scope_service.gd; core/frame/srv/cosmic_entropy.gd +3 more | re-declared (runtime scanner reader) | DEV_ONLY 100 m test bench: WorldService._bind_registry_seed calls WorldRegistry.load_worlds, which scans data/worlds at boot; GlobeWorld._world_data reads it when a test boots world id 'bench' (content_world points at main and no data record targets it) |

## 4. Break proofs

Each break was introduced alone on the clean tree, `node --import tsx
scripts/check_leaf_manifest.mjs` was run, and every file was restored
afterwards.

| # | Break | Guard result |
|---|---|---|
| A | Renamed `game/core/frame/srv/world_registry.gd` to `.bak` (reader file gone). | exit 1: `reader file no longer exists: game/core/frame/srv/world_registry.gd` |
| B | Renamed `load_worlds` to `load_worlds_probe` in the reader file (symbol gone). | exit 1: `reader symbol no longer exists: game/core/frame/srv/world_registry.gd#load_worlds` |
| C | Pointed the `world_bench` manifest reader at `game/tests/support/globe_boot.gd#boot` (file not reachable from boot). | exit 1: `reader file is not reachable from runtime boot: game/tests/support/globe_boot.gd` |
| D | Added a dead `_probe_never_called_symbol` to the reachable `world_registry.gd` and named it as reader (file reachable, symbol has no callsite). | exit 1: `reader symbol has no callsite in boot-reachable code: game/core/frame/srv/world_registry.gd#_probe_never_called_symbol` |
| E | Added `game/data/consumables/probe_round11_leaf.tres` (new undeclared leaf). | exit 1: `new leaf with no manifest entry: game/data/consumables/probe_round11_leaf.tres (check-first orphan)` |
| F | Set `use_skill_id = "monster_bite"` on `game/data/consumables/elixir_swiftstep.tres` (leaf gains a real graph edge). | exit 1: `entry whose record is no longer a leaf (it has a graph edge): game/data/consumables/elixir_swiftstep.tres` |

Exact broken output (one failure at a time, exit 1 each):

```
A: [leaf-manifest] FAIL 1 manifest/tree disagreement(s):
  - game/data/worlds/world_bench.tres: reader file no longer exists: game/core/frame/srv/world_registry.gd
B:   - game/data/worlds/world_bench.tres: reader symbol no longer exists: game/core/frame/srv/world_registry.gd#load_worlds
C:   - game/data/worlds/world_bench.tres: reader file is not reachable from runtime boot: game/tests/support/globe_boot.gd
D:   - game/data/worlds/world_bench.tres: reader symbol has no callsite in boot-reachable code: game/core/frame/srv/world_registry.gd#_probe_never_called_symbol
E:   - new leaf with no manifest entry: game/data/consumables/probe_round11_leaf.tres (check-first orphan)
F:   - entry whose record is no longer a leaf (it has a graph edge): game/data/consumables/elixir_swiftstep.tres
```

Restored tree (exit 0):

```
[leaf-manifest] ok: 104 manifest leaves, 104 declared leaves, 104 graph orphans; every reader file and symbol resolves and is reachable from runtime boot (114 autoloads + main scene res://ui/menus/main_menu.tscn), every record exists and stays edge-free
```

## 5. World round 22 quest audit

The nine quests added by world round 22 (`6c42780e`, merged in `b7c3e9e0`)
were audited against the same standard: every target, reward and reaction must
resolve through a real reader or a real graph edge.

| Quest | Objective (type, target / record_id) | Resolution | Rewards | Reaction reader | Verdict |
|---|---|---|---|---|---|
| `quest_haven_rib_line` | TALK `npc_blacksmith_village` / `npc_blacksmith_village` | `objectives.record_id` edge -> npc; NPC has dialogue tree `blacksmith_village_intro`; TALK bridge consumes `dialogue_ended` | 25g / 40xp | `QuestService` notification + `QuestUI` journal | OK |
| `quest_haven_rib_timber` | COLLECT `res_timber` / `res_timber` | `objectives.record_id` edge -> resources; real loot-table drop; COLLECT bridge uses record id | 35g / 65xp | same | OK |
| `quest_haven_rib_watch` | KILL `wolf` / `wolf` | `objectives.record_id` edge -> enemies; KILL bridge supplies `enemy_data.id`; giver/turn-in edge -> `npc_haven_hull_keeper` | 50g / 100xp, `potion_health_small` (edge -> consumables), +25 `faction_human` | same | OK (faction edge added, see below) |
| `quest_meadow_walk_edge` | EXPLORE `zone_forest_meadow` / `zone_forest_meadow` | `objectives.record_id` edge -> zones; `ZoneManager.player_entered_zone` emits the zone id | 25g / 40xp | same | OK |
| `quest_meadow_thin_hoppers` | KILL `field_hopper` / `field_hopper` | `objectives.record_id` edge -> enemies; real spawn table member; KILL bridge | 35g / 65xp | same | OK |
| `quest_meadow_moonpetal` | COLLECT `res_moonpetal` / `res_moonpetal` | `objectives.record_id` edge -> resources; real loot-table drop; COLLECT bridge | 50g / 100xp, `potion_health_small`, +25 `faction_human` | same | OK (faction edge added) |
| `quest_gloam_boar_cull` | KILL `thistle_boar` / `thistle_boar` | `objectives.record_id` edge -> enemies; real spawn table member; KILL bridge | 40g / 120xp | same | OK |
| `quest_gloam_iron_seam` | COLLECT `res_iron_ore` / `res_iron_ore` | `objectives.record_id` edge -> resources; real loot-table drop; COLLECT bridge | 50g / 120xp | same | OK |
| `quest_gloam_warn_lane` | TALK `npc_meadowhaven_fieldward` / `npc_meadowhaven_fieldward` | `objectives.record_id` edge -> npc; NPC has dialogue tree `meadowhaven_fieldward_talk`; TALK bridge | 60g / 140xp, `potion_health_small` | same | OK |

Checks performed:

- All 9 objectives carry `record_id`; all 9 values resolve and the graph
  reports 0 dangling edges. Every giver/turn-in NPC, next/previous quest and
  NPC `includes.quest_ids` back-reference resolves.
- All 9 reward arrays agree with the scalar `gold_reward` / `xp_reward`
  fallbacks. `potion_health_small` rewards resolve through
  `quests.rewards.id`; `faction_human` exists in `game/data/factions/`.
- All 9 `completion_reaction` strings are non-empty and read by two real
  readers: `QuestService.update_quest_progress` (notification text and
  `reaction` data) and `QuestUI._show_quest_detail` (`QuestReaction` label).
  `test_world_quests.gd` exercises both through real services.
- All 18 new offer/turn-in dialogue choices name one of the 9 quests; the
  `GIVE_QUEST` / `COMPLETE_QUEST` paths resolve (covered by
  `test_world_quests.gd`).
- All 9 `icon_path` files exist under `game/icons/quests/`.

### Findings fixed

- **`faction_reward` had no graph edge.** Round 22 gave `quest_haven_rib_watch`
  and `quest_meadow_moonpetal` `faction_reward = "faction_human"`. The runtime
  reader paid it through `QuestService._apply_rewards` ->
  `FactionManager.modify_reputation`, so it was not a dead reward, but the data
  graph did not validate the field: a renamed or misspelled faction would have
  stayed silent. Added the optional edge
  `quests.faction_reward -> factions` in `scripts/gen-relations.mjs` and
  regenerated `relations.json`, `relation_families.gd`,
  `labs/data-authoring-baseline.md`, and the web mirror. The graph now carries
  two new links (`quest_haven_rib_watch` and `quest_meadow_moonpetal` ->
  `factions:faction_human`).

### Findings left as named follow-ups

- **Quest `icon_path` and `map_marker` have no runtime reader.** Round 22 set
  them on all 9 new quests. `icon_path` resolves to real files, but the only
  reader is `test_village_chain.gd` (resource-exists check) plus the generic
  web Codex viewer; `map_marker` has no reader in `game/` at all. This is
  pre-existing schema debt on the quest catalog, now copied into the 9 new
  records. Follow-up: wire `map_marker` into quest map pins / waypoints and
  `icon_path` into the QuestUI journal, or remove both fields from the schema
  and records.
- **Dialogue action `quest_id` is not a declared graph edge.**
  `dialogues.nodes.choices` is `literal` in the graph, so the `quest_id`
  inside `action_data` is not validated by the data graph. The 18 new choices
  are covered by `test_world_quests.gd`; a graph edge (or nested field rule)
  for `action_data.quest_id` is a follow-up so a future dialogue edit cannot
  point at a missing quest silently.
- **`world_bench` is still a DEV_ONLY record in runtime data.** Its reader is
  now the real boot scanner `WorldRegistry.load_worlds`, but the bench's
  authored fields are only selected when a test boots world id `"bench"`.
  Follow-up: move the fixture under `game/tests/` once tests no longer rely on
  the runtime data path.

## 6. Graph, pins and docs

- Relations declaration: 58 families, **132 edges + 3 path edges (135 total)**
  (was 131 + 3), 0 baselines, 104 declared leaves.
- Codex graph: 58 families, 1516 records, **4410 edges** (was 4408; +2 faction
  links), 104 orphans/leaves, 0 non-leaf orphans, 0 check-first, 0 dangling,
  0 baselines.
- Family counts hash `a2c34c0171dd72186e8845f77be30e61f170a0eff2cf34863852a1f10abf11bb`.
- Orphan leaf-pairs hash `49cafe4373a23481f7301abee9203eca813856df5bd3bd4ef4587b6d553fded6`.
- Edge declaration hash `cfda172af23832b0f2ee02b51f257b381aef29896755d1567d6dfb6898af9360`.
- Pins updated: `game/tests/test_data_graph_receipt.gd` (EDGE_COUNT 135, edge
  hash, new faction_reward assertion), `game/tests/test_data_graph_walker.gd`
  (135 edges), `scripts/test_codex_graph.mjs` (totals, family hash, leaf-pair
  hash, faction links, world_bench manifest reader), `src/data/godot_data.json`,
  `labs/data-authoring-baseline.md`, `game/core/data/relation_families.gd`.
- `scripts/verify_codex.mjs` still passes with 104 declared leaves (unchanged).

## 7. Gates

Run on the round 11 branch before opening the PR:

- Godot import: **0 errors** (`godot --headless --path game --import`).
- smoke set: **25/0 passed**.
- Focused tests: `test_data_graph_receipt` **49/0**,
  `test_data_graph_walker` **14/0**, `test_world_quests` **125/0**,
  `test_data_naming_lint`, `test_quest_chain`, `test_quest_availability`,
  `test_quest_reload`, `test_quest_ui_readout`, `test_gate_service`,
  `test_model_lod`, `test_bench_boot_law`, `test_village_frames`.
- `--lint-sets`: OK.
- `python3 scripts/check_docs_links.py`: OK.
- `python3 scripts/task_ids.py check`: OK (row added for T157-SYN-757ME).
- `npm run sync:data` + `npm run check:data`: mirror current (58 categories);
  leaf manifest guard OK: 104 manifest leaves, 104 declared leaves, 104 graph
  orphans, every reader reaches from runtime boot (114 autoloads + main scene),
  every record exists and stays edge-free.
- `npm run test:codex-graph`: **16/0**.
- `npm run verify:codex`: **18/0**.
- `npm run check:docs-graph`: OK (58 families, 132 edges + 3 path edges).
- Tresridge lint: 58 families, 1516 records, **4393 edges**, 0 violations /
  0 warnings.
- Tresridge graph `--against` previous `cairn` declaration: 0 added, 0 removed,
  0 changed, 1 not inferable (unchanged).
- `tsc --noEmit`: clean.
- Web export pack: `DONE`.

No rendered frame was viewed in this round; the work is data/graph/code-reachability
only, with no UI or world-look change. The runtime behaviour of the quest audit
is covered by the existing headless `test_world_quests` receipt, not a live
client walk.
