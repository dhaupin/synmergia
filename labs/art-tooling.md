# Art tooling -- skills, services and tactics for image generation and sculta

> **Status:** REFERENCE (2026-12-22). What worked in the art lane
> (T072 / T073-SYN-3E35F), what was only available, and how to run it again.
> The icon-specific steps live in
> [`prompts/icon_art_workflow.md`](./prompts/icon_art_workflow.md).

## 1. Image generation

### Services and skills

| Service / skill | State on 2026-12-22 | How to use it |
| --- | --- | --- |
| Built-in image tool (`generate_image`) | **Working path**; free, no key, no signup | Prompt (<= 2000 chars) + optional `image_url` reference + `aspect_ratio`; returns a 1024 px JPEG link (`https://www.codebuff.com/api/v1/generate-image/<uuid>.jpg`). |
| `ai-image-generation` account skill | Available; read with `cloud_read_skill` | inference.sh CLI, 50+ models (GPT-Image, FLUX, Gemini, Seedream, Reve, ...). Needs the CLI logged in. |
| `ai-video-generation` account skill | Available; read with `cloud_read_skill` | inference.sh video models (Veo, Kling, Seedance, ...). Not used yet. |
| inference.sh CLI (`inferencesh` / `infsh` / `belt` v1.30.19) | Installed at `~/.local/bin`; **not logged in** | Needs device login or `INFERENCE_API_KEY` (unset on 2026-12-22). No inference.sh model was run. |
| Pixazo.ai (found with the service search) | **Not provisioned**; needs signup + `PIXAZO_API_KEY` (unset) | One REST API for image / video / audio generation. Offer the setup button if it is suggested again. |
| Local post-processing (`~/.venvs/art`) | Working | Pillow 13.0.0, numpy 2.5.5, zstandard 0.26.0. Run `scripts/icon_art.py` and `scripts/gen_story_art.py` with `~/.venvs/art/bin/python`. |

No API key for any third-party image service is set in the workspace env.

### Tactics that made the renders consistent

1. **Lock the style with a reference sheet, not with words alone.**
   `scripts/icon_art.py --style-sheet artifacts/art_work/icons/style_ref_sheet.png`
   builds a 3x2 sheet from six shipped Gemini icons. Give its link to the
   image tool as `image_url` (`cloud_image_link` returns the link for a local
   file) and start every prompt with "Use the attached reference sheet ONLY
   for its art style". Story art uses the same trick with style frames cut
   from the concept sheets (`ref_style.jpg`, `ref_devourer.jpg`,
   `ref_clockwork.jpg`, `ref_interior.jpg`).
2. **Ask for one object on flat pure white.** The cutout keys the white
   ground; a coloured background, drop shadow, ground or outer glow breaks
   it. The icon prompt template is fixed in
   [`prompts/icon_art_workflow.md`](./prompts/icon_art_workflow.md)
   (`prompt_for(id)` prints it with the subject filled in).
3. **Run renders in bursts of 3-4 parallel calls, then expect a limit.**
   After roughly 15-20 images in one window the tool answers "Image
   generation is very busy, so no image was made. Continue without it, and
   tell the user they can ask for it again in about 10 minutes." or "Image
   generation limit reached. Try again later". This is transient: the same
   prompts worked again in the next window. Do not retry in a tight loop.
4. **Download, import, then cut.**
   ```sh
   P=~/.venvs/art/bin/python
   curl -sL -o artifacts/art_work/icons/tmp/quests_awakening.jpg "<render url>"
   $P scripts/icon_art.py --import quests/awakening artifacts/art_work/icons/tmp/quests_awakening.jpg --url "<render url>"
   $P scripts/icon_art.py --cut --only quests/awakening
   ```
   `--import` archives a 512 px WebP q90 + manifest row under
   `game/data/art/src/icons/` (tracked); `--cut` keys out the white ground
   (border flood fill at 26/255 from white, rim alpha matte, un-mix white,
   premultiplied LANCZOS resize, 90 % fill) and writes the RGBA PNG under
   `game/icons/`. `--cut` falls back to the archived WebP when the raw
   render is gone, so `artifacts/art_work/` is safe to delete.
