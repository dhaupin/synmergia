---
name: art-tooling
description: Art tooling for Synmergia: generate painted game images with the built-in image tool (style reference sheet, white-background cutout, bursts and rate limits) and build 3D props with sculta (npx sculta-3d eval/render/export), then import and place them. Use when painting icons, story art or skins, or when modeling props.
---

# Art tooling (Synmergia)

Status: 2026-12-22. Full record: `labs/art-tooling.md`. Related skills:
`skills/icons/`, `skills/images/`, `skills/models/`, `skills/skins/`,
`skills/terrain/`, `skills/biome/`, `skills/props/`.
Icon steps: `labs/prompts/icon_art_workflow.md`.

## 1. Image generation

**Service that works:** the built-in image tool (`generate_image`), free and
keyless. Give it a prompt (<= 2000 chars), an optional `image_url` reference
and `aspect_ratio`; it returns a 1024 px JPEG link
(`https://www.codebuff.com/api/v1/generate-image/<uuid>.jpg`). No API key for
any third-party image service is set in the env.

**Style lock:** build a 3x2 sheet from six shipped Gemini icons with
`~/.venvs/art/bin/python scripts/icon_art.py --style-sheet artifacts/art_work/icons/style_ref_sheet.png`,
get its link with `cloud_image_link`, pass it as `image_url`, and start every
prompt with "Use the attached reference sheet ONLY for its art style". Story
art uses style frames cut from the concept sheets (`ref_style.jpg`,
`ref_devourer.jpg`, `ref_clockwork.jpg`, `ref_interior.jpg`).

