### Added

- **Gull Island and Dark Highlands get four real resident NPCs (T153).** Two
  new NPC records per zone, spawned through the existing offering-NPC sweep
  and named in each zone's `npcs` list:
  - `zone_gull_island`: `npc_gull_moor_keeper` (Corin, the Moor Keeper) and
    `npc_gull_cairn_watcher` (Nessa, the Cairn Watcher).
  - `zone_dark_highlands`: `npc_highlands_gateward` (Bran, the Gateward) and
    `npc_highlands_stair_keeper` (Ysolde, the Stair Keeper).
  Each has its own dialogue tree and stands where the waypoint lands, inside
  its zone disc. The Gull Island and Dark Highlands place beats from round 18
  moved onto these resident trees, so each place still has two voices and both
  now stand in the world.
- **A second place story for every single-story place (T153).** Four new
  own-voice 2-4 line beats on appended nodes reached from node 0, each with
  `place_id` and facts from the real `ZoneData` and `world_content` lore rows:
  - Gloamwood Depths (`zone_dungeon_forest_depths`): Herbalist
    (`village_herbalist_intro` node 14).
  - Haven Coliseum (`zone_arena_coliseum`): Strand Keeper
    (`strand_keeper_greeting` node 9).
  - The Sundered Valley (`zone_royale_valley`): Strand Keeper
    (`strand_keeper_greeting` node 8, replacing the moved Dark Highlands beat).
  - The Sunken Vault (`zone_dungeon_sunken_vault`): Village Banker
    (`village_banker_intro` node 8).

### Changed

- **NPC placement:** `NPCData` gains optional `zone_anchor` (`"zone"` stands
  the body on the zone's own seat frame at `bind_point + spawn_offset`;
  default empty keeps the old atlas landmark anchor). Existing NPCs are
  unchanged. `SpawnService.spawn_all_offering_npcs()` reads it.
- **Dialogue trees:** `sundered_ferry_talk.tres`, `tidewright_fenwick_intro.tres`
  and `concord_herald_intro.tres` lost the moved Gull Island / Dark Highlands
  beats;   `strand_keeper_greeting.tres` (now carrying both the Sundered Valley and
  Haven Coliseum second beats), `village_herbalist_intro.tres` and
  `village_banker_intro.tres` gained their new beat nodes; four new resident
  trees added. The Village Smithy tree stayed untouched to keep its two
  opening replies pinned by the dialogue UI receipts.
- **Graph, mirror and receipt:** relations regenerate unchanged in shape
  (58 families, 130 edges + 3 path, 0 baselines, 104 leaves, manifest 104/104);
  codex graph now 1466 records and 3830 edges, new family hash
  `5b711e0d5dc55a583a4032f2fe9eac4d638eb18b96e0a81b1c878214663a1f7d`;
  synced `src/data/godot_data.json` (24 NPCs, 24 dialogue trees);
  `test_world_place_stories.gd` proves 14 beats across 7 places (2 each) and
  resident reachability from waypoint landing to interaction and heard story;
  updated pins in `test_world_copy_receipt.gd`, `test_world_lore_receipt.gd`,
  `test_npc_anim_roots.gd` and `scripts/test_codex_graph.mjs`.
