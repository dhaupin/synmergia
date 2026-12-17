// THE TERRAIN SKIN SHADER (the spike round's splat law, pass 3):
// five tileable texture skins blended by the mesh's per-vertex
// splat weights -- COLOR = (grass, dirt, rock, sand), UV2 = (snow, bright).
// The weights derive from the SAME law the vertex colors read
// (TerrainGen.splat_skin: climate weights, slope rock, snowline, wet
// dim) -- the shader only samples, it never re-decides a biome.
// The GROUND PLANE -- the boot seat's own tangent frame projected onto the
// world position -- reads the tiles, so chunk seams stay invisible and the
// web round-12 UV law stays untouched. It used to be pos.xz, and the boot
// seat sits on the planet's +X axis: one UV axis is then CONSTANT across the
// whole near field, so the skins smeared into radial striations and dashed
// seams (measured 2026-12-11, artifacts/play/world/04-walk-800.png). The
// clipmap binds the frame's east/north from the provider's spawn direction;
// the two uniforms default to a plain XZ frame for a caller that binds none.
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
// License note: textures are original procedural spike stand-ins;
// Quixel scans slot into these five slots when claimed.
shader_type spatial;

uniform sampler2D tex_grass : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D tex_dirt : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D tex_rock : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D tex_sand : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D tex_snow : source_color, filter_linear_mipmap, repeat_enable;
// NEAR-FIELD DETAIL NORMAL: a real tangent-space normal map of fine ground
// relief (pebbles, grit, strata ripples) sampled on the ground plane at a
// ~2 m tile and faded out with distance. The albedo-gradient bump below
// follows colour only; this gives every stone its own light response.
uniform sampler2D tex_detail_n : hint_normal, filter_linear_mipmap, repeat_enable;
uniform float u_detail_normal : hint_range(0.0, 1.0) = 0.6;
// Meters per texture tile at ground level.
uniform float u_tile_meters : hint_range(0.5, 64.0) = 6.0;
// Cliff ambience: how much the side projection blends in on steep
// faces (the rock layer reads triplanar, the soft layers stay top).
uniform float u_cliff_mix : hint_range(0.0, 1.0) = 0.65;
// MACRO VARIATION: a second, rotated, much larger tile broken in at this
// weight so the 6 m repeat never reads as a grid. The stand-in skins are
// mottled but NOT seamlessly tileable, so one scale shows a hard lattice
// edge every u_tile_meters; the second phase (90 degrees, 3.7x scale,
// offset) moves those edges off each other, and the blend WEIGHT is itself
// a slow noise field, so the two phases trade dominance in irregular
// patches instead of meeting along a fixed lattice.
uniform float u_macro_mix : hint_range(0.0, 0.8) = 0.5;
uniform float u_macro_scale : hint_range(1.5, 8.0) = 3.7;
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
// GROUND GAIN: the five skins are authored dark (grass averages 83,123,63
// sRGB), so a slope in shade read as a near-black wall. One gain lifts the
// whole skin without touching the splat law or the palette.
uniform float u_ground_gain : hint_range(0.5, 2.5) = 1.0;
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
// Skin saturation: the tiles are low-contrast stand-ins; a small lift makes
// the grass read as grass rather than as pale lime plaster.
uniform float u_skin_saturation : hint_range(0.5, 2.0) = 1.12;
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
// The clipmap's mesh root is a child of the world root, so MODEL_MATRIX
// already includes the shift; subtracting the centre restores the sphere.
uniform vec3 u_planet_center = vec3(0.0, 0.0, 0.0);

varying vec3 v_world_pos;

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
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


// One layer at two phases: the near tile plus a 90-degree-rotated, scaled
// wide tile. u_macro_mix is the break weight, and a slow noise field varies
// it across the ground so the two phases trade dominance in irregular
// patches -- the 6 m lattice never lines up into a visible grid.
vec4 _layer(sampler2D tex, vec2 uv, float phase) {
	vec4 base = texture(tex, uv);
	vec4 wide = texture(tex, vec2(-uv.y, uv.x) / u_macro_scale + vec2(0.31, 0.17));
	float wmix = clamp(u_macro_mix * (0.4 + 0.9 * phase), 0.0, 0.85);
	return mix(base, wide, wmix);
}


