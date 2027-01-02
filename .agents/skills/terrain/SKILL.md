---
name: "terrain"
description: "Make and tune Synmergia's terrain look: procedural ground skin tiles and normal maps, the clipmap splat shader, near-field detail, quality tiers and terrain gates. Use when the ground reads flat, blurry or repetitive, or when changing terrain textures, shader uniforms or sampling."
---

# Terrain (generation, skins, shader)

Canon: `labs/prd-terrain-aaa.md` (engine shape 3.1-3.8, Round 11-15 fixes,
Workflows), `labs/prd-clipmap.md`, `labs/prd-terrain.md`. Related skills:
`.agents/skills/skins/` (tile generators), `.agents/skills/biome/` (climate and biomes).
Python for asset scripts: plain `python3` (stdlib only).

## The one law

The **clipmap is the sole terrain renderer** (AGENTS.md: `LODManager` and
`globe_terrain_streamer` are retired). One pipeline, one truth:

```
climate fields (temperature, moisture, land, hydrology)
  -> GroundSample (fused sample, memoized per sector)
  -> splat law (TerrainGen.splat_skin_from)
  -> clipmap mesh (ring ladder + detail patches)
  -> terrain_splat.gdshader
  -> PropLayer (trees, details, stones, grass) + WaterKit / sea_water.gdshader
```

## Files

| Path | Role |
| --- | --- |
| `scripts/gen_terrain_skins.py` | Mints the 7 tile pairs: `grass`, `dirt`, `rock`, `sand`, `litter`, `scree`, `snow`. `<slot>.png` 512 px RGBA (RGB colour, **alpha = height map 0..1**); `<slot>_n.png` 512 px **RGB** tangent-space normal (wrapping Sobel; opaque, no alpha channel). Deterministic, stdlib only, wrapping fields. |
| `scripts/gen_terrain_detail.py` | `detail_n.png` 256 px shared near-field normal (pebbles, grit, strata ripples), flat = (128,128,255). `--check` gate. |
| `scripts/gen_stone_grain.py` | 256 px stone grain pair for marker props. `--check` gate. |
| `game/data/textures/terrain/` | Shipped tiles (tracked): the 14 ground PNGs + `detail_n.png` + `detail.png`. |
| `game/scenes/worlds/terrain_gen.gd` | Pure functions of `dir` + seed: `terrain_height`, `terrain_height_carved`, `walk_height`, `climate_temperature`, `climate_moisture`, `climate_biome_at` / `climate_biome_id`, `splat_skin` / `splat_skin_from`, `biome_tint_from`, `ground_palette`. |
| `game/scenes/worlds/terrain_provider.gd` | Main world's `GroundProvider`: `surface_sample(dir)` (splat, aux, splat2, tint), `ground_height`, `walk_height`, `biome_id`, densities, `walk_surface_h`. |
| `game/scenes/worlds/globe_clipmap.gd` | Builds meshes and the skin material. `NEAR_LOD_TIERS`: high 2.5 m cell / 70 m half / 10 m margin, medium 3.0 / 60 / 12, low 4.0 / 48 / 12. `_skin_material()` binds the two Texture2DArrays + detail normal and sets tier uniforms. |
| `game/data/shaders/terrain_splat.gdshader` | The ground skin. Vertex channels: `COLOR` = grass/dirt/rock/sand, `UV` = litter/scree, `UV2` = snow weight + bright, `CUSTOM0` = biome tint rgb + wetness. |

## Texture law (keep the drift gate exact)

- Normals are written as **RGB** by `write_png_rgb` (bpp 3, adaptive filter,
  IHDR colour type 2). T061 dropped the unused alpha to save pack size; the
  generator now emits RGB too, so `--check` is a byte-exact gate again.
  (2026-12-22: the 7 `_n.png` were re-encoded by the generator; pixels are
  identical to the T061 files.)
- Every tile keeps its shipped **mean colour**; snow is a shaded albedo
  (mean ~(196,207,222)), not paper white, unless the sun clips ridges.
- Alpha of an albedo tile is the **height map** the height-aware blend uses:
  stones, cracks, blades and ripples must lift or dip it, not just colour it.
- Everything wraps at 512 px (no seam at the 6 m repeat). No single-pixel
  speckle on snow (the whiteout lesson); broad, multi-texel strokes instead.
- Change pixels only in the generator, then regenerate and look at the tiles.

## Quality levers (when terrain looks low quality)

1. **Tiles** (`scripts/gen_terrain_skins.py`): pattern read at 6 m, height
   map contrast, colour balance against the biome palette. View the tiles.
