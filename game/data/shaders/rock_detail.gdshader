// ROCK DETAIL -- the shared stone material for the rock field, boulders, their
// scree / rim collars and the single-boulder builder (top-10 win 7).
//
// One spatial shader in place of the flat grain StandardMaterial3D:
//   - albedo = per-instance tint (MultiMesh COLOR / vertex color) times a
//     procedural planet-space grain (three octaves of value noise, ~1 m cells,
//     so the grain size is the same on a 0.8 m scree stone and a 6.5 m boulder
//     and there is no triplanar seam);
//   - NORMAL is perturbed by the gradient of that grain (cheap procedural
//     bump, no normal map, no textures bound);
//   - WET BASE LINE (sea): stones within u_wet_band_m above the sea surface
//     darken and turn glossy (u_sea_radius, u_planet_center, u_planet_radius;
//     disabled when u_sea_radius <= 0 or u_planet_radius <= 0);
//   - WET BASE LINE (local water, T146): a stone standing in a lake, pond or
//     stream gets the same wet dark base at ITS OWN waterline. The rock batch
//     carries the water surface above the instance origin in INSTANCE_CUSTOM.x
//     (metres) and INSTANCE_CUSTOM.y = 1 when the stone touches local water
//     (0 otherwise: dry stones and the single-builder boulders);
//   - MOSS ON TOP FACES: faces whose world normal points along the local
//     radial up (dot > u_moss_top) take a desaturated moss paint in noise
//     patches; dry rust / sandstone tints (red-heavy albedo) stay mostly bare;
//   - LICHEN SPECKLE (T146): pale crusty lichen spots on upper faces, a
//     procedural field (no texture, no second instance layer); dry stones
//     keep more, wet stones and dry/warm tints less;
//   - crevices (down-facing / horizontal faces away from the radial up) darken
//     a little so one lumpy sphere reads as carved stone.
//
// WebGL2 / Compatibility safe: no textures, no screen or depth reads, no loops
// beyond the unrolled noise octaves, no custom instance data beyond the
// MultiMesh custom channel. No clock uniform is read; the shader is a pure
// function of the vertex (static stone).
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// Base multiplier on the per-instance tint (white for the batches, which carry
// their stone tint in COLOR; the single-boulder builder sets its warm grey).
uniform vec3 u_tint : source_color = vec3(1.0, 1.0, 1.0);
// Grain frequency in noise cells per metre (0.9 => ~1.1 m primary features).
uniform float u_grain_scale : hint_range(0.05, 4.0) = 0.9;
// Albedo break-up strength (0 = flat tint, 1 = full grain contrast).
uniform float u_grain_strength : hint_range(0.0, 1.0) = 0.74;
// Procedural bump strength (0 disables the normal perturbation).
uniform float u_bump_strength : hint_range(0.0, 2.0) = 0.70;
// Moss paint on radial-up faces (0 disables moss entirely).
uniform float u_moss_amount : hint_range(0.0, 1.0) = 0.85;
uniform vec3 u_moss_tint : source_color = vec3(0.235, 0.33, 0.12);
// dot(world normal, radial up) at which moss starts / is at full strength.
uniform float u_moss_top : hint_range(0.2, 0.95) = 0.55;
// Planet-relative frame (set by PropLayer from its radius / ground lift /
// provider sea level; u_planet_radius <= 0 disables the radial laws).
uniform vec3 u_planet_center = vec3(0.0, 0.0, 0.0);
uniform float u_planet_radius = 0.0;
uniform float u_sea_radius = 0.0;
// Height of the wet / damp band above the sea surface, in metres.
uniform float u_wet_band_m : hint_range(0.05, 8.0) = 1.1;
// Height of the wet dark band above a LOCAL waterline (metres, T146).
uniform float u_local_wet_band : hint_range(0.02, 2.0) = 0.46;
// How much the wet band darkens the stone (0..1) and its wet roughness.
uniform float u_wet_darken : hint_range(0.0, 1.0) = 0.62;
uniform float u_wet_roughness : hint_range(0.05, 1.0) = 0.28;
// Dry stone roughness and rim sheen.
uniform float u_roughness : hint_range(0.3, 1.0) = 0.94;
uniform float u_specular : hint_range(0.0, 1.0) = 0.32;
// LICHEN SPECKLE (T146): pale crusts on upper faces, procedural.
uniform float u_lichen_amount : hint_range(0.0, 1.0) = 0.80;
uniform vec3 u_lichen_tint : source_color = vec3(0.68, 0.72, 0.55);

