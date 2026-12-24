// basalt_bank.gdshader -- dark cooled basalt for the Deep Root (T077-SYN-R7BHC,
// top-10 win 10): the Underglow Lake's bank ring and basin, and the wilds'
// crags and stalagmites. Triplanar world-space grain gives the stone a damp
// grey-blue mottled read with a mild gloss; near the lake (`u_lake_pos` +
// `u_heat_radius`) a pale ash band marks the old lava line and the inner faces
// pick up the melt's warm bounce. Optional glowing veins (`u_vein_gain`) let
// the vein crags keep their emissive seams. No textures; cheap for WebGL2.
//
// Params:
//   u_base_color   - the dark basalt albedo
//   u_ash_color    - pale cooled ash line at the lava contact
//   u_glow_color   - warm bounce/ember colour from the melt
//   u_vein_color   - emissive vein tint (u_vein_gain 0 disables)
//   u_lake_pos     - world-space position of the melt's centre at its surface
//   u_heat_radius  - world metres from the lake axis where the heat reads
//   u_heat_gain    - strength of the warm bounce on the inner bank
//   u_ash_band     - height (m) above the melt where the ash band fades
//   u_grain_scale  - triplanar grain size (per metre)
//   u_gloss        - how glossy the damp basalt reads (0..1)
//   u_tide         - glow-tide energy 0..1 (driven per frame)
//   u_vein_gain    - emissive vein strength
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform vec3 u_base_color : source_color = vec3(0.055, 0.062, 0.084);
uniform vec3 u_ash_color : source_color = vec3(0.50, 0.48, 0.47);
uniform vec3 u_glow_color : source_color = vec3(1.0, 0.36, 0.08);
uniform vec3 u_vein_color : source_color = vec3(0.35, 0.80, 0.55);
uniform vec3 u_lake_pos = vec3(0.0, 0.0, 0.0);
uniform float u_heat_radius = 12.0;
uniform float u_heat_gain : hint_range(0.0, 2.0) = 0.55;
uniform float u_ash_band : hint_range(0.0, 3.0) = 0.55;
uniform float u_grain_scale : hint_range(0.05, 4.0) = 0.65;
uniform float u_gloss : hint_range(0.0, 1.0) = 0.55;
uniform float u_tide : hint_range(0.0, 1.0) = 0.5;
uniform float u_vein_gain : hint_range(0.0, 4.0) = 0.0;

varying vec3 v_world;

float _h3(vec3 p) {
	return fract(sin(dot(p, vec3(127.1, 311.7, 74.7))) * 43758.5453);
}

float _n3(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = _h3(i);
	float b = _h3(i + vec3(1.0, 0.0, 0.0));
	float c = _h3(i + vec3(0.0, 1.0, 0.0));
	float d = _h3(i + vec3(1.0, 1.0, 0.0));
	float e = _h3(i + vec3(0.0, 0.0, 1.0));
	float g = _h3(i + vec3(1.0, 0.0, 1.0));
	float h = _h3(i + vec3(0.0, 1.0, 1.0));
	float k = _h3(i + vec3(1.0, 1.0, 1.0));
	return mix(mix(mix(a, b, f.x), mix(c, d, f.x), f.y),
			mix(mix(e, g, f.x), mix(h, k, f.x), f.y), f.z);
}

void vertex() {
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 wp = v_world;
	float grain = _n3(wp * u_grain_scale) * 0.62
			+ _n3(wp * u_grain_scale * 2.71 + vec3(4.1, 9.3, 2.7)) * 0.38;

	float d = length(wp.xz - u_lake_pos.xz);
	float dy = wp.y - u_lake_pos.y;
	float near_lake = 1.0 - smoothstep(u_heat_radius - 2.5, u_heat_radius + 1.5, d);

	// Ash line: pale cooled rim where the basalt meets the melt.
	float ash = near_lake * smoothstep(-0.10, 0.18, dy)
			* (1.0 - smoothstep(u_ash_band * 0.55, max(u_ash_band, 0.01), dy));

	vec3 alb = u_base_color * (0.72 + 0.56 * grain);
	alb = mix(alb, u_ash_color * (0.75 + 0.40 * grain), ash * 0.75);
	ALBEDO = alb;
	ROUGHNESS = mix(0.88, 0.34, u_gloss * (0.45 + 0.55 * grain));
	METALLIC = 0.0;

	// Warm bounce from the melt on the bank's inner faces + a few embers.
	float heat = near_lake * (1.0 - smoothstep(-0.1, 2.2, dy)) * u_heat_gain * (0.6 + 0.4 * u_tide);
	float ember = smoothstep(0.74, 0.92, grain) * near_lake * 0.4;
	// Optional vein seams (the wilds' vein crags).
	float vn = _n3(wp * 1.35 + vec3(2.3, 7.1, 4.4));
	float vein = smoothstep(0.74, 0.90, vn) * (0.65 + 0.35 * sin(TIME * 0.5 + wp.y * 0.7));
	EMISSION = u_glow_color * (heat * (0.35 + 0.4 * grain) + ember * u_tide)
			+ u_vein_color * vein * u_vein_gain;
}
