// THE SKY DOME (SkyLaw's rendered half): gradient + horizon haze + sun
// halo/disc/dusk wash + two drifting cloud layers (cumulus banks with a lit
// side and a silver lining, plus high cirrus wisps) + a colour-rich star field
// with a faint galactic dust band. Every colour and weight is driven by the
// uniforms `SkyLaw.apply(env, phase)` writes; the shader only paints them and
// reads TIME for drift and twinkle, never a clock of its own.
//
// Every colour uniform is vec4 + source_color so GDScript hands it a Color.
shader_type sky;

uniform vec4 u_top_color : source_color = vec4(0.16, 0.32, 0.62, 1.0);
uniform vec4 u_horizon_color : source_color = vec4(0.30, 0.48, 0.66, 1.0);
uniform vec4 u_ground_horizon_color : source_color = vec4(0.22, 0.36, 0.5, 1.0);
uniform vec4 u_ground_bottom_color : source_color = vec4(0.13, 0.22, 0.3, 1.0);
uniform vec4 u_sun_color : source_color = vec4(1.0, 0.94, 0.80, 1.0);
uniform vec4 u_cloud_color : source_color = vec4(0.96, 0.97, 1.0, 1.0);
uniform vec4 u_cloud_shade : source_color = vec4(0.62, 0.68, 0.78, 1.0);
// Daylight weight (0 night .. 1 noon) and night weight (1 deep night .. 0 day).
uniform float u_day = 1.0;
uniform float u_night = 0.0;
// Cloud coverage (0 = none, the LOW tier path; ~0.62 = HIGH).
uniform float u_clouds = 0.55;
uniform float u_cloud_speed = 0.006;
// Round 10 look weights: the amber dusk band, the horizon haze lift and the
// star-field richness. Defaults keep the old look for a bare material.
uniform float u_dusk = 0.0;
uniform float u_haze = 0.30;
uniform float u_star_richness = 1.0;

float _hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

// Value noise with smooth interpolation.
float _vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = _hash21(i);
	float b = _hash21(i + vec2(1.0, 0.0));
	float c = _hash21(i + vec2(0.0, 1.0));
	float d = _hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

// Normalised so the output spans 0..1 (mean ~0.5), which is what the cloud
// coverage threshold is written against.
float _fbm(vec2 p) {
	float v = 0.0;
	float amp = 0.5;
	float norm = 0.0;
	for (int i = 0; i < 4; i++) {
		v += amp * _vnoise(p);
		norm += amp;
		p = p * 2.03 + vec2(17.3, 9.1);
		amp *= 0.5;
	}
	return v / norm;
}