5. **Look at the result before you trust it.**
   `scripts/icon_art.py --review artifacts/art_work/icons/pack_sheet.png`
   labels every icon; read the sheet and re-render what misses (more than
   one object, a cropped subject, a wrong reading of the name -- e.g.
   `items/breather_reed` first came back as an axe blade until its subject
   line said "hollow reed pipe ... no blade"). Then run the gates:
   `scripts/icon_art.py --check` (exit 0 only when every listed icon is
   painted, >= 100 opaque colours and the right size),
   `godot --headless --path game --import`,
   `sh scripts/godot_test_runner.sh test_icon_paths`.
   Run the gate without a pipe (or echo `$?`) -- a pipe hides its exit code.
6. **Keep raw renders out of git.** `artifacts/` is untracked scratch. The
   durable copies are the WebP archive, `manifest.json` (stores the render
   URL, prompt and subject) and the shipped PNG.

## 2. Sculta (3D modeling)

- **What it is:** [wrong-nebula/sculta](https://github.com/wrong-nebula/sculta),
  a pure-Rust headless 3D polyhedral modeling engine for agents (GPL-3.0,
  ~1.7 MB native / ~0.8 MB WASM): the Sculta-Pipe declarative language
  (`box | bevel | shell | cut`) with semantic selectors (`top_rim`,
  `vertical`, ...), strict-by-default manifold CSG booleans, transactional
  eval, a zero-GPU studio renderer (4-view `quad` PNG, ~20-75 KB, or one
  view), a dimensioned SVG blueprint (`sculta draw`), GLB / OBJ / STL
  import and export, and mesh decimation. Interfaces: CLI (`sculta`), npm
  WASM (`sculta-3d`), MCP server (`sculta-mcp`, 4 tools: eval, inspect,
  tx, export).
- **How to run it (used):** zero install through npm, v0.4.7:
  ```sh
  npx -y sculta-3d eval --scene --critique --json \
    -o waystone.glb --render waystone.png --size 512 waystone.sculta
  ```
  The package is cached under `~/.npm/_npx/25a423798c737677/`. A native
  static binary is also offered (`install.sh` puts `sculta` and
  `sculta-mcp` in `~/.local/bin`); `cargo` is not installed in this
  sandbox.
- **Command cheat sheet:**
  - `sculta spec` -- ~485-token language reference
  - `sculta eval --strict --critique --out out.glb script.sculta` --
    transactional eval, clean critique
  - `sculta lint --json script.sculta` -- geometric lint + contact graph
  - `sculta inspect part.stl` -- invariants, planes, bores, wall thickness
  - `sculta render --out preview.png script.sculta` -- 4-view studio PNG
  - `sculta draw --out blueprint.svg script.sculta` -- dimensioned blueprint
- **What was built:** one prop, `waystone.sculta` -- a waystone obelisk
  (plinth, step, 8-sided tapered shaft, crown, finial, rune ring, rune
  bar). The eval returned `ok: true`, every part watertight with 0
  non-manifold edges in strict mode, and wrote a 38 KB GLB plus the 4-view
  studio PNG. The script lived in untracked scratch
  (`artifacts/art_work/sculta/waystone.sculta`) and was deleted in the
  workspace cleanup -- rebuild it from this part list. It is **not wired
  into the game yet**: no GLB under `game/data/models/`, no `ModelData`
  record, no probe.
- **Next:** put the `.sculta` source in the repo, export the GLB into
  `game/data/models/<family>/`, add the `ModelData` record, and prove it
  with the in-engine probe (the receipt in
  [`prd-art-pipeline.md`](./prd-art-pipeline.md) sec. 6).

## 3. Blender (context)

Blender 4.5.18 LTS is installed at
`~/.local/share/synmergia-tools/blender/` with its X11/GL libraries unpacked
under `~/.local/share/synmergia-tools/blender_sys/`; launcher
`~/.local/bin/blender`. Every background run in this sandbox stalled in the
loader for 90-100 s with no output, so no Blender session or render was
produced. The folder is 1.5 GB of the home directory it sits in (the
workspace itself is separate). No `scripts/gen_*_model.py` run depends on
it in this lane yet.

## 4. Rules

- Search for a service (the catalog search) before hand-rolling one, and
  offer its setup button when it is recommended. Do not keep pushing a
  service the user declined.
- Never write a key into a file, a command or a reply.
- Report only what was seen: a generated render and a viewed contact sheet
  are evidence; an unviewed icon is not.
