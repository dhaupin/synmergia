// THE TERRAIN SKIN SHADER (the AAA terrain pass, labs/prd-terrain-aaa.md 3.4):
// six ground layers plus snow, blended by the mesh's per-vertex weights:
//   COLOR   = (grass, dirt, rock, sand)
//   UV      = (litter, scree)
//   UV2     = (snow weight, bright multiplier)
//   CUSTOM0 = (biome tint rgb, wetness 0..1)
// The weights derive from the SAME law the splat exports
// (TerrainGen.splat_skin_from), so the shader only samples; it never
// re-decides a biome. Every albedo tile carries its layer height in alpha
// and a matching tangent normal map (u_layer_normals, HIGH tier only).
//
// PASS 3 (terrain/biome pass): the old cliff factor read the MODEL vertex
// normal's Y (1 - NORMAL.y). The clipmap carries a RADIAL vertex normal on
// every vertex, so NORMAL.y is latitude, not slope: at the boot seat (the
// planet's +X axis) flat ground read 100% "cliff" and 65% of the grass/dirt/
// sand blend came from a world-axis side projection that is degenerate there
// -- the visible mowed stripes and blotches. The fragment stage now derives
// the real facet tilt from the screen-space derivatives of the view-space
// position, and every wall projection uses an orthonormal tangent frame
// (east/north of the ground plane), so no world axis is ever degenerate.
// License note (T139): the seven tiles are real CC0 scanned PBR sets from
// Poly Haven and ambientCG (albedo + height alpha, OpenGL tangent normal),
// resampled to 512 px; per-slot sources and licences are in CREDITS.md.
shader_type spatial;

