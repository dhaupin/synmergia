## grass_carpet.gd -- T143: the grass-carpet law (pure, static, testable).
##
## The near-field carpet is the one vegetation layer that covers everything
## the terrain's own splat paints as grass. This module owns its LAWS; the
## streaming engine (prop_stream.gd) and the builders (prop_builders.gd) only
## execute them:
##   * tier profile: LOW / MEDIUM / HIGH each get their own instance budget,
##     stop radius and detail scale, and LOW renders the flatter base look.
##   * splat gate: a site grows grass only where the splat's weights say
##     grass (not rock, sand, snow, scree, litter or dirt).
##   * species: lush green / olive / golden-tan / shoreline reed, read from
##     the same weights and the splat's wetness + tint (no second biome map).
##   * distance falloff: full density near the viewer, thinning smoothly to
##     zero at the tier's stop radius.
##   * second / third layers: sparse seed heads, a small wildflower mix and a
##     few red accent plants, all on hash-derived rolls of the site itself so
##     a split derive stays byte-identical to one pass.
extends RefCounted

const Tier = preload("res://core/world/quality_tier.gd")
const PropChunk = preload("res://core/frame/geometry/prop_chunk.gd")
const WaterClarity = preload("res://core/world/water_clarity.gd")

## Species ids (the builders pick the mesh + paint law from these).
const SPECIES_LUSH: int = 0
const SPECIES_OLIVE: int = 1
const SPECIES_GOLD: int = 2
const SPECIES_REED: int = 3
## T146: submerged kelp / weed bed, standing water deeper than the wading
## reed line (see water_clarity.gd KELP_MIN_DEPTH .. KELP_MAX_DEPTH).
const SPECIES_KELP: int = 4

## Wildflower mix (third layer). HEATH is the old pink-to-purple pick;
## PINK and PURPLE are the T144 drift kinds (small pink and purple heads
## that fill a patch together with white daisies).
const BLOOM_NONE: int = 0
const BLOOM_DAISY: int = 1
const BLOOM_BUTTER: int = 2
const BLOOM_HEATH: int = 3
const BLOOM_PINK: int = 4
const BLOOM_PURPLE: int = 5

## Tier law: each tier owns its instance budget (`sites_km2`, scaled again by
## the tier's own grass mult in data/quality/q_*.tres), its stop radius in
## metres around the viewer, its detail scale for the sparse layers and
## whether the flatter LOW look is used (flat shader, no sparse layers).
## `cap` is the per-chunk budget ceiling (sites in one full square cell, edge
## x edge = 2 x chunk_area_km2): 9k LOW, 82k MEDIUM, 88k HIGH before the tier
## grass mult in data/quality/q_*.tres (0.35 / 0.7 / 1.0). T144 raised MEDIUM
## and HIGH from the T143 235k/20k and 280k/31k; T146 raised them again to
## close the round-18 gap (MEDIUM base clumps were 57% of the control):
## in-game MEDIUM's per-area field is 770k sites/km2 (was 518k), HIGH's 1.15M
## (was 760k): HIGH is +49% over MEDIUM, and the larger HIGH disc (210 m vs
## 130 m) carries the denser tier. A full MEDIUM cell asks 83.1k sites and is
## capped at 82k; a full HIGH cell asks 86.9k (under its 88k cap). Measured
## base clumps in the stop disc: about 1.0k LOW, 31-32k MEDIUM (was 21.4k;
## control 37.8k), 88-96k HIGH.
const TIER := {
	"low": {"radius_m": 70.0, "sites_km2": 150000.0, "detail": 0.30, "flat": true, "cap": 9000},
	"medium": {"radius_m": 130.0, "sites_km2": 1100000.0, "detail": 0.65, "flat": false, "cap": 82000},
	"high": {"radius_m": 210.0, "sites_km2": 1150000.0, "detail": 1.00, "flat": false, "cap": 88000},
}
const TIER_FALLBACK: String = "high"

## The chunk child nodes a grass carpet can own. "Grass" is the base lush
## carpet (the pinned node name); the rest are the T143 layers. T146 adds the
## submerged kelp / weed bed ("GrassKelp") and the ripple rings wading reeds
## put on the water they stand in ("GrassRipples").
const CHILD_NAMES := ["Grass", "GrassLush", "GrassGold", "GrassReeds", "GrassSeeds", "GrassBlooms", "GrassRed", "GrassKelp", "GrassRipples"]

