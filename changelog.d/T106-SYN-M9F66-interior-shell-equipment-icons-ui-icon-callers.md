### Added

- **Equipment icon waves 2-4: 187 painted icons (T106-SYN-M9F66).**
  `scripts/icon_art.py` SPECS 562 -> 749: the remaining 70 weapon, 78 armor
  and 39 accessory records that still shared a placeholder icon (`sword_iron`,
  `axe_iron`, `bow_long`, `armor_iron_mail`, `armor_golden_scale`,
  `ring_first_light`, `cloak_wanderer`, ...). Painted on twelve 4 x 4
  white-ground sheets from the style reference sheet plus a 14-icon fix
  sheet and one single redo, cut with `icon_art.py --cut` to 64 px RGBA.
  `icon_art.py --check`: 749 listed, 0 still flat, 0 bad; archive and
  manifest 561 -> 748. Every equipment record now names its own icon:
  weapons 108 records / 108 distinct icons, armors 79 / 79, accessories
  51 / 51.
- **Authored interior shells for the three house tiers (T106-SYN-M9F66).**
  New sculta models `interior_claim` (43 parts, 516 tris), `interior_cottage`
  (51 parts, 612 tris) and `interior_hall` (56 parts, 672 tris) in
  `data/models/props/` with sources under `data/art/src/interior_<tier>/`:
  plank floor, timber wainscot with baseboard and chair rail, cream plaster,
  corner posts, framed doorway and beamed ceiling, viewed from inside. New
  `HouseData.interior_model_path` names the GLB in the three
  `data/houses/house_<tier>.tres`; `HousingService._build_interior_node`
  mounts it folded per material as `ModelRoot` and keeps the `piece_0..n`
  `StaticBody3D` boxes as collision only. An empty path rebuilds the old
  coloured boxes. `probe_housing_models` 116 -> 170 checks (section F);
  `test_model_lod` registry 101 -> 104.
- **Icons in the Titles Equip dialog and the Titles list scrollbar gutter
  (T106-SYN-M9F66).** `title_ui.gd`: `EquipTitleRow` with the 32 px
  `EquipTitleIcon` and `EquipForms`; the `EquipPrefixAction` /
  `EquipSuffixAction` buttons carry the title's icon capped at 24 px. The
  Titles list sits in `TitlesListGutter` (right margin 14 + 6 px) so the rows
  clear the vertical scrollbar lane (Equip button right edge 884 -> 866 vs bar
  lane 870..884 on the frame). `test_titles_panel` 58 -> 62 checks.
- **NPC and sign icon callers (T106-SYN-M9F66).** `DialogUI` gains a 32 px
  `SpeakerIcon` (first child of `SpeakerRow`) filled through
  `IconResolver.get_npc_icon` for the current NPC record, hidden for an
  unknown or empty NPC (the `PortraitBadge` monogram returns). The sky
  almanac lore block is a `LoreRow` with a 48 px `SignIcon` from
  `SignProfile.icon_path` beside `SignName` and `LoreLabel`.
  `test_dialog_modal_panel` 74 -> 78 checks; `test_sky_almanac_panel` 26 -> 28.
- **Pixel receipt `game/tests/probe_titles_panel_frames.gd`** (pinned
  `[untriaged]` in `scripts/testsets.conf`): 20 passed, 0 failed; 1280 x 720
  A/B frames under Vulkan llvmpipe + Xvfb: `titles_pane` (5 unlocked titles,
  worn prefix and suffix, 32 px row icons, 24 px slot icons; ink 1.61 %) and
  `titles_equip_dialog` (32 px head icon, 24 px action icons; ink 3.26 %).
  Report: `labs/reports/T106-SYN-M9F66_ART_LANE_INTERIOR_SHELL_EQUIPMENT_ICONS_AND_ICON_CALLERS.md`.
