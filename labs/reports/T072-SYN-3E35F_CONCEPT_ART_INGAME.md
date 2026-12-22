# T072-SYN-3E35F -- art lane round 1: concept canon in-repo, card art, menu key art

Task key: T072-SYN-3E35F
Lane: art / graphics / images / models (parallel with the UX, terrain and
performance lanes; no file they own was touched).

## What was wrong

1. **The concept set lived only in a Drive link.** `labs/art-direction.md`
   calls the 48 Gemini sheets "the source of truth", but no sheet was in the
   repo; `game/data/art/src/` was empty. Nothing in the engine read them.
2. **The menus had no art.** The title, login, lobby, character-select and
   loading screens painted a flat gradient (`game/ui/menus/menu_backdrop.gd`).
3. **Species and class cards had no art.** Every species/class was a text
   card; the HUD class badge lookup (`res://ui/textures/classes/<name>.png`)
   had only `default.png`, so every party/target frame drew the fallback badge.

## What changed

### 1. The concept canon is tracked in the repo (`game/data/art/src/concept/`)

- All 48 Drive sheets (`1JwkJ_URFRSbYDOrID5YXLmin4JV9RNzt`) are saved as
  WebP (quality 90, full 1408x768 / 1376x768 resolution), 14 MB total,
  with human-readable names (`27_the_three_species.webp`,
  `32_keyart_coop_trio_convergence_spire.webp`, ...).
- `manifest.json` indexes every sheet: `index`, `file`, `source_id`,
  `source_file`, `title`, `kind` (brand/world/ecosystem/agents/species/
  classes/keyart/interior), `concepts`, `summary`, `width`, `height`, `bytes`.
  Titles were read off each sheet; several brief titles were corrected
  (e.g. 06 is "Arboreal", 09 "Ocean & Aquatic", 34-36 creature names,
  42-47 key art / interiors).
- `README.md` records provenance and the `src/` (tracked) contract.

### 2. One generator cuts the engine-facing art (`scripts/gen_concept_art.py`)

Deterministic, Pillow-only, reads the tracked sheets and writes 61 files
(2.1 MB source):

| Output | Path | Size |
|---|---|---|
| Species card art | `game/ui/textures/species/<species>.webp` | 600x400 |
| Class card art | `game/ui/textures/classes/card_<class_id>.webp` | 400x268 |
| Class portraits (HUD) | `game/ui/textures/classes/<class_id>.png` + display-name alias (`warrior.png`, `runesmith.png`, ...) | 128x128 |
| Menu key art | `game/ui/textures/menus/keyart_{trio,duel,gateway,monument}.webp` | 1280 wide |

- Class card boxes frame head to hip (3:2 crop); portrait boxes centre the
  head (150 px span).
- Where a sheet prints a class label or title inside a crop, `LABEL_MASKS`
  paints that rectangle with the sheet's own paper tone first, so no
  artifact word ("RUNEBLADE", "GUARDIAN", ...) leaks into an asset.
- `--review DIR` writes contact sheets of all crops (used for the visual
  check; stored untracked under `artifacts/art_work/review/`).
- Run: `~/.venvs/art/bin/python scripts/gen_concept_art.py` (any Python with
  Pillow).

### 3. Menus paint key art (`game/ui/menus/menu_backdrop.gd`)

- New exports: `key_art: Texture2D`, `art_veil` (0..1), `art_focus` (0..1),
  plus `set_key_art(path, veil, focus)` for code-built backdrops.
- With art: cover-fit (crop, never stretch), then a `background_dark` veil,
  the two palette accent pools and the edge vignette. Without art: the old
  painted wash is unchanged.
- Scene wiring: `main_menu.tscn` = trio (co-op hero shot),
  `login.tscn` = gateway, `lobby.tscn` = monument,
  `character_select.tscn` = duel (veil 0.55), `LoadingUI` = gateway
  (`set_key_art(..., 0.30)` under its own 0.38 navy veil).