## Chunk band: a chunk is enqueued when its centre is inside
## max(near_floor, radius + BAND_PAD) and dropped when it leaves
## band + KEEP_PAD. The pad covers the distance from a viewer to the far
## corners of a neighbouring chunk (a depth-6 cell is ~329 m on the edge,
## ~232 m from its centre to a corner): every chunk whose cell the stop disc
## can touch has its centre inside radius + pad, so the carpet never ends at
## a chunk boundary inside the disc. The floor covers the ~250 m distance
## from a viewer to their own chunk centre.
const BAND_NEAR_FLOOR_M: float = 260.0
const BAND_PAD_M: float = 240.0
const BAND_KEEP_PAD_M: float = 60.0

## Splat gate thresholds (weights are 0..1, the shader's own splat channels).
const SPLAT_MIN_GRASS: float = 0.38
const SPLAT_ROCK_RATIO: float = 1.25
const SPLAT_SAND_RATIO: float = 1.10
const SPLAT_SCREE_RATIO: float = 1.25
const SPLAT_MAX_SNOW: float = 0.25
const SPLAT_MAX_LITTER: float = 0.55
const SPLAT_MAX_DIRT: float = 0.40

## Shore band (metres from sea level or the standing-water surface) where
## reeds replace the field grass.
const REED_GAP_M: float = 1.6
const REED_SHORE_MIN: float = 0.35
## T144 wading reeds: a reed may stand inside shallow standing water deeper
## than REED_WADE_MIN_M and no deeper than REED_WADE_MAX_M (metres), on a
## cell that touches grass-splat shore (the sand-floored lake bed is refused
## to field grass, never to the reed fringe). The water sheet's own 0.35 m
## clearance rule is unchanged: the lower wade band is the soft waterline.
const REED_WADE_MIN_M: float = 0.10
const REED_WADE_MAX_M: float = 1.00

## Dryness law: golden at/above DRY_GOLD, olive at/above DRY_OLIVE, lush below.
const DRY_GOLD: float = 0.58
const DRY_OLIVE: float = 0.24
const DRY_PATCH: float = 0.30
const WET_LUSH_MIN: float = 0.55
const WET_LUSH_SPAN: float = 0.20

## Distance falloff: weight (1 - d / radius) ^ FALLOFF_POWER -- 1 at the
## viewer, thinning with distance, exactly 0 at the stop radius. MEAN_FALLOFF
## is the area-weighted mean of that curve over a disc (uniform in radius);
## the derive uses it to size the candidate budget so the viewer's chunk
## reaches its target density.
const FALLOFF_POWER: float = 1.0
const MEAN_FALLOFF: float = 1.0 / 3.0

## Derive budget: legacy (no-lattice) providers try up to 3 candidates per
## target site; the gated path sizes its candidates from MEAN_FALLOFF.
const ATTEMPTS_PER_SITE: int = 3

## Ground lattice: the chunk's splat/wetness law sampled on a LAT_N x LAT_N
## node grid and bilinearly read for every candidate (flat buffer: LAT_STRIDE
## floats per node, in LAT_FIELDS order). T144: 13 x 13 nodes (about 27 m
## spacing at depth 6, was 41 m at 9 x 9). Two node flags mark cells that
## take an exact ground read per candidate: near water (LAT_NEAR_WATER_M),
## and mixed cells (splat gate, density weight or species differs between
## the cell's corners -- see lattice_mixed_flags), so exact reads are not
## limited to the waterline and placed blades.
const LAT_N: int = 13
const LAT_STRIDE: int = 16
const LAT_NEAR_WATER_M: float = 25.0
const BLEND_MIX_DW: float = 0.08
const LAT_FIELDS := ["grass", "dirt", "rock", "sand", "litter", "scree", "snow",
	"wet", "tr", "tg", "tb", "sea_gap", "water_gap", "moisture", "height"]