2. **Near detail**: `detail_n.png` (2 m tile, fade with distance) and the
   near patch grid (`NEAR_LOD_TIERS` per quality tier). Near sampling rides
   `SectorCache` bypass (exact per-vertex, no 10 m quantisation; 3.2 s cold
   before memoization; `probe_ground_sample`).
3. **Shader / tier uniforms** (`GlobeClipmap._skin_material()`): layer
   normals HIGH only (`u_layer_normals` 1.0, 0.0 on MEDIUM/LOW),
   `u_biome_tint` HIGH 0.85 / MEDIUM 0.75 / LOW 0.6, `u_patch_tone` HIGH
   0.16 / MEDIUM 0.12 / LOW 0.10, `u_meadow_lush` LOW 0.40 / MEDIUM 0.32 /
   HIGH 0.24, crag strata HIGH 0.6 / MEDIUM 0.4 / LOW 0, `u_detail_fade_m`,
   strata tint, snow sparkle, wet sheen. The shader derives real facet tilt
   from screen-space derivatives (never `NORMAL.y`: on a globe that is
   latitude, not slope). The 26 m dry/lush patch field is sampled on EVERY
   tier (the meadow hue lean reads it), so LOW keeps `u_patch_tone` > 0 at
   no extra sample; the lean is strongest on LOW, where no relief or layer
   normals carry the break. A phone-sized web canvas (the preview panel is
   416x659 CSS) runs LOW through `QualityTier.auto_select`, so check LOW
   frames before calling a grassland good.
4. **Anti-tiling**: each layer's wide sample uses its own rotation, scale
   and offset; macro break is near-constant; slow colour fields use
   non-integer tile multiples. The 6 m lattice must never read as a grid.
5. **Density**: bare ground reads flat even with good tiles. Tree / detail /
   grass / stone densities per biome come from
   `data/world_content/world_content_main.tres` (`biomes` rows) through
   `TerrainProvider.density_read`.
6. **WebGL2 texture-unit law**: the Compatibility renderer leaves 7 custom
   texture units. The skin uses 3 (albedo array of 7 layers, normal array of
   7 layers, detail normal). Never go back to 15 `sampler2D` uniforms; it
   fails to link on web and draws a flat white sheet.
7. **Web tile streaming**: web presets exclude `data/textures/terrain/*`
   (#342), so the clipmap fetches the 14 tile PNGs + `detail_n` at boot. On
   web an `HTTPRequest` has no base URL: a relative `/game/terrain?tile=...`
   fails with rc=31, and the old 20 s timeout raised `RESULT_TIMEOUT` (13) on
   slow links. `terrain_tile_url(tile, origin)` builds the absolute URL from
   `window.location.origin` (`_web_origin()`), and `_fetch_terrain_tile` sets
   `timeout = 0.0`. A layer that never binds samples white: the ground draws
   as a pale flat sheet (the first 2026-12-22 web frame). Check all 15
   requests in the server log, and wait for the last one: the array texture
   rebuilds when the final tile lands, so a frame taken mid-stream is still
   pale. Pinned by `test_terrain_tile_stream`.

## Gates

Assets (no pipes; check the exit code):

```sh
python3 scripts/gen_terrain_skins.py --check       # 7 pairs, byte-exact
python3 scripts/gen_terrain_detail.py --check
python3 scripts/gen_stone_grain.py --check
godot --headless --path game --import
sh scripts/godot_test_runner.sh test_terrain_splat_skin probe_biome_skin test_export_texture_quality -j 1
```

More coverage in the world set: `probe_clipmap`, `probe_ground_sample`,
`probe_terrain_climate`, `probe_terrain_planet`, `probe_terrain_backend`,
`test_biome_reachability`, `test_biome_bands`, `test_prop_ground_agreement`,
`test_prop_biome_dress`.
`test_export_texture_quality` also pins the presets: Web presets exclude
`data/textures/terrain/*` from the pck (terrain streams from R2, #342) and
force VRAM compression; native Linux ships terrain locally lossless.

## See it in engine

`labs/prd-terrain-aaa.md` sec 5: preview the noon rig (`SYN_SKY_PHASE=0.25`),
or build the web pack and capture a live frame through
`SynmergiaAgent.see({inline:true})` (see `.agents/skills/models/SKILL.md` sec 5).
Do not call terrain "better" without a viewed frame; name what the frame
shows.

A before/after comparison across a rebuild needs the SAME sky phase: the web
build reads `Date.now()` (`sky_phase()` = `fposmod(unix/86400, 1)`), so pin it
by overriding `Date.now` in the preview tab and reloading, and re-pin in the
same preview call as the reload (an init script does not carry over another
call's reload). Confirm the sky pixel sample and a fixed prop match between
the two sets: a sun-angle change moves ground brightness (luma 118 morning vs
92 at pinned noon in the 2026-12-22 frames) more than any tone uniform does.