varying float v_origin_rad;
varying float v_water_above;
varying float v_local_water;

float rock_hash(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.yzx + 33.33);
	return fract((p.x + p.y) * p.z);
}

float rock_noise(vec3 x) {
	vec3 i = floor(x);
	vec3 f = fract(x);
	f = f * f * (3.0 - 2.0 * f);
	float a = mix(rock_hash(i + vec3(0.0, 0.0, 0.0)), rock_hash(i + vec3(1.0, 0.0, 0.0)), f.x);
	float b = mix(rock_hash(i + vec3(0.0, 1.0, 0.0)), rock_hash(i + vec3(1.0, 1.0, 0.0)), f.x);
	float c = mix(rock_hash(i + vec3(0.0, 0.0, 1.0)), rock_hash(i + vec3(1.0, 0.0, 1.0)), f.x);
	float d = mix(rock_hash(i + vec3(0.0, 1.0, 1.0)), rock_hash(i + vec3(1.0, 1.0, 1.0)), f.x);
	return mix(mix(a, b, f.y), mix(c, d, f.y), f.z);
}

// Three octaves: 0.55 / 0.30 / 0.15.
float rock_fbm(vec3 p) {
	return 0.55 * rock_noise(p) + 0.30 * rock_noise(p * 2.07 + vec3(3.1, 1.7, 5.3))
			+ 0.15 * rock_noise(p * 4.30 + vec3(7.7, 2.9, 1.3));
}

void vertex() {
	// T146: the instance origin radial (planet centre relative) and the local
	// water custom channel, for the wet base at a lake / stream waterline.
	v_origin_rad = length(MODEL_MATRIX[3].xyz - u_planet_center);
	v_water_above = INSTANCE_CUSTOM.x;
	v_local_water = INSTANCE_CUSTOM.y;
}

