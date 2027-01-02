---
name: "art-tooling"
description: "Art tooling for Synmergia: generate painted game images on either host (Freebuff's built-in image tool, or inference.sh belt on OpenHands -- style reference sheet, white-background cutout, bursts and rate limits) and build 3D props with sculta (npx sculta-3d eval/render/export), then import and place them. Use when painting icons, story art or skins, or when modeling props."
---

# Art tooling (Synmergia)

Status: 2026-12-22. Full record: `labs/art-tooling.md`. Related skills:
`.agents/skills/icons/`, `.agents/skills/images/`, `.agents/skills/models/`, `.agents/skills/skins/`,
`.agents/skills/terrain/`, `.agents/skills/biome/`, `.agents/skills/props/`.
Icon steps: `labs/prompts/icon_art_workflow.md`.

## 1. Image generation

Two hosts, two doors. Read the host, use the door it has, and SAY which one you
used: a step that names a tool the host does not have is how an art lane reports
a render that never happened.

| Host | Door | Cost | Fails without |
| --- | --- | --- | --- |
| Freebuff | built-in `generate_image` (and `cloud_image_link` for a URL) | free, keyless | nothing -- always available |
| OpenHands | inference.sh `belt` CLI | an inference.sh account key | `belt` installed AND authenticated |

### On Freebuff: the built-in image tool

`generate_image` is free and keyless. Give it a prompt (<= 2000 chars), an
optional `image_url` reference and `aspect_ratio`; it returns a 1024 px JPEG link
(`https://www.codebuff.com/api/v1/generate-image/<uuid>.jpg`). `cloud_image_link`
turns a local file into a URL, which is how a style sheet is passed as
`image_url`. This is the whole image path there; no third-party key is needed.

### On OpenHands: check for `belt` first

There is no built-in image tool on OpenHands. `belt` (inference.sh) is the door:

```bash
command -v belt || ls -l ~/.local/bin/belt   # 2026-12-22: installed here, NOT logged in
belt --version                               # present and runnable?
# not installed?  curl -fsSL https://cli.inference.sh | sh   (installs to ~/.local/bin)
belt login                                   # once: browser approval; without a TTY it
                                             # prints a URL + claim code -> belt login --code <code>
                                             # on the same machine within 5 minutes
# headless / CI, no browser:
printf %s "$INFERENCE_API_KEY" | belt login --key-stdin
#   ...or just export INFERENCE_API_KEY -- every belt command reads it, no login needed.
#   (INFSH_API_KEY still works but is deprecated; the inference key wins when both are set.)
belt app sample openai/gpt-image-2-6-flare --save /tmp/in.json   # this app's own input shape
belt app run openai/gpt-image-2-6-flare --input '{"prompt": "<prompt>"}'
belt app run falai/flux-dev-lora --input '{"prompt": "<prompt>"}'   # another image app
```

The run prints the app's JSON result; an image app answers an image URI (the SDK
shape is `result.output.images[0].uri`). curl that URI into
`artifacts/art_work/...` (untracked scratch). A local file path passed as an
input value is uploaded automatically, so the style sheet goes in as a path. For
a long job: `--no-wait`, then `belt task get <id>`. To find another app:
`belt app list --category image`, `belt app search <word>`, `belt app get <app>`.

**What fails without a key, plainly.** With `belt` missing or unauthenticated,
every image step in this skill is BLOCKED: `belt app run` exits non-zero on auth
and no file is written. OpenHands has no keyless fallback -- `generate_image` and
`cloud_image_link` do not exist there. Say so in the round report and stop. Do
not substitute a placeholder, do not claim a render, and do not "fix" it by
pasting a key. The cutout, import and gate steps below still run on a raw image
that already exists under `artifacts/art_work/`.

**Never put a key in the repo** -- not in a file, a `.env` in the tree, a commit
message, a brief or a PR body. `belt login` keeps its own session; an
`INFERENCE_API_KEY` stays in the shell environment.

