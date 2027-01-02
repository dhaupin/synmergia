// REED RIPPLE -- T146: the ripple ring a wading reed puts on the water surface
// it stands in. One flat quad per wading reed (built into the grass chunk's
// GrassRipples child), seated a few centimetres above the water table on the
// tangent plane; two rings drift outward from the reed base and fade, each
// with its own phase (from the instance origin), so a stand of reeds moves
// the water instead of standing in a still sheet.
//
// WebGL2 / Compatibility safe: zero texture units, no screen or depth reads.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded, shadows_disabled, fog_disabled;

uniform vec3 u_ring_color : source_color = vec3(0.84, 0.90, 0.92);
uniform float u_ring_alpha : hint_range(0.0, 1.0) = 0.55;
uniform float u_ring_speed : hint_range(0.05, 2.0) = 0.55;

varying vec2 v_p;
varying float v_phase;

void vertex() {
	v_p = VERTEX.xz * 2.0;
	vec3 o = MODEL_MATRIX[3].xyz;
	v_phase = fract(sin(dot(o.xz, vec2(12.9898, 78.233))) * 43758.5453);
}

void fragment() {
	float r = length(v_p);
	float t = fract(TIME * u_ring_speed + v_phase);
	float t2 = fract(t + 0.5);
	float r1 = t * 0.94;
	float r2 = t2 * 0.94;
	float ring1 = (1.0 - smoothstep(0.0, 0.060, abs(r - r1))) * (1.0 - t);
	float ring2 = (1.0 - smoothstep(0.0, 0.048, abs(r - r2))) * (1.0 - t2);
	float edge = 1.0 - smoothstep(0.86, 1.0, r);
	float a = clamp((ring1 + ring2 * 0.6) * edge * u_ring_alpha, 0.0, 1.0);
	ALBEDO = u_ring_color;
	ALPHA = a;
}
