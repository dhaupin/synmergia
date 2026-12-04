// THE COLOUR-BLIND FILTER (Accessibility > Colorblind Mode)
//
// One full-screen post-process pass over what has already been drawn, picked
// by `filter_type`. The three matrices are the Vienot (1999) dichromat
// approximations, authored HERE and nowhere else: the applying service sets an
// index and never carries a copy of the math, so a second table of numbers can
// never disagree with the one on screen.
//
// It is drawn on canvas layer 1 by core/ui/colorblind_filter.gd: above the 3D
// world and below the HUD (10+) and the menus (20+), so the interface keeps the
// palette the theme authored while the world is corrected.
//
// The matrices are applied to the sampled sRGB values directly. A strictly
// linear-space correction would decode, correct and re-encode; the classic
// published matrices are used on display values, so that is what a player
// expects when a guide names "Deuteranopia".
shader_type canvas_item;
render_mode unshaded;

uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_nearest;
// 0 deuteranopia (green-blind), 1 protanopia (red-blind), 2 tritanopia
// (blue-blind). The service REFUSES an index outside this range.
uniform int filter_type : hint_range(0, 2) = 0;
// 0 = untouched, 1 = fully corrected. The service writes 1; the slider lives
// here so a future partial-strength control has one place to land.
uniform float strength : hint_range(0.0, 1.0) = 1.0;

// Row-major dot products rather than a mat3 constructor: GLSL fills a mat3 by
// columns, so writing the published rows into a constructor silently transposes
// the correction.
vec3 deuteranopia(vec3 c) {
	return vec3(
		dot(c, vec3(0.625, 0.375, 0.000)),
		dot(c, vec3(0.700, 0.300, 0.000)),
		dot(c, vec3(0.000, 0.300, 0.700))
	);
}

vec3 protanopia(vec3 c) {
	return vec3(
		dot(c, vec3(0.567, 0.433, 0.000)),
		dot(c, vec3(0.558, 0.442, 0.000)),
		dot(c, vec3(0.000, 0.242, 0.758))
	);
}

vec3 tritanopia(vec3 c) {
	return vec3(
		dot(c, vec3(0.950, 0.050, 0.000)),
		dot(c, vec3(0.000, 0.433, 0.567)),
		dot(c, vec3(0.000, 0.475, 0.525))
	);
}

void fragment() {
	vec4 src = texture(screen_texture, SCREEN_UV);
	vec3 corrected = src.rgb;
	if (filter_type == 0) {
		corrected = deuteranopia(src.rgb);
	} else if (filter_type == 1) {
		corrected = protanopia(src.rgb);
	} else if (filter_type == 2) {
		corrected = tritanopia(src.rgb);
	}
	COLOR = vec4(mix(src.rgb, corrected, strength), src.a);
}
