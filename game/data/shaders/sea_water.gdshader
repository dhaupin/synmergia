// SEA WATER SHADER (terrain/biomes AAA pass, labs/prd-terrain-aaa.md 3.7).
// One spatial shader for the global sea shell AND the clipmap's local sea
// sheets. WebGL2 / Compatibility safe: no depth texture, no screen texture,
// no extra pass, no bound textures.
//
// Depth comes from the vertex colour ALPHA on local sheets (0 = shore,
// 1 = 2 m deep and beyond). The global shell has no vertex colour, and
// u_local_sheet = 0 makes it read deep everywhere.
//
// Look: three TIME-scrolling ripple trains plus a near-field detail wave
// perturb the world normal; Fresnel mixes shallow_color -> deep_color
// towards sky_color at grazing, with a subtle shallow shimmer; a sharp sun
// glint (and a fine sparkle) from sun_dir/sun_color; a broken foam band
// where the local depth crosses the shore that pulses in and out like a
// swash line (u_foam_pulse); ALPHA from u_alpha (foam is more opaque).
shader_type spatial;
render_mode blend_mix, cull_back, depth_draw_never, specular_schlick_ggx;

uniform vec4 shallow_color : source_color = vec4(0.26, 0.56, 0.62, 1.0);
uniform vec4 deep_color : source_color = vec4(0.05, 0.22, 0.39, 1.0);
uniform vec4 sky_color : source_color = vec4(0.62, 0.76, 0.86, 1.0);
uniform vec4 foam_color : source_color = vec4(0.92, 0.96, 0.98, 1.0);
uniform vec4 sun_color : source_color = vec4(1.0, 0.94, 0.80, 1.0);
uniform vec3 sun_dir = vec3(0.3, 0.8, 0.4);
uniform float u_alpha : hint_range(0.0, 1.0) = 0.62;
uniform float u_local_sheet : hint_range(0.0, 1.0) = 0.0;
uniform float u_wave_scale : hint_range(0.05, 8.0) = 1.0;
uniform float u_foam_width : hint_range(0.0, 1.0) = 0.18;
uniform float u_foam_pulse : hint_range(0.0, 1.0) = 0.35;
uniform float u_wave_detail : hint_range(0.0, 1.5) = 0.6;

varying vec3 v_ppos;
varying vec3 v_wn;
varying float v_depth;
varying float v_vdist;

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

