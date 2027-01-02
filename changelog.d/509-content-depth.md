### Added

- **Verdant Shrine and Golden Veldt content pass (#509, T0G0CT-SYN-3JZ8F).** Tavi, the Vineward, now stands at the Verdant Shrine with a three-step craft/delivery chain after `quest_shrine_pilgrim_word`: `quest_shrine_vine_brew`, `quest_shrine_brew_run`, `quest_shrine_bundle_home`. Nuru, the Totem Dyer, now stands at the Golden Veldt Totem with a three-step craft/delivery chain after `quest_veldt_totem_watch`: `quest_veldt_ochre_pot`, `quest_veldt_gold_delivery`, `quest_veldt_ochre_bundle`. Both chains stay gated behind their existing hub chains, so fresh boards stay empty.
- **Biome resources, recipes and stock (#509, T0G0CT-SYN-3JZ8F).** Four new resources (Verdant Resin, Shrine Petal, Veldt Ochre, Golden Grass), four consumables (Verdant Clear Brew, Verdant Resin Salve, Veldt Gold Tea, Veldt Ochre Paint), two parcel items, and four workbench/cauldron recipes. The Salvage Shelf (`vendor_craft_shelf`) stocks the new resources; consumables are stocked through the reachable category-3 vendors and parcels are quest rewards.

### Changed

- **Content graph pins (#509, T0G0CT-SYN-3JZ8F).** Regenerated `src/data/godot_data.json`; Codex graph after the base merges moves to 1680 records and 6680 edges. Placed offering-NPC pin moves to 39 and the NPC registry pin moves to 40.
