# PRD: Terrain and Biomes AAA pass (draft program)

> **Status:** DRAFT, open for build (2026-12-17). This doc is the contract
> for the parallel lanes of the terrain and biome scale-up. Each lane
> reads its section and stays inside its file list.
>
> Related: `prd-clipmap.md` (the ring ladder, the prop layer, the cost
> law), `prd-ground-sample.md` (the fused sample and its memos),
> `prd-terrain.md` (the ground, climate and hydrology law),
> `prd-art-pipeline.md` (asset lanes), `prd-3d-pipeline.md` (models).

## 1. Goal

Make the procedural planet read as a AAA world at asset scale, inside
one frame budget:

- **Ground skin**: six ground layers plus snow, each with an albedo and
  a height channel, a tangent normal map, height-aware blending, and a
  per-vertex biome tint so every biome reads as its own place (lush
  forest, gold savanna, blue-green taiga, grey tundra, pale salt pan).
- **Near-field LOD**: the ground under the player is the analytic law
  exactly (no 10 m sector quantization), drawn by a detail patch that
  follows the clipmap centre, plus authored anchors (the cove shelf).
- **Water**: one sea shader for the global shell and the local sheets:
  animated ripples, Fresnel sky tint, sun glint, depth colour and a
  shoreline foam band.
- **Flora**: wind-swayed grass clumps, tufts and canopies, with richer
  blade geometry, all inside MultiMesh batches (no per-frame CPU pass).
- **Budgets**: measured, tiered, and gated by tests.

## 2. Hard constraints

- Godot 4.7.2, GDScript, tabs, ASCII-only source, one owner per law,
  data in `game/data/`, code in `game/core/`, a test for every change.
- The web build is the low-end target (WebGL2): no compute shaders, no
  screen or depth textures in shaders, no extra render passes.
- Quality tiers live in `QualityTier` / `game/data/quality/q_*.tres`.
  A 1280x720 window (the preview rig) selects MEDIUM; the shader must
  stay bounded there (albedo layers and one shared detail normal),
  and spend the extra normal maps on HIGH only.
- The walk law (`TerrainGen.terrain_height`, `walk_height`) does not
  change value: the visual law reads the same fields.
- The base clipmap ladder stays at a constant triangle count with zero
  back-facing triangles (`probe_clipmap` G2, G8 stay green).

## 3. Engine shape

```
climate fields (temperature, moisture, land, hydrology)
  -> GroundSample (fused sample; memoized per 2048-quantized sector)
     exact mode: SectorCache bypass counter -> the same pure laws,
     recomputed at the exact direction (no quantized bucket)
  -> splat law (TerrainGen.splat_skin_from)
     weights (6 layers + snow), aux (snow, bright), tint (rgb, wet)
  -> clipmap
     base ring ladder (SEG 128, RSUB 8, 5 levels)
     detail patches: authored anchors (cove) + automatic near patch
       (follows the snap centre, exact sampling, conform margin)
     sea sheet on each detail patch (depth in vertex alpha)
  -> terrain_splat.gdshader (the ground skin)
  -> PropLayer (chunked trees, details, stones, grass, tufts)
  -> WaterKit + sea_water.gdshader (shell + sheets)
```

### 3.1 Vertex channels (ground mesh, ground_provider surface_sample)

| channel | data |
|---|---|
| `COLOR` (r, g, b, a) | layer weights: grass, dirt, rock, sand |
| `UV` (x, y) | layer weights: litter, scree |
| `UV2` (x, y) | snow weight, bright (dim / foam / wet multiplier) |
| `CUSTOM0` (r, g, b, a) | biome tint rgb (multiplicative, mean ~1.0), wetness 0..1 |

The clipmap sets `set_custom_format(0, SurfaceTool.CUSTOM_RGBA_FLOAT)`
before `set_custom(0, ...)`. The vertex shader copies `CUSTOM0` into a
varying. Every weight is clamped to [0, 1]; the shader renormalizes.

### 3.2 Ground textures (`game/data/textures/terrain/`)

