## PropLayout -- the authored prop layout law (T108 module split, the R6
## pattern after scenes/worlds/terrain_layout.gd).
##
## Extracted verbatim from `core/world/prop_layer.gd` with NO behaviour
## change: the prop families and detail kinds, the drift palette (which kinds
## a biome grows and at what density), the round-10..15 tree shape table and
## its crown-variant/shade helpers, the draw-call cull reach law, and the
## detail record defaults (`detail_record`). Every function is pure: a
## function of its arguments (and `TerrainGen` ids), never of layer state.
##
## `prop_layer.gd` keeps the public facade: every constant is re-exported
## (`const X = PropLayout.X`) and every moved function has a thin wrapper, so
## every caller in the game and the tests is unchanged. Nothing here reads
## prop_layer.gd.
extends RefCounted

const TerrainGen = preload("res://scenes/worlds/terrain_gen.gd")

## Prop families (the dispatch key). BiomeBand.Family maps onto these.
const FAMILY_TREE: int = 0
const FAMILY_ROCK: int = 1
const FAMILY_BOULDER: int = 2
const FAMILY_DETAIL: int = 3

## Detail-prop kinds (the dense near-field layer).
const KIND_TUFT: int = 0
const KIND_FLOWER: int = 1
const KIND_MUSHROOM: int = 2
const KIND_MYCELIUM: int = 3
const KIND_SHELL: int = 4
const KIND_WRACK: int = 5
const KIND_CATTAIL: int = 6
const KIND_BUSH: int = 7
const KIND_ORE: int = 8
const KIND_CACTUS: int = 9
const KIND_FERN: int = 10
const KIND_LOG: int = 11
const KIND_REED: int = 12
const KIND_STUMP: int = 13
## Round-10 decorative understory (paint only, never harvested): a leafy berry
## shrub and a tall seed-head grass clump. Appended so every old kind keeps
## its id and the harvest law (mushroom/ore/bush only) is untouched.
const KIND_BERRY: int = 14
const KIND_TALLGRASS: int = 15
## Round-12 biome flora (decorative, paint only, never harvested): dry desert
## pan scrub with glassy crystal tips, alpine/tundra lichen and stonecrop
## tufts, salt-coast marisco reeds with pale seed heads, and grassland
## wildflower patches in four petal colours. Appended after round 10 so every
## old kind keeps its id and the harvest law (mushroom/ore/bush only) holds.
const KIND_PANSCRUB: int = 16
const KIND_LICHEN: int = 17
const KIND_MARISCO: int = 18
const KIND_WILDFLOWER: int = 19
## Round-15 biome-flora dress (decorative, paint only, never harvested): dry
## golden bunch-grass for savanna/steppe/badlands, a tall broadleaf understory
## rosette for jungle/swamp, and a snow-dusted dwarf conifer sapling for taiga.
## Appended after round 14 so every old kind keeps its id and the harvest law
## (mushroom/ore/bush only) is untouched.
const KIND_DRYGRASS: int = 20
const KIND_BROADLEAF: int = 21
const KIND_PINESAPLING: int = 22

## Round-14 lichen and wildflower DRIFT tuning (sites per km2). The detail
## ladder gives these two kinds about one site per depth-6 chunk, and a
## round-12 site was ~0.6 m across -- 2-3 px from the third-person camera.
## The drift pass scatters larger colonies at a field density so a tundra,
## steppe, alpine or meadow drift reads at gameplay distance (one MultiMesh
## per kind per chunk; decorative only, never harvested).
const LICHEN_DRIFT_KM2: float = 5500.0
## Top-10 win 6: wildflower sites are now CLUSTERED drifts (2-4 patches, see
## `_drift_advance`) and the field density is 35% higher (8500 -> 11500), so a
## meadow reads as poppy / white colour drifts instead of a sparse dust.
const WILDFLOWER_DRIFT_KM2: float = 11500.0
## Round-15 drift rates (sites per km2). Same readable-scale law as round 14:
## a dry-grass clump 0.6-1.1 m, a broadleaf rosette 0.7-1.3 m and a conifer
## sapling 0.8-1.4 m, scattered as seeded drifts on their biomes.
const DRYGRASS_DRIFT_KM2: float = 6500.0
const BROADLEAF_DRIFT_KM2: float = 4200.0
const PINESAPLING_DRIFT_KM2: float = 3200.0