**Style lock (both hosts):** build a 3x2 sheet from six shipped Gemini icons with
`~/.venvs/art/bin/python scripts/icon_art.py --style-sheet artifacts/art_work/icons/style_ref_sheet.png`
(no `~/.venvs/art` on a fresh box: `python3 -m venv ~/.venvs/art && ~/.venvs/art/bin/pip install pillow`),
get its link with `cloud_image_link` on Freebuff or pass the PNG path as the
reference input on `belt`, and start every prompt with "Use the attached
reference sheet ONLY for its art style". Story art uses style frames cut from the
concept sheets (`ref_style.jpg`, `ref_devourer.jpg`, `ref_clockwork.jpg`,
`ref_interior.jpg`).

**Icon prompt template:** "...hand-painted 2D fantasy game icons with thick
dark ink outlines, chunky bold silhouettes, rich saturated colours, smooth
painterly shading and crisp small highlights. Draw ONE new icon in exactly
that style: <subject>. Centred, one standalone object filling most of the
square frame, three-quarter view. Flat pure white background (#FFFFFF). No
drop shadow, no ground, no outer glow, no frame, no border, no text, no
letters, no watermark."

**Tactics (both hosts):**
- One object, centred, flat pure white ground (the cutout keys white;
  shadows/glows/ground break it). No text or watermarks in any image.
- Render in bursts of 3-4 parallel calls. Freebuff's `generate_image` answers
  "very busy" or "limit reached" after ~15-20 images; wait ~10 minutes, then
  retry. `belt` is rate-limited by the account, not by the host. Do not loop
  tightly on either.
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
- Other services exist (Pixazo.ai needs signup + `PIXAZO_API_KEY`) but are
  unused. Search the service catalog before hand-rolling one, and offer its
  setup button when a key is what is missing -- a key request is the honest
  move, a keyless claim is not.

## 2. Sculta (3D) -- wired waystone recipe

`npx -y sculta-3d` (v0.6.0 at this writing; `sculta-3d --version` is the truth), a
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

**Wire into the game (same change). The door takes the record's own fields, so
there is nothing to hand-edit afterwards** (a hand-edited `kind` is the drift the
door exists to prevent):
```sh
sh scripts/model_import.sh game/data/art/out/waystone/waystone.glb waystone props \
  --kind 1 --display "Waystone" \
  --source game/data/art/src/waystone/waystone.sculta \
  --generator "sculta 0.6.0 (npx -y sculta-3d eval --scene --critique)"
sh scripts/model_import.sh game/data/models/props/waystone.glb waystone props --check   # validates, writes nothing
godot --headless --path game --import
```
`--kind` is `ModelData.Kind` (0 ACTOR / 1 PROP / 2 BLOCK) and a gear or prop
record is 1; `--source` must exist repo-relative; `--generator`/`--display`
default to this script / the id. **Scratch belongs in `game/data/art/out/<id>/`**
(gitignored): export the GLB and the render there, let the door copy the GLB in.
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
  and `test_structure_clearance`. More: `.agents/skills/props/SKILL.md`.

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
  the whole folder. `artifacts/art_work/` is the one gitignored scratch dir
  (crops, contact sheets, throwaway renders): generated images never enter the
  tree, and a round reports NUMBERS (boxes, part counts, measured sizes) plus
  a viewed contact sheet, not a committed PNG.

## 4. Concept sheet -> one mesh (the gear pipe)

A sheet puts six classes on one canvas; an image-to-3D run wants one object on a
plain field; the engine wants a record. Four steps, each with its own tool:

1. **Crop** -- `python3 scripts/gear_crop_sheets.py` cuts the authored box table
   out of `game/data/art/src/concept/*.webp` into white-padded 1024 squares and
   a contact sheet, under `artifacts/art_work/gear_crops/`. `--check` verifies
   every box still lands (10-95 % ink) without writing anything. Add a row to
   `CROPS` when a sheet gets a new object.
2. **Prompt** -- the per-item image prompt (style lock + "single object, white
   field, no hands") lives in the round's briefs report: weapons and the two
   armour kits as whole objects in
   `labs/tasks/reports/T0G2WA-SYN-9PF5E_GEAR_BRIEFS.md`, the same kits split into
   the PIECES a player wears (with world sizes) in
   `labs/tasks/reports/T0G337-SYN-A69JD_ARMOUR_BRIEFS.md`. View the contact
   sheet BEFORE prompting: a prompt that describes the wrong object is a mesh
   nobody wants -- and check the sheet against the brief, because the Bulwark
   brief described a helm the Akkan sheet does not have.
3. **Mesh** -- either author the Sculta source (no image service needed at all;
   the longsword did that for a weapon and `gear_armor_leather_chest` for a
   WEARABLE) or run the cropped reference through the image-to-3D service. A
   painted SURFACE -- plate lames, gold banding, a glyph -- is the key-gated half:
   Sculta gets a silhouette, not a surface, so a hand-authored plate piece is
   honest at a distance and wrong up close. Then the door:
   `scripts/model_import.sh <glb> <id> gear --kind 1 --display ... --source ...
   --generator ...` -> `game/data/models/gear/<id>.glb` + `.tres`.
4. **Gate** -- `probe_gear_library` measures every gear model (size, origin
   inside bounds, mounts on the real body) and `test_model_lod` pins the
   registry count; bump both when the library grows. Then point a real item at
   it (`gear_model_id` in `game/data/weapons/*.tres`): a model no item wears is
   a placeholder nobody lost.

### What a weapon needs to look right in hand

Four numbers decide whether a mesh reads as HELD or as floating beside a hand.
They are the longsword's (`gear_sword_longsword`), the round that proved the door,
and every later weapon copies them rather than re-deciding:

| what | value | why |
|---|---|---|
| scale | `1.0`, authored at world size | a record's `scale` is the ONE place size lives (`Enemy._body_scale` reads it), so a mesh scaled later is a mesh that measures wrong in `probe_gear_library` and sits wrong on the body |
| grip pivot | the ORIGIN, at the point the hand closes | not the weapon's centre and not its tip: the mount rotates the mesh about its origin, so an origin at the centre swings the blade through the wrist |
| orientation | the object runs up its own **+Z** in Sculta; the GLB maps sculta (x, y, z) -> Godot (x, z, -y) | so after import a weapon's LENGTH is its **Y** size, its width is **X**, its thickness **Z** |
| edges | on **+/-X** | a 4-sided `cone` rotated 45 deg puts the diamond's vertices on +/-X, which is what makes a blade a blade instead of a bar |

The longsword's own measurements, as the receipt for each:

- grip cylinder **0.166 m** long, centred on the origin (z -0.083 .. +0.083) -- a
  hand's width, so the fist lands on leather and nothing else;
- **~0.11 m of hilt BELOW the origin** (pommel to z -0.113) and the crossguard at
  **z +0.096**: about a hand's width under the fist and a finger's above it;
- blade to **z +0.945**, so **1.062 m overall**, **0.296 m across the guard**,
  **0.066 m thick** -- and those are exactly the `NEW_SIZES` numbers
  `probe_gear_library` re-measures from the GLB, so a mesh that disagrees fails;
- the record names the wearer side: `attach_bone = "hand_r"`, `gear_fit = 0`.

**Armour is the same law with the pivot moved.** A worn piece is CENTRED on its
attach point (the origin sits inside the piece, not at a hem or a shoulder) and its
FRONT faces sculta **-Y** (Godot **+Z**), with `gear_fit = 1` and `gear_region`
naming the slot. The leather chestpiece (`gear_armor_leather_chest`, 0.420 x 0.505
x 0.340 m measured) is the worked example: a closed ring of panels, because a body
is wider than it is deep and a solid block would put leather inside the wearer.

Both halves go through the same door (`scripts/model_import.sh --kind 1`), and both
are pinned by `probe_gear_library` on three things: the measured size, an origin
INSIDE the bounds, and a real mount on the real body through a real item. A mesh
that misses any of the three is not landed, however good the render looks.
