# Icon art workflow -- flat and missing record icons to painted Gemini-style icons

Task key: T073-SYN-3E35F (art lane).

Services, skills and tactics behind this workflow (and for sculta 3D props):
[`../art-tooling.md`](../art-tooling.md).

The Gemini icon drop painted `game/icons/` and `game/ui/icons/` in one
hand-painted style: thick dark ink outline, chunky bold silhouette, saturated
colours, smooth painterly shading, transparent ground, 64 / 96 / 128 px.
67 icons under `game/icons/` were never painted: they are still the 32 px flat
silhouettes `scripts/gen_icons.py` minted (8-15 opaque colours on an opaque
dark tile, circle/diamond/square). That pass replaced those 67 pixels only;
paths, names and data (`icon_path` in the `.tres` files) did not change.

A later pass (T082, 2026-12-24) added 21 record icons for data records that
shipped with an empty `icon_path` (8 ward tablets, 8 mounts, 4 quests, 1
dungeon portal). `SPECS` now lists 88 ids.

A third pass (T083, 2026-12-24) adds 375 record icons in 4x4 sheets: 31
enemies, 85 status effects (48 buffs, 37 debuffs) and 259 skills. `SPECS` now
lists 463 ids.

## Inventory (67 original + 21 record icons = 88)

| Family | Count | Target size | Notes |
|---|---|---|---|
| `achievements/` | 25 | 64 | original |
| `furnishings/` | 11 | 64 | original (houses are 96) |
| `items/` | 16 + 8 | 64 | 16 original + 8 ward tablets (`tablet_*`) |
| `quests/` | 12 + 4 | 64 | 12 original + `cross_the_cistern`, `intro_core_npcs`, `listen_to_the_deep`, `watch_the_sky` |
| `enemies/` | 1 | 64 | `slime` |
| `events/` | 1 | 64 | `xp_weekend` |
| `vehicles/` | 1 | 96 | `ferry` |
| `mounts/` | 8 | 96 | record icons: `gm_skywarden`, `moonwing_moth`, `pearl_ray`, `reef_glider`, `skyreef_soarer`, `storm_lancer`, `trench_wyrm`, `vesper_whale` |
| `portals/` | 1 | 96 | record icon: `sunken_vault` |

The full list with title, visual subject and size is `SPECS` in
`scripts/icon_art.py` (one place; `--list` prints it).

## Tools and files

- `scripts/icon_art.py` -- the workflow driver (Pillow only; run with
  `~/.venvs/art/bin/python`). Commands: `--style-sheet`, `--list [--pending]
  [--prompt]`, `--import ID RAW.jpg [--url URL]`, `--import-sheet SHEET.png
  --ids ID... [--url URL] [--cols 4]`, `--cut [--only ID...] [--force]`,
  `--review OUT.png [--review-only ID...]`, `--check`.
- `game/data/art/src/icons/` -- provenance archive (tracked): raw render at
  512 px WebP q90 (`<family>__<name>.webp`) + `manifest.json` (id, title,
  subject, prompt, size, source URL).
- `artifacts/art_work/icons/` (untracked) -- `style_ref_sheet.png`, the raw
  1024 px renders (`raw/`), scratch previews.
- `game/icons/<family>/<name>.png` -- the shipped icon (tracked).

## Steps

1. **Style sheet** (once):
   `~/.venvs/art/bin/python scripts/icon_art.py --style-sheet artifacts/art_work/icons/style_ref_sheet.png`
   Builds a 3x2 sheet from six Gemini icons (`items/axe_iron`,
   `currency/concord_sigil`, `status/burn`, `mounts/meadow_pacer`,
   `resources/iron_ore`, `buffs/haste`). Hand its link (`cloud_image_link`) to
   the image tool as `image_url` with every prompt.