// WEBGL2 SAFE LAYER ARRAYS: the old shader declared fifteen sampler2D
// uniforms (7 albedo + 7 normals + detail). The Compatibility renderer
// reserves 9 of WebGL2's 16 texture units for the scene (shadow atlas,
// lightmap, reflection, screen/depth), leaving only SEVEN custom units;
// a 15-sampler material failed to link on the web client and the ground
// drew as a flat white fallback sheet. All seven ground layers now ride one
// Texture2DArray (albedo + alpha height) and one normal Texture2DArray,
// plus the shared detail normal: 3 texture units, safe everywhere.
uniform sampler2DArray tex_layers : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2DArray tex_layers_n : hint_normal, filter_linear_mipmap, repeat_enable;
// Layer order in both arrays (bound by globe_clipmap._bind_skin_array).
const float L_GRASS = 0.0;
const float L_DIRT = 1.0;
const float L_ROCK = 2.0;
const float L_SAND = 3.0;
const float L_LITTER = 4.0;
const float L_SCREE = 5.0;
const float L_SNOW = 6.0;
// LAYER NORMALS (HIGH tier only): one tangent-space normal per ground
// layer, matched to the albedo's height channel, carried as layers of
// tex_layers_n. LOW/MEDIUM bind u_layer_normals = 0 and pay no fetch.
uniform float u_layer_normals : hint_range(0.0, 1.0) = 0.0;
// NEAR-FIELD DETAIL NORMAL: a real tangent-space normal map of fine ground
// relief (pebbles, grit, strata ripples) sampled on the ground plane at a
// ~2 m tile and faded out with distance.
uniform sampler2D tex_detail_n : hint_normal, filter_linear_mipmap, repeat_enable;
uniform float u_detail_normal : hint_range(0.0, 1.0) = 0.6;
// Meters per texture tile at ground level.
uniform float u_tile_meters : hint_range(0.5, 64.0) = 6.0;
// Cliff ambience: how much the side projection blends in on steep
// faces (the rock layer reads triplanar, the soft layers stay top).
uniform float u_cliff_mix : hint_range(0.0, 1.0) = 0.65;
// MACRO VARIATION: a second, larger tile broken in at this weight so the
// 6 m repeat never reads as a grid. The second sample is rotated off the
// lattice axes and offset per layer (see the ROT_* constants), and the
// weight stays near u_macro_mix everywhere (no noisy base/wide switching,
// which read as mid-distance blotches).
uniform float u_macro_mix : hint_range(0.0, 0.8) = 0.62;
uniform float u_macro_scale : hint_range(1.5, 8.0) = 4.6;
// Low-frequency brightness drift (0 = flat): neighbouring patches of the
// same biome read as different ground instead of one painted sheet.
uniform float u_macro_tone : hint_range(0.0, 0.5) = 0.18;
// MID-SCALE DRY/LUSH DRIFT: a second, smaller slow field shifts colour
// temperature (sun-bleached yellow-green against deep cool green), so a
// uniform biome gets natural wet/dry patches at ~30 m instead of one hue.
uniform float u_patch_tone : hint_range(0.0, 0.4) = 0.16;
// CRAG STRATA: ledge shading on steep rock faces (dark crevices, pale
// ledges) from a slow banded field, so cliffs read as layered stone.
uniform float u_crag_strata : hint_range(0.0, 1.0) = 0.6;
// STRATA TINT: warm/cool banding on top of the ledge shading, so layered
// cliffs separate by mineral tone instead of only by brightness.
uniform float u_strata_tint : hint_range(0.0, 0.5) = 0.22;
// GROUND GAIN: the skins are authored dark so a slope in shade read as a
// near-black wall. One gain lifts the whole skin without touching the
// splat law or the palette.
uniform float u_ground_gain : hint_range(0.5, 2.5) = 1.0;
// BIOME TINT: the per-vertex biome tint (CUSTOM0.rgb, mean ~1.0) shifts
// the blended layer colour toward the biome's authored ground colour, so
// each biome reads as its own place (forest, savanna, taiga, tundra).
uniform float u_biome_tint : hint_range(0.0, 1.0) = 0.75;
// WETNESS: CUSTOM0.a darkens the surface and tightens its rough response
// (rain-soaked river banks, tidal rock).
uniform float u_wet_darken : hint_range(0.0, 1.0) = 0.35;
// WET SHEEN: a soft specular lift on wet ground (CUSTOM0.a) beside the darken.
uniform float u_wet_sheen : hint_range(0.0, 1.0) = 0.45;
// SNOW SPARKLE: fine glints and roughness breaks on snow-covered ground
// (no extra texture fetch; fades out with distance).
uniform float u_snow_sparkle : hint_range(0.0, 1.0) = 0.35;
// HEIGHT-AWARE BLEND: each layer sample contributes its alpha height to
// the blend weight, so stones, cracks and ripples win at layer seams
// instead of a flat lerp. 0 = plain linear blend.
uniform float u_height_blend : hint_range(0.0, 1.0) = 0.65;
// DETAIL RELIEF: the ground had five albedo skins and a flat vertex normal,
// so at walking distance it read as printed paper -- every pebble and tuft the
// skins DRAW had no light response. This bumps the normal from the blended
// albedo's own gradient (a screen-space bump: no tangent basis, no extra
// texture fetch, two derivatives).
uniform float u_detail_bump : hint_range(0.0, 2.0) = 0.6;
// NEAR-FIELD GRAIN: a fine procedural field (~0.6 m cells) broken in only
// close to the camera, so the ground between blade clumps carries visible
// grain instead of reading as one flat green sheet under the grass carpet.
uniform float u_grain : hint_range(0.0, 0.5) = 0.16;
// Warm/cool near-field patches: sun-bleached yellow-green against deep
// cool green at the same fine scale.
uniform float u_warm_patch : hint_range(0.0, 1.0) = 0.5;
// Skin saturation: pulled below 1.0 for the meadow retune -- the tile and the
// green biome tint together read as neon lime at full lift.
uniform float u_skin_saturation : hint_range(0.5, 2.0) = 0.88;
// The relief fades with distance: a bump derived from a mip-flattened texture
// is noise once a texel is bigger than a pixel, and the far ring must stay
// calm and cheap.
uniform float u_detail_fade_m : hint_range(20.0, 400.0) = 120.0;
// The ground plane's tangent frame at the boot seat (the clipmap's spawn
// direction, bound in _skin_material). Projected in METRES, so u_tile_meters
// means the same thing in every direction.
uniform vec3 u_frame_east = vec3(0.0, 0.0, 1.0);
uniform vec3 u_frame_north = vec3(0.0, 1.0, 0.0);
// THE PLANET CENTRE (world space): the clipmap's vertices are planet-relative
// (scaled by the planet radius), but the floating-origin shift moves the
// whole world root, so the radial up and every projection must read the
// position relative to the planet centre -- not the shifted world origin.
uniform vec3 u_planet_center = vec3(0.0, 0.0, 0.0);
// How much the lit normal follows the real surface facet instead of the
// radial up. 1 = full slope shading; 0 = radial only (flat far hills).
uniform float u_facet_normal : hint_range(0.0, 1.0) = 1.0;
// Far rings carry gentle slopes; lift their lit tangential slope with
// distance so far ridges keep readable sun/shade faces instead of one flat
// horizon band. 1 = true slope; 2 = far hillshade exaggeration.
uniform float u_far_relief : hint_range(0.0, 4.0) = 2.8;
// MICRO-CAVITY AO: darkens crevices and lifts raised grains from the
// blended layer's own height (albedo.a), so stones, cracks and tufts read
// in 3D even on the tiers where the layer normals are off. No fetch.
uniform float u_cavity_ao : hint_range(0.0, 0.5) = 0.2;
// REGIONAL TONE (the horizon break): a very slow field (~250 m cells at the
// shipped tile scale) makes one valley or ridge read greener/cooler than
// the next, weighted in with distance so the far horizon is never one flat
// band. The 82 m macro tone is too fine to carry that far.
uniform float u_broad_tone : hint_range(0.0, 0.5) = 0.30;
// CLIFF ALTITUDE STRATA: stacked ledges keyed to the wall's own HEIGHT axis
// (the ground-plane fields barely change up a vertical wall) plus dark
// vertical seep streaks, so steep rock reads as layered stone up its face.
uniform float u_strata_alt : hint_range(0.0, 1.0) = 0.55;
// MEADOW HUE LEAN: the dry/lush field shifts GRASS-dominant ground toward
// deeper green (lush) or straw (dry), beyond the shared patch temperature.
uniform float u_meadow_lush : hint_range(0.0, 0.5) = 0.10;
// REGIONAL HUE DRIFT (top-10 win 3): a very slow ~400 m field shifts the
// ground's colour temperature between cool wet green and sun-warmed straw, so
// one valley or hillside reads different from the next across 50-400 m.
uniform float u_region_hue : hint_range(0.0, 0.4) = 0.16;
// WORN TRAILS (top-10 win 3): narrow packed-earth footpaths from the plaza to
// the gates and out into the hills. TerrainGen authors the segments; the
// clipmap binds them as planet-relative direction chords plus a half-width in
// metres, and the shader paints wear per fragment (no geometry, no sampler).
const int TRAIL_MAX = 16;
uniform int u_trail_count = 0;
uniform vec3 u_trail_a[TRAIL_MAX];
uniform vec3 u_trail_b[TRAIL_MAX];
uniform float u_trail_half[TRAIL_MAX];
uniform float u_trail_mix : hint_range(0.0, 1.0) = 1.0;
// LINEAR-space packed earth: a lifted warm mid-brown (red:green:blue ~
// 1:0.53:0.27). The noon daylight is strongly green/blue-heavy HDR, so a
// neutral brown renders olive-grey at noon (measured: tint 0.090,0.046,0.022
// came out (162,189,151) against (233,246,222) grass). The first cut wrote
// sRGB-looking numbers (0.52, 0.41, 0.28) into this linear uniform, so the
// ribbon came out lighter than the grass as a pale patch. The next cut
// (0.090, 0.012, 0.004, a near-black umber) then read as a black ribbon in a
// live morning frame ((28,25,27) against (63,86,51) grass). This value lifts
// every channel so the path reads as packed earth, warm brown, not near-black.
uniform vec3 u_trail_tint = vec3(0.180, 0.095, 0.048);
// NIGHT EARTH FLOOR: the deep umber above reads as packed earth in noon HDR,
// but under the night sky's dim ambient the lit ribbon crushed to pure black in
// live frames ((0,0,0) against (48,87,79) grass). An unlit earth fill (see
// EMISSION in the trail block) keeps the ribbon readable after dark. This is
// the FULL-NIGHT colour: GlobeWorld pushes it scaled by the sky clock each
// frame (0 through the day, 1 at deep night), so the noon earth is untouched.
// vec3(0) disables.
uniform vec3 u_trail_fill = vec3(0.250, 0.180, 0.100);
uniform vec3 u_trail_origin = vec3(1.0, 0.0, 0.0);
uniform float u_trail_reach_m = 1100.0;
uniform float u_planet_radius = 20000.0;
// AERIAL PERSPECTIVE (top-10 win 4): the far clipmap ring already rides the
// world's exponential fog; this adds a pale horizon airlight on the distant
// ground so far ridges fade toward the sky they sit under (tuned to the sky
// dome's day horizon). 0 disables; the near field (start_m) is untouched.
uniform float u_haze : hint_range(0.0, 1.0) = 0.55;
uniform vec3 u_haze_color = vec3(0.46, 0.56, 0.69);
uniform float u_haze_start_m : hint_range(0.0, 2000.0) = 160.0;
uniform float u_haze_full_m : hint_range(100.0, 6000.0) = 1800.0;
// CLOUD SHADOWS (top-10 win 4): soft drifting cloud patches over the
// mid-ground. Two octaves of the slow value-noise field in the ground plane
// drift with the wind (TIME); the mask darkens and cools the ground a little
// (never a hard black spot). 0 disables.
uniform float u_cloud_shadow : hint_range(0.0, 1.0) = 0.40;
uniform float u_cloud_scale : hint_range(0.0005, 0.05) = 0.0052;
uniform float u_cloud_speed : hint_range(0.0, 0.2) = 0.011;
uniform vec2 u_cloud_wind = vec2(0.86, 0.50);
uniform vec3 u_cloud_tint = vec3(0.62, 0.68, 0.78);
// BIOME EDGE BLENDING (top-10 win 5): the six layer weights arrive linearly
// interpolated between vertices, so band seams are ruled lines. A two-octave
// field with a ~u_biome_edge_m cell warps each MIXED weight (the w*(1-w) term
// is zero outside a transition), so a palette change blends over 20-40 m as
// an organic edge instead of a straight band. 0 disables.
uniform float u_biome_edge : hint_range(0.0, 1.0) = 0.45;
uniform float u_biome_edge_m : hint_range(4.0, 120.0) = 30.0;
// SHORE AND WATER EDGE (top-10 win 8): u_sea_radius is the SEA SURFACE's
// radial distance from the planet centre (planet radius + draw lift + sea
// level, metres); <= 0.0 disables the whole shore block (worlds with no sea).
uniform float u_sea_radius = -1.0;
uniform float u_shore_mix : hint_range(0.0, 1.0) = 1.0;
uniform float u_shore_wet_m : hint_range(0.0, 6.0) = 1.8;
uniform float u_shore_foam_m : hint_range(0.0, 2.0) = 0.45;
uniform vec3 u_wet_sand_tint = vec3(0.58, 0.55, 0.50);
uniform vec3 u_shore_tint = vec3(0.10, 0.26, 0.26);
uniform vec3 u_foam_color = vec3(0.80, 0.86, 0.88);
// PUDDLES (top-10 win 8): rain-filled shallow dips on flat meadow ground.
// 0 disables (the clipmap binds the tier value only in worlds with a sea).
uniform float u_puddle : hint_range(0.0, 1.0) = 0.0;
uniform vec3 u_puddle_tint = vec3(0.30, 0.40, 0.48);
// DISTANT MEADOW BLEND (T144): past the grass stop radius the splat ground
// reads as meadow canopy colour instead of bare scanned tile. The same
// weights the grass law uses drive it (grass channel w.r, splat wetness and
// tint, the dry/lush patch field): lush green, olive and straw gold tones
// that match the grass tips' own paint. u_meadow_far is the blend strength
// (0 disables); start/end are camera distances in metres, bound by the
// clipmap from the tier's grass stop radius (0.85x and 1.6x). No instances.
uniform float u_meadow_far : hint_range(0.0, 1.0) = 0.0;
uniform float u_meadow_far_start : hint_range(1.0, 400.0) = 110.0;
uniform float u_meadow_far_end : hint_range(2.0, 800.0) = 210.0;
// PER-BIOME GROUND MIX (T146): 0 disables the near-field biome palette lean
// (dry savanna gold/olive, lush near water, cold grey-green high ground, warm
// gravel on the sand/litter strip). Bound by the clipmap at 1.0.
uniform float u_ground_mix : hint_range(0.0, 1.0) = 1.0;
// CLIFF CRACKS (T149): dark crack lines running down steep rock faces, and
// the stronger bedded strata bands in the crag block.
uniform float u_cliff_cracks : hint_range(0.0, 1.0) = 0.55;
// SANDY BEACH STRIP (T149): a pale sand band at the sea water edge, metres
// above the sea line, low slope only. 0 disables.
uniform float u_beach_strip : hint_range(0.0, 1.0) = 1.0;
uniform float u_beach_strip_m : hint_range(0.2, 6.0) = 1.4;

varying vec3 v_world_pos;
varying vec3 v_view_pos;
varying vec3 v_world_normal;
varying vec4 v_tint;

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	// Camera-relative view position built from MODELVIEW_MATRIX (translation
	// applied on the CPU in double precision): derivatives of v_world_pos
	// quantize at 20 km planet coordinates and stipple the detail bump.
	v_view_pos = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	// The clipmap bakes smooth area-weighted slope normals into NORMAL; the
	// shader lights hills with them (no screen-space derivative noise).
	v_world_normal = normalize(mat3(MODEL_MATRIX) * NORMAL);
	// CUSTOM0 = biome tint rgb + wetness. A mesh that carries no custom
	// channel reads zero: fall back to a neutral tint, never black.
	v_tint = CUSTOM0;
	if (v_tint.r + v_tint.g + v_tint.b < 0.001) {
		v_tint = vec4(1.0, 1.0, 1.0, 0.0);
	}
}