float _layer_phase(vec2 uv) {
	return _macro_tone(uv * 0.29 + vec2(4.3, 1.9));
}


// ONE WALL LAW: a soft layer blends its top plane into the facet's wall
// plane by the same wall-mix the rock uses (two wall planes blended by
// wall_mix), so grass, dirt, sand and rock never switch projection at
// different thresholds. `pg`/`pw` are the precomputed macro phases of the
// ground and wall UVs.
vec4 _soft(sampler2D tex, vec2 ground_uv, vec2 wall_a, vec2 wall_b, float wall_mix, float cliff, float pg, float pw) {
	vec4 top = _layer(tex, ground_uv, pg);
	vec4 wall = mix(_layer(tex, wall_a / u_tile_meters, pw), _layer(tex, wall_b / u_tile_meters, pw), clamp(wall_mix, 0.0, 1.0));
	return mix(top, wall, clamp(cliff, 0.0, 1.0));
}


// Rock triplanar: top rides the frame ground plane, walls ride the two
// vertical planes of the tangent frame (tn/un and bn/un), blended by the
// facet's own wall direction. No world axis is ever degenerate.
vec4 _tri(sampler2D tex, vec2 ground, vec2 wall_a, vec2 wall_b, float wall_mix, float oxy, float pg) {
	vec4 top = _layer(tex, ground / u_tile_meters, pg);
	vec4 wall = mix(texture(tex, wall_a / u_tile_meters), texture(tex, wall_b / u_tile_meters), clamp(wall_mix, 0.0, 1.0));
	return mix(top, wall, clamp(oxy, 0.0, 1.0));
}

