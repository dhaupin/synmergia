# T0G06T-SYN-7JY32 -- DATA round: honest content reachability and dead-content wiring

Task key: `T0G06T-SYN-7JY32`. Branch `freebuff/data-slot-r13` off `cairn`
`ef08f857` (after PR #487, the `@creadev.org/tasks` 0.5.0 slot-store adoption).
PR #496 into `cairn`.

The round asked for a data-content gate that proves every quest, item, recipe,
ward/security gate and gateway reaches a door that reads its own fields, plus
wiring dead content where it makes sense and checking title ID mismatches.

## What the data audit found

| Family | Records | Finding |
|---|---|---|
| Quests | 79 | 78 already had a placed giver/turn-in with an offer and a turn-in door. `quest_main_awakening` had no NPC offer/turn-in door: it was boot-granted from `globe_world.STARTER_QUESTS` only. |
| Items | 325 | `general_store` category sweep covers categories 0-7. The only dead items were the six ward tablets in category 10: `acc_tablet_ember`, `acc_tablet_mycel`, `acc_tablet_rime`, `acc_tablet_storm`, `acc_tablet_tide`, `acc_tablet_void` (only `acc_tablet_clay` had a door, at the Nexus quartermaster synthetic vendor and the wayfarer starter kit). |
| Recipes | 40 | Stations resolve: 0 (hand) has no recipes; 1 forge hosted by `forge_service` on `npc_blacksmith_village`; 2 workbench hosted by `workbench_service` on `npc_tidewright_fenwick`; 3 alchemy hosted by the placeable `furn_cauldron_brew` (`provides_function = "crafting_alchemy"`, mapped in `HousingService.STATION_FUNCTIONS` and sold by the general store). All inputs, byproducts and outputs (item or glider) resolve. |
| Ward gates | 1 | `gate_warden_keys` mounts `mount_gm_skywarden`, opens `admin_shell`/`warden_tools`; key role/mount/item readers exist in `WardGateService`. |
| Security gates | 13 | Every rule action is requested by a runtime consumer (`qos/<action>`, `security/<action>`, `admin/command`, `security/failed_attempt`). |
| Gateways | 15 | Every source/destination zone resolves; rank/quest/key requirements and key items resolve. |
| Titles | 27 (28 after #492 merge) | All ids are bare, every filename is `title_<id>`, and every title is referenced from achievements, mysteries, quest rewards, dialogue `UNLOCK_TITLE` actions, sigil sinks or code grants (`guild_founder`, `veteran`; the merged `relay_kin` title is granted by the Nexus quest chain). No ID mismatch exists in current data. `relations.json` `titles.id_prefix = "title_"` is the filename prefix convention shared with enemy/achievement/horde/species families, not an id prefix; no relation change was needed. |

## Changes

1. **New gate `game/tests/test_content_reachability.gd`** (registered in
   `scripts/testsets.conf` `[data]`). Six legs, each with a negative control:
   - **Quests:** every quest has a placed giver and turn-in (NPC zone resolves),
     with an offer door and a turn-in door (inline `quest_ids` or an offering
     whose `type == "quest"`, or an NPC dialogue `GIVE_QUEST` /
     `COMPLETE_QUEST` action). `quest_main_awakening` added to the elder
     offering.
   - **Items:** every item reaches an acquisition door that reads its id or
     category: placed vendor explicit entry or category sweep, live loot table
     (enemy loot tables, harvest nodes, black market, opened containers),
     event, quest reward, starter kit, sigil sink, placed-NPC dialogue
     `GIVE_ITEM`, or hosted recipe output. The six ward tablets were wired into
     `game/data/npc_offerings/vendor_haven_jewelry.tres` (catalog entries with
     quantity and positive buy price) sold by the placed Haven jeweler
     (`npc_jeweler_haven`).
   - **Recipes:** station has a live host door (vendor service, placed NPC
     service, or placeable furnishing with `provides_function`), inputs and
     byproducts resolve to items, output resolves to an item or glider.
   - **Ward gates:** key role/mount/items resolve, `opens` is non-empty, and
     the gate's fields are read by `WardGateService`.
   - **Security gates:** every action is requested by runtime source code, not
     only declared in data.
   - **Gateways and titles:** zones, requirements and key items resolve; title
     ids are bare, filenames match ids, and every title reaches a grant door.
2. **Wiring:** six ward tablets added to the Haven jeweler (`acc_tablet_ember`,
   `acc_tablet_mycel`, `acc_tablet_rime`, `acc_tablet_storm`,
   `acc_tablet_tide`, `acc_tablet_void`, plus `acc_tablet_clay` alongside its
   existing Nexus door); `quest_main_awakening` added to the village elder's
   inline quest list (`game/data/npc/npc_village_elder.tres`).
3. **Graph/data sync:** ran `bun run sync:data` (refreshes
   `src/data/godot_data.json`). Against base `ef08f857`, the new vendor entries
   add 7 item edges and the elder quest adds 1 quest edge (5772 -> 5780 edges).
   PR #492 (world lane: mail, Nexus quests, `relay_kin` title) merged into
   `cairn` while this PR was open, so the branch was merged onto `cairn` and
   the pins were rebased: final graph 62 families, 1615 records, 5902 edges,
   103 orphans/leaves, 0 dangling; updated `scripts/test_codex_graph.mjs` pins
   are Village Elder 33 links (outgoing quests 14), edges 5902, family hash
   `cfe68171ba348b008aa8c48909c5cda881cd30ad1767e3c27f6efa68e100e73b`.
   The gate passes on the merged data (82 quests, 28 titles).

## Gates run

- `test_content_reachability.gd`: 33 passed, 0 failed (all six legs and all
  negative controls; ward tablet checks name their Haven vendor door).
- Focused Godot tests via `scripts/godot_test_runner.sh` (JOBS=2): 14 passed,
  0 failed -- `test_quest_completability`, `test_offering_doors`,
  `test_vendor_shop`, `test_vendor_purchase`, `test_vendor_levels`,
  `test_vendor_balance`, `test_item_catalog`, `test_gear_obtainable`,
  `test_title_grant_parity`, `test_dead_content_wiring`,
  `test_content_ref_integrity`, `test_data_family_parity`,
  `test_first_offer`, `test_village_offers`.
- `scripts/godot_test_runner.sh --lint-sets`: OK (852 names, 911 runnable
  tests, 59 pinned untriaged).
- `bun run check:data`: OK (web mirror current, 61 categories; leaf manifest
  103 leaves / 103 orphans).
- `bun run verify:codex`: 19 passed, 0 failed.
- `bun run test:codex-graph`: 17 passed, 0 failed.
- `bun run check:docs-graph`: OK (sections 2 and 4 match declaration).
- `bunx tsc --noEmit`: pass.
- `python3 scripts/check_docs_links.py`: pass (487 files).
- `python3 scripts/task_ids.py check --legacy`: pass.
- `scripts/tasks_gate.sh`: PASS (10 task(s), 9 open, 0 errors).

## Notes for the board

- The new gate is intentionally conservative: it fails on any record that
  cannot name a live reader or door, so future data additions must wire their
  door in the same change.
- No `@creadev.org/tasks` issue was needed; `scripts/tasks_gate.sh` remains the
  gate because `npx ... check` gives a false green on the bin symlink.