void vertex() {
	v_ppos = VERTEX;
	v_wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	v_vdist = length((MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz);
	float depth = u_local_sheet > 0.5 ? clamp(COLOR.a, 0.0, 1.0) : 1.0;
	v_depth = depth;
	// Gentle swell on local sheets only, faded out at the shore and at the
	// deep edge of the sheet; bounded to a few centimetres.
	if (u_local_sheet > 0.5) {
		vec3 u = normalize(VERTEX);
		float t = TIME * 1.15;
		float n1 = sin(VERTEX.x * 0.21 + t) * cos(VERTEX.z * 0.17 - t * 0.8);
		float n2 = sin(VERTEX.y * 0.33 + t * 1.3) * cos(VERTEX.x * 0.11 + t * 0.6);
		float sw = smoothstep(0.0, 0.22, depth) * (1.0 - smoothstep(0.85, 1.0, depth));
		VERTEX += u * ((n1 * 0.018 + n2 * 0.012) * sw * clamp(u_wave_scale, 0.3, 2.0));
		v_ppos = VERTEX;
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
	float e = 0.35;
	float h0 = _ripple(p, t);
	float hx = _ripple(p + vec2(e, 0.0), t);
	float hz = _ripple(p + vec2(0.0, e), t);
	float calm = u_local_sheet > 0.5 ? 1.0 : 1.35;
	// Ripple slope fades with distance so the grazing far water stays calm
	// and never aliases into streaked white noise.
	float rfade = 1.0 - smoothstep(120.0, 900.0, v_vdist);
	vec2 g = vec2(hx - h0, hz - h0) / e * (0.075 * calm) * mix(0.18, 1.0, rfade);
	// Near-field detail wave: a cheap analytic pair of high-frequency sines
	// breaks up the broad ripple at close range and fades out by 260 m.
	float dfade = 1.0 - smoothstep(40.0, 260.0, v_vdist);
	float ddx = cos(p.x * 3.1 + p.y * 1.7 + t * 2.6);
	float ddz = cos(p.y * 3.4 - p.x * 0.9 - t * 2.1);
	vec2 gd = vec2(ddx, ddz) * (0.028 * clamp(u_wave_detail, 0.0, 1.5) * dfade * calm);
	wn = normalize(wn - tx * (g.x + gd.x) - tz * (g.y + gd.y));
	NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
	vec3 V = normalize(VIEW);
	float ndv = clamp(dot(NORMAL, V), 0.0, 1.0);
	float fres = pow(1.0 - ndv, 5.0);
	float d = clamp(v_depth, 0.0, 1.0);
	// Depth colour: shallow turquoise near the shore, deep blue beyond.
	vec3 body = mix(shallow_color.rgb, deep_color.rgb, smoothstep(0.05, 0.85, d));
	// Shallow shimmer: the ripple height nudges the turquoise near the shore
	// so the shallows breathe without another texture fetch.
	float shimmer = clamp(h0 * 0.10, -0.05, 0.05) * (1.0 - smoothstep(0.0, 0.5, d));
	body += shallow_color.rgb * shimmer;
	// Fresnel sky tint at grazing angles: kept as a sheen over the water body
	// so the sea keeps its blue in a far, low-eye view.
	vec3 col = mix(body, sky_color.rgb, clamp(0.03 + fres * 0.42, 0.0, 0.50));
	// Sun glint (sharp specular) plus a soft sun-side scatter lift.
	vec3 sv = normalize((VIEW_MATRIX * vec4(normalize(sun_dir), 0.0)).xyz);
	float sd = max(dot(sv, NORMAL), 0.0);
	float spec = pow(max(dot(reflect(-sv, NORMAL), V), 0.0), 170.0);
	float spec2 = pow(max(dot(reflect(-sv, NORMAL), V), 0.0), 420.0);
	col += sun_color.rgb * (spec * 1.1 + spec2 * 0.55 + pow(sd, 6.0) * 0.03);
	// Shoreline foam: a broken band where the local depth is near zero. The
	// band width pulses in and out like a swash line, with a thin foam lip
	// riding its outer edge.
	float pulse = 0.5 + 0.5 * sin(t * 0.85 + wuv.x * 0.18 + wuv.y * 0.14);
	float reach = max(u_foam_width * (0.85 + 0.55 * pulse * clamp(u_foam_pulse, 0.0, 1.0)), 0.001);
	float band = 1.0 - smoothstep(0.0, reach, d);
	float fn = _vnoise(p * 4.0 + vec2(t * 0.45 + pulse * 0.35, t * 0.20));
	float fn2 = _vnoise(p * 9.5 - vec2(t * 0.60, -t * 0.30));
	float foam = clamp(band * (0.45 + 0.85 * fn * (0.6 + 0.4 * fn2)), 0.0, 1.0);
	float lip = smoothstep(reach * 0.55, reach * 0.85, d) * (1.0 - smoothstep(reach * 0.85, reach * 1.06, d));
	foam = clamp(foam + lip * 0.30 * clamp(u_foam_pulse, 0.0, 1.0) * (0.5 + 0.5 * fn2) * (1.0 - smoothstep(0.85, 1.0, d)), 0.0, 1.0);
	col = mix(col, foam_color.rgb, foam * 0.9);
	ALBEDO = col;
	ROUGHNESS = mix(0.08, 0.55, foam);
	SPECULAR = 0.55;
	ALPHA = clamp(mix(u_alpha, 1.0, foam * 0.6), 0.0, 1.0);
}
