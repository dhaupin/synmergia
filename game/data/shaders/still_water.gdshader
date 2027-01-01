// STILL WATER -- T146: the standing-water sheet (lakes, ponds, rivers) on the
// clipmap's second surface. Replaces the flat tinted StandardMaterial3D that
// drew from 0.35 m up as one glass plate.
//
// Vertex contract (built by globe_clipmap._add_water / _water_arrays_for):
//   COLOR  = provider.water_tint(climate + depth)   the climate tint
//   UV.x   = water depth over the ground at this corner, in metres
//   UV.y   = water body murk (0 clear/frozen .. 1 dark bog)
//   NORMAL = the radial up at the sheet
// Depth drives everything: opacity, colour falloff and the foam line.
//   * Shallow (0.10 m .. CLEAR_DEPTH): nearly clear so the bed, its stones and
//     the green weed read through the sheet.
//   * Deep: teal then deep blue-green; thick.
//   * Foam: a broken white line where the sheet meets the land (depth <
//     FOAM_DEPTH_M), breathing with one lapping harmonic.
//   * Ripples: two drifting wave trains perturb the normal so the sun glints
//     (specular sparkle on open water, never a flat sheet).
//   * Seen from below (back face): the sheet thickens and leans deep blue-green
//     -- the underwater light falloff of the kelp bed (rewild_6).
// WebGL2 / Compatibility safe: one texture unit (the generated weed bed); no
// screen or depth reads.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, specular_schlick_ggx, shadows_disabled;

// Mirrors core/world/water_clarity.gd (pinned by test_meadow_rocks_t146.gd).
uniform float u_min_depth : hint_range(0.02, 1.0) = 0.10;
uniform float u_clear_depth : hint_range(0.1, 4.0) = 0.90;
uniform float u_deep_depth : hint_range(0.5, 12.0) = 3.20;
uniform float u_clear_alpha : hint_range(0.0, 1.0) = 0.14;
uniform float u_deep_alpha : hint_range(0.0, 1.0) = 0.90;
uniform float u_alpha_power : hint_range(0.2, 2.0) = 0.62;
uniform vec3 u_teal_tint : source_color = vec3(0.09, 0.33, 0.31);
uniform vec3 u_deep_tint : source_color = vec3(0.05, 0.17, 0.22);
uniform float u_foam_depth_m : hint_range(0.02, 1.0) = 0.16;
uniform vec3 u_foam_color : source_color = vec3(0.90, 0.94, 0.95);
uniform float u_foam_alpha : hint_range(0.0, 1.0) = 0.92;
uniform float u_under_alpha_add : hint_range(0.0, 0.6) = 0.30;
uniform float u_under_deep_mix : hint_range(0.0, 1.0) = 0.55;
uniform float u_ripple_amp : hint_range(0.0, 1.0) = 0.30;
uniform float u_ripple_scale : hint_range(0.05, 4.0) = 0.55;
uniform float u_sparkle : hint_range(0.0, 1.0) = 0.55;
uniform float u_roughness : hint_range(0.02, 1.0) = 0.12;
// ROUND 32: reflection softens with view distance instead of staying a mirror,
// and the shallow body leans dark/muddy so the pond does not read as pale sky.
uniform float u_reflect_soft_near : hint_range(0.0, 20.0) = 0.5;
uniform float u_reflect_soft_far : hint_range(1.0, 120.0) = 10.0;
uniform float u_far_roughness : hint_range(0.1, 1.0) = 1.0;
uniform float u_far_specular : hint_range(0.0, 1.0) = 0.0;
uniform float u_specular : hint_range(0.0, 1.0) = 0.45;
uniform float u_shallow_darken : hint_range(0.2, 1.0) = 0.38;
uniform float u_clean_shallow_darken : hint_range(0.3, 1.0) = 1.00;
uniform vec3 u_mud_tint : source_color = vec3(0.10, 0.09, 0.055);
uniform float u_mud_mix : hint_range(0.0, 1.0) = 0.68;
uniform float u_clean_mud_mix : hint_range(0.0, 1.0) = 0.04;
// ROUND 34: clear/frozen lakes hold a richer, clearer blue-green at eye
// height. The bog values above stay untouched through the murk blend.
uniform vec3 u_clean_teal_tint : source_color = vec3(0.20, 0.66, 0.74);
uniform vec3 u_clean_deep_tint : source_color = vec3(0.07, 0.32, 0.56);
uniform float u_clean_teal_mix : hint_range(0.0, 1.0) = 0.88;
uniform float u_clean_deep_mix : hint_range(0.0, 1.0) = 0.80;
uniform float u_clean_saturation : hint_range(1.0, 2.0) = 1.30;
uniform float u_clean_alpha_lift : hint_range(0.0, 0.4) = 0.16;
// T149 DEEP LIGHT SHAFTS: bright drifting wedges in the underwater branch,
// strongest in the deep kelp band, so a deep frame reads as sunlit water
// with a blue-green falloff instead of one flat teal sheet.
uniform float u_light_shafts : hint_range(0.0, 1.0) = 0.62;
uniform vec3 u_shaft_color : source_color = vec3(0.72, 0.93, 0.84);
// T0G06T-SYN-BGNAZ KELP BED: a generated weed texture on the underwater bed,
// sampled with a ripple-normal UV offset (refraction) and lit by animated
// caustics. One texture unit; still no screen or depth reads.
uniform sampler2D weed_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform float u_weed_uv : hint_range(0.02, 2.0) = 0.42;
uniform float u_weed_mix : hint_range(0.0, 1.0) = 0.55;
uniform float u_refract : hint_range(0.0, 0.30) = 0.08;
uniform float u_caustics : hint_range(0.0, 1.0) = 0.60;
uniform vec3 u_caustic_tint : source_color = vec3(0.80, 0.98, 0.88);