## The DEEP family (the Sundered Sea's kelp/pearl gardens): a per-bed
## cluster, not a scattered point. Owned by the world's provider
## (`deep_beds()`), grown here so the RENDERER no longer owns the garden.
const FAMILY_DEEP: int = 4

## The tree shape table: ONE owner for a species' proportions and tint. The
## near node builder and the far silhouette batch both read it -- a second
## copy of these numbers is how a near tree and its far batch drift apart.
## Each species also carries `lobes`: the crown is a CLUSTER of canopy
## volumes, not one ball. A lobe is [dx, dy, dz, r_mul, h_mul]: dx and dz
## scale crown * canopy_w, dy scales crown * canopy_h from the TRUNK TOP
## (a lobe's lowest point is dy - h_mul, so keeping that near 0 leaves the
## trunk standing clear under the crown), r_mul scales the lobe radius and
## h_mul its half-height. The near node and the far batch both read this
## table, so a species' silhouette is the same at any distance.
## Round 10: each species also owns its bark paint, a trunk-height and a
## crown-width multiplier (read by _derive_trees, so the shape stays one
## table), and a richer lobe cluster: a 5-tier fir, a 9-frond palm, a flat
## umbrella acacia, a fuller broadleaf, a tall-topped baobab and a rounded
## mangrove. The same table still drives the near crown mesh and the far
## canopy batch.
const TREE_SHAPE := {
	TerrainGen.TreeSpecies.BROADLEAF: {"trunk_w": 1.0, "canopy_h": 1.05, "canopy_w": 1.18, "tint": 0.0, "bare": false,
		"bark": Color(0.36, 0.26, 0.17), "trunk_mul": 1.0, "crown_mul": 1.0,
		"lobes": [[0.0, 0.95, 0.0, 0.95, 0.95], [0.62, 0.58, 0.26, 0.68, 0.74],
			[-0.58, 0.62, -0.32, 0.72, 0.78], [0.08, 0.52, -0.62, 0.60, 0.70],
			[-0.10, 1.26, 0.14, 0.56, 0.60], [0.36, 1.02, -0.30, 0.48, 0.56]]},
	TerrainGen.TreeSpecies.CONIFER: {"trunk_w": 1.0, "canopy_h": 2.0, "canopy_w": 0.66, "tint": -0.06, "bare": false,
		"bark": Color(0.30, 0.22, 0.15), "trunk_mul": 1.15, "crown_mul": 0.95,
		"lobes": [[0.0, 0.44, 0.0, 1.04, 0.46], [0.0, 0.78, 0.0, 0.80, 0.42],
			[0.0, 1.08, 0.0, 0.58, 0.38], [0.0, 1.34, 0.0, 0.36, 0.32],
			[0.0, 1.54, 0.0, 0.20, 0.24]]},
	TerrainGen.TreeSpecies.ACACIA: {"trunk_w": 1.0, "canopy_h": 0.72, "canopy_w": 1.66, "tint": 0.05, "bare": false,
		"bark": Color(0.42, 0.34, 0.25), "trunk_mul": 0.95, "crown_mul": 1.05,
		"lobes": [[0.0, 0.86, 0.0, 0.92, 0.52], [0.86, 0.78, 0.16, 0.60, 0.42],
			[-0.82, 0.80, -0.24, 0.62, 0.44], [0.10, 0.90, -0.68, 0.52, 0.40],
			[-0.14, 0.88, 0.64, 0.50, 0.38]]},
	TerrainGen.TreeSpecies.PALM: {"trunk_w": 0.5, "canopy_h": 0.55, "canopy_w": 0.98, "tint": 0.12, "bare": false,
		"bark": Color(0.50, 0.43, 0.31), "trunk_mul": 1.25, "crown_mul": 1.0,
		"lobes": [[0.0, 0.95, 0.0, 0.42, 0.72], [0.88, 0.66, 0.0, 0.40, 0.32],
			[-0.88, 0.66, 0.0, 0.40, 0.32], [0.0, 0.66, 0.88, 0.40, 0.32],
			[0.0, 0.66, -0.88, 0.40, 0.32], [0.62, 0.64, 0.62, 0.38, 0.30],
			[-0.62, 0.64, -0.62, 0.38, 0.30], [0.62, 0.64, -0.62, 0.38, 0.30],
			[-0.62, 0.64, 0.62, 0.38, 0.30]]},
	TerrainGen.TreeSpecies.MANGROVE: {"trunk_w": 1.0, "canopy_h": 1.1, "canopy_w": 1.28, "tint": -0.08, "bare": false,
		"bark": Color(0.27, 0.23, 0.19), "trunk_mul": 0.85, "crown_mul": 1.0,
		"lobes": [[0.0, 0.88, 0.0, 0.90, 0.85], [0.68, 0.55, 0.24, 0.66, 0.66],
			[-0.62, 0.58, -0.34, 0.70, 0.68], [0.05, 0.50, -0.66, 0.60, 0.62],
			[0.30, 1.24, 0.22, 0.46, 0.48]]},
	TerrainGen.TreeSpecies.DEAD_SNAG: {"trunk_w": 1.0, "canopy_h": 1.8, "canopy_w": 1.0, "tint": 0.0, "bare": true,
		"bark": Color(0.44, 0.40, 0.35), "trunk_mul": 1.05, "crown_mul": 1.0},
	TerrainGen.TreeSpecies.BAOBAB: {"trunk_w": 2.6, "canopy_h": 1.8, "canopy_w": 1.38, "tint": 0.04, "bare": false,
		"bark": Color(0.42, 0.33, 0.24), "trunk_mul": 0.72, "crown_mul": 1.05,
		"lobes": [[0.0, 0.90, 0.0, 0.90, 0.78], [0.70, 0.58, 0.22, 0.62, 0.58],
			[-0.62, 0.60, -0.28, 0.66, 0.60], [0.16, 1.02, -0.22, 0.44, 0.44],
			[-0.20, 0.98, 0.30, 0.40, 0.40]]},
}

