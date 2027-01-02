---
name: "icons"
description: "Paint and ship the flat placeholder icons as hand-painted Gemini-style icons in Synmergia: style reference sheet, fixed prompt, white-ground cutout, provenance archive, contact-sheet review and gates. Use when an icon under game/icons/ is flat, missing, or a new icon id is added."
---

# Icons (painted Gemini-style pack)

Full steps: `labs/prompts/icon_art_workflow.md`. Art tooling record:
`labs/art-tooling.md`. Python: `~/.venvs/art/bin/python` (Pillow).

## State (2026-12-24)

All 67 former placeholders under `game/icons/` are painted: 25 achievements,
11 furnishings, 16 items, 12 quests, `enemies/slime`, `events/xp_weekend`,
`vehicles/ferry`. A later pass added 21 record icons for data records that
shipped with an empty `icon_path`: 8 ward tablets (`items/tablet_*`), 8 mounts
(`mounts/*`), 4 quests (`quests/*`), `portals/sunken_vault`. Archive:
`game/data/art/src/icons/` (88 WebP at 512 px q90 + `manifest.json` with id,
title, subject, prompt, size, source URL). Gate:
`scripts/icon_art.py --check` -> `88 listed, 0 still flat, 0 bad`.

## Files

- `scripts/icon_art.py` -- the workflow driver: `SPECS` (88 ids, titles,
  visual subjects, target sizes 64 px / mounts, portals and ferry 96 px), `--list [--pending]
  [--prompt]`, `--style-sheet OUT.png`, `--import ID RAW.jpg [--url URL]`,
  `--cut [--only ID...] [--force]`, `--review OUT.png`, `--check`.
- `game/data/art/src/icons/` -- provenance archive (`<family>__<name>.webp` +
  `manifest.json`), tracked.
- `game/icons/<family>/<name>.png` -- shipped RGBA icons, tracked.
- `artifacts/art_work/icons/` -- untracked scratch (style sheet, raw renders).
- `scripts/gen_icons.py` -- the old flat generator and the path law for any
  NEW icon name; it never overwrites a painted icon (`--force` only).

## Workflow for a new or pending icon

1. Add the id to `SPECS` in `scripts/icon_art.py`; run
   `~/.venvs/art/bin/python scripts/icon_art.py --list --pending --prompt`.
2. Style sheet (once): `~/.venvs/art/bin/python scripts/icon_art.py
   --style-sheet artifacts/art_work/icons/style_ref_sheet.png`; get its link
   with `cloud_image_link` (Freebuff) or pass the PNG path as the app's
   reference input (`belt`, OpenHands -- see `art-tooling` sec 1).
3. Render 1:1 (1024 px) with whichever image door the host has (Freebuff:
   `generate_image`; OpenHands: `belt app run`, see `art-tooling` sec 1), style
   sheet as the reference. Fixed prompt:
   "Use the attached reference sheet ONLY for its art style: hand-painted 2D
   fantasy game icons with thick dark ink outlines, chunky bold silhouettes,
   rich saturated colours, smooth painterly shading and crisp small
   highlights. Draw ONE new icon in exactly that style: `<subject>`. Centred,
   one standalone object filling most of the square frame, three-quarter
   view. Flat pure white background (#FFFFFF). No drop shadow, no ground, no
   outer glow, no frame, no border, no text, no letters, no watermark."
   Bursts of 3-4 renders; wait ~10 min when the tool says "very busy" or
   "limit reached".
4. Download the JPEG, then
   `scripts/icon_art.py --import <id> raw.jpg --url <render URL>` and
   `scripts/icon_art.py --cut [--only <id>] [--force]`.
   Cutout: border flood fill at 26/255 from white, alpha matte on the rim,
   colour un-mixed from white, premultiplied LANCZOS resize, 90 % fill.
5. Review: `scripts/icon_art.py --review artifacts/art_work/icons/pack_sheet.png`
   and look at it. Re-render anything with more than one object, a cropped
   subject, a coloured/dark ground, text/watermark, a broken outline, or a
   subject that misses the canon name (e.g. `items/breather_reed` first came
   back as an axe -> subject now says "hollow reed pipe ... no blade").
6. Gates (no pipes -- a pipe hides exit codes):
   - `~/.venvs/art/bin/python scripts/icon_art.py --check`
   - `godot --headless --path game --import`
   - `sh scripts/godot_test_runner.sh test_icon_paths -j 1`

## Related icon surfaces

- HUD icons: `scripts/gen_hud_icons.py` mints the white-on-transparent 64x64
  touch/minimap silhouettes; `--check` grades drift; `test_hud_icons`.
- Icon path law: `scripts/gen_icons.py --check`.
