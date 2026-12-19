// SEA WATER SHADER (terrain/biomes AAA pass, labs/prd-terrain-aaa.md 3.7).
// One spatial shader for the global sea shell AND the clipmap's local sea
// sheets. WebGL2 / Compatibility safe: no depth texture, no screen texture,
// no extra pass, no bound textures, no loops.
//
// Depth comes from the vertex colour ALPHA on local sheets (0 = shore,
// 1 = 2 m deep and beyond). The global shell has no vertex colour, and
// u_local_sheet = 0 makes it read deep everywhere.
//
// Look: three TIME-scrolling ripple trains plus a near-field detail wave
// perturb the world normal; the trains run on the wind heading (u_wave_dir)
// so the swell of the local sheets and the ripples of the shell share one
// direction. Fresnel mixes shallow_color -> shoal_color -> deep_color
// towards sky_color at grazing, with a subtle shallow shimmer; a sharp sun
// glint (and a fine sparkle) from sun_dir/sun_color with a warm colour
// fringe; a broken shore foam band where the local depth crosses the shore
// that pulses in and out like a swash line (u_foam_pulse), plus up to three
// thin breaker foam rings that wash in and out (u_breaker_bands, unrolled);
// whitecaps on the crests of the local sheet swell (u_whitecap); ALPHA from
// u_alpha (foam is more opaque).
shader_type spatial;
render_mode blend_mix, cull_back, depth_draw_never, specular_schlick_ggx;

uniform vec4 shallow_color : source_color = vec4(0.26, 0.56, 0.62, 1.0);
uniform vec4 shoal_color : source_color = vec4(0.30, 0.78, 0.74, 1.0);
uniform vec4 deep_color : source_color = vec4(0.05, 0.22, 0.39, 1.0);
uniform vec4 sky_color : source_color = vec4(0.62, 0.76, 0.86, 1.0);
uniform vec4 foam_color : source_color = vec4(0.92, 0.96, 0.98, 1.0);
uniform vec4 sun_color : source_color = vec4(1.0, 0.94, 0.80, 1.0);
uniform vec3 sun_dir = vec3(0.3, 0.8, 0.4);
uniform vec3 u_wave_dir = vec3(1.0, 0.0, 0.35);
uniform float u_alpha : hint_range(0.0, 1.0) = 0.62;
uniform float u_local_sheet : hint_range(0.0, 1.0) = 0.0;
uniform float u_wave_scale : hint_range(0.05, 8.0) = 1.0;
uniform float u_wave_amp : hint_range(0.0, 1.5) = 0.8;
uniform float u_wave_freq : hint_range(0.4, 2.0) = 1.0;
uniform float u_foam_width : hint_range(0.0, 1.0) = 0.18;
uniform float u_foam_pulse : hint_range(0.0, 1.0) = 0.35;
uniform float u_wave_detail : hint_range(0.0, 1.5) = 0.6;
uniform float u_shoal_mix : hint_range(0.0, 1.0) = 0.6;
uniform float u_breaker_bands : hint_range(1.0, 3.0) = 2.0;
uniform float u_breaker_gap : hint_range(0.05, 0.4) = 0.14;
uniform float u_breaker_speed : hint_range(0.2, 2.0) = 0.8;
uniform float u_whitecap : hint_range(0.0, 1.0) = 0.35;

varying vec3 v_ppos;
varying vec3 v_wn;
varying float v_depth;
varying float v_vdist;
varying float v_crest;

float _hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