## The lobes a species' crown carries. A shape without a lobe table falls
## back to one centred ball. Read by BOTH the near builder and the far batch.
static func _tree_lobes(shape: Dictionary) -> Array:
	var l = shape.get("lobes", [])
	if l is Array and not (l as Array).is_empty():
		return l
	return [[0.0, 0.75, 0.0, 1.0, 1.0]]


## The highest lobe centre (dy) in a crown: the shade ramp's top stop.
static func _tree_max_dy(lobes: Array) -> float:
	var top: float = 0.001
	for lobe in lobes:
		top = maxf(top, float(lobe[1]))
	return top


## Per-tree crown variant (0..3): a seeded twist + width/height change of the
## lobe cluster, so two trees of one species do not read as copies. Both the
## near crown mesh and the far canopy batch read THIS ONE law.
static func _tree_variant(inst: Dictionary) -> int:
	return int(fposmod(float(inst.get("yaw", 0.0)) * 1.618 + float(inst.get("tint_r", 0.2)) * 11.0, 4.0))


## The shape's lobes for one variant. Variant 0 is the authored cluster.
static func _tree_variant_lobes(shape: Dictionary, variant: int) -> Array:
	var base: Array = _tree_lobes(shape)
	var v: int = posmod(variant, 4)
	if v == 0:
		return base
	var ang: float = 0.62 * float(v)
	var wx: float = 1.0 + (0.09 if v % 2 == 1 else -0.05)
	var hy: float = 1.0 - 0.045 * float(v % 3)
	var c: float = cos(ang)
	var s: float = sin(ang)
	var out: Array = []
	for lobe in base:
		var dx: float = float(lobe[0]) * c - float(lobe[2]) * s
		var dz: float = float(lobe[0]) * s + float(lobe[2]) * c
		out.append([dx, float(lobe[1]) * hy, dz, float(lobe[3]) * wx, float(lobe[4]) * hy])
	return out


## One canopy lobe's colour: the authored tint plus the species' extra,
## shaded by the lobe's height in the crown (lower lobes darker, top lobes
## lighter) so a clustered crown reads as volume, not a flat ball. Near node
## and far batch both read THIS law: the near crown bakes the same shade and
## hue shift into vertex colours over `_tree_base_color`, the far batch reads
## the finished colour directly, so near and far canopies match.
static func _tree_lobe_color(inst: Dictionary, shape: Dictionary, dy: float, max_dy: float) -> Color:
	var base: Color = _tree_base_color(inst, shape)
	var vcol: Color = _tree_lobe_vertex_color(dy, max_dy)
	return Color(base.r * vcol.r, base.g * vcol.g, base.b * vcol.b)


## The crown's per-lobe shade + hue shift (the colour the near crown bakes
## into its vertex colours). One owner for both render paths.
static func _tree_lobe_vertex_color(dy: float, max_dy: float) -> Color:
	var t: float = clampf(dy / maxf(max_dy, 0.001), 0.0, 1.0)
	var shade: float = 0.78 + 0.30 * t
	return Color(shade, shade, 0.86 + 0.22 * t)