## Sparse layer probabilities per accepted site (before the tier detail scale).
const SEED_P := {0: 0.085, 1: 0.14, 2: 0.22, 3: 0.46}
const BLOOM_P := {0: 0.085, 1: 0.085, 2: 0.11, 3: 0.0}
const RED_P := {0: 0.008, 1: 0.007, 2: 0.006, 3: 0.0}
const BLOOM_DAISY_SHARE: float = 0.60
const BLOOM_BUTTER_SHARE: float = 0.80


static func tier_id(tier: String = "") -> String:
	var t: String = tier if tier != "" else String(Tier.id())
	return t if TIER.has(t) else TIER_FALLBACK


## The profile a tier runs: its radius, budget, detail scale, flat flag, cap
## and grass mult. Never empty: an unknown id answers the fallback tier.
static func tier_profile(tier: String = "") -> Dictionary:
	var t: String = tier_id(tier)
	var p: Dictionary = TIER[t]
	return {"id": t, "radius_m": float(p["radius_m"]), "sites_km2": float(p["sites_km2"]),
		"detail": float(p["detail"]), "flat": bool(p["flat"]), "cap": int(p["cap"]),
		"mult": float(Tier.mult("grass"))}


## The per-chunk instance budget: the biome's own grass density, capped by the
## tier's sites budget, times the chunk area and the tier's grass mult.
static func blade_target(grass_km2: float, area_km2: float, tier: String = "") -> int:
	var prof: Dictionary = tier_profile(tier)
	var sites: float = minf(maxf(grass_km2, 0.0), float(prof["sites_km2"]))
	return mini(int(round(sites * area_km2 * float(prof["mult"]))), int(prof["cap"]))


static func band_m(radius_m: float) -> float:
	return maxf(BAND_NEAR_FLOOR_M, radius_m + BAND_PAD_M)


static func keep_m(band: float) -> float:
	return band + BAND_KEEP_PAD_M


## The splat gate: grass grows only where the splat's own grass weight is the
## dominant cover and the ground is not painted rock, sand, snow, scree,
## litter or dirt.
static func splat_ok(g: Dictionary) -> bool:
	var grass: float = float(g.get("grass", 0.0))
	if grass < SPLAT_MIN_GRASS:
		return false
	if grass < float(g.get("rock", 0.0)) * SPLAT_ROCK_RATIO:
		return false
	if grass < float(g.get("sand", 0.0)) * SPLAT_SAND_RATIO:
		return false
	if grass < float(g.get("scree", 0.0)) * SPLAT_SCREE_RATIO:
		return false
	if float(g.get("snow", 0.0)) > SPLAT_MAX_SNOW:
		return false
	if float(g.get("litter", 0.0)) > SPLAT_MAX_LITTER:
		return false
	if float(g.get("dirt", 0.0)) > SPLAT_MAX_DIRT:
		return false
	return true


## Grass's share of the painted cover at this site (1.0 on pure grass).
static func splat_share(g: Dictionary) -> float:
	var grass: float = float(g.get("grass", 0.0))
	var other: float = float(g.get("sand", 0.0)) + float(g.get("rock", 0.0)) \
		+ float(g.get("scree", 0.0)) + float(g.get("dirt", 0.0)) + float(g.get("litter", 0.0))
	return clampf(grass / maxf(grass + other, 0.001), 0.0, 1.0)


## Placement weight of an accepted site: pure grass fields are full density,
## mixed savanna / meadow edges thin out. T144 soft shoreline edge: a site
## inside the reed band thins toward the band's outer rim, so the reed fringe
## fades into the field grass instead of ending on a ring.
static func density_w(g: Dictionary) -> float:
	var base: float = clampf(0.30 + 0.90 * splat_share(g), 0.0, 1.0)
	if float(g.get("grass", 0.0)) >= SPLAT_MIN_GRASS and shore_k(g) >= REED_SHORE_MIN:
		return base * (0.45 + 0.55 * clampf(shore_k(g), 0.0, 1.0))
	return base


## 1 at the sea / standing-water line, 0 at REED_GAP_M and beyond.
static func shore_k(g: Dictionary) -> float:
	var gap: float = minf(absf(float(g.get("sea_gap", 99.0))), absf(float(g.get("water_gap", 99.0))))
	return clampf(1.0 - gap / REED_GAP_M, 0.0, 1.0)


