# Credits & Third-Party Notices

Synmergia's own code, art, audio, and content are licensed under the
[MIT License](./LICENSE), copyright Creadev.org. This file records the
third-party software and assets the project depends on or ships, and the
terms under which they are used.

If you add a dependency or asset, note it here (and in your pull request).

## Engine & runtime

| Component | License | Notes |
|-----------|---------|-------|
| [Godot Engine](https://godotengine.org) 4.7.2 | MIT | The game engine. Its license text ships with the web export at [`web/LICENSE.godot.txt`](./web/LICENSE.godot.txt). |

## Website & build

| Component | License |
|-----------|---------|
| [React](https://react.dev) / react-dom | MIT |
| [React Router](https://reactrouter.com) | MIT |
| [Vite](https://vite.dev) | MIT |
| [Tailwind CSS](https://tailwindcss.com) | MIT |
| [lucide-react](https://lucide.dev) | ISC |
| [Motion](https://motion.dev) (framer-motion) | MIT |
| [canvas-confetti](https://github.com/catdad/canvas-confetti) | ISC |
| [TypeScript](https://www.typescriptlang.org) | Apache-2.0 |

Build-time only: [gamestruct](https://github.com/dhaupin/gamestruct) (MIT),
[tsx](https://github.com/privatenumber/tsx) (MIT).

## Fonts

Both fonts are self-hosted (no third-party CDN) and used under the SIL
Open Font License 1.1. Their license texts ship beside them in
`public/fonts/`.

| Font | License | License text |
|------|---------|--------------|
| [Cinzel](https://fonts.google.com/specimen/Cinzel) | SIL OFL 1.1 | [`public/fonts/OFL-Cinzel.txt`](./public/fonts/OFL-Cinzel.txt) |
| [Plus Jakarta Sans](https://fonts.google.com/specimen/Plus+Jakarta+Sans) | SIL OFL 1.1 | [`public/fonts/OFL-PlusJakartaSans.txt`](./public/fonts/OFL-PlusJakartaSans.txt) |

## Art & audio

All game art, models, audio, and branding are original to Synmergia and
generated or authored in-repo, so they fall under the project's MIT
license unless noted otherwise:

- **3D models** (`game/data/models/`) are produced by deterministic Python
  generators in `scripts/` (`gen_wolf_model.py`, `gen_bandit_model.py`,
  `gen_blacksmith_model.py`, `gen_slime_model.py`,
  `gen_thistle_boar_model.py`, `gen_training_dummy_model.py`).
- **Audio** (`game/audio/`) is synthesized by
  `scripts/gen_ambience_audio.py` and `scripts/gen_door_open_audio.py`
  (byte-reproducible, fixed seed).
- **Branding and site art** (`public/branding/`, `public/og-image.png`,
  favicons) derive from the in-repo logo pack via
  `scripts/gen_site_branding.py` and `scripts/gen_icons.py`.
- **Concept art** (`game/data/art/src/concept/`, 48 sheets, WebP + `manifest.json`) is the Synmergia concept-art canon (Drive folder `1JwkJ_URFRSbYDOrID5YXLmin4JV9RNzt`), archived in-repo. In-game card art, class portraits and menu key art (`game/ui/textures/species/`, `classes/`, `menus/`) are cut from it by `scripts/gen_concept_art.py`.
- **Story art** (`game/data/art/src/generated/`, 31 WebP + `manifest.json`) holds 28 generated zone / world-boss / interior stills (made in-repo with AI image generation from the canon descriptions, style references cut from the concept sheets) and 3 interior crops from sheets 45-47. `scripts/gen_story_art.py` cuts the zone splashes, boss intro splashes and service interiors in `game/ui/textures/{zones,bosses,interiors}/`.
- **Model screenshots** (`game/data/art/screenshots/`) are rendered from the in-repo Blender models; gameplay screenshots land in `game/captures/screenshots/`.

### Tools whose output ships in this repo

| Tool | License | What it authored here |
|------|---------|-----------------------|
| [sculta-3d](https://github.com/wrong-nebula/sculta) 0.6.0 | MIT | The headless polyhedral modeling engine behind the authored props, houses and the six sewn wings: `.sculta` sources in `game/data/art/src/<id>/`, GLBs in `game/data/models/`. The shipped GLBs and the wing icons cut from their plan silhouettes (`scripts/gen_glider_icons.py`) are covered by the project's MIT license. |
| [Blender](https://www.blender.org) 4.3.2 | GPL-2.0-or-later (the tool; no code or asset is relicensed by it) | The older in-repo model generators (`scripts/gen_*_model.py`) and the model screenshots in `game/data/art/screenshots/`. |

Both are build-time tools: neither ships as a runtime dependency, and a
`.sculta`/`.blend` source regenerates the shipped asset byte-for-byte.

### Scanned ground textures (CC0)

The seven terrain skin slots in `game/data/textures/terrain/` are built from
free **CC0** (public domain dedication) photogrammetry / PBR sets. No
attribution is required by the licence; the sources are credited here anyway.
Each set was resampled to 512 x 512 (Lanczos) and repacked for the splat
shader (`<slot>.png` = sRGB albedo with the contrast-normalized heightmap in
the alpha channel; `<slot>_n.png` = OpenGL +Y tangent-space normal, RGB).
The 256 px `detail_n.png` micro-normal stays procedural.

| Slot | Source set | Source | Licence |
| --- | --- | --- | --- |
| grass | Grass 007 | [ambientCG Grass007](https://ambientcg.com/a/Grass007) | CC0 1.0 |
| dirt | Brown Mud Dry | [Poly Haven brown_mud_dry](https://polyhaven.com/a/brown_mud_dry) | CC0 1.0 |
| rock | Rock Face 03 | [Poly Haven rock_face_03](https://polyhaven.com/a/rock_face_03) | CC0 1.0 |
| sand | Sand 01 | [Poly Haven sand_01](https://polyhaven.com/a/sand_01) | CC0 1.0 |
| litter | Forest Leaves 02 | [Poly Haven forest_leaves_02](https://polyhaven.com/a/forest_leaves_02) | CC0 1.0 |
| scree | Rocks Ground 02 | [Poly Haven rocks_ground_02](https://polyhaven.com/a/rocks_ground_02) | CC0 1.0 |
| snow | Snow 02 | [Poly Haven snow_02](https://polyhaven.com/a/snow_02) | CC0 1.0 |

The **Synmergia name and logo** are covered by [TRADEMARK.md](./TRADEMARK.md)
— the MIT license covers the code and assets, not the brand.

## Attribution requests

If you believe your work is used here without proper credit or a
compatible license, please open an issue or report it privately per
[SECURITY.md](./SECURITY.md); we will fix it promptly.