void sky() {
	vec3 d = normalize(EYEDIR);
	float h = d.y;
	// Vertical gradient: horizon -> zenith above, a dim lift below the line so
	// the far clipmap ring ends against air, not a hard edge.
	float t = pow(clamp(h, 0.0, 1.0), 0.55);
	vec3 col = mix(u_horizon_color.rgb, u_top_color.rgb, t);
	// HORIZON HAZE: a soft paler band just above and below the line, warmed by
	// the dusk weight, so a distant ridge meets air instead of a hard cut.
	float hz = exp(-abs(h) * 9.0);
	vec3 haze_col = mix(u_horizon_color.rgb, u_sun_color.rgb, 0.16 + 0.30 * u_dusk);
	col = mix(col, haze_col, hz * u_haze * (0.20 + 0.80 * u_day));
	float below = smoothstep(0.015, -0.08, h);
	vec3 gcol = mix(u_ground_horizon_color.rgb, u_ground_bottom_color.rgb, clamp(-h * 2.4, 0.0, 1.0));
	col = mix(col, gcol, below);

	// Sun: a tight disc inside a layered halo and a broad forward-scatter glow,
	// daylight only. LIGHT0_DIRECTION is the scene's sun (SkySun owns the one
	// DirectionalLight3D). A dusk wash warms the low sky on the sun's side even
	// when the disc itself has dipped below the line.
	vec3 sraw = LIGHT0_DIRECTION;
	float sl = length(sraw);
	vec3 sn = sl > 0.001 ? sraw / max(sl, 0.001) : vec3(0.0, 1.0, 0.0);
	float sun_dot = 0.0;
	if (sl > 0.001) {
		sun_dot = clamp(dot(d, sn), 0.0, 1.0);
		float halo = pow(sun_dot, 420.0) * 0.85 + pow(sun_dot, 48.0) * 0.22 + pow(sun_dot, 9.0) * 0.085;
		float disc = smoothstep(0.9986, 0.9996, sun_dot);
		float lift = smoothstep(-0.10, 0.12, h);
		col += u_sun_color.rgb * (disc * 1.8 + halo * (0.65 + 0.35 * u_day)) * u_day * lift;
		float low = pow(sun_dot, 2.2) * smoothstep(0.55, 0.0, abs(h));
		col += u_sun_color.rgb * low * (0.08 + 0.44 * u_dusk) * smoothstep(-0.20, 0.04, h);
		col = mix(col, mix(u_horizon_color.rgb, u_sun_color.rgb, 0.30 + 0.40 * u_dusk),
			low * (0.10 + 0.24 * u_dusk) * (0.25 + 0.75 * u_day));
	}

	// Stars: deep night only, sparse pinpoints with colour temperature, varied
	// size and a faint dust band of unresolved stars above the horizon haze.
	if (u_night > 0.02 && h > -0.01) {
		vec3 sp = d * 190.0;
		vec3 cell = floor(sp);
		float rnd = fract(sin(dot(cell, vec3(12.9898, 78.233, 37.719))) * 43758.5453);
		float rnd2 = fract(rnd * 91.73 + 0.37);
		vec3 fp = fract(sp) - 0.5;
		float star = smoothstep(0.30, 0.0, length(fp)) * step(0.9860 - 0.006 * u_star_richness, rnd);
		float twinkle = 0.65 + 0.35 * sin(TIME * (1.2 + rnd2 * 1.6) + rnd * 60.0);
		vec3 tint = mix(vec3(0.78, 0.87, 1.0), vec3(1.0, 0.88, 0.72), smoothstep(0.72, 1.0, rnd2));
		col += tint * star * u_night * smoothstep(-0.01, 0.22, h) * twinkle * (0.55 + 0.5 * rnd2) * 0.95;
		float band = exp(-abs(dot(d, normalize(vec3(0.42, 0.28, 0.86)))) * 7.0);
		float dust = _fbm(d.xz * 3.4 + vec2(d.y * 2.1, d.y * 1.3));
		col += vec3(0.32, 0.40, 0.58) * band * dust * u_night * smoothstep(0.02, 0.35, h) * 0.10;
	}

	// Clouds: two camera-stable layers projected onto flat sky planes, drifting
	// with TIME. The cumulus bank gets directional belly shading and a silver
	// lining toward the sun; a thin stretched cirrus layer rides above it.
	// Coverage rises toward the horizon so the dome closes with haze.
	if (u_clouds > 0.001 && h > 0.008) {
		vec2 flow = vec2(TIME * u_cloud_speed, TIME * u_cloud_speed * 0.4);
		vec2 uv = d.xz / (h + 0.22) * 1.35 + flow;
		float n = _fbm(uv * 1.55);
		float fine = _fbm(uv * 4.1 + vec2(11.3, 5.1));
		float shape = n * 0.76 + fine * 0.24;
		float edge = 0.70 - u_clouds * 0.45;
		float cover = smoothstep(edge, edge + 0.22, shape);
		float fade = smoothstep(0.008, 0.22, h);
		// Belly shading: compare the field toward the sun to give each bank a
		// sunlit side and a shaded underside.
		vec2 sun_uv = vec2(sn.x, sn.z) / max(sl, 0.001) * 0.06;
		float side = _fbm((uv + sun_uv) * 1.55);
		float belly = smoothstep(-0.10, 0.16, side - n);
		vec3 lit = mix(u_cloud_shade.rgb, u_cloud_color.rgb,
			clamp(smoothstep(0.36, 0.86, shape) * 0.70 + belly * 0.38, 0.0, 1.0));
		lit += u_sun_color.rgb * pow(sun_dot, 5.0) * (0.26 + 0.25 * u_dusk) * (0.25 + 0.75 * u_day);
		float rim = cover * (1.0 - smoothstep(edge + 0.05, edge + 0.26, shape));
		lit += u_sun_color.rgb * rim * pow(sun_dot, 3.0) * 0.35 * u_day;
		float alpha = cover * fade * (0.55 + u_clouds * 0.65);
		// High cirrus wisps: thinner, faster, stretched into streaks.
		vec2 wuv = vec2(d.x, d.z) / (h + 0.5) * vec2(1.9, 0.75) * 0.9 + flow * vec2(0.55, 0.22);
		float wisp = _fbm(wuv * 1.65 + vec2(_vnoise(wuv * 0.55) * 1.2, 3.7));
		float wcover = smoothstep(0.62 - u_clouds * 0.16, 0.86, wisp) * smoothstep(0.03, 0.30, h) * 0.34;
		vec3 wlit = mix(u_cloud_shade.rgb, u_cloud_color.rgb, 0.65)
			+ u_sun_color.rgb * pow(sun_dot, 4.0) * 0.18 * (0.30 + 0.70 * u_day);
		col = mix(col, wlit, clamp(wcover, 0.0, 1.0));
		col = mix(col, lit, clamp(alpha, 0.0, 1.0));
	}
	COLOR = col;
}
