# Icon art workflow -- the 67 flat placeholders to painted Gemini-style icons

Task key: T073-SYN-3E35F (art lane).

The Gemini icon drop painted `game/icons/` and `game/ui/icons/` in one
hand-painted style: thick dark ink outline, chunky bold silhouette, saturated
colours, smooth painterly shading, transparent ground, 64 / 96 / 128 px.
67 icons under `game/icons/` were never painted: they are still the 32 px flat
silhouettes `scripts/gen_icons.py` minted (8-15 opaque colours on an opaque
dark tile, circle/diamond/square). This workflow replaces those 67 pixels only;
paths, names and data (`icon_path` in the `.tres` files) do not change.

## Inventory (67)

| Family | Count | Target size | Notes |
|---|---|---|---|
| `achievements/` | 25 | 64 | none painted yet |
| `furnishings/` | 11 | 64 | none painted yet (houses are 96) |
| `items/` | 16 | 64 | matches the 32 painted items (64) |
| `quests/` | 12 | 64 | none painted yet |
| `enemies/` | 1 | 64 | `slime` |
| `events/` | 1 | 64 | `xp_weekend` |
| `vehicles/` | 1 | 96 | `ferry`, like mounts / portals / houses (96) |

The full list with title, visual subject and size is `SPECS` in
`scripts/icon_art.py` (one place; `--list` prints it).

## Tools and files

- `scripts/icon_art.py` -- the workflow driver (Pillow only; run with
  `~/.venvs/art/bin/python`). Commands: `--style-sheet`, `--list [--pending]
  [--prompt]`, `--import ID RAW.jpg [--url URL]`, `--cut [--only ID...]
  [--force]`, `--review OUT.png`, `--check`.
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
   -> labelled sheet of all 67. Look for: more than one object, a cropped
   subject, a dark or coloured background, any letter/watermark, a thin or
   broken outline, or a subject that misses the canon name. Regenerate those
   with a sharper subject line (step 2-4 with `--force`).
6. **Gate**: `scripts/icon_art.py --check` exits non-zero while any of the 67
   is flat (< 100 opaque colours), missing, or the wrong size. Then
   `godot --headless --path game --import` and
   `sh scripts/godot_test_runner.sh test_icon_paths` (every named icon exists,
   carries ink, resolves).

## Status (work in progress)

- **56 of 67 painted and cut** (2026-12-22): all 25 achievements, all 11
  furnishings, all 16 items, 1 enemy (`slime`), 1 event (`xp_weekend`),
  1 vehicle (`ferry`), 1 quest (`arena_trial`). Archived 512 px WebP +
  `manifest.json` under `game/data/art/src/icons/`.
- **11 still flat:** the quest icons `awakening`, `deep_toll`,
  `gloomwood_ledger` (file `gloamwood_ledger`), `herb`, `pearl_dive`,
  `sentinel_wake`, `tide_salvage`, `tideline`, `waypoint`, `wolf_hunt`,
  `wreck` -- the workspace image tool hit its rate limit ("image generation
  is very busy / limit reached") and they wait for the next window.
- **To regenerate:** `items/breather_reed` came out as a green axe shape
  rather than a reed pipe; the subject line in `SPECS` is sharpened and the
  icon needs one more render (`--force` on `--cut`).
- Resume: `scripts/icon_art.py --list --pending`, render each with
  `cloud_image_link` of the style sheet as `image_url`, import, cut, review,
  check.

## Rules

- One object per icon, centred, three-quarter view, fills ~90 % of the frame.
- Thick dark ink outline; saturated colour; painted shading. No text, no
  frame, no drop shadow, no outer glow.
- White background in the render is a hard requirement: the cut depends on it.
- Do not change icon ids, paths, or target sizes without updating `SPECS`.
- The flat generator (`scripts/gen_icons.py`) stays as the path law for any
  NEW icon name; a painted icon is never overwritten by it (`--force` only).