| slot | file | size | notes |
|---|---|---|---|
| grass | `grass.png`, `grass_n.png` | 512 | leaf blades; mean green kept |
| dirt | `dirt.png`, `dirt_n.png` | 512 | packed earth, cracks, pebbles |
| rock | `rock.png`, `rock_n.png` | 512 | strata, fractures, lichen |
| sand | `sand.png`, `sand_n.png` | 512 | ripples, specks |
| litter | `litter.png`, `litter_n.png` | 512 | forest floor: needles, leaves, moss |
| scree | `scree.png`, `scree_n.png` | 512 | gravel, small stones, grit |
| snow | `snow.png`, `snow_n.png` | 512 | drifts, sparkles |
| detail | `detail_n.png` | 256 | shared near-field normal (kept) |

Albedo PNGs are RGBA: alpha carries the layer's height (0..1) for
height-aware blending. Normal PNGs are tangent-space RGB. Every tile
wraps seamlessly; `scripts/gen_terrain_skins.py` mints them
deterministically (stdlib only) and `--check` writes nothing and exits
1 when a shipped tile differs.

### 3.3 Splat law output (TerrainGen.splat_skin_from)

The dictionary keeps the old keys and adds two:

| key | type | meaning |
|---|---|---|
| `splat` | Color | grass, dirt, rock, sand weights |
| `aux` | Vector2 | snow weight, bright multiplier |
| `splat2` | Vector2 | litter, scree weights |
| `tint` | Color | rgb multiplicative biome tint (mean ~1.0), a = wetness 0..1 |

`TerrainProvider.surface_sample` forwards all four keys; absent keys
default to `splat2 = Vector2(0, 0)`, `tint = Color(1, 1, 1, 0)` so a
provider with an old law still draws.

### 3.4 Shader (terrain_splat.gdshader)

- Reads the channels above; layers: grass, dirt, rock, sand, litter,
  scree (top projection, plus the shared wall blend on cliffs), snow
  overlay, rock triplanar.
- Height-aware blend: each layer sample contributes its alpha height to
  the blend weight, so sharp features (stones, cracks, ripples) win at
  the seams between two layers instead of a flat lerp.
- Biome tint: `albedo.rgb *= mix(vec3(1.0), v_tint.rgb, u_biome_tint)`;
  wetness `v_tint.a` darkens and tightens the surface
  (`u_wet_darken`, roughness lerp).
- Layer normals (`<slot>_n.png`) are sampled only when
  `u_layer_normals > 0.001` (HIGH tier), faded with `u_detail_fade_m`.
- Uniforms are bound in `GlobeClipmap._skin_material()`; tier values:
  `u_layer_normals` HIGH 1.0, MEDIUM/LOW 0.0; `u_biome_tint` HIGH 0.85,
  MEDIUM 0.75, LOW 0.6.

### 3.5 Exact near sampling (SectorCache bypass)

`SectorCache` gains a static bypass counter (`push_bypass`,
`pop_bypass`, `bypass_active`), keyed by the calling thread. While it
is above zero on that thread,
`get_value` returns null and `set_value` writes nothing, so every law
wrapped by the caches recomputes from its raw body at the exact
direction. The law is pure, so an exact sample equals the cached
sample's law value at that direction; only the quantization is gone.
The clipmap's near detail patch wraps its vertex loop in
push/pop bypass.

### 3.6 Near detail patch (clipmap)

- Automatic anchor centred on `_center_dir` (the same snapped lattice
  centre as the rings, so it is rigid between re-centres).
- Cell 3 m, half-extent 60 m on both axes, 4-cell margin (12 m).
- Drawn through the existing detail patch path: base triangles inside
  the core rectangle are cut, the margin blends height, splat, aux and
  tint into the base lattice sample, so the seam matches the coarse
  mesh.
- Rebuilt with the rings on re-centre (worker lane when `build_all`
  runs, incremental job otherwise).
- Gate: drawn-vs-law error under the player < 0.1 m (G10).

### 3.7 Sea shader (`game/data/shaders/sea_water.gdshader`)

- One spatial shader for the global shell and the clipmap's local sea
  sheets. Compatibility/WebGL2 safe: no depth or screen textures.