## Near-water freshness from the splat's wetness channel (tint.a).
static func near_water(g: Dictionary) -> float:
	return clampf((float(g.get("wet", 0.0)) - WET_LUSH_MIN) / WET_LUSH_SPAN, 0.0, 1.0)


## Base dryness from the splat's own paint and wetness: a warm tint and low
## moisture read dry / golden, a green tint and high moisture read lush.
static func dry_base(g: Dictionary) -> float:
	var tr: float = float(g.get("tr", 1.0))
	var tg: float = float(g.get("tg", 1.0))
	var warm: float = (tr - 0.78 * tg) / 0.30
	var arid: float = (0.66 - float(g.get("moisture", 0.5))) / 0.22
	var dry: float = clampf(maxf(warm, arid), 0.0, 1.0)
	# A wet biome (high moisture) stays lush even when its paint is warm.
	if float(g.get("moisture", 0.5)) >= 0.68:
		dry *= 0.35
	return clampf(dry * (1.0 - near_water(g)), 0.0, 1.0)


## Per-site dryness: the base plus a patch wobble so a field reads olive
## hollows and golden rises instead of one flat sheet.
static func dry_factor(g: Dictionary, patch: float) -> float:
	var base: float = dry_base(g)
	var wobble: float = (patch - 0.5) * DRY_PATCH * (1.0 - 0.6 * near_water(g))
	return clampf(base + wobble, 0.0, 1.0)


## T144 wading law: depth of standing water over the ground in metres, 0
## outside the wade band [REED_WADE_MIN_M, REED_WADE_MAX_M]. The sea is never
## waded (sea_gap <= 0 is refused; the sea shore keeps its land reed band).
static func wade_depth(g: Dictionary) -> float:
	var wg: float = float(g.get("water_gap", 99.0))
	if float(g.get("sea_gap", 99.0)) <= 0.0:
		return 0.0
	var d: float = -wg
	if d < REED_WADE_MIN_M or d > REED_WADE_MAX_M:
		return 0.0
	return d


static func wade_ok(g: Dictionary) -> bool:
	return wade_depth(g) > 0.0


## Soft water edge: densest at the water's edge, thinning to 0.15 at the
## deepest wade line so the reed stand dissolves into open water.
static func wade_weight(g: Dictionary) -> float:
	var d: float = wade_depth(g)
	if d <= 0.0:
		return 0.0
	var k: float = (d - REED_WADE_MIN_M) / (REED_WADE_MAX_M - REED_WADE_MIN_M)
	return clampf(1.0 - 0.85 * k, 0.15, 1.0)


## T146 kelp law: depth of standing water over the ground in metres when it
## lies in the submerged weed band (deeper than the wading reed line, no
## deeper than KELP_MAX_DEPTH); 0 outside. The sea is never kelp here (the
## opaque sea shell hides the sea bed; this bed is the lake / pond sheet).
static func kelp_depth(g: Dictionary) -> float:
	if float(g.get("sea_gap", 99.0)) <= 0.0:
		return 0.0
	var d: float = -float(g.get("water_gap", 99.0))
	if not WaterClarity.kelp_depth_ok(d):
		return 0.0
	return d


static func kelp_ok(g: Dictionary) -> bool:
	return kelp_depth(g) > 0.0


## Kelp placement weight at a site: 0 outside the kelp band, peaked over the
## 1.2-1.9 m bed and thinning toward both edges (water_clarity.kelp_weight).
static func kelp_weight(g: Dictionary) -> float:
	var d: float = kelp_depth(g)
	if d <= 0.0:
		return 0.0
	return WaterClarity.kelp_weight(d)


static func species_for(g: Dictionary, dry: float) -> int:
	if wade_ok(g):
		return SPECIES_REED
	if kelp_ok(g):
		return SPECIES_KELP
	if float(g.get("grass", 0.0)) < SPLAT_MIN_GRASS:
		return SPECIES_LUSH
	if shore_k(g) >= REED_SHORE_MIN:
		return SPECIES_REED
	if dry >= DRY_GOLD:
		return SPECIES_GOLD
	if dry >= DRY_OLIVE:
		return SPECIES_OLIVE
	return SPECIES_LUSH


