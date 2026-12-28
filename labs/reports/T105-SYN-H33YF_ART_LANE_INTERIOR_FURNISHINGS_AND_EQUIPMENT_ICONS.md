# T105-SYN-H33YF -- art lane wave 5: interior furnishing models, equipment icon wave 1, title row icons, interior look frames

Task key: `T105-SYN-H33YF`. It was first allocated offline as
`T104-SYN-W4EK6` (free then in `labs/TASKS.md`, `labs/reports/`,
`artifacts/`, `origin/cairn` and the open PR list); before the push
`origin/cairn` merged PR #397, which took the `T104-SYN` base as
`T104-SYN-5NR9H`. The branch merged `origin/cairn` (no conflicts), and the
checker's rule -- one key per `T<number>-<lane>` base
(`duplicate task base T104-SYN`) -- renumbered this task to
`T105-SYN-H33YF` (`task_ids.py next --lane SYN --offline`): the report, the
PNGs, the changelog, the probe comment, the `testsets.conf` pin and the task
section follow. Only this lane's files were renamed. Fifth art-lane wave after
[T102-SYN-PG07M](./T102-SYN-PG07M_ART_LANE_GEAR_AND_RECORD_ICONS.md): it
takes the next gaps measured from the records and from T100/T101/T102's own
limit lists.

## 1. What was missing (survey after T102)

- **Interior decorations were boxes (housing look fix).** T100 added
  decorative Hearth Kit placement inside a house interior, but
  `HousingService._build_furnishing_node` drew one `BoxMesh` of the item's
  `furnishing_size` and `color` for every placed decoration. All 7
  decorative items (bookshelf, coat rack, stone fireplace, lantern post,
  plank bed, potted megaseed, wooden chair) already carry a sculta GLB in
  their `model_path`; T101 had only mounted the 4 functional stations (yard
  row). T100 also recorded that no frame of the door, the interior or the
  furnishing boxes was ever viewed.
- **Title icons were painted but never shown (icon look fix).** T102 wired
  `TitleData.icon_path` for 28 titles and painted the PNGs, but
  `game/ui/components/title_ui.gd` rows were text + Worn badge + Equip
  button, and the equipped Prefix/Suffix boxes were text only.
- **Equipment icons: one icon for 35 weapons (icon wave 1).** Of 108 weapon
  records, 11 distinct icons were used; 35 records (23 staves, 10 wands, 2
  relics) all pointed at `staff_walnut.png`. `item_brass_fitting` was the
  last item still pointing at the `sealed_crate.png` placeholder (the sealed
  crate itself is a crate and keeps it). Armors: 79 records over 11 icons.
  Accessories: 51 records over 20 icons.
- **Stale issues re-checked.** GitHub #193 ("25 enemies ship with no GLB"):
  `data/models/enemies/` holds 32 enemy GLBs for the 32 enemy records and
  every enemy record names its `model_id`. GitHub #194 ("the player has no
  body model"): 6 player bodies exist (3 species x 2 presentations). #195 is
  the model-import tooling script. None of them is an open art gap.

## 2. The change

### 2.1 Interior furnishing nodes mount their authored prop (housing look fix)

`game/core/services/housing_service.gd`, `_build_furnishing_node` only (two
subagents ran the two code pieces of this batch in parallel: this one, and
the title icons below). The collider (`BoxShape3D` of the item's
`furnishing_size`, centred on the node origin) is unchanged, so
`_spot_fits` / `out_of_bounds` and collision behave as before. After the
collider, the node reads `item.model_path` and mounts the GLB through the
existing `_mount_model_from_path` (sculta GLB instantiated and folded per
material by `DressMerge.merge_imported` into a `ModelRoot` child); the
`ModelRoot` is offset to local `y = -size.y * 0.5` because the node origin is
the collider centre (the room floor is at local `-half_height`) and the
authored props sit on `y = 0`. When a model mounted, no `BoxMesh` is added;
when no model resolves the old box + item colour fallback stays verbatim.
Node name, group `placed_furnishings`, metas and `_sync_furnishings` are
untouched.

| decorative id | provides_function | furnishing_size | GLB parts | folded meshes | folded bounds W x H x D (m) |
|---|---|---|---|---|---|
| `furn_bookshelf` | lore_library | 2 x 3 x 1 | 28 | 9 | 1.50 x 2.00 x 0.40 |
| `furn_coat_rack` | - | 1 x 2 x 1 | 10 | 7 | 0.83 x 1.73 x 0.82 |
| `furn_fireplace_stone` | ambient_light | 3 x 2 x 1 | 12 | 7 | 1.90 x 2.00 x 0.72 |
| `furn_lantern_post` | ambient_light | 1 x 3 x 1 | 7 | 5 | 0.77 x 1.92 x 0.38 |
| `furn_plank_bed` | home_bind | 2 x 1 x 3 | 12 | 6 | 1.88 x 0.85 x 0.92 |
| `furn_potted_megaseed` | - | 1 x 1 x 1 | 13 | 8 | 0.79 x 1.13 x 0.79 |
| `furn_wooden_chair` | - | 1 x 1 x 1 | 13 | 3 | 0.50 x 0.96 x 0.48 |

