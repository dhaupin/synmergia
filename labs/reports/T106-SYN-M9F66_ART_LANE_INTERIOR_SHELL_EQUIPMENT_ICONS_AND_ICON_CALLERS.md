# T106-SYN-M9F66 -- art lane wave 6: equipment icon waves 2-4 (187 icons), interior shells, icon callers, Titles pane screenshot

Task key: `T106-SYN-M9F66`. Allocated offline with
`task_ids.py next --lane SYN --offline`, then checked free in `labs/TASKS.md`,
`labs/reports/`, `artifacts/`, `origin/cairn` at `7afadff0` and the open PR
list (#398 claims `T104-SYN-PB802`; dependabot #382-#384 claim none) before
the push. Sixth art-lane wave after
[T105-SYN-H33YF](./T105-SYN-H33YF_ART_LANE_INTERIOR_FURNISHINGS_AND_EQUIPMENT_ICONS.md):
it takes the follow-up bill in the order the user ranked it.

## 1. Equipment icon waves 2-4: 187 painted icons

Survey of the records after wave 1 (counted with `git show HEAD:...` on the
three data folders): 187 equipment records still shared a placeholder icon --
70 weapons over 7 shared icons (`bow_long` 15, `sword_iron` 14, `dagger_iron`
11, `halberd_mythril` 8, `axe_iron` 8, `shield_haven_wall` 7, `spear_iron`
7), 78 armors over 10 shared icons (`armor_golden_scale` 16,
`armor_iron_mail` 15, `armor_leather_chest` 13, `armor_starmetal_bulwark`
12, `armor_mythril_wardmail` 8, `armor_leather_helm` 4,
`armor_leather_gloves` 3, `armor_leather_legs` 3, `armor_leather_boots` 2,
`shield_haven_wall` 2) and 39 accessories over 8 shared icons
(`ring_first_light` 9, `cloak_wanderer` 7, `belt_reclaimer` 6,
`ring_golden_signet` 5, `necklace_haven_pearl` 4, `necklace_paleshard_ward`
3, `ring_starbinder` 3, `necklace_pearl_sigil` 2). The other 51 equipment
records already had an icon of their own (35 wave-1 weapons, 1 armor, 12
accessories and the 3 single-record weapons estoc, skysplitter, bow_wood).

- `scripts/icon_art.py` SPECS 562 -> 749: `items/wep_<record>` (70),
  `items/arm_<record>` (78), `items/acc_<record>` (39). One painted icon per
  record, 64 px RGBA.
- Painted from the same style reference sheet
  (`artifacts/art_work/icons/style_ref_sheet.png`) as twelve 4 x 4 sheets of
  16 subjects (the last sheet 4 x 3 with 11), raw renders kept in
  `artifacts/art_work/icons/raw_sheets/t106_s01..s12.jpg`: s01 class set and
  recruit pairs, s02 iron/copper/silver base weapons, s03 bows, wristguards
  and the first starmetal set, s04 skyforged/sunforged/zenithforged set,
  s05 the starmetal master set and the first armors, s06-s10 armors
  (leather/iron/mythril/skyforged/starmetal/sunforged/zenithforged cloth,
  leather and mail, belts and bracelets), s11-s12 cloaks, necklaces and rings.
- Imported with `icon_art.py --import-sheet --cols 4`, cut with `--cut`,
  reviewed on four contact sheets (`review_w1..w4.png`,
  `labs/reports/T106-SYN-M9F66-icons-equipment_{a,b,c,d}.png`).
- **What the reviews caught and fixed.** 14 cells were wrong or cut badly and
  were repainted on one 4 x 4 fix sheet (`t106_fix1.jpg`), then the two
  white-crystal items were repainted on their own:
  - "maul" was read as a dome or drum on four weapons (`wep_guardian_maul`,
    `wep_starmetal_maul_high`, `wep_skyforged_maul_high`,
    `wep_zenithforged_maul_high`); the wording is now "two-handed war hammer".
  - `wep_silver_sword_high` became an ice axe; `wep_iron_wristguard` became a
    leather pouch; `acc_bracelet_sunforged` became an oval plaque.
  - sheet s07 dropped four middle cells (silver chestguard, silver-scaled
    leggings, skyforged boots, skyforged chestguard); the other twelve cells
    were imported and the four missing icons joined the fix sheet. It also
    drew a chest plate for `arm_starmetal_pauldrons_high`; the redraw is a
    starmetal chest with layered shoulder plates (closest reading).
  - `acc_necklace_paleshard_ward` and `acc_necklace_sinew` lost their pale
    bodies to the white-key cut; the redraws carry a dark ink outline and
    deeper colour. The first `acc_necklace_sinew` fix still left a white disc
    inside the closed cord loop (an enclosed region is not background to the
    border flood fill), so it was painted again as an open U-shaped cord.
  - Fix sheet cells were sliced by hand (the sheet came back with 16 filled
    cells for 14 requested, two duplicates) and imported with `--import`;
    the single `acc_necklace_sinew` redo used `--import`.
- `icon_art.py --check`: **749 listed, 0 still flat, 0 bad**. Archive and
  manifest grew 561 -> **748** webp / rows (the same single-entry gap as
  before this wave).
- Wired 187 `icon_path` fields in `game/data/{weapons,armors,accessories}/`:
  - weapons **108 records, 108 distinct icons** (was 45)
  - armors **79 records, 79 distinct icons** (was 11)
  - accessories **51 records, 51 distinct icons** (was 20)
  - no equipment record shares an icon with another record.

## 2. House interior shells (sculta models)

`HousingService._build_interior_node` drew the room from flat-coloured
`BoxMesh` pieces (floor slab, four walls with the front door gap, lintel,
ceiling) with the collider boxes on the same nodes. The shells are now
authored sculta models; the placement and collision law is unchanged.

- Three sculta sources `game/data/art/src/interior_<tier>/interior_<tier>.sculta`
  -> `game/data/models/props/interior_<tier>.glb` + `.tres` (PROP
  `ModelData`, source/generator/license recorded, 9 PBR materials each):
  - `interior_claim` 43 parts, 516 triangles, 94 KB GLB (room 3.6 x 3.6 x 2.0)
  - `interior_cottage` 51 parts, 612 triangles, 111 KB GLB (5.6 x 5.6 x 3.0)
  - `interior_hall` 56 parts, 672 triangles, 121 KB GLB (7.6 x 6.6 x 4.5)
- Look from inside: plank floor boards over a subfloor (1.2 cm gaps, floor
  top exactly y = 0), two-tone timber wainscot flush on the inner wall faces
  with baseboard and chair rail, cream plaster recessed 6 cm above it, timber
  corner posts, a framed doorway (posts, lintel beam, plaster above the door
  for cottage/hall; the claim's 2.0 m door reaches the ceiling) and a ceiling
  slab at `wall_h` with 4 / 6 / 7 beams dropping 10 cm.
- Wiring: `HouseData.interior_model_path` (new export with a doc comment) is
  set in `data/houses/house_{claim,cottage,hall}.tres`.
  `_build_interior_node` mounts the GLB folded per material as `ModelRoot`
  through `_mount_model_from_path` and keeps the old `piece_0..n`
  `StaticBody3D` boxes as `BoxShape3D` collision only (7 pieces claim, 8
  cottage/hall) with no mesh. An empty or missing path rebuilds the old
  coloured boxes (fallback). `interior_origin`, `interior_clear_half`,
  `_interior_half_extent`, `_spot_fits`, `_build_furnishing_node` and the
  `ExitDoor` placement are untouched.
- `probe_housing_models.gd` 116 -> **170 checks** (new section F: folded
  mesh count, floor top on y = 0 over a 5 x 5 grid and the subfloor in the
  gaps, inner wall faces on +/- half, plaster outer plane at half + 0.2,
  room air box free of geometry, ceiling underside at `wall_h` and top at
  `wall_h` + 0.2, beam count 4/6/7, doorway gap clear on a 3 x 3 grid, door
  frame posts flank the gap, lintel present or absent by tier, exit door
  position, collision law, and the empty-path fallback).
- Registry: `game/data/models/README.md` rows for `interior_claim`,
  `interior_cottage`, `interior_hall`; `test_model_lod.gd` registry count
  101 -> 104 (the companion count edit); `test_model_lod` 401/0.
- `src/data/godot_data.json` regenerated (`npx -y tsx scripts/sync_godot_data.ts`):
  models 104, houses 3, 53 lines added.

## 3. Icon callers in the UI

- **Equip dialog rows (`title_ui.gd`).** `_build_equip_dialog` now opens with
  an `EquipTitleRow`: `EquipTitleIcon` (32 x 32 `TextureRect`, hidden when
  the title has no resolvable icon) beside `EquipForms` ("Prefix and suffix
  title" / "Prefix title" / "Suffix title"). The two action buttons
  `EquipPrefixAction` / `EquipSuffixAction` carry the title's own icon as the
  Button `icon`, `expand_icon = false`, `icon_max_width = 24` (the same
  24 px rung as the pane's slot icons); a formless, icon-less title keeps
  `NoForms` and no action icon. `test_titles_panel.gd` 58 -> **62 checks**.
- **Titles list gutter (look fix from the screenshot).** The first real frame
  of the pane showed the right end of every green Equip button clipped under
  the vertical scrollbar: the scroll body filled the full 488 px and the
  bar lane (14 px) sat on its right edge (measured: button right edge 884,
  bar lane 870..884). The list now sits in a `TitlesListGutter`
  `MarginContainer` with `margin_right = SCROLLBAR_WIDTH (14) + space("xs")
  (6)` -- the same gutter law `market_ui.gd`, `quest_ui.gd`,
  `skill_academy_ui.gd`, `report_dialog.gd`, `voting_ui.gd` and
  `character_panel.gd` use. After the fix the Equip button right edge is
  866 and the bar lane starts at 870.
- **NPC icon caller (`dialog_ui.gd`).** `IconResolver.get_npc_icon(npc)` had
  no caller; all 20 `data/npc/*.tres` records carry `icon_path` and
  `game/icons/npcs/` holds 40 files. `DialogUI` now has a `SpeakerIcon`
  (32 x 32 `TextureRect`, first child of `SpeakerRow` beside the name) filled
  through `IconResolver.get_npc_icon` from the record of `_current_npc`.
  An empty id or missing record hides the icon (never the default
  placeholder) and shows the `PortraitBadge` monogram again; when the icon
  shows, the monogram hides. `test_dialog_modal_panel.gd` 74 -> **78 checks**.
- **Sign icon caller (`sky_almanac_ui.gd`).** `SignProfile.icon_path` (3
  records in `data/signs/`, icons in `game/icons/signs/`) had no UI caller.
  The lore block is now `LoreRow`: `SignIcon` (48 x 48 `TextureRect` from
  `IconResolver.try_icon(sign.icon_path)`, hidden when the sign is null or
  has no icon) beside `LoreText` with `SignName` (gold caption) and
  `LoreLabel`. `test_sky_almanac_panel.gd` 26 -> **28 checks**.

## 4. Frames and screenshots (viewed)

**`probe_titles_panel_frames.gd` (new, pinned `[untriaged]` in
`scripts/testsets.conf`): 20 passed, 0 failed.** The real Titles pane on the
window theme over a dark backdrop at 1280 x 720, Vulkan llvmpipe under Xvfb
(`artifacts/art_work/t106/run_titles_frames.sh`), an A/B ink delta per frame.

- `labs/reports/T106-SYN-M9F66-titles-pane.png` -- five unlocked titles, the
  worn prefix Explorer and suffix Bloodletter: the preview line reads
  "[The Explorer] PlayerName, the bloodletter", the Prefix and Suffix boxes
  lead with their 24 px icons, and the Unlocked Titles list shows the 32 px
  painted icons beside Explorer, Bloodletter, Collector and the green Equip
  buttons, fully inside the list with the scrollbar in its own lane. Icons
  draw 1.61 % of sampled pixels.
- `labs/reports/T106-SYN-M9F66-titles-equip-dialog.png` -- the Equip dialog
  for Explorer: title "Explorer", description "Visit 10 zones", the 32 px
  icon with "Prefix and suffix title", and "Equip as Prefix" / "Equip as
  Suffix" each carrying the icon at 24 px. Icons draw 3.26 %.
- The first run failed 3 checks because two title ids in the probe's list did
  not exist (`elite_hunter`, `guild`); the list is now `explorer`,
  `first_blood`, `collector`, `guild_founder`, `slayer`. A zoomed crop of the
  first frame is how the scrollbar clip was measured.

**`probe_housing_interior_frames.gd` (T105, re-run on the shells): 12 passed,
0 failed.**

- `labs/reports/T106-SYN-M9F66-interior-front.png` ink 3.39 % -- the hall
  room from the back-left corner: plank floor, wainscot boards with chair
  rail and baseboard, cream plaster, corner post, beams across the ceiling,
  framed exit door, chair, coat rack with coat, potted megaseed, lantern post.
- `labs/reports/T106-SYN-M9F66-interior-back.png` ink 13.65 % -- from the
  front-right corner: bookshelf with books, stone fireplace with flames,
  plank bed with pillow and blanket, chair, lantern post, megaseed, lit by
  the three warm stage lamps.
- `labs/reports/T106-SYN-M9F66-door-front.png` ink 2.27 % -- the cottage
  front with its dark timber HouseDoor, unchanged by the shell work.
- No face is culled from inside. One pre-existing look fact: the hall front
  frame shows the 0.9 m ExitDoor panel inside the 1.6 m door gap, so the
  outside stage shows past its edges beside the frame (HouseDoor panel size
  vs `door_width`, unchanged by this wave).

**Icon review sheets viewed:** `T106-SYN-M9F66-icons-equipment_a..d.png`
(168 cut icons, 48 per sheet, labels under each tile),
`T106-SYN-M9F66-icons-fix.png` (the 14 fix-sheet icons after cut) and the
raw sheet renders s01-s12 and fix1. Every cell was read for subject match.

## 5. Checks

| Check | Result |
|---|---|
| `icon_art.py --check` | 749 listed, 0 still flat, 0 bad |
| `probe_housing_models` | 170 passed, 0 failed |
| `probe_housing_interior_frames` (Xvfb) | 12 passed, 0 failed |
| `probe_titles_panel_frames` (Xvfb) | 20 passed, 0 failed |
| `test_housing_door_furnishings` | 41 passed, 0 failed |
| `test_housing_plot` | 63/63 |
| `test_housing_persistence` | 17 passed, 0 failed |
| `probe_placeable_stations` | 25 PASS lines, rc 0 |
| `test_titles_panel` | 62 passed, 0 failed |
| `test_dialog_modal_panel` | 78 passed, 0 failed |
| `test_sky_almanac_panel` | 28/28 |
| `test_dialogue_ui_flow` | 7 passed, 0 failed |
| `test_dialogue_npc_attribution` | 4 passed, 0 failed |
| `test_settings_title_ferry_pass13` | 49 passed, 0 failed |
| `test_title_color_law` | 39 passed, 0 failed |
| `test_ui_theme` | 227 passed, 0 failed |
| `test_chrome_no_overlap` | 123 passed, 0 failed |
| `test_panel_tab_ring` | 8 passed, 0 failed |
| `test_panel_settings_wire` | 28 passed, 0 failed |
| `test_icon_paths` | 21 passed, 0 failed |
| `test_data_naming_lint` | 79 passed, 0 failed |
| `test_item_catalog` | 13 passed, 0 failed |
| `test_model_lod` | 401 passed, 0 failed |
| `test_parse_check` | 1425 compiled, 1 baselined, 0 broken |
| `godot --headless --path game --import` | rc 0 |
| `task_ids.py check` / `check_docs_links.py` / `--lint-sets` | OK |

## 6. Left for a follow-up

- The sculta gear rest-pose float (14 gear models stand ahead of the body at
  rest) is NOT touched: the offset is in the player bodies' rest pose, built
  by the Blender generator, and Blender stalls in its loader in this sandbox
  (see `labs/art-tooling.md` section 3). It cannot be fixed from the sculta
  side without moving every gear item against the hand bone.
- Issues #193 and #194 remain stale (32 enemy GLBs for 32 enemy records; 6
  player bodies for 3 species). The user asked to be reminded, not to close
  them from this lane.
- The Titles list at the 516 px pane shows two and a half rows at a time
  (121 px list height); it scrolls correctly but the pane height is set by
  its content minimum, not by the screen.
- The 3 functional stations and 4 house exteriors keep their T101/T105 look;
  the interior shells have no LOD chain (single level, room-sized).
- Equipment icons painted for material tiers share a family look by design
  (for example the seven zenithforged pieces carry the white-gold and
  star-silver palette); one icon (`arm_starmetal_pauldrons_high`) reads as a
  chest plate with layered pauldrons rather than pauldrons alone.
