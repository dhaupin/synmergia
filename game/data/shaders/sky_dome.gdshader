// THE SKY DOME (SkyLaw's rendered half): gradient + sun halo/disc + drifting
// clouds + stars, all driven by uniforms `SkyLaw.apply(env, phase)` writes.
// The law owns every colour and weight (day, dusk, night, cloud coverage by
// quality tier); the shader only paints them and never reads a clock of its
// own beyond TIME for cloud drift.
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
	float below = smoothstep(0.015, -0.08, h);
	vec3 gcol = mix(u_ground_horizon_color.rgb, u_ground_bottom_color.rgb, clamp(-h * 2.4, 0.0, 1.0));
	col = mix(col, gcol, below);

	// Sun: a tight disc inside a soft halo, daylight only. LIGHT0_DIRECTION is
	// the scene's sun (SkySun owns the one DirectionalLight3D).
	vec3 sdir = LIGHT0_DIRECTION;
	float sl = length(sdir);
	float sun_dot = 0.0;
	if (sl > 0.001) {
		sun_dot = clamp(dot(d, sdir / sl), 0.0, 1.0);
		float halo = pow(sun_dot, 220.0) * 0.50 + pow(sun_dot, 14.0) * 0.09;
		float disc = smoothstep(0.9986, 0.9996, sun_dot);
		float lift = smoothstep(-0.08, 0.14, h);
		col += u_sun_color.rgb * (disc * 1.8 + halo) * u_day * lift;
	}

	// Stars: deep night only, sparse pinpoints above the horizon haze.
	if (u_night > 0.02 && h > -0.01) {
		vec3 sp = d * 190.0;
		vec3 cell = floor(sp);
		float rnd = fract(sin(dot(cell, vec3(12.9898, 78.233, 37.719))) * 43758.5453);
		vec3 fp = fract(sp) - 0.5;
		float star = smoothstep(0.30, 0.0, length(fp)) * step(0.9900, rnd);
		float twinkle = 0.65 + 0.35 * sin(TIME * 1.7 + rnd * 60.0);
		col += vec3(0.82, 0.90, 1.0) * star * u_night * smoothstep(-0.01, 0.22, h) * twinkle * 0.85;
	}

	// Clouds: one camera-stable layer projected onto a flat sky plane, drifting
	// with TIME. Coverage rises toward the horizon (the plane stretches) so the
	// dome closes with haze instead of cutting off.
	if (u_clouds > 0.001 && h > 0.008) {
		vec2 uv = d.xz / (h + 0.22) * 1.35;
		uv += vec2(TIME * u_cloud_speed, TIME * u_cloud_speed * 0.4);
		float n = _fbm(uv * 1.55);
		float fine = _fbm(uv * 4.1 + vec2(11.3, 5.1));
		float shape = n * 0.78 + fine * 0.22;
		float edge = 0.70 - u_clouds * 0.45;
		float cover = smoothstep(edge, edge + 0.22, shape);
		float fade = smoothstep(0.008, 0.22, h);
		vec3 lit = mix(u_cloud_shade.rgb, u_cloud_color.rgb, smoothstep(0.38, 0.86, shape));
		lit += u_sun_color.rgb * pow(sun_dot, 6.0) * 0.30 * u_day;
		col = mix(col, lit, clamp(cover * fade * (0.55 + u_clouds * 0.65), 0.0, 1.0));
	}
	COLOR = col;
}