95 source parts fold to 45 meshes (one per material). Two authored data facts
were measured and pinned (not mount defects): `furn_lantern_post`'s bracket
arm reaches 0.08 m past the +X side of its 1 m box (x -0.19..0.58), and
`furn_potted_megaseed`'s leaves stand 0.13 m above its 1 m box. Both mount at
authored scale with the base on the floor.

`game/tests/probe_housing_models.gd` grew 65 -> 116 checks with new section E
before `_finish()`: for each of the 7 decorative items the real
`_build_furnishing_node` node has a folded `ModelRoot` (one mesh per
material, `merged_from` sums to the raw part count), no stray `BoxMesh`, a
collider equal to the item's `furnishing_size` centred on the node, the model
base on the room floor (`min y` = `-half_height` within 0.05 m) at the pinned
bounds, a footprint inside the collider (with the 0.08 m arm allowance for
the lantern post), and keeps group / metas / `half_height` position. Fallback
leg: `item_brass_fitting` (an Item record with empty `model_path`) builds no
`ModelRoot`, one `BoxMesh` and one collider box, both 1 m (the Item schema
defaults `furnishing_size` to `Vector3.ONE`, so a bare item falls back to a
1 m cube, not the old 0.8 m default of a null item).

### 2.2 Equipment icon wave 1: 36 painted icons

`scripts/icon_art.py` SPECS 526 -> 562:

- **35 weapon records** `items/wep_<record_id>` for the 35 staff / wand /
  relic records that shared `icon_path = res://icons/items/staff_walnut.png`:
  23 `weapon_type 7` staves (`wep_cleric_staff_starter`, `wep_cleric_staff`,
  `wep_overclocker_staff_starter`, `wep_overclocker_staff`,
  `wep_psion_staff_starter`, `wep_psion_staff`, `wep_rune_staff_starter`,
  `wep_rune_staff`, `wep_shaman_staff_starter`, `wep_shaman_staff`,
  `wep_sorcerer_staff_starter`, `wep_sorcerer_staff`,
  `wep_temporalist_staff_starter`, `wep_temporalist_staff`,
  `wep_walnut_staff`, `wep_zenithforged_staff_high`,
  `wep_starmetal_master_cleric`, `wep_starmetal_master_overclocker`,
  `wep_starmetal_master_psion`, `wep_starmetal_master_rune`,
  `wep_starmetal_master_shaman`, `wep_starmetal_master_sorcerer`,
  `wep_starmetal_master_temporalist`), 10 `weapon_type 8` wands
  (`wep_conduit_wand_starter`, `wep_conduit_wand`,
  `wep_seer_wand_starter`, `wep_seer_wand`, `wep_willow_wand`,
  `wep_mythril_wand_high`, `wep_sunforged_wand_high`,
  `wep_zenithforged_wand_high`, `wep_starmetal_master_conduit`,
  `wep_starmetal_master_seer`) and 2 `weapon_type 13` relics
  (`wep_oak_reliquary`, `wep_grand_reliquary`).
- **1 item** `items/item_brass_fitting` (a square brass fitting block with a
  bolt hole and a filed flat edge).

Three 4 x 3 white-ground sheets of 12 icons were painted with the image tool
from the regenerated style reference sheet
(`artifacts/art_work/icons/style_ref_sheet.png`, `icon_art.py --style-sheet`),
saved as `artifacts/art_work/icons/raw_sheets/t104_{staffs_a,staffs_b,wands_reliquary}.jpg`,
imported with `--import-sheet --cols 4`, cut with `--cut --only` (64 px
RGBA), and reviewed on two contact sheets (`review_t104_a.png`,
`review_t104_b.png`). Every cell was its own icon (12 filled cells per
sheet, no merged or empty cells); the second sheet carries the eleven
remaining staves, the three starmetal master staves already on the first
sheet's pattern, `item_brass_fitting` and the brass reliquary pair on the
third.