// A cheap value-noise field for the slow fields: smooth, no extra fetches.
float _hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}


float _macro_tone(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = _hash(i);
	float b = _hash(i + vec2(1.0, 0.0));
	float c = _hash(i + vec2(0.0, 1.0));
	float d = _hash(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}


// ANTI-TILING ROTATIONS: a 90-degree rotation is lattice-preserving, so the
// old vec2(-uv.y, uv.x) macro sample was still aligned with the 6 m grid.
// Each layer now breaks its tile with a rotation off the lattice axes, its
// own offset and its own scale multiple, so no two layers' macro lattices
// line up. No extra sampler fetch: every layer still samples its tile
// exactly twice (base + wide).
const mat2 ROT_GRASS = mat2(vec2(0.8, -0.6), vec2(0.6, 0.8));
const mat2 ROT_DIRT = mat2(vec2(0.9239, -0.3827), vec2(0.3827, 0.9239));
const mat2 ROT_SAND = mat2(vec2(0.6, -0.8), vec2(0.8, 0.6));
const mat2 ROT_LITTER = mat2(vec2(0.986, -0.165), vec2(0.165, 0.986));
const mat2 ROT_SCREE = mat2(vec2(0.866, -0.5), vec2(0.5, 0.866));
const mat2 ROT_SNOW = mat2(vec2(0.7071, 0.7071), vec2(-0.7071, 0.7071));
const mat2 ROT_ROCK = mat2(vec2(0.8192, -0.5736), vec2(0.5736, 0.8192));
// The slow colour fields ride their own rotated frame and non-integer tile
// multiples, so their cell edges never line up with the tile grid either.
const mat2 ROT_FIELD = mat2(vec2(0.866, -0.5), vec2(0.5, 0.866));


// One layer, two samples: the near tile plus a wide tile rotated off the
// lattice by `rot`, scaled by u_macro_scale * scale_mul and shifted by
// `off`. `wphase` is a per-layer constant nudge (not noise) so the macro
// weight stays near u_macro_mix across the whole ground -- a noisy weight
// switched whole regions base->wide and read as mid-distance blotches. The
// sample's alpha is the layer height (0..1) for the height-aware blend.
vec4 _layer(sampler2DArray tex, float layer, vec2 uv, mat2 rot, vec2 off, float scale_mul, float wphase) {
	vec2 wuv = rot * uv / (u_macro_scale * scale_mul) + off;
	// TILE BEND: a slow field bends the base sample off the straight 6 m
	// lattice, so neighbouring tiles no longer meet on a grid line and the
	// repeat reads as one continuous sward. No extra texture fetch.
	vec2 bend = vec2(_macro_tone(wuv * 1.3 + vec2(4.7, 1.3)), _macro_tone(wuv * 1.3 + vec2(9.2, 6.1))) - 0.5;
	vec4 base = texture(tex, vec3(uv + bend * 0.14, layer));
	vec4 wide = texture(tex, vec3(wuv, layer));
	float wmix = clamp(u_macro_mix * (0.82 + 0.2 * wphase), 0.0, 0.85);
	return mix(base, wide, wmix);
}


// ONE WALL LAW: a soft layer blends its top plane into the facet's wall
// plane by the same wall-mix the rock uses (two wall planes blended by
// wall_mix), so grass, dirt, sand, litter, scree and rock never switch
// projection at different thresholds. Top and wall both ride the layer's
// anti-tiling frame.
vec4 _soft(sampler2DArray tex, float layer, vec2 ground_uv, vec2 wall_a, vec2 wall_b, float wall_mix, float cliff, mat2 rot, vec2 off, float scale_mul, float wphase) {
	vec4 top = _layer(tex, layer, ground_uv, rot, off, scale_mul, wphase);
	vec4 wall = mix(_layer(tex, layer, wall_a / u_tile_meters, rot, off + vec2(0.13, 0.29), scale_mul, wphase), _layer(tex, layer, wall_b / u_tile_meters, rot, off + vec2(0.47, 0.61), scale_mul, wphase), clamp(wall_mix, 0.0, 1.0));
	return mix(top, wall, clamp(cliff, 0.0, 1.0));
}


// Rock triplanar: top rides the frame ground plane, walls ride the two
// vertical planes of the tangent frame (tn/un and bn/un), blended by the
// facet's own wall direction. Walls get the same anti-tiling break as the
// soft layers (no raw single-phase wall fetch). No world axis is degenerate.
vec4 _tri(sampler2DArray tex, float layer, vec2 ground, vec2 wall_a, vec2 wall_b, float wall_mix, float oxy, mat2 rot, vec2 off, float scale_mul, float wphase) {
	vec4 top = _layer(tex, layer, ground / u_tile_meters, rot, off, scale_mul, wphase);
	vec4 wall = mix(_layer(tex, layer, wall_a / u_tile_meters, rot, off + vec2(0.13, 0.29), scale_mul, wphase), _layer(tex, layer, wall_b / u_tile_meters, rot, off + vec2(0.47, 0.61), scale_mul, wphase), clamp(wall_mix, 0.0, 1.0));
	return mix(top, wall, clamp(oxy, 0.0, 1.0));
}


// The height-aware weight of one layer sample: a higher feature (0..1 in
// the tile's alpha) claims more of the blend at a seam.
float _hw(float weight, vec4 sample) {
	return weight * (1.0 + u_height_blend * (sample.a - 0.5) * 1.6);
}


void fragment() {
	// THE SPLAT CHANNELS: COLOR = (grass, dirt, rock, sand), UV = (litter,
	// scree), UV2 = (snow, bright).
	vec4 w = COLOR;
	w = clamp(w, 0.0, 1.0);
	vec2 w2 = clamp(UV, 0.0, 1.0);
	float wsum = max(w.r + w.g + w.b + w.a + w2.x + w2.y, 0.001);
	w /= wsum;
	w2 /= wsum;
	vec3 pos = v_world_pos;
	vec3 ppos = pos - u_planet_center;
	vec3 vpos = v_view_pos;
	// THE GROUND PLANE: the boot seat's tangent frame, in metres. Every top
	// projection below reads `ground` instead of pos.xz, so neither axis is
	// degenerate at the spawn (the spawn IS the frame's boolean origin).
	vec2 ground = vec2(dot(ppos, u_frame_east), dot(ppos, u_frame_north));
	// BIOME EDGE BLENDING (top-10 win 5): the layer weights arrive linearly
	// interpolated between vertices, so two biomes meet on a ruled seam. A
	// ~30 m two-octave field warps the seam by nudging each MIXED weight (the
	// w*(1-w) term is zero outside a transition, so a pure vertex is never
	// touched), and the weights are renormalized; the palette change then
	// blends over 20-40 m as an organic edge instead of a straight band.
	if (u_biome_edge > 0.001) {
		vec2 edge_p = ROT_FIELD * ground;
		float edge_a = _macro_tone(edge_p / u_biome_edge_m + vec2(3.3, 8.1));
		float edge_b = _macro_tone(edge_p / (u_biome_edge_m * 0.37) + vec2(9.1, 2.7));
		float edge_k = ((edge_a * 0.68 + edge_b * 0.32) - 0.5) * 2.0 * u_biome_edge * 1.35;
		w = clamp(w + w * (1.0 - w) * edge_k, 0.0, 1.0);
		w2 = clamp(w2 + w2 * (1.0 - w2) * edge_k, 0.0, 1.0);
		float edge_sum = max(w.r + w.g + w.b + w.a + w2.x + w2.y, 0.001);
		w /= edge_sum;
		w2 /= edge_sum;
	}
	// THE TANGENT FRAME: radial up plus the ground plane's east/north
	// projected onto the horizon (orthonormal, so the wall projections vary
	// on both axes wherever the face is).
	vec3 wup = normalize(ppos);
	vec3 wt = u_frame_east - wup * dot(u_frame_east, wup);
	if (dot(wt, wt) < 0.000001) {
		wt = u_frame_north - wup * dot(u_frame_north, wup);
	}
	wt = normalize(wt);
	vec3 wb = cross(wup, wt);
	// THE SLOPE NORMAL (lit hills): the clipmap's smooth vertex normal is the
	// real terrain surface normal; orient it outward, then carry it into view
	// space. Measured against radial up: 0 on level ground, 1 on a wall.
	vec3 face_w = normalize(v_world_normal);
	if (dot(face_w, wup) < 0.0) {
		face_w = -face_w;
	}
	// Far hillshade: the far rings' true slope averages only a few degrees,
	// so lift the tangential normal with distance for the ALBEDO hill form
	// below. The lighting normal stays the TRUE smooth slope normal: a lifted
	// lighting normal tips past the sun at low light and drops whole facets
	// to ambient-only (flat dark-teal polygons at a low sun). `slope` below
	// still measures the real normal for snow breaks and rock walls.
	float far_mix = smoothstep(u_detail_fade_m * 0.5, u_detail_fade_m * 4.0, length(vpos));
	float far_lift = mix(1.0, u_far_relief, far_mix);
	vec3 face_lit = normalize(wup * dot(face_w, wup) + (face_w - wup * dot(face_w, wup)) * far_lift);
	vec3 n_view = normalize((VIEW_MATRIX * vec4(face_w, 0.0)).xyz);
	vec3 up_view = normalize((VIEW_MATRIX * vec4(wup, 0.0)).xyz);
	float slope = clamp(1.0 - dot(n_view, up_view), 0.0, 1.0);
	// Which wall plane the facet faces (for the triplanar wall projection).
	vec3 wt_view = normalize((VIEW_MATRIX * vec4(wt, 0.0)).xyz);
	vec3 wb_view = normalize((VIEW_MATRIX * vec4(wb, 0.0)).xyz);
	float wall_x = abs(dot(n_view, wt_view));
	float wall_y = abs(dot(n_view, wb_view));
	float wall_mix = wall_y / max(wall_x + wall_y, 0.0001);
	// Wall-plane coordinates in metres (tn = side, un = up along the radial).
	vec2 wall_a = vec2(dot(ppos, wt), dot(ppos, wup));
	vec2 wall_b = vec2(dot(ppos, wb), dot(ppos, wup));
	// Steep faces read the side projection (cliff ambience); the rest
	// samples the top plane so grass mowing stripes stay lawful.
	float cliff = slope * u_cliff_mix;
	// Each layer rides its own anti-tiling rotation, offset and scale
	// multiple so the 6 m lattice never aligns across layers.
	vec4 grass = _soft(tex_layers, L_GRASS, ground / u_tile_meters, wall_a, wall_b, wall_mix, cliff, ROT_GRASS, vec2(0.31, 0.17), 0.83, 0.31);
	vec4 dirt = _soft(tex_layers, L_DIRT, ground / u_tile_meters, wall_a, wall_b, wall_mix, cliff, ROT_DIRT, vec2(0.73, 0.11), 1.13, 0.72);
	vec4 sand = _soft(tex_layers, L_SAND, ground / u_tile_meters, wall_a, wall_b, wall_mix, cliff, ROT_SAND, vec2(0.19, 0.67), 0.91, 0.19);
	vec4 litter = _soft(tex_layers, L_LITTER, ground / u_tile_meters, wall_a, wall_b, wall_mix, cliff, ROT_LITTER, vec2(0.57, 0.43), 1.27, 0.58);
	vec4 scree = _soft(tex_layers, L_SCREE, ground / u_tile_meters, wall_a, wall_b, wall_mix, cliff, ROT_SCREE, vec2(0.07, 0.83), 1.07, 0.87);
	vec4 snow = _layer(tex_layers, L_SNOW, ground / (u_tile_meters * 2.0), ROT_SNOW, vec2(0.47, 0.29), 1.19, 0.44);
	vec4 rock = _tri(tex_layers, L_ROCK, ground, wall_a, wall_b, wall_mix, cliff, ROT_ROCK, vec2(0.23, 0.59), 1.0, 0.63);
	// HEIGHT-AWARE BLEND: a layer's weight is scaled by its own height so
	// raised features (stones, cracks, ripples) claim the seam.
	float hg = _hw(w.r, grass);
	float hd = _hw(w.g, dirt);
	float hr = _hw(w.b, rock);
	float hs = _hw(w.a, sand);
	float hl = _hw(w2.x, litter);
	float hc = _hw(w2.y, scree);
	float hsum = max(hg + hd + hr + hs + hl + hc, 0.0001);
	vec4 albedo = (grass * hg + dirt * hd + rock * hr + sand * hs + litter * hl + scree * hc) / hsum;
	// THE SNOW LAW RIDES: UV2.x is the vertex's snowline weight, same
	// factor the color law lerps toward the snow palette. The visual mix is
	// thinned on steep faces so rock ledges break through wind-scoured snow
	// instead of a white sheet painting over cliffs (the weight law stays
	// UV2.x; this is shading only).
	// UV2.x carries snow_cover * 0.85 (the colour law's snow cap), so a fully
	// snowed vertex tops out at 0.85. Remap that ceiling back to 1.0: at full
	// cover nothing of the noisy rock/scree tiles underneath may speckle
	// through, while partial snow still fades linearly with cover.
	float snow_raw = clamp(UV2.x, 0.0, 1.0);
	float snow_amt = clamp(snow_raw / 0.85, 0.0, 1.0);
	vec2 snow_p = ROT_FIELD * ground;
	// Wind-scoured rock shows only on truly steep faces and only in broad,
	// slow breaks -- per-pixel thinning mixed noisy scree into the snow and
	// turned slopes into blue-white confetti at any distance.
	float snow_steep = smoothstep(0.45, 0.95, slope);
	float snow_wind = smoothstep(0.52, 0.72, _macro_tone(snow_p / (u_tile_meters * 4.3) + vec2(9.1, 3.4)));
	float snow_break = snow_steep * snow_wind;
	float snow_visual = snow_amt * (1.0 - 0.60 * snow_break);
	// SNOW SHADING (the whiteout fix): snow is a surface, not a flat white
	// blend. The tile's height channel carries drift ridges/troughs; lift
	// crests warm and sink hollows into cool blue, plus one slow drift field
	// so broad snowfields vary between sun and shade. Tones stay below 1.0
	// so the day sun, macro tone and sparkle cannot clip the field to paper.
	float snow_drift = _macro_tone(snow_p / (u_tile_meters * 2.9) + vec2(21.3, 7.9));
	float snow_relief = clamp(0.5 + (snow.a - 0.5) * 0.9 + (snow_drift - 0.5) * 0.75, 0.0, 1.0);
	vec3 snow_lit = snow.rgb * mix(vec3(0.80, 0.86, 0.96), vec3(1.03, 1.02, 0.99), snow_relief);
	// Snowline breakup: where the cover is partial, a slow noise nibbles the
	// edges so snow fingers over rock and turf instead of ending on a contour.
	float snow_edge = smoothstep(0.42, 0.64, _macro_tone(snow_p / (u_tile_meters * 5.1) + vec2(4.7, 12.3)));
	snow_visual *= mix(1.0, 0.62 + 0.38 * snow_edge, clamp(1.0 - snow_amt, 0.0, 1.0));
	float snow_cover_w = clamp(snow_visual, 0.0, 1.0);
	albedo.rgb = mix(albedo.rgb, snow_lit, snow_cover_w);
	// THE BRIGHT LAW RIDES: UV2.y carries every per-vertex dimming the
	// color law applies after the biome blend (wet dim, foam wash,
	// waterfall seam, bluff shading) as one faithful multiplier.
	albedo.rgb *= clamp(UV2.y, 0.05, 2.0);
	// THE BIOME TINT: the per-vertex biome ground tint (CUSTOM0.rgb, mean
	// ~1.0) shifts the blended layers toward the biome's own colour.
	vec3 tint_rgb = clamp(v_tint.rgb, vec3(0.3), vec3(2.0));
	albedo.rgb *= mix(vec3(1.0), tint_rgb, u_biome_tint);
	// MICRO-CAVITY SHADING: the blend's height channel (albedo.a) is the
	// weighted layer height; crevices sink into shade and raised grains pick
	// up a touch of light, so the tiles' drawn pebbles and tufts read in 3D.
	// Under snow cover the cavity fades out (the snow mix above already
	// replaced rgb with its own drift relief), so snowfields stay clean.
	float cavity = clamp((albedo.a - 0.5) * 2.2, -1.0, 1.0);
	albedo.rgb *= 1.0 + cavity * u_cavity_ao * (1.0 - snow_cover_w);
	// WORN TRAILS: a packed-earth footpath along each authored chord. The
	// distance is measured in the TANGENT PLANE at the spawn hub (relative
	// vectors, metres via the planet radius): an acos(dot(wdir, tc)) on the
	// sphere quantizes to ~10 m steps in fp32 near the hub (dot rounds to 1.0
	// within ~7 m of the chord), so the gate trail painted a blocky swath
	// instead of a ribbon. A two-scale field wanders the edges (a slow bow
	// plus a ragged step) and a grit field breaks the ribbon up, so the path
	// reads trodden rather than ruled. The dirt layer supplies the packed
	// grain and height; the earth is the dark linear-space tint (darker in the
	// trodden core, drier at the lip), so it reads as earth, not a pale patch.
	// Snow hides it.
	float trail_cover = 0.0;
	if (u_trail_count > 0) {
		vec3 torel = normalize(ppos) - u_trail_origin;
		if (length(torel) * u_planet_radius < u_trail_reach_m) {
			float near_t = 0.0;
			float near_core = 0.0;
			for (int i = 0; i < u_trail_count; i++) {
				vec3 ra = u_trail_a[i] - u_trail_origin;
				vec3 rb = u_trail_b[i] - u_trail_origin;
				vec3 rd = rb - ra;
				float tt = clamp(dot(torel - ra, rd) / max(dot(rd, rd), 0.000000000001), 0.0, 1.0);
				float dm = length(torel - (ra + rd * tt)) * u_planet_radius;
				float hw = u_trail_half[i];
				float wander = (_macro_tone(ground * 0.21 + vec2(2.1, 7.3)) - 0.5) * hw * 0.8
					+ (_macro_tone(ground * 0.83 + vec2(5.4, 1.9)) - 0.5) * hw * 0.3;
				float ad = abs(dm + wander);
				float w_seg = 1.0 - smoothstep(hw * 0.50, hw * 1.25, ad);
				float c_seg = 1.0 - smoothstep(0.0, hw * 0.70, ad);
				near_t = max(near_t, w_seg);
				near_core = max(near_core, c_seg);
			}
			if (near_t > 0.001) {
				float worn = _macro_tone(ground * 0.14 + vec2(9.4, 3.1));
				float grit = _macro_tone(ground * 1.3 + vec2(4.7, 8.2));
				float trail_w = clamp(near_t * (0.90 + 0.16 * worn) - (1.0 - smoothstep(0.35, 0.75, grit)) * 0.08, 0.0, 1.0);
				trail_w *= 1.0 - snow_cover_w;
				float tone = mix(0.84, 1.08, near_core) * (0.78 + 0.44 * dirt.a) * (0.86 + 0.28 * grit);
				vec3 earth = mix(dirt.rgb * 0.30, u_trail_tint * tone, 0.85);
				trail_cover = trail_w * u_trail_mix;
				albedo.rgb = mix(albedo.rgb, earth, trail_cover);
				// NIGHT EARTH FLOOR: a small unlit earth fill so the packed-earth
				// ribbon never crushes to black under the night sky; it is
				// negligible beside the noon sun (see u_trail_fill).
				EMISSION = u_trail_fill * trail_cover * (0.62 + 0.38 * grit) * mix(0.88, 1.04, near_core);
			}
		}
	}
	// THE MACRO TONE: one slow field over the whole ground (~82 m cell at
	// the shipped tile scale), so neighbouring patches of the same biome
	// differ instead of reading as one flat sheet. The field is rotated off
	// the ground axes and scaled by a non-integer tile multiple so its cell
	// edges never line up with the 6 m tile lattice.
	vec2 field_p = ROT_FIELD * ground;
	float tone = _macro_tone(field_p / (u_tile_meters * 13.7) + vec2(3.1, 8.7));
	albedo.rgb *= 1.0 - u_macro_tone + u_macro_tone * 2.0 * tone;
	// REGIONAL TONE (horizon break): a ~250 m field separates one valley or
	// ridge from the next; weighted harder far from the camera where the 82 m
	// macro tone is too fine to read, so distant hills are not one flat band.
	float broad = _macro_tone(field_p / (u_tile_meters * 41.3) + vec2(17.9, 2.3));
	float broad_w = mix(0.65, 1.0, far_mix);
	albedo.rgb *= 1.0 + (broad - 0.5) * u_broad_tone * broad_w;
	albedo.rgb *= mix(vec3(1.0), mix(vec3(0.95, 0.99, 1.05), vec3(1.05, 1.01, 0.95), smoothstep(0.32, 0.68, broad)), u_broad_tone * 2.4 * broad_w);
	// THE DRY/LUSH DRIFT: a mid-scale field shifts colour temperature
	// between sun-bleached yellow-green and deep cool green, so grassland
	// has natural wet/dry patches at ~26 m instead of one painted hue.
	float patch = _macro_tone(field_p / (u_tile_meters * 4.3) + vec2(11.3, 5.7));
	albedo.rgb *= mix(vec3(1.0), mix(vec3(0.93, 0.98, 1.05), vec3(1.07, 1.02, 0.93), patch), u_patch_tone * 2.0);
	// MEADOW HUE LEAN: grass-dominant ground gets its own dry/lush hue shift
	// (deep green under lush patches, straw under dry ones) weighted by the
	// grass channel, so meadows have local character instead of one average.
	vec3 meadow_tint = mix(vec3(0.95, 1.05, 0.92), vec3(1.06, 1.00, 0.89), patch);
	albedo.rgb *= mix(vec3(1.0), meadow_tint, w.r * u_meadow_lush * 2.0);
	// REGIONAL HUE DRIFT: a ~400 m field leans cool wet green on some hillsides
	// and sun-warmed straw on the next, so 50-400 m never repeats one hue.
	float region = _macro_tone(field_p / (u_tile_meters * 66.0) + vec2(5.7, 11.3));
	vec3 region_tint = mix(vec3(0.93, 1.01, 0.96), vec3(1.06, 1.01, 0.92), smoothstep(0.30, 0.70, region));
	albedo.rgb *= mix(vec3(1.0), region_tint, u_region_hue * broad_w);
	// THE CRAG STRATA: steep rock faces get ledge shading from a banded
	// slow field -- dark crevices and pale ledges -- so cliffs read as
	// layered stone instead of a stretched noise sheet.
	// ROUND 31: crag strata only on real cliff faces (slope gate), never on
	// the rolling Emberreach hillsides where it read as contour lines.
	float crag = smoothstep(0.30, 0.58, slope) * clamp(w.b * 1.3, 0.0, 1.0) * u_crag_strata;
	if (crag > 0.001) {
		float ledge = _macro_tone(vec2(ground.x * 0.055 + ground.y * 0.012, ground.y * 0.024) + vec2(1.7, 4.2));
		albedo.rgb *= mix(vec3(1.0), vec3(0.80 + 0.42 * ledge), crag);
		// Warm/cool mineral banding on the same steep faces (planet positions).
		float band = _macro_tone(vec2(ground.x * 0.031 - ground.y * 0.019, ground.y * 0.043) + vec2(6.3, 2.9));
		vec3 strata_tone = mix(vec3(0.93, 0.98, 1.07), vec3(1.09, 1.01, 0.91), band);
		albedo.rgb *= mix(vec3(1.0), strata_tone, crag * u_strata_tint);
		// ALTITUDE STRATA + SEEP STREAKS: the ground-plane fields above barely
		// change up a vertical wall, so stacked ledges key off the wall's own
		// HEIGHT axis (planet-relative altitude) warped by a slow ground field;
		// a vertically stretched field draws dark water-seep streaks down it.
		float alt = dot(ppos, wup);
		float warp = _macro_tone(ground * 0.019 + vec2(3.7, 8.1));
		float alt_band = _macro_tone(vec2(alt * 0.21 + warp * 4.4, ground.x * 0.026 + ground.y * 0.033) + vec2(2.3, 5.9));
		float ledge_alt = smoothstep(0.30, 0.72, alt_band);
		albedo.rgb *= mix(vec3(1.0), vec3(0.82 + 0.34 * ledge_alt), crag * u_strata_alt);
		float seep = _macro_tone(vec2(ground.x * 0.42 + ground.y * 0.35, alt * 0.045) + vec2(9.4, 1.3));
		albedo.rgb *= mix(1.0, 0.84, smoothstep(0.58, 0.86, seep) * crag * u_strata_alt);
		// T149 BEDDED STRATA + CRACKS: distinct horizontal beds on the wall's
		// own height axis (warm/cool mineral bands with a dark seam between),
		// and thin dark cracks running down the face. A vertical cliff shows
		// layered, cracked stone instead of one flat colour.
		float bed = _macro_tone(vec2(alt * 0.52 + warp * 3.1, ground.x * 0.022 + ground.y * 0.030) + vec2(4.3, 7.9));
		float bed_k = smoothstep(0.32, 0.68, bed);
		albedo.rgb *= mix(vec3(1.0), mix(vec3(0.80, 0.83, 0.88), vec3(1.16, 1.09, 0.96), bed_k), crag * 0.34);
		float bed_seam = 1.0 - smoothstep(0.0, 0.045, abs(bed - 0.5));
		albedo.rgb *= 1.0 - bed_seam * crag * 0.16;
		float crack_n = _macro_tone(vec2(ground.x * 0.52 + ground.y * 0.46, alt * 0.085) + vec2(2.7, 9.1));
		float crack = 1.0 - smoothstep(0.0, 0.030, abs(crack_n - 0.50));
		albedo.rgb *= 1.0 - crack * u_cliff_cracks * 0.52 * smoothstep(0.42, 0.78, slope) * smoothstep(0.25, 0.70, w.b);
	}
	// T154 CLIFF READ AT DISTANCE: the vertex splat was painted with a fixed
	// gentle steep, so a real wall can carry under a third rock weight while
	// its smooth normal (slope) knows it is a 50-70 degree face. Let the real
	// slope claim the wall for rock, then stack beds, seams, joints and ledge
	// shading at a strength that survives 55-130 m: thicker bedding planes on
	// the wall's own height (tilted and warped so they are not level contours),
	// dark undercut seams, meandering vertical joints, warm granite against
	// cool shadow beds, and a normal tilt on every ledge lip so the sun
	// separates shelf from undercut instead of one flat shading.
	// ROUND 31: T154 also claimed rolling hills (slope 0.10-0.34) and its
	// altitude beds drew contour streaks + a dark-to-pale slope cap band.
	// It now starts on true cliff faces only, with more lateral warp so the
	// remaining beds wander instead of ringing the hill.
	float t154_rock = smoothstep(0.32, 0.60, slope) * (1.0 - snow_cover_w);
	float t154_str = t154_rock * smoothstep(0.42, 0.68, slope);
	float t154_wob = 0.5;
	float t154_bx = 0.0;
	float t154_bz = 0.0;
	float t154_ledge_n = 0.0;
	if (t154_str > 0.001) {
		albedo.rgb = mix(albedo.rgb, rock.rgb * vec3(1.16, 1.07, 0.93), t154_rock * 0.86);
		float t154_s = mix(wall_a.x, wall_b.x, wall_mix);
		float t154_alt = dot(ppos, wup);
		t154_wob = _macro_tone(vec2(t154_s * 0.040 + 3.7, t154_alt * 0.028 + 8.1));
		t154_bx = t154_alt * 0.20 + t154_s * 0.12 + t154_wob * 4.0;
		t154_bz = t154_s * 0.030 + 4.9;
		float t154_bed = _macro_tone(vec2(t154_bx, t154_bz) + vec2(2.3, 6.1));
		float t154_led = smoothstep(0.28, 0.74, t154_bed);
		albedo.rgb *= mix(vec3(1.0), mix(vec3(0.58, 0.63, 0.74), vec3(1.32, 1.21, 1.02), t154_led), t154_str * 0.58);
		float t154_seam = smoothstep(0.04, 0.16, t154_led) * (1.0 - smoothstep(0.16, 0.46, t154_led));
		albedo.rgb *= 1.0 - t154_seam * t154_str * 0.38;
		float t154_j1 = _macro_tone(vec2(t154_s * 0.150 + t154_wob * 0.55, t154_alt * 0.022) + vec2(9.1, 2.3));
		float t154_c1 = 1.0 - smoothstep(0.0, 0.105, abs(t154_j1 - 0.50));
		float t154_g1 = 1.0 - smoothstep(0.0, 0.26, abs(t154_j1 - 0.50));
		float t154_j2 = _macro_tone(vec2(t154_s * 0.47 + t154_wob * 0.30, t154_alt * 0.045) + vec2(1.7, 7.3));
		float t154_c2 = 1.0 - smoothstep(0.0, 0.065, abs(t154_j2 - 0.50));
		float t154_cfade = 1.0 - smoothstep(140.0, 340.0, length(vpos));
		albedo.rgb *= 1.0 - (t154_c1 * 0.62 + t154_g1 * 0.26 + t154_c2 * 0.44 * t154_cfade)
			* t154_str * u_cliff_cracks;
		float t154_lu = smoothstep(0.28, 0.74, _macro_tone(vec2(t154_bx + 0.40, t154_bz) + vec2(2.3, 6.1)));
		float t154_ld = smoothstep(0.28, 0.74, _macro_tone(vec2(t154_bx - 0.40, t154_bz) + vec2(2.3, 6.1)));
		t154_ledge_n = clamp((t154_lu - t154_ld) * t154_str * 2.2, -0.9, 0.9);
		albedo.rgb = mix(vec3(dot(albedo.rgb, vec3(0.299, 0.587, 0.114))), albedo.rgb, 1.0 - t154_rock * 0.22);
	}
	// THE SKIN SATURATION: lift the low-contrast tiles so grass, dirt and
	// rock separate by hue instead of reading as one pale wash.
	float luma = dot(albedo.rgb, vec3(0.299, 0.587, 0.114));
	albedo.rgb = mix(vec3(luma), albedo.rgb, u_skin_saturation);
	// THE NEAR GRAIN: two fine noise octaves, faded out with distance so the
	// far ring stays calm and never shimmers.
	// Snow fields stay calm: the unfiltered procedural grain/warm patches
	// alias into blue-white stipple on a white surface at mid distance.
	float near_fade = (1.0 - smoothstep(u_detail_fade_m * 0.2, u_detail_fade_m * 0.8, length(vpos)))
		* (1.0 - 0.92 * snow_cover_w);
	float grain_a = _macro_tone(ground * 1.7);
	float grain_b = _macro_tone(ground * 5.3 + vec2(7.1, 3.4));
	float grain = grain_a * 0.55 + grain_b * 0.45;
	albedo.rgb *= 1.0 + (grain - 0.5) * u_grain * near_fade;
	albedo.rgb *= mix(vec3(1.0), vec3(1.10, 1.04, 0.78), max(grain_a - 0.5, 0.0) * u_warm_patch * near_fade);
	// FAR HILL FORM: lifted far slopes fall into soft self-shade, so ridge
	// faces and folds still read as modelled hills through the aerial haze
	// instead of one pale cutout band.
	float hill_form = clamp((1.0 - dot(face_lit, wup)) * 4.5, 0.0, 1.0);
	albedo.rgb *= mix(1.0, 1.0 - 0.42 * hill_form, far_mix);
	// PER-BIOME GROUND MIX (T146): the splat ground reads as its biome at
	// every distance -- dry savanna gold and olive, lush green near water,
	// colder grey-green on high ground, warm gravel on the sand / litter
	// strip (the lake shore). Driven by the SAME inputs the grass law reads
	// (grass share, wetness v_tint.a, tint warmth v_tint.rgb, the dry/lush
	// patch field, sea altitude) plus the layer weights themselves, so the
	// paint and the blades can never disagree about which biome a place is.
	float bm_wet = clamp(v_tint.a, 0.0, 1.0);
	float bm_moist = clamp((bm_wet - 0.08) / 0.50, 0.0, 1.0);
	float bm_warm = (v_tint.r - 0.78 * v_tint.g) / 0.30;
	float bm_dry = clamp(max(bm_warm, (0.66 - bm_moist) / 0.22), 0.0, 1.0);
	if (bm_moist >= 0.68) {
		bm_dry *= 0.35;
	}
	bm_dry = clamp(bm_dry * (1.0 - clamp((bm_wet - 0.55) / 0.20, 0.0, 1.0)) + (patch - 0.5) * 0.30, 0.0, 1.0);
	float bm_high = 0.0;
	if (u_sea_radius > 0.0) {
		// Wider, gentler altitude ramp: the old 60-190 m band cut a visible
		// cold/pale height line across the mid-altitude Emberreach hills.
		bm_high = smoothstep(75.0, 230.0, length(ppos) - u_sea_radius);
	}
	float bm_land = clamp(1.0 - snow_cover_w, 0.0, 1.0) * (1.0 - trail_cover);
	float bm_g_dom = smoothstep(0.25, 0.75, w.r);
	float bm_gr_dom = clamp(w.a + w2.x, 0.0, 1.0);
	float bm_st_dom = clamp(w.b + w2.y, 0.0, 1.0);
	if (u_ground_mix > 0.001) {
		float gm = u_ground_mix * bm_land;
		// Dry savanna: warm gold-olive lean on grass-dominant dry ground.
		vec3 col_dry = albedo.rgb * vec3(1.12, 1.02, 0.74) + vec3(0.055, 0.042, 0.004) * bm_g_dom;
		albedo.rgb = mix(albedo.rgb, col_dry, bm_dry * bm_g_dom * 0.62 * gm);
		// Lush near water: deeper, cooler green.
		vec3 col_lush = albedo.rgb * vec3(0.84, 1.07, 0.82);
		albedo.rgb = mix(albedo.rgb, col_lush, smoothstep(0.50, 0.95, bm_moist) * smoothstep(0.15, 0.65, w.r) * 0.62 * gm);
		// High ground: colder grey-green lean, rock and scree included.
		vec3 col_high = mix(vec3(dot(albedo.rgb, vec3(0.299, 0.587, 0.114))), albedo.rgb, 0.70) * vec3(0.84, 0.96, 0.97);
		albedo.rgb = mix(albedo.rgb, col_high, bm_high * (0.35 + 0.40 * bm_st_dom) * 0.78 * gm);
		// T154: steep rock keeps its warm granite temperature at altitude; the
		// cold high-ground lean above is for meadows and scree aprons, not walls.
		if (t154_rock > 0.001 && bm_high > 0.001) {
			float t154_l = dot(albedo.rgb, vec3(0.299, 0.587, 0.114));
			albedo.rgb = mix(albedo.rgb, vec3(t154_l) * vec3(1.10, 1.02, 0.92), t154_rock * bm_high * 0.60);
		}
		// Warm gravel on the sand / litter strip (the lake shore).
		vec3 col_gravel = mix(vec3(dot(albedo.rgb, vec3(0.299, 0.587, 0.114))), albedo.rgb, 0.80) * vec3(1.15, 1.03, 0.82) + vec3(0.038, 0.026, 0.008);
		albedo.rgb = mix(albedo.rgb, col_gravel, smoothstep(0.28, 0.70, bm_gr_dom) * (0.50 + 0.40 * bm_dry) * 0.80 * gm);
	}
	// DISTANT GROUND BLEND (T146, was T144's grass-only meadow blend): past
	// the grass stop radius ALL the splat layers converge on the same biome
	// palette the near ground reads (grass -> lush / olive / gold, sand +
	// litter -> warm gravel, rock + scree -> cold grey-green stone, dirt ->
	// warm earth), so non-grass layers get the far read too and no band edge
	// opens on the gravel by the lake. Strength, start and end still come
	// from the tier's grass stop radius; the hand-over breaks along the slow
	// field so the change is organic, not a clean ring. Zero instances, zero
	// extra texture fetches.
	if (u_meadow_far > 0.001) {
		float cam_m = length(vpos);
		float far_break = (_macro_tone(field_p / (u_tile_meters * 3.3) + vec2(13.7, 4.9)) - 0.5) * (u_meadow_far_end - u_meadow_far_start) * 0.42;
		float far_w = smoothstep(u_meadow_far_start, u_meadow_far_end, cam_m + far_break);
		float far_k = far_w * (1.0 - snow_cover_w) * (1.0 - trail_cover) * u_meadow_far;
		if (far_k > 0.001) {
			float m_var = _macro_tone(field_p / (u_tile_meters * 2.1) + vec2(6.3, 4.1));
			vec3 m_lush = vec3(0.24, 0.38, 0.15);
			vec3 m_olive = vec3(0.50, 0.50, 0.24);
			vec3 m_gold = vec3(0.72, 0.56, 0.28);
			vec3 m_grass = mix(m_lush, m_olive, smoothstep(0.24, 0.58, bm_dry));
			m_grass = mix(m_grass, m_gold, smoothstep(0.58, 0.86, bm_dry));
			// High ground leans the meadow palette cold grey-green.
			m_grass = mix(m_grass, m_grass * vec3(0.70, 0.92, 0.93) + vec3(0.06, 0.09, 0.08), bm_high * 0.62);
			m_grass *= 0.84 + 0.32 * m_var;
			// Warm gravel strip (sand + litter): sunlit ochre, muted when wet.
			vec3 m_gravel = mix(vec3(0.60, 0.51, 0.37), vec3(0.74, 0.64, 0.46), m_var) * mix(1.0, 0.84, bm_moist);
			// Stone (rock + scree): cold grey-green with a lichen lift.
			vec3 m_stone = mix(vec3(0.43, 0.46, 0.43), vec3(0.52, 0.55, 0.50), m_var) * mix(1.0, 0.86, bm_high);
			// Earth (dirt): warm packed soil.
			vec3 m_earth = mix(vec3(0.36, 0.30, 0.20), vec3(0.42, 0.35, 0.24), m_var);
			float w_grass = w.r;
			float w_gravel = w.a + w2.x;
			float w_stone = w.b + w2.y;
			float w_earth = w.g;
			float w_sum = max(w_grass + w_gravel + w_stone + w_earth, 0.001);
			vec3 m_far = (m_grass * w_grass + m_gravel * w_gravel + m_stone * w_stone + m_earth * w_earth) / w_sum;
			// Keep some of the tile's own breakup so far ground is not flat paint.
			m_far = mix(m_far, albedo.rgb * 1.16 + m_far * 0.28, 0.22);
			albedo.rgb = mix(albedo.rgb, m_far, far_k);
		}
	}
	// THE GROUND GAIN: the day-light lift the sky law's tuning rides.
	albedo.rgb *= u_ground_gain;
	// THE WETNESS: rain-soaked banks and tidal rock darken and tighten.
	float wet = clamp(v_tint.a, 0.0, 1.0);
	albedo.rgb *= 1.0 - u_wet_darken * wet;
	// CLOUD SHADOWS (top-10 win 4): two octaves of the slow field drift across
	// the ground with the wind; soft patches darken and cool the mid-ground
	// (never a hard spot), faded in past the hero's feet so the spawn seat is
	// not a black blotch. 0 disables.
	if (u_cloud_shadow > 0.001) {
		vec2 cp = ground * u_cloud_scale - u_cloud_wind * (TIME * u_cloud_speed);
		float cloud_a = _macro_tone(cp);
		float cloud_b = _macro_tone(cp * 2.13 + vec2(4.7, 9.2));
		float cloud = smoothstep(0.50, 0.70, cloud_a * 0.66 + cloud_b * 0.34);
		float cloud_fade = smoothstep(3.0, 26.0, length(vpos));
		albedo.rgb *= mix(vec3(1.0), u_cloud_tint, cloud * u_cloud_shadow * cloud_fade);
	}
	// SHORE AND WATER EDGE (top-10 win 8) + PUDDLES: metres above the sea line
	// come from the planet-centre radial distance against u_sea_radius (the
	// same vertex space the trail chords use, so floating-origin shifts keep
	// it true). Worlds without a sea bind u_sea_radius <= 0 and pay one compare.
	float shore_wet = 0.0;
	float puddle_m = 0.0;
	if (u_sea_radius > 0.0 && u_shore_mix > 0.001) {
		float above = length(ppos) - u_sea_radius;
		float shore_dry = 1.0 - snow_cover_w;
		// ROUND 39 SHORE WET-ZONE LAW: the wet shore bands are metres ALONG
		// THE GROUND from the waterline, not a height contour. A height band
		// on a flat beach spreads tens of metres inland (the cove's +0.9 m
		// terrace read as one 30 m wet sheet). Turn the height above the sea
		// into the run from the waterline on the local slope: `slope` is
		// 1 - cos(theta), so tan(theta) = sqrt(2*slope - slope^2)/(1 - slope)
		// and shore_m = above / tan(theta). The 0.02 floor keeps flat ground
		// finite: a level shelf above the shore stays dry.
		float shore_cos = 1.0 - slope;
		float shore_tan = max(sqrt(max(2.0 * slope - slope * slope, 0.0)) / max(shore_cos, 0.05), 0.02);
		float shore_m = above / shore_tan;
		// Shallow-water tint: the bed just under the sea shell reads as teal
		// shallow floor instead of pale dry sand.
		float shallow = (1.0 - smoothstep(-2.2, 0.05, above)) * u_shore_mix * shore_dry;
		if (shallow > 0.001) {
			albedo.rgb = mix(albedo.rgb, u_shore_tint + albedo.rgb * vec3(0.30, 0.46, 0.42), shallow * 0.80);
		}
		// T149 SANDY BEACH STRIP: a pale sand band along the sea water edge,
		// noise broken and low-slope only, so the coast reads as a real beach
		// strip above the wet band instead of grass running into the surf.
		if (u_beach_strip > 0.001) {
			float bn = _macro_tone(field_p / 9.0 + vec2(2.4, 6.8));
			float beach_w = (1.0 - smoothstep(u_beach_strip_m * 0.50, u_beach_strip_m, above)) * smoothstep(-0.20, 0.02, above)
				* (1.0 - smoothstep(0.08, 0.30, slope)) * u_beach_strip * shore_dry * (0.72 + 0.28 * bn);
			albedo.rgb = mix(albedo.rgb, sand.rgb * vec3(1.20, 1.09, 0.86), clamp(beach_w, 0.0, 1.0) * 0.86);
		}
		// Lapping waterline: the wet band breathes with one slow surge, and
		// every band below is measured in shore_m (metres along the ground).
		if (above > -0.10 && shore_m < u_shore_wet_m * 1.4) {
			float lap = 0.5 + 0.5 * sin(TIME * 1.35 + ground.x * 0.11 + ground.y * 0.07);
			float band_top = u_shore_wet_m * (0.82 + 0.28 * lap);
			float wet_band = (1.0 - smoothstep(0.0, band_top, shore_m)) * smoothstep(-0.06, 0.10, above) * u_shore_mix * shore_dry;
			vec3 wet_tone = mix(vec3(dot(albedo.rgb, vec3(0.299, 0.587, 0.114))), albedo.rgb, 0.78) * u_wet_sand_tint;
			albedo.rgb = mix(albedo.rgb, wet_tone, wet_band * 0.85);
			// Broken foam line at the waterline (flat shore only).
			float foam_top = max(u_shore_foam_m * (0.85 + 0.35 * lap), 0.02);
			float foam_band = (1.0 - smoothstep(0.0, foam_top, abs(shore_m - foam_top * 0.35))) * (1.0 - smoothstep(0.06, 0.22, slope));
			float foam_n = _macro_tone(vec2(ground.x * 0.42 + TIME * 0.35, ground.y * 0.42 + TIME * 0.11)) * 0.6
				+ _macro_tone(ground * 1.7 + vec2(3.1, 7.7)) * 0.4;
			float foam_w = clamp(foam_band * smoothstep(0.34, 0.62, foam_n) * u_shore_mix * shore_dry, 0.0, 0.85);
			albedo.rgb = mix(albedo.rgb, u_foam_color, foam_w);
			// T154 CRISP SURF LINE: a solid froth lip hugging the true sea edge
			// (first 0.2-0.3 m of ground, any slope) with a torn lace edge, so
			// beach, rock shore and boulder bases all carry a white line where
			// the water actually meets the land instead of a faint flat wash.
			float surf_lip = (1.0 - smoothstep(0.0, 0.20 + 0.10 * lap, shore_m)) * smoothstep(-0.07, 0.015, above);
			float lace_n = _macro_tone(vec2(ground.x * 1.1 + TIME * 0.5, ground.y * 1.1 - TIME * 0.22)) * 0.55
				+ _macro_tone(vec2(ground.x * 3.3 - TIME * 0.4, ground.y * 3.3 + TIME * 0.3)) * 0.45;
			float surf_w = clamp(surf_lip * (0.62 + 0.55 * smoothstep(0.25, 0.70, lace_n)) * u_shore_mix * shore_dry, 0.0, 0.92);
			albedo.rgb = mix(albedo.rgb, vec3(0.93, 0.96, 0.97), surf_w);
			shore_wet = max(wet_band, surf_w);
		}
	}
	if (u_puddle > 0.001 && snow_cover_w < 0.99) {
		// Puddles: flat grass-dominant dips collect a dark, glossy sheet.
		float flat_m = 1.0 - smoothstep(0.004, 0.018, slope);
		float grass_m = smoothstep(0.38, 0.62, w.r) * (1.0 - snow_cover_w);
		float pf = _macro_tone(field_p / (u_tile_meters * 2.6) + vec2(7.7, 1.9)) * 0.64
			+ _macro_tone(ground * 0.37 + vec2(2.6, 9.3)) * 0.36;
		// Puddles keep off the hub apron (fade in 30-90 m out) and never sit on
		// the packed-earth trail: a rain sheen on the path read as a dark smear
		// and the flat spawn paving turned the whole start view into one blotch.
		float hub_m = length(normalize(ppos) - u_trail_origin) * u_planet_radius;
		float puddle_far = smoothstep(30.0, 90.0, hub_m);
		float puddle = smoothstep(0.66, 0.80, pf) * flat_m * grass_m * u_puddle * puddle_far * (1.0 - trail_cover);
		if (puddle > 0.001) {
			albedo.rgb = mix(albedo.rgb, mix(albedo.rgb * vec3(0.60, 0.66, 0.72), u_puddle_tint, 0.20), puddle * 0.62);
		}
		puddle_m = puddle * 0.60;
	}
	// SNOW SPARKLE: two fine noise fields make a sparse glint field on the
	// snow cover, faded with distance so the far ring stays calm.
	float snow_fade = 1.0 - smoothstep(u_detail_fade_m * 0.6, u_detail_fade_m * 2.0, length(vpos));
	float sparkle_a = _macro_tone(ground * 9.7 + vec2(4.3, 8.1));
	float sparkle_b = _macro_tone(ground * 23.0 + vec2(1.9, 6.2));
	float sparkle = smoothstep(0.78, 0.97, sparkle_a * 0.6 + sparkle_b * 0.4);
	albedo.rgb *= 1.0 + sparkle * snow_amt * u_snow_sparkle * snow_fade * 0.18;
	// AERIAL PERSPECTIVE (top-10 win 4): distant ground fades toward the pale
	// horizon airlight, so far ridges sink into the sky instead of meeting it
	// as a hard, saturated band. The near field (u_haze_start_m) pays nothing.
	if (u_haze > 0.001) {
		float haze_f = smoothstep(u_haze_start_m, u_haze_full_m, length(vpos)) * u_haze;
		vec3 haze_air = mix(u_haze_color, u_haze_color * (0.90 + 0.22 * broad), 0.35);
		albedo.rgb = mix(albedo.rgb, haze_air, haze_f);
	}
	ALBEDO = clamp(albedo.rgb, 0.0, 1.0);
	// THE WORLD NORMAL: perturb the radial up by the layer normals (HIGH
	// tier) and the shared near-field detail normal, then hand it to Godot
	// in view space.
	// The light normal is the TRUE smooth slope normal: `face_lit` is for the
	// albedo hill form only (a lifted light normal cuts facets to ambient at
	// low sun).
	vec3 wn = normalize(mix(wup, face_w, u_facet_normal));
	// T154: tilt the shading normal on cliff ledge lips (up on a shelf top,
	// down under its undercut) so the strata read through light, not tint.
	if (t154_ledge_n > 0.001 || t154_ledge_n < -0.001) {
		wn = normalize(wn - wup * t154_ledge_n * 0.60);
	}
	float lnfade = 1.0 - smoothstep(u_detail_fade_m * 0.4, u_detail_fade_m, length(vpos));
	if (u_layer_normals > 0.001 && lnfade > 0.001) {
		vec2 luv = ground / u_tile_meters;
		vec2 ln = (texture(tex_layers_n, vec3(luv, L_GRASS)).xy * 2.0 - 1.0) * w.r
			+ (texture(tex_layers_n, vec3(luv, L_DIRT)).xy * 2.0 - 1.0) * w.g
			+ (texture(tex_layers_n, vec3(luv, L_ROCK)).xy * 2.0 - 1.0) * w.b
			+ (texture(tex_layers_n, vec3(luv, L_SAND)).xy * 2.0 - 1.0) * w.a
			+ (texture(tex_layers_n, vec3(luv, L_LITTER)).xy * 2.0 - 1.0) * w2.x
			+ (texture(tex_layers_n, vec3(luv, L_SCREE)).xy * 2.0 - 1.0) * w2.y;
		// Under full snow the rock/scree normal grain must not speckle through;
		// the snow normal carries the drift relief on its own.
		ln *= 1.0 - 0.90 * snow_cover_w;
		ln += (texture(tex_layers_n, vec3(luv * 0.5, L_SNOW)).xy * 2.0 - 1.0) * snow_cover_w * 1.05;
		wn = normalize(wn + (wt * ln.x + wb * ln.y) * u_layer_normals * lnfade * 0.85);
	}
	// THE DETAIL NORMAL: the shared near-field relief tile on the ground
	// plane, faded out with distance (1 - slope keeps cliffs to their own
	// normals).
	if (u_detail_normal > 0.001) {
		vec2 duv = ground / (u_tile_meters * 0.35);
		vec3 dn = texture(tex_detail_n, duv).xyz * 2.0 - 1.0;
		// Snow keeps its own drift normals, not the pebble/grit tile.
		float dfade = near_fade * (1.0 - slope * 0.7) * (1.0 - 0.85 * clamp(snow_visual, 0.0, 1.0));
		wn = normalize(wn + (wt * dn.x + wb * dn.y) * u_detail_normal * dfade);
	}
	NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
	// THE DETAIL RELIEF: bump the view-space normal by the screen-space gradient
	// of the blended albedo, faded by distance. Standard screen-space bump: the
	// derivatives of the view-space position give the surface frame, the
	// albedo's luminance gradient gives the slope, and NORMAL is view-space
	// already, so no tangent basis is needed.
	if (u_detail_bump > 0.001) {
		vec3 dpx = dFdx(vpos);
		vec3 dpy = dFdy(vpos);
		float lum = dot(albedo.rgb, vec3(0.299, 0.587, 0.114));
		vec3 r1 = cross(dpy, NORMAL);
		vec3 r2 = cross(NORMAL, dpx);
		float det = dot(dpx, r1);
		vec3 grad = sign(det) * (dFdx(lum) * r1 + dFdy(lum) * r2);
		float fade = 1.0 - smoothstep(u_detail_fade_m * 0.5, u_detail_fade_m, length(vpos));
		// Snow's own relief rides the layer normals; the albedo-gradient bump
		// would re-amplify tile grain, so fade it out under snow cover.
		float bump_fade = fade * (1.0 - 0.92 * clamp(snow_visual, 0.0, 1.0));
		NORMAL = normalize(abs(det) * NORMAL - u_detail_bump * bump_fade * grad);
	}
	float snow_rough = mix(0.88, 0.72, snow_amt) + (sparkle - 0.12) * snow_amt * u_snow_sparkle * 0.18;
	// Shaded hollows read matte; sunlit crests keep the tight snow sheen.
	snow_rough = clamp(snow_rough + (1.0 - snow_relief) * snow_amt * 0.10, 0.35, 1.0);
	float wet_rough = mix(0.95, 0.42, wet * 0.8);
	ROUGHNESS = mix(mix(wet_rough, clamp(snow_rough, 0.35, 1.0), snow_amt), wet_rough, wet * 0.35);
	SPECULAR = clamp(0.2 + wet * u_wet_sheen * 0.45, 0.0, 0.75);
	// WET-SAND / PUDDLE SHEEN (top-10 win 8): the wet band at the waterline and
	// rain-filled dips are glossy, so the sky and sun glint off them.
	float sheen_w = clamp(max(shore_wet, puddle_m), 0.0, 1.0) * 0.85;
	ROUGHNESS = clamp(mix(ROUGHNESS, 0.24, sheen_w), 0.06, 1.0);
	SPECULAR = clamp(mix(SPECULAR, 0.70, sheen_w), 0.0, 0.85);
}