**Icon prompt template:** "...hand-painted 2D fantasy game icons with thick
dark ink outlines, chunky bold silhouettes, rich saturated colours, smooth
painterly shading and crisp small highlights. Draw ONE new icon in exactly
that style: <subject>. Centred, one standalone object filling most of the
square frame, three-quarter view. Flat pure white background (#FFFFFF). No
drop shadow, no ground, no outer glow, no frame, no border, no text, no
letters, no watermark."

**Tactics:**
- One object, centred, flat pure white ground (the cutout keys white;
  shadows/glows/ground break it). No text or watermarks in any image.
- Render in bursts of 3-4 parallel calls. After ~15-20 images the tool says
  "very busy" or "limit reached"; wait ~10 minutes, then retry. Do not loop
  tightly.
- Download with curl into `artifacts/art_work/...` (untracked scratch), then
  `~/.venvs/art/bin/python scripts/icon_art.py --import <id> raw.jpg --url <render URL>`
  (archives 512 px WebP + manifest under `game/data/art/src/icons/`, tracked)
  and `--cut [--only IDs] [--force]` (white flood fill at 26/255 from white,
  rim alpha matte, un-mix white, premultiplied LANCZOS resize, 90 % fill, RGBA
  PNG under `game/icons/`). `--cut` falls back to the archived WebP if the raw
  is gone.
- Review the contact sheet (`--review OUT.png`) and look for wrong subjects
  (breather_reed came out as an axe until the subject said "hollow reed pipe
  ... no blade"). Then run gates without a pipe: `scripts/icon_art.py --check`
  (exit 0 = no flat/bad icons), `godot --headless --path game --import`,
  `sh scripts/godot_test_runner.sh test_icon_paths`.
- Available but unused: account skills `ai-image-generation` /
  `ai-video-generation` (read with `cloud_read_skill`; inference.sh CLI
  `inferencesh`/`infsh`/`belt` is installed at `~/.local/bin` but NOT logged
  in, needs device login or `INFERENCE_API_KEY`); Pixazo.ai (found by service
  search; needs signup + `PIXAZO_API_KEY`). Search the service catalog before
  hand-rolling a service; offer its setup button when recommended.

## 2. Sculta (3D) -- wired waystone recipe

`npx -y sculta-3d` (v0.4.7, cached in `~/.npm/_npx/25a423798c737677/`), a
pure-Rust headless polyhedral modeler (github.com/wrong-nebula/sculta,
GPL-3.0). Declarative Sculta-Pipe (`box | bevel | shell | cut`, selectors like
`top_rim`), strict manifold CSG, zero-GPU studio renders, SVG blueprint,
GLB/OBJ/STL import/export. `sculta spec` prints the language reference.

**Working example (waystone, 2026-12-22):**
`game/data/art/src/waystone/waystone.sculta` (tracked source) ->
`game/data/models/props/waystone.glb` (33.7 KB, 804 tris, 7 watertight parts,
0 non-manifold edges, 3 PBR materials) -> `game/data/models/props/waystone.tres`
(`kind = PROP`, pivot at base, 0.98 x 0.98 x 2.66 m).

Eval command (run from a scratch dir; read the JSON):
```sh
npx -y sculta-3d eval --scene --critique --json \
  -o waystone.glb --render waystone.png --size 512 \
  game/data/art/src/waystone/waystone.sculta
```
Check `ok: true`, `boolean_approximate: false`, `parts[*].watertight`,
`parts[*].non_manifold_edges == 0`, `lint.clean: true`; view the 4-view PNG.

Recipe that gave a clean lint:
- Declare the inlay volumes as `_name` helpers (kept out of the scene), cut
  them from the host part in order (`shaft | cut(_ring) | cut(_bar)`), then
  re-use the helpers as named parts (`rune_ring = _ring | mat(...)`). Flush
  grooves avoid `PART_INTERSECTION` warnings.
- `rot(...)` and `bevel(...)` take POSITIONAL arguments only
  (`rot(2.0, 0.0, 0.0)`; `rot(rx=...)` is rejected).
- Primitives are centred on `at`; stack with `align(z, min, Z)`. End with
  `pivot("base")` so the base sits at the origin. Keep one small emissive
  material for rune parts (`mat(... color=, emissive=)`), PBR factors travel
  in the GLB.
- `sculta spec --topic scene` covers groups, instances, pivots.

**Wire into the game (same change):**
```sh
sh scripts/model_import.sh <scratch>/waystone.glb waystone props
# edit game/data/models/props/waystone.tres: kind = 1 (PROP), display_name,
# description, source_path = game/data/art/src/waystone/waystone.sculta,
# generator = sculta 0.4.7, license = MIT
sh scripts/model_import.sh game/data/models/props/waystone.glb waystone props --check
godot --headless --path game --import
```
- Prove it with `game/tests/probe_waystone_model.gd` (16 checks: GLB loads, 7
  named mesh parts, 3 materials, combined bounds base y=0 / height 2.66 /
  footprint 0.98, no skeleton/AnimationPlayer, DataService resolves the PROP
  record, `validate()` clean). Add new probes to `scripts/testsets.conf` and
  bump the record-count pin in `game/tests/test_model_lod.gd` (now 73).
- Gates: `sh scripts/godot_test_runner.sh probe_waystone_model
  test_data_naming_lint test_model_lod -j 1` and
  `sh scripts/godot_test_runner.sh --lint-sets`.
- In-world spot (placed + wired 2026-12-22): `game/entities/village_props.gd`
  `CONCORD_BATCH` entry `["waystone", "HavenWaystone", 180.0, 8.0]` (8 m of
  arc from the Haven spawn plaza) is a thin factory for
  `game/entities/waystone.gd`. The entity mounts the record through
  DataService (`resolve_model`), scales by `model.scale`, adds `RuneHalo` and
  calls `PropCollider.attach(self)` in `_ready()` (`PropBody` box
  0.98 x 2.66 x 0.98). It joins `waystones` and on E reads the Concord tally
  from SignService (read-only; group leg `_activate_nearby_waystone` in
  globe_player). `structure_seats()` reads the same batch, so scatter
  clearance follows automatically. Tested by `test_globe_concord_loop` (52
  checks, 0 failed; live physics rays hit the PropBody at 0.25/1.3/2.4 m)
  and `test_structure_clearance`. More: `skills/props/SKILL.md`.

**Not wired / unused:** Blender 4.5.18 is at
`~/.local/share/synmergia-tools/blender` (`~/.local/bin/blender`) but
background runs stalled in this sandbox. Other sculta commands: `spec`,
`eval --strict --critique --out x.glb`, `lint --json`, `inspect <mesh>`,
`render --out preview.png`, `draw --out blueprint.svg`.

## 3. Rules

- Never write a key into a file, command or reply.
- Report only what was seen: a generated render and a viewed contact sheet
  are evidence; an unviewed icon or frame is not.
- `artifacts/` holds 80 TRACKED files. Delete only scratch inside it, never
  the whole folder.
