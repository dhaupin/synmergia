### Added

- **Interior decorative furnishings mount their authored models (T104-SYN-W4EK6).**
  `HousingService._build_furnishing_node` now mounts the item's `model_path`
  sculta GLB folded per material (`DressMerge.merge_imported`, child
  `ModelRoot`) on the room floor and drops the plain `BoxMesh` when a model
  resolves; the `BoxShape3D` collision stays the item's `furnishing_size`
  centred on the node, and the old box + colour fallback stays for items with
  no model. Seven decorative Hearth Kit items: `furn_bookshelf` (28 parts ->
  9 meshes), `furn_coat_rack` (10 -> 7), `furn_fireplace_stone` (12 -> 7),
  `furn_lantern_post` (7 -> 5), `furn_plank_bed` (12 -> 6),
  `furn_potted_megaseed` (13 -> 8), `furn_wooden_chair` (13 -> 3); 95 parts ->
  45 draws. `probe_housing_models` grew 65 -> 116 checks (section E: folded
  mesh per material, no stray box, collider size, base on the floor, pinned
  bounds, no-model fallback).
- **Equipment icon wave 1: 36 painted icons (T104-SYN-W4EK6).**
  `scripts/icon_art.py` SPECS 526 -> 562: the 35 staff / wand / relic weapon
  records that all shared `staff_walnut.png` (`items/wep_*`, one icon per
  record: 23 staffs, 10 wands, 2 relics) and `items/item_brass_fitting`, the
  last `sealed_crate.png` placeholder. The 35 `icon_path` fields in
  `data/weapons/` and `item_brass_fitting.tres` are wired to the new PNGs.
  Weapon distinct icons 11 -> 45; 0 weapon records use `staff_walnut.png`;
  only `item_sealed_crate.tres` keeps the crate icon. Archive and manifest
  hold 561 icons.
- **Title icons in the Titles pane (T104-SYN-W4EK6).** `title_ui.gd` rows lead
  with a 32 px `TitleIcon` (`TitleData.icon_path`), and the equipped
  `PrefixIcon` / `SuffixIcon` sit beside `PrefixLabel` / `SuffixLabel` inside
  `PrefixValueRow` / `SuffixValueRow`, hidden and cleared when the slot is
  empty. Four new checks in `test_titles_panel.gd` (54 -> 58).
- **Pixel receipt `game/tests/probe_housing_interior_frames.gd`** (pinned in
  `[untriaged]`; needs a renderer): 12 passed, 0 failed; 1280 x 720 A/B frames
  of the real hall interior with the 7 mounted decorations (`interior_front`
  ink 3.48 %, `interior_back` 13.88 %) and the cottage front HouseDoor
  (`door_front` 2.27 %).