## Distance falloff: 1 at the viewer, smooth taper, exactly 0 at the stop
## radius, and 0 beyond it.
static func falloff(d_m: float, radius_m: float) -> float:
	if radius_m <= 0.0 or d_m < 0.0 or d_m > radius_m:
		return 0.0
	return pow(1.0 - d_m / radius_m, FALLOFF_POWER)


## Site-hash rolls. Every sparse-layer decision is derived from the site's
## own direction + yaw, so no extra RNG draw is spent and a derive split over
## frames is byte-identical to one pass.
static func site_rolls(dir: Vector3, yaw: float) -> Dictionary:
	return {
		"tone": fposmod(sin(dir.x * 131.7 + dir.z * 71.3 + yaw * 3.1) * 43758.5453, 1.0),
		"patch": fposmod(sin(dir.x * 39.7 + dir.z * 151.1 + yaw * 1.9 + 11.3) * 24634.6345, 1.0),
		"seed": fposmod(sin(dir.x * 97.3 + dir.z * 23.9 + yaw * 5.7 + 29.1) * 15731.7431, 1.0),
		"bloom": fposmod(sin(dir.x * 17.9 + dir.z * 113.7 + yaw * 2.3 + 43.7) * 31415.9265, 1.0),
		"pick": fposmod(sin(dir.x * 61.1 + dir.z * 37.3 + yaw * 7.1 + 67.9) * 27182.8183, 1.0),
		"red": fposmod(sin(dir.x * 149.9 + dir.z * 53.3 + yaw * 4.3 + 83.3) * 17320.5081, 1.0),
		"size": fposmod(sin(dir.x * 73.7 + dir.z * 19.1 + yaw * 3.7 + 5.9) * 23571.1231, 1.0),
		"lot": fposmod(sin(dir.x * 113.9 + dir.z * 89.7 + yaw * 2.9 + 101.1) * 19841.2911, 1.0),
	}


## T144 flower drifts: a slow ~40 m field of 0..1 patches. Where it rises
## past 0.60 a wildflower drift opens (about 2x the bloom rate, a daisy /
## pink / purple / butter mix); between drifts the rate drops to a quarter
## and the old daisy-dominant mix stays. Pure hash of the direction, no RNG.
static func drift_roll(dir: Vector3) -> float:
	var a: float = dir.dot(Vector3(0.83, 0.31, 0.46)) * 2600.0 + dir.dot(Vector3(-0.37, 0.78, 0.50)) * 1400.0
	var b: float = dir.dot(Vector3(0.22, -0.64, 0.74)) * 4400.0 + dir.dot(Vector3(0.61, 0.55, -0.57)) * 2200.0
	return clampf(0.5 + 0.30 * sin(a) + 0.20 * sin(b * 1.7 + 1.3), 0.0, 1.0)


static func bloom_kind(sp: int, roll: float, pick: float, detail: float = 1.0, drift: float = 0.5) -> int:
	if sp == SPECIES_REED or sp == SPECIES_KELP:
		return BLOOM_NONE
	var patch: float = smoothstep(0.60, 0.84, clampf(drift, 0.0, 1.0))
	if roll >= float(BLOOM_P.get(sp, 0.0)) * detail * (0.24 + 1.75 * patch):
		return BLOOM_NONE
	if patch > 0.55:
		if pick < 0.42:
			return BLOOM_DAISY
		if pick < 0.62:
			return BLOOM_PINK
		if pick < 0.80:
			return BLOOM_BUTTER
		return BLOOM_PURPLE
	if pick < BLOOM_DAISY_SHARE:
		return BLOOM_DAISY
	if pick < BLOOM_BUTTER_SHARE:
		return BLOOM_BUTTER
	return BLOOM_HEATH


static func seed_head(sp: int, roll: float, detail: float) -> bool:
	return roll < float(SEED_P.get(sp, 0.0)) * detail


static func red_accent(sp: int, roll: float, detail: float) -> bool:
	if sp == SPECIES_REED or sp == SPECIES_KELP:
		return false
	return roll < float(RED_P.get(sp, 0.0)) * detail