varying float v_depth;
varying float v_murk;
varying vec2 v_loc;
varying vec3 v_up;
varying float v_cam_dist;

float _w_hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float _w_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = _w_hash(i);
	float b = _w_hash(i + vec2(1.0, 0.0));
	float c = _w_hash(i + vec2(0.0, 1.0));
	float d = _w_hash(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float _w_fbm(vec2 p) {
	return 0.55 * _w_noise(p) + 0.30 * _w_noise(p * 2.07 + vec2(3.1, 1.7))
		+ 0.15 * _w_noise(p * 4.30 + vec2(7.7, 2.9));
}

void vertex() {
	v_depth = UV.x;
	v_murk = UV.y;
	v_loc = VERTEX.xz;
	v_up = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	v_cam_dist = length((MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz);
}

void fragment() {
	float depth = max(v_depth, 0.0);
	float murk = clamp(v_murk, 0.0, 1.0);
	float bog = smoothstep(0.35, 0.95, murk);
	float clean = 1.0 - bog;
	vec3 tint = COLOR.rgb;
	// ROUND 32: shallows hold a darker body colour so bog water reads dark.
	// ROUND 33: clear/frozen lakes keep most of their climate tint; only murky
	// bog water takes the strong shallow darkening. ROUND 34: clear water also
	// lifts its hue saturation so the shallow tint is not a pale grey sheet.
	float tint_l = dot(tint, vec3(0.2126, 0.7152, 0.0722));
	tint = mix(tint, clamp(mix(vec3(tint_l), tint, u_clean_saturation), 0.0, 1.0), clean);
	float shallow_dark = mix(u_clean_shallow_darken, u_shallow_darken, murk);
	tint *= mix(shallow_dark, 1.0, smoothstep(0.0, u_clear_depth, depth));
	// Depth colour falloff: clear climate tint -> teal -> deep blue-green.
	// Clear water holds a richer teal and turns teal sooner (lakes are often
	// under 1 m over the near bed); bog water keeps the round-32 values.
	vec3 teal_c = mix(u_clean_teal_tint, u_teal_tint * 0.82, bog);
	vec3 deep_c = mix(u_clean_deep_tint, u_deep_tint, bog);
	float teal_amt = mix(u_clean_teal_mix, 0.88, bog);
	float deep_amt = mix(u_clean_deep_mix, 1.0, bog);
	float teal_lo = mix(0.06, u_clear_depth * 0.35, bog);
	float teal_hi = mix(u_clear_depth * 0.95, u_clear_depth * 1.6, bog);
	float deep_lo = mix(u_deep_depth * 0.55, u_deep_depth, bog);
	float deep_hi = mix(u_deep_depth * 1.05, u_deep_depth * 1.9, bog);
	vec3 c = mix(tint, teal_c, smoothstep(teal_lo, teal_hi, depth) * teal_amt);
	c = mix(c, deep_c, smoothstep(deep_lo, deep_hi, depth) * deep_amt);
	// Opacity: clear shallow water (bed, stones, weed), thick deep water.
	float k = clamp((depth - u_min_depth) / max(u_deep_depth - u_min_depth, 0.01), 0.0, 1.0);
	float a = mix(u_clear_alpha, u_deep_alpha, pow(k, u_alpha_power));
	// ROUND 34: clear lakes carry a little more of their body colour than the
	// bog law so the foreground reads blue-green, not just wet lakebed. The
	// 0.10 m wade line stays transparent.
	a = mix(a, clamp(a + u_clean_alpha_lift * smoothstep(0.02, 0.25, depth), 0.0, 0.92), clean);
	if (depth <= u_min_depth) {
		a = 0.0;
	}
	// Ripple trains: two drifting harmonics perturb the normal.
	vec2 w = v_loc * u_ripple_scale;
	float t = TIME;
	vec2 g1 = vec2(cos(w.x * 0.9 + w.y * 0.4 + t * 1.7), cos(w.x * -0.3 + w.y * 1.1 + t * 1.3));
	vec2 g2 = vec2(cos(w.x * 2.3 - w.y * 1.7 + t * 2.9 + 1.7), cos(w.x * 0.8 + w.y * 2.7 - t * 2.3 + 0.4));
	vec2 g = (g1 * 0.62 + g2 * 0.38) * u_ripple_amp;
	// Foam line at the land contact: depth < band, broken, lapping.
	float lap = 0.5 + 0.5 * sin(t * 1.35 + v_loc.x * 0.11 + v_loc.y * 0.07);
	float band = u_foam_depth_m * (0.80 + 0.50 * lap);
	float foam_band = 1.0 - smoothstep(0.0, band, depth);
	float fn = _w_fbm(v_loc * 1.9 + vec2(t * 0.35, t * 0.11)) * 0.6
		+ _w_noise(v_loc * 5.3 + vec2(t * 0.22, 2.1)) * 0.4;
	float foam = clamp(foam_band * smoothstep(0.30, 0.62, fn) * u_foam_alpha, 0.0, u_foam_alpha);
	// T154 CRISP WATER-EDGE FOAM: a solid froth lip right on the land contact
	// (depth 0.03-0.20 m) plus a wider broken lace band behind it, so the
	// white line along the bank reads at a glance from a low close camera
	// instead of a faint noise-gated wedge.
	float lip_w = 0.13 + 0.09 * lap;
	float lip = (1.0 - smoothstep(lip_w * 0.45, lip_w, depth)) * smoothstep(0.0, 0.035, depth + 0.02);
	float lace_w = u_foam_depth_m * (1.55 + 0.75 * lap);
	float lace = (1.0 - smoothstep(band * 0.8, lace_w, depth)) * smoothstep(0.36, 0.60, fn);
	float edge_foam = clamp(max(lip * (0.78 + 0.22 * smoothstep(0.25, 0.75, fn)), lace * 0.82), 0.0, 1.0);
	foam = clamp(max(foam, edge_foam) * u_foam_alpha, 0.0, 1.0);
	// Mud / weed tint under the surface: the generated weed bed grain mixes a
	// brown-olive mud tone into the shallow and mid water body.
	float mud_n = texture(weed_tex, v_loc * u_weed_uv + g * u_refract * 6.0).r;
	float mud_band = (1.0 - smoothstep(u_clear_depth * 0.7, u_deep_depth, depth)) * smoothstep(0.03, 0.28, depth);
	float mud_mix = mix(u_clean_mud_mix, u_mud_mix, murk);
	c = mix(c, u_mud_tint * (0.72 + 0.56 * mud_n), mud_band * mud_mix);
	// Open-water sparkle: fine glints fade in past the shallows.
	float sp = smoothstep(0.74, 0.97, _w_noise(v_loc * 6.5 + vec2(t * 0.9, t * -0.6)) * 0.6
		+ _w_noise(v_loc * 17.0 + vec2(t * -1.3, t * 0.7)) * 0.4);
	float spark = sp * u_sparkle * smoothstep(0.35, 1.2, depth) * (1.0 - foam_band);
	vec3 alb = mix(c, u_foam_color, foam);
	alb = mix(alb, vec3(0.95, 0.97, 0.98), spark * 0.55);
	float alpha = max(a, foam * 0.95);
	// The underwater side: seen from below the sheet leans to the blue-green
	// falloff and thickens, so the kelp bed reads through coloured water.
	if (!FRONT_FACING) {
		// T149: the deep falloff follows the sheet's own depth (teal at the
		// kelp edge, deep blue-green at KELP_MAX_DEPTH), not the surface band.
		vec3 deep_col = mix(u_teal_tint, u_deep_tint, smoothstep(1.0, 2.8, depth));
		// T160 KELP-BED FALLOFF: lightest over the shallow weed bed (depth
		// 1.0-1.3 m, where the kelp sits) falling to the deep blue-green by
		// 2.6 m, so the bed reads against a lit depth gradient instead of one
		// murky teal plate (T154 section 7 gap 6).
            vec3 bed_col = mix(u_shaft_color * 0.80, deep_col * 0.90, smoothstep(0.9, 2.9, depth));
		alb = mix(alb, bed_col * 1.20 + vec3(0.02, 0.10, 0.08), clamp(u_under_deep_mix * (0.45 + 0.55 * smoothstep(0.3, 2.2, depth)), 0.0, 0.92));
            // T0G06T-SYN-BGNAZ: the weed bed. Refraction offsets the bed sample
            // by the ripple normal so the fronds warp with the surface (seen
            // through wavy water, not a flat plate); the generated weed texture
            // gives the bed grain; caustics add the dancing bright filaments
            // sunlight leaves on a shallow bed.
            vec2 bed_uv = v_loc * u_weed_uv + g * u_refract * 6.0;
            float weed = texture(weed_tex, bed_uv).r;
            alb *= 1.0 + (weed - 0.5) * 1.4 * u_weed_mix;
            float ca = _w_fbm(bed_uv * 3.4 + vec2(t * 0.55, t * 0.31));
            float cb = _w_noise(bed_uv * 8.1 - vec2(t * 0.47, t * 0.23));
            float caust = smoothstep(0.66, 0.95, ca * 0.62 + cb * 0.38) * u_caustics * smoothstep(0.8, 2.2, depth);
            alb = mix(alb, u_caustic_tint, caust * 0.55);
		// Light shafts: long soft wedges drifting across the sheet from below.
		float sh_n = _w_fbm(vec2(v_loc.x * 0.42 + t * 0.16, v_loc.y * 0.16 - t * 0.05));
		float sh_n2 = _w_noise(vec2(v_loc.x * 1.05 - t * 0.12, v_loc.y * 0.38 + t * 0.04));
		float shaft = smoothstep(0.50, 0.80, sh_n * 0.65 + sh_n2 * 0.35);
		shaft *= u_light_shafts * smoothstep(0.8, 2.4, depth);
		alpha = clamp(alpha + u_under_alpha_add * (0.55 + 0.45 * smoothstep(0.4, 2.4, depth)) + shaft * 0.20, 0.0, 0.95);
		alb = mix(alb, u_shaft_color * (0.9 + 0.3 * sh_n), shaft * 0.55);
	} else {
		// T0G06T-SYN-BGNAZ: caustics + weed grain on the SURFACE too, so a kelp
		// bed seen from above (the usual shot) reads as a lit, textured bed
		// through the translucent sheet, not just from below.
		vec2 f_uv = v_loc * u_weed_uv + g * u_refract * 6.0;
		float f_weed = texture(weed_tex, f_uv).r;
		float f_ca = _w_fbm(f_uv * 3.4 + vec2(t * 0.55, t * 0.31));
		float f_cb = _w_noise(f_uv * 8.1 - vec2(t * 0.47, t * 0.23));
		float f_caust = smoothstep(0.58, 0.90, f_ca * 0.62 + f_cb * 0.38) * u_caustics * smoothstep(0.9, 2.4, depth);
		alb = mix(alb, u_caustic_tint, f_caust * 0.55);
		alb *= 1.0 + (f_weed - 0.5) * 0.6 * u_weed_mix;
	}
	ALBEDO = alb;
	ALPHA = clamp(alpha, 0.0, 0.96);
	vec3 up = normalize(v_up);
	vec3 ref = abs(up.y) < 0.9 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0);
	vec3 ea = normalize(cross(ref, up));
	vec3 nb = cross(up, ea);
	vec3 wn = normalize(up + ea * g.x + nb * g.y);
	if (!FRONT_FACING) {
		wn = -wn;
	}
	NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
	// Reflection softens with view distance: near water keeps ripples and a
	// modest sheen, far water roughens and loses mirror-like sky reflection.
	float soft = smoothstep(u_reflect_soft_near, u_reflect_soft_far, v_cam_dist);
	float base_rough = mix(u_roughness + (1.0 - sp) * 0.05, 0.55, foam);
	float water_rough = mix(base_rough, u_far_roughness, soft);
	ROUGHNESS = clamp(mix(water_rough, 0.78, foam), 0.02, 1.0);
	SPECULAR = clamp(mix(mix(u_specular, u_far_specular, soft), 0.25, foam), 0.0, 1.0);
	METALLIC = 0.0;
}
