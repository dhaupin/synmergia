// WATERFALL RIBBON -- T149: the falling-water sheet down a cliff face.
//
// One quad strip down the steepest fall line found by
// TerrainGen.cliff_fall_site (globe_clipmap builds the mesh:
// data/shaders/waterfall.gdshader on a MeshInstance3D under the clipmap
// root, in the same planet-relative space as the standing-water sheet).
// Vertex contract: UV.x = 0..1 across the ribbon, UV.y = 0 at the crest ..
// 1 at the foot; NORMAL = the radial up at the station.
//
// Unshaded (the fall is lit foam, not a shaded sheet): a white-blue body
// with drifting bright streaks falling down (TIME), a soft edge fade and a
// spray lift at the foot. WebGL2 / Compatibility safe: zero samplers, no
// screen or depth reads, no loops, no custom instance data.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded, shadows_disabled;

uniform vec3 u_water_tint : source_color = vec3(0.66, 0.82, 0.88);
uniform vec3 u_foam_color : source_color = vec3(0.97, 0.99, 1.0);
uniform float u_fall_speed : hint_range(0.1, 6.0) = 1.9;
uniform float u_streak : hint_range(0.0, 1.0) = 0.82;
uniform float u_alpha : hint_range(0.2, 1.0) = 0.88;
uniform float u_spray : hint_range(0.0, 1.0) = 0.7;

varying vec2 v_uv;

float wf_hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float wf_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = wf_hash(i);
	float b = wf_hash(i + vec2(1.0, 0.0));
	float c = wf_hash(i + vec2(0.0, 1.0));
	float d = wf_hash(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

void vertex() {
	v_uv = UV;
}

void fragment() {
	float t = TIME * u_fall_speed;
	vec2 uv = v_uv;
	// Fall streaks: long cells down the ribbon (y) and narrow across it (x),
	// scrolling down with TIME, broken by a slower second layer.
	float s1 = wf_noise(vec2(uv.x * 9.0 + 3.1, uv.y * 3.2 - t * 1.15));
	float s2 = wf_noise(vec2(uv.x * 21.0 + 7.7, uv.y * 6.5 - t * 1.85));
	float s3 = wf_noise(vec2(uv.x * 3.5 + 1.3, uv.y * 1.4 - t * 0.55));
	float streak = s1 * 0.50 + s2 * 0.30 + s3 * 0.20;
	float body = smoothstep(0.30, 0.72, streak);
	// Soft edges: the ribbon thins at both sides and at the crest.
	float edge = smoothstep(0.0, 0.24, uv.x) * smoothstep(1.0, 0.76, uv.x);
	float crest = smoothstep(0.0, 0.07, uv.y);
	// Spray at the foot: broader, brighter, broken by a slow roll.
	float foot = smoothstep(0.80, 1.0, uv.y);
	float spray = foot * smoothstep(0.35, 0.75, wf_noise(vec2(uv.x * 14.0 + t * 0.4, uv.y * 9.0 - t * 1.4)));
	vec3 col = mix(u_water_tint, u_foam_color, clamp(body * 0.75 + spray * 0.6 + 0.15, 0.0, 1.0));
	float alpha = edge * crest * (0.58 + 0.34 * body) * u_alpha;
	alpha = clamp(alpha + spray * u_spray * 0.35 * edge, 0.0, 0.96);
	ALBEDO = col;
	ALPHA = alpha;
}