## Classify one accepted site into its blade record fields (pure): species,
## colour dry factor, per-instance tone and the sparse layer decisions.
static func classify(dir: Vector3, g: Dictionary, yaw: float, detail: float) -> Dictionary:
	var rolls: Dictionary = site_rolls(dir, yaw)
	var dry: float = dry_factor(g, float(rolls["patch"]))
	var sp: int = species_for(g, dry)
	if sp == SPECIES_REED:
		# Reeds at the waterline stay green even on a dry shoreline.
		dry *= 0.35
	elif sp == SPECIES_KELP:
		# Submerged weed stays deep green; no sparse layers ride it.
		dry = 0.0
	elif float(g.get("moisture", 0.0)) >= 0.68:
		dry = minf(dry, 0.20)
	var seed: bool = seed_head(sp, float(rolls["seed"]), detail)
	var bloom: int = bloom_kind(sp, float(rolls["bloom"]), float(rolls["pick"]), detail, drift_roll(dir))
	var red: bool = red_accent(sp, float(rolls["red"]), detail)
	var size: float = float(rolls["size"])
	return {"species": sp, "tone": float(rolls["tone"]), "dry": dry, "seed": seed,
		"bloom": bloom, "red": red, "size": size, "hue": float(rolls["pick"]),
		"seed_scale": 0.80 + 0.60 * size, "bloom_scale": 0.85 + 0.55 * size,
		"red_scale": 0.80 + 0.70 * size,
		"head_yaw": yaw * 1.7 + float(rolls["pick"]) * TAU}


## The placement lottery roll (one hash of the site; no RNG draw).
static func lot_roll(dir: Vector3, yaw: float) -> float:
	return fposmod(sin(dir.x * 113.9 + dir.z * 89.7 + yaw * 2.9 + 101.1) * 19841.2911, 1.0)


## Bilinear direction read of the chunk ground lattice (candidates are
## sampled on the lattice instead of re-running the cell projection).
static func lattice_dir(lat_dirs: PackedVector3Array, u: float, v: float) -> Vector3:
	var n: int = LAT_N
	var fu: float = clampf(u, 0.0, 1.0) * float(n - 1)
	var fv: float = clampf(v, 0.0, 1.0) * float(n - 1)
	var i0: int = mini(int(fu), n - 2)
	var j0: int = mini(int(fv), n - 2)
	var tx: float = fu - float(i0)
	var ty: float = fv - float(j0)
	var a: int = j0 * n + i0
	var top: Vector3 = lat_dirs[a].lerp(lat_dirs[a + 1], tx)
	var bot: Vector3 = lat_dirs[a + n].lerp(lat_dirs[a + n + 1], tx)
	return top.lerp(bot, ty).normalized()


## T144 grass point on a chunk cell: identical to PropChunk.cell_point on
## every full square cell; on a face-diagonal CUT cell (i + j == n - 1, the
## real cell is the triangle u + v <= 1) the over-diagonal half is folded
## back across the face edge instead of collapsing onto the hypotenuse.
## The old collapse mapped half the cell onto the diagonal line: every
## candidate there stacked into a dense seam and the 9 x 9 lattice there
## read collapsed nodes. The fold maps the unit square 2-to-1 onto the
## triangle, so the grass density stays uniform over the real cell area.
static func grass_point(key: int, u: float, v: float, depth: int = PropChunk.DEFAULT_DEPTH) -> Vector3:
	var cell: Vector2i = PropChunk.cell_of(key)
	var n: int = PropChunk.cells_per_edge(depth)
	if cell.x + cell.y != n - 1:
		return PropChunk.cell_point(key, u, v, depth)
	var uu: float = clampf(u, 0.0, 1.0)
	var vv: float = clampf(v, 0.0, 1.0)
	if uu + vv > 1.0:
		uu = 1.0 - uu
		vv = 1.0 - vv
	return PropChunk.cell_point(key, uu, vv, depth)