// Cheap value noise in [0, 1] on a 2D lattice (the ripple field body).
float _vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = _hash(i);
	float b = _hash(i + vec2(1.0, 0.0));
	float c = _hash(i + vec2(0.0, 1.0));
	float d = _hash(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

// The ripple height field: three crossing wave trains and one noise octave,
// all drifting with TIME (a sum of sines plus value noise stays GPU cheap
// and needs no texture).
float _ripple(vec2 p, float t) {
	float a = sin(p.x * 1.0 + p.y * 0.35 + t * 1.3) * 0.50;
	float b = sin(p.x * -0.45 + p.y * 1.1 - t * 1.0) * 0.35;
	float c = sin(p.x * 1.85 - p.y * 1.45 + t * 1.9) * 0.22;
	float d = _vnoise(p * 1.7 + vec2(t * 0.25, -t * 0.18)) * 0.75;
	return a + b + c + d;
}

// One shore breaker ring: a thin foam band centred at `centre` (in depth
// units) with width `width`, washing in and out with TIME and broken by the
// same value noise the swash band uses. The caller unrolls the three rings
// (no loops in the fragment path).
float _breaker_ring(float d, float centre, float width, float t, vec2 wuv, float speed) {
	float wash = sin(t * speed * 0.85 + wuv.x * 0.16 + wuv.y * 0.13 + centre * 9.0);
	float c = centre + width * (0.45 + 0.45 * wash);
	float w = width * (0.55 + 0.30 * max(-wash, 0.0));
	float m = 1.0 - smoothstep(0.0, max(w, 0.001), abs(d - c));
	float br = _vnoise(vec2(c * 41.0 + t * 0.40, wuv.x * 0.21 + wuv.y * 0.17));
	return clamp(m * (0.30 + 0.80 * br), 0.0, 1.0);
}

// The wind heading in the sphere's tangent plane: normalised, with a stable
// fallback when the uniform is degenerate (zero or pointing straight along
// the surface normal, which leaves no tangent direction).
vec2 _heading(vec2 h, float plane_k) {
	float m = length(h);
	if (m < 0.0001 || abs(plane_k) > 0.999) {
		h = vec2(1.0, 0.35);
		m = length(h);
	}
	return h / m;
}

void vertex() {
	v_ppos = VERTEX;
	v_wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	v_vdist = length((MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz);
	float depth = u_local_sheet > 0.5 ? clamp(COLOR.a, 0.0, 1.0) : 1.0;
	v_depth = depth;
	v_crest = 0.0;
	// Gentle swell on local sheets only, faded out at the shore and at the
	// deep edge of the sheet; bounded to a few centimetres. The swell rides
	// the wind heading (u_wave_dir projected onto the local tangent plane)
	// and its amplitude/frequency are tiered by u_wave_amp/u_wave_freq.
	if (u_local_sheet > 0.5) {
		vec3 u = normalize(VERTEX);
		vec3 ref = abs(u.y) < 0.92 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0);
		vec3 tx = normalize(cross(ref, u));
		vec3 tz = cross(u, tx);
		vec2 hd = _heading(u_wave_dir.xz, abs(u_wave_dir.y));
		vec2 rel = vec2(dot(VERTEX, tx), dot(VERTEX, tz));
		float along = dot(rel, hd);
		float across = dot(rel, vec2(-hd.y, hd.x));
		float t = TIME * 1.15;
		float fr = clamp(u_wave_freq, 0.4, 2.0);
		float am = clamp(u_wave_amp, 0.0, 1.5);
		float n1 = sin(along * 0.21 * fr + t) * cos(across * 0.17 * fr - t * 0.8);
		float n2 = sin(across * 0.33 * fr + t * 1.3) * cos(along * 0.11 * fr + t * 0.6);
		float sw = smoothstep(0.0, 0.22, depth) * (1.0 - smoothstep(0.85, 1.0, depth));
		VERTEX += u * ((n1 * 0.018 + n2 * 0.012) * sw * clamp(u_wave_scale, 0.3, 2.0) * (0.55 + 0.45 * am));
		v_ppos = VERTEX;
		// Crest signal for the whitecap law: a crest is a high swell peak and
		// fades with distance so far water stays calm.
		float swell = n1 * 0.6 + n2 * 0.4;
		float cfade = 1.0 - smoothstep(140.0, 620.0, v_vdist);
		v_crest = max(swell, 0.0) * sw * clamp(u_wave_amp, 0.0, 1.5) * cfade;
	}
}

void fragment() {
	float t = TIME;
	vec3 wn = normalize(v_wn);
	// Tangent frame on the sphere surface (planet-relative: VERTEX is the
	// planet-relative model position, so the ripple field stays still
	// through a floating-origin shift). The ripple coordinates ride the
	// sphere's own tangent plane, never a fixed xz plane: an xz projection
	// compresses toward the horizon and turns the waves into radial streaks.
	vec3 wup = normalize(v_ppos);
	vec3 ref = abs(wup.y) < 0.92 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0);
	vec3 tx = normalize(cross(ref, wup));
	vec3 tz = cross(wup, tx);
	vec2 wuv = vec2(dot(v_ppos, tx), dot(v_ppos, tz));
	vec2 p = wuv * (0.16 * clamp(u_wave_scale, 0.05, 8.0));
	// The wave heading in this tangent frame: the ripple trains travel along
	// it, so the local sheet swell and the shell ripples share one direction.
	vec3 surf_n = normalize(cross(tx, tz));
	vec2 hraw = vec2(dot(u_wave_dir, tx), dot(u_wave_dir, tz));
	vec2 hd = _heading(hraw, dot(u_wave_dir, surf_n) / max(length(u_wave_dir), 0.0001));
	float fr = clamp(u_wave_freq, 0.4, 2.0);
	float along_p = dot(p, hd) * fr;
	float across_p = dot(p, vec2(-hd.y, hd.x)) * fr;
	float e = 0.35;
	float h0 = _ripple(vec2(along_p, across_p), t);
	float hx = _ripple(vec2(along_p + e, across_p), t);
	float hz = _ripple(vec2(along_p, across_p + e), t);
	float calm = u_local_sheet > 0.5 ? 1.0 : 1.35;
	// Ripple slope fades with distance so the grazing far water stays calm
	// and never aliases into streaked white noise.
	float rfade = 1.0 - smoothstep(120.0, 900.0, v_vdist);
	vec2 g2 = vec2(hx - h0, hz - h0) / e * (0.075 * calm) * mix(0.18, 1.0, rfade);
	vec2 g = hd * g2.x + vec2(-hd.y, hd.x) * g2.y;
	// Near-field detail wave: a cheap analytic pair of high-frequency sines
	// breaks up the broad ripple at close range and fades out by 260 m.
	float dfade = 1.0 - smoothstep(40.0, 260.0, v_vdist);
	float ddx = cos(along_p * 3.1 + across_p * 1.7 + t * 2.6);
	float ddz = cos(across_p * 3.4 - along_p * 0.9 - t * 2.1);
	vec2 gd2 = vec2(ddx, ddz) * (0.028 * clamp(u_wave_detail, 0.0, 1.5) * dfade * calm);
	vec2 gd = hd * gd2.x + vec2(-hd.y, hd.x) * gd2.y;
	wn = normalize(wn - tx * (g.x + gd.x) - tz * (g.y + gd.y));
	NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
	vec3 V = normalize(VIEW);
	float ndv = clamp(dot(NORMAL, V), 0.0, 1.0);
	float fres = pow(1.0 - ndv, 5.0);
	float d = clamp(v_depth, 0.0, 1.0);
	// Depth colour: shallow turquoise near the shore, a turquoise shoal band
	// across the mid depths, deep blue beyond.
	vec3 body = mix(shallow_color.rgb, deep_color.rgb, smoothstep(0.05, 0.85, d));
	float shoal_band = smoothstep(0.10, 0.34, d) * (1.0 - smoothstep(0.36, 0.72, d));
	body = mix(body, shoal_color.rgb, shoal_band * clamp(u_shoal_mix, 0.0, 1.0));
	// Shallow shimmer: the ripple height nudges the turquoise near the shore
	// so the shallows breathe without another texture fetch.
	float shimmer = clamp(h0 * 0.10, -0.05, 0.05) * (1.0 - smoothstep(0.0, 0.5, d));
	body += shallow_color.rgb * shimmer;
	// Fresnel sky tint at grazing angles: kept as a sheen over the water body
	// so the sea keeps its blue in a far, low-eye view.
	vec3 col = mix(body, sky_color.rgb, clamp(0.03 + fres * 0.42, 0.0, 0.50));
	// Sun glint (sharp specular) plus a soft sun-side scatter lift and a
	// colour fringe: the wide low-power lobe tinted between shoal and sun.
	vec3 sv = normalize((VIEW_MATRIX * vec4(normalize(sun_dir), 0.0)).xyz);
	float sd = max(dot(sv, NORMAL), 0.0);
	float spec = pow(max(dot(reflect(-sv, NORMAL), V), 0.0), 170.0);
	float spec2 = pow(max(dot(reflect(-sv, NORMAL), V), 0.0), 420.0);
	float fringe = pow(max(dot(reflect(-sv, NORMAL), V), 0.0), 22.0);
	col += sun_color.rgb * (spec * 1.1 + spec2 * 0.55 + pow(sd, 6.0) * 0.03);
	col += mix(shoal_color.rgb, sun_color.rgb, 0.55) * (fringe * 0.06 * mix(0.35, 1.0, rfade));
	// Shoreline foam: a broken band where the local depth is near zero. The
	// band width pulses in and out like a swash line, with a thin foam lip
	// riding its outer edge. This swash band stays the authoritative shore
	// foam; the breaker rings below are added on top of it.
	float pulse = 0.5 + 0.5 * sin(t * 0.85 + wuv.x * 0.18 + wuv.y * 0.14);
	float reach = max(u_foam_width * (0.85 + 0.55 * pulse * clamp(u_foam_pulse, 0.0, 1.0)), 0.001);
	float band = 1.0 - smoothstep(0.0, reach, d);
	float fn = _vnoise(p * 4.0 + vec2(t * 0.45 + pulse * 0.35, t * 0.20));
	float fn2 = _vnoise(p * 9.5 - vec2(t * 0.60, -t * 0.30));
	float foam = clamp(band * (0.45 + 0.85 * fn * (0.6 + 0.4 * fn2)), 0.0, 1.0);
	float lip = smoothstep(reach * 0.55, reach * 0.85, d) * (1.0 - smoothstep(reach * 0.85, reach * 1.06, d));
	foam = clamp(foam + lip * 0.30 * clamp(u_foam_pulse, 0.0, 1.0) * (0.5 + 0.5 * fn2) * (1.0 - smoothstep(0.85, 1.0, d)), 0.0, 1.0);
	// Breaker rings: up to three thin foam bands seaward of the swash line,
	// unrolled (no loops), each washing in and out with TIME and broken by
	// noise. u_breaker_bands gates the second and third ring.
	float gap = clamp(u_breaker_gap, 0.05, 0.40);
	float bspeed = clamp(u_breaker_speed, 0.2, 2.0);
	float bwidth = max(reach * 0.42, 0.025);
	float br1 = _breaker_ring(d, reach * 1.35 + gap * 0.25, bwidth, t, wuv, bspeed);
	float br2 = _breaker_ring(d, reach * 1.35 + gap * 1.45, bwidth * 0.85, t, wuv, bspeed * 0.92)
		* step(1.5, u_breaker_bands);
	float br3 = _breaker_ring(d, reach * 1.35 + gap * 2.55, bwidth * 0.72, t, wuv, bspeed * 0.84)
		* step(2.5, u_breaker_bands);
	float rings = clamp(br1 + br2 + br3, 0.0, 1.0) * clamp(u_foam_pulse, 0.0, 1.0) * (1.0 - smoothstep(0.70, 0.98, d));
	foam = clamp(foam + rings * 0.72, 0.0, 1.0);
	// Whitecaps: on the crests of the local sheet swell (the vertex crest
	// signal), broken by noise and faded with distance; never on the shell
	// (u_local_sheet = 0 gives no crest signal).
	float cap_noise = _vnoise(p * 5.5 + vec2(t * 0.35, t * 0.11));
	float cap = smoothstep(0.32, 0.88, v_crest) * clamp(u_whitecap, 0.0, 1.0) * (0.35 + 0.75 * cap_noise);
	cap *= u_local_sheet > 0.5 ? 1.0 : 0.0;
	foam = clamp(foam + cap * 0.80, 0.0, 1.0);
	col = mix(col, foam_color.rgb, foam * 0.9);
	ALBEDO = col;
	ROUGHNESS = mix(0.08, 0.55, foam);
	SPECULAR = 0.55;
	// Shoreline alpha fade on the local sheets: a nearly flat beach leaves
	// the sheet's grid triangles standing in 0..15 cm of water, and an
	// opaque sheet shows them as hard blue shards on the sand. Fading the
	// sheet to transparent at the very shallow end turns the waterline into
	// a soft wet edge and lets the foam band sit just seaward of it.
	float shore_fade = u_local_sheet > 0.5 ? smoothstep(0.0, 0.08, d) : 1.0;
	ALPHA = clamp(mix(u_alpha, 1.0, foam * 0.6) * shore_fade, 0.0, 1.0);
}