void fragment() {
	vec3 tint = COLOR.rgb * u_tint;
	vec3 wp = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 wn = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	vec3 rel = wp - u_planet_center;
	vec3 up = normalize(rel);
	vec3 p = rel * u_grain_scale;

	// Grain: fine break-up + a broader mottle, both planet-space.
	float g1 = rock_fbm(p);
	float g2 = rock_fbm(p * 0.31 + vec3(11.3, 4.7, 8.1));
	// T149: a fourth fine octave (~9 cm cells at the default grain scale)
	// gives a close rock a crisp speckle instead of a soft cloud.
	float fine = rock_noise(p * 9.5 + vec3(5.1, 2.3, 8.7));
	float grain = mix(1.0, 0.40 + 0.80 * g1 + 0.30 * fine, u_grain_strength);
	float mottle = mix(1.0, 0.80 + 0.40 * g2, u_grain_strength * 0.85);
	vec3 albedo = tint * grain * mottle;

	// Procedural bump: gradient of the fine grain, rotated into view space.
	float eps = 0.085;
	vec3 gx = vec3(rock_fbm(p + vec3(eps, 0.0, 0.0)), rock_fbm(p + vec3(0.0, eps, 0.0)), rock_fbm(p + vec3(0.0, 0.0, eps)));
	vec3 gy = vec3(rock_fbm(p - vec3(eps, 0.0, 0.0)), rock_fbm(p - vec3(0.0, eps, 0.0)), rock_fbm(p - vec3(0.0, 0.0, eps)));
	vec3 grad = (gx - gy) / (2.0 * eps);
	// Keep the perturbation tangent-ish and bounded: only the component across
	// the surface normal matters.
	grad -= wn * dot(grad, wn);
	vec3 bumped = normalize(wn - grad * (u_bump_strength * 0.16));

	// Crevice / undercut darkening: faces turned away from the radial up sink.
	float n_up = dot(bumped, up);
	float crevice = smoothstep(0.25, -0.65, n_up);
	albedo *= mix(1.0, 0.72, crevice);

	// Wet base line above the sea surface.
	float wet = 0.0;
	float collar = 0.0;
	if (u_sea_radius > 0.0 && u_planet_radius > 0.0) {
		float above = length(rel) - u_sea_radius;
		wet = 1.0 - smoothstep(0.0, max(u_wet_band_m, 0.01), above);
		// Below the waterline a stone stays wet (fades out in the kelp depth).
		wet = max(wet, 1.0 - smoothstep(-2.5, 0.0, above));
		// T154 sea foam collar: a thin white ring where the sea surface touches
		// the stone (rewild_9 wet dark bases with surf lapping the rock).
		collar = max(collar, (1.0 - smoothstep(0.015, 0.065, abs(above))) * smoothstep(-0.30, -0.10, above));
	}
	// T146: wet dark base at the LOCAL waterline (lake, pond, stream): the
	// rock batch passes the water surface above the instance origin (metres)
	// and a flag in the MultiMesh custom channel.
	if (v_local_water > 0.5 && u_planet_radius > 0.0) {
		float above_w = (length(rel) - v_origin_rad) - v_water_above;
		float wl = 1.0 - smoothstep(-0.04, max(u_local_wet_band, 0.02), above_w);
		wet = max(wet, wl);
		// T154 local foam collar: the same white ring on a stone standing in a
		// pond, lake or stream (rewild_1 / rewild_5 lapping at boulder bases).
		collar = max(collar, (1.0 - smoothstep(0.015, 0.060, abs(above_w - 0.005))) * smoothstep(-0.25, -0.06, above_w));
	}
	// T154: the collar is torn foam, not a painted band: break it with two
	// scales of noise so the ring reads as lapping froth on wet rock.
	if (collar > 0.001) {
		float collar_n = rock_fbm(p * 3.1 + vec3(1.7, 4.3, 8.2)) * 0.62 + rock_noise(p * 9.0 + vec3(5.0, 2.0, 3.0)) * 0.38;
		collar *= smoothstep(0.28, 0.60, collar_n);
	}

	// Moss on radial-up faces, patchy, thinner on dry rust / sandstone tints.
	float warm = clamp((tint.r - tint.b) * 4.2, 0.0, 1.0);
	float moisture = 1.0 - 0.86 * warm;
	float top_f = smoothstep(u_moss_top - 0.14, u_moss_top + 0.24, n_up);
	float moss_patch = smoothstep(0.40, 0.60, rock_fbm(p * 1.55 + vec3(4.2, 9.1, 2.6)));
	float moss = clamp(top_f * moss_patch * moisture * u_moss_amount, 0.0, 1.0);
	moss *= (1.0 - 0.85 * wet);

	// LICHEN SPECKLE (T146): pale crusty spots on upper faces, procedural
	// (no texture, no second instance layer). Dry stones keep more; wet stones
	// and dry/warm tints keep less.
	float lich_f = smoothstep(u_moss_top - 0.32, u_moss_top + 0.08, n_up);
	float lich_n = rock_fbm(p * 2.35 + vec3(17.0, 3.0, 9.0));
	// T149: crisper lichen spots (a tighter threshold on a fine break-up),
	// so the crusts read as spots at arm's length, not only as a soft wash.
	float lich_spots = smoothstep(0.525, 0.635, lich_n + 0.16 * (rock_noise(p * 6.3 + vec3(2.0, 5.0, 1.0)) - 0.5));
	float lich = clamp(lich_spots * lich_f * u_lichen_amount * (1.0 - 0.72 * wet) * (1.0 - 0.35 * warm), 0.0, 1.0);
	vec3 lich_col = u_lichen_tint * (0.74 + 0.46 * g1) * mix(0.82, 1.14, smoothstep(0.52, 0.80, rock_fbm(p * 5.1 + vec3(2.2, 8.8, 4.4))));
	albedo = mix(albedo, lich_col, lich);

	vec3 moss_col = u_moss_tint * (0.72 + 0.56 * g1) * mix(0.62, 1.0, g2);
	albedo = mix(albedo, moss_col, moss);
	albedo *= mix(1.0, 1.0 - u_wet_darken, wet);
	// T154: the wet band is darker still right under the foam ring so the
	// stone base reads as soaked rock, then the white collar sits on top.
	albedo *= 1.0 - 0.22 * wet * (1.0 - collar);
	albedo = mix(albedo, vec3(0.93, 0.96, 0.97), collar * 0.88);

	float rough = mix(u_roughness, u_wet_roughness, wet);
	rough = mix(rough, 0.62, collar);
	rough = mix(rough, 0.88, lich * 0.55);
	rough = mix(rough, 0.86, moss * 0.6);

	ALBEDO = albedo;
	ROUGHNESS = clamp(rough, 0.05, 1.0);
	SPECULAR = mix(u_specular, 0.62, wet * (1.0 - collar));
	METALLIC = 0.0;
	NORMAL = normalize((VIEW_MATRIX * vec4(bumped, 0.0)).xyz);
}
