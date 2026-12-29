# Data Authoring Baseline

This is the written baseline for authoring static content in Synmergia.
Static content lives as `.tres` resources under `game/data/<family>/`. If
you are an outside contributor adding a weapon, a potion, a quest, or a
gathering material, follow this document. Every rule here is checkable and
the gate at the end enforces most of it.

The Godot project root is `game/`. All paths below are relative to it
(`res://` == `game/`). The live world is the spherical globe
(`game/scenes/worlds/globe_world.gd`); the planar world is retired.

The world voice is the no-technology law: Synmergia is unpowered.
Everything is salvage, repair, or growth. Copy says woken, mended, grown,
salvaged. It never says tech, never says magic, and never names gods. See
`labs/prd-story.md`, `labs/prd-psy.md`, and the no-technology law in
`labs/prd-ancient-movers.md`.

## 0. The core / content boundary

The rule for every extraction pass: **`game/core/` owns how; `game/data/`
owns what.**

| Layer | Owns | Does not own |
|---|---|---|
| `game/core/` | schemas (`@export` shape, validation), services, loaders, algorithms, lifecycle | authored ids, prices, stats, spawn tables, clip maps, asset paths, catalogs |
| `game/data/` | `.tres` values, models, source art, brand, textures, shaders, catalogs, resolved paths | behavior, service logic, schema code |

A schema is not "definable content" in this sense. The `@export` surface stays
in `game/core/schemas/` so loaders and tools have a type to read; the record
that fills it lives in `game/data/`. Moving the schema into data would make
the loader depend on content, which is the boundary backwards.

The test for a new value: if a designer could change it without changing
behavior, it belongs in `game/data/`. If changing it changes an algorithm, a
protocol, or a security rule, it belongs in `game/core/`.

Current extraction:

- Gameplay values and catalogs are `.tres` records under `game/data/`; services
  resolve them through `DataService`, never through a second literal table.
- Models, brand, textures, and shaders live under `game/data/` and load from
  `res://data/...`. Every model is a `ModelData` record; actor data uses
  `model_id` and `DataService` resolves the asset (`labs/prd-models.md`).
- Balance records live under `game/data/balance/`; the service owns the math
  and reads the record. The running extraction ledger is
  [`labs/data-engine-separation.md`](./data-engine-separation.md).
- Security gate policy lives under `game/data/security/gates/` as
  `GateRuleData` records. They own the window, cap, interval, cost, block and
  observe flags, audit/escalation flags, QoS priority and role floors;
  `GateKeeper` and `GateService` own the admission math and reporting.
- `game/assets/` and `game/models/` are retired. Do not add a path, generator
  output, or doc reference that recreates them.
- The repo-root `/data` split is deferred. Until it happens, `game/data` is the
  single authored root, not a staging copy.

This boundary is what keeps the frame extractable: services and schemas can
ship without the game's content, and content can be re-authored without
rewriting a service.

---

## 1. The file skeleton

Every `.tres` in `game/data/` has the same three-part shape: a header
line, one `[ext_resource]` line binding the schema, then one `[resource]`
block.

```
[gd_resource type="Resource" script_class="Item" load_steps=2 format=3]

[ext_resource type="Script" path="res://core/schemas/item.gd" id="1"]

[resource]
script = ExtResource("1")
id = "res_iron_ore"
display_name = "Iron Ore"
description = "Raw iron, veined with rust. The forge wants it."
icon_path = "res://icons/resources/ore_iron.png"
item_category = 4
rarity = 0
stack_size = 100
sell_price = 2
buy_price = 6
weight = 0.5
```

Rules for the skeleton:

- The header is `[gd_resource type="Resource" script_class="<Schema>"
  load_steps=2 format=3]`. `script_class` names the schema's `class_name`.
- `script = ExtResource("1")` is the **first field** in `[resource]`.
- Use **4-space indentation**, never tabs. Tabs are for `.gd` source only.
  A `.tres` with tabs still parses, but it breaks the house style and this
  corpus is uniform.
- ASCII only. No smart quotes (`'` U+2019), no em-dashes (`-` U+2014), no
  emoji. They cause Godot import failures.
- `load_steps` counts the `[ext_resource]` entries plus one. One schema
  binding is always `load_steps=2`.
- Do not put blank lines inside the `[resource]` body.
- LF line endings.