## Bilinear field read of the chunk ground lattice into `out` (a reused
## dictionary keyed by LAT_FIELDS names).
static func lattice_sample(lat_buf: PackedFloat32Array, u: float, v: float, out: Dictionary) -> void:
	var n: int = LAT_N
	var stride: int = LAT_STRIDE
	var fu: float = clampf(u, 0.0, 1.0) * float(n - 1)
	var fv: float = clampf(v, 0.0, 1.0) * float(n - 1)
	var i0: int = mini(int(fu), n - 2)
	var j0: int = mini(int(fv), n - 2)
	var tx: float = fu - float(i0)
	var ty: float = fv - float(j0)
	var a: int = (j0 * n + i0) * stride
	var b: int = a + stride
	var c: int = a + n * stride
	var d: int = c + stride
	var w00: float = (1.0 - tx) * (1.0 - ty)
	var w10: float = tx * (1.0 - ty)
	var w01: float = (1.0 - tx) * ty
	var w11: float = tx * ty
	for k in range(LAT_FIELDS.size()):
		out[LAT_FIELDS[k]] = lat_buf[a + k] * w00 + lat_buf[b + k] * w10 + lat_buf[c + k] * w01 + lat_buf[d + k] * w11


## Lattice nodes whose own gap to water is inside the near-water band. A cell
## with one of these corners takes an exact ground read per candidate, so the
## reed line sits on the real waterline.
static func lattice_near_water(lat_buf: PackedFloat32Array) -> PackedByteArray:
	var count: int = LAT_N * LAT_N
	var out := PackedByteArray()
	out.resize(count)
	var i_sea: int = LAT_FIELDS.find("sea_gap")
	var i_wat: int = LAT_FIELDS.find("water_gap")
	for i in range(count):
		var base: int = i * LAT_STRIDE
		var near: bool = lat_buf[base + i_wat] < LAT_NEAR_WATER_M \
			or absf(lat_buf[base + i_sea]) < LAT_NEAR_WATER_M
		out[i] = 1 if near else 0
	return out


static func lattice_cell_near_water(flags: PackedByteArray, u: float, v: float) -> bool:
	return lattice_cell_flag(flags, u, v)


## True when any corner of the lattice cell holding (u, v) is flagged.
static func lattice_cell_flag(flags: PackedByteArray, u: float, v: float) -> bool:
	var n: int = LAT_N
	if flags.size() < n * n:
		return false
	var i0: int = mini(int(clampf(u, 0.0, 1.0) * float(n - 1)), n - 2)
	var j0: int = mini(int(clampf(v, 0.0, 1.0) * float(n - 1)), n - 2)
	return flags[j0 * n + i0] != 0 or flags[j0 * n + i0 + 1] != 0 \
		or flags[(j0 + 1) * n + i0] != 0 or flags[(j0 + 1) * n + i0 + 1] != 0


## T144 mixed-cell flags: a lattice node is flagged when any cell that touches
## it has corners that disagree -- one corner passes the splat gate and
## another does not, their density weight differs by more than BLEND_MIX_DW,
## or their species differ. Candidates in a flagged cell take an exact
## ground read (not only near water and placed blades), so gate, density and
## species boundaries follow the real ground at about 27 m, not a 27 m cell.
static func lattice_mixed_flags(lat_buf: PackedFloat32Array, near: PackedByteArray) -> PackedByteArray:
	var n: int = LAT_N
	var stride: int = LAT_STRIDE
	var count: int = n * n
	var out := PackedByteArray()
	out.resize(count)
	if lat_buf.size() < count * stride:
		return out
	var ok := PackedByteArray()
	var dw := PackedFloat32Array()
	var sp := PackedInt32Array()
	ok.resize(count)
	dw.resize(count)
	sp.resize(count)
	var probe: Dictionary = {}
	for k in range(count):
		var base: int = k * stride
		for f in range(LAT_FIELDS.size()):
			probe[LAT_FIELDS[f]] = lat_buf[base + f]
		var accepted: bool = splat_ok(probe)
		ok[k] = 1 if accepted else 0
		dw[k] = density_w(probe) if accepted else 0.0
		sp[k] = species_for(probe, dry_base(probe)) if accepted else -1
	var near_ok: bool = near.size() >= count
	for j in range(n - 1):
		for i in range(n - 1):
			var k00: int = j * n + i
			var k10: int = k00 + 1
			var k01: int = k00 + n
			var k11: int = k01 + 1
			var mixed: bool = false
			var any_ok: bool = ok[k00] != 0 or ok[k10] != 0 or ok[k01] != 0 or ok[k11] != 0
			var all_ok: bool = ok[k00] != 0 and ok[k10] != 0 and ok[k01] != 0 and ok[k11] != 0
			if any_ok and not all_ok:
				mixed = true
			elif all_ok:
				var lo: float = minf(minf(dw[k00], dw[k10]), minf(dw[k01], dw[k11]))
				var hi: float = maxf(maxf(dw[k00], dw[k10]), maxf(dw[k01], dw[k11]))
				if hi - lo > BLEND_MIX_DW:
					mixed = true
				elif sp[k00] != sp[k10] or sp[k00] != sp[k01] or sp[k00] != sp[k11]:
					mixed = true
			if not mixed and near_ok and (near[k00] != 0 or near[k10] != 0 or near[k01] != 0 or near[k11] != 0):
				# Near-water cells already take exact reads; fold them in so
				# one flag array covers both laws in the candidate loop.
				mixed = true
			if mixed:
				out[k00] = 1
				out[k10] = 1
				out[k01] = 1
				out[k11] = 1
	return out


