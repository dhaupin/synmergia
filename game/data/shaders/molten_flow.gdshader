// molten_flow.gdshader -- the Underglow Lake's melt (T073-SYN-CPQYS, top-10
// win 10). A spatial shader for the underworld's molten disc: dark cooled
// basalt crust plates split by glowing orange cracks that drift slowly with
// TIME, fine hot veins crawling across the plates, and a brighter rim/edge
// glow where the melt meets the basalt bank (disc rim, object-space radius)
// plus grazing-angle heat shimmer. No external textures; cheap value noise
// only, so it runs on GLES3 / WebGL2.
//
// Params:
//   u_radius        - the disc radius in object metres (rim = outer edge)
//   u_tide          - glow-tide energy 0..1 (driven per frame by the globe)
//   u_flow_speed    - drift speed of the crust field
//   u_crust_scale   - plate size (per metre)
//   u_crack_scale   - vein size (per metre)
//   u_crust_color   - cooled basalt crust
//   u_hot_color     - crack orange
//   u_core_color    - hottest core (yellow-orange)
//   u_rim_color     - contact-line rim glow at the bank
//   u_emission_gain - overall emission gain
//   u_rim_width     - fraction of the radius that brightens at the rim
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform float u_radius = 9.0;
uniform float u_tide : hint_range(0.0, 1.0) = 0.5;
uniform float u_flow_speed = 0.045;
uniform float u_crust_scale = 0.42;
uniform float u_crack_scale = 1.35;
uniform vec3 u_crust_color : source_color = vec3(0.045, 0.030, 0.026);
uniform vec3 u_hot_color : source_color = vec3(1.0, 0.30, 0.03);
uniform vec3 u_core_color : source_color = vec3(1.0, 0.74, 0.24);
uniform vec3 u_rim_color : source_color = vec3(1.0, 0.58, 0.16);
uniform float u_emission_gain : hint_range(0.0, 8.0) = 2.6;
uniform float u_rim_width : hint_range(0.02, 0.6) = 0.22;

varying vec3 v_obj;

float _h2(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453123);
}

float _n2(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = _h2(i);
	float b = _h2(i + vec2(1.0, 0.0));
	float c = _h2(i + vec2(0.0, 1.0));
	float d = _h2(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float _fbm2(vec2 p) {
	return _n2(p) * 0.56 + _n2(p * 2.03 + vec2(3.7, 1.9)) * 0.29
			+ _n2(p * 4.11 + vec2(8.3, 5.1)) * 0.15;
}

void vertex() {
	v_obj = VERTEX;
}

void fragment() {
	vec2 p = v_obj.xz;
	float r = clamp(length(p) / max(u_radius, 0.001), 0.0, 1.5);
	vec2 flow = vec2(TIME * u_flow_speed, TIME * u_flow_speed * 0.62);

	// Drifting crust plates: a warped fbm field, plates where seam is far
	// from 0.5 and glowing cracks where the field crosses its seam line.
	float warp = _fbm2(p * u_crust_scale * 0.7 + flow * 1.3);
	float plate_n = _fbm2(p * u_crust_scale + vec2(flow.y, -flow.x) * 0.8 + warp * 0.9);
	float seam = abs(plate_n - 0.5);
	float crack = 1.0 - smoothstep(0.0, 0.085, seam);

	// Fine hot veins crawling across the plates (a second, counter-drifting layer).
	float vein_n = _fbm2(p * u_crack_scale - flow * 2.2 + vec2(3.1, 7.4));
	float vein = smoothstep(0.58, 0.78, vein_n) * (0.45 + 0.55 * _n2(p * 2.7 + flow * 3.0));

	float heat = clamp(crack * 0.9 + vein * 0.72, 0.0, 1.0);
	float tide = 0.72 + 0.42 * u_tide;

	// Contact rim: the melt climbs brighter where it meets the basalt bank.
	float rim = smoothstep(1.0 - u_rim_width, 1.0, r);
	float churn = 0.75 + 0.25 * sin(TIME * 0.9 + atan(p.y, p.x) * 6.0);
	heat = clamp(heat + rim * 0.85 * churn, 0.0, 1.0);

	vec3 lava = mix(u_hot_color, u_core_color, smoothstep(0.35, 1.0, heat));
	lava = mix(lava, u_rim_color, rim * 0.65);

	// Cooled crust: dark basalt plates with ashy mottling.
	float mott = _n2(p * 1.1 + flow * 0.4);
	vec3 crust = u_crust_color * (0.65 + 0.7 * mott);
	float plate_mask = smoothstep(0.35, 0.75, plate_n);
	vec3 alb = crust * mix(0.6, 1.0, plate_mask);

	ALBEDO = alb + lava * heat * 0.10;
	ROUGHNESS = mix(0.28, 0.92, plate_mask * (1.0 - heat));
	METALLIC = 0.0;

	// Grazing-angle shimmer: hot glow reads at slanted views of the pool.
	float fres = pow(1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0), 2.5);
	EMISSION = lava * heat * u_emission_gain * tide + u_hot_color * fres * 0.35 * tide;
}