- Vertex: gentle swell on local sheets only (`u_local_sheet > 0.5`).
- Fragment: two scrolling ripple normal fields in planet-relative
  meters; Fresnel mix of `shallow_color` and `deep_color`; sky tint
  toward `sky_color` at grazing angles; sun glint from `sun_dir` and
  `sun_color`; depth from vertex `COLOR.a` (0 = shore, 1 = deep: 2 m
  saturates); a foam band where depth is near 0, broken by a noise
  field and the TIME-driven wave; alpha from `u_alpha` (authored look).
- The global shell (`WaterKit.build_sea_shell`, style `"shader": true`)
  uses it with vertex COLOR absent (reads white = deep). The clipmap's
  detail sea sheet writes `COLOR = (1, 1, 1, clamp(depth_m / 2.0, 0, 1))`
  and uses the same shader with `u_local_sheet = 1`.
- `<slot>_n` files are optional: a missing one leaves the layer plain.

### 3.8 Flora wind (`prop_layer.gd`)

- One vertex shader law for sway (grass blades, tufts, canopies): phase
  from the world position, sway grows with local height, driven by
  TIME. Implemented as `ShaderMaterial` with an inline shader (the
  existing grass/tuft/canopy material functions), no per-instance CPU
  work, `vertex_color_use_as_albedo` kept.
- Grass mesh: a clump of 5-7 tapered blades with base-to-tip colour
  gradient (darker roots, lighter tips), two crossed planes per blade.
- Gate: `test_foliage_look` pins the wind shader source and the blade
  mesh vertex count.

## 4. Lane ownership (no lane edits another lane's files)

| lane | owns | does not touch |
|---|---|---|
| **skins** | `scripts/gen_terrain_skins.py`, `game/data/textures/terrain/*`, `game/data/shaders/terrain_splat.gdshader`, `game/tests/test_terrain_splat_skin.gd` | `globe_clipmap.gd`, `terrain_gen.gd`, `terrain_provider.gd` |
| **biome law** | `game/scenes/worlds/terrain_gen.gd`, `game/scenes/worlds/terrain_provider.gd`, `game/core/world/ground_provider.gd`, new `game/tests/probe_biome_skin.gd` | clipmap, shader, textures, `test_terrain_splat_skin.gd` |
| **LOD engine** | `game/scenes/worlds/globe_clipmap.gd`, `game/core/frame/kv/sector_cache.gd`, `game/tests/probe_clipmap.gd` | terrain_gen, shader, water, prop_layer |
| **water** | new `game/data/shaders/sea_water.gdshader`, `game/core/world/water_kit.gd`, `game/scenes/worlds/globe_world.gd` (`_build_water` only), new `game/tests/test_sea_water.gd` | clipmap, terrain_gen, shader `terrain_splat` |
| **flora** | `game/core/world/prop_layer.gd`, new `game/data/shaders/foliage_wind.gdshader`, new `game/tests/test_foliage_look.gd` | world content data, clipmap, terrain_gen |
| **parent** | `labs/prd-terrain-aaa.md`, `labs/prd-clipmap.md`, integration, preview captures, commit and push | lane files unless a merge fix is needed |

## 5. Workflows

- **Assets**: `python3 scripts/gen_terrain_skins.py` (and `--check`).
- **Focus checks** (direct):
  `cd game && /tmp/godot --headless --path . --script res://tests/<name>.gd`
- **Gates**: `probe_clipmap`, `test_terrain_splat_skin`, `probe_biome_skin`,
  `test_sea_water`, `test_foliage_look`, plus the existing world gates:
  `probe_starter_village`, `test_village_frames`, `test_village_look`,
  `test_capitol_reach`, `probe_prop_layer`, `test_quality_tier`,
  `probe_ground_sample`, `test_biome_reachability`.
- **Preview**: `SYN_VIEW_FRAME=... /tmp/b2start.sh 0.25 <label>` at
  1280x720, noon; capture to `game/captures/agent/see_<label>_001.png`.
- **PR flow**: one draft PR for the program; lanes push to the same
  branch as their files land; parent integrates, runs gates, captures.
