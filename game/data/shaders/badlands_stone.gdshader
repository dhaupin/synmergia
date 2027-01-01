// BADLANDS STONE -- procedural sandstone for the Emberreach Arch.
//
// One material for every arch stone part (columns, spans, hoodoos, fallen
// slabs, rubble) replaces the old per-box colour bands. Colour and roughness
// vary continuously in the landmark's local space (the root-local position,
// after DressMerge folds the parts), so stacked strata share one weathered
// rock surface with soft, warped bands and no hard box-to-box colour edges.
// The low band darkens to wet/soil-stained stone, the top faces sun-bleach.
// No samplers: procedural hash/fbm only, WebGL2 safe.
shader_type spatial;
render_mode cull_disabled, specular_schlick_ggx;

uniform vec3 u_base_color : source_color = vec3(0.50, 0.25, 0.16);
uniform vec3 u_sand_color : source_color = vec3(0.69, 0.43, 0.25);
uniform vec3 u_dark_color : source_color = vec3(0.27, 0.13, 0.09);
uniform vec3 u_pale_color : source_color = vec3(0.86, 0.68, 0.42);
uniform float u_grain : hint_range(0.0, 1.0) = 0.82;
uniform float u_weather : hint_range(0.0, 1.0) = 0.72;
uniform float u_relief : hint_range(0.0, 2.0) = 1.0;

varying vec3 v_pos;
varying vec3 v_nrm;
varying mat3 v_mv;

float _s_hash(vec3 p) {
	return fract(sin(dot(p, vec3(127.1, 311.7, 74.7))) * 43758.5453);
}

float _s_noise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = _s_hash(i);
	float b = _s_hash(i + vec3(1.0, 0.0, 0.0));
	float c = _s_hash(i + vec3(0.0, 1.0, 0.0));
	float d = _s_hash(i + vec3(1.0, 1.0, 0.0));
	float e = _s_hash(i + vec3(0.0, 0.0, 1.0));
	float g = _s_hash(i + vec3(1.0, 0.0, 1.0));
	float h = _s_hash(i + vec3(0.0, 1.0, 1.0));
	float k = _s_hash(i + vec3(1.0, 1.0, 1.0));
	float x0 = mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
	float x1 = mix(mix(e, g, f.x), mix(h, k, f.x), f.y);
	return mix(x0, x1, f.z);
}

float _s_fbm(vec3 p) {
	return 0.56 * _s_noise(p) + 0.29 * _s_noise(p * 2.07 + vec3(3.1, 1.7, 4.3))
		+ 0.15 * _s_noise(p * 4.21 + vec3(7.7, 2.9, 1.1));
}

// Bump height for the stone surface: broad weathering lumps, warped strata
// ledges, grain pitting and a few fracture grooves. Sampled once per pixel and
// differentiated with screen derivatives below.
float _s_relief(vec3 p) {
	float y = p.y;
	float warp = _s_fbm(vec3(p.x * 0.23, p.z * 0.23, 0.0)) * 1.6;
	float ledges = sin(y * 4.2 + warp) + 0.45 * sin(y * 9.0 + warp * 1.6);
	float broad = _s_fbm(vec3(p.xz * 0.85, y * 0.72));
	float mid = _s_fbm(vec3(p.xz * 2.7, y * 2.2) + vec3(1.7, 0.0, 3.1));
	// ROUND 34: tighten the grain band so the bump reads as fine stone
	// texture at eye height instead of coarse lumps; medium weathering and
	// sharp strata ledges carry the large relief.
	float grain = _s_noise(p * 19.0) * 0.65 + _s_noise(p * 41.0 + vec3(5.3, 1.7, 2.9)) * 0.35;
	float cracks = smoothstep(0.70, 0.94, _s_noise(vec3(p.x * 2.1 + 4.0, y * 3.1, p.z * 2.1 - 2.0)));
	return broad * 0.48 + mid * 0.14 + ledges * 0.14 + grain * 0.075 - cracks * 0.09;
}

void vertex() {
	v_pos = VERTEX;
	v_nrm = NORMAL;
	v_mv = mat3(MODELVIEW_MATRIX);
}

void fragment() {
	float y = v_pos.y;
	// Large weathering blocks + warped, soft strata (no sharp band edges).
	float n_low = _s_fbm(vec3(v_pos.xz * 0.20, y * 0.16));
	float n_mid = _s_fbm(vec3(v_pos.x * 0.78, y * 0.52, v_pos.z * 0.78));
	float n_fine = _s_noise(v_pos * 7.5);
	float warp = _s_fbm(vec3(v_pos.x * 0.23, v_pos.z * 0.23, 0.0)) * 3.0
		+ _s_fbm(vec3(v_pos.x * 0.085 + 4.0, v_pos.z * 0.085 - 2.0, 1.7)) * 2.0;
	float strata = sin(y * 0.92 + warp) * 0.5 + 0.5;
	strata = smoothstep(0.10, 0.90, strata * 0.58 + n_low * 0.42);
	vec3 col = mix(u_base_color, u_sand_color, strata);
	col = mix(col, u_dark_color, smoothstep(0.42, 0.84, n_mid) * 0.52 * u_weather);
	// Pale sun-bleached caps and upper faces, stronger above the splash zone.
	float up_face = smoothstep(0.12, 0.86, v_nrm.y);
	col = mix(col, u_pale_color, smoothstep(0.50, 0.90, n_mid * 0.58 + strata * 0.42)
		* (0.34 + 0.30 * up_face) * smoothstep(1.2, 7.0, y));
	// Weathered foot: dark soil-stained / damp stone low on the column.
	float base_w = (1.0 - smoothstep(0.20, 2.3, y)) * u_weather;
	col = mix(col, u_dark_color * 0.72, base_w * 0.46);
	// Fine grain, pitting and lichen-like dark mottling.
	float pits = smoothstep(0.64, 0.88, _s_noise(v_pos * 19.0 + vec3(1.7, 3.1, 0.4)));
	col *= 1.0 - pits * 0.15 * u_grain;
	col *= mix(0.90, 1.10, n_fine * u_grain + (1.0 - u_grain) * 0.5);
	col *= 0.90 + 0.20 * n_low;
	// Cavity shade the fracture grooves and pitting slightly.
	float crack_n = smoothstep(0.70, 0.94, _s_noise(vec3(v_pos.x * 2.1 + 4.0, y * 3.1, v_pos.z * 2.1 - 2.0)));
	col *= 1.0 - crack_n * 0.16 * u_grain;
	ALBEDO = col;
	ROUGHNESS = clamp(mix(0.95, 0.76, n_fine * u_grain) - base_w * 0.20, 0.50, 0.98);
	SPECULAR = 0.30 + 0.10 * n_mid;
	// Surface relief: screen-space bump from the stone height field, so warped
	// strata, pitting and cracks catch light at eye height instead of reading
	// as a painted flat surface.
	vec3 base_n = normalize(v_nrm);
	float relief = _s_relief(v_pos);
	vec3 dpdx = dFdx(v_pos);
	vec3 dpdy = dFdy(v_pos);
	float dhdx = dFdx(relief);
	float dhdy = dFdy(relief);
	vec3 r1 = cross(dpdy, base_n);
	vec3 r2 = cross(base_n, dpdx);
	float det = dot(dpdx, r1);
	vec3 grad = sign(det) * (dhdx * r1 + dhdy * r2);
	vec3 bump_n = normalize(abs(det) * base_n - grad * (0.46 * u_relief));
	NORMAL = normalize(v_mv * bump_n);
}