2. **Render one icon**: call the image tool (1:1, 1024 px) with
   `prompt_for(id)` from the script. The prompt template is fixed:
   > Use the attached reference sheet ONLY for its art style: hand-painted 2D
   > fantasy game icons with thick dark ink outlines, chunky bold silhouettes,
   > rich saturated colours, smooth painterly shading and crisp small
   > highlights. Draw ONE new icon in exactly that style: `<subject>`. Centred,
   > one standalone object filling most of the square frame, three-quarter
   > view. Flat pure white background (#FFFFFF). No drop shadow, no ground, no
   > outer glow, no frame, no border, no text, no letters, no watermark.
3. **Import**: download the render, then
   `scripts/icon_art.py --import <id> raw.jpg --url <render url>` -> archives the
   512 px WebP and appends the manifest entry.
4. **Cut**: `scripts/icon_art.py --cut [--only <id>]` -> keys out the white
   ground (border flood fill at 26/255 from white, alpha matte on the
   anti-aliased rim, colour un-mixed from white), crops to the silhouette and
   scales it to the family size at 90 % fill (the Gemini icons fill 88-91 %).
   Premultiplied resize, so no halo on any UI background. Idempotent: an
   already-painted icon is skipped unless `--force`.
5. **Review**: `scripts/icon_art.py --review artifacts/art_work/icons/pack_sheet.png`
   -> labelled sheet of all listed ids. Look for: more than one object, a cropped
   subject, a dark or coloured background, any letter/watermark, a thin or
   broken outline, or a subject that misses the canon name. Regenerate those
   with a sharper subject line (step 2-4 with `--force`).
6. **Gate**: `scripts/icon_art.py --check` exits non-zero while any listed id
   is flat (< 100 opaque colours), missing, or the wrong size. Then
   `godot --headless --path game --import` and
   `sh scripts/godot_test_runner.sh test_icon_paths` (every named icon exists,
   carries ink, resolves).

## 4x4 sheets (T083)

One image call paints 16 icons. Ask for a strict 4x4 grid on flat white with
wide gutters, then list the 16 subjects as `Row 1:` .. `Row 4:` (four per
row, read left to right, top to bottom). Commands:

```sh
P=~/.venvs/art/bin/python
$P scripts/icon_art.py --import-sheet sheet_07.png --ids ID1 ... ID16 --url <render url>
$P scripts/icon_art.py --cut --only ID1 ... ID16 --force
$P scripts/icon_art.py --review review_07.png --review-only ID1 ... ID16 --tile 128
```

`--import-sheet` finds the occupied row and column bands, takes filled cells
row-major, archives each cell as a 512 px WebP and stores `sheet`,
`sheet_cell` and `sheet_grid` in the manifest. If a tight sheet yields
fewer row bands than `ceil(ids/cols)`, the tallest band is split at the
quietest row near its middle and the crop trims 2 px at the cut. Look at the
review sheet before wiring data: a wrong-subject sheet is discarded and
rendered again.

## Status (complete)

- **67 of 67 painted and cut** (2026-12-22): all 25 achievements, all 11
  furnishings, all 16 items, all 12 quests, 1 enemy (`slime`), 1 event
  (`xp_weekend`), 1 vehicle (`ferry`). Archived 512 px WebP + `manifest.json`
  under `game/data/art/src/icons/` (67 entries).
- **Regenerated:** `items/breather_reed` (now a hollow reed pipe, not a
  blade); `achievements/kill_streak_10` kept as rendered (red-edged blade,
  reads as "Bloodthirsty").
- **Record icons (2026-12-24, T082-SYN-TKS7H):** 21 of 21 painted and cut
  (8 ward tablets, 8 mounts, 4 quests, `portals/sunken_vault`); archive now
  88 entries. The image tool answered "very busy" / "limit reached" three
  times; retries after the window refilled finished the set.
- **T083-SYN-VT5E9 (2026-12-24): 374 more record icons in 24 sheets.** 31
  enemies, 48 buff icons (45 `buff_*` + 3 `stealth_*`), 36 status icons and
  259 skill icons, cut from 23 4x4 sheets and one 3x2 sheet (sheet 24, 6
  icons). `status/stun` also joined `SPECS` (463 ids) and points at the
  already-painted `game/icons/status/stun.png`, so all 85 status-effect
  records without an `icon_path` now have one. Manifest: 88 -> 462 entries.
  One frost-themed sheet rendered from a recalled prompt was discarded before
  any icon was cut and rendered again from the plan text; the busy window
  needed retries across about 40 minutes. Every kept sheet was viewed on a
  labelled contact sheet before data wiring.
- **Gate (T083):** `scripts/icon_art.py --check` -> `463 listed, 0 still
  flat, 0 bad`, exit 0; `python3 scripts/gen_icons.py --check` -> `584
  referenced, 0 mints, 584 kept, residue 0`; `test_icon_paths` and
  `test_data_naming_lint` pass.
- **Resume for future icons:** add the id to `SPECS`, then
  `scripts/icon_art.py --list --pending`, render with `cloud_image_link` of
  the style sheet as `image_url`, import, cut, review, check.

## Rules

- One object per icon, centred, three-quarter view, fills ~90 % of the frame.
- Thick dark ink outline; saturated colour; painted shading. No text, no
  frame, no drop shadow, no outer glow.
- White background in the render is a hard requirement: the cut depends on it.
- Do not change icon ids, paths, or target sizes without updating `SPECS`.
- The flat generator (`scripts/gen_icons.py`) stays as the path law for any
  NEW icon name; a painted icon is never overwritten by it (`--force` only).
