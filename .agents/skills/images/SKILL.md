---
name: "images"
description: "Create story art and menu art for Synmergia: zone and boss splash stills, service interior backdrops, species/class cards, portraits and key art from the concept sheets. Use when adding or regenerating splash art, interiors, card art or key art."
---

# Images (story and menu art)

Style canon: `labs/art-direction.md`. Tooling record: `labs/art-tooling.md`.
Python for Pillow scripts: `~/.venvs/art/bin/python`.

## Sources (tracked, under the `.gdignore` art tree)

| Path | What |
| --- | --- |
| `game/data/art/src/concept/` | 48 concept-art sheets (WebP) + `manifest.json` + README; source for `scripts/gen_concept_art.py` and the interior crops |
| `game/data/art/src/generated/` | 28 generated story stills + 3 interior crops (WebP) + `manifest.json`; copied there by `scripts/gen_story_art.py` |
| `artifacts/art_work/gen/raw/` | untracked raw renders: `z_<zone_key>.jpg`, `b_<boss_id>.jpg`, `i_<interior_key>.jpg` |

## Render a new still

Host doors first: Freebuff has the built-in image tool (`generate_image`,
keyless); OpenHands has none and needs inference.sh `belt` logged in -- the
check, the commands and what fails without a key are in
`.agents/skills/art-tooling/SKILL.md` sec 1. A prompt is <= 2000 chars with an
optional reference image and aspect ratio.
- **Style lock:** pass a style frame cut from a canon concept sheet as
  `image_url` (`ref_style.jpg`, `ref_devourer.jpg`, `ref_clockwork.jpg`,
  `ref_interior.jpg`) and start the prompt with "Use the attached reference
  sheet ONLY for its art style".
- One clear scene per frame; no text, captions, logos or UI in the image.
- Bursts of 3-4 calls; after ~15-20 renders the tool answers "very busy" /
  "limit reached" -- wait ~10 minutes, retry, never loop tightly.
- Save the raw JPEG to `artifacts/art_work/gen/raw/` with the matching name
  (`z_<zone_key>.jpg`, `b_<boss_id>.jpg`, `i_<interior_key>.jpg`).
- Look at the render before archiving it.

## Cut and archive story art

```sh
~/.venvs/art/bin/python scripts/gen_story_art.py [--review DIR]
```
- Copies raw renders into `game/data/art/src/generated/` as WebP q90 and
  writes `manifest.json` (tracked archive).
- Crops the three canon interior sheets (45 blacksmith, 46 skill academy, 47
  vault) above the caption strip, so no caption words leak in.
- Writes the shipped WebPs under `game/ui/textures/`:
  - `zones/splash_<zone_key>.webp` 1024x576 (zone entry splash)
  - `bosses/splash_<boss_id>.webp` 1280x720 (boss intro splash)
  - `interiors/interior_<key>.webp` 1152x600 (service panel backdrop)
- `--review DIR` writes contact sheets: view them.

## Concept-derived menu art

```sh
~/.venvs/art/bin/python scripts/gen_concept_art.py [--review DIR]
```
Deterministic crops from the 48 sheets (same sheets + boxes -> same bytes):
- `game/ui/textures/species/<species_id>.webp` 600x400 (species cards)
- `game/ui/textures/classes/card_<class_id>.webp` 480x320
- `game/ui/textures/classes/<class_id>.png` 128x128 (HUD portraits)
- `game/ui/textures/menus/keyart_<name>.webp` 1280 wide
Label/title rectangles are masked with the sheet's paper tone (`LABEL_MASKS`)
so no artifact word leaks into an asset. Add or move a box there, rerun,
and inspect with `--review`.

## Gates

- `godot --headless --path game --import`
- `sh scripts/godot_test_runner.sh test_story_splash -j 1` (splash/interior
  lookups and sizing)
- Keep raw renders and review sheets out of git (`artifacts/` is scratch;
  remember it also holds 80 tracked files -- delete only scratch inside it).