## T144 wading shore test: the largest grass weight among the four lattice
## corners of the candidate's cell. A wading reed needs a grass-splat shore
## in its own cell (>= SPLAT_MIN_GRASS), so open-water cells in the middle of
## a pond grow nothing.
static func lattice_shore_grass(lat_buf: PackedFloat32Array, u: float, v: float) -> float:
	var n: int = LAT_N
	var stride: int = LAT_STRIDE
	if lat_buf.size() < n * n * stride:
		return 0.0
	var i_g: int = LAT_FIELDS.find("grass")
	var i0: int = mini(int(clampf(u, 0.0, 1.0) * float(n - 1)), n - 2)
	var j0: int = mini(int(clampf(v, 0.0, 1.0) * float(n - 1)), n - 2)
	var a: int = (j0 * n + i0) * stride + i_g
	var b: int = a + stride
	var c: int = a + n * stride
	var d: int = c + stride
	return maxf(maxf(lat_buf[a], lat_buf[b]), maxf(lat_buf[c], lat_buf[d]))


## T160 proposal floor: a near-water or mixed lattice node whose own splat gate
## refuses still keeps this proposal weight, because candidates in its cell
## take an exact ground read that can pass where the node does not (wading
## reeds, kelp, grass between refused corners).
const PROPOSAL_FLOOR: float = 0.35


## T160 band test: how many lattice nodes with a proposal weight above zero
## lie inside the viewer's stop radius. A chunk with none has no grass the
## disc can grow under this viewer (bare rock, or grass only outside the
## radius), so the band does not enqueue it and no zero-blade job cycles.
static func lattice_grass_nodes(lat_dirs: PackedVector3Array, lat_ak: PackedFloat32Array,
		viewer: Vector3, planet_radius_m: float, stop_m: float) -> int:
	if lat_ak.size() < LAT_N * LAT_N or lat_dirs.size() < LAT_N * LAT_N:
		return 0
	if viewer == Vector3.ZERO:
		var all_n: int = 0
		for k in range(lat_ak.size()):
			if lat_ak[k] > 0.0:
				all_n += 1
		return all_n
	var max_ang: float = stop_m / maxf(planet_radius_m, 1.0)
	var n: int = 0
	for k in range(lat_ak.size()):
		if lat_ak[k] > 0.0 and lat_dirs[k].angle_to(viewer) <= max_ang:
			n += 1
	return n


## Bilinear read of the node proposal weights (`lat_ak`) at (u, v). The
## importance sampler divides a site's density weight by this proposal weight
## so the planted density stays falloff x splat density.
static func lattice_ak(lat_ak: PackedFloat32Array, u: float, v: float) -> float:
	var n: int = LAT_N
	if lat_ak.size() < n * n:
		return 0.0
	var fu: float = clampf(u, 0.0, 1.0) * float(n - 1)
	var fv: float = clampf(v, 0.0, 1.0) * float(n - 1)
	var i0: int = mini(int(fu), n - 2)
	var j0: int = mini(int(fv), n - 2)
	var tx: float = fu - float(i0)
	var ty: float = fv - float(j0)
	var a: int = j0 * n + i0
	var top: float = lat_ak[a] * (1.0 - tx) + lat_ak[a + 1] * tx
	var bot: float = lat_ak[a + n] * (1.0 - tx) + lat_ak[a + n + 1] * tx
	return top * (1.0 - ty) + bot * ty
