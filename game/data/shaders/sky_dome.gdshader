// THE SKY DOME (SkyLaw's rendered half).
//
// T139: the dome is now a single-scattering ATMOSPHERE first: a five-step view
// ray through an exponential atmosphere with Rayleigh + Mie extinction and a
// Henyey-Greenstein forward lobe, lit by the sun direction the ONE sky clock
// hands in (`u_sun_dir`, SkyLaw.sun_direction). That is what makes noon blue
// overhead and pale at the horizon, and low sun burn gold toward it.
//
// On top of the scattering the dome keeps the art-directed ramp (the painted
// gradient is the night sky and the haze floor, and `u_scatter` cross-fades the
// two: 1 through day and golden hour, 0 at deep night, set by
// SkyLaw.scatter_weight), the sun halo/disc/dusk wash, the MOON glow driven by
// the live moon (`u_moon_dir`, `u_moon_glow`, `u_moon_color` -- see
// SkyLaw.apply_moon), a colour-rich star field with a galactic dust band, and
// two drifting cloud layers (cumulus banks with a lit belly and silver lining,
// plus high cirrus wisps). Every colour and weight is driven by the uniforms
// `SkyLaw.apply(env, phase)` writes; the shader only paints them and reads TIME
// for drift and twinkle, never a clock of its own. No texture sampler: the web
// client (WebGL2) pays no extra texture unit.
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
// T139 atmosphere: the sun direction (unit, sky space; zero falls back to the
// scene's LIGHT0_DIRECTION), the scattering weight (1 at day/golden hour, 0 at
// deep night) and the moon's sky glow.
uniform vec3 u_sun_dir = vec3(0.0);
uniform float u_scatter = 1.0;
uniform vec3 u_moon_dir = vec3(0.0);
uniform float u_moon_glow = 0.0;
uniform vec4 u_moon_color : source_color = vec4(0.62, 0.72, 0.95, 1.0);
// THE LOCAL SKY FRAME (round 36): the shader's canonical frame has +Y at the
// viewer's local up, so the horizon, atmosphere and cloud deck follow the
// planet instead of the world Y axis. The world's Y axis is the planet's pole;
// on the sphere an eye looking along the tangent otherwise sees the horizon
// band as a vertical wedge and the ground half as flat slabs on one side.
// These three rows map a world view direction into the local frame: x=east,
// y=up, z=south. The identity default keeps a bare or flat-world sky unchanged.
uniform vec3 u_sky_x = vec3(1.0, 0.0, 0.0);
uniform vec3 u_sky_y = vec3(0.0, 1.0, 0.0);
uniform vec3 u_sky_z = vec3(0.0, 0.0, 1.0);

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

// SINGLE-SCATTERING ATMOSPHERE (Rayleigh + Mie).
// The planet radius is 800 scale heights (8 km each ~ 6371 km), the atmosphere
// top 4.2 (~34 km) and the viewer 0.18 (~1.4 km) above the ground. Five view
// samples integrate in-scatter toward the sun; each sample marches three
// geometric steps toward the sun for its own transmittance. The view ray's
// elevation is floored at 0.06 so the last degree of horizon keeps the pale
// in-scatter colour instead of collapsing into the sun's red path; the haze
// band below paints that last degree. SUN_E scales the sun's radiance into the
// scene's linear range.
vec3 _atmo_radiance(vec3 d, vec3 s) {
	const float R = 800.0;
	const float AT = 4.2;
	const float CAM = 0.18;
	const float SUN_E = 2.2;
	vec3 ray = normalize(vec3(d.x, max(d.y, 0.06), d.z));
	float rt = R + AT;
	vec3 ro = vec3(0.0, R + CAM, 0.0);
	float b = dot(ro, ray);
	float c = dot(ro, ro) - rt * rt;
	float tmax = -b + sqrt(max(b * b - c, 0.0));
	float ds = tmax / 5.0;
	vec3 beta_r = vec3(0.058, 0.135, 0.30);
	vec3 beta_m = vec3(0.040, 0.039, 0.038);
	float sy = max(s.y, 0.02);
	float od = 0.0;
	vec3 sum_r = vec3(0.0);
	vec3 sum_m = vec3(0.0);
	for (int i = 0; i < 5; i++) {
		float t = (float(i) + 0.5) * ds;
		vec3 p = ro + ray * t;
		float hgt = max(p.y - R, 0.0);
		float dens = exp(-hgt);
		od += dens * ds;
		float odl = 0.0;
		float ls = 0.55;
		float pl = p.y;
		for (int j = 0; j < 3; j++) {
			pl += sy * ls;
			odl += exp(-max(pl - R, 0.0)) * ls;
			ls *= 2.1;
		}
		vec3 sun_t = exp(-(beta_r + beta_m) * odl * 1.20);
		vec3 view_t = exp(-(beta_r + beta_m) * od);
		sum_r += sun_t * view_t * dens * ds;
		sum_m += sun_t * view_t * dens * ds;
	}
	float mu = clamp(dot(ray, s), -1.0, 1.0);
	float pr = 0.75 * (1.0 + mu * mu);
	float g = 0.76;
	float pm = (1.0 - g * g) / (4.0 * 3.14159265 * pow(max(1.0 + g * g - 2.0 * g * mu, 0.001), 1.5));
	return SUN_E * (beta_r * pr * sum_r + beta_m * pm * sum_m);
}