void fragment() {
	// THE SPLAT CHANNELS: COLOR = (grass, dirt, rock, sand) with sand
	// riding the ALPHA channel, so the weights read as a full vec4.
	vec4 w = COLOR;
	float wsum = max(w.r + w.g + w.b + w.a, 0.001);
	w /= wsum;
	vec3 pos = v_world_pos;
	vec3 ppos = pos - u_planet_center;
	vec3 vpos = (VIEW_MATRIX * vec4(pos, 1.0)).xyz;
	// THE GROUND PLANE: the boot seat's tangent frame, in metres. Every top
	// projection below reads `ground` instead of pos.xz, so neither axis is
	// degenerate at the spawn (the spawn IS the frame's boolean origin).
	vec2 ground = vec2(dot(ppos, u_frame_east), dot(ppos, u_frame_north));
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
	// THE REAL SLOPE: the view-space facet normal from the derivatives of
	// the view-space position, measured against the radial up (both carried
	// into view space) -- 0 on level ground, 1 on a vertical wall.
	vec3 up_view = normalize((VIEW_MATRIX * vec4(wup, 0.0)).xyz);
	vec3 fn_view = cross(dFdx(vpos), dFdy(vpos));
	float fn_len = length(fn_view);
	vec3 n_view = fn_len > 0.000000001 ? fn_view / fn_len : up_view;
	float slope = clamp(1.0 - abs(dot(n_view, up_view)), 0.0, 1.0);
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
	// The macro phases are computed once per UV set, not once per layer.
	float pg = _layer_phase(ground / u_tile_meters);
	float pw = _layer_phase(wall_a / u_tile_meters);
	float ps = _layer_phase(ground / (u_tile_meters * 2.0));
	vec4 grass = _soft(tex_grass, ground / u_tile_meters, wall_a, wall_b, wall_mix, cliff, pg, pw);
	vec4 dirt = _soft(tex_dirt, ground / u_tile_meters, wall_a, wall_b, wall_mix, cliff, pg, pw);
	vec4 sand = _soft(tex_sand, ground / u_tile_meters, wall_a, wall_b, wall_mix, cliff, pg, pw);
	vec4 snow = _layer(tex_snow, ground / (u_tile_meters * 2.0), ps);
	vec4 rock = _tri(tex_rock, ground, wall_a, wall_b, wall_mix, cliff, pg);
	vec4 albedo = w.r * grass + w.g * dirt + w.b * rock + w.a * sand;
	// THE SNOW LAW RIDES: UV2.x is the vertex's snowline weight, same
	// factor the color law lerps toward the snow palette.
	albedo.rgb = mix(albedo.rgb, snow.rgb, clamp(UV2.x, 0.0, 1.0));
	// THE BRIGHT LAW RIDES: UV2.y carries every per-vertex dimming the
	// color law applies after the biome blend (wet dim, foam wash,
	// waterfall seam, bluff shading) as one faithful multiplier.
	albedo.rgb *= clamp(UV2.y, 0.05, 2.0);
	// THE MACRO TONE: one slow field over the whole ground (a ~90 m cell at
	// the shipped tile scale), so neighbouring patches of the same biome
	// differ instead of reading as one flat sheet.
	float tone = _macro_tone(ground / (u_tile_meters * 15.0));
	albedo.rgb *= 1.0 - u_macro_tone + u_macro_tone * 2.0 * tone;
	// THE DRY/LUSH DRIFT: a mid-scale field shifts colour temperature
	// between sun-bleached yellow-green and deep cool green, so grassland
	// has natural wet/dry patches at ~30 m instead of one painted hue.
	float patch = _macro_tone(ground / (u_tile_meters * 5.5) + vec2(11.3, 5.7));
	albedo.rgb *= mix(vec3(1.0), mix(vec3(0.93, 0.98, 1.05), vec3(1.07, 1.02, 0.93), patch), u_patch_tone * 2.0);
	// THE CRAG STRATA: steep rock faces get ledge shading from a banded
	// slow field -- dark crevices and pale ledges -- so cliffs read as
	// layered stone instead of a stretched noise sheet.
	float crag = clamp(slope * 1.4, 0.0, 1.0) * clamp(w.b * 1.3, 0.0, 1.0) * u_crag_strata;
	if (crag > 0.001) {
		float ledge = _macro_tone(vec2(ground.x * 0.055 + ground.y * 0.012, ground.y * 0.024) + vec2(1.7, 4.2));
		albedo.rgb *= mix(vec3(1.0), vec3(0.80 + 0.42 * ledge), crag);
	}
	// THE SKIN SATURATION: lift the low-contrast stand-in tiles so grass,
	// dirt and rock separate by hue instead of reading as one pale wash.
	float luma = dot(albedo.rgb, vec3(0.299, 0.587, 0.114));
	albedo.rgb = mix(vec3(luma), albedo.rgb, u_skin_saturation);
	// THE NEAR GRAIN: two fine noise octaves, faded out with distance so the
	// far ring stays calm and never shimmers.
	float near_fade = 1.0 - smoothstep(u_detail_fade_m * 0.2, u_detail_fade_m * 0.8, length(vpos));
	float grain_a = _macro_tone(ground * 1.7);
	float grain_b = _macro_tone(ground * 5.3 + vec2(7.1, 3.4));
	float grain = grain_a * 0.55 + grain_b * 0.45;
	albedo.rgb *= 1.0 + (grain - 0.5) * u_grain * near_fade;
	albedo.rgb *= mix(vec3(1.0), vec3(1.10, 1.04, 0.78), max(grain_a - 0.5, 0.0) * u_warm_patch * near_fade);
	// THE GROUND GAIN (cairn): the day-light lift the sky law's tuning rides.
	albedo.rgb *= u_ground_gain;
	ALBEDO = clamp(albedo.rgb, 0.0, 1.0);
	// THE DETAIL NORMAL: a real tangent-space normal map of fine ground
	// relief (pebbles, grit, ripples) on the ground plane, faded out with
	// distance. The surface normal on the globe is the radial (pos), so the
	// world tangent frame is the frame's east projected onto the horizon;
	// the perturbed world normal is then carried back to view space.
	if (u_detail_normal > 0.001) {
		vec2 duv = ground / (u_tile_meters * 0.35);
		vec3 dn = texture(tex_detail_n, duv).xyz * 2.0 - 1.0;
		float dfade = near_fade * (1.0 - slope * 0.7);
		vec3 wn2 = normalize(wup + (wt * dn.x + wb * dn.y) * u_detail_normal * dfade);
		NORMAL = normalize((VIEW_MATRIX * vec4(wn2, 0.0)).xyz);
	}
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
		NORMAL = normalize(abs(det) * NORMAL - u_detail_bump * fade * grad);
	}
	ROUGHNESS = 0.95;
	SPECULAR = 0.2;
}