`icon_art.py --check`: 562 listed, 0 still flat, 0 bad. Archive
`game/data/art/src/icons/*.webp` 525 -> 561 files; `manifest.json` gains the
36 rows. Wiring (scratch `artifacts/art_work/t104/wire_icons.py`): the 35
`wep_*.tres` records get `icon_path = res://icons/items/<record_id>.png`,
`item_brass_fitting.tres` gets `res://icons/items/item_brass_fitting.png`.
Result: weapons 108 records / 11 distinct icons -> 45 distinct icons; 0
records anywhere use `staff_walnut.png` (the PNG stays in SPECS and the
archive as a pack asset); the only record still on `sealed_crate.png` is
`item_sealed_crate.tres`.

### 2.3 Title icons in the Titles pane

`game/ui/components/title_ui.gd`:

- `_make_title_row` adds a 32 x 32 `TextureRect` named `TitleIcon` as the
  first child of every `TitleRow_<id>`, `EXPAND_IGNORE_SIZE` +
  `STRETCH_KEEP_ASPECT_CENTERED`, mouse filter ignore, drawing
  `IconResolver.try_icon(title.icon_path)`; hidden when the path is empty or
  the texture is null.
- `_create_slot_box` wraps the value label in a `PrefixValueRow` /
  `SuffixValueRow` HBox and adds a 24 px `PrefixIcon` / `SuffixIcon` beside
  it; `_show_slot` sets it to the worn title's icon and shows it, and clears
  and hides it when the slot is empty. The slot icon is 24 px, not the row
  icon's 32 px: at 32 px the value row grew by 10 px and the Titles content
  minimum reached 419 px against the 800 x 450 floor's 92% clamp of 414 px
  (CI `godot (g1)` red on `test_settings_title_ferry_pass13`); at 24 px the
  row keeps the value label's own height and the test's content minimum reads
  (408, 385) against (736, 414). `PrefixLabel` / `SuffixLabel` keep
  their names, font rung and ellipsis behaviour; the Equip dialog rows stay
  text-only.

`game/tests/test_titles_panel.gd` gains 4 checks (54 -> 58): the Explorer
row's `TitleIcon` is the first child, visible, non-interactive, 32 px, and
carries the exact `res://icons/titles/explorer.png` texture; the prefix slot
shows `PrefixIcon` with the same texture beside `PrefixLabel` inside
`PrefixValueRow`; unequip hides and clears it.

### 2.4 Pixel receipt for the interior and the plot door

New `game/tests/probe_housing_interior_frames.gd`, pinned in `[untriaged]`
in `scripts/testsets.conf` (needs a renderer). It builds the real hall
interior through `HousingService._build_interior_node` (`house_hall`), places
all 7 decorative items with the real `_build_furnishing_node` at spots inside
the clear floor, and builds the real cottage front through `_build_house_node`
with its `HouseDoor`. Each frame is an A/B pair (furnishings hidden vs shown;
door hidden vs shown) at 1280 x 720 under Vulkan llvmpipe + Xvfb: **12
passed, 0 failed.**

- `interior_front` (camera at the back-left corner, FOV 75): 7 of 7 placed
  furnishings mount folded models; exit `HouseDoor` rides the room shell; ink
  **3.48 %**.
- `interior_back` (front-right corner toward the back wall, FOV 72): ink
  **13.88 %**.
- `door_front` (cottage front wall, FOV 60): the built house carries its
  `HouseDoor`; ink **2.27 %**.

## 3. Look frames and review sheets (viewed)

- Icon sheets: the 2 review sheets
  `labs/reports/T105-SYN-H33YF-icons-staffs_a.png` and
  `...-icons-staffs_b.png` (18 tiles each, labelled by id) and the 3 raw
  sheets. Every icon is cut clean to its own silhouette, none shows a
  neighbour fragment; starters read lighter and plain (ribbon-bound staff,
  small cog, single feather, tied shard, leaf sprout, small orb), the
  class staves read distinct (sun-disc cleric, gear-and-coil overclocker,
  silver-prong psion crystal, rune-banded runesmith, feathered shaman with
  green orb, iron-claw sorcerer flame, hourglass temporalist, knotted plain
  walnut, winged zenithforged, the seven starmetal master staves with their
  class heads), the wands distinct (copper forked conduit lightning, crescent
  seer void orb, mythril crescent aqua, sunforged sun-disc, winged
  zenithforged, star-metal pronged conduit, star-metal ringed seer iris) and
  the relics (carved oak shrine box with amber gems, golden sunburst with
  chain and emerald core); `item_brass_fitting` is a clean square brass block
  with a bolt hole.