---

## 2. The id / filename law

> Generated from `game/data/relations.json` by `scripts/gen-relations.mjs`.
> Do not edit by hand. Run `npm run gen:relations` to regenerate this section,
> and `node scripts/check_data_graph_docs.mjs` to prove the doc matches the graph.

The id in the file is the file's basename without `.tres`. Filename == id,
always, for every prefixed family.

### 2.1 Declared families (59)

| Family dir (`game/data/`) | id prefix | Schema |
|---|---|---|
| `accessories` | (none) | `Item` |
| `achievements` | `achievement_` | `AchievementData` |
| `acts` | (none) | `ActProfile` |
| `armors` | (none) | `Item` |
| `balance` | (none) | (see section 3) |
| `biomes` | (none) | `BiomeBand` |
| `calibration` | (none) | `CalibrationTier` |
| `classes` | `class_` | (see section 3) |
| `consumables` | (none) | `Item` |
| `containers` | (none) | (see section 3) |
| `content_packs` | (none) | `ContentPackData` |
| `currencies` | (none) | `CurrencyData` |
| `dialogue_variants` | (none) | `DialogueVariantData` |
| `dialogues` | (none) | `DialogueData` |
| `enemies` | `enemy_` | `EnemyData` |
| `events` | (none) | `EventData` |
| `factions` | (none) | `Faction` |
| `furnishings` | (none) | `Item` |
| `gates` | (none) | `WardGateData` |
| `gateways` | (none) | `GatewayData` |
| `gliders` | (none) | `MountData` |
| `guards` | (none) | `GuardData` |
| `hitbox_profiles` | (none) | `HitboxProfile` |
| `hordes` | `horde_` | `HordeData` |
| `houses` | (none) | `HouseData` |
| `items` | (none) | `Item` |
| `landmarks` | (none) | `LandmarkData` |
| `loot_tables` | (none) | `LootTable` |
| `models` | (none) | `ModelData` |
| `mounts` | (none) | `MountData` |
| `movement_profiles` | (none) | `MovementProfile` |
| `mysteries` | (none) | `MysteryData` |
| `npc` | (none) | `NPCData` |
| `npc_offerings` | (none) | `NPCOffering` |
| `oceans` | (none) | `OceanVolume` |
| `physics_layers` | (none) | `LayerProfile` |
| `quality` | (none) | `QualityProfile` |
| `quests` | (none) | `QuestData` |
| `recipes` | (none) | `RecipeData` |
| `resources` | (none) | `Item` |
| `roads` | (none) | `RoadData` |
| `roots` | (none) | `InstanceTypeDefinition` |
| `security` | (none) | `GateRuleData` |
| `signs` | (none) | `SignProfile` |
| `skills` | (none) | `SkillSchema` |
| `spawn_tables` | (none) | `SpawnTableData` |
| `species` | `species_` | `Species` |
| `status_effects` | (none) | `StatusEffectData` |
| `targets` | `target_` | `TargetSchema` |
| `territories` | (none) | `TerritoryData` |
| `thermals` | (none) | `ThermalUpdraft` |
| `titles` | `title_` | `TitleData` |
| `vehicles` | (none) | `VehicleData` |
| `weapons` | (none) | `Item` |
| `weather_events` | `weather_` | `WeatherEventData` |
| `world_bosses` | `world_boss_` | `WorldBossData` |
| `world_content` | `world_content_` | `WorldContentData` |
| `worlds` | `world_` | `WorldData` |
| `zones` | (none) | `ZoneData` |

A family with no id prefix uses bare or schema-prefixed ids. When in doubt,
copy a neighbour in the same folder.

Ids are unique across the whole repo. Grep before you name:

```
grep -rn 'id = "your_new_id"' game/data
```

## 3. Schemas

Each family binds one schema from `game/core/schemas/`. The schema's
`@export` list is the full set of fields the family may set. Fields are
written in the **same order** the schema exports them.