void sky() {
	vec3 raw = normalize(EYEDIR);
	vec3 d = normalize(vec3(dot(raw, u_sky_x), dot(raw, u_sky_y), dot(raw, u_sky_z)));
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
	// daylight only. u_sun_dir is the clock's sun (SkyLaw.sun_direction); a bare
	// material without it falls back to the scene's LIGHT0_DIRECTION. A dusk
	// wash warms the low sky on the sun's side even when the disc has dipped.
	vec3 sraw = length(u_sun_dir) > 0.001 ? u_sun_dir : LIGHT0_DIRECTION;
	float sl = length(sraw);
	vec3 sn = sl > 0.001 ? sraw / max(sl, 0.001) : vec3(0.0, 1.0, 0.0);
	float sun_dot = clamp(dot(d, sn), 0.0, 1.0);

	// T139 ATMOSPHERE: physical scattering replaces the painted gradient
	// through day and golden hour; u_scatter goes to 0 at deep night so the
	// painted star sky and the moon carry the dark hours.
	float sw = clamp(u_scatter, 0.0, 1.0) * (1.0 - below);
	if (sw > 0.001) {
		vec3 atmo = _atmo_radiance(d, sn);
		// Soft shoulder so the low-sun forward lobe stays golden, not clipped.
		atmo = atmo / (1.0 + atmo * 0.22);
		col = mix(col, atmo, sw);
	}

	if (sl > 0.001) {
		float halo = pow(sun_dot, 420.0) * 0.85 + pow(sun_dot, 48.0) * 0.22 + pow(sun_dot, 9.0) * 0.085;
		float disc = smoothstep(0.9986, 0.9996, sun_dot);
		float lift = smoothstep(-0.10, 0.12, h);
		col += u_sun_color.rgb * (disc * 1.8 + halo * (0.65 + 0.35 * u_day)) * u_day * lift;
		float low = pow(sun_dot, 2.2) * smoothstep(0.55, 0.0, abs(h));
		col += u_sun_color.rgb * low * (0.08 + 0.44 * u_dusk) * smoothstep(-0.20, 0.04, h);
		col = mix(col, mix(u_horizon_color.rgb, u_sun_color.rgb, 0.30 + 0.40 * u_dusk),
			low * (0.10 + 0.24 * u_dusk) * (0.25 + 0.75 * u_day));
	}

	// Moon: the live moon (SkyLaw.apply_moon) paints a silver-blue halo and a
	// broad moonlit lift on its half of the night sky; u_moon_glow is 0 when no
	// moon is up, so a moonless night is the stars alone.
	if (u_moon_glow > 0.001 && length(u_moon_dir) > 0.001) {
		vec3 mn = normalize(u_moon_dir);
		float md = clamp(dot(d, mn), 0.0, 1.0);
		float mhalo = pow(md, 900.0) * 1.25 + pow(md, 90.0) * 0.32 + pow(md, 10.0) * 0.09;
		float mvis = u_moon_glow * smoothstep(-0.03, 0.16, h);
		col += u_moon_color.rgb * mhalo * mvis * (0.35 + 0.65 * u_night);
		col += u_moon_color.rgb * 0.045 * mvis * (0.55 + 0.45 * u_night);
	}

	// Stars: deep night only, sparse pinpoints with colour temperature, varied
	// size and a faint dust band of unresolved stars above the horizon haze.
	// They fade with the scattering weight so a golden sunset has no stars.
	float star_w = u_night * (1.0 - clamp(u_scatter, 0.0, 1.0));
	if (star_w > 0.02 && h > -0.01) {
		vec3 sp = d * 190.0;
		vec3 cell = floor(sp);
		float rnd = fract(sin(dot(cell, vec3(12.9898, 78.233, 37.719))) * 43758.5453);
		float rnd2 = fract(rnd * 91.73 + 0.37);
		vec3 fp = fract(sp) - 0.5;
		float star = smoothstep(0.30, 0.0, length(fp)) * step(0.9860 - 0.006 * u_star_richness, rnd);
		float twinkle = 0.65 + 0.35 * sin(TIME * (1.2 + rnd2 * 1.6) + rnd * 60.0);
		vec3 tint = mix(vec3(0.78, 0.87, 1.0), vec3(1.0, 0.88, 0.72), smoothstep(0.72, 1.0, rnd2));
		col += tint * star * star_w * smoothstep(-0.01, 0.22, h) * twinkle * (0.55 + 0.5 * rnd2) * 0.95;
		float band = exp(-abs(dot(d, normalize(vec3(0.42, 0.28, 0.86)))) * 7.0);
		float dust = _fbm(d.xz * 3.4 + vec2(d.y * 2.1, d.y * 1.3));
		col += vec3(0.32, 0.40, 0.58) * band * dust * star_w * smoothstep(0.02, 0.35, h) * 0.10;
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