## The unshaded crown paint of one tree (the near crown's material albedo;
## the far batch multiplies the lobe vertex colour into it per lobe).
static func _tree_base_color(inst: Dictionary, shape: Dictionary) -> Color:
	var extra: float = float(shape["tint"])
	var hue: float = fposmod(float(inst.get("yaw", 0.0)) * 1.618 + float(inst.get("tint_r", 0.2)) * 7.3, 1.0)
	return Color(
		clampf(float(inst["tint_r"]) + extra, 0.0, 0.6),
		clampf(float(inst["gval"]) + extra * 0.5, 0.1, 0.7),
		clampf(0.13 + 0.07 * hue, 0.12, 0.21))


## THE DRAW-CALL CULL. The scatter batches what it can -- grass, stones and the
## tree bands are one MultiMesh per chunk -- but a flower, a bush, an ore vein, a
## boulder and a hand-placed sprig are individual MeshInstance3D nodes (3-5 draws
## each), so their cost is DRAW CALLS, not triangles. Past its family's reach a
## prop is not drawn at all. The reach is per family because a 0.3 m flower stops
## reading long before a 12 m trunk does, and it is FIXED rather than a quality
## multiplier: a weaker client must never draw further than a strong one.
const DETAIL_CULL_M: float = 120.0
const STONE_CULL_M: float = 260.0
const TREE_CULL_M: float = 320.0
const DEEP_CULL_M: float = 200.0
## Hysteresis, so a prop sitting on its boundary cannot flicker per frame.
const CULL_END_MARGIN_M: float = 15.0


## Round-15 drift palette: which drift kinds (and sites per km2 of each) a
## biome grows. The list order is the primary-first order; a biome with one
## entry keeps the round-14 behaviour (no extra draw, one kind), while a
## two-kind biome (steppe, savanna) picks by density weight at each site.
static func _drift_kinds(bid: int) -> Array:
	match bid:
		TerrainGen.BiomeId.TUNDRA, TerrainGen.BiomeId.ALPINE:
			return [[KIND_LICHEN, LICHEN_DRIFT_KM2]]
		TerrainGen.BiomeId.STEPPE:
			return [[KIND_LICHEN, LICHEN_DRIFT_KM2], [KIND_DRYGRASS, DRYGRASS_DRIFT_KM2]]
		TerrainGen.BiomeId.BADLANDS:
			return [[KIND_DRYGRASS, DRYGRASS_DRIFT_KM2]]
		TerrainGen.BiomeId.GRASSLAND, TerrainGen.BiomeId.ALPINE_MEADOW:
			return [[KIND_WILDFLOWER, WILDFLOWER_DRIFT_KM2]]
		TerrainGen.BiomeId.SAVANNA:
			return [[KIND_WILDFLOWER, WILDFLOWER_DRIFT_KM2], [KIND_DRYGRASS, DRYGRASS_DRIFT_KM2]]
		TerrainGen.BiomeId.JUNGLE, TerrainGen.BiomeId.SWAMP:
			return [[KIND_BROADLEAF, BROADLEAF_DRIFT_KM2]]
		TerrainGen.BiomeId.TAIGA:
			return [[KIND_PINESAPLING, PINESAPLING_DRIFT_KM2]]
	return []


## The primary drift kind for a biome (compat read; the palette above is the
## owner). -1 when the biome grows no drift.
static func _drift_kind_for(bid: int) -> int:
	var kinds: Array = _drift_kinds(bid)
	if kinds.is_empty():
		return -1
	return int((kinds[0] as Array)[0])


## The biome's total drift density (sites per km2 across its palette).
static func _drift_total_km2(bid: int) -> float:
	var total: float = 0.0
	for entry in _drift_kinds(bid):
		total += float((entry as Array)[1])
	return total


static func _drift_density_km2(kind: int) -> float:
	if kind == KIND_LICHEN:
		return LICHEN_DRIFT_KM2
	if kind == KIND_WILDFLOWER:
		return WILDFLOWER_DRIFT_KM2
	if kind == KIND_DRYGRASS:
		return DRYGRASS_DRIFT_KM2
	if kind == KIND_BROADLEAF:
		return BROADLEAF_DRIFT_KM2
	if kind == KIND_PINESAPLING:
		return PINESAPLING_DRIFT_KM2
	return 0.0


