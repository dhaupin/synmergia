# Art tooling -- skills, services and tactics for image generation and sculta

> **Status:** REFERENCE (2026-12-22). What worked in the art lane
> (T072 / T073-SYN-3E35F), what was only available, and how to run it again.
> The icon-specific steps live in
> [`prompts/icon_art_workflow.md`](./prompts/icon_art_workflow.md). Repo skills
> built from this record live in [`../skills/`](../skills/README.md)
> (`art-tooling`, `models`, `images`, `icons`, `skins`, `terrain`, `biome`,
> `props`).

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
7. **Batch 16 icons per render with a 4x4 sheet (2026-12-24).** One prompt
   asks for a strict 4x4 grid on pure white: the same style preamble, then
   `Row 1:` .. `Row 4:` with one sentence per icon. Store the plan in
   `artifacts/art_work/icons/sheet_plan.txt` and use
   `scripts/icon_art.py --import-sheet SHEET.png --ids ID... [--url URL]
   [--cols 4]` to assign cells row-major (manifest gains `sheet`,
   `sheet_cell`, `sheet_grid`); `--cut --only ID... --force` writes the
   icons and `--review-only ID...` builds a labelled sheet of only those
   ids. When two rows almost touch, the band detector splits the tallest
   band at the quietest row near its middle (expected rows = ceil(ids/cols))
   and the crop trims 2 px at the cut. Copy the `Row` lines from the plan
   file, not from memory: a recalled prompt once rendered a frost sheet for
   the wrong ids and the whole render was discarded. A busy window answers
   "very busy" after 2-4 renders; wait about 10 minutes, then retry.

## 2. Sculta (3D modeling)