| Family | Schema |
|---|---|
| `resources/`, `items/`, `weapons/`, `armors/`, `accessories/`, `consumables/`, `furnishings/` | `item.gd` |
| `recipes/` | `recipe_data.gd` |
| `loot_tables/` | `loot_table.gd` |
| `quests/` | `quest_data.gd` |
| `npc/` | `npc_data.gd` |
| `npc_offerings/` | `npc_offering.gd` |
| `enemies/` | `enemy_data.gd` |
| `zones/` | `zone_data.gd` |
| `factions/` | `faction.gd` |
| `territories/` | `territory_data.gd` |
| `currencies/` | `currency_data.gd` |
| `mounts/`, `gliders/` | `mount_data.gd` |
| `vehicles/` | `vehicle_data.gd` |
| `content_packs/` | `content_pack_data.gd` |
| `balance/` | per-domain balance schemas (`ForgeBalanceData`, `BlackMarketData`) |
| `hitbox_profiles/` | `hitbox_profile.gd` |
| `signs/` | `sign_profile.gd` |
| `acts/` | `act_profile.gd` |
| `mysteries/` | `mystery_data.gd` |
| `status_effects/` | `status_effect_data.gd` |
| `dialogues/` | `dialogue_data.gd` |
| `biomes/` | `biome_band.gd` |
| `oceans/` | `ocean_volume.gd` |
| `thermals/` | `thermal_updraft.gd` |
| `weather_events/` | `weather_event_data.gd` |
| `world_bosses/` | `world_boss_data.gd` |
| `worlds/` | `world_data.gd` |
| `movement_profiles/` | `movement_profile.gd` |
| `targets/` | `target_schema.gd` |
| `roads/` | `road_data.gd` |
| `events/` | `event_data.gd` |
| `guards/` | `guard_data.gd` |
| `containers/` | `container_config_data.gd` |
| `security/gates/` | `gate_rule_data.gd` |

The two gate families are deliberately separate. `gates/` is the
`WardGateData` admin-key registry (`key_role`, `key_mounts`, `key_items`,
`opens`). `security/gates/` is the generic `GateRuleData` flood/security
policy family. Do not put a WardGateData record in `security/gates/`, or a
GateRuleData record in `gates/`.

A field you set that the schema does not declare is a **phantom**: Godot
silently drops it on load (`resource.get("field")` returns `null`). A
field the schema declares that no file sets is **dead**. Both are bugs to
report; fix the phantom, and only set the dead field where it is clearly
meant to carry a value.

### Closed phantoms (do not re-add)

A baseline sweep removed the last phantom fields from `game/data/`. They
were written into `.tres` files but never declared on the bound schema, so
Godot dropped every one of them and no code read them. Do not add them
back; if you want the behavior they seem to imply, declare a real field on
the schema and wire a reader first.

