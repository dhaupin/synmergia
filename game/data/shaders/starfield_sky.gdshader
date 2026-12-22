// starfield_sky.gdshader -- the moon's airless firmament (T077-SYN-R7BHC,
// top-10 win 10). A sky shader (shader_type sky) for the moon's Environment:
// near-black space with two layers of hard pin-sharp stars, a faint galactic
// dust band and a small hard solar disc along the sun light. No gradient, no
// horizon haze, no clouds: the pale stone has no air to scatter light.
//
// Params:
//   u_sky_color      - the vacuum black (linear, almost zero)
//   u_star_cool/warm - the two star tints
//   u_band_color     - the unresolved-star band tint
//   u_star_density   - cell threshold (higher = sparser stars)
//   u_star_bright    - star gain
//   u_band_strength  - galactic band gain
//   u_sun_disc       - solar disc + glare gain (0 hides it)
shader_type sky;

uniform vec4 u_sky_color : source_color = vec4(0.004, 0.005, 0.009, 1.0);
uniform vec4 u_star_cool : source_color = vec4(0.78, 0.87, 1.0, 1.0);
uniform vec4 u_star_warm : source_color = vec4(1.0, 0.88, 0.72, 1.0);
uniform vec4 u_band_color : source_color = vec4(0.30, 0.36, 0.52, 1.0);
uniform float u_star_density : hint_range(0.90, 0.999) = 0.9860;
uniform float u_star_bright : hint_range(0.0, 4.0) = 1.45;
uniform float u_band_strength : hint_range(0.0, 0.5) = 0.12;
uniform float u_sun_disc : hint_range(0.0, 4.0) = 1.0;

float _hash31(vec3 p) {
	return fract(sin(dot(p, vec3(12.9898, 78.233, 37.719))) * 43758.5453);
}

float _vnoise3(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = _hash31(i);
	float b = _hash31(i + vec3(1.0, 0.0, 0.0));
	float c = _hash31(i + vec3(0.0, 1.0, 0.0));
	float d = _hash31(i + vec3(1.0, 1.0, 0.0));
	float e = _hash31(i + vec3(0.0, 0.0, 1.0));
	float g = _hash31(i + vec3(1.0, 0.0, 1.0));
	float h = _hash31(i + vec3(0.0, 1.0, 1.0));
	float k = _hash31(i + vec3(1.0, 1.0, 1.0));
	return mix(mix(mix(a, b, f.x), mix(c, d, f.x), f.y),
			mix(mix(e, g, f.x), mix(h, k, f.x), f.y), f.z);
}

float _band_fbm(vec3 p) {
	return _vnoise3(p) * 0.58 + _vnoise3(p * 2.07 + vec3(3.1, 1.7, 5.3)) * 0.28
			+ _vnoise3(p * 4.13 + vec3(7.9, 2.3, 1.1)) * 0.14;
}

// One star layer on the unit direction: a jittered 3D cell grid, one pin per
// cell, a tight smoothstep core so the point reads sharp and still airless.
float _star_layer(vec3 d, float scale, float density, float seed_off, out float tint_mix) {
	vec3 sp = d * scale + vec3(seed_off);
	vec3 cell = floor(sp);
	float rnd = _hash31(cell);
	float rnd2 = _hash31(cell + vec3(17.3, 41.1, 9.7));
	vec3 fp = fract(sp) - 0.5;
	float core = 1.0 - smoothstep(0.0, 0.26, length(fp));
	tint_mix = smoothstep(0.72, 1.0, rnd2);
	return core * step(density, rnd) * (0.35 + 0.65 * rnd2);
}

void sky() {
	vec3 d = normalize(EYEDIR);
	vec3 col = u_sky_color.rgb;
	float tm_a = 0.0;
	float tm_b = 0.0;
	float a = _star_layer(d, 170.0, u_star_density, 0.0, tm_a);
	float b = _star_layer(d, 290.0, u_star_density + 0.004, 31.0, tm_b);
	col += mix(u_star_cool.rgb, u_star_warm.rgb, tm_a) * a * u_star_bright;
	col += mix(u_star_cool.rgb, u_star_warm.rgb, tm_b) * b * u_star_bright * 0.65;
	// The galactic band: unresolved stars in a soft diagonal dust lane.
	float band = exp(-abs(dot(d, normalize(vec3(0.42, 0.28, 0.86)))) * 6.0);
	float dust = _band_fbm(d * 3.4 + vec3(1.7, 2.3, 5.1));
	col += u_band_color.rgb * band * (0.35 + 0.65 * dust) * u_band_strength;
	// The sun: a hard glaring disc in the vacuum, along the scene's key light.
	vec3 lraw = LIGHT0_DIRECTION;
	float llen = length(lraw);
	if (llen > 0.001 && u_sun_disc > 0.0) {
		float sd = clamp(dot(d, lraw / llen), 0.0, 1.0);
		float disc = smoothstep(0.9990, 0.9997, sd);
		float halo = pow(sd, 260.0) * 0.30 + pow(sd, 24.0) * 0.045;
		col += vec3(1.0, 0.98, 0.94) * (disc * 5.0 + halo) * u_sun_disc;
	}
	COLOR = col;
}