- **What it is:** [wrong-nebula/sculta](https://github.com/wrong-nebula/sculta),
  a pure-Rust headless 3D polyhedral modeling engine for agents (MIT,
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
  The package is cached under `~/.npm/_npx/25a423798c737677/`.
- **The 0.6.0 spelling (used 2027-01-01, T0G2JK-SYN-XANEQ).** Pin the
  version, name the view, and write the render to a path outside the
  checkout:
  ```sh
  npx --yes sculta-3d@0.6.0 eval --scene --view iso --size 512 \
    --render /tmp/wing.png --json game/data/art/src/<id>/<id>.sculta
  ```
  `--view` takes `quad|front|back|left|right|top|iso`; without `--json` the
  command prints the human text report. Eval of one glider answers
  `ok: true`, 28 parts, `boolean_approximate: false`, every part
  `watertight`, `non_manifold_edges: 0`, in ~100 ms, so a full six-wing
  re-render is a couple of seconds of CPU and no GPU.
- **The studio render is a PICTURE, not a cutout (limits worth knowing).**
  Its ground is an opaque near-white gradient (245/247/251 -> 234/237/244)
  with a soft cast shadow, and there is no `--background`/`--alpha` switch:
  keying it out is unsafe because a wing's own light-grey surface sits within
  a few levels of the shadow. When an icon needs transparency, take the
  SILHOUETTE from the shipped GLB instead (`scripts/gen_glider_icons.py`
  projects the model onto Godot X/Z), and keep the render for looking at the
  shape. A `--view top` render of a wing is its plan, filled flat.
- **Both lanes are installed (2026-12-30).** The native static release
  (v0.6.0, `sculta-linux-x86_64-musl.tar.gz`, sha256 verified) puts
  `sculta` and `sculta-mcp` in `~/.local/bin` -- `sculta --version` answers
  `sculta 0.6.0`, `sculta spec` prints the language reference, and a
  `sculta eval --scene --critique --json` of
  `game/data/art/src/waystone/waystone.sculta` answers `ok: true`, 7 parts,
  `lint.clean: true`. `npx -y sculta-3d` (the WASM package, also v0.6.0)
  works beside it, so the recipe below runs unchanged. `cargo` is still not
  installed: nothing here needs it.
- **Six bodies from one generator (2027-01-01, T0G2N3-SYN-FR5VD).** The six
  gliders used to ship ONE plan scaled to each record's span. The authoring lane
  is `scripts/gen_glider_bodies.py`: each wing's PLAN is data in `PLANS`
  (span, chord, the half-plan polygon, and its own feature -- dorsal blades, torn
  ribs, a gull elbow, a forked tail, a lattice), and the script emits
  `game/data/art/src/<id>/<id>.sculta`, evals it, and can `--measure` (span/lift
  from the shipped GLB), `--check` (six distinct plans) and `--sheet` (a
  labelled iso+plan receipt). Five laws it cost to learn:
  1. **A member that only TOUCHES `x = 0` makes `mirror(x)` a shifted-tool
     boolean** (`SCULTA_BOOLEAN_APPROXIMATE ... displacement 4.35 m`, refused).
     Start every centreline member 8 cm ACROSS the axis: an overlap unions
     cleanly, a tangency does not.
  2. **A grazing union is a non-manifold refusal** (`19 bad edges` where a torn
     panel's corner met a rib's end cap). Stop the panel 3 % inside the tube.
  3. **A coplanar overlap fails the same way one dimension down** -- two panels
     sharing a rib line at the same z are one non-manifold sheet. Inset 2 cm.
  4. **Bare members that cross each other cannot be one union.** The reclaimer's
     ribs cross at the keel and cross their own panels (`109 bad edges`), so it
     ships as two parts, `ribs` and `salvage` -- which is what it physically is.
  5. **A GLB part is a NODE with its own translation** (frame at y 0.51, wing at
     y 0.60, harness at z -0.16). Reading the vertex buffers without walking the
     node transforms reports every wing as "lift 0.510 m" (the harness's own
     height); walk `nodes[].translation/scale/rotation` first.
  A wing's identity is its PLAN: put the tear, the fork, the spine and the
  elbow where the TOP view shows them, because the icon is that projection
  (`gen_glider_icons.py`) and a detail hidden at the keel reads as a slab.
- **Command cheat sheet:**
  - `sculta spec` -- ~485-token language reference
  - `sculta eval --strict --critique --out out.glb script.sculta` --
    transactional eval, clean critique
  - `sculta lint --json script.sculta` -- geometric lint + contact graph
  - `sculta inspect part.stl` -- invariants, planes, bores, wall thickness
  - `sculta render --out preview.png script.sculta` -- 4-view studio PNG
  - `sculta draw --out blueprint.svg script.sculta` -- dimensioned blueprint
- **What was built (wired 2026-12-22):** one prop, `waystone` -- a rune-carved
  waystone obelisk (plinth, step, 8-sided tapered shaft, crown, finial, rune
  ring, rune bar). Source: `game/data/art/src/waystone/waystone.sculta`
  (tracked). Export: `game/data/models/props/waystone.glb` (33.7 KB, 804 tris,
  7 watertight parts, 0 non-manifold edges, 3 PBR materials), imported through
  `sh scripts/model_import.sh <glb> waystone props`, record
  `game/data/models/props/waystone.tres` (`kind = PROP`, pivot at base,
  0.98 x 0.98 x 2.66 m, source/generator/license provenance). The latest eval
  returned `ok: true`, `boolean_approximate: false` and `lint.clean: true`:
  the ring and bar volumes are cut from the shaft first (`_ring`, `_bar`
  helpers, then re-used as named parts with `mat`), so the inlays sit flush
  in grooves and the first part-intersection warnings are gone.
- **Recipe that worked:** declare the material helpers (`_ring`, `_bar`), cut
  them from the host part in the right order, then re-use the helpers as
  named parts (`rune_ring = _ring | mat(...)`) and end with `pivot("base")`.
  `rot(...)` and `bevel(...)` take positional arguments only
  (`rot(2.0, 0.0, 0.0)` -- `rot(rx=...)` is rejected). Primitives are centred
  on `at`; `align(z, min, Z)` stacks them. Run `sculta eval --scene --critique
  --json` and read `parts[*].watertight`, `parts[*].non_manifold_edges` and
  `lint.clean`; view the 4-view PNG before trusting the shape.
- **Receipt:** `game/tests/probe_waystone_model.gd` loads the GLB in Godot
  (7 named mesh parts, surfaces with the 3 materials, combined bounds base
  at y=0 / height 2.66 / footprint 0.98, no Skeleton3D or AnimationPlayer)
  and resolves `DataService.get_model("waystone")` as a valid PROP record.
  Registry gates: `test_data_naming_lint`, `test_model_lod` (record pin 73).
- **Placed in Haven, solid and interactive (2026-12-22):**
  `game/entities/village_props.gd` `CONCORD_BATCH` holds
  `["waystone", "HavenWaystone", 180.0, 8.0]`: 8 m of arc from the spawn
  plaza on its open side, opposite the Ancient Door (-40 deg / 7 m) and the
  Concord Stone (+40 deg / 7 m); Haven's buildings stand 29-60 m out. The
  factory (`_waystone`) is now thin: it builds `game/entities/waystone.gd`,
  which mounts the `waystone` record through DataService (`resolve_model`),
  scales by `model.scale`, adds a soft cyan `RuneHalo` (energy 0.7 -> steady
  1.05 when the code is whole, range 4.5, y 1.35), and calls
  `PropCollider.attach(self)` in `_ready()` (an in-tree node, so the AABB
  union resolves at once: `PropBody` box 0.98 x 2.66 x 0.98 m, solid layer,
  mask 0, group `climbable`). The entity joins `waystones` and is a real
  Concord interact prop: `try_interact` reads the live tally from
  SignService (glyphs known, current window state, whether tomorrow's
  Ancient is unlocked) and changes no state -- the Concord Stone still owns
  recording the insight, the door owns the payoff. `globe_player._try_interact`
  calls `_activate_nearby_waystone()` after the Concord Stone leg (4 m
  reach, `[E] Read the waystone` prompt, toast via NotificationService).
  `test_globe_concord_loop` now runs 52 checks, 0 failed: 7 named parts, the
  8.0 m arc, the PropBody box, live physics-space rays from 2.2 m out at
  0.25 / 1.3 / 2.4 m height hitting the PropBody at the mesh face (0.49 m
  off the axis), a ray above the finial clearing it, the `code_whole` read
  and the globe-body leg answering within reach. `test_structure_clearance`
  and `probe_waystone_model` pass.
- **Live web frame (2026-12-22):** `sh scripts/export_clients.sh --web-only`
  built `web/game.pck` (35.8 MB); `web/game.wasm` (38.8 MB) came from the
  live site (`https://synmergia.creadev.org/game/game.wasm`); `web/` was
  served on the preview port with COOP/COEP (scratch
  `artifacts/art_work/serve_godot_web.py`, POST sink `/__save/<name>.png`).
  In the cloud browser a fresh offline Human Warrior entered the world,
  `go_to` placed the body at (0, 0, 4.4) (3.6 m from the stone) and `look`
  turned the camera to face it. The engine frame (`SynmergiaAgent.see`
  inline, 640x360) is `artifacts/art_work/frames/w3.png` (untracked): the
  dark obelisk with its glowing cyan rune band and the cyan halo on the
  ground reads clearly beside the hero with the HUD on.
- **Next:** build the next prop the same way (a second sculta prop, or a
  Blender-built model once a background Blender session works); terrain look
  work now starts from `.agents/skills/terrain/SKILL.md` and `.agents/skills/biome/SKILL.md`.
  The waystone could later carry the Waystone Ledger recall law
  (`labs/prd-monetization.md` sec 20, not built).
- **Second wave (2026-12-24):** eleven furnishing props built the same way:
  `furn_anvil_iron`, `furn_plank_bed`, `furn_bookshelf`, `furn_cauldron_brew`,
  `furn_wooden_chair`, `furn_coat_rack`, `furn_fireplace_stone`,
  `furn_forge_coal`, `furn_lantern_post`, `furn_potted_megaseed`,
  `furn_workbench_oak`. Source `game/data/art/src/<id>/<id>.sculta`, record
  `game/data/models/props/<id>.tres` (`kind = PROP`, pivot at base), shipped
  GLB in the same folder; the matching furnishing records now carry
  `model_path` and `thumbnail_path`.
- **Third wave (2026-12-27, T101-SYN-MMETX):** three authored house tiers
  built the same way: `house_claim` (Claim Tent), `house_cottage` (Timber
  Cottage), `house_hall` (Machine-Hull Hall); sources
  `game/data/art/src/house_<tier>/house_<tier>.sculta`, records
  `game/data/models/props/house_<tier>.tres` (`kind = PROP`, clean lint), GLBs
  57,228 / 56,836 / 77,640 B, 328 / 348 / 764 triangles. `HouseData.model_path`
  names each GLB; `HousingService` mounts house tiers and placed functional
  stations folded per material through `DressMerge.merge_imported` (named
  imported leaves fold; procedural `merge_under` still keeps named leaves).
  In-engine frames:
  `labs/reports/T101-SYN-MMETX-{claim,cottage,hall,stations}.png`.
- **Fourth wave (2026-12-28, T102-SYN-PG07M):** fourteen gear models built
  with the same sculta recipe by three parallel subagents:
  `gear_mace`, `gear_spear`, `gear_lance`, `gear_scythe`, `gear_bow`,
  `gear_crossbow`, `gear_wand`, `gear_relic`, `gear_legs`, `gear_bracers`,
  `gear_amulet`, `gear_bracelet`, `gear_breather`, `gear_tablet`; sources
  `game/data/art/src/<id>/<id>.sculta`, records `game/data/models/gear/<id>.tres`
  (`kind = 1`, clean lint, 150 parts / 4,150 tris total). Weapon origin = grip
  and length on sculta +Z; armour centred on its attach point; paired pieces
  radially symmetric around Z on a sided bone. Lesson from the live frames:
  the `lower_arm` bone's local +Y points at the wrist, so a bracer sleeve
  must run toward sculta +Z from the elbow origin (a -Z cuff climbs the upper
  arm); weapon lineups read best turned about 28 degrees; a mounted body
  faces Godot -Z, so the look camera stands on the -Z side. In-engine frames:
  `labs/reports/T102-SYN-PG07M-live_{melee,ranged,bow,lineup_weapons}.png`,
  model contact sheet `labs/reports/T102-SYN-PG07M-gear_models.png`.
- **Fifth wave (2026-12-28, T105-SYN-H33YF):** no new sculta models; the
  wave mounted existing ones and painted icons. `HousingService._build_furnishing_node`
  now mounts the 7 decorative furnishing GLBs folded inside a house interior
  (collider stays `furnishing_size`, model base on the room floor, box
  fallback kept); `title_ui.gd` shows the 28 painted title icons in the rows
  and the equipped slots; 36 new icons (35 staff/wand/relic weapon records
  that shared `staff_walnut.png`, plus `item_brass_fitting`) came from three
  4 x 3 white-ground sheets cut with `icon_art.py`. Lesson: when a staged
  probe builds a room shell whose floor top is at y = 0 on the stage ground
  plane at y = 0, lift the staged room a few cm or the frame shows z-fight
  stripes. In-engine frames:
  `labs/reports/T105-SYN-H33YF-interior-{front,back}.png`,
  `labs/reports/T105-SYN-H33YF-door-front.png`; icon review sheets
  `labs/reports/T105-SYN-H33YF-icons-staffs_{a,b}.png`.
- **Sixth wave (2026-12-28, T106-SYN-M9F66):** the interior shells and the
  rest of the equipment icons. Three sculta room shells (`interior_claim` 43
  parts, `interior_cottage` 51, `interior_hall` 56) replace the flat-coloured
  box room behind `HouseData.interior_model_path`; the collider boxes stay.
  187 new painted equipment icons (70 weapons, 78 armors, 39 accessories)
  came from twelve 4 x 4 white-ground sheets on the style reference sheet.
  Lessons for the next wave: the image tool reads "maul" as a dome or drum --
  write "two-handed war hammer"; white or pale objects on the white ground
  lose their bodies to `--cut`, so name a deeper colour and a dark ink
  outline; a closed cord loop leaves an opaque white disc inside it (the
  border flood fill cannot reach an enclosed region), so paint necklaces as
  an open strand; and the Titles pane list needed the Market scrollbar gutter
  (`margin_right = SCROLLBAR_WIDTH + space("xs")`) or the Equip buttons sit
  under the bar. In-engine frames:
  `labs/reports/T106-SYN-M9F66-titles-pane.png`,
  `labs/reports/T106-SYN-M9F66-titles-equip-dialog.png`,
  `labs/reports/T106-SYN-M9F66-interior-{front,back}.png`,
  `labs/reports/T106-SYN-M9F66-door-front.png`; icon review sheets
  `labs/reports/T106-SYN-M9F66-icons-equipment_{a,b,c,d}.png` and
  `labs/reports/T106-SYN-M9F66-icons-fix.png`.

- **Seventh wave (2026-12-30, T159-SYN-RAMPF):** the eleven mount models, the
  first `mounts` family. Built with the same sculta recipe (`box`/`cone`/
  `bevel`), imported with `scripts/model_import.sh <glb> <id> mounts`. Every
  mount pivots at its base with `+Y` up and `-Z` forward (the head) and carries
  a saddle pad whose top is `attachment_points.seat_driver` = 1.35 m, so one
  seat number serves a quadruped, a winged moth and a whale howdah. Lessons:
  `bevel` needs a unit-box source, so a saddle pad is a scaled box on the back
  rather than a bevelled slab; a wide short `cone` reads as a tower, not a
  limb, so legs are `box` segments with a `cone` hoof; hand-tuning two or three
  cones tapers a tail more cheaply than a sweep. Four-view contact sheets per
  model: `labs/reports/T159-SYN-RAMPF-mount_<name>.png`.

- **Eighth wave (2026-12-31, the glider family):** the six sewn gliders
  (`glider_drift_kite`, `glider_gullwing_shade`, `glider_reclaimer_ribs`,
  `glider_sewn_swallow`, `glider_storm_spine`, `glider_weaver_kite`) under
  `data/models/gliders/`, imported with the same one door
  (`scripts/model_import.sh <glb> <id> gliders`). A glider is a WEARABLE, not
  a saddle: the model pivots at its GRIP BAR (`attachment_points.grip`, 0.02 m
  above the base), the body lifts the model to the shoulder line
  (`GliderVisual.GRIP_ABOVE_FEET_M` = 1.70 m) so the skin rides over the head,
  and `MountData.model_path` names the record exactly as a mount's does (the
  registry already folds `data/gliders` into the `mounts` category, so
  `get_mount` serves both). Lessons: a wing is TWO angled panels per side, not
  one flat slab -- a single box per wing reads as a plank from every angle;
  `union` of two panels that share an edge leaves a FLUSH finding, so author
  them as separate parts meeting the keel; and the four-view contact sheet is
  the only way to see that a tail is floating (it hides behind the wings in
  the front view). Sheets:
  `labs/reports/T0G06V-SYN-0XPWG-glider_<name>.png`.
  Worn frames came from a STAGED receipt, not a world boot:
  `game/tests/probe_glider_worn.gd` builds a ground plane, a stand-in body and
  the real `GliderVisual`, then photographs it under Xvfb + lavapipe
  (`xvfb-run -a -s "-screen 0 1280x720x24" godot --path game/
  --rendering-driver vulkan --resolution 1280x720 --script
  res://tests/probe_glider_worn.gd`; a headless viewport has no texture to
  read, so it is pinned `untriaged`). Frames:
  `labs/reports/T0G06V-SYN-0XPWG-worn_<glider>_<view>.png`. Lesson the frames
  taught: the grip height is a DESIGN number, and both of my first guesses
  read wrong -- 1.55 m buried the bar in the head, 1.90 m left it hanging in
  the air above the crown, and 1.70 m (the crown of a 1.70 m body) is the one
  that reads as held. Photograph a wearable before believing its socket.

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