## Pick the drift kind for one site from the biome's palette. A one-entry
## palette returns WITHOUT an rng draw, so single-kind biomes keep the exact
## round-14 record stream; a multi-kind palette draws once and picks by
## density weight.
static func _pick_drift_kind(kinds: Array, rng: RandomNumberGenerator) -> int:
	if kinds.is_empty():
		return -1
	if kinds.size() == 1:
		return int((kinds[0] as Array)[0])
	var total: float = 0.0
	for entry in kinds:
		total += float((entry as Array)[1])
	var roll: float = rng.randf() * total
	var acc: float = 0.0
	for entry in kinds:
		acc += float((entry as Array)[1])
		if roll <= acc:
			return int((entry as Array)[0])
	return int((kinds[kinds.size() - 1] as Array)[0])


## The reach a family is drawn to, or 0.0 for a family that is always batched
## (a MultiMesh is one draw for every instance, so culling it saves nothing).
static func cull_reach_m(family: int) -> float:
	match family:
		FAMILY_DETAIL:
			return DETAIL_CULL_M
		FAMILY_ROCK, FAMILY_BOULDER:
			return STONE_CULL_M
		FAMILY_TREE:
			return TREE_CULL_M
		FAMILY_DEEP:
			return DEEP_CULL_M
	return 0.0


## The record one detail needs, from `kind` + `dir` + `h` and optional
## overrides. Defaults mirror `_append_flora_record` / `_derive_details`, so a
## hand-placed detail reads like a scattered one. Pure (a test pins it).
static func detail_record(kind: int, dir: Vector3, h: float = 0.0, overrides: Dictionary = {}) -> Dictionary:
	var rec: Dictionary = {"family": FAMILY_DETAIL, "kind": kind, "dir": dir, "h": h,
			"yaw": 0.0, "tint": 0.5, "hue": 0.5, "pal": 0}
	match kind:
		KIND_FLOWER:
			rec.merge({"stem_h": 0.30, "r_h": 0.06}, true)
		KIND_MUSHROOM:
			rec.merge({"stem_h": 0.16, "cap_r": 0.11}, true)
		KIND_MYCELIUM:
			rec.merge({"patch_r": 0.60}, true)
		KIND_SHELL:
			rec.merge({"r_s": 0.12}, true)
		KIND_WRACK:
			rec.merge({"r_w": 0.30}, true)
		KIND_CATTAIL:
			rec.merge({"h_stalk": 1.10}, true)
		KIND_BUSH:
			rec.merge({"r_b": 0.65, "asp": 1.12, "tint_r": 0.25, "tint_g": 0.45}, true)
		KIND_ORE:
			rec.merge({"r_o": 0.50}, true)
		KIND_CACTUS:
			rec.merge({"h_c": 1.40, "arms": 2}, true)
		KIND_FERN:
			rec.merge({"frond_h": 0.70, "fronds": 5, "tilt": 48.0}, true)
		KIND_LOG:
			rec.merge({"r_l": 0.32, "len": 2.20}, true)
		KIND_REED:
			rec.merge({"h_r": 1.40, "n": 4}, true)
		KIND_STUMP:
			rec.merge({"stump_r": 0.40, "stump_h": 0.38}, true)
		KIND_BERRY:
			rec.merge({"r_b": 0.45, "h_b": 0.75, "berry_n": 6}, true)
		KIND_TALLGRASS:
			rec.merge({"h_t": 0.90, "n": 6}, true)
		KIND_PANSCRUB:
			rec.merge({"r_b": 0.60, "h_b": 0.70, "tip_n": 5}, true)
		KIND_LICHEN:
			rec.merge({"r_l": 0.80, "n": 6}, true)
		KIND_MARISCO:
			rec.merge({"h_m": 1.10, "n": 5}, true)
		KIND_WILDFLOWER:
			rec.merge({"patch_r": 0.80, "stem_h": 0.58, "bloom_n": 6}, true)
		KIND_DRYGRASS:
			rec.merge({"h_d": 0.85, "n": 6}, true)
		KIND_BROADLEAF:
			rec.merge({"h_bl": 1.00, "leaf_n": 7}, true)
		KIND_PINESAPLING:
			rec.merge({"h_p": 1.10, "tier_n": 5}, true)
	rec.merge(overrides, true)
	rec["family"] = FAMILY_DETAIL
	rec["kind"] = kind
	rec["dir"] = dir
	rec["h"] = h
	return rec