### 4. Cards carry concept art (`game/ui/components/card_art.gd`)

- New `CardArt` Control: cover-fit the picture, then a two-stop palette veil
  (lighter over the head, heavier under the stat rows) so every label stays
  legible. Exports `top_veil`, `foot_veil`, `focus`.
- Class card (`class_card.tscn/.gd`): `Art` is the full-bleed background
  behind the text, so the card keeps its measured height. The strip
  constants (`STRIP_NATURAL_H` 380 / `STRIP_COMPACT_H` 340) are UNCHANGED and
  `test_character_select_fit` passes (the first attempt with a 92 px inline
  banner made cards 435 px and failed the 484 px strip viewport; the
  background design costs no height).
- Species card (`species_card.tscn/.gd`): `Art` is a 128 px banner at the top
  of the card with a bottom fade into the card surface.
- Missing art hides the node; a class/species without art keeps the plain
  card (the a11y fixture's `test_*` ids do this).

## Checks (all run 2026-12-22)

- `sh scripts/godot_test_runner.sh test_character_select_fit test_class_card_a11y
  test_ui_theme test_ui_buttons test_ui_type_scale test_parse_check` ->
  **6 passed, 0 failed**.
- `godot --headless --path game --import` exit 0; all new textures import as
  `CompressedTexture2D`.
- `godot --headless --path game --export-pack "Web Default" ../web/game.pck`
  exit 0 (11.35 MB baseline -> 16.93 MB; key art ctex 3.2 MB, cards 1.8 MB,
  portraits 0.46 MB, rest of pck unchanged).
- **Live preview** (Freebuff cloud browser, local `web/game.pck` + production
  `game.wasm`, `window.SynmergiaAgent`): frames saved under
  `artifacts/preview/` (untracked):
  `02_main_menu_keyart.png` (trio art behind logo + Start),
  `03_login_keyart.png` / `04_login_screen.png` (gateway art),
  `06_lobby.png` (monument art), `08_character_select_species.png` (duel art +
  three species cards with art), `09_character_select_classes_human.png` /
  `09_crop_cards.png` (six Human class cards with art behind the text).

## Open / next (art lane)

- LoadingUI always uses the gateway art; a per-destination key art (duel for
  lobby, trio for character select) is a follow-up.
- Zone-entry splashes, boss intro splash, service interior backdrops, the
  Aether-Conduit menu skin, item-icon sheet and the 16-icon inventory set are
  still only in `game/data/art/src/concept/` (art-direction.md sec. 9 items
  3, 4, 6-10).
- The in-world look (placeholder grey marker boxes, primitive structures, flat
  horizon) is untouched: terrain lane owns props, and model swaps need Blender
  (not installed on this host yet).
- `scripts/gen_concept_art.py` prints a Pillow `getdata` deprecation warning
  (harmless; Pillow 14 will remove it).
- **Not caused by this lane (noted in passing):** on a narrow glass (500 px
  window), `UIStyles.tap_floor()` is ~113 canvas px, so the Body-type tab row
  on the class step is 113 px tall. If that same page is then widened to
  1280x720 without a reload, the tab stops keep the old floor (CharacterSelect
  is not a `UIPanel`, so the `tap_floor_tab` shrink pass never runs) and the
  six compact class cards are pushed below the fold (the overflow hint shows).
  Built fresh at 1280x720 the row is 44 px and the cards sit at y 251..591
  (headless probe, inside the 128..612 strip viewport). Narrow→wide resize on
  the class step needs a UX-lane fix (re-seat the tab floor on resize).

## Task key note

`scripts/task_ids.py next --lane SYN --offline` offered `T069-SYN-3E35F`, but
T069-T071 are already in use on the terrain lane's branch (T075-SYN-YYZGJ,
T070-SYN-4G8X6, T071-SYN-2F0H8). The key was moved to T072 with the same
generated nonce to avoid a duplicate base number; GitHub scan was unavailable
(no `gh`).
