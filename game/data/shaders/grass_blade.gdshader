// GRASS BLADE -- T143: the vertex wind shader for the grass-carpet layers
// that sit beside the pinned base carpet (`foliage_wind.gdshader`): golden,
// olive and reed species clumps, seed heads, wildflowers and red accent
// plants. One shared blade law: the root stays planted, the tip bends
// downwind, and gust bands travel across the whole field.
//
// One global clock: the engine's TIME. There is no per-blade CPU update and
// no per-instance wind data; every material of a field reads the same
// `wind_dir` / `wind_gust_dir` / gust constants as the base grass carpet and
// the tree canopies (foliage_wind.gdshader), so blades, seed heads, tufts and
// crowns move together and the same gust front sweeps through all of them.
//
// WebGL2 / Compatibility safe: zero texture units, no screen or depth reads,
// no custom instance attributes. Model +Y is the ground normal at the
// seat (the prop layer maps model +Y to the radial up), so the wind blows
// along the seat's tangent frame and the blades keep the ground's light law.
//
// Flatter tier look (`wind_flat` = 1, used by the LOW tier): one slow sway
// harmonic, no cross-wind flutter, a shallower bend and a steadier gust, so
// the cheap tier draws flatter blades with a simpler motion.
shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

// Material paint (white for the batches that carry their paint in COLOR).
uniform vec4 tint : source_color = vec4(1.0, 1.0, 1.0, 1.0);
// Sway strength in WORLD METRES at the tip (0 disables the wind).
uniform float wind_strength : hint_range(0.0, 1.0) = 0.14;
// Local-space sway band: root_y = local y of the base, wind_height = local
// height (root_y .. root_y + wind_height maps to 0..1).
uniform float root_y = 0.0;
uniform float wind_height : hint_range(0.01, 4.0) = 0.85;
uniform float wind_speed : hint_range(0.0, 8.0) = 1.6;
// World horizontal wind direction in the seat's tangent frame (x east, y north).
uniform vec2 wind_dir = vec2(1.0, 0.25);
// Gust-swell travel direction in the seat's tangent frame (same as foliage_wind).
uniform vec2 wind_gust_dir = vec2(0.35, -0.85);
// Gust depth: 0 = steady sway, 1 = full gust bands.
uniform float gust : hint_range(0.0, 1.0) = 0.6;
// Per-batch phase offset so the layers never tick in step.
uniform float wind_phase = 0.0;
// 1 = the flatter LOW-tier look (one harmonic, no flutter, shallow bend).
uniform float wind_flat : hint_range(0.0, 1.0) = 0.0;
// How far the tip arcs down as it bends downwind (0 = pure shear).
uniform float bend : hint_range(0.0, 1.0) = 1.0;
uniform float translucency : hint_range(0.0, 1.0) = 0.45;
uniform float roughness : hint_range(0.0, 1.0) = 1.0;
uniform float specular : hint_range(0.0, 1.0) = 0.1;
// Optional camera-distance fade for bright flower heads (0/0 disables it).
uniform float far_fade_start = 0.0;
uniform float far_fade_end = 0.0;
uniform vec4 far_fade_tint : source_color = vec4(0.62, 0.60, 0.34, 1.0);

varying float v_tip;
varying float v_far_fade;