| Field | Family | Why it went |
|---|---|---|
| `npc_type` | `npc/` | `npc_data.gd` declares no such field. NPC role is carried by the `includes` offering refs (a vendor NPC references a `vendor`/`service` offering), not by a numeric type. |
| `shop_title` | `npc/` | Never declared, never read. A vendor's storefront name lives on its offering's `display_name` (for example `vendor_smithy_iron.tres`). |
| `services` | `npc/` | Never declared. The nearest reader (the minimap's vendor marker) reads `services` off a dict, not off `NPCData`, and even then looks for the literal `vendor`/`merchant` tokens the old data never used. |
| `description` | `guards/` | `guard_data.gd` declares `display_name` and `greeting_text`, not `description`. Guards are not shown in an item/NPC tooltip, so there was nowhere to read it. |
| `expansion_tiers` | `containers/` | `container_config_data.gd` holds expansion costs as the `DEFAULT_EXPANSION_COSTS` constant plus `SLOTS_PER_TIER`; it has no `expansion_tiers` field. The `.tres` dict was inert. |


### Item families in detail (`item.gd`)

`item.gd` serves seven item families. The `item_category` field picks the
family's meaning:

```
ItemCategory: 0 WEAPON, 1 ARMOR, 2 ACCESSORY, 3 CONSUMABLE,
              4 RESOURCE, 5 GEM, 6 EVENT, 7 FURNISHING, 8 MISC,
              9 SKILL_BOOK, 10 TABLET
```

So a resource is `item_category = 4`, a consumable `= 3`, misc/quest
goods `= 8`, furnishings `= 7`. Set `is_quest_item = true` and a
resolvable `quest_id` on quest tokens.

Equipment slots (`EquipSlot`): `0 NONE, 1 HEAD, 2 CHEST, 3 LEGS, 4 FEET,
5 GLOVES, 6 SHOULDERS, 7 MAIN_HAND, 8 OFF_HAND, 9 RING_1, 10 RING_2,
11 NECKLACE, 12 CLOAK, 13 BELT, 14 ARMS, 15 TABLET, 16 BREATHER,
17 RING_3 ... 24 RING_10, 25 NECKLACE_2, 26 NECKLACE_3, 27 BELT_2,
28 BELT_3, 29 CLOAK_2, 30 CLOAK_3`. `ARMS` is the bracer/armguard slot
(SHOULDERS stays pauldrons). Base records still author the first lane
(`RING_1`, `NECKLACE`, `BELT`, `CLOAK`); the extra lanes are the data
ceiling.

Accessory types (`AccessoryType`): `0 NONE, 1 RING, 2 NECKLACE,
3 BRACELET, 4 CLOAK, 5 BELT, 6 BREATHER, 7 UNDERWATER_HELM, 8 TABLET`.
Capes use `CLOAK`. A sealed HEAD helm carries `UNDERWATER_HELM`; its air
layer is separate: `BREATHER` items author `equip_slot = 16` and only
they resolve as `is_breather()`. A diving helm is HEAD armor and never
supplies air.

Accessory capacity is authored in
`data/balance/equipment_capacity.tres` (`EquipmentCapacityData`):
`ring_slots`, `amulet_slots`, `belt_slots`, `cloak_slots`. The live seed
is 2 / 1 / 1 / 1. Designers can raise those counts up to the appended
ceilings (10 / 3 / 3 / 3) without code; lowering a count spills overflow
to the bag on load rather than deleting gear.

Weapon types (`WeaponType`): `0 NONE, 1 SWORD, 2 AXE, 3 MACE, 4 DAGGER,
5 BOW, 6 CROSSBOW, 7 STAFF, 8 WAND, 9 SPEAR, 10 SHIELD, 11 LANCE,
12 SCYTHE, 13 RELIC`. A weapon must set a non-zero `weapon_type`.

Armor types (`ArmorType`): `0 NONE, 1 CLOTH, 2 LEATHER, 3 MAIL, 4 PLATE`.
An armor must set a non-zero `armor_type`.

Rarity (`Rarity`, sourced from `GameTier`): `0 COMMON, 1 RARE, 2 EPIC,
3 LEGENDARY, 4 MYTHIC`. `UNCOMMON` is retired (2026-11-14) and the ladder
is five rungs everywhere -- skills, items, titles, achievements.

Tablets (`acc_tablet_*` in `data/accessories/`) are equipment, not
consumables: `item_category = 10`, `accessory_type = 8`, `equip_slot = 15`.
Every tablet must author a nonzero `tablet_world_ward` (the core baseline);
`tablet_domain` picks the focus (`0 WORLD` generalist, then `1 HEAT,
2 COLD, 3 STORM, 4 MIASMA, 5 DEEP, 6 VOID`) and `tablet_domain_ward` adds
the focus-specific mitigation. `WorldHazard` is the hazard-key authority;
the sea's `drowning` tag normalizes to `deep`.

The starter is `acc_tablet_wayfarer`: common, WORLD focus, 3% / 2%
wards, `max_durability = 0`, `durability_loss_rate = 0`,
`soulbound = true`, `unique = true`, `bind_on_pickup = true`. It is
listed in `starter_kits.tres` under `guaranteed_items` so every role gets
it; `StarterKitService` equips it directly into the tablet socket (a full
bag cannot block it) and restores it on world entry if a character has
none. Do not author a starter tablet as a role row or as a 0/0 purse.

Purse law for items: `sell_price >= 0`, `buy_price >= 0`, and when
`buy_price > 0` then `sell_price < buy_price`. A `0 / 0` purse is legal
only for a quest item. Stack law: weapons and armors stack 1; resources
and consumables stack 2 or more; misc is free. Requirements stay inside
the item: `required_level <= item_level`.

The live-reward law: **a consumable must be usable.** The use door refuses
an empty `buff_effects` book by name ("inert"), so a consumable authors
exactly one of four doors: a buff book, a `use_skill_id`, an
`opens_loot_table_id`, or `is_self_rez_item` (spent by the death flow, not
the bag). A crate is the third kind: its contents are a loot table, and
that table must resolve. `item_sky_crate_daily` is the live case -- the
daily sky quest pays it, and before the crate door it refused itself while
its authored table was rolled by nothing.

### The material ladder

Resources climb a fixed ladder. Reuse these ids rather than inventing new
rungs:

- iron: `res_iron_ore` -> `res_iron_ingot` (plus `res_iron_grit`)
- golden: `res_ore_golden` -> `res_golden_ingot`
- silver: `res_ore_silver` -> `res_silver_ingot` (plus `res_silver_dust`)
- mythril: `res_ore_mythril` -> `res_mythril_ingot` (plus
  `res_mythril_shard`)
- starmetal: `res_ore_starmetal` -> `res_starmetal_ingot`
- organics and salvage: `res_timber`, `res_stone`, `res_slag`,
  `res_kelp_fiber`, `res_hemp_cord`, `res_sinew_thread`,
  `res_scale_plate`, `res_salvage_plate`, `res_conduit_wire`,
  `res_gloam_spore`, `res_shoal_pearl`, `res_abyss_pearl`

Gear follows the same metal rungs: copper -> iron -> silver -> golden ->
mythril -> starmetal. A `wep_`/`arm_`/`acc_` id names its rung.

Above the mined resource ladder the FORGE tiers keep climbing, and a
`wep_`/`arm_`/`acc_` id still names its tier:

- sunforged (mid-high country, ~L42+)
- skyforged (the long ascent / outer air, ~L52+)
- zenithforged (the last rung, the level cap: item_level =
  required_level = 60)

Zenithforged is the CAPSTONE: one weapon per original `WeaponType` (1..10),
one piece for each original armor slot (HEAD..SHOULDERS), one per original
accessory family (types 1..5), sourced through
`loot_zenith_reach`. There is nothing above it while the cap is 60; a
future cap raise appends a rung, it does not renumber this one.

---

## 4. Cross-reference rules

> Generated from `game/data/relations.json` by `scripts/gen-relations.mjs`.
> Do not edit by hand. Run `npm run gen:relations` to regenerate this section,
> and `node scripts/check_data_graph_docs.mjs` to prove the doc matches the graph.

Every column below comes from the declaration the runtime, the loader, the
data-graph walker and the web Codex read. A reference edge must resolve in the
tree; a `literal` field is explicitly not a reference.

### 4.1 Declared references (120)

| Family | Field | Kind | Target | Required |
|---|---|---|---|---|
| `accessories` | `gear_model_id` | ref | `models` | yes |
| `achievements` | `required_achievements` | refs | `achievements` | yes |
| `achievements` | `title_reward` | ref | `titles` | yes |
| `armors` | `gear_model_id` | ref | `models` | yes |
| `armors` | `required_class` | ref | `classes` | yes |
| `balance` | `currency_id` | ref | `currencies` | yes |
| `balance` | `default_house_id` | ref | `houses` | yes |
| `balance` | `items_by_role` | nested | `weapons` | yes |
| `balance` | `plots.zone_id` | nested | `zones` | yes |
| `balance` | `rows.item_id` | nested | `weapons`, `armors`, `accessories`, `resources`, `items`, `consumables`, `gliders` | yes |
| `balance` | `rows.loot_table_id` | nested | `loot_tables` | yes |
| `balance` | `rows.seat_npc_id` | nested | `npc` | yes |
| `balance` | `rows.zone_id` | nested | `zones` | yes |
| `balance` | `sinks.sink_id` | nested | `mounts`, `titles` | yes |
| `biomes` | `world_id` | ref | `worlds` | yes |
| `classes` | `skill_tree_unlocks` | nested | `skills` | yes |
| `classes` | `starting_skills` | nested | `skills` | yes |
| `consumables` | `opens_loot_table_id` | ref | `loot_tables` | yes |
| `consumables` | `use_skill_id` | ref | `skills` | yes |
| `content_packs` | `enemy_ids` | refs | `enemies` | yes |
| `content_packs` | `quest_ids` | refs | `quests` | yes |
| `currencies` | `faction_id` | ref | `factions` | yes |
| `dialogue_variants` | `dialogue_id` | ref | `dialogues` | yes |
| `dialogue_variants` | `last_band` | ref | `biomes` | no |
| `dialogue_variants` | `lore_zone` | ref | `zones` | no |
| `dialogue_variants` | `weather_event` | ref | `weather_events` | no |
| `dialogues` | `npc_id` | ref | `npc` | yes |
| `enemies` | `equipment_ids` | refs | `weapons`, `armors` | yes |
| `enemies` | `hitbox_profile_id` | ref | `hitbox_profiles` | yes |
| `enemies` | `loot_table_id` | ref | `loot_tables` | yes |
| `enemies` | `model_id` | ref | `models` | yes |
| `enemies` | `movement_profile_id` | ref | `movement_profiles` | yes |
| `enemies` | `secondary_loot_table_id` | ref | `loot_tables` | yes |
| `enemies` | `skills` | refs | `skills` | yes |
| `enemies` | `species_id` | ref | `species` | yes |
| `events` | `rewards.id` | nested | `items` | yes |
| `factions` | `species_id` | ref | `species` | yes |
| `furnishings` | `dismantle_returns.id` | nested | `resources` | yes |
| `furnishings` | `event_id` | ref | `events` | yes |
| `furnishings` | `model_path` | virtual | `models` | yes |
| `furnishings` | `use_skill_id` | ref | `skills` | yes |
| `gates` | `key_mounts` | nested | `mounts` | yes |
| `gateways` | `destination_zone_id` | ref | `zones` | yes |
| `gateways` | `reverse_gateway_id` | ref | `gateways` | yes |
| `gateways` | `source_zone_id` | ref | `zones` | yes |
| `gliders` | `currency_id` | ref | `currencies` | yes |
| `gliders` | `faction_id` | ref | `factions` | yes |
| `gliders` | `movement_profile_id` | ref | `movement_profiles` | yes |
| `guards` | `model_id` | ref | `models` | yes |
| `hordes` | `boss_template_id` | ref | `enemies`, `world_bosses` | yes |
| `hordes` | `waves.boss_template_id` | nested | `enemies`, `world_bosses` | yes |
| `houses` | `interior_model_path` | virtual | `models` | yes |
| `houses` | `model_path` | virtual | `models` | yes |
| `items` | `gear_model_id` | ref | `models` | yes |
| `items` | `quest_id` | ref | `quests` | yes |
| `landmarks` | `gateway_id` | ref | `gateways` | yes |
| `landmarks` | `world_id` | ref | `worlds` | yes |
| `landmarks` | `zone_id` | ref | `zones` | yes |
| `loot_tables` | `currency_id` | ref | `currencies` | yes |
| `loot_tables` | `entries.item_id` | nested | `weapons`, `armors`, `accessories`, `resources`, `items`, `consumables`, `gliders` | yes |
| `mounts` | `currency_id` | ref | `currencies` | yes |
| `mounts` | `faction_id` | ref | `factions` | yes |
| `mounts` | `hitbox_profile_id` | ref | `hitbox_profiles` | yes |
| `mounts` | `movement_profile_id` | ref | `movement_profiles` | yes |
| `mounts` | `source_ref` | ref | `loot_tables` | yes |
| `mysteries` | `gate_act_id` | ref | `acts` | yes |
| `mysteries` | `reward_title_id` | ref | `titles` | yes |
| `npc_offerings` | `catalog_items.currency_id` | nested | `currencies` | yes |
| `npc_offerings` | `catalog_items.item_id` | nested | `weapons`, `armors`, `accessories`, `resources`, `items`, `consumables`, `gliders` | yes |
| `npc_offerings` | `quest_ids` | refs | `quests` | yes |
| `npc` | `includes.dialogue_id` | nested | `dialogues` | yes |
| `npc` | `includes.quest_ids` | nested | `quests` | yes |
| `npc` | `includes.ref_id` | nested | `npc_offerings` | yes |
| `npc` | `model_id` | ref | `models` | yes |
| `npc` | `zone_id` | ref | `zones` | yes |
| `quests` | `giver_npc_id` | ref | `npc` | yes |
| `quests` | `next_quest_id` | ref | `quests` | yes |
| `quests` | `objectives.item_id` | nested | `items` | yes |
| `quests` | `previous_quest_id` | ref | `quests` | yes |
| `quests` | `rewards.id` | nested | `weapons`, `armors`, `accessories`, `resources`, `items`, `consumables`, `gliders` | yes |
| `quests` | `turn_in_npc_id` | ref | `npc` | yes |
| `quests` | `zone_restriction` | ref | `zones` | yes |
| `recipes` | `byproducts.item_id` | nested | `weapons`, `armors`, `accessories`, `resources`, `items`, `consumables`, `gliders` | yes |
| `recipes` | `inputs.item_id` | nested | `weapons`, `armors`, `accessories`, `resources`, `items`, `consumables`, `gliders` | yes |
| `recipes` | `output.item_id` | nested | `weapons`, `armors`, `accessories`, `resources`, `items`, `consumables`, `gliders` | yes |
| `skills` | `effects.effect_id` | nested | `status_effects` | yes |
| `skills` | `required_class` | ref | `classes` | yes |
| `spawn_tables` | `entries.template_id` | nested | `enemies` | yes |
| `spawn_tables` | `zone_id` | ref | `zones` | yes |
| `species` | `home_faction` | ref | `factions` | yes |
| `species` | `home_zone` | ref | `zones` | yes |
| `species` | `model_id` | ref | `models` | yes |
| `territories` | `claimants.id` | nested | `factions` | yes |
| `territories` | `controller_id` | ref | `factions` | yes |
| `territories` | `event_ids` | refs | `events` | yes |
| `territories` | `horde_ids` | refs | `hordes` | yes |
| `territories` | `zone_ids` | refs | `zones` | yes |
| `thermals` | `world_id` | ref | `worlds` | yes |
| `thermals` | `zone_id` | ref | `zones` | yes |
| `titles` | `unlock_source` | ref | `achievements`, `mysteries` | yes |
| `vehicles` | `currency_id` | ref | `currencies` | yes |
| `vehicles` | `route_gateways` | nested | `gateways` | yes |
| `weapons` | `gear_model_id` | ref | `models` | yes |
| `weapons` | `required_class` | ref | `classes` | yes |
| `weather_events` | `stir_horde_config` | ref | `hordes` | yes |
| `weather_events` | `zone_ids` | refs | `zones` | yes |
| `world_bosses` | `boss_template_id` | ref | `enemies`, `world_bosses` | yes |
| `world_bosses` | `zone_id` | ref | `zones` | yes |
| `world_content` | `biomes.biome_id` | nested | `biomes` | yes |
| `world_content` | `enemy_batches.template_id` | nested | `enemies` | yes |
| `world_content` | `guards.guard_id` | nested | `guards` | yes |
| `world_content` | `lore.band_id` | nested | `biomes` | yes |
| `world_content` | `lore.zone_id` | nested | `zones` | yes |
| `world_content` | `structures.ref_id` | nested | `gateways` | yes |
| `world_content` | `structures.target_world` | nested | `worlds` | yes |
| `world_content` | `town_npcs.npc_id` | nested | `npc` | yes |
| `zones` | `biome_ids` | refs | `biomes` | yes |
| `zones` | `horde_config_id` | ref | `hordes` | yes |
| `zones` | `npcs` | nested | `models`, `npc` | yes |
| `zones` | `world_id` | ref | `worlds` | yes |

### 4.2 Literal fields (not references) (11)

| Family | Field |
|---|---|
| `achievements` | `target_type` |
| `balance` | `rolls.roll_id` |
| `balance` | `skus.sku_id` |
| `containers` | `instance_id` |
| `dialogues` | `nodes.choices` |
| `hordes` | `instance_scope` |
| `npc_offerings` | `service_id` |
| `quests` | `objectives.target` |
| `territories` | `active_war_id` |
| `territories` | `boss_ids` |
| `worlds` | `terrain_backend_id` |

### 4.3 Acknowledged breaks (5)

| Code | Record | Field | Expires | Reason |
|---|---|---|---|---|
| dangling-ref | `balance/sigil_sink_catalog.tres` | `sinks.sink_id` | 2027-06-30 | RULED: the two respawn_soulbind_* sink rows are SERVICE-OWNED products, not records. SigilSinkService grants them by code (a respawn-soulbind grant) and no data/mounts or data/titles record carries that id. The other seven sink_ids (five mounts, two titles) are real records and DO resolve through the union edge. The baseline suppresses this field for this nine-row catalog, which is the cost of one field carrying two id spaces; edit the catalog and add a test leg in test_sigil_sinks.gd rather than trusting the suppression. |
| dangling-ref | `loot_tables/loot_skill_books.tres` | `entries.item_id` | 2027-01-31 | virtual book ids (book_<skill>_<tier>) expand at runtime; a file resolver cannot see them (SPEC section 5) |
| dangling-ref | `titles/title_deepseabaron.tres` | `unlock_source` | 2027-06-30 | RULED: unlock_method 6 (PURCHASE) is granted outside the data, so unlock_source carries a ROUTE LABEL ("sigil_sink"), not a record id. The host contract in game/tests/test_data_naming_lint.gd validates sources for methods 0 and 1 only, so method 6 is deliberately unchecked. The purchase route exists in code: game/core/services/sigil_sink_service.gd lists sink_id "title_deepseabaron" (SinkKind.TITLE, 500 sigils) and grants it via _title_data_id(). unlock_source itself is documentation-only - game/core/schemas/title_data.gd declares the field and no runtime code reads it. Baselines record the divergence from tresridge's stricter "every unlock_source is an id" reading; the edge still resolves the other 23 titles. |
| dangling-ref | `titles/title_guild_founder.tres` | `unlock_source` | 2027-06-30 | RULED: unlock_method 1 (QUEST) with source "found_guild", a SENTINEL for a guild-foundation event rather than a quest record; no quest carries that id. game/tests/test_data_naming_lint.gd accepts a "found_" prefix for method 1 explicitly (tsource.begins_with("found_")), so the token is sanctioned by the host contract, not a typo. unlock_source is documentation-only, never read at runtime. |
| dangling-ref | `titles/title_pillarsworn.tres` | `unlock_source` | 2027-06-30 | RULED: unlock_method 6 (PURCHASE); same route-label case as title_deepseabaron. game/core/services/sigil_sink_service.gd lists sink_id "title_pillarsworn" (SinkKind.TITLE, 200 sigils), so the grant path exists in code rather than as a data record. unlock_source is documentation-only (declared in game/core/schemas/title_data.gd, never read at runtime), and the host contract checks sources for methods 0/1 only. |

## 5. The gate

Run the data-naming lint. It is the law.

```
export PATH=/workspace/.tools/godot:$PATH
cd game
godot --headless --path . --script res://tests/test_data_naming_lint.gd
```

It must print `DATA NAMING LINT: 79 passed, 0 failed` and exit 0. The
lint covers prefix + filename==id for the prefixed families, enemy id
style, NPC `zone_id` refs, quest chain + giver/turn_in refs, quest
objective catalogs, offering `quest_ids`, dialogue `npc_id` refs, zone
NPC rosters, gateway refs, currency/mount/vehicle/pack prefixes,
mount/vehicle currency+faction+route refs, quest-item `quest_id` refs,
misc `item_` prefix, `model_id`/`scene_path` refs, hitbox profile refs
and species fairness, sky signs, acts, mysteries, class skill refs, and
loot rows + orphan loot tables.

The second gate is the item catalog:

```
godot --headless --path . --script res://tests/test_item_catalog.gd
```

It must print `ITEM CATALOG: 13 passed, 0 failed`. It covers the five item
families' identity + prefix law, the authored-words law (every item has a
`display_name` and `description`), icon convention (`res://icons/...`),
the purse law, the stack law, the live-reward law for consumables, and the
recipe bill.

Run the ONE parallel runner for a full sweep: `sh scripts/godot_test_runner.sh`
(add `-j N` for a job count). It is live and consolidated (see 2026-11-08).

---

## 6. Interop with the web Codex

The web Codex reads a generated snapshot of `game/data/*`. Regenerate it
with:

```
npm run sync:data
```

The snapshot lands at `src/data/godot_data.json`. That file is generated;
do not hand-edit it and do not commit a local regeneration. New `.tres`
in a synced family appear in the Codex on the next sync, so keep
`display_name` and `description` clean: they are the public face of the
entry.

---

## 7. Checklist before you open a PR

1. Filename == id; the id carries the family prefix; the id is unique.
2. Header matches the skeleton; `script = ExtResource("1")` is first.
3. 4-space indent, ASCII only, no interior blank lines, LF endings.
4. Fields are in schema export order; no phantom fields.
5. Every cross-reference resolves (recipe items, loot entries, quest
   giver/turn_in/objectives, offering quest_ids).
6. Copy is in the no-technology voice.
7. `test_data_naming_lint.gd` is 79 / 0, `test_item_catalog.gd` is
   13 / 0, and `test_item_use.gd` is 43 / 0.
