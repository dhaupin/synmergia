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

## Species ids (the builders pick the mesh + paint law from these).
const SPECIES_LUSH: int = 0
const SPECIES_OLIVE: int = 1
const SPECIES_GOLD: int = 2
const SPECIES_REED: int = 3

## Wildflower mix (third layer).
const BLOOM_NONE: int = 0
const BLOOM_DAISY: int = 1
const BLOOM_BUTTER: int = 2
const BLOOM_HEATH: int = 3

## Tier law: each tier owns its instance budget (`sites_km2`, scaled again by
## the tier's own grass mult in data/quality/q_*.tres), its stop radius in
## metres around the viewer, its detail scale for the sparse layers and
## whether the flatter LOW look is used (flat shader, no sparse layers).
## `cap` is the per-chunk budget ceiling (sites in one full square cell, edge
## x edge = 2 x chunk_area_km2): about 8k LOW, 17.8k MEDIUM, 30.2k HIGH before
## the tier grass mult in data/quality/q_*.tres (0.35 / 0.7 / 1.0). What a
## player sees around them is the tier's share of that field inside the stop
## disc: about 1.2k clumps LOW, 8.8k MEDIUM, 36k HIGH.
const TIER := {
	"low": {"radius_m": 70.0, "sites_km2": 150000.0, "detail": 0.30, "flat": true, "cap": 9000},
	"medium": {"radius_m": 130.0, "sites_km2": 235000.0, "detail": 0.65, "flat": false, "cap": 20000},
	"high": {"radius_m": 210.0, "sites_km2": 280000.0, "detail": 1.00, "flat": false, "cap": 31000},
}
const TIER_FALLBACK: String = "high"

## The chunk child nodes a grass carpet can own. "Grass" is the base lush
## carpet (the pinned node name); the rest are the T143 layers.
const CHILD_NAMES := ["Grass", "GrassLush", "GrassGold", "GrassReeds", "GrassSeeds", "GrassBlooms", "GrassRed"]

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
## floats per node, in LAT_FIELDS order). A lattice node whose own gap to
## water is inside LAT_NEAR_WATER_M flags its cell, and candidates in a
## flagged cell take an exact ground read so the reed line sits on the real
## waterline, not on an interpolated one.
const LAT_N: int = 9
const LAT_STRIDE: int = 16
const LAT_NEAR_WATER_M: float = 25.0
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
## mixed savanna / meadow edges thin out.
static func density_w(g: Dictionary) -> float:
	return clampf(0.30 + 0.90 * splat_share(g), 0.0, 1.0)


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


static func species_for(g: Dictionary, dry: float) -> int:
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


static func bloom_kind(sp: int, roll: float, pick: float, detail: float = 1.0) -> int:
	if sp == SPECIES_REED:
		return BLOOM_NONE
	if roll >= float(BLOOM_P.get(sp, 0.0)) * detail:
		return BLOOM_NONE
	if pick < BLOOM_DAISY_SHARE:
		return BLOOM_DAISY
	if pick < BLOOM_BUTTER_SHARE:
		return BLOOM_BUTTER
	return BLOOM_HEATH


static func seed_head(sp: int, roll: float, detail: float) -> bool:
	return roll < float(SEED_P.get(sp, 0.0)) * detail


static func red_accent(sp: int, roll: float, detail: float) -> bool:
	if sp == SPECIES_REED:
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
	elif float(g.get("moisture", 0.0)) >= 0.68:
		dry = minf(dry, 0.20)
	var seed: bool = seed_head(sp, float(rolls["seed"]), detail)
	var bloom: int = bloom_kind(sp, float(rolls["bloom"]), float(rolls["pick"]), detail)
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
	var n: int = LAT_N
	var i0: int = mini(int(clampf(u, 0.0, 1.0) * float(n - 1)), n - 2)
	var j0: int = mini(int(clampf(v, 0.0, 1.0) * float(n - 1)), n - 2)
	return flags[j0 * n + i0] != 0 or flags[j0 * n + i0 + 1] != 0 \
		or flags[(j0 + 1) * n + i0] != 0 or flags[(j0 + 1) * n + i0 + 1] != 0
