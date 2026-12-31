## water_clarity.gd -- T146: the shallow-water clarity law (pure, static, testable).
##
## The standing-water sheet (lake, pond, river) was a flat sheet with a 0.35 m
## clearance: it drew from 0.35 m of depth up and read as one tinted glass
## plate. T146 makes it read as water:
##   * the sheet starts at SHEET_MIN_DEPTH = 0.10 m, the same depth the wading
##     reeds stand in (GrassCarpet.REED_WADE_MIN_M), so a wading reed actually
##     stands in drawn water;
##   * shallow water is nearly clear (CLEAR_ALPHA at the wade line): the bed,
##     its stones and the green weed under the surface read through it;
##   * colour and alpha fall off with depth toward the blue-green deep tint
##     (rewild_5 / rewild_6): the kelp bed sits below REED_WADE_MAX_M and above
##     KELP_MAX_DEPTH, where the sheet is translucent teal.
## The shader `data/shaders/still_water.gdshader` mirrors these numbers as
## uniforms (u_min_depth, u_clear_depth, u_deep_depth, u_clear_alpha,
## u_deep_alpha, u_teal_tint, u_deep_tint, u_foam_depth_m); the test
## test_meadow_rocks_t146.gd pins both the GDScript law and the shader tokens.
extends RefCounted

## Depth (m) at which the sheet begins to draw: the wading reed fringe.
const SHEET_MIN_DEPTH: float = 0.10
## Depth (m) of the "clear" band and of the full deep tint.
const CLEAR_DEPTH: float = 0.90
const DEEP_DEPTH: float = 3.20
## Sheet opacity: nearly clear in the shallows, thick in deep water.
const CLEAR_ALPHA: float = 0.14
const DEEP_ALPHA: float = 0.90
const ALPHA_POWER: float = 0.62
## Foam line at the land contact (metres of depth): broken by a slow field,
## breathing with one lapping harmonic.
const FOAM_DEPTH_M: float = 0.16
const FOAM_FULL_ALPHA: float = 0.92
## Underwater sight range: the sheet seen from below gains this much alpha and
## leans to the deep tint, so the kelp bed reads through blue-green water.
const UNDER_ALPHA_ADD: float = 0.30
const UNDER_DEEP_MIX: float = 0.55
## Blue-green falloff colours (linear).
const TEAL_TINT := Color(0.09, 0.33, 0.31)
const DEEP_TINT := Color(0.05, 0.17, 0.22)
##
## Kelp / submerged weed bed: depth band and density weight. The grass carpet
## grows kelp only where standing water is deeper than the wade line and no
## deeper than KELP_MAX_DEPTH, on any cell the near-water read reaches.
const KELP_MIN_DEPTH: float = 1.00
const KELP_FULL_LO: float = 1.20
const KELP_FULL_HI: float = 1.90
const KELP_MAX_DEPTH: float = 2.80
const KELP_WEIGHT_PEAK: float = 0.62
const KELP_WEIGHT_EDGE: float = 0.20
## T0G06T-SYN-BGNAZ KELP BED LOOK: the underwater bed is a generated weed
## texture (data/textures/kelp/weed.png) sampled by world XZ, offset by the
## ripple normal (refraction) and lit by animated caustics; the bed's depth
## gradient is strengthened so the kelp clumps read against a strong falloff
## (T154 section 7 gap 6: "the falloff gradient is weak").
const WEED_UV_SCALE: float = 0.42
const WEED_MIX: float = 0.55
const REFRACT: float = 0.08
const CAUSTICS: float = 0.60
const CAUSTIC_TINT := Color(0.80, 0.98, 0.88)


## True when the sheet draws at this depth of water (all corners wet).
static func sheet_draws(depth: float) -> bool:
	return depth > SHEET_MIN_DEPTH


## Sheet opacity at `depth` metres: CLEAR_ALPHA at the wade line rising with a
## power curve to DEEP_ALPHA at DEEP_DEPTH. 0 at or below SHEET_MIN_DEPTH.
static func sheet_alpha(depth: float) -> float:
	if depth <= SHEET_MIN_DEPTH:
		return 0.0
	var k: float = clampf((depth - SHEET_MIN_DEPTH) / (DEEP_DEPTH - SHEET_MIN_DEPTH), 0.0, 1.0)
	return lerpf(CLEAR_ALPHA, DEEP_ALPHA, pow(k, ALPHA_POWER))


## Depth colour falloff: the provider's climate tint in the clear shallows,
## teal by CLEAR_DEPTH * 1.6, deep blue-green past DEEP_DEPTH.
static func sheet_color(tint: Color, depth: float) -> Color:
	var c: Color = tint.lerp(TEAL_TINT, smoothstep(CLEAR_DEPTH * 0.35, CLEAR_DEPTH * 1.6, depth))
	return c.lerp(DEEP_TINT, smoothstep(DEEP_DEPTH, DEEP_DEPTH * 1.9, depth))


## Foam band strength at `depth` for a lap phase 0..1: full at the waterline,
## zero at FOAM_DEPTH_M * (0.80 + 0.50 * lap).
static func foam_band(depth: float, lap: float) -> float:
	var band: float = FOAM_DEPTH_M * (0.80 + 0.50 * clampf(lap, 0.0, 1.0))
	return clampf(1.0 - smoothstep(0.0, band, depth), 0.0, 1.0)


## Final foam weight: the band times a broken-field mask and the full alpha.
static func foam_amount(depth: float, lap: float, field: float) -> float:
	return clampf(foam_band(depth, lap) * smoothstep(0.30, 0.62, field) * FOAM_FULL_ALPHA, 0.0, FOAM_FULL_ALPHA)


## Submerged weed / kelp bed depth law: deeper than the wading reed line, no
## deeper than KELP_MAX_DEPTH.
static func kelp_depth_ok(depth: float) -> bool:
	return depth > KELP_MIN_DEPTH and depth <= KELP_MAX_DEPTH


## Placement weight of a kelp site: rises from KELP_WEIGHT_EDGE at the wade
## line to KELP_WEIGHT_PEAK over the 1.2-1.9 m bed, falling back to the edge
## at KELP_MAX_DEPTH so the bed dissolves into open water.
static func kelp_weight(depth: float) -> float:
	if not kelp_depth_ok(depth):
		return 0.0
	if depth < KELP_FULL_LO:
		return lerpf(KELP_WEIGHT_EDGE, KELP_WEIGHT_PEAK, (depth - KELP_MIN_DEPTH) / (KELP_FULL_LO - KELP_MIN_DEPTH))
	if depth <= KELP_FULL_HI:
		return KELP_WEIGHT_PEAK
	return lerpf(KELP_WEIGHT_PEAK, KELP_WEIGHT_EDGE, (depth - KELP_FULL_HI) / (KELP_MAX_DEPTH - KELP_FULL_HI))