void vertex() {
	mat3 m = mat3(MODEL_MATRIX);
	float sx = max(length(m[0]), 0.0001);
	float sy = max(length(m[1]), 0.0001);
	float sz = max(length(m[2]), 0.0001);
	vec3 ax = m[0] / sx;
	vec3 ay = m[1] / sy;
	vec3 az = m[2] / sz;
	vec3 origin = MODEL_MATRIX[3].xyz;
	// Distance fade (camera-space instance origin: the camera sits at the
	// view-space zero). 0 when disabled.
	float far_fade = 0.0;
	if (far_fade_end > far_fade_start) {
		float cam_dist = length(MODELVIEW_MATRIX[3].xyz);
		far_fade = smoothstep(far_fade_start, far_fade_end, cam_dist);
	}
	v_far_fade = far_fade;
	VERTEX *= 1.0 - 0.94 * far_fade;
	// Sway weight: 0 at the root, 1 at the tip.
	float h = clamp((VERTEX.y - root_y) / max(wind_height, 0.001), 0.0, 1.3);
	v_tip = h;
	// The seat's tangent frame: model +Y is the radial up.
	vec3 up = ay;
	vec3 east = cross(vec3(0.0, 1.0, 0.0), up);
	if (dot(east, east) < 0.000001) {
		east = vec3(0.0, 0.0, 1.0);
	}
	east = normalize(east);
	vec3 north = cross(up, east);
	vec3 wdir = normalize(east * wind_dir.x + north * wind_dir.y);
	vec3 wperp = normalize(cross(up, wdir));
	vec3 gdir = normalize(east * wind_gust_dir.x + north * wind_gust_dir.y);
	// Gust bands: the SAME travelling wave as foliage_wind.gdshader
	// (TIME * 0.37 + gpos * 0.075 and TIME * 0.23 - gpos * 0.062), so the
	// grass tips and the tree crowns sit under one passing gust front.
	float gpos = dot(origin, gdir);
	float gust_a = sin(TIME * 0.37 + gpos * 0.075 + wind_phase * 0.5);
	float gust_b = sin(TIME * 0.23 - gpos * 0.062 + 1.7 + wind_phase);
	float gust_w;
	float sway;
	float flut;
	if (wind_flat > 0.5) {
		// Flatter tier: one slow harmonic and a steadier gust.
		gust_w = 0.88 + 0.16 * gust_a * gust;
		sway = 0.90 * sin(TIME * wind_speed + dot(origin, wdir) * 0.16 + wind_phase);
		flut = 0.0;
	} else {
		gust_w = 1.0 - gust * 0.5 + gust * 0.5 * (0.72 * gust_a + 0.28 * gust_b);
		float t = TIME * wind_speed;
		float phase = dot(origin, wdir) * 0.16 + wind_phase;
		sway = 0.60 * sin(t + phase) + 0.27 * sin(t * 1.9 + phase * 1.7 + 1.3) + 0.13 * sin(t * 3.3 + phase * 2.3 + 0.6);
		flut = 0.26 * sin(t * 2.7 + phase * 3.1 + VERTEX.x * 6.0 + VERTEX.z * 5.0);
	}
	// Bend weight: fixed root, the tip arcs; long stalks bend more than short.
	float k = h * h * (0.55 + 0.45 * min(h, 1.0));
	float push = wind_strength * k * sway * gust_w;
	// World-metre offset carried into model space along the instance's axes.
	vec3 woff = wdir * push + wperp * (wind_strength * flut * k * gust_w);
	woff -= up * (abs(push) * h * bend * (0.30 - 0.14 * wind_flat));
	vec3 loff = vec3(dot(woff, ax) / sx, dot(woff, ay) / sy, dot(woff, az) / sz);
	VERTEX += loff;
}

void fragment() {
	// Same albedo law as the base carpet: authored vertex paint times the
	// per-instance tint, lifted a little toward the tip.
	vec3 col = tint.rgb * COLOR.rgb;
	float tip = clamp(v_tip, 0.0, 1.0);
	col *= mix(1.0, 1.18, tip * translucency * 2.0);
	// Far blossoms melt into the meadow tone instead of sparkling as dots.
	vec3 meadow = far_fade_tint.rgb * (0.78 + 0.35 * COLOR.g);
	col = mix(col, meadow, clamp(v_far_fade, 0.0, 1.0));
	ALBEDO = col;
	float gloss = tip * (1.0 - 0.65 * wind_flat);
	ROUGHNESS = mix(roughness, roughness * 0.84, gloss);
	SPECULAR = mix(specular, specular * 1.6, gloss);
	BACKLIGHT = col * translucency * 0.45;
}