- Rendered frames (`labs/reports/`):
  - `T105-SYN-H33YF-interior-front.png`: the hall room from the back-left
    corner: the exit doorway (pale wall, tan panel, pale frame strips, light
    streaks on the floor), the coat rack (wooden stand with a green coat),
    the lantern post (wooden post with hanging lantern), the potted megaseed
    (yellow bloom and green leaves in a dark planter), the wooden chair; the
    plank bed's red blanket corner at the bottom edge. Floor, walls and
    ceiling are the flat-coloured room shell boxes.
  - `T105-SYN-H33YF-interior-back.png`: the back wall from the front-right:
    bookshelf with coloured books, stone fireplace with grey mantel and
    orange flame cones, plank bed with white pillow and red blanket, wooden
    chair, lantern post with its bright yellow lantern, potted megaseed
    behind the coat rack (green coat on its wooden stand in the right
    foreground). All 7 decorations are grounded on the floor, none floats
    or clips a wall.
  - `T105-SYN-H33YF-door-front.png`: the cottage front wall on grass under
    the daylight stage: the dark timber HouseDoor panel in the doorway with
    its stone threshold, the lit yellow shop window with green flower boxes,
    the teal conduit bollard, the roof edge and chimney. The door reads as a
    closed dark timber panel inside the open doorway.

Stage notes: the first capture pass showed green z-fight stripes on the room
floor because the room floor's top face is at y = 0 and the stage ground
plane is also at y = 0; the probe now lifts the staged interior 5 cm
(`interior.position.y = 0.05`, stage only -- in the game the room floats
400 m above the ground). The interior frames are lit by three shadowless
warm `OmniLight3D` lamps added by the probe (the closed shell blocks the
sun); the real game lighting is not represented.

## 4. Limits and follow-ups

- **Equipment icon waves remain.** After wave 1: weapons 108 records / 45
  icons (shared: `bow_long` 15, `sword_iron` 14, `dagger_iron` 11,
  `halberd_mythril` 8, `axe_iron` 8, `shield_haven_wall` 7, `spear_iron` 7
  and 3 singletons); armors 79 records / 11 icons (`armor_golden_scale` 16,
  `armor_iron_mail` 15, `armor_leather_chest` 13, `armor_starmetal_bulwark`
  12, `armor_mythril_wardmail` 8, ...); accessories 51 records / 20 icons
  (`ring_first_light` 9, `cloak_wanderer` 7, `belt_reclaimer` 6, ...). A
  next wave can take the 15 `bow_long` (bow/crossbow) records or the 16
  `armor_golden_scale` records the same way.
- **Two decorative props overhang their grid box** (authored data, pinned):
  `furn_lantern_post` bracket arm +0.08 m past +X and `furn_potted_megaseed`
  leaves +0.13 m above its 1 m box. Widening `furnishing_size` would move
  the placement law, so the models stay as authored; a follow-up may
  re-author those two sculta sources or adjust the two `furnishing_size`
  values together with the placement tests.
- **The interior shell** is still flat-coloured wall/floor/ceiling boxes
  (T100 code); no authored interior room model exists.
- **Title pane:** the Equip dialog rows stay text-only; `NPCData.icon_path`
  and `SignProfile.icon_path` still have no UI caller; the Titles pane icon
  placement was checked by headless node checks and the rendered frames show
  the in-world look, not the pane on screen.
- The 14 sculta gear models' body rest-pose offset (T102 limit) is untouched:
  the player bodies come from the Blender generator and no Blender session is
  available in this sandbox.
- `staff_walnut.png` is now unused by records but stays in SPECS and the
  archive; the archive grew 525 -> 561 webp.

## 5. Checks run (all passed)

- `probe_housing_models` 116 passed, 0 failed (was 65; section E adds 51).
- `probe_housing_interior_frames` 12 passed, 0 failed under Xvfb + Vulkan
  lavapipe, 1280 x 720.
- `test_housing_door_furnishings` 41 / 0; `test_housing_plot` 63 / 63;
  `probe_placeable_stations` 25 checks passed.
- `test_titles_panel` 58 passed, 0 failed (was 54);
  `test_settings_title_ferry_pass13` 49 passed, 0 failed (was the one red in
  CI `godot (g1)` before the slot icon moved from 32 px to 24 px);
  `test_ui_theme` 227 / 0; `test_parse_check` 1424 compiled, 1 baselined, 0
  broken; `test_panel_tab_ring` 8 / 0; `test_chrome_no_overlap` 123 / 0;
  `test_panel_settings_wire` 28 / 0.
- `test_icon_paths` 21 / 0; `test_data_naming_lint` 79 / 0;
  `test_item_catalog` 13 / 0; `test_model_lod` 401 / 0.
- `godot --headless --path game --import` exit 0.
- `icon_art.py --check`: 562 listed, 0 still flat, 0 bad.
- `sh scripts/godot_test_runner.sh --lint-sets`: OK.
- `python3 scripts/task_ids.py check`: OK. `python3 scripts/check_docs_links.py`:
  OK.
