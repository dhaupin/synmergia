// FOLIAGE WIND -- one vertex sway law for every foliage batch: the grass
// carpet, the tuft field and the tree canopies (near crowns and far lobes).
//
// Model +Y is the ground normal at the seat (the prop layer's _tangent_basis
// maps model +Y to the radial up), so the blades keep the ground's own light
// law and the wind blows along the seat's tangent plane, never a fixed world
// axis (the spawn sits on the planet's +X axis, where a world-horizontal
// wind would be radial).
//
// The sway is WORLD METRES carried into model space (the instance scale is
// divided out), so a 2 m crown sways the same 6 cm a 0.5 m blade sways 6 cm.
// One TIME-driven shader, no per-instance CPU pass; WebGL2/Compatibility safe
// (no textures, no screen or depth reads, no custom instance data).
shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

// The material paint (white for the batches that carry their tint in COLOR).
uniform vec4 tint : source_color = vec4(1.0, 1.0, 1.0, 1.0);
// Sway strength in WORLD METRES at the tip (0 disables the wind).
uniform float wind_strength : hint_range(0.0, 1.0) = 0.10;
// Local-space sway band: root_y = local y of the base, wind_height = local
// height (root_y .. root_y + wind_height maps to 0..1).
uniform float root_y = 0.0;
uniform float wind_height : hint_range(0.01, 8.0) = 0.55;
uniform float wind_speed : hint_range(0.0, 8.0) = 1.6;
// World horizontal wind direction expressed in the seat's tangent frame
// (x = east, y = north).
uniform vec2 wind_dir = vec2(1.0, 0.25);
// Gust depth: 0 = a steady travelling wave, 1 = full gust bands.
uniform float gust : hint_range(0.0, 1.0) = 0.55;
// Round 12: the slow gust-swell travel direction in the seat's tangent frame
// (x = east, y = north), independent of the blade wind_dir, so rolling gust
// patches sweep across a field at their own bearing instead of along the lean.
uniform vec2 wind_gust_dir = vec2(0.35, -0.85);
// Round 12: per-batch phase offset (radians-ish), so neighbouring batches of
// one kind (pan scrub, lichen, marisco, wildflower) never tick in step.
uniform float wind_phase = 0.0;
// Tip backlight lift and the transmission colour scale.
uniform float translucency : hint_range(0.0, 1.0) = 0.35;
uniform float roughness : hint_range(0.0, 1.0) = 1.0;
uniform float specular : hint_range(0.0, 1.0) = 0.1;
// Mid-field fade for bright flower heads: at far_fade_start (metres from the
// camera) a bloom starts to melt into the meadow, and at far_fade_end it is
// shrunk to a sliver and tinted meadow green, so distant flower patches stop
// reading as scattered confetti dots. far_fade_end <= far_fade_start disables
// the fade (the default for every other foliage batch).
uniform float far_fade_start = 0.0;
uniform float far_fade_end = 0.0;
uniform vec4 far_fade_tint : source_color = vec4(0.30, 0.40, 0.22, 1.0);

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
	// view-space zero). 0 when disabled, so every non-flower batch is unchanged.
	float far_fade = 0.0;
	if (far_fade_end > far_fade_start) {
		float cam_dist = length(MODELVIEW_MATRIX[3].xyz);
		far_fade = smoothstep(far_fade_start, far_fade_end, cam_dist);
	}
	v_far_fade = far_fade;
	// Collapse the whole plant toward its local origin as it leaves the read
	// band; a bloom shrinks below a pixel and its coverage falls with it.
	VERTEX *= 1.0 - 0.94 * far_fade;
	// Sway weight: 0 at the root, 1 at the tip, squared so the root never
	// moves and the middle bends less than the tip.
	float h = clamp((VERTEX.y - root_y) / max(wind_height, 0.001), 0.0, 1.2);
	v_tip = h;
	// The seat's own tangent frame: model +Y is the radial up.
	vec3 up = ay;
	vec3 east = cross(vec3(0.0, 1.0, 0.0), up);
	if (dot(east, east) < 0.000001) {
		east = vec3(0.0, 0.0, 1.0);
	}
	east = normalize(east);
	vec3 north = cross(up, east);
	vec3 wdir = normalize(east * wind_dir.x + north * wind_dir.y);
	float t = TIME * wind_speed;
	// Round 12: the slow gust swells travel along their own gust bearing (the
	// world position projected on the gust direction) and every batch carries
	// its own phase offset, so the field breathes in rolling patches instead
	// of ticking in step.
	vec3 gdir = normalize(east * wind_gust_dir.x + north * wind_gust_dir.y);
	float gpos = dot(origin, gdir);
	float phase = origin.x * 0.21 + origin.z * 0.17 + wind_phase;
	float gust_a = sin(t * 0.37 + gpos * 0.075 + wind_phase * 0.5);
	float gust_b = sin(t * 0.23 - gpos * 0.062 + 1.7 + wind_phase);
	float gust_w = 1.0 - gust * 0.5 + gust * 0.5 * (0.72 * gust_a + 0.28 * gust_b);
	// Three harmonics: a steady lean, a quick second sway and a light ripple.
	float sway = 0.62 * sin(t + phase) + 0.26 * sin(t * 1.9 + phase * 1.7 + 1.3) + 0.12 * sin(t * 3.3 + phase * 2.3 + 0.6);
	float amount = wind_strength * h * h * sway * gust_w;
	// Cross-wind flutter keyed on the blade's own local position so a clump
	// shimmers blade by blade, never as one rigid card, and grows to the tip.
	float flutter = 0.30 * sin(t * 2.7 + phase * 3.1 + VERTEX.x * 6.0 + VERTEX.z * 5.0) * h * wind_strength;
	float shimmer = 0.10 * sin(t * 4.1 + VERTEX.y * 9.0 + phase * 4.3) * h * h * wind_strength;
	vec3 woff = wdir * amount + up * abs(amount) * 0.12;
	// World-metre offset carried into model space along the instance's own
	// axes (world = R * S * local, so local = R^T * world / S per axis).
	vec3 loff = vec3(dot(woff, ax) / sx, dot(woff, ay) / sy, dot(woff, az) / sz);
	VERTEX += loff + vec3(flutter, abs(shimmer) * 0.6, flutter * 0.4 + shimmer) / sx;
}

void fragment() {
	// Same albedo law as vertex_color_use_as_albedo: the mesh's base-to-tip
	// gradient (and the MultiMesh per-instance tint) times the paint colour.
	vec3 col = tint.rgb * COLOR.rgb;
	float tip = clamp(v_tip, 0.0, 1.0);
	col *= mix(1.0, 1.18, tip * translucency * 2.0);
	// Far flowers melt into a soft meadow tone instead of staying bright dots.
	vec3 meadow = far_fade_tint.rgb * (0.78 + 0.35 * COLOR.g);
	col = mix(col, meadow, clamp(v_far_fade, 0.0, 1.0));
	ALBEDO = col;
	// Leaves and blades catch a little more gloss at the tip than at the
	// root (the same root-to-tip law as the colour), so a sunlit clump reads
	// as living foliage instead of matte paper.
	ROUGHNESS = mix(roughness, roughness * 0.84, tip);
	SPECULAR = mix(specular, specular * 1.6, tip);
	// Leaves and blades pass a little warm light at the tips when back-lit.
	BACKLIGHT = col * translucency * 0.45;
}
